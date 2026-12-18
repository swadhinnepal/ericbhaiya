import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// Coverage2Tests.swift
//
// Pure-logic tests for PredictionHistory / PredictionRecord (capping, ordering, re-reading old
// records), SafetyRules constants and sentences, the generator catalog and sizing rules, the
// input enums, NorthSafety and ScanMerge. No network. The only file touched is a throwaway
// history file with a random name, deleted at the end of each test.

// MARK: - PredictionHistory and PredictionRecord

final class Coverage2HistoryTests: XCTestCase {

    private let hour0 = PredictionHistory.clockHour(Date(timeIntervalSince1970: 1_800_000_000))
    private func at(hours h: Double) -> Date { hour0.addingTimeInterval(h * 3600) }

    private func record(hours: Double, level: RiskLevel = .cantTell, rooms: [String] = ["Bedroom 1"],
                        hourly: Bool = false, forecast: Bool? = nil, ppm: Double = 2,
                        ruleVersion: Int? = PredictionRecord.currentRule,
                        computedAt: Date? = nil, distance: Double? = 10,
                        placeholder: Bool = false, demo: Bool = false) -> PredictionRecord {
        var r = PredictionRecord(id: UUID(), date: at(hours: hours),
                                 overall: level.rawValue,
                                 rooms: rooms.map { .init(name: $0, isBedroom: true, peakPPM: ppm, level: level.rawValue) },
                                 nearestOpeningMeters: 10, windSpeed: 3, windFromDegrees: 180, outdoorTempC: 5,
                                 generatorType: GeneratorType.conventional.rawValue,
                                 usingDemoHouse: demo, isPlaceholder: placeholder,
                                 source: hourly ? .hourly : .tap, isForecast: forecast,
                                 ruleVersion: ruleVersion, computedAt: computedAt)
        r.distanceToOutlineMeters = distance
        return r
    }

    private func withHistory(_ body: (PredictionHistory, String) throws -> Void) rethrows {
        let name = "test-coverage-history-\(UUID().uuidString).json"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(PredictionHistory(fileName: name), name)
    }

    // MARK: store

    func testStoreIsCappedAtMaxRecordsKeepingTheNewest() {
        withHistory { history, name in
            let count = PredictionHistory.maxRecords + 3
            let many = (0..<count).map { record(hours: Double($0), hourly: true, forecast: false) }
            history.upsertHourly(contentsOf: many)
            XCTAssertEqual(history.records.count, PredictionHistory.maxRecords)
            XCTAssertEqual(history.records.first?.date, at(hours: 3))
            XCTAssertEqual(history.records.last?.date, at(hours: Double(count - 1)))
            // And it was saved that way.
            XCTAssertEqual(PredictionHistory(fileName: name).records.count, PredictionHistory.maxRecords)
        }
    }

    func testDoubleTapWithTheSameAnswerMakesOnePoint() {
        withHistory { history, _ in
            history.add(record(hours: 0))
            var again = record(hours: 0)
            again.date = at(hours: 0).addingTimeInterval(5)
            history.add(again)
            XCTAssertEqual(history.records.count, 1)
            XCTAssertEqual(history.records[0].id, again.id)
        }
    }

    func testTapsFarApartOrWithDifferentAnswersAreKept() {
        withHistory { history, _ in
            history.add(record(hours: 0))
            var later = record(hours: 0)
            later.date = at(hours: 0).addingTimeInterval(21)
            history.add(later)
            XCTAssertEqual(history.records.count, 2)
            var other = record(hours: 0, rooms: ["Kitchen"])
            other.date = later.date.addingTimeInterval(1)
            history.add(other)
            XCTAssertEqual(history.records.count, 3)
        }
    }

    func testHourlyRecordsNeverMergeWithTaps() {
        withHistory { history, _ in
            history.add(record(hours: 0))
            var hourly = record(hours: 0, hourly: true, forecast: false)
            hourly.date = at(hours: 0).addingTimeInterval(2)
            history.add(hourly)
            XCTAssertEqual(history.records.count, 2)
        }
    }

    func testRecordsStayOldestFirstWhateverTheAddOrder() {
        withHistory { history, _ in
            history.add(record(hours: 5))
            history.add(record(hours: 1, rooms: ["A"]))
            history.add(record(hours: 3, rooms: ["B"]))
            XCTAssertEqual(history.records.map(\.date), [at(hours: 1), at(hours: 3), at(hours: 5)])
        }
    }

    func testUpsertHourlyReplacesTheSameClockHourAndMarksItHourly() {
        withHistory { history, _ in
            let tap = record(hours: 2.1)
            history.add(tap)
            var first = record(hours: 2.2, level: .cantTell)
            first.source = .tap
            history.upsertHourly(first)
            XCTAssertEqual(history.records.count, 2)
            XCTAssertTrue(history.records.contains(where: { $0.id == first.id && $0.isHourly }))
            let replacement = record(hours: 2.8, level: .higher, hourly: true, forecast: false)
            history.upsertHourly(replacement)
            let hourly = history.records.filter(\.isHourly)
            XCTAssertEqual(hourly.count, 1)
            XCTAssertEqual(hourly[0].id, replacement.id)
            // The tap in the same hour stays.
            XCTAssertTrue(history.records.contains(where: { $0.id == tap.id }))
        }
    }

    func testUpsertOfTwoRecordsForOneHourKeepsTheLaterOne() {
        withHistory { history, _ in
            let a = record(hours: 4.1, hourly: true, forecast: true)
            let b = record(hours: 4.6, hourly: true, forecast: true)
            history.upsertHourly(contentsOf: [a, b])
            XCTAssertEqual(history.records.count, 1)
            XCTAssertEqual(history.records[0].id, b.id)
            history.upsertHourly(contentsOf: [])
            XCTAssertEqual(history.records.count, 1)
        }
    }

    func testRemoveHourlyForecastsKeepsObservedPastAndTapRecords() {
        withHistory { history, _ in
            let now = Date()
            func rec(_ secondsFromNow: TimeInterval, hourly: Bool, forecast: Bool) -> PredictionRecord {
                var r = record(hours: 0, hourly: hourly, forecast: forecast)
                r.date = now.addingTimeInterval(secondsFromNow)
                return r
            }
            let future = rec(2 * 3600, hourly: true, forecast: true)
            let pastForecast = rec(-5 * 3600, hourly: true, forecast: true)
            let observed = rec(-3 * 3600, hourly: true, forecast: false)
            let tap = rec(-1 * 3600, hourly: false, forecast: false)
            history.add(future)
            history.add(pastForecast)
            history.add(observed)
            history.add(tap)
            history.removeHourlyForecasts()
            let ids = Set(history.records.map(\.id))
            XCTAssertFalse(ids.contains(future.id))
            XCTAssertTrue(ids.contains(pastForecast.id))
            XCTAssertTrue(ids.contains(observed.id))
            XCTAssertTrue(ids.contains(tap.id))
        }
    }

    func testClearEmptiesTheHistoryAndTheFile() {
        withHistory { history, name in
            history.add(record(hours: 0))
            history.clear()
            XCTAssertTrue(history.records.isEmpty)
            XCTAssertTrue(PredictionHistory(fileName: name).records.isEmpty)
        }
    }

    func testRoomNamesNewestFirstEachOnce() {
        withHistory { history, _ in
            history.add(record(hours: 1, rooms: ["X", "Y"]))
            history.add(record(hours: 2, rooms: ["Z", "X"]))
            XCTAssertEqual(history.roomNames, ["Z", "X", "Y"])
        }
    }

    func testPredictionsInARangeIncludeStartAndExcludeEnd() {
        withHistory { history, _ in
            history.add(record(hours: 1, rooms: ["A"]))
            history.add(record(hours: 2, rooms: ["B"]))
            history.add(record(hours: 3, rooms: ["C"]))
            let got = history.predictions(from: at(hours: 1), to: at(hours: 3))
            XCTAssertEqual(got.map(\.date), [at(hours: 1), at(hours: 2)])
            XCTAssertTrue(history.predictions(from: at(hours: 9), to: at(hours: 10)).isEmpty)
        }
    }

    func testClockHourRoundsDownToTheTopOfTheHour() {
        let d = at(hours: 7).addingTimeInterval(41 * 60 + 12)
        XCTAssertEqual(PredictionHistory.clockHour(d), at(hours: 7))
        XCTAssertEqual(PredictionHistory.clockHour(at(hours: 7)), at(hours: 7))
    }

    // MARK: re-reading old records

    func testThreeLevelRereadOfOldRecords() {
        let red = SafetyRules.redLinePPM
        XCTAssertEqual(PredictionRecord.threeLevel(stored: .lower, ppm: 500, tooClose: true), .lower)
        XCTAssertEqual(PredictionRecord.threeLevel(stored: .cantTell, ppm: red, tooClose: false), .higher)
        XCTAssertEqual(PredictionRecord.threeLevel(stored: .cantTell, ppm: red - 0.01, tooClose: false), .cantTell)
        XCTAssertEqual(PredictionRecord.threeLevel(stored: .higher, ppm: 1, tooClose: true), .higher)
        XCTAssertEqual(PredictionRecord.threeLevel(stored: .higher, ppm: 1, tooClose: false), .cantTell)
        XCTAssertEqual(PredictionRecord.threeLevel(stored: .higher, ppm: .nan, tooClose: false), .cantTell)
    }

