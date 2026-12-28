import Foundation

/// Common SVG presentation attributes for fill, stroke, markers, opacity, and transform.
public struct SVGPaintAttributes: Equatable, Sendable {
	public var color: Color
	public var fill: SVGPaint
	public var fillOpacity: Double
	public var fillRule: FillRule
	public var clipRule: FillRule
	public var stroke: SVGPaint
	public var strokeWidth: Double
	public var strokeLineCap: LineCap
	public var strokeLineJoin: LineJoin
	public var strokeMiterLimit: Double
	public var strokeDashArray: [Double]
	public var strokeDashOffset: Double
	public var strokeOpacity: Double
	public var paintOrder: SVGPaintOrder
	public var colorInterpolation: SVGColorInterpolation
	public var colorRendering: SVGColorRendering
	public var shapeRendering: SVGShapeRendering
	public var textRendering: SVGTextRendering
	public var imageRendering: SVGImageRendering
	public var opacity: Double
	public var transform: Transform
	public var visibility: SVGVisibility
	public var display: SVGDisplay
	public var clipPath: SVGClipPathValue
	public var clipPathID: String?
	public var filterID: String?
	public var maskID: String?
	public var vectorEffect: SVGVectorEffect
	public var markerStart: SVGMarkerReference
	public var markerMid: SVGMarkerReference
	public var markerEnd: SVGMarkerReference
	public var pointerEvents: SVGPointerEvents

	// Resolved layout properties used by both hit testing and rendering.
	var textStyle = SVGTextStyle()
	var overflowVisible = false
	var pathLength: Double?
	var cursor: String?
	var viewportClip: SVGViewportClip?

	var nonScalingStroke: Bool {
		if case .effects(let components, _) = vectorEffect { return components.contains(.nonScalingStroke) }
		return false
	}

	public init(
		color: Color = .black,
		fill: SVGPaint = .color(.black),
		fillOpacity: Double = 1,
		fillRule: FillRule = .winding,
		clipRule: FillRule = .winding,
		stroke: SVGPaint = .none,
		strokeWidth: Double = 1,
		strokeLineCap: LineCap = .butt,
		strokeLineJoin: LineJoin = .miter,
		strokeMiterLimit: Double = 4,
		strokeDashArray: [Double] = [],
		strokeDashOffset: Double = 0,
		strokeOpacity: Double = 1,
		paintOrder: SVGPaintOrder = .normal,
		colorInterpolation: SVGColorInterpolation = .sRGB,
		colorRendering: SVGColorRendering = .auto,
		shapeRendering: SVGShapeRendering = .auto,
		textRendering: SVGTextRendering = .auto,
		imageRendering: SVGImageRendering = .auto,
		opacity: Double = 1,
		transform: Transform = .identity,
		visibility: SVGVisibility = .visible,
		display: SVGDisplay = .inline,
		clipPath: SVGClipPathValue = .none,
		clipPathID: String? = nil,
		filterID: String? = nil,
		maskID: String? = nil,
		vectorEffect: SVGVectorEffect = .none,
		markerStart: SVGMarkerReference = .none,
		markerMid: SVGMarkerReference = .none,
		markerEnd: SVGMarkerReference = .none,
		pointerEvents: SVGPointerEvents = .visiblePainted
	) {
		self.color = color
		self.fill = fill
		self.fillOpacity = fillOpacity
		self.fillRule = fillRule
		self.clipRule = clipRule
		self.stroke = stroke
		self.strokeWidth = strokeWidth
		self.strokeLineCap = strokeLineCap
		self.strokeLineJoin = strokeLineJoin
		self.strokeMiterLimit = strokeMiterLimit
		self.strokeDashArray = strokeDashArray
		self.strokeDashOffset = strokeDashOffset
		self.strokeOpacity = strokeOpacity
		self.paintOrder = paintOrder
		self.colorInterpolation = colorInterpolation
		self.colorRendering = colorRendering
		self.shapeRendering = shapeRendering
		self.textRendering = textRendering
		self.imageRendering = imageRendering
		self.opacity = opacity
		self.transform = transform
		self.visibility = visibility
		self.display = display
		self.clipPath = clipPath
		self.clipPathID = clipPathID
		self.filterID = filterID
		self.maskID = maskID
		self.vectorEffect = vectorEffect
		self.markerStart = markerStart
		self.markerMid = markerMid
		self.markerEnd = markerEnd
		self.pointerEvents = pointerEvents
	}

	public static let defaults = SVGPaintAttributes()
}

/// SVG marker property value for no marker or a local `<marker>` reference.
public enum SVGMarkerReference: Equatable, Sendable, Hashable {
	case none
	case url(String)

	public var localMarkerID: String? {
		if case .url(let id) = self {
			return id
		}
		return nil
	}
}

/// SVG `clip-path` value for no clipping, URL references, basic shapes, or geometry boxes.
public enum SVGClipPathValue: Equatable, Sendable {
	case none
	case url(String)
	case basicShape(String, geometryBox: SVGGeometryBox?)
	case geometryBox(SVGGeometryBox)

