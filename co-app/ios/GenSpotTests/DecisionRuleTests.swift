import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// DecisionRuleTests.swift
//
// Checks Heme's safety decision rule with plain logic only (no Core ML model needed):
//   - CoreMLPredictor.spotLevel: the three levels (High risk / Warning / Lower risk) and their edges
//   - SafetyRules: the fixed numbers, and that no shown sentence uses the word "safe"
//   - Prediction.cappedAtWarning: takes every Lower risk away, changes nothing else
//   - SpotHeat.bestSpot: BEST SPOT is only ever a green square, never within 20 ft of the house
//   - CoreMLPredictor.otherHours: the other forecast hours, each kind once
//   - PredictionRecord: a placeholder answer never reads back as Lower risk
//   - GeneratorType: emission rates and storage keys
// Set-up: same as FeatureParityTests.swift (add this file to the GenSpotTests target, press Cmd-U).

final class DecisionRuleTests: XCTestCase {

    // MARK: - Helpers

    /// Calm weather, well inside the wind range the model was trained on.
    private let calm = Weather(windSpeed: 3, windFromDegrees: 270, outdoorTempC: 5)

    /// A test m9 of 1, so "worst x m9 < 9" is just "worst < 9".
    private func level(ppm: Double, distance: Double, wind: Double = 3, m9: Double = 1,
                       inRange: Bool = true) -> RiskLevel {
        let w = Weather(windSpeed: wind, windFromDegrees: 270, outdoorTempC: 5)
        return CoreMLPredictor.spotLevel(worstPPM: ppm, distanceToOutline: distance, weather: w,
                                         m9: m9, featuresInRange: inRange)
    }

    /// The m9 values the shipped model uses (judge's retest, Dec 17 2026). Here only as test inputs.
    private let m9Conventional = 67.774
    private let m9LowCO = 132.271

    /// The demo house's outline runs from x = -7.5 to 7.5 m (y = -4.9 to 4.9 m). A point straight
    /// east of it at y = 0 is `metres` from the outline.
    private func eastOfDemo(_ metres: Double) -> CGPoint {
        CGPoint(x: 7.5 + metres, y: 0)
    }

