#if os(macOS) || (canImport(UIKit) && !os(watchOS))
import SwiftUI
import Testing
@testable import SwiftSVG
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Drive the public SVG view with native actions. Never present a
/// window, post global events, follow a URL or run SVG handler code.
@MainActor @Suite(.serialized)
struct SVGNativeEventTests {
	@MainActor final class Host {
		let box = CGRect(x: 0, y: 0, width: 100, height: 100)
		#if os(macOS)
		let window: NSWindow
		let view = NSHostingView(rootView: AnyView(EmptyView()))
		#else
		let owner: UIWindow
		let controller = UIHostingController(rootView: AnyView(EmptyView()))
		var view: UIView { controller.view }
		#endif
		var document: SVGDocument
		var events = [SVGEvent]()
		var links = [URL]()
		var requests = [SVGLinkRequest]()
		var interceptLinks = false
		var options = SVGRenderOptions(animationTime: 0, renderingMode: .original)
		var disabled = false
		var observe = true
		var scope: String?
		var endScope: String?
		var clicks: [SVGEvent] { events.filter { $0.kind == .click } }
		var lifecycle: [SVGEvent] { events.filter { $0.animationID != nil } }

		static func parse(_ body: String) throws -> SVGDocument {
			try #require(SVGParser().parse("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 100 100\">\(body)</svg>"))
		}

		init(_ body: String) throws {
			document = try Self.parse(body)
			#if os(macOS)
			NSApplication.shared.setActivationPolicy(.prohibited)
			window = NSWindow(contentRect: CGRect(x: -30000, y: -30000, width: 100, height: 100),
				styleMask: .borderless, backing: .buffered, defer: false)
			window.isReleasedWhenClosed = false
			window.contentView = view
			#else
			owner = UIWindow(frame: box)
			controller.safeAreaRegions = []
			owner.rootViewController = controller
			owner.addSubview(controller.view)
			controller.view.frame = box
			controller.beginAppearanceTransition(true, animated: false)
			controller.endAppearanceTransition()
			#endif
		}

		func close() {
			#if os(macOS)
			#expect(!window.isVisible && !window.isKeyWindow)
			window.close()
			#else
			#expect(owner.isHidden && !owner.isKeyWindow)
			owner.rootViewController = nil
			#endif
		}

		func show(_ time: Double? = 0) {
			options.animationTime = time
			var svg = SVG(document, options: options)
			if interceptLinks {
				svg = svg.onSVGLink { [weak self] in self?.requests.append($0) }
			}
			if let scope {
				svg = svg.onSVGEvent(.click, for: scope) { [weak self] in self?.events.append($0) }
			} else if observe {
				svg = svg.onSVGEvent { [weak self] in self?.events.append($0) }
			}
			if let endScope {
				svg = svg.onSVGEvent(.animationEnd, for: endScope) { [weak self] in self?.events.append($0) }
			}
			let root = AnyView(svg.frame(width: 100, height: 100)
				.disabled(disabled)
				.environment(\.accessibilityEnabled, true)
				.environment(\.openURL, OpenURLAction { [weak self] url in
					self?.links.append(url)
					return .handled
				}))
			display(root)
		}

		func display(_ root: AnyView) {
			#if os(macOS)
			view.rootView = root
			#else
			controller.rootView = root
			#endif
			layout()
		}

		func layout() {
			#if os(macOS)
			view.layoutSubtreeIfNeeded()
			window.displayIfNeeded()
			#else
			_ = controller.sizeThatFits(in: box.size)
			owner.layoutIfNeeded()
			view.setNeedsLayout()
			view.layoutIfNeeded()
			#endif
		}

		func hit(_ x: Double, _ y: Double = 50) -> SVGInteractionBridge.Action? {
			#if os(macOS)
			view.hitTest(.init(x: x, y: y)) as? SVGInteractionBridge.Action
			#else
			view.hitTest(.init(x: x, y: y), with: nil) as? SVGInteractionBridge.Action
			#endif
		}

