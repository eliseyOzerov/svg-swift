import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import SwiftSVG
import SwiftUI
import UniformTypeIdentifiers

struct FeatureExample {
	let slug: String
	let title: String
	let category: String
	let rendererStatus: RendererStatus
	let note: String
	let width: Int
	let height: Int
	let hasVideoPreview: Bool
	let svg: String
}

let duotoneLight = "#e5e7eb"
let transformOriginalLight = "#d1d5db"
let duotoneDark = "#111827"
let galleryAssetVersion = "native-paint"
let previewImageWidth = 144
let videoPreviewSlugs: Set<String> = [
	"animate",
	"animate-transform",
	"animate-motion",
	"mpath",
	"discard-animation",
	"set-animation",
]

let colorSpecificSlugs: Set<String> = [
	"paint-fill",
	"paint-fill-opacity",
	"paint-stroke",
	"paint-stroke-opacity",
	"paint-current-color",
	"gradient-linear",
	"gradient-radial",
	"gradient-stop-offset",
	"gradient-stop-opacity",
	"gradient-object-bounding-box",
	"gradient-user-space",
	"gradient-transform",
	"gradient-spread-pad",
	"gradient-spread-reflect",
	"gradient-spread-repeat",
	"pattern",
	"pattern-content-units",
	"mask-element",
	"mask-property",
	"mask-units",
	"mask-content-units",
	"text-tspan",
	"set-animation",
	"fe-drop-shadow",
	"fe-flood",
]

enum RendererStatus: String {
	case rendered = "Rendered"
	case partial = "Partial"
	case modelOnly = "Model only"
	case staticOnly = "Static only"
}

let containerExamples = [
	example("nested-svg-viewport", "Nested <svg> viewport", "Document and Containers", .rendered, "Nested SVG children paint inside their own viewport.") {
		"""
		<svg x="28" y="18" width="64" height="44" viewBox="0 0 80 40" preserveAspectRatio="xMidYMid meet">
			<rect width="80" height="40" fill="#dbeafe"/>
			<circle cx="40" cy="20" r="16" fill="#2563eb"/>
		</svg>
		"""
	},
	example("viewbox-preserve-meet", "viewBox meet", "Document and Containers", .rendered, "The document is uniformly fitted into the viewport.") {
		"""
		<svg x="22" y="12" width="76" height="56" viewBox="0 0 80 40" preserveAspectRatio="xMidYMid meet">
			<rect width="80" height="40" fill="#dcfce7"/>
			<circle cx="20" cy="20" r="13" fill="#16a34a"/>
			<rect x="44" y="10" width="24" height="20" fill="#15803d"/>
		</svg>
		"""
	},
	example("preserve-aspect-none", "preserveAspectRatio none", "Document and Containers", .rendered, "The nested viewport uses non-uniform scaling.") {
		"""
		<svg x="24" y="12" width="72" height="56" viewBox="0 0 80 40" preserveAspectRatio="none">
			<rect width="80" height="40" fill="#fef3c7"/>
			<circle cx="40" cy="20" r="15" fill="#f97316"/>
		</svg>
		"""
	},
	example("preserve-aspect-slice", "preserveAspectRatio slice", "Document and Containers", .rendered, "The nested viewport covers and crops the viewBox.") {
		"""
		<svg x="26" y="12" width="68" height="56" viewBox="0 0 120 50" preserveAspectRatio="xMidYMid slice">
			<rect width="120" height="50" fill="#fce7f3"/>
			<circle cx="20" cy="25" r="16" fill="#db2777"/>
			<circle cx="100" cy="25" r="16" fill="#be185d"/>
		</svg>
		"""
	},
	example("group-container", "<g>", "Document and Containers", .rendered, "Groups apply transforms and inherited paint to children.") {
		"""
		<g transform="translate(28 18)" fill="#38bdf8" stroke="#075985" stroke-width="3">
			<rect width="28" height="28"/>
			<circle cx="54" cy="14" r="14"/>
		</g>
		"""
	},
	example("defs-hidden", "<defs>", "Document and Containers", .rendered, "Definitions stay hidden until referenced.") {
		"""
		<defs>
			<rect id="hidden-def" x="12" y="12" width="96" height="56" fill="#ef4444"/>
		</defs>
		<rect x="36" y="24" width="48" height="32" rx="8" fill="#22c55e"/>
		"""
	},
	example("symbol-use", "<symbol> + <use>", "Document and Containers", .rendered, "Simple symbol references render through <use>.") {
		"""
		<defs>
			<symbol id="spark" viewBox="0 0 64 64">
				<path d="M32 4 L40 24 L60 32 L40 40 L32 60 L24 40 L4 32 L24 24 Z" fill="#facc15" stroke="#92400e" stroke-width="4" stroke-linejoin="round"/>
			</symbol>
		</defs>
		<use href="#spark" x="22" y="12" width="34" height="34"/>
		<use href="#spark" x="64" y="26" width="38" height="38" transform="rotate(12 83 45)"/>
		"""
	},
	example("switch-container", "<switch>", "Document and Containers", .rendered, "The selected switch child renders as a normal container.") {
		"""
		<switch>
			<g>
				<rect x="24" y="20" width="72" height="40" rx="16" fill="#eef2ff"/>
				<circle cx="44" cy="40" r="10" fill="#6366f1"/>
				<path d="M62 40 H86" stroke="#475569" stroke-width="7" stroke-linecap="round"/>
			</g>
		</switch>
		"""
	},
	example("link-container", "<a>", "Document and Containers", .rendered, "Links render their SVG children; interaction metadata is preserved separately.") {
		"""
		<a href="https://www.w3.org/TR/SVG/">
			<rect x="24" y="18" width="72" height="44" rx="14" fill="#dbeafe" stroke="#60a5fa" stroke-width="3"/>
			<path d="M44 42 L56 30 L74 48" fill="none" stroke="#2563eb" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/>
		</a>
		"""
	},
	example("view-element", "<view>", "Document and Containers", .rendered, "This preview shows the initial view. A local link can select the named viewport.") {
		"""
		<defs>
			<view id="detail" viewBox="20 20 60 40"/>
		</defs>
		<rect x="24" y="22" width="72" height="36" rx="10" fill="#e2e8f0" stroke="#94a3b8" stroke-width="3"/>
		"""
	},
]

let shapeExamples = [
	example("shape-path", "<path> element", "Basic Shapes", .rendered, "Path elements render through CGPath.") {
		##"<path d="M24 56 C36 18 66 18 96 56 Z" fill="#38bdf8" stroke="#075985" stroke-width="4"/>"##
	},
	example("shape-rect", "<rect>", "Basic Shapes", .rendered, "Rectangles render with fill and stroke.") {
		##"<rect x="24" y="18" width="72" height="44" fill="#38bdf8" stroke="#075985" stroke-width="4"/>"##
	},
	example("shape-rounded-rx", "<rect rx>", "Basic Shapes", .rendered, "Rounded x radius is converted into the path.") {
		##"<rect x="22" y="18" width="76" height="44" rx="16" fill="#22c55e" stroke="#14532d" stroke-width="4"/>"##
	},
	example("shape-rounded-ry", "<rect ry>", "Basic Shapes", .rendered, "Rounded y radius is converted into the path.") {
		##"<rect x="22" y="18" width="76" height="44" ry="18" fill="#fb7185" stroke="#881337" stroke-width="4"/>"##
	},
	example("shape-circle", "<circle>", "Basic Shapes", .rendered, "Circles render as CGPath ellipses.") {
		##"<circle cx="60" cy="40" r="24" fill="#f97316" stroke="#7c2d12" stroke-width="4"/>"##
	},
	example("shape-ellipse", "<ellipse>", "Basic Shapes", .rendered, "Ellipses render as CGPath ellipses.") {
		##"<ellipse cx="60" cy="40" rx="34" ry="20" fill="#a78bfa" stroke="#4c1d95" stroke-width="4"/>"##
	},
	example("shape-line", "<line>", "Basic Shapes", .rendered, "Lines render as stroked paths.") {
		##"<line x1="22" y1="58" x2="98" y2="22" stroke="#0f172a" stroke-width="8" stroke-linecap="round"/>"##
	},
	example("shape-polyline", "<polyline>", "Basic Shapes", .rendered, "Polylines render as open stroked paths.") {
		##"<polyline points="18,58 38,28 60,54 82,26 102,58" fill="none" stroke="#2563eb" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>"##
	},
	example("shape-polygon", "<polygon>", "Basic Shapes", .rendered, "Polygons render as closed paths.") {
		##"<polygon points="60,12 100,34 84,66 36,66 20,34" fill="#facc15" stroke="#713f12" stroke-width="4" stroke-linejoin="round"/>"##
	},
]

