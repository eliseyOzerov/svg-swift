import CoreGraphics
import Foundation
import simd

extension SVGFilterGraph {
	/// The alpha surface is a height field. Compute its normal with a
	/// Sobel stencil in primitive units. Omitted sampling distances
	/// default to a single device pixel on each axis.
	func lighting(_ input: Buffer, source: SVGFilterLightSource?, color: Color, depth: Double, stepX: Double, stepY: Double,
				  coefficient: Double, shininess: Double?, linear: Bool) -> Buffer {
		typealias Vector = SIMD3<Float>
		guard let source, coefficient >= 0, stepX > 0, stepY > 0,
			  stepX.isFinite, stepY.isFinite else { return constant(.zero) }
		let zScale = (abs(scaleX) + abs(scaleY)) / 2
		let heightScale = Float(depth * zScale)
		let transform = surface.transform
		func position(_ x: Double, _ y: Double, _ z: Double) -> Vector {
			let origin = boxUnits ? bounds.origin : .zero
			let xy = origin.applying(transform)
			return Vector(Float(xy.x - surface.rect.minX + x * scaleX),
				Float(xy.y - surface.rect.minY + y * scaleY), Float(z * zScale))
		}
		func normalized(_ v: Vector) -> Vector {
			let length = simd_length_squared(v)
			return length > 0 ? v * (1 / sqrt(length)) : .zero
		}
		// The lamp's uniform direction is computed once with full
		// precision. Per-pixel vectors use the raster pipeline's fused
		// dot product and direct division, avoiding a rounded reciprocal.
		func dot(_ a: Vector, _ b: Vector) -> Float {
			(a.z * b.z).addingProduct(a.y, b.y).addingProduct(a.x, b.x)
		}
		func unit(_ v: Vector) -> Vector {
			let length = dot(v, v)
			guard length > 0 else { return .zero }
			return v / sqrt(length)
		}
		var lamp: Vector?
		var direction = Vector.zero
		var cone: Float?
		var focus: Float = 1
		switch source {
		case .distantLight(let azimuth, let elevation):
			let az = azimuth * Double.pi / 180, el = elevation * Double.pi / 180
			direction = normalized(Vector(Float(cos(az) * cos(el) * transform.a),
				Float(sin(az) * cos(el) * transform.d), Float(sin(el) * (abs(transform.a) + abs(transform.d)) / 2)))
		case .pointLight(let x, let y, let z):
			lamp = position(x, y, z)
		case .spotLight(let x, let y, let z, let px, let py, let pz, let exponent, let angle):
			let start = position(x, y, z)
			lamp = start
			direction = normalized(position(px, py, pz) - start)
			let degrees = angle.flatMap { abs($0) <= 90 && $0 != 0 ? abs($0) : nil } ?? 90
			cone = Float(cos(degrees * Double.pi / 180))
			focus = Float(max(1, min(128, exponent)))
		}

		let light = Buffer.premultiply(Channels(color.red, color.green, color.blue, 1))
		let rgb = linear ? Buffer.linearChannels(light) : Channels(light)
		let intensity = Vector(Float(rgb.x), Float(rgb.y), Float(rgb.z)) * Float(coefficient)
		let exponent = Float(max(1, min(128, shininess ?? 1)))
		let w = width, h = height
		let pixels = input.pixels
		var result = constant(.zero, linear: linear)
		struct Axis {
			let first, second: Int
			let weight: Float
			init(_ value: Double, count: Int, stride: Int = 1) {
				let bounded = min(Double(count - 1), max(0, value))
				first = Int(floor(bounded)) * stride
				second = Int(ceil(bounded)) * stride
				weight = Float(bounded - floor(bounded))
			}
		}
		let dx = max(1.0 / 4096, stepX), dy = max(1.0 / 4096, stepY)
		let columns = (0..<w).map { x in
			(Axis(Double(x) - dx, count: w), Axis(Double(x), count: w), Axis(Double(x) + dx, count: w))
		}
		func at(_ x: Axis, _ y: Axis) -> Float {
			func row(_ j: Int) -> Float {
				let value = Float(pixels[j + x.first].w)
				guard x.weight > 0 else { return value }
				return value + (Float(pixels[j + x.second].w) - value) * x.weight
			}
			let base = row(y.first)
			if y.weight == 0 { return base / 255 }
			return (base + (row(y.second) - base) * y.weight) / 255
		}
		for y in 0..<h {
			let up = Axis(Double(y) - dy, count: h, stride: w)
			let here = Axis(Double(y), count: h, stride: w)
			let down = Axis(Double(y) + dy, count: h, stride: w)
			for x in 0..<w {
				let (left, center, right) = columns[x]
				let tl = at(left, up), tr = at(right, up), bl = at(left, down), br = at(right, down)
				let slopeX = (tl - tr) + (bl - br) + 2 * (at(left, here) - at(right, here))
				let slopeY = (tl - bl) + (tr - br) + 2 * (at(center, up) - at(center, down))
				let normal = unit(Vector(slopeX * heightScale / (4 * Float(dx)), slopeY * heightScale / (4 * Float(dy)), 1))
				var ray = direction
				if let lamp {
					let point = Vector(Float(x) + 0.5, Float(y) + 0.5, at(center, here) * heightScale)
					ray = unit(lamp - point)
				}
				var gain: Float = 1
				if let cone {
					let alignment = -dot(ray, direction)
					// Soften the boundary over 0.016 cosine units, as in
					// the software SVG lighting shader.
					let fade = max(0, min(1, (alignment - cone) / 0.016))
					gain = fade * SVGFilterColor.rasterPower(max(0, alignment), focus)
				}
				if shininess != nil {
					let halfway = unit(ray + Vector(0, 0, 1))
					gain *= SVGFilterColor.rasterPower(max(0, dot(normal, halfway)), exponent)
				} else {
					gain *= max(0, dot(normal, ray))
				}
				let lit = intensity * gain
				result.pixels[here.first + x] = Pixel(Buffer.byte(Double(lit.x)), Buffer.byte(Double(lit.y)),
					Buffer.byte(Double(lit.z)), shininess == nil ? 255 : Buffer.byte(Double(lit.max())))
			}
		}
		return result
	}
}
