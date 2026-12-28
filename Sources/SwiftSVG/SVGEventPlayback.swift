import Foundation
import Observation

/// Each mounted SVG owns its input history. Only a new instance time
/// invalidates SwiftUI. Reading a frame or issuing notifications does not.
@MainActor @Observable
final class SVGEventPlayback {
	private(set) var revision = 0
	@ObservationIgnored private var source: SVGDocument?
	@ObservationIgnored private var instances = SVGAnimationInstances()
	@ObservationIgnored private var lastTime: Double?
	@ObservationIgnored private var lastBoundary: [SVGEvent] = []

	struct Frame: Equatable {
		let time: Double
		let revision: Int
		let document: SVGDocument
	}

	func plan(for document: SVGDocument) -> SVGAnimationPlan {
		_ = revision
		return SVGAnimationPlan(document, instances: source == document ? instances : .init())
	}

	func reset(for document: SVGDocument?) {
		guard source != document else { return }
		source = document
		instances = SVGAnimationInstances()
		lastTime = nil
		lastBoundary = []
	}

	func record(_ event: SVGEvent, document: SVGDocument, plan: SVGAnimationPlan) {
		guard let bindings = plan.bindings[event.kind] else { return }
		reset(for: document)
		if instances.record(event, bindings: bindings) { revision &+= 1 }
	}

	/// Include the previous endpoint so a click at a paused clock can
	/// create a new begin. Never issue the old endpoint a second time.
	func advance(to time: Double, document: SVGDocument, plan: SVGAnimationPlan) -> [SVGEvent] {
		guard time.isFinite else { return [] }
		reset(for: document)
		if let lastTime, time < lastTime {
			self.lastTime = time
			lastBoundary = plan.boundaries(from: time, through: time)
			return []
		}
		let events = plan.boundaries(from: lastTime ?? 0, through: time)
		let fresh = events.filter { event in
			event.timestamp != lastTime || !lastBoundary.contains(event)
		}
		lastTime = time
		lastBoundary = events.filter { $0.timestamp == time }
		return fresh
	}
}

extension SVGAnimationPlan {
	/// Bound work for tiny authored durations and large jumps. Enumerate
	/// only repeats within this tick, never all repeats since time zero.
	func boundaries(from lower: Double, through upper: Double) -> [SVGEvent] {
		var result: [SVGEvent] = []
		for (index, track) in tracks.enumerated() where !track.targetID.isEmpty {
			func append(_ kind: SVGEvent.Kind, at time: Double, iteration: Int? = nil) {
				guard lower <= time, time <= upper, time.isFinite else { return }
				result.append(SVGEvent(kind, targetID: track.targetID, timestamp: time,
									   animationID: track.id, repeatIndex: iteration))
			}
			for window in windows[index] {
				if window.start > upper || result.count >= 4096 { break }
				guard window.end >= lower, window.firstSample <= upper else { continue }
				if window.firstSample < window.end { append(.animationBegin, at: window.firstSample) }
				let first = max(1, floor((max(lower, window.firstSample) - window.start) / window.duration))
				if let initial = Int(exactly: first) {
					var n = initial
					while let time = window.iteration(n), time <= upper, result.count < 4096 {
						if time >= window.firstSample { append(.animationRepeat, at: time, iteration: n) }
						if n == Int.max { break }
						n += 1
					}
				}
				append(.animationEnd, at: window.end)
			}
		}
		// At a shared boundary finish the previous animation before
		// announcing the new one. Otherwise retain document order.
		return result.sorted {
			if $0.timestamp != $1.timestamp { return $0.timestamp < $1.timestamp }
			return $0.kind == .animationEnd && $1.kind != .animationEnd
		}
	}
}

