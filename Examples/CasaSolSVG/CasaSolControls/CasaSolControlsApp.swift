import SwiftSVG
import SwiftUI
import UIKit

@main
struct CasaSolControlsApp: App {
    var body: some Scene {
        WindowGroup { Tour() }
    }
}

private struct Tour: View {
    @State private var casa = CasaSolControls()
    @State private var clock = TourClock()
    @State private var inspectorOpen = false
    private let mint = SwiftUI.Color(red: 0.34, green: 0.90, blue: 0.83)
    // Continue the SVG floor plan's #0c2032 background beside the fitted artwork.
    private let navy = SwiftUI.Color(red: 12 / 255, green: 32 / 255, blue: 50 / 255)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let scene = TourScene.bundled {
            GeometryReader { proxy in
                TimelineView(.animation(paused: !clock.needsTimelineUpdates)) { timeline in
                    let time = clock.time(at: timeline.date)
                    VStack(spacing: 0) {
                        if inspectorOpen {
                            VStack(spacing: 4) {
                                transport(at: time)
                                paintControls
                            }
                            .padding(.top, 10)
                            .padding(.bottom, 4)
                            .background(SwiftUI.Color(red: 0.095, green: 0.18, blue: 0.25),
                                        in: RoundedRectangle(cornerRadius: 26))
                            .padding(.horizontal, 12)
                            .padding(.top, proxy.safeAreaInsets.top + 6)
                            .transition(reduceMotion ? .identity : .move(edge: .top))
                        }
                        artwork(scene, at: time)
                            .overlay {
                                if clock.canReview && !inspectorOpen {
                                    GeometryReader { art in
                                        // Mirror the SVG's Replay button at (53, 99).
                                        controlsButton
                                            .position(x: art.size.width * 349 / 402,
                                                      y: max(proxy.safeAreaInsets.top + 24,
                                                             art.size.height * 99 / 874))
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: inspectorOpen)
                    .onChange(of: clock.isPlaying && clock.atEnd(time)) {
                        if clock.isPlaying && clock.atEnd(time) { clock.settle() }
                    }
                }
                .ignoresSafeArea()
            }
            .statusBarHidden()
            .background(navy.ignoresSafeArea())
            .tint(mint)
        } else {
            ContentUnavailableView("Couldn’t load Casa Sol", systemImage: "house")
        }
    }

    private var controlsButton: some View {
        Button { inspectorOpen = true } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(navy.opacity(0.9), in: Circle())
                .overlay(Circle().stroke(SwiftUI.Color(red: 0.55, green: 0.66, blue: 0.72), lineWidth: 1))
        }
        .accessibilityLabel("Show controls")
    }

    private func artwork(_ scene: TourScene, at time: TimeInterval) -> some View {
        var options = SVGRenderOptions(animationTime: time, renderingMode: .original)
        options.usesLivePainting = true
        options.paintOverrides = casa.overrides
        // Recorded room choices play out before the artwork accepts a new branch.
        let reviewing = !clock.atEnd(time)
        return SVG(scene.document, options: options)
            .onSVGEvent(.click) { event in
                if casa.home.matches(event) {
                    clock.begin(at: event.timestamp, scene: scene, reduceMotion: reduceMotion)
                } else if casa.replay.matches(event) {
                    inspectorOpen = false
                    clock.restart(at: event.timestamp)
                } else if casa.roomsLink.matches(event) || casa.kitchen.matches(event)
                            || casa.living.matches(event) || casa.bedroom.matches(event)
                            || casa.hall.matches(event) || casa.bath.matches(event) {
                    clock.recordSelection(at: event.timestamp)
                }
            }
            .allowsHitTesting(!reviewing)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("Tour")
    }

    private func transport(at time: TimeInterval) -> some View {
        let duration = clock.duration
        let elapsed = clock.elapsed(at: time)
        return HStack(spacing: 10) {
            Button { clock.toggle() } label: {
                Image(systemName: clock.isPlaying ? "pause.fill" : "play.fill")
                    .foregroundStyle(navy)
                    .frame(width: 44, height: 44)
                    .background(mint, in: Circle())
            }
            .accessibilityLabel(clock.isPlaying ? "Pause" : "Play")
            TimelineSlider(clock: $clock, fraction: duration > 0 ? elapsed / duration : 0, tint: mint)
                .disabled(duration == 0)
            Text("\(elapsed, format: .number.precision(.fractionLength(2))) s")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .font(.subheadline.weight(.medium))
                .frame(minWidth: 62, alignment: .trailing)
                .accessibilityIdentifier("Elapsed")
            Button { inspectorOpen = false } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Hide controls")
        }
        .padding(.horizontal, 12)
    }

    private var paintControls: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 2) {
            Divider().gridCellUnsizedAxes(.horizontal)
            GridRow {
                Text("Home outline")
                    .padding(.trailing, 10)
                    .layoutPriority(1)
                    .gridColumnAlignment(.leading)
                choice("Auto outline", selected: casa.outline.strokeWidth == nil) {
                    casa.outline.strokeWidth = nil
                } label: { Text("Auto") }
                ForEach([1, 2.5, 4], id: \.self) { width in
                    choice("Outline \(width.formatted())", selected: casa.outline.strokeWidth == width) {
                        casa.outline.strokeWidth = width
                    } label: {
                        Capsule().frame(width: 26, height: width * 1.5)
                    }
                }
            }
            GridRow {
                Text("Window fill")
                    .padding(.trailing, 10)
                    .layoutPriority(1)
                choice("Auto fill", selected: casa.iconPane.fill == nil) {
                    casa.iconPane.fill = nil
                } label: { Text("Auto") }
                swatch("Coral", .init(1, 0.41, 0.38))
                swatch("Gold", .init(1, 0.79, 0.30))
                swatch("Lilac", .init(0.73, 0.63, 1))
            }
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
    }

    private func swatch(_ name: String, _ color: SwiftSVG.Color) -> some View {
        choice(name, selected: casa.iconPane.fill == .color(color)) {
            casa.iconPane.fill = .color(color)
        } label: {
            Circle()
                .fill(SwiftUI.Color(red: color.red, green: color.green, blue: color.blue))
                .frame(width: 21, height: 21)
        }
    }

    private func choice(_ name: String, selected: Bool, action: @escaping () -> Void,
                        @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            label()
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 34)
                .background(selected ? mint.opacity(0.14) : .clear, in: Capsule())
                .overlay { if selected { Capsule().strokeBorder(mint) } }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// Keep one set of tracking callbacks alive across TimelineView updates.
// SwiftUI's Slider can lose its editing-end callback while seeking.
private struct TimelineSlider: UIViewRepresentable {
    @Binding var clock: TourClock
    let fraction: Double
    let tint: SwiftUI.Color

    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider()
        slider.accessibilityLabel = "Timeline"
        slider.minimumTrackTintColor = UIColor(tint)
        let clock = $clock
        slider.addAction(UIAction { _ in
            clock.wrappedValue.scrubbing(true)
        }, for: .touchDown)
        slider.addAction(UIAction { action in
            guard let slider = action.sender as? UISlider else { return }
            // VoiceOver can send a value change without any touch events.
            let current = clock.wrappedValue
            let duration = current.duration
            clock.wrappedValue.seek(to: Double(slider.value) * duration)
        }, for: .valueChanged)
        slider.addAction(UIAction { _ in
            clock.wrappedValue.scrubbing(false)
        }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        return slider
    }

    func updateUIView(_ slider: UISlider, context: Context) {
        slider.isEnabled = context.environment.isEnabled
        if !slider.isTracking { slider.value = Float(fraction) }
    }
}
