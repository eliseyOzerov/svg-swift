import CoreGraphics
import Foundation
@testable import SwiftSVG
import Testing

struct SVGInteractionTests {
	private func scene(_ body: String, time: Double = 0, width: Double = 100) throws -> SVGInteractionScene {
		let svg = "<svg viewBox=\"0 0 100 100\">\(body)</svg>"
		let doc = try #require(SVGParser().parse(svg))
		return SVGCanvasRenderer(document: doc, size: CGSize(width: width, height: 100), options: .init(),
								 animationTime: time).interactionScene()
	}

	@Test func textTargetsCharacterCellsIncludingSpacesAndExcludingPositioningGaps() throws {
		func hit(_ content: String, _ points: [CGPoint], attributes: String = "") throws -> [Bool] {
			let doc = try scene("""
				<a href="#characters">
					<text font-family="Times" font-size="32" x="30" y="60" \(attributes)>\(content)</text>
				</a>
				""")
			return points.map { point in
				doc.index(at: point).flatMap { doc.activationURL(at: $0) }?.fragment == "characters"
			}
		}
		let row = [33.0, 45, 54, 75, 85].map { CGPoint(x: $0, y: 50) }
		#expect(try hit("I I", row) == [true, true, true, false, false])
		#expect(try hit(#"I<tspan x="82">I</tspan>"#, row) == [true, false, false, false, true])
		#expect(try hit(#"I<tspan pointer-events="none">o</tspan>"#, row) == [true, false, false, false, false])
		#expect(try hit(#"<tspan pointer-events="all">I</tspan>o"#, row,
						attributes: #"pointer-events="none""#) == [true, false, false, false, false])
		let column = [20.0, 34, 50, 65, 77].map { CGPoint(x: 35, y: $0) }
		for options in ["", #"fill="none" stroke="red" stroke-width="8""#,
						#"fill="none" pointer-events="visibleStroke""#, #"opacity="0""#,
						#"visibility="hidden" pointer-events="fill""#] {
			#expect(try hit("Bo", column, attributes: options) == [false, true, true, true, false], "\(options)")
		}
		#expect(try hit("Bo", column, attributes: #"fill="none""#) == Array(repeating: false, count: 5))
		#expect(try hit("Bo", column, attributes: #"visibility="hidden""#) == Array(repeating: false, count: 5))
		let angled = [CGPoint(x: 39, y: 40), CGPoint(x: 46, y: 49), CGPoint(x: 46, y: 75)]
		#expect(try hit("Bo", angled, attributes: #"rotate="40""#) == [false, true, false])
	}

	@Test func inlineLinksKeepTheirOwnCellsStylesAndLabels() throws {
		let body = """
			<text x="5 24 46 68 84" y="58" font-family="Arial" font-size="24">A<a id="go" href="#first" fill="red">B<tspan fill="blue">C</tspan></a>D<a id="next" href="#second"><title>Next</title>E</a></text>
			"""
		let doc = try #require(SVGParser().parse("<svg viewBox=\"0 0 100 100\">\(body)</svg>"))
		#expect(doc.needsInteraction)
		#expect(doc.elementIDs.filter { $0 == "go" || $0 == "next" } == ["go", "next"])
		guard case .link(let target) = doc.element(id: "go") else {
			Issue.record("Missing inline anchor")
			return
		}
		#expect(target.href == "#first")
		let result = try scene(body)
		let links = result.nodes.filter { $0.url != nil }
		#expect(links.map(\.label) == ["BC", "Next"])
		let active = [9.0, 29, 52, 72, 90].map { x in
			result.index(at: CGPoint(x: x, y: 50)).flatMap { result.activationURL(at: $0)?.fragment }
		}
		#expect(active == [nil, "first", "first", nil, "second"])
		let first = try #require(result.index(at: CGPoint(x: 29, y: 50)))
		#expect(result.isInsideLink(first, at: CGPoint(x: 52, y: 50)))
		#expect(!result.isInsideLink(first, at: CGPoint(x: 90, y: 50)))
	}

