import Foundation

/// The wind-shadow check. Caution only: it can turn "Lower risk" into "Warning" and nothing else.
/// Red, the 9 ppm line, the margins and the model are not touched.
///
/// Why: in the simulations, the few spots Heme's rule called Lower risk at 9 ppm or more
/// (10 to 24 ppm; 5 distinct spots, none at 70 ppm) all had the generator downwind of the whole
/// house with a window or door open. The house's wind shadow carries the exhaust back to the
/// open windows, and the model's estimate was about 100 to 200 times too low there.
///
/// Evidence and limits (model/validation/wind_shadow/PREREGISTRATION.md, RESULTS.md, results.json):
/// the check was designed AFTER those misses were known (post-hoc) and pre-registered before it
/// was run on the never-seen townhouses. There it removed every Lower risk call at 9 ppm or more
/// (2 spots at 1 kg/h, 1 at 0.45 kg/h) and kept 1,864 of the 4,057 truly-low Lower risk spots at
/// 3 kg/h. Simulation only. It was built on the misses already known. Later it also caught one
/// miss it was not built on (model/validation/wind_shadow_paired/: a paired-spot run made after the
/// check was fixed; post-hoc, one case), which does not show it would catch every new one.
///
/// The three conditions are read from the feature rows the model itself gets (one row per room),
/// the same definition as eval_wind_shadow.py:
///   wind at least 0.5 m/s, AND no room downwind of the generator (f_gen_downwind_room <= 0 in
///   every room: the wind does not blow from the generator toward any room), AND at least one
///   window or door open (f_house_n_open_win >= 1).
enum WindShadowGate {
    /// Below this the wind has no clear direction (training's calm slice is 0 to 0.5 m/s).
    static let minWindMS = 0.5
    static let windKey = "f_wind_speed_ms"
    static let downwindKey = "f_gen_downwind_room"
    static let openKey = "f_house_n_open_win"

    /// Shown in the Warning headline of a spot that only this check kept from Lower risk.
    static let reason = "The generator is downwind of the house with a window or door open. In tests like this Heme's estimate was far too low, so it shows Warning."

    /// The ending of that Warning at 20 ft or more. Not "Move it farther from the house": moving
    /// out on the same side keeps the generator downwind of the house, so it never clears this
    /// check while a window or door is marked open. Wording only; no level changes.
    static let advice = "Farther out on this side won't change that while one is marked open. Keep the exhaust pointed away from doors and windows. \(SafetyRules.noLowerSpotStep) Keep a CO alarm on."

    /// The Warning headline of a spot that only this check kept from Lower risk. At 20 ft
    /// (SafetyRules.cpscFloorMeters) or more from the house outline: warningLead, reason, advice.
    /// Closer, or a distance that is not a real number: the firm under-20 ft ending of
    /// GreenGates.headline, unchanged (that ending tells the user to move first).
    static func headline(distanceToOutline d: Double) -> String {
        guard d.isFinite, d >= SafetyRules.cpscFloorMeters else {
            return GreenGates.headline(reason: reason, distanceToOutline: d)
        }
        return "\(SafetyRules.warningLead) \(reason) \(advice)"
    }

    /// True when a spot with these feature rows (one per room, one weather) must not be Lower risk.
    /// No rows: false (nothing to judge; such a spot is not Lower risk anyway).
    /// A row where one of the three values is missing or not a real number: true. The pattern
    /// can't be ruled out, and the model refuses such rows anyway, so this never adds a green.
    static func blocks(rows: [[String: Double]]) -> Bool {
        guard !rows.isEmpty else { return false }
        var wind = -Double.infinity
        var downwind = -Double.infinity
        var open = -Double.infinity
        for row in rows {
            guard let w = row[windKey], let d = row[downwindKey], let n = row[openKey],
                  w.isFinite, d.isFinite, n.isFinite else { return true }
            wind = max(wind, w)
            downwind = max(downwind, d)
            open = max(open, n)
        }
        return wind >= minWindMS && downwind <= 0 && open >= 1
    }
}
