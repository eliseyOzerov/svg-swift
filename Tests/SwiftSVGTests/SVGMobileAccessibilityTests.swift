#if os(macOS) || (canImport(UIKit) && !os(watchOS))
import Accessibility
import SwiftUI
import Testing
import SwiftSVG
#if os(macOS)
import AppKit
private typealias PlatformView = NSView
#else
import UIKit
private typealias PlatformView = UIView
#endif

/// Inspect the platform objects created by the public view. Use a single
/// mounted host through each update, including the transitions to hidden.
@MainActor @Suite(.serialized)
struct SVGMobileAccessibilityTests {
	@MainActor private final class Host {
		#if os(macOS)
		let window: NSWindow
		let view = NSHostingView(rootView: AnyView(EmptyView()))
		#else
		let window: UIWindow
		let controller = UIHostingController(rootView: AnyView(EmptyView()))
		var view: UIView { controller.view }
		#endif

		init() {
			let frame = CGRect(x: 0, y: 0, width: 100, height: 100)
			#if os(macOS)
			NSApplication.shared.setActivationPolicy(.prohibited)
			window = NSWindow(contentRect: frame.offsetBy(dx: -30000, dy: -30000),
				styleMask: .borderless, backing: .buffered, defer: false)
			window.isReleasedWhenClosed = false
			window.contentView = view
			#else
			window = UIWindow(frame: frame)
			controller.safeAreaRegions = []
			window.rootViewController = controller
			window.addSubview(view)
			view.frame = frame
			controller.beginAppearanceTransition(true, animated: false)
			controller.endAppearanceTransition()
			#endif
		}

		func close() {
			#if os(macOS)
			#expect(!window.isVisible && !window.isKeyWindow)
			window.close()
			#else
			#expect(window.isHidden && !window.isKeyWindow)
			window.rootViewController = nil
			#endif
		}

		func show(_ body: String) throws {
			let doc = try #require(SVGParser().parse("<svg viewBox=\"0 0 100 100\">\(body)</svg>"))
			let content = AnyView(SVG(doc).frame(width: 100, height: 100)
				.environment(\.accessibilityEnabled, true))
			#if os(macOS)
			view.rootView = content
			view.layoutSubtreeIfNeeded()
			window.displayIfNeeded()
			#else
			controller.rootView = content
			_ = controller.sizeThatFits(in: window.bounds.size)
			window.layoutIfNeeded()
			view.setNeedsLayout()
			view.layoutIfNeeded()
			#endif
		}

		func target(_ id: String) throws -> PlatformView {
			func find(_ view: PlatformView) -> PlatformView? {
				#if os(macOS)
				if view.accessibilityIdentifier() == id && view.isAccessibilityElement() { return view }
				#else
				if view.accessibilityIdentifier == id { return view }
				#endif
				for child in view.subviews {
					if let found = find(child) { return found }
				}
				return nil
			}
			return try #require(find(view))
		}

		func details(_ name: String) throws -> [AXCustomContent] {
			let provider = try #require(try target(name) as? AXCustomContentProvider)
			return provider.accessibilityCustomContent ?? []
		}
	}

	@Test func autocompleteModesReachNativeAccessibilityAndClearOnReuse() throws {
		let host = Host()
		defer { host.close() }
		for (attribute, expected) in [("none", "Off"), ("inline", "Inline"), ("list", "List"),
									  ("both", "Inline and list"), ("invalid", nil), ("", nil)] {
			try host.show("""
				<rect id="field" role="textbox" aria-label="City" aria-description="Home city"
				      aria-autocomplete="\(attribute)" width="100" height="100"/>
				""")
			let target = try host.target("field")
			let details = try host.details("field")
			#expect(details.map(\.label) == (expected == nil ? [] : ["Autocomplete"]))
			#expect(details.map(\.value) == [expected].compactMap { $0 })
			#if os(macOS)
			#expect(target.accessibilityLabel() == "City" && target.accessibilityHelp() == "Home city")
			#expect(target.accessibilityRole() == .textField)
			#else
			#expect(target.accessibilityLabel == "City" && target.accessibilityHint == "Home city")
			#expect(target.isAccessibilityElement)
			#endif
		}
	}

