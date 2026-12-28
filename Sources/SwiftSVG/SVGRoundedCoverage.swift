import CoreGraphics
import Foundation

/// Coverage for device-aligned ellipses and rounded rectangles. The
/// source has to be rounded before applying any linear RGB filters.
enum SVGRoundedCoverage {
	typealias Point = SIMD2<Float>
	private typealias Edge = SVGQuadraticEdge

	/// An oval or capsule can have a tiny reversal at a tangent
	/// after conversion to device precision. Use the convex walk
	/// only if the projected control polygon keeps its orientation.
	static func consistentTurns(_ hull: [Point]) -> Bool {
		var direction: Float = 0
		return hull.indices.allSatisfy { i in
			let u = hull[(i + 1) % hull.count] - hull[i]
			let v = hull[(i + 2) % hull.count] - hull[(i + 1) % hull.count]
			let turn = u.x * v.y - u.y * v.x
			if direction == 0 { direction = turn }
			return direction * turn >= 0
		}
	}

	/// A tile repeats from the filter boundary. An ordinary source
	/// uses the geometry bounds, even if its region is much larger.
	struct FilterInput {
		let window: CGRect
		let tileOrigin: CGPoint?
	}

	/// Preserve the original ellipse or corner radii through a reference.
	/// A generic CGPath loses that distinction after cubic conversion.
	struct Geometry {
		let bounds: CGRect
		let rx, ry: Double

		init(bounds: CGRect, rx: Double, ry: Double) {
			self.bounds = bounds
			self.rx = rx
			self.ry = ry
		}

		/// The ellipse arrives as an origin and diameter. Quantize
		/// both in local coordinates before computing the opposite edge.
		init?(oval frame: CGRect) {
			let radii = Point(Float(frame.width), Float(frame.height)) * 0.5
			let start = Point(Float(frame.midX), Float(frame.midY)) - radii
			let end = start + radii * 2
			guard start.x < end.x, start.y < end.y, start.x.isFinite, start.y.isFinite,
				end.x.isFinite, end.y.isFinite else { return nil }
			bounds = CGRect(x: Double(start.x), y: Double(start.y),
				width: Double(end.x) - Double(start.x), height: Double(end.y) - Double(start.y))
			rx = bounds.width / 2
			ry = bounds.height / 2
		}

		init?(_ element: SVGElement) {
			switch element {
			case .circle(let circle):
				rx = circle.r
				ry = circle.r
				bounds = CGRect(x: circle.cx - rx, y: circle.cy - ry, width: 2 * rx, height: 2 * ry)
			case .ellipse(let ellipse):
				(rx, ry) = ellipse.usedRadii
				bounds = CGRect(x: ellipse.cx - rx, y: ellipse.cy - ry, width: 2 * rx, height: 2 * ry)
			case .rect(let rect):
				(rx, ry) = rect.usedCornerRadii
				bounds = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
			default: return nil
			}
			guard rx > 0, ry > 0, bounds.width > 0, bounds.height > 0 else { return nil }
		}

