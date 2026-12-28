import CoreGraphics
import Foundation
@testable import SwiftSVG
import SwiftUI
import Testing

struct SVGRenderingRegressionTests {
	private func rectangle(_ body: String, root: String = "") throws -> SVGRectData {
		let doc = try #require(SVGParser().parse("<svg \(root)>\(body)</svg>"))
		guard case let .rect(rect) = doc.elements.first else {
			throw RegressionFailure.missingShape
		}
		return rect
	}

	@Test func styleSheetCascadeIncludesAllMatchingSelectors() throws {
		let rect = try rectangle("""
			<style>rect { fill: blue; height: 10px } .b { fill: red }
			rect.a.b { fill: lime } .a { fill: black; width: 15px; }
			#id { stroke: navy; } rect.b { stroke: yellow; }</style>
			<rect id="id" class="b a" fill="pink" width="1" style="STROKE: red" />
			""")
		#expect(rect.attributes.fill == .color(.green))
		#expect(rect.attributes.stroke == .color(.red))
		#expect(rect.width == 15)
		#expect(rect.height == 10)
	}

	@Test func laterSheetAndClassOrder() throws {
		for names in ["a b", "b a"] {
			let rect = try rectangle("""
				<rect class="\(names)" stroke="blue" fill="black" style="opacity:.9"/>
				<style media="screen">.a { fill: red } .b { fill: blue }
				circle, rect { stroke: red; opacity: .2 !important }
				/* .b { fill: black } */</style>
				<style media="print">.b { fill: red }</style>
				""")
			#expect(rect.attributes.stroke == .color(.red))
			#expect(rect.attributes.fill == .color(.blue))
			#expect(rect.attributes.opacity == 0.2)
		}
	}

	@Test func styleRejectsUnmatchedSelectorsAndDoesNotLeakAcrossParses() throws {
		let parser = SVGParser()
		let first = try #require(parser.parse("""
			<svg><style>.x { fill: blue } circle.x { stroke: red }
			.b.x { fill: red } .x:hover {fill: red}</style><rect class="x"/></svg>
			"""))
		let second = try #require(parser.parse(#"<svg><rect class="x"/></svg>"#))
		guard case .rect(let a) = first.elements.first, case .rect(let b) = second.elements.first else {
			throw RegressionFailure.missingShape
		}
		#expect(a.attributes.fill == .color(.blue))
		#expect(a.attributes.stroke == .none)
		#expect(b.attributes.fill == .color(.black))
	}

	@Test func mixedCaseKeywordsPreserveReferenceCase() throws {
		let rect = try rectangle("""
			<rect fill="currentcolor" stroke="url(#MyBrush) CurrentColor"
				clip-rule="EVENODD" style="FILL-RULE: evenOdd; display:NONE" />
			""")
		#expect(rect.attributes.fill == .currentColor)
		#expect(rect.attributes.stroke == .urlWithFallback("MyBrush", .currentColor))
		#expect(rect.attributes.fillRule == .evenOdd)
		#expect(rect.attributes.clipRule == .evenOdd)
		#expect(rect.attributes.display == .none)
	}

	@Test func fourAndEightDigitHexKeepStraightAlpha() throws {
		let rect = try rectangle(##"<rect fill="#F008" stroke="#0099ff80"/>"##)
		#expect(rect.attributes.fill == .color(.init(1, 0, 0, 136.0 / 255)))
		#expect(rect.attributes.stroke == .color(.init(0, 0.6, 1, 128.0 / 255)))
		let invalid = try rectangle(##"<rect fill="#+abcdef0" stroke="#0000000"/>"##)
		#expect(invalid.attributes.fill == .color(.black))
		#expect(invalid.attributes.stroke == .none)
	}

	@Test func opacityArithmeticAndUnits() throws {
		let rect = try rectangle("""
			<rect fill-opacity="calc(25% + 25%)" opacity="75%"
			      stroke-opacity="calc((.1 + .2) * 2)" />
			""")
		#expect(rect.attributes.fillOpacity == 0.5)
		#expect(rect.attributes.opacity == 0.75)
		#expect(abs(rect.attributes.strokeOpacity - 0.6) < 0.00001)
		let fallback = try rectangle("""
			<rect opacity="0.5" style="opacity:calc(1 / 0); fill-opacity:calc(0.5px + 25%)"/>
			""")
		#expect(fallback.attributes.opacity == 0.5)
		#expect(fallback.attributes.fillOpacity == 1)
	}

	@Test func strokeAndPositionPercentagesUseViewBox() throws {
		let rect = try rectangle(#"<rect style="x:25%;y:50%;stroke-width:10%"/>"#,
							  root: #"width="400" height="200" viewBox="0 0 80 60""#)
		#expect(rect.x == 20)
		#expect(rect.y == 30)
		#expect(abs(rect.attributes.strokeWidth - 10 / sqrt(2)) < 0.000001)
		let nested = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100"><svg width="50%" height="50%" viewBox="0 0 20 30">
			<rect x="25%" y="50%" stroke-width="2px"/></svg></svg>
			"""))
		guard case .svg(let inner) = nested.elements.first, case .rect(let r) = inner.children.first else {
			throw RegressionFailure.missingShape
		}
		#expect(inner.width == 50)
		#expect(r.x == 5 && r.y == 15)
		#expect(r.attributes.strokeWidth == 2)
	}

	@MainActor @Test(arguments: [1, 2])
	func interactiveContentRendersWithoutSystemViewPlaceholders(scale: Int) throws {
		let circle = #"<circle cx="50" cy="50" r="20" fill="red"/>"#
		let plain = try RegressionImage(circle, scale: scale)
		#expect(plain[50, 50].red == 255)
		#expect(plain[10, 10].alpha == 0)
		for wrapper in [##"<a href="#section">\##(circle)</a>"##,
						#"<g tabindex="0" aria-label="Red circle">\#(circle)</g>"#] {
			let withTarget = try RegressionImage(wrapper, scale: scale)
			#expect(plain.hasSamePixels(as: withTarget))
		}
	}

	@MainActor @Test(arguments: [1, 2])
	func compositingAppliesOnceToTheWholeGroup(scale: Int) throws {
		let image = try RegressionImage("""
			<g opacity=".5"><rect width="70" height="100"/><rect x="30" width="70" height="100"/></g>
			""", scale: scale)
		#expect((127...128).contains(image[15, 50].alpha))
		#expect(image[15, 50] == image[50, 50])
		#expect(image[50, 50] == image[90, 50])
	}

	@MainActor @Test(arguments: [1, 2])
	func visibilityOverrideIsDistinctFromDisplayNone(scale: Int) throws {
		let image = try RegressionImage("""
			<g visibility="hidden"><rect width="100" height="100"/>
			<rect x="30" width="30" height="100" visibility="visible" fill="red"/></g>
			<g display="none"><rect x="60" width="40" height="100" display="inline"/></g>
			""", scale: scale)
		#expect(image[10, 50].alpha == 0)
		#expect(image[45, 50].red == 255)
		#expect(image[75, 50].alpha == 0)
	}
}

