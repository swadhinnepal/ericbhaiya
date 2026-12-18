import Foundation
import CoreML
import CoreGraphics

// MARK: - What the feature builder must provide
//
// The model does not look at the house picture. It looks at a short list of numbers per room
// (distance to the generator, wind, leakiness, ...), listed in model/feature_order.json and explained
// in model/FEATURE_SPEC.md. FeatureBuilder (below) turns the house + generator + weather into those
// numbers with RoomFeatures, the Swift port of pipeline/features.py.

/// Builds the model's input rows. The per-house work (room boxes, outside walls, open windows and
/// doors) is done ONCE by `builder(for:yearBuilt:)`. The function it returns is then cheap to call
/// for every generator spot and wind direction (the yard map calls it for hundreds of spots).
protocol RoomFeatureBuilding {
    /// Returns a function giving one row per room, in house.rooms order. Keys must be exactly the
    /// names in model/feature_order.json. Every value must be a real number: the training data had
    /// no missing values, so a NaN or infinity means a bug in the feature code, and the predictor
    /// refuses to use it. weather.windFromDegrees is a TRUE compass direction; the builder puts it on
    /// the plan with house.planWindFromDegrees(trueFrom:).
    func builder(for house: HouseModel, yearBuilt: YearBuilt) -> (GeneratorPlacement, Weather) -> [[String: Double]]
}

/// The app's feature builder: RoomFeatures' scene for the house, built once, then one row per room.
struct FeatureBuilder: RoomFeatureBuilding {
    func builder(for house: HouseModel, yearBuilt: YearBuilt) -> (GeneratorPlacement, Weather) -> [[String: Double]] {
        let scene = RoomFeatures.scene(for: house)
        let names = RoomFeatures.names
        let leak = yearBuilt.leakFactor
        return { generator, weather in
            let g = RoomFeatures.modelGenerator(position: generator.position, exhaustAngle: generator.exhaustAngle)
            // Model 3.0 was trained on winds from exactly 0 m/s, so calm nights go in as they are.
            let rows = scene.features(genX: g.x, genY: g.y, exhaustDeg: g.exhaustDeg,
                                      windSpeed: weather.windSpeed,
                                      windFromDeg: house.planWindFromDegrees(trueFrom: weather.safeWindFromDegrees),
                                      tempC: weather.outdoorTempC, leakFactor: leak,
                                      indoorTempC: weather.indoorTempC)
            return rows.map { row in
                var named: [String: Double] = [:]
                for (name, value) in zip(names, row) { named[name] = value }
                return named
            }
        }
    }
}

// MARK: - The Core ML model itself (thin wrapper around GenSpotCO.mlmodel)

enum GenSpotModelError: Error, CustomStringConvertible {
    case notInBundle
    case missingFeature(String)
    case notFinite(String)
    case badOutput
    case noDecisionRule

    var description: String {
        switch self {
        case .notInBundle: return "GenSpotCO.mlmodel is not in the app. Drag it into Xcode and tick the GenSpot target."
        case .missingFeature(let n): return "FeatureBuilder did not provide the feature '\(n)'."
        case .notFinite(let n): return "FeatureBuilder gave NaN or infinity for '\(n)'."
        case .badOutput: return "The model returned no 'log_peak_ppm' value."
        case .noDecisionRule: return "The model file has no decision margins or feature ranges (decision_json, feature_ranges_json)."
        }
    }
}

/// Loads GenSpotCO and turns rows of numbers into peak CO in ppm.
///
/// The model answers in "log units": value = log10(peak ppm per 1 kg/h of CO + floor), floor = 0.05 ppm.
/// We undo that:   ppm = (10^value - floor) * kgPerHour
/// (The log base and floor are read from the model file, so a retrained model with other settings still works.)
/// It is per 1 kg/h because CONTAM is linear: twice the CO from the generator means twice the CO indoors.
final class GenSpotCOModel {
    let model: MLModel
    /// Input names in the order the model was trained on (read from the model file itself).
    let featureOrder: [String]
    let ppmFloor: Double
    let logBase10: Bool
    let version: String
    /// Safety multipliers stored in the model file (safety_margin_json, keys like "1" and "0.15").
    /// Read for completeness only: nothing in the app uses them to decide a colour (the shipping rule
    /// below uses m9 only).
    let spotMultipliers: [String: Double]
    let roomMultipliers: [String: Double]
    /// The validated decision rule's margins, by generator size in kg/h (decision_json: m70, m9).
    /// The shipping three-level rule (CoreMLPredictor.spotLevel):
    ///   red    "High risk":  under 3 ft (0.9144 m) from the house outline, or the worst room's
    ///                        MIDDLE estimate (no margin) >= 3 ppm (SafetyRules.redLinePPM = 9 / redTriggerFactor 3);
    ///   green  "Lower risk": >= 6.4 m (20 ft + 0.3 m, SafetyRules.greenMinMeters) from the outline AND worst room x m9 < 9 ppm, features
    ///                        in range, wind <= 10 m/s (plus the opening gates the callers add);
    ///   yellow "Warning":    everything else.
    /// Only m9 is used. m70 (the retired "x m70 >= 70 ppm" red rule) is still read, and must be
    /// present for hasDecisionRule, but decides nothing.
    /// See model/validation/round3_v4/APP_DECISION_RULE_swift.md and three_level_rule.md.
    let m70: [String: Double]
    let m9: [String: Double]
    /// Each feature's training range.
    let featureRanges: [String: ClosedRange<Double>]
    /// For each feature: does a value below / above the training range block a "Lower" answer?
    /// (range_policy_json, model 3.0+.) Out of range never blocks "Higher". A side marked false is
    /// safe to use as is: there CONTAM's CO goes down or stays the same, so the trees over-predict.
    /// Older model files have no policy: then both sides block, as before.
    let rangePolicy: [String: (blockBelow: Bool, blockAbove: Bool)]
    /// A value only counts as out of range if it is beyond min/max by more than this fraction of
    /// (max - min), so float noise at a design bound (a cosine of exactly 1.0) does not block.
    let rangeTolerance: Double
    /// Everything the decision rule needs is in the model file.
    var hasDecisionRule: Bool { !m70.isEmpty && !m9.isEmpty && !featureRanges.isEmpty }

    static let outputName = "log_peak_ppm"

