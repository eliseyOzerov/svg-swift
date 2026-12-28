import CoreGraphics
import Foundation

/// Resolve inline and referenced text paths in text's user coordinates.
/// Only absolute distances are calibrated against the authored pathLength.
struct SVGTextPathGeometry {
	let curve: SVGMeasuredPath
	let startOffset: Double
	let reversed: Bool
	var length: Double { curve.length }

	init?(_ path: SVGTextPathData, document: SVGDocument) {
		let nominal: Double?
		if let d = path.path, !d.isEmpty,
		   let geometry = SVGMeasuredPath(SVGPathDataParser.parse(d).cgPath, tolerance: 0.5) {
			curve = geometry
			nominal = nil
		} else {
			guard let href = path.href, href.hasPrefix("#") else { return nil }
			let name = String(href.dropFirst())
			let element = document.defs.reusableElements[name]?.first ?? document.element(id: name)
			guard let model = element?.geometryPath else { return nil }
			var matrix = element?.attributes?.transform.cgAffineTransform ?? .identity
			let projected = model.cgPath.copy(using: &matrix) ?? model.cgPath
			guard let geometry = SVGMeasuredPath(projected, tolerance: 0.5) else { return nil }
			curve = geometry
			nominal = element?.attributes?.pathLength
		}
		let offset = SVGLengthParser.parse(path.startOffset, percentageBasis: .custom(curve.length)) ?? 0
		if let nominal, nominal > 0, !path.startOffset.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("%") {
			startOffset = offset * curve.length / nominal
		} else {
			startOffset = offset
		}
		reversed = path.side == .right
	}

	/// For automatic spacing, preserve the distance between letters at
	/// half the x-height. On a bend this differs from the baseline arc.
	/// Avoid expanding across corners or into another subpath.
	func opticalAdvance(from start: Double, distance: Double, offset: Double) -> Double {
		guard start >= 0, distance > 0, distance.isFinite, start + distance <= length,
			  !curve.isStraight else { return distance }
		let origin = project(CGPoint(x: start, y: offset))
		func chord(_ advance: Double) -> Double {
			let target = project(CGPoint(x: start + advance, y: offset))
			return hypot(target.x - origin.x, target.y - origin.y)
		}
		let ordinary = chord(distance)
		guard abs(ordinary - distance) > 1.0 / 128 else { return distance }
		var low = ordinary < distance ? distance : distance * 0.5
		var high = ordinary < distance ? min(distance * 1.5, length - start) : distance
		guard chord(low) <= distance, chord(high) >= distance else { return distance }
		for _ in 0..<12 {
			let mid = (low + high) / 2
			if chord(mid) < distance { low = mid } else { high = mid }
		}
		let candidate = (low + high) / 2
		return abs(chord(candidate) - distance) <= 1.0 / 64 ? candidate : distance
	}

	func sample(_ distance: Double) -> SVGMeasuredPath.Sample {
		if !reversed { return curve.sample(distance: distance) }
		let original = curve.sample(distance: length - distance)
		let tilt = original.angle > 0 ? original.angle - .pi : original.angle + .pi
		return .init(point: original.point, angle: tilt)
	}
}
