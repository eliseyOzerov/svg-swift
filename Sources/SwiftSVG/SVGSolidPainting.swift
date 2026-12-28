import CoreGraphics
import Foundation
import SwiftUI

/// A run of flat paints shares one device surface. The source-over
/// rounding at an edge depends on the pixels beneath it, so separately
/// rounded transparent layers do not produce the same result.
struct SVGSolidPainting {
	private enum Geometry {
		case rectangle(SVGRectangleCoverage)
		case rounded(SVGRoundedCoverage.Geometry, CGAffineTransform)
		case path(CGPath, FillRule, convex: Bool, hull: CGRect? = nil)
		case glyphs(SVGGlyphRaster, groupOpacity: Double)
		case stencil(Stencil)

		var bounds: CGRect {
			switch self {
			case .rectangle(let rect): rect.bounds
			case .rounded(let shape, let transform): shape.bounds.applying(transform)
			case .path(let path, _, _, let hull): hull ?? path.boundingBoxOfPath
			case .glyphs(let glyphs, _): glyphs.bounds
			case .stencil(let stencil): stencil.bounds
			}
		}

		static func stroke(_ element: SVGElement, attributes a: SVGPaintAttributes,
						   matrix: CGAffineTransform, scale: Double) -> Self? {
			if let shape = SVGRoundedCoverage.Geometry(element) {
				guard let path = SVGStrokeContour.rounded(shape, attributes: a, matrix: matrix) else { return nil }
				return .path(path, .winding, convex: false)
			}
			if case .rect(let r) = element, matrix.b == 0, matrix.c == 0, a.strokeDashArray.isEmpty,
			   a.strokeLineJoin == .miter, a.strokeMiterLimit >= sqrt(2), !a.nonScalingStroke {
				let frame = CGRect(x: r.x, y: r.y, width: r.width, height: r.height).applying(matrix)
				let width = CGSize(width: a.strokeWidth * abs(matrix.a), height: a.strokeWidth * abs(matrix.d))
				return SVGRectangleCoverage(frame, stroke: width).map(Self.rectangle)
			}
			guard let original = element.geometryPath, original.commands.count <= 1024 else { return nil }
			var model = original
			var mapping = matrix
			if a.nonScalingStroke {
				// Move the centerline into viewport points first, so that
				// nonuniform scaling leaves the width and caps unchanged.
				var toView = matrix.concatenating(.init(scaleX: 1 / scale, y: 1 / scale))
				guard let projected = original.cgPath.copy(using: &toView),
					  let center = SVGPaintAttributes.centerline(projected) else { return nil }
				model = center
				mapping = .init(scaleX: scale, y: scale)
			}
			let width = a.strokeWidth
			// A one-pixel centerline uses the hairline renderer.
			guard min(hypot(mapping.a, mapping.b), hypot(mapping.c, mapping.d)) * width > 1 else { return nil }
			var style = a
			if !style.strokeDashArray.isEmpty {
				let path = model.cgPath
				let calibrated = style.calibrated(for: path, original: a.nonScalingStroke ? original.cgPath : nil)
				let resolution = max(hypot(mapping.a, mapping.b), hypot(mapping.c, mapping.d))
				guard let dashed = calibrated.dashedCenterline(path, scale: resolution) else { return nil }
				model = dashed
				style.strokeDashArray = []
			}
			let arcPath: SVGDevicePath?
			if case .path(let data) = element, a.strokeDashArray.isEmpty, !a.nonScalingStroke {
				arcPath = data.devicePath
			} else { arcPath = nil }
			if let device = SVGStrokeContour.outline(model, arcPath: arcPath, attributes: style, width: width, matrix: mapping,
												allowLinear: a.nonScalingStroke || (!a.strokeDashArray.isEmpty && a.strokeLineCap == .square)) {
				// Classify a short stroke using its control hull. A round
				// join can extend beyond the curve extrema by one device pixel.
				let hull = device.path.boundingBox
				return .path(device.path, .winding, convex: device.convex, hull: hull)
			}
			guard !a.nonScalingStroke, a.strokeLineCap != .round, a.strokeLineJoin != .round,
				  let outline = a.outline(of: original.cgPath, width: width, transform: .identity),
				  let device = outline.copy(using: &mapping) else { return nil }
			var box = CGRect.zero
			if device.isRect(&box) { return SVGRectangleCoverage(box).map(Self.rectangle) }
			return .path(device, .winding, convex: false)
		}

