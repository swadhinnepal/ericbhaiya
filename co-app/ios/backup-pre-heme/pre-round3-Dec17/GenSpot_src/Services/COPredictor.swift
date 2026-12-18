import Foundation
import CoreGraphics

/// Anything that can estimate indoor CO for a house, generator spot and weather.
/// The app uses CoreMLPredictor, the surrogate model trained on thousands of NIST CONTAM runs.
/// If that model can't load, the app gives no answers at all (AppState.isModelAvailable).
/// PlaceholderPredictor is a rough formula kept only for building and testing the UI.
protocol COPredictor {
    /// `generatorSize` scales the CO emission (Emission.coKgPerHour(type:size:)); every
    /// prediction path uses it, so changing the size re-scales the spot, the rooms and the yard map.
    func predict(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                 yearBuilt: YearBuilt, generatorType: GeneratorType, generatorSize: GeneratorSize) -> Prediction
    /// The same answer for the rooms, without the yard map (zone is empty). Much cheaper:
    /// the hourly History checks run this up to ~70 times in a row.
    func predictRooms(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                      yearBuilt: YearBuilt, generatorType: GeneratorType, generatorSize: GeneratorSize) -> Prediction
    /// The same answer for the spot (worked out with `weather`, the spot's own worst forecast
    /// hour), but the yard map is the worst of `weather` AND every hour in `mapHours`, square by
    /// square: a square is green only if it is green in every hour, so BEST SPOT can only pick a
    /// spot that stays Lower risk all through the forecast. Prediction.zoneHours says how many
    /// hours the map covers. Empty `mapHours`: the same as predict(...) above.
    func predict(house: HouseModel, generator: GeneratorPlacement, weather: Weather, mapHours: [Weather],
                 yearBuilt: YearBuilt, generatorType: GeneratorType, generatorSize: GeneratorSize) -> Prediction
}

extension COPredictor {
    /// Default: the full prediction (fine for the cheap placeholder).
    func predictRooms(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                      yearBuilt: YearBuilt, generatorType: GeneratorType, generatorSize: GeneratorSize) -> Prediction {
        predict(house: house, generator: generator, weather: weather,
                yearBuilt: yearBuilt, generatorType: generatorType, generatorSize: generatorSize)
    }

    /// Default (the placeholder, which never says "lower" anyway): the map for `weather` only.
    /// zoneHours stays 1, so the Results map says which hour it shows, never "worst of N hours".
    func predict(house: HouseModel, generator: GeneratorPlacement, weather: Weather, mapHours: [Weather],
                 yearBuilt: YearBuilt, generatorType: GeneratorType, generatorSize: GeneratorSize) -> Prediction {
        predict(house: house, generator: generator, weather: weather,
                yearBuilt: yearBuilt, generatorType: generatorType, generatorSize: generatorSize)
    }

    // Without a size (older callers and tests): the size is "Not sure", the cautious choice
    // (GeneratorSize.unknown, the largest emission scale). The app itself always passes the size.
    func predict(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                 yearBuilt: YearBuilt, generatorType: GeneratorType) -> Prediction {
        predict(house: house, generator: generator, weather: weather,
                yearBuilt: yearBuilt, generatorType: generatorType, generatorSize: .unknown)
    }

    func predictRooms(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                      yearBuilt: YearBuilt, generatorType: GeneratorType) -> Prediction {
        predictRooms(house: house, generator: generator, weather: weather,
                     yearBuilt: yearBuilt, generatorType: generatorType, generatorSize: .unknown)
    }

    func predict(house: HouseModel, generator: GeneratorPlacement, weather: Weather, mapHours: [Weather],
                 yearBuilt: YearBuilt, generatorType: GeneratorType) -> Prediction {
        predict(house: house, generator: generator, weather: weather, mapHours: mapHours,
                yearBuilt: yearBuilt, generatorType: generatorType, generatorSize: .unknown)
    }
}

