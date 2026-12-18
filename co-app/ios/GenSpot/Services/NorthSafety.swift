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
    /// `directions`: the wind direction (true compass bearing) of each run, in order; the callers
    /// pass sweepWeathers(...) runs, so it defaults to sweepDegrees. The answer records the worst
    /// run's direction (Prediction.sweptWind) so the 3D scene can draw the wind that gave it.
    static func worstCase(of runs: [Prediction], house: HouseModel, generator: GeneratorPlacement,
                          cause: SweepCause = .northUnknown,
                          directions: [Double] = NorthSafety.sweepDegrees) -> Prediction {
        // The firmer advice under 20 ft from the house outline (SafetyRules.adviceForWarning).
        let outline = house.distanceToOutline(from: generator.position)
        let note = cause.note
        let causeWarning: String
        switch cause {
        case .northUnknown:
            causeWarning = "\(SafetyRules.warningLead) North isn't set for this house, so Heme doesn't know which way the wind will carry the exhaust. Set north in Rooms & openings. \(SafetyRules.adviceForWarning(distanceToOutline: outline))"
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
        // A room unknown (PPMText.isUnknown) in any direction stays unknown: unknown replaces a
        // number, a number never replaces unknown (SafetyRules.ppmIsWorse). A room is never dropped.
        var highest: [UUID: RoomResult] = [:]
        var level: [UUID: RiskLevel] = [:]
        var order: [UUID] = []          // every room of every run, first seen first: none is dropped
        for run in runs {
            for r in run.rooms {
                if let current = highest[r.id] {
                    if SafetyRules.ppmIsWorse(r.peakPPM, than: current.peakPPM) { highest[r.id] = r }
                } else {
                    highest[r.id] = r
                    order.append(r.id)
                }
                level[r.id] = worse(level[r.id] ?? .lower, r.level)
            }
        }
        let merged: [RoomResult] = order.compactMap { id -> RoomResult? in
            guard let w = highest[id] else { return nil }
            let reason = w.reason.isEmpty ? note : w.reason + " (" + note + ")"
            return RoomResult(id: w.id, name: w.name, isBedroom: w.isBedroom, peakPPM: w.peakPPM,
                              level: capped(level[w.id] ?? .cantTell), reason: reason)
        }
        // Unknown rooms first, then the highest ppm: rooms.first is the worst room.
        let rooms = SafetyRules.roomsWorstFirst(merged)

        // The spot: red if any direction says so, otherwise yellow ("Warning"), never green.
        let higherRuns = runs.filter { $0.overall == .higher }
        let anyRoomHigher = rooms.contains(where: { $0.level == .higher })
        let overall: RiskLevel = (higherRuns.isEmpty && !anyRoomHigher) ? .cantTell : .higher
        let headline: String
        if overall == .higher {
            // The red run with the worst room (unknown counts as worst; ties keep the earlier one).
            let worstRun = higherRuns.max { SafetyRules.ppmIsWorse(topPPM($1), than: topPPM($0)) }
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
                    // Unknown in any direction stays unknown (max(0, .nan) would be 0).
                    if let v = run.zone[i].worstPPM {
                        worstPPM = SafetyRules.worstPPM([worstPPM, v].compactMap { $0 })
                    }
                }
                zone.append(ZoneCell(center: first.zone[i].center, level: capped(worst), worstPPM: worstPPM))
            }
        }

        var answer = Prediction(rooms: rooms, overall: overall, headline: headline,
                                nearestOpeningMeters: first.nearestOpeningMeters,
                                isPlaceholder: runs.contains(where: { $0.isPlaceholder }),
                                openingIntensity: intensity, zone: zone)
        if directions.count == runs.count, let i = worstRunIndex(runs) {
            answer.sweptWind = Prediction.SweptWind(fromDegrees: directions[i],
                                                    directionCount: runs.count,
                                                    cause: cause.sweptWindCause)
        }
        return answer
    }

    /// The run that gave the answer: the most serious level, then the highest top room (the same
    /// choice as the High risk headline above, which takes the highest top room of the red runs).
    /// A run with an unknown room counts as worse than any number (SafetyRules.runIsWorse).
    /// Ties keep the earlier direction. nil when no run could be worked out.
    static func worstRunIndex(_ runs: [Prediction]) -> Int? {
        var best: Int?
        for (i, run) in runs.enumerated() where !run.didNotRun {
            guard let b = best else { best = i; continue }
            if SafetyRules.runIsWorse(rank: rank(run.overall), ppm: topPPM(run),
                                      than: rank(runs[b].overall), ppm: topPPM(runs[b])) { best = i }
        }
        return best
    }

    /// A run's worst room (SafetyRules.worstPPM over all its rooms, so it doesn't depend on the
    /// order the rooms are in): NaN when any room is unknown, 0 for no rooms.
    static func topPPM(_ p: Prediction) -> Double {
        SafetyRules.worstPPM(p.rooms.map(\.peakPPM))
    }
}

extension NorthSafety.SweepCause {
    var sweptWindCause: Prediction.SweptWind.Cause {
        switch self {
        case .northUnknown: return .northUnknown
        case .directionMissing: return .directionMissing
        }
    }
}

