import CoreGraphics
import Foundation

/// A snapshot of the painted hit regions for one document time and size.
/// The platform views deliver input. Geometry and target selection live here.
struct SVGInteractionScene {
	struct Node {
		let id: String
		let parent: Int?
		let attributes: [String: String]
		let link: SVGLinkData?
		let label: String
		let help: String
		let hidden: Bool
		var disabled: Bool
		var frame: CGRect = .null
		var eventKinds = Set<SVGEvent.Kind>()
		// In the full event tree, sibling positions in the source stay
		// stable when display animation removes earlier painted nodes.
		var sourceIndex: Int?

		var url: URL? {
			guard let href = link?.href?.trimmingCharacters(in: .whitespacesAndNewlines),
				!href.isEmpty, let url = URL(string: href) else { return nil }
			if href.hasPrefix("#") { return url }
			// Hand user-activated web links to the host. A drawing must not
			// invoke arbitrary app schemes or read a file through a link.
			guard let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
				  let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
			return url
		}

		var tabIndex: Int? {
			attributes["tabindex"].flatMap(Int.init) ?? (url == nil ? nil : 0)
		}

		var role: String {
			attributes["role"]?.split(whereSeparator: \.isWhitespace).first?.lowercased()
				?? (url == nil ? "img" : "link")
		}

		var isAccessible: Bool {
			!hidden && !frame.isNull && role != "none" && role != "presentation"
				&& (!label.isEmpty || !help.isEmpty || attributes["role"] != nil || url != nil)
		}

		var receivesInput: Bool {
			url != nil || tabIndex != nil || attributes["cursor"] != nil || !eventKinds.isEmpty
		}
	}

	struct Clip {
		let path: CGPath
		let inverse: CGAffineTransform
		let rule: CGPathFillRule

		func contains(_ p: CGPoint) -> Bool { path.contains(p.applying(inverse), using: rule) }
	}

	struct Region {
		let node: Int?
		let path: CGPath
		let inverse: CGAffineTransform
		let clips: [Clip]
		let attributes: SVGPaintAttributes
		let stroke: CGPath?
		let textCells: Bool

		func contains(_ p: CGPoint) -> Bool {
			let policy = attributes.pointerEvents
			guard policy != .none, clips.allSatisfy({ $0.contains(p) }) else { return false }
			let point = p.applying(inverse)
			if policy == .boundingBox { return path.boundingBoxOfPath.contains(point) }
			let visible = attributes.visibility == .visible
			switch policy {
			case .visible, .visiblePainted, .visibleFill, .visibleStroke:
				guard visible else { return false }
			default: break
			}
			let painted = policy == .painted || policy == .visiblePainted
			if textCells {
				return (!painted || attributes.fill != .none || attributes.stroke != .none) && path.contains(point)
			}
			if policy != .stroke, policy != .visibleStroke, !painted || attributes.fill != .none,
				path.contains(point, using: attributes.fillRule == .evenOdd ? .evenOdd : .winding) {
				return true
			}
			guard policy != .fill, policy != .visibleFill, !painted || attributes.stroke != .none else { return false }
			return stroke?.contains(attributes.nonScalingStroke ? p : point) ?? false
		}
	}

	var nodes: [Node] = []
	var regions: [Region] = []
	var viewport: CGRect
	var interests = SVGEventInterests()

	/// A disabled host still exposes the same accessibility tree, with
	/// every control disabled regardless of any local ARIA declarations.
	func respectingHost(isEnabled: Bool) -> Self {
		guard !isEnabled else { return self }
		var result = self
		for i in result.nodes.indices { result.nodes[i].disabled = true }
		return result
	}

	func index(at point: CGPoint) -> Int? {
		guard viewport.contains(point) else { return nil }
		// Inert graphics can obscure a link. Stop at the first hit even
		// when there is no action to perform for that element.
		return regions.last(where: { $0.contains(point) })?.node
	}

	func hit(_ point: CGPoint) -> Node? { index(at: point).map { nodes[$0] } }

