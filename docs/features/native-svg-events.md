# Native SVG events

## Decisions

- The host opts into native Swift callbacks on the public `SVG` view.
- A tap identifies the painted target and its ancestors, including a named map region around a path.
- A scoped callback observes its matching subtree once, even when the target also opens a link.
- Native input obeys the current transform, clip, stacking order, pointer policy and disabled state.
- Releasing outside, cancelling or replacing a pressed control cancels activation.
- Keep link opening, local views, keyboard focus and accessibility activation on their existing native paths.
- An animation can listen to its own target or a named target without a Swift callback.
- Accept event-based begin and end lists, offsets and dependencies on another animation's begin, repeat or end.
- Report animation starts, repeats and ends to Swift once per boundary, even across skipped frames.
- Apply restart, duration and fill rules to both rendering and hit testing.
- The view owns playback. Simultaneous views, replaced documents and disabled animations must not share triggers.
- Never interpret scripts or inline handler text, fetch resources or send tracking pings in response to an event.
- No browser drag payloads, HTML forms or operating-system pasteboard access.

## Scenarios

- Click a transformed, clipped child of a named group → its ID and group reach Swift exactly once.
- Click an obscured target → only the front target receives input unless pointer events are disabled there.
- Release outside a shape, cancel the press or disable the host → no activation or start.
- Activate a link with input or accessibility → one callback and one host URL action.
- Press Return on a focused target → activate it through the same native path.
- Move, press and drag across the native surface → report the input sequence and location where available.
- Tap a shape containing a timed change → paint and hit bounds change together.
- Tap a separate trigger, then advance a fixed clock → delayed start, repeat and chained completion happen at their exact times.
- Trigger an explicit end or restart → respect freeze, removal and restart policy.
- Refresh at the same time → no duplicate notifications.
- Disable animations → input still reaches Swift and the original drawing stays put.
- Mount the same drawing twice or replace it → earlier input cannot affect the new playback.
- Include script text and handler attributes → neither runs, including during native activation.
- Supply cyclic or malformed timing references → evaluation stays bounded.

## Verification

Use hidden AppKit and UIKit hosts, local actions and fixed-time samples.
Keep interactive evidence separate from the [425 frozen checks](../../Verification/README.md).
The [script policy](svg-event-execution.md) remains in force.

Timing references follow [SVG animation timing](https://svgwg.org/specs/animations/#TimingAttributes).

### Native interaction evidence

Run `swift test --filter SVGNativeEventTests` for the [hosted tests](../../Tests/SwiftSVGTests/SVGNativeEventTests.swift).
The same suite runs on the iPhone simulator with UIKit controls.
The macOS keyboard, wheel and bitmap color tests use AppKit.
Run `Verification/iOS/check --ipad` for focused keys, pointer movement, scrolling and activation on iPad.

| Input and expected result | Hosted test |
| --- | --- |
| Transformed clip and stacking → the painted child and region | `nativeTapRoutesToOneClippedRegionAndRespectsPaintOrder` |
| Release outside, cancel or disable → no click | `disabledAndCancelledPressesDoNotStartAnAnimation` |
| Replace a pressed control → no stale activation | `sendingInputToAReplacedControlCannotActivateTheReplacement` |
| Link and accessible button → one link action and one button animation | `linkAndAccessibleButtonShareNativeActivationWithoutExecutingHandlers` |
| Return and blur → start and stop | `returnAndFocusUseRealFirstResponderAndKeyboardEvents` |
| Move across targets and scroll → correct targets and delta | `pointerCrossingsAndWheelPreserveTargetIdentity` |
| Drag outside → release starts the animation without a click | `nativeDragReportsMotionAndStartsAnAnimationWhenReleasedOutside` |
| Double activation → one double-click event | `doubleClickResolvesOnlyAfterTheSecondActivation` |
| Click without a subscriber → the hit area moves | `clickStartsTheDrawingAndMovesItsHitAreaWithoutASubscriber` |
| Tap on the live clock → movement without replacing the view | `nativeClickOnTheLiveClockUpdatesWithoutRebuildingTheHost` |
| Delay and repeat → one callback per boundary | `tapStartsDelayedRepeatsAndAChainExactlyOnce` |
| Explicit end → the position freezes | `namedGroupStartsAndAnotherButtonEndsTheAnimation` |
| Repeated input → respect all three restart policies | `repeatedTapsRespectTheThreeRestartPolicies` |
| Refresh at a fixed time → no duplicate callbacks | `sameTimestampDeliversOnlyNewBoundariesWhenInputArrives` |
| Disable playback → input still reaches Swift | `clicksStillReachSwiftWithAnimationsDisabled` |
| Two mounts or a new document → separate input histories | `instancesArePrivateToTheHostAndResetOnDocumentReplacement` |
| Handler source or malformed timing → no new target | `scriptAndMalformedTimingNeverCreateActionTargets` |
| Timing cycle → a separate click still works | `aBackEdgeCannotRecurseOrBlockAnIndependentClick` |
| Press, drag, cancel, tap and double-tap → 17 timing names | `nativePressDragAndCancelDriveDeclarativeTimingWithoutInputCallbacks` |
| Enter and leave → eight timing names | `nativeBoundaryCrossingsDriveAllEnterAndLeaveTimingNames` |
| Tap, type and change focus on iPad → keys drive two fills only while focused | `testHardwareKeyboardRequiresFocus` |
| Hover, scroll and click on iPad → enter, move, leave, wheel and one activation | `testPointerHoverWheelAndClick` |
| Focus, key and wheel events → nine timing names on Mac | `nativeFocusKeysAndWheelDriveTimingWithoutInputCallbacks` |

Run `Verification/check --events` for the [two-scale comparison](../../Verification/README.md#native-callbacks-and-triggered-rendering).
The measurements include input sequences and decoded pixels.
The browser's script handlers remain blocked during these probes.

Run `Verification/iOS/check` for [coordinate-driven simulator tests](../../Verification/iOS/EventProbeTests.swift).
Tap the trigger to start a delayed repeat and a chained fill.
A second tap must hit the moved shape at its new position.
Double-tapping emits one double activation and changes the lower button's color.
Dragging outside moves a handle without activating it.
SwiftUI disabling must block the same input until re-enabled.

### Playback limits

- Each track retains at most 1,024 input times per start or stop list.
- At capacity, keep the first input and the most recent entries.
- Ignore a cyclic dependency or a branch deeper than 64 animation tracks.
- Process at most 65,536 dependent windows per plan.
- Limit callback enumeration to roughly 4,096 boundaries per update. Very large jumps may skip notifications.
- Pointer drags use native movement within the view. No system drag payload is read.

