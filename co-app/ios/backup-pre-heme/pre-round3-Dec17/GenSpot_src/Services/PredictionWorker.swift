import Foundation
import CoreGraphics

// MARK: - Predictions off the main thread
//
// A tap can ask for a lot of Core ML work: the worst of up to 8 forecast hours for the spot, the
// yard map (thousands of squares x rooms x hours), the wind-direction sweeps of GreenGates, and with
// north unknown 8 direction maps. Done on the main thread that froze the screen for seconds, so
// AppState hands it to a PredictionWorker and shows the answer when it comes back.
//
// Nothing here changes an answer: PredictionWorkflow.compute is exactly the work runPrediction()
// used to do (the worst forecast hour, then one predict(...mapHours:...)), and finalAnswer is
// exactly its demo-house and live-forecast caps. Only WHEN the answer arrives changes.

/// Owns the one predictor (and so its ForecastZoneCache and the Core ML model) and runs every
/// prediction on one serial queue, so two predictions never use the model or the cache at the same
/// time: the on-screen answer and every hourly History check go through here.
///
/// Tickets make the newest request win: each on-screen request takes a new ticket, and a request
/// whose ticket is no longer the newest when its turn on the queue comes is skipped (returns nil)
/// without running. A request already running is not interrupted (Core ML can't be stopped half
/// way), but `isCurrent` lets it skip its later stages. Hourly checks pass no ticket and are never
/// skipped.
final class PredictionWorker: @unchecked Sendable {
    // @unchecked Sendable: `predictor` is only used on `queue`, and `latest` only under `lock`.
    private let predictor: any COPredictor
    private let queue = DispatchQueue(label: "heme.prediction-worker", qos: .userInitiated)
    private let lock = NSLock()
    private var latest = 0

    init(predictor: any COPredictor) {
        self.predictor = predictor
    }

    /// A new ticket. Every request holding an older ticket that hasn't started yet will be skipped.
    func newTicket() -> Int {
        lock.lock()
        defer { lock.unlock() }
        latest &+= 1
        return latest
    }

    /// Makes every ticket handed out so far old (nothing should be shown any more).
    func invalidateTickets() {
        _ = newTicket()
    }

    /// True while `ticket` is the newest one.
    func isLatest(_ ticket: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return ticket == latest
    }

    /// Runs `work` on the worker's serial queue (off the main thread) and returns its result.
    /// With a ticket: nil, without running `work`, if the ticket is no longer the newest when its
    /// turn comes; `work` gets `isCurrent` to check again between its own stages. With no ticket
    /// (hourly checks): always runs, and `isCurrent` is always true.
    func run<T>(ticket: Int?,
                _ work: @escaping @Sendable (_ predictor: any COPredictor, _ isCurrent: () -> Bool) -> T?) async -> T? {
        await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            queue.async {
                let isCurrent: () -> Bool = {
                    guard let ticket = ticket else { return true }
                    return self.isLatest(ticket)
                }
                guard isCurrent() else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: work(self.predictor, isCurrent))
            }
        }
    }
}

/// Everything one on-screen prediction is worked out from, copied off AppState on the main thread
/// (plain values only, so the work never touches AppState).
struct PredictionJob {
    let house: HouseModel
    let generator: GeneratorPlacement
    /// AppState.weather when the request was made (used as is without forecast weather, or when no
    /// forecast hour is usable).
    let weather: Weather
    /// With forecast weather: AppState.forecastHours(at:).hours (each hour's start and Weather).
    /// nil without forecast weather.
    let forecastHours: [(start: Date, weather: Weather)]?
    let yearBuilt: YearBuilt
    let generatorType: GeneratorType
    let generatorSize: GeneratorSize
    /// True when `weather` is Heme's built-in example (AppState.weatherBasis == .example): its wind
    /// direction is made up, so compute(...) rates the spot with the worst of 9 directions (the
    /// example's own and NorthSafety's 8), see computeExampleWeather. False for the live forecast
    /// and for weather set by hand (those run exactly as before).
    var weatherIsExample: Bool = false
}

/// What the worker sends back: the model's answer before AppState's caps, and the weather it used.
struct PredictionOutcome {
    /// predict(...mapHours:...) as the predictor gave it (no demo-house or forecast cap yet).
    let answer: Prediction
    /// The weather the spot was worked out with: the worst forecast hour, or the job's weather.
    let weather: Weather
    /// The start of the worst forecast hour. nil when no forecast hour was used.
    let worstHourStart: Date?
    /// The forecast hours the yard map covers (empty without forecast weather).
    let mapHours: [Weather]
}