    func testRecordWithNoRuleVersionIsReadByTodaysLevels() {
        // Saved when 5 ppm could be "Higher": now it is read by ppm, so 5 ppm is High risk (>= 3).
        let old = record(hours: 0, level: .higher, ppm: 5, ruleVersion: nil)
        XCTAssertEqual(old.displayLevel(now: at(hours: 1)), .higher)
        // 1 ppm and not close: Warning.
        let mild = record(hours: 0, level: .higher, ppm: 1, ruleVersion: nil)
        XCTAssertEqual(mild.displayLevel(now: at(hours: 1)), .cantTell)
        // Under 3 ft from an opening: stays High risk.
        var close = record(hours: 0, level: .higher, ppm: 1, ruleVersion: nil)
        close.nearestOpeningMeters = 0.5
        XCTAssertEqual(close.displayLevel(now: at(hours: 1)), .higher)
    }

    func testLowerRiskIsCappedForPlaceholderDemoOldRuleAndShortDistance() {
        let now = at(hours: 1)
        XCTAssertEqual(record(hours: 0, level: .lower).displayLevel(now: now), .lower)
        XCTAssertEqual(record(hours: 0, level: .lower, placeholder: true).displayLevel(now: now), .cantTell)
        XCTAssertEqual(record(hours: 0, level: .lower, demo: true).displayLevel(now: now), .cantTell)
        XCTAssertEqual(record(hours: 0, level: .lower, ruleVersion: 3).displayLevel(now: now), .cantTell)
        XCTAssertEqual(record(hours: 0, level: .lower, distance: SafetyRules.greenMinMeters - 0.01).displayLevel(now: now), .cantTell)
        XCTAssertEqual(record(hours: 0, level: .lower, distance: SafetyRules.greenMinMeters).displayLevel(now: now), .lower)
        XCTAssertEqual(record(hours: 0, level: .lower, distance: nil).displayLevel(now: now), .cantTell)
        XCTAssertEqual(record(hours: 0, level: .lower, distance: .nan).displayLevel(now: now), .cantTell)
        // High risk and Warning never change.
        XCTAssertEqual(record(hours: 0, level: .higher, placeholder: true).displayLevel(now: now), .higher)
        XCTAssertEqual(record(hours: 0, level: .cantTell, demo: true).displayLevel(now: now), .cantTell)
    }

    func testARSpotNeedsTheLongerGreenFloor() {
        var r = record(hours: 0, level: .lower, distance: SafetyRules.greenMinMeters + 0.5)
        XCTAssertEqual(r.displayLevel(now: at(hours: 1)), .lower)
        r.positionUncertaintyMeters = SafetyRules.arDriftMeters
        XCTAssertEqual(r.displayLevel(now: at(hours: 1)), .cantTell)
        r.distanceToOutlineMeters = SafetyRules.greenMinMeters + SafetyRules.arDriftMeters
        XCTAssertEqual(r.displayLevel(now: at(hours: 1)), .lower)
    }

    func testUnknownStoredLevelHasNoAnswer() {
        var r = record(hours: 0)
        r.overall = "something else"
        XCTAssertNil(r.displayLevel(now: at(hours: 1)))
        XCTAssertNil(r.level(forRoom: "Nowhere", now: at(hours: 1)))
        XCTAssertNil(r.level(forRoom: "Bedroom 1x", now: at(hours: 1)))
    }

    // MARK: forecast cap boundaries

    func testForecastCapBoundaries() {
        let computed = at(hours: 0).addingTimeInterval(600)
        // Exactly 8 h ahead is still fine; past that it is too far.
        var eight = record(hours: 0, hourly: true, forecast: true, computedAt: at(hours: 0))
        eight.date = at(hours: 8)
        XCTAssertNil(eight.forecastCap(now: at(hours: 2.5)))
        var nine = eight
        // Computed 0:00 and the hour starts at 9:00: too far ahead.
        nine.date = at(hours: 9)
        XCTAssertEqual(nine.forecastCap(now: at(hours: 2.5)), .tooFarAhead)
        // Age: more than 3 h old and the hour isn't over: too old.
        var near = record(hours: 4, hourly: true, forecast: true, computedAt: computed)
        XCTAssertNil(near.forecastCap(now: computed.addingTimeInterval(3 * 3600)))
        XCTAssertEqual(near.forecastCap(now: computed.addingTimeInterval(3 * 3600 + 1)), .tooOld)
        // An hour that is over is not "too old".
        XCTAssertNil(near.forecastCap(now: at(hours: 5.5)))
        // No computedAt: unknown age. Not a forecast hour: no cap at all.
        near.computedAt = nil
        XCTAssertEqual(near.forecastCap(now: at(hours: 4.5)), .unknownAge)
        near.isForecast = false
        XCTAssertNil(near.forecastCap(now: at(hours: 4.5)))
    }

    func testForecastCapNoteOnlyWhenTheCapChangedTheAnswer() {
        let computed = at(hours: 0).addingTimeInterval(600)
        let green = record(hours: 4, level: .lower, hourly: true, forecast: true, computedAt: computed)
        let late = computed.addingTimeInterval(4 * 3600)
        XCTAssertEqual(green.forecastCapNote(forRoom: nil, now: late), "Older forecast: shown as Warning")
        XCTAssertEqual(green.displayLevel(now: late), .cantTell)
        XCTAssertNil(green.forecastCapNote(forRoom: nil, now: computed.addingTimeInterval(60)))
        let red = record(hours: 4, level: .higher, hourly: true, forecast: true, computedAt: computed)
        XCTAssertNil(red.forecastCapNote(forRoom: nil, now: late))
        XCTAssertEqual(red.displayLevel(now: late), .higher)
    }

    func testForecastCapWords() {
        XCTAssertEqual(PredictionRecord.forecastCapText(.tooFarAhead), "Forecast over 8 hours ahead: shown as Warning")
        XCTAssertEqual(PredictionRecord.forecastCapText(.tooOld), "Older forecast: shown as Warning")
        XCTAssertEqual(PredictionRecord.forecastCapText(.unknownAge), PredictionRecord.forecastCapText(.tooOld))
        for cap in [PredictionRecord.ForecastCap.tooFarAhead, .tooOld, .unknownAge] {
            XCTAssertFalse(PredictionRecord.forecastCapText(cap).lowercased().contains("safe"))
        }
        XCTAssertEqual(PredictionRecord.forecastLowerMaxLead, 8 * 3600)
        XCTAssertEqual(PredictionRecord.forecastLowerMaxAge, 3 * 3600)
    }

    // MARK: words

    func testGeneratorLabelByRuleVersion() {
        func label(_ type: GeneratorType, rule: Int?) -> String {
            var r = record(hours: 0, ruleVersion: rule)
            r.generatorType = type.rawValue
            return r.generatorLabel
        }
        XCTAssertEqual(label(.lowCO, rule: nil), "CO-reducing (UL 2201 or PGMA G300)")
        XCTAssertEqual(label(.lowCO, rule: 2), "CO-reducing (UL 2201 or PGMA G300)")
        XCTAssertEqual(label(.lowCO, rule: 3), "CO-reducing (previous setting, unverified)")
        XCTAssertEqual(label(.lowCO, rule: 4), GeneratorType.lowCO.label)
        XCTAssertEqual(label(.conventional, rule: nil), "Conventional")
        var odd = record(hours: 0)
        odd.generatorType = "Mystery"
        XCTAssertEqual(odd.generatorLabel, "Mystery")
    }

    func testGeneratorSizeLabelOfOldRecordsIsNotSure() {
        var r = record(hours: 0)
        XCTAssertEqual(r.generatorSizeLabel, "Not sure")
        r.generatorSize = GeneratorSize.large.rawValue
        XCTAssertEqual(r.generatorSizeLabel, GeneratorSize.large.label)
    }

    func testWorstPPMAndWorstRoomAndPeak() {
        var r = record(hours: 0, rooms: [])
        XCTAssertEqual(r.worstPPM, 0)
        XCTAssertNil(r.worstRoom)
        XCTAssertNil(r.peak(forRoom: nil))
        r.rooms = [
            .init(name: "A", isBedroom: true, peakPPM: 2, level: RiskLevel.cantTell.rawValue),
            .init(name: "B", isBedroom: false, peakPPM: 9, level: RiskLevel.higher.rawValue),
            .init(name: "C", isBedroom: true, peakPPM: 4, level: RiskLevel.cantTell.rawValue),
        ]
        XCTAssertEqual(r.worstPPM, 9)
        XCTAssertEqual(r.worstRoom?.name, "B")
        XCTAssertEqual(r.peak(forRoom: nil), 9)
        XCTAssertEqual(r.peak(forRoom: "C"), 4)
        XCTAssertNil(r.peak(forRoom: "D"))
        XCTAssertEqual(r.rooms[1].riskLevel, .higher)
        XCTAssertNil(PredictionRecord.RoomPeak(name: "x", isBedroom: false, peakPPM: 0, level: "nope").riskLevel)
    }

