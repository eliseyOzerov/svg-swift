#if canImport(UIKit) && !os(watchOS)
import SwiftUI
import Testing
import UIKit
@testable import SwiftSVG

/// Ask UIKit which control owns a point, then send the platform's
/// control event. The test never presents a window or posts input.
@MainActor @Suite(.serialized)
struct SVGUIKitInteractionTests {
	private var event: UIControl.Event {
		#if os(tvOS)
		.primaryActionTriggered
		#else
		.touchUpInside
		#endif
	}

	private let box = CGRect(x: 0, y: 0, width: 100, height: 100)

	private func document(_ body: String) throws -> SVGDocument {
		try #require(SVGParser().parse("<svg viewBox=\"0 0 100 100\">\(body)</svg>"))
	}

	private func scene(_ body: String) throws -> SVGInteractionScene {
		SVGCanvasRenderer(document: try document(body), size: box.size, options: .init(),
			animationTime: nil).interactionScene()
	}

	private final class Requests {
		var urls: [URL] = []
	}

	private func withHost(_ svg: SVGDocument, disabled: Bool = false,
						  _ inspect: (UIView, Requests) throws -> Void) throws {
		let requests = Requests()
		let host = UIHostingController(rootView: SVG(svg).preservingOriginalColors().frame(width: 100, height: 100)
			.disabled(disabled)
			.environment(\.openURL, OpenURLAction { url in
				requests.urls.append(url)
				return .handled
			}))
		// A detached hosting view may defer mounting representables
		// until the view has an owner. The window stays hidden.
		let owner = UIWindow(frame: box)
		host.safeAreaRegions = []
		let view = try #require(host.view)
		owner.rootViewController = host
		owner.addSubview(view)
		view.frame = box
		host.beginAppearanceTransition(true, animated: false)
		host.endAppearanceTransition()
		_ = host.sizeThatFits(in: box.size)
		owner.layoutIfNeeded()
		view.setNeedsLayout()
		view.layoutIfNeeded()
		#expect(owner.isHidden && !owner.isKeyWindow)
		try inspect(view, requests)
		#expect(owner.isHidden && !owner.isKeyWindow)
	}

	@Test func inlineLinksActivateThroughThePublicTextView() throws {
		let content = """
			<a href="#under"><rect width="100" height="100"/></a>
			<text x="10 32 55 79" y="58" font-size="22" pointer-events="none">A<a pointer-events="all" id="first" href="#go">G<tspan fill="red">o</tspan></a><a href="#again" pointer-events="all">B</a></text>
			"""
		try withHost(document(content)) { view, requests in
			for x in [14.0, 36.0, 59.0, 83.0] {
				let hit = try #require(view.hitTest(CGPoint(x: x, y: 50), with: nil) as? UIControl)
				hit.sendActions(for: event)
			}
			let first = try #require(view.hitTest(CGPoint(x: 36.0, y: 50), with: nil) as? UIControl)
			#expect(first.accessibilityTraits.contains(.link))
			#expect(first.accessibilityLabel == "Go")
			#expect(first.accessibilityActivate())
			#expect(requests.urls.map(\.fragment) == ["under", "go", "go", "again", "go"])
		}
	}

	#if os(iOS)
	private final class Request: UIPointerRegionRequest {
		var point = CGPoint.zero
		override var location: CGPoint { point }
	}

	private final class Hover: UIEvent {
		override var type: UIEvent.EventType { .hover }
	}

	private final class Wheel: UIEvent {
		override var type: UIEvent.EventType { .scroll }
	}

