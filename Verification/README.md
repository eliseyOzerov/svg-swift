# SwiftSVG verification

Run `Verification/check` from the package root on macOS. The launcher uses Xcode, Node with Playwright, Python with NumPy and Pillow, and the Chromium headless shell matching the frozen manifest. It detects the local Codex runtimes. Set `GOLDEN_PYTHON`, `GOLDEN_CHROME` and `NODE_PATH` to override them. Set `SWIFTSVG_VERIFIER` if the existing verifier lives outside `~/Documents/ChatGPT/Studio/SwiftSVGVerifier`.

Each invocation runs the verifier self-tests and Swift package tests. It writes a new evidence directory under `.build/verification/`. Open its self-contained `Verification.html` on a phone or desktop. Search by role or ID such as `#217`. Choose **All interactions** to separate behavior checks from screenshots. The mismatch badge names the first failing pair. Switching the displayed pair leaves that verdict intact.

| Exit | Meaning |
| --- | --- |
| 0 | All 425 assertions, the separate runtime controls and the original strict gate passed |
| 1 | At least one assertion, runtime control or original check failed, including missing proof |
| 2 | Evidence collection failed, including changed sources, stale references, an invalid control or an unstable capture |

## Reproduce the result

Run the following commands in the same Python environment as the launcher. Substitute the two fresh directories printed by separate invocations of `Verification/check`. A strict failure can still reproduce exactly.

```sh
python3 -B Verification/test_checks.py
python3 -B Verification/repeat.py .build/verification/run-FIRST .build/verification/run-SECOND
```

The repeat audit checks all 425 IDs, failures in `assertions.log`, `cases.csv`, detailed JSON observations, inputs, source fingerprints, frame names, dimensions and decoded RGBA pixels. It rejects the same directory supplied twice. The manifest digest in `run.py` pins the read-only browser references. The original verifier also verifies the fixture inputs and reference images. No command here records new goldens.

## Visual checks

- The original 2,002 SwiftUI frames cover the role index and the overlapping 133 gallery fixtures. Each is captured twice offscreen at the frozen size and time. The original gate runs independently.
- Of 268 visual roles, 197 use a discriminating frozen pair and 71 use separate inputs in `visual.py`. All 79 supplemental pairs remain available for inspection, including eight without sufficient contrast. For example, #70 needs a positioned outer viewport to make the `clip` attribute visible.
- Every visual role also has a focused pair from `controls.py` and `paint_controls.py`. For 173 roles, simpler reference drawings X and Y must agree exactly with A and B in Chromium. The verifier checks the same equivalences within SwiftSVG. The remaining 95 use direct browser comparisons. An agreement within each engine cannot excuse a cross-engine pixel mismatch.
- `variants.py` keeps 67 additional pairs across five rounds for the 23 roles that matched simpler visual checks. Every run executes all 67 regardless of current failures. The rounds contain 23, 21, 12, 8 and 3 pairs. Of these, 64 also have simpler reference drawings. Examples include group opacity over overlapping shapes, percentage strokes, color syntax, winding rules and marker order. Equal- and unequal-axis blur have separate checks.
- For each index ID the verdict records the first failed pair. The inspector retains all pairs. The CSV identifies that first failure under `selected` and `scenario`. The `focused` column describes only the original focused pair. A focused match can coexist with a failure on the frozen pair or an additional input.
- Each pair uses the same tile position for its variants. Both engines render the new pairs twice. The A/B change must be visible in Chromium at 1× and 2×. Every required frame must match in premultiplied RGBA. One level of change in one channel fails.
- **Differences** shows per-frame error magnitude. Blue marks 1–16, amber 17–80 and red 81–255. The signed B minus A analysis separately counts where only Chromium changed, only SwiftSVG changed, both changed identically, or both changed differently. Flat-region centers are selected solely from the browser pair with a one-point neighborhood at each scale. These diagnostics never relax the gate. Pixel differences alone cannot establish functional failures.

