import XCTest
import CoreGraphics
@testable import GenSpot

/// RuleCompare: the two short Results captions that show where Heme differs from a distance rule.
/// Pure; touches no saved user data. Neither line may change a level or contain "safe".
final class RuleCompareTests: XCTestCase {

    private let feet = 0.3048

    private func houseNorth() -> HouseModel {
        var h = HouseModel.demo
        h.setNorthByHand(planNorthDeg: 0)
        return h
    }

    private var houseNoNorth: HouseModel {
        var h = HouseModel.demo
        h.planNorthDeg = nil
        h.northAccuracyDeg = nil
        h.northSource = .unknown
        return h
    }

    /// A square `ft` feet east of the demo house's outline (the box edge is at x = 7.5), `y` metres up the plan.
    private func square(_ ft: Double, _ level: RiskLevel, y: Double = 0) -> ZoneCell {
        ZoneCell(center: CGPoint(x: 7.5 + ft * feet, y: y), level: level, worstPPM: level == .cantTell ? nil : 1)
    }

    private func hasSafe(_ s: String) -> Bool { s.lowercased().contains("safe") }

    // MARK: - spotLine

    func testSpotLineForHighRiskPastTwentyFeet() {
        let line = RuleCompare.spotLine(level: .higher, distanceToOutline: 25 * feet, isWorking: false, didNotRun: false)
        XCTAssertEqual(line, "Past 20 ft, and still High risk. 20 ft is a minimum, not a promise.")
        // exactly at the CPSC floor counts
        XCTAssertNotNil(RuleCompare.spotLine(level: .higher, distanceToOutline: SafetyRules.cpscFloorMeters, isWorking: false, didNotRun: false))
    }

    func testSpotLineIsNilEverywhereElse() {
        XCTAssertNil(RuleCompare.spotLine(level: .higher, distanceToOutline: 15 * feet, isWorking: false, didNotRun: false))
        XCTAssertNil(RuleCompare.spotLine(level: .higher, distanceToOutline: SafetyRules.cpscFloorMeters - 0.01, isWorking: false, didNotRun: false))
        XCTAssertNil(RuleCompare.spotLine(level: .cantTell, distanceToOutline: 25 * feet, isWorking: false, didNotRun: false))
        XCTAssertNil(RuleCompare.spotLine(level: .lower, distanceToOutline: 25 * feet, isWorking: false, didNotRun: false))
        XCTAssertNil(RuleCompare.spotLine(level: .higher, distanceToOutline: 25 * feet, isWorking: true, didNotRun: false))
        XCTAssertNil(RuleCompare.spotLine(level: .higher, distanceToOutline: 25 * feet, isWorking: false, didNotRun: true))
        XCTAssertNil(RuleCompare.spotLine(level: .higher, distanceToOutline: .nan, isWorking: false, didNotRun: false))
        XCTAssertNil(RuleCompare.spotLine(level: .higher, distanceToOutline: .infinity, isWorking: false, didNotRun: false))
    }

    // MARK: - sameDistanceLine

    func testSameDistanceLineNamesTheBandMiddle() {
        // 21-24 ft is the 20-25 ft band: two High risk, two Warning. Its middle is 22.5, shown as 23.
        let zone = [square(21, .higher, y: -1), square(22, .higher, y: 0),
                    square(23, .cantTell, y: 1), square(24, .lower, y: 2)]
        let line = RuleCompare.sameDistanceLine(zone: zone, house: houseNorth(), yard: .default, sweptWind: nil)
        XCTAssertEqual(line?.text, "At about 23 ft, Heme rates part of your yard High risk and part not. Distance alone can't tell them apart.")
        XCTAssertEqual(line?.spoken, "At about 23 feet, Heme rates part of your yard High risk and part not. Distance alone can't tell them apart.")
    }

    func testSameDistanceLineTakesTheNearestQualifyingBand() {
        // The 25-30 ft band qualifies too, but the 20-25 ft band is nearer; a nearer band with only
        // one High risk square does not qualify, so the answer is the 25-30 ft band (27.5 -> 28).
        let far = [square(26, .higher, y: -1), square(27, .higher, y: 0), square(28, .cantTell, y: 1), square(29, .lower, y: 2)]
        let nearOneRed = [square(21, .higher, y: -2), square(22, .cantTell, y: -1), square(23, .cantTell, y: 0)]
        XCTAssertEqual(RuleCompare.sameDistanceLine(zone: nearOneRed + far, house: houseNorth(), yard: .default, sweptWind: nil)?.text.hasPrefix("At about 28 ft"), true)
        let nearOK = nearOneRed + [square(24, .higher, y: 1)]
        XCTAssertEqual(RuleCompare.sameDistanceLine(zone: nearOK + far, house: houseNorth(), yard: .default, sweptWind: nil)?.text.hasPrefix("At about 23 ft"), true)
    }

