import CoreGraphics
import CoreText
import Foundation
import SwiftUI

/// Convert Core Text glyph masks to sRGB coverage before compositing.
/// Draw separately to keep antialiasing local when neighboring glyphs overlap.
struct SVGGlyphRaster {
	private let run: SVGTextLayout.Run
	private let device: CGAffineTransform
	private let frames: [CGRect]
	private let stroke: SVGGlyphStroke?
	let bounds: CGRect
	let work: CGFloat

	/// Core Text's grayscale smoothing varies with the luminance of the
	/// paint. Convert a black-on-white mask to linear light, blend between
	/// the estimated foreground and background, then undo the sRGB blend.
	private static let maskCoverage: [[UInt8]] = (0...3).map { bucket in
		let foreground = Double(level(bucket)) / 255
		let background = 1 - foreground
		func linear(_ value: Double) -> Double {
			value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
		}
		let dark = linear(foreground), light = linear(background)
		return (0...255).map { sample in
			let coverage = Double(255 - sample) / 255
			let blend = dark + (light - dark) * coverage
			let srgb = blend <= 0.0031308 ? 12.92 * blend : 1.055 * pow(blend, 1 / 2.4) - 0.055
			let alpha = (background - srgb) / (background - foreground)
			return UInt8(clamping: Int((255 * alpha).rounded()))
		}
	}

	private static func level(_ value: Int) -> Int {
		(value << 5) | (value << 2) | (value >> 1)
	}

	private static let smoothedCoverage: [[UInt8]] = maskCoverage.map { table in
		(0...255).map { (white: Int) -> UInt8 in
			let intensity = (white * white + 128) / 255
			return table[255 - intensity]
		}
	}

	static func table(for color: Color, nativeFill: Bool = true) -> [UInt8] {
		// With grayscale smoothing the calibrated foreground ranges
		// from black to half brightness, quantized on a 3-bit grid.
		func channel(_ c: Double) -> Int { level(Int((min(1, max(0, c)) * 255).rounded()) >> 6) }
		let luminance = 54 * channel(color.red) + 183 * channel(color.green) + 19 * channel(color.blue)
		return (nativeFill ? smoothedCoverage : maskCoverage)[luminance >> 13]
	}

	init?(_ run: SVGTextLayout.Run, device: CGAffineTransform, includeStroke: Bool = false) {
		guard !run.glyphs.isEmpty || !run.decorations.isEmpty, device.a * device.d - device.b * device.c != 0,
			  !run.glyphs.contains(where: { $0.stretched != nil || CTFontGetSymbolicTraits($0.font).contains(.traitColorGlyphs) }) else { return nil }
		let frames = run.glyphs.map { $0.bounds.applying(device).insetBy(dx: -3, dy: -3).integral }
		var work = frames.reduce(0.0) { $0 + $1.width * $1.height }
		var bounds = frames.reduce(CGRect.null) { $0.union($1) }
		for line in run.decorations {
			guard SVGRasterSurface.color(line.style.fill, current: line.style.color) != nil else { return nil }
			let region = line.bounds.applying(device).integral
			bounds = bounds.union(region)
			work += region.width * region.height
		}
		guard work <= 16_777_216, frames.allSatisfy({
			!$0.isEmpty && abs($0.minX) < 16_777_216 && abs($0.minY) < 16_777_216
		}) else { return nil }
		let attrs = run.attributes
		if includeStroke, attrs.stroke != .none, attrs.strokeWidth > 0, attrs.strokeOpacity > 0 {
			guard let outline = SVGGlyphStroke(run, device: device) else { return nil }
			stroke = outline
			bounds = bounds.union(outline.bounds)
			work += outline.work
		} else { stroke = nil }
		self.run = run
		self.device = device
		self.frames = frames
		self.bounds = bounds
		self.work = work
	}

	static func draw(_ run: SVGTextLayout.Run, color: Color, opacity: Double, in context: GraphicsContext, includeStroke: Bool = false) -> Bool {
		guard !run.glyphs.isEmpty || !run.decorations.isEmpty else { return true }
		let scale = context.environment.displayScale
		let device = context.transform.concatenating(.init(scaleX: scale, y: scale))
		return surface(run, device: device, scale: scale, color: color, opacity: opacity, includeStroke: includeStroke)?
			.draw(in: context, opacity: run.opacity) ?? false
	}

	static func surface(_ run: SVGTextLayout.Run, device: CGAffineTransform, scale: CGFloat,
						color: Color, opacity: Double, includeStroke: Bool) -> SVGRasterSurface? {
		guard let glyphs = Self(run, device: device, includeStroke: includeStroke),
			let canvas = SVGRasterSurface(region: glyphs.bounds, scale: scale, transform: .identity),
			glyphs.paint(on: canvas, color: color, opacity: opacity) else { return nil }
		return canvas
	}

