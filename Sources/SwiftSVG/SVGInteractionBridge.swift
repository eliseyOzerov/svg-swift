import Accessibility
import SwiftUI

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit

/// Transparent controls preserve the Canvas painting order. They do not
/// synthesize global input, fetch resources or evaluate event attributes.
struct SVGInteractionBridge: NSViewRepresentable {
	let scene: SVGInteractionScene
	var input: (SVGNativeInput) -> Void = { _ in }
	let activate: (SVGLinkRequest) -> Void

	func makeNSView(context: Context) -> Surface { Surface() }

	func updateNSView(_ view: Surface, context: Context) {
		view.input = input
		view.update(scene.respectingHost(isEnabled: context.environment.isEnabled), activate: activate)
	}

	final class Surface: NSView {
		var scene = SVGInteractionScene(viewport: .zero)
		private(set) var actions: [Action] = []
		private(set) var tree = SVGAccessibility([])
		private var activate: ((SVGLinkRequest) -> Void)?
		var input: ((SVGNativeInput) -> Void)?
		private var hovered: Int?
		private var didFocus = false
		override var isFlipped: Bool { true }

		func update(_ scene: SVGInteractionScene, activate: @escaping (SVGLinkRequest) -> Void) {
			self.activate = activate
			let sameTargets = self.scene.nodes.count == scene.nodes.count && zip(self.scene.nodes, scene.nodes).allSatisfy {
				$0.id == $1.id && $0.parent == $1.parent
			}
			self.scene = scene
			tree = SVGAccessibility(scene.nodes)
			if !sameTargets {
				hovered = nil
				didFocus = false
				for action in actions { action.removeFromSuperview() }
				actions = scene.nodes.indices.map { index in
					let action = Action()
					action.index = index
					addSubview(action)
					return action
				}
			}
			for (i, node) in scene.nodes.enumerated() {
				let action = actions[i]
				action.frame = node.frame.isNull ? .zero : node.frame
				if action.nextKeyView?.superview === self { action.nextKeyView = nil }
				action.apply(node)
				if node.disabled { action.cancelPress() }
			}
			setAccessibilityElement(false)
			for (i, item) in tree.items.enumerated() {
				actions[i].setAccessibilityParent(item.parent.map { actions[$0] } ?? self as NSView)
				actions[i].setAccessibilityChildren(item.children.map { actions[$0] })
			}
			setAccessibilityChildren(tree.roots.map { actions[$0] })
			let keyboard = actions.filter { $0.canBecomeKeyView }.sorted {
				let left = $0.order, right = $1.order
				return left == right ? $0.index < $1.index : left < right
			}
			for (current, next) in zip(keyboard, keyboard.dropFirst()) { current.nextKeyView = next }
			// A reused AppKit view keeps first responder status even
			// when its SVG element stops accepting keyboard input.
			if let window, let target = window.firstResponder as? Action,
			   target.superview === self, !target.acceptsFirstResponder {
				window.makeFirstResponder(nil)
			}
			updateCursorTracking()
			window?.invalidateCursorRects(for: self)
			requestInitialFocus()
		}

		override func viewDidMoveToWindow() {
			super.viewDidMoveToWindow()
			requestInitialFocus()
		}

		private func requestInitialFocus() {
			guard !didFocus, window != nil,
				let index = scene.nodes.indices.first(where: {
					scene.nodes[$0].attributes["autofocus"] != nil && actions[$0].acceptsFirstResponder
				}) else { return }
			didFocus = true
			// Never order or activate a window, or replace a user's active editor.
			guard let window, window.firstResponder == nil || window.firstResponder === window else { return }
			if !window.makeFirstResponder(actions[index]) { didFocus = false }
		}

		override func hitTest(_ point: NSPoint) -> NSView? {
			guard !isHidden, let index = scene.index(at: convert(point, from: superview)),
				  scene.nodes[index].receivesInput || scene.link(at: index) != nil else { return nil }
			return actions[index]
		}

		func focus(_ index: Int) {
			var current: Int? = index
			while let i = current, actions.indices.contains(i) {
				if actions[i].acceptsFirstResponder {
					window?.makeFirstResponder(actions[i])
					return
				}
				current = scene.nodes[i].parent
			}
		}

		@discardableResult
		func send(_ kind: SVGEvent.Kind, at index: Int, point: CGPoint? = nil,
				  key: String? = nil, delta: CGSize? = nil) -> Bool {
			guard !isHiddenOrHasHiddenAncestor, let input,
				  let event = scene.input(kind, at: index, location: point, key: key, delta: delta) else { return false }
			input(event)
			return true
		}

