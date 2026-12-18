import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// ModelDownTests.swift
//
// 1. When the Core ML model didn't load (AppState.isModelAvailable false), History shows no green:
//    PredictionRecord.modelDownCap turns Lower risk into Warning; High risk and Warning stay.
// 2. "Predict CO" records go through the same usable-number filter as hourly records
//    (PredictionHistory.addIfSavable / HourlyCheck.isSavable).
// 3. WatchedSpotStore refuses a spot whose position or direction isn't a real number, and keeps
//    the spot saved before.
// No real user data: a throwaway history file with a random name, and temporary files for the spot.

final class ModelDownTests: XCTestCase {

    private let hour0 = PredictionHistory.clockHour(Date(timeIntervalSince1970: 1_800_000_000))
    private func at(hours h: Double) -> Date { hour0.addingTimeInterval(h * 3600) }

    private func record(level: RiskLevel, roomLevel: RiskLevel? = nil, hours: Double = 0,
                        windSpeed: Double = 3, ppm: Double = 2, opening: Double = 10,
                        temp: Double = 5, distance: Double? = 10) -> PredictionRecord {
        var r = PredictionRecord(id: UUID(), date: at(hours: hours),
                                 overall: level.rawValue,
                                 rooms: [.init(name: "Bedroom 1", isBedroom: true, peakPPM: ppm,
                                               level: (roomLevel ?? level).rawValue)],
                                 nearestOpeningMeters: opening, windSpeed: windSpeed, windFromDegrees: 180,
                                 outdoorTempC: temp,
                                 generatorType: GeneratorType.conventional.rawValue,
                                 usingDemoHouse: false, isPlaceholder: false,
                                 source: .tap, isForecast: nil,
                                 ruleVersion: PredictionRecord.currentRule, computedAt: nil)
        r.distanceToOutlineMeters = distance
        return r
    }

