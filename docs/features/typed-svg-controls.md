# Typed SVG controls

## Behavior

- Keep the default CasaSolSVG scheme manual. Both schemes bundle one identical SVG.
- Add an optional CasaSolControls scheme using that same artwork.
- Start with the map filling the display. Home plays both morphs in one continuous run.
- Freeze on the full-screen plan. Reveal only a sliders button opposite Replay.
- Open the playback and paint controls on demand above the artwork. Keep rooms tappable.
- Closing the controls restores full-screen artwork without changing playback, paint or selection.
- Play at the end repeats the whole run. SVG Replay returns to the full map.
- Direct Rooms bypasses the tour and its controls. Reduce Motion skips Home to the finished plan with the sliders button.
- Pause while scrubbing and restore the previous playback state on release.
- Ignore artwork taps while reviewing the animation. Restore interactions at its end.
- Let edits preserve playback time, running state and recorded taps.
- Keep room selection and SVG Replay working after edits.
- Keep edits until cleared, even across Replay.

## API and implementation

- Opt in through a SwiftPM build-tool plugin.
- Generate Swift accessors from named elements in `CasaSol.svg`.
- Track the SVG as a build input and regenerate on changes.
- Keep string IDs inside generated code.
- Give each accessor its SVG element type.
- Example edits are `casa.outline.strokeWidth = 4` and `casa.iconPane.fill = .color(.red)`.
- Pass the generated paint overrides separately to the mounted SVG.
- Apply overrides after SVG animation sampling, including hit testing.
- Clearing an override reveals the current animated value.
- Drive `SVGRenderOptions.animationTime` from the example's controllable clock.
- Opt into `usesLivePainting` in CasaSolControls only. Keep explicit-time rendering unchanged by default.
- Keep the source document stable because replacing it resets event history.
- No JavaScript, runtime code generation or new playback engine.

## Acceptance checks

- Build both schemes from a clean checkout with one SVG each.
- The default tour still selects all five rooms and replays.
- Rebuild after renaming an ID and verify renamed accessors appear.
- Removing a referenced ID makes its old Swift use fail compilation.
- Reject duplicate IDs or Swift name collisions with a clear diagnostic.
- Tap Home once. Verify the villa, then the plan without another tap or prompt.
- Verify the map, both morphs and the finished plan fill the screen. Only the settled plan shows the sliders button.
- Select a room, open the controls above the plan, and verify selection remains visible.
- Close and reopen while paused and playing. Verify edits persist and only active playback advances.
- Seek to the growing icon while paused and change the visible outline width.
- Only the stroke changes until playback resumes from that frame.
- Edit the window fill during growth and verify motion continues.
- Scrub across the roof lift and verify position follows the slider.
- Scrub during playback and verify automatic resume. Scrub while paused and verify the frame holds.
- Rewind before a recorded tap and verify artwork taps become available again at that tap.
- Verify explicit clocks use the default renderer unless live painting is enabled.
- Select Kitchen and edit the outline without losing Kitchen.
- Tap another room and verify only that room stays selected.
- Press Play at the end and verify both transitions replay with edits and room selection.
- Tap SVG Replay and verify the edited Home icon still responds with controls hidden.
- Tap Rooms and verify all five rooms respond without a timeline.
- With Reduce Motion enabled, verify Home skips to the plan with only the sliders button.