		func press(_ index: Int, point: CGPoint? = nil) -> Bool {
			guard !isHiddenOrHasHiddenAncestor else { return false }
			let request = scene.activationRequest(at: index)
			let handled = send(.click, at: index, point: point)
			guard let activate, let request, scene.activationRequest(at: index) == request else { return handled }
			activate(request)
			return true
		}

		// Record only rectangles actually submitted to AppKit. A hidden
		// host can inspect them without moving the system pointer.
		private(set) var registeredCursors: [(rect: NSRect, cursor: NSCursor)] = []

		override func addCursorRect(_ rect: NSRect, cursor: NSCursor) {
			super.addCursorRect(rect, cursor: cursor)
			registeredCursors.append((rect, cursor))
		}

		override func discardCursorRects() {
			super.discardCursorRects()
			registeredCursors.removeAll(keepingCapacity: true)
		}

		// AppKit cursor rectangles are a perfect fit for a single
		// axis-aligned fill. Holes, overlaps, strokes, and clip paths
		// need the same point test used for actual mouse input.
		private var simpleCursorRect: (CGRect, NSCursor)? {
			guard scene.regions.count == 1, let region = scene.regions.first, let i = region.node,
				  region.clips.isEmpty, region.inverse.b == 0, region.inverse.c == 0,
				  region.attributes.stroke == .none, region.path.isRect(nil) else { return nil }
			let rect = scene.nodes[i].frame
			guard !rect.isEmpty, let cursor = cursor(at: .init(x: rect.midX, y: rect.midY)) else { return nil }
			return (rect, cursor)
		}

		func cursor(at point: CGPoint) -> NSCursor? {
			guard let i = scene.index(at: point) else { return nil }
			switch scene.nodes[i].attributes["cursor"] {
			case "pointer": return .pointingHand
			case "default": return .arrow
			case "text": return .iBeam
			case "crosshair": return .crosshair
			case "grab": return .openHand
			case "grabbing": return .closedHand
			default: return scene.activationURL(at: i) == nil ? nil : .pointingHand
			}
		}

		private var cursorTracking: NSTrackingArea?

