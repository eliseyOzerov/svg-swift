// Offscreen macOS probe. The host supplies input and records effects only.
// All SVG target selection, state changes and URL requests must come from SwiftSVG.
import Accessibility
import AppKit
import SwiftUI
@testable import SwiftSVG
import UniformTypeIdentifiers

struct Probe: Decodable {
	let id: Int
	let kind, name, a, b: String
	let times: [Double]?
}

func semanticValue(_ document: SVGDocument, id: Int) -> String? {
	switch id {
	case 79: return document.scripts.first?.crossOrigin
	case 171:
		if case .convolveMatrix(_, _, _, _, _, _, _, _, _, let x, let y, _, _) = document.defs.filters["f"]?.primitives.first,
		   let x, x == y { return String(Int(x)) }
	case 203, 339, 341:
		if case .text(let text) = document.elements.first, let run = text.spans.first?.textPath {
			if id == 203 { return String(describing: run.method) }
			if id == 339 { return String(describing: run.side) }
			return String(describing: run.spacing)
		}
	case 288:
		if case .animateMotion(let motion) = document.animations.first { return motion.origin }
	case 375:
		return document.elementIDs.first { $0 == "branch" || $0 == "fallback" }
	default: break
	}
	return nil
}

struct Observation: Codable, Equatable {
	var activation = [String]()
	var outside = [String]()
	var edges = [Int]()
	var taps: Int?
	var tracking: Bool?
	var hover: [String]?
	var delivery = "none"
	var target = "unobserved"
	var before = "unobserved"
	var color = "unobserved"
	var focus = false
	var accessible = [String]()
	var axValue: String?
	var axDetail: String?
	var host: LinkEffect?
	var outsideHost: LinkEffect?
	var cursor: String?
	var cursorOutside: Bool?
	var model = ""
	var raw = ""
}

// Calibrate the complete AppKit hit test and SwiftUI openURL path with
// two real, overlapping controls. These are never overlaid on an SVG.
struct LinkLayers: View {
	let active: Bool
	var body: some View {
		ZStack {
			Link(destination: URL(string: "#back")!) {
				Text("Back").frame(width: 100, height: 100).contentShape(Rectangle())
			}
			Link(destination: URL(string: "#front")!) {
				Text("Front").frame(width: 60, height: 60).contentShape(Rectangle())
			}.allowsHitTesting(active)
		}
	}
}

@MainActor final class Recorder {
	var result = Observation()
	func open(_ url: URL) -> OpenURLAction.Result {
		result.activation.append(url.fragment ?? url.absoluteString)
		return .handled
	}
}

/// Read back native tabs and an in-memory export candidate. The host never
/// reads the XML, follows the URL, opens a window or writes a file.
struct LinkEffect: Codable, Equatable {
	let delivery: String
	let target: String
	let opened: [String]
	let requests: [String]
	let language: String?
	let tabs: [String]
	let selected: Int
	let filename: String?
	let exports: Int
}

@MainActor private final class LinkHost {
	private let tabs = NSTabView()
	private var requests = [SVGLinkRequest]()
	private var exports = [FileWrapper]()

	init() {
		tabs.tabViewType = .noTabsNoBorder
		add("https://svg.invalid/test.svg")
	}

	private func add(_ location: String) {
		let tab = NSTabViewItem()
		tab.view = NSTextField(labelWithString: location)
		tabs.addTabViewItem(tab)
		tabs.selectTabViewItem(tab)
	}

	func handle(_ request: SVGLinkRequest) {
		requests.append(request)
		switch request.action {
		case .navigate:
			(tabs.selectedTabViewItem?.view as? NSTextField)?.stringValue = request.url.absoluteString
		case .newContext:
			add(request.url.absoluteString)
		case .download(let name):
			let file = FileWrapper(regularFileWithContents: Data())
			file.preferredFilename = name
			exports.append(file)
		}
	}

	func read(_ result: Observation) -> LinkEffect {
		LinkEffect(delivery: result.delivery, target: result.target, opened: result.activation,
			requests: requests.map { $0.url.absoluteString }, language: requests.first?.destinationLanguage,
			tabs: tabs.tabViewItems.map { ($0.view as? NSTextField)?.stringValue ?? "" },
			selected: tabs.tabViewItems.firstIndex { $0 === tabs.selectedTabViewItem } ?? -1,
			filename: exports.first?.preferredFilename, exports: exports.count)
	}
}

