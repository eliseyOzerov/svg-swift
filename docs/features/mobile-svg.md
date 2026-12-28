# Mobile SVG behavior

## Decisions

- Keep links user-initiated. Never run JavaScript, send pings or generate a referrer.
- Preserve the existing SwiftUI URL handler and named local views by default.
- Allow the host to handle a tapped link with its destination, language, download suggestion and navigation intent.
- The host controls saving files and opening destinations. The drawing cannot create a window or initiate a download by itself.
- Accept only the existing safe URL schemes and local fragments. Never dispatch script, file or credential-bearing URLs.
- Make the declared autocomplete mode available through native accessibility content on text fields.
- Expose current item, list position, sorting, table geometry and declared drag state on iOS.
- Use UIKit toggle, heading, expanded, selected, disabled and modal properties, plus focus preferences without moving system focus.
- Resolve local accessible relationships to live controls through VoiceOver rotors. Ignore hidden, detached and cyclic ownership targets.
- Describe static field settings, shortcuts and live-region preferences as accessibility content. Never install a shortcut or broadcast an announcement from untrusted input.
- Do not turn a static graphic into an editor or an operating-system drop target.
- Handle native primary actions and assistive focus changes once, including animation triggers.
- Use iPad pointer styles and local hover and scroll events over painted regions only.
- Leave ordinary taps and surrounding scrolling available to the host.
- Tapping a shape can focus its nearest explicitly tab-indexed keyboard target, including an enclosing group. Never install a global key listener.
- Forward hardware keys only while the control holds focus. Return uses the native activation path.
- Indicate a missing local image without making any network request.
- Fit, crop and resample embedded images at device scale without sampling across the crop.
- Adjust iOS text weight in device pixels. Keep the platform fonts and their own outlines.
- Leave the frozen screenshots, script assertions and no-tracking policy intact.

## Scenarios

- A labeled field declaring inline, list or both → native accessibility exposes the declared mode without replacing the label or value.
- A hidden, replaced or unrelated element → no stale accessibility details.
- A list item or sorted table cell → correct position, direction and one-based SVG indices converted to native ranges.
- A hidden or replaced related element → no stale rotor result. Search both directions through multiple targets.
- Change an accessible field or heading in place → updated label, value, level and state without previous attributes leaking through.
- A disabled link or a release outside → no URL, download or navigation request.
- Activate a link with the UIKit primary action → one request, click and animation.
- Repeated accessibility focus gains and losses → one begin and end, no clicks.
- A focused iPad target receives key down and up, with one activation on Return.
- Tap an unindexed child of a focusable group → the group receives key events and triggers its animation.
- Move focus outside, disable or replace the target → no keys or actions for that target.
- Move over the painted shape, scroll and leave → callbacks belong to that shape only.
- Ask for a pointer in a clipped or obscured area → no custom shape.
- Ask for a pointer over a passive shape → the style changes without taking finger taps.
- Activate an anchor by touch or accessibility → one host action with the selected anchor's language and destination.
- A link requesting download → a single filename suggestion without a path. No file write.
- A new-context link → a distinct host action. Ordinary links retain the default handler.
- Replace a pressed link's destination or action → cancel the previous action.
- A link with script attributes or tracking destinations → no execution, ping or automatic referrer.
- A missing local image → a bounded fallback, respecting visibility, clips, opacity and transforms.
- Embedded raster → correct crop and premultiplied samples across fractional edges and small viewports.
- A missing local fragment with no aspect fit → transparent. Blocked external content stays unloaded.
- Reverse the bitmap capture order in fresh browser contexts → identical decoded pixels.
- Change each visual input at both scales → iPhone states agree more closely with the matching Chromium images than with the opposite states. Unchanged, reversed or disjoint effects fail.
- Sample changed regions with uniform reference colors → both native colors match at every sampled center.
- Draw six blur inputs across 48 sheet positions → 576 exact iPhone comparisons including four frozen frames.
- Render named fonts at both scales → track ink weight through rotation and scaling. Record all residual differences.
- Recheck the existing Swift tests, real simulator gestures, offscreen comparisons and repeat audit.
- Measure all 49 accessibility pairs independently through the public iPhone control tree. Keep descriptive content separate from editing, announcements and browser behavior.

## Reproducible checks

The [verifier guide](../../Verification/README.md) lists the capture and repeat commands.
Run simulator tests with a new headless device. Do not send input to the host Mac.

