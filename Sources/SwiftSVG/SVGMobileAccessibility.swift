#if canImport(UIKit) && !(canImport(AppKit) && !targetEnvironment(macCatalyst))
import Accessibility
import UIKit

extension SVGInteractionScene.Node {
	var hasAccessibleRelations: Bool {
		attributes["aria-owns"] != nil || attributes["aria-controls"] != nil || attributes["aria-flowto"] != nil
			|| attributes["aria-details"] != nil || attributes["aria-errormessage"] != nil
			|| attributes["aria-activedescendant"] != nil
	}

	/// Static graphics can describe a field or status without offering editing,
	/// intercepting keyboard commands, or posting system announcements.
	func addMobileDetails(_ add: (String, String, Bool) -> Void) {
		func flag(_ key: String, _ label: @autoclosure () -> String, important: Bool = false) {
			switch attributes[key] {
			case "true": add(label(), String(localized: "Yes"), important)
			case "false": add(label(), String(localized: "No"), false)
			default: break
			}
		}
		func text(_ key: String, _ label: @autoclosure () -> String, important: Bool = false) {
			guard let value = attributes[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
				  !value.isEmpty else { return }
			add(label(), value, important)
		}
		if ["textbox", "searchbox", "combobox"].contains(role) {
			flag("aria-multiline", String(localized: "Multiple lines"))
			if !label.isEmpty { text("aria-placeholder", String(localized: "Placeholder")) }
		}
		flag("aria-readonly", String(localized: "Read only"))
		flag("aria-required", String(localized: "Required"), important: true)
		flag("aria-busy", String(localized: "Busy"), important: true)
		flag("aria-multiselectable", String(localized: "Multiple selection"))
		flag("aria-atomic", String(localized: "Read entire region"))
		text("aria-roledescription", String(localized: "Role"), important: true)
		text("aria-keyshortcuts", String(localized: "Keyboard shortcuts"))

		switch attributes["aria-invalid"] {
		case "spelling": add(String(localized: "Error"), String(localized: "Spelling"), true)
		case "grammar": add(String(localized: "Error"), String(localized: "Grammar"), true)
		default: flag("aria-invalid", String(localized: "Invalid"), important: true)
		}
		let popup: String? = switch attributes["aria-haspopup"] {
		case "true", "menu": String(localized: "Menu")
		case "listbox": String(localized: "List")
		case "tree": String(localized: "Tree")
		case "grid": String(localized: "Grid")
		case "dialog": String(localized: "Dialog")
		case "false": String(localized: "None")
		default: nil
		}
		if let popup { add(String(localized: "Popup"), popup, false) }
		let live: String? = switch attributes["aria-live"] {
		case "off": String(localized: "Off")
		case "polite": String(localized: "Polite")
		case "assertive": String(localized: "Assertive")
		default: nil
		}
		if let live { add(String(localized: "Live region"), live, false) }
		if let value = attributes["aria-relevant"] {
			let changes: [String] = value.split(whereSeparator: \.isWhitespace).compactMap {
				switch $0 {
				case "additions": String(localized: "Additions")
				case "removals": String(localized: "Removals")
				case "text": String(localized: "Text")
				case "all": String(localized: "All")
				default: nil
				}
			}
			if !changes.isEmpty { add(String(localized: "Relevant changes"), changes.joined(separator: ", "), false) }
		}
		if let direction = attributes["aria-orientation"], ["vertical", "horizontal"].contains(direction) {
			add(String(localized: "Orientation"),
				direction == "vertical" ? String(localized: "Vertical") : String(localized: "Horizontal"), false)
		}
		if let min = attributes["aria-valuemin"], Double(min)?.isFinite == true {
			add(String(localized: "Minimum"), min, false)
		}
		if let max = attributes["aria-valuemax"], Double(max)?.isFinite == true {
			add(String(localized: "Maximum"), max, false)
		}
	}
}

extension SVGInteractionBridge.Action {
	func configureAccessibility(_ node: SVGInteractionScene.Node, link: Bool) {
		let attributes = node.attributes
		let role = node.role
		isAccessibilityElement = node.isAccessible
		accessibilityIdentifier = node.id
		accessibilityCustomContent = node.customContent
		let label = node.label.isEmpty ? node.url?.absoluteString ?? attributes["aria-placeholder"] : node.label
		if role == "heading", let level = attributes["aria-level"].flatMap(Int.init),
		   (1...6).contains(level), let label {
			accessibilityAttributedLabel = NSAttributedString(string: label,
				attributes: [.accessibilityTextHeadingLevel: NSNumber(value: level)])
		} else {
			accessibilityLabel = label
		}
		accessibilityHint = node.help
		accessibilityViewIsModal = node.isAccessible && ["dialog", "alertdialog"].contains(role)
			&& attributes["aria-modal"] == "true"
		if #available(iOS 18, tvOS 18, visionOS 2, *) {
			accessibilityExpandedStatus = switch attributes["aria-expanded"] {
			case "true": .expanded
			case "false": .collapsed
			default: .unsupported
			}
		}

