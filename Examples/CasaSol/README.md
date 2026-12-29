# Casa Sol

Explore a coastal house using live SVGs and SwiftUI.

[![Casa Sol map, villa and interactive floor plan](Media/CasaSol.png)](Media/CasaSol.mp4)

[Watch the 22-second simulator recording](Media/CasaSol.mp4). XCUITest tapped the running Release build on an iPhone 16 Pro simulator. Only startup and teardown were trimmed.

## Run

1. Clone the full SwiftSVG repository and open `Examples/CasaSol/CasaSol.xcodeproj` in Xcode 16.3 or later.
2. Select the shared **CasaSol** scheme and an iPhone simulator running iOS 18 or later.
3. For smoother animation, choose **Product → Scheme → Edit Scheme → Run → Info** and set **Build Configuration** to **Release**.
4. Press **Run**. All artwork is bundled. The project references the Swift package two directories above it.

The Xcode project is checked in. XcodeGen is only needed to regenerate it after changing `project.yml`.

## Take the tour

- Tap **Home** in the bottom bar. The outline changes color and weight before growing into the villa.
- Tap the villa to lift its roof. **Rooms** also opens the plan from the map.
- Tap any room or its furniture to change the floor color and read its area.
- Tap the circular arrow to return to the map. Reduce Motion skips the transitions.

## Implementation

- [Artwork.swift](CasaSol/Artwork.swift) parses the bundled SVGs once. It edits the Home icon and floor by element ID using `SVGDocument.modifyingElement`.
- [CasaSol.swift](CasaSol/CasaSol.swift) handles Home clicks through SwiftSVG and animates the tour with SwiftUI.
- [House.swift](CasaSol/House.swift) projects two SVG roof panels and handles taps on the villa and rooms. [Floor.svg](CasaSol/Artwork/Floor.svg) sets furniture to `pointer-events="none"` so SwiftSVG selects the actual floor beneath it.

Run **Product → Test** to exercise Home, the villa, all five rooms and replay with [XCUITest](CasaSolUITests/CasaSolUITests.swift).

## Record the running app

Use the Release configuration for smooth playback. Debug builds can pause while drawing the detailed landscape. Disable Reduce Motion to see the transitions.

With one iPhone simulator booted, run these commands from the repository root in separate terminals. Start the recorder first.

```sh
xcrun simctl io booted recordVideo --codec=h264 CasaSol.mp4
```

```sh
TEST_RUNNER_CASA_SOL_RECORD=1 xcodebuild \
  -project Examples/CasaSol/CasaSol.xcodeproj -scheme CasaSol \
  -configuration Release -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  -parallel-testing-enabled NO -only-testing:CasaSolUITests/CasaSolUITests/testTour test
```

Replace the destination with your booted device if needed. The test pauses briefly between taps for reading. Stop the recorder with Control-C and trim the simulator startup and teardown.