	func input(_ kind: SVGEvent.Kind, at index: Int, location: CGPoint? = nil,
			   key: String? = nil, delta: CGSize? = nil) -> SVGNativeInput? {
		guard nodes.indices.contains(index), !nodes[index].disabled,
			  nodes[index].eventKinds.contains(kind) else { return nil }
		var path: [String] = []
		var parent = nodes[index].parent
		while let i = parent {
			path.append(nodes[i].id)
			parent = nodes[i].parent
		}
		return SVGNativeInput(kind: kind, targetID: nodes[index].id, ancestorIDs: path,
							  location: location, key: key, scrollDelta: delta)
	}

	/// A link may span several native controls. A standalone shape
	/// activates only if the release still belongs to that same region.
	func isInsideTarget(_ index: Int, at point: CGPoint) -> Bool {
		activationTarget(index, at: point) != nil
	}

	func activationTarget(_ index: Int, at point: CGPoint) -> Int? {
		guard nodes.indices.contains(index), !nodes[index].disabled,
			  let release = self.index(at: point), !nodes[release].disabled else { return nil }
		if release == index { return index }
		guard let anchor = linkIndex(at: index), linkIndex(at: release) == anchor else { return nil }
		return anchor
	}

	func activationURL(at index: Int) -> URL? { activationRequest(at: index)?.url }

	func activationRequest(at index: Int) -> SVGLinkRequest? {
		guard nodes.indices.contains(index), !nodes[index].disabled,
			  let anchor = link(at: index), !anchor.disabled,
			  let link = anchor.link, let url = anchor.url else { return nil }
		return SVGLinkRequest(link: link, url: url)
	}

	/// Releasing over a sibling in the same anchor still activates it.
	/// Distinct anchors may have identical destinations.
	func isInsideLink(_ index: Int, at point: CGPoint) -> Bool {
		guard let hit = self.index(at: point), !nodes[hit].disabled,
			  let anchor = linkIndex(at: index) else { return false }
		return anchor == linkIndex(at: hit)
	}

	func link(at index: Int) -> Node? { linkIndex(at: index).map { nodes[$0] } }

	func linkIndex(at index: Int) -> Int? {
		var position: Int? = index
		while let i = position, nodes.indices.contains(i) {
			if nodes[i].url != nil { return i }
			position = nodes[i].parent
		}
		return nil
	}
}

extension SVGDocument {
	var needsInteraction: Bool {
		if !selectedElementTitles.isEmpty || !selectedElementDescriptions.isEmpty { return true }
		// Check only definitions the document actually uses. Repeated and
		// recursive references only need to be inspected once.
		var visited = Set<String>()
		var stack = [elements]
		while let group = stack.popLast() {
			for element in group {
				if element.hasInteractionAttributes { return true }
				if case .use(let use) = element {
					let key = use.href.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
					if visited.insert(key).inserted,
					   let referenced = defs.reusableElements[key] ?? defs.symbols[key]?.children {
						stack.append(referenced)
					}
				} else if !element.children.isEmpty {
					stack.append(element.children)
				}
			}
		}
		return false
	}

	func accessibleText(_ references: String?) -> String {
		guard let references else { return "" }
		let order = references.split(whereSeparator: \.isWhitespace).map(String.init)
		var missing = Set(order)
		var values = [String: String]()
		var stack = Array(elements.reversed())
		while !missing.isEmpty, let element = stack.popLast() {
			if missing.remove(element.elementID) != nil { values[element.elementID] = element.textContent }
			if case .text(let text) = element {
				// Inline anchors share the parent's text flow. Looking at
				// the link's element children alone would lose its label.
				let labels = text.inlineLabels
				for (i, link) in text.inlineLinks.enumerated() where missing.remove(link.elementID) != nil {
					values[link.elementID] = labels[i]
				}
			} else {
				stack.append(contentsOf: element.children.reversed())
			}
		}
		return order.compactMap { id in
			values[id] ?? rootTitles.first { $0.id == id }?.text ?? rootDescriptions.first { $0.id == id }?.text
		}.filter { !$0.isEmpty }.joined(separator: " ")
	}
}

private extension SVGTextSpan {
	var contributesToLabel: Bool {
		unknownAttributes["aria-hidden"] != "true" && attributes?.display != SVGDisplay.none &&
			(attributes?.visibility ?? .visible) == .visible
	}
}

