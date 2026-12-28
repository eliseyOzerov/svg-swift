import Accessibility
import Foundation

/// Accessible relationships use scene indices, never strong references
/// between peer views. This also handles two controls that reference each other.
struct SVGAccessibility {
	struct Item {
		var parent: Int?
		var children: [Int] = []
		var owned: [Int] = []
		var controls: [Int] = []
		var flow: [Int] = []
		var linked: [Int] {
			var seen = Set(controls)
			return controls + flow.filter { seen.insert($0).inserted }
		}
		var details: [Int] = []
		var errors: [Int] = []
		var active: Int?
	}

	private(set) var items: [Item]
	private(set) var roots: [Int] = []

	init(_ nodes: [SVGInteractionScene.Node]) {
		var tree = Array(repeating: Item(), count: nodes.count)
		let visible = nodes.indices.filter { nodes[$0].isAccessible }
		var ids: [String: Int] = [:]
		for index in visible {
			let node = nodes[index]
			if !node.id.isEmpty, ids[node.id] == nil { ids[node.id] = index }
			var parent = node.parent
			while let p = parent, !nodes[p].isAccessible { parent = nodes[p].parent }
			tree[index].parent = parent
		}
		func references(_ index: Int, _ attributes: String...) -> [Int] {
			var seen: Set<Int> = [index]
			return attributes.flatMap { key in
				(nodes[index].attributes[key] ?? "").split(whereSeparator: \.isWhitespace).compactMap {
					guard let target = ids[String($0)], seen.insert(target).inserted else { return nil }
					return target
				}
			}
		}
		func contains(_ parent: Int, _ index: Int) -> Bool {
			var current = tree[index].parent
			while let i = current {
				if i == parent { return true }
				current = tree[i].parent
			}
			return false
		}
		var claimed = Set<Int>()
		for i in visible {
			for target in references(i, "aria-owns") where !claimed.contains(target) && !contains(target, i) {
				tree[target].parent = i
				tree[i].owned.append(target)
				claimed.insert(target)
			}
		}
		for i in visible {
			if let parent = tree[i].parent {
				if !claimed.contains(i) { tree[parent].children.append(i) }
			} else {
				roots.append(i)
			}
			tree[i].controls = references(i, "aria-controls")
			tree[i].flow = references(i, "aria-flowto")
			tree[i].details = references(i, "aria-details")
			if let invalid = nodes[i].attributes["aria-invalid"], !invalid.isEmpty, invalid != "false" {
				tree[i].errors = references(i, "aria-errormessage")
			}
			let candidates = references(i, "aria-activedescendant")
			if candidates.count == 1, let active = candidates.first, contains(i, active) {
				tree[i].active = active
			}
		}
		for i in visible {
			let owned = tree[i].owned
			tree[i].children.append(contentsOf: owned)
		}
		items = tree
	}
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import os

/// The legacy AppKit query entry points are nonisolated. Publish a
/// consistent snapshot there, without accessing any NSView state in a query.
final class SVGAccessibilityProperties: Sendable {
	private struct Target: Sendable {
		weak var view: NSView?
		init(_ view: NSView) { self.view = view }
	}

	private struct Snapshot: Sendable {
		var values: [String: any Sendable] = [:]
		var references: [String: [Target]] = [:]
	}
	private let state = OSAllocatedUnfairLock(initialState: Snapshot())

	@MainActor
	func update(_ values: [String: any Sendable], details: [NSView]?, errors: [NSView]?, owned: [NSView]?) {
		var current = Snapshot(values: values)
		current.references["AXDetailsElements"] = details?.map { Target($0) }
		current.references["AXErrorMessageElements"] = errors?.map { Target($0) }
		current.references["AXOwns"] = owned?.map { Target($0) }
		let snapshot = current
		state.withLock { $0 = snapshot }
	}

	var keys: [String] {
		state.withLock { (Array($0.values.keys) + Array($0.references.keys)).sorted() }
	}

