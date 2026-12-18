import Foundation
import CoreGraphics

/// What every predictor does while north is unknown (HouseModel.isNorthKnown == false: an old
/// saved plan, a scan where the compass gave nothing we could trust, or a reading worse than
/// +-30 degrees).
///
/// The wind forecast is a TRUE compass direction. Without north we don't know which side of the
/// house it hits, and quietly assuming "the top of the plan is north" would put the plume on a
/// random side of a real house (SENIOR_REVIEW B2: dangerous spots missed rises from 0 % to 2.4 %).
///
/// The choice, for both PlaceholderPredictor and CoreMLPredictor:
///   1. Predict with the wind from 8 directions, 45 degrees apart (same speed and temperature), and
///      keep the WORST: each room keeps its highest ppm and its most serious level, and the spot is
///      "High risk" (red) if any direction makes it so (a room at 9 ppm or more, or under 3 ft). So a
///      spot that would be red with the real wind direction is still red, whichever way north really is.
///   2. And never answer "Lower risk" (green): every "lower" becomes "Warning" (yellow), and the
///      headline says why (north isn't set). 45-degree steps can step over a narrow plume, so "lower in
///      all 8 directions" is not strong enough to tell someone their spot is lower.
/// Taking only step 2 would be simpler, but it would turn every "High risk" for the true wind
/// into a softer "Warning" whenever the assumed direction happened to miss the house. Taking
/// only step 1 could still say "Lower risk" between two of the 8 directions. Together, nothing is
/// ever less cautious than knowing north would have been.
enum NorthSafety {
    /// The wind directions tried (true compass bearings; with north unknown the plan's top counts as
    /// north, so these are also the 8 directions on the plan).
    static let sweepDegrees: [Double] = [0, 45, 90, 135, 180, 225, 270, 315]

    /// The yard map is predicted 8 times, so its squares are made this many times bigger (a quarter
    /// as many squares). Only CoreMLPredictor needs this; the placeholder formula is cheap.
    static let zoneStepFactor: CGFloat = 2

    /// The headline, the reason text and the Place screen all use these words.
    static let shortNote = "North isn't set, so this is the worst of 8 wind directions."

    /// The same weather with the wind from each of the 8 directions. Each copy has a real direction
    /// now, so a "direction missing" flag (GreenGates, gate 3) is cleared on the copies.
    static func sweepWeathers(_ w: Weather) -> [Weather] {
        sweepDegrees.map { d in
            var copy = w
            copy.windFromDegrees = d
            copy.windDirectionMissing = false
            return copy
        }
    }

    /// Why the 8 directions were swept: north isn't set, or the forecast hour gave no direction
    /// (GreenGates, gate 3). Only the words differ.
    enum SweepCause {
        case northUnknown
        case directionMissing

        /// Added to each room's reason.
        var note: String {
            switch self {
            case .northUnknown: return NorthSafety.shortNote
            case .directionMissing: return GreenGates.missingDirectionNote
            }
        }
    }

    /// How serious a level is: lower (green) < warning (yellow) < high (red).
    static func rank(_ level: RiskLevel) -> Int {
        switch level {
        case .lower: return 0
        case .cantTell: return 1
        case .higher: return 2
        }
    }

    static func worse(_ a: RiskLevel, _ b: RiskLevel) -> RiskLevel {
        rank(a) >= rank(b) ? a : b
    }

    /// With north unknown, "lower" is never said.
    static func capped(_ level: RiskLevel) -> RiskLevel {
        level == .lower ? .cantTell : level
    }

