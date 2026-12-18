import Foundation
import CoreGraphics

struct GeneratorPlacement: Equatable {
    var position: CGPoint        // metres, same frame as HouseModel
    var exhaustAngle: Double     // radians, direction the exhaust points (0 = +x, pi/2 = down the screen)
    /// How far (metres) the real generator may be from `position`. 0 for a spot set on the plan
    /// (the plan is the reference itself). SafetyRules.arDriftMeters (1 m) for a spot placed in AR
    /// (AppState.placeGeneratorFromAR): the AR alignment can drift. Green ("Lower risk") then needs
    /// the outline distance to be at least SafetyRules.greenMinMeters plus this
    /// (SafetyRules.greenFloorMeters). It never touches High risk (3 ft) or the "under 20 ft" words.
    /// Any move on the plan sets it back to 0 (AppState.generator's didSet). Not saved to disk.
    var positionUncertaintyMeters: Double = 0
}

struct Weather: Equatable {
    var windSpeed: Double        // m/s at 10 m height
    /// Where the wind comes FROM, as a TRUE compass bearing: degrees clockwise from true north, as the
    /// National Weather Service gives it and the screens show it. It is NOT a direction on the house
    /// plan: the plan's top is only north if HouseModel.planNorthDeg is 0. Anything that puts the
    /// wind on the plan must use HouseModel.planWindFromDegrees(trueFrom:) or planBlowVector(for:).
    var windFromDegrees: Double
    var outdoorTempC: Double
    /// Indoor temperature (deg C) the user entered for the lived-in rooms. nil = not entered: the
    /// features then use RoomFeatures.defaultIndoorC(outdoorC:), the middle of the range the model
    /// was trained on. (In a power outage there is no air conditioning, so it is not always 20 C.)
    var indoorTempC: Double? = nil
    /// True when the forecast gave this hour wind (above 0 m/s) but no direction, so
    /// windFromDegrees is only a stand-in (the previous hour's or an example direction). Such an
    /// hour can never support Lower risk: predictions treat it like unknown north (the worst of 8
    /// directions). Set only by AppState.forecastHours; see GreenGates (gate 3).
    var windDirectionMissing: Bool = false

    /// Indoor minus outdoor temperature (deg C) that the training data covered. Training never had
    /// the inside colder than the outside. Only that side matters (model 3.0 range policy): a bigger
    /// gap than 32 C does not block an answer.
    static let trainedIndoorMinusOutdoorC: ClosedRange<Double> = 0.0...32.0

    /// The indoor temperature the features use: the one entered, or the training default.
    var effectiveIndoorTempC: Double {
        indoorTempC ?? RoomFeatures.defaultIndoorC(outdoorC: outdoorTempC)
    }

    /// True when the inside is colder than the outside (or a temperature is not a real number).
    /// The model never saw that, so it can't answer "Lower" (the range policy on f_temp_diff_c).
    /// A very cold night with a warm house is fine: there the model over-predicts, so it stays cautious.
    var indoorTempIsOutsideTraining: Bool {
        let t = effectiveIndoorTempC
        guard t.isFinite && outdoorTempC.isFinite else { return true }
        return t - outdoorTempC < Weather.trainedIndoorMinusOutdoorC.lowerBound - 0.01
    }

    /// The air temperatures (deg C) Heme takes as real weather. A number outside this band is a data
    /// error, not weather, so it can never support Lower risk (CoreMLPredictor.spotLevel,
    /// GreenGates.temperatureIsImpossible) and makes a forecast hour incomplete (WeatherService).
    /// WMO World Weather & Climate Extremes Archive: the lowest recorded surface air temperature is
    /// -89.2 C (Vostok station, Antarctica, 21 July 1983) and the highest recorded air temperature
    /// is 56.7 C (Furnace Creek, Death Valley, USA, 10 July 1913). The band leaves a little room on
    /// each side. Used for the outdoor and the indoor temperature alike.
    static let physicalTempRangeC: ClosedRange<Double> = -90.0...60.0

    /// True when `c` is a real number inside physicalTempRangeC.
    static func isPhysicalTemp(_ c: Double) -> Bool {
        c.isFinite && physicalTempRangeC.contains(c)
    }

    /// True when both the outdoor temperature and the indoor one the features use (the one entered,
    /// or the training default) are inside physicalTempRangeC. False = never Lower risk.
    var temperaturesArePhysical: Bool {
        Weather.isPhysicalTemp(outdoorTempC) && Weather.isPhysicalTemp(effectiveIndoorTempC)
    }

    /// The wind direction, always a real number from 0 to 360. A NaN here would spread into every
    /// drawing (a NaN coordinate crashes CoreGraphics and SwiftUI), so it is cleaned up once, here.
    var safeWindFromDegrees: Double {
        guard windFromDegrees.isFinite else { return 0 }
        let d = windFromDegrees.truncatingRemainder(dividingBy: 360)
        return d < 0 ? d + 360 : d
    }

