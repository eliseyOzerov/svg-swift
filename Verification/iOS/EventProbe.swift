import SwiftUI
import SwiftSVG
import UIKit

/// Runs only in the temporary simulator. Touches enter through the public
/// SwiftUI view. The runner can read what Swift received, never inject it.
@main
struct EventProbe: App {
	var body: some Scene {
		WindowGroup {
			if ProcessInfo.processInfo.arguments.contains("--mobile-links") {
				LinkFixture()
			} else if ProcessInfo.processInfo.arguments.contains("--pointer") {
				PointerFixture()
			} else if ProcessInfo.processInfo.arguments.contains("--keys") {
				KeyboardFixture()
			} else {
				Fixture()
			}
		}
	}
}

private struct Fixture: View {
	@State private var trace = [String]()
	@State private var firstPress = ""
	@State private var drag = false
	@State private var moves = false
	@State private var enabled = true
	private let document = SVGParser().parse("""
		<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 180">
		  <rect width="300" height="180" fill="white" pointer-events="none"/>
		  <g id="region">
		    <rect id="start" width="60" height="80" fill="black" onclick="this.remove()"/>
		  </g>
		  <rect id="box" x="85" y="12" width="44" height="56" fill="blue">
		    <animate id="slide" attributeName="x" begin="region.click + 0.1s"
		             dur="0.35s" repeatCount="2" from="85" to="236" fill="freeze"/>
		    <set id="paint" attributeName="fill" to="lime" begin="slide.end"/>
		  </rect>
		  <rect id="handle" y="100" width="60" height="80" fill="red">
		    <set id="drop" attributeName="x" to="220" begin="dragend"/>
		  </rect>
		  <rect id="twice" x="95" y="100" width="70" height="80" fill="purple">
		    <set id="double" attributeName="fill" to="lime" begin="dblclick"/>
		  </rect>
		  <script>document.getElementById("start").remove()</script>
		</svg>
		""")!

	var body: some View {
		ZStack {
			SwiftUI.Color.white
			SVG(document)
				.preservingOriginalColors()
				.onSVGEvent { event in
					switch event.kind {
					case .pointerDown:
						if let p = event.location, firstPress.isEmpty {
							firstPress = "\(Int(p.x.rounded())),\(Int(p.y.rounded()))"
						}
					case .click: trace.append("tap:\(event.targetID)")
					case .doubleClick: trace.append("twice:\(event.targetID)")
					case .dragStart: drag = true
					case .drag: moves = event.location != nil
					case .dragEnd:
						if drag && moves { trace.append("drag:\(event.targetID)") }
					case .animationBegin, .animationRepeat, .animationEnd:
						trace.append("\(event.kind.rawValue):\(event.animationID ?? "")")
					default: break
					}
				}
				.frame(width: 300, height: 180)
				.disabled(!enabled)
			VStack {
				SwiftUI.Text(firstPress.isEmpty ? "Ready" : firstPress)
					.accessibilityIdentifier("press")
				SwiftUI.Text(trace.isEmpty ? "Idle" : trace.joined(separator: " "))
					.font(.caption.monospaced())
					.accessibilityIdentifier("events")
				Spacer()
				Button(enabled ? "Disable" : "Enable") { enabled.toggle() }
					.accessibilityIdentifier("toggle")
			}
			.foregroundStyle(.black)
			.padding(.horizontal, 22)
			.padding(.vertical, 98)
		}
		.ignoresSafeArea()
	}
}

/// A local host owns navigation state and offers a file name. Every destination
/// is fictional. Even a regression to the default URL action stays offline.
private struct LinkFixture: View {
	@State private var tabs = ["Home"]
	@State private var selected = 0
	@State private var activations = [String]()
	@State private var offered: FileWrapper?
	@State private var opened = 0
	@State private var taps = [String]()
	@State private var releases = [String]()
	private let document = SVGParser().parse("""
		<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 180">
		  <a id="local" href="https://svg.invalid/current" target="_self" hreflang="en"
		     aria-label="Here" ping="https://svg.invalid/never" referrerpolicy="unsafe-url">
		    <rect id="here" width="84" height="70" rx="12" fill="#075F52" onclick="this.remove()"/>
		  </a>
		  <a id="other" href="https://svg.invalid/second" target="_blank" hreflang="fr"
		     aria-label="New tab" rel="opener">
		    <rect id="new" x="108" width="84" height="70" rx="12" fill="#2543B9"/>
		  </a>
		  <a id="file" href="https://svg.invalid/document" download="../map.pdf" aria-label="Save">
		    <rect id="save" x="216" width="84" height="70" rx="12" fill="#6547BE"/>
		  </a>
		  <g pointer-events="none" text-anchor="middle" font-family="Helvetica" font-size="16" fill="white">
		    <text x="42" y="41">Here</text><text x="150" y="41">New tab</text><text x="258" y="41">Save</text>
		  </g>
		  <image width="14" height="16" href="#unavailable" transform="translate(12 103) scale(4)"/>
		  <rect id="city" x="108" y="100" width="84" height="70" rx="12" role="textbox"
		        aria-label="City" aria-autocomplete="both" fill="#D6E4FC"/>
		  <a id="disabled" href="https://svg.invalid/disabled" aria-label="Disabled"
		     aria-disabled="true" download="never.txt">
		    <rect x="216" y="100" width="84" height="70" rx="12" fill="#E0E2E7"/>
		  </a>
		  <g pointer-events="none" text-anchor="middle" font-family="Helvetica" font-size="16" fill="#111827">
		    <text x="150" y="141">City</text><text x="258" y="141">Disabled</text>
		  </g>
		  <script>document.getElementById("file").remove()</script>
		</svg>
		""")!

