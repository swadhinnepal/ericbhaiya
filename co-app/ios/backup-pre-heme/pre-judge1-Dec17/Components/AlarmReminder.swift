import SwiftUI

/// One compact line shown near the top of Results and History: a bell and the CO alarm reminder.
/// One VoiceOver element. (Wording lives in SafetyRules.alarmReminder.)
struct AlarmReminder: View {
    init() {}

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
            Image(systemName: "bell")
                .font(.gsTag)
                .foregroundStyle(Theme.caption)
                .accessibilityHidden(true)
            Text(SafetyRules.alarmReminder)
                .font(.gsTag)
                .foregroundStyle(Theme.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(SafetyRules.alarmReminder))
    }
}