@MainActor private func linkEffect(_ xml: String, id: Int, point: NSPoint) throws -> LinkEffect {
	// Match the browser's virtual path, resolving it against the same origin.
	let source = xml.replacingOccurrences(of: "href=\"#one\"", with: "href=\"https://svg.invalid/path\"")
	guard source != xml, let doc = SVGParser(languagePreferences: ["en-US", "en"]).parse(source)
	else { throw Failure.parse(id) }
	let host = LinkHost(), recorder = Recorder()
	let view = SVG(doc, options: .init(animationTime: 0.6)).preservingOriginalColors().onSVGLink { host.handle($0) }
	try inspect(view, kind: "link", name: "host", recorder: recorder, point: point)
	return host.read(recorder.result)
}

// A known AppKit accessibility element in the same kind of SwiftUI host.
struct Control: NSViewRepresentable {
	func makeNSView(context: Context) -> NSButton {
		let button = NSButton(title: "Control", target: nil, action: nil)
		button.setAccessibilityLabel("Control")
		return button
	}
	func updateNSView(_ view: NSButton, context: Context) {}
}

struct InitialFocusControl: View {
	let requested: Bool
	@FocusState private var active: Bool
	var body: some View {
		TextField("First", text: .constant(""))
			.focused($active)
			.onAppear { active = requested }
	}
}

struct InputControl: NSViewRepresentable {
	final class Receiver: NSView {
		override var acceptsFirstResponder: Bool { true }
		var downs = 0
		var ups = 0
		var wheels = 0
		var keys = [NSEvent.EventType]()
		var pointer = [NSEvent.EventType]()
		var dragSteps = [String]()
		var downCounts = [Int]()
		var sizes = Set<Int>()
		override func scrollWheel(with event: NSEvent) {
			if event.type == .scrollWheel && event.scrollingDeltaY != 0 { wheels += 1 }
		}
		override func keyDown(with event: NSEvent) { keys.append(event.type) }
		override func keyUp(with event: NSEvent) { keys.append(event.type) }
		override func setFrameSize(_ size: NSSize) {
			super.setFrameSize(size)
			sizes.insert(Int(size.width))
		}
		override func mouseDown(with event: NSEvent) { downs += 1; downCounts.append(event.clickCount) }
		override func mouseUp(with event: NSEvent) { ups += 1 }
		override func mouseMoved(with event: NSEvent) { pointer.append(event.type) }
		override func mouseEntered(with event: NSEvent) { pointer.append(event.type) }
		override func mouseExited(with event: NSEvent) { pointer.append(event.type) }
		override func mouseDragged(with event: NSEvent) { pointer.append(event.type) }
		override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
			guard sender.draggingPasteboard.string(forType: .string) == "local" else { return [] }
			dragSteps.append("entered")
			return .copy
		}
		override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
			dragSteps.append("updated")
			return .copy
		}
		override func draggingExited(_ sender: NSDraggingInfo?) { dragSteps.append("exited") }
		override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
		override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
			dragSteps.append("dropped")
			return true
		}
	}
	let receiver: Receiver
	func makeNSView(context: Context) -> Receiver {
		receiver.registerForDraggedTypes([.string])
		return receiver
	}
	func updateNSView(_ view: Receiver, context: Context) {}
}

// Exercise the destination protocol with a private pasteboard. No operating
// system drag session, global clipboard, drag image or file promise is used.
@MainActor final class LocalDrag: NSObject, @preconcurrency NSDraggingInfo {
	weak var draggingDestinationWindow: NSWindow?
	let draggingLocation = NSPoint(x: 50, y: 50)
	let draggedImageLocation = NSPoint(x: 5, y: 5)
	let draggingPasteboard = NSPasteboard.withUniqueName()
	var draggingSource: Any? { nil }
	var draggedImage: NSImage? { nil }
	let draggingSourceOperationMask: NSDragOperation = .copy
	let draggingSequenceNumber = 1
	var draggingFormation: NSDraggingFormation = .default
	var animatesToDestination = false
	var numberOfValidItemsForDrop = 1
	var springLoadingHighlight: NSSpringLoadingHighlight = .none
	func slideDraggedImage(to screenPoint: NSPoint) {}
	func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?,
		classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
		using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
	func resetSpringLoading() {}

	func exercise(host: NSView, window: NSWindow, name: String) throws -> String {
		defer { draggingPasteboard.releaseGlobally() }
		draggingDestinationWindow = window
		guard draggingPasteboard.setString("local", forType: .string) else { throw Failure.control("local drag") }
		// SwiftUI can register a destination in a child that ignores regular
		// mouse hit tests. Only query real AppKit registrations over the point.
		var candidates = [NSView]()
		func collect(_ view: NSView) {
			guard !view.isHiddenOrHasHiddenAncestor,
				view.bounds.contains(view.convert(draggingLocation, from: nil)) else { return }
			if view.registeredDraggedTypes.contains(where: {
				guard let type = UTType($0.rawValue) else { return false }
				return UTType.utf8PlainText.conforms(to: type)
			}) { candidates.append(view) }
			view.subviews.forEach(collect)
		}
		collect(host)
		guard let view = candidates.first else { return "no drop target" }
		guard candidates.count == 1 else { return "ambiguous drop target" }
		let entered = view.draggingEntered(self)
		if name == "ondragenter" { return "drag entered" }
		if name == "ondragleave" {
			view.draggingExited(self)
			return "drag exited"
		}
		let updated = view.draggingUpdated(self)
		if name == "ondragover" { return "drag updated" }
		guard entered.contains(.copy), updated.contains(.copy), view.prepareForDragOperation(self),
			view.performDragOperation(self) else { return "drop rejected" }
		view.concludeDragOperation(self)
		return "drop"
	}
}

