import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// Coverage1Tests.swift
//
// Pure-logic tests for the hourly check (HourlyCheck, WatchedSpot), weather.gov unit text
// (NWSUnits), WeatherError / LiveWeather / HourlyWeather and PPMText. No network, no real user
// files (nothing here reads or writes Documents; the watched-spot file is never touched).

final class Coverage1HourlyCheckTests: XCTestCase {

    private let hour0 = PredictionHistory.clockHour(Date(timeIntervalSince1970: 1_800_000_000))

    private func at(hours h: Double) -> Date { hour0.addingTimeInterval(h * 3600) }

    private func record(hours offset: Double, hourly: Bool, forecast: Bool = false,
                        windSpeed: Double = 3, peak: Double = 2) -> PredictionRecord {
        PredictionRecord(id: UUID(), date: at(hours: offset),
                         overall: RiskLevel.cantTell.rawValue,
                         rooms: [.init(name: "Bedroom 1", isBedroom: true, peakPPM: peak,
                                       level: RiskLevel.cantTell.rawValue)],
                         nearestOpeningMeters: 10, windSpeed: windSpeed, windFromDegrees: 180,
                         outdoorTempC: 5, generatorType: GeneratorType.conventional.rawValue,
                         usingDemoHouse: false, isPlaceholder: false,
                         source: hourly ? .hourly : .tap, isForecast: forecast,
                         ruleVersion: PredictionRecord.currentRule)
    }

    private func weather(date: Date, forecast: Bool, speed: Double = 3, from: Double = 180,
                         temp: Double = 5) -> HourlyWeather {
        HourlyWeather(date: date, windSpeed: speed, windFromDegrees: from, outdoorTempC: temp,
                      isForecast: forecast, basis: forecast ? "NWS forecast" : "NWS observation KAUS")
    }

    private func spot(demo: Bool = true, house: HouseModel? = nil) -> WatchedSpot {
        WatchedSpot(generator: GeneratorPlacement(position: CGPoint(x: 1, y: 2), exhaustAngle: 0.5),
                    generatorType: .conventional, yearBuilt: .after2000,
                    usingDemoHouse: demo, house: house,
                    savedAt: Date(timeIntervalSince1970: 1_800_000_000))
    }

    // MARK: window

