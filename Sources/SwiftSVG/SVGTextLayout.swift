import CoreGraphics
import CoreText
import Foundation

/// Positions are shared by painting, clip/mask bounds and link hit testing.
struct SVGTextLayout {
	struct Glyph {
		let id: CGGlyph
		let font: CTFont
		let matrix: CGAffineTransform
		let bounds: CGRect
		let stretched: CGPath?
	}

	struct Decoration {
		let style: SVGTextStyle.Decoration
		let rect: CGRect
		let transform: CGAffineTransform
		var bounds: CGRect { rect.applying(transform) }
	}

	struct Run {
		let attributes: SVGPaintAttributes
		let opacity: Double
		var glyphs: [Glyph] = []
		var bounds: CGRect = .null
		var decorations: [Decoration] = []
		var inlineLinkIndex: Int?
		var cells: CGMutablePath?
		var isolationBounds: CGRect?

		func outline() -> CGPath {
			let path = CGMutablePath()
			for glyph in glyphs {
				if let projected = glyph.stretched {
					path.addPath(projected)
				} else if let p = CTFontCreatePathForGlyph(glyph.font, glyph.id, nil) {
					path.addPath(p, transform: glyph.matrix)
				}
			}
			return path
		}
	}

	var runs: [Run] = []
	var bounds: CGRect = .null

	private struct Plan {
		let span: SVGTextSpan
		let shaping: SVGTextShaping
		let attributes: SVGPaintAttributes
		let start: Int
		var anchors: [Int: Double] = [:]
		var logicalSlots: [Int] = []
		var relativePositions: [CGPoint] = []
		var vertical: Bool { attributes.textStyle.vertical && span.textPath == nil }

		func anchorFactor(_ text: SVGTextData) -> Double {
			let anchor = span.textAnchor ?? span.textPath?.textAnchor ?? text.textAnchor
			if anchor == .middle { return 0.5 }
			return (anchor == .end) != attributes.textStyle.rtl ? 1 : 0
		}

		// Core Text returns visual order. SVG offsets accumulate in
		// source order, including for a right-to-left sequence.
		mutating func resolveOrder(_ text: SVGTextData) {
			let glyphs = shaping.glyphs
			guard zip(glyphs, glyphs.dropFirst()).contains(where: { $0.character > $1.character }) else { return }
			logicalSlots = glyphs.map(\.character).sorted()
			var point = CGPoint.zero
			for i in 0..<shaping.characters {
				let pos = placement(i, in: text)
				point.x += pos.dx
				point.y += pos.dy
				relativePositions.append(point)
			}
		}

		func placement(of glyph: SVGTextShaping.Glyph, at index: Int, in text: SVGTextData) -> Placement {
			let slot = logicalSlots.isEmpty ? glyph.character : logicalSlots[index]
			var pos = placement(slot, in: text)
			if !relativePositions.isEmpty {
				let target = relativePositions[glyph.character]
				let current = relativePositions[slot]
				pos.adjustment = CGPoint(x: target.x - current.x, y: target.y - current.y)
			}
			return pos
		}

		struct Placement {
			let x: Double?
			let y: Double?
			let dx: Double
			let dy: Double
			var adjustment: CGPoint = .zero
		}

		private func placement(_ local: Int, in text: SVGTextData) -> Placement {
			let global = start + local
			func value(_ own: [Double], _ parent: [Double]) -> Double? {
				if own.indices.contains(local) { return own[local] }
				if global > 0, parent.indices.contains(global) { return parent[global] }
				return nil
			}
			let x = value(span.xValues, text.xValues) ?? (local == 0 ? span.x : nil)
			let y = value(span.yValues, text.yValues) ?? (local == 0 ? span.y : nil)
			let dx = value(span.dxValues, text.dxValues) ?? (global == 0 ? text.dxValues.first : nil) ?? (local == 0 ? span.dx : 0)
			let dy = value(span.dyValues, text.dyValues) ?? (global == 0 ? text.dyValues.first : nil) ?? (local == 0 ? span.dy : 0)
			return Placement(x: x, y: y, dx: dx, dy: dy)
		}