		static func fill(_ element: SVGElement, rule: FillRule, matrix: CGAffineTransform) -> Self? {
			if let shape = SVGRoundedCoverage.Geometry(element) {
				let geometry: SVGRoundedCoverage.Geometry
				if case .rect = element {
					geometry = shape
				} else {
					guard let oval = SVGRoundedCoverage.Geometry(oval: shape.bounds) else { return nil }
					geometry = oval
				}
				if matrix.b == 0, matrix.c == 0 { return .rounded(geometry, matrix) }
				let projected = geometry.projected(matrix)
				// Use the original rational controls for the clip decision.
				// Quadratic subdivision shrinks the hull around an ellipse.
				return .path(projected.path, .winding, convex: projected.convex, hull: geometry.bounds.applying(matrix))
			}
			if case .rect(let r) = element, matrix.b == 0, matrix.c == 0 {
				guard r.width > 0, r.height > 0 else { return nil }
				let box = CGRect(x: r.x, y: r.y, width: r.width, height: r.height).applying(matrix)
				return SVGRectangleCoverage(box).map(Self.rectangle)
			}
			if case .path(let data) = element, let arcs = data.devicePath,
			   let path = arcs.projected(matrix) {
				return .path(path, rule, convex: false)
			}
			var transform = matrix
			guard let model = element.geometryPath, model.commands.count <= 8192,
				let device = model.cgPath.copy(using: &transform) else { return nil }
			if model.commands.contains(where: { if case .cubic = $0 { return true }; return false }) {
				return .path(device, rule, convex: SVGCubicCurve.isConvex(device), hull: device.boundingBox)
			}
			// A single quadratic and its closing chord bound a convex
			// region. Walking both sides together preserves the apex.
			if (2...3).contains(model.commands.count), case .quad = model.commands[1],
			   model.commands.count == 2 || model.commands.last == .close {
				return .path(device, rule, convex: true)
			}
			return .path(device, rule, convex: false)
		}
	}

	private let geometry: Geometry
	private let color: Color
	private let opacity: Double
	private var markerClip: CGPath?

	/// A marker viewport clips the output of the paint. Keep the backdrop
	/// during blending and write back only the pixel centers inside it.
	private func paintMarker(on surface: SVGRasterSurface, viewport: CGRect, clip: CGPath) -> Bool {
		let area = geometry.bounds.integral.intersection(viewport).intersection(surface.rect)
		let frame = clip.boundingBoxOfPath
		var rectangle = CGRect.zero
		if clip.isRect(&rectangle), rectangle.contains(area) {
			return paintGeometry(on: surface, viewport: viewport)
		}
		guard frame.intersects(area) else { return true }
		guard let spans = SVGDeviceCoverage.integerSpans(clip, window: viewport, rule: .winding) else { return false }
		let clipped = spans.reduce(CGRect.null) { $0.union($1) }
		let bounds = area.intersection(clipped)
		guard !bounds.isEmpty else { return true }
		guard let buffer = SVGRasterSurface(region: bounds, scale: surface.scale, transform: .identity) else { return false }
		let stride = surface.raster.width, width = buffer.raster.width
		let start = Int(bounds.minY - surface.rect.minY) * stride + Int(bounds.minX - surface.rect.minX)
		surface.withPixels { pixels in
			buffer.withPixels { target in
				for y in 0..<buffer.raster.height {
					let offset = start + y * stride
					_ = target[y * width..<(y + 1) * width].update(from: pixels[offset..<offset + width])
				}
			}
		}
		guard paintGeometry(on: buffer, viewport: clipped) else { return false }
		buffer.withPixels { source in
			surface.withPixels { pixels in
				for span in spans {
					let line = span.intersection(bounds)
					guard !line.isEmpty else { continue }
					let x = Int(line.minX - bounds.minX), y = Int(line.minY - bounds.minY)
					let first = y * width + x, target = start + y * stride + x
					let count = Int(line.width)
					_ = pixels[target..<target + count].update(from: source[first..<first + count])
				}
			}
		}
		return true
	}

