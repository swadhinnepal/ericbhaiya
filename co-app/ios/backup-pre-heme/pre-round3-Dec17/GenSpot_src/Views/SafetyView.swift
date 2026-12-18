import SwiftUI

/// How the app stays on the cautious side, and what it is (and isn't).
/// Heme v2 layout (board frame "Safety"): a title, the three answers (red / yellow / green) and
/// two short rules between hairlines, then what to ALWAYS do, with the 911 line in red.
struct SafetyView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    /// "Delete all my data" was tapped: asks once before deleting.
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                ScreenTitle(title: "Stays cautious", caption: "HOW HEME WORKS")

                VStack(spacing: 0) {
                    answerRow(.higher,
                              "A room's predicted CO reaches 9 ppm (Heme's cautious line, set from EPA's 8-hour outdoor air standard), or the generator is under 3 ft from the house.")
                    answerRow(.cantTell,
                              "Under 9 ppm predicted, but CO could still reach dangerous levels, so Heme shows no ppm number. Move it farther from the house, exhaust pointed away from doors and windows. Under 20 ft, move it to at least 20 ft. If no spot shows Lower risk, don't run it here. Keep a CO alarm on.")
                    answerRow(.lower,
                              "Only for your scanned home, at 20 ft or more from it, with every opening confirmed, the live forecast and a wide margin from testing. Assumes windows and doors stay as marked. Dangerous CO is still possible.")
                    // Held-out test facts (model/validation/round3_v4). Simulated NIST CONTAM runs,
                    // not real measurements.
                    // Size rates: model/validation/round3_v4/size_rates.md (3 kg/h: 95.8% of truly >= 70 ppm
                    // spots red, 4.2% yellow, 0 green).
                    rule("Tested on houses it never saw",
                         "Tested on 6 NIST house plans from about 4 house designs, simulated, not real measurements. At 1 kg/h, 7 of 19,625 Lower calls still reached 9 ppm or more (none reached 70). At 3 kg/h (Not sure), 95.8% of spots truly at 70 ppm or more were High risk, 4.2% Warning, none Lower. A frozen test on 6 NIST townhouse designs it never saw (1 kg/h): none of 8,573 spots at 70 ppm or more got Lower risk, and 2 of 20,736 at 9 ppm or more did. In the test, the 2 houses unlike any training house (a basement, 15 rooms) never got Lower risk, so Heme now shows Warning for homes like them.",
                         "chart.line.uptrend.xyaxis")
                    rule("Generator size",
                         "From CPSC test data, Heme assumes about 1 kg/h of CO for a small generator, 1.5 for a medium one and 3 for a large one or Not sure (less if UL 2201 certified). Typical figures, not a measurement of yours.",
                         "bolt")
                    rule("Phone alerts",
                         RedAlertNotifier.limitsText,
                         "bell.badge")
                    rule("Your data stays on your phone",
                         "\(SafetyView.privacyLine) Only your location, rounded to about 1 km, goes out, to the National Weather Service, for the wind forecast.",
                         "lock")
                }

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
        .background(alignment: .top) {
            TopGlow().ignoresSafeArea()
        }
    }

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
