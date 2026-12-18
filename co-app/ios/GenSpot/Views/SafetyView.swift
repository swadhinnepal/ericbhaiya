import SwiftUI

/// How the app stays on the cautious side, and what it is (and isn't).
/// Heme v2 layout (board frame "Safety"): a title, the three answers (red / yellow / green) and
/// two short rules between hairlines, then what to ALWAYS do, with the 911 line in red.
struct SafetyView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    /// "Delete all my data" was tapped: asks once before deleting.
    @State private var confirmDelete = false
    /// "How Heme's AI works" is open (a sheet).
    @State private var showHowItWorks = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                // Opened from History, this page is a screen with no tab and no Back: give it one.
                if state.step == .safety {
                    QuietLink(title: "Back to History",
                              hint: "Goes back to your saved predictions") {
                        state.step = .history
                    }
                    .padding(.leading, -Theme.Space.md)    // line the text up with the column
                    .padding(.bottom, -Theme.Space.lg)
                }

                ScreenTitle(title: "Stays cautious", caption: "WHAT THE THREE ANSWERS MEAN")

                VStack(spacing: 0) {
                    answerRow(.higher,
                              "A room's predicted CO reaches 3 ppm, or the generator is under 3 ft from the house. Heme's cautious line is 9 ppm (set from EPA's 8-hour outdoor air standard); red starts at a third of it because the estimate can be several times too low.")
                    // The Warning row and the "Lower risk is rare" line live in HemeFacts (each with its
                    // source), so the Linux tests can check them (F2-H, Dec 18).
                    answerRow(.cantTell, HemeFacts.cautionWarningRow)
                    answerRow(.lower,
                              "Only for your scanned home, at 20 ft or more from it, with every opening confirmed, the live forecast and a wide margin from testing. Assumes windows and doors stay as marked. Dangerous CO is still possible. \(HemeFacts.cautionLowerRare)")
                    // The test facts are in HemeFacts (each with its source file); the long list of
                    // numbers moved to "How Heme's AI works". Simulated NIST CONTAM runs, not real
                    // measurements. Audit F1-I (Dec 18): "None of the spots at 70 ppm or more got
                    // Lower risk" stays true with the wind-shadow check (WindShadowGate only turns
                    // Lower risk into Warning; model/validation/wind_shadow/results.json, every
                    // "rule+check" table: >=70 ppm GREEN 0). The 3 ppm, 3 ft, 9 ppm and 20 ft in
                    // the rows above are rule settings, not test rates, and the check changes none.
                    rule("Tested on simulated houses",
                         HemeFacts.cautionPageTestsRule,
                         "chart.line.uptrend.xyaxis")
                    howItWorksLink
                    rule("Generator size",
                         "From CPSC test data, Heme assumes about 1 kg/h of CO for a small generator, 1.5 for a medium one and 3 for a large one or Not sure (less for verified UL 2201 catalog models). Propane and inverter models get the same rate. Typical figures, not a measurement of yours.",
                         "bolt")
                    rule("Phone alerts",
                         RedAlertNotifier.limitsText,
                         "bell.badge")
                    rule("Your data stays on your phone",
                         "\(SafetyView.privacyLine) Only your location, rounded to about 1 km, goes out, to the National Weather Service, for the wind forecast.",
                         "lock")
                }

                // What the estimate can't tell you: a few one-line limits (SafetyView.limitLines).
                VStack(alignment: .leading, spacing: Theme.Space.sm + 2) {
                    MonoCaption("WHAT HEME CAN'T KNOW", color: Theme.dim)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(SafetyView.limitLines, id: \.self) { line in
                        alwaysLine(line, colour: Theme.text)
                    }
                }
                .padding(.top, Theme.Space.xs)

                // Deletes the scan, History, the watched spot, alerts and saved settings
                // (AppState.deleteAllData), after one confirmation.
                QuietLink(title: "Delete all my data", color: Theme.amber,
                          hint: "Deletes your scan, History and saved settings from this phone, after you confirm") {
                    confirmDelete = true
                }
                .padding(.leading, -Theme.Space.md)    // line the text up with the column
                .padding(.top, -Theme.Space.md)
                .confirmationDialog("Delete all your Heme data?", isPresented: $confirmDelete,
                                    titleVisibility: .visible) {
                    Button("Delete all my data", role: .destructive) {
                        state.deleteAllData()
                        dismiss()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Your scan, History, watched spot, alerts and generator choice are removed from this phone. This can't be undone.")
                }

                VStack(alignment: .leading, spacing: Theme.Space.sm + 2) {
                    MonoCaption("ALWAYS", color: Theme.dim)
                        .accessibilityAddTraits(.isHeader)
                    alwaysLine("Use working CO alarms on every level and outside sleeping areas.", colour: Theme.text)
                    alwaysLine("Never run a generator indoors, in a garage, on a porch or under a window.", colour: Theme.text)
                    alwaysLine("Point the exhaust away from the house.", colour: Theme.text)
                    alwaysLine("Keep it 20 ft from neighbors' windows, doors and vents too.", colour: Theme.text)
                    alwaysLine("CO alarm sounds, or anyone feels dizzy or sick? Get everyone outside into fresh air right away, then call 911.", colour: Theme.danger)
                }
                .padding(.top, Theme.Space.xs)

                Text("Room scanning by Apple RoomPlan. Airflow physics from NIST CONTAM.")
                    .font(.gsFootnote)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Theme.Space.xl)
            .padding(.vertical, Theme.Space.xl)
        }
        // The CO alarm reminder pinned under the scrolling text, so it never scrolls away (Mac merge).
        .alarmInset()
        .background(alignment: .top) {
            TopGlow().ignoresSafeArea()
        }
        .sheet(isPresented: $showHowItWorks) {
            HowItWorksView()
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.background)
                .preferredColorScheme(.dark)
        }
    }

    /// The quiet link under the test rule that opens "How Heme's AI works".
    private var howItWorksLink: some View {
        HStack {
            QuietLink(title: "How Heme's AI works",
                      hint: "Opens how the answer is made, what the tests showed and the sources") {
                showHowItWorks = true
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, -Theme.Space.md)    // line the text up with the column
    }

    /// Plain one-line limits of the estimate. Every number is from a file:
    /// - 12 plans, about 7 designs: 6 development houses, about 4 independent designs
    ///   (docs/HOW_IT_WORKS.md "Honest limitations" 6) + the 6 frozen NIST townhouse plans, 3 design
    ///   families (model/validation/frozen_house/RESULTS.md, "Limits" 3). No generator was ever run
    ///   (same file, limit 2: truth is a simulation).
    /// - Worst room per spot, never-seen houses, 1 kg/h: median error factor x2.31, 9 in 10 within
    ///   x17.1 (model/validation/frozen_house/RESULTS.md section 4), so "typically 2.3x, 1 in 10 over 17x".
    /// - Red at 3 ppm = k 3 (see the High risk row above).
    /// - Audit F1-I (Dec 18): none of these is a green or miss rate. The error factors describe the
    ///   model's estimate, which the wind-shadow check (Services/WindShadowGate.swift) doesn't change.
    nonisolated static let limitLines: [String] = [
        "An estimate from a simulation, not a CO reading.",
        "Tested only on simulated NIST house plans (12 plans, about 7 designs), never with a running generator.",
        "On houses it never saw, the worst room was typically off by 2.3×, and 1 in 10 by more than 17×. That is why red starts at 3 ppm.",
        "Wind gusts, open doors, garages and neighbors' homes can change it.",
        "Only a CO alarm measures real CO."
    ]

    /// The privacy line (judge review, Dec 17).
    nonisolated static let privacyLine = "Your scan and history stay on this phone, protected by its passcode. Delete them anytime."

    /// One of the three answers: its symbol and word in its colour, and what it means.
    private func answerRow(_ level: RiskLevel, _ body: String) -> some View {
        rule(level.label, body, Theme.symbol(for: level), colour: Theme.color(for: level))
    }

    /// One rule: an icon, the rule, and one short line under it, with a hairline above.
    private func rule(_ title: String, _ body: String, _ icon: String,
                      colour: Color = Theme.text) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(colour)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.gsBody)
                    .foregroundStyle(colour)
                    .fixedSize(horizontal: false, vertical: true)
                Text(body)
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Theme.Space.md)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .overlay(alignment: .top) { Hairline() }
        // VoiceOver reads the rule as one item: the title, then what it means.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(title). \(body)"))
    }

    private func alwaysLine(_ text: String, colour: Color) -> some View {
        Text(text)
            .font(.system(.subheadline))
            .foregroundStyle(colour)
            .fixedSize(horizontal: false, vertical: true)
    }
}
