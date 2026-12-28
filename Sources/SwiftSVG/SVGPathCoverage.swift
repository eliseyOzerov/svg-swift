import CoreGraphics
import Foundation
import SwiftUI

/// A bounded software path for flat paints. Work in device coordinates
/// and integrate each span once so a miter or intersecting contour does
/// not darken where the individual stroke pieces overlap.
struct SVGPathCoverage {
	private typealias Pixel = SVGRasterSurface.Pixel
	private typealias Boundary = SVGTrapezoid.Boundary
	private static let unit = SVGTrapezoid.unit

	private struct Edge {
		var x: Int
		var top, winding: Int
		var end, slope, inverse: Int
		var smooth: Bool?
		var remaining: ArraySlice<SVGQuadraticEdge> = []
		var lastRow: Int { remaining.last?.end ?? end }

		init?(_ curve: SVGQuadraticEdge.Curve, origin: CGPoint) {
			let down = curve.start.y < curve.end.y
			var pieces: [SVGQuadraticEdge] = []
			SVGQuadraticEdge.append(down ? curve.start : curve.end, curve.control,
				down ? curve.end : curve.start, origin: origin, to: &pieces)
			self.init(pieces, down: down)
		}

		init?(_ pieces: [SVGQuadraticEdge], down: Bool) {
			guard let first = pieces.first else { return nil }
			x = first.x
			top = first.top
			end = first.end
			slope = first.slope
			inverse = first.inverse
			winding = down ? 1 : -1
			smooth = first.smooth
			remaining = pieces.dropFirst()
		}

		mutating func advance() {
			guard let next = remaining.popFirst() else { return }
			let line = next.continuing(at: x)
			(x, end, slope, inverse) = (line.x, line.end, line.slope, line.inverse)
		}


		init?(_ a: CGPoint, _ b: CGPoint, origin: CGPoint) {
			let down = a.y < b.y
			let first = down ? a : b, last = down ? b : a
			let base = Int(origin.y) * 4
			top = ((Int(first.y * 256) + 32) >> 6) - base
			end = ((Int(last.y * 256) + 32) >> 6) - base
			guard top < end else { return nil }
			let start = Int(first.x * 256)
			let dx = (Int(last.x * 256) - start) >> 2, dy = (end - top) << 4
			x = (start << 8) - (Int(origin.x) << 16)
			slope = SVGTrapezoid.ratio(dx, dy)
			if dx == 0 || slope == 0 {
				inverse = Int(Int32.max)
			} else if abs(slope) < 1024 {
				inverse = (64 << 16) / abs(slope)
			} else {
				inverse = abs(SVGTrapezoid.ratio(dy, dx))
			}
			winding = down ? 1 : -1
		}

		func boundary(height: Int, convex: Bool) -> Boundary {
			func snap(_ x: Int) -> Int { convex ? (x + 2048) & ~4095 : x }
			return Boundary(top: snap(x), bottom: snap(x + ((slope * height) >> 2)), inverse: inverse)
		}
	}

	private var edges: [Edge] = []
	private var convex = true
	private var count = 0
	private var vertices = 0
	private var clip: CGRect?
	private var clipLeft = false, clipRight = false
	private var clipsColumns: Bool { clipLeft || clipRight }
	private var openRight = false
	private var keepBothSides = false
	private let sourceSize: CGSize

	private mutating func append(_ points: inout [CGPoint], origin: CGPoint) {
		if points.last == points.first, !points.isEmpty { points.removeLast() }
		guard points.count >= 3 else { points.removeAll(keepingCapacity: true); return }
		// Clipping may remove a concave vertex or leave only one of
		// several contours. Classify the original path before clipping.
		count += 1
		if count > 1 { convex = false }
		var direction = 0
		var firstVertical = 0, previousVertical = 0, reversals = 0
		for i in points.indices {
			let a = points[(i + points.count - 1) % points.count]
			let b = points[i], c = points[(i + 1) % points.count]
			let ux = b.x - a.x, uy = b.y - a.y, vx = c.x - b.x, vy = c.y - b.y
			if vy != 0 {
				let vertical = vy > 0 ? 1 : -1
				if previousVertical != 0 && previousVertical != vertical { reversals += 1 }
				if firstVertical == 0 { firstVertical = vertical }
				previousVertical = vertical
			}
			let cross = ux * vy - uy * vx
			if abs(cross) < 1e-8 && ux * vx + uy * vy >= 0 { continue }
			let turn = cross < 0 ? -1 : 1
			if direction != 0 && turn != direction { convex = false }
			direction = turn
		}
		// A self-intersection may turn the same way at every vertex.
		// A convex contour has only one ascent and one descent.
		if firstVertical != previousVertical { reversals += 1 }
		if reversals > 2 { convex = false }
		points.append(points[0])
		appendLines(&points, origin: origin)
	}

