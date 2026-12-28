import CoreGraphics
import Foundation

/// The legacy positioned viewport clip uses top/right/bottom/left offsets,
/// measured in viewport points before the viewBox maps to user units.
struct SVGViewportClip: Equatable, Sendable {
	let sides: [Double?]

	init?(_ css: String) {
		let css = css.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		guard css.hasPrefix("rect("), css.last == ")" else { return nil }
		let tokens = css.dropFirst(5).dropLast().split { $0 == "," || $0.isWhitespace }
		guard tokens.count == 4 else { return nil }
		var edges: [Double?] = []
		for value in tokens {
			if value == "auto" { edges.append(nil) }
			else if !value.hasSuffix("%"), let offset = SVGLengthParser.parse(String(value)) { edges.append(offset) }
			else { return nil }
		}
		sides = edges
	}

	func rect(in size: CGSize) -> CGRect {
		let top = sides[0] ?? 0, right = sides[1] ?? size.width
		let bottom = sides[2] ?? size.height, left = sides[3] ?? 0
		return CGRect(x: left, y: top, width: max(0, right - left), height: max(0, bottom - top))
	}
}

extension SVGPaintAttributes {
	/// SVG's nominal path length scales distance-based operations, including
	/// the dash phase. The stroke width is independent of this calibration.
	func calibrated(for path: CGPath, original: CGPath? = nil) -> SVGPaintAttributes {
		guard !strokeDashArray.isEmpty else { return self }

		// Check the expansion before either native path builder runs.
		// When the bounded polyline pass declines a curve, Core Graphics
		// and SwiftUI would otherwise expand the same unbounded pattern.
		var solid = self
		solid.strokeDashArray = []
		solid.strokeDashOffset = 0
		guard strokeDashArray.count <= 4096, strokeDashOffset.isFinite,
			  strokeDashArray.allSatisfy({ $0.isFinite && $0 >= 0 }),
			  let measure = SVGMeasuredPath(path) else { return solid }
		let ratio: Double
		// pathLength refers to the source geometry even when the
		// non-scaling stroke itself is drawn in viewport coordinates.
		if let pathLength, pathLength > 0 {
			// pathLength uses the geometry measure before any device
			// scaling. Retain the finer estimate above as a work bound.
			guard let source = SVGMeasuredPath(original ?? path, tolerance: 0.5) else { return solid }
			ratio = Double(Float(source.length) / Float(pathLength))
		} else { ratio = 1 }
		let lengths = strokeDashArray.map { $0 * ratio }
		let sum = lengths.reduce(0, +)
		let period = lengths.count.isMultiple(of: 2) ? sum : sum * 2
		let phase = strokeDashOffset * ratio
		guard sum > 0, period.isFinite, phase.isFinite,
			  measure.length / sum * Double(lengths.count) <= 262_144 else { return solid }
		var result = self
		result.strokeDashArray = lengths
		result.strokeDashOffset = phase.truncatingRemainder(dividingBy: period)
		return result
	}

	/// Stroke in viewport coordinates when requested, preserving the original
	/// centerline even under non-uniform transforms and skew.
	func outline(of path: CGPath, width: Double, transform: CGAffineTransform) -> CGPath? {
		guard width > 0, width.isFinite else { return nil }
		var transform = transform
		guard let line = nonScalingStroke ? path.copy(using: &transform) : path else { return nil }
		let style = calibrated(for: line, original: nonScalingStroke ? path : nil)
		let dashed: CGPath
		var measured = false
		if style.strokeDashArray.contains(where: { $0 > 0 }) {
			if let segments = style.dashedCenterline(line) {
				dashed = segments.cgPath
				measured = true
			} else {
				dashed = line.copy(dashingWithPhase: style.strokeDashOffset, lengths: style.strokeDashArray.map { CGFloat($0) })
			}
		} else { dashed = line }
		// Core Graphics gives a stationary square-capped line an
		// arbitrary diagonal direction. Use the same axis-aligned square
		// as the painted outline, including in paths with other subpaths.
		if strokeLineCap == .square, let center = Self.centerline(dashed) {
			var style = self
			style.strokeDashArray = []
			if let stroke = SVGStrokeContour.outline(center, attributes: style, width: width,
													 matrix: .identity, requiringPoint: true) { return stroke.path }
		}
		if strokeLineCap != .round, strokeLineJoin != .round,
			let polygon = linearOutline(dashed, radius: width / 2, measured: measured) { return polygon }
		return dashed.copy(strokingWithWidth: width, lineCap: strokeLineCap.cgLineCap,
			lineJoin: strokeLineJoin.cgLineJoin, miterLimit: strokeMiterLimit)
	}

