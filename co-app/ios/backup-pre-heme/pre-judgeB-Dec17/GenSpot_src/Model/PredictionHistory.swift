import Foundation

/// One saved answer. Heme has NO CO sensor: every record is a PREDICTION, never a measurement.
/// Most come from the user tapping "Predict CO" (source .tap, or nil in files saved before hourly
/// checks existed). Hourly records (source .hourly) re-run the prediction for the watched spot with
/// one clock hour's wind and temperature. The History screen must say "predicted", never
/// "reading", and never "safe".
struct PredictionRecord: Codable, Identifiable, Equatable {
    /// One room's predicted peak at that moment (the model's middle estimate).
    struct RoomPeak: Codable, Equatable {
        var name: String
        var isBedroom: Bool
        var peakPPM: Double
        /// RiskLevel.rawValue, the storage key ("Higher risk", "Can't tell - move it farther",
        /// "Lower predicted CO"). People see RiskLevel.label. Read it through
        /// PredictionRecord.level(forRoom:), which also re-reads records saved under the old rule.
        var level: String

        var riskLevel: RiskLevel? { RiskLevel(rawValue: level) }
    }

    /// Who made this record: the user tapping "Predict CO", or the hourly check.
    enum RecordSource: String, Codable {
        case tap, hourly
    }

    var id: UUID
    var date: Date
    /// RiskLevel.rawValue of the whole answer.
    var overall: String
    var rooms: [RoomPeak]
    /// Generator to the nearest opening that leads outside, metres.
    var nearestOpeningMeters: Double
    var windSpeed: Double
    var windFromDegrees: Double
    var outdoorTempC: Double
    /// GeneratorType.rawValue.
    var generatorType: String
    var usingDemoHouse: Bool
    /// True when the trained model was missing and the placeholder formula answered.
    var isPlaceholder: Bool

    // Added with hourly checks. All optional, so files saved before them still open.
    /// nil = an old record, which was always a tap.
    var source: RecordSource?
    /// true = this hour hadn't happened yet when it was worked out; the wind came from the forecast.
    var isForecast: Bool?
    /// Where the weather came from, e.g. "NWS forecast", "NWS observation KAUS", "Set by hand".
    var weatherBasis: String?
    /// Where the generator was (the watched spot), in plan metres.
    var generatorX: Double?
    var generatorY: Double?

    // Added with the three levels (Dec 17 2026). Optional, so older files still open.
    /// Which answer rule made this record. nil = an older record, from when "Higher" came from a
    /// x97 safety margin (5 ppm could be "Higher"). Those are shown by today's three levels, worked
    /// out again from their own predicted ppm: see PredictionRecord.threeLevel.
    var ruleVersion: Int?
    /// 2 = the three levels by real CO numbers: High risk at 9 ppm (Heme's cautious warning line, set
    ///     from EPA's 8-hour outdoor air standard), Warning, Lower risk.
    /// 3 = the same levels; GeneratorType.lowCO now means UL 2201 listed only (before, it also
    ///     covered PGMA G300), and the 3 ft rule is exactly 0.9144 m.
    /// Only `ruleVersion == nil` changes how levels are read back; see generatorLabel for 3.
    static let currentRule = 3

    // Added with the generator size (Dec 17 2026). Optional, so older files still open.
    /// GeneratorSize.rawValue. nil = saved before sizes existed: shown as "Not sure".
    var generatorSize: String?

    // Added with "Your generator" (Dec 17 2026). Optional, so older files still open.
    /// The user's name for the generator, else the catalog model ("Honda EU2200i"). nil = none.
    /// A label only: the answer used generatorType and generatorSize.
    var generatorModel: String?

    // Added with off-main-thread predictions (Dec 17 2026). Optional, so older files still open.
    /// true = the weather this record used had wind but no direction (Weather.windDirectionMissing):
    /// windFromDegrees is only a stand-in, so History says "no direction" instead of "from SW".
    /// nil = an older record (shown as before).
    var windDirectionMissing: Bool?
    /// Metres from the generator to the house outline box (HouseModel.distanceToOutline), the
    /// distance the 3 ft and 20 ft rules use. nil = an older record (only the opening distance).
    var distanceToOutlineMeters: Double?

    /// The generator size for people to read. Older records (no size saved) say "Not sure".
    var generatorSizeLabel: String { GeneratorSize.stored(generatorSize).label }

    /// True for a record made by the hourly check.
    var isHourly: Bool { source == .hourly }
    /// True when this hour's wind came from the forecast (the hour hadn't happened yet).
    var isForecastHour: Bool { isForecast ?? false }

    var overallLevel: RiskLevel? {
        guard let stored = RiskLevel(rawValue: overall) else { return nil }
        let level = ruleVersion == nil
            ? PredictionRecord.threeLevel(stored: stored, ppm: worstPPM, tooClose: tooCloseForOldRecord)
            : stored
        return capped(level)
    }