/// The rules every answer passes through, whatever model made it. They can only add caution.
enum SafetyRules {
    /// CPSC: run a generator at least 20 ft from the house. Nothing closer is ever "Lower risk".
    static let cpscFloorMeters = 6.1
    /// 3 ft = 0.9144 m from the house outline. Closer than that the model was never trained, and the
    /// generator is against the wall: "High risk" by rule.
    /// Above 10 m/s wind the model was never trained either: never "Lower risk" ("Warning" at most).
    static let minDistanceMeters = 0.9144
    static let maxWind = 10.0

    /// Red ("High risk"): Heme's cautious 9 ppm warning line, set from EPA's 8-hour outdoor air
    /// standard for CO (NAAQS, 9 ppm averaged over 8 hours). A predicted peak is not an 8-hour
    /// average, so this is a cautious line, not a legal limit. The model's middle estimate for a
    /// room, with no safety margin, is compared to it.
    static let highRiskPPM = 9.0
    /// 70 ppm: UL 2034 home CO alarms must sound if CO stays at 70 ppm for 1 to 4 hours (sooner at
    /// higher levels). Used for wording only, not to decide the colour.
    static let higherPPM = 70.0
    /// The words for 9 ppm in a headline.
    static let nineLineWords = "Heme's cautious 9 ppm warning line (set from EPA's 8-hour outdoor air standard)"
    /// The words for 70 ppm in a headline (UL 2034).
    static let alarmLevelWords = "Home CO alarms must sound if CO stays at 70 ppm for 1 to 4 hours."

