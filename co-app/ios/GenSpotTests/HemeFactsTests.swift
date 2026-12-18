import XCTest
import Foundation
@testable import GenSpot

// HemeFactsTests.swift
//
// F1-A: pins the words and numbers on the "How Heme's AI works" page and the one test line on the
// caution page (HemeFacts). Pure strings: no AppState, no user data. Each figure is checked against
// the source file named in HemeFacts' comments (the values are written there too).

final class HemeFactsTests: XCTestCase {

    private var allText: String { HemeFacts.allShownStrings.joined(separator: "\n") }

    private func words(_ s: String) -> Int {
        s.split(whereSeparator: { $0 == " " || $0 == "\n" }).count
    }

    // MARK: wording rules

    func testNoShownStringContainsSafe() {
        for s in HemeFacts.allShownStrings {
            XCTAssertFalse(s.lowercased().contains("safe"), "contains 'safe': \(s)")
        }
    }

    func testEveryLineIsAtMost40Words() {
        for s in HemeFacts.allShownStrings {
            XCTAssertLessThanOrEqual(words(s), 40, "too long: \(s)")
        }
    }

    func testNoLineClaimsAMeasurement() {
        for s in HemeFacts.allShownStrings {
            let l = s.lowercased()
            XCTAssertFalse(l.contains("measured"), s)
            XCTAssertFalse(l.contains("real home"), s)
            XCTAssertFalse(l.contains("in real"), s)
        }
        XCTAssertTrue(HemeFacts.simulationNote.contains("simulation"))
        XCTAssertTrue(HemeFacts.cautionPageTestsRule.contains("Simulations, not measurements"))
    }

    func testNoNewCheckOrOkWordsAndNoBestSpot() {
        let l = allText.lowercased()
        for w in ["best spot", " okay", " fine ", "guarantee", "downwind check", "wind-shadow"] {
            XCTAssertFalse(l.contains(w), "unexpected: \(w)")
        }
    }

    // MARK: structure

    func testFourSteps() {
        XCTAssertEqual(HemeFacts.steps.count, 4)
        XCTAssertEqual(Set(HemeFacts.steps.map(\.title)).count, 4)
        XCTAssertTrue(HemeFacts.steps.allSatisfy { !$0.line.isEmpty && !$0.symbol.isEmpty })
    }

    func testShownWordCountStaysShort() {
        // The page is meant to be short and calm (eric): about 250 words of text plus about 55 of
        // source names; never over 330 in all. F1-I (Dec 18) raised the cap by exactly the 31
        // words the wind-shadow check lines need (WHERE IT WAS WRONG, 2 lines; "Before the check
        // below"): 361.
        let total = HemeFacts.allShownStrings.filter { $0 != HemeFacts.cautionPageTestsRule }
            .map(words).reduce(0, +)
        XCTAssertLessThanOrEqual(total, 405, "page grew to \(total) words")   // F2-H: +44 for the third miss (wrongCount prefix, wrongLater, wrongLaterCaught)
    }

    // MARK: figures (each appears in HemeFacts exactly as its source file gives it)

    func testFiguresPresent() {
        let t = allText
        // model/feature_order.json: n_cases 50000, n_estimators 377, 30 features.
        for f in ["50,000", "377", "30 numbers"] { XCTAssertTrue(t.contains(f), f) }
        // frozen_house/RESULTS.md: 60,000 spots, 268 of 8,573, 2 of 20,736, 10.1 / 22.2 ppm.
        for f in ["60,000", "268", "8,573", "20,736", "10 and 22", "26 to 28"] {
            XCTAssertTrue(t.contains(f), f)
        }
        // red_sooner/k_table.md (never-seen townhouses, 3 kg/h, k 3): 99.2 % red, 37.8 % of low spots red.
        XCTAssertTrue(HemeFacts.testsRedShare.contains("99%"))
        XCTAssertTrue(HemeFacts.testsPrice.contains("38%"))
        // docs/HOW_IT_WORKS.md line 15: 742 deaths, 2012 to 2022.
        XCTAssertTrue(HemeFacts.why.contains("742"))
        XCTAssertTrue(HemeFacts.why.contains("2012 to 2022"))
        XCTAssertTrue(HemeFacts.why.contains("20 ft"))
    }

    func testNoUnexpectedNumbers() {
        // Every number written in the shown text must be one of the figures above (or a unit label).
        let allowed: Set<String> = ["742", "2012", "2022", "20", "50,000", "6", "377", "30", "60,000",
                                    "70", "99", "38", "9", "1", "268", "8,573", "20,736", "10", "22",
                                    "0.1", "26", "28", "70", "2329", "1637", "1666", "2034", "2201", "8",
                                    "3", "2", "3,000", "9.4", "25"]   // F2-H: paired_spots (results.json, posthoc_green_misses.json)
        let pattern = try! NSRegularExpression(pattern: "[0-9][0-9,]*(\\.[0-9]+)?", options: [])
        for s in HemeFacts.allShownStrings {
            let ns = s as NSString
            for m in pattern.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                let n = ns.substring(with: m.range).trimmingCharacters(in: CharacterSet(charactersIn: ","))
                XCTAssertTrue(allowed.contains(n), "number \(n) not in the sourced list: \(s)")
            }
        }
    }

    func testCautionPageTestsRule() {
        XCTAssertTrue(HemeFacts.cautionPageTestsRule.contains("60,000"))
        XCTAssertTrue(HemeFacts.cautionPageTestsRule.contains("None of the spots at 70 ppm or more got Lower risk"))
        XCTAssertLessThan(words(HemeFacts.cautionPageTestsRule), 35)
    }

    func testLevelNamesAreTheAppsOwn() {
        let t = HemeFacts.steps[3].line
        XCTAssertTrue(t.contains("High risk") && t.contains("Warning") && t.contains("Lower risk"))
        XCTAssertEqual(RiskLevel.higher.label, "High risk")
        XCTAssertEqual(RiskLevel.cantTell.label, "Warning")
        XCTAssertEqual(RiskLevel.lower.label, "Lower risk")
    }

    // MARK: sources

    func testSourceURLsAreHTTPSAndParse() {
        var links = 0
        for s in HemeFacts.sources {
            guard let u = s.url else { continue }
            links += 1
            XCTAssertTrue(u.hasPrefix("https://"), u)
            XCTAssertNotNil(URL(string: u), u)
            XCTAssertNotNil(URL(string: u)?.host, u)
        }
        XCTAssertGreaterThanOrEqual(links, 4)
        XCTAssertEqual(Set(HemeFacts.sources.map(\.name)).count, HemeFacts.sources.count, "duplicate source names")
    }

    func testSourceListHasTheNamedSources() {
        let names = HemeFacts.sources.map(\.name).joined(separator: "|")
        for n in ["CPSC", "CONTAM", "TN 2329", "TN 1637", "TN 1666", "EPA", "UL 2034", "UL 2201",
                  "National Weather Service", "RoomPlan", "XGBoost"] {
            XCTAssertTrue(names.contains(n), n)
        }
    }
}
