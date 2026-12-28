import Foundation

/// A declarative timing reference. Unsupported strings stay unresolved in
/// the public model. Only the event names below can create an instance time.
struct SVGAnimationTrigger {
	enum Source {
		case input(SVGEvent.Kind)
		case begin, end, iteration(Int)
	}
	let id: String
	let source: Source
	let offset: Double

	init?(_ value: SVGAnimationTimeValue, target: String) {
		guard case .unresolved(let raw) = value else { return nil }
		var expression = raw.trimmingCharacters(in: .whitespacesAndNewlines)
		var offset = 0.0
		// Split only a trailing, valid clock. Dashes and dots can be part
		// of the referenced ID, and a fractional clock can start with a dot.
		if let sign = expression.lastIndex(where: { $0 == "+" || $0 == "-" }) {
			let clock = expression[expression.index(after: sign)...].trimmingCharacters(in: .whitespacesAndNewlines)
			if let seconds = SVGClockValueParser.parse(clock.hasPrefix(".") ? "0" + clock : clock), seconds.isFinite {
				offset = expression[sign] == "-" ? -seconds : seconds
				expression = expression[..<sign].trimmingCharacters(in: .whitespacesAndNewlines)
			}
		}
		self.offset = offset
		let name: String
		if let separator = expression.lastIndex(of: ".") {
			id = String(expression[..<separator])
			name = String(expression[expression.index(after: separator)...])
			guard !id.isEmpty, !id.contains(where: \.isWhitespace) else { return nil }
		} else {
			id = target
			name = expression
		}
		guard !id.isEmpty else { return nil }
		switch name {
		case "click", "DOMActivate": source = .input(.click)
		case "dblclick": source = .input(.doubleClick)
		case "mousedown", "pointerdown", "touchstart": source = .input(.pointerDown)
		case "mouseup", "pointerup", "touchend": source = .input(.pointerUp)
		case "mousemove", "pointermove", "touchmove": source = .input(.pointerMove)
		case "mouseenter", "mouseover", "pointerenter", "pointerover": source = .input(.pointerEnter)
		case "mouseleave", "mouseout", "pointerleave", "pointerout": source = .input(.pointerLeave)
		case "pointercancel", "touchcancel": source = .input(.pointerCancel)
		case "dragstart": source = .input(.dragStart)
		case "drag": source = .input(.drag)
		case "dragend": source = .input(.dragEnd)
		case "focus", "focusin", "DOMFocusIn": source = .input(.focus)
		case "blur", "focusout", "DOMFocusOut": source = .input(.blur)
		case "keydown": source = .input(.keyDown)
		case "keyup": source = .input(.keyUp)
		case "wheel": source = .input(.wheel)
		case "begin", "beginEvent": source = .begin
		case "end", "endEvent": source = .end
		default:
			guard name.hasPrefix("repeat("), name.hasSuffix(")"),
				  let count = Int(name.dropFirst(7).dropLast()), count > 0 else { return nil }
			source = .iteration(count)
		}
	}
}

/// The clock, native input and dependent animations all produce the
/// same begin/end times. Keep document timing data immutable.
struct SVGAnimationInstant {
	let time: Double
	let received: Double

	init(_ time: Double, received: Double? = nil) {
		self.time = time
		self.received = received ?? time
	}
}

struct SVGAnimationInstances {
	private(set) var latestInput: TimeInterval = 0
	var starts = [Int: [SVGAnimationInstant]]()
	var stops = [Int: [SVGAnimationInstant]]()

	mutating func record(_ event: SVGEvent, bindings: [SVGAnimationBinding]) -> Bool {
		var changed = false
		for binding in bindings where event.matches(binding.id) {
			let time = event.timestamp + binding.offset
			guard time.isFinite else { continue }
			let instant = SVGAnimationInstant(time, received: event.timestamp)
			if binding.begins {
				changed = Self.insert(instant, at: binding.track, in: &starts) || changed
			} else {
				changed = Self.insert(instant, at: binding.track, in: &stops) || changed
			}
		}
		if changed { latestInput = max(latestInput, event.timestamp) }
		return changed
	}

	private static func insert(_ instant: SVGAnimationInstant, at key: Int, in values: inout [Int: [SVGAnimationInstant]]) -> Bool {
		guard values[key]?.last?.time != instant.time else { return false }
		// Bound repeated pointer input without losing the initial start
		// used by restart="never".
		if values[key, default: []].count >= 1024 { values[key]?.removeSubrange(1..<513) }
		values[key, default: []].append(instant)
		return true
	}
}

struct SVGAnimationBinding {
	let track: Int
	let id: String
	let begins: Bool
	let offset: Double
}

struct SVGAnimationTrack {
	let id: String
	let targetID: String
	let timing: SVGAnimationTimingData
	let begin: [SVGAnimationTrigger]
	let end: [SVGAnimationTrigger]

	init(_ element: SVGAnimationElement) {
		let target: SVGAnimationTarget?
		switch element {
		case .animate(let data): (id, target, timing) = (data.id, data.target, data.timing)
		case .animateMotion(let data): (id, target, timing) = (data.id, data.target, data.timing)
		case .animateTransform(let data): (id, target, timing) = (data.id, data.target, data.timing)
		case .set(let data): (id, target, timing) = (data.id, data.target, data.timing)
		case .discard(let data): (id, target, timing) = (data.id, data.target, data.timing)
		}
		let name = target?.animationTargetID ?? ""
		targetID = name
		begin = timing.begin.compactMap { SVGAnimationTrigger($0, target: name) }
		end = timing.end.compactMap { SVGAnimationTrigger($0, target: name) }
	}
}