    func testWindowWithNoRecordsStartsAtYesterdayAndEndsA24HoursOut() {
        let now = at(hours: 0.5)
        let w = HourlyCheck.window(now: now, records: [])
        let cal = Calendar.current
        let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now))!
        XCTAssertEqual(w.start, yesterday)
        XCTAssertEqual(w.end, now.addingTimeInterval(24 * 3600))
    }

    func testWindowStartsAfterNewestObservedHourlyRecord() {
        let now = at(hours: 0.5)
        let observed = record(hours: -3, hourly: true, forecast: false)
        let w = HourlyCheck.window(now: now, records: [observed])
        XCTAssertEqual(w.start, at(hours: -2))
    }

    func testWindowIgnoresForecastAndTapRecords() {
        let now = at(hours: 0.5)
        let forecast = record(hours: -3, hourly: true, forecast: true)
        let tap = record(hours: -2, hourly: false)
        let w = HourlyCheck.window(now: now, records: [forecast, tap])
        XCTAssertEqual(w.start, HourlyCheck.window(now: now, records: []).start)
    }

    func testWindowKeepsYesterdayWhenObservedRecordIsOlder() {
        let now = at(hours: 0.5)
        let old = record(hours: -24 * 5, hourly: true, forecast: false)
        XCTAssertEqual(HourlyCheck.window(now: now, records: [old]).start,
                       HourlyCheck.window(now: now, records: []).start)
    }

    // MARK: shouldCompute

    func testShouldComputeSkipsUnusableHours() {
        let now = at(hours: 0.5)
        XCTAssertFalse(HourlyCheck.shouldCompute(weather(date: hour0, forecast: true, speed: .nan),
                                                 existing: nil, now: now))
        XCTAssertFalse(HourlyCheck.shouldCompute(weather(date: hour0, forecast: true, from: .infinity),
                                                 existing: nil, now: now))
        XCTAssertFalse(HourlyCheck.shouldCompute(weather(date: hour0, forecast: false, temp: .nan),
                                                 existing: nil, now: now))
    }

    func testObservedHourIsNeverWorkedOutAgain() {
        let now = at(hours: 5.5)
        let done = record(hours: 2, hourly: true, forecast: false)
        XCTAssertFalse(HourlyCheck.shouldCompute(weather(date: at(hours: 2), forecast: false),
                                                 existing: done, now: now))
        // Nothing saved yet: work it out.
        XCTAssertTrue(HourlyCheck.shouldCompute(weather(date: at(hours: 2), forecast: false),
                                                existing: nil, now: now))
        // A tap record for that hour doesn't count as an observed hourly record.
        let tap = record(hours: 2, hourly: false)
        XCTAssertTrue(HourlyCheck.shouldCompute(weather(date: at(hours: 2), forecast: false),
                                                existing: tap, now: now))
    }

    func testForecastHourIsWorkedOutAgainUntilItIsOver() {
        let now = at(hours: 2.5)
        let saved = record(hours: 2, hourly: true, forecast: true)
        XCTAssertTrue(HourlyCheck.shouldCompute(weather(date: at(hours: 2), forecast: true),
                                                existing: saved, now: now))
        XCTAssertTrue(HourlyCheck.shouldCompute(weather(date: at(hours: 5), forecast: true),
                                                existing: nil, now: now))
        // An hour that ended before now is not worked out as a forecast.
        XCTAssertFalse(HourlyCheck.shouldCompute(weather(date: at(hours: 1), forecast: true),
                                                 existing: nil, now: now))
        // Exactly at the end of the hour: over.
        XCTAssertFalse(HourlyCheck.shouldCompute(weather(date: at(hours: 1.5), forecast: true),
                                                 existing: nil, now: at(hours: 2.5)))
    }

    // MARK: isSavable / hourlyRecordsByHour

    func testIsSavableRejectsNumbersJSONCannotHold() {
        XCTAssertTrue(HourlyCheck.isSavable(record(hours: 0, hourly: true)))
        XCTAssertFalse(HourlyCheck.isSavable(record(hours: 0, hourly: true, windSpeed: .nan)))
        XCTAssertFalse(HourlyCheck.isSavable(record(hours: 0, hourly: true, peak: .infinity)))
        var r = record(hours: 0, hourly: true)
        r.nearestOpeningMeters = .nan
        XCTAssertFalse(HourlyCheck.isSavable(r))
        r = record(hours: 0, hourly: true)
        r.windFromDegrees = .infinity
        XCTAssertFalse(HourlyCheck.isSavable(r))
        r = record(hours: 0, hourly: true)
        r.outdoorTempC = .nan
        XCTAssertFalse(HourlyCheck.isSavable(r))
    }

    func testHourlyRecordsByHourKeysOnClockHourAndSkipsTaps() {
        let a = record(hours: 1.2, hourly: true)
        let b = record(hours: 2.7, hourly: true)
        let tap = record(hours: 3.1, hourly: false)
        let byHour = HourlyCheck.hourlyRecordsByHour([a, b, tap])
        XCTAssertEqual(byHour.count, 2)
        XCTAssertEqual(byHour[at(hours: 1)]?.id, a.id)
        XCTAssertEqual(byHour[at(hours: 2)]?.id, b.id)
        XCTAssertNil(byHour[at(hours: 3)])
    }

    func testHourlyRecordsByHourLaterRecordWinsASharedHour() {
        let first = record(hours: 1.1, hourly: true)
        let second = record(hours: 1.9, hourly: true)
        XCTAssertEqual(HourlyCheck.hourlyRecordsByHour([first, second])[at(hours: 1)]?.id, second.id)
    }

    // MARK: secondsUntilNextRun

    func testSecondsUntilNextRunIs30SecondsPastTheTopOfTheHour() {
        XCTAssertEqual(HourlyCheck.secondsUntilNextRun(after: at(hours: 0) + 600), 3000 + 30, accuracy: 1e-6)
        XCTAssertEqual(HourlyCheck.secondsUntilNextRun(after: at(hours: 0) + 3590), 40, accuracy: 1e-6)
        let top = HourlyCheck.secondsUntilNextRun(after: at(hours: 0))
        XCTAssertEqual(top, 3630, accuracy: 1e-6)
        XCTAssertGreaterThanOrEqual(top, 1)
        XCTAssertLessThanOrEqual(top, 3700)
    }

    // MARK: messages

    private let allProblems: [WeatherError] = [
        .missingPermissionText, .locationDenied, .locationNotAskedYet, .noLocation,
        .outsideUS, .offline, .serviceProblem(503), .unreadable,
    ]

    func testEveryHourlyMessageIsShortAndNeverSafe() {
        for p in allProblems {
            let m = HourlyCheck.message(for: p)
            XCTAssertFalse(m.isEmpty)
            XCTAssertFalse(m.lowercased().contains("safe"), m)
            XCTAssertLessThan(m.count, 120, m)
        }
        XCTAssertFalse(HourlyCheck.planChangedMessage.lowercased().contains("safe"))
        XCTAssertEqual(HourlyCheck.message(for: .offline), HourlyCheck.message(for: .serviceProblem(500)))
    }

    func testEveryWeatherErrorMessageIsPlainAndNeverSafe() {
        for p in allProblems {
            XCTAssertFalse(p.message.isEmpty)
            XCTAssertFalse(p.message.lowercased().contains("safe"), p.message)
        }
        XCTAssertTrue(WeatherError.serviceProblem(503).message.contains("503"))
        XCTAssertTrue(WeatherError.outsideUS.message.contains("U.S."))
        XCTAssertTrue(WeatherError.locationDenied.message.contains("Settings"))
    }

    // MARK: planChanged

    func testPlanChangedWhenDemoSwitches() {
        XCTAssertTrue(HourlyCheck.planChanged(spot(demo: true), house: HouseModel.demo, usingDemoHouse: false))
        XCTAssertTrue(HourlyCheck.planChanged(spot(demo: false), house: HouseModel.demo, usingDemoHouse: true))
    }

    func testPlanChangedWithoutSavedCopyOnlyCountsDemoSwitch() {
        let s = spot(demo: false, house: nil)
        var other = HouseModel.demo
        other.setNorthByHand(planNorthDeg: 33)
        XCTAssertFalse(HourlyCheck.planChanged(s, house: other, usingDemoHouse: false))
    }

    func testPlanChangedComparesTheSavedCopy() {
        let s = spot(demo: true, house: HouseModel.demo)
        XCTAssertFalse(HourlyCheck.planChanged(s, house: HouseModel.demo, usingDemoHouse: true))
        var edited = HouseModel.demo
        edited.setNorthByHand(planNorthDeg: 77)
        XCTAssertNotEqual(edited, HouseModel.demo)
        XCTAssertTrue(HourlyCheck.planChanged(s, house: edited, usingDemoHouse: true))
    }

    // MARK: WatchedSpot

    func testWatchedSpotKeepsWhatWasSaved() throws {
        let s = spot()
        XCTAssertEqual(s.generatorX, 1)
        XCTAssertEqual(s.generatorY, 2)
        XCTAssertEqual(s.exhaustAngle, 0.5)
        XCTAssertEqual(s.year, .after2000)
        XCTAssertEqual(s.size, .unknown)
        XCTAssertEqual(s.typeRule, PredictionRecord.currentRule)
        let g = try XCTUnwrap(s.generator)
        XCTAssertEqual(g.position, CGPoint(x: 1, y: 2))
        XCTAssertEqual(g.exhaustAngle, 0.5)
    }

    func testWatchedSpotGeneratorIsNilForNonNumbers() {
        var s = spot()
        s.generatorX = .nan
        XCTAssertNil(s.generator)
        s = spot()
        s.exhaustAngle = .infinity
        XCTAssertNil(s.generator)
    }

    func testWatchedSpotSizeReadsMissingOrUnknownAsNotSure() {
        var s = spot()
        s.generatorSize = nil
        XCTAssertEqual(s.size, .unknown)
        s.generatorSize = "Gigantic"
        XCTAssertEqual(s.size, .unknown)
        s.generatorSize = GeneratorSize.medium.rawValue
        XCTAssertEqual(s.size, .medium)
    }

    func testWatchedSpotTypeConventionalAndUnknownStay() {
        var s = spot()
        XCTAssertEqual(s.type, .conventional)
        s.generatorType = GeneratorType.unknown.rawValue
        XCTAssertEqual(s.type, .unknown)
        s.generatorType = "something else"
        XCTAssertNil(s.type)
        s.yearBuilt = "never"
        XCTAssertNil(s.year)
    }

    func testWatchedSpotCOReducingNeedsARecentRuleAndAVerifiedCatalogModel() throws {
        let entry = try XCTUnwrap(GeneratorCatalog.shared.models.first(where: { $0.isVerifiedUL2201 }))
        let size = GeneratorSetup.setting(for: entry).size

        var s = spot()
        s.generatorType = GeneratorType.lowCO.rawValue
        // No model id: Not sure (conventional rate).
        XCTAssertEqual(s.type, .unknown)

        s.generatorModelID = entry.id
        s.generatorSize = size.rawValue
        XCTAssertEqual(s.type, .lowCO)

        // Saved before rule 4: could have been set by hand.
        s.typeRule = 3
        XCTAssertEqual(s.type, .unknown)
        s.typeRule = nil
        XCTAssertEqual(s.type, .unknown)
        s.typeRule = PredictionRecord.currentRule

        // A model that is gone from the catalog.
        s.generatorModelID = "no-such-model"
        XCTAssertEqual(s.type, .unknown)

        // A different size than the catalog entry's.
        s.generatorModelID = entry.id
        s.generatorSize = (size == .large ? GeneratorSize.small : GeneratorSize.large).rawValue
        XCTAssertEqual(s.type, .unknown)
    }

    func testResolvedHousePrefersTheSavedCopyThenTheDemoHouse() {
        let own = spot(demo: false, house: HouseModel.demo)
        XCTAssertEqual(own.resolvedHouse(), HouseModel.demo)
        // A saved copy with no rooms is ignored; the demo flag then decides.
        var empty = HouseModel.demo
        empty.rooms = []
        let demoSpot = spot(demo: true, house: empty)
        XCTAssertEqual(demoSpot.resolvedHouse(), HouseModel.demo)
        XCTAssertEqual(spot(demo: true, house: nil).resolvedHouse(), HouseModel.demo)
    }

    func testIsSameSpotIgnoresSaveTimeButNotPositionOrSettings() {
        let a = spot()
        var b = spot()
        b.savedAt = a.savedAt.addingTimeInterval(9999)
        b.generatorModel = "Some name"
        XCTAssertTrue(a.isSameSpot(as: b))
        b.generatorX += 0.01
        XCTAssertFalse(a.isSameSpot(as: b))
        b = spot()
        b.exhaustAngle += 1
        XCTAssertFalse(a.isSameSpot(as: b))
        b = spot()
        b.generatorSize = GeneratorSize.large.rawValue
        XCTAssertFalse(a.isSameSpot(as: b))
        b = spot()
        b.yearBuilt = YearBuilt.before1960.rawValue
        XCTAssertFalse(a.isSameSpot(as: b))
        b = spot()
        b.generatorModelID = "x"
        XCTAssertFalse(a.isSameSpot(as: b))
        b = spot()
        b.typeRule = 3
        XCTAssertFalse(a.isSameSpot(as: b))
        b = spot()
        b.usingDemoHouse = false
        XCTAssertFalse(a.isSameSpot(as: b))
    }

    func testWatchedSpotSurvivesJSONRoundTrip() throws {
        let s = spot(demo: true, house: HouseModel.demo)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let back = try dec.decode(WatchedSpot.self, from: enc.encode(s))
        XCTAssertEqual(back, s)
    }
}