    /// Unit vector the wind blows TOWARD on a map with true north at the top (x right = east,
    /// y down = south). Not for drawing on the house plan: use HouseModel.planBlowVector(for:),
    /// which turns it by the plan's north.
    var blowVector: CGVector {
        let to = (safeWindFromDegrees + 180) * .pi / 180
        return CGVector(dx: sin(to), dy: -cos(to))
    }
}

extension Weather {
    /// The 16 compass points, clockwise from north. Each one is 22.5 degrees from the next.
    static let compassPoints = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
                                "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]

    /// Where the wind comes from as a compass word, e.g. 225 degrees -> "SW".
    var windFromCompass: String {
        // safeWindFromDegrees is 0...360, so this Int conversion can never trap.
        let i = Int((safeWindFromDegrees / 22.5).rounded())
        return Weather.compassPoints[((i % 16) + 16) % 16]   // the "+ 16" handles negative angles
    }
}

/// One hour of the National Weather Service forecast, already turned into the app's units.
struct WeatherHour: Identifiable, Equatable {
    var start: Date               // when this hour begins
    var windSpeed: Double         // m/s at 10 m height (same as Weather.windSpeed)
    var windFromDegrees: Double?  // where the wind comes FROM; nil if the forecast gave no direction
    var tempC: Double             // outdoor temperature, degrees Celsius

    var id: Date { start }        // every hour starts at a different time, so the start works as an ID
}

enum YearBuilt: String, CaseIterable, Identifiable {
    /// "Not sure" (the default) uses the leakiest setting, Before 1960 (1.8): with the shipped model it
    /// gives the highest worst-room CO for 67 % of held-out spots and 81 % of red ones
    /// (model/validation/round3_v4/leak_probe.md), so not knowing never lowers the estimate.
    case unknown = "Not sure"
    case before1960 = "Before 1960", y1960to1980 = "1960-1980", y1980to2000 = "1980-2000", after2000 = "After 2000"
    var id: String { rawValue }
    /// How leaky the house is, relative to NIST's typical house (LBNL leakage data, to be fitted).
    var leakFactor: Double {
        switch self {
        case .unknown: return 1.8
        case .before1960: return 1.8
        case .y1960to1980: return 1.4
        case .y1980to2000: return 1.0
        case .after2000: return 0.7
        }
    }
}

/// The kind of generator. The raw values are storage keys (PredictionRecord and WatchedSpot save
/// rawValue and read it back with GeneratorType(rawValue:)), so they must never change. Show `label`.
///
/// Only a UL 2201 listing means lower CO emissions. PGMA G300 only requires an automatic CO shutoff;
/// it does not set a lower emission rate (CPSC portable generator reports, 2022/2023). So a
/// G300-only generator counts as conventional, and so does "Not sure".
/// `.lowCO` keeps its old raw value, from when it also covered PGMA G300. Records saved before the
/// change are read back cautiously: see PredictionRecord.generatorLabel and WatchedSpot.type.
enum GeneratorType: String, CaseIterable, Identifiable {
    case unknown = "Not sure"
    case conventional = "Conventional"
    case lowCO = "CO-reducing (UL 2201 / PGMA G300)"
    var id: String { rawValue }
    /// CO emission in kg/h for this type at the reference size. NIST used about 1 kg/h for a 5 kW
    /// generator near full load. "Not sure" is treated like a conventional generator (the cautious
    /// choice). Predictions must NOT use this alone: use Emission.coKgPerHour(type:size:), which
    /// also applies the size (GeneratorSize.emissionScale).
    var coKgPerHour: Double { self == .lowCO ? 0.15 : 1.0 }

    /// Short text for pickers and History.
    var label: String {
        switch self {
        case .unknown: return "Not sure"
        case .conventional: return "Conventional"
        case .lowCO: return "CO-reducing (UL 2201)"
        }
    }

    /// One sentence for VoiceOver on the picker.
    var hint: String {
        switch self {
        case .unknown: return "Heme treats it like a conventional generator, the cautious choice."
        case .conventional: return "A regular portable generator, including one with only a CO shutoff (PGMA G300)."
        case .lowCO: return "Only if it is listed to UL 2201, which means lower CO emissions. A CO shutoff alone doesn't count."
        }
    }
}