    /// True when `text` has "safe" as a whole word (any case). "safety" does not count.
    private func hasWordSafe(_ text: String) -> Bool {
        text.range(of: "\\bsafe\\b", options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: - spotLevel: High risk (red)

    func testUnderThreeFeetIsHighRiskWhateverThePPM() {
        let ppms: [Double] = [0.0, 0.001, 5, 8.999, 9, 1_000, .nan, .infinity, -.infinity]
        for ppm in ppms {
            for d in [0.0, 0.3, 0.9, 0.9143] {
                XCTAssertEqual(level(ppm: ppm, distance: d), RiskLevel.higher, "ppm \(ppm), \(d) m")
                XCTAssertEqual(level(ppm: ppm, distance: d, m9: m9Conventional, inRange: false),
                               RiskLevel.higher, "ppm \(ppm), \(d) m, out of range")
            }
        }
    }

    func testThreeFootBoundaryIsExactly0_9144() {
        XCTAssertEqual(level(ppm: 0, distance: 0.9143), RiskLevel.higher)
        // At 0.9144 m the 3 ft rule no longer applies; still inside 20 ft, so Warning, never green.
        XCTAssertEqual(level(ppm: 0, distance: 0.9144), RiskLevel.cantTell)
        XCTAssertEqual(level(ppm: 0, distance: SafetyRules.minDistanceMeters.nextDown), RiskLevel.higher)
        XCTAssertEqual(level(ppm: 0, distance: SafetyRules.minDistanceMeters), RiskLevel.cantTell)
    }

    func testNinePPMOrMoreIsHighRisk() {
        for d in [0.9144, 3, 6.0, SafetyRules.cpscFloorMeters, 10, 18] {
            XCTAssertEqual(level(ppm: 9.0, distance: d), RiskLevel.higher, "\(d) m")
            XCTAssertEqual(level(ppm: 9.0001, distance: d), RiskLevel.higher, "\(d) m")
            XCTAssertEqual(level(ppm: 500, distance: d), RiskLevel.higher, "\(d) m")
            // Out of the training range or too windy can only block green, never a High risk.
            XCTAssertEqual(level(ppm: 9.0, distance: d, inRange: false), RiskLevel.higher, "\(d) m")
            XCTAssertEqual(level(ppm: 9.0, distance: d, wind: 25), RiskLevel.higher, "\(d) m")
        }
    }

    // Red starts at SafetyRules.redLinePPM (9 / k = 3 ppm on the middle estimate since Dec 17).
    func testJustUnderTheRedLineIsNotHighRisk() {
        let under = SafetyRules.redLinePPM - 0.001
        XCTAssertNotEqual(level(ppm: under, distance: 10), RiskLevel.higher)
        XCTAssertNotEqual(level(ppm: under, distance: 3), RiskLevel.higher)
        XCTAssertEqual(level(ppm: SafetyRules.redLinePPM, distance: 10), RiskLevel.higher)
        // m9 x 2.999 is far over 9, so this is a Warning, not green.
        XCTAssertEqual(level(ppm: under, distance: 10, m9: m9Conventional), RiskLevel.cantTell)
        // With m9 = 1 (test only) 2.999 < 9: green at 10 m.
        XCTAssertEqual(level(ppm: under, distance: 10, m9: 1), RiskLevel.lower)
    }

    // MARK: - spotLevel: never green inside 20 ft

    func testNeverGreenInsideTwentyFeetEvenAtZeroPPM() {
        let floor = SafetyRules.greenMinMeters
        for d in [0.0, 0.9144, 1, 3, 5, 6.0, 6.0959, 6.096, SafetyRules.cpscFloorMeters, 6.2, 6.3,
                  floor - 0.001, floor.nextDown] {
            for ppm in [0.0, 1e-9, 0.01] {
                for m9 in [1.0, m9Conventional, m9LowCO] {
                    XCTAssertNotEqual(level(ppm: ppm, distance: d, m9: m9), RiskLevel.lower,
                                      "ppm \(ppm), \(d) m, m9 \(m9)")
                }
            }
        }
    }

    func testTwentyFootFloorBoundary() {
        // Green starts at greenMinMeters (20 ft + 0.3 m wall margin), not at the 20 ft line itself.
        let floor = SafetyRules.greenMinMeters
        XCTAssertEqual(level(ppm: 0, distance: floor - 0.001), RiskLevel.cantTell)
        XCTAssertEqual(level(ppm: 0, distance: floor), RiskLevel.lower)
        XCTAssertEqual(level(ppm: 0, distance: floor + 0.001), RiskLevel.lower)
        // Exactly 20 ft (6.096 m) and the old 6.1 m floor are no longer green.
        XCTAssertEqual(level(ppm: 0, distance: 6.096), RiskLevel.cantTell)
        XCTAssertEqual(level(ppm: 0, distance: SafetyRules.cpscFloorMeters), RiskLevel.cantTell)
    }

    func testGreenFloorHasAWallThicknessMargin() {
        XCTAssertEqual(SafetyRules.cpscFloorMeters, 6.1)
        XCTAssertEqual(SafetyRules.greenMinMeters, 6.4, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(SafetyRules.greenMinMeters - 6.096, 0.3)
    }

    func testSpotAt6_2MetresIsNeverGreen() {
        // 6.2 m is past the 20 ft line but inside the wall-thickness margin: never Lower risk.
        for ppm in [0.0, 1e-9, 0.01] {
            for m9 in [1.0, m9Conventional, m9LowCO] {
                for wind in [0.0, 2, 5, 10] {
                    XCTAssertNotEqual(level(ppm: ppm, distance: 6.2, wind: wind, m9: m9), RiskLevel.lower,
                                      "ppm \(ppm), m9 \(m9), wind \(wind)")
                }
            }
        }
        // Nor is a best-spot square there, even one that came in green.
        let near = [ZoneCell(center: eastOfDemo(6.2), level: .lower, worstPPM: 0)]
        XCTAssertNil(SpotHeat.bestSpot(near, house: HouseModel.demo, yard: .default))
    }

    // MARK: - spotLevel: green only by the validated rule

    func testGreenNeedsWorstTimesM9UnderNine() {
        // m9 = 4 (under the 3 ppm red line): 2.25 x 4 = 9 is not under 9 -> Warning; 2.24975 x 4 = 8.999 -> green.
        XCTAssertEqual(level(ppm: 2.25, distance: 10, m9: 4), RiskLevel.cantTell)
        XCTAssertEqual(level(ppm: 2.24975, distance: 10, m9: 4), RiskLevel.lower)
        // The shipped conventional m9 (67.774): 0.1 ppm -> 6.78 (green); 0.14 ppm -> 9.49 (Warning).
        XCTAssertEqual(level(ppm: 0.1, distance: 10, m9: m9Conventional), RiskLevel.lower)
        XCTAssertEqual(level(ppm: 0.14, distance: 10, m9: m9Conventional), RiskLevel.cantTell)
        // CO-reducing m9 (132.271): 0.06 ppm -> 7.94 (green); 0.07 ppm -> 9.26 (Warning).
        XCTAssertEqual(level(ppm: 0.06, distance: 10, m9: m9LowCO), RiskLevel.lower)
        XCTAssertEqual(level(ppm: 0.07, distance: 10, m9: m9LowCO), RiskLevel.cantTell)
    }

    func testGreenNeedsFeaturesInRange() {
        XCTAssertEqual(level(ppm: 0, distance: 10, inRange: true), RiskLevel.lower)
        XCTAssertEqual(level(ppm: 0, distance: 10, inRange: false), RiskLevel.cantTell)
        XCTAssertEqual(level(ppm: 0.1, distance: 15, m9: m9Conventional, inRange: false), RiskLevel.cantTell)
    }

    func testGreenNeedsWindAtMostMax() {
        let maxWind = SafetyRules.maxWind
        XCTAssertEqual(level(ppm: 0, distance: 10, wind: maxWind), RiskLevel.lower)
        XCTAssertEqual(level(ppm: 0, distance: 10, wind: maxWind + 0.001), RiskLevel.cantTell)
        XCTAssertEqual(level(ppm: 0, distance: 10, wind: 30), RiskLevel.cantTell)
        XCTAssertNotEqual(level(ppm: 0, distance: 10, wind: .nan), RiskLevel.lower)
        XCTAssertNotEqual(level(ppm: 0, distance: 10, wind: .infinity), RiskLevel.lower)
    }

    func testNaNOrInfinitePPMIsNeverGreen() {
        let ppms: [Double] = [.nan, .infinity, -.infinity]
        for ppm in ppms {
            for d in [0.9144, 3, SafetyRules.cpscFloorMeters, 10, 18] {
                for m9 in [1.0, m9Conventional, m9LowCO] {
                    XCTAssertNotEqual(level(ppm: ppm, distance: d, m9: m9), RiskLevel.lower,
                                      "ppm \(ppm), \(d) m, m9 \(m9)")
                }
            }
        }
    }

    func testNaNDistanceIsNeverGreen() {
        for ppm in [0.0, 0.01, 5] {
            XCTAssertNotEqual(level(ppm: ppm, distance: .nan), RiskLevel.lower, "ppm \(ppm)")
            // A distance that isn't a number is treated as too close: High risk.
            XCTAssertEqual(level(ppm: ppm, distance: .nan), RiskLevel.higher, "ppm \(ppm)")
        }
    }

    func testInfinitePPMIsHighRisk() {
        for d in [0.9144, 3, SafetyRules.cpscFloorMeters, 10, 18] {
            XCTAssertEqual(level(ppm: .infinity, distance: d), RiskLevel.higher, "\(d) m")
        }
    }

    func testGridOfInputsNeverBreaksTheRules() {
        // Every combination: green only at/after the floor, red always under 3 ft or at 9 ppm.
        let distances: [Double] = [0.0, 0.5, 0.9143, 0.9144, 2, 4, 6.0, 6.096, SafetyRules.cpscFloorMeters, 6.2,
                                   SafetyRules.greenMinMeters, 7, 12, 18.3]
        let ppms: [Double] = [0.0, 0.01, 0.05, 0.1, 0.13, 0.2, 1, 4, 8.999, 9, 9.001, 70, .nan, .infinity]
        let winds: [Double] = [0.0, 5, 10, 10.5, 20]
        for d in distances {
            for ppm in ppms {
                for wind in winds {
                    for m9 in [1.0, m9Conventional, m9LowCO] {
                        for inRange in [true, false] {
                            let l = level(ppm: ppm, distance: d, wind: wind, m9: m9, inRange: inRange)
                            let tag = "d \(d), ppm \(ppm), wind \(wind), m9 \(m9), inRange \(inRange)"
                            if d < SafetyRules.minDistanceMeters {
                                XCTAssertEqual(l, RiskLevel.higher, tag)
                            } else if !ppm.isNaN && ppm >= SafetyRules.redLinePPM {   // +inf is red too
                                XCTAssertEqual(l, RiskLevel.higher, tag)
                            } else if l == .lower {
                                XCTAssertGreaterThanOrEqual(d, SafetyRules.greenMinMeters, tag)
                                XCTAssertTrue(ppm.isFinite, tag)
                                XCTAssertLessThan(ppm * m9, SafetyRules.lowerPPM, tag)
                                XCTAssertTrue(inRange, tag)
                                XCTAssertLessThanOrEqual(wind, SafetyRules.maxWind, tag)
                            } else {
                                XCTAssertEqual(l, RiskLevel.cantTell, tag)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - SafetyRules

    func testSafetyRulesConstants() {
        XCTAssertEqual(SafetyRules.minDistanceMeters, 0.9144)
        XCTAssertEqual(SafetyRules.highRiskPPM, 9.0)
        XCTAssertEqual(SafetyRules.redTriggerFactor, 3.0)
        XCTAssertEqual(SafetyRules.redLinePPM, 3.0, accuracy: 1e-12)
        // Red starts far below green's line (green needs worst x m9 < 9, m9 >= 67.774): no overlap.
        XCTAssertLessThan(9.0 / 67.774, SafetyRules.redLinePPM)
        let early = SafetyRules.highRiskEstimateHeadline(room: "Bedroom 1", ppm: 4.2)
        XCTAssertTrue(early.contains("turns red at 3 ppm"), early)
        XCTAssertFalse(early.contains("over Heme"), early)
        XCTAssertTrue(SafetyRules.highRiskEstimateHeadline(room: "Bedroom 1", ppm: 12).contains("over Heme's cautious 9 ppm"))
        XCTAssertFalse(early.lowercased().contains("safe"))
        XCTAssertEqual(SafetyRules.lowerPPM, 9.0)
        XCTAssertGreaterThanOrEqual(SafetyRules.cpscFloorMeters, 6.096)   // 20 ft
        XCTAssertEqual(SafetyRules.maxWind, 10.0)
    }

    func testNoShownSentenceSaysSafe() {
        let sentences: [(String, String)] = [
            ("lowerHeadline", SafetyRules.lowerHeadline),
            ("lowerRiskNote", SafetyRules.lowerRiskNote),
            ("noLowerSpot", SafetyRules.noLowerSpot),
            ("modelUnavailable", SafetyRules.modelUnavailable),
            ("warningLead", SafetyRules.warningLead),
            ("warningAdvice", SafetyRules.warningAdvice),
            ("warningAdviceUnder20ft", SafetyRules.warningAdviceUnder20ft),
            ("alarmReminder", SafetyRules.alarmReminder),
            ("needsForecastReason", SafetyRules.needsForecastReason),
            ("demoHouseReason", SafetyRules.demoHouseReason),
            ("confirmOpeningsReason", SafetyRules.confirmOpeningsReason),
            ("hiddenPPMWord", SafetyRules.hiddenPPMWord),
            ("hiddenPPMNote", SafetyRules.hiddenPPMNote),
            ("hiddenPPMSpoken", SafetyRules.hiddenPPMSpoken),
            ("noOutsideOpeningHeadline 10 ft", SafetyRules.noOutsideOpeningHeadline(distanceToOutline: 3.0)),
            ("noOutsideOpeningHeadline 25 ft", SafetyRules.noOutsideOpeningHeadline(distanceToOutline: 7.6)),
            ("needsForecastHeadline", SafetyRules.needsForecastHeadline(distanceToOutline: 7.6)),
            ("demoHouseHeadline", SafetyRules.demoHouseHeadline(distanceToOutline: 7.6)),
            ("lowerHeadlineFor 3", SafetyRules.lowerHeadlineFor(forecastHours: 3)),
            ("lowerHeadlineFor 1", SafetyRules.lowerHeadlineFor(forecastHours: 1)),
            ("noLowerSpotStep", SafetyRules.noLowerSpotStep),
            ("openingsAssumption", SafetyRules.openingsAssumption),
            ("openingsAssumptionLine 0", SafetyRules.openingsAssumptionLine(openCount: 0)),
            ("openingsAssumptionLine 2", SafetyRules.openingsAssumptionLine(openCount: 2)),
            ("needsForecastHeadline 10 ft", SafetyRules.needsForecastHeadline(distanceToOutline: 3.0)),
        ]
        for (name, text) in sentences {
            XCTAssertFalse(text.isEmpty, name)
            XCTAssertFalse(hasWordSafe(text), "SafetyRules.\(name) says \"safe\": \(text)")
        }
        // The checker itself: it must catch "safe" and leave "safety" alone.
        XCTAssertTrue(hasWordSafe("This is not safe."))
        XCTAssertTrue(hasWordSafe("Safe spot"))
        XCTAssertFalse(hasWordSafe("CPSC safety advice"))
    }

    func testCOAlarmAdviceIsKept() {
        XCTAssertTrue(SafetyRules.alarmReminder.contains("CO alarm"))
        XCTAssertTrue(SafetyRules.alarmReminder.contains("911"))
        XCTAssertTrue(SafetyRules.lowerRiskNote.contains("CO alarm"))
        XCTAssertTrue(SafetyRules.lowerHeadline.contains("CO alarm"))
        XCTAssertTrue(SafetyRules.noLowerSpot.contains("CO alarm"))
        XCTAssertTrue(SafetyRules.warningAdvice.contains("CO alarm"))
        XCTAssertTrue(SafetyRules.warningAdviceUnder20ft.contains("CO alarm"))
    }

    /// The no-green message and every Warning ending give a concrete next step (judge review,
    /// Dec 17): never just "don't".
    func testNoLowerSpotGivesNextSteps() {
        let s = SafetyRules.noLowerSpot
        XCTAssertTrue(s.contains("farther"), s)
        XCTAssertTrue(s.contains("exhaust"), s)
        XCTAssertTrue(s.contains("smaller"), s)
        XCTAssertTrue(s.contains("UL 2201"), s)
        XCTAssertTrue(s.contains("Lower risk"), s)          // "If no spot shows Lower risk, don't run it here"
        XCTAssertFalse(s.contains("Do not operate"), s)     // the old dead end
    }

    func testWarningAdviceGivesANextStep() {
        for s in [SafetyRules.warningAdvice, SafetyRules.warningAdviceUnder20ft,
                  SafetyRules.adviceForWarning(distanceToOutline: 3.0),
                  SafetyRules.adviceForWarning(distanceToOutline: 7.6),
                  SafetyRules.adviceForWarning(distanceToOutline: .nan)] {
            XCTAssertTrue(s.contains("farther") || s.contains("20 ft"), s)
            XCTAssertTrue(s.contains("exhaust"), s)
            XCTAssertTrue(s.contains("CO alarm"), s)
        }
        // Under 20 ft (or no real distance) it is the firmer "at least 20 ft".
        XCTAssertEqual(SafetyRules.adviceForWarning(distanceToOutline: 3.0), SafetyRules.warningAdviceUnder20ft)
        XCTAssertEqual(SafetyRules.adviceForWarning(distanceToOutline: .nan), SafetyRules.warningAdviceUnder20ft)
        XCTAssertEqual(SafetyRules.adviceForWarning(distanceToOutline: 7.6), SafetyRules.warningAdvice)
    }

    /// Green states its assumption (judge review, Dec 17): windows and doors start closed and the
    /// answer depends on which are open. Every green headline and the map legend line say so, and the
    /// headline stays short (3 sentences at most).
    func testGreenStatesTheOpeningsAssumption() {
        let greens = [SafetyRules.lowerHeadline,
                      SafetyRules.lowerHeadlineFor(forecastHours: 8),
                      SafetyRules.lowerHeadlineFor(forecastHours: 3),
                      SafetyRules.lowerHeadlineFor(forecastHours: 1),
                      SafetyRules.lowerHeadlineFor(forecastHours: 0)]
        for s in greens {
            XCTAssertTrue(s.contains("windows and doors"), s)
            XCTAssertTrue(s.contains("as marked"), s)
            XCTAssertTrue(s.contains("Opening any window or door can change this"), s)
            XCTAssertTrue(s.contains("CO alarm"), s)
            XCTAssertLessThanOrEqual(s.components(separatedBy: ". ").count, 3, s)
        }
        XCTAssertTrue(SafetyRules.openingsAssumption.contains("windows and doors"))
        XCTAssertTrue(SafetyRules.openingsAssumptionLine(openCount: 2).contains("(2 open)"))
        XCTAssertTrue(SafetyRules.openingsAssumptionLine(openCount: 0).contains("(none open)"))
        XCTAssertEqual(SafetyRules.openingsAssumptionLine(openCount: nil), SafetyRules.openingsAssumption)
        XCTAssertEqual(SafetyRules.openingsAssumptionLine(openCount: -1), SafetyRules.openingsAssumption)
    }

    /// One honest message when no spot is Lower risk (judge review, Dec 17): the map line and every
    /// Warning ending say the same "don't run it here", never a softer fallback.
    func testWarningAndNoLowerSpotAgreeWhenNothingIsGreen() {
        let step = SafetyRules.noLowerSpotStep
        XCTAssertTrue(step.contains("don't run it here"), step)
        XCTAssertTrue(step.contains("Lower risk"), step)
        for s in [SafetyRules.noLowerSpot, SafetyRules.warningAdvice, SafetyRules.warningAdviceUnder20ft,
                  SafetyRules.adviceForWarning(distanceToOutline: 3.0),
                  SafetyRules.adviceForWarning(distanceToOutline: 7.6),
                  SafetyRules.needsForecastHeadline(distanceToOutline: 7.6),
                  SafetyRules.demoHouseHeadline(distanceToOutline: 3.0)] {
            XCTAssertTrue(s.contains(step), s)
            XCTAssertFalse(s.contains("run it only"), s)        // no "run it anyway with alarms" fallback
        }
    }

    /// The red distance is shown as "3 ft", never in metres.
    func testShownSentencesUseFeetNotMetres() {
        let shown = [SafetyRules.noLowerSpot, SafetyRules.warningAdvice, SafetyRules.warningAdviceUnder20ft,
                     SafetyRules.modelUnavailable, SafetyRules.alarmReminder, SafetyRules.hiddenPPMNote,
                     SafetyRules.noOutsideOpeningHeadline(distanceToOutline: 0.5)] + SafetyRules.alwaysSay
        for s in shown {
            XCTAssertFalse(s.contains("0.9 m") || s.contains("0.91") || s.contains("0.9144"), s)
        }
    }

    // MARK: - No ppm number on Warning

    func testPPMIsHiddenOnWarningOnly() {
        XCTAssertFalse(SafetyRules.showsPPM(.cantTell))
        XCTAssertTrue(SafetyRules.showsPPM(.higher))
        XCTAssertTrue(SafetyRules.showsPPM(.lower))
        XCTAssertFalse(SafetyRules.showsPPM(nil))           // no saved answer: hidden too
    }

    func testRoomPPMIsHiddenWhenTheRoomOrTheAnswerIsWarning() {
        // A Warning answer hides every room's number.
        for room in [RiskLevel.higher, .cantTell, .lower] {
            XCTAssertFalse(SafetyRules.showsRoomPPM(room: room, overall: .cantTell), "\(room)")
        }
        // A Warning room hides its own number under any answer.
        XCTAssertFalse(SafetyRules.showsRoomPPM(room: .cantTell, overall: .higher))
        XCTAssertFalse(SafetyRules.showsRoomPPM(room: .cantTell, overall: .lower))
        // Red and green keep theirs.
        XCTAssertTrue(SafetyRules.showsRoomPPM(room: .higher, overall: .higher))
        XCTAssertTrue(SafetyRules.showsRoomPPM(room: .lower, overall: .lower))
    }

    func testHiddenPPMWordingIsShortAndSaysWarning() {
        XCTAssertEqual(SafetyRules.hiddenPPMWord, RiskLevel.cantTell.label)
        XCTAssertTrue(SafetyRules.hiddenPPMNote.contains("Warning"))
        XCTAssertLessThanOrEqual(SafetyRules.hiddenPPMNote.count, 80)
        XCTAssertFalse(SafetyRules.hiddenPPMNote.contains(where: { $0.isNumber }))
        XCTAssertFalse(SafetyRules.hiddenPPMSpoken.contains(where: { $0.isNumber }))
    }

    // MARK: - Prediction.cappedAtWarning

    private func prediction(overall: RiskLevel, rooms: [RoomResult], zone: [ZoneCell],
                            headline: String = "original headline") -> Prediction {
        Prediction(rooms: rooms, overall: overall, headline: headline, nearestOpeningMeters: 12,
                   isPlaceholder: false, openingIntensity: [:], zone: zone, zoneHours: 3)
    }

    private let mixedRooms: [RoomResult] = [
        RoomResult(id: UUID(), name: "Red room", isBedroom: true, peakPPM: 12, level: .higher, reason: "r"),
        RoomResult(id: UUID(), name: "Yellow room", isBedroom: false, peakPPM: 3, level: .cantTell, reason: "y"),
        RoomResult(id: UUID(), name: "Green room", isBedroom: false, peakPPM: 0.01, level: .lower, reason: "g"),
    ]

    private let mixedZone: [ZoneCell] = [
        ZoneCell(center: CGPoint(x: 9, y: 0), level: .higher, worstPPM: 20),
        ZoneCell(center: CGPoint(x: 11, y: 0), level: .cantTell, worstPPM: 2),
        ZoneCell(center: CGPoint(x: 15, y: 0), level: .lower, worstPPM: 0.01),
        ZoneCell(center: CGPoint(x: 16, y: 0), level: .lower),
    ]

    func testCappedAtWarningLeavesNoLowerAnywhere() {
        let p = prediction(overall: .lower, rooms: mixedRooms, zone: mixedZone)
        let c = p.cappedAtWarning(lowerBecomes: "capped headline")
        XCTAssertEqual(c.overall, RiskLevel.cantTell)
        XCTAssertEqual(c.headline, "capped headline")
        XCTAssertFalse(c.rooms.contains { $0.level == .lower })
        XCTAssertFalse(c.zone.contains { $0.level == .lower })
        // Red and yellow stay as they were, in the same order.
        XCTAssertEqual(c.rooms.map(\.level), [RiskLevel.higher, .cantTell, .cantTell])
        XCTAssertEqual(c.rooms.map(\.id), p.rooms.map(\.id))
        XCTAssertEqual(c.rooms.map(\.peakPPM), p.rooms.map(\.peakPPM))
        XCTAssertEqual(c.zone.map(\.level), [RiskLevel.higher, .cantTell, .cantTell, .cantTell])
        XCTAssertEqual(c.zone.map(\.center), p.zone.map(\.center))
        XCTAssertEqual(c.zone.map(\.worstPPM), p.zone.map(\.worstPPM))
        XCTAssertEqual(c.zoneHours, p.zoneHours)
        XCTAssertEqual(c.nearestOpeningMeters, p.nearestOpeningMeters)
        XCTAssertEqual(c.isPlaceholder, p.isPlaceholder)
    }

    func testCappedAtWarningKeepsHighRiskAndWarningAnswers() {
        for overall in [RiskLevel.higher, .cantTell] {
            let p = prediction(overall: overall, rooms: mixedRooms, zone: mixedZone)
            let c = p.cappedAtWarning(lowerBecomes: "should not be used")
            XCTAssertEqual(c.overall, overall)
            XCTAssertEqual(c.headline, "original headline")
            XCTAssertFalse(c.rooms.contains { $0.level == .lower })
            XCTAssertFalse(c.zone.contains { $0.level == .lower })
        }
    }

    func testCappedAtWarningOnEmptyPrediction() {
        let p = prediction(overall: .lower, rooms: [], zone: [])
        let c = p.cappedAtWarning(lowerBecomes: "capped")
        XCTAssertEqual(c.overall, RiskLevel.cantTell)
        XCTAssertTrue(c.rooms.isEmpty)
        XCTAssertTrue(c.zone.isEmpty)
    }

    // MARK: - SpotHeat.bestSpot (BEST SPOT)

    func testDemoHouseGeometryAssumption() {
        // The tests below place squares by distance east of the demo house; check that first.
        let house = HouseModel.demo
        XCTAssertEqual(house.distanceToOutline(from: eastOfDemo(3)), 3, accuracy: 1e-6)
        XCTAssertEqual(house.distanceToOutline(from: eastOfDemo(8)), 8, accuracy: 1e-6)
        XCTAssertFalse(SpotHeat.isInsideBuilding(eastOfDemo(3), house: house))
        XCTAssertTrue(SpotHeat.yardRect(.default, house: house).contains(eastOfDemo(8)))
    }

    func testBestSpotIsNilWithNoSquares() {
        XCTAssertNil(SpotHeat.bestSpot([], house: HouseModel.demo, yard: .default))
    }

    func testBestSpotIsNilWhenNoSquareIsGreen() {
        let zone = [
            ZoneCell(center: eastOfDemo(8), level: .cantTell, worstPPM: 0.001),
            ZoneCell(center: eastOfDemo(7), level: .cantTell),
            ZoneCell(center: eastOfDemo(6.5), level: .higher, worstPPM: 30),
            ZoneCell(center: eastOfDemo(1), level: .higher, worstPPM: 0),
        ]
        XCTAssertNil(SpotHeat.bestSpot(zone, house: HouseModel.demo, yard: .default))
    }

    func testBestSpotNeverPicksAGreenSquareInsideTwentyFeet() {
        // Even if a square inside 20 ft somehow came in green with the lowest ppm, it is not offered.
        let house = HouseModel.demo
        let near = [
            ZoneCell(center: eastOfDemo(1), level: .lower, worstPPM: 0),
            ZoneCell(center: eastOfDemo(3), level: .lower, worstPPM: 0.0001),
            ZoneCell(center: eastOfDemo(SafetyRules.cpscFloorMeters - 0.01), level: .lower, worstPPM: 0.0001),
            ZoneCell(center: eastOfDemo(SafetyRules.greenMinMeters - 0.01), level: .lower, worstPPM: 0.0001),
        ]
        XCTAssertNil(SpotHeat.bestSpot(near, house: house, yard: .default))

        let far = ZoneCell(center: eastOfDemo(8), level: .lower, worstPPM: 0.05)
        let best = SpotHeat.bestSpot(near + [far], house: house, yard: .default)
        XCTAssertNotNil(best)
        if let best {
            XCTAssertEqual(best.point, far.center)
            XCTAssertEqual(best.level, RiskLevel.lower)
            XCTAssertGreaterThanOrEqual(best.distanceToOutline, SafetyRules.greenMinMeters)
            XCTAssertGreaterThanOrEqual(house.distanceToOutline(from: best.point), SafetyRules.greenMinMeters)
        }
    }

    func testBestSpotPicksTheLowestPPMGreenSquare() {
        let zone = [
            ZoneCell(center: eastOfDemo(7), level: .lower, worstPPM: 0.08),
            ZoneCell(center: eastOfDemo(8), level: .lower, worstPPM: 0.02),
            ZoneCell(center: eastOfDemo(8.5), level: .cantTell, worstPPM: 0.0),   // yellow: never picked
            ZoneCell(center: CGPoint(x: 7.5 + 6.5, y: 3), level: .lower),        // no ppm: ranked last (off the row, so no green neighbours: lowest ppm still decides)
        ]
        let best = SpotHeat.bestSpot(zone, house: HouseModel.demo, yard: .default)
        XCTAssertEqual(best?.point, eastOfDemo(8))
        XCTAssertEqual(best?.level, RiskLevel.lower)
    }

    func testBestSpotIgnoresGreenSquaresOutsideTheYard() {
        // The default yard reaches 30 ft (9.144 m) past the outline box; 15 m is outside it.
        let zone = [ZoneCell(center: eastOfDemo(15), level: .lower, worstPPM: 0.0)]
        XCTAssertNil(SpotHeat.bestSpot(zone, house: HouseModel.demo, yard: .default))
    }

    func testBestSpotOverAWholeGreenGridIsAlwaysGreenAndPastTheFloor() {
        // A whole yard of squares marked green, with the ppm LOWEST next to the house (the worst
        // temptation): BEST SPOT must still be a green square at least 20 ft out.
        let house = HouseModel.demo
        let palette: [RiskLevel] = [.lower, .lower, .cantTell, .higher]
        var zone: [ZoneCell] = []
        var y = -15.0
        while y <= 15 {
            var x = -18.0
            while x <= 18 {
                let p = CGPoint(x: x, y: y)
                let d = house.distanceToOutline(from: p)
                let shade = palette[Int((abs(x) + abs(y)).rounded()) % 4]
                zone.append(ZoneCell(center: p, level: shade, worstPPM: d * 0.01))
                x += 0.75
            }
            y += 0.75
        }
        for yard in [YardExtent.default,
                     YardExtent(top: YardExtent.maxMeters, bottom: YardExtent.maxMeters,
                                left: YardExtent.maxMeters, right: YardExtent.maxMeters),
                     YardExtent(top: 7, bottom: 7, left: 7, right: 7)] {
            guard let best = SpotHeat.bestSpot(zone, house: house, yard: yard) else {
                XCTFail("expected a green square past 20 ft in yard \(yard)")
                continue
            }
            XCTAssertEqual(best.level, RiskLevel.lower)
            XCTAssertGreaterThanOrEqual(house.distanceToOutline(from: best.point), SafetyRules.greenMinMeters)
            let cell = zone.first { $0.center == best.point }
            XCTAssertEqual(cell?.level, RiskLevel.lower)
        }
        // A yard of 5 ft each side has no room 20 ft out: no BEST SPOT at all.
        let tiny = YardExtent(top: YardExtent.minMeters, bottom: YardExtent.minMeters,
                              left: YardExtent.minMeters, right: YardExtent.minMeters)
        XCTAssertNil(SpotHeat.bestSpot(zone, house: house, yard: tiny))
    }

    // MARK: - CoreMLPredictor.otherHours

    func testOtherHoursDropsTheChosenHourAndDuplicates() {
        let a = Weather(windSpeed: 2, windFromDegrees: 180, outdoorTempC: 4)
        let b = Weather(windSpeed: 4, windFromDegrees: 200, outdoorTempC: 3)
        let c = Weather(windSpeed: 6, windFromDegrees: 220, outdoorTempC: 2)
        XCTAssertEqual(CoreMLPredictor.otherHours([a, b, a, c, b, c], besides: a), [b, c])
        XCTAssertEqual(CoreMLPredictor.otherHours([b, b, b], besides: a), [b])
        XCTAssertEqual(CoreMLPredictor.otherHours([a, a], besides: a), [Weather]())
        XCTAssertEqual(CoreMLPredictor.otherHours([], besides: a), [Weather]())
        // The chosen hour need not be in the list.
        XCTAssertEqual(CoreMLPredictor.otherHours([c, b], besides: calm), [c, b])
    }

    // MARK: - PredictionRecord (History)

    private func record(overall: RiskLevel, roomLevel: RiskLevel, isPlaceholder: Bool,
                        demo: Bool = false) -> PredictionRecord {
        let rooms = [RoomResult(id: UUID(), name: "Bedroom 1", isBedroom: true, peakPPM: 0.01,
                                level: roomLevel, reason: "test")]
        let p = Prediction(rooms: rooms, overall: overall, headline: "test", nearestOpeningMeters: 10,
                           isPlaceholder: isPlaceholder, openingIntensity: [:], zone: [])
        return PredictionRecord(prediction: p, weather: calm, generatorType: .conventional,
                                usingDemoHouse: demo)
    }

    func testDemoHouseRecordNeverReadsBackAsLower() {
        let rec = record(overall: .lower, roomLevel: .lower, isPlaceholder: false, demo: true)
        XCTAssertEqual(rec.overallLevel, RiskLevel.cantTell)
    }

    func testPlaceholderRecordNeverReadsBackAsLower() throws {
        var rec = record(overall: .lower, roomLevel: .lower, isPlaceholder: true)
        XCTAssertEqual(rec.overallLevel, RiskLevel.cantTell)
        XCTAssertEqual(rec.level(forRoom: nil), RiskLevel.cantTell)
        XCTAssertEqual(rec.level(forRoom: "Bedroom 1"), RiskLevel.cantTell)

        // An old record (saved before the three levels) is no different.
        rec.ruleVersion = nil
        XCTAssertEqual(rec.overallLevel, RiskLevel.cantTell)
        XCTAssertEqual(rec.level(forRoom: "Bedroom 1"), RiskLevel.cantTell)

        // Saved to disk and read back: still never green.
        let data = try JSONEncoder().encode(rec)
        let back = try JSONDecoder().decode(PredictionRecord.self, from: data)
        XCTAssertEqual(back.overallLevel, RiskLevel.cantTell)
        XCTAssertEqual(back.level(forRoom: "Bedroom 1"), RiskLevel.cantTell)
    }

    func testPlaceholderRecordKeepsHighRisk() {
        let rec = record(overall: .higher, roomLevel: .higher, isPlaceholder: true)
        XCTAssertEqual(rec.overallLevel, RiskLevel.higher)
        XCTAssertEqual(rec.level(forRoom: "Bedroom 1"), RiskLevel.higher)
    }

    func testModelRecordKeepsItsLevel() {
        let rec = record(overall: .lower, roomLevel: .lower, isPlaceholder: false).atDistance(10)
        XCTAssertEqual(rec.overallLevel, RiskLevel.lower)
        XCTAssertEqual(rec.ruleVersion, PredictionRecord.currentRule)
        // With no saved distance, a green record can't show it passed the green floor: Warning.
        XCTAssertEqual(record(overall: .lower, roomLevel: .lower, isPlaceholder: false).overallLevel, RiskLevel.cantTell)
    }

    func testRiskLevelStorageKeysUnchanged() {
        XCTAssertEqual(RiskLevel.higher.rawValue, "Higher risk")
        XCTAssertEqual(RiskLevel.cantTell.rawValue, "Can't tell - move it farther")
        XCTAssertEqual(RiskLevel.lower.rawValue, "Lower predicted CO")
        XCTAssertEqual(RiskLevel.higher.label, "High risk")
        XCTAssertEqual(RiskLevel.cantTell.label, "Warning")
        XCTAssertEqual(RiskLevel.lower.label, "Lower risk")
    }

    // MARK: - GeneratorType

    func testGeneratorEmissionRates() {
        XCTAssertEqual(GeneratorType.lowCO.coKgPerHour, 0.15)
        XCTAssertEqual(GeneratorType.conventional.coKgPerHour, 1.0)
        XCTAssertEqual(GeneratorType.unknown.coKgPerHour, 1.0)
        // Only the CO-reducing type gets the lower rate.
        let reduced = GeneratorType.allCases.filter { $0.coKgPerHour < 1.0 }
        XCTAssertEqual(reduced, [GeneratorType.lowCO])
    }

    func testGeneratorStorageKeysUnchanged() {
        XCTAssertEqual(GeneratorType.unknown.rawValue, "Not sure")
        XCTAssertEqual(GeneratorType.conventional.rawValue, "Conventional")
        XCTAssertEqual(GeneratorType.lowCO.rawValue, "CO-reducing (UL 2201 / PGMA G300)")
        XCTAssertEqual(GeneratorType.allCases.count, 3)
        for t in GeneratorType.allCases {
            XCTAssertEqual(GeneratorType(rawValue: t.rawValue), t)
        }
    }

    // MARK: - GeneratorSize (emission scale)

    func testEverySizeScaleIsAtLeastOne() {
        // A size may only make an answer more cautious, never lower the 1 kg/h validated rate.
        for size in GeneratorSize.allCases {
            XCTAssertGreaterThanOrEqual(size.emissionScale, 1.0, "\(size)")
        }
    }

    func testNotSureSizeUsesTheLargestScale() {
        let largest = GeneratorSize.allCases.map(\.emissionScale).max() ?? 0
        XCTAssertEqual(GeneratorSize.unknown.emissionScale, largest)
        XCTAssertEqual(GeneratorSize.largestScale, largest)
    }

    func testKgPerHourIsTypeTimesSize() {
        for type in GeneratorType.allCases {
            for size in GeneratorSize.allCases {
                XCTAssertEqual(Emission.coKgPerHour(type: type, size: size),
                               type.coKgPerHour * size.emissionScale, accuracy: 1e-12)
                XCTAssertGreaterThanOrEqual(Emission.coKgPerHour(type: type, size: size), type.coKgPerHour)
            }
        }
        XCTAssertEqual(Emission.coKgPerHour(type: .conventional, size: .large), 3.0, accuracy: 1e-12)
        XCTAssertEqual(Emission.coKgPerHour(type: .conventional, size: .medium), 1.5, accuracy: 1e-12)
        XCTAssertEqual(Emission.coKgPerHour(type: .conventional, size: .small), 1.0, accuracy: 1e-12)
        XCTAssertEqual(Emission.coKgPerHour(type: .unknown, size: .unknown), 3.0, accuracy: 1e-12)
        XCTAssertEqual(Emission.coKgPerHour(type: .lowCO, size: .small), 0.15, accuracy: 1e-12)
    }

    func testGeneratorSizeStorageKeysUnchanged() {
        XCTAssertEqual(GeneratorSize.unknown.rawValue, "Not sure")
        XCTAssertEqual(GeneratorSize.small.rawValue, "Small")
        XCTAssertEqual(GeneratorSize.medium.rawValue, "Medium")
        XCTAssertEqual(GeneratorSize.large.rawValue, "Large")
        XCTAssertEqual(GeneratorSize.stored(nil), .unknown)
        XCTAssertEqual(GeneratorSize.stored("garbage"), .unknown)
        for size in GeneratorSize.allCases {
            XCTAssertEqual(GeneratorSize.stored(size.rawValue), size)
            XCTAssertFalse(size.label.lowercased().contains("safe"))
        }
    }

    func testOldRecordWithoutSizeReadsAsNotSure() throws {
        let rec = record(overall: .cantTell, roomLevel: .cantTell, isPlaceholder: false)
        XCTAssertEqual(rec.generatorSize, GeneratorSize.unknown.rawValue)
        // A file saved before sizes existed has no generatorSize key at all.
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(rec)) as? [String: Any])
        json.removeValue(forKey: "generatorSize")
        let old = try JSONDecoder().decode(PredictionRecord.self,
                                           from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.generatorSize)
        XCTAssertEqual(old.generatorSizeLabel, GeneratorSize.unknown.label)
    }

    func testOldWatchedSpotWithoutSizeReadsAsNotSure() throws {
        let spot = WatchedSpot(generator: GeneratorPlacement(position: CGPoint(x: 8, y: 0), exhaustAngle: 0),
                               generatorType: .conventional, yearBuilt: .y1980to2000,
                               usingDemoHouse: true, house: nil, generatorSize: .small)
        XCTAssertEqual(spot.size, .small)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(spot)) as? [String: Any])
        json.removeValue(forKey: "generatorSize")
        let old = try JSONDecoder().decode(WatchedSpot.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.size, .unknown)
        XCTAssertFalse(old.isSameSpot(as: spot))   // a different size is a different spot
    }
}

// MARK: - The 20 ft line, the live-forecast button and hours with no wind direction (Dec 17)

extension DecisionRuleTests {

    // The reason shown above the Results button must name that button exactly.
    func testNeedsForecastReasonNamesTheRealButton() {
        XCTAssertEqual(SafetyRules.liveForecastButtonTitle, "Get the live forecast")
        XCTAssertTrue(SafetyRules.needsForecastReason.contains("Tap Get the live forecast."),
                      SafetyRules.needsForecastReason)
        XCTAssertFalse(SafetyRules.needsForecastReason.contains("Use live weather"))
        XCTAssertTrue(SafetyRules.needsForecastHeadline(distanceToOutline: 7.6).contains("Get the live forecast"))
        XCTAssertFalse(hasWordSafe(SafetyRules.needsForecastReason))
    }

    // The 20 ft line is 20 ft (cpscFloorMeters) from the house OUTLINE everywhere: the box
    // distanceToOutline measures to, garage included. Not a circle around each opening.
    func testTwentyFootRingIsCPSCDistanceFromTheOutline() throws {
        let floorM = SafetyRules.cpscFloorMeters
        var withGarage = HouseModel.demo
        withGarage.garageRects = [CGRect(x: 7.5, y: -3, width: 6, height: 6)]   // sticks out east
        for house in [HouseModel.demo, withGarage] {
            let box = try XCTUnwrap(house.twentyFootOutlineBox)
            // the box holds the whole building (walls, rooms, garage)
            XCTAssertTrue(box.insetBy(dx: -1e-6, dy: -1e-6).contains(house.buildingBounds))
            XCTAssertEqual(house.distanceToOutline(from: CGPoint(x: box.maxX, y: box.midY)), 0, accuracy: 1e-9)
            let ring = house.twentyFootRing()
            XCTAssertFalse(ring.isEmpty)
            for p in ring {
                XCTAssertEqual(house.distanceToOutline(from: p), floorM, accuracy: 1e-6)
            }
            // the ring's radius past each side is exactly the CPSC distance
            XCTAssertEqual(Double(ring.map(\.x).max()! - box.maxX), floorM, accuracy: 1e-9)
            XCTAssertEqual(Double(box.minX - ring.map(\.x).min()!), floorM, accuracy: 1e-9)
            XCTAssertEqual(Double(ring.map(\.y).max()! - box.maxY), floorM, accuracy: 1e-9)
            XCTAssertEqual(Double(box.minY - ring.map(\.y).min()!), floorM, accuracy: 1e-9)
        }
        // the garage moves the line: 20 ft east of the garage, not of the house
        let east = withGarage.twentyFootRing().map(\.x).max()!
        XCTAssertEqual(Double(east), 13.5 + floorM, accuracy: 1e-9)
        // the 3D dashes lie on the same line (a dash end is never inside 20 ft by more than a hair)
        for (a, b) in HouseSceneBuilder.dashSegments(closed: withGarage.twentyFootRing(), dash: 0.55, gap: 0.45) {
            XCTAssertEqual(withGarage.distanceToOutline(from: a), floorM, accuracy: 0.02)
            XCTAssertEqual(withGarage.distanceToOutline(from: b), floorM, accuracy: 0.02)
        }
    }

    func testEmptyPlanHasNoTwentyFootLine() {
        let empty = HouseModel(walls: [], openings: [], rooms: [])
        XCTAssertNil(empty.twentyFootOutlineBox)
        XCTAssertTrue(empty.twentyFootRing().isEmpty)
        XCTAssertNil(HouseSceneBuilder.nearestOutlinePoint(to: .zero, house: empty))
    }

    // The 3D distance line ends on the outline, so its length is distanceToOutline.
    func testDistanceLineEndsOnTheOutline() throws {
        let house = HouseModel.demo
        for g in [eastOfDemo(3), eastOfDemo(8), CGPoint(x: 12, y: 11), CGPoint(x: -14, y: -9)] {
            let o = try XCTUnwrap(HouseSceneBuilder.nearestOutlinePoint(to: g, house: house))
            XCTAssertEqual(Double(hypot(o.x - g.x, o.y - g.y)), house.distanceToOutline(from: g), accuracy: 1e-6)
            XCTAssertEqual(house.distanceToOutline(from: o), 0, accuracy: 1e-6)
        }
        // feet are rounded down and never read 20 while under 20 ft
        XCTAssertEqual(HouseDistanceCue.feet(SafetyRules.cpscFloorMeters - 0.01), 19)
    }

    func testDashSegmentsCutAClosedLineEvenly() {
        // a 10 m square: 40 m around, 1 m dashes with 1 m gaps = 20 dashes
        let square = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 10)]
        let dashes = HouseSceneBuilder.dashSegments(closed: square, dash: 1, gap: 1)
        XCTAssertEqual(dashes.count, 20)
        for (a, b) in dashes {
            XCTAssertLessThanOrEqual(Double(hypot(b.x - a.x, b.y - a.y)), 1 + 1e-9)
        }
        XCTAssertTrue(HouseSceneBuilder.dashSegments(closed: [], dash: 1, gap: 1).isEmpty)
        XCTAssertTrue(HouseSceneBuilder.dashSegments(closed: square, dash: 0, gap: 1).isEmpty)
    }

    // An hourly-check hour with wind but no direction is flagged all the way to the predictor's
    // Weather (GreenGates gate 3: never green, worst of 8 directions). A calm one is not.
    func testHourlyWeatherWithoutDirectionIsFlagged() {
        let missing = HourlyWeather(date: Date(), windSpeed: 3, windFromDegrees: 200, outdoorTempC: 0,
                                    isForecast: true, basis: "NWS forecast", directionMissing: true)
        XCTAssertNil(missing.reportedWindFromDegrees)
        XCTAssertTrue(missing.weather.windDirectionMissing)
        XCTAssertEqual(missing.weather.windFromDegrees, 200)       // a stand-in, for drawings only
        XCTAssertEqual(missing.weather.windSpeed, 3)
        XCTAssertTrue(missing.isUsable)
        XCTAssertEqual(missing.predictionWeather(indoorTempC: 21).indoorTempC, 21)
        XCTAssertTrue(missing.predictionWeather(indoorTempC: 21).windDirectionMissing)

        var calm = missing
        calm.windSpeed = 0
        XCTAssertFalse(calm.weather.windDirectionMissing, "a calm hour with no direction is not marked")

        let given = HourlyWeather(date: Date(), windSpeed: 3, windFromDegrees: 90, outdoorTempC: 0,
                                  isForecast: false, basis: "NWS observation KAUS")
        XCTAssertFalse(given.directionMissing)                     // the default
        XCTAssertEqual(given.reportedWindFromDegrees, 90)
        XCTAssertFalse(given.weather.windDirectionMissing)
        XCTAssertEqual(given.weather.windFromDegrees, 90)
    }

    // The live forecast's starting weather is flagged the same way when its calmest hour has wind
    // but no direction.
    func testLiveForecastStartingWeatherFlagsMissingDirection() throws {
        let now = Date()
        let noDirection = [WeatherHour(start: now, windSpeed: 2, windFromDegrees: nil, tempC: 1),
                           WeatherHour(start: now.addingTimeInterval(3600), windSpeed: 4, windFromDegrees: 90, tempC: 3)]
        let w = try XCTUnwrap(WeatherService.worstCase(of: noDirection, fallbackWindFrom: 225))
        XCTAssertTrue(w.windDirectionMissing)
        XCTAssertEqual(w.windFromDegrees, 225)
        XCTAssertEqual(w.windSpeed, 2)
        XCTAssertEqual(w.outdoorTempC, 1)

        let withDirection = [WeatherHour(start: now, windSpeed: 2, windFromDegrees: 180, tempC: 1)]
        let v = try XCTUnwrap(WeatherService.worstCase(of: withDirection, fallbackWindFrom: 225))
        XCTAssertFalse(v.windDirectionMissing)
        XCTAssertEqual(v.windFromDegrees, 180)
    }
}

// MARK: - Answers worked out off the main thread: Working…, History words, the map's 20 FT line (Dec 17)

extension DecisionRuleTests {

    // Results shows "Working…" (not "No prediction yet", not a verdict) only while the first answer
    // is on its way: the stand-in has no rooms yet. Once rooms are there the stand-in's Warning shows.
    func testResultsWaitsForTheFirstAnswerOnlyWhileWorking() {
        let standIn = PredictionWorkflow.working(from: nil, keepZone: true, nearestOpeningMeters: 3)
        XCTAssertTrue(ResultsView.isFirstAnswerPending(standIn, isPredicting: true))
        XCTAssertTrue(ResultsView.isFirstAnswerPending(nil, isPredicting: true))
        XCTAssertFalse(ResultsView.isFirstAnswerPending(nil, isPredicting: false))
        XCTAssertFalse(ResultsView.isFirstAnswerPending(standIn, isPredicting: false))
        let rooms = [RoomResult(id: UUID(), name: "Bedroom 1", isBedroom: true, peakPPM: 30,
                                level: .higher, reason: "test")]
        let shown = Prediction(rooms: rooms, overall: .higher, headline: "test", nearestOpeningMeters: 3,
                               isPlaceholder: false, openingIntensity: [:], zone: [])
        let working = PredictionWorkflow.working(from: shown, keepZone: false, nearestOpeningMeters: 3)
        XCTAssertFalse(ResultsView.isFirstAnswerPending(working, isPredicting: true))
        // A red answer stays red (with its number) while it's rechecked, so the stand-in keeps High risk.
        XCTAssertEqual(working.overall, .higher)
        // A non-red last answer: the stand-in shows no number anywhere (big number and rooms).
        let warnRooms = [RoomResult(id: UUID(), name: "Bedroom 1", isBedroom: true, peakPPM: 5,
                                    level: .cantTell, reason: "test")]
        let shownWarning = Prediction(rooms: warnRooms, overall: .cantTell, headline: "test", nearestOpeningMeters: 3,
                                      isPlaceholder: false, openingIntensity: [:], zone: [])
        let workingWarning = PredictionWorkflow.working(from: shownWarning, keepZone: false, nearestOpeningMeters: 3)
        XCTAssertFalse(ResultsView.isFirstAnswerPending(workingWarning, isPredicting: true))
        XCTAssertNotEqual(workingWarning.overall, .lower)
        XCTAssertTrue(workingWarning.rooms.allSatisfy { !SafetyRules.showsRoomPPM(room: $0.level, overall: workingWarning.overall) })
    }

    // A record whose wind had no direction says so instead of showing the stand-in direction, and
    // older files (no such key) still open and read as before.
    func testHistoryRecordSaysNoDirectionWhenTheHourHadNone() throws {
        var noDirection = calm
        noDirection.windDirectionMissing = true
        let p = Prediction(rooms: [RoomResult(id: UUID(), name: "Kitchen", isBedroom: false, peakPPM: 2,
                                              level: .cantTell, reason: "")],
                           overall: .cantTell, headline: "test", nearestOpeningMeters: 7,
                           isPlaceholder: false, openingIntensity: [:], zone: [])
        let flagged = PredictionRecord(prediction: p, weather: noDirection, generatorType: .conventional,
                                       usingDemoHouse: false)
        XCTAssertTrue(flagged.isWindDirectionMissing)
        XCTAssertEqual(flagged.windText, "wind 7 mph, no direction")
        XCTAssertFalse(flagged.windText.contains("from"))

        let plain = PredictionRecord(prediction: p, weather: calm, generatorType: .conventional,
                                     usingDemoHouse: false)
        XCTAssertFalse(plain.isWindDirectionMissing)
        XCTAssertTrue(plain.windText.hasPrefix("wind 7 mph from "), plain.windText)

        // a file saved before the flag existed
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(flagged)) as? [String: Any])
        json.removeValue(forKey: "windDirectionMissing")
        json.removeValue(forKey: "distanceToOutlineMeters")
        let old = try JSONDecoder().decode(PredictionRecord.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.windDirectionMissing)
        XCTAssertNil(old.distanceToOutlineMeters)
        XCTAssertFalse(old.isWindDirectionMissing)
        XCTAssertTrue(old.windText.contains(" from "))
    }

    // The History distance is labelled by what it really is: the house outline when saved, else the
    // opening distance older records kept, never one passed off as the other.
    func testHistoryDistanceIsLabelledTruthfully() {
        let p = Prediction(rooms: [], overall: .cantTell, headline: "test", nearestOpeningMeters: 7.3152,
                           isPlaceholder: false, openingIntensity: [:], zone: [])
        let withOutline = PredictionRecord(prediction: p, weather: calm, generatorType: .conventional,
                                           usingDemoHouse: false, distanceToOutline: 6.096)
        XCTAssertEqual(withOutline.distanceCaption, "20 ft from the house")
        XCTAssertEqual(withOutline.distanceSentence, "20 feet from the house")

        let older = PredictionRecord(prediction: p, weather: calm, generatorType: .conventional,
                                     usingDemoHouse: false)
        XCTAssertEqual(older.distanceCaption, "24 ft to nearest opening")
        XCTAssertEqual(older.distanceSentence, "24 feet to nearest opening")

        let none = Prediction(rooms: [], overall: .cantTell, headline: "test",
                              nearestOpeningMeters: HouseModel.noOpeningDistance,
                              isPlaceholder: false, openingIntensity: [:], zone: [])
        let noOpening = PredictionRecord(prediction: none, weather: calm, generatorType: .conventional,
                                         usingDemoHouse: false)
        XCTAssertEqual(noOpening.distanceCaption, "no opening marked")
        XCTAssertEqual(PredictionRecord.feetText(.nan), "—")
        XCTAssertEqual(PredictionRecord.feetText(-1), "—")
    }

    // The room note for an hour with no wind direction never says "forecast": History also shows
    // observed (past) hours.
    func testMissingDirectionNoteIsNeutral() {
        let note = GreenGates.missingDirectionNote
        XCTAssertFalse(note.lowercased().contains("forecast"), note)
        XCTAssertTrue(note.contains("worst of 8 wind directions"), note)
        XCTAssertFalse(hasWordSafe(note))
        XCTAssertEqual(NorthSafety.SweepCause.directionMissing.note, note)
    }

    // The Results map's 20 FT line is drawn from the very box distanceToOutline measures to
    // (garage included), and falls back to the old box only for an empty plan.
    func testSpotMapTwentyFootBoxIsTheRuleBox() throws {
        var withGarage = HouseModel.demo
        withGarage.garageRects = [CGRect(x: 7.5, y: -3, width: 6, height: 6)]
        for house in [HouseModel.demo, withGarage] {
            let box = SpotHeat.twentyFootBox(house)
            let ruleBox = try XCTUnwrap(house.twentyFootOutlineBox)
            XCTAssertEqual(box, ruleBox)
            let floorM = SafetyRules.cpscFloorMeters
            // the straight parts of the map's ring are exactly 20 ft from the outline
            for p in [CGPoint(x: box.maxX + floorM, y: box.midY), CGPoint(x: box.minX - floorM, y: box.midY),
                      CGPoint(x: box.midX, y: box.maxY + floorM), CGPoint(x: box.midX, y: box.minY - floorM)] {
                XCTAssertEqual(house.distanceToOutline(from: p), floorM, accuracy: 1e-6)
            }
        }
        let empty = HouseModel(walls: [], openings: [], rooms: [])
        XCTAssertEqual(SpotHeat.twentyFootBox(empty), SpotHeat.buildingBox(empty))
    }
    // MARK: - Judge review B (Dec 17): fields kept, unrated results, new text, privacy

    // withHeadline and cappedAtWarning keep every field: the GreenGates reason, the map's hours and
    // the "couldn't work it out" flag.
    func testWithHeadlineAndCappedAtWarningKeepEveryField() {
        let room = RoomResult(id: UUID(), name: "Bedroom", isBedroom: true, peakPPM: 0.5, level: .lower, reason: "g")
        let p = Prediction(rooms: [room], overall: .lower, headline: "h", nearestOpeningMeters: 9,
                           isPlaceholder: false, openingIntensity: [:],
                           zone: [ZoneCell(center: CGPoint(x: 0, y: 20), level: .lower, worstPPM: 1)],
                           zoneHours: 4, greenGateReason: "gate reason")
        let h = p.withHeadline("new")
        XCTAssertEqual(h.headline, "new")
        XCTAssertEqual(h.greenGateReason, "gate reason")
        XCTAssertEqual(h.zoneHours, 4)
        XCTAssertFalse(h.didNotRun)
        let c = p.cappedAtWarning(lowerBecomes: "capped")
        XCTAssertEqual(c.overall, .cantTell)
        XCTAssertEqual(c.headline, "capped")
        XCTAssertEqual(c.greenGateReason, "gate reason")
        XCTAssertEqual(c.zoneHours, 4)
        XCTAssertFalse(c.didNotRun)
        let failed = CoreMLPredictor.didNotRunPrediction(nearestOpeningMeters: 3)
        XCTAssertTrue(failed.withHeadline("x").didNotRun)
        XCTAssertTrue(failed.cappedAtWarning(lowerBecomes: "x").didNotRun)
    }

    // The model throwing is not a rating: no rooms, no map, never green, no number, plain words.
    func testCouldNotWorkOutIsNotARating() {
        let p = CoreMLPredictor.didNotRunPrediction(nearestOpeningMeters: 3)
        XCTAssertTrue(p.didNotRun)
        XCTAssertTrue(p.rooms.isEmpty)
        XCTAssertTrue(p.zone.isEmpty)
        XCTAssertNotEqual(p.overall, .lower)
        XCTAssertEqual(p.headline, "Heme couldn't work out this spot. Treat it as Warning: CO could still reach dangerous levels. Try again or move it.")
        XCTAssertFalse(p.headline.contains("ppm"))
    }

    // New shown text: never the word "safe", the model caption stays one short line.
    @MainActor
    func testNewShownTextNeverSaysSafe() {
        let texts = [
            CoreMLPredictor.didNotRunReason,
            PredictionWorkflow.workingHeadline,
            PredictionWorkflow.workingHeadlineHigh,
            PredictionWorkflow.exampleWeatherNote,
            SafetyView.privacyLine,
            ResultsView.modelCaption(version: "3.0"),
            ResultsView.modelSentence(version: "3.0"),
        ]
        for t in texts { XCTAssertFalse(hasWordSafe(t), t) }
        XCTAssertEqual(ResultsView.modelCaption(version: "3.0"),
                       "MODEL 3.0 · SIMULATION TESTS · 12 NIST PLANS · SEE HOW IT STAYS CAUTIOUS")
        XCTAssertEqual(ResultsView.modelCaption(version: "?"),
                       "MODEL · SIMULATION TESTS · 12 NIST PLANS · SEE HOW IT STAYS CAUTIOUS")
        XCTAssertEqual(ResultsView.modelCaption(version: nil),
                       "MODEL · SIMULATION TESTS · 12 NIST PLANS · SEE HOW IT STAYS CAUTIOUS")
        XCTAssertFalse(ResultsView.modelCaption(version: "3.0").contains("\n"))
        XCTAssertEqual(SafetyView.privacyLine,
                       "Your scan and history stay on this phone, protected by its passcode. Delete them anytime.")
    }

    // "Delete all my data" removes every Heme setting (and any later "heme." one), nothing else.
    func testDeleteAllDataRemovesEveryHemeSetting() throws {
        let suite = "GenSpotTests.delete.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for key in [SavedGenerator.key, AppState.yardKey, HourlyCheck.lastCheckKey,
                    RedAlertNotifier.sentKey, "heme.history.room"] {
            XCTAssertTrue(HemeLocalData.settingsKeys.contains(key), key)
        }
        for key in HemeLocalData.settingsKeys { defaults.set("x", forKey: key) }
        defaults.set(1, forKey: "heme.added.later")
        defaults.set(true, forKey: RedAlertNotifier.askedPermissionKey)
        defaults.set("keep", forKey: "another.app.key")
        HemeLocalData.removeSettings(from: defaults)
        for key in HemeLocalData.settingsKeys { XCTAssertNil(defaults.object(forKey: key), key) }
        XCTAssertNil(defaults.object(forKey: "heme.added.later"))
        XCTAssertEqual(defaults.string(forKey: "another.app.key"), "keep")
        XCTAssertTrue(defaults.bool(forKey: RedAlertNotifier.askedPermissionKey),
                      "only says Heme asked once; iOS keeps the answer anyway")
    }

    // The scan files go; other files stay. Protecting a folder never fails loudly.
    func testDeleteAllDataRemovesTheScanFiles() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("heme-delete-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in HemeLocalData.scanFileNames + ["other.txt"] {
            try Data("x".utf8).write(to: folder.appendingPathComponent(name))
        }
        HemeLocalData.protectFiles(in: folder)
        HemeLocalData.deleteScanFiles(in: folder)
        for name in HemeLocalData.scanFileNames {
            XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path), name)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("other.txt").path))
        XCTAssertTrue(HemeLocalData.scanFileNames.contains("house_plan.json"))
        XCTAssertTrue(HemeLocalData.allFileNames.contains("prediction_history.json"))
        XCTAssertTrue(HemeLocalData.allFileNames.contains("watched_spot.json"))
    }
}

