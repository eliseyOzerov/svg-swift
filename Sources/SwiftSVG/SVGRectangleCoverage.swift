import CoreGraphics

/// A rectangular stroke has a filled outer perimeter and an open inner
/// edge. At either edge the device grid retains eight fractional bits.
struct SVGRectangleCoverage {
	private struct Axis {
		let low, high: Int

		init(_ a: Double, _ b: Double, stroke: Bool) {
			func edge(_ x: Double) -> Int {
				stroke ? Int(x * 256) : Int(floor(x * 256 + 0.5))
			}
			low = edge(a)
			high = edge(b)
		}

		var single: Bool { low >> 8 == (high - 1) >> 8 }

		func extent(at index: Int) -> Int {
			max(0, min((index + 1) * 256, high) - max(index * 256, low))
		}

		/// Leading edges include the first fractional level, trailing
		/// edges exclude it. At a corner take the union of both sides.
		func border(at index: Int) -> Int {
			let left = index * 256, right = left + 256
			if high <= left || low >= right { return 255 }
			if single { return min(255, 256 - high + low) }
			if low > left { return low - left }
			if high < right { return right - high - 1 }
			return 0
		}
	}

	let bounds: CGRect
	private let x, y: Axis
	private let hole: (x: Axis, y: Axis)?
	private let thinX, thinY: Bool

	init?(_ rect: CGRect, stroke: CGSize? = nil, hairline: Bool = false) {
		let thickness = stroke ?? .zero
		let rx = thickness.width / 2, ry = thickness.height / 2
		let device = rect.insetBy(dx: -rx, dy: -ry)
		guard rect.width > 0, rect.height > 0, !device.isEmpty,
			  max(abs(device.minX), abs(device.maxX), abs(device.minY), abs(device.maxY)) < 1_000_000,
			  stroke == nil || min(thickness.width, thickness.height) >= 1 else { return nil }
		bounds = device
		x = Axis(device.minX, device.maxX, stroke: stroke != nil)
		y = Axis(device.minY, device.maxY, stroke: stroke != nil)
		thinX = hairline && device.width == 1 && device.integral.width == 2
		thinY = hairline && device.height == 1 && device.integral.height == 2
		if stroke != nil, thickness.width < rect.width, thickness.height < rect.height {
			hole = (Axis(rect.minX + rx, rect.maxX - rx, stroke: true),
					Axis(rect.minY + ry, rect.maxY - ry, stroke: true))
		} else {
			hole = nil
		}
	}

	/// A hairline shares 255 levels between two neighboring pixels,
	/// starting from an origin on the 1/64-pixel grid.
	private func hair(_ index: Int, _ center: Double) -> Int {
		let fraction = Int((center - floor(center)) * 64)
		let amount = (fraction + 32) % 64 * 4
		return index < Int(floor(center + 0.5)) ? 255 - amount : amount
	}

	/// Coverage of the filled outer rectangle, including fractional texels.
	func fillCoverage(column: Int, row: Int) -> UInt16 {
		let h = thinY ? hair(row, bounds.midY) : max(0, y.extent(at: row) - (y.single ? 1 : 0))
		let w = thinX ? hair(column, bounds.midX) : x.extent(at: column)
		return UInt16(h == 256 && x.single ? max(0, w - 1) : min(255, (w * h) >> 8))
	}

	func paint(on surface: SVGRasterSurface, color: Color, opacity: Double, viewport: CGRect? = nil) {
		let frame = bounds.integral.intersection(surface.rect).intersection(viewport ?? surface.rect)
		let pixel = SVGRasterSurface.pixel(color, opacity: opacity)
		guard !frame.isEmpty, pixel.w > 0 else { return }
		let left = Int(frame.minX), right = Int(frame.maxX)
		let start = Int(frame.minX - surface.rect.minX)
		let rgb = SIMD4<UInt16>(truncatingIfNeeded: pixel)
		let solid = hole == nil && bounds == bounds.integral && pixel.w == 255
		surface.withPixels { pixels in
			for row in Int(frame.minY)..<Int(frame.maxY) {
				let address = (row - Int(surface.rect.minY)) * surface.raster.width + start
				if solid {
					pixels[address..<address + right - left].update(repeating: pixel)
					continue
				}
				for column in left..<right {
					var a = Int(fillCoverage(column: column, row: row))
					if let hole, a == 255 {
						let u = hole.x.border(at: column), v = hole.y.border(at: row)
						a = u + v - (u * v + 127) / 255
					}
					if a == 0 { continue }
					let index = address + column - left
					pixels[index] = SVGRasterSurface.blend(rgb, over: pixels[index], coverage: UInt8(a), paired: false)
				}
			}
		}
	}
}
