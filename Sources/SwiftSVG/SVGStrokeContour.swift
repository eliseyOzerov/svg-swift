import CoreGraphics
import Foundation
import SwiftUI

/// Offset an open centerline in user space. Preserve circular joins and
/// caps as rational quadratics until their device-space size is known.
struct SVGStrokeContour {
	typealias V = SIMD2<Double>

	struct Segment {
		let from: V
		let to: V
		let entry, exit: V
		let curve: Bezier?
		var line: Bool { curve == nil }

		init?(_ a: V, _ b: V, first: V? = nil, second: V? = nil, weight: Double = 1) {
			func direction(_ candidates: [V]) -> V? {
				for vector in candidates {
					let length = hypot(vector.x, vector.y)
					if length.isFinite && length > 1e-8 { return vector / length }
				}
				return nil
			}
			// A nearly straight monotone Bézier has one stable
			// direction. Avoid intersecting almost parallel endpoint
			// tangents after a dash has cut out a very short section.
			if let first, weight == 1, let axis = direction([b - a]) {
				let chord = b - a
				let limit = max(abs(chord.x), abs(chord.y))
				let tolerance = limit * limit * (second == nil ? 0.000005 : 0.00001)
				func parameter(_ v: V) -> Double {
					let relative = v - a
					return relative.x * axis.x + relative.y * axis.y
				}
				func nearLine(_ v: V) -> Bool {
					let relative = v - a
					let distance = relative.x * axis.y - relative.y * axis.x
					return distance * distance <= tolerance
				}
				let other = second ?? first
				if parameter(first) >= 0, parameter(first) <= parameter(other), parameter(other) <= parameter(b),
				   nearLine(first), nearLine(other) {
					from = a
					to = b
					entry = axis
					exit = axis
					curve = nil
					return
				}
			}
			from = a
			to = b
			let q = first ?? b, r = second ?? first ?? a
			guard let u = direction([q - a, r - a, b - a]),
				  let v = direction([b - r, b - q, b - a]) else { return nil }
			entry = u
			exit = v
			if let first, second != nil || (first != a && first != b) {
				curve = Bezier(from: a, first: first, second: second, to: b, weight: weight)
			} else { curve = nil }
		}
	}

	struct Vertex {
		let point: V
		let control: V?
		let weight: Float
		init(_ point: V, via control: V? = nil, weight: Float = 1) {
			self.point = point
			self.control = control
			self.weight = weight
		}
	}

	let radius: Double
	let join: LineJoin
	let cap: LineCap
	let limit: Double
	let transform: CGAffineTransform
	// Glyph masks stroke in font coordinates, before device sampling.
	var strokeScale: Double?

	/// Keep each quadrant rational while locating the true offset.
	/// Enlarging the radii alone does not produce an elliptical stroke.
	static func rounded(_ geometry: SVGRoundedCoverage.Geometry, attributes: SVGPaintAttributes,
						matrix: CGAffineTransform) -> CGPath? {
		let rx = geometry.rx, ry = geometry.ry, r = attributes.strokeWidth / 2
		let box = geometry.bounds
		guard r > 0, r < min(rx, ry), attributes.strokeDashArray.isEmpty,
			  !attributes.nonScalingStroke else { return nil }
		let left = box.minX, right = box.maxX, top = box.minY, bottom = box.maxY
		let quadrants: [(V, V, V)] = [
			(V(right, bottom - ry), V(right, bottom), V(right - rx, bottom)),
			(V(left + rx, bottom), V(left, bottom), V(left, bottom - ry)),
			(V(left, top + ry), V(left, top), V(left + rx, top)),
			(V(right - rx, top), V(right, top), V(right, top + ry))
		]
		var sections: [Segment] = []
		var start = quadrants[3].2
		for (a, b, c) in quadrants {
			if let line = Segment(start, a) { sections.append(line) }
			guard let arc = Segment(a, c, first: b, weight: sqrt(0.5)) else { return nil }
			sections.append(arc)
			start = c
		}
		let stroke = Self(radius: r, join: attributes.strokeLineJoin, cap: attributes.strokeLineCap,
			limit: attributes.strokeMiterLimit, transform: matrix)
		guard let outlines = stroke.contours(sections, closed: true) else { return nil }
		let path = CGMutablePath()
		var budget = 8192
		for outline in outlines {
			guard let projected = stroke.project(outline, budget: &budget) else { return nil }
			path.addPath(projected)
		}
		return path
	}

