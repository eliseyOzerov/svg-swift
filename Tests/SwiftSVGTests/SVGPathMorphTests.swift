import CoreGraphics
import struct SwiftUI.Canvas
@testable import SwiftSVG
import Testing

struct SVGPathMorphTests {
	private let base = "M0 50H10V60H0Z"
	private let start = "M0 0H20V20H0Z"
	private let middle = "M20 0L50 0L45 20L25 20Z"
	private let end = "M40 0L80 0L70 20L50 20Z"

	private func document(_ values: String, timing: String = "") throws -> SVGDocument {
		try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100">
				<path id="outline" d="\(base)" role="button" aria-label="Home">
					<animate attributeName="d" values="\(values)" dur="1s" \(timing)/>
					<animate attributeName="fill" values="black;white" dur="1s"/>
				</path>
			</svg>
			"""))
	}

	private func sample(_ doc: SVGDocument, at time: Double, plan: SVGAnimationPlan? = nil,
						paint: SVGPaintOverrides = .init()) throws -> SVGPathData {
		let timeline = SVGAnimationTimeline(document: doc, time: time, plan: plan, paintOverrides: paint)
		let element = try #require(doc.elements.first)
		guard case .path(let data) = timeline.applying(to: element) else { throw Failure.missingPath }
		return data
	}

	private enum Failure: Error { case missingPath }

	@Test func linearFramesFreezeRemoveAndSeek() throws {
		let frozen = try document("\(start);\(end)", timing: #"fill="freeze""#)
		for (time, d) in [(0.0, start), (0.5, middle), (1.0, end), (2.0, end), (0.5, middle), (0.0, start)] {
			let data = try sample(frozen, at: time)
			#expect(data.path == Path(svgPathData: d))
			#expect(Path(svgPathData: data.d) == data.path)
		}
		let temporary = try document("\(start);\(end)")
		#expect(try sample(temporary, at: 1).d == base)
	}

	@Test func openPathsResolveRelativePairsAndSplineSegments() throws {
		let doc = try document("m0,0 20 0v20h-20;M10 0H30V20H10;M50 0 70 0 70 20 50 20",
			timing: #"calcMode="spline" keyTimes="0;.25;1" keySplines="0 0 1 1;.5 0 .5 0""#)
		#expect(try sample(doc, at: 0.125).path == Path(svgPathData: "M5 0H25V20H5"))
		#expect(try sample(doc, at: 0.25).path == Path(svgPathData: "M10 0H30V20H10"))
		#expect(try sample(doc, at: 0.625).path == Path(svgPathData: "M15 0H35V20H15"))
	}

	@Test func consecutiveSplineMorphsShareExactFrozenEdges() throws {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100"><path d="\(base)">
				<animate attributeName="d" values="\(start);\(middle)" dur="1s" fill="freeze"
					calcMode="spline" keySplines="0 1 1 0"/>
				<animate attributeName="d" values="\(middle);\(end)" begin="2s" dur="1s" fill="freeze"
					calcMode="spline" keySplines="0 1 1 0"/>
			</path></svg>
			"""))
		for (time, d) in [(0.0, start), (1.0, middle), (2.0, middle), (3.0, end), (1.5, middle)] {
			#expect(try sample(doc, at: time).path == Path(svgPathData: d))
		}
	}

	@Test func clicksStartTheMorphAndPaintEditsKeepItsPose() throws {
		let doc = try document("\(start);\(end)", timing: #"begin="outline.click" fill="freeze""#)
		let bindings = try #require(SVGAnimationPlan(doc).bindings[.click])
		var instances = SVGAnimationInstances()
		let recorded = instances.record(.init(.click, targetID: "outline", timestamp: 3), bindings: bindings)
		#expect(recorded)
		let plan = SVGAnimationPlan(doc, instances: instances)
		#expect(try sample(doc, at: 2.9, plan: plan).d == base)
		#expect(try sample(doc, at: 3.5, plan: plan).path == Path(svgPathData: middle))
		var paint = SVGPaintOverrides()
		var control: SVGElementControls<SVGPathData> = paint["outline"]
		control.strokeWidth = 7
		paint["outline"] = control
		let edited = try sample(doc, at: 3.5, plan: plan, paint: paint)
		#expect(edited.attributes.strokeWidth == 7)
		#expect(edited.path == Path(svgPathData: middle))
		#expect(try sample(doc, at: 4, plan: plan, paint: paint).path == Path(svgPathData: end))
	}

	@Test func invalidFinalFrameRejectsTheWholeSequenceButKeepsPaint() throws {
		for invalid in ["M0 0H20V20Z", "M0 0H20V20H0", "M0 0H20V20Q10 10 0 20Z",
						"M0 0H20V20H0L7Z", "M0 0H20V20H0LZ", "M0 0H20M20 20H0Z",
						"M0 0H20V20H0ZZ", "L0 0H20V20H0Z", "M0 0H20V20H0Z?",
						"M0,,0H20V20H0Z", "M0 0H20V20H0,Z", "M1e308 0h1e308V20H0Z"] {
			let doc = try document("\(start);\(end);\(invalid)")
			let data = try sample(doc, at: 0.25)
			#expect(data.d == base, "\(invalid)")
			#expect(data.attributes.fill == .color(Color(0.25, 0.25, 0.25)))
		}
	}

	@Test func fractionalPaintEditKeepsNativeCommandsWithoutReparsing() throws {
		let doc = try document("\(start);\(end)", timing: #"calcMode="spline" keySplines=".23 .1 .45 .92""#)
		var paint = SVGPaintOverrides()
		var control: SVGElementControls<SVGPathData> = paint["outline"]
		control.strokeWidth = 4
		paint["outline"] = control
		let original = try sample(doc, at: 0.317)
		let edited = try sample(doc, at: 0.317, paint: paint)
		let commands = try #require(original.sampledPath)
		#expect(edited.sampledPath == commands)
		#expect(edited.path == original.path)
		#expect(edited.attributes.strokeWidth == 4)
	}

	@MainActor @Test func midpointPaintAndHitBoundsFollowTheSameContour() throws {
		let doc = try document("\(start);\(end)")
		let plan = SVGAnimationPlan(doc)
		for live in [true, false] {
			let options = SVGRenderOptions(animationTime: live ? nil : 0.5, renderingMode: .original)
			let renderer = SVGCanvasRenderer(document: doc, size: CGSize(width: 100, height: 100),
				options: options, animationTime: 0.5, animationPlan: plan)
			if live {
				let timeline = SVGAnimationTimeline(document: doc, time: 0.5, plan: plan)
				#expect(renderer.livePainting(scale: 1, timeline: timeline) != nil)
			}
			let scene = renderer.interactionScene()
			let image = try RegressionImage(view: Canvas { context, _ in renderer.render(in: &context) }, scale: 1)
			#expect(scene.nodes.first?.frame == CGRect(x: 20, y: 0, width: 30, height: 20))
			for x in [10, 35, 60] {
				let hit = scene.hit(CGPoint(x: x, y: 10))?.id == "outline"
				#expect(hit == (x == 35))
				#expect(image[x, 10].alpha == (x == 35 ? 255 : 0))
			}
		}
	}
}
