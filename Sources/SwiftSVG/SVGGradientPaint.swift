import CoreGraphics
import Foundation
import SwiftUI

/// Sample SVG paint servers at device pixel centers. Gradient units and
/// transforms affect both circles, including an off-center focal circle.
struct SVGGradientPaint {
	private enum Geometry {
		case line(SIMD2<Float>, Float)
		case circles(CGPoint, Double, CGPoint, Double)
		case solid

		func sampler(device: CGAffineTransform) -> (CGPoint) -> Double? {
			let inverse = device.inverted()
			switch self {
			case .solid: return { _ in 1 }
			case .line(let axis, let bias):
				let base = SVGRasterProjection(inverting: device)
				let map = base.followed(byX: .init(axis.x, 0), y: .init(axis.y, 0), offset: .init(bias, 0))
				return { Double(map($0).x) }
			case .circles(let focus, let start, let center, let end):
				let base = SVGRasterProjection(inverting: device)
				let r0 = Float(start), r1 = Float(end)
				let f = SIMD2(Float(focus.x), Float(focus.y))
				let v = SIMD2(Float(center.x), Float(center.y)) - f

				// For concentric circles sample a single normalized radius
				// and remap the active interval, including shrinking gradients.
				if focus == center, r0 != r1 {
					let radius = max(r0, r1), inv = 1 / radius
					let map = base.followed(byX: .init(inv, 0), y: .init(0, inv), offset: -f * inv)
					let scale = radius / (r1 - r0), bias = -r0 / (r1 - r0)
					return {
						let p = map($0)
						return Double(bias.addingProduct(sqrt(p.x * p.x + p.y * p.y), scale))
					}
				}

				// An interior focus and zero starting radius always yield
				// one positive root. Rotate the center line onto the x-axis
				// and complete the square before visiting individual pixels.
				let distance = sqrt(v.x * v.x + v.y * v.y)
				if start == 0, distance > 0, r1 > distance {
					let ratio = r1 / distance
					let k = ratio * ratio - 1
					let axis = v / (distance * distance)
					let u = SIMD2(axis.x, -axis.y), w = SIMD2(axis.y, axis.x)
					let stretch = SIMD2(ratio / k, 1 / sqrt(k))
					let map = base.followed(byX: u * stretch, y: w * stretch,
											offset: -(u * f.x + w * f.y) * stretch)
					let shift = 1 / ratio
					return {
						let p = map($0)
						return Double(sqrt(p.x * p.x + p.y * p.y) - p.x * shift)
					}
				}

				let dx = center.x - focus.x, dy = center.y - focus.y, dr = end - start
				return { point in
					let p = point.applying(inverse)
					let x = p.x - focus.x, y = p.y - focus.y
					// |p - (focus + t * delta)|² = (start + t * dr)²
					let a = dx * dx + dy * dy - dr * dr
					let b = x * dx + y * dy + start * dr
					let c = x * x + y * y - start * start
					if a == 0 {
						guard b != 0 else { return nil }
						let t = c / (2 * b)
						return start + t * dr >= 0 ? t : nil
					}
					let det = b * b - a * c
					guard det >= 0 else { return nil }
					let root = sqrt(det)
					let t0 = (b - root) / a, t1 = (b + root) / a
					// Where two positive-radius circles intersect the same
					// sample, the later circle paints over the earlier one.
					let later = max(t0, t1)
					if start + later * dr >= 0 { return later }
					let earlier = min(t0, t1)
					return start + earlier * dr >= 0 ? earlier : nil
				}
			}
		}
	}

	private struct Stop {
		let offset: Double
		let color: SIMD4<Float>
	}

	private let geometry: Geometry
	private let transform: CGAffineTransform
	private let spread: SVGGradientSpreadMethod
	private let stops: [Stop]
	private let linear: Bool

	init?(_ paint: SVGPaint, bounds: Rect, defs: SVGDefs) {
		let id: String
		switch paint {
		case .url(let raw), .urlWithFallback(let raw, _):
			id = raw.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
		default: return nil
		}
		let matrix: CGAffineTransform
		let units: SVGGradientUnits
		if let g = defs.linearGradients[id] {
			let start = SIMD2(Float(g.x1), Float(g.y1))
			let delta = SIMD2(Float(g.x2), Float(g.y2)) - start
			let length = sqrt(delta.x * delta.x + delta.y * delta.y)
			if length > 0, length.isFinite {
				// Rotate about the first stop before normalizing the distance.
				// Keep the same precision for the axis and its translation.
				let scale = 1 / length, unit = delta * scale
				let pivot = (1 - unit.x) * start.x - unit.y * start.y
				geometry = .line(unit * scale, (pivot - start.x) * scale)
			} else {
				geometry = .solid
			}
			spread = g.spreadMethod
			linear = g.colorInterpolation == .linearRGB
			units = g.gradientUnits
			matrix = g.gradientTransform.cgAffineTransform
		} else if let g = defs.radialGradients[id] {
			let x = g.fx ?? g.cx, y = g.fy ?? g.cy
			geometry = g.r == g.fr && x == g.cx && y == g.cy
				? .solid : .circles(CGPoint(x: x, y: y), g.fr, CGPoint(x: g.cx, y: g.cy), g.r)
			spread = g.spreadMethod
			linear = g.colorInterpolation == .linearRGB
			units = g.gradientUnits
			matrix = g.gradientTransform.cgAffineTransform
		} else { return nil }

		if units == .objectBoundingBox {
			guard bounds.width > 0, bounds.height > 0 else { return nil }
			let box = CGAffineTransform(a: bounds.width, b: 0, c: 0, d: bounds.height, tx: bounds.x, ty: bounds.y)
			transform = matrix.concatenating(box)
		} else {
			transform = matrix
		}
		let raw = Self.resolveStops(id, defs: defs)
		guard !raw.isEmpty else { return nil }
		let useLinear = linear
		func component(_ value: Double) -> Double {
			let c = min(1, max(0, value))
			guard useLinear else { return c }
			return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
		}
		var last = 0.0
		stops = raw.map {
			let c = $0.color
			last = max(last, min(1, $0.offset))
			return Stop(offset: last, color: SIMD4<Float>(SIMD4<Double>(component(c.red), component(c.green), component(c.blue),
												 min(1, max(0, c.alpha * $0.opacity)))))
		}
	}

