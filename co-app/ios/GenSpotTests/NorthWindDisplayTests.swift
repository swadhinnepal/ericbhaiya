import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// NorthWindDisplayTests.swift
//
// With north unknown (or a forecast hour with no wind direction, or example weather) the answer is
// the worst of several wind directions. Prediction.sweptWind records the direction that gave it, so
// the 3D scene draws that wind instead of the forecast's (eric's screenshot: High risk 12 ppm, but
// the plume drawn blowing away from the house). These check the pure parts: NorthSafety.worstCase,
// the copy paths, PredictionWorkflow, NorthSafety.sceneWeather and the shown words.

final class NorthWindDisplayTests: XCTestCase {

    private func demo(north: Double?) -> HouseModel {
        var h = HouseModel.demo
        if let n = north {
            h.setNorthByHand(planNorthDeg: n)
        } else {
            h.planNorthDeg = nil
            h.northSource = .unknown
        }
        return h
    }

    private let roomID = UUID()

    private func run(_ level: RiskLevel, ppm: Double) -> Prediction {
        let r = RoomResult(id: roomID, name: "Bedroom", isBedroom: true, peakPPM: ppm, level: level, reason: "")
        return Prediction(rooms: [r], overall: level, headline: "run \(ppm)", nearestOpeningMeters: 5,
                          isPlaceholder: false, openingIntensity: [:], zone: [])
    }

    private let generator = GeneratorPlacement(position: CGPoint(x: 0, y: 15), exhaustAngle: Double.pi / 2)

    // MARK: NorthSafety.worstCase

    /// The swept direction is the worst run's: most serious level first, then the highest room.
    func testSweptDirectionIsTheWorstRun() {
        let house = demo(north: nil)
        // Highest ppm at 90 degrees, but only Warning; the High risk runs are at 225 (12 ppm) and 315 (10).
        let levels: [(RiskLevel, Double)] = [(.lower, 1), (.cantTell, 3), (.cantTell, 40), (.lower, 2),
                                             (.cantTell, 5), (.higher, 12), (.cantTell, 4), (.higher, 10)]
        let runs = levels.map { run($0.0, ppm: $0.1) }
        let p = NorthSafety.worstCase(of: runs, house: house, generator: generator)
        XCTAssertEqual(p.overall, .higher)
        XCTAssertEqual(p.sweptWindFromDegrees ?? -1, 225, accuracy: 1e-9)
        XCTAssertEqual(p.sweptWind?.cause, .northUnknown)
        XCTAssertEqual(p.sweptWind?.directionCount, 8)
        XCTAssertTrue(p.headline.hasPrefix("run 12"), "the headline and the drawn direction are the same run")

        // No High risk run: the highest room wins; ties keep the earlier direction.
        let calm = [(RiskLevel.cantTell, 2.0), (.cantTell, 6), (.lower, 1), (.cantTell, 6),
                    (.lower, 0), (.lower, 0), (.lower, 0), (.lower, 0)].map { run($0.0, ppm: $0.1) }
        let q = NorthSafety.worstCase(of: calm, house: house, generator: generator, cause: .directionMissing)
        XCTAssertEqual(q.sweptWindFromDegrees ?? -1, 45, accuracy: 1e-9)
        XCTAssertEqual(q.sweptWind?.cause, .directionMissing)
    }

    /// The placeholder formula with north unknown: the recorded direction is the worst of the 8.
    func testPlaceholderRecordsTheWorstDirection() {
        let predictor = PlaceholderPredictor()
        let unknown = demo(north: nil)
        let atTop = demo(north: 0)   // same plan angle for every wind (effectivePlanNorthDeg 0 both)
        for spot in [CGPoint(x: 0, y: 11.5), CGPoint(x: -14, y: -2), CGPoint(x: 15, y: -1)] {
            let g = GeneratorPlacement(position: spot, exhaustAngle: Double.pi / 2)
            let w = Weather(windSpeed: 2, windFromDegrees: 202, outdoorTempC: 0)
            let p = predictor.predict(house: unknown, generator: g, weather: w,
                                      yearBuilt: .y1980to2000, generatorType: .conventional)
            guard let swept = p.sweptWind else { return XCTFail("no swept direction at \(spot)") }
            XCTAssertTrue(NorthSafety.sweepDegrees.contains(swept.fromDegrees))
            func key(_ d: Double) -> (Int, Double) {
                var one = w
                one.windFromDegrees = d
                let r = predictor.predict(house: atTop, generator: g, weather: one,
                                          yearBuilt: .y1980to2000, generatorType: .conventional)
                return (NorthSafety.rank(r.overall), r.rooms.first?.peakPPM ?? 0)
            }
            let chosen = key(swept.fromDegrees)
            for d in NorthSafety.sweepDegrees {
                XCTAssertFalse(key(d) > chosen, "direction \(d) is worse than the recorded one at \(spot)")
            }
        }
    }

