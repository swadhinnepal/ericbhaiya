import XCTest
@testable import GenSpot

final class PPMTextTests: XCTestCase {
    func testUnderOneNeverShowsZero() {
        for v in [0.0, 0.08, 0.13, 0.99, -3] {   // NaN reads "unknown" (Coverage1PPMTextTests)
            XCTAssertEqual(PPMText.number(v), "<1")
            XCTAssertEqual(PPMText.withUnit(v), "under 1 ppm")
            XCTAssertEqual(PPMText.spoken(v), "under 1 part per million, an estimate")
            XCTAssertFalse(PPMText.withUnit(v).hasPrefix("0"))
        }
    }
    func testOneAndAboveShowWholeNumbers() {
        XCTAssertEqual(PPMText.number(1.0), "1")
        XCTAssertEqual(PPMText.withUnit(14.7), "14 ppm")
        XCTAssertEqual(PPMText.spoken(14.7), "14 parts per million")
        XCTAssertEqual(PPMText.number(.infinity), "1000000")
    }
    func testMatchesSafetyRulesWords() {
        for v in [0.0, 0.5, 1.0, 5.2, 40] {
            XCTAssertEqual(PPMText.isUnderOne(v), SafetyRules.ppmWords(v) == "under 1")
        }
    }
    func testSpokenPeak() {
        XCTAssertEqual(PPMText.spokenPeak(0.1), "Predicted peak, under 1 part per million, an estimate")
        XCTAssertEqual(PPMText.spokenPeak(12), "Predicted peak, an estimate, 12 parts per million")
    }
}
