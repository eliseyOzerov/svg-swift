import Testing
@testable import SwiftSVG

@MainActor struct SVGSolidPaintingTests {
	private let base = ##"<rect width="100" height="100" fill="#f8fafc"/>"##

	@Test(arguments: [1, 2]) func clippedCapsUseTheUncroppedStrokeExtent(scale: Int) throws {
		func paint(_ ends: String) throws -> RegressionImage {
			try RegressionImage(base + """
				<path d="M\(ends)" fill="none" stroke="#111827" stroke-width="14" stroke-linecap="round"/>
				""", scale: scale)
		}
		let clipped = try paint("-4 40 H76")
		let otherEnd = try paint("24 40 H114")
		let whole = try paint("24 40 H76")
		if scale == 1 {
			#expect(clipped.devicePixel(x: 79, y: 34) == .init(red: 41, green: 47, blue: 61, alpha: 255))
			#expect(whole.devicePixel(x: 79, y: 34) == .init(red: 40, green: 46, blue: 60, alpha: 255))
		} else {
			#expect(otherEnd.devicePixel(x: 38, y: 69) == .init(red: 168, green: 173, blue: 179, alpha: 255))
			#expect(whole.devicePixel(x: 38, y: 69) == .init(red: 169, green: 173, blue: 179, alpha: 255))
		}
	}

	@Test func shortContoursBoundCoverageAndJoinAdjacentDashes() throws {
		let rounded = try RegressionImage("""
			<rect x="28" y="26" width="28" height="28" rx="7" stroke="black" stroke-width="4" fill="none"/>
			""", scale: 1)
		#expect(rounded.devicePixel(x: 26, y: 32).alpha == 238)
		let dashed = try RegressionImage("""
			<path d="M75 40H159" fill="none" stroke="black" stroke-width="8"
				stroke-linecap="round" stroke-dasharray="10 8"/>
			""", scale: 1)
		#expect(dashed.devicePixel(x: 89, y: 37).alpha == 75)
	}

	@Test func cappedSegmentsKeepTheirNormalsAndSubpixelExtent() throws {
		let corner = try RegressionImage("""
			<rect width="100" height="100" fill="#e5e7eb"/>
			<path d="M44 42L56 30L74 48" fill="none" stroke="#111827" stroke-width="6"
				stroke-linecap="round" stroke-linejoin="round"/>
			""", scale: 2)
		#expect(corner.devicePixel(x: 153, y: 96) == .init(red: 38, green: 44, blue: 58, alpha: 255))
		#expect(corner.devicePixel(x: 153, y: 98) == .init(red: 170, green: 173, blue: 180, alpha: 255))
		let dashed = try RegressionImage("""
			<path d="M75 40H159" fill="none" stroke="black" stroke-width="8"
				stroke-linecap="round" stroke-dasharray="10 8"/>
			""", scale: 2)
		#expect(dashed.devicePixel(x: 179, y: 76).alpha == 253)
		#expect(dashed.devicePixel(x: 178, y: 82).alpha == 135)
	}

	@Test func clippedConcentricEdgesRetainTheirInsertionOrder() throws {
		let image = try RegressionImage(base + """
			<circle cx="99" cy="40" r="16" stroke="#111827" fill="#e5e7eb" stroke-width="4"/>
			""", scale: 2)
		#expect(image.devicePixel(x: 195, y: 52) == .init(red: 180, green: 183, blue: 189, alpha: 255))
		#expect(image.devicePixel(x: 194, y: 52) == .init(red: 161, green: 164, blue: 172, alpha: 255))
	}

	private func arrows(_ path: String, _ marker: String, scale: Int,
						orient: String = "auto") throws -> RegressionImage {
		try RegressionImage(base + """
			<defs><marker id="m" orient="\(orient)" markerUnits="userSpaceOnUse" refX="10" refY="10"
				markerWidth="20" markerHeight="20"><path d="M10 7L19 10L10 13Z" fill="#f43f5e"/></marker></defs>
			<path d="\(path)" fill="none" stroke="none" marker-\(marker)="url(#m)"/>
			""", scale: scale)
	}