    /// North known and the forecast gives a direction: no sweep, nothing recorded.
    func testNoSweepWhenNorthIsKnown() {
        let p = PlaceholderPredictor().predict(house: demo(north: 0), generator: generator,
                                               weather: Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 0),
                                               yearBuilt: .y1980to2000, generatorType: .conventional)
        XCTAssertNil(p.sweptWind)
        XCTAssertNil(p.sweptWindFromDegrees)
    }

    // MARK: copy paths

    func testSweptWindSurvivesCopies() {
        let runs = (0..<8).map { run($0 == 3 ? .higher : .cantTell, ppm: $0 == 3 ? 15 : 1) }
        let p = NorthSafety.worstCase(of: runs, house: demo(north: nil), generator: generator)
        let s = p.sweptWind
        XCTAssertEqual(s?.fromDegrees, 135)
        XCTAssertEqual(p.withHeadline("other").sweptWind, s)
        XCTAssertEqual(p.cappedAtWarning(lowerBecomes: "x").sweptWind, s)
        XCTAssertEqual(PredictionWorkflow.finalAnswer(p, usingDemoHouse: true, lowerAllowed: false,
                                                      distanceToOutline: 10, forecastHourCount: 0,
                                                      house: nil, spot: nil).sweptWind, s)
        XCTAssertEqual(PredictionWorkflow.working(from: p, keepZone: false, nearestOpeningMeters: 5).sweptWind, s)

        // A wind range (two variants): the chosen variant's direction is kept.
        var other = run(.cantTell, ppm: 2)
        other.sweptWind = Prediction.SweptWind(fromDegrees: 0, directionCount: 8, cause: .northUnknown)
        XCTAssertEqual(PredictionWorkflow.worstOfVariants([other, p])?.sweptWind, s)
        XCTAssertEqual(PredictionWorkflow.worstOfVariants([p, other])?.sweptWind, s)
    }

    /// Example weather (north known): the answer is the worst of 9 directions, and says which.
    func testExampleWeatherRecordsTheWorstOfNine() {
        // Wind from 90 degrees is the only High risk one.
        let fake = FakePredictor { w in w.windFromDegrees == 90 ? (level: .higher, ppm: 14) : (level: .cantTell, ppm: 1) }
        var job = PredictionJob(house: HouseModel.demo, generator: generator,
                                weather: Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 2),
                                forecastHours: nil, yearBuilt: .unknown,
                                generatorType: .unknown, generatorSize: .unknown)
        job.weatherIsExample = true
        let out = PredictionWorkflow.compute(job, with: fake, isCurrent: { true })
        let s = out?.answer.sweptWind
        XCTAssertEqual(s?.fromDegrees, 90)
        XCTAssertEqual(s?.directionCount, 9)
        XCTAssertEqual(s?.cause, .exampleWeather)

        // Not example weather: no sweep recorded.
        job.weatherIsExample = false
        XCTAssertNil(PredictionWorkflow.compute(job, with: fake, isCurrent: { true })?.answer.sweptWind)
    }

    // MARK: the scene's weather

    func testSceneWeatherDrawsTheSweptDirection() {
        var w = Weather(windSpeed: 2, windFromDegrees: 202.5, outdoorTempC: 1)
        w.windDirectionMissing = true
        let s = Prediction.SweptWind(fromDegrees: 45, directionCount: 8, cause: .northUnknown)

        let shown = NorthSafety.sceneWeather(w, sweptWind: s, house: demo(north: nil))
        XCTAssertEqual(shown.weather.windFromDegrees, 45)
        XCTAssertFalse(shown.weather.windDirectionMissing)
        XCTAssertEqual(shown.weather.windSpeed, 2)
        XCTAssertEqual(shown.sweep, s)

        // No sweep: the forecast wind, unchanged.
        let none = NorthSafety.sceneWeather(w, sweptWind: nil, house: demo(north: 0))
        XCTAssertEqual(none.weather, w)
        XCTAssertNil(none.sweep)

        // A north-unknown sweep left over after north was set is not drawn.
        let stale = NorthSafety.sceneWeather(w, sweptWind: s, house: demo(north: 0))
        XCTAssertEqual(stale.weather, w)
        XCTAssertNil(stale.sweep)

        // A missing-direction sweep with north set is drawn.
        let missing = Prediction.SweptWind(fromDegrees: 270, directionCount: 8, cause: .directionMissing)
        XCTAssertEqual(NorthSafety.sceneWeather(w, sweptWind: missing, house: demo(north: 0)).weather.windFromDegrees, 270)
    }

    // MARK: shown words

    func testShownWords() {
        func tag(_ c: Prediction.SweptWind.Cause, _ n: Int = 8) -> Prediction.SweptWind {
            Prediction.SweptWind(fromDegrees: 0, directionCount: n, cause: c)
        }
        XCTAssertEqual(tag(.northUnknown).sceneTag, "WORST OF 8 WIND DIRECTIONS · NORTH NOT SET")
        XCTAssertEqual(tag(.directionMissing).sceneTag, "WORST OF 8 WIND DIRECTIONS · NO WIND DIRECTION IN FORECAST")
        XCTAssertEqual(tag(.exampleWeather, 9).sceneTag, "WORST OF 9 WIND DIRECTIONS · EXAMPLE WEATHER")
        XCTAssertEqual(NorthSafety.mapCaption, "WORST OF 8 WIND DIRECTIONS · SET NORTH")
        var all = [NorthSafety.mapCaption, NorthSafety.mapCaptionSpoken]
        for c in [Prediction.SweptWind.Cause.northUnknown, .directionMissing, .exampleWeather] {
            all += [tag(c).sceneTag, tag(c).spokenSentence]
        }
        for s in all {
            XCTAssertFalse(s.lowercased().contains("safe"), s)
            XCTAssertFalse(s.lowercased().contains("tonight"), s)
        }
    }
}
