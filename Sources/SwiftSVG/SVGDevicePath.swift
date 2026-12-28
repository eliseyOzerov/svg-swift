import CoreGraphics
import Foundation

/// Internal render geometry. Only quadratic commands with an entry in
/// weights are rational. They must be projected before approximation.
struct SVGDevicePath {
	private typealias V = SIMD2<Float>
	let commands: [PathCommand]
	let weights: [Int: Float]

	struct ArcSegment {
		let end: Point
		let control: Point
		let weight: Float
	}

	/// Map the two endpoints onto a unit circle, choose the center on
	/// the requested side of the chord, then intersect the tangents.
	static func arc(from start: Point, to end: Point, rx: Double, ry: Double, rotation: Double,
					large: Bool, sweep: Bool) -> [ArcSegment]? {
		let a = V(Float(start.x), Float(start.y)), b = V(Float(end.x), Float(end.y))
		var radii = V(Float(rx), Float(ry))
		guard radii.x > 0, radii.y > 0, a != b else { return nil }
		let pi = Float(Double.pi)
		let angle = Float(rotation) * (pi / 180)
		func snapped(_ x: Float) -> Float { abs(x) < 1 / 4096 ? 0 : x }
		let cosine = snapped(cos(angle)), sine = snapped(sin(angle))
		func local(_ p: V, scale: V) -> V {
			V(cosine, -sine) * scale * p.x + V(sine, cosine) * scale * p.y
		}
		let half = local((a - b) / 2, scale: V(repeating: 1))
		let ratio = half * half / (radii * radii)
		let correction = ratio.x + ratio.y
		guard correction.isFinite else { return nil }
		if correction > 1 { radii *= sqrt(correction) }
		let p = local(a, scale: 1 / radii), q = local(b, scale: 1 / radii)
		let chord = q - p
		let length2 = chord.x * chord.x + chord.y * chord.y
		guard length2.isFinite, length2 > 0 else { return nil }
		let offset = sqrt(max(0, 1 / length2 - 0.25)) * (large == sweep ? -1 : 1)
		let center = (p + q) / 2 + V(-chord.y, chord.x) * offset
		func direction(_ point: V) -> Float {
			let v = point - center
			return atan2(v.y, v.x)
		}
		var theta = direction(p)
		var total = direction(q) - theta
		if sweep && total < 0 { total += 2 * pi }
		if !sweep && total > 0 { total -= 2 * pi }
		guard total.isFinite, abs(total) >= pi / 1_000_000 else { return nil }
		// At most 120 degrees per conic keeps its weight at least 1/2.
		let count = Int(ceil(abs(total) / (2 * pi / 3)))
		guard (1...4).contains(count) else { return nil }
		let step = total / Float(count)
		let tangent = tan(step / 2)
		let weight = sqrt((1 + cos(step)) / 2)
		let integral = abs(abs(step) - pi / 2) <= 1 / 4096 &&
			[radii.x, radii.y, b.x, b.y].allSatisfy { $0 == floor($0) }
		func map(_ position: V) -> Point {
			var v = V(cosine, sine) * radii.x * position.x + V(-sine, cosine) * radii.y * position.y
			if integral { v = (v + 0.5).rounded(.down) }
			return Point(Double(v.x), Double(v.y))
		}
		var segments: [ArcSegment] = []
		for i in 0..<count {
			theta += step
			let unit = V(snapped(cos(theta)), snapped(sin(theta)))
			let endpoint = unit + center
			let control = map(endpoint + V(unit.y, -unit.x) * tangent)
			let point = i + 1 == count ? end : map(endpoint)
			guard control.x.isFinite, control.y.isFinite, point.x.isFinite, point.y.isFinite else { return nil }
			segments.append(ArcSegment(end: point, control: control, weight: weight))
		}
		return segments
	}

	func projected(_ matrix: CGAffineTransform) -> CGPath? {
		guard commands.count <= 8192 else { return nil }
		let x = V(Float(matrix.a), Float(matrix.b))
		let y = V(Float(matrix.c), Float(matrix.d))
		let offset = V(Float(matrix.tx), Float(matrix.ty))
		func project(_ p: Point) -> V? {
			let value = x * Float(p.x) + y * Float(p.y) + offset
			return abs(value.x) < 32768 && abs(value.y) < 32768 ? value : nil
		}
		func point(_ v: V) -> CGPoint { CGPoint(x: CGFloat(v.x), y: CGFloat(v.y)) }
		let path = CGMutablePath()
		var current = V.zero, start = V.zero
		var budget = 8192
		for (index, command) in commands.enumerated() {
			guard budget > 0 else { return nil }
			switch command {
			case .move(let p):
				guard let device = project(p) else { return nil }
				current = device
				start = device
				path.move(to: point(device))
			case .line(let p):
				guard let device = project(p) else { return nil }
				path.addLine(to: point(device))
				current = device
			case .quad(let p, let control):
				guard let c = project(control), let device = project(p) else { return nil }
				SVGRoundedCoverage.conic(current, c, device, weight: weights[index] ?? 1) { _, handle, end in
					path.addQuadCurve(to: point(end), control: point(handle))
					budget -= 1
				}
				current = device
			case .cubic(let p, let a, let b):
				guard let c = project(a), let d = project(b), let device = project(p) else { return nil }
				path.addCurve(to: point(device), control1: point(c), control2: point(d))
				current = device
			case .close:
				path.closeSubpath()
				current = start
			default: return nil
			}
		}
		return budget >= 0 ? path : nil
	}
}
