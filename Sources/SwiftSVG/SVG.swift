import CoreGraphics
import CoreText
import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// A SwiftUI view that renders an `SVGDocument` with the package's native path renderer.
public struct SVG: View {
	@Binding private var boundDocument: SVGDocument?
	@State private var loadedDocument: SVGDocument?
	@State private var loadedSourceID: String?
	@State private var animationStartDate = Date()
	@State private var selectedView: SVGViewData?
	@State private var playback = SVGEventPlayback()
	@Environment(\.openURL) private var openURL

	private var initialDocument: SVGDocument?
	private var usesBoundDocument: Bool
	private var loadSource: SVGLoadSource?
	var eventHandlers = [SVGEventHandler]()
	var linkHandler: (@MainActor (SVGLinkRequest) -> Void)?

	/// Rendering and layout options applied to the document.
	public var options: SVGRenderOptions

	/// The parsed SVG document this view renders when one is available.
	public var document: SVGDocument? {
		usesBoundDocument ? boundDocument : initialDocument
	}

	/// Creates a SwiftUI SVG view from a parsed document.
	///
	/// - Parameters:
	///   - document: The parsed SVG document to display.
	///   - options: Rendering and layout options for the root drawing pass.
	public init(_ document: SVGDocument, options: SVGRenderOptions = SVGRenderOptions()) {
		self.init(initialDocument: document, boundDocument: nil, loadSource: nil, options: options)
	}

	/// Creates a SwiftUI SVG view backed by a mutable optional document binding.
	///
	/// Use this initializer when the document may be loaded later, or when callers want to modify the parsed document after the view appears.
	///
	/// - Parameters:
	///   - document: A binding to the document the view should render.
	///   - options: Rendering and layout options for the root drawing pass.
	public init(_ document: Binding<SVGDocument?>, options: SVGRenderOptions = SVGRenderOptions()) {
		self.init(initialDocument: nil, boundDocument: document, loadSource: nil, options: options)
	}

	/// Creates a SwiftUI SVG view backed by a mutable document binding.
	///
	/// - Parameters:
	///   - document: A binding to the document the view should render.
	///   - options: Rendering and layout options for the root drawing pass.
	public init(_ document: Binding<SVGDocument>, options: SVGRenderOptions = SVGRenderOptions()) {
		self.init(Binding<SVGDocument?>(
			get: { document.wrappedValue },
			set: { newValue in
				if let newValue {
					document.wrappedValue = newValue
				}
			}
		), options: options)
	}

	/// Parses SVG source and creates a SwiftUI SVG view when parsing succeeds.
	///
	/// - Parameters:
	///   - source: The SVG XML source string to parse.
	///   - parser: The parser configuration to use.
	///   - options: Rendering and layout options for the root drawing pass.
	public init?(source: String, parser: SVGParser = SVGParser(), options: SVGRenderOptions = SVGRenderOptions()) {
		guard let document = parser.parse(source) else { return nil }
		self.init(document, options: options)
	}

	/// Creates a SwiftUI SVG view that loads SVG XML from a bundled resource path.
	///
	/// This mirrors SwiftUI's `Image` initializer for the common bundled-asset case. Pass `"checkmark"` for `checkmark.svg`, or a relative path such as `"Icons/checkmark.svg"` for a resource in a bundle subdirectory.
	///
	/// - Parameters:
	///   - resourcePath: The bundled SVG resource name or relative path.
	///   - bundle: The bundle that contains the SVG resource.
	///   - document: An optional binding that receives the parsed document after loading.
	///   - options: Rendering and layout options for the root drawing pass.
	public init(bundle resourcePath: String, in bundle: Bundle = .main, document: Binding<SVGDocument?>? = nil, options: SVGRenderOptions = SVGRenderOptions()) {
		let url = SVGBundleResource.url(for: resourcePath, in: bundle)
		self.init(initialDocument: nil, boundDocument: document, loadSource: url.map(SVGLoadSource.file), options: options)
	}

	/// Creates a SwiftUI SVG view that loads SVG XML from a bundled resource path.
	///
	/// Pass `"checkmark"` for `checkmark.svg`, or a relative path such as `"Icons/checkmark.svg"` for a resource in a bundle subdirectory.
	///
	/// - Parameters:
	///   - resourcePath: The bundled SVG resource name or relative path.
	///   - bundle: The bundle that contains the SVG resource.
	///   - document: An optional binding that receives the parsed document after loading.
	///   - options: Rendering and layout options for the root drawing pass.
	public init(_ resourcePath: String, bundle: Bundle = .main, document: Binding<SVGDocument?>? = nil, options: SVGRenderOptions = SVGRenderOptions()) {
		self.init(bundle: resourcePath, in: bundle, document: document, options: options)
	}

	/// Creates a SwiftUI SVG view that loads SVG XML from a network URL.
	///
	/// - Parameters:
	///   - url: The remote URL to load with `URLSession`.
	///   - document: An optional binding that receives the parsed document after loading.
	///   - options: Rendering and layout options for the root drawing pass.
	public init(url: URL, document: Binding<SVGDocument?>? = nil, options: SVGRenderOptions = SVGRenderOptions()) {
		self.init(initialDocument: nil, boundDocument: document, loadSource: .url(url), options: options)
	}

	/// Parses SVG XML from an asset catalog data asset and creates a SwiftUI SVG view when parsing succeeds.
	///
	/// - Parameters:
	///   - name: The asset catalog data asset name.
	///   - bundle: The bundle that contains the asset catalog.
	///   - parser: The parser configuration to use.
	///   - options: Rendering and layout options for the root drawing pass.
	public init?(asset name: String, bundle: Bundle = .main, parser: SVGParser = SVGParser(), options: SVGRenderOptions = SVGRenderOptions()) {
		guard
			let source = SVGAssetCatalog.source(named: name, bundle: bundle),
			let document = parser.parse(source)
		else {
			return nil
		}
		self.init(document, options: options)
	}

	/// Creates a SwiftUI SVG view that loads SVG XML from a file URL.
	///
	/// - Parameters:
	///   - url: The file URL for an SVG stored in the app's filesystem.
	///   - document: An optional binding that receives the parsed document after loading.
	///   - options: Rendering and layout options for the root drawing pass.
	public init(file url: URL, document: Binding<SVGDocument?>? = nil, options: SVGRenderOptions = SVGRenderOptions()) {
		self.init(initialDocument: nil, boundDocument: document, loadSource: .file(url), options: options)
	}

	/// Creates a SwiftUI SVG view that loads SVG XML from a filesystem path.
	///
	/// - Parameters:
	///   - path: The path for an SVG stored in the app's filesystem.
	///   - document: An optional binding that receives the parsed document after loading.
	///   - options: Rendering and layout options for the root drawing pass.
	public init(file path: String, document: Binding<SVGDocument?>? = nil, options: SVGRenderOptions = SVGRenderOptions()) {
		self.init(file: URL(fileURLWithPath: path), document: document, options: options)
	}

	/// The SwiftUI body that renders the document into a `Canvas`.
	public var body: some View {
		Group {
			if let renderDocument {
				render(renderDocument)
			} else {
				SwiftUI.Color.clear
			}
		}
		.onChange(of: options.animationsEnabled ? renderDocument : nil) {
			playback.reset(for: options.animationsEnabled ? renderDocument : nil)
		}
		.task(id: loadTaskID) {
			await loadSourceIfNeeded()
		}
	}

	private init(initialDocument: SVGDocument?, boundDocument: Binding<SVGDocument?>?, loadSource: SVGLoadSource?, options: SVGRenderOptions) {
		if let boundDocument {
			_boundDocument = boundDocument
			usesBoundDocument = true
		} else {
			_boundDocument = .constant(nil)
			usesBoundDocument = false
		}
		// Only loaded sources fill this; a passed-in document is read fresh from
		// `initialDocument` so a new one replaces the old.
		_loadedDocument = State(initialValue: nil)
		_loadedSourceID = State(initialValue: nil)
		self.initialDocument = initialDocument
		self.loadSource = loadSource
		self.options = options
	}

	private var loadTaskID: String {
		"\(loadSource?.id ?? "none"):\(renderDocument == nil)"
	}

	var renderDocument: SVGDocument? {
		usesBoundDocument ? boundDocument : loadedDocument ?? initialDocument
	}

	@ViewBuilder private func render(_ document: SVGDocument) -> some View {
		let plan = options.animationsEnabled && !document.animations.isEmpty ? playback.plan(for: document) : nil
		if let plan, options.animationTime == nil {
			// A drawing waiting only for input needs no display ticks. The
			// first tick after input may still carry the previous frame date.
			TimelineView(.animation(paused: plan.windows.allSatisfy(\.isEmpty))) { timeline in
				let now = max(plan.latestInput, timeline.date.timeIntervalSince(animationStartDate))
				render(document, animationTime: now, plan: plan)
			}
		} else {
			render(document, animationTime: options.animationTime, plan: plan)
		}
	}

	@ViewBuilder private func render(_ document: SVGDocument, animationTime: TimeInterval?, plan: SVGAnimationPlan?) -> some View {
		let visibleDocument = applyingSelectedView(to: document)
		let time = options.animationsEnabled ? animationTime : nil
		let interests = inputInterests(plan)
		let frame = !eventHandlers.isEmpty && plan != nil ? time.map {
			SVGEventPlayback.Frame(time: max(0, $0), revision: playback.revision, document: document)
		} : nil
		Canvas { context, size in
			let renderer = SVGCanvasRenderer(document: visibleDocument, size: size, options: options, animationTime: time, animationPlan: plan)
			renderer.render(in: &context)
		}
		.onChange(of: frame, initial: true) {
			guard let frame, let plan else { return }
			for event in playback.advance(to: frame.time, document: document, plan: plan) {
				for handler in eventHandlers { handler(event) }
			}
		}
		.overlay {
			if visibleDocument.needsInteraction || !interests.isEmpty {
				GeometryReader { proxy in
					let renderer = SVGCanvasRenderer(document: visibleDocument, size: proxy.size, options: options, animationTime: time, animationPlan: plan)
					SVGInteractionBridge(scene: renderer.interactionScene(interests: interests), input: { input in
						let now = max(0, options.animationTime ?? Date().timeIntervalSince(animationStartDate))
						let event = input.event(at: now)
						if let plan { playback.record(event, document: document, plan: plan) }
						for handler in eventHandlers { handler(event) }
					}) { request in
						let url = request.url
						if url.scheme == nil, let id = url.fragment, let view = document.defs.views[id] {
							selectedView = view
						} else if let linkHandler {
							linkHandler(request)
						} else {
							openURL(url)
						}
					}
					// Suppress the placeholder ImageRenderer draws for platform
					// views. Leave the hit and accessibility surfaces at full
					// opacity so the live control remains interactive.
					.colorMultiply(SwiftUI.Color.clear)
				}
			}
		}
		.aspectRatio(document.viewBox.aspectRatio, contentMode: options.contentMode)
	}

	private func inputInterests(_ plan: SVGAnimationPlan?) -> SVGEventInterests {
		var interests = plan?.interests ?? SVGEventInterests()
		interests.include(eventHandlers)
		return interests
	}

	private func applyingSelectedView(to document: SVGDocument) -> SVGDocument {
		guard let selectedView, document.defs.views[selectedView.id] == selectedView else { return document }
		var result = document
		if let box = selectedView.viewBox { result.viewBox = box }
		if let aspect = selectedView.preserveAspectRatio { result.preserveAspectRatio = aspect }
		return result
	}

