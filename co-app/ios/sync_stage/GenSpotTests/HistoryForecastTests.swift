import XCTest
import Foundation
import SwiftUI
@testable import GenSpot

// HistoryForecastTests.swift
//
// Checks History's forecast freshness cap (PredictionRecord.forecastCap / displayLevel(now:)), the
// chart's rules that keep Warning off the ppm scale (HistoryChartRules in Views/HistoryView.swift),
// PredictionHistory.removeAll(), and the "Keep screen on while watching" rule (KeepScreenOn).
// Set-up: the GenSpotTests folder is synced into the test target; press Cmd-U.

final class HistoryForecastTests: XCTestCase {

    /// A fixed clock hour, and the forecast used 10 minutes into it.
    private let hour0 = PredictionHistory.clockHour(Date(timeIntervalSince1970: 1_800_000_000))
    private var computed: Date { hour0.addingTimeInterval(10 * 60) }

    private func at(hours h: Double) -> Date { hour0.addingTimeInterval(h * 3600) }

    /// One hourly record for the hour starting `offset` hours after hour0.
    private func record(_ level: RiskLevel, hours offset: Int, forecast: Bool = true,
                        computedAt: Date?) -> PredictionRecord {
        PredictionRecord(id: UUID(), date: at(hours: Double(offset)),
                         overall: level.rawValue,
                         rooms: [.init(name: "Bedroom 1", isBedroom: true, peakPPM: 2, level: level.rawValue)],
                         nearestOpeningMeters: 10, windSpeed: 3, windFromDegrees: 180, outdoorTempC: 5,
                         generatorType: GeneratorType.conventional.rawValue,
                         usingDemoHouse: false, isPlaceholder: false,
                         source: .hourly, isForecast: forecast,
                         ruleVersion: PredictionRecord.currentRule,
                         computedAt: computedAt)
            .atDistance(10)   // past the green floor: a record with no distance never shows green
    }

    // MARK: - Forecast freshness cap

    func testFreshNearForecastKeepsLowerRisk() {
        let r = record(.lower, hours: 2, computedAt: computed)
        let viewed = computed.addingTimeInterval(30 * 60)
        XCTAssertEqual(r.displayLevel(now: viewed), .lower)
        XCTAssertEqual(r.level(forRoom: "Bedroom 1", now: viewed), .lower)
        XCTAssertNil(r.forecastCap(now: viewed))
        XCTAssertNil(r.forecastCapNote(forRoom: nil, now: viewed))
    }

    // Green now needs SafetyRules.greenMinMeters (6.4 m): an older green record saved closer than
    // that is shown as Warning; one at or past it keeps Lower risk; one without a distance is unchanged.
    func testOldGreenCloserThanTheGreenFloorIsShownAsWarning() {
        let viewed = computed.addingTimeInterval(30 * 60)
        var near = record(.lower, hours: 2, computedAt: computed)
        near.distanceToOutlineMeters = 6.2
        XCTAssertEqual(near.displayLevel(now: viewed), .cantTell)
        var far = record(.lower, hours: 2, computedAt: computed)
        far.distanceToOutlineMeters = SafetyRules.greenMinMeters
        XCTAssertEqual(far.displayLevel(now: viewed), .lower)
        var odd = record(.lower, hours: 2, computedAt: computed)
        odd.distanceToOutlineMeters = .nan
        XCTAssertEqual(odd.displayLevel(now: viewed), .cantTell)
        var red = record(.higher, hours: 2, computedAt: computed)
        red.distanceToOutlineMeters = 2
        XCTAssertEqual(red.displayLevel(now: viewed), .higher)
    }

    func testForecastMoreThan8HoursAheadIsShownAsWarning() {
        let viewed = computed.addingTimeInterval(60)
        // Hour 8 starts 7 h 50 min after the forecast: still Lower risk.
        XCTAssertEqual(record(.lower, hours: 8, computedAt: computed).displayLevel(now: viewed), .lower)
        // Hour 9 starts 8 h 50 min after it: Warning, with the note.
        let far = record(.lower, hours: 9, computedAt: computed)
        XCTAssertEqual(far.displayLevel(now: viewed), .cantTell)
        XCTAssertEqual(far.level(forRoom: "Bedroom 1", now: viewed), .cantTell)
        XCTAssertEqual(far.forecastCap(now: viewed), .tooFarAhead)
        XCTAssertEqual(far.forecastCapNote(forRoom: nil, now: viewed),
                       PredictionRecord.forecastCapText(.tooFarAhead))
        // Still Warning once the hour is over: the main screen never showed it as Lower risk.
        XCTAssertEqual(far.displayLevel(now: at(hours: 12)), .cantTell)
    }

