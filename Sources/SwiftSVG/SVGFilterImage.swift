import CoreGraphics
import Foundation

/// Filter buffers are premultiplied RGBA8. An operation that works on
/// straight color (matrix or transfer) unpremultiplies at its boundary.
struct SVGFilterImage {
	typealias Pixel = SIMD4<UInt8>
	typealias Channels = SIMD4<Double>

	var pixels: [Pixel]
	var linear: Bool
	var region: CGRect

	func converted(to target: Bool) -> Self {
		guard target != linear else { return self }
		var result = self
		result.linear = target
		result.pixels.withUnsafeMutableBufferPointer {
			if target { SVGFilterColor.linearize($0) }
			else { SVGFilterColor.encode($0, over: nil) }
		}
		return result
	}

	func mapped(_ transform: (Pixel) -> Pixel) -> Self {
		var result = self
		result.pixels = pixels.map(transform)
		return result
	}

	func combining(_ other: Self, _ transform: (Pixel, Pixel) -> Pixel) -> Self {
		var result = self
		result.region = region.union(other.region)
		result.pixels = pixels.indices.map { transform(pixels[$0], other.pixels[$0]) }
		return result
	}

	static func color(_ p: Pixel) -> Channels {
		guard p.w > 0 else { return .zero }
		let alpha = Double(p.w)
		return Channels(Double(p.x) / alpha, Double(p.y) / alpha, Double(p.z) / alpha, alpha / 255)
	}

	static func linearChannels(_ p: Pixel) -> Channels {
		let t = SVGFilterColor.unroundedLinear, i = Int(p.w) * 256
		return Channels(t[i + Int(p.x)], t[i + Int(p.y)], t[i + Int(p.z)], Double(p.w))
	}

	static func byte(_ value: Double) -> UInt8 {
		UInt8(min(255, max(0, value.rounded(.toNearestOrEven))))
	}

	static func premultiply(_ v: Channels) -> Pixel {
		let alpha = min(1, max(0, v.w)) * 255
		return Pixel(byte(min(1, v.x) * alpha), byte(min(1, v.y) * alpha), byte(min(1, v.z) * alpha), byte(alpha))
	}

	static func clipped(_ v: Channels) -> Pixel {
		let a = byte(v.w)
		return Pixel(min(a, byte(v.x)), min(a, byte(v.y)), min(a, byte(v.z)), a)
	}

	static func over(_ front: Pixel, _ back: Pixel) -> Pixel {
		if front.w == 255 || back.w == 0 { return front }
		if front.w == 0 { return back }
		return clipped(Channels(front) + Channels(back) * (1 - Double(front.w) / 255))
	}

	private static func straightLinear(_ p: Pixel) -> Channels {
		guard p.w > 0 else { return .zero }
		let alpha = Double(p.w)
		let v = linearChannels(p) / alpha
		return Channels(v.x, v.y, v.z, alpha / 255)
	}

	/// Combine a terminal color operation and its transfer curve, so a
	/// faint color does not disappear in a premultiplied linear byte.
	private static func finish(_ v: Channels, over background: Color?) -> Pixel {
		let alpha = min(1, max(0, v.w))
		func channel(_ c: Double, _ back: Double) -> UInt8 {
			let encoded = Double(SVGFilterColor.encode(Float(min(1, max(0, c)))))
			return byte((encoded * alpha + back * (1 - alpha)) * 255)
		}
		let back = background ?? .clear
		return Pixel(channel(v.x, back.red), channel(v.y, back.green), channel(v.z, back.blue),
			background == nil ? byte(alpha * 255) : 255)
	}

	func transfer(_ functions: [SVGComponentTransferChannel: SVGComponentTransferFunction],
				  fuseLinear: Bool = false, over background: Color? = nil) -> Self {
		// Transfer functions are quantized lookup tables. Chromium truncates
		// table entries to bytes, independently of final raster rounding.
		let table = [SVGComponentTransferChannel.red, .green, .blue, .alpha].map { channel in
			(0...255).map { index -> Double in
				let x = Double(index) / 255
				guard let op = functions[channel] else { return x }
				let values = op.tableValues
				let y: Double
				switch op.type {
				case .identity: return x
				case .linear: y = op.slope * x + op.intercept
				case .gamma: y = Double(Float(op.amplitude)) * pow(x, Double(Float(op.exponent))) + Double(Float(op.offset))
				case .table:
					guard !values.isEmpty else { return x }
					let position = x * Double(values.count - 1), i = Int(position)
					y = values[i] + (position - Double(i)) * (values[min(values.count - 1, i + 1)] - values[i])
				case .discrete:
					guard !values.isEmpty else { return x }
					y = values[min(values.count - 1, Int(x * Double(values.count)))]
				}
				return floor(min(1, max(0, y)) * 255) / 255
			}
		}
		return mapped { p in
			let v = fuseLinear ? Self.straightLinear(p) : Self.color(p)
			func value(_ i: Int) -> Double { table[i][Int(Self.byte(v[i] * 255))] }
			let result = Channels(value(0), value(1), value(2), value(3))
			return fuseLinear ? Self.finish(result, over: background) : Self.premultiply(result)
		}
	}

	func matrix(_ type: SVGColorMatrixType, values: [Double], fuseLinear: Bool = false,
				over background: Color? = nil) -> Self {
		let coefficients: [Double]
		switch type {
		case .matrix:
			guard values.count == 20 else { return self }
			coefficients = values
		case .saturate:
			let amount = values.first ?? 1, t = 1 - amount
			coefficients = [
				0.213 * t + amount, 0.715 * t, 0.072 * t, 0, 0,
				0.213 * t, 0.715 * t + amount, 0.072 * t, 0, 0,
				0.213 * t, 0.715 * t, 0.072 * t + amount, 0, 0,
				0, 0, 0, 1, 0
			]
		case .hueRotate:
			let angle = (values.first ?? 0) * Double.pi / 180, c = cos(angle), s = sin(angle)
			coefficients = [
				0.213 + c * 0.787 - s * 0.213, 0.715 - c * 0.715 - s * 0.715, 0.072 - c * 0.072 + s * 0.928, 0, 0,
				0.213 - c * 0.213 + s * 0.143, 0.715 + c * 0.285 + s * 0.140, 0.072 - c * 0.072 - s * 0.283, 0, 0,
				0.213 - c * 0.213 - s * 0.787, 0.715 - c * 0.715 + s * 0.715, 0.072 + c * 0.928 + s * 0.072, 0, 0,
				0, 0, 0, 1, 0
			]
		case .luminanceToAlpha:
			coefficients = [Double](repeating: 0, count: 15) + [0.2125, 0.7154, 0.0721, 0, 0]
		}
		func column(_ i: Int) -> Channels {
			Channels(coefficients[i], coefficients[i + 5], coefficients[i + 10], coefficients[i + 15])
		}
		let r = column(0), g = column(1), b = column(2), a = column(3), bias = column(4)
		return mapped { p in
			let v = fuseLinear ? Self.straightLinear(p) : Self.color(p)
			let transformed = r * v.x + g * v.y + b * v.z + a * v.w + bias
			return fuseLinear ? Self.finish(transformed, over: background) : Self.premultiply(transformed)
		}
	}
}