	@Test func referencedInlineLinksKeepOnlyTheirOwnTextAcrossEdits() throws {
		let body = """
			<g><text x="0" y="16" font-family="Arial" font-size="12">a<a id="go" href="#first">B<tspan>c</tspan></a>d<a id="more" href="#second">E</a></text></g>
			<rect id="target" role="button" aria-labelledby="more go" aria-describedby="go" y="40" width="50" height="50"/>
			"""
		let doc = try #require(SVGParser().parse("<svg viewBox=\"0 0 100 100\">\(body)</svg>"))
		#expect(doc.accessibleText("more go") == "E Bc")
		let changed = doc.modifyingElement(id: "go") { original in
			guard case .link(let link) = original else { return original }
			return .link(SVGLinkData(id: link.id, href: "#edited", attributes: link.attributes, children: []))
		}
		let result = SVGCanvasRenderer(document: changed, size: CGSize(width: 100, height: 100), options: .init(),
									   animationTime: nil).interactionScene()
		let button = try #require(result.nodes.first { $0.id == "target" })
		#expect(button.label == "E Bc")
		#expect(button.help == "Bc")
		let anchor = try #require(result.nodes.first { $0.id == "go" })
		#expect(anchor.label == "Bc")
		#expect(anchor.url?.fragment == "edited")
		#expect(try scene(body).nodes.first { $0.id == "go" }?.url?.fragment == "first")
	}

	@Test func inlineLinkCannotEscapeTheURLOrVisibilityRules() throws {
		let result = try scene("""
			<text x="10 30 50 70" y="56" font-size="19">
				<a href="javascript:alert(1)">A</a><a href="#disabled" aria-disabled="true">B</a><a href="#inert" pointer-events="none">C</a><a href="#safe" onclick="this.remove()">D</a>
			</text>
			""")
		for x in [15.0, 35, 55] {
			let target = result.index(at: CGPoint(x: x, y: 50))
			#expect(target.flatMap { result.activationURL(at: $0) } == nil)
		}
		let safe = try #require(result.index(at: CGPoint(x: 74, y: 50)))
		#expect(result.activationURL(at: safe)?.fragment == "safe")
	}