/// How big the generator is (running/rated watts). The raw values are storage keys
/// (PredictionRecord.generatorSize and WatchedSpot.generatorSize save rawValue), so they must
/// never change. Show `label`.
///
/// The Core ML model predicts ppm per 1 kg/h of CO, and CONTAM is linear in the emission rate
/// (co-app/model/FEATURE_SPEC.md), so a size only scales the estimate: no retraining.
/// `emissionScale` follows CPSC's measured CO rates (eric picked this Dec 17 2026). CPSC staff
/// (2016 PGMA summit presentation, https://www.cpsc.gov/s3fs-public/PGMAsummitCPSCstaffpresentation_2.pdf)
/// say a typical carbureted 5 kW generator emits "nominally 1500 g/hr" of CO in normal air, and
/// CPSC's 2016 proposed rule (81 FR, Table 4, https://www.govinfo.gov/content/pkg/FR-2016-11-21/html/2016-26962.htm)
/// puts twin-cylinder engines at about twice a single-cylinder 5 kW unit. Heme's model is validated
/// at NIST's 1 kg/h, and CONTAM is linear, so:
///   - small (under 4,000 W) stays 1.0: CPSC's small engines emit less, but Heme never goes BELOW
///     its validated 1 kg/h;
///   - medium (4,000-7,500 W, a typical 5 kW home generator) is 1.5 (CPSC's ~1,500 g/h);
///   - large (over 7,500 W) is 3.0 (about twice the 5 kW figure, CPSC's twin-cylinder class);
///   - "Not sure" gets the LARGEST scale (the cautious choice).
/// No scale is ever below 1.0, so a size can only make an answer more cautious. These are typical
/// full-load figures, not a measurement of any one generator.
enum GeneratorSize: String, CaseIterable, Identifiable {
    case unknown = "Not sure"
    case small = "Small"
    case medium = "Medium"
    case large = "Large"
    var id: String { rawValue }

    /// Multiplies the type's kg/h (GeneratorType.coKgPerHour). Never below 1.0.
    var emissionScale: Double {
        switch self {
        case .small: return 1.0
        case .medium: return 1.5
        case .large: return 3.0
        case .unknown: return GeneratorSize.largestScale
        }
    }

    /// The biggest scale of the known sizes: what "Not sure" uses.
    static let largestScale = 3.0

    /// Short text for pickers and History.
    var label: String {
        switch self {
        case .unknown: return "Not sure"
        case .small: return "Small (under 4,000 W)"
        case .medium: return "Medium (4,000-7,500 W)"
        case .large: return "Large (over 7,500 W)"
        }
    }

