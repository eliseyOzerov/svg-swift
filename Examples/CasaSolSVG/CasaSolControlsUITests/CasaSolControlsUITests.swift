import UIKit
import XCTest

@MainActor
final class CasaSolControlsUITests: XCTestCase {
    private let app = XCUIApplication()
    private var fullScreenFrame = CGRect.zero
    private var art: XCUIElement { app.descendants(matching: .any)["Tour"].firstMatch }
    private var slider: XCUIElement { app.sliders["Timeline"] }
    private var elapsed: XCUIElement { app.staticTexts["Elapsed"] }
    private var play: XCUIElement { app.buttons["Play"] }
    private var pause: XCUIElement { app.buttons["Pause"] }
    private var show: XCUIElement { app.buttons["Show controls"] }
    private var hide: XCUIElement { app.buttons["Hide controls"] }

    private func tap(_ x: CGFloat, _ y: CGFloat) {
        art.coordinate(withNormalizedOffset: .init(dx: x / 402, dy: y / 874)).tap()
    }

    private func frame() throws -> Frame { try Frame(art.screenshot().image) }

    private func hold() {
        if ProcessInfo.processInfo.environment["CASA_SOL_RECORD"] == "1" {
            Thread.sleep(forTimeInterval: 0.85)
        }
    }

    private func checkNoControls(reviewAvailable: Bool = false) {
        XCTAssertEqual(show.exists, reviewAvailable)
        XCTAssertFalse(hide.exists)
        XCTAssertFalse(slider.exists)
        XCTAssertFalse(play.exists)
        XCTAssertFalse(pause.exists)
        XCTAssertFalse(app.buttons["Outline 1"].exists)
        XCTAssertFalse(app.buttons["Gold"].exists)
    }