let pathExamples = [
	example("path-move-line", "M/L commands", "Path Data", .rendered, "Moveto and lineto path commands paint.") {
		##"<path d="M20 58 L48 22 L76 58 L100 30" fill="none" stroke="#2563eb" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/>"##
	},
	example("path-horizontal", "H command", "Path Data", .rendered, "Horizontal line commands paint.") {
		##"<path d="M18 30 H102 M18 52 H82" fill="none" stroke="#16a34a" stroke-width="7" stroke-linecap="round"/>"##
	},
	example("path-vertical", "V command", "Path Data", .rendered, "Vertical line commands paint.") {
		##"<path d="M34 18 V62 M60 18 V62 M86 18 V62" fill="none" stroke="#f97316" stroke-width="7" stroke-linecap="round"/>"##
	},
	example("path-cubic", "C command", "Path Data", .rendered, "Cubic Bezier commands paint.") {
		##"<path d="M16 54 C28 12 54 12 66 42 C78 72 94 66 104 26" fill="none" stroke="#dc2626" stroke-width="7" stroke-linecap="round"/>"##
	},
	example("path-smooth-cubic", "S command", "Path Data", .rendered, "Smooth cubic commands paint after cubic control reflection.") {
		##"<path d="M14 48 C30 12 48 12 62 42 S92 72 106 30" fill="none" stroke="#e11d48" stroke-width="7" stroke-linecap="round"/>"##
	},
	example("path-quadratic", "Q command", "Path Data", .rendered, "Quadratic Bezier commands paint.") {
		##"<path d="M16 56 Q60 8 104 56" fill="none" stroke="#0891b2" stroke-width="7" stroke-linecap="round"/>"##
	},
	example("path-smooth-quadratic", "T command", "Path Data", .rendered, "Smooth quadratic commands paint.") {
		##"<path d="M14 54 Q36 18 58 48 T106 46" fill="none" stroke="#7c3aed" stroke-width="7" stroke-linecap="round"/>"##
	},
	example("path-arc", "A command", "Path Data", .rendered, "Elliptical arcs are converted to cubic path segments.") {
		##"<path d="M18 58 A42 30 0 0 1 102 58 M24 28 A34 16 0 1 0 92 28" fill="none" stroke="#f97316" stroke-width="6" stroke-linecap="round"/>"##
	},
	example("path-close", "Z command", "Path Data", .rendered, "Closepath fills and closes the outline.") {
		##"<path d="M24 60 L60 16 L96 60 Z" fill="#facc15" stroke="#713f12" stroke-width="4" stroke-linejoin="round"/>"##
	},
	example("path-implicit-repeated", "Implicit repeated commands", "Path Data", .rendered, "Repeated command parameters become additional path segments.") {
		##"<path d="M20 58 44 22 68 58 92 22" fill="none" stroke="#16a34a" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/>"##
	},
]

let transformExamples = [
	example("transform-matrix", "matrix()", "Coordinate Systems and Transforms", .rendered, "Matrix transforms are applied before painting.") {
		##"<rect x="30" y="24" width="46" height="30" fill="#d1d5db"/><rect x="30" y="24" width="46" height="30" transform="matrix(1 0.18 -0.25 1 14 -4)" fill="#111827"/>"##
	},
	example("transform-translate", "translate()", "Coordinate Systems and Transforms", .rendered, "Translation moves rendered geometry.") {
		##"<rect x="18" y="22" width="40" height="34" fill="#d1d5db"/><rect x="18" y="22" width="40" height="34" transform="translate(42 0)" fill="#111827"/>"##
	},
	example("transform-scale", "scale()", "Coordinate Systems and Transforms", .rendered, "Scaling affects the painted path.") {
		##"<rect x="34" y="26" width="26" height="20" fill="#d1d5db"/><rect x="34" y="26" width="26" height="20" transform="scale(1.55 1.25)" fill="#111827"/>"##
	},
	example("transform-rotate", "rotate(angle)", "Coordinate Systems and Transforms", .rendered, "Rotation around the origin is applied.") {
		##"<rect x="34" y="16" width="44" height="30" fill="#d1d5db"/><rect x="34" y="16" width="44" height="30" transform="rotate(18)" fill="#111827"/>"##
	},
	example("transform-rotate-center", "rotate(angle cx cy)", "Coordinate Systems and Transforms", .rendered, "Centered rotation is applied around the provided pivot.") {
		##"<rect x="36" y="24" width="48" height="32" fill="#d1d5db"/><rect x="36" y="24" width="48" height="32" transform="rotate(24 60 40)" fill="#111827"/>"##
	},
	example("transform-skew-x", "skewX()", "Coordinate Systems and Transforms", .rendered, "Horizontal skew transforms paint.") {
		##"<rect x="34" y="22" width="52" height="36" fill="#d1d5db"/><rect x="34" y="22" width="52" height="36" transform="skewX(-18)" fill="#111827"/>"##
	},
	example("transform-skew-y", "skewY()", "Coordinate Systems and Transforms", .rendered, "Vertical skew transforms paint.") {
		##"<rect x="34" y="22" width="52" height="36" fill="#d1d5db"/><rect x="34" y="22" width="52" height="36" transform="skewY(14)" fill="#111827"/>"##
	},
	example("vector-effect", "vector-effect", "Coordinate Systems and Transforms", .rendered, "The stroke stays eight units wide after vertical scaling.") {
		##"<path d="M24 40 H96" transform="scale(1 2)" vector-effect="non-scaling-stroke" stroke="#ef4444" stroke-width="8" stroke-linecap="round"/>"##
	},
]

let styleExamples = [
	example("style-inline", "Inline style", "Styling and Cascade", .rendered, "Inline style declarations feed native paint attributes.") {
		##"<rect x="24" y="18" width="72" height="44" style="fill:#22c55e;stroke:#14532d;stroke-width:4"/>"##
	},
	example("style-element", "<style>", "Styling and Cascade", .rendered, "Simple matching style rules affect painted geometry.") {
		##"<style>.chip{fill:#38bdf8;stroke:#075985;stroke-width:4}</style><rect class="chip" x="24" y="18" width="72" height="44" rx="14"/>"##
	},
	example("style-media", "<style media>", "Styling and Cascade", .rendered, "Matching media-filtered rules are applied by the parser.") {
		##"<style media="all">.media{fill:#f97316;stroke:#7c2d12;stroke-width:4}</style><circle class="media" cx="60" cy="40" r="24"/>"##
	},
]