    init(bundle: Bundle = .main) throws {
        // Xcode compiles GenSpotCO.mlmodel into GenSpotCO.mlmodelc when it builds the app.
        guard let url = bundle.url(forResource: "GenSpotCO", withExtension: "mlmodelc") else {
            throw GenSpotModelError.notInBundle
        }
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly          // trees run on the CPU anyway; this avoids GPU/ANE start-up cost
        let loaded = try MLModel(contentsOf: url, configuration: config)
        model = loaded

        // export_coreml.py stored these facts inside the model file, so the app never gets out of step.
        let meta = loaded.modelDescription.metadata
        let extra = meta[.creatorDefinedKey] as? [String: String] ?? [:]
        if let json = extra["feature_order"]?.data(using: .utf8),
           let names = try? JSONDecoder().decode([String].self, from: json) {
            featureOrder = names
        } else {
            featureOrder = loaded.modelDescription.inputDescriptionsByName.keys.sorted()
        }
        ppmFloor = Double(extra["ppm_floor"] ?? "") ?? 0.05
        logBase10 = (extra["log_base"] ?? "10") == "10"
        var margins: [String: [String: Double]] = [:]
        if let text = extra["safety_margin_json"], let data = text.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([String: [String: Double]].self, from: data) {
            margins = decoded
        }
        spotMultipliers = margins["spot"] ?? [:]
        roomMultipliers = margins["room"] ?? [:]
        var decision: [String: Any] = [:]
        if let text = extra["decision_json"], let data = text.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            decision = obj
        }
        m70 = GenSpotCOModel.numberTable(decision["m70"])
        m9 = GenSpotCOModel.numberTable(decision["m9"])
        // feature_ranges_json: {"feature name": [min, max], ...}
        var ranges: [String: ClosedRange<Double>] = [:]
        if let text = extra["feature_ranges_json"], let data = text.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            for (name, value) in obj {
                guard let pair = value as? [Any], pair.count == 2,
                      let lo = (pair[0] as? NSNumber)?.doubleValue,
                      let hi = (pair[1] as? NSNumber)?.doubleValue,
                      lo.isFinite, hi.isFinite, lo <= hi else { continue }
                ranges[name] = lo...hi
            }
        }
        featureRanges = ranges
        // range_policy_json: {"feature name": [blockLowerBelow, blockLowerAbove], ...}
        var policy: [String: (blockBelow: Bool, blockAbove: Bool)] = [:]
        if let text = extra["range_policy_json"], let data = text.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            for (name, value) in obj {
                guard let pair = value as? [Any], pair.count == 2,
                      let below = (pair[0] as? NSNumber)?.boolValue,
                      let above = (pair[1] as? NSNumber)?.boolValue else { continue }
                policy[name] = (below, above)
            }
        }
        rangePolicy = policy
        let tol = Double(extra["range_tolerance_fraction"] ?? "") ?? 0
        rangeTolerance = tol.isFinite && tol >= 0 ? tol : 0
        version = meta[.versionString] as? String ?? "?"
    }

    /// {"1": 67.774, "0.15": 132.271} (the shipped m9) from parsed JSON.
    static func numberTable(_ any: Any?) -> [String: Double] {
        guard let d = any as? [String: Any] else { return [:] }
        var out: [String: Double] = [:]
        for (k, v) in d {
            if let n = (v as? NSNumber)?.doubleValue, n.isFinite { out[k] = n }
        }
        return out
    }

    /// One feature value that stops this spot from being called "Lower".
    struct LowerBlocker {
        let feature: String
        let tooHigh: Bool       // true = above the training range, false = below it (or not a number)
    }

    /// The features of this row that block "Lower": missing or not finite, or beyond the training range
    /// (with the tolerance) on a side the range policy marks as blocking. Mirrors the Python rule.
    func lowerBlockers(_ row: [String: Double]) -> [LowerBlocker] {
        var out: [LowerBlocker] = []
        for name in featureOrder {
            guard let range = featureRanges[name] else { continue }
            guard let v = row[name], v.isFinite else { out.append(LowerBlocker(feature: name, tooHigh: false)); continue }
            let tol = rangeTolerance * (range.upperBound - range.lowerBound)
            let side = rangePolicy[name] ?? (blockBelow: true, blockAbove: true)
            if v < range.lowerBound - tol && side.blockBelow { out.append(LowerBlocker(feature: name, tooHigh: false)) }
            if v > range.upperBound + tol && side.blockAbove { out.append(LowerBlocker(feature: name, tooHigh: true)) }
        }
        return out
    }

    /// True when nothing in this row stops a "Lower" answer.
    func allowsLower(_ row: [String: Double]) -> Bool {
        lowerBlockers(row).isEmpty
    }

    /// Plain words for the first feature (in model order) that blocks "Lower", over all rooms.
    func lowerBlockedReason(rows: [[String: Double]]) -> String? {
        var first: LowerBlocker?
        for row in rows {
            if let b = lowerBlockers(row).first { first = b; break }
        }
        guard let b = first else { return nil }
        // Held to 0...1,000,000 so a broken range in the model file can't trap Int(...).
        let top = featureRanges[b.feature].map { Int(min(max($0.upperBound, 0), 1_000_000).rounded()) }
        switch b.feature {
        case "f_gen_dist_house_m", "f_gen_dist_room_m":
            return "the generator is closer to the house than anything the model learned from"
        case "f_gen_dist_open_win_m":
            return "the generator is right next to an open window or door"
        case "f_temp_diff_c":
            return "inside is colder than outside, which the model never learned from"
        case "f_house_n_rooms":
            return b.tooHigh ? "this house has more rooms than any house the model learned from (up to \(top ?? 15))"
                             : "the scan has no usable rooms"
        case "f_house_volume_m3", "f_house_ext_wall_len_m", "f_house_height_m":
            return b.tooHigh ? "this house is bigger than any house the model learned from"
                             : "this house is smaller than any house the model learned from"
        case "f_room_area_m2", "f_room_volume_m3", "f_room_ext_wall_len_m":
            return b.tooHigh ? "a room is bigger than any room the model learned from"
                             : "a room is smaller than any room the model learned from"
        case "f_room_floor_z_m":
            return "a room is on a floor the model never learned from"
        case "f_house_n_open_win", "f_house_open_win_area_m2", "f_room_open_win_area_m2":
            return "more windows and doors are open than the model learned from (up to \(Int(min(max(featureRanges["f_house_n_open_win"]?.upperBound ?? 6, 0), 1_000_000))))"
        case "f_leak_factor":
            return "the house is leakier than any house the model learned from"
        default:
            if b.feature.hasPrefix("f_plume") {
                return "the CO outside is higher than anything the model learned from"
            }
            return "this spot is outside what the model learned from"
        }
    }

    /// Predict for many rows at once (one row per room, or per room per yard cell). Returns the model's log10 values.
    func logPeak(rows: [[String: Double]]) throws -> [Double] {
        // No rows (a plan with no rooms): nothing to ask, and Core ML is never handed an empty batch.
        guard !rows.isEmpty else { return [] }
        let providers: [MLFeatureProvider] = try rows.map { row -> MLFeatureProvider in
            var dict: [String: MLFeatureValue] = [:]
            for name in featureOrder {
                guard let v = row[name] else { throw GenSpotModelError.missingFeature(name) }
                guard v.isFinite else { throw GenSpotModelError.notFinite(name) }
                // XGBoost compares numbers as 32-bit Floats. Rounding here makes Core ML take exactly the
                // same branch at every split, even when a value sits right on a threshold.
                dict[name] = MLFeatureValue(double: Double(Float(v)))
            }
            return try MLDictionaryFeatureProvider(dictionary: dict)
        }
        let batch = try model.predictions(from: MLArrayBatchProvider(array: providers),
                                          options: MLPredictionOptions())
        return try (0..<batch.count).map { i -> Double in
            guard let v = batch.features(at: i).featureValue(for: Self.outputName)?.doubleValue else {
                throw GenSpotModelError.badOutput
            }
            return v
        }
    }

    /// Same, for a row given as plain numbers in feature_order.json order.
    /// A value that isn't a real number (NaN or infinite) throws notFinite, like logPeak(rows:):
    /// garbage in never gives an answer (so never green).
    func logPeak(vector: [Double]) throws -> Double {
        precondition(vector.count == featureOrder.count, "expected \(featureOrder.count) features")
        for (name, v) in zip(featureOrder, vector) where !v.isFinite {
            throw GenSpotModelError.notFinite(name)
        }
        let row = Dictionary(uniqueKeysWithValues: zip(featureOrder, vector))
        return try logPeak(rows: [row])[0]
    }

    /// Pick the multiplier for this generator size. Sizes not in the table get the largest one (most cautious).
    /// Never below 1, so a margin can only add caution.
    func multiplier(_ table: [String: Double], kgPerHour: Double) -> Double {
        if let hit = table.first(where: { abs((Double($0.key) ?? -1) - kgPerHour) < 1e-6 }) {
            return max(1, hit.value)
        }
        return max(1, table.values.max() ?? 1)
    }

    /// Undo the log and scale to this generator:  ppm = (10^value - floor) * kgPerHour
    /// A broken model file could answer with a huge number, and 10^huge is infinity, which would
    /// crash the screens that print the ppm. displayPPM keeps it a real, printable number.
    /// A model output that is NaN or minus infinity gives NaN ("unknown", PPMText.isUnknown):
    /// 10^-infinity is 0 ppm, which would read as "under 1 ppm" (and could even be green).
    func ppm(fromLog value: Double, kgPerHour: Double) -> Double {
        if value.isNaN || value == -.infinity { return .nan }
        let perKg = (logBase10 ? pow(10, value) : exp(value)) - ppmFloor
        // tiny negatives are rounding noise, not "negative CO". NaN stays NaN ("unknown"):
        // max(0, .nan) is 0, which would read as low CO (and could even be green).
        return SafetyRules.displayPPM((perKg.isNaN ? perKg : max(0, perKg)) * kgPerHour)
    }
}

// MARK: - The predictor the app uses

/// The trained surrogate model: thousands of NIST CONTAM runs squeezed into a few hundred small decision trees.
/// Every answer still goes through SafetyRules, which can only make the answer more cautious.
struct CoreMLPredictor: COPredictor {
    let coModel: GenSpotCOModel
    let featureBuilder: any RoomFeatureBuilding
    /// Size of the yard grid for the green-zone map, metres (same as the placeholder).
    var zoneStep: CGFloat = 1.5
    /// False for the hourly History checks: rooms only, no yard map (see predictRooms).
    var computesZone = true
    /// The last forecast yard map (forecastZone). A class, so it is kept between calls; copies of
    /// this predictor share it. Only touched when computesZone is true (never by hourly checks).
    /// Not for use from two threads at once (nor is the Core ML model): the app calls the
    /// predictor only through PredictionWorker, which runs one prediction at a time.
    private let forecastZoneCache = ForecastZoneCache()

