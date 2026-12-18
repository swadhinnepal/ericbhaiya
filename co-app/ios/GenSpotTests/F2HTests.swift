import XCTest
import Foundation
@testable import GenSpot

// F2HTests.swift
//
// F2-H (Dec 18, R8 judge): pins four wording fixes. Pure strings: no AppState, no user data.
// 1. No-green (basement / many-room) homes: yellow areas can still reach dangerous CO.
// 2. Lower risk: opening ANY window or door can change the answer (not just one near the generator).
// 3. "How Heme's AI works": the third never-seen miss (paired-spot test) and that the check catches it.
// 4. The caution page: Lower risk is rare; the Warning row is short and keeps the CO alarm line.

final class F2HTests: XCTestCase {

    private func words(_ s: String) -> Int {
        s.split(whereSeparator: { $0 == " " || $0 == "\n" }).count
    }

    /// No "safe" in any form, and nothing that reads as an all-clear.
    private func calm(_ s: String, file: StaticString = #filePath, line: UInt = #line) {
        let l = s.lowercased()
        for w in ["safe", "fine", "okay", " ok ", " ok.", "all clear", "guarantee"] {
            XCTAssertFalse(l.contains(w), "\(w) in \(s)", file: file, line: line)
        }
    }

    // MARK: 1. no-green homes

    func testNoGreenHomeEndingsSayYellowCanStillBeDangerous() {
        XCTAssertEqual(SafetyRules.noGreenHomeYellowStep, "Yellow areas can still reach dangerous CO.")
        for s in [SafetyRules.noGreenHomeAdvice, SafetyRules.noGreenHomeAdviceUnder20ft,
                  SafetyRules.adviceForNoGreenHome(distanceToOutline: 7.6),
                  SafetyRules.adviceForNoGreenHome(distanceToOutline: 3.0),
                  SafetyRules.adviceForNoGreenHome(distanceToOutline: .nan)] {
            XCTAssertEqual(s.components(separatedBy: SafetyRules.noGreenHomeYellowStep).count - 1, 1, s)
            // Everything eric approved is still there.
            XCTAssertTrue(s.hasPrefix("It can still show High risk"), s)
            XCTAssertTrue(s.contains("red areas"), s)
            XCTAssertTrue(s.contains("at least 20 ft"), s)
            XCTAssertTrue(s.contains("exhaust pointed away"), s)
            XCTAssertTrue(s.hasSuffix("Keep a CO alarm on."), s)
            // The new sentence comes before the alarm line.
            XCTAssertTrue(s.hasSuffix("\(SafetyRules.noGreenHomeYellowStep) Keep a CO alarm on."), s)
            calm(s)
        }
        XCTAssertEqual(SafetyRules.adviceForNoGreenHome(distanceToOutline: 7.6), SafetyRules.noGreenHomeAdvice)
        XCTAssertEqual(SafetyRules.adviceForNoGreenHome(distanceToOutline: .nan), SafetyRules.noGreenHomeAdviceUnder20ft)
    }

    // MARK: 2. Lower risk and any opening

    func testLowerRiskSaysAnyWindowOrDoorCanChangeIt() {
        let greens = [SafetyRules.lowerHeadline] + [0, 1, 3, 5, 8, 9].map { SafetyRules.lowerHeadlineFor(forecastHours: $0) }
        for s in greens {
            XCTAssertTrue(s.contains("Opening any window or door can change this: check again."), s)
            XCTAssertFalse(s.contains("near the generator"), s)
            XCTAssertTrue(s.contains("as marked"), s)
            XCTAssertTrue(s.contains("Dangerous CO is still possible"), s)
            XCTAssertTrue(s.contains("CO alarms"), s)
            XCTAssertLessThanOrEqual(s.components(separatedBy: ". ").count, 3, s)
            calm(s)
        }
        for s in [SafetyRules.openingsAssumption,
                  SafetyRules.openingsAssumptionLine(openCount: 0),
                  SafetyRules.openingsAssumptionLine(openCount: 2)] {
            XCTAssertTrue(s.hasSuffix("Opening any window or door can change this."), s)
            XCTAssertFalse(s.contains("near the generator"), s)
            calm(s)
        }
    }

    // MARK: 3. the third never-seen miss