	@Test(arguments: [1, 2]) func markerPositionUsesTheOriginalPathVertices(scale: Int) throws {
		let split = "M18 20H44 M56 60H85"
		let start = try arrows(split, "start", scale: scale)
		let middle = try arrows(split, "mid", scale: scale)
		let end = try arrows(split, "end", scale: scale)
		#expect(start[21, 20].green == 63)
		#expect(start[59, 60].green == 250)
		#expect(middle[47, 20].green == 63)
		#expect(middle[59, 60].green == 63)
		#expect(end[47, 20].green == 250)
		#expect(end[88, 60].green == 63)
		let arc = try arrows("M18 50A32 32 0 0 1 82 50", "mid", scale: scale)
		let empty = try RegressionImage(base, scale: scale)
		#expect(arc.hasSamePixels(as: empty))
	}

	@Test(arguments: [1, 2]) func markerTangentsFollowTheIncidentSegments(scale: Int) throws {
		let closed = "M18 18H62V48H18Z"
		let start = try arrows(closed, "start", scale: scale)
		let end = try arrows(closed, "end", scale: scale)
		let atCorner = try arrows(closed, "start", scale: scale, orient: "-45")
		#expect(start.hasSamePixels(as: atCorner))
		#expect(end.hasSamePixels(as: start))
		let turn = try arrows("M22 30H72H22", "mid", scale: scale)
		let backwards = try arrows("M22 30H72H22", "mid", scale: scale, orient: "-90")
		#expect(turn.hasSamePixels(as: backwards))
		let degenerate = try arrows("M22 30C22 30 88 30 88 58", "start", scale: scale)
		let straight = try arrows("M22 30H72", "start", scale: scale)
		#expect(degenerate.hasSamePixels(as: straight))
		let zero = try arrows("M22 30H22", "start", scale: scale)
		#expect(zero.hasSamePixels(as: straight))
	}

	@Test(arguments: [1, 2]) func rotatedOvalUsesTheOriginalControlsAndTransformPrecision(scale: Int) throws {
		let image = try RegressionImage(base + """
			<circle cx="5" cy="5" r="4" fill="#111827"
				transform="translate(22 30) rotate(59.688786773318384) scale(1.4) translate(-5 -5)"/>
			<circle cx="5" cy="5" r="16" fill="#111827"
				transform="translate(85.32 88.62) rotate(5) scale(1.4) translate(-5 -5)"/>
			""", scale: scale)
		if scale == 1 {
			#expect(image.devicePixel(x: 27, y: 27).red == 220)
			#expect(image.devicePixel(x: 65, y: 78).red == 88)
		} else {
			#expect(image.devicePixel(x: 34, y: 53).red == 195)
			#expect(image.devicePixel(x: 188, y: 135).red == 229)
		}
	}

