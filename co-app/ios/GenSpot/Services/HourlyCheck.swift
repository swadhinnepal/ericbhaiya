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
    /// The catalog id of the picked model (AppState.generatorModelID). nil = none, or saved before
    /// rule 4. A CO-reducing spot is rechecked against the bundled catalog before each hourly
    /// prediction (see `type`).
    var generatorModelID: String?

    init(generator: GeneratorPlacement, generatorType: GeneratorType, yearBuilt: YearBuilt,
         usingDemoHouse: Bool, house: HouseModel?, savedAt: Date = Date(),
         generatorSize: GeneratorSize = .unknown, generatorModel: String? = nil,
         generatorModelID: String? = nil) {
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
        self.generatorModelID = generatorModelID
    }

    /// nil when a saved number isn't a real number.
    var generator: GeneratorPlacement? {
        guard generatorX.isFinite, generatorY.isFinite, exhaustAngle.isFinite else { return nil }
        return GeneratorPlacement(position: CGPoint(x: generatorX, y: generatorY), exhaustAngle: exhaustAngle)
    }

    /// The generator type to predict with. CO-reducing counts only when the spot was saved under
    /// rule 4 or later with a catalog id that is, in today's bundled catalog, a verified UL 2201 model
    /// of the same size (rule 4, Mac merge Dec 18). Anything else (saved before rule 3, when it could
    /// be a PGMA G300 shutoff-only generator; before rule 4, when it could be set by hand; a model
    /// that is gone, no longer verified, or a different size) is worked out as "Not sure" (the
    /// conventional CO rate for the saved size).
    var type: GeneratorType? {
        guard let t = GeneratorType(rawValue: generatorType) else { return nil }
        if t == .lowCO {
            guard (typeRule ?? 0) >= 4,
                  let entry = GeneratorCatalog.shared.entry(id: generatorModelID),
                  entry.isVerifiedUL2201,
                  GeneratorSetup.setting(for: entry).size == size else { return .unknown }
        }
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
            && size == other.size && generatorModelID == other.generatorModelID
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
        load(from: url)
    }

    /// The spot saved at `file`, nil when there is none or it can't be read. For the tests too.
    static func load(from file: URL) -> WatchedSpot? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(WatchedSpot.self, from: data)
    }

    /// False when the spot's position or exhaust direction isn't a real number (NaN or infinity).
    /// Such a spot can't be checked (WatchedSpot.generator is nil), so it is never saved.
    static func isSavable(_ spot: WatchedSpot) -> Bool {
        spot.generatorX.isFinite && spot.generatorY.isFinite && spot.exhaustAngle.isFinite
    }

    /// Saves the spot. True when it was written. A spot that isn't savable (see isSavable), or one
    /// whose house copy holds a number JSON can't hold, is refused and the spot saved before is
    /// kept as it was. Never crashes.
    @discardableResult
    static func save(_ spot: WatchedSpot) -> Bool {
        save(spot, to: url)
    }

    /// save(_:) to `file` (for the tests: a temporary file, never the real one).
    @discardableResult
    static func save(_ spot: WatchedSpot, to file: URL) -> Bool {
        guard isSavable(spot) else { return false }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        // Default encoder: a NaN or infinity anywhere (e.g. in the house copy) throws, so nothing
        // is written and the old file stays.
        guard let data = try? enc.encode(spot) else { return false }
        do {
            try data.write(to: file, options: [.atomic, PredictionHistory.fileProtection])
            return true
        } catch {
            return false
        }
    }

    /// Deletes the watched spot file (for "Delete all my data"). AppState still holds its own copy
    /// in memory until it is told to forget it.
    static func clear() {
        clear(at: url)
    }

    /// clear() for `file` (for the tests: a temporary file, never the real one).
    static func clear(at file: URL) {
        try? FileManager.default.removeItem(at: file)
    }
}

