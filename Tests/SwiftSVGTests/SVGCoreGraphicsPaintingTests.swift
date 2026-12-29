import CoreGraphics
import Testing
import struct SwiftUI.Canvas
@testable import SwiftSVG

@MainActor
struct SVGCoreGraphicsPaintingTests {
	private func renderer(_ body: String) throws -> SVGCanvasRenderer {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100">\(body)
			<circle cx="2" cy="97" r="1"><animate attributeName="cx" from="2" to="98" dur="1s"/></circle>
			</svg>
			"""))
		return SVGCanvasRenderer(document: doc, size: .init(width: 100, height: 100),
			options: .init(renderingMode: .original), animationTime: 0.5, animationPlan: SVGAnimationPlan(doc))
	}

	private func render(_ renderer: SVGCanvasRenderer, scale: Int = 2) throws -> RegressionImage {
		try RegressionImage(view: Canvas { context, _ in renderer.render(in: &context) }, scale: scale)
	}

	@Test func onlyLiveOriginalArtworkGetsCoreGraphics() throws {
		var scene = try renderer(#"<rect width="100" height="100" fill="red"/>"#)
		#expect(scene.livePainting(scale: 2, timeline: scene.animationTimeline) != nil)
		scene.options.animationTime = 0.5
		#expect(scene.livePainting(scale: 2, timeline: scene.animationTimeline) == nil)
		scene.options.usesLivePainting = true
		#expect(scene.livePainting(scale: 2, timeline: scene.animationTimeline) != nil)
		scene.options.strokeWidth = 3
		#expect(scene.livePainting(scale: 2, timeline: scene.animationTimeline) == nil)
		scene.options.strokeWidth = nil
		scene.options.renderingMode = .template
		#expect(scene.livePainting(scale: 2, timeline: scene.animationTimeline) == nil)
		scene.options.renderingMode = .original
		scene.animationPlan = nil
		#expect(scene.livePainting(scale: 2, timeline: scene.animationTimeline) == nil)
	}

	@Test(arguments: [
		#"<g mask="url(#mask)"><rect width="10" height="10"/></g>"#,
		#"<rect width="10" height="10" filter="url(#blur)"/>"#,
		#"<rect width="10" height="10" fill="url(#radial)"/>"#,
		#"<rect width="10" height="10" shape-rendering="crispEdges"/>"#,
		#"<rect width="10" height="10" stroke="red" vector-effect="non-scaling-stroke"/>"#,
		#"<path d="M1 1L5 5" marker-end="url(#arrow)"/>"#,
		#"<svg width="10" height="10"><rect width="10" height="10"/></svg>"#,
		#"<text x="1" y="12" fill="url(#radial)">A</text>"#,
		#"<image width="10" height="10" href="data:image/png;base64,AAAA"/>"#
	]) func unsupportedContentRejectsEntireFrame(_ element: String) throws {
		let scene = try renderer("""
			<defs><radialGradient id="radial"><stop stop-color="red"/><stop offset="1" stop-color="blue"/></radialGradient>
			<mask id="mask"><rect width="5" height="5" fill="white"/></mask>
			<filter id="blur"><feGaussianBlur stdDeviation="1"/></filter></defs>
			<rect x="50" y="50" width="40" height="40" fill="red" opacity=".5"/>\(element)
			""")
		#expect(scene.livePainting(scale: 2, timeline: scene.animationTimeline) == nil)
		let image = try render(scene)
		#expect((127...128).contains(image[70, 70].alpha))
		#expect(image[50, 97].alpha > 0)
	}

	@Test func varyingAlphaAndColorFollowSVGInterpolation() throws {
		var scene = try renderer("""
			<defs><linearGradient id="fade"><stop stop-color="red" stop-opacity=".1"/>
				<stop offset="1" stop-color="blue"/></linearGradient></defs>
			<rect width="100" height="80" fill="url(#fade)"/>
			""")
		let live = try render(scene)
		scene.options.animationTime = 0.5
		let fixed = try render(scene)
		for x in [20, 50, 80] {
			let a = live[x, 20], b = fixed[x, 20]
			#expect(abs(Int(a.red) - Int(b.red)) <= 3)
			#expect(abs(Int(a.blue) - Int(b.blue)) <= 3)
			#expect(abs(Int(a.alpha) - Int(b.alpha)) <= 2)
		}
	}

	@Test func lateUnsupportedPaintRevertsAndMatchesReference() throws {
		var scene = try renderer("""
			<defs><radialGradient id="glow"><stop stop-color="red"/><stop offset="1" stop-color="blue"/></radialGradient></defs>
			<rect width="80" height="80" fill="red">
				<set attributeName="fill" to="url(#glow)" begin=".6s" dur="1s"/>
			</rect>
			""")
		#expect(scene.livePainting(scale: 2, timeline: scene.animationTimeline) != nil)
		scene.animationTime = 0.7
		#expect(scene.livePainting(scale: 2, timeline: scene.animationTimeline) == nil)
		let live = try render(scene)
		#expect(live[40, 40].red > 200)
		#expect(live[5, 5].blue > 200)
	}

	@Test(arguments: [1, 2, 3]) func nestedInstancesAndTransparentStops(scale: Int) throws {
		let scene = try renderer("""
			<defs>
				<linearGradient id="fade"><stop stop-color="#0c2032" stop-opacity=".05"/>
					<stop offset="1" stop-color="#0c2032"/></linearGradient>
				<clipPath id="crop"><rect width="65" height="80"/></clipPath>
				<g id="sample"><rect width="80" height="25" fill="url(#fade)"/>
					<path d="M0 40h80" stroke="blue" stroke-width="4" stroke-dasharray="10 10"/>
					<text x="4" y="69" font-size="21" fill="red">ABC</text>
				</g>
			</defs>
			<g transform="translate(5 4)" opacity=".6"><use href="#sample" x="5" y="2" clip-path="url(#crop)"/></g>
			""")
		#expect(scene.livePainting(scale: CGFloat(scale), timeline: scene.animationTimeline) != nil)
		let image = try render(scene, scale: scale)
		#expect((19...34).contains(image[20, 17].alpha))
		#expect((108...126).contains(image[70, 17].alpha))
		#expect(image[80, 17].alpha == 0)
		#expect(image[15, 46].blue > 120)
		#expect(image[25, 46].alpha == 0)
		#expect((59...74).contains { y in (14...60).contains { x in image[x, y].red > 120 } })
		#expect(image[50, 97].alpha > 0)
	}
}
