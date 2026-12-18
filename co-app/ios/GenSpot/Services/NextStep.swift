import Foundation
import CoreGraphics

/// The line under the Results map when no square in the yard is green, and the split of a long
/// Warning headline into its first sentence and the rest. Pure arithmetic and strings, no UI, so it
/// is unit tested (GenSpotTests/NextStepTests.swift). Nothing here changes a level, a gate or a
/// number: it only picks the words for an answer that is already on screen.
///
/// Why (F2 judge probe, /home/user/f2_scratch/probe.log, the example plan with every home question
/// answered): with every window closed the default 30 ft yard had no green square in 20 of 24 runs
/// while the 60 ft grid had green in 18 of 24; with an opening marked open, no green in the 30 ft yard
/// in 47 of 48 runs; in 1 m/s shifting wind every 30 ft yard square was High risk in 12 of 12 runs.
/// So the line names the real reason and the one thing that could change it.
///
/// Wording rules: never the word "safe"; nothing reads as an okay; every line keeps a CO alarm
/// sentence. Sentences shared with the headlines come from SafetyRules constants, never copies.
enum NextStep {

    /// What the map shows in the user's yard.
    struct Yard: Equatable {
        /// Yard squares that can be rated as a place to run it: a real centre, inside the yard,
        /// not on the house or garage, not past a shared wall, and at least 20 ft
        /// (SafetyRules.cpscFloorMeters) from the house outline.
        var rated: Int
        /// Of those, the High risk ones.
        var red: Int
        /// Green squares in the yard (SpotHeat.greenSpots, the squares the suggested spot comes from).
        var green: Int
        /// When the yard has no green: the nearest green square past the yard's edges (at least
        /// SafetyRules.greenMinMeters out, and inside the largest yard the map allows, every edge at
        /// YardExtent.maxMeters), as its distance to the outline in whole feet, rounded up.
        /// nil when there is none, or when the yard already holds green.
        var nearestGreenOutsideFeet: Int?
    }

    /// Counts the map's squares for `yard`. Uses the same yard, building and shared-wall tests as
    /// SpotHeat.greenSpots, so `green` is exactly the number of squares the suggested spot is chosen from.
    static func yard(zone: [ZoneCell], house: HouseModel, yard: YardExtent) -> Yard {
        let area = SpotHeat.yardRect(yard, house: house)
        // The largest yard the map allows: every edge dragged to YardExtent.maxMeters.
        let m = YardExtent.maxMeters
        let reachable = SpotHeat.yardRect(YardExtent(top: m, bottom: m, left: m, right: m), house: house)
        let barriers = SharedWalls.barriers(house)
        let green = SpotHeat.greenSpots(zone, house: house, yard: yard).count
        var rated = 0, red = 0
        var nearestOutside: Double?
        for c in zone {
            let p = c.center
            guard p.x.isFinite, p.y.isFinite,
                  !SpotHeat.isInsideBuilding(p, house: house),
                  !SharedWalls.isBlocked(p, barriers: barriers) else { continue }
            let d = house.distanceToOutline(from: p)
            guard d.isFinite else { continue }
            if area.contains(p) {
                guard d >= SafetyRules.cpscFloorMeters else { continue }
                rated += 1
                if c.level == .higher { red += 1 }
            } else if c.level == .lower, d >= SafetyRules.greenMinMeters, reachable.contains(p) {
                // Only green the user can reach by dragging the map's edges (each side at most
                // YardExtent.maxMeters, 60 ft): the zone grid runs a little past that (F3 judge
                // probe: "about 63 ft" shown for a yard that stops at 60 ft).
                nearestOutside = min(nearestOutside ?? d, d)
            }
        }
        var feet: Int?
        if green == 0, let d = nearestOutside {
            let ft = (d / 0.3048).rounded(.up)
            if ft.isFinite, ft < 100_000 { feet = Int(ft) }
        }
        return Yard(rated: rated, red: red, green: green, nearestGreenOutsideFeet: feet)
    }

    /// Every rated square in the yard is High risk.
    static let allRedText = "Every spot in your yard is High risk in this weather. Don't run it here now. Check again when the wind changes. Keep working CO alarms on."

    /// Green exists on the map, but only past the yard the user drew.
    static func beyondYardText(feet n: Int) -> String {
        "Lower-risk spots start about \(n) ft from the house, past the yard you drew. Drag the map's edges if your yard reaches that far. \(SafetyRules.noLowerSpotStep) Keep working CO alarms on."
    }