    // Shared sentences the screens show (the interface contract with the Results and Place screens).
    static let alarmReminder = "Use working CO alarms on every level and outside bedrooms. If one sounds, get everyone outside and call 911."
    static let lowerRiskNote = "Lower predicted risk. Dangerous CO levels are still possible. Always use working CO alarms."
    /// Under the yard map when no square is green. Always ends in a next step (judge review, Dec 17):
    /// farther out, exhaust away, or a smaller / UL 2201 generator; and if still nothing is green,
    /// don't run it there (noLowerSpotStep, the same sentence every Warning ending uses).
    static let noLowerSpot = "No lower-risk spot in this yard. Try a spot farther from the house (drag the yard edges out) with the exhaust pointed away, or a smaller or UL 2201 certified generator. \(noLowerSpotStep) Keep working CO alarms on."
    static let modelUnavailable = "Heme's prediction model didn't load, so it can't rate any spot. Don't use Heme to choose a spot right now. Keep the generator at least 20 ft from the house with the exhaust pointed away, and keep working CO alarms on."
    /// The headline of every green ("Lower risk") answer. Green is only shown with the live
    /// forecast (AppState.canShowLowerRisk), and only when the spot is green in EVERY forecast hour
    /// still to come, so it names that period, not "tonight". AppState puts in the real number of
    /// hours with lowerHeadlineFor(forecastHours:).
    /// It also states its assumption (judge review, Dec 17): windows and doors start closed
    /// (HouseModel.Opening.isOpen = false) and the answer depends on which are open.
    static let lowerHeadline = "Lower predicted risk for this spot over the next 8 forecast hours, if your windows and doors stay as marked. Opening one near the generator can change this. Dangerous CO is still possible: always use working CO alarms."
    /// lowerHeadline for the number of forecast hours the answer really covers.
    static func lowerHeadlineFor(forecastHours n: Int) -> String {
        guard n != 8 else { return lowerHeadline }
        let span = n == 1 ? "the next forecast hour" : "the next \(max(0, n)) forecast hours"
        return "Lower predicted risk for this spot over \(span), if your windows and doors stay as marked. Opening one near the generator can change this. Dangerous CO is still possible: always use working CO alarms."
    }
    /// The same assumption for the Results map legend and VoiceOver: every colour on the map
    /// depends on which windows and doors are open. With `openCount` (openings that lead outside
    /// and are marked open) it says how many; nil keeps it generic.
    static let openingsAssumption = "Assumes your windows and doors stay as marked. Opening one near the generator can change this."
    static func openingsAssumptionLine(openCount: Int?) -> String {
        guard let n = openCount, n >= 0 else { return openingsAssumption }
        let marked = n == 0 ? "none open" : "\(n) open"
        return "Assumes your windows and doors stay as marked (\(marked)). Opening one near the generator can change this."
    }
    /// Why nothing is green without a fresh live forecast (example weather, weather set by hand, a
    /// forecast more than 3 hours old, or one whose hours are all over). See AppState.canShowLowerRisk.
    /// It is shown on the Results screen, right above its "Get the live forecast" button
    /// (ResultsView.forecastOffer), so it names that button. (The Place screen's button that does
    /// the same is "Use live weather".)
    static let liveForecastButtonTitle = "Get the live forecast"
    static let needsForecastReason = "Heme shows Lower risk only with the live forecast for the next 8 hours. Tap \(liveForecastButtonTitle)."
    /// The Warning headline for a spot that would have been Lower risk with a fresh live forecast.
    static func needsForecastHeadline(distanceToOutline d: Double) -> String {
        "\(warningLead) \(needsForecastReason) \(adviceForWarning(distanceToOutline: d))"
    }
    /// Why nothing is green on the built-in demo house (AppState.usingDemoHouse): it is an example,
    /// not the user's home, so a Lower risk answer for it would mean nothing for their house.
    static let demoHouseReason = "This is Heme's example house, not your home: scan your home to get a real answer."
    /// The Warning headline for a spot on the demo house that would otherwise have been Lower risk.
    static func demoHouseHeadline(distanceToOutline d: Double) -> String {
        "\(warningLead) \(demoHouseReason) \(adviceForWarning(distanceToOutline: d))"
    }
    /// Why a spot is not green while some openings are still unchecked (HouseModel.unlabeledOpenings).
    static let confirmOpeningsReason = "Confirm which windows and doors lead outside first (Scan > Check the openings). Until then Heme won't show Lower risk. Keep a CO alarm on."
    /// Every yellow ("Warning") headline starts with this. Yellow is never an okay: in round-3 testing
    /// (model/validation/round3_v4/three_level_rule.md) about 3 % (1 kg/h) to 8 % (0.15 kg/h) of the
    /// test spots that truly reached 70 ppm were yellow, so the words must say CO could still get dangerous.
    static let warningLead = "Warning: CO could still reach dangerous levels here."
    /// When no spot is Lower risk, every screen says the same thing (judge review, Dec 17): don't run
    /// it here. noLowerSpot, warningAdvice and warningAdviceUnder20ft all carry this sentence.
    static let noLowerSpotStep = "If no spot shows Lower risk, don't run it here."
    /// And ends with this (or a version of it that fits the reason) when the generator is 20 ft
    /// or more from the house outline.
    static let warningAdvice = "Move it farther from the house, with the exhaust pointed away from doors and windows. \(noLowerSpotStep) Keep a CO alarm on."
    /// The firmer ending for a Warning when the generator is under 20 ft (cpscFloorMeters) from
    /// the house outline: CPSC's minimum is not a suggestion.
    static let warningAdviceUnder20ft = "Move it at least 20 ft from the house, with the exhaust pointed away from doors and windows. \(noLowerSpotStep) Keep a CO alarm on."
    /// The right ending for a Warning headline: the firmer one under 20 ft from the house outline
    /// (or when the distance is not a real number), the other one from 20 ft out.
    static func adviceForWarning(distanceToOutline d: Double) -> String {
        (d.isFinite && d >= cpscFloorMeters) ? warningAdvice : warningAdviceUnder20ft
    }
    /// The Warning headline when no window, door or vent is marked as leading outside.
    static func noOutsideOpeningHeadline(distanceToOutline d: Double) -> String {
        if d.isFinite && d >= cpscFloorMeters {
            return "\(warningLead) No window, door or vent is marked as leading outside: check the openings on the Scan screen, and keep a CO alarm on."
        }
        return "\(warningLead) No window, door or vent is marked as leading outside: check the openings on the Scan screen. \(warningAdviceUnder20ft)"
    }
    /// Green ("Lower risk"): the worst room times the validated m9 margin must stay under this.
    static let lowerPPM = 9.0

