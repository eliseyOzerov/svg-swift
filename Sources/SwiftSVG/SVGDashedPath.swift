import CoreGraphics
import Foundation

/// Cut a stroke into dashes without flattening the painted curves.
/// The distance table locates endpoints only. Each piece keeps the
/// original Bézier order, controls and endpoint tangents.
struct SVGDashedPath {
	private typealias V = SIMD2<Float>

	private struct Curve {
		let from: V
		let to: V
		var first: V?
		var second: V?

		func split(_ t: Float) -> (Self, Self) {
			func blend(_ a: V, _ b: V) -> V { a + (b - a) * t }
			guard let first else {
				let cut = blend(from, to)
				return (Self(from: from, to: cut), Self(from: cut, to: to))
			}
			let a = blend(from, first)
			guard let second else {
				let b = blend(first, to), cut = blend(a, b)
				return (Self(from: from, to: cut, first: a), Self(from: cut, to: to, first: b))
			}
			let b = blend(first, second), c = blend(second, to)
			let d = blend(a, b), e = blend(b, c), cut = blend(d, e)
			return (Self(from: from, to: cut, first: a, second: d),
					Self(from: cut, to: to, first: e, second: c))
		}

		func section(_ start: Float, _ end: Float) -> Self {
			// Interpolate line endpoints from the same reference.
			// Splitting the remainder twice shifts exact pixel ties.
			if first == nil {
				let delta = to - from
				return Self(from: from + delta * start, to: end == 1 ? to : from + delta * end)
			}
			let tail = start == 0 ? self : split(start).1
			if start >= end { return Self(from: tail.from, to: tail.from) }
			return end == 1 ? tail : tail.split((end - start) / (1 - start)).0
		}

		func append(to path: inout Path, move: Bool) {
			func point(_ v: V) -> Point { Point(Double(v.x), Double(v.y)) }
			if move { path.move(to: point(from)) }
			if let first, let second {
				path.curve(to: point(to), control1: point(first), control2: point(second))
			} else if let first {
				path.quadCurve(to: point(to), control: point(first))
			} else { path.line(to: point(to)) }
		}

		func deviation() -> Float {
			func norm(_ v: V) -> Float { max(abs(v.x), abs(v.y)) }
			guard let first else { return 0 }
			guard let second else { return norm(first * 0.5 - (from + to) * 0.25) }
			let delta = to - from
			return max(norm(first - (from + delta * (1.0 / 3))), norm(second - (from + delta * (2.0 / 3))))
		}
	}

	private struct Sample {
		let index: Int
		let distance: Float
		let t: Float
	}

	private struct Contour {
		var curves: [Curve] = []
		var samples: [Sample] = []
		var length: Float { samples.last?.distance ?? 0 }

		mutating func measure(_ part: Curve, tolerance: Float, start: Float = 0, end: Float = 1,
							  depth: Int = 0, budget: inout Int) -> Bool {
			guard budget > 0 else { return false }
			budget -= 1
			if depth < 8, part.deviation() > tolerance {
				let (a, b) = part.split(0.5), mid = (start + end) / 2
				guard measure(a, tolerance: tolerance, start: start, end: mid, depth: depth + 1,
							  budget: &budget) else { return false }
				return measure(b, tolerance: tolerance, start: mid, end: end, depth: depth + 1, budget: &budget)
			}
			let delta = part.to - part.from
			let distance = length + (delta.x * delta.x + delta.y * delta.y).squareRoot()
			guard distance.isFinite else { return false }
			if distance > length {
				samples.append(Sample(index: curves.count, distance: distance, t: end))
			}
			return true
		}

		func locate(_ d: Float) -> (Int, Float) {
			var lo = 0, hi = samples.count - 1
			while lo < hi {
				let mid = (lo + hi) / 2
				if samples[mid].distance < d { lo = mid + 1 } else { hi = mid }
			}
			let next = samples[lo]
			let prior = lo == 0 ? nil : samples[lo - 1]
			let start = prior?.distance ?? 0
			let t = prior?.index == next.index ? prior?.t ?? 0 : 0
			let at = t + (next.t - t) * (d - start) / (next.distance - start)
			return (next.index, min(1, max(0, at)))
		}