    init(featureBuilder: any RoomFeatureBuilding, bundle: Bundle = .main) throws {
        self.coModel = try GenSpotCOModel(bundle: bundle)
        self.featureBuilder = featureBuilder
    }

    /// An already loaded model with another feature builder (tests: a builder that counts or
    /// changes the rows the model gets). Its yard-map cache is its own.
    init(coModel: GenSpotCOModel, featureBuilder: any RoomFeatureBuilding) {
        self.coModel = coModel
        self.featureBuilder = featureBuilder
    }

    func predict(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                 yearBuilt: YearBuilt, generatorType: GeneratorType, generatorSize: GeneratorSize) -> Prediction {
        predict(house: house, generator: generator, weather: weather, mapHours: [],
                yearBuilt: yearBuilt, generatorType: generatorType, generatorSize: generatorSize)
    }

    /// The spot is worked out with `weather` (AppState passes the spot's own worst forecast hour).
    /// The yard map is then made the worst of `weather` and every other hour in `mapHours`
    /// (worstZone), so a square is green only if it is green in every hour.
    ///
    /// With north unknown the map stays the 8-direction worst case for `weather` only: it is never
    /// green there anyway (so SUGGESTED SPOT is never offered), and 8 directions x 8 hours would be 16
    /// normal maps' work on every tap. zoneHours stays 1, so the screen names that one hour.
    ///
    /// The GreenGates (Services/GreenGates.swift) come after every older rule and can only turn a
    /// "lower" spot or square into "Warning": untested house, garage question, a forecast hour with
    /// wind but no direction (the spot then takes the worst of 8 directions for that hour), both
    /// ends of the indoor temperature range when none was entered (High risk if an end reaches
    /// SafetyRules.redLinePPM), the wind turned through its uncertainty band in every hour, and last the wind-shadow
    /// check (WindShadowGate: generator downwind of the whole house, a window or door open). A spot placed in AR
    /// (generator.positionUncertaintyMeters) needs 7.4 m, not 6.4 m, from the outline for green. The map, with or without other
    /// hours, is worked out by forecastZone and kept between taps.
    func predict(house: HouseModel, generator: GeneratorPlacement, weather: Weather, mapHours: [Weather],
                 yearBuilt: YearBuilt, generatorType: GeneratorType, generatorSize: GeneratorSize) -> Prediction {
        // kg/h of CO for this type AND size: the one number every path below scales by.
        let q = Emission.coKgPerHour(type: generatorType, size: generatorSize)
        do {
            let makeRows = featureBuilder.builder(for: house, yearBuilt: yearBuilt)
            guard house.isNorthKnown else {
                // North unknown: the forecast's wind direction can't be put on the plan, so predict
                // 8 directions and keep the worst, never saying "lower" (NorthSafety explains why).
                // The yard map gets bigger squares, so 8 of them cost about twice one normal map.
                let coarse = zoneStep * NorthSafety.zoneStepFactor
                let runs = try NorthSafety.sweepWeathers(weather).map {
                    try predictOrThrow(house: house, generator: generator, weather: $0,
                                       yearBuilt: yearBuilt, kgPerHour: q, zoneStep: coarse,
                                       directionHours: nil, makeRows: makeRows)
                }
                return NorthSafety.worstCase(of: runs, house: house, generator: generator)
            }
            let others = CoreMLPredictor.otherHours(mapHours, besides: weather)
            let hoursCovered = mapHours.contains(weather) ? mapHours.count : mapHours.count + 1
            // The spot (rooms only). The yard map doesn't depend on where the generator is, so it is
            // worked out separately below and kept between taps (forecastZone).
            var roomsOnly = self
            roomsOnly.computesZone = false
            let spot: Prediction
            if GreenGates.directionIsMissing(weather) {
                // Gate 3: the spot's own forecast hour has wind but no direction. Like unknown north
                // for this hour: the worst of 8 directions, never "lower" (NorthSafety). The yard
                // map below still covers every hour (forecastZone sweeps such hours too).
                let runs = try NorthSafety.sweepWeathers(weather).map {
                    try roomsOnly.predictOrThrow(house: house, generator: generator, weather: $0,
                                                 yearBuilt: yearBuilt, kgPerHour: q, zoneStep: zoneStep,
                                                 directionHours: nil, makeRows: makeRows)
                }
                spot = NorthSafety.worstCase(of: runs, house: house, generator: generator,
                                             cause: .directionMissing)
            } else {
                // The spot with its own worst hour; "lower" also has to hold with the wind turned
                // through its uncertainty band in every hour (GreenGates, gate 2).
                spot = try roomsOnly.predictOrThrow(house: house, generator: generator, weather: weather,
                                                    yearBuilt: yearBuilt, kgPerHour: q,
                                                    zoneStep: zoneStep, directionHours: [weather] + others,
                                                    makeRows: makeRows)
            }
            guard computesZone else { return spot }
            // The yard map for every hour (one hour: example weather, set by hand, or a single
            // forecast hour). Kept between taps while its inputs stay the same.
            let map = forecastZone(house: house, hours: [weather] + others, yearBuilt: yearBuilt,
                                   kgPerHour: q, makeRows: makeRows)
            return Prediction(rooms: spot.rooms, overall: spot.overall, headline: spot.headline,
                              nearestOpeningMeters: spot.nearestOpeningMeters,
                              isPlaceholder: spot.isPlaceholder, openingIntensity: spot.openingIntensity,
                              zone: map.zone, zoneHours: map.allHours ? hoursCovered : 1,
                              greenGateReason: spot.greenGateReason, sweptWind: spot.sweptWind)
        } catch {
            // A safety app must not quietly switch to another formula. Say plainly that it can't tell.
            // The error's own text (it can be an instruction for the developer, in Xcode terms) goes
            // to the console only; the person sees a plain sentence.
            print("CoreMLPredictor failed: \(error)")
            // Not a rating: didNotRun tells Results to show no level badge (just didNotRunReason)
            // and AppState never to save it to History. .cantTell only so nothing reads it as green.
            return CoreMLPredictor.didNotRunPrediction(
                nearestOpeningMeters: house.nearestOpeningDistance(from: generator.position))
        }
    }

    /// The plain sentence shown when the model throws while working out a spot (the error itself
    /// is only printed to the console). No level and no ppm: Results shows it with no badge.
    static let didNotRunReason = "Heme couldn't work out this spot. Treat it as Warning: CO could still reach dangerous levels. Try again or move it."

    /// What predict(...) returns when the model throws: no rooms, no map, no rating (didNotRun).
    static func didNotRunPrediction(nearestOpeningMeters: Double) -> Prediction {
        Prediction(rooms: [], overall: .cantTell, headline: didNotRunReason,
                   nearestOpeningMeters: nearestOpeningMeters, isPlaceholder: false,
                   openingIntensity: [:], zone: [], didNotRun: true)
    }

    /// Rooms only: the same room answers as predict(...), but the yard map is skipped.
    func predictRooms(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                      yearBuilt: YearBuilt, generatorType: GeneratorType, generatorSize: GeneratorSize) -> Prediction {
        var roomsOnly = self
        roomsOnly.computesZone = false
        return roomsOnly.predict(house: house, generator: generator, weather: weather,
                                 yearBuilt: yearBuilt, generatorType: generatorType, generatorSize: generatorSize)
    }