enum Failure: Error {
	case control(String), parse(Int), event, bitmap, unexpectedVisibility
}

@MainActor
private func inspect<V: View>(_ view: V, kind: String, name: String, recorder: Recorder,
							  next: V? = nil, point: NSPoint = .init(x: 50, y: 50)) throws {
	let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 100, height: 100),
						  styleMask: .borderless, backing: .buffered, defer: false)
	window.isReleasedWhenClosed = false
	defer { window.close() }
	let size: CGFloat? = name == "onresize" ? nil : 100
	func mounted(_ content: V) -> some View {
		content.frame(width: size, height: size)
			.environment(\.accessibilityEnabled, kind == "accessibility")
			.environment(\.openURL, OpenURLAction { recorder.open($0) })
	}
	let host = NSHostingView(rootView: mounted(view))
	// Flush scheduled SwiftUI work without sleeping or making a window key.
	// A posted turn is the synchronization point. The timeout only limits stalls.
	func settle() throws {
		for _ in 0..<2 {
			var advanced = false
			RunLoop.current.perform { advanced = true }
			let deadline = Date(timeIntervalSinceNow: 1)
			while !advanced {
				guard Date() < deadline else { throw Failure.control("run loop") }
				_ = RunLoop.current.run(mode: .default, before: Date())
			}
			host.layoutSubtreeIfNeeded()
			window.displayIfNeeded()
		}
	}
	window.contentView = host
	host.layoutSubtreeIfNeeded()
	window.displayIfNeeded()
	if kind == "focus" || kind == "event" || kind == "script" { try settle() }
	let hit = host.hitTest(point)
	recorder.result.target = hit == nil ? "none" : hit === host ? "host" : "descendant"
	guard !window.isVisible, !window.isKeyWindow else { throw Failure.unexpectedVisibility }

	func mouse(_ type: NSEvent.EventType, count: Int = 1, at location: NSPoint? = nil) throws {
		guard let event = NSEvent.mouseEvent(with: type, location: location ?? point, modifierFlags: [],
			timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
			context: nil, eventNumber: 1, clickCount: count, pressure: 1) else { throw Failure.event }
		// Inactive windows suppress window-level delivery. Send the actual
		// event directly to the view returned by AppKit's hit test.
		switch type {
		case .leftMouseDown: hit?.mouseDown(with: event)
		case .leftMouseUp: hit?.mouseUp(with: event)
		case .mouseMoved: hit?.mouseMoved(with: event)
		case .leftMouseDragged: hit?.mouseDragged(with: event)
		default: throw Failure.event
		}
	}
	func click(count: Int = 1) throws {
		if let button = hit as? NSButton {
			recorder.result.delivery = "button press"
			button.performClick(nil)
		} else {
			recorder.result.delivery = hit == nil ? "no hit" : "mouse down/up"
			try mouse(.leftMouseDown, count: count)
			try mouse(.leftMouseUp, count: count)
		}
	}
	func centerColor() throws -> String {
		host.layoutSubtreeIfNeeded()
		guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw Failure.bitmap }
		host.cacheDisplay(in: host.bounds, to: bitmap)
		if next != nil {
			guard let x = (0..<bitmap.pixelsWide).first(where: {
				(bitmap.colorAt(x: $0, y: bitmap.pixelsHigh / 2)?.alphaComponent ?? 0) > 0.5
			}) else { throw Failure.control("Missing animation target") }
			recorder.result.edges.append(Int((CGFloat(x) * host.bounds.width / CGFloat(bitmap.pixelsWide)).rounded()))
		}
		guard let color = bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB)
		else { throw Failure.bitmap }
		if color.alphaComponent < 0.9 { return "transparent" }
		if color.redComponent > 0.9 && color.greenComponent < 0.25 && color.blueComponent < 0.25 { return "red" }
		if color.greenComponent > 0.9 && color.redComponent < 0.25 && color.blueComponent < 0.25 { return "lime" }
		return "other"
	}
	func focusTarget() -> NSView? {
		window.recalculateKeyViewLoop()
		for case let candidate? in [host.nextValidKeyView, hit] {
			guard candidate === host || candidate.isDescendant(of: host),
				candidate.acceptsFirstResponder, window.makeFirstResponder(candidate),
				let responder = window.firstResponder as? NSView,
				responder === host || responder.isDescendant(of: host) else { continue }
			return responder
		}
		return nil
	}
	// Query native accessibility properties, never the source attributes.
	// Keep values separate from the human-readable list of role/label pairs.
	func observedAXValue(_ view: NSView) -> String? {
		func number(_ value: Any?) -> String? { (value as? NSNumber)?.stringValue }
		func attribute(_ key: String) -> Any? {
			let attribute = NSAccessibility.Attribute(rawValue: key)
			guard view.accessibilityAttributeNames().contains(attribute) else { return nil }
			return view.accessibilityAttributeValue(attribute)
		}
		func boolean(_ key: String) -> String? { (attribute(key) as? Bool).map { String($0) } }
		func identifiers(_ value: Any?) -> String? {
			guard let items = value as? [NSView], !items.isEmpty else { return nil }
			var ids = [String]()
			for item in items {
				let id = item.accessibilityIdentifier()
				guard item !== view, item.window === window, item.isAccessibilityElement(), !id.isEmpty else { return nil }
				ids.append(id)
			}
			return ids.joined(separator: " ")
		}
		// Read the visible system control. Neither the XML nor the parser's
		// dictionary is a substitute for delivered accessibility content.
		func detail(_ label: String) -> AXCustomContent? {
			guard let provider = view as? AXCustomContentProvider,
				  let contents = provider.accessibilityCustomContent else { return nil }
			let matches = contents.filter { $0.label == label }
			guard matches.count == 1 else { return nil }
			recorder.result.axDetail = matches[0].label + " = " + matches[0].value
			return matches[0]
		}
		switch name {
		case "aria-autocomplete":
			guard let mode = detail("Autocomplete") else { return nil }
			switch mode.value {
			case "Off" where mode.importance == .default: return "none"
			case "Inline" where mode.importance == .high: return "inline"
			case "List" where mode.importance == .high: return "list"
			case "Inline and list" where mode.importance == .high: return "both"
			default: return nil
			}
		case "hreflang": return detail("Destination language")?.value
		case "aria-labelledby", "aria-label", "xlink:title": return view.accessibilityLabel()
		case "aria-controls", "aria-flowto": return identifiers(view.accessibilityLinkedUIElements())
		case "aria-activedescendant": return identifiers(view.accessibilitySelectedRows())
		case "aria-details": return identifiers(attribute("AXDetailsElements"))
		case "aria-errormessage": return identifiers(attribute("AXErrorMessageElements"))
		case "aria-owns":
			guard let owned = attribute("AXOwns") as? [NSView], let children = view.accessibilityChildren() as? [NSView],
				owned.allSatisfy({ children.contains($0) && $0.accessibilityParent() as? NSView === view }) else { return nil }
			return identifiers(owned)
		case "aria-atomic": return boolean("AXARIAAtomic")
		case "aria-busy": return boolean("AXElementBusy")
		case "aria-grabbed": return boolean("AXGrabbed")
		case "aria-multiselectable": return boolean("AXIsMultiSelectable")
		case "aria-current": return attribute("AXARIACurrent") as? String
		case "aria-dropeffect": return (attribute("AXDropEffects") as? [String])?.joined(separator: " ")
		case "aria-live": return attribute("AXARIALive") as? String
		case "aria-relevant": return attribute("AXARIARelevant") as? String
		case "aria-invalid": return attribute("AXInvalid") as? String
		case "aria-keyshortcuts": return attribute("AXKeyShortcutsValue") as? String
		case "aria-haspopup": return (attribute("AXPopupValue") as? String) ?? "false"
		case "aria-setsize": return number(attribute("AXARIASetSize"))
		case "aria-posinset": return number(attribute("AXARIAPosInSet"))
		case "aria-rowcount": return number(attribute("AXARIARowCount"))
		case "aria-colcount": return number(attribute("AXARIAColumnCount"))
		case "aria-rowindex": return number(attribute("AXARIARowIndex"))
		case "aria-colindex": return number(attribute("AXARIAColumnIndex"))
		case "aria-rowspan": return String(view.accessibilityRowIndexRange().length)
		case "aria-colspan": return String(view.accessibilityColumnIndexRange().length)
		case "aria-sort":
			switch view.accessibilitySortDirection() {
			case .ascending: return "ascending"
			case .descending: return "descending"
			default: return nil
			}
		case "aria-describedby": return view.accessibilityHelp()
		case "aria-checked", "aria-pressed":
			guard let state = view.accessibilityValue() as? NSNumber else { return nil }
			return state.intValue == 2 ? "mixed" : String(state.boolValue)
		case "aria-disabled": return String(!view.isAccessibilityEnabled())
		case "aria-expanded": return String(view.isAccessibilityExpanded())
		case "aria-level", "aria-valuenow": return number(view.accessibilityValue())
		case "aria-modal": return String(view.isAccessibilityModal())
		case "aria-multiline":
			switch view.accessibilityRole()?.rawValue {
			case "AXTextArea": return "true"
			case "AXTextField": return "false"
			default: return nil
			}
		case "aria-orientation":
			switch view.accessibilityOrientation() {
			case .vertical: return "vertical"
			case .horizontal: return "horizontal"
			default: return nil
			}
		case "aria-placeholder": return view.accessibilityPlaceholderValue()
		case "aria-readonly":
			// Core-AAM maps this property to the writability of AXValue.
			// Query the AppKit setter and try a real local write. A label,
			// raw attribute, or an advertised setter alone proves nothing.
			guard view.accessibilityRole()?.rawValue == "AXTextField" else { return nil }
			let allowed = view.isAccessibilitySelectorAllowed(#selector(NSView.setAccessibilityValue(_:)))
			let before = view.accessibilityValue() as? String
			let attempt = before == "edited" ? "changed" : "edited"
			view.setAccessibilityValue(attempt)
			let after = view.accessibilityValue() as? String
			guard allowed ? after == attempt : after == before else { return nil }
			recorder.result.delivery = allowed ? "AXValue write read back" : "AXValue write refused"
			return String(!allowed)
		case "aria-required": return String(view.isAccessibilityRequired())
		case "aria-roledescription": return view.accessibilityRoleDescription()
		case "aria-selected": return String(view.isAccessibilitySelected())
		case "aria-valuemin": return number(view.accessibilityMinValue())
		case "aria-valuemax": return number(view.accessibilityMaxValue())
		case "aria-valuetext": return view.accessibilityValueDescription()
		default: return nil
		}
	}
	func readAX() -> [String] {
		var seen = Set<ObjectIdentifier>()
		var items = Set<String>()
		func visit(_ element: AnyObject) {
			guard seen.insert(ObjectIdentifier(element)).inserted else { return }
			// SwiftUI nodes adopt NSAccessibilityElementProtocol, but do
			// not necessarily implement the entire NSAccessibilityProtocol.
			if element is NSAccessibilityElementProtocol {
				let role = element.accessibilityRole?()?.rawValue ?? ""
				let labels = [element.accessibilityLabel?(), element.accessibilityTitle?()]
				let label = labels.compactMap { $0 }.first { !$0.isEmpty } ?? ""
				if element.isAccessibilityElement?() == true,
				   !["", "AXUnknown", "AXGroup"].contains(role) || !label.isEmpty {
					items.insert(role + " " + label)
					if let view = element as? NSView,
					   (name != "hreflang" && view.accessibilityIdentifier() == "target") ||
						(["xlink:title", "hreflang"].contains(name) && role == "AXLink") {
						recorder.result.axValue = observedAXValue(view)
					}
				}
				for child in element.accessibilityChildren?() ?? [] { visit(child as AnyObject) }
			}
			if let view = element as? NSView { view.subviews.forEach { visit($0) } }
		}
		visit(host)
		return items.sorted()
	}
	switch kind {
	case "link", "hit":
		if name == "xlink:title" || name == "hreflang" { recorder.result.accessible = readAX() }
		try click()
	case "view":
		recorder.result.before = try centerColor()
		try click()
		try settle()
		recorder.result.color = try centerColor()
	case "accessibility":
		recorder.result.delivery = "AppKit accessibility tree"
		recorder.result.accessible = readAX()
	case "focus":
		if name == "tabindex" {
			window.recalculateKeyViewLoop()
			if let next = host.nextValidKeyView { window.makeFirstResponder(next) }
		}
		recorder.result.delivery = name == "tabindex" ? "key view loop" : "initial responder"
		if let responder = window.firstResponder as? NSView {
			recorder.result.focus = responder === host || responder.isDescendant(of: host)
		}
	case "cursor":
		// The hosting view's mouse target is the child control. Cursor
		// rectangles belong to the surface that contains the controls.
		var parent = hit
		while let view = parent, !(view is SVGInteractionBridge.Surface) { parent = view.superview }
		if let surface = parent as? SVGInteractionBridge.Surface {
			surface.discardCursorRects()
			surface.resetCursorRects()
			let middle = surface.convert(point, from: host)
			let edge = surface.convert(NSPoint(x: 4, y: 4), from: host)
			let registrations = surface.registeredCursors
			recorder.result.cursorOutside = registrations.contains { $0.rect.contains(edge) }
			if let cursor = registrations.last(where: { $0.rect.contains(middle) })?.cursor {
				if cursor == .pointingHand { recorder.result.cursor = "pointer" }
				else if cursor == .arrow { recorder.result.cursor = "default" }
				else { recorder.result.cursor = "other" }
				recorder.result.delivery = "AppKit cursor rectangle registered"
			}
		}
	case "event", "script":
		recorder.result.before = try centerColor()
		if ["onmouseenter", "onmouseleave", "onmouseover", "onmouseout", "onmousemove"].contains(name) {
			host.updateTrackingAreas()
			recorder.result.tracking = !host.trackingAreas.isEmpty
		}
		switch name {
		case "onclick": try click()
		case "ondblclick":
			for count in 1...2 {
				try mouse(.leftMouseDown, count: count)
				try mouse(.leftMouseUp, count: count)
			}
			recorder.result.delivery = hit == nil ? "no hit" : "double click"
		case "onmousedown", "onmouseup", "onmousemove":
			try mouse(name == "onmousemove" ? .mouseMoved : name == "onmousedown" ? .leftMouseDown : .leftMouseUp)
			recorder.result.delivery = hit == nil ? "no hit" :
				(name == "onmousemove" ? "mouseMoved" : name == "onmousedown" ? "leftMouseDown" : "leftMouseUp")
		case "onmouseenter", "onmouseleave", "onmouseover", "onmouseout":
			let entering = name == "onmouseenter" || name == "onmouseover"
			for type in entering ? [NSEvent.EventType.mouseEntered] : [.mouseEntered, .mouseExited] {
				guard let event = NSEvent.enterExitEvent(with: type, location: point,
					modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
					context: nil, eventNumber: 1, trackingNumber: 1, userData: nil)
				else { throw Failure.event }
				if type == .mouseEntered { hit?.mouseEntered(with: event) } else { hit?.mouseExited(with: event) }
				try settle()
			}
			recorder.result.delivery = hit == nil ? "no hit" : (entering ? "mouseEntered" : "mouseExited")
		case "onkeydown", "onkeyup", "onkeypress":
			guard let event = NSEvent.keyEvent(with: name == "onkeyup" ? .keyUp : .keyDown, location: point,
				modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
				context: nil, characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7)
			else { throw Failure.event }
			if let responder = focusTarget() {
				if name == "onkeyup" { responder.keyUp(with: event) } else { responder.keyDown(with: event) }
				recorder.result.delivery = name == "onkeyup" ? "keyUp" : "keyDown"
			} else { recorder.result.delivery = "no keyboard target" }
		case "onfocus":
			recorder.result.delivery = focusTarget() == nil ? "no focus target" : "focus"
		case "onwheel":
			// A process-local event. Never post input to the user's session.
			guard let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
				wheelCount: 1, wheel1: -20, wheel2: 0, wheel3: 0),
				let event = NSEvent(cgEvent: wheel) else { throw Failure.event }
			hit?.scrollWheel(with: event)
			recorder.result.delivery = hit == nil ? "no hit" : "scroll wheel"
		case "ondragenter", "ondragleave", "ondragover", "ondrop":
			recorder.result.delivery = try LocalDrag().exercise(host: host, window: window, name: name)
		case "ondrag", "ondragstart", "ondragend":
			let end = NSPoint(x: 5, y: 5)
			try mouse(.leftMouseDown)
			try mouse(.leftMouseDragged, at: end)
			try mouse(.leftMouseUp, at: end)
			// A mouse gesture alone cannot establish OS drag session callbacks.
			recorder.result.delivery = hit == nil ? "no hit" : "drag gesture only"
		case "onresize":
			window.setContentSize(NSSize(width: 120, height: 120))
			host.layoutSubtreeIfNeeded()
			guard host.bounds.size == NSSize(width: 120, height: 120) else { throw Failure.control("resize") }
			recorder.result.delivery = "resize"
		case "onbegin", "onrepeat", "onend":
			guard let next else { throw Failure.control("Missing animation times") }
			host.rootView = mounted(next)
			host.layoutSubtreeIfNeeded()
			recorder.result.delivery = "animation clock"
		case "onload", "<script>": recorder.result.delivery = "document mounted"
		default:
			// A media, lifecycle or DOM-only event has no dispatch entry point.
			// Do not inject a substitute handler or call into the browser.
			recorder.result.delivery = "unsupported input"
		}
		if recorder.result.delivery != "unsupported input" { try settle() }
		recorder.result.color = try centerColor()
	default: throw Failure.control(kind)
	}
	guard !window.isVisible, !window.isKeyWindow else { throw Failure.unexpectedVisibility }
}

