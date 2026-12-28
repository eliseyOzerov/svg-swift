import CoreGraphics
import Foundation
import struct SwiftUI.Canvas
import struct SwiftUI.Path
@testable import SwiftSVG
import Testing

@MainActor struct SVGPathCoverageTests {
	@Test func endpointTangentsStayMonotoneAtFloatPrecision() {
		// Subtracting the large shared coordinate twice can put a
		// parameter just below 1 and create an artificial segment.
		for axis in 0...1 {
			func point(_ x: Float, _ y: Float) -> SIMD2<Float> { axis == 1 ? .init(x, y) : .init(y, x) }
			let start = point(56.201008, 111.79899), end = point(76, 120)
			let control = point(64.40202, 120)
			for (a, c) in [(start, end), (end, start)] {
				var pieces: [SVGQuadraticEdge.Curve] = []
				SVGQuadraticEdge.Curve(a, control, c).monotone(axis: axis) { pieces.append($0) }
				#expect(pieces.count == 1)
				#expect(pieces.first?.start == a && pieces.last?.end == c)
				#expect(pieces.first?.control == control)
			}
			var turns: [SVGQuadraticEdge.Curve] = []
			SVGQuadraticEdge.Curve(start, point(64, 124), end).monotone(axis: axis) { turns.append($0) }
			#expect(turns.count == 2 && turns.first?.end == turns.last?.start)
		}
	}

