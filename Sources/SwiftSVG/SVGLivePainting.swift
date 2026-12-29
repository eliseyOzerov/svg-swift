import CoreGraphics
import Foundation

/// Resolve the sampled frame before submitting a single Core Graphics pass.
/// A failed resource, glyph or unsupported paint rejects the whole list.
/// Nothing has reached the Canvas yet, so fallback never double-paints.
struct SVGLivePainting {
	fileprivate let scale: CGFloat
	fileprivate var commands: [(CGContext) -> Void] = []
	// Bound the extra paths and glyph images retained until Canvas draws.
	fileprivate var remainingSegments = 65_536
	fileprivate var remainingPixels: CGFloat = 4_194_304

	func draw(in context: CGContext) {
		for command in commands { command(context) }
	}

	fileprivate mutating func begin(_ transform: CGAffineTransform, opacity: Double, clip: SVGRenderClipPath?) {
		commands.append { cg in
			cg.saveGState()
			cg.concatenate(transform)
			if opacity < 1 {
				cg.setAlpha(opacity)
				cg.beginTransparencyLayer(auxiliaryInfo: nil)
			}
			if let clip {
				cg.addPath(clip.path)
				cg.clip(using: clip.fillRule == .evenOdd ? .evenOdd : .winding)
			}
		}
	}

	fileprivate mutating func end(opacity: Double) {
		commands.append { cg in
			if opacity < 1 { cg.endTransparencyLayer() }
			cg.restoreGState()
		}
	}
}

extension SVGCanvasRenderer {
	func livePainting(scale: CGFloat, timeline: SVGAnimationTimeline?, transform: CGAffineTransform = .identity) -> SVGLivePainting? {
		let root = document.rootAttributes
		guard isLivePainting, let timeline, options.renderingMode == .original,
			  options.fillColor == nil, options.strokeColor == nil, options.strokeWidth == nil,
			  let rootTransform, root.canRenderChildren, prefersNativePainting(for: root),
			  scale.isFinite, scale > 0 else { return nil }

		let opacity = options.opacity * root.opacity
		let placement = root.transform.cgAffineTransform.concatenating(rootTransform.cgAffineTransform)
		let clip = clipPath(from: root.clipPath, bounds: document.viewBox)
		guard root.clipPath == .none || clip != nil else { return nil }
		var frame = SVGLivePainting(scale: scale)
		frame.begin(placement, opacity: opacity, clip: clip)
		guard append(document.elements, timeline: timeline, parent: placement.concatenating(transform), to: &frame) else { return nil }
		frame.end(opacity: opacity)
		return frame
	}

	private func append(_ elements: [SVGElement], timeline: SVGAnimationTimeline, parent: CGAffineTransform,
						to frame: inout SVGLivePainting) -> Bool {
		for original in elements {
			let element = timeline.applying(to: original)
			guard let style = element.attributes, prefersNativePainting(for: style),
				  frame.commands.count < 8192 else { return false }
			let transform = style.transform.cgAffineTransform
			let local = transform.concatenating(parent)
			switch element {
			case .group, .link, .switch, .unknown:
				guard style.canRenderChildren else { continue }
				let children = element.children
				let clip = style.clipPath == .none ? nil : clipPath(from: style.clipPath, bounds: bounds(for: children, timeline: timeline))
				guard style.clipPath == .none || clip != nil else { return false }
				frame.begin(transform, opacity: style.opacity, clip: clip)
				guard append(children, timeline: timeline, parent: local, to: &frame) else { return false }
				frame.end(opacity: style.opacity)
			case .use(let use):
				guard style.canRender else { continue }
				let id = use.href.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
				guard let child = followingUse(id), let children = document.defs.reusableElements[id] else { return false }
				let placement = style.transform.translatedBy(x: use.x, y: use.y).cgAffineTransform
				let clip = style.clipPath == .none ? nil : clipPath(from: style.clipPath,
					bounds: child.referencedBounds(id, use: use, timeline: timeline))
				guard style.clipPath == .none || clip != nil else { return false }
				frame.begin(placement, opacity: style.opacity, clip: clip)
				guard child.append(children, timeline: timeline, parent: placement.concatenating(parent), to: &frame) else { return false }
				frame.end(opacity: style.opacity)
			case .text(let text):
				guard style.canRender else { continue }
				let layout = SVGTextLayout(text, document: document)
				guard !layout.bounds.isEmpty else { continue }
				let clip = clipPath(from: style.clipPath, bounds: layout.bounds.modelRect)
				guard style.clipPath == .none || clip != nil else { return false }
				frame.begin(transform, opacity: style.opacity, clip: clip)
				guard frame.append(layout, transform: local) else { return false }
				frame.end(opacity: style.opacity)
			case .svg, .foreignObject, .image:
				return false
			default:
				guard style.canRender else { continue }
				guard appendShape(element, style: style, to: &frame) else { return false }
			}
		}
		return true
	}

