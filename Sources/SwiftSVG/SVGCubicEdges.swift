import CoreGraphics
import Foundation

/// A Bézier edge is split at extrema before stepping. This prevents a
/// horizontal tangent from being skipped when a curve doubles back.
struct SVGCubicCurve {
	typealias V = SIMD2<Float>
	var a, b, c, d: V

	init(_ a: V, _ b: V, _ c: V, _ d: V) {
		self.a = a
		self.b = b
		self.c = c
		self.d = d
	}

	/// A convex control polygon can be walked as two continuous sides.
	/// Multiple contours and reversals require winding accumulation.
	static func isConvex(_ path: CGPath) -> Bool {
		var vertices: [V] = []
		var contours = 0
		path.applyWithBlock { item in
			let n: Int
			switch item.pointee.type {
			case .moveToPoint: contours += 1; n = 1
			case .addLineToPoint: n = 1
			case .addQuadCurveToPoint: n = 2
			case .addCurveToPoint: n = 3
			default: return
			}
			for i in 0..<n {
				let p = item.pointee.points[i]
				let v = V(Float(p.x), Float(p.y))
				if vertices.last != v { vertices.append(v) }
			}
		}
		guard contours == 1, vertices.count >= 3 else { return false }
		if vertices.last == vertices.first { vertices.removeLast() }
		guard SVGRoundedCoverage.consistentTurns(vertices) else { return false }
		guard var last = vertices.last else { return false }
		var changes = 0, direction = 0, initial = 0
		for p in vertices {
			if p.y != last.y {
				let next = p.y > last.y ? 1 : -1
				if direction != 0 && direction != next { changes += 1 }
				if initial == 0 { initial = next }
				direction = next
			}
			last = p
		}
		return changes + (direction == initial ? 0 : 1) == 2
	}

	func split(_ t: Float) -> (Self, Self) {
		func mix(_ p: V, _ q: V) -> V { p + (q - p) * t }
		let left = mix(a, b), middle = mix(b, c), right = mix(c, d)
		let u = mix(left, middle), v = mix(middle, right), join = mix(u, v)
		return (Self(a, left, u, join), Self(join, v, right, d))
	}

	private func extrema(_ axis: Int) -> [Float] {
		let p = a[axis], q = b[axis], r = c[axis], s = d[axis]
		let u = s - p + 3 * (q - r)
		let v = 2 * (p - q - q + r)
		let w = q - p
		if u == 0 {
			let root = -w / v
			return root > 0 && root < 1 ? [root] : []
		}
		let disc = Double(v) * Double(v) - 4 * Double(u) * Double(w)
		guard disc >= 0 else { return [] }
		let root = Float(sqrt(disc))
		let h = -(v + (v < 0 ? -root : root)) / 2
		let first = h / u, second = w / h
		if first == second { return first > 0 && first < 1 ? [first] : [] }
		return [first, second].filter { $0 > 0 && $0 < 1 }.sorted()
	}

	func monotone(axis: Int = 1, _ emit: (Self) -> Void) {
		var tail = self
		var previous: Float = 0
		for root in extrema(axis) {
			let t = (root - previous) / (1 - previous)
			var (left, right) = tail.split(t)
			left.c[axis] = left.d[axis]
			right.b[axis] = right.a[axis]
			emit(left)
			tail = right
			previous = root
		}
		emit(tail)
	}

	private var reversed: Self { Self(d, c, b, a) }

	/// Called only on a strictly increasing interval. Bisection avoids
	/// dividing by a near-zero derivative at a grazing intersection.
	private func cut(axis: Int, at target: Float) -> (Self, Self) {
		let low = Double(a[axis]), high = Double(d[axis])
		let u = Double(b[axis]), v = Double(c[axis])
		var start = 0.0, end = 1.0
		for _ in 0..<40 {
			let t = (start + end) / 2, s = 1 - t
			let x = s * s * (low * s + 3 * t * u) + t * t * (3 * s * v + high * t)
			if x < Double(target) { start = t } else { end = t }
		}
		var (left, right) = split(Float((start + end) / 2))
		left.d[axis] = target
		right.a[axis] = target
		left.c[axis] = min(left.c[axis], target)
		right.b[axis] = max(right.b[axis], target)
		return (left, right)
	}

