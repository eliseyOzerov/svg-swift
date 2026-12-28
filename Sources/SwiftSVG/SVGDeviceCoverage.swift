import CoreGraphics
import Foundation
import SwiftUI

enum SVGDeviceCoverage {
	/// Coverage for device-aligned edges uses 8 fractional bits per
	/// axis. A half pixel is level 128, including thin line caps.
	static func rectangle(_ box: CGRect, color: Color, opacity: Double, hairline: Bool = false, in context: GraphicsContext) -> Bool {
		guard color.alpha > 0, opacity > 0, !box.isEmpty else { return false }
		let scale = context.environment.displayScale
		let matrix = context.transform.concatenating(.init(scaleX: scale, y: scale))
		guard matrix.b == 0, matrix.c == 0 else { return false }
		let device = box.applying(matrix)
		guard device != device.integral || color.alpha * opacity < 1,
			  let coverage = SVGRectangleCoverage(device, hairline: hairline),
			  let surface = SVGRasterSurface(region: box, in: context) else { return false }
		coverage.paint(on: surface, color: color, opacity: opacity)
		return surface.draw(in: context, opacity: 1)
	}

	/// The same grid and rounding as filtered SourceGraphic, also for
	/// unfiltered ellipses and rounded rectangles.
	static func rounded(_ model: Path, oval: Bool, bounds: Rect, attributes: SVGPaintAttributes,
						opacity: Double, viewport: CGRect, in context: GraphicsContext) -> Bool {
		let geometry: SVGRoundedCoverage.Geometry
		if oval {
			guard let oval = SVGRoundedCoverage.Geometry(oval: bounds.cgRect) else { return false }
			geometry = oval
		} else if model.commands.count == 1, case .roundedRect(_, let x, let y) = model.commands.first {
			geometry = .init(bounds: bounds.cgRect, rx: x, ry: y)
		} else { return false }
		guard let fill = SVGRasterSurface.color(attributes.fill, current: attributes.color), fill.alpha > 0,
			attributes.fillOpacity > 0, opacity > 0 else { return false }
		if context.transform.b != 0 || context.transform.c != 0 {
			let scale = context.environment.displayScale
			let matrix = context.transform.concatenating(.init(scaleX: scale, y: scale))
			let projected = geometry.projected(matrix)
			guard let layer = SVGPathCoverage.rasterDevice(projected.path, rule: .winding,
				color: fill, opacity: opacity * attributes.fillOpacity, viewport: viewport, scale: scale, convexCurve: projected.convex) else { return false }
			return layer.draw(in: context, opacity: 1)
		}
		guard let surface = SVGRasterSurface(region: geometry.bounds, in: context) else { return false }
		// Inverting a fractional viewBox transform and reapplying it
		// can move an integral viewport edge by a fraction of a pixel.
		// Retain the original device clip as the outer bound.
		let window = viewport.applying(.init(scaleX: surface.scale, y: surface.scale))
		let visible = context.clipBoundingRect.applying(surface.transform).intersection(window)
		guard !visible.isEmpty else { return true }
		guard geometry.paint(on: surface, color: fill, opacity: opacity * attributes.fillOpacity,
			clip: visible) else { return false }
		return surface.draw(in: context, opacity: 1)
	}

	/// Preserve winding when a clipped edge becomes one interior
	/// segment and up to two vertical boundary segments.
	@discardableResult
	static func clipLine(_ a: CGPoint, _ b: CGPoint, to window: CGRect, cullRight: Bool = false,
						 segment: (CGPoint, CGPoint) -> Void) -> Bool {
		guard a.y != b.y, max(a.y, b.y) > window.minY, min(a.y, b.y) < window.maxY else { return false }
		func clamped(_ n: CGFloat, _ x: CGFloat, _ y: CGFloat) -> CGFloat {
			CGFloat(Float(max(min(x, y), min(max(x, y), n))))
		}
		func point(_ p: CGPoint) -> CGPoint {
			let y = min(window.maxY, max(window.minY, p.y))
			guard y != p.y else { return p }
			let x = a.x + (y - a.y) * (b.x - a.x) / (b.y - a.y)
			return CGPoint(x: clamped(x, a.x, b.x), y: y)
		}
		let first = point(a), last = point(b)
		if cullRight, min(first.x, last.x) >= window.maxX { return true }
		var start = CGPoint(x: max(window.minX, min(window.maxX, first.x)), y: first.y)
		func emit(_ p: CGPoint) {
			segment(start, p)
			start = p
		}
		let forward = last.x > first.x
		for x in forward ? [window.minX, window.maxX] : [window.maxX, window.minX] {
			guard min(first.x, last.x) < x, max(first.x, last.x) > x else { continue }
			let y = first.y + (x - first.x) * (last.y - first.y) / (last.x - first.x)
			emit(CGPoint(x: x, y: clamped(y, first.y, last.y)))
		}
		emit(CGPoint(x: max(window.minX, min(window.maxX, last.x)), y: last.y))
		return false
	}