	@MainActor private func loadSourceIfNeeded() async {
		guard let loadSource else { return }
		guard renderDocument == nil || loadedSourceID != loadSource.id else { return }
		guard let document = try? await SVGDocumentLoader.load(from: loadSource) else { return }
		if usesBoundDocument {
			boundDocument = document
		} else {
			loadedDocument = document
		}
		loadedSourceID = loadSource.id
	}
}

public extension SVG {
	/// Returns a copy of this SVG using the requested rendering mode.
	func renderingMode(_ renderingMode: SVGRenderingMode) -> SVG {
		var copy = self
		copy.options.renderingMode = renderingMode
		return copy
	}

	/// Returns a copy of this SVG that either preserves authored paint colors or renders as a template.
	func preservingOriginalColors(_ preservesOriginalColors: Bool = true) -> SVG {
		renderingMode(preservesOriginalColors ? .original : .template)
	}

	/// Returns a copy of this SVG that renders all fill paint with a single SwiftUI color.
	func fill(_ color: SwiftUI.Color) -> SVG {
		var copy = self
		copy.options.fillColor = color
		return copy
	}

	/// Returns a copy of this SVG that renders all stroke paint with a single SwiftUI color and line width.
	func stroke(_ color: SwiftUI.Color, lineWidth: Double) -> SVG {
		var copy = self
		copy.options.strokeColor = color
		copy.options.strokeWidth = lineWidth
		return copy
	}

	/// Returns a copy of this SVG that renders all stroke paint with a single SwiftUI color.
	func stroke(_ color: SwiftUI.Color) -> SVG {
		var copy = self
		copy.options.strokeColor = color
		return copy
	}
}

/// Controls how `SVG` maps a parsed document into SwiftUI layout and drawing.
public struct SVGRenderOptions {
	/// The SwiftUI content mode used when the view proposes the document aspect ratio.
	public var contentMode: ContentMode
	/// An optional override for the root document's `preserveAspectRatio` mapping.
	public var preserveAspectRatio: SVGPreserveAspectRatio?
	/// A root opacity multiplier applied to all rendered content.
	public var opacity: Double
	/// Whether declarative SVG animation elements are applied during rendering.
	public var animationsEnabled: Bool
	/// A fixed document time in seconds for deterministic animation snapshots, or `nil` for live SwiftUI timeline rendering.
	public var animationTime: TimeInterval?
	/// For externally driven playback, permit live Canvas painting at explicit
	/// animation times. Leave false for pixel-accurate fixed-time snapshots.
	public var usesLivePainting = false
	/// Element paint edits applied after sampling animation, without restarting playback.
	public var paintOverrides = SVGPaintOverrides()
	/// Whether SVG paint is rendered as authored or as the current SwiftUI foreground style.
	public var renderingMode: SVGRenderingMode
	/// An optional root fill color override applied to rendered shapes and text.
	public var fillColor: SwiftUI.Color?
	/// An optional root stroke color override applied to rendered shapes.
	public var strokeColor: SwiftUI.Color?
	/// An optional root stroke width override applied to rendered shapes.
	public var strokeWidth: Double?

	/// Creates rendering options for `SVG`.
	///
	/// - Parameters:
	///   - contentMode: The SwiftUI content mode used for aspect-ratio layout.
	///   - preserveAspectRatio: A root `preserveAspectRatio` override, or `nil` to use the parsed document value.
	///   - opacity: A root opacity multiplier applied to rendered content.
	///   - animationsEnabled: Whether declarative SVG animation elements are applied during rendering.
	///   - animationTime: A fixed document time in seconds, or `nil` to render animations live.
	///   - renderingMode: Whether to render SVG paint as authored or as the current SwiftUI foreground style.
	///   - fillColor: A root fill color override, or `nil` to use parsed fill paint.
	///   - strokeColor: A root stroke color override, or `nil` to use parsed stroke paint.
	///   - strokeWidth: A root stroke width override, or `nil` to use parsed stroke widths.
	public init(contentMode: ContentMode = .fit, preserveAspectRatio: SVGPreserveAspectRatio? = nil, opacity: Double = 1, animationsEnabled: Bool = true, animationTime: TimeInterval? = nil, renderingMode: SVGRenderingMode = .template, fillColor: SwiftUI.Color? = nil, strokeColor: SwiftUI.Color? = nil, strokeWidth: Double? = nil) {
		self.contentMode = contentMode
		self.preserveAspectRatio = preserveAspectRatio
		self.opacity = opacity
		self.animationsEnabled = animationsEnabled
		self.animationTime = animationTime
		self.renderingMode = renderingMode
		self.fillColor = fillColor
		self.strokeColor = strokeColor
		self.strokeWidth = strokeWidth
	}
}

/// Controls whether `SVG` renders authored colors or inherits SwiftUI foreground styling.
public enum SVGRenderingMode: Equatable, Sendable {
	/// Render fill and stroke paint using the colors parsed from the SVG document.
	case original
	/// Render existing fill and stroke paint using the current SwiftUI foreground style.
	case template
}

private extension SVGPaint {
	var hasRenderablePaint: Bool {
		switch self {
		case .none, .contextFill, .contextStroke:
			return false
		case .color, .currentColor, .url, .urlWithFallback:
			return true
		}
	}
}

enum SVGLoadSource: Equatable {
	case url(URL)
	case file(URL)

	var id: String {
		switch self {
		case .url(let url):
			return "url:\(url.absoluteString)"
		case .file(let url):
			return "file:\(url.path)"
		}
	}
}

enum SVGDocumentLoader {
	static func load(from source: SVGLoadSource) async throws -> SVGDocument? {
		let data: Data
		switch source {
		case .url(let url):
			let response: URLResponse
			(data, response) = try await URLSession.shared.data(from: url)
			if let response = response as? HTTPURLResponse, !(200..<300).contains(response.statusCode) {
				return nil
			}
		case .file(let url):
			data = try Data(contentsOf: url)
		}
		return SVGParser().parse(data)
	}
}

enum SVGAssetCatalog {
	static func source(named name: String, bundle: Bundle) -> String? {
		#if canImport(UIKit) || canImport(AppKit)
		guard let data = NSDataAsset(name: name, bundle: bundle)?.data else { return nil }
		return String(data: data, encoding: .utf8)
		#else
		return nil
		#endif
	}
}

enum SVGBundleResource {
	static func url(for path: String, in bundle: Bundle) -> URL? {
		let filePath = path as NSString
		let fileExtension = filePath.pathExtension.isEmpty ? "svg" : filePath.pathExtension
		let pathWithoutExtension = filePath.pathExtension.isEmpty ? path : filePath.deletingPathExtension
		let resourcePath = pathWithoutExtension as NSString
		let name = resourcePath.lastPathComponent
		let directory = resourcePath.deletingLastPathComponent
		let subdirectory = directory.isEmpty || directory == "." ? nil : directory

		return bundle.url(forResource: name, withExtension: fileExtension, subdirectory: subdirectory)
			?? bundle.url(forResource: pathWithoutExtension, withExtension: fileExtension)
			?? bundle.url(forResource: name, withExtension: fileExtension)
			?? bundle.url(forResource: path, withExtension: nil)
	}
}

struct SVGCanvasRenderer {
	var document: SVGDocument
	var size: CGSize
	var options: SVGRenderOptions
	var animationTime: TimeInterval?
	var animationPlan: SVGAnimationPlan?
	var animationTimeline: SVGAnimationTimeline? {
		guard animationTime != nil || !options.paintOverrides.isEmpty else { return nil }
		return SVGAnimationTimeline(document: document, time: animationTime, plan: animationPlan,
									paintOverrides: options.paintOverrides)
	}

	// During timeline playback, let Canvas retain vector operations rather
	// than building device-sized CPU bitmaps for every shape on every tick.
	// Explicit snapshots and static documents keep exact device coverage.
	var isLivePainting: Bool {
		options.animationsEnabled && animationPlan != nil && animationTime != nil &&
			(options.animationTime == nil || options.usesLivePainting)
	}

	func prefersNativePainting(for attributes: SVGPaintAttributes) -> Bool {
		isLivePainting &&
			attributes.shapeRendering != .crispEdges && attributes.shapeRendering != .geometricPrecision &&
			attributes.filterID == nil && attributes.maskID == nil
	}

	var activeReferences: Set<String> = []
	var instanceBudget = 65_536
	var checkedUse = false
	var markerHost: SVGPaintAttributes?
	// Bounds in the enclosing Canvas, before the document viewBox transform.
	private(set) var canvasViewport: CGRect = .zero

	/// Track the active branch so a recursive resource stops at its back
	/// edge, while a later sibling may still use the same resource.
	private func following(_ id: String, copies: Int = 1) -> Self? {
		guard activeReferences.count < 32, !activeReferences.contains(id),
			  copies > 0, copies <= instanceBudget else { return nil }
		var child = self
		child.activeReferences.insert(id)
		child.instanceBudget /= copies
		child.checkedUse = false
		return child
	}

	func followingUse(_ id: String) -> Self? {
		guard var child = following(id) else { return nil }
		if !checkedUse {
			var expansion = SVGUseExpansion(defs: document.defs, limit: instanceBudget)
			guard expansion.accepts(id) else { return nil }
		}
		child.checkedUse = true
		return child
	}

	var rootTransform: Transform? {
		guard size.width > 0, size.height > 0 else { return nil }
		return (options.preserveAspectRatio ?? document.preserveAspectRatio).viewBoxTransform(
			from: document.viewBox,
			to: Rect(x: 0, y: 0, width: size.width, height: size.height)
		)
	}

	func render(in context: inout GraphicsContext) {
		guard let transform = rootTransform else { return }

		guard document.rootAttributes.canRenderChildren else { return }
		var renderer = self
		renderer.canvasViewport = CGRect(origin: .zero, size: size)
			.intersection(context.clipBoundingRect).applying(context.transform)
		var canvas = context
		if let clip = document.rootAttributes.viewportClip {
			renderer.clipViewport(clip.rect(in: size), in: &canvas)
		}
		guard !renderer.canvasViewport.isEmpty else { return }
		let animationTimeline = self.animationTimeline
		if let frame = renderer.livePainting(scale: canvas.environment.displayScale, timeline: animationTimeline,
											 transform: canvas.transform) {
			canvas.withCGContext { frame.draw(in: $0) }
			return
		}
		canvas.opacity *= options.opacity * document.rootAttributes.opacity
		canvas.drawLayer { layer in
			layer.concatenate(transform.cgAffineTransform)
			layer.concatenate(document.rootAttributes.transform.cgAffineTransform)
			applyClip(attributes: document.rootAttributes, bounds: document.viewBox, in: &layer)
			if options.renderingMode == .original, options.fillColor == nil, options.strokeColor == nil,
			   options.strokeWidth == nil, SVGSolidPainting.draw(renderer, timeline: animationTimeline, in: layer) { return }
			renderer.renderSiblings(document.elements, timeline: animationTimeline, in: &layer)
		}
	}

	/// Only the immediately preceding static sibling is known to be
	/// unobstructed. A group or viewport begins a fresh paint sequence.
	private func renderSiblings(_ elements: [SVGElement], timeline: SVGAnimationTimeline?, in layer: inout GraphicsContext) {
		var backdrop: SVGRectData?
		for element in elements {
			render(element, opacity: 1, timeline: timeline, backdrop: backdrop, in: &layer)
			if document.animations.isEmpty, options.opacity == 1, case .rect(let rect) = element {
				backdrop = rect
			} else {
				backdrop = nil
			}
		}
	}

