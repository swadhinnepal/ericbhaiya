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
    /// CPSC: run a generator at least 20 ft from the house. Nothing closer is ever "lower".
    static let cpscFloorMeters = 6.1
    /// Below 3 ft the model was never trained, and the generator is against the wall: "higher" by rule.
    /// Above 10 m/s wind the model was never trained either: refuse ("can't tell").
    static let minDistanceMeters = 0.9
    static let maxWind = 10.0

    static let higherPPM = 70.0     // EPA/CPSC-style alarm territory for hours of exposure
    static let lowerPPM = 9.0       // below WHO 8-hour guideline region

    static func level(forPPM ppm: Double, distance: Double, weather: Weather) -> RiskLevel {
        if distance < minDistanceMeters { return .higher }
        if weather.windSpeed > maxWind { return .cantTell }
        if weather.indoorTempIsOutsideTraining { return .cantTell }   // the model never saw this
        if ppm >= higherPPM { return .higher }
        if distance < cpscFloorMeters { return ppm >= lowerPPM ? .higher : .cantTell }
        return ppm < lowerPPM ? .lower : .cantTell
    }

    /// A ppm number that is safe to show. The screens turn ppm into whole numbers with Int(...),
    /// and Int(NaN) or Int(a number bigger than Int.max) crashes the app, so every prediction's
    /// ppm goes through here first. NaN becomes 0 (and SafetyRules already answers "can't tell"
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
        // does. Every room then answers "can't tell": the app must never read as lower CO just
        // because the openings have not been checked yet.
        let airWayIn = !house.outsideOpenings.isEmpty
        let rooms: [RoomResult] = house.rooms.map { r in
            // cautious margin, like the 90th-percentile model
            let ppm = SafetyRules.displayPPM((roomPeak[r.id] ?? 0) * 1.4)
            return RoomResult(id: r.id, name: r.name, isBedroom: r.isBedroom, peakPPM: ppm,
                              level: airWayIn ? SafetyRules.level(forPPM: ppm, distance: dist, weather: weather)
                                              : .cantTell,
                              reason: roomReason[r.id] ?? "")
        }.sorted { $0.peakPPM > $1.peakPPM }

        let worst = rooms.first
        let anyHigher = rooms.contains { $0.level == .higher }
        let anyCantTell = rooms.contains { $0.level == .cantTell }
        let overall: RiskLevel
        if anyHigher {
            overall = .higher
        } else if !airWayIn || rooms.isEmpty || anyCantTell {
            overall = .cantTell                      // no rooms, or no way in we know of: never "lower"
        } else {
            overall = .lower
        }
        let headline: String
        switch overall {
        case .higher:
            headline = "Higher risk: \(worst?.name ?? "a room") could reach \(Int(worst?.peakPPM ?? 0)) ppm by morning."
        case .cantTell:
            headline = airWayIn
                ? "Can't tell from here. Move the generator farther from the house."
                : "Can't tell: no window, door or vent is marked as leading outside. Check the openings on the Scan screen."
        case .lower:
            headline = "Lower predicted CO for this spot tonight. Still run a CO alarm."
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
        let b = hb.insetBy(dx: -14, dy: -14)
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