	@Test func unusedDefinitionsAndCyclesDoNotMountPassiveControls() throws {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100">
				<defs>
					<symbol id="unused"><a href="#target"><rect width="100" height="100"/></a></symbol>
					<g id="a"><use href="#b"/></g><g id="b"><use href="#a"/></g>
				</defs>
				<use href="#a"/><rect width="100" height="100" onclick="this.remove()"/>
			</svg>
			"""))
		#expect(!doc.needsInteraction)
	}

	@MainActor @Test(arguments: [1, 2]) func closedDashJoinsAreBothPaintedAndClickable(scale: Int) throws {
		let body = """
			<a href="#link"><path d="M20 20H80V80H20Z" fill="none" stroke="red" stroke-width="5"
				stroke-dasharray="20 8" stroke-dashoffset="2" stroke-linecap="round"/></a>
			"""
		let image = try RegressionImage(body, scale: scale)
		let result = try scene(body)
		#expect(image[18, 18].alpha == 255)
		#expect(image[42, 20].alpha == 0)
		for (x, y, on) in [(18.0, 18.0, true), (17.75, 17.75, true), (17.4, 17.4, false),
						   (32, 20, true), (42, 20, false), (46, 20, true), (73, 80, true)] {
			#expect((result.hit(CGPoint(x: x, y: y))?.url?.fragment == "link") == on, "\(x), \(y)")
		}
	}

	@MainActor @Test(arguments: [1, 2]) func nonScalingStrokeCalibratesBeforeProjection(scale: Int) throws {
		let body = """
			<a href="#dashes">
				<path fill="none" stroke="red" stroke-width="8" d="M1 10H19"
					transform="scale(5)" pathLength="9" stroke-dasharray="1 1"
					vector-effect="non-scaling-stroke"/>
			</a>
			"""
		let image = try RegressionImage(body, scale: scale)
		let doc = try scene(body)
		#expect(doc.nodes.first?.frame == CGRect(x: 5, y: 46, width: 90, height: 8))
		let expected = Array(5..<95).filter { ($0 - 5) % 4 < 2 }
		let painted = (0..<100).filter { image[$0, 50].alpha == 255 }
		let hits = (0..<100).filter { doc.hit(.init(x: Double($0) + 0.5, y: 50))?.url?.fragment == "dashes" }
		#expect(painted == expected)
		#expect(hits == expected)
		#expect(doc.hit(.init(x: 5.5, y: 54.5)) == nil)
		#expect(doc.hit(.init(x: 5.5, y: 46.5))?.url?.fragment == "dashes")
	}

	@MainActor @Test(arguments: [1, 2]) func zeroLengthRoundStrokeCanBePressed(scale: Int) throws {
		let body = """
			<a href="#dot"><path fill="none" stroke="red" stroke-width="20"
				d="M50 50L50 50" stroke-linecap="round"/></a>
			"""
		let image = try RegressionImage(body, scale: scale)
		let doc = try scene(body)
		for (x, y, onDot) in [(50, 50, true), (41, 50, true), (39, 50, false), (41, 41, false)] {
			#expect((image[x, y].alpha > 0) == onDot)
			#expect((doc.hit(.init(x: Double(x) + 0.5, y: Double(y) + 0.5))?.url?.fragment == "dot") == onDot)
		}
	}

	@MainActor @Test(arguments: [1, 2]) func stationarySubpathsRespectCapsAndMoves(scale: Int) throws {
		for cap in ["butt", "square", "round"] {
			let body = """
				<a href="#dots"><path fill="none" stroke="red" stroke-width="16"
					d="M12 12L12 12 M32 12Z M52 12V12H52 M72 12 M12 66H88" stroke-linecap="\(cap)"/></a>
				"""
			let image = try RegressionImage(body, scale: scale)
			let doc = try scene(body)
			for (x, y, expected) in [(12, 12, cap != "butt"), (32, 12, cap != "butt"), (52, 12, cap != "butt"),
									 (72, 12, false), (18, 18, cap == "square"), (12, 21, false), (50, 66, true)] {
				let at = CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)
				#expect((image[x, y].alpha > 127) == expected, "paint \(cap) \(x),\(y)")
				#expect((doc.hit(at)?.url?.fragment == "dots") == expected, "hit \(cap) \(x),\(y)")
			}
		}
	}

	@MainActor @Test(arguments: [1, 2]) func zeroLengthRoundDashesCreateIndividualDots(scale: Int) throws {
		let body = """
			<a href="#dots"><path fill="none" stroke="red" stroke-width="6"
				d="M10 50H90" stroke-dasharray="0 14" stroke-linecap="round"/></a>
			"""
		let image = try RegressionImage(body, scale: scale)
		let doc = try scene(body)
		let expected = (7..<83).filter { ($0 - 7) % 14 < 6 }
		let painted = (0..<100).filter { image[$0, 50].alpha > 127 }
		let hits = (0..<100).filter { doc.hit(.init(x: Double($0) + 0.5, y: 50))?.url?.fragment == "dots" }
		#expect(painted == expected)
		#expect(hits == expected)
	}

	@MainActor @Test(arguments: [1, 2]) func embeddedDocumentKeepsItsPositionedViewportClip(scale: Int) throws {
		let source = try #require(SVGParser().parse("""
			<svg viewBox="0 0 40 40" style="position:absolute" clip="rect(5px, 30px, 25px, 10px)">
				<a href="#inside"><rect width="40" height="40"/></a>
			</svg>
			"""))
		let frame = SVGViewportData(id: "tile", x: 20, y: 30, width: 40, height: 40, viewBox: source.viewBox,
			attributes: source.rootAttributes, children: source.elements)
		let page = SVGDocument(viewBox: Rect(x: 0, y: 0, width: 100, height: 100), elements: [.svg(frame)])
		let image = try RegressionImage(view: SVG(page).preservingOriginalColors(), scale: scale)
		let doc = SVGCanvasRenderer(document: page, size: .init(width: 100, height: 100), options: .init(),
									animationTime: nil).interactionScene()
		#expect(doc.nodes.first?.frame == CGRect(x: 30, y: 35, width: 20, height: 20))
		for (x, y, expected) in [(25, 45, false), (38, 40, true), (50, 45, false), (31, 32, false), (44, 58, false)] {
			#expect((image[x, y].alpha == 255) == expected)
			let point = CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)
			#expect((doc.hit(point)?.url?.fragment == "inside") == expected)
		}
	}

	@Test func linkHitFollowsDrawingOrderAndTheSelectedShape() throws {
		for events in ["none", "all"] {
			let doc = try scene("""
				<a href="#back"><rect width="100" height="100"/></a>
				<a href="#front"><g transform="translate(20 30)">
					<circle cx="30" cy="20" r="20" pointer-events="\(events)"/>
				</g></a>
				""", width: 200)
			#expect(doc.hit(CGPoint(x: 100, y: 50))?.url?.fragment == (events == "none" ? "back" : "front"))
			#expect(doc.hit(CGPoint(x: 81, y: 31))?.url?.fragment == "back")
			#expect(doc.hit(CGPoint(x: 0, y: 50)) == nil)
		}
	}

	@Test func holeOcclusionAndClipAreRespected() throws {
		let doc = try scene("""
			<defs><clipPath id="left"><rect width="50" height="100"/></clipPath></defs>
			<a href="#hole" clip-path="url(#left)">
			<path d="M0 0H100V100H0Z M25 25H75V75H25Z" fill-rule="evenodd"/></a>
			<rect width="10" height="10"/>
			""")
		#expect(doc.hit(.init(x: 3, y: 3)) == nil)
		#expect(doc.hit(.init(x: 15, y: 15))?.url?.fragment == "hole")
		#expect(doc.hit(.init(x: 40, y: 40)) == nil)
		#expect(doc.hit(.init(x: 80, y: 15)) == nil)
	}

	@Test func strokeHitDistinguishesPaintFromVisibilityAndOpacity() throws {
		let doc = try scene("""
			<a href="#outline">
				<rect x="10" y="10" width="80" height="80" fill="none" stroke="red" stroke-width="8" opacity="0"/>
			</a>
			<a href="#hidden"><circle cx="40" cy="40" r="10" visibility="hidden" pointer-events="fill"/></a>
			<a href="#inert" display="none"><rect width="100" height="100" pointer-events="all"/></a>
			""")
		#expect(doc.hit(.init(x: 8, y: 20))?.url?.fragment == "outline")
		#expect(doc.hit(.init(x: 15, y: 20)) == nil)
		#expect(doc.hit(.init(x: 40, y: 40))?.url?.fragment == "hidden")
	}

	@Test func animatedTargetMovesAndUseIsClippedByItsViewport() throws {
		let doc = try scene("""
			<defs><rect id="unit" width="20" height="20"/></defs>
			<svg x="20" y="10" width="10" height="20"><a href="#copy"><use href="#unit"/></a></svg>
			<a href="#move"><rect x="0" y="60" width="20" height="20">
				<animate attributeName="x" from="0" to="80" dur="1s"/>
			</rect></a>
			""", time: 0.5)
		#expect(doc.hit(.init(x: 25, y: 15))?.url?.fragment == "copy")
		#expect(doc.hit(.init(x: 38, y: 15)) == nil)
		#expect(doc.hit(.init(x: 10, y: 70)) == nil)
		#expect(doc.hit(.init(x: 50, y: 70))?.url?.fragment == "move")
	}

	@MainActor @Test(arguments: [1, 2]) func symbolViewportConstrainsPaintAndLinkTargets(scale: Int) throws {
		for angle in [0, 45] {
			for overflow in ["", #"overflow="visible""#, #"style="overflow:hidden""#] {
				let body = """
					<defs><symbol id="tile" viewBox="0 0 20 20" \(overflow)>
						<rect x="-20" y="-20" width="60" height="60" fill="red"/>
					</symbol></defs>
					<a href="#copy"><use href="#tile" x="30" y="30" width="40" height="40"
						transform="rotate(\(angle) 50 50)"/></a>
					"""
				let image = try RegressionImage(body, scale: scale)
				let doc = try scene(body)
				let expands = overflow.contains("visible")
				for (x, y, inside) in [(50, 50, true), (50, 25, angle == 45), (33, 33, angle == 0), (12, 50, false)] {
					let visible = expands || inside
					#expect((image[x, y].alpha == 255) == visible)
					let hit = doc.hit(.init(x: Double(x) + 0.5, y: Double(y) + 0.5))
					#expect((hit?.url?.fragment == "copy") == visible)
				}
			}
		}
	}

	@MainActor @Test(arguments: [1, 2]) func copiedShapeClipUsesItsLocalBounds(scale: Int) throws {
		let body = """
			<defs><rect id="unit" x="4" y="6" width="40" height="30" fill="red"/>
				<clipPath id="half" clipPathUnits="objectBoundingBox"><rect width=".5" height="1"/></clipPath>
			</defs>
			<a href="#copy"><use href="#unit" x="15" y="20" transform="translate(5,5)" clip-path="url(#half)"/></a>
			"""
		let image = try RegressionImage(body, scale: scale)
		let doc = try scene(body)
		for (x, expected) in [(23, false), (24, true), (43, true), (44, false), (57, false)] {
			#expect((image[x, 40].red == 255) == expected)
			#expect((doc.hit(.init(x: Double(x) + 0.5, y: 40))?.url?.fragment == "copy") == expected)
		}
	}

	@Test func acyclicReferencesAlsoRespectTheExpansionLimit() throws {
		let body = """
			<defs>
				<rect id="leaf" width="10" height="10"/>
				<g id="pair"><use href="#leaf"/><use href="#leaf" x="10"/></g>
				<g id="many"><use href="#pair"/><use href="#pair" y="10"/></g>
			</defs>
			<a href="#copies"><use href="#many"/></a>
			<a href="#single"><use href="#leaf" x="30"/></a>
			"""
		let doc = try #require(SVGParser().parse("<svg viewBox=\"0 0 100 100\">\(body)</svg>"))
		var renderer = SVGCanvasRenderer(document: doc, size: .init(width: 100, height: 100),
			options: .init(), animationTime: nil)
		#expect(renderer.interactionScene().hit(.init(x: 15, y: 15))?.url?.fragment == "copies")
		renderer.instanceBudget = 6
		for _ in 0..<2 {
			let bounded = renderer.interactionScene()
			#expect(bounded.hit(.init(x: 5, y: 5)) == nil)
			#expect(bounded.hit(.init(x: 35, y: 5))?.url?.fragment == "single")
		}
	}

	@Test func deepReferenceChainKeepsTheCorrectTarget() throws {
		let groups = (1...24).map { level in
			"<g id=\"g\(level)\"><use href=\"#g\(level - 1)\" x=\"1\"/></g>"
		}.joined()
		let doc = try scene("""
			<defs><rect id="g0" width="10" height="10"/>\(groups)</defs>
			<a href="#deep"><use href="#g24"/></a>
			""")
		#expect(doc.hit(.init(x: 28, y: 5))?.url?.fragment == "deep")
		#expect(doc.hit(.init(x: 18, y: 5)) == nil)
	}

	@Test func nonWebDestinationsCannotInvokeLocalAppsOrRunCode() throws {
		for value in ["javascript:alert(1)", "file:///tmp/file", "custom:action", "data:text/plain,value", "//host.invalid"] {
			let doc = try scene("<a href=\"\(value)\"><rect width=\"100\" height=\"100\"/></a>")
			#expect(doc.hit(.init(x: 50, y: 50))?.url == nil)
		}
		let doc = try scene(#"<a href="https://example.invalid/page"><rect width="100" height="100"/></a>"#)
		#expect(doc.hit(.init(x: 50, y: 50))?.url?.absoluteString == "https://example.invalid/page")
	}

	@Test func accessibleTextResolvesWordBoundariesAcrossSpans() throws {
		let doc = try scene("""
			<rect id="a" role="button" aria-labelledby="name" x="30" y="40" width="50" height="50"/>
			<text id="name">Play<tspan> </tspan>now<tspan display="none"> never</tspan></text>
			""")
		let target = try #require(doc.hit(.init(x: 48, y: 58)))
		#expect(target.label == "Play now")
	}

	@Test func accessibleNameAndDescriptionFollowReferences() throws {
		let doc = try scene("""
			<rect id="button" role="button" aria-label="Fallback" aria-labelledby="item code" aria-describedby="hint"
			      x="20" y="30" width="40" height="50" tabindex="0" />
			<text id="item">Play</text><text id="code">now</text><text id="hint">Starts playback</text>
			""")
		let target = try #require(doc.hit(.init(x: 25, y: 40)))
		#expect(target.id == "button")
		#expect(target.label == "Play now")
		#expect(target.help == "Starts playback")
		#expect(target.tabIndex == 0)
		#expect(target.frame == CGRect(x: 20, y: 30, width: 40, height: 50))
	}
}