    private func withHistory(_ body: (PredictionHistory, String) throws -> Void) rethrows {
        let name = "test-model-down-history-\(UUID().uuidString).json"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(PredictionHistory(fileName: name), name)
    }

    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("test-watched-spot-\(UUID().uuidString).json")
    }

    private func spot(x: Double = 8, y: Double = -3, angle: Double = 0.5) -> WatchedSpot {
        var s = WatchedSpot(generator: GeneratorPlacement(position: CGPoint(x: 8, y: -3), exhaustAngle: 0.5),
                            generatorType: .conventional, yearBuilt: YearBuilt.allCases[0],
                            usingDemoHouse: true, house: nil,
                            savedAt: Date(timeIntervalSince1970: 1_800_000_000))
        s.generatorX = x
        s.generatorY = y
        s.exhaustAngle = angle
        return s
    }

    // MARK: 1. Model down: no green in History

    func testModelDownCapOnlyTurnsGreenIntoWarning() {
        XCTAssertEqual(PredictionRecord.modelDownCap(.lower, modelAvailable: false), .cantTell)
        XCTAssertEqual(PredictionRecord.modelDownCap(.cantTell, modelAvailable: false), .cantTell)
        XCTAssertEqual(PredictionRecord.modelDownCap(.higher, modelAvailable: false), .higher)
        XCTAssertNil(PredictionRecord.modelDownCap(nil, modelAvailable: false))
        for level in [RiskLevel.lower, .cantTell, .higher] {
            XCTAssertEqual(PredictionRecord.modelDownCap(level, modelAvailable: true), level,
                           "the model loaded: nothing changes")
        }
    }

    func testSavedGreenIsShownAsWarningWhenTheModelIsDown() {
        let now = at(hours: 1)
        let green = record(level: .lower)
        // As before when the model loaded (default) ...
        XCTAssertEqual(green.displayLevel(now: now), .lower)
        XCTAssertEqual(green.level(forRoom: "Bedroom 1", now: now), .lower)
        XCTAssertEqual(green.level(forRoom: nil, now: now), .lower)
        // ... but never green when it didn't.
        XCTAssertEqual(green.displayLevel(now: now, modelAvailable: false), .cantTell)
        XCTAssertEqual(green.level(forRoom: "Bedroom 1", now: now, modelAvailable: false), .cantTell)
        XCTAssertEqual(green.level(forRoom: nil, now: now, modelAvailable: false), .cantTell)
    }

    func testRedAndWarningStayAsSavedWhenTheModelIsDown() {
        let now = at(hours: 1)
        let red = record(level: .higher, ppm: 40)
        XCTAssertEqual(red.displayLevel(now: now, modelAvailable: false), .higher)
        XCTAssertEqual(red.level(forRoom: "Bedroom 1", now: now, modelAvailable: false), .higher)
        let yellow = record(level: .cantTell)
        XCTAssertEqual(yellow.displayLevel(now: now, modelAvailable: false), .cantTell)
        // A green room inside a red answer: the room is capped, the whole answer stays red.
        let mixed = record(level: .higher, roomLevel: .lower)
        XCTAssertEqual(mixed.displayLevel(now: now, modelAvailable: false), .higher)
        XCTAssertNotEqual(mixed.level(forRoom: "Bedroom 1", now: now, modelAvailable: false), .lower)
        // A room that wasn't in the prediction still has no answer.
        XCTAssertNil(red.level(forRoom: "Nowhere", now: now, modelAvailable: false))
    }

    func testNoSavedLevelIsGreenWhenTheModelIsDown() {
        let now = at(hours: 1)
        for overall in [RiskLevel.lower, .cantTell, .higher] {
            for room in [RiskLevel.lower, .cantTell, .higher] {
                for distance in [nil, 2.0, 10.0, 50.0] {
                    let r = record(level: overall, roomLevel: room, distance: distance)
                    XCTAssertNotEqual(r.displayLevel(now: now, modelAvailable: false), .lower)
                    XCTAssertNotEqual(r.level(forRoom: "Bedroom 1", now: now, modelAvailable: false), .lower)
                }
            }
        }
    }

    // MARK: 2. Tap records: only usable ones are saved

    func testUsableTapRecordIsSaved() {
        withHistory { history, name in
            XCTAssertTrue(history.addIfSavable(record(level: .cantTell)))
            XCTAssertEqual(history.records.count, 1)
            XCTAssertEqual(PredictionHistory(fileName: name).records.count, 1, "and written to the file")
        }
    }

    func testUnusableTapRecordsAreNotSaved() {
        withHistory { history, name in
            let bad = [record(level: .lower, windSpeed: .nan),
                       record(level: .lower, ppm: .nan),
                       record(level: .higher, ppm: .infinity),
                       record(level: .lower, opening: .nan),
                       record(level: .lower, temp: -.infinity)]
            for r in bad {
                XCTAssertFalse(HourlyCheck.isSavable(r))
                XCTAssertFalse(history.addIfSavable(r))
            }
            XCTAssertTrue(history.records.isEmpty)
            XCTAssertTrue(PredictionHistory(fileName: name).records.isEmpty)
        }
    }

    func testUnusableTapRecordDoesNotReplaceAnEarlierOne() {
        withHistory { history, _ in
            let good = record(level: .cantTell, hours: 0)
            XCTAssertTrue(history.addIfSavable(good))
            // A second tap a moment later (would normally merge) holding a NaN: ignored.
            var bad = record(level: .lower, windSpeed: .nan)
            bad.date = good.date.addingTimeInterval(5)
            XCTAssertFalse(history.addIfSavable(bad))
            XCTAssertEqual(history.records.map(\.id), [good.id])
        }
    }

    // MARK: 3. Watched spot: a spot that isn't a real number is never saved

    func testFiniteSpotSavesAndLoads() {
        let file = tempURL()
        defer { try? FileManager.default.removeItem(at: file) }
        let s = spot()
        XCTAssertTrue(WatchedSpotStore.isSavable(s))
        XCTAssertTrue(WatchedSpotStore.save(s, to: file))
        XCTAssertEqual(WatchedSpotStore.load(from: file), s)
    }

    func testNonFiniteSpotIsRefusedAndTheOldSpotIsKept() {
        let file = tempURL()
        defer { try? FileManager.default.removeItem(at: file) }
        let old = spot()
        XCTAssertTrue(WatchedSpotStore.save(old, to: file))
        let bad = [spot(x: .nan), spot(y: .infinity), spot(angle: .nan), spot(x: -.infinity, y: .nan)]
        for b in bad {
            XCTAssertFalse(WatchedSpotStore.isSavable(b))
            XCTAssertFalse(WatchedSpotStore.save(b, to: file), "never crashes, and refuses")
            XCTAssertEqual(WatchedSpotStore.load(from: file), old, "the spot saved before is kept")
        }
    }

    func testNonFiniteSpotWithNoEarlierFileWritesNothing() {
        let file = tempURL()
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertFalse(WatchedSpotStore.save(spot(x: .nan), to: file))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertNil(WatchedSpotStore.load(from: file))
    }
}