	private func paint(on surface: SVGRasterSurface, viewport: CGRect) -> Bool {
		if let clip = markerClip { return paintMarker(on: surface, viewport: viewport, clip: clip) }
		return paintGeometry(on: surface, viewport: viewport)
	}

	private func paintGeometry(on surface: SVGRasterSurface, viewport: CGRect, antialiasedClip: Bool = false) -> Bool {
		switch geometry {
		case .rectangle(let box):
			box.paint(on: surface, color: color, opacity: opacity, viewport: viewport)
			return true
		case .stencil(let stencil):
			return stencil.paint(on: surface, color: color, opacity: opacity)
		case .rounded(let shape, let matrix):
			return shape.paint(on: surface, color: color, local: matrix, opacity: opacity,
				over: true, clip: surface.rect.intersection(viewport))
		case .path(let path, let rule, let convex, let hull):
			return SVGPathCoverage.paint(path, on: surface, rule: rule, color: color,
				opacity: opacity, convexCurve: convex, viewport: viewport, hull: hull, antialiasedClip: antialiasedClip)
		case .glyphs(let glyphs, let groupOpacity):
			guard groupOpacity < 1 else {
				return glyphs.paint(on: surface, color: color, opacity: opacity, viewport: viewport)
			}
			let area = glyphs.bounds.intersection(surface.rect).intersection(viewport)
			guard let layer = SVGRasterSurface(region: area, scale: surface.scale, transform: .identity),
				  glyphs.paint(on: layer, color: color, opacity: opacity) else { return false }
			surface.composite(layer, opacity: groupOpacity)
			return true
		}
	}

	/// Flatten only truly transparent containers. Isolation, masks,
	/// clipping and inherited group opacity stay with the canvas.
	private struct Instance {
		let element: SVGElement
		let parent: CGAffineTransform
		let renderer: SVGCanvasRenderer
		let window: CGRect
		var viewportPath: CGPath?
	}