    /// The placeholder's rule: red at 9 ppm or more, or under 3 ft from the house OUTLINE
    /// (`distanceToOutline`, HouseModel.distanceToOutline(from:)); otherwise yellow ("Warning").
    /// The placeholder is not the validated model and has no m9 margin, so it NEVER says "Lower risk".
    static func level(forPPM ppm: Double, distanceToOutline distance: Double, weather: Weather) -> RiskLevel {
        if !distance.isFinite || distance < minDistanceMeters { return .higher }
        if ppm.isFinite, ppm >= highRiskPPM { return .higher }
        return .cantTell
    }

    /// A predicted ppm for a sentence: "about 5", or "under 1" (it is an estimate, never a reading).
    static func ppmWords(_ ppm: Double) -> String {
        let shown = displayPPM(ppm)
        return shown < 1 ? "under 1" : "about \(Int(shown))"
    }

    /// A ppm number that is safe to show. The screens turn ppm into whole numbers with Int(...),
    /// and Int(NaN) or Int(a number bigger than Int.max) crashes the app, so every prediction's
    /// ppm goes through here first. NaN becomes 0 (and SafetyRules already answers "Warning"
    /// for a NaN, so nothing is ever called lower because of this).
    static func displayPPM(_ ppm: Double) -> Double {
        guard ppm.isFinite else { return ppm.isNaN ? 0 : 1_000_000 }
        return min(max(0, ppm), 1_000_000)
    }

    /// Whether a ppm number may be shown for an answer. Never on Warning (.cantTell): a yellow spot
    /// can still be deadly while its estimate reads "about 0" (round-3 testing: some spots that truly
    /// reached 70 ppm were yellow), so a number there would mislead. High risk (9 ppm or more, or
    /// under 3 ft) and Lower risk keep their numbers. No answer at all (nil, an old record) hides it too.
    static func showsPPM(_ level: RiskLevel?) -> Bool {
        guard let level = level else { return false }
        return level != .cantTell
    }

    /// One room's number in a result: hidden when that room OR the whole answer is Warning.
    static func showsRoomPPM(room: RiskLevel, overall: RiskLevel) -> Bool {
        showsPPM(room) && showsPPM(overall)
    }

    /// Shown in place of a hidden ppm number, and once on the screen to say why.
    static let hiddenPPMWord = "Warning"
    static let hiddenPPMNote = "No number on Warning: the estimate could be far too low here."
    /// The same for VoiceOver.
    static let hiddenPPMSpoken = "Warning. No parts per million number is shown on Warning: the estimate could be far too low here."

    /// The biggest grid both zone maps will draw.
    static let maxZoneCells = 4_000.0

    /// Square size for the yard grid over `box`: `wanted` metres, made bigger if that would be
    /// more than maxZoneCells squares. Returns 0 if the box is not a usable size.
    static func zoneStep(for box: CGRect, wanted: Double) -> CGFloat {
        let w = Double(box.width), h = Double(box.height)
        guard w.isFinite, h.isFinite, w > 0, h > 0, wanted > 0 else { return 0 }
        let squares = (w / wanted) * (h / wanted)
        guard squares.isFinite else { return 0 }
        return CGFloat(squares > maxZoneCells ? wanted * (squares / maxZoneCells).squareRoot() : wanted)
    }

    static let alwaysSay = [
        "Run a battery CO alarm on every floor, and outside bedrooms.",
        "Point the exhaust away from the house.",
        "Never run a generator in a garage, on a porch, or under a window.",
    ]
}

extension Prediction {
    /// The same answer with a different headline (every other field kept, the GreenGates reason
    /// and the "didn't run" flag included).
    func withHeadline(_ newHeadline: String) -> Prediction {
        Prediction(rooms: rooms, overall: overall, headline: newHeadline,
                   nearestOpeningMeters: nearestOpeningMeters, isPlaceholder: isPlaceholder,
                   openingIntensity: openingIntensity, zone: zone, zoneHours: zoneHours,
                   greenGateReason: greenGateReason, didNotRun: didNotRun)
    }