	private func appendShape(_ element: SVGElement, style: SVGPaintAttributes, to frame: inout SVGLivePainting) -> Bool {
		guard !style.nonScalingStroke, style.markerStart == .none, style.markerMid == .none, style.markerEnd == .none,
			  let model = element.geometryPath, model.commands.count <= frame.remainingSegments else { return false }
		frame.remainingSegments -= model.commands.count
		let path = model.cgPath
		let bounds = path.svgBounds
		let clip = clipPath(from: style.clipPath, bounds: bounds)
		guard style.clipPath == .none || clip != nil else { return false }
		let hasStroke = style.stroke != .none && style.strokeWidth > 0
		let opacity = hasStroke ? style.opacity : 1
		let paintOpacity = hasStroke ? 1 : style.opacity
		let oval: Bool
		switch element {
		case .circle, .ellipse: oval = !hasStroke && !bounds.cgRect.isEmpty
		default: oval = false
		}
		frame.begin(style.transform.cgAffineTransform, opacity: opacity, clip: clip)
		for operation in style.paintOrder.resolvedOperations {
			switch operation {
			case .fill where style.fill != .none:
				if case .line = element { continue }
				let rule: CGPathFillRule = style.fillRule == .evenOdd ? .evenOdd : .winding
				let alpha = paintOpacity * style.fillOpacity
				if let color = SVGRasterSurface.color(style.fill, current: style.color) {
					let fill = color.liveColor(opacity: alpha)
					frame.commands.append { cg in
						cg.setFillColor(fill)
						if oval { cg.fillEllipse(in: bounds.cgRect) }
						else { cg.addPath(path); cg.fillPath(using: rule) }
					}
				} else {
					guard let id = paintServerID(from: style.fill), document.defs.patterns[id] == nil,
						  let gradient = document.defs.linearGradients[id], gradient.supportsAxialGradient,
						  bounds.width > 0, bounds.height > 0,
						  let space = CGColorSpace(name: CGColorSpace.sRGB),
						  let paint = CGGradient(colorsSpace: space,
							colors: gradient.stops.map { $0.color.liveColor(opacity: alpha * $0.opacity) } as CFArray,
							locations: gradient.stops.map { CGFloat($0.offset) }) else { return false }
					let start = gradientPoint(x: gradient.x1, y: gradient.y1, units: gradient.gradientUnits, bounds: bounds)
					let end = gradientPoint(x: gradient.x2, y: gradient.y2, units: gradient.gradientUnits, bounds: bounds)
					frame.commands.append { cg in
						cg.saveGState()
						if oval { cg.addEllipse(in: bounds.cgRect) } else { cg.addPath(path) }
						cg.clip(using: rule)
						cg.drawLinearGradient(paint, start: start.cgPoint, end: end.cgPoint,
							options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
						cg.restoreGState()
					}
				}
			case .stroke where hasStroke:
				guard let color = SVGRasterSurface.color(style.stroke, current: style.color) else { return false }
				let stroke = color.liveColor(opacity: paintOpacity * style.strokeOpacity)
				let calibrated = style.calibrated(for: path)
				frame.commands.append { cg in
					cg.setStrokeColor(stroke)
					calibrated.applyStrokeStyle(to: cg)
					cg.addPath(path)
					cg.strokePath()
				}
			default: break
			}
		}
		frame.end(opacity: opacity)
		return true
	}
}

private extension Color {
	func liveColor(opacity: Double) -> CGColor {
		CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha * opacity)
	}
}

private extension SVGLivePainting {
	mutating func append(_ layout: SVGTextLayout, transform: CGAffineTransform) -> Bool {
		let scale = self.scale
		let device = transform.concatenating(.init(scaleX: scale, y: scale))
		for run in layout.runs where !run.glyphs.isEmpty || !run.decorations.isEmpty {
			let style = run.attributes
			guard let color = SVGRasterSurface.color(style.fill, current: style.color),
				  let surface = SVGGlyphRaster.surface(run, device: device, scale: scale, color: color,
					opacity: style.fillOpacity, includeStroke: style.stroke != .none),
				  let image = surface.raster.makeImage() else { return false }
			let rect = surface.rect
			remainingPixels -= rect.width * rect.height
			guard remainingPixels >= 0 else { return false }
			let opacity = run.opacity
			commands.append { cg in
				cg.saveGState()
				cg.concatenate(transform.inverted())
				cg.setAlpha(opacity)
				cg.interpolationQuality = .none
				cg.translateBy(x: rect.minX / scale, y: rect.maxY / scale)
				cg.scaleBy(x: 1 / scale, y: -1 / scale)
				cg.draw(image, in: CGRect(origin: .zero, size: rect.size))
				cg.restoreGState()
			}
		}
		return true
	}
}
