import Foundation
import CoreGraphics

// MARK: - Hourly History checks (the parts that don't need AppState)
//
// The "watched spot" is where the generator was the last time the user tapped "Predict CO".
// Once per clock hour Heme re-runs the prediction for that spot with that hour's wind, direction
// and outdoor temperature, and saves one hourly record in History. Every record is a PREDICTION
// (Heme has no CO sensor). AppState.runHourlyCheck(force:) does the work; this file holds the
// saved spot and the small rules about which hours to work out. When a check finds this hour or a
// coming hour High risk, Services/RedAlertNotifier.swift sends one phone alert, and schedules an alert
// at the start of each red hour in the next 8 hours (those go off even if Heme is closed, but come from
// that check's forecast). Checks themselves only run while Heme is open.

/// Where the generator was at the last "Predict CO", saved on this phone only
/// (Documents/watched_spot.json). No location is saved here, only plan metres.
struct WatchedSpot: Codable, Equatable {
    /// Generator position on the house plan, metres.
    var generatorX: Double
    var generatorY: Double
    /// Radians, the way the exhaust points (same as GeneratorPlacement.exhaustAngle).
    var exhaustAngle: Double
    /// GeneratorType.rawValue.
    var generatorType: String
    /// GeneratorSize.rawValue. nil = saved before sizes existed: read back as "Not sure" (`size`).
    var generatorSize: String?
    /// YearBuilt.rawValue.
    var yearBuilt: String
    var usingDemoHouse: Bool
    /// A copy of the house plan at that moment, so a later edit or scan can't quietly move the
    /// spot. nil = not saved: then the saved scan (or the demo house) is used.
    var house: HouseModel?
    var savedAt: Date
    /// PredictionRecord.currentRule when this spot was saved. nil = saved before rule 3, when the
    /// CO-reducing type also covered PGMA G300 (a CO shutoff only, not lower emissions).
    var typeRule: Int?
    /// The generator's name or catalog model ("Honda EU2200i"), copied into hourly records. nil = none.
    /// A label only: not part of isSameSpot (the type and size are).
    var generatorModel: String?

    init(generator: GeneratorPlacement, generatorType: GeneratorType, yearBuilt: YearBuilt,
         usingDemoHouse: Bool, house: HouseModel?, savedAt: Date = Date(),
         generatorSize: GeneratorSize = .unknown, generatorModel: String? = nil) {
        self.generatorX = Double(generator.position.x)
        self.generatorY = Double(generator.position.y)
        self.exhaustAngle = generator.exhaustAngle
        self.generatorType = generatorType.rawValue
        self.generatorSize = generatorSize.rawValue
        self.yearBuilt = yearBuilt.rawValue
        self.usingDemoHouse = usingDemoHouse
        self.house = house
        self.savedAt = savedAt
        self.typeRule = PredictionRecord.currentRule
        self.generatorModel = generatorModel
    }

    /// nil when a saved number isn't a real number.
    var generator: GeneratorPlacement? {
        guard generatorX.isFinite, generatorY.isFinite, exhaustAngle.isFinite else { return nil }
        return GeneratorPlacement(position: CGPoint(x: generatorX, y: generatorY), exhaustAngle: exhaustAngle)
    }

    /// The generator type to predict with. A CO-reducing spot saved before rule 3 may have been a
    /// PGMA G300 generator, which doesn't emit less CO, so it is worked out as "Not sure" (the conventional rate).
    var type: GeneratorType? {
        guard let t = GeneratorType(rawValue: generatorType) else { return nil }
        if t == .lowCO && (typeRule ?? 0) < 3 { return .unknown }
        return t
    }
    var year: YearBuilt? { YearBuilt(rawValue: yearBuilt) }
    /// The generator size to predict with. Missing or unknown text: "Not sure" (the cautious choice).
    var size: GeneratorSize { GeneratorSize.stored(generatorSize) }

    /// The house to predict for: the saved copy, else the saved scan, else the demo house.
    /// nil when there is no usable plan (then the check is skipped).
    func resolvedHouse() -> HouseModel? {
        if let house, !house.rooms.isEmpty { return house }
        if usingDemoHouse { return HouseModel.demo }
        if let saved = ScanStore.loadHouse(), !saved.rooms.isEmpty { return saved }
        return nil
    }

