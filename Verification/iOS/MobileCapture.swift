// Public SwiftSVG API only. The simulator stays headless and the host window
// stays hidden. This diagnostic never changes the macOS or browser results.
import Accessibility
import Foundation
import SwiftSVG
import SwiftUI
import UIKit
import XCTest

private struct Shot: Decodable {
	let name, svg, group: String
	let w, h: Int
	let t: Double
}

private struct Probe: Decodable {
	let id: Int
	let name, kind, a, b: String
}

private struct Plan: Decodable {
	let shots: [Shot]
	let probes: [Probe]
	let events: [EventFixture]
}

private struct Observed: Codable, Equatable {
	var access = [String: String]()
	var center = [String]()
	var edge = [String]()
	var defaultURLs = [String]()
	var intents = [String]()
	var languages = [String]()
	var taps = [String]()
	var metadata = [String]()
	var before = ""
	var after = ""
}

private final class PointerRequest: UIPointerRegionRequest {
	var point = CGPoint.zero
	override var location: CGPoint { point }
}

private final class PointerEvent: UIEvent {
	override var type: UIEvent.EventType { .hover }
}

@MainActor
private final class Host {
	let controller = UIHostingController(rootView: AnyView(EmptyView()))
	let window = UIWindow(frame: .init(x: 0, y: 0, width: 100, height: 100))
	var observation = Observed()
	private var outside = false
	private var view: UIView { controller.view }

	init() {
		controller.safeAreaRegions = []
		window.rootViewController = controller
		window.addSubview(view)
		view.frame = window.bounds
		controller.beginAppearanceTransition(true, animated: false)
		controller.endAppearanceTransition()
	}

	func close() {
		XCTAssertTrue(window.isHidden && !window.isKeyWindow)
		window.rootViewController = nil
	}

	func mount(_ document: SVGDocument, observeClick: Bool) {
		var svg = SVG(document, options: .init(animationTime: 0.6)).preservingOriginalColors()
			.onSVGLink { [weak self] in self?.link($0) }
		if observeClick {
			svg = svg.onSVGEvent(.click) { [weak self] in self?.observation.taps.append($0.targetID) }
		}
		controller.rootView = AnyView(svg.frame(width: 100, height: 100)
			.environment(\.accessibilityEnabled, true)
			.environment(\.locale, Locale(identifier: "en_US"))
			.environment(\.colorScheme, .light)
			.environment(\.openURL, OpenURLAction { [weak self] url in
				self?.observation.defaultURLs.append(url.absoluteString)
				return .handled
			}))
		layout()
	}

	private func layout() {
		_ = controller.sizeThatFits(in: window.bounds.size)
		window.layoutIfNeeded()
		view.setNeedsLayout()
		view.layoutIfNeeded()
	}

	private func link(_ link: SVGLinkRequest) {
		if outside { observation.edge.append(link.url.absoluteString); return }
		observation.center.append(link.url.absoluteString)
		observation.languages.append(link.destinationLanguage ?? "")
		switch link.action {
		case .navigate: observation.intents.append("same context")
		case .newContext: observation.intents.append("new context")
		case .download(let name): observation.intents.append("export " + (name ?? ""))
		}
	}

	func tap(edge: Bool) {
		outside = edge
		let d: CGFloat = edge ? 5 : 50
		let target = view.hitTest(CGPoint(x: d, y: d), with: nil) as? UIControl
		target?.sendActions(for: .touchDown)
		target?.sendActions(for: .touchUpInside)
		layout()
	}

	// Query the delegate mounted on the real hit path. This tests style
	// selection, independently of whether a physical mouse is connected.
	func inspectPointer() throws {
		let center = CGPoint(x: 50, y: 50)
		let outside = CGPoint(x: 5, y: 5)
		XCTAssertFalse(view.hitTest(center, with: nil) is UIControl)
		var parent = view.hitTest(center, with: PointerEvent())
		var matches = [UIPointerInteraction]()
		while let item = parent {
			matches += item.interactions.compactMap { $0 as? UIPointerInteraction }
			if item === view { break }
			parent = item.superview
		}
		XCTAssertEqual(matches.count, 1)
		let pointer = try XCTUnwrap(matches.first)
		let delegate = try XCTUnwrap(pointer.delegate)
		let surface = try XCTUnwrap(pointer.view)
		XCTAssertTrue(pointer.isEnabled)
		func style(at point: CGPoint) -> String {
			let request = PointerRequest()
			request.point = surface.convert(point, from: view)
			let bounds = UIPointerRegion(rect: surface.bounds)
			guard let region = delegate.pointerInteraction?(pointer, regionFor: request, defaultRegion: bounds) else {
				return "system"
			}
			XCTAssertTrue(region.rect.contains(request.point))
			return delegate.pointerInteraction?(pointer, styleFor: region) == nil ? "system" : "custom"
		}
		observation.access["cursor"] = style(at: center)
		observation.access["outsideCursor"] = style(at: outside)
	}