// MARK: - weather.gov text and units

final class Coverage1WeatherTests: XCTestCase {
    private let mph = 0.44704

    func testFahrenheitToCelsius() {
        XCTAssertEqual(NWSUnits.celsius(fromFahrenheit: 32), 0, accuracy: 1e-9)
        XCTAssertEqual(NWSUnits.celsius(fromFahrenheit: 212), 100, accuracy: 1e-9)
        XCTAssertEqual(NWSUnits.celsius(fromFahrenheit: -40), -40, accuracy: 1e-9)
        XCTAssertEqual(NWSUnits.celsius(fromFahrenheit: 34), 1.1111, accuracy: 1e-3)
    }

    func testWindSpeedWithUnitCode() {
        XCTAssertEqual(NWSUnits.metersPerSecond(36, unitCode: "wmoUnit:km_h-1"), 10, accuracy: 1e-9)
        XCTAssertEqual(NWSUnits.metersPerSecond(7, unitCode: "wmoUnit:m_s-1"), 7, accuracy: 1e-9)
        XCTAssertEqual(NWSUnits.metersPerSecond(10, unitCode: "wmoUnit:mi_h-1"), 10 * mph, accuracy: 1e-9)
        XCTAssertEqual(NWSUnits.metersPerSecond(10, unitCode: "wmoUnit:kn"), 5.14444, accuracy: 1e-6)
        // Unknown unit: weather.gov's default, km/h.
        XCTAssertEqual(NWSUnits.metersPerSecond(18, unitCode: ""), 5, accuracy: 1e-9)
    }

