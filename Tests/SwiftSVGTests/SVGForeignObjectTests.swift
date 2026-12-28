import Foundation
@testable import SwiftSVG
import Testing

@MainActor struct SVGForeignObjectTests {
	@Test(arguments: [1, 2]) func normalLineBoxesIncludeFontLeading(scale: Int) throws {
		for (family, size, height, baseline) in [("Arial", 16, 18, 14), ("Times New Roman", 40, 47, 37)] {
			let html = try RegressionImage("""
				<foreignObject x="3" y="2" width="92" height="96">
					<div xmlns="http://www.w3.org/1999/xhtml"
						style="font-size:\(size)px;font-family:\(family);background:#f8fafc">H</div>
					<div xmlns="http://www.w3.org/1999/xhtml" style="height:3px;background:blue"/>
				</foreignObject>
				""", scale: scale)
			let svg = try RegressionImage("""
				<rect x="3" y="2" width="92" height="\(height)" fill="#f8fafc"/>
				<text x="3" y="\(baseline + 2)" font-family="\(family)" font-size="\(size)">H</text>
				<rect x="3" y="\(height + 2)" width="92" height="3" fill="blue"/>
				""", scale: scale)
			#expect(html.hasSamePixels(as: svg), "auto height for \(family)")
		}
	}

	@Test(arguments: [1, 2]) func textCompositesAgainstItsBlockLikeNativeSVGText(scale: Int) throws {
		for color in ["white", "#f8fafc"] {
			let html = try RegressionImage("""
				<foreignObject x="18" y="12" width="84" height="56">
					<body xmlns="http://www.w3.org/1999/xhtml">
						<div style="background:\(color);color:black">HTML</div>
					</body>
				</foreignObject>
				""", scale: scale)
			let svg = try RegressionImage("""
				<rect x="26" y="20" width="68" height="18" fill="\(color)"/>
				<text x="26" y="34" fill="black" font-family="Times" font-size="16">HTML</text>
				""", scale: scale)
			#expect(html.hasSamePixels(as: svg))
		}
	}

	@Test(arguments: [1, 2]) func directGraphicsNeedAnSVGViewport(scale: Int) throws {
		let image = try RegressionImage("""
			<foreignObject x="10" y="12" width="20" height="25">
				<circle cx="60" cy="50" r="20"/>
				<svg width="50" height="50"><rect width="50" height="50" fill="blue"/></svg>
			</foreignObject>
			""", scale: scale)
		#expect(image[11, 13].blue == 255)
		#expect(image[8, 12].alpha == 0)
		#expect(image[17, 38].alpha == 0)
		#expect(image[35, 18].alpha == 0)
		#expect(image[60, 50].alpha == 0)
	}

	@Test(arguments: [1, 2]) func blockPaintIsLocalClippedAndInert(scale: Int) throws {
		let image = try RegressionImage("""
			<style>.swatch { background-color:red; width:50%; height:25% }</style>
			<foreignObject x="40" y="25" width="40" height="40" transform="translate(5 5)">
				<div xmlns="http://www.w3.org/1999/xhtml" class="swatch" onclick="this.remove()"/>
				<div xmlns="http://www.w3.org/1999/xhtml" style="height:5px"/>
				<div xmlns="http://www.w3.org/1999/xhtml" style="height:50px;background:#0000ff"/>
				<iframe xmlns="http://www.w3.org/1999/xhtml" src="https://invalid.example/"/>
			</foreignObject>
			""", scale: scale)
		#expect(image[49, 35].red == 255)
		#expect(image[67, 35].alpha == 0)
		#expect(image[52, 42].alpha == 0)
		#expect(image[84, 46].blue == 255)
		#expect(image[53, 71].alpha == 0)
	}

	@Test(arguments: [1, 2]) func bodyIncludesMarginAndReservesItsViewport(scale: Int) throws {
		let image = try RegressionImage("""
			<foreignObject x="10" y="12" width="72" height="50">
				<body xmlns="http://www.w3.org/1999/xhtml">
					<div style="background:white;color:black">Hi</div>
					<script>not visible</script>
				</body>
				<svg width="50" height="25"><rect width="50" height="25" fill="red"/></svg>
			</foreignObject>
			""", scale: scale)
		#expect(image[17, 21].alpha == 0)
		#expect(image[18, 20].red == 255)
		#expect(image[70, 31].alpha == 255)
		#expect(image[75, 21].alpha == 0)
		#expect(image[25, 45].alpha == 0)
		#expect((20..<36).contains { y in (18..<36).contains { x in
			let pixel = image[x, y]
			return pixel.alpha == 255 && pixel.red < 96
		} })
	}

	@Test(arguments: [1, 2]) func aBlockPositionsTheNextViewport(scale: Int) throws {
		let image = try RegressionImage("""
			<foreignObject x="4" y="5" width="70" height="60">
				<div xmlns="http://www.w3.org/1999/xhtml" style="height:16px;background:lime"/>
				<svg x="8" y="9" width="40" height="22">
					<rect width="40" height="22" fill="red"/>
				</svg>
			</foreignObject>
			""", scale: scale)
		#expect(image[8, 18].green == 255)
		#expect(image[5, 21].red == 255)
		#expect(image[6, 43].alpha == 0)
	}

	@Test func linkHitFollowsTheClippedViewport() throws {
		let xml = """
			<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
			<a href="#here"><foreignObject x="50" y="30" width="20" height="20">
				<div xmlns="http://www.w3.org/1999/xhtml" style="height:30px;background:black"/>
			</foreignObject></a></svg>
			"""
		let doc = try #require(SVGParser().parse(xml))
		#expect(doc.elementIDs.count == 2)
		let scene = SVGCanvasRenderer(document: doc, size: .init(width: 100, height: 100), options: .init(), animationTime: nil).interactionScene()
		#expect(scene.hit(.init(x: 55, y: 35))?.url?.fragment == "here")
		#expect(scene.hit(.init(x: 55, y: 56)) == nil)
		#expect(scene.hit(.init(x: 10, y: 10)) == nil)
	}
}
