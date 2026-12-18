import SwiftUI

/// The frame around every screen: a dark background, a glowing bottom bar, and the
/// launch animation on top until it is done.
struct RootView: View {
    @EnvironmentObject var state: AppState

    /// True until the launch animation finishes (or someone taps to skip it).
    /// It is a plain piece of view state, so it can only ever delay the app by a
    /// couple of seconds - never block it.
    @State private var showIntro = true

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
        // Last safety net: if anything at all goes wrong inside the intro, this takes it away.
        .task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await MainActor.run { endIntro() }
        }
    }

    private func endIntro() {
        guard showIntro else { return }
        withAnimation(.easeOut(duration: 0.45)) { showIntro = false }
    }

    private var appContent: some View {
        ZStack(alignment: .bottom) {
            Theme.background.ignoresSafeArea()

            Group {
                switch state.step {
                case .home: HomeView()
                case .scan: ScanView()
                case .place: PlaceGeneratorView()
                case .results: ResultsView()
                case .safety: SafetyView()
                }
            }
            .padding(.bottom, Theme.Space.barClearance)
            // Screens fade and settle in place, instead of blinking from one to the next.
            .transition(.opacity.combined(with: .scale(scale: 0.99)))

            StepBar()
        }
        .animation(.easeInOut(duration: 0.25), value: state.step)
    }
}

/// The bar along the bottom. It is both the menu and the progress bar: steps you have
/// been through are ticked, the one you are on glows, and the ones ahead are dim.
struct StepBar: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: Theme.Space.sm) {
            ProgressLine(fraction: progress, color: Theme.ember)
                .padding(.horizontal, Theme.Space.lg)

            HStack(spacing: 0) {
                ForEach(Step.allCases) { step in
                    stepButton(step)
                }
            }
        }
        .padding(.vertical, Theme.Space.sm)
        .background(
            RoundedRectangle(cornerRadius: Theme.Corner.bar)
                .fill(Theme.panel.opacity(0.95))
                .overlay(RoundedRectangle(cornerRadius: Theme.Corner.bar)
                    .stroke(Theme.hairline, lineWidth: 0.5))
        )
        .padding(.horizontal, Theme.Space.md)
    }

    /// How far along the five steps we are, 0 ... 1.
    private var progress: Double {
        let last = max(1, Step.allCases.count - 1)
        return Double(state.step.rawValue) / Double(last)
    }

    private func stepButton(_ step: Step) -> some View {
        let isCurrent = state.step == step
        let isDone = step.rawValue < state.step.rawValue
        let isReady = isAvailable(step)
        let colour: Color = isCurrent ? Theme.ember : (isDone ? Theme.ice : (isReady ? Theme.dim : Theme.faint))

        return Button {
            Haptics.selection()
            state.step = step
        } label: {
            VStack(spacing: Theme.Space.xs) {
                Image(systemName: isDone && !isCurrent ? "checkmark" : step.icon)
                    .font(.system(size: 17, weight: isCurrent ? .semibold : .regular))
                    .frame(height: 20)
                Text(step.title)
                    .font(.gsTag)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 44)                    // big enough to hit with a thumb
            .foregroundStyle(colour)
            .shadow(color: isCurrent ? Theme.ember.opacity(0.8) : .clear, radius: 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text("\(step.title), step \(step.rawValue + 1) of \(Step.allCases.count)"))
        .accessibilityHint(Text(hint(for: step, ready: isReady)))
        .accessibilityAddTraits(isCurrent ? [.isSelected, .isButton] : [.isButton])
    }

    /// Is there anything to see on this step yet? Results needs a generator placed first.
    /// The button still works either way - it just looks dimmer, and the screen itself
    /// explains what to do - so you can never get stuck.
    private func isAvailable(_ step: Step) -> Bool {
        step != .results || state.prediction != nil
    }

    private func hint(for step: Step, ready: Bool) -> String {
        if state.step == step { return "You are here" }
        if !ready { return "Place the generator first to see results" }
        return "Go to \(step.title)"
    }
}