    private func launchMap() {
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(art.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(art.frame.height, app.frame.height * 0.9)
        fullScreenFrame = art.frame
        checkNoControls()
    }

    private func waitForReview() {
        XCTAssertTrue(show.waitForExistence(timeout: 8))
        checkNoControls(reviewAvailable: true)
        XCTAssertEqual(art.frame, fullScreenFrame)
        XCTAssertGreaterThanOrEqual(show.frame.width, 44)
        XCTAssertGreaterThanOrEqual(show.frame.height, 44)
        XCTAssertGreaterThan(show.frame.minX, app.frame.width * 0.7)
        XCTAssertLessThan(show.frame.maxY, app.frame.height * 0.2)
    }

    private func openPanel() {
        show.tap()
        // Avoid spending a full polling interval on an already visible button
        // while checking a five-second replay.
        XCTAssertTrue(hide.exists || hide.waitForExistence(timeout: 2))
        XCTAssertFalse(show.exists)
        // SwiftUI publishes accessibility elements before the movement finishes.
        var previous = art.frame
        var settled = false
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 0.1)
            let current = art.frame
            if current == previous && current.minY > 0 {
                settled = true
                break
            }
            previous = current
        }
        XCTAssertTrue(settled, "The artwork did not settle below the controls")
        XCTAssertTrue(slider.isEnabled)
        XCTAssertGreaterThan(slider.frame.minY, app.frame.minY)
        XCTAssertGreaterThan(app.buttons["Gold"].frame.midY, slider.frame.midY)
        XCTAssertLessThan(app.buttons["Gold"].frame.maxY, art.frame.minY)
    }

    private func waitForPanel() {
        XCTAssertTrue(play.waitForExistence(timeout: 8))
        XCTAssertTrue(hide.exists)
        XCTAssertTrue(slider.isEnabled)
    }

    func testScrubbingWhilePlayingResumes() throws {
        launchMap()
        tap(201, 791)
        waitForReview()
        openPanel()
        waitForPanel()
        let plan = try frame()
        play.tap() // At the end, Play runs the whole animation again.
        Thread.sleep(forTimeInterval: 1.4)
        XCTAssertTrue(pause.exists)
        slider.adjust(toNormalizedSliderPosition: 0.06)
        XCTAssertTrue(pause.waitForExistence(timeout: 2))
        let moving = elapsed.label
        XCTAssertGreaterThan(try frame().differentPixels(from: plan), 5_000)
        Thread.sleep(forTimeInterval: 0.45)
        XCTAssertNotEqual(elapsed.label, moving)
        waitForPanel()
        XCTAssertLessThan(try frame().differentPixels(from: plan), 100)
    }

    func testTourControls() throws {
        launchMap()
        hold()
        tap(201, 791)
        Thread.sleep(forTimeInterval: 2.2)
        XCTAssertGreaterThan(try frame().green(201, 268), 155)
        checkNoControls()
        waitForReview() // No second tap on the villa.
        let fullPlan = try frame()
        hold()
        openPanel()
        hold()
        hide.tap()
        waitForReview()
        XCTAssertLessThan(try frame().differentPixels(from: fullPlan), 100)
        hold()

        tap(294, 476)
        XCTAssertTrue(try frame().selected(280, 575))
        openPanel()
        waitForPanel()
        XCTAssertTrue(try frame().selected(280, 575))
        let plan = try frame()
        let end = elapsed.label
        hold()

        slider.adjust(toNormalizedSliderPosition: 0.18)
        let frozen = elapsed.label
        XCTAssertNotEqual(frozen, end)
        XCTAssertTrue(play.exists)
        let automatic = try frame()
        app.buttons["Outline 1"].tap()
        let thin = try frame()
        hold()
        app.buttons["Outline 4"].tap()
        let thick = try frame()
        XCTAssertGreaterThan(thick.mintCount, thin.mintCount + 100)
        hold()
        app.buttons["Coral"].tap()
        XCTAssertGreaterThan(try frame().coralCount, thick.coralCount)
        XCTAssertEqual(elapsed.label, frozen)
        hide.tap()
        waitForReview()
        openPanel()
        XCTAssertEqual(elapsed.label, frozen)
        XCTAssertTrue(app.buttons["Coral"].isSelected)
        XCTAssertTrue(app.buttons["Outline 4"].isSelected)
        hold()
        app.buttons["Auto fill"].tap()
        XCTAssertEqual(try frame().differentPixels(from: thick), 0)
        app.buttons["Auto outline"].tap()
        XCTAssertEqual(try frame().differentPixels(from: automatic), 0)
        XCTAssertEqual(elapsed.label, frozen)

        slider.adjust(toNormalizedSliderPosition: 0.74)
        XCTAssertGreaterThan(try frame().differentPixels(from: plan), 5_000)
        let scrubbed = elapsed.label
        hold()
        XCTAssertTrue(play.exists)
        XCTAssertEqual(elapsed.label, scrubbed)
        slider.adjust(toNormalizedSliderPosition: 1)
        XCTAssertLessThan(try frame().differentPixels(from: plan), 100)
        XCTAssertTrue(play.exists)

        tap(294, 476)
        XCTAssertTrue(try frame().selected(280, 575))
        app.buttons["Outline 4"].tap()
        let edited = try frame()
        XCTAssertTrue(edited.selected(280, 575))
        XCTAssertFalse(edited.selected(200, 585))
        hold()
        tap(131, 516)
        let living = try frame()
        XCTAssertTrue(living.selected(200, 585))
        XCTAssertFalse(living.selected(280, 575))
        hide.tap()
        waitForReview()
        XCTAssertTrue(try frame().selected(200, 585))
        openPanel()
        XCTAssertTrue(try frame().selected(200, 585))
        hold()

        play.tap()
        Thread.sleep(forTimeInterval: 0.25)
        app.buttons["Gold"].tap()
        let duringEdit = elapsed.label
        XCTAssertTrue(pause.exists)
        hide.tap()
        waitForReview()
        openPanel()
        XCTAssertNotEqual(elapsed.label, duringEdit)
        XCTAssertTrue(pause.exists)
        pause.tap()
        XCTAssertTrue(play.exists)
        let paused = elapsed.label
        Thread.sleep(forTimeInterval: 0.15)
        XCTAssertEqual(elapsed.label, paused)
        play.tap()
        waitForPanel()
        XCTAssertTrue(try frame().selected(200, 585))
        tap(53, 99) // SVG Restart returns to the full map.
        checkNoControls()
        XCTAssertGreaterThan(try frame().green(156, 361), 180)
        hold()
        tap(251, 791) // Inside Home's slot, beyond the circular icon.
        waitForReview()
        openPanel()
        waitForPanel()
        XCTAssertTrue(app.buttons["Outline 4"].isSelected)
        XCTAssertTrue(app.buttons["Gold"].isSelected)
        XCTAssertFalse(try frame().selected(200, 585))
    }

    func testDirectRoomsAndRestart() throws {
        launchMap()
        tap(313, 791)
        for (x, y, fx, fy) in [(131, 516, 200, 585), (127, 322, 165, 370),
                               (294, 476, 280, 575), (300, 291, 300, 310), (280, 384, 240, 390)] {
            tap(CGFloat(x), CGFloat(y))
            XCTAssertTrue(try frame().selected(fx, fy))
        }
        tap(53, 99)
        XCTAssertGreaterThan(try frame().green(156, 361), 180)
        checkNoControls()
        tap(263, 791) // Across the slot boundary, left of the Rooms icon.
        tap(294, 476)
        XCTAssertTrue(try frame().selected(280, 575))
        checkNoControls()
    }
}
// Compare rendered artwork in viewBox coordinates, excluding the native UI.
private struct Frame {
    private let pixels: [UInt8]

    init(_ image: UIImage) throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 402, height: 874, bitsPerComponent: 8, bytesPerRow: 402 * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ))
        context.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: 402, height: 874))
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        pixels = Array(UnsafeBufferPointer(start: data, count: 402 * 874 * 4))
    }

    private var offsets: StrideTo<Int> { stride(from: 0, to: pixels.count, by: 4) }

    var mintCount: Int {
        offsets.count { pixels[$0] < 120 && pixels[$0 + 1] > 190 && pixels[$0 + 2] > 170 }
    }

    var coralCount: Int {
        offsets.count { pixels[$0] > 235 && (90...120).contains(pixels[$0 + 1]) && pixels[$0 + 2] < 120 }
    }

    func differentPixels(from frame: Frame) -> Int {
        offsets.count { offset in
            (offset...offset + 2).contains { abs(Int(pixels[$0]) - Int(frame.pixels[$0])) > 20 }
        }
    }

    func green(_ x: Int, _ y: Int) -> UInt8 { pixels[(402 * y + x) * 4 + 1] }

    func selected(_ x: Int, _ y: Int) -> Bool {
        let i = (402 * y + x) * 4
        return pixels[i] < 110 && pixels[i + 1] > 180 && pixels[i + 2] > 155
    }
}
