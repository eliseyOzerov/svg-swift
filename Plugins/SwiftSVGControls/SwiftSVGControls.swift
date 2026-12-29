import Foundation
import PackagePlugin

@main
struct SwiftSVGControls: BuildToolPlugin {
	func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
		guard let target = target as? SourceModuleTarget else { return [] }
		return try commands(for: target.sourceFiles, in: context.pluginWorkDirectoryURL,
			tool: context.tool(named: "SwiftSVGControlGenerator").url)
	}

	private func commands(for files: FileList, in directory: URL, tool: URL) -> [Command] {
		let inputs = files.map(\.url).filter { $0.pathExtension.lowercased() == "svg" }
			.sorted { $0.path < $1.path }
		guard !inputs.isEmpty else { return [] }
		let output = directory.appendingPathComponent("SwiftSVGControls.generated.swift")
		return [.buildCommand(
			displayName: "Generate SwiftSVG controls",
			executable: tool,
			arguments: [output.path] + inputs.map(\.path),
			inputFiles: inputs,
			outputFiles: [output]
		)]
	}
}

#if canImport(XcodeProjectPlugin)
import XcodeProjectPlugin

extension SwiftSVGControls: XcodeBuildToolPlugin {
	func createBuildCommands(context: XcodePluginContext, target: XcodeTarget) throws -> [Command] {
		try commands(for: target.inputFiles, in: context.pluginWorkDirectoryURL,
			tool: context.tool(named: "SwiftSVGControlGenerator").url)
	}
}
#endif