		var scale = 1.0
		var gap = 0.0
		var length: Double { shaping.length * scale + gap * Double(max(0, shaping.glyphs.count - 1)) }

		mutating func fit(length: Double, stretch: Bool) {
			guard shaping.length > 0 else { return }
			if stretch {
				scale = length / shaping.length
			} else if shaping.glyphs.count > 1 {
				gap = (length - shaping.length) / Double(shaping.glyphs.count - 1)
			}
		}
	}

	/// SVG 2 anchors each chunk at its typographic extent. Its origin
	/// includes the first relative offset. Later offsets affect the extent
	/// and can place a glyph before the first one, even for a start anchor.
	private static func measureAnchors(_ plans: inout [Plan], in text: SVGTextData) {
		var start: (plan: Int, glyph: Int)?
		var low = 0.0, high = 0.0, cursor = 0.0
		var distance = 0.0, previous = 0.0, reversal = 0.0
		var followsRTL = false
		func finish() {
			guard let start else { return }
			let factor = plans[start.plan].anchorFactor(text)
			// A new line without an inline coordinate continues in the
			// paragraph direction. Reverse the order of whole chunks.
			reversal = followsRTL ? reversal + previous + distance : 0
			previous = distance
			plans[start.plan].anchors[start.glyph] = low + (high - low) * factor + reversal
		}
		for p in plans.indices {
			let plan = plans[p]
			let pathBreak = p == 0 || plans[p - 1].span.textPath != plan.span.textPath
			var width = 0.0
			for (i, glyph) in plan.shaping.glyphs.enumerated() {
				let pos = plan.placement(of: glyph, at: i, in: text)
				if start == nil || (i == 0 && pathBreak) || pos.x != nil || pos.y != nil {
					finish()
					start = (p, i)
					followsRTL = plan.attributes.textStyle.rtl && !(i == 0 && pathBreak) &&
						(plan.vertical ? pos.y == nil : pos.x == nil)
					distance = 0
					low = .infinity
					high = -.infinity
					cursor = 0
				} else {
					cursor += plan.vertical ? pos.dy : pos.dx
				}
				width += glyph.advance
				var advance = glyph.advance * plan.scale
				if i + 1 == plan.shaping.glyphs.count {
					advance += (plan.shaping.length - width) * plan.scale
				}
				let origin = cursor + (plan.vertical ? pos.adjustment.y : pos.adjustment.x)
				low = min(low, origin, origin + advance)
				high = max(high, origin, origin + advance)
				distance += advance + plan.gap
				cursor += advance + plan.gap
			}
		}
		finish()
	}