    func testSameDistanceLineIsNilWhenNothingQualifies() {
        let h = houseNorth()
        // all one level
        let allRed = [square(21, .higher, y: -1), square(22, .higher, y: 0), square(23, .higher, y: 1), square(24, .higher, y: 2)]
        XCTAssertNil(RuleCompare.sameDistanceLine(zone: allRed, house: h, yard: .default, sweptWind: nil))
        let allYellow = allRed.map { ZoneCell(center: $0.center, level: .cantTell, worstPPM: nil) }
        XCTAssertNil(RuleCompare.sameDistanceLine(zone: allYellow, house: h, yard: .default, sweptWind: nil))
        // one High risk and many others in the band
        let oneRed = [square(21, .higher, y: -1), square(22, .cantTell, y: 0), square(23, .cantTell, y: 1), square(24, .lower, y: 2)]
        XCTAssertNil(RuleCompare.sameDistanceLine(zone: oneRed, house: h, yard: .default, sweptWind: nil))
        // red and yellow mixed, but only inside 20 ft
        let inside = [square(10, .higher, y: -1), square(11, .higher, y: 0), square(12, .cantTell, y: 1), square(13, .cantTell, y: 2),
                      square(16, .higher, y: 3), square(17, .higher, y: 4), square(18, .cantTell, y: -2), square(19, .cantTell, y: -3)]
        XCTAssertNil(RuleCompare.sameDistanceLine(zone: inside, house: h, yard: .default, sweptWind: nil))
        // red and yellow split across two bands: neither band has both
        let split = [square(21, .higher, y: -1), square(22, .higher, y: 0), square(26, .cantTell, y: 1), square(27, .cantTell, y: 2)]
        XCTAssertNil(RuleCompare.sameDistanceLine(zone: split, house: h, yard: .default, sweptWind: nil))
        XCTAssertNil(RuleCompare.sameDistanceLine(zone: [], house: h, yard: .default, sweptWind: nil))
    }

    func testSameDistanceLineIsNilWithNorthUnknownOrASweptWind() {
        let mixed = [square(21, .higher, y: -1), square(22, .higher, y: 0), square(23, .cantTell, y: 1), square(24, .lower, y: 2)]
        XCTAssertNotNil(RuleCompare.sameDistanceLine(zone: mixed, house: houseNorth(), yard: .default, sweptWind: nil))
        XCTAssertNil(RuleCompare.sameDistanceLine(zone: mixed, house: houseNoNorth, yard: .default, sweptWind: nil))
        let swept = Prediction.SweptWind(fromDegrees: 90, directionCount: 8, cause: .northUnknown)
        XCTAssertNil(RuleCompare.sameDistanceLine(zone: mixed, house: houseNorth(), yard: .default, sweptWind: swept))
    }

    func testSameDistanceLineIgnoresSquaresOutsideTheYardAndBrokenOnes() {
        // The red pair sits in the yard; the two non-red squares are outside the default yard (> 30 ft).
        let zone = [square(21, .higher, y: -1), square(22, .higher, y: 0), square(40, .cantTell, y: 1), square(41, .lower, y: 2),
                    ZoneCell(center: CGPoint(x: CGFloat.nan, y: 0), level: .cantTell, worstPPM: nil)]
        XCTAssertNil(RuleCompare.sameDistanceLine(zone: zone, house: houseNorth(), yard: .default, sweptWind: nil))
    }

    // MARK: - Wording

    func testNoLineSaysSafeOrOkay() {
        let mixed = [square(21, .higher, y: -1), square(22, .higher, y: 0), square(23, .cantTell, y: 1), square(24, .lower, y: 2)]
        var lines = [RuleCompare.pastTwentyFeetText]
        if let l = RuleCompare.sameDistanceLine(zone: mixed, house: houseNorth(), yard: .default, sweptWind: nil) { lines += [l.text, l.spoken] }
        XCTAssertEqual(lines.count, 3)
        for l in lines {
            XCTAssertFalse(hasSafe(l), l)
            for word in ["okay", " ok ", "fine", "best"] { XCTAssertFalse(l.lowercased().contains(word), l) }
        }
    }
}
