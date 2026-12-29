import Testing
@testable import SwiftSVG

@MainActor @Suite(.serialized)
struct SVGPaintOverridesTests {
	// Same accessors the build tool emits, without making library tests
	// depend on the plugin or a particular example.
	private struct Controls {
		private(set) var overrides = SVGPaintOverrides()
		var outline: SVGElementControls<SVGPathData> {
			get { overrides["outline"] }
			set { overrides["outline"] = newValue }
		}
		var pane: SVGElementControls<SVGCircleData> {
			get { overrides["pane"] }
			set { overrides["pane"] = newValue }
		}
		var room: SVGElementControls<SVGGroupData> { overrides["room"] }
	}

	@Test func overridesWinOverAnimationAndClearIndependently() throws {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100">
				<path id="outline" d="M25 25V75" stroke="blue" stroke-width="2">
					<animate attributeName="stroke-width" from="2" to="10" dur="4s"/>
				</path>
				<circle id="pane" cx="70" cy="50" r="15" fill="black">
					<set attributeName="fill" to="blue" begin="1s" dur="2s"/>
				</circle>
			</svg>
			"""))
		var controls = Controls()
		controls.outline.strokeWidth = 16
		controls.outline.stroke = .color(.red)
		controls.pane.fill = .color(.red)
		let edited = controls.overrides

		func frame(_ time: Double?, live: Bool = false) throws -> RegressionImage {
			var options = SVGRenderOptions(animationTime: time, renderingMode: .original)
			options.paintOverrides = controls.overrides
			options.usesLivePainting = live
			let svg = SVG(doc, options: options)
			#expect(svg.document == doc)
			return try RegressionImage(view: svg, scale: 1)
		}

		for live in [false, true] {
			let paused = try frame(2, live: live)
			#expect(paused[31, 50].red == 255)
			#expect(paused[70, 50].red == 255)
		}
		controls.outline.strokeWidth = nil
		let sampled = try frame(2)
		#expect(sampled[31, 50].alpha == 0)
		#expect(sampled[27, 50].red == 255)
		#expect(sampled[70, 50].red == 255)
		controls.pane.fill = nil
		#expect(try frame(2)[70, 50].blue == 255)
		let still = try frame(nil)
		#expect(still[25, 50].red == 255)
		#expect(still[27, 50].alpha == 0)
		controls.outline.stroke = nil
		#expect(controls.overrides.isEmpty)
		#expect(!edited.isEmpty)
		#expect(try frame(2)[25, 50].blue == 255)
	}

	@Test func externalClockOnlyOptsIntoLivePaintingExplicitly() throws {
		let doc = try #require(SVGParser().parse("""
			<svg viewBox="0 0 100 100"><circle r="1"><animate attributeName="r" to="10" dur="1s"/></circle></svg>
			"""))
		var renderer = SVGCanvasRenderer(document: doc, size: .init(width: 100, height: 100),
			options: .init(animationTime: 0.5), animationTime: 0.5, animationPlan: SVGAnimationPlan(doc))
		#expect(!renderer.prefersNativePainting(for: .init()))
		renderer.options.usesLivePainting = true
		#expect(renderer.prefersNativePainting(for: .init()))
		renderer.animationPlan = nil
		#expect(!renderer.prefersNativePainting(for: .init()))
	}

	#if os(macOS) || (canImport(UIKit) && !os(watchOS))
	@Test func liveClockKeepsRunningThroughAnEdit() async throws {
		let host = try SVGNativeEventTests.Host("""
			<rect id="start" width="10" height="100"/>
			<path id="outline" d="M25 25V75" stroke="blue" stroke-width="2">
				<animateTransform id="move" attributeName="transform" type="translate"
					begin="start.click" from="30 0" to="40 0" dur="120s"/>
			</path>
			""")
		defer { host.close() }
		host.show(nil)
		try host.tap(5)
		let deadline = ContinuousClock.now.advanced(by: .seconds(2))
		while host.hit(55) == nil && ContinuousClock.now < deadline {
			try await Task.sleep(for: .milliseconds(10))
			host.layout()
		}
		try #require(host.hit(55) != nil)
		#expect(host.hit(60) == nil)
		var controls = Controls()
		controls.outline.strokeWidth = 14
		host.options.paintOverrides = controls.overrides
		host.show(nil)
		#expect(host.hit(25) == nil)
		try host.tap(60)
		let first = try #require(host.clicks.first)
		let last = try #require(host.clicks.last)
		#expect(controls.outline.matches(last))
		#expect(last.timestamp > first.timestamp)
		#expect(host.lifecycle.map(\.kind) == [.animationBegin])
	}

	@Test func editsPreserveTriggeredMotionAndUpdateHitsWhilePaused() throws {
		let host = try SVGNativeEventTests.Host("""
			<g id="room"><rect id="start" width="10" height="100"/></g>
			<path id="outline" d="M25 25V75" stroke="blue" stroke-width="2">
				<animateTransform id="move" attributeName="transform" type="translate"
					begin="room.click" from="0 0" to="40 0" dur="2s" fill="freeze"/>
				<animate id="grow" attributeName="stroke-width" from="2" to="6" begin="room.click" dur="2s"/>
			</path>
			<circle id="pane" cx="85" cy="50" r="10" fill="none"/>
			""")
		defer { host.close() }
		var controls = Controls()
		host.options.usesLivePainting = true
		host.show(1)
		try host.tap(5)
		let tap = try #require(host.clicks.first)
		#expect(controls.room.matches(tap))
		#expect(!controls.outline.matches(tap))
		host.show(2)
		#expect(host.hit(45) != nil)
		#expect(host.hit(50) == nil)
		#expect(host.hit(85) == nil)
		let events = host.lifecycle
		controls.outline.strokeWidth = 14
		host.options.paintOverrides = controls.overrides
		host.show(2)
		#expect(host.hit(50) != nil)
		#expect(host.hit(25) == nil)
		#expect(host.lifecycle == events)
		controls.pane.fill = .color(.red)
		host.options.paintOverrides = controls.overrides
		host.show(2.5)
		#expect(host.hit(55) != nil)
		#expect(host.hit(45) == nil)
		#expect(host.hit(85) != nil)
		host.show(1.5)
		#expect(host.hit(35) != nil)
		controls.outline.strokeWidth = nil
		host.options.paintOverrides = controls.overrides
		host.show(2.5)
		#expect(host.hit(55) != nil)
		#expect(host.hit(50) == nil)
		#expect(host.lifecycle == events)
		host.show(3)
		#expect(host.hit(65) != nil)
		#expect(host.lifecycle.filter { $0.kind == .animationEnd }.count == 2)
	}

	@Test func selectionCanChangeAndReplayWithoutLosingEdits() throws {
		let host = try SVGNativeEventTests.Host("""
			<rect id="first" width="10" height="100"/>
			<rect id="second" x="20" width="10" height="100"/>
			<rect id="replay" x="40" width="10" height="100"/>
			<circle cx="60" cy="50" r="5" display="none">
				<set attributeName="display" to="inline" begin="first.click" end="second.click;replay.click"/>
			</circle>
			<circle cx="75" cy="50" r="5" display="none">
				<set attributeName="display" to="inline" begin="second.click" end="first.click;replay.click"/>
			</circle>
			<path id="outline" d="M90 25V75" stroke="blue" stroke-width="2"/>
			""")
		defer { host.close() }
		var controls = Controls()
		host.show(0)
		try host.tap(5)
		host.show(1)
		#expect(host.hit(60) != nil && host.hit(75) == nil)
		#expect(host.hit(95) == nil)
		controls.outline.strokeWidth = 14
		host.options.paintOverrides = controls.overrides
		host.show(1)
		#expect(host.hit(60) != nil && host.hit(75) == nil)
		#expect(host.hit(95) != nil)
		try host.tap(25)
		host.show(2)
		#expect(host.hit(60) == nil && host.hit(75) != nil)
		try host.tap(45)
		host.show(3)
		#expect(host.hit(60) == nil && host.hit(75) == nil)
		try host.tap(95)
		#expect(host.clicks.last?.targetID == "outline")
	}
	#endif
}
