import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// WindShadowWordsTests.swift
//
// The words of the downwind (wind-shadow) Warning (WindShadowGate.headline / .advice, used by
// CoreMLPredictor for a spot that only that check kept from Lower risk). Wording only: moving
// farther out on the same side keeps the generator downwind of the house, so that Warning no
// longer says "Move it farther from the house".
//   1. the headline at 20 ft or more: warningLead, the reason once, noLowerSpotStep once, ends
//      "Keep a CO alarm on.", no "Move it farther"
//   2. under 20 ft, or a distance that is not a real number: GreenGates.headline, unchanged
//   3. no new string says "safe", "fine", "ok" or "okay"
//   4. the real model: the four spots of WindShadowGateTests.testClosedWindowTwinStillGetsLowerRisk
//      give exactly WindShadowGate.headline
//   5. the real model on the parity houses (parity_cases.json): every other gate reason still gives
//      GreenGates.headline byte for byte, and levels, rooms, yard map and gate reasons are what they
//      were before this change (parityBefore, made with the code before it)
// The model tests are skipped if the model can't be loaded. Nothing here reads or writes the
// user's files or settings.
final class WindShadowWordsTests: XCTestCase {

    // MARK: - Helpers

    private static let predictor: Result<CoreMLPredictor, Error> = CoreMLParityTests.predictor.map { $0.0 }

    private func model() throws -> CoreMLPredictor {
        do { return try Self.predictor.get() } catch {
            throw XCTSkip("GenSpotCO model not available: \(error)")
        }
    }

    private let year = YearBuilt.y1980to2000
    private let type = GeneratorType.conventional

    private func count(_ s: String, in text: String) -> Int {
        text.components(separatedBy: s).count - 1
    }

    /// Whole words only, any case.
    private func hasWord(_ w: String, in text: String) -> Bool {
        text.lowercased().components(separatedBy: CharacterSet.letters.inverted).contains(w)
    }

    /// The demo house with one window open and confirmed, north measured to 5 degrees (as in
    /// WindShadowGateTests).
    private func oneWindowOpen() -> HouseModel {
        var h = HouseModel.demo
        h.openings[1].isOpen = true
        h.openings[1].openArea = 0.3
        h.openingsConfirmedOpenIDs = h.markedOpenOutsideIDs
        h.northSource = .trueNorth
        h.northAccuracyDeg = 5
        return h
    }

    private func placement(_ p: CGPoint, _ h: HouseModel) -> GeneratorPlacement {
        GeneratorPlacement(position: p, exhaustAngle: HouseModel.awayExhaustAngle(at: p, from: h.bounds))
    }

    // MARK: - 1-3. The words

    func testHeadlineAtTwentyFeetOrMore() {
        for d in [SafetyRules.cpscFloorMeters, SafetyRules.greenMinMeters, 9, 30, 1000] {
            let h = WindShadowGate.headline(distanceToOutline: d)
            XCTAssertTrue(h.hasPrefix(SafetyRules.warningLead), h)
            XCTAssertEqual(count(WindShadowGate.reason, in: h), 1, h)
            XCTAssertEqual(count(SafetyRules.noLowerSpotStep, in: h), 1, h)
            XCTAssertTrue(h.hasSuffix("Keep a CO alarm on."), h)
            XCTAssertFalse(h.contains("Move it farther"), h)
            XCTAssertFalse(h.contains("  "), h)
            XCTAssertEqual(h, "\(SafetyRules.warningLead) \(WindShadowGate.reason) \(WindShadowGate.advice)")
            XCTAssertNotEqual(h, GreenGates.headline(reason: WindShadowGate.reason, distanceToOutline: d))
        }
        XCTAssertTrue(WindShadowGate.advice.contains("Farther out on this side won't change that while one is marked open."))
        XCTAssertTrue(WindShadowGate.advice.hasSuffix("Keep a CO alarm on."))
    }

    func testUnderTwentyFeetOrNotANumberKeepsTheFirmEnding() {
        for d in [3.0, 0, -1, SafetyRules.cpscFloorMeters.nextDown, .nan, .infinity, -.infinity] {
            let h = WindShadowGate.headline(distanceToOutline: d)
            XCTAssertEqual(h, GreenGates.headline(reason: WindShadowGate.reason, distanceToOutline: d), "\(d)")
            XCTAssertTrue(h.hasSuffix(SafetyRules.warningAdviceUnder20ft), "\(d): \(h)")
            XCTAssertFalse(h.contains(WindShadowGate.advice), "\(d)")
            XCTAssertTrue(h.hasPrefix(SafetyRules.warningLead), "\(d)")
        }
    }

    func testNoNewWordSaysSafeFineOrOk() {
        let shown = [WindShadowGate.advice, WindShadowGate.reason]
            + [3.0, 9, .nan].map { WindShadowGate.headline(distanceToOutline: $0) }
        for text in shown {
            XCTAssertFalse(text.lowercased().contains("safe"), text)
            for w in ["fine", "ok", "okay"] { XCTAssertFalse(hasWord(w, in: text), "\(w): \(text)") }
        }
    }

    // MARK: - 4. The real model, the twin spots

