import SwiftUI

/// The frame around every screen: a dark background, the glowing three-tab bar (not on Home),
/// and the launch animation on top until it is done.
struct RootView: View {
    @EnvironmentObject var state: AppState

    /// True until the launch animation finishes (or someone taps to skip it).
    /// It is a plain piece of view state, so it can only ever delay the app by a
    /// couple of seconds - never block it.
    @State private var showIntro = true
    @Environment(\.scenePhase) private var scenePhase
    /// Reduce Motion: screens and the bar only fade, with no scaling or sliding.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // The app is built underneath the intro the whole time. When the intro fades
            // out, the Home screen is already there, warm and ready.
            appContent
                // While the intro is up, VoiceOver should not wander into the app behind it.
                .accessibilityHidden(showIntro)

            if showIntro {
                IntroView { endIntro() }
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            // Every time the app comes back, location or not: an answer whose forecast got too
            // old while the phone slept is replaced at once (never left green).
            state.appBecameActive()
            guard !showIntro, state.needsAutomaticWeather,
                  LocationAsker.shared.isAuthorized else { return }
            state.refreshWeather()
        }
        // Last safety net: if anything at all goes wrong inside the intro, this takes it away.
        .task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await MainActor.run { endIntro() }
        }
    }

    private func endIntro() {
        guard showIntro else { return }
        withAnimation(.easeOut(duration: 0.45)) { showIntro = false }
        LocationAsker.shared.askIfNeeded {
            if state.needsAutomaticWeather { state.refreshWeather() }
        }
    }

    private var appContent: some View {
        ZStack(alignment: .bottom) {
            // Only the black is laid here. Each screen draws its own TopGlow(), so it is not
            // added a second time here.
            Theme.background.ignoresSafeArea()

            Group {
                switch state.step {
                case .home: HomeView()
                case .scan: ScanView()
                case .place: PlaceGeneratorView()
                case .results: ResultsView()
                case .history: HistoryView(history: state.history)
                case .safety: SafetyView()
                }
            }
            // Home is the landing screen and has no bar, so it gets no room for one either.
            .padding(.bottom, showsBar ? Theme.Space.barClearance : 0)
            // Screens fade and settle in place, instead of blinking from one to the next.
            // With Reduce Motion on they only fade.
            .transition(reduceMotion ? AnyTransition.opacity
                                     : AnyTransition.opacity.combined(with: .scale(scale: 0.99)))

            if showsBar {
                StepBar()
                    .transition(reduceMotion ? AnyTransition.opacity
                                             : AnyTransition.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: state.step)
        .animation(.easeInOut(duration: 0.25), value: state.isScanningRoom)
    }

    /// Every screen but Home shows the three-tab bar, except while a room scan is running
    /// (a tap on another tab then would throw the rooms away).
    private var showsBar: Bool {
        state.step != .home && !(state.isScanningRoom && state.step == .scan)
    }
}

/// The three tabs of the bottom bar, as eric asked: scanning the room, the test score
/// (Results) and the test score history (History). Only this file uses it.
fileprivate enum HemeBarTab: Int, CaseIterable, Identifiable {
    case scan, results, history
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .scan: return "Scan"
        case .results: return "Results"
        case .history: return "History"
        }
    }

    var icon: String {
        switch self {
        case .scan: return "viewfinder"
        case .results: return "wind"
        case .history: return "chart.xyaxis.line"
        }
    }

    /// Is this the tab for the screen that is showing? Scan covers the whole scan -> check
    /// openings -> place the generator flow. Home and Safety select no tab.
    func isSelected(for step: Step) -> Bool {
        switch self {
        case .scan: return step == .scan || step == .place
        case .results: return step == .results
        case .history: return step == .history
        }
    }
}

/// The bar along the bottom: three tabs, Scan, Results and History. The tab you are on is
/// white and glows; the others are dim. Results is dimmer still until there is a prediction,
/// but it can always be tapped (the Results screen explains what to do).
struct StepBar: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        HStack(spacing: 0) {
            ForEach(HemeBarTab.allCases) { tab in
                tabButton(tab)
            }
        }
        .padding(.vertical, Theme.Space.sm)
        .background(barBackground)
        .padding(.horizontal, Theme.Space.md)
    }

    /// The board's bar: near-black (rgb 12,12,16 at 96 %) with a soft white light from the top
    /// middle, a 0.5 pt white 12 % border and a faint 1 pt highlight along the top edge.
    private var barBackground: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Corner.bar, style: .continuous)
        return shape
            .fill(Color(red: 12.0 / 255.0, green: 12.0 / 255.0, blue: 16.0 / 255.0).opacity(0.96))
            .overlay(
                shape.fill(EllipticalGradient(colors: [Color.white.opacity(0.07), Color.white.opacity(0.015)],
                                              center: .top,
                                              startRadiusFraction: 0,
                                              endRadiusFraction: 1.3))
            )
            .overlay(
                shape
                    .inset(by: 0.75)
                    .stroke(LinearGradient(colors: [Color.white.opacity(0.07), Color.clear],
                                           startPoint: .top, endPoint: .center),
                            lineWidth: 1)
            )
            .overlay(shape.stroke(Color.white.opacity(0.12), lineWidth: 0.5))
    }

    private func tabButton(_ tab: HemeBarTab) -> some View {
        let isCurrent = tab.isSelected(for: state.step)
        let isReady = isAvailable(tab)
        // Board: the tab you are on is white (#F2F2F6) and glows; the others are dim;
        // Results is dimmer still until there is a prediction.
        let colour: Color
        if isCurrent {
            colour = Color(red: 0.949, green: 0.949, blue: 0.965)        // #F2F2F6
        } else if isReady {
            colour = Theme.dim
        } else {
            colour = Theme.faint
        }

        return Button {
            select(tab)
        } label: {
            VStack(spacing: Theme.Space.xs) {
                Image(systemName: tab.icon)
                    .font(.system(size: 17, weight: isCurrent ? .semibold : .regular))
                    .frame(height: 20)
                Text(tab.title)
                    .font(.gsTag)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 44)                    // big enough to hit with a thumb
            .foregroundStyle(colour)
            .shadow(color: isCurrent ? Color.white.opacity(0.75) : .clear, radius: 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text("\(tab.title), tab \(tab.rawValue + 1) of \(HemeBarTab.allCases.count)"))
        .accessibilityHint(Text(hint(for: tab, current: isCurrent, ready: isReady)))
        .accessibilityAddTraits(isCurrent ? [.isSelected, .isButton] : [.isButton])
    }

    /// Tapping the tab you are already on does nothing (so tapping Scan while on Place keeps
    /// you on Place). Any other tab opens its screen; Scan always opens at the Scan screen.
    private func select(_ tab: HemeBarTab) {
        guard !tab.isSelected(for: state.step) else { return }
        Haptics.selection()
        switch tab {
        case .scan: state.step = .scan
        case .results: state.step = .results
        case .history: state.step = .history
        }
    }

    /// Is there anything to see on this tab yet? Results needs a prediction first.
    /// The button still works either way - it just looks dimmer, and the screen itself
    /// explains what to do - so you can never get stuck.
    private func isAvailable(_ tab: HemeBarTab) -> Bool {
        tab != .results || state.prediction != nil
    }

    private func hint(for tab: HemeBarTab, current: Bool, ready: Bool) -> String {
        if current { return "You are here" }
        if !ready { return "Place the generator first to see results" }
        switch tab {
        case .scan: return "Scan the room and place the generator"
        case .results: return "Go to Results"
        case .history: return "Go to your past predictions"
        }
    }
}