	static func centerline(_ path: CGPath) -> Path? {
		var result = Path()
		var valid = true
		path.applyWithBlock { item in
			guard valid, result.commands.count < 1024 else { valid = false; return }
			let command = item.pointee
			func point(_ index: Int) -> Point {
				let p = command.points[index]
				return Point(p.x, p.y)
			}
			switch command.type {
			case .moveToPoint: result.move(to: point(0))
			case .addLineToPoint: result.line(to: point(0))
			case .addQuadCurveToPoint: result.quadCurve(to: point(1), control: point(0))
			case .addCurveToPoint: result.curve(to: point(2), control1: point(0), control2: point(1))
			case .closeSubpath: result.close()
			@unknown default: valid = false
			}
		}
		return valid ? result : nil
	}

	/// Shared by the interaction region, solid paints and glyph outlines.
	func dashedCenterline(_ path: CGPath, scale: Double = 1) -> Path? {
		guard let line = Self.centerline(path), let pattern = SVGDashedPath(self, scale: scale) else { return nil }
		return pattern.apply(to: line)
	}

	/// Build the two sides of an open polygonal stroke. Continue the
	/// inside join through the actual vertex. At an outer miter the two
	/// edges intersect directly, so the scan converter sees no extra seams.
	private func linearOutline(_ path: CGPath, radius: Double, measured: Bool) -> CGPath? {
		typealias Vector = SIMD2<Double>
		var runs: [[Vector]] = []
		var valid = true, remaining = 4096
		path.applyWithBlock { item in
			remaining -= 1
			guard valid, remaining > 0 else { valid = false; return }
			switch item.pointee.type {
			case .moveToPoint: runs.append([])
			case .addLineToPoint: break
			default: valid = false; return
			}
			let point = item.pointee.points[0]
			let value = Vector(point.x, point.y)
			guard !runs.isEmpty, point.x.isFinite, point.y.isFinite else { valid = false; return }
			if runs.last?.last != value { runs[runs.count - 1].append(value) }
		}
		guard valid, !runs.isEmpty, radius.isFinite, radius > 0,
			  runs.allSatisfy({ $0.count >= 2 }), measured || runs.count > 1 || runs.contains(where: { $0.count > 2 }) else { return nil }

		let result = CGMutablePath()
		for run in runs {
			var directions: [Vector] = []
			for i in run.indices.dropFirst() {
				let delta = run[i] - run[i - 1]
				let length = hypot(delta.x, delta.y)
				guard length.isFinite, length > 1e-8 else { return nil }
				if measured {
					let d = SIMD2<Float>(delta) * Float(1 / length)
					directions.append(Vector(d))
				} else { directions.append(delta / length) }
			}
			func normal(_ v: Vector) -> Vector { Vector(-v.y, v.x) }
			let cap = strokeLineCap == .square ? radius : 0
			func side(_ sign: Double) -> [Vector] {
				let first = directions[0], last = directions[directions.count - 1]
				var points = [run[0] - first * cap + normal(first) * (radius * sign)]
				for i in directions.indices.dropFirst() {
					let u = directions[i - 1], v = directions[i]
					let a = normal(u) * (radius * sign), b = normal(v) * (radius * sign)
					let turn = (u.x * v.y - u.y * v.x) * sign
					let dot = u.x * v.x + u.y * v.y
					if 1 - dot <= 1.0 / 4096 {
						points.append(run[i] + a)
					} else if turn > 0 {
						points += [run[i] + a, run[i], run[i] + b]
					} else if strokeLineJoin == .miter, 1 + dot > 1e-10,
							  2 <= strokeMiterLimit * strokeMiterLimit * (1 + dot) {
						points.append(run[i] + (a + b) / (1 + dot))
					} else {
						points += [run[i] + a, run[i] + b]
					}
				}
				points.append(run[run.count - 1] + last * cap + normal(last) * (radius * sign))
				return points
			}
			// Start at the original outer vertex. A square cap extends
			// back to meet it when the contour is closed.
			var contour = side(-1) + side(1).reversed()
			if cap > 0 {
				let outerCap = contour[0]
				contour[0] = run[0] - normal(directions[0]) * radius
				contour.append(outerCap)
			}
			guard contour.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
			result.addLines(between: contour.map {
				let p = measured ? Vector(SIMD2<Float>($0)) : $0
				return CGPoint(x: p.x, y: p.y)
			})
			result.closeSubpath()
		}
		return result
	}
}
