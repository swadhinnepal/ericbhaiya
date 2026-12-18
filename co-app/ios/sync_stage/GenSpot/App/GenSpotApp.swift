import SwiftUI
import UIKit
import Combine
import UserNotifications

/// App entry point. Heme shows where a portable generator is less likely to push
/// carbon monoxide (CO) into your home. It never calls any spot "safe".
@main
struct GenSpotApp: App {
    @StateObject private var state = AppState()
    /// Foreground or background, for the hourly History checks.
    @Environment(\.scenePhase) private var scenePhase
    /// History's "Keep screen on while watching" toggle (off by default).
    @AppStorage(KeepScreenOn.storageKey) private var keepScreenOn = false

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
                    KeepScreenOn.apply(enabled: keepScreenOn, phase: phase)
                }
                .onChange(of: keepScreenOn) { _, on in
                    KeepScreenOn.apply(enabled: on, phase: scenePhase)
                }
                // When the watched spot changes or is cleared, alerts scheduled for the old spot go
                // (Services/RedAlertNotifier.swift). Also runs once at launch, which tidies up
                // alerts left from a spot that is no longer watched.
                .onReceive(state.$watchedSpot) { spot in
                    Task { await RedAlertNotifier.removeScheduled(except: spot) }
                }
        }
    }
}

/// "Keep screen on while watching" (History). While it is on AND Heme is in the foreground, the
/// phone doesn't auto-lock, so the hourly checks (which only run while Heme is open) keep running
/// overnight. Turned back off as soon as Heme leaves the foreground or the toggle goes off.
enum KeepScreenOn {
    /// UserDefaults / @AppStorage key. Default off.
    static let storageKey = "heme.history.keepScreenOn"
    /// The caption under the toggle.
    static let caption = "Keeps hourly checks running while Heme stays open. Plug in your phone."

    /// Pure rule (tested): stop auto-lock only while the toggle is on and Heme is active.
    static func shouldKeepAwake(enabled: Bool, phase: ScenePhase) -> Bool {
        enabled && phase == .active
    }

    @MainActor
    static func apply(enabled: Bool, phase: ScenePhase) {
        UIApplication.shared.isIdleTimerDisabled = shouldKeepAwake(enabled: enabled, phase: phase)
    }
}