    /// `directionHours`: the hours whose wind-direction band a "lower" spot must also pass
    /// (GreenGates, gate 2): `weather` and every other forecast hour. nil for runs that can never be
    /// green anyway (the 8-direction sweeps): then only the cheap gates run.
    private func predictOrThrow(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                                yearBuilt: YearBuilt, kgPerHour q: Double,
                                zoneStep step: CGFloat, directionHours: [Weather]?,
                                makeRows: (GeneratorPlacement, Weather) -> [[String: Double]]) throws -> Prediction {
        guard coModel.hasDecisionRule else { throw GenSpotModelError.noDecisionRule }
        let m9 = coModel.multiplier(coModel.m9, kgPerHour: q)
        let outline = house.distanceToOutline(from: generator.position)

        // 1. One row of features per room, 2. the model, 3. undo the log, scale to this generator.
        let rows = makeRows(generator, weather)
        guard rows.count == house.rooms.count else { throw GenSpotModelError.badOutput }
        let logs = try coModel.logPeak(rows: rows)
        let ppms = logs.map { coModel.ppm(fromLog: $0, kgPerHour: q) }
        let inRange = rows.allSatisfy { coModel.allowsLower($0) }
        // Wind-shadow check (WindShadowGate, caution only): the generator downwind of every room,
        // wind at least 0.5 m/s, a window or door open. It is applied last (in spotGateReason), so
        // every older rule and gate still runs exactly as before: red can't change, and neither
        // can gate 6's High risk.
        let windShadow = WindShadowGate.blocks(rows: rows)

        // 4. The validated rule for the whole spot. With nothing marked as leading outside we do not
        // know where air gets in, so the answer can't be "lower" (the same rule as the placeholder).
        // And while any opening is still unchecked (RoomPlan can't tell an archway from a door to
        // the outside), we don't know the real ways in either: no "lower" until they are confirmed.
        let airWayIn = !house.outsideOpenings.isEmpty
        let openingsConfirmed = house.unlabeledOpenings.isEmpty
        // A spot placed in AR may really be up to positionUncertaintyMeters (1 m) from where the plan
        // puts it, so its green floor is that much farther out (SafetyRules.greenFloorMeters).
        let drift = generator.positionUncertaintyMeters
        var overall: RiskLevel = house.rooms.isEmpty ? .cantTell
            : CoreMLPredictor.spotLevel(roomPPMs: ppms, distanceToOutline: outline, weather: weather,
                                        m9: m9, featuresInRange: inRange, positionUncertaintyMeters: drift)
        // Kept from Lower risk only by that AR margin: the same spot set on the plan would be green here.
        let blockedByDrift = overall == .cantTell && !house.rooms.isEmpty
            && CoreMLPredictor.spotLevel(roomPPMs: ppms, distanceToOutline: outline, weather: weather,
                                         m9: m9, featuresInRange: inRange) == .lower
        let blockedOnlyByOpenings = overall == .lower && airWayIn && !openingsConfirmed
        if overall == .lower && (!airWayIn || !openingsConfirmed) { overall = .cantTell }
        // 5. GreenGates (caution only, after every rule above): a spot that is still "lower" becomes
        // "Warning" when the house is unlike the tested ones, the garage question isn't settled, an
        // hour has wind but no direction, the spot doesn't stay lower at both ends of the indoor
        // temperature range (when none was entered), or it doesn't stay lower with the wind turned
        // through its uncertainty band. The first gate that blocks gives the reason. An indoor
        // temperature end that is itself High risk makes the spot High risk (redEnd, merged below).
        // Last, when no older gate blocks: the wind-shadow check, for this weather, each indoor
        // temperature end and each turned wind (WindShadowGate.reason).
        var gateReason: String?
        var redEnd: Weather?
        if overall == .lower {
            let gate = spotGateReason(house: house, generator: generator, weather: weather,
                                      hours: directionHours, outline: outline, m9: m9,
                                      kgPerHour: q, windShadow: windShadow, makeRows: makeRows)
            gateReason = gate.reason
            redEnd = gate.redEnd
            if gateReason != nil { overall = .cantTell }
        } else if blockedByDrift && airWayIn && openingsConfirmed {
            // A house question that blocks green anyway is named first (it needs no model run).
            gateReason = GreenGates.houseBlock(house: house) ?? SafetyRules.arDriftReason
        }

        // Rooms: the raw (middle) estimate. A room is "High risk" (red) when its own estimate reaches
        // 3 ppm (SafetyRules.redLinePPM: a third of Heme's 9 ppm cautious line, set from EPA's 8-hour
        // outdoor air standard, because the estimate can be several times too low), or when
        // the whole spot is red by the 3 ft rule. It is
        // "Lower risk" only when the whole spot is: never a room-by-room "lower"
        // (model/validation/round3_v4/APP_DECISION_RULE_swift.md and three_level_rule.md).
        // Otherwise "Warning".
        let redByDistance = outline < SafetyRules.minDistanceMeters
        let roomResults: [RoomResult] = zip(house.rooms, ppms).map { pair -> RoomResult in
            let (room, ppm) = pair
            let level: RiskLevel
            if overall == .lower {
                level = .lower
            } else if (ppm.isFinite && ppm >= SafetyRules.redLinePPM) || (overall == .higher && redByDistance) {
                level = .higher
            } else {
                level = .cantTell
            }
            return RoomResult(id: room.id, name: room.name, isBedroom: room.isBedroom, peakPPM: ppm,
                              level: level,
                              reason: reason(for: room, house: house, generator: generator, weather: weather))
        }
        // Unknown rooms first, then the highest ppm (SafetyRules.roomsWorstFirst): rooms.first is the worst.
        let rooms = SafetyRules.roomsWorstFirst(roomResults)

        let worst = rooms.first
        let worstName = worst?.name ?? "a room"
        let worstWords = SafetyRules.ppmWords(worst?.peakPPM ?? 0)
        let headline: String
        switch overall {
        case .higher:
            if redByDistance {
                // Decided by the rule, not the model: it was never trained this close to the house.
                headline = "High risk: the generator is right against the house. Move it at least 20 ft away, exhaust pointed away."
            } else if (worst?.peakPPM ?? 0) >= SafetyRules.higherPPM {
                headline = "High risk: \(worstName) could reach \(worstWords) ppm within 8 hours of running. \(SafetyRules.alarmLevelWords) Don't run it here: try a spot farther from the house, exhaust pointed away."
            } else {
                // The middle estimate, never a number multiplied by a safety margin.
                headline = SafetyRules.highRiskEstimateHeadline(room: worstName, ppm: worst?.peakPPM ?? 0)
                    + " Try a spot farther from the house, exhaust pointed away."
            }
        case .cantTell:
            if let why = gateReason {
                // The downwind check has its own ending: moving farther out on the same side can't clear it.
                headline = why == WindShadowGate.reason
                    ? WindShadowGate.headline(distanceToOutline: outline)
                    : GreenGates.headline(reason: why, distanceToOutline: outline)
            } else if !airWayIn {
                headline = SafetyRules.noOutsideOpeningHeadline(distanceToOutline: outline)
            } else if blockedOnlyByOpenings {
                headline = "\(SafetyRules.warningLead) \(SafetyRules.confirmOpeningsReason)"
            } else if weather.windSpeed > SafetyRules.maxWind {
                headline = "\(SafetyRules.warningLead) The wind is stronger than anything the model was trained on. \(SafetyRules.adviceForWarning(distanceToOutline: outline))"
            } else if GreenGates.temperatureIsImpossible(weather) {
                headline = GreenGates.headline(reason: GreenGates.impossibleTempReason, distanceToOutline: outline)
            } else if let why = coModel.lowerBlockedReason(rows: rows) {
                headline = "\(SafetyRules.warningLead) \(why.prefix(1).uppercased() + why.dropFirst()). \(SafetyRules.adviceForWarning(distanceToOutline: outline))"
            } else if outline < SafetyRules.cpscFloorMeters {
                headline = "\(SafetyRules.warningLead) It is closer than 20 ft to the house. \(SafetyRules.warningAdviceUnder20ft)"
            } else if !openingsConfirmed {
                headline = "\(SafetyRules.warningLead) \(SafetyRules.confirmOpeningsReason)"
            } else {
                headline = "\(SafetyRules.warningLead) \(SafetyRules.adviceForWarning(distanceToOutline: outline))"
            }
        case .lower:
            headline = SafetyRules.lowerHeadline
        }

        // For the drawing: colour each opening by its room's predicted CO (0...1, 400 ppm = full red).
        var intensity: [UUID: Double] = [:]
        let ppmByRoom = Dictionary(uniqueKeysWithValues: rooms.map { ($0.id, $0.peakPPM) })
        for o in house.outsideOpenings {
            if let r = house.room(for: o) { intensity[o.id] = min(1, (ppmByRoom[r.id] ?? 0) / 400) }
        }

        let rawZone: [ZoneCell] = computesZone
            ? ((try? zoneGrid(house: house, weather: weather, yearBuilt: yearBuilt,
                              kgPerHour: q, step: step, makeRows: makeRows)) ?? [])
            : []
        let zone = gatedZone(rawZone, house: house, hours: directionHours ?? [weather],
                             sweepDirections: directionHours != nil, kgPerHour: q, makeRows: makeRows)

        let answer = Prediction(rooms: rooms, overall: overall, headline: headline,
                                nearestOpeningMeters: house.nearestOpeningDistance(from: generator.position),
                                isPlaceholder: false, openingIntensity: intensity, zone: zone,
                                greenGateReason: gateReason)
        guard let end = redEnd else { return answer }
        // An indoor-temperature end is High risk (SafetyRules.redLinePPM or more): the answer is the worst of the two
        // (PredictionWorkflow.worstOfVariants, as for a wind range): that end's High risk, each room
        // its most serious level and highest ppm. Rooms only; this answer's map is kept. If that
        // run fails, the Warning above stands.
        var endOnly = self
        endOnly.computesZone = false
        guard let endRun = try? endOnly.predictOrThrow(house: house, generator: generator, weather: end,
                                                       yearBuilt: yearBuilt, kgPerHour: q, zoneStep: step,
                                                       directionHours: nil, makeRows: makeRows),
              let worst = PredictionWorkflow.worstOfVariants([answer, endRun]) else { return answer }
        return Prediction(rooms: worst.rooms, overall: worst.overall, headline: worst.headline,
                          nearestOpeningMeters: answer.nearestOpeningMeters, isPlaceholder: false,
                          openingIntensity: worst.openingIntensity, zone: zone,
                          greenGateReason: worst.overall == .higher ? nil : gateReason)
    }