	/// Keep the analytic rasterizer's device bounds in step with the
	/// Canvas clip, including a viewport within a group or symbol.
	private mutating func clipViewport(_ rect: CGRect, in context: inout GraphicsContext) {
		canvasViewport = canvasViewport.intersection(rect.applying(context.transform))
		context.clip(to: SwiftUI.Path(rect))
	}

	private func render(_ element: SVGElement, opacity: Double, timeline: SVGAnimationTimeline?, backdrop: SVGRectData? = nil, in context: inout GraphicsContext) {
		let element = timeline?.applying(to: element) ?? element
		switch element {
		case .path(let data):
			render(path: data.path, sourcePath: data, attributes: data.attributes, inheritedOpacity: opacity, backdrop: backdrop, forceStroke: false, timeline: timeline, in: &context)
		case .rect(let data):
			render(path: data.path, attributes: data.attributes, inheritedOpacity: opacity, backdrop: backdrop, forceStroke: false, timeline: timeline, in: &context)
		case .circle(let data):
			render(path: data.path, oval: true, attributes: data.attributes, inheritedOpacity: opacity, backdrop: backdrop, forceStroke: false, timeline: timeline, in: &context)
		case .ellipse(let data):
			render(path: data.path, oval: true, attributes: data.attributes, inheritedOpacity: opacity, backdrop: backdrop, forceStroke: false, timeline: timeline, in: &context)
		case .line(let data):
			render(path: data.path, attributes: data.attributes, inheritedOpacity: opacity, backdrop: backdrop, forceStroke: true, timeline: timeline, in: &context)
		case .polygon(let data):
			render(path: data.path, attributes: data.attributes, inheritedOpacity: opacity, backdrop: backdrop, forceStroke: false, timeline: timeline, in: &context)
		case .polyline(let data):
			render(path: data.path, attributes: data.attributes, inheritedOpacity: opacity, backdrop: backdrop, forceStroke: false, timeline: timeline, in: &context)
		case .group(let data):
			render(children: data.children, attributes: data.attributes, inheritedOpacity: opacity, timeline: timeline, in: &context)
		case .switch(let data):
			render(children: data.children, attributes: data.attributes, inheritedOpacity: opacity, timeline: timeline, in: &context)
		case .link(let data):
			render(children: data.children, attributes: data.attributes, inheritedOpacity: opacity, timeline: timeline, in: &context)
		case .svg(let data):
			render(viewport: data, inheritedOpacity: opacity, timeline: timeline, in: &context)
		case .unknown(let data):
			render(children: data.children, attributes: data.attributes, inheritedOpacity: opacity, timeline: timeline, in: &context)
		case .foreignObject(let data):
			render(viewport: data.viewport, inheritedOpacity: opacity, timeline: timeline, in: &context)
		case .use(let data):
			render(use: data, inheritedOpacity: opacity, timeline: timeline, in: &context)
		case .text(let data):
			render(text: data, inheritedOpacity: opacity, in: &context)
		case .image(let data):
			render(image: data, inheritedOpacity: opacity, in: &context)
		}
	}

	private func render(image data: SVGImageData, inheritedOpacity: Double, in context: inout GraphicsContext) {
		let attributes = data.attributes
		let viewport = Rect(x: data.x, y: data.y, width: data.width, height: data.height)
		guard attributes.canRender, data.width > 0, data.height > 0 else { return }
		let bitmap: SVGEmbeddedImage
		if let embedded = SVGEmbeddedImage(data.href) {
			bitmap = embedded
		} else if data.href.hasPrefix("#"), !data.href.dropFirst().isEmpty,
				  data.preserveAspectRatio.align != .none, let missing = SVGEmbeddedImage.missingLocalImage {
			// Chromium fits the local fallback into the image viewport.
			// For non-uniform scaling the failed resource has no natural size.
			bitmap = missing
		} else {
			return
		}
		var layer = context
		layer.concatenate(attributes.transform.cgAffineTransform)
		layer.opacity *= attributes.opacity * inheritedOpacity
		if !attributes.overflowVisible { layer.clip(to: SwiftUI.Path(viewport.cgRect)) }
		applyClip(attributes: attributes, bounds: viewport, in: &layer)
		drawMasked(attributes: attributes, bounds: viewport, in: &layer) { masked in
			bitmap.draw(in: masked, viewport: viewport, aspect: data.preserveAspectRatio, hint: attributes.imageRendering)
		}
	}

	private func render(children: [SVGElement], attributes: SVGPaintAttributes, inheritedOpacity: Double, timeline: SVGAnimationTimeline?, in context: inout GraphicsContext) {
		guard attributes.canRenderChildren else { return }
		// Visibility is inherited and may be overridden on a descendant.
		// Opacity, by contrast, applies once to the composited group.
		var group = context
		group.opacity *= inheritedOpacity * attributes.opacity
		group.drawLayer { layer in
			layer.concatenate(attributes.transform.cgAffineTransform)
			let childBounds = attributes.clipPath == .none && attributes.maskID == nil
				? nil : bounds(for: children, timeline: timeline)
			applyClip(attributes: attributes, bounds: childBounds, in: &layer)
			drawMasked(attributes: attributes, bounds: childBounds, in: &layer) { maskedLayer in
				renderSiblings(children, timeline: timeline, in: &maskedLayer)
			}
		}
	}

	private func render(viewport data: SVGViewportData, inheritedOpacity: Double, timeline: SVGAnimationTimeline?, in context: inout GraphicsContext) {
		guard data.attributes.canRenderChildren, data.width > 0, data.height > 0 else { return }
		var group = context
		group.opacity *= inheritedOpacity * data.attributes.opacity
		group.drawLayer { layer in
			layer.concatenate(data.attributes.transform.cgAffineTransform)
			let viewportBounds = data.viewportBounds
			var nested = self
			if let viewport = data.visibleViewport {
				guard !viewport.isEmpty else { return }
				nested.clipViewport(viewport, in: &layer)
				guard !nested.canvasViewport.isEmpty else { return }
			}
			applyClip(attributes: data.attributes, bounds: viewportBounds, in: &layer)
			layer.concatenate(data.contentPlacement.cgAffineTransform)
			drawMasked(attributes: data.attributes, bounds: viewportBounds, in: &layer) { maskedLayer in
				nested.renderSiblings(data.children, timeline: timeline, in: &maskedLayer)
			}
		}
	}

	private func render(use data: SVGUseData, inheritedOpacity: Double, timeline: SVGAnimationTimeline?, in context: inout GraphicsContext) {
		guard data.attributes.canRender else { return }
		let referenceID = data.href.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
		guard let renderer = followingUse(referenceID) else { return }
		let elements = document.defs.reusableElements[referenceID]
		let symbol = elements == nil ? document.defs.symbols[referenceID] : nil
		guard let children = elements ?? symbol?.children else { return }
		// A referenced group is one composited instance. Applying its
		// opacity to each child allows earlier siblings to bleed through.
		var instance = context
		instance.opacity *= inheritedOpacity * data.attributes.opacity * (symbol?.attributes.opacity ?? 1)
		instance.drawLayer { layer in
			layer.concatenate(data.attributes.transform.translatedBy(x: data.x, y: data.y).cgAffineTransform)
			// The graphics context already includes the use transform.
			let useBounds = data.attributes.clipPath == .none && data.attributes.maskID == nil
				? nil : renderer.referencedBounds(referenceID, use: data, timeline: timeline)
			applyClip(attributes: data.attributes, bounds: useBounds, in: &layer)
			drawMasked(attributes: data.attributes, bounds: useBounds, in: &layer) { maskedLayer in
				var nested = renderer
				if let symbol {
					let viewport = symbol.viewport(for: data)
					guard symbol.attributes.canRenderChildren, viewport.width > 0, viewport.height > 0 else { return }
					if !symbol.attributes.overflowVisible {
						nested.clipViewport(viewport.cgRect, in: &maskedLayer)
						guard !nested.canvasViewport.isEmpty else { return }
					}
					maskedLayer.concatenate(symbol.placement(for: data).cgAffineTransform)
				}
				nested.renderSiblings(children, timeline: timeline, in: &maskedLayer)
			}
		}
	}

