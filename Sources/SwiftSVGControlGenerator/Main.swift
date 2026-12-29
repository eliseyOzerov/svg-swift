import Foundation

@main
enum SwiftSVGControlGenerator {
	static func main() {
		do {
			let paths = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
			guard let output = paths.first, paths.count > 1 else {
				throw GenerationError("Usage: SwiftSVGControlGenerator output.swift input.svg [...]")
			}
			let source = try Generator.source(for: Array(paths.dropFirst()))
			try source.write(to: output, atomically: true, encoding: .utf8)
		} catch {
			FileHandle.standardError.write(Data("\(error)\n".utf8))
			exit(1)
		}
	}
}