		/// Project each conic before converting it to quadratics. Applying
		/// a transform to a cubic approximation loses the extrema and can
		/// change the sampling density of the whole quadrant.
		func projected(_ matrix: CGAffineTransform) -> (path: CGPath, convex: Bool) {
			let path = CGMutablePath()
			func point(_ x: Double, _ y: Double) -> CGPoint {
				let p = Point(Float(matrix.a), Float(matrix.b)) * Float(x)
				let q = Point(Float(matrix.c), Float(matrix.d)) * Float(y)
				let device = (p + q) + Point(Float(matrix.tx), Float(matrix.ty))
				return CGPoint(x: CGFloat(device.x), y: CGFloat(device.y))
			}
			let l = bounds.minX, r = bounds.maxX, t = bounds.minY, b = bounds.maxY
			var hull: [Point] = []
			path.move(to: point(l + rx, t))
			func corner(_ start: CGPoint, _ control: CGPoint, _ end: CGPoint) {
				if path.currentPoint != start { path.addLine(to: start) }
				func vector(_ p: CGPoint) -> Point { Point(Float(p.x), Float(p.y)) }
				hull.append(vector(start))
				hull.append(vector(control))
				conic(vector(start), vector(control), vector(end), weight: sqrt(0.5)) { _, c, p in
					path.addQuadCurve(to: CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)),
						control: CGPoint(x: CGFloat(c.x), y: CGFloat(c.y)))
				}
			}
			corner(point(r - rx, t), point(r, t), point(r, t + ry))
			corner(point(r, b - ry), point(r, b), point(r - rx, b))
			corner(point(l + rx, b), point(l, b), point(l, b - ry))
			corner(point(l, t + ry), point(l, t), point(l + rx, t))
			path.closeSubpath()
			let oval = rx * 2 == bounds.width && ry * 2 == bounds.height
			return (path, oval && consistentTurns(hull))
		}

		func paint(on surface: SVGRasterSurface, color: Color, local: CGAffineTransform = .identity,
				   opacity: Double = 1, over: Bool = false, cropToImage: Bool = false,
				   clip: CGRect? = nil, filterInput: FilterInput? = nil) -> Bool {
			let matrix = local.concatenating(surface.transform)
			guard opacity.isFinite, matrix.b == 0, matrix.c == 0 else { return false }
			let frame = bounds.applying(matrix)
			let area = frame.offsetBy(dx: -surface.rect.minX, dy: -surface.rect.minY)
			var offset = CGPoint.zero
			if let filterInput {
				guard !filterInput.window.isEmpty else { return true }
				let edge = filterInput.tileOrigin ?? frame.integral.origin
				offset.x = 1 - max(filterInput.window.minX, edge.x)
				offset.y = 1 - max(filterInput.window.minY, edge.y)
			}
			let window = filterInput?.window.offsetBy(dx: offset.x, dy: offset.y) ?? clip
			let origin = CGPoint(x: surface.rect.minX + offset.x, y: surface.rect.minY + offset.y)
			// An ellipse has a shared midpoint at each pair of tangents.
			// Construct those points before the object-to-device transform.
			let center: Point? = !cropToImage && 2 * rx == bounds.width && 2 * ry == bounds.height
				? Point(Float(Double(Float(bounds.midX)) * matrix.a + matrix.tx + offset.x),
					Float(Double(Float(bounds.midY)) * matrix.d + matrix.ty + offset.y))
				: nil
			let pixel = SVGRasterSurface.pixel(color, opacity: opacity)
			return surface.withPixels {
				SVGRoundedCoverage.paint(to: $0, stride: surface.raster.width, shape: area,
					origin: origin, rx: rx * abs(matrix.a), ry: ry * abs(matrix.d),
					filtered: filterInput != nil, color: pixel, cropToImage: cropToImage, clip: window, center: center, over: over)
			}
		}
	}

	/// Split the rational quadrant until an ordinary quadratic is within
	/// a quarter pixel. Chromium 148 weights the control point before
	/// normalizing the sum. The order matters at device-grid boundaries.
	static func quadratics(center: Point, radii: Point, right: Bool, bottom: Bool,
						   emit: (Point, Point, Point) -> Void) {
		let side = center + Point(right ? radii.x : -radii.x, 0)
		let cap = center + Point(0, bottom ? radii.y : -radii.y)
		let vertex = Point(side.x, cap.y)
		conic(cap, vertex, side, weight: sqrt(0.5)) { a, b, c in
			emit(bottom ? c : a, b, bottom ? a : c)
		}
	}

	static func conic(_ a: Point, _ b: Point, _ c: Point, weight: Float,
					  emit: (Point, Point, Point) -> Void) {
		func split(_ a: Point, _ b: Point, _ c: Point, weight: Float, error: Double, depth: Int) {
			guard depth < 5, error > 0.25 else {
				emit(a, b, c)
				return
			}
			let scale = 1 / (1 + weight)
			let weighted = b * weight
			var middle = (a + weighted * 2 + c) * (scale / 2)
			var left = (a + weighted) * scale, right = (c + weighted) * scale
			// A tangent can move just below an integral scanline after a
			// split. Preserve the y order of monotone parent quadrants.
			func between(_ y: Float, _ low: Float, _ high: Float) -> Bool {
				min(low, high) <= y && y <= max(low, high)
			}
			if between(b.y, a.y, c.y) {
				middle.y = max(min(a.y, c.y), min(max(a.y, c.y), middle.y))
				if !between(left.y, a.y, middle.y) { left.y = a.y }
				if !between(right.y, middle.y, c.y) { right.y = c.y }
			}
			let next = sqrt((1 + weight) / 2)
			split(a, left, middle, weight: next, error: error / 4, depth: depth + 1)
			split(middle, right, c, weight: next, error: error / 4, depth: depth + 1)
		}
		let bend = a - b * 2 + c
		let error = hypot(Double(bend.x), Double(bend.y)) * Double(1 - weight) / (4 * Double(1 + weight))
		split(a, b, c, weight: weight, error: error, depth: 0)
	}

	private static func edges(_ shape: CGRect, origin: CGPoint, rx: Double, ry: Double, right: Bool, crop: CGSize?, center: Point?) -> [Edge] {
		let x = right ? shape.maxX - rx : shape.minX + rx
		var lines: [Edge] = []
		for bottom in [false, true] {
			let y = bottom ? shape.maxY - ry : shape.minY + ry
			quadratics(center: center ?? Point(Float(x), Float(y)), radii: Point(Float(rx), Float(ry)),
					   right: right, bottom: bottom) { a, b, c in
				if let crop {
					let offset = Point(Float(origin.x), Float(origin.y))
					Edge.Curve(a, b, c).monotone(axis: 0) { piece in
						Edge.Curve(piece.start - offset, piece.control - offset, piece.end - offset)
							.clipped(to: crop, into: &lines)
					}
				} else { Edge.append(a, b, c, origin: origin, to: &lines) }
			}
		}
		var top = (Int((shape.minY + ry) * 256) + 32) >> 6
		var end = (Int((shape.maxY - ry) * 256) + 32) >> 6
		var side = Int((right ? shape.maxX : shape.minX) * 256) - Int(origin.x) * 256
		if let crop {
			top = max(Int(origin.y) * 4, top)
			end = min(Int(origin.y + crop.height) * 4, end)
			side = max(0, min(Int(crop.width) * 256, side))
		}
		if end > top {
			let startY = Int(origin.y) * 4
			lines.append(Edge(x: side << 8, top: top - startY, end: end - startY, slope: 0,
							  inverse: Int(Int32.max), smooth: nil))
		}
		lines.sort { $0.top < $1.top }
		guard crop != nil else { return lines }
		// Adjacent offscreen arcs project onto a single vertical
		// boundary. Their internal vertices must not split a scanline.
		var combined: [Edge] = []
		for edge in lines {
			if let prior = combined.last, prior.continuation == nil, edge.continuation == nil,
			   prior.x == edge.x, prior.end == edge.top {
				combined[combined.count - 1] = Edge(x: prior.x, top: prior.top, end: edge.end,
					slope: 0, inverse: prior.inverse, smooth: nil)
			} else {
				combined.append(edge)
			}
		}
		return combined
	}

	/// Correct an existing opaque rounded rectangle before a filter.
	/// Leave partial, clipped or noncircular corners to the source painter.
	static func apply(to pixels: UnsafeMutableBufferPointer<SIMD4<UInt8>>, stride: Int,
					  shape: CGRect, origin: CGPoint, rx: Double, ry: Double, inputClip: CGRect? = nil) {
		guard rx == ry, rx >= 1, rx.rounded() == rx, shape == shape.integral else { return }
		_ = paint(to: pixels, stride: stride, shape: shape, origin: origin, rx: rx, ry: ry, filtered: true,
				  clip: inputClip?.offsetBy(dx: origin.x, dy: origin.y))
	}

	static func paint(to pixels: UnsafeMutableBufferPointer<SIMD4<UInt8>>, stride: Int,
					  shape: CGRect, origin: CGPoint, rx: Double, ry: Double, filtered: Bool = false,
					  color: SIMD4<UInt8>? = nil, cropToImage: Bool = false, clip: CGRect? = nil,
					  center: Point? = nil, over: Bool = false) -> Bool {
		// feImage paints into the referenced picture's integer device
		// bounds. Crop curves there, before scan conversion. A normal
		// shape instead keeps every pixel it touches, in viewport space.
		var area = shape.integral
		var frame = shape.offsetBy(dx: origin.x, dy: origin.y)
		var cropped = cropToImage
		var clipsColumns = false
		if cropToImage {
			let x = floor(shape.minX + 0.5), y = floor(shape.minY + 0.5)
			area = CGRect(x: x, y: y, width: floor(shape.maxX + 0.5) - x, height: floor(shape.maxY + 0.5) - y)
			if let clip {
				let window = clip.offsetBy(dx: -origin.x, dy: -origin.y).integral
				area = area.intersection(window)
				guard !area.isEmpty else { return true }
			}
			clipsColumns = area.minX > shape.minX || area.maxX < shape.maxX
			frame = shape.offsetBy(dx: 1 - area.minX, dy: 1 - area.minY)
		} else if let clip, color != nil || filtered {
			let visible = clip.offsetBy(dx: -origin.x, dy: -origin.y).integral
			if !visible.contains(area) {
				clipsColumns = visible.minX > area.minX || visible.maxX < area.maxX
				area = area.intersection(visible)
				guard !area.isEmpty else { return true }
				cropped = true
			}
		}
		guard rx > 0, ry > 0, 2 * rx <= shape.width + 1e-6, 2 * ry <= shape.height + 1e-6,
			area.minX >= 0, area.minY >= 0, !area.isEmpty, stride > 0,
			area.maxX <= CGFloat(stride), area.maxY <= CGFloat(pixels.count / stride),
			max(abs(frame.minX), abs(frame.maxX), abs(frame.minY), abs(frame.maxY)) < 32768,
			area.width <= 8192, area.height <= 8192 else { return false }
		guard color != nil || (shape.minX >= 0 && shape.minY >= 0 && shape.maxX <= CGFloat(stride)
			&& shape.maxY <= CGFloat(pixels.count / stride)) else { return false }
		let paint = color ?? pixels[Int(shape.midY) * stride + Int(shape.midX)]
		guard color != nil || paint.w == 255 else { return false }
		let location = cropToImage ? CGPoint(x: 1, y: 1) : CGPoint(x: origin.x + area.minX, y: origin.y + area.minY)
		let crop = cropped ? area.size : nil
		let left = edges(frame, origin: location, rx: rx, ry: ry, right: false, crop: crop, center: center)
		let right = edges(frame, origin: location, rx: rx, ry: ry, right: true, crop: crop, center: center)
		let start = Int(area.minY) * stride + Int(area.minX)
		// If both sides snap to the very same quarter-row, the
		// contour contributes no coverage. A fallback would restore
		// an antialiased pixel which the device grid already removed.
		if left.isEmpty && right.isEmpty && frame.height < 0.25 {
			if over { return true }
			for y in 0..<Int(area.height) {
				for x in 0..<Int(area.width) { pixels[start + y * stride + x] = .zero }
			}
			return true
		}
		return scan(pixels, start: start, width: Int(area.width), height: Int(area.height),
					stride: stride, paint: paint, left: left, right: right,
					fullBounds: cropped ? shape.integral.size : nil, clipsColumns: clipsColumns, over: over)
	}

	static func scan(_ pixels: UnsafeMutableBufferPointer<SIMD4<UInt8>>, start: Int,
					 width: Int, height: Int, stride: Int, paint: SIMD4<UInt8>,
					 left: [SVGQuadraticEdge], right: [SVGQuadraticEdge],
					 fullBounds: CGSize? = nil, clipsColumns: Bool = false, over: Bool = false) -> Bool {
		guard let l = left.first, let r = right.first, l.top >= 0, r.top >= 0 else { return false }
		let leftLast = (left.dropLast().lastIndex { $0.smooth == nil } ?? -1) + 1
		let rightLast = (right.dropLast().lastIndex { $0.smooth == nil } ?? -1) + 1
		let size = fullBounds ?? CGSize(width: width, height: height)
		let runs = size.width > 32 || ceil(size.width / 4) * 4 * size.height > 1024
		let tinted = runs && !clipsColumns && (paint.w < 255 || paint.x > 0 || paint.y > 0 || paint.z > 0)
		let rgb = SIMD4<UInt16>(truncatingIfNeeded: paint)
		var alpha = [UInt8](repeating: 0, count: width)
		var pairs = [Bool](repeating: false, count: over ? width : 0)
		let record: ((Int) -> Void)? = over && tinted ? { start in
			for i in start...start + 1 where pairs.indices.contains(i) { pairs[i] = true }
		} : nil
		var i = 0, j = 0, y = max(l.top, r.top)
		var row = 0, partial = false
		func flush() {
			let address = start + row * stride
			for x in 0..<width {
				var a = alpha[x]
				if runs && partial {
					if a < 8 { a = 0 } else if a > 247 { a = 255 }
				}
				if over {
					if a > 0 {
						pixels[address + x] = SVGRasterSurface.blend(rgb, over: pixels[address + x], coverage: a, paired: pairs[x])
					}
					pairs[x] = false
				} else {
					pixels[address + x] = SIMD4<UInt8>(truncatingIfNeeded: (rgb &* (UInt16(a) + 1)) &>> 8)
				}
				alpha[x] = 0
			}
			partial = false
			row += 1
		}
		while y < height * 4 {
			while i < left.count && left[i].end <= y { i += 1 }
			while j < right.count && right[j].end <= y { j += 1 }
			guard i < left.count, j < right.count else { break }
			let a = left[i], b = right[j]
			y = max(y, a.top, b.top)
			guard y < height * 4 else { break }
			while row < y / 4 { flush() }
			var end = min(a.end, b.end)
			// A smooth continuation on one side may cross a fractional
			// row while the opposite contour still has a pending edge.
			// A simultaneous change needs a successor on both sides.
			let pending = abs(a.end - b.end) > 4 ? (i < leftLast || j < rightLast) : (i < leftLast && j < rightLast)
			if pending, (a.end > b.end + 4 || Edge.smoothJoin(left, at: i)) &&
				(b.end > a.end + 4 || Edge.smoothJoin(right, at: j)) {
				end = (end + 3) & ~3
			}
			end = min(height * 4, end)
			var x0 = a.x(at: y), x1 = b.x(at: y)
			func snap(_ x: Int) -> Int { (x + 2048) & ~4095 }
			while y < end {
				let step = min(4 - y % 4, end - y)
				let u = x0 + ((step * a.slope) >> 2)
				let v = x1 + ((step * b.slope) >> 2)
				if a.slope == 0, b.slope == 0 {
					// Parallel vertical sides form an exact rectangle.
					// Retain the full fractional width at both boundaries.
					let first = max(0, x0 >> 16), last = min(width, (x1 + 65535) >> 16)
					if first < last {
						for x in first..<last {
							let extent = min(x1, (x + 1) << 16) - max(x0, x << 16)
							let coverage = (extent * step * 255 + 131072) >> 18
							alpha[x] = UInt8(clamping: Int(alpha[x]) + coverage)
						}
					}
				} else {
					let leading = SVGTrapezoid.Boundary(top: snap(x0), bottom: snap(u), inverse: a.inverse)
					let trailing = SVGTrapezoid.Boundary(top: snap(x1), bottom: snap(v), inverse: b.inverse)
					SVGTrapezoid(left: leading, right: trailing, height: step,
						buffered: step < 4, tinted: tinted && (over || paint.w == 255)).add(to: &alpha, pair: record)
				}
				partial = partial || step < 4
				y += step
				x0 = u
				x1 = v
				if y % 4 == 0 { flush() }
			}
		}
		while row < height { flush() }
		return true
	}
}