	private func render(path model: Path, sourcePath: SVGPathData? = nil, oval: Bool = false, attributes source: SVGPaintAttributes, inheritedOpacity: Double, backdrop: SVGRectData?, forceStroke: Bool, timeline: SVGAnimationTimeline?, in context: inout GraphicsContext) {
		guard source.canRender else { return }
		let attributes = contextualPaint(source, from: markerHost)
		var composited = context
		let combined = attributes.filterID == nil && (attributes.stroke != .none || attributes.markerStart != .none ||
			attributes.markerMid != .none || attributes.markerEnd != .none)
		let shapeOpacity = inheritedOpacity * attributes.opacity
		if combined { composited.opacity *= shapeOpacity }
		composited.drawLayer { layer in
			layer.concatenate(attributes.transform.cgAffineTransform)
			let cgPath = model.cgPath
			let crisp = attributes.shapeRendering == .crispEdges
			let deviceCoverage = !prefersNativePainting(for: attributes)
			let straight = deviceCoverage && !crisp && !oval && options.renderingMode == .original &&
				model.commands.count <= 8192 && model.commands.allSatisfy {
					switch $0 {
					case .rect, .move, .line, .close: true
					default: false
					}
				}
			let spans = crisp ? SVGDeviceCoverage.crisp(cgPath, model: model, oval: oval,
				rule: attributes.fillRule, viewport: canvasViewport, in: layer) : nil
			let pathBounds = cgPath.svgBounds
			let strokeWidth = options.strokeWidth ?? attributes.strokeWidth
			// A generic four-arc path is costly to rasterize every tick. Keep
			// the original traversal for visible strokes. A zero-width stroke
			// must not change the fill contour. Markers use the model below.
			let nativeOval = oval && !deviceCoverage && (!combined || strokeWidth == 0) && !pathBounds.cgRect.isEmpty
			let path = nativeOval ? SwiftUI.Path(ellipseIn: pathBounds.cgRect) : SwiftUI.Path(cgPath)
			applyClip(attributes: attributes, bounds: pathBounds, in: &layer)
			drawShapeLayer(model: model, oval: oval, path: cgPath, attributes: attributes, bounds: pathBounds, backdrop: backdrop,
				opacity: inheritedOpacity * attributes.opacity, forceStroke: forceStroke, in: &layer) { maskedLayer in
				let opacity = combined ? 1 : shapeOpacity
				if straight, combined, options.strokeColor == nil, options.fillColor == nil,
					SVGPathCoverage.drawPolyline(cgPath, attributes: attributes,
						strokeOnly: forceStroke || model.commands.count <= 2,
						width: options.strokeWidth ?? attributes.strokeWidth, opacity: opacity, viewport: canvasViewport, in: maskedLayer) { return }
				if straight, combined, attributes.filterID == nil, attributes.fill == .none || forceStroke,
					renderMarkedStroke(model, path: cgPath, attributes: attributes, opacity: opacity,
						timeline: timeline, in: maskedLayer) { return }
				for operation in attributes.paintOrder.resolvedOperations {
					switch operation {
					case .fill:
						if !forceStroke {
							if deviceCoverage, !crisp, options.renderingMode == .original, options.fillColor == nil,
								case .rect(let rect) = model.commands.first, model.commands.count == 1,
								let color = SVGRasterSurface.color(attributes.fill, current: attributes.color),
								SVGDeviceCoverage.rectangle(rect.cgRect, color: color,
									opacity: opacity * attributes.fillOpacity, in: maskedLayer) { continue }
							if deviceCoverage, !crisp, options.renderingMode == .original, options.fillColor == nil,
								SVGDeviceCoverage.rounded(model, oval: oval, bounds: pathBounds, attributes: attributes,
									opacity: opacity, viewport: canvasViewport, in: maskedLayer) { continue }
							if straight, options.fillColor == nil,
								let color = SVGRasterSurface.color(attributes.fill, current: attributes.color),
								SVGPathCoverage.draw(cgPath, rule: attributes.fillRule, color: color,
									opacity: opacity * attributes.fillOpacity, viewport: canvasViewport, in: maskedLayer) { continue }
							fill(path: spans ?? path, bounds: pathBounds, paint: attributes.fill, currentColor: attributes.color, opacity: opacity * attributes.fillOpacity, fillRule: attributes.fillRule,
								antialiased: !crisp || spans != nil, liveShading: !deviceCoverage, backdrop: !combined && attributes.transform == .identity &&
									attributes.filterID == nil && attributes.maskID == nil ? backdrop : nil, in: &maskedLayer)
						}
					case .stroke:
						let strokeOpacity = opacity * attributes.strokeOpacity
						if options.strokeColor == nil, options.renderingMode == .original, !attributes.nonScalingStroke,
							let gradient = SVGGradientPaint(attributes.stroke, bounds: pathBounds, defs: document.defs),
							let outline = attributes.outline(of: cgPath, width: strokeWidth, transform: maskedLayer.transform),
							gradient.draw(SwiftUI.Path(outline), opacity: strokeOpacity,
										  style: FillStyle(antialiased: !crisp), in: maskedLayer) { continue }
						if let shading = strokeShading(for: attributes, opacity: strokeOpacity, bounds: pathBounds), strokeWidth > 0 {
							if attributes.nonScalingStroke || attributes.shapeRendering == .crispEdges {
								guard let outline = attributes.outline(of: cgPath, width: strokeWidth, transform: maskedLayer.transform) else { continue }
								var output = maskedLayer
								if attributes.nonScalingStroke { output.transform = .identity }
								if options.renderingMode == .template && options.strokeColor == nil { output.opacity *= strokeOpacity }
								var box = CGRect.zero
								if !crisp, options.renderingMode == .original, options.strokeColor == nil,
									outline.isRect(&box), let color = SVGRasterSurface.color(attributes.stroke, current: attributes.color),
									SVGDeviceCoverage.rectangle(box, color: color, opacity: strokeOpacity, in: output) { continue }
								let edges = crisp ? SVGDeviceCoverage.crisp(outline,
									model: attributes.nonScalingStroke ? nil : model, oval: oval, stroke: attributes,
									width: strokeWidth, rule: .winding, viewport: canvasViewport, in: output) : nil
								output.fill(edges ?? SwiftUI.Path(outline), with: shading, style: FillStyle(antialiased: !crisp || edges != nil))
								continue
							}
							if deviceCoverage, options.renderingMode == .original, options.strokeColor == nil,
								let color = SVGRasterSurface.color(attributes.stroke, current: attributes.color),
								SVGStrokeContour.draw(model, arcPath: sourcePath?.devicePath, attributes: attributes, width: strokeWidth,
									color: color, opacity: strokeOpacity, viewport: canvasViewport, in: maskedLayer) { continue }
							if straight, options.strokeColor == nil,
								let color = SVGRasterSurface.color(attributes.stroke, current: attributes.color),
								let outline = attributes.outline(of: cgPath, width: strokeWidth, transform: maskedLayer.transform) {
								var box = CGRect.zero
								if outline.isRect(&box),
									SVGDeviceCoverage.rectangle(box, color: color, opacity: strokeOpacity,
										hairline: box.width > strokeWidth || box.height > strokeWidth, in: maskedLayer) { continue }
								if !cgPath.isRect(nil), SVGPathCoverage.draw(outline, rule: .winding, color: color, opacity: strokeOpacity, viewport: canvasViewport, in: maskedLayer) { continue }
							}
							let calibrated = attributes.calibrated(for: cgPath)
							let strokeStyle = StrokeStyle(
								lineWidth: CGFloat(strokeWidth),
								lineCap: attributes.strokeLineCap.cgLineCap,
								lineJoin: attributes.strokeLineJoin.cgLineJoin,
								miterLimit: CGFloat(attributes.strokeMiterLimit),
								dash: calibrated.strokeDashArray.map { CGFloat($0) },
								dashPhase: CGFloat(calibrated.strokeDashOffset)
							)
							if options.renderingMode == .template, options.strokeColor == nil, attributes.stroke.hasRenderablePaint {
								drawWithOpacity(strokeOpacity, in: &maskedLayer) { layer in
									layer.stroke(path, with: shading, style: strokeStyle)
								}
							} else {
								maskedLayer.stroke(path, with: shading, style: strokeStyle)
							}
						}
					case .markers:
						renderMarkers(for: sourcePath?.arcMarkerPath ?? model, attributes: attributes, inheritedOpacity: opacity, timeline: timeline, in: &maskedLayer)
					}
				}
			}
		}
	}

	private func drawShapeLayer(model: Path, oval: Bool, path: CGPath, attributes: SVGPaintAttributes, bounds: Rect, backdrop: SVGRectData?,
								opacity: Double, forceStroke: Bool, in context: inout GraphicsContext, draw: (inout GraphicsContext) -> Void) {
		drawMasked(attributes: attributes, bounds: bounds, in: &context) { layer in
			guard let id = attributes.filterID, let filter = document.defs.filters[id] else {
				draw(&layer)
				return
			}
			let original = options.renderingMode == .original && options.fillColor == nil &&
				options.strokeColor == nil && options.strokeWidth == nil
			guard filter.filterUnits == .objectBoundingBox, filter.primitiveUnits == .userSpaceOnUse,
				let region = filter.objectBoundingBoxRegion,
				filter.primitives.count == 1,
				case .gaussianBlur(let x, let y, .none) = filter.primitives.first,
				x.isFinite, y.isFinite, x >= 0, y >= 0, x > 0 || y > 0,
				filter.blurInput == nil || filter.blurInput == "SourceGraphic",
				!filter.hasCustomBlurSubregion,
				bounds.width > 0, bounds.height > 0
			else {
				if original, SVGFilterGraph.draw(filter, document: document, model: model, oval: oval, path: path,
					attributes: attributes, bounds: bounds.cgRect, backdrop: backdrop,
					forceStroke: forceStroke, opacity: opacity, viewport: canvasViewport, in: layer) { return }
				draw(&layer)
				return
			}

			let clip = CGRect(
				x: bounds.x + region.x * bounds.width,
				y: bounds.y + region.y * bounds.height,
				width: region.width * bounds.width,
				height: region.height * bounds.height
			)
			guard !clip.isEmpty, clip.minX.isFinite, clip.minY.isFinite,
				clip.maxX.isFinite, clip.maxY.isFinite else { return }

			// Filter one composited SourceGraphic. Canvas applies the current
			// transform and display scale to the user-space blur radius.
			var filtered = layer
			filtered.clip(to: SwiftUI.Path(clip))
			if original, SVGGaussianBlur.draw(model: model, path: path, attributes: attributes, opacity: opacity,
					forceStroke: forceStroke, region: clip, deviationX: x, deviationY: y,
					linear: filter.steps.first?.linearRGB ?? filter.linearRGB, backdrop: backdrop,
					viewport: canvasViewport, in: filtered) {
				return
			}
			guard x == y else {
				draw(&layer)
				return
			}
			filtered.addFilter(.blur(radius: x))
			filtered.drawLayer(content: draw)
		}
	}

	private func renderMarkers(for path: Path, attributes: SVGPaintAttributes, inheritedOpacity: Double, timeline: SVGAnimationTimeline?, in context: inout GraphicsContext) {
		guard attributes.markerStart != .none || attributes.markerMid != .none || attributes.markerEnd != .none else { return }
		for marker in markerPlacements(for: path, attributes: attributes) {
			render(marker: marker, host: attributes, inheritedOpacity: inheritedOpacity, timeline: timeline, in: &context)
		}
	}

	private func contextualPaint(_ source: SVGPaintAttributes, from host: SVGPaintAttributes?) -> SVGPaintAttributes {
		guard let host else { return source }
		func paint(_ value: SVGPaint) -> SVGPaint {
			let resolved: SVGPaint
			switch value {
			case .contextFill: resolved = host.fill
			case .contextStroke: resolved = host.stroke
			default: return value
			}
			return resolved == .currentColor ? .color(host.color) : resolved
		}
		var style = source
		style.stroke = paint(source.stroke)
		style.fill = paint(source.fill)
		return style
	}

	private func markerTransform(_ placement: SVGRenderMarkerPlacement) -> (bounds: CGRect, frame: CGAffineTransform, content: CGAffineTransform) {
		let markerBounds = Rect(x: 0, y: 0, width: placement.definition.markerWidth, height: placement.definition.markerHeight)
		let viewBoxTransform = placement.definition.viewBox.flatMap {
			placement.definition.preserveAspectRatio.viewBoxTransform(from: $0, to: markerBounds)
		} ?? .identity
		let referencePoint = Point(
			markerCoordinate(placement.definition.refX, basis: .horizontal, definition: placement.definition),
			markerCoordinate(placement.definition.refY, basis: .vertical, definition: placement.definition)
		).applying(viewBoxTransform)
		let unitScale = placement.definition.markerUnits == .strokeWidth ? max(0, placement.strokeWidth) : 1

		// Avoid tiny shear terms at the cardinal angles, particularly
		// the half-turn added by auto-start-reverse.
		let cosine = cos(placement.angle), sine = sin(placement.angle)
		let x = abs(cosine) < 1e-14 ? 0 : cosine
		let y = abs(sine) < 1e-14 ? 0 : sine
		let transform = CGAffineTransform(a: x, b: y, c: -y, d: x, tx: placement.point.x, ty: placement.point.y)
			.scaledBy(x: unitScale, y: unitScale)
			.translatedBy(x: -referencePoint.x, y: -referencePoint.y)
		return (markerBounds.cgRect, transform, viewBoxTransform.cgAffineTransform)
	}

	/// Composite simple flat markers with their stroke in one device surface.
	/// Nested resources, clipping and animation retain the general renderer.
	private func renderMarkedStroke(_ model: Path, path: CGPath, attributes: SVGPaintAttributes, opacity: Double,
									timeline: SVGAnimationTimeline?, in context: GraphicsContext) -> Bool {
		guard attributes.markerStart != .none || attributes.markerMid != .none || attributes.markerEnd != .none,
			options.strokeColor == nil, options.fillColor == nil, !attributes.nonScalingStroke,
			attributes.strokeOpacity == 1, attributes.paintOrder == .normal,
			let color = SVGRasterSurface.color(attributes.stroke, current: attributes.color),
			let outline = attributes.outline(of: path, width: options.strokeWidth ?? attributes.strokeWidth,
				transform: context.transform),
			let stroke = SVGPathCoverage.raster(outline, rule: .winding, color: color, viewport: canvasViewport, in: context) else { return false }
		var layers = [stroke]
		var budget = 2_097_152 - stroke.raster.width * stroke.raster.height
		guard let markers = flatMarkers(for: model, attributes: attributes, timeline: timeline) else { return false }
		for marker in markers {
			guard marker.clip == nil, let path = marker.element.geometryPath?.cgPath else { return false }
			var drawing = context
			drawing.concatenate(marker.transform)
			guard let layer = SVGPathCoverage.raster(path, rule: marker.rule, color: marker.color,
													 viewport: canvasViewport, in: drawing) else { return false }
			budget -= layer.raster.width * layer.raster.height
			guard budget >= 0 else { return false }
			layers.append(layer)
		}
		return SVGPathCoverage.composite(layers, opacity: opacity, in: context)
	}

