// Diagnostic only. The strict check continues to take individual snapshots
// of the public SVG view, including its native interaction overlay.
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI
#if PUBLIC_VIEW
import SwiftSVG
#else
@testable import SwiftSVG
#endif

private struct Shot: Decodable {
    let name, svg: String
    let x, y, w, h: Int
    let t: Double
    var bounds: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

private struct Item {
    let shot: Shot
    let document: SVGDocument

    #if PUBLIC_VIEW
    /// Each source has its own viewport and definitions registry.
    func placed(at origin: CGPoint, in side: CGFloat) -> SVGDocument {
        let viewport = SVGViewportData(id: document.id ?? "",
            x: origin.x, y: origin.y, width: shot.bounds.width, height: shot.bounds.height,
            viewBox: document.viewBox, preserveAspectRatio: document.preserveAspectRatio,
            attributes: document.rootAttributes, children: document.elements)
        var page = document
        page.viewBox = Rect(x: 0, y: 0, width: side, height: side)
        page.elements = [.svg(viewport)]
        page.rootAttributes = .defaults
        page.preserveAspectRatio = .default
        return page
    }
    #endif

    init(_ shot: Shot) throws {
        self.shot = shot
        guard let parsed = SVGParser(languagePreferences: ["en-US", "en"]).parse(shot.svg)
        else { throw Failure.parse(shot.name) }
        document = parsed
    }
}

private enum Failure: Error {
    case parse(String)
    case raster
    case crop(String)
}

/// Match the frozen browser's software compositor. The outer pixel of
/// adjacent 256-pixel tiles overlaps for sampling. Copy each pixel once.
/// Placement is determined before rendering, independently of image data.
private struct Tile {
    static let side = 256
    static let step = side - 2
    let origin: CGPoint
    let content: CGRect

    init(x: Int, y: Int, width: Int, height: Int) {
        origin = CGPoint(x: x, y: y)
        let left = x == 0 ? 0 : 1, top = y == 0 ? 0 : 1
        content = CGRect(x: left, y: top, width: min(width - x, Self.side - 1) - left,
                         height: min(height - y, Self.side - 1) - top)
    }

    var deviceBounds: CGRect { content.offsetBy(dx: origin.x, dy: origin.y) }

    @MainActor func render(_ items: [Item], scale: CGFloat) throws -> CGImage? {
        let area = deviceBounds.applying(.init(scaleX: 1 / scale, y: 1 / scale))
        let visible = items.filter { $0.shot.bounds.intersects(area) }
        guard !visible.isEmpty else { return nil }
        #if PUBLIC_VIEW
        // SwiftUI resets the drawing origin of an offset Canvas. Place
        // the document in an SVG viewport instead, so that the sheet's
        // coordinates participate in gradient and edge rasterization.
        let side = CGFloat(Self.side) / scale
        let view = ZStack(alignment: .topLeading) {
            ForEach(visible, id: \.shot.name) { item in
                let frame = item.shot.bounds
                let offset = CGPoint(x: frame.minX - origin.x / scale, y: frame.minY - origin.y / scale)
                SVG(item.placed(at: offset, in: side), options: .init(animationTime: item.shot.t))
                    .preservingOriginalColors().frame(width: side, height: side)
            }
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .clipped()
        #else
        let view = Canvas { context, _ in
            for item in visible {
                let frame = item.shot.bounds
                var drawing = context
                drawing.translateBy(x: -origin.x / scale, y: -origin.y / scale)
                drawing.clip(to: SwiftUI.Path(frame))
                drawing.translateBy(x: frame.minX, y: frame.minY)
                let time = item.shot.t
                let renderer = SVGCanvasRenderer(document: item.document, size: frame.size,
                    options: .init(animationTime: time, renderingMode: .original), animationTime: time)
                renderer.render(in: &drawing)
            }
        }
        .frame(width: CGFloat(Self.side) / scale, height: CGFloat(Self.side) / scale)
        #endif
        let contentView = view.environment(\.colorScheme, .light)
        .environment(\.locale, Locale(identifier: "en_US"))
        .environment(\.displayScale, scale)
        let renderer = ImageRenderer(content: contentView)
        renderer.scale = scale
        let image = try bitmap(width: Self.side, height: Self.side)
        image.scaleBy(x: scale, y: scale)
        var drew = false
        renderer.render(rasterizationScale: scale) { size, draw in
            guard size.width * scale == CGFloat(Self.side), size.height * scale == CGFloat(Self.side) else { return }
            draw(image)
            drew = true
        }
        guard drew, let result = image.makeImage()?.cropping(to: content) else { throw Failure.raster }
        return result
    }
}

private func bitmap(width: Int, height: Int) throws -> CGContext {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
             bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw Failure.raster }
    return ctx
}

#if os(macOS)
@main
#endif
enum TiledSnapshot {
    #if os(macOS)
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let input = URL(fileURLWithPath: CommandLine.arguments[1])
        let out = URL(fileURLWithPath: CommandLine.arguments[2])
        try capture(JSONDecoder().decode([[Shot]].self, from: Data(contentsOf: input)), into: out)
    }
    #else
    @MainActor static func capture(plan: Data, into out: URL) throws {
        struct Plan: Decodable { let batches: [[Shot]] }
        let sheets = try JSONDecoder().decode(Plan.self, from: plan).batches
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try capture(sheets, into: out)
    }
    #endif

    private static func png(_ frame: CGImage) -> Data? {
        #if os(macOS)
        NSBitmapImageRep(cgImage: frame).representation(using: .png, properties: [:])
        #else
        UIImage(cgImage: frame).pngData()
        #endif
    }

    @MainActor private static func capture(_ sheets: [[Shot]], into out: URL) throws {
        for batch in sheets {
            try autoreleasepool {
                let items = try batch.map(Item.init)
                for scale in [1, 2] {
                    let width = 960 * scale, height = 600 * scale
                    let page = try bitmap(width: width, height: height)
                    page.interpolationQuality = .none
                    page.setBlendMode(.copy)
                    for y in stride(from: 0, to: height - 1, by: Tile.step) {
                        for x in stride(from: 0, to: width - 1, by: Tile.step) {
                            let tile = Tile(x: x, y: y, width: width, height: height)
                            if let image = try tile.render(items, scale: CGFloat(scale)) {
                                var box = tile.deviceBounds
                                box.origin.y = CGFloat(height) - box.maxY
                                page.draw(image, in: box)
                            }
                        }
                    }
                    guard let image = page.makeImage() else { throw Failure.raster }
                    for shot in batch {
                        let box = shot.bounds.applying(.init(scaleX: CGFloat(scale), y: CGFloat(scale)))
                        guard let frame = image.cropping(to: box),
                              let png = png(frame)
                        else { throw Failure.crop(shot.name) }
                        try png.write(to: out.appendingPathComponent("\(shot.name)@\(scale)x.png"))
                    }
                }
            }
        }
    }
}