		#if os(macOS)
		func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double = 50, count: Int = 1) throws -> NSEvent {
			try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 100 - y), modifierFlags: [],
				timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: count, pressure: 1))
		}
		#endif

		func tap(_ x: Double, _ y: Double = 50) throws {
			let target = try #require(hit(x, y))
			#if os(macOS)
			target.mouseDown(with: try mouse(.leftMouseDown, x, y))
			target.mouseUp(with: try mouse(.leftMouseUp, x, y))
			#elseif os(tvOS)
			target.sendActions(for: .primaryActionTriggered)
			#else
			target.sendActions(for: .touchDown)
			target.sendActions(for: .touchUpInside)
			#endif
			layout()
		}
	}

	@Test func nativeTapRoutesToOneClippedRegionAndRespectsPaintOrder() throws {
		let host = try Host("""
			<defs><clipPath id="window"><rect width="30" height="100"/></clipPath></defs>
			<rect id="base" width="100" height="100"/>
			<g id="region" transform="translate(20 0)" clip-path="url(#window)">
				<rect id="district" width="50" height="100"/>
			</g>
			<rect id="cover" width="100" height="100" pointer-events="none"/>
			""")
		defer { host.close() }
		host.show()
		try host.tap(10)
		try host.tap(35)
		try host.tap(55)
		try #require(host.clicks.map(\.targetID) == ["base", "district", "base"])
		#expect(host.clicks[1].ancestorIDs.contains("region"))
		host.scope = "region"
		host.show()
		#expect(host.hit(10) == nil)
		try host.tap(35)
		#expect(host.clicks.count == 4)
		#expect(host.clicks.last?.targetID == "district")
	}

	@Test func clickStartsTheDrawingAndMovesItsHitAreaWithoutASubscriber() throws {
		let host = try Host("""
			<rect id="box" y="30" width="20" height="40">
				<set attributeName="x" to="70" begin="click" dur="1s"/>
			</rect>
			""")
		defer { host.close() }
		host.observe = false
		host.show(2)
		#expect(host.hit(80) == nil)
		try host.tap(10)
		host.show(2.5)
		#expect(host.hit(10) == nil)
		#expect(host.hit(80) != nil)
		host.show(3)
		#expect(host.hit(10) != nil)
		#expect(host.hit(80) == nil)
		#expect(host.events.isEmpty)
	}

	@Test func tapStartsDelayedRepeatsAndAChainExactlyOnce() throws {
		let host = try Host("""
			<rect id="button" width="20" height="100"/>
			<rect id="box" x="30" width="10" height="100">
				<animate id="move" begin="button.click + 250ms" attributeName="x" from="30" to="70" dur="1s" repeatCount="2" fill="freeze"/>
				<set id="after" begin="move.end" attributeName="x" to="85" dur="1s"/>
			</rect>
			""")
		defer { host.close() }
		host.show(1)
		try host.tap(10)
		host.show(1.125)
		#expect(host.hit(35) != nil)
		host.show(1.75)
		#expect(host.hit(55) != nil)
		#expect(host.hit(35) == nil)
		host.show(3.25)
		host.show(3.25)
		#expect(host.hit(90) != nil)
		host.show(4.5)
		#expect(host.hit(75) != nil)
		#expect(host.lifecycle.map(\.kind) == [.animationBegin, .animationRepeat, .animationEnd, .animationBegin, .animationEnd])
		#expect(host.lifecycle.map(\.timestamp) == [1.25, 2.25, 3.25, 3.25, 4.25])
		#expect(host.lifecycle.compactMap(\.repeatIndex) == [1])
		#expect(host.lifecycle.compactMap(\.animationID) == ["move", "move", "move", "after", "after"])
		#expect(host.lifecycle.allSatisfy { $0.targetID == "box" })
	}

	@Test func linkAndAccessibleButtonShareNativeActivationWithoutExecutingHandlers() throws {
		let host = try Host("""
			<script>document.getElementById('pin').remove()</script>
			<a href="https://example.invalid/map" id="link" onclick="window.open('bad')">
				<rect id="pin" width="30" height="100" onclick="this.remove()"/>
			</a>
			<rect id="button" x="35" width="25" height="100" role="button" aria-label="Move" onclick="this.remove()"/>
			<rect id="box" x="65" width="10" height="100"><set id="move" begin="button.click" attributeName="x" to="85"/></rect>
			""")
		defer { host.close() }
		host.show()
		try host.tap(15)
		#expect(host.links.map(\.absoluteString) == ["https://example.invalid/map"])
		#expect(host.clicks.map(\.targetID) == ["pin"])
		#expect(host.clicks.first?.ancestorIDs == ["link"])
		let button = try #require(host.hit(50))
		#if os(macOS)
		#expect(button.accessibilityPerformPress())
		#else
		#expect(button.accessibilityActivate())
		#endif
		host.show(0.5)
		#expect(host.clicks.map(\.targetID) == ["pin", "button"])
		#expect(host.lifecycle.map(\.kind) == [.animationBegin])
		#expect(host.hit(90) != nil)
		#expect(host.hit(15) != nil && host.hit(50) != nil)
		#expect(host.links.count == 1)
	}

	#if os(iOS)
	@Test func semanticPrimaryActionActivatesTheLinkAndItsAnimationOnce() throws {
		let host = try Host("""
			<a id="go" href="https://example.invalid/go" target="_blank">
				<rect id="target" width="25" height="100"/>
			</a>
			<rect id="dot" x="30" width="15" height="100">
				<set id="move" attributeName="x" to="70" begin="go.click"/>
			</rect>
			""")
		defer { host.close() }
		host.interceptLinks = true
		host.show(1)
		let target: UIControl = try #require(host.hit(12))
		target.performPrimaryAction()
		host.show(2)
		#expect(host.clicks.map(\.targetID) == ["target"])
		#expect(host.requests.map(\.action) == [.newContext])
		#expect(host.hit(75) != nil && host.hit(35) == nil)
		#expect(host.lifecycle.map(\.animationID) == ["move"])
		host.disabled = true
		host.show(3)
		target.performPrimaryAction()
		#expect(host.clicks.count == 1 && host.requests.count == 1)
		#expect(host.links.isEmpty)
	}

	@Test func accessibilityFocusStartsAndEndsTimingWithoutATap() throws {
		let host = try Host("""
			<rect id="key" role="button" aria-label="Show" width="25" height="100"/>
			<rect id="dot" x="30" width="15" height="100">
				<set id="focusMark" attributeName="x" to="70" begin="key.focus" end="key.blur"/>
			</rect>
			""")
		defer { host.close() }
		host.show(1)
		let button: UIControl = try #require(host.hit(12))
		try #require(button.isAccessibilityElement)
		button.accessibilityElementDidBecomeFocused()
		button.accessibilityElementDidBecomeFocused()
		host.show(2)
		#expect(host.hit(75) != nil && host.hit(35) == nil)
		button.accessibilityElementDidLoseFocus()
		button.accessibilityElementDidLoseFocus()
		host.show(3)
		#expect(host.hit(35) != nil && host.hit(75) == nil)
		#expect(host.events.filter { $0.animationID == nil }.map(\.kind) == [.focus, .blur])
		#expect(host.lifecycle.map(\.timestamp) == [1, 2])
		#expect(host.clicks.isEmpty && host.links.isEmpty)
	}
	#endif

	@Test func disabledAndCancelledPressesDoNotStartAnAnimation() throws {
		let host = try Host("""
			<rect id="fire" aria-label="Fire" width="30" height="100"/>
			<g aria-disabled="true"><rect id="disabled" x="35" width="25" height="100"/></g>
			<rect id="box" x="65" width="10" height="100">
				<set id="move" begin="fire.click;disabled.click" attributeName="x" to="85"/>
			</rect>
			""")
		defer { host.close() }
		host.show()
		let fire = try #require(host.hit(15))
		#if os(macOS)
		fire.mouseDown(with: try host.mouse(.leftMouseDown, 15))
		fire.mouseUp(with: try host.mouse(.leftMouseUp, 98))
		fire.mouseDown(with: try host.mouse(.leftMouseDown, 15))
		fire.cancelOperation(nil)
		fire.mouseUp(with: try host.mouse(.leftMouseUp, 15))
		if host.hit(50) != nil { try host.tap(50) }
		#elseif !os(tvOS)
		fire.sendActions(for: .touchDown)
		fire.sendActions(for: .touchUpOutside)
		fire.sendActions(for: .touchDown)
		fire.sendActions(for: .touchCancel)
		#expect(host.hit(50) == nil)
		#endif
		#if !os(tvOS)
		#expect(host.events.map(\.kind) == [.pointerDown, .pointerUp, .pointerDown, .pointerCancel])
		#endif
		host.disabled = true
		host.show(1)
		#if os(macOS)
		fire.mouseDown(with: try host.mouse(.leftMouseDown, 15))
		fire.mouseUp(with: try host.mouse(.leftMouseUp, 15))
		#expect(!fire.accessibilityPerformPress())
		#else
		#expect(!fire.accessibilityActivate())
		fire.sendActions(for: .primaryActionTriggered)
		#if !os(tvOS)
		fire.sendActions(for: .touchUpInside)
		#endif
		#endif
		host.disabled = false
		host.show(2)
		#expect(host.clicks.isEmpty && host.lifecycle.isEmpty)
		#expect(host.hit(70) != nil && host.hit(90) == nil)
	}

	@Test func clicksStillReachSwiftWithAnimationsDisabled() throws {
		let host = try Host("""
			<rect id="target" width="30" height="100" onclick="this.remove()">
				<set attributeName="x" to="70" begin="click"/>
			</rect>
			""")
		defer { host.close() }
		host.options.animationsEnabled = false
		host.show()
		try host.tap(15)
		host.show(2)
		#expect(host.clicks.map(\.targetID) == ["target"])
		#expect(host.lifecycle.isEmpty)
		#expect(host.hit(15) != nil && host.hit(85) == nil)
		host.options.animationsEnabled = true
		host.show(3)
		#expect(host.hit(15) != nil && host.hit(85) == nil)
	}

	@Test func instancesArePrivateToTheHostAndResetOnDocumentReplacement() throws {
		let svg = """
			<rect id="button" width="20" height="100"/>
			<rect id="box" x="30" width="15" height="100">
				<set id="move" attributeName="x" to="80" begin="button.click"/>
			</rect>
			"""
		let first = try Host(svg)
		defer { first.close() }
		let second = try Host(svg)
		defer { second.close() }
		first.show()
		second.show()
		try first.tap(10)
		first.show(1)
		second.show(1)
		#expect(first.hit(85) != nil && second.hit(85) == nil)
		#expect(first.lifecycle.count == 1 && second.lifecycle.isEmpty)
		first.document = try Host.parse(svg.replacingOccurrences(of: "box", with: "new"))
		first.show(1)
		#expect(first.hit(35) != nil && first.hit(85) == nil)
		try first.tap(10)
		first.show(2)
		#expect(first.lifecycle.map(\.targetID) == ["box", "new"])
	}

	@Test func namedGroupStartsAndAnotherButtonEndsTheAnimation() throws {
		let host = try Host("""
			<g id="play-button"><rect id="glyph" width="10" height="100"/></g>
			<rect id="stop" x="15" width="10" height="100"/>
			<rect id="dot" x="30" width="6" height="100">
				<animate id="slide" attributeName="x" from="30" to="90" dur="3s" fill="freeze"
					begin="play-button.click" end="stop.click + .5s"/>
			</rect>
			""")
		defer { host.close() }
		host.show(1)
		try host.tap(5)
		host.show(2)
		#expect(host.hit(53) != nil)
		try host.tap(20)
		host.show(4.5)
		#expect(host.hit(63) != nil && host.hit(93) == nil)
		#expect(host.lifecycle.map(\.timestamp) == [1, 2.5])
	}

	@Test func repeatAndSyncOffsetsFollowTheReferencedAnimationInReverseDocumentOrder() throws {
		let host = try Host("""
			<rect id="button" width="10" height="100"/>
			<rect id="dot" x="20" width="6" height="100">
				<set id="blink" attributeName="x" to="40" begin="run.repeat(1) + .25s" dur=".25s"/>
				<set id="anticipate" attributeName="x" to="60" begin="run.end - 250ms" dur=".25s"/>
				<set id="start" attributeName="x" to="80" begin="run.begin" dur=".25s"/>
			</rect>
			<rect id="clock" x="90" width="10" height="100">
				<animate id="run" attributeName="opacity" from="0" to="1" begin="button.click" dur="1s" repeatCount="2"/>
			</rect>
			""")
		defer { host.close() }
		host.show(3)
		try host.tap(5)
		for (t, x) in [(3.125, 83.0), (3.5, 23), (4.375, 43), (4.875, 63), (5, 23)] {
			host.show(t)
			#expect(host.hit(x) != nil)
		}
		#expect(host.lifecycle.filter { $0.kind == .animationBegin }.map(\.timestamp) == [3, 3, 4.25, 4.75])
	}

	@Test func repeatedTapsRespectTheThreeRestartPolicies() throws {
		for (policy, expected, begins) in [("always", 45.0, 3), ("whenNotActive", 65.0, 2), ("never", 65.0, 1)] {
			let host = try Host("""
				<rect id="button" width="10" height="100"/>
				<rect id="box" x="30" width="10" height="100">
					<animate id="run" attributeName="x" from="30" to="70" begin="button.click" dur="1s" restart="\(policy)"/>
				</rect>
				""")
			defer { host.close() }
			host.show(0)
			try host.tap(5)
			host.show(0.5)
			try host.tap(5)
			host.show(0.75)
			#expect(host.hit(expected) != nil, "Policy \(policy)")
			host.show(2)
			try host.tap(5)
			host.show(2.5)
			#expect(host.lifecycle.filter { $0.kind == .animationBegin }.count == begins, "Policy \(policy)")
			#expect(host.hit(policy == "never" ? 35 : 55) != nil)
		}
	}

	#if !os(tvOS)
	@Test func nativeDragReportsMotionAndStartsAnAnimationWhenReleasedOutside() throws {
		let host = try Host("""
			<rect id="handle" width="30" height="100"/>
			<rect id="dot" x="55" width="10" height="100">
				<set id="drop" attributeName="x" to="80" begin="handle.dragend"/>
			</rect>
			""")
		defer { host.close() }
		host.show(2)
		let handle = try #require(host.hit(15))
		#if os(macOS)
		handle.mouseDown(with: try host.mouse(.leftMouseDown, 15, 25))
		handle.mouseDragged(with: try host.mouse(.leftMouseDragged, 25, 30))
		handle.mouseDragged(with: try host.mouse(.leftMouseDragged, 40, 35))
		handle.mouseUp(with: try host.mouse(.leftMouseUp, 45, 40))
		#expect(host.events.first?.location == CGPoint(x: 15, y: 25))
		#expect(host.events.last?.location == CGPoint(x: 45, y: 40))
		#else
		handle.sendActions(for: .touchDown)
		handle.sendActions(for: .touchDragInside)
		handle.sendActions(for: .touchDragOutside)
		handle.sendActions(for: .touchUpOutside)
		#endif
		host.show(2.5)
		#expect(host.events.map(\.kind) == [.pointerDown, .pointerMove, .dragStart, .drag,
			.pointerMove, .drag, .pointerUp, .dragEnd, .animationBegin])
		#expect(host.hit(85) != nil)
		#expect(host.clicks.isEmpty)
	}

	@Test func doubleClickResolvesOnlyAfterTheSecondActivation() throws {
		let host = try Host("""
			<rect id="button" width="25" height="100"/>
			<rect id="box" x="35" width="15" height="100">
				<set id="jump" attributeName="x" to="70" begin="button.dblclick"/>
			</rect>
			""")
		defer { host.close() }
		host.show()
		try host.tap(15)
		host.show(0.1)
		#expect(host.hit(75) == nil)
		let button = try #require(host.hit(15))
		#if os(macOS)
		button.mouseDown(with: try host.mouse(.leftMouseDown, 15, count: 2))
		button.mouseUp(with: try host.mouse(.leftMouseUp, 15, count: 2))
		#else
		button.sendActions(for: .touchDown)
		button.sendActions(for: .touchDownRepeat)
		button.sendActions(for: .touchUpInside)
		#endif
		host.show(0.2)
		#expect(host.clicks.count == 2)
		#expect(host.events.filter { $0.kind == .doubleClick }.count == 1)
		#expect(host.hit(75) != nil)
		#expect(host.lifecycle.map(\.timestamp) == [0.1])
	}
	#endif

	#if os(macOS)
	@Test func returnAndFocusUseRealFirstResponderAndKeyboardEvents() throws {
		let host = try Host("""
			<rect id="choice" width="20" height="100" tabindex="0" role="button" aria-label="Select"/>
			<rect id="result" x="30" width="15" height="100">
				<set id="select" attributeName="x" to="65" begin="choice.click" end="choice.blur"/>
			</rect>
			""")
		defer { host.close() }
		host.show(1)
		let control = try #require(host.hit(10))
		try #require(host.window.makeFirstResponder(control))
		#expect(host.window.firstResponder === control)
		for type: NSEvent.EventType in [.keyDown, .keyUp] {
			let key = try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
				timestamp: 1, windowNumber: host.window.windowNumber, context: nil,
				characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
			if type == .keyDown { host.window.firstResponder?.keyDown(with: key) }
			else { host.window.firstResponder?.keyUp(with: key) }
		}
		host.show(2)
		#expect(host.hit(70) != nil)
		try #require(host.window.makeFirstResponder(nil))
		host.show(3)
		#expect(host.hit(35) != nil)
		#expect(host.events.filter { $0.animationID == nil }.map(\.kind) == [.focus, .keyDown, .click, .keyUp, .blur])
		#expect(host.events.compactMap(\.key) == ["\r", "\r"])
		#expect(host.lifecycle.map(\.timestamp) == [1, 2])
	}

	@Test func pointerCrossingsAndWheelPreserveTargetIdentity() throws {
		let host = try Host("""
			<rect id="a" width="25" height="100"/>
			<rect id="b" x="40" width="25" height="100"/>
			<rect id="dot" x="70" width="8" height="100">
				<set id="jump" attributeName="x" to="90" begin="a.mouseenter" end="a.mouseleave"/>
			</rect>
			""")
		defer { host.close() }
		host.show(1)
		let a = try #require(host.hit(10))
		let surface = try #require(a.superview as? SVGInteractionBridge.Surface)
		#expect(!surface.trackingAreas.isEmpty)
		surface.mouseMoved(with: try host.mouse(.mouseMoved, 10))
		host.show(1.5)
		#expect(host.hit(94) != nil)
		surface.mouseMoved(with: try host.mouse(.mouseMoved, 15))
		let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
			wheelCount: 1, wheel1: -20, wheel2: 0, wheel3: 0))
		a.scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
		surface.mouseMoved(with: try host.mouse(.mouseMoved, 50))
		surface.mouseMoved(with: try host.mouse(.mouseMoved, 35))
		host.show(2)
		#expect(host.hit(74) != nil)
		#expect(host.lifecycle.map(\.kind) == [.animationBegin, .animationEnd])
		#expect(host.events.filter { $0.kind == .pointerEnter }.map(\.targetID) == ["a", "b"])
		#expect(host.events.filter { $0.kind == .pointerLeave }.map(\.targetID) == ["a", "b"])
		#expect(host.events.filter { $0.kind == .pointerMove }.map(\.targetID) == ["a", "a", "b"])
		#expect(host.events.filter { $0.kind == .wheel }.first?.scrollDelta?.height != 0)
	}
	#endif

	@Test func scriptAndMalformedTimingNeverCreateActionTargets() throws {
		let host = try Host("""
			<script>document.getElementById('box').remove()</script>
			<rect id="box" width="100" height="100" onclick="this.remove()">
				<set id="bad" attributeName="x" to="65" begin="onclick;click();click + garbage;missing.click"/>
			</rect>
			""")
		defer { host.close() }
		host.observe = false
		host.show(0)
		#expect(host.hit(50) == nil)
		host.observe = true
		host.show(0)
		try host.tap(50)
		host.show(3)
		#expect(host.hit(25) != nil)
		#expect(host.lifecycle.isEmpty)
		#expect(host.links.isEmpty)
		#expect(host.clicks.map(\.targetID) == ["box"])
	}

	@Test func aBackEdgeCannotRecurseOrBlockAnIndependentClick() throws {
		let host = try Host("""
			<rect id="fire" width="15" height="100"/>
			<rect id="box" x="30" width="10" height="100">
				<set id="a" attributeName="x" to="50" begin="b.end;fire.click" dur="1s"/>
				<set id="b" attributeName="x" to="70" begin="a.end" dur="1s"/>
				<set id="c" attributeName="x" to="90" begin="c.begin"/>
			</rect>
			""")
		defer { host.close() }
		host.show(1)
		#expect(host.hit(35) != nil)
		try host.tap(10)
		host.show(1.25)
		#expect(host.hit(55) != nil)
		host.show(10)
		#expect(host.hit(35) != nil)
		#expect(host.lifecycle.count <= 4)
		#expect(!host.lifecycle.contains { $0.animationID == "c" })
	}

	@Test func sendingInputToAReplacedControlCannotActivateTheReplacement() throws {
		let host = try Host(#"<rect id="old" width="25" height="100"/>"#)
		defer { host.close() }
		host.show(0)
		let old = try #require(host.hit(10))
		#if os(macOS)
		old.mouseDown(with: try host.mouse(.leftMouseDown, 10))
		#elseif !os(tvOS)
		old.sendActions(for: .touchDown)
		#endif
		host.document = try Host.parse(#"<rect id="new" width="25" height="100"/>"#)
		host.show(1)
		#if os(macOS)
		old.mouseUp(with: try host.mouse(.leftMouseUp, 10))
		#elseif os(tvOS)
		old.sendActions(for: .primaryActionTriggered)
		#else
		old.sendActions(for: .touchUpInside)
		#endif
		#expect(host.clicks.isEmpty)
		try host.tap(10)
		#expect(host.clicks.map(\.targetID) == ["new"])
	}

	@Test func clickMovesTheRenderedTransformAndRemovesTheTargetOnTheNextClick() throws {
		let host = try Host("""
			<rect id="button" width="15" height="100"/>
			<rect id="target" x="30" width="10" height="100">
				<animateTransform id="move" attributeName="transform" type="translate"
					from="0 0" to="40 0" dur="1s" begin="button.click" fill="freeze"/>
				<discard begin="target.click"/>
			</rect>
			""")
		defer { host.close() }
		host.show(0)
		try host.tap(5)
		host.show(0.5)
		#expect(host.hit(55) != nil)
		host.show(1)
		try host.tap(75)
		host.show(1.25)
		#expect(host.hit(75) == nil)
		#expect(host.clicks.map(\.targetID) == ["button", "target"])
	}

	@Test func sameTimestampDeliversOnlyNewBoundariesWhenInputArrives() throws {
		let host = try Host("""
			<rect id="button" width="20" height="100"/>
			<rect id="target" x="30" width="15" height="100">
				<set id="initial" attributeName="x" to="50" begin="0s" dur="1s"/>
				<set id="triggered" attributeName="x" to="70" begin="button.click" dur="1s"/>
			</rect>
			""")
		defer { host.close() }
		host.show(0)
		#expect(host.hit(55) != nil)
		try host.tap(10)
		host.show(0)
		host.show(0)
		#expect(host.hit(75) != nil)
		#expect(host.lifecycle.compactMap(\.animationID) == ["initial", "triggered"])
		host.show(1)
		#expect(host.lifecycle.map(\.kind) == [.animationBegin, .animationBegin, .animationEnd, .animationEnd])
	}

	#if os(macOS)
	@Test func clickedPaintUsesTheSameColorGrammarAsTheSourceDocument() throws {
		for color in ["lime", "#00ff00ff", "rgb(0,255,0)", "hsl(120,100%,50%)"] {
			let host = try Host("""
				<rect id="box" width="100" height="100" fill="red" onclick="this.remove()">
					<set id="paint" attributeName="fill" to="\(color)" begin="click"/>
				</rect>
				<rect x="0" width="20" height="100" fill="#00ff00" pointer-events="none"/>
				""")
			defer { host.close() }
			func sample(_ fraction: CGFloat) throws -> NSColor {
				let image = try #require(host.view.bitmapImageRepForCachingDisplay(in: host.view.bounds))
				host.view.cacheDisplay(in: host.view.bounds, to: image)
				return try #require(image.colorAt(x: Int(CGFloat(image.pixelsWide) * fraction), y: image.pixelsHigh / 2)?.usingColorSpace(.sRGB))
			}
			host.show(0)
			let expected = try sample(0.1)
			let initial = try sample(0.5)
			try #require(initial != expected && initial.redComponent > initial.greenComponent)
			try #require(expected.greenComponent > expected.redComponent && expected.alphaComponent == 1)
			try host.tap(50)
			// Compare to the static swatch through the same display profile.
			#expect(try sample(0.5) == expected, "After click with \(color)")
			#expect(host.lifecycle.map(\.kind) == [.animationBegin])
		}
	}
	#endif

	@Test func nativeClickOnTheLiveClockUpdatesWithoutRebuildingTheHost() async throws {
		let host = try Host("""
			<rect id="button" width="15" height="100"/>
			<rect id="box" x="30" width="15" height="100">
				<set id="move" begin="button.click" attributeName="x" to="65"/>
			</rect>
			""")
		defer { host.close() }
		host.show(nil)
		#expect(host.hit(70) == nil)
		try host.tap(5)
		// Yield only to deliver the invalidated SwiftUI frame. No
		// assertion depends on how long an animation has been running.
		let deadline = ContinuousClock.now.advanced(by: .seconds(2))
		while host.hit(70) == nil && ContinuousClock.now < deadline {
			try await Task.sleep(for: .milliseconds(10))
			host.layout()
		}
		#expect(host.hit(70) != nil)
		#expect(host.hit(35) == nil)
		#expect(host.lifecycle.map(\.kind) == [.animationBegin])
		#expect(host.lifecycle.first?.timestamp == host.clicks.first?.timestamp)
	}

	@Test func beginAndEndEventsComeFromTheCurrentAnimatedHitArea() throws {
		let host = try Host("""
			<rect id="start" width="15" height="100"/>
			<rect id="runner" x="25" width="10" height="100">
				<animateMotion id="go" path="M0 0H40" begin="start.click" dur="1s" fill="freeze"/>
				<set id="stop" attributeName="display" to="none" begin="runner.click"/>
			</rect>
			""")
		defer { host.close() }
		host.show(0)
		try host.tap(10)
		host.show(0.5)
		#expect(host.hit(30) == nil)
		try host.tap(50)
		host.show(0.75)
		#expect(host.hit(60) == nil)
		#expect(host.clicks.map(\.targetID) == ["start", "runner"])
		#expect(host.lifecycle.compactMap(\.animationID) == ["go", "stop"])
	}

	@Test func scopedLifecycleObserverDoesNotCaptureUnrelatedInput() throws {
		let host = try Host("""
			<rect id="button" width="15" height="100"/>
			<rect id="box" x="30" width="15" height="100">
				<set id="change" begin="button.click" attributeName="x" to="65" dur=".25s"/>
			</rect>
			""")
		defer { host.close() }
		host.observe = false
		host.endScope = "change"
		host.show(1)
		#expect(host.hit(35) == nil)
		try host.tap(10)
		host.show(2)
		#expect(host.events.map(\.kind) == [.animationEnd])
		#expect(host.events.first?.targetID == "box")
		#expect(host.events.first?.timestamp == 1.25)
	}

	@Test func documentIDReceivesPaintedDescendantInputAndCanTriggerMotion() throws {
		let host = try Host("""
			<g id="layer"><rect id="region" width="20" height="100"/></g>
			<rect id="marker" x="30" width="10" height="100">
				<set id="place" begin="map.click" attributeName="x" to="70"/>
			</rect>
			""")
		defer { host.close() }
		host.document.id = "map"
		host.scope = "map"
		host.show(1)
		try host.tap(10)
		host.show(2)
		#expect(host.clicks.first?.targetID == "region")
		#expect(host.clicks.first?.ancestorIDs == ["layer", "map"])
		#expect(host.hit(75) != nil)
	}

	@Test func correctUseInstanceReceivesItsScopedCallback() throws {
		let host = try Host("""
			<defs><rect id="square" width="30" height="100"/></defs>
			<use id="left" href="#square"/>
			<use id="right" href="#square" x="60"/>
			""")
		defer { host.close() }
		host.scope = "right"
		host.show()
		#expect(host.hit(10) == nil)
		try host.tap(70)
		#expect(host.clicks.map(\.targetID) == ["square"])
		#expect(host.clicks.first?.ancestorIDs == ["right"])
	}

	#if os(macOS)
	@Test func aPressAcrossSiblingsActivatesTheirCommonLinkOnce() throws {
		let host = try Host("""
			<a href="#path" id="link">
				<rect id="first" width="25" height="100"/>
				<rect id="second" x="70" width="25" height="100"/>
			</a>
			""")
		defer { host.close() }
		host.show()
		let target = try #require(host.hit(10))
		target.mouseDown(with: try host.mouse(.leftMouseDown, 10))
		target.mouseUp(with: try host.mouse(.leftMouseUp, 85))
		#expect(host.clicks.map(\.targetID) == ["link"])
		#expect(host.links.map(\.fragment) == ["path"])
	}
	#elseif !os(tvOS)
	@Test func draggingAwayAndBackReportsBothTransitionsThroughTheControl() throws {
		let host = try Host(#"<rect id="area" width="50" height="100"/>"#)
		defer { host.close() }
		host.show()
		let control = try #require(host.hit(25))
		control.sendActions(for: .touchDown)
		control.sendActions(for: .touchDragExit)
		control.sendActions(for: .touchDragEnter)
		control.sendActions(for: .touchCancel)
		#expect(host.events.map(\.kind) == [.pointerDown, .pointerLeave, .pointerEnter, .pointerCancel])
	}
	#endif

	// Observe only animation ends. Each name must install its own native
	// target and complete its own interval without an input callback.
	private func timingHost(_ names: [String], focusable: Bool = false) throws -> Host {
		let tracks = names.map { name in
			#"<set id="ran-\#(name)" attributeName="x" to="65" dur=".125s" begin="button.\#(name)"/>"#
		}.joined()
		let host = try Host("""
			<rect id="button" width="25" height="100" \(focusable ? "tabindex=\"0\"" : "")/>
			<rect id="result" x="30" width="15" height="100">\(tracks)</rect>
			""")
		host.observe = false
		host.endScope = "result"
		host.show(1)
		return host
	}

	private func expectCompleted(_ host: Host, _ names: [String]) {
		let end = (host.options.animationTime ?? 0) + 0.125
		host.show(end)
		#expect(host.events.compactMap(\.animationID).sorted() == names.map { "ran-" + $0 }.sorted())
		#expect(host.events.allSatisfy { $0.timestamp == end && $0.kind == .animationEnd && $0.targetID == "result" })
		host.events.removeAll()
	}

	#if !os(tvOS)
	@Test func nativePressDragAndCancelDriveDeclarativeTimingWithoutInputCallbacks() throws {
		let down = ["mousedown", "pointerdown", "touchstart"]
		let move = ["mousemove", "pointermove", "touchmove", "dragstart", "drag"]
		let up = ["mouseup", "pointerup", "touchend"]
		let cancel = ["pointercancel", "touchcancel"]
		let click = ["click", "DOMActivate"]
		let host = try timingHost(down + move + up + cancel + click + ["dragend", "dblclick"])
		defer { host.close() }
		let target = try #require(host.hit(15))
		#if os(macOS)
		target.mouseDown(with: try host.mouse(.leftMouseDown, 15))
		expectCompleted(host, down)
		target.cancelOperation(nil)
		expectCompleted(host, cancel)
		target.mouseDown(with: try host.mouse(.leftMouseDown, 15))
		expectCompleted(host, down)
		target.mouseDragged(with: try host.mouse(.leftMouseDragged, 40))
		expectCompleted(host, move)
		target.mouseUp(with: try host.mouse(.leftMouseUp, 45))
		#else
		target.sendActions(for: .touchDown)
		expectCompleted(host, down)
		target.sendActions(for: .touchCancel)
		expectCompleted(host, cancel)
		target.sendActions(for: .touchDown)
		expectCompleted(host, down)
		target.sendActions(for: .touchDragOutside)
		expectCompleted(host, move)
		target.sendActions(for: .touchUpOutside)
		#endif
		expectCompleted(host, up + ["dragend"])
		try host.tap(15)
		expectCompleted(host, down + up + click)
		#if os(macOS)
		target.mouseDown(with: try host.mouse(.leftMouseDown, 15, count: 2))
		target.mouseUp(with: try host.mouse(.leftMouseUp, 15, count: 2))
		#else
		target.sendActions(for: .touchDown)
		target.sendActions(for: .touchDownRepeat)
		target.sendActions(for: .touchUpInside)
		#endif
		expectCompleted(host, down + up + click + ["dblclick"])
	}

	@Test func nativeBoundaryCrossingsDriveAllEnterAndLeaveTimingNames() throws {
		let enter = ["mouseenter", "mouseover", "pointerenter", "pointerover"]
		let leave = ["mouseleave", "mouseout", "pointerleave", "pointerout"]
		let host = try timingHost(enter + leave)
		defer { host.close() }
		let target = try #require(host.hit(15))
		#if os(macOS)
		let surface = try #require(target.superview as? SVGInteractionBridge.Surface)
		surface.mouseMoved(with: try host.mouse(.mouseMoved, 15))
		expectCompleted(host, enter)
		surface.mouseMoved(with: try host.mouse(.mouseMoved, 80))
		expectCompleted(host, leave)
		#else
		target.sendActions(for: .touchDown)
		target.sendActions(for: .touchDragExit)
		expectCompleted(host, leave)
		target.sendActions(for: .touchDragEnter)
		expectCompleted(host, enter)
		target.sendActions(for: .touchCancel)
		#endif
	}
	#endif

	#if os(macOS)
	@Test func nativeFocusKeysAndWheelDriveTimingWithoutInputCallbacks() throws {
		let focus = ["focus", "focusin", "DOMFocusIn"]
		let blur = ["blur", "focusout", "DOMFocusOut"]
		let host = try timingHost(focus + blur + ["keydown", "keyup", "wheel"], focusable: true)
		defer { host.close() }
		let button = try #require(host.hit(15))
		try #require(host.window.makeFirstResponder(button))
		expectCompleted(host, focus)
		for type: NSEvent.EventType in [.keyDown, .keyUp] {
			let key = try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
				timestamp: 1, windowNumber: host.window.windowNumber, context: nil,
				characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
			if type == .keyDown { host.window.firstResponder?.keyDown(with: key) }
			else { host.window.firstResponder?.keyUp(with: key) }
			expectCompleted(host, [type == .keyDown ? "keydown" : "keyup"])
		}
		let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
			wheelCount: 1, wheel1: -20, wheel2: 0, wheel3: 0))
		button.scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
		expectCompleted(host, ["wheel"])
		try #require(host.window.makeFirstResponder(nil))
		expectCompleted(host, blur)
	}
	#endif

	private struct Selection: View {
		let original: SVGDocument
		let selected: SVGDocument
		@State private var active = false

		var body: some View {
			SVG(active ? selected : original)
				.onSVGEvent(.click, for: "region") { event in
					if event.targetID == "district" { active.toggle() }
				}
				.onSVGEvent(.click, for: "marker") { _ in active = false }
				.frame(width: 100, height: 100)
		}
	}

	@Test func nativeCallbackCanUpdateSwiftUIStateAndTheNextHitTest() throws {
		let source = """
			<g id="region"><rect id="district" width="25" height="100" onclick="this.remove()"/></g>
			<rect id="marker" x="30" width="20" height="100"/>
			"""
		let host = try Host(source)
		defer { host.close() }
		let selected = try Host.parse(source.replacingOccurrences(of: "x=\"30\"", with: "x=\"70\""))
		host.display(AnyView(Selection(original: host.document, selected: selected)))
		#expect(host.hit(40) != nil && host.hit(80) == nil)
		try host.tap(10)
		#expect(host.hit(40) == nil && host.hit(80) != nil)
		try host.tap(80)
		#expect(host.hit(40) != nil && host.hit(80) == nil)
	}
}
#endif
