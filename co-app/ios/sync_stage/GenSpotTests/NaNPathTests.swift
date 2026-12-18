import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// NaNPathTests.swift
//
// Wave 4 (W4-1): an unknown estimate (NaN or minus infinity, PPMText.isUnknown) must read as
// unknown and never make green, a low number, or a dropped room more likely:
//   - GenSpotCOModel.ppm(fromLog:) keeps a NaN model output NaN (max(0, .nan) was 0 ppm);
//   - SafetyRules.worstPPM: NaN if any room is unknown (ppms.max() is order-dependent with NaN);
//   - CoreMLPredictor.spotLevel(roomPPMs:): never green with an unknown room, still red by
//     distance, and still red when another room is red;
//   - SafetyRules.roomsWorstFirst: unknown rooms first, then highest ppm, stable;
//   - NorthSafety.worstCase / PredictionWorkflow.mergedRooms keep a room unknown in any run, and
//     the run picked for the headline / drawn wind / worst hour is the one with the unknown room.
// The model test uses the real trees (skipped when the model isn't there); the rest use small
// hand-made answers. Nothing here reads or writes the user's files or settings.

final class NaNPathTests: XCTestCase {

    private let weather = Weather(windSpeed: 3, windFromDegrees: 200, outdoorTempC: 2)
    private let kitchen = UUID()
    private let bedroom = UUID()
    private let hall = UUID()

    private func room(_ id: UUID, _ name: String, _ ppm: Double, _ level: RiskLevel = .cantTell,
                      reason: String = "") -> RoomResult {
        RoomResult(id: id, name: name, isBedroom: name == "Bedroom", peakPPM: ppm, level: level, reason: reason)
    }

    private func run(_ rooms: [RoomResult], _ overall: RiskLevel = .cantTell, headline: String = "h",
                     zone: [ZoneCell] = []) -> Prediction {
        Prediction(rooms: rooms, overall: overall, headline: headline, nearestOpeningMeters: 5,
                   isPlaceholder: false, openingIntensity: [:], zone: zone)
    }

    private func unknown(_ v: Double?) -> Bool { v.map(PPMText.isUnknown) ?? false }

    // MARK: 1. ppm(fromLog:)

    func testPPMFromLogKeepsNaN() throws {
        let m: CoreMLPredictor
        do { m = try CoreMLParityTests.predictor.get().0 } catch {
            throw XCTSkip("GenSpotCO model not available: \(error)")
        }
        XCTAssertTrue(m.coModel.ppm(fromLog: .nan, kgPerHour: 3).isNaN, "NaN must not become 0 ppm")
        XCTAssertTrue(PPMText.isUnknown(m.coModel.ppm(fromLog: .nan, kgPerHour: 0.15)))
        // unchanged: a tiny value under the floor is still 0, a real value is still a number
        XCTAssertEqual(m.coModel.ppm(fromLog: -10, kgPerHour: 3), 0)
        let real = m.coModel.ppm(fromLog: 1, kgPerHour: 3)
        XCTAssertTrue(real.isFinite && real > 0)
        // a huge value is still capped, never NaN
        XCTAssertEqual(m.coModel.ppm(fromLog: 400, kgPerHour: 3), 1_000_000)
    }

    // MARK: 2. worstPPM and spotLevel(roomPPMs:)

    func testWorstPPMIsUnknownWhateverTheOrder() {
        XCTAssertEqual(SafetyRules.worstPPM([]), 0)
        XCTAssertEqual(SafetyRules.worstPPM([1, 2, 3]), 3)
        XCTAssertEqual(SafetyRules.worstPPM([.infinity, 2]), .infinity)
        for list: [Double] in [[1, .nan, 3], [.nan, 1, 3], [3, 1, .nan], [.nan], [-.infinity, 2], [2, -.infinity]] {
            XCTAssertTrue(SafetyRules.worstPPM(list).isNaN, "\(list)")
        }
    }

    func testSpotLevelWithAnUnknownRoomIsNeverGreen() {
        // the same low rooms are green at 30 m, so only the unknown room changes the answer
        XCTAssertEqual(CoreMLPredictor.spotLevel(roomPPMs: [0.001, 0.002], distanceToOutline: 30, weather: weather,
                                                 m9: 70, featuresInRange: true), .lower)
        for list: [Double] in [[0.001, .nan, 0.002], [.nan, 0.001], [0.002, 0.001, .nan], [.nan], [0.001, -.infinity]] {
            XCTAssertEqual(CoreMLPredictor.spotLevel(roomPPMs: list, distanceToOutline: 30, weather: weather,
                                                     m9: 70, featuresInRange: true), .cantTell, "\(list)")
        }
    }