	func value(_ key: String) -> Any? {
		let snapshot = state.withLock { $0 }
		guard let targets = snapshot.references[key] else { return snapshot.values[key] }
		return targets.compactMap { $0.view }
	}
}

extension SVGInteractionScene.Node {
	/// Core-AAM AX API properties with no typed NSAccessibility equivalent.
	/// Expose only defined platform keys and values, never arbitrary XML keys.
	var accessibilityProperties: [String: any Sendable] {
		var result: [String: any Sendable] = [:]
		for (attribute, value) in attributes {
			switch attribute {
			case "aria-atomic": result["AXARIAAtomic"] = value == "true"
			case "aria-busy": result["AXElementBusy"] = value == "true"
			case "aria-grabbed" where ["true", "false"].contains(value): result["AXGrabbed"] = value == "true"
			case "aria-multiselectable": result["AXIsMultiSelectable"] = value == "true"
			case "aria-dropeffect":
				let allowed = ["none", "copy", "execute", "link", "move", "popup"]
				result["AXDropEffects"] = value.split(whereSeparator: \.isWhitespace).map(String.init).filter(allowed.contains)
			case "aria-current":
				result["AXARIACurrent"] = ["page", "step", "location", "date", "time", "false"].contains(value)
					? value : (value.isEmpty ? "false" : "true")
			case "aria-invalid":
				result["AXInvalid"] = ["spelling", "grammar", "false"].contains(value)
					? value : (value.isEmpty ? "false" : "true")
			case "aria-haspopup":
				if ["menu", "listbox", "tree", "grid", "dialog"].contains(value) { result["AXPopupValue"] = value }
				if value == "true" { result["AXPopupValue"] = "menu" }
			case "aria-keyshortcuts": result["AXKeyShortcutsValue"] = value
			case "aria-live" where ["off", "polite", "assertive"].contains(value): result["AXARIALive"] = value
			case "aria-relevant": result["AXARIARelevant"] = value
			case "aria-colcount": result["AXARIAColumnCount"] = count(value)
			case "aria-rowcount": result["AXARIARowCount"] = count(value)
			case "aria-setsize": result["AXARIASetSize"] = count(value)
			case "aria-colindex": result["AXARIAColumnIndex"] = positive(value)
			case "aria-rowindex": result["AXARIARowIndex"] = positive(value)
			case "aria-posinset": result["AXARIAPosInSet"] = positive(value)
			default: break
			}
		}
		return result
	}
}
#endif

extension SVGInteractionScene.Node {
	func accessibilityRange(_ axis: String, startingAt start: Int = 0) -> NSRange {
		let position = attributes["aria-\(axis)index"].flatMap(positive).map { $0 - 1 } ?? min(start, Int.max - 1)
		let length = attributes["aria-\(axis)span"].flatMap(positive) ?? 1
		return NSRange(location: position, length: min(length, Int.max - position))
	}

	func positive(_ value: String) -> Int? {
		guard let n = Int(value), n > 0 else { return nil }
		return n
	}

	private func count(_ value: String) -> Int? {
		value == "-1" ? -1 : positive(value)
	}
}

extension SVGInteractionScene.Node {
	/// Custom accessibility content supplements the platform role, value,
	/// label and hint. Never treat an SVG textbox as a system text editor.
	@MainActor var customContent: [AXCustomContent] {
		guard isAccessible, link?.hreflang != nil || attributes.keys.contains(where: { $0.hasPrefix("aria-") })
		else { return [] }
		var result: [AXCustomContent] = []
		func add(_ label: String, _ value: String, high: Bool = false) {
			let detail = AXCustomContent(label: label, value: value)
			if high { detail.importance = .high }
			result.append(detail)
		}
		if ["textbox", "searchbox", "combobox"].contains(role),
		   let mode = attributes["aria-autocomplete"]?.lowercased() {
			let value: String?
			switch mode {
			case "none": value = String(localized: "Off")
			case "inline": value = String(localized: "Inline")
			case "list": value = String(localized: "List")
			case "both": value = String(localized: "Inline and list")
			default: value = nil
			}
			if let value { add(String(localized: "Autocomplete"), value, high: mode != "none") }
		}
		if let language = link?.destinationLanguage, url != nil {
			add(String(localized: "Destination language"), language)
		}

		#if canImport(UIKit) && !(canImport(AppKit) && !targetEnvironment(macCatalyst))
		// AppKit has native properties for these. On UIKit provide
		// the information without overriding the control's own value.
		addMobileDetails(add)
		if let current = attributes["aria-current"]?.lowercased(), !current.isEmpty, current != "false" {
			let value: String
			switch current {
			case "page": value = String(localized: "Page")
			case "step": value = String(localized: "Step")
			case "location": value = String(localized: "Location")
			case "date": value = String(localized: "Date")
			case "time": value = String(localized: "Time")
			default: value = String(localized: "Yes")
			}
			add(String(localized: "Current"), value, high: true)
		}
		if let position = attributes["aria-posinset"].flatMap(positive) {
			if let size = attributes["aria-setsize"].flatMap(positive) {
				if position <= size { add(String(localized: "Position"), String(localized: "\(position) of \(size)")) }
			} else {
				add(String(localized: "Position"), String(position))
			}
		} else if let size = attributes["aria-setsize"].flatMap(positive) {
			add(String(localized: "Items"), String(size))
		}
		if role == "columnheader" || role == "rowheader" {
			let order: String?
			switch attributes["aria-sort"] {
			case "ascending": order = String(localized: "Ascending")
			case "descending": order = String(localized: "Descending")
			case "other": order = String(localized: "Custom")
			default: order = nil
			}
			if let order { add(String(localized: "Sort order"), order, high: true) }
		}
		if let grabbed = attributes["aria-grabbed"], ["true", "false"].contains(grabbed) {
			add(String(localized: "Grabbed"), grabbed == "true" ? String(localized: "Yes") : String(localized: "No"))
		}
		if let effect = attributes["aria-dropeffect"] {
			let labels: [String] = effect.split(whereSeparator: \.isWhitespace).compactMap {
				switch $0 {
				case "copy": String(localized: "Copy")
				case "move": String(localized: "Move")
				case "link": String(localized: "Link")
				case "execute": String(localized: "Execute")
				case "popup": String(localized: "Menu")
				case "none": String(localized: "None")
				default: nil
				}
			}
			if !labels.isEmpty { add(String(localized: "Drop effect"), labels.joined(separator: ", ")) }
		}
		#endif
		return result
	}
}
