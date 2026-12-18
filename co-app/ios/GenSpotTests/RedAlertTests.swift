import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// RedAlertTests.swift
//
// Checks the rules of the "High risk predicted" phone alert (Services/RedAlertNotifier.swift):
// which hourly records alert, that each spot + hour alerts once, and the alert's words.
// Set-up: add this file to the GenSpotTests target, press Cmd-U. No notification is sent by these tests.

final class RedAlertTests: XCTestCase {

    /// A fixed time 20 minutes into an hour, so "this hour" and "over" are clear.
    private let hour0 = PredictionHistory.clockHour(Date(timeIntervalSince1970: 1_800_000_000))
    private var now: Date { hour0.addingTimeInterval(20 * 60) }
    private let key = "spot-A"

    /// One hourly record for the hour starting `offset` hours after hour0.
    private func record(_ level: RiskLevel, hours offset: Int, forecast: Bool = true,
                        demo: Bool = false, placeholder: Bool = false,
                        source: PredictionRecord.RecordSource? = .hourly) -> PredictionRecord {
        PredictionRecord(id: UUID(), date: hour0.addingTimeInterval(Double(offset) * 3600),
                         overall: level.rawValue,
                         rooms: [.init(name: "Bedroom 1", isBedroom: true, peakPPM: 20, level: level.rawValue)],
                         nearestOpeningMeters: 3, windSpeed: 2, windFromDegrees: 180, outdoorTempC: 5,
                         generatorType: GeneratorType.conventional.rawValue,
                         usingDemoHouse: demo, isPlaceholder: placeholder,
                         source: source, isForecast: forecast,
                         ruleVersion: PredictionRecord.currentRule)
    }

    private func hoursToAlert(_ records: [PredictionRecord], alerted: Set<String> = []) -> [Date] {
        RedAlertNotifier.redHoursToAlert(records: records, now: now, alreadyAlerted: alerted, spotKey: key)
    }

    func testRedUpcomingHourAlerts() {
        XCTAssertEqual(hoursToAlert([record(.higher, hours: 3)]), [hour0.addingTimeInterval(3 * 3600)])
    }

    func testRedCurrentHourAlerts() {
        XCTAssertEqual(hoursToAlert([record(.higher, hours: 0, forecast: false)]), [hour0])
    }

    func testRedPastHourDoesNotAlert() {
        XCTAssertTrue(hoursToAlert([record(.higher, hours: -1, forecast: false),
                                    record(.higher, hours: -5, forecast: false)]).isEmpty)
    }

    func testRedHourBeyondForecastWindowDoesNotAlert() {
        XCTAssertTrue(hoursToAlert([record(.higher, hours: 40)]).isEmpty)
    }

    func testYellowAndGreenDoNotAlert() {
        XCTAssertTrue(hoursToAlert([record(.cantTell, hours: 1), record(.lower, hours: 2)]).isEmpty)
    }

    func testDemoAndPlaceholderRecordsDoNotAlert() {
        XCTAssertTrue(hoursToAlert([record(.higher, hours: 1, demo: true),
                                    record(.higher, hours: 2, placeholder: true)]).isEmpty)
    }

    func testTapRecordsDoNotAlert() {
        XCTAssertTrue(hoursToAlert([record(.higher, hours: 1, source: .tap)]).isEmpty)
    }

    func testSeveralRedHoursComeBackInOrder() {
        let hours = hoursToAlert([record(.higher, hours: 5), record(.cantTell, hours: 3),
                                  record(.higher, hours: 2), record(.higher, hours: 1),
                                  record(.higher, hours: 2)])       // the same hour twice counts once
        XCTAssertEqual(hours, [1, 2, 5].map { hour0.addingTimeInterval(Double($0) * 3600) })
    }