    /// The first GreenGates reason that stops this spot (already "lower" by every other rule) from
    /// being Lower risk, or nil. Gates in order: 1 untested house, 4 garage, 3 an hour with no wind
    /// direction, 6 the indoor-temperature ends (GreenGates.indoorTempEnds: only when no indoor
    /// temperature was entered; both ends of every hour in `hours`, rooms only, one batch; the spot
    /// must be "lower" at each), 2 the wind turned through its band (GreenGates.shiftedWeathers) for
    /// every hour in `hours`: rooms only, all turned weathers in one batch, and the spot must be
    /// "lower" (the same spotLevel) every time. `hours` nil: gates 6 and 2 are skipped (runs that
    /// are never green). If the model fails here, the answer is not "lower" (that gate's reason).
    /// `redEnd`: an indoor-temperature end at which the spot is High risk (SafetyRules.redLinePPM or more), the
    /// spot's own hour first; the caller then takes the worst (reason is indoorTempReason).
    /// Last comes the wind-shadow check (WindShadowGate): only when none of the gates above
    /// blocks, so the spot would be Lower risk without it. It blocks when the pattern holds for
    /// the spot's own rows (`windShadow`), for an indoor-temperature end or for a turned wind
    /// (each read from the rows the model got). The levels above are worked out without it, so
    /// the older reasons and redEnd are exactly what they were.
    private func spotGateReason(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                                hours: [Weather]?, outline: Double, m9: Double, kgPerHour q: Double,
                                windShadow ownShadow: Bool,
                                makeRows: (GeneratorPlacement, Weather) -> [[String: Double]])
        -> (reason: String?, redEnd: Weather?) {
        if let why = GreenGates.houseBlock(house: house) { return (why, nil) }
        if GreenGates.temperatureIsImpossible(weather)
            || (hours ?? []).contains(where: { GreenGates.temperatureIsImpossible($0) }) {
            return (GreenGates.impossibleTempReason, nil)
        }
        if GreenGates.directionIsMissing(weather) || GreenGates.anyDirectionMissing(hours ?? []) {
            return (GreenGates.missingDirectionReason, nil)
        }
        guard let hours = hours else { return (ownShadow ? WindShadowGate.reason : nil, nil) }
        let n = house.rooms.count
        var shadow = ownShadow
        // Gate 6: the indoor temperature wasn't entered, so the features used the middle of the
        // range training drew it from. Green has to hold at both ends too (2 runs per hour).
        let ends = GreenGates.indoorTempEnds(of: hours)
        if !ends.isEmpty {
            guard let run = spotLevels(house: house, generator: generator, weathers: ends, outline: outline,
                                       m9: m9, kgPerHour: q, makeRows: makeRows) else {
                return (GreenGates.indoorTempReason, nil)
            }
            let levels = run.levels
            switch GreenGates.levelAfterIndoorTempEnds(levels) {
            case .lower:
                if run.windShadow.contains(true) { shadow = true }
            case .higher:
                let red = ends.indices.filter { levels[$0] == .higher }
                let own = GreenGates.indoorTempEnds(weather)
                let pick = red.first(where: { own.contains(ends[$0]) }) ?? red[0]
                return (GreenGates.indoorTempReason, ends[pick])
            case .cantTell:
                return (GreenGates.indoorTempReason, nil)
            }
        }
        let turned = GreenGates.shiftedWeathers(hours, northAccuracyDeg: GreenGates.northErrorDeg(house: house))
        guard !turned.isEmpty else { return (shadow ? WindShadowGate.reason : nil, nil) }
        guard n > 0 else { return (GreenGates.windShiftReason, nil) }
        var rows: [[String: Double]] = []
        rows.reserveCapacity(turned.count * n)
        var inRange: [Bool] = []
        inRange.reserveCapacity(turned.count)
        for w in turned {
            let r = makeRows(generator, w)
            guard r.count == n else { return (GreenGates.windShiftReason, nil) }
            inRange.append(r.allSatisfy { coModel.allowsLower($0) })
            if WindShadowGate.blocks(rows: r) { shadow = true }
            rows.append(contentsOf: r)
        }
        guard let logs = try? coModel.logPeak(rows: rows), logs.count == rows.count else {
            return (GreenGates.windShiftReason, nil)
        }
        for (k, w) in turned.enumerated() {
            let roomPPMs = logs[(k * n)..<((k + 1) * n)].map { coModel.ppm(fromLog: $0, kgPerHour: q) }
            let level = CoreMLPredictor.spotLevel(roomPPMs: roomPPMs, distanceToOutline: outline, weather: w,
                                                  m9: m9, featuresInRange: inRange[k],
                                                  positionUncertaintyMeters: generator.positionUncertaintyMeters)
            if level != .lower { return (GreenGates.windShiftReason, nil) }
        }
        // Lower risk by every older rule and gate: only the wind-shadow check can still say no.
        return (shadow ? WindShadowGate.reason : nil, nil)
    }

    /// The spot's level (spotLevel, with the spot's own position uncertainty) for each weather in
    /// `ws`: rooms only, all in one batch through the model. nil when there are no rooms, a row
    /// count is wrong or the model fails (then the caller allows no green).
    /// `windShadow`: for each weather, whether the wind-shadow check blocks its rows
    /// (WindShadowGate.blocks). The levels are worked out without that check; the caller applies it.
    private func spotLevels(house: HouseModel, generator: GeneratorPlacement, weathers ws: [Weather],
                            outline: Double, m9: Double, kgPerHour q: Double,
                            makeRows: (GeneratorPlacement, Weather) -> [[String: Double]])
        -> (levels: [RiskLevel], windShadow: [Bool])? {
        let n = house.rooms.count
        guard n > 0 else { return nil }
        var rows: [[String: Double]] = []
        rows.reserveCapacity(ws.count * n)
        var inRange: [Bool] = []
        inRange.reserveCapacity(ws.count)
        var shadow: [Bool] = []
        shadow.reserveCapacity(ws.count)
        for w in ws {
            let r = makeRows(generator, w)
            guard r.count == n else { return nil }
            inRange.append(r.allSatisfy { coModel.allowsLower($0) })
            shadow.append(WindShadowGate.blocks(rows: r))
            rows.append(contentsOf: r)
        }
        guard let logs = try? coModel.logPeak(rows: rows), logs.count == rows.count else { return nil }
        let levels: [RiskLevel] = ws.indices.map { k in
            let roomPPMs = logs[(k * n)..<((k + 1) * n)].map { coModel.ppm(fromLog: $0, kgPerHour: q) }
            return CoreMLPredictor.spotLevel(roomPPMs: roomPPMs, distanceToOutline: outline, weather: ws[k],
                                             m9: m9, featuresInRange: inRange[k],
                                             positionUncertaintyMeters: generator.positionUncertaintyMeters)
        }
        return (levels: levels, windShadow: shadow)
    }

