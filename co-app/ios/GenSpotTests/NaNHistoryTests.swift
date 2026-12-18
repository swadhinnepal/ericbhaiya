import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// NaNHistoryTests.swift
//
// An UNKNOWN room estimate (NaN, or minus infinity) in History and in the hourly check:
//  - an hourly run with an unknown room on a Warning / High risk answer is saved and replaces the
//    earlier record for that hour (which may have been green);
//  - a run that didn't run, has no rooms or can't be saved removes the earlier record for that hour;
//  - a red answer always reaches the alert rules (RedAlertNotifier's pure part), saved or not;
//  - worstPPM / worstRoom are unknown when any room is unknown, whatever the room order.
// Uses a uniquely named test History file that is deleted after each test (never the user's
// History). No notification is sent: only RedAlertNotifier's pure rules are called.

final class NaNHistoryTests: XCTestCase {

    /// A fixed clock hour; `now` is 20 minutes into it.
    private let hour0 = PredictionHistory.clockHour(Date(timeIntervalSince1970: 1_800_000_000))
    private var now: Date { hour0.addingTimeInterval(20 * 60) }
    private func at(hours h: Double) -> Date { hour0.addingTimeInterval(h * 3600) }

    private func room(_ name: String, _ ppm: Double, _ level: RiskLevel) -> PredictionRecord.RoomPeak {
        .init(name: name, isBedroom: true, peakPPM: ppm, level: level.rawValue)
    }

    /// An hourly forecast record for the hour starting `offset` hours after hour0, worked out at
    /// hour0 (fresh), 30 m from the house: a Lower risk one is shown green.
    private func record(_ level: RiskLevel, hours offset: Double = 1,
                        rooms: [PredictionRecord.RoomPeak]? = nil,
                        source: PredictionRecord.RecordSource = .hourly,
                        ruleVersion: Int? = PredictionRecord.currentRule) -> PredictionRecord {
        var r = PredictionRecord(id: UUID(), date: at(hours: offset),
                                 overall: level.rawValue,
                                 rooms: rooms ?? [room("Bedroom 1", 0.2, level)],
                                 nearestOpeningMeters: 30, windSpeed: 3, windFromDegrees: 180,
                                 outdoorTempC: 5, generatorType: GeneratorType.conventional.rawValue,
                                 usingDemoHouse: false, isPlaceholder: false,
                                 source: source, isForecast: source == .hourly,
                                 ruleVersion: ruleVersion, computedAt: hour0)
        r.distanceToOutlineMeters = 30
        return r
    }

    private func withHistory(_ body: (PredictionHistory, String) throws -> Void) rethrows {
        let name = "test-nan-history-\(UUID().uuidString).json"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(PredictionHistory(fileName: name), name)
    }

    /// What AppState.startHourlyCheck does with one check's results.
    private func apply(_ results: HourlyCheck.HourResults, to history: PredictionHistory) {
        history.upsertHourly(contentsOf: results.save, removingHours: results.clearHours)
    }

    // MARK: 1. An unknown room replaces the older record for that hour

    func testOlderGreenRecordIsReallyGreen() {
        // The set-up below is meaningful: the older record is shown as Lower risk.
        XCTAssertEqual(record(.lower).displayLevel(now: now), .lower)
    }

    func testHourlyRunWithNaNRoomReplacesOlderGreenRecord() throws {
        try withHistory { history, name in
            let green = record(.lower)
            history.upsertHourly(green)
            let unknown = record(.cantTell, rooms: [room("Kitchen", 0.3, .cantTell),
                                                    room("Bedroom 1", .nan, .cantTell)])
            XCTAssertTrue(HourlyCheck.isSavable(unknown))
            var results = HourlyCheck.HourResults()
            HourlyCheck.sortHour(unknown.date, record: unknown, into: &results)
            XCTAssertEqual(results.save.map(\.id), [unknown.id])
            XCTAssertTrue(results.clearHours.isEmpty)
            apply(results, to: history)

            for records in [history.records, PredictionHistory(fileName: name).records] {
                XCTAssertEqual(records.map(\.id), [unknown.id], "the green record for that hour is gone")
                let saved = try XCTUnwrap(records.first)
                XCTAssertTrue(saved.worstPPM.isNaN)
                XCTAssertNotEqual(saved.displayLevel(now: now), .lower)
                XCTAssertEqual(PPMText.number(try XCTUnwrap(saved.peak(forRoom: nil))), PPMText.unknownNumber)
            }
        }
    }