	private func handle(_ link: SVGLinkRequest) {
		let page = link.url.lastPathComponent
		activations.append(link.linkID + (link.destinationLanguage.map { " " + $0 } ?? ""))
		switch link.action {
		case .navigate: tabs[selected] = page
		case .newContext:
			tabs.append(page)
			selected = tabs.count - 1
		case .download(let name):
			let file = FileWrapper(regularFileWithContents: Data())
			file.preferredFilename = name
			offered = file
		}
	}

	var body: some View {
		ZStack {
			SwiftUI.Color.white
			SVG(document)
				.preservingOriginalColors()
				.onSVGEvent(.pointerUp) { event in
					if let point = event.location {
						releases.append("\(event.targetID) \(Int(point.x.rounded())),\(Int(point.y.rounded()))")
					}
				}
				.onSVGEvent(.click) { taps.append($0.targetID) }
				.onSVGLink { handle($0) }
				.frame(width: 300, height: 180)
				.environment(\.openURL, OpenURLAction { _ in opened += 1; return .handled })
			VStack(spacing: 16) {
				SwiftUI.Text("Page \(selected + 1) of \(tabs.count) · \(tabs[selected])")
					.font(.headline)
					.accessibilityIdentifier("page")
				HStack {
					ForEach(tabs.indices, id: \.self) { i in
						Button(tabs[i]) { selected = i }
							.buttonStyle(.bordered)
							.accessibilityIdentifier("tab\(i)")
					}
				}
				SwiftUI.Text(activations.isEmpty ? "Idle" : activations.joined(separator: " · "))
					.accessibilityIdentifier("events")
				Spacer()
				SwiftUI.Text(offered?.preferredFilename ?? "No export")
					.font(.headline)
					.accessibilityIdentifier("export")
				SwiftUI.Text("Touches \(taps.joined(separator: " ")) • URL opens \(opened)")
					.font(.caption.monospaced())
					.accessibilityIdentifier("counts")
				if ProcessInfo.processInfo.arguments.contains("--show-releases") {
					SwiftUI.Text(releases.joined(separator: " · "))
						.font(.caption.monospaced())
						.accessibilityIdentifier("lifts")
				}
			}
			.foregroundStyle(.black)
			.padding(.vertical, 110)
			.padding(.horizontal, 12)
		}
		.ignoresSafeArea()
	}
}

/// A separate, ordinary UIKit control calibrates the simulated pointer.
private struct PointerControl: UIViewRepresentable {
	func makeUIView(context: Context) -> Button { Button(frame: .zero) }
	func updateUIView(_ uiView: Button, context: Context) {}

	final class Button: UIButton {
		private var didHover = false
		private var scrolled = false
		private var scrollHits = 0
		private var translations = [Int]()

		override init(frame: CGRect) {
			super.init(frame: frame)
			accessibilityIdentifier = "mouse"
			isPointerInteractionEnabled = true
			backgroundColor = .systemIndigo
			setTitle("Input check", for: .normal)
			addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(observeHover(_:))))
			let wheel = UIPanGestureRecognizer(target: self, action: #selector(scroll))
			wheel.allowedTouchTypes = []
			wheel.allowedScrollTypesMask = .all
			addGestureRecognizer(wheel)
			update()
		}

		required init?(coder: NSCoder) { nil }

		override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
			let hit = super.hitTest(point, with: event)
			if hit != nil, event?.type == .scroll {
				scrollHits += 1
				update()
			}
			return hit
		}

		@objc private func observeHover(_ gesture: UIHoverGestureRecognizer) {
			if gesture.state == .began { didHover = true }
			update()
		}

		@objc private func scroll(_ gesture: UIPanGestureRecognizer) {
			let distance = gesture.translation(in: self).y
			translations.append(Int(distance.rounded()))
			if distance != 0 { scrolled = true }
			update()
		}

		private func update() {
			accessibilityLabel = "Scroll hits \(scrollHits), translation \(translations)"
			accessibilityValue = "\(didHover) \(scrolled)"
		}
	}
}

private struct PointerFixture: View {
	@State private var entered = false
	@State private var moved = false
	@State private var left = false
	@State private var wheel = false
	@State private var wheelPosition = "None"
	@State private var clicks = [String]()
	private let document = SVGParser().parse("""
		<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 180">
		  <rect id="target" x="60" y="30" width="180" height="120" cursor="pointer"
		        fill="blue" onmouseover="this.remove()" role="button" aria-label="Region">
		    <set id="over" attributeName="fill" to="lime" begin="target.mouseover"/>
		  </rect>
		  <rect x="250" y="70" width="40" height="40" fill="red" pointer-events="none">
		    <set attributeName="fill" to="lime" begin="target.wheel"/>
		  </rect>
		</svg>
		""")!

