import Foundation

/// A document's author rules. Unsupported selectors are omitted as a whole,
/// so a suffix such as ".icon" in "a:hover .icon" cannot match on its own.
struct SVGStyleSheet {
	struct Subject {
		var name: String
		var id: String?
		var classes: Set<String>

		init(_ name: String, _ attributes: [String: String]) {
			self.name = name
			id = attributes["id"]
			classes = Set((attributes["class"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init))
		}
	}

	private struct Compound {
		var tag: String?
		var ids = [String]()
		var classes = [String]()

		init?(_ text: Substring) {
			var rest = text
			func identifier(_ s: Substring) -> Substring {
				s.prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
			}
			guard !rest.isEmpty else { return nil }
			if rest.first == "*" {
				rest.removeFirst()
			} else if let first = rest.first, first != ".", first != "#" {
				let name = identifier(rest)
				guard !name.isEmpty else { return nil }
				tag = String(name)
				rest = rest[name.endIndex...]
			}
			while let prefix = rest.popFirst() {
				guard prefix == "." || prefix == "#" else { return nil }
				let name = identifier(rest)
				guard !name.isEmpty else { return nil }
				if prefix == "." { classes.append(String(name)) } else { ids.append(String(name)) }
				rest = rest[name.endIndex...]
			}
		}

		func matches(_ subject: Subject) -> Bool {
			(tag == nil || subject.name == tag) && ids.allSatisfy { $0 == subject.id }
				&& classes.allSatisfy { subject.classes.contains($0) }
		}
	}

	private struct Selector {
		var parts: [(compound: Compound, direct: Bool)] = []
		var specificity = (0, 0, 0)

		init?(_ text: String) {
			// A direct relation belongs to the right-hand selector.
			var direct = false
			for token in text.replacingOccurrences(of: ">", with: " > ").split(whereSeparator: \.isWhitespace) {
				if token == ">" {
					guard !parts.isEmpty, !direct else { return nil }
					direct = true
				} else {
					guard let part = Compound(token) else { return nil }
					specificity.0 += part.ids.count
					specificity.1 += part.classes.count
					specificity.2 += part.tag == nil ? 0 : 1
					parts.append((part, direct))
					direct = false
				}
			}
			guard !parts.isEmpty, !direct else { return nil }
		}

		func matches(_ path: [Subject]) -> Bool {
			guard let last = path.last, let tail = parts.last, tail.compound.matches(last) else { return false }
			if parts.count == 1 { return true }
			guard parts.count <= path.count else { return false }
			// A descendant may have several matching ancestors. Keep all
			// viable matches until any following child selectors resolve.
			var matched = Set<Int>()
			for node in path.dropLast() {
				var next = Set<Int>()
				for index in matched.union([0]) where index < parts.count - 1 {
					let part = parts[index]
					if !part.direct { next.insert(index) }
					if part.compound.matches(node) { next.insert(index + 1) }
				}
				if !tail.direct, next.contains(parts.count - 1) { return true }
				matched = next
			}
			return matched.contains(parts.count - 1)
		}
	}

	struct Declarations {
		var normal = [String: String]()
		var important = [String: String]()

		init(_ body: String) {
			for pair in body.split(separator: ";") {
				guard let colon = pair.firstIndex(of: ":") else { continue }
				let name = pair[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
				var value = pair[pair.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
				guard !name.isEmpty, !value.isEmpty else { continue }
				if let bang = value.lastIndex(of: "!"),
					value[value.index(after: bang)...].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "important" {
					value = value[..<bang].trimmingCharacters(in: .whitespacesAndNewlines)
					if !value.isEmpty { important[name] = value }
				} else {
					normal[name] = value
				}
			}
		}
	}

	private var rules: [(selector: Selector, declarations: Declarations)] = []
	var isEmpty: Bool { rules.isEmpty }

	mutating func append(_ css: String) {
		let clean = css.replacingOccurrences(of: #"(?s)/\*.*?(?:\*/|$)"#, with: "", options: .regularExpression)
		var rest = clean[...]
		while let open = rest.firstIndex(of: "{") {
			let selectors = rest[..<open].trimmingCharacters(in: .whitespacesAndNewlines)
			let interior = rest[rest.index(after: open)...]
			var depth = 1
			guard let close = interior.firstIndex(where: { character in
				if character == "{" { depth += 1 }
				if character == "}" { depth -= 1 }
				return depth == 0
			}) else { break }
			rest = interior[interior.index(after: close)...]
			if selectors.hasPrefix("@") { continue }
			let decl = Declarations(String(interior[..<close]))
			let names = selectors.split(separator: ",", omittingEmptySubsequences: false)
			let parsed = names.compactMap { Selector(String($0)) }
			guard parsed.count == names.count else { continue }
			for s in parsed { rules.append((s, decl)) }
		}
	}

	/// Apply lower precedence first. Stable ordering breaks specificity ties
	/// by rule order, independent of the order of tokens in a class attribute.
	func cascade(_ path: [Subject], inline: String?) -> [[String: String]] {
		var entries = rules.filter { $0.selector.matches(path) }
			.sorted { $0.selector.specificity < $1.selector.specificity }.map(\.declarations)
		if let inline { entries.append(Declarations(inline)) }
		return (entries.map(\.normal) + entries.map(\.important)).filter { !$0.isEmpty }
	}
}