| Scenarios | Evidence |
| --- | --- |
| Text fields, reset on reuse, role filtering and destination language | [Mounted accessibility tests](../../Tests/SwiftSVGTests/SVGMobileAccessibilityTests.swift) on Mac and iPhone |
| Table headers, spans, sparse rows, active item, rotors, hidden references and updated state | The same suite on iPhone, plus the 49 A/B values in `controls.json` |
| Touch, assistive activation, same URL with a different action, local navigation and proposed filenames | [Link tests](../../Tests/SwiftSVGTests/SVGMobileLinkTests.swift) and [iPhone coordinate input](../../Verification/iOS/EventProbeTests.swift) |
| Disabled controls, a release outside the shape, active tab preserved and a filename without path components | `testFingerMustLiftInsideTheOriginalLink`, `testTapsRouteToTheCurrentPageThenAnIndependentPage`, `testSaveAndDisabledLinkRespectHostAndAccessibility` |
| No outbound requests to the marker endpoints | `loadingAndActivatingUntrustedContentMakesNoURLSessionRequests` calibrates a local protocol before and after the test |
| Native primary action, accessibility focus and event timing | [Hosted input tests](../../Tests/SwiftSVGTests/SVGNativeEventTests.swift), [15 triggered drawings](../../Verification/events.py) and [callback expectations](../../Verification/event_controls.py) |
| Pointer shape, local wheel handling, clipped regions, inactive responders and nested focus | [UIKit controls](../../Tests/SwiftSVGTests/SVGUIKitInteractionTests.swift) |
| Key-down, key-up, Return, group focus, hover, scroll and click | `testHardwareKeyboardRequiresFocus` and `testPointerHoverWheelAndClick` on iPad |
| Missing images, aspect fit, crop, alpha, repeated reduction and external content | [Image tests](../../Tests/SwiftSVGTests/SVGEmbeddedImageTests.swift) and [two-scale bitmap controls](../../Verification/bitmaps.py) in reversed capture order |
| Typeface weight, scaling and rotation | `textWeightTracksTheDeviceTransform` in [text tests](../../Tests/SwiftSVGTests/SVGTextPaintingTests.swift), plus all exact pixel differences in `frames.json` and `positioned.json` |
| The full index and independent repeats | `cases.json` for macOS, `index.json` and `repeat.json` for iPhone |
| Change direction, interior colors and blur | `visual-responses.json` and `blur-frames.json` from the [iPhone audit](../../Verification/README.md#iphone-capture-and-repeat-audit) |

The static SwiftUI image renderer skips the transparent platform interaction overlay.
The mounted hosts separately exercise live UIKit and AppKit controls.
The gesture tests capture the composited app surface after simulated input.
Inspecting the accessibility properties cannot verify VoiceOver speech.
The URL probe covers its instrumented requests, not traffic initiated later by a host app.

## Platform references

[Core-AAM autocomplete mapping](https://www.w3.org/TR/core-aam-1.2/#ariaAutocompleteInlineListBoth) defines no dedicated macOS property.
Use [Apple's custom accessibility content](https://developer.apple.com/documentation/accessibility/axcustomcontentprovider) for the description.
The [UIKit table cell range](https://developer.apple.com/documentation/uikit/uiaccessibilitycontainerdatatablecell/accessibilityrowrange()) uses a start position and span.

UIKit exposes [toggle traits](https://developer.apple.com/documentation/uikit/uiaccessibilitytraits/togglebutton), [expanded status](https://developer.apple.com/documentation/uikit/uiaccessibilityexpandedstatus) and [custom rotor searches](https://developer.apple.com/documentation/uikit/uiaccessibilitycustomrotor).
The missing-image glyph comes from [Chromium’s Blink resources](https://github.com/chromium/chromium/blob/148.0.7778.96/third_party/blink/public/default_100_percent/blink/broken_image.png).
The original notices ship [alongside the asset](../../Sources/SwiftSVG/Resources/Chromium/NOTICE.txt).

[UIKit pointer interactions](https://developer.apple.com/documentation/uikit/pointer-interactions),
[hover](https://developer.apple.com/documentation/uikit/uihovergesturerecognizer),
[scroll gestures](https://developer.apple.com/documentation/uikit/uipangesturerecognizer/allowedscrolltypesmask)
[focused key events](https://developer.apple.com/documentation/uikit/uiresponder/pressesbegan(_:with:))
and [accessibility focus](https://developer.apple.com/documentation/objectivec/uiaccessibilityfocus?language=objc) use local system input.

Image geometry follows Blink’s [aspect handling](https://github.com/chromium/chromium/blob/148.0.7778.96/third_party/blink/renderer/core/svg/svg_preserve_aspect_ratio.cc)
and [image painter](https://github.com/chromium/chromium/blob/148.0.7778.96/third_party/blink/renderer/core/paint/svg_image_painter.cc).
The sampler was checked against [Chromium image scaling](https://github.com/chromium/chromium/blob/148.0.7778.96/cc/tiles/software_image_decode_cache_utils.cc)
and [Skia mipmap filtering](https://github.com/google/skia/blob/afe8b760ada5128164f9826866b4381a3463df41/src/core/SkMipmapHQDownSampler.cpp).
