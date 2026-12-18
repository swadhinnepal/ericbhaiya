// LINUX SHIM (not app code): stand-ins for the few UI names that extracted pure blocks mention
// (HouseDistanceCue.color). Never used by the tests.
struct Color { static let clear = Color() }
enum Theme {
    static let danger = Color(), warning = Color(), ice = Color(), ember = Color(), lowCO = Color()
}
enum ScenePhase: Equatable, Hashable { case background, inactive, active }
final class UIApplication { @MainActor static let shared = UIApplication(); var isIdleTimerDisabled = false }