    /// A record the placeholder formula made is never shown as "Lower risk", whatever its rule
    /// version: the placeholder is not the validated model. Nor is a record of the demo house (not
    /// the user's home), or one saved before rule 3 (it never passed today's gates: confirmed
    /// openings, the live forecast, UL 2201 only for CO-reducing).
    private func capped(_ level: RiskLevel) -> RiskLevel {
        guard level == .lower else { return level }
        if isPlaceholder || usingDemoHouse || (ruleVersion ?? 0) < PredictionRecord.currentRule { return .cantTell }
        return level
    }

    /// The generator type for people to read. Records saved before rule 3 with the CO-reducing type
    /// may have meant a PGMA G300 generator (a CO shutoff only), so they say both.
    var generatorLabel: String {
        guard let type = GeneratorType(rawValue: generatorType) else { return generatorType }
        if type == .lowCO && (ruleVersion ?? 0) < 3 { return "CO-reducing (UL 2201 or PGMA G300)" }
        return type.label
    }

    /// For records saved before the three levels: the generator was right against the house
    /// (under 3 ft from an opening that leads outside; old records saved no outline distance),
    /// which is High risk by rule.
    private var tooCloseForOldRecord: Bool { nearestOpeningMeters < SafetyRules.minDistanceMeters }

    /// An answer saved under the old rule, shown by today's three levels. Lower risk is the same rule
    /// as before, so it stays. Otherwise 9 ppm or more is High risk, the 3 ft rule stays High risk,
    /// and the rest is a Warning.
    static func threeLevel(stored: RiskLevel, ppm: Double, tooClose: Bool) -> RiskLevel {
        if stored == .lower { return .lower }
        if ppm.isFinite, ppm >= SafetyRules.highRiskPPM { return .higher }
        if stored == .higher, tooClose { return .higher }
        return .cantTell
    }

    /// The highest predicted peak in any room.
    var worstPPM: Double { rooms.map(\.peakPPM).max() ?? 0 }

    /// The room with the highest predicted peak.
    var worstRoom: RoomPeak? { rooms.max(by: { $0.peakPPM < $1.peakPPM }) }

    /// The predicted peak for one room (by name), or the worst room when `room` is nil.
    /// nil when that room wasn't in this prediction.
    func peak(forRoom room: String?) -> Double? {
        guard let room else { return rooms.isEmpty ? nil : worstPPM }
        return rooms.first(where: { $0.name == room })?.peakPPM
    }

    /// The risk answer for one room (by name), or the overall answer when `room` is nil.
    func level(forRoom room: String?) -> RiskLevel? {
        guard let room else { return overallLevel }
        guard let r = rooms.first(where: { $0.name == room }), let stored = r.riskLevel else { return nil }
        let level = ruleVersion == nil
            ? PredictionRecord.threeLevel(stored: stored, ppm: r.peakPPM, tooClose: tooCloseForOldRecord)
            : stored
        return capped(level)
    }
}

/// The same type as PredictionRecord.RecordSource, so both spellings work.
typealias RecordSource = PredictionRecord.RecordSource

extension PredictionRecord {
    init(prediction p: Prediction, weather: Weather, generatorType: GeneratorType,
         usingDemoHouse: Bool, date: Date = Date(),
         source: RecordSource? = nil, isForecast: Bool? = nil, weatherBasis: String? = nil,
         generatorX: Double? = nil, generatorY: Double? = nil,
         generatorSize: GeneratorSize = .unknown, generatorModel: String? = nil,
         distanceToOutline: Double? = nil) {
        self.id = UUID()
        self.date = date
        self.overall = p.overall.rawValue
        self.rooms = p.rooms.map {
            RoomPeak(name: $0.name, isBedroom: $0.isBedroom, peakPPM: $0.peakPPM, level: $0.level.rawValue)
        }
        self.nearestOpeningMeters = p.nearestOpeningMeters
        self.windSpeed = weather.windSpeed
        self.windFromDegrees = weather.windFromDegrees
        self.outdoorTempC = weather.outdoorTempC
        self.generatorType = generatorType.rawValue
        self.usingDemoHouse = usingDemoHouse
        self.isPlaceholder = p.isPlaceholder
        self.source = source
        self.isForecast = isForecast
        self.weatherBasis = weatherBasis
        self.generatorX = generatorX
        self.generatorY = generatorY
        self.ruleVersion = PredictionRecord.currentRule
        self.generatorSize = generatorSize.rawValue
        self.generatorModel = generatorModel
        self.windDirectionMissing = weather.windDirectionMissing
        self.distanceToOutlineMeters = distanceToOutline
    }
}

// MARK: - Words for History (pure, so they are tested in DecisionRuleTests)

extension PredictionRecord {
    /// True when this record's wind had no direction (older records: false).
    var isWindDirectionMissing: Bool { windDirectionMissing ?? false }

    /// Metres to whole feet, as text. A number that isn't real shows as a dash.
    static func feetText(_ meters: Double) -> String {
        guard meters.isFinite, meters >= 0 else { return "—" }
        let feet = min(meters * 3.28084, 99_999)
        return "\(Int(feet.rounded()))"
    }