	/// Merge successive vertical edges in the same column. A shared
	/// endpoint continues the run, opposite directions cancel overlap.
	private mutating func appendClipped(_ edge: Edge) {
		guard edge.slope == 0, edge.remaining.isEmpty,
			  let last = edges.last, last.x == edge.x, last.remaining.isEmpty, last.slope == 0 else {
			edges.append(edge)
			return
		}
		let i = edges.count - 1
		if last.winding == edge.winding, last.end == edge.top || last.top == edge.end {
			edges[i].top = min(last.top, edge.top)
			edges[i].end = max(last.end, edge.end)
		} else if last.winding != edge.winding, last.top == edge.top || last.end == edge.end {
			if last.top == edge.top, last.end == edge.end {
				edges.removeLast()
			} else {
				let longer = last.end - last.top > edge.end - edge.top ? last : edge
				edges[i].winding = longer.winding
				edges[i].top = last.top == edge.top ? min(last.end, edge.end) : longer.top
				edges[i].end = last.end == edge.end ? max(last.top, edge.top) : longer.end
			}
		} else {
			edges.append(edge)
		}
	}

	/// Clip segments independently after classifying the complete
	/// contour. Project the offscreen part onto the vertical boundary
	/// so the winding is correct at the first visible column.
	private mutating func appendLine(_ a: CGPoint, _ b: CGPoint, origin: CGPoint) {
		guard let window = clip else {
			if let line = Edge(a, b, origin: origin) { edges.append(line) }
			return
		}
		// In a general winding fill, a remote edge to the right
		// cannot affect any visible intersection. Do not retain its
		// fractional y events. Close any open spans at the clip.
		let culled = SVGDeviceCoverage.clipLine(a, b, to: window, cullRight: !convex && !keepBothSides) { from, to in
			if let line = Edge(from, to, origin: origin) { appendClipped(line) }
		}
		if culled { openRight = true }
	}

	private mutating func appendCurve(_ curve: SVGQuadraticEdge.Curve, origin: CGPoint, remaining: inout Int) {
		guard let clip else {
			if let edge = Edge(curve, origin: origin) {
				remaining -= edge.remaining.count
				edges.append(edge)
			}
			return
		}
		curve.monotone(axis: 0) { part in
			if !keepBothSides, min(part.start.x, part.end.x) >= Float(clip.maxX) {
				openRight = true
				return
			}
			let down = part.start.y < part.end.y
			let ordered = down ? part : SVGQuadraticEdge.Curve(part.end, part.control, part.start)
			var pieces: [(Edge, Bool)] = []
			ordered.clipped(to: clip) { portion, side in
				let first = down ? portion.start : portion.end
				let last = down ? portion.end : portion.start
				let edge: Edge?
				if let side {
					edge = Edge(CGPoint(x: CGFloat(side), y: CGFloat(first.y)),
						CGPoint(x: CGFloat(side), y: CGFloat(last.y)), origin: origin)
				} else {
					edge = Edge(.init(first, portion.control, last), origin: origin)
				}
				if let edge {
					remaining -= 1 + edge.remaining.count
					pieces.append((edge, side != nil))
				}
			}
			if ordered.start.x > ordered.end.x { pieces.reverse() }
			for (edge, vertical) in pieces {
				if vertical { appendClipped(edge) } else { edges.append(edge) }
			}
		}
	}