	func centerColor() throws -> String {
		let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
		let raster = try XCTUnwrap(CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8,
			bytesPerRow: 400, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
		view.layer.render(in: raster)
		let p = try XCTUnwrap(raster.data).assumingMemoryBound(to: UInt8.self).advanced(by: (50 * 100 + 50) * 4)
		return "\(p[0]),\(p[1]),\(p[2]),\(p[3])"
	}

	func inspect() {
		func inspect(_ item: UIView) {
			if let action = item as? UIControl, let id = action.accessibilityIdentifier {
				if id == "target" {
					observation.access["visible"] = String(action.isAccessibilityElement)
					observation.access["enabled"] = String(action.isEnabled)
					observation.access["focusable"] = String(action.canBecomeFocused)
					observation.access["modal"] = String(action.accessibilityViewIsModal)
					observation.access["label"] = action.accessibilityLabel
					observation.access["hint"] = action.accessibilityHint
					observation.access["value"] = action.accessibilityValue
					observation.access["preferred"] = String(action.superview?.preferredFocusEnvironments.first === action)
					switch action.accessibilityExpandedStatus {
					case .expanded: observation.access["expanded"] = "true"
					case .collapsed: observation.access["expanded"] = "false"
					default: break
					}
					if let label = action.accessibilityAttributedLabel, label.length > 0,
					   let level = label.attribute(.accessibilityTextHeadingLevel, at: 0, effectiveRange: nil) as? Int {
						observation.access["level"] = String(level)
					}
					for rotor in action.accessibilityCustomRotors ?? [] {
						let search = UIAccessibilityCustomRotorSearchPredicate()
						search.currentItem = UIAccessibilityCustomRotorItemResult(targetElement: action, targetRange: nil)
						search.searchDirection = .next
						if let found = rotor.itemSearchBlock(search)?.targetElement as? UIView, found.window === window,
						   found.isAccessibilityElement, found !== action {
							observation.access["rotor." + rotor.name] = found.accessibilityIdentifier
						}
					}
					let traits = action.accessibilityTraits
					for (key, trait) in [("selected", UIAccessibilityTraits.selected), ("button", .button),
										 ("disabled", .notEnabled), ("header", .header), ("text", .staticText),
										 ("link", .link), ("toggle", .toggleButton), ("updates", .updatesFrequently)] {
						observation.access[key] = String(traits.contains(trait))
					}
					if let provider = action as? AXCustomContentProvider {
						for content in provider.accessibilityCustomContent ?? [] {
							let key = "detail." + content.label
							XCTAssertNil(observation.access[key])
							observation.access[key] = content.value
						}
					}
					if let table = action as? UIAccessibilityContainerDataTable {
						observation.access["rows"] = String(table.accessibilityRowCount())
						observation.access["columns"] = String(table.accessibilityColumnCount())
					}
					if let cell = action as? UIAccessibilityContainerDataTableCell {
						let rows = cell.accessibilityRowRange(), columns = cell.accessibilityColumnRange()
						if rows.location != NSNotFound { observation.access["row"] = String(rows.location + 1) }
						if columns.location != NSNotFound { observation.access["col"] = String(columns.location + 1) }
						observation.access["rowspan"] = String(rows.length)
						observation.access["colspan"] = String(columns.length)
					}
				}
				if action.accessibilityTraits.contains(.link) && action.isAccessibilityElement {
					observation.access["linkLabel"] = action.accessibilityLabel
					if let provider = action as? AXCustomContentProvider {
						observation.access["language"] = provider.accessibilityCustomContent?
							.first { $0.label == "Destination language" }?.value
					}
				}
			}
			item.subviews.forEach(inspect)
		}
		inspect(view)
	}
}

final class MobileCapture: XCTestCase {
	@MainActor private func parse(_ xml: String) throws -> SVGDocument {
		try XCTUnwrap(SVGParser(languagePreferences: ["en-US", "en"]).parse(xml))
	}

