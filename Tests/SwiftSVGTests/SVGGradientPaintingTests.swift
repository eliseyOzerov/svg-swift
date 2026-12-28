import Testing
import struct SwiftUI.Canvas
@testable import SwiftSVG

@MainActor
struct SVGGradientPaintingTests {
	private let colors = #"<stop stop-color="red"/><stop offset="1" stop-color="blue"/>"#
	private let steps = #"<stop offset=".5" stop-color="red"/><stop offset=".5" stop-color="blue"/>"#
	private let shape = #"<rect x="10" y="30" width="80" height="40" fill="url(#ink)"/>"#

	@Test(arguments: [1, 2]) func gradientOpacityCompositesBeforeRounding(scale: Int) throws {
		let image = try RegressionImage("""
			<rect width="100" height="100" fill="#f8fafc"/>
			<defs><linearGradient id="g"><stop stop-color="#ef4444" stop-opacity=".1"/>
			<stop offset="1" stop-color="#ef4444"/></linearGradient></defs>
			<rect width="100" height="100" fill="url(#g)"/>
			""", scale: scale)
		#expect(image.devicePixel(x: 0, y: 2 * scale) == .init(red: 247, green: 231,
			blue: scale == 1 ? 232 : 233, alpha: 255))
		#expect(image.devicePixel(x: 20, y: 2 * scale) == (scale == 1
			? .init(red: 245, green: 198, blue: 199, alpha: 255)
			: .init(red: 246, green: 215, blue: 216, alpha: 255)))
	}

	@Test func gradientColorSpaceAppliesBeforeAlphaCompositing() throws {
		for scale in 1...2 {
			let gray = #"<stop/><stop offset="1" stop-color="white"/>"#
			for attribute in [#"color-interpolation="linearRGB""#, #"style="color-interpolation:linearRGB""#] {
				let linear = try RegressionImage("""
					<defs><linearGradient id="ink" \(attribute)>\(gray)</linearGradient></defs>\(shape)
					""", scale: scale)
				#expect((187...190).contains(linear[50, 50].red))
				#expect(linear[50, 50].green == linear[50, 50].red)
				#expect(linear[50, 28].alpha == 0)
			}
			let transparent = try RegressionImage("""
				<defs><linearGradient id="ink"><stop stop-color="red" stop-opacity="0"/>
				<stop offset="1" stop-color="blue"/></linearGradient></defs>\(shape)
				""", scale: scale)
			let middle = transparent[50, 50]
			#expect((62...66).contains(middle.red))
			#expect((64...68).contains(middle.blue))
			#expect((128...131).contains(middle.alpha))
		}
	}

	@Test func linearLightTransferAndHalfwayAlphaUseDevicePrecision() throws {
		let ramp = """
			<defs><linearGradient id="ink" color-interpolation="linearRGB">
			<stop/><stop offset="1" stop-color="white"/></linearGradient></defs>
			<rect width="100" height="100" fill="url(#ink)"/>
			"""
		let one = try RegressionImage(ramp, scale: 1)
		let two = try RegressionImage(ramp, scale: 2)
		#expect(one[17, 2].red == 117)
		#expect(two.devicePixel(x: 123, y: 0).green == 207)

		let alpha = try RegressionImage("""
			<defs><linearGradient id="p"><stop stop-opacity=".2"/>
			<stop offset="1" stop-color="red"/></linearGradient></defs>
			<rect width="74" height="70" x="10" y="12" fill="url(#p)"/>
			""", scale: 2)
		// 1/8 through this ramp has an opacity of .3, or 76.5 bytes.
		#expect(alpha.devicePixel(x: 38, y: 24).alpha == 76)
	}

	@Test func diagonalAxisStaysAlignedAfterTileTranslation() throws {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100">
			<defs><linearGradient id="p" y1=".7">\(colors)</linearGradient></defs>
			<rect x="10" y="12" width="74" height="70" fill="url(#p)"/>
			</svg>
			"""))
		let view = Canvas { context, size in
			context.translateBy(x: -28, y: 19)
			SVGCanvasRenderer(document: doc, size: size, options: .init(renderingMode: .original),
				animationTime: nil).render(in: &context)
		}
		let image = try RegressionImage(view: view, scale: 2)
		#expect(image.devicePixel(x: 35, y: 68).red == 94)
	}

	@Test func radialCirclesHonorFocusAndObjectAspectRatio() throws {
		for scale in 1...2 {
			let paint = try RegressionImage("""
				<defs><radialGradient id="ink" fx=".75" fy=".25">\(steps)</radialGradient></defs>\(shape)
				""", scale: scale)
			// At t=.5, the disk is centered at (60,45) with radii (20,10).
			#expect(paint[60, 36].red == 255)
			#expect(paint[60, 56].blue == 255)
			#expect(paint[78, 45].red == 255)
			#expect(paint[39, 45].blue == 255)
			#expect(paint[81, 45].blue == 255)
		}
	}

	@Test func radialSamplingUsesOneDeviceToGradientProjection() throws {
		func paint(_ options: String, scale: Int) throws -> RegressionImage {
			try RegressionImage("""
				<defs><radialGradient id="ink" \(options)>\(colors)</radialGradient></defs>
				<rect width="74" height="70" x="10" y="12" fill="url(#ink)"/>
				""", scale: scale)
		}
		let plain = try paint("", scale: 1)
		let eccentric = try paint(#"fx=".2""#, scale: 2)
		let concentric = try paint(#"fr=".2""#, scale: 2)
		#expect(plain[21, 62].red == 46)
		#expect(eccentric.devicePixel(x: 53, y: 106).blue == 49)
		#expect(eccentric.devicePixel(x: 103, y: 143).red == 61)
		#expect(concentric.devicePixel(x: 47, y: 100).red == 155)
	}

	@Test func shrinkingRadialGradientAndReversedStops() throws {
		for scale in 1...2 {
			let paint = try RegressionImage("""
				<defs><radialGradient id="ink" fr=".55" r=".2">\(colors)</radialGradient></defs>\(shape)
				""", scale: scale)
			#expect(paint[50, 50].blue == 255)
			#expect(paint[10, 31].red == 255)
			#expect((105...135).contains(paint[79, 50].red))
		}
	}

	@Test func gradientTransformPrecedesBoundingBoxAndSpread() throws {
		for scale in 1...2 {
			let paint = try RegressionImage("""
				<defs><linearGradient id="ink" x2=".5" gradientTransform="rotate(90)" spreadMethod="reflect">
				\(steps)</linearGradient></defs>\(shape)
				""", scale: scale)
			#expect(paint[20, 35].red == 255)
			#expect(paint[20, 44].blue == 255)
			#expect(paint[70, 55].blue == 255)
			#expect(paint[70, 65].red == 255)
		}
	}

	@Test func gradientReferencesUseLocalStopsAndRejectLoops() throws {
		let image = try RegressionImage("""
			<defs><linearGradient id="ink" href="#from"/><radialGradient id="from">\(colors)</radialGradient>
			<linearGradient id="x" href="#y"/><linearGradient id="y" href="#x"/></defs>\(shape)
			<rect x="0" y="75" width="100" height="20" fill="url(#x)"/>
			""", scale: 1)
		#expect(image[14, 50].red > 230)
		#expect(image[86, 50].blue > 230)
		#expect(image[50, 80].alpha == 0)
	}
}
