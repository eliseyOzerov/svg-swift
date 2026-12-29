import SwiftUI
import SwiftSVG

private let mint = SwiftUI.Color(red: 0.32, green: 0.89, blue: 0.83)
private let night = SwiftUI.Color(red: 0.045, green: 0.095, blue: 0.16)

@main
struct CasaSolApp: App {
    var body: some Scene {
        WindowGroup { Tour() }
    }
}

private struct Tour: View {
    private enum Stage: Double { case map = 0, villa = 1, plan = 2 }

    @State private var stage = Stage.map
    @State private var selected: Room?
    @State private var moving = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / 402, proxy.size.height / 874)
            ZStack {
                night
                ZStack {
                    if stage == .map {
                        MapCard()
                            .transition(.opacity.animation(.easeIn(duration: 0.7)))
                    }

                    House(progress: stage.rawValue, selected: selected, openPlan: {
                        if stage == .villa { go(to: .plan) }
                    }, select: { selected = $0 })

                    if stage == .map {
                        tabs.transition(.opacity.animation(.easeOut(duration: 0.6)))
                    }

                    if stage != .plan {
                        HomeIcon(progress: stage.rawValue) { go(to: .villa) }
                    }

                    if !moving && stage != .map {
                        controls.transition(.opacity)
                    }
                }
                .frame(width: 402, height: 874)
                .scaleEffect(scale)
                .allowsHitTesting(!moving)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }

    private func go(to destination: Stage) {
        guard !moving, stage != destination else { return }
        selected = nil
        if reduceMotion || destination == .map {
            stage = destination
            return
        }

        moving = true
        let duration = destination == .villa ? 3.8 : 2.8
        withAnimation(.linear(duration: duration), completionCriteria: .logicallyComplete) {
            stage = destination
        } completion: {
            withAnimation(.easeOut(duration: 0.24)) { moving = false }
        }
    }

    private var tabs: some View {
        HStack {
            Label("Map", systemImage: "map.fill")
                .foregroundStyle(mint)
                .frame(width: 98)
            Spacer()
            Button { go(to: .plan) } label: {
                Label("Rooms", systemImage: "square.split.2x2")
                    .frame(width: 98, height: 50)
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .frame(width: 356, height: 76)
        .background(.white.opacity(0.08), in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.15)))
        .offset(y: 354)
    }

    @ViewBuilder private var controls: some View {
        if stage == .villa {
            SwiftUI.Text("Tap the house to explore")
                .font(.headline)
                .padding(.horizontal, 24)
                .frame(height: 52)
                .background(night.opacity(0.87), in: Capsule())
                .offset(y: 304)
                .allowsHitTesting(false)
        } else {
            VStack(spacing: 10) {
                SwiftUI.Text("FLOOR PLAN").font(.caption.bold()).tracking(2).foregroundStyle(mint)
                SwiftUI.Text("Casa Sol").font(.largeTitle.bold())
            }
            .offset(y: -278)

            HStack {
                SwiftUI.Text(selected?.name ?? "Tap a room")
                    .font(.title2.bold())
                Spacer()
                if let selected {
                    SwiftUI.Text(selected.area).font(.headline).foregroundStyle(mint)
                } else {
                    Image(systemName: "hand.tap").font(.title2).foregroundStyle(mint)
                }
            }
            .padding(.horizontal, 22)
            .frame(width: 330, height: 80)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 22))
            .offset(y: 267)

            SwiftUI.Text("Built with SwiftSVG")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .offset(y: 360)
        }

        Button { go(to: .map) } label: {
            Image(systemName: "arrow.counterclockwise")
                .font(.headline)
                .frame(width: 44, height: 44)
                .background(night.opacity(0.75), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.28)))
        }
        .foregroundStyle(.white)
        .accessibilityLabel("Restart tour")
        .offset(x: -148, y: -338)
    }
}

private struct HomeIcon: View, Animatable {
    nonisolated var progress: Double
    let open: () -> Void

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let press = min(1, progress * 10)
        let t = min(1, max(0, (progress - 0.13) / 0.51))
        let growth = t * t * (3 - 2 * t)
        let size = 64 * (1 - 0.12 * sin(.pi * press) + 7.6 * growth)

        SVG(Artwork.icon(press: press, growth: growth)).preservingOriginalColors()
            .onSVGEvent(.click, for: "home") { _ in open() }
            .frame(width: size, height: size)
            .accessibilityLabel("Home")
            .accessibilityAction { open() }
            .opacity(1 - min(1, max(0, (progress - 0.52) * 5)))
            .offset(x: 20 * growth, y: 354 * (1 - growth))
    }
}

private struct MapCard: View {
    var body: some View {
        ZStack {
            SVG(Artwork.coast).preservingOriginalColors()
            LinearGradient(colors: [.clear, night], startPoint: .center, endPoint: .bottom)
            VStack(spacing: 6) {
                SwiftUI.Text("SANTA BARBARA").font(.caption.bold()).tracking(2).foregroundStyle(mint)
                SwiftUI.Text("California").font(.largeTitle.bold())
            }
            .offset(y: -300)

            VStack(spacing: -3) {
                SwiftUI.Text("Casa Sol").font(.headline)
                    .padding(.horizontal, 18)
                    .frame(height: 40)
                    .foregroundStyle(night)
                    .background(mint, in: Capsule())
                Image(systemName: "arrowtriangle.down.fill").font(.caption)
            }
            .foregroundStyle(mint)
            .offset(x: -6, y: -53)

            VStack(spacing: 12) {
                SVG(Artwork.garden).preservingOriginalColors()
                    .frame(width: 336, height: 730)
                    .offset(y: 135)
                    .frame(width: 336, height: 102)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                SwiftUI.Text("Casa Sol").font(.title2.bold())
                SwiftUI.Text("1 bedroom   ·   1 bath   ·   67.2 m²")
                    .foregroundStyle(.secondary).font(.subheadline)
                SwiftUI.Text("Tap Home to open the tour")
                    .font(.subheadline.weight(.medium)).foregroundStyle(mint)
            }
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 20)
            .background(night, in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(.white.opacity(0.15)))
            .offset(y: 167)
        }
    }
}
