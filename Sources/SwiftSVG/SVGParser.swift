import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Parses SVG XML data into an `SVGDocument`.
public final class SVGParser: NSObject, XMLParserDelegate {
	fileprivate static let svgNamespaceURI = "http://www.w3.org/2000/svg"
	private static let knownSVGElementNames: Set<String> = [
		"a", "animate", "animateMotion", "animateTransform", "circle", "clipPath", "defs", "desc", "discard", "ellipse",
		"feBlend", "feColorMatrix", "feComponentTransfer", "feComposite", "feConvolveMatrix", "feDiffuseLighting",
		"feDisplacementMap", "feDistantLight", "feDropShadow", "feFlood", "feFuncA", "feFuncB", "feFuncG", "feFuncR",
		"feGaussianBlur", "feImage", "feMerge", "feMergeNode", "feMorphology", "feOffset", "fePointLight",
		"feSpecularLighting", "feSpotLight", "feTile", "feTurbulence", "filter", "foreignObject", "g", "image",
		"line", "linearGradient", "marker", "mask", "metadata", "mpath", "path", "pattern", "polygon", "polyline",
		"radialGradient", "rect", "script", "set", "stop", "style", "svg", "switch", "symbol", "text", "textPath",
		"title", "tspan", "use", "view"
	]
	private static let globalAttributeNames: Set<String> = [
		"class", "clip-path", "clip-rule", "color", "display", "filter", "fill", "fill-opacity", "fill-rule", "id", "marker-end", "marker-mid", "marker-start", "mask", "opacity", "paint-order", "stroke",
		"stroke-dasharray", "stroke-dashoffset", "stroke-linecap", "stroke-linejoin", "stroke-miterlimit", "stroke-opacity",
		"stroke-width", "style", "transform", "vector-effect", "visibility", "pointer-events", "lang", "xml:lang", "xml:space", "requiredExtensions", "systemLanguage",
		"zoomAndPan"
	]
	private static let basicShapeGeometryPropertyNames: Set<String> = [
		"x", "y", "cx", "cy", "r", "rx", "ry", "width", "height"
	]
	private static let animationTimingAttributeNames: Set<String> = [
		"begin", "dur", "end", "min", "max", "restart", "repeatCount", "repeatDur"
	]
	private static let animationValueControlAttributeNames: Set<String> = [
		"calcMode", "values", "keyTimes", "keySplines"
	]
	private static let animationAdditionAttributeNames: Set<String> = [
		"additive", "accumulate"
	]
	private static let namedColors: [String: Color] = [
		"aliceblue": Color(240 / 255, 248 / 255, 1),
		"antiquewhite": Color(250 / 255, 235 / 255, 215 / 255),
		"aqua": Color(0, 1, 1),
		"aquamarine": Color(127 / 255, 1, 212 / 255),
		"azure": Color(240 / 255, 1, 1),
		"beige": Color(245 / 255, 245 / 255, 220 / 255),
		"bisque": Color(1, 228 / 255, 196 / 255),
		"black": .black,
		"blanchedalmond": Color(1, 235 / 255, 205 / 255),
		"blue": .blue,
		"blueviolet": Color(138 / 255, 43 / 255, 226 / 255),
		"brown": Color(165 / 255, 42 / 255, 42 / 255),
		"burlywood": Color(222 / 255, 184 / 255, 135 / 255),
		"cadetblue": Color(95 / 255, 158 / 255, 160 / 255),
		"chartreuse": Color(127 / 255, 1, 0),
		"chocolate": Color(210 / 255, 105 / 255, 30 / 255),
		"coral": Color(1, 127 / 255, 80 / 255),
		"cornflowerblue": Color(100 / 255, 149 / 255, 237 / 255),
		"cornsilk": Color(1, 248 / 255, 220 / 255),
		"crimson": Color(220 / 255, 20 / 255, 60 / 255),
		"cyan": Color(0, 1, 1),
		"darkblue": Color(0, 0, 139 / 255),
		"darkcyan": Color(0, 139 / 255, 139 / 255),
		"darkgoldenrod": Color(184 / 255, 134 / 255, 11 / 255),
		"darkgray": Color(169 / 255, 169 / 255, 169 / 255),
		"darkgreen": Color(0, 100 / 255, 0),
		"darkgrey": Color(169 / 255, 169 / 255, 169 / 255),
		"darkkhaki": Color(189 / 255, 183 / 255, 107 / 255),
		"darkmagenta": Color(139 / 255, 0, 139 / 255),
		"darkolivegreen": Color(85 / 255, 107 / 255, 47 / 255),
		"darkorange": Color(1, 140 / 255, 0),
		"darkorchid": Color(153 / 255, 50 / 255, 204 / 255),
		"darkred": Color(139 / 255, 0, 0),
		"darksalmon": Color(233 / 255, 150 / 255, 122 / 255),
		"darkseagreen": Color(143 / 255, 188 / 255, 143 / 255),
		"darkslateblue": Color(72 / 255, 61 / 255, 139 / 255),
		"darkslategray": Color(47 / 255, 79 / 255, 79 / 255),
		"darkslategrey": Color(47 / 255, 79 / 255, 79 / 255),
		"darkturquoise": Color(0, 206 / 255, 209 / 255),
		"darkviolet": Color(148 / 255, 0, 211 / 255),
		"deeppink": Color(1, 20 / 255, 147 / 255),
		"deepskyblue": Color(0, 191 / 255, 1),
		"dimgray": Color(105 / 255, 105 / 255, 105 / 255),
		"dimgrey": Color(105 / 255, 105 / 255, 105 / 255),
		"dodgerblue": Color(30 / 255, 144 / 255, 1),
		"firebrick": Color(178 / 255, 34 / 255, 34 / 255),
		"floralwhite": Color(1, 250 / 255, 240 / 255),
		"forestgreen": Color(34 / 255, 139 / 255, 34 / 255),
		"fuchsia": Color(1, 0, 1),
		"gainsboro": Color(220 / 255, 220 / 255, 220 / 255),
		"ghostwhite": Color(248 / 255, 248 / 255, 1),
		"gold": Color(1, 215 / 255, 0),
		"goldenrod": Color(218 / 255, 165 / 255, 32 / 255),
		"gray": .gray,
		"green": Color(0, 128 / 255, 0),
		"greenyellow": Color(173 / 255, 1, 47 / 255),
		"grey": .gray,
		"honeydew": Color(240 / 255, 1, 240 / 255),
		"hotpink": Color(1, 105 / 255, 180 / 255),
		"indianred": Color(205 / 255, 92 / 255, 92 / 255),
		"indigo": Color(75 / 255, 0, 130 / 255),
		"ivory": Color(1, 1, 240 / 255),
		"khaki": Color(240 / 255, 230 / 255, 140 / 255),
		"lavender": Color(230 / 255, 230 / 255, 250 / 255),
		"lavenderblush": Color(1, 240 / 255, 245 / 255),
		"lawngreen": Color(124 / 255, 252 / 255, 0),
		"lemonchiffon": Color(1, 250 / 255, 205 / 255),
		"lightblue": Color(173 / 255, 216 / 255, 230 / 255),
		"lightcoral": Color(240 / 255, 128 / 255, 128 / 255),
		"lightcyan": Color(224 / 255, 1, 1),
		"lightgoldenrodyellow": Color(250 / 255, 250 / 255, 210 / 255),
		"lightgray": Color(211 / 255, 211 / 255, 211 / 255),
		"lightgreen": Color(144 / 255, 238 / 255, 144 / 255),
		"lightgrey": Color(211 / 255, 211 / 255, 211 / 255),
		"lightpink": Color(1, 182 / 255, 193 / 255),
		"lightsalmon": Color(1, 160 / 255, 122 / 255),
		"lightseagreen": Color(32 / 255, 178 / 255, 170 / 255),
		"lightskyblue": Color(135 / 255, 206 / 255, 250 / 255),
		"lightslategray": Color(119 / 255, 136 / 255, 153 / 255),
		"lightslategrey": Color(119 / 255, 136 / 255, 153 / 255),
		"lightsteelblue": Color(176 / 255, 196 / 255, 222 / 255),
		"lightyellow": Color(1, 1, 224 / 255),
		"lime": Color(0, 1, 0),
		"limegreen": Color(50 / 255, 205 / 255, 50 / 255),
		"linen": Color(250 / 255, 240 / 255, 230 / 255),
		"magenta": Color(1, 0, 1),
		"maroon": Color(128 / 255, 0, 0),
		"mediumaquamarine": Color(102 / 255, 205 / 255, 170 / 255),
		"mediumblue": Color(0, 0, 205 / 255),
		"mediumorchid": Color(186 / 255, 85 / 255, 211 / 255),
		"mediumpurple": Color(147 / 255, 112 / 255, 219 / 255),
		"mediumseagreen": Color(60 / 255, 179 / 255, 113 / 255),
		"mediumslateblue": Color(123 / 255, 104 / 255, 238 / 255),
		"mediumspringgreen": Color(0, 250 / 255, 154 / 255),
		"mediumturquoise": Color(72 / 255, 209 / 255, 204 / 255),
		"mediumvioletred": Color(199 / 255, 21 / 255, 133 / 255),
		"midnightblue": Color(25 / 255, 25 / 255, 112 / 255),
		"mintcream": Color(245 / 255, 1, 250 / 255),
		"mistyrose": Color(1, 228 / 255, 225 / 255),
		"moccasin": Color(1, 228 / 255, 181 / 255),
		"navajowhite": Color(1, 222 / 255, 173 / 255),
		"navy": Color(0, 0, 128 / 255),
		"oldlace": Color(253 / 255, 245 / 255, 230 / 255),
		"olive": Color(128 / 255, 128 / 255, 0),
		"olivedrab": Color(107 / 255, 142 / 255, 35 / 255),
		"orange": Color(1, 165 / 255, 0),
		"orangered": Color(1, 69 / 255, 0),
		"orchid": Color(218 / 255, 112 / 255, 214 / 255),
		"palegoldenrod": Color(238 / 255, 232 / 255, 170 / 255),
		"palegreen": Color(152 / 255, 251 / 255, 152 / 255),
		"paleturquoise": Color(175 / 255, 238 / 255, 238 / 255),
		"palevioletred": Color(219 / 255, 112 / 255, 147 / 255),
		"papayawhip": Color(1, 239 / 255, 213 / 255),
		"peachpuff": Color(1, 218 / 255, 185 / 255),
		"peru": Color(205 / 255, 133 / 255, 63 / 255),
		"pink": Color(1, 192 / 255, 203 / 255),
		"plum": Color(221 / 255, 160 / 255, 221 / 255),
		"powderblue": Color(176 / 255, 224 / 255, 230 / 255),
		"purple": Color(128 / 255, 0, 128 / 255),
		"red": .red,
		"rosybrown": Color(188 / 255, 143 / 255, 143 / 255),
		"royalblue": Color(65 / 255, 105 / 255, 225 / 255),
		"saddlebrown": Color(139 / 255, 69 / 255, 19 / 255),
		"salmon": Color(250 / 255, 128 / 255, 114 / 255),
		"sandybrown": Color(244 / 255, 164 / 255, 96 / 255),
		"seagreen": Color(46 / 255, 139 / 255, 87 / 255),
		"seashell": Color(1, 245 / 255, 238 / 255),
		"sienna": Color(160 / 255, 82 / 255, 45 / 255),
		"silver": Color(192 / 255, 192 / 255, 192 / 255),
		"skyblue": Color(135 / 255, 206 / 255, 235 / 255),
		"slateblue": Color(106 / 255, 90 / 255, 205 / 255),
		"slategray": Color(112 / 255, 128 / 255, 144 / 255),
		"slategrey": Color(112 / 255, 128 / 255, 144 / 255),
		"snow": Color(1, 250 / 255, 250 / 255),
		"springgreen": Color(0, 1, 127 / 255),
		"steelblue": Color(70 / 255, 130 / 255, 180 / 255),
		"tan": Color(210 / 255, 180 / 255, 140 / 255),
		"teal": Color(0, 128 / 255, 128 / 255),
		"thistle": Color(216 / 255, 191 / 255, 216 / 255),
		"tomato": Color(1, 99 / 255, 71 / 255),
		"turquoise": Color(64 / 255, 224 / 255, 208 / 255),
		"violet": Color(238 / 255, 130 / 255, 238 / 255),
		"wheat": Color(245 / 255, 222 / 255, 179 / 255),
		"white": .white,
		"whitesmoke": Color(245 / 255, 245 / 255, 245 / 255),
		"yellow": Color(1, 1, 0),
		"yellowgreen": Color(154 / 255, 205 / 255, 50 / 255)
	]

	private let supportedExtensions: Set<String>
	private let languagePreferences: [String]
	private var viewBox: Rect = .zero
	private var rootPreserveAspectRatio: SVGPreserveAspectRatio = .default
	private var rootID: String?
	private var rootWidth: Double?
	private var rootHeight: Double?
	private var rootLanguage: String?
	private var rootPaintAttributes: SVGPaintAttributes = .defaults
	private var rootUnknownAttributes: [String: String] = [:]
	private var elementStack: [SVGElementBuilder] = []
	private var rootElements: [SVGElement] = []
	private var elementCounters: [String: Int] = [:]
	private var defs = SVGDefs()
	private var inDefs = false
	private var defsElementStack: [SVGElementBuilder] = []
	private var symbolElementStack: [SVGElementBuilder] = []
	private var currentLinearGradient: SVGLinearGradientDef?
	private var currentRadialGradient: SVGRadialGradientDef?
	private var currentGradientStops: [SVGGradientStop] = []
	private var patternStack: [SVGPatternDef] = []
	private var patternElementStack: [SVGElementBuilder] = []
	private var markerStack: [SVGMarkerDef] = []
	private var markerElementStack: [SVGElementBuilder] = []
	private var currentFilter: SVGFilterDef?
	private var currentComponentTransferIndex: Int?
	private var currentLightingPrimitiveIndex: Int?
	private var currentMergePrimitiveIndex: Int?
	private var inMask = false
	private var currentMaskID: String?
	private var maskUsesAlpha = false
	private var currentMaskX: Double = -0.1
	private var currentMaskY: Double = -0.1
	private var currentMaskWidth: Double = 1.2
	private var currentMaskHeight: Double = 1.2
	private var currentMaskUnits: SVGMaskUnits = .objectBoundingBox
	private var currentMaskContentUnits: SVGMaskUnits = .userSpaceOnUse
	private var maskElements: [SVGElement] = []
	private var inClipPath = false
	private var currentClipPathID: String?
	private var currentClipPathUnits: SVGClipPathUnits = .userSpaceOnUse
	private var clipPathElements: [SVGElement] = []
	private var clipPathAttributeStack: [SVGPaintAttributes] = []
	private var inText = false
	private var textBuilder: SVGTextBuilder?
	private var textScopes: [SVGTextScope] = []
	private var xmlSpaceStack: [SVGXMLSpaceMode] = [.default]
	private var inStyleElement = false
	private var styleText = ""
	private var styleSheet = SVGStyleSheet()
	private var hasCollectedStyles = false
	private var preferredStyleTitle: String?
	private var styleMediaApplies = true
	private var characterBuffer = ""
	private var currentTitle: SVGTitleBuilder?
	private var rootTitles: [SVGTitleData] = []
	private var elementTitles: [String: [SVGTitleData]] = [:]
	private var currentDescription: SVGDescriptionBuilder?
	private var rootDescriptions: [SVGDescriptionData] = []
	private var elementDescriptions: [String: [SVGDescriptionData]] = [:]
	private var currentMetadata: SVGMetadataBuilder?
	private var rootMetadata: [SVGMetadataData] = []
	private var elementMetadata: [String: [SVGMetadataData]] = [:]
	private var animations: [SVGAnimationElement] = []
	private var animateMotionIndexStack: [Int] = []
	private var currentScript: SVGScriptBuilder?
	private var scripts: [SVGScriptData] = []
	private var namespaceStack: [SVGNamespaceContext] = [.empty]
	private var languageStack: [String?] = [nil]
	// Viewport dimensions and child user units differ under a viewBox.
	private var viewportContextStack: [(viewport: SVGLengthContext, user: SVGLengthContext)] = [(.default, .default)]
	private var parsedElementStack: [SVGParsedElement] = []

	public init(supportedExtensions: Set<String> = [], languagePreferences: [String] = []) {
		self.supportedExtensions = supportedExtensions
		self.languagePreferences = languagePreferences.map { $0.lowercased() }
		super.init()
	}

	public func parse(_ string: String) -> SVGDocument? {
		guard let data = string.data(using: .utf8) else { return nil }
		return parse(data)
	}

	public func parse(_ data: Data) -> SVGDocument? {
		reset()
		let parser = XMLParser(data: data)
		parser.delegate = self
		guard parser.parse() else { return nil }

		// Styles apply even to elements preceding the sheet. Replay only
		// documents that contain author rules, using the same XML delegate
		// so skipped subtrees, media and namespaces keep their semantics.
		if !styleSheet.isEmpty {
			let rules = styleSheet
			reset()
			styleSheet = rules
			hasCollectedStyles = true
			let styled = XMLParser(data: data)
			styled.delegate = self
			guard styled.parse() else { return nil }
		}

		let resolvedViewBox: Rect
		if !viewBox.isZero {
			resolvedViewBox = viewBox
		} else if let rootWidth, let rootHeight {
			resolvedViewBox = Rect(x: 0, y: 0, width: rootWidth, height: rootHeight)
		} else {
			resolvedViewBox = Rect(x: 0, y: 0, width: 100, height: 100)
		}
		var document = SVGDocument(
			id: rootID,
			viewBox: resolvedViewBox,
			preserveAspectRatio: rootPreserveAspectRatio,
			elements: rootElements,
			defs: defs,
			language: rootLanguage,
			unknownAttributes: rootUnknownAttributes,
			rootTitles: rootTitles,
			elementTitles: elementTitles,
			selectedTitle: selectTitle(rootTitles),
			selectedElementTitles: elementTitles.compactMapValues(selectTitle),
			rootDescriptions: rootDescriptions,
			elementDescriptions: elementDescriptions,
			selectedDescription: selectDescription(rootDescriptions),
			selectedElementDescriptions: elementDescriptions.compactMapValues(selectDescription),
			rootMetadata: rootMetadata,
			elementMetadata: elementMetadata,
			animations: animations,
			scripts: scripts
		)
		document.rootAttributes = rootPaintAttributes
		return document
	}

	public func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
		if !inText && currentTitle == nil && currentDescription == nil && currentMetadata == nil && currentScript == nil {
			characterBuffer = ""
		}

		var namespaceContext = namespaceStack.last ?? .empty
		namespaceContext.applyDeclarations(from: attributes)
		namespaceStack.append(namespaceContext)
		let inheritedLanguage = currentLanguage
		languageStack.append(parseLanguage(attributes, inherited: inheritedLanguage))

