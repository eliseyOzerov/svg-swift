import CoreText
import Foundation

/// Shape a whole span so font fallback, ligatures, combining marks, kerning
/// and bidirectional ordering stay with Core Text. Positions are in SVG units.
struct SVGTextShaping {
	struct Glyph {
		let id: CGGlyph
		let font: CTFont
		let character: Int
		let width: Double
		let inset: Double
		let offset: Double
		let advance: Double
		let uprightOrigin: CGPoint?
	}

	// Use the system Unicode Vertical_Orientation data. Transformed
	// upright characters, such as ideographic stops, stay upright too.
	private static let uprightCharacters = try? NSRegularExpression(pattern: #"[\p{vo=U}\p{vo=Tu}]"#)

	let font: CTFont
	let glyphs: [Glyph]
	let length: Double
	let characters: Int

	init(_ span: SVGTextSpan, data: SVGTextData, start: Int = 0) {
		let style = (span.attributes ?? data.attributes).textStyle
		let family = style.family ?? data.fontFamily
		let size = span.fontSize ?? data.fontSize
		let weight = span.fontWeight ?? data.fontWeight
		let font = Self.makeFont(family, size: size, weight: weight, style: style)
		self.font = font
		let source = span.layoutText
		let attribute = NSAttributedString.Key(rawValue: kCTFontAttributeName as String)
		var attributes: [NSAttributedString.Key: Any] = [attribute: font]
		if style.bidiOverride {
			attributes[.init(rawValue: kCTWritingDirectionAttributeName as String)] = [NSNumber(value: style.rtl ? 3 : 2)]
		}
		if style.letterSpacing != 0 { attributes[.init(rawValue: kCTLigatureAttributeName as String)] = 0 }
		let run = NSMutableAttributedString(string: "")
		var indices: [Int] = []
		var spaces: [Bool] = []
		let vertical = style.vertical && span.textPath == nil
		var upright: Set<Int> = []
		let small = style.smallCaps ? CTFontCreateCopyWithAttributes(font, (CTFontGetSize(font) * 0.7).rounded(), nil, nil) : nil
		if small == nil { run.append(NSAttributedString(string: source, attributes: attributes)) }
		for (i, character) in source.enumerated() {
			if vertical, style.orientation != .sideways {
				let s = String(character)
				if style.orientation == .upright ||
					Self.uprightCharacters?.firstMatch(in: s, range: NSRange(location: 0, length: s.utf16.count)) != nil {
					upright.insert(i)
				}
			}
			let isSmall = small != nil && character.isLowercase
			let text = isSmall ? character.uppercased() : String(character)
			if let small {
				attributes[attribute] = isSmall ? small : font
				run.append(NSAttributedString(string: text, attributes: attributes))
			}
			indices.append(contentsOf: repeatElement(i, count: text.utf16.count))
			spaces.append(character == " " || character == "\u{a0}")
		}
		characters = spaces.count
		// Path layout, explicit rotations and length adjustments position
		// each character as its own fragment on the 1/64 CSS pixel grid.
		let positionCount = max(data.xValues.count - start, data.yValues.count - start,
							data.dxValues.count - start, data.dyValues.count - start, span.xValues.count,
							span.yValues.count, span.dxValues.count, span.dyValues.count)
		let individual = span.textPath != nil || !data.rotateValues.isEmpty || !span.rotateValues.isEmpty ||
			(style.targetLength != nil && !style.stretchGlyphs) ||
			(data.attributes.textStyle.targetLength != nil && !data.attributes.textStyle.stretchGlyphs)
		// Shape the last letter against the next run's space for kerning.
		// The range check below excludes this context from glyph output.
		if span.followedBySpace { run.append(NSAttributedString(string: " ", attributes: attributes)) }
		let leadingCount = span.leadingSpaceIsFragment ? source.prefix(while: { $0 == " " }).count : 0
		var result: [Glyph] = []
		var total = 0.0
		// Each absolute position starts a separate bidi paragraph.
		// Neither kerning nor glyph reordering can cross that boundary.
		let chunks = max(1, data.xValues.count - start, data.yValues.count - start,
						 span.xValues.count, span.yValues.count)
		var lower = 0
		while lower < indices.count {
			var upper = run.length
			if indices[lower] + 1 < chunks {
				upper = lower + 1
				while upper < indices.count, indices[upper] == indices[lower] { upper += 1 }
			}
			let fragment = lower == 0 && upper == run.length ? run :
				run.attributedSubstring(from: NSRange(location: lower, length: upper - lower))
			let line = CTLineCreateWithAttributedString(fragment)
			for ref in CTLineGetGlyphRuns(line) as! [CTRun] {
				let count = CTRunGetGlyphCount(ref)
				let runAttributes = CTRunGetAttributes(ref) as NSDictionary
				let actual = runAttributes[kCTFontAttributeName] as! CTFont
				let tracking = SVGFontTracking(actual)
				let backwards = CTRunGetStatus(ref).contains(.rightToLeft)
				let nativeVertical = !upright.isEmpty && CTFontCopyTable(actual, 0x766D7478, []) != nil // vmtx
				let metrics = upright.isEmpty ? nil : SVGTextLayout.metrics(actual)
				var ids = [CGGlyph](repeating: 0, count: count)
				var advances = [CGSize](repeating: .zero, count: count)
				var positions = [CGPoint](repeating: .zero, count: count)
				var offsets = [CFIndex](repeating: 0, count: count)
				CTRunGetGlyphs(ref, CFRange(), &ids)
				CTRunGetPositions(ref, CFRange(), &positions)
				CTRunGetAdvances(ref, CFRange(), &advances)
				CTRunGetStringIndices(ref, CFRange(), &offsets)
				var nominal = [CGSize]()
				if (individual || positionCount > 1), !vertical, count > 1, SVGFontTracking.usesLegacyKerning(actual) {
					nominal = Array(repeating: .zero, count: count)
					CTFontGetAdvancesForGlyphs(actual, .horizontal, &ids, &nominal, count)
				}
				var remainder = 0.0
				for i in 0..<count where indices.indices.contains(lower + offsets[i]) {
					let character = indices[lower + offsets[i]]
					var natural = advances[i].width
					var uprightOrigin: CGPoint?
					if upright.contains(character), let metrics {
						if nativeVertical {
							var id = ids[i], translation = CGSize.zero
							let center = -natural / 2
							natural = CTFontGetAdvancesForGlyphs(actual, .vertical, &id, nil, 1)
							CTFontGetVerticalTranslationsForGlyphs(actual, &id, &translation, 1)
							// Optical tracking changes horizontal advances only.
							// Keep the vertical origin supplied by a tracked face.
							uprightOrigin = CGPoint(x: tracking == nil ? center : translation.width, y: -translation.height)
						} else {
							uprightOrigin = CGPoint(x: -natural / 2, y: metrics.up)
							natural = metrics.up + metrics.down
						}
					} else if let tracking {
						natural = tracking.advance(for: ids[i], font: actual, shaped: natural)
					}
					// Legacy kern adjusts two adjoining cells equally. Move
					// the ink by the carried half after rotating the cell.
					let inset = remainder
					if !nominal.isEmpty {
						remainder = (advances[i].width - nominal[i].width) / 2
						natural += inset - remainder
					}
					// Round only where the following visual glyph begins a
					// separate fragment. Logical indices decrease in RTL runs.
					let split = individual || character + 1 < chunks ||
						(backwards ? character >= chunks && character < positionCount : character + 1 < positionCount)
					let width = split ? ceil(natural * 64) / 64 : natural
					var advance = width + style.letterSpacing + (spaces[character] ? style.wordSpacing : 0)
					if character + 1 == leadingCount, !vertical {
						// Wrapping can end a fragment just after leading spaces.
						// Legacy kern pairs share the adjustment between glyphs.
						// With OpenType positioning retain the shaped advance.
						var id = ids[i]
						let nominal = CTFontGetAdvancesForGlyphs(actual, .horizontal, &id, nil, 1)
						let legacy = SVGFontTracking.usesLegacyKerning(actual)
						let end = total + advance + (legacy ? (nominal - natural) / 2 : 0)
						advance += ceil(end * 64) / 64 - end
					}
					total += advance
					result.append(Glyph(id: ids[i], font: actual, character: character, width: width, inset: inset,
										offset: -positions[i].y, advance: advance, uprightOrigin: uprightOrigin))
				}
			}
			lower = upper
		}
		glyphs = result
		length = ceil(total * 64) / 64
	}

	// CSS x-height measures the top of a lowercase x above the
	// baseline. The font metric can include ink below that baseline.
	static func xHeight(_ font: CTFont) -> Double {
		var character: UniChar = 120
		var glyph = CGGlyph()
		guard CTFontGetGlyphsForCharacters(font, &character, &glyph, 1),
			let path = CTFontCreatePathForGlyph(font, glyph, nil),
			path.boundingBoxOfPath.maxY > 0 else { return CTFontGetXHeight(font) }
		return path.boundingBoxOfPath.maxY
	}

	static func makeFont(_ families: String, size: Double, weight: String, style: SVGTextStyle) -> CTFont {
		let size = max(0.01, min(16_384, size))
		#if os(macOS)
		let serif = "Times-Roman"
		#else
		// UIKit platforms resolve the Times alias to Times New Roman.
		let serif = "TimesNewRomanPSMT"
		#endif
		var font = CTFontCreateWithName(serif as CFString, size, nil)
		let names = families.split(separator: ",").map {
			$0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.init(charactersIn: "'\"")))
		}
		let bold = (Int(weight) ?? 0) >= 600 || ["bold", "bolder", "semibold", "heavy", "black"].contains(weight)
		let condensed = style.stretch.hasSuffix("condensed")
		for name in names where !name.isEmpty {
			let resolved: String
			switch name.lowercased() {
			case "serif", "times", "times-roman": resolved = serif
			case "times new roman": resolved = "TimesNewRomanPSMT"
			case "sans-serif": resolved = "Helvetica"
			case "arial": resolved = "ArialMT"
			case "monospace": resolved = "Courier"
			case "helvetica neue" where condensed: resolved = "HelveticaNeue-CondensedBold"
			case "helvetica neue": resolved = "HelveticaNeue"
			case "system-ui", "-apple-system":
				if let system = CTFontCreateUIFontForLanguage(.system, size, nil) { font = system }
				resolved = CTFontCopyPostScriptName(font) as String
			default: resolved = name
			}
			let candidate = CTFontCreateWithName(resolved as CFString, size, nil)
			let matches = [CTFontCopyFamilyName(candidate), CTFontCopyPostScriptName(candidate), CTFontCopyFullName(candidate)]
			if matches.contains(where: { ($0 as String).caseInsensitiveCompare(resolved) == .orderedSame }) {
				font = candidate
				break
			}
		}
		var traits: CTFontSymbolicTraits = []
		if bold { traits.insert(.boldTrait) }
		if style.italic { traits.insert(.italicTrait) }
		if condensed { traits.insert(.condensedTrait) }
		if !traits.isEmpty, let variant = CTFontCreateCopyWithSymbolicTraits(font, size, nil, traits, traits) {
			font = variant
		}
		guard let adjustment = style.adjustment, adjustment.ratio > 0 else { return font }
		func advance(_ scalar: UniChar, _ orientation: CTFontOrientation) -> CGFloat {
			var code = scalar, glyph = CGGlyph()
			guard CTFontGetGlyphsForCharacters(font, &code, &glyph, 1) else { return size }
			return abs(CTFontGetAdvancesForGlyphs(font, orientation, &glyph, nil, 1))
		}
		let reference = switch adjustment.metric {
		case .xHeight: xHeight(font)
		case .capHeight: CTFontGetCapHeight(font)
		case .zero: advance(0x0030, .horizontal)
		case .ideographWidth: advance(0x6C34, .horizontal)
		case .ideographHeight: advance(0x6C34, .vertical)
		}
		// Keep the computed em unchanged. Only the selected face used
		// for shaping and painting is resized, on the 1/100 px font grid.
		let aspect = reference > 0 ? Float(reference) / Float(size) : 1
		let used = min(16_384, (adjustment.ratio / aspect) * Float(size))
		guard used.isFinite, used > 0 else { return font }
		let quantized = max(0.01, floor(used * 100) / 100)
		return CTFontCreateCopyWithAttributes(font, CGFloat(quantized), nil, nil)
	}
}
