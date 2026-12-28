# Rendering SVG

Display parsed SVG documents with the package's native SwiftUI renderer.

## Overview

``SVG`` is a SwiftUI `View` backed by a parsed ``SVGDocument``. It maps the document's root ``SVGDocument/viewBox`` into the SwiftUI layout size, then draws supported elements through the package's ``Path`` to `CGPath` conversion.

```swift
SVG(document)
	.frame(width: 96, height: 96)
```

## Render from Source

Use ``SVG/init(source:parser:options:)`` for compact preview or asset-loading code where the source and view live together:

```swift
let icon = SVG(source: """
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
	<path d="M4 12 L10 18 L20 6" fill="none" stroke="blue"/>
</svg>
""")
```

If parsing failure should be surfaced to users or logs, parse with ``SVGParser`` first and handle the optional document explicitly.

## Load After Appearance

Use ``SVG/init(url:document:options:)`` to load SVG XML from a network URL:

```swift
SVG(url: URL(string: "https://example.com/icons/check.svg")!)
```

Use ``SVG/init(_:bundle:document:options:)`` to load a bundled SVG resource by name or relative path:

```swift
SVG("checkmark")
SVG("Icons/checkmark.svg", bundle: .main)
```

Use the file URL or filesystem path initializers to load cached or downloaded SVG XML from the app's filesystem:

```swift
SVG(file: cachedSVGURL)
SVG(file: cachedSVGPath)
```

Each loading initializer has a `document` binding variant. The parsed document is written into the binding after loading so callers can inspect or modify it:

```swift
struct RemoteIcon: View {
	let iconURL: URL
	@State private var document: SVGDocument?

	var body: some View {
		SVG(url: iconURL, document: $document)
	}
}
```

## Configure Rendering

``SVGRenderOptions`` controls the root rendering pass:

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

Use `contentMode` for SwiftUI layout behavior, `preserveAspectRatio` to override the document root mapping, and `opacity` to apply an overall alpha multiplier.

Animations render live by default when supported animation elements are present. Pass `animationTime` for deterministic snapshots, or set `animationsEnabled` to `false` to paint the base document without applying declarative animation.

## Supported Native Drawing

The native renderer currently draws:

- ``SVGPathData`` through SVG path data.
- ``SVGRectData``, ``SVGCircleData``, ``SVGEllipseData``, ``SVGLineData``, ``SVGPolygonData``, and ``SVGPolylineData`` through shape path helpers.
- ``SVGGroupData``, ``SVGSwitchData``, ``SVGLinkData``, ``SVGViewportData``, ``SVGForeignObjectData``, and ``SVGUnknownElementData`` as renderable containers.
- Simple ``SVGUseData`` references to reusable elements and symbols.
- Solid fill and stroke paint, fill opacity, stroke opacity, fill rules, stroke width, line caps, line joins, dash arrays, paint order, opacity, display, visibility, and transforms.
- Solid strokes can use a calibrated path length or a non-scaling width.
- ``SVGTextData`` supports positioned spans, rotations, anchoring, preserved spaces, text paths and vertical writing. Core Text chooses glyphs from installed fonts. The UIKit drawing path adjusts the ink weight at device scale. The default serif face and antialiasing can differ across platforms.
- Local ``SVGMarkerDef`` references can draw explicit colors or inherit context fill and stroke.
- Timed value changes, transforms, motion paths, sets and removal use the document clock.
- Local clipping and masks support user coordinates and bounding-box units. Masks can use luminance or alpha.
- Gradients and patterns use their local paint transforms.
- Local shape filters support named inputs, color operations, convolution, lighting, shadows and spatial effects. A positive Gaussian blur runs on one shape as a single filter primitive. Unsupported chains keep the original paint.
- Embedded image data and a limited set of inert XHTML blocks render without a browser. Missing local image fragments can display a bundled indicator when the viewport uses aspect fitting. External images stay unloaded.

## Use native interactions

The view sends HTTP and HTTPS links without credentials to the SwiftUI `openURL` environment action. A fragment that names a local SVG view selects its viewport. Native interaction surfaces follow clipping, transforms, visible elements and paint order. They respect `disabled(_:)`.

An inline link inside text uses the character cells of its own runs. A gap between positioned characters can expose a link underneath. Pressing a link and releasing outside it cancels activation.

Use ``SVG/onSVGLink(_:)`` to receive an ``SVGLinkRequest`` instead of opening the URL. The last handler wins. Named local views still select their viewport. A tap on a child reports its own event ID and the enclosing anchor’s `linkID`.

```swift
SVG(document).onSVGLink { link in
    switch link.action {
    case .navigate: print("Current view", link.url)
    case .newContext: print("Separate view", link.url)
    case .download(let filename): print("Offer export", filename ?? "Untitled")
    }
}
```