## Fixed-position diagnostic

Chromium renders the frozen fixtures on sheets. Cropping a tile preserves any differences caused by its position, including antialiasing and dithering. SwiftUI draws each input separately. The strict comparison always keeps the original sheet pixels.

Run this optional diagnostic after a completed strict run.

```sh
Verification/check --origin .build/verification/run-FIRST
Verification/check --origin .build/verification/run-SECOND --reuse .build/verification/origin-CACHE
```

The first command draws each distinct combination of SVG, size and time at the top left of an otherwise empty browser page. It checks the reference digest, every reference frame, browser and Playwright versions, pauses animation, disables page scripts and blocks network access. The second command reuses those browser measurements only after checking the exact request set, script fingerprint and PNG hashes. Omit `--reuse` to take fresh measurements.

The diagnostic writes a separate directory. It compares all selected A/B inputs for 268 visual roles and all 151 gallery frames at two scales. Its JSON keeps three counts separate.

| Key | Comparison |
| --- | --- |
| original | The saved Chromium capture against SwiftUI |
| isolated | Chromium at (0, 0) against SwiftUI |
| position | The saved browser capture against the same browser at (0, 0) |

These are pixel measurements only. The diagnostic never changes an assertion, a reference image or the verdict for a role. It omits the X/Y equivalence tests and all behavior checks, which belong to the strict run.

## Original-position diagnostic

```sh
Verification/check --tiles .build/verification/run-FIRST
```

The strict run draws the public SwiftUI view at its own origin. Chromium cropped its frozen images from sheets. This additional check keeps every browser image in place and moves SwiftUI to the matching coordinates. Neither diagnostic changes the strict verdict.

The sheet test compiles two independent entry points from `TiledSnapshot.swift`.

- The public build imports SwiftSVG normally. Each parsed source becomes an `SVGViewportData` child on a blank page. The child keeps its original size, mapping, root attributes and elements. Each page keeps its definitions, animation time and document state. SwiftUI composes the pages in a ZStack and captures the public `SVG` views. Using a viewport carries the placement into the canvas. Offsetting a SwiftUI view alone resets its internal drawing origin.
- The second build calls the Canvas renderer directly on the original documents, with the original element trees. A translated and clipped GraphicsContext supplies each placement. This path does not use a wrapper viewport or a platform interaction overlay.

Open the new `tiled-*/Verification.html` to compare either SwiftUI render against the same browser image. **Sheet position** switches the SwiftUI capture, heat map, A/B changes and equivalent drawings together. The status badge and the 425-case total always report the strict result. Filter by **Position differences** to see mismatches that disappear at the original position, or by **Scripts off** for the separate embedded-script checks. The inspector checks the source fingerprints, both scale counts, duplicate frames and measured differences against the run before embedding any sheet results.

The sheet grouping comes from the pinned browser capture script. The diagnostic computes positions for the entire request list before selecting the cases to measure. It checks recorded positions at both scales for every supplemental, focused and variant input. It rejects a package or verifier change since the selected strict run.

