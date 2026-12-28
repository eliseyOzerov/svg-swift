import CoreGraphics
import Foundation
import SwiftUI

/// A pattern is an isolated, clipped picture, repeated in its own coordinate
/// system. For ordinary filled geometry, rasterize one tile at display scale.
/// Complex children use the vector renderer with the same transforms.
struct SVGPatternPaint {
	let tile: Rect
	let placement: CGAffineTransform
	let content: CGAffineTransform
	let children: [SVGElement]
	let opacity: Double

	init?(_ pattern: SVGPatternDef, bounds: Rect, tile: Rect, timeline: SVGAnimationTimeline?) {
		guard tile.width > 0, tile.height > 0,
			  [tile.width, tile.height, tile.x, tile.y].allSatisfy(\.isFinite) else { return nil }
		let placement = pattern.patternTransform.cgAffineTransform
		let determinant = placement.a * placement.d - placement.b * placement.c
		guard determinant.isFinite, determinant != 0 else { return nil }
		self.tile = tile
		self.placement = placement
		opacity = pattern.attributes.opacity
		children = pattern.children.map { timeline?.applying(to: $0) ?? $0 }
		if let box = pattern.viewBox {
			guard let view = pattern.preserveAspectRatio.viewBoxTransform(
				from: box, to: Rect(x: 0, y: 0, width: tile.width, height: tile.height)) else { return nil }
			content = view.cgAffineTransform
		} else if pattern.patternContentUnits == .objectBoundingBox {
			content = CGAffineTransform(scaleX: bounds.width, y: bounds.height)
		} else {
			content = .identity
		}
	}

	func draw(_ path: SwiftUI.Path, style: FillStyle, alpha: Double, in context: GraphicsContext) -> Bool {
		guard let output = SVGRasterSurface(region: path.boundingRect, in: context, allowRotation: true) else { return false }
		let space = placement.concatenating(output.transform)
		let w = ceil(Double(Float(hypot(space.a, space.b) * tile.width)))
		let h = ceil(Double(Float(hypot(space.c, space.d) * tile.height)))
		guard w > 0, h > 0, w * h <= 2_097_152,
			let source = picture(width: w, height: h) else { return false }
		let toDevice = CGAffineTransform(scaleX: tile.width / w, y: tile.height / h)
			.concatenating(.init(translationX: tile.x, y: tile.y))
			.concatenating(space)
		let determinant = toDevice.a * toDevice.d - toDevice.b * toDevice.c
		guard determinant.isFinite, determinant != 0 else { return true }
		let fromDevice = SVGRasterProjection(inverting: toDevice)
		let width = output.raster.width, height = output.raster.height
		let iw = source.raster.width, ih = source.raster.height
		source.withPixels { image in
			output.withPixels { pixels in
				for y in 0..<height {
					for x in 0..<width {
						let point = fromDevice(CGPoint(x: output.rect.minX + CGFloat(x) + 0.5,
													 y: output.rect.minY + CGFloat(y) + 0.5))
						guard point.x.isFinite, point.y.isFinite else { continue }
						let u = Sample(Double(point.x), length: iw), v = Sample(Double(point.y), length: ih)
						if u.frac == 0 && v.frac == 0 {
							pixels[y * width + x] = image[v.i * iw + u.i]
							continue
						}
						func row(_ offset: Int) -> SIMD4<Double> {
							let a = SIMD4<Double>(image[offset * iw + u.i])
							let b = SIMD4<Double>(image[offset * iw + u.j])
							return a + (b - a) * u.frac
						}
						let a = row(v.i), b = row(v.j)
						pixels[y * width + x] = SIMD4<UInt8>((a + (b - a) * v.frac).rounded(.toNearestOrEven))
					}
				}
			}
		}
		var layer = context
		layer.clip(to: path, style: style)
		return output.draw(in: layer, opacity: alpha * opacity)
	}

	private struct Sample {
		let i, j: Int
		let frac: Double
		init(_ value: Double, length: Int) {
			let v = (value - 0.5).truncatingRemainder(dividingBy: Double(length))
			let index = Int(floor(v))
			i = index < 0 ? index + length : index
			j = i + 1 == length ? 0 : i + 1
			frac = v - Double(index)
		}
	}

	private func picture(width: Double, height: Double) -> SVGRasterSurface? {
		let viewport = CGRect(x: 0, y: 0, width: width, height: height)
		guard let surface = SVGRasterSurface(region: viewport, scale: 1, transform: .identity) else { return nil }
		let matrix = content.concatenating(.init(scaleX: width / tile.width, y: height / tile.height))
		var coverage: SVGRasterSurface?
		var budget = 8_388_608
		for element in children {
			guard let a = element.attributes else { return nil }
			if !a.canRender { continue }
			guard let path = element.geometryPath?.cgPath, let color = SVGRasterSurface.color(a.fill, current: a.color),
				a.stroke == .none, a.clipPath == .none, a.maskID == nil, a.filterID == nil,
				a.markerStart == .none, a.markerMid == .none, a.markerEnd == .none,
				a.shapeRendering != .crispEdges else { return nil }
			if case .line = element { continue }
			let transform = a.transform.cgAffineTransform.concatenating(matrix)
			if let rounded = SVGRoundedCoverage.Geometry(element) {
				// Tile pictures use normalized coverage. Blend foreground
				// and background before rounding each component. Tiny
				// shapes need not contain any fully covered samples.
				budget -= surface.raster.width * surface.raster.height
				guard budget >= 0 else { return nil }
				if let coverage { coverage.raster.clear(viewport) }
				else { coverage = SVGRasterSurface(region: viewport, scale: 1, transform: .identity) }
				if let coverage, rounded.paint(on: coverage, color: .black, local: transform, clip: viewport) {
					let tint = SVGRasterSurface.pixel(color, opacity: a.opacity * a.fillOpacity)
					Self.composite(coverage, color: tint, on: surface)
					continue
				}
			}
			surface.raster.saveGState()
			surface.raster.concatenate(transform)
			surface.raster.setAlpha(a.opacity)
			surface.paint(path: path, attributes: a, fill: color, stroke: .clear)
			surface.raster.restoreGState()
		}
		return surface
	}

	private static func composite(_ mask: SVGRasterSurface, color: SVGRasterSurface.Pixel, on tile: SVGRasterSurface) {
		let foreground = SIMD4<UInt32>(truncatingIfNeeded: color)
		mask.withPixels { samples in
			tile.withPixels { pixels in
				for i in samples.indices where samples[i].w > 0 {
					let amount = UInt32(samples[i].w)
					let back = SIMD4<UInt32>(truncatingIfNeeded: pixels[i])
					let source = foreground &* (amount * 255)
					let remaining = back &* (65_025 - foreground.w * amount)
					pixels[i] = .init(truncatingIfNeeded: (source &+ remaining &+ 32_512) / 65_025)
				}
			}
		}
	}
}
