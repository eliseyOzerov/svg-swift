/// Inert XHTML blocks represented by native paints and single-line
/// text. Preserve SVG children separately for IDs and document edits.
struct SVGForeignBlock: Sendable, Equatable {
	var width, height: String
	var color: Color
	var opacity: Double
	var foreground: Color
	var font: SVGTextStyle
	var isBody, inBody: Bool
	var margin: String
	var beforeChild: Int
	var text = ""
}

extension SVGElement {
	/// Use the same inert block geometry for compositing and hit testing.
	var viewportRepresentation: SVGElement {
		if case .foreignObject(let block) = self { return .svg(block.viewport) }
		return self
	}
}

extension SVGForeignObjectData {
	/// Lay out the supported HTML blocks in document order. An embedded
	/// SVG establishes a viewport in that flow. Standalone SVG graphics
	/// outside a nested viewport are retained only for document editing.
	var viewport: SVGViewportData {
		var contents: [SVGElement] = []
		var yOffset = 0.0, bodyInset = 0.0, bodyEnd = 0.0, next = 0
		func append(_ block: SVGForeignBlock) {
			if !block.inBody { yOffset = max(yOffset, bodyEnd) }
			let inset = block.inBody ? bodyInset : 0
			let available = max(0, width - 2 * inset)
			let context = SVGLengthContext(viewportWidth: available, viewportHeight: max(0, height - 2 * inset))
			func length(_ value: String, _ basis: SVGLengthPercentageBasis) -> Double? {
				guard let v = SVGLengthParser.parse(value, context: context, percentageBasis: basis),
					v.isFinite else { return nil }
				return v
			}
			let margin = max(0, length(block.margin, .horizontal) ?? 0)
			let x = inset + margin, top = yOffset + margin
			let w = length(block.width, .horizontal) ?? available - 2 * margin
			let family = block.font.family ?? "Times"
			let size = block.font.size ?? 16, weight = block.font.weight ?? "normal"
			let text = block.text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
			let metrics = text.isEmpty ? (up: 0.0, down: 0.0) :
				SVGTextLayout.lineBox(SVGTextShaping.makeFont(family, size: size, weight: weight, style: block.font))
			let autoHeight = block.isBody ? height - 2 * margin : metrics.up + metrics.down
			let h = max(0, length(block.height, .vertical) ?? autoHeight)
			guard x.isFinite, (top + h + margin).isFinite else { return }
			if block.isBody {
				bodyInset = margin
				bodyEnd = top + h + margin
				yOffset = top + metrics.up + metrics.down
			} else { yOffset = top + h + margin }
			guard w > 0, w.isFinite, block.opacity > 0 else { return }
			var style = SVGPaintAttributes(fill: .color(block.color), opacity: block.opacity,
				visibility: attributes.visibility, pointerEvents: attributes.pointerEvents)
			if block.color.alpha > 0, h > 0 {
				contents.append(.rect(.init(id: "", x: x, y: top, width: w, height: h,
					rx: 0, ry: 0, attributes: style)))
			}
			if !text.isEmpty, size > 0 {
				style.fill = .color(block.foreground)
				style.textStyle = block.font
				let run = SVGTextSpan(text: text, x: nil, y: nil, dx: 0, dy: 0, fontSize: nil,
					fontWeight: nil, attributes: nil)
				contents.append(.text(.init(id: "", x: x, y: top + metrics.up, fontSize: size,
					fontFamily: family, fontWeight: weight, textAnchor: .start, attributes: style, spans: [run])))
			}
		}

		for i in 0...children.count {
			while next < blocks.count, blocks[next].beforeChild <= i {
				append(blocks[next])
				next += 1
			}
			guard i < children.count, case .svg(let child) = children[i] else { continue }
			yOffset = max(yOffset, bodyEnd)
			contents.append(.svg(.init(id: child.id, x: 0, y: yOffset, width: child.width, height: child.height,
				viewBox: child.viewBox, preserveAspectRatio: child.preserveAspectRatio,
				attributes: child.attributes, children: child.children, language: child.language,
				unknownAttributes: child.unknownAttributes)))
			yOffset += max(0, child.height)
		}
		return SVGViewportData(id: id, x: x, y: y, width: width, height: height, viewBox: nil,
			attributes: attributes, children: contents, language: language, unknownAttributes: unknownAttributes)
	}

	func replacing(x: Double? = nil, y: Double? = nil, width: Double? = nil, height: Double? = nil,
				   attributes: SVGPaintAttributes? = nil, children: [SVGElement]? = nil) -> Self {
		var result = Self(id: id, x: x ?? self.x, y: y ?? self.y, width: width ?? self.width,
			height: height ?? self.height, attributes: attributes ?? self.attributes,
			children: children ?? self.children, language: language, unknownAttributes: unknownAttributes)
		result.blocks = blocks
		return result
	}
}
