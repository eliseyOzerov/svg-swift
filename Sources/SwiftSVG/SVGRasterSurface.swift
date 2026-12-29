import CoreGraphics
import Foundation
import SwiftUI

/// Top-left-origin sRGB paint surface with integral device extents.
/// Storage is owned by the CGContext. Borrow the pixel view synchronously.
struct SVGRasterSurface {
	typealias Pixel = SIMD4<UInt8>

	let scale: CGFloat
	let transform: CGAffineTransform
	let rect: CGRect
	let raster: CGContext

	init?(region: CGRect, in context: GraphicsContext, limit: Int = 2_097_152, allowRotation: Bool = false) {
		let scale = context.environment.displayScale
		let transform = context.transform.concatenating(CGAffineTransform(scaleX: scale, y: scale))
		self.init(region: region, scale: scale, transform: transform, limit: limit, allowRotation: allowRotation)
	}

	init?(region: CGRect, scale: CGFloat, transform: CGAffineTransform, limit: Int = 2_097_152, allowRotation: Bool = false) {
		guard allowRotation || (transform.b == 0 && transform.c == 0),
			scale.isFinite, scale > 0 else { return nil }
		let rect = region.applying(transform).integral
		guard rect.minX.isFinite, rect.minY.isFinite, rect.width >= 1, rect.height >= 1,
			rect.width <= 8192, rect.height <= 8192, rect.width * rect.height <= CGFloat(limit),
			let space = CGColorSpace(name: CGColorSpace.sRGB),
			let raster = CGContext(data: nil, width: Int(rect.width), height: Int(rect.height),
				bitsPerComponent: 8, bytesPerRow: Int(rect.width) * 4, space: space,
				bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
			raster.data != nil
		else { return nil }
		self.scale = scale
		self.transform = transform
		self.rect = rect
		self.raster = raster
		raster.translateBy(x: -rect.minX, y: rect.maxY)
		raster.scaleBy(x: 1, y: -1)
		raster.concatenate(transform)
	}

	func withPixels<T>(_ body: (UnsafeMutableBufferPointer<Pixel>) -> T) -> T {
		raster.flush()
		return withExtendedLifetime(raster) {
			body(UnsafeMutableBufferPointer(start: raster.data!.assumingMemoryBound(to: Pixel.self),
				count: raster.width * raster.height))
		}
	}

	/// Clip in device space before integral expansion. A fractional
	/// filter clip can otherwise add a column beyond the canvas edge.
	func visibleBounds(in context: GraphicsContext, viewport: CGRect) -> CGRect {
		let window = viewport.applying(CGAffineTransform(scaleX: scale, y: scale))
		return context.clipBoundingRect.applying(transform).intersection(window).integral.intersection(rect)
	}

	func draw(in context: GraphicsContext, opacity: Double) -> Bool {
		guard let image = raster.makeImage() else { return false }
		var output = context
		output.opacity *= opacity
		output.transform = .identity
		let destination = rect.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
		output.draw(Image(decorative: image, scale: scale).interpolation(.none), in: destination)
		return true
	}

	func paint(path: CGPath, attributes: SVGPaintAttributes, fill: Color, stroke: Color) {
		for operation in attributes.paintOrder.resolvedOperations {
			switch operation {
			case .fill where fill.alpha > 0:
				raster.setFillColor(CGColor(srgbRed: fill.red, green: fill.green, blue: fill.blue,
					alpha: fill.alpha * attributes.fillOpacity))
				raster.addPath(path)
				raster.fillPath(using: attributes.fillRule == .evenOdd ? .evenOdd : .winding)
			case .stroke where stroke.alpha > 0 && attributes.strokeWidth > 0:
				raster.setStrokeColor(CGColor(srgbRed: stroke.red, green: stroke.green, blue: stroke.blue,
					alpha: stroke.alpha * attributes.strokeOpacity))
				attributes.applyStrokeStyle(to: raster)
				raster.addPath(path)
				raster.strokePath()
			default:
				break
			}
		}
	}

	// Round once after source-over when a solid, opaque backdrop covers
	// the entire raster. Never bake in a masked or partially covered edge.
	static func opaqueBackground(_ rect: SVGRectData?, covering area: CGRect, transform: CGAffineTransform) -> Color? {
		guard let rect, rect.rx == 0, rect.ry == 0 else { return nil }
		let a = rect.attributes
		guard a.visibility == .visible, a.display != .none, a.opacity == 1, a.fillOpacity == 1,
			a.transform == .identity, a.maskID == nil, a.clipPath == .none, a.filterID == nil,
			a.stroke == .none, a.markerStart == .none, a.markerMid == .none, a.markerEnd == .none,
			let fill = SVGRasterSurface.color(a.fill, current: a.color), fill.alpha == 1,
			CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height).applying(transform).contains(area)
		else { return nil }
		return fill
	}

