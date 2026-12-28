import CoreGraphics
import Foundation
import SwiftUI

/// Evaluate the local filter graph on one composited SourceGraphic.
/// Keep named results immutable. Unsupported or excessive graphs fall
/// back as a whole, before any pixels have been drawn to the Canvas.
struct SVGFilterGraph {
	typealias Buffer = SVGFilterImage
	typealias Pixel = Buffer.Pixel
	typealias Channels = Buffer.Channels

	let document: SVGDocument
	let surface: SVGRasterSurface
	let bounds: CGRect
	let region: CGRect
	let boxUnits: Bool
	let source: Buffer
	let visible: CGRect

	var width: Int { surface.raster.width }
	var height: Int { surface.raster.height }
	var scaleX: Double { surface.transform.a * (boxUnits ? bounds.width : 1) }
	var scaleY: Double { surface.transform.d * (boxUnits ? bounds.height : 1) }

	static func draw(_ filter: SVGFilterDef, document: SVGDocument, model: Path, oval: Bool, path: CGPath,
					 attributes: SVGPaintAttributes, bounds: CGRect, backdrop: SVGRectData?,
					 forceStroke: Bool, opacity: Double, viewport: CGRect, in context: GraphicsContext) -> Bool {
		guard filter.template == nil else { return false }
		guard !filter.primitives.isEmpty else { return true }
		guard filter.primitives.count <= 64,
			attributes.markerStart == .none, attributes.markerMid == .none, attributes.markerEnd == .none,
			let fill = SVGRasterSurface.color(forceStroke ? .none : attributes.fill, current: attributes.color),
			let stroke = SVGRasterSurface.color(attributes.stroke, current: attributes.color)
		else { return false }

		let region: CGRect
		switch filter.filterUnits {
		case .objectBoundingBox:
			guard let r = filter.objectBoundingBoxRegion else { return false }
			region = CGRect(x: bounds.minX + r.x * bounds.width, y: bounds.minY + r.y * bounds.height,
				width: r.width * bounds.width, height: r.height * bounds.height)
		case .userSpaceOnUse:
			guard let r = filter.userSpaceRegion else { return false }
			region = r.cgRect
		}
		guard region.size.width > 0, region.size.height > 0 else { return true }
		// Cap combined intermediate storage even if every step is named.
		let limit = min(2_097_152, 16_777_216 / (filter.primitives.count + 6))
		guard let surface = SVGRasterSurface(region: region, in: context, limit: limit) else { return false }
		// Construct SourceGraphic before converting colors. The layer has
		// its own coordinate system and a transparent one-pixel border.
		let rounded: SVGRoundedCoverage.Geometry?
		if oval {
			rounded = .init(bounds: bounds, rx: bounds.width / 2, ry: bounds.height / 2)
		} else if model.commands.count == 1, case .roundedRect(let box, let rx, let ry) = model.commands.first {
			rounded = .init(bounds: box.cgRect, rx: rx, ry: ry)
		} else { rounded = nil }
		let visible = surface.visibleBounds(in: context, viewport: viewport)
		guard !visible.isEmpty else { return true }
		let canRound = fill.alpha == 1 && attributes.fillOpacity == 1 && stroke.alpha == 0
			&& attributes.shapeRendering != .crispEdges
		let input = sourceWindow(filter, visible: visible, bounds: bounds, region: region, surface: surface)
		if !canRound || rounded?.paint(on: surface, color: fill, filterInput: input) != true {
			surface.paint(path: path, attributes: attributes.calibrated(for: path), fill: fill, stroke: stroke)
		}
		let source = surface.withPixels { Buffer(pixels: Array($0), linear: false, region: region) }
		let graph = SVGFilterGraph(document: document, surface: surface, bounds: bounds, region: region,
			boxUnits: filter.primitiveUnits == .objectBoundingBox, source: source, visible: visible)
		let background = opacity == 1 && attributes.transform == .identity
			? SVGRasterSurface.opaqueBackground(backdrop, covering: visible, transform: surface.transform) : nil
		guard let result = graph.evaluate(filter, over: background) else { return false }
		surface.withPixels { target in
			result.pixels.withUnsafeBufferPointer { _ = target.update(from: $0) }
			if result.linear {
				SVGFilterColor.encode(target, over: background)
			} else if let background {
				SVGFilterColor.composite(target, over: background, throughLinear: filter.steps.last?.linearRGB ?? filter.linearRGB)
			}
		}
		return surface.draw(in: context, opacity: opacity)
	}

