import CoreGraphics
import CoreText
import Foundation

/// A stroked glyph is rasterized as a mask at its own subpixel origin.
/// Expand the path in font coordinates to keep the specified stroke width
/// under nonuniform scaling. Neighboring glyphs composite independently.
struct SVGGlyphStroke {
	private struct Outline {
		let path: CGPath
		let frame: CGRect
		let origin: CGPoint
	}

	private var outlines: [Outline] = []
	private let paint: SIMD4<UInt16>
	private let transfer: [UInt8]
	private let smooth: Bool
	private(set) var bounds = CGRect.null
	private(set) var work: CGFloat = 0

	init?(_ run: SVGTextLayout.Run, device: CGAffineTransform) {
		let style = run.attributes
		guard let color = SVGRasterSurface.color(style.stroke, current: style.color),
			  !style.nonScalingStroke, style.strokeWidth.isFinite,
			  run.glyphs.count <= 4096 else { return nil }
		smooth = style.textRendering != .geometricPrecision
		paint = SIMD4(truncatingIfNeeded: SVGRasterSurface.pixel(color, opacity: style.strokeOpacity))
		transfer = SVGGlyphRaster.table(for: color, nativeFill: false)
		var fonts = [CTFont: CTFont]()
		for glyph in run.glyphs {
			guard let place = SVGGlyphRaster.Placement(glyph, device: device, scaled: &fonts),
				  place.mapping.a * place.mapping.d != place.mapping.b * place.mapping.c else { return nil }
			// Resolve conic joins at the actual mask resolution,
			// before reducing horizontal coverage to one pixel.
			let horizontal: CGFloat = smooth ? 4 : 1
			let grid = place.samples
			var orientation = place.orientation.concatenating(.init(scaleX: grid.width, y: -grid.height))
			guard let shape = CTFontCreatePathForGlyph(place.font, glyph.id, &orientation), !shape.isEmpty else { continue }
			// Stable integer-local bounds avoid changing the shape when
			// the view moves by an integral number of device pixels.
			let offset = CGPoint(x: floor(place.origin.x), y: floor(place.origin.y))
			var toUser = CGAffineTransform(a: 1 / grid.width, b: 0, c: 0, d: 1 / grid.height,
				tx: place.origin.x - offset.x, ty: place.origin.y - offset.y).concatenating(place.mapping.inverted())
			guard let local = shape.copy(using: &toUser) else { return nil }
			var attrs = style
			let line: Path?
			if style.strokeDashArray.isEmpty {
				line = SVGPaintAttributes.centerline(local)
			} else {
				line = style.calibrated(for: local).dashedCenterline(local)
				attrs.strokeDashArray = []
			}
			let mask = place.mapping.concatenating(.init(scaleX: horizontal, y: 1))
			guard let center = line else { return nil }
			if center.commands.isEmpty { continue }
			guard let stroke = SVGStrokeContour.outline(center, attributes: attrs, width: style.strokeWidth,
													  matrix: mask, strokeScale: 1, allowLinear: true) else { return nil }
			let frame = stroke.path.boundingBoxOfPath.applying(.init(scaleX: 1 / horizontal, y: 1))
				.integral.insetBy(dx: smooth ? -1 : 0, dy: 0)
			guard !frame.isEmpty, frame.width <= 2048, frame.height <= 2048,
				  max(abs(frame.minX), abs(frame.minY)) < 8192 else { return nil }
			work += frame.width * frame.height * (smooth ? 4 : 1)
			guard work <= 8_388_608 else { return nil }
			bounds = bounds.union(frame.offsetBy(dx: offset.x, dy: offset.y))
			outlines.append(Outline(path: stroke.path, frame: frame, origin: offset))
		}
	}

	/// Integrate a Gaussian over four horizontal samples per pixel
	/// at the three subpixel centers. Five samples span three sigma.
	/// A gain of 17/16 compensates for thinning during reduction.
	private static let weights: [SIMD3<Int>] = (0..<12).map { tap in
		func weight(_ center: Double) -> Int {
			let x = Double(tap) - center
			let step = 3 / (5 * sqrt(2.0))
			return Int((136 * (erf((x + 1) * step) - erf(x * step))).rounded())
		}
		return SIMD3(weight(6 - 4.0 / 3), weight(6), weight(6 + 4.0 / 3))
	}

	private func coverage(at start: Int, in mask: UnsafeMutableBufferPointer<SVGRasterSurface.Pixel>) -> UInt8 {
		if !smooth { return mask[start].w }
		var channels = SIMD3<Int>.zero
		for i in Self.weights.indices {
			channels &+= Self.weights[i] &* Int(mask[start + i].w)
		}
		let reduced = (min(255, channels.x >> 8) + min(255, channels.y >> 8) + min(255, channels.z >> 8)) / 3
		return transfer[reduced]
	}

	func paint(on canvas: SVGRasterSurface, viewport: CGRect?) -> Bool {
		let clip = canvas.rect.intersection(viewport ?? canvas.rect)
		let stride = canvas.raster.width
		let samples = smooth ? 4 : 1
		return canvas.withPixels { pixels in
			for outline in outlines {
				let frame = outline.frame.offsetBy(dx: outline.origin.x, dy: outline.origin.y)
				let visible = frame.intersection(clip)
				if visible.isEmpty { continue }
				// Add one clear pixel on each side for the horizontal taps.
				let padding: CGFloat = smooth ? 1 : 0
				let width = (frame.width + padding * 2) * CGFloat(samples)
				let rect = CGRect(x: 0, y: 0, width: width, height: frame.height)
				var projection = CGAffineTransform(translationX: (padding - outline.frame.minX) * CGFloat(samples),
													 y: -outline.frame.minY)
				guard let path = outline.path.copy(using: &projection),
					  let layer = SVGRasterSurface(region: rect, scale: 1, transform: .identity),
					  SVGPathCoverage.paint(path, on: layer, rule: .winding, color: .black, opacity: 1,
											 viewport: rect) else { return false }
				let target = Int(visible.minY - canvas.rect.minY) * stride + Int(visible.minX - canvas.rect.minX)
				let source = Int(visible.minY - frame.minY) * layer.raster.width + Int(visible.minX - frame.minX) * samples
				layer.withPixels { mask in
					for y in 0..<Int(visible.height) {
						for x in 0..<Int(visible.width) {
							let value = coverage(at: source + y * layer.raster.width + x * samples, in: mask)
							guard value > 0 else { continue }
							let dst = target + y * stride + x
							pixels[dst] = SVGRasterSurface.blend(paint, over: pixels[dst], coverage: value, paired: false)
						}
					}
				}
			}
			return true
		}
	}
}
