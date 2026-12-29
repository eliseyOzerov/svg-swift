import Testing
import struct SwiftUI.Canvas
@testable import SwiftSVG

@MainActor
struct SVGLivePaintingTests {
	@Test func nativePaintingOnlyForOrdinaryLiveShapes() throws {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100"><circle r="1"><animate attributeName="r" to="10" dur="1s"/></circle></svg>
			"""))
		let normal = SVGPaintAttributes()
		var renderer = SVGCanvasRenderer(document: doc, size: .init(width: 100, height: 100), options: .init(),
			animationTime: 0.5, animationPlan: SVGAnimationPlan(doc))
		#expect(renderer.prefersNativePainting(for: normal))
		var precise = normal
		precise.shapeRendering = .geometricPrecision
		#expect(!renderer.prefersNativePainting(for: precise))
		precise.shapeRendering = .crispEdges
		#expect(!renderer.prefersNativePainting(for: precise))
		renderer.options.animationTime = 0.5
		#expect(!renderer.prefersNativePainting(for: normal))
		renderer.options.animationTime = nil
		renderer.animationPlan = nil
		#expect(!renderer.prefersNativePainting(for: normal))
	}

	// Render the live Canvas and an explicit time sample at the same instant.
	// An unrelated moving object is enough to put the entire page on a clock.
	private func render(_ body: String, live: Bool, scale: Int) throws -> RegressionImage {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100">\(body)
			<circle cx="2" cy="97" r="1"><animate attributeName="cx" from="2" to="98" dur="1s"/></circle>
			</svg>
			"""))
		let plan = SVGAnimationPlan(doc)
		let view = Canvas { context, size in
			let options = SVGRenderOptions(animationTime: live ? nil : 0.5, renderingMode: .original)
			SVGCanvasRenderer(document: doc, size: size, options: options, animationTime: 0.5,
				animationPlan: plan).render(in: &context)
		}
		return try RegressionImage(view: view, scale: scale)
	}

	@Test(arguments: [1, 2, 3]) func complexLiveGradientPreservesDevicePhase(scale: Int) throws {
		for end in [#"x2="0" y2="1""#, #"x2="1" y2="0""#] {
			let body = """
				<defs><linearGradient id="sky" \(end) spreadMethod="reflect" color-interpolation="linearRGB">
				<stop stop-color="#1475ad" stop-opacity=".7"/><stop offset=".5" stop-color="#ffe7b0"/>
				<stop offset="1" stop-color="#ffb686"/></linearGradient></defs>
				<rect x="3.5" y="7.5" width="79" height="75" fill="url(#sky)"/>
				"""
			let live = try render(body, live: true, scale: scale)
			let reference = try render(body, live: false, scale: scale)
			var difference = 0
			for y in 10 * scale ..< 81 * scale {
				for x in 5 * scale ..< 81 * scale {
					let lhs = live.devicePixel(x: x, y: y), rhs = reference.devicePixel(x: x, y: y)
					difference = max(difference, abs(Int(lhs.red) - Int(rhs.red)), abs(Int(lhs.green) - Int(rhs.green)),
						abs(Int(lhs.blue) - Int(rhs.blue)), abs(Int(lhs.alpha) - Int(rhs.alpha)))
				}
			}
			#expect(difference <= 1)
			#expect(live[50, 97].alpha > 0)
		}
	}

	@Test func transformedLivePaintStaysAligned() throws {
		let body = """
			<defs><linearGradient id="ramp"><stop stop-color="red"/><stop offset="1" stop-color="blue"/></linearGradient></defs>
			<rect transform="matrix(-1 .2 .3 1 77 13)" width="60" height="50" fill="url(#ramp)"/>
			"""
		let live = try render(body, live: true, scale: 3)
		let reference = try render(body, live: false, scale: 3)
		for y in [28, 42, 60] {
			for x in [36, 51, 70] {
				let lhs = live[x, y], rhs = reference[x, y]
				#expect(lhs.alpha == 255)
				#expect(abs(Int(lhs.red) - Int(rhs.red)) <= 2)
				#expect(abs(Int(lhs.blue) - Int(rhs.blue)) <= 2)
			}
		}
	}

	@Test func liveShapeRespectsHolesAndGroupOpacity() throws {
		let body = """
			<g opacity=".5"><path d="M5 5h90v80H5z M20 20h60v50H20z"
			fill-rule="evenodd" fill="red" stroke="blue" stroke-width="4"/>
			<rect x="9" y="9" width="10" height="10" rx="3" fill="green"/></g>
			"""
		let live = try render(body, live: true, scale: 3)
		#expect(live[50, 45].alpha == 0)
		#expect((127...128).contains(live[14, 14].alpha))
		#expect(live[14, 14].green > 0)
		#expect(live[50, 20].blue > 120)
		#expect(live[50, 10].red > 120)
	}

	@Test func zeroWidthStrokePreservesLiveEllipseFill() throws {
		let body = """
			<defs><linearGradient id="sky"><stop stop-color="red"/><stop offset="1" stop-color="blue"/></linearGradient></defs>
			<ellipse cx="50" cy="50" rx="47" ry="36" fill="url(#sky)" stroke="red" stroke-width="0">
			  <animate attributeName="ry" from="30" to="42" dur="1s"/>
			</ellipse>
			"""
		let unstroked = body.replacingOccurrences(of: #"stroke="red""#, with: #"stroke="none""#)
		let live = try render(body, live: true, scale: 3)
		let reference = try render(unstroked, live: true, scale: 3)
		let identical = live.hasSamePixels(as: reference)
		#expect(identical)
	}

	@Test(arguments: [1, 2, 3]) func liveOvalsPreserveTransformsAndOpacity(scale: Int) throws {
		let body = """
			<defs><clipPath id="cut"><rect x="0" y="0" width="62" height="90"/></clipPath></defs>
			<g opacity=".5" clip-path="url(#cut)">
			  <ellipse transform="matrix(-1 .2 .3 1 77 13)" cx="40" cy="30" rx="26" ry="12" fill="red"/>
			  <circle cx="55" cy="51" r="13" fill="blue"/>
			  <circle cx="31" cy="74" r="7" stroke="red" stroke-width="4" fill="blue"/>
			  <ellipse cx="50" cy="72" rx="0" ry="25" fill="red"/>
			</g>
			"""
		let live = try render(body, live: true, scale: scale)
		let reference = try render(body, live: false, scale: scale)
		for (x, y) in [(25, 55), (38, 53), (55, 51), (65, 51), (31, 74), (31, 67), (50, 72)] {
			let a = live[x, y], b = reference[x, y]
			#expect(abs(Int(a.red) - Int(b.red)) <= 2)
			#expect(abs(Int(a.blue) - Int(b.blue)) <= 2)
			#expect(abs(Int(a.alpha) - Int(b.alpha)) <= 2)
		}
	}
}