	/// Work back from the requested output in device pixels. An offset,
	/// convolution or shadow can read pixels beyond the output tile. When
	/// different branches share a source, retain its entire filter region.
	private static func sourceWindow(_ filter: SVGFilterDef, visible: CGRect, bounds: CGRect, region: CGRect,
									 surface: SVGRasterSurface) -> SVGRoundedCoverage.FilterInput {
		let full = SVGRoundedCoverage.FilterInput(window: surface.rect, tileOrigin: nil)
		guard filter.primitives.count == 1, let operation = filter.primitives.first else { return full }
		let box = filter.primitiveUnits == .objectBoundingBox
		let sx = surface.transform.a * (box ? bounds.width : 1)
		let sy = surface.transform.d * (box ? bounds.height : 1)
		let area: CGRect
		let device = region.applying(surface.transform)
		let tileOrigin = CGPoint(x: ceil(device.minX), y: ceil(device.minY))
		var tile = false
		switch operation {
		case .offset(_, let x, let y):
			let dx = x * sx, dy = y * sy
			guard dx == dx.rounded(), dy == dy.rounded() else { return full }
			area = visible.offsetBy(dx: -dx, dy: -dy)
		case .morphology(_, _, let x, let y, _):
			area = visible.insetBy(dx: -abs(x * sx).rounded(), dy: -abs(y * sy).rounded())
		case .displacementMap(_, _, let scale, _, _):
			area = visible.insetBy(dx: -ceil(abs(scale * sx) / 2), dy: -ceil(abs(scale * sy) / 2))
		case .dropShadow(let dx, let dy, let x, let y, _):
			// Bilinear placement of the shadow reads one extra texel
			// on each side, beyond the blur kernel.
			let mask = visible.offsetBy(dx: -dx * sx, dy: -dy * sy)
				.insetBy(dx: -1 - ceil(3 * abs(x * sx)), dy: -1 - ceil(3 * abs(y * sy)))
			area = visible.union(mask.integral)
		case .diffuseLighting(_, _, _, let ux, let uy, _), .specularLighting(_, _, _, _, let ux, let uy, _):
			guard ux == nil, uy == nil else { return full }
			area = visible.insetBy(dx: -1, dy: -1)
		case .convolveMatrix(_, let columns, let rows, _, _, _, let x, let y, let edge, let ux, let uy, _, _):
			guard ux == nil, uy == nil, edge != .wrap, x >= 0, y >= 0, x < columns, y < rows else { return full }
			tile = edge == .duplicate
			area = CGRect(x: visible.minX - CGFloat(x), y: visible.minY - CGFloat(y),
				width: visible.width + CGFloat(columns - 1), height: visible.height + CGFloat(rows - 1))
		case .tile:
			tile = true
			area = surface.rect
		case .gaussianBlur: return full
		default: area = visible
		}
		return .init(window: area.intersection(surface.rect), tileOrigin: tile ? tileOrigin : nil)
	}