    func testWindTextUnits() throws {
        XCTAssertEqual(try XCTUnwrap(NWSUnits.metersPerSecond(fromText: "10 mph")), 10 * mph, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(NWSUnits.metersPerSecond(fromText: "10 kt")), 5.14444, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(NWSUnits.metersPerSecond(fromText: "10 knots")), 5.14444, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(NWSUnits.metersPerSecond(fromText: "4 m/s")), 4, accuracy: 1e-9)
        XCTAssertNil(NWSUnits.metersPerSecond(fromText: ""))
        XCTAssertNil(NWSUnits.metersPerSecond(fromText: "gusty"))
    }

    func testCalmToARange() throws {
        let r = try XCTUnwrap(NWSUnits.windRangeMetersPerSecond(fromText: "Calm to 5 mph"))
        XCTAssertEqual(r.low, 0)
        XCTAssertEqual(try XCTUnwrap(r.high), 5 * mph, accuracy: 1e-9)
    }

    func testUpperEndNeedsARealNumberAboveTheLowerEnd() {
        XCTAssertEqual(NWSUnits.upperEnd(low: 2, high: 4), 4)
        XCTAssertNil(NWSUnits.upperEnd(low: 2, high: 2))
        XCTAssertNil(NWSUnits.upperEnd(low: 2, high: nil))
        XCTAssertNil(NWSUnits.upperEnd(low: .nan, high: 4))
        XCTAssertNil(NWSUnits.upperEnd(low: 2, high: .infinity))
        XCTAssertEqual(NWSUnits.upperEnd(low: -1, high: 0.5), 0.5)
        XCTAssertNil(NWSUnits.upperEnd(low: -1, high: 0))
    }