		private func updateCursorTracking() {
			let hasPointerEvents = scene.nodes.contains { !$0.eventKinds.isDisjoint(with: [.pointerMove, .pointerEnter, .pointerLeave]) }
			let required = hasPointerEvents || (simpleCursorRect == nil && scene.nodes.contains { $0.attributes["cursor"] != nil || $0.url != nil })
			if !hasPointerEvents { hovered = nil }
			if required && cursorTracking == nil {
				let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate],
					owner: self, userInfo: nil)
				addTrackingArea(area)
				cursorTracking = area
			} else if !required, let area = cursorTracking {
				removeTrackingArea(area)
				cursorTracking = nil
			}
		}

		override func cursorUpdate(with event: NSEvent) {
			guard cursorTracking != nil, window?.isKeyWindow == true else { return }
			let point = convert(event.locationInWindow, from: nil)
			(cursor(at: point) ?? .arrow).set()
		}

		private func updateHover(at point: CGPoint, exited: Bool = false) {
			let next = exited ? nil : scene.index(at: point)
			guard hovered != next else { return }
			if let hovered { send(.pointerLeave, at: hovered, point: point) }
			hovered = next
			if let next { send(.pointerEnter, at: next, point: point) }
		}

		override func mouseEntered(with event: NSEvent) {
			updateHover(at: convert(event.locationInWindow, from: nil))
		}

		override func mouseExited(with event: NSEvent) {
			updateHover(at: convert(event.locationInWindow, from: nil), exited: true)
		}

		override func mouseMoved(with event: NSEvent) {
			guard cursorTracking != nil else { super.mouseMoved(with: event); return }
			cursorUpdate(with: event)
			let point = convert(event.locationInWindow, from: nil)
			updateHover(at: point)
			if let hovered { send(.pointerMove, at: hovered, point: point) }
		}

		override func resetCursorRects() {
			super.resetCursorRects()
			registeredCursors.removeAll(keepingCapacity: true)
			if let (rect, cursor) = simpleCursorRect { addCursorRect(rect, cursor: cursor) }
		}
	}

	final class Action: NSView, @preconcurrency AXCustomContentProvider {
		var accessibilityCustomContent: [AXCustomContent]! = []
		var index = 0
		private var surface: Surface? { superview as? Surface }
		private var pressed = false
		private var dragging = false
		private var pressedRequest: SVGLinkRequest?
		private var tabIndex: Int?
		var order: Int { tabIndex.flatMap { $0 > 0 ? $0 : nil } ?? Int.max }
		override var acceptsFirstResponder: Bool { tabIndex != nil && !frame.isEmpty }
		override var canBecomeKeyView: Bool { acceptsFirstResponder && (tabIndex ?? -1) >= 0 }

		func cancelPress() {
			pressed = false
			pressedRequest = nil
			dragging = false
		}

		override func mouseDown(with event: NSEvent) {
			cancelPress()
			guard let surface else { return }
			let point = surface.convert(event.locationInWindow, from: nil)
			guard surface.scene.index(at: point) == index, !surface.scene.nodes[index].disabled else { return }
			pressed = true
			pressedRequest = surface.scene.activationRequest(at: index)
			surface.send(.pointerDown, at: index, point: point)
			surface.focus(index)
		}

		override func mouseDragged(with event: NSEvent) {
			guard pressed, let surface else { return }
			let point = surface.convert(event.locationInWindow, from: nil)
			surface.send(.pointerMove, at: index, point: point)
			if !dragging {
				dragging = true
				surface.send(.dragStart, at: index, point: point)
			}
			surface.send(.drag, at: index, point: point)
		}

		override func mouseUp(with event: NSEvent) {
			guard pressed, let surface else { return }
			let destination = pressedRequest, didDrag = dragging
			cancelPress()
			let point = surface.convert(event.locationInWindow, from: nil)
			surface.send(.pointerUp, at: index, point: point)
			if didDrag { surface.send(.dragEnd, at: index, point: point) }
			guard destination == surface.scene.activationRequest(at: index),
				  let target = surface.scene.activationTarget(index, at: point) else { return }
			_ = surface.press(target, point: point)
			if event.clickCount == 2 { surface.send(.doubleClick, at: target, point: point) }
		}

		override func cancelOperation(_ sender: Any?) {
			guard pressed else { super.cancelOperation(sender); return }
			cancelPress()
			surface?.send(.pointerCancel, at: index)
		}

		override func scrollWheel(with event: NSEvent) {
			if let surface {
				surface.send(.wheel, at: index, point: surface.convert(event.locationInWindow, from: nil),
							 delta: CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
			}
			// Observation must not block an enclosing scroll view.
			super.scrollWheel(with: event)
		}

		override func becomeFirstResponder() -> Bool {
			guard super.becomeFirstResponder() else { return false }
			surface?.send(.focus, at: index)
			return true
		}

		override func resignFirstResponder() -> Bool {
			guard super.resignFirstResponder() else { return false }
			surface?.send(.blur, at: index)
			return true
		}

		override func keyDown(with event: NSEvent) {
			let handled = surface?.send(.keyDown, at: index, key: event.characters) ?? false
			if event.keyCode == 36 || event.keyCode == 76 {
				if surface?.press(index) == true { return }
			}
			if event.keyCode == 48 {
				if event.modifierFlags.contains(.shift) { window?.selectPreviousKeyView(self) }
				else { window?.selectNextKeyView(self) }
				return
			}
			if !handled { super.keyDown(with: event) }
		}

		override func keyUp(with event: NSEvent) {
			if surface?.send(.keyUp, at: index, key: event.characters) != true { super.keyUp(with: event) }
		}

		override func accessibilityPerformPress() -> Bool {
			guard isAccessibilityElement(), isAccessibilityEnabled() else { return false }
			return surface?.press(index) ?? false
		}

		// Read-only applies to AXValue, independently of whether a
		// target can be focused. Only an explicitly writable textbox
		// accepts a local value. A write never evaluates SVG handlers.
		private var writableText: Bool?
		private var fieldLabel: String?

		override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
			if selector == #selector(NSView.setAccessibilityValue(_:)), let writableText { return writableText }
			return super.isAccessibilitySelectorAllowed(selector)
		}

		override func setAccessibilityValue(_ value: Any?) {
			guard let writableText else { super.setAccessibilityValue(value); return }
			guard writableText, let string = value as? String else { return }
			guard (accessibilityValue() as? String) != string else { return }
			super.setAccessibilityValue(string)
			NSAccessibility.post(element: self, notification: .valueChanged)
		}

		private nonisolated let properties = SVGAccessibilityProperties()
		private var relations: SVGAccessibility.Item? {
			guard let surface, surface.tree.items.indices.contains(index) else { return nil }
			return surface.tree.items[index]
		}

		private func targets(_ indices: [Int]?) -> [NSView]? {
			guard let indices, !indices.isEmpty, let surface else { return nil }
			return indices.compactMap { surface.actions.indices.contains($0) ? surface.actions[$0] : nil }
		}

		override func accessibilityLinkedUIElements() -> [Any]? { targets(relations?.linked) }
		override func accessibilitySelectedRows() -> [Any]? { targets(relations?.active.map { [$0] }) }

		// AppKit only exposes these Core-AAM attributes through the
		// informal protocol. Keep all common properties on the typed API.
		@available(macOS, deprecated: 10.10)
		override func accessibilityAttributeNames() -> [NSAccessibility.Attribute] {
			var names = super.accessibilityAttributeNames()
			for name in properties.keys {
				let attribute = NSAccessibility.Attribute(rawValue: name)
				if !names.contains(attribute) { names.append(attribute) }
			}
			return names
		}

		@available(macOS, deprecated: 10.10)
		override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
			properties.value(attribute.rawValue) ?? super.accessibilityAttributeValue(attribute)
		}

		func apply(_ node: SVGInteractionScene.Node) {
			let attributes = node.attributes
			let enabled = !node.disabled
			// A pressed control may be reused across frames and document
			// edits. Losing or changing its destination cancels the gesture.
			if pressed, pressedRequest != surface?.scene.activationRequest(at: index) { cancelPress() }
			tabIndex = enabled ? node.tabIndex : nil
			if node.role == "textbox" {
				let editable = enabled && node.isAccessible && attributes["aria-readonly"] == "false"
				if writableText == nil || fieldLabel != node.label || !node.isAccessible {
					super.setAccessibilityValue("")
				}
				writableText = editable
				fieldLabel = node.label
			} else {
				if writableText != nil { super.setAccessibilityValue(nil) }
				writableText = nil
				fieldLabel = nil
			}
			setAccessibilityElement(node.isAccessible)
			accessibilityCustomContent = node.customContent
			properties.update(node.isAccessible ? node.accessibilityProperties : [:],
							  details: targets(relations?.details), errors: targets(relations?.errors), owned: targets(relations?.owned))
			guard node.isAccessible else { return }
			setAccessibilityIdentifier(node.id)
			setAccessibilityRole(NSAccessibility.Role(rawValue: Self.accessibilityRoleName(node.role, attributes)))
			setAccessibilityRoleDescription(attributes["aria-roledescription"])
			setAccessibilityLabel(node.label.isEmpty ? node.url?.absoluteString ?? attributes["aria-placeholder"] : node.label)
			setAccessibilityHelp(node.help.isEmpty ? nil : node.help)
			setAccessibilityURL(node.url)
			setAccessibilityEnabled(enabled)
			setAccessibilitySelected(attributes["aria-selected"] == "true")
			setAccessibilityExpanded(attributes["aria-expanded"] == "true")
			setAccessibilityRequired(attributes["aria-required"] == "true")
			setAccessibilityModal(attributes["aria-modal"] == "true")
			setAccessibilityPlaceholderValue(attributes["aria-placeholder"])
			setAccessibilityValueDescription(attributes["aria-valuetext"])
			setAccessibilityMinValue(attributes["aria-valuemin"].flatMap(Double.init))
			setAccessibilityMaxValue(attributes["aria-valuemax"].flatMap(Double.init))
			let level = attributes["aria-level"].flatMap(Int.init)
			setAccessibilityDisclosureLevel(max(1, level ?? 1) - 1)
			if let state = attributes["aria-checked"] ?? attributes["aria-pressed"] {
				setAccessibilityValue(state == "mixed" ? 2 : state == "true" ? 1 : 0)
			} else if let level {
				setAccessibilityValue(level)
			} else if writableText == nil {
				setAccessibilityValue(attributes["aria-valuenow"].flatMap(Double.init))
			}
			let orientation = attributes["aria-orientation"]
			setAccessibilityOrientation(orientation == "vertical" ? .vertical : orientation == "horizontal" ? .horizontal : .unknown)
			setAccessibilityRowCount(max(0, attributes["aria-rowcount"].flatMap(Int.init) ?? 0))
			setAccessibilityColumnCount(max(0, attributes["aria-colcount"].flatMap(Int.init) ?? 0))
			setAccessibilityRowIndexRange(node.accessibilityRange("row"))
			setAccessibilityColumnIndexRange(node.accessibilityRange("col"))
			switch attributes["aria-sort"] {
			case "ascending": setAccessibilitySortDirection(.ascending)
			case "descending": setAccessibilitySortDirection(.descending)
			default: setAccessibilitySortDirection(.unknown)
			}
		}

		private static func accessibilityRoleName(_ role: String, _ attributes: [String: String]) -> String {
			switch role {
			case "button": "AXButton"
			case "checkbox", "switch": "AXCheckBox"
			case "link": "AXLink"
			case "radio": "AXRadioButton"
			case "slider": "AXSlider"
			case "heading": "AXHeading"
			case "textbox": attributes["aria-multiline"] == "true" ? "AXTextArea" : "AXTextField"
			case "list", "listbox": "AXList"
			case "listitem", "option", "row": "AXRow"
			case "grid", "table": "AXTable"
			case "gridcell", "cell", "columnheader": "AXCell"
			case "img": "AXImage"
			case "text": "AXStaticText"
			case "menu": "AXMenu"
			case "menuitem": "AXMenuItem"
			case "progressbar": "AXProgressIndicator"
			case "combobox": "AXComboBox"
			case "tab": "AXRadioButton"
			case "tablist": "AXTabGroup"
			default: "AXGroup"
			}
		}
	}
}
#elseif canImport(UIKit)
import UIKit