	func evaluate(_ filter: SVGFilterDef, over background: Color?) -> Buffer? {
		var results: [String: Buffer] = [:]
		var last = source
		var alpha: Buffer?
		func input(_ name: String?) -> Buffer {
			switch name?.trimmingCharacters(in: .whitespacesAndNewlines) {
			case "SourceGraphic": return source
			case "SourceAlpha":
				if let alpha { return alpha }
				let channel = source.mapped { Pixel(0, 0, 0, $0.w) }
				alpha = channel
				return channel
			case nil, "": return last
			case let key?: return results[key] ?? last
			}
		}
		for (index, operation) in filter.primitives.enumerated() {
			let step = filter.steps.count == filter.primitives.count
				? filter.steps[index] : SVGFilterStep(linearRGB: filter.linearRGB)
			func color(_ name: String?) -> Buffer { input(name).converted(to: step.linearRGB) }
			var output: Buffer
			switch operation {
			case .flood(let paint):
				let pixel = Buffer.premultiply(Channels(paint.red, paint.green, paint.blue, (paint.alpha * 255).rounded() / 255))
				output = constant(pixel)
			case .offset(let key, let dx, let dy):
				output = offset(input(key), dx: dx, dy: dy)
			case .image(let href, let aspect, _):
				guard let result = image(href, aspect: aspect, subregion: step.region, activeFilter: filter.id,
					clip: filter.primitives.count == 1 ? visible : surface.rect) else { return nil }
				output = result
			case .merge(let keys):
				guard keys.count <= 64, keys.count * width * height <= 16_777_216 else { return nil }
				if keys.count == 1 {
					// No blending. Preserve the input including its color
					// space, then apply the primitive subregion below.
					output = input(keys[0])
				} else {
					output = constant(.zero, linear: step.linearRGB)
					for key in keys { output = color(key).combining(output, Buffer.over) }
				}
			case .colorMatrix(let key, let type, let values, let passthrough):
				let original = input(key)
				// A terminal color matrix can combine the transfer curves
				// and matrix before the only byte quantization.
				if passthrough { output = original }
				else if step.linearRGB, !original.linear, index == filter.primitives.count - 1 {
					output = original.matrix(type, values: values, fuseLinear: true, over: background)
				} else {
					output = color(key).matrix(type, values: values)
				}
			case .componentTransfer(let key, let functions):
				let original = input(key)
				if step.linearRGB, !original.linear, index == filter.primitives.count - 1 {
					output = original.transfer(functions, fuseLinear: true, over: background)
				} else {
					output = color(key).transfer(functions)
				}
			case .composite(let lhs, let rhs, let op, let k1, let k2, let k3, let k4):
				let fuse = step.linearRGB && !input(lhs).linear && !input(rhs).linear
				let first = fuse ? input(lhs) : color(lhs)
				let second = fuse ? input(rhs) : color(rhs)
				output = first.composite(with: second, using: op, coefficients: Channels(k1, k2, k3, k4), fuseLinear: fuse)
			case .blend(let lhs, let rhs, let mode, _):
				let fuse = step.linearRGB && !input(lhs).linear && !input(rhs).linear
				let first = fuse ? input(lhs) : color(lhs)
				let second = fuse ? input(rhs) : color(rhs)
				output = first.blend(with: second, mode: mode, fuseLinear: fuse)
			case .convolveMatrix(let key, let cols, let rows, let kernel, let divisor, let bias,
								 let x, let y, let edge, let ux, let uy, let preserve, let invalid):
				if invalid {
					output = constant(.zero)
				} else {
					guard let result = convolve(color(key), columns: cols, rows: rows, kernel: kernel,
						divisor: divisor, bias: bias, targetX: x, targetY: y, edge: edge,
						stepX: ux.map { $0 * scaleX } ?? 1, stepY: uy.map { $0 * scaleY } ?? 1, preserveAlpha: preserve)
					else { return nil }
					output = result
				}
			case .morphology(let key, let op, let x, let y, let passthrough):
				output = passthrough ? input(key) : morphology(color(key), operation: op, x: x, y: y)
			case .diffuseLighting(let key, let depth, let amount, let ux, let uy, let light):
				output = lighting(input(key), source: light, color: step.lightingColor, depth: depth,
					stepX: ux.map { abs($0 * scaleX) } ?? 1, stepY: uy.map { abs($0 * scaleY) } ?? 1,
					coefficient: amount, shininess: nil, linear: step.linearRGB)
			case .specularLighting(let key, let depth, let amount, let exponent, let ux, let uy, let light):
				output = lighting(input(key), source: light, color: step.lightingColor, depth: depth,
					stepX: ux.map { abs($0 * scaleX) } ?? 1, stepY: uy.map { abs($0 * scaleY) } ?? 1,
					coefficient: amount, shininess: exponent, linear: step.linearRGB)
			case .displacementMap(let key, let map, let scale, let x, let y):
				guard let result = displace(color(key), map: color(map), scale: scale, x: x, y: y) else { return nil }
				output = result
			case .tile(let key):
				output = tile(input(key))
			case .dropShadow(let dx, let dy, let x, let y, let paint):
				let original = input(step.input)
				let fuse = step.linearRGB && !original.linear
				guard let result = dropShadow(fuse ? original : color(step.input), dx: dx, dy: dy, x: x, y: y,
					paint: paint, fuseLinear: fuse)
				else { return nil }
				output = result
			case .turbulence(let fx, let fy, let octaves, let seed, let stitch, let type):
				guard let result = turbulence(frequencyX: fx, frequencyY: fy, octaves: octaves, seed: seed,
					stitch: stitch == .stitch, fractal: type == .fractalNoise, linear: step.linearRGB)
				else { return nil }
				output = result
			case .gaussianBlur(0, 0, _):
				output = input(step.input)
			default: return nil
			}
			crop(&output, to: step.region)
			if let name = step.result, !name.isEmpty { results[name] = output }
			last = output
		}
		return last
	}

