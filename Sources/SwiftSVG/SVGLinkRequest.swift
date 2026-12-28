import Foundation

/// A user-activated anchor. SwiftSVG never sends tracking pings, constructs a
/// referrer, creates a browsing context, or writes a downloaded file.
public struct SVGLinkRequest: Equatable, Sendable {
	/// The intent a host can handle using its own navigation and export UI.
	public enum Action: Equatable, Sendable {
		/// Open in the current navigation context.
		case navigate
		/// Open separately. SVG content cannot choose or reuse a host window.
		case newContext
		/// Offer a file to the user. The optional name is a hint, never a path.
		case download(suggestedFilename: String?)
	}

	/// The anchor's identifier, independent of which child was tapped.
	public let linkID: String
	/// An HTTP(S) destination without credentials, or a local fragment.
	public let url: URL
	/// The language of the linked resource, when declared.
	public let destinationLanguage: String?
	public let action: Action

	init(link: SVGLinkData, url: URL) {
		linkID = link.id
		self.url = url
		destinationLanguage = link.destinationLanguage
		if let value = link.download {
			action = .download(suggestedFilename: Self.filename(value))
		} else {
			let target = link.target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
			switch target {
			case "", "_self", "_top", "_parent": action = .navigate
			case "_blank": action = .newContext
			default: action = target.hasPrefix("_") ? .navigate : .newContext
			}
		}
	}

	/// Keep the final component only. Reject hidden names, controls, bidirectional
	/// overrides and ambiguous separators instead of guessing at an extension.
	private static func filename(_ value: String) -> String? {
		let start = value.lastIndex { $0 == "/" || $0 == "\\" }.map { value.index(after: $0) }
		let name = value[(start ?? value.startIndex)...].trimmingCharacters(in: .whitespacesAndNewlines)
		guard !name.isEmpty, name.utf8.count <= 255, !name.hasPrefix("."), !name.hasSuffix("."),
			  !name.unicodeScalars.contains(where: {
				  CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0)
					  || $0 == ":" || $0 == "/" || $0 == "\\" || $0.properties.isBidiControl
			  }) else { return nil }
		return name
	}
}

public extension SVG {
	/// Handle activated links instead of passing them to SwiftUI's openURL.
	/// A link to a named view in this document still selects that view locally.
	/// Installing a new handler replaces the previous handler.
	func onSVGLink(_ action: @escaping @MainActor (SVGLinkRequest) -> Void) -> SVG {
		var copy = self
		copy.linkHandler = action
		return copy
	}
}

extension SVGLinkData {
	/// A target language describes the destination, never the language
	/// VoiceOver should use to read this link's label.
	var destinationLanguage: String? {
		guard let text = hreflang?.trimmingCharacters(in: .whitespacesAndNewlines),
			  !text.isEmpty, text.utf8.count <= 255 else { return nil }
		let parts = text.split(separator: "-", omittingEmptySubsequences: false)
		guard let first = parts.first, first.allSatisfy(\.isLetter),
			  parts.allSatisfy({ part in
				  (1...8).contains(part.count) && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
			  }) else { return nil }
		return text
	}
}
