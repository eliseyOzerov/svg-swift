import XCTest
import UIKit

@MainActor
final class CasaSolSVGUITests: XCTestCase {
    // All coordinates refer to the viewBox, including the floor samples.
    // Probe open floor away from the furniture, even when tapping the furniture.
    private let rooms: [(name: String, tap: CGPoint, floor: CGPoint)] = [
        ("living", .init(x: 131, y: 516), .init(x: 200, y: 585)),
        ("bedroom", .init(x: 127, y: 322), .init(x: 165, y: 370)),
        ("kitchen", .init(x: 294, y: 476), .init(x: 280, y: 575)),
        ("bath", .init(x: 300, y: 291), .init(x: 300, y: 310)),
        ("hall", .init(x: 280, y: 384), .init(x: 240, y: 390)),
    ]

    private func offset(_ p: CGPoint, in size: CGSize) -> CGVector {
        let scale = min(size.width / 402, size.height / 874)
        return CGVector(dx: (p.x - 201) * scale, dy: (p.y - 437) * scale)
    }

    private func sample(_ image: CGImage, at p: CGPoint) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        let size = CGSize(width: image.width, height: image.height)
        let d = offset(p, in: size)
        let patch = try XCTUnwrap(image.cropping(to: CGRect(
            x: size.width / 2 + d.dx - 2, y: size.height / 2 + d.dy - 2, width: 5, height: 5
        )))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ))
        context.interpolationQuality = .high
        context.draw(patch, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return (bytes[0], bytes[1], bytes[2])
    }

    func testTour() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let frame = app.frame
        let center = app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
        func tap(_ point: CGPoint) {
            center.withOffset(offset(point, in: frame.size)).tap()
        }
        func shot() throws -> CGImage {
            try XCTUnwrap(app.screenshot().image.cgImage)
        }
        func selectedRooms() throws -> [String] {
            let frame = try shot()
            return try rooms.compactMap { room in
                let color = try sample(frame, at: room.floor)
                return color.r < 110 && color.g > 180 && color.b > 155 ? room.name : nil
            }
        }
        let recording = ProcessInfo.processInfo.environment["CASA_SOL_RECORD"] == "1"
        func pause(_ normal: Double, _ tour: Double) {
            Thread.sleep(forTimeInterval: recording ? tour : normal)
        }

        pause(0.7, 3.0)
        let pin = CGPoint(x: 156, y: 361)
        XCTAssertGreaterThan(try sample(shot(), at: pin).g, 180)
        tap(.init(x: 201, y: 791))
        pause(3.0, 4.5)
        XCTAssertGreaterThan(try sample(shot(), at: CGPoint(x: 201, y: 268)).g, 155)
        tap(.init(x: 222, y: 463))
        pause(2.9, 3.9)
        XCTAssertTrue(try selectedRooms().isEmpty)
        for room in rooms {
            tap(room.tap)
            pause(0.3, 1.1)
            XCTAssertEqual(try selectedRooms(), [room.name])
        }
        tap(.init(x: 53, y: 99))
        pause(0.5, 2.5)
        XCTAssertGreaterThan(try sample(shot(), at: pin).g, 180)
        tap(.init(x: 201, y: 791))
        pause(3.0, 3.0)
        XCTAssertGreaterThan(try sample(shot(), at: CGPoint(x: 201, y: 268)).g, 155)
    }
}