	private static func instances(_ elements: [SVGElement], renderer: SVGCanvasRenderer,
								  timeline: SVGAnimationTimeline?, device: CGAffineTransform, window: CGRect) -> [Instance]? {
		guard elements.count <= 128 else { return nil }
		var stack = elements.reversed().map { Instance(element: $0, parent: device, renderer: renderer, window: window) }
		var targets: [Instance] = []
		var remaining = 128 - elements.count
		while let item = stack.popLast() {
			let element = (timeline?.applying(to: item.element) ?? item.element).viewportRepresentation
			guard let a = element.attributes, a.canRender, a.filterID == nil else { return nil }
			var parent = a.transform.cgAffineTransform.concatenating(item.parent)
			var branch = item.renderer
			var clip = item.window
			var viewportPath = item.viewportPath
			func intersect(_ frame: CGRect) -> Bool {
				if parent.b == 0, parent.c == 0 {
					let box = frame.applying(parent)
					guard (viewportPath == nil && clip == clip.integral) || box == box.integral else { return false }
					clip = clip.intersection(box)
				} else {
					guard viewportPath == nil, clip == clip.integral else { return false }
					viewportPath = CGPath(rect: frame, transform: &parent)
					clip = clip.intersection(frame.applying(parent).integral)
				}
				return true
			}
			if a.clipPath != .none || a.maskID != nil {
				switch element {
				case .rect: break
				case .group, .link, .switch:
					guard a.maskID == nil, case .url(let id) = a.clipPath,
						  let definition = renderer.document.defs.clipPathDefinitions[id.trimmingCharacters(in: CharacterSet(charactersIn: "#"))],
						  definition.units == .userSpaceOnUse, definition.children.count == 1,
						  let child = definition.children.first,
						  case .rect(let rect) = timeline?.applying(to: child) ?? child,
						  rect.width > 0, rect.height > 0, rect.usedCornerRadii == (0, 0),
						  rect.attributes.canContributeToClip, rect.attributes.visibility == .visible,
						  rect.attributes.clipPath == .none, rect.attributes.shapeRendering != .crispEdges else { return nil }
					let mapping = rect.attributes.transform.cgAffineTransform.concatenating(parent)
					guard viewportPath == nil, mapping.b == 0, mapping.c == 0, clip == clip.integral else { return nil }
					let box = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
					clip = clip.intersection(box.applying(mapping))
					guard !clip.isEmpty else { continue }
				default: return nil
				}
			}
			let children: [SVGElement]
			switch element {
			case .group, .link, .switch:
				children = element.children
			case .svg(let viewport):
				guard viewport.width > 0, viewport.height > 0 else { continue }
				if let visible = viewport.visibleViewport {
					guard !visible.isEmpty else { continue }
					guard intersect(visible) else { return nil }
					guard !clip.isEmpty else { continue }
				}
				parent = viewport.contentPlacement.cgAffineTransform.concatenating(parent)
				children = viewport.children
			case .use(let use):
				let key = use.href.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
				guard let nested = branch.followingUse(key) else { return nil }
				branch = nested
				parent = CGAffineTransform(translationX: use.x, y: use.y).concatenating(parent)
				if let shapes = renderer.document.defs.reusableElements[key] {
					children = shapes
				} else if let symbol = renderer.document.defs.symbols[key], symbol.attributes.opacity == 1 {
					let frame = symbol.viewport(for: use)
					guard frame.width > 0, frame.height > 0, symbol.attributes.canRenderChildren else { continue }
					if !symbol.attributes.overflowVisible {
						guard intersect(frame.cgRect) else { return nil }
						guard !clip.isEmpty else { continue }
					}
					children = symbol.children
					parent = symbol.placement(for: use).cgAffineTransform.concatenating(parent)
				} else { return nil }
			case .rect, .circle, .ellipse, .line, .path, .polygon, .polyline, .text:
				targets.append(Instance(element: element, parent: item.parent, renderer: branch, window: clip, viewportPath: viewportPath))
				continue
			default: return nil
			}
			guard a.opacity == 1, children.count <= remaining else { return nil }
			remaining -= children.count
			for child in children.reversed() {
				stack.append(Instance(element: child, parent: parent, renderer: branch, window: clip, viewportPath: viewportPath))
			}
		}
		return targets
	}