	private mutating func appendCubic(_ curve: SVGCubicCurve, origin: CGPoint, remaining: inout Int) {
		func add(_ part: SVGCubicCurve, side: Float?) {
			if let side {
				let first = CGPoint(x: CGFloat(side), y: CGFloat(part.a.y))
				let last = CGPoint(x: CGFloat(side), y: CGFloat(part.d.y))
				if let edge = Edge(first, last, origin: origin) { appendClipped(edge) }
				remaining -= 1
			} else {
				let lines = part.lines(origin: origin)
				remaining -= lines.count
				if let edge = Edge(lines, down: part.a.y < part.d.y) { edges.append(edge) }
			}
		}
		curve.monotone { part in
			if let clip {
				if part.clipped(to: clip, retainRight: keepBothSides, emit: add) { openRight = true }
			} else {
				add(part, side: nil)
			}
		}
	}

	private mutating func appendLines(_ points: inout [CGPoint], origin: CGPoint) {
		for pair in zip(points, points.dropFirst()) {
			appendLine(pair.0, pair.1, origin: origin)
		}
		points.removeAll(keepingCapacity: true)
	}

	private mutating func endContour(_ points: inout [CGPoint], _ start: inout CGPoint?, origin: CGPoint) {
		if let first = start {
			points.append(first)
			appendLines(&points, origin: origin)
			start = nil
		} else {
			append(&points, origin: origin)
		}
	}

	private init?(path: CGPath, origin: CGPoint, clip: CGRect?, keepBothSides: Bool = false, hull: CGRect? = nil) {
		self.clip = clip
		self.keepBothSides = keepBothSides
		// Choose the mask using the original contour, then clip the
		// pixels. A crop can be much smaller than the source stroke.
		let box = (hull ?? path.boundingBoxOfPath).integral
		sourceSize = box.size
		if let clip {
			clipLeft = box.minX <= clip.minX
			clipRight = box.maxX >= clip.maxX
		}
		if clip != nil {
			var contours = 0
			path.applyWithBlock { item in
				if item.pointee.type == .moveToPoint { contours += 1 }
			}
			if contours > 1 { convex = false }
		}
		var points: [CGPoint] = []
		var curveStart: CGPoint?
		var valid = true, remaining = 8192
		func usable(_ p: CGPoint) -> Bool { abs(p.x) < 32_768 && abs(p.y) < 32_768 }
		func vector(_ p: CGPoint) -> SIMD2<Float> { SIMD2(Float(p.x), Float(p.y)) }
		path.applyWithBlock { item in
			guard valid else { return }
			remaining -= 1
			guard remaining > 0 else { valid = false; return }
			let command = item.pointee
			switch command.type {
			case .moveToPoint, .addLineToPoint:
				if command.type == .moveToPoint { endContour(&points, &curveStart, origin: origin) }
				// Quantize after applying the complete device transform.
				// Translating a fractional dash can move it across a
				// sampling threshold even without clipping the path.
				let device = vector(command.points[0])
				let p = CGPoint(x: CGFloat(device.x), y: CGFloat(device.y))
				vertices += 1
				guard usable(p) else { valid = false; return }
				if points.last != p { points.append(p) }
			case .addQuadCurveToPoint:
				vertices += 2
				let b = command.points[0], c = command.points[1]
				guard let a = points.last, usable(b), usable(c) else { valid = false; return }
				if curveStart == nil { curveStart = points.first }
				convex = false
				appendLines(&points, origin: origin)
				SVGQuadraticEdge.Curve(vector(a), vector(b), vector(c)).monotone {
					appendCurve($0, origin: origin, remaining: &remaining)
				}
				points.append(c)
			case .addCurveToPoint:
				vertices += 3
				let b = command.points[0], c = command.points[1], d = command.points[2]
				guard let a = points.last, usable(b), usable(c), usable(d) else { valid = false; return }
				if curveStart == nil { curveStart = points.first }
				convex = false
				appendLines(&points, origin: origin)
				appendCubic(SVGCubicCurve(vector(a), vector(b), vector(c), vector(d)),
							origin: origin, remaining: &remaining)
				points.append(d)
			case .closeSubpath:
				if points.last != (curveStart ?? points.first) { vertices += 1 }
				endContour(&points, &curveStart, origin: origin)
			default: valid = false
			}
		}
		guard valid else { return nil }
		endContour(&points, &curveStart, origin: origin)
		guard remaining >= 0, edges.count > (openRight ? 0 : 1), edges.reduce(0, { $0 + $1.lastRow - $1.top }) <= 131_072 else { return nil }
		edges.sort {
			if $0.top != $1.top { return $0.top < $1.top }
			return $0.x == $1.x ? $0.slope < $1.slope : $0.x < $1.x
		}
	}