/// The pure steps of a prediction (no AppState, no main thread), so they can run on the worker
/// and be tested on their own.
enum PredictionWorkflow {
    /// Shown while a new answer is being worked out (see working(from:keepZone:nearestOpeningMeters:)).
    static let workingHeadline = "Working out this spot… Until the answer shows, treat it as Warning: CO could still reach dangerous levels here."
    /// The same while the answer on screen was High risk: it stays High risk until the new one shows.
    static let workingHeadlineHigh = "Working out this spot… The last answer was High risk: treat it as High risk until the new one shows."

    /// The work runPrediction() did on the main thread, unchanged: with forecast weather, each
    /// forecast hour is tried for the spot (rooms only) and the worst becomes the spot's weather;
    /// then the full answer (spot, rooms and the yard map over every forecast hour) is worked out
    /// once with it. nil when `isCurrent()` turns false after the hour search (a newer request
    /// was made: the expensive yard map is skipped, the newer request does it).
    /// Example weather (judge review, Dec 17) instead goes through computeExampleWeather: the
    /// worst of 9 wind directions for the spot. Live forecast and hand-set runs are unchanged.
    static func compute(_ job: PredictionJob, with model: any COPredictor,
                        isCurrent: () -> Bool) -> PredictionOutcome? {
        // Example weather (not live, not set by hand): its direction is made up, so the spot gets
        // the worst of 9 directions. With north unknown the predictor already sweeps 8 directions.
        if job.forecastHours == nil, job.weatherIsExample, job.house.isNorthKnown {
            return computeExampleWeather(job, with: model, isCurrent: isCurrent)
        }
        var weather = job.weather
        var worstStart: Date?
        var mapHours: [Weather] = []
        if let hours = job.forecastHours {
            if let worst = worstForecastHour(of: hours, house: job.house, generator: job.generator,
                                             yearBuilt: job.yearBuilt, generatorType: job.generatorType,
                                             generatorSize: job.generatorSize, using: model) {
                weather = worst.weather
                worstStart = worst.start
            }
            mapHours = hours.map { $0.weather }
            guard isCurrent() else { return nil }
        }
        let answer = model.predict(house: job.house, generator: job.generator, weather: weather,
                                   mapHours: mapHours, yearBuilt: job.yearBuilt,
                                   generatorType: job.generatorType, generatorSize: job.generatorSize)
        return PredictionOutcome(answer: answer, weather: weather, worstHourStart: worstStart,
                                 mapHours: mapHours)
    }

    /// Added to each room's reason when the spot was rated with example weather.
    static let exampleWeatherNote = "Example weather, so this is the worst of 9 wind directions."

    /// The example weather and the same weather with the wind from NorthSafety's 8 directions (the
    /// example's own direction first; a direction already in the list is not tried twice).
    static func exampleDirections(_ w: Weather) -> [Weather] {
        var out: [Weather] = [w]
        for d in NorthSafety.sweepWeathers(w) where !out.contains(d) { out.append(d) }
        return out
    }