	struct FlatMarker {
		let element: SVGElement
		let color: Color
		let rule: FillRule
		let transform: CGAffineTransform
		let clip: CGPath?
	}

	func flatMarkers(for model: Path, attributes: SVGPaintAttributes, timeline: SVGAnimationTimeline?) -> [FlatMarker]? {
		guard model.commands.count <= 1024 else { return nil }
		var layers: [FlatMarker] = []
		for placement in markerPlacements(for: model, attributes: attributes) {
			let marker = placement.definition
			guard following(marker.id) != nil, marker.attributes.canRender, marker.attributes.opacity == 1,
				marker.markerWidth > 0, marker.markerHeight > 0 else { return nil }
			let map = markerTransform(placement)
			for element in marker.children {
				let child = timeline?.applying(to: element) ?? element
				guard child.geometryPath != nil, let source = child.attributes else { return nil }
				let style = contextualPaint(source, from: attributes)
				guard style.canRender, style.opacity == 1, style.fillOpacity == 1,
					style.stroke == .none, style.maskID == nil, style.filterID == nil, style.clipPath == .none,
					style.markerStart == .none, style.markerMid == .none, style.markerEnd == .none,
					style.shapeRendering != .crispEdges, layers.count < 64,
					let fill = SVGRasterSurface.color(style.fill, current: style.color) else { return nil }
				let local = style.transform.cgAffineTransform.concatenating(map.content)
				var frame = map.frame
				let clip = marker.attributes.overflowVisible ? nil : CGPath(rect: map.bounds, transform: &frame)
				layers.append(FlatMarker(element: child, color: fill, rule: style.fillRule,
										 transform: local.concatenating(map.frame), clip: clip))
			}
		}
		return layers
	}

	private func render(marker placement: SVGRenderMarkerPlacement, host: SVGPaintAttributes, inheritedOpacity: Double,
						timeline: SVGAnimationTimeline?, in context: inout GraphicsContext) {
		guard var renderer = following(placement.definition.id),
			  placement.definition.attributes.canRender, placement.definition.markerWidth > 0, placement.definition.markerHeight > 0 else { return }
		renderer.markerHost = host
		let map = markerTransform(placement)
		context.drawLayer { layer in
			layer.concatenate(map.frame)
			if !placement.definition.attributes.overflowVisible {
				let path = CGPath(rect: map.bounds, transform: nil)
				let clip = SVGDeviceCoverage.crisp(path, model: nil, oval: false, rule: .winding,
													 viewport: canvasViewport, in: layer)
				layer.clip(to: clip ?? SwiftUI.Path(map.bounds))
			}
			layer.concatenate(map.content)
			let opacity = inheritedOpacity * placement.definition.attributes.opacity
			for child in placement.definition.children {
				renderer.render(child, opacity: opacity, timeline: timeline, in: &layer)
			}
		}
	}

	private func markerCoordinate(_ value: String, basis: SVGLengthPercentageBasis, definition: SVGMarkerDef) -> Double {
		SVGLengthParser.parse(value, context: SVGLengthContext(
			fontSize: 16,
			rootFontSize: 16,
			viewportWidth: definition.markerWidth,
			viewportHeight: definition.markerHeight
		), percentageBasis: basis) ?? 0
	}

	private func markerPlacements(for path: Path, attributes: SVGPaintAttributes) -> [SVGRenderMarkerPlacement] {
		let subpaths = markerSubpaths(for: path)
		guard !subpaths.isEmpty else { return [] }
		var placements: [SVGRenderMarkerPlacement] = []
		func place(_ reference: SVGMarkerReference, at point: Point, from incoming: Point?, to outgoing: Point?,
				   isStart: Bool = false) {
			guard let marker = markerDefinition(for: reference) else { return }
			placements.append(SVGRenderMarkerPlacement(
				definition: marker, point: point,
				angle: markerAngle(for: marker.orient, incoming: incoming, outgoing: outgoing, isStart: isStart),
				strokeWidth: options.strokeWidth ?? attributes.strokeWidth
			))
		}
		// Start and end are properties of the whole path. Interior
		// movetos and the preceding endpoints both receive mid markers.
		for (i, subpath) in subpaths.enumerated() {
			guard let first = subpath.segments.first, let last = subpath.segments.last else { continue }
			place(i == 0 ? attributes.markerStart : attributes.markerMid, at: first.start,
				  from: subpath.closed ? last.endDirection : nil, to: first.startDirection, isStart: i == 0)
			for (before, after) in zip(subpath.segments, subpath.segments.dropFirst()) {
				place(attributes.markerMid, at: before.end, from: before.endDirection, to: after.startDirection)
			}
			place(i + 1 == subpaths.count ? attributes.markerEnd : attributes.markerMid, at: last.end,
				  from: last.endDirection, to: subpath.closed ? first.startDirection : nil)
		}
		return placements
	}

	private func markerDefinition(for reference: SVGMarkerReference) -> SVGMarkerDef? {
		switch reference {
		case .none:
			return nil
		case .url(let id):
			return document.defs.markers[id.trimmingCharacters(in: CharacterSet(charactersIn: "#"))]
		}
	}

	private func markerAngle(for orient: SVGMarkerOrient, incoming: Point?, outgoing: Point?, isStart: Bool) -> Double {
		if case .angle(let angle) = orient { return angle }
		func degrees(_ direction: Point) -> Double {
			atan2(direction.y, direction.x) * 180 / .pi
		}
		let angle: Double
		switch (incoming, outgoing) {
		case (.some(let before), .some(let after)):
			var a = degrees(before)
			let b = degrees(after)
			// Average across the shorter arc. Exactly opposed segments
			// have two bisectors, so keep the lower endpoint exclusive.
			let difference = a - b
			if difference > 180 || difference <= -180 { a += 360 }
			angle = (a + b) / 2
		case (.some(let before), .none):
			angle = degrees(before)
		case (.none, .some(let after)):
			angle = degrees(after)
		case (.none, .none):
			angle = 0
		}
		let reverse = isStart && orient == .autoStartReverse
		return (Double(Float(angle)) + (reverse ? 180 : 0)) * .pi / 180
	}

	private func markerSubpaths(for path: Path) -> [SVGRenderMarkerSubpath] {
		var subpaths: [SVGRenderMarkerSubpath] = []
		var segments: [SVGRenderPathSegment] = []
		var currentPoint: Point?
		var subpathStart: Point?

		func finishSubpath(closed: Bool = false) {
			if !segments.isEmpty {
				subpaths.append(SVGRenderMarkerSubpath(segments: segments, closed: closed))
				segments = []
			}
		}

		func appendSegment(to end: Point, startDirection: Point, endDirection: Point) {
			guard let start = currentPoint else {
				currentPoint = end
				return
			}
			segments.append(SVGRenderPathSegment(start: start, end: end, startDirection: startDirection, endDirection: endDirection))
			currentPoint = end
		}

		for command in path.commands {
			switch command {
			case .move(let point):
				finishSubpath()
				currentPoint = point
				subpathStart = point
			case .line(let point):
				let direction = point - (currentPoint ?? point)
				appendSegment(to: point, startDirection: direction, endDirection: direction)
			case .cubic(let point, let control1, let control2):
				let start = currentPoint ?? control1
				let chord = point - start
				let first = nonzeroDirection(control1 - start, fallback: nonzeroDirection(control2 - start, fallback: chord))
				let last = nonzeroDirection(point - control2, fallback: nonzeroDirection(point - control1, fallback: chord))
				appendSegment(to: point, startDirection: first, endDirection: last)
			case .quad(let point, let control):
				let start = currentPoint ?? control
				appendSegment(to: point, startDirection: nonzeroDirection(control - start, fallback: point - start), endDirection: nonzeroDirection(point - control, fallback: point - start))
			case .arc(let center, let radius, let startAngle, let endAngle, let clockwise):
				let start = Point(center.x + cos(startAngle) * radius, center.y + sin(startAngle) * radius)
				if currentPoint == nil {
					currentPoint = start
					subpathStart = start
				}
				let end = Point(center.x + cos(endAngle) * radius, center.y + sin(endAngle) * radius)
				appendSegment(to: end, startDirection: arcDirection(radiusX: radius, radiusY: radius, angle: startAngle, clockwise: clockwise), endDirection: arcDirection(radiusX: radius, radiusY: radius, angle: endAngle, clockwise: clockwise))
			case .ellipticalArc(let center, let radiusX, let radiusY, let startAngle, let endAngle, let clockwise):
				let start = Point(center.x + cos(startAngle) * radiusX, center.y + sin(startAngle) * radiusY)
				if currentPoint == nil {
					currentPoint = start
					subpathStart = start
				}
				let end = Point(center.x + cos(endAngle) * radiusX, center.y + sin(endAngle) * radiusY)
				appendSegment(to: end, startDirection: arcDirection(radiusX: radiusX, radiusY: radiusY, angle: startAngle, clockwise: clockwise), endDirection: arcDirection(radiusX: radiusX, radiusY: radiusY, angle: endAngle, clockwise: clockwise))
			case .close:
				if let subpathStart, let currentPoint {
					let direction = nonzeroDirection(subpathStart - currentPoint,
													 fallback: segments.first?.startDirection ?? .zero)
					appendSegment(to: subpathStart, startDirection: direction, endDirection: direction)
					finishSubpath(closed: true)
				}
			case .rect(let rect):
				appendRectMarkerSegments(rect)
			case .ellipse(let rect):
				appendEllipseMarkerSegments(rect)
			case .roundedRect(let rect, _, _):
				appendRectMarkerSegments(rect)
			}
		}
		finishSubpath()
		return subpaths

		func appendRectMarkerSegments(_ rect: Rect) {
			guard rect.width > 0, rect.height > 0 else { return }
			finishSubpath()
			let points = [rect.topLeft, rect.topRight, rect.bottomRight, rect.bottomLeft]
			currentPoint = points[0]
			subpathStart = points[0]
			for point in points.dropFirst() {
				let direction = point - (currentPoint ?? point)
				appendSegment(to: point, startDirection: direction, endDirection: direction)
			}
			if let subpathStart, let currentPoint {
				let direction = subpathStart - currentPoint
				appendSegment(to: subpathStart, startDirection: direction, endDirection: direction)
			}
			finishSubpath(closed: true)
			currentPoint = nil
			subpathStart = nil
		}

		func appendEllipseMarkerSegments(_ rect: Rect) {
			guard rect.width > 0, rect.height > 0 else { return }
			finishSubpath()
			let center = rect.center
			let radiusX = rect.width / 2
			let radiusY = rect.height / 2
			let angles: [Double] = [0, .pi / 2, .pi, .pi * 3 / 2, .pi * 2]
			currentPoint = Point(center.x + radiusX, center.y)
			subpathStart = currentPoint
			for index in 1..<angles.count {
				let angle = angles[index]
				let previousAngle = angles[index - 1]
				let end = Point(center.x + cos(angle) * radiusX, center.y + sin(angle) * radiusY)
				appendSegment(to: end, startDirection: arcDirection(radiusX: radiusX, radiusY: radiusY, angle: previousAngle, clockwise: true), endDirection: arcDirection(radiusX: radiusX, radiusY: radiusY, angle: angle, clockwise: true))
			}
			finishSubpath(closed: true)
			currentPoint = nil
			subpathStart = nil
		}
	}