    func testThirdMissIsShownAfterTheCheckLines() {
        let lines = HemeFacts.wrongLines
        let shown = HemeFacts.allShownStrings
        XCTAssertTrue(shown.contains(HemeFacts.wrongLater))
        XCTAssertTrue(shown.contains(HemeFacts.wrongLaterCaught))
        // paired_spots/results.json (3,000 pairs) and posthoc_green_misses.json (9.43 ppm, 7.56 m).
        XCTAssertTrue(HemeFacts.wrongLater.contains("3,000 same-distance pairs"))
        XCTAssertTrue(HemeFacts.wrongLater.contains("9.4 ppm"))
        XCTAssertTrue(HemeFacts.wrongLater.contains("about 25 ft out"))
        XCTAssertTrue(HemeFacts.wrongLater.contains("small generator"))
        XCTAssertEqual(Int((7.56 / 0.3048).rounded()), 25)
        XCTAssertTrue(HemeFacts.wrongLaterCaught.contains("set before that test ran"))
        XCTAssertTrue(HemeFacts.wrongLaterCaught.contains("Warning"))
        XCTAssertTrue(HemeFacts.wrongLaterCaught.contains("basement"))
        // "Twice" now names its test, so the page stays true with a third miss.
        XCTAssertTrue(HemeFacts.wrongCount.hasPrefix("In the 60,000-spot test, twice in 20,736"))
        // Order: the two misses, the fix, the caveat, then the later test.
        let fixed = lines.firstIndex(of: HemeFacts.wrongFixed)!
        let caveat = lines.firstIndex(of: HemeFacts.wrongCaveat)!
        let later = lines.firstIndex(of: HemeFacts.wrongLater)!
        XCTAssertLessThan(fixed, caveat)
        XCTAssertEqual(later, caveat + 1)
        XCTAssertEqual(lines.last, HemeFacts.wrongLaterCaught)
        for s in [HemeFacts.wrongCount, HemeFacts.wrongLater, HemeFacts.wrongLaterCaught] {
            calm(s)
            XCTAssertLessThanOrEqual(words(s), 40, s)
            XCTAssertFalse(s.lowercased().contains("measured"), s)
        }
    }

    // MARK: 4. the caution page

    func testCautionPageSaysLowerRiskIsRare() {
        let s = HemeFacts.cautionLowerRare
        XCTAssertTrue(s.hasPrefix("Lower risk is rare"), s)
        XCTAssertTrue(s.contains("simulated"), s)
        // The 70: wind_shadow/results.json, q3|merge0|rule+check+house_blocks+band_north30 (GREEN 70).
        // The 22,455: frozen_house/data/rooms_frozen_ah.parquet, merge 0, spots at 6.1 m (20 ft) or more.
        // Both recomputed by model/validation/app_claims/check_claims.py (claim C45).
        XCTAssertTrue(s.contains("70 of 22,455"), s)
        XCTAssertTrue(s.contains("20 ft or more"), s)
        XCTAssertTrue(s.contains("one house plan"), s)
        // The old wording said Warning was the usual answer; High risk was (wind_shadow_paired/RESULTS.md).
        XCTAssertFalse(s.contains("Expect Warning"), s)
        XCTAssertFalse(s.contains("60,000"), s)
        // F3 plan asked for at most 25 words; its own sentence is 27 by this count (space-split).
        XCTAssertLessThanOrEqual(words(s), 27, s)
        calm(s)
    }

    func testCautionWarningRowIsShortAndKeepsItsMeaning() {
        let s = HemeFacts.cautionWarningRow
        XCTAssertTrue(s.hasPrefix("CO could still reach dangerous levels."), s)
        XCTAssertTrue(s.contains("farther"), s)
        XCTAssertTrue(s.contains("at least 20 ft"), s)
        XCTAssertTrue(s.contains("exhaust"), s)
        // The "don't run it" sentence is the shared one (its final words wait for eric, F2-F).
        XCTAssertEqual(s.components(separatedBy: SafetyRules.noLowerSpotStep).count - 1, 1, s)
        XCTAssertTrue(s.hasSuffix("Keep a CO alarm on."), s)
        XCTAssertLessThanOrEqual(words(s), 32, s)
        calm(s)
        for t in HemeFacts.cautionPageStrings { calm(t) }
    }
}