	static func draw(_ model: Path, arcPath: SVGDevicePath? = nil, attributes: SVGPaintAttributes, width: Double, color: Color,
					 opacity: Double, viewport: CGRect, in context: GraphicsContext) -> Bool {
		let scale = context.environment.displayScale
		let matrix = context.transform.concatenating(.init(scaleX: scale, y: scale))
		guard color.alpha > 0, opacity > 0, let stroke = outline(model, arcPath: arcPath, attributes: attributes,
			width: width, matrix: matrix) else { return false }
		guard let surface = SVGPathCoverage.rasterDevice(stroke.path, rule: .winding, color: color,
			opacity: opacity, viewport: viewport, scale: scale, convexCurve: stroke.convex) else { return false }
		return surface.draw(in: context, opacity: 1)
	}

	static func outline(_ model: Path, arcPath: SVGDevicePath? = nil, attributes: SVGPaintAttributes, width: Double,
						matrix: CGAffineTransform, requiringPoint: Bool = false, strokeScale: Double? = nil,
						allowLinear: Bool = false) -> (path: CGPath, convex: Bool)? {
		let commands = arcPath?.commands ?? model.commands
		guard width > 0, width.isFinite,
			  attributes.strokeDashArray.isEmpty, commands.count <= 1024,
			  case .move(let first) = commands.first else { return nil }
		if attributes.strokeLineCap == .round, commands.count == 2,
		   case .line(let end) = commands.last {
			return capsule(first, end, radius: Float(width / 2), matrix: matrix)
		}
		var runs: [(sections: [Segment], closed: Bool)] = []
		var sections: [Segment] = []
		var start = V(first.x, first.y)
		// A zero-length subpath has no direction. A lone move paints
		// nothing, but a drawing command at that point still has caps.
		var points: [V] = []
		var hasEdge = false
		func finish(_ closed: Bool) {
			if !sections.isEmpty {
				runs.append((sections, closed))
				sections = []
			} else if hasEdge && attributes.strokeLineCap != .butt {
				points.append(start)
			}
			hasEdge = false
		}
		var curved = attributes.strokeLineCap == .round || attributes.strokeLineJoin == .round
		for (i, command) in commands.enumerated().dropFirst() {
			let section: Segment?
			switch command {
			case .move(let point):
				finish(false)
				start = V(point.x, point.y)
				continue
			case .close:
				guard let first = sections.first else {
					hasEdge = true
					finish(true)
					continue
				}
				if start != first.from {
					guard let closing = Segment(start, first.from) else { return nil }
					sections.append(closing)
				}
				start = first.from
				finish(true)
				curved = true
				continue
			case .line(let point):
				hasEdge = true
				let end = V(point.x, point.y)
				if start == end { continue }
				section = Segment(start, end)
			case .quad(let point, let c):
				hasEdge = true
				if V(point.x, point.y) == start && point == c { continue }
				curved = true
				section = Segment(start, V(point.x, point.y), first: V(c.x, c.y), weight: Double(arcPath?.weights[i] ?? 1))
			case .cubic(let point, let c, let d):
				hasEdge = true
				if V(point.x, point.y) == start && point == c && point == d { continue }
				curved = true
				section = Segment(start, V(point.x, point.y), first: V(c.x, c.y), second: V(d.x, d.y))
			default: return nil
			}
			guard let section else { return nil }
			sections.append(section)
			start = section.to
		}
		let terminal = !sections.isEmpty
		finish(false)
		guard ((curved || allowLinear) && !requiringPoint) || !points.isEmpty else { return nil }
		let stroke = Self(radius: width / 2, join: attributes.strokeLineJoin, cap: attributes.strokeLineCap,
			limit: attributes.strokeMiterLimit, transform: matrix, strokeScale: strokeScale)
		let path = CGMutablePath()
		var budget = 8192
		for center in points {
			let radius = width / 2
			let north = V(0, -radius), east = V(radius, 0)
			let ring: [Vertex]
			if attributes.strokeLineCap == .round {
				let weight: Float = sqrt(0.5)
				ring = [Vertex(center + north),
						Vertex(center + east, via: center + north + east, weight: weight),
						Vertex(center - north, via: center - north + east, weight: weight),
						Vertex(center - east, via: center - north - east, weight: weight),
						Vertex(center + north, via: center + north - east, weight: weight)]
			} else {
				ring = [Vertex(center + north - east), Vertex(center + north + east),
						Vertex(center - north + east), Vertex(center - north - east)]
			}
			guard let projected = stroke.project(ring, budget: &budget) else { return nil }
			path.addPath(projected)
		}
		for (i, run) in runs.enumerated() {
			guard let contours = stroke.contours(run.sections, closed: run.closed,
				terminal: i == runs.count - 1 && terminal) else { return nil }
			for outline in contours {
				guard let projected = stroke.project(outline, budget: &budget) else { return nil }
				path.addPath(projected)
			}
		}
		return (path, points.count == 1 && runs.isEmpty)
	}

