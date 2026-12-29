# Casa Sol in one SVG

[Watch the 12-second iOS Simulator recording of CasaSolControls](Media/CasaSol.mp4)

[<img src="Media/CasaSol.png" width="600" alt="Home grows into a villa, then a floor plan with playback and paint controls">](Media/CasaSol.mp4)

[Download the repository](https://github.com/eliseyOzerov/svg-swift/archive/refs/heads/main.zip) and unzip it. Open [CasaSolSVG.xcodeproj](CasaSolSVG.xcodeproj) in Xcode and choose an iPhone simulator running iOS 18 or later. The project links the local SwiftSVG package two directories up, so keep the repository together.

To match the recording, run [CasaSolControls](#try-the-generated-controls). For smoother playback, choose **Product → Scheme → Edit Scheme → Run → Info** and set **Build Configuration** to **Release**.

## Try the SVG on its own

Run **CasaSolSVG**. Its [SwiftUI host](CasaSolSVG/CasaSolSVG.swift) loads one [SVG file](CasaSolSVG/CasaSol.svg) and fits it to the screen.

Tap **Home** to open the villa. Tap the house or roof to see the floor plan. Select any of the five rooms, then use the circular arrow to restart. **Rooms** opens the plan directly from the map.

## Try the generated controls

Select **CasaSolControls** in the same project. This optional scheme runs the SwiftSVGControls build plugin on the same SVG.

1. Tap **Home** once. The icon grows into the villa and the roof lifts automatically. The finished plan stays full-screen.
2. Tap the sliders at the top right to open the controls. Drag the timeline back to the growing icon. Try an outline weight and a window color. **Auto** restores each animated value.
3. Press **Play** to continue. At the end, **Play** runs the whole animation again. Dragging pauses playback and releasing restores its previous state.
4. Close the controls with **×** for full-screen playback. Reopen them at any time without losing playback, edits or room selection. The circular arrow returns to the full map and keeps your paint edits.

**Rooms** jumps straight to room selection without starting a timeline. With Reduce Motion enabled, **Home** opens the finished plan with the sliders button immediately.

The [tour clock](CasaSolControls/TourClock.swift) links the SVG’s `roofLift` start to `growVilla.end` once during loading. The manual scheme keeps both original tap targets. Both schemes use the same SVG file.

The [SwiftUI controls](CasaSolControls/CasaSolControlsApp.swift) set `casa.outline.strokeWidth` and `casa.iconPane.fill`. The [clock](CasaSolControls/TourClock.swift) drives `SVGRenderOptions.animationTime`. The SVG stays mounted while you edit.

Run **Product → Test** in this scheme to exercise the controls, rendered colors and room selection.

## Where the interaction lives

[CasaSol.svg](CasaSolSVG/CasaSol.svg) contains the artwork, labels, tap targets and all timing. The [SwiftUI host](CasaSolSVG/CasaSolSVG.swift) loads the document and fits it to the screen.

- **Home** starts `<animate attributeName="d">` on `outline`. The icon grows into the villa’s gable, and the `iconPane` circle becomes the round window.
- **Villa** and **roofPair** flatten that same gable into the plan perimeter as the roof lifts. To change the morph, keep one straight-edged contour with matching vertex counts, order and closure across [keyframes](../../docs/features/svg-path-morphing.md).
- **Room floors** are the painted hit targets. Each `set` begins on that room's click and ends on any other selection or replay. The same events control each room label and area.
- **Replay** ends active intervals. An inert rectangle prevents repeated taps during a transition.

Run **Product → Test** in **CasaSolSVG** to exercise the map, villa, five room selections and replay. The UI test samples the actual rendered floor colors and checks that only one room stays selected. Setting `CASA_SOL_RECORD=1` in either UI test runner environment lengthens pauses for recording.

The checked-in project runs without XcodeGen. If you change [project.yml](project.yml), regenerate it with `xcodegen generate` from this directory. The [original Casa Sol](../CasaSol) demonstrates controlling separate SVGs from SwiftUI.
