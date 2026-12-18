import Foundation
import CoreGraphics

/// Anything that can estimate indoor CO for a house, generator spot and weather.
/// Today: PlaceholderPredictor (simple distance + wind formula, for building the UI).
/// Later: CoreMLPredictor, the surrogate model trained on thousands of NIST CONTAM runs.
protocol COPredictor {
    func predict(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                 yearBuilt: YearBuilt, generatorType: GeneratorType) -> Prediction
    /// The same answer for the rooms, without the yard map (zone is empty). Much cheaper:
    /// the hourly History checks run this up to ~70 times in a row.
    func predictRooms(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                      yearBuilt: YearBuilt, generatorType: GeneratorType) -> Prediction
}

extension COPredictor {
    /// Default: the full prediction (fine for the cheap placeholder).
    func predictRooms(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                      yearBuilt: YearBuilt, generatorType: GeneratorType) -> Prediction {
        predict(house: house, generator: generator, weather: weather,
                yearBuilt: yearBuilt, generatorType: generatorType)
    }
}

/// The rules every answer passes through, whatever model made it. They can only add caution.
enum SafetyRules {
    /// CPSC: run a generator at least 20 ft from the house. Nothing closer is ever "Lower risk".
    static let cpscFloorMeters = 6.1
    /// Below 3 ft the model was never trained, and the generator is against the wall: "High risk" by rule.
    /// Above 10 m/s wind the model was never trained either: never "Lower risk" ("Warning" at most).
    static let minDistanceMeters = 0.9
    static let maxWind = 10.0

    /// Red ("High risk"): the EPA 8-hour carbon monoxide standard (NAAQS), 9 ppm. The model's middle
    /// estimate for a room, with no safety margin, is compared to it.
    static let highRiskPPM = 9.0
    /// 70 ppm: where UL 2034 home CO alarms must sound (within 1-4 hours). Used for wording only
    /// ("CO alarms sound at 70"), not to decide the colour.
    static let higherPPM = 70.0
    /// Every yellow ("Warning") headline starts with this. Yellow is never an okay: about 3 % of the
    /// test spots that truly reached 70 ppm were yellow, so the words must say CO could still get dangerous.
    static let warningLead = "Warning: CO could still reach dangerous levels here."
    /// And ends with this (or a version of it that fits the reason).
    static let warningAdvice = "Move it farther away if you can, and keep a CO alarm on."
    /// Green ("Lower risk"): the worst room times the validated m9 margin must stay under this.
    static let lowerPPM = 9.0

