import SwiftUI

/// How the app stays on the cautious side, and what it is (and isn't).
/// Heme v2 layout (board frame "Safety"): a title, six short rules between hairlines,
/// then what to ALWAYS do, with the 911 line in red.
struct SafetyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                ScreenTitle(title: "Stays cautious", caption: "HOW HEME WORKS")

                VStack(spacing: 0) {
                    rule("Never closer than 20 ft",
                         "Closer than CPSC's 20 ft (6.1 m) minimum is never called Lower.",
                         "ruler")
                    rule("Never says \u{201C}safe\u{201D}",
                         "Lower predicted CO is not the same as safe.",
                         "nosign")
                    rule("Against the wall is always higher risk",
                         "Under 3 ft from the house is Higher risk, whatever the model says.",
                         "exclamationmark.triangle")
                    rule("Every answer adds a safety margin",
                         "In tests on NIST house models, no spot that reached 70 ppm was called Lower.",
                         "chart.line.uptrend.xyaxis")
                    rule("Says Can't tell when unsure",
                         "Very strong wind, or a house or weather unlike its training, gets Can't tell.",
                         "hand.raised")
                    rule("Your scan stays on your phone",
                         "Only a rounded location goes out, to the National Weather Service, for tonight's wind.",
                         "lock")
                }

                VStack(alignment: .leading, spacing: Theme.Space.sm + 2) {
                    MonoCaption("ALWAYS", color: Theme.dim)
                        .accessibilityAddTraits(.isHeader)
                    alwaysLine("Run a battery CO alarm on every floor.", colour: Theme.text)
                    alwaysLine("Never run a generator indoors, in a garage, on a porch or under a window.", colour: Theme.text)
                    alwaysLine("Point the exhaust away from the house.", colour: Theme.text)
                    alwaysLine("Feel dizzy or sick? Get to fresh air and call 911.", colour: Theme.danger)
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

    /// One rule: an icon, the rule, and one short line under it, with a hairline above.
    private func rule(_ title: String, _ body: String, _ icon: String) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(Theme.text)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.gsBody)
                    .foregroundStyle(Theme.text)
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