	/// Core Graphics' non-antialiased fills also paint pixels touched only
	/// by a corner. Rasterize at device pixel centers for SVG crispEdges.
	/// Return the spans to user space to retain gradient and pattern anchors.
	static func crisp(_ path: CGPath, model: Path?, oval: Bool, stroke: SVGPaintAttributes? = nil,
					  width: Double = 0, rule: FillRule, viewport: CGRect, in context: GraphicsContext) -> SwiftUI.Path? {
		let scale = context.environment.displayScale
		var matrix = context.transform.concatenating(CGAffineTransform(scaleX: scale, y: scale))
		guard abs(matrix.a * matrix.d - matrix.b * matrix.c) > 1e-10 else { return nil }
		// Preserve the two contours of a rounded stroke. Flattening the
		// platform's cubic approximation moves binary edge decisions.
		func projection(_ model: Path) -> CGPath? {
			let shape: SVGRoundedCoverage.Geometry?
			if oval {
				shape = .init(oval: model.cgPath.boundingBoxOfPath)
			} else if model.commands.count == 1, case .roundedRect(let box, let x, let y) = model.commands.first {
				shape = .init(bounds: box.cgRect, rx: x, ry: y)
			} else { shape = nil }
			if var style = stroke {
				style.strokeWidth = width
				if let shape { return SVGStrokeContour.rounded(shape, attributes: style, matrix: matrix) }
				return SVGStrokeContour.outline(model, attributes: style, width: width, matrix: matrix)?.path
			}
			return shape?.projected(matrix).path
		}
		guard let projected = model.flatMap(projection) ?? path.copy(using: &matrix) else { return nil }
		let window = viewport.applying(.init(scaleX: scale, y: scale)).integral
		guard let spans = integerSpans(projected, window: window, rule: rule) else { return nil }
		var result = SwiftUI.Path()
		for span in spans { result.addRect(span) }
		return result.applying(matrix.inverted())
	}