    func testRedRunWithNaNRoomIsSaved() {
        let red = record(.higher, rooms: [room("Bedroom 1", .nan, .higher), room("Kitchen", 3, .cantTell)])
        XCTAssertTrue(HourlyCheck.isSavable(red))
        let minusInf = record(.higher, rooms: [room("Bedroom 1", -.infinity, .higher)])
        XCTAssertTrue(HourlyCheck.isSavable(minusInf))
    }

    // MARK: 2. A failed run removes the older record for that hour

    func testFailedRunRemovesOlderRecordForThatHourOnly() {
        withHistory { history, name in
            let green = record(.lower, hours: 1)
            let other = record(.lower, hours: 2)
            let tap = record(.lower, hours: 1.2, source: .tap)
            history.upsertHourly(contentsOf: [green, other])
            history.add(tap)

            var results = HourlyCheck.HourResults()
            HourlyCheck.sortHour(at(hours: 1), record: nil, into: &results)    // didn't run / no rooms
            XCTAssertEqual(results.clearHours, [at(hours: 1)])
            XCTAssertTrue(results.save.isEmpty)
            XCTAssertTrue(results.forAlerts.isEmpty)
            apply(results, to: history)

            for records in [history.records, PredictionHistory(fileName: name).records] {
                XCTAssertFalse(records.contains { $0.id == green.id }, "no older answer stands in")
                XCTAssertTrue(records.contains { $0.id == other.id }, "other hours are kept")
                XCTAssertTrue(records.contains { $0.id == tap.id }, "tap records are never removed")
            }
        }
    }

    func testRemovalMidHourMatchesTheClockHour() {
        withHistory { history, _ in
            history.upsertHourly(record(.lower, hours: 3))
            history.upsertHourly(contentsOf: [], removingHours: [at(hours: 3.6)])
            XCTAssertTrue(history.records.isEmpty)
        }
    }

    func testNewRecordWinsOverRemovalForTheSameHour() {
        withHistory { history, _ in
            history.upsertHourly(record(.lower, hours: 1))
            let fresh = record(.cantTell, hours: 1)
            history.upsertHourly(contentsOf: [fresh], removingHours: [at(hours: 1)])
            XCTAssertEqual(history.records.map(\.id), [fresh.id])
        }
    }

    func testGreenWithUnknownRoomIsNotSavedAndClearsTheHour() {
        withHistory { history, _ in
            history.upsertHourly(record(.lower, hours: 1))
            let bad = record(.lower, rooms: [room("Bedroom 1", .nan, .lower)])
            XCTAssertFalse(HourlyCheck.isSavable(bad))
            XCTAssertFalse(history.addIfSavable(bad))
            var results = HourlyCheck.HourResults()
            HourlyCheck.sortHour(bad.date, record: bad, into: &results)
            XCTAssertTrue(results.save.isEmpty)
            XCTAssertTrue(results.alertOnly.isEmpty)
            XCTAssertEqual(results.clearHours, [at(hours: 1)])
            apply(results, to: history)
            XCTAssertTrue(history.records.isEmpty)
        }
    }

    // MARK: 3. A red answer always reaches the alert rules

    func testRedRunWithNaNRoomTriggersTheAlertRules() {
        let red = record(.higher, hours: 2, rooms: [room("Bedroom 1", .nan, .higher), room("Kitchen", 0.1, .cantTell)])
        var results = HourlyCheck.HourResults()
        HourlyCheck.sortHour(red.date, record: red, into: &results)
        XCTAssertEqual(results.forAlerts.map(\.id), [red.id])
        XCTAssertEqual(red.displayLevel(now: now), .higher)
        XCTAssertEqual(RedAlertNotifier.redHoursToAlert(records: results.forAlerts, now: now,
                                                         alreadyAlerted: [], spotKey: "spot-A"),
                       [at(hours: 2)])
        XCTAssertEqual(RedAlertNotifier.hoursToSchedule(records: results.forAlerts, now: now), [at(hours: 2)])
    }

