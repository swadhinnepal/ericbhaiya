import XCTest
import CoreGraphics
@testable import GenSpot

/// NextStep: the line under the Results map when no square is green, and the split of a long
/// Warning headline. Pure; touches no saved user data. Nothing here may change a level, and no
/// line may contain "safe" or read as an okay.
final class NextStepTests: XCTestCase {

    private let feet = 0.3048

    private func houseNorth() -> HouseModel {
        var h = HouseModel.demo
        h.setNorthByHand(planNorthDeg: 0)
        return h
    }

    /// The demo house with its east wall (x = 7.5) shared with a neighbor: the kitchen vent on that
    /// wall is removed first (an outside opening can't sit on a shared wall).
    private func eastShared() -> HouseModel {
        var h = houseNorth()
        h.openings.removeAll { abs($0.position.x - 7.5) < 0.01 }
        XCTAssertTrue(h.setWallShared(h.walls[1].id, true))
        XCTAssertTrue(h.hasSharedWall)
        return h
    }

    /// A square `ft` feet east of the demo house's outline (the box edge is at x = 7.5), `y` metres up the plan.
    private func east(_ ft: Double, _ level: RiskLevel, y: Double = 0) -> ZoneCell {
        ZoneCell(center: CGPoint(x: 7.5 + ft * feet, y: y), level: level, worstPPM: level == .cantTell ? nil : 1)
    }

    /// The same, west of the outline (the box edge is at x = -7.5).
    private func west(_ ft: Double, _ level: RiskLevel, y: Double = 0) -> ZoneCell {
        ZoneCell(center: CGPoint(x: -7.5 - ft * feet, y: y), level: level, worstPPM: level == .cantTell ? nil : 1)
    }

    private let smallYard = YardExtent(top: YardExtent.minMeters, bottom: YardExtent.minMeters,
                                       left: YardExtent.minMeters, right: YardExtent.minMeters)

    private func words(_ s: String) -> Int {
        s.split(whereSeparator: { $0 == " " || $0 == "\n" }).count
    }

    // MARK: - yard counts

    func testYardCountsRatedRedAndGreen() {
        let h = houseNorth()
        let zone = [east(5, .higher), east(15, .lower, y: 1),              // under 20 ft: not rated
                    east(21, .higher), east(25, .cantTell, y: 1), east(26, .lower, y: 2),
                    ZoneCell(center: .zero, level: .lower),                   // inside the house
                    ZoneCell(center: CGPoint(x: CGFloat.nan, y: 0), level: .higher),
                    ZoneCell(center: CGPoint(x: CGFloat.infinity, y: 0), level: .higher),
                    east(40, .higher)]                                        // outside the 30 ft yard
        let y = NextStep.yard(zone: zone, house: h, yard: .default)
        XCTAssertEqual(y.rated, 3)
        XCTAssertEqual(y.red, 1)
        XCTAssertEqual(y.green, 1)
        XCTAssertEqual(y.green, SpotHeat.greenSpots(zone, house: h, yard: .default).count)
        XCTAssertNil(y.nearestGreenOutsideFeet, "the yard already holds green")
    }

    func testGreenAlwaysEqualsGreenSpotsCount() {
        let h = houseNorth()
        let zones: [[ZoneCell]] = [
            [],
            [east(21, .lower), east(22, .lower, y: 1), east(23, .lower, y: 2), west(28, .lower)],
            [east(20.5, .lower), east(29, .cantTell), west(25, .higher)],
        ]
        for z in zones {
            for yard in [YardExtent.default, smallYard] {
                XCTAssertEqual(NextStep.yard(zone: z, house: h, yard: yard).green,
                               SpotHeat.greenSpots(z, house: h, yard: yard).count)
            }
        }
        XCTAssertEqual(NextStep.yard(zone: [], house: h, yard: .default),
                       NextStep.Yard(rated: 0, red: 0, green: 0, nearestGreenOutsideFeet: nil))
    }

    func testNearestGreenOutsideRoundsUp() {
        let h = houseNorth()
        let zone = [east(21, .higher), east(25, .cantTell, y: 1), east(40, .lower), west(34.2, .lower)]
        XCTAssertEqual(NextStep.yard(zone: zone, house: h, yard: .default).nearestGreenOutsideFeet, 35)
    }