    func testCompassWordsToDegrees() {
        XCTAssertEqual(NWSUnits.degrees(fromCompass: "N"), 0)
        XCTAssertEqual(NWSUnits.degrees(fromCompass: "SW"), 225)
        XCTAssertEqual(NWSUnits.degrees(fromCompass: " nne "), 22.5)
        XCTAssertEqual(NWSUnits.degrees(fromCompass: "NNW"), 337.5)
        XCTAssertNil(NWSUnits.degrees(fromCompass: "VRB"))
        XCTAssertNil(NWSUnits.degrees(fromCompass: ""))
        XCTAssertNil(NWSUnits.degrees(fromCompass: "North"))
        // Round trip with the 16 compass points.
        for (i, p) in Weather.compassPoints.enumerated() {
            XCTAssertEqual(NWSUnits.degrees(fromCompass: p), Double(i) * 22.5)
        }
    }

    func testCoordinatesAreRoundedToTwoDecimals() {
        XCTAssertEqual(WeatherService.sentCoordinate(30.267153), "30.27")
        XCTAssertEqual(WeatherService.sentCoordinate(-97.743057), "-97.74")
        XCTAssertEqual(WeatherService.sentCoordinate(0), "0.00")
    }

    func testWorstCaseOfNoHoursIsNil() {
        XCTAssertNil(WeatherService.worstCase(of: [], fallbackWindFrom: 200))
    }

