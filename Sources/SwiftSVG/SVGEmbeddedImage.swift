import CoreGraphics
import Foundation
import ImageIO
import SwiftUI

/// Only explicitly embedded raster bytes are decoded. A URL, file path,
/// nested document or mismatched content type never reaches a loader.
struct SVGEmbeddedImage {
	let image: CGImage

	/// Only the package resource is read. No input string is used as a path.
	static let missingLocalImage: SVGEmbeddedImage? = {
		guard let url = Bundle.module.url(forResource: "broken_image", withExtension: "png", subdirectory: "Chromium"),
			let source = CGImageSourceCreateWithURL(url as CFURL, nil),
			let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
		return SVGEmbeddedImage(image: image)
	}()

	private init(image: CGImage) {
		self.image = image
	}

	init?(_ href: String) {
		guard href.utf8.count <= 12 * 1_048_576, href.prefix(5).lowercased() == "data:",
			let comma = href.firstIndex(of: ",") else { return nil }
		let metadata = href[href.index(href.startIndex, offsetBy: 5)..<comma].lowercased().split(separator: ";")
		guard metadata.last == "base64", let type = metadata.first else { return nil }
		let payload = href[href.index(after: comma)...]
		guard let data = Data(base64Encoded: payload.filter { !$0.isWhitespace }),
			data.count <= 8 * 1_048_576 else { return nil }
		switch type {
		case "image/png": guard data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else { return nil }
		case "image/jpeg": guard data.starts(with: [255, 216, 255]) else { return nil }
		case "image/gif":
			guard data.starts(with: "GIF87a".utf8) || data.starts(with: "GIF89a".utf8) else { return nil }
		case "image/webp":
			guard data.starts(with: "RIFF".utf8), data.dropFirst(8).starts(with: "WEBP".utf8) else { return nil }
		default: return nil
		}

		guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
			let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
			let width = info[kCGImagePropertyPixelWidth] as? Int,
			let height = info[kCGImagePropertyPixelHeight] as? Int,
			width > 0, height > 0, width <= 8192, height <= 8192, width * height <= 4_194_304,
			let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil),
			decoded.width == width, decoded.height == height
		else { return nil }
		image = decoded
	}

	func destination(in viewport: Rect, aspect: SVGPreserveAspectRatio) -> CGRect? {
		let size = Rect(x: 0, y: 0, width: Double(image.width), height: Double(image.height))
		guard let transform = aspect.viewBoxTransform(from: size, to: viewport) else { return nil }
		return size.cgRect.applying(transform.cgAffineTransform)
	}

	func draw(in context: GraphicsContext, viewport: Rect, aspect: SVGPreserveAspectRatio, hint: SVGImageRendering) {
		if hint == .auto, context.transform.a > 0, context.transform.d > 0,
		   let sampling = SVGImageSampling(image: image, viewport: viewport, aspect: aspect),
		   sampling.draw(image, in: context) { return }
		guard let destination = destination(in: viewport, aspect: aspect) else { return }
		let quality: Image.Interpolation = hint == .optimizeSpeed ? .none : hint == .optimizeQuality ? .high : .medium
		context.draw(Image(decorative: image, scale: 1).interpolation(quality), in: destination)
	}
}

extension SVGFilterGraph {
	func image(_ href: String?, aspect: SVGPreserveAspectRatio, subregion: SVGFilterRegion, activeFilter: String,
			   clip: CGRect) -> Buffer? {
		let area = subregion.resolved(box: boxUnits ? bounds : nil, defaults: region)
		guard let href, area.size.width > 0, area.size.height > 0, area.minX.isFinite, area.minY.isFinite,
			area.maxX.isFinite, area.maxY.isFinite,
			let canvas = SVGRasterSurface(region: region, scale: surface.scale, transform: surface.transform)
		else { return nil }
		let raster = canvas.raster
		if href.hasPrefix("#") {
			// Resolve only leaf geometry. A reference to the filtered shape
			// paints its original geometry without re-entering this filter.
			// Preserve the fallback for unrelated nested effects.
			let key = String(href.dropFirst())
			guard let element = document.defs.reusableElements[key]?.first ?? document.element(id: key),
				let model = element.geometryPath, let attributes = element.attributes,
				attributes.filterID == nil || attributes.filterID == activeFilter,
				attributes.clipPath == .none, attributes.maskID == nil,
				let fill = SVGRasterSurface.color(attributes.fill, current: attributes.color),
				let stroke = SVGRasterSurface.color(attributes.stroke, current: attributes.color)
			else { return nil }
			if !attributes.canRender { return constant(.zero) }
			let local = attributes.transform.cgAffineTransform
				.concatenating(CGAffineTransform(translationX: area.minX, y: area.minY))
			let painted = attributes.opacity == 1 && attributes.fillOpacity == 1 && stroke.alpha == 0 &&
				attributes.shapeRendering != .crispEdges &&
				SVGRoundedCoverage.Geometry(element)?.paint(on: canvas, color: fill, local: local, cropToImage: true, clip: clip) == true
			if !painted {
				raster.concatenate(local)
				raster.setAlpha(attributes.opacity)
				raster.beginTransparencyLayer(auxiliaryInfo: nil)
				canvas.paint(path: model.cgPath, attributes: attributes, fill: fill, stroke: stroke)
				raster.endTransparencyLayer()
			}
		} else {
			let viewport = Rect(x: area.minX, y: area.minY, width: area.width, height: area.height)
			guard let bitmap = SVGEmbeddedImage(href),
				let rect = bitmap.destination(in: viewport, aspect: aspect) else { return nil }
			raster.translateBy(x: rect.minX, y: rect.maxY)
			raster.scaleBy(x: 1, y: -1)
			raster.draw(bitmap.image, in: CGRect(origin: .zero, size: rect.size))
		}
		return canvas.withPixels { Buffer(pixels: Array($0), linear: false, region: area) }
	}
}
