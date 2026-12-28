import CoreGraphics
import Foundation

extension SVGTextPathGeometry {
	/// Coordinates before projection are arc length and signed baseline
	/// offset. A glyph with its midpoint on the path may overhang an end.
	func project(_ point: CGPoint) -> CGPoint {
		let distance = min(length, max(0, point.x))
		let p = sample(distance)
		let overhang = point.x - distance
		let c = cos(p.angle), s = sin(p.angle)
		return CGPoint(x: p.point.x + c * overhang - s * point.y, y: p.point.y + s * overhang + c * point.y)
	}

	/// Fit short Bézier segments to the projected glyph edges. Mapping
	/// only the corners of a horizontal bar would leave it straight.
	func stretch(_ path: CGPath, transform: CGAffineTransform, remaining: inout Int) -> CGPath? {
		typealias V = SIMD2<Double>
		guard remaining > 0 else { return nil }
		let output = CGMutablePath()
		var budget = min(remaining, 4096)
		let allowance = budget
		defer { remaining -= allowance - budget }
		var valid = true
		var pen = V.zero, start = V.zero
		func local(_ point: CGPoint) -> V {
			let p = point.applying(transform)
			return V(p.x, p.y)
		}
		func point(_ v: V) -> CGPoint { CGPoint(x: v.x, y: v.y) }
		func map(_ v: V) -> V {
			let p = project(point(v))
			if !p.x.isFinite || !p.y.isFinite { valid = false; return .zero }
			return V(p.x, p.y)
		}
		func add(_ end: V, first: V? = nil, second: V? = nil) {
			let origin = pen
			func location(_ t: Double) -> V {
				let s = 1 - t
				guard let first else { return map(origin * s + end * t) }
				let a = origin * s + first * t
				if let second {
					let b = first * s + second * t
					let c = second * s + end * t
					return map((a * s + b * t) * s + (b * s + c * t) * t)
				}
				return map(a * s + (first * s + end * t) * t)
			}
			func trace(_ a: Double, _ b: Double, _ p: V, _ q: V, _ depth: Int) {
				guard valid, budget > 0 else { valid = false; return }
				let mid = (a + b) / 2
				let center = location(mid)
				let control = center * 2 - (p + q) / 2
				if depth < 8 {
					let u = location((a + mid) / 2) - (p * 9 + control * 6 + q) / 16
					let v = location((mid + b) / 2) - (p + control * 6 + q * 9) / 16
					if max(abs(u.x), abs(u.y), abs(v.x), abs(v.y)) > 1.0 / 128 {
						trace(a, mid, p, center, depth + 1)
						trace(mid, b, center, q, depth + 1)
						return
					}
				}
				guard valid, control.x.isFinite, control.y.isFinite else { valid = false; return }
				budget -= 1
				output.addQuadCurve(to: point(q), control: point(control))
			}
			trace(0, 1, map(origin), map(end), 0)
			pen = end
		}
		path.applyWithBlock { item in
			guard valid, budget > 0 else { valid = false; return }
			let p = item.pointee.points
			switch item.pointee.type {
			case .moveToPoint:
				start = local(p[0])
				pen = start
				budget -= 1
				output.move(to: point(map(pen)))
			case .addLineToPoint: add(local(p[0]))
			case .addQuadCurveToPoint: add(local(p[1]), first: local(p[0]))
			case .addCurveToPoint: add(local(p[2]), first: local(p[0]), second: local(p[1]))
			case .closeSubpath:
				if pen != start { add(start) }
				output.closeSubpath()
			@unknown default: valid = false
			}
		}
		return valid && !output.isEmpty ? output : nil
	}
}