    /// The same answer with every "Lower risk" (the spot, each room, each yard square) turned into
    /// "Warning". Only adds caution: High risk and Warning stay as they are. When the spot itself was
    /// Lower risk, `lowerBecomes` is its new headline; any other headline is kept.
    func cappedAtWarning(lowerBecomes newHeadline: String) -> Prediction {
        let wasLower = overall == .lower
        let cappedRooms: [RoomResult] = rooms.map { r in
            guard r.level == .lower else { return r }
            return RoomResult(id: r.id, name: r.name, isBedroom: r.isBedroom, peakPPM: r.peakPPM,
                              level: .cantTell, reason: r.reason)
        }
        let cappedZone: [ZoneCell] = zone.map { c in
            guard c.level == .lower else { return c }
            return ZoneCell(center: c.center, level: .cantTell, worstPPM: c.worstPPM)
        }
        return Prediction(rooms: cappedRooms, overall: wasLower ? .cantTell : overall,
                          headline: wasLower ? newHeadline : headline,
                          nearestOpeningMeters: nearestOpeningMeters, isPlaceholder: isPlaceholder,
                          openingIntensity: openingIntensity, zone: cappedZone, zoneHours: zoneHours,
                          greenGateReason: greenGateReason, didNotRun: didNotRun)
    }
}

/// NOT the real model. A rough formula so every screen can be built and tested.
/// The app no longer falls back to it when the Core ML model is missing (it shows no answer then).
/// If anyone uses it, it is capped: distances are to the house outline, and it never says "Lower risk",
/// for the spot or for any yard square.
struct PlaceholderPredictor: COPredictor {
    func predict(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                 yearBuilt: YearBuilt, generatorType: GeneratorType, generatorSize: GeneratorSize) -> Prediction {
        let q = Emission.coKgPerHour(type: generatorType, size: generatorSize)
        // North unknown: the forecast's wind direction can't be put on the plan, so try 8 directions
        // and keep the worst, never saying "lower" (NorthSafety explains the choice).
        guard house.isNorthKnown else {
            // Bigger yard squares too, so 8 yard maps cost about twice one normal map.
            let coarse = Double(1.5 * NorthSafety.zoneStepFactor)
            let runs = NorthSafety.sweepWeathers(weather).map {
                predictOneWind(house: house, generator: generator, weather: $0,
                               yearBuilt: yearBuilt, kgPerHour: q, zoneStep: coarse)
            }
            return NorthSafety.worstCase(of: runs, house: house, generator: generator)
        }
        return predictOneWind(house: house, generator: generator, weather: weather,
                              yearBuilt: yearBuilt, kgPerHour: q, zoneStep: 1.5)
    }