    func testSpotLevelWithAnUnknownRoomStaysRedByDistanceAndByAnotherRoom() {
        // under 3 ft: red by rule, unknown or not
        XCTAssertEqual(CoreMLPredictor.spotLevel(roomPPMs: [.nan, 0.001], distanceToOutline: 0.5, weather: weather,
                                                 m9: 70, featuresInRange: true), .higher)
        XCTAssertEqual(CoreMLPredictor.spotLevel(worstPPM: .nan, distanceToOutline: 0.5, weather: weather,
                                                 m9: 70, featuresInRange: true), .higher)
        // a known room at the red line is red even next to an unknown room, in any order
        for list: [Double] in [[.nan, 50], [50, .nan], [0.001, .nan, SafetyRules.redLinePPM]] {
            XCTAssertEqual(CoreMLPredictor.spotLevel(roomPPMs: list, distanceToOutline: 30, weather: weather,
                                                     m9: 70, featuresInRange: true), .higher, "\(list)")
        }
        // and with no unknown room the answer is spotLevel(worstPPM:) exactly as before
        for list: [Double] in [[1, 50], [0.001], [], [2.9, 0.1]] {
            XCTAssertEqual(CoreMLPredictor.spotLevel(roomPPMs: list, distanceToOutline: 7, weather: weather,
                                                     m9: 70, featuresInRange: true),
                           CoreMLPredictor.spotLevel(worstPPM: list.max() ?? 0, distanceToOutline: 7,
                                                     weather: weather, m9: 70, featuresInRange: true), "\(list)")
        }
    }

    // MARK: 3. One room order

    func testRoomsWorstFirstPutsUnknownFirstThenHighestAndIsStable() {
        let a = room(UUID(), "A", 2), b = room(UUID(), "B", .nan), c = room(UUID(), "C", 50)
        let d = room(UUID(), "D", 2), e = room(UUID(), "E", -.infinity), f = room(UUID(), "F", 0)
        let sorted = SafetyRules.roomsWorstFirst([a, b, c, d, e, f])
        XCTAssertEqual(sorted.map(\.name), ["B", "E", "C", "A", "D", "F"])
        XCTAssertTrue(PPMText.isUnknown(sorted.first!.peakPPM), "rooms.first is the unknown room")
        // no unknown room: highest first, ties keep their order
        XCTAssertEqual(SafetyRules.roomsWorstFirst([a, f, c, d]).map(\.name), ["C", "A", "D", "F"])
        XCTAssertTrue(SafetyRules.roomsWorstFirst([]).isEmpty)
        XCTAssertTrue(SafetyRules.ppmIsWorse(.nan, than: 1_000_000))
        XCTAssertFalse(SafetyRules.ppmIsWorse(1_000_000, than: .nan))
        XCTAssertFalse(SafetyRules.ppmIsWorse(.nan, than: .nan))
    }

    // MARK: 4/5. NorthSafety.worstCase

    func testWorstCaseKeepsARoomUnknownInAnyDirection() {
        let g = GeneratorPlacement(position: CGPoint(x: 0, y: 20), exhaustAngle: 0)
        let r1 = run([room(kitchen, "Kitchen", 5), room(bedroom, "Bedroom", .nan), room(hall, "Hall", .nan)])
        let r2 = run([room(kitchen, "Kitchen", 7), room(bedroom, "Bedroom", 3), room(hall, "Hall", .nan)])
        for runs in [[r1, r2], [r2, r1]] {
            let out = NorthSafety.worstCase(of: runs, house: HouseModel.demo, generator: g)
            XCTAssertEqual(out.rooms.count, 3, "no room is dropped, even one unknown in every direction")
            let byID = Dictionary(uniqueKeysWithValues: out.rooms.map { ($0.id, $0.peakPPM) })
            XCTAssertEqual(byID[kitchen], 7)
            XCTAssertTrue(unknown(byID[bedroom]), "unknown in one direction stays unknown")
            XCTAssertTrue(unknown(byID[hall]))
            XCTAssertTrue(PPMText.isUnknown(out.rooms[0].peakPPM), "unknown rooms sort first")
            XCTAssertEqual(out.rooms.last?.id, kitchen)
            XCTAssertNotEqual(out.overall, .lower)
        }
    }

    func testWorstCaseZoneSquareUnknownInAnyDirectionStaysUnknown() {
        let g = GeneratorPlacement(position: CGPoint(x: 0, y: 20), exhaustAngle: 0)
        let p = CGPoint(x: 0, y: 30)
        let a = run([room(kitchen, "Kitchen", 1)], zone: [ZoneCell(center: p, level: .cantTell, worstPPM: .nan)])
        let b = run([room(kitchen, "Kitchen", 1)], zone: [ZoneCell(center: p, level: .cantTell, worstPPM: 5)])
        for runs in [[a, b], [b, a]] {
            let out = NorthSafety.worstCase(of: runs, house: HouseModel.demo, generator: g)
            XCTAssertEqual(out.zone.count, 1)
            XCTAssertTrue(unknown(out.zone.first?.worstPPM), "NaN must not become 0 or 5")
            XCTAssertNotEqual(out.zone.first?.level, .lower)
        }
    }