    func testUnsavableRedRunStillAlertsButIsNotSaved() {
        withHistory { history, _ in
            history.upsertHourly(record(.lower, hours: 2))
            let red = record(.higher, hours: 2, rooms: [room("Bedroom 1", .infinity, .higher)])
            XCTAssertFalse(HourlyCheck.isSavable(red))
            var results = HourlyCheck.HourResults()
            HourlyCheck.sortHour(red.date, record: red, into: &results)
            XCTAssertTrue(results.save.isEmpty)
            XCTAssertEqual(results.alertOnly.map(\.id), [red.id])
            XCTAssertEqual(results.clearHours, [at(hours: 2)])
            XCTAssertEqual(RedAlertNotifier.redHoursToAlert(records: results.forAlerts, now: now,
                                                             alreadyAlerted: [], spotKey: "spot-A"),
                           [at(hours: 2)])
            apply(results, to: history)
            XCTAssertTrue(history.records.isEmpty, "the older green hour is removed, never kept")
        }
    }

    func testUnsavableWarningDoesNotAlert() {
        var w = record(.cantTell, hours: 2)
        w.outdoorTempC = .nan
        var results = HourlyCheck.HourResults()
        HourlyCheck.sortHour(w.date, record: w, into: &results)
        XCTAssertTrue(results.forAlerts.isEmpty)
        XCTAssertEqual(results.clearHours, [at(hours: 2)])
    }

    // MARK: 4. worstPPM / worstRoom with an unknown room in any position

    func testWorstPPMAndWorstRoomAreUnknownWhereverTheUnknownRoomIs() throws {
        for unknownValue in [Double.nan, -.infinity] {
            let known = [room("A", 2, .cantTell), room("B", 30, .higher), room("C", 0.5, .cantTell)]
            for position in 0...known.count {
                var rooms = known
                rooms.insert(room("U", unknownValue, .cantTell), at: position)
                var r = record(.higher)
                r.rooms = rooms
                XCTAssertTrue(r.worstPPM.isNaN, "unknown at \(position)")
                XCTAssertEqual(r.worstRoom?.name, "U", "unknown at \(position)")
                XCTAssertTrue(try XCTUnwrap(r.peak(forRoom: nil)).isNaN)
                XCTAssertEqual(PPMText.number(r.worstPPM), PPMText.unknownNumber,
                               "never a number from another room")
                XCTAssertEqual(r.peak(forRoom: "B"), 30, "a known room keeps its own number")
            }
        }
    }

    func testWorstPPMWithoutUnknownRoomsIsUnchanged() {
        var r = record(.higher)
        r.rooms = [room("A", 2, .cantTell), room("B", 30, .higher), room("C", .infinity, .higher)]
        XCTAssertEqual(r.worstPPM, .infinity)
        XCTAssertEqual(r.worstRoom?.name, "C")
        r.rooms = []
        XCTAssertEqual(r.worstPPM, 0)
        XCTAssertNil(r.worstRoom)
    }

    func testUnknownRoomIsNeverShownGreen() {
        // A file could hold one (older versions, or hand-edited): it is shown as Warning.
        let r = record(.lower, rooms: [room("Bedroom 1", .nan, .lower), room("Kitchen", 0.1, .lower)])
        XCTAssertEqual(r.displayLevel(now: now), .cantTell)
        XCTAssertEqual(r.level(forRoom: "Bedroom 1", now: now), .cantTell)
        XCTAssertEqual(r.level(forRoom: "Kitchen", now: now), .lower, "a known room is unchanged")
    }

    func testOldRuleRecordKeepsRedFromAKnownRoomBesideAnUnknownOne() {
        // ruleVersion nil: re-read by today's levels from the highest KNOWN room (20 ppm: red).
        for rooms in [[room("U", .nan, .higher), room("K", 20, .higher)],
                      [room("K", 20, .higher), room("U", .nan, .higher)]] {
            let r = record(.higher, rooms: rooms, ruleVersion: nil)
            XCTAssertEqual(r.displayLevel(now: now), .higher)
        }
    }

    // MARK: Tap path

    func testDoubleTapWithUnknownRoomStillMerges() {
        withHistory { history, _ in
            let rooms = [room("Bedroom 1", .nan, .cantTell)]
            let first = record(.cantTell, hours: 0, rooms: rooms, source: .tap)
            var second = record(.cantTell, hours: 0, rooms: rooms, source: .tap)
            second.date = first.date.addingTimeInterval(5)
            XCTAssertTrue(history.addIfSavable(first))
            XCTAssertTrue(history.addIfSavable(second))
            XCTAssertEqual(history.records.map(\.id), [second.id], "NaN == NaN for the merge")
        }
    }
}
