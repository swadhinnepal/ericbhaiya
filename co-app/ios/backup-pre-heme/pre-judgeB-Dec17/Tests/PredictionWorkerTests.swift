import XCTest
import Foundation
import Combine
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// PredictionWorkerTests.swift
//
// The prediction runs off the main thread (Services/PredictionWorker.swift). These tests check that
// only the timing changed:
//   - the worker runs one prediction at a time, skips requests that are no longer the newest,
//     and never skips an hourly check;
//   - PredictionWorkflow.compute / worstForecastHour / finalAnswer do exactly what
//     AppState.runPrediction() did before;
//   - the "working" stand-in never shows a verdict (nothing green, no ppm);
//   - AppState shows only the newest answer, never one for inputs that are no longer on screen.
// None of them needs the Core ML model: a stand-in predictor returns canned answers.

/// A COPredictor that returns canned answers, notes what it was asked, and counts how many
/// predictions run at the same time. `answer` picks the level and ppm from the weather.
final class FakePredictor: COPredictor {
    private let lock = NSLock()
    private var running = 0
    private var _maxRunning = 0
    private var _fullCalls: [(x: Double, weather: Weather, mapHours: Int)] = []
    private var _roomsCalls = 0
    private let delay: TimeInterval
    private let answer: (Weather) -> (level: RiskLevel, ppm: Double)

    init(delay: TimeInterval = 0,
         answer: @escaping (Weather) -> (level: RiskLevel, ppm: Double) = { _ in (level: .higher, ppm: 20) }) {
        self.delay = delay
        self.answer = answer
    }

    var maxRunning: Int { lock.lock(); defer { lock.unlock() }; return _maxRunning }
    var roomsCalls: Int { lock.lock(); defer { lock.unlock() }; return _roomsCalls }
    /// The generator x (plan metres) of every full predict(...mapHours:...) call, in order.
    var fullPredictXs: [Double] { lock.lock(); defer { lock.unlock() }; return _fullCalls.map { $0.x } }
    var fullCalls: [(x: Double, weather: Weather, mapHours: Int)] {
        lock.lock(); defer { lock.unlock() }; return _fullCalls
    }

    private func enter() {
        lock.lock()
        running += 1
        _maxRunning = max(_maxRunning, running)
        lock.unlock()
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
    }

    private func leave() {
        lock.lock()
        running -= 1
        lock.unlock()
    }

    private func canned(_ generator: GeneratorPlacement, _ weather: Weather) -> Prediction {
        let a = answer(weather)
        let room = RoomResult(id: UUID(), name: "Room", isBedroom: true, peakPPM: a.ppm, level: a.level, reason: "r")
        return Prediction(rooms: [room], overall: a.level, headline: "x=\(Int(generator.position.x))",
                          nearestOpeningMeters: 5, isPlaceholder: false, openingIntensity: [:],
                          zone: [ZoneCell(center: CGPoint(x: 0, y: 20), level: a.level, worstPPM: a.ppm)])
    }

    func predict(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                 yearBuilt: YearBuilt, generatorType: GeneratorType, generatorSize: GeneratorSize) -> Prediction {
        predict(house: house, generator: generator, weather: weather, mapHours: [],
                yearBuilt: yearBuilt, generatorType: generatorType, generatorSize: generatorSize)
    }

    func predictRooms(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                      yearBuilt: YearBuilt, generatorType: GeneratorType, generatorSize: GeneratorSize) -> Prediction {
        enter()
        defer { leave() }
        lock.lock()
        _roomsCalls += 1
        lock.unlock()
        return canned(generator, weather)
    }

    func predict(house: HouseModel, generator: GeneratorPlacement, weather: Weather, mapHours: [Weather],
                 yearBuilt: YearBuilt, generatorType: GeneratorType, generatorSize: GeneratorSize) -> Prediction {
        enter()
        defer { leave() }
        lock.lock()
        _fullCalls.append((x: Double(generator.position.x), weather: weather, mapHours: mapHours.count))
        lock.unlock()
        return canned(generator, weather)
    }
}

/// Wind speed picks the canned answer: 1 lower/1 ppm, 2 Warning/2, 3 and 4 High/3 (a tie), else High/1.
private func byWind(_ w: Weather) -> (level: RiskLevel, ppm: Double) {
    switch w.windSpeed {
    case 1: return (level: .lower, ppm: 1)
    case 2: return (level: .cantTell, ppm: 2)
    case 3, 4: return (level: .higher, ppm: 3)
    default: return (level: .higher, ppm: 1)
    }
}

