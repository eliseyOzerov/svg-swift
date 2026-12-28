/// Integrates a horizontal band bounded by two line segments. X is
/// 16.16 fixed point, height is in quarter rows. Like the software
/// scan converter used by Chromium, use fixed precision throughout
/// so neighboring edges make the same rounding decision.
struct SVGTrapezoid {
	static let unit = 1 << 16

	/// Quantize short divisions at the reciprocal step, but avoid
	/// losing precision on long runs or very shallow edges.
	static func ratio(_ a: Int, _ b: Int) -> Int {
		guard b != 0 else { return Int(Int32.max) }
		if abs(b) >= 8 && abs(b) < 1024 && abs(a) < 4096 {
			return (a * ((64 << 16) / b)) >> 6
		}
		return (a << 16) / b
	}

	/// The area removed by one edge from each otherwise full pixel.
	/// Reflect the right edge to share the same integration on both sides.
	private struct Ramp {
		let first, last: Int
		let start, finish: Int
		let inverse: Int

		init(_ a: Int, _ b: Int, inverse: Int) {
			start = min(a, b)
			finish = max(a, b)
			first = start >> 16
			last = (finish - 1) >> 16
			self.inverse = inverse
		}

		/// The first or last partly covered pixel forms a triangle.
		private func triangle(_ width: Int) -> Int {
			let w = width >> 11
			return ((w * w * (inverse >> 11)) >> 8) & 255
		}

		func cut(_ x: Int, full: Int, overlap: Bool, buffered: Bool, tinted: Bool) -> Int {
			guard x <= last else { return 0 }
			if first == last {
				let missing = start + finish - (first << 17)
				if overlap { return ((missing >> 9) * full) >> 8 }
				let area = (2 * unit - missing) >> 9
				return full - (buffered ? (area * full) >> 8 : area)
			}
			let tail = finish - (last << 16)
			if first + 1 == last {
				let area = x == first ? triangle(((first + 1) << 16) - start) : full - triangle(tail)
				// For narrow tinted runs, coverage is multiplied into
				// the paint using the 8-bit source-over scale.
				let scale = tinted && !buffered && !overlap && area > 0 && area < 128
				return full - area + (scale ? 1 : 0)
			}
			if x == first { return full - triangle(((first + 1) << 16) - start) }
			let tailHeight = (tail * inverse) >> 16
			if x == last { return ((tail * tailHeight) >> 25) & 255 }
			return ((tailHeight + (inverse >> 1) + (last - x - 1) * inverse) >> 8) & 255
		}
	}

	struct Boundary {
		var top, bottom, inverse: Int
	}

	let left, right: Boundary
	let height: Int
	let buffered: Bool
	let tinted: Bool

	func add(to row: inout [UInt8], clipLeft: Bool = true, clipRight: Bool = true, pair: ((Int) -> Void)? = nil) {
		let limit = row.count << 16
		// When the work buffer just fits the contour, an edge can land
		// slightly across its boundary. Integrate the whole triangle, then
		// discard the pixel outside. Only a viewport cuts through the band.
		let minimum = clipLeft ? 0 : -Self.unit
		let maximum = clipRight ? limit : limit + Self.unit
		let ul = max(minimum, min(maximum, left.top)), ur = max(minimum, min(maximum, right.top))
		var ll = max(minimum, min(maximum, left.bottom)), lr = max(minimum, min(maximum, right.bottom))
		guard ul <= ur else { return }
		if ll > lr {
			// Crossing inside the band. Close it where the two horizontal
			// projections overlap, instead of accumulating a negative area.
			let low = max(min(ul, ll), min(ur, lr))
			let high = min(max(ul, ll), max(ur, lr))
			ll = (low + high) / 2
			lr = ll
		}
		guard ul != ur || ll != lr else { return }
		let leading = Ramp(ul, ll, inverse: left.inverse)
		let trailing = Ramp(limit - ur, limit - lr, inverse: right.inverse)
		let first = max(0, leading.first)
		let end = min(row.count, row.count - trailing.first)
		guard first < end else { return }
		let full = (height * 255 + 2) / 4
		if row.count - trailing.first == leading.first + 1 {
			let coverage = min(255, (ur - ul + lr - ll) >> 9)
			let alpha = buffered ? (coverage * full) >> 8 : coverage
			row[first] = UInt8(clamping: Int(row[first]) + alpha)
			return
		}
		let overlap = leading.last + 1 > row.count - 1 - trailing.last
		if let pair, tinted, !buffered, !overlap {
			if leading.last == leading.first + 1 { pair(leading.first) }
			if trailing.last == trailing.first + 1 { pair(row.count - 1 - trailing.last) }
		}
		let attenuate = tinted && pair == nil
		for x in first..<end {
			let a = leading.cut(x, full: full, overlap: overlap, buffered: buffered, tinted: attenuate)
			let b = trailing.cut(row.count - x - 1, full: full, overlap: overlap, buffered: buffered, tinted: attenuate)
			let delta = max(0, full - a - b)
			row[x] = UInt8(clamping: Int(row[x]) + delta)
		}
	}
}