	/// A failed conversion is discarded before any draw to the canvas.
	/// Keep the total work bounded even for many overlapping elements.
	static func draw(_ renderer: SVGCanvasRenderer, timeline: SVGAnimationTimeline?, in context: GraphicsContext) -> Bool {
		let elements = renderer.document.elements
		guard !elements.isEmpty, elements.count <= 128 else { return false }
		let scale = context.environment.displayScale
		let device = context.transform.concatenating(.init(scaleX: scale, y: scale))
		let window = renderer.canvasViewport.applying(.init(scaleX: scale, y: scale))
			.intersection(context.clipBoundingRect.applying(device)).integral
		guard !window.isEmpty else { return true }
		var layers: [(paint: Self, window: CGRect)] = []
		var area = CGRect.null
		var hasStroke = false
		var budget: CGFloat = 8_388_608
		guard let shapes = instances(elements, renderer: renderer, timeline: timeline, device: device,
									 window: window) else { return false }
		for item in shapes {
			let element = item.element
			let window = item.window.integral
			let partial = item.window != window || item.viewportPath != nil
			guard let a = element.attributes, a.shapeRendering != .crispEdges,
				let fill = SVGRasterSurface.color(a.fill, current: a.color),
				let stroke = SVGRasterSurface.color(a.stroke, current: a.color) else { return false }
			let marked = a.markerStart != .none || a.markerMid != .none || a.markerEnd != .none
			let matrix = a.transform.cgAffineTransform.concatenating(item.parent)
			if case .text(let data) = element {
				guard !partial, !marked else { return false }
				let layout = SVGTextLayout(data, document: renderer.document)
				guard a.opacity == 1 || layout.runs.count == 1 else { return false }
				for run in layout.runs {
					let style = run.attributes
					guard let paint = SVGRasterSurface.color(style.fill, current: style.color),
						  let raster = SVGGlyphRaster(run, device: matrix, includeStroke: true) else { return false }
					let bounds = raster.bounds.intersection(window)
					guard !bounds.isEmpty else { continue }
					budget -= max(raster.work, bounds.width * bounds.height)
					guard budget >= 0 else { return false }
					let geometry = Geometry.glyphs(raster, groupOpacity: a.opacity * run.opacity)
					layers.append((Self(geometry: geometry, color: paint, opacity: style.fillOpacity), window))
					area = area.union(bounds)
				}
				continue
			}
			let hasInterior: Bool
			switch element {
			case .line: hasInterior = false
			case .path(let path) where path.path.commands.count == 2:
				if case .line = path.path.commands.last { hasInterior = false } else { hasInterior = true }
			default: hasInterior = true
			}
			let fills = hasInterior && fill.alpha > 0 && a.fillOpacity > 0
			let strokes = stroke.alpha > 0 && a.strokeOpacity > 0 && a.strokeWidth > 0
			if a.clipPath != .none || a.maskID != nil {
				guard !partial, !marked, fills, !strokes, a.opacity == 1, case .rect(let rect) = element,
					  let stencil = Stencil(rect, renderer: item.renderer, timeline: timeline,
											 matrix: matrix, viewport: window) else { return false }
				if stencil.bounds.isEmpty { continue }
				budget -= stencil.bounds.width * stencil.bounds.height * CGFloat(stencil.shapes.count + 1)
				guard budget >= 0 else { return false }
				layers.append((Self(geometry: .stencil(stencil), color: fill, opacity: a.fillOpacity), window))
				area = area.union(stencil.bounds)
				continue
			}
			// Opacity on a fill/stroke pair belongs to the group.
			guard fills || strokes || marked, !fills || !strokes || a.opacity == 1 else { return false }
			for operation in a.paintOrder.resolvedOperations {
				let layer: Self
				switch operation {
				case .fill where fills:
					guard let geometry = Geometry.fill(element, rule: a.fillRule, matrix: matrix) else { return false }
					layer = Self(geometry: geometry, color: fill, opacity: a.opacity * a.fillOpacity)
				case .stroke where strokes:
					guard let geometry = Geometry.stroke(element, attributes: a,
						matrix: matrix, scale: scale) else { return false }
					layer = Self(geometry: geometry, color: stroke, opacity: a.opacity * a.strokeOpacity)
					hasStroke = true
				case .markers where marked:
					let arcPath: Path?
					if case .path(let data) = element { arcPath = data.arcMarkerPath } else { arcPath = nil }
					guard a.opacity == 1, !partial, let path = arcPath ?? element.geometryPath,
						  let markers = item.renderer.flatMarkers(for: path, attributes: a, timeline: timeline),
						  markers.count + layers.count <= 256 else { return false }
					for marker in markers {
						let transform = marker.transform.concatenating(matrix)
						guard let geometry = Geometry.fill(marker.element, rule: marker.rule, matrix: transform)
						else { return false }
						var map = matrix
						let clip = marker.clip?.copy(using: &map)
						let bounds = geometry.bounds.integral.intersection(window)
						guard !bounds.isEmpty else { continue }
						budget -= bounds.width * bounds.height * (clip == nil ? 1 : 2)
						guard budget >= 0 else { return false }
						area = area.union(bounds)
						layers.append((Self(geometry: geometry, color: marker.color, opacity: 1, markerClip: clip), window))
					}
					continue
				default:
					continue
				}
				let bounds = layer.geometry.bounds.integral.intersection(window)
				guard !bounds.isEmpty else { continue }
				budget -= bounds.width * bounds.height * (partial ? 3 : 1)
				guard budget >= 0 else { return false }
				area = area.union(bounds)
				if partial {
					let viewport = item.viewportPath ?? CGPath(rect: item.window, transform: nil)
					let clip = Stencil(layer, bounds: bounds, clip: viewport)
					layers.append((Self(geometry: .stencil(clip), color: layer.color, opacity: layer.opacity), window))
				} else {
					layers.append((layer, window))
				}
			}
		}
		if !hasStroke, layers.count == 1, let first = layers.first?.paint {
			switch first.geometry {
			case .rectangle where first.color.alpha * first.opacity < 1, .glyphs, .stencil,
				 .path(_, _, convex: true, _): break
			default: return false
			}
		}
		guard !layers.isEmpty else { return true }
		guard let surface = SVGRasterSurface(region: area, scale: scale, transform: .identity) else { return false }
		for (layer, clip) in layers where !layer.paint(on: surface, viewport: clip) { return false }
		return surface.draw(in: context, opacity: 1)
	}
}