    /// Example weather: the spot (rooms only, cheap) is worked out for each of the 9 directions
    /// of exampleDirections, and the answer is the worst, ranked like worstForecastHour (red >
    /// yellow > green, then the highest room; ties keep the earlier direction). Each room keeps its
    /// most serious level and highest ppm over the directions, so no direction can make the spot
    /// or a room look better than it might be. The yard map is the example direction's, exactly
    /// as before (one map, cached between taps; never green without the live forecast anyway).
    /// A direction the model couldn't work out (didNotRun) makes the whole answer "couldn't work
    /// out this spot", unless another direction is already High risk. nil when superseded.
    static func computeExampleWeather(_ job: PredictionJob, with model: any COPredictor,
                                      isCurrent: () -> Bool) -> PredictionOutcome? {
        var runs: [Prediction] = []
        var chosen: (index: Int, rank: Int, ppm: Double)?
        for (i, w) in exampleDirections(job.weather).enumerated() {
            let p = model.predictRooms(house: job.house, generator: job.generator, weather: w,
                                       yearBuilt: job.yearBuilt, generatorType: job.generatorType,
                                       generatorSize: job.generatorSize)
            runs.append(p)
            if p.didNotRun { continue }
            let rank = NorthSafety.rank(p.overall)
            let ppm = p.rooms.map(\.peakPPM).filter(\.isFinite).max() ?? 0
            if let c = chosen, (rank, ppm) <= (c.rank, c.ppm) { continue }   // ties keep the earlier one
            chosen = (index: i, rank: rank, ppm: ppm)
        }
        guard isCurrent() else { return nil }
        // The map (and the drawing's weather): the example direction, as before.
        let map = model.predict(house: job.house, generator: job.generator, weather: job.weather,
                                mapHours: [], yearBuilt: job.yearBuilt,
                                generatorType: job.generatorType, generatorSize: job.generatorSize)
        var failed: Prediction? = runs.first(where: { $0.didNotRun })
        if failed == nil, map.didNotRun { failed = map }
        guard let c = chosen else {
            // No direction could be worked out at all.
            return PredictionOutcome(answer: failed ?? map, weather: job.weather, worstHourStart: nil,
                                     mapHours: [])
        }
        let spot = runs[c.index]
        if let failed = failed, spot.overall != .higher {
            return PredictionOutcome(answer: failed, weather: job.weather, worstHourStart: nil,
                                     mapHours: [])
        }
        let answer = Prediction(rooms: mergedRooms(runs.filter { !$0.didNotRun }, note: exampleWeatherNote),
                                overall: spot.overall, headline: spot.headline,
                                nearestOpeningMeters: spot.nearestOpeningMeters,
                                isPlaceholder: runs.contains(where: { $0.isPlaceholder }) || map.isPlaceholder,
                                openingIntensity: mergedIntensity(runs + [map]),
                                zone: map.didNotRun ? [] : map.zone, zoneHours: 1,
                                greenGateReason: spot.greenGateReason)
        return PredictionOutcome(answer: answer, weather: job.weather, worstHourStart: nil, mapHours: [])
    }

    /// Each room (matched by id, in the first run's order of rooms) with its most serious level
    /// and its highest ppm over `runs`; the reason of the run with the highest ppm, plus `note`.
    /// Sorted highest ppm first, like every answer.
    static func mergedRooms(_ runs: [Prediction], note: String) -> [RoomResult] {
        guard let first = runs.first else { return [] }
        var highest: [UUID: RoomResult] = [:]
        var level: [UUID: RiskLevel] = [:]
        for run in runs {
            for r in run.rooms {
                let current = highest[r.id]?.peakPPM ?? -Double.infinity
                if r.peakPPM > current || highest[r.id] == nil { highest[r.id] = r }
                level[r.id] = NorthSafety.worse(level[r.id] ?? .lower, r.level)
            }
        }
        return first.rooms.compactMap { r -> RoomResult? in
            guard let w = highest[r.id] else { return nil }
            let reason = w.reason.isEmpty ? note : w.reason + " (" + note + ")"
            return RoomResult(id: w.id, name: w.name, isBedroom: w.isBedroom, peakPPM: w.peakPPM,
                              level: level[w.id] ?? w.level, reason: reason)
        }.sorted { $0.peakPPM > $1.peakPPM }
    }

    /// Each opening's highest outdoor CO over `runs` (for the drawing).
    static func mergedIntensity(_ runs: [Prediction]) -> [UUID: Double] {
        var out: [UUID: Double] = [:]
        for run in runs {
            for (id, v) in run.openingIntensity { out[id] = max(out[id] ?? 0, v) }
        }
        return out
    }

    /// The forecast hour that is worst for the spot, ranked red > yellow > green, then by the
    /// highest predicted room. nil when there are no usable forecast hours. Ties keep the earlier
    /// hour. (Moved unchanged from AppState.worstForecastHour.)
    static func worstForecastHour(of hours: [(start: Date, weather: Weather)], house: HouseModel,
                                  generator: GeneratorPlacement, yearBuilt: YearBuilt,
                                  generatorType: GeneratorType, generatorSize: GeneratorSize,
                                  using model: any COPredictor) -> (start: Date, weather: Weather)? {
        var best: (start: Date, weather: Weather, rank: Int, ppm: Double)?
        for hour in hours {
            let p = model.predictRooms(house: house, generator: generator, weather: hour.weather,
                                       yearBuilt: yearBuilt, generatorType: generatorType,
                                       generatorSize: generatorSize)
            let rank = NorthSafety.rank(p.overall)
            let ppm = p.rooms.map(\.peakPPM).filter(\.isFinite).max() ?? 0
            if let b = best, (rank, ppm) <= (b.rank, b.ppm) { continue }   // ties keep the earlier hour
            best = (start: hour.start, weather: hour.weather, rank: rank, ppm: ppm)
        }
        guard let b = best else { return nil }
        return (start: b.start, weather: b.weather)
    }