private extension SVGTextData {
	var inlineLabels: [Int: String] {
		guard !inlineLinks.isEmpty else { return [:] }
		var labels = [Int: String]()
		for span in spans where span.contributesToLabel {
			if let i = span.inlineLinkIndex {
				labels[i, default: ""].append(span.layoutText)
			}
		}
		return labels
	}
}

extension SVGElement {
	var extraAttributes: [String: String] {
		switch self {
		case .path(let data): data.unknownAttributes
		case .rect(let data): data.unknownAttributes
		case .circle(let data): data.unknownAttributes
		case .ellipse(let data): data.unknownAttributes
		case .line(let data): data.unknownAttributes
		case .polygon(let data): data.unknownAttributes
		case .polyline(let data): data.unknownAttributes
		case .group(let data): data.unknownAttributes
		case .switch(let data): data.unknownAttributes
		case .link(let data): data.unknownAttributes
		case .svg(let data): data.unknownAttributes
		case .unknown(let data): data.unknownAttributes
		case .use(let data): data.unknownAttributes
		case .image(let data): data.unknownAttributes
		case .foreignObject(let data): data.unknownAttributes
		case .text(let data): data.unknownAttributes
		}
	}

	var textContent: String {
		if case .text(let text) = self {
			return text.spans.filter(\.contributesToLabel).map(\.layoutText).joined()
		}
		return children.map(\.textContent).filter { !$0.isEmpty }.joined(separator: " ")
	}

	var hasInteractionAttributes: Bool {
		if case .link(let link) = self, link.href != nil { return true }
		return attributes?.cursor != nil || extraAttributes.keys.contains {
			$0.hasPrefix("aria-") || ["role", "tabindex", "autofocus", "cursor"].contains($0)
		}
	}

	var geometryPath: Path? {
		switch self {
		case .path(let data): data.path
		case .rect(let data): data.path
		case .circle(let data): data.path
		case .ellipse(let data): data.path
		case .line(let data): data.path
		case .polygon(let data): data.path
		case .polyline(let data): data.path
		default: nil
		}
	}
}

extension SVGCanvasRenderer {
	/// An explicit stack keeps repeated symbols and nested groups off
	/// the call stack. Process each child before the next sibling so
	/// hit testing still follows the exact document painting order.
	private struct Branch {
		let renderer: SVGCanvasRenderer
		let elements: [SVGElement]
		let parent: Int?
		let transform: Transform
		let clips: [SVGInteractionScene.Clip]
		var cursor = 0
	}

	func interactionScene(interests: SVGEventInterests = .init()) -> SVGInteractionScene {
		var scene = SVGInteractionScene(viewport: CGRect(origin: .zero, size: size), interests: interests)
		guard let rootTransform, document.rootAttributes.display != .none else { return scene }
		if let clip = document.rootAttributes.viewportClip {
			scene.viewport = scene.viewport.intersection(clip.rect(in: size))
		}
		let transform = rootTransform.concatenating(document.rootAttributes.transform)
		var clips: [SVGInteractionScene.Clip] = []
		if let clip = clipPath(from: document.rootAttributes.clipPath, bounds: document.viewBox) {
			clips.append(.init(path: clip.path, inverse: transform.cgAffineTransform.inverted(),
							   rule: clip.fillRule == .evenOdd ? .evenOdd : .winding))
		}
		let timeline = animationTimeline
		var root: Int?
		if !interests.isEmpty, let id = document.id, !id.isEmpty {
			// A root listener observes painted descendants. Empty viewport
			// space remains transparent to the enclosing SwiftUI hierarchy.
			root = scene.nodes.count
			scene.nodes.append(.init(id: id, parent: nil, attributes: [:], link: nil, label: "", help: "",
				hidden: document.unknownAttributes["aria-hidden"] == "true",
				disabled: document.unknownAttributes["aria-disabled"] == "true", eventKinds: interests.kinds(for: id), sourceIndex: -1))
		}
		var stack = [Branch(renderer: self, elements: document.elements, parent: root, transform: transform, clips: clips)]
		while var branch = stack.popLast() {
			guard branch.cursor < branch.elements.count else { continue }
			let element = branch.elements[branch.cursor]
			branch.cursor += 1
			if branch.cursor < branch.elements.count { stack.append(branch) }
			if let child = branch.renderer.collect(element, at: branch.cursor - 1, in: &scene, timeline: timeline, parent: branch.parent,
												   transform: branch.transform, clips: branch.clips) {
				stack.append(child)
			}
		}
		return scene
	}

