import CoreGraphics
import Foundation

extension SVGFilterGraph {
	/// Separable min/max using block prefixes and suffixes. Every output
	/// window spans at most two blocks, regardless of the requested radius.
	func morphology(_ input: Buffer, operation: SVGMorphologyOperator, x: Double, y: Double) -> Buffer {
		let rx = Int(min(Double(width), max(0, (x * abs(scaleX)).rounded())))
		let ry = Int(min(Double(height), max(0, (y * abs(scaleY)).rounded())))
		func combine(_ a: Pixel, _ b: Pixel) -> Pixel {
			switch operation {
			case .dilate: pointwiseMax(a, b)
			case .erode: pointwiseMin(a, b)
			}
		}
		func pass(_ data: [Pixel], length: Int, lines: Int, step: Int, stride: Int, radius: Int) -> [Pixel] {
			guard radius > 0 else { return data }
			let block = 2 * radius + 1
			var result = [Pixel](repeating: .zero, count: data.count)
			var start = [Pixel](repeating: .zero, count: length)
			var end = start
			for i in 0..<lines {
				let origin = i * stride
				for j in 0..<length {
					let p = data[origin + j * step]
					start[j] = j.isMultiple(of: block) ? p : combine(start[j - 1], p)
					let k = length - j - 1
					let q = data[origin + k * step]
					end[k] = j == 0 || (k + 1).isMultiple(of: block) ? q : combine(end[k + 1], q)
				}
				for j in 0..<length {
					let left = max(0, j - radius), right = min(length - 1, j + radius)
					let value: Pixel
					if left / block != right / block {
						value = combine(end[left], start[right])
					} else {
						value = left.isMultiple(of: block) ? start[right] : end[left]
					}
					result[origin + j * step] = value
				}
			}
			return result
		}
		var result = input
		let horizontal = pass(input.pixels, length: width, lines: height, step: 1, stride: width, radius: rx)
		result.pixels = pass(horizontal, length: height, lines: width, step: width, stride: 1, radius: ry)
		return result
	}

	func convolve(_ input: Buffer, columns: Int, rows: Int, kernel: [Double],
				  divisor: Double, bias: Double, targetX: Int, targetY: Int,
				  edge: SVGFilterEdgeMode, stepX: Double, stepY: Double, preserveAlpha: Bool) -> Buffer? {
		guard columns > 0, rows > 0, rows <= 4096, columns <= 4096 / rows,
			kernel.count == rows * columns, width * height <= 33_554_432 / kernel.count,
			(0..<columns).contains(targetX), (0..<rows).contains(targetY),
			divisor.isFinite, divisor != 0, bias.isFinite, kernel.allSatisfy(\.isFinite)
		else { return nil }

		struct Tap {
			let x, y: Int
			let weight: Double
		}
		// Split fractional offsets once per kernel, not once per pixel.
		// Reducing huge displacements before converting to Int also keeps
		// wrap periodic and both clamped modes safely outside the raster.
		func axis(_ offset: Double, count: Int) -> [(Int, Double)] {
			let bound = Double(count)
			let d = edge == .wrap ? offset.truncatingRemainder(dividingBy: bound) : max(-bound, min(bound, offset))
			let index = Int(floor(d)), fraction = d - floor(d)
			return fraction == 0 ? [(index, 1)] : [(index, 1 - fraction), (index + 1, fraction)]
		}
		var taps: [Tap] = []
		for i in kernel.indices {
			let coefficient = kernel[kernel.count - 1 - i]
			guard coefficient != 0 else { continue }
			let dx = Double(i % columns - targetX) * stepX
			let dy = Double(i / columns - targetY) * stepY
			guard dx.isFinite, dy.isFinite else { return nil }
			for (x, wx) in axis(dx, count: width) {
				for (y, wy) in axis(dy, count: height) {
					taps.append(Tap(x: x, y: y, weight: coefficient * wx * wy))
				}
			}
		}
		guard width * height <= 33_554_432 / max(1, taps.count) else { return nil }
		func sample(_ x: Int, _ y: Int) -> Pixel {
			if x >= 0, y >= 0, x < width, y < height { return input.pixels[y * width + x] }
			switch edge {
			case .none: return .zero
			case .duplicate:
				return input.pixels[min(height - 1, max(0, y)) * width + min(width - 1, max(0, x))]
			case .wrap:
				return input.pixels[((y % height + height) % height) * width + (x % width + width) % width]
			}
		}
		var result = input
		for row in 0..<height {
			for col in 0..<width {
				let index = row * width + col
				if preserveAlpha && input.pixels[index].w == 0 { continue }
				var sum = Channels.zero
				for tap in taps {
					let p = sample(col + tap.x, row + tap.y)
					let components = preserveAlpha ? Buffer.color(p) : Channels(p)
					sum += components * tap.weight
				}
				if preserveAlpha {
					var color = sum / divisor + bias
					color.w = Double(input.pixels[index].w) / 255
					result.pixels[index] = Buffer.premultiply(color)
				} else {
					result.pixels[index] = Buffer.clipped(sum / divisor + bias * 255)
				}
			}
		}
		return result
	}
}