    /// Same spot, house and settings (the time it was saved doesn't count).
    func isSameSpot(as other: WatchedSpot) -> Bool {
        generatorX == other.generatorX && generatorY == other.generatorY
            && exhaustAngle == other.exhaustAngle && generatorType == other.generatorType
            && size == other.size
            && yearBuilt == other.yearBuilt && usingDemoHouse == other.usingDemoHouse
            && house == other.house && typeRule == other.typeRule
    }
}

/// Reads and writes Documents/watched_spot.json.
enum WatchedSpotStore {
    private static var url: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("watched_spot.json")
    }

    static func load() -> WatchedSpot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(WatchedSpot.self, from: data)
    }

    static func save(_ spot: WatchedSpot) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(spot) {
            try? data.write(to: url, options: [.atomic, PredictionHistory.fileProtection])
        }
    }

    /// Deletes the watched spot file (for "Delete all my data"). AppState still holds its own copy
    /// in memory until it is told to forget it.
    static func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}

/// The small rules of the hourly check.
enum HourlyCheck {
    /// A check that isn't forced is skipped if the last good one was less than 50 minutes ago.
    static let minimumGap: TimeInterval = 50 * 60
    /// UserDefaults key for the time of the last good check.
    static let lastCheckKey = "heme.hourly.lastCheck"

    /// The hours to look at: from the start of yesterday (or, if later, the hour after the newest
    /// OBSERVED hourly record, because those are never worked out again) to 24 hours from now.
    static func window(now: Date, records: [PredictionRecord]) -> (start: Date, end: Date) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today.addingTimeInterval(-86_400)
        var start = yesterday
        if let newestObserved = records.last(where: { $0.isHourly && !$0.isForecastHour }) {
            let hour = PredictionHistory.clockHour(newestObserved.date)
            let after = calendar.date(byAdding: .hour, value: 1, to: hour) ?? hour.addingTimeInterval(3600)
            if after > start { start = after }
        }
        return (start, now.addingTimeInterval(24 * 3600))
    }

    /// Should this hour be worked out (again)?
    ///   - an observed hour: yes, unless that hour already has an observed record;
    ///   - a forecast hour: only if it isn't over yet (always worked out again from the latest forecast).
    static func shouldCompute(_ hour: HourlyWeather, existing: PredictionRecord?, now: Date) -> Bool {
        guard hour.isUsable else { return false }
        if let existing, existing.isHourly, !existing.isForecastHour { return false }
        if hour.isForecast { return hour.date.addingTimeInterval(3600) > now }
        return true
    }

    /// False when a number in the record isn't a real number. JSON can't hold NaN or infinity, so
    /// one such record would stop the whole history file from saving: it is skipped instead.
    static func isSavable(_ r: PredictionRecord) -> Bool {
        r.nearestOpeningMeters.isFinite && r.windSpeed.isFinite && r.windFromDegrees.isFinite
            && r.outdoorTempC.isFinite && r.rooms.allSatisfy { $0.peakPPM.isFinite }
    }

    /// The hourly records already saved, by the start of their clock hour.
    static func hourlyRecordsByHour(_ records: [PredictionRecord]) -> [Date: PredictionRecord] {
        var byHour: [Date: PredictionRecord] = [:]
        for r in records where r.isHourly {
            byHour[PredictionHistory.clockHour(r.date)] = r
        }
        return byHour
    }

    /// Seconds from `now` to 30 s past the next top of the hour (at least 1 s).
    static func secondsUntilNextRun(after now: Date) -> TimeInterval {
        let end = Calendar.current.dateInterval(of: .hour, for: now)?.end ?? now.addingTimeInterval(3600)
        let wait = end.addingTimeInterval(30).timeIntervalSince(now)
        guard wait.isFinite else { return 3600 }
        return min(max(1, wait), 3700)
    }

    /// One short sentence for the History screen when a check couldn't run.
    static func message(for problem: WeatherError) -> String {
        switch problem {
        case .locationDenied:
            return "Hourly checks need location to get the wind. Turn it on in Settings."
        case .locationNotAskedYet:
            return "Hourly checks need location to get the wind. Tap Predict CO to allow it."
        case .missingPermissionText:
            return "Hourly checks need location, which isn't set up in this build yet."
        case .noLocation:
            return "Couldn't find your location. Heme will try again next hour."
        case .outsideUS:
            return "Hourly checks only work in the U.S. (National Weather Service)."
        case .offline, .serviceProblem:
            return "Couldn't reach the weather service. Heme will try again next hour."
        case .unreadable:
            return "The weather service sent something Heme can't read. Heme will try again next hour."
        }
    }
}
