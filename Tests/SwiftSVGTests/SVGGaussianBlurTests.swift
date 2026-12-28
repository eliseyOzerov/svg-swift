import CoreGraphics
import Foundation
@testable import SwiftSVG
import SwiftUI
import Testing

@MainActor
struct SVGGaussianBlurTests {
	// The verifier's 120 × 80 gallery specimen. The scanline crosses
	// straight edges at x=32 and x=88, well away from rounded corners.
	private func gallery(_ deviation: Int?) -> String {
		let filter = deviation == nil ? "" : #" filter="url(#f)""#
		return """
		<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 80">
			<rect width="120" height="80" fill="#f8fafc"/>
			<defs>
				<filter id="f" x="-40%" y="-40%" width="180%" height="180%" filterUnits="objectBoundingBox" primitiveUnits="userSpaceOnUse">
					<feGaussianBlur stdDeviation="\(deviation ?? 5)"/>
				</filter>
			</defs>
			<rect id="source" x="32" y="20" width="56" height="40" rx="12" fill="#111827"\(filter)/>
		</svg>
		"""
	}

	@Test(arguments: [1, 2])
	func compositingOverThePreviousSiblingIsIndependentOfTheContainer(scale: Int) throws {
		let filter = """
			<filter id="soften" x="-40%" y="-40%" width="180%" height="180%">
				<feGaussianBlur stdDeviation="5"/>
			</filter>
			"""
		let pair = """
			<rect width="100" height="100" fill="#f8fafc"/>
			<rect x="22" y="30" width="56" height="40" rx="12" fill="#111827" filter="url(#soften)"/>
			"""
		let defs = "<defs>\(filter)<g id=\"tile\">\(pair)</g></defs>"
		let root = try RegressionImage(defs + pair, scale: scale)
		for body in ["<g>\(pair)</g>", "<svg width=\"100\" height=\"100\">\(pair)</svg>", "<use href=\"#tile\"/>"] {
			let nested = try RegressionImage(defs + body, scale: scale)
			#expect(nested.hasSamePixels(as: root))
		}
	}

	@Test func resolvesBlurOnSource() throws {
		let document = try #require(SVGParser().parse(gallery(5)))
		let id = try #require(document.element(id: "source")?.attributes?.filterID)
		#expect(id == "f")
		let definition = try #require(document.defs.filters[id])
		#expect(definition.primitiveUnits == .userSpaceOnUse)
		#expect(definition.primitives == [.gaussianBlur(stdDeviationX: 5, stdDeviationY: 5)])
	}

	@Test(arguments: [1, 2])
	func zeroDeviationPreservesSource(scale: Int) throws {
		let sharp = try render(gallery(nil), scale: scale)
		let zero = try render(gallery(0), scale: scale)
		#expect(sharp == zero)
		#expect(sharp[30 * scale] > 240)
		#expect(sharp[34 * scale] < 30)
	}

	@Test(arguments: [1, 2])
	func blurSpreadsAcrossBothAxes(scale: Int) throws {
		let sharp = try render(gallery(nil), scale: scale)
		let blurred = try render(gallery(5), scale: scale)
		let vertical = try render(gallery(5), scale: scale, vertical: true)
		// Check an actual gradient at two user units either side of each
		// boundary. A one-pixel antialias fringe cannot meet this condition.
		for x in [30, 90] {
			#expect(blurred[x * scale] < sharp[x * scale] - 30)
		}
		for x in [34, 86] {
			#expect(blurred[x * scale] > sharp[x * scale] + 30)
		}
		#expect(blurred[30 * scale] > blurred[34 * scale])
		#expect(blurred[90 * scale] > blurred[86 * scale])
		for y in [18, 62] {
			#expect(vertical[y * scale] < sharp[4 * scale] - 30)
		}
		for y in [22, 58] {
			#expect(vertical[y * scale] > sharp[60 * scale] + 30)
		}
		#expect(blurred[60 * scale] < 30)
		#expect(blurred[4 * scale] == sharp[4 * scale])
	}