		let expandedName = namespaceContext.expandedElementName(for: elementName)
		let parsedElement = SVGParsedElement(localName: expandedName.localName, namespaceURI: expandedName.namespaceURI,
			subject: hasCollectedStyles ? SVGStyleSheet.Subject(expandedName.localName, attributes) : nil)
		parsedElementStack.append(parsedElement)
		if currentTitle != nil {
			parsedElementStack[parsedElementStack.count - 1].role = .titleContent
			return
		}
		if currentDescription != nil {
			parsedElementStack[parsedElementStack.count - 1].role = .descriptionContent
			return
		}
		if currentMetadata != nil {
			appendMetadataElement(parsedElement: parsedElement, qualifiedName: elementName, attributes: attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .metadataContent
			return
		}
		if currentScript != nil {
			parsedElementStack[parsedElementStack.count - 1].role = .scriptContent
			return
		}
		guard parsedElement.isSVGElement else {
			parseForeignBlock(parsedElement, attributes: attributes)
			return
		}
		let elementName = parsedElement.localName
		if parsedElement.hasSkippedAncestor(in: parsedElementStack.dropLast()) {
			parsedElementStack[parsedElementStack.count - 1].role = .skipped
			return
		}
		if let switchBuilder = currentOpenContainerBuilder, switchBuilder.isSwitch {
			if switchBuilder.switchHasSelectedChild || !conditionalAttributesPass(attributes) {
				parsedElementStack[parsedElementStack.count - 1].role = .skipped
				return
			}
			switchBuilder.switchHasSelectedChild = true
		}

		// Record exactly one routing entry per top-level primitive.
		// Children such as feFuncR change the primitive already in place.
		let previousCount = currentFilter?.primitives.count
		defer {
			if let previousCount, let count = currentFilter?.primitives.count, count > previousCount {
				let step = filterStep(attributes)
				currentFilter?.steps.append(step)
			}
		}

		if inText, ["title", "desc", "metadata", "script"].contains(elementName) {
			appendBufferedTextSpan(language: parentLanguageForCurrentElement)
		}
		switch elementName {
		case "svg":
			if parsedElement.hasSVGAncestor(in: parsedElementStack.dropLast()) {
				parseNestedSVGStart(attributes)
				parsedElementStack[parsedElementStack.count - 1].role = .svgContainer
			} else {
				parseSVGRoot(attributes)
				parsedElementStack[parsedElementStack.count - 1].role = .svgRoot
			}
		case "defs":
			inDefs = true
		case "symbol":
			parseSymbolStart(attributes)
		case "switch":
			parseSwitchStart(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .switchContainer
		case "view":
			parseView(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .skipped
		case "a":
			parseLinkStart(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = inText ? .textLink : .linkContainer
		case "title":
			parseTitleStart(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .title
		case "desc":
			parseDescriptionStart(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .description
		case "metadata":
			parseMetadataStart(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .metadata
		case "animate":
			parseAnimate(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .animation
		case "animateMotion":
			parseAnimateMotion(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .animation
		case "animateTransform":
			parseAnimateTransform(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .animation
		case "set":
			parseSet(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .animation
		case "discard":
			parseDiscard(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .animation
		case "mpath":
			parseMPath(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .animation
		case "script":
			parseScriptStart(attributes)
			parsedElementStack[parsedElementStack.count - 1].role = .script
		case "style":
			inStyleElement = true
			styleMediaApplies = styleMediaMatches(attributes["media"])
			if let type = attributes["type"], !type.isEmpty, type.lowercased() != "text/css" { styleMediaApplies = false }
			if styleMediaApplies, let title = attributes["title"], !title.isEmpty {
				if preferredStyleTitle == nil { preferredStyleTitle = title }
				styleMediaApplies = title == preferredStyleTitle
			}
			styleText = ""
		case "linearGradient":
			parseLinearGradientStart(attributes)
		case "radialGradient":
			parseRadialGradientStart(attributes)
		case "pattern":
			parsePatternStart(attributes)
		case "marker":
			parseMarkerStart(attributes)
		case "stop":
			parseGradientStop(attributes)
		case "clipPath":
			currentClipPathID = attributes["id"]
			currentClipPathUnits = parseClipPathUnits(attributes["clipPathUnits"])
			clipPathElements = []
			clipPathAttributeStack.append(parsePaintAttributes(attributes))
			inClipPath = true
		case "filter":
			var filter = SVGFilterDef(
				id: attributes["id"] ?? "",
				filterUnits: parseFilterUnits(attributes["filterUnits"]),
				primitiveUnits: parseFilterPrimitiveUnits(attributes["primitiveUnits"])
			)
			filter.template = parseRawHref(attributes)
			filter.linearRGB = filterInterpolation(attributes, fallback: true)
			if filter.filterUnits == .objectBoundingBox {
				filter.objectBoundingBoxRegion = parseFilterRegion(attributes)
			} else {
				let region = filterRegion(attributes, relative: false, defaults: true)
				if let x = region.x, let y = region.y, let width = region.width, let height = region.height {
					filter.userSpaceRegion = Rect(x: x, y: y, width: width, height: height)
				}
			}
			currentFilter = filter
		case "feBlend":
			currentFilter?.primitives.append(.blend(
				input: attributes["in"],
				input2: attributes["in2"],
				mode: parseBlendMode(attributes["mode"]),
				noComposite: attributes.keys.contains("no-composite")
			))
		case "feColorMatrix":
			let colorMatrix = parseColorMatrix(attributes)
			currentFilter?.primitives.append(.colorMatrix(
				input: attributes["in"],
				type: colorMatrix.type,
				values: colorMatrix.values,
				isPassThrough: colorMatrix.isPassThrough
			))
		case "feComponentTransfer":
			currentFilter?.primitives.append(.componentTransfer(input: attributes["in"]))
			currentComponentTransferIndex = currentFilter?.primitives.indices.last
		case "feComposite":
			currentFilter?.primitives.append(.composite(
				input: attributes["in"],
				input2: attributes["in2"],
				operator: parseCompositeOperator(attributes["operator"]),
				k1: attributes["k1"].flatMap(parseNumber) ?? 0,
				k2: attributes["k2"].flatMap(parseNumber) ?? 0,
				k3: attributes["k3"].flatMap(parseNumber) ?? 0,
				k4: attributes["k4"].flatMap(parseNumber) ?? 0
			))
		case "feConvolveMatrix":
			let convolveMatrix = parseConvolveMatrix(attributes)
			currentFilter?.primitives.append(.convolveMatrix(
				input: attributes["in"],
				orderX: convolveMatrix.orderX,
				orderY: convolveMatrix.orderY,
				kernelMatrix: convolveMatrix.kernelMatrix,
				divisor: convolveMatrix.divisor,
				bias: convolveMatrix.bias,
				targetX: convolveMatrix.targetX,
				targetY: convolveMatrix.targetY,
				edgeMode: convolveMatrix.edgeMode,
				kernelUnitLengthX: convolveMatrix.kernelUnitLengthX,
				kernelUnitLengthY: convolveMatrix.kernelUnitLengthY,
				preserveAlpha: convolveMatrix.preserveAlpha,
				isPassThrough: convolveMatrix.isPassThrough
			))
		case "feDiffuseLighting":
			let kernelUnitLength = parsePositiveNumberOptionalNumber(attributes["kernelUnitLength"])
			currentFilter?.primitives.append(.diffuseLighting(
				input: attributes["in"],
				surfaceScale: attributes["surfaceScale"].flatMap(parseNumber) ?? 1,
				diffuseConstant: attributes["diffuseConstant"].flatMap(parseNonNegativeNumber) ?? 1,
				kernelUnitLengthX: kernelUnitLength.x,
				kernelUnitLengthY: kernelUnitLength.y
			))
			currentLightingPrimitiveIndex = currentFilter?.primitives.indices.last
		case "feDisplacementMap":
			currentFilter?.primitives.append(.displacementMap(
				input: attributes["in"],
				input2: attributes["in2"],
				scale: attributes["scale"].flatMap(parseNumber) ?? 0,
				xChannelSelector: parseFilterChannelSelector(attributes["xChannelSelector"]),
				yChannelSelector: parseFilterChannelSelector(attributes["yChannelSelector"])
			))
		case "feDistantLight":
			setFilterLightSource(.distantLight(
				azimuth: attributes["azimuth"].flatMap(parseNumber) ?? 0,
				elevation: attributes["elevation"].flatMap(parseNumber) ?? 0
			))
		case "feFlood":
			let color = cascadedProperty("flood-color", attributes).flatMap { parseColor($0) } ?? .black
			let opacity = cascadedProperty("flood-opacity", attributes).flatMap(parseAlphaValue) ?? 1
			currentFilter?.primitives.append(.flood(color: color.withAlpha(color.alpha * opacity)))
		case "feFuncR":
			setComponentTransferFunction(parseComponentTransferFunction(attributes), for: .red)
		case "feFuncG":
			setComponentTransferFunction(parseComponentTransferFunction(attributes), for: .green)
		case "feFuncB":
			setComponentTransferFunction(parseComponentTransferFunction(attributes), for: .blue)
		case "feFuncA":
			setComponentTransferFunction(parseComponentTransferFunction(attributes), for: .alpha)
		case "feGaussianBlur":
			currentFilter?.blurInput = attributes["in"]?.trimmingCharacters(in: .whitespacesAndNewlines)
			currentFilter?.hasCustomBlurSubregion = ["x", "y", "width", "height"].contains { attributes[$0] != nil }
			let stdDeviation = parseNumberOptionalNumber(attributes["stdDeviation"], defaultValue: 0)
			currentFilter?.primitives.append(.gaussianBlur(
				stdDeviationX: stdDeviation.first,
				stdDeviationY: stdDeviation.second,
				edgeMode: parseFilterEdgeMode(attributes["edgeMode"])
			))
		case "feImage":
			currentFilter?.primitives.append(.image(
				href: parseRawHref(attributes),
				preserveAspectRatio: parsePreserveAspectRatio(attributes["preserveAspectRatio"]),
				crossOrigin: parseCrossOriginMode(attributes["crossorigin"])
			))
		case "feMerge":
			currentFilter?.primitives.append(.merge())
			currentMergePrimitiveIndex = currentFilter?.primitives.indices.last
		case "feMergeNode":
			appendMergeNodeInput(attributes["in"])
		case "feMorphology":
			let radius = parseNumberOptionalNumber(attributes["radius"], defaultValue: 0)
			currentFilter?.primitives.append(.morphology(
				input: attributes["in"],
				operator: parseMorphologyOperator(attributes["operator"]),
				radiusX: radius.first,
				radiusY: radius.second,
				isPassThrough: radius.first <= 0 || radius.second <= 0
			))
		case "feOffset":
			currentFilter?.primitives.append(.offset(
				input: attributes["in"],
				dx: attributes["dx"].flatMap(parseNumber) ?? 0,
				dy: attributes["dy"].flatMap(parseNumber) ?? 0
			))
		case "fePointLight":
			setFilterLightSource(.pointLight(
				x: attributes["x"].flatMap(parseNumber) ?? 0,
				y: attributes["y"].flatMap(parseNumber) ?? 0,
				z: attributes["z"].flatMap(parseNumber) ?? 0
			))
		case "feSpecularLighting":
			let kernelUnitLength = parsePositiveNumberOptionalNumber(attributes["kernelUnitLength"])
			currentFilter?.primitives.append(.specularLighting(
				input: attributes["in"],
				surfaceScale: attributes["surfaceScale"].flatMap(parseNumber) ?? 1,
				specularConstant: attributes["specularConstant"].flatMap(parseNonNegativeNumber) ?? 1,
				specularExponent: attributes["specularExponent"].flatMap(parseNumber) ?? 1,
				kernelUnitLengthX: kernelUnitLength.x,
				kernelUnitLengthY: kernelUnitLength.y
			))
			currentLightingPrimitiveIndex = currentFilter?.primitives.indices.last
		case "feSpotLight":
			setFilterLightSource(.spotLight(
				x: attributes["x"].flatMap(parseNumber) ?? 0,
				y: attributes["y"].flatMap(parseNumber) ?? 0,
				z: attributes["z"].flatMap(parseNumber) ?? 0,
				pointsAtX: attributes["pointsAtX"].flatMap(parseNumber) ?? 0,
				pointsAtY: attributes["pointsAtY"].flatMap(parseNumber) ?? 0,
				pointsAtZ: attributes["pointsAtZ"].flatMap(parseNumber) ?? 0,
				specularExponent: attributes["specularExponent"].flatMap(parseNumber) ?? 1,
				limitingConeAngle: attributes["limitingConeAngle"].flatMap(parseNumber)
			))
		case "feTile":
			currentFilter?.primitives.append(.tile(input: attributes["in"]))
		case "feTurbulence":
			let baseFrequency = parseNonNegativeNumberOptionalNumber(attributes["baseFrequency"], defaultValue: 0)
			currentFilter?.primitives.append(.turbulence(
				baseFrequencyX: baseFrequency.first,
				baseFrequencyY: baseFrequency.second,
				numOctaves: parseNonNegativeInteger(attributes["numOctaves"], defaultValue: 1),
				seed: attributes["seed"].flatMap(parseNumber) ?? 0,
				stitchTiles: parseTurbulenceStitchTiles(attributes["stitchTiles"]),
				type: parseTurbulenceType(attributes["type"])
			))
		case "feDropShadow":
			let dx = attributes["dx"].flatMap(parseNumber) ?? 2
			let dy = attributes["dy"].flatMap(parseNumber) ?? 2
			let stdDeviation = parseNumberOptionalNumber(attributes["stdDeviation"], defaultValue: 2)
			let color = cascadedProperty("flood-color", attributes).flatMap { parseColor($0) } ?? .black
			let opacity = cascadedProperty("flood-opacity", attributes).flatMap(parseAlphaValue) ?? 1
			currentFilter?.primitives.append(.dropShadow(
				dx: dx,
				dy: dy,
				stdDeviationX: stdDeviation.first,
				stdDeviationY: stdDeviation.second,
				color: color.withAlpha(color.alpha * opacity)
			))
		case "mask":
			inMask = true
			currentMaskID = attributes["id"]
			maskUsesAlpha = cascadedProperty("mask-type", attributes)?.lowercased() == "alpha"
			currentMaskUnits = parseMaskUnits(attributes["maskUnits"])
			currentMaskContentUnits = parseMaskContentUnits(attributes["maskContentUnits"])
			currentMaskX = parseMaskCoord(attributes["x"] ?? "-10%", units: currentMaskUnits, percentageBasis: .horizontal)
			currentMaskY = parseMaskCoord(attributes["y"] ?? "-10%", units: currentMaskUnits, percentageBasis: .vertical)
			currentMaskWidth = parseNonnegativeMaskCoord(attributes["width"] ?? "120%", units: currentMaskUnits, percentageBasis: .horizontal) ?? 1.2
			currentMaskHeight = parseNonnegativeMaskCoord(attributes["height"] ?? "120%", units: currentMaskUnits, percentageBasis: .vertical) ?? 1.2
			maskElements = []
		case "use":
			parseUse(attributes)
		case "image":
			parseImage(attributes)
		case "foreignObject":
			parseForeignObjectStart(attributes)
		case "text":
			parseTextStart(attributes)
		case "tspan":
			parseTSpanStart(attributes)
		case "textPath":
			parseTextPathStart(attributes)
		case "g":
			let attrs = parsePaintAttributes(attributes)
			let id = resolveID(attributes["id"], elementName: "Group")
			setCurrentParsedElementID(id)
			let builder = SVGElementBuilder(kind: .group, id: id, attributes: attrs, language: currentLanguage, unknownAttributes: parseUnknownAttributes(attributes, known: []))
			if !patternStack.isEmpty {
				patternElementStack.append(builder)
			} else if !markerStack.isEmpty {
				markerElementStack.append(builder)
			} else if !symbolElementStack.isEmpty {
				symbolElementStack.append(builder)
			} else if inDefs {
				defsElementStack.append(builder)
			} else if !inClipPath && !inMask {
				elementStack.append(builder)
			}
		default:
			if !parseShapeElement(elementName, attributes: attributes), !Self.knownSVGElementNames.contains(elementName) {
				parseUnknownElementStart(elementName, namespaceURI: parsedElement.namespaceURI, attributes: attributes)
				parsedElementStack[parsedElementStack.count - 1].role = .unknownContainer
			}
		}
	}

	public func parser(_ parser: XMLParser, foundCharacters string: String) {
		if let index = parsedElementStack.last?.blockIndex,
			let container = currentOpenContainerBuilder, container.blocks.indices.contains(index) {
			container.blocks[index].text.append(string)
			return
		}
		characterBuffer += string
	}

	public func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
		guard let string = String(data: CDATABlock, encoding: .utf8) else { return }
		self.parser(parser, foundCharacters: string)
	}

	public func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
		let parsedElement = parsedElementStack.last
		defer {
			if !parsedElementStack.isEmpty { parsedElementStack.removeLast() }
			if !namespaceStack.isEmpty { namespaceStack.removeLast() }
			if !languageStack.isEmpty { languageStack.removeLast() }
		}
		guard let parsedElement, parsedElement.isSVGElement else {
			if currentMetadata != nil, let parsedElement {
				finalizeMetadataElement(parsedElement: parsedElement)
			} else if currentTitle == nil && currentDescription == nil && currentScript == nil {
				characterBuffer = ""
			}
			return
		}
		if parsedElement.role == .titleContent || parsedElement.role == .descriptionContent {
			return
		}
		if parsedElement.role == .scriptContent {
			return
		}
		if parsedElement.role == .metadataContent {
			finalizeMetadataElement(parsedElement: parsedElement)
			return
		}
		if parsedElement.role == .skipped {
			characterBuffer = ""
			return
		}
		let elementName = parsedElement.localName

		switch elementName {
		case "svg":
			if parsedElement.role == .svgContainer {
				finalizeContainerElement()
			}
			popViewportContext()
		case "defs":
			inDefs = false
		case "symbol":
			finalizeSymbolElement()
			popViewportContext()
		case "switch":
			finalizeContainerElement()
		case "a":
			if parsedElement.role == .textLink { finalizeTextScope() }
			else { finalizeContainerElement() }
		case "foreignObject":
			finalizeContainerElement()
		case "title":
			finalizeTitle()
		case "desc":
			finalizeDescription()
		case "metadata":
			finalizeMetadata()
		case "script":
			finalizeScript()
		case "style":
			styleText += characterBuffer
			characterBuffer = ""
			if styleMediaApplies && !hasCollectedStyles {
				styleSheet.append(styleText)
			}
			inStyleElement = false
			styleMediaApplies = true
		case "linearGradient":
			if var gradient = currentLinearGradient {
				gradient.stops = currentGradientStops
				defs.linearGradients[gradient.id] = gradient
			}
			currentLinearGradient = nil
			currentGradientStops = []
		case "radialGradient":
			if var gradient = currentRadialGradient {
				gradient.stops = currentGradientStops
				defs.radialGradients[gradient.id] = gradient
			}
			currentRadialGradient = nil
			currentGradientStops = []
		case "pattern":
			if let pattern = patternStack.popLast() {
				defs.patterns[pattern.id] = pattern
			}
		case "marker":
			if let marker = markerStack.popLast() {
				defs.markers[marker.id] = marker
			}
			popViewportContext()
		case "clipPath":
			if let id = currentClipPathID {
				defs.clipPathDefinitions[id] = SVGClipPathDef(id: id, units: currentClipPathUnits, children: clipPathElements)
				defs.clipPaths[id] = clipPathElements
			}
			if !clipPathAttributeStack.isEmpty {
				clipPathAttributeStack.removeLast()
			}
			inClipPath = false
			currentClipPathID = nil
			currentClipPathUnits = .userSpaceOnUse
		case "filter":
			if let filter = currentFilter {
				defs.filters[filter.id] = filter
			}
			currentFilter = nil
		case "feComponentTransfer":
			currentComponentTransferIndex = nil
		case "feDiffuseLighting", "feSpecularLighting":
			currentLightingPrimitiveIndex = nil
		case "feMerge":
			currentMergePrimitiveIndex = nil
		case "mask":
			if let id = currentMaskID {
				defs.masks[id] = SVGMaskDef(id: id, x: currentMaskX, y: currentMaskY, width: currentMaskWidth, height: currentMaskHeight, maskUnits: currentMaskUnits, maskContentUnits: currentMaskContentUnits, children: maskElements)
				defs.masks[id]?.usesAlpha = maskUsesAlpha
			}
			inMask = false
			currentMaskID = nil
			currentMaskX = -0.1
			currentMaskY = -0.1
			currentMaskWidth = 1.2
			currentMaskHeight = 1.2
			currentMaskUnits = .objectBoundingBox
			currentMaskContentUnits = .userSpaceOnUse
		case "text":
			finalizeText()
		case "tspan", "textPath":
			finalizeTextScope()
		case "animateMotion":
			if !animateMotionIndexStack.isEmpty {
				_ = animateMotionIndexStack.popLast()
			}
		case "g":
			finalizeContainerElement()
		default:
			if parsedElement.role == .unknownContainer {
				finalizeContainerElement()
			}
		}

		if inStyleElement {
			styleText += characterBuffer
		}
		characterBuffer = ""
	}

	private func reset() {
		viewBox = .zero
		rootPreserveAspectRatio = .default
		rootID = nil
		rootWidth = nil
		rootHeight = nil
		rootLanguage = nil
		rootPaintAttributes = .defaults
		rootUnknownAttributes = [:]
		elementStack = []
		rootElements = []
		elementCounters = [:]
		defs = SVGDefs()
		inDefs = false
		defsElementStack = []
		symbolElementStack = []
		currentLinearGradient = nil
		currentRadialGradient = nil
		currentGradientStops = []
		patternStack = []
		patternElementStack = []
		markerStack = []
		markerElementStack = []
		currentFilter = nil
		currentComponentTransferIndex = nil
		currentLightingPrimitiveIndex = nil
		currentMergePrimitiveIndex = nil
		inMask = false
		currentMaskID = nil
		currentMaskX = -0.1
		currentMaskY = -0.1
		currentMaskWidth = 1.2
		currentMaskHeight = 1.2
		currentMaskUnits = .objectBoundingBox
		currentMaskContentUnits = .userSpaceOnUse
		maskElements = []
		inClipPath = false
		currentClipPathID = nil
		currentClipPathUnits = .userSpaceOnUse
		clipPathElements = []
		clipPathAttributeStack = []
		inText = false
		textBuilder = nil
		textScopes = []
		xmlSpaceStack = [.default]
		inStyleElement = false
		styleText = ""
		styleSheet = SVGStyleSheet()
		hasCollectedStyles = false
		preferredStyleTitle = nil
		styleMediaApplies = true
		characterBuffer = ""
		currentTitle = nil
		rootTitles = []
		elementTitles = [:]
		currentDescription = nil
		rootDescriptions = []
		elementDescriptions = [:]
		currentMetadata = nil
		rootMetadata = []
		elementMetadata = [:]
		animations = []
		animateMotionIndexStack = []
		currentScript = nil
		scripts = []
		namespaceStack = [.empty]
		languageStack = [nil]
		viewportContextStack = [(.default, .default)]
		parsedElementStack = []
	}

	private func parseShapeElement(_ elementName: String, attributes: [String: String]) -> Bool {
		switch elementName {
		case "path":
			if let d = attributes["d"] {
				let attrs = parsePaintAttributes(attributes)
				let id = resolveID(attributes["id"], elementName: "Path")
				setCurrentParsedElementID(id)
				appendElement(.path(SVGPathData(id: id, d: d, attributes: attrs, language: currentLanguage, unknownAttributes: parseUnknownAttributes(attributes, known: ["d"]))))
			}
			return true
		case "rect":
			let attrs = parsePaintAttributes(attributes)
			let id = resolveID(attributes["id"], elementName: "Rect")
			setCurrentParsedElementID(id)
			let geometry = parseBasicShapeGeometryProperties(attributes)
			let parsedRX = nonnegativeOptionalDimension(geometry["rx"], percentageBasis: .horizontal)
			let parsedRY = nonnegativeOptionalDimension(geometry["ry"], percentageBasis: .vertical)
			appendElement(.rect(SVGRectData(id: id, x: dimension(geometry["x"], percentageBasis: .horizontal), y: dimension(geometry["y"], percentageBasis: .vertical), width: nonnegativeDimension(geometry["width"], percentageBasis: .horizontal), height: nonnegativeDimension(geometry["height"], percentageBasis: .vertical), rx: parsedRX ?? 0, ry: parsedRY ?? 0, attributes: attrs, rxIsAuto: parsedRX == nil, ryIsAuto: parsedRY == nil, language: currentLanguage, unknownAttributes: parseUnknownAttributes(attributes, known: ["x", "y", "width", "height", "rx", "ry"]))))
			return true
		case "circle":
			let attrs = parsePaintAttributes(attributes)
			let id = resolveID(attributes["id"], elementName: "Circle")
			setCurrentParsedElementID(id)
			let geometry = parseBasicShapeGeometryProperties(attributes)
			appendElement(.circle(SVGCircleData(id: id, cx: dimension(geometry["cx"], percentageBasis: .horizontal), cy: dimension(geometry["cy"], percentageBasis: .vertical), r: nonnegativeDimension(geometry["r"], percentageBasis: .normalizedDiagonal), attributes: attrs, language: currentLanguage, unknownAttributes: parseUnknownAttributes(attributes, known: ["cx", "cy", "r"]))))
			return true
		case "ellipse":
			let attrs = parsePaintAttributes(attributes)
			let id = resolveID(attributes["id"], elementName: "Ellipse")
			setCurrentParsedElementID(id)
			let geometry = parseBasicShapeGeometryProperties(attributes)
			let parsedRX = nonnegativeOptionalDimension(geometry["rx"], percentageBasis: .horizontal)
			let parsedRY = nonnegativeOptionalDimension(geometry["ry"], percentageBasis: .vertical)
			appendElement(.ellipse(SVGEllipseData(id: id, cx: dimension(geometry["cx"], percentageBasis: .horizontal), cy: dimension(geometry["cy"], percentageBasis: .vertical), rx: parsedRX ?? 0, ry: parsedRY ?? 0, attributes: attrs, rxIsAuto: parsedRX == nil, ryIsAuto: parsedRY == nil, language: currentLanguage, unknownAttributes: parseUnknownAttributes(attributes, known: ["cx", "cy", "rx", "ry"]))))
			return true
		case "line":
			let attrs = parsePaintAttributes(attributes)
			let id = resolveID(attributes["id"], elementName: "Line")
			setCurrentParsedElementID(id)
			appendElement(.line(SVGLineData(id: id, x1: double(attributes["x1"]), y1: double(attributes["y1"]), x2: double(attributes["x2"]), y2: double(attributes["y2"]), attributes: attrs, language: currentLanguage, unknownAttributes: parseUnknownAttributes(attributes, known: ["x1", "y1", "x2", "y2"]))))
			return true
		case "polygon":
			let attrs = parsePaintAttributes(attributes)
			let id = resolveID(attributes["id"], elementName: "Polygon")
			setCurrentParsedElementID(id)
			appendElement(.polygon(SVGPolygonData(id: id, points: parsePoints(attributes["points"] ?? ""), attributes: attrs, language: currentLanguage, unknownAttributes: parseUnknownAttributes(attributes, known: ["points"]))))
			return true
		case "polyline":
			let attrs = parsePaintAttributes(attributes)
			let id = resolveID(attributes["id"], elementName: "Polyline")
			setCurrentParsedElementID(id)
			appendElement(.polyline(SVGPolylineData(id: id, points: parsePoints(attributes["points"] ?? ""), attributes: attrs, language: currentLanguage, unknownAttributes: parseUnknownAttributes(attributes, known: ["points"]))))
			return true
		default:
			return false
		}
	}

	private func parseSymbolStart(_ attributes: [String: String]) {
		let attrs = parsePaintAttributes(attributes)
		let id = resolveID(attributes["id"], elementName: "Symbol")
		setCurrentParsedElementID(id)
		let viewportContext = currentViewportContext
		let width = parseSVGSize(attributes["width"], percentageBasis: .horizontal, context: viewportContext)
		let height = parseSVGSize(attributes["height"], percentageBasis: .vertical, context: viewportContext)
		let builder = SVGElementBuilder(
			kind: .symbol(
				x: parseSVGPosition(attributes["x"], percentageBasis: .horizontal, context: viewportContext),
				y: parseSVGPosition(attributes["y"], percentageBasis: .vertical, context: viewportContext),
				width: width,
				height: height,
				viewBox: attributes["viewBox"].flatMap(parseViewBox),
				preserveAspectRatio: parsePreserveAspectRatio(attributes["preserveAspectRatio"]),
				refX: attributes["refX"],
				refY: attributes["refY"]
			),
			id: id,
			attributes: attrs,
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["x", "y", "width", "height", "viewBox", "preserveAspectRatio", "refX", "refY"])
		)
		symbolElementStack.append(builder)
		let box = attributes["viewBox"].flatMap(parseViewBox)
		pushViewportContext(width: width, height: height, base: viewportContext, viewBox: box)
	}

	private func parseSwitchStart(_ attributes: [String: String]) {
		let attrs = parsePaintAttributes(attributes)
		let id = resolveID(attributes["id"], elementName: "Switch")
		setCurrentParsedElementID(id)
		let builder = SVGElementBuilder(kind: .switch, id: id, attributes: attrs, language: currentLanguage, unknownAttributes: parseUnknownAttributes(attributes, known: []))
		if !patternStack.isEmpty {
			patternElementStack.append(builder)
		} else if !markerStack.isEmpty {
			markerElementStack.append(builder)
		} else if !symbolElementStack.isEmpty {
			symbolElementStack.append(builder)
		} else if inDefs {
			defsElementStack.append(builder)
		} else if !inClipPath && !inMask {
			elementStack.append(builder)
		}
	}

	private func parseLinkStart(_ attributes: [String: String]) {
		let attrs = inText ? beginTextScope(attributes) : parsePaintAttributes(attributes)
		let id = resolveID(attributes["id"], elementName: "A")
		setCurrentParsedElementID(id)
		let builder = SVGElementBuilder(
			kind: .link(
				href: hasOpenLinkAncestor || textScopes.last?.inlineLinkIndex != nil ? nil : parseRawHref(attributes),
				target: attributes["target"] ?? "_self",
				download: attributes["download"],
				ping: attributes["ping"],
				rel: attributes["rel"],
				hreflang: attributes["hreflang"],
				type: attributes["type"],
				referrerPolicy: attributes["referrerpolicy"],
				xlinkTitle: xlinkAttribute("title", in: attributes)
			),
			id: id,
			attributes: attrs,
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["href", "xlink:href", "target", "download", "ping", "rel", "hreflang", "type", "referrerpolicy", "xlink:title"])
		)
		if let textBuilder {
			// A text anchor participates in shaping and character indexing.
			// Its target spans the text fragments up to the matching end tag.
			let index = textScopes.last?.inlineLinkIndex ?? textBuilder.inlineLinks.count
			if index == textBuilder.inlineLinks.count { textBuilder.inlineLinks.append(builder.buildElement()) }
			let scope = SVGTextScope(attributes: attrs, path: textScopes.last?.path, positioning: .empty,
									 start: textBuilder.characterCount, inlineLinkIndex: index)
			textScopes.append(scope)
		} else if !patternStack.isEmpty {
			patternElementStack.append(builder)
		} else if !markerStack.isEmpty {
			markerElementStack.append(builder)
		} else if !symbolElementStack.isEmpty {
			symbolElementStack.append(builder)
		} else if inDefs {
			defsElementStack.append(builder)
		} else if !inClipPath && !inMask {
			elementStack.append(builder)
		}
	}

	private func parseView(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "View")
		setCurrentParsedElementID(id)
		defs.views[id] = SVGViewData(
			id: id,
			viewBox: attributes["viewBox"].flatMap(parseViewBox),
			preserveAspectRatio: parseOptionalPreserveAspectRatio(attributes["preserveAspectRatio"]),
			zoomAndPan: parseZoomAndPan(attributes["zoomAndPan"]),
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["viewBox", "preserveAspectRatio"])
		)
	}

	private func parseUnknownElementStart(_ elementName: String, namespaceURI: String?, attributes: [String: String]) {
		let attrs = parsePaintAttributes(attributes)
		let id = resolveID(attributes["id"], elementName: elementName)
		setCurrentParsedElementID(id)
		let builder = SVGElementBuilder(kind: .unknown(name: elementName, namespaceURI: namespaceURI), id: id, attributes: attrs, language: currentLanguage, unknownAttributes: parseUnknownAttributes(attributes, known: []))
		if !patternStack.isEmpty {
			patternElementStack.append(builder)
		} else if !markerStack.isEmpty {
			markerElementStack.append(builder)
		} else if !symbolElementStack.isEmpty {
			symbolElementStack.append(builder)
		} else if inDefs {
			defsElementStack.append(builder)
		} else if !inClipPath && !inMask {
			elementStack.append(builder)
		}
	}

	private func parseNestedSVGStart(_ attributes: [String: String]) {
		let attrs = parsePaintAttributes(attributes)
		let id = resolveID(attributes["id"], elementName: "SVG")
		setCurrentParsedElementID(id)
		let viewportContext = currentViewportContext
		let width = parseSVGSize(attributes["width"], percentageBasis: .horizontal, context: viewportContext)
		let height = parseSVGSize(attributes["height"], percentageBasis: .vertical, context: viewportContext)
		let builder = SVGElementBuilder(
			kind: .svg(
				x: parseSVGPosition(attributes["x"], percentageBasis: .horizontal, context: viewportContext),
				y: parseSVGPosition(attributes["y"], percentageBasis: .vertical, context: viewportContext),
				width: width,
				height: height,
				viewBox: attributes["viewBox"].flatMap(parseViewBox),
				preserveAspectRatio: parsePreserveAspectRatio(attributes["preserveAspectRatio"])
			),
			id: id,
			attributes: attrs,
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["x", "y", "width", "height", "viewBox", "preserveAspectRatio"])
		)
		if !patternStack.isEmpty {
			patternElementStack.append(builder)
		} else if !markerStack.isEmpty {
			markerElementStack.append(builder)
		} else if !symbolElementStack.isEmpty {
			symbolElementStack.append(builder)
		} else if inDefs {
			defsElementStack.append(builder)
		} else if !inClipPath && !inMask {
			elementStack.append(builder)
		}
		let box = attributes["viewBox"].flatMap(parseViewBox)
		pushViewportContext(width: width, height: height, base: viewportContext, viewBox: box)
	}

	private func parseLinearGradientStart(_ attributes: [String: String]) {
		let units = parseGradientUnits(attributes["gradientUnits"])
		var gradient = SVGLinearGradientDef(
			id: attributes["id"] ?? "",
			x2: defaultLinearGradientX2(units: units),
			gradientUnits: units
		)
		if let v = attributes["x1"] { gradient.x1 = parseGradientCoord(v, units: units, percentageBasis: .horizontal) }
		if let v = attributes["y1"] { gradient.y1 = parseGradientCoord(v, units: units, percentageBasis: .vertical) }
		if let v = attributes["x2"] { gradient.x2 = parseGradientCoord(v, units: units, percentageBasis: .horizontal) }
		if let v = attributes["y2"] { gradient.y2 = parseGradientCoord(v, units: units, percentageBasis: .vertical) }
		if let transform = attributes["gradientTransform"] { gradient.gradientTransform = parseTransform(transform) }
		if let spreadMethod = parseGradientSpreadMethod(attributes["spreadMethod"]) { gradient.spreadMethod = spreadMethod }
		gradient.colorInterpolation = parsePaintAttributes(attributes).colorInterpolation
		gradient.href = parseHref(attributes)
		currentLinearGradient = gradient
		currentGradientStops = []
	}

	private func parseRadialGradientStart(_ attributes: [String: String]) {
		let units = parseGradientUnits(attributes["gradientUnits"])
		var gradient = SVGRadialGradientDef(
			id: attributes["id"] ?? "",
			cx: defaultRadialGradientCX(units: units),
			cy: defaultRadialGradientCY(units: units),
			r: defaultRadialGradientRadius(units: units),
			gradientUnits: units
		)
		if let v = attributes["cx"] { gradient.cx = parseGradientCoord(v, units: units, percentageBasis: .horizontal) }
		if let v = attributes["cy"] { gradient.cy = parseGradientCoord(v, units: units, percentageBasis: .vertical) }
		if let v = attributes["r"], let radius = parseNonnegativeGradientCoord(v, units: units, percentageBasis: .normalizedDiagonal) { gradient.r = radius }
		if let v = attributes["fx"] { gradient.fx = parseGradientCoord(v, units: units, percentageBasis: .horizontal) }
		if let v = attributes["fy"] { gradient.fy = parseGradientCoord(v, units: units, percentageBasis: .vertical) }
		if let v = attributes["fr"], let radius = parseNonnegativeGradientCoord(v, units: units, percentageBasis: .normalizedDiagonal) { gradient.fr = radius }
		if let transform = attributes["gradientTransform"] { gradient.gradientTransform = parseTransform(transform) }
		if let spreadMethod = parseGradientSpreadMethod(attributes["spreadMethod"]) { gradient.spreadMethod = spreadMethod }
		gradient.colorInterpolation = parsePaintAttributes(attributes).colorInterpolation
		gradient.href = parseHref(attributes)
		currentRadialGradient = gradient
		currentGradientStops = []
	}

	private func parsePatternStart(_ attributes: [String: String]) {
		let units = parsePatternUnits(attributes["patternUnits"])
		var pattern = SVGPatternDef(
			id: attributes["id"] ?? "",
			patternUnits: units,
			patternContentUnits: parsePatternContentUnits(attributes["patternContentUnits"]),
			attributes: parsePaintAttributes(attributes),
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["x", "y", "width", "height", "patternUnits", "patternContentUnits", "patternTransform", "viewBox", "preserveAspectRatio", "href", "xlink:href"])
		)
		setCurrentParsedElementID(pattern.id)
		if let v = attributes["x"] { pattern.x = parsePatternTileCoord(v, units: units, percentageBasis: .horizontal) }
		if let v = attributes["y"] { pattern.y = parsePatternTileCoord(v, units: units, percentageBasis: .vertical) }
		if let v = attributes["width"], let width = parseNonnegativePatternTileCoord(v, units: units, percentageBasis: .horizontal) { pattern.width = width }
		if let v = attributes["height"], let height = parseNonnegativePatternTileCoord(v, units: units, percentageBasis: .vertical) { pattern.height = height }
		if let transform = attributes["patternTransform"] { pattern.patternTransform = parseTransform(transform) }
		pattern.viewBox = attributes["viewBox"].flatMap(parseViewBox)
		pattern.preserveAspectRatio = parsePreserveAspectRatio(attributes["preserveAspectRatio"])
		pattern.href = parseHref(attributes)
		patternStack.append(pattern)
	}

	private func parseMarkerStart(_ attributes: [String: String]) {
		let markerWidth = parseMarkerSize(attributes["markerWidth"])
		let markerHeight = parseMarkerSize(attributes["markerHeight"])
		let marker = SVGMarkerDef(
			id: attributes["id"] ?? "",
			refX: attributes["refX"] ?? "0",
			refY: attributes["refY"] ?? "0",
			markerWidth: markerWidth,
			markerHeight: markerHeight,
			markerUnits: parseMarkerUnits(attributes["markerUnits"]),
			orient: parseMarkerOrient(attributes["orient"]),
			viewBox: attributes["viewBox"].flatMap(parseViewBox),
			preserveAspectRatio: parsePreserveAspectRatio(attributes["preserveAspectRatio"]),
			attributes: parsePaintAttributes(attributes),
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["refX", "refY", "markerWidth", "markerHeight", "markerUnits", "orient", "viewBox", "preserveAspectRatio"])
		)
		setCurrentParsedElementID(marker.id)
		markerStack.append(marker)
		pushViewportContext(width: markerWidth, height: markerHeight, base: currentViewportContext, viewBox: attributes["viewBox"].flatMap(parseViewBox))
	}

	private func parseGradientStop(_ attributes: [String: String]) {
		let parsedOffset = attributes["offset"].flatMap(parseGradientStopOffset) ?? 0
		let offset = max(parsedOffset, currentGradientStops.last?.offset ?? 0)
		var style = SVGGradientStopStyle()
		applyGradientStopProperties(attributes, to: &style)
		for properties in authorDeclarations(attributes) {
			applyGradientStopProperties(properties, to: &style)
		}
		currentGradientStops.append(SVGGradientStop(offset: offset, color: style.stopColor.resolved(with: style.currentColor), opacity: style.opacity, stopColor: style.stopColor, currentColor: style.currentColor))
	}

	private func applyGradientStopProperties(_ properties: [String: String], to style: inout SVGGradientStopStyle) {
		if let color = properties["color"] {
			if isInheritKeyword(color) || color.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "currentcolor" {
				style.currentColor = .black
			} else if let parsed = parseColor(color) {
				style.currentColor = parsed
			}
		}
		if let opacity = properties["stop-opacity"].flatMap(parseAlphaValue) {
			style.opacity = opacity
		}
		if let stopColor = properties["stop-color"].flatMap({ parseGradientStopColor($0, opacity: &style.opacity) }) {
			style.stopColor = stopColor
		}
	}

	private func parseGradientStopColor(_ value: String, opacity: inout Double) -> SVGGradientStopColor? {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		switch trimmed.lowercased() {
		case "currentcolor":
			return .currentColor
		case "transparent":
			opacity = 0
			return .color(.black)
		default:
			return parseColor(trimmed).map(SVGGradientStopColor.color)
		}
	}

	private func parseGradientStopOffset(_ value: String) -> Double? {
		parseAlphaValue(value)
	}

	private func parseGradientCoord(_ value: String, units: SVGGradientUnits, percentageBasis: SVGLengthPercentageBasis) -> Double {
		parseGradientCoordValue(value, units: units, percentageBasis: percentageBasis) ?? 0
	}

	private func parseNonnegativeGradientCoord(_ value: String, units: SVGGradientUnits, percentageBasis: SVGLengthPercentageBasis) -> Double? {
		guard let coordinate = parseGradientCoordValue(value, units: units, percentageBasis: percentageBasis), coordinate >= 0 else { return nil }
		return coordinate
	}

	private func parseGradientCoordValue(_ value: String, units: SVGGradientUnits, percentageBasis: SVGLengthPercentageBasis) -> Double? {
		if units == .userSpaceOnUse {
			return parseDimension(value, context: currentViewportContext, percentageBasis: percentageBasis)
		}
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed.hasSuffix("%") {
			return parseNumber(String(trimmed.dropLast())).map { $0 / 100 }
		}
		return parseNumber(trimmed)
	}

	private func parseGradientUnits(_ value: String?) -> SVGGradientUnits {
		value == "userSpaceOnUse" ? .userSpaceOnUse : .objectBoundingBox
	}

	private func parsePatternTileCoord(_ value: String, units: SVGPatternUnits, percentageBasis: SVGLengthPercentageBasis) -> Double {
		parsePatternTileCoordValue(value, units: units, percentageBasis: percentageBasis) ?? 0
	}

	private func parseNonnegativePatternTileCoord(_ value: String, units: SVGPatternUnits, percentageBasis: SVGLengthPercentageBasis) -> Double? {
		guard let coordinate = parsePatternTileCoordValue(value, units: units, percentageBasis: percentageBasis), coordinate >= 0 else { return nil }
		return coordinate
	}

	private func parsePatternTileCoordValue(_ value: String, units: SVGPatternUnits, percentageBasis: SVGLengthPercentageBasis) -> Double? {
		if units == .userSpaceOnUse {
			return parseDimension(value, context: currentViewportContext, percentageBasis: percentageBasis)
		}
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed.hasSuffix("%") {
			return parseNumber(String(trimmed.dropLast())).map { $0 / 100 }
		}
		return parseNumber(trimmed)
	}

	private func parsePatternUnits(_ value: String?) -> SVGPatternUnits {
		value == "userSpaceOnUse" ? .userSpaceOnUse : .objectBoundingBox
	}

	private func parsePatternContentUnits(_ value: String?) -> SVGPatternUnits {
		value == "objectBoundingBox" ? .objectBoundingBox : .userSpaceOnUse
	}

	private func parseMaskCoord(_ value: String, units: SVGMaskUnits, percentageBasis: SVGLengthPercentageBasis) -> Double {
		parseMaskCoordValue(value, units: units, percentageBasis: percentageBasis) ?? 0
	}

	private func parseNonnegativeMaskCoord(_ value: String, units: SVGMaskUnits, percentageBasis: SVGLengthPercentageBasis) -> Double? {
		guard let coordinate = parseMaskCoordValue(value, units: units, percentageBasis: percentageBasis), coordinate >= 0 else { return nil }
		return coordinate
	}

	private func parseMaskCoordValue(_ value: String, units: SVGMaskUnits, percentageBasis: SVGLengthPercentageBasis) -> Double? {
		if units == .userSpaceOnUse {
			return parseDimension(value, context: currentViewportContext, percentageBasis: percentageBasis)
		}
		return parseBoundingBoxCoordinate(value)
	}

	private func filterInterpolation(_ attributes: [String: String], fallback: Bool) -> Bool {
		switch cascadedProperty("color-interpolation-filters", attributes)?.lowercased() {
		case "srgb": false
		case "linearrgb", "auto": true
		default: fallback
		}
	}

	private func filterRegion(_ attributes: [String: String], relative: Bool, defaults: Bool) -> SVGFilterRegion {
		func length(_ key: String, _ basis: SVGLengthPercentageBasis, _ fallback: String) -> Double? {
			guard let value = attributes[key] ?? (defaults ? fallback : nil) else { return nil }
			return relative ? parseBoundingBoxCoordinate(value) :
				parseDimension(value, context: userSpaceContext, percentageBasis: basis)
		}
		return SVGFilterRegion(x: length("x", .horizontal, "-10%"), y: length("y", .vertical, "-10%"),
			width: length("width", .horizontal, "120%"), height: length("height", .vertical, "120%"))
	}

	private func filterStep(_ attributes: [String: String]) -> SVGFilterStep {
		SVGFilterStep(result: attributes["result"]?.trimmingCharacters(in: .whitespacesAndNewlines),
			input: attributes["in"]?.trimmingCharacters(in: .whitespacesAndNewlines),
			linearRGB: filterInterpolation(attributes, fallback: currentFilter?.linearRGB ?? true),
			lightingColor: cascadedProperty("lighting-color", attributes).flatMap { parseColor($0) } ?? .white,
			region: filterRegion(attributes, relative: currentFilter?.primitiveUnits == .objectBoundingBox, defaults: false))
	}

	private func parseFilterRegion(_ attributes: [String: String]) -> Rect? {
		guard parseRawHref(attributes) == nil,
			let x = parseBoundingBoxCoordinate(attributes["x"] ?? "-10%"),
			let y = parseBoundingBoxCoordinate(attributes["y"] ?? "-10%"),
			let width = parseBoundingBoxCoordinate(attributes["width"] ?? "120%"), width >= 0,
			let height = parseBoundingBoxCoordinate(attributes["height"] ?? "120%"), height >= 0
		else { return nil }
		return Rect(x: x, y: y, width: width, height: height)
	}

	private func parseBoundingBoxCoordinate(_ value: String) -> Double? {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed.hasSuffix("%") {
			return parseNumber(String(trimmed.dropLast())).map { $0 / 100 }
		}
		return parseNumber(trimmed)
	}

	private func parseMarkerUnits(_ value: String?) -> SVGMarkerUnits {
		value == "userSpaceOnUse" ? .userSpaceOnUse : .strokeWidth
	}

	private func parseMarkerOrient(_ value: String?) -> SVGMarkerOrient {
		guard let value else { return .angle(0) }
		switch value {
		case "auto":
			return .auto
		case "auto-start-reverse":
			return .autoStartReverse
		default:
			return SVGAngleParser.parse(value).map(SVGMarkerOrient.angle) ?? .angle(0)
		}
	}

	private func parseClipPathUnits(_ value: String?) -> SVGClipPathUnits {
		value == "objectBoundingBox" ? .objectBoundingBox : .userSpaceOnUse
	}

	private func parseFilterUnits(_ value: String?) -> SVGFilterUnits {
		value == "userSpaceOnUse" ? .userSpaceOnUse : .objectBoundingBox
	}

	private func parseFilterPrimitiveUnits(_ value: String?) -> SVGFilterPrimitiveUnits {
		value == "objectBoundingBox" ? .objectBoundingBox : .userSpaceOnUse
	}

	private func parseBlendMode(_ value: String?) -> SVGBlendMode {
		switch value {
		case "darken":
			.darken
		case "multiply":
			.multiply
		case "color-burn":
			.colorBurn
		case "lighten":
			.lighten
		case "screen":
			.screen
		case "color-dodge":
			.colorDodge
		case "overlay":
			.overlay
		case "soft-light":
			.softLight
		case "hard-light":
			.hardLight
		case "difference":
			.difference
		case "exclusion":
			.exclusion
		case "hue":
			.hue
		case "saturation":
			.saturation
		case "color":
			.color
		case "luminosity":
			.luminosity
		default:
			.normal
		}
	}

	private func parseColorMatrix(_ attributes: [String: String]) -> (type: SVGColorMatrixType, values: [Double], isPassThrough: Bool) {
		let type = parseColorMatrixType(attributes["type"])
		guard let value = attributes["values"] else {
			return (type, defaultColorMatrixValues(for: type), false)
		}
		guard let values = SVGListParser.parse(value, itemParser: parseNumber) else {
			return (type, [], true)
		}
		if let expectedCount = colorMatrixValueCount(for: type), values.count != expectedCount {
			return (type, values, true)
		}
		return (type, type == .luminanceToAlpha ? [] : values, false)
	}

	private func parseColorMatrixType(_ value: String?) -> SVGColorMatrixType {
		switch value {
		case "saturate":
			.saturate
		case "hueRotate":
			.hueRotate
		case "luminanceToAlpha":
			.luminanceToAlpha
		default:
			.matrix
		}
	}

	private func defaultColorMatrixValues(for type: SVGColorMatrixType) -> [Double] {
		switch type {
		case .matrix:
			[
				1, 0, 0, 0, 0,
				0, 1, 0, 0, 0,
				0, 0, 1, 0, 0,
				0, 0, 0, 1, 0,
			]
		case .saturate:
			[1]
		case .hueRotate:
			[0]
		case .luminanceToAlpha:
			[]
		}
	}

	private func colorMatrixValueCount(for type: SVGColorMatrixType) -> Int? {
		switch type {
		case .matrix:
			20
		case .saturate, .hueRotate:
			1
		case .luminanceToAlpha:
			nil
		}
	}

	private func parseComponentTransferFunction(_ attributes: [String: String]) -> SVGComponentTransferFunction {
		SVGComponentTransferFunction(
			type: parseComponentTransferFunctionType(attributes["type"]),
			tableValues: attributes["tableValues"].flatMap { SVGListParser.parse($0, itemParser: parseNumber) } ?? [],
			slope: attributes["slope"].flatMap(parseNumber) ?? 1,
			intercept: attributes["intercept"].flatMap(parseNumber) ?? 0,
			amplitude: attributes["amplitude"].flatMap(parseNumber) ?? 1,
			exponent: attributes["exponent"].flatMap(parseNumber) ?? 1,
			offset: attributes["offset"].flatMap(parseNumber) ?? 0
		)
	}

	private func parseComponentTransferFunctionType(_ value: String?) -> SVGComponentTransferFunctionType {
		switch value {
		case "table":
			.table
		case "discrete":
			.discrete
		case "linear":
			.linear
		case "gamma":
			.gamma
		default:
			.identity
		}
	}

	private func setComponentTransferFunction(_ function: SVGComponentTransferFunction, for channel: SVGComponentTransferChannel) {
		guard
			let index = currentComponentTransferIndex,
			var filter = currentFilter,
			filter.primitives.indices.contains(index),
			case .componentTransfer(let input, var functions) = filter.primitives[index]
		else { return }
		functions[channel] = function
		filter.primitives[index] = .componentTransfer(input: input, functions: functions)
		currentFilter = filter
	}

	private func setFilterLightSource(_ lightSource: SVGFilterLightSource) {
		guard
			let index = currentLightingPrimitiveIndex,
			var filter = currentFilter,
			filter.primitives.indices.contains(index)
		else { return }

		switch filter.primitives[index] {
		case .diffuseLighting(let input, let surfaceScale, let diffuseConstant, let kernelUnitLengthX, let kernelUnitLengthY, _):
			filter.primitives[index] = .diffuseLighting(
				input: input,
				surfaceScale: surfaceScale,
				diffuseConstant: diffuseConstant,
				kernelUnitLengthX: kernelUnitLengthX,
				kernelUnitLengthY: kernelUnitLengthY,
				lightSource: lightSource
			)
		case .specularLighting(let input, let surfaceScale, let specularConstant, let specularExponent, let kernelUnitLengthX, let kernelUnitLengthY, _):
			filter.primitives[index] = .specularLighting(
				input: input,
				surfaceScale: surfaceScale,
				specularConstant: specularConstant,
				specularExponent: specularExponent,
				kernelUnitLengthX: kernelUnitLengthX,
				kernelUnitLengthY: kernelUnitLengthY,
				lightSource: lightSource
			)
		default:
			return
		}
		currentFilter = filter
	}

	private func appendMergeNodeInput(_ input: String?) {
		guard
			let index = currentMergePrimitiveIndex,
			var filter = currentFilter,
			filter.primitives.indices.contains(index),
			case .merge(var inputs) = filter.primitives[index]
		else { return }
		inputs.append(input)
		filter.primitives[index] = .merge(inputs: inputs)
		currentFilter = filter
	}

	private func parseCompositeOperator(_ value: String?) -> SVGCompositeOperator {
		switch value {
		case "in":
			.in
		case "out":
			.out
		case "atop":
			.atop
		case "xor":
			.xor
		case "lighter":
			.lighter
		case "arithmetic":
			.arithmetic
		default:
			.over
		}
	}

	private func parseConvolveMatrix(_ attributes: [String: String]) -> (
		orderX: Int,
		orderY: Int,
		kernelMatrix: [Double],
		divisor: Double,
		bias: Double,
		targetX: Int,
		targetY: Int,
		edgeMode: SVGFilterEdgeMode,
		kernelUnitLengthX: Double?,
		kernelUnitLengthY: Double?,
		preserveAlpha: Bool,
		isPassThrough: Bool
	) {
		let order = parseConvolveOrder(attributes["order"])
		let kernelMatrix = attributes["kernelMatrix"].flatMap { SVGListParser.parse($0, itemParser: parseNumber) } ?? []
		let defaultDivisor = defaultConvolveDivisor(kernelMatrix)
		let divisor = attributes["divisor"].flatMap(parseNumber).flatMap { $0 == 0 ? nil : $0 } ?? defaultDivisor
		let kernelUnitLength = parseConvolveKernelUnitLength(attributes["kernelUnitLength"])
		return (
			orderX: order.x,
			orderY: order.y,
			kernelMatrix: kernelMatrix,
			divisor: divisor,
			bias: attributes["bias"].flatMap(parseNumber) ?? 0,
			targetX: parseConvolveTarget(attributes["targetX"], order: order.x),
			targetY: parseConvolveTarget(attributes["targetY"], order: order.y),
			edgeMode: parseConvolveEdgeMode(attributes["edgeMode"]),
			kernelUnitLengthX: kernelUnitLength.x,
			kernelUnitLengthY: kernelUnitLength.y,
			preserveAlpha: attributes["preserveAlpha"] == "true",
			isPassThrough: order.x > Int.max / order.y || kernelMatrix.count != order.x * order.y
		)
	}

	private func parseConvolveOrder(_ value: String?) -> (x: Int, y: Int) {
		guard
			let value,
			let values = SVGListParser.parse(value, itemParser: parseNumber),
			values.count == 1 || values.count == 2
		else {
			return (3, 3)
		}
		let x = truncatedPositiveInteger(values[0])
		let y = truncatedPositiveInteger(values.count == 2 ? values[1] : values[0])
		guard let x, let y else { return (3, 3) }
		return (x, y)
	}

	private func truncatedPositiveInteger(_ value: Double) -> Int? {
		guard let integer = Int(exactly: value.rounded(.towardZero)), integer > 0 else { return nil }
		return integer
	}

	private func defaultConvolveDivisor(_ kernelMatrix: [Double]) -> Double {
		let sum = kernelMatrix.reduce(0, +)
		return sum == 0 ? 1 : sum
	}

	private func parseConvolveTarget(_ value: String?, order: Int) -> Int {
		let defaultValue = order / 2
		guard
			let value,
			let target = SVGIntegerParser.parse(value),
			target >= 0,
			target < order
		else {
			return defaultValue
		}
		return target
	}

	private func parseConvolveEdgeMode(_ value: String?) -> SVGFilterEdgeMode {
		switch value {
		case "wrap":
			.wrap
		case "none":
			.none
		default:
			.duplicate
		}
	}

	private func parseConvolveKernelUnitLength(_ value: String?) -> (x: Double?, y: Double?) {
		parsePositiveNumberOptionalNumber(value)
	}

	private func parsePositiveNumberOptionalNumber(_ value: String?) -> (x: Double?, y: Double?) {
		guard
			let value,
			let values = SVGListParser.parse(value, itemParser: parseNumber),
			values.count == 1 || values.count == 2
		else {
			return (nil, nil)
		}
		let x = values[0]
		let y = values.count == 2 ? values[1] : values[0]
		guard x > 0, y > 0 else { return (nil, nil) }
		return (x, y)
	}

	private func parseNonNegativeNumberOptionalNumber(_ value: String?, defaultValue: Double) -> (first: Double, second: Double) {
		guard
			let value,
			let values = SVGListParser.parse(value, itemParser: parseNumber),
			values.count == 1 || values.count == 2
		else {
			return (defaultValue, defaultValue)
		}
		let first = values[0]
		let second = values.count == 2 ? values[1] : values[0]
		guard first >= 0, second >= 0 else { return (defaultValue, defaultValue) }
		return (first, second)
	}

	private func parseNonNegativeInteger(_ value: String?, defaultValue: Int) -> Int {
		guard
			let value,
			let integer = SVGIntegerParser.parse(value),
			integer >= 0
		else {
			return defaultValue
		}
		return integer
	}

	private func parseNonNegativeNumber(_ value: String) -> Double? {
		guard let number = parseNumber(value), number >= 0 else { return nil }
		return number
	}

	private func parseFilterChannelSelector(_ value: String?) -> SVGFilterChannelSelector {
		switch value {
		case "R":
			.red
		case "G":
			.green
		case "B":
			.blue
		default:
			.alpha
		}
	}

	private func parseMorphologyOperator(_ value: String?) -> SVGMorphologyOperator {
		value == "dilate" ? .dilate : .erode
	}

	private func parseTurbulenceStitchTiles(_ value: String?) -> SVGTurbulenceStitchTiles {
		value == "stitch" ? .stitch : .noStitch
	}

	private func parseTurbulenceType(_ value: String?) -> SVGTurbulenceType {
		value == "fractalNoise" ? .fractalNoise : .turbulence
	}

	private func parseCrossOriginMode(_ value: String?) -> SVGCrossOriginMode? {
		switch value {
		case "", "anonymous":
			.anonymous
		case "use-credentials":
			.useCredentials
		default:
			nil
		}
	}

	private func parseFilterEdgeMode(_ value: String?) -> SVGFilterEdgeMode {
		switch value {
		case "duplicate":
			.duplicate
		case "wrap":
			.wrap
		default:
			.none
		}
	}

	private func parseMaskUnits(_ value: String?) -> SVGMaskUnits {
		value == "userSpaceOnUse" ? .userSpaceOnUse : .objectBoundingBox
	}

	private func parseMaskContentUnits(_ value: String?) -> SVGMaskUnits {
		value == "objectBoundingBox" ? .objectBoundingBox : .userSpaceOnUse
	}

	private func parseGradientSpreadMethod(_ value: String?) -> SVGGradientSpreadMethod? {
		switch value {
		case "pad":
			.pad
		case "reflect":
			.reflect
		case "repeat":
			.repeat
		default:
			nil
		}
	}

	private func defaultLinearGradientX2(units: SVGGradientUnits) -> Double {
		switch units {
		case .objectBoundingBox:
			1
		case .userSpaceOnUse:
			SVGLengthPercentageBasis.horizontal.referenceDistance(in: currentViewportContext)
		}
	}

	private func defaultRadialGradientCX(units: SVGGradientUnits) -> Double {
		switch units {
		case .objectBoundingBox:
			0.5
		case .userSpaceOnUse:
			SVGLengthPercentageBasis.horizontal.referenceDistance(in: currentViewportContext) / 2
		}
	}

	private func defaultRadialGradientCY(units: SVGGradientUnits) -> Double {
		switch units {
		case .objectBoundingBox:
			0.5
		case .userSpaceOnUse:
			SVGLengthPercentageBasis.vertical.referenceDistance(in: currentViewportContext) / 2
		}
	}

	private func defaultRadialGradientRadius(units: SVGGradientUnits) -> Double {
		switch units {
		case .objectBoundingBox:
			0.5
		case .userSpaceOnUse:
			SVGLengthPercentageBasis.normalizedDiagonal.referenceDistance(in: currentViewportContext) / 2
		}
	}

	private func parseHref(_ attributes: [String: String]) -> String? {
		guard let raw = attributes["href"] ?? xlinkAttribute("href", in: attributes), let reference = SVGURLParser.parse(raw) else { return nil }
		return reference.localFragmentID ?? reference.rawValue
	}

	private func parseRawHref(_ attributes: [String: String]) -> String? {
		guard let raw = attributes["href"] ?? xlinkAttribute("href", in: attributes), let reference = SVGURLParser.parse(raw) else { return nil }
		return reference.rawValue
	}

	private func parseUse(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "Use")
		setCurrentParsedElementID(id)
		let href = parseHref(attributes) ?? ""
		let viewportContext = currentViewportContext
		appendElement(.use(SVGUseData(
			id: id,
			href: href,
			x: parseSVGPosition(attributes["x"], percentageBasis: .horizontal, context: viewportContext),
			y: parseSVGPosition(attributes["y"], percentageBasis: .vertical, context: viewportContext),
			width: parseUseSize(attributes["width"], percentageBasis: .horizontal, context: viewportContext),
			height: parseUseSize(attributes["height"], percentageBasis: .vertical, context: viewportContext),
			attributes: parsePaintAttributes(attributes),
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["href", "xlink:href", "x", "y", "width", "height"])
		)))
	}

	private func parseImage(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "Image")
		setCurrentParsedElementID(id)
		let href = (attributes["href"] ?? xlinkAttribute("href", in: attributes)).flatMap { SVGURLParser.parse($0)?.rawValue } ?? ""
		let geometry = parseBasicShapeGeometryProperties(attributes)
		let image = SVGImageData(id: id,
			x: dimension(geometry["x"], percentageBasis: .horizontal),
			y: dimension(geometry["y"], percentageBasis: .vertical),
			width: nonnegativeDimension(geometry["width"], percentageBasis: .horizontal),
			height: nonnegativeDimension(geometry["height"], percentageBasis: .vertical),
			href: href, attributes: parsePaintAttributes(attributes), language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes,
				known: ["href", "xlink:href", "x", "y", "width", "height", "preserveAspectRatio"]),
			preserveAspectRatio: parsePreserveAspectRatio(attributes["preserveAspectRatio"]))
		appendElement(.image(image))
	}

	// Only literal, directly contained XHTML blocks are painted. Do not
	// attach a browser, follow a resource, or interpret event source.
	private func parseForeignBlock(_ element: SVGParsedElement, attributes: [String: String]) {
		guard element.namespaceURI == "http://www.w3.org/1999/xhtml",
			  ["body", "div", "section", "article", "header", "footer", "main", "aside"].contains(element.localName),
			  let parent = parsedElementStack.dropLast().last, parent.role != .skipped,
			  let container = currentOpenContainerBuilder, case .foreignObject = container.kind else { return }
		let body: SVGForeignBlock?
		if parent.isSVGElement, parent.localName == "foreignObject" { body = nil }
		else if let index = parent.blockIndex, container.blocks.indices.contains(index),
				container.blocks[index].isBody, element.localName != "body" {
			body = container.blocks[index]
		} else { return }

		var style: [String: String] = [:]
		for declarations in authorDeclarations(attributes) {
			if declarations["background"] != nil { style["background-color"] = nil }
			style.merge(declarations) { _, rhs in rhs }
		}
		guard style["display"] != "none" else { return }
		let color = (style["background-color"] ?? style["background"]).flatMap(parseColor)
		let alpha = style["visibility"] == "hidden" ? 0 : (style["opacity"].flatMap(parseAlphaValue) ?? 1)
		let inherited = body?.font ?? SVGTextStyle()
		var font = inherited.inherited
		font.apply(style, parent: inherited, viewport: currentViewportContext)
		font.applySizeAdjustment(style["font-size-adjust"], parent: inherited)
		let isBody = element.localName == "body"
		parsedElementStack[parsedElementStack.count - 1].blockIndex = container.blocks.count
		container.blocks.append(.init(width: style["width"] ?? "auto", height: style["height"] ?? "auto",
			color: color ?? .clear, opacity: alpha * (body?.opacity ?? 1),
			foreground: style["color"].flatMap(parseColor) ?? body?.foreground ?? .black, font: font,
			isBody: isBody, inBody: body != nil, margin: style["margin"] ?? (isBody ? "8px" : "0"),
			beforeChild: container.children.count))
	}

	private func parseForeignObjectStart(_ attributes: [String: String]) {
		let attrs = parsePaintAttributes(attributes)
		let id = resolveID(attributes["id"], elementName: "ForeignObject")
		setCurrentParsedElementID(id)
		let geometry = parseBasicShapeGeometryProperties(attributes)
		let builder = SVGElementBuilder(
			kind: .foreignObject(
				x: dimension(geometry["x"], percentageBasis: .horizontal),
				y: dimension(geometry["y"], percentageBasis: .vertical),
				width: nonnegativeDimension(geometry["width"], percentageBasis: .horizontal),
				height: nonnegativeDimension(geometry["height"], percentageBasis: .vertical)
			),
			id: id,
			attributes: attrs,
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["x", "y", "width", "height"])
		)
		if !patternStack.isEmpty {
			patternElementStack.append(builder)
		} else if !markerStack.isEmpty {
			markerElementStack.append(builder)
		} else if !symbolElementStack.isEmpty {
			symbolElementStack.append(builder)
		} else if inDefs {
			defsElementStack.append(builder)
		} else if !inClipPath && !inMask {
			elementStack.append(builder)
		}
	}

	private func xlinkAttribute(_ localName: String, in attributes: [String: String]) -> String? {
		attributes["xlink:\(localName)"]
	}

	private func parseTextStart(_ attributes: [String: String]) {
		inText = true
		let whiteSpace = parseTextWhiteSpace(attributes) ?? .normal
		xmlSpaceStack = [parseTextWhitespaceMode(attributes, inherited: .default)]
		let attrs = parsePaintAttributes(attributes)
		let id = resolveID(attributes["id"], elementName: "Text")
		setCurrentParsedElementID(id)
		let xValues = parseTextCoordinateList(attributes["x"], percentageBasis: .horizontal) ?? [0]
		let yValues = parseTextCoordinateList(attributes["y"], percentageBasis: .vertical) ?? [0]
		let dxValues = parseTextCoordinateList(attributes["dx"], percentageBasis: .horizontal) ?? []
		let dyValues = parseTextCoordinateList(attributes["dy"], percentageBasis: .vertical) ?? []
		let rotateValues = parseTextRotateList(attributes["rotate"]) ?? []
		textBuilder = SVGTextBuilder(
			id: id,
			x: xValues.first ?? 0,
			y: yValues.first ?? 0,
			xValues: xValues,
			yValues: yValues,
			dxValues: dxValues,
			dyValues: dyValues,
			rotateValues: rotateValues,
			fontSize: attrs.textStyle.size ?? 16,
			fontFamily: attrs.textStyle.family ?? "",
			fontWeight: attrs.textStyle.weight ?? "normal",
			textAnchor: parseTextAnchor(attrs.textStyle.anchor),
			dominantBaseline: parseTextDominantBaseline(attrs.textStyle.baseline) ?? .auto,
			whiteSpace: whiteSpace,
			attributes: attrs,
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["x", "y", "dx", "dy", "rotate", "font-size", "font-family", "font-weight", "text-anchor", "dominant-baseline", "white-space"])
		)
	}

	private func parseTextPathStart(_ attributes: [String: String]) {
		let paint = beginTextScope(attributes)
		let path = SVGTextPathData(
			path: attributes["path"],
			href: parseRawHref(attributes),
			startOffset: attributes["startOffset"] ?? "0",
			method: parseTextPathMethod(attributes["method"]),
			spacing: parseTextPathSpacing(attributes["spacing"]),
			side: parseTextPathSide(attributes["side"]),
			textAnchor: parseOptionalTextAnchor(cascadedProperty("text-anchor", attributes)),
			dominantBaseline: parseTextDominantBaseline(cascadedProperty("dominant-baseline", attributes)),
			alignmentBaseline: parseTextAlignmentBaseline(cascadedProperty("alignment-baseline", attributes)),
			whiteSpace: parseTextWhiteSpace(attributes),
			attributes: paint,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["path", "href", "xlink:href", "startOffset", "method", "spacing", "side", "text-anchor", "dominant-baseline", "alignment-baseline", "white-space"])
		)
		let scope = SVGTextScope(attributes: paint, path: path, positioning: .empty,
								 start: textBuilder?.characterCount ?? 0, inlineLinkIndex: textScopes.last?.inlineLinkIndex)
		textScopes.append(scope)
	}

	private func parseAnimate(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "Animate")
		setCurrentParsedElementID(id)
		let target: SVGAnimationTarget?
		if let href = parseRawHref(attributes) {
			target = .href(href)
		} else {
			target = currentAnimationParent()
		}
		animations.append(.animate(SVGAnimateData(
			id: id,
			target: target,
			attributeName: attributes["attributeName"],
			fromValue: attributes["from"],
			toValue: attributes["to"],
			byValue: attributes["by"],
			timing: parseAnimationTiming(attributes),
			valueControl: parseAnimationValueControl(attributes),
			addition: parseAnimationAddition(attributes),
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["href", "xlink:href", "attributeName", "from", "to", "by"], union: Self.animationTimingAttributeNames.union(Self.animationValueControlAttributeNames).union(Self.animationAdditionAttributeNames))
		)))
	}

	private func parseAnimateMotion(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "AnimateMotion")
		setCurrentParsedElementID(id)
		let target: SVGAnimationTarget?
		if let href = parseRawHref(attributes) {
			target = .href(href)
		} else {
			target = currentAnimationParent()
		}
		animations.append(.animateMotion(SVGAnimateMotionData(
			id: id,
			target: target,
			path: attributes["path"],
			keyPoints: attributes["keyPoints"],
			rotate: attributes["rotate"],
			origin: attributes["origin"],
			fromValue: attributes["from"],
			toValue: attributes["to"],
			byValue: attributes["by"],
			timing: parseAnimationTiming(attributes),
			valueControl: parseAnimationValueControl(attributes),
			addition: parseAnimationAddition(attributes),
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["href", "xlink:href", "path", "keyPoints", "rotate", "origin", "from", "to", "by"], union: Self.animationTimingAttributeNames.union(Self.animationValueControlAttributeNames).union(Self.animationAdditionAttributeNames))
		)))
		animateMotionIndexStack.append(animations.count - 1)
	}

	private func parseAnimateTransform(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "AnimateTransform")
		setCurrentParsedElementID(id)
		let target: SVGAnimationTarget?
		if let href = parseRawHref(attributes) {
			target = .href(href)
		} else {
			target = currentAnimationParent()
		}
		animations.append(.animateTransform(SVGAnimateTransformData(
			id: id,
			target: target,
			attributeName: attributes["attributeName"],
			type: attributes["type"] ?? "translate",
			fromValue: attributes["from"],
			toValue: attributes["to"],
			byValue: attributes["by"],
			timing: parseAnimationTiming(attributes),
			valueControl: parseAnimationValueControl(attributes),
			addition: parseAnimationAddition(attributes),
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["href", "xlink:href", "attributeName", "type", "from", "to", "by"], union: Self.animationTimingAttributeNames.union(Self.animationValueControlAttributeNames).union(Self.animationAdditionAttributeNames))
		)))
	}

	private func parseSet(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "Set")
		setCurrentParsedElementID(id)
		let target: SVGAnimationTarget?
		if let href = parseRawHref(attributes) {
			target = .href(href)
		} else {
			target = currentAnimationParent()
		}
		animations.append(.set(SVGSetData(
			id: id,
			target: target,
			attributeName: attributes["attributeName"],
			toValue: attributes["to"],
			timing: parseAnimationTiming(attributes),
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["href", "xlink:href", "attributeName", "to"], union: Self.animationTimingAttributeNames)
		)))
	}

	private func parseDiscard(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "Discard")
		setCurrentParsedElementID(id)
		let target: SVGAnimationTarget?
		if let raw = attributes["href"], let reference = SVGURLParser.parse(raw) {
			target = .href(reference.rawValue)
		} else {
			target = currentAnimationParent()
		}
		animations.append(.discard(SVGDiscardData(
			id: id,
			target: target,
			begin: attributes["begin"] ?? "0s",
			timing: parseAnimationTiming(attributes),
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["href"], union: Self.animationTimingAttributeNames)
		)))
	}

	private func parseMPath(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "MPath")
		setCurrentParsedElementID(id)
		guard let index = animateMotionIndexStack.last, case .animateMotion(let motion) = animations[index] else { return }
		let mpath = SVGMPathData(
			id: id,
			href: parseRawHref(attributes),
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["href", "xlink:href"])
		)
		animations[index] = .animateMotion(SVGAnimateMotionData(
			id: motion.id,
			target: motion.target,
			path: motion.path,
			keyPoints: motion.keyPoints,
			rotate: motion.rotate,
			origin: motion.origin,
			mpath: mpath,
			fromValue: motion.fromValue,
			toValue: motion.toValue,
			byValue: motion.byValue,
			timing: motion.timing,
			valueControl: motion.valueControl,
			addition: motion.addition,
			language: motion.language,
			unknownAttributes: motion.unknownAttributes
		))
	}

	private func parseScriptStart(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "Script")
		setCurrentParsedElementID(id)
		currentScript = SVGScriptBuilder(
			id: id,
			href: parseRawHref(attributes),
			type: attributes["type"] ?? "application/ecmascript",
			crossOrigin: attributes["crossorigin"],
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: ["href", "xlink:href", "type", "crossorigin"])
		)
		characterBuffer = ""
	}

	private func finalizeScript() {
		guard let currentScript else { return }
		scripts.append(SVGScriptData(
			id: currentScript.id,
			href: currentScript.href,
			type: currentScript.type,
			crossOrigin: currentScript.crossOrigin,
			content: characterBuffer,
			language: currentScript.language,
			unknownAttributes: currentScript.unknownAttributes
		))
		self.currentScript = nil
		characterBuffer = ""
	}

	private func parseAnimationAddition(_ attributes: [String: String]) -> SVGAnimationAdditionData {
		SVGAnimationAdditionData(
			additive: attributes["additive"].map(parseAnimationAdditive) ?? .replace,
			accumulate: attributes["accumulate"].map(parseAnimationAccumulate) ?? .none
		)
	}

	private func parseAnimationAdditive(_ value: String) -> SVGAnimationAdditive {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		switch trimmed {
		case "replace":
			return .replace
		case "sum":
			return .sum
		default:
			return .unresolved(trimmed)
		}
	}

	private func parseAnimationAccumulate(_ value: String) -> SVGAnimationAccumulate {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		switch trimmed {
		case "none":
			return .none
		case "sum":
			return .sum
		default:
			return .unresolved(trimmed)
		}
	}

	private func parseAnimationValueControl(_ attributes: [String: String]) -> SVGAnimationValueControlData {
		SVGAnimationValueControlData(
			calcMode: attributes["calcMode"].map(parseAnimationCalcMode),
			values: attributes["values"].map(parseAnimationValueList),
			keyTimes: attributes["keyTimes"].map(parseAnimationKeyTimes),
			keySplines: attributes["keySplines"].map(parseAnimationKeySplines)
		)
	}

	private func parseAnimationCalcMode(_ value: String) -> SVGAnimationCalcMode {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		switch trimmed {
		case "discrete":
			return .discrete
		case "linear":
			return .linear
		case "paced":
			return .paced
		case "spline":
			return .spline
		default:
			return .unresolved(trimmed)
		}
	}

	private func parseAnimationValueList(_ value: String) -> [String] {
		var values = value.split(separator: ";", omittingEmptySubsequences: false)
			.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
		if values.last == "" {
			_ = values.popLast()
		}
		return values
	}

	private func parseAnimationKeyTimes(_ value: String) -> SVGAnimationKeyTimes {
		let rawValues = parseAnimationValueList(value)
		var times: [Double] = []
		for rawValue in rawValues {
			guard let time = SVGNumberParser.parse(rawValue), (0...1).contains(time) else {
				return .unresolved(rawValues)
			}
			times.append(time)
		}
		return .values(times)
	}

	private func parseAnimationKeySplines(_ value: String) -> SVGAnimationKeySplines {
		let rawValues = parseAnimationValueList(value)
		var splines: [SVGAnimationKeySpline] = []
		for rawValue in rawValues {
			guard let coordinates = SVGListParser.parse(rawValue, itemParser: SVGNumberParser.parse), coordinates.count == 4 else {
				return .unresolved(rawValues)
			}
			guard coordinates.allSatisfy({ (0...1).contains($0) }) else {
				return .unresolved(rawValues)
			}
			splines.append(SVGAnimationKeySpline(x1: coordinates[0], y1: coordinates[1], x2: coordinates[2], y2: coordinates[3]))
		}
		return .values(splines)
	}

	private func parseAnimationTiming(_ attributes: [String: String]) -> SVGAnimationTimingData {
		SVGAnimationTimingData(
			begin: parseAnimationTimeList(attributes["begin"], defaultValue: [.clock(rawValue: "0s", seconds: 0)]),
			dur: attributes["dur"].map(parseAnimationTimeValue) ?? .indefinite,
			end: parseAnimationTimeList(attributes["end"], defaultValue: []),
			min: attributes["min"].map(parseAnimationTimeValue) ?? .clock(rawValue: "0s", seconds: 0),
			max: attributes["max"].flatMap(parseAnimationTimeValue),
			restart: attributes["restart"].map(parseAnimationRestart) ?? .always,
			repeatCount: attributes["repeatCount"].map(parseAnimationRepeatCount),
			repeatDur: attributes["repeatDur"].map(parseAnimationTimeValue),
			freezesAtEnd: attributes["fill"] == "freeze"
		)
	}

	private func parseAnimationTimeList(_ value: String?, defaultValue: [SVGAnimationTimeValue]) -> [SVGAnimationTimeValue] {
		guard let value else { return defaultValue }
		let values = value.split(separator: ";", omittingEmptySubsequences: false)
			.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
			.filter { !$0.isEmpty }
			.map(parseAnimationTimeValue)
		return values.isEmpty ? defaultValue : values
	}

	private func parseAnimationTimeValue(_ value: String) -> SVGAnimationTimeValue {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed == "indefinite" {
			return .indefinite
		}
		if trimmed == "media" {
			return .media
		}
		// Browser SVG timing accepts fractional offsets such as ".5s"
		// even though a standalone SMIL clock requires the leading zero.
		let clock = trimmed.hasPrefix(".") ? "0" + trimmed : trimmed
		if let seconds = SVGClockValueParser.parse(clock), seconds.isFinite {
			return .clock(rawValue: trimmed, seconds: seconds)
		}
		return .unresolved(trimmed)
	}

	private func parseAnimationRestart(_ value: String) -> SVGAnimationRestart {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		switch trimmed {
		case "always":
			return .always
		case "whenNotActive":
			return .whenNotActive
		case "never":
			return .never
		default:
			return .unresolved(trimmed)
		}
	}

	private func parseAnimationRepeatCount(_ value: String) -> SVGAnimationRepeatCount {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed == "indefinite" {
			return .indefinite
		}
		if let count = SVGNumberParser.parse(trimmed), count > 0 {
			return .number(rawValue: trimmed, value: count)
		}
		return .unresolved(trimmed)
	}

	private func parseTextSpanPositioning(_ attributes: [String: String]) -> SVGTextSpanPositioning {
		SVGTextSpanPositioning(
			xValues: parseTextCoordinateList(attributes["x"], percentageBasis: .horizontal) ?? [],
			yValues: parseTextCoordinateList(attributes["y"], percentageBasis: .vertical) ?? [],
			dxValues: parseTextCoordinateList(attributes["dx"], percentageBasis: .horizontal) ?? [],
			dyValues: parseTextCoordinateList(attributes["dy"], percentageBasis: .vertical) ?? [],
			rotateValues: parseTextRotateList(attributes["rotate"]) ?? [],
			textAnchor: parseOptionalTextAnchor(cascadedProperty("text-anchor", attributes)),
			dominantBaseline: parseTextDominantBaseline(cascadedProperty("dominant-baseline", attributes)),
			alignmentBaseline: parseTextAlignmentBaseline(cascadedProperty("alignment-baseline", attributes)),
			whiteSpace: parseTextWhiteSpace(attributes),
			unknownAttributes: parseUnknownAttributes(attributes, known: ["x", "y", "dx", "dy", "rotate", "text-anchor", "dominant-baseline", "alignment-baseline", "white-space"])
		)
	}

	private func parseTextCoordinateList(_ value: String?, percentageBasis: SVGLengthPercentageBasis) -> [Double]? {
		guard let value else { return nil }
		return SVGListParser.parse(value) { token in
			parseDimension(token, context: currentViewportContext, percentageBasis: percentageBasis)
		}
	}

	private func parseTextRotateList(_ value: String?) -> [Double]? {
		guard let value else { return nil }
		return SVGListParser.parse(value, itemParser: parseNumber)
	}

	private func parseTitleStart(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "Title")
		setCurrentParsedElementID(id)
		let parent = currentDescriptiveParent()
		currentTitle = SVGTitleBuilder(
			id: id,
			parentID: parent.id,
			isRootTitle: parent.isRoot,
			language: parseDescriptiveLanguage(attributes),
			unknownAttributes: parseUnknownAttributes(attributes, known: []),
			xmlSpaceMode: parseXMLSpace(attributes["xml:space"], inherited: .default)
		)
	}

	private func finalizeTitle() {
		guard let currentTitle else { return }
		let text = normalizeTextWhitespace(characterBuffer, mode: currentTitle.xmlSpaceMode)
		let title = SVGTitleData(id: currentTitle.id, text: text, language: currentTitle.language, unknownAttributes: currentTitle.unknownAttributes)
		if currentTitle.isRootTitle {
			rootTitles.append(title)
		} else if let parentID = currentTitle.parentID {
			elementTitles[parentID, default: []].append(title)
		}
		self.currentTitle = nil
		characterBuffer = ""
	}

	private func parseDescriptionStart(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "Desc")
		setCurrentParsedElementID(id)
		let parent = currentDescriptiveParent()
		currentDescription = SVGDescriptionBuilder(
			id: id,
			parentID: parent.id,
			isRootDescription: parent.isRoot,
			language: parseDescriptiveLanguage(attributes),
			unknownAttributes: parseUnknownAttributes(attributes, known: []),
			xmlSpaceMode: parseXMLSpace(attributes["xml:space"], inherited: .default)
		)
	}

	private func finalizeDescription() {
		guard let currentDescription else { return }
		let text = normalizeTextWhitespace(characterBuffer, mode: currentDescription.xmlSpaceMode)
		let description = SVGDescriptionData(id: currentDescription.id, text: text, language: currentDescription.language, unknownAttributes: currentDescription.unknownAttributes)
		if currentDescription.isRootDescription {
			rootDescriptions.append(description)
		} else if let parentID = currentDescription.parentID {
			elementDescriptions[parentID, default: []].append(description)
		}
		self.currentDescription = nil
		characterBuffer = ""
	}

	private func parseMetadataStart(_ attributes: [String: String]) {
		let id = resolveID(attributes["id"], elementName: "Metadata")
		setCurrentParsedElementID(id)
		let parent = currentDescriptiveParent()
		currentMetadata = SVGMetadataBuilder(
			id: id,
			parentID: parent.id,
			isRootMetadata: parent.isRoot,
			language: currentLanguage,
			unknownAttributes: parseUnknownAttributes(attributes, known: [])
		)
	}

	private func appendMetadataElement(parsedElement: SVGParsedElement, qualifiedName: String, attributes: [String: String]) {
		appendMetadataTextFromBuffer()
		let builder = SVGMetadataElementBuilder(
			name: qualifiedName,
			localName: parsedElement.localName,
			namespaceURI: parsedElement.namespaceURI,
			attributes: attributes.filter { name, _ in !name.isNamespaceDeclaration }
		)
		currentMetadata?.elementStack.append(builder)
	}

	private func finalizeMetadataElement(parsedElement: SVGParsedElement) {
		appendMetadataTextFromBuffer()
		guard let currentMetadata, !currentMetadata.elementStack.isEmpty else { return }
		let builder = currentMetadata.elementStack.removeLast()
		let node = SVGMetadataNode.element(builder.build())
		if let parent = currentMetadata.elementStack.last {
			parent.children.append(node)
		} else {
			currentMetadata.children.append(node)
		}
	}

	private func appendMetadataTextFromBuffer() {
		let text = normalizeDefaultTextWhitespace(characterBuffer)
		characterBuffer = ""
		guard !text.isEmpty, let currentMetadata else { return }
		let node = SVGMetadataNode.text(text)
		if let parent = currentMetadata.elementStack.last {
			parent.children.append(node)
		} else {
			currentMetadata.children.append(node)
		}
	}

	private func finalizeMetadata() {
		appendMetadataTextFromBuffer()
		guard let currentMetadata else { return }
		let metadata = SVGMetadataData(id: currentMetadata.id, language: currentMetadata.language, unknownAttributes: currentMetadata.unknownAttributes, children: currentMetadata.children)
		if currentMetadata.isRootMetadata {
			rootMetadata.append(metadata)
		} else if let parentID = currentMetadata.parentID {
			elementMetadata[parentID, default: []].append(metadata)
		}
		self.currentMetadata = nil
		characterBuffer = ""
	}

	private func beginTextScope(_ attributes: [String: String]) -> SVGPaintAttributes {
		appendBufferedTextSpan(language: parentLanguageForCurrentElement)
		xmlSpaceStack.append(parseTextWhitespaceMode(attributes, inherited: currentXMLSpaceMode))
		var paint = parsePaintAttributes(attributes)
		if let parent = textScopes.last {
			if parent.attributes.display == .none { paint.display = .none }
			paint.opacity *= parent.attributes.opacity
		}
		return paint
	}

	private func parseTSpanStart(_ attributes: [String: String]) {
		let paint = beginTextScope(attributes)
		let scope = SVGTextScope(attributes: paint, path: textScopes.last?.path,
								 positioning: parseTextSpanPositioning(attributes), start: textBuilder?.characterCount ?? 0,
								 inlineLinkIndex: textScopes.last?.inlineLinkIndex)
		textScopes.append(scope)
	}

	private func finalizeTextScope() {
		appendBufferedTextSpan(language: currentLanguage)
		_ = textScopes.popLast()
		if xmlSpaceStack.count > 1 { xmlSpaceStack.removeLast() }
	}

	private func finalizeText() {
		appendBufferedTextSpan(language: currentLanguage)

		if let textBuilder {
			let fontSize = textBuilder.fontSize
			var text = SVGTextData(
				id: textBuilder.id,
				x: textBuilder.x,
				y: textBuilder.y,
				xValues: textBuilder.xValues,
				yValues: textBuilder.yValues,
				dxValues: textBuilder.dxValues,
				dyValues: textBuilder.dyValues,
				rotateValues: textBuilder.rotateValues,
				fontSize: fontSize,
				fontFamily: textBuilder.fontFamily,
				fontWeight: textBuilder.fontWeight,
				textAnchor: textBuilder.textAnchor,
				dominantBaseline: textBuilder.dominantBaseline,
				whiteSpace: textBuilder.whiteSpace,
				attributes: textBuilder.attributes,
				spans: textBuilder.spans,
				language: textBuilder.language,
				unknownAttributes: textBuilder.unknownAttributes
			)
			text.inlineLinks = textBuilder.inlineLinks
			appendElement(.text(text))
		}
		textBuilder = nil
		inText = false
		textScopes = []
		xmlSpaceStack = [.default]
	}

	/// Descendants consume character slots even when they override a value.
	/// Absolute and relative coordinates can resume from outer lists. Only
	/// the innermost rotate list repeats its final entry past the list end.
	private func spanPositioning(at start: Int, count: Int) -> SVGTextSpanPositioning {
		guard let scope = textScopes.last else { return .empty }
		let own = scope.positioning
		if textScopes.count == 1, start == scope.start { return own }
		let scopes = textScopes.reversed()
		func values(_ key: KeyPath<SVGTextSpanPositioning, [Double]>, repeats: Bool = false) -> [Double] {
			var result = [Double]()
			for context in scopes {
				let list = context.positioning[keyPath: key]
				guard !list.isEmpty else { continue }
				let offset = start - context.start
				if repeats {
					return Array(list.dropFirst(min(offset, list.count - 1)).prefix(count))
				}
				let remaining = list.dropFirst(offset + result.count)
				result.append(contentsOf: remaining.prefix(count - result.count))
				if result.count == count { break }
			}
			return result
		}
		return SVGTextSpanPositioning(
			xValues: values(\.xValues), yValues: values(\.yValues),
			dxValues: values(\.dxValues), dyValues: values(\.dyValues), rotateValues: values(\.rotateValues, repeats: true),
			textAnchor: scopes.lazy.compactMap(\.positioning.textAnchor).first,
			dominantBaseline: scopes.lazy.compactMap(\.positioning.dominantBaseline).first,
			alignmentBaseline: scopes.lazy.compactMap(\.positioning.alignmentBaseline).first,
			whiteSpace: own.whiteSpace, unknownAttributes: own.unknownAttributes
		)
	}

	private func appendBufferedTextSpan(language: String?) {
		let buffer = characterBuffer
		characterBuffer = ""
		guard let textBuilder, !buffer.isEmpty else { return }
		let text = normalizeTextWhitespace(buffer, mode: currentXMLSpaceMode)
		// In SVG text layout XML line breaks and tabs become spaces even
		// when CSS preserves repeated spaces. XML attributes remain available
		// through SVGTextSpan.text with the parser's original normalization.
		let attributes = textScopes.last?.attributes
		let style = (attributes ?? textBuilder.attributes).textStyle
		let mapped = normalizePreservedTextWhitespace(buffer)
		var layout = style.preserveSpaces ? mapped : normalizeDefaultTextWhitespace(mapped)
		// A wrapping whitespace-only node has no inline content box.
		if style.spacing == .wrapping && mapped.allSatisfy({ $0 == " " }) { layout = "" }
		let leading = !style.preserveSpaces && mapped.first == " "
		let trailing = !style.preserveSpaces && mapped.last == " "
		let pending = textBuilder.pendingSpace
		let displayed = (attributes ?? textBuilder.attributes).display != .none
		let positioning = spanPositioning(at: textBuilder.characterCount, count: layout.count + 2)
		if displayed {
			if layout.isEmpty {
				if trailing && pending == nil { textBuilder.pendingSpace = .standalone }
			} else {
				textBuilder.pendingSpace = trailing ? .trailing : nil
			}
		}
		guard !text.isEmpty || !layout.isEmpty else { return }
		var separate = false
		if displayed, !layout.isEmpty, let last = textBuilder.lastLaidOutSpan {
			if pending == .trailing {
				textBuilder.spans[last].layoutText.append(" ")
			} else if pending != nil || leading {
				layout.insert(" ", at: layout.startIndex)
				separate = pending == .standalone
			}
			let previous = textBuilder.spans[last]
			if layout.first == " ", previous.layoutText.last != " ", previous.textPath == textScopes.last?.path,
			   positioning.xValues.isEmpty, positioning.yValues.isEmpty,
			   positioning.dxValues.isEmpty, positioning.dyValues.isEmpty,
			   positioning.rotateValues.isEmpty,
			   (previous.attributes ?? textBuilder.attributes).textStyle.sharesShaping(with: style) {
				textBuilder.spans[last].followedBySpace = true
			}
		}
		var span = SVGTextSpan(
			text: text,
			x: positioning.xValues.first,
			y: positioning.yValues.first,
			dx: positioning.dxValues.first ?? 0,
			dy: positioning.dyValues.first ?? 0,
			xValues: positioning.xValues,
			yValues: positioning.yValues,
			dxValues: positioning.dxValues,
			dyValues: positioning.dyValues,
			rotateValues: positioning.rotateValues,
			fontSize: attributes?.textStyle.size,
			fontWeight: attributes?.textStyle.weight,
			textAnchor: positioning.textAnchor,
			dominantBaseline: positioning.dominantBaseline,
			alignmentBaseline: positioning.alignmentBaseline,
			whiteSpace: positioning.whiteSpace,
			attributes: attributes,
			textPath: textScopes.last?.path,
			language: language,
			unknownAttributes: positioning.unknownAttributes
		)
		span.inlineLinkIndex = textScopes.last?.inlineLinkIndex
		span.layoutText = layout
		span.leadingSpaceIsFragment = separate || (textBuilder.lastLaidOutSpan == nil && style.spacing == .wrapping)
		if displayed, !layout.isEmpty {
			textBuilder.lastLaidOutSpan = textBuilder.spans.count
			// A pending trailing space belongs to this fragment if more
			// content follows. It consumes a slot before any child starts.
			textBuilder.characterCount += layout.count + (trailing ? 1 : 0)
		}
		textBuilder.spans.append(span)
	}

	private var currentXMLSpaceMode: SVGXMLSpaceMode {
		xmlSpaceStack.last ?? .default
	}

	private var currentLanguage: String? {
		languageStack.last ?? nil
	}

	private var parentLanguageForCurrentElement: String? {
		guard languageStack.count > 1 else { return nil }
		return languageStack[languageStack.count - 2]
	}

	private func parseLanguage(_ attributes: [String: String], inherited: String?) -> String? {
		guard let rawValue = attributes["xml:lang"] ?? attributes["lang"] else {
			return inherited
		}
		return rawValue.isEmpty ? nil : rawValue
	}

	private func parseDescriptiveLanguage(_ attributes: [String: String]) -> String? {
		if let rawValue = attributes["xml:lang"] ?? attributes["lang"] {
			return rawValue
		}
		return currentLanguage
	}

	private func parseXMLSpace(_ value: String?, inherited: SVGXMLSpaceMode) -> SVGXMLSpaceMode {
		switch value {
		case "default":
			.default
		case "preserve":
			.preserve
		default:
			inherited
		}
	}

	private func parseTextWhitespaceMode(_ attributes: [String: String], inherited: SVGXMLSpaceMode) -> SVGXMLSpaceMode {
		guard let whiteSpace = parseTextWhiteSpace(attributes) else {
			return parseXMLSpace(attributes["xml:space"], inherited: inherited)
		}
		switch whiteSpace {
		case .normal, .nowrap:
			return .default
		case .pre, .preWrap, .breakSpaces:
			return .pre
		case .preLine:
			return .preLine
		}
	}

	private func parseTextWhiteSpace(_ attributes: [String: String]) -> SVGTextWhiteSpace? {
		guard let value = attributes["white-space"] ?? attributes["style"].flatMap({ parseInlineCSS($0)["white-space"] }) else {
			return nil
		}
		switch value {
		case "normal":
			return .normal
		case "pre":
			return .pre
		case "nowrap":
			return .nowrap
		case "pre-wrap":
			return .preWrap
		case "pre-line":
			return .preLine
		case "break-spaces":
			return .breakSpaces
		default:
			return nil
		}
	}

	private func normalizeTextWhitespace(_ value: String, mode: SVGXMLSpaceMode) -> String {
		switch mode {
		case .default:
			normalizeDefaultTextWhitespace(value)
		case .preserve:
			normalizePreservedTextWhitespace(value)
		case .pre:
			normalizePreTextWhitespace(value)
		case .preLine:
			normalizePreLineTextWhitespace(value)
		}
	}

	private func normalizeDefaultTextWhitespace(_ value: String) -> String {
		let mapped = value.compactMap { character -> Character? in
			switch character {
			case "\n", "\r":
				nil
			case "\t", "\u{000C}":
				" "
			default:
				character
			}
		}
		var result = ""
		var previousWasSpace = true
		for character in mapped {
			if character == " " {
				if !previousWasSpace {
					result.append(character)
					previousWasSpace = true
				}
			} else {
				result.append(character)
				previousWasSpace = false
			}
		}
		if result.last == " " {
			result.removeLast()
		}
		return result
	}

	private func normalizePreservedTextWhitespace(_ value: String) -> String {
		String(value.map { character -> Character in
			switch character {
			case "\n", "\r", "\t", "\u{000C}":
				" "
			default:
				character
			}
		})
	}

	private func normalizePreTextWhitespace(_ value: String) -> String {
		String(value.map { character -> Character in
			switch character {
			case "\r":
				"\n"
			default:
				character
			}
		})
	}

	private func normalizePreLineTextWhitespace(_ value: String) -> String {
		let mapped = value.map { character -> Character in
			switch character {
			case "\r":
				"\n"
			case "\t", "\u{000C}":
				" "
			default:
				character
			}
		}
		var result = ""
		var previousWasSpace = true
		for character in mapped {
			if character == "\n" {
				if result.last == " " {
					result.removeLast()
				}
				result.append(character)
				previousWasSpace = true
			} else if character == " " {
				if !previousWasSpace {
					result.append(character)
					previousWasSpace = true
				}
			} else {
				result.append(character)
				previousWasSpace = false
			}
		}
		if result.last == " " {
			result.removeLast()
		}
		return result
	}

	private func parseTextAnchor(_ value: String?) -> SVGTextAnchor {
		parseOptionalTextAnchor(value) ?? .start
	}

	private func parseOptionalTextAnchor(_ value: String?) -> SVGTextAnchor? {
		switch value {
		case "start": .start
		case "middle": .middle
		case "end": .end
		default: nil
		}
	}

	private func parseTextDominantBaseline(_ value: String?) -> SVGTextDominantBaseline? {
		switch value {
		case "auto": .auto
		case "use-script": .useScript
		case "no-change": .noChange
		case "reset-size": .resetSize
		case "ideographic": .ideographic
		case "alphabetic": .alphabetic
		case "hanging": .hanging
		case "mathematical": .mathematical
		case "central": .central
		case "middle": .middle
		case "text-after-edge": .textAfterEdge
		case "text-before-edge": .textBeforeEdge
		case "text-top": .textTop
		case "text-bottom": .textBottom
		default: nil
		}
	}

	private func parseTextAlignmentBaseline(_ value: String?) -> SVGTextAlignmentBaseline? {
		switch value {
		case "auto": .auto
		case "baseline": .baseline
		case "before-edge": .beforeEdge
		case "text-before-edge": .textBeforeEdge
		case "middle": .middle
		case "central": .central
		case "after-edge": .afterEdge
		case "text-after-edge": .textAfterEdge
		case "ideographic": .ideographic
		case "alphabetic": .alphabetic
		case "hanging": .hanging
		case "mathematical": .mathematical
		default: nil
		}
	}

	private func parseTextPathMethod(_ value: String?) -> SVGTextPathMethod {
		switch value {
		case "stretch": .stretch
		default: .align
		}
	}

	private func parseTextPathSpacing(_ value: String?) -> SVGTextPathSpacing {
		switch value {
		case "auto": .auto
		default: .exact
		}
	}

	private func parseTextPathSide(_ value: String?) -> SVGTextPathSide {
		switch value {
		case "right": .right
		default: .left
		}
	}

	private func cascadedProperty(_ key: String, _ attributes: [String: String]) -> String? {
		authorDeclarations(attributes).reduce(attributes[key]) { $1[key] ?? $0 }
	}

	private func authorDeclarations(_ attributes: [String: String]) -> [[String: String]] {
		guard hasCollectedStyles || attributes["style"] != nil else { return [] }
		let path = hasCollectedStyles ? parsedElementStack.compactMap(\.subject) : []
		return styleSheet.cascade(path, inline: attributes["style"])
	}

	private func styleMediaMatches(_ media: String?) -> Bool {
		guard let media else { return true }
		let queries = media.split(separator: ",")
		guard !queries.isEmpty else { return false }
		return queries.contains { query in
			switch String(query).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
			case "all", "screen": true
			default: false
			}
		}
	}

	private func parseInlineCSS(_ style: String) -> [String: String] {
		let entries = SVGStyleSheet.Declarations(style)
		return entries.normal.merging(entries.important) { _, rhs in rhs }
	}

	private func appendElement(_ element: SVGElement) {
		if !patternStack.isEmpty {
			if let last = patternElementStack.last {
				last.children.append(element)
			} else {
				patternStack[patternStack.count - 1].children.append(element)
			}
			return
		}
		if !markerStack.isEmpty {
			if let last = markerElementStack.last {
				last.children.append(element)
			} else {
				markerStack[markerStack.count - 1].children.append(element)
			}
			return
		}
		if inClipPath {
			clipPathElements.append(element)
			return
		}
		if inMask {
			maskElements.append(element)
			return
		}
		if let symbolBuilder = symbolElementStack.last {
			symbolBuilder.children.append(element)
			return
		}
		if inDefs {
			if let last = defsElementStack.last {
				last.children.append(element)
			} else {
				defs.reusableElements[element.id] = [element]
			}
			return
		}
		if elementStack.isEmpty {
			rootElements.append(element)
		} else {
			elementStack[elementStack.count - 1].children.append(element)
		}
	}

	private func finalizeContainerElement() {
		if let builder = patternElementStack.last {
			_ = patternElementStack.popLast()
			appendElement(builder.buildElement())
		} else if let builder = markerElementStack.last {
			_ = markerElementStack.popLast()
			appendElement(builder.buildElement())
		} else if let builder = symbolElementStack.last, !builder.isSymbol {
			_ = symbolElementStack.popLast()
			appendElement(builder.buildElement())
		} else if inDefs {
			guard let builder = defsElementStack.popLast() else { return }
			let element = builder.buildElement()
			if let parent = defsElementStack.last {
				parent.children.append(element)
			} else {
				defs.reusableElements[element.id] = [element]
			}
		} else if let builder = elementStack.popLast() {
			appendElement(builder.buildElement())
		}
	}

	private func finalizeSymbolElement() {
		guard let builder = symbolElementStack.popLast() else { return }
		defs.symbols[builder.id] = builder.buildSymbolData()
	}

	private var currentOpenContainerBuilder: SVGElementBuilder? {
		patternElementStack.last ?? markerElementStack.last ?? symbolElementStack.last ?? defsElementStack.last ?? elementStack.last
	}

	private func currentDescriptiveParent() -> (isRoot: Bool, id: String?) {
		guard parsedElementStack.count > 1 else { return (false, nil) }
		let parent = parsedElementStack[parsedElementStack.count - 2]
		return (parent.role == .svgRoot, parent.id)
	}

	private func currentAnimationParent() -> SVGAnimationTarget? {
		guard parsedElementStack.count > 1 else { return nil }
		let parent = parsedElementStack[parsedElementStack.count - 2]
		return .parent(id: parent.id)
	}

	private func setCurrentParsedElementID(_ id: String?) {
		guard !parsedElementStack.isEmpty else { return }
		parsedElementStack[parsedElementStack.count - 1].id = id
	}

	private var hasOpenLinkAncestor: Bool {
		patternElementStack.contains { $0.isLink } || markerElementStack.contains { $0.isLink } || symbolElementStack.contains { $0.isLink } || defsElementStack.contains { $0.isLink } || elementStack.contains { $0.isLink }
	}

	private func conditionalAttributesPass(_ attributes: [String: String]) -> Bool {
		requiredExtensionsPass(attributes["requiredExtensions"]) && systemLanguagePass(attributes["systemLanguage"])
	}

	private func requiredExtensionsPass(_ value: String?) -> Bool {
		guard let value else { return true }
		let tokens = value.split(whereSeparator: { $0.isWhitespace }).map(String.init)
		guard !tokens.isEmpty else { return false }
		return tokens.allSatisfy { supportedExtensions.contains($0) }
	}

	private func systemLanguagePass(_ value: String?) -> Bool {
		guard let value else { return true }
		let tags = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
		guard !tags.isEmpty, !languagePreferences.isEmpty, !tags.contains("") else { return false }
		for preference in languagePreferences {
			for tag in tags where tag == preference || tag.hasPrefix("\(preference)-") {
				return true
			}
		}
		return false
	}

	private func parsePaintAttributes(_ attributes: [String: String]) -> SVGPaintAttributes {
		let textParent = textScopes.last?.attributes ?? textBuilder?.attributes
		let pattern = patternElementStack.last?.attributes ?? patternStack.last?.attributes
		let marker = markerElementStack.last?.attributes ?? markerStack.last?.attributes
		let group = inDefs ? defsElementStack.last?.attributes : elementStack.last?.attributes
		let container = clipPathAttributeStack.last ?? symbolElementStack.last?.attributes ?? group
		let parent = textParent ?? pattern ?? marker ?? container ?? rootPaintAttributes
		var result = inheritedPaintAttributes(from: parent)

		applyPresentationAttributes(attributes, to: &result, inherited: parent)
		var origin = attributes["transform-origin"]
		for properties in authorDeclarations(attributes) {
			applyCSS(properties, to: &result, inherited: parent)
			origin = properties["transform-origin"] ?? origin
		}
		if let origin, result.transform != .identity, let point = transformOrigin(origin) {
			result.transform = Transform.identity.translatedBy(x: point.x, y: point.y)
				.concatenating(result.transform).translatedBy(x: -point.x, y: -point.y)
		}
		result.textStyle.resolveDecorations(fill: result.fill, color: result.color, opacity: result.fillOpacity)
		result.pathLength = attributes["pathLength"].flatMap(parseNumber).flatMap { $0 > 0 ? $0 : nil }
		return result
	}

	private func transformOrigin(_ value: String) -> Point? {
		var parts = value.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
		guard (1...3).contains(parts.count) else { return nil }
		if parts.count == 1 { parts.append("center") }
		if ["top", "bottom"].contains(parts[0]) || ["left", "right"].contains(parts[1]) { parts.swapAt(0, 1) }
		func coordinate(_ token: String, horizontal: Bool) -> Double? {
			let length = horizontal ? userSpaceContext.viewportWidth : userSpaceContext.viewportHeight
			if token == "center" { return length / 2 }
			if token == (horizontal ? "left" : "top") { return 0 }
			if token == (horizontal ? "right" : "bottom") { return length }
			return parseDimension(token, context: userSpaceContext, percentageBasis: horizontal ? .horizontal : .vertical)
		}
		guard let x = coordinate(parts[0], horizontal: true), let y = coordinate(parts[1], horizontal: false) else { return nil }
		return Point(x, y)
	}

	private func inheritedPaintAttributes(from parent: SVGPaintAttributes) -> SVGPaintAttributes {
		var result = SVGPaintAttributes.defaults
		result.color = parent.color
		result.fill = parent.fill
		result.fillOpacity = parent.fillOpacity
		result.fillRule = parent.fillRule
		result.clipRule = parent.clipRule
		result.stroke = parent.stroke
		result.strokeWidth = parent.strokeWidth
		result.strokeLineCap = parent.strokeLineCap
		result.strokeLineJoin = parent.strokeLineJoin
		result.strokeMiterLimit = parent.strokeMiterLimit
		result.strokeDashArray = parent.strokeDashArray
		result.strokeDashOffset = parent.strokeDashOffset
		result.strokeOpacity = parent.strokeOpacity
		result.paintOrder = parent.paintOrder
		result.colorInterpolation = parent.colorInterpolation
		result.colorRendering = parent.colorRendering
		result.shapeRendering = parent.shapeRendering
		result.textRendering = parent.textRendering
		result.textStyle = parent.textStyle.inherited
		result.imageRendering = parent.imageRendering
		result.visibility = parent.visibility
		result.markerStart = parent.markerStart
		result.markerMid = parent.markerMid
		result.markerEnd = parent.markerEnd
		result.pointerEvents = parent.pointerEvents
		result.cursor = parent.cursor
		return result
	}

	private func parseUnknownAttributes(_ attributes: [String: String], known: Set<String>) -> [String: String] {
		let interpreted = Self.globalAttributeNames.union(known)
		return attributes.filter { name, _ in
			!name.isNamespaceDeclaration && !interpreted.contains(name)
		}
	}

	private func parseUnknownAttributes(_ attributes: [String: String], known: Set<String>, union extraKnown: Set<String>) -> [String: String] {
		parseUnknownAttributes(attributes, known: known.union(extraKnown))
	}

	private func parseBasicShapeGeometryProperties(_ attributes: [String: String]) -> [String: String] {
		var result: [String: String] = [:]
		applyGeometryProperties(attributes, to: &result)

		for properties in authorDeclarations(attributes) {
			applyGeometryProperties(properties, to: &result)
		}
		return result
	}

	private func applyGeometryProperties(_ properties: [String: String], to result: inout [String: String]) {
		for (name, value) in properties where Self.basicShapeGeometryPropertyNames.contains(name) {
			result[name] = value
		}
	}

	private func applyPresentationAttributes(_ attributes: [String: String], to result: inout SVGPaintAttributes, inherited: SVGPaintAttributes) {
		result.textStyle.apply(attributes, parent: inherited.textStyle, viewport: currentViewportContext)
		switch attributes["xml:space"] {
		case "preserve": result.textStyle.spacing = .preserved
		case "default": result.textStyle.spacing = .collapsed
		default: break
		}
		if let value = attributes["alignment-baseline"] {
			result.textStyle.alignment = isInheritKeyword(value) ? inherited.textStyle.alignment : parseTextAlignmentBaseline(value)
		}
		if let color = attributes["color"] {
			if isInheritKeyword(color) || isCurrentColorKeyword(color) {
				result.color = inherited.color
			} else if let parsed = parseColor(color) {
				result.color = parsed
			}
		}
		if let fill = attributes["fill"] {
			if isInheritKeyword(fill) {
				result.fill = inherited.fill
			} else if let paint = parsePaint(fill) {
				result.fill = paint
			}
		}
		if let stroke = attributes["stroke"] {
			if isInheritKeyword(stroke) {
				result.stroke = inherited.stroke
			} else if let paint = parsePaint(stroke) {
				result.stroke = paint
			}
		}
		if let value = attributes["stroke-width"] {
			if isInheritKeyword(value) {
				result.strokeWidth = inherited.strokeWidth
			} else if let width = parseDimension(value, context: userSpaceContext), width >= 0 {
				result.strokeWidth = width
			}
		}
		if let cap = attributes["stroke-linecap"] {
			if isInheritKeyword(cap) {
				result.strokeLineCap = inherited.strokeLineCap
			} else if let lineCap = parseLineCap(cap) {
				result.strokeLineCap = lineCap
			}
		}
		if let join = attributes["stroke-linejoin"] {
			if isInheritKeyword(join) {
				result.strokeLineJoin = inherited.strokeLineJoin
			} else if let lineJoin = parseLineJoin(join) {
				result.strokeLineJoin = lineJoin
			}
		}
		if let value = attributes["stroke-miterlimit"] {
			if isInheritKeyword(value) {
				result.strokeMiterLimit = inherited.strokeMiterLimit
			} else if let number = parseNumber(value), number >= 0 {
				result.strokeMiterLimit = number
			}
		}
		if let value = attributes["stroke-dasharray"] {
			if isInheritKeyword(value) {
				result.strokeDashArray = inherited.strokeDashArray
			} else if let dashArray = parseDashArray(value) {
				result.strokeDashArray = dashArray
			}
		}
		if let value = attributes["stroke-dashoffset"] {
			if isInheritKeyword(value) {
				result.strokeDashOffset = inherited.strokeDashOffset
			} else if let length = parseDimension(value, context: currentViewportContext, percentageBasis: .normalizedDiagonal) {
				result.strokeDashOffset = length
			}
		}
		if let value = attributes["stroke-opacity"] {
			if isInheritKeyword(value) {
				result.strokeOpacity = inherited.strokeOpacity
			} else if let alpha = parseAlphaValue(value) {
				result.strokeOpacity = alpha
			}
		}
		if let value = attributes["paint-order"] {
			if isInheritKeyword(value) {
				result.paintOrder = inherited.paintOrder
			} else if let paintOrder = parsePaintOrder(value) {
				result.paintOrder = paintOrder
			}
		}
		if let value = attributes["color-interpolation"] {
			if isInheritKeyword(value) {
				result.colorInterpolation = inherited.colorInterpolation
			} else if let colorInterpolation = parseColorInterpolation(value) {
				result.colorInterpolation = colorInterpolation
			}
		}
		if let value = attributes["color-rendering"] {
			if isInheritKeyword(value) {
				result.colorRendering = inherited.colorRendering
			} else if let colorRendering = parseColorRendering(value) {
				result.colorRendering = colorRendering
			}
		}
		if let value = attributes["shape-rendering"] {
			if isInheritKeyword(value) {
				result.shapeRendering = inherited.shapeRendering
			} else if let shapeRendering = parseShapeRendering(value) {
				result.shapeRendering = shapeRendering
			}
		}
		if let value = attributes["text-rendering"] {
			if isInheritKeyword(value) {
				result.textRendering = inherited.textRendering
			} else if let textRendering = parseTextRendering(value) {
				result.textRendering = textRendering
			}
		}
		if let value = attributes["image-rendering"] {
			if isInheritKeyword(value) {
				result.imageRendering = inherited.imageRendering
			} else if let imageRendering = parseImageRendering(value) {
				result.imageRendering = imageRendering
			}
		}
		if let value = attributes["opacity"] {
			if isInheritKeyword(value) {
				result.opacity = inherited.opacity
			} else if let alpha = parseAlphaValue(value) {
				result.opacity = alpha
			}
		}
		if let value = attributes["fill-opacity"] {
			if isInheritKeyword(value) {
				result.fillOpacity = inherited.fillOpacity
			} else if let alpha = parseAlphaValue(value) {
				result.fillOpacity = alpha
			}
		}
		if let value = attributes["fill-rule"] {
			if isInheritKeyword(value) {
				result.fillRule = inherited.fillRule
			} else if let fillRule = parseFillRule(value) {
				result.fillRule = fillRule
			}
		}
		if let value = attributes["clip-rule"] {
			if isInheritKeyword(value) {
				result.clipRule = inherited.clipRule
			} else if let clipRule = parseFillRule(value) {
				result.clipRule = clipRule
			}
		}
		if let value = attributes["visibility"] {
			switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
			case "inherit": result.visibility = inherited.visibility
			case "hidden": result.visibility = .hidden
			case "collapse": result.visibility = .collapse
			case "visible": result.visibility = .visible
			default: break
			}
		}
		if let value = attributes["display"] {
			let keyword = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
			result.display = keyword == "inherit" ? inherited.display : keyword == "none" ? .none : .inline
		}
		if let value = attributes["clip-path"] {
			if isInheritKeyword(value) {
				result.clipPath = inherited.clipPath
				result.clipPathID = inherited.clipPathID
			} else if let clipPath = parseClipPath(value) {
				result.clipPath = clipPath
				result.clipPathID = clipPath.localClipPathID
			}
		}
		if let value = attributes["filter"] { result.filterID = isInheritKeyword(value) ? inherited.filterID : parseURLID(value) }
		if let value = attributes["mask"] { result.maskID = isInheritKeyword(value) ? inherited.maskID : parseURLID(value) }
		if let value = attributes["vector-effect"] {
			if isInheritKeyword(value) {
				result.vectorEffect = inherited.vectorEffect
			} else if let vectorEffect = parseVectorEffect(value) {
				result.vectorEffect = vectorEffect
			}
		}
		if let value = attributes["marker"] {
			if isInheritKeyword(value) {
				result.markerStart = inherited.markerStart
				result.markerMid = inherited.markerMid
				result.markerEnd = inherited.markerEnd
			} else if let marker = parseMarkerReference(value) {
				result.markerStart = marker
				result.markerMid = marker
				result.markerEnd = marker
			}
		}
		if let value = attributes["overflow"] { result.overflowVisible = value.lowercased() == "visible" }
		if let value = attributes["cursor"] { result.cursor = isInheritKeyword(value) ? inherited.cursor : value.lowercased() }
		if let value = attributes["marker-start"] {
			if isInheritKeyword(value) {
				result.markerStart = inherited.markerStart
			} else if let marker = parseMarkerReference(value) {
				result.markerStart = marker
			}
		}
		if let value = attributes["marker-mid"] {
			if isInheritKeyword(value) {
				result.markerMid = inherited.markerMid
			} else if let marker = parseMarkerReference(value) {
				result.markerMid = marker
			}
		}
		if let value = attributes["marker-end"] {
			if isInheritKeyword(value) {
				result.markerEnd = inherited.markerEnd
			} else if let marker = parseMarkerReference(value) {
				result.markerEnd = marker
			}
		}
		if let value = attributes["pointer-events"] {
			if isInheritKeyword(value) {
				result.pointerEvents = inherited.pointerEvents
			} else if let pointerEvents = parsePointerEvents(value) {
				result.pointerEvents = pointerEvents
			}
		}
		if let transform = attributes["transform"] {
			result.transform = isInheritKeyword(transform) ? inherited.transform : parseTransform(transform)
		}
	}

	private func applyCSS(_ props: [String: String], to result: inout SVGPaintAttributes, inherited: SVGPaintAttributes) {
		applyPresentationAttributes(props, to: &result, inherited: inherited)
		result.textStyle.applySizeAdjustment(props["font-size-adjust"], parent: inherited.textStyle)
		// Blink maps xml:space and the CSS property, but ignores the
		// similarly named white-space XML attribute during layout.
		switch props["white-space"]?.lowercased() {
		case "pre": result.textStyle.spacing = .preserved
		case "pre-wrap", "break-spaces": result.textStyle.spacing = .wrapping
		case "normal", "nowrap", "pre-line", "initial": result.textStyle.spacing = .collapsed
		case "inherit", "unset": result.textStyle.spacing = inherited.textStyle.spacing
		default: break
		}
	}

	private func isInheritKeyword(_ value: String) -> Bool {
		value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "inherit"
	}

	private func isCurrentColorKeyword(_ value: String) -> Bool {
		value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "currentcolor"
	}

	private func parseNumberOptionalNumber(_ value: String?, defaultValue: Double) -> (first: Double, second: Double) {
		guard
			let value,
			let values = SVGListParser.parse(value, itemParser: parseNumber),
			values.count == 1 || values.count == 2
		else {
			return (defaultValue, defaultValue)
		}
		return (values[0], values.count == 2 ? values[1] : values[0])
	}

	private func parseDashArray(_ value: String) -> [Double]? {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed.lowercased() == "none" { return [] }
		let context = currentViewportContext
		guard let values = SVGListParser.parse(trimmed, itemParser: { parseDimension($0, context: context, percentageBasis: .normalizedDiagonal) }), !values.isEmpty else {
			return nil
		}
		return values.allSatisfy { $0 >= 0 } ? values : nil
	}

	private func parsePaintOrder(_ value: String) -> SVGPaintOrder? {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		if trimmed == "normal" { return .normal }
		let tokens = trimmed.split { $0.isWhitespace }.map(String.init)
		guard !tokens.isEmpty else { return nil }
		var operations: [SVGPaintOperation] = []
		for token in tokens {
			let operation: SVGPaintOperation
			switch token {
			case "fill":
				operation = .fill
			case "stroke":
				operation = .stroke
			case "markers":
				operation = .markers
			default:
				return nil
			}
			guard !operations.contains(operation) else { return nil }
			operations.append(operation)
		}
		return .specified(operations)
	}

	private func parseColorInterpolation(_ value: String) -> SVGColorInterpolation? {
		switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
		case "auto":
			return .auto
		case "srgb":
			return .sRGB
		case "linearrgb":
			return .linearRGB
		default:
			return nil
		}
	}

	private func parseColorRendering(_ value: String) -> SVGColorRendering? {
		switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
		case "auto":
			return .auto
		case "optimizespeed":
			return .optimizeSpeed
		case "optimizequality":
			return .optimizeQuality
		default:
			return nil
		}
	}

	private func parseShapeRendering(_ value: String) -> SVGShapeRendering? {
		switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
		case "auto":
			return .auto
		case "optimizespeed":
			return .optimizeSpeed
		case "crispedges":
			return .crispEdges
		case "geometricprecision":
			return .geometricPrecision
		default:
			return nil
		}
	}

	private func parseTextRendering(_ value: String) -> SVGTextRendering? {
		switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
		case "auto":
			return .auto
		case "optimizespeed":
			return .optimizeSpeed
		case "optimizelegibility":
			return .optimizeLegibility
		case "geometricprecision":
			return .geometricPrecision
		default:
			return nil
		}
	}

	private func parseImageRendering(_ value: String) -> SVGImageRendering? {
		switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
		case "auto":
			return .auto
		case "optimizequality":
			return .optimizeQuality
		case "optimizespeed", "pixelated", "crisp-edges":
			return .optimizeSpeed
		default:
			return nil
		}
	}

	private func parseAlphaValue(_ value: String) -> Double? {
		Self.cssAlpha(value)
	}

	private static func cssAlpha(_ value: String) -> Double? {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		let parsed: Double?
		if trimmed.prefix(5).lowercased() == "calc(" {
			parsed = SVGAlphaExpression.evaluate(trimmed)
		} else if trimmed.hasSuffix("%") {
			parsed = SVGNumberParser.parse(String(trimmed.dropLast())).map { $0 / 100 }
		} else {
			parsed = SVGNumberParser.parse(trimmed)
		}
		guard let parsed else { return nil }
		return min(max(parsed, 0), 1)
	}

	private func parseFillRule(_ value: String) -> FillRule? {
		switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
		case "nonzero":
			return .winding
		case "evenodd":
			return .evenOdd
		default:
			return nil
		}
	}

	private func parseVectorEffect(_ value: String) -> SVGVectorEffect? {
		let tokens = value.split(whereSeparator: { $0.isWhitespace }).map(String.init)
		guard !tokens.isEmpty else { return nil }
		if tokens == ["none"] { return SVGVectorEffect.none }

		var components: [SVGVectorEffectComponent] = []
		var coordinateSpace: SVGVectorEffectCoordinateSpace = .viewport
		var didReadCoordinateSpace = false

		for (index, token) in tokens.enumerated() {
			switch token {
			case "non-scaling-stroke":
				guard !didReadCoordinateSpace else { return nil }
				components.append(.nonScalingStroke)
			case "non-scaling-size":
				guard !didReadCoordinateSpace else { return nil }
				components.append(.nonScalingSize)
			case "non-rotation":
				guard !didReadCoordinateSpace else { return nil }
				components.append(.nonRotation)
			case "fixed-position":
				guard !didReadCoordinateSpace else { return nil }
				components.append(.fixedPosition)
			case "viewport":
				guard index == tokens.count - 1, !didReadCoordinateSpace else { return nil }
				coordinateSpace = .viewport
				didReadCoordinateSpace = true
			case "screen":
				guard index == tokens.count - 1, !didReadCoordinateSpace else { return nil }
				coordinateSpace = .screen
				didReadCoordinateSpace = true
			default:
				return nil
			}
		}

		guard !components.isEmpty else { return nil }
		return .effects(components, coordinateSpace: coordinateSpace)
	}

	private func parsePointerEvents(_ value: String) -> SVGPointerEvents? {
		switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
		case "bounding-box":
			return .boundingBox
		case "visiblepainted":
			return .visiblePainted
		case "visiblefill":
			return .visibleFill
		case "visiblestroke":
			return .visibleStroke
		case "visible":
			return .visible
		case "painted":
			return .painted
		case "fill":
			return .fill
		case "stroke":
			return .stroke
		case "all":
			return .all
		case "none":
			return SVGPointerEvents.none
		default:
			return nil
		}
	}

	private func parseURLID(_ value: String) -> String? {
		SVGURLParser.parseFunctional(value)?.localFragmentID
	}

	private func parseMarkerReference(_ value: String) -> SVGMarkerReference? {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed.lowercased() == "none" { return SVGMarkerReference.none }
		guard let id = parseURLID(trimmed) else { return nil }
		return .url(id)
	}

	private func parseClipPath(_ value: String) -> SVGClipPathValue? {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed.lowercased() == "none" { return SVGClipPathValue.none }
		if let reference = SVGURLParser.parseFunctional(trimmed), let id = reference.localFragmentID {
			return .url(id)
		}

		let parts = splitClipPathValue(trimmed)
		if parts.count == 1, let box = parseGeometryBox(parts[0]) {
			return .geometryBox(box)
		}
		if parts.count == 1, isBasicShape(parts[0]) {
			return .basicShape(parts[0], geometryBox: nil)
		}
		if parts.count == 2, isBasicShape(parts[0]), let box = parseGeometryBox(parts[1]) {
			return .basicShape(parts[0], geometryBox: box)
		}
		return nil
	}

	private func splitClipPathValue(_ value: String) -> [String] {
		var parts: [String] = []
		var current = ""
		var depth = 0

		for character in value {
			if character == "(" {
				depth += 1
				current.append(character)
			} else if character == ")" {
				depth = max(0, depth - 1)
				current.append(character)
			} else if isWhitespace(character), depth == 0 {
				if !current.isEmpty {
					parts.append(current)
					current = ""
				}
			} else {
				current.append(character)
			}
		}

		if !current.isEmpty {
			parts.append(current)
		}
		return parts
	}

	private func parseGeometryBox(_ value: String) -> SVGGeometryBox? {
		SVGGeometryBox(rawValue: value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
	}

	private func isBasicShape(_ value: String) -> Bool {
		let lowercased = value.lowercased()
		let supportedPrefixes = ["inset(", "circle(", "ellipse(", "polygon(", "path(", "rect(", "xywh("]
		guard supportedPrefixes.contains(where: { lowercased.hasPrefix($0) }), value.hasSuffix(")") else {
			return false
		}
		return parenthesesAreBalanced(value)
	}

	private func parenthesesAreBalanced(_ value: String) -> Bool {
		var depth = 0
		for character in value {
			if character == "(" {
				depth += 1
			} else if character == ")" {
				depth -= 1
				if depth < 0 { return false }
			}
		}
		return depth == 0
	}

	private func isWhitespace(_ character: Character) -> Bool {
		character.unicodeScalars.allSatisfy { CharacterSet.whitespacesAndNewlines.contains($0) }
	}

	private func parseSVGRoot(_ attributes: [String: String]) {
		rootID = attributes["id"]
		setCurrentParsedElementID(rootID)
		if let vb = attributes["viewBox"], let parsedViewBox = parseViewBox(vb) {
			viewBox = parsedViewBox
		}
		rootPreserveAspectRatio = parsePreserveAspectRatio(attributes["preserveAspectRatio"])
		let viewportContext = currentViewportContext
		rootWidth = parseSVGSize(attributes["width"], percentageBasis: .horizontal, context: viewportContext)
		rootHeight = parseSVGSize(attributes["height"], percentageBasis: .vertical, context: viewportContext)
		rootLanguage = currentLanguage
		pushViewportContext(width: rootWidth ?? viewportContext.viewportWidth, height: rootHeight ?? viewportContext.viewportHeight,
							base: viewportContext, viewBox: viewBox.isZero ? nil : viewBox)
		rootPaintAttributes = parsePaintAttributes(attributes)
		if let position = cascadedProperty("position", attributes), ["absolute", "fixed"].contains(position.lowercased()),
			let clip = cascadedProperty("clip", attributes) {
			rootPaintAttributes.viewportClip = SVGViewportClip(clip)
		}
		rootUnknownAttributes = parseUnknownAttributes(attributes, known: ["x", "y", "viewBox", "preserveAspectRatio", "width", "height"])
	}

	private func parsePreserveAspectRatio(_ value: String?) -> SVGPreserveAspectRatio {
		parseOptionalPreserveAspectRatio(value) ?? .default
	}

	private func parseOptionalPreserveAspectRatio(_ value: String?) -> SVGPreserveAspectRatio? {
		guard let value else { return nil }
		let tokens = value.split(whereSeparator: { $0.isWhitespace }).map(String.init)
		guard tokens.count == 1 || tokens.count == 2 else { return nil }
		guard let align = parsePreserveAspectRatioAlign(tokens[0]) else { return nil }
		if align == .none {
			return SVGPreserveAspectRatio(align: .none, meetOrSlice: nil)
		}
		if tokens.count == 2 {
			guard let meetOrSlice = parseMeetOrSlice(tokens[1]) else { return nil }
			return SVGPreserveAspectRatio(align: align, meetOrSlice: meetOrSlice)
		}
		return SVGPreserveAspectRatio(align: align, meetOrSlice: .meet)
	}

	private func parsePreserveAspectRatioAlign(_ value: String) -> SVGPreserveAspectRatioAlign? {
		switch value {
		case "none": SVGPreserveAspectRatioAlign.none
		case "xMinYMin": .xMinYMin
		case "xMidYMin": .xMidYMin
		case "xMaxYMin": .xMaxYMin
		case "xMinYMid": .xMinYMid
		case "xMidYMid": .xMidYMid
		case "xMaxYMid": .xMaxYMid
		case "xMinYMax": .xMinYMax
		case "xMidYMax": .xMidYMax
		case "xMaxYMax": .xMaxYMax
		default: nil
		}
	}

	private func parseMeetOrSlice(_ value: String) -> SVGMeetOrSlice? {
		switch value {
		case "meet": .meet
		case "slice": .slice
		default: nil
		}
	}

	private func parseZoomAndPan(_ value: String?) -> SVGZoomAndPan? {
		switch value {
		case "disable": .disable
		case "magnify": .magnify
		default: nil
		}
	}

	private func parseViewBox(_ value: String) -> Rect? {
		let parts = SVGListParser.parse(value, itemParser: parseNumber) ?? []
		guard parts.count == 4 else { return nil }
		guard parts[2] >= 0, parts[3] >= 0 else { return nil }
		return Rect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
	}

	private var currentViewportContext: SVGLengthContext {
		viewportContextStack.last?.viewport ?? .default
	}

	private var userSpaceContext: SVGLengthContext {
		viewportContextStack.last?.user ?? .default
	}

	private func parseSVGPosition(_ value: String?, percentageBasis: SVGLengthPercentageBasis, context: SVGLengthContext) -> Double {
		guard let value, let length = parseDimension(value, context: context, percentageBasis: percentageBasis) else { return 0 }
		return length
	}

	private func parseSVGSize(_ value: String?, percentageBasis: SVGLengthPercentageBasis, context: SVGLengthContext) -> Double {
		guard let value else {
			return percentageBasis.referenceDistance(in: context)
		}
		if value.trimmingCharacters(in: .whitespacesAndNewlines) == "auto" {
			return percentageBasis.referenceDistance(in: context)
		}
		return parseDimension(value, context: context, percentageBasis: percentageBasis) ?? percentageBasis.referenceDistance(in: context)
	}

	private func parseMarkerSize(_ value: String?) -> Double {
		guard let value else { return 3 }
		guard let size = parseDimension(value, context: currentViewportContext, percentageBasis: .normalizedDiagonal), size >= 0 else { return 0 }
		return size
	}

	private func parseUseSize(_ value: String?, percentageBasis: SVGLengthPercentageBasis, context: SVGLengthContext) -> Double? {
		guard let value else { return nil }
		if value.trimmingCharacters(in: .whitespacesAndNewlines) == "auto" {
			return nil
		}
		guard let size = parseDimension(value, context: context, percentageBasis: percentageBasis), size >= 0 else {
			return nil
		}
		return size
	}

	private func parseDimension(_ value: String, context: SVGLengthContext = .default, percentageBasis: SVGLengthPercentageBasis = .normalizedDiagonal) -> Double? {
		SVGLengthParser.parse(value, context: context, percentageBasis: percentageBasis)
	}

	private func pushViewportContext(width: Double, height: Double, base: SVGLengthContext, viewBox: Rect?) {
		var viewport = base
		viewport.viewportWidth = width
		viewport.viewportHeight = height
		var units = viewport
		if let viewBox {
			units.viewportWidth = viewBox.width
			units.viewportHeight = viewBox.height
		}
		viewportContextStack.append((viewport, units))
	}

	private func popViewportContext() {
		if viewportContextStack.count > 1 {
			viewportContextStack.removeLast()
		}
	}

	private func resolveID(_ explicit: String?, elementName: String) -> String {
		if let explicit { return explicit }
		let count = (elementCounters[elementName] ?? 0) + 1
		elementCounters[elementName] = count
		return "\(elementName) \(count)"
	}

	private func parsePaint(_ value: String) -> SVGPaint? {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmed.lowercased() == "none" { return SVGPaint.none }
		if isCurrentColorKeyword(trimmed) { return .currentColor }
		if trimmed == "context-fill" { return .contextFill }
		if trimmed == "context-stroke" { return .contextStroke }
		if let paint = parsePaintServerReference(trimmed) { return paint }
		if let color = parseColor(trimmed) { return .color(color) }
		return nil
	}

	private func parsePaintServerReference(_ value: String) -> SVGPaint? {
		guard let parsed = SVGURLParser.parseFunctionalPrefix(value), let id = parsed.reference.localFragmentID else { return nil }
		let fallbackText = parsed.remainder
		guard !fallbackText.isEmpty else { return .url(id) }
		guard let fallback = parsePaintFallback(fallbackText) else { return nil }
		return .urlWithFallback(id, fallback)
	}

	private func parsePaintFallback(_ value: String) -> SVGPaint? {
		if value.lowercased() == "none" { return SVGPaint.none }
		if isCurrentColorKeyword(value) { return .currentColor }
		if let color = parseColor(value) { return .color(color) }
		return nil
	}

	private func parseColor(_ value: String) -> Color? {
		Self.cssColor(value)
	}

	/// Share named, hexadecimal and functional colors with the runtime.
	static func cssColor(_ value: String) -> Color? {
		let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
		let lower = trimmed.lowercased()
		if trimmed.hasPrefix("#") { return hexColor(trimmed) }
		if lower.hasPrefix("rgba(") { return rgbColor(trimmed, allowsAlpha: true) }
		if lower.hasPrefix("rgb(") { return rgbColor(trimmed, allowsAlpha: false) }
		if lower.hasPrefix("hsla(") { return hslColor(trimmed, allowsAlpha: true) }
		if lower.hasPrefix("hsl(") { return hslColor(trimmed, allowsAlpha: false) }
		if lower == "transparent" { return .clear }
		return namedColor(lower)
	}

	private static func hexColor(_ hex: String) -> Color? {
		let digits = hex.dropFirst()
		guard [3, 4, 6, 8].contains(digits.count),
			digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
		let expanded = digits.count <= 4 ? digits.map { String(repeating: $0, count: 2) }.joined() : String(digits)
		guard let value = UInt32(expanded, radix: 16) else { return nil }
		let rgba = expanded.count == 6 ? (value << 8) | 255 : value
		return Color(Double(rgba >> 24) / 255, Double((rgba >> 16) & 255) / 255,
					 Double((rgba >> 8) & 255) / 255, Double(rgba & 255) / 255)
	}

	private static func rgbColor(_ value: String, allowsAlpha: Bool) -> Color? {
		guard let parts = functionalColorParts(value) else { return nil }
		guard parts.count == (allowsAlpha ? 4 : 3) else { return nil }
		let components = parts.prefix(3)
		let usesPercentages = components.map { $0.hasSuffix("%") }
		guard usesPercentages.allSatisfy({ $0 == usesPercentages[0] }) else { return nil }
		guard let red = rgbComponent(String(parts[0])),
			let green = rgbComponent(String(parts[1])),
			let blue = rgbComponent(String(parts[2]))
		else { return nil }
		let alpha = allowsAlpha ? alphaComponent(String(parts[3])) : 1
		guard let alpha else { return nil }
		return Color(red, green, blue, alpha)
	}

	private static func hslColor(_ value: String, allowsAlpha: Bool) -> Color? {
		guard let parts = functionalColorParts(value) else { return nil }
		guard parts.count == (allowsAlpha ? 4 : 3) else { return nil }
		guard let hue = SVGNumberParser.parse(String(parts[0])),
			let saturation = percentComponent(String(parts[1])),
			let lightness = percentComponent(String(parts[2]))
		else { return nil }
		let alpha = allowsAlpha ? alphaComponent(String(parts[3])) : 1
		guard let alpha else { return nil }
		return hslToRGB(hue: hue, saturation: saturation, lightness: lightness, alpha: alpha)
	}

	private static func functionalColorParts(_ value: String) -> [String]? {
		guard let open = value.firstIndex(of: "("), value.hasSuffix(")") else { return nil }
		let inner = value[value.index(after: open)..<value.index(before: value.endIndex)]
		let parts = inner.split(separator: ",", omittingEmptySubsequences: false).map {
			String($0).trimmingCharacters(in: .whitespacesAndNewlines)
		}
		return parts.contains("") ? nil : parts
	}

	private static func rgbComponent(_ value: String) -> Double? {
		if value.hasSuffix("%") {
			return percentComponent(value)
		}
		guard let number = SVGNumberParser.parse(value) else { return nil }
		return min(max(number, 0), 255) / 255
	}

	private static func percentComponent(_ value: String) -> Double? {
		guard value.hasSuffix("%") else { return nil }
		let numberText = String(value.dropLast())
		guard let number = SVGNumberParser.parse(numberText) else { return nil }
		return min(max(number / 100, 0), 1)
	}

	private static func alphaComponent(_ value: String) -> Double? {
		cssAlpha(value)
	}

	private static func hslToRGB(hue: Double, saturation: Double, lightness: Double, alpha: Double) -> Color {
		let normalizedHue = ((hue.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
		let chroma = (1 - abs((2 * lightness) - 1)) * saturation
		let huePrime = normalizedHue / 60
		let x = chroma * (1 - abs(huePrime.truncatingRemainder(dividingBy: 2) - 1))
		let red: Double
		let green: Double
		let blue: Double
		switch huePrime {
		case 0..<1:
			(red, green, blue) = (chroma, x, 0)
		case 1..<2:
			(red, green, blue) = (x, chroma, 0)
		case 2..<3:
			(red, green, blue) = (0, chroma, x)
		case 3..<4:
			(red, green, blue) = (0, x, chroma)
		case 4..<5:
			(red, green, blue) = (x, 0, chroma)
		default:
			(red, green, blue) = (chroma, 0, x)
		}
		let match = lightness - chroma / 2
		return Color(red + match, green + match, blue + match, alpha)
	}

	private static func namedColor(_ value: String) -> Color? {
		Self.namedColors[value]
	}

	private func parseLineCap(_ value: String) -> LineCap? {
		switch value.trimmingCharacters(in: .whitespacesAndNewlines) {
		case "butt":
			return .butt
		case "round":
			return .round
		case "square":
			return .square
		default:
			return nil
		}
	}

	private func parseLineJoin(_ value: String) -> LineJoin? {
		switch value.trimmingCharacters(in: .whitespacesAndNewlines) {
		case "miter":
			return .miter
		case "round":
			return .round
		case "bevel":
			return .bevel
		default:
			return nil
		}
	}

	private func parseTransform(_ value: String) -> Transform {
		// Each numeric value in an SVG transform list has single precision.
		// The matrix product itself uses doubles. Rounding only the final
		// matrix can change the tangent order on a rotated oval.
		func number(_ text: String) -> Double? {
			guard let value = parseNumber(text), Float(value).isFinite else { return nil }
			return Double(Float(value))
		}
		func angle(_ text: String) -> Double? {
			if let degrees = number(text) { return degrees * .pi / 180 }
			guard let radians = SVGAngleParser.parse(text), radians.isFinite else { return nil }
			return radians
		}
		var transform = Transform.identity
		guard let regex = try? NSRegularExpression(pattern: #"(\w+)\(([^)]+)\)"#) else { return transform }
		let nsValue = value as NSString
		for match in regex.matches(in: value, range: NSRange(location: 0, length: nsValue.length)) {
			let function = nsValue.substring(with: match.range(at: 1))
			guard let argTexts = SVGListParser.parse(nsValue.substring(with: match.range(at: 2))) else { continue }
			let args = argTexts.compactMap(number)
			switch function {
			case "translate" where args.count >= 1:
				transform = transform.translatedBy(x: args[0], y: args.count >= 2 ? args[1] : 0)
			case "scale" where args.count >= 1:
				transform = transform.scaledBy(x: args[0], y: args.count >= 2 ? args[1] : args[0])
			case "rotate" where !argTexts.isEmpty:
				guard let angle = angle(argTexts[0]) else { break }
				if argTexts.count >= 3, let x = number(argTexts[1]), let y = number(argTexts[2]) {
					transform = transform.rotated(by: angle, center: Point(x, y))
				} else {
					transform = transform.rotated(by: angle)
				}
			case "skewX" where !argTexts.isEmpty:
				guard let angle = angle(argTexts[0]) else { break }
				transform = transform.skewedX(by: angle)
			case "skewY" where !argTexts.isEmpty:
				guard let angle = angle(argTexts[0]) else { break }
				transform = transform.skewedY(by: angle)
			case "matrix" where args.count == 6:
				transform = transform.concatenating(Transform(a: args[0], b: args[1], c: args[2], d: args[3], tx: args[4], ty: args[5]))
			default:
				break
			}
		}
		return transform
	}

	private func parsePoints(_ value: String) -> [Point] {
		let numbers = SVGListParser.parse(value, itemParser: parseNumber) ?? []
		var points: [Point] = []
		var index = 0
		while index + 1 < numbers.count {
			points.append(Point(numbers[index], numbers[index + 1]))
			index += 2
		}
		return points
	}

	private func double(_ value: String?) -> Double {
		guard let value, let number = parseNumber(value) else { return 0 }
		return number
	}

	private func dimension(_ value: String?, percentageBasis: SVGLengthPercentageBasis) -> Double {
		guard let value, let length = parseDimension(value, context: userSpaceContext, percentageBasis: percentageBasis) else { return 0 }
		return length
	}

	private func nonnegativeDimension(_ value: String?, percentageBasis: SVGLengthPercentageBasis) -> Double {
		let length = dimension(value, percentageBasis: percentageBasis)
		return length < 0 ? 0 : length
	}

	private func nonnegativeOptionalDimension(_ value: String?, percentageBasis: SVGLengthPercentageBasis) -> Double? {
		guard let value else { return nil }
		if value.trimmingCharacters(in: .whitespacesAndNewlines) == "auto" {
			return nil
		}
		guard let length = parseDimension(value, context: userSpaceContext, percentageBasis: percentageBasis), length >= 0 else { return nil }
		return length
	}

	private func parseNumber(_ value: String) -> Double? {
		SVGNumberParser.parse(value)
	}

	private func selectTitle(_ titles: [SVGTitleData]) -> SVGTitleData? {
		guard !titles.isEmpty else { return nil }
		for preference in languagePreferences {
			if let exactMatch = titles.first(where: { $0.language?.lowercased() == preference }) {
				return exactMatch
			}
			if let prefixMatch = titles.first(where: { descriptiveLanguageMatches($0.language, preference: preference) }) {
				return prefixMatch
			}
		}
		if let emptyLanguageMatch = titles.first(where: { $0.language == "" }) {
			return emptyLanguageMatch
		}
		return titles.first
	}

	private func selectDescription(_ descriptions: [SVGDescriptionData]) -> SVGDescriptionData? {
		guard !descriptions.isEmpty else { return nil }
		for preference in languagePreferences {
			if let exactMatch = descriptions.first(where: { $0.language?.lowercased() == preference }) {
				return exactMatch
			}
			if let prefixMatch = descriptions.first(where: { descriptiveLanguageMatches($0.language, preference: preference) }) {
				return prefixMatch
			}
		}
		if let emptyLanguageMatch = descriptions.first(where: { $0.language == "" }) {
			return emptyLanguageMatch
		}
		return descriptions.first
	}

	private func descriptiveLanguageMatches(_ language: String?, preference: String) -> Bool {
		guard let language = language?.lowercased(), !language.isEmpty else { return false }
		return language.hasPrefix("\(preference)-") || preference.hasPrefix("\(language)-")
	}
}

private struct SVGNamespaceContext {
	var bindings: [String: String]

	static let empty = SVGNamespaceContext(bindings: [:])

	mutating func applyDeclarations(from attributes: [String: String]) {
		for (name, value) in attributes {
			if name == "xmlns" {
				setNamespace(value, for: "")
			} else if name.hasPrefix("xmlns:") {
				let prefix = String(name.dropFirst("xmlns:".count))
				setNamespace(value, for: prefix)
			}
		}
	}

	func expandedElementName(for qualifiedName: String) -> SVGExpandedName {
		let name = splitQualifiedName(qualifiedName)
		return SVGExpandedName(localName: name.localName, namespaceURI: bindings[name.prefix ?? ""])
	}

	private mutating func setNamespace(_ namespaceURI: String, for prefix: String) {
		if namespaceURI.isEmpty {
			bindings.removeValue(forKey: prefix)
		} else {
			bindings[prefix] = namespaceURI
		}
	}
}

private struct SVGExpandedName {
	var localName: String
	var namespaceURI: String?
}

/// Mutable builder used during SVG parsing to preserve script data.
private struct SVGScriptBuilder {
	let id: String
	let href: String?
	let type: String
	let crossOrigin: String?
	let language: String?
	let unknownAttributes: [String: String]
}

private struct SVGParsedElement {
	var localName: String
	var namespaceURI: String?
	var subject: SVGStyleSheet.Subject?
	var role: SVGParsedElementRole = .normal
	var blockIndex: Int?
	var id: String?

	var isSVGElement: Bool {
		guard let namespaceURI else { return true }
		return namespaceURI == SVGParser.svgNamespaceURI
	}

	func hasSVGAncestor<S: Sequence>(in ancestors: S) -> Bool where S.Element == SVGParsedElement {
		ancestors.contains { $0.isSVGElement }
	}

	func hasSkippedAncestor<S: Sequence>(in ancestors: S) -> Bool where S.Element == SVGParsedElement {
		ancestors.contains { $0.role == .skipped }
	}
}

private enum SVGParsedElementRole {
	case normal
	case svgRoot
	case svgContainer
	case switchContainer
	case linkContainer
	case textLink
	case title
	case titleContent
	case description
	case descriptionContent
	case metadata
	case metadataContent
	case script
	case scriptContent
	case animation
	case unknownContainer
	case skipped
}

private enum SVGXMLSpaceMode {
	case `default`
	case preserve
	case pre
	case preLine
}

private func splitQualifiedName(_ qualifiedName: String) -> (prefix: String?, localName: String) {
	guard let separator = qualifiedName.firstIndex(of: ":") else {
		return (nil, qualifiedName)
	}
	return (String(qualifiedName[..<separator]), String(qualifiedName[qualifiedName.index(after: separator)...]))
}

private extension String {
	var isNamespaceDeclaration: Bool {
		self == "xmlns" || hasPrefix("xmlns:")
	}
}

private extension SVGElement {
	var id: String {
		switch self {
		case .path(let data): data.id
		case .rect(let data): data.id
		case .circle(let data): data.id
		case .ellipse(let data): data.id
		case .line(let data): data.id
		case .polygon(let data): data.id
		case .polyline(let data): data.id
		case .group(let data): data.id
		case .switch(let data): data.id
		case .link(let data): data.id
		case .svg(let data): data.id
		case .unknown(let data): data.id
		case .use(let data): data.id
		case .image(let data): data.id
		case .foreignObject(let data): data.id
		case .text(let data): data.id
		}
	}
}

/// Mutable builder used during SVG parsing to accumulate container children.
private final class SVGElementBuilder {
	enum Kind {
		case group
		case `switch`
		case link(href: String?, target: String, download: String?, ping: String?, rel: String?, hreflang: String?, type: String?, referrerPolicy: String?, xlinkTitle: String?)
		case svg(x: Double, y: Double, width: Double, height: Double, viewBox: Rect?, preserveAspectRatio: SVGPreserveAspectRatio)
		case symbol(x: Double, y: Double, width: Double, height: Double, viewBox: Rect?, preserveAspectRatio: SVGPreserveAspectRatio, refX: String?, refY: String?)
		case foreignObject(x: Double, y: Double, width: Double, height: Double)
		case unknown(name: String, namespaceURI: String?)
	}

	let kind: Kind
	let id: String
	let attributes: SVGPaintAttributes
	let language: String?
	let unknownAttributes: [String: String]
	var children: [SVGElement] = []
	var switchHasSelectedChild = false
	var blocks: [SVGForeignBlock] = []

	var isSymbol: Bool {
		if case .symbol = kind {
			return true
		}
		return false
	}

	var isSwitch: Bool {
		if case .switch = kind {
			return true
		}
		return false
	}

	var isLink: Bool {
		if case .link = kind {
			return true
		}
		return false
	}

	init(kind: Kind, id: String, attributes: SVGPaintAttributes, language: String?, unknownAttributes: [String: String]) {
		self.kind = kind
		self.id = id
		self.attributes = attributes
		self.language = language
		self.unknownAttributes = unknownAttributes
	}

	private func foreignObject(x: Double, y: Double, width: Double, height: Double) -> SVGForeignObjectData {
		var result = SVGForeignObjectData(id: id, x: x, y: y, width: width, height: height, attributes: attributes,
			children: children, language: language, unknownAttributes: unknownAttributes)
		result.blocks = blocks
		return result
	}

	func buildElement() -> SVGElement {
		switch kind {
		case .group:
			.group(SVGGroupData(id: id, attributes: attributes, children: children, language: language, unknownAttributes: unknownAttributes))
		case .switch:
			.switch(SVGSwitchData(id: id, attributes: attributes, children: children, language: language, unknownAttributes: unknownAttributes))
		case .link(let href, let target, let download, let ping, let rel, let hreflang, let type, let referrerPolicy, let xlinkTitle):
			.link(SVGLinkData(id: id, href: href, target: target, download: download, ping: ping, rel: rel, hreflang: hreflang, type: type, referrerPolicy: referrerPolicy, xlinkTitle: xlinkTitle, attributes: attributes, children: children, language: language, unknownAttributes: unknownAttributes))
		case .svg(let x, let y, let width, let height, let viewBox, let preserveAspectRatio):
			.svg(SVGViewportData(id: id, x: x, y: y, width: width, height: height, viewBox: viewBox, preserveAspectRatio: preserveAspectRatio, attributes: attributes, children: children, language: language, unknownAttributes: unknownAttributes))
		case .foreignObject(let x, let y, let width, let height):
			.foreignObject(foreignObject(x: x, y: y, width: width, height: height))
		case .symbol:
			.unknown(SVGUnknownElementData(id: id, name: "symbol", namespaceURI: SVGParser.svgNamespaceURI, attributes: attributes, children: children, language: language, unknownAttributes: unknownAttributes))
		case .unknown(let name, let namespaceURI):
			.unknown(SVGUnknownElementData(id: id, name: name, namespaceURI: namespaceURI, attributes: attributes, children: children, language: language, unknownAttributes: unknownAttributes))
		}
	}

	func buildSymbolData() -> SVGSymbolData {
		switch kind {
		case .symbol(let x, let y, let width, let height, let viewBox, let preserveAspectRatio, let refX, let refY):
			SVGSymbolData(id: id, x: x, y: y, width: width, height: height, viewBox: viewBox, preserveAspectRatio: preserveAspectRatio, refX: refX, refY: refY, attributes: attributes, children: children, language: language, unknownAttributes: unknownAttributes)
		case .group, .switch, .link, .svg, .foreignObject, .unknown:
			SVGSymbolData(id: id, x: 0, y: 0, width: 0, height: 0, viewBox: nil, attributes: attributes, children: children, language: language, unknownAttributes: unknownAttributes)
		}
	}
}

/// Mutable builder used during SVG text parsing.
private final class SVGTextBuilder {
	let id: String
	let x: Double
	let y: Double
	let xValues: [Double]
	let yValues: [Double]
	let dxValues: [Double]
	let dyValues: [Double]
	let rotateValues: [Double]
	let fontSize: Double
	let fontFamily: String
	let fontWeight: String
	let textAnchor: SVGTextAnchor
	let dominantBaseline: SVGTextDominantBaseline
	let whiteSpace: SVGTextWhiteSpace
	let attributes: SVGPaintAttributes
	let language: String?
	let unknownAttributes: [String: String]
	var spans: [SVGTextSpan] = []
	var inlineLinks: [SVGElement] = []
	enum PendingSpace { case standalone, trailing }
	var pendingSpace: PendingSpace?
	var lastLaidOutSpan: Int?
	var characterCount = 0

	init(id: String, x: Double, y: Double, xValues: [Double], yValues: [Double], dxValues: [Double], dyValues: [Double], rotateValues: [Double], fontSize: Double, fontFamily: String, fontWeight: String, textAnchor: SVGTextAnchor, dominantBaseline: SVGTextDominantBaseline, whiteSpace: SVGTextWhiteSpace, attributes: SVGPaintAttributes, language: String?, unknownAttributes: [String: String]) {
		self.id = id
		self.x = x
		self.y = y
		self.xValues = xValues
		self.yValues = yValues
		self.dxValues = dxValues
		self.dyValues = dyValues
		self.rotateValues = rotateValues
		self.fontSize = fontSize
		self.fontFamily = fontFamily
		self.fontWeight = fontWeight
		self.textAnchor = textAnchor
		self.dominantBaseline = dominantBaseline
		self.whiteSpace = whiteSpace
		self.attributes = attributes
		self.language = language
		self.unknownAttributes = unknownAttributes
	}
}

/// A text content element may span several text fragments and child scopes.
private struct SVGTextScope {
	let attributes: SVGPaintAttributes
	let path: SVGTextPathData?
	let positioning: SVGTextSpanPositioning
	let start: Int
	let inlineLinkIndex: Int?
}

private struct SVGTextSpanPositioning {
	static let empty = SVGTextSpanPositioning(xValues: [], yValues: [], dxValues: [], dyValues: [], rotateValues: [], textAnchor: nil, dominantBaseline: nil, alignmentBaseline: nil, whiteSpace: nil, unknownAttributes: [:])

	let xValues: [Double]
	let yValues: [Double]
	let dxValues: [Double]
	let dyValues: [Double]
	let rotateValues: [Double]
	let textAnchor: SVGTextAnchor?
	let dominantBaseline: SVGTextDominantBaseline?
	let alignmentBaseline: SVGTextAlignmentBaseline?
	let whiteSpace: SVGTextWhiteSpace?
	let unknownAttributes: [String: String]
}

/// Mutable builder used during SVG title parsing.
private final class SVGTitleBuilder {
	let id: String
	let parentID: String?
	let isRootTitle: Bool
	let language: String?
	let unknownAttributes: [String: String]
	let xmlSpaceMode: SVGXMLSpaceMode

	init(id: String, parentID: String?, isRootTitle: Bool, language: String?, unknownAttributes: [String: String], xmlSpaceMode: SVGXMLSpaceMode) {
		self.id = id
		self.parentID = parentID
		self.isRootTitle = isRootTitle
		self.language = language
		self.unknownAttributes = unknownAttributes
		self.xmlSpaceMode = xmlSpaceMode
	}
}

/// Mutable builder used during SVG desc parsing.
private final class SVGDescriptionBuilder {
	let id: String
	let parentID: String?
	let isRootDescription: Bool
	let language: String?
	let unknownAttributes: [String: String]
	let xmlSpaceMode: SVGXMLSpaceMode

	init(id: String, parentID: String?, isRootDescription: Bool, language: String?, unknownAttributes: [String: String], xmlSpaceMode: SVGXMLSpaceMode) {
		self.id = id
		self.parentID = parentID
		self.isRootDescription = isRootDescription
		self.language = language
		self.unknownAttributes = unknownAttributes
		self.xmlSpaceMode = xmlSpaceMode
	}
}

/// Mutable builder used during SVG metadata parsing.
private final class SVGMetadataBuilder {
	let id: String
	let parentID: String?
	let isRootMetadata: Bool
	let language: String?
	let unknownAttributes: [String: String]
	var children: [SVGMetadataNode] = []
	var elementStack: [SVGMetadataElementBuilder] = []

	init(id: String, parentID: String?, isRootMetadata: Bool, language: String?, unknownAttributes: [String: String]) {
		self.id = id
		self.parentID = parentID
		self.isRootMetadata = isRootMetadata
		self.language = language
		self.unknownAttributes = unknownAttributes
	}
}

/// Mutable builder used during metadata XML subtree parsing.
private final class SVGMetadataElementBuilder {
	let name: String
	let localName: String
	let namespaceURI: String?
	let attributes: [String: String]
	var children: [SVGMetadataNode] = []

	init(name: String, localName: String, namespaceURI: String?, attributes: [String: String]) {
		self.name = name
		self.localName = localName
		self.namespaceURI = namespaceURI
		self.attributes = attributes
	}

	func build() -> SVGMetadataElementData {
		SVGMetadataElementData(name: name, localName: localName, namespaceURI: namespaceURI, attributes: attributes, children: children)
	}
}

private struct SVGGradientStopStyle {
	var stopColor: SVGGradientStopColor = .color(.black)
	var currentColor: Color = .black
	var opacity: Double = 1
}
