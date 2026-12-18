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

    /// The work runPrediction() did on the main thread, unchanged: with forecast weather, each
    /// forecast hour is tried for the spot (rooms only) and the worst becomes the spot's weather;
    /// then the full answer (spot, rooms and the yard map over every forecast hour) is worked out
    /// once with it. nil when `isCurrent()` turns false after the hour search (a newer request
    /// was made: the expensive yard map is skipped, the newer request does it).
    static func compute(_ job: PredictionJob, with model: any COPredictor,
                        isCurrent: () -> Bool) -> PredictionOutcome? {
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

    /// What `AppState.prediction` holds while the answer for new inputs is being worked out: no
    /// verdict at all. The spot is Warning with workingHeadline (so no ppm number is shown, see
    /// SafetyRules.showsRoomPPM), every room is Warning with no reason, and nothing is green.
    /// The yard map is kept as it was only when `keepZone` (AppState: only the generator moved, with
    /// north set, so the map is exactly the one the new answer will have); otherwise every square
    /// becomes Warning with no ppm, so no BEST SPOT can be offered from a map for other inputs.
    /// The room ppm and the opening glow are kept for the drawings only (no number is shown on
    /// Warning), so the scene doesn't flash while the answer is worked out.
    static func working(from shown: Prediction?, keepZone: Bool, nearestOpeningMeters: Double) -> Prediction {
        let rooms: [RoomResult] = (shown?.rooms ?? []).map { r in
            RoomResult(id: r.id, name: r.name, isBedroom: r.isBedroom, peakPPM: r.peakPPM,
                       level: .cantTell, reason: "")
        }
        let oldZone = shown?.zone ?? []
        let zone: [ZoneCell] = keepZone ? oldZone : oldZone.map { c in
            ZoneCell(center: c.center, level: .cantTell, worstPPM: nil)
        }
        return Prediction(rooms: rooms, overall: .cantTell, headline: workingHeadline,
                          nearestOpeningMeters: nearestOpeningMeters, isPlaceholder: false,
                          openingIntensity: shown?.openingIntensity ?? [:], zone: zone,
                          zoneHours: shown?.zoneHours ?? 1)
    }
}
