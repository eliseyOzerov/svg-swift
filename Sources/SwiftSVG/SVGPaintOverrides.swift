/// SVG elements whose own paint can be edited by generated controls.
public protocol SVGPaintTarget {}

extension SVGPathData: SVGPaintTarget {}
extension SVGRectData: SVGPaintTarget {}
extension SVGCircleData: SVGPaintTarget {}
extension SVGEllipseData: SVGPaintTarget {}
extension SVGLineData: SVGPaintTarget {}
extension SVGPolygonData: SVGPaintTarget {}
extension SVGPolylineData: SVGPaintTarget {}
extension SVGTextData: SVGPaintTarget {}

/// A typed reference to a named element. Generated properties supply the
/// element type and write edits back into their collection of overrides.
public struct SVGElementControls<Element>: Equatable, Sendable {
	fileprivate let id: String
	fileprivate var paint: Paint

	/// Matches the target, an ancestor, or the animation reporting this event.
	public func matches(_ event: SVGEvent) -> Bool {
		event.matches(id)
	}
}

public extension SVGElementControls where Element: SVGPaintTarget {
	/// A fill applied after animation sampling. Set to nil to reveal the SVG fill.
	var fill: SVGPaint? {
		get { paint.fill }
		set { paint.fill = newValue }
	}

	/// A stroke applied after animation sampling. Set to nil to reveal the SVG stroke.
	var stroke: SVGPaint? {
		get { paint.stroke }
		set { paint.stroke = newValue }
	}

	/// Stroke width in SVG user units. Nil restores the sampled width.
	var strokeWidth: Double? {
		get { paint.strokeWidth }
		set { paint.strokeWidth = newValue }
	}
}

fileprivate struct Paint: Equatable, Sendable {
	var fill: SVGPaint?
	var stroke: SVGPaint?
	var strokeWidth: Double?
}

/// Sparse, value-typed paint changes kept separate from the source document.
/// Pass the generated collection to `SVGRenderOptions.paintOverrides`.
public struct SVGPaintOverrides: Equatable, Sendable {
	private var values: [String: Paint] = [:]

	public init() {}

	/// Generated accessors provide each named element's ID and concrete type.
	public subscript<Element>(_ id: String) -> SVGElementControls<Element> {
		get { SVGElementControls(id: id, paint: values[id] ?? Paint()) }
		set { values[id] = newValue.paint == Paint() ? nil : newValue.paint }
	}

	/// True when no elements have paint overrides.
	public var isEmpty: Bool { values.isEmpty }

	func applying(to element: SVGElement) -> SVGElement {
		guard let paint = values[element.elementID] else { return element }
		return element.modifyingAttributes { attributes in
			if let fill = paint.fill { attributes.fill = fill }
			if let stroke = paint.stroke { attributes.stroke = stroke }
			if let width = paint.strokeWidth { attributes.strokeWidth = width }
		}
	}
}
