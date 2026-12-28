import CoreGraphics
import Foundation

extension SVGFilterGraph {
	/// The translated source is sampled between pixel centers. At the
	/// advancing edge the surface ends at the snapped paint bound. Clamp
	/// those samples to the final texel, leaving clear space behind.
	func fractionalOffset(_ input: Buffer, x: Double, y: Double) -> Buffer {
		var left = width, top = height, right = 0, bottom = 0
		for i in input.pixels.indices where input.pixels[i].w > 0 {
			let col = i % width, row = i / width
			left = min(left, col)
			right = max(right, col + 1)
			top = min(top, row)
			bottom = max(bottom, row + 1)
		}
		guard left < right, top < bottom else { return input }
		let l = max(0, left + Int(floor(x + (x < 0 ? 0.5 : 0))))
		let r = min(width, right + Int(x < 0 ? ceil(x) : floor(x + 0.5)))
		let t = max(0, top + Int(floor(y + (y < 0 ? 0.5 : 0))))
		let b = min(height, bottom + Int(y < 0 ? ceil(y) : floor(y + 0.5)))
		var result = constant(.zero, linear: input.linear)
		guard l < r, t < b else { return result }
		func sample(_ i: Int, _ j: Int) -> Channels {
			let sx = x < 0 ? max(left, i) : min(right - 1, i)
			let sy = y < 0 ? max(top, j) : min(bottom - 1, j)
			if sx < left || sx >= right || sy < top || sy >= bottom { return .zero }
			return Channels(input.pixels[sy * width + sx])
		}
		for row in t..<b {
			let sy = Double(row) - y, j = Int(floor(sy)), fy = sy - floor(sy)
			for col in l..<r {
				let sx = Double(col) - x, i = Int(floor(sx)), fx = sx - floor(sx)
				let a = sample(i, j) * (1 - fx) + sample(i + 1, j) * fx
				let b = sample(i, j + 1) * (1 - fx) + sample(i + 1, j + 1) * fx
				var mixed = a * (1 - fy) + b * fy
				if mixed.w > 0, mixed.w < 255 {
					mixed *= (mixed.w * 256 / 255).rounded() / mixed.w
				}
				result.pixels[row * width + col] = Buffer.clipped(mixed)
			}
		}
		return result
	}

	func displace(_ input: Buffer, map: Buffer, scale: Double, x: SVGFilterChannelSelector,
				  y: SVGFilterChannelSelector) -> Buffer? {
		let sx = scale * scaleX, sy = scale * scaleY
		guard abs(sx) < 1_000_000, abs(sy) < 1_000_000 else { return nil }
		if sx == 0, sy == 0 { return input }
		func channel(_ p: Pixel, _ selection: SVGFilterChannelSelector) -> Double {
			guard p.w > 0 else { return 0 }
			switch selection {
			case .alpha: return Double(p.w) / 255
			case .red: return Double(p.x) / Double(p.w)
			case .green: return Double(p.y) / Double(p.w)
			case .blue: return Double(p.z) / Double(p.w)
			}
		}
		var result = constant(.zero, linear: input.linear)
		for index in input.pixels.indices {
			let sample = map.pixels[index]
			let col = index % width + Int(ceil(sx * (channel(sample, x) - 0.5) - 0.5))
			let row = index / width + Int(ceil(sy * (channel(sample, y) - 0.5) - 0.5))
			if col >= 0, row >= 0, col < width, row < height {
				result.pixels[index] = input.pixels[row * width + col]
			}
		}
		return result
	}

	func tile(_ input: Buffer) -> Buffer {
		let area = deviceBounds(input.region)
		guard !area.isEmpty else { return constant(.zero) }
		let left = Int(area.minX), top = Int(area.minY), w = Int(area.width), h = Int(area.height)
		guard w > 0, h > 0 else { return constant(.zero) }
		if w == width, h == height { return input }
		var result = constant(.zero, linear: input.linear)
		for y in 0..<height {
			let sourceY = top + ((y - top) % h + h) % h
			for x in 0..<width {
				let sourceX = left + ((x - left) % w + w) % w
				result.pixels[y * width + x] = input.pixels[sourceY * width + sourceX]
			}
		}
		return result
	}

	func dropShadow(_ input: Buffer, dx: Double, dy: Double, x: Double, y: Double,
					paint: Color, fuseLinear: Bool) -> Buffer? {
		guard let wx = SVGGaussianBlur.window(x * abs(scaleX)),
			let wy = SVGGaussianBlur.window(y * abs(scaleY)) else { return nil }
		var shadow = input.mapped { Pixel(0, 0, 0, $0.w) }
		shadow.pixels.withUnsafeMutableBufferPointer {
			SVGGaussianBlur.apply($0, width: width, height: height, x: wx, y: wy)
		}
		shadow = offset(shadow, dx: dx, dy: dy)
		// Form the flood at the destination precision, then mask it
		// with the blurred alpha before painting the original on top.
		let color = Buffer.premultiply(Channels(paint.red, paint.green, paint.blue, 1))
		let values = input.linear || fuseLinear ? Buffer.linearChannels(color) : Channels(color)
		let alpha = (min(1, max(0, paint.alpha)) * 255).rounded()
		let tint = Channels(Buffer.clipped(values * (alpha / 255)))
		var result = input.combining(shadow) { source, mask in
			let front = fuseLinear ? Buffer.linearChannels(source) : Channels(source)
			let back = Buffer.clipped(tint * (Double(mask.w) / 255))
			return Buffer.clipped(front + Channels(back) * (1 - front.w / 255))
		}
		if fuseLinear { result.linear = true }
		return result
	}
}
