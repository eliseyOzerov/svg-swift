import Foundation

/// A short chain of nested uses can still expand into a very large tree.
/// Check a top-level instance before drawing it or building hit targets.
/// Reject that instance as a unit so sibling order never determines which
/// parts of an oversized instance are painted or become clickable.
struct SVGUseExpansion {
	let defs: SVGDefs
	private(set) var remaining: Int
	private var active: Set<String> = []
	private var costs: [String: Int] = [:]
	private var cacheable = true

	init(defs: SVGDefs, limit: Int) {
		self.defs = defs
		self.remaining = limit
	}

	private struct Frame {
		let elements: [SVGElement]
		let id: String?
		let before: Int
		var cursor = 0
	}

	mutating func accepts(_ id: String) -> Bool {
		var stack: [Frame] = []
		guard begin(id, stack: &stack) else { return false }
		while var frame = stack.popLast() {
			if frame.cursor == frame.elements.count {
				if let id = frame.id {
					active.remove(id)
					if cacheable { costs[id] = frame.before - remaining }
				}
				continue
			}
			let node = frame.elements[frame.cursor]
			frame.cursor += 1
			stack.append(frame)
			if case .use(let use) = node {
				let id = use.href.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
				if !begin(id, stack: &stack) { return false }
			} else {
				let children = node.children
				guard !children.isEmpty else { continue }
				guard children.count <= remaining else { return false }
				stack.append(Frame(elements: children, id: nil, before: remaining))
				remaining -= children.count
			}
		}
		return true
	}

	private mutating func begin(_ id: String, stack: inout [Frame]) -> Bool {
		guard active.count < 32, !active.contains(id) else {
			// A back edge is ignored at draw time. Its cost is specific
			// to this branch, so don't cache the enclosing subtree.
			cacheable = false
			return true
		}
		if let cost = costs[id] {
			guard cost <= remaining else { return false }
			remaining -= cost
			return true
		}
		guard let nodes = defs.reusableElements[id] ?? defs.symbols[id]?.children else { return true }
		guard nodes.count <= remaining else { return false }
		active.insert(id)
		stack.append(Frame(elements: nodes, id: id, before: remaining))
		remaining -= nodes.count
		return true
	}
}