	/// Round to straight RGBA8 first. Applying opacity to a floating
	/// component before rounding alpha changes the premultiplied color.
	static func pixel(_ color: Color, opacity: Double = 1) -> Pixel {
		func byte(_ n: Double) -> Int { Int((min(1, max(0, n)) * 255).rounded()) }
		let alpha = byte(color.alpha * opacity)
		func premultiply(_ c: Double) -> UInt8 { UInt8((byte(c) * alpha + 127) / 255) }
		return .init(premultiply(color.red), premultiply(color.green), premultiply(color.blue), UInt8(alpha))
	}

	/// Adjacent edge samples interpolate before the final shift.
	/// A translucent paint leaves some background even at full coverage.
	static func blend(_ rgb: SIMD4<UInt16>, over background: Pixel, coverage: UInt8, paired: Bool) -> Pixel {
		let back = SIMD4<UInt16>(truncatingIfNeeded: background)
		let a = UInt16(coverage)
		if paired {
			let scale = rgb.w == 255 ? a + (a >> 7) : a + 1
			let remainder = 256 - rgb.w * scale / 255
			return Pixel(truncatingIfNeeded: ((rgb &* scale) &+ (back &* remainder)) &>> 8)
		}
		let source = (rgb &* (a + 1)) &>> 8
		return Pixel(truncatingIfNeeded: source &+ ((back &* (256 - source.w)) &>> 8))
	}

	static func color(_ paint: SVGPaint, current: Color) -> Color? {
		switch paint {
		case .none: .clear
		case .currentColor: current
		case .color(let value): value
		default: nil
		}
	}

	/// Composite the finished layer once. Applying its opacity to the
	/// paint instead changes both overlapping glyphs and rounding at edges.
	func composite(_ layer: Self, opacity: Double) {
		let area = rect.intersection(layer.rect)
		guard !area.isEmpty, opacity > 0 else { return }
		let amount = UInt16((min(1, opacity) * 255).rounded()) + 1
		let dx = Int(area.minX - rect.minX), dy = Int(area.minY - rect.minY)
		let sx = Int(area.minX - layer.rect.minX), sy = Int(area.minY - layer.rect.minY)
		layer.withPixels { source in
			withPixels { destination in
				for y in 0..<Int(area.height) {
					let start = (sy + y) * layer.raster.width + sx
					let output = (dy + y) * raster.width + dx
					for x in 0..<Int(area.width) where source[start + x].w != 0 {
						let foreground = SIMD4<UInt16>(truncatingIfNeeded: source[start + x])
						let background = SIMD4<UInt16>(truncatingIfNeeded: destination[output + x])
						let remaining = 256 - foreground.w * amount / 255
						let blended = (foreground &* amount) &+ (background &* remaining)
						destination[output + x] = Pixel(truncatingIfNeeded: blended &>> 8)
					}
				}
			}
		}
	}
}

extension SVGPaintAttributes {
	func applyStrokeStyle(to context: CGContext) {
		context.setLineWidth(strokeWidth)
		context.setLineCap(strokeLineCap.cgLineCap)
		context.setLineJoin(strokeLineJoin.cgLineJoin)
		context.setMiterLimit(strokeMiterLimit)
		context.setLineDash(phase: strokeDashOffset, lengths: strokeDashArray.map { CGFloat($0) })
	}
}
