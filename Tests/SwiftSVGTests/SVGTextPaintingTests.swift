import CoreGraphics
import CoreText
import Foundation
@testable import SwiftSVG
import Testing

@MainActor
struct SVGTextPaintingTests {
	@Test(arguments: [1, 2]) func textWeightTracksTheDeviceTransform(scale: Int) throws {
		// Integrated alpha from Chromium. This isolates the weight of the
		// ink across platforms. The image verifier still checks every pixel.
		func check(_ body: String, _ one: Int, _ two: Int) throws {
			let image = try RegressionImage(body, scale: scale)
			var ink = 0
			for y in 0 ..< 100 * scale {
				for x in 0 ..< 100 * scale {
					ink += Int(image.devicePixel(x: x, y: y).alpha)
				}
			}
			let expected = scale == 1 ? one : two
			#expect(abs(ink - expected) < expected / 50, "Expected \(expected) units of ink, got \(ink)")
		}
		try check(#"<text x="12" y="50" font-family="Helvetica Neue" font-size="24">Ab</text>"#, 50_144, 201_899)
		try check(#"<text x="12" y="50" font-family="Helvetica Neue" font-size="24" rotate="45">Ab</text>"#, 42_876, 172_621)
		try check(#"<text textLength="82" x="8" y="60" font-family="Arial" font-size="21" lengthAdjust="spacingAndGlyphs">MiXeD</text>"#, 125_893, 508_239)
		try check(#"<text x="4" y="50" font-family="Helvetica Neue" font-size="14.75" text-rendering="geometricPrecision">MiXeD</text>"#, 40_814, 163_759)
	}

	#if os(macOS)
	@Test(arguments: [1, 2]) func textStrokeUsesTheGlyphMaskAtBothScales(scale: Int) throws {
		// Isolate a straight, 1-unit stem. The browser samples the
		// stroked glyph independently from its fill and adjacent letters.
		let body = #"<text x="8" y="58" font-family="Arial" font-size="32" fill="none" stroke="red">I</text>"#
		let image = try RegressionImage(body, scale: scale)
		let expected: [UInt8] = scale == 1 ? [2, 70, 67, 4, 67, 70, 2] : [22, 160, 150, 18, 0, 0, 18, 150, 160, 22]
		let x = scale == 1 ? 9 : 20
		let samples = expected.indices.map { image.devicePixel(x: x + $0, y: 45 * scale) }
		#expect(samples.map(\.alpha) == expected)
		#expect(samples.allSatisfy { $0.red == $0.alpha && $0.green == 0 && $0.blue == 0 })
	}
	#endif

	@Test(arguments: [1, 2]) func overlappingGlyphFillAndStrokeShareSpanOpacity(scale: Int) throws {
		func paint(_ attrs: String, onSpan: Bool) throws -> RegressionImage {
			let span = onSpan ? "<tspan \(attrs)>B</tspan>" : "B"
			return try RegressionImage("""
				<text x="20" y="62" font-family="Arial" font-size="49" \(onSpan ? "" : attrs)>\(span)</text>
				""", scale: scale)
		}
		for order in ["fill stroke", "stroke fill"] {
			let style = #"stroke="red" fill="blue" stroke-width="4" opacity=".5" paint-order="\#(order)""#
			let parent = try paint(style, onSpan: false)
			let child = try paint(style, onSpan: true)
			#expect(child.hasSamePixels(as: parent))
			let pixels = (21...62).flatMap { x in (20...69).map { y in child[x, y] } }
			#expect(pixels.map(\.alpha).max() == 128)
			#expect(pixels.contains { $0.red > 90 } && pixels.contains { $0.blue > 90 })
		}
	}

	@Test(arguments: [1, 2]) func nestedSpansRestoreTheEnclosingStyleAndCoordinates(scale: Int) throws {
		func paint(_ body: String, onPath: Bool = false) throws -> RegressionImage {
			let content = onPath ? ##"<textPath href="#track">\##(body)</textPath>"## : body
			return try RegressionImage("""
				<defs><path id="track" d="M5 50H95"/></defs>
				<text x="\(onPath ? 0 : 4)" y="\(onPath ? 0 : 50)" font-size="16">\(content)</text>
				""", scale: scale)
		}
		let nested = #"I<tspan font-size="19" fill="red">A<tspan fill="blue">B</tspan>C</tspan>D"#
		let flat = #"I<tspan font-size="19" fill="red">A</tspan><tspan font-size="19" fill="blue">B</tspan><tspan font-size="19" fill="red">C</tspan>D"#
		for onPath in [true, false] {
			let expected = try paint(flat, onPath: onPath)
			#expect(try paint(nested, onPath: onPath).hasSamePixels(as: expected))
			#expect(try !paint("IABCD", onPath: onPath).hasSamePixels(as: expected))
		}
		let hidden = #"I<tspan display="none">A<tspan display="inline">B</tspan>C</tspan>D"#
		#expect(try paint(hidden).hasSamePixels(as: paint("ID")))
		let placed = #"<tspan x="10 25 40 55" y="25 40 55 70" rotate="5 20 -30">A<tspan x="29" rotate="0">BC</tspan>D</tspan>"#
		let separate = #"<tspan x="10" y="25" rotate="5">A</tspan><tspan x="29 40" y="40 55" rotate="0">BC</tspan><tspan x="55" y="70" rotate="-30">D</tspan>"#
		#expect(try paint(placed).hasSamePixels(as: paint(separate)))
	}

	@Test func nestedTextResumesLanguageAndPositionAfterItsChildren() throws {
		let doc = try #require(SVGParser().parse("""
			<svg><text lang="en">I<tspan lang="fr" x="10 25 40 55" dx="1 2 3 4">A <tspan lang="de" dx="6">B</tspan><tspan display="none">H</tspan>C</tspan>D</text></svg>
			"""))
		guard case .text(let data) = doc.elements.first else {
			Issue.record("Missing text")
			return
		}
		let spans = data.spans.filter { $0.attributes?.display != SVGDisplay.none }
		#expect(spans.map(\.layoutText) == ["I", "A ", "B", "C", "D"])
		#expect(spans.map(\.language) == ["en", "fr", "de", "fr", "en"])
		#expect(spans.map(\.x) == [nil, 10, 40, 55, nil])
		#expect(spans.map(\.dx) == [0, 1, 6, 4, 0])
	}

	@Test(arguments: [1, 2]) func genericSansUsesThePlatformWebFamily(scale: Int) throws {
		func paint(_ family: String) throws -> RegressionImage {
			try RegressionImage("""
				<text x="10" y="60" font-size="24" font-family="\(family)">HxT</text>
				""", scale: scale)
		}
		let explicit = try paint("Helvetica")
		#expect(try paint("sans-serif").hasSamePixels(as: explicit))
		#expect(try paint("MissingFamilyForSVGTest, sans-serif").hasSamePixels(as: explicit))
	}

	@Test(arguments: [1, 2]) func textLayoutUsesCascadedWhitespaceAcrossSpanBoundaries(scale: Int) throws {
		func paint(_ body: String, _ setting: String = "", prefix: String = "") throws -> RegressionImage {
			try RegressionImage(prefix + """
				<text x="5" y="46" font-size="18" \(setting)>\(body)</text>
				""", scale: scale)
		}
		let normal = try paint("A B")
		let preserve = try paint("A  B", #"xml:space="preserve""#)
		#expect(!preserve.hasSamePixels(as: normal))
		let css = #"style="white-space:pre""#
		for body in ["A&#10;B", "A<tspan>  B</tspan>", "A  <tspan>B</tspan>", "A<tspan>   </tspan>B"] {
			#expect(try paint(body).hasSamePixels(as: normal), "\(body)")
		}
		for setting in [css, #"white-space="normal" style="white-space:pre""#, #"class="spaced""#] {
			let sheet = "<style>.spaced { white-space: pre }</style>"
			#expect(try paint("A  B", setting, prefix: sheet).hasSamePixels(as: preserve))
			#expect(try paint("A<tspan>  B</tspan>", setting, prefix: sheet).hasSamePixels(as: preserve))
			#expect(try paint("A&#9;B", setting, prefix: sheet).hasSamePixels(as: normal))
		}
		let joined = try paint("AB")
		for mode in ["pre-wrap", "break-spaces"] {
			let wrap = #"style="white-space:\#(mode)""#
			#expect(try paint("A<tspan>  </tspan>B", wrap).hasSamePixels(as: joined))
			#expect(try paint("A  B", wrap).hasSamePixels(as: preserve))
		}
		#expect(try paint("A<tspan>  </tspan>B", css).hasSamePixels(as: preserve))
		#expect(try paint(#"A<tspan display="none"> B </tspan>B"#).hasSamePixels(as: joined))
		let attr = #"white-space="pre""#
		let parsed = try #require(SVGParser().parse("<svg><text \(attr)>A  B</text></svg>"))
		guard case .text(let text) = parsed.elements.first else {
			Issue.record("Missing text")
			return
		}
		#expect(text.whiteSpace == .pre && text.spans.first?.text == "A  B")
		#expect(try paint("A  B", attr).hasSamePixels(as: normal))
		#expect(try paint("A  B", #"xml:space="preserve" style="white-space:normal""#).hasSamePixels(as: normal))
	}


	@Test(arguments: [1, 2]) func textCompositesGlyphCoverageAgainstTheActualPaint(scale: Int) throws {
		func paint(_ fill: String, _ prefix: String = "", _ style: String = "") throws -> RegressionImage {
			try RegressionImage(prefix + """
				<text x="5" y="42" font-size="24" fill="\(fill)" \(style)>SVGHi</text>
				""", scale: scale)
		}
		let dark = try paint("#000000")
		let light = try paint("#ffffff")
		let orange = try paint("#f97316")
		let backdrop = ##"<rect width="100" height="100" fill="#f8fafc"/>"##
		let layered = try paint("#f97316", backdrop)
		let semi = try paint("#f97316", backdrop, #"fill-opacity=".5""#)
		let faded = try paint("#f97316", backdrop, #"opacity=".75""#)
		var total = 0, darkInk = 0, lightInk = 0, misses = 0
		for y in 18 * scale ..< 46 * scale {
			for x in 3 * scale ..< 95 * scale {
				darkInk += Int(dark.devicePixel(x: x, y: y).alpha)
				lightInk += Int(light.devicePixel(x: x, y: y).alpha)
				let ink = orange.devicePixel(x: x, y: y)
				let mask = Int(ink.alpha)
				guard (1...254).contains(mask) else { continue }
				total += 1
				let full = 249 * (mask + 1) / 256
				let half = 125 * (mask + 1) / 256
				let opaque = full + 248 * (256 - mask) / 256
				let partial = half + 248 * (256 - 128 * (mask + 1) / 256) / 256
				let group = (full * 192 + 248 * (256 - mask * 192 / 255)) / 256
				if Int(ink.red) != full || Int(layered.devicePixel(x: x, y: y).red) != opaque ||
					Int(semi.devicePixel(x: x, y: y).red) != partial ||
					Int(faded.devicePixel(x: x, y: y).red) != group { misses += 1 }
			}
		}
		#expect(total > 30)
		#expect(misses == 0)
		#expect(lightInk > darkInk)
	}

	@Test(arguments: [1, 2]) func cssFontAdjustmentChangesTheInkButNotTheComputedEm(scale: Int) throws {
		func paint(_ setting: String, prefix: String = "") throws -> RegressionImage {
			try RegressionImage(prefix + """
				<text x="8" y="60" font-family="Arial" font-size="21" \(setting)>MiXeD</text>
				""", scale: scale)
		}
		let ordinary = try paint("")
		let adjusted = try paint(#"style="font-size-adjust:.8""#)
		let sheet = try paint(#"class="sample""#, prefix: "<style>.sample{font-size-adjust:ex-height .8}</style>")
		let parent = try RegressionImage("""
			<g style="font-size-adjust:.8"><text x="8" y="60" font-family="Arial" font-size="21">MiXeD</text></g>
			""", scale: scale)
		#expect(!ordinary.hasSamePixels(as: adjusted))
		#expect(sheet.hasSamePixels(as: adjusted))
		#expect(parent.hasSamePixels(as: adjusted))
		for declaration in ["none", "-1", "from-font", ".5px", "wrong .6"] {
			let unchanged = try paint("style=\"font-size-adjust:\(declaration)\"")
			#expect(unchanged.hasSamePixels(as: ordinary))
		}
		let reset = try paint(#"style="font-size-adjust:none""#, prefix: "<style>text{font-size-adjust:.8}</style>")
		let blank = try paint(#"style="font-size-adjust:0""#)
		let raw = try paint(#"font-size-adjust=".8""#)
		#expect(reset.hasSamePixels(as: ordinary))
		#expect(raw.hasSamePixels(as: ordinary))
		#expect(blank.hasSamePixels(as: try RegressionImage("", scale: scale)))
	}

	@Test(arguments: [1, 2]) func inlineLinkPaintsLikeASpanInsideAnUnbrokenLine(scale: Int) throws {
		let linked = """
			<text x="5" y="50" font-size="20">A<a id="one" href="#one" fill="red">B<tspan font-size="12">C</tspan>D</a>E</text>
			"""
		let plain = linked.replacingOccurrences(of: "<a ", with: "<tspan ").replacingOccurrences(of: "</a>", with: "</tspan>")
		let painted = try RegressionImage(linked, scale: scale)
		#expect(try painted.hasSamePixels(as: RegressionImage(plain, scale: scale)))
		#expect(try !painted.hasSamePixels(as: RegressionImage(plain.replacingOccurrences(of: "red", with: "black"), scale: scale)))
	}

	@Test(arguments: [1, 2]) func textDecorationUsesTheOriginatingPaintAndTheChildFont(scale: Int) throws {
		func paint(_ body: String, _ line: String = "underline") throws -> RegressionImage {
			try RegressionImage("""
				<text x="10" y="46" font-family="Arial" font-size="16" text-decoration="\(line)">\(body)</text>
				""", scale: scale)
		}
		let child = try paint(#"A<tspan fill="red">B</tspan>C"#)
		let removed = try paint(#"A<tspan fill="red" text-decoration="none">B</tspan>C"#)
		let unpainted = try paint(#"A<tspan fill="none">B</tspan>C"#)
		#expect(child[25, 47].alpha == 255 && child[25, 47].red == 0)
		#expect(child.hasSamePixels(as: removed))
		#expect(unpainted[25, 47].alpha == 255 && unpainted[25, 47].red == 0)
		let over = try paint("ABC", "overline")
		let through = try paint("ABC", "line-through")
		#expect(over[10, 31].alpha == 255 && over[10, 30].alpha == 0)
		#expect(through[10, 41].alpha == 255)
		let separate = try paint(#"<tspan x="10 70">BB</tspan>"#)
		#expect(separate[15, 47].alpha == 255 && separate[75, 47].alpha == 255)
		#expect(separate[40, 47].alpha == 0)
		let small = try paint(#"A<tspan font-size="12" fill="red">B</tspan>C"#)
		#expect(small[24, 48].alpha < child[24, 48].alpha)
	}

	@Test func kernDirectoryRequiresACompleteFeatureRecord() {
		let header: [UInt8] = [0, 1, 0, 0, 0, 0, 0, 10, 0, 0, 0, 2]
		let entry = Array("mark".utf8) + [0, 14] + Array("kern".utf8) + [0, 20]
		let table = Data(header + entry)
		#expect(SVGFontTracking.hasKernFeature(table))
		for size in 0..<table.count {
			#expect(!SVGFontTracking.hasKernFeature(table.prefix(size)))
		}
		let missing = Data(header + Array("mark".utf8) + [0, 14] + Array("mkmk".utf8) + [0, 20])
		#expect(!SVGFontTracking.hasKernFeature(missing))
		var invalid = table
		invalid[6] = 255
		#expect(!SVGFontTracking.hasKernFeature(invalid))
	}

	@Test func rotatedLettersShareLegacyKerningBeforeRounding() throws {
		let doc = try #require(SVGParser().parse("""
			<svg><text font-size="16" font-family="Times New Roman" x="10" y="46" rotate="0 20 -15">AVA</text></svg>
			"""))
		guard case .text(let text) = doc.elements.first else {
			Issue.record("Missing letters")
			return
		}
		let span = try #require(text.spans.first)
		let shape = SVGTextShaping(span, data: text)
		try #require(shape.glyphs.count == 3)
		let widths = shape.glyphs.map(\.width)
		#expect(widths[0] == widths[2])
		#expect(widths[0] > widths[1])
		#expect(widths.allSatisfy { ($0 * 64).rounded() == $0 * 64 })
	}

	@Test func adjustedFontUsesTheSelectedFacesMetrics() throws {
		for (metric, expected) in [(".5", 20.24), ("cap-height .7", 20.52), ("ch-width .5", 18.87),
								   ("ic-width .8", 16.8), ("ic-height 1.2", 25.2)] {
			let doc = try #require(SVGParser().parse("""
				<svg><text font-family="Arial" font-size="21" style="font-size-adjust:\(metric)">ABC</text></svg>
				"""))
			guard case .text(let text) = doc.elements.first else {
				Issue.record("Missing adjusted text")
				continue
			}
			let span = try #require(text.spans.first)
			let shape = SVGTextShaping(span, data: text)
			#expect(text.fontSize == 21)
			#expect(abs(CTFontGetSize(shape.font) - expected) < 0.001)
		}
	}

	@Test(arguments: [1, 2]) func uprightAndSidewaysCharactersRespectVerticalAdvances(scale: Int) throws {
		func paint(_ setting: String) throws -> RegressionImage {
			try RegressionImage("""
				<g style="writing-mode:vertical-rl; text-orientation:\(setting); font-family:Arial; font-size:21px">
					<text x="50" y="6">ABc</text>
				</g>
				""", scale: scale)
		}
		let ordinary = try paint("mixed")
		let upright = try paint("upright")
		let sideways = try paint("sideways")
		#expect(!upright.hasSamePixels(as: ordinary))
		#expect(!sideways.hasSamePixels(as: ordinary))
		#expect(!upright.hasSamePixels(as: sideways))
		let later = 57..<76
		#expect(later.contains { y in (40..<62).contains { x in upright[x, y].alpha > 100 } })
		#expect(!later.contains { y in (40..<62).contains { x in sideways[x, y].alpha > 0 } })
	}

	@Test func mixedWritingModeKeepsIdeographsUprightAndLatinSideways() throws {
		let doc = try #require(SVGParser().parse("""
			<svg><text x="50" y="6" writing-mode="vertical-rl" font-family="Arial" font-size="21">字A</text></svg>
			"""))
		guard case .text(let text) = doc.elements.first else {
			Issue.record("Missing vertical run")
			return
		}
		let layout = SVGTextLayout(text, document: doc)
		let glyphs = try #require(layout.runs.first?.glyphs)
		try #require(glyphs.count == 2)
		#expect(glyphs[0].matrix.a == 1)
		#expect(glyphs[1].matrix.b == 1)
		#expect(abs(glyphs[1].matrix.ty - 27) < 0.01)
	}

	@Test func trackingUsesSignedSizesAndRejectsTruncatedTables() throws {
		// Two sizes, 10 and 30 points, with shifts of +20 and -10 units.
		let table = Data([0,1,0,0, 0,0, 0,12, 0,0, 0,0,
						  0,1,0,2, 0,0,0,28, 0,1,0,0, 0,0,0,36,
						  0,10,0,0, 0,30,0,0, 0,20,255,246])
		#expect(SVGFontTracking.adjustment(table, size: 6) == 20)
		#expect(SVGFontTracking.adjustment(table, size: 20) == 5)
		#expect(SVGFontTracking.adjustment(table, size: 44) == -10)
		for count in 0..<table.count {
			#expect(SVGFontTracking.adjustment(table.prefix(count), size: 20) == nil)
		}
		var invalid = table
		invalid[18] = 255
		#expect(SVGFontTracking.adjustment(invalid, size: 20) == nil)
	}

	@Test(arguments: [1, 2]) func rootMiddleBaselineAlignsTheSameRun(scale: Int) throws {
		let text = #"<text x="50" y="40" text-anchor="middle" font-size="20" dominant-baseline="middle">base</text>"#
		let aligned = text.replacingOccurrences(of: "dominant-baseline", with: "alignment-baseline")
		let reference = try RegressionImage(text, scale: scale)
		let image = try RegressionImage(aligned, scale: scale)
		#expect(image.hasSamePixels(as: reference))
	}

	private func ink(_ body: String, _ scale: Int, x: Range<Int> = 0..<100,
					 y: Range<Int> = 0..<100) throws -> CGRect {
		let image = try RegressionImage(body, scale: scale)
		var bounds = CGRect.null
		for row in y {
			for column in x where image[column, row].alpha > 8 {
				bounds = bounds.union(CGRect(x: column, y: row, width: 1, height: 1))
			}
		}
		return bounds
	}

	@Test(arguments: [1, 2]) func textFollowsInlineAndReferencedPaths(scale: Int) throws {
		let moved = try ink("""
			<defs><path id="line" d="M10 60H90"/></defs>
			<text font-size="18"><textPath href="#line" startOffset="50%">AB</textPath></text>
			""", scale)
		#expect((48...52).contains(moved.minX))
		#expect((58...61).contains(moved.maxY))
		let down = try ink("""
			<text font-size="18"><textPath path="M50 10V90" startOffset="20">AB</textPath></text>
			""", scale)
		#expect((28...32).contains(down.minY))
		#expect(down.height > down.width && down.minX >= 48)
		let outside = try ink("""
			<text font-size="18"><textPath path="M15 50H75" startOffset="110%">AB</textPath></text>
			""", scale)
		#expect(outside.isNull)
	}

	@Test(arguments: [1, 2]) func pathLengthScalesNumbersButNotPercentages(scale: Int) throws {
		func paint(_ p: String, _ d: String) throws -> RegressionImage {
			try RegressionImage("""
				<defs><path id="curve" d="M4 70Q50 -12 96 70" \(p)/></defs>
				<text font-size="16"><textPath href="#curve" startOffset="\(d)">Swift</textPath></text>
				""", scale: scale)
		}
		let ordinary = try paint("", "30")
		let short = try paint(#"pathLength="50""#, "30")
		let long = try paint(#"pathLength="200""#, "30")
		let sixty = try paint("", "60%")
		let fifteen = try paint("", "15%")
		let relative = try paint(#"pathLength="50""#, "15%")
		#expect(!ordinary.hasSamePixels(as: short))
		#expect(short.hasSamePixels(as: sixty))
		#expect(long.hasSamePixels(as: fifteen))
		#expect(relative.hasSamePixels(as: fifteen))
	}

	@Test(arguments: [1, 2]) func rightSideMatchesTheReversedCurve(scale: Int) throws {
		func paint(_ path: String, side: String) throws -> RegressionImage {
			try RegressionImage("""
				<text font-size="16"><textPath path="\(path)" startOffset="30%" side="\(side)">Swift</textPath></text>
				""", scale: scale)
		}
		let left = try paint("M4 60Q50 2 96 60", side: "left")
		let right = try paint("M4 60Q50 2 96 60", side: "right")
		let reversed = try paint("M96 60Q50 2 4 60", side: "left")
		#expect(!left.hasSamePixels(as: right))
		#expect(right.hasSamePixels(as: reversed))
	}

	@Test(arguments: [1, 2]) func textPathMethodsAndSpacingChangeCurvesOnly(scale: Int) throws {
		func paint(_ p: String, _ setting: String) throws -> RegressionImage {
			try RegressionImage("""
				<text font-family="Arial" font-size="24" text-anchor="middle">
					<textPath path="\(p)" startOffset="50%" \(setting)>HH</textPath>
				</text>
				""", scale: scale)
		}
		for path in ["M4 50H96", "M4 70Q50 -12 96 70"] {
			let regular = try paint(path, "")
			let stretched = try paint(path, #"method="stretch""#)
			let exact = try paint(path, #"method="align" spacing="exact""#)
			let adjusted = try paint(path, #"spacing="auto""#)
			#expect(regular.hasSamePixels(as: exact))
			#expect(stretched.hasSamePixels(as: exact) == path.contains("H"))
			#expect(adjusted.hasSamePixels(as: exact) == path.contains("H"))
			let blank = try RegressionImage("", scale: scale)
			#expect(!blank.hasSamePixels(as: stretched))
			#expect(!blank.hasSamePixels(as: adjusted))
		}
	}

	@Test func stretchFollowsNormalsAndAutomaticSpacingPreservesTheMidline() throws {
		let doc = try #require(SVGParser().parse("<svg/>"))
		let textPath = SVGTextPathData(path: "M0 50Q50 -50 100 50", attributes: SVGPaintAttributes())
		let curve = try #require(SVGTextPathGeometry(textPath, document: doc))
		let mid = curve.length / 2
		let top = curve.project(CGPoint(x: mid, y: -10))
		#expect(abs(top.x - 50) < 0.001)
		#expect(abs(top.y + 10) < 0.001)
		let frame = CGPath(rect: CGRect(x: mid - 12, y: -10, width: 24, height: 10), transform: nil)
		var remaining = 2048
		let warped = try #require(curve.stretch(frame, transform: .identity, remaining: &remaining))
		#expect(warped.contains(CGPoint(x: 50, y: -9.5)))
		#expect(!warped.contains(CGPoint(x: 60, y: -9.5)))
		#expect(warped.contains(CGPoint(x: 60, y: -5)))
		#expect(warped.boundingBoxOfPath.width > 24)
		var insufficient = 2
		#expect(curve.stretch(frame, transform: .identity, remaining: &insufficient) == nil)
		#expect(insufficient == 0)
		let advance = curve.opticalAdvance(from: mid, distance: 12, offset: -10)
		let next = curve.project(CGPoint(x: mid + advance, y: -10))
		#expect(advance < 12)
		#expect(abs(hypot(next.x - top.x, next.y - top.y) - 12) < 0.01)
	}

	@Test(arguments: [1, 2]) func perCharacterPositionsAndRotation(scale: Int) throws {
		let body = #"<text x="10 60" y="30 65" rotate="0 90" font-size="20">HH</text>"#
		let first = try ink(body, scale, x: 0..<50)
		let second = try ink(body, scale, x: 50..<100)
		#expect((28...31).contains(first.maxY))
		#expect((64...68).contains(second.minY))
		#expect((59...61).contains(second.minX))
	}

	@Test(arguments: [1, 2]) func anchorsMeasurePositionedChunksAndRelativeOffsets(scale: Int) throws {
		func paint(_ setting: String, _ body: String, _ anchor: String) throws -> RegressionImage {
			try RegressionImage("""
				<text y="50" font-size="16" text-anchor="\(anchor)" \(setting)>\(body)</text>
				""", scale: scale)
		}
		for anchor in ["middle", "end"] {
			let list = try paint(#"x="20 50 80""#, "ABC", anchor)
			let split = try paint("", #"<tspan x="20">A</tspan><tspan x="50">B</tspan><tspan x="80">C</tspan>"#, anchor)
			#expect(list.hasSamePixels(as: split))
			let adjustment = anchor == "middle" ? 5 : 10
			let withOffset = try paint(#"x="55""#, #"A<tspan dx="10">B</tspan>C"#, anchor)
			let withoutOffset = try paint("x=\"\(55 - adjustment)\"", #"A<tspan>B</tspan>C"#, anchor)
			let expectedStart = anchor == "middle" ? 33 : 12
			let span = expectedStart..<(expectedStart + 11)
			var expectedInk = 0
			var changed = 0
			for y in 28..<54 {
				for x in span {
					if withOffset[x, y].alpha != withoutOffset[x, y].alpha { changed += 1 }
					if withoutOffset[x, y].alpha != 0 { expectedInk += 1 }
				}
			}
			#expect(expectedInk > 0 && changed == 0)
		}
		let first = try paint(#"x="45" dx="3 5 -42""#, "ABC", "start")
		let extent = try ink(#"<text x="45" y="50" dx="3 5 -42" font-size="16">ABC</text>"#, scale)
		#expect((46...51).contains(extent.minX))
		#expect(try !first.hasSamePixels(as: paint(#"x="45""#, "ABC", "start")))
	}

	@Test(arguments: [1, 2]) func rightToLeftChunksAndOffsetsRetainLogicalOrder(scale: Int) throws {
		func paint(_ body: String, _ setting: String) throws -> RegressionImage {
			try RegressionImage("""
				<text font-size="16" direction="rtl" text-anchor="end" \(setting)>\(body)</text>
				""", scale: scale)
		}
		let positioned = #"x="20 50 80" y="46""#
		for value in ["WiM", "אבג"] {
			let split = zip(value, [20, 50, 80]).map { #"<tspan x="\#($1)">\#($0)</tspan>"# }.joined()
			let list = try paint(value, positioned)
			#expect(try list.hasSamePixels(as: paint(split, #"y="46""#)))
		}
		let source = try #require(SVGParser().parse("""
			<svg><text font-size="16" direction="rtl" text-anchor="end" x="65" y="24 50 75">ABC</text></svg>
			"""))
		guard case .text(let text) = source.elements.first else {
			Issue.record("Missing RTL text")
			return
		}
		let runs = SVGTextLayout(text, document: source).runs
		let points = runs.flatMap(\.glyphs).map { CGPoint(x: $0.matrix.tx, y: $0.matrix.ty) }
		#expect(points.map(\.y) == [24, 50, 75])
		#expect(points.first?.x == 65)
		#expect(zip(points, points.dropFirst()).allSatisfy { $0.x > $1.x })
		let hebrew = try paint("אבג", #"x="45" y="25" dy="0 22 22""#)
		let sameGlyphs = try paint("אבג", #"x="45" y="25" dy="44 -22 -22""#)
		#expect(!hebrew.hasSamePixels(as: sameGlyphs))
	}

	@Test(arguments: [1, 2]) func anchorsRespectCSSAndReadingDirection(scale: Int) throws {
		for anchor in [#"style="text-anchor:end""#, #"direction="rtl""#] {
			let result = try ink("<text x=\"80\" y=\"60\" font-size=\"24\" \(anchor)>Ab</text>", scale)
			#expect(result.width > 20 && result.maxX <= 81)
		}
	}

	@Test(arguments: [1, 2]) func baselineShiftsAndMiddleAlignment(scale: Int) throws {
		let regular = try ink(#"<text x="15" y="50" font-size="20">Hi</text>"#, scale)
		let up = try ink(#"<text x="15" y="50" font-size="20"><tspan baseline-shift="10">Hi</tspan></text>"#, scale)
		let down = try ink(#"<text x="15" y="50" font-size="20" dominant-baseline="middle">Hi</text>"#, scale)
		#expect(up.minY == regular.minY - 10)
		#expect((3...6).contains(down.minY - regular.minY))
	}

	@Test(arguments: [1, 2]) func letterAndWordSpacingHaveSeparateAdvances(scale: Int) throws {
		func width(_ attr: String) throws -> Double {
			try ink("<text x=\"10\" y=\"55\" font-size=\"18\" \(attr)>A B</text>", scale).width
		}
		let ordinary = try width("")
		#expect(try width(#"letter-spacing="6""#) == ordinary + 12)
		#expect(try width(#"word-spacing="8""#) == ordinary + 8)
		#expect(try width(#"textLength="75""#) > 71)
		#expect(try width(#"textLength="75" lengthAdjust="spacingAndGlyphs""#) > 68)
	}

	@Test(arguments: [1, 2]) func verticalTextAndInheritedFonts(scale: Int) throws {
		let vertical = try ink("""
			<g style="font-family:Arial; font-size:26px"><text x="50" y="15" writing-mode="vertical-rl">ABC</text></g>
			""", scale)
		#expect(vertical.height > 43)
		#expect(vertical.width < 27)
		#expect((43...57).contains(vertical.midX))
	}

	@Test func whitespaceBetweenRunsAndInheritedPaint() throws {
		let text = #"<text x="2" y="55" font-size="20" fill="red">A <tspan>B</tspan> C</text>"#
		let plain = try ink(#"<text x="2" y="55" font-size="20">A B C</text>"#, 1)
		let split = try ink(text, 1)
		#expect(abs(plain.width - split.width) < 2)
		let image = try RegressionImage(text, scale: 1)
		#expect((22..<32).contains { x in (40..<55).contains { image[x, $0].red > 100 } })
	}
}