/// Leftovers: the no-green text and the delete-all-data generation check (pure helpers only; the
/// real deleteAllData() would wipe the user's real scan, so it is never called here).
final class LeftoversRuleTests: XCTestCase {
    func testNoGreenTextNamesHouseReasonInsteadOfYard() {
        let reason = GreenGates.basementUnansweredReason
        let text = SafetyRules.noGreenText(houseBlock: reason)
        XCTAssertTrue(text.contains(reason))
        XCTAssertTrue(text.contains("Keep working CO alarms on."))
        XCTAssertFalse(text.contains("No lower-risk spot in this yard"))
        XCTAssertFalse(text.lowercased().contains("safe"))
    }

    func testNoGreenTextKeepsYardTextWithoutHouseReason() {
        XCTAssertEqual(SafetyRules.noGreenText(houseBlock: nil), SafetyRules.noLowerSpot)
        XCTAssertEqual(SafetyRules.noGreenText(houseBlock: "  "), SafetyRules.noLowerSpot)
    }

    func testResultIsStaleAfterGenerationBump() {
        var generation = 0
        let started = generation
        XCTAssertFalse(SafetyRules.resultIsStale(startedGeneration: started, currentGeneration: generation))
        generation += 1     // what deleteAllData() does
        XCTAssertTrue(SafetyRules.resultIsStale(startedGeneration: started, currentGeneration: generation))
        XCTAssertFalse(SafetyRules.resultIsStale(startedGeneration: generation, currentGeneration: generation))
    }
}