/// Resolved active time, including truncation by an accepted restart.
/// Sampling and lifecycle callbacks use exactly these boundaries.
struct SVGAnimationWindow {
	let start: Double
	let firstSample: Double
	var end: Double
	let duration: Double
	let span: Double
	let freezes: Bool

	func iteration(_ index: Int) -> Double? {
		let instant = start + duration * Double(index)
		return instant.isFinite && instant > start && instant < min(end, start + span) ? instant : nil
	}

	static func resolve(_ timing: SVGAnimationTimingData, starts: [SVGAnimationInstant], stops: [SVGAnimationInstant]) -> [Self] {
		let duration = timing.dur.clockSeconds ?? .infinity
		guard duration > 0 else { return [] }
		let repeating: Double
		switch timing.repeatCount {
		case .number(_, let count): repeating = duration * count
		case .indefinite: repeating = .infinity
		default: repeating = timing.repeatDur == nil ? duration : .infinity
		}
		let span = min(repeating, timing.repeatDur?.clockSeconds ?? .infinity)
		let lower = max(0, timing.min.clockSeconds ?? 0)
		let upper = timing.max?.clockSeconds ?? .infinity
		let stops = stops.map(\.time).filter(\.isFinite).sorted()
		var result: [Self] = []
		var stopIndex = 0
		let ordered = starts.filter { $0.time.isFinite }.sorted {
			$0.time == $1.time ? $0.received < $1.received : $0.time < $1.time
		}
		for instant in ordered {
			let start = instant.time
			if let old = result.last {
				if timing.restart == .never { break }
				if start == old.start || (timing.restart == .whenNotActive && start < old.end) { continue }
			}
			while stopIndex < stops.count, stops[stopIndex] < start { stopIndex += 1 }
			let end = stopIndex < stops.count ? stops[stopIndex] : .infinity
			let clipped = min(span, end - start)
			let bounded = upper >= lower ? min(upper, max(lower, clipped)) : clipped
			let finish = start + bounded
			guard instant.received <= finish else { continue }
			// A negative input offset resolves a past begin. Chromium retains
			// that start for sync and progress but first paints at the next
			// repeat or frozen end. Scheduled offsets already known in
			// advance (e.g. other.end - 250ms) can paint from the start.
			let firstSample: Double
			if instant.received > start {
				let next = duration.isFinite ? start + ceil((instant.received - start) / duration) * duration : .infinity
				firstSample = min(next, finish)
			} else {
				firstSample = start
			}
			if let old = result.last, start < old.end { result[result.count - 1].end = start }
			result.append(Self(start: start, firstSample: firstSample, end: finish, duration: duration,
							   span: span, freezes: timing.freezesAtEnd))
		}
		return result
	}
}

/// Compile once for the current input history, outside the display tick.
/// A dependency is resolved before its consumer regardless of XML order.
struct SVGAnimationPlan {
	let latestInput: TimeInterval
	let tracks: [SVGAnimationTrack]
	let windows: [[SVGAnimationWindow]]
	var bindings: [SVGEvent.Kind: [SVGAnimationBinding]] = [:]
	var interests = SVGEventInterests()

	init(_ document: SVGDocument, instances: SVGAnimationInstances = .init()) {
		latestInput = instances.latestInput
		let tracks = document.animations.map(SVGAnimationTrack.init)
		self.tracks = tracks
		var named = [String: Int]()
		for (i, track) in tracks.enumerated() {
			if !track.id.isEmpty, named[track.id] == nil { named[track.id] = i }
			guard !track.targetID.isEmpty else { continue }
			for (begins, triggers) in [(true, track.begin), (false, track.end)] {
				for trigger in triggers {
					guard case .input(let kind) = trigger.source else { continue }
					interests.insert(kind, id: trigger.id)
					bindings[kind, default: []].append(.init(track: i, id: trigger.id, begins: begins, offset: trigger.offset))
				}
			}
		}

		var resolved = [[SVGAnimationWindow]?](repeating: nil, count: tracks.count)
		var visiting = Set<Int>()
		var budget = 65_536
		func resolve(_ i: Int) -> [SVGAnimationWindow] {
			if let ready = resolved[i] { return ready }
			// A back edge has no independent time. Ignore it, retaining
			// any ordinary clock or input times on the participating tracks.
			guard visiting.count < 64, visiting.insert(i).inserted else { return [] }
			defer { visiting.remove(i) }
			let track = tracks[i]
			func times(_ triggers: [SVGAnimationTrigger], _ clocks: [SVGAnimationTimeValue], _ input: [SVGAnimationInstant]?) -> [SVGAnimationInstant] {
				var times = clocks.compactMap(\.clockSeconds).map { SVGAnimationInstant($0) }
				if let input { times.append(contentsOf: input) }
				for trigger in triggers {
					if case .input = trigger.source { continue }
					guard let other = named[trigger.id] else { continue }
					for window in resolve(other) {
						guard budget > 0 else { return times }
						budget -= 1
						let base: Double?
						switch trigger.source {
						case .begin: base = window.start
						case .end: base = window.end
						case .iteration(let n): base = window.iteration(n)
						case .input: base = nil
						}
						if let base, base.isFinite { times.append(SVGAnimationInstant(base + trigger.offset)) }
					}
				}
				return times
			}
			let starts = times(track.begin, track.timing.begin, instances.starts[i])
			let stops = times(track.end, track.timing.end, instances.stops[i])
			let result = SVGAnimationWindow.resolve(track.timing, starts: starts, stops: stops)
			resolved[i] = result
			return result
		}
		windows = tracks.indices.map { resolve($0) }
	}
}

