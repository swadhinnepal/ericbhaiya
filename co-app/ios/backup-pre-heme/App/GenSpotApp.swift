import SwiftUI

/// App entry point. Heme shows where a portable generator is less likely to push
/// carbon monoxide (CO) into your home. It never calls any spot "safe".
@main
struct GenSpotApp: App {
    @StateObject private var state = AppState()

    init() {
        HemeFonts.register()   // bundled Outfit TTFs (Resources/Fonts)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
                .preferredColorScheme(.dark)
                .tint(Theme.ember)
        }
    }
}
