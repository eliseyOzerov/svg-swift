import CoreGraphics
import Foundation

/// A monotone segment on the device grid. Keep the true curve and the
/// snapped intersections separate so rounding never feeds back into the
/// polynomial. Y is in quarter rows. X and slopes are 16.16 fixed point.
struct SVGQuadraticEdge {
	typealias Vector = SIMD2<Float>
	let x, top, end, slope, inverse: Int
	let smooth: Bool?
	enum Continuation {
		case quadratic(SIMD2<Int>)
		case cubic(skipped: Int, endpoint: Int?)
	}
	var continuation: Continuation?

	/// For a general contour the next segment starts at the x actually
	/// reached after integrating the previous bands. An independent
	/// re-evaluation can open a seam where two active edges meet.
	func continuing(at start: Int) -> Self {
		switch continuation {
		case .quadratic(let target) where start != x:
			return Self.project(x: start, top: top, end: end, target: target, smooth: smooth).edge
		case .cubic(let skipped, let endpoint):
			let left = start + skipped
			guard let endpoint else {
				return Self(x: left, top: top, end: end, slope: slope, inverse: inverse, smooth: smooth)
			}
			return Self.cubic(x: left, top: top, end: end, target: endpoint, skipped: 0, smooth: nil)
		default: return self
		}
	}

	static func cubic(x: Int, top: Int, end: Int, target: Int, skipped: Int, smooth: Bool?) -> Self {
		let dx = (target - x) >> 10, dy = (end - top) << 4
		let slope = (dx << 16) / dy
		let speed = abs(slope >> 10)
		let inverse = dx == 0 || slope == 0 ? Int(Int32.max)
			: (speed > 0 && speed < 1024 ? (64 << 16) / speed : abs(SVGTrapezoid.ratio(dy, dx)))
		return Self(x: x, top: top, end: end, slope: slope, inverse: inverse, smooth: smooth,
					continuation: .cubic(skipped: skipped, endpoint: smooth == nil ? target : nil))
	}

	private static func project(x: Int, top: Int, end: Int, target: SIMD2<Int>, smooth: Bool?)
		-> (edge: Self, nextX: Int) {
		let slope = SVGTrapezoid.ratio((target.x - x) >> 10, (target.y - (top << 14)) >> 10)
		let nextX = target.x - ((slope * (target.y - (end << 14))) >> 16)
		let dx = (nextX - x) >> 10, dy = (end - top) << 4
		let speed = abs(slope >> 10)
		let inverse = speed > 0 && speed < 1024 ? (64 << 16) / speed : abs(SVGTrapezoid.ratio(dy, dx))
		var edge = Self(x: x, top: top, end: end, slope: slope, inverse: inverse, smooth: smooth)
		edge.continuation = .quadratic(target)
		return (edge, nextX)
	}

	func x(at row: Int) -> Int { x + (((row - top) * slope) >> 2) }

	/// Advance to a whole row at a smooth join.
	static func smoothJoin(_ lines: [Self], at index: Int) -> Bool {
		guard index + 1 < lines.count else { return false }
		let current = lines[index]
		if let smooth = current.smooth { return smooth }
		let next = lines[index + 1]
		return abs(next.slope - current.slope) <= 65536 && next.end - next.top >= 4
	}

	/// Split an axis-monotone curve at a device boundary. Keep control
	/// points for both pieces so a cropped endpoint is sampled only once.
	struct Curve {
		var start, control, end: Vector

		init(_ a: Vector, _ b: Vector, _ c: Vector) {
			start = a
			control = b
			end = c
		}

		/// Split once at the interior extremum. Both halves share
		/// a tangent and exactly the same endpoint.
		func monotone(axis: Int = 1, _ emit: (Self) -> Void) {
			// Test the hull first. Cancellation in the denominator can
			// make an endpoint tangent appear to turn just before t = 1.
			if control[axis] >= min(start[axis], end[axis]),
			   control[axis] <= max(start[axis], end[axis]) { emit(self); return }
			let d = start[axis] - control[axis]
			let denominator = d - control[axis] + end[axis]
			guard denominator != 0 else { emit(self); return }
			let t = d / denominator
			guard t > 0, t < 1 else { emit(self); return }
			var first = start + (control - start) * t
			var last = control + (end - control) * t
			let middle = first + (last - first) * t
			first[axis] = middle[axis]
			last[axis] = middle[axis]
			emit(Self(start, first, middle))
			emit(Self(middle, last, end))
		}

