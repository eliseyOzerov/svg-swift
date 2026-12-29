# SVG path morphing in Casa Sol

## SwiftSVG

- Animate a path’s `d` with explicit `<animate attributeName="d" values="…;…"/>` keyframes.
- Support one straight-edged contour using `M L H V Z` and relative equivalents.
- Resolve relative coordinates, repeated pairs and horizontal or vertical lines to absolute vertices.
- Require the same vertex count and open or closed ending throughout.
- Pair vertices in author order and interpolate both coordinates.
- Use existing linear or spline timing, event starts and end behavior.
- Ignore the entire morph for incompatible, malformed or unsupported keyframes.
- Leave the underlying path and other animations intact in that case.
- Use the same sampled geometry for rendering and hit testing.

## Shared tour

- Update the single `CasaSol.svg` shared by CasaSolSVG and CasaSolControls.
- Keep the default SwiftUI host and existing typed control IDs.
- After Home’s press, reshape the `outline` path into the villa’s gable.
- Carry the `iconPane` circle into the villa’s round window.
- On a villa or roof tap, fold the walls into the plan perimeter as the roof lifts.
- Keep shared edges continuous without dissolving scenes or covering a shape swap.
- Grow, move or reveal supporting details around that geometry.
- Preserve direct Rooms access, five selectable rooms and Replay.
- Keep the [typed controls](typed-svg-controls.md) playback and editing behavior.

## Acceptance checks

- Animate `M0 0H20V20H0Z` to `M40 0L80 0L70 20L50 20Z` linearly over one second.
- At 0, 0.5 and 1 second with freeze, expect the start, `M20 0L50 0L45 20L25 20Z` and end.
- Without freeze, expect the underlying path at one second.
- At halfway, paint and hit (35,10) and miss (10,10) and (60,10).
- Change vertex count, omit closure, add a curve or truncate a coordinate pair.
- Each invalid sequence keeps the underlying geometry while a fill animation advances.
- In both apps, inspect both transitions at start, midpoint and end.
- Follow the same gable and wall vertices through intermediate poses without double outlines.
- In both apps, tap Home, then the villa or roof, select each room and replay.
- From the reset screen, tap Rooms and select a room directly.
- In Controls, pause during growth and edit outline width and window fill.
- Only paint changes until playback resumes from the same pose.
- Seek across both transitions in both directions and recover the same poses.
- Releasing the slider restores the prior playing or paused state.
- Replay restores the tappable Home icon and retains paint edits.