    func testOldForecastOfAComingHourIsShownAsWarning() {
        let r = record(.lower, hours: 5, computedAt: computed)
        // 2 h 59 min after the forecast: fine.
        XCTAssertEqual(r.displayLevel(now: computed.addingTimeInterval(179 * 60)), .lower)
        // 3 h 1 min after it, and hour 5 hasn't happened yet: Warning.
        let late = computed.addingTimeInterval(181 * 60)
        XCTAssertEqual(r.displayLevel(now: late), .cantTell)
        XCTAssertEqual(r.forecastCap(now: late), .tooOld)
        XCTAssertEqual(r.forecastCapNote(forRoom: "Bedroom 1", now: late), "Older forecast: shown as Warning")
    }

    func testPastHourKeepsWhatItPredicted() {
        // Hour 2 (worked out 1 h 50 min ahead) viewed at hour 6: it's over, so it keeps Lower risk.
        let r = record(.lower, hours: 2, computedAt: computed)
        XCTAssertEqual(r.displayLevel(now: at(hours: 6)), .lower)
        XCTAssertNil(r.forecastCapNote(forRoom: nil, now: at(hours: 6)))
    }

    func testOldRecordWithoutComputedAtIsNeverLowerRisk() {
        let r = record(.lower, hours: 2, computedAt: nil)
        XCTAssertEqual(r.displayLevel(now: at(hours: 1)), .cantTell)
        XCTAssertEqual(r.displayLevel(now: at(hours: 30)), .cantTell)
        XCTAssertEqual(r.forecastCap(now: at(hours: 1)), .unknownAge)
        XCTAssertEqual(r.forecastCapNote(forRoom: nil, now: at(hours: 1)), "Older forecast: shown as Warning")
    }

    func testObservedHoursAndOtherLevelsAreNeverChanged() {
        // An observed hour (not a forecast) keeps Lower risk, even with no computedAt.
        XCTAssertEqual(record(.lower, hours: -2, forecast: false, computedAt: nil).displayLevel(now: at(hours: 30)), .lower)
        // High risk and Warning stay as they are; no note.
        let red = record(.higher, hours: 20, computedAt: nil)
        XCTAssertEqual(red.displayLevel(now: computed), .higher)
        XCTAssertNil(red.forecastCapNote(forRoom: nil, now: computed))
        let yellow = record(.cantTell, hours: 20, computedAt: computed)
        XCTAssertEqual(yellow.displayLevel(now: computed), .cantTell)
        XCTAssertNil(yellow.forecastCapNote(forRoom: nil, now: computed))
    }

    func testNoteWordsNeverSaySafe() {
        for cap in [PredictionRecord.ForecastCap.tooFarAhead, .tooOld, .unknownAge] {
            let text = PredictionRecord.forecastCapText(cap)
            XCTAssertFalse(text.lowercased().contains("safe"), text)
            XCTAssertTrue(text.contains("Warning"), text)
        }
    }