    /// AppState's caps on the model's answer, unchanged from runPrediction():
    /// - the built-in demo house: every Lower risk becomes Warning (SafetyRules.demoHouseHeadline);
    /// - a fresh live forecast with hours to come (`lowerAllowed`): Lower risk is kept, and its
    ///   headline names how many forecast hours it covers;
    /// - otherwise (example weather, set by hand, stale or used-up forecast): every Lower risk
    ///   becomes Warning (SafetyRules.needsForecastHeadline).
    /// A spot that only a GreenGates rule kept from Lower risk still counts as "would be lower", so
    /// the older reason (demo house, then the live forecast) is named first.
    static func finalAnswer(_ raw: Prediction, usingDemoHouse: Bool, lowerAllowed: Bool,
                            distanceToOutline d: Double, forecastHourCount: Int) -> Prediction {
        var answer = raw
        let blockedOnlyByGate = answer.greenGateReason != nil
        if usingDemoHouse {
            let headline = SafetyRules.demoHouseHeadline(distanceToOutline: d)
            answer = answer.cappedAtWarning(lowerBecomes: headline)
            if blockedOnlyByGate { answer = answer.withHeadline(headline) }
        } else if lowerAllowed {
            if answer.overall == .lower {
                answer = answer.withHeadline(SafetyRules.lowerHeadlineFor(forecastHours: forecastHourCount))
            }
        } else {
            let headline = SafetyRules.needsForecastHeadline(distanceToOutline: d)
            answer = answer.cappedAtWarning(lowerBecomes: headline)
            if blockedOnlyByGate { answer = answer.withHeadline(headline) }
        }
        return answer
    }

    /// What `AppState.prediction` holds while the answer for new inputs is being worked out.
    /// Never green, and never a ppm number on a non-red stand-in:
    /// - the answer on screen was High risk (red): it stays High risk (workingHeadlineHigh), and
    ///   each room that was red stays red with its ppm, so a red badge never flashes to yellow
    ///   (for example on the clock-only recheck each forecast hour). Other rooms become Warning;
    /// - otherwise: no verdict at all. The spot is Warning with workingHeadline (so no ppm number is
    ///   shown, see SafetyRules.showsRoomPPM), and every room is Warning with no reason.
    /// The yard map is kept as it was only when `keepZone` (AppState: only the generator moved, with
    /// north set, so the map is exactly the one the new answer will have); otherwise every square
    /// becomes Warning with no ppm (a red square stays red), so no BEST SPOT can be offered from a
    /// map for other inputs.
    /// The room ppm and the opening glow are kept for the drawings only (no number is shown on
    /// Warning), so the scene doesn't flash while the answer is worked out.
    static func working(from shown: Prediction?, keepZone: Bool, nearestOpeningMeters: Double) -> Prediction {
        let keepRed = shown.map { $0.overall == .higher && !$0.didNotRun } ?? false
        let rooms: [RoomResult] = (shown?.rooms ?? []).map { r in
            RoomResult(id: r.id, name: r.name, isBedroom: r.isBedroom, peakPPM: r.peakPPM,
                       level: (keepRed && r.level == .higher) ? .higher : .cantTell, reason: "")
        }
        let oldZone = shown?.zone ?? []
        let zone: [ZoneCell] = keepZone ? oldZone : oldZone.map { c in
            ZoneCell(center: c.center, level: c.level == .higher ? .higher : .cantTell, worstPPM: nil)
        }
        return Prediction(rooms: rooms, overall: keepRed ? .higher : .cantTell,
                          headline: keepRed ? workingHeadlineHigh : workingHeadline,
                          nearestOpeningMeters: nearestOpeningMeters, isPlaceholder: false,
                          openingIntensity: shown?.openingIntensity ?? [:], zone: zone,
                          zoneHours: shown?.zoneHours ?? 1)
    }
}