// MARK: - Words for a swept wind (3D scene tag, VoiceOver, Results yard map)

extension Prediction.SweptWind {
    /// The 3D scene's wind tag, in place of "WIND 2.0 m/s FROM SSW": the arrow and the plume show
    /// the worst direction, not the forecast's.
    var sceneTag: String {
        let lead = "WORST OF \(directionCount) WIND DIRECTIONS"
        switch cause {
        case .northUnknown: return lead + " · NORTH NOT SET"
        case .directionMissing: return lead + " · NO WIND DIRECTION IN FORECAST"
        case .exampleWeather: return lead + " · EXAMPLE WEATHER"
        }
    }

    /// The same for VoiceOver (added to the 3D picture's description).
    var spokenSentence: String {
        let lead = "The wind and exhaust are drawn from the worst of \(directionCount) wind directions"
        switch cause {
        case .northUnknown: return lead + ", because north isn't set for this house."
        case .directionMissing: return lead + ", because the forecast gives no wind direction."
        case .exampleWeather: return lead + ", because this is example weather."
        }
    }
}

extension NorthSafety {
    /// The weather the 3D scene draws (AppState.airflowInputs) and the sweep it names, from the
    /// weather on screen and the shown answer's sweptWind. With a sweep, the wind comes from the
    /// direction that gave the answer (same speed and temperature), so the plume isn't drawn
    /// blowing away from a house the answer says is at risk. A northUnknown sweep is ignored once
    /// north is set (a stale stand-in while the new answer is worked out). No sweep: unchanged.
    static func sceneWeather(_ weather: Weather, sweptWind: Prediction.SweptWind?,
                             house: HouseModel) -> (weather: Weather, sweep: Prediction.SweptWind?) {
        guard let s = sweptWind, s.fromDegrees.isFinite,
              !(s.cause == .northUnknown && house.isNorthKnown) else { return (weather, nil) }
        var w = weather
        w.windFromDegrees = s.fromDegrees
        w.windDirectionMissing = false
        return (w, s)
    }

    /// The Results yard map caption while north isn't set: the map is the worst of the 8 directions
    /// too, so it can't be called tonight's wind.
    static let mapCaption = "WORST OF 8 WIND DIRECTIONS · SET NORTH"
    /// The same for VoiceOver.
    static let mapCaptionSpoken = "The map is the worst of 8 wind directions, because north isn't set."
}

/// The Place screen's weather line: "TONIGHT · WIND 4 MPH FROM SSW · 36°F", built from the real
/// values (kept in m/s and °C inside the app; USUnits turns them into the words shown). Pure, so
/// it can be tested (it lives here, not in PlaceGeneratorView.swift, so the Linux check compiles
/// and tests it).
/// - North not set: the answer (and the 3D scene's wind) is the worst of 8 directions, so the line
///   doesn't name the forecast's direction either; it uses the scene's own words
///   (Prediction.SweptWind.sceneTag: "WORST OF 8 WIND DIRECTIONS · NORTH NOT SET").
/// - A forecast hour with wind but no direction (Weather.windDirectionMissing), or a direction that
///   isn't a real number (NaN or infinite; GreenGates.directionIsMissing, the same test the green
///   gate uses), says "NO DIRECTION" instead of showing its stand-in direction as if it were real.
/// - A speed or temperature that isn't a real number shows "--" instead of a number (never a trap).
enum PlaceWeatherCaption {
    static func line(label: String, weather w: Weather, northKnown: Bool) -> (text: String, spoken: String) {
        let f = USUnits.fahrenheitText(celsius: w.outdoorTempC)
        let speed = USUnits.mphText(metersPerSecond: w.windSpeed)
        let shownFrom: String
        let spokenFrom: String
        if !northKnown {
            let sweep = Prediction.SweptWind(fromDegrees: 0, directionCount: NorthSafety.sweepDegrees.count,
                                             cause: .northUnknown)
            shownFrom = "· " + sweep.sceneTag
            spokenFrom = ", worst of \(sweep.directionCount) wind directions because north isn't set"
        } else if GreenGates.directionIsMissing(w) {
            shownFrom = "NO DIRECTION"
            spokenFrom = " no direction in the forecast"
        } else {
            shownFrom = "FROM \(w.windFromCompass)"
            spokenFrom = " from \(w.windFromCompass)"
        }
        return (text: "\(label) · WIND \(speed) MPH \(shownFrom) · \(f)°F",
                spoken: "\(label.capitalized): wind \(USUnits.mphSpoken(w.windSpeed))\(spokenFrom), "
                    + USUnits.fahrenheitSpoken(w.outdoorTempC))
    }

    /// A value as a whole number for the weather screens (hand-set sliders, the detail line):
    /// rounded with `rule`, nil when it isn't a real number, and capped at +-1,000,000 so a huge
    /// value can never trap Int(...).
    static func whole(_ x: Double, _ rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> Int? {
        guard x.isFinite else { return nil }
        return Int(min(max(x.rounded(rule), -1_000_000), 1_000_000))
    }

    /// whole(x, rule) as text, or "--" when it isn't a real number (no number shown).
    static func wholeText(_ x: Double, _ rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> String {
        whole(x, rule).map { "\($0)" } ?? "--"
    }
}
