import CoreGraphics
import Foundation
import simd

/// Four independent gradient fields from the SVG feTurbulence lattice.
/// The generator belongs to one primitive. No shared random state or clock.
struct SVGTurbulence {
	typealias V = SIMD4<Float>

	private struct Gradient {
		var x = V.zero
		var y = V.zero
	}

	private let indices: [Int]
	private let gradients: [Gradient]

	init(seed: Double) {
		let modulus = 2_147_483_647
		var s = Int(max(-2_147_483_648, min(2_147_483_646, Double(Float(seed)))))
		if s <= 0 { s = 1 - s % (modulus - 1) }
		func random() -> Int {
			s = (s * 16_807) % modulus
			return s
		}
		// Browser raster backends store the normalized vectors in two
		// unsigned 16-bit components before sampling the lattice.
		func quantize(_ v: Float) -> Float {
			let code = ((v + 1) * 32767.5).rounded()
			return Float(-1).addingProduct(code, 2 / 65535)
		}
		var vectors = [Gradient](repeating: Gradient(), count: 256)
		for channel in 0..<4 {
			for i in vectors.indices {
				let x = Double(random() % 512 - 256)
				let y = Double(random() % 512 - 256)
				let length = sqrt(x * x + y * y)
				let factor = length > 0 ? 1 / length : 0
				vectors[i].x[channel] = quantize(Float(x * factor))
				vectors[i].y[channel] = quantize(Float(y * factor))
			}
		}
		var permutation = Array(0..<256)
		for i in stride(from: 255, through: 1, by: -1) { permutation.swapAt(i, random() % 256) }
		self.indices = permutation
		self.gradients = permutation.map { vectors[$0] }
	}

	func sample(x: Float, y: Float, wrapX: Int, wrapY: Int) -> V {
		let ix = Int(floor(x)), iy = Int(floor(y))
		let u = x - floor(x), v = y - floor(y)
		func wrap(_ i: Int, _ period: Int) -> Int { period > 0 && i >= period ? i - period : i }
		let left = indices[wrap(ix, wrapX) & 255]
		let right = indices[wrap(ix + 1, wrapX) & 255]
		let top = wrap(iy, wrapY), bottom = wrap(iy + 1, wrapY)
		func dot(_ index: Int, _ dx: Float, _ dy: Float) -> V {
			let gradient = gradients[index & 255]
			return (gradient.y * dy).addingProduct(gradient.x, V(repeating: dx))
		}
		func mix(_ a: V, _ b: V, _ t: Float) -> V {
			a.addingProduct(b - a, V(repeating: t * t * (3 - 2 * t)))
		}
		let a = mix(dot(left + top, u, v), dot(right + top, u - 1, v), u)
		let b = mix(dot(left + bottom, u, v - 1), dot(right + bottom, u - 1, v - 1), u)
		return mix(a, b, v)
	}
}

extension SVGFilterGraph {
	func turbulence(frequencyX: Double, frequencyY: Double, octaves: Int, seed: Double,
					stitch: Bool, fractal: Bool, linear: Bool) -> Buffer? {
		// Additional octaves have no representable weight at this depth.
		let octaves = min(9, octaves)
		guard octaves >= 0, octaves * width * height <= 8_388_608,
			frequencyX >= 0, frequencyY >= 0, frequencyX < 1_000_000, frequencyY < 1_000_000,
			seed.isFinite, abs(surface.transform.a) > 1e-8, abs(surface.transform.d) > 1e-8 else { return nil }
		let noise = SVGTurbulence(seed: seed)
		let inverse = surface.transform.inverted()
		let base = surface.rect.origin.applying(inverse)
		let size = SIMD2<Float>(Float(floor(region.width)), Float(floor(region.height)))
		// SVG's decimal input reaches the rasterizer as single precision.
		// Accumulate the fractional places in that precision. A one-ULP
		// frequency change is magnified by both position and octave.
		func rasterFrequency(_ value: Double) -> Float {
			let parts = String(value).split(separator: ".")
			guard parts.count == 2, let whole = Float(parts[0]) else { return Float(value) }
			var fraction: Float = 0, weight: Float = 1
			for c in parts[1] {
				guard let digit = c.wholeNumberValue else { return Float(value) }
				weight *= 0.1
				fraction += Float(digit) * weight
			}
			return whole + fraction
		}
		func frequency(_ f: Float, _ extent: Float) -> (Float, Int) {
			guard stitch, f > 0, extent >= 1, f * extent < 1_000_000_000 else { return (f, 0) }
			let lo = floor(f * extent), hi = ceil(f * extent)
			let period = lo > 0 && f / (lo / extent) < (hi / extent) / f ? lo : hi
			return (period / extent, Int(period))
		}
		let (fx, wx) = frequency(rasterFrequency(frequencyX), size.x)
		let (fy, wy) = frequency(rasterFrequency(frequencyY), size.y)
		let originX = Float(base.x), originY = Float(base.y)
		let sx = Float(1 / surface.transform.a), sy = Float(1 / surface.transform.d)
		let maxX = (abs(originX) + abs(sx) * Float(width) + 1) * fx
		let maxY = (abs(originY) + abs(sy) * Float(height) + 1) * fy
		guard maxX < 1_000_000_000, maxY < 1_000_000_000 else { return nil }
		var result = constant(.zero, linear: linear)
		for y in 0..<height {
			let py = (originY + (Float(y) + 0.5) * sy + 0.5) * fy
			for x in 0..<width {
				let px = (originX + (Float(x) + 0.5) * sx + 0.5) * fx
				var sum = SVGTurbulence.V.zero
				var amplitude: Float = 1
				for i in 0..<octaves {
					let sample = noise.sample(x: px / amplitude, y: py / amplitude, wrapX: wx << i, wrapY: wy << i)
					sum = sum.addingProduct(fractal ? sample : simd_abs(sample), .init(repeating: amplitude))
					amplitude *= 0.5
				}
				if fractal { sum = (sum + 1) * 0.5 }
				let rgb = simd_clamp(sum, .zero, .one) * sum.w
				result.pixels[y * width + x] = Buffer.clipped(Channels(SVGTurbulence.V(rgb.x, rgb.y, rgb.z, sum.w) * 255))
			}
		}
		return result
	}
}