	@Test func irrelevantAndHiddenControlsCannotLeakSuggestions() throws {
		let host = Host()
		defer { host.close() }
		func field(_ extra: String) -> String {
			"<rect id=\"field\" width=\"100\" height=\"100\" aria-label=\"Place\" aria-autocomplete=\"both\" \(extra)/>"
		}
		try host.show(field("role=\"button\""))
		#expect(try host.details("field").isEmpty)
		try host.show(field("role=\"combobox\""))
		let active = try #require(try host.target("field") as? AXCustomContentProvider)
		#expect(active.accessibilityCustomContent?.count == 1)
		try host.show(field("role=\"combobox\" aria-hidden=\"true\""))
		#expect(active.accessibilityCustomContent?.isEmpty != false)
	}

	@Test func linkLanguageDescribesTheDestinationAndKeepsTheOriginalLabel() throws {
		let host = Host()
		defer { host.close() }
		for language in ["fr", "en-GB", "bad language", ""] {
			try host.show("""
				<a id="go" href="#chapter" aria-label="Read" hreflang="\(language)">
					<rect width="100" height="100"/>
				</a>
				""")
			let details = try host.details("go")
			let valid = language == "fr" || language == "en-GB"
			#expect(details.map(\.label) == (valid ? ["Destination language"] : []))
			#expect(details.map(\.value) == (valid ? [language] : []))
			#if os(macOS)
			#expect(try host.target("go").accessibilityLabel() == "Read")
			#else
			#expect(try host.target("go").accessibilityLabel == "Read")
			#endif
		}
	}

	#if canImport(UIKit) && !os(macOS)
	private func search(_ rotor: UIAccessibilityCustomRotor, from start: UIView,
						direction: UIAccessibilityCustomRotor.Direction = .next) -> UIView? {
		let request = UIAccessibilityCustomRotorSearchPredicate()
		request.currentItem = UIAccessibilityCustomRotorItemResult(targetElement: start, targetRange: nil)
		request.searchDirection = direction
		return rotor.itemSearchBlock(request)?.targetElement as? UIView
	}

