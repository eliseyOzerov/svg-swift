import Foundation

/// Arithmetic for CSS alpha values. Percentages retain their type until
/// the whole expression has resolved. No scripts or general evaluator.
struct SVGAlphaExpression {
	private struct Term {
		var value: Double
		var percent: Bool
	}

	private var rest: Substring

	static func evaluate(_ source: String) -> Double? {
		guard source.utf8.count <= 4096 else { return nil }
		var input = SVGAlphaExpression(rest: source.lowercased()[...])
		guard let result = input.factor(depth: 0), input.rest.isEmpty else { return nil }
		return result.percent ? result.value / 100 : result.value
	}

	private mutating func spaces() {
		rest = rest.drop(while: \.isWhitespace)
	}

	private mutating func factor(depth: Int) -> Term? {
		guard depth < 32 else { return nil }
		spaces()
		if rest.hasPrefix("calc(") { rest.removeFirst(4) }
		if rest.first == "(" {
			rest.removeFirst()
			guard let result = sum(depth: depth + 1), rest.popFirst() == ")" else { return nil }
			return result
		}
		let start = rest.startIndex
		if rest.first == "+" || rest.first == "-" { rest.removeFirst() }
		rest = rest.drop(while: \.isNumber)
		if rest.first == "." {
			rest.removeFirst()
			rest = rest.drop(while: \.isNumber)
		}
		if rest.first == "e" {
			rest.removeFirst()
			if rest.first == "+" || rest.first == "-" { rest.removeFirst() }
			rest = rest.drop(while: \.isNumber)
		}
		let number = String(rest.base[start..<rest.startIndex])
		guard let value = SVGNumberParser.parse(number), value.isFinite else { return nil }
		let percent = rest.first == "%"
		if percent { rest.removeFirst() }
		return Term(value: value, percent: percent)
	}

	private mutating func product(depth: Int) -> Term? {
		guard var result = factor(depth: depth) else { return nil }
		while true {
			let checkpoint = rest
			spaces()
			guard rest.first == "*" || rest.first == "/" else {
				rest = checkpoint
				return result
			}
			let multiply = rest.removeFirst() == "*"
			guard let rhs = factor(depth: depth) else { return nil }
			if multiply {
				guard !result.percent || !rhs.percent else { return nil }
				result.value *= rhs.value
				result.percent = result.percent || rhs.percent
			} else {
				guard !rhs.percent, rhs.value != 0 else { return nil }
				result.value /= rhs.value
			}
			guard result.value.isFinite else { return nil }
		}
	}

	private mutating func sum(depth: Int) -> Term? {
		guard var result = product(depth: depth) else { return nil }
		while true {
			let spaced = rest.first?.isWhitespace == true
			spaces()
			guard rest.first == "+" || rest.first == "-" else { return result }
			let add = rest.removeFirst() == "+"
			guard spaced, rest.first?.isWhitespace == true,
				let rhs = product(depth: depth), result.percent == rhs.percent else { return nil }
			result.value += add ? rhs.value : -rhs.value
			guard result.value.isFinite else { return nil }
		}
	}
}