	func constant(_ pixel: Pixel, linear: Bool = false) -> Buffer {
		Buffer(pixels: [Pixel](repeating: pixel, count: width * height), linear: linear, region: region)
	}

	func offset(_ input: Buffer, dx: Double, dy: Double) -> Buffer {
		let x = dx * scaleX, y = dy * scaleY
		guard abs(x) < Double(width), abs(y) < Double(height) else { return constant(.zero, linear: input.linear) }
		if x != x.rounded() || y != y.rounded() { return fractionalOffset(input, x: x, y: y) }
		let tx = Int(x), ty = Int(y)
		if tx == 0, ty == 0 { return input }
		var result = constant(.zero, linear: input.linear)
		let count = width - abs(tx)
		guard count > 0 else { return result }
		result.pixels.withUnsafeMutableBufferPointer { target in
			input.pixels.withUnsafeBufferPointer { from in
				for row in max(0, ty)..<min(height, height + ty) {
					let first = row * width + max(0, tx)
					let read = first - ty * width - tx
					target.baseAddress!.advanced(by: first).update(from: from.baseAddress!.advanced(by: read), count: count)
				}
			}
		}
		return result
	}

	func deviceBounds(_ rect: CGRect) -> CGRect {
		let shifted = rect.applying(surface.transform).integral.offsetBy(dx: -surface.rect.minX, dy: -surface.rect.minY)
		return shifted.intersection(CGRect(origin: .zero, size: surface.rect.size))
	}

	private func crop(_ image: inout Buffer, to spec: SVGFilterRegion) {
		guard spec != SVGFilterRegion() else { return }
		let rect = spec.resolved(box: boxUnits ? bounds : nil, defaults: image.region)
		guard rect.size.width > 0, rect.size.height > 0, !rect.isInfinite,
			rect.minX.isFinite, rect.minY.isFinite, rect.maxX.isFinite, rect.maxY.isFinite else {
			image = constant(.zero)
			return
		}
		image.region = rect.intersection(region)
		let area = deviceBounds(rect)
		guard !area.isEmpty else {
			image = constant(.zero)
			return
		}
		let left = Int(area.minX), right = Int(area.maxX)
		let top = Int(area.minY), bottom = Int(area.maxY)
		for y in 0..<height {
			let row = y * width
			if y < top || y >= bottom {
				for x in 0..<width { image.pixels[row + x] = .zero }
			} else {
				for x in 0..<left { image.pixels[row + x] = .zero }
				for x in right..<width { image.pixels[row + x] = .zero }
			}
		}
	}
}
