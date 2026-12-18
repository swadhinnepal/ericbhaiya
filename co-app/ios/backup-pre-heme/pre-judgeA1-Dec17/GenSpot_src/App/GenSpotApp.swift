import SwiftUI
import UserNotifications

/// App entry point. Heme shows where a portable generator is less likely to push
/// carbon monoxide (CO) into your home. It never calls any spot "safe".
@main
struct GenSpotApp: App {
    @StateObject private var state = AppState()
    /// Foreground or background, for the hourly History checks.
    @Environment(\.scenePhase) private var scenePhase

    init() {
        HemeFonts.register()   // bundled Outfit TTFs (Resources/Fonts)
        // High risk alerts show as a banner even while Heme is open (Services/RedAlertNotifier.swift).
        // This asks for no permission: that happens once, after the user's own spot is first checked.
        UNUserNotificationCenter.current().delegate = RedAlertPresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
                .preferredColorScheme(.dark)
                .tint(Theme.ember)
                // Hourly checks run only while the app is open: catch up on missed hours when it
                // comes to the front, then once at the top of each hour. Nothing runs in the background.
                .onChange(of: scenePhase, initial: true) { _, phase in
                    switch phase {
                    case .active:
                        state.runHourlyCheck()
                        state.startHourlyTimer()
                    case .background:
                        state.stopHourlyTimer()
                    default:
                        break
                    }
                }
        }
    }
}