	private static func resolveStops(_ id: String, defs: SVGDefs) -> [SVGGradientStop] {
		var visited = Set<String>()
		var current: String? = id
		while let name = current, visited.insert(name).inserted {
			if let gradient = defs.linearGradients[name] {
				if !gradient.stops.isEmpty { return gradient.stops }
				current = gradient.href
			} else if let gradient = defs.radialGradients[name] {
				if !gradient.stops.isEmpty { return gradient.stops }
				current = gradient.href
			} else { break }
		}
		return []
	}

	func draw(_ path: SwiftUI.Path, opacity: Double, style: FillStyle, backdrop: SVGRectData? = nil,
			  in context: GraphicsContext) -> Bool {
		guard let surface = SVGRasterSurface(region: path.boundingRect, in: context, allowRotation: true) else { return false }
		let device = transform.concatenating(surface.transform)
		let determinant = device.a * device.d - device.b * device.c
		guard determinant.isFinite, determinant != 0 else { return true }
		let parameter = geometry.sampler(device: device)
		let width = surface.raster.width, height = surface.raster.height
		let left = surface.rect.minX, top = surface.rect.minY
		let phaseX = Int(left.truncatingRemainder(dividingBy: 8))
		let phaseY = Int(top.truncatingRemainder(dividingBy: 8))
		// Dither only the source. Composite against a known opaque
		// sibling before rounding the premultiplied components to bytes.
		let bg = SVGRasterSurface.opaqueBackground(backdrop, covering: surface.rect, transform: surface.transform)
		let target = SIMD4<Float>(SVGRasterSurface.pixel(bg ?? .clear)) * (1 / 255)
		let paintOpacity = Float(min(1, max(0, opacity)))
		surface.withPixels { pixels in
			for y in 0..<height {
				for x in 0..<width {
					let p = CGPoint(x: left + CGFloat(x) + 0.5, y: top + CGFloat(y) + 0.5)
					guard let t = parameter(p), t.isFinite else { continue }
					let color = interpolate(t)
					let dither = Self.dither(x + phaseX, y + phaseY)
					let alpha = color.w * paintOpacity
					func channel(_ c: Float, _ dest: Float) -> UInt8 {
						let encoded = linear ? SVGFilterColor.encode(c) : c
						let value = (encoded * alpha).addingProduct(dither, 1 / 255)
						let output = min(alpha, max(0, value)).addingProduct(1 - alpha, dest)
						return UInt8(clamping: Int((output * 255).rounded(.toNearestOrEven)))
					}
					pixels[y * width + x] = .init(channel(color.x, target.x), channel(color.y, target.y),
						channel(color.z, target.z), bg == nil ? UInt8((alpha * 255).rounded(.toNearestOrEven)) : 255)
				}
			}
		}
		var output = context
		output.clip(to: path, style: style)
		return surface.draw(in: output, opacity: 1)
	}

	private func interpolate(_ position: Double) -> SIMD4<Float> {
		let t: Double
		if case .solid = geometry { return stops[stops.count - 1].color }
		switch spread {
		case .pad: t = position
		case .repeat: t = position - floor(position)
		case .reflect: t = 1 - abs(abs(position.truncatingRemainder(dividingBy: 2)) - 1)
		}
		// Upper bound keeps a hard stop when consecutive offsets coincide.
		var left = 0, right = stops.count
		while left < right {
			let middle = (left + right) / 2
			if stops[middle].offset <= t { left = middle + 1 } else { right = middle }
		}
		if left == 0 { return stops[0].color }
		if left == stops.count { return stops[left - 1].color }
		let a = stops[left - 1], b = stops[left]
		let f = Float((t - a.offset) / (b.offset - a.offset))
		return a.color.addingProduct(b.color - a.color, SIMD4(repeating: f))
	}

	// Centered 8×8 Bayer pattern, anchored to the device origin. This
	// avoids banding without seeding noise or depending on capture order.
	private static func dither(_ x: Int, _ y: Int) -> Float {
		let bits = x ^ y
		let rank = (bits & 1) * 32 + (x & 1) * 16 + (bits & 2) * 4 + (x & 2) * 2 + (bits & 4) / 2 + (x & 4) / 4
		return (Float(rank) - 31.5) / 64
	}
}