/// A solid rectangle supplies the source everywhere inside its integral
/// bounds. The clip covers its paint directly, while a mask first creates
/// a separate premultiplied layer. Keep these operations distinct.
private extension SVGSolidPainting {
	struct Stencil {
		enum Operation {
			case clip, alpha, luminance
		}

		let bounds: CGRect
		let shapes: [SVGSolidPainting]
		let operation: Operation
		private var fractionalClip: CGPath?

		init(_ layer: SVGSolidPainting, bounds: CGRect, clip: CGPath) {
			self.bounds = bounds
			self.operation = .clip
			self.shapes = [SVGSolidPainting(geometry: layer.geometry, color: .black, opacity: 1)]
			self.fractionalClip = clip
		}

		init?(_ rect: SVGRectData, renderer: SVGCanvasRenderer, timeline: SVGAnimationTimeline?,
			  matrix: CGAffineTransform, viewport: CGRect) {
			let attributes = rect.attributes
			guard rect.width > 0, rect.height > 0, rect.usedCornerRadii == (0, 0),
				  matrix.b == 0, matrix.c == 0 else { return nil }
			let local = Rect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
			var region = local.cgRect.applying(matrix)
			guard region == region.integral, !region.isInfinite else { return nil }
			let children: [SVGElement]
			let placement: CGAffineTransform
			let trim = CharacterSet(charactersIn: "#")
			if case .url(let id) = attributes.clipPath, attributes.maskID == nil,
				let clip = renderer.document.defs.clipPathDefinitions[id.trimmingCharacters(in: trim)],
				clip.children.count == 1, let mapping = renderer.clipTransform(clip, bounds: local) {
				operation = .clip
				children = clip.children
				placement = mapping.cgAffineTransform.concatenating(matrix)
			} else if attributes.clipPath == .none, let id = attributes.maskID,
				let mask = renderer.document.defs.masks[id.trimmingCharacters(in: trim)],
				let frame = renderer.maskRegion(for: mask, bounds: local) {
				operation = mask.usesAlpha ? .alpha : .luminance
				region = region.intersection(frame.cgRect.applying(matrix))
				guard region.isEmpty || region == region.integral else { return nil }
				children = mask.children
				placement = mask.maskContentUnits == .objectBoundingBox
					? CGAffineTransform(translationX: local.x, y: local.y).scaledBy(x: local.width, y: local.height)
						.concatenating(matrix) : matrix
			} else { return nil }
			guard !children.isEmpty, children.count <= 16 else { return nil }
			bounds = region.intersection(viewport)
			var paints: [SVGSolidPainting] = []
			for child in children {
				let element = timeline?.applying(to: child) ?? child
				guard let a = element.attributes, a.clipPath == .none, a.maskID == nil, a.filterID == nil,
					  a.shapeRendering != .crispEdges else { return nil }
				let isClip = operation == .clip
				guard a.canContributeToClip, a.visibility == .visible, isClip || a.canRender else { continue }
				let matrix = a.transform.cgAffineTransform.concatenating(placement)
				let geometry: Geometry
				if isClip, case .rect = element, SVGRoundedCoverage.Geometry(element) == nil {
					var projection = matrix
					guard let path = element.geometryPath?.cgPath.copy(using: &projection) else { return nil }
					geometry = .path(path, a.clipRule, convex: true)
				} else {
					guard let shape = Geometry.fill(element, rule: isClip ? a.clipRule : a.fillRule,
													matrix: matrix) else { return nil }
					geometry = shape
				}
				if isClip {
					paints.append(SVGSolidPainting(geometry: geometry, color: .black, opacity: 1))
				} else {
					guard a.stroke == .none, let fill = SVGRasterSurface.color(a.fill, current: a.color) else { return nil }
					paints.append(SVGSolidPainting(geometry: geometry, color: fill, opacity: a.fillOpacity * a.opacity))
				}
			}
			shapes = paints
		}