    func testWorstCaseTakesCalmestWindAndColdestTemperature() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let hours = [
            WeatherHour(start: t0, windSpeed: 4, windFromDegrees: 90, tempC: 10),
            WeatherHour(start: t0.addingTimeInterval(3600), windSpeed: 1, windFromDegrees: 270, tempC: 6),
            WeatherHour(start: t0.addingTimeInterval(7200), windSpeed: 6, windFromDegrees: 0, tempC: -2),
        ]
        let w = try XCTUnwrap(WeatherService.worstCase(of: hours, fallbackWindFrom: 200))
        XCTAssertEqual(w.windSpeed, 1)
        XCTAssertEqual(w.windFromDegrees, 270)
        XCTAssertEqual(w.outdoorTempC, -2)
        XCTAssertFalse(w.windDirectionMissing)
    }

    // MARK: LiveWeather

    private let start = PredictionHistory.clockHour(Date(timeIntervalSince1970: 1_800_000_000))

    private func eight(speed: Double = 3, from: Double? = 180) -> [WeatherHour] {
        (0..<WeatherService.hoursToCheck).map {
            WeatherHour(start: start.addingTimeInterval(Double($0) * 3600), windSpeed: speed,
                        windFromDegrees: from, tempC: 5)
        }
    }

    func testCompleteDownloadIsEightConsecutiveHours() {
        let fetched = start.addingTimeInterval(600)
        XCTAssertTrue(LiveWeather.isComplete(eight(), fetchedAt: fetched))
        XCTAssertFalse(LiveWeather.isComplete(Array(eight().dropLast()), fetchedAt: fetched))
        XCTAssertFalse(LiveWeather.isComplete([], fetchedAt: fetched))
        var gap = eight()
        gap.remove(at: 3)
        gap.append(WeatherHour(start: start.addingTimeInterval(9 * 3600), windSpeed: 3, windFromDegrees: 180, tempC: 5))
        XCTAssertFalse(LiveWeather.isComplete(gap, fetchedAt: fetched))
    }

    func testCompleteDownloadMustCoverTheDownloadTime() {
        XCTAssertFalse(LiveWeather.isComplete(eight(), fetchedAt: start.addingTimeInterval(-1)))
        XCTAssertFalse(LiveWeather.isComplete(eight(), fetchedAt: start.addingTimeInterval(3600)))
        XCTAssertTrue(LiveWeather.isComplete(eight(), fetchedAt: start.addingTimeInterval(3599)))
    }

    func testCompleteDownloadNeedsRealNumbers() {
        let fetched = start.addingTimeInterval(600)
        XCTAssertFalse(LiveWeather.isComplete(eight(speed: -1), fetchedAt: fetched))
        XCTAssertFalse(LiveWeather.isComplete(eight(speed: .nan), fetchedAt: fetched))
        XCTAssertFalse(LiveWeather.isComplete(eight(from: 360), fetchedAt: fetched))
        XCTAssertFalse(LiveWeather.isComplete(eight(from: -5), fetchedAt: fetched))
        var bad = eight()
        bad[4].tempC = .nan
        XCTAssertFalse(LiveWeather.isComplete(bad, fetchedAt: fetched))
    }

    func testWindWithoutDirectionIsIncompleteButCalmIsFine() {
        let fetched = start.addingTimeInterval(600)
        XCTAssertFalse(LiveWeather.isComplete(eight(speed: 2, from: nil), fetchedAt: fetched))
        XCTAssertTrue(LiveWeather.isComplete(eight(speed: 0, from: nil), fetchedAt: fetched))
    }

    func testLiveWeatherSourceNamesTheNWS() {
        let w = Weather(windSpeed: 1, windFromDegrees: 0, outdoorTempC: 5)
        let live = LiveWeather(worstCase: w, hours: eight(), fetchedAt: start.addingTimeInterval(600))
        XCTAssertTrue(live.source.hasPrefix("National Weather Service, "))
        XCTAssertTrue(live.windSpeedHigh.isEmpty)
    }

    // MARK: HourlyWeather

    private func hourly(speed: Double = 3, high: Double? = nil, missing: Bool = false) -> HourlyWeather {
        HourlyWeather(date: start, windSpeed: speed, windFromDegrees: 123, outdoorTempC: 4,
                      isForecast: true, basis: "NWS forecast", directionMissing: missing,
                      windSpeedHigh: high)
    }

    func testReportedDirectionIsNilWhenMissing() {
        XCTAssertEqual(hourly().reportedWindFromDegrees, 123)
        XCTAssertNil(hourly(missing: true).reportedWindFromDegrees)
    }

    func testWeathersAddTheUpperEndOfARange() {
        XCTAssertEqual(hourly().weathers.count, 1)
        let ranged = hourly(speed: 2, high: 4).weathers
        XCTAssertEqual(ranged.map(\.windSpeed), [2, 4])
        XCTAssertEqual(hourly(speed: 2, high: 2).weathers.count, 1)
        XCTAssertEqual(hourly(speed: 2, high: 1).weathers.count, 1)
        XCTAssertEqual(hourly().weather, hourly().weathers[0])
    }

    func testHourWithWindButNoDirectionIsMarked() {
        XCTAssertTrue(hourly(speed: 3, missing: true).weather.windDirectionMissing)
        XCTAssertFalse(hourly(speed: 0, missing: true).weather.windDirectionMissing)
        XCTAssertFalse(hourly(speed: 3).weather.windDirectionMissing)
        XCTAssertTrue(hourly(speed: 2, high: 4, missing: true).weathers.allSatisfy(\.windDirectionMissing))
    }

    func testPredictionWeatherCarriesTheIndoorTemperature() {
        XCTAssertNil(hourly().weather.indoorTempC)
        XCTAssertEqual(hourly().predictionWeather(indoorTempC: 21).indoorTempC, 21)
    }
}