    /// One cautious answer from the per-direction answers (see the top of this file).
    static func worstCase(of runs: [Prediction], house: HouseModel, generator: GeneratorPlacement,
                          cause: SweepCause = .northUnknown) -> Prediction {
        // The firmer advice under 20 ft from the house outline (SafetyRules.adviceForWarning).
        let outline = house.distanceToOutline(from: generator.position)
        let note = cause.note
        let causeWarning: String
        switch cause {
        case .northUnknown:
            causeWarning = "\(SafetyRules.warningLead) North isn't set for this house, so we don't know which way the wind will carry the exhaust. Set north in Rooms & openings. \(SafetyRules.adviceForWarning(distanceToOutline: outline))"
        case .directionMissing:
            causeWarning = GreenGates.headline(reason: GreenGates.missingDirectionReason, distanceToOutline: outline)
        }
        let headlineCantTell = house.outsideOpenings.isEmpty
            ? (runs.first?.headline ?? SafetyRules.noOutsideOpeningHeadline(distanceToOutline: outline))
            : causeWarning
        guard let first = runs.first else {
            return Prediction(rooms: [], overall: .cantTell, headline: headlineCantTell,
                              nearestOpeningMeters: house.nearestOpeningDistance(from: generator.position),
                              isPlaceholder: true, openingIntensity: [:], zone: [])
        }

        // Rooms: the highest ppm over the 8 directions, and the most serious level, never "lower".
        var highest: [UUID: RoomResult] = [:]
        var level: [UUID: RiskLevel] = [:]
        for run in runs {
            for r in run.rooms {
                let current = highest[r.id]?.peakPPM ?? -Double.infinity
                if r.peakPPM > current { highest[r.id] = r }
                level[r.id] = worse(level[r.id] ?? .lower, r.level)
            }
        }
        let rooms: [RoomResult] = first.rooms.compactMap { r -> RoomResult? in
            guard let w = highest[r.id] else { return nil }
            let reason = w.reason.isEmpty ? note : w.reason + " (" + note + ")"
            return RoomResult(id: w.id, name: w.name, isBedroom: w.isBedroom, peakPPM: w.peakPPM,
                              level: capped(level[w.id] ?? .cantTell), reason: reason)
        }.sorted { $0.peakPPM > $1.peakPPM }

        // The spot: red if any direction says so, otherwise yellow ("Warning"), never green.
        let higherRuns = runs.filter { $0.overall == .higher }
        let anyRoomHigher = rooms.contains(where: { $0.level == .higher })
        let overall: RiskLevel = (higherRuns.isEmpty && !anyRoomHigher) ? .cantTell : .higher
        let headline: String
        if overall == .higher {
            let worstRun = higherRuns.max { ($0.rooms.first?.peakPPM ?? 0) < ($1.rooms.first?.peakPPM ?? 0) }
            let base = worstRun?.headline
                ?? "High risk: \(rooms.first?.name ?? "a room") could get high CO with the wind from the wrong side."
            headline = base + " " + note
        } else {
            headline = headlineCantTell
        }

        // Drawing: each opening's worst outdoor CO.
        var intensity: [UUID: Double] = [:]
        for run in runs {
            for (id, v) in run.openingIntensity { intensity[id] = max(intensity[id] ?? 0, v) }
        }

        // Yard map: the worst level of each square over the 8 directions, never "lower".
        // Every run used the same grid (it only depends on the house), so squares match by position
        // in the list. If they somehow don't, draw no map rather than a wrong one.
        var zone: [ZoneCell] = []
        let n = first.zone.count
        if n > 0, runs.allSatisfy({ $0.zone.count == n }) {
            zone.reserveCapacity(n)
            for i in 0..<n {
                var worst = RiskLevel.lower
                var worstPPM: Double? = nil          // the highest predicted CO over the directions
                for run in runs {
                    worst = worse(worst, run.zone[i].level)
                    if let v = run.zone[i].worstPPM { worstPPM = max(worstPPM ?? 0, v) }
                }
                zone.append(ZoneCell(center: first.zone[i].center, level: capped(worst), worstPPM: worstPPM))
            }
        }

        return Prediction(rooms: rooms, overall: overall, headline: headline,
                          nearestOpeningMeters: first.nearestOpeningMeters,
                          isPlaceholder: runs.contains(where: { $0.isPlaceholder }),
                          openingIntensity: intensity, zone: zone)
    }
}
