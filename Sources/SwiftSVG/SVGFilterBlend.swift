import Foundation

extension SVGFilterImage {
	func composite(with other: Self, using op: SVGCompositeOperator, coefficients k: Channels, fuseLinear: Bool = false) -> Self {
		var result = combining(other) { p, q in
			let a = fuseLinear ? Self.linearChannels(p) : Channels(p)
			let b = fuseLinear ? Self.linearChannels(q) : Channels(q)
			let out: Channels
			switch op {
			case .over: out = a + b * (1 - a.w / 255)
			case .in: out = a * (b.w / 255)
			case .out: out = a * (1 - b.w / 255)
			case .atop: out = a * (b.w / 255) + b * (1 - a.w / 255)
			case .xor: out = a * (1 - b.w / 255) + b * (1 - a.w / 255)
			case .lighter: out = a + b
			case .arithmetic: out = (a * b) * (k.x / 255) + a * k.y + b * k.z + k.w * 255
			}
			return Self.clipped(out)
		}
		if fuseLinear { result.linear = true }
		return result
	}

	/// Both colors enter the same blend stage. Quantize the blended
	/// result, not the two linear-light inputs independently.
	func blend(with other: Self, mode: SVGBlendMode, fuseLinear: Bool = false) -> Self {
		if mode == .normal {
			return composite(with: other, using: .over, coefficients: .zero, fuseLinear: fuseLinear)
		}
		var result = combining(other) { p, q in
			let src = fuseLinear ? Self.linearChannels(p) : Channels(p)
			let dst = fuseLinear ? Self.linearChannels(q) : Channels(q)
			guard src.w > 0 else { return Self.clipped(dst) }
			guard dst.w > 0 else { return Self.clipped(src) }
			let s = SIMD3(src.x, src.y, src.z) / src.w
			let d = SIMD3(dst.x, dst.y, dst.z) / dst.w
			let mixed = Self.blendColor(s, d, mode)
			let contribution = Channels(mixed, 1) * (src.w * dst.w / 255)
			return Self.clipped(src * (1 - dst.w / 255) + dst * (1 - src.w / 255) + contribution)
		}
		if fuseLinear { result.linear = true }
		return result
	}

	private static func blendColor(_ s: SIMD3<Double>, _ b: SIMD3<Double>, _ mode: SVGBlendMode) -> SIMD3<Double> {
		// Non-separable modes use the SVG Compositing and Blending luminosity
		// and saturation operations, independently of filter color space.
		func lum(_ c: SIMD3<Double>) -> Double { 0.3 * c.x + 0.59 * c.y + 0.11 * c.z }
		func sat(_ c: SIMD3<Double>) -> Double { c.max() - c.min() }
		func setSat(_ c: SIMD3<Double>, _ v: Double) -> SIMD3<Double> {
			let range = sat(c)
			return range > 0 ? (c - c.min()) * (v / range) : .zero
		}
		func setLum(_ c: SIMD3<Double>, _ l: Double) -> SIMD3<Double> {
			var output = c + (l - lum(c))
			let minValue = output.min(), maxValue = output.max()
			if minValue < 0 { output = l + (output - l) * (l / (l - minValue)) }
			if maxValue > 1 { output = l + (output - l) * ((1 - l) / (maxValue - l)) }
			return output
		}
		func hardLight(_ x: Double, _ y: Double) -> Double {
			x <= 0.5 ? 2 * x * y : 1 - 2 * (1 - x) * (1 - y)
		}
		func channel(_ x: Double, _ y: Double) -> Double {
			switch mode {
			case .multiply: x * y
			case .screen: x + y - x * y
			case .darken: min(x, y)
			case .lighten: max(x, y)
			case .difference: abs(y - x)
			case .exclusion: x + y - 2 * x * y
			case .overlay: hardLight(y, x)
			case .hardLight: hardLight(x, y)
			case .colorDodge: y == 0 ? 0 : (x >= 1 ? 1 : min(1, y / (1 - x)))
			case .colorBurn: y == 1 ? 1 : (x <= 0 ? 0 : 1 - min(1, (1 - y) / x))
			case .softLight:
				if x <= 0.5 { y - (1 - 2 * x) * y * (1 - y) }
				else { y + (2 * x - 1) * ((y <= 0.25 ? ((16 * y - 12) * y + 4) * y : sqrt(y)) - y) }
			default: x
			}
		}
		switch mode {
		case .hue: return setLum(setSat(s, sat(b)), lum(b))
		case .saturation: return setLum(setSat(b, sat(s)), lum(b))
		case .color: return setLum(s, lum(b))
		case .luminosity: return setLum(b, lum(s))
		default: return SIMD3(channel(s.x, b.x), channel(s.y, b.y), channel(s.z, b.z))
		}
	}
}
