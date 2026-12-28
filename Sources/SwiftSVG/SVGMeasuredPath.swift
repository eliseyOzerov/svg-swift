import CoreGraphics
import Foundation

/// Shared arc-length samples for motion, dashes and text on paths.
/// A move starts a new subpath and does not add a connecting segment.
struct SVGMeasuredPath {
	private struct Segment {
		let from: CGPoint
		let to: CGPoint
		let start: Double
		let end: Double
		let q: CGPoint?
		let r: CGPoint?

		func sample(_ t: Double) -> Sample {
			func blend(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
				CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
			}
			var a = from, b = to
			if let q {
				a = blend(from, q)
				b = blend(r ?? q, to)
				if let r {
					let middle = blend(q, r)
					a = blend(a, middle)
					b = blend(middle, b)
				}
			}
			let p = blend(a, b)
			let angle = a == b ? atan2(to.y - from.y, to.x - from.x) : atan2(b.y - a.y, b.x - a.x)
			return Sample(point: Point(p.x, p.y), angle: angle)
		}
	}

	struct Sample {
		let point: Point
		let angle: Double
	}

	private var segments: [Segment] = []
	private(set) var length: Double = 0
	var isStraight: Bool { segments.count == 1 && segments[0].q == nil }

	/// Split for the length estimate but evaluate the original Bézier
	/// and its tangent inside each interval. Flattening alone leaves
	/// text tilted at a fixed angle across each straight approximation.
	init?(_ path: CGPath, tolerance: Double = 0.01) {
		var segments = [Segment]()
		var length = 0.0
		var previous = CGPoint.zero
		var first = CGPoint.zero
		let limit = 131_072
		func append(_ a: CGPoint, _ b: CGPoint, _ q: CGPoint? = nil, _ r: CGPoint? = nil) {
			let step = hypot(b.x - a.x, b.y - a.y)
			if length + step > length, step.isFinite {
				segments.append(Segment(from: a, to: b, start: length, end: length + step, q: q, r: r))
				length += step
			}
		}
		func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
			CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
		}
		func error(_ a: CGPoint, _ b: CGPoint) -> Double { max(abs(a.x - b.x), abs(a.y - b.y)) }
		func quad(_ a: CGPoint, _ q: CGPoint, _ b: CGPoint, _ depth: Int) {
			guard segments.count < limit else { return }
			let left = mid(a, q), right = mid(q, b), center = mid(left, right)
			if depth < 12 && error(center, mid(a, b)) > tolerance {
				quad(a, left, center, depth + 1)
				quad(center, right, b, depth + 1)
			} else { append(a, b, q) }
		}
		func cubic(_ a: CGPoint, _ q: CGPoint, _ r: CGPoint, _ b: CGPoint, _ depth: Int) {
			guard segments.count < limit else { return }
			let x = CGPoint(x: (b.x - a.x) / 3, y: (b.y - a.y) / 3)
			let e1 = error(q, CGPoint(x: a.x + x.x, y: a.y + x.y))
			let e2 = error(r, CGPoint(x: b.x - x.x, y: b.y - x.y))
			if depth < 12 && max(e1, e2) > tolerance {
				let left = mid(a, q), right = mid(r, b), middle = mid(q, r)
				let l = mid(left, middle), h = mid(middle, right), center = mid(l, h)
				cubic(a, left, l, center, depth + 1)
				cubic(center, h, right, b, depth + 1)
			} else { append(a, b, q, r) }
		}
		path.applyWithBlock { item in
			guard segments.count < limit else { return }
			let p = item.pointee.points
			switch item.pointee.type {
			case .moveToPoint: first = p[0]; previous = first
			case .addLineToPoint: append(previous, p[0]); previous = p[0]
			case .addQuadCurveToPoint: quad(previous, p[0], p[1], 0); previous = p[1]
			case .addCurveToPoint: cubic(previous, p[0], p[1], p[2], 0); previous = p[2]
			case .closeSubpath: append(previous, first); previous = first
			@unknown default: break
			}
		}
		guard !segments.isEmpty, segments.count < limit, length.isFinite else { return nil }
		self.segments = segments
		self.length = length
	}

	func sample(distance: Double) -> Sample {
		let d = max(0, min(distance, length))
		var low = 0, high = segments.count - 1
		while low < high {
			let mid = (low + high) / 2
			if segments[mid].end <= d { low = mid + 1 } else { high = mid }
		}
		let edge = segments[low]
		let t = (d - edge.start) / (edge.end - edge.start)
		return edge.sample(t)
	}
}

extension SVGDocument {
	func pathForReference(_ href: String) -> Path? {
		guard href.hasPrefix("#") else { return nil }
		let key = String(href.dropFirst())
		let target = defs.reusableElements[key]?.first ?? element(id: key)
		return target?.geometryPath
	}
}