	/// Keep a flat fill and its stroke in one buffer. Rounding them to
	/// separate transparent images loses a level at partially covered edges.
	static func drawPolyline(_ path: CGPath, attributes: SVGPaintAttributes, strokeOnly: Bool,
							 width: Double, opacity: Double, viewport: CGRect, in context: GraphicsContext) -> Bool {
		guard width > 0, width.isFinite, attributes.paintOrder == .normal, !attributes.nonScalingStroke,
			  attributes.strokeOpacity == 1, attributes.fillOpacity == 1, attributes.strokeDashArray.isEmpty,
			  attributes.markerStart == .none, attributes.markerMid == .none, attributes.markerEnd == .none,
			  let stroke = SVGRasterSurface.color(attributes.stroke, current: attributes.color), stroke.alpha == 1,
			  let fill = SVGRasterSurface.color(strokeOnly ? .none : attributes.fill, current: attributes.color),
			  fill.alpha == 1 || fill.alpha == 0, !path.isRect(nil) else { return false }
		let scale = context.environment.displayScale
		var matrix = context.transform.concatenating(.init(scaleX: scale, y: scale))
		let hairline = attributes.strokeLineCap == .butt &&
			abs(width * hypot(matrix.a, matrix.b) - 1) < 1e-7 &&
			abs(width * hypot(matrix.c, matrix.d) - 1) < 1e-7 &&
			abs(matrix.a * matrix.c + matrix.b * matrix.d) < 1e-7
		guard hairline || fill.alpha == 1, let device = path.copy(using: &matrix) else { return false }
		var frame: CGRect
		let contour: CGPath?
		if hairline {
			frame = device.boundingBoxOfPath.insetBy(dx: -1, dy: -1).integral
			contour = nil
		} else {
			guard attributes.strokeLineCap != .round, attributes.strokeLineJoin != .round,
				  let outline = attributes.outline(of: path, width: width, transform: context.transform),
				  let converted = outline.copy(using: &matrix) else { return false }
			contour = converted
			frame = device.boundingBoxOfPath.union(converted.boundingBoxOfPath).integral
		}
		let window = viewport.applying(.init(scaleX: scale, y: scale)).integral
		frame = frame.intersection(window)
		guard !frame.isEmpty else { return true }
		guard let surface = SVGRasterSurface(region: frame, scale: scale, transform: .identity) else { return false }
		let w = surface.raster.width, h = surface.raster.height
		let success = surface.withPixels { pixels in
			let fillBox = device.boundingBoxOfPath.integral
			if fill.alpha == 1, window.intersects(fillBox) {
				let clip = window.contains(fillBox) ? nil : window
				guard let shape = Self(path: device, origin: frame.origin, clip: clip),
					  shape.scan(pixels, width: w, height: h, rule: attributes.fillRule, color: fill,
								 opacity: 1, convexCurve: false) else { return false }
			}
			if let contour {
				let clip = window.contains(contour.boundingBoxOfPath.integral) ? nil : window
				guard let shape = Self(path: contour, origin: frame.origin, clip: clip) else { return false }
				return shape.scan(pixels, width: w, height: h, rule: .winding, color: stroke,
								  opacity: 1, convexCurve: false, over: true)
			}
			func byte(_ n: Double) -> UInt16 { UInt16((max(0, min(1, n)) * 255).rounded()) }
			let rgb = SIMD4<UInt16>(byte(stroke.red), byte(stroke.green), byte(stroke.blue), 255)
			return SVGHairline(pixels: pixels, origin: frame.origin, width: w, height: h, rgb: rgb).paint(device)
		}
		return success && surface.draw(in: context, opacity: opacity)
	}

	static func draw(_ path: CGPath, rule: FillRule, color: Color, opacity: Double,
					 viewport: CGRect? = nil, in context: GraphicsContext) -> Bool {
		guard opacity > 0, let layer = raster(path, rule: rule, color: color, opacity: opacity, viewport: viewport, in: context) else { return false }
		return layer.draw(in: context, opacity: 1)
	}

