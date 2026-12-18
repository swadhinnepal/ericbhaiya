import XCTest
import Foundation
import CoreGraphics
@testable import GenSpot

// F1ITests.swift
//
// F1-I (Dec 18): the wind-shadow check on "How Heme's AI works" (HemeFacts), its reason in
// GreenGates.allReasons, and lengths shown and spoken in feet (ShownFeet, in SharedWalls.swift).
// Pure strings and a small in-memory plan: no AppState, no user data.

final class F1ITests: XCTestCase {

    // MARK: - "How Heme's AI works", WHERE IT WAS WRONG

    func testWrongSectionKeepsTheMissesAndAddsTheCheck() {
        let lines = HemeFacts.wrongLines
        // The honest account of the 2 misses stays, first.
        XCTAssertEqual(lines.first, HemeFacts.wrongCount)
        XCTAssertTrue(HemeFacts.wrongCount.contains("20,736"))
        XCTAssertTrue(lines.contains(HemeFacts.wrongNumbers))
        XCTAssertTrue(lines.contains(HemeFacts.wrongLimit))
        // Where: downwind of the house with a window or door open.
        XCTAssertTrue(HemeFacts.wrongWhere.contains("downwind of the house"))
        XCTAssertTrue(HemeFacts.wrongWhere.contains("window or door open"))
        XCTAssertTrue(HemeFacts.wrongWhere.contains("26 to 28 ft"))
        // The check: Warning now, none at 9 ppm or more got Lower risk (wind_shadow/results.json).
        XCTAssertTrue(lines.contains(HemeFacts.wrongFixed))
        XCTAssertTrue(HemeFacts.wrongFixed.contains("Warning"))
        XCTAssertTrue(HemeFacts.wrongFixed.contains("9 ppm or more"))
        XCTAssertTrue(HemeFacts.wrongFixed.contains("Lower risk"))
        // The caveat: added after the misses, simulations only, and it costs Lower risk.
        XCTAssertTrue(lines.contains(HemeFacts.wrongCaveat))
        XCTAssertTrue(HemeFacts.wrongCaveat.contains("after these misses"))
        XCTAssertTrue(HemeFacts.wrongCaveat.contains("only in simulations"))
        XCTAssertTrue(HemeFacts.wrongCaveat.contains("rarer"))
        // The fix and caveat come after the misses they answer.
        let i = lines.firstIndex(of: HemeFacts.wrongWhere)!, j = lines.firstIndex(of: HemeFacts.wrongFixed)!
        XCTAssertLessThan(i, j)
        XCTAssertEqual(Array(lines.suffix(3)), [HemeFacts.wrongCaveat, HemeFacts.wrongLater, HemeFacts.wrongLaterCaught])
    }

    func testNewLinesAreShownAndPlain() {
        let shown = HemeFacts.allShownStrings
        for s in [HemeFacts.wrongFixed, HemeFacts.wrongCaveat, HemeFacts.wrongWhere, HemeFacts.testsFormula] {
            XCTAssertTrue(shown.contains(s), s)
            XCTAssertFalse(s.lowercased().contains("safe"), s)
            XCTAssertFalse(s.lowercased().contains("measured"), s)
            XCTAssertFalse(s.lowercased().contains("guarantee"), s)
        }
        // No claim that the blind spot is closed for good.
        for s in shown {
            let l = s.lowercased()
            XCTAssertFalse(l.contains("never misses"), s)
            XCTAssertFalse(l.contains("fixed for good"), s)
            XCTAssertFalse(l.contains("solved"), s)
        }
    }

    /// The one green-rate comparison on the page was measured without the check, so it says so.
    func testFormulaComparisonIsLabelledAsBeforeTheCheck() {
        XCTAssertTrue(HemeFacts.testsFormula.hasPrefix("Before the check below,"))
    }

    /// Lines whose numbers the check cannot change (it never touches red and there was no green
    /// at 70 ppm or more) keep their figures (red_sooner/k_table.md, frozen_house/RESULTS.md).
    func testRedAndSeventyPpmLinesUnchanged() {
        XCTAssertTrue(HemeFacts.testsRedShare.contains("99%"))
        XCTAssertTrue(HemeFacts.testsRedShare.contains("none Lower risk"))
        XCTAssertTrue(HemeFacts.testsPrice.contains("38%"))
        XCTAssertTrue(HemeFacts.testsTwentyFeet.contains("Heme passed none"))
        XCTAssertTrue(HemeFacts.cautionPageTestsRule.contains("None of the spots at 70 ppm or more got Lower risk"))
    }

    // MARK: - GreenGates.allReasons

    func testWindShadowReasonIsInAllReasonsAndNeverSaysSafe() {
        XCTAssertTrue(GreenGates.allReasons.contains(WindShadowGate.reason))
        for d in [0.5, 3, 6.4, 10, 30] {
            let h = GreenGates.headline(reason: WindShadowGate.reason, distanceToOutline: d)
            XCTAssertFalse(h.lowercased().contains("safe"), h)
            XCTAssertTrue(h.contains("Warning") || h.contains(WindShadowGate.reason), h)
        }
        XCTAssertFalse(WindShadowGate.reason.lowercased().contains("safe"))
    }

