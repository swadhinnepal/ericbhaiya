import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// NoGreenHomeTests.swift (F1-B)
//
// A home that can never get Lower risk (a basement, or more than 13 rooms) is no longer told "If no
// spot shows Lower risk, don't run it here", which for that home means "never". Its Warning headline
// says what Heme can still do. Wording only: levels, rooms, zone, ppm and every gate stay the same.

final class NoGreenHomeTests: XCTestCase {

    // MARK: - Helpers

    private func plainHouse(rooms n: Int) -> HouseModel {
        let rooms = (0..<n).map { i in
            HouseModel.Room(name: "Room \(i + 1)", center: CGPoint(x: Double(i) * 3, y: 0),
                            size: CGSize(width: 3, height: 3), isBedroom: false)
        }
        return HouseModel(walls: [], openings: [], rooms: rooms, planNorthDeg: 0, northSource: .manual,
                          attachedGarage: false)
    }
    private var basementHouse: HouseModel { var h = plainHouse(rooms: 5); h.rooms[0].floorZ = -2.4; return h }
    private var basementAnswerHouse: HouseModel { var h = plainHouse(rooms: 5); h.hasBasement = true; return h }
    private var manyRoomsHouse: HouseModel { plainHouse(rooms: 14) }
    private var ordinaryHouse: HouseModel { plainHouse(rooms: 5) }