	/// Geometry links and inline anchors share URL, label and disabled
	/// state resolution. Only the source of their hit regions differs.
	private func addNode(for element: SVGElement, to scene: inout SVGInteractionScene, parent: Int?,
						 sourceIndex: Int, text: String? = nil, defaultRole: String? = nil) -> Int {
		let id = element.elementID
		let parentEvents = parent.map { scene.nodes[$0].eventKinds } ?? []
		let events = scene.interests.kinds(for: id).union(parentEvents)
		var attributes = element.extraAttributes
		if attributes["role"] == nil { attributes["role"] = defaultRole }
		attributes["cursor"] = element.attributes?.cursor
		let link: SVGLinkData? = if case .link(let item) = element { item } else { nil }
		let labelled = document.accessibleText(attributes["aria-labelledby"])
		let described = document.accessibleText(attributes["aria-describedby"])
		let canLabel = link != nil || element.hasInteractionAttributes || defaultRole != nil || document.selectedElementDescriptions[id] != nil
		let label = !labelled.isEmpty ? labelled : attributes["aria-label"] ?? document.selectedElementTitles[id]?.text
			?? link?.xlinkTitle ?? text ?? (canLabel ? element.textContent : "")
		let help = !described.isEmpty ? described : attributes["aria-description"] ?? document.selectedElementDescriptions[id]?.text ?? ""
		let hidden = attributes["aria-hidden"] == "true" || (parent.map { scene.nodes[$0].hidden } ?? false)
		let disabled = attributes["aria-disabled"] == "true" || (parent.map { scene.nodes[$0].disabled } ?? false)
		let index = scene.nodes.count
		scene.nodes.append(.init(id: id, parent: parent, attributes: attributes, link: link, label: label, help: help,
								 hidden: hidden, disabled: disabled, eventKinds: events,
								 sourceIndex: scene.interests.isEmpty ? nil : sourceIndex))
		return index
	}