		func split(axis: Int, at value: Float) -> (Self, Self) {
			let delta = end[axis] - start[axis]
			let sign: Float = delta > 0 ? 1 : -1
			let tangent = (control[axis] - start[axis]) * sign
			let distance = (value - start[axis]) * sign
			let discriminant = tangent * tangent + distance * (abs(delta) - 2 * tangent)
			let denominator = tangent + sqrt(max(0, discriminant))
			let t = denominator > 0 ? min(1, max(0, distance / denominator)) : 0
			let p = start + (control - start) * t
			let q = control + (end - control) * t
			var middle = p + (q - p) * t
			middle[axis] = value
			return (Self(start, p, middle), Self(middle, q, end))
		}

		/// The caller supplies a curve monotone on both axes with
		/// increasing y. Preserve the winding of the parts beyond
		/// either side by projecting them onto its vertical boundary.
		func clipped(to window: CGRect, emit: (Self, Float?) -> Void) {
			let top = Float(window.minY), bottom = Float(window.maxY)
			guard start.y < bottom, end.y > top else { return }
			var piece = self
			if piece.start.y < top { piece = piece.split(axis: 1, at: top).1 }
			if piece.end.y > bottom { piece = piece.split(axis: 1, at: bottom).0 }
			var trailing: (Self, Float)?
			for x in [Float(window.minX), Float(window.maxX)] {
				func outside(_ n: Float) -> Bool { x == Float(window.minX) ? n < x : n > x }
				let a = outside(piece.start.x), b = outside(piece.end.x)
				if a && b { emit(piece, x); return }
				if a || b {
					let (first, last) = piece.split(axis: 0, at: x)
					if a { emit(first, x); piece = last }
					else { trailing = (last, x); piece = first }
				}
			}
			emit(piece, nil)
			if let (part, x) = trailing { emit(part, x) }
		}

		func clipped(to size: CGSize, into lines: inout [SVGQuadraticEdge]) {
			clipped(to: CGRect(origin: .zero, size: size)) { piece, x in
				if let x {
					let first = (Int(piece.start.y * 256) + 32) >> 6
					let last = (Int(piece.end.y * 256) + 32) >> 6
					guard first < last else { return }
					lines.append(.init(x: Int(x) << 16, top: first, end: last, slope: 0,
									   inverse: Int(Int32.max), smooth: nil))
				} else {
					SVGQuadraticEdge.append(piece.start, piece.control, piece.end, origin: .zero, to: &lines)
				}
			}
		}
	}

	static func append(_ a: Vector, _ b: Vector, _ c: Vector, origin: CGPoint, to lines: inout [Self]) {
		func grid(_ p: Vector) -> SIMD2<Int> {
			SIMD2(Int(p.x * 256) - Int(origin.x) * 256, Int(p.y * 256) - Int(origin.y) * 256)
		}
		let start = grid(a), control = grid(b), finish = grid(c)
		let top = (start.y + 32) >> 6, end = (finish.y + 32) >> 6
		guard top < end else { return }
		let bend = start &- control &* 2 &+ finish
		let dx = abs((-bend.x) >> 2), dy = abs((-bend.y) >> 2)
		let error = max(dx, dy) + min(dx, dy) / 2
		var steps = 2
		while steps < 64 && error + 16 >= 64 * steps * steps { steps *= 2 }
		// First and second differences of the quadratic at t = 0.
		let curve = bend &* 256
		let delta = curve &* 2 / (steps * steps)
		var d = (control &- start) &* (512 / steps) &+ curve / (steps * steps)
		var x = start.x << 8, y = top << 14
		var point = SIMD2(x, y)
		for i in 1...steps {
			let last = i == steps
			point = last ? SIMD2(finish.x << 8, end << 14) : point &+ d
			let tall = !last && d.y >= 2 * 65536 && d.y * 64 > abs(d.x)
			let snap = tall ? ((point.y + 32768) >> 16) * 4 : (point.y + 8192) >> 14
			let next = min(end, snap)
			let nextY = next << 14
			let rise = d.y
			d = d &+ delta
			guard nextY > y else { continue }

			let smooth = rise >= 65536 && abs(d.x) >= 2 * abs(delta.x) && abs(d.y) >= 2 * abs(delta.y)
			let target = SIMD2(point.x, tall ? point.y : nextY)
			let line = project(x: x, top: y >> 14, end: next, target: target, smooth: last ? nil : smooth)
			lines.append(line.edge)
			x = line.nextX
			y = nextY
		}
	}
}