    func testFeetText() {
        XCTAssertEqual(PredictionRecord.feetText(0), "0")
        XCTAssertEqual(PredictionRecord.feetText(6.096), "20")
        XCTAssertEqual(PredictionRecord.feetText(1), "3")
        XCTAssertEqual(PredictionRecord.feetText(-1), "—")
        XCTAssertEqual(PredictionRecord.feetText(.nan), "—")
        XCTAssertEqual(PredictionRecord.feetText(.infinity), "—")
        XCTAssertEqual(PredictionRecord.feetText(1e12), "99999")
    }

    func testWindTextWithAndWithoutDirection() {
        var r = record(hours: 0)
        r.windSpeed = 2
        r.windFromDegrees = 225
        XCTAssertEqual(r.windText, "wind 2.0 m/s from SW")
        r.windDirectionMissing = true
        XCTAssertTrue(r.isWindDirectionMissing)
        XCTAssertEqual(r.windText, "wind 2.0 m/s, no direction")
        r.windSpeed = .nan
        XCTAssertEqual(r.windText, "wind — m/s, no direction")
        r.windDirectionMissing = nil
        XCTAssertFalse(r.isWindDirectionMissing)
    }

    func testDistanceCaptionAndSentenceChooseTheRightWords() {
        var r = record(hours: 0, distance: 6.096)
        XCTAssertEqual(r.distanceCaption, "20 ft from the house")
        XCTAssertEqual(r.distanceSentence, "Generator 20 feet from the house")
        r.distanceToOutlineMeters = nil
        r.nearestOpeningMeters = 3.048
        XCTAssertEqual(r.distanceCaption, "10 ft to nearest opening")
        XCTAssertEqual(r.distanceSentence, "Generator 10 feet from the nearest opening")
        r.nearestOpeningMeters = HouseModel.noOpeningDistance
        XCTAssertEqual(r.distanceCaption, "no opening marked")
        XCTAssertEqual(r.distanceSentence, "No opening marked as leading outside")
    }

    func testRecordsFromBeforeNewFieldsStillDecode() throws {
        let json = """
        [{"id":"7C2C0C5E-0D56-4E5B-9E55-0B7B0B2B8B11","date":"2026-12-01T10:00:00Z",
          "overall":"Higher risk","rooms":[{"name":"Den","isBedroom":false,"peakPPM":12,"level":"Higher risk"}],
          "nearestOpeningMeters":2,"windSpeed":1.5,"windFromDegrees":90,"outdoorTempC":3,
          "generatorType":"Conventional","usingDemoHouse":false,"isPlaceholder":false}]
        """
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let records = try dec.decode([PredictionRecord].self, from: Data(json.utf8))
        let r = try XCTUnwrap(records.first)
        XCTAssertFalse(r.isHourly)
        XCTAssertFalse(r.isForecastHour)
        XCTAssertNil(r.ruleVersion)
        XCTAssertEqual(r.generatorSizeLabel, "Not sure")
        XCTAssertEqual(r.displayLevel(now: Date()), .higher)
    }
}

// MARK: - SafetyRules

final class Coverage2SafetyRulesTests: XCTestCase {

    func testTheLinesNeverMove() {
        XCTAssertEqual(SafetyRules.cpscFloorMeters, 6.1)
        XCTAssertEqual(SafetyRules.greenMinMeters, 6.4, accuracy: 1e-12)
        XCTAssertEqual(SafetyRules.minDistanceMeters, 0.9144)
        XCTAssertEqual(SafetyRules.highRiskPPM, 9)
        XCTAssertEqual(SafetyRules.lowerPPM, 9)
        XCTAssertEqual(SafetyRules.redLinePPM, 3, accuracy: 1e-12)
        XCTAssertEqual(SafetyRules.higherPPM, 70)
        XCTAssertEqual(SafetyRules.maxWind, 10)
        XCTAssertEqual(SafetyRules.arDriftMeters, 1)
    }

    func testGreenFloorOnlyGrowsWithUncertainty() {
        XCTAssertEqual(SafetyRules.greenFloorMeters(positionUncertainty: 0), SafetyRules.greenMinMeters)
        XCTAssertEqual(SafetyRules.greenFloorMeters(positionUncertainty: 1), 7.4, accuracy: 1e-12)
        XCTAssertEqual(SafetyRules.greenFloorMeters(positionUncertainty: -5), SafetyRules.greenMinMeters)
        XCTAssertEqual(SafetyRules.greenFloorMeters(positionUncertainty: .nan), .infinity)
        XCTAssertEqual(SafetyRules.greenFloorMeters(positionUncertainty: .infinity), .infinity)
    }

    func testAdviceFlipsAtTwentyFeet() {
        XCTAssertEqual(SafetyRules.adviceForWarning(distanceToOutline: 6.1), SafetyRules.warningAdvice)
        XCTAssertEqual(SafetyRules.adviceForWarning(distanceToOutline: 6.0999), SafetyRules.warningAdviceUnder20ft)
        XCTAssertEqual(SafetyRules.adviceForWarning(distanceToOutline: .nan), SafetyRules.warningAdviceUnder20ft)
        // Not a real number: the firmer advice.
        XCTAssertEqual(SafetyRules.adviceForWarning(distanceToOutline: .infinity), SafetyRules.warningAdviceUnder20ft)
        XCTAssertEqual(SafetyRules.adviceForWarning(distanceToOutline: -1), SafetyRules.warningAdviceUnder20ft)
    }

    func testWarningHeadlinesStartWithTheLeadAndEndWithAdvice() {
        for d in [2.0, 10.0] {
            let n = SafetyRules.noOutsideOpeningHeadline(distanceToOutline: d)
            XCTAssertTrue(n.hasPrefix(SafetyRules.warningLead))
            XCTAssertTrue(n.contains("No window, door or vent is marked as leading outside"))
            for h in [SafetyRules.needsForecastHeadline(distanceToOutline: d),
                      SafetyRules.demoHouseHeadline(distanceToOutline: d)] {
                XCTAssertTrue(h.hasPrefix(SafetyRules.warningLead))
                XCTAssertTrue(h.hasSuffix(SafetyRules.adviceForWarning(distanceToOutline: d)))
            }
        }
        XCTAssertTrue(SafetyRules.noOutsideOpeningHeadline(distanceToOutline: 2).hasSuffix(SafetyRules.warningAdviceUnder20ft))
        XCTAssertFalse(SafetyRules.noOutsideOpeningHeadline(distanceToOutline: 10).contains(SafetyRules.warningAdvice))
    }

    func testPlaceholderLevelRule() {
        let w = Weather(windSpeed: 2, windFromDegrees: 0, outdoorTempC: 5)
        XCTAssertEqual(SafetyRules.level(forPPM: 0, distanceToOutline: 0.5, weather: w), .higher)
        XCTAssertEqual(SafetyRules.level(forPPM: 0, distanceToOutline: .nan, weather: w), .higher)
        XCTAssertEqual(SafetyRules.level(forPPM: 3, distanceToOutline: 20, weather: w), .higher)
        XCTAssertEqual(SafetyRules.level(forPPM: 2.99, distanceToOutline: 20, weather: w), .cantTell)
        XCTAssertEqual(SafetyRules.level(forPPM: .nan, distanceToOutline: 20, weather: w), .cantTell)
        // The placeholder never says Lower risk.
        for ppm in [0.0, 0.1, 1] {
            XCTAssertNotEqual(SafetyRules.level(forPPM: ppm, distanceToOutline: 100, weather: w), .lower)
        }
    }

    func testPPMWordsAndDisplayPPM() {
        XCTAssertEqual(SafetyRules.ppmWords(0.4), "under 1")
        XCTAssertEqual(SafetyRules.ppmWords(.nan), "unknown")   // never reassuring
        XCTAssertEqual(SafetyRules.ppmWords(-3), "under 1")
        XCTAssertEqual(SafetyRules.ppmWords(5.9), "about 5")
        XCTAssertEqual(SafetyRules.ppmWords(.infinity), "about 1000000")
        XCTAssertTrue(SafetyRules.displayPPM(.nan).isNaN)   // stays unknown
        XCTAssertEqual(SafetyRules.displayPPM(-1), 0)
        XCTAssertEqual(SafetyRules.displayPPM(2e9), 1_000_000)
        XCTAssertEqual(SafetyRules.displayPPM(12.5), 12.5)
    }

    func testNumbersAreNeverShownOnWarning() {
        XCTAssertFalse(SafetyRules.showsPPM(nil))
        XCTAssertFalse(SafetyRules.showsPPM(.cantTell))
        XCTAssertTrue(SafetyRules.showsPPM(.higher))
        XCTAssertTrue(SafetyRules.showsPPM(.lower))
        XCTAssertTrue(SafetyRules.showsRoomPPM(room: .higher, overall: .higher))
        XCTAssertFalse(SafetyRules.showsRoomPPM(room: .higher, overall: .cantTell))
        XCTAssertFalse(SafetyRules.showsRoomPPM(room: .cantTell, overall: .higher))
        XCTAssertFalse(SafetyRules.showsRoomPPM(room: .cantTell, overall: .cantTell))
    }