	private func collect(_ source: SVGElement, at sourceIndex: Int, in scene: inout SVGInteractionScene, timeline: SVGAnimationTimeline?,
						 parent: Int?, transform: Transform, clips: [SVGInteractionScene.Clip]) -> Branch? {
		let element = (timeline?.applying(to: source) ?? source).viewportRepresentation
		guard let attrs = element.attributes, attrs.display != .none else { return nil }
		var world = transform.concatenating(attrs.transform)
		var descendants = self
		var copyBounds: Rect?
		if case .use(let use) = element {
			let key = use.href.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
			guard let instance = followingUse(key) else { return nil }
			descendants = instance
			world = world.translatedBy(x: use.x, y: use.y)
			if attrs.clipPath != .none { copyBounds = instance.referencedBounds(key, use: use, timeline: timeline) }
		}
		let determinant = world.a * world.d - world.b * world.c
		guard determinant.isFinite, determinant != 0, world.tx.isFinite, world.ty.isFinite else { return nil }
		let inverse = world.cgAffineTransform.inverted()
		let id = element.elementID
		var index = parent
		// Plain text can be the target of an accessibility ID reference.
		let textTarget = if case .text = element { !id.isEmpty } else { false }
		if !scene.interests.isEmpty || textTarget || element.hasInteractionAttributes ||
			document.selectedElementTitles[id] != nil || document.selectedElementDescriptions[id] != nil {
			let role: String? = if case .text(let data) = element, textTarget {
				data.inlineLinks.isEmpty ? "text" : "group"
			} else { nil }
			index = addNode(for: element, to: &scene, parent: parent, sourceIndex: sourceIndex, defaultRole: role)
		}
		var clips = clips
		var path = element.geometryPath?.cgPath
		var textLayout: SVGTextLayout?
		if case .text(let text) = element {
			let layout = SVGTextLayout(text, document: document, forInteraction: true)
			guard !layout.bounds.isEmpty else { return nil }
			let box = layout.bounds
			copyBounds = Rect(x: box.minX, y: box.minY, width: box.width, height: box.height)
			textLayout = layout
		}
		if case .image(let image) = element {
			path = CGPath(rect: CGRect(x: image.x, y: image.y, width: image.width, height: image.height), transform: nil)
		}
		if attrs.clipPath != .none {
			let localBounds: Rect? = path.map {
				let r = $0.boundingBoxOfPath
				return Rect(x: r.minX, y: r.minY, width: r.width, height: r.height)
			} ?? copyBounds ?? bounds(for: element.children, timeline: timeline)
			if let clip = clipPath(from: attrs.clipPath, bounds: localBounds) {
				clips.append(.init(path: clip.path, inverse: inverse, rule: clip.fillRule == .evenOdd ? .evenOdd : .winding))
			}
		}

		func addRegion(_ path: CGPath, _ attrs: SVGPaintAttributes, node index: Int?, textCells: Bool = false) {
			let strokeWidth = options.strokeWidth ?? attrs.strokeWidth
			let testsStroke = attrs.stroke != .none || [.visible, .all, .visibleStroke, .stroke].contains(attrs.pointerEvents)
			let matrix = world.cgAffineTransform
			let stroke = !textCells && testsStroke ? attrs.outline(of: path, width: strokeWidth, transform: matrix) : nil
			var rect = path.boundingBoxOfPath.applying(matrix)
			if let stroke, attrs.stroke != .none {
				let extent = stroke.boundingBoxOfPath
				rect = rect.union(attrs.nonScalingStroke ? extent : extent.applying(matrix))
			}
			rect = rect.intersection(scene.viewport)
			for clip in clips {
				rect = rect.intersection(clip.path.boundingBoxOfPath.applying(clip.inverse.inverted()))
			}
			if attrs.visibility == .visible, !rect.isEmpty {
				var owner = index
				while let i = owner {
					scene.nodes[i].frame = scene.nodes[i].frame.union(rect)
					owner = scene.nodes[i].parent
				}
			}
			scene.regions.append(.init(node: index, path: path, inverse: inverse, clips: clips,
									   attributes: attrs, stroke: stroke, textCells: textCells))
		}
		if let textLayout, case .text(let text) = element {
			var anchors = [Int: Int]()
			if !text.inlineLinks.isEmpty {
				let labels = text.inlineLabels
				for (i, anchor) in text.inlineLinks.enumerated() where anchor.hasInteractionAttributes || !scene.interests.isEmpty {
					anchors[i] = addNode(for: anchor, to: &scene, parent: index, sourceIndex: i, text: labels[i])
				}
			}
			for run in textLayout.runs {
				if let cells = run.cells {
					let owner = run.inlineLinkIndex.flatMap { anchors[$0] } ?? index
					addRegion(cells, run.attributes, node: owner, textCells: true)
				}
			}
			return nil
		}
		if let path {
			addRegion(path, attrs, node: index)
			return nil
		}

		var children = element.children
		switch element {
		case .svg(let svg):
			let viewport = svg.viewportBounds
			guard viewport.width > 0 && viewport.height > 0 else { return nil }
			if let visible = svg.visibleViewport {
				guard !visible.isEmpty else { return nil }
				clips.append(.init(path: CGPath(rect: visible, transform: nil), inverse: inverse, rule: .winding))
			}
			world = world.concatenating(svg.contentPlacement)
		case .use(let use):
			let key = use.href.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
			if let referenced = document.defs.reusableElements[key] {
				children = referenced
			} else if let symbol = document.defs.symbols[key] {
				let viewport = symbol.viewport(for: use)
				guard symbol.attributes.canRenderChildren, viewport.width > 0, viewport.height > 0 else { return nil }
				if !symbol.attributes.overflowVisible {
					clips.append(.init(path: CGPath(rect: viewport.cgRect, transform: nil), inverse: inverse, rule: .winding))
				}
				children = symbol.children
				world = world.concatenating(symbol.placement(for: use))
			}
		default: break
		}
		guard !children.isEmpty else { return nil }
		return Branch(renderer: descendants, elements: children, parent: index, transform: world, clips: clips)
	}
}