	/// Both crisp fills and hard viewport clips sample at device centers.
	static func integerSpans(_ projected: CGPath, window: CGRect, rule: FillRule) -> [CGRect]? {
		let frame = projected.boundingBoxOfPath
		let bounds = frame.integral.intersection(window)
		let clip = window.contains(frame.integral) ? nil : window
		guard !bounds.isEmpty, bounds.height <= 8192,
			max(abs(bounds.minX), abs(bounds.maxX), abs(bounds.minY), abs(bounds.maxY)) < 1_000_000
		else { return nil }

		struct Crossing {
			let x, winding: Int
		}
		var rows = [[Crossing]](repeating: [], count: Int(bounds.height))
		var last = CGPoint.zero
		var start = CGPoint.zero
		var remaining = 262_144
		func withinBudget() -> Bool { remaining > 0 }
		// Coordinates enter the edge table in 26.6. Accumulate the
		// slope in 16.16, but quantize its initial intercept to 1/64.
		func edge(_ a: CGPoint, _ b: CGPoint, winding: Int) {
			guard remaining > 0 else { return }
			let lo = a.y < b.y ? a : b, hi = a.y < b.y ? b : a
			guard lo.y < hi.y, lo.y.isFinite, hi.y.isFinite else { return }
			let first = Int(max(0, min(bounds.height, floor(lo.y - bounds.minY + 0.5))))
			let end = Int(max(0, min(bounds.height, floor(hi.y - bounds.minY + 0.5))))
			remaining -= end - first
			guard end > first, remaining > 0 else { return }
			let slope = ((hi.x - lo.x) * 65536 / (hi.y - lo.y)).rounded(.towardZero) / 65536
			let dy = Double(first) + bounds.minY + 0.5 - lo.y
			var x = lo.x + floor(slope * dy * 64) / 64
			for y in first..<end {
				guard abs(x) < 1_000_000 else { remaining = 0; return }
				rows[y].append(Crossing(x: Int(floor(x + 0.5)), winding: winding))
				x += slope
			}
		}

		do {
			func quantized(_ p: CGPoint) -> CGPoint {
				CGPoint(x: (p.x * 64).rounded(.towardZero) / 64, y: (p.y * 64).rounded(.towardZero) / 64)
			}
			func add(_ a: CGPoint, _ b: CGPoint) {
				edge(quantized(a), quantized(b), winding: b.y > a.y ? 1 : -1)
			}
			func line(to p: CGPoint) {
				if let clip { clipLine(last, p, to: clip, segment: add) }
				else { add(last, p) }
				last = p
			}
			var cubic = false
			projected.applyWithBlock { if $0.pointee.type == .addCurveToPoint { cubic = true } }
			let outline = cubic ? projected.flattened(threshold: 0.125) : projected
			outline.applyWithBlock { item in
				guard withinBudget() else { return }
				switch item.pointee.type {
				case .moveToPoint:
					line(to: start)
					start = item.pointee.points[0]
					last = start
				case .addLineToPoint: line(to: item.pointee.points[0])
				case .addQuadCurveToPoint:
					let c = item.pointee.points[0], end = item.pointee.points[1]
					func vector(_ p: CGPoint) -> SIMD2<Float> { SIMD2(Float(p.x), Float(p.y)) }
					quadraticSegments(.init(vector(last), vector(c), vector(end)), clip: clip, emit: edge)
					last = end
				case .closeSubpath: line(to: start)
				default: break
				}
			}
			line(to: start)
		}
		guard withinBudget() else { return nil }
		var result: [CGRect] = []
		for (y, row) in rows.enumerated() {
			var winding = 0, left = 0
			for c in row.sorted(by: { $0.x < $1.x }) {
				if c.x > left, rule == .evenOdd ? !winding.isMultiple(of: 2) : winding != 0 {
					result.append(CGRect(x: Double(left), y: bounds.minY + Double(y), width: Double(c.x - left), height: 1))
				}
				winding += c.winding
				left = c.x
			}
		}
		return result
	}

	/// Walk each monotone segment from top to bottom. Keep the original
	/// winding when clipping projects part of a curve onto a vertical edge.
	private static func quadraticSegments(_ curve: SVGQuadraticEdge.Curve, clip: CGRect?,
										   emit: (CGPoint, CGPoint, Int) -> Void) {
		func point(_ v: SIMD2<Double>) -> CGPoint {
			CGPoint(x: floor(v.x) / 64, y: floor(v.y) / 64)
		}
		curve.monotone { segment in
			let down = segment.start.y < segment.end.y
			let sorted = down ? segment : SVGQuadraticEdge.Curve(segment.end, segment.control, segment.start)
			if let clip {
				sorted.monotone(axis: 0) { part in
					part.clipped(to: clip) { portion, side in
						if let side {
							emit(CGPoint(x: CGFloat(side), y: CGFloat(portion.start.y)),
								 CGPoint(x: CGFloat(side), y: CGFloat(portion.end.y)), down ? 1 : -1)
						} else {
							subdivide(portion.start, portion.control, portion.end, right: down)
						}
					}
				}
			} else { subdivide(sorted.start, sorted.control, sorted.end, right: down) }
		}

		func subdivide(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, right: Bool) {
			let p = SIMD2<Double>((a * 64).rounded(.towardZero))
			let q = SIMD2<Double>((b * 64).rounded(.towardZero))
			let r = SIMD2<Double>((c * 64).rounded(.towardZero))
			let curve = p - 2 * q + r
			let dx = abs(floor(-curve.x / 4)), dy = abs(floor(-curve.y / 4))
			let error = max(dx, dy) + floor(min(dx, dy) / 2)
			var steps = 2
			while steps < 64 && error + 4 >= Double(16 * steps * steps) { steps *= 2 }
			var previous = point(p)
			for i in 1...steps {
				let t = Double(i) / Double(steps)
				let next = point(p + (q - p) * (2 * t) + curve * (t * t))
				emit(previous, next, right ? 1 : -1)
				previous = next
			}
		}
	}
}