	var body: some View {
		ZStack {
			SwiftUI.Color.white
			SVG(document)
				.preservingOriginalColors()
				.onSVGEvent { event in
					guard event.targetID == "target" else { return }
					switch event.kind {
					case .pointerEnter: entered = true
					case .pointerLeave: left = entered
					case .pointerMove: moved = event.location != nil
					case .wheel:
						if let p = event.location, p.x.isFinite, p.y.isFinite, (event.scrollDelta?.height ?? 0) != 0 {
							wheel = true
							wheelPosition = "\(Int(p.x.rounded())),\(Int(p.y.rounded()))"
						}
					case .click: clicks.append(event.targetID)
					default: break
					}
				}
				.frame(width: 300, height: 180)
			VStack {
				PointerControl().frame(width: 180, height: 60)
				Spacer()
				SwiftUI.Text(verbatim: "\(entered) \(moved) \(left) \(wheel)").accessibilityIdentifier("phases")
				SwiftUI.Text(wheelPosition).accessibilityIdentifier("wheelpoint")
				SwiftUI.Text(clicks.isEmpty ? "Idle" : clicks.joined(separator: " ")).accessibilityIdentifier("events")
			}
			.foregroundStyle(.black)
			.padding(60)
		}
		.ignoresSafeArea()
	}
}

/// Compare a focused UIKit button and an SVG control in the same scene.
private struct NativeCheck: UIViewRepresentable {
	func makeUIView(context: Context) -> LocalButton { LocalButton(frame: .zero) }
	func updateUIView(_ uiView: LocalButton, context: Context) {}

	final class LocalButton: UIButton {
		override var canBecomeFirstResponder: Bool { true }
		override init(frame: CGRect) {
			super.init(frame: frame)
			setTitle("Focus button", for: .normal)
			accessibilityIdentifier = "key-control"
			backgroundColor = .systemBlue
			accessibilityValue = "Ready"
			addAction(UIAction { [weak self] _ in
				guard let self else { return }
				accessibilityValue = becomeFirstResponder() ? "Focused" : "Failed"
			}, for: .primaryActionTriggered)
		}
		required init?(coder: NSCoder) { nil }
		override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
			if presses.first?.key?.keyCode == .keyboardA { accessibilityValue = "Down" }
			if presses.first?.key?.keyCode == .keyboardReturnOrEnter { accessibilityValue = "Return down" }
			super.pressesBegan(presses, with: event)
		}
		override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
			if presses.first?.key?.keyCode == .keyboardA && accessibilityValue == "Down" { accessibilityValue = "Up" }
			if presses.first?.key?.keyCode == .keyboardReturnOrEnter && accessibilityValue == "Return down" {
				accessibilityValue = "Return up"
			}
			super.pressesEnded(presses, with: event)
		}
	}
}

private struct KeyboardFixture: View {
	@State private var keys = [String]()
	@State private var parentKeys = [String]()
	@State private var active = true
	private let document = SVGParser().parse("""
		<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 180">
		  <rect id="key" tabindex="0" role="button" aria-label="Region" x="30" y="30" width="100" height="120" fill="blue">
		    <set attributeName="fill" to="lime" begin="key.keydown"/>
		  </rect>
		  <g id="parent" tabindex="1" role="button" aria-label="Second region">
		    <rect id="up" x="170" y="30" width="100" height="120" fill="red">
		      <set attributeName="fill" to="lime" begin="key.keyup"/>
		      <set attributeName="fill" to="blue" begin="parent.keydown"/>
		    </rect>
		  </g>
		</svg>
		""")!
	var body: some View {
		ZStack {
			SwiftUI.Color.white
			SVG(document)
				.preservingOriginalColors()
				.onSVGEvent { event in
					if event.targetID == "parent" {
						switch event.kind {
						case .keyDown, .keyUp, .focus, .blur, .click: parentKeys.append(event.kind.rawValue)
						default: break
						}
					}
					guard event.targetID == "key" else { return }
					switch event.kind {
					case .keyDown: keys.append(event.key == "a" ? "down" : "other-down")
					case .keyUp: keys.append(event.key == "a" ? "up" : "other-up")
					case .focus, .blur, .click: keys.append(event.kind.rawValue)
					default: break
					}
				}
				.frame(width: 300, height: 180)
				.disabled(!active)
			VStack {
				NativeCheck().frame(width: 180, height: 60)
				Spacer()
				SwiftUI.Text(parentKeys.isEmpty ? "Idle" : parentKeys.joined(separator: " "))
					.accessibilityIdentifier("parent-events")
				SwiftUI.Text(keys.isEmpty ? "Idle" : keys.joined(separator: " ")).accessibilityIdentifier("events")
				Button(active ? "Disable" : "Enable") { active.toggle() }.accessibilityIdentifier("toggle")
			}
			.foregroundStyle(.black)
			.padding(60)
		}
		.ignoresSafeArea()
	}
}