	static func raster(_ path: CGPath, rule: FillRule, color: Color, opacity: Double = 1,
					   viewport: CGRect? = nil, in context: GraphicsContext) -> SVGRasterSurface? {
		guard color.alpha > 0, opacity.isFinite else { return nil }
		let scale = context.environment.displayScale
		var matrix = context.transform.concatenating(.init(scaleX: scale, y: scale))
		var box = CGRect.zero
		if matrix.b == 0 && matrix.c == 0 && path.isRect(&box) { return nil }
		guard let device = path.copy(using: &matrix), !device.isEmpty else { return nil }
		return rasterDevice(device, rule: rule, color: color, opacity: opacity, viewport: viewport, scale: scale)
	}

	static func rasterDevice(_ device: CGPath, rule: FillRule, color: Color, opacity: Double,
							 viewport: CGRect? = nil, scale: CGFloat, convexCurve: Bool = false) -> SVGRasterSurface? {
		guard color.alpha > 0, opacity.isFinite else { return nil }
		var frame = device.boundingBoxOfPath.integral
		var crop: CGRect?
		if let viewport {
			let window = viewport.applying(.init(scaleX: scale, y: scale)).integral
			if !window.contains(frame) {
				frame = frame.intersection(window)
				crop = window
			}
		}
		guard !frame.isEmpty, frame.width <= 8192, frame.height <= 8192,
			max(abs(frame.minX), abs(frame.maxX), abs(frame.minY), abs(frame.maxY)) < 32_768,
			let conversion = Self(path: device, origin: frame.origin, clip: crop, keepBothSides: convexCurve),
			let layer = SVGRasterSurface(region: frame, scale: scale, transform: .identity) else { return nil }
		let width = layer.raster.width, height = layer.raster.height
		let success = layer.withPixels {
			conversion.scan($0, width: width, height: height, rule: rule, color: color, opacity: opacity, convexCurve: convexCurve)
		}
		return success ? layer : nil
	}

	/// Rasterize directly onto previously painted siblings. Keep the
	/// scanline extent local to the contour, independent of the target.
	static func paint(_ path: CGPath, on surface: SVGRasterSurface, rule: FillRule, color: Color,
					  opacity: Double, convexCurve: Bool = false, viewport: CGRect, hull: CGRect? = nil,
					  antialiasedClip: Bool = false) -> Bool {
		let full = (hull ?? path.boundingBoxOfPath).integral
		let rect = full.intersection(surface.rect).intersection(viewport)
		guard !rect.isEmpty else { return true }
		// Only real viewport edges can clip a contour. The allocation
		// tightly encloses the paint and can touch unrelated extrema.
		guard let shape = Self(path: path, origin: rect.origin, clip: rect == full ? nil : viewport,
			keepBothSides: convexCurve, hull: hull) else { return false }
		let stride = surface.raster.width
		let start = Int(rect.minY - surface.rect.minY) * stride + Int(rect.minX - surface.rect.minX)
		return surface.withPixels {
			shape.scan($0, width: Int(rect.width), height: Int(rect.height), rule: rule, color: color,
				opacity: opacity, convexCurve: convexCurve, over: true, offset: start, rowStride: stride,
				antialiasedClip: antialiasedClip)
		}
	}

	/// Merge the device masks before the final draw. In 8-bit source-over
	/// the remaining destination is truncated, not rounded independently
	/// for every overlapping piece of a stroke.
	static func composite(_ layers: [SVGRasterSurface], opacity: Double, in context: GraphicsContext) -> Bool {
		let area = layers.reduce(CGRect.null) { $0.union($1.rect) }
		guard !layers.isEmpty, let target = SVGRasterSurface(region: area, scale: context.environment.displayScale,
			transform: .identity) else { return false }
		let stride = target.raster.width
		target.withPixels { destination in
			for layer in layers {
				let origin = Int(layer.rect.minY - area.minY) * stride + Int(layer.rect.minX - area.minX)
				let width = layer.raster.width
				layer.withPixels { source in
					for i in source.indices where source[i].w > 0 {
						let offset = origin + (i / width) * stride + (i % width)
						let paint = source[i]
						let back = SIMD4<UInt16>(truncatingIfNeeded: destination[offset])
						let remainder = (back &* (256 - UInt16(paint.w))) &>> 8
						destination[offset] = paint &+ Pixel(truncatingIfNeeded: remainder)
					}
				}
			}
		}
		return target.draw(in: context, opacity: opacity)
	}