// MARK: - PPMText edges

final class Coverage1PPMTextTests: XCTestCase {
    func testBoundaryAtOnePpm() {
        XCTAssertTrue(PPMText.isUnderOne(0.999_999))
        XCTAssertFalse(PPMText.isUnderOne(1))
        XCTAssertEqual(PPMText.number(0.999_999), "<1")
        XCTAssertEqual(PPMText.number(1), "1")
        XCTAssertEqual(PPMText.withUnit(1), "1 ppm")
    }

    func testNumbersAreTruncatedNeverRoundedUp() {
        XCTAssertEqual(PPMText.number(8.99), "8")
        XCTAssertEqual(PPMText.withUnit(69.99), "69 ppm")
        XCTAssertEqual(PPMText.spoken(2.9), "2 parts per million")
    }

    func testHugeAndNonNumbersNeverTrap() {
        XCTAssertEqual(PPMText.number(1e300), "1000000")
        // NaN is not an estimate: "—", never "<1" (wave 2: NaN used to read as under 1 ppm).
        XCTAssertEqual(PPMText.number(.nan), "—")
        XCTAssertEqual(PPMText.withUnit(.infinity), "1000000 ppm")
        XCTAssertTrue(PPMText.isUnderOne(-5))
        XCTAssertFalse(PPMText.isUnderOne(.infinity))
        XCTAssertFalse(PPMText.isUnderOne(.nan))
        XCTAssertFalse(PPMText.isUnderOne(-.infinity))
    }

    // MARK: not-a-number and minus infinity

    func testNaNAndMinusInfinityShowUnknownNeverALowNumber() {
        for v in [Double.nan, -Double.nan, -.infinity, Double.signalingNaN] {
            XCTAssertTrue(PPMText.isUnknown(v), "\(v)")
            XCTAssertEqual(PPMText.number(v), "—")
            XCTAssertEqual(PPMText.withUnit(v), "ppm unknown")
            XCTAssertEqual(PPMText.spoken(v), "an unknown number of parts per million")
            XCTAssertEqual(PPMText.spokenPeak(v), "Predicted peak, unknown")
        }
    }

    func testNonFiniteNeverReadsAsUnderOneOrZero() {
        for v in [Double.nan, .infinity, -.infinity] {
            for s in [PPMText.number(v), PPMText.withUnit(v), PPMText.spoken(v), PPMText.spokenPeak(v),
                      SafetyRules.ppmWords(v)] {
                XCTAssertNotEqual(s, "<1", "\(v)")
                XCTAssertNotEqual(s, "0", "\(v)")
                XCTAssertFalse(s.contains("under 1"), "\(v): \(s)")
                XCTAssertFalse(s.hasPrefix("0"), "\(v): \(s)")
                XCTAssertFalse(s.lowercased().contains("safe"), s)
            }
        }
    }