/// The small rules of the hourly check.
enum HourlyCheck {
    /// Shown on History (as AppState.hourlyMessage, in the hourly-check status) when the watched
    /// spot was dropped because the plan changed. Never "safe".
    static let planChangedMessage = "Your plan changed. Predict CO again to watch this spot."

    /// Shown on History when the spot from "Predict CO" couldn't be saved (WatchedSpotStore.save
    /// refused it), so nothing is watched. Never "safe".
    static let spotNotSavedMessage = "Hourly checks are off: Heme couldn't save this spot. Move the generator and tap Predict CO."

    /// The spot to keep watching after trying to save `spot`: the spot itself when it was saved, else
    /// nil (stop watching). Never the older spot still in the file, and never one held only in
    /// memory: what is watched always matches what a restart would load. Pure, for the tests.
    static func spotToWatch(_ spot: WatchedSpot, saved: Bool) -> WatchedSpot? {
        saved ? spot : nil
    }

    /// True when the watched spot was worked out for another plan than the one in use now: a
    /// rescan, a room or opening edit, a home question answered differently, north set, or a switch
    /// between the demo house and a scan. Then the hourly checks and High risk alerts would use the
    /// old plan, so AppState stops watching the spot. A spot saved without a copy of the plan (older
    /// versions) always uses the saved scan, so only a demo-house switch counts for it.
    static func planChanged(_ spot: WatchedSpot, house: HouseModel, usingDemoHouse: Bool) -> Bool {
        if spot.usingDemoHouse != usingDemoHouse { return true }
        guard let saved = spot.house else { return false }
        return saved != house
    }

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

    /// False when the record isn't a usable answer: an opening distance, wind or temperature that
    /// isn't a real number, a room at plus infinity, or Lower risk with a room whose estimate is
    /// unknown (NaN or minus infinity, PPMText.isUnknown). A room that is unknown on a Warning or
    /// High risk answer IS savable: the answer is already Warning or red, and dropping it would
    /// leave an earlier (maybe green) record for that hour, and lose a red hour's alert. History
    /// shows that room as unknown (PredictionHistory.encodeRecords keeps NaN in the file).
    static func isSavable(_ r: PredictionRecord) -> Bool {
        guard r.nearestOpeningMeters.isFinite, r.windSpeed.isFinite, r.windFromDegrees.isFinite,
              r.outdoorTempC.isFinite else { return false }
        guard !r.rooms.contains(where: { $0.peakPPM == .infinity }) else { return false }
        if r.hasUnknownRoom {
            // Unknown never helps green: a "Lower risk" holding an unknown room is not an answer.
            guard let overall = RiskLevel(rawValue: r.overall), overall != .lower else { return false }
        }
        return true
    }

    /// What one hourly check leaves behind (see sortHour).
    struct HourResults {
        /// Usable records: saved in History (upsertHourly) and given to RedAlertNotifier.
        var save: [PredictionRecord] = []
        /// High risk answers that can't be saved (a number JSON can't hold): never saved, but still
        /// given to RedAlertNotifier, so a red hour always alerts.
        var alertOnly: [PredictionRecord] = []
        /// Clock hours that were worked out again but gave no usable answer (the model didn't run,
        /// no rooms, or an unsavable record). Their earlier hourly record is removed, never kept.
        var clearHours: Set<Date> = []

        /// Everything RedAlertNotifier should look at.
        var forAlerts: [PredictionRecord] { save + alertOnly }
    }

    /// Sorts the answer worked out for the hour starting at `hour` into `results`. `record` nil =
    /// the check worked that hour out but got no answer (didn't run, or no rooms). Pure, for the tests.
    static func sortHour(_ hour: Date, record: PredictionRecord?, into results: inout HourResults) {
        guard let record else {
            results.clearHours.insert(PredictionHistory.clockHour(hour))
            return
        }
        if isSavable(record) {
            results.save.append(record)
            return
        }
        results.clearHours.insert(PredictionHistory.clockHour(record.date))
        if RiskLevel(rawValue: record.overall) == .higher {
            results.alertOnly.append(record)
        }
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