	private func scan(_ pixels: UnsafeMutableBufferPointer<Pixel>, width: Int, height: Int,
					  rule: FillRule, color: Color, opacity: Double, convexCurve: Bool, over: Bool = false,
					  offset: Int = 0, rowStride: Int? = nil, antialiasedClip: Bool = false) -> Bool {
		let stride = rowStride ?? width
		guard let first = edges.first, first.top >= 0,
			  edges.allSatisfy({ $0.lastRow <= height * 4 }) else { return false }
		let paint = SVGRasterSurface.pixel(color, opacity: opacity)
		let rgb = SIMD4<UInt16>(truncatingIfNeeded: paint)
		if convexCurve {
			func side(_ direction: Int) -> [SVGQuadraticEdge] {
				var lines: [SVGQuadraticEdge] = []
				for edge in edges where edge.winding == direction {
					lines.append(SVGQuadraticEdge(x: edge.x, top: edge.top, end: edge.end, slope: edge.slope,
						inverse: edge.inverse, smooth: edge.smooth))
					lines.append(contentsOf: edge.remaining)
				}
				return lines
			}
			var left = side(-1), right = side(1)
			if let a = left.first, let b = right.first, a.x == b.x ? a.slope > b.slope : a.x > b.x {
				swap(&left, &right)
			}
			return SVGRoundedCoverage.scan(pixels, start: offset, width: width, height: height, stride: stride,
				paint: paint, left: left, right: right,
				fullBounds: sourceSize, clipsColumns: clipsColumns, over: over)
		}
		let runs = antialiasedClip || sourceSize.width > 32 || ceil(sourceSize.width / 4) * 4 * sourceSize.height > 1024
		// In the small mask path the storage itself clips subpixel drift.
		let clampLeft = !runs || clipLeft, clampRight = !runs || clipRight
		// Antialiased clips consume complete rows in order. Even
		// narrow outlines must accumulate coverage before the clip.
		let ordered = antialiasedClip && !convex
		let tinted = runs && !clipsColumns && (rgb.w < 255 ? over : rgb.x != 0 || rgb.y != 0 || rgb.z != 0)
		// Dense outlines already schedule many fractional bands.
		// In this case only check crossings when an edge is inserted.
		let dense = vertices > height * 2
		var active: [Edge] = []
		var row = [UInt8](repeating: 0, count: width)
		var partial: [Range<Int>] = []
		var pairs = [Bool](repeating: false, count: over ? width : 0)
		let record: ((Int) -> Void)? = over && tinted ? { start in
			for i in start...start + 1 where pairs.indices.contains(i) { pairs[i] = true }
		} : nil
		var index = 0, y = first.top, budget = 8_388_608
		while index < edges.count || !active.isEmpty {
			if active.isEmpty && y < edges[index].top { y = edges[index].top }
			let firstNew = index
			let previousRight = active.last?.x
			while index < edges.count && edges[index].top <= y {
				var edge = edges[index]
				edge.x += ((y - edge.top) * edge.slope) >> 2
				active.append(edge)
				index += 1
			}
			// Keep the order of edges that meet at a clip boundary.
			// When an incoming edge overtakes a vertical one, the
			// first crossing still needs a fractional step.
			active.sort { $0.x < $1.x }
			var step = 4 - y % 4
			if index < edges.count { step = min(step, edges[index].top - y) }
			for edge in active { step = min(step, edge.end - y) }
			// A smooth continuation through an edge of the viewport
			// advances to the whole row. The continuation itself starts
			// at the new y so the two bands do not overlap.
			if convex, clip != nil, active.count == 2, index < edges.count, step < 4 - y % 4 {
				let first = active[0].end < active[1].end ? 0 : 1
				let current = active[first], other = active[1 - first], next = edges[index]
				if current.end == next.top, other.end > next.top + 4,
				   next.end - next.top >= 4, abs(next.slope - current.slope) <= Self.unit {
					step = 4 - y % 4
				}
			}
			if !convex {
				if step == 3 { step = 1 }
				// When new edges are inserted inside the active set, the
				// only insertions beyond the old right edge also face
				// the next pending edge. Ties stay inside the old extent.
				if let previousRight, firstNew < index, index < edges.count,
					edges[firstNew].x < previousRight, let right = active.last,
					right.x > previousRight, right.top == y, right.x + right.slope > edges[index].x + edges[index].slope {
					step = 1
				}
				for i in active.indices.dropFirst() {
					let a = active[i - 1], b = active[i]
					if firstNew > 0, !dense || a.top == y || b.top == y,
					   a.x + a.slope > b.x + b.slope { step = 1; break }
				}
			}
			guard step > 0 else { return false }
			var winding = 0, lastColumn = 0, leadingIndex = 0
			var leading: Boundary?
			for i in active.indices {
				let edge = active[i]
				let boundary = edge.boundary(height: step, convex: convex)
				active[i].x += (step * edge.slope) >> 2
				winding += edge.winding
				let inside = rule == .winding ? winding != 0 : !winding.isMultiple(of: 2)
				if inside {
					if leading == nil {
						leading = boundary
						leadingIndex = i
					}
					continue
				}
				guard let left = leading else { continue }
				leading = nil
				let start = min(width, max(0, min(left.top, left.bottom) >> 16))
				let end = min(width, max(0, (max(boundary.top, boundary.bottom) + 65535) >> 16))
				guard end >= start else { continue }
				budget -= end - start
				guard budget >= 0 else { return false }
				let nearby = i + 1 < active.count && boundary.bottom + Self.unit >= active[i + 1].x - abs(active[i + 1].slope)
				// Compare before clamping. A sloped edge can finish just
				// beyond the first column, requiring buffered coverage.
				let previous = clampLeft ? min(max(0, left.top), left.bottom) >> 16 : start
				let buffered = ordered || step < 4 || (!convex && (lastColumn > previous || nearby))
				SVGTrapezoid(left: left, right: boundary, height: step, buffered: buffered, tinted: tinted).add(to: &row, clipLeft: clampLeft, clipRight: clampRight, pair: record)
				if runs && buffered { partial.append(start..<end) }
				lastColumn = end
			}
			if let left = leading, openRight {
				let column = min(width, max(0, min(left.top, left.bottom) >> 16))
				budget -= width - column
				guard budget >= 0 else { return false }
				let edge = width << 16
				let right = Boundary(top: edge, bottom: edge, inverse: 0)
				// With the final closing edge outside the viewport, test the
				// preceding edge at the bottom of the band. Close dashes
				// can contribute to one pixel despite distinct top edges.
				let next = active[leadingIndex]
				let nearby = leadingIndex > 0 && next.end > y + step &&
					active[leadingIndex - 1].x + Self.unit >= next.x - abs(next.slope)
				let buffered = ordered || step < 4 || nearby
				SVGTrapezoid(left: left, right: right, height: step, buffered: buffered, tinted: tinted).add(to: &row, clipLeft: clampLeft)
				if runs && buffered { partial.append(column..<width) }
			}
			guard winding == 0 || openRight else { return false }
			let current = y / 4
			y += step
			for i in active.indices where active[i].end == y && !active[i].remaining.isEmpty {
				active[i].advance()
			}
			active.removeAll { $0.end <= y }
			if y % 4 == 0 || active.isEmpty && (index == edges.count || edges[index].top / 4 != current) {
				for range in partial {
					for i in range {
						if row[i] < 8 { row[i] = 0 }
						else if row[i] > 247 { row[i] = 255 }
					}
				}
				partial.removeAll(keepingCapacity: true)
				for i in row.indices {
					let a = row[i]
					if over {
						let pos = offset + current * stride + i
						if a > 0 { pixels[pos] = SVGRasterSurface.blend(rgb, over: pixels[pos], coverage: a, paired: pairs[i]) }
						pairs[i] = false
					} else if a > 0 {
						pixels[offset + current * stride + i] = Pixel(truncatingIfNeeded: (rgb &* (UInt16(a) + 1)) &>> 8)
					}
					row[i] = 0
				}
			}
		}
		return true
	}
}