    /// The GreenGates on a finished yard map. Caution only: a green square can become Warning (or
    /// High risk by gate 6), nothing else changes (red stays red, ppm stays as it was).
    ///   Gates 1 and 4 (the house) and 3 (an hour in `hours` with no direction), and an hour with
    ///   a temperature no weather has (GreenGates.temperatureIsImpossible): no square is green.
    ///   Gate 6 (`sweepDirections`, no indoor temperature entered): each square still green is worked
    ///   out again at both ends of the indoor temperature range for every hour; green only if green
    ///   at both, High risk if an end is High risk (the only way a gate here adds red), else Warning.
    ///   Gate 2 (`sweepDirections`): each square still green is worked out again with the wind
    ///   turned through its band (GreenGates.shiftedWeathers) for every hour in `hours`, with the
    ///   same exhaust direction (HouseModel.awayExhaustAngle) and the same rule (spotLevel), and
    ///   stays green only if it is green every time. Only the squares still green go through the
    ///   model, one batch per turned weather, the biggest turns first, so a square that fails
    ///   drops out early. If the model fails, no square stays green.
    ///   Wind-shadow check (WindShadowGate), always: a square is not green when the check blocks its
    ///   rows at an indoor-temperature end (noted in gate 6's loop, applied after it), at a turned
    ///   wind (gate 2's loop, which can only make Warning), or in any hour of `hours` itself
    ///   (windShadowCapped, last). Gate 6 therefore works out every square and every end it did
    ///   before, so red stays exactly as it was. Every yard map goes through here.
    private func gatedZone(_ cells: [ZoneCell], house: HouseModel, hours: [Weather], sweepDirections: Bool,
                           kgPerHour q: Double,
                           makeRows: (GeneratorPlacement, Weather) -> [[String: Double]]) -> [ZoneCell] {
        guard cells.contains(where: { $0.level == .lower }) else { return cells }
        func noGreen(_ c: [ZoneCell]) -> [ZoneCell] {
            c.map { $0.level == .lower ? ZoneCell(center: $0.center, level: .cantTell, worstPPM: $0.worstPPM) : $0 }
        }
        if GreenGates.houseBlock(house: house) != nil || GreenGates.anyDirectionMissing(hours)
            || hours.contains(where: { GreenGates.temperatureIsImpossible($0) }) {
            return noGreen(cells)
        }
        guard sweepDirections else {
            return windShadowCapped(cells, house: house, hours: hours, makeRows: makeRows)
        }
        let n = house.rooms.count
        guard n > 0 else { return noGreen(cells) }
        let hb = house.bounds
        let m9 = coModel.multiplier(coModel.m9, kgPerHour: q)
        var out = cells
        // Gate 6: no indoor temperature entered. Each square still green is worked out again with the
        // indoor temperature at each end of its range, for every hour (one batch per end, green
        // squares only). Green stays only if green at both ends; an end that is High risk (SafetyRules.redLinePPM
        // or more) makes the square High risk (the worst is taken, as for a wind range); else Warning.
        var shadowedAtEnd = Set<Int>()
        for w in GreenGates.indoorTempEnds(of: hours) {
            let green: [Int] = out.indices.filter { out[$0].level == .lower }
            if green.isEmpty { break }
            var rows: [[String: Double]] = []
            rows.reserveCapacity(green.count * n)
            var inRange: [Bool] = []
            inRange.reserveCapacity(green.count)
            for i in green {
                let p = out[i].center
                let g = GeneratorPlacement(position: p, exhaustAngle: HouseModel.awayExhaustAngle(at: p, from: hb))
                let r = makeRows(g, w)
                guard r.count == n else { return noGreen(out) }
                inRange.append(r.allSatisfy { coModel.allowsLower($0) })
                // Wind-shadow check: only noted here and applied after this loop, so every end
                // is still worked out for every square it was before (a later end can make a
                // square High risk, and that must not be lost).
                if WindShadowGate.blocks(rows: r) { shadowedAtEnd.insert(i) }
                rows.append(contentsOf: r)
            }
            guard let logs = try? coModel.logPeak(rows: rows), logs.count == rows.count else {
                return noGreen(out)
            }
            for (k, i) in green.enumerated() {
                let roomPPMs = logs[(k * n)..<((k + 1) * n)].map { coModel.ppm(fromLog: $0, kgPerHour: q) }
                let worst = SafetyRules.worstPPM(roomPPMs)
                let level = CoreMLPredictor.spotLevel(roomPPMs: roomPPMs,
                                                      distanceToOutline: house.distanceToOutline(from: out[i].center),
                                                      weather: w, m9: m9, featuresInRange: inRange[k])
                let old = out[i]
                if level == .higher {
                    out[i] = ZoneCell(center: old.center, level: .higher, worstPPM: SafetyRules.worstPPM([old.worstPPM ?? worst, worst]))
                } else if level != .lower {
                    out[i] = ZoneCell(center: old.center, level: .cantTell, worstPPM: old.worstPPM)
                }
            }
        }
        // Wind-shadow check at the indoor-temperature ends: a square still green is not green.
        for i in shadowedAtEnd where out[i].level == .lower {
            out[i] = ZoneCell(center: out[i].center, level: .cantTell, worstPPM: out[i].worstPPM)
        }
        let turned = GreenGates.shiftedWeathers(hours, northAccuracyDeg: GreenGates.northErrorDeg(house: house))
        for w in turned {
            let green: [Int] = out.indices.filter { out[$0].level == .lower }
            if green.isEmpty { break }
            var rows: [[String: Double]] = []
            rows.reserveCapacity(green.count * n)
            var inRange: [Bool] = []
            inRange.reserveCapacity(green.count)
            for i in green {
                let p = out[i].center
                let g = GeneratorPlacement(position: p, exhaustAngle: HouseModel.awayExhaustAngle(at: p, from: hb))
                let r = makeRows(g, w)
                guard r.count == n else { return noGreen(out) }
                // The wind-shadow check too. This loop can only turn green into Warning, never red.
                inRange.append(r.allSatisfy { coModel.allowsLower($0) } && !WindShadowGate.blocks(rows: r))
                rows.append(contentsOf: r)
            }
            guard let logs = try? coModel.logPeak(rows: rows), logs.count == rows.count else {
                return noGreen(out)
            }
            for (k, i) in green.enumerated() {
                let roomPPMs = logs[(k * n)..<((k + 1) * n)].map { coModel.ppm(fromLog: $0, kgPerHour: q) }
                let level = CoreMLPredictor.spotLevel(roomPPMs: roomPPMs,
                                                      distanceToOutline: house.distanceToOutline(from: out[i].center),
                                                      weather: w, m9: m9, featuresInRange: inRange[k])
                if level != .lower {
                    out[i] = ZoneCell(center: out[i].center, level: .cantTell, worstPPM: out[i].worstPPM)
                }
            }
        }
        return windShadowCapped(out, house: house, hours: hours, makeRows: makeRows)
    }

    /// The wind-shadow check on a yard map (WindShadowGate), for the hours the map was worked out
    /// for. Caution only: a square that is still green becomes Warning when, in any hour of
    /// `hours`, the check blocks the feature rows for a generator on that square (the same rows
    /// and exhaust direction as zoneGrid and worstZone). Nothing else changes: red and Warning
    /// squares are not looked at, and no ppm changes. No model run, only the features of the
    /// squares still green. A square whose rows can't be built is not green either.
    private func windShadowCapped(_ cells: [ZoneCell], house: HouseModel, hours: [Weather],
                                  makeRows: (GeneratorPlacement, Weather) -> [[String: Double]]) -> [ZoneCell] {
        let n = house.rooms.count
        let hb = house.bounds
        var out = cells
        for w in hours {
            let green: [Int] = out.indices.filter { out[$0].level == .lower }
            if green.isEmpty { break }
            for i in green {
                let p = out[i].center
                let g = GeneratorPlacement(position: p, exhaustAngle: HouseModel.awayExhaustAngle(at: p, from: hb))
                let r = makeRows(g, w)
                if r.count != n || WindShadowGate.blocks(rows: r) {
                    out[i] = ZoneCell(center: p, level: .cantTell, worstPPM: out[i].worstPPM)
                }
            }
        }
        return out
    }