    func testNearestGreenOutsideIgnoresCloseBrokenAndNonGreenSquares() {
        let h = houseNorth()
        // 5 ft yard: a green square 15 ft out is outside the yard but under 6.4 m, so it never counts.
        let zone = [east(15, .lower), west(30, .cantTell), west(45, .higher),
                    ZoneCell(center: CGPoint(x: CGFloat.nan, y: 0), level: .lower),
                    ZoneCell(center: CGPoint(x: -CGFloat.infinity, y: 0), level: .lower),
                    east(22.3, .lower, y: 1)]
        XCTAssertEqual(NextStep.yard(zone: zone, house: h, yard: smallYard).nearestGreenOutsideFeet, 23)
        XCTAssertNil(NextStep.yard(zone: Array(zone.dropLast()), house: h, yard: smallYard).nearestGreenOutsideFeet)
        // Just under the 6.4 m floor: ignored.
        let close = ZoneCell(center: CGPoint(x: 7.5 + SafetyRules.greenMinMeters - 0.01, y: 0), level: .lower)
        XCTAssertNil(NextStep.yard(zone: [close], house: h, yard: smallYard).nearestGreenOutsideFeet)
    }

    func testNearestGreenOutsideIgnoresSquaresPastASharedWall() {
        let h = eastShared()
        let zone = [east(35, .lower), west(40.4, .lower)]
        XCTAssertEqual(NextStep.yard(zone: zone, house: h, yard: .default).nearestGreenOutsideFeet, 41)
        XCTAssertNil(NextStep.yard(zone: [east(35, .lower)], house: h, yard: .default).nearestGreenOutsideFeet)
        // Squares past the shared wall are not rated either.
        let y = NextStep.yard(zone: [east(25, .higher), west(25, .cantTell)], house: h, yard: .default)
        XCTAssertEqual(y.rated, 1)
        XCTAssertEqual(y.red, 0)
    }

    // MARK: - noGreenLine, and its order

    private let allRedYard = NextStep.Yard(rated: 4, red: 4, green: 0, nearestGreenOutsideFeet: nil)
    private let beyondYard = NextStep.Yard(rated: 4, red: 1, green: 0, nearestGreenOutsideFeet: 37)
    private let plainYard = NextStep.Yard(rated: 4, red: 1, green: 0, nearestGreenOutsideFeet: nil)

    func testHouseBlockBeatsEverything() {
        for yard in [allRedYard, beyondYard, plainYard] {
            XCTAssertEqual(NextStep.noGreenLine(yard: yard, houseBlock: GreenGates.basementReason, openCount: 2, yardReachesGreenFloor: false),
                           SafetyRules.noGreenText(houseBlock: GreenGates.basementReason))
            XCTAssertEqual(NextStep.noGreenLine(yard: yard, houseBlock: GreenGates.garageUnansweredReason, openCount: 0, yardReachesGreenFloor: true),
                           SafetyRules.noGreenText(houseBlock: GreenGates.garageUnansweredReason))
        }
    }

    func testAllRedBeatsBeyondOpenAndSmallYard() {
        var yard = allRedYard
        yard.nearestGreenOutsideFeet = 40
        XCTAssertEqual(NextStep.noGreenLine(yard: yard, houseBlock: nil, openCount: 3, yardReachesGreenFloor: false), NextStep.allRedText)
        XCTAssertEqual(NextStep.noGreenLine(yard: allRedYard, houseBlock: "  ", openCount: 0, yardReachesGreenFloor: true), NextStep.allRedText)
        // No rated square at all is not "all red".
        let empty = NextStep.Yard(rated: 0, red: 0, green: 0, nearestGreenOutsideFeet: nil)
        XCTAssertEqual(NextStep.noGreenLine(yard: empty, houseBlock: nil, openCount: 0, yardReachesGreenFloor: false),
                       NextStep.yardTooSmallLead + SafetyRules.noLowerSpot)
    }

    func testBeyondBeatsOpenAndSmallYard() {
        let line = NextStep.noGreenLine(yard: beyondYard, houseBlock: nil, openCount: 2, yardReachesGreenFloor: false)
        XCTAssertEqual(line, NextStep.beyondYardText(feet: 37))
        XCTAssertTrue(line.hasPrefix("Lower-risk spots start about 37 ft from the house, past the yard you drew."))
    }

