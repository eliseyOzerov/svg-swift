import Foundation
@testable import SwiftSVG
import Testing

@MainActor struct SVGFilterRenderingTests {
	func raster(_ primitives: String, _ scale: Int,
				filter: String = #"filterUnits="userSpaceOnUse" x="0" y="0" width="100" height="100""#,
				fill: String = "red", paint: String = "") throws -> RegressionImage {
		try RegressionImage("""
			<defs><filter id="f" \(filter)>\(primitives)</filter></defs>
			<rect x="20" y="30" width="40" height="40" fill="\(fill)" filter="url(#f)" \(paint)/>
			""", scale: scale)
	}

	@Test(arguments: [1, 2]) func emptyFilterIsDistinctFromZeroBlur(scale: Int) throws {
		let empty = try raster("", scale)
		let identity = try raster("<feGaussianBlur/>", scale)
		let unresolved = try RegressionImage(#"<rect width="100" height="100" filter="url(#missing)"/>"#, scale: scale)
		#expect(empty[30, 45].alpha == 0)
		#expect(identity[30, 45].red == 255)
		#expect(unresolved[30, 45].alpha == 255)
	}

	@Test(arguments: [1, 2]) func floodRespectsBothRegionsStyleAndOpacity(scale: Int) throws {
		let flood = try raster("""
			<feFlood x="10" width="50" flood-color="red" style="flood-color:blue; flood-opacity:50%"/>
			""", scale, filter: #"filterUnits="userSpaceOnUse" x="0" y="15" width="90" height="55""#, paint: #"opacity=".5""#)
		#expect(flood[12, 16].alpha == 64)
		#expect(flood[12, 16].blue == 64)
		#expect(flood[12, 16].red == 0)
		#expect(flood[8, 30].alpha == 0)
		#expect(flood[12, 11].alpha == 0)
		#expect(flood[61, 32].alpha == 0)
		let bbox = try raster(#"<feFlood flood-color="blue"/>"#, scale, filter: "")
		#expect(bbox[16, 26].blue == 255)
		#expect(bbox[15, 26].alpha == 0)
	}

	@Test(arguments: [1, 2]) func offsetClipsAfterMovingAndScalesPrimitiveUnits(scale: Int) throws {
		let image = try raster(#"<feOffset dx=".25" dy="-.5"/>"#, scale, filter: #"primitiveUnits="objectBoundingBox""#)
		#expect(image[25, 45].alpha == 0)
		#expect(image[35, 29].red == 255)
		#expect(image[35, 25].alpha == 0)
		#expect(image[35, 51].alpha == 0)
		#expect(image[63, 35].red == 255)
		#expect(image[65, 35].alpha == 0)
	}

	@Test(arguments: [1, 2]) func signedFractionalOffsets(scale: Int) throws {
		let right = try raster(#"<feOffset dx=".25"/>"#, scale)
		let left = try raster(#"<feOffset dx="-.25"/>"#, scale)
		if scale == 1 {
			#expect(right[20, 45].alpha == 192)
			#expect(right[60, 45].alpha == 0)
			#expect(left[20, 45].red == 255)
			#expect(left[59, 45].alpha == 192)
		} else {
			#expect(right[20, 45].red == 255)
			#expect(left[59, 45].alpha == 128)
		}
	}

	@Test(arguments: [1, 2]) func singleMergeInputPreservesDarkColorsAndItsRegion(scale: Int) throws {
		let original = try RegressionImage(##"<rect x="20" y="30" width="40" height="40" rx="12" fill="#111827"/>"##, scale: scale)
		let filtered = try raster(#"<feMerge><feMergeNode in="SourceGraphic"/></feMerge>"#,
			scale, fill: "#111827", paint: #"rx="12""#)
		let offset = try raster("<feOffset/>", scale, fill: "#111827", paint: #"rx="12""#)
		#expect(filtered.hasSamePixels(as: offset))
		#expect(filtered[35, 50] == original[35, 50])
		#expect(filtered.devicePixel(x: scale == 1 ? 28 : 58, y: 30 * scale).alpha == (scale == 1 ? 94 : 71))
		let clipped = try raster("""
			<feOffset dx="10" result="shift"/>
			<feMerge x="35" y="30" width="15" height="40"><feMergeNode in="shift"/></feMerge>
			""", scale, fill: "#111827")
		#expect(clipped[34, 50].alpha == 0)
		#expect(clipped[35, 50] == original[35, 50])
		#expect(clipped[50, 50].alpha == 0)
		let alpha = try raster(#"<feMerge><feMergeNode in="SourceAlpha"/></feMerge>"#, scale)
		#expect(alpha[30, 45].alpha == 255)
		#expect(alpha[30, 45].red == 0)
	}

	@Test(arguments: [1, 2]) func namedResultsAndMergeKeepOriginalSource(scale: Int) throws {
		let image = try raster("""
			<feOffset in="SourceAlpha" dx="20" result="shadow"/>
			<feFlood flood-color="yellow"/>
			<feMerge><feMergeNode in="shadow"/><feMergeNode in="SourceGraphic"/></feMerge>
			""", scale)
		#expect(image[30, 45].red == 255)
		#expect(image[55, 45].red == 255)
		#expect(image[75, 45].alpha == 255)
		#expect(image[75, 45].red == 0)
		#expect(image[90, 45].alpha == 0)
	}

	@Test(arguments: [1, 2]) func colorMatrixUsesUnpremultipliedComponents(scale: Int) throws {
		let image = try raster("""
			<feColorMatrix values="0 0 0 0 0   1 0 0 0 0   0 0 0 0 0   0 0 0 .5 0"/>
			""", scale, paint: #"fill-opacity=".5""#)
		#expect(image[30, 45].red == 0)
		#expect(image[30, 45].green == 64)
		#expect(image[30, 45].alpha == 64)
		let desat = try raster(#"<feColorMatrix type="saturate" values="0"/>"#, scale)
		#expect(desat[32, 54].red == desat[32, 54].blue)
	}

	@Test(arguments: [1, 2]) func transferUsesStraightColorAtTheRoundedEdge(scale: Int) throws {
		let source = """
			<defs><filter id="f"><feComponentTransfer>
			<feFuncG type="linear" slope=".2"/></feComponentTransfer></filter></defs>
			<rect x="32" y="20" width="56" height="40" rx="12" fill="#111827" filter="url(#f)"/>
			"""
		let image = try RegressionImage(source, scale: scale)
		let background = ##"<rect width="100" height="100" fill="#f8fafc"/>"##
		let composited = try RegressionImage(background + source, scale: scale)
		let x = scale == 1 ? 40 : 82, y = 20 * scale
		let edge = image.devicePixel(x: x, y: y)
		#expect(edge == (scale == 1 ? .init(red: 5, green: 0, blue: 14, alpha: 94)
									: .init(red: 4, green: 0, blue: 9, alpha: 71)))
		let over = composited.devicePixel(x: x, y: y)
		#expect(over == (scale == 1 ? .init(red: 161, green: 158, blue: 173, alpha: 255)
									: .init(red: 182, green: 180, blue: 191, alpha: 255)))
	}

	@Test(arguments: [1, 2]) func componentTransferChannelsAndColorSpace(scale: Int) throws {
		let curve = #"<feComponentTransfer><feFuncR type="linear" slope=".5"/><feFuncG type="table" tableValues="1 0"/><feFuncB type="discrete" tableValues="1 0"/></feComponentTransfer>"#
		let linear = try raster(curve, scale)
		let srgb = try raster(curve, scale, filter: #"color-interpolation-filters="sRGB""#)
		#expect(linear[30, 45].red == 187)
		#expect(srgb[30, 45].red == 127)
		#expect(srgb[30, 45].green == 255)
		#expect(srgb[30, 45].blue == 255)
		let alpha = try raster(#"<feComponentTransfer><feFuncA type="gamma" amplitude="0"/></feComponentTransfer>"#, scale)
		#expect(alpha[30, 45].alpha == 0)
	}

	@Test(arguments: [1, 2]) func dropShadowMasksTheTintBeforePaintingTheSource(scale: Int) throws {
		let source = """
			<defs><filter id="f" x="-40%" y="-40%" width="180%" height="180%">
			<feDropShadow dx="0" dy="8" stdDeviation="4" flood-color="#0f172a" flood-opacity=".35"/>
			</filter></defs>
			<rect x="32" y="20" width="56" height="40" rx="12" fill="#2563eb" filter="url(#f)"/>
			"""
		let image = try RegressionImage(source, scale: scale)
		let shadow = image.devicePixel(x: 60 * scale, y: 62 * scale)
		#expect(shadow == .init(red: 0, green: 9, blue: 14, alpha: scale == 1 ? 80 : 83))
		let overlap = image.devicePixel(x: 32 * scale, y: 30 * scale)
		#expect(overlap == (scale == 1 ? .init(red: 33, green: 93, blue: 222, alpha: 241)
									  : .init(red: 24, green: 63, blue: 150, alpha: 165)))
	}

	@Test(arguments: [1, 2]) func mergeCompositesLightEdgesOverAnOpaqueBackdrop(scale: Int) throws {
		let image = try RegressionImage("""
			<rect width="100" height="100" fill="#f8fafc"/>
			<defs><filter id="f" x="-40%" y="-40%" width="180%" height="180%">
			<feMerge><feMergeNode in="SourceGraphic"/></feMerge></filter></defs>
			<rect x="32" y="20" width="56" height="40" rx="12" fill="#2563eb" filter="url(#f)"/>
			""", scale: scale)
		let p = image.devicePixel(x: scale == 1 ? 35 : 164, y: scale == 1 ? 23 : 43)
		#expect(p == .init(red: 142, green: 174, blue: 243, alpha: 255))
	}

	@Test func tileKeepsTheFilterBoundaryWhenRasterizingTheWholeInput() throws {
		let image = try RegressionImage("""
			<defs><filter id="f" x="-40%" y="-40%" width="180%" height="180%">
			<feTile/></filter></defs>
			<rect x="32" y="20" width="56" height="40" rx="12" fill="#111827" filter="url(#f)"/>
			""", scale: 2)
		#expect(image.devicePixel(x: 64, y: 59) == .init(red: 8, green: 12, blue: 19, alpha: 128))
	}

	@Test(arguments: [1, 2]) func blendBeforeRoundingLinearInputs(scale: Int) throws {
		func edge(_ operation: String) throws -> RegressionImage.Pixel {
			let image = try raster(operation, scale, fill: "#111827", paint: #"rx="12""#)
			return image.devicePixel(x: scale == 1 ? 28 : 58, y: 30 * scale)
		}
		let xor = try edge(#"<feComposite operator="xor"/>"#)
		let multiply = try edge(#"<feBlend mode="multiply"/>"#)
		#expect(xor == (scale == 1 ? .init(red: 11, green: 11, blue: 16, alpha: 119)
								  : .init(red: 0, green: 10, blue: 15, alpha: 102)))
		#expect(multiply == (scale == 1 ? .init(red: 11, green: 11, blue: 18, alpha: 153)
									   : .init(red: 0, green: 11, blue: 17, alpha: 122)))
	}

	@Test(arguments: [1, 2]) func compositeAndBlendResolveBothInputs(scale: Int) throws {
		let inside = try raster("""
			<feOffset dx="18" result="shift"/>
			<feComposite in="SourceGraphic" in2="shift" operator="in"/>
			""", scale)
		#expect(inside[32, 48].alpha == 0)
		#expect(inside[40, 48].alpha == 255)
		#expect(inside[72, 48].alpha == 0)
		let screen = try raster("""
			<feFlood flood-color="blue" result="background"/>
			<feBlend in="SourceGraphic" in2="background" mode="screen"/>
			""", scale)
		#expect(screen[32, 48].red == 255)
		#expect(screen[32, 48].blue == 255)
		#expect(screen[12, 48].blue == 255)
		#expect(screen[12, 48].red == 0)
		let arithmetic = try raster(#"<feComposite in="SourceGraphic" in2="SourceGraphic" operator="arithmetic" k4="1"/>"#, scale)
		#expect(arithmetic[12, 42].green == 255)
	}

	@Test(arguments: [1, 2]) func asymmetricKernelsAndPreservedAlpha(scale: Int) throws {
		let shift = try raster(#"<feConvolveMatrix order="3 1" kernelMatrix="1 0 0"/>"#, scale)
		#expect(shift[19, 40].red == 255)
		#expect(shift[59, 40].alpha == 0)
		let blur = #"<feConvolveMatrix order="3" kernelMatrix="1 1 1 1 1 1 1 1 1" "#
		let spread = try raster(blur + "/>", scale)
		#expect(spread[19, 40].alpha == 85)
		let preserved = try raster(blur + #"preserveAlpha="true"/>"#, scale)
		#expect(preserved[19, 40].alpha == 0)
		#expect(preserved[20, 40].alpha == 255)
		let invalid = try raster(#"<feConvolveMatrix order="2" kernelMatrix="1"/>"#, scale)
		#expect(invalid[30, 40].alpha == 0)
	}

	@Test(arguments: [1, 2]) func kernelSamplingUsesSpecifiedDistancesAtBothScales(scale: Int) throws {
		let shift = try raster("""
			<feConvolveMatrix order="3" kernelMatrix="1 0 0 0 0 0 0 0 0" kernelUnitLength="4 7"/>
			""", scale)
		let expected = try RegressionImage(#"<rect x="16" y="23" width="40" height="40" fill="red"/>"#, scale: scale)
		#expect(shift.hasSamePixels(as: expected))
		let relative = try raster("""
			<feConvolveMatrix order="3" kernelMatrix="1 0 0 0 0 0 0 0 0" kernelUnitLength=".1 .175"/>
			""", scale, filter: #"filterUnits="userSpaceOnUse" x="0" y="0" width="100" height="100" primitiveUnits="objectBoundingBox""#)
		#expect(relative.hasSamePixels(as: expected))
		let half = try raster("""
			<feConvolveMatrix order="3 1" kernelMatrix="1 0 0" kernelUnitLength=".5"/>
			""", scale)
		#expect(half.devicePixel(x: 20 * scale - 1, y: 40 * scale).alpha == (scale == 1 ? 128 : 255))
		#expect(half.devicePixel(x: 20 * scale - 2, y: 40 * scale).alpha == 0)
	}

	@Test(arguments: [1, 2]) func kernelSpacingHonorsWrapAndTheDefaultGrid(scale: Int) throws {
		let kernel = #"<feConvolveMatrix order="3 1" kernelMatrix="1 0 0" "#
		let wrapped = try raster(kernel + #"kernelUnitLength="105" edgeMode="wrap"/>"#, scale)
		let expected = try RegressionImage(#"<rect x="15" y="30" width="40" height="40" fill="red"/>"#, scale: scale)
		#expect(wrapped.hasSamePixels(as: expected))
		let invisible = try raster(kernel + #"kernelUnitLength="1e50" edgeMode="none"/>"#, scale)
		#expect(invisible[30, 45].alpha == 0)
		let invalid = try raster(kernel + #"kernelUnitLength="0"/>"#, scale)
		let normal = try raster(kernel + "/>", scale)
		#expect(invalid.hasSamePixels(as: normal))
	}

	@Test(arguments: [1, 2]) func lightingUsesThePhysicalSeparationOfHeightSamples(scale: Int) throws {
		let light = #"<feDistantLight azimuth="0" elevation="0"/>"#
		let broad = try raster("""
			<feDiffuseLighting kernelUnitLength="4 2" lighting-color="blue">\(light)</feDiffuseLighting>
			""", scale)
		let narrow = try raster("""
			<feDiffuseLighting kernelUnitLength="1" lighting-color="blue">\(light)</feDiffuseLighting>
			""", scale)
		#expect(broad[56, 44].blue > 0)
		#expect(broad[55, 44].blue == 0)
		#expect(broad[63, 44].blue == broad[56, 44].blue)
		#expect(broad[64, 44].blue == 0)
		#expect(narrow[56, 44].blue == 0)
		#expect(narrow[59, 44].blue > broad[59, 44].blue)
		let shiny = try raster("""
			<feSpecularLighting kernelUnitLength="4" specularExponent="3">\(light)</feSpecularLighting>
			""", scale)
		#expect(shiny[56, 44].alpha > shiny[55, 44].alpha)
		#expect(shiny[56, 44].alpha == shiny[63, 44].alpha)
	}

	@Test(arguments: [1, 2]) func morphologySeparatesAxesAndChannels(scale: Int) throws {
		let larger = try raster(#"<feMorphology operator="dilate" radius="6 3"/>"#, scale)
		#expect(larger[14, 30].alpha == 255)
		#expect(larger[13, 30].alpha == 0)
		#expect(larger[16, 26].alpha == 0)
		#expect(larger[16, 27].red == 255)
		let smaller = try raster(#"<feMorphology radius="4 2" operator="erode"/>"#, scale)
		#expect(smaller[23, 35].alpha == 0)
		#expect(smaller[25, 31].alpha == 0)
		#expect(smaller[25, 32].alpha == 255)
	}

	@Test(arguments: [1, 2]) func mapSamplesSelectedChannels(scale: Int) throws {
		let image = try raster("""
			<feFlood flood-color="red" result="map"/>
			<feDisplacementMap in="SourceGraphic" in2="map" scale="20" xChannelSelector="R" yChannelSelector="G"/>
			""", scale)
		#expect(image[10, 40].red == 255)
		#expect(image[10, 39].alpha == 0)
		#expect(image[50, 41].alpha == 0)
		#expect(image[20, 79].red == 255)
	}

	@Test(arguments: [1, 2]) func tilesRepeatTheInputSubregion(scale: Int) throws {
		let image = try raster("""
			<feFlood x="4" y="12" width="9" height="9" flood-color="lime" result="sample"/>
			<feTile in="sample" x="30" y="0" width="60" height="100"/>
			""", scale)
		#expect(image[6, 14].alpha == 0)
		#expect(image[30, 70].green == 255)
		#expect(image[89, 15].green == 255)
		#expect(image[90, 15].alpha == 0)
	}

	@Test(arguments: [1, 2]) func dropShadowUsesSourceAlphaBeneathPaint(scale: Int) throws {
		let image = try raster(#"<feDropShadow dx="10" dy="5" stdDeviation="0" flood-color="blue"/>"#, scale)
		#expect(image[45, 50].red == 255)
		#expect(image[45, 50].blue == 0)
		#expect(image[65, 50].blue == 255)
		#expect(image[65, 31].alpha == 0)
		let soft = try raster(#"<feDropShadow dx="10" dy="5" stdDeviation="2"/>"#, scale)
		#expect(soft[70, 50].alpha > 0)
		#expect(soft[70, 50].alpha < 128)
	}

	@Test(arguments: [1, 2]) func distantLightingUsesSurfaceSlope(scale: Int) throws {
		let image = try raster("""
			<feDiffuseLighting lighting-color="blue"><feDistantLight azimuth="0" elevation="0"/></feDiffuseLighting>
			""", scale)
		#expect(image[60, 42].alpha == 255)
		#expect(image[59, 42].blue > 170)
		#expect(image[59, 42].red == 0)
		#expect(image[19, 42].blue == 0)
		#expect(image[40, 42].blue == 0)
		let overhead = try raster("""
			<feDiffuseLighting diffuseConstant=".5"><feDistantLight elevation="90"/></feDiffuseLighting>
			""", scale)
		#expect(overhead[34, 41].blue == 188)
	}

	@Test(arguments: [1, 2]) func pointAndSpecularLightsUseDeviceCoordinates(scale: Int) throws {
		let point = #"<fePointLight x="35" y="40" z="45"/>"#
		let diffuse = try raster("<feDiffuseLighting>\(point)</feDiffuseLighting>", scale)
		#expect(diffuse[35, 40].red == 255)
		#expect(diffuse[35, 40].green == 255)
		#expect(diffuse[35, 40].blue > diffuse[79, 10].blue)
		let shiny = try raster("<feSpecularLighting specularExponent=\"16\">\(point)</feSpecularLighting>", scale)
		#expect(shiny[35, 40].red > 248)
		#expect(shiny[79, 10].alpha < 110)
		#expect(shiny[79, 10].alpha == shiny[79, 10].red)
	}

	@Test(arguments: [1, 2]) func spotLightsRespectDirectionAndCone(scale: Int) throws {
		let light = try raster("""
			<feDiffuseLighting><feSpotLight x="40" y="40" z="40" pointsAtX="60" pointsAtY="40"
				pointsAtZ="0" limitingConeAngle="10"/></feDiffuseLighting>
			""", scale)
		#expect(light[40, 40].blue == 0)
		// This point is inside the antialiased boundary of the cone.
		#expect(light[63, 40].blue == (scale == 1 ? 216 : 213))
		#expect(light[85, 40].blue == 0)
		#expect(light[85, 40].alpha == 255)
	}

	@Test(arguments: [1, 2]) func seededTurbulenceRepeatsAtTheSameScale(scale: Int) throws {
		let first = #"<feTurbulence type="fractalNoise" baseFrequency=".11"/>"#
		let image = try raster(first, scale)
		let same = try raster(first, scale)
		let other = try raster(#"<feTurbulence type="fractalNoise" baseFrequency=".11" seed="9"/>"#, scale)
		let detail = try raster(#"<feTurbulence type="fractalNoise" baseFrequency=".11" numOctaves="3"/>"#, scale)
		for (x, y) in [(1, 1), (24, 17), (80, 50)] {
			#expect(image[x, y] == same[x, y])
			#expect(image[x, y] != other[x, y])
			#expect(image[x, y] != detail[x, y])
		}
		// Browser probes cover all four independently generated channels.
		let expected: RegressionImage.Pixel = scale == 1
			? .init(red: 58, green: 77, blue: 64, alpha: 94)
			: .init(red: 63, green: 81, blue: 68, alpha: 99)
		#expect(image[24, 17] == expected)
	}

	@Test(arguments: [1, 2]) func turbulenceAndStitchingAffectPixels(scale: Int) throws {
		let flat = try raster("<feTurbulence/>", scale)
		#expect(flat[30, 45].alpha == 0)
		let standard = try raster(#"<feTurbulence baseFrequency=".073"/>"#, scale)
		let stitched = try raster(#"<feTurbulence baseFrequency=".073" stitchTiles="stitch"/>"#, scale)
		#expect(standard[33, 54] != stitched[33, 54])
		#expect(standard[20, 50] != standard[51, 53])
	}

	@Test(arguments: [1, 2]) func filtersLeaveUnsupportedGraphsWhole(scale: Int) throws {
		let image = try raster("""
			<feFlood flood-color="lime" result="pre"/>
			<feImage href="https://invalid.invalid/never-load"/>
			<feOffset dx="10"/>
			""", scale)
		#expect(image[25, 40].red == 255)
		#expect(image[15, 40].alpha == 0)
	}
}
