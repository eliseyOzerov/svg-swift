import SwiftUI
import SwiftSVG

// All artwork shares the 402 × 874 viewport. The roof panels start above the
// front wall and end looking straight down at the rooms in Floor.svg.
struct House: View, Animatable {
    nonisolated var progress: Double
    let selected: Room?
    let openPlan: () -> Void
    let select: (Room) -> Void

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private func ease(_ start: Double, _ end: Double) -> Double {
        let t = min(1, max(0, (progress - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    private var tilt: Double { ease(1, 1.86) }
    private var lift: Double { ease(1.40, 1.98) }

    var body: some View {
        let reveal = ease(0.52, 0.88)
        let plan = ease(1.19, 1.68)
        ZStack {
            if progress > 0.34 && progress < 1.8 {
                SVG(Artwork.garden).preservingOriginalColors()
                    .offset(y: 45 * (1 - reveal) - 480 * tilt)
                    .opacity(ease(0.34, 0.85) * (1 - plan))

                SVG(Artwork.sun).preservingOriginalColors()
                    .offset(y: 145 * (1 - ease(0.55, 1)) - 420 * tilt)
                    .opacity(reveal)

                SVG(Artwork.villa).preservingOriginalColors()
                    .onSVGEvent(.click, for: "villa") { _ in openPlan() }
                    .accessibilityLabel("Casa Sol")
                    .accessibilityHint("Show floor plan")
                    .scaleEffect(x: 0.89 + 0.11 * reveal, y: (0.89 + 0.11 * reveal) * (1 - tilt))
                    .offset(y: 193 * tilt)
                    .opacity(reveal * (1 - plan))

                SVG(Artwork.plants).preservingOriginalColors()
                    .allowsHitTesting(false)
                    .offset(y: 115 * (1 - ease(0.67, 1)) + 700 * tilt)
                    .opacity(ease(0.67, 1))
            }

            if progress > 1.19 {
                FloorPlan(selected: selected, select: select)
                    .scaleEffect(x: 0.84 + 0.16 * tilt, y: 0.28 + 0.72 * tilt)
                    .offset(y: (1 - tilt) * 55)
                    .opacity(plan)
                    .allowsHitTesting(progress == 2)
            }

            if progress > 0.52 && progress < 1.98 {
                roofPanel(Artwork.west, side: -1)
                roofPanel(Artwork.east, side: 1)
            }
        }
        .frame(width: 402, height: 874)
    }

    private func roofPanel(_ document: SVGDocument, side: Double) -> some View {
        // Orthographic projection. Three transformed corners determine the
        // affine map of each 148 × 378 panel, keeping the ridge connected.
        let yaw = -0.143 * (1 - tilt)
        let pitch = 0.111 + (.pi / 2 - 0.111) * tilt
        let scale = 0.92 + 0.20 * tilt
        let depth = -187 - 175 * (1 - tilt)
        let transform = CGAffineTransform(
            a: scale * cos(yaw) * side,
            b: scale * (sin(yaw) * side * sin(pitch) + 104 / 148 * cos(pitch)),
            c: -scale * sin(yaw),
            d: scale * cos(yaw) * sin(pitch),
            tx: 201 - scale * sin(yaw) * -187 + 52 * lift,
            ty: 434 - 5 * tilt + scale * (depth * sin(pitch) - 117 * cos(pitch)) - 745 * lift
        )
        return SVG(document).preservingOriginalColors()
            .onSVGEvent(.click) { _ in openPlan() }
            .frame(width: 148, height: 378)
            .transformEffect(transform)
            .frame(width: 402, height: 874, alignment: .topLeading)
            .opacity(ease(0.58, 0.9))
    }
}

private struct FloorPlan: View {
    let selected: Room?
    let select: (Room) -> Void

    var body: some View {
        // The rectangles being recolored are the hit targets themselves.
        // Furniture in Floor.svg uses pointer-events="none".
        SVG(Artwork.plan(highlighting: selected)).preservingOriginalColors()
            .onSVGEvent(.click) { event in
                if let room = Room(rawValue: event.targetID) {
                    select(room)
                }
            }
            .accessibilityLabel("Casa Sol floor plan")
            .accessibilityActions {
                ForEach(Room.allCases, id: \.self) { room in
                    Button(room.name) { select(room) }
                }
            }
    }
}