    /// The three-tier answer for one generator spot.
    /// worstPPM: the highest room estimate for this generator size (the model's middle estimate,
    /// before any margin). distanceToOutline: metres to the building outline INCLUDING the garage,
    /// as in training. featuresInRange: no room has a feature that blocks "lower"
    /// (GenSpotCOModel.allowsLower).
    ///   Red (.higher, "High risk"): under 3 ft (0.9144 m) from the house outline, by rule (CPSC and
    ///     NIST both name it as one of the worst places), or the worst room's middle estimate reaches
    ///     SafetyRules.redLinePPM: 3 ppm, a third of the 9 ppm line, Heme's cautious warning line (set
    ///     from EPA's 8-hour outdoor air standard); k = 3, model/validation/red_sooner/k_table.md. A
    ///     high estimate is red even outside the training range.
    ///   Green (.lower, "Lower risk"): the tested rule, unchanged (round 3, model 3.0): mirrors
    ///     app_decision() in model/calibrate.py plus the range policy
    ///     (model/validation/round3_v4/APP_DECISION_RULE_swift.md), with the floor raised from 6.1 m to
    ///     6.4 m (SafetyRules.greenMinMeters: wall thickness is not in the scanned distance). Never within 20 ft.
    ///   Yellow (.cantTell, "Warning"): everything else.
    /// The callers also turn green into yellow when no opening leads outside or some opening is
    /// still unchecked (HouseModel.unlabeledOpenings).
    /// positionUncertaintyMeters (GeneratorPlacement.positionUncertaintyMeters, 1 m for a spot placed
    /// in AR, 0 on the plan and for yard squares) raises the green floor only
    /// (SafetyRules.greenFloorMeters: 7.4 m in AR). Red and Warning are decided exactly as before.
    static func spotLevel(worstPPM: Double, distanceToOutline: Double, weather: Weather,
                          m9: Double, featuresInRange: Bool,
                          positionUncertaintyMeters u: Double = 0) -> RiskLevel {
        // < 0.9144 m (3 ft): by rule. A distance that isn't a number is treated as too close.
        if distanceToOutline.isNaN || distanceToOutline < SafetyRules.minDistanceMeters { return .higher }
        // Being outside the training range can only block "lower", never a "High risk".
        // Red at SafetyRules.redLinePPM (3 ppm, a third of the 9 ppm line; k = 3, red_sooner/k_table.md);
        // an infinite estimate (a numeric overflow) counts as red too.
        if !worstPPM.isNaN, worstPPM >= SafetyRules.redLinePPM { return .higher }
        guard worstPPM.isFinite, featuresInRange,                          // range policy: blocks Lower only
              weather.windSpeed <= SafetyRules.maxWind,                      // 10 m/s
              weather.temperaturesArePhysical else { return .cantTell }      // no impossible temperature
        // 6.4 m: 20 ft + 0.3 m wall margin (plus the AR drift for a spot placed in AR)
        if distanceToOutline >= SafetyRules.greenFloorMeters(positionUncertainty: u),
           worstPPM * m9 < SafetyRules.lowerPPM { return .lower }            // 9 ppm
        return .cantTell
    }

    /// spotLevel for one run's room estimates: worstPPM is SafetyRules.worstPPM (NaN when any room
    /// is unknown, so never Lower risk). One unknown room must not hide another room that is High
    /// risk either: a known room at or over redLinePPM still makes the spot High risk. Everything
    /// else (the 3 ft rule, Warning, the green rule) is spotLevel(worstPPM:...) unchanged.
    static func spotLevel(roomPPMs: [Double], distanceToOutline: Double, weather: Weather,
                          m9: Double, featuresInRange: Bool,
                          positionUncertaintyMeters u: Double = 0) -> RiskLevel {
        let worst = SafetyRules.worstPPM(roomPPMs)
        if worst.isNaN,
           roomPPMs.contains(where: { !$0.isNaN && $0 >= SafetyRules.redLinePPM }) { return .higher }
        return spotLevel(worstPPM: worst, distanceToOutline: distanceToOutline, weather: weather,
                         m9: m9, featuresInRange: featuresInRange, positionUncertaintyMeters: u)
    }

    /// Green-zone map: pretend the generator sits at each grid cell (exhaust pointed away from the house),
    /// predict every room, and apply the same spot rule. All cells go to Core ML in one batch.
    /// The wind-shadow check (WindShadowGate) is not applied here or in worstZone: gatedZone
    /// applies it last (windShadowCapped), and every map goes through gatedZone.
    private func zoneGrid(house: HouseModel, weather: Weather, yearBuilt: YearBuilt,
                          kgPerHour q: Double, step wanted: CGFloat,
                          makeRows: (GeneratorPlacement, Weather) -> [[String: Double]]) throws -> [ZoneCell] {
        // No rooms, or nothing that leads outside: draw no yard map rather than a green one.
        guard !house.rooms.isEmpty, !house.outsideOpenings.isEmpty else { return [] }
        let hb = house.bounds
        let inside = hb.insetBy(dx: -0.3, dy: -0.3)
        // The grid reaches the largest yard the Results map lets you drag out (60 ft past the
        // building's outline box, garage included), plus a little so the edge squares are there too.
        // The map shows only the part inside your yard.
        let reach = CGFloat(YardExtent.maxMeters + 0.75)
        let b = house.buildingBounds.insetBy(dx: -reach, dy: -reach)
        // Same cap as the placeholder's grid: one stray wall far from the house must not turn this
        // into millions of squares (every square here is also one row through the model).
        let step = SafetyRules.zoneStep(for: b, wanted: Double(wanted))
        guard step.isFinite, step > 0, SafetyRules.gridSteps(over: b, by: step) else { return [] }
        var points: [CGPoint] = []
        var inRange: [Bool] = []
        var rows: [[String: Double]] = []
        var y = b.minY
        while y <= b.maxY {
            var x = b.minX
            while x <= b.maxX {
                let p = CGPoint(x: x, y: y)
                if !inside.contains(p) {
                    let g = GeneratorPlacement(position: p, exhaustAngle: HouseModel.awayExhaustAngle(at: p, from: hb))
                    let cellRows = makeRows(g, weather)
                    guard cellRows.count == house.rooms.count else { throw GenSpotModelError.badOutput }
                    points.append(p)
                    inRange.append(cellRows.allSatisfy { coModel.allowsLower($0) })
                    rows.append(contentsOf: cellRows)
                }
                x += step
            }
            y += step
        }
        let logs = try coModel.logPeak(rows: rows)
        guard logs.count == rows.count else { throw GenSpotModelError.badOutput }
        let n = house.rooms.count
        let m9 = coModel.multiplier(coModel.m9, kgPerHour: q)
        // Unchecked openings: no yard square is green either (the same gate as the spot).
        let openingsConfirmed = house.unlabeledOpenings.isEmpty
        return points.enumerated().map { item -> ZoneCell in
            let (i, p) = (item.offset, item.element)
            let roomPPMs = logs[(i * n)..<((i + 1) * n)].map { coModel.ppm(fromLog: $0, kgPerHour: q) }
            let worst = SafetyRules.worstPPM(roomPPMs)
            var level = CoreMLPredictor.spotLevel(roomPPMs: roomPPMs, distanceToOutline: house.distanceToOutline(from: p),
                                                  weather: weather, m9: m9, featuresInRange: inRange[i])
            if level == .lower && !openingsConfirmed { level = .cantTell }
            return ZoneCell(center: p, level: level, worstPPM: worst)
        }
    }