    func testOpenBeatsThePlainLine() {
        XCTAssertEqual(NextStep.noGreenLine(yard: plainYard, houseBlock: nil, openCount: 1, yardReachesGreenFloor: true),
                       NextStep.openMarkedText(count: 1))
        XCTAssertEqual(NextStep.noGreenLine(yard: plainYard, houseBlock: nil, openCount: 3, yardReachesGreenFloor: true),
                       NextStep.openMarkedText(count: 3))
        // A yard that doesn't reach the green floor says so first (F3 judge finding 6).
        XCTAssertEqual(NextStep.noGreenLine(yard: plainYard, houseBlock: nil, openCount: 3, yardReachesGreenFloor: false),
                       NextStep.yardTooSmallLead + SafetyRules.noLowerSpot)
        XCTAssertTrue(NextStep.openMarkedText(count: 1).contains("A window or door is marked open"))
        XCTAssertTrue(NextStep.openMarkedText(count: 3).contains("3 windows or doors are marked open"))
    }

    func testSmallYardThenPlainLine() {
        XCTAssertEqual(NextStep.noGreenLine(yard: plainYard, houseBlock: nil, openCount: 0, yardReachesGreenFloor: false),
                       "Your yard doesn't reach 21 ft from the house (CPSC's 20 ft plus a margin for the walls). " + SafetyRules.noLowerSpot)
        XCTAssertEqual(NextStep.noGreenLine(yard: plainYard, houseBlock: nil, openCount: 0, yardReachesGreenFloor: true),
                       SafetyRules.noLowerSpot)
        XCTAssertEqual(NextStep.noGreenLine(yard: plainYard, houseBlock: nil, openCount: 0, yardReachesGreenFloor: true),
                       SafetyRules.noGreenText(houseBlock: nil))
    }

    // MARK: - headlineParts

    func testSplitsEveryWarningHeadline() {
        var headlines: [String] = []
        for d in [3.0, SafetyRules.cpscFloorMeters, 9.0, .nan] {
            for reason in [GreenGates.windShiftReason, GreenGates.indoorTempReason, GreenGates.basementReason,
                           GreenGates.manyRoomsReason, WindShadowGate.reason] {
                headlines.append(GreenGates.headline(reason: reason, distanceToOutline: d))
            }
            headlines.append("\(SafetyRules.warningLead) \(WindShadowGate.reason) \(SafetyRules.adviceForWarning(distanceToOutline: d))")
            headlines.append("\(SafetyRules.warningLead) \(GreenGates.basementReason) \(SafetyRules.adviceForNoGreenHome(distanceToOutline: d))")
            headlines.append(SafetyRules.needsForecastHeadline(distanceToOutline: d))
            headlines.append(SafetyRules.demoHouseHeadline(distanceToOutline: d))
        }
        for h in headlines {
            XCTAssertTrue(h.hasPrefix(SafetyRules.warningLead), h)
            let parts = NextStep.headlineParts(h)
            XCTAssertEqual(parts.lead, SafetyRules.warningLead, h)
            guard let rest = parts.rest else { XCTFail("not split: \(h)"); continue }
            XCTAssertFalse(rest.isEmpty)
            XCTAssertEqual(parts.lead + " " + rest, h, "joins back with one space")
        }
    }

    func testLeavesOtherHeadlinesWhole() {
        let whole = [SafetyRules.lowerHeadline, SafetyRules.lowerHeadlineFor(forecastHours: 5),
                     "High risk: CO in Mr. Lee's room could reach 120 ppm. Move the generator.",
                     PredictionWorkflow.workingHeadline, PredictionWorkflow.workingHeadlineHigh,
                     CoreMLPredictor.didNotRunReason, SafetyRules.warningLead, SafetyRules.warningLead + "   ", ""]
        for h in whole {
            let parts = NextStep.headlineParts(h)
            XCTAssertEqual(parts.lead, h)
            XCTAssertNil(parts.rest, h)
        }
    }

    // MARK: - Wording

    private var newLines: [String] {
        [NextStep.allRedText, NextStep.beyondYardText(feet: 35), NextStep.beyondYardText(feet: 120),
         NextStep.openMarkedText(count: 1), NextStep.openMarkedText(count: 2), NextStep.openMarkedText(count: 12)]
    }

