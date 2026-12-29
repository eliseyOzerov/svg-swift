import XCTest

@MainActor
final class CasaSolUITests: XCTestCase {
    func testTour() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        // Coordinates in the artwork's viewport, including the native tab bar.
        // Exercise the real painted layers, including taps on top of furniture.
        func tap(_ x: CGFloat, _ y: CGFloat) {
            let frame = app.frame
            let scale = min(frame.width / 402, frame.height / 874)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .withOffset(CGVector(dx: (x - 201) * scale, dy: (y - 437) * scale)).tap()
        }

        func expect(_ label: String) {
            XCTAssertTrue(app.staticTexts[label].waitForExistence(timeout: 10), "Expected \(label)")
        }

        // The recorder can pause between real taps. The app always runs at
        // normal speed and the standard test run has no extra delays.
        func readFor(_ seconds: TimeInterval) {
            if ProcessInfo.processInfo.environment["CASA_SOL_RECORD"] == "1" {
                Thread.sleep(forTimeInterval: seconds)
            }
        }

        expect("Tap Home to open the tour")
        readFor(1)
        tap(201, 791)
        expect("Tap the house to explore")
        readFor(2)
        tap(222, 463)
        expect("Tap a room")
        readFor(1)
        tap(131, 516)
        expect("Living room")
        tap(127, 322)
        expect("Bedroom")
        tap(294, 476)
        expect("Kitchen")
        tap(300, 291)
        expect("Bathroom")
        tap(280, 384)
        expect("Hall")
        readFor(1)
        tap(53, 99)
        expect("Tap Home to open the tour")
    }
}