let paintExamples = [
	example("paint-fill", "fill", "Painting", .rendered, "Solid fill paint renders.") {
		##"<rect x="24" y="18" width="72" height="44" fill="#38bdf8"/>"##
	},
	example("paint-fill-opacity", "fill-opacity", "Painting", .rendered, "Fill opacity multiplies solid paint.") {
		##"<circle cx="48" cy="40" r="26" fill="#ef4444" fill-opacity="0.7"/><circle cx="72" cy="40" r="26" fill="#3b82f6" fill-opacity="0.7"/>"##
	},
	example("paint-fill-rule-nonzero", "fill-rule nonzero", "Painting", .rendered, "Nonzero fill rule paints nested winding normally.") {
		##"<path d="M20 14 H100 V66 H20 Z M38 30 H82 V50 H38 Z" fill="#a855f7" fill-rule="nonzero" opacity="0.82"/>"##
	},
	example("paint-fill-rule-evenodd", "fill-rule evenodd", "Painting", .rendered, "Even-odd fill rule cuts out the inner path.") {
		##"<path d="M20 14 H100 V66 H20 Z M38 30 H82 V50 H38 Z" fill="#a855f7" fill-rule="evenodd" opacity="0.82"/>"##
	},
	example("paint-stroke", "stroke", "Painting", .rendered, "Solid stroke paint renders.") {
		##"<path d="M18 52 C42 18 78 18 102 52" fill="none" stroke="#2563eb" stroke-width="8" stroke-linecap="round"/>"##
	},
	example("paint-stroke-width", "stroke-width", "Painting", .rendered, "Stroke width affects painted outlines.") {
		##"<path d="M18 28 H102" stroke="#94a3b8" stroke-width="3" stroke-linecap="round"/><path d="M18 52 H102" stroke="#0f172a" stroke-width="10" stroke-linecap="round"/>"##
	},
	example("paint-stroke-opacity", "stroke-opacity", "Painting", .rendered, "Stroke opacity multiplies stroke paint.") {
		##"<path d="M18 40 H102" stroke="#ef4444" stroke-width="16" stroke-opacity="0.45" stroke-linecap="round"/>"##
	},
	example("paint-linecap-butt", "stroke-linecap butt", "Painting", .rendered, "Butt caps end exactly on the path endpoints.") {
		##"<path d="M24 40 H96" stroke="#ef4444" stroke-width="14" stroke-linecap="butt"/>"##
	},
	example("paint-linecap-round", "stroke-linecap round", "Painting", .rendered, "Round caps extend the path with semicircles.") {
		##"<path d="M24 40 H96" stroke="#22c55e" stroke-width="14" stroke-linecap="round"/>"##
	},
	example("paint-linecap-square", "stroke-linecap square", "Painting", .rendered, "Square caps extend the path with square ends.") {
		##"<path d="M24 40 H96" stroke="#3b82f6" stroke-width="14" stroke-linecap="square"/>"##
	},
	example("paint-linejoin-miter", "stroke-linejoin miter", "Painting", .rendered, "Miter joins create pointed corners.") {
		##"<polyline points="26,60 60,18 94,60" fill="none" stroke="#0f172a" stroke-width="12" stroke-linejoin="miter"/>"##
	},
	example("paint-linejoin-round", "stroke-linejoin round", "Painting", .rendered, "Round joins create curved corners.") {
		##"<polyline points="26,60 60,18 94,60" fill="none" stroke="#a855f7" stroke-width="12" stroke-linejoin="round"/>"##
	},
	example("paint-linejoin-bevel", "stroke-linejoin bevel", "Painting", .rendered, "Bevel joins flatten corners.") {
		##"<polyline points="26,60 60,18 94,60" fill="none" stroke="#f97316" stroke-width="12" stroke-linejoin="bevel"/>"##
	},
	example("paint-miterlimit", "stroke-miterlimit", "Painting", .rendered, "Miter limit affects sharp stroked corners.") {
		##"<polyline points="30,62 60,18 90,62" fill="none" stroke="#475569" stroke-width="10" stroke-linejoin="miter" stroke-miterlimit="1"/>"##
	},
	example("paint-dasharray", "stroke-dasharray", "Painting", .rendered, "Dash arrays are passed to SwiftUI stroke style.") {
		##"<path d="M18 40 H102" stroke="#0f172a" stroke-width="8" stroke-linecap="round" stroke-dasharray="10 8"/>"##
	},
	example("paint-dashoffset", "stroke-dashoffset", "Painting", .rendered, "Dash offsets shift the dash phase.") {
		##"<path d="M18 30 H102" stroke="#cbd5e1" stroke-width="7" stroke-dasharray="10 7"/><path d="M18 52 H102" stroke="#2563eb" stroke-width="7" stroke-dasharray="10 7" stroke-dashoffset="9"/>"##
	},
	example("paint-order", "paint-order", "Painting", .rendered, "Paint order is honored for fill, stroke, and marker passes.") {
		##"<path d="M26 60 L60 16 L94 60 Z" fill="#facc15" stroke="#713f12" stroke-width="12" paint-order="stroke fill markers" stroke-linejoin="round"/>"##
	},
	example("paint-current-color", "currentColor", "Painting", .rendered, "currentColor resolves into fill or stroke paint.") {
		##"<g color="#2563eb"><circle cx="46" cy="40" r="22" fill="currentColor"/><path d="M74 24 L96 56" stroke="currentColor" stroke-width="8" stroke-linecap="round"/></g>"##
	},
	example("paint-rendering-hints", "rendering hints", "Painting", .rendered, "The rectangle uses crispEdges. Text and image hints need their own examples.") {
		##"<rect x="24" y="18" width="72" height="44" rx="10" fill="#e2e8f0" stroke="#64748b" stroke-width="4" color-rendering="optimizeQuality" shape-rendering="crispEdges" text-rendering="geometricPrecision" image-rendering="pixelated"/>"##
	},
]

let gradientAndPatternExamples = [
	example("gradient-linear", "<linearGradient>", "Gradients and Patterns", .rendered, "Linear gradient paint servers render natively.") {
		##"<defs><linearGradient id="g"><stop offset="0" stop-color="#38bdf8"/><stop offset="1" stop-color="#ec4899"/></linearGradient></defs><rect width="120" height="80" fill="url(#g)"/>"##
	},
	example("gradient-radial", "<radialGradient>", "Gradients and Patterns", .rendered, "Radial gradient paint servers render natively.") {
		##"<defs><radialGradient id="g"><stop offset="0" stop-color="#fef08a"/><stop offset="1" stop-color="#f97316"/></radialGradient></defs><rect width="120" height="80" fill="url(#g)"/>"##
	},
	example("gradient-stop-offset", "<stop> offset", "Gradients and Patterns", .rendered, "Stop offsets control native gradient interpolation.") {
		##"<defs><linearGradient id="g"><stop offset="0.2" stop-color="#22c55e"/><stop offset="0.8" stop-color="#2563eb"/></linearGradient></defs><rect width="120" height="80" fill="url(#g)"/>"##
	},
	example("gradient-stop-opacity", "stop-opacity", "Gradients and Patterns", .rendered, "Stop opacity contributes to native gradient stop alpha.") {
		##"<defs><linearGradient id="g"><stop offset="0" stop-color="#ef4444" stop-opacity="0.1"/><stop offset="1" stop-color="#ef4444" stop-opacity="1"/></linearGradient></defs><rect width="120" height="80" fill="url(#g)"/>"##
	},
	example("gradient-object-bounding-box", "gradientUnits objectBoundingBox", "Gradients and Patterns", .rendered, "Object-bounding-box gradient units map through the target bounds.") {
		##"<defs><linearGradient id="g" gradientUnits="objectBoundingBox" x1="0" x2="1"><stop offset="0" stop-color="#38bdf8"/><stop offset="1" stop-color="#0f172a"/></linearGradient></defs><rect width="120" height="80" fill="url(#g)"/>"##
	},
	example("gradient-user-space", "gradientUnits userSpaceOnUse", "Gradients and Patterns", .rendered, "User-space gradient units render in SVG user coordinates.") {
		##"<defs><linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" x2="120"><stop offset="0" stop-color="#f97316"/><stop offset="1" stop-color="#7c2d12"/></linearGradient></defs><rect width="120" height="80" fill="url(#g)"/>"##
	},
	example("gradient-transform", "gradientTransform", "Gradients and Patterns", .rendered, "Gradient transforms are applied to native gradient geometry.") {
		##"<defs><linearGradient id="g" gradientTransform="rotate(20)"><stop offset="0" stop-color="#22c55e"/><stop offset="1" stop-color="#a855f7"/></linearGradient></defs><rect width="120" height="80" fill="url(#g)"/>"##
	},
	example("gradient-spread-pad", "spreadMethod pad", "Gradients and Patterns", .rendered, "Pad spread extends endpoint colors natively.") {
		##"<defs><linearGradient id="g" x2=".35" spreadMethod="pad"><stop offset="0" stop-color="#38bdf8"/><stop offset="1" stop-color="#2563eb"/></linearGradient></defs><rect width="120" height="80" fill="url(#g)"/>"##
	},
	example("gradient-spread-reflect", "spreadMethod reflect", "Gradients and Patterns", .rendered, "Reflect spread mirrors gradient stops natively.") {
		##"<defs><linearGradient id="g" x2=".35" spreadMethod="reflect"><stop offset="0" stop-color="#38bdf8"/><stop offset="1" stop-color="#2563eb"/></linearGradient></defs><rect width="120" height="80" fill="url(#g)"/>"##
	},
	example("gradient-spread-repeat", "spreadMethod repeat", "Gradients and Patterns", .rendered, "Repeat spread tiles gradient stops natively.") {
		##"<defs><linearGradient id="g" x2=".35" spreadMethod="repeat"><stop offset="0" stop-color="#38bdf8"/><stop offset="1" stop-color="#2563eb"/></linearGradient></defs><rect width="120" height="80" fill="url(#g)"/>"##
	},
	example("pattern", "<pattern>", "Gradients and Patterns", .rendered, "Simple pattern paint servers tile native SVG children.") {
		##"<defs><pattern id="p" width="12" height="12" patternUnits="userSpaceOnUse"><rect width="12" height="12" fill="#fef3c7"/><circle cx="6" cy="6" r="3" fill="#f97316"/></pattern></defs><rect width="120" height="80" fill="url(#p)"/>"##
	},
	example("pattern-content-units", "patternContentUnits", "Gradients and Patterns", .rendered, "Object-bounding-box pattern content units map tile children.") {
		##"<defs><pattern id="p" width=".25" height=".25" patternContentUnits="objectBoundingBox"><circle cx=".12" cy=".12" r=".05" fill="#2563eb"/></pattern></defs><rect width="120" height="80" fill="url(#p)"/>"##
	},
]

