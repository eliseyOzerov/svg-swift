// swift-tools-version: 6.1

import PackageDescription

let package = Package(
	name: "SwiftSVG",
	platforms: [.iOS(.v18), .macOS(.v14), .tvOS(.v17), .visionOS(.v1)],
	products: [
		.library(name: "SwiftSVG", targets: ["SwiftSVG"]),
		.plugin(name: "SwiftSVGControls", targets: ["SwiftSVGControls"]),
	],
	targets: [
		.target(name: "SwiftSVG", resources: [.copy("Resources/Chromium")]),
		.executableTarget(name: "SwiftSVGControlGenerator"),
		.plugin(
			name: "SwiftSVGControls",
			capability: .buildTool(),
			dependencies: ["SwiftSVGControlGenerator"]
		),
		.testTarget(name: "SwiftSVGControlGeneratorTests", dependencies: ["SwiftSVGControlGenerator"]),
		.testTarget(
			name: "SwiftSVGTests",
			dependencies: ["SwiftSVG"],
			resources: [
				.process("VisualFixtures"),
			]
		),
	]
)