struct SVGInteractionBridge: UIViewRepresentable {
	let scene: SVGInteractionScene
	var input: (SVGNativeInput) -> Void = { _ in }
	let activate: (SVGLinkRequest) -> Void

	func makeUIView(context: Context) -> Surface { Surface() }

	func updateUIView(_ view: Surface, context: Context) {
		view.input = input
		view.update(scene.respectingHost(isEnabled: context.environment.isEnabled), activate: activate)
	}

	final class Surface: UIView {
		private(set) var scene = SVGInteractionScene(viewport: .zero)
		var input: ((SVGNativeInput) -> Void)?
		private(set) var actions: [Action?] = []
		private var activate: ((SVGLinkRequest) -> Void)?
		#if os(iOS)
		private var keyboardTargets: [Action?] = []
		private let pointer = Pointer()
		#endif

		// Defer to the system focus engine. Never take focus from an editor
		// outside the SVG when the document is mounted or animated.
		override var preferredFocusEnvironments: [any UIFocusEnvironment] {
			if let index = scene.nodes.indices.first(where: {
				scene.nodes[$0].attributes["autofocus"] != nil && actions.indices.contains($0)
					&& actions[$0]?.canBecomeFocused == true && !scene.nodes[$0].hidden
			}), let action = actions[index] { return [action] }
			return super.preferredFocusEnvironments
		}