	private func nonzeroDirection(_ direction: Point, fallback: Point) -> Point {
		direction.length > 0.000001 ? direction : fallback
	}

	private func arcDirection(radiusX: Double, radiusY: Double, angle: Double, clockwise: Bool) -> Point {
		let direction = Point(-sin(angle) * radiusX, cos(angle) * radiusY)
		return clockwise ? direction : Point(-direction.x, -direction.y)
	}

	private func render(text data: SVGTextData, inheritedOpacity: Double, in context: inout GraphicsContext) {
		guard data.attributes.canRender else { return }
		let layout = SVGTextLayout(data, document: document)
		guard !layout.bounds.isEmpty else { return }
		var output = context
		output.opacity *= inheritedOpacity * data.attributes.opacity
		output.drawLayer { layer in
			layer.concatenate(data.attributes.transform.cgAffineTransform)
			let textBounds = layout.bounds.modelRect
			applyClip(attributes: data.attributes, bounds: textBounds, in: &layer)
			drawMasked(attributes: data.attributes, bounds: textBounds, in: &layer) { masked in
				for run in layout.runs {
					let attrs = run.attributes
					let bounds = run.bounds.modelRect
					let alpha = run.opacity * attrs.fillOpacity
					let color = SVGRasterSurface.color(attrs.fill, current: attrs.color)
					if attrs.stroke.hasRenderablePaint, options.renderingMode == .original,
					   options.fillColor == nil, options.strokeColor == nil, options.strokeWidth == nil,
					   let color, SVGGlyphRaster.draw(run, color: color, opacity: attrs.fillOpacity,
													 in: masked, includeStroke: true) { continue }
					var outline: CGPath?
					func glyphs() -> CGPath {
						if let outline { return outline }
						let path = run.outline()
						outline = path
						return path
					}
					for operation in attrs.paintOrder.resolvedOperations {
						switch operation {
						case .fill where attrs.fill.hasRenderablePaint || !run.decorations.isEmpty:
							let painted = options.renderingMode == .original && options.fillColor == nil &&
								color.map { SVGGlyphRaster.draw(run, color: $0, opacity: attrs.fillOpacity, in: masked) } == true
							if !painted {
								fill(path: SwiftUI.Path(glyphs()), bounds: bounds, paint: attrs.fill,
									 currentColor: attrs.color, opacity: alpha, fillRule: .winding, in: &masked)
								for glyph in run.glyphs where CTFontGetSymbolicTraits(glyph.font).contains(.traitColorGlyphs) {
									masked.withCGContext { cg in
										cg.saveGState()
										cg.concatenate(glyph.matrix)
										cg.setAlpha(alpha)
										var id = glyph.id, origin = CGPoint.zero
										CTFontDrawGlyphs(glyph.font, &id, &origin, 1, cg)
										cg.restoreGState()
									}
								}
							}
							if !painted {
								for line in run.decorations {
									var matrix = line.transform
									let path = CGPath(rect: line.rect, transform: &matrix)
									fill(path: SwiftUI.Path(path), bounds: bounds, paint: line.style.fill,
										 currentColor: line.style.color, opacity: run.opacity * line.style.opacity,
										 fillRule: .winding, in: &masked)
								}
							}
						case .stroke where attrs.stroke.hasRenderablePaint:
							let width = options.strokeWidth ?? attrs.strokeWidth
							if let paint = strokeShading(for: attrs, opacity: run.opacity * attrs.strokeOpacity, bounds: bounds),
								let edges = attrs.outline(of: glyphs(), width: width, transform: masked.transform) {
								var stroke = masked
								if attrs.nonScalingStroke { stroke.transform = .identity }
								stroke.fill(SwiftUI.Path(edges), with: paint)
							}
						default: break
						}
					}
				}
			}
		}
	}

	private func drawMasked(attributes: SVGPaintAttributes, bounds: Rect?, in context: inout GraphicsContext, draw: (inout GraphicsContext) -> Void) {
		guard let maskID = attributes.maskID else {
			draw(&context)
			return
		}
		let referenceID = maskID.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
		guard let definition = document.defs.masks[referenceID], let region = maskRegion(for: definition, bounds: bounds) else {
			draw(&context)
			return
		}

		guard let renderer = following(referenceID) else { return }
		context.drawLayer { maskedLayer in
			maskedLayer.clipToLayer { maskLayer in
				if !definition.usesAlpha { maskLayer.addFilter(.luminanceToAlpha) }
				maskLayer.drawLayer { sourceLayer in
					sourceLayer.clip(to: SwiftUI.Path(Path(commands: [.rect(region)]).cgPath))
					if definition.maskContentUnits == .objectBoundingBox {
						guard let bounds, bounds.width > 0, bounds.height > 0 else { return }
						sourceLayer.concatenate(Transform.identity.translatedBy(x: bounds.x, y: bounds.y).scaledBy(x: bounds.width, y: bounds.height).cgAffineTransform)
					}
					for child in definition.children {
						renderer.render(child, opacity: 1, timeline: animationTimeline, in: &sourceLayer)
					}
				}
			}
			draw(&maskedLayer)
		}
	}

	func maskRegion(for definition: SVGMaskDef, bounds: Rect?) -> Rect? {
		let region: Rect
		switch definition.maskUnits {
		case .userSpaceOnUse:
			region = Rect(x: definition.x, y: definition.y, width: definition.width, height: definition.height)
		case .objectBoundingBox:
			guard let bounds, bounds.width > 0, bounds.height > 0 else { return nil }
			region = Rect(
				x: bounds.x + definition.x * bounds.width,
				y: bounds.y + definition.y * bounds.height,
				width: definition.width * bounds.width,
				height: definition.height * bounds.height
			)
		}
		guard region.width > 0, region.height > 0 else { return nil }
		return region
	}

	private func applyClip(attributes: SVGPaintAttributes, bounds: Rect?, in context: inout GraphicsContext) {
		if case .url(let id) = attributes.clipPath,
			let definition = document.defs.clipPathDefinitions[id.trimmingCharacters(in: CharacterSet(charactersIn: "#"))],
			definition.children.count == 1, let element = definition.children.first,
			let style = element.attributes, style.canContributeToClip, style.visibility == .visible,
			style.clipPath == .none, style.shapeRendering != .crispEdges,
			let geometry = SVGRoundedCoverage.Geometry(element),
			let mapping = clipTransform(definition, bounds: bounds) {
			let local = mapping.concatenating(style.transform).cgAffineTransform
			if let surface = SVGRasterSurface(region: geometry.bounds.applying(local), in: context),
				geometry.paint(on: surface, color: .black, local: local,
							   clip: context.clipBoundingRect.applying(surface.transform)) {
				context.clipToLayer { mask in
					_ = surface.draw(in: mask, opacity: 1)
				}
				return
			}
		}
		guard let clip = clipPath(from: attributes.clipPath, bounds: bounds) else { return }
		context.clip(to: SwiftUI.Path(clip.path), style: FillStyle(eoFill: clip.fillRule == .evenOdd))
	}

	func clipPath(from value: SVGClipPathValue, bounds: Rect?) -> SVGRenderClipPath? {
		switch value {
		case .none, .basicShape:
			return nil
		case .url(let id):
			let referenceID = id.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
			guard let definition = document.defs.clipPathDefinitions[referenceID] else { return nil }
			return clipPath(from: definition, bounds: bounds)
		case .geometryBox(let box):
			return clipPath(from: box, bounds: bounds)
		}
	}

	func clipTransform(_ definition: SVGClipPathDef, bounds: Rect?) -> Transform? {
		switch definition.units {
		case .userSpaceOnUse: return .identity
		case .objectBoundingBox:
			guard let bounds, bounds.width > 0, bounds.height > 0 else { return nil }
			return Transform.identity.translatedBy(x: bounds.x, y: bounds.y).scaledBy(x: bounds.width, y: bounds.height)
		}
	}

	private func clipPath(from definition: SVGClipPathDef, bounds: Rect?) -> SVGRenderClipPath? {
		guard let rootTransform = clipTransform(definition, bounds: bounds) else { return nil }
		let path = CGMutablePath()
		let fillRule = appendClipPathElements(definition.children, transform: rootTransform, to: path)
		guard !path.isEmpty else { return nil }
		return SVGRenderClipPath(path: path, fillRule: fillRule)
	}

	private func clipPath(from box: SVGGeometryBox, bounds: Rect?) -> SVGRenderClipPath? {
		let rect: Rect?
		switch box {
		case .viewBox:
			rect = document.viewBox
		case .contentBox, .paddingBox, .borderBox, .marginBox, .fillBox, .strokeBox:
			rect = bounds
		}
		guard let rect, rect.width > 0, rect.height > 0 else { return nil }
		return SVGRenderClipPath(path: Path(commands: [.rect(rect)]).cgPath, fillRule: .winding)
	}

	@discardableResult
	private func appendClipPathElements(_ elements: [SVGElement], transform: Transform, to path: CGMutablePath) -> FillRule {
		var fillRule = FillRule.winding
		for element in elements {
			let elementFillRule = appendClipPathElement(element, transform: transform, to: path)
			if elementFillRule == .evenOdd {
				fillRule = .evenOdd
			}
		}
		return fillRule
	}

	@discardableResult
	private func appendClipPathElement(_ element: SVGElement, transform: Transform, to path: CGMutablePath) -> FillRule {
		let element = animationTimeline?.applying(to: element) ?? element
		switch element {
		case .path(let data):
			appendClipPath(data.path.cgPath, attributes: data.attributes, transform: transform, to: path)
			return data.attributes.clipRule
		case .rect(let data):
			appendClipPath(data.path.cgPath, attributes: data.attributes, transform: transform, to: path)
			return data.attributes.clipRule
		case .circle(let data):
			appendClipPath(data.path.cgPath, attributes: data.attributes, transform: transform, to: path)
			return data.attributes.clipRule
		case .ellipse(let data):
			appendClipPath(data.path.cgPath, attributes: data.attributes, transform: transform, to: path)
			return data.attributes.clipRule
		case .line(let data):
			appendClipPath(data.path.cgPath, attributes: data.attributes, transform: transform, to: path)
			return data.attributes.clipRule
		case .polygon(let data):
			appendClipPath(data.path.cgPath, attributes: data.attributes, transform: transform, to: path)
			return data.attributes.clipRule
		case .polyline(let data):
			appendClipPath(data.path.cgPath, attributes: data.attributes, transform: transform, to: path)
			return data.attributes.clipRule
		case .group(let data):
			guard data.attributes.canContributeToClip else { return .winding }
			return appendClipPathElements(data.children, transform: transform.concatenating(data.attributes.transform), to: path)
		case .switch(let data):
			guard data.attributes.canContributeToClip else { return .winding }
			return appendClipPathElements(data.children, transform: transform.concatenating(data.attributes.transform), to: path)
		case .link(let data):
			guard data.attributes.canContributeToClip else { return .winding }
			return appendClipPathElements(data.children, transform: transform.concatenating(data.attributes.transform), to: path)
		case .svg(let data):
			guard data.attributes.canContributeToClip else { return .winding }
			let viewportTransform = data.attributes.transform.concatenating(data.contentPlacement)
			return appendClipPathElements(data.children, transform: transform.concatenating(viewportTransform), to: path)
		case .unknown(let data):
			guard data.attributes.canContributeToClip else { return .winding }
			return appendClipPathElements(data.children, transform: transform.concatenating(data.attributes.transform), to: path)
		case .foreignObject:
			return .winding
		case .use(let data):
			return appendUseClipPath(data, transform: transform, to: path)
		case .image, .text:
			return .winding
		}
	}