let clipMaskExamples = [
	example("clip-path-element", "<clipPath>", "Clipping, Masking, and Compositing", .rendered, "Clip path definitions apply their child geometry while rendering.") {
		##"<defs><clipPath id="clip"><circle cx="60" cy="40" r="24"/></clipPath></defs><rect x="28" y="12" width="64" height="56" fill="#38bdf8" clip-path="url(#clip)"/>"##
	},
	example("clip-path-property", "clip-path", "Clipping, Masking, and Compositing", .rendered, "Local clip-path URL references constrain native drawing.") {
		##"<defs><clipPath id="clip"><path d="M20 40 L60 14 L100 40 L60 66 Z"/></clipPath></defs><rect x="20" y="14" width="80" height="52" fill="#22c55e" clip-path="url(#clip)"/>"##
	},
	example("clip-rule", "clip-rule", "Clipping, Masking, and Compositing", .rendered, "Even-odd clip rules cut holes in clip path geometry.") {
		##"<defs><clipPath id="clip"><path d="M18 12 H102 V68 H18 Z M40 30 H80 V50 H40 Z" clip-rule="evenodd"/></clipPath></defs><rect x="18" y="12" width="84" height="56" fill="#a855f7" clip-path="url(#clip)"/>"##
	},
	example("clip-path-units", "clipPathUnits", "Clipping, Masking, and Compositing", .rendered, "Object-bounding-box clip path units scale against the clipped element.") {
		##"<defs><clipPath id="clip" clipPathUnits="objectBoundingBox"><circle cx=".5" cy=".5" r=".35"/></clipPath></defs><rect x="20" y="14" width="80" height="52" fill="#f97316" clip-path="url(#clip)"/>"##
	},
	example("mask-element", "<mask>", "Clipping, Masking, and Compositing", .rendered, "Mask definitions apply their rendered luminance coverage.") {
		##"<defs><mask id="mask"><rect width="120" height="80" fill="white"/><circle cx="60" cy="40" r="20" fill="black"/></mask></defs><rect x="22" y="14" width="76" height="52" fill="#2563eb" mask="url(#mask)"/>"##
	},
	example("mask-property", "mask", "Clipping, Masking, and Compositing", .rendered, "Local mask URL references constrain native drawing.") {
		##"<defs><mask id="mask"><circle cx="60" cy="40" r="28" fill="white"/></mask></defs><rect x="20" y="12" width="80" height="56" fill="#ec4899" mask="url(#mask)"/>"##
	},
	example("mask-units", "maskUnits", "Clipping, Masking, and Compositing", .rendered, "User-space mask regions clip the rendered mask source.") {
		##"<defs><mask id="mask" maskUnits="userSpaceOnUse" x="28" y="18" width="64" height="44"><rect width="120" height="80" fill="white"/></mask></defs><rect width="120" height="80" fill="#14b8a6" mask="url(#mask)"/>"##
	},
	example("mask-content-units", "maskContentUnits", "Clipping, Masking, and Compositing", .rendered, "Object-bounding-box mask contents scale against the masked element.") {
		##"<defs><mask id="mask" maskContentUnits="objectBoundingBox"><circle cx=".5" cy=".5" r=".35" fill="white"/></mask></defs><rect x="20" y="12" width="80" height="56" fill="#facc15" mask="url(#mask)"/>"##
	},
	example("opacity", "opacity", "Clipping, Masking, and Compositing", .rendered, "Element and group opacity are applied while rendering.") {
		##"<circle cx="48" cy="40" r="26" fill="#ef4444" opacity="0.68"/><circle cx="72" cy="40" r="26" fill="#2563eb" opacity="0.68"/>"##
	},
]