    func testWorstRunIsTheOneWithTheUnknownRoom() {
        let g = GeneratorPlacement(position: CGPoint(x: 0, y: 20), exhaustAngle: 0)
        let known = run([room(kitchen, "Kitchen", 80, .higher), room(bedroom, "Bedroom", 1)], .higher,
                        headline: "KNOWN")
        // its rooms in the old order (unknown last): the choice must not depend on rooms.first
        let unknownRun = run([room(kitchen, "Kitchen", 20, .higher), room(bedroom, "Bedroom", .nan)], .higher,
                             headline: "UNKNOWN")
        XCTAssertEqual(NorthSafety.worstRunIndex([known, unknownRun]), 1)
        XCTAssertEqual(NorthSafety.worstRunIndex([unknownRun, known]), 0)
        let out = NorthSafety.worstCase(of: [known, unknownRun], house: HouseModel.demo, generator: g)
        XCTAssertEqual(out.overall, .higher)
        XCTAssertTrue(out.headline.hasPrefix("UNKNOWN"), out.headline)
        // the level still decides first: a Warning run with an unknown room doesn't beat a red run
        let yellowUnknown = run([room(bedroom, "Bedroom", .nan)], .cantTell)
        XCTAssertEqual(NorthSafety.worstRunIndex([yellowUnknown, known]), 1)
        // all known: the highest top room, ties keep the earlier (unchanged)
        let low = run([room(kitchen, "Kitchen", 10, .higher)], .higher)
        XCTAssertEqual(NorthSafety.worstRunIndex([low, known]), 1)
        XCTAssertEqual(NorthSafety.worstRunIndex([known, known]), 0)
    }

    // MARK: 4. PredictionWorkflow

    func testMergedRoomsKeepAnUnknownRoomAndSortItFirst() {
        let r1 = run([room(kitchen, "Kitchen", 5, reason: "k1"), room(bedroom, "Bedroom", .nan, reason: "b1")])
        let r2 = run([room(kitchen, "Kitchen", 7, .higher, reason: "k2"), room(bedroom, "Bedroom", 3, reason: "b2")])
        for runs in [[r1, r2], [r2, r1]] {
            let merged = PredictionWorkflow.mergedRooms(runs, note: "")
            XCTAssertEqual(merged.map(\.id), [bedroom, kitchen])
            XCTAssertTrue(PPMText.isUnknown(merged[0].peakPPM))
            XCTAssertEqual(merged[0].reason, "b1", "the unknown run's reason goes with it")
            XCTAssertEqual(merged[1].peakPPM, 7)
            XCTAssertEqual(merged[1].level, .higher, "the level stays the worst level")
        }
    }

    func testWorstOfVariantsPicksTheRunWithTheUnknownRoom() {
        let known = run([room(kitchen, "Kitchen", 5)], headline: "KNOWN")
        let unknownRun = run([room(kitchen, "Kitchen", 1), room(bedroom, "Bedroom", .nan)], headline: "UNKNOWN")
        for runs in [[known, unknownRun], [unknownRun, known]] {
            let out = PredictionWorkflow.worstOfVariants(runs)
            XCTAssertEqual(out?.headline, "UNKNOWN")
            XCTAssertTrue(PPMText.isUnknown(out?.rooms.first?.peakPPM ?? 0))
        }
    }

    func testWorstForecastHourPicksTheHourWithAnUnknownRoom() {
        // wind 1: Warning, 50 ppm; wind 2: Warning, unknown
        let fake = FakePredictor(answer: { w in (level: .cantTell, ppm: w.windSpeed == 2 ? .nan : 50) })
        let g = GeneratorPlacement(position: CGPoint(x: 0, y: 9), exhaustAngle: 0)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        func hour(_ i: Double, wind: Double) -> (start: Date, weather: Weather) {
            (start: t0.addingTimeInterval(i * 3600),
             weather: Weather(windSpeed: wind, windFromDegrees: 180, outdoorTempC: 5))
        }
        func worst(_ hs: [(start: Date, weather: Weather)]) -> Date? {
            PredictionWorkflow.worstForecastHour(of: hs, house: HouseModel.demo, generator: g,
                                                 yearBuilt: .unknown, generatorType: .unknown,
                                                 generatorSize: .unknown, using: fake)?.start
        }
        XCTAssertEqual(worst([hour(0, wind: 1), hour(1, wind: 2)]), hour(1, wind: 2).start)
        XCTAssertEqual(worst([hour(0, wind: 2), hour(1, wind: 1)]), hour(0, wind: 2).start)
    }
}