	@MainActor private func probe(_ input: Probe, xml: String) throws -> Observed {
		let doc = try parse(xml)
		if input.kind == "metadata" {
			var result = Observed()
			switch input.name {
			case "<desc>": result.metadata = doc.rootDescriptions.map(\.text)
			case "<title>": result.metadata = doc.rootTitles.map(\.text)
			case "<metadata>":
				result.metadata = doc.rootMetadata.map { $0.children.compactMap(\.text).joined() }
			case "lang":
				if case .group(let group) = doc.elements.first, let language = group.language {
					result.metadata = [language]
				}
			default: XCTFail("Unknown metadata field")
			}
			return result
		}
		let host = Host()
		defer { host.close() }
		let checkColor = ["view", "event", "script"].contains(input.kind)
		host.mount(doc, observeClick: checkColor)
		host.inspect()
		if input.kind == "cursor" { try host.inspectPointer() }
		if checkColor { host.observation.before = try host.centerColor() }
		if ["link", "hit"].contains(input.kind) { host.tap(edge: true) }
		if checkColor || ["link", "hit"].contains(input.kind) { host.tap(edge: false) }
		if checkColor {
			host.mount(doc, observeClick: true)
			host.observation.after = try host.centerColor()
		}
		return host.observation
	}

	@MainActor private func render(_ shot: Shot, into output: URL) throws {
		let document = try parse(shot.svg)
		let view = SVG(document, options: .init(animationTime: shot.t)).preservingOriginalColors()
			.frame(width: CGFloat(shot.w), height: CGFloat(shot.h))
			.environment(\.colorScheme, .light)
			.environment(\.locale, Locale(identifier: "en_US"))
		let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
		for scale in [1, 2] {
			let s = CGFloat(scale)
			let renderer = ImageRenderer(content: view.environment(\.displayScale, s))
			renderer.scale = s
			let w = shot.w * scale
			let raster = try XCTUnwrap(CGContext(data: nil, width: w, height: shot.h * scale, bitsPerComponent: 8,
				bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
			raster.scaleBy(x: s, y: s)
			var drew = false
			renderer.render(rasterizationScale: s) { size, draw in
				XCTAssertEqual(size, CGSize(width: shot.w, height: shot.h))
				draw(raster)
				drew = true
			}
			XCTAssertTrue(drew)
			let png = try XCTUnwrap(UIImage(cgImage: XCTUnwrap(raster.makeImage())).pngData())
			let file = output.appendingPathComponent("\(shot.group)/\(shot.name)@\(scale)x.png")
			try png.write(to: file)
		}
	}

	@MainActor func testMobileCapture() throws {
		let file = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "plan", withExtension: "json"))
		let data = try Data(contentsOf: file)
		let plan = try JSONDecoder().decode(Plan.self, from: data)
		let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		defer { try? FileManager.default.removeItem(at: root) }
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		var observed = [String: [Observed]]()
		for input in plan.probes {
			let first = try [input.a, input.b].map { xml in try autoreleasepool { try probe(input, xml: xml) } }
			let second = try [input.a, input.b].map { xml in try autoreleasepool { try probe(input, xml: xml) } }
			XCTAssertEqual(first, second, input.name)
			observed[String(input.id)] = first
		}
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
		try encoder.encode(observed).write(to: root.appendingPathComponent("actions.json"))
		for group in Set(plan.shots.map(\.group)) {
			try FileManager.default.createDirectory(at: root.appendingPathComponent(group), withIntermediateDirectories: true)
		}
		for shot in plan.shots {
			try autoreleasepool { try render(shot, into: root) }
		}
		try EventSnapshot.capture(plan.events, into: root.appendingPathComponent("events"))
		try TiledSnapshot.capture(plan: data, into: root.appendingPathComponent("positioned"))
		let attachment = XCTAttachment(compressedContentsOfDirectory: root)
		attachment.name = "capture"
		attachment.lifetime = .keepAlways
		add(attachment)
	}
}