let filterExamples = [
	filterExample("filter-element", "<filter>", status: .rendered, "A local filter blurs the source shape.", ##"<feGaussianBlur stdDeviation="4"/>"##),
	filterExample("filter-units", "filterUnits", status: .rendered, "The filter region follows the shape’s bounding box.", ##"<feOffset dx="8" dy="8"/>"##),
	filterExample("primitive-units", "primitiveUnits", status: .rendered, "The offset uses the document’s user units.", ##"<feOffset dx="8" dy="8"/>"##),
	filterExample("fe-gaussian-blur", "<feGaussianBlur>", status: .rendered, "Both axes use a standard deviation of five user units.", ##"<feGaussianBlur stdDeviation="5"/>"##),
	filterExample("fe-drop-shadow", "<feDropShadow>", status: .rendered, "A blurred, offset shadow appears behind the source.", ##"<feDropShadow dx="0" dy="8" stdDeviation="4" flood-color="#0f172a" flood-opacity="0.35"/>"##),
	filterExample("fe-blend", "<feBlend>", status: .rendered, "Multiply combines the two input colors.", ##"<feBlend mode="multiply"/>"##),
	filterExample("fe-color-matrix", "<feColorMatrix>", status: .rendered, "Zero saturation removes the source color.", ##"<feColorMatrix type="saturate" values="0"/>"##),
	filterExample("fe-component-transfer", "<feComponentTransfer>", status: .rendered, "The alpha table remaps opacity.", ##"<feComponentTransfer><feFuncA type="table" tableValues="0 1"/></feComponentTransfer>"##),
	filterExample("fe-func-r", "<feFuncR>", status: .rendered, "The linear function scales the red channel.", ##"<feComponentTransfer><feFuncR type="linear" slope="0.2"/></feComponentTransfer>"##),
	filterExample("fe-func-g", "<feFuncG>", status: .rendered, "The linear function scales the green channel.", ##"<feComponentTransfer><feFuncG type="linear" slope="0.2"/></feComponentTransfer>"##),
	filterExample("fe-func-b", "<feFuncB>", status: .rendered, "The linear function scales the blue channel.", ##"<feComponentTransfer><feFuncB type="linear" slope="0.2"/></feComponentTransfer>"##),
	filterExample("fe-func-a", "<feFuncA>", status: .rendered, "The table remaps transparent and opaque endpoints.", ##"<feComponentTransfer><feFuncA type="table" tableValues="0.2 1"/></feComponentTransfer>"##),
	filterExample("fe-composite", "<feComposite>", status: .rendered, "XOR keeps areas where only one input contributes.", ##"<feComposite operator="xor"/>"##),
	filterExample("fe-convolve-matrix", "<feConvolveMatrix>", status: .rendered, "A three-by-three kernel sharpens the shape’s edges.", ##"<feConvolveMatrix order="3" kernelMatrix="0 -1 0 -1 5 -1 0 -1 0"/>"##),
	filterExample("fe-diffuse-lighting", "<feDiffuseLighting>", status: .rendered, "The source alpha defines the illuminated surface.", ##"<feDiffuseLighting surfaceScale="2"><feDistantLight azimuth="45" elevation="60"/></feDiffuseLighting>"##),
	filterExample("fe-displacement-map", "<feDisplacementMap>", status: .rendered, "The red and green channels shift sample coordinates.", ##"<feDisplacementMap scale="12" xChannelSelector="R" yChannelSelector="G"/>"##),
	filterExample("fe-distant-light", "<feDistantLight>", status: .rendered, "Azimuth and elevation set a parallel light direction.", ##"<feDiffuseLighting><feDistantLight azimuth="45" elevation="60"/></feDiffuseLighting>"##),
	filterExample("fe-flood", "<feFlood>", status: .rendered, "A translucent orange fills the filter region.", ##"<feFlood flood-color="#f97316" flood-opacity="0.5"/>"##),
	filterExample("fe-image", "<feImage>", status: .rendered, "The local reference draws the original shape without recursing.", ##"<feImage href="#source"/>"##),
	filterExample("fe-merge", "<feMerge>", status: .rendered, "The merge draws its input layers in document order.", ##"<feMerge><feMergeNode in="SourceGraphic"/></feMerge>"##),
	filterExample("fe-merge-node", "<feMergeNode>", status: .rendered, "This node selects SourceGraphic for the merge.", ##"<feMerge><feMergeNode in="SourceGraphic"/></feMerge>"##),
	filterExample("fe-morphology", "<feMorphology>", status: .rendered, "Dilation expands the shape by three units.", ##"<feMorphology operator="dilate" radius="3"/>"##),
	filterExample("fe-offset", "<feOffset>", status: .rendered, "The shape moves eight units right and down.", ##"<feOffset dx="8" dy="8"/>"##),
	filterExample("fe-point-light", "<fePointLight>", status: .rendered, "A light above the surface illuminates the source.", ##"<feDiffuseLighting><fePointLight x="40" y="20" z="80"/></feDiffuseLighting>"##),
	filterExample("fe-specular-lighting", "<feSpecularLighting>", status: .rendered, "The point light produces a specular highlight.", ##"<feSpecularLighting surfaceScale="2"><fePointLight x="40" y="20" z="80"/></feSpecularLighting>"##),
	filterExample("fe-spot-light", "<feSpotLight>", status: .rendered, "The light points toward the specified location.", ##"<feSpecularLighting><feSpotLight x="40" y="20" z="80" pointsAtX="60" pointsAtY="40"/></feSpecularLighting>"##),
	filterExample("fe-tile", "<feTile>", status: .rendered, "The primitive repeats the input over the filter region.", ##"<feTile/>"##),
	filterExample("fe-turbulence", "<feTurbulence>", status: .rendered, "Two octaves of noise generate the texture.", ##"<feTurbulence baseFrequency="0.05" numOctaves="2"/>"##),
]

let textExamples = [
	textExample("text-element", "<text>", status: .rendered, "Core Text shapes the glyphs for native drawing.", ##"<text x="60" y="42" text-anchor="middle" font-size="24" fill="#0f172a">SVG</text>"##),
	textExample("text-tspan", "<tspan>", status: .rendered, "Text spans render with inherited and overridden paint.", ##"<text x="28" y="42" font-size="20" fill="#0f172a">A<tspan fill="#f97316">B</tspan></text>"##),
	textExample("text-path", "<textPath>", status: .rendered, "The text follows the local cubic path.", ##"<defs><path id="wave" d="M16 50 C40 18 80 62 104 30"/></defs><path d="M16 50 C40 18 80 62 104 30" fill="none" stroke="#cbd5e1" stroke-width="4"/><text font-size="15"><textPath href="#wave">textPath</textPath></text>"##),
	textExample("text-positioning", "text x/y/dx/dy", status: .rendered, "Coordinate lists position individual characters.", ##"<text x="20 48" y="36" dx="0 8" dy="0 10" font-size="20">AB</text>"##),
	textExample("text-rotate", "text rotate", status: .rendered, "Each character rotates around its own origin.", ##"<text x="32" y="44" rotate="-12 12" font-size="20">rot</text>"##),
	textExample("text-anchor", "text-anchor", status: .rendered, "Start, middle, and end anchoring affect native text runs.", ##"<text x="60" y="42" text-anchor="middle" font-size="20">anchor</text>"##),
	textExample("dominant-baseline", "dominant-baseline", status: .rendered, "The middle baseline uses the font’s x-height.", ##"<text x="60" y="40" dominant-baseline="middle" text-anchor="middle" font-size="20">base</text>"##),
	textExample("alignment-baseline", "alignment-baseline", status: .rendered, "Baseline alignment depends on the span and parent.", ##"<text x="60" y="40" alignment-baseline="middle" text-anchor="middle" font-size="20">base</text>"##),
	textExample("white-space", "white-space", status: .rendered, "Preserved spaces separate the two letters.", ##"<text x="24" y="42" white-space="pre" font-size="20">A  B</text>"##),
]

let reuseAndMarkerExamples = [
	example("href-use", "href", "Reuse, Linking, and Markers", .rendered, "Unprefixed href works for simple <use> references.") {
		##"<defs><g id="badge"><circle cx="0" cy="0" r="16" fill="#38bdf8" stroke="#075985" stroke-width="4"/></g></defs><use href="#badge" x="42" y="40"/><use href="#badge" x="78" y="40"/>"##
	},
	example("xlink-href-use", "xlink:href", "Reuse, Linking, and Markers", .rendered, "Deprecated xlink:href is preserved and works for simple <use> references.") {
		##"<defs><g id="badge"><rect x="-14" y="-14" width="28" height="28" rx="7" fill="#f97316" stroke="#7c2d12" stroke-width="4"/></g></defs><use xmlns:xlink="http://www.w3.org/1999/xlink" xlink:href="#badge" x="42" y="40"/><use xmlns:xlink="http://www.w3.org/1999/xlink" xlink:href="#badge" x="78" y="40"/>"##
	},
	example("marker-element", "<marker>", "Reuse, Linking, and Markers", .rendered, "Marker definitions render when referenced by path geometry.") {
		##"<defs><marker id="arrow" markerUnits="userSpaceOnUse" viewBox="0 0 10 10" refX="10" refY="5" markerWidth="14" markerHeight="14"><path d="M0 0 L10 5 L0 10 Z" fill="#2563eb"/></marker></defs><path d="M22 40 H94" stroke="#2563eb" stroke-width="7" marker-end="url(#arrow)"/>"##
	},
	example("marker-start", "marker-start", "Reuse, Linking, and Markers", .rendered, "Start markers paint at the first path vertex.") {
		##"<defs><marker id="dot" markerUnits="userSpaceOnUse" viewBox="0 0 10 10" refX="5" refY="5" markerWidth="14" markerHeight="14"><circle cx="5" cy="5" r="4" fill="#2563eb"/></marker></defs><path d="M26 40 H98" stroke="#111827" stroke-width="7" marker-start="url(#dot)"/>"##
	},
	example("marker-mid", "marker-mid", "Reuse, Linking, and Markers", .rendered, "Mid markers paint at interior vertices.") {
		##"<defs><marker id="dot" markerUnits="userSpaceOnUse" viewBox="0 0 10 10" refX="5" refY="5" markerWidth="14" markerHeight="14"><circle cx="5" cy="5" r="4" fill="#2563eb"/></marker></defs><polyline points="20,58 60,22 100,58" fill="none" stroke="#111827" stroke-width="7" marker-mid="url(#dot)"/>"##
	},
	example("marker-end", "marker-end", "Reuse, Linking, and Markers", .rendered, "End markers paint at the final path vertex.") {
		##"<defs><marker id="arrow" markerUnits="userSpaceOnUse" viewBox="0 0 10 10" refX="10" refY="5" markerWidth="14" markerHeight="14"><path d="M0 0 L10 5 L0 10 Z" fill="#2563eb"/></marker></defs><path d="M22 40 H94" stroke="#111827" stroke-width="7" marker-end="url(#arrow)"/>"##
	},
	example("marker-orient", "marker orient", "Reuse, Linking, and Markers", .rendered, "Auto marker orientation follows the path tangent.") {
		##"<defs><marker id="arrow" orient="auto" markerUnits="userSpaceOnUse" viewBox="0 0 10 10" refX="10" refY="5" markerWidth="14" markerHeight="14"><path d="M0 0 L10 5 L0 10 Z" fill="#2563eb"/></marker></defs><path d="M22 58 C46 20 74 20 98 58" fill="none" stroke="#111827" stroke-width="7" marker-end="url(#arrow)"/>"##
	},
	example("marker-units", "markerUnits", "Reuse, Linking, and Markers", .rendered, "Stroke-width marker units scale marker viewports with stroke width.") {
		##"<defs><marker id="dot" markerUnits="strokeWidth" viewBox="0 0 10 10" refX="5" refY="5" markerWidth="2" markerHeight="2"><circle cx="5" cy="5" r="5" fill="#2563eb"/></marker></defs><path d="M20 28 H94" stroke="#111827" stroke-width="4" marker-end="url(#dot)"/><path d="M20 54 H90" stroke="#111827" stroke-width="8" marker-end="url(#dot)"/>"##
	},
	example("marker-viewbox", "marker viewBox", "Reuse, Linking, and Markers", .rendered, "Marker viewBox mapping fits marker children into the marker viewport.") {
		##"<defs><marker id="arrow" markerUnits="userSpaceOnUse" viewBox="0 0 20 20" refX="20" refY="10" markerWidth="16" markerHeight="16"><path d="M0 0 L20 10 L0 20 Z" fill="#2563eb"/></marker></defs><path d="M22 40 H94" stroke="#111827" stroke-width="7" marker-end="url(#arrow)"/>"##
	},
]

let embeddedAndDynamicExamples = [
	example("foreign-object", "<foreignObject>", "Embedded and Dynamic SVG", .rendered, "An inert XHTML text block shares the viewport with nested SVG.") {
		"""
		<foreignObject x="18" y="12" width="84" height="56">
			<body xmlns="http://www.w3.org/1999/xhtml">
				<div style="background:#fff;color:#000">HTML</div>
			</body>
			<svg x="24" y="18" width="48" height="30" viewBox="0 0 48 30">
				<rect width="48" height="30" rx="8" fill="#0f172a"/>
				<circle cx="18" cy="15" r="8" fill="#22c55e"/>
			</svg>
		</foreignObject>
		"""
	},
	example("animate", "<animate>", "Embedded and Dynamic SVG", .rendered, "Clock-based numeric animate values render on the native timeline.") {
		##"<circle cx="60" cy="40" r="28" fill="#d1d5db"/><circle cx="60" cy="40" r="12" fill="#22c55e"><animate attributeName="r" values="12;28;12" dur="2s" repeatCount="indefinite"/></circle>"##
	},
	example("animate-motion", "<animateMotion>", "Embedded and Dynamic SVG", .rendered, "The circle’s base position puts most of its motion below this crop.") {
		##"<path id="motion" d="M20 56 C42 18 78 62 100 24" fill="none" stroke="#cbd5e1" stroke-width="4"/><circle cx="20" cy="56" r="9" fill="#f97316"><animateMotion dur="2s"><mpath href="#motion"/></animateMotion></circle>"##
	},
	example("animate-transform", "<animateTransform>", "Embedded and Dynamic SVG", .rendered, "Clock-based transform animation renders for common transform types.") {
		##"<rect x="42" y="24" width="36" height="32" rx="8" fill="#d1d5db"/><rect x="42" y="24" width="36" height="32" rx="8" fill="#38bdf8"><animateTransform attributeName="transform" type="rotate" from="-32 60 40" to="32 60 40" dur="2s"/></rect>"##
	},
	example("set-animation", "<set>", "Embedded and Dynamic SVG", .rendered, "Set animation applies active presentation values at clock begin times.") {
		##"<rect x="28" y="20" width="64" height="40" rx="12" fill="#a855f7"><set attributeName="fill" to="#22c55e" begin="1s"/></rect>"##
	},
	example("discard-animation", "<discard>", "Embedded and Dynamic SVG", .rendered, "The native timeline removes the circle after one second. Chromium keeps it.") {
		##"<circle cx="60" cy="40" r="24" fill="#ef4444"><discard begin="1s"/></circle>"##
	},
	example("mpath", "<mpath>", "Embedded and Dynamic SVG", .rendered, "A referenced curve supplies the offset. The circle enters near the end.") {
		##"<path id="motion" d="M20 56 C42 18 78 62 100 24" fill="none" stroke="#cbd5e1" stroke-width="4"/><circle cx="20" cy="56" r="9" fill="#f97316"><animateMotion dur="2s"><mpath href="#motion"/></animateMotion></circle>"##
	},
]

func filterExample(_ slug: String, _ title: String, status rendererStatus: RendererStatus = .modelOnly, _ note: String, _ primitive: String) -> FeatureExample {
	example(slug, title, "Filters", rendererStatus, note) {
		"""
		<defs>
			<filter id="f" x="-40%" y="-40%" width="180%" height="180%" filterUnits="objectBoundingBox" primitiveUnits="userSpaceOnUse">
				\(primitive)
			</filter>
		</defs>
		<rect id="source" x="32" y="20" width="56" height="40" rx="12" fill="#2563eb" filter="url(#f)"/>
		"""
	}
}

func textExample(_ slug: String, _ title: String, status rendererStatus: RendererStatus = .modelOnly, _ note: String, _ textBody: String) -> FeatureExample {
	example(slug, title, "Text", rendererStatus, note) {
		"""
		<path d="M18 54 H102" stroke="#cbd5e1" stroke-width="3" stroke-linecap="round"/>
		\(textBody)
		"""
	}
}

func example(
	_ slug: String,
	_ title: String,
	_ category: String,
	_ rendererStatus: RendererStatus,
	_ note: String,
	width: Int = 240,
	height: Int = 160,
	body: () -> String
) -> FeatureExample {
	FeatureExample(
		slug: slug,
		title: title,
		category: category,
		rendererStatus: rendererStatus,
		note: note,
		width: width,
		height: height,
		hasVideoPreview: videoPreviewSlugs.contains(slug),
		svg: svg(normalizedPalette(body(), slug: slug))
	)
}

func normalizedPalette(_ source: String, slug: String) -> String {
	guard !colorSpecificSlugs.contains(slug) else { return source }
	var normalized = source
	normalized = replacingHexColors(in: normalized, pattern: "fill=\"(#[0-9A-Fa-f]{6})\"") { "fill=\"\(duotoneFill(for: $0))\"" }
	normalized = replacingHexColors(in: normalized, pattern: "stroke=\"(#[0-9A-Fa-f]{6})\"") { _ in "stroke=\"\(duotoneDark)\"" }
	normalized = replacingHexColors(in: normalized, pattern: "color=\"(#[0-9A-Fa-f]{6})\"") { _ in "color=\"\(duotoneDark)\"" }
	normalized = replacingHexColors(in: normalized, pattern: "stop-color=\"(#[0-9A-Fa-f]{6})\"") { _ in "stop-color=\"\(duotoneDark)\"" }
	normalized = replacingHexColors(in: normalized, pattern: "flood-color=\"(#[0-9A-Fa-f]{6})\"") { _ in "flood-color=\"\(duotoneDark)\"" }
	normalized = replacingHexColors(in: normalized, pattern: "fill:(#[0-9A-Fa-f]{6})") { "fill:\(duotoneFill(for: $0))" }
	normalized = replacingHexColors(in: normalized, pattern: "stroke:(#[0-9A-Fa-f]{6})") { _ in "stroke:\(duotoneDark)" }
	normalized = emphasizingStrokedFills(in: normalized)
	return normalized
}

func emphasizingStrokedFills(in source: String) -> String {
	let regex = try! NSRegularExpression(pattern: "<[^>]+>")
	let matches = regex.matches(in: source, range: NSRange(source.startIndex..<source.endIndex, in: source))
	guard !matches.isEmpty else { return source }
	var result = ""
	var lastIndex = source.startIndex
	for match in matches {
		guard let range = Range(match.range(at: 0), in: source) else { continue }
		result += source[lastIndex..<range.lowerBound]
		var tag = String(source[range])
		if tag.contains("stroke=\"\(duotoneDark)\"") {
			tag = tag.replacingOccurrences(of: "fill=\"\(duotoneDark)\"", with: "fill=\"\(duotoneLight)\"")
		}
		if tag.contains("stroke:\(duotoneDark)") {
			tag = tag.replacingOccurrences(of: "fill:\(duotoneDark)", with: "fill:\(duotoneLight)")
		}
		result += tag
		lastIndex = range.upperBound
	}
	result += source[lastIndex...]
	return result
}

func replacingHexColors(in source: String, pattern: String, replacement: (String) -> String) -> String {
	let regex = try! NSRegularExpression(pattern: pattern)
	let matches = regex.matches(in: source, range: NSRange(source.startIndex..<source.endIndex, in: source))
	guard !matches.isEmpty else { return source }
	var result = ""
	var lastIndex = source.startIndex
	for match in matches {
		guard let fullRange = Range(match.range(at: 0), in: source), let hexRange = Range(match.range(at: 1), in: source) else { continue }
		result += source[lastIndex..<fullRange.lowerBound]
		result += replacement(String(source[hexRange]))
		lastIndex = fullRange.upperBound
	}
	result += source[lastIndex...]
	return result
}

func duotoneFill(for hexColor: String) -> String {
	if hexColor.lowercased() == transformOriginalLight {
		return transformOriginalLight
	}
	let hex = String(hexColor.dropFirst())
	guard hex.count == 6, let value = Int(hex, radix: 16) else { return duotoneDark }
	let red = Double((value >> 16) & 0xff) / 255
	let green = Double((value >> 8) & 0xff) / 255
	let blue = Double(value & 0xff) / 255
	let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
	return luminance > 0.68 ? duotoneLight : duotoneDark
}

func svg(_ body: String) -> String {
	"""
	<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 80">
		<rect width="120" height="80" fill="#f8fafc"/>
	\(body)
	</svg>
	"""
}

enum FeatureGalleryRenderer {
	@MainActor
	static func renderAll(examples: [FeatureExample], packageRoot: URL, pngDirectory explicitPNGDirectory: URL? = nil) throws {
		let svgDirectory = packageRoot.appendingPathComponent("docs/feature-gallery/svg", isDirectory: true)
		let pngDirectory = explicitPNGDirectory ?? packageRoot.appendingPathComponent("docs/feature-gallery/png", isDirectory: true)
		let gifDirectory = packageRoot.appendingPathComponent("docs/feature-gallery/gif", isDirectory: true)
		let mp4Directory = packageRoot.appendingPathComponent("docs/feature-gallery/mp4", isDirectory: true)
		try FileManager.default.createDirectory(at: svgDirectory, withIntermediateDirectories: true)
		try FileManager.default.createDirectory(at: pngDirectory, withIntermediateDirectories: true)
		try FileManager.default.createDirectory(at: gifDirectory, withIntermediateDirectories: true)
		try FileManager.default.createDirectory(at: mp4Directory, withIntermediateDirectories: true)
		try writeIndex(examples: examples, packageRoot: packageRoot)

		for example in examples {
			let svgURL = svgDirectory.appendingPathComponent("\(example.slug).svg")
			let pngURL = pngDirectory.appendingPathComponent("\(example.slug).png")
			try example.svg.write(to: svgURL, atomically: true, encoding: .utf8)
			let document = try parseDocument(svgURL)
			try render(document, pngURL: pngURL, width: example.width, height: example.height)
			print("Rendered \(pngURL.path)")
			if example.rendererStatus == .rendered, example.hasVideoPreview {
				let gifURL = gifDirectory.appendingPathComponent("\(example.slug).gif")
				try renderGIF(document, gifURL: gifURL, width: example.width, height: example.height)
				print("Rendered \(gifURL.path)")
				let mp4URL = mp4Directory.appendingPathComponent("\(example.slug).mp4")
				try renderVideo(document, mp4URL: mp4URL, width: example.width, height: example.height)
				print("Rendered \(mp4URL.path)")
			}
		}
	}

	private static func writeIndex(examples: [FeatureExample], packageRoot: URL) throws {
		let indexURL = packageRoot.appendingPathComponent("docs/feature-gallery/features.md")
		var markdown = """
		# SVG View Visual Feature Matrix

		Generated by `docs/FeatureGallery.playground/Contents.swift`. SwiftSVG renders these examples through its public `SVG` view. Animated previews link to MP4 loops. The notes describe each example’s scope.

		"""
		var currentCategory: String?
		for example in examples {
			if currentCategory != example.category {
				if currentCategory != nil {
					markdown += """
					</tbody>
					</table>

					"""
				}
				currentCategory = example.category
				markdown += """

				## \(markdownEscaped(example.category))

				<table width="100%">
				<colgroup>
				<col width="33.33%">
				<col width="33.33%">
				<col width="33.33%">
				</colgroup>
				<thead>
				<tr>
				<th>Feature</th>
				<th>Preview</th>
				<th>Notes</th>
				</tr>
				</thead>
				<tbody>

				"""
			}
			let title = markdownEscaped(example.title)
			let note = markdownEscaped(example.note)
			let preview = previewHTML(for: example, pathPrefix: "")
			markdown += """
			<tr>
			<td width="33.33%">\(title)</td>
			<td width="33.33%">\(preview)</td>
			<td width="33.33%">\(note)</td>
			</tr>

			"""
		}
		if currentCategory != nil {
			markdown += """
			</tbody>
			</table>

			"""
		}
		try markdown.write(to: indexURL, atomically: true, encoding: .utf8)
	}

	static func previewHTML(for example: FeatureExample, pathPrefix: String) -> String {
		guard example.rendererStatus == .rendered else { return "" }
		let alt = htmlEscaped(example.title)
		let pngPath = "\(pathPrefix)png/\(example.slug).png?v=\(galleryAssetVersion)"
		if example.hasVideoPreview {
			let gifPath = "\(pathPrefix)gif/\(example.slug).gif?v=\(galleryAssetVersion)"
			let mp4Path = "\(pathPrefix)mp4/\(example.slug).mp4?v=\(galleryAssetVersion)"
			return "<a href=\"\(mp4Path)\"><img src=\"\(gifPath)\" alt=\"\(alt)\" width=\"\(previewImageWidth)\"></a>"
		}
		return "<img src=\"\(pngPath)\" alt=\"\(alt)\" width=\"\(previewImageWidth)\">"
	}

	private static func markdownEscaped(_ text: String) -> String {
		text
			.replacingOccurrences(of: "|", with: "\\|")
			.replacingOccurrences(of: "<", with: "&lt;")
			.replacingOccurrences(of: ">", with: "&gt;")
	}

	private static func htmlEscaped(_ text: String) -> String {
		text
			.replacingOccurrences(of: "&", with: "&amp;")
			.replacingOccurrences(of: "\"", with: "&quot;")
			.replacingOccurrences(of: "<", with: "&lt;")
			.replacingOccurrences(of: ">", with: "&gt;")
	}

	private static func parseDocument(_ svgURL: URL) throws -> SVGDocument {
		let svg = try String(contentsOf: svgURL, encoding: .utf8)
		guard let document = SVGParser().parse(svg) else {
			throw FeatureGalleryError.invalidSVG(svgURL.lastPathComponent)
		}
		return document
	}

	@MainActor
	private static func render(_ document: SVGDocument, pngURL: URL, width: Int, height: Int) throws {
		let image = try renderImage(document, width: width, height: height, animationTime: document.animations.isEmpty ? nil : 1.5)
		if FileManager.default.fileExists(atPath: pngURL.path) {
			try FileManager.default.removeItem(at: pngURL)
		}
		guard let destination = CGImageDestinationCreateWithURL(pngURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
			throw FeatureGalleryError.invalidRenderedPNG(pngURL)
		}
		CGImageDestinationAddImage(destination, image, nil)
		guard CGImageDestinationFinalize(destination) else {
			throw FeatureGalleryError.invalidRenderedPNG(pngURL)
		}
	}

	@MainActor
	private static func renderVideo(_ document: SVGDocument, mp4URL: URL, width: Int, height: Int) throws {
		let frameRate = 30
		let duration = 2
		let frameCount = frameRate * duration
		if FileManager.default.fileExists(atPath: mp4URL.path) {
			try FileManager.default.removeItem(at: mp4URL)
		}
		let writer = try AVAssetWriter(outputURL: mp4URL, fileType: .mp4)
		let input = AVAssetWriterInput(
			mediaType: .video,
			outputSettings: [
				AVVideoCodecKey: AVVideoCodecType.h264,
				AVVideoWidthKey: width,
				AVVideoHeightKey: height,
			]
		)
		let adaptor = AVAssetWriterInputPixelBufferAdaptor(
			assetWriterInput: input,
			sourcePixelBufferAttributes: [
				kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
				kCVPixelBufferWidthKey as String: width,
				kCVPixelBufferHeightKey as String: height,
				kCVPixelBufferCGImageCompatibilityKey as String: true,
				kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
			]
		)
		guard writer.canAdd(input) else {
			throw FeatureGalleryError.invalidRenderedVideo(mp4URL)
		}
		writer.add(input)
		guard writer.startWriting() else { throw FeatureGalleryError.invalidRenderedVideo(mp4URL) }
		writer.startSession(atSourceTime: .zero)
		for frame in 0..<frameCount {
			let deadline = ContinuousClock.now.advanced(by: .seconds(30))
			while !input.isReadyForMoreMediaData {
				guard writer.status == .writing, ContinuousClock.now < deadline else {
					writer.cancelWriting()
					throw FeatureGalleryError.invalidRenderedVideo(mp4URL)
				}
				Thread.sleep(forTimeInterval: 0.001)
			}
			let animationTime = Double(frame) / Double(frameRate)
			let image = try renderImage(document, width: width, height: height, animationTime: animationTime)
			let pixelBuffer = try makePixelBuffer(from: image, width: width, height: height)
			let presentationTime = CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(frameRate))
			guard adaptor.append(pixelBuffer, withPresentationTime: presentationTime) else {
				throw FeatureGalleryError.invalidRenderedVideo(mp4URL)
			}
		}
		input.markAsFinished()
		let group = DispatchGroup()
		group.enter()
		writer.finishWriting {
			group.leave()
		}
		guard group.wait(timeout: .now() + 30) == .success, writer.status == .completed else {
			throw FeatureGalleryError.invalidRenderedVideo(mp4URL)
		}
	}

	@MainActor
	private static func renderGIF(_ document: SVGDocument, gifURL: URL, width: Int, height: Int) throws {
		let frameRate = 15
		let duration = 2
		let frameCount = frameRate * duration
		if FileManager.default.fileExists(atPath: gifURL.path) {
			try FileManager.default.removeItem(at: gifURL)
		}
		guard let destination = CGImageDestinationCreateWithURL(gifURL as CFURL, UTType.gif.identifier as CFString, frameCount, nil) else {
			throw FeatureGalleryError.invalidRenderedGIF(gifURL)
		}
		CGImageDestinationSetProperties(destination, [
			kCGImagePropertyGIFDictionary: [
				kCGImagePropertyGIFLoopCount: 0,
			],
		] as CFDictionary)
		let frameProperties = [
			kCGImagePropertyGIFDictionary: [
				kCGImagePropertyGIFDelayTime: 1 / Double(frameRate),
			],
		] as CFDictionary
		for frame in 0..<frameCount {
			let animationTime = Double(frame) / Double(frameRate)
			let image = try renderImage(document, width: width, height: height, animationTime: animationTime)
			CGImageDestinationAddImage(destination, image, frameProperties)
		}
		guard CGImageDestinationFinalize(destination) else {
			throw FeatureGalleryError.invalidRenderedGIF(gifURL)
		}
	}

	@MainActor
	private static func renderImage(_ document: SVGDocument, width: Int, height: Int, animationTime: TimeInterval?) throws -> CGImage {
		let options = SVGRenderOptions(animationTime: animationTime)
		let view = SVG(document, options: options).preservingOriginalColors()
			.frame(width: CGFloat(width), height: CGFloat(height))
			.environment(\.colorScheme, .light)
			.environment(\.locale, Locale(identifier: "en_US"))
			.environment(\.displayScale, 1)
		let renderer = ImageRenderer(content: view)
		renderer.scale = 1
		guard let image = renderer.cgImage else {
			throw FeatureGalleryError.renderingFailed("image")
		}
		return image
	}

	private static func makePixelBuffer(from image: CGImage, width: Int, height: Int) throws -> CVPixelBuffer {
		var pixelBuffer: CVPixelBuffer?
		let status = CVPixelBufferCreate(
			kCFAllocatorDefault,
			width,
			height,
			kCVPixelFormatType_32BGRA,
			[
				kCVPixelBufferCGImageCompatibilityKey: true,
				kCVPixelBufferCGBitmapContextCompatibilityKey: true,
			] as CFDictionary,
			&pixelBuffer
		)
		guard status == kCVReturnSuccess, let pixelBuffer else {
			throw FeatureGalleryError.invalidRenderedVideo(URL(fileURLWithPath: "pixel-buffer"))
		}
		CVPixelBufferLockBaseAddress(pixelBuffer, [])
		defer {
			CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
		}
		guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
			throw FeatureGalleryError.invalidRenderedVideo(URL(fileURLWithPath: "pixel-buffer"))
		}
		let colorSpace = CGColorSpaceCreateDeviceRGB()
		guard let context = CGContext(
			data: baseAddress,
			width: width,
			height: height,
			bitsPerComponent: 8,
			bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
			space: colorSpace,
			bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
		) else {
			throw FeatureGalleryError.invalidRenderedVideo(URL(fileURLWithPath: "bitmap-context"))
		}
		context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
		return pixelBuffer
	}
}

enum FeatureGalleryError: Error {
	case invalidSVG(String)
	case renderingFailed(String)
	case invalidRenderedPNG(URL)
	case invalidRenderedGIF(URL)
	case invalidRenderedVideo(URL)
}

let featureExamples: [FeatureExample] =
	containerExamples +
	shapeExamples +
	pathExamples +
	transformExamples +
	styleExamples +
	paintExamples +
	gradientAndPatternExamples +
	clipMaskExamples +
	filterExamples +
	textExamples +
	reuseAndMarkerExamples +
	embeddedAndDynamicExamples

let arguments = CommandLine.arguments.dropFirst()
let explicitPackageRoot = arguments.first.map { URL(fileURLWithPath: $0) }
let explicitPNGDirectory = arguments.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
let inferredPackageRoot = URL(fileURLWithPath: #filePath)
	.deletingLastPathComponent()
	.deletingLastPathComponent()
	.deletingLastPathComponent()
let packageRoot = explicitPackageRoot ?? inferredPackageRoot

try FeatureGalleryRenderer.renderAll(examples: featureExamples, packageRoot: packageRoot, pngDirectory: explicitPNGDirectory)
