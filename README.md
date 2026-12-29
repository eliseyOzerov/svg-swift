# SwiftSVG

Swift Vector Graphics. `swiftsvg` is an independent Swift package for parsing SVG files into a strongly typed model, converting supported geometry into `CGPath`, editing the parsed document tree, and displaying SVG content with `SVG` in SwiftUI.

The package has no third-party dependencies. XML parsing uses Foundation's `XMLParser`, with `FoundationXML` imported on platforms where that module is split out.

## Try the iPhone example

In [Casa Sol](Examples/CasaSolSVG), the Home icon morphs into a villa and then an interactive floor plan. One [SVG file](Examples/CasaSolSVG/CasaSolSVG/CasaSol.svg) contains the artwork, animations and room interactions.

Run **CasaSolControls** in [Xcode](Examples/CasaSolSVG/CasaSolSVG.xcodeproj). Tap **Home**, then open the sliders on the finished plan. Scrub back to the icon and change its stroke or window color with [generated Swift controls](#typed-controls-for-animated-svgs).

[Watch the 12-second iOS Simulator recording](Examples/CasaSolSVG/Media/CasaSol.mp4)

[<img src="Examples/CasaSolSVG/Media/CasaSol.png" width="600" alt="The Home icon, the villa and the interactive floor plan with controls open">](Examples/CasaSolSVG/Media/CasaSol.mp4)

The [original Casa Sol](Examples/CasaSol) shows how to coordinate separate SVG files in SwiftUI. [Watch the original recording](Examples/CasaSol/Media/CasaSol.mp4).

## Status

The parser is built around the SVG 2 specification and is tracked by a test-gated checklist in [TODO.md](TODO.md). A checklist item is checked only when there is a focused test for that feature.

Run [Verification/check](Verification/README.md) on macOS to inspect all 425 indexed cases. It compares repeated offscreen renders at 1× and 2×, tests interaction effects and reports unsupported behavior separately from pixel differences. The check requires the frozen SwiftSVGVerifier installation.

The public SwiftUI view renders shapes, gradients, patterns, clips, masks, markers, styled text, local shape filters, embedded raster images and a small inert XHTML subset. Clock-based animations include motion paths and timed removal.

Links use native hit testing and the host’s SwiftUI URL handler. Named view links select a local viewport. A host can [handle taps and download suggestions](docs/features/mobile-svg.md) directly. [Event callbacks and animation triggers](docs/features/native-svg-events.md) work with [scripts and inline handlers disabled](docs/features/svg-event-execution.md). SVG content cannot send link pings, generate referrers or fetch external images.

## Respond to a tap

Give the target an ID. A tap can start a declarative animation and notify Swift in the same view.

```swift
let source = """
<svg viewBox="0 0 100 50">
    <rect id="button" width="40" height="50" fill="#2264a8"/>
    <circle id="dot" cx="55" cy="25" r="8">
        <animate id="slide" attributeName="cx" from="55" to="90"
                 begin="button.click" dur="0.5s" fill="freeze"/>
    </circle>
</svg>
"""

if let view = SVG(source: source) {
    view.preservingOriginalColors()
        .onSVGEvent(.click, for: "button") { event in print(event.targetID) }
        .onSVGEvent(.animationEnd, for: "slide") { event in print(event.timestamp) }
        .frame(width: 200, height: 100)
}
```

Use `onSVGEvent { event in … }` to observe all native actions. Attach SVG modifiers before general SwiftUI modifiers such as `frame`. A declarative trigger also works without a callback.

On iPad, a mouse or trackpad can hover, scroll and click. A tap can focus an element or its nearest group when it declares a nonnegative `tabindex` and listens for key events. A focused control receives local hardware keys. The SVG cannot register a global shortcut.

## Handle a link

Install `onSVGLink` to replace the default URL action. An app can inspect the request before deciding whether to navigate or offer an export.

```swift
struct MapPreview: View {
    let document: SVGDocument
    @State private var selection: SVGLinkRequest?

    var body: some View {
        VStack {
            SVG(document).onSVGLink { selection = $0 }
            if let selection {
                SwiftUI.Text("Selected \(selection.linkID)")
            }
        }
    }
}
```

The request carries the anchor ID, destination, optional language and action. The action is `.navigate`, `.newContext` or `.download(suggestedFilename:)`. Check the destination and file type in your app before acting. A suggestion never writes a file. Named local views still work inside the drawing.

## SVG View Visual Feature Matrix

The [gallery](docs/feature-gallery/features.md) contains 133 examples, including six animated previews. Each preview comes from the public `SVG` view. The notes describe exactly what the example shows. A sample can look unchanged when the feature needs a click or moves outside the viewport.

The [gallery generator](docs/FeatureGallery.playground/Contents.swift) writes source SVGs, PNG posters, GIF previews and MP4 loops. The [Gaussian blur checks](docs/features/gaussian-blur.md) cover both display scales and all 48 positions on a capture sheet. The [verification guide](Verification/README.md) explains why an isolated snapshot can differ from a sheet crop.

## Document and Containers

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
<tr>
<td width="33.33%">Nested &lt;svg&gt; viewport</td>
<td width="33.33%"><img src="docs/feature-gallery/png/nested-svg-viewport.png?v=native-paint" alt="Nested &lt;svg&gt; viewport" width="144"></td>
<td width="33.33%">Nested SVG children paint inside their own viewport.</td>
</tr>
<tr>
<td width="33.33%">viewBox meet</td>
<td width="33.33%"><img src="docs/feature-gallery/png/viewbox-preserve-meet.png?v=native-paint" alt="viewBox meet" width="144"></td>
<td width="33.33%">The document is uniformly fitted into the viewport.</td>
</tr>
<tr>
<td width="33.33%">preserveAspectRatio none</td>
<td width="33.33%"><img src="docs/feature-gallery/png/preserve-aspect-none.png?v=native-paint" alt="preserveAspectRatio none" width="144"></td>
<td width="33.33%">The nested viewport uses non-uniform scaling.</td>
</tr>
<tr>
<td width="33.33%">preserveAspectRatio slice</td>
<td width="33.33%"><img src="docs/feature-gallery/png/preserve-aspect-slice.png?v=native-paint" alt="preserveAspectRatio slice" width="144"></td>
<td width="33.33%">The nested viewport covers and crops the viewBox.</td>
</tr>
<tr>
<td width="33.33%">&lt;g&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/group-container.png?v=native-paint" alt="&lt;g&gt;" width="144"></td>
<td width="33.33%">Groups apply transforms and inherited paint to children.</td>
</tr>
<tr>
<td width="33.33%">&lt;defs&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/defs-hidden.png?v=native-paint" alt="&lt;defs&gt;" width="144"></td>
<td width="33.33%">Definitions stay hidden until referenced.</td>
</tr>
<tr>
<td width="33.33%">&lt;symbol&gt; + &lt;use&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/symbol-use.png?v=native-paint" alt="&lt;symbol&gt; + &lt;use&gt;" width="144"></td>
<td width="33.33%">Simple symbol references render through &lt;use&gt;.</td>
</tr>
<tr>
<td width="33.33%">&lt;switch&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/switch-container.png?v=native-paint" alt="&lt;switch&gt;" width="144"></td>
<td width="33.33%">The selected switch child renders as a normal container.</td>
</tr>
<tr>
<td width="33.33%">&lt;a&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/link-container.png?v=native-paint" alt="&lt;a&gt;" width="144"></td>
<td width="33.33%">Links render their SVG children; interaction metadata is preserved separately.</td>
</tr>
<tr>
<td width="33.33%">&lt;view&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/view-element.png?v=native-paint" alt="&lt;view&gt;" width="144"></td>
<td width="33.33%">This preview shows the initial view. A local link can select the named viewport.</td>
</tr>
</tbody>
</table>

## Basic Shapes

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
<tr>
<td width="33.33%">&lt;path&gt; element</td>
<td width="33.33%"><img src="docs/feature-gallery/png/shape-path.png?v=native-paint" alt="&lt;path&gt; element" width="144"></td>
<td width="33.33%">Path elements render through CGPath.</td>
</tr>
<tr>
<td width="33.33%">&lt;rect&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/shape-rect.png?v=native-paint" alt="&lt;rect&gt;" width="144"></td>
<td width="33.33%">Rectangles render with fill and stroke.</td>
</tr>
<tr>
<td width="33.33%">&lt;rect rx&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/shape-rounded-rx.png?v=native-paint" alt="&lt;rect rx&gt;" width="144"></td>
<td width="33.33%">Rounded x radius is converted into the path.</td>
</tr>
<tr>
<td width="33.33%">&lt;rect ry&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/shape-rounded-ry.png?v=native-paint" alt="&lt;rect ry&gt;" width="144"></td>
<td width="33.33%">Rounded y radius is converted into the path.</td>
</tr>
<tr>
<td width="33.33%">&lt;circle&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/shape-circle.png?v=native-paint" alt="&lt;circle&gt;" width="144"></td>
<td width="33.33%">Circles render as CGPath ellipses.</td>
</tr>
<tr>
<td width="33.33%">&lt;ellipse&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/shape-ellipse.png?v=native-paint" alt="&lt;ellipse&gt;" width="144"></td>
<td width="33.33%">Ellipses render as CGPath ellipses.</td>
</tr>
<tr>
<td width="33.33%">&lt;line&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/shape-line.png?v=native-paint" alt="&lt;line&gt;" width="144"></td>
<td width="33.33%">Lines render as stroked paths.</td>
</tr>
<tr>
<td width="33.33%">&lt;polyline&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/shape-polyline.png?v=native-paint" alt="&lt;polyline&gt;" width="144"></td>
<td width="33.33%">Polylines render as open stroked paths.</td>
</tr>
<tr>
<td width="33.33%">&lt;polygon&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/shape-polygon.png?v=native-paint" alt="&lt;polygon&gt;" width="144"></td>
<td width="33.33%">Polygons render as closed paths.</td>
</tr>
</tbody>
</table>

## Path Data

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
<tr>
<td width="33.33%">M/L commands</td>
<td width="33.33%"><img src="docs/feature-gallery/png/path-move-line.png?v=native-paint" alt="M/L commands" width="144"></td>
<td width="33.33%">Moveto and lineto path commands paint.</td>
</tr>
<tr>
<td width="33.33%">H command</td>
<td width="33.33%"><img src="docs/feature-gallery/png/path-horizontal.png?v=native-paint" alt="H command" width="144"></td>
<td width="33.33%">Horizontal line commands paint.</td>
</tr>
<tr>
<td width="33.33%">V command</td>
<td width="33.33%"><img src="docs/feature-gallery/png/path-vertical.png?v=native-paint" alt="V command" width="144"></td>
<td width="33.33%">Vertical line commands paint.</td>
</tr>
<tr>
<td width="33.33%">C command</td>
<td width="33.33%"><img src="docs/feature-gallery/png/path-cubic.png?v=native-paint" alt="C command" width="144"></td>
<td width="33.33%">Cubic Bezier commands paint.</td>
</tr>
<tr>
<td width="33.33%">S command</td>
<td width="33.33%"><img src="docs/feature-gallery/png/path-smooth-cubic.png?v=native-paint" alt="S command" width="144"></td>
<td width="33.33%">Smooth cubic commands paint after cubic control reflection.</td>
</tr>
<tr>
<td width="33.33%">Q command</td>
<td width="33.33%"><img src="docs/feature-gallery/png/path-quadratic.png?v=native-paint" alt="Q command" width="144"></td>
<td width="33.33%">Quadratic Bezier commands paint.</td>
</tr>
<tr>
<td width="33.33%">T command</td>
<td width="33.33%"><img src="docs/feature-gallery/png/path-smooth-quadratic.png?v=native-paint" alt="T command" width="144"></td>
<td width="33.33%">Smooth quadratic commands paint.</td>
</tr>
<tr>
<td width="33.33%">A command</td>
<td width="33.33%"><img src="docs/feature-gallery/png/path-arc.png?v=native-paint" alt="A command" width="144"></td>
<td width="33.33%">Elliptical arcs are converted to cubic path segments.</td>
</tr>
<tr>
<td width="33.33%">Z command</td>
<td width="33.33%"><img src="docs/feature-gallery/png/path-close.png?v=native-paint" alt="Z command" width="144"></td>
<td width="33.33%">Closepath fills and closes the outline.</td>
</tr>
<tr>
<td width="33.33%">Implicit repeated commands</td>
<td width="33.33%"><img src="docs/feature-gallery/png/path-implicit-repeated.png?v=native-paint" alt="Implicit repeated commands" width="144"></td>
<td width="33.33%">Repeated command parameters become additional path segments.</td>
</tr>
</tbody>
</table>

## Coordinate Systems and Transforms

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
<tr>
<td width="33.33%">matrix()</td>
<td width="33.33%"><img src="docs/feature-gallery/png/transform-matrix.png?v=native-paint" alt="matrix()" width="144"></td>
<td width="33.33%">Matrix transforms are applied before painting.</td>
</tr>
<tr>
<td width="33.33%">translate()</td>
<td width="33.33%"><img src="docs/feature-gallery/png/transform-translate.png?v=native-paint" alt="translate()" width="144"></td>
<td width="33.33%">Translation moves rendered geometry.</td>
</tr>
<tr>
<td width="33.33%">scale()</td>
<td width="33.33%"><img src="docs/feature-gallery/png/transform-scale.png?v=native-paint" alt="scale()" width="144"></td>
<td width="33.33%">Scaling affects the painted path.</td>
</tr>
<tr>
<td width="33.33%">rotate(angle)</td>
<td width="33.33%"><img src="docs/feature-gallery/png/transform-rotate.png?v=native-paint" alt="rotate(angle)" width="144"></td>
<td width="33.33%">Rotation around the origin is applied.</td>
</tr>
<tr>
<td width="33.33%">rotate(angle cx cy)</td>
<td width="33.33%"><img src="docs/feature-gallery/png/transform-rotate-center.png?v=native-paint" alt="rotate(angle cx cy)" width="144"></td>
<td width="33.33%">Centered rotation is applied around the provided pivot.</td>
</tr>
<tr>
<td width="33.33%">skewX()</td>
<td width="33.33%"><img src="docs/feature-gallery/png/transform-skew-x.png?v=native-paint" alt="skewX()" width="144"></td>
<td width="33.33%">Horizontal skew transforms paint.</td>
</tr>
<tr>
<td width="33.33%">skewY()</td>
<td width="33.33%"><img src="docs/feature-gallery/png/transform-skew-y.png?v=native-paint" alt="skewY()" width="144"></td>
<td width="33.33%">Vertical skew transforms paint.</td>
</tr>
<tr>
<td width="33.33%">vector-effect</td>
<td width="33.33%"><img src="docs/feature-gallery/png/vector-effect.png?v=native-paint" alt="vector-effect" width="144"></td>
<td width="33.33%">The stroke stays eight units wide after vertical scaling.</td>
</tr>
</tbody>
</table>

## Styling and Cascade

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
<tr>
<td width="33.33%">Inline style</td>
<td width="33.33%"><img src="docs/feature-gallery/png/style-inline.png?v=native-paint" alt="Inline style" width="144"></td>
<td width="33.33%">Inline style declarations feed native paint attributes.</td>
</tr>
<tr>
<td width="33.33%">&lt;style&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/style-element.png?v=native-paint" alt="&lt;style&gt;" width="144"></td>
<td width="33.33%">Simple matching style rules affect painted geometry.</td>
</tr>
<tr>
<td width="33.33%">&lt;style media&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/style-media.png?v=native-paint" alt="&lt;style media&gt;" width="144"></td>
<td width="33.33%">Matching media-filtered rules are applied by the parser.</td>
</tr>
</tbody>
</table>

## Painting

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
<tr>
<td width="33.33%">fill</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-fill.png?v=native-paint" alt="fill" width="144"></td>
<td width="33.33%">Solid fill paint renders.</td>
</tr>
<tr>
<td width="33.33%">fill-opacity</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-fill-opacity.png?v=native-paint" alt="fill-opacity" width="144"></td>
<td width="33.33%">Fill opacity multiplies solid paint.</td>
</tr>
<tr>
<td width="33.33%">fill-rule nonzero</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-fill-rule-nonzero.png?v=native-paint" alt="fill-rule nonzero" width="144"></td>
<td width="33.33%">Nonzero fill rule paints nested winding normally.</td>
</tr>
<tr>
<td width="33.33%">fill-rule evenodd</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-fill-rule-evenodd.png?v=native-paint" alt="fill-rule evenodd" width="144"></td>
<td width="33.33%">Even-odd fill rule cuts out the inner path.</td>
</tr>
<tr>
<td width="33.33%">stroke</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-stroke.png?v=native-paint" alt="stroke" width="144"></td>
<td width="33.33%">Solid stroke paint renders.</td>
</tr>
<tr>
<td width="33.33%">stroke-width</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-stroke-width.png?v=native-paint" alt="stroke-width" width="144"></td>
<td width="33.33%">Stroke width affects painted outlines.</td>
</tr>
<tr>
<td width="33.33%">stroke-opacity</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-stroke-opacity.png?v=native-paint" alt="stroke-opacity" width="144"></td>
<td width="33.33%">Stroke opacity multiplies stroke paint.</td>
</tr>
<tr>
<td width="33.33%">stroke-linecap butt</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-linecap-butt.png?v=native-paint" alt="stroke-linecap butt" width="144"></td>
<td width="33.33%">Butt caps end exactly on the path endpoints.</td>
</tr>
<tr>
<td width="33.33%">stroke-linecap round</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-linecap-round.png?v=native-paint" alt="stroke-linecap round" width="144"></td>
<td width="33.33%">Round caps extend the path with semicircles.</td>
</tr>
<tr>
<td width="33.33%">stroke-linecap square</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-linecap-square.png?v=native-paint" alt="stroke-linecap square" width="144"></td>
<td width="33.33%">Square caps extend the path with square ends.</td>
</tr>
<tr>
<td width="33.33%">stroke-linejoin miter</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-linejoin-miter.png?v=native-paint" alt="stroke-linejoin miter" width="144"></td>
<td width="33.33%">Miter joins create pointed corners.</td>
</tr>
<tr>
<td width="33.33%">stroke-linejoin round</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-linejoin-round.png?v=native-paint" alt="stroke-linejoin round" width="144"></td>
<td width="33.33%">Round joins create curved corners.</td>
</tr>
<tr>
<td width="33.33%">stroke-linejoin bevel</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-linejoin-bevel.png?v=native-paint" alt="stroke-linejoin bevel" width="144"></td>
<td width="33.33%">Bevel joins flatten corners.</td>
</tr>
<tr>
<td width="33.33%">stroke-miterlimit</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-miterlimit.png?v=native-paint" alt="stroke-miterlimit" width="144"></td>
<td width="33.33%">Miter limit affects sharp stroked corners.</td>
</tr>
<tr>
<td width="33.33%">stroke-dasharray</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-dasharray.png?v=native-paint" alt="stroke-dasharray" width="144"></td>
<td width="33.33%">Dash arrays are passed to SwiftUI stroke style.</td>
</tr>
<tr>
<td width="33.33%">stroke-dashoffset</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-dashoffset.png?v=native-paint" alt="stroke-dashoffset" width="144"></td>
<td width="33.33%">Dash offsets shift the dash phase.</td>
</tr>
<tr>
<td width="33.33%">paint-order</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-order.png?v=native-paint" alt="paint-order" width="144"></td>
<td width="33.33%">Paint order is honored for fill, stroke, and marker passes.</td>
</tr>
<tr>
<td width="33.33%">currentColor</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-current-color.png?v=native-paint" alt="currentColor" width="144"></td>
<td width="33.33%">currentColor resolves into fill or stroke paint.</td>
</tr>
<tr>
<td width="33.33%">rendering hints</td>
<td width="33.33%"><img src="docs/feature-gallery/png/paint-rendering-hints.png?v=native-paint" alt="rendering hints" width="144"></td>
<td width="33.33%">The rectangle uses crispEdges. Text and image hints need their own examples.</td>
</tr>
</tbody>
</table>

## Gradients and Patterns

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
<tr>
<td width="33.33%">&lt;linearGradient&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/gradient-linear.png?v=native-paint" alt="&lt;linearGradient&gt;" width="144"></td>
<td width="33.33%">Linear gradient paint servers render natively.</td>
</tr>
<tr>
<td width="33.33%">&lt;radialGradient&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/gradient-radial.png?v=native-paint" alt="&lt;radialGradient&gt;" width="144"></td>
<td width="33.33%">Radial gradient paint servers render natively.</td>
</tr>
<tr>
<td width="33.33%">&lt;stop&gt; offset</td>
<td width="33.33%"><img src="docs/feature-gallery/png/gradient-stop-offset.png?v=native-paint" alt="&lt;stop&gt; offset" width="144"></td>
<td width="33.33%">Stop offsets control native gradient interpolation.</td>
</tr>
<tr>
<td width="33.33%">stop-opacity</td>
<td width="33.33%"><img src="docs/feature-gallery/png/gradient-stop-opacity.png?v=native-paint" alt="stop-opacity" width="144"></td>
<td width="33.33%">Stop opacity contributes to native gradient stop alpha.</td>
</tr>
<tr>
<td width="33.33%">gradientUnits objectBoundingBox</td>
<td width="33.33%"><img src="docs/feature-gallery/png/gradient-object-bounding-box.png?v=native-paint" alt="gradientUnits objectBoundingBox" width="144"></td>
<td width="33.33%">Object-bounding-box gradient units map through the target bounds.</td>
</tr>
<tr>
<td width="33.33%">gradientUnits userSpaceOnUse</td>
<td width="33.33%"><img src="docs/feature-gallery/png/gradient-user-space.png?v=native-paint" alt="gradientUnits userSpaceOnUse" width="144"></td>
<td width="33.33%">User-space gradient units render in SVG user coordinates.</td>
</tr>
<tr>
<td width="33.33%">gradientTransform</td>
<td width="33.33%"><img src="docs/feature-gallery/png/gradient-transform.png?v=native-paint" alt="gradientTransform" width="144"></td>
<td width="33.33%">Gradient transforms are applied to native gradient geometry.</td>
</tr>
<tr>
<td width="33.33%">spreadMethod pad</td>
<td width="33.33%"><img src="docs/feature-gallery/png/gradient-spread-pad.png?v=native-paint" alt="spreadMethod pad" width="144"></td>
<td width="33.33%">Pad spread extends endpoint colors natively.</td>
</tr>
<tr>
<td width="33.33%">spreadMethod reflect</td>
<td width="33.33%"><img src="docs/feature-gallery/png/gradient-spread-reflect.png?v=native-paint" alt="spreadMethod reflect" width="144"></td>
<td width="33.33%">Reflect spread mirrors gradient stops natively.</td>
</tr>
<tr>
<td width="33.33%">spreadMethod repeat</td>
<td width="33.33%"><img src="docs/feature-gallery/png/gradient-spread-repeat.png?v=native-paint" alt="spreadMethod repeat" width="144"></td>
<td width="33.33%">Repeat spread tiles gradient stops natively.</td>
</tr>
<tr>
<td width="33.33%">&lt;pattern&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/pattern.png?v=native-paint" alt="&lt;pattern&gt;" width="144"></td>
<td width="33.33%">Simple pattern paint servers tile native SVG children.</td>
</tr>
<tr>
<td width="33.33%">patternContentUnits</td>
<td width="33.33%"><img src="docs/feature-gallery/png/pattern-content-units.png?v=native-paint" alt="patternContentUnits" width="144"></td>
<td width="33.33%">Object-bounding-box pattern content units map tile children.</td>
</tr>
</tbody>
</table>

## Clipping, Masking, and Compositing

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
<tr>
<td width="33.33%">&lt;clipPath&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/clip-path-element.png?v=native-paint" alt="&lt;clipPath&gt;" width="144"></td>
<td width="33.33%">Clip path definitions apply their child geometry while rendering.</td>
</tr>
<tr>
<td width="33.33%">clip-path</td>
<td width="33.33%"><img src="docs/feature-gallery/png/clip-path-property.png?v=native-paint" alt="clip-path" width="144"></td>
<td width="33.33%">Local clip-path URL references constrain native drawing.</td>
</tr>
<tr>
<td width="33.33%">clip-rule</td>
<td width="33.33%"><img src="docs/feature-gallery/png/clip-rule.png?v=native-paint" alt="clip-rule" width="144"></td>
<td width="33.33%">Even-odd clip rules cut holes in clip path geometry.</td>
</tr>
<tr>
<td width="33.33%">clipPathUnits</td>
<td width="33.33%"><img src="docs/feature-gallery/png/clip-path-units.png?v=native-paint" alt="clipPathUnits" width="144"></td>
<td width="33.33%">Object-bounding-box clip path units scale against the clipped element.</td>
</tr>
<tr>
<td width="33.33%">&lt;mask&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/mask-element.png?v=native-paint" alt="&lt;mask&gt;" width="144"></td>
<td width="33.33%">Mask definitions apply their rendered luminance coverage.</td>
</tr>
<tr>
<td width="33.33%">mask</td>
<td width="33.33%"><img src="docs/feature-gallery/png/mask-property.png?v=native-paint" alt="mask" width="144"></td>
<td width="33.33%">Local mask URL references constrain native drawing.</td>
</tr>
<tr>
<td width="33.33%">maskUnits</td>
<td width="33.33%"><img src="docs/feature-gallery/png/mask-units.png?v=native-paint" alt="maskUnits" width="144"></td>
<td width="33.33%">User-space mask regions clip the rendered mask source.</td>
</tr>
<tr>
<td width="33.33%">maskContentUnits</td>
<td width="33.33%"><img src="docs/feature-gallery/png/mask-content-units.png?v=native-paint" alt="maskContentUnits" width="144"></td>
<td width="33.33%">Object-bounding-box mask contents scale against the masked element.</td>
</tr>
<tr>
<td width="33.33%">opacity</td>
<td width="33.33%"><img src="docs/feature-gallery/png/opacity.png?v=native-paint" alt="opacity" width="144"></td>
<td width="33.33%">Element and group opacity are applied while rendering.</td>
</tr>
</tbody>
</table>

## Filters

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
<tr>
<td width="33.33%">&lt;filter&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/filter-element.png?v=native-paint" alt="&lt;filter&gt;" width="144"></td>
<td width="33.33%">A local filter blurs the source shape.</td>
</tr>
<tr>
<td width="33.33%">filterUnits</td>
<td width="33.33%"><img src="docs/feature-gallery/png/filter-units.png?v=native-paint" alt="filterUnits" width="144"></td>
<td width="33.33%">The filter region follows the shape’s bounding box.</td>
</tr>
<tr>
<td width="33.33%">primitiveUnits</td>
<td width="33.33%"><img src="docs/feature-gallery/png/primitive-units.png?v=native-paint" alt="primitiveUnits" width="144"></td>
<td width="33.33%">The offset uses the document’s user units.</td>
</tr>
<tr>
<td width="33.33%">&lt;feGaussianBlur&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-gaussian-blur.png?v=native-paint" alt="&lt;feGaussianBlur&gt;" width="144"></td>
<td width="33.33%">Both axes use a standard deviation of five user units.</td>
</tr>
<tr>
<td width="33.33%">&lt;feDropShadow&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-drop-shadow.png?v=native-paint" alt="&lt;feDropShadow&gt;" width="144"></td>
<td width="33.33%">A blurred, offset shadow appears behind the source.</td>
</tr>
<tr>
<td width="33.33%">&lt;feBlend&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-blend.png?v=native-paint" alt="&lt;feBlend&gt;" width="144"></td>
<td width="33.33%">Multiply combines the two input colors.</td>
</tr>
<tr>
<td width="33.33%">&lt;feColorMatrix&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-color-matrix.png?v=native-paint" alt="&lt;feColorMatrix&gt;" width="144"></td>
<td width="33.33%">Zero saturation removes the source color.</td>
</tr>
<tr>
<td width="33.33%">&lt;feComponentTransfer&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-component-transfer.png?v=native-paint" alt="&lt;feComponentTransfer&gt;" width="144"></td>
<td width="33.33%">The alpha table remaps opacity.</td>
</tr>
<tr>
<td width="33.33%">&lt;feFuncR&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-func-r.png?v=native-paint" alt="&lt;feFuncR&gt;" width="144"></td>
<td width="33.33%">The linear function scales the red channel.</td>
</tr>
<tr>
<td width="33.33%">&lt;feFuncG&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-func-g.png?v=native-paint" alt="&lt;feFuncG&gt;" width="144"></td>
<td width="33.33%">The linear function scales the green channel.</td>
</tr>
<tr>
<td width="33.33%">&lt;feFuncB&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-func-b.png?v=native-paint" alt="&lt;feFuncB&gt;" width="144"></td>
<td width="33.33%">The linear function scales the blue channel.</td>
</tr>
<tr>
<td width="33.33%">&lt;feFuncA&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-func-a.png?v=native-paint" alt="&lt;feFuncA&gt;" width="144"></td>
<td width="33.33%">The table remaps transparent and opaque endpoints.</td>
</tr>
<tr>
<td width="33.33%">&lt;feComposite&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-composite.png?v=native-paint" alt="&lt;feComposite&gt;" width="144"></td>
<td width="33.33%">XOR keeps areas where only one input contributes.</td>
</tr>
<tr>
<td width="33.33%">&lt;feConvolveMatrix&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-convolve-matrix.png?v=native-paint" alt="&lt;feConvolveMatrix&gt;" width="144"></td>
<td width="33.33%">A three-by-three kernel sharpens the shape’s edges.</td>
</tr>
<tr>
<td width="33.33%">&lt;feDiffuseLighting&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-diffuse-lighting.png?v=native-paint" alt="&lt;feDiffuseLighting&gt;" width="144"></td>
<td width="33.33%">The source alpha defines the illuminated surface.</td>
</tr>
<tr>
<td width="33.33%">&lt;feDisplacementMap&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-displacement-map.png?v=native-paint" alt="&lt;feDisplacementMap&gt;" width="144"></td>
<td width="33.33%">The red and green channels shift sample coordinates.</td>
</tr>
<tr>
<td width="33.33%">&lt;feDistantLight&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-distant-light.png?v=native-paint" alt="&lt;feDistantLight&gt;" width="144"></td>
<td width="33.33%">Azimuth and elevation set a parallel light direction.</td>
</tr>
<tr>
<td width="33.33%">&lt;feFlood&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-flood.png?v=native-paint" alt="&lt;feFlood&gt;" width="144"></td>
<td width="33.33%">A translucent orange fills the filter region.</td>
</tr>
<tr>
<td width="33.33%">&lt;feImage&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-image.png?v=native-paint" alt="&lt;feImage&gt;" width="144"></td>
<td width="33.33%">The local reference draws the original shape without recursing.</td>
</tr>
<tr>
<td width="33.33%">&lt;feMerge&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-merge.png?v=native-paint" alt="&lt;feMerge&gt;" width="144"></td>
<td width="33.33%">The merge draws its input layers in document order.</td>
</tr>
<tr>
<td width="33.33%">&lt;feMergeNode&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-merge-node.png?v=native-paint" alt="&lt;feMergeNode&gt;" width="144"></td>
<td width="33.33%">This node selects SourceGraphic for the merge.</td>
</tr>
<tr>
<td width="33.33%">&lt;feMorphology&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-morphology.png?v=native-paint" alt="&lt;feMorphology&gt;" width="144"></td>
<td width="33.33%">Dilation expands the shape by three units.</td>
</tr>
<tr>
<td width="33.33%">&lt;feOffset&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-offset.png?v=native-paint" alt="&lt;feOffset&gt;" width="144"></td>
<td width="33.33%">The shape moves eight units right and down.</td>
</tr>
<tr>
<td width="33.33%">&lt;fePointLight&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-point-light.png?v=native-paint" alt="&lt;fePointLight&gt;" width="144"></td>
<td width="33.33%">A light above the surface illuminates the source.</td>
</tr>
<tr>
<td width="33.33%">&lt;feSpecularLighting&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-specular-lighting.png?v=native-paint" alt="&lt;feSpecularLighting&gt;" width="144"></td>
<td width="33.33%">The point light produces a specular highlight.</td>
</tr>
<tr>
<td width="33.33%">&lt;feSpotLight&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-spot-light.png?v=native-paint" alt="&lt;feSpotLight&gt;" width="144"></td>
<td width="33.33%">The light points toward the specified location.</td>
</tr>
<tr>
<td width="33.33%">&lt;feTile&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-tile.png?v=native-paint" alt="&lt;feTile&gt;" width="144"></td>
<td width="33.33%">The primitive repeats the input over the filter region.</td>
</tr>
<tr>
<td width="33.33%">&lt;feTurbulence&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/fe-turbulence.png?v=native-paint" alt="&lt;feTurbulence&gt;" width="144"></td>
<td width="33.33%">Two octaves of noise generate the texture.</td>
</tr>
</tbody>
</table>

## Text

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
<tr>
<td width="33.33%">&lt;text&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/text-element.png?v=native-paint" alt="&lt;text&gt;" width="144"></td>
<td width="33.33%">Core Text shapes the glyphs for native drawing.</td>
</tr>
<tr>
<td width="33.33%">&lt;tspan&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/text-tspan.png?v=native-paint" alt="&lt;tspan&gt;" width="144"></td>
<td width="33.33%">Text spans render with inherited and overridden paint.</td>
</tr>
<tr>
<td width="33.33%">&lt;textPath&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/text-path.png?v=native-paint" alt="&lt;textPath&gt;" width="144"></td>
<td width="33.33%">The text follows the local cubic path.</td>
</tr>
<tr>
<td width="33.33%">text x/y/dx/dy</td>
<td width="33.33%"><img src="docs/feature-gallery/png/text-positioning.png?v=native-paint" alt="text x/y/dx/dy" width="144"></td>
<td width="33.33%">Coordinate lists position individual characters.</td>
</tr>
<tr>
<td width="33.33%">text rotate</td>
<td width="33.33%"><img src="docs/feature-gallery/png/text-rotate.png?v=native-paint" alt="text rotate" width="144"></td>
<td width="33.33%">Each character rotates around its own origin.</td>
</tr>
<tr>
<td width="33.33%">text-anchor</td>
<td width="33.33%"><img src="docs/feature-gallery/png/text-anchor.png?v=native-paint" alt="text-anchor" width="144"></td>
<td width="33.33%">Start, middle, and end anchoring affect native text runs.</td>
</tr>
<tr>
<td width="33.33%">dominant-baseline</td>
<td width="33.33%"><img src="docs/feature-gallery/png/dominant-baseline.png?v=native-paint" alt="dominant-baseline" width="144"></td>
<td width="33.33%">The middle baseline uses the font’s x-height.</td>
</tr>
<tr>
<td width="33.33%">alignment-baseline</td>
<td width="33.33%"><img src="docs/feature-gallery/png/alignment-baseline.png?v=native-paint" alt="alignment-baseline" width="144"></td>
<td width="33.33%">Baseline alignment depends on the span and parent.</td>
</tr>
<tr>
<td width="33.33%">white-space</td>
<td width="33.33%"><img src="docs/feature-gallery/png/white-space.png?v=native-paint" alt="white-space" width="144"></td>
<td width="33.33%">Preserved spaces separate the two letters.</td>
</tr>
</tbody>
</table>

## Reuse, Linking, and Markers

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
<tr>
<td width="33.33%">href</td>
<td width="33.33%"><img src="docs/feature-gallery/png/href-use.png?v=native-paint" alt="href" width="144"></td>
<td width="33.33%">Unprefixed href works for simple &lt;use&gt; references.</td>
</tr>
<tr>
<td width="33.33%">xlink:href</td>
<td width="33.33%"><img src="docs/feature-gallery/png/xlink-href-use.png?v=native-paint" alt="xlink:href" width="144"></td>
<td width="33.33%">Deprecated xlink:href is preserved and works for simple &lt;use&gt; references.</td>
</tr>
<tr>
<td width="33.33%">&lt;marker&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/marker-element.png?v=native-paint" alt="&lt;marker&gt;" width="144"></td>
<td width="33.33%">Marker definitions render when referenced by path geometry.</td>
</tr>
<tr>
<td width="33.33%">marker-start</td>
<td width="33.33%"><img src="docs/feature-gallery/png/marker-start.png?v=native-paint" alt="marker-start" width="144"></td>
<td width="33.33%">Start markers paint at the first path vertex.</td>
</tr>
<tr>
<td width="33.33%">marker-mid</td>
<td width="33.33%"><img src="docs/feature-gallery/png/marker-mid.png?v=native-paint" alt="marker-mid" width="144"></td>
<td width="33.33%">Mid markers paint at interior vertices.</td>
</tr>
<tr>
<td width="33.33%">marker-end</td>
<td width="33.33%"><img src="docs/feature-gallery/png/marker-end.png?v=native-paint" alt="marker-end" width="144"></td>
<td width="33.33%">End markers paint at the final path vertex.</td>
</tr>
<tr>
<td width="33.33%">marker orient</td>
<td width="33.33%"><img src="docs/feature-gallery/png/marker-orient.png?v=native-paint" alt="marker orient" width="144"></td>
<td width="33.33%">Auto marker orientation follows the path tangent.</td>
</tr>
<tr>
<td width="33.33%">markerUnits</td>
<td width="33.33%"><img src="docs/feature-gallery/png/marker-units.png?v=native-paint" alt="markerUnits" width="144"></td>
<td width="33.33%">Stroke-width marker units scale marker viewports with stroke width.</td>
</tr>
<tr>
<td width="33.33%">marker viewBox</td>
<td width="33.33%"><img src="docs/feature-gallery/png/marker-viewbox.png?v=native-paint" alt="marker viewBox" width="144"></td>
<td width="33.33%">Marker viewBox mapping fits marker children into the marker viewport.</td>
</tr>
</tbody>
</table>

## Embedded and Dynamic SVG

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
<tr>
<td width="33.33%">&lt;foreignObject&gt;</td>
<td width="33.33%"><img src="docs/feature-gallery/png/foreign-object.png?v=native-paint" alt="&lt;foreignObject&gt;" width="144"></td>
<td width="33.33%">An inert XHTML text block shares the viewport with nested SVG.</td>
</tr>
<tr>
<td width="33.33%">&lt;animate&gt;</td>
<td width="33.33%"><a href="docs/feature-gallery/mp4/animate.mp4?v=native-paint"><img src="docs/feature-gallery/gif/animate.gif?v=native-paint" alt="&lt;animate&gt;" width="144"></a></td>
<td width="33.33%">Clock-based numeric animate values render on the native timeline.</td>
</tr>
<tr>
<td width="33.33%">&lt;animateMotion&gt;</td>
<td width="33.33%"><a href="docs/feature-gallery/mp4/animate-motion.mp4?v=native-paint"><img src="docs/feature-gallery/gif/animate-motion.gif?v=native-paint" alt="&lt;animateMotion&gt;" width="144"></a></td>
<td width="33.33%">The circle’s base position puts most of its motion below this crop.</td>
</tr>
<tr>
<td width="33.33%">&lt;animateTransform&gt;</td>
<td width="33.33%"><a href="docs/feature-gallery/mp4/animate-transform.mp4?v=native-paint"><img src="docs/feature-gallery/gif/animate-transform.gif?v=native-paint" alt="&lt;animateTransform&gt;" width="144"></a></td>
<td width="33.33%">Clock-based transform animation renders for common transform types.</td>
</tr>
<tr>
<td width="33.33%">&lt;set&gt;</td>
<td width="33.33%"><a href="docs/feature-gallery/mp4/set-animation.mp4?v=native-paint"><img src="docs/feature-gallery/gif/set-animation.gif?v=native-paint" alt="&lt;set&gt;" width="144"></a></td>
<td width="33.33%">Set animation applies active presentation values at clock begin times.</td>
</tr>
<tr>
<td width="33.33%">&lt;discard&gt;</td>
<td width="33.33%"><a href="docs/feature-gallery/mp4/discard-animation.mp4?v=native-paint"><img src="docs/feature-gallery/gif/discard-animation.gif?v=native-paint" alt="&lt;discard&gt;" width="144"></a></td>
<td width="33.33%">The native timeline removes the circle after one second. Chromium keeps it.</td>
</tr>
<tr>
<td width="33.33%">&lt;mpath&gt;</td>
<td width="33.33%"><a href="docs/feature-gallery/mp4/mpath.mp4?v=native-paint"><img src="docs/feature-gallery/gif/mpath.gif?v=native-paint" alt="&lt;mpath&gt;" width="144"></a></td>
<td width="33.33%">A referenced curve supplies the offset. The circle enters near the end.</td>
</tr>
</tbody>
</table>

## Installation

Add `swiftsvg` to a Swift Package:

```swift
dependencies: [
	.package(url: "https://github.com/eliseyOzerov/svg-swift.git", branch: "main"),
]
```

Then add the product to your target:

```swift
.target(
	name: "YourTarget",
	dependencies: [
		.product(name: "SwiftSVG", package: "svg-swift"),
	]
)
```

## Displaying SVG

Use `SVG` when you already have an `SVGDocument`:

```swift
import SwiftUI
import SwiftSVG

struct IconPreview: View {
	let document: SVGDocument

	var body: some View {
		SVG(document)
			.frame(width: 120, height: 120)
	}
}
```

You can also construct a view directly from SVG source:

```swift
let source = """
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
	<circle id="dot" cx="12" cy="12" r="6" fill="#336699"/>
</svg>
"""

if let view = SVG(source: source) {
	view.frame(width: 48, height: 48)
}
```

Or let the view load SVG XML after it appears:

```swift
SVG("checkmark")
SVG("Icons/checkmark.svg", bundle: .main)
SVG(url: URL(string: "https://example.com/icons/check.svg")!)
SVG(file: cachedSVGURL)
```

Use the `document` binding variants when the parsed document should become part of your app state:

```swift
struct RemoteIcon: View {
	let iconURL: URL
	@State private var document: SVGDocument?

	var body: some View {
		SVG(url: iconURL, document: $document)
			.onChange(of: document) { _, document in
				guard let document else { return }
				self.document = document.modifyingElement(id: "mark") { element in
					element.modifyingAttributes { attributes in
						attributes.stroke = .color(.red)
					}
				}
			}
	}
}
```

`SVGRenderOptions` controls SwiftUI layout and root mapping:

```swift
SVG(
	document,
	options: SVGRenderOptions(
		contentMode: .fit,
		preserveAspectRatio: .default,
		opacity: 0.8
	)
)
```

Use `preservingOriginalColors()` for authored fills and strokes. The default rendering mode uses the SwiftUI foreground style. Complex filter graphs, paint servers or embedded content may use a fallback. See [Rendering SVG](Sources/SwiftSVG/Documentation.docc/RenderingSVG.md) for scope.

## Parsing

Use `SVGParser` to turn SVG XML into an `SVGDocument`:

```swift
import SwiftSVG

let source = """
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
	<path id="mark" d="M4 12 L10 18 L20 6" fill="none" stroke="blue"/>
</svg>
"""

guard let document = SVGParser().parse(source) else {
	return
}

print(document.viewBox)
print(document.elementIDs)
```

`SVGDocument` exposes the root view box, root elements, definitions, metadata, animation records, scripts, and preserved unknown attributes. The element tree is represented by `SVGElement`, with typed data records for shapes, containers, text, images, links, definitions, filters, gradients, patterns, masks, clips, and other SVG constructs.

## Controlling the Document

`SVGDocument` is regular Swift data. You can look up elements by `id`, map the tree, and edit presentation attributes before rendering:

```swift
let highlighted = document.modifyingElement(id: "mark") { element in
	element.modifyingAttributes { attributes in
		attributes.stroke = .color(.red)
		attributes.strokeWidth = 3
		attributes.transform = attributes.transform.scaledBy(x: 1.15, y: 1.15)
	}
}

SVG(highlighted)
```

For broad changes, map every element recursively:

```swift
let muted = document.mapElements { element in
	element.modifyingAttributes { attributes in
		attributes.opacity *= 0.5
	}
}
```

This is the intended control surface for stateful SwiftUI usage: keep the source SVG as a parsed document, derive edited copies from app state, then render the copy with `SVG`.

### Typed controls for animated SVGs

To keep animation time and past taps during edits, mount one stable document and pass separate paint overrides. The optional `SwiftSVGControls` build plugin generates a controls type for each SVG file in your target. In Xcode, include the individual file in Copy Bundle Resources and add the plugin under Build Phases → Run Build Tool Plug-ins. For a SwiftPM target, use:

```swift
.target(
	name: "YourTarget",
	dependencies: [.product(name: "SwiftSVG", package: "svg-swift")],
	resources: [.copy("CasaSol.svg")],
	plugins: [.plugin(name: "SwiftSVGControls", package: "svg-swift")]
)
```

`CasaSol.svg` generates `CasaSolControls`. Store the controls in SwiftUI state. Update them from button or slider handlers:

```swift
@State private var casa = CasaSolControls()

func customize() {
	casa.outline.strokeWidth = 4
	casa.iconPane.fill = .color(.red)
}

func render(_ document: SVGDocument, at elapsed: Double) -> some View {
	var options = SVGRenderOptions(animationTime: elapsed, renderingMode: .original)
	options.paintOverrides = casa.overrides
	return SVG(document, options: options)
}
```

Set a property to `nil` to reveal its current animated value. Shapes and text support paint edits. Other named elements can match events, such as `casa.home.matches(event)`. IDs become Swift members (`roof-outline` → `roofOutline`). Use IDs containing ASCII letters or digits without whitespace. A duplicate ID, reserved `overrides` member, or naming collision fails the build. Rebuilding after an ID changes updates the accessors.

## Paths

SVG path data is parsed into the package's editable `Path` model:

```swift
let path = Path(svgPathData: "M0 0 H10 V10 Z")
let roundTripped = path.svgPathData()
```

Shape data types that have direct geometry can also expose equivalent paths:

```swift
if case .rect(let rect) = document.elements.first {
	let path = rect.path
	let cgPath = path.cgPath
	print(cgPath.boundingBox)
}
```

These helpers are the geometry bridge used by the SwiftUI renderer and by callers that want to feed SVG geometry into CoreGraphics directly.

## Validation

Run the iPhone simulator tests on an existing headless device.

```sh
xcodebuild test -scheme SwiftSVG -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

The suite includes offscreen rendering tests and mounted AppKit and UIKit interaction tests. The macOS [verification suite](Verification/README.md) separately checks 425 indexed cases against frozen browser frames, local controls and observable behavior.

Use `Verification/iOS/check` for coordinate taps, double taps and drags. Add `--ipad` for the separate pointer and keyboard tests. The [iPhone comparison](Verification/README.md#iphone-capture-and-repeat-audit) captures every indexed case at both scales or checks its native behavior. These commands create and remove their own headless simulators.

## Documentation

API and conceptual reference lives in the DocC catalog at `Sources/SwiftSVG/Documentation.docc`. In Xcode, build documentation for the `SwiftSVG` scheme to browse the module reference.