	private func appendClipPath(_ cgPath: CGPath, attributes: SVGPaintAttributes, transform: Transform, to path: CGMutablePath) {
		guard attributes.canContributeToClip else { return }
		path.addPath(cgPath, transform: transform.concatenating(attributes.transform).cgAffineTransform)
	}

	private func appendUseClipPath(_ data: SVGUseData, transform: Transform, to path: CGMutablePath) -> FillRule {
		guard data.attributes.canContributeToClip else { return .winding }
		let referenceID = data.href.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
		guard let renderer = followingUse(referenceID) else { return .winding }
		let useTransform = transform.concatenating(data.attributes.transform.translatedBy(x: data.x, y: data.y))
		if let elements = document.defs.reusableElements[referenceID] {
			return renderer.appendClipPathElements(elements, transform: useTransform, to: path)
		}
		if let symbol = document.defs.symbols[referenceID] {
			let symbolTransform = symbol.placement(for: data)
			return renderer.appendClipPathElements(symbol.children, transform: useTransform.concatenating(symbolTransform), to: path)
		}
		return .winding
	}

	private func fill(path: SwiftUI.Path, bounds: Rect, paint: SVGPaint, currentColor: Color, opacity: Double, fillRule: FillRule,
					  antialiased: Bool = true, liveShading: Bool = false, backdrop: SVGRectData? = nil, in context: inout GraphicsContext) {
		if let fillColor = options.fillColor, paint.hasRenderablePaint {
			context.fill(path, with: .color(fillColor.opacity(opacity)), style: FillStyle(eoFill: fillRule == .evenOdd, antialiased: antialiased))
		} else if options.renderingMode == .template, paint.hasRenderablePaint {
			drawWithOpacity(opacity, in: &context) { layer in
				layer.fill(path, with: .foreground, style: FillStyle(eoFill: fillRule == .evenOdd, antialiased: antialiased))
			}
		} else if let id = paintServerID(from: paint), let pattern = document.defs.patterns[id] {
			fill(path: path, bounds: bounds, pattern: pattern, opacity: opacity, fillRule: fillRule, in: &context)
		} else if liveShading,
			let id = paintServerID(from: paint), let gradient = document.defs.linearGradients[id],
			gradient.supportsLiveShading, bounds.width > 0, bounds.height > 0,
			let shading = linearGradientShading(gradient, opacity: opacity, bounds: bounds) {
			// Native Canvas shading avoids materializing a gradient bitmap per tick.
			// Keep its gradient in local coordinates and transform both together.
			context.fill(path, with: shading, style: FillStyle(eoFill: fillRule == .evenOdd, antialiased: antialiased))
		} else if let gradient = SVGGradientPaint(paint, bounds: bounds, defs: document.defs),
			gradient.draw(path, opacity: opacity, style: FillStyle(eoFill: fillRule == .evenOdd, antialiased: antialiased),
				backdrop: backdrop, in: context) {
			return
		} else if let shading = shading(from: paint, currentColor: currentColor, opacity: opacity, bounds: bounds) {
			context.fill(path, with: shading, style: FillStyle(eoFill: fillRule == .evenOdd, antialiased: antialiased))
		}
	}

	private func strokeShading(for attributes: SVGPaintAttributes, opacity: Double, bounds: Rect) -> GraphicsContext.Shading? {
		if let strokeColor = options.strokeColor, attributes.stroke.hasRenderablePaint {
			return .color(strokeColor.opacity(opacity))
		}
		if options.renderingMode == .template, attributes.stroke.hasRenderablePaint {
			return .foreground
		}
		return shading(from: attributes.stroke, currentColor: attributes.color, opacity: opacity, bounds: bounds)
	}

	private func drawWithOpacity(_ opacity: Double, in context: inout GraphicsContext, _ draw: (inout GraphicsContext) -> Void) {
		guard opacity < 0.999999 else {
			draw(&context)
			return
		}

		let originalOpacity = context.opacity
		context.opacity = originalOpacity * opacity
		draw(&context)
		context.opacity = originalOpacity
	}

	private func fill(path: SwiftUI.Path, bounds: Rect, pattern: SVGPatternDef, opacity: Double, fillRule: FillRule, in context: inout GraphicsContext) {
		let timeline = animationTimeline
		guard !activeReferences.contains(pattern.id), let tile = tileRect(for: pattern, bounds: bounds),
			let paint = SVGPatternPaint(pattern, bounds: bounds, tile: tile, timeline: timeline) else { return }
		let style = FillStyle(eoFill: fillRule == .evenOdd)
		let area = path.boundingRect.applying(paint.placement.inverted())
		// Prefer a few native vector rectangles over allocating a bitmap.
		let simple = paint.placement.b == 0 && paint.placement.c == 0 &&
			area.width / tile.width * (area.height / tile.height) <= 256 &&
			pattern.children.allSatisfy { if case .rect = $0 { return true } else { return false } }
		if !simple, options.renderingMode == .original, options.fillColor == nil,
			paint.draw(path, style: style, alpha: opacity, in: context) { return }

		let startX = floor((area.minX - tile.x) / tile.width), startY = floor((area.minY - tile.y) / tile.height)
		guard let columns = Int(exactly: ceil((area.maxX - tile.x) / tile.width) - startX),
			let rows = Int(exactly: ceil((area.maxY - tile.y) / tile.height) - startY),
			rows > 0, columns > 0, columns <= instanceBudget / rows,
			let renderer = following(pattern.id, copies: columns * rows) else { return }
		var output = context
		output.opacity *= opacity * paint.opacity
		output.drawLayer { layer in
			layer.clip(to: path, style: style)
			layer.concatenate(paint.placement)
			for column in 0..<columns {
				for row in 0..<rows {
					var copy = layer
					copy.translateBy(x: tile.x + (startX + Double(column)) * tile.width,
									 y: tile.y + (startY + Double(row)) * tile.height)
					copy.clip(to: SwiftUI.Path(CGRect(x: 0, y: 0, width: tile.width, height: tile.height)))
					copy.concatenate(paint.content)
					for child in pattern.children {
						renderer.render(child, opacity: 1, timeline: timeline, in: &copy)
					}
				}
			}
		}
	}

	private func tileRect(for pattern: SVGPatternDef, bounds: Rect) -> Rect? {
		switch pattern.patternUnits {
		case .userSpaceOnUse:
			Rect(x: pattern.x, y: pattern.y, width: pattern.width, height: pattern.height)
		case .objectBoundingBox:
			Rect(
				x: bounds.x + pattern.x * bounds.width,
				y: bounds.y + pattern.y * bounds.height,
				width: pattern.width * bounds.width,
				height: pattern.height * bounds.height
			)
		}
	}

	private func shading(from paint: SVGPaint, currentColor: Color, opacity: Double, bounds: Rect) -> GraphicsContext.Shading? {
		switch paint {
		case .none, .contextFill, .contextStroke:
			return nil
		case .color(let color):
			return .color(swiftUIColor(from: color, opacity: opacity))
		case .currentColor:
			return .color(swiftUIColor(from: currentColor, opacity: opacity))
		case .url(let id):
			return paintServerShading(id: id, opacity: opacity, bounds: bounds)
		case .urlWithFallback(let id, let fallback):
			return paintServerShading(id: id, opacity: opacity, bounds: bounds) ?? shading(from: fallback, currentColor: currentColor, opacity: opacity, bounds: bounds)
		}
	}

	private func paintServerShading(id: String, opacity: Double, bounds: Rect) -> GraphicsContext.Shading? {
		let referenceID = id.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
		if let gradient = document.defs.linearGradients[referenceID] {
			return linearGradientShading(gradient, opacity: opacity, bounds: bounds)
		}
		if let gradient = document.defs.radialGradients[referenceID] {
			return radialGradientShading(gradient, opacity: opacity, bounds: bounds)
		}
		return nil
	}

	private func linearGradientShading(_ gradient: SVGLinearGradientDef, opacity: Double, bounds: Rect) -> GraphicsContext.Shading? {
		let stops = gradientStops(gradient.stops, opacity: opacity, padEndpoints: gradient.spreadMethod != .pad)
		guard let firstStop = stops.first else { return nil }
		let start = gradientPoint(x: gradient.x1, y: gradient.y1, units: gradient.gradientUnits, bounds: bounds)
			.applying(gradient.gradientTransform)
		let end = gradientPoint(x: gradient.x2, y: gradient.y2, units: gradient.gradientUnits, bounds: bounds)
			.applying(gradient.gradientTransform)
		guard let spread = spreadStops(stops, method: gradient.spreadMethod, lowerBound: linearGradientLowerBound(start: start, end: end, bounds: bounds), upperBound: linearGradientUpperBound(start: start, end: end, bounds: bounds)) else {
			return .color(firstStop.color)
		}
		let vector = end - start
		let spreadStart = start + vector * spread.lowerBound
		let spreadEnd = start + vector * spread.upperBound
		return .linearGradient(
			Gradient(stops: spread.stops),
			startPoint: spreadStart.cgPoint,
			endPoint: spreadEnd.cgPoint
		)
	}

	private func radialGradientShading(_ gradient: SVGRadialGradientDef, opacity: Double, bounds: Rect) -> GraphicsContext.Shading? {
		let stops = gradientStops(gradient.stops, opacity: opacity, padEndpoints: gradient.spreadMethod != .pad)
		guard let firstStop = stops.first else { return nil }
		let center = gradientPoint(x: gradient.cx, y: gradient.cy, units: gradient.gradientUnits, bounds: bounds)
			.applying(gradient.gradientTransform)
		let radius = gradientRadius(gradient.r, units: gradient.gradientUnits, bounds: bounds)
		let startRadius = gradientRadius(gradient.fr, units: gradient.gradientUnits, bounds: bounds)
		let radiusDelta = radius - startRadius
		guard let spread = spreadStops(stops, method: gradient.spreadMethod, lowerBound: 0, upperBound: radialGradientUpperBound(center: center, startRadius: startRadius, radiusDelta: radiusDelta, bounds: bounds)) else {
			return .color(firstStop.color)
		}
		return .radialGradient(
			Gradient(stops: spread.stops),
			center: center.cgPoint,
			startRadius: CGFloat(max(0, startRadius + spread.lowerBound * radiusDelta)),
			endRadius: CGFloat(max(0, startRadius + spread.upperBound * radiusDelta))
		)
	}

	private func gradientStops(_ stops: [SVGGradientStop], opacity: Double, padEndpoints: Bool = false) -> [GradientPaintStop] {
		var paintStops = stops.map { stop in
			GradientPaintStop(color: swiftUIColor(from: stop.color, opacity: opacity * stop.opacity), offset: stop.offset)
		}.sorted { $0.offset < $1.offset }
		if padEndpoints, let first = paintStops.first, first.offset > 0 {
			paintStops.insert(GradientPaintStop(color: first.color, offset: 0), at: 0)
		}
		if padEndpoints, let last = paintStops.last, last.offset < 1 {
			paintStops.append(GradientPaintStop(color: last.color, offset: 1))
		}
		return paintStops
	}