	// Verifier row 346. The alpha two units outside the left edge
	// increases as the standard deviation increases from 1 to 2.
	@Test(arguments: [1, 2])
	func widerBlurSpreadsMoreAlpha(scale: Int) throws {
		func sample(_ deviation: Int) throws -> Int {
			let svg = """
			<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
				<defs><filter id="f"><feGaussianBlur stdDeviation="\(deviation)"/></filter></defs>
				<rect width="74" height="70" x="10" y="12" filter="url(#f)"/>
			</svg>
			"""
			let alpha = try render(svg, scale: scale, width: 100, height: 100, time: 0.6, channel: 3)
			#expect(alpha[50 * scale] == 255)
			#expect(alpha[0] == 0)
			return alpha[8 * scale]
		}
		let narrow = try sample(1)
		let wide = try sample(2)
		#expect(narrow > 0)
		#expect(wide > narrow + 15)
		#expect(wide < 128)
	}

	private func specimen(_ primitive: String = #"<feGaussianBlur stdDeviation="3"/>"#,
						  region: String = "", stroke: String = "", sibling: String = "") -> String {
		"""
		<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 80">
			<defs><filter id="f" \(region)>\(primitive)</filter></defs>
			<rect x="30" y="20" width="60" height="40" fill="black" \(stroke) filter="url(#f)"/>
			\(sibling)
		</svg>
		"""
	}