		let toggle = attributes["aria-checked"] ?? attributes["aria-pressed"]
		let state: String? = switch toggle {
		case "true": String(localized: "On")
		case "false": String(localized: "Off")
		case "mixed": String(localized: "Mixed")
		default: nil
		}
		accessibilityValue = attributes["aria-valuetext"] ?? attributes["aria-valuenow"] ?? state
		var traits: UIAccessibilityTraits = []
		if link || role == "link" {
			traits.insert(.link)
		} else if ["checkbox", "switch", "radio"].contains(role) || (role == "button" && state != nil) {
			traits = [.button, .toggleButton]
		} else if role == "button" {
			traits.insert(.button)
		} else if ["heading", "columnheader", "rowheader"].contains(role) {
			traits.insert(.header)
		} else if ["text", "textbox", "searchbox", "combobox", "cell", "gridcell", "listitem", "option", "status"].contains(role) {
			traits.insert(.staticText)
		} else if role == "img" {
			traits.insert(.image)
		}
		if attributes["aria-selected"] == "true" || toggle == "true" { traits.insert(.selected) }
		if node.disabled { traits.insert(.notEnabled) }
		accessibilityTraits = traits
	}
}

extension SVGInteractionBridge.Action {
	// Rotor results hold weak targets. Every lookup consults the current set
	// so a redraw cannot navigate to a detached or newly hidden control.
	func configureRelations(_ links: SVGAccessibility.Item, actions: [SVGInteractionBridge.Action]) {
		let groups = [
			(String(localized: "Active item"), links.active.map { [$0] } ?? []),
			(String(localized: "Controls"), links.controls),
			(String(localized: "Next items"), links.flow),
			(String(localized: "Details"), links.details),
			(String(localized: "Error message"), links.errors),
			(String(localized: "Owned items"), links.owned)
		]
		var groupsByName = [String: [UIAccessibilityCustomRotorItemResult]]()
		for (name, targets) in groups where !targets.isEmpty {
			groupsByName[name] = targets.map {
				UIAccessibilityCustomRotorItemResult(targetElement: actions[$0], targetRange: nil)
			}
		}
		let changed = groupsByName.keys != related.keys
		related = groupsByName
		if let active = links.active, accessibilityValue == nil {
			accessibilityValue = actions[active].accessibilityLabel
		}
		guard changed else { return }
		let names = groups.map(\.0).filter { related[$0] != nil }
		accessibilityCustomRotors = names.isEmpty ? nil : names.map { name in
			UIAccessibilityCustomRotor(name: name) { [weak self] search in
				guard let self, self.superview != nil, let items = self.related[name] else { return nil }
				let forward = search.searchDirection == .next
				let current = search.currentItem.targetElement
				let previous = items.firstIndex { $0.targetElement === current }
				var next = previous.map { $0 + (forward ? 1 : -1) } ?? (forward ? 0 : items.count - 1)
				while items.indices.contains(next) {
					if let target = items[next].targetElement as? UIView,
					   target.superview === self.superview, !target.isHidden,
					   target.isAccessibilityElement || target.accessibilityContainerType == .dataTable {
						return items[next]
					}
					next += forward ? 1 : -1
				}
				return nil
			}
		}
	}

	func clearRelations() {
		guard !related.isEmpty else { return }
		related.removeAll()
		accessibilityCustomRotors = nil
	}
}
#endif
