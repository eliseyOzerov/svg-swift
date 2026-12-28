import CoreGraphics
import Foundation
import SwiftUI

/// Separable SVG blur for solid shape paints. More complex sources stay on
/// the Canvas path so that texturing, markers and template paint are preserved.
enum SVGGaussianBlur {
	private typealias Pixel = SIMD4<UInt8>
	private typealias Sum = SIMD4<UInt32>

	static func draw(model: Path, path: CGPath, attributes: SVGPaintAttributes, opacity: Double, forceStroke: Bool,
					 region: CGRect, deviationX: Double, deviationY: Double, linear: Bool, backdrop: SVGRectData?,
					 viewport: CGRect, in context: GraphicsContext) -> Bool {
		guard attributes.markerStart == .none, attributes.markerMid == .none, attributes.markerEnd == .none,
			let fill = SVGRasterSurface.color(forceStroke ? .none : attributes.fill, current: attributes.color),
			let stroke = SVGRasterSurface.color(attributes.stroke, current: attributes.color)
		else { return false }

		guard let surface = SVGRasterSurface(region: region, in: context) else { return false }
		let transform = surface.transform, rect = surface.rect, raster = surface.raster
		let sigmaX = deviationX * abs(transform.a), sigmaY = deviationY * abs(transform.d)
		guard let dx = window(sigmaX), let dy = window(sigmaY) else { return false }
		let visible = surface.visibleBounds(in: context, viewport: viewport)
		guard !visible.isEmpty else { return true }
		// Expand the visible output first. A tile boundary can cut the
		// source, but never truncate the samples needed by the blur.
		let input = visible.insetBy(dx: -ceil(3 * sigmaX), dy: -ceil(3 * sigmaY))
			.offsetBy(dx: -rect.minX, dy: -rect.minY)
		surface.paint(path: path, attributes: attributes.calibrated(for: path), fill: fill, stroke: stroke)
		surface.withPixels { pixels in
			if fill.alpha == 1, attributes.fillOpacity == 1, stroke.alpha == 0,
				model.commands.count == 1, case .roundedRect(let bounds, let rx, let ry) = model.commands.first {
				// Coverage belongs to SourceGraphic, before conversion to linear RGB.
				let shape = bounds.cgRect.applying(transform).offsetBy(dx: -rect.minX, dy: -rect.minY)
				// A blur contributes at most ceil(3σ) beyond the input in
				// either direction. Include the one transparent guard pixel
				// around a filtered layer when subdividing its corners.
				let origin = CGPoint(x: 1 - max(input.minX, floor(shape.minX) - ceil(3 * sigmaX)),
					y: 1 - max(input.minY, floor(shape.minY) - ceil(3 * sigmaY)))
				SVGRoundedCoverage.apply(to: pixels, stride: raster.width, shape: shape, origin: origin,
					rx: rx * abs(transform.a), ry: ry * abs(transform.d), inputClip: input)
			}
			if linear { SVGFilterColor.linearize(pixels) }
			apply(pixels, width: raster.width, height: raster.height, x: dx, y: dy)
			guard linear else { return }
			let background = opacity == 1 && attributes.transform == .identity
				? SVGRasterSurface.opaqueBackground(backdrop, covering: visible, transform: transform) : nil
			SVGFilterColor.encode(pixels, over: background)
		}
		return surface.draw(in: context, opacity: opacity)
	}

	// Filter Effects Level 1, feGaussianBlur. Keep subpixel kernels on
	// Canvas. The largest supported three-window sum fits in UInt32.
	static func window(_ sigma: Double) -> Int? {
		if sigma == 0 { return 0 }
		let width = (sigma * (3 * sqrt(2 * Double.pi) / 4)).rounded()
		guard width >= 2, width <= 254 else { return nil }
		return Int(width)
	}

	static func apply(_ pixels: UnsafeMutableBufferPointer<SIMD4<UInt8>>, width: Int, height: Int, x: Int, y: Int) {
		if x > 0 { blur(pixels, length: width, lines: height, step: 1, stride: width, window: x) }
		if y > 0 { blur(pixels, length: height, lines: width, step: width, stride: 1, window: y) }
	}

	/// Three sliding sums in one sweep. Delay normalization until the end
	/// of each axis. Even widths need an odd final pass to stay centered.
	private static func blur(_ pixels: UnsafeMutableBufferPointer<Pixel>, length: Int, lines: Int,
							 step: Int, stride: Int, window: Int) {
		let last = window.isMultiple(of: 2) ? window + 1 : window
		let radius = (2 * window + last - 3) / 2
		let divisor = UInt32(window * window * last)
		// Match the 32-bit reciprocal and half-divisor bias of Skia's
		// software blur. Rounding the reciprocal affects near-half values.
		let bias = Sum(repeating: (divisor + 1) / 2)
		let factor = ((UInt64(1) << 32) + UInt64(divisor / 2)) / UInt64(divisor)
		var history = [Sum](repeating: .zero, count: 2 * window + last)
		for line in 0..<lines {
			let start = line * stride
			var first = Sum.zero, second = Sum.zero, third = Sum.zero
			for i in 0..<(length + radius) {
				let input = i < length ? Sum(truncatingIfNeeded: pixels[start + i * step]) : .zero
				let a = i % window, b = a + window, c = 2 * window + i % last
				if i >= window {
					first &-= history[a]
					second &-= history[b]
				}
				if i >= last { third &-= history[c] }
				first &+= input
				second &+= first
				third &+= second
				history[a] = input
				history[b] = first
				history[c] = second
				if i >= radius {
					let biased = SIMD4<UInt64>(truncatingIfNeeded: third &+ bias)
					pixels[start + (i - radius) * step] = Pixel(clamping: (biased &* factor) &>> 32)
				}
			}
		}
	}
}
