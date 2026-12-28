#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI
import SwiftSVG

/// Capture the *same* mounted view before and after each native control
/// action. Recreating the host between frames would lose the event.
struct EventFixture: Decodable {
	struct Step: Decodable {
		let time: Double
		let click: Double?
		let target: String?
	}
	let name: String
	let svg: String
	let steps: [Step]
}

private struct Recorded: Codable {
	let kind: String
	let target: String
	let animation: String?
	let iteration: Int?
	let time: Double
}

private enum Failure: Error {
	case invalidDocument, visibleWindow, missingTarget(String), badEvent, unexpectedURL, unexpectedTarget(String), bitmap
}

#if os(macOS)
@main
#endif
struct EventSnapshot {
	#if os(macOS)
	@MainActor static func main() throws {
		NSApplication.shared.setActivationPolicy(.prohibited)
		let fixtures = try JSONDecoder().decode([EventFixture].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
		let out = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
		try capture(fixtures, into: out)
	}
	#endif

	@MainActor static func capture(_ fixtures: [EventFixture], into out: URL) throws {
		try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
		var evidence = [String: [Recorded]]()
		for scale in 1...2 {
			for fixture in fixtures {
				let name = "\(fixture.name)@\(scale)x"
				evidence[name] = try run(fixture, scale: scale, out: out)
			}
		}
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
		try encoder.encode(evidence).write(to: out.appendingPathComponent("events.json"))
	}

	@MainActor private static func run(_ fixture: EventFixture, scale: Int, out: URL) throws -> [Recorded] {
		guard let document = SVGParser().parse(fixture.svg) else { throw Failure.invalidDocument }
		#if os(macOS)
		let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 100, height: 100),
			styleMask: .borderless, backing: .buffered, defer: false)
		window.isReleasedWhenClosed = false
		defer { window.close() }
		let host = NSHostingView(rootView: AnyView(EmptyView()))
		window.contentView = host
		#else
		let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
		let controller = UIHostingController(rootView: AnyView(EmptyView()))
		controller.safeAreaRegions = []
		controller.traitOverrides.displayScale = CGFloat(scale)
		window.rootViewController = controller
		let host = controller.view!
		window.addSubview(host)
		host.frame = window.bounds
		host.contentScaleFactor = CGFloat(scale)
		controller.beginAppearanceTransition(true, animated: false)
		controller.endAppearanceTransition()
		defer { window.rootViewController = nil }
		let format = UIGraphicsImageRendererFormat()
		format.scale = CGFloat(scale)
		format.preferredRange = .standard
		let renderer = UIGraphicsImageRenderer(bounds: host.bounds, format: format)
		func refresh(_ content: AnyView) {
			controller.rootView = content
			_ = controller.sizeThatFits(in: window.bounds.size)
			window.layoutIfNeeded()
			host.setNeedsLayout()
			host.layoutIfNeeded()
		}
		#endif
		var events = [Recorded]()
		var requestedURL = false
		for (index, step) in fixture.steps.enumerated() {
			let options = SVGRenderOptions(animationTime: step.time, renderingMode: .original)
			let content = AnyView(SVG(document, options: options)
				.onSVGEvent { event in
					events.append(.init(kind: event.kind.rawValue, target: event.targetID, animation: event.animationID,
										iteration: event.repeatIndex, time: event.timestamp))
				}
				.frame(width: 100, height: 100)
				.environment(\.displayScale, CGFloat(scale))
				.environment(\.openURL, OpenURLAction { _ in requestedURL = true; return .handled }))
			#if os(macOS)
			host.rootView = content
			host.layoutSubtreeIfNeeded()
			window.displayIfNeeded()
			#else
			refresh(content)
			#endif
			if let x = step.click {
				let count = events.count
				#if os(macOS)
				let point = NSPoint(x: x, y: 50)
				guard let target = host.hitTest(point) else { throw Failure.missingTarget(fixture.name) }
				for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
					guard let mouse = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
						timestamp: step.time, windowNumber: window.windowNumber, context: nil,
						eventNumber: index, clickCount: 1, pressure: 1) else { throw Failure.badEvent }
					if type == .leftMouseDown { target.mouseDown(with: mouse) } else { target.mouseUp(with: mouse) }
				}
				host.layoutSubtreeIfNeeded()
				window.displayIfNeeded()
				#else
				let point = CGPoint(x: x, y: 50)
				guard let target = host.hitTest(point, with: nil) as? UIControl else {
					throw Failure.missingTarget(fixture.name)
				}
				target.sendActions(for: .touchDown)
				target.sendActions(for: .touchUpInside)
				refresh(content)
				#endif
				let clicks = events.dropFirst(count).filter { $0.kind == "click" }
				guard clicks.count == 1, clicks.first?.target == step.target else { throw Failure.unexpectedTarget(fixture.name) }
			}
			guard !requestedURL else { throw Failure.unexpectedURL }
			#if os(macOS)
			guard !window.isVisible && !window.isKeyWindow else { throw Failure.visibleWindow }
			guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 100 * scale, pixelsHigh: 100 * scale,
				bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
				bytesPerRow: 0, bitsPerPixel: 0) else { throw Failure.bitmap }
			bitmap.size = host.bounds.size
			host.cacheDisplay(in: host.bounds, to: bitmap)
			guard let data = bitmap.representation(using: .png, properties: [:]) else { throw Failure.bitmap }
			#else
			guard window.isHidden && !window.isKeyWindow else { throw Failure.visibleWindow }
			let data = renderer.pngData { context in host.layer.render(in: context.cgContext) }
			#endif
			try data.write(to: out.appendingPathComponent("\(fixture.name)-\(index)@\(scale)x.png"))
		}
		return events
	}
}