	@Test(arguments: [1, 2])
	func clipsToDefaultAndExplicitFilterRegions(scale: Int) throws {
		let standard = try render(specimen(), scale: scale, channel: 3)
		let expanded = try render(specimen(region: #"x="-50%" width="2""#), scale: scale, channel: 3)
		#expect(standard[23 * scale] == 0)
		#expect(standard[25 * scale] > 0)
		#expect(expanded[23 * scale] > 0)

		let region = #"x="25%" y="0.25" width="0.5" height="50%""#
		let horizontal = try render(specimen(region: region), scale: scale, channel: 3)
		let vertical = try render(specimen(region: region), scale: scale, channel: 3, vertical: true)
		#expect(horizontal[44 * scale] == 0)
		#expect(horizontal[60 * scale] == 255)
		#expect(horizontal[75 * scale] == 0)
		#expect(vertical[29 * scale] == 0)
		#expect(vertical[40 * scale] == 255)
		#expect(vertical[50 * scale] == 0)
		let empty = try render(specimen(region: #"width="0""#), scale: scale, channel: 3)
		#expect(empty.allSatisfy { $0 == 0 })
	}

	@Test(arguments: [1, 2])
	func filtersCombinedPaintAndLeavesSiblingSharp(scale: Int) throws {
		let source = specimen(#"<feGaussianBlur in="SourceGraphic" stdDeviation="3 3"/>"#,
			region: #"x="-50%" width="200%""#, stroke: #"stroke="black" stroke-width="8""#,
			sibling: #"<rect x="104" y="20" width="8" height="40"/>"#)
		let alpha = try render(source, scale: scale, channel: 3)
		// The union of the opaque fill and stroke starts at x=26.
		// Blurring them separately would leave a dip near x=32.
		#expect(alpha[24 * scale] > 25)
		#expect(alpha[26 * scale] < 190)
		#expect(alpha[32 * scale] > 243)
		#expect(alpha[104 * scale - 1] == 0)
		#expect(alpha[104 * scale] == 255)
	}

	@Test(arguments: [1, 2])
	func scalesBlurWithViewBox(scale: Int) throws {
		let normal = try render(specimen(), scale: scale, channel: 3)
		let doubled = try render(specimen(), scale: scale, width: 240, height: 160, channel: 3)
		let transition = normal.filter { (25...230).contains($0) }.count
		let enlarged = doubled.filter { (25...230).contains($0) }.count
		#expect(transition > 0)
		#expect(abs(enlarged - 2 * transition) <= 4)
	}

	@Test(arguments: [1, 2])
	func eachAxisUsesItsOwnDeviation(scale: Int) throws {
		// Isolate each pass at the centerline, far from the other edges.
		// This includes the formerly unsupported 3 4 pair.
		func ramp(_ sigma: String, vertical: Bool) throws -> [Int] {
			let source = specimen("<feGaussianBlur stdDeviation=\"\(sigma)\"/>",
				region: #"x="-30%" y="-50%" width="160%" height="200%""#)
			return try render(source, scale: scale, channel: 3, vertical: vertical)
		}
		for (x, y) in [(1, 3), (3, 1), (3, 4), (0, 3), (2, 0)] {
			let pair = "\(x) \(y)"
			let horizontal = try ramp(pair, vertical: false)
			let vertical = try ramp(pair, vertical: true)
			let singleX = try ramp(String(x), vertical: false)
			let singleY = try ramp(String(y), vertical: true)
			#expect(horizontal == singleX)
			#expect(vertical == singleY)
		}
	}

	@Test(arguments: [1, 2])
	func unsupportedGraphsRetainUnfilteredPaint(scale: Int) throws {
		let sharp = try render(specimen(#"<feGaussianBlur/>"#), scale: scale, channel: 3)
		let cases = [
			specimen(#"<feGaussianBlur stdDeviation="3"/><feOffset dx="2"/>"#),
			specimen(#"<feGaussianBlur stdDeviation="3" in="SourceAlpha"/>"#),
			specimen(#"<feGaussianBlur stdDeviation="3" edgeMode="duplicate"/>"#),
			specimen(#"<feGaussianBlur stdDeviation="3" width="50%"/>"#),
			specimen(#"<feGaussianBlur stdDeviation="3 4" edgeMode="wrap"/>"#),
			specimen(region: #"primitiveUnits="objectBoundingBox""#),
			specimen(region: #"filterUnits="userSpaceOnUse""#)
		]
		for svg in cases {
			let actual = try render(svg, scale: scale, channel: 3)
			#expect(actual == sharp, "Unexpected partial filter: \(svg)")
		}
	}

	@Test(arguments: [1, 2])
	func matchesTransparentEdgeAndCorner(scale: Int) throws {
		// Isolate a black rectangle on transparent pixels. Integer device
		// coordinates avoid paint and antialiasing differences at the edge.
		let source = specimen(#"<feGaussianBlur stdDeviation="1"/>"#)
		let alpha = try render(source, scale: scale, channel: 3)
		let edge = 30 * scale
		let ramp = scale == 1 ? [0, 21, 85, 170, 234, 255] : [3, 13, 32, 64, 105, 150, 191, 223, 242, 252]
		let start = edge - ramp.count / 2
		#expect(Array(alpha[start..<(start + ramp.count)]) == ramp)
		// At 1× the second axis has a half-integer tie, rounded down.
		let corner = try render(source, scale: scale, channel: 3, sampleRow: 20 * scale + 1)
		#expect(corner[edge + 1] == (scale == 1 ? 214 : 143))
	}

	@Test(arguments: [1, 2])
	func preservesTransformedPositionAndOpacity(scale: Int) throws {
		let svg = """
		<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 80">
			<defs><filter id="f"><feGaussianBlur stdDeviation="2"/></filter></defs>
			<path transform="translate(15 5)" d="M5 5 H35 V25 H5 Z" fill="red" opacity="0.5" filter="url(#f)"/>
		</svg>
		"""
		let top = try render(svg, scale: scale, channel: 3, sampleRow: 20 * scale)
		let bottom = try render(svg, scale: scale, channel: 3, sampleRow: 60 * scale)
		#expect((126...129).contains(top[35 * scale]))
		#expect(top[19 * scale] > 0)
		#expect(top[15 * scale] == 0)
		#expect(bottom.allSatisfy { $0 == 0 })
	}

	@Test(arguments: [1, 2])
	func matchesLinearRGBOverOpaqueBackground(scale: Int) throws {
		// Frozen Chromium gallery samples along the straight edge and center.
		// Each row includes the transition where a linear channel rounds to 1.
		let expected = scale == 1
			? [[174, 134, 125, 86, 13], [185, 146, 126, 86, 22], [186, 153, 138, 104, 38]]
			: [[176, 139, 130, 93, 13], [186, 151, 131, 93, 22], [188, 157, 142, 106, 38]]
		for channel in 0..<3 {
			let row = try render(gallery(5), scale: scale, channel: channel)
			let samples = [29, 31, 32, 34, 60].map { row[$0 * scale] }
			#expect(samples == expected[channel])
		}
	}

	@Test(arguments: [1, 2])
	func matchesChromiumAtRoundedCorners(scale: Int) throws {
		// Frozen gallery scanlines cross the curve and the low-alpha tail.
		let blue = try render(gallery(5), scale: scale, channel: 2, sampleRow: 22 * scale)
		let red = try render(gallery(4), scale: scale, channel: 0, sampleRow: 55 * scale)
		let top = scale == 1
			? [226, 217, 206, 195, 188, 176, 164, 153, 146, 137]
			: [227, 219, 210, 199, 189, 182, 171, 160, 150, 145]
		let bottom = scale == 1
			? [84, 94, 108, 122, 138, 145, 161, 178, 193, 206]
			: [70, 80, 94, 110, 127, 146, 155, 173, 191, 206]
		#expect((30..<40).map { blue[$0 * scale] } == top)
		#expect((80..<90).map { red[$0 * scale] } == bottom)
	}

	@Test func twoScaleCornerUsesTheContributingFilterArea() throws {
		// Red channel at the same device coordinates in both the
		// frozen gallery and an independently captured standalone SVG.
		let small = try render(gallery(4), scale: 2, sampleRow: 47)
		let large = try render(gallery(5), scale: 2, sampleRow: 46)
		#expect(small[56] == 235)
		#expect(small[76] == 104)
		#expect(large[63] == 195)
	}

	private func clippedImage(_ svg: String, clip: CGRect, scale: Int) throws -> RegressionImage {
		let doc = try #require(SVGParser().parse(svg))
		let view = Canvas { context, _ in
			context.clip(to: SwiftUI.Path(clip))
			SVGCanvasRenderer(document: doc, size: CGSize(width: 120, height: 80),
				options: .init(renderingMode: .original), animationTime: nil).render(in: &context)
		}
		return try RegressionImage(view: view, scale: scale)
	}

	@Test func clippedOutputStillSamplesTheSourceOutsideTheClip() throws {
		let clipped = try clippedImage(gallery(5), clip: CGRect(x: 0, y: 0, width: 36, height: 55), scale: 2)
		// Browser tiles keep a sampling margin. Clipping the input at
		// the visible edge would bleach the last few columns.
		#expect(clipped.devicePixel(x: 56, y: 49).blue == 226)
		#expect(clipped.devicePixel(x: 64, y: 62).blue == 151)
		#expect(clipped.devicePixel(x: 70, y: 56).red == 108)
		#expect(clipped.devicePixel(x: 68, y: 108).red == 147)
		#expect(clipped.devicePixel(x: 72, y: 56).alpha == 0)
	}

	@Test func filterInputPreservesCornerCoordinatesWhenClippedFromEitherSide() throws {
		// Independent Chromium captures of different radii. One window
		// cuts the input contour. The other only moves the input origin.
		let geometry = #"x="32" y="20" width="56" height="40" rx="12""#
		let small = gallery(3).replacingOccurrences(of: geometry,
			with: #"x="26" y="17" width="68" height="46" rx="10""#)
		let left = try clippedImage(small, clip: CGRect(x: 0, y: 0, width: 30, height: 80), scale: 1)
		#expect(left.devicePixel(x: 28, y: 25).green == 86)
		#expect(left.devicePixel(x: 30, y: 25).alpha == 0)

		let large = gallery(4).replacingOccurrences(of: geometry,
			with: #"x="26" y="18" width="70" height="42" rx="16""#)
		let whole = try render(large, scale: 1, sampleRow: 49)
		#expect(whole[89] == 50)
		let right = try clippedImage(large, clip: CGRect(x: 35, y: 0, width: 85, height: 80), scale: 2)
		#expect(right.devicePixel(x: 181, y: 62).blue == 68)
		#expect(right.devicePixel(x: 69, y: 62).alpha == 0)
	}

	@Test(arguments: [1, 2])
	func compositingUsesTheVisibleFilterRegionWhenWiderThanTheViewport(scale: Int) throws {
		let image = try RegressionImage("""
			<rect width="100" height="100" fill="#f8fafc"/>
			<defs><filter id="f" x="-40%" y="-40%" width="180%" height="180%">
			  <feGaussianBlur stdDeviation="4"/>
			</filter></defs>
			<rect x="32" y="20" width="56" height="40" rx="12" filter="url(#f)" fill="#111827"/>
			""", scale: scale)
		#expect(image.devicePixel(x: 55 * scale, y: 19 * scale).blue == (scale == 1 ? 154 : 161))
		#expect(image.devicePixel(x: 34 * scale, y: 44 * scale).green == 84)
	}

	@Test func coverageStaysInsideOpaqueAlignedCorners() {
		let paint = SIMD4<UInt8>(255, 64, 0, 255)
		let shape = CGRect(x: 2, y: 1, width: 18, height: 14)
		func raster(_ bounds: CGRect, _ rx: Double, _ ry: Double) -> [SIMD4<UInt8>] {
			var pixels = [SIMD4<UInt8>](repeating: paint, count: 24 * 16)
			pixels.withUnsafeMutableBufferPointer {
				SVGRoundedCoverage.apply(to: $0, stride: 24, shape: bounds, origin: .zero, rx: rx, ry: ry)
			}
			return pixels
		}
		let aligned = raster(shape, 7, 7)
		for i in aligned.indices {
			let x = i % 24, y = i / 24
			if !(2..<20).contains(x) || !(1..<15).contains(y) || (9..<13).contains(x) {
				#expect(aligned[i] == paint)
			}
			#expect(aligned[i].x == aligned[i].w)
			#expect(aligned[i].y <= aligned[i].w)
		}
		for y in [1, 14] {
			for x in [2, 19] { #expect(aligned[y * 24 + x] == .zero) }
		}
		for original in [raster(shape, 4, 7), raster(shape, 4.5, 4.5),
			raster(shape.offsetBy(dx: 0.5, dy: 0), 7, 7), raster(shape.offsetBy(dx: -3, dy: 0), 7, 7)] {
			#expect(original.allSatisfy { $0 == paint })
		}
	}

	@Test(arguments: [1, 2])
	func doesNotFlattenPartialOrObscuredBackgrounds(scale: Int) throws {
		let partial = gallery(5).replacingOccurrences(of: #"width="120""#, with: #"width="20""#)
		let alpha = try render(partial, scale: scale, channel: 3)
		#expect(alpha[90 * scale] > 0 && alpha[90 * scale] < 128)
		#expect(alpha[105 * scale] == 0)

		let obscured = gallery(5).replacingOccurrences(of: "<defs>", with:
			#"<circle cx="25" cy="40" r="5" fill="red"/><defs>"#)
		let green = try render(obscured, scale: scale, channel: 1)
		#expect(green[25 * scale] < 10)
	}

	// Center scanline from the same offscreen sRGB pipeline as Snapshot.swift.
	private func render(_ svg: String, scale: Int, width: Int = 120, height: Int = 80,
						time: Double = 0, channel: Int = 0, vertical: Bool = false, sampleRow: Int? = nil) throws -> [Int] {
		let document = try #require(SVGParser(languagePreferences: ["en-US", "en"]).parse(svg))
		let factor = CGFloat(scale)
		let view = SVG(document, options: .init(animationTime: time)).preservingOriginalColors()
			.frame(width: CGFloat(width), height: CGFloat(height))
			.environment(\.colorScheme, .light)
			.environment(\.locale, Locale(identifier: "en_US"))
			.environment(\.displayScale, factor)
		let renderer = ImageRenderer(content: view)
		renderer.scale = factor
		let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
		let w = width * scale, h = height * scale
		let context = try #require(CGContext(data: nil, width: w, height: h,
			bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
			bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
		context.scaleBy(x: factor, y: factor)
		var rendered = false
		renderer.render(rasterizationScale: factor) { size, draw in
			#expect(size == CGSize(width: width, height: height))
			draw(context)
			rendered = true
		}
		try #require(rendered)
		let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
		return withExtendedLifetime(context) {
			(0..<(vertical ? h : w)).map { position in
				let pixel = vertical ? position * w + w / 2 : (sampleRow ?? h / 2) * w + position
				return Int(bytes[pixel * 4 + channel])
			}
		}
	}
}
