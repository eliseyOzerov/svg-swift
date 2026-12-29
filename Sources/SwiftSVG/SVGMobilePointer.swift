#if os(iOS)
import UIKit

extension SVGInteractionBridge {
	/// Local pointer input for iPad mice and trackpads. A gesture belongs
	/// only to the SVG that requested that kind of event.
	@MainActor
	final class Pointer: NSObject, UIPointerInteractionDelegate, UIGestureRecognizerDelegate {
		private weak var surface: Surface?
		private weak var hovered: Action?
		private var style: UIPointerInteraction?
		private var hover: UIHoverGestureRecognizer?
		private var scroll: UIPanGestureRecognizer?
		private weak var wheelTarget: Action?
		private var wheelLocation = CGPoint.zero

		func update(on surface: Surface) {
			self.surface = surface
			let nodes = surface.scene.nodes
			let wantsStyle = nodes.contains { !$0.disabled && ($0.attributes["cursor"] != nil || $0.url != nil) }
			let wantsHover = nodes.contains {
				!$0.disabled && !$0.eventKinds.isDisjoint(with: [.pointerEnter, .pointerLeave, .pointerMove])
			}
			let wantsScroll = nodes.contains { !$0.disabled && $0.eventKinds.contains(.wheel) }
			if wantsStyle {
				if let style { style.invalidate() }
				else {
					let interaction = UIPointerInteraction(delegate: self)
					surface.addInteraction(interaction)
					style = interaction
				}
			} else if let style {
				surface.removeInteraction(style)
				self.style = nil
			}
			if wantsHover && hover == nil {
				let gesture = UIHoverGestureRecognizer(target: self, action: #selector(pointed))
				gesture.cancelsTouchesInView = false
				surface.addGestureRecognizer(gesture)
				hover = gesture
			} else if !wantsHover, let hover {
				surface.removeGestureRecognizer(hover)
				self.hover = nil
				hovered = nil
			}
			if wantsScroll && scroll == nil {
				let gesture = UIPanGestureRecognizer(target: self, action: #selector(scrolled))
				gesture.allowedTouchTypes = []
				gesture.allowedScrollTypesMask = .all
				gesture.cancelsTouchesInView = false
				gesture.delegate = self
				surface.addGestureRecognizer(gesture)
				scroll = gesture
			} else if !wantsScroll, let scroll {
				surface.removeGestureRecognizer(scroll)
				self.scroll = nil
				wheelTarget = nil
			}
		}

		// Scroll observations must not cancel an enclosing ScrollView.
		func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
			shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
			gestureRecognizer === scroll
		}

		@objc private func pointed(_ gesture: UIHoverGestureRecognizer) {
			guard let surface, gesture === hover else { return }
			let point = gesture.location(in: surface)
			var next: Action?
			if gesture.state == .began || gesture.state == .changed,
			   let i = surface.scene.index(at: point), !surface.scene.nodes[i].disabled {
				next = surface.action(at: i)
			}
			if hovered !== next {
				_ = hovered?.send(.pointerLeave, point.x.isFinite && point.y.isFinite ? point : nil)
				hovered = next
				_ = next?.send(.pointerEnter, point)
			}
			if gesture.state == .changed { _ = next?.send(.pointerMove, point) }
		}

		// Scroll events have a hit point, but a pan recognizer with no
		// fingers need not provide a touch location. Keep the hit locally
		// and revoke it if the control is replaced during scrolling.
		func hitWheel(_ action: Action, at point: CGPoint) {
			wheelLocation = point
			wheelTarget = action
		}

		@objc private func scrolled(_ gesture: UIPanGestureRecognizer) {
			guard let surface, gesture === scroll else { return }
			defer {
				if gesture.state != .began && gesture.state != .changed { wheelTarget = nil }
			}
			guard gesture.state == .began || gesture.state == .changed || gesture.state == .ended else { return }
			let distance = gesture.translation(in: surface)
			gesture.setTranslation(.zero, in: surface)
			guard distance != .zero, distance.x.isFinite, distance.y.isFinite,
				  let wheelTarget, let index = surface.scene.index(at: wheelLocation), surface.actions[index] === wheelTarget,
				  let event = surface.scene.input(.wheel, at: index, location: wheelLocation,
					delta: CGSize(width: distance.x, height: distance.y)) else { return }
			surface.input?(event)
		}

		func pointerInteraction(_ interaction: UIPointerInteraction, regionFor request: UIPointerRegionRequest,
								defaultRegion: UIPointerRegion) -> UIPointerRegion? {
			guard let surface, interaction === style,
				  let i = surface.scene.index(at: request.location), !surface.scene.nodes[i].disabled,
				  cursor(at: i, in: surface) != nil else { return nil }
			// A region covering the whole bounding box would also cover
			// holes, clipped areas and graphics painted over the target.
			let point = request.location
			let rect = CGRect(x: point.x - 0.5, y: point.y - 0.5, width: 1, height: 1)
			return UIPointerRegion(rect: rect, identifier: i)
		}

		func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
			guard let surface, interaction === style, let i = region.identifier as? Int,
				  surface.scene.index(at: CGPoint(x: region.rect.midX, y: region.rect.midY)) == i,
				  !surface.scene.nodes[i].disabled else { return nil }
			switch cursor(at: i, in: surface) {
			case "pointer": return UIPointerStyle(shape: .path(Self.hand()))
			case "text": return UIPointerStyle(shape: .verticalBeam(length: 18))
			default: return nil
			}
		}

		private func cursor(at index: Int, in surface: Surface) -> String? {
			switch surface.scene.nodes[index].attributes["cursor"] {
			case "pointer": "pointer"
			case "text": "text"
			case "default": nil
			default: surface.scene.activationRequest(at: index) == nil ? nil : "pointer"
			}
		}

		private static func hand() -> UIBezierPath {
			let path = UIBezierPath()
			path.move(to: CGPoint(x: 5, y: 12))
			path.addLine(to: CGPoint(x: 5, y: 2))
			path.addArc(withCenter: CGPoint(x: 7, y: 2), radius: 2, startAngle: .pi, endAngle: 2 * .pi, clockwise: true)
			path.addLine(to: CGPoint(x: 9, y: 7))
			for n in 0..<3 {
				let x = 9 + 3 * CGFloat(n), y = 8 + CGFloat(n)
				path.addLine(to: CGPoint(x: x, y: y))
				path.addArc(withCenter: CGPoint(x: x + 1.5, y: y), radius: 1.5,
							startAngle: .pi, endAngle: 2 * .pi, clockwise: true)
			}
			path.addCurve(to: CGPoint(x: 16, y: 22), controlPoint1: CGPoint(x: 18, y: 16), controlPoint2: CGPoint(x: 18, y: 18))
			path.addLine(to: CGPoint(x: 7, y: 22))
			path.addLine(to: CGPoint(x: 0.5, y: 13))
			path.addQuadCurve(to: CGPoint(x: 3, y: 10.5), controlPoint: CGPoint(x: -1, y: 9))
			path.close()
			return path
		}
	}
}
#endif
