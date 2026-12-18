import SwiftUI

/// A bell and the CO alarm reminder shared by the app screens.
/// One VoiceOver element. (Wording lives in SafetyRules.alarmReminder.)
struct AlarmReminder: View {
    init() {}

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
            Image(systemName: "bell")
                .font(.gsTag)
                .foregroundStyle(Theme.text)
                .accessibilityHidden(true)
            Text(SafetyRules.alarmReminder)
                .font(.gsTag)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(SafetyRules.alarmReminder))
    }
}

/// Reserve space outside scrolling content so the reminder stays legible.
extension View {
    func alarmInset(_ edge: VerticalEdge = .bottom, background color: Color = Theme.background) -> some View {
        safeAreaInset(edge: edge, spacing: 0) {
            AlarmReminder()
                .padding(.horizontal, Theme.Space.xl)
                .padding(.vertical, Theme.Space.sm)
                .background(color)
        }
    }
}