private enum RegressionFailure: Error { case missingShape, image }

/// Offscreen sRGB, using the same top-left sample coordinates at both scales.
struct RegressionImage {
	struct Pixel: Equatable {
		let red, green, blue, alpha: UInt8
	}

	private let pixels: [UInt8]
	private let scale: Int

	@MainActor init(_ body: String, scale: Int, time: Double = 0, root: String = "") throws {
		let source = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 100 100\" \(root)>\(body)</svg>"
		let doc = try #require(SVGParser(languagePreferences: ["en-US", "en"]).parse(source))
		try self.init(view: SVG(doc, options: .init(animationTime: time)).preservingOriginalColors(), scale: scale)
	}

	@MainActor init(view: some View, scale: Int) throws {
		let content = view.frame(width: 100, height: 100).environment(\.displayScale, CGFloat(scale))
		let renderer = ImageRenderer(content: content)
		renderer.scale = CGFloat(scale)
		let size = 100 * scale
		let ctx = try #require(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
			bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
			bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
		ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
		var didDraw = false
		renderer.render(rasterizationScale: CGFloat(scale)) { _, draw in
			draw(ctx)
			didDraw = true
		}
		guard didDraw, let bytes = ctx.data else { throw RegressionFailure.image }
		pixels = Array(UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: UInt8.self), count: size * size * 4))
		self.scale = scale
	}

	subscript(x: Int, y: Int) -> Pixel {
		devicePixel(x: x * scale + scale / 2, y: y * scale + scale / 2)
	}

	func hasSamePixels(as other: Self) -> Bool {
		scale == other.scale && pixels == other.pixels
	}

	func devicePixel(x: Int, y: Int) -> Pixel {
		let i = (y * 100 * scale + x) * 4
		return Pixel(red: pixels[i], green: pixels[i+1], blue: pixels[i+2], alpha: pixels[i+3])
	}
}
