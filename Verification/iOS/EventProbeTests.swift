import XCTest
import UIKit

@MainActor
final class EventProbeTests: XCTestCase {
	private let app = XCUIApplication()

	private func launch() {
		continueAfterFailure = false
		app.launch()
		XCTAssertTrue(app.staticTexts["press"].waitForExistence(timeout: 12))
		XCTAssertEqual(app.staticTexts["events"].label, "Idle")
	}

	private func launchLinks(showReleases: Bool = false) {
		continueAfterFailure = false
		app.launchArguments = ["--mobile-links"] + (showReleases ? ["--show-releases"] : [])
		app.launch()
		XCTAssertTrue(app.staticTexts["page"].waitForExistence(timeout: 12))
		expectTrace("Idle")
		XCTAssertEqual(app.staticTexts["page"].label, "Page 1 of 1 · Home")
		XCTAssertEqual(app.staticTexts["export"].label, "No export")
	}

	private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
		app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
			.withOffset(.init(dx: x - 150, dy: y - 90))
	}

	private func expectTrace(_ text: String) {
		let trace = app.staticTexts["events"]
		XCTAssertTrue(trace.wait(for: \.label, toEqual: text, timeout: 5), "Received \(trace.label)")
	}

	/// Check the composited app surface, including the SVG Canvas. Points
	/// are far from edges so color interpolation cannot mask an error.
	private func expectColor(_ rgb: [UInt8], at x: CGFloat, _ y: CGFloat, name: String) throws {
		let shot = app.screenshot()
		let attachment = XCTAttachment(screenshot: shot)
		attachment.name = name
		attachment.lifetime = .keepAlways
		add(attachment)
		let image = try XCTUnwrap(shot.image.cgImage)
		let scale = CGFloat(image.width) / app.frame.width
		let rect = CGRect(x: CGFloat(image.width) / 2 + (x - 150) * scale,
						  y: CGFloat(image.height) / 2 + (y - 90) * scale, width: 1, height: 1)
		let pixel = try XCTUnwrap(image.cropping(to: rect))
		let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
		let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
			bytesPerRow: 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
		context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
		let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
		let actual = [bytes[0], bytes[1], bytes[2]]
		for (a, b) in zip(actual, rgb) {
			XCTAssertLessThanOrEqual(abs(Int(a) - Int(b)), 2, "\(name) \(actual)")
		}
	}

	func testTapsRouteToTheCurrentPageThenAnIndependentPage() throws {
		launchLinks()
		point(42, 35).tap()
		expectTrace("local en")
		XCTAssertEqual(app.staticTexts["page"].label, "Page 1 of 1 · current")
		point(150, 35).tap()
		expectTrace("local en · other fr")
		XCTAssertEqual(app.staticTexts["page"].label, "Page 2 of 2 · second")
		XCTAssertEqual(app.staticTexts["counts"].label, "Touches here new • URL opens 0")
		try expectColor([7, 95, 82], at: 20, 20, name: "link-context")
		app.buttons["tab0"].tap()
		XCTAssertEqual(app.staticTexts["page"].label, "Page 1 of 2 · current")
		app.buttons["tab1"].tap()
		XCTAssertEqual(app.staticTexts["page"].label, "Page 2 of 2 · second")
		XCTAssertEqual(app.staticTexts["export"].label, "No export")
	}

	func testHardwareKeyboardRequiresFocus() throws {
		continueAfterFailure = false
		app.launchArguments = ["--keys"]
		app.launch()
		let button = app.buttons["key-control"]
		let target = app.buttons["key"]
		XCTAssertTrue(button.waitForExistence(timeout: 12))
		XCTAssertTrue(target.waitForExistence(timeout: 12))
		button.tap()
		XCTAssertEqual(button.value as? String, "Focused")
		app.typeKey("a", modifierFlags: [])
		XCTAssertEqual(button.value as? String, "Up")
		// In the iPad simulator, .return may send no UIPress.
		// Calibrate a line feed against the hardware code in UIKit.
		app.typeKey("\n", modifierFlags: [])
		XCTAssertEqual(button.value as? String, "Return up")
		expectTrace("Idle")
		target.tap()
		expectTrace("focus click")
		try expectColor([0, 0, 255], at: 80, 90, name: "key-before")
		app.typeKey("a", modifierFlags: [])
		expectTrace("focus click down up")
		try expectColor([0, 255, 0], at: 80, 90, name: "key-down")
		try expectColor([0, 255, 0], at: 220, 90, name: "key-up")
		app.typeKey("\n", modifierFlags: [])
		let trace = "focus click down up other-down click other-up"
		expectTrace(trace)
		button.tap()
		expectTrace(trace + " blur")
		app.typeKey("a", modifierFlags: [])
		XCTAssertEqual(button.value as? String, "Up")
		expectTrace(trace + " blur")
		// The paint lives on an unindexed child of a focusable group.
		let parent = app.staticTexts["parent-events"]
		XCTAssertEqual(parent.label, "Idle")
		point(220, 90).tap()
		XCTAssertEqual(parent.label, "focus")
		app.typeKey("a", modifierFlags: [])
		XCTAssertEqual(parent.label, "focus keyDown keyUp")
		try expectColor([0, 0, 255], at: 220, 90, name: "key-parent")
		expectTrace(trace + " blur")
		app.buttons["toggle"].tap()
		XCTAssertFalse(target.isEnabled)
		point(80, 90).tap()
		app.typeKey("a", modifierFlags: [])
		expectTrace(trace + " blur")
		XCTAssertEqual(parent.label, "focus keyDown keyUp")
	}

	func testPointerHoverWheelAndClick() throws {
		continueAfterFailure = false
		app.launchArguments = ["--pointer"]
		app.launch()
		let button = app.buttons["mouse"]
		let target = app.buttons["target"]
		let phases = app.staticTexts["phases"]
		XCTAssertTrue(button.waitForExistence(timeout: 12))
		XCTAssertTrue(target.waitForExistence(timeout: 12))
		XCTAssertEqual(phases.label, "false false false false")
		expectTrace("Idle")
		try expectColor([0, 0, 255], at: 150, 90, name: "pointer-before")
		let control = button.coordinate(withNormalizedOffset: .init(dx: 0.4, dy: 0.5))
		// A small wheel impulse may end before UIKit's pan recognizer
		// produces a translation. Use a full scroll on both controls.
		// The simulator can deliver pending hover input with that scroll.
		let distance: CGFloat = 120
		control.hover()
		control.scroll(byDeltaX: 0, deltaY: distance)
		let calibrated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "true true"),
			object: button)
		let calibration = XCTWaiter.wait(for: [calibrated], timeout: 5)
		print("UIKit pointer \(button.label), received \(String(describing: button.value))")
		XCTAssertEqual(calibration, .completed)
		XCTAssertEqual(phases.label, "false false false false")
		let inside = target.coordinate(withNormalizedOffset: .init(dx: 0.45, dy: 0.5))
		inside.hover()
		inside.scroll(byDeltaX: 0, deltaY: distance)
		let wheelPoint = app.staticTexts["wheelpoint"]
		XCTAssertTrue(wheelPoint.wait(for: \.label, toEqual: "141,90", timeout: 5), "Received \(wheelPoint.label)")
		expectTrace("Idle")
		try expectColor([0, 255, 0], at: 150, 90, name: "pointer-enter")
		try expectColor([0, 255, 0], at: 270, 90, name: "pointer-wheel")
		inside.click()
		expectTrace("target")
		control.hover()
		control.scroll(byDeltaX: 0, deltaY: -distance)
		XCTAssertTrue(phases.wait(for: \.label, toEqual: "true true true true", timeout: 5), "Received \(phases.label)")
		expectTrace("target")
	}

	func testFingerMustLiftInsideTheOriginalLink() throws {
		launchLinks(showReleases: true)
		// Just beyond the rounded rectangle, then across another
		// anchor. Neither release should trigger even a host callback.
		point(42, 35).press(forDuration: 0.18, thenDragTo: point(89, 35))
		point(42, 35).press(forDuration: 0.18, thenDragTo: point(150, 35))
		point(258, 35).press(forDuration: 0.18, thenDragTo: point(212, 35))
		XCTAssertEqual(app.staticTexts["lifts"].label, "here 89,35 · here 150,35 · save 212,35")
		XCTAssertEqual(app.staticTexts["events"].label, "Idle")
		XCTAssertEqual(app.staticTexts["page"].label, "Page 1 of 1 · Home")
		XCTAssertEqual(app.staticTexts["export"].label, "No export")
		point(258, 35).tap()
		expectTrace("file")
		XCTAssertEqual(app.staticTexts["counts"].label, "Touches save • URL opens 0")
	}

	func testSaveAndDisabledLinkRespectHostAndAccessibility() throws {
		launchLinks()
		let field = app.descendants(matching: .any)["city"]
		XCTAssertEqual(field.label, "City")
		let inactive = app.descendants(matching: .any)["disabled"]
		XCTAssertEqual(inactive.label, "Disabled")
		XCTAssertFalse(inactive.isEnabled)
		point(258, 135).tap()
		point(99, 35).tap()
		point(258, 35).tap()
		expectTrace("file")
		XCTAssertEqual(app.staticTexts["export"].label, "map.pdf")
		XCTAssertEqual(app.staticTexts["counts"].label, "Touches save • URL opens 0")
		XCTAssertEqual(app.staticTexts["page"].label, "Page 1 of 1 · Home")
		try expectColor([201, 218, 245], at: 30, 129, name: "missing-local-image")
		try expectColor([101, 71, 190], at: 230, 15, name: "link-offer")
	}

	func testTapStartsLiveRepeatThenMovesTheInteractiveTarget() throws {
		launch()
		try expectColor([0, 0, 255], at: 107, 40, name: "before")
		point(30, 40).tap()
		let expected = "tap:start animationBegin:slide animationRepeat:slide animationEnd:slide animationBegin:paint"
		expectTrace(expected)
		XCTAssertEqual(app.staticTexts["press"].label, "30,40")
		try expectColor([0, 255, 0], at: 258, 40, name: "after")
		point(107, 40).tap()
		point(258, 40).tap()
		expectTrace(expected + " tap:box")
		try expectColor([0, 0, 0], at: 30, 40, name: "scripts-off")
	}

	func testDraggingAwayChangesTheDrawingWithoutClicking() throws {
		launch()
		point(30, 140).press(forDuration: 0.2, thenDragTo: point(253, 140))
		expectTrace("drag:handle animationBegin:drop")
		try expectColor([255, 0, 0], at: 250, 140, name: "drag-end")
	}

	func testDoubleTapStartsOnlyOneDoubleClickAnimation() throws {
		launch()
		point(130, 140).doubleTap()
		expectTrace("tap:twice tap:twice twice:twice animationBegin:double")
		try expectColor([0, 255, 0], at: 130, 140, name: "double-tap")
	}

	func testSwiftUIDisabledStateBlocksActivationAndReEnablesInput() throws {
		launch()
		let toggle = app.buttons["toggle"]
		toggle.tap()
		XCTAssertEqual(toggle.label, "Enable")
		point(30, 40).tap()
		XCTAssertEqual(app.staticTexts["events"].label, "Idle")
		XCTAssertEqual(app.staticTexts["press"].label, "Ready")
		toggle.tap()
		point(107, 40).tap()
		expectTrace("tap:box")
	}
}
