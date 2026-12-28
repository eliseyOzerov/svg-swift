import Foundation
@testable import SwiftSVG
import Testing

@MainActor struct SVGGeometryPaintingTests {
	@Test(arguments: [1, 2]) func crispRoundedStrokeHasSeparateInnerAndOuterEdges(scale: Int) throws {
		let image = try RegressionImage("""
			<rect x="14" y="24" width="72" height="44" rx="10" fill="#e5e7eb" stroke="#111827"
				stroke-width="4" shape-rendering="crispEdges"/>
			""", scale: scale)
		let (x, y) = scale == 1 ? (19, 27) : (165, 124)
		#expect(image.devicePixel(x: x, y: y).red == (scale == 1 ? 17 : 229))
		let oval = try RegressionImage("""
			<circle cx="50" cy="50" r="33" fill="#e5e7eb" stroke="#111827"
				stroke-width="2" shape-rendering="crispEdges"/>
			""", scale: scale)
		let (u, v) = scale == 1 ? (37, 20) : (85, 33)
		#expect(oval.devicePixel(x: u, y: v).red == (scale == 1 ? 229 : 17))
	}

	@Test(arguments: [1, 2]) func fractionalViewportKeepsTheProjectedMidpoint(scale: Int) throws {
		let image = try RegressionImage("""
			<svg width="30" height="45" viewBox="0 0 100 100">
			<circle cx="50" cy="50" r="20"/></svg>
			""", scale: scale)
		let alphas = (21 * scale..<25 * scale).map { image.devicePixel(x: 9 * scale, y: $0).alpha }
		#expect(alphas == (scale == 1 ? [200, 240, 216, 168] : [192, 240, 248, 248, 224, 176, 112, 40]))
	}

