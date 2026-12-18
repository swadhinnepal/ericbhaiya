import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// RangeWindWatchTests.swift
//
// Round-3 judge fixes (gaps 4 and 5):
//   - a forecast wind range ("5 to 10 mph") is checked at both ends: the hour is the worst of the
//     two, so a range can only take green away (GreenGates.forecastHourWeathers,
//     PredictionWorkflow.compute / worstOfVariants, HourlyWeather.weathers);
//   - an hour with one number behaves exactly as before;
//   - the watched spot stops being watched when the plan changes (HourlyCheck.planChanged).
// (The 20 ft + 0.3 m green floor is tested in DecisionRuleTests.)
// No test here reads or writes a file on the phone.

final class RangeWindWatchTests: XCTestCase {

    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let mph = 0.44704

    // MARK: - Parsing

    func testParsingARangeGivesBothEndsInMetresPerSecond() throws {
        let r = try XCTUnwrap(NWSUnits.windRangeMetersPerSecond(fromText: "5 to 10 mph"))
        XCTAssertEqual(r.low, 5 * mph, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.high), 10 * mph, accuracy: 1e-9)
        // The hour's main wind is still the lower number.
        XCTAssertEqual(try XCTUnwrap(NWSUnits.metersPerSecond(fromText: "5 to 10 mph")), 5 * mph, accuracy: 1e-9)
    }

    func testOneNumberHasNoUpperEnd() throws {
        let r = try XCTUnwrap(NWSUnits.windRangeMetersPerSecond(fromText: "10 mph"))
        XCTAssertEqual(r.low, 10 * mph, accuracy: 1e-9)
        XCTAssertNil(r.high)
        let calm = try XCTUnwrap(NWSUnits.windRangeMetersPerSecond(fromText: "Calm"))
        XCTAssertEqual(calm.low, 0)
        XCTAssertNil(calm.high)
        XCTAssertEqual(NWSUnits.metersPerSecond(fromText: "calm"), 0)
        XCTAssertNil(NWSUnits.windRangeMetersPerSecond(fromText: "unknown"))
        // Other units, and a "range" whose ends are the same.
        let kmh = try XCTUnwrap(NWSUnits.windRangeMetersPerSecond(fromText: "18 to 36 km/h"))
        XCTAssertEqual(kmh.low, 5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(kmh.high), 10, accuracy: 1e-9)
        XCTAssertNil(NWSUnits.windRangeMetersPerSecond(fromText: "10 to 10 mph")?.high)
        XCTAssertNil(NWSUnits.upperEnd(low: 3, high: .nan))
        XCTAssertNil(NWSUnits.upperEnd(low: 3, high: 2))
    }

    // MARK: - The weathers one forecast hour is checked with

    func testUnrangedHourIsExactlyTheOldWeather() {
        for (speed, from) in [(0.0, nil), (2.0, 90.0), (3.0, nil), (12.0, 200.0)] as [(Double, Double?)] {
            let old = GreenGates.forecastHourWeather(windSpeed: speed, windFromDegrees: from, fallbackFrom: 200,
                                                     outdoorTempC: 2, indoorTempC: nil)
            let now = GreenGates.forecastHourWeathers(windSpeed: speed, windSpeedHigh: nil, windFromDegrees: from,
                                                      fallbackFrom: 200, outdoorTempC: 2, indoorTempC: nil)
            XCTAssertEqual(now, [old])
            // An "upper end" that isn't above the lower one adds nothing.
            XCTAssertEqual(GreenGates.forecastHourWeathers(windSpeed: speed, windSpeedHigh: speed, windFromDegrees: from,
                                                           fallbackFrom: 200, outdoorTempC: 2, indoorTempC: nil), [old])
        }
        let hour = HourlyWeather(date: start, windSpeed: 2, windFromDegrees: 90, outdoorTempC: 2,
                                 isForecast: true, basis: "NWS forecast")
        XCTAssertEqual(hour.weathers, [hour.weather])
    }

    func testRangedHourAddsTheUpperEnd() {
        let ws = GreenGates.forecastHourWeathers(windSpeed: 2, windSpeedHigh: 4.5, windFromDegrees: 90,
                                                 fallbackFrom: 200, outdoorTempC: 2, indoorTempC: nil)
        XCTAssertEqual(ws.count, 2)
        XCTAssertEqual(ws[0].windSpeed, 2)
        XCTAssertEqual(ws[1].windSpeed, 4.5)
        XCTAssertEqual(ws[1].windFromDegrees, 90)
        // Calm with no direction up to wind with no direction: the upper end can never be green (gate 3).
        let calmUp = GreenGates.forecastHourWeathers(windSpeed: 0, windSpeedHigh: 2.2, windFromDegrees: nil,
                                                     fallbackFrom: 200, outdoorTempC: 2, indoorTempC: nil)
        XCTAssertFalse(calmUp[0].windDirectionMissing)
        XCTAssertTrue(calmUp[1].windDirectionMissing)
        let hour = HourlyWeather(date: start, windSpeed: 2, windFromDegrees: 90, outdoorTempC: 2,
                                 isForecast: true, basis: "NWS forecast", windSpeedHigh: 4.5)
        XCTAssertEqual(hour.weather.windSpeed, 2)            // the main wind stays the lower end
        XCTAssertEqual(hour.weathers.map(\.windSpeed), [2, 4.5])
    }

    // MARK: - The hour is the worst of its ends

    /// Green below 3 m/s, High risk at 3 m/s and above.
    private func greenOnlyInLightWind(_ w: Weather) -> (level: RiskLevel, ppm: Double) {
        w.windSpeed < 3 ? (level: .lower, ppm: 0.05) : (level: .higher, ppm: 12)
    }

    private func job(hours: [(start: Date, weather: Weather)]) -> PredictionJob {
        PredictionJob(house: HouseModel.demo,
                      generator: GeneratorPlacement(position: CGPoint(x: 0, y: 20), exhaustAngle: 0),
                      weather: Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 2),
                      forecastHours: hours, yearBuilt: .unknown, generatorType: .unknown, generatorSize: .unknown)
    }

    private func entries(_ i: Int, low: Double, high: Double?) -> [(start: Date, weather: Weather)] {
        GreenGates.forecastHourWeathers(windSpeed: low, windSpeedHigh: high, windFromDegrees: 200,
                                        fallbackFrom: 200, outdoorTempC: 2, indoorTempC: nil)
            .map { (start: start.addingTimeInterval(Double(i) * 3600), weather: $0) }
    }

    func testRangedHourWhoseUpperEndIsRedIsNeverGreen() throws {
        let fake = FakePredictor(answer: greenOnlyInLightWind)
        // One hour, "4 to 8 mph" style: the lower end alone would be green.
        let hours = entries(0, low: 2, high: 4.5)
        let out = try XCTUnwrap(PredictionWorkflow.compute(job(hours: hours), with: fake, isCurrent: { true }))
        XCTAssertEqual(out.answer.overall, RiskLevel.higher)
        XCTAssertEqual(out.weather.windSpeed, 4.5)
        XCTAssertEqual(out.worstHourStart, start)
        XCTAssertEqual(out.hourCount, 1)                     // one hour, two weathers
        XCTAssertEqual(out.mapHours.map(\.windSpeed), [2, 4.5])

        // The hourly History check: the same hour worked out at both ends.
        let hour = HourlyWeather(date: start, windSpeed: 2, windFromDegrees: 200, outdoorTempC: 2,
                                 isForecast: true, basis: "NWS forecast", windSpeedHigh: 4.5)
        let runs = hour.weathers.map {
            fake.predictRooms(house: .demo, generator: GeneratorPlacement(position: CGPoint(x: 0, y: 20), exhaustAngle: 0),
                              weather: $0, yearBuilt: .unknown, generatorType: .unknown, generatorSize: .unknown)
        }
        XCTAssertEqual(runs.first?.overall, RiskLevel.lower)
        let worst = try XCTUnwrap(PredictionWorkflow.worstOfVariants(runs))
        XCTAssertEqual(worst.overall, RiskLevel.higher)
    }

    func testUnrangedHoursComputeExactlyAsBefore() throws {
        let fake = FakePredictor(answer: greenOnlyInLightWind)
        let hours = entries(0, low: 2, high: nil) + entries(1, low: 1, high: nil)
        XCTAssertEqual(hours.count, 2)
        let out = try XCTUnwrap(PredictionWorkflow.compute(job(hours: hours), with: fake, isCurrent: { true }))
        XCTAssertEqual(out.answer.overall, RiskLevel.lower)
        XCTAssertEqual(out.hourCount, 2)
        XCTAssertEqual(out.mapHours.count, 2)
        XCTAssertEqual(fake.roomsCalls, 2)                   // no extra model work
        XCTAssertEqual(fake.fullCalls.count, 1)
    }

    func testWorstOfVariantsKeepsEachRoomsWorst() throws {
        let a = UUID(), b = UUID()
        func run(_ overall: RiskLevel, _ pa: Double, _ la: RiskLevel, _ pb: Double, _ lb: RiskLevel) -> Prediction {
            Prediction(rooms: [RoomResult(id: a, name: "A", isBedroom: true, peakPPM: pa, level: la, reason: "ra"),
                               RoomResult(id: b, name: "B", isBedroom: false, peakPPM: pb, level: lb, reason: "rb")],
                       overall: overall, headline: "\(overall)", nearestOpeningMeters: 5, isPlaceholder: false,
                       openingIntensity: [:], zone: [])
        }
        let low = run(.lower, 0.05, .lower, 0.02, .lower)
        let high = run(.cantTell, 0.03, .lower, 2, .cantTell)
        let worst = try XCTUnwrap(PredictionWorkflow.worstOfVariants([low, high]))
        XCTAssertEqual(worst.overall, RiskLevel.cantTell)
        XCTAssertEqual(worst.headline, high.headline)
        let byID = Dictionary(uniqueKeysWithValues: worst.rooms.map { ($0.id, $0) })
        XCTAssertEqual(byID[a]?.peakPPM, 0.05)
        XCTAssertEqual(byID[b]?.peakPPM, 2)
        XCTAssertEqual(byID[b]?.level, RiskLevel.cantTell)
        XCTAssertEqual(byID[a]?.reason, "ra")                // no note added
        // One run comes back unchanged; none gives nil.
        XCTAssertEqual(PredictionWorkflow.worstOfVariants([low])?.headline, low.headline)
        XCTAssertNil(PredictionWorkflow.worstOfVariants([]))
        // A run the model couldn't work out is never hidden behind a green one.
        var failed = run(.cantTell, 0, .cantTell, 0, .cantTell)
        failed.didNotRun = true
        XCTAssertEqual(PredictionWorkflow.worstOfVariants([low, failed])?.didNotRun, true)
    }

    // MARK: - The watched spot and plan changes

    private func spot(house: HouseModel?, demo: Bool = false) -> WatchedSpot {
        WatchedSpot(generator: GeneratorPlacement(position: CGPoint(x: 0, y: 20), exhaustAngle: 0),
                    generatorType: .unknown, yearBuilt: .unknown, usingDemoHouse: demo, house: house,
                    savedAt: start)
    }

    func testSamePlanKeepsWatching() {
        let house = HouseModel.demo
        XCTAssertFalse(HourlyCheck.planChanged(spot(house: house), house: house, usingDemoHouse: false))
        XCTAssertFalse(HourlyCheck.planChanged(spot(house: house, demo: true), house: house, usingDemoHouse: true))
    }

    func testChangedPlanStopsWatching() {
        let old = HouseModel.demo
        var rescanned = old
        rescanned.walls.removeLast()
        XCTAssertTrue(HourlyCheck.planChanged(spot(house: old), house: rescanned, usingDemoHouse: false))
        var answered = old
        answered.hasBasement = (old.hasBasement == true) ? false : true
        XCTAssertTrue(HourlyCheck.planChanged(spot(house: old), house: answered, usingDemoHouse: false))
        if !old.openings.isEmpty {
            var relabelled = old
            relabelled.openings.removeFirst()
            XCTAssertTrue(HourlyCheck.planChanged(spot(house: old), house: relabelled, usingDemoHouse: false))
        }
        // Demo house <-> scan.
        XCTAssertTrue(HourlyCheck.planChanged(spot(house: old, demo: true), house: old, usingDemoHouse: false))
        XCTAssertTrue(HourlyCheck.planChanged(spot(house: old), house: old, usingDemoHouse: true))
    }

    func testOldSpotWithoutAPlanCopyOnlyStopsOnADemoSwitch() {
        XCTAssertFalse(HourlyCheck.planChanged(spot(house: nil), house: .demo, usingDemoHouse: false))
        XCTAssertTrue(HourlyCheck.planChanged(spot(house: nil, demo: true), house: .demo, usingDemoHouse: false))
    }

    func testPlanChangedLineIsShortAndNeverSaysSafe() {
        let line = HourlyCheck.planChangedMessage
        XCTAssertEqual(line, "Your plan changed. Predict CO again to watch this spot.")
        XCTAssertFalse(line.lowercased().contains("safe"))
    }
}
