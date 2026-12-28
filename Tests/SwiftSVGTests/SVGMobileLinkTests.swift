#if os(macOS) || (canImport(UIKit) && !os(watchOS))
import SwiftSVG
import Foundation
import os
import Testing
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Observe only the private loopback namespace used by this test. The
/// positive controls also finish locally, without starting an HTTP server.
private final class LinkRequestProbe: URLProtocol, @unchecked Sendable {
	static let origin = "https://127.0.0.1:1/swiftsvg-probe/"
	static let paths = OSAllocatedUnfairLock(initialState: [String]())

	override class func canInit(with request: URLRequest) -> Bool {
		request.url?.absoluteString.hasPrefix(origin) == true
	}

	override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

	override func startLoading() {
		guard let url = request.url else { return }
		Self.paths.withLock { $0.append(url.lastPathComponent) }
		let response = URLResponse(url: url, mimeType: "text/plain", expectedContentLength: 5, textEncodingName: "utf-8")
		client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
		client?.urlProtocol(self, didLoad: Data("local".utf8))
		client?.urlProtocolDidFinishLoading(self)
	}

	override func stopLoading() {}
}

/// Mount public SVG views and dispatch actual native control actions. The host
/// separately records ordinary SwiftUI URL opens and opt-in link requests.
@MainActor @Suite(.serialized)
struct SVGMobileLinkTests {
	private typealias Host = SVGNativeEventTests.Host