	/// A line with round caps is a capsule. Build its four conics before
	/// subdivision so the same projected hull controls both edge walks.
	private static func capsule(_ start: Point, _ end: Point, radius: Float,
								matrix: CGAffineTransform) -> (path: CGPath, convex: Bool)? {
		typealias P = SIMD2<Float>
		let a = P(Float(start.x), Float(start.y)), b = P(Float(end.x), Float(end.y))
		let d = SIMD2<Double>(b - a)
		let length = hypot(d.x, d.y)
		guard length.isFinite else { return nil }
		let t = length > 0 ? P(d / length) * radius : P(radius, 0)
		let n = P(t.y, -t.x)
		let vertices = [a+n, b+n, b+t+n, b+t, b+t-n, b-n, a-n, a-t-n, a-t, a-t+n]
		let u = P(Float(matrix.a), Float(matrix.b)), v = P(Float(matrix.c), Float(matrix.d))
		let translation = P(Float(matrix.tx), Float(matrix.ty))
		let hull = vertices.map { u * $0.x + v * $0.y + translation }
		guard hull.allSatisfy({ abs($0.x) < 32768 && abs($0.y) < 32768 }) else { return nil }
		func point(_ p: P) -> CGPoint { CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)) }
		let path = CGMutablePath()
		path.move(to: point(hull[0]))
		for i in [1, 6] {
			path.addLine(to: point(hull[i]))
			for j in [i, i + 2] {
				SVGRoundedCoverage.conic(hull[j], hull[j+1], hull[(j+2) % hull.count], weight: sqrt(0.5)) { _, c, p in
					path.addQuadCurve(to: point(p), control: point(c))
				}
			}
		}
		path.closeSubpath()
		return (path, SVGRoundedCoverage.consistentTurns(hull))
	}

	func normal(_ v: V) -> V { V(v.y, -v.x) }
	func dot(_ a: V, _ b: V) -> Double { a.x * b.x + a.y * b.y }
	func cross(_ a: V, _ b: V) -> Double { a.x * b.y - a.y * b.x }

	private func arc(_ center: V, from start: V, to end: V, sign: Double, into side: inout [Vertex]) {
		var n = start
		if dot(start, end) < 0 {
			n = -normal(start) * sign
			side.append(Vertex(center + n * radius, via: center + (start + n) * radius, weight: sqrt(0.5)))
		}
		let denominator = 1 + dot(n, end)
		if denominator > 0 {
			side.append(Vertex(center + end * radius, via: center + (n + end) * (radius / denominator),
							   weight: Float(sqrt(denominator / 2))))
		}
	}

	private func connect(_ a: Segment, _ b: Segment, sign: Double, into side: inout [Vertex]) {
		let u = a.exit, v = b.entry
		let pivot = a.to
		let before = normal(u) * sign, after = normal(v) * sign
		let turn = cross(u, v) * sign, cosine = dot(u, v)
		// Do not introduce two extra edges at a nearly straight join.
		if 1 - cosine <= 1.0 / 4096 { return }
		// At a reversal the bisector is undefined. A miter becomes
		// a bevel and only the returning side goes through the pivot.
		let reverse = 1 + cosine <= 1.0 / 4096
		let inner = reverse ? (join == .miter ? sign < 0 : sign > 0) : turn < 0
		if inner {
			// Passing through the vertex keeps the inside join filled
			// even when a short segment is narrower than its stroke.
			side.append(Vertex(pivot))
			side.append(Vertex(pivot + after * radius))
		} else if join == .round {
			arc(pivot, from: before, to: after, sign: sign, into: &side)
		} else if join == .miter, 1 + cosine > 1e-10, 2 <= limit * limit * (1 + cosine) {
			if a.line { side.removeLast() }
			side.append(Vertex(pivot + (before + after) * (radius / (1 + cosine))))
			if !b.line { side.append(Vertex(pivot + after * radius)) }
		} else {
			side.append(Vertex(pivot + after * radius))
		}
	}

	private func closeCap(_ center: V, tangent: V, straight: Bool, into side: inout [Vertex]) {
		let n = normal(tangent) * radius
		let extensionPoint = center + tangent * radius
		switch cap {
		case .butt: side.append(Vertex(center - n))
		case .round:
			// A cap is two quarter arcs. Round the shared point before
			// adding either normal, just as for a single capsule.
			let offset = SIMD2<Float>(tangent) * Float(radius)
			let normal = SIMD2<Float>(offset.y, -offset.x)
			let projected = SIMD2<Float>(center) + offset
			side.append(Vertex(V(projected), via: V(projected + normal), weight: sqrt(0.5)))
			side.append(Vertex(center - n, via: V(projected - normal), weight: sqrt(0.5)))
		case .square:
			// Extending the previous endpoint preserves the returning
			// quadratic's handle. Replacing it with a line loses the curve.
			let old = straight ? side.removeLast() : nil
			side.append(Vertex(extensionPoint + n, via: old?.control, weight: old?.weight ?? 1))
			side.append(Vertex(extensionPoint - n))
			if !straight { side.append(Vertex(center - n)) }
		}
	}

	func contours(_ segments: [Segment], closed: Bool, terminal: Bool = true) -> [[Vertex]]? {
		guard let first = segments.first, let last = segments.last else { return nil }
		func side(_ sign: Double) -> [Vertex]? {
			var points = [Vertex(first.from + normal(first.entry) * (radius * sign))]
			for (i, section) in segments.enumerated() {
				if i > 0 { connect(segments[i - 1], section, sign: sign, into: &points) }
				guard appendOffset(section, sign: sign, to: &points) else { return nil }
			}
			if closed { connect(last, first, sign: sign, into: &points) }
			return points
		}
		guard var outer = side(1), let inner = side(-1) else { return nil }
		if closed {
			// Opposite winding preserves the hole and also makes a
			// self-intersecting stroke paint each covered pixel once.
			var returning = [Vertex(inner[inner.count - 1].point)]
			for i in inner.indices.reversed().dropLast() {
				let vertex = inner[i]
				returning.append(Vertex(inner[i - 1].point, via: vertex.control, weight: vertex.weight))
			}
			return [outer, returning]
		}
		// A move ends the previous subpath with an explicit cap.
		// Only a terminal line extends directly into its end cap.
		closeCap(last.to, tangent: last.exit, straight: terminal && last.line, into: &outer)
		for i in inner.indices.reversed().dropLast() {
			let vertex = inner[i]
			outer.append(Vertex(inner[i - 1].point, via: vertex.control, weight: vertex.weight))
		}
		closeCap(first.from, tangent: -first.entry, straight: last.line, into: &outer)
		return [outer]
	}

	func project(_ contour: [Vertex], budget: inout Int) -> CGPath? {
		typealias Device = SIMD2<Float>
		func convert(_ v: V) -> Device? {
			let x = Device(Float(transform.a), Float(transform.b)) * Float(v.x)
			let y = Device(Float(transform.c), Float(transform.d)) * Float(v.y)
			let p = x + y + Device(Float(transform.tx), Float(transform.ty))
			guard abs(p.x) < 32768, abs(p.y) < 32768 else { return nil }
			return p
		}
		func point(_ v: Device) -> CGPoint { CGPoint(x: CGFloat(v.x), y: CGFloat(v.y)) }
		guard let first = contour.first, var previous = convert(first.point) else { return nil }
		let path = CGMutablePath()
		path.move(to: point(previous))
		for vertex in contour.dropFirst() {
			guard budget > 0, let end = convert(vertex.point) else { return nil }
			if let handle = vertex.control {
				guard let control = convert(handle) else { return nil }
				SVGRoundedCoverage.conic(previous, control, end, weight: vertex.weight) { _, b, c in
					path.addQuadCurve(to: point(c), control: point(b))
					budget -= 1
				}
			} else {
				path.addLine(to: point(end))
				budget -= 1
			}
			previous = end
		}
		path.closeSubpath()
		return path
	}
}