	init(_ text: SVGTextData, document: SVGDocument, forInteraction: Bool = false) {
		let style = text.attributes.textStyle
		var character = 0
		var plans = text.spans.compactMap { span -> Plan? in
			let attrs = span.attributes ?? text.attributes
			guard attrs.display != .none, (span.fontSize ?? text.fontSize) > 0,
				  attrs.textStyle.adjustment?.ratio != 0 else { return nil }
			let shaping = SVGTextShaping(span, data: text, start: character)
			var plan = Plan(span: span, shaping: shaping, attributes: attrs, start: character)
			plan.resolveOrder(text)
			character += shaping.characters
			if let own = span.attributes?.textStyle, let target = own.targetLength {
				plan.fit(length: target, stretch: own.stretchGlyphs)
			}
			return plan
		}
		let count = plans.reduce(0) { $0 + $1.shaping.glyphs.count }
		let length = plans.reduce(0.0) { $0 + $1.length }
		if let desired = style.targetLength, length > 0 {
			for i in plans.indices {
				if style.stretchGlyphs {
					plans[i].scale *= desired / length
					plans[i].gap *= desired / length
				} else if count > 1 {
					plans[i].gap += (desired - length) / Double(count - 1)
				}
			}
		}
		Self.measureAnchors(&plans, in: text)
		var cursor = CGPoint(x: text.x, y: text.y)
		var anchorDelta = 0.0
		var warpBudget = 65_536
		for (index, plan) in plans.enumerated() {
			let span = plan.span
			let path = span.textPath
			let shape = plan.shaping
			let style = plan.attributes.textStyle
			let vertical = plan.vertical
			let baseline = Self.baseline(for: span, text: text, font: shape.font,
										 vertical: vertical && style.orientation != .sideways) - style.shift
			let startsChunk = plan.anchors[0] != nil
			if let shift = plan.anchors[0] { anchorDelta = shift }
			let curve = path.flatMap { SVGTextPathGeometry($0, document: document) }
			if path != nil && curve == nil { continue }
			if let curve, startsChunk {
				cursor = CGPoint(x: curve.startOffset + text.x, y: 0)
			}
			var spacing = [Double]()
			if let curve, path?.spacing == .auto, path?.method == .align, !curve.curve.isStraight,
			   style.targetLength == nil, text.attributes.textStyle.targetLength == nil,
			   span.x == nil, span.y == nil, span.dxValues.isEmpty, span.dyValues.isEmpty,
			   text.xValues.count <= 1, text.yValues.count <= 1, text.dxValues.isEmpty, text.dyValues.isEmpty,
			   shape.glyphs.count > 1, shape.glyphs.count <= 4096 {
				// Explicit positions and lengths take priority. Where the
				// author leaves spacing to us, keep the optical centers apart.
				let midline = cursor.y + baseline - SVGTextShaping.xHeight(shape.font) / 2
				let origin = cursor.x - anchorDelta
				var x = origin
				for (a, b) in zip(shape.glyphs, shape.glyphs.dropFirst()) {
					let distance = a.advance + (b.width - a.width) / 2
					let adjusted = a.character == b.character ? distance :
						curve.opticalAdvance(from: x + a.width / 2, distance: distance, offset: midline)
					spacing.append(adjusted - distance)
					x += a.advance + adjusted - distance
				}
				anchorDelta += spacing.reduce(0, +) * plan.anchorFactor(text)
			}
			var run = Run(attributes: plan.attributes, opacity: span.attributes?.opacity ?? 1,
						  inlineLinkIndex: span.inlineLinkIndex, cells: forInteraction ? CGMutablePath() : nil)
			let decorate = !forInteraction && plan.attributes.canRender && !style.lines.isEmpty
			let perGlyph = decorate && (vertical || path != nil || !text.rotateValues.isEmpty || !span.rotateValues.isEmpty ||
				span.xValues.count > 1 || span.yValues.count > 1 || span.dxValues.count > 1 || span.dyValues.count > 1 ||
				text.xValues.count > plan.start + 1 || text.yValues.count > plan.start + 1 ||
				text.dxValues.count > plan.start + 1 || text.dyValues.count > plan.start + 1)
			if decorate, run.opacity < 1 || text.attributes.opacity < 1 { run.isolationBounds = .null }
			var decorationStart = cursor
			for (i, glyph) in shape.glyphs.enumerated() {
				let local = glyph.character
				let global = plan.start + local
				let pos = plan.placement(of: glyph, at: i, in: text)
				if let x = pos.x { cursor.x = x }
				if let y = pos.y { cursor.y = y }
				cursor.x += pos.dx
				cursor.y += pos.dy
				// Anchoring moves the drawing, leaving the current text
				// position available to the next absolutely positioned run.
				if i != 0, let shift = plan.anchors[i] { anchorDelta = shift }
				var position = CGPoint(x: cursor.x + pos.adjustment.x, y: cursor.y + pos.adjustment.y)
				if vertical { position.y -= anchorDelta } else { position.x -= anchorDelta }
				if i == 0 { decorationStart = position }
				let advance = glyph.advance * plan.scale + plan.gap + (spacing.indices.contains(i) ? spacing[i] : 0)
				defer {
					if vertical { cursor.y += advance } else { cursor.x += advance }
				}
				guard forInteraction || plan.attributes.canRender, plan.scale > 0 else { continue }
				let rotate = span.rotateValues.isEmpty ? text.rotateValues : span.rotateValues
				let slot = span.rotateValues.isEmpty ? global : local
				let angle = rotate.isEmpty ? 0 : rotate[min(slot, rotate.count - 1)] * .pi / 180
				let dy = baseline + glyph.offset
				var matrix: CGAffineTransform
				if let curve {
					let half = glyph.width * plan.scale / 2
					let distance = position.x + half
					guard distance >= 0, distance <= curve.length else { continue }
					let sample = curve.sample(distance)
					let tilt = sample.angle
					// The paint box is quantized before rotating about the
					// exact midpoint. Keep the two coordinate systems separate.
					func delta(_ v: Double) -> Double { (v * 64).rounded(.towardZero) / 64 - v }
					let dx = tilt == 0 ? 0 : delta(sample.point.x)
					let top = sample.point.y - Self.metrics(glyph.font).up
					let offset = tilt == 0 ? 0 : delta(top)
					matrix = CGAffineTransform(translationX: sample.point.x, y: sample.point.y)
						.rotated(by: tilt)
						.translatedBy(x: dx - half, y: position.y + dy + offset)
				} else if vertical, let origin = glyph.uprightOrigin {
					let metrics = Self.metrics(glyph.font)
					let centered = (metrics.up - metrics.down) / 2
					matrix = CGAffineTransform(translationX: position.x + centered - dy + origin.x,
						y: position.y + origin.y)
				} else if vertical {
					matrix = CGAffineTransform(translationX: position.x - dy, y: position.y).rotated(by: .pi / 2)
				} else {
					matrix = CGAffineTransform(translationX: position.x, y: position.y + dy)
				}
				if angle != 0 {
					// SVG rotate acts around the character's baseline point.
					// Preserve the two translations at paint precision, as
					// rounding near a half grid step changes glyph placement.
					let x = matrix.tx, y = matrix.ty
					let rotation = CGAffineTransform(translationX: x, y: y)
						.rotated(by: angle).translatedBy(x: -x, y: -y)
					matrix.tx = CGFloat(Float(rotation.a) * Float(x) + Float(rotation.c) * Float(y) + Float(rotation.tx))
					matrix.ty = CGFloat(Float(rotation.b) * Float(x) + Float(rotation.d) * Float(y) + Float(rotation.ty))
					matrix = matrix.rotated(by: angle)
				}
				if perGlyph {
					run.decorate(font: shape.font, transform: matrix, width: ceil(advance * 64) / 64)
				}
				matrix = matrix.scaledBy(x: plan.scale, y: -1)
				guard [matrix.a, matrix.b, matrix.c, matrix.d, matrix.tx, matrix.ty].allSatisfy(\.isFinite) else { continue }
				if let cells = run.cells {
					// SVG 2 hit testing uses the full character cell, including
					// whitespace. An explicit positioning gap has no cell.
					let (up, down) = Self.metrics(glyph.font)
					let box: CGRect
					if vertical, let origin = glyph.uprightOrigin {
						box = CGRect(x: -origin.x - (up + down) / 2, y: origin.y - glyph.advance,
									 width: up + down, height: glyph.advance)
					} else {
						box = CGRect(x: 0, y: -down, width: glyph.advance, height: up + down)
					}
					if !box.isEmpty { cells.addRect(box, transform: matrix) }
					continue
				}
				if glyph.inset != 0 { matrix = matrix.translatedBy(x: glyph.inset, y: 0) }
				var id = glyph.id
				var stretched: CGPath?
				if path?.method == .stretch, let curve, !curve.curve.isStraight, warpBudget > 0,
				   let outline = CTFontCreatePathForGlyph(glyph.font, id, nil) {
					let baseline = CGAffineTransform(translationX: position.x, y: position.y + dy)
						.rotated(by: angle).scaledBy(x: plan.scale, y: -1).translatedBy(x: glyph.inset, y: 0)
					stretched = curve.stretch(outline, transform: baseline, remaining: &warpBudget)
				}
				let box = stretched?.boundingBoxOfPath
					?? CTFontGetBoundingRectsForGlyphs(glyph.font, .horizontal, &id, nil, 1).applying(matrix)
				guard !box.isEmpty else { continue }
				run.glyphs.append(Glyph(id: glyph.id, font: glyph.font, matrix: matrix, bounds: box, stretched: stretched))
				run.bounds = run.bounds.union(box)
			}
			// A following fragment starts at the end of the layout box.
			// Only the fragment width rounds up to CSS pixel fractions.
			if path == nil, index + 1 < plans.count {
				let adjustment = (shape.length - shape.glyphs.reduce(0.0) { $0 + $1.advance }) * plan.scale
				if vertical { cursor.y += adjustment } else { cursor.x += adjustment }
			}
			if let cells = run.cells {
				guard !cells.isEmpty else { continue }
				run.bounds = cells.boundingBoxOfPath
			} else if decorate && !perGlyph {
				let origin = CGAffineTransform(translationX: decorationStart.x, y: decorationStart.y + baseline)
				run.decorate(font: shape.font, transform: origin, width: plan.length)
			}
			if run.cells != nil || !run.glyphs.isEmpty || !run.decorations.isEmpty {
				bounds = bounds.union(run.bounds)
				runs.append(run)
			}
		}
	}