	private func spreadStops(_ stops: [GradientPaintStop], method: SVGGradientSpreadMethod, lowerBound: Double?, upperBound: Double?) -> SpreadGradientStops? {
		guard let lowerBound, let upperBound, lowerBound.isFinite, upperBound.isFinite, upperBound > lowerBound else { return nil }
		switch method {
		case .pad:
			return SpreadGradientStops(lowerBound: 0, upperBound: 1, stops: stops.map(\.gradientStop))
		case .repeat, .reflect:
			let firstCycle = floor(lowerBound)
			let lastCycle = ceil(upperBound)
			guard let cycleCount = Int(exactly: lastCycle - firstCycle),
				cycleCount > 0, cycleCount <= 512 else { return nil }
			let denominator = lastCycle - firstCycle
			let spreadStops = (0..<cycleCount).flatMap { cycleIndex in
				let cycle = firstCycle + Double(cycleIndex)
				let reflectedCycle = method == .reflect && cycle.truncatingRemainder(dividingBy: 2) != 0
				let cycleStops = reflectedCycle ? Array(stops.reversed()) : stops
				return cycleStops.map { stop in
					let offset = reflectedCycle ? 1 - stop.offset : stop.offset
					return Gradient.Stop(color: stop.color, location: (cycle + offset - firstCycle) / denominator)
				}
			}.sorted { $0.location < $1.location }
			return SpreadGradientStops(lowerBound: firstCycle, upperBound: lastCycle, stops: spreadStops)
		}
	}

	func gradientPoint(x: Double, y: Double, units: SVGGradientUnits, bounds: Rect) -> Point {
		switch units {
		case .userSpaceOnUse:
			Point(x, y)
		case .objectBoundingBox:
			Point(bounds.x + x * bounds.width, bounds.y + y * bounds.height)
		}
	}

	private func gradientRadius(_ radius: Double, units: SVGGradientUnits, bounds: Rect) -> Double {
		switch units {
		case .userSpaceOnUse:
			radius
		case .objectBoundingBox:
			radius * max(bounds.width, bounds.height)
		}
	}

	private func linearGradientLowerBound(start: Point, end: Point, bounds: Rect) -> Double? {
		linearGradientProjections(start: start, end: end, bounds: bounds)?.min()
	}

	private func linearGradientUpperBound(start: Point, end: Point, bounds: Rect) -> Double? {
		linearGradientProjections(start: start, end: end, bounds: bounds)?.max()
	}

	private func linearGradientProjections(start: Point, end: Point, bounds: Rect) -> [Double]? {
		let vector = end - start
		let lengthSquared = vector.x * vector.x + vector.y * vector.y
		guard lengthSquared > 0 else { return nil }
		return [bounds.topLeft, bounds.topRight, bounds.bottomRight, bounds.bottomLeft].map { point in
			let relative = point - start
			return (relative.x * vector.x + relative.y * vector.y) / lengthSquared
		}
	}

	private func radialGradientUpperBound(center: Point, startRadius: Double, radiusDelta: Double, bounds: Rect) -> Double? {
		guard radiusDelta > 0 else { return nil }
		return [bounds.topLeft, bounds.topRight, bounds.bottomRight, bounds.bottomLeft]
			.map { (max(0, $0.distance(to: center) - startRadius)) / radiusDelta }
			.max()
	}

	func paintServerID(from paint: SVGPaint) -> String? {
		switch paint {
		case .url(let id), .urlWithFallback(let id, _):
			return id.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
		case .none, .color, .currentColor, .contextFill, .contextStroke:
			return nil
		}
	}

	private func swiftUIColor(from paint: SVGPaint, currentColor: Color, opacity: Double) -> SwiftUI.Color? {
		switch paint {
		case .none, .url, .contextFill, .contextStroke:
			return nil
		case .color(let color):
			return SwiftUI.Color(red: color.red, green: color.green, blue: color.blue, opacity: color.alpha * opacity)
		case .currentColor:
			return SwiftUI.Color(red: currentColor.red, green: currentColor.green, blue: currentColor.blue, opacity: currentColor.alpha * opacity)
		case .urlWithFallback(_, let fallback):
			return swiftUIColor(from: fallback, currentColor: currentColor, opacity: opacity)
		}
	}

	private func swiftUIColor(from color: Color, opacity: Double) -> SwiftUI.Color {
		SwiftUI.Color(red: color.red, green: color.green, blue: color.blue, opacity: color.alpha * opacity)
	}

	func bounds(for elements: [SVGElement], timeline: SVGAnimationTimeline? = nil) -> Rect? {
		bounds(for: elements, transform: .identity, timeline: timeline)
	}

	private func bounds(for elements: [SVGElement], transform: Transform, timeline: SVGAnimationTimeline? = nil) -> Rect? {
		elements.reduce(nil) { partial, element in
			partial.union(bounds(for: element, transform: transform, timeline: timeline))
		}
	}

	private func bounds(for element: SVGElement, transform: Transform, timeline: SVGAnimationTimeline? = nil) -> Rect? {
		let element = timeline?.applying(to: element) ?? element
		switch element {
		case .path(let data):
			return bounds(for: data.path.cgPath, transform: transform.concatenating(data.attributes.transform))
		case .rect(let data):
			return bounds(for: data.path.cgPath, transform: transform.concatenating(data.attributes.transform))
		case .circle(let data):
			return bounds(for: data.path.cgPath, transform: transform.concatenating(data.attributes.transform))
		case .ellipse(let data):
			return bounds(for: data.path.cgPath, transform: transform.concatenating(data.attributes.transform))
		case .line(let data):
			return bounds(for: data.path.cgPath, transform: transform.concatenating(data.attributes.transform))
		case .polygon(let data):
			return bounds(for: data.path.cgPath, transform: transform.concatenating(data.attributes.transform))
		case .polyline(let data):
			return bounds(for: data.path.cgPath, transform: transform.concatenating(data.attributes.transform))
		case .group(let data):
			return bounds(for: data.children, transform: transform.concatenating(data.attributes.transform), timeline: timeline)
		case .switch(let data):
			return bounds(for: data.children, transform: transform.concatenating(data.attributes.transform), timeline: timeline)
		case .link(let data):
			return bounds(for: data.children, transform: transform.concatenating(data.attributes.transform), timeline: timeline)
		case .svg(let data):
			let viewport = Rect(x: data.x, y: data.y, width: data.width, height: data.height)
			return bounds(for: Path(commands: [.rect(viewport)]).cgPath, transform: transform.concatenating(data.attributes.transform))
		case .unknown(let data):
			return bounds(for: data.children, transform: transform.concatenating(data.attributes.transform), timeline: timeline)
		case .foreignObject(let data):
			let viewport = Rect(x: data.x, y: data.y, width: data.width, height: data.height)
			return bounds(for: Path(commands: [.rect(viewport)]).cgPath, transform: transform.concatenating(data.attributes.transform))
		case .use(let data):
			return bounds(for: data, transform: transform, timeline: timeline)
		case .image(let data):
			let imageBounds = Path(commands: [.rect(Rect(x: data.x, y: data.y, width: data.width, height: data.height))]).cgPath
			return bounds(for: imageBounds, transform: transform.concatenating(data.attributes.transform))
		case .text(let data):
			return bounds(for: data, transform: transform.concatenating(data.attributes.transform))
		}
	}

	func bounds(for data: SVGTextData, transform: Transform = .identity) -> Rect? {
		let bounds = SVGTextLayout(data, document: document).bounds.applying(transform.cgAffineTransform)
		return bounds.isEmpty ? nil : bounds.modelRect
	}

	private func bounds(for data: SVGUseData, transform: Transform, timeline: SVGAnimationTimeline?) -> Rect? {
		let id = data.href.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
		guard let renderer = followingUse(id) else { return nil }
		let placement = transform.concatenating(data.attributes.transform.translatedBy(x: data.x, y: data.y))
		return renderer.referencedBounds(id, use: data, transform: placement, timeline: timeline)
	}

	func referencedBounds(_ id: String, use data: SVGUseData, transform: Transform = .identity,
						  timeline: SVGAnimationTimeline?) -> Rect? {
		if let elements = document.defs.reusableElements[id] {
			return bounds(for: elements, transform: transform, timeline: timeline)
		}
		guard let symbol = document.defs.symbols[id] else { return nil }
		let mapping = symbol.placement(for: data)
		return bounds(for: symbol.children, transform: transform.concatenating(mapping), timeline: timeline)
	}

	private func bounds(for cgPath: CGPath, transform: Transform) -> Rect? {
		let bounds = cgPath.boundingBoxOfPath.applying(transform.cgAffineTransform)
		guard bounds.width > 0, bounds.height > 0 else { return nil }
		return Rect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height)
	}
}

/// A native SwiftUI gradient stop prepared from an SVG `<stop>` element.
private struct GradientPaintStop {
	var color: SwiftUI.Color
	var offset: Double

	var gradientStop: Gradient.Stop {
		Gradient.Stop(color: color, location: offset)
	}
}

/// A synthesized stop list and coordinate span for a spread gradient.
private struct SpreadGradientStops {
	var lowerBound: Double
	var upperBound: Double
	var stops: [Gradient.Stop]
}

/// A prepared native clipping path and the winding rule SwiftUI should use for it.
struct SVGRenderClipPath {
	var path: CGPath
	var fillRule: FillRule
}

/// A marker instance prepared for rendering at a path vertex.
private struct SVGRenderMarkerPlacement {
	var definition: SVGMarkerDef
	var point: Point
	var angle: Double
	var strokeWidth: Double
}

/// A marker-relevant subpath split into drawable path segments.
private struct SVGRenderMarkerSubpath {
	var segments: [SVGRenderPathSegment]
	var closed: Bool
}

/// A drawable path segment with endpoint tangent directions.
private struct SVGRenderPathSegment {
	var start: Point
	var end: Point
	var startDirection: Point
	var endDirection: Point
}

extension CGRect {
	var modelRect: Rect { Rect(x: minX, y: minY, width: width, height: height) }
}

private extension Rect {
	var aspectRatio: CGFloat? {
		guard width > 0, height > 0 else { return nil }
		return CGFloat(width / height)
	}

	func union(_ other: Rect?) -> Rect {
		guard let other else { return self }
		let minX = min(left, other.left)
		let minY = min(top, other.top)
		let maxX = max(right, other.right)
		let maxY = max(bottom, other.bottom)
		return Rect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
	}
}

private extension Point {
	var length: Double {
		hypot(x, y)
	}
}

private extension Optional where Wrapped == Rect {
	func union(_ other: Rect?) -> Rect? {
		switch (self, other) {
		case (.some(let lhs), .some(let rhs)):
			return lhs.union(rhs)
		case (.some(let lhs), .none):
			return lhs
		case (.none, .some(let rhs)):
			return rhs
		case (.none, .none):
			return nil
		}
	}
}

extension SVGPaintAttributes {
	var canRenderChildren: Bool {
		display != .none && opacity > 0
	}

	var canRender: Bool {
		canRenderChildren && visibility == .visible
	}

	var canContributeToClip: Bool {
		display != .none
	}
}

extension SVGLinearGradientDef {
	// Native shading agrees with SVG in this subset. In particular, a
	// diagonal object-bounding-box gradient needs an inverse projection.
	var supportsLiveShading: Bool {
		supportsAxialGradient && stops.allSatisfy { $0.opacity == 1 && $0.color.alpha == 1 }
	}

	var supportsAxialGradient: Bool {
		guard gradientTransform == .identity, spreadMethod == .pad,
			colorInterpolation != .linearRGB, (x1 == x2) != (y1 == y2),
			stops.count >= 2 else { return false }
		var previous = -1.0
		for stop in stops {
			guard (0...1).contains(stop.offset), stop.offset > previous else { return false }
			previous = stop.offset
		}
		return true
	}
}

extension CGPath {
	var svgBounds: Rect {
		let bounds = boundingBoxOfPath
		return Rect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height)
	}
}
