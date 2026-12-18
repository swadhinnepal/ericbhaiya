import XCTest
import Foundation
import CoreGraphics
@testable import GenSpot

// FailureModeTests.swift (W7-3, Dec 18)
//
// eric's failure testing: for each thing that can go wrong, the app gives NO green (or no verdict at
// all), says something short and clear (never the word "safe"), and never crashes.
//   1. Weather unavailable: no network, NWS errors, unreadable or empty answers, a forecast older than
//      3 h, an hour with wind but no direction, absurd numbers.
//   2. Location denied: no live forecast (never green); north unknown (the worst of 8 directions).
//   3. Missing inputs: demo house, no rooms, no outside openings, unchecked openings, generator not
//      placed, no distance, generator inside the house, unknown generator size.
//   4. Corrupted predictions: model missing, damaged model inputs (NaN, infinity, a missing feature,
//      the wrong number of rows), outputs that aren't numbers, a predictor that fails; damaged saved
//      History, house and generator-choice files.
//   5. Notifications denied: High risk is still shown, nothing traps.
// No network, no location, no real user data: saved files go to uniquely named temp files, settings
// to fresh UserDefaults suites, and AppState is only given inputs (never asked to save).
// Reuses FakePredictor and DirectionFake (PredictionWorkerTests) and the real model trees
// (CoreMLParityTests.predictor; those tests skip if the model can't be loaded).

final class FailureModeTests: XCTestCase {

    // MARK: - Helpers

    private func saysSafe(_ text: String) -> Bool { text.lowercased().contains("safe") }

    private func anyGreen(_ p: Prediction) -> Bool {
        p.overall == .lower || p.rooms.contains { $0.level == .lower } || p.zone.contains { $0.level == .lower }
    }

    /// No green anywhere, a headline that says something, and never "safe".
    private func assertNoGreenAndClear(_ p: Prediction?, _ what: String,
                                       file: StaticString = #filePath, line: UInt = #line) {
        guard let p = p else { return XCTFail("\(what): no answer", file: file, line: line) }
        XCTAssertFalse(anyGreen(p), "\(what): green shown", file: file, line: line)
        XCTAssertFalse(p.headline.trimmingCharacters(in: .whitespaces).isEmpty, "\(what): no headline",
                       file: file, line: line)
        XCTAssertFalse(saysSafe(p.headline), "\(what): \(p.headline)", file: file, line: line)
        for r in p.rooms { XCTAssertFalse(saysSafe(r.reason), "\(what): \(r.reason)", file: file, line: line) }
    }

    private func assertClearText(_ text: String?, _ what: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
        guard let t = text else { return XCTFail("\(what): no message", file: file, line: line) }
        XCTAssertFalse(t.trimmingCharacters(in: .whitespaces).isEmpty, "\(what): empty", file: file, line: line)
        XCTAssertFalse(saysSafe(t), "\(what): \(t)", file: file, line: line)
    }

    private func model() throws -> CoreMLPredictor {
        do { return try CoreMLParityTests.predictor.get().0 } catch {
            throw XCTSkip("GenSpotCO model not available: \(error)")
        }
    }