		private struct Position: Hashable {
			let parent: Int?
			let source: Int
		}

		// Compare source positions under matched parents. Paint indices move
		// when siblings disappear, and IDs can be empty or repeated by <use>.
		private func reconcile(_ next: SVGInteractionScene) {
			let old = scene.nodes
			if old.elementsEqual(next.nodes, by: {
				$0.parent == $1.parent && $0.sourceIndex == $1.sourceIndex && $0.id == $1.id
			}) { return }

			var positions = [Position: Int]()
			for (i, node) in old.enumerated() {
				if let source = node.sourceIndex {
					positions[Position(parent: node.parent, source: source)] = i
				}
			}
			var matches = [Int?](repeating: nil, count: next.nodes.count)
			var reused = [Action?](repeating: nil, count: next.nodes.count)
			for (i, node) in next.nodes.enumerated() {
				let parent = node.parent.flatMap { matches[$0] }
				if node.parent != nil && parent == nil { continue }
				let prior: Int
				if let source = node.sourceIndex {
					guard let j = positions[Position(parent: parent, source: source)] else { continue }
					prior = j
				} else {
					// Without event listeners the tree elides plain groups.
					guard old.indices.contains(i), old[i].sourceIndex == nil, old[i].parent == parent else { continue }
					prior = i
				}
				guard old[prior].id == node.id else { continue }
				matches[i] = prior
				reused[i] = actions[prior]
				actions[prior] = nil
			}
			for case let action? in actions { action.detach() }
			actions = reused
		}