    /// The placeholder's rule, in the same three tiers: red at 9 ppm or more (or under 3 ft),
    /// green only under its cautious rule at 20 ft or more, otherwise yellow ("Warning").
    static func level(forPPM ppm: Double, distance: Double, weather: Weather) -> RiskLevel {
        if distance < minDistanceMeters { return .higher }
        if ppm.isFinite, ppm >= highRiskPPM { return .higher }
        if weather.windSpeed > maxWind { return .cantTell }
        if weather.indoorTempIsOutsideTraining { return .cantTell }   // the model never saw this
        if distance < cpscFloorMeters { return .cantTell }            // never green within 20 ft
        return ppm < lowerPPM ? .lower : .cantTell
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

/// NOT the real model. A rough formula so every screen can be built and tested now.
/// It is labelled "placeholder" in the UI until the trained Core ML model replaces it.
struct PlaceholderPredictor: COPredictor {
    func predict(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                 yearBuilt: YearBuilt, generatorType: GeneratorType) -> Prediction {
        // North unknown: the forecast's wind direction can't be put on the plan, so try 8 directions
        // and keep the worst, never saying "lower" (NorthSafety explains the choice).
        guard house.isNorthKnown else {
            // Bigger yard squares too, so 8 yard maps cost about twice one normal map.
            let coarse = Double(1.5 * NorthSafety.zoneStepFactor)
            let runs = NorthSafety.sweepWeathers(weather).map {
                predictOneWind(house: house, generator: generator, weather: $0,
                               yearBuilt: yearBuilt, generatorType: generatorType, zoneStep: coarse)
            }
            return NorthSafety.worstCase(of: runs, house: house, generator: generator)
        }
        return predictOneWind(house: house, generator: generator, weather: weather,
                              yearBuilt: yearBuilt, generatorType: generatorType, zoneStep: 1.5)
    }

    /// The prediction for one wind. weather.windFromDegrees is a true compass direction; it is put
    /// on the plan once, here, with the house's north (HouseModel.planBlowVector).
    private func predictOneWind(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                                yearBuilt: YearBuilt, generatorType: GeneratorType, zoneStep: Double) -> Prediction {
        let q = generatorType.coKgPerHour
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

        let dist = house.nearestOpeningDistance(from: generator.position)
        // No opening that leads outside means we do not know where the air gets in, not that none
        // does. Every room then answers "Warning": the app must never read as lower CO just
        // because the openings have not been checked yet.
        let airWayIn = !house.outsideOpenings.isEmpty
        let roomsFirst: [RoomResult] = house.rooms.map { r in
            // the placeholder's own rough 1.4x margin (the real model shows its middle estimate)
            let ppm = SafetyRules.displayPPM((roomPeak[r.id] ?? 0) * 1.4)
            return RoomResult(id: r.id, name: r.name, isBedroom: r.isBedroom, peakPPM: ppm,
                              level: airWayIn ? SafetyRules.level(forPPM: ppm, distance: dist, weather: weather)
                                              : .cantTell,
                              reason: roomReason[r.id] ?? "")
        }.sorted { $0.peakPPM > $1.peakPPM }

        let anyHigher = roomsFirst.contains { $0.level == .higher }
        let anyCantTell = roomsFirst.contains { $0.level == .cantTell }
        let overall: RiskLevel
        if anyHigher {
            overall = .higher
        } else if !airWayIn || roomsFirst.isEmpty || anyCantTell {
            overall = .cantTell                      // no rooms, or no way in we know of: never "lower"
        } else {
            overall = .lower
        }
        // As in the real model: a room is "Lower risk" only when the whole spot is.
        let rooms: [RoomResult] = roomsFirst.map { r in
            guard overall != .lower, r.level == .lower else { return r }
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
                headline = "High risk: \(worstName) could reach \(worstWords) ppm by morning. CO alarms sound at 70."
            } else {
                headline = "High risk: \(worstName) could reach \(worstWords) ppm, over the EPA 8-hour limit of 9."
            }
        case .cantTell:
            if !airWayIn {
                headline = "\(SafetyRules.warningLead) No window, door or vent is marked as leading outside: check the openings on the Scan screen, and keep a CO alarm on."
            } else if weather.windSpeed > SafetyRules.maxWind {
                headline = "\(SafetyRules.warningLead) The wind is stronger than anything the model was trained on. \(SafetyRules.warningAdvice)"
            } else if weather.indoorTempIsOutsideTraining {
                headline = "\(SafetyRules.warningLead) The weather is outside what the model was trained on. \(SafetyRules.warningAdvice)"
            } else if dist < SafetyRules.cpscFloorMeters {
                headline = "\(SafetyRules.warningLead) It is closer than 20 ft to the house. \(SafetyRules.warningAdvice)"
            } else {
                headline = "\(SafetyRules.warningLead) \(SafetyRules.warningAdvice)"
            }
        case .lower:
            headline = "Lower risk for this spot tonight. That is not the same as safe: run a CO alarm."
        }

        return Prediction(rooms: rooms, overall: overall, headline: headline,
                          nearestOpeningMeters: dist, isPlaceholder: true,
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
                    let away = Double(atan2(p.y - hb.midY, p.x - hb.midX))
                    let g = GeneratorPlacement(position: p, exhaustAngle: away)
                    var worst = 0.0
                    for o in house.outsideOpenings {
                        worst = max(worst, outdoorCO(at: o.position, normal: o.outwardNormal, generator: g, weather: weather, blow: blow, q: q) * 0.25 * yearBuilt.leakFactor * 1.4)
                    }
                    let d = house.nearestOpeningDistance(from: p)
                    cells.append(ZoneCell(center: p, level: SafetyRules.level(forPPM: worst, distance: d, weather: weather),
                                          worstPPM: worst))
                }
                x += step
            }
            y += step
        }
        return cells
    }
}
