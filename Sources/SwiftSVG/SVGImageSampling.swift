import CoreGraphics
import Foundation
import SwiftUI

/// The browser fits a bitmap into a destination for "meet", and crops
/// its source for "slice". The latter must not sample a neighboring row
/// just outside the cropped image. Work in the same single-precision
/// coordinates as the browser's image pipeline.
struct SVGImageSampling {
	private let source: CGRect
	private let destination: CGRect

	init?(image: CGImage, viewport: Rect, aspect: SVGPreserveAspectRatio) {
		let iw = Float(image.width), ih = Float(image.height)
		let w = Float(viewport.width), h = Float(viewport.height)
		let x = Float(viewport.x), y = Float(viewport.y)
		guard w > 0, h > 0, w.isFinite, h.isFinite, x.isFinite, y.isFinite else { return nil }
		let ratio = ih / iw
		let align = aspect.align
		let ax: Float = align.usesMidX ? 0.5 : align.usesMaxX ? 1 : 0
		let ay: Float = align.usesMidY ? 0.5 : align.usesMaxY ? 1 : 0
		var sw = iw, sh = ih, dw = w, dh = h
		if align != .none {
			if aspect.meetOrSlice == .slice {
				if h < w * ratio { sh = h * (iw / w) }
				if w < h / ratio { sw = w * (ih / h) }
			} else {
				dw = min(w, h / ratio)
				dh = min(h, w * ratio)
			}
		}
		let left = iw * ax - sw * ax, top = ih * ay - sh * ay
		let dx = dw == w ? x : x + w * ax - dw * ax
		let dy = dh == h ? y : y + h * ay - dh * ay
		source = CGRect(x: CGFloat(left), y: CGFloat(top), width: CGFloat(sw), height: CGFloat(sh))
		destination = CGRect(x: CGFloat(dx), y: CGFloat(dy), width: CGFloat(dw), height: CGFloat(dh))
	}

	func draw(_ image: CGImage, in context: GraphicsContext) -> Bool {
		guard let canvas = SVGRasterSurface(region: destination, in: context) else { return false }
		let frame = destination.applying(canvas.transform)
		let clip = context.clipBoundingRect.applying(canvas.transform)
		let visible = canvas.rect.intersection(clip.integral)
		guard !visible.isEmpty else { return true }
		guard max(abs(canvas.rect.minX), abs(canvas.rect.minY), abs(canvas.rect.maxX), abs(canvas.rect.maxY)) < 32_768,
			  let coverage = SVGRectangleCoverage(frame),
			  let x = Axis(source.minX, source.maxX, frame.minX, frame.maxX),
			  let y = Axis(source.minY, source.maxY, frame.minY, frame.maxY) else { return false }

		let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
		let crop = bounds.intersection(source.integral)
		guard !crop.isEmpty, let selected = crop == bounds ? image : image.cropping(to: crop),
			  let grid = Grid(image: selected, scaleX: x.scale, scaleY: y.scale) else { return false }
		let xs = x.samples(input: grid.width, output: canvas.raster.width, start: visible.minX)
		let ys = y.samples(input: grid.height, output: canvas.raster.height)
		grid.paint(on: canvas, xs: xs, ys: ys, coverage: frame == canvas.rect ? nil : coverage)
		return canvas.draw(in: context, opacity: 1)
	}

	private struct Sample {
		let first, second: Int
		let weight: UInt16
	}

	private struct Axis {
		let scale, offset, length, extent: Float
		let original: Int
		let low, high: CGFloat

		init?(_ a: CGFloat, _ b: CGFloat, _ start: CGFloat, _ end: CGFloat) {
			length = Float(b) - Float(a)
			extent = Float(end) - Float(start)
			guard length > 0, end - start >= 1 / 256 else { return nil }
			scale = extent / length
			offset = (Float(start) - Float(a) * scale) + Float(floor(a)) * scale
			guard scale > 0, scale.isFinite, offset.isFinite else { return nil }
			original = Int(ceil(b) - floor(a))
			low = start
			high = end
		}

		/// The software sampler maps the first visible pixel of each
		/// scanline, then steps horizontally in 32.32 fixed point. Each
		/// partial-coverage edge starts its own span.
		func samples(input: Int, output: Int, start: CGFloat? = nil) -> [Sample] {
			let reduction = Float(input) / Float(original)
			let inverse = 1 / (extent / (length * reduction))
			let translate = -offset * inverse
			let step = Int64(Double(inverse) * 4_294_967_296)
			let origin = floor(low)
			let first = Int(max(start ?? origin, ceil(low)) - origin)
			let end = Int(floor(high) - origin)
			func map(_ index: Int) -> Int64 {
				let value = (Float(origin) + Float(index) + 0.5) * inverse + translate
				return Int64(Double(value) * 4_294_967_296) - 2_147_483_648
			}
			let base = map(first)
			return (0..<output).map { i in
				let center = start == nil || i < first || i >= end ? map(i) : base + Int64(i - first) * step
				let pixel = Int(center >> 32)
				return Sample(first: min(input - 1, max(0, pixel)), second: min(input - 1, max(0, pixel + 1)),
					weight: UInt16((center >> 28) & 15))
			}
		}
	}

