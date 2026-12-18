import SwiftUI

struct HomeView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.scenePhase) private var scenePhase
    /// The hero scene is only drawn while it is really on screen (it stops when you scroll past).
    @State private var heroVisible = true
    @State private var onScreen = true

    /// The name we give the scroll view, so the hero can tell how far it has scrolled.
    private let scrollSpace = "homeScroll"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                hero

                GlowCard {
                    VStack(alignment: .leading, spacing: Theme.Space.sm) {
                        Text("Nearly 100 people in the U.S. die each year from portable generator CO, often with the generator outside but too close.")
                            .fixedSize(horizontal: false, vertical: true)
                        Text("GenSpot scans your house, lets you place the generator, and predicts which rooms would get the most CO tonight.")
                            .foregroundStyle(Theme.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.gsBody)
                }

                VStack(alignment: .leading, spacing: Theme.Space.md) {
                    SectionLabel("HOW IT WORKS")
                    stepRow(1, "Scan your house with LiDAR, indoors or outdoors", "viewfinder")
                    stepRow(2, "Place the generator in the yard, in 3D", "mappin.and.ellipse")
                    stepRow(3, "See where CO would flow", "wind")
                }

                VStack(spacing: Theme.Space.md) {
                    GlowButton(title: "Start", systemImage: "arrow.right",
                               hint: "Opens the scan screen, where you choose an indoor or outdoor scan") {
                        Haptics.tap()
                        state.step = .scan
                    }

                    // The shortcut is only offered while nothing has been scanned, so it can
                    // never throw away a scan someone has already made.
                    if state.usingDemoHouse {
                        secondaryButton("Or try it on the demo house",
                                        hint: "Skips the scan and opens the Place screen with a built-in example house") {
                            useDemoHouse()
                        }
                    } else {
                        secondaryButton("Go to your scanned house",
                                        hint: "Opens the Place screen with the house you scanned") {
                            Haptics.tap()
                            state.step = .place
                        }
                    }
                }

                GlowCard {
                    VStack(alignment: .leading, spacing: Theme.Space.sm) {
                        Label("Keep a generator at least 20 ft (6.1 m) from the house, with the exhaust pointed away. That is the CPSC minimum distance.",
                              systemImage: "ruler")
                            .fixedSize(horizontal: false, vertical: true)
                        Text("GenSpot never tells you a spot is risk-free. It always tells you to run a CO alarm.")
                            .foregroundStyle(Theme.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.gsCaption)
                }
            }
            .padding(Theme.Space.xl)
        }
        .coordinateSpace(.named(scrollSpace))
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
    }

    // MARK: the glowing house at the top

    private var hero: some View {
        ZStack(alignment: .bottom) {
            HouseHero3D(isActive: heroVisible && onScreen && scenePhase == .active)
                .frame(height: 260)
                .background(
                    GeometryReader { geo in
                        // has the hero scrolled off the top of the scroll view?
                        let visible = geo.frame(in: .named(scrollSpace)).maxY > 30
                        Color.clear
                            .onChange(of: visible) { _, now in heroVisible = now }
                    }
                )
            // The name sits on a dark fade at the foot of the scene, so it never fights the
            // glowing house for attention and always reads cleanly.
            LinearGradient(colors: [Theme.background.opacity(0), Theme.background.opacity(0.85), Theme.background],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 110)
                .allowsHitTesting(false)
            VStack(spacing: Theme.Space.xs) {
                Text("GenSpot")
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .shadow(color: Theme.ember.opacity(0.8), radius: 12)
                Text("WHERE YOUR GENERATOR'S CO GOES")
                    .font(.gsTag)
                    .tracking(1.5)
                    .foregroundStyle(Theme.text.opacity(0.75))
                    .multilineTextAlignment(.center)
            }
            .padding(.bottom, Theme.Space.xs)
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity)
        // One thing for VoiceOver instead of a spinning picture it cannot describe.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("GenSpot. Where your generator's carbon monoxide goes. A slowly turning 3D house with the generator in the yard."))
    }

    /// The quieter button under the main one. Still 44pt tall, so it is easy to hit.
    private func secondaryButton(_ title: String, hint: String,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.gsBody)
                .foregroundStyle(Theme.ice)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint(Text(hint))
    }

    private func stepRow(_ n: Int, _ text: String, _ icon: String) -> some View {
        HStack(spacing: Theme.Space.md) {
            Text("\(n)")
                .font(.gsMono)
                .foregroundStyle(Theme.ember)
                .frame(width: 26, height: 26)
                .overlay(Circle().stroke(Theme.ember.opacity(0.6), lineWidth: 1))
            Image(systemName: icon)
                .foregroundStyle(Theme.ice)
                .frame(width: 22)
            Text(text)
                .font(.gsBody)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Step \(n). \(text)"))
    }

    /// Jump straight to placing the generator on the built-in example house. Handy for a
    /// quick look (and for the demo video) without scanning anything first.
    private func useDemoHouse() {
        Haptics.tap()
        state.house = .demo
        state.usingDemoHouse = true
        state.step = .place
    }
}

/// The small glowing 3D house on the Home screen: the house, a generator in the yard and a
/// few streamlines, turning slowly by itself. It is the same scene as the Results screen, with
/// the cheapest settings: about 60 streamlines, no CO picture on the ground, no labels, 30 fps.
private struct HouseHero3D: View {
    @EnvironmentObject var state: AppState
    var isActive = true

    var body: some View {
        HouseScene3D(inputs: state.airflowInputs, options: options)
            .allowsHitTesting(false)
    }

    private var options: HouseSceneOptions {
        var o = HouseSceneOptions()
        o.quality = .hero
        o.showCOField = false          // the costly part: skip it here
        o.showZone = false
        o.showLabels = false
        o.showWindArrow = false
        o.showGhost = false
        o.showDistance = false
        o.showRings = true             // the 20 ft rings stay visible
        o.camera = .slowTurntable
        o.isActive = isActive
        return o
    }
}
