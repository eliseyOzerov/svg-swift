import Foundation

extension SVGStrokeContour {
	/// The parallel curve of a Bézier is generally not another Bézier.
	/// Fit short quadratics to the offset, preserving the endpoint tangents.
	/// Limit the deviation along the centerline normal in device pixels.
	struct Bezier {
		let from: V
		let first: V
		let second: V?
		let to: V
		let weight: Double

		func sample(_ t: Double) -> (position: V, tangent: V) {
			func blend(_ a: V, _ b: V) -> V { a + (b - a) * t }
			if weight != 1 {
				// Evaluate homogeneous quadratic coordinates in the same
				// single precision as the input curve. Even the endpoint
				// can land just below a fixed-point scan boundary.
				let a = SIMD2<Float>(from), b = SIMD2<Float>(first), c = SIMD2<Float>(to)
				let w = Float(weight), u = Float(t)
				let weighted = b * w
				let linear = (weighted - a) * 2
				let quadratic = c - weighted * 2 + a
				let k = 2 * (w - 1)
				let divisor = (k - k * u) * u + 1
				let p = ((quadratic * u + linear) * u + a) / divisor

				// The derivative of the quotient has a positive scalar
				// denominator, which drops out when normalizing.
				let chord = c - a, initial = (b - a) * w
				let direction = chord - initial - initial
				let tangent = ((chord * w - chord) * u + direction) * u + initial
				return (V(p), V(tangent))
			}
			let a = blend(from, first)
			if let second {
				let b = blend(first, second), c = blend(second, to)
				let p = blend(a, b), q = blend(b, c)
				return (blend(p, q), q - p)
			}
			let b = blend(first, to)
			return (blend(a, b), b - a)
		}
	}

	private struct Sample {
		let offset: V
		let tangent: V
	}

	private func roots(_ a: Double, _ b: Double, _ c: Double) -> [Double] {
		if a == 0 { return b == 0 ? [] : [-c / b] }
		let discriminant = b * b - 4 * a * c
		if discriminant < 0 { return [] }
		if discriminant == 0 { return [-b / (2 * a)] }
		let q = -0.5 * (b + (b < 0 ? -1 : 1) * sqrt(discriminant))
		return [q / a, c / q].sorted()
	}

	/// An inflection can have matching endpoint tangents and an arbitrarily
	/// large excursion between them. Split the centerline there first.
	private func intervals(_ curve: Bezier) -> [Double] {
		guard let second = curve.second else { return [0, 1] }
		let u = curve.first - curve.from
		let v = second - curve.first - u
		let w = curve.to - second - (second - curve.first) - v
		let inflections = roots(cross(v, w), cross(u, w), cross(u, v))
		return [0] + inflections.filter { $0 > 0 && $0 < 1 } + [1]
	}

	private func acceptable(_ a: V, _ b: V, _ c: V, near p: Sample, tolerance: Double) -> Bool {
		if dot(b - a, b - c) > 0 { return false }
		let middle = (a + b * 2 + c) / 4
		let residual = middle - p.offset
		if dot(residual, residual) <= tolerance * tolerance { return true }

		// If midpoint speeds differ, compare on the normal through the
		// true offset instead. Tighten the bound away from the midpoint.
		let u = a + c - b * 2
		let v = (b - a) * 2
		let candidates = roots(dot(u, p.tangent), dot(v, p.tangent), dot(a - p.offset, p.tangent))
			.filter { $0 >= 0 && $0 <= 1 }
		guard candidates.count == 1, let t = candidates.first else { return false }
		let distance = a + (v + u * t) * t - p.offset
		let limit = tolerance * (1 - 2 * abs(t - 0.5))
		return dot(distance, distance) <= limit * limit
	}

	private func conicControl(_ a: Sample, _ b: Sample) -> V? {
		typealias P = SIMD2<Float>
		func cross(_ a: P, _ b: P) -> Float { a.x * b.y - a.y * b.x }
		let start = P(a.offset), end = P(b.offset)
		let u = P(a.tangent), v = P(b.tangent)
		let determinant = cross(u, v)
		guard determinant != 0 else { return nil }
		let t = cross(v, start - end) / determinant
		return V(start + u * t)
	}

	func appendOffset(_ segment: Segment, sign: Double, to points: inout [Vertex]) -> Bool {
		guard let curve = segment.curve else {
			points.append(Vertex(segment.to + normal(segment.exit) * (radius * sign)))
			return true
		}
		let zoom = strokeScale ?? max(hypot(transform.a, transform.b), hypot(transform.c, transform.d))
		guard zoom.isFinite, zoom > 0 else { return false }
		let tolerance = 0.25 / zoom

		func sample(_ t: Double) -> Sample? {
			let (position, tangent) = curve.sample(t)
			if curve.weight != 1 {
				let length = hypot(tangent.x, tangent.y)
				guard length > 1e-10, length.isFinite else { return nil }
				let scaled = V(SIMD2<Float>(tangent * (radius / length)))
				let point = V(SIMD2<Float>(position + normal(scaled) * sign))
				return Sample(offset: point, tangent: scaled)
			}
			let direction: V
			if t == 0 { direction = segment.entry }
			else if t == 1 { direction = segment.exit }
			else {
				let length = hypot(tangent.x, tangent.y)
				guard length > 1e-10, length.isFinite else { return nil }
				direction = tangent / length
			}
			return Sample(offset: position + normal(direction) * (radius * sign), tangent: direction)
		}

		let breaks = intervals(curve)
		var queue = Array(zip(breaks, breaks.dropFirst()).reversed())
		while let (lower, upper) = queue.popLast() {
			let center = (lower + upper) / 2
			guard points.count < 4096, upper - lower > 1e-9, queue.count <= 32,
				  let a = sample(lower), let b = sample(upper), let m = sample(center) else { return false }
			let chord = b.offset - a.offset
			let denominator = cross(a.tangent, b.tangent)
			let da = cross(chord, b.tangent), db = cross(chord, a.tangent)
			if denominator != 0, (da < 0) != (db < 0) {
				let control: V
				if curve.weight != 1, let projected = conicControl(a, b) { control = projected }
				else { control = a.offset + a.tangent * (da / denominator) }
				if acceptable(a.offset, control, b.offset, near: m, tolerance: tolerance) {
					points.append(Vertex(b.offset, via: control))
					continue
				}
			} else if max(abs(da), abs(db)) <= tolerance, dot(a.tangent, b.tangent) >= 0 {
				let displacement = cross(m.offset - a.offset, a.tangent)
				if abs(displacement) <= tolerance {
					points.append(Vertex(b.offset))
					continue
				}
			}
			queue.append((center, upper))
			queue.append((lower, center))
		}
		return true
	}
}