	/// Clip a y-monotone piece. The parts outside the horizontal
	/// window become vertical edges to preserve winding and holes.
	func clipped(to window: CGRect, retainRight: Bool, emit: (Self, Float?) -> Void) -> Bool {
		let top = Float(window.minY), bottom = Float(window.maxY)
		let left = Float(window.minX), right = Float(window.maxX)
		var culled = false
		monotone(axis: 0) { part in
			var backward = part.a.y > part.d.y
			var piece = backward ? part.reversed : part
			guard piece.a.y < bottom, piece.d.y > top else { return }
			if piece.a.y < top { piece = piece.cut(axis: 1, at: top).1 }
			if piece.d.y > bottom { piece = piece.cut(axis: 1, at: bottom).0 }
			if piece.a.x > piece.d.x {
				backward.toggle()
				piece = piece.reversed
			}
			func push(_ p: Self, side: Float? = nil) { emit(backward ? p.reversed : p, side) }
			if piece.d.x <= left { push(piece, side: left); return }
			if piece.a.x >= right {
				if retainRight { push(piece, side: right) } else { culled = true }
				return
			}
			if piece.a.x < left {
				let split = piece.cut(axis: 0, at: left)
				push(split.0, side: left)
				piece = split.1
			}
			if piece.d.x > right {
				let split = piece.cut(axis: 0, at: right)
				push(split.0)
				push(split.1, side: right)
			} else {
				push(piece)
			}
		}
		return culled
	}

	/// Approximate the larger deviation from the chord at 1/3 and
	/// 2/3. Each subdivision roughly quarters this error. The cap bounds
	/// the memory and work spent on a single monotone piece.
	private func subdivisions(_ p: SIMD2<Int>, _ q: SIMD2<Int>, _ r: SIMD2<Int>, _ s: SIMD2<Int>) -> Int {
		func difference(_ a: Int, _ b: Int, _ c: Int, _ d: Int) -> Int {
			let first = ((8 * a - 15 * b + 6 * c + d) * 19) >> 9
			let last = ((a + 6 * b - 15 * c + 8 * d) * 19) >> 9
			return max(abs(first), abs(last))
		}
		let x = difference(p.x, q.x, r.x, s.x), y = difference(p.y, q.y, r.y, s.y)
		let estimate = (max(x, y) + min(x, y) / 2 + 16) >> 5
		let bits = Int.bitWidth - estimate.leadingZeroBitCount
		return min(6, bits / 2 + 1)
	}

	/// Advance the cubic polynomial with finite differences. Coordinates
	/// start in 24.8, intersections in 16.16. Only y is snapped to the
	/// quarter-pixel grid. It does not feed back into the coefficients.
	func lines(origin: CGPoint) -> [SVGQuadraticEdge] {
		typealias I = SIMD2<Int>
		func grid(_ p: V) -> I {
			I(Int(p.x * 256) - Int(origin.x) * 256, Int(p.y * 256) - Int(origin.y) * 256)
		}
		let down = a.y < d.y
		let p = grid(down ? a : d), q = grid(down ? b : c)
		let r = grid(down ? c : b), s = grid(down ? d : a)
		var row = (p.y + 32) >> 6
		let end = (s.y + 32) >> 6
		guard row < end else { return [] }
		let shift = subdivisions(p, q, r, s)
		let steps = 1 << shift
		let precision = max(6, 10 - shift)
		let bias = shift + precision - 10
		let linear = ((q &- p) &* 3) &<< precision
		let square = ((p &- q &- q &+ r) &* 3) &<< precision
		let cube = (s &- p &+ (q &- r) &* 3) &<< precision
		let change = (cube &* 3) &>> (shift - 1)
		var first = (linear &+ (square &>> shift) &+ (cube &>> (2 * shift))) &>> 2
		var second = (square &* 2 &+ change) &>> 2
		let third = change &>> 2
		var point = I(p.x << 8, row << 14)
		var pieces: [SVGQuadraticEdge] = []
		var previousX = point.x
		for i in 1...steps {
			let last = i == steps
			let before = point
			if last {
				point = I(s.x << 8, end << 14)
			} else {
				point = point &+ (first &>> bias)
				first = first &+ (second &>> shift)
				second = second &+ third
			}
			point.y = max(point.y, before.y)
			let next = min(end, (point.y + 8192) >> 14)
			guard next > row else { continue }
			let smooth = abs(first.x) / 2 >= abs(second.x) >> shift &&
				abs(first.y) / 2 >= abs(second.y) >> shift &&
				(first.y - (second.y >> shift)) >> bias >= 65536
			pieces.append(.cubic(x: before.x, top: row, end: next, target: point.x,
				skipped: before.x - previousX, smooth: last ? nil : smooth))
			previousX = point.x
			row = next
			if row == end { break }
		}
		return pieces
	}
}