    func testHighRiskHeadlineByWhetherNineWasReached() {
        let over = SafetyRules.highRiskEstimateHeadline(room: "Den", ppm: 12)
        XCTAssertTrue(over.hasPrefix("High risk: Den could reach about 12 ppm, over "))
        let early = SafetyRules.highRiskEstimateHeadline(room: "Den", ppm: 4)
        XCTAssertTrue(early.contains("predicted at about 4 ppm"))
        XCTAssertTrue(early.contains("turns red at 3 ppm"))
        XCTAssertFalse(early.contains("over Heme"))
        // Exactly 9 counts as reached.
        XCTAssertTrue(SafetyRules.highRiskEstimateHeadline(room: "Den", ppm: 9).contains("could reach"))
    }

    func testLowerHeadlineNamesTheNumberOfHours() {
        XCTAssertEqual(SafetyRules.lowerHeadlineFor(forecastHours: 8), SafetyRules.lowerHeadline)
        XCTAssertTrue(SafetyRules.lowerHeadlineFor(forecastHours: 1).contains("the next forecast hour,"))
        XCTAssertTrue(SafetyRules.lowerHeadlineFor(forecastHours: 5).contains("the next 5 forecast hours"))
        XCTAssertTrue(SafetyRules.lowerHeadlineFor(forecastHours: -2).contains("the next 0 forecast hours"))
        for n in [0, 1, 5, 8, 9] {
            let h = SafetyRules.lowerHeadlineFor(forecastHours: n)
            XCTAssertTrue(h.contains("Dangerous CO is still possible"))
            XCTAssertTrue(h.contains("working CO alarms"))
        }
    }

    func testOpeningsAssumptionLine() {
        XCTAssertEqual(SafetyRules.openingsAssumptionLine(openCount: nil), SafetyRules.openingsAssumption)
        XCTAssertEqual(SafetyRules.openingsAssumptionLine(openCount: -1), SafetyRules.openingsAssumption)
        XCTAssertTrue(SafetyRules.openingsAssumptionLine(openCount: 0).contains("(none open)"))
        XCTAssertTrue(SafetyRules.openingsAssumptionLine(openCount: 3).contains("(3 open)"))
    }

    func testNoGreenTextUsesTheHouseReasonWhenThereIsOne() {
        XCTAssertEqual(SafetyRules.noGreenText(houseBlock: nil), SafetyRules.noLowerSpot)
        XCTAssertEqual(SafetyRules.noGreenText(houseBlock: "   \n"), SafetyRules.noLowerSpot)
        XCTAssertEqual(SafetyRules.noGreenText(houseBlock: " Answer the basement question. "),
                       "Answer the basement question. Keep working CO alarms on.")
    }

    func testStaleResults() {
        XCTAssertFalse(SafetyRules.resultIsStale(startedGeneration: 3, currentGeneration: 3))
        XCTAssertTrue(SafetyRules.resultIsStale(startedGeneration: 3, currentGeneration: 4))
    }

    func testZoneStepNeverMakesMoreThanTheMaxGrid() {
        XCTAssertEqual(SafetyRules.zoneStep(for: CGRect(x: 0, y: 0, width: 10, height: 10), wanted: 1), 1)
        let big = SafetyRules.zoneStep(for: CGRect(x: 0, y: 0, width: 1000, height: 1000), wanted: 1)
        XCTAssertGreaterThan(big, 1)
        XCTAssertLessThanOrEqual((1000 / Double(big)) * (1000 / Double(big)), SafetyRules.maxZoneCells + 1e-6)
        XCTAssertEqual(SafetyRules.zoneStep(for: CGRect(x: 0, y: 0, width: 0, height: 10), wanted: 1), 0)
        XCTAssertEqual(SafetyRules.zoneStep(for: CGRect(x: 0, y: 0, width: 10, height: 10), wanted: 0), 0)
        XCTAssertEqual(SafetyRules.zoneStep(for: CGRect(x: 0, y: 0, width: 10, height: 10), wanted: -1), 0)
        XCTAssertEqual(SafetyRules.zoneStep(for: CGRect(x: 0, y: 0, width: CGFloat.nan, height: 10), wanted: 1), 0)
    }

    func testSharedSentencesNeverSaySafeAndKeepTheAlarmAdvice() {
        let sentences: [String] = [
            SafetyRules.alarmReminder, SafetyRules.lowerRiskNote, SafetyRules.noLowerSpot,
            SafetyRules.noLowerSpotStep, SafetyRules.modelUnavailable, SafetyRules.lowerHeadline,
            SafetyRules.openingsAssumption, SafetyRules.needsForecastReason, SafetyRules.demoHouseReason,
            SafetyRules.confirmOpeningsReason, SafetyRules.warningLead, SafetyRules.warningAdvice,
            SafetyRules.warningAdviceUnder20ft, SafetyRules.hiddenPPMWord, SafetyRules.hiddenPPMNote,
            SafetyRules.hiddenPPMSpoken, SafetyRules.arDriftReason, SafetyRules.nineLineWords,
            SafetyRules.alarmLevelWords,
        ] + SafetyRules.alwaysSay
        for s in sentences {
            XCTAssertFalse(s.lowercased().contains("safe"), s)
        }
        XCTAssertTrue(SafetyRules.alarmReminder.contains("CO alarms"))
        XCTAssertTrue(SafetyRules.alarmReminder.contains("911"))
        XCTAssertEqual(SafetyRules.alwaysSay.count, 3)
        XCTAssertEqual(SafetyRules.hiddenPPMWord, RiskLevel.cantTell.label)
    }

    func testRiskLevelWords() {
        XCTAssertEqual(RiskLevel.higher.label, "High risk")
        XCTAssertEqual(RiskLevel.cantTell.label, "Warning")
        XCTAssertEqual(RiskLevel.lower.label, "Lower risk")
        // The storage keys never change.
        XCTAssertEqual(RiskLevel.higher.rawValue, "Higher risk")
        XCTAssertEqual(RiskLevel.cantTell.rawValue, "Can't tell - move it farther")
        XCTAssertEqual(RiskLevel.lower.rawValue, "Lower predicted CO")
    }
}

// MARK: - Inputs: weather, generator type and size, yard

final class Coverage2InputsTests: XCTestCase {

    func testSafeWindDirectionIsAlwaysAValidBearing() {
        func w(_ d: Double) -> Weather { Weather(windSpeed: 1, windFromDegrees: d, outdoorTempC: 5) }
        XCTAssertEqual(w(.nan).safeWindFromDegrees, 0)
        XCTAssertEqual(w(.infinity).safeWindFromDegrees, 0)
        XCTAssertEqual(w(370).safeWindFromDegrees, 10, accuracy: 1e-9)
        XCTAssertEqual(w(-10).safeWindFromDegrees, 350, accuracy: 1e-9)
        XCTAssertEqual(w(720).safeWindFromDegrees, 0, accuracy: 1e-9)
        XCTAssertEqual(w(225).safeWindFromDegrees, 225)
    }

    func testCompassWords() {
        func compass(_ d: Double) -> String {
            Weather(windSpeed: 1, windFromDegrees: d, outdoorTempC: 5).windFromCompass
        }
        XCTAssertEqual(compass(0), "N")
        XCTAssertEqual(compass(225), "SW")
        XCTAssertEqual(compass(359), "N")
        XCTAssertEqual(compass(348.75), "N")
        XCTAssertEqual(compass(11.2), "N")
        XCTAssertEqual(compass(11.3), "NNE")
        XCTAssertEqual(compass(-90), "W")
        XCTAssertEqual(compass(.nan), "N")
        XCTAssertEqual(Weather.compassPoints.count, 16)
    }

    func testBlowVectorPointsTheWayTheWindGoes() {
        let fromNorth = Weather(windSpeed: 1, windFromDegrees: 0, outdoorTempC: 5).blowVector
        XCTAssertEqual(Double(fromNorth.dx), 0, accuracy: 1e-9)
        XCTAssertEqual(Double(fromNorth.dy), 1, accuracy: 1e-9)       // toward the south: down the map
        let fromWest = Weather(windSpeed: 1, windFromDegrees: 270, outdoorTempC: 5).blowVector
        XCTAssertEqual(Double(fromWest.dx), 1, accuracy: 1e-9)        // toward the east: right
        XCTAssertEqual(Double(fromWest.dy), 0, accuracy: 1e-9)
    }

    func testIndoorTemperatureRange() {
        var w = Weather(windSpeed: 1, windFromDegrees: 0, outdoorTempC: 10, indoorTempC: 20)
        XCTAssertEqual(w.effectiveIndoorTempC, 20)
        XCTAssertFalse(w.indoorTempIsOutsideTraining)
        w.indoorTempC = 9.9                 // colder inside than outside: the model never saw it
        XCTAssertTrue(w.indoorTempIsOutsideTraining)
        w.indoorTempC = 10                  // equal is fine
        XCTAssertFalse(w.indoorTempIsOutsideTraining)
        w.indoorTempC = 80                  // a big gap is fine (model 3.0 range policy)
        XCTAssertFalse(w.indoorTempIsOutsideTraining)
        w.indoorTempC = .nan
        XCTAssertTrue(w.indoorTempIsOutsideTraining)
        w.indoorTempC = 20
        w.outdoorTempC = .nan
        XCTAssertTrue(w.indoorTempIsOutsideTraining)
        // No temperature entered: the training default is used.
        let d = Weather(windSpeed: 1, windFromDegrees: 0, outdoorTempC: -5)
        XCTAssertEqual(d.effectiveIndoorTempC, RoomFeatures.defaultIndoorC(outdoorC: -5))
        XCTAssertFalse(d.indoorTempIsOutsideTraining)
    }