    /// The prediction for one wind. weather.windFromDegrees is a true compass direction; it is put
    /// on the plan once, here, with the house's north (HouseModel.planBlowVector).
    private func predictOneWind(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                                yearBuilt: YearBuilt, kgPerHour q: Double, zoneStep: Double) -> Prediction {
        let blow = house.planBlowVector(for: weather)
        var intensity: [UUID: Double] = [:]
        var roomPeak: [UUID: Double] = [:]
        var roomReason: [UUID: String] = [:]

        for o in house.outsideOpenings {
            let c = outdoorCO(at: o.position, normal: o.outwardNormal, generator: generator, weather: weather, blow: blow, q: q)
            intensity[o.id] = min(1, c / 400)
            guard let room = house.room(for: o) else { continue }
            let entry = c * 0.25 * yearBuilt.leakFactor * (o.kind == .vent ? 0.5 : 1)
            if entry > (roomPeak[room.id] ?? 0) {
                roomPeak[room.id] = entry
                roomReason[room.id] = reason(for: o, generator: generator, blow: blow)
            }
        }

        let openingDist = house.nearestOpeningDistance(from: generator.position)
        let dist = house.distanceToOutline(from: generator.position)    // every level uses the outline
        // No opening that leads outside means we do not know where the air gets in, not that none
        // does. Every room then answers "Warning": the app must never read as lower CO just
        // because the openings have not been checked yet.
        let airWayIn = !house.outsideOpenings.isEmpty
        let roomsFirst: [RoomResult] = house.rooms.map { r in
            // the placeholder's own rough 1.4x margin (the real model shows its middle estimate)
            let ppm = SafetyRules.displayPPM((roomPeak[r.id] ?? 0) * 1.4)
            return RoomResult(id: r.id, name: r.name, isBedroom: r.isBedroom, peakPPM: ppm,
                              level: airWayIn ? SafetyRules.level(forPPM: ppm, distanceToOutline: dist, weather: weather)
                                              : .cantTell,
                              reason: roomReason[r.id] ?? "")
        }.sorted { $0.peakPPM > $1.peakPPM }

        let anyHigher = roomsFirst.contains { $0.level == .higher }
        // The placeholder never says "lower": red if any room or the 3 ft rule says so, else yellow.
        let overall: RiskLevel = (anyHigher || dist < SafetyRules.minDistanceMeters) ? .higher : .cantTell
        // No room is ever "Lower risk" either.
        let rooms: [RoomResult] = roomsFirst.map { r in
            guard r.level == .lower else { return r }
            return RoomResult(id: r.id, name: r.name, isBedroom: r.isBedroom, peakPPM: r.peakPPM,
                              level: .cantTell, reason: r.reason)
        }
        let worst = rooms.first
        let headline: String
        let worstName = worst?.name ?? "a room"
        let worstWords = SafetyRules.ppmWords(worst?.peakPPM ?? 0)
        switch overall {
        case .higher:
            if dist < SafetyRules.minDistanceMeters {
                headline = "High risk: the generator is right against the house. Move it at least 20 ft away, exhaust pointed away."
            } else if (worst?.peakPPM ?? 0) >= SafetyRules.higherPPM {
                headline = "High risk: \(worstName) could reach \(worstWords) ppm within 8 hours of running. \(SafetyRules.alarmLevelWords)"
            } else {
                headline = "High risk: \(worstName) could reach \(worstWords) ppm, over \(SafetyRules.nineLineWords)."
            }
        case .cantTell:
            if !airWayIn {
                headline = SafetyRules.noOutsideOpeningHeadline(distanceToOutline: dist)
            } else if weather.windSpeed > SafetyRules.maxWind {
                headline = "\(SafetyRules.warningLead) The wind is stronger than anything the model was trained on. \(SafetyRules.adviceForWarning(distanceToOutline: dist))"
            } else if weather.indoorTempIsOutsideTraining {
                headline = "\(SafetyRules.warningLead) The weather is outside what the model was trained on. \(SafetyRules.adviceForWarning(distanceToOutline: dist))"
            } else if dist < SafetyRules.cpscFloorMeters {
                headline = "\(SafetyRules.warningLead) It is closer than 20 ft to the house. \(SafetyRules.warningAdviceUnder20ft)"
            } else {
                headline = "\(SafetyRules.warningLead) This is a rough placeholder formula, not the trained model. \(SafetyRules.adviceForWarning(distanceToOutline: dist))"
            }
        case .lower:
            headline = SafetyRules.lowerHeadline       // never reached: the placeholder never says "lower"
        }

        return Prediction(rooms: rooms, overall: overall, headline: headline,
                          nearestOpeningMeters: openingDist, isPlaceholder: true,
                          openingIntensity: intensity,
                          zone: zoneGrid(house: house, weather: weather, blow: blow, yearBuilt: yearBuilt, q: q,
                                         wanted: zoneStep))
    }