		func update(_ scene: SVGInteractionScene, activate: @escaping (SVGLinkRequest) -> Void) {
			reconcile(scene)
			self.scene = scene
			self.activate = activate
			#if os(iOS)
			keyboardTargets = Array(repeating: nil, count: scene.nodes.count)
			#endif
			// Relations and data tables address controls by scene index.
			let needsTree = scene.nodes.contains {
				$0.hasAccessibleRelations || ($0.attributes["role"] != nil && ["table", "grid", "treegrid"].contains($0.role))
			}
			var mounted = 0
			for (i, node) in scene.nodes.enumerated() {
				#if os(iOS)
				if !node.hidden, !node.disabled, let parent = node.parent {
					keyboardTargets[i] = keyboardTargets[parent]
				}
				#endif
				if let action = actions[i], action.mountedRole != node.role || action.request != scene.activationRequest(at: i) {
					// A retained touch must never activate a different destination.
					action.detach()
					actions[i] = nil
				}
				// Geometry, occlusion and bubbling remain in the full scene.
				// Only pointer-only targets can wait for an actual hit.
				if let action = actions[i] {
					configure(action, at: i)
				} else if needsTree || node.isAccessible || node.tabIndex != nil || node.link != nil || node.attributes["role"] != nil {
					_ = mount(at: i, position: mounted)
				} else {
					continue
				}
				#if os(iOS)
				keyboardTargets[i] = actions[i]?.keyboardTarget
				#endif
				mounted += 1
			}
			#if os(iOS)
			pointer.update(on: self)
			#endif
			if needsTree {
				let tree = SVGAccessibility(scene.nodes)
				let controls = actions.compactMap { $0 }
				for i in controls.indices {
					if scene.nodes[i].hasAccessibleRelations {
						controls[i].configureRelations(tree.items[i], actions: controls)
					} else {
						controls[i].clearRelations()
					}
				}
				if controls.contains(where: { $0 is Table }) || tree.items.contains(where: { !$0.owned.isEmpty }) {
					configureContainers(tree: tree, nodes: scene.nodes, actions: controls)
					return
				}
			} else {
				for case let action? in actions { action.clearRelations() }
			}
			if accessibilityElements != nil { accessibilityElements = nil }
		}

		private func mount(at i: Int, position: Int) -> Action {
			let action = Action.make(for: scene.nodes[i])
			actions[i] = action
			configure(action, at: i)
			insertSubview(action, at: position)
			return action
		}

		// Surface resolves hits directly from the scene, without traversing
		// subviews. Repeated hit tests, dragging and hover share one control.
		func action(at i: Int) -> Action {
			if let action = actions[i] { return action }
			let position = actions[..<i].reduce(0) { $0 + ($1 == nil ? 0 : 1) }
			return mount(at: i, position: position)
		}

		private func configure(_ action: Action, at i: Int) {
			let scene = self.scene
			let node = scene.nodes[i]
			action.mountedRole = node.role
			action.frame = node.frame.isNull ? .zero : node.frame
			action.isEnabled = !node.disabled
			action.configureAccessibility(node, link: scene.link(at: i) != nil)
			#if !os(tvOS)
			if !node.eventKinds.isEmpty { action.observeTouchPhases() }
			#endif
			action.request = scene.activationRequest(at: i)
			action.activate = activate
			action.focusable = (node.tabIndex ?? -1) >= 0 && !action.frame.isEmpty
			#if os(iOS)
			action.acceptsKeys = !node.hidden && (node.attributes["tabindex"].flatMap(Int.init) ?? -1) >= 0
				&& (node.eventKinds.contains(.keyDown) || node.eventKinds.contains(.keyUp))
			// A focusable group receives keys when a painted child is
			// tapped. Scene order puts ancestors before descendants.
			action.keyboardTarget = action.canBecomeFirstResponder ? action :
				(node.hidden || node.disabled ? nil : node.parent.flatMap { keyboardTargets[$0] })
			#endif
			action.clearUnavailableFocus()
			action.includes = { [weak self] point in self?.scene.isInsideTarget(i, at: point) ?? false }
			action.deliver = { [weak self] kind, point, key in
				guard let self, let input else { return false }
				let index: Int
				if let point, kind == .click || kind == .doubleClick {
					guard let target = scene.activationTarget(i, at: point) else { return false }
					index = target
				} else {
					index = i
				}
				guard let event = scene.input(kind, at: index, location: point, key: key) else { return false }
				input(event)
				return true
			}
		}