		func paint(on surface: SVGRasterSurface, color: Color, opacity: Double) -> Bool {
			guard !bounds.isEmpty else { return true }
			guard let mask = SVGRasterSurface(region: bounds, scale: surface.scale, transform: .identity) else { return false }
			for shape in shapes {
				guard shape.paintGeometry(on: mask, viewport: bounds, antialiasedClip: fractionalClip != nil)
				else { return false }
			}
			if let clip = fractionalClip {
				// Intersect the two masks before applying the paint. A
				// fractional viewport is itself an antialiased path.
				guard let frame = SVGRasterSurface(region: bounds, scale: surface.scale, transform: .identity),
					  SVGPathCoverage.paint(clip, on: frame,
						rule: .winding, color: .black, opacity: 1, convexCurve: true, viewport: bounds) else { return false }
				frame.withPixels { samples in
					mask.withPixels { pixels in
						for i in samples.indices {
							pixels[i].w = UInt8((Int(samples[i].w) * Int(pixels[i].w) + 127) / 255)
						}
					}
				}
			}
			let rgb = SIMD4<UInt16>(truncatingIfNeeded: SVGRasterSurface.pixel(color, opacity: opacity))
			let width = mask.raster.width, stride = surface.raster.width
			let start = Int(bounds.minY - surface.rect.minY) * stride + Int(bounds.minX - surface.rect.minX)
			mask.withPixels { samples in
				surface.withPixels { pixels in
					for i in samples.indices {
						let sample = samples[i]
						guard sample.w > 0 else { continue }
						let j = start + i / width * stride + i % width
						if operation == .clip {
							pixels[j] = SVGRasterSurface.blend(rgb, over: pixels[j], coverage: sample.w, paired: false)
						} else {
							let amount = operation == .alpha ? UInt16(sample.w) : UInt16((
								0.2126 * Double(sample.x) + 0.7152 * Double(sample.y) + 0.0722 * Double(sample.z)
							).rounded())
							let back = SIMD4<UInt16>(truncatingIfNeeded: pixels[j])
							let foreground = ((rgb &* amount) &+ 127) / 255
							let remainder = ((back &* (255 - foreground.w)) &+ 127) / 255
							pixels[j] = .init(truncatingIfNeeded: foreground &+ remainder)
						}
					}
				}
			}
			return true
		}
	}
}