    /// Outdoor CO near an opening (mg/m3-ish). Plume downwind + a calm pool around the generator.
    /// `blow` = the unit vector the wind blows toward ON THE PLAN (HouseModel.planBlowVector).
    private func outdoorCO(at p: CGPoint, normal: CGVector, generator g: GeneratorPlacement, weather: Weather,
                           blow b: CGVector, q: Double) -> Double {
        let src = CGPoint(x: g.position.x + CGFloat(cos(g.exhaustAngle)), y: g.position.y + CGFloat(sin(g.exhaustAngle)))
        let dx = Double(p.x - src.x), dy = Double(p.y - src.y)
        let r: Double = max(0.5, hypot(dx, dy))
        let u = max(0.3, weather.windSpeed * 0.6)
        let bx = Double(b.dx), by = Double(b.dy)
        let along: Double = dx * bx + dy * by
        let cross: Double = -dx * by + dy * bx
        var c: Double = 70 * q / (u * r)                        // calm pool
        if along > 0 {
            let sigma: Double = 0.5 + along * 0.35
            let s2: Double = sigma * sigma
            c += 900 * q / (u * s2) * exp(-cross * cross / (2 * s2))
        }
        // wall facing away from the generator is shielded
        let facing = Double(normal.dx * (g.position.x - p.x) + normal.dy * (g.position.y - p.y)) / r
        if facing < 0 { c *= 0.15 + 0.85 * pow(1 + facing, 2.0) }
        return c
    }

    private func reason(for o: HouseModel.Opening, generator g: GeneratorPlacement, blow b: CGVector) -> String {
        let toOpening = CGVector(dx: o.position.x - g.position.x, dy: o.position.y - g.position.y)
        let len = max(0.01, hypot(toOpening.dx, toOpening.dy))
        let downwind = (toOpening.dx * b.dx + toOpening.dy * b.dy) / len > 0.5
        let feet = Int((len / 0.3048).rounded())
        if downwind { return "The wind blows from the generator toward this \(o.kind.rawValue), \(feet) ft away." }
        return "This \(o.kind.rawValue) is \(feet) ft from the generator."
    }

    /// Risk for a generator at each point of a grid around the house (the green-zone map).
    private func zoneGrid(house: HouseModel, weather: Weather, blow: CGVector, yearBuilt: YearBuilt, q: Double,
                          wanted: Double) -> [ZoneCell] {
        // Nothing marked as leading outside: we cannot colour the yard, so we draw no map at all
        // rather than a green one. (The screens skip the layer when this is empty.)
        guard !house.outsideOpenings.isEmpty else { return [] }
        let hb = house.bounds                      // computed once, not per cell
        let inside = hb.insetBy(dx: -0.3, dy: -0.3)
        // Out to the largest yard the Results map lets you drag out: 60 ft past the building's
        // outline box (garage included), plus a little so the edge squares are there too.
        let reach = CGFloat(YardExtent.maxMeters + 0.75)
        let b = house.buildingBounds.insetBy(dx: -reach, dy: -reach)
        var cells: [ZoneCell] = []
        // A scan can come back with one stray wall hundreds of metres away, and a 1.5 m grid over
        // that would be millions of squares on the main thread. Bigger squares instead, so this
        // always stays at about 4000 of them (the grid is a picture, not a number the model uses).
        let step = SafetyRules.zoneStep(for: b, wanted: wanted)
        guard step.isFinite, step > 0 else { return [] }
        var y = b.minY
        while y <= b.maxY {
            var x = b.minX
            while x <= b.maxX {
                let p = CGPoint(x: x, y: y)
                if !inside.contains(p) {
                    // exhaust pointed away from the house, as the app tells people to do
                    let away = HouseModel.awayExhaustAngle(at: p, from: hb)
                    let g = GeneratorPlacement(position: p, exhaustAngle: away)
                    var worst = 0.0
                    for o in house.outsideOpenings {
                        worst = max(worst, outdoorCO(at: o.position, normal: o.outwardNormal, generator: g, weather: weather, blow: blow, q: q) * 0.25 * yearBuilt.leakFactor * 1.4)
                    }
                    let d = house.distanceToOutline(from: p)    // the outline, as in the real model
                    // SafetyRules.level never says "lower" for the placeholder; capped here too.
                    let level = SafetyRules.level(forPPM: worst, distanceToOutline: d, weather: weather)
                    cells.append(ZoneCell(center: p, level: level == .lower ? .cantTell : level,
                                          worstPPM: worst))
                }
                x += step
            }
            y += step
        }
        return cells
    }
}