    func testDedupe() {
        let red = [record(.higher, hours: 1), record(.higher, hours: 2)]
        let sentFirst = RedAlertNotifier.dedupeKey(spotKey: key, hourStart: hour0.addingTimeInterval(3600))
        // Hour 1 already alerted: only hour 2 is new.
        XCTAssertEqual(hoursToAlert(red, alerted: [sentFirst]), [hour0.addingTimeInterval(2 * 3600)])
        // Both alerted: nothing.
        let sentSecond = RedAlertNotifier.dedupeKey(spotKey: key, hourStart: hour0.addingTimeInterval(2 * 3600))
        XCTAssertTrue(hoursToAlert(red, alerted: [sentFirst, sentSecond]).isEmpty)
        // The same hour at a different spot still alerts.
        XCTAssertEqual(RedAlertNotifier.redHoursToAlert(records: red, now: now, alreadyAlerted: [sentFirst, sentSecond],
                                                        spotKey: "spot-B").count, 2)
    }

    func testPruneForgetsOldHours() {
        let old = now.addingTimeInterval(-RedAlertNotifier.keepSentFor - 3600).timeIntervalSince1970
        let recent = now.addingTimeInterval(-3600).timeIntervalSince1970
        let kept = RedAlertNotifier.pruned(["old": old, "recent": recent], now: now)
        XCTAssertEqual(Set(kept.keys), ["recent"])
    }

    func testSpotKeyIgnoresSaveTimeButNotPosition() {
        let g = GeneratorPlacement(position: CGPoint(x: 1.5, y: 9), exhaustAngle: .pi / 2)
        let a = WatchedSpot(generator: g, generatorType: .conventional, yearBuilt: .after2000,
                            usingDemoHouse: false, house: nil, savedAt: Date(timeIntervalSince1970: 0))
        let b = WatchedSpot(generator: g, generatorType: .conventional, yearBuilt: .after2000,
                            usingDemoHouse: false, house: nil, savedAt: Date(timeIntervalSince1970: 99_999))
        let moved = WatchedSpot(generator: GeneratorPlacement(position: CGPoint(x: 4, y: 9), exhaustAngle: .pi / 2),
                                generatorType: .conventional, yearBuilt: .after2000,
                                usingDemoHouse: false, house: nil)
        XCTAssertEqual(RedAlertNotifier.spotKey(for: a), RedAlertNotifier.spotKey(for: b))
        XCTAssertNotEqual(RedAlertNotifier.spotKey(for: a), RedAlertNotifier.spotKey(for: moved))
    }

    func testAlertWordsNeverSaySafeAndSay911() {
        let texts = [
            RedAlertNotifier.title,
            RedAlertNotifier.body(firstRedHour: hour0, redHourCount: 1, now: now),
            RedAlertNotifier.body(firstRedHour: hour0.addingTimeInterval(3 * 3600), redHourCount: 1, now: now),
            RedAlertNotifier.body(firstRedHour: hour0.addingTimeInterval(3 * 3600), redHourCount: 4, now: now),
            RedAlertNotifier.limitsText,
        ]
        for text in texts {
            XCTAssertFalse(text.lowercased().contains("safe"), text)
        }
        for body in texts[1...3] {
            XCTAssertTrue(body.contains("911"), body)
            XCTAssertTrue(body.contains("CO alarm"), body)
        }
        XCTAssertTrue(RedAlertNotifier.limitsText.contains("not a CO alarm"))
    }

    // MARK: - Scheduled alerts (go off at the hour's start, even with Heme closed)

    private func hours(_ offsets: [Int]) -> [Date] {
        offsets.map { hour0.addingTimeInterval(Double($0) * 3600) }
    }

    func testSchedulesOnlyUpcomingRedForecastHoursWithin8Hours() {
        let records = [
            record(.higher, hours: 0),                        // this hour: the right-away alert's job
            record(.higher, hours: -1, forecast: false),      // over
            record(.higher, hours: 1),
            record(.cantTell, hours: 2),                      // Warning: never
            record(.lower, hours: 3),                         // Lower risk: never
            record(.higher, hours: 4, demo: true),            // demo house: never
            record(.higher, hours: 5, placeholder: true),     // placeholder: never
            record(.higher, hours: 6, source: .tap),          // not an hourly record
            record(.higher, hours: 7, forecast: false),       // not a forecast hour
            record(.higher, hours: 8),                        // starts 7 h 40 min from now: in
            record(.higher, hours: 9),                        // starts 8 h 40 min from now: out
            record(.higher, hours: 20),                       // far out
            record(.higher, hours: 1),                        // the same hour twice counts once
        ]
        XCTAssertEqual(RedAlertNotifier.hoursToSchedule(records: records, now: now), hours([1, 8]))
    }