    func testLeakFactorsNeverDropBelowTheCautiousDefaultForNotSure() {
        XCTAssertEqual(YearBuilt.unknown.leakFactor, YearBuilt.before1960.leakFactor)
        XCTAssertEqual(YearBuilt.allCases.map(\.leakFactor).max(), YearBuilt.unknown.leakFactor)
        XCTAssertGreaterThan(YearBuilt.y1960to1980.leakFactor, YearBuilt.y1980to2000.leakFactor)
        XCTAssertGreaterThan(YearBuilt.y1980to2000.leakFactor, YearBuilt.after2000.leakFactor)
    }

    func testSizeScalesAreNeverBelowOneAndNotSureIsTheLargest() {
        for s in GeneratorSize.allCases {
            XCTAssertGreaterThanOrEqual(s.emissionScale, 1.0)
            XCTAssertLessThanOrEqual(s.emissionScale, GeneratorSize.largestScale)
        }
        XCTAssertEqual(GeneratorSize.unknown.emissionScale, GeneratorSize.large.emissionScale)
        XCTAssertEqual(GeneratorSize.small.emissionScale, 1)
        XCTAssertEqual(GeneratorSize.medium.emissionScale, 1.5)
    }

    func testSizeStorageKeysAndLabels() {
        XCTAssertEqual(GeneratorSize.stored(nil), .unknown)
        XCTAssertEqual(GeneratorSize.stored("Huge"), .unknown)
        XCTAssertEqual(GeneratorSize.stored("Small"), .small)
        XCTAssertEqual(GeneratorSize.stored(GeneratorSize.large.rawValue), .large)
        XCTAssertEqual(GeneratorSize.allCases.map(\.shortLabel), ["Not sure", "Small", "Medium", "Large"])
        XCTAssertEqual(GeneratorSize.medium.label, "Medium (4,000-7,500 W)")
        XCTAssertEqual(GeneratorType.lowCO.rawValue, "CO-reducing (UL 2201 / PGMA G300)")
    }

    func testTypeWordsAndRates() {
        XCTAssertEqual(GeneratorType.unknown.coKgPerHour, 1)
        XCTAssertEqual(GeneratorType.conventional.coKgPerHour, 1)
        XCTAssertEqual(GeneratorType.lowCO.coKgPerHour, 0.15)
        XCTAssertEqual(GeneratorType.lowCO.label, "CO-reducing (UL 2201)")
        for t in GeneratorType.allCases {
            XCTAssertFalse(t.hint.lowercased().contains("safe"))
            XCTAssertFalse(t.label.isEmpty)
        }
        XCTAssertTrue(GeneratorType.conventional.hint.contains("CO shutoff"))
    }

    func testEmissionIsTypeTimesSize() {
        XCTAssertEqual(Emission.coKgPerHour(type: .lowCO, size: .small), 0.15, accuracy: 1e-12)
        XCTAssertEqual(Emission.coKgPerHour(type: .conventional, size: .medium), 1.5, accuracy: 1e-12)
        XCTAssertEqual(Emission.coKgPerHour(type: .unknown, size: .unknown), 3.0, accuracy: 1e-12)
        // "Not sure" is never lower than any known choice of the same type.
        for t in GeneratorType.allCases {
            for s in GeneratorSize.allCases {
                XCTAssertLessThanOrEqual(Emission.coKgPerHour(type: t, size: s),
                                         Emission.coKgPerHour(type: t, size: .unknown) + 1e-12)
            }
        }
    }

    func testKgText() {
        XCTAssertEqual(Emission.kgText(1), "1")
        XCTAssertEqual(Emission.kgText(0.15), "0.15")
        XCTAssertEqual(Emission.kgText(3.0), "3")
        XCTAssertEqual(Emission.kgText(1.5), "1.5")
        XCTAssertEqual(Emission.kgText(0.225), "0.23")
        XCTAssertEqual(Emission.kgText(0.45), "0.45")
    }

    func testYardExtentClampAndRect() {
        let wild = YardExtent(top: -4, bottom: 1000, left: .nan, right: 5)
        let c = wild.clamped()
        XCTAssertEqual(c.top, YardExtent.minMeters)
        XCTAssertEqual(c.bottom, YardExtent.maxMeters)
        XCTAssertEqual(c.left, YardExtent.defaultMeters)
        XCTAssertEqual(c.right, 5)
        XCTAssertEqual(YardExtent.default.clamped(), YardExtent.default)
        let r = YardExtent(top: 1, bottom: 2, left: 3, right: 4).rect(around: CGRect(x: 10, y: 20, width: 5, height: 6))
        XCTAssertEqual(r, CGRect(x: 7, y: 19, width: 12, height: 9))
    }
}

// MARK: - Generator catalog and sizing

final class Coverage2CatalogTests: XCTestCase {

    private func entry(id: String = "honda-eu2200i", brand: String = "Honda", model: String = "EU2200i",
                       aliases: [String]? = nil, watts: Double = 1800, startingWatts: Double? = nil,
                       fuel: String = "Gasoline", inverter: Bool = true, coFeature: String? = nil,
                       coName: String? = nil, ulSource: String? = nil,
                       source: String = "https://example.com/honda", sourceName: String? = nil) -> GeneratorCatalogEntry {
        GeneratorCatalogEntry(id: id, brand: brand, model: model, aliases: aliases, runningWatts: watts,
                              startingWatts: startingWatts, fuel: fuel, inverter: inverter,
                              coFeature: coFeature, coFeatureName: coName, ul2201Source: ulSource,
                              source: source, sourceName: sourceName)
    }

    // MARK: size and type rules