    func testTwinSpotsGetTheDownwindHeadline() throws {
        let m = try model()
        let h = oneWindowOpen()
        let w = Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: 12, indoorTempC: 18)
        for p in [CGPoint(x: 0, y: 18.9), CGPoint(x: 0, y: 23.9), CGPoint(x: -17.5, y: 14.9), CGPoint(x: 17.5, y: 14.9)] {
            let a = m.predictRooms(house: h, generator: placement(p, h), weather: w, yearBuilt: year,
                                   generatorType: type, generatorSize: .small)
            let d = h.distanceToOutline(from: p)
            XCTAssertGreaterThanOrEqual(d, SafetyRules.cpscFloorMeters, "spot \(p)")
            XCTAssertEqual(a.overall, .cantTell, "spot \(p)")
            XCTAssertEqual(a.greenGateReason, WindShadowGate.reason, "spot \(p)")
            XCTAssertEqual(a.headline, WindShadowGate.headline(distanceToOutline: d), "spot \(p)")
            XCTAssertFalse(a.headline.contains("Move it farther"), "spot \(p)")
        }
    }

    // MARK: - 5. The real model on the parity houses

    /// One parity house with every home question answered (as the demo house has them), every
    /// opening labelled, the open ones confirmed as marked and north measured to 5 degrees, so the
    /// gates are reachable.
    private func answeredHouse(_ j: FeatureParityTests.JHouse, basement: Bool) -> HouseModel {
        var h = FeatureParityTests.makeHouse(j)
        for i in h.openings.indices { h.openings[i].isLabeled = true }
        h.planNorthDeg = 0
        h.northSource = .trueNorth
        h.northAccuracyDeg = 5
        h.attachedGarage = !h.garageRects.isEmpty
        h.wholeHomeInPlan = .yes
        h.hasBasement = basement
        h.openingsAsMarked = true
        h.openingsConfirmedOpenIDs = h.markedOpenOutsideIDs
        return h
    }

    private func letter(_ l: RiskLevel) -> String {
        switch l {
        case .higher: return "R"
        case .cantTell: return "Y"
        case .lower: return "G"
        }
    }

    private func gateLetter(_ r: String?) -> String {
        guard let r = r else { return "-" }
        if r == WindShadowGate.reason { return "w" }
        if r == GreenGates.indoorTempReason { return "t" }
        if r == GreenGates.windShiftReason { return "s" }
        if r == GreenGates.basementReason { return "b" }
        return "o"
    }

    /// Levels, rooms, yard map and gate reasons of each parity house, worked out with the code
    /// BEFORE this change (Dec 18 2026, Linux check, real model trees) by this same test: one
    /// line per house, one "|" group per spot (the case's own spot, then 15 m past the building to
    /// the north, east, south and west of the plan). Per run: spot level, room levels (in answer
    /// order), gate (- none, w downwind, t indoor temperature, s wind shift, b basement, o other).
    /// Runs per spot: the case's own weather, then 3 m/s from N, E, S, W (indoor 18 C), each at
    /// Not sure and Small; then the same five weathers with a basement (Small). Last the yard map
    /// (Small, 3 m/s from the north, 3 m squares) as High risk / Warning / Lower risk counts.
    static let parityBefore: [String] = [
        "RRRRRR- RRRRRR- RRRYYY- RRRYYY- YYYYYY- YYYYYY- RRRRRR- RRRRRR- YYYYYY- YYYYYY- RRRRRR- RRRYYY- YYYYYY- RRRRRR- YYYYYY- | YYYYYY- YYYYYYt RRRRRR- YYYYYY- YYYYYY- GGGGGG- YYYYYY- GGGGGG- YYYYYYs GGGGGG- YYYYYYb YYYYYY- YYYYYYb YYYYYYb YYYYYYb | GGGGGG- GGGGGG- YYYYYYs GGGGGG- RRRRRR- YYYYYY- YYYYYYs GGGGGG- YYYYYYs GGGGGG- YYYYYYb YYYYYYb YYYYYY- YYYYYYb YYYYYYb | RRRRYY- YYYYYY- YYYYYY- GGGGGG- YYYYYY- GGGGGG- RRRRRR- YYYYYY- YYYYYY- GGGGGG- YYYYYY- YYYYYYb YYYYYYb YYYYYY- YYYYYYb | YYYYYY- YYYYYY- YYYYYY- GGGGGG- YYYYYYs GGGGGG- YYYYYYs GGGGGG- RRRRRR- YYYYYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb YYYYYY- | map 42/147/84",
        "RRRRRR- RRRRRR- YYYYYY- YYYYYY- YYYYYY- YYYYYY- YYYYYY- YYYYYY- RRRRRR- RRRRRR- RRRRRR- YYYYYY- YYYYYY- YYYYYY- RRRRRR- | YYYYYYs GGGGGG- RRRRRR- RRRRYY- YYYYYYs YYYYYYw YYYYYYw YYYYYYw YYYYYYs GGGGGG- YYYYYYb RRRRYY- YYYYYYb YYYYYYb YYYYYYb | YYYYYYw YYYYYYw YYYYYYw YYYYYYw RRRRRR- YYYYYY- YYYYYYs YYYYYYw YYYYYYw YYYYYYw YYYYYYb YYYYYYb YYYYYY- YYYYYYb YYYYYYb | YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYYs YYYYYYw RRRRYY- YYYYYY- YYYYYYs YYYYYYw YYYYYYb YYYYYYb YYYYYYb YYYYYY- YYYYYYb | RRRRRR- YYYYYY- YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYYw RRRRRR- YYYYYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb YYYYYY- | map 30/232/11",
        "RRRRRR- RRRRRR- YYYYYY- YYYYYY- RRRRRR- RRRRRR- RRRRYY- RRRRYY- RRRYYY- RRRYYY- RRRRRR- YYYYYY- RRRRRR- RRRRYY- RRRYYY- | RRYYYY- YYYYYY- RRRRRR- YYYYYY- YYYYYYs YYYYYYw YYYYYYw YYYYYYw YYYYYYs GGGGGG- YYYYYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb | RRRRRR- RRRYYY- YYYYYYw YYYYYYw RRRRRR- RRYYYY- YYYYYYs YYYYYYw YYYYYYw YYYYYYw RRRYYY- YYYYYYb RRYYYY- YYYYYYb YYYYYYb | RRYYYY- YYYYYY- YYYYYYw YYYYYYw YYYYYYs YYYYYYw RRRRRR- YYYYYY- YYYYYYs YYYYYYw YYYYYY- YYYYYYb YYYYYYb YYYYYY- YYYYYYb | YYYYYY- YYYYYYs YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYYw RRRRRR- YYYYYY- YYYYYYb YYYYYYb YYYYYYb YYYYYYb YYYYYY- | map 28/234/11",
        "RR- YY- RR- YY- YYw YYw YYw YYw YYw YYw YY- YY- YYb YYb YYb | RR- YY- RR- RR- YY- YYw YYw YYw YY- YYw YY- RR- YYb YYb YYb | YYw YYw YYw YYw RR- RR- YYs YYw YYw YYw YYb YYb RR- YYb YYb | YYw YYw YYw YYw YYs YYw RR- RR- YYs YYw YYb YYb YYb RR- YYb | YYw YYw YYw YYw YYw YYw YYs YYw RR- RR- YYb YYb YYb YYb RR- | map 33/199/2",
        "RR- RR- RR- RR- RR- RR- RR- RR- RR- RR- RR- RR- RR- RR- RR- | RR- YY- RR- RR- YY- YYw YY- YYw YYs YYw YY- RR- YYb YYb YYb | YY- YY- YYw YYw RR- YY- YYs YYw YYw YYw YY- YYb YY- YYb YYb | YYw YYw YYw YYw YYs YYw RR- RR- YYw YYw YYb YYb YYb RR- YYb | YYw YYw YYw YYw YYw YYw YYs YYw RR- RR- YYb YYb YYb YYb RR- | map 39/222/3",
        "YY- YY- YY- YY- YY- YY- YY- YY- RR- RR- YY- YY- YY- YY- RR- | YY- YY- RR- RR- YYs YYw YY- YYw YY- YYw YY- RR- YYb YYb YYb | YYw YYw YYw YYw RR- RR- YYs YYw YYw YYw YYb YYb RR- YYb YYb | YYw YYw YYw YYw YYw YYw RR- RR- YYs YYw YYb YYb YYb RR- YYb | YY- YY- YYw YYw YYw YYw YYs YYw RR- YY- YY- YYb YYb YYb YY- | map 38/239/5",
        "RRRRR- RRRRR- RRRRR- RRRRR- YYYYY- YYYYY- RRRRR- YYYYY- YYYYY- YYYYY- RRRRR- RRRRR- YYYYY- YYYYY- YYYYY- | YYYYY- YYYYYw RRRRR- YYYYY- YYYYYs YYYYYw YYYYYw YYYYYw YYYYYs YYYYYw YYYYYb YYYYY- YYYYYb YYYYYb YYYYYb | YYYYY- YYYYYs YYYYYs YYYYYw RRRRR- YYYYY- YYYYYs YYYYYw YYYYYw YYYYYw YYYYYb YYYYYb YYYYY- YYYYYb YYYYYb | RRRRR- YYYYY- YYYYYw YYYYYw YYYYYs YYYYYw RRRRR- YYYYY- YYYYYs YYYYYw YYYYY- YYYYYb YYYYYb YYYYY- YYYYYb | YYYYYw YYYYYw YYYYYs YYYYYw YYYYYw YYYYYw YYYYYs YYYYYw RRRRY- YYYYY- YYYYYb YYYYYb YYYYYb YYYYYb YYYYY- | map 19/215/3",
        "RRRRRRRRRR- RRRRRRRRRR- YYYYYYYYYY- YYYYYYYYYY- RRRRRRRRRR- RRRRRYYYYY- YYYYYYYYYY- YYYYYYYYYY- YYYYYYYYYY- YYYYYYYYYY- RRRRRRRRRR- YYYYYYYYYY- RRRRRYYYYY- YYYYYYYYYY- YYYYYYYYYY- | YYYYYYYYYY- YYYYYYYYYY- RRRRYYYYYY- YYYYYYYYYY- YYYYYYYYYYs GGGGGGGGGG- YYYYYYYYYYw YYYYYYYYYYw YYYYYYYYYYs GGGGGGGGGG- YYYYYYYYYY- YYYYYYYYYY- YYYYYYYYYYb YYYYYYYYYYb YYYYYYYYYYb | RRRRRRRRYY- YYYYYYYYYY- YYYYYYYYYYw YYYYYYYYYYw RRRRRRRRRY- YYYYYYYYYY- YYYYYYYYYYw YYYYYYYYYYw YYYYYYYYYYw YYYYYYYYYYw YYYYYYYYYY- YYYYYYYYYYb YYYYYYYYYY- YYYYYYYYYYb YYYYYYYYYYb | YYYYYYYYYYs YYYYYYYYYYs YYYYYYYYYYw YYYYYYYYYYw YYYYYYYYYYs GGGGGGGGGG- RRRRRRRRRY- YYYYYYYYYY- YYYYYYYYYYs GGGGGGGGGG- YYYYYYYYYYb YYYYYYYYYYb YYYYYYYYYYb YYYYYYYYYY- YYYYYYYYYYb | YYYYYYYYYY- YYYYYYYYYYw YYYYYYYYYYw YYYYYYYYYYw YYYYYYYYYYw YYYYYYYYYYw YYYYYYYYYYw YYYYYYYYYYw RRRRRRRRRY- YYYYYYYYYY- YYYYYYYYYYb YYYYYYYYYYb YYYYYYYYYYb YYYYYYYYYYb YYYYYYYYYY- | map 33/262/13",
        "RRY- RRY- YYY- YYY- RRR- RRR- RRY- YYY- YYY- YYY- RRY- YYY- RRR- YYY- YYY- | YYY- YYY- RRR- YYY- YYYw YYYw YYYw YYYw YYYs YYYw YYY- YYY- YYYb YYYb YYYb | YYYw YYYw YYYw YYYw RRR- RRY- YYYw YYYw YYYw YYYw YYYb YYYb RRY- YYYb YYYb | YYYw YYYw YYYw YYYw YYYw YYYw RRR- RRY- YYYs YYYw YYYb YYYb YYYb RRY- YYYb | YYY- YYY- YYYw YYYw YYYw YYYw YYYw YYYw RRR- YYY- YYY- YYYb YYYb YYYb YYY- | map 36/225/5",
        "RRRYYY- YYYYYY- RRRYYY- YYYYYY- YYYYYY- YYYYYY- RRRRRR- RRRRRR- YYYYYY- YYYYYYs YYYYYY- YYYYYY- YYYYYY- RRRRRR- YYYYYYb | RRRRRR- YYYYYY- RRRRRR- YYYYYY- YYYYYYs YYYYYYw YYYYYYw YYYYYYw YYYYYYs GGGGGG- YYYYYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb | YYYYYYw YYYYYYw YYYYYYs YYYYYYw RRRRRR- YYYYYY- YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYYb YYYYYYb YYYYYY- YYYYYYb YYYYYYb | YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYYs YYYYYYw RRRRRR- RRRYYY- YYYYYYs YYYYYYw YYYYYYb YYYYYYb YYYYYYb RRRYYY- YYYYYYb | YYYYYYw YYYYYYw YYYYYYs YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYYw RRRRRR- YYYYYY- YYYYYYb YYYYYYb YYYYYYb YYYYYYb YYYYYY- | map 47/224/2",
        "RRRRRR- RRRRRR- RRRRRR- RRRRRR- YYYYYY- YYYYYY- RRRRYY- RRRRYY- RRYYYY- YYYYYY- RRRRRR- RRRRRR- YYYYYY- RRRRYY- YYYYYY- | RRRRYY- YYYYYY- RRRRRR- YYYYYY- YYYYYY- GGGGGG- YYYYYY- GGGGGG- YYYYYYs GGGGGG- YYYYYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb | RRYYYY- YYYYYY- YYYYYYs GGGGGG- RRRRRR- YYYYYY- YYYYYYs GGGGGG- YYYYYYs GGGGGG- YYYYYY- YYYYYYb YYYYYY- YYYYYYb YYYYYYb | YYYYYY- YYYYYY- YYYYYY- GGGGGG- YYYYYY- GGGGGG- RRRRRR- YYYYYY- YYYYYY- GGGGGG- YYYYYY- YYYYYYb YYYYYYb YYYYYY- YYYYYYb | RRYYYY- YYYYYY- YYYYYY- GGGGGG- YYYYYYs GGGGGG- YYYYYYs GGGGGG- RRRRRR- YYYYYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb YYYYYY- | map 42/147/84",
        "RRRRRR- RRRRRR- RRRRRR- RRRRRR- RRRRRR- RRRRRR- RRRRRR- RRRRRR- RRRRRR- RRRRRR- RRRRRR- RRRRRR- RRRRRR- RRRRRR- RRRRRR- | GGGGGG- GGGGGG- RRRRRR- YYYYYY- YYYYYY- GGGGGG- YYYYYY- GGGGGG- YYYYYYs GGGGGG- YYYYYYb YYYYYY- YYYYYYb YYYYYYb YYYYYYb | GGGGGG- GGGGGG- YYYYYYs GGGGGG- RRRRRR- YYYYYY- YYYYYYs GGGGGG- YYYYYYs GGGGGG- YYYYYYb YYYYYYb YYYYYY- YYYYYYb YYYYYYb | YYYYYY- YYYYYY- YYYYYY- GGGGGG- YYYYYY- GGGGGG- RRRRRR- YYYYYY- YYYYYY- GGGGGG- YYYYYY- YYYYYYb YYYYYYb YYYYYY- YYYYYYb | YYYYYY- YYYYYY- YYYYYY- GGGGGG- YYYYYYs GGGGGG- YYYYYYs GGGGGG- RRRRRR- YYYYYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb YYYYYY- | map 42/147/84",
        "RRRYY- YYYYY- YYYYY- YYYYY- YYYYY- YYYYY- RRRRY- RRRYY- YYYYY- YYYYY- YYYYY- YYYYY- YYYYY- RRRYY- YYYYY- | YYYYYw YYYYYw RRRRR- RRRYY- YYYYYs GGGGG- YYYYYs YYYYYw YYYYYs YYYYYs YYYYYb RRRYY- YYYYYb YYYYYb YYYYYb | YYYYYw YYYYYw YYYYYs YYYYYw RRRRR- RRRYY- YYYYYs YYYYYw YYYYYw YYYYYw YYYYYb YYYYYb RRRYY- YYYYYb YYYYYb | YYYYY- YYYYYs YYYYYs YYYYYw YYYYYs GGGGG- RRRRR- RRRYY- YYYYY- YYYYYs YYYYYb YYYYYb YYYYYb RRRYY- YYYYYb | RRYYY- YYYYY- YYYYYw YYYYYw YYYYYw YYYYYw YYYYYw YYYYYw RRRRR- YYYYY- YYYYY- YYYYYb YYYYYb YYYYYb YYYYY- | map 40/217/4",
        "RRRRRYY- RRRYYYY- YYYYYYYw YYYYYYYw YYYYYYY- YYYYYYYs RRRRYYY- YYYYYYY- YYYYYYYw YYYYYYYw RRRYYYY- YYYYYYYb YYYYYYYb YYYYYYY- YYYYYYYb | YYYYYYY- YYYYYYYs RRRRRRR- YYYYYYY- YYYYYYYs YYYYYYYw YYYYYYYw YYYYYYYw YYYYYYYs YYYYYYYw YYYYYYYb YYYYYYY- YYYYYYYb YYYYYYYb YYYYYYYb | RRRRRRR- RRRYYYY- YYYYYYYs YYYYYYYw RRRRRRR- YYYYYYY- YYYYYYYs YYYYYYYw YYYYYYYw YYYYYYYw RRRYYYY- YYYYYYYb YYYYYYY- YYYYYYYb YYYYYYYb | RRRRRYY- RRYYYYY- YYYYYYYw YYYYYYYw YYYYYYYs YYYYYYYw RRRRRRR- RRYYYYY- YYYYYYYs YYYYYYYw RRYYYYY- YYYYYYYb YYYYYYYb RRYYYYY- YYYYYYYb | YYYYYYY- YYYYYYY- YYYYYYYs YYYYYYYw YYYYYYYw YYYYYYYw YYYYYYYs YYYYYYYw RRRRRRR- YYYYYYY- YYYYYYY- YYYYYYYb YYYYYYYb YYYYYYYb YYYYYYY- | map 50/238/3",
        "RRR- RRY- YYY- YYY- YYY- YYY- RRR- RRR- YYY- YYY- RRY- YYY- YYY- RRR- YYY- | YYYw YYYw RRR- RRR- YYYw YYYw YYYw YYYw YYYs YYYw YYYb RRR- YYYb YYYb YYYb | YYY- YYYs YYYs YYYw RRR- RRR- YYYs YYYw YYYw YYYw YYYb YYYb RRR- YYYb YYYb | YYY- YYY- YYYw YYYw YYYw YYYw RRR- RRR- YYY- YYYw YYY- YYYb YYYb RRR- YYYb | YYYw YYYw YYYs YYYw YYYw YYYw YYYs YYYw RRR- RRY- YYYb YYYb YYYb YYYb RRY- | map 33/212/4",
        "GGGG- GGGG- RRRR- YYYY- YYYYs YYYYw YYYYw YYYYw YYYYw YYYYw YYYYb YYYY- YYYYb YYYYb YYYYb | GGGG- GGGG- RRRR- RRYY- YYYYs YYYYw YYYYw YYYYw YYYYw YYYYw YYYYb RRYY- YYYYb YYYYb YYYYb | YYYYw YYYYw YYYYw YYYYw RRRR- YYYY- YYYYs YYYYw YYYYw YYYYw YYYYb YYYYb YYYY- YYYYb YYYYb | YYYYw YYYYw YYYYw YYYYw YYYYw YYYYw RRRR- YYYY- YYYYw YYYYw YYYYb YYYYb YYYYb YYYY- YYYYb | YYYY- YYYY- YYYYs YYYYw YYYYw YYYYw YYYYs YYYYw RRRR- RRYY- YYYY- YYYYb YYYYb YYYYb RRYY- | map 28/245/10",
        "YYYYY- YYYYY- YYYYY- YYYYY- YYYYYw YYYYYw YYYYYw YYYYYw RRRRY- YYYYY- YYYYY- YYYYY- YYYYYb YYYYYb YYYYY- | RRRYY- YYYYY- RRRRR- RRRYY- YYYYYw YYYYYw YYYYYw YYYYYw YYYYYw YYYYYw YYYYY- RRRYY- YYYYYb YYYYYb YYYYYb | YYYYYw YYYYYw YYYYYw YYYYYw RRRRR- RRRYY- YYYYYw YYYYYw YYYYYw YYYYYw YYYYYb YYYYYb RRRYY- YYYYYb YYYYYb | YYYYYw YYYYYw YYYYYw YYYYYw YYYYYw YYYYYw RRRRR- RRYYY- YYYYYw YYYYYw YYYYYb YYYYYb YYYYYb RRYYY- YYYYYb | YYYYYs GGGGG- YYYYYw YYYYYw YYYYYw YYYYYw YYYYYw YYYYYw RRRRR- RRYYY- YYYYYb YYYYYb YYYYYb YYYYYb RRYYY- | map 28/201/7",
        "RRRY- YYYY- YYYYw YYYYw YYYYw YYYYw YYYY- YYYY- YYYY- YYYY- YYYY- YYYYb YYYYb YYYY- YYYY- | YYYY- YYYYs RRRR- RRRR- YYYYs YYYYw YYYYs YYYYw YYYYs YYYYw YYYYb RRRR- YYYYb YYYYb YYYYb | YYYYw YYYYw YYYYw YYYYw RRRR- RRYY- YYYYs YYYYw YYYYw YYYYw YYYYb YYYYb RRYY- YYYYb YYYYb | YYYY- YYYYs YYYYw YYYYw YYYYs YYYYw RRRR- RRRY- YYYYs YYYYw YYYYb YYYYb YYYYb RRRY- YYYYb | RRRR- RRYY- YYYYw YYYYw YYYYw YYYYw YYYYs YYYYw RRRR- RRYY- RRYY- YYYYb YYYYb YYYYb RRYY- | map 36/195/3",
        "YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- RRRY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- | RRRY- YYYY- RRRR- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- | YYYY- YYYY- YYYY- YYYY- RRRR- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- | YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- RRRR- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- | YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- RRRR- YYYY- YYYY- YYYY- YYYY- YYYY- YYYY- | map 0/0/0",
        "YYYYYYYYY- YYYYYYYYY- RRYYYYYYY- YYYYYYYYY- RRRRYYYYY- YYYYYYYYY- RRRRRYYYY- RRYYYYYYY- YYYYYYYYY- YYYYYYYYY- YYYYYYYYY- YYYYYYYYY- YYYYYYYYY- RRYYYYYYY- YYYYYYYYY- | YYYYYYYYYw YYYYYYYYYw RRRRRRRRR- YYYYYYYYY- YYYYYYYYY- YYYYYYYYYs YYYYYYYYY- YYYYYYYYYw YYYYYYYYYs YYYYYYYYYw YYYYYYYYYb YYYYYYYYY- YYYYYYYYYb YYYYYYYYYb YYYYYYYYYb | YYYYYYYYY- YYYYYYYYY- YYYYYYYYYw YYYYYYYYYw RRRYYYYYY- YYYYYYYYY- YYYYYYYYYw YYYYYYYYYw YYYYYYYYYw YYYYYYYYYw YYYYYYYYY- YYYYYYYYYb YYYYYYYYY- YYYYYYYYYb YYYYYYYYYb | YYYYYYYYY- YYYYYYYYYs YYYYYYYYYw YYYYYYYYYw YYYYYYYYYs YYYYYYYYYs RRRRRYYYY- YYYYYYYYY- YYYYYYYYYs YYYYYYYYYw YYYYYYYYYb YYYYYYYYYb YYYYYYYYYb YYYYYYYYY- YYYYYYYYYb | YYYYYYYYYw YYYYYYYYYw YYYYYYYYYw YYYYYYYYYw YYYYYYYYYw YYYYYYYYYw YYYYYYYYYs YYYYYYYYYw RRRRRRRRR- RRYYYYYYY- YYYYYYYYYb YYYYYYYYYb YYYYYYYYYb YYYYYYYYYb RRYYYYYYY- | map 37/265/16",
        "RRRRRR- RRRRRY- YYYYYY- YYYYYY- YYYYYY- YYYYYY- RRRRRR- RRRRRR- YYYYYY- YYYYYY- RRRRRY- YYYYYY- YYYYYY- RRRRRR- YYYYYY- | YYYYYY- YYYYYYs RRRRRR- RRRRYY- YYYYYYs YYYYYYw YYYYYY- YYYYYYw YYYYYYs GGGGGG- YYYYYYb RRRRYY- YYYYYYb YYYYYYb YYYYYYb | YYYYYYw YYYYYYw YYYYYYw YYYYYYw RRRRRR- RRYYYY- YYYYYYs YYYYYYw YYYYYYw YYYYYYw YYYYYYb YYYYYYb RRYYYY- YYYYYYb YYYYYYb | RRRRYY- YYYYYY- YYYYYYw YYYYYYw YYYYYYs YYYYYYw RRRRRR- YYYYYY- YYYYYYs YYYYYYw YYYYYY- YYYYYYb YYYYYYb YYYYYY- YYYYYYb | YYYYYY- YYYYYY- YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYYs YYYYYYw RRRRRR- YYYYYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb YYYYYY- | map 34/229/10",
        "RRRRRR- RRRRRR- RRRYYY- YYYYYY- RRRRRR- RRRRRR- YYYYYY- YYYYYY- RRRYYY- RRRYYY- RRRRRR- YYYYYY- RRRRRR- YYYYYY- RRRYYY- | YYYYYYs GGGGGG- RRRRRR- YYYYYY- YYYYYY- GGGGGG- YYYYYY- GGGGGG- YYYYYYs GGGGGG- YYYYYYb YYYYYY- YYYYYYb YYYYYYb YYYYYYb | RRRRRR- YYYYYY- YYYYYYs GGGGGG- RRRRRR- YYYYYY- YYYYYYs GGGGGG- YYYYYYs GGGGGG- YYYYYY- YYYYYYb YYYYYY- YYYYYYb YYYYYYb | YYYYYYs GGGGGG- YYYYYY- GGGGGG- YYYYYY- GGGGGG- RRRRRR- YYYYYY- YYYYYY- GGGGGG- YYYYYYb YYYYYYb YYYYYYb YYYYYY- YYYYYYb | GGGGGG- GGGGGG- YYYYYY- GGGGGG- YYYYYYs GGGGGG- YYYYYYs GGGGGG- RRRRRR- YYYYYY- YYYYYYb YYYYYYb YYYYYYb YYYYYYb YYYYYY- | map 42/147/84",
        "RRRRRR- RRRRRR- YYYYYY- YYYYYY- RRRYYY- RRRYYY- RRRRYY- YYYYYY- RRRRRR- RRRRRR- RRRRRR- YYYYYY- RRRYYY- YYYYYY- RRRRRR- | YYYYYY- YYYYYY- RRRRRR- YYYYYY- YYYYYY- GGGGGG- YYYYYY- GGGGGG- YYYYYYs GGGGGG- YYYYYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb | YYYYYY- GGGGGG- YYYYYYs GGGGGG- RRRRRR- YYYYYY- YYYYYYs GGGGGG- YYYYYYs GGGGGG- YYYYYYb YYYYYYb YYYYYY- YYYYYYb YYYYYYb | YYYYYY- YYYYYY- YYYYYY- GGGGGG- YYYYYY- GGGGGG- RRRRRR- YYYYYY- YYYYYY- GGGGGG- YYYYYY- YYYYYYb YYYYYYb YYYYYY- YYYYYYb | RRRRYY- YYYYYY- YYYYYY- GGGGGG- YYYYYYs GGGGGG- YYYYYYs GGGGGG- RRRRRR- YYYYYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb YYYYYY- | map 42/147/84",
        "RR- RR- RR- YY- RR- YY- RR- RR- YY- YY- RR- YY- YY- RR- YY- | YYw YYw RR- RR- YY- YYw YYw YYw YY- YYw YYb RR- YYb YYb YYb | YYs YYw YYw YYw RR- RR- YYs YYw YYw YYw YYb YYb RR- YYb YYb | RR- YY- YYw YYw YYs YYw RR- RR- YYs YYw YY- YYb YYb RR- YYb | YYs YYw YYw YYw YYw YYw YYs YYw RR- RR- YYb YYb YYb YYb RR- | map 33/199/2",
        "RRRYYY- RRRYYY- RRRYYY- RRRYYY- YYYYYY- YYYYYY- RRRRRR- RRRRRR- YYYYYY- YYYYYY- RRRYYY- RRRYYY- YYYYYY- RRRRRR- YYYYYY- | RRRRRR- YYYYYY- RRRRRR- YYYYYY- YYYYYYs YYYYYYw YYYYYYw YYYYYYw YYYYYYs GGGGGG- YYYYYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb | YYYYYYs YYYYYYw YYYYYYs YYYYYYw RRRRRR- RRYYYY- YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYYb YYYYYYb RRYYYY- YYYYYYb YYYYYYb | YYYYYY- YYYYYYw YYYYYY- YYYYYYw YYYYYYs YYYYYYw RRRRRR- RRRYYY- YYYYYYs YYYYYYw YYYYYYb YYYYYYb YYYYYYb RRRYYY- YYYYYYb | YYYYYYs YYYYYYw YYYYYYs YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYYw RRRRRR- YYYYYY- YYYYYYb YYYYYYb YYYYYYb YYYYYYb YYYYYY- | map 46/225/2",
        "RRRRRR- RRRRRR- RRRRRR- RRRRRR- YYYYYY- YYYYYY- YYYYYY- YYYYYY- YYYYYY- YYYYYY- RRRRRR- RRRRRR- YYYYYY- YYYYYY- YYYYYY- | RRRRRR- RRRRYY- RRRRRR- YYYYYY- YYYYYYs YYYYYYw YYYYYYw YYYYYYw YYYYYYs GGGGGG- RRRRYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb | RRRYYY- YYYYYY- YYYYYYs YYYYYYw RRRRRR- RRYYYY- YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYY- YYYYYYb RRYYYY- YYYYYYb YYYYYYb | YYYYYY- YYYYYY- YYYYYY- YYYYYYw YYYYYYs YYYYYYw RRRRRR- RRRYYY- YYYYYYs YYYYYYw YYYYYY- YYYYYYb YYYYYYb RRRYYY- YYYYYYb | RRRYYY- YYYYYY- YYYYYYs YYYYYYw YYYYYYw YYYYYYw YYYYYYw YYYYYYw RRRRRR- YYYYYY- YYYYYY- YYYYYYb YYYYYYb YYYYYYb YYYYYY- | map 46/225/2",
    ]

    func testParityHousesOnlyHeadlinesFollowTheRule() throws {
        var m = try model()
        m.zoneStep = 3
        let data = try FeatureParityTests.loadCases()
        var lines: [String] = []
        var seen: [String: Int] = [:]
        var squares = 0
        for c in data.houseCases {
            let plain = answeredHouse(c.house, basement: false)
            let basement = answeredHouse(c.house, basement: true)
            // The case's own spot, then 15 m past the building on each side (exhaust away).
            let b = plain.buildingBounds
            let far = [CGPoint(x: b.midX, y: b.minY - 15), CGPoint(x: b.maxX + 15, y: b.midY),
                       CGPoint(x: b.midX, y: b.maxY + 15), CGPoint(x: b.minX - 15, y: b.midY)]
            let spots = [GeneratorPlacement(position: CGPoint(x: c.generator.position[0], y: c.generator.position[1]),
                                            exhaustAngle: c.generator.exhaustAngle)]
                + far.map { placement($0, plain) }
            let own = Weather(windSpeed: c.weather.windSpeed, windFromDegrees: c.weather.windFromDegrees,
                              outdoorTempC: c.weather.outdoorTempC, indoorTempC: c.weather.indoorTempC)
            let weathers = [own] + [0.0, 90, 180, 270].map {
                Weather(windSpeed: 3, windFromDegrees: $0, outdoorTempC: 12, indoorTempC: 18)
            }
            var parts: [String] = []
            for g in spots {
                var runs: [(HouseModel, Weather, GeneratorSize)] = []
                for w in weathers { for s in [GeneratorSize.unknown, .small] { runs.append((plain, w, s)) } }
                for w in weathers { runs.append((basement, w, .small)) }
                var spot: [String] = []
                for (h, w, s) in runs {
                    let a = m.predictRooms(house: h, generator: g, weather: w, yearBuilt: year,
                                           generatorType: type, generatorSize: s)
                    let tag = "\(c.name), spot \(g.position), wind \(w.windSpeed) from \(w.windFromDegrees), \(s.rawValue), basement \(h.hasBasement == true)"
                    XCTAssertFalse(a.didNotRun, tag)
                    checkHeadline(a, distance: h.distanceToOutline(from: g.position), tag: tag)
                    let k = gateLetter(a.greenGateReason)
                    seen[k, default: 0] += 1
                    spot.append("\(letter(a.overall))\(a.rooms.map { letter($0.level) }.joined())\(k)")
                }
                parts.append(spot.joined(separator: " "))
            }
            // The yard map: Small, wind 3 m/s from the north, from the case's own spot.
            let z = m.predict(house: plain, generator: spots[0], weather: weathers[1], yearBuilt: year,
                              generatorType: type, generatorSize: .small)
            checkHeadline(z, distance: plain.distanceToOutline(from: spots[0].position), tag: "\(c.name), map run")
            squares += z.zone.count
            let n = { (l: RiskLevel) in z.zone.filter { $0.level == l }.count }
            parts.append("map \(n(.higher))/\(n(.cantTell))/\(n(.lower))")
            lines.append(parts.joined(separator: " | "))
        }
        // Each named gate is reached at least once, so this can't pass by checking nothing.
        for k in ["w", "t", "s", "b", "-"] { XCTAssertGreaterThan(seen[k] ?? 0, 0, "gate \(k) never reached") }
        XCTAssertGreaterThan(squares, 0, "no yard map square checked")

        if Self.parityBefore.isEmpty {
            print("WindShadowWordsTests parity lines:\n" + lines.map { "        \"\($0)\"," }.joined(separator: "\n"))
            print("WindShadowWordsTests gates seen: \(seen)")
            XCTFail("parityBefore is empty")
            return
        }
        XCTAssertEqual(lines.count, Self.parityBefore.count)
        for (i, (got, want)) in zip(lines, Self.parityBefore).enumerated() {
            XCTAssertEqual(got, want, "\(data.houseCases[i].name): levels, rooms, map or gate changed")
        }
    }

    /// A Warning that a gate caused has that gate's headline: the downwind one its own, every
    /// other one GreenGates.headline byte for byte.
    private func checkHeadline(_ a: Prediction, distance d: Double, tag: String) {
        guard a.overall == .cantTell, let r = a.greenGateReason else {
            XCTAssertFalse(a.headline.contains(WindShadowGate.advice), tag)
            return
        }
        if r == WindShadowGate.reason {
            XCTAssertEqual(a.headline, WindShadowGate.headline(distanceToOutline: d), tag)
        } else {
            XCTAssertEqual(a.headline, GreenGates.headline(reason: r, distanceToOutline: d), tag)
        }
        XCTAssertFalse(a.headline.lowercased().contains("safe"), tag)
    }
}