    func testNothingToScheduleWithoutRed() {
        XCTAssertTrue(RedAlertNotifier.hoursToSchedule(records: [record(.cantTell, hours: 1),
                                                                 record(.lower, hours: 2)], now: now).isEmpty)
    }

    func testScheduledIDRoundTrip() {
        let spot = "120,-340,1571|conventional|medium|after2000|0|5"
        let id = RedAlertNotifier.scheduledID(spotKey: spot, hourStart: hour0.addingTimeInterval(3 * 3600))
        XCTAssertTrue(id.hasPrefix(RedAlertNotifier.scheduledPrefix))
        let parsed = RedAlertNotifier.parseScheduledID(id)
        XCTAssertEqual(parsed?.spotKey, spot)
        XCTAssertEqual(parsed?.hourStart, hour0.addingTimeInterval(3 * 3600))
        // The right-away alert's id and other apps' ids are not scheduled alerts.
        XCTAssertNil(RedAlertNotifier.parseScheduledID(RedAlertNotifier.idPrefix + "\(spot)@123"))
        XCTAssertNil(RedAlertNotifier.parseScheduledID("something.else"))
    }

    func testStaleScheduledAlertsAreRemoved() {
        let id = { (spot: String, h: Int) in
            RedAlertNotifier.scheduledID(spotKey: spot, hourStart: self.hour0.addingTimeInterval(Double(h) * 3600))
        }
        let stillRed = id(key, 1)
        let nowYellow = id(key, 2)
        let nowGreen = id(key, 3)
        let notCheckedAgain = id(key, 4)
        let otherSpot = id("spot-B", 1)
        let immediate = RedAlertNotifier.idPrefix + RedAlertNotifier.dedupeKey(spotKey: key, hourStart: hour0)
        let pending = [stillRed, nowYellow, nowGreen, notCheckedAgain, otherSpot, immediate, "other.app"]
        let fresh = [record(.higher, hours: 1), record(.cantTell, hours: 2), record(.lower, hours: 3)]
        let stale = RedAlertNotifier.staleScheduledIDs(pending: pending, fresh: fresh, spotKey: key, now: now)
        XCTAssertEqual(Set(stale), [nowYellow, nowGreen, otherSpot])
    }

    func testAllScheduledAlertsGoWhenTheSpotChangesOrIsCleared() {
        let mine = RedAlertNotifier.scheduledID(spotKey: key, hourStart: hour0.addingTimeInterval(3600))
        let old = RedAlertNotifier.scheduledID(spotKey: "spot-B", hourStart: hour0.addingTimeInterval(3600))
        let immediate = RedAlertNotifier.idPrefix + RedAlertNotifier.dedupeKey(spotKey: key, hourStart: hour0)
        let pending = [mine, old, immediate]
        XCTAssertEqual(RedAlertNotifier.scheduledIDs(in: pending, notFor: key), [old])
        XCTAssertEqual(Set(RedAlertNotifier.scheduledIDs(in: pending, notFor: nil)), [mine, old])
    }

    func testScheduledAlertWords() {
        let body = RedAlertNotifier.scheduledBody(hourStart: hour0.addingTimeInterval(3 * 3600))
        for text in [RedAlertNotifier.scheduledTitle, body] {
            XCTAssertFalse(text.lowercased().contains("safe"), text)
        }
        XCTAssertTrue(body.hasPrefix("Earlier forecast"), body)
        XCTAssertTrue(body.contains("911"), body)
        XCTAssertTrue(body.contains("CO alarm"), body)
        XCTAssertEqual(RedAlertNotifier.scheduledTitle, "High risk forecast")
        // The limits text tells the truth: checks only while open, scheduled alerts from the last check.
        XCTAssertTrue(RedAlertNotifier.limitsText.contains("only while Heme is open"))
        XCTAssertTrue(RedAlertNotifier.limitsText.contains("8 hours"))
        XCTAssertTrue(RedAlertNotifier.limitsText.contains("earlier forecast"))
    }
}
