import CoreGraphics
import Foundation

/// One-device-pixel centerlines share coverage between two consecutive
/// samples along the minor axis. Draw the segments in order so corners
/// blend into the previously painted fill and stroke.
struct SVGHairline {
	let pixels: UnsafeMutableBufferPointer<SVGRasterSurface.Pixel>
	let origin: CGPoint
	let width, height: Int
	let rgb: SIMD4<UInt16>

	func paint(_ path: CGPath) -> Bool {
		var start = CGPoint.zero, current = CGPoint.zero
		var budget = 131_072
		var valid = true
		path.applyWithBlock { item in
			guard valid else { return }
			let command = item.pointee
			switch command.type {
			case .moveToPoint: start = command.points[0]; current = start
			case .addLineToPoint, .closeSubpath:
				let end = command.type == .closeSubpath ? start : command.points[0]
				valid = segment(current, end, budget: &budget)
				current = end
			default: valid = false
			}
		}
		return valid
	}

	/// Clip the centerline with one extra sample on each side before
	/// quantizing its endpoints. This keeps both neighbors of a
	/// hairline while limiting slope error on long offscreen segments.
	private func segment(_ from: CGPoint, _ to: CGPoint, budget: inout Int) -> Bool {
		func usable(_ p: CGPoint) -> Bool { abs(p.x) < 32768 && abs(p.y) < 32768 }
		guard usable(from), usable(to) else { return false }
		let bounds = CGRect(x: origin.x, y: origin.y, width: CGFloat(width), height: CGFloat(height))
			.insetBy(dx: -1, dy: -1)
		var a = from, b = to
		for (axis, low, high) in [(0, bounds.minY, bounds.maxY), (1, bounds.minX, bounds.maxX)] {
			let vertical = axis == 0
			let u = vertical ? a.y : a.x, v = vertical ? b.y : b.x
			guard min(u, v) <= high, max(u, v) >= low else { return true }
			guard u != v else { continue }
			func cut(_ t: CGFloat) -> CGPoint {
				let first = vertical ? a.x : a.y, last = vertical ? b.x : b.y
				let other = CGFloat(Float(first + (last - first) * (t - u) / (v - u)))
				return vertical ? CGPoint(x: other, y: t) : CGPoint(x: t, y: other)
			}
			let start = u < low || u > high ? cut(max(low, min(high, u))) : a
			if v < low || v > high { b = cut(max(low, min(high, v))) }
			a = start
		}
		let ax = Int(a.x * 64), ay = Int(a.y * 64), bx = Int(b.x * 64), by = Int(b.y * 64)
		let horizontal = abs(bx - ax) > abs(by - ay)
		var (u, v, end, other) = horizontal ? (ax, ay, bx, by) : (ay, ax, by, bx)
		if u > end { swap(&u, &end); swap(&v, &other) }
		guard u < end else { return true }
		let first = u >> 6, stop = (end + 63) >> 6
		budget -= stop - first
		guard budget >= 0 else { return false }
		let slope = ((other - v) << 16) / (end - u)
		var center = (v << 10) + ((slope * (32 - (u & 63)) + 32) >> 6) + 32_768
		let paired = a == from && b == to && slope != 0 && (rgb.x > 0 || rgb.y > 0 || rgb.z > 0)
		for i in first..<stop {
			let length = min(end, (i + 1) << 6) - max(u, i << 6)
			let j = center >> 16
			let weight = (center >> 8) & 255
			func paint(_ p: Int, _ coverage: Int) {
				let x = (horizontal ? i : p) - Int(origin.x)
				let y = (horizontal ? p : i) - Int(origin.y)
				guard x >= 0, x < width, y >= 0, y < height else { return }
				let offset = y * width + x
				pixels[offset] = SVGRasterSurface.blend(rgb, over: pixels[offset],
					coverage: UInt8((coverage * length) >> 6), paired: paired)
			}
			paint(j - 1, 255 - weight)
			paint(j, weight)
			center += slope
		}
		return true
	}
}