	func paint(on canvas: SVGRasterSurface, color: Color, opacity: Double, viewport: CGRect? = nil) -> Bool {
		// Underlines and overlines sit behind the glyphs. A strike is
		// painted last. All three share the run's isolated opacity.
		for line in run.decorations where line.style.line != .strike {
			guard paint(line, on: canvas, viewport: viewport) else { return false }
		}
		for operation in run.attributes.paintOrder.resolvedOperations {
			switch operation {
			case .fill where color.alpha > 0 && opacity > 0 && !run.glyphs.isEmpty:
				guard paintGlyphs(on: canvas, color: color, opacity: opacity, viewport: viewport) else { return false }
			case .stroke:
				if let stroke, !stroke.paint(on: canvas, viewport: viewport) { return false }
			default: break
			}
		}
		for line in run.decorations where line.style.line == .strike {
			guard paint(line, on: canvas, viewport: viewport) else { return false }
		}
		return true
	}

	private func paint(_ line: SVGTextLayout.Decoration, on surface: SVGRasterSurface, viewport: CGRect?) -> Bool {
		guard let color = SVGRasterSurface.color(line.style.fill, current: line.style.color) else { return false }
		var matrix = line.transform.concatenating(device)
		let opacity = line.style.opacity
		// Isolated text allocates a layer around its inline cells. Clip
		// decorations there before computing subpixel edge coverage.
		let limit = run.isolationBounds?.applying(device).integral
		let visible = (limit ?? surface.rect).intersection(viewport ?? surface.rect)
		guard !visible.isEmpty else { return true }
		if matrix.b == 0, matrix.c == 0 {
			var rect = line.rect.applying(matrix)
			if let limit { rect = rect.intersection(limit) }
			guard !rect.isEmpty else { return true }
			guard let box = SVGRectangleCoverage(rect) else { return false }
			box.paint(on: surface, color: color, opacity: opacity, viewport: viewport)
			return true
		}
		let path = CGPath(rect: line.rect, transform: &matrix)
		return SVGPathCoverage.paint(path, on: surface, rule: .winding, color: color, opacity: opacity,
									 convexCurve: true, viewport: visible)
	}

	/// Apply the same quantized origin, rotation and font size to
	/// the native fill mask and its independently rasterized stroke.
	struct Placement {
		let font: CTFont
		let orientation: CGAffineTransform
		let origin: CGPoint
		let mapping: CGAffineTransform
		let samples: CGSize

		init?(_ glyph: SVGTextLayout.Glyph, device: CGAffineTransform, scaled: inout [CTFont: CTFont]) {
			let matrix = glyph.matrix.concatenating(device)
			// Chromium's software glyph cache uses a 1/1024 transform
			// grid. Decompose the matrix around the baseline so skew
			// stays in the text matrix rather than changing the point size.
			let size = Float(CTFontGetSize(glyph.font))
			func grid(_ value: CGFloat) -> Float { floor(Float(value) * 1024 + 0.5) / 1024 }
			func snapped(_ value: CGFloat) -> Float { grid(value) * size }
			let a = snapped(matrix.a), b = snapped(matrix.b)
			let c = snapped(matrix.c), d = snapped(matrix.d)
			guard a != 0 || b != 0 else { return nil }
			// Normalize the dominant component first to avoid overflow.
			let cosine: Float, sine: Float
			if abs(a) >= abs(b) {
				let slope = b / a
				cosine = 1 / sqrt(1 + slope * slope)
				sine = cosine * slope
			} else {
				let slope = a / b
				sine = 1 / sqrt(1 + slope * slope)
				cosine = sine * slope
			}
			// Round only after projecting onto the perpendicular.
			let vertical = abs(Float(Double(cosine) * Double(d) - Double(sine) * Double(c)))
			guard vertical.isFinite, vertical > 0, vertical <= 16_384 else { return nil }
			let inverse = 1 / vertical
			let orientation = b == 0 && c == 0 && a > 0 && d < 0
				? CGAffineTransform(scaleX: CGFloat(a / vertical), y: 1)
				: CGAffineTransform(a: CGFloat(a * inverse), b: CGFloat(-b * inverse),
					c: CGFloat(c * inverse), d: CGFloat(-d * inverse), tx: 0, ty: 0)
			let font: CTFont
			if vertical == size { font = glyph.font }
			else if let cached = scaled[glyph.font], CTFontGetSize(cached) == CGFloat(vertical) {
				font = cached
			} else {
				font = CTFontCreateCopyWithAttributes(glyph.font, CGFloat(vertical), nil, nil)
				scaled[glyph.font] = font
			}
			// Quantize parallel to the baseline on the quarter-pixel
			// grid. Snap the perpendicular axis to a device pixel.
			let gridX: CGFloat = abs(orientation.a) < 1e-9 ? 1 : 4
			let gridY: CGFloat = abs(orientation.b) < 1e-9 ? 1 : 4
			let x = floor(CGFloat(Float(matrix.tx)) * gridX + 0.5) / gridX
			let y = floor(CGFloat(Float(matrix.ty)) * gridY + 0.5) / gridY
			self.font = font
			self.orientation = orientation
			self.origin = CGPoint(x: x, y: y)
			self.mapping = CGAffineTransform(a: CGFloat(grid(matrix.a)), b: CGFloat(grid(matrix.b)),
				c: -CGFloat(grid(matrix.c)), d: -CGFloat(grid(matrix.d)), tx: 0, ty: 0)
			self.samples = CGSize(width: gridX, height: gridY)
		}
	}