    func testPlusInfinityStillShowsTheCap() {
        XCTAssertFalse(PPMText.isUnknown(.infinity))
        XCTAssertEqual(PPMText.number(.infinity), "1000000")
        XCTAssertEqual(PPMText.spoken(.infinity), "1000000 parts per million")
        XCTAssertEqual(SafetyRules.ppmWords(.infinity), "about 1000000")
    }

    func testNegativeFiniteNumbersStillClampToUnderOne() {
        for v in [-0.0, -1e-9, -3, -1e300, -Double.greatestFiniteMagnitude] {
            XCTAssertFalse(PPMText.isUnknown(v))
            XCTAssertEqual(PPMText.number(v), "<1")
            XCTAssertEqual(PPMText.withUnit(v), "under 1 ppm")
            XCTAssertEqual(SafetyRules.ppmWords(v), "under 1")
            XCTAssertEqual(SafetyRules.displayPPM(v), 0)
        }
    }

    func testDisplayPPMKeepsUnknownUnknown() {
        XCTAssertTrue(SafetyRules.displayPPM(.nan).isNaN)
        XCTAssertTrue(SafetyRules.displayPPM(-.infinity).isNaN)
        XCTAssertEqual(SafetyRules.displayPPM(.infinity), 1_000_000)
        XCTAssertEqual(SafetyRules.displayPPM(2e9), 1_000_000)
        XCTAssertEqual(SafetyRules.displayPPM(12.5), 12.5)
        XCTAssertEqual(SafetyRules.ppmWords(.nan), "unknown")
        XCTAssertEqual(SafetyRules.ppmWords(-.infinity), "unknown")
        // What the screens show for a displayPPM'd unknown is the same "—".
        XCTAssertEqual(PPMText.number(SafetyRules.displayPPM(.nan)), "—")
        XCTAssertEqual(PPMText.number(SafetyRules.displayPPM(-.infinity)), "—")
    }

    func testHighRiskHeadlineForAnUnknownEstimateHasNoNumber() {
        for v in [Double.nan, -.infinity] {
            let h = SafetyRules.highRiskEstimateHeadline(room: "Bedroom 1", ppm: v)
            XCTAssertEqual(h, "High risk: no usable estimate for Bedroom 1.")
            XCTAssertFalse(h.contains("under 1"))
        }
        XCTAssertTrue(SafetyRules.highRiskEstimateHeadline(room: "Den", ppm: 5).contains("about 5 ppm"))
    }

    /// The level for a value displayPPM passes on is never green, at any distance, wind or m9.
    func testDisplayedUnknownIsNeverGreen() {
        let w = Weather(windSpeed: 3, windFromDegrees: 270, outdoorTempC: 5)
        for raw in [Double.nan, .infinity, -.infinity] {
            let shown = SafetyRules.displayPPM(raw)
            for d in [0.5, SafetyRules.cpscFloorMeters, 10, 30] {
                for m9 in [1.0, 67.774, 132.271] {
                    for inRange in [true, false] {
                        XCTAssertNotEqual(CoreMLPredictor.spotLevel(worstPPM: shown, distanceToOutline: d,
                                                                    weather: w, m9: m9, featuresInRange: inRange),
                                          .lower, "\(raw) at \(d) m")
                    }
                }
                XCTAssertNotEqual(SafetyRules.level(forPPM: shown, distanceToOutline: d, weather: w), .lower)
            }
        }
    }

    func testNeverShowsAZeroAndNeverSaysSafe() {
        for v in stride(from: -2.0, through: 120.0, by: 0.37) {
            for s in [PPMText.number(v), PPMText.withUnit(v), PPMText.spoken(v), PPMText.spokenPeak(v)] {
                XCTAssertFalse(s.lowercased().contains("safe"), s)
                XCTAssertFalse(s.hasPrefix("0"), s)
            }
        }
    }

    func testSpokenPeakAlwaysSaysItIsAnEstimate() {
        for v in [0.0, 0.5, 1, 9, 70, 1e9] {
            XCTAssertTrue(PPMText.spokenPeak(v).contains("an estimate"), PPMText.spokenPeak(v))
            XCTAssertTrue(PPMText.spokenPeak(v).hasPrefix("Predicted peak, "))
        }
    }
}