    func testSizeClassBoundaries() {
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: 3999.9), .small)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: 4000), .medium)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: 7500), .medium)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: 7500.1), .large)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: 0), .unknown)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: -5), .unknown)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: nil), .unknown)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: .nan), .unknown)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: .infinity), .unknown)
    }

    func testManualSettingNeverGivesCOReducing() {
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: nil), GeneratorSetting(type: .unknown, size: .unknown))
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: 5), GeneratorSetting(type: .unknown, size: .unknown))
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: 60_000), GeneratorSetting(type: .unknown, size: .unknown))
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: 2000), GeneratorSetting(type: .conventional, size: .small))
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: 5000), GeneratorSetting(type: .conventional, size: .medium))
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: 12_000), GeneratorSetting(type: .conventional, size: .large))
        for w in stride(from: 0.0, through: 60_000, by: 250) {
            XCTAssertNotEqual(GeneratorSetup.manualSetting(watts: w).type, .lowCO)
        }
    }

    func testCatalogEntrySettingCOReducingOnlyWithAVerifiedUL2201Link() {
        XCTAssertEqual(GeneratorSetup.setting(for: entry(coFeature: "ul2201", ulSource: "https://ul.com/x")),
                       GeneratorSetting(type: .lowCO, size: .small))
        // No link, a non-https link, or only a shutoff: Conventional.
        XCTAssertEqual(GeneratorSetup.setting(for: entry(coFeature: "ul2201")).type, .conventional)
        XCTAssertEqual(GeneratorSetup.setting(for: entry(coFeature: "ul2201", ulSource: "http://ul.com/x")).type, .conventional)
        XCTAssertEqual(GeneratorSetup.setting(for: entry(coFeature: "shutoff", ulSource: "https://ul.com/x")).type, .conventional)
        XCTAssertEqual(GeneratorSetup.setting(for: entry(watts: 6500)).size, .medium)
    }

    func testParseWatts() {
        XCTAssertEqual(GeneratorSetup.parseWatts("3500"), 3500)
        XCTAssertEqual(GeneratorSetup.parseWatts("3,500"), 3500)
        XCTAssertEqual(GeneratorSetup.parseWatts(" 3500 W "), 3500)
        XCTAssertEqual(GeneratorSetup.parseWatts("3500 watts"), 3500)
        XCTAssertEqual(GeneratorSetup.parseWatts("3.5 kW"), 3500)
        XCTAssertEqual(GeneratorSetup.parseWatts("3.5KW"), 3500)
        XCTAssertNil(GeneratorSetup.parseWatts("5"))            // a kW value typed without its unit
        XCTAssertNil(GeneratorSetup.parseWatts("60 kW"))
        XCTAssertNil(GeneratorSetup.parseWatts(""))
        XCTAssertNil(GeneratorSetup.parseWatts("lots"))
        XCTAssertNil(GeneratorSetup.parseWatts("nan"))
        XCTAssertNil(GeneratorSetup.parseWatts("inf"))
    }

    func testWattsTextAndCleanName() {
        XCTAssertEqual(GeneratorSetup.wattsText(.nan), "? W")
        XCTAssertEqual(GeneratorSetup.wattsText(.infinity), "? W")
        XCTAssertEqual(GeneratorSetup.wattsText(5e12), "? W")
        XCTAssertTrue(GeneratorSetup.wattsText(1800).hasSuffix(" W"))
        XCTAssertTrue(GeneratorSetup.wattsText(1800).contains("1"))
        XCTAssertNil(GeneratorSetup.cleanName(nil))
        XCTAssertNil(GeneratorSetup.cleanName("  \n "))
        XCTAssertEqual(GeneratorSetup.cleanName("  Dad's generator "), "Dad's generator")
        let long = String(repeating: "x", count: 100)
        XCTAssertEqual(GeneratorSetup.cleanName(long)?.count, GeneratorSetup.maxNameLength)
    }

    func testFuelInverterNoteNeverClaimsLowerCOWithoutUL2201() {
        let fuels: [GeneratorFuel] = [.gasoline, .dualFuel, .triFuel, .propane, .unknown]
        for f in fuels {
            for inverter in [false, true] {
                let plain = GeneratorSetup.fuelInverterNote(fuel: f, inverter: inverter, ul2201: false)
                XCTAssertFalse(plain.isEmpty)
                XCTAssertFalse(plain.lowercased().contains("safe"), plain)
                XCTAssertFalse(plain.contains("UL 2201"), plain)
                let ul = GeneratorSetup.fuelInverterNote(fuel: f, inverter: inverter, ul2201: true)
                XCTAssertTrue(ul.contains("UL 2201"), ul)
            }
        }
        XCTAssertTrue(GeneratorSetup.coRateNote.contains("typical CO rate"))
    }

    func testFuelKinds() {
        XCTAssertEqual(GeneratorFuel(catalogText: "Gasoline"), .gasoline)
        XCTAssertEqual(GeneratorFuel(catalogText: " gasoline "), .gasoline)
        XCTAssertEqual(GeneratorFuel(catalogText: "Dual fuel (gasoline/propane)"), .dualFuel)
        XCTAssertEqual(GeneratorFuel(catalogText: "Tri fuel"), .triFuel)
        XCTAssertEqual(GeneratorFuel(catalogText: "Propane"), .propane)
        XCTAssertEqual(GeneratorFuel(catalogText: "Diesel"), .unknown)
        XCTAssertFalse(GeneratorFuel.gasoline.burnsGas)
        XCTAssertFalse(GeneratorFuel.unknown.burnsGas)
        XCTAssertTrue(GeneratorFuel.dualFuel.burnsGas)
        XCTAssertTrue(GeneratorFuel.triFuel.searchTags.contains("naturalgas"))
        XCTAssertEqual(GeneratorFuel.unknown.searchTags, [])
        for v in GeneratorFuel.catalogValues {
            XCTAssertNotEqual(GeneratorFuel(catalogText: v), .unknown, v)
        }
    }

    // MARK: entries

    func testEntryWords() {
        let e = entry(watts: 3500, fuel: "Dual fuel (gasoline/propane)", inverter: true)
        XCTAssertEqual(e.displayName, "Honda EU2200i")
        XCTAssertEqual(e.fuelShort, "Dual fuel")
        XCTAssertEqual(e.kindText, "Inverter")
        XCTAssertEqual(e.fuelKind, .dualFuel)
        XCTAssertTrue(e.searchTags.contains("inverter"))
        XCTAssertTrue(e.searchTags.contains("dualfuel"))
        XCTAssertTrue(e.caption.hasSuffix(" · Dual fuel · inverter"))
        XCTAssertTrue(e.spokenCaption.hasSuffix(", Dual fuel, inverter"))
        XCTAssertTrue(e.caption.contains(" running"))
        XCTAssertEqual(entry(inverter: false).kindText, "Regular")
        XCTAssertTrue(entry(inverter: false).searchTags.contains("regular"))
    }

    func testCOFeatureKindAndText() {
        XCTAssertEqual(entry().coFeatureKind, .unknown)
        XCTAssertNil(entry().coFeatureText)
        XCTAssertEqual(entry(coFeature: "NONE").coFeatureKind, .noFeature)
        XCTAssertEqual(entry(coFeature: "none").coFeatureText, "No CO feature listed")
        XCTAssertEqual(entry(coFeature: "whatever").coFeatureKind, .unknown)
        let shutoff = entry(coFeature: "shutoff", coName: " CO-MINDER ")
        XCTAssertTrue(shutoff.coFeatureText?.hasPrefix("Has a CO shutoff (CO-MINDER).") ?? false)
        XCTAssertTrue(shutoff.coFeatureText?.contains("doesn't lower the CO") ?? false)
        XCTAssertTrue(entry(coFeature: "shutoff").coFeatureText?.hasPrefix("Has a CO shutoff.") ?? false)
        XCTAssertEqual(entry(coFeature: "ul2201").coFeatureText, "CO feature not confirmed")
        XCTAssertFalse(entry(coFeature: "ul2201").isVerifiedUL2201)
        let ul = entry(coFeature: "ul2201", ulSource: "https://ul.com/x")
        XCTAssertTrue(ul.isVerifiedUL2201)
        XCTAssertEqual(ul.coFeatureText, "Certified to UL 2201 (lower CO emissions)")
    }

    func testSourceLabelAndURL() {
        XCTAssertEqual(entry(sourceName: " Honda USA ").sourceLabel, "Honda USA")
        XCTAssertEqual(entry(sourceName: "  ").sourceLabel, "example.com")
        XCTAssertEqual(entry().sourceURL, URL(string: "https://example.com/honda"))
        XCTAssertNil(entry(source: "http://example.com").sourceURL)
    }

    func testNothingTheSheetShowsSaysSafe() {
        let e = entry(fuel: "Tri fuel", coFeature: "shutoff", coName: "CO-MINDER")
        for s in e.shownStrings { XCTAssertFalse(s.lowercased().contains("safe"), s) }
        for m in GeneratorCatalog.shared.models {
            for s in m.shownStrings { XCTAssertFalse(s.lowercased().contains("safe"), s) }
        }
    }

    // MARK: catalog

    func testNormalizedSearchText() {
        XCTAssertEqual(GeneratorCatalog.normalized("GP-6500 "), "gp6500")
        XCTAssertEqual(GeneratorCatalog.normalized("Générac"), "generac")
        XCTAssertEqual(GeneratorCatalog.normalized(" - , "), "")
    }

    func testHTTPSCheck() {
        XCTAssertTrue(GeneratorCatalog.isHTTPS("https://example.com/page"))
        XCTAssertTrue(GeneratorCatalog.isHTTPS("  HTTPS://Example.com "))
        XCTAssertFalse(GeneratorCatalog.isHTTPS("http://example.com"))
        XCTAssertFalse(GeneratorCatalog.isHTTPS("https://"))
        XCTAssertFalse(GeneratorCatalog.isHTTPS("example.com"))
        XCTAssertFalse(GeneratorCatalog.isHTTPS(""))
        XCTAssertFalse(GeneratorCatalog.isHTTPS(nil))
        XCTAssertFalse(GeneratorCatalog.isHTTPS("javascript:alert(1)"))
    }

    func testIsUsable() {
        XCTAssertTrue(GeneratorCatalog.isUsable(entry()))
        XCTAssertFalse(GeneratorCatalog.isUsable(entry(id: " ")))
        XCTAssertFalse(GeneratorCatalog.isUsable(entry(brand: "")))
        XCTAssertFalse(GeneratorCatalog.isUsable(entry(model: "\n")))
        XCTAssertFalse(GeneratorCatalog.isUsable(entry(source: "http://x.com")))
        XCTAssertFalse(GeneratorCatalog.isUsable(entry(watts: 0)))
        XCTAssertFalse(GeneratorCatalog.isUsable(entry(watts: .nan)))
        XCTAssertFalse(GeneratorCatalog.isUsable(entry(watts: 2000, startingWatts: 1500)))
        XCTAssertTrue(GeneratorCatalog.isUsable(entry(watts: 2000, startingWatts: 2000)))
        XCTAssertFalse(GeneratorCatalog.isUsable(entry(watts: 2000, startingWatts: .nan)))
    }

    private let json = """
    {"version": 2, "checked": "2026-12-17", "models": [
      {"id":"zeta-z1","brand":"Zeta","model":"Z1","runningWatts":2000,"fuel":"Gasoline","inverter":false,
       "source":"https://example.com/z1"},
      {"id":"honda-eu2200i","brand":"Honda","model":"EU2200i","aliases":["EU2200ITAN"],"runningWatts":1800,
       "startingWatts":2200,"fuel":"Gasoline","inverter":true,"source":"https://example.com/h"},
      {"id":"champion-4500","brand":"Champion","model":"4500","runningWatts":3500,
       "fuel":"Dual fuel (gasoline/propane)","inverter":true,"coFeature":"ul2201",
       "ul2201Source":"https://example.com/ul","source":"https://example.com/c"},
      {"id":"no-source","brand":"Bad","model":"B","runningWatts":1000,"fuel":"Gasoline","inverter":false,"source":"ftp://x"},
      {"id":"HONDA-EU2200I","brand":"Honda","model":"Dup","runningWatts":1000,"fuel":"Gasoline","inverter":false,
       "source":"https://example.com/d"},
      {"id":"low-start","brand":"Low","model":"S","runningWatts":3000,"startingWatts":100,"fuel":"Gasoline",
       "inverter":false,"source":"https://example.com/l"},
      {"this":"is not an entry"}
    ]}
    """

    func testDecodeSkipsBrokenEntriesAndSorts() throws {
        let catalog = try GeneratorCatalog.decode(Data(json.utf8))
        XCTAssertEqual(catalog.version, 2)
        XCTAssertEqual(catalog.checked, "2026-12-17")
        XCTAssertEqual(catalog.skipped, 4)       // bad source, repeated id (any case), starting < running, junk
        XCTAssertEqual(catalog.models.map(\.id), ["champion-4500", "honda-eu2200i", "zeta-z1"])
        XCTAssertFalse(catalog.checkedText.isEmpty)
    }

    func testDecodeOfGarbageThrowsAndEmptyIsEmpty() {
        XCTAssertThrowsError(try GeneratorCatalog.decode(Data("not json".utf8)))
        XCTAssertTrue(GeneratorCatalog.empty.models.isEmpty)
        XCTAssertEqual(GeneratorCatalog.empty.checkedText, "")
    }

    func testEntryLookupIgnoresCase() throws {
        let catalog = try GeneratorCatalog.decode(Data(json.utf8))
        XCTAssertEqual(catalog.entry(id: "HONDA-eu2200i")?.model, "EU2200i")
        XCTAssertNil(catalog.entry(id: "nope"))
        XCTAssertNil(catalog.entry(id: nil))
    }

    func testSearchOrdersExactBeforePrefixBeforeBrand() throws {
        let catalog = try GeneratorCatalog.decode(Data(json.utf8))
        XCTAssertEqual(catalog.search("").count, 3)
        XCTAssertEqual(catalog.search("   ").count, 3)
        XCTAssertEqual(catalog.search("eu2200i").map(\.id), ["honda-eu2200i"])
        XCTAssertEqual(catalog.search("EU 2200").map(\.id), ["honda-eu2200i"])
        XCTAssertEqual(catalog.search("hondaeu2200i").map(\.id), ["honda-eu2200i"])
        XCTAssertEqual(catalog.search("eu2200itan").map(\.id), ["honda-eu2200i"])          // an alias
        XCTAssertEqual(catalog.search("hon").map(\.id), ["honda-eu2200i"])                 // brand prefix
        XCTAssertEqual(catalog.search("champion 4500").map(\.id), ["champion-4500"])
        XCTAssertEqual(catalog.search("propane").map(\.id), ["champion-4500"])             // fuel word
        XCTAssertEqual(catalog.search("honda inverter").map(\.id), ["honda-eu2200i"])
        XCTAssertTrue(catalog.search("nothing like it").isEmpty)
        // Inverter words match the two inverters, after name matches.
        XCTAssertEqual(Set(catalog.search("inverter").map(\.id)), ["champion-4500", "honda-eu2200i"])
    }

    func testBundledCatalogEntriesAreAllUsableAndUniqueAndNeverGiveSafeText() {
        let models = GeneratorCatalog.shared.models
        XCTAssertEqual(GeneratorCatalog.shared.skipped, 0)
        XCTAssertEqual(Set(models.map { $0.id.lowercased() }).count, models.count)
        for m in models {
            XCTAssertTrue(GeneratorCatalog.isUsable(m), m.id)
            // UL 2201 only ever comes from a verified link.
            XCTAssertEqual(GeneratorSetup.setting(for: m).type == .lowCO, m.isVerifiedUL2201, m.id)
        }
    }
}