The host decides whether to open the destination or start an export. A filename suggestion is untrusted text. Select a safe folder and type independently. SwiftSVG does not send tracking pings, construct referrers, download link content or reuse browser windows. An explicit `SVG(url:)` still loads the document URL supplied by the app.

On iOS, accessible elements can expose custom descriptions, table ranges and related controls. VoiceOver rotors resolve visible targets by ID. An autocomplete mode describes a field in the drawing. It does not create an editable text field, register shortcuts or post live announcements.

Observe input with a closure on the main actor. A group subscription receives events from its descendants once. The event names the painted target, its nearest ancestors first, and a document time in seconds. Use explicit SVG IDs for stable identity. Unnamed elements receive parser-generated IDs.

```swift
SVG(document)
    .preservingOriginalColors()
    .onSVGEvent(.click, for: "region") { event in
        print(event.targetID, event.ancestorIDs)
    }
    .onSVGEvent(.animationEnd, for: "slide") { event in
        print(event.targetID, event.timestamp)
    }
```

A `click` represents a mouse click, touch activation, keyboard activation or accessibility press. The link action is delivered once, independently of event observers. A pointer location, when available, uses view points from the top left. An unfiltered `onSVGEvent` observes every supported event. A filtered callback limits input to its scope. The native control reports pointer phases and local drag movement. AppKit also reports mouse tracking, key presses and wheel input. UIKit reports touch phases, primary actions, focus changes and accessibility focus. On iPad a mouse or trackpad can also hover and scroll over the drawing. No drag payload is imported.

On iOS, a tap can give keyboard focus to a visible, enabled element with an explicit nonnegative `tabindex` and an observer or timing trigger for key input. SwiftSVG listens for hardware keys locally while the element is focused. A tapped child can focus its nearest eligible group. Loading the drawing never takes keyboard focus. System shortcuts can consume a key before it reaches the control.

| Swift event | SVG timing names | Native source |
| --- | --- | --- |
| `.click`, `.doubleClick` | `click`, `DOMActivate`, `dblclick` | Activation and double activation |
| `.pointerDown`, `.pointerUp`, `.pointerMove` | `pointerdown`, `pointerup`, `pointermove` | Mouse or touch |
| `.pointerEnter`, `.pointerLeave` | `pointerenter`, `pointerleave` | Mouse tracking or touch dragging across the control boundary |
| `.pointerCancel` | `pointercancel`, `touchcancel` | Cancelled input |
| `.dragStart`, `.drag`, `.dragEnd` | `dragstart`, `drag`, `dragend` | Local pointer movement during a press |
| `.focus`, `.blur` | `focus`, `focusin`, `blur`, `focusout` | Native focus changes |
| `.keyDown`, `.keyUp`, `.wheel` | `keydown`, `keyup`, `wheel` | Focused hardware keys, AppKit and iPad pointer scrolling |
| `.animationBegin`, `.animationRepeat`, `.animationEnd` | `slide.begin`, `slide.repeat(1)`, `slide.end` | Document clock for an animation named `slide` |

The equivalent mouse and touch names select the same input phase. For example, `mousedown` and `touchstart` both map to `.pointerDown`. A named group receives the painted descendant's ID in `targetID`. For animation callbacks, the target and the animation have separate IDs.

### Trigger an animation

```xml
<rect id="region" width="40" height="40"/>
<circle id="dot" cx="50" cy="20" r="5">
  <animate id="slide" attributeName="cx" from="50" to="90"
           begin="region.click + 250ms" dur="1s" repeatCount="2"/>
  <set attributeName="fill" to="lime" begin="slide.repeat(1)" dur=".25s"/>
  <set attributeName="fill" to="blue" begin="slide.end"/>
</circle>
```

Omit the source ID in `begin="click"` to listen on the animated target itself. Both `begin` and `end` accept lists with clock times, named input events and animation dependencies. `slide.begin`, `slide.repeat(1)` and `slide.end` refer to the first instant, first repeat and active end. The renderer resolves these expressions from the timing data preserved by the parser. A callback is optional.

`animationTime` freezes the clock for deterministic input and sampling. Setting `animationsEnabled` to `false` disables timing while leaving Swift input callbacks available. Playback belongs to a mounted view and resets when its document changes. The callback payload for lifecycle events identifies both the animation and its target.

The renderer preserves script elements and event attributes as data. It never evaluates their source. It does not issue tracking pings, apply browser navigation policies or fetch linked images. Loading the document itself from a URL is a separate operation.

## Use CoreGraphics Directly

Call ``Path/cgPath`` when you want to build a renderer, hit-test geometry, or feed parsed SVG paths into another drawing stack:

```swift
let path = Path(svgPathData: "M0 0 H10 V10 Z")
let cgPath = path.cgPath
```

The geometry bridge also includes CoreGraphics conversions for ``Point``, ``Rect``, ``Transform``, ``Color``, ``LineCap``, and ``LineJoin``.