The pinned software compositor uses overlapping raster tiles. A [border on either side of an interior tile](https://github.com/chromium/chromium/blob/148.0.7778.96/cc/base/tiling_data.cc) leaves 254 interior device pixels in a 256-pixel tile. The tile size here is an inference from the dither pattern observed across the sheets. SwiftUI draws each tile in an offscreen ImageRenderer. Each output pixel comes from one tile. A clip can divide the shape at a different point on a curve or change the start of the dither pattern. No phase is chosen by comparing a drawing with its target.

The diagnostic renders all 1,831 selected inputs twice per entry point at both scales. Both repeats must be identical and all 3,662 public SwiftUI crops must match their direct Canvas counterparts in decoded RGBA. It then compares the public captures against Chromium. The results in `diagnostic.json` separate the 2,412 A/B frames, the same frames plus 948 independent equivalent drawings, and 302 gallery frames. `comparison.json` retains per-frame pixel counts, maximum channel error and the sum of absolute premultiplied channel differences.

## Gaussian blur

Run `Verification/check --blur` independently. It uses six rounded rectangles, all 48 positions on each sheet and both display scales. Each of the 576 comparisons requires two matching Chromium captures, two matching public SwiftUI renders and two matching direct Canvas renders. The native entry points must agree pixel for pixel. Four of those frames also have to match the existing frozen gallery files at their original coordinates. The command returns 1 for any visual difference. The report in `blur-*/diagnostic.json` identifies the individual frames. This diagnostic never updates goldens or changes the verdicts for the 425 cases.

## Embedded images

The main run includes 60 [bitmap controls](bitmaps.py) at 1× and 2×.
They cover 36 missing fragment references and 24 embedded stripe patterns.
The checks vary viewport size, aspect alignment, crop, and odd or even source dimensions.
A missing local fragment with a fitted aspect ratio paints the packaged [Chromium image](../Sources/SwiftSVG/Resources/Chromium/NOTICE.txt).
The four no-aspect controls stay transparent. External images stay unloaded.

A reused browser page can serve a cached sample for a smaller size.
Each supplemental bitmap uses a fresh browser context.
A second pass reverses the order in both renderers.
All decoded repeats must agree, the visibility checks must hold, and each cross-engine comparison requires zero changed pixels.
These supplemental captures never replace a frozen image.

## Behavior checks

The 141 interaction cases include events, scripts, URL activation, overlapping targets, a view fragment, keyboard focus, cursor and accessibility. They run against the public SwiftUI view in a never-ordered, non-key AppKit window. The process prohibits activation. It intercepts URL requests locally and sends no system-wide events. Controls are separate from the SVG under test.

| Path | Evidence and limits |
| --- | --- |
| Links and hit testing | Real AppKit hit tests at center and edge, button activation or mouse events, intercepted SwiftUI URLs and overlapping SwiftUI Links with the front layer enabled or disabled. A correct URL alone cannot establish a link policy. |
| Focus and keys | Initial first responder after queued SwiftUI updates, key-view loop and delivery to a focusable responder. Separate TextField controls test requested and absent initial focus. |
| Accessibility | Enable the SwiftUI accessibility environment locally. Traverse both AppKit views and SwiftUI accessibility elements. Labeled Canvas controls, a checkbox, a plain Canvas and an AppKit button calibrate roles, labels and absence. A missing target fails before any property-specific claim. |
| Events and scripts | Observe a red control and a red-to-green handler response. Check mouse, wheel, key, resize and mount delivery. Tap, double tap and hover need separate SwiftUI callback controls. A tracking area or AppKit mouse event alone cannot establish gesture recognition. |
| Drag and drop | A private pasteboard and local dragging info exercise registered AppKit destinations, including SwiftUI child views outside the mouse hit chain. A SwiftUI drop control must receive one provider. Drag movement alone cannot establish OS source callbacks. |
| Animation events | Chromium plays through the actual begin, repeat and end boundaries. The native test samples the animation before and after each boundary. The moving edge must reach the expected positions independently of the handler color. |
| Browser | Playwright drives input and local SVG documents. Other event tests explicitly identify synthetic DOM or window dispatch. Policy probes use in-memory origins with external requests blocked and downloads rejected. Only generated controls allow scripts. The screenshot harness remains script-disabled. |

The remaining 16 roles use four named metadata tests and twelve semantic checks. Raw attributes and model fields cannot prove runtime behavior. The language switch also has a separate explicit branch-selection assertion alongside its visual test.

### Reading a failed interaction check

| Observation | Evidence to inspect |
| --- | --- |
| No signal | The browser may expose identical accessibility trees. `native_ax_only` separately records whether the hosted AppKit target exposed both expected values. |
| Unsupported | A target or URL can be correct while the requested effect is absent. Check the browser and native A/B observations in `cases.json`. |
| No tap or hover control | The offscreen SwiftUI calibration failed. Dispatch to an AppKit view alone cannot establish that a gesture fired. |
| No drop target | The local drag found no receiver on the SVG. |
| No response | The observed input left the expected handler effect absent. The disabled-script check separately requires red pixels before and after the probe and no URL activation. |

The **Scripts off** filter collects the 75 inline handlers and one script element. Their strict verdicts describe browser compatibility. The [runtime policy](../docs/features/svg-event-execution.md) requires all 76 to remain inert. The HTML inspector displays source as text and images as PNGs.

### Native callbacks and triggered rendering

Run `Verification/check --events` to replay real pointer actions at 1× and 2×. The probe mounts the public SwiftUI view in an invisible AppKit window. Each input goes to the hit-tested native view. The same host stays mounted while the test changes document time and captures pixels. Playwright clicks matching local SVGs in pinned Chromium with network access and SVG scripting blocked. Repeat-dependent cases play through a trusted repeat notification before sampling.

The command records two independent passes and requires identical events, targets and decoded pixels for each renderer. It checks down, up and click sequences against fixture expectations before comparing browser and native frames. The native [timing assertions](event_controls.py) also require all 35 start, repeat and end callbacks per scale, including the target, animation ID, iteration, time and ordering. `events-*/diagnostic.json` contains the measured differences. Each renderer writes `events.json` with its own observations. Only the Swift log includes lifecycle callbacks.

The [interaction suite](../Tests/SwiftSVGTests/SVGNativeEventTests.swift) additionally exercises hidden UIKit controls, AppKit keyboard and tracking events, live playback and cancellation. UIKit tests use hit testing and control actions on a simulator. No window is presented and no global input is posted.

To drive touches through iOS, run [Verification/iOS/check](iOS/check) from the checkout. This optional test uses Python 3, XcodeGen, Xcode and an installed iOS 18 or newer iPhone simulator runtime. It generates an app project in a temporary directory, references the local package and runs XCUITest on a new headless simulator. It removes the simulator and temporary project on exit. The app and tests add no dependencies to the library.

The [tests](iOS/EventProbeTests.swift) tap, double-tap and drag by screen coordinates. They read the Swift callback log through accessibility and sample interior colors from simulator screenshots. The tap test also checks the initial location, repeated playback, a chained fill and activation at the new location. A disabled-state control checks that SwiftUI suppresses the same input. The result bundle under `.build/verification/touch-*/Touch.xcresult` includes the screenshots.

The phone app also exercises a separate current and new tab, a proposed download filename, disabled controls and three releases outside the original anchor.
The iPad run uses `Verification/iOS/check --ipad` with the same test app and separate pointer and keyboard tests.
It checks a UIKit button first, then sends a hover, a scroll and a click over an SVG shape.
The simulator may deliver queued hover input when the next scroll arrives.
Short scroll impulses can end before the UIKit pan recognizer reports a translation.
The test uses the same 120-point scroll on the button and the SVG.
It logs the button's hit count and translations, requires nonzero movement and checks the SVG's local wheel coordinates.
The pointer test records the callbacks and checks the corresponding SVG fills.
The keyboard test first sends a hardware key to a native button outside the SVG.
It calibrates Return against UIKit’s hardware key code.
It then taps the graphic and checks key-down and key-up triggers, one activation on Return, loss of focus, an enclosing group and disabled input.
It does not synthesize system events on the Mac.

These comparisons supplement the pinned index. A Swift callback cannot satisfy a test that requires execution of an inline script.

### iPhone capture and repeat audit

Run the following after two independent strict runs of the current sources.

~~~sh
Verification/check --mobile .build/verification/run-FIRST
Verification/check --mobile .build/verification/run-SECOND --compare .build/verification/iphone-FIRST
~~~

Both commands verify the strict evidence, source fingerprints, browser build and reference digest first.
The [iPhone capture](iOS/MobileCapture.swift) uses the public SwiftUI view in a hidden host and the simulator lifecycle from the touch suite.
Each run creates a new simulator and removes it on exit.
The 425 rows in `index.json` cover each ID exactly once.

| IDs | Measurement |
| --- | --- |
| 268 visual roles | Compare all A/B frames with pinned Chromium and macOS. Report placement separately. Keep every changed pixel. |
| 49 accessibility roles | Inspect UIKit properties, custom content and local rotor searches. Descriptions cannot establish editing, speech or live announcements. |
| 12 hit and link roles | Dispatch at the center and outside through hit-tested controls. Intercept host URL, context, filename and language. |
| 76 scripts and handlers | Tap each variant. Require the exact target, red pixels before and after, and no link. This checks inert content, without simulating browser-only events. |
| 2 focus roles | Inspect focus eligibility and preferred focus, without forcing a focus change. |
| 1 cursor | Query the active pointer interaction at the center and outside. No hardware pointer is required for this check. |
| 1 named view | Activate the link and check the new center color. |
| 4 metadata roles | Read title, description, metadata text and language through the public model. |
| 12 runtime roles | Measure native response separately from exact agreement across engines at both scales. |

The iPhone run also replays the 15 event fixtures using the same clock, hit-tested UIKit controls and a continuous SwiftUI host.
It compares 172 frames with fresh offline Chromium captures and verifies the native callback sequence independently.
The XCUITests above cover actual simulator gestures separately.

For the 268 visual roles, `visual-responses.json` records 268 selected pairs, 268 focused pairs and 67 extra pairs at each scale.
Each pair must change at least one common pixel in both engines.
Each matching state must be closer than either swapped state by total absolute premultiplied RGBA error.
Ties, reversed states and missing responses fail.
Both native colors must also match exactly at every changed interior sample selected from flat reference neighborhoods.
These checks use the original sheet positions. A distinguishable response does not imply exact pixels.

The same iPhone run checks the six Gaussian blur inputs at 48 positions and both scales.
It compares 576 frames against fresh Chromium captures and verifies the four frozen anchors.
The results in `blur-frames.json` stay separate from the 425 cases.

The repeat audit compares 4,822 isolated captures, 3,662 positioned captures, 576 blur controls and 172 triggered frames as decoded pixels.
It also compares the 576 browser blur frames and 172 browser interaction frames across runs.
It also compares all 145 A/B observations, measured signals, input plans and summaries.
A missing or overlapping ID, missing behavior, failed visual response, wrong interior color, failed bitmap or blur control, missing runtime signal, incorrect event frame, changed callback or unstable repeat fails the command.
Every other visual mismatch remains in the output.
The iPhone diagnostic never promotes a result in the macOS strict index.

### Native regression tests

Run `swift test --filter 'SVGHostedInteractionTests|SVGInteractionTests'` on macOS. Run `SVGUIKitInteractionTests` on an iPhone simulator. These tests mount the public view in an offscreen host. Each host intercepts URLs locally. None activates a browser or orders a window.

| Scenario | Expected native effect |
| --- | --- |
| Release on a sibling inside one link | Activate that link once. Releasing in a different link cancels the press. |
| Disable the focused link | Clear its keyboard focus. Preserve focus on any other control. |
| Update a table or heading in place | Return the new row, column, span, sort direction and level. Discard the old values. |
| Activate an inline link | Resolve just its own text. The gap between positioned characters can hit a lower link. |
| Change a destination mid-press | Cancel the pending activation. A redraw preserving the destination retains the press. |

The [mobile link tests](../Tests/SwiftSVGTests/SVGMobileLinkTests.swift) verify the default SwiftUI opener and an opt-in host.
The AppKit host selects a real in-memory tab or names a file wrapper.
Outside activations must leave the host unchanged.
The private link cases require exactly one intended URL and no additional action.
Tests intercept requests to reserved local paths and run a positive URLSession control before and after the SVG.
They do not audit network traffic from the embedding application.

The [Core Accessibility API Mappings for autocomplete](https://www.w3.org/TR/core-aam-1.2/#ariaAutocompleteInlineListBoth) define no macOS AX property for the tested values. [The same applies to none](https://www.w3.org/TR/core-aam-1.2/#ariaAutocompleteNone). The hosted test reads the declared mode through [custom accessibility content](https://developer.apple.com/documentation/accessibility/axcustomcontentprovider).
It requires the expected description and importance on a real accessible field.
The view remains a drawing. It does not edit text or issue suggestions.

### Runtime controls for the twelve semantic cases

The original browser pairs for these roles do not demonstrate the requested rendering change. Select **Runtime** on one of these cases to compare the attribute and control drawings. Each check requires a passing, named Swift test, visible ink, repeatable browser and SwiftUI captures and the specified contrast at both scales.

| IDs | What the independent check establishes |
| --- | --- |
| 171, 339 | A one-weight convolution and right-side lettering match browser drawings with an explicit translation and a reversed curve. |
| 203, 341 | Stretch and automatic spacing change native glyphs on a curve. Straight controls agree in both engines. Swift tests measure the transformed geometry. |
| 140, 151, 152, 294 | CSS font adjustment, character rotation, vertical text orientation and the `pathLength` spelling work on their own controls. |
| 79, 288, 301, 390 | The tested attribute stays inactive. A separate paint, motion or timing change must be visible. |

`runtime/observations.json` records per-scale contrast and differences. The repeat audit recomputes these measurements from 96 images per engine. A failed control fails the run. A passing control never promotes a missing browser comparison to a strict pass.

Read `cases.json` for the actual A/B observations, `summary.json` for source and tool versions, `extra/native.json` for calibration, and `extra/behavior.json` for browser results. Missing dispatch support or a failed gesture control stays red as a proof gap. Missing targets and observed wrong responses stay separate. The number of passing cases is sensitive to the inputs. This finite macOS suite does not establish full SVG conformance or certify other operating systems.

## Interpreting differences

The browser comparison and the native regression suites have different jobs. For example, `discardRemovesRenderedTargetAtItsBeginTime` requires removal at the specified time. A browser that keeps the element visible yields a gallery mismatch. Missing fragment references use a bounded indicator. `externalAndNonRasterDataStayInert` checks the separate rule for external URLs and invalid image data.

| Test suite | Reference for interpreting the measurement |
| --- | --- |
| `SVGGaussianBlurTests`, `SVGFilterRenderingTests` | [Blur path and raster bounds](../docs/features/gaussian-blur.md), [Filter Effects](https://www.w3.org/TR/filter-effects-1/) |
| `SVGGradientPaintingTests`, `SVGPatternPaintingTests` | [Gradient and pattern coordinates](https://www.w3.org/TR/SVG2/pservers.html) |
| `SVGTextPaintingTests` | [Text chunks, paths and spacing](https://www.w3.org/TR/SVG2/text.html), [font adjustment](https://www.w3.org/TR/css-fonts-4/#font-size-adjust-prop), [vertical orientation](https://www.w3.org/TR/css-writing-modes-4/#text-orientation) |
| Text tracking and kerning | [Apple tracking tables](https://developer.apple.com/fonts/TrueType-Reference-Manual/RM06/Chap6trak.html), [OpenType positioning](https://learn.microsoft.com/en-us/typography/opentype/spec/gpos), [Chromium font metrics](https://github.com/chromium/chromium/blob/148.0.7778.96/third_party/blink/renderer/platform/fonts/simple_font_data.cc#L165-L176) |
| `SVGInteractionTests`, `SVGHostedInteractionTests` | [Pointer targeting](https://www.w3.org/TR/SVG2/interact.html#PointerEventsProperty), [AppKit tracking areas](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/TrackingAreaObjects/TrackingAreaObjects.html) |
| `SVGAnimationRuntimeTests` | [SMIL timing](https://www.w3.org/TR/SMIL3/smil-timing.html), [animation accumulation](https://www.w3.org/TR/SVG11/animate.html) |