    /// One or two words for small captions ("Not sure", "Large").
    var shortLabel: String {
        switch self {
        case .unknown: return "Not sure"
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    /// Reads a saved rawValue back. Missing (records saved before sizes existed) or unknown text
    /// counts as "Not sure", the cautious choice.
    static func stored(_ raw: String?) -> GeneratorSize {
        raw.flatMap(GeneratorSize.init(rawValue:)) ?? .unknown
    }
}

/// The ONE place the CO emission rate is worked out. Every prediction (spot, rooms, yard map,
/// hourly History checks, the forecast map cache key) uses this, never GeneratorType.coKgPerHour
/// alone.
enum Emission {
    /// kg/h of CO = the type's rate x the size's scale.
    static func coKgPerHour(type: GeneratorType, size: GeneratorSize) -> Double {
        type.coKgPerHour * size.emissionScale
    }

    /// "1", "0.15", "2" or "0.3": for short captions (no trailing zeros).
    static func kgText(_ kg: Double) -> String {
        let r = (kg * 100).rounded() / 100
        // Only a real, not-too-big whole number goes through Int(...), which traps on infinity.
        if r.isFinite, abs(r) < 1e15, r == r.rounded() { return String(Int(r)) }
        return String(format: "%g", r)
    }
}

/// Three answers only, shown as three colours. There is deliberately no "safe".
///   .higher   red    "High risk":  a room's predicted CO (the model's middle estimate) times
///                                  SafetyRules.redTriggerFactor (3) reaches 9 ppm, so red starts
///                                  at 3 ppm; 9 ppm is Heme's cautious warning line (set from
///                                  EPA's 8-hour outdoor air standard); or the generator is under
///                                  3 ft (0.9144 m) from the house outline.
///   .cantTell yellow "Warning":    under 9 ppm, but too close, too uncertain, out of the model's
///                                  range, too windy, openings not checked yet, or no opening
///                                  marked as leading outside. Never an okay.
///   .lower    green  "Lower risk": the validated rule only: 20 ft or more from the house outline,
///                                  worst room x the m9 safety margin from testing under 9 ppm,
///                                  features in range, wind in range, openings confirmed. Lower
///                                  predicted risk only: dangerous CO is still possible (in
///                                  validation, 7 of 19,625 conventional-generator Lower calls truly
///                                  reached 9 ppm or more; none reached 70).
/// The case names and raw values are storage keys (PredictionHistory saves rawValue and reads it
/// back with RiskLevel(rawValue:)), so they must never change. Show `label` to people, not rawValue.
enum RiskLevel: String {
    case higher = "Higher risk"
    case cantTell = "Can't tell - move it farther"
    case lower = "Lower predicted CO"

    /// The words people see for this answer.
    var label: String {
        switch self {
        case .higher: return "High risk"
        case .cantTell: return "Warning"
        case .lower: return "Lower risk"
        }
    }
}

struct RoomResult: Identifiable {
    let id: UUID
    let name: String
    let isBedroom: Bool
    let peakPPM: Double          // the model's middle estimate for this generator, no safety margin
    let level: RiskLevel
    let reason: String
}

struct Prediction {
    let rooms: [RoomResult]
    let overall: RiskLevel
    let headline: String
    let nearestOpeningMeters: Double
    let isPlaceholder: Bool
    /// Each opening's outdoor CO, 0...1, for drawing.
    let openingIntensity: [UUID: Double]
    /// A coarse grid of the yard: risk level at each cell centre (for the green-zone map).
    let zone: [ZoneCell]
    /// How many weathers (forecast hours) the yard map is the worst of. 1 = the map uses only the
    /// weather the spot was worked out with. More than 1 = each square has its worst level and
    /// highest ppm over that many forecast hours (COPredictor.predict(...mapHours:...)).
    var zoneHours: Int = 1
    /// Set when the spot would have been Lower risk, but one of the GreenGates (untested house,
    /// attached garage, missing wind direction, wind shift) made it Warning: the reason shown.
    /// AppState uses it to keep the older reasons first (demo house, live forecast). nil otherwise.
    var greenGateReason: String? = nil
    /// True when the model threw while working out this spot (CoreMLPredictor's error path): it is
    /// NOT a rating. Results shows "Heme couldn't work out this spot" with no level badge, and
    /// AppState never saves it to History. overall is .cantTell only so nothing reads it as green.
    var didNotRun: Bool = false
    /// Set when the answer is the worst of several wind directions (north not set, a forecast hour
    /// with no direction, or example weather): the direction of the run that gave the answer, so
    /// the 3D scene draws the wind that produced the ppm, not the forecast's. nil when no sweep
    /// happened (then the scene draws the forecast wind, as always).
    var sweptWind: SweptWind? = nil

    /// The wind direction an answer came from when several were tried (NorthSafety.worstCase,
    /// PredictionWorkflow.computeExampleWeather).
    struct SweptWind: Equatable {
        enum Cause: Equatable {
            case northUnknown       // HouseModel.isNorthKnown == false
            case directionMissing   // the forecast hour had wind but no direction (GreenGates gate 3)
            case exampleWeather     // Heme's example weather: its direction is made up
        }
        /// Where the wind comes FROM, as a true compass bearing: the same frame as
        /// Weather.windFromDegrees (HouseModel.planWindFromDegrees puts it on the plan, exactly as
        /// for the predictor).
        let fromDegrees: Double
        /// How many directions were tried (8, or 9 with example weather).
        let directionCount: Int
        let cause: Cause
    }

    /// sweptWind's direction (true compass bearing), nil when no sweep happened.
    var sweptWindFromDegrees: Double? { sweptWind?.fromDegrees }
}

struct ZoneCell: Identifiable {
    let id = UUID()
    let center: CGPoint
    let level: RiskLevel
    /// The predicted peak CO (ppm) in the worst room with the generator on this square, before any
    /// safety margin. The Results map compares squares by it. nil when the predictor didn't give one.
    var worstPPM: Double? = nil
}

/// How far the yard reaches past the building's outline box (HouseModel.buildingBounds) on each
/// side of the flat plan, in metres. The plan's top is north only when north is set. The user sets
/// it by dragging the edges of the Results map; it only changes what the map shows and where it
/// looks for the best spot, never the prediction itself.
struct YardExtent: Codable, Equatable {
    var top: Double
    var bottom: Double
    var left: Double
    var right: Double

    static let minMeters = 1.524      // 5 ft
    static let maxMeters = 18.288     // 60 ft: the far edge of the predicted yard grid
    static let defaultMeters = 9.144  // 30 ft
    static let `default` = YardExtent(top: defaultMeters, bottom: defaultMeters,
                                      left: defaultMeters, right: defaultMeters)

    /// The yard on the plan: the building's outline box grown by each side.
    func rect(around building: CGRect) -> CGRect {
        CGRect(x: building.minX - CGFloat(left), y: building.minY - CGFloat(top),
               width: building.width + CGFloat(left + right),
               height: building.height + CGFloat(top + bottom))
    }

    /// Every side held to minMeters...maxMeters (NaN becomes the default).
    func clamped() -> YardExtent {
        func c(_ v: Double) -> Double {
            guard v.isFinite else { return YardExtent.defaultMeters }
            return min(max(v, YardExtent.minMeters), YardExtent.maxMeters)
        }
        return YardExtent(top: c(top), bottom: c(bottom), left: c(left), right: c(right))
    }
}