	@Test func loadingAndActivatingUntrustedContentMakesNoURLSessionRequests() async throws {
		let origin = LinkRequestProbe.origin
		LinkRequestProbe.paths.withLock { $0.removeAll() }
		try #require(URLProtocol.registerClass(LinkRequestProbe.self))
		defer { URLProtocol.unregisterClass(LinkRequestProbe.self) }
		func calibration(_ value: String) async throws {
			let url = try #require(URL(string: origin + value))
			let (data, _) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 3))
			try #require(data == Data("local".utf8))
		}
		try await calibration("before")
		let host = try Host("""
			<script href="\(origin)script" crossorigin="use-credentials"/>
			<image href="\(origin)image" width="100" height="100"/>
			<a id="go" href="\(origin)link" ping="\(origin)ping \(origin)second" rel="opener"
			   referrerpolicy="unsafe-url" download="file.txt" onclick="this.remove()">
				<rect id="target" width="100" height="100"/>
			</a>
			""")
		defer { host.close() }
		host.interceptLinks = true
		host.show()
		try host.tap(50)
		try host.tap(50)
		try await calibration("after")
		#expect(host.clicks.map(\.targetID) == ["target", "target"])
		#expect(host.requests.map(\.url.absoluteString) == [origin + "link", origin + "link"])
		#expect(host.links.isEmpty)
		#expect(LinkRequestProbe.paths.withLock { $0 } == ["before", "after"])
	}

	@Test func nativePolicyBelongsToTheAnchorEvenWithAChildEvent() throws {
		let host = try Host("""
			<a id="here" href="https://example.invalid/path" target="_self" hreflang="en">
				<rect id="left" width="30" height="100"/>
			</a>
			<a id="there" href="https://example.invalid/path" target="_BLANK" hreflang="fr-CA">
				<rect id="right" x="35" width="30" height="100"/>
			</a>
			<a id="save" href="https://example.invalid/path" download="one.txt" target="_blank">
				<rect id="file" x="70" width="30" height="100"/>
			</a>
			""")
		defer { host.close() }
		host.interceptLinks = true
		host.show()
		#expect(host.requests.isEmpty && host.links.isEmpty)
		try host.tap(15)
		try host.tap(50)
		try host.tap(80)
		#expect(host.clicks.map(\.targetID) == ["left", "right", "file"])
		#expect(host.requests.map(\.linkID) == ["here", "there", "save"])
		#expect(host.requests.map(\.destinationLanguage) == ["en", "fr-CA", nil])
		#expect(host.requests.map(\.action) == [.navigate, .newContext, .download(suggestedFilename: "one.txt")])
		#expect(host.requests.allSatisfy { $0.url.absoluteString == "https://example.invalid/path" })
		#expect(host.links.isEmpty)
		host.interceptLinks = false
		host.show()
		try host.tap(50)
		#expect(host.requests.count == 3)
		#expect(host.links.map(\.absoluteString) == ["https://example.invalid/path"])
	}

	@Test func accessibilityActivationAndTapOfferTheSameName() throws {
		let host = try Host("""
			<a id="file" aria-label="Export" href="https://example.invalid/doc" download="../folder/two.txt"
				hreflang="fr" ping="https://example.invalid/no" referrerpolicy="unsafe-url"
				rel="opener" onclick="window.open('bad')"><rect width="100" height="100"/></a>
			""")
		defer { host.close() }
		host.interceptLinks = true
		host.observe = false
		host.show()
		let action = try #require(host.hit(50))
		#if os(macOS)
		#expect(action.accessibilityPerformPress())
		#else
		#expect(action.accessibilityActivate())
		#endif
		try host.tap(50)
		try #require(host.requests.count == 2)
		#expect(host.requests[0] == host.requests[1])
		#expect(host.requests[0].action == .download(suggestedFilename: "two.txt"))
		#expect(host.requests[0].destinationLanguage == "fr")
		#expect(host.requests[0].url.absoluteString == "https://example.invalid/doc")
		#expect(host.events.isEmpty && host.links.isEmpty)
		host.disabled = true
		host.show()
		#if os(macOS)
		#expect(!action.accessibilityPerformPress())
		#else
		#expect(!action.accessibilityActivate())
		#endif
		#expect(host.requests.count == 2)
	}

	@Test func suggestionsAreNamesAndNeverPaths() throws {
		let host = try Host("")
		defer { host.close() }
		host.interceptLinks = true
		host.observe = false
		let cases: [(String, String?)] = [
			("résumé.pdf", "résumé.pdf"), ("C:\\home\\music.txt", "music.txt"),
			("", nil), ("..", nil), ("a/", nil), (".private", nil), ("file:secret", nil),
			("a&#x202E;fdp.txt", nil), (String(repeating: "a", count: 256), nil)
		]
		for (value, name) in cases {
			host.document = try Host.parse("""
				<a id="item" href="#local" download="\(value)" hreflang="xx--invalid">
					<rect width="100" height="100"/>
				</a>
				""")
			host.show()
			try host.tap(50)
			#expect(host.requests.last?.action == .download(suggestedFilename: name))
			#expect(host.requests.last?.destinationLanguage == nil)
		}
		#expect(host.requests.count == cases.count && host.links.isEmpty)
	}

	@Test func blockedDestinationsAndDisabledLinksCannotRequestAnAction() throws {
		let host = try Host("")
		defer { host.close() }
		host.interceptLinks = true
		for url in ["javascript:alert(1)", "file:///ignored", "https://name:pw@example.invalid/a",
					"data:text/plain,plain", "app:launch", "//example.invalid", "relative.svg", ""] {
			host.document = try Host.parse("""
				<a href="\(url)" download="ignored" target="_blank"><rect width="100" height="100"/></a>
				""")
			host.show()
			if host.hit(50) != nil { try host.tap(50) }
		}
		host.document = try Host.parse("""
			<a href="https://example.invalid/" aria-disabled="true" download="off.txt"><rect width="100" height="100"/></a>
			""")
		host.show()
		if host.hit(50) != nil { try host.tap(50) }
		#expect(host.requests.isEmpty && host.links.isEmpty)
	}

	@Test func namedViewStillSelectsTheLocalViewport() throws {
		let host = try Host("""
			<view id="detail" viewBox="50 0 50 50"/>
			<a href="#detail" target="_blank"><rect width="25" height="100"/></a>
			<rect id="landmark" x="72" y="20" width="6" height="10"/>
			""")
		defer { host.close() }
		host.interceptLinks = true
		host.show()
		#expect(host.hit(50) == nil)
		try host.tap(10)
		host.show()
		try host.tap(50)
		#expect(host.clicks.last?.targetID == "landmark")
		#expect(host.links.isEmpty && host.requests.isEmpty)
	}

	#if !os(tvOS)
	@Test func changingTheActionDuringAPressCancelsItEvenWhenTheURLIsUnchanged() throws {
		func link(_ attributes: String) -> String {
			"""
			<a id="go" href="https://example.invalid/path" \(attributes)>
				<rect id="hit" width="45" height="100"/>
			</a>
			"""
		}
		let host = try Host(link(#"target="_self""#))
		defer { host.close() }
		host.interceptLinks = true
		host.show()
		for value in [#"target="_blank""#, #"download="one.txt""#, #"download="two.txt""#, #"download="two.txt" hreflang="de""#] {
			let old = try #require(host.hit(15))
			#if os(macOS)
			old.mouseDown(with: try host.mouse(.leftMouseDown, 15))
			#else
			old.sendActions(for: .touchDown)
			#endif
			host.document = try Host.parse(link(value))
			host.show()
			#if os(macOS)
			old.mouseUp(with: try host.mouse(.leftMouseUp, 15))
			#else
			old.sendActions(for: .touchUpInside)
			#expect(!old.accessibilityActivate())
			#endif
			#expect(host.requests.isEmpty && host.links.isEmpty && host.clicks.isEmpty)
		}
		let control = try #require(host.hit(15))
		#if os(macOS)
		control.mouseDown(with: try host.mouse(.leftMouseDown, 15))
		control.mouseUp(with: try host.mouse(.leftMouseUp, 80))
		#else
		control.sendActions(for: .touchDown)
		control.sendActions(for: .touchUpOutside)
		#endif
		#expect(host.requests.isEmpty && host.links.isEmpty && host.clicks.isEmpty)
		try host.tap(15)
		#expect(host.requests.map(\.action) == [.download(suggestedFilename: "two.txt")])
		#expect(host.requests.first?.destinationLanguage == "de")
	}
	#endif
}
#endif
