import CoreText
import Foundation

/// Some Apple fonts have one optical tracking curve with a nonzero
/// selector. Core Text uses untracked advances for those faces. Interpolate
/// that curve for horizontal runs, leaving ordinary system tracking alone.
struct SVGFontTracking {
	private let face: CGFont
	private let scale: Double
	private let tracking: Double

	init?(_ font: CTFont) {
		let upem = CTFontGetUnitsPerEm(font)
		guard upem > 0, let data = CTFontCopyTable(font, 0x7472616B, []) as Data?, // trak
			  let shift = Self.adjustment(data, size: CTFontGetSize(font)) else { return nil }
		face = CTFontCopyGraphicsFont(font, nil)
		scale = CTFontGetSize(font) / Double(upem)
		tracking = shift * scale
	}

	func advance(for glyph: CGGlyph, font: CTFont, shaped: CGFloat) -> CGFloat {
		var id = glyph, advance: Int32 = 0
		guard face.getGlyphAdvances(glyphs: &id, count: 1, advances: &advance), advance > 0 else { return shaped }
		let unkerned = CTFontGetAdvancesForGlyphs(font, .horizontal, &id, nil, 1)
		return shaped - unkerned + Double(advance) * scale + tracking
	}

	/// A GPOS table can supply mark positioning without supplying kern.
	/// Inspect the OpenType feature directory before falling back to
	/// the legacy pair table. The Font Manager owns both inputs.
	static func usesLegacyKerning(_ font: CTFont) -> Bool {
		guard CTFontCopyTable(font, 0x6B65726E, []) != nil else { return false } // kern
		guard let gpos = CTFontCopyTable(font, 0x47504F53, []) as Data? else { return true }
		return !hasKernFeature(gpos)
	}

	static func hasKernFeature(_ data: Data) -> Bool {
		func word(_ i: Int) -> Int { Int(data[data.startIndex + i]) * 256 + Int(data[data.startIndex + i + 1]) }
		guard data.count >= 10, word(0) == 1 else { return false }
		let directory = word(6)
		guard directory >= 10, directory + 2 <= data.count else { return false }
		let count = word(directory)
		guard directory + 2 + count * 6 <= data.count else { return false }
		for i in 0..<count {
			let record = directory + 2 + i * 6
			if word(record) == 0x6B65 && word(record + 2) == 0x726E { return true }
		}
		return false
	}

	/// AAT table offsets are relative to the beginning of the table.
	static func adjustment(_ data: Data, size: Double) -> Double? {
		let start = data.startIndex
		func word(_ at: Int) -> Int { Int(data[start + at]) * 256 + Int(data[start + at + 1]) }
		func signed(_ at: Int) -> Double { Double(Int16(bitPattern: UInt16(word(at)))) }
		func fixed(_ at: Int) -> Double { signed(at) + Double(word(at + 2)) / 65_536 }
		guard data.count >= 12, size.isFinite, size > 0, fixed(0) == 1, word(4) == 0 else { return nil }
		let header = word(6)
		guard header >= 12, header + 16 <= data.count, word(header) == 1, fixed(header + 8) != 0 else { return nil }
		let count = word(header + 2)
		let sizes = word(header + 4) * 65_536 + word(header + 6)
		let values = word(header + 14)
		guard count > 0, count <= 4096, sizes + 4 * count <= data.count,
			  values + 2 * count <= data.count else { return nil }
		var previousSize = fixed(sizes), previousValue = signed(values)
		for index in 1..<count where size > previousSize {
			let nextSize = fixed(sizes + 4 * index)
			let nextValue = signed(values + 2 * index)
			guard nextSize > previousSize else { return nil }
			if size <= nextSize {
				return previousValue + (nextValue - previousValue) * (size - previousSize) / (nextSize - previousSize)
			}
			previousSize = nextSize
			previousValue = nextValue
		}
		return previousValue
	}
}