@main struct Native {
	@MainActor static func main() {
		do { try run() }
		catch { print("Native probe failed:", error); exit(2) }
	}

	@MainActor static func run() throws {
		NSApplication.shared.setActivationPolicy(.prohibited)
		NSApplication.shared.finishLaunching()
		let args = CommandLine.arguments
		let probes = try JSONDecoder().decode([Probe].self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
		var results = [String: [Observation]]()
		let receiver = InputControl.Receiver()
		try inspect(InputControl(receiver: receiver), kind: "hit", name: "input", recorder: Recorder())
		guard receiver.downs == 1, receiver.ups == 1 else {
			print("Control events", receiver.downs, receiver.ups)
			throw Failure.control("click delivery")
		}
		let tab = Recorder()
		try inspect(TextField("Name", text: .constant("")), kind: "focus", name: "tabindex", recorder: tab)
		guard tab.result.focus else { throw Failure.control("Tab focus") }
		for name in ["onkeydown", "onkeyup", "onfocus", "onwheel", "onresize",
					 "onmousemove", "onmouseenter", "onmouseleave", "ondblclick",
					 "ondrag", "ondrop", "ondragleave"] {
			let input = InputControl.Receiver()
			let record = Recorder()
			try inspect(InputControl(receiver: input), kind: "event", name: name, recorder: record)
			switch name {
			case "onkeydown" where input.keys == [.keyDown],
				 "onkeyup" where input.keys == [.keyUp],
				 "onfocus" where record.result.delivery == "focus",
				 "onwheel" where input.wheels == 1,
				 "onresize" where input.sizes.isSuperset(of: [100, 120]),
				 "onmousemove" where input.pointer == [.mouseMoved],
				 "onmouseenter" where input.pointer == [.mouseEntered],
				 "onmouseleave" where input.pointer == [.mouseEntered, .mouseExited],
				 "ondblclick" where input.downCounts == [1,2] && input.ups == 2,
				 "ondrag" where input.pointer == [.leftMouseDragged] && input.downs == 1 && input.ups == 1,
				 "ondrop" where input.dragSteps == ["entered", "updated", "dropped"],
				 "ondragleave" where input.dragSteps == ["entered", "exited"]: break
			default: throw Failure.control(name)
			}
			results["inputControls", default: []].append(record.result)
		}
		let control = Recorder()
		try inspect(Link(destination: URL(string: "#control")!) {
			Text("Go").frame(width: 100, height: 100).contentShape(Rectangle())
		}, kind: "link", name: "link", recorder: control)
		guard control.result.activation == ["control"] else { throw Failure.control("SwiftUI Link") }
		let ax = Recorder()
		try inspect(Control(), kind: "accessibility", name: "role", recorder: ax)
		guard ax.result.accessible.contains(where: { $0.contains("Control") }) else { throw Failure.control("AX") }
		let green = Recorder()
		try inspect(SwiftUI.Color(.sRGB, red: 0, green: 1, blue: 0), kind: "script", name: "<script>", recorder: green)
		results["controls"] = [control.result, ax.result, green.result, tab.result]
		// Verify SwiftUI's own accessibility, autofocus and drop paths in
		// addition to the AppKit bridge. Never attach a control to an SVG.
		let surface = Canvas { context, size in
			context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.red))
		}
		for label in ["First", "Second"] {
			let record = Recorder()
			let button = surface.accessibilityElement(children: .ignore)
				.accessibilityLabel(Text(label)).accessibilityAddTraits(.isButton)
			try inspect(button, kind: "accessibility", name: "aria-label", recorder: record)
			guard record.result.accessible == ["AXButton " + label] else { throw Failure.control("SwiftUI label") }
			results["axControls", default: []].append(record.result)
		}
		let check = Recorder()
		try inspect(Toggle("Target", isOn: .constant(false)).toggleStyle(.checkbox),
					kind: "accessibility", name: "role", recorder: check)
		guard check.result.accessible.contains("AXCheckBox Target") else { throw Failure.control("SwiftUI role") }
		let plain = Recorder()
		try inspect(surface, kind: "accessibility", name: "role", recorder: plain)
		guard plain.result.accessible.isEmpty else { throw Failure.control("unlabeled surface") }
		results["axControls", default: []] += [check.result, plain.result]

