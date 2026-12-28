import CoreGraphics
import Foundation

/// Region lengths resolve to viewport units at parse time. Box-relative
/// coordinates remain fractions until the target's geometry is available.
struct SVGFilterRegion: Equatable, Sendable {
	var x, y, width, height: Double?

	func resolved(box: CGRect?, defaults: CGRect) -> CGRect {
		let unit = box ?? CGRect(x: 0, y: 0, width: 1, height: 1)
		return CGRect(
			x: x.map { unit.minX + $0 * unit.width } ?? defaults.minX,
			y: y.map { unit.minY + $0 * unit.height } ?? defaults.minY,
			width: width.map { $0 * unit.width } ?? defaults.width,
			height: height.map { $0 * unit.height } ?? defaults.height
		)
	}
}

struct SVGFilterStep: Equatable, Sendable {
	var result: String?
	var input: String?
	var linearRGB = true
	var lightingColor = Color.white
	var region = SVGFilterRegion()
}