    /// The yard map for several forecast hours (`hours`: the spot's worst hour first, then the
    /// others, all different): zoneGrid for the first, then worstZone over the rest. `allHours` is
    /// false when the other hours couldn't be checked: then every green square is taken away
    /// (made Warning), so nothing is offered as lower risk that wasn't checked for every hour.
    /// The finished map is kept (ForecastZoneCache) and reused while the house, the set of hours,
    /// the year built, the CO rate (generator type x size) and the square size stay the same: moving the generator
    /// doesn't change it. (The merge is the same whichever hour comes first.)
    /// Last come the GreenGates (gatedZone), which can only take green squares away. An hour with
    /// wind but no direction is worked out for the 8 directions of NorthSafety, on bigger squares.
    private func forecastZone(house: HouseModel, hours: [Weather], yearBuilt: YearBuilt,
                              kgPerHour q: Double,
                              makeRows: (GeneratorPlacement, Weather) -> [[String: Double]]) -> (zone: [ZoneCell], allHours: Bool) {
        // Gate 3 (GreenGates): an hour with wind but no direction is worked out for 8 directions
        // (like unknown north), and then no square can be green anyway, so the squares are made
        // bigger (NorthSafety.zoneStepFactor) to keep the work near a normal map's.
        let directionMissing = GreenGates.anyDirectionMissing(hours)
        let step = directionMissing ? zoneStep * NorthSafety.zoneStepFactor : zoneStep
        // The key holds everything the gates use too: the house (rooms and floors, the garage
        // answer, north and its accuracy) and the hours (with their "direction missing" flags).
        let key = ForecastZoneCache.Key(house: house, hours: hours, yearBuilt: yearBuilt,
                                        kgPerHour: q, step: step)
        if let kept = forecastZoneCache.kept(for: key) { return (zone: kept, allHours: true) }
        let worked = GreenGates.expandingMissingDirections(hours)
        guard let first = worked.first,
              let base = try? zoneGrid(house: house, weather: first, yearBuilt: yearBuilt,
                                       kgPerHour: q, step: step, makeRows: makeRows),
              !base.isEmpty else { return (zone: [], allHours: false) }
        do {
            let merged = try worstZone(base, over: Array(worked.dropFirst()), house: house,
                                       kgPerHour: q, makeRows: makeRows)
            // GreenGates on the finished map: the house gates, gate 3, and the wind-direction band
            // for every hour (only on squares still green).
            let gated = gatedZone(merged, house: house, hours: hours, sweepDirections: true,
                                  kgPerHour: q, makeRows: makeRows)
            forecastZoneCache.store(gated, for: key)
            return (zone: gated, allHours: true)
        } catch {
            print("CoreMLPredictor: forecast hours for the yard map failed: \(error)")
            let noGreen = base.map { c in
                c.level == .lower ? ZoneCell(center: c.center, level: .cantTell, worstPPM: c.worstPPM) : c
            }
            return (zone: noGreen, allHours: false)
        }
    }

    /// The hours in `hours` whose weather differs from `chosen`, each kind once (two hours with the
    /// same wind and temperature give the same map, so it is worked out once).
    static func otherHours(_ hours: [Weather], besides chosen: Weather) -> [Weather] {
        var out: [Weather] = []
        for w in hours where w != chosen && !out.contains(w) { out.append(w) }
        return out
    }

    /// The yard map over several forecast hours: `base` (zoneGrid's squares for the spot's worst
    /// hour) made the worst of itself and every hour in `hours`, square by square: High risk >
    /// Warning > Lower risk, and worstPPM the highest. So a square is green only if it is green in
    /// every hour, and SUGGESTED SPOT (SpotHeat.bestSpot, green only) can only pick a square that stays
    /// Lower risk all through the forecast.
    /// Each hour works the squares out again at exactly the same centres as `base` (no new grid,
    /// nothing to match up), with the same exhaust direction (HouseModel.awayExhaustAngle), the
    /// same rule (spotLevel) and the same opening gate as zoneGrid and as the spot itself. A red
    /// square can't get any worse, so red squares are skipped: only the others go through the
    /// model again, in one batch per hour. (A red square keeps the ppm of the hour that made it
    /// red; a red square's colour doesn't use its ppm.)
    private func worstZone(_ base: [ZoneCell], over hours: [Weather], house: HouseModel,
                           kgPerHour q: Double,
                           makeRows: (GeneratorPlacement, Weather) -> [[String: Double]]) throws -> [ZoneCell] {
        let n = house.rooms.count
        guard n > 0 else { return base }
        let hb = house.bounds
        let m9 = coModel.multiplier(coModel.m9, kgPerHour: q)
        let openingsConfirmed = house.unlabeledOpenings.isEmpty
        // The distance to the outline doesn't change with the weather: once per square.
        let distances = base.map { house.distanceToOutline(from: $0.center) }
        var cells = base
        for w in hours {
            let open: [Int] = cells.indices.filter { cells[$0].level != .higher }
            if open.isEmpty { break }
            var rows: [[String: Double]] = []
            rows.reserveCapacity(open.count * n)
            var inRange: [Bool] = []
            inRange.reserveCapacity(open.count)
            for i in open {
                let p = cells[i].center
                let g = GeneratorPlacement(position: p, exhaustAngle: HouseModel.awayExhaustAngle(at: p, from: hb))
                let cellRows = makeRows(g, w)
                guard cellRows.count == n else { throw GenSpotModelError.badOutput }
                inRange.append(cellRows.allSatisfy { coModel.allowsLower($0) })
                rows.append(contentsOf: cellRows)
            }
            let logs = try coModel.logPeak(rows: rows)
            guard logs.count == rows.count else { throw GenSpotModelError.badOutput }
            for (k, i) in open.enumerated() {
                let roomPPMs = logs[(k * n)..<((k + 1) * n)].map { coModel.ppm(fromLog: $0, kgPerHour: q) }
                let worst = SafetyRules.worstPPM(roomPPMs)
                var level = CoreMLPredictor.spotLevel(roomPPMs: roomPPMs, distanceToOutline: distances[i], weather: w,
                                                      m9: m9, featuresInRange: inRange[k])
                if level == .lower && !openingsConfirmed { level = .cantTell }
                let old = cells[i]
                cells[i] = ZoneCell(center: old.center, level: NorthSafety.worse(old.level, level),
                                    worstPPM: SafetyRules.worstPPM([old.worstPPM ?? worst, worst]))
            }
        }
        return cells
    }

    /// A room's reason (shown when its row is tapped): the 1-2 main INPUT facts its estimate was
    /// worked out from (AnswerExplain: nearest open window/door and its distance, the wind toward
    /// the room, the generator's distance to the house). The trees give no attributions, so these
    /// are inputs, never "why the model decided". "" when no fact can be given.
    private func reason(for room: HouseModel.Room, house: HouseModel, generator g: GeneratorPlacement,
                        weather: Weather) -> String {
        AnswerExplain.roomReason(for: room, house: house, generator: g, weather: weather)
    }
}

/// Keeps one forecast yard map (CoreMLPredictor.forecastZone) with everything it was worked out
/// from. A map is reused only when ALL of it matches: the house (rooms, openings and their
/// checks, north), the same set of forecast hours (wind, direction, temperatures), the year
/// built, the CO rate in kg/h (generator type x size, Emission.coKgPerHour) and the square size.
final class ForecastZoneCache {
    struct Key {
        let house: HouseModel
        let hours: [Weather]          // all different from each other
        let yearBuilt: YearBuilt
        /// Emission.coKgPerHour(type:size:): a map for another type or size is never reused.
        let kgPerHour: Double
        let step: CGFloat

        func matches(_ other: Key) -> Bool {
            house == other.house && yearBuilt == other.yearBuilt && kgPerHour == other.kgPerHour
                && step == other.step && hours.count == other.hours.count
                && hours.allSatisfy { other.hours.contains($0) }
        }
    }

    private var keptKey: Key?
    private var keptZone: [ZoneCell] = []
    /// The app only predicts on PredictionWorker's one serial queue, so this is never contended;
    /// the lock just keeps the two values consistent if a predictor is ever used from elsewhere.
    private let lock = NSLock()

    /// The kept map, if it was worked out from exactly `wanted`; otherwise nil.
    func kept(for wanted: Key) -> [ZoneCell]? {
        lock.lock()
        defer { lock.unlock() }
        guard let k = keptKey, k.matches(wanted) else { return nil }
        return keptZone
    }

    func store(_ zone: [ZoneCell], for key: Key) {
        lock.lock()
        defer { lock.unlock() }
        keptKey = key
        keptZone = zone
    }
}

extension HouseModel {
    /// The exhaust direction every yard-map square assumes (radians, as GeneratorPlacement):
    /// straight away from the middle of the house plan box `hb` (house.bounds). "Try the best
    /// spot" and a tap on the Results map use the same direction (awayExhaustAngle(at:)), so the
    /// answer for the generator there is worked out exactly as the square was.
    static func awayExhaustAngle(at p: CGPoint, from hb: CGRect) -> Double {
        Double(atan2(p.y - hb.midY, p.x - hb.midX))
    }

    /// The same, for this house.
    func awayExhaustAngle(at p: CGPoint) -> Double {
        HouseModel.awayExhaustAngle(at: p, from: bounds)
    }

    /// Metres from a plan point to the building outline box (walls, rooms and attached garage): the
    /// same box, and the same distance, the model was trained and validated with
    /// (RoomFeatures.buildingRect and features.py _rect_dist). 0 inside the box.
    func distanceToOutline(from p: CGPoint) -> Double {
        let r = RoomFeatures.buildingRect(self)
        let x = Double(p.x), y = -Double(p.y)          // the model's map has y pointing north
        let dx = max(r.x0 - x, 0, x - r.x1)
        let dy = max(r.y0 - y, 0, y - r.y1)
        return (dx * dx + dy * dy).squareRoot()
    }
}