		for requested in [false, true] {
			let initial = Recorder()
			try inspect(InitialFocusControl(requested: requested), kind: "focus", name: "autofocus", recorder: initial)
			guard initial.result.focus == requested else { throw Failure.control("SwiftUI initial focus") }
			results["focusControls", default: []].append(initial.result)
		}
		let dropped = Recorder()
		var count = 0
		let destination = surface.onDrop(of: [UTType.utf8PlainText], isTargeted: nil) { providers in
			guard providers.count == 1, providers[0].hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier)
				else { return false }
			count += 1
			return true
		}
		try inspect(destination, kind: "event", name: "ondrop", recorder: dropped)
		guard count == 1, dropped.result.delivery == "drop" else { throw Failure.control("SwiftUI drop") }
		let empty = Recorder()
		try inspect(surface, kind: "event", name: "ondrop", recorder: empty)
		guard empty.result.delivery == "no drop target" else { throw Failure.control("empty destination") }
		results["dropControls"] = [dropped.result, empty.result]
		for active in [false, true] {
			let layers = LinkLayers(active: active)
			let center = Recorder()
			let edge = Recorder()
			try inspect(layers, kind: "hit", name: "layers", recorder: center)
			try inspect(layers, kind: "hit", name: "layers", recorder: edge, point: NSPoint(x: 5, y: 5))
			guard center.result.activation == [active ? "front" : "back"],
				edge.result.activation == ["back"] else { throw Failure.control("SwiftUI hit selection") }
			center.result.outside = edge.result.activation
			results["hitControls",default: []].append(center.result)
		}
		// Inactive windows can suppress SwiftUI gesture recognition. A
		// mouseDown/up receipt alone must not certify tap recognition.
		for taps in 1...2 {
			let gesture = Recorder()
			gesture.result.taps = 0
			let target = surface.contentShape(Rectangle()).onTapGesture(count: taps) { gesture.result.taps? += 1 }
			try inspect(target, kind: "event", name: taps == 1 ? "onclick" : "ondblclick", recorder: gesture)
			results["tapControl", default: []].append(gesture.result)
		}
		for name in ["onmouseenter", "onmouseleave", "onmousemove"] {
			let record = Recorder()
			record.result.hover = []
			let target = surface.contentShape(Rectangle()).onHover { inside in
				record.result.hover?.append(inside ? "enter" : "leave")
			}.onContinuousHover { phase in
				if case .active = phase { record.result.hover?.append("move") }
			}
			try inspect(target, kind: "event", name: name, recorder: record)
			guard record.result.tracking == true else { throw Failure.control("SwiftUI pointer tracking") }
			results["hoverControls", default: []].append(record.result)
		}

		for p in probes {
			results[String(p.id)] = try [p.a, p.b].map { xml in
				try autoreleasepool {
					guard let doc = SVGParser(languagePreferences: ["en-US", "en"]).parse(xml) else { throw Failure.parse(p.id) }
					let recorder = Recorder()
					if p.kind == "event" {
						if case .animate(let animation) = doc.animations.first {
							recorder.result.raw = animation.unknownAttributes[p.name] ?? ""
						} else if case .rect(let element) = doc.element(id: "target") {
							recorder.result.raw = doc.unknownAttributes[p.name] ?? element.unknownAttributes[p.name] ?? ""
						}
					}
					if p.kind == "view", let box = doc.defs.views["detail"]?.viewBox {
						recorder.result.model = "viewBox \(box.x) \(box.y) \(box.width) \(box.height)"
					}
					if p.kind == "semantic" || p.kind == "model" {
						let typed = semanticValue(doc, id: p.id)
						switch doc.elements.first {
						case .text(let element): recorder.result.raw = element.unknownAttributes[p.name] ?? ""
						case .path(let element): recorder.result.raw = element.unknownAttributes[p.name] ?? ""
						case .svg(let element): recorder.result.raw = element.unknownAttributes[p.name] ?? ""
						default: break
						}
						recorder.result.model = typed ?? "no typed observation"
						recorder.result.delivery = "public model"
						return recorder.result
					}
					@MainActor func frame(_ time: Double) -> SVG {
						SVG(doc, options: .init(animationTime: time)).preservingOriginalColors()
					}
					let view = frame(p.times?.first ?? 0.6)
					try inspect(view, kind: p.kind, name: p.name, recorder: recorder, next: p.times?.last.map(frame))
					if p.kind == "hit" || p.kind == "link" {
						let edge = Recorder()
						try inspect(view, kind: p.kind, name: p.name, recorder: edge, point: NSPoint(x: 5, y: 5))
						recorder.result.outside = edge.result.activation
						if p.kind == "link", ["download", "target", "hreflang", "ping", "referrerpolicy", "rel"].contains(p.name) {
							recorder.result.host = try linkEffect(xml, id: p.id, point: NSPoint(x: 50, y: 50))
							recorder.result.outsideHost = try linkEffect(xml, id: p.id, point: NSPoint(x: 5, y: 5))
						}
					}
					return recorder.result
				}
			}
		}
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
		try encoder.encode(results).write(to: URL(fileURLWithPath: args[2]))
	}
}