	@Test(arguments: [1, 2]) func markerOverflowUsesTheRotatedViewport(scale: Int) throws {
		func paint(_ overflow: String, path: String, grouped: Bool = false) throws -> RegressionImage {
			let circle = #"<circle cx="6" cy="6" r="10" fill="red"/>"#
			return try RegressionImage("""
				<defs><marker id="m" \(overflow) markerUnits="userSpaceOnUse" markerWidth="12" markerHeight="12"
					refX="6" refY="6" orient="auto">\(grouped ? "<g>\(circle)</g>" : circle)</marker></defs>
				<path d="\(path)" stroke="black" stroke-width="4" marker-end="url(#m)"/>
				""", scale: scale)
		}
		let clipped = try paint("", path: "M24 50L66 74")
		let hidden = try paint(#"overflow="hidden""#, path: "M24 50L66 74")
		#expect(clipped.hasSamePixels(as: hidden))
		var opaque = 0, partial = 0
		for y in 62 * scale..<86 * scale {
			for x in 54 * scale..<78 * scale {
				switch clipped.devicePixel(x: x, y: y).red {
				case 255: opaque += 1
				case 0: break
				default: partial += 1
				}
			}
		}
		#expect(opaque == 145 * scale * scale)
		#expect(partial == 0)
		let horizontal = "M24 50H70"
		for grouped in [false, true] {
			let limited = try paint("", path: horizontal, grouped: grouped)
			let visible = try paint(#"overflow="visible""#, path: horizontal, grouped: grouped)
			let css = try paint(#"style="overflow:visible""#, path: horizontal, grouped: grouped)
			#expect(limited[70, 42].alpha == 0)
			#expect(visible[70, 42].red == 255)
			#expect(visible.hasSamePixels(as: css))
		}
	}

	@Test(arguments: [1, 2]) func markerPaintUsesTheStrokeAndItsBackdrop(scale: Int) throws {
		let marked = try RegressionImage(base + """
			<defs><marker id="dot" markerUnits="userSpaceOnUse" viewBox="0 0 10 10"
				refX="5" refY="5" markerWidth="14" markerHeight="14">
				<circle cx="5" cy="5" r="4" fill="context-stroke"/>
			</marker></defs>
			<path d="M18 50H82" fill="none" stroke="#111827" stroke-width="7" marker-end="url(#dot)"/>
			""", scale: scale)
		let explicit = try RegressionImage(base + """
			<path d="M18 50H82" fill="none" stroke="#111827" stroke-width="7"/>
			<circle transform="translate(75 43) scale(1.4)" cx="5" cy="5" r="4" fill="#111827"/>
			""", scale: scale)
		#expect(marked.hasSamePixels(as: explicit))
		#expect(marked.devicePixel(x: scale == 1 ? 80 : 162, y: 44 * scale) == (scale == 1
			? .init(red: 212, green: 214, blue: 219, alpha: 255)
			: .init(red: 227, green: 230, blue: 233, alpha: 255)))
	}

	@Test(arguments: [1, 2]) func fractionalViewportAndRectangleClipHaveTheSameCoverage(scale: Int) throws {
		let backdrop = #"<rect width="100" height="100" fill="blue"/>"#
		let frame = #"x="41" y="28.8" width="36" height="28""#
		let body = #"<rect x="-20" y="-20" width="100" height="100"/>"#
		let viewport = try RegressionImage(backdrop + """
			<svg \(frame) viewBox="0 0 40 20" preserveAspectRatio="none">\(body)</svg>
			""", scale: scale)
		let group = try RegressionImage(backdrop + """
			<defs><clipPath id="crop"><rect \(frame)/></clipPath></defs>
			<g clip-path="url(#crop)"><g transform="translate(41 28.8) scale(.9 1.4)">\(body)</g></g>
			""", scale: scale)
		#expect(viewport.hasSamePixels(as: group))
		#expect(viewport.devicePixel(x: 41 * scale, y: scale == 1 ? 28 : 57).blue == (scale == 1 ? 191 : 127))
		#expect(viewport[46, 35].blue == 0)
		#expect(viewport[40, 35].blue == 255)
	}

	@Test(arguments: [1, 2]) func nestedViewportRetainsBackdropAndClipsOnlyItsOwnChildren(scale: Int) throws {
		let image = try RegressionImage(base + """
			<svg x="14" y="12" width="72" height="56" viewBox="0 0 80 40" preserveAspectRatio="none">
				<rect width="80" height="40" fill="#e5e7eb"/>
				<circle cx="40" cy="20" r="15" fill="#111827"/>
			</svg>
			<svg x="14" y="75" width="72" height="20" viewBox="0 0 80 40" preserveAspectRatio="xMidYMid slice">
				<rect width="80" height="40" fill="blue"/>
				<path d="M-20 0L45 40L80 15L100 40" fill="red"/>
			</svg>
			<rect y="80" width="6" height="4" fill="lime"/>
			""", scale: scale)
		#expect(image.devicePixel(x: scale == 1 ? 48 : 94, y: 19 * scale) == (scale == 1
			? .init(red: 76, green: 81, blue: 94, alpha: 255)
			: .init(red: 201, green: 204, blue: 209, alpha: 255)))
		#expect(image[13, 84] == image[1, 1])
		#expect(image[45, 74] == image[1, 1])
		#expect(image[45, 95] == image[1, 1])
		#expect(image[45, 80].blue == 255)
		#expect(image[3, 82].green == 255)
	}

	@Test(arguments: [1, 2]) func clipKeepsVerticalEdgePrecisionAndQuadraticExtrema(scale: Int) throws {
		let rect = try RegressionImage("""
			<defs><clipPath id="cut"><rect x="27.2" y="27.6" width="54.7" height="48.3"/></clipPath></defs>
			<rect x="18" y="18" width="64" height="64" clip-path="url(#cut)"/>
			""", scale: scale)
		let y = scale == 1 ? 27 : 55
		#expect(rect.devicePixel(x: 27 * scale, y: y).alpha == (scale == 1 ? 102 : 115))
		#expect(rect.devicePixel(x: 27 * scale, y: y + 1).alpha == (scale == 1 ? 204 : 153))
		let curve = #"<path d="M25 67Q50 2 75 67Z"/>"#
		let direct = try RegressionImage(curve, scale: scale)
		let clipped = try RegressionImage("""
			<defs><clipPath id="cut">\(curve)</clipPath></defs>
			<rect width="100" height="100" clip-path="url(#cut)"/>
			""", scale: scale)
		#expect(direct.hasSamePixels(as: clipped))
		#expect(direct.devicePixel(x: 49 * scale, y: y + 7 * scale).alpha == (scale == 1 ? 108 : 225))
	}

	@Test(arguments: [1, 2]) func clipCoverageAndMaskLuminanceUseDistinctCompositing(scale: Int) throws {
		func paint(_ tag: String, _ shape: String, _ color: String = "#111827") throws -> RegressionImage {
			let property = tag == "clipPath" ? "clip-path" : "mask"
			return try RegressionImage(base + """
				<defs><\(tag) id="cut">\(shape)</\(tag)></defs>
				<rect x="18" y="18" width="64" height="64" fill="\(color)" \(property)="url(#cut)"/>
				""", scale: scale)
		}
		let diamond = #"<path d="M20 50L50 22L80 50L50 78Z" fill="white"/>"#
		let circle = #"<circle cx="50" cy="50" r="26" fill="white"/>"#
		let inverse = #"<rect width="100" height="100" fill="white"/><circle cx="50" cy="50" r="26"/>"#
		let clip = try paint("clipPath", diamond)
		let mask = try paint("mask", diamond)
		let round = try paint("mask", circle, "#ec4899")
		let hole = try paint("mask", inverse)
		if scale == 1 {
			#expect(clip.devicePixel(x: 70, y: 40) == .init(red: 233, green: 235, blue: 238, alpha: 255))
			#expect(mask.devicePixel(x: 70, y: 41) == .init(red: 58, green: 64, blue: 76, alpha: 255))
			#expect(round.devicePixel(x: 70, y: 33) == .init(red: 247, green: 231, blue: 241, alpha: 255))
			#expect(hole.devicePixel(x: 71, y: 34) == .init(red: 25, green: 32, blue: 47, alpha: 255))
		} else {
			#expect(clip.devicePixel(x: 60, y: 81) == .init(red: 31, green: 38, blue: 52, alpha: 255))
			#expect(mask.devicePixel(x: 60, y: 81) == .init(red: 32, green: 38, blue: 53, alpha: 255))
			#expect(round.devicePixel(x: 144, y: 73) == .init(red: 240, green: 132, blue: 187, alpha: 255))
			#expect(hole.devicePixel(x: 145, y: 75) == .init(red: 202, green: 206, blue: 211, alpha: 255))
		}
		#expect(hole[50, 50] == clip[2, 2])
	}

	@Test(arguments: [1, 2]) func roundEndedLineMatchesItsCapsule(scale: Int) throws {
		for width in [3.0, 3.5, 8, 14] {
			let line = try RegressionImage(base + """
				<path d="M20 50H80" stroke="#111827" stroke-width="\(width)" stroke-linecap="round"/>
				""", scale: scale)
			let capsule = try RegressionImage(base + """
				<rect x="\(20-width/2)" y="\(50-width/2)" width="\(60+width)" height="\(width)" rx="\(width/2)" fill="#111827"/>
				""", scale: scale)
			#expect(line.hasSamePixels(as: capsule))
		}
	}

	@Test(arguments: [1, 2]) func roundedStrokesFollowTheOffsetCurve(scale: Int) throws {
		func row(_ geometry: String, x: Int, y: Int) throws -> [UInt8] {
			let image = try RegressionImage(geometry + #" fill="none" stroke="black" stroke-width="4"/>"#, scale: scale)
			#expect(image[50, 50].alpha == 0)
			return (0..<5).map { image.devicePixel(x: x * scale + $0, y: y * scale).alpha }
		}
		let circle = try row(#"<circle cx="50" cy="50" r="24""#, x: 44, y: 24)
		let ellipse = try row(#"<ellipse cx="50" cy="50" rx="34" ry="20""#, x: 40, y: 28)
		let rect = try row(#"<rect x="12" y="28" width="76" height="44" rx="16""#, x: 23, y: 26)
		#expect(circle == (scale == 1 ? [104, 146, 170, 195, 220] : [0, 0, 34, 72, 109]))
		#expect(ellipse == (scale == 1 ? [33, 72, 111, 139, 157] : [0, 0, 0, 0, 9]))
		#expect(rect == (scale == 1 ? [121, 189, 212, 230, 255] : [0, 0, 41, 83, 110]))
	}

	@Test func innerFrameUsesComplementaryCoverageAtTrailingEdges() throws {
		let image = try RegressionImage("""
			<rect x="22" y="22" width="55" height="42" stroke-width="3" stroke="#111827" fill="none"/>
			""", scale: 1)
		#expect(image[20, 20].alpha == 64)
		#expect(image[23, 23].alpha == 192)
		#expect(image[24, 23].alpha == 128)
		#expect(image[75, 23].alpha == 191)
		#expect(image[75, 24].alpha == 127)
		#expect(image[74, 24].alpha == 0)
	}

	@Test func conicEndpointIsProjectedBeforeTheFinalGridSnap() throws {
		let image = try RegressionImage("""
			<ellipse cx="60" cy="40" rx="34" ry="20" stroke-width="4" stroke="black" fill="none"/>
			""", scale: 1)
		#expect(image[24, 40].alpha == 241)
		#expect(image[28, 40].alpha == 12)
		#expect(image[26, 31].alpha == 45)
	}

	@Test(arguments: [1, 2]) func symbolOpacityAppliesToTheCombinedInstance(scale: Int) throws {
		let parts = """
			<rect x="10" y="10" width="50" height="50" fill="red"/>
			<rect x="35" y="10" width="50" height="50" fill="blue"/>
			"""
		let symbol = try RegressionImage("""
			<defs><symbol id="pair" viewBox="0 0 100 100">\(parts)</symbol></defs>
			<use href="#pair" width="100" height="100" opacity=".5"/>
			""", scale: scale)
		#expect(symbol[45, 40] == symbol[75, 40])
		#expect(symbol[45, 40].red == 0)
		#expect(symbol[45, 40].alpha == 128)
		#expect(symbol[25, 40].red == 128)
	}

	@Test(arguments: [1, 2]) func opacityIsQuantizedBeforeCompositing(scale: Int) throws {
		let image = try RegressionImage(base + """
			<circle cx="48" cy="40" r="26" fill="#ef4444" fill-opacity=".7"/>
			""", scale: scale)
		#expect(image[48, 40] == .init(red: 242, green: 123, blue: 123, alpha: 255))
		#expect(image.devicePixel(x: 40 * scale, y: 15 * scale) == (scale == 1
			? .init(red: 244, green: 155, blue: 156, alpha: 255)
			: .init(red: 244, green: 167, blue: 168, alpha: 255)))
		let rect = try RegressionImage(##"<rect width="100" height="100" fill="#ef4444" opacity=".7"/>"##, scale: scale)
		#expect(rect[48, 40] == .init(red: 168, green: 48, blue: 48, alpha: 179))
	}

	@Test(arguments: [1, 2]) func evenOddAndNonzeroRetainTheirOwnHoles(scale: Int) throws {
		func paint(_ rule: String) throws -> RegressionImage {
			try RegressionImage(base + """
				<path d="M20 14 H90 V66 H20 Z M38 30 H82 V50 H38 Z" opacity=".82"
						fill-rule="\(rule)" fill="#111827"/>
				""", scale: scale)
		}
		let donut = try paint("evenodd"), filled = try paint("nonzero")
		#expect(donut[40, 20] == .init(red: 59, green: 65, blue: 78, alpha: 255))
		#expect(filled[48, 40] == donut[40, 20])
		#expect(donut[48, 40] == .init(red: 248, green: 250, blue: 252, alpha: 255))
	}
}