    func testEveryNewLineKeepsAnAlarmSentenceAndNoOkay() {
        for l in newLines + [NextStep.yardTooSmallLead] {
            XCTAssertFalse(l.lowercased().contains("safe"), l)
            for word in ["okay", " ok ", " ok.", "fine"] { XCTAssertFalse(l.lowercased().contains(word), l) }
        }
        for l in newLines {
            XCTAssertTrue(l.hasSuffix("Keep working CO alarms on."), l)
            XCTAssertLessThanOrEqual(words(l), 40, l)
        }
        // The shared sentence comes from SafetyRules, never a copy.
        for l in [NextStep.beyondYardText(feet: 35), NextStep.openMarkedText(count: 1), NextStep.openMarkedText(count: 2)] {
            XCTAssertTrue(l.contains(SafetyRules.noLowerSpotStep), l)
        }
    }

    // MARK: - With the real model (the example plan, every home question answered)

    private static let predictor: Result<CoreMLPredictor, Error> = CoreMLParityTests.predictor.map { $0.0 }

    private func model() throws -> CoreMLPredictor {
        do { return try Self.predictor.get() } catch {
            throw XCTSkip("GenSpotCO model not available: \(error)")
        }
    }

    /// The demo house with `open` windows marked open and confirmed (bedroom 1's west window first).
    private func example(open: Int) -> HouseModel {
        var h = HouseModel.demo
        for k in [1, 4, 8].prefix(open) { h.openings[k].isOpen = true; h.openings[k].openArea = 0.3 }
        h.openingsConfirmedOpenIDs = h.markedOpenOutsideIDs
        XCTAssertNil(GreenGates.houseBlock(house: h))
        return h
    }

    /// The line ResultsView shows under the map, worked out the same way (corner test included).
    private func lineUnderMap(_ m: CoreMLPredictor, house h: HouseModel, hours: [Weather]) -> (NextStep.Yard, String) {
        let spot = CGPoint(x: 0, y: 12.9)
        let g = GeneratorPlacement(position: spot, exhaustAngle: HouseModel.awayExhaustAngle(at: spot, from: h.bounds))
        let p = m.predict(house: h, generator: g, weather: hours[0], mapHours: hours, yearBuilt: .y1980to2000,
                          generatorType: .conventional, generatorSize: .small)
        XCTAssertFalse(p.zone.isEmpty)
        let yard = NextStep.yard(zone: p.zone, house: h, yard: .default)
        let area = SpotHeat.yardRect(.default, house: h)
        let reaches = [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.maxY)].contains {
            h.distanceToOutline(from: $0) >= SafetyRules.greenMinMeters
        }
        let open = h.outsideOpenings.filter { $0.isOpen }.count
        return (yard, NextStep.noGreenLine(yard: yard, houseBlock: GreenGates.houseBlock(house: h),
                                           openCount: open, yardReachesGreenFloor: reaches))
    }

    /// Steady west wind, about 3 m/s, 5 °C.
    private let westWind: [Weather] = (0..<8).map {
        Weather(windSpeed: 3 + Double($0 % 3) * 0.3, windFromDegrees: 270 + Double($0 % 3) * 10 - 10, outdoorTempC: 5)
    }

    func testRealModelOneWindowOpenInWestWindSaysSo() throws {
        let m = try model()
        let (yard, line) = lineUnderMap(m, house: example(open: 1), hours: westWind)
        XCTAssertEqual(yard.green, 0)
        XCTAssertEqual(line, NextStep.openMarkedText(count: 1))
    }

    func testRealModelLightShiftingWindIsAllRed() throws {
        let m = try model()
        let hours = (0..<8).map { Weather(windSpeed: 1, windFromDegrees: Double($0) * 45, outdoorTempC: 10) }
        let (yard, line) = lineUnderMap(m, house: example(open: 0), hours: hours)
        XCTAssertGreaterThan(yard.rated, 0)
        XCTAssertEqual(yard.red, yard.rated)
        XCTAssertEqual(line, NextStep.allRedText)
    }

    func testRealModelClosedWindowsInWestWindPointsPastTheYard() throws {
        let m = try model()
        let (yard, line) = lineUnderMap(m, house: example(open: 0), hours: westWind)
        XCTAssertEqual(yard.green, 0)
        let n = try XCTUnwrap(yard.nearestGreenOutsideFeet)
        XCTAssertGreaterThan(n, 30, "past the 30 ft yard")
        XCTAssertEqual(line, NextStep.beyondYardText(feet: n))
    }
}
