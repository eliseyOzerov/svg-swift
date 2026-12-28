import Testing
@testable import SwiftSVG

@MainActor
struct SVGPatternPaintingTests {
	@Test(arguments: [1, 2]) func dotCompositesOntoEarlierPatternPaint(scale: Int) throws {
		let image = try RegressionImage("""
			<defs><pattern id="g" width="12" height="12" patternUnits="userSpaceOnUse">
				<rect width="12" height="12" fill="#fef3c7"/>
				<circle cx="6" cy="6" r="3" fill="#f97316"/>
			</pattern></defs>
			<rect width="100" height="100" fill="url(#g)"/>
			""", scale: scale)
		for tile in [0, 1, 5] {
			let edge = image.devicePixel(x: 12 * tile * scale + (scale == 1 ? 4 : 9), y: 3 * scale)
			#expect(edge == (scale == 1
				? .init(red: 251, green: 162, blue: 87, alpha: 255)
				: .init(red: 252, green: 196, blue: 134, alpha: 255)))
			let top = image.devicePixel(x: (12 * tile + 5) * scale, y: 3 * scale)
			#expect(top == (scale == 1
				? .init(red: 249, green: 127, blue: 38, alpha: 255)
				: .init(red: 251, green: 156, blue: 79, alpha: 255)))
		}
	}

	@Test(arguments: [1, 2]) func transparentTileRetainsColorAtLowCoverage(scale: Int) throws {
		let pattern = """
			<defs><pattern id="g" width="12" height="12" patternUnits="userSpaceOnUse">
				<circle cx="6" cy="6" r="3" fill="#f97316"/>
			</pattern></defs>
			<rect width="100" height="100" fill="url(#g)"/>
			"""
		let tile = try RegressionImage(pattern, scale: scale)
		let over = try RegressionImage(##"<rect width="100" height="100" fill="#f8fafc"/>"## + pattern, scale: scale)
		#expect(tile.devicePixel(x: 5 * scale, y: 3 * scale) == (scale == 1
			? .init(red: 227, green: 105, blue: 20, alpha: 232)
			: .init(red: 169, green: 78, blue: 15, alpha: 173)))
		#expect(over.devicePixel(x: 5 * scale, y: 3 * scale) == (scale == 1
			? .init(red: 249, green: 128, blue: 43, alpha: 255)
			: .init(red: 249, green: 158, blue: 96, alpha: 255)))
	}

	@Test(arguments: [1, 2]) func tileRetainsSubpixelFillCoverage(scale: Int) throws {
		func picture(_ shape: String) throws -> RegressionImage {
			try RegressionImage("""
				<defs><pattern id="g" width="12" height="12" patternUnits="userSpaceOnUse">
					\(shape)
				</pattern></defs>
				<rect width="100" height="100" fill="url(#g)"/>
				""", scale: scale)
		}
		let dot = try picture(#"<circle cx=".08" cy=".08" r=".06"/>"#)
		let line = try picture(#"<rect width=".1" height="1"/>"#)
		let x = 12 * scale
		for i in [x, 2 * x, 3 * x] {
			#expect(dot.devicePixel(x: i, y: x).alpha == (scale == 1 ? 4 : 6))
			#expect(line.devicePixel(x: x, y: i).alpha == (scale == 1 ? 25 : 50))
			#expect(dot.devicePixel(x: i + 1, y: x).alpha == 0)
		}
	}

	@Test func rotatedPatternUsesDeviceSpaceForBilinearSamples() throws {
		let image = try RegressionImage("""
			<defs><pattern id="g" width="12" height="12" patternUnits="userSpaceOnUse"
				patternTransform="rotate(36)"><circle cx="5" cy="5" r="4" fill="red"/></pattern></defs>
			<rect width="100" height="100" fill="url(#g)"/>
			""", scale: 2)
		#expect(image.devicePixel(x: 125, y: 37).alpha == 65)
		#expect(image.devicePixel(x: 118, y: 138).red == 23)
	}

	@Test func cyclicResourcesStopAtTheBackEdge() throws {
		let image = try RegressionImage("""
			<defs>
				<g id="unit"><use href="#unit"/><rect width="15" height="15" fill="red"/></g>
				<pattern id="grid" patternUnits="userSpaceOnUse" width="50" height="50">
					<rect width="50" height="50" fill="url(#grid)"/>
					<rect width="15" height="15" fill="blue"/>
				</pattern>
				<mask id="loop"><rect width="100" height="100" mask="url(#loop)" fill="white"/></mask>
			</defs>
			<rect width="100" height="100" fill="url(#grid)"/>
			<use x="20" href="#unit"/><use x="40" href="#unit"/>
			<rect mask="url(#loop)" width="100" height="100" fill="lime"/>
			""", scale: 1)
		#expect(image[25, 5].red == 255)
		#expect(image[45, 5].red == 255)
		#expect(image[55, 55].blue == 255)
		#expect(image[75, 75].alpha == 0)
	}

	@Test(arguments: [1, 2]) func contentOutsideATileCannotLeakIntoOtherTiles(scale: Int) throws {
		let image = try RegressionImage("""
			<defs><pattern id="grid" patternUnits="userSpaceOnUse" width="10" height="10">
				<rect x="12" width="4" height="8" fill="red"/>
				<rect x="7" width="5" height="10" fill="blue"/>
			</pattern></defs>
			<rect width="100" height="100" fill="url(#grid)"/>
			""", scale: scale)
		#expect(image[21, 33].alpha == 0)
		#expect(image[23, 33].alpha == 0)
		#expect(image[28, 33].blue == 255)
	}

	@Test(arguments: [1, 2]) func tileEnumerationUsesInverseTransformAndRealViewport(scale: Int) throws {
		let image = try RegressionImage("""
			<defs><pattern id="p" patternUnits="userSpaceOnUse" width="20" height="20"
				viewBox="0 0 2 2" patternTransform="translate(-400 0) rotate(90)">
				<rect x="0" y="0" width="1" height="2" fill="blue"/>
			</pattern></defs>
			<rect width="100" height="100" fill="url(#p)"/>
			""", scale: scale)
		#expect(image[26, 6].blue == 255)
		#expect(image[88, 14].alpha == 0)
		#expect(image[85, 67].blue == 255)
	}

	@Test(arguments: [1, 2]) func fractionalUnitAndPatternOpacityApplyToTheTile(scale: Int) throws {
		let image = try RegressionImage("""
			<defs><pattern id="p" width=".25" height=".5" patternContentUnits="objectBoundingBox">
				<rect width=".125" height=".5" fill="blue"/>
				<rect width=".125" height=".5" fill="red"/>
			</pattern></defs>
			<rect x="10" y="20" width="80" height="60" fill="url(#p)" fill-opacity="0.5"/>
			""", scale: scale)
		#expect((127...128).contains(image[15, 25].alpha))
		#expect(image[15, 25].blue == 0)
		#expect(image[25, 45].alpha == 0)
		#expect((127...128).contains(image[35, 65].red))
	}
}