// MARK: - NorthSafety

final class Coverage2NorthSafetyTests: XCTestCase {

    private func run(_ level: RiskLevel, ppm: Double = 1, didNotRun: Bool = false) -> Prediction {
        let r = RoomResult(id: UUID(), name: "Bedroom", isBedroom: true, peakPPM: ppm, level: level, reason: "")
        return Prediction(rooms: [r], overall: level, headline: "h", nearestOpeningMeters: 5,
                          isPlaceholder: false, openingIntensity: [:], zone: [], didNotRun: didNotRun)
    }

    func testSweepIsEightDirectionsWithEverythingElseKept() {
        var w = Weather(windSpeed: 2.5, windFromDegrees: 123, outdoorTempC: -3, indoorTempC: 19,
                        windDirectionMissing: true)
        let sweep = NorthSafety.sweepWeathers(w)
        XCTAssertEqual(sweep.map(\.windFromDegrees), NorthSafety.sweepDegrees)
        XCTAssertEqual(sweep.count, 8)
        for s in sweep {
            XCTAssertEqual(s.windSpeed, 2.5)
            XCTAssertEqual(s.outdoorTempC, -3)
            XCTAssertEqual(s.indoorTempC, 19)
            XCTAssertFalse(s.windDirectionMissing)
        }
        w.windDirectionMissing = false
        XCTAssertEqual(NorthSafety.sweepWeathers(w).count, 8)
        // Steps are 45 degrees apart.
        for (a, b) in zip(NorthSafety.sweepDegrees, NorthSafety.sweepDegrees.dropFirst()) {
            XCTAssertEqual(b - a, 45)
        }
    }

    func testRankWorseAndCapped() {
        XCTAssertLessThan(NorthSafety.rank(.lower), NorthSafety.rank(.cantTell))
        XCTAssertLessThan(NorthSafety.rank(.cantTell), NorthSafety.rank(.higher))
        XCTAssertEqual(NorthSafety.worse(.lower, .cantTell), .cantTell)
        XCTAssertEqual(NorthSafety.worse(.higher, .cantTell), .higher)
        XCTAssertEqual(NorthSafety.worse(.cantTell, .higher), .higher)
        XCTAssertEqual(NorthSafety.worse(.lower, .lower), .lower)
        XCTAssertEqual(NorthSafety.capped(.lower), .cantTell)
        XCTAssertEqual(NorthSafety.capped(.cantTell), .cantTell)
        XCTAssertEqual(NorthSafety.capped(.higher), .higher)
    }

    func testWorstRunIndex() {
        XCTAssertNil(NorthSafety.worstRunIndex([]))
        XCTAssertNil(NorthSafety.worstRunIndex([run(.cantTell, didNotRun: true)]))
        // The most serious level wins, then the highest top room; ties keep the earlier run.
        XCTAssertEqual(NorthSafety.worstRunIndex([run(.lower), run(.cantTell), run(.higher, ppm: 4), run(.higher, ppm: 6)]), 3)
        XCTAssertEqual(NorthSafety.worstRunIndex([run(.higher, ppm: 5), run(.higher, ppm: 5)]), 0)
        XCTAssertEqual(NorthSafety.worstRunIndex([run(.cantTell, ppm: 1), run(.cantTell, ppm: 2), run(.lower, ppm: 50)]), 1)
        // A run that didn't run is skipped even when it looks worst.
        XCTAssertEqual(NorthSafety.worstRunIndex([run(.lower), run(.higher, ppm: 99, didNotRun: true), run(.cantTell)]), 2)
    }

    func testSweepCauseMapping() {
        XCTAssertEqual(NorthSafety.SweepCause.northUnknown.sweptWindCause, .northUnknown)
        XCTAssertEqual(NorthSafety.SweepCause.directionMissing.sweptWindCause, .directionMissing)
        XCTAssertEqual(NorthSafety.SweepCause.northUnknown.note, NorthSafety.shortNote)
        XCTAssertEqual(NorthSafety.SweepCause.directionMissing.note, GreenGates.missingDirectionNote)
    }

    func testSweptWindWordsNameTheCause() {
        typealias S = Prediction.SweptWind
        let north = S(fromDegrees: 45, directionCount: 8, cause: .northUnknown)
        let missing = S(fromDegrees: 45, directionCount: 8, cause: .directionMissing)
        let example = S(fromDegrees: 45, directionCount: 9, cause: .exampleWeather)
        XCTAssertEqual(north.sceneTag, "WORST OF 8 WIND DIRECTIONS · NORTH NOT SET")
        XCTAssertEqual(missing.sceneTag, "WORST OF 8 WIND DIRECTIONS · NO WIND DIRECTION IN FORECAST")
        XCTAssertEqual(example.sceneTag, "WORST OF 9 WIND DIRECTIONS · EXAMPLE WEATHER")
        XCTAssertTrue(north.spokenSentence.hasSuffix("because north isn't set for this house."))
        XCTAssertTrue(missing.spokenSentence.contains("the forecast gives no wind direction"))
        XCTAssertTrue(example.spokenSentence.contains("worst of 9 wind directions"))
        for s in [north, missing, example] {
            XCTAssertFalse(s.sceneTag.lowercased().contains("safe"))
            XCTAssertFalse(s.spokenSentence.lowercased().contains("safe"))
        }
        XCTAssertFalse(NorthSafety.shortNote.lowercased().contains("safe"))
        XCTAssertFalse(NorthSafety.mapCaption.lowercased().contains("safe"))
        XCTAssertFalse(NorthSafety.mapCaptionSpoken.lowercased().contains("safe"))
    }