	/// Core Text on UIKit ignores the grayscale font smoothing request.
	/// Approximate the desktop ink expansion with a single winding fill.
	/// Use device-space offsets so the baseline stays fixed under scaling.
	private static func drawGlyph(_ id: CGGlyph, font: CTFont, at origin: CGPoint,
		orientation m: CGAffineTransform, smooth: Bool, mask: CGContext) {
		#if canImport(UIKit)
		// Measured weight grows with size up to 0.3 device pixels.
		// Diagonal text loses that weight at 45 degrees (cos 2θ).
		let scale = sqrt(abs(m.a * m.d + m.b * m.c))
		if smooth, scale > 0, let path = CTFontCreatePathForGlyph(font, id, nil), !path.isEmpty {
			let radius = min(0.30, 0.0058 * CTFontGetSize(font) * scale)
			for x in [-radius, radius] {
				for y in [CGFloat.zero, 2 * radius] {
					var matrix = m
					matrix.tx = origin.x + x
					matrix.ty = origin.y + y
					mask.saveGState()
					mask.concatenate(matrix)
					mask.addPath(path)
					mask.restoreGState()
				}
			}
			mask.fillPath()
			return
		}
		#endif
		var point = origin.applying(m.inverted())
		var glyph = id
		mask.textMatrix = m
		CTFontDrawGlyphs(font, &glyph, &point, 1, mask)
	}

	private func paintGlyphs(on canvas: SVGRasterSurface, color: Color, opacity: Double, viewport: CGRect?) -> Bool {
		let width = frames.map(\.width).max() ?? 0, height = frames.map(\.height).max() ?? 0
		guard width > 0, height > 0, width * height <= 1_048_576,
			let mask = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8,
				bytesPerRow: Int(width) * 4, space: CGColorSpaceCreateDeviceRGB(),
				bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
			let data = mask.data else { return false }
		let smooth = run.attributes.textRendering != .geometricPrecision
		mask.setAllowsFontSubpixelQuantization(false)
		mask.setShouldSubpixelQuantizeFonts(false)
		mask.setAllowsFontSubpixelPositioning(true)
		mask.setShouldSubpixelPositionFonts(true)
		mask.setShouldAntialias(true)
		mask.setShouldSmoothFonts(smooth)
		#if canImport(UIKit)
		if smooth { mask.setFlatness(1) }
		#endif
		mask.setFillColor(gray: 0, alpha: 1)
		let levels = data.assumingMemoryBound(to: UInt8.self)
		let stride = canvas.raster.width
		let table = Self.table(for: color)
		let rgb = SIMD4<UInt16>(truncatingIfNeeded: SVGRasterSurface.pixel(color, opacity: opacity))
		var scaled: [CTFont: CTFont] = [:]
		return canvas.withPixels { pixels in
			for (glyph, frame) in zip(run.glyphs, frames) {
				let visible = frame.intersection(canvas.rect).intersection(viewport ?? canvas.rect)
				guard !visible.isEmpty else { continue }
				guard let placement = Placement(glyph, device: device, scaled: &scaled) else { return false }
				let font = placement.font, orientation = placement.orientation
				let x = placement.origin.x, y = placement.origin.y
				let point = CGPoint(x: x - frame.minX, y: height - (y - frame.minY))
				let w = Int(frame.width), h = Int(frame.height)
				for row in 0..<h { memset(data + row * mask.bytesPerRow, 255, w * 4) }
				Self.drawGlyph(glyph.id, font: font, at: point, orientation: orientation, smooth: smooth, mask: mask)
				mask.flush()
				let origin = Int(frame.minY - canvas.rect.minY) * stride + Int(frame.minX - canvas.rect.minX)
				let x0 = Int(visible.minX - frame.minX), y0 = Int(visible.minY - frame.minY)
				for row in y0 ..< y0 + Int(visible.height) {
					let address = row * mask.bytesPerRow
					for i in x0 ..< x0 + Int(visible.width) {
						let white = levels[address + i * 4 + 1]
						if white == 255 { continue }
						let coverage = smooth ? table[Int(white)] : 255 - white
						let index = origin + row * stride + i
						pixels[index] = SVGRasterSurface.blend(rgb, over: pixels[index], coverage: coverage, paired: false)
					}
				}
			}
			return true
		}
	}
}