	@Test(arguments: [1, 2]) func translucentCircleSamplesPremultipliedPaint(scale: Int) throws {
		func paint(_ opacity: String) throws -> RegressionImage {
			try RegressionImage("""
				<circle cx="48" cy="40" r="26" fill="#ef4444" \(opacity)=".7"/>
				""", scale: scale)
		}
		let fill = try paint("fill-opacity")
		let shape = try paint("opacity")
		#expect(fill.hasSamePixels(as: shape))
		#expect(fill[48, 40] == .init(red: 168, green: 48, blue: 48, alpha: 179))
		#expect(fill.devicePixel(x: 40 * scale, y: 15 * scale) == (scale == 1
			? .init(red: 126, green: 36, blue: 36, alpha: 134)
			: .init(red: 109, green: 31, blue: 31, alpha: 116)))
	}

	@Test(arguments: [1, 2]) func fractionalCircleRetainsTheProjectedDiameter(scale: Int) throws {
		let animated = try RegressionImage("""
			<circle cx="30" cy="30" r="12">
			<animate attributeName="r" from="5" dur="1s" to="12"/></circle>
			""", scale: scale, time: 0.6)
		let frozen = try RegressionImage(#"<circle cx="30" cy="30" r="9.2"/>"#, scale: scale)
		#expect(frozen.hasSamePixels(as: animated))
		if scale == 1 {
			#expect(animated[27, 21].alpha == 185)
			#expect(animated[31, 21].alpha == 239)
			#expect(animated[28, 39].alpha == 30)
		} else {
			#expect(animated.devicePixel(x: 56, y: 41).alpha == 59)
		}
	}

	@Test func aTileSmallerThanOneCoverageRowCanCollapse() throws {
		let dot = #"<circle cx=".25" cy=".25" r=".1"/>"#
		let one = try RegressionImage(dot, scale: 1)
		let two = try RegressionImage(dot, scale: 2)
		#expect(one[0, 0].alpha == 0)
		#expect(two.devicePixel(x: 0, y: 0).alpha == 32)
	}

	@Test(arguments: [1, 2]) func crispFillUsesPixelCentersAndWinding(scale: Int) throws {
		let image = try RegressionImage("""
			<g shape-rendering="crispEdges">
			<path d="M5 5 L95 20 V75 Z"/>
			<path d="M10 60H45V90H10Z M15 65H40V85H15Z" fill-rule="evenodd"/>
			</g>
			""", scale: scale)
		#expect(image[5, 5].alpha == 0)
		#expect(image[7, 5].alpha == 255)
		#expect(image[12, 72].alpha == 255)
		#expect(image[28, 72].alpha == 0)
		let circle = try RegressionImage(#"<circle cx="50" cy="50" r="33" shape-rendering="crispEdges"/>"#, scale: scale)
		#expect(circle[41, 17].alpha == 0)
		#expect(circle[49, 17].alpha == 255)
		if scale == 1 {
			#expect(circle[44, 17].alpha == 0)
			#expect(circle[45, 17].alpha == 255)
		} else {
			#expect(circle[34, 20].alpha == 255)
			#expect(circle[33, 20].alpha == 0)
		}
	}


	@Test(arguments: [1, 2]) func ellipticalAndFractionalRadii(scale: Int) throws {
		let ellipse = try RegressionImage(#"<ellipse cx="50" cy="50" rx="34" ry="15"/>"#, scale: scale)
		#expect(ellipse[39, 35].alpha == (scale == 1 ? 36 : 131))
		#expect(ellipse[40, 35].alpha == (scale == 1 ? 76 : 201))
		let circle = try RegressionImage(#"<circle cx="30" cy="30" r="25.2"/>"#, scale: scale)
		#expect(circle[27, 4].alpha == (scale == 1 ? 0 : 67))
		#expect(circle[28, 4].alpha == (scale == 1 ? 25 : 96))
		let shifted = try RegressionImage(#"<circle cx="40" cy="22.5" r="9"/>"#, scale: scale)
		if scale == 1 {
			#expect(shifted[37, 13].alpha == 2)
			#expect(shifted[38, 13].alpha == 45)
		}
	}

	@Test func fractionalEdgesRetainEightCoverageBits() throws {
		let image = try RegressionImage("""
			<rect x="13.333333333" y="12" width="12" height="20"/>
			<line x1="10" x2="90" y1="50" y2="50" stroke="red"/>
			<circle cx="50" cy="75" r="20"/>
			""", scale: 1)
		#expect(image[13, 20].alpha == 171)
		#expect(image[25, 20].alpha == 85)
		#expect(image[20, 49].alpha == 127)
		#expect(image[20, 50].alpha == 128)
		#expect(image[55, 56].alpha == 255)
		#expect(image[43, 94].alpha == 0)
	}

	@Test(arguments: [1, 2]) func fillsOpenPolylinesAndHandlesGroupClipping(scale: Int) throws {
		let image = try RegressionImage("""
			<polyline points="0,0 100,0 100,100" fill="red"/>
			<svg x="10" y="60" width="15" height="25"><rect width="100" height="100" fill="blue"/></svg>
			""", scale: scale)
		#expect(image[70, 30].red == 255)
		#expect(image[20, 70].blue == 255)
		#expect(image[45, 70].alpha == 0)
		let visible = try RegressionImage("""
			<svg width="20" height="20" style="overflow:visible"><rect width="80" height="80"/></svg>
			""", scale: scale)
		#expect(visible[60, 60].alpha == 255)
	}

	@Test(arguments: [1, 2]) func rotatedEdgesClipAtTheNestedViewportBeforeRasterizing(scale: Int) throws {
		let body = """
			<rect x="10" y="12" width="50" height="43" fill="#184889" transform="rotate(35)" transform-origin="50 50"/>
			"""
		let root = try RegressionImage(body, scale: scale)
		let nested = try RegressionImage("""
			<svg y="30" width="100" height="70" viewBox="0 0 100 70">\(body)</svg>
			""", scale: scale)
		let changed = (0..<(70 * scale)).filter { y in
			(0..<(100 * scale)).contains { x in
				root.devicePixel(x: x, y: y) != nested.devicePixel(x: x, y: y + 30 * scale)
			}
		}
		#expect(changed.isEmpty)
		#expect(nested[50, 29].alpha == 0)
	}

	@Test(arguments: [1, 2]) func clipDependsOnPositionedViewport(scale: Int) throws {
		let body = #"<rect width="100" height="100"/>"#
		let image = try RegressionImage(body, scale: scale,
			root: #"clip="rect(10px, 40px, 50px, 20px)" style="position:fixed""#)
		#expect(image[21, 12].alpha == 255)
		#expect(image[9, 25].alpha == 0)
		#expect(image[25, 55].alpha == 0)
		let normal = try RegressionImage(body, scale: scale, root: #"clip="rect(0px,20px,20px,0px)""#)
		#expect(normal[80, 60].alpha == 255)
	}

	@Test(arguments: [1, 2]) func maskTypeDistinguishesLuminanceAndAlpha(scale: Int) throws {
		let image = try RegressionImage("""
			<defs>
				<mask id="dark" mask-type="luminance"><rect width="100" height="100" fill="black"/></mask>
				<mask id="opaque" style="mask-type:alpha"><rect width="100" height="100" fill="black"/></mask>
			</defs>
			<rect mask="url(#dark)" width="50" height="100"/>
			<rect mask="url(#opaque)" x="50" width="50" height="100"/>
			""", scale: scale)
		#expect(image[20, 50].alpha == 0)
		#expect(image[80, 50].alpha == 255)
	}

	@Test(arguments: [1, 2]) func nonScalingStrokeIncludesAnisotropicTransforms(scale: Int) throws {
		let image = try RegressionImage("""
			<g transform="scale(2 3)" stroke="blue" stroke-width="4">
				<path d="M5 10H45" vector-effect="non-scaling-stroke"/>
				<path d="M5 20H45"/>
			</g>
			""", scale: scale)
		#expect(image[50, 30].blue == 255)
		#expect(image[50, 34].alpha == 0)
		#expect(image[50, 64].blue == 255)
	}

	@Test(arguments: [1, 2]) func pathLengthCalibratesDashesAndDashOffset(scale: Int) throws {
		let image = try RegressionImage("""
			<path d="M10 50H90" fill="none" stroke="red" stroke-width="10" pathLength="40"
				stroke-dasharray="10 10" stroke-dashoffset="2"/>
			""", scale: scale)
		#expect(image[20, 50].red == 255)
		#expect(image[27, 50].red == 0)
		#expect(image[48, 50].red == 255)
	}

	@Test(arguments: [1, 2]) func transformOriginUsesTheViewportAndCrispEdgesDisableCoverage(scale: Int) throws {
		let image = try RegressionImage("""
			<rect transform="rotate(180)" transform-origin="50% 50%" width="25" height="25"/>
			<path d="M5 5L95 20V40Z" shape-rendering="crispEdges"/>
			""", scale: scale)
		#expect(image[90, 90].alpha == 255)
		#expect((5...93).allSatisfy { x in (4...42).allSatisfy { y in
			let alpha = image[x, y].alpha
			return alpha == 0 || alpha == 255
		} })
	}

	@Test(arguments: [1, 2]) func markerShorthandAppliesAtAllThreePositions(scale: Int) throws {
		let image = try RegressionImage("""
			<defs><marker id="m" markerUnits="userSpaceOnUse" markerWidth="10" markerHeight="10">
				<rect width="10" height="10" fill="red"/>
			</marker></defs>
			<path d="M10 50H40H70" fill="none" stroke="none" style="marker:url(#m)"/>
			""", scale: scale)
		for x in [15,45,75] { #expect(image[x, 55].red == 255) }
	}

	@Test(arguments: [1, 2]) func shapeOpacityCoversStrokeAndFillTogether(scale: Int) throws {
		let image = try RegressionImage("""
			<rect x="10" y="10" width="80" height="80" stroke="black" stroke-width="12" opacity="0.5"/>
			""", scale: scale)
		#expect((127...128).contains(image[50, 50].alpha))
		#expect(image[50, 50].alpha == image[12, 50].alpha)
	}
}