		override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
			guard isUserInteractionEnabled, !isHidden, alpha > 0.01,
				  let i = scene.index(at: point), !scene.nodes[i].disabled else { return nil }
			let node = scene.nodes[i]
			#if os(iOS)
			if event?.type == .hover && node.attributes["cursor"] != nil { return action(at: i) }
			if event?.type == .scroll {
				guard node.eventKinds.contains(.wheel) else { return nil }
				let target = action(at: i)
				pointer.hitWheel(target, at: point)
				return target
			}
			#endif
			guard scene.activationRequest(at: i) != nil || node.eventKinds.contains(where: { $0 != .wheel }) else { return nil }
			return action(at: i)
		}
	}

	class Action: UIControl, @preconcurrency AXCustomContentProvider {
		var accessibilityCustomContent: [AXCustomContent]! = []
		var related = [String: [UIAccessibilityCustomRotorItemResult]]()
		var mountedRole = ""
		var request: SVGLinkRequest?
		var activate: ((SVGLinkRequest) -> Void)?
		var includes: ((CGPoint) -> Bool)?
		var deliver: ((SVGEvent.Kind, CGPoint?, String?) -> Bool)?
		@discardableResult
		func send(_ kind: SVGEvent.Kind, _ point: CGPoint? = nil, key: String? = nil) -> Bool {
			available && (deliver?(kind, point, key) ?? false)
		}

		private var dragging = false
		private var doubleTap = false
		private enum FocusSource { case system, accessibility, keyboard }
		private var focusSources = Set<FocusSource>()
		var focusable = false
		override var canBecomeFocused: Bool { focusable && isEnabled }

		override init(frame: CGRect) {
			super.init(frame: frame)
			addAction(UIAction { [weak self] _ in
				guard let self else { return }
				#if !os(tvOS)
				// The release handler validates the exact SVG hit region.
				guard point == nil, !isTracking else { return }
				#endif
				_ = performActivation()
			}, for: .primaryActionTriggered)
			#if !os(tvOS)
			addAction(UIAction { [weak self] _ in self?.up(inside: true) }, for: .touchUpInside)
			#endif
		}
		required init?(coder: NSCoder) { nil }

		override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
			includes?(convert(point, to: superview)) ?? false
		}

		func detach() {
			focusSources.removeAll()
			request = nil
			clearRelations()
			activate = nil
			includes = nil
			deliver = nil
			#if os(iOS)
			acceptsKeys = false
			keyboardTarget = nil
			if isFirstResponder { _ = resignFirstResponder() }
			#endif
			isEnabled = false
			isAccessibilityElement = false
			accessibilityCustomContent = []
			if isTracking { cancelTracking(with: nil) }
			removeFromSuperview()
		}

		override func accessibilityActivate() -> Bool {
			isAccessibilityElement && performActivation()
		}

		private var available: Bool {
			guard let surface = superview else { return false }
			return isEnabled && !isHidden && !surface.isHidden && surface.isUserInteractionEnabled && surface.alpha > 0.01
		}

		private func performActivation(at point: CGPoint? = nil) -> Bool {
			guard available else { return false }
			let handled = send(.click, point)
			guard let request, let activate else { return handled }
			activate(request)
			return true
		}

		override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
			super.didUpdateFocus(in: context, with: coordinator)
			if context.nextFocusedView === self { updateFocus(.system, focused: true) }
			else if context.previouslyFocusedView === self { updateFocus(.system, focused: false) }
		}

		override func accessibilityElementDidBecomeFocused() {
			super.accessibilityElementDidBecomeFocused()
			if isAccessibilityElement { updateFocus(.accessibility, focused: true) }
		}

		override func accessibilityElementDidLoseFocus() {
			super.accessibilityElementDidLoseFocus()
			updateFocus(.accessibility, focused: false)
		}

		func clearUnavailableFocus() {
			#if os(iOS)
			if !canBecomeFirstResponder {
				focusSources.remove(.keyboard)
				if isFirstResponder { _ = resignFirstResponder() }
			}
			#endif
			if !canBecomeFocused { focusSources.remove(.system) }
			if !isEnabled || !isAccessibilityElement { focusSources.remove(.accessibility) }
		}

		// UIKit and assistive technologies can report the same transition.
		// Start and end timing only when the combined focus changes.
		private func updateFocus(_ source: FocusSource, focused: Bool) {
			guard available else {
				focusSources.removeAll()
				return
			}
			let wasFocused = !focusSources.isEmpty
			if focused { focusSources.insert(source) } else { focusSources.remove(source) }
			let isNowFocused = !focusSources.isEmpty
			if wasFocused != isNowFocused { send(isNowFocused ? .focus : .blur) }
		}

		#if os(iOS)
		// Accept local keyboard input only on an explicitly focusable
		// control. Mounting the drawing never acquires the responder.
		var acceptsKeys = false
		weak var keyboardTarget: Action?
		override var canBecomeFirstResponder: Bool { canBecomeFocused && acceptsKeys }

		override func becomeFirstResponder() -> Bool {
			guard canBecomeFirstResponder, super.becomeFirstResponder() else { return false }
			updateFocus(.keyboard, focused: true)
			return true
		}

		override func resignFirstResponder() -> Bool {
			guard super.resignFirstResponder() else { return false }
			updateFocus(.keyboard, focused: false)
			return true
		}

		override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
			let remaining = forwardKeys(presses, kind: .keyDown)
			if !remaining.isEmpty { super.pressesBegan(remaining, with: event) }
		}

		override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
			let remaining = forwardKeys(presses, kind: .keyUp)
			if !remaining.isEmpty { super.pressesEnded(remaining, with: event) }
		}

		private func forwardKeys(_ presses: Set<UIPress>, kind: SVGEvent.Kind) -> Set<UIPress> {
			guard available, canBecomeFocused, isFirstResponder || isFocused else { return presses }
			var remaining = presses
			for press in presses {
				guard let key = press.key else { continue }
				send(kind, key: key.characters)
				// UIKit handles tab traversal, shortcuts and other commands.
				if (key.keyCode == .keyboardReturnOrEnter || key.keyCode == .keypadEnter),
				   key.modifierFlags.isDisjoint(with: [.command, .control, .alternate, .shift]) {
					if kind == .keyDown { _ = performActivation() }
					remaining.remove(press)
				}
			}
			return remaining
		}
		#endif

		#if !os(tvOS)
		private var observesTouches = false
		private var point: CGPoint?

		// UIAction also works in a detached native control. Record the
		// location only while UIKit is actually dispatching a touch.
		func observeTouchPhases() {
			guard !observesTouches else { return }
			observesTouches = true
			addAction(UIAction { [weak self] _ in self?.down() }, for: .touchDown)
			addAction(UIAction { [weak self] _ in self?.doubleTap = true }, for: .touchDownRepeat)
			addAction(UIAction { [weak self] _ in self?.drag() }, for: [.touchDragInside, .touchDragOutside])
			addAction(UIAction { [weak self] _ in self?.emit(.pointerEnter) }, for: .touchDragEnter)
			addAction(UIAction { [weak self] _ in self?.emit(.pointerLeave) }, for: .touchDragExit)
			addAction(UIAction { [weak self] _ in self?.up(inside: false) }, for: .touchUpOutside)
			addAction(UIAction { [weak self] _ in self?.cancel() }, for: .touchCancel)
		}

		override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
			point = touches.first?.location(in: superview)
			super.touchesBegan(touches, with: event)
			point = nil
		}

		override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
			point = touches.first?.location(in: superview)
			super.touchesMoved(touches, with: event)
			point = nil
		}

		override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
			point = touches.first?.location(in: superview)
			super.touchesEnded(touches, with: event)
			point = nil
		}

		private func emit(_ kind: SVGEvent.Kind) {
			send(kind, point)
		}

		private func down() {
			dragging = false
			doubleTap = false
			emit(.pointerDown)
		}

		private func drag() {
			guard available else { return }
			emit(.pointerMove)
			if !dragging {
				dragging = true
				emit(.dragStart)
			}
			emit(.drag)
		}

		private func cancel() {
			doubleTap = false
			dragging = false
			emit(.pointerCancel)
		}

		private func up(inside: Bool) {
			guard available else { return }
			emit(.pointerUp)
			if dragging { emit(.dragEnd) }
			dragging = false
			// UIKit can report touchUpInside after the finger has left
			// the painted shape. A real release must still hit the same
			// target or another child of its anchor. Keyboard and
			// accessibility actions have no touch location.
			if inside, point.map({ includes?($0) == true }) ?? true {
				#if os(iOS)
				if point != nil, let target = keyboardTarget, !target.isFirstResponder {
					_ = target.becomeFirstResponder()
				}
				#endif
				_ = performActivation(at: point)
				if doubleTap { emit(.doubleClick) }
			}
			doubleTap = false
		}
		#endif
	}
}
#endif