final class PredictionWorkerTests: XCTestCase {

    // MARK: helpers

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func job(x: Double = 0, weather: Weather = Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 2),
                     hours: [(start: Date, weather: Weather)]? = nil) -> PredictionJob {
        PredictionJob(house: HouseModel.demo,
                      generator: GeneratorPlacement(position: CGPoint(x: x, y: 9), exhaustAngle: 0),
                      weather: weather, forecastHours: hours, yearBuilt: .unknown,
                      generatorType: .unknown, generatorSize: .unknown)
    }

    private func hour(_ i: Int, wind: Double) -> (start: Date, weather: Weather) {
        (start: start.addingTimeInterval(Double(i) * 3600),
         weather: Weather(windSpeed: wind, windFromDegrees: 200, outdoorTempC: 2))
    }

    private func greenPrediction(gateReason: String? = nil, overall: RiskLevel = .lower) -> Prediction {
        let rooms = [
            RoomResult(id: UUID(), name: "Bedroom", isBedroom: true, peakPPM: 0.5, level: overall, reason: "g"),
            RoomResult(id: UUID(), name: "Kitchen", isBedroom: false, peakPPM: 0.2, level: .lower, reason: "g"),
        ]
        let zone = [
            ZoneCell(center: CGPoint(x: 0, y: 20), level: .lower, worstPPM: 0.3),
            ZoneCell(center: CGPoint(x: 2, y: 20), level: .higher, worstPPM: 30),
        ]
        return Prediction(rooms: rooms, overall: overall, headline: "model headline", nearestOpeningMeters: 9,
                          isPlaceholder: false, openingIntensity: [:], zone: zone, zoneHours: 3,
                          greenGateReason: gateReason)
    }

    private func hasGreen(_ p: Prediction) -> Bool {
        p.overall == .lower || p.rooms.contains { $0.level == .lower } || p.zone.contains { $0.level == .lower }
    }

    @MainActor
    private func waitUntilIdle(_ state: AppState, timeout: TimeInterval = 2) async {
        let end = Date().addingTimeInterval(timeout)
        while state.isPredicting, Date() < end {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    // MARK: the worker

    func testWorkerRunsOnePredictionAtATime() async {
        let fake = FakePredictor(delay: 0.01)
        let worker = PredictionWorker(predictor: fake)
        let finished = await withTaskGroup(of: Bool.self, returning: Int.self) { group in
            for i in 0..<6 {
                group.addTask {
                    let p: Prediction? = await worker.run(ticket: nil) { model, _ in
                        model.predictRooms(house: HouseModel.demo,
                                           generator: GeneratorPlacement(position: CGPoint(x: Double(i), y: 9),
                                                                         exhaustAngle: 0),
                                           weather: Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 2),
                                           yearBuilt: .unknown, generatorType: .unknown, generatorSize: .unknown)
                    }
                    return p != nil
                }
            }
            var count = 0
            for await ok in group where ok { count += 1 }
            return count
        }
        XCTAssertEqual(finished, 6, "hourly-style requests (no ticket) are never skipped")
        XCTAssertEqual(fake.roomsCalls, 6)
        XCTAssertEqual(fake.maxRunning, 1, "two predictions must never use the model at the same time")
    }

    func testOlderTicketIsSkippedAndNewestRuns() async {
        let worker = PredictionWorker(predictor: FakePredictor())
        let old = worker.newTicket()
        let newest = worker.newTicket()
        XCTAssertFalse(worker.isLatest(old))
        XCTAssertTrue(worker.isLatest(newest))
        let skipped: Int? = await worker.run(ticket: old) { _, _ in 1 }
        let ran: Int? = await worker.run(ticket: newest) { _, _ in 2 }
        let hourly: Int? = await worker.run(ticket: nil) { _, _ in 3 }
        XCTAssertNil(skipped, "a request that is no longer the newest doesn't run")
        XCTAssertEqual(ran, 2)
        XCTAssertEqual(hourly, 3)
        worker.invalidateTickets()
        XCTAssertFalse(worker.isLatest(newest))
    }

    func testIsCurrentTurnsFalseWhenANewerRequestArrives() async {
        let worker = PredictionWorker(predictor: FakePredictor())
        let ticket = worker.newTicket()
        let seen: [Bool]? = await worker.run(ticket: ticket) { _, isCurrent in
            let before = isCurrent()
            _ = worker.newTicket()          // a newer request while this one runs
            return [before, isCurrent()]
        }
        XCTAssertEqual(seen, [true, false])
    }

    // MARK: PredictionWorkflow.compute (the work runPrediction() did)

    func testComputeWithoutForecastUsesTheWeatherAsIs() {
        let fake = FakePredictor(answer: byWind)
        let w = Weather(windSpeed: 2, windFromDegrees: 120, outdoorTempC: 5)
        let out = PredictionWorkflow.compute(job(x: 7, weather: w), with: fake, isCurrent: { true })
        XCTAssertNotNil(out)
        XCTAssertEqual(out?.weather, w)
        XCTAssertNil(out?.worstHourStart)
        XCTAssertEqual(out?.mapHours.count, 0)
        XCTAssertEqual(fake.roomsCalls, 0, "no forecast: no hour search")
        XCTAssertEqual(fake.fullCalls.count, 1)
        XCTAssertEqual(fake.fullCalls.first?.weather, w)
        XCTAssertEqual(fake.fullCalls.first?.mapHours, 0)
        XCTAssertEqual(out?.answer.headline, "x=7")
    }

    func testComputeWithForecastUsesTheWorstHourAndEveryHourForTheMap() {
        let fake = FakePredictor(answer: byWind)
        let hours = [hour(0, wind: 1), hour(1, wind: 2), hour(2, wind: 3), hour(3, wind: 4), hour(4, wind: 5)]
        let out = PredictionWorkflow.compute(job(hours: hours), with: fake, isCurrent: { true })
        XCTAssertEqual(fake.roomsCalls, hours.count, "each forecast hour is tried for the spot")
        XCTAssertEqual(out?.worstHourStart, hours[2].start, "High beats Warning beats Lower; ties keep the earlier hour")
        XCTAssertEqual(out?.weather, hours[2].weather)
        XCTAssertEqual(out?.mapHours, hours.map { $0.weather })
        XCTAssertEqual(fake.fullCalls.count, 1)
        XCTAssertEqual(fake.fullCalls.first?.weather, hours[2].weather)
        XCTAssertEqual(fake.fullCalls.first?.mapHours, hours.count)
    }

    func testWorstHourRanksByLevelThenPPMAndKeepsTheEarlierOnATie() {
        let fake = FakePredictor(answer: byWind)
        let g = GeneratorPlacement(position: CGPoint(x: 0, y: 9), exhaustAngle: 0)
        func worst(_ hs: [(start: Date, weather: Weather)]) -> Date? {
            PredictionWorkflow.worstForecastHour(of: hs, house: HouseModel.demo, generator: g,
                                                 yearBuilt: .unknown, generatorType: .unknown,
                                                 generatorSize: .unknown, using: fake)?.start
        }
        // level first: a High hour with fewer ppm (wind 5: High, 1 ppm) beats a Warning hour with more
        XCTAssertEqual(worst([hour(0, wind: 2), hour(1, wind: 5)]), hour(1, wind: 5).start)
        // then ppm: High 3 ppm beats High 1 ppm
        XCTAssertEqual(worst([hour(0, wind: 5), hour(1, wind: 3)]), hour(1, wind: 3).start)
        // a tie keeps the earlier hour
        XCTAssertEqual(worst([hour(0, wind: 3), hour(1, wind: 4)]), hour(0, wind: 3).start)
        XCTAssertNil(worst([]))
    }

    func testComputeSkipsTheMapWhenSupersededDuringTheHourSearch() {
        let fake = FakePredictor(answer: byWind)
        let hours = [hour(0, wind: 1), hour(1, wind: 3)]
        let out = PredictionWorkflow.compute(job(hours: hours), with: fake, isCurrent: { false })
        XCTAssertNil(out)
        XCTAssertEqual(fake.fullCalls.count, 0, "the expensive yard map is left to the newer request")
    }

    // MARK: PredictionWorkflow.finalAnswer (the caps runPrediction() applied)

    func testDemoHouseNeverShowsLowerRisk() {
        let d = 8.0
        let p = PredictionWorkflow.finalAnswer(greenPrediction(), usingDemoHouse: true, lowerAllowed: true,
                                               distanceToOutline: d, forecastHourCount: 8)
        XCTAssertFalse(hasGreen(p))
        XCTAssertEqual(p.overall, .cantTell)
        XCTAssertEqual(p.headline, SafetyRules.demoHouseHeadline(distanceToOutline: d))
    }

    func testLowerRiskOnlyWithAFreshForecast() {
        let d = 8.0
        let kept = PredictionWorkflow.finalAnswer(greenPrediction(), usingDemoHouse: false, lowerAllowed: true,
                                                  distanceToOutline: d, forecastHourCount: 5)
        XCTAssertEqual(kept.overall, .lower)
        XCTAssertEqual(kept.headline, SafetyRules.lowerHeadlineFor(forecastHours: 5))
        XCTAssertTrue(kept.zone.contains { $0.level == .lower })

        let capped = PredictionWorkflow.finalAnswer(greenPrediction(), usingDemoHouse: false, lowerAllowed: false,
                                                    distanceToOutline: d, forecastHourCount: 5)
        XCTAssertFalse(hasGreen(capped))
        XCTAssertEqual(capped.headline, SafetyRules.needsForecastHeadline(distanceToOutline: d))
    }

    func testGateOnlyWarningNamesTheOlderReasonFirst() {
        let d = 8.0
        let gated = greenPrediction(gateReason: "garage", overall: .cantTell)
        let demo = PredictionWorkflow.finalAnswer(gated, usingDemoHouse: true, lowerAllowed: true,
                                                  distanceToOutline: d, forecastHourCount: 8)
        XCTAssertEqual(demo.headline, SafetyRules.demoHouseHeadline(distanceToOutline: d))
        let stale = PredictionWorkflow.finalAnswer(gated, usingDemoHouse: false, lowerAllowed: false,
                                                   distanceToOutline: d, forecastHourCount: 8)
        XCTAssertEqual(stale.headline, SafetyRules.needsForecastHeadline(distanceToOutline: d))
        let fresh = PredictionWorkflow.finalAnswer(gated, usingDemoHouse: false, lowerAllowed: true,
                                                   distanceToOutline: d, forecastHourCount: 8)
        XCTAssertEqual(fresh.headline, "model headline", "with a fresh forecast the gate's own headline stays")
    }

    func testHighRiskIsNeverChangedByTheCaps() {
        let red = greenPrediction(overall: .higher)
        for (demo, allowed) in [(true, true), (false, true), (false, false)] {
            let p = PredictionWorkflow.finalAnswer(red, usingDemoHouse: demo, lowerAllowed: allowed,
                                                   distanceToOutline: 8, forecastHourCount: 8)
            XCTAssertEqual(p.overall, .higher)
            XCTAssertEqual(p.headline, "model headline")
        }
    }

    // MARK: the "working" stand-in

    func testWorkingStandInShowsNoVerdict() {
        let shown = greenPrediction()
        let p = PredictionWorkflow.working(from: shown, keepZone: false, nearestOpeningMeters: 4)
        XCTAssertFalse(hasGreen(p), "nothing green while the new answer is worked out")
        XCTAssertEqual(p.overall, .cantTell)
        XCTAssertEqual(p.headline, PredictionWorkflow.workingHeadline)
        XCTAssertEqual(p.nearestOpeningMeters, 4)
        XCTAssertTrue(p.rooms.allSatisfy { !SafetyRules.showsRoomPPM(room: $0.level, overall: p.overall) },
                      "no ppm number is shown for any room")
        XCTAssertTrue(p.zone.allSatisfy { $0.level == .cantTell && $0.worstPPM == nil })
        XCTAssertEqual(p.zone.map { $0.center }, shown.zone.map { $0.center })
        XCTAssertNil(p.greenGateReason)
    }

    func testWorkingStandInKeepsAMapThatStillHolds() {
        let shown = greenPrediction()
        let p = PredictionWorkflow.working(from: shown, keepZone: true, nearestOpeningMeters: 4)
        XCTAssertEqual(p.overall, .cantTell)
        XCTAssertTrue(p.rooms.allSatisfy { $0.level == .cantTell })
        XCTAssertEqual(p.zone.map { $0.id }, shown.zone.map { $0.id }, "the same map, untouched")
        XCTAssertEqual(p.zoneHours, shown.zoneHours)
    }

    func testWorkingStandInFromNothing() {
        let p = PredictionWorkflow.working(from: nil, keepZone: true, nearestOpeningMeters: 3)
        XCTAssertEqual(p.overall, .cantTell)
        XCTAssertTrue(p.rooms.isEmpty)
        XCTAssertTrue(p.zone.isEmpty)
    }

    // MARK: AppState: only the newest answer, only for the inputs on screen

    @MainActor
    func testAppStateShowsOnlyTheNewestAnswer() async {
        let fake = FakePredictor(delay: 0.01)
        let state = AppState(predictor: fake)
        var headlines: [String] = []
        let watch = state.$prediction.sink { headlines.append($0?.headline ?? "none") }
        defer { watch.cancel() }

        state.generator = GeneratorPlacement(position: CGPoint(x: 101, y: 9), exhaustAngle: 0)   // placed
        XCTAssertTrue(state.generatorPlaced)
        state.runPrediction()
        // At once, before any model work: no verdict for these inputs yet.
        XCTAssertTrue(state.isPredicting)
        XCTAssertEqual(state.prediction?.overall, .cantTell)
        XCTAssertEqual(state.prediction?.headline, PredictionWorkflow.workingHeadline)

        state.generator.position = CGPoint(x: 102, y: 9)
        state.runPrediction()
        state.generator.position = CGPoint(x: 103, y: 9)
        state.runPrediction()
        await waitUntilIdle(state)

        XCTAssertFalse(state.isPredicting)
        XCTAssertEqual(state.prediction?.headline, "x=103")
        XCTAssertEqual(fake.fullPredictXs, [103], "older requests still waiting are skipped")
        XCTAssertFalse(headlines.contains("x=101"))
        XCTAssertFalse(headlines.contains("x=102"))
    }

    @MainActor
    func testAnswerForInputsThatChangedIsNeverShown() async {
        let fake = FakePredictor(delay: 0.01)
        let state = AppState(predictor: fake)
        var headlines: [String] = []
        let watch = state.$prediction.sink { headlines.append($0?.headline ?? "none") }
        defer { watch.cancel() }

        state.generator = GeneratorPlacement(position: CGPoint(x: 201, y: 9), exhaustAngle: 0)
        state.runPrediction()
        state.generator.position = CGPoint(x: 202, y: 9)      // moved without asking for an answer
        await waitUntilIdle(state)

        XCTAssertEqual(state.prediction?.headline, "x=202", "worked out again for what is on screen")
        XCTAssertFalse(headlines.contains("x=201"), "the answer for the old spot never reached the screen")
    }

    @MainActor
    func testSameInputsKeepTheirAnswerWhileItIsWorkedOutAgain() async {
        let state = AppState(predictor: FakePredictor(delay: 0.01))
        state.generator = GeneratorPlacement(position: CGPoint(x: 301, y: 9), exhaustAngle: 0)
        state.runPrediction()
        await waitUntilIdle(state)
        XCTAssertEqual(state.prediction?.headline, "x=301")

        state.runPrediction()                      // nothing changed (e.g. Predict CO after a drag)
        XCTAssertTrue(state.isPredicting)
        XCTAssertEqual(state.prediction?.headline, "x=301", "still the answer for exactly these inputs")
        await waitUntilIdle(state)
        XCTAssertEqual(state.prediction?.headline, "x=301")

        state.refreshPredictionIfStale()           // nothing changed: nothing to do
        XCTAssertFalse(state.isPredicting)
    }

    @MainActor
    func testUnplacingDropsTheAnswerBeingWorkedOut() async {
        let state = AppState(predictor: FakePredictor(delay: 0.01))
        state.generator = GeneratorPlacement(position: CGPoint(x: 401, y: 9), exhaustAngle: 0)
        state.runPrediction()
        state.generatorPlaced = false
        state.runPrediction()
        XCTAssertNil(state.prediction)
        XCTAssertFalse(state.isPredicting)
        try? await Task.sleep(nanoseconds: 150_000_000)     // let the dropped request come back
        XCTAssertNil(state.prediction, "an answer for a generator that is no longer placed never shows")
    }

    @MainActor
    func testNoModelNoAnswer() {
        let state = AppState(predictor: nil)
        XCTAssertFalse(state.isModelAvailable)
        state.generator = GeneratorPlacement(position: CGPoint(x: 501, y: 9), exhaustAngle: 0)
        state.runPrediction()
        XCTAssertNil(state.prediction)
        XCTAssertFalse(state.isPredicting)
    }
}
