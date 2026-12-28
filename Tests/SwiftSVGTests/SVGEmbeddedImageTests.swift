import Foundation
import struct SwiftUI.Canvas
@testable import SwiftSVG
import Testing

@MainActor struct SVGEmbeddedImageTests {
	// Two opaque pixels, red and blue.
	private let png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAD0lEQVR4nGP4z8DAwPAfAAcAAf9+CLHQAAAAAElFTkSuQmCC"

	@Test(arguments: [1, 2]) func localBitmapAndPixelSampling(scale: Int) throws {
		let image = try RegressionImage("""
			<image width="100%" height="50%" href="\(png)"/>
			<image y="50" width="100" height="50" style="image-rendering:pixelated" href="\(png)"/>
			""", scale: scale)
		#expect(image[0, 0].red == 255)
		#expect(image[99, 49].blue == 255)
		#expect(image[50, 25].red == 127)
		#expect(image[50, 25].blue == 127)
		#expect(image[49, 60].red == 255)
		#expect(image[50, 60].blue == 255)
	}

	@Test func translatedBitmapRestartsAtTheFirstVisibleSample() throws {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100"><image width="80" height="40" href="\(png)"/></svg>
			"""))
		let view = Canvas { context, size in
			context.translateBy(x: -28, y: 0)
			SVGCanvasRenderer(document: doc, size: size, options: .init(renderingMode: .original),
				animationTime: nil).render(in: &context)
		}
		let picture = try RegressionImage(view: view, scale: 1)
		#expect(picture[4, 20].red == 191)
		#expect(picture[4, 20].blue == 63)
		#expect(picture[52, 20].alpha == 0)
	}

	@Test(arguments: [1, 2]) func imageViewportAndClip(scale: Int) throws {
		let body = """
			<defs><clipPath id="window"><rect width="35" height="70"/></clipPath></defs>
			<image width="50" height="100" href="\(png)" clip-path="url(#window)"/>
			<image transform="translate(50,0)" width="50" height="100" opacity=".5"
				preserveAspectRatio="none" href="\(png)"/>
			"""
		let image = try RegressionImage(body, scale: scale)
		#expect(image[10, 4].alpha == 0)
		#expect(image[10, 50].red == 255)
		#expect(image[44, 50].alpha == 0)
		#expect(image[94, 10].blue == 128)
	}

	@Test(arguments: [1, 2]) func referencedFilterGraphicUsesPrimitiveOrigin(scale: Int) throws {
		let image = try RegressionImage("""
			<defs><rect id="paint" x="7" y="12" width="28" height="35" fill="lime"/>
			<filter id="f" filterUnits="userSpaceOnUse" x="20" y="10" width="30" height="40">
				<feImage href="#paint"/>
			</filter></defs>
			<rect x="10" y="12" width="45" height="60" filter="url(#f)" fill="red"/>
			""", scale: scale)
		#expect(image[24, 25].alpha == 0)
		#expect(image[28, 23].green == 255)
		#expect(image[49, 48].green == 255)
		#expect(image[51, 48].alpha == 0)
	}

	@Test(arguments: [1, 2]) func filterCanReferenceItsOwnLeafWithoutRecursing(scale: Int) throws {
		let image = try RegressionImage("""
			<defs><filter id="f" filterUnits="userSpaceOnUse" x="10" y="12" width="70" height="70">
				<feImage href="#self"/>
			</filter></defs>
			<rect id="self" x="20" y="20" width="30" height="30" rx="6" fill="red" filter="url(#f)"/>
			""", scale: scale)
		let expected = try RegressionImage(#"<rect x="30" y="32" width="30" height="30" rx="6" fill="red"/>"#, scale: scale)
		#expect(image[25, 30].alpha == 0)
		#expect(image[54, 46].red == 255)
		#expect(image.hasSamePixels(as: expected))
	}

	@Test(arguments: [1, 2]) func roundedPictureKeepsFractionalVerticalSides(scale: Int) throws {
		let image = try RegressionImage("""
			<defs><filter id="f" x="-40%" y="-40%" width="180%" height="180%">
			<feImage href="#source"/></filter></defs>
			<rect id="source" x="32" y="20" width="56" height="40" rx="12" fill="#111827" filter="url(#f)"/>
			""", scale: scale)
		let p = image.devicePixel(x: scale == 1 ? 97 : 83, y: 40 * scale)
		#expect(p == (scale == 1 ? .init(red: 10, green: 14, blue: 23, alpha: 152)
								: .init(red: 13, green: 19, blue: 31, alpha: 204)))
	}

	@Test(arguments: [1, 2]) func filterRetainsSubpixelCircleCoverage(scale: Int) throws {
		let image = try RegressionImage("""
			<defs><circle id="dot" cx="30" cy="30" r="10" fill="red"/>
				<filter id="f"><feImage href="#dot"/></filter></defs>
			<rect x="10" y="12" width="50" height="43" fill="blue" filter="url(#f)"/>
			""", scale: scale)
		// In the frozen Chromium pair the picture starts at 27.7 pt.
		// Its rounded bounds cut the top at 1× and the bottom at 2×.
		#expect(image[35, 38].red == 255)
		if scale == 1 {
			#expect(image[34, 27].alpha == 0)
			#expect(image[30, 28].alpha == 45)
			#expect(image[32, 28].alpha == 242)
			#expect(image[35, 47].alpha == 166)
		} else {
			#expect(image.devicePixel(x: 70, y: 55).alpha == 112)
			#expect(image.devicePixel(x: 63, y: 94).alpha == 125)
			#expect(image.devicePixel(x: 70, y: 95).alpha == 0)
		}
	}

	@Test(arguments: [1, 2]) func missingLocalImageUsesBoundedFallback(scale: Int) throws {
		let image = try RegressionImage("""
			<image width="10" height="10" href="#missing"/>
			<image x="30" y="10" width="65" height="70" href="#other"/>
			""", scale: scale)
		let center = image.devicePixel(x: 4 * scale, y: 4 * scale)
		#expect(center == (scale == 1 ? .init(red: 198, green: 216, blue: 244, alpha: 255)
		                              : .init(red: 200, green: 217, blue: 244, alpha: 255)))
		#expect(image.devicePixel(x: scale - 1, y: 0).alpha == (scale == 1 ? 96 : 192))
		let painted = (0..<(10 * scale)).reduce(0) { count, y in
			count + (0..<(10 * scale)).filter { image.devicePixel(x: $0, y: y).alpha > 0 }.count
		}
		#expect(painted == (scale == 1 ? 91 : 340))
		#expect(image[50, 35].alpha > 0)
		#expect(image[62, 44].alpha > 0)
		#expect(image[97, 45].alpha == 0)
	}

	@Test(arguments: [1, 2]) func missingImageScalesOnlyWhenItHasAnAspectRatio(scale: Int) throws {
		let image = try RegressionImage("""
			<image width="80" height="40" x="10" y="12" href="#unresolved"/>
			<image width="40" height="40" x="10" y="60" href="#other" preserveAspectRatio="none"/>
			""", scale: scale)
		// In Chromium the fallback is centered within the 80×40 viewport.
		// Without an intrinsic aspect ratio a failed resource has no size.
		#expect(image[20, 20].alpha == 0)
		#expect(image[50, 32].alpha > 0)
		#expect(image[78, 20].alpha == 0)
		#expect(image[16, 66].alpha == 0)
	}

	@Test(arguments: [1, 2]) func imageSamplerStartsANewSpanAfterAFractionalEdge(scale: Int) throws {
		let image = try RegressionImage(##"<image x="78" y="8" width="10" height="10" href="#local"/>"##, scale: scale)
		// The first column is a partial-coverage span. Its fixed-point
		// rounding must not accumulate into the opaque span that follows.
		let expected = RegressionImage.Pixel(red: 20, green: 20, blue: 20, alpha: 36)
		if scale == 1 {
			#expect(image.devicePixel(x: 85, y: 8) == expected)
		} else {
			#expect(image.devicePixel(x: 158, y: 17) == .init(red: 190, green: 191, blue: 194, alpha: 255))
		}
	}

	@Test(arguments: [1, 2]) func tinyBitmapUsesPremultipliedLevelsAtBothScales(scale: Int) throws {
		let image = try RegressionImage(##"<image x="10" y="12" width="3" height="3" href="#local"/>"##, scale: scale)
		if scale == 1 {
			#expect(image.devicePixel(x: 12, y: 12) == .init(red: 63, green: 64, blue: 65, alpha: 84))
		} else {
			#expect(image.devicePixel(x: 24, y: 27) == .init(red: 177, green: 192, blue: 220, alpha: 231))
		}
	}

	@Test(arguments: [1, 2]) func repeatedReductionOfAnOddBitmapKeepsNeighborWeights(scale: Int) throws {
		// Seven by sixteen pixels. Red, green, blue, then four black columns.
		let ramp = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAcAAAAQCAIAAABV4/KnAAAAFElEQVR4nGP4z8DAAMMIMCpKJVEAAT4v0WJeBFMAAAAASUVORK5CYII="
		let image = try RegressionImage("""
			<image x="10" width="4" height="4" href="\(ramp)"/>
			""", scale: scale)
		if scale == 1 {
			#expect(image.devicePixel(x: 11, y: 2) == .init(red: 41, green: 83, blue: 55, alpha: 224))
		} else {
			#expect(image.devicePixel(x: 23, y: 4) == .init(red: 19, green: 12, blue: 195, alpha: 255))
		}
	}

	@Test(arguments: [1, 2]) func slicedImageNeverBlendsAcrossTheSourceCrop(scale: Int) throws {
		let image = try RegressionImage("""
			<image x="10" y="12" width="60" height="60" href="#local" preserveAspectRatio="xMidYMid slice"/>
			""", scale: scale)
		let sample = image.devicePixel(x: 55 * scale, y: 12 * scale)
		#expect(sample == (scale == 1 ? .init(red: 151, green: 151, blue: 152, alpha: 239)
		                              : .init(red: 162, green: 162, blue: 163, alpha: 255)))
		#expect(image[55, 11].alpha == 0)
	}

	@Test(arguments: [1, 2]) func missingImageRespectsViewportAndPaint(scale: Int) throws {
		let image = try RegressionImage("""
			<defs><clipPath id="window"><rect width="7" height="16"/></clipPath></defs>
			<image width="14" height="16" href="#unknown" transform="translate(11 22)"
				opacity=".5" clip-path="url(#window)"/>
			<image x="40" width="10" height="10" visibility="hidden" href="#hidden"/>
			<image x="60" width="0" height="10" href="#empty"/>
			<image x="80" width="10" height="10" href=""/>
			""", scale: scale)
		#expect(image[4, 4].alpha == 0)
		#expect((127...128).contains(image[15, 26].alpha))
		#expect(image[20, 26].alpha == 0)
		for x in [44, 64, 84] { #expect(image[x, 4].alpha == 0) }
	}

	@Test(arguments: [1, 2]) func externalAndNonRasterDataStayInert(scale: Int) throws {
		for value in ["file:///ignored.png", "https://invalid.invalid/never-load.png",
					  "data:image/png;base64,AAAA", "data:text/html;base64,PGgxPmhpPC9oMT4=",
					  "data:image/svg+xml;base64,PHN2Zy8+", png.replacingOccurrences(of: "png", with: "jpeg")] {
			let image = try RegressionImage("<image width=\"100\" height=\"100\" href=\"\(value)\"/>", scale: scale)
			#expect(image[20, 45].alpha == 0)
			#expect(image[4, 4].alpha == 0)
		}
	}
}