    func testComputedAtIsSavedAndOldFilesStillOpen() throws {
        // The app's own init stamps it (AppState passes nothing).
        let rooms = [RoomResult(id: UUID(), name: "Bedroom 1", isBedroom: true, peakPPM: 0.5,
                                level: .lower, reason: "test")]
        let p = Prediction(rooms: rooms, overall: .lower, headline: "test", nearestOpeningMeters: 10,
                           isPlaceholder: false, openingIntensity: [:], zone: [])
        let before = Date().addingTimeInterval(-1)
        let stamped = PredictionRecord(prediction: p, weather: Weather(windSpeed: 3, windFromDegrees: 270, outdoorTempC: 5),
                                       generatorType: .conventional, usingDemoHouse: false)
        XCTAssertNotNil(stamped.computedAt)
        XCTAssertGreaterThanOrEqual(stamped.computedAt ?? .distantPast, before)

        // A record saved before computedAt existed (no key in the file) reads back as nil.
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: enc.encode(stamped)) as? [String: Any])
        XCTAssertNotNil(object["computedAt"])
        object.removeValue(forKey: "computedAt")
        let old = try dec.decode(PredictionRecord.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(old.computedAt)
    }

    // MARK: - Chart: Warning is never on the ppm scale

    func testOnlyHighAndLowerRiskAreOnTheScale() {
        XCTAssertTrue(HistoryChartRules.isOnPPMScale(.higher))
        XCTAssertTrue(HistoryChartRules.isOnPPMScale(.lower))
        XCTAssertFalse(HistoryChartRules.isOnPPMScale(.cantTell))
        XCTAssertFalse(HistoryChartRules.isOnPPMScale(nil))
    }

    func testScaleTopIgnoresWarningNumbers() {
        let top = HistoryChartRules.scaleTop(ppms: [5, 40, 3, .nan], levels: [.lower, .cantTell, .higher, .higher])
        XCTAssertEqual(top, 5)
        XCTAssertEqual(HistoryChartRules.scaleTop(ppms: [70], levels: [.cantTell]), 0)
    }

    func testWarningIsDrawnInItsOwnRowBelowZero() {
        let row = HistoryChartRules.warningRow(yTop: 20)
        XCTAssertLessThan(row.bottom, row.low)
        XCTAssertLessThan(row.low, row.mid)
        XCTAssertLessThan(row.mid, row.high)
        XCTAssertLessThan(row.high, 0)
        // A Warning point is placed in the row whatever its ppm; High risk and Lower risk keep theirs.
        XCTAssertEqual(HistoryChartRules.plotY(ppm: 40, level: .cantTell, yTop: 20), row.mid)
        XCTAssertEqual(HistoryChartRules.plotY(ppm: 0, level: .cantTell, yTop: 20), row.mid)
        XCTAssertEqual(HistoryChartRules.plotY(ppm: 14, level: .higher, yTop: 20), 14)
        XCTAssertEqual(HistoryChartRules.plotY(ppm: 1, level: .lower, yTop: 20), 1)
    }

    func testLineBreaksAtWarningHoursAndLongGaps() {
        let dates = [0.0, 1, 2, 3, 4].map { at(hours: $0) }
        let segs = HistoryChartRules.lineSegments(dates: dates, onScale: [true, true, false, true, true],
                                                  maxGap: 3 * 3600)
        XCTAssertEqual(segs.count, 5)
        XCTAssertNil(segs[2])                                  // the Warning hour is not on the line
        XCTAssertEqual(segs[0], segs[1])
        XCTAssertEqual(segs[3], segs[4])
        XCTAssertNotEqual(segs[1], segs[3])                    // never joined across the Warning hour

        let gapped = HistoryChartRules.lineSegments(dates: [0.0, 1, 6].map { at(hours: $0) },
                                                    onScale: [true, true, true], maxGap: 3 * 3600)
        XCTAssertEqual(gapped[0], gapped[1])
        XCTAssertNotEqual(gapped[1], gapped[2])
    }

    // MARK: - Delete all

    func testRemoveAllDeletesRecordsAndFile() throws {
        let name = "test-history-\(UUID().uuidString).json"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name)
        defer { try? FileManager.default.removeItem(at: url) }

        let history = PredictionHistory(fileName: name)
        history.add(record(.higher, hours: 1, computedAt: computed))
        XCTAssertEqual(history.records.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        history.removeAll()
        XCTAssertTrue(history.records.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(PredictionHistory(fileName: name).records.isEmpty)
    }

    func testSavedRecordsReadBack() {
        let name = "test-history-\(UUID().uuidString).json"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name)
        defer { try? FileManager.default.removeItem(at: url) }

        let history = PredictionHistory(fileName: name)
        history.upsertHourly(contentsOf: [record(.lower, hours: 1, computedAt: computed),
                                          record(.higher, hours: 2, computedAt: computed)])
        let again = PredictionHistory(fileName: name)
        XCTAssertEqual(again.records.count, 2)
        XCTAssertNotNil(again.records.first?.computedAt)
    }

    // MARK: - Keep screen on while watching

    func testKeepScreenOnOnlyWhileActiveAndOn() {
        XCTAssertTrue(KeepScreenOn.shouldKeepAwake(enabled: true, phase: .active))
        XCTAssertFalse(KeepScreenOn.shouldKeepAwake(enabled: true, phase: .background))
        XCTAssertFalse(KeepScreenOn.shouldKeepAwake(enabled: true, phase: .inactive))
        XCTAssertFalse(KeepScreenOn.shouldKeepAwake(enabled: false, phase: .active))
        XCTAssertFalse(KeepScreenOn.caption.lowercased().contains("safe"))
    }
}

extension PredictionRecord {
    /// A copy saved at `metres` from the house outline (tests only).
    func atDistance(_ metres: Double) -> PredictionRecord {
        var r = self
        r.distanceToOutlineMeters = metres
        return r
    }
}