    /// "wind 2.0 m/s from SW", or "wind 2.0 m/s, no direction" when the hour had no direction
    /// (its saved direction is only a stand-in).
    var windText: String {
        let speed = windSpeed.isFinite ? String(format: "%.1f", windSpeed) : "—"
        if isWindDirectionMissing { return "wind \(speed) m/s, no direction" }
        let w = Weather(windSpeed: windSpeed, windFromDegrees: windFromDegrees, outdoorTempC: outdoorTempC)
        return "wind \(speed) m/s from \(w.windFromCompass)"
    }

    /// The distance shown on a History row, labelled by what it really is: "24 ft from the house"
    /// (the outline distance the rules use) when the record has it; older records only saved the
    /// opening distance, so "24 ft to nearest opening"; "no opening marked" when there was none.
    var distanceCaption: String {
        if let d = distanceToOutlineMeters, d.isFinite { return "\(Self.feetText(d)) ft from the house" }
        if nearestOpeningMeters >= HouseModel.noOpeningDistance { return "no opening marked" }
        return "\(Self.feetText(nearestOpeningMeters)) ft to nearest opening"
    }

    /// The same, for VoiceOver.
    var distanceSentence: String {
        if let d = distanceToOutlineMeters, d.isFinite { return "Generator \(Self.feetText(d)) feet from the house" }
        if nearestOpeningMeters >= HouseModel.noOpeningDistance { return "No opening marked as leading outside" }
        return "Generator \(Self.feetText(nearestOpeningMeters)) feet from the nearest opening"
    }
}

/// Every prediction, oldest first, saved on this phone only (Documents/prediction_history.json).
/// Nothing here is ever sent anywhere. Used from the main thread only (AppState and the History
/// screen). Hourly forecast records reach up to a day ahead, so the newest record may be in the future.
final class PredictionHistory: ObservableObject {
    @Published private(set) var records: [PredictionRecord] = []

    /// About 200 days of hourly checks; the oldest are dropped past this.
    static let maxRecords = 5000

    private let url: URL

    init(fileName: String = "prediction_history.json") {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        url = folder.appendingPathComponent(fileName)
        load()
    }

    /// The start of the clock hour that `date` falls in (e.g. 9:41 PM -> 9:00 PM).
    static func clockHour(_ date: Date) -> Date {
        Calendar.current.dateInterval(of: .hour, for: date)?.start ?? date
    }

    /// Adds one record and saves. A second tap within 20 s with the same answer replaces the
    /// first, so a double tap doesn't make two points (taps only; hourly records never merge).
    func add(_ record: PredictionRecord) {
        if !record.isHourly,
           let i = records.lastIndex(where: { !$0.isHourly }),
           record.date.timeIntervalSince(records[i].date) < 20,
           records[i].rooms == record.rooms {
            records.remove(at: i)
        }
        insertInOrder(record)
        trimAndSave()
    }

    /// Adds or replaces the hourly record for record.date's clock hour (one hourly record per hour).
    func upsertHourly(_ record: PredictionRecord) {
        upsertHourly(contentsOf: [record])
    }

    /// Same as upsertHourly(_:) for many hours at once, saving the file one time.
    func upsertHourly(contentsOf newRecords: [PredictionRecord]) {
        guard !newRecords.isEmpty else { return }
        // One record per clock hour; if two arrive for the same hour, the later one wins.
        var incoming: [Date: PredictionRecord] = [:]
        for r in newRecords {
            var hourly = r
            hourly.source = .hourly
            incoming[Self.clockHour(r.date)] = hourly
        }
        var kept = records.filter { r in
            !(r.isHourly && incoming[Self.clockHour(r.date)] != nil)
        }
        kept.append(contentsOf: incoming.values)
        records = kept.sorted { $0.date < $1.date }
        trimAndSave()
    }

    /// Removes hourly FORECAST records (hours not yet passed), e.g. when the watched spot moves.
    func removeHourlyForecasts() {
        let now = Date()
        let before = records.count
        records.removeAll { r in
            r.isHourly && r.isForecastHour && r.date.addingTimeInterval(3600) > now
        }
        if records.count != before { save() }
    }

    /// Deletes every saved prediction.
    func clear() {
        records = []
        save()
    }

    /// Room names that appear in the history, newest house first, each once.
    var roomNames: [String] {
        var seen = Set<String>()
        var names: [String] = []
        for r in records.reversed() {
            for room in r.rooms where !seen.contains(room.name) {
                seen.insert(room.name)
                names.append(room.name)
            }
        }
        return names
    }

    /// Records whose date falls in [start, end), oldest first.
    func predictions(from start: Date, to end: Date) -> [PredictionRecord] {
        records.filter { $0.date >= start && $0.date < end }
    }

    /// Puts a record after every record with the same or an earlier date (keeps oldest first).
    private func insertInOrder(_ record: PredictionRecord) {
        let at = records.firstIndex(where: { $0.date > record.date }) ?? records.count
        records.insert(record, at: at)
    }

    private func trimAndSave() {
        if records.count > Self.maxRecords {
            records.removeFirst(records.count - Self.maxRecords)
        }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: url) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let saved = try? dec.decode([PredictionRecord].self, from: data) {
            records = saved.sorted { $0.date < $1.date }
        }
    }

    private func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(records) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