	public var localClipPathID: String? {
		if case .url(let id) = self {
			return id
		}
		return nil
	}
}

/// Reference box used by SVG and CSS clipping geometry.
public enum SVGGeometryBox: String, Equatable, Sendable, Hashable {
	case contentBox = "content-box"
	case paddingBox = "padding-box"
	case borderBox = "border-box"
	case marginBox = "margin-box"
	case fillBox = "fill-box"
	case strokeBox = "stroke-box"
	case viewBox = "view-box"
}

/// SVG paint value for solid colors, inherited current color, none, or URL references.
public enum SVGPaint: Equatable, Sendable {
	case none
	case color(Color)
	case currentColor
	case url(String)
	indirect case urlWithFallback(String, SVGPaint)
	case contextFill
	case contextStroke
}

/// SVG `paint-order` value for arranging fill, stroke, and marker painting.
public enum SVGPaintOrder: Equatable, Sendable {
	case normal
	case specified([SVGPaintOperation])

	public var resolvedOperations: [SVGPaintOperation] {
		switch self {
		case .normal:
			SVGPaintOperation.normalOrder
		case .specified(let operations):
			operations + SVGPaintOperation.normalOrder.filter { !operations.contains($0) }
		}
	}
}

/// Individual SVG paint operation used by `SVGPaintOrder`.
public enum SVGPaintOperation: Equatable, Sendable, Hashable {
	case fill
	case stroke
	case markers

	static let normalOrder: [SVGPaintOperation] = [.fill, .stroke, .markers]
}

/// SVG `color-interpolation` value selecting the color space for interpolation.
public enum SVGColorInterpolation: Equatable, Sendable, Hashable {
	case auto
	case sRGB
	case linearRGB
}

/// SVG `color-rendering` hint for color interpolation and compositing quality.
public enum SVGColorRendering: Equatable, Sendable, Hashable {
	case auto
	case optimizeSpeed
	case optimizeQuality
}

/// SVG `shape-rendering` hint for vector shape speed and precision tradeoffs.
public enum SVGShapeRendering: Equatable, Sendable, Hashable {
	case auto
	case optimizeSpeed
	case crispEdges
	case geometricPrecision
}

/// SVG `text-rendering` hint for text speed, legibility, and precision tradeoffs.
public enum SVGTextRendering: Equatable, Sendable, Hashable {
	case auto
	case optimizeSpeed
	case optimizeLegibility
	case geometricPrecision
}

/// SVG `image-rendering` hint for raster image speed and quality tradeoffs.
public enum SVGImageRendering: Equatable, Sendable, Hashable {
	case auto
	case optimizeQuality
	case optimizeSpeed
}

/// SVG visibility property value.
public enum SVGVisibility: Sendable, Equatable, Hashable {
	case visible
	case hidden
	case collapse
}

/// SVG display property value.
public enum SVGDisplay: Sendable, Equatable, Hashable {
	case inline
	case none
}

/// SVG vector-effect property value that controls constrained transform behavior.
public enum SVGVectorEffect: Sendable, Equatable, Hashable {
	case none
	case effects([SVGVectorEffectComponent], coordinateSpace: SVGVectorEffectCoordinateSpace)
}

/// Individual vector-effect keyword other than none or coordinate space.
public enum SVGVectorEffectComponent: Sendable, Equatable, Hashable {
	case nonScalingStroke
	case nonScalingSize
	case nonRotation
	case fixedPosition
}

/// Host coordinate space used for vector-effect constrained transformations.
public enum SVGVectorEffectCoordinateSpace: Sendable, Equatable, Hashable {
	case viewport
	case screen
}

/// SVG `pointer-events` value used by hit-testing and interaction-capable renderers.
public enum SVGPointerEvents: Sendable, Equatable, Hashable {
	case boundingBox
	case visiblePainted
	case visibleFill
	case visibleStroke
	case visible
	case painted
	case fill
	case stroke
	case all
	case none
}

/// Per-element style override that renderers can apply after parsing.
public struct SVGOverride: Equatable, Sendable {
	public var fill: Color?
	public var stroke: Color?
	public var strokeWidth: Double?
	public var opacity: Double?
	public var fillOpacity: Double?
	public var strokeOpacity: Double?
	public var dashArray: [Double]?
	public var visibility: SVGVisibility?
	public var isHidden: Bool

	public init(
		fill: Color? = nil,
		stroke: Color? = nil,
		strokeWidth: Double? = nil,
		opacity: Double? = nil,
		fillOpacity: Double? = nil,
		strokeOpacity: Double? = nil,
		dashArray: [Double]? = nil,
		visibility: SVGVisibility? = nil,
		isHidden: Bool = false
	) {
		self.fill = fill
		self.stroke = stroke
		self.strokeWidth = strokeWidth
		self.opacity = opacity
		self.fillOpacity = fillOpacity
		self.strokeOpacity = strokeOpacity
		self.dashArray = dashArray
		self.visibility = visibility
		self.isHidden = isHidden
	}
}
