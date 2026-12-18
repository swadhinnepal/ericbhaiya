import SwiftUI

/// How the app stays on the cautious side, and what it is (and isn't).
struct SafetyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                Text("How GenSpot stays cautious")
                    .font(.gsTitle)
                    .accessibilityAddTraits(.isHeader)

                rule("Never closer than 20 ft", "No spot closer than CPSC's 20 ft rule is ever shown as lower CO, whatever the model says. The app can only add caution.", "ruler")
                rule("Never says \"safe\"", "Only three answers: Higher risk, Can't tell, Lower predicted CO.", "nosign")
                rule("Against the wall is always higher risk", "A generator less than 3 ft from the house is Higher risk by rule, whatever the model says.", "exclamationmark.triangle")
                rule("Cautious estimate", "Every answer adds a safety margin. In testing on NIST house models, no spot that really reached 70 ppm was ever called lower.", "chart.line.uptrend.xyaxis")
                rule("Says Can't tell outside its training", "Very strong wind, or a house or weather unlike anything the model learned from, gets Can't tell instead of a guessed Lower.", "hand.raised")
                rule("Your scan stays on your phone", "The model runs on the iPhone, and your scan is never uploaded. The only thing the app sends out is a rounded location, to the National Weather Service, to look up tonight's wind.", "lock")

                GlowCard {
                    VStack(alignment: .leading, spacing: Theme.Space.sm) {
                        Text("Always").font(.gsHeadline)
                        ForEach(SafetyRules.alwaysSay, id: \.self) { line in
                            Label(line, systemImage: "checkmark.shield")
                                .font(.gsBody)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Label("If anyone feels dizzy, sick or sleepy, get everyone into fresh air and call 911.",
                              systemImage: "cross.case")
                            .font(.gsBody)
                            .foregroundStyle(Theme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Text("Credits: room scanning by Apple RoomPlan. Airflow physics from NIST CONTAM and NIST house models.")
                    .font(.gsCaption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Theme.Space.xl)
        }
    }

    private func rule(_ title: String, _ body: String, _ icon: String) -> some View {
        GlowCard {
            HStack(alignment: .top, spacing: Theme.Space.md) {
                Image(systemName: icon)
                    .foregroundStyle(Theme.lowCO)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(title).font(.gsHeadline)
                    Text(body)
                        .font(.gsBody)
                        .foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        // VoiceOver reads the rule as one item: the title, then what it means.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(title). \(body)"))
    }
}