    /// 15 m south of the demo house (well past the 20 ft floor), exhaust pointed away.
    private let farSpot = GeneratorPlacement(position: CGPoint(x: 0, y: 20), exhaustAngle: .pi / 2)
    /// Wind from the north: carries the exhaust away from the house at farSpot. With these inputs
    /// (and `base`) the real model rates farSpot Lower risk on the demo house
    /// (testControlIsLowerRisk), so in each test below the failure is the only thing that changes.
    private let night = Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: 0, indoorTempC: 20)
    private let anyWeatherError: [WeatherError] = [.missingPermissionText, .locationDenied, .locationNotAskedYet,
                                                   .noLocation, .outsideUS, .offline, .serviceProblem(500),
                                                   .serviceProblem(503), .serviceProblem(0), .unreadable]

    private func startOfHour(_ d: Date) -> Date { Calendar.current.dateInterval(of: .hour, for: d)?.start ?? d }

    /// A whole 8-hour forecast downloaded at `fetched` (LiveWeather.isComplete is true for it).
    private func wholeHours(at fetched: Date, wind: Double = 3, from: Double? = 0, temp: Double = 0) -> [WeatherHour] {
        let first = startOfHour(fetched)
        return (0..<WeatherService.hoursToCheck).map {
            WeatherHour(start: first.addingTimeInterval(Double($0) * 3600), windSpeed: wind,
                        windFromDegrees: from, tempC: temp)
        }
    }

    private func live(_ hours: [WeatherHour], fetchedAt: Date) -> LiveWeather {
        let start = WeatherService.worstCase(of: hours, fallbackWindFrom: 200)
            ?? Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 2)
        return LiveWeather(worstCase: start, hours: hours, fetchedAt: fetchedAt)
    }

    private func greenFake() -> FakePredictor { FakePredictor(answer: { _ in (level: .lower, ppm: 0.5) }) }

    @MainActor
    private func waitUntilIdle(_ state: AppState, timeout: TimeInterval = 5) async {
        let end = Date().addingTimeInterval(timeout)
        while state.isPredicting, Date() < end { try? await Task.sleep(nanoseconds: 5_000_000) }
    }

    /// Places the generator far from the house (the same spot every test) and waits for the answer.
    @MainActor
    private func placeAndWait(_ state: AppState) async throws {
        state.generator = GeneratorPlacement(position: CGPoint(x: 0.25, y: 30), exhaustAngle: .pi / 2)
        try XCTSkipUnless(state.generatorPlaced, "the saved plan refused this spot")
        state.runPrediction()
        await waitUntilIdle(state)
    }

    /// A record of one answer (for History and alert checks).
    private func record(_ level: RiskLevel, ppm: Double, hoursAhead: Double = 1,
                        distance: Double? = 10) -> PredictionRecord {
        let p = Prediction(rooms: [RoomResult(id: UUID(), name: "Bedroom", isBedroom: true, peakPPM: ppm,
                                              level: level, reason: "")],
                           overall: level, headline: "h", nearestOpeningMeters: 8, isPlaceholder: false,
                           openingIntensity: [:], zone: [])
        return PredictionRecord(prediction: p, weather: night, generatorType: .conventional,
                                usingDemoHouse: false, date: Date().addingTimeInterval(hoursAhead * 3600),
                                source: .hourly, isForecast: true, distanceToOutline: distance)
    }

    // MARK: - 0. The control

    /// Without any failure, the real model rates farSpot Lower risk on the demo house (the model's
    /// own answer, before the demo-house cap): so in every test below, green is taken away by the
    /// failure alone.
    func testControlIsLowerRisk() throws {
        let m = try model()
        let a = m.predict(house: .demo, generator: farSpot, weather: night,
                          yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        XCTAssertEqual(a.overall, .lower)
        XCTAssertEqual(m.predictRooms(house: .demo, generator: farSpot, weather: night, yearBuilt: .after2000,
                                      generatorType: .conventional, generatorSize: .small).overall, .lower)
    }

    // MARK: - 1. Weather unavailable

    /// Every way live weather can fail (no network = .offline, NWS 500 = .serviceProblem, NWS 404 =
    /// .outsideUS, malformed JSON or no hours = .unreadable, location problems) has a short message for
    /// Results and one for the hourly History checks.
    func testEveryWeatherErrorHasAClearMessage() {
        for e in anyWeatherError {
            assertClearText(e.message, "Results \(e)")
            assertClearText(HourlyCheck.message(for: e), "History \(e)")
        }
        XCTAssertTrue(WeatherError.serviceProblem(500).message.contains("500"))
        XCTAssertTrue(WeatherError.offline.message.contains("by hand"), "says what to do instead")
    }

    /// A fresh, whole forecast can give Lower risk; after a failed refresh (no network, NWS 500, NWS
    /// 404, unreadable answer) it can't, the message is shown, and the answer on screen has no green.
    @MainActor
    func testFailedRefreshTakesGreenAwayAndSaysWhy() async throws {
        let state = AppState(predictor: greenFake())
        try await placeAndWait(state)
        for e in [WeatherError.offline, .serviceProblem(500), .outsideUS, .unreadable] {
            state.applyForecast(live(wholeHours(at: Date()), fetchedAt: Date()))
            XCTAssertTrue(state.canShowLowerRisk, "control: a fresh whole forecast allows green")
            await waitUntilIdle(state)

            state.forecastFailed(e.message)
            await waitUntilIdle(state)
            XCTAssertFalse(state.canShowLowerRisk, "\(e)")
            XCTAssertEqual(state.weatherMessage, e.message)
            XCTAssertEqual(state.weatherLabel, AppState.forecastNotCurrentLabel)
            XCTAssertTrue(state.needsAutomaticWeather, "Heme tries again by itself")
            XCTAssertEqual(state.hourly.count, WeatherService.hoursToCheck, "the hours stay for the estimate")
            assertNoGreenAndClear(state.prediction, "after \(e)")
            assertNoGreenAndClear(state.shownPrediction, "shown after \(e)")
        }
    }

    /// A failure before any forecast arrived: the example weather stays, labelled as such, never green.
    @MainActor
    func testFailureBeforeAnyForecastKeepsTheExampleWeather() async throws {
        let state = AppState(predictor: greenFake())
        state.forecastFailed(WeatherError.offline.message)
        XCTAssertEqual(state.weatherMessage, WeatherError.offline.message)
        XCTAssertEqual(state.weatherLabel, "EXAMPLE WEATHER, NOT TONIGHT'S")
        XCTAssertFalse(state.canShowLowerRisk)
        try await placeAndWait(state)
        assertNoGreenAndClear(state.prediction, "example weather")
    }

    /// Malformed NWS JSON throws (fetchNextHours turns that into .unreadable) instead of crashing;
    /// odd fields read as "missing", never as a made-up number.
    func testMalformedForecastJSONNeverTraps() throws {
        let dec = JSONDecoder()
        for bad in ["not json", "{}", "[{\"temperature\": 30}]", "[{\"startTime\": 5}]", "", "[1, 2]"] {
            XCTAssertThrowsError(try dec.decode([ForecastPeriod].self, from: Data(bad.utf8)), bad)
        }
        let odd = """
        [{"startTime": "2026-12-18T21:00:00-05:00", "windSpeed": "gusty", "temperature": "warm",
          "windDirection": 7}]
        """
        let p = try XCTUnwrap(dec.decode([ForecastPeriod].self, from: Data(odd.utf8)).first)
        XCTAssertNil(p.windMetersPerSecond)
        XCTAssertNil(p.tempC)
        XCTAssertNil(p.windDirection)
        // Station observations: a damaged list gives no readings, not a crash.
        let obs = try dec.decode(ObservationsAnswer.self,
                                 from: Data("{\"features\": [{\"properties\": 5}, {}, {\"properties\": {}}]}".utf8))
        XCTAssertTrue(obs.readings().isEmpty)
        XCTAssertThrowsError(try dec.decode(ObservationsAnswer.self, from: Data("[]".utf8)))
    }

    /// An answer with no hours: no starting weather (fetchNextHours throws .unreadable). Handed to
    /// AppState anyway, it gives no green and says the forecast is incomplete.
    @MainActor
    func testEmptyForecastGivesNoGreen() async throws {
        XCTAssertNil(WeatherService.worstCase(of: [], fallbackWindFrom: 200))
        let state = AppState(predictor: greenFake())
        state.applyForecast(live([], fetchedAt: Date()))
        XCTAssertFalse(state.canShowLowerRisk)
        XCTAssertEqual(state.weatherMessage, AppState.incompleteForecastMessage)
        assertClearText(state.weatherMessage, "empty forecast")
        try await placeAndWait(state)
        assertNoGreenAndClear(state.prediction, "empty forecast")
    }

    /// A whole forecast downloaded more than 3 hours ago (or "in the future" after a clock change)
    /// gives no green, and the label says it is old.
    @MainActor
    func testForecastOlderThanThreeHoursIsNeverGreen() async throws {
        let now = Date()
        let old = now.addingTimeInterval(-(AppState.forecastMaxAge + 60))
        let hours = wholeHours(at: old)
        XCTAssertTrue(LiveWeather.isComplete(hours, fetchedAt: old), "only its age is wrong")
        let state = AppState(predictor: greenFake())
        state.applyForecast(live(hours, fetchedAt: old))
        XCTAssertFalse(state.canShowLowerRisk)
        XCTAssertTrue(state.weatherLabel.contains("H OLD"), state.weatherLabel)
        assertClearText(state.weatherLabel, "old forecast label")
        try await placeAndWait(state)
        assertNoGreenAndClear(state.prediction, "old forecast")

        // The 3 h line, by the wall clock.
        state.applyForecast(live(wholeHours(at: now), fetchedAt: now))
        XCTAssertTrue(state.canShowLowerRisk(at: now.addingTimeInterval(AppState.forecastMaxAge - 60)))
        XCTAssertFalse(state.canShowLowerRisk(at: now.addingTimeInterval(AppState.forecastMaxAge + 60)))
        // A download time an hour in the future (the clock was changed) is not trusted.
        let future = now.addingTimeInterval(3600)
        state.applyForecast(live(wholeHours(at: future), fetchedAt: future))
        XCTAssertFalse(state.canShowLowerRisk)
        await waitUntilIdle(state)
        assertNoGreenAndClear(state.prediction, "future forecast")
    }

    /// An hour with wind but no direction: the download is incomplete (no green, with a message),
    /// the hour is marked, and the model takes the worst of 8 directions for it.
    @MainActor
    func testHourWithWindButNoDirectionIsNeverGreen() async throws {
        let now = Date()
        var hours = wholeHours(at: now)
        hours[3].windFromDegrees = nil
        XCTAssertFalse(LiveWeather.isComplete(hours, fetchedAt: now))
        var calm = wholeHours(at: now)
        calm[3].windFromDegrees = nil
        calm[3].windSpeed = 0
        XCTAssertTrue(LiveWeather.isComplete(calm, fetchedAt: now), "control: a calm hour needs no direction")

        let state = AppState(predictor: greenFake())
        state.applyForecast(live(hours, fetchedAt: now))
        XCTAssertFalse(state.canShowLowerRisk)
        XCTAssertEqual(state.weatherMessage, AppState.incompleteForecastMessage)
        try await placeAndWait(state)
        assertNoGreenAndClear(state.prediction, "no direction")

        let w = GreenGates.forecastHourWeather(windSpeed: 3, windFromDegrees: nil, fallbackFrom: 0,
                                               outdoorTempC: 0, indoorTempC: nil)
        XCTAssertTrue(w.windDirectionMissing)
        let observed = HourlyWeather(date: now, windSpeed: 3, windFromDegrees: 0, outdoorTempC: 0,
                                     isForecast: false, basis: "NWS observation KXYZ", directionMissing: true)
        XCTAssertTrue(observed.weather.windDirectionMissing, "History hours too")
        assertClearText(GreenGates.missingDirectionReason, "missing direction reason")

        let m = try model()
        let a = m.predict(house: .demo, generator: farSpot, weather: w,
                          yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        assertNoGreenAndClear(a, "no direction, real model")
        if a.overall != .higher && !a.didNotRun { XCTAssertEqual(a.sweptWind?.cause, .directionMissing) }
    }

    /// Absurd numbers from weather.gov: skipped or marked incomplete, never green, never a trap.
    func testAbsurdWeatherValuesNeverTrapOrTurnGreen() throws {
        let dec = JSONDecoder()
        let json = """
        [{"startTime": "2026-12-18T21:00:00-05:00", "temperature": 1e308, "temperatureUnit": "F",
          "windSpeed": "5 mph", "windDirection": "N"},
         {"startTime": "2026-12-18T22:00:00-05:00", "temperature": 30, "windSpeed": "99999999 mph",
          "windDirection": "XYZ"},
         {"startTime": "2026-12-18T23:00:00-05:00", "temperature": {"value": -1e308, "unitCode": "wmoUnit:degF"},
          "windSpeed": {"value": 1e308, "unitCode": "wmoUnit:km_h-1"}}]
        """
        let periods = try dec.decode([ForecastPeriod].self, from: Data(json.utf8))
        XCTAssertEqual(periods.count, 3)
        XCTAssertFalse(periods[0].tempC?.isFinite ?? true, "1e308 F is not a real temperature (the hour is skipped)")
        XCTAssertNil(NWSUnits.degrees(fromCompass: "XYZ"))
        XCTAssertNil(NWSUnits.windRangeMetersPerSecond(fromText: "-"))

        // Hours whose numbers aren't real are never a whole forecast.
        let now = Date()
        let damage: [(inout WeatherHour) -> Void] = [
            { $0.windSpeed = .nan }, { $0.windSpeed = .infinity }, { $0.windSpeed = -2 },
            { $0.tempC = .nan }, { $0.tempC = -.infinity },
            { $0.windFromDegrees = 400 }, { $0.windFromDegrees = -1 }, { $0.windFromDegrees = .nan },
        ]
        for (i, d) in damage.enumerated() {
            var hours = wholeHours(at: now)
            d(&hours[2])
            XCTAssertFalse(LiveWeather.isComplete(hours, fetchedAt: now), "damage \(i)")
        }

        // Real but absurd numbers reach the model: never green, never a trap.
        XCTAssertNotEqual(CoreMLPredictor.spotLevel(worstPPM: 0.001, distanceToOutline: 30,
                                                    weather: Weather(windSpeed: 1e6, windFromDegrees: 0, outdoorTempC: 0),
                                                    m9: 1, featuresInRange: true), .lower)
        let m = try model()
        let changes: [(inout Weather) -> Void] = [
            { $0.windSpeed = 1e6 }, { $0.windSpeed = .nan }, { $0.outdoorTempC = 1e6 },
            { $0.indoorTempC = Double.infinity },
            { $0.outdoorTempC = -300 }, { $0.windFromDegrees = .nan },
            { $0.outdoorTempC = 70 }, { $0.outdoorTempC = -100 },
            { $0.windFromDegrees = .infinity }, { $0.indoorTempC = 70 },
        ]
        for (i, change) in changes.enumerated() {
            var w = night
            change(&w)
            let a = m.predictRooms(house: .demo, generator: farSpot, weather: w,
                                   yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
            assertNoGreenAndClear(a, "absurd weather \(i)")
        }
    }

    /// Temperatures no weather has (outside Weather.physicalTempRangeC, about -90 to +60 C, the WMO
    /// records): never green (Warning at most, red still possible), and a forecast or observed hour
    /// with one is incomplete or skipped.
    func testImpossibleTemperaturesAreNeverGreen() throws {
        XCTAssertTrue(Weather.isPhysicalTemp(-89.2), "Vostok record")
        XCTAssertTrue(Weather.isPhysicalTemp(56.7), "Death Valley record")
        XCTAssertTrue(Weather.isPhysicalTemp(0))
        for t in [-100.0, -300, 70, 1e6, .nan, .infinity, -.infinity] {
            XCTAssertFalse(Weather.isPhysicalTemp(t), "\(t)")
        }
        let cold = Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: -300, indoorTempC: 20)
        let hot = Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: 70)
        let hotInside = Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: 0, indoorTempC: 70)
        XCTAssertTrue(night.temperaturesArePhysical)
        XCTAssertFalse(GreenGates.temperatureIsImpossible(night))
        for (i, w) in [cold, hot, hotInside].enumerated() {
            XCTAssertFalse(w.temperaturesArePhysical, "weather \(i)")
            XCTAssertTrue(GreenGates.temperatureIsImpossible(w), "weather \(i)")
            XCTAssertEqual(CoreMLPredictor.spotLevel(worstPPM: 0.001, distanceToOutline: 30, weather: w,
                                                     m9: 1, featuresInRange: true), .cantTell, "weather \(i)")
            XCTAssertEqual(CoreMLPredictor.spotLevel(worstPPM: 50, distanceToOutline: 30, weather: w,
                                                     m9: 1, featuresInRange: true), .higher, "red stays red \(i)")
            XCTAssertEqual(GreenGates.level(.lower, for: w), .cantTell)
            XCTAssertEqual(GreenGates.level(.higher, for: w), .higher)
        }
        // The same green control stays green with a real temperature.
        XCTAssertEqual(CoreMLPredictor.spotLevel(worstPPM: 0.001, distanceToOutline: 30, weather: night,
                                                 m9: 1, featuresInRange: true), .lower)
        XCTAssertFalse(saysSafe(GreenGates.impossibleTempReason))
        XCTAssertTrue(GreenGates.allReasons.contains(GreenGates.impossibleTempReason))

        // A forecast hour with such a temperature: the download is not complete (no green).
        let now = Date()
        XCTAssertTrue(LiveWeather.isComplete(wholeHours(at: now, temp: -89), fetchedAt: now))
        for t in [-100.0, 70, -300] {
            var hours = wholeHours(at: now)
            hours[3].tempC = t
            XCTAssertFalse(LiveWeather.isComplete(hours, fetchedAt: now), "\(t)")
        }
        // An hourly-check hour with one is skipped.
        let hour = HourlyWeather(date: now, windSpeed: 3, windFromDegrees: 0, outdoorTempC: -300,
                                 isForecast: true, basis: "NWS forecast")
        XCTAssertFalse(hour.isUsable)
        var fine = hour
        fine.outdoorTempC = 5
        XCTAssertTrue(fine.isUsable)
        // A station observation with one is left out.
        let json = """
        {"features": [
          {"properties": {"timestamp": "2026-12-18T04:53:00+00:00",
            "temperature": {"value": 80, "unitCode": "wmoUnit:degC"},
            "windSpeed": {"value": 10, "unitCode": "wmoUnit:km_h-1"}}},
          {"properties": {"timestamp": "2026-12-18T05:53:00+00:00",
            "temperature": {"value": -150, "unitCode": "wmoUnit:degF"},
            "windSpeed": {"value": 10, "unitCode": "wmoUnit:km_h-1"}}},
          {"properties": {"timestamp": "2026-12-18T06:53:00+00:00",
            "temperature": {"value": 5, "unitCode": "wmoUnit:degC"},
            "windSpeed": {"value": 10, "unitCode": "wmoUnit:km_h-1"}}}]}
        """
        let readings = try JSONDecoder().decode(ObservationsAnswer.self, from: Data(json.utf8)).readings()
        XCTAssertEqual(readings.count, 1)
        XCTAssertEqual(readings.first?.tempC ?? .nan, 5, accuracy: 1e-9)
    }

    /// A wind direction that isn't a real number (NaN or infinite) counts as missing everywhere
    /// GreenGates.directionIsMissing is used: never green, calm or not.
    func testNonFiniteWindDirectionCountsAsMissing() {
        for d in [Double.nan, .infinity, -.infinity] {
            for speed in [0.0, 3] {
                let w = Weather(windSpeed: speed, windFromDegrees: d, outdoorTempC: 0, indoorTempC: 20)
                XCTAssertTrue(GreenGates.directionIsMissing(w), "\(d), \(speed) m/s")
                XCTAssertTrue(GreenGates.anyDirectionMissing([night, w]))
                XCTAssertEqual(GreenGates.level(.lower, for: w), .cantTell)
                XCTAssertEqual(GreenGates.level(.higher, for: w), .higher)
                XCTAssertTrue(GreenGates.shiftedWeathers([w], northAccuracyDeg: 5).isEmpty)
                XCTAssertTrue(GreenGates.indoorTempEnds(Weather(windSpeed: speed, windFromDegrees: d,
                                                                outdoorTempC: 0)).isEmpty)
                let swept = GreenGates.expandingMissingDirections([w])
                XCTAssertEqual(swept.count, NorthSafety.sweepWeathers(w).count)
                XCTAssertTrue(swept.allSatisfy { $0.windFromDegrees.isFinite && !GreenGates.directionIsMissing($0) })
            }
        }
        XCTAssertFalse(GreenGates.directionIsMissing(night))
        XCTAssertEqual(GreenGates.level(.lower, for: night), .lower)
    }

    /// Garbage into the model gives no answer, and a model output of minus infinity is "unknown"
    /// (never 0 ppm, never green); a NaN room never makes a spot green, but red still wins.
    func testModelGarbageInAndMinusInfinityOut() throws {
        XCTAssertNotEqual(CoreMLPredictor.spotLevel(roomPPMs: [0.01, -.infinity], distanceToOutline: 30,
                                                    weather: night, m9: 1, featuresInRange: true), .lower)
        XCTAssertEqual(CoreMLPredictor.spotLevel(roomPPMs: [-.infinity, 50], distanceToOutline: 30,
                                                 weather: night, m9: 1, featuresInRange: true), .higher)
        let m = try model()
        let out = m.coModel.ppm(fromLog: -.infinity, kgPerHour: 3)
        XCTAssertTrue(out.isNaN, "10^-inf is not 0 ppm")
        XCTAssertTrue(PPMText.isUnknown(out))
        XCTAssertFalse(m.coModel.ppm(fromLog: -50, kgPerHour: 3).isNaN, "a very low real output is still a number")
        let n = m.coModel.featureOrder.count
        for bad in [Double.nan, .infinity, -.infinity] {
            var v = Array(repeating: 1.0, count: n)
            v[n / 2] = bad
            XCTAssertThrowsError(try m.coModel.logPeak(vector: v), "\(bad)")
        }
    }

    // MARK: - 2. Location denied or unavailable

    /// Location denied: no live forecast, so no green; the message says how to fix it; any forecast
    /// already on screen loses its green.
    @MainActor
    func testLocationDeniedMeansNoLiveForecastAndNoGreen() async throws {
        assertClearText(WeatherError.locationDenied.message, "denied")
        XCTAssertTrue(WeatherError.locationDenied.message.contains("Settings"))
        XCTAssertTrue(HourlyCheck.message(for: .locationDenied).contains("Settings"))
        XCTAssertFalse(LocationAsker.authorized(.denied))
        XCTAssertFalse(LocationAsker.authorized(.restricted))
        XCTAssertFalse(LocationAsker.authorized(.notDetermined))
        XCTAssertTrue(LocationAsker.authorized(.authorizedWhenInUse))

        let state = AppState(predictor: greenFake())
        state.forecastFailed(WeatherError.locationDenied.message)
        XCTAssertFalse(state.canShowLowerRisk)
        try await placeAndWait(state)
        assertNoGreenAndClear(state.prediction, "denied, example weather")

        state.applyForecast(live(wholeHours(at: Date()), fetchedAt: Date()))
        XCTAssertTrue(state.canShowLowerRisk, "control")
        state.forecastFailed(WeatherError.locationDenied.message)     // denied on the next refresh
        await waitUntilIdle(state)
        XCTAssertFalse(state.canShowLowerRisk)
        XCTAssertEqual(state.weatherLabel, AppState.forecastNotCurrentLabel)
        assertNoGreenAndClear(state.prediction, "denied after a forecast")
    }

    /// North unknown (no compass reading, or magnetic only because location was denied and the
    /// reading isn't good enough): the answer is at least as serious as every one of the 8 wind
    /// directions, and never green.
    func testNorthUnknownIsTheWorstOfEightDirections() throws {
        let m = try model()
        var noNorth = HouseModel.demo
        noNorth.planNorthDeg = nil
        XCTAssertFalse(noNorth.isNorthKnown)
        var magnetic = HouseModel.demo
        magnetic.northSource = .magnetic
        magnetic.northAccuracyDeg = 15            // + 20 for declination > 30
        XCTAssertFalse(magnetic.isNorthKnown)

        let unknown = m.predictRooms(house: noNorth, generator: farSpot, weather: night,
                                     yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        assertNoGreenAndClear(unknown, "north unknown")
        if unknown.overall == .cantTell {
            XCTAssertTrue(unknown.headline.contains("North isn't set"), unknown.headline)
        }
        XCTAssertEqual(unknown.sweptWind?.cause, .northUnknown)
        // With north set the 8 directions one by one: none is worse than the unknown-north answer.
        XCTAssertTrue(HouseModel.demo.isNorthKnown)
        for w in NorthSafety.sweepWeathers(night) {
            let one = m.predictRooms(house: .demo, generator: farSpot, weather: w,
                                     yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
            XCTAssertGreaterThanOrEqual(NorthSafety.rank(unknown.overall), NorthSafety.rank(one.overall),
                                        "from \(w.windFromDegrees)")
            for r in one.rooms {
                let u = try XCTUnwrap(unknown.rooms.first { $0.id == r.id })
                XCTAssertGreaterThanOrEqual(NorthSafety.rank(u.level), NorthSafety.rank(r.level))
                XCTAssertGreaterThanOrEqual(u.peakPPM, r.peakPPM - 1e-9, "\(r.name) from \(w.windFromDegrees)")
            }
        }
        let mag = m.predictRooms(house: magnetic, generator: farSpot, weather: night,
                                 yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        assertNoGreenAndClear(mag, "magnetic north only")
        // The full answer with the yard map: no green square either.
        let full = m.predict(house: noNorth, generator: farSpot, weather: night,
                             yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        assertNoGreenAndClear(full, "north unknown, with map")
    }

    /// The pure rule: 8 green runs give Warning, no runs give Warning, one red run gives red.
    func testNorthSafetyWorstCaseNeverGreen() {
        var house = HouseModel.demo
        house.planNorthDeg = nil
        let room = UUID()
        func run(_ l: RiskLevel, _ ppm: Double) -> Prediction {
            Prediction(rooms: [RoomResult(id: room, name: "Bedroom", isBedroom: true, peakPPM: ppm, level: l, reason: "")],
                       overall: l, headline: "h", nearestOpeningMeters: 9, isPlaceholder: false,
                       openingIntensity: [:], zone: [ZoneCell(center: .zero, level: l, worstPPM: ppm)])
        }
        let green = NorthSafety.worstCase(of: Array(repeating: run(.lower, 0.2), count: 8), house: house, generator: farSpot)
        assertNoGreenAndClear(green, "8 green directions")
        XCTAssertEqual(green.overall, .cantTell)
        let none = NorthSafety.worstCase(of: [], house: house, generator: farSpot)
        assertNoGreenAndClear(none, "no runs")
        var runs = Array(repeating: run(.lower, 0.2), count: 8)
        runs[5] = run(.higher, 12)
        let red = NorthSafety.worstCase(of: runs, house: house, generator: farSpot)
        XCTAssertEqual(red.overall, .higher)
        assertNoGreenAndClear(red, "one red direction")
    }

    // MARK: - 3. Missing inputs

    /// No scan yet (the demo house): never green, on screen or in History, whatever the distance.
    func testDemoHouseIsNeverGreen() {
        let green = Prediction(rooms: [RoomResult(id: UUID(), name: "Bedroom 1", isBedroom: true, peakPPM: 0.2,
                                                  level: .lower, reason: "")],
                               overall: .lower, headline: "model headline", nearestOpeningMeters: 9,
                               isPlaceholder: false, openingIntensity: [:],
                               zone: [ZoneCell(center: CGPoint(x: 0, y: 20), level: .lower, worstPPM: 0.2)])
        for d in [0, 3, 8, 30, Double.nan, Double.infinity] {
            let p = PredictionWorkflow.finalAnswer(green, usingDemoHouse: true, lowerAllowed: true,
                                                   distanceToOutline: d, forecastHourCount: 8,
                                                   house: .demo, spot: farSpot.position)
            assertNoGreenAndClear(p, "demo, \(d) m")
            XCTAssertEqual(p.headline, SafetyRules.demoHouseHeadline(distanceToOutline: d))
        }
        let hourly = PredictionWorkflow.hourlyAnswer(green, usingDemoHouse: true, house: .demo, spot: farSpot.position)
        assertNoGreenAndClear(hourly, "demo, History")
    }

    /// A plan with no rooms: never green, a headline, no trap (spot, rooms only, forecast hours).
    func testHouseWithNoRoomsIsNeverGreen() throws {
        let m = try model()
        var empty = HouseModel.demo
        empty.rooms = []
        _ = empty.distanceToOutline(from: farSpot.position)            // no trap
        let a = m.predict(house: empty, generator: farSpot, weather: night,
                          yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        assertNoGreenAndClear(a, "no rooms")
        let job = PredictionJob(house: empty, generator: farSpot, weather: night,
                                forecastHours: (0..<3).map { (start: Date().addingTimeInterval(Double($0) * 3600), weather: night) },
                                yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        let out = try XCTUnwrap(PredictionWorkflow.compute(job, with: m, isCurrent: { true }))
        let shown = PredictionWorkflow.finalAnswer(out.answer, usingDemoHouse: false, lowerAllowed: true,
                                                   distanceToOutline: empty.distanceToOutline(from: farSpot.position),
                                                   forecastHourCount: out.hourCount, house: empty, spot: farSpot.position)
        assertNoGreenAndClear(shown, "no rooms, forecast")
        var bare = HouseModel(walls: [], openings: [], rooms: [])
        bare.planNorthDeg = 0
        assertNoGreenAndClear(m.predict(house: bare, generator: farSpot, weather: night, yearBuilt: .after2000,
                                        generatorType: .conventional, generatorSize: .small), "empty plan")
    }

    /// Nothing marked as leading outside: never green, and the headline says to check the openings.
    func testNoOutsideOpeningIsNeverGreen() throws {
        let m = try model()
        var inside = HouseModel.demo
        inside.openings = inside.openings.map { (o0: HouseModel.Opening) -> HouseModel.Opening in
            var o = o0
            o.leadsOutside = false
            return o
        }
        var none = HouseModel.demo
        none.openings = []
        for (name, house) in [("all inside", inside), ("no openings", none)] {
            XCTAssertTrue(house.outsideOpenings.isEmpty)
            let a = m.predict(house: house, generator: farSpot, weather: night,
                              yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
            assertNoGreenAndClear(a, name)
            if a.overall == .cantTell && !a.didNotRun {
                XCTAssertEqual(a.headline, SafetyRules.noOutsideOpeningHeadline(
                    distanceToOutline: house.distanceToOutline(from: farSpot.position)), name)
            }
        }
    }

    /// Openings nobody has checked yet: never green; when they are the only reason, the headline
    /// asks to confirm them.
    func testUncheckedOpeningsAreNeverGreen() throws {
        let m = try model()
        var unchecked = HouseModel.demo
        unchecked.openings = unchecked.openings.map { (o0: HouseModel.Opening) -> HouseModel.Opening in
            var o = o0
            o.isLabeled = false
            return o
        }
        XCTAssertFalse(unchecked.unlabeledOpenings.isEmpty)
        let a = m.predict(house: unchecked, generator: farSpot, weather: night,
                          yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        assertNoGreenAndClear(a, "unchecked openings")
        let control = m.predict(house: .demo, generator: farSpot, weather: night,
                                yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        XCTAssertEqual(control.overall, .lower, "control")
        XCTAssertEqual(a.headline, "\(SafetyRules.warningLead) \(SafetyRules.confirmOpeningsReason)")
    }

    /// Generator not placed yet: no answer at all (Results has nothing to rate), even with a fresh
    /// forecast and a model that would say green.
    @MainActor
    func testNoGeneratorPlacedGivesNoAnswer() async {
        let state = AppState(predictor: greenFake())
        XCTAssertFalse(state.generatorPlaced)
        state.runPrediction()
        state.applyForecast(live(wholeHours(at: Date()), fetchedAt: Date()))
        state.refreshPredictionIfStale()
        await waitUntilIdle(state)
        XCTAssertNil(state.prediction)
        XCTAssertNil(state.shownPrediction)
        XCTAssertFalse(state.isPredicting)
    }

    /// A distance that isn't a real number: treated as too close, every headline still reads, and a
    /// saved record with no distance is never shown green.
    func testMissingDistanceIsNeverGreen() {
        for d in [Double.nan, Double.infinity, -Double.infinity, -1, 0] {
            assertClearText(SafetyRules.needsForecastHeadline(distanceToOutline: d), "needs forecast \(d)")
            assertClearText(SafetyRules.demoHouseHeadline(distanceToOutline: d), "demo \(d)")
            assertClearText(SafetyRules.noOutsideOpeningHeadline(distanceToOutline: d), "no opening \(d)")
            assertClearText(GreenGates.headline(reason: GreenGates.missingDirectionReason, distanceToOutline: d), "gate \(d)")
            if !d.isFinite || d < SafetyRules.cpscFloorMeters {
                XCTAssertEqual(SafetyRules.adviceForWarning(distanceToOutline: d), SafetyRules.warningAdviceUnder20ft)
            }
        }
        for d in [Double.nan, -Double.infinity, -1, 0] {
            XCTAssertEqual(CoreMLPredictor.spotLevel(worstPPM: 0.001, distanceToOutline: d, weather: night,
                                                     m9: 1, featuresInRange: true), .higher, "\(d) m counts as too close")
        }
        let noDistance = record(.lower, ppm: 0.2, distance: nil)
        XCTAssertNotEqual(noDistance.displayLevel(now: Date()), .lower)
        XCTAssertEqual(PredictionRecord.feetText(.nan), "—")
    }

    /// The generator inside the house outline: High risk by the 3 ft rule, with a plain headline.
    func testGeneratorInsideTheHouseIsHighRisk() throws {
        let m = try model()
        let inside = GeneratorPlacement(position: CGPoint(x: 0, y: 0), exhaustAngle: 0)
        XCTAssertEqual(HouseModel.demo.distanceToOutline(from: inside.position), 0)
        let a = m.predict(house: .demo, generator: inside, weather: night,
                          yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        // (The yard map may show green squares elsewhere in the yard: it doesn't depend on the spot.)
        XCTAssertEqual(a.overall, .higher)
        XCTAssertFalse(a.rooms.contains { $0.level == .lower })
        assertClearText(a.headline, "inside the house")
        XCTAssertTrue(a.headline.contains("right against the house"), a.headline)
        let rooms = m.predictRooms(house: .demo, generator: inside, weather: night,
                                   yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        XCTAssertEqual(rooms.overall, .higher, "History too")
        assertNoGreenAndClear(rooms, "inside the house, rooms")
        let shown = PredictionWorkflow.finalAnswer(a, usingDemoHouse: false, lowerAllowed: true, distanceToOutline: 0,
                                                   forecastHourCount: 8, house: .demo, spot: inside.position)
        XCTAssertEqual(shown.overall, .higher, "no cap softens it")
    }

    /// "Not sure" size and type: 3 kg/h, the most CO of any setting, so not knowing never lowers
    /// the estimate. No saved choice reads as Not sure.
    func testUnknownGeneratorSizeAssumesTheMostCO() throws {
        XCTAssertEqual(Emission.coKgPerHour(type: .unknown, size: .unknown), 3, accuracy: 1e-12)
        for t in [GeneratorType.unknown, .conventional, .lowCO] {
            for s in [GeneratorSize.unknown, .small, .medium, .large] {
                XCTAssertLessThanOrEqual(Emission.coKgPerHour(type: t, size: s), 3 + 1e-12, "\(t) \(s)")
            }
        }
        XCTAssertEqual(GeneratorSize.stored("Gigantic"), .unknown)
        let suite = "FailureModeTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(SavedGenerator.load(from: defaults), .notSure)
        let m = try model()
        let notSure = m.predictRooms(house: .demo, generator: farSpot, weather: night,
                                     yearBuilt: .after2000, generatorType: .unknown, generatorSize: .unknown)
        let small = m.predictRooms(house: .demo, generator: farSpot, weather: night,
                                   yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        for r in small.rooms {
            let u = try XCTUnwrap(notSure.rooms.first { $0.id == r.id })
            XCTAssertGreaterThanOrEqual(u.peakPPM, r.peakPPM, r.name)
        }
        XCTAssertGreaterThanOrEqual(NorthSafety.rank(notSure.overall), NorthSafety.rank(small.overall))
    }

    // MARK: - 4. Corrupted predictions

    /// No model: no verdict at all, and the message says not to use Heme to choose a spot.
    @MainActor
    func testModelMissingGivesNoVerdict() async throws {
        let state = AppState(predictor: nil)
        XCTAssertFalse(state.isModelAvailable)
        XCTAssertNil(state.modelVersion)
        state.applyForecast(live(wholeHours(at: Date()), fetchedAt: Date()))
        state.generator = GeneratorPlacement(position: CGPoint(x: 0.25, y: 30), exhaustAngle: .pi / 2)
        state.runPrediction()
        state.refreshPredictionIfStale()
        await waitUntilIdle(state)
        XCTAssertNil(state.prediction)
        XCTAssertNil(state.shownPrediction)
        assertClearText(SafetyRules.modelUnavailable, "model unavailable")
        XCTAssertTrue(SafetyRules.modelUnavailable.contains("20 ft"))
        for e in [GenSpotModelError.notInBundle, .missingFeature("f"), .notFinite("f"), .badOutput, .noDecisionRule] {
            XCTAssertFalse(e.description.isEmpty)     // console only
        }
        XCTAssertNotEqual(record(.lower, ppm: 0.2).displayLevel(now: Date(), modelAvailable: false), .lower,
                          "saved green is not shown green while the model is down")
    }

    /// Damaged model inputs (NaN, infinity, a missing feature, the wrong number of rows): the model
    /// refuses them, and the answer is "Heme couldn't work out this spot": no level, no green.
    func testDamagedModelInputsGiveNoVerdict() throws {
        let real = try model()
        let key = try XCTUnwrap(real.coModel.featureOrder.first)
        for damage in DamagedRows.Damage.allCases {
            let m = CoreMLPredictor(coModel: real.coModel, featureBuilder: DamagedRows(damage: damage, key: key))
            for a in [m.predict(house: .demo, generator: farSpot, weather: night,
                                yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small),
                      m.predictRooms(house: .demo, generator: farSpot, weather: night,
                                     yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)] {
                XCTAssertTrue(a.didNotRun, "\(damage)")
                XCTAssertTrue(a.rooms.isEmpty && a.zone.isEmpty, "\(damage)")
                XCTAssertEqual(a.headline, CoreMLPredictor.didNotRunReason)
                assertNoGreenAndClear(a, "\(damage)")
                let shown = PredictionWorkflow.finalAnswer(a, usingDemoHouse: false, lowerAllowed: true,
                                                           distanceToOutline: 15, forecastHourCount: 8,
                                                           house: .demo, spot: farSpot.position)
                XCTAssertTrue(shown.didNotRun, "\(damage): the caps keep it unrated")
                assertNoGreenAndClear(shown, "\(damage), shown")
            }
        }
    }

    /// Model outputs that aren't numbers: NaN stays "unknown" (never 0 ppm, never green); an
    /// overflow counts as High risk.
    func testModelOutputsThatAreNotNumbers() throws {
        let m = try model()
        XCTAssertTrue(m.coModel.ppm(fromLog: .nan, kgPerHour: 3).isNaN)
        XCTAssertEqual(m.coModel.ppm(fromLog: .infinity, kgPerHour: 3), 1_000_000)
        XCTAssertEqual(m.coModel.ppm(fromLog: 1e300, kgPerHour: 3), 1_000_000)
        XCTAssertNotEqual(CoreMLPredictor.spotLevel(roomPPMs: [0.01, .nan], distanceToOutline: 30, weather: night,
                                                    m9: 1, featuresInRange: true), .lower)
        XCTAssertEqual(CoreMLPredictor.spotLevel(roomPPMs: [.nan, 1_000_000], distanceToOutline: 30, weather: night,
                                                 m9: 1, featuresInRange: true), .higher)
        // A predictor answer with an unknown room: shown without green, and a green record holding
        // one is never saved.
        let fake = FakePredictor(answer: { _ in (level: .cantTell, ppm: .nan) })
        let job = PredictionJob(house: .demo, generator: farSpot, weather: night, forecastHours: nil,
                                yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        let out = try XCTUnwrap(PredictionWorkflow.compute(job, with: fake, isCurrent: { true }))
        assertNoGreenAndClear(PredictionWorkflow.finalAnswer(out.answer, usingDemoHouse: false, lowerAllowed: true,
                                                             distanceToOutline: 15, forecastHourCount: 0,
                                                             house: .demo, spot: farSpot.position), "NaN room")
        XCTAssertFalse(HourlyCheck.isSavable(record(.lower, ppm: .nan)))
        XCTAssertTrue(HourlyCheck.isSavable(record(.higher, ppm: .nan)), "a red hour with an unknown room is kept")
    }

    /// A predictor that fails (throws inside): no verdict, for the spot, a forecast hour, or a
    /// History hour; a failure in one forecast hour can't leave the others' green standing.
    func testFailingPredictorGivesNoVerdict() throws {
        let fails = DirectionFake { _ in nil }
        let start = Date()
        let hours = (0..<8).map { (start: start.addingTimeInterval(Double($0) * 3600),
                                   weather: Weather(windSpeed: 3, windFromDegrees: Double($0) * 45, outdoorTempC: 0)) }
        for forecast in [nil, hours] {
            let job = PredictionJob(house: .demo, generator: farSpot, weather: night, forecastHours: forecast,
                                    yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
            let out = try XCTUnwrap(PredictionWorkflow.compute(job, with: fails, isCurrent: { true }))
            XCTAssertTrue(out.answer.didNotRun)
            assertNoGreenAndClear(out.answer, "always fails")
        }
        // Only the hour with the wind from 90 fails; every other hour is green.
        let oneHourFails = DirectionFake { from in
            from == 90 ? nil : (bed: .lower, bedPPM: 0.2, kit: .lower, kitPPM: 0.1)
        }
        let job = PredictionJob(house: .demo, generator: farSpot, weather: night, forecastHours: hours,
                                yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        let out = try XCTUnwrap(PredictionWorkflow.compute(job, with: oneHourFails, isCurrent: { true }))
        let shown = PredictionWorkflow.finalAnswer(out.answer, usingDemoHouse: false, lowerAllowed: true,
                                                   distanceToOutline: 15, forecastHourCount: out.hourCount,
                                                   house: .demo, spot: farSpot.position)
        assertNoGreenAndClear(shown, "one forecast hour failed")
        // History: an hour worked out at both ends of a wind range, one end failing.
        let failed = CoreMLPredictor.didNotRunPrediction(nearestOpeningMeters: 5)
        let green = Prediction(rooms: [RoomResult(id: UUID(), name: "Bedroom", isBedroom: true, peakPPM: 0.2,
                                                  level: .lower, reason: "")],
                               overall: .lower, headline: "h", nearestOpeningMeters: 5, isPlaceholder: false,
                               openingIntensity: [:], zone: [])
        XCTAssertEqual(PredictionWorkflow.worstOfVariants([green, failed])?.didNotRun, true)
        XCTAssertEqual(PredictionWorkflow.worstOfVariants([failed, green])?.didNotRun, true)
    }

    /// Damaged History files: open empty or keep only the readable records, and nothing in them is
    /// shown green that shouldn't be. Temp files only.
    func testCorruptedHistoryFileNeverTrapsOrShowsGreen() throws {
        let name = "failure-mode-history-\(UUID().uuidString).json"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
        defer { try? FileManager.default.removeItem(at: url) }

        let good = try XCTUnwrap(PredictionHistory.encodeRecords([record(.higher, ppm: 12)]))
        for bad in [Data([0xFF, 0x00, 0x13, 0x37]), Data(), Data("{\"records\":".utf8), good.prefix(good.count / 2)] {
            try bad.write(to: url)
            XCTAssertTrue(PredictionHistory(fileName: name).records.isEmpty)
        }
        // A "Lower risk" record holding a room that isn't a number, and one whose level is unknown.
        var text = try XCTUnwrap(String(data: try XCTUnwrap(PredictionHistory.encodeRecords(
            [record(.lower, ppm: .nan), record(.lower, ppm: 0.2), record(.higher, ppm: 12)])), encoding: .utf8))
        let lowerRaw = "\"overall\":\"\(RiskLevel.lower.rawValue)\""
        let firstLower = try XCTUnwrap(text.range(of: lowerRaw))
        let secondLower = try XCTUnwrap(text.range(of: lowerRaw, range: firstLower.upperBound..<text.endIndex))
        text.replaceSubrange(secondLower, with: "\"overall\":\"purple\"")
        try Data(text.utf8).write(to: url)
        let read = PredictionHistory(fileName: name).records
        XCTAssertEqual(read.count, 3)
        for r in read where r.hasUnknownRoom || RiskLevel(rawValue: r.overall) == nil {
            XCTAssertNotEqual(r.displayLevel(now: Date()), .lower, r.overall)
        }
        XCTAssertTrue(read.contains { $0.displayLevel(now: Date()) == .higher }, "red stays red")
    }

    /// Damaged saved house plans: unreadable JSON throws (ScanStore then stays on the demo house);
    /// a plan with absurd numbers loses those items, is marked broken, and is never green.
    func testCorruptedHousePlanNeverTrapsOrShowsGreen() throws {
        let dec = JSONDecoder()
        for bad in ["", "{", "[]", "{\"walls\": \"x\", \"openings\": [], \"rooms\": []}", "\u{0}\u{1}"] {
            XCTAssertThrowsError(try dec.decode(HouseModel.self, from: Data(bad.utf8)), bad)
        }
        var damaged = HouseModel.demo
        damaged.rooms[0].size = CGSize(width: 1e300, height: 4)
        damaged.openings[0].position = CGPoint(x: 1e300, y: 0)
        let file = try JSONEncoder().encode(damaged)
        let opened = try dec.decode(HouseModel.self, from: file).withoutBadItems()
        XCTAssertTrue(opened.droppedBadItems)
        XCTAssertEqual(opened.rooms.count, HouseModel.demo.rooms.count - 1)
        assertClearText(GreenGates.houseBlock(house: opened), "broken scan reason")
        let m = try model()
        let a = m.predict(house: opened, generator: farSpot, weather: night,
                          yearBuilt: .after2000, generatorType: .conventional, generatorSize: .small)
        assertNoGreenAndClear(a, "damaged plan")
        var nanRoom = HouseModel.demo
        nanRoom.rooms[1].center = CGPoint(x: CGFloat.nan, y: 0)
        XCTAssertTrue(nanRoom.withoutBadItems().droppedBadItems)
    }

    /// Damaged saved generator choice: falls back to Not sure (3 kg/h); CO-reducing is never kept
    /// without its verified catalog model. A damaged watched-spot file reads as none.
    func testCorruptedGeneratorChoiceFallsBackToNotSure() throws {
        let suite = "FailureModeTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let garbage: [Any] = [Data([0xFF, 0xFE]), Data(), Data("null".utf8), Data("[]".utf8), "a string", 42]
        for g in garbage {
            defaults.set(g, forKey: SavedGenerator.key)
            let s = SavedGenerator.load(from: defaults)
            XCTAssertEqual(s, .notSure, "\(g)")
            XCTAssertEqual(Emission.coKgPerHour(type: s.generatorType, size: s.generatorSize), 3, accuracy: 1e-12)
        }
        let lowCO = "{\"type\": \"\(GeneratorType.lowCO.rawValue)\", \"size\": \"Small\", \"modelID\": \"no-such-model\"}"
        defaults.set(Data(lowCO.utf8), forKey: SavedGenerator.key)
        XCTAssertNotEqual(SavedGenerator.load(from: defaults).generatorType, .lowCO)

        let spotFile = FileManager.default.temporaryDirectory.appendingPathComponent("failure-spot-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: spotFile) }
        try Data("{\"generatorX\": \"x\"}".utf8).write(to: spotFile)
        XCTAssertNil(WatchedSpotStore.load(from: spotFile))
    }

    // MARK: - 5. Notifications denied

    /// Notifications off (denied or never asked): the red hour is still found and still red, and the
    /// screen still shows High risk (AppState never asks about notifications). Nothing traps.
    @MainActor
    func testNotificationsDeniedStillShowsRed() async throws {
        let red = record(.higher, ppm: 12, hoursAhead: 1)
        XCTAssertEqual(red.displayLevel(now: Date()), .higher)
        let found = RedAlertNotifier.redHoursToAlert(records: [red], now: Date(), alreadyAlerted: [], spotKey: "k")
        XCTAssertEqual(found.count, 1, "the red hour is found whatever iOS allows")
        assertClearText(RedAlertNotifier.body(firstRedHour: found[0], redHourCount: 1, now: Date()), "alert body")
        assertClearText(RedAlertNotifier.limitsText, "limits")
        XCTAssertTrue(RedAlertNotifier.limitsText.contains("notifications turned on"))
        #if os(Linux)
        // The Linux stand-in for iOS answers "not determined" (= not allowed): nothing is sent, nothing
        // is written, no trap. (Not run on iOS: it would touch the simulator's real pending alerts.)
        var house = HouseModel.demo
        house.attachedGarage = false
        let spot = WatchedSpot(generator: farSpot, generatorType: .conventional, yearBuilt: .unknown,
                               usingDemoHouse: false, house: house)
        await RedAlertNotifier.alertIfNeeded(fresh: [red], spot: spot)
        XCTAssertEqual(red.displayLevel(now: Date()), .higher)
        #endif

        let state = AppState(predictor: FakePredictor())         // the stand-in answers High risk
        try await placeAndWait(state)
        XCTAssertEqual(state.prediction?.overall, .higher)
        XCTAssertEqual(state.shownPrediction?.overall, .higher)
        assertNoGreenAndClear(state.prediction, "red")
    }
}

/// The app's FeatureBuilder with its rows damaged on the way to the model.
private struct DamagedRows: RoomFeatureBuilding {
    enum Damage: CaseIterable { case nanValue, infiniteValue, minusInfinity, missingFeature, extraRow, missingRow, noRows }
    let damage: Damage
    /// A feature the model needs (featureOrder.first).
    let key: String

    func builder(for house: HouseModel, yearBuilt: YearBuilt) -> (GeneratorPlacement, Weather) -> [[String: Double]] {
        let real = FeatureBuilder().builder(for: house, yearBuilt: yearBuilt)
        let damage = self.damage, key = self.key
        return { g, w in
            var rows = real(g, w)
            guard !rows.isEmpty else { return rows }
            switch damage {
            case .nanValue: rows[0][key] = .nan
            case .infiniteValue: rows[rows.count - 1][key] = .infinity
            case .minusInfinity: rows[0][key] = -.infinity
            case .missingFeature: rows[0].removeValue(forKey: key)
            case .extraRow: rows.append(rows[0])
            case .missingRow: rows.removeLast()
            case .noRows: rows = []
            }
            return rows
        }
    }
}
