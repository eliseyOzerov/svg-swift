import Foundation

/// Computed text properties shared by text, tspan and textPath. Absolute
/// positions and textLength start a new scope at each text content element.
struct SVGTextStyle: Equatable, Sendable {
	var family: String?
	var weight: String?
	struct SizeAdjustment: Equatable, Sendable {
		enum Metric: String, Sendable {
			case xHeight = "ex-height", capHeight = "cap-height", zero = "ch-width"
			case ideographWidth = "ic-width", ideographHeight = "ic-height"
		}

		let metric: Metric
		let ratio: Float
	}

	var size: Double?
	var adjustment: SizeAdjustment?
	var anchor: String?
	var baseline: String?
	var alignment: SVGTextAlignmentBaseline?
	var stretch = "normal"
	var italic = false
	var smallCaps = false
	var rtl = false
	var bidiOverride = false
	enum Orientation: String, Sendable { case mixed, upright, sideways }
	var vertical = false
	var orientation = Orientation.mixed
	enum Line: String, Sendable {
		case underline, overline, strike = "line-through"
	}
	struct Decoration: Equatable, Sendable {
		let line: Line
		let fill: SVGPaint
		let color: Color
		let opacity: Double
	}
	var decoration = "none"
	var lines: [Decoration] = []

	/// Decorations propagate through nested text, even when a descendant
	/// declares none. A new decoration supplies the local SVG paint.
	mutating func resolveDecorations(fill: SVGPaint, color: Color, opacity: Double) {
		guard decoration != "none" else { return }
		let declared = decoration.split(whereSeparator: \.isWhitespace).compactMap { Line(rawValue: String($0)) }
		guard !declared.isEmpty else { return }
		var types = lines.map(\.line)
		for line in declared where !types.contains(line) { types.append(line) }
		lines = types.map { Decoration(line: $0, fill: fill, color: color, opacity: opacity) }
	}

	var letterSpacing = 0.0
	var wordSpacing = 0.0
	enum Spacing: Sendable { case collapsed, preserved, wrapping }
	var spacing = Spacing.collapsed
	var preserveSpaces: Bool { spacing != .collapsed }

	func sharesShaping(with other: SVGTextStyle) -> Bool {
		var style = self
		style.spacing = other.spacing
		style.decoration = other.decoration
		style.lines = other.lines
		return style == other
	}
	var shift = 0.0
	var targetLength: Double?
	var stretchGlyphs = false

	var inherited: SVGTextStyle {
		var style = self
		style.targetLength = nil
		style.decoration = "none"
		style.alignment = nil
		style.stretchGlyphs = false
		style.bidiOverride = false
		return style
	}

	/// Chromium recognizes this property in author CSS. A same-named
	/// XML attribute does not participate in its computed text style.
	mutating func applySizeAdjustment(_ property: String?, parent: SVGTextStyle) {
		guard let property else { return }
		let words = property.lowercased().split(whereSeparator: \.isWhitespace)
		guard (1...2).contains(words.count), let last = words.last else { return }
		let metric: SizeAdjustment.Metric
		if words.count == 1 {
			switch last {
			case "inherit", "unset": adjustment = parent.adjustment; return
			case "initial", "none": adjustment = nil; return
			default: metric = .xHeight
			}
		} else {
			guard let selected = SizeAdjustment.Metric(rawValue: String(words[0])) else { return }
			metric = selected
		}
		// With the selected face as the reference its ratio cancels.
		if last == "from-font" { adjustment = nil; return }
		guard let value = Float(last), value.isFinite, value >= 0 else { return }
		adjustment = SizeAdjustment(metric: metric, ratio: value)
	}

	mutating func apply(_ attributes: [String: String], parent: SVGTextStyle, viewport: SVGLengthContext) {
		var lengths = viewport
		let parentSize = parent.size ?? lengths.fontSize
		lengths.fontSize = parentSize
		if let value = attributes["font-size"] {
			if value == "inherit" { size = parent.size }
			else if let points = SVGLengthParser.parse(value, context: lengths, percentageBasis: .custom(parentSize)),
					points.isFinite, points >= 0 { size = points }
		}
		lengths.fontSize = size ?? parentSize
		func length(_ value: String, basis: SVGLengthPercentageBasis) -> Double? {
			guard let n = SVGLengthParser.parse(value, context: lengths, percentageBasis: basis), n.isFinite else { return nil }
			return n
		}
		for (key, value) in attributes {
			switch key {
			case "font-family": family = value == "inherit" ? parent.family : value
			case "font-weight": weight = value == "inherit" ? parent.weight : value
			case "font-stretch": stretch = value == "inherit" ? parent.stretch : value.lowercased()
			case "font-style": italic = value == "inherit" ? parent.italic : value == "italic" || value.hasPrefix("oblique")
			case "font-variant", "font-variant-caps": smallCaps = value == "inherit" ? parent.smallCaps : value.contains("small-caps")
			case "text-decoration", "text-decoration-line": decoration = value == "inherit" ? parent.decoration : value
			case "text-anchor": anchor = value == "inherit" ? parent.anchor : value.lowercased()
			case "dominant-baseline": baseline = value == "inherit" ? parent.baseline : value.lowercased()
			case "writing-mode": vertical = value == "inherit" ? parent.vertical : value.hasPrefix("vertical") || value.hasPrefix("tb")
			case "text-orientation":
				if value == "inherit" || value == "unset" { orientation = parent.orientation }
				else if value == "initial" { orientation = .mixed }
				else if let direction = Orientation(rawValue: value.lowercased()) { orientation = direction }
			case "direction": rtl = value == "inherit" ? parent.rtl : value == "rtl"
			case "unicode-bidi": bidiOverride = value == "inherit" ? parent.bidiOverride : value.contains("override")
			case "letter-spacing":
				letterSpacing = value == "inherit" ? parent.letterSpacing : length(value, basis: .horizontal) ?? 0
			case "word-spacing":
				wordSpacing = value == "inherit" ? parent.wordSpacing : length(value, basis: .horizontal) ?? 0
			case "baseline-shift":
				let amount: Double
				switch value {
				case "super": amount = lengths.fontSize * 0.5
				case "sub": amount = -lengths.fontSize * 0.5
				default: amount = length(value, basis: .custom(lengths.fontSize)) ?? 0
				}
				shift = parent.shift + amount
			case "textLength":
				if let n = length(value, basis: .horizontal), n >= 0 { targetLength = n }
			case "lengthAdjust": stretchGlyphs = value == "spacingAndGlyphs"
			default: break
			}
		}
	}
}