    // MARK: - Lengths in feet (ShownFeet)

    func testRoomSizeInWholeFeet() {
        XCTAssertEqual(ShownFeet.roomSize(widthMeters: 3.0, depthMeters: 4.0), "10 × 13 ft")
        XCTAssertEqual(ShownFeet.roomSize(widthMeters: 6.1, depthMeters: 3.05), "20 × 10 ft")
        XCTAssertEqual(ShownFeet.roomSize(widthMeters: 0, depthMeters: 0.1), "0 × 0 ft")
        XCTAssertEqual(ShownFeet.roomSize(widthMeters: .nan, depthMeters: 4.0), "-- × 13 ft")
        XCTAssertEqual(ShownFeet.roomSize(widthMeters: .infinity, depthMeters: -.infinity), "-- × -- ft")
        XCTAssertFalse(ShownFeet.roomSize(widthMeters: 3, depthMeters: 4).contains(" m"))
    }

    func testOpeningWidthAndSillInFeetAndInches() {
        XCTAssertEqual(ShownFeet.feetAndInches(meters: 1.0), "3 ft 3 in")
        XCTAssertEqual(ShownFeet.feetAndInches(meters: 0.9), "2 ft 11 in")
        XCTAssertEqual(ShownFeet.feetAndInches(meters: 0.9144), "3 ft")
        XCTAssertEqual(ShownFeet.feetAndInches(meters: 0.2), "8 in")
        XCTAssertEqual(ShownFeet.feetAndInches(meters: 0), "0 in")
        XCTAssertEqual(ShownFeet.feetAndInches(meters: -0.5), "0 in")
        // 11.6 in rounds up to a whole foot, never "0 ft 12 in".
        XCTAssertEqual(ShownFeet.feetAndInches(meters: 0.2946), "1 ft")
        XCTAssertEqual(ShownFeet.feetAndInches(meters: .nan), "--")
        XCTAssertEqual(ShownFeet.feetAndInches(meters: .infinity), "--")
        XCTAssertEqual(ShownFeet.feetAndInches(meters: 1.0) + " wide", "3 ft 3 in wide")
        XCTAssertEqual("sill " + ShownFeet.feetAndInches(meters: 1.0), "sill 3 ft 3 in")
    }

    func testHugeValuesNeverTrap() {
        for v in [1e300, -1e300, Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude] {
            XCTAssertNotNil(ShownFeet.wholeFeet(meters: v))
            XCTAssertNotNil(ShownFeet.wholeInches(meters: v))
            XCTAssertFalse(ShownFeet.feetAndInches(meters: v).isEmpty)
            XCTAssertFalse(ShownFeet.roomSize(widthMeters: v, depthMeters: v).isEmpty)
            XCTAssertFalse(ShownFeet.spokenLength(meters: v).isEmpty)
        }
        XCTAssertNil(ShownFeet.wholeFeet(meters: .nan))
        XCTAssertNil(ShownFeet.wholeInches(meters: -.infinity))
    }

    func testSpokenWallLength() {
        XCTAssertEqual(ShownFeet.spokenLength(meters: 10), "33 feet")
        XCTAssertEqual(ShownFeet.spokenLength(meters: 6), "20 feet")
        XCTAssertEqual(ShownFeet.spokenLength(meters: 2.5), "8 feet")
        XCTAssertEqual(ShownFeet.spokenLength(meters: 0.3048), "1 foot")
        XCTAssertEqual(ShownFeet.spokenLength(meters: 0.1), "under 1 foot")
        XCTAssertEqual(ShownFeet.spokenLength(meters: .nan), "length not known")
    }

    func testWallNamesSayFeetNotMeters() {
        func wall(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat) -> HouseModel.Wall {
            HouseModel.Wall(start: CGPoint(x: ax, y: ay), end: CGPoint(x: bx, y: by))
        }
        let walls = [wall(-3, -5, 3, -5), wall(3, -5, 3, 5), wall(3, 5, -3, 5), wall(-3, 5, -3, -5)]
        let room = HouseModel.Room(name: "Living room", center: .zero, size: CGSize(width: 6, height: 10),
                                   isBedroom: false)
        let h = HouseModel(walls: walls, openings: [], rooms: [room],
                           planNorthDeg: 0, northSource: .manual, attachedGarage: false,
                           wholeHomeInPlan: .yes, hasBasement: false)
        let names = h.walls.map { SharedWalls.spokenName(of: $0, in: h) }
        XCTAssertEqual(names, ["North wall, 20 feet", "East wall, 33 feet", "South wall, 20 feet", "West wall, 33 feet"])
        for n in names {
            XCTAssertFalse(n.contains("meter"), n)
            XCTAssertFalse(n.lowercased().contains("safe"), n)
        }
    }
}