	/// Keep the decoded buffer alive and reduce it in place. The output
	/// cursor is always behind the next unread input pixel.
	private struct Grid {
		typealias Pixel = SVGRasterSurface.Pixel
		typealias Wide = SIMD4<UInt16>
		let bitmap: CGContext
		let pixels: UnsafeMutablePointer<Pixel>
		private(set) var width: Int
		private(set) var height: Int

		init?(image: CGImage, scaleX: Float, scaleY: Float) {
			width = image.width
			height = image.height
			guard let space = CGColorSpace(name: CGColorSpace.sRGB),
				  let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
					bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
				  let data = bitmap.data else { return nil }
			self.bitmap = bitmap
			pixels = data.assumingMemoryBound(to: Pixel.self)
			bitmap.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
			bitmap.flush()

			// Pick the smallest level that still covers both rounded target
			// dimensions. A source with an odd width rounds up at each level.
			let targetWidth = max(1, (Float(width) * scaleX).rounded())
			let targetHeight = max(1, (Float(height) * scaleY).rounded())
			var requestedWidth = width, requestedHeight = height
			while requestedWidth > 1 || requestedHeight > 1 {
				let w = (requestedWidth + 1) / 2, h = (requestedHeight + 1) / 2
				guard Float(w) >= targetWidth, Float(h) >= targetHeight else { break }
				requestedWidth = w
				requestedHeight = h
			}

			// The requested size rounds up. Internal mip levels round down.
			// Do not compound interpolation by resizing at every odd level.
			while width > requestedWidth || height > requestedHeight {
				let w = width / 2, h = height / 2
				if w < requestedWidth || h < requestedHeight {
					resize(to: requestedWidth, requestedHeight)
					width = requestedWidth
					height = requestedHeight
					break
				}
				halve(to: w, h)
				width = w
				height = h
			}
		}

		/// Adjacent pairs have equal weight. For an odd dimension, use
		/// overlapping triples with weights 1:2:1 so both ends contribute.
		private func halve(to w: Int, _ h: Int) {
			let oddX = !width.isMultiple(of: 2)
			let oddY = !height.isMultiple(of: 2)
			let shift: UInt16 = (oddX ? 2 : 1) + (oddY ? 2 : 1)
			for y in 0..<h {
				for x in 0..<w {
					func row(_ j: Int) -> Wide {
						let i = j * width + 2 * x
						let a = Wide(truncatingIfNeeded: pixels[i])
						let b = Wide(truncatingIfNeeded: pixels[i + 1])
						return oddX ? a &+ b &+ b &+ Wide(truncatingIfNeeded: pixels[i + 2]) : a &+ b
					}
					let a = row(2 * y)
					let b = row(2 * y + 1)
					let sum = oddY ? a &+ b &+ b &+ row(2 * y + 2) : a &+ b
					pixels[y * w + x] = Pixel(truncatingIfNeeded: sum &>> shift)
				}
			}
		}

		private func resize(to w: Int, _ h: Int) {
			// An odd source dimension puts the new pixel centers between
			// different pairs of neighbors. Interpolate before rounding.
			typealias Sum = SIMD4<UInt32>
			let dx = UInt32(w * 2), dy = UInt32(h * 2), denominator = dx * dy
			for y in 0..<h {
				let v = (2 * y + 1) * height - h
				let y0 = v / (2 * h), y1 = min(y0 + 1, height - 1)
				let fy = UInt32(v % (2 * h))
				for x in 0..<w {
					let u = (2 * x + 1) * width - w
					let x0 = u / (2 * w), x1 = min(x0 + 1, width - 1)
					let fx = UInt32(u % (2 * w))
					func row(_ j: Int) -> Sum {
						let a = Sum(truncatingIfNeeded: pixels[j * width + x0]), b = Sum(truncatingIfNeeded: pixels[j * width + x1])
						return a &* (dx - fx) &+ b &* fx
					}
					let value = row(y0) &* (dy - fy) &+ row(y1) &* fy
					pixels[y * w + x] = Pixel(truncatingIfNeeded: (value &+ (denominator / 2)) / denominator)
				}
			}
		}

		/// Interpolate premultiplied channels with four fractional bits.
		func paint(on canvas: SVGRasterSurface, xs: [Sample], ys: [Sample], coverage: SVGRectangleCoverage?) {
			let left = Int(canvas.rect.minX), top = Int(canvas.rect.minY)
			withExtendedLifetime(bitmap) {
				canvas.withPixels { output in
					for (j, y) in ys.enumerated() {
						for (i, x) in xs.enumerated() {
							func blend(_ row: Int) -> Wide {
								let a = Wide(truncatingIfNeeded: pixels[row * width + x.first]), b = Wide(truncatingIfNeeded: pixels[row * width + x.second])
								return a &* (16 - x.weight) &+ b &* x.weight
							}
							let mixed = blend(y.first) &* (16 - y.weight) &+ blend(y.second) &* y.weight
							var pixel = mixed &>> 8
							if let coverage {
								let amount = coverage.fillCoverage(column: left + i, row: top + j)
								pixel = (pixel &* (amount + 1)) &>> 8
							}
							output[j * xs.count + i] = Pixel(truncatingIfNeeded: pixel)
						}
					}
				}
			}
		}
	}
}
