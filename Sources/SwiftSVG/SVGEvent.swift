import CoreGraphics
import Foundation

/// A native input or animation boundary observed by an SVG view.
/// No script or event attribute is evaluated to produce this value.
public struct SVGEvent: Equatable, Sendable {
	/// A click includes a tap, a keyboard activation or an accessibility press.
	public enum Kind: String, Sendable, CaseIterable {
		case click, doubleClick
		case pointerDown, pointerUp, pointerMove, pointerEnter, pointerLeave, pointerCancel
		case dragStart, drag, dragEnd
		case focus, blur, keyDown, keyUp, wheel
		case animationBegin, animationRepeat, animationEnd

		var isAnimation: Bool {
			switch self {
			case .animationBegin, .animationRepeat, .animationEnd: true
			default: false
			}
		}
	}

	/// The observed action.
	public let kind: Kind
	/// The painted or animated element. Unnamed elements use parser-generated IDs.
	public let targetID: String
	/// Input ancestors from the nearest outward, including containing links and groups.
	public let ancestorIDs: [String]
	/// Time in seconds on the SVG document clock.
	public let timestamp: TimeInterval
	/// Pointer location in view points from the upper-left corner, when available.
	public let location: CGPoint?
	/// Characters from a native key event, when available.
	public let key: String?
	/// Scrolling deltas supplied by a wheel event.
	public let scrollDelta: CGSize?
	/// The animation element's ID for begin, repeat and end notifications.
	public let animationID: String?
	/// One for the first repeat, two for the second and so on.
	public let repeatIndex: Int?

	init(_ kind: Kind, targetID: String, ancestorIDs: [String] = [], timestamp: TimeInterval,
		 location: CGPoint? = nil, key: String? = nil, scrollDelta: CGSize? = nil,
		 animationID: String? = nil, repeatIndex: Int? = nil) {
		self.kind = kind
		self.targetID = targetID
		self.ancestorIDs = ancestorIDs
		self.timestamp = timestamp
		self.location = location
		self.key = key
		self.scrollDelta = scrollDelta
		self.animationID = animationID
		self.repeatIndex = repeatIndex
	}

	func matches(_ id: String) -> Bool {
		id == targetID || id == animationID || ancestorIDs.contains(id)
	}
}

struct SVGEventHandler {
	let kind: SVGEvent.Kind?
	let id: String?
	let action: @MainActor (SVGEvent) -> Void

	@MainActor func callAsFunction(_ event: SVGEvent) {
		guard kind == nil || kind == event.kind, id.map(event.matches) ?? true else { return }
		action(event)
	}
}

public extension SVG {
	/// Observe native input on painted elements and animation lifecycle events.
	/// The callback runs on the main actor. It does not replace link activation.
	func onSVGEvent(_ action: @escaping @MainActor (SVGEvent) -> Void) -> SVG {
		var copy = self
		copy.eventHandlers.append(.init(kind: nil, id: nil, action: action))
		return copy
	}

	/// Observe one event kind. A supplied ID selects an input subtree, or an
	/// animation or its target. A matching event calls this handler only once.
	func onSVGEvent(_ kind: SVGEvent.Kind, for id: String? = nil,
					perform action: @escaping @MainActor (SVGEvent) -> Void) -> SVG {
		var copy = self
		copy.eventHandlers.append(.init(kind: kind, id: id, action: action))
		return copy
	}
}

/// Subscribe only to requested inputs. Unrelated graphics remain passive
/// and a document containing only script attributes never installs a target.
struct SVGEventInterests {
	private var all: Set<SVGEvent.Kind> = []
	private var named: [String: Set<SVGEvent.Kind>] = [:]

	var isEmpty: Bool { all.isEmpty && named.isEmpty }

	mutating func insert(_ kind: SVGEvent.Kind, id: String?) {
		guard !kind.isAnimation else { return }
		if let id { named[id, default: []].insert(kind) }
		else { all.insert(kind) }
	}

	mutating func include(_ handlers: [SVGEventHandler]) {
		for handler in handlers {
			if let kind = handler.kind { insert(kind, id: handler.id) }
			else {
				for kind in SVGEvent.Kind.allCases { insert(kind, id: handler.id) }
			}
		}
	}

	func kinds(for id: String) -> Set<SVGEvent.Kind> {
		guard let local = named[id] else { return all }
		return local.union(all)
	}
}

/// A platform input on the currently displayed scene. This carries no
/// closures so its lifetime cannot retain either the host or the view.
struct SVGNativeInput {
	let kind: SVGEvent.Kind
	let targetID: String
	let ancestorIDs: [String]
	let location: CGPoint?
	let key: String?
	let scrollDelta: CGSize?

	func event(at time: TimeInterval) -> SVGEvent {
		SVGEvent(kind, targetID: targetID, ancestorIDs: ancestorIDs, timestamp: time,
				 location: location, key: key, scrollDelta: scrollDelta)
	}
}