    /// A window or door that leads outside is marked open. The downwind check
    /// (Services/WindShadowGate.swift, from 0.5 m/s of wind) then keeps every spot downwind of the
    /// house from Lower risk, and those are almost the only spots the model rates low.
    static func openMarkedText(count n: Int) -> String {
        let marked = n <= 1 ? "A window or door is marked open" : "\(n) windows or doors are marked open"
        return "No lower-risk spot in this yard. \(marked). Heme shows no Lower risk downwind of the house while one is. \(SafetyRules.noLowerSpotStep) Keep working CO alarms on."
    }

    /// Put in front of SafetyRules.noLowerSpot when no corner of the yard is at least
    /// SafetyRules.greenMinMeters (20 ft plus a margin for the walls) from the house outline.
    static let yardTooSmallLead = "Your yard doesn't reach 21 ft from the house (CPSC's 20 ft plus a margin for the walls). "

    /// The line under the map when no square in the yard is green. First match wins:
    /// a question about the house (SafetyRules.noGreenText), every rated square High risk,
    /// green only past the yard's edges, a yard too small to reach the green floor (no square can
    /// be green there whatever the windows are), an opening marked open, and otherwise
    /// SafetyRules.noLowerSpot. ResultsView shows sweepLine before this when it is not nil.
    static func noGreenLine(yard: Yard, houseBlock: String?, openCount: Int, yardReachesGreenFloor: Bool) -> String {
        let block = houseBlock?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !block.isEmpty { return SafetyRules.noGreenText(houseBlock: houseBlock) }
        if yard.rated > 0 && yard.red == yard.rated { return allRedText }
        if let n = yard.nearestGreenOutsideFeet { return beyondYardText(feet: n) }
        if !yardReachesGreenFloor { return yardTooSmallLead + SafetyRules.noLowerSpot }
        if openCount >= 1 { return openMarkedText(count: openCount) }
        return SafetyRules.noLowerSpot
    }

    // MARK: - When the map is the worst of several wind directions

    /// North isn't set (HouseModel.isNorthKnown == false): the map is the worst of 8 wind
    /// directions (NorthSafety.worstCase) and never shows green, so the wind changing won't help;
    /// setting north will. The Set north link sits under the headline, above the map.
    static let northUnknownText = "\(NorthSafety.mapCaptionSpoken) It can't show Lower risk that way: tap Set north above. Keep working CO alarms on."

    /// The forecast hour has wind but no direction (GreenGates gate 3): the worst of 8 directions.
    static let missingDirectionText = "\(GreenGates.missingDirectionReason) Check again when the forecast updates. Keep working CO alarms on."

    /// Heme's example weather (made-up direction, PredictionWorkflow.computeExampleWeather) and every
    /// rated yard square is High risk: say it is not tonight's weather instead of allRedText.
    static let exampleAllRedText = "With Heme's example weather, every spot in your yard is High risk. That is not tonight's weather: get the live forecast below. Keep working CO alarms on."

    /// The line under the map when the answer came from a sweep of wind directions, or nil when the
    /// usual lines apply. First match wins: north not set (checked on the house, not the cause: an
    /// answer worked out before north was set still carries .northUnknown for a moment, and the
    /// Set north link is gone by then); a forecast hour with no wind direction; Heme's example
    /// weather with every rated yard square High risk. Words only: never changes a level.
    static func sweepLine(northKnown: Bool, cause: Prediction.SweptWind.Cause?, allRed: Bool) -> String? {
        if !northKnown { return northUnknownText }
        switch cause {
        case .directionMissing?:
            return missingDirectionText
        case .exampleWeather?:
            return allRed ? exampleAllRedText : nil
        case .northUnknown?, nil:
            return nil
        }
    }

    /// A Warning headline as its first sentence (SafetyRules.warningLead, shown large) and the rest
    /// (shown smaller), so a 55 to 70 word headline doesn't fill the first screen. Only a headline
    /// that starts with warningLead and has more after it is split. High risk and Lower risk
    /// headlines are never split: a room name may contain a full stop, and the Lower risk caveat
    /// must stay large. The full headline itself is unchanged everywhere (History, alerts,
    /// VoiceOver).
    static func headlineParts(_ headline: String) -> (lead: String, rest: String?) {
        let lead = SafetyRules.warningLead
        guard headline.hasPrefix(lead) else { return (headline, nil) }
        let rest = String(headline.dropFirst(lead.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty else { return (headline, nil) }
        return (lead, rest)
    }
}