	// Match browser line boxes on Apple platforms, including the
	// traditional ascent adjustment for the three legacy web families.
	static func metrics(_ font: CTFont) -> (up: Double, down: Double) {
		var up = CTFontGetAscent(font).rounded()
		let down = CTFontGetDescent(font).rounded()
		if ["Times", "Courier", "Helvetica"].contains(CTFontCopyFamilyName(font) as String) {
			up += ((up + down) * 0.15).rounded()
		}
		return (up, down)
	}

	/// Normal block line boxes include the font's external leading.
	/// Round the three metrics separately and place an odd unit below.
	static func lineBox(_ font: CTFont) -> (up: Double, down: Double) {
		let extent = metrics(font)
		let gap = CTFontGetLeading(font).rounded()
		let above = (gap / 2).rounded(.down)
		return (extent.up + above, extent.down + gap - above)
	}

	private static func baseline(for span: SVGTextSpan, text: SVGTextData, font: CTFont, vertical: Bool) -> Double {
		let x = SVGTextShaping.xHeight(font)
		let (up, down) = metrics(font)
		let center = (up - down) / 2
		let alignment = span.alignmentBaseline ?? span.textPath?.alignmentBaseline
		switch alignment ?? text.attributes.textStyle.alignment {
		case .middle: return alignment == nil ? x / 2 : (x / 2).rounded()
		case .central: return center
		case .beforeEdge, .textBeforeEdge: return up
		case .afterEdge, .textAfterEdge, .ideographic: return -down
		case .hanging: return up * 0.8
		case .mathematical: return up * 0.5
		case .alphabetic: return 0
		default: break
		}
		switch span.dominantBaseline ?? span.textPath?.dominantBaseline ?? text.dominantBaseline {
		case .middle: return x / 2
		case .central: return center
		case .textBeforeEdge, .textTop: return up
		case .textAfterEdge, .textBottom, .ideographic: return -down
		case .hanging: return up * 0.8
		case .mathematical: return up * 0.5
		case .alphabetic: return 0
		default: return vertical ? center : 0
		}
	}
}

private extension SVGTextLayout.Run {
	mutating func decorate(font: CTFont, transform: CGAffineTransform, width: Double) {
		guard width > 0, width.isFinite else { return }
		let thickness = max(1, CTFontGetSize(font) * 0.1)
		let (ascent, descent) = SVGTextLayout.metrics(font)
		if let bounds = isolationBounds {
			let cell = CGRect(x: 0, y: -ascent, width: width, height: ascent + descent)
			isolationBounds = bounds.union(cell.applying(transform))
		}
		for style in attributes.textStyle.lines {
			let top: Double
			switch style.line {
			case .underline: top = ceil(thickness / 2)
			case .strike: top = -ascent / 3 - thickness / 2
			case .overline: top = -ascent - floor(thickness)
			}
			let rect = CGRect(x: 0, y: top, width: width, height: thickness)
			let line = SVGTextLayout.Decoration(style: style, rect: rect, transform: transform)
			guard !line.bounds.isInfinite, !line.bounds.isEmpty else { continue }
			decorations.append(line)
			bounds = bounds.union(line.bounds)
		}
	}
}