    func testSceneWeatherUsesTheSweptDirectionOnly() {
        var known = HouseModel.demo
        known.setNorthByHand(planNorthDeg: 0)
        var unknown = HouseModel.demo
        unknown.planNorthDeg = nil
        unknown.northSource = .unknown
        let w = Weather(windSpeed: 3, windFromDegrees: 10, outdoorTempC: 4, windDirectionMissing: true)
        let swept = Prediction.SweptWind(fromDegrees: 270, directionCount: 8, cause: .northUnknown)

        let a = NorthSafety.sceneWeather(w, sweptWind: swept, house: unknown)
        XCTAssertEqual(a.weather.windFromDegrees, 270)
        XCTAssertFalse(a.weather.windDirectionMissing)
        XCTAssertEqual(a.sweep, swept)
        XCTAssertEqual(a.weather.windSpeed, 3)

        // North is set now: a stale northUnknown sweep is ignored.
        let b = NorthSafety.sceneWeather(w, sweptWind: swept, house: known)
        XCTAssertEqual(b.weather, w)
        XCTAssertNil(b.sweep)

        // Other causes stay even with north known.
        let missing = Prediction.SweptWind(fromDegrees: 90, directionCount: 8, cause: .directionMissing)
        XCTAssertEqual(NorthSafety.sceneWeather(w, sweptWind: missing, house: known).weather.windFromDegrees, 90)

        // No sweep, or a direction that isn't a number: unchanged.
        XCTAssertEqual(NorthSafety.sceneWeather(w, sweptWind: nil, house: unknown).weather, w)
        let nan = Prediction.SweptWind(fromDegrees: .nan, directionCount: 8, cause: .directionMissing)
        XCTAssertNil(NorthSafety.sceneWeather(w, sweptWind: nan, house: unknown).sweep)
    }
}

// MARK: - ScanMerge

final class Coverage2ScanMergeTests: XCTestCase {
    typealias Scan = ScanConverter.FlatScan
    typealias Pt = ScanConverter.Pt

    private func wall(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double,
                      bottom: Double = 0, height: Double = 2.5, story: Int = 0) -> Scan.WallLine {
        Scan.WallLine(start: Pt(x: x0, y: y0), end: Pt(x: x1, y: y1), bottom: bottom, height: height, story: story)
    }

    private func hole(_ kind: HouseModel.OpeningKind, x: Double, y: Double, width: Double = 1,
                      bottom: Double = 0.9, story: Int = 0) -> Scan.Hole {
        Scan.Hole(kind: kind, center: Pt(x: x, y: y), along: Pt(x: 1, y: 0), width: width, bottom: bottom, story: story)
    }

    func testTheSameWallSeenFromTwoRoomsBecomesOneLongerWall() throws {
        let merged = ScanMerge.mergedWalls([wall(0, 0, 4, 0), wall(1, 0.1, 6, 0.1)])
        XCTAssertEqual(merged.count, 1)
        let w = try XCTUnwrap(merged.first)
        XCTAssertEqual(w.start.x, 0, accuracy: 1e-9)
        XCTAssertEqual(w.end.x, 6, accuracy: 1e-9)
    }

    func testWallsThatAreDifferentStayApart() {
        // Far apart sideways.
        XCTAssertEqual(ScanMerge.mergedWalls([wall(0, 0, 4, 0), wall(0, 1, 4, 1)]).count, 2)
        // Crossing at a right angle.
        XCTAssertEqual(ScanMerge.mergedWalls([wall(0, 0, 4, 0), wall(2, -2, 2, 2)]).count, 2)
        // On another floor (same number but bottoms 3 m apart).
        XCTAssertEqual(ScanMerge.mergedWalls([wall(0, 0, 4, 0), wall(0, 0.1, 4, 0.1, bottom: 3)]).count, 2)
        // A different floor number.
        XCTAssertEqual(ScanMerge.mergedWalls([wall(0, 0, 4, 0), wall(0, 0.1, 4, 0.1, story: 1)]).count, 2)
        // Collinear, but only touching end to end (no real overlap).
        XCTAssertEqual(ScanMerge.mergedWalls([wall(0, 0, 4, 0), wall(4, 0, 8, 0)]).count, 2)
        // Too short to trust.
        XCTAssertEqual(ScanMerge.mergedWalls([wall(0, 0, 4, 0), wall(1, 0, 1.02, 0)]).count, 2)
        XCTAssertTrue(ScanMerge.mergedWalls([]).isEmpty)
    }

    func testMergedWallKeepsTheTallerTopAndLowerBottom() throws {
        let merged = ScanMerge.mergedWalls([wall(0, 0, 4, 0, bottom: 0.1, height: 2.0),
                                            wall(0, 0.05, 4, 0.05, bottom: 0, height: 2.5)])
        let w = try XCTUnwrap(merged.first)
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(w.bottom, 0, accuracy: 1e-9)
        XCTAssertEqual(w.bottom + w.height, 2.5, accuracy: 1e-9)
    }

    func testDoorsAndWindowsSeenTwiceAreOne() {
        let merged = ScanMerge.mergedHoles([hole(.window, x: 2, y: 0), hole(.window, x: 2.3, y: 0, width: 1.4)])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].width, 1.4, accuracy: 1e-9)
        // A door and an archway in one spot: the door wins (the cautious guess).
        let door = ScanMerge.mergedHoles([hole(.archway, x: 2, y: 0), hole(.door, x: 2.2, y: 0)])
        XCTAssertEqual(door.count, 1)
        XCTAssertEqual(door[0].kind, .door)
        // A window and a door side by side are different openings; so are far-apart windows.
        XCTAssertEqual(ScanMerge.mergedHoles([hole(.window, x: 2, y: 0), hole(.door, x: 2.1, y: 0)]).count, 2)
        XCTAssertEqual(ScanMerge.mergedHoles([hole(.window, x: 2, y: 0), hole(.window, x: 3, y: 0)]).count, 2)
        XCTAssertEqual(ScanMerge.mergedHoles([hole(.window, x: 2, y: 0), hole(.window, x: 2, y: 0, story: 1)]).count, 2)
        // A vent is its own family.
        XCTAssertEqual(ScanMerge.mergedHoles([hole(.window, x: 2, y: 0), hole(.vent, x: 2, y: 0)]).count, 2)
    }

    func testWithoutDuplicatesCleansWallsAndHolesTogether() {
        var scan = Scan()
        scan.walls = [wall(0, 0, 4, 0), wall(0, 0.1, 4, 0.1)]
        scan.holes = [hole(.window, x: 2, y: 0), hole(.window, x: 2.1, y: 0)]
        let out = ScanMerge.withoutDuplicates(scan)
        XCTAssertEqual(out.walls.count, 1)
        XCTAssertEqual(out.holes.count, 1)
    }

    func testStoriesAreTheDistinctFloorNumbers() {
        var scan = Scan()
        scan.walls = [wall(0, 0, 4, 0, story: 2), wall(0, 1, 4, 1, story: 0)]
        scan.floors = [[Pt(x: 0, y: 0), Pt(x: 1, y: 0), Pt(x: 1, y: 1)]]
        scan.floorStories = [1]
        XCTAssertEqual(ScanMerge.stories(of: scan), [0, 1, 2])
        XCTAssertEqual(ScanMerge.stories(of: Scan()), [])
    }

    func testLevelsGroupWallBottomsAndNeedTwoWallsEach() {
        XCTAssertEqual(ScanMerge.levels([]), [])
        XCTAssertEqual(ScanMerge.levels([0]), [])                      // one wall tells nothing
        XCTAssertEqual(ScanMerge.levels([0, 0.1, 0.2]).count, 1)
        let two = ScanMerge.levels([0, 0.1, 2.9, 3.0, 3.1])
        XCTAssertEqual(two.count, 2)
        XCTAssertEqual(two[0], 0.1, accuracy: 1e-9)                    // the group's median (upper middle of [0, 0.1])
        XCTAssertEqual(two[1], 3.0, accuracy: 1e-9)
        XCTAssertEqual(ScanMerge.levels([.nan, 0, 0.2]).count, 1)
    }

    func testFloorsAreNumberedByHeightWhenRoomPlanGaveOneNumber() {
        var scan = Scan()
        scan.walls = [wall(0, 0, 4, 0, bottom: 0), wall(0, 1, 4, 1, bottom: 0.05),
                      wall(0, 2, 4, 2, bottom: 3.0), wall(0, 3, 4, 3, bottom: 3.05),
                      wall(0, 4, 4, 4, bottom: 0.1, height: 0.5)]       // a low wall tells nothing
        scan.holes = [hole(.window, x: 1, y: 2, bottom: 3.9)]
        scan.rooms = [Scan.RoomTag(name: "Bedroom", isBedroom: true, center: Pt(x: 1, y: 1), story: 0, height: 3.2)]
        let out = ScanMerge.withStoriesFromHeights(scan)
        XCTAssertEqual(out.walls.map(\.story), [0, 0, 1, 1, 0])
        XCTAssertEqual(out.holes[0].story, 1)
        XCTAssertEqual(out.rooms[0].story, 1)
    }

    func testFloorNumbersAreLeftAloneWhenTheyAreAlreadyDifferentOrThereIsOneLevel() {
        var multi = Scan()
        multi.walls = [wall(0, 0, 4, 0, bottom: 0, story: 0), wall(0, 1, 4, 1, bottom: 3, story: 1)]
        XCTAssertEqual(ScanMerge.withStoriesFromHeights(multi).walls.map(\.story), [0, 1])
        var single = Scan()
        single.walls = [wall(0, 0, 4, 0), wall(0, 1, 4, 1, bottom: 0.1)]
        XCTAssertEqual(ScanMerge.withStoriesFromHeights(single).walls.map(\.story), [0, 0])
    }
}
