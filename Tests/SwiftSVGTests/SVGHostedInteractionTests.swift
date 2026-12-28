#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import SwiftSVG

/// Exercise the public SwiftUI view through AppKit. No window is ordered,
/// no global event is posted, and every URL action is intercepted in-process.
@MainActor @Suite(.serialized)
struct SVGHostedInteractionTests {
	final class Requests {
		var urls: [URL] = []
	}

	private func withHost(_ body: String, disabled: Bool = false, _ inspect: (NSWindow, NSView, Requests) throws -> Void) throws {
		NSApplication.shared.setActivationPolicy(.prohibited)
		let source = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 100 100\">\(body)</svg>"
		let document = try #require(SVGParser().parse(source))
		let requests = Requests()
		let host = NSHostingView(rootView: SVG(document).preservingOriginalColors().frame(width: 100, height: 100)
			.disabled(disabled)
			.environment(\.accessibilityEnabled, true)
			.environment(\.openURL, OpenURLAction { url in
				requests.urls.append(url)
				return .handled
			}))
		let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 100, height: 100),
			styleMask: .borderless, backing: .buffered, defer: false)
		window.isReleasedWhenClosed = false
		defer { window.close() }
		window.contentView = host
		host.layoutSubtreeIfNeeded()
		window.displayIfNeeded()
		try #require(!window.isVisible && !window.isKeyWindow)
		try inspect(window, host, requests)
		#expect(!window.isVisible && !window.isKeyWindow)
	}

	private func mouse(_ window: NSWindow, _ target: NSView, _ down: Bool, x: Double, y: Double) throws {
		let event = try #require(NSEvent.mouseEvent(with: down ? .leftMouseDown : .leftMouseUp,
			location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
			context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
		if down { target.mouseDown(with: event) } else { target.mouseUp(with: event) }
	}

	@Test func inlineLinksActivateThroughThePublicTextView() throws {
		let content = """
			<a href="#under"><rect width="100" height="100"/></a>
			<text x="10 32 55 79" y="58" font-size="22" pointer-events="none">A<a pointer-events="all" id="first" href="#go">G<tspan fill="red">o</tspan></a><a href="#again" pointer-events="all">B</a></text>
			"""
		try withHost(content) { window, host, requests in
			for x in [14.0, 36.0, 59.0, 83.0] {
				let view = try #require(host.hitTest(.init(x: x, y: 50)))
				try mouse(window, view, true, x: x, y: 50)
				try mouse(window, view, false, x: x, y: 50)
			}
			let parent = try accessibleView(host, "first")
			#expect(parent.accessibilityRole() == .link)
			#expect(parent.accessibilityLabel() == "Go")
			#expect(parent.accessibilityPerformPress())
			#expect(requests.urls.map(\.fragment) == ["under", "go", "go", "again", "go"])
		}
	}

	@Test func positionedTextLetsClicksThroughBetweenLetters() throws {
		let content = """
			<a href="#under"><rect width="100" height="100"/></a>
			<a href="#text"><text font-size="32" x="10 80" y="60">II</text></a>
			"""
		try withHost(content) { window, host, requests in
			for x in [15.0, 50.0, 85.0] {
				let view = try #require(host.hitTest(.init(x: x, y: 50)))
				try mouse(window, view, true, x: x, y: 50)
				try mouse(window, view, false, x: x, y: 50)
			}
			#expect(requests.urls.map(\.fragment) == ["text", "under", "text"])
		}
	}

	@Test func disabledSwiftUIContainerAlsoDisablesPlatformActions() throws {
		try withHost("""
			<a id="link" aria-label="Destination" href="#inactive">
				<rect width="100" height="100"/>
			</a>
			""", disabled: true) { window, host, requests in
			let action = try accessibleView(host, "link")
			#expect(!action.isAccessibilityEnabled())
			#expect(!action.canBecomeKeyView)
			#expect(!action.accessibilityPerformPress())
			try mouse(window, action, true, x: 50, y: 50)
			try mouse(window, action, false, x: 50, y: 50)
			#expect(requests.urls.isEmpty)
		}
	}

	@Test func linksInReferencedSymbolsAndGroupsMountAtEveryPlacement() throws {
		for (tag, size) in [("g", ""), ("symbol", #"viewBox="0 0 30 30""#)] {
			try withHost("""
				<defs>
					<\(tag) id="icon" \(size)>
						<a href="#destination" aria-label="Item"><circle cx="15" cy="15" r="13"/></a>
					</\(tag)>
					<g id="nested"><use href="#icon" width="30" height="30"/></g>
				</defs>
				<use href="#nested" x="5" y="35"/>
				<use href="#nested" x="65" y="35"/>
				""") { window, host, requests in
				for x in [20.0, 50.0, 80.0] {
					let view = try #require(host.hitTest(.init(x: x, y: 50)))
					try mouse(window, view, true, x: x, y: 50)
					try mouse(window, view, false, x: x, y: 50)
				}
				#expect(requests.urls.map(\.fragment) == ["destination", "destination"], "Using \(tag)")
			}
		}
	}

	@Test func passiveEventAttributesDoNotInterceptMouseInput() throws {
		try withHost("""
			<rect id="only-script" fill="red" width="100" height="100" onclick="this.remove()"/>
			""") { _, host, requests in
			let hit = host.hitTest(.init(x: 50, y: 50))
			#expect(!(hit is SVGInteractionBridge.Action))
			#expect(requests.urls.isEmpty)
		}
	}

	@Test func releasingOnAnotherChildActivatesOnlyTheCommonLink() throws {
		let left = #"<rect x="0" y="10" width="30" height="80" aria-label="Left"/>"#
		let right = #"<rect x="70" y="10" width="30" height="80" aria-label="Right"/>"#
		for (body, isSameLink) in [
			("<a href=\"#ok\">\(left)\(right)</a>", true),
			("<a href=\"#ok\">\(left)</a><a href=\"#ok\">\(right)</a>", false),
			("<a href=\"#ok\">\(left)<g aria-disabled=\"true\">\(right)</g></a>", false)
		] {
			try withHost(body) { window, host, requests in
				let first = try #require(host.hitTest(.init(x: 15, y: 50)))
				try mouse(window, first, true, x: 15, y: 50)
				try mouse(window, first, false, x: 50, y: 50)
				#expect(requests.urls.isEmpty)
				try mouse(window, first, true, x: 15, y: 50)
				try mouse(window, first, false, x: 85, y: 50)
				#expect(requests.urls.map(\.fragment) == (isSameLink ? ["ok"] : []))
			}
		}
	}

	@Test func pressReleaseAndReturnUseTheSelectedLink() throws {
		try withHost("""
			<a href="#back"><rect width="100" height="100"/></a>
			<a href="#front"><circle aria-label="Circle" cx="50" cy="50" r="20"/></a>
			""") { window, host, requests in
			let front = try #require(host.hitTest(.init(x: 50, y: 50)))
			let back = try #require(host.hitTest(.init(x: 10, y: 50)))
			try mouse(window, front, true, x: 50, y: 50)
			try mouse(window, front, false, x: 10, y: 50)
			#expect(requests.urls.isEmpty)
			try mouse(window, front, true, x: 50, y: 50)
			try mouse(window, front, false, x: 50, y: 50)
			try mouse(window, back, true, x: 10, y: 50)
			try mouse(window, back, false, x: 10, y: 50)
			try #require(window.makeFirstResponder(back))
			let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
				timestamp: 1, windowNumber: window.windowNumber, context: nil,
				characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
			window.firstResponder?.keyDown(with: key)
			#expect(requests.urls.map(\.fragment) == ["front", "back", "back"])
		}
	}

	private func scene(_ body: String) throws -> SVGInteractionScene {
		let doc = try #require(SVGParser().parse("<svg viewBox=\"0 0 100 100\">\(body)</svg>"))
		return SVGCanvasRenderer(document: doc, size: CGSize(width: 100, height: 100),
			options: .init(), animationTime: nil).interactionScene()
	}

	@Test func documentReplacementWhilePressedCancelsTheOriginalClick() throws {
		func link(_ target: String, extra: String = "") -> String {
			"<a id=\"target\" href=\"#\(target)\" \(extra)><rect width=\"100\" height=\"100\"/></a>"
		}
		try withHost(link("first")) { window, host, requests in
			let view = try #require(host.hitTest(.init(x: 50, y: 50)))
			let surface = try #require(view.superview as? SVGInteractionBridge.Surface)
			try mouse(window, view, true, x: 50, y: 50)
			surface.update(try scene(link("second"))) { requests.urls.append($0.url) }
			try mouse(window, view, false, x: 50, y: 50)
			#expect(requests.urls.isEmpty)

			let replacement = try #require(host.hitTest(.init(x: 50, y: 50)))
			try mouse(window, replacement, true, x: 50, y: 50)
			surface.update(try scene(link("second", extra: #"aria-disabled="true""#))) { requests.urls.append($0.url) }
			surface.update(try scene(link("second"))) { requests.urls.append($0.url) }
			try mouse(window, replacement, false, x: 50, y: 50)
			#expect(requests.urls.isEmpty)
			let enabled = try #require(host.hitTest(.init(x: 50, y: 50)))
			try mouse(window, enabled, true, x: 50, y: 50)
			// A redraw with the same destination must not swallow a click.
			surface.update(try scene(link("second"))) { requests.urls.append($0.url) }
			try mouse(window, enabled, false, x: 50, y: 50)
			#expect(requests.urls.map(\.fragment) == ["second"])
		}
	}

	@Test func disabledContainerDisablesDescendantsAcrossInputMethods() throws {
		try withHost("""
			<g aria-disabled="true">
				<a id="link" href="#inactive"><rect id="child" aria-label="Child" role="button"
					tabindex="0" width="100" height="100"/></a>
			</g>
			""") { window, host, requests in
			for id in ["link", "child"] {
				let view = try accessibleView(host, id)
				#expect(!view.isAccessibilityEnabled())
				#expect(!view.canBecomeKeyView)
				#expect(!view.accessibilityPerformPress())
			}
			if let hit = host.hitTest(.init(x: 50, y: 50)) {
				try mouse(window, hit, true, x: 50, y: 50)
				try mouse(window, hit, false, x: 50, y: 50)
			}
			#expect(requests.urls.isEmpty)
		}
	}

	@Test func childPressFocusesItsLinkAndKeyboardFollowsTabOrder() throws {
		try withHost("""
			<a id="last" href="#last"><rect x="70" width="30" height="100"/></a>
			<a id="next" href="#next" tabindex="2"><rect x="40" width="30" height="100"/></a>
			<a id="skipped" href="#skip" tabindex="-1"><rect x="30" width="10" height="100"/></a>
			<a id="first" href="#first" tabindex="1" onkeydown="this.setAttribute('href','#evil')">
				<rect aria-label="Child" width="30" height="100"/>
			</a>
			""") { window, host, requests in
			let first = try accessibleView(host, "first")
			let next = try accessibleView(host, "next")
			let last = try accessibleView(host, "last")
			let child = try #require(host.hitTest(.init(x: 15, y: 50)))
			try mouse(window, child, true, x: 15, y: 50)
			try mouse(window, child, false, x: 15, y: 50)
			#expect(window.firstResponder === first)
			@MainActor func key(_ code: UInt16, previous: Bool = false) throws {
				let text = code == 48 ? "\t" : "\r"
				let input = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
					modifierFlags: previous ? [.shift] : [], timestamp: 0, windowNumber: window.windowNumber,
					context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
				window.firstResponder?.keyDown(with: input)
			}
			try key(36)
			try key(48)
			#expect(window.firstResponder === next)
			try key(48)
			#expect(window.firstResponder === last)
			try key(48, previous: true)
			#expect(window.firstResponder === next)
			try key(36)
			#expect(last.accessibilityPerformPress())
			#expect(requests.urls.map(\.fragment) == ["first", "first", "next", "last"])
		}
	}

	@Test func disabledLinkYieldsKeyboardFocus() throws {
		func link(_ options: String = "") -> String {
			"""
			<a id="go" href="#first" \(options)><rect width="45" height="100"/></a>
			<a id="stay" href="#second"><rect x="55" width="45" height="100"/></a>
			"""
		}
		try withHost(link()) { window, host, requests in
			let first = try accessibleView(host, "go")
			let second = try accessibleView(host, "stay")
			let surface = try #require(first.superview as? SVGInteractionBridge.Surface)
			try mouse(window, first, true, x: 20, y: 50)
			try mouse(window, first, false, x: 20, y: 50)
			try #require(window.firstResponder === first)
			let initial = try scene(link())
			let disabled = try scene(link(#"aria-disabled="true""#))
			surface.update(disabled) { requests.urls.append($0.url) }
			#expect(!first.acceptsFirstResponder)
			#expect(window.firstResponder !== first)
			#expect(!first.accessibilityPerformPress())
			surface.update(initial) { requests.urls.append($0.url) }
			#expect(window.firstResponder !== first)
			try #require(window.makeFirstResponder(second))
			surface.update(disabled) { requests.urls.append($0.url) }
			#expect(window.firstResponder === second)
			#expect(requests.urls.map(\.fragment) == ["first"])
		}
	}

	@Test func aReusedHeadingForgetsItsPreviousLevel() throws {
		func heading(_ attribute: String) -> String {
			"<rect id=\"topic\" role=\"heading\" aria-label=\"Topic\" \(attribute) width=\"90\" height=\"50\"/>"
		}
		try withHost(heading(#"aria-level="4""#)) { _, host, _ in
			let title = try accessibleView(host, "topic")
			let surface = try #require(title.superview as? SVGInteractionBridge.Surface)
			#expect(title.accessibilityDisclosureLevel() == 3)
			surface.update(try scene(heading(""))) { _ in }
			let current = try accessibleView(host, "topic")
			#expect(current === title)
			#expect(title.accessibilityDisclosureLevel() == 0)
			#expect(title.accessibilityValue() == nil)
		}
	}

	@Test func cursorRectsAreSubmittedInViewportCoordinates() throws {
		for (name, expected) in [("default", NSCursor.arrow), ("pointer", .pointingHand),
								 ("text", .iBeam), ("crosshair", .crosshair)] {
			try withHost("""
				<g transform="translate(15 5)">
					<rect x="10" y="12" width="50" height="60" style="cursor:\(name)"/>
				</g>
				""") { _, host, _ in
				let hit = try #require(host.hitTest(.init(x: 50, y: 50)))
				let surface = try #require(hit.superview as? SVGInteractionBridge.Surface)
				surface.discardCursorRects()
				#expect(surface.registeredCursors.isEmpty)
				surface.resetCursorRects()
				let region = try #require(surface.registeredCursors.last)
				#expect(region.cursor == expected)
				#expect(region.rect == CGRect(x: 25, y: 17, width: 50, height: 60))
				surface.discardCursorRects()
				#expect(surface.registeredCursors.isEmpty)
			}
		}
	}

	@Test func cursorFollowsClippedPaintAndOcclusion() throws {
		try withHost("""
			<defs><clipPath id="left"><rect width="50" height="100"/></clipPath></defs>
			<a href="#back"><rect width="100" height="100"/></a>
			<circle cx="50" cy="50" r="20" cursor="text" clip-path="url(#left)"/>
			<rect x="10" y="10" width="10" height="10"/>
			<rect width="100" height="100" cursor="crosshair" pointer-events="none"/>
			""") { _, host, _ in
			let hit = try #require(host.hitTest(.init(x: 45, y: 50)))
			let surface = try #require(hit.superview as? SVGInteractionBridge.Surface)
			surface.discardCursorRects()
			surface.resetCursorRects()
			#expect(surface.registeredCursors.isEmpty)
			#expect(surface.trackingAreas.contains { $0.options.contains([.mouseMoved, .cursorUpdate]) })
			#expect(surface.cursor(at: CGPoint(x: 45, y: 50)) == .iBeam)
			#expect(surface.cursor(at: CGPoint(x: 55, y: 50)) == .pointingHand)
			#expect(surface.cursor(at: CGPoint(x: 31, y: 31)) == .pointingHand)
			#expect(surface.cursor(at: CGPoint(x: 14, y: 14)) == nil)
			#expect(surface.cursor(at: CGPoint(x: -1, y: 20)) == nil)
		}
	}

	@Test func accessibilityTextValuesRespectReadOnlyAndDisabled() throws {
		for (state, writable) in [(#"aria-readonly="false""#, true), (#"aria-readonly="true""#, false),
								 (#"aria-readonly="false" aria-disabled="true""#, false)] {
			try withHost("""
				<rect id="field" role="textbox" aria-label="Note" \(state) width="100" height="100"/>
				""") { _, host, requests in
				@MainActor func field(_ view: NSView) -> NSView? {
					if view.accessibilityIdentifier() == "field", view.isAccessibilityElement() { return view }
					for child in view.subviews { if let match = field(child) { return match } }
					return nil
				}
				let target = try #require(field(host))
				let setter = #selector(NSView.setAccessibilityValue(_:))
				#expect(target.isAccessibilitySelectorAllowed(setter) == writable)
				let before = target.accessibilityValue() as? String
				target.setAccessibilityValue("New value")
				#expect((target.accessibilityValue() as? String) == (writable ? "New value" : before))
				#expect(requests.urls.isEmpty)
			}
		}
	}

	@Test func disabledAndScriptLinksAreInert() throws {
		for attributes in [#"href="javascript:alert(1)""#, ##"href="#disabled" aria-disabled="true""##] {
			try withHost("<a \(attributes)><rect width=\"100\" height=\"100\"/></a>") { window, host, requests in
				if let target = host.hitTest(.init(x: 50, y: 50)) {
					try mouse(window, target, true, x: 50, y: 50)
					try mouse(window, target, false, x: 50, y: 50)
				}
				#expect(requests.urls.isEmpty)
			}
		}
	}

	@Test func exposesTheRealAccessibilityTargetAndState() throws {
		try withHost("""
			<rect id="choice" role="checkbox" aria-label="Sound" aria-checked="true" width="100" height="100"/>
			<rect id="private" aria-label="Hidden" aria-hidden="true" width="100" height="100"/>
			""") { _, host, _ in
			@MainActor func collect(_ view: NSView) -> [NSView] {
				(view.isAccessibilityElement() ? [view] : []) + view.subviews.flatMap { collect($0) }
			}
			let items = collect(host)
			let choice = try #require(items.first { $0.accessibilityLabel() == "Sound" })
			#expect(choice.accessibilityRole()?.rawValue == "AXCheckBox")
			#expect((choice.accessibilityValue() as? NSNumber)?.boolValue == true)
			#expect(!items.contains { $0.accessibilityLabel() == "Hidden" })
		}
	}

	private func accessibleView(_ host: NSView, _ id: String) throws -> NSView {
		func find(_ view: NSView) -> NSView? {
			if view.isAccessibilityElement() && view.accessibilityIdentifier() == id { return view }
			for child in view.subviews {
				if let match = find(child) { return match }
			}
			return nil
		}
		return try #require(find(host))
	}

	@Test func accessibilityResolvesLiveControlsAndOwnedChildren() throws {
		try withHost("""
			<g id="list" role="listbox" aria-label="Choices" aria-activedescendant="second" aria-owns="extra extra list">
				<text role="option" id="first" y="12">First</text>
				<text role="option" id="second" y="32">Second</text>
			</g>
			<text id="extra" y="53" aria-owns="list">Other</text>
			<text id="hidden" y="65" aria-hidden="true">Hidden</text>
			<rect id="change" role="button" aria-controls="list missing list hidden" aria-flowto="extra" width="10" height="10"/>
			""") { _, host, _ in
			let list = try accessibleView(host, "list")
			let extra = try accessibleView(host, "extra")
			let change = try accessibleView(host, "change")
			let targets = try #require(change.accessibilityLinkedUIElements() as? [NSView])
			#expect(targets == [list, extra])
			#expect(extra.accessibilityRole()?.rawValue == "AXStaticText")
			#expect(extra.accessibilityLabel() == "Other")
			#expect(extra.accessibilityParent() as? NSView === list)
			#expect(list.accessibilityParent() as? NSView !== extra)
			let items = try #require(list.accessibilityChildren() as? [NSView])
			#expect(items.map { $0.accessibilityIdentifier() } == ["first", "second", "extra"])
			let selected = try #require(list.accessibilitySelectedRows() as? [NSView])
			#expect(selected == [items[1]])
		}
	}

	@Test func accessibilityExposesGridPositionsAndSpans() throws {
		try withHost("""
			<rect id="header" role="columnheader" aria-rowindex="3" aria-rowspan="2" aria-colindex="2"
				aria-colspan="4" aria-sort="descending" width="50" height="50"/>
			""") { _, host, _ in
			let header = try accessibleView(host, "header")
			#expect(header.accessibilityRowIndexRange() == NSRange(location: 2, length: 2))
			#expect(header.accessibilityColumnIndexRange() == NSRange(location: 1, length: 4))
			#expect(header.accessibilitySortDirection() == .descending)
		}
	}

	@Test func accessibilityGridChangesReachTheHostedViews() throws {
		func grid(_ size: Int, _ position: Int, _ span: Int, _ order: String) -> String {
			"""
			<g id="grid" role="grid" aria-rowcount="\(size)" aria-colcount="\(size + 1)">
				<g role="row">
					<rect id="cell" role="columnheader" aria-rowindex="\(position)" aria-colindex="\(position + 1)"
						aria-rowspan="\(span)" aria-colspan="\(span + 1)" aria-sort="\(order)" width="60" height="30"/>
				</g>
			</g>
			"""
		}
		try withHost(grid(5, 1, 1, "ascending")) { _, host, _ in
			let table = try accessibleView(host, "grid")
			let cell = try accessibleView(host, "cell")
			let surface = try #require(table.superview as? SVGInteractionBridge.Surface)
			#expect(table.accessibilityRowCount() == 5)
			#expect(table.accessibilityColumnCount() == 6)
			#expect(cell.accessibilityRowIndexRange() == NSRange(location: 0, length: 1))
			#expect(cell.accessibilityColumnIndexRange() == NSRange(location: 1, length: 2))
			#expect(cell.accessibilitySortDirection() == .ascending)
			surface.update(try scene(grid(9, 3, 2, "descending"))) { _ in }
			#expect(table.accessibilityRowCount() == 9)
			#expect(table.accessibilityColumnCount() == 10)
			#expect(cell.accessibilityRowIndexRange() == NSRange(location: 2, length: 2))
			#expect(cell.accessibilityColumnIndexRange() == NSRange(location: 3, length: 3))
			#expect(cell.accessibilitySortDirection() == .descending)
		}
	}

	@Test func embeddedCodeNeverModifiesTheDrawing() throws {
		let edit = "document.getElementById('target').setAttribute('fill','blue')"
		try withHost("""
			<rect id="target" fill="red" width="100" height="100" onclick="\(edit)" />
			<script>\(edit)</script>
			""") { window, host, requests in
			let target = try #require(host.hitTest(.init(x: 50, y: 50)))
			try mouse(window, target, true, x: 50, y: 50)
			try mouse(window, target, false, x: 50, y: 50)
			let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
			host.cacheDisplay(in: host.bounds, to: bitmap)
			let color = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB))
			#expect(color.redComponent > 0.99 && color.blueComponent < 0.01)
			#expect(requests.urls.isEmpty)
		}
	}
}
#endif