	@Test func largePaintTreeMountsOnlyNativeSemanticsAndActualPointerHits() throws {
		let surface = SVGInteractionBridge.Surface(frame: box)
		let shapes = String(repeating: #"<rect width="100" height="100"/>"#, count: 1_000)
		let drawing = try document("""
			<g id="keyboard" tabindex="0" role="button" aria-label="Select">
			  <g id="layer">\(shapes)<rect id="paint" width="100" height="100"/></g>
			  <rect id="transparent" width="100" height="100" pointer-events="none"/>
			</g>
			<rect id="label" role="img" aria-label="Label" width="1" height="1"/>
			""")
		let renderer = SVGCanvasRenderer(document: drawing, size: box.size, options: .init(), animationTime: nil)
		var interests = SVGEventInterests()
		interests.insert(.click, id: nil)
		interests.insert(.keyDown, id: "keyboard")
		let scene = renderer.interactionScene(interests: interests)
		var events = [SVGNativeInput]()
		surface.input = { events.append($0) }
		surface.update(scene) { _ in Issue.record("Unexpected URL") }
		#expect(scene.nodes.count == 1_005)
		#expect(surface.subviews.compactMap(\.accessibilityIdentifier) == ["keyboard", "label"])
		let center = CGPoint(x: 50, y: 50)
		let paint = try #require(surface.hitTest(center, with: nil) as? SVGInteractionBridge.Action)
		#expect(paint.accessibilityIdentifier == "paint")
		#expect(paint.keyboardTarget?.accessibilityIdentifier == "keyboard")
		#expect(surface.hitTest(center, with: nil) === paint)
		#expect(surface.subviews.compactMap(\.accessibilityIdentifier) == ["keyboard", "paint", "label"])
		paint.sendActions(for: event)
		#expect(events.map(\.targetID) == ["paint"])
		#expect(events.first?.ancestorIDs == ["layer", "keyboard"])
		surface.update(scene.respectingHost(isEnabled: false)) { _ in Issue.record("Disabled") }
		#expect(surface.hitTest(center, with: nil) == nil)
		paint.sendActions(for: event)
		#expect(events.count == 1)
	}

	@Test func shiftingPaintOrderKeepsActiveInstanceAndRevokesRemovedDuplicate() throws {
		let surface = SVGInteractionBridge.Surface(frame: box)
		var events = [SVGNativeInput]()
		surface.input = { events.append($0) }
		@MainActor func draw(_ display: String) throws {
			let drawing = try document("""
				<defs><g id="glyph"><rect width="40" height="100"/></g></defs>
				<use id="left" href="#glyph" display="\(display)"/>
				<use id="right" href="#glyph" x="60" role="button" tabindex="0" aria-label="Right"/>
				""")
			let renderer = SVGCanvasRenderer(document: drawing, size: box.size, options: .init(), animationTime: nil)
			var interests = SVGEventInterests()
			for kind in [SVGEvent.Kind.pointerDown, .dragStart, .drag, .dragEnd, .click] { interests.insert(kind, id: nil) }
			surface.update(renderer.interactionScene(interests: interests)) { _ in Issue.record("Unexpected URL") }
		}
		try draw("inline")
		let left = try #require(surface.hitTest(CGPoint(x: 20, y: 50), with: nil) as? UIControl)
		let point = CGPoint(x: 80, y: 50)
		let right = try #require(surface.hitTest(point, with: nil) as? UIControl)
		let button = try #require(surface.subviews.first { $0.accessibilityIdentifier == "right" })
		right.sendActions(for: .touchDown)
		right.sendActions(for: .touchDragInside)
		try draw("none")
		#expect(left.superview == nil)
		left.sendActions(for: event)
		#expect(surface.hitTest(point, with: nil) === right)
		#expect(button.superview === surface)
		right.sendActions(for: .touchDragInside)
		right.sendActions(for: event)
		#expect(events.map(\.kind) == [.pointerDown, .dragStart, .drag, .drag, .dragEnd, .click])
		#expect(events.allSatisfy { $0.ancestorIDs == ["glyph", "right"] })
		try draw("inline")
		#expect(surface.hitTest(point, with: nil) === right)
		#expect(surface.hitTest(CGPoint(x: 20, y: 50), with: nil) !== left)
	}

	@Test func onlyAnExplicitKeyboardTargetCanBecomeFirstResponder() throws {
		let surface = SVGInteractionBridge.Surface(frame: box)
		let ctr = CGPoint(x: 50, y: 50)
		var events = [SVGEvent.Kind]()
		surface.input = { events.append($0.kind) }
		var previous: UIControl?
		for (attribute, kind, expected) in [
			("tabindex=\"0\"", SVGEvent.Kind.keyDown, true),
			("tabindex=\"1\"", .keyUp, true),
			("tabindex=\"1\"", .click, false),
			("", .keyDown, false),
			("tabindex=\"-1\"", .keyDown, false),
			("tabindex=\"0\" aria-hidden=\"true\"", .keyDown, false)
		] {
			let drawing = try document("<rect id=\"key\" \(attribute) width=\"100\" height=\"100\"/>")
			let renderer = SVGCanvasRenderer(document: drawing, size: box.size, options: .init(), animationTime: nil)
			var interests = SVGEventInterests()
			interests.insert(kind, id: "key")
			let active = renderer.interactionScene(interests: interests)
			surface.update(active) { _ in Issue.record("Key focus cannot open a URL") }
			let action = try #require(surface.hitTest(ctr, with: nil) as? UIControl)
			#expect(action.canBecomeFirstResponder == expected)
			#expect(!action.isFirstResponder)
			surface.update(active.respectingHost(isEnabled: false)) { _ in Issue.record("Disabled") }
			#expect(!action.canBecomeFirstResponder)
			previous = action
		}
		surface.update(try scene("<rect width=\"100\" height=\"100\"/>")) { _ in Issue.record("Removed") }
		#expect(previous?.superview == nil && previous?.canBecomeFirstResponder == false)
		#expect(events.isEmpty)
	}

	@Test func nearestKeyboardTargetFollowsGroupChanges() throws {
		let surface = SVGInteractionBridge.Surface(frame: box)
		let point = CGPoint(x: 50, y: 50)
		var interests = SVGEventInterests()
		interests.insert(.keyDown, id: "outer")
		for (attribute, target) in [
			("", "outer"), ("tabindex=\"1\"", "inner"), ("aria-hidden=\"true\"", nil), ("", "outer")
		] {
			let drawing = try document("""
				<g id="outer" tabindex="0" role="button"><g id="inner" \(attribute)>
				  <rect id="paint" width="100" height="100"/>
				</g></g>
				""")
			let renderer = SVGCanvasRenderer(document: drawing, size: box.size, options: .init(), animationTime: nil)
			let scene = renderer.interactionScene(interests: interests)
			surface.update(scene) { _ in Issue.record("Unexpected activation") }
			let child = try #require(surface.hitTest(point, with: nil) as? SVGInteractionBridge.Action)
			#expect(child.keyboardTarget?.accessibilityIdentifier == target)
			#expect(!child.isFirstResponder)
			surface.update(scene.respectingHost(isEnabled: false)) { _ in Issue.record("Disabled") }
			#expect(child.keyboardTarget == nil)
		}
	}

	@Test func wheelObserverIsLocalAndNeverClaimsTouches() throws {
		let surface = SVGInteractionBridge.Surface(frame: box)
		let drawing = try document("<rect id=\"target\" x=\"25\" width=\"50\" height=\"100\"/>")
		let renderer = SVGCanvasRenderer(document: drawing, size: box.size, options: .init(), animationTime: nil)
		var interests = SVGEventInterests()
		interests.insert(.wheel, id: "target")
		let active = renderer.interactionScene(interests: interests)
		surface.update(active) { _ in Issue.record("Scroll cannot open links") }
		let center = CGPoint(x: 50, y: 50)
		#expect(surface.hitTest(center, with: nil) == nil)
		#expect(surface.hitTest(center, with: Wheel()) != nil)
		#expect(surface.hitTest(CGPoint(x: 15, y: 50), with: Wheel()) == nil)
		let pan = try #require(surface.gestureRecognizers?.compactMap { $0 as? UIPanGestureRecognizer }.first)
		#expect(pan.allowedTouchTypes.isEmpty && pan.allowedScrollTypesMask == .all && !pan.cancelsTouchesInView)
		#expect(pan.delegate?.gestureRecognizer?(pan, shouldRecognizeSimultaneouslyWith: UIScrollView().panGestureRecognizer) == true)
		surface.update(active.respectingHost(isEnabled: false)) { _ in Issue.record("Disabled") }
		#expect(surface.hitTest(center, with: Wheel()) == nil)
		#expect(pan.view == nil)
		surface.update(renderer.interactionScene()) { _ in Issue.record("Passive drawing") }
		#expect(surface.hitTest(center, with: Wheel()) == nil)
	}

	@Test func customPointerUsesPaintedRegionsAndDoesNotStealTaps() throws {
		let surface = SVGInteractionBridge.Surface(frame: box)
		let center = CGPoint(x: 50, y: 50)
		func customStyle(at point: CGPoint) throws -> Bool {
			let interactions = surface.interactions.compactMap { $0 as? UIPointerInteraction }
			if interactions.isEmpty { return false }
			try #require(interactions.count == 1)
			let pointer = interactions[0]
			let delegate = try #require(pointer.delegate)
			let request = Request()
			request.point = point
			let bounds = UIPointerRegion(rect: box)
			guard let region = delegate.pointerInteraction?(pointer, regionFor: request, defaultRegion: bounds) else {
				return false
			}
			#expect(region.rect.contains(point))
			return delegate.pointerInteraction?(pointer, styleFor: region) != nil
		}
		for (cursor, expectsStyle) in [("default", false), ("pointer", true), ("text", true), ("default", false)] {
			let svg = try scene("""
				<defs><clipPath id="crop"><rect x="30" y="20" width="60" height="60"/></clipPath></defs>
				<circle id="item" cx="50" cy="50" r="40" cursor="\(cursor)" clip-path="url(#crop)"/>
				<rect x="60" y="40" width="20" height="20"/>
				""")
			surface.update(svg) { _ in Issue.record("A pointer style cannot open a URL") }
			#expect(try customStyle(at: center) == expectsStyle)
			#expect(try !customStyle(at: CGPoint(x: 15, y: 50)))
			#expect(try !customStyle(at: CGPoint(x: 70, y: 50)))
			#expect(try !customStyle(at: CGPoint(x: 82, y: 23)))
			#expect(surface.hitTest(center, with: nil) == nil)
			if expectsStyle { #expect(surface.hitTest(center, with: Hover()) != nil) }
		}
		let link = try scene("<a href=\"#target\"><rect width=\"100\" height=\"100\"/></a>")
		surface.update(link) { _ in Issue.record("A pointer style cannot open a URL") }
		#expect(try customStyle(at: center))
		surface.update(link.respectingHost(isEnabled: false)) { _ in Issue.record("Disabled") }
		#expect(try !customStyle(at: center))
		#expect(surface.hitTest(center, with: Hover()) == nil)
	}
	#endif

	@Test func positionedTextLetsClicksThroughBetweenLetters() throws {
		let content = """
			<a href="#under"><rect width="100" height="100"/></a>
			<a href="#text"><text font-size="32" x="10 80" y="60">II</text></a>
			"""
		try withHost(document(content)) { view, requests in
			for x in [15.0, 50.0, 85.0] {
				let hit = try #require(view.hitTest(CGPoint(x: x, y: 50), with: nil) as? UIControl)
				hit.sendActions(for: event)
			}
			#expect(requests.urls.map(\.fragment) == ["text", "under", "text"])
		}
	}

	@Test func disabledSwiftUIContainerAlsoDisablesPlatformActions() throws {
		let svg = try document("""
			<a href="#inactive" aria-label="Destination"><rect width="100" height="100"/></a>
			""")
		try withHost(svg, disabled: true) { view, requests in
			@MainActor func firstAction(_ view: UIView) -> UIControl? {
				if let action = view as? SVGInteractionBridge.Action { return action }
				for child in view.subviews {
					if let action = firstAction(child) { return action }
				}
				return nil
			}
			let control = try #require(firstAction(view))
			#expect(!control.isEnabled)
			#expect(!control.canBecomeFocused)
			#expect(control.accessibilityTraits.contains(.notEnabled))
			#expect(!control.accessibilityActivate())
			control.sendActions(for: event)
			#expect(requests.urls.isEmpty)
		}
	}

	@Test func linksInNestedDefinitionsAreInteractive() throws {
		let svg = try document("""
			<defs>
				<symbol id="icon" viewBox="0 0 30 30">
					<a href="#destination" aria-label="Item"><circle cx="15" cy="15" r="13"/></a>
				</symbol>
				<g id="nested"><use href="#icon" width="30" height="30"/></g>
			</defs>
			<use href="#nested" x="5" y="35"/>
			<use href="#nested" x="65" y="35"/>
			""")
		try withHost(svg) { view, requests in
			let left = try #require(view.hitTest(CGPoint(x: 20, y: 50), with: nil) as? UIControl)
			let right = try #require(view.hitTest(CGPoint(x: 80, y: 50), with: nil) as? UIControl)
			#expect(left !== right)
			#expect(!(view.hitTest(CGPoint(x: 50, y: 50), with: nil) is UIControl))
			left.sendActions(for: event)
			#expect(right.accessibilityActivate())
			#expect(requests.urls.map(\.fragment) == ["destination", "destination"])
		}
	}

	@Test func nativeHitTestingAndVoiceOverUseTheHostingViewsURLAction() throws {
		let svg = try document("""
			<a href="#back"><rect width="100" height="100"/></a>
			<a id="front" href="#front" aria-label="Round" onclick="this.setAttribute('href','#changed')">
				<g transform="translate(20 30)"><circle cx="30" cy="20" r="20"/></g>
			</a>
			<rect x="44" y="44" width="12" height="12" pointer-events="none"/>
			<script>document.getElementById('front').setAttribute('href','#changed')</script>
			""")
		try withHost(svg) { view, requests in
			let front = try #require(view.hitTest(CGPoint(x: 50, y: 50), with: nil) as? UIControl)
			let back = try #require(view.hitTest(CGPoint(x: 31, y: 31), with: nil) as? UIControl)
			#expect(front !== back)
			#expect(front.accessibilityLabel == "Round")
			#expect(front.accessibilityTraits.contains(.link))
			#expect(!front.point(inside: CGPoint(x: 1, y: 1), with: nil))
			#expect(front.point(inside: CGPoint(x: 20, y: 20), with: nil))
			front.sendActions(for: event)
			back.sendActions(for: event)
			#expect(front.accessibilityActivate())
			#expect(requests.urls.map(\.fragment) == ["front", "back", "front"])
		}
	}

	@Test func releasingOnASiblingStaysInsideOnlyTheOriginalLink() throws {
		let first = #"<rect width="30" height="100" aria-label="First"/>"#
		let second = #"<rect x="70" width="30" height="100" aria-label="Second"/>"#
		for (body, expected) in [
			("<a href=\"#link\">\(first)\(second)</a>", true),
			("<a href=\"#link\">\(first)</a><a href=\"#link\">\(second)</a>", false),
			("<a href=\"#link\">\(first)<g aria-disabled=\"true\">\(second)</g></a>", false)
		] {
			let surface = SVGInteractionBridge.Surface(frame: box)
			surface.update(try scene(body)) { _ in Issue.record("A hit test must not open a URL") }
			let start = try #require(surface.hitTest(.init(x: 15, y: 50), with: nil) as? UIControl)
			let release = start.convert(CGPoint(x: 85, y: 50), from: surface)
			let gap = start.convert(CGPoint(x: 50, y: 50), from: surface)
			#expect(start.point(inside: release, with: nil) == expected)
			#expect(!start.point(inside: gap, with: nil))
		}
	}

	@Test func reusedControlCannotActivateANewOrRemovedDestination() throws {
		let surface = SVGInteractionBridge.Surface(frame: box)
		let center = CGPoint(x: 50, y: 50)
		var urls: [URL] = []
		@MainActor func draw(_ link: String) throws {
			let source = "<a id=\"action\" href=\"#\(link)\"><rect width=\"100\" height=\"100\"/></a>"
			surface.update(try scene(source)) { urls.append($0.url) }
		}
		try draw("one")
		let original = try #require(surface.hitTest(center, with: nil) as? UIControl)
		try draw("two")
		original.sendActions(for: event)
		#expect(!original.accessibilityActivate())
		#expect(urls.isEmpty)
		let replacement = try #require(surface.hitTest(center, with: nil) as? UIControl)
		try draw("two")
		replacement.sendActions(for: event)
		#expect(urls.map(\.fragment) == ["two"])
		surface.update(try scene("")) { urls.append($0.url) }
		replacement.sendActions(for: event)
		#expect(!replacement.accessibilityActivate())
		#expect(urls.map(\.fragment) == ["two"])
	}

	@Test func occlusionDisablingAndHiddenAccessibilityRemainIndependent() throws {
		let surface = SVGInteractionBridge.Surface(frame: box)
		var urls: [URL] = []
		surface.update(try scene("""
			<a href="#background" aria-hidden="true"><rect width="100" height="100"/></a>
			<rect width="25" height="100"/>
			<g aria-disabled="true">
				<a id="disabled" href="#inactive"><rect x="25" width="25" height="100"/></a>
			</g>
			<a href="javascript:alert(1)"><rect x="50" width="25" height="100"/></a>
			""")) { urls.append($0.url) }
		for x in [12, 37, 62] {
			#expect(surface.hitTest(CGPoint(x: x, y: 50), with: nil) == nil)
		}
		let disabled = try #require(surface.subviews.first { $0.accessibilityIdentifier == "disabled" } as? UIControl)
		#expect(!disabled.isEnabled)
		#expect(disabled.accessibilityTraits.contains(.notEnabled))
		#expect(!disabled.canBecomeFocused)
		#expect(!disabled.accessibilityActivate())
		disabled.sendActions(for: event)
		let hidden = try #require(surface.hitTest(CGPoint(x: 88, y: 50), with: nil) as? UIControl)
		#expect(!hidden.isAccessibilityElement)
		#expect(!hidden.accessibilityActivate())
		#expect(urls.isEmpty)
		hidden.sendActions(for: event)
		#expect(urls.map(\.fragment) == ["background"])
	}
}
#endif