    private func room(_ level: RiskLevel, ppm: Double = 1) -> RoomResult {
        RoomResult(id: UUID(), name: "Bedroom", isBedroom: true, peakPPM: ppm, level: level, reason: "r")
    }
    private func answer(_ level: RiskLevel, headline: String, gateReason: String? = nil,
                        didNotRun: Bool = false, placeholder: Bool = false) -> Prediction {
        Prediction(rooms: [room(level)], overall: level, headline: headline, nearestOpeningMeters: 5,
                   isPlaceholder: placeholder, openingIntensity: [:],
                   zone: [ZoneCell(center: CGPoint(x: 0, y: 20), level: level, worstPPM: 1),
                          ZoneCell(center: CGPoint(x: 0, y: 25), level: .cantTell, worstPPM: 2)],
                   greenGateReason: gateReason, didNotRun: didNotRun)
    }
    /// The Warning a basement or many-rooms home gets today, before the new ending.
    private func oldWarning(reason: String, distance d: Double) -> Prediction {
        answer(.cantTell, headline: GreenGates.headline(reason: reason, distanceToOutline: d), gateReason: reason)
    }
    private func shown(_ p: Prediction, house: HouseModel, d: Double) -> Prediction {
        PredictionWorkflow.finalAnswer(p, usingDemoHouse: false, lowerAllowed: true, distanceToOutline: d,
                                       forecastHourCount: 8, house: house, spot: CGPoint(x: 0, y: 20))
    }
    private func hourly(_ p: Prediction, house: HouseModel) -> Prediction {
        PredictionWorkflow.hourlyAnswer(p, usingDemoHouse: false, house: house, spot: CGPoint(x: 0, y: 40))
    }
    private func sameLevelsAndNumbers(_ a: Prediction, _ b: Prediction, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.overall, b.overall, file: file, line: line)
        XCTAssertEqual(a.rooms.map { $0.level }, b.rooms.map { $0.level }, file: file, line: line)
        XCTAssertEqual(a.rooms.map { $0.peakPPM }, b.rooms.map { $0.peakPPM }, file: file, line: line)
        XCTAssertEqual(a.rooms.map { $0.reason }, b.rooms.map { $0.reason }, file: file, line: line)
        XCTAssertEqual(a.zone.map { $0.level }, b.zone.map { $0.level }, file: file, line: line)
        XCTAssertEqual(a.zone.map { $0.worstPPM }, b.zone.map { $0.worstPPM }, file: file, line: line)
        XCTAssertEqual(a.greenGateReason, b.greenGateReason, file: file, line: line)
        XCTAssertEqual(a.didNotRun, b.didNotRun, file: file, line: line)
    }
    private func noOkWords(_ s: String, file: StaticString = #filePath, line: UInt = #line) {
        let l = s.lowercased()
        XCTAssertFalse(l.contains("safe"), s, file: file, line: line)
        for w in ["fine", "okay", " ok ", " ok.", "all clear"] {
            XCTAssertFalse(l.contains(w), "\(w) in \(s)", file: file, line: line)
        }
    }

    // MARK: - structuralNoGreenReason

    func testStructuralReasonOnlyForBasementOrManyRooms() {
        XCTAssertEqual(GreenGates.structuralNoGreenReason(house: basementHouse), GreenGates.basementReason)
        XCTAssertEqual(GreenGates.structuralNoGreenReason(house: basementAnswerHouse), GreenGates.basementReason)
        var nan = ordinaryHouse; nan.rooms[1].floorZ = .nan
        XCTAssertEqual(GreenGates.structuralNoGreenReason(house: nan), GreenGates.basementReason)
        XCTAssertEqual(GreenGates.structuralNoGreenReason(house: manyRoomsHouse), GreenGates.manyRoomsReason)
        XCTAssertNil(GreenGates.structuralNoGreenReason(house: plainHouse(rooms: GreenGates.maxTestedRooms)))
        XCTAssertNil(GreenGates.structuralNoGreenReason(house: ordinaryHouse))
        // Things the user can fix are not structural.
        var h = ordinaryHouse
        h.attachedGarage = nil
        h.hasBasement = nil
        h.wholeHomeInPlan = nil
        XCTAssertNil(GreenGates.structuralNoGreenReason(house: h))
        h.hasBasement = false
        XCTAssertNil(GreenGates.structuralNoGreenReason(house: h))
        XCTAssertNil(GreenGates.structuralNoGreenReason(house: HouseModel.demo))
    }

    // MARK: - The headline

    func testWarningEndingForBasementAndManyRooms() {
        let cases: [(HouseModel, String)] = [(basementHouse, GreenGates.basementReason),
                                             (basementAnswerHouse, GreenGates.basementReason),
                                             (manyRoomsHouse, GreenGates.manyRoomsReason)]
        for (house, reason) in cases {
            for d in [7.0, 12.0 * 0.3048, 25.0 * 0.3048, 40.0] {
                let before = oldWarning(reason: reason, distance: d)
                let after = shown(before, house: house, d: d)
                XCTAssertTrue(after.headline.hasPrefix(SafetyRules.warningLead), after.headline)
                XCTAssertEqual(after.headline.components(separatedBy: reason).count - 1, 1, after.headline)
                XCTAssertFalse(after.headline.contains(SafetyRules.noLowerSpotStep), after.headline)
                XCTAssertTrue(after.headline.hasSuffix("Keep a CO alarm on."), after.headline)
                XCTAssertEqual(after.headline.hasSuffix(SafetyRules.noGreenHomeAdviceUnder20ft), d < SafetyRules.cpscFloorMeters)
                XCTAssertEqual(after.headline.hasSuffix(SafetyRules.noGreenHomeAdvice), d >= SafetyRules.cpscFloorMeters)
                if d < SafetyRules.cpscFloorMeters { XCTAssertTrue(after.headline.contains("at least 20 ft")) }
                sameLevelsAndNumbers(before, after)
                noOkWords(after.headline)
            }
        }
    }

    func testExactHeadlinesForABasementHome() {
        let at25 = shown(oldWarning(reason: GreenGates.basementReason, distance: 25 * 0.3048), house: basementHouse, d: 25 * 0.3048)
        XCTAssertEqual(at25.headline, "Warning: CO could still reach dangerous levels here. Heme's tests had no Lower-risk answers for homes with a basement, so it shows Warning here. It can still show High risk: stay out of the red areas, at least 20 ft out, with the exhaust pointed away. Yellow areas can still reach dangerous CO. Keep a CO alarm on.")
        let at12 = shown(oldWarning(reason: GreenGates.basementReason, distance: 12 * 0.3048), house: basementHouse, d: 12 * 0.3048)
        XCTAssertEqual(at12.headline, "Warning: CO could still reach dangerous levels here. Heme's tests had no Lower-risk answers for homes with a basement, so it shows Warning here. It can still show High risk. Move it at least 20 ft from the house, out of the red areas, with the exhaust pointed away. Yellow areas can still reach dangerous CO. Keep a CO alarm on.")
    }

    func testNotARealDistanceUsesTheFirmEnding() {
        for d in [Double.nan, .infinity, -1] {
            let a = shown(oldWarning(reason: GreenGates.basementReason, distance: d), house: basementHouse, d: d)
            XCTAssertTrue(a.headline.hasSuffix(SafetyRules.noGreenHomeAdviceUnder20ft), a.headline)
        }
    }

    func testHourlyPathGetsTheSameEnding() {
        let spotD = basementHouse.distanceToOutline(from: CGPoint(x: 0, y: 40))
        let before = oldWarning(reason: GreenGates.basementReason, distance: spotD)
        let after = hourly(before, house: basementHouse)
        XCTAssertTrue(after.headline.hasSuffix(SafetyRules.adviceForNoGreenHome(distanceToOutline: spotD)))
        XCTAssertTrue(after.headline.hasPrefix(SafetyRules.warningLead))
        XCTAssertFalse(after.headline.contains(SafetyRules.noLowerSpotStep))
        sameLevelsAndNumbers(before, after)
    }

    func testHighRiskIsByteIdentical() {
        let high = answer(.higher, headline: "High risk: Bedroom could reach 80 ppm. \(SafetyRules.noLowerSpotStep)")
        for house in [basementHouse, manyRoomsHouse, ordinaryHouse] {
            let a = shown(high, house: house, d: 10)
            XCTAssertEqual(a.headline, high.headline)
            sameLevelsAndNumbers(a, high)
            let h = hourly(high, house: house)
            XCTAssertEqual(h.headline, high.headline)
        }
    }

    func testHouseWithNoStructuralBlockIsByteIdentical() {
        for reason in [GreenGates.garageUnansweredReason, GreenGates.basementReason, GreenGates.manyRoomsReason] {
            for d in [3.0, 30.0] {
                let before = oldWarning(reason: reason, distance: d)
                let after = shown(before, house: ordinaryHouse, d: d)
                XCTAssertEqual(after.headline, before.headline)
                XCTAssertEqual(hourly(before, house: ordinaryHouse).headline, before.headline)
                sameLevelsAndNumbers(after, before)
            }
        }
    }

    func testStandInDidNotRunPlaceholderAndOpeningsKeepTheirOwnWords() {
        let h = basementHouse
        let working = PredictionWorkflow.working(from: nil, keepZone: false, nearestOpeningMeters: 5)
        XCTAssertEqual(GreenGates.withNoGreenHomeEnding(working, house: h, distanceToOutline: 30).headline, working.headline)
        let failed = answer(.cantTell, headline: "Heme couldn't work out this spot. \(SafetyRules.noLowerSpotStep)", didNotRun: true)
        XCTAssertEqual(GreenGates.withNoGreenHomeEnding(failed, house: h, distanceToOutline: 30).headline, failed.headline)
        let placeholder = answer(.cantTell, headline: "\(SafetyRules.warningLead) This is a rough placeholder formula, not the trained model. \(SafetyRules.warningAdvice)", placeholder: true)
        XCTAssertEqual(GreenGates.withNoGreenHomeEnding(placeholder, house: h, distanceToOutline: 30).headline, placeholder.headline)
        for text in [SafetyRules.noOutsideOpeningHeadline(distanceToOutline: 30),
                     SafetyRules.noOutsideOpeningHeadline(distanceToOutline: 3),
                     "\(SafetyRules.warningLead) \(SafetyRules.confirmOpeningsReason)",
                     GreenGates.headline(reason: GreenGates.openingsUnansweredReason, distanceToOutline: 30),
                     GreenGates.headline(reason: GreenGates.openingsNoReason, distanceToOutline: 3),
                     GreenGates.headline(reason: GreenGates.openingsChangedReason, distanceToOutline: 30),
                     GreenGates.headline(reason: GreenGates.sharedWallSpotReason, distanceToOutline: 30)] {
            let p = answer(.cantTell, headline: text)
            XCTAssertEqual(GreenGates.withNoGreenHomeEnding(p, house: h, distanceToOutline: 30).headline, text)
        }
        XCTAssertEqual(GreenGates.withNoGreenHomeEnding(working, house: nil, distanceToOutline: 30).headline, working.headline)
    }

    func testDemoHouseKeepsItsOwnHeadline() {
        var demo = HouseModel.demo
        demo.hasBasement = true
        let d = 30.0
        let p = PredictionWorkflow.finalAnswer(answer(.lower, headline: "x"), usingDemoHouse: true, lowerAllowed: true,
                                               distanceToOutline: d, forecastHourCount: 8, house: demo, spot: CGPoint(x: 0, y: 20))
        XCTAssertEqual(p.headline, SafetyRules.demoHouseHeadline(distanceToOutline: d))
    }

    func testSharedWallNoteIsKept() {
        let h = basementHouse
        let plain = oldWarning(reason: GreenGates.basementReason, distance: 30)
        let before = plain.withHeadline(plain.headline + " " + GreenGates.sharedWallNote)
        let after = GreenGates.withNoGreenHomeEnding(before, house: h, distanceToOutline: 30)
        XCTAssertTrue(after.headline.hasSuffix(GreenGates.sharedWallNote), after.headline)
        XCTAssertEqual(after.headline.components(separatedBy: GreenGates.sharedWallNote).count - 1, 1)
        XCTAssertFalse(after.headline.contains(SafetyRules.noLowerSpotStep))
    }

    // MARK: - Words

    func testNoGreenTextForStructuralReasonsOnly() {
        for reason in [GreenGates.basementReason, GreenGates.manyRoomsReason] {
            let t = SafetyRules.noGreenText(houseBlock: reason)
            XCTAssertEqual(t, "\(reason) The map still shows where High risk is. Keep working CO alarms on.")
            noOkWords(t)
        }
        XCTAssertEqual(SafetyRules.noGreenText(houseBlock: GreenGates.garageUnansweredReason),
                       "\(GreenGates.garageUnansweredReason) Keep working CO alarms on.")
    }

    func testNewStringsAreCalmAndKeepTheAlarmLine() {
        for s in [SafetyRules.noGreenHomeAdvice, SafetyRules.noGreenHomeAdviceUnder20ft,
                  GreenGates.brokenTooLittleFloor, GreenGates.brokenTooMuchFloor] { noOkWords(s) }
        XCTAssertTrue(SafetyRules.noGreenHomeAdvice.hasSuffix("Keep a CO alarm on."))
        XCTAssertTrue(SafetyRules.noGreenHomeAdviceUnder20ft.hasSuffix("Keep a CO alarm on."))
        XCTAssertTrue(SafetyRules.noGreenHomeAdvice.contains("at least 20 ft"))
        XCTAssertTrue(SafetyRules.noGreenHomeAdviceUnder20ft.contains("at least 20 ft"))
        XCTAssertEqual(GreenGates.brokenTooLittleFloor, "less than about 215 sq ft of floor")
        XCTAssertEqual(GreenGates.brokenTooMuchFloor, "more than about 10,800 sq ft of floor")
        XCTAssertEqual(Int((20 * 10.7639).rounded()), 215)
        XCTAssertEqual(Int((1000 * 10.7639 / 100).rounded()) * 100, 10_800)
    }

    // MARK: - With the real model

    /// The real model on a basement house: levels and zone are what they always were, and every
    /// Warning that is not about the openings ends with the new words.
    func testRealModelBasementHouse() throws {
        let m: CoreMLPredictor
        do { m = try CoreMLParityTests.predictor.get().0 } catch { throw XCTSkip("GenSpotCO model not available: \(error)") }
        var h = HouseModel.demo
        h.hasBasement = true
        let night = Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: 0, indoorTempC: 20)
        for y in [0.0, 6, 20] {
            let spot = GeneratorPlacement(position: CGPoint(x: 0, y: y), exhaustAngle: .pi / 2)
            let raw = m.predict(house: h, generator: spot, weather: night, yearBuilt: .after2000,
                                generatorType: .conventional, generatorSize: .small)
            let d = h.distanceToOutline(from: spot.position)
            let a = PredictionWorkflow.finalAnswer(raw, usingDemoHouse: false, lowerAllowed: true, distanceToOutline: d,
                                                   forecastHourCount: 8, house: h, spot: spot.position)
            XCTAssertNotEqual(a.overall, .lower)
            XCTAssertEqual(a.overall, raw.overall)
            sameLevelsAndNumbers(a, raw)
            if a.overall == .cantTell {
                let ok = a.headline.hasSuffix(SafetyRules.adviceForNoGreenHome(distanceToOutline: d))
                    || a.headline.contains(SafetyRules.confirmOpeningsReason)
                    || a.headline.contains("marked as leading outside")
                    || a.headline.contains(GreenGates.openingsUnansweredReason)
                    || a.headline.contains(GreenGates.openingsNoReason)
                    || a.headline.contains(GreenGates.openingsChangedReason)
                XCTAssertTrue(ok, a.headline)
                XCTAssertTrue(a.headline.hasPrefix(SafetyRules.warningLead))
            } else {
                XCTAssertEqual(a.headline, raw.headline)
            }
        }
    }
}
