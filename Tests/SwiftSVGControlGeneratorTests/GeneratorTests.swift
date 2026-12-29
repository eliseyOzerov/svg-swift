import Foundation
import Testing
@testable import SwiftSVGControlGenerator

struct GeneratorTests {
	private func generate(_ files: [(String, String)]) throws -> String {
		let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
		defer { try? FileManager.default.removeItem(at: directory) }
		let urls = try files.map { name, svg in
			let file = directory.appendingPathComponent(name)
			try svg.write(to: file, atomically: true, encoding: .utf8)
			return file
		}
		return try Generator.source(for: urls)
	}

	@Test func typedMembersPreserveOriginalIDs() throws {
		let source = try generate([("casa-sol.svg", """
			<svg xmlns="http://www.w3.org/2000/svg" id="root">
				<g id="home"><path id="roof-outline"/><circle id="iconPane"/></g>
				<linearGradient id="sky"/><clipPath id="crop"/>
			</svg>
			""")])
		#expect(source.contains("struct CasaSolControls:"))
		#expect(source.contains("`root`: SVGElementControls<SVGDocument>"))
		#expect(source.contains("`home`: SVGElementControls<SVGGroupData>"))
		#expect(source.contains("`sky`: SVGElementControls<SVGLinearGradientDef>"))
		#expect(source.contains("`crop`: SVGElementControls<SVGClipPathDef>"))
		#expect(source.contains("`roofOutline`: SVGElementControls<SVGPathData>"))
		#expect(source.contains("`iconPane`: SVGElementControls<SVGCircleData>"))
		#expect(source.contains(#"set { overrides["roof-outline"] = newValue }"#))
		#expect(source.components(separatedBy: "set {").count == 3)
	}

	@Test func identifiersAndEscaping() throws {
		let source = try generate([("3.svg", #"""
			<svg:svg xmlns:svg="http://www.w3.org/2000/svg">
				<svg:path id="class"/><svg:g id="9-moons"/><svg:circle id="a&quot;\(b)"/>
			</svg:svg>
			"""#)])
		#expect(source.contains("struct _3Controls:"))
		#expect(source.contains("`class`: SVGElementControls<SVGPathData>"))
		#expect(source.contains("`_9Moons`:"))
		#expect(source.contains(#"overrides["a\"\\(b)"]"#))
	}

	@Test func documentScopesAndOrdering() throws {
		let doc = #"<svg><g id="home"/></svg>"#
		let first = try generate([("Zulu.svg", doc), ("Alpha.svg", doc)])
		let second = try generate([("Alpha.svg", doc), ("Zulu.svg", doc)])
		#expect(first == second)
	}

	@Test func diagnosesAmbiguousNamesAndMalformedInput() throws {
		let cases = [
			(#"<svg><g id="a"/><path id="a"/></svg>"#, "Duplicate SVG id 'a'"),
			(#"<svg><g id="big-icon"/><path id="bigIcon"/></svg>"#, "'big-icon' and 'bigIcon'"),
			(#"<svg id="overrides"/>"#, "conflicts with the generated Swift property 'overrides'"),
			(#"<svg id="--"/>"#, "Invalid SVG id"),
			("<svg><path></svg>", "error:"),
			("<html/>", "Expected an SVG document"),
		]
		for (svg, message) in cases {
			#expect(throws: GenerationError.self) {
				do {
					_ = try generate([("Input.svg", svg)])
				} catch {
					#expect(String(describing: error).contains("Input.svg:"))
					#expect(String(describing: error).contains(message))
					throw error
				}
			}
		}
		#expect(throws: GenerationError.self) {
			try generate([("two-words.svg", "<svg/>"), ("TwoWords.svg", "<svg/>")])
		}
	}
}
