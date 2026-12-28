import Foundation

enum SVGFilterColor {
	typealias Pixel = SIMD4<UInt8>

	// SVG filters default to linearRGB. The tables unpremultiply, convert,
	// then premultiply at the same alpha, including partially covered edges.
	static let unroundedLinear = table {
		let value = Float($0)
		let high = Float(0.055 / 1.055).addingProduct(value, 1 / 1.055)
		return Double(value <= 0.04045 ? value * (1 / 12.92) : rasterPower(high, 2.4))
	}
	private static let toLinear = unroundedLinear.map { UInt8($0.rounded()) }
	// Compute the inverse transfer once. The software raster pipeline
	// normalizes white after approximating the power, before compositing.
	private static let gain = rasterPower(1 / 1.055, -2.4)
	private static let correction = 1 - rasterPower(gain, 1 / 2.4)

	static func encode(_ linear: Float) -> Float {
		if linear <= 0.0031308 { return 12.92 * linear }
		return min(1, max(0, rasterPower(linear * gain, 1 / 2.4) + correction))
	}

	private static let toSRGB = table { Double(encode(Float($0))) }

	// Paul Mineiro's rational log2 and exp2 approximations, as used in
	// SkRasterPipeline for transfer curves and lighting falloff.
	static func rasterPower(_ base: Float, _ exponent: Float) -> Float {
		if base == 0 || base == 1 { return base }
		guard base.isFinite, base > 0, exponent.isFinite else { return 0 }
		let unit: Float = 8_388_608
		let mantissa = base.significand / 2
		let log = (Float(base.bitPattern) / unit - 124.225514990)
			.addingProduct(-1.498030302, mantissa) - 1.725879990 / (0.3520887068 + mantissa)
		let power = log * exponent
		let fraction = power - floor(power)
		let bits = (power + 121.274057500).addingProduct(-1.490129070, fraction)
			+ 27.728023300 / (4.84252568 - fraction)
		return Float(bitPattern: UInt32(min(Float(0x7f800000), max(0, (bits * unit).rounded(.toNearestOrEven)))))
	}

	private static func table(_ transfer: (Double) -> Double) -> [Double] {
		var values = [Double](repeating: 0, count: 256 * 256)
		for alpha in 1...255 {
			for channel in 0...alpha {
				values[alpha * 256 + channel] = transfer(Double(channel) / Double(alpha)) * Double(alpha)
			}
		}
		return values
	}

	static func linearize(_ pixels: UnsafeMutableBufferPointer<Pixel>) {
		let values = toLinear
		for i in pixels.indices {
			let p = pixels[i]
			let offset = Int(p.w) * 256
			pixels[i] = Pixel(values[offset + Int(p.x)], values[offset + Int(p.y)], values[offset + Int(p.z)], p.w)
		}
	}

	/// Composite the terminal sRGB filter result at full precision.
	/// Avoid an extra round trip through a premultiplied display bitmap.
	static func composite(_ pixels: UnsafeMutableBufferPointer<Pixel>, over bg: Color, throughLinear: Bool) {
		let base = SIMD4<Double>(min(1, max(0, bg.red)), min(1, max(0, bg.green)), min(1, max(0, bg.blue)), 1)
		for i in pixels.indices where pixels[i].w < 255 {
			let p = pixels[i]
			// A spatial operation can defer its color conversion until
			// compositing. Do not quantize the intermediate linear color.
			var source = SIMD4<Double>(p)
			if throughLinear, p.w != 0 {
				let linear = SVGFilterImage.linearChannels(p)
				for k in 0..<3 {
					source[k] = Double(encode(Float(linear[k] / linear.w))) * linear.w
				}
			}
			pixels[i] = SVGFilterImage.clipped(source + base * Double(255 - p.w))
		}
	}

	static func encode(_ pixels: UnsafeMutableBufferPointer<Pixel>, over background: Color?) {
		let values = toSRGB
		let bg = background ?? .clear
		let red = min(1, max(0, bg.red)), green = min(1, max(0, bg.green)), blue = min(1, max(0, bg.blue))
		for i in pixels.indices {
			let p = pixels[i]
			let offset = Int(p.w) * 256
			let remaining = Double(255 - p.w)
			func channel(_ value: UInt8, _ base: Double) -> UInt8 {
				UInt8((values[offset + Int(value)] + remaining * base).rounded())
			}
			pixels[i] = Pixel(channel(p.x, red), channel(p.y, green), channel(p.z, blue),
				background == nil ? p.w : 255)
		}
	}
}