		func emit(_ a: Float, _ b: Float, move: Bool, into result: inout Path) -> Bool {
			let (first, t) = locate(a)
			let (last, u) = locate(b)
			guard first <= last, last - first + result.commands.count < 8192 else { return false }
			for i in first...last {
				let start: Float = i == first ? t : 0
				let end: Float = i == last ? u : 1
				curves[i].section(start, end).append(to: &result, move: move && i == first)
			}
			return true
		}
	}

	private let pattern: [Float]
	private let first: Int
	private let remaining: Float
	private let tolerance: Float

	init?(_ attributes: SVGPaintAttributes, scale: Double) {
		let intervals = attributes.strokeDashArray
		guard intervals.count <= 4096, attributes.strokeDashOffset.isFinite, scale.isFinite, scale > 0 else { return nil }
		let lengths = intervals.map(Float.init)
		pattern = lengths.count.isMultiple(of: 2) ? lengths : lengths + lengths
		let period = pattern.reduce(0, +)
		guard period.isFinite, period > 0, pattern.allSatisfy({ $0 >= 0 }) else { return nil }
		var phase = Float(attributes.strokeDashOffset).truncatingRemainder(dividingBy: period)
		guard phase.isFinite else { return nil }
		if phase < 0 { phase += period }
		var index = 0
		while index < pattern.count, phase > 0, phase >= pattern[index] {
			phase -= pattern[index]
			index += 1
		}
		first = index % pattern.count
		remaining = index == pattern.count ? pattern[0] : pattern[first] - phase
		tolerance = 0.5 / Float(scale)
	}

	private func cut(_ contour: Contour, closed: Bool, into result: inout Path, budget: inout Int) -> Bool {
		guard contour.length > 0 else { return true }
		let length = Double(contour.length)
		var d = 0.0, left = Double(remaining)
		var index = first
		var drawing = false
		// Defer the first dash on a ring so its join can cross the seam.
		var deferStart = closed
		while d < length {
			guard budget > 0 else { return false }
			budget -= 1
			drawing = !deferStart && index.isMultiple(of: 2)
			if drawing, !contour.emit(Float(d), Float(min(length, d + left)), move: true, into: &result) { return false }
			deferStart = false
			d += left
			index = (index + 1) % pattern.count
			left = Double(pattern[index])
		}
		if closed, first.isMultiple(of: 2) {
			return contour.emit(0, min(remaining, contour.length), move: !drawing, into: &result)
		}
		return true
	}

	func apply(to path: Path) -> Path? {
		var result = Path()
		var contour = Contour()
		var start = V.zero, previous = V.zero
		var budget = 8192, steps = 65_536
		func v(_ p: Point) -> V { V(Float(p.x), Float(p.y)) }
		for command in path.commands {
			guard steps > 0 else { return nil }
			let curve: Curve
			switch command {
			case .move(let p):
				guard cut(contour, closed: false, into: &result, budget: &budget) else { return nil }
				contour = Contour()
				start = v(p)
				previous = start
				continue
			case .line(let point): curve = Curve(from: previous, to: v(point))
			case .quad(let point, let c): curve = Curve(from: previous, to: v(point), first: v(c))
			case .cubic(let point, let a, let b): curve = Curve(from: previous, to: v(point), first: v(a), second: v(b))
			case .close: curve = Curve(from: previous, to: start)
			default: return nil
			}
			let prior = contour.length
			guard contour.measure(curve, tolerance: tolerance, budget: &steps) else { return nil }
			if contour.length > prior { contour.curves.append(curve) }
			previous = curve.to
			if case .close = command {
				guard cut(contour, closed: true, into: &result, budget: &budget) else { return nil }
				contour = Contour()
			}
		}
		guard cut(contour, closed: false, into: &result, budget: &budget) else { return nil }
		return result
	}
}