	@Test func rotorsFindRealControlsInOrderAndDropHiddenOrReplacedTargets() throws {
		let host = Host()
		defer { host.close() }
		func document(_ attributes: String, hidden: Bool) -> String {
			"""
			<rect id="jump" role="button" aria-label="Jump" \(attributes) width="40" height="50"/>
			<text id="a" y="12" aria-hidden="\(hidden)">One</text>
			<text id="b" y="60">Two</text>
			"""
		}
		try host.show(document(#"aria-controls="jump missing a b a" aria-flowto="b" aria-details="a""#, hidden: false))
		let source = try host.target("jump")
		let rotors = try #require(source.accessibilityCustomRotors)
		#expect(rotors.map(\.name) == ["Controls", "Next items", "Details"])
		let controls = try #require(rotors.first)
		let one = try #require(search(controls, from: source))
		let two = try #require(search(controls, from: one))
		#expect(one === (try host.target("a")))
		#expect(two === (try host.target("b")))
		#expect(search(controls, from: two) == nil)
		#expect(search(controls, from: two, direction: .previous) === one)
		#expect(search(controls, from: source, direction: .previous) === two)
		try host.show(document(#"aria-controls="a b" aria-errormessage="a" aria-invalid="true""#, hidden: true))
		#expect(search(controls, from: source) === two)
		#expect(source.accessibilityCustomRotors?.map(\.name) == ["Controls"])
		try host.show(document("", hidden: false))
		#expect(source.accessibilityCustomRotors == nil)
		#expect(search(controls, from: source) == nil)
	}

	@Test func ownershipCannotDuplicateOrCycleAndActiveItemIsADescendant() throws {
		let host = Host()
		defer { host.close() }
		try host.show("""
			<g id="list" role="listbox" aria-label="Options" aria-activedescendant="second" aria-owns="second">
				<text id="first" role="option" y="20" aria-owns="list">One</text>
			</g>
			<text id="other" y="50">Other</text><text id="second" y="80">Two</text>
			""")
		let list = try host.target("list")
		#expect(list.accessibilityValue == "Two")
		let rotor = try #require(list.accessibilityCustomRotors?.first)
		#expect(rotor.name == "Active item")
		#expect(search(rotor, from: list)?.accessibilityIdentifier == "second")
		#expect(try host.target("first").accessibilityCustomRotors == nil)
		let order = try #require(list.superview?.accessibilityElements as? [UIView])
		#expect(order.compactMap(\.accessibilityIdentifier) == ["list", "first", "second", "other"])
		try host.show("""
			<rect id="list" role="listbox" aria-activedescendant="other" width="50" height="50"/>
			<text id="other" y="60">Other</text>
			""")
		#expect(try host.target("list").accessibilityCustomRotors == nil)
	}

	@Test func togglesExpansionAndHeadingLevelHaveNativePropertiesAndReset() throws {
		let host = Host()
		defer { host.close() }
		func item(_ attributes: String) -> String {
			"<rect id=\"item\" aria-label=\"Menu\" width=\"50\" height=\"50\" \(attributes)/>"
		}
		try host.show(item(#"role="button" aria-pressed="true" aria-expanded="false""#))
		let action = try host.target("item")
		#expect(action.accessibilityTraits.contains([.toggleButton, .button, .selected]))
		#expect(action.accessibilityValue == "On")
		#expect(action.accessibilityExpandedStatus == .collapsed)
		try host.show(item(#"role="button" aria-expanded="true""#))
		#expect(!action.accessibilityTraits.contains(.toggleButton))
		#expect(action.accessibilityValue == nil)
		#expect(action.accessibilityExpandedStatus == .expanded)
		try host.show(item(#"role="heading" aria-level="3""#))
		let title = try host.target("item")
		#expect(title.accessibilityTraits.contains(.header))
		#expect(title.accessibilityExpandedStatus == .unsupported)
		let label = try #require(title.accessibilityAttributedLabel)
		#expect(label.attribute(.accessibilityTextHeadingLevel, at: 0, effectiveRange: nil) as? Int == 3)
		try host.show(item(#"role="heading" aria-level="10""#))
		let cleared = title.accessibilityAttributedLabel?.attribute(.accessibilityTextHeadingLevel, at: 0, effectiveRange: nil)
		#expect(cleared == nil)
	}

	@Test func nativeTableUsesSpansHeaderPositionsAndUpdatedCounts() throws {
		let host = Host()
		defer { host.close() }
		func grid(_ size: Int, _ sort: String, _ span: Int) -> String {
			"""
			<g id="grid" role="grid" aria-label="Orders" aria-colcount="\(size)" aria-rowcount="\(size)">
				<g role="row">
					<rect id="head" role="columnheader" aria-label="Name" aria-sort="\(sort)"
						  x="20" width="60" height="20" aria-colindex="2" aria-colspan="2"/>
				</g>
				<g role="row" aria-rowindex="2">
					<rect id="rowheader" role="rowheader" aria-label="Europe" width="20" y="20" height="20"/>
					<rect id="price" role="gridcell" aria-label="Slovenia" x="20" y="20" width="40" height="40"
						  aria-colspan="\(span)" aria-rowspan="\(span)"/>
					<rect id="next" role="gridcell" aria-label="Italy" x="60" y="20" width="20" height="40"/>
				</g>
			</g>
			"""
		}
		for (size, sort, span) in [(5, "ascending", 2), (3, "descending", 1)] {
			try host.show(grid(size, sort, span))
			let target = try host.target("grid")
			#expect(!target.isAccessibilityElement && target.accessibilityContainerType == .dataTable)
			let table = try #require(target as? UIAccessibilityContainerDataTable)
			#expect(table.accessibilityRowCount() == size)
			#expect(table.accessibilityColumnCount() == size)
			let cell = try #require(table.accessibilityDataTableCellElement(forRow: 1, column: 1))
			#expect(cell.accessibilityRowRange() == NSRange(location: 1, length: span))
			#expect(cell.accessibilityColumnRange() == NSRange(location: 1, length: span))
			#expect((cell as? UIView)?.accessibilityLabel == "Slovenia")
			let last = table.accessibilityDataTableCellElement(forRow: span, column: span)
			#expect(last === cell)
			let neighbor = table.accessibilityDataTableCellElement(forRow: 1, column: 1 + span)
			#expect((neighbor as? UIView)?.accessibilityLabel == "Italy")
			#expect(table.accessibilityDataTableCellElement(forRow: size, column: 1) == nil)
			#expect(table.accessibilityDataTableCellElement(forRow: 0, column: 0) == nil)
			let headings = table.accessibilityHeaderElements?(forColumn: 1)
			#expect((headings?.first as? UIView)?.accessibilityLabel == "Name")
			let rows = table.accessibilityHeaderElements?(forRow: 1)
			#expect((rows?.first as? UIView)?.accessibilityLabel == "Europe")
			#expect(try host.details("head").first?.value == sort.capitalized)
			#expect((target.accessibilityElements as? [UIView])?.compactMap(\.accessibilityIdentifier) ==
					["head", "rowheader", "price", "next"])
		}
	}

	@Test func implicitCellsSkipOccupiedRowsAndClearWhenDetached() throws {
		let host = Host()
		defer { host.close() }
		try host.show("""
			<g role="table" id="table">
				<g role="row">
					<rect id="merge" role="cell" aria-colspan="3" aria-rowspan="2" width="60" height="20"/>
					<rect role="cell" x="65" width="20" height="20"/>
				</g>
				<g role="row">
					<rect id="next" role="cell" x="65" y="25" width="20" height="20"/>
				</g>
				<g role="row">
					<rect id="last" role="cell" y="50" width="20" height="20"/>
				</g>
			</g>
			""")
		let table = try #require(try host.target("table") as? UIAccessibilityContainerDataTable)
		let next = try #require(try host.target("next") as? UIAccessibilityContainerDataTableCell)
		#expect(next.accessibilityColumnRange() == NSRange(location: 3, length: 1))
		#expect(table.accessibilityDataTableCellElement(forRow: 1, column: 3) === next)
		let last = table.accessibilityDataTableCellElement(forRow: 2, column: 0)
		#expect((last as? UIView)?.accessibilityIdentifier == "last")
		try host.show(#"<rect id="next" role="cell" width="40" height="40"/>"#)
		#expect(next.accessibilityColumnRange().length == 0)
		#expect(next.accessibilityRowRange().length == 0)
	}

	@Test func nativeTableIgnoresHiddenItemsAndDoesNotAllocateAnEntireGrid() throws {
		let host = Host()
		defer { host.close() }
		try host.show("""
			<g role="table" id="table" aria-rowcount="1000000" aria-colcount="-1">
				<g role="row" aria-rowindex="999998">
					<rect id="ghost" role="cell" aria-hidden="true" x="40" width="20" height="20"/>
					<rect id="cell" role="cell" aria-label="Visible" aria-colindex="4" width="35" height="30"/>
				</g>
			</g>
			""")
		let table = try #require(try host.target("table") as? UIAccessibilityContainerDataTable)
		#expect(table.accessibilityRowCount() == 1_000_000)
		#expect(table.accessibilityColumnCount() == 4)
		#expect(table.accessibilityDataTableCellElement(forRow: 999997, column: 0) == nil)
		#expect(table.accessibilityDataTableCellElement(forRow: 999997, column: 3) != nil)
		try host.show(#"<rect id="table" role="button" aria-label="Tap" width="50" height="50"/>"#)
		let replacement = try host.target("table")
		#expect(replacement.isAccessibilityElement)
		#expect(!(replacement is UIAccessibilityContainerDataTable))
		#expect(table.accessibilityDataTableCellElement(forRow: 999997, column: 3) == nil)
	}

	@Test func currentPositionAndLocalDragStateSupplementTheControl() throws {
		let host = Host()
		defer { host.close() }
		try host.show("""
			<g role="list"><rect id="place" role="listitem" aria-label="Ljubljana" aria-current="page"
				  aria-setsize="5" aria-posinset="2" aria-grabbed="true" aria-dropeffect="move copy"
				  aria-valuetext="Slovenia" width="100" height="100"/></g>
			""")
		let details = try host.details("place")
		#expect(details.map(\.label) == ["Current", "Position", "Grabbed", "Drop effect"])
		#expect(details.map(\.value) == ["Page", "2 of 5", "Yes", "Move, Copy"])
		#expect(try host.target("place").accessibilityValue == "Slovenia")
		try host.show("""
			<g role="list"><rect id="place" role="listitem" aria-label="Ljubljana" aria-current="false"
				  aria-setsize="0" aria-posinset="-3" aria-dropeffect="bogus" width="100" height="100"/></g>
			""")
		#expect(try host.details("place").isEmpty)
	}
	#endif
}
#endif
