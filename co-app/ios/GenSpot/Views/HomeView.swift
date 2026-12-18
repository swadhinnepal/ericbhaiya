import SwiftUI

/// Home (the board's "Home" frame): ONE screen. The ring logo at the top, the fixed 3D glass
/// tower with white airflow flowing round and through it, one sentence, a small mono line and
/// a glowing "Start".
///
/// eric took the rest off Home on purpose: the demo house is still offered on the Scan screen,
/// your scanned house is one tap away on the Place step, and the safety rules live on the
/// Safety step, so nothing is lost.
///
/// It fits a tall phone without scrolling. If it does not fit (a small phone, or big Dynamic
/// Type), the same layout scrolls instead, with the tower at its smallest.
struct HomeView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.scenePhase) private var scenePhase
    /// The tower only animates while Home is really on screen and the app is in front.
    @State private var onScreen = true
    /// "How Heme's AI works" is open (a sheet).
    @State private var showHowItWorks = false

    /// The tower never gets smaller than this, so it always reads as a building.
    private let minTowerHeight: CGFloat = 240

    var body: some View {
        ZStack(alignment: .top) {
            // Home draws its own top glow, like the other screens do (RootView only lays the black).
            TopGlow()
                .ignoresSafeArea()

            // The first layout that fits wins: the whole screen with no scrolling, or else
            // the same layout in a scroll view.
            ViewThatFits(in: .vertical) {
                content
                ScrollView {
                    content
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .sheet(isPresented: $showHowItWorks) {
            HowItWorksView()
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.background)
                .preferredColorScheme(.dark)
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            HemeLogo(width: 170)
                .padding(.top, 10)
                .zIndex(1)

            // The tower fills whatever room is left. It reaches a little up behind the logo and
            // well down behind the words (it fades to black there), like on the board.
            Color.clear
                .frame(maxWidth: .infinity, minHeight: minTowerHeight, idealHeight: minTowerHeight, maxHeight: .infinity)
                .overlay(
                    HemeTowerView(isActive: onScreen && scenePhase == .active)
                        .padding(.top, -14)
                        .padding(.bottom, -104)
                        .padding(.horizontal, -Theme.Space.xl)
                )

            VStack(spacing: 0) {
                Text("See where your generator's CO\nwould go, before you run it.")
                    .font(.gsLead)
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .shadow(color: Color.white.opacity(0.25), radius: 7)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 6)

                MonoCaption("SCAN · PLACE · PREDICT")
                    .multilineTextAlignment(.center)
                    .padding(.bottom, Theme.Space.md)

                GlowButton(title: "Start",
                           hint: "Opens the scan screen, where you choose an indoor or outdoor scan") {
                    Haptics.tap()
                    state.step = .scan
                }

                // Two quiet links on one line (they stack only if they don't fit), so Home still
                // fits one screen.
                HemeLinkRow {
                    QuietLink(title: "How Heme's AI works",
                              hint: "Opens how the answer is made, what the tests showed and the sources") {
                        Haptics.tap()
                        showHowItWorks = true
                    }
                    if !state.history.records.isEmpty {
                        QuietLink(title: "History",
                                  hint: "Opens your saved predictions") {
                            Haptics.tap()
                            state.step = .history
                        }
                    }
                }

                AlarmReminder()
                    .padding(.top, Theme.Space.md)
            }
            .frame(maxWidth: .infinity)
            .zIndex(1)
        }
        .padding(.horizontal, Theme.Space.xl)
        .padding(.bottom, Theme.Space.xs)
    }
}