	@Test(arguments: [1, 2]) func translatedViewportKeepsBothEndsOfThePath(scale: Int) throws {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 50 50">
			<path d="M4 4H46L44 46H4Z" fill="red"/>
			<path d="M6 38L42 36" stroke="blue" stroke-width="4" fill="none"/>
			</svg>
			"""))
		let view = Canvas { context, _ in
			context.translateBy(x: 32, y: 28)
			let renderer = SVGCanvasRenderer(document: doc, size: CGSize(width: 50, height: 50),
				options: .init(renderingMode: .original), animationTime: nil)
			renderer.render(in: &context)
		}
		let image = try RegressionImage(view: view, scale: scale)
		#expect(image[40, 35].red == 255)
		#expect(image[69, 54].red == 255)
		#expect(image[70, 64].blue == 255)
		#expect(image[79, 74].alpha == 0)
	}

	private func cropped(_ body: String, clip: CGRect) throws -> RegressionImage {
		let doc = try #require(SVGParser().parse("<svg viewBox=\"0 0 100 100\">\(body)</svg>"))
		let view = Canvas { context, size in
			context.clip(to: SwiftUI.Path(clip))
			SVGCanvasRenderer(document: doc, size: size, options: .init(renderingMode: .original),
				animationTime: nil).render(in: &context)
		}
		return try RegressionImage(view: view, scale: 1)
	}

	@Test func crispEdgesSurviveClippingThroughTheLeftQuadrant() throws {
		let picture = try cropped(#"<circle cx="50" cy="50" r="33" style="shape-rendering:crispEdges"/>"#,
			clip: CGRect(x: 28, y: 0, width: 72, height: 100))
		for (x, y) in [(33, 21), (30, 23), (35, 79)] {
			#expect(picture[x, y].alpha == 255)
		}
		#expect(picture[27, 50].alpha == 0)
	}

	@Test func fractionalViewBoxCannotEnlargeAnIntegerClip() throws {
		let picture = try cropped("""
			<svg width="80" height="45" viewBox="0 0 100 100" preserveAspectRatio="xMidYMid meet">
			<circle cx="50" cy="50" r="20"/></svg>
			""", clip: CGRect(x: 0, y: 0, width: 44, height: 56))
		#expect(picture[42, 13].alpha == 28)
		#expect(picture[43, 22].alpha == 255)
		#expect(picture[44, 22].alpha == 0)
	}

	@Test func clipThroughMiterPreservesTiedIntersections() throws {
		let picture = try cropped(#"<path fill="none" stroke="red" stroke-width="5" d="M10 60L45 40L80 90"/>"#,
			clip: CGRect(x: 0, y: 0, width: 44, height: 100))
		#expect(picture[33, 43].red == 76)
		#expect(picture[44, 40].alpha == 0)
	}

	@Test func clippingOnlyOneAxisDoesNotClipTheOtherPaintExtrema() throws {
		let cubic = #"<path fill="none" stroke="red" stroke-width="5" d="M10 60L45 40C30 10 80 10 90 60L80 90"/>"#
		let upper = try cropped(cubic, clip: CGRect(x: 0, y: 0, width: 100, height: 56))
		let lower = try cropped(cubic, clip: CGRect(x: 0, y: 54, width: 100, height: 46))
		#expect(upper[43, 20].red == 61)
		#expect(upper[42, 21].alpha == 55)
		#expect(lower[85, 82].red == 29)
		#expect(lower[83, 88].alpha == 22)
		let dashed = try cropped("""
			<path d="M10 80L55 20L80 70" fill="none" stroke="black" stroke-width="10" stroke-dasharray="2 7"/>
			""", clip: CGRect(x: 0, y: 54, width: 16, height: 46))
		#expect(dashed[6, 76].alpha == 160)
		#expect(dashed[7, 76].alpha == 254)
		#expect(dashed[9, 76].alpha == 3)
	}

	@Test func denseAndInvalidDashesCannotEscapeThroughAPlatformFallback() throws {
		let curve = CGMutablePath()
		curve.move(to: CGPoint(x: 0, y: 50))
		curve.addCurve(to: CGPoint(x: 100, y: 50), control1: .zero, control2: CGPoint(x: 100, y: 100))
		for pattern: [Double] in [[0, 0], [1e-18], [.nan, 2], [1, -.infinity],
								 Array(repeating: 1.0, count: 4097)] {
			let paint = SVGPaintAttributes(strokeDashArray: pattern, strokeDashOffset: 3)
			let style = paint.calibrated(for: curve)
			#expect(style.strokeDashArray.isEmpty)
			#expect(style.strokeDashOffset == 0)
		}
		let regular = SVGPaintAttributes(strokeDashArray: [3, 5, 2], strokeDashOffset: -33)
		#expect(regular.calibrated(for: curve).strokeDashOffset == -13)
		var huge = regular
		huge.pathLength = 1e15
		#expect(huge.calibrated(for: curve).strokeDashArray.isEmpty)
		let image = try RegressionImage("""
			<path d="M5 50H95" stroke="black" stroke-width="8" stroke-linecap="round"
				  stroke-dasharray="0.00000000001 0.00000000001"/>
			""", scale: 1)
		#expect(image[50, 50].alpha == 255)
		#expect(image[50, 43].alpha == 0)
	}

	@Test func shortDashesInterpolateFromTheOriginalLine() throws {
		let path = SwiftSVG.Path(svgPathData: "M10 80L55 20L80 70")
		let paint = SVGPaintAttributes(strokeDashArray: [2, 7])
		let dashed = try #require(paint.dashedCenterline(path.cgPath))
		// 45, -60 is a 75 unit edge. Any rounding in a
		// previously split piece must not affect a later endpoint.
		for i in 0..<9 {
			let t = Float(i * 9 + 2) / 75
			let end = Point(Double(10 + 45 * t), Double(80 - 60 * t))
			#expect(dashed.commands[i * 2 + 1] == .line(to: end))
		}
	}

	@Test func translatedDashesRetainTheirEndpointCoverage() throws {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100">
			<path d="M10 80L55 20L80 70" fill="none" stroke="black" stroke-width="10" stroke-dasharray="2 7"/>
			</svg>
			"""))
		let view = Canvas { context, size in
			context.translateBy(x: 26, y: 0)
			SVGCanvasRenderer(document: doc, size: size, options: .init(renderingMode: .original),
				animationTime: nil).render(in: &context)
		}
		let picture = try RegressionImage(view: view, scale: 1)
		#expect(picture[38, 81].alpha == 215)
		#expect(picture[38, 82].alpha == 10)
		#expect(picture[37, 81].alpha == 42)
	}

	@Test(arguments: [1, 2]) func maskEllipseProjectsItsLocalMidpointBeforeClipping(scale: Int) throws {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100">
			<defs><mask id="p" maskContentUnits="objectBoundingBox">
			<circle cx=".5" cy=".5" r=".4" fill="white"/></mask></defs>
			<rect x="10" y="12" width="74" height="70" mask="url(#p)"/>
			</svg>
			"""))
		let view = Canvas { context, size in
			context.translateBy(x: scale == 1 ? -28 : -35, y: 0)
			SVGCanvasRenderer(document: doc, size: size, options: .init(renderingMode: .original),
				animationTime: nil).render(in: &context)
		}
		let picture = try RegressionImage(view: view, scale: scale)
		if scale == 1 {
			#expect(picture[13, 19].alpha == 130)
			#expect(picture[24, 19].alpha == 130)
		} else {
			#expect(picture.devicePixel(x: 18, y: 38).alpha == 193)
			#expect(picture.devicePixel(x: 29, y: 38).alpha == 193)
		}
	}

	@Test func clippingKeepsOriginalContourClassification() throws {
		// The visible part looks convex, but the original mitered
		// stroke reverses vertical direction four times.
		let picture = try cropped(#"<path d="M10 80L55 20L80 70" fill="none" stroke="black" stroke-width="10"/>"#,
			clip: CGRect(x: 0, y: 0, width: 30, height: 100))
		#expect(picture[19, 75].alpha == 169)
		#expect(picture[28, 64].alpha == 13)
		#expect(picture[30, 63].alpha == 0)
	}

	@Test func cuttingThroughBothSidesOfABezierPreservesWinding() throws {
		let picture = try cropped(
			#"<path fill="none" stroke="red" stroke-width="5" d="M10 60L45 40C30 10 80 10 90 60L80 90"/>"#,
			clip: CGRect(x: 0, y: 0, width: 100, height: 56))
		#expect(picture[41, 37].red == 215)
		#expect(picture[56, 38].alpha == 0)
		#expect(picture[90, 60].alpha == 0)
	}

	@Test func hairlineKeepsOneSampleBeyondTheClip() throws {
		let picture = try cropped(#"<polyline points="10,10 80,20 60,90" stroke="red"/>"#,
			clip: CGRect(x: 28, y: 0, width: 72, height: 56))
		#expect(picture[30, 12].red == 147)
		#expect(picture[30, 12].alpha == 162)
		#expect(picture[27, 12].alpha == 0)
	}

	@Test func cuttingThroughAnOvalSplitsTheCurveAtTheViewport() throws {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100"><circle cx="30" cy="30" r="9.2"/></svg>
			"""))
		let view = Canvas { context, size in
			context.clip(to: SwiftUI.Path(CGRect(x: 0, y: 0, width: 100, height: 28)))
			SVGCanvasRenderer(document: doc, size: size, options: .init(renderingMode: .original),
				animationTime: nil).render(in: &context)
		}
		let clipped = try RegressionImage(view: view, scale: 2)
		#expect(clipped.devicePixel(x: 42, y: 53).alpha == 48)
		#expect(clipped.devicePixel(x: 77, y: 54).alpha == 140)
		#expect(clipped.devicePixel(x: 50, y: 56).alpha == 0)
	}

	@Test(arguments: [1, 2]) func rotatedEdgesAreClippedInDeviceSpace(scale: Int) throws {
		func paint(_ origin: String) throws -> RegressionImage {
			try RegressionImage("""
				<rect x="10" y="12" width="50" height="43" fill="#184889"
					  transform="rotate(35)" transform-origin="\(origin)"/>
				""", scale: scale)
		}
		let left = try paint("0 0"), top = try paint("50% 50%")
		if scale == 1 {
			#expect(left[0, 16].alpha == 88)
			#expect(left[0, 17].alpha == 216)
			#expect(left[3, 16].alpha == 16)
			#expect(top[36, 0].alpha == 249)
			#expect(top[45, 0].alpha == 133)
		} else {
			#expect(left.devicePixel(x: 0, y: 33).alpha == 32)
			#expect(left.devicePixel(x: 0, y: 34).alpha == 184)
			#expect(top.devicePixel(x: 71, y: 0).alpha == 24)
			#expect(top.devicePixel(x: 90, y: 0).alpha == 110)
		}
	}

	@Test(arguments: [1, 2]) func rotatedCircleUsesContinuousQuadraticEdges(scale: Int) throws {
		let image = try RegressionImage(#"<circle cx="30" cy="30" r="12" transform="rotate(18)"/>"#, scale: scale)
		if scale == 1 {
			#expect(image[15, 26].alpha == 162)
			#expect(image[10, 29].alpha == 157)
			#expect(image[8, 31].alpha == 26)
		} else {
			#expect(image.devicePixel(x: 35, y: 51).alpha == 16)
			#expect(image.devicePixel(x: 38, y: 51).alpha == 122)
			#expect(image.devicePixel(x: 42, y: 51).alpha == 48)
		}
		#expect(image[19, 38].alpha == 255)
		#expect(image[32, 38].alpha == 0)
	}

	@Test func integralEllipseTangentsStayMonotone() throws {
		let image = try RegressionImage(#"<ellipse cx="50" cy="50" rx="32" ry="23"/>"#, scale: 2)
		#expect(image.devicePixel(x: 87, y: 54).alpha == 0)
		#expect(image.devicePixel(x: 88, y: 54).alpha == 31)
		#expect(image.devicePixel(x: 89, y: 54).alpha == 62)
	}

	@Test(arguments: [1, 2]) func clippingToAnOvalMatchesTheSamePaintedOval(scale: Int) throws {
		for path in [#"<circle cx="50" cy="50" r="20"/>"#,
					 #"<ellipse cx="46.25" cy="45.75" rx="20" ry="15"/>"#,
					 #"<rect x="10" y="18" width="63" height="42" rx="8"/>"#] {
			let clipped = try RegressionImage("""
				<defs><clipPath id="crop">\(path)</clipPath></defs>
				<rect width="100" height="100" clip-path="url(#crop)"/>
				""", scale: scale)
			let painted = try RegressionImage(path, scale: scale)
			#expect(clipped.hasSamePixels(as: painted))
		}
	}

	@Test(arguments: [1, 2]) func diagonalEdgesAndShallowCorners(scale: Int) throws {
		let image = try RegressionImage(#"<polygon points="10,10 80,20 60,90"/>"#, scale: scale)
		if scale == 1 {
			#expect(image[10, 10].alpha == 158)
			#expect(image[11, 10].alpha == 201)
			#expect(image[13, 10].alpha == 128)
		} else {
			#expect(image[14, 10].alpha == 164)
			#expect(image[15, 10].alpha == 91)
		}
		#expect(image[45, 28].alpha == 255)
		#expect(image[5, 15].alpha == 0)
	}

	@Test(arguments: [1, 2]) func miterIsOneContinuousEdge(scale: Int) throws {
		let stroke = try RegressionImage("""
			<path d="M10 80L55 20L80 70" fill="none" stroke="black" stroke-width="4"/>
			""", scale: scale)
		#expect(stroke[54, 16].alpha == (scale == 1 ? 8 : 32))
		#expect(stroke[55, 16].alpha == (scale == 1 ? 84 : 41))
		#expect(stroke[55, 30].alpha == 0)
		#expect(stroke[55, 20].alpha == 255)
		if scale == 2 { #expect(stroke[57, 21].alpha == 255) }
		let diagonal = try RegressionImage(#"<path d="M5 10L45 80" stroke-width="8" stroke="red"/>"#, scale: scale)
		#expect(diagonal[8, 8].red == (scale == 1 ? 181 : 199))
		#expect(diagonal[8, 8].alpha == diagonal[8, 8].red)
	}

	@Test func markerCompositesUsingItsHostPaint() throws {
		let image = try RegressionImage("""
			<defs>
				<marker id="arrow" viewBox="0 0 10 10"><path d="M0 0L10 0L5 10Z" fill="context-fill"/></marker>
			</defs>
			<polyline points="10,80 55,20 80,70" fill="none" stroke="black" stroke-width="4" marker-mid="url(#arrow)"/>
			<line x1="20" y1="30" x2="40" y2="30" stroke="black" fill="red" stroke-width="4" marker-start="url(#arrow)"/>
			""", scale: 2)
		#expect(image[25, 34].red == 255)
		#expect(image[61, 25].red == 0)
		let colored = try RegressionImage("""
			<defs><marker id="arrow" viewBox="0 0 10 10">
				<path d="M0 0L10 0L5 10Z" fill="red"/>
			</marker></defs>
			<path d="M10 80L55 20L80 70" fill="none" stroke="black" stroke-width="4" marker-mid="url(#arrow)"/>
			""", scale: 2)
		#expect(colored.devicePixel(x: 124, y: 59).alpha == 94)
		#expect(colored.devicePixel(x: 124, y: 59).red == 64)
	}

	@Test(arguments: [1, 2]) func strokeCoverageScalesPaintAlphaOnce(scale: Int) throws {
		func paint(_ opacity: Double) throws -> RegressionImage {
			try RegressionImage("""
				<path d="M10 80L55 20L80 70" fill="none" stroke="black"
					  stroke-width="10" stroke-opacity="\(opacity)"/>
				""", scale: scale)
		}
		let opaque = try paint(1), translucent = try paint(0.25)
		let tip = opaque.devicePixel(x: 6 * scale, y: 77 * scale - 1)
		#expect(tip.alpha == 169)
		var mismatches = 0
		for y in 0..<(100 * scale) {
			for x in 0..<(100 * scale) {
				let value = Int(opaque.devicePixel(x: x, y: y).alpha)
				let actual = Int(translucent.devicePixel(x: x, y: y).alpha)
				if actual != (64 * (value + 1)) >> 8 { mismatches += 1 }
			}
		}
		#expect(mismatches == 0)
	}

	@Test(arguments: [1, 2]) func squareCapRetainsTheOriginalOuterVertex(scale: Int) throws {
		let image = try RegressionImage("""
			<path d="M10 80L55 20L80 70" fill="none" stroke="black"
				  stroke-width="10" stroke-linecap="square"/>
			""", scale: scale)
		if scale == 1 {
			#expect(image[5, 77].alpha == 96)
			#expect(image[4, 79].alpha == 213)
		} else {
			#expect(image.devicePixel(x: 75, y: 69).alpha == 169)
			#expect(image.devicePixel(x: 73, y: 71).alpha == 42)
		}
	}

	@Test(arguments: [1, 2]) func roundJoinsAndCapsFollowTheStrokeTangent(scale: Int) throws {
		let corner = try RegressionImage("""
			<path d="M10 80L55 20L80 70" fill="none" stroke="black"
				  stroke-width="10" stroke-linejoin="round"/>
			""", scale: scale)
		let line = try RegressionImage("""
			<path d="M14 30L80 35" fill="none" stroke="black" stroke-width="12"
				  stroke-linecap="round" stroke-linejoin="round"/>
			""", scale: scale)
		#expect(corner[55, 20].alpha == 255)
		#expect(corner[55, 14].alpha == 0)
		#expect(line[9, 30].alpha == 255)
		#expect(line[7, 30].alpha == 0)
		if scale == 1 {
			#expect(corner[52, 15].alpha == 60)
			#expect(corner[54, 15].alpha == 255)
			#expect(line[11, 24].alpha == 122)
		} else {
			#expect(corner.devicePixel(x: 106, y: 30).alpha == 77)
			#expect(corner.devicePixel(x: 103, y: 32).alpha == 105)
			#expect(line.devicePixel(x: 24, y: 48).alpha == 98)
		}
	}

	@Test(arguments: [1, 2]) func clippedCubicsKeepWindingAcrossViewportEdges(scale: Int) throws {
		func paint(_ d: String, _ transform: String) throws -> RegressionImage {
			try RegressionImage("""
				<rect width="100" height="100" fill="#f8fafc"/>
				<path transform="\(transform)" d="\(d)" fill="#111827"/>
				""", scale: scale)
		}
		let arch = try paint("M14 56C26 18 56 18 86 56Z", "translate(-36 -41)")
		let loop = try paint("M0 56 C120 156 -18 -49 90 37V90Z", "translate(44 48)")
		if scale == 1 {
			#expect(arch.devicePixel(x: 42, y: 6).red == 82)
			#expect(loop.devicePixel(x: 98, y: 63).red == 94)
		} else {
			#expect(arch.devicePixel(x: 74, y: 2).red == 88)
			#expect(loop.devicePixel(x: 188, y: 127).red == 132)
		}
	}

	@Test(arguments: [1, 2]) func cubicFillFollowsMonotoneEdgesThroughInflections(scale: Int) throws {
		func paint(_ d: String, paint: String = ##"fill="#111827""##) throws -> RegressionImage {
			try RegressionImage("""
				<rect width="100" height="100" fill="#f8fafc"/>
				<path d="\(d)" \(paint)/>
				""", scale: scale)
		}
		let arch = "M14 56 C26 18 56 18 86 56 Z"
		let plain = try paint(arch)
		let framed = try paint(arch, paint: ##"fill="#e5e7eb" stroke="#111827" stroke-width="4""##)
		let curve = try paint("M12 50C28 90 72 8 88 50V90H12Z")
		if scale == 1 {
			#expect(plain.devicePixel(x: 24, y: 36).red == 139)
			#expect(framed.devicePixel(x: 28, y: 35).red == 201)
			#expect(curve.devicePixel(x: 77, y: 38).red == 85)
		} else {
			#expect(plain.devicePixel(x: 94, y: 55).red == 187)
			#expect(framed.devicePixel(x: 132, y: 67).red == 229)
			#expect(curve.devicePixel(x: 83, y: 109).red == 62)
		}
	}

	@Test(arguments: [1, 2]) func squareCapsCarryTheReturningContourControl(scale: Int) throws {
		func paint(_ d: String) throws -> RegressionImage {
			try RegressionImage("""
				<rect width="100" height="100" fill="#f8fafc"/>
				<path d="\(d)" fill="none" stroke="#111827" stroke-width="6" stroke-linecap="square"/>
				""", scale: scale)
		}
		let curveFirst = try paint("M18 45Q45 80 66 40L80 60")
		let curveLast = try paint("M22 18 L50 40Q54 64 77 19")
		let subpaths = try paint("M20 40 A23 19 10 0 0 70 60L90 30M10 80H68")
		if scale == 1 {
			#expect(curveFirst.devicePixel(x: 22, y: 54).red == 182)
			#expect(curveLast.devicePixel(x: 21, y: 21).red == 179)
			#expect(subpaths.devicePixel(x: 15, y: 44).red == 199)
		} else {
			#expect(curveFirst.devicePixel(x: 45, y: 109).red == 218)
			#expect(curveLast.devicePixel(x: 46, y: 45).red == 100)
			#expect(subpaths.devicePixel(x: 31, y: 86).red == 226)
		}
	}

	@Test(arguments: [1, 2]) func ellipticalStrokesKeepTheirEndpointTangentsAtDeviceScale(scale: Int) throws {
		func paint(_ d: String) throws -> RegressionImage {
			try RegressionImage("""
				<rect width="100" height="100" fill="#f8fafc"/>
				<path d="\(d)" fill="none" stroke="#111827" stroke-width="6" stroke-linecap="round"/>
				""", scale: scale)
		}
		let arch = try paint("M8 58 A42 30 0 0 1 92 58")
		let bowl = try paint("M14 28 A34 16 0 1 0 82 28")
		if scale == 1 {
			#expect(bowl.devicePixel(x: 74, y: 34).red == 135)
		} else {
			#expect(arch.devicePixel(x: 182, y: 89).red == 160)
			#expect(bowl.devicePixel(x: 149, y: 68).red == 170)
		}
	}

	@Test(arguments: [1, 2]) func tangentOffsetsFollowQuadraticCubicAndArcCurves(scale: Int) throws {
		let examples = [
			("M20 50q30 -40 60 0", (56, 35, 63), (136, 85, 147)),
			("M10 50Q30 20 50 50t40 0", (39, 43, 194), (146, 120, 86)),
			("M20 50c10 -40 50 -40 60 0", (72, 41, 84), (81, 52, 199)),
			("M10 50C20 20 40 20 50 50s30 30 40 0", (20, 26, 165), (77, 52, 119)),
			("M20 50a30 30 0 0 0 60 0", (44, 75, 88), (39, 131, 113))
		]
		for (d, one, two) in examples {
			let image = try RegressionImage("""
				<path d="\(d)" stroke="black" stroke-width="8" fill="none"/>
				""", scale: scale)
			let (x, y, expected) = scale == 1 ? one : two
			let alpha = Int(image.devicePixel(x: x, y: y).alpha)
			#expect(alpha == expected, "\(d) at \(scale)×")
		}
	}

	@Test(arguments: [1, 2]) func newEdgesPreserveFractionalRowsAcrossContours(scale: Int) throws {
		func paint(_ d: String) throws -> RegressionImage {
			try RegressionImage("""
				<path d="\(d)" stroke="black" stroke-width="8" fill="none"/>
				""", scale: scale)
		}
		let arch = try paint("M20 50a30 30 0 0 1 60 0")
		let joined = try paint("M20 50a30 30 0 0 1 60 0 M20 62q30 40 60 0")
		let cubic = try paint("M20 50c10 -40 50 -40 60 0")
		if scale == 1 {
			#expect(arch[38, 26].alpha == 204)
			#expect(cubic[29, 24].alpha == 131)
		} else {
			#expect(arch.devicePixel(x: 51, y: 52).alpha == 141)
		}
		#expect(joined[50, 20].alpha == 255)
		#expect(joined[50, 82].alpha == 255)
		#expect(joined[50, 50].alpha == 0)
	}

	@Test(arguments: [1, 2]) func thinPolylineBlendsOverItsOwnFill(scale: Int) throws {
		let image = try RegressionImage(#"<polyline points="10,10 80,20 60,90" stroke="red"/>"#, scale: scale)
		if scale == 1 {
			#expect(image[10, 9].red == 108)
			#expect(image[10, 10].alpha == 213)
			#expect(image[11, 10].alpha == 239)
			#expect(image[79, 20].alpha == 246)
		} else {
			#expect(image.devicePixel(x: 159, y: 40).alpha == 254)
			#expect(image.devicePixel(x: 158, y: 43).alpha == 254)
			#expect(image.devicePixel(x: 158, y: 43).red == 252)
		}
		#expect(image[40, 35].alpha == 255)
		#expect(image[40, 35].red == 0)
	}

	@Test(arguments: [1, 2]) func dashEndpointsStayOnTheOriginalBezier(scale: Int) throws {
		func paint(_ d: String, cap: String = "butt", dots: Bool = false) throws -> RegressionImage {
			try RegressionImage("""
				<path d="\(d)" fill="none" stroke="#111827" stroke-width="\(dots ? 6 : 4)"
					  stroke-dasharray="\(dots ? "0 10" : "7 5")" stroke-linecap="\(cap)"/>
				""", scale: scale)
		}
		let quad = try paint("M12 72Q24 10 84 54")
		let cubic = try paint("M10 60C26 12 82 24 83 77", cap: "round")
		let dots = try paint("M12 20C25 80 67 5 83 63", cap: "square", dots: true)
		if scale == 1 {
			#expect(quad[12, 64].alpha == 138)
			#expect(cubic[18, 41].alpha == 228)
			#expect(dots[83, 55].alpha == 0)
		} else {
			#expect(quad.devicePixel(x: 165, y: 105).alpha == 211)
			#expect(cubic.devicePixel(x: 155, y: 111).alpha == 193)
			#expect(dots.devicePixel(x: 34, y: 64).alpha == 255)
		}
	}

	@Test(arguments: [1, 2]) func dashEndpointsAreMeasuredAlongTheCenterline(scale: Int) throws {
		func paint(_ pattern: String, _ width: Int, _ phase: Int) throws -> RegressionImage {
			try RegressionImage("""
				<path d="M10 80L55 20L80 70" fill="none" stroke="black" stroke-width="\(width)"
					  stroke-dasharray="\(pattern)" stroke-dashoffset="\(phase)"/>
				""", scale: scale)
		}
		let short = try paint("2 7", 10, 0)
		let staggered = try paint("6 4", 4, 5)
		if scale == 1 {
			#expect(short[39, 45].alpha == 219)
			#expect(staggered[12, 80].alpha == 8)
		} else {
			#expect(short.devicePixel(x: 76, y: 89).alpha == 218)
			#expect(staggered.devicePixel(x: 19, y: 156).alpha == 8)
		}
		let repeated = try paint("6 4 6 4", 4, -5)
		#expect(staggered.hasSamePixels(as: repeated))
	}

	@Test(arguments: [1, 2]) func closeReturnsToTheStartAndKeepsTheNextLine(scale: Int) throws {
		let image = try RegressionImage("""
			<path d="M10 60L45 40 Z L80 90" fill="none" stroke="red" stroke-width="5"/>
			""", scale: scale)
		if scale == 1 {
			#expect(image[45, 40].alpha == 70)
			#expect(image[46, 41].alpha == 1)
		} else {
			#expect(image.devicePixel(x: 90, y: 80).alpha == 74)
			#expect(image.devicePixel(x: 91, y: 82).alpha == 115)
		}
		#expect(image[45, 75].red == 255)
		#expect(image[63, 65].alpha == 0)
	}

	@Test func insideJoinUsesTheOriginalVertex() throws {
		let image = try RegressionImage("""
			<path d="M10 80L55 20L80 70" fill="none" stroke="black" stroke-width="10"/>
			""", scale: 1)
		#expect(image[61, 22].alpha == 216)
	}

	@Test(arguments: [1, 2]) func holesOpenContoursAndClippedNegativeCoordinates(scale: Int) throws {
		let image = try RegressionImage("""
			<path d="M-20 0L45 5V85H-20Z M10 15H35V60H10Z" fill-rule="evenodd"/>
			<path d="M50 0L110 0L110 90H50Z M60 10H85V60H60Z" fill="red" opacity=".5"/>
			""", scale: scale)
		#expect(image[0, 15].alpha == 255)
		#expect(image[30, 25].alpha == 0)
		#expect((127...128).contains(image[70, 30].alpha))
		#expect(image[70, 30] == image[95, 85])
		#expect(image[95, 95].alpha == 0)
	}
}
