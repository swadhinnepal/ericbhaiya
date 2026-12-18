import XCTest
import CoreGraphics
@testable import GenSpot

/// BestSpotExplain: the BEST SPOT's one-line reason (only what SpotHeat.bestSpot's ranking used)
/// and the "how far, which way" line from the generator's spot (compass words only when north is
/// trusted). Pure; touches no saved user data.
final class BestSpotExplainTests: XCTestCase {

    /// A point `metres` east of the demo house's outline (as in DecisionRuleTests).
    private func eastOfDemo(_ metres: Double) -> CGPoint {
        CGPoint(x: 7.5 + metres, y: 0)
    }

    /// The demo house with north set by hand at `deg` (the compass bearing of the plan's top).
    private func houseNorth(_ deg: Double) -> HouseModel {
        var h = HouseModel.demo
        h.setNorthByHand(planNorthDeg: deg)
        return h
    }

    /// The demo house with north not known.
    private var houseNoNorth: HouseModel {
        var h = HouseModel.demo
        h.planNorthDeg = nil
        h.northAccuracyDeg = nil
        h.northSource = .unknown
        return h
    }

    private func hasWordSafe(_ text: String) -> Bool {
        text.lowercased().range(of: #"\bsafe(ly)?\b"#, options: .regularExpression) != nil
    }

    private let feet = 0.3048

    // MARK: - The reason matches the ordering

    /// A block of green squares on a 1 m grid east of the demo house, plus one yellow square far
    /// out so the grid step is 1 m. `xs` x `ys` are the green squares (x = metres past the outline).
    private func greenBlock(xs: [Double], ys: [Double], ppm: (Double, Double) -> Double? = { _, _ in 0.05 }) -> [ZoneCell] {
        var zone: [ZoneCell] = []
        for x in xs { for y in ys { zone.append(ZoneCell(center: CGPoint(x: 7.5 + x, y: y), level: .lower, worstPPM: ppm(x, y))) } }
        return zone
    }

    func testAnInsideSquareBeatsAnEdgeSquareWithLowerPPM() {
        let house = HouseModel.demo
        // 3 x 3 green block: the middle square has 8 green neighbours, the others fewer. The corner
        // has the lowest ppm of all, and is also the nearest to the house.
        let zone = greenBlock(xs: [7, 8, 9], ys: [-1, 0, 1]) { x, y in (x == 7 && y == -1) ? 0.001 : 0.05 }
        let green = SpotHeat.greenSpots(zone, house: house, yard: .default)
        XCTAssertEqual(green.count, 9)
        guard let best = SpotHeat.pickBest(green) else { return XCTFail("no suggested spot") }
        XCTAssertEqual(best.point, CGPoint(x: 7.5 + 8, y: 0))
        XCTAssertEqual(best.greenNeighbors, 8)
        let why = SpotHeat.bestSpotReason(best, green: green)
        XCTAssertEqual(why?.text, "Lower risk all around it, about 3 ft each way")
        XCTAssertEqual(why?.spoken, "Lower risk all around it, about 3 feet each way.")
        XCTAssertNil(BestSpotExplain.edgeLine(best: SpotHeat.explainSpot(best)))
    }

    func testGreenNeighborsOnA3x3AndAnLShapedPatch() {
        let house = HouseModel.demo
        let block = SpotHeat.greenSpots(greenBlock(xs: [7, 8, 9], ys: [-1, 0, 1]), house: house, yard: .default)
        func neighbors(_ spots: [SpotHeat.BestSpot], _ x: Double, _ y: Double) -> Int? {
            spots.first { $0.point == CGPoint(x: 7.5 + x, y: y) }?.greenNeighbors
        }
        XCTAssertEqual(neighbors(block, 8, 0), 8)      // middle
        XCTAssertEqual(neighbors(block, 7, 0), 5)      // edge
        XCTAssertEqual(neighbors(block, 7, -1), 3)     // corner
        // L shape: A (7,-1), B (7,0), C (7,1), D (8,1), E (9,1) are green; (8,0) is yellow (it keeps
        // the grid step at 1 m) and is NOT counted, diagonals are.
        var l = greenBlock(xs: [7], ys: [-1, 0, 1]) + greenBlock(xs: [8, 9], ys: [1])
        l.append(ZoneCell(center: CGPoint(x: 7.5 + 8, y: 0), level: .cantTell, worstPPM: 0.0))
        let spots = SpotHeat.greenSpots(l, house: house, yard: .default)
        XCTAssertEqual(spots.count, 5)
        XCTAssertEqual(neighbors(spots, 7, -1), 1)     // A: B
        XCTAssertEqual(neighbors(spots, 7, 0), 3)      // B: A, C and the diagonal D
        XCTAssertEqual(neighbors(spots, 7, 1), 2)      // C: B, D
        XCTAssertEqual(neighbors(spots, 8, 1), 3)      // D: C, E and the diagonal B
        XCTAssertEqual(neighbors(spots, 9, 1), 1)      // E: D
        XCTAssertTrue(spots.allSatisfy { $0.greenNeighbors < 8 })
        // The edge line shows for a square with fewer than 8 green neighbours.
        let edge = BestSpotExplain.edgeLine(best: BestSpotExplain.Spot(worstPPM: 0, distanceToOutline: 8, greenNeighbors: 3, gridStep: 1))
        XCTAssertEqual(edge?.text, "At the edge of the lower-risk area. Measure the distance when you place it.")
    }

    func testEqualNeighborsFallBackToPPMThenDistance() {
        let near = BestSpotExplain.Spot(worstPPM: 0.05, distanceToOutline: 7, greenNeighbors: 5)
        let farLowPPM = BestSpotExplain.Spot(worstPPM: 0.02, distanceToOutline: 12, greenNeighbors: 5)
        XCTAssertTrue(BestSpotExplain.ranksBefore(farLowPPM, near))        // same room: ppm decides
        XCTAssertFalse(BestSpotExplain.ranksBefore(near, farLowPPM))
        let samePPMFar = BestSpotExplain.Spot(worstPPM: 0.05, distanceToOutline: 12, greenNeighbors: 5)
        XCTAssertTrue(BestSpotExplain.ranksBefore(near, samePPMFar))       // same ppm: nearer decides
        let roomier = BestSpotExplain.Spot(worstPPM: 0.9, distanceToOutline: 18, greenNeighbors: 6)
        XCTAssertTrue(BestSpotExplain.ranksBefore(roomier, farLowPPM))     // room beats ppm and distance
        XCTAssertFalse(BestSpotExplain.ranksBefore(farLowPPM, roomier))
        // On a real yard: two green squares with no green neighbour, the lower ppm wins; then the nearer.
        let house = HouseModel.demo
        let zone = [
            ZoneCell(center: CGPoint(x: 7.5 + 7, y: 3), level: .lower, worstPPM: 0.08),
            ZoneCell(center: CGPoint(x: 7.5 + 9, y: -3), level: .lower, worstPPM: 0.02),
            ZoneCell(center: CGPoint(x: 7.5 + 7, y: 0), level: .cantTell, worstPPM: 0.0),
            ZoneCell(center: CGPoint(x: 7.5 + 7.5, y: 0), level: .cantTell, worstPPM: 0.0),
        ]
        let best = SpotHeat.bestSpot(zone, house: house, yard: .default)
        XCTAssertEqual(best?.point, CGPoint(x: 7.5 + 9, y: -3))
    }

    func testReasonTextsForTheThreeCases() {
        // only one
        let only = BestSpotExplain.Spot(worstPPM: 0.1, distanceToOutline: 8)
        XCTAssertEqual(BestSpotExplain.reason(best: only, among: [only])?.text, "The only lower-risk spot in this yard")
        XCTAssertNil(BestSpotExplain.reason(best: only, among: []))
        // 8 neighbours, with and without a known step
        let full = BestSpotExplain.Spot(worstPPM: 0.1, distanceToOutline: 8, greenNeighbors: 8, gridStep: 1.5)
        let other = BestSpotExplain.Spot(worstPPM: 0.1, distanceToOutline: 9, greenNeighbors: 3, gridStep: 1.5)
        XCTAssertEqual(BestSpotExplain.reason(best: full, among: [full, other])?.text, "Lower risk all around it, about 5 ft each way")
        var noStep = full; noStep.gridStep = 0
        XCTAssertEqual(BestSpotExplain.reason(best: noStep, among: [noStep, other])?.text, "Lower risk all around it")
        // fewer than 8
        let edge = BestSpotExplain.Spot(worstPPM: 0.1, distanceToOutline: 8, greenNeighbors: 5, gridStep: 1.5)
        XCTAssertEqual(BestSpotExplain.reason(best: edge, among: [edge, other, other])?.text, "Most room for error of the 3 lower-risk spots")
        XCTAssertEqual(BestSpotExplain.reason(best: edge, among: [edge, other, other])?.spoken, "Most room for error of the 3 lower-risk spots.")
    }

    func testPickOnlyReordersAndKeepsTheFloor() {
        // The set greenSpots offers is exactly the set of green, in-yard, 20 ft + margin squares:
        // the pick is always one of them, whatever the neighbours, and none is nearer than the floor.
        let house = HouseModel.demo
        var zone = greenBlock(xs: [3, 5, 6.0, 7, 8, 9], ys: [-1, 0, 1])           // 3, 5, 6 are inside the 20 ft floor
        zone.append(ZoneCell(center: CGPoint(x: 7.5 + 9, y: 4), level: .cantTell, worstPPM: 0))
        zone.append(ZoneCell(center: CGPoint(x: 7.5 + 20, y: 0), level: .lower, worstPPM: 0))   // outside the default yard
        let green = SpotHeat.greenSpots(zone, house: house, yard: .default)
        let allowed = zone.filter { c in
            c.level == .lower
                && SpotHeat.yardRect(.default, house: house).contains(c.center)
                && house.distanceToOutline(from: c.center) >= SafetyRules.greenMinMeters
        }
        XCTAssertEqual(Set(green.map { "\($0.point.x),\($0.point.y)" }), Set(allowed.map { "\($0.center.x),\($0.center.y)" }))
        XCTAssertEqual(green.count, allowed.count)
        guard let best = SpotHeat.pickBest(green) else { return XCTFail("no suggested spot") }
        XCTAssertTrue(green.contains { $0.point == best.point })
        XCTAssertGreaterThanOrEqual(house.distanceToOutline(from: best.point), SafetyRules.greenMinMeters)
        XCTAssertGreaterThanOrEqual(best.distanceToOutline, SafetyRules.cpscFloorMeters)
        XCTAssertEqual(best.level, RiskLevel.lower)
    }

    func testRankingFallsBackToDistanceWithNoCONumbers() {
        let a = BestSpotExplain.Spot(worstPPM: nil, distanceToOutline: 7)
        let b = BestSpotExplain.Spot(worstPPM: nil, distanceToOutline: 9)
        XCTAssertTrue(BestSpotExplain.ranksBefore(a, b))
        XCTAssertFalse(BestSpotExplain.ranksBefore(b, a))
        let low = BestSpotExplain.Spot(worstPPM: 0.01, distanceToOutline: 12)
        let high = BestSpotExplain.Spot(worstPPM: 0.5, distanceToOutline: 7)
        XCTAssertTrue(BestSpotExplain.ranksBefore(low, high))     // equal room: ppm, even if farther
        XCTAssertTrue(BestSpotExplain.ranksBefore(high, BestSpotExplain.Spot(worstPPM: nil, distanceToOutline: 6.5)))
        XCTAssertFalse(BestSpotExplain.ranksBefore(low, low))
    }

    func testNoGreenSquareMeansNoSuggestedSpotAndNoReason() {
        let zone = [ZoneCell(center: eastOfDemo(8), level: .cantTell, worstPPM: 0.001),
                    ZoneCell(center: eastOfDemo(1), level: .lower, worstPPM: 0)]     // inside 20 ft
        let green = SpotHeat.greenSpots(zone, house: HouseModel.demo, yard: .default)
        XCTAssertTrue(green.isEmpty)
        XCTAssertNil(SpotHeat.pickBest(green))
    }

    // MARK: - Distance and direction

    func testEightCompassPointsWithNorthAtTheTop() {
        let house = houseNorth(0)
        XCTAssertTrue(house.isNorthKnown)
        let d = 18 * feet
        let s = d / 2.0.squareRoot()
        let cases: [(CGFloat, CGFloat, String)] = [
            (0, -d, "north"), (s, -s, "north-east"), (d, 0, "east"), (s, s, "south-east"),
            (0, d, "south"), (-s, s, "south-west"), (-d, 0, "west"), (-s, -s, "north-west"),
        ]
        let from = CGPoint(x: 20, y: 5)
        for (dx, dy, word) in cases {
            let line = BestSpotExplain.move(from: from, to: CGPoint(x: from.x + dx, y: from.y + dy), house: house)
            XCTAssertEqual(line?.text, "About 20 ft \(word) of where it is now", word)
            XCTAssertEqual(line?.spoken, "About 20 feet \(word) of where it is now.", word)
        }
    }

    func testTurnedNorthTurnsTheWord() {
        // North points to the plan's right (the plan's top is west): straight up the plan is west.
        let house = houseNorth(270)
        let line = BestSpotExplain.move(from: .zero, to: CGPoint(x: 0, y: -4 * feet), house: house)
        XCTAssertEqual(line?.text, "About 4 ft west of where it is now")
    }

    func testNoNorthUsesPlanWordsNeverACompassWord() {
        let house = houseNoNorth
        XCTAssertFalse(house.isNorthKnown)
        let compass = ["north", "south", "east", "west"]
        let d = 30 * feet
        let s = d / 2.0.squareRoot()
        let cases: [(CGFloat, CGFloat, String)] = [
            (0, -d, "top"), (s, -s, "top-right"), (d, 0, "right"), (s, s, "bottom-right"),
            (0, d, "bottom"), (-s, s, "bottom-left"), (-d, 0, "left"), (-s, -s, "top-left"),
        ]
        for (dx, dy, side) in cases {
            let line = BestSpotExplain.move(from: .zero, to: CGPoint(x: dx, y: dy), house: house)
            XCTAssertEqual(line?.text, "About 30 ft toward the \(side) of the plan", side)
            for w in compass {
                XCTAssertFalse(line?.text.lowercased().contains(w) ?? true, side)
                XCTAssertFalse(line?.spoken.lowercased().contains(w) ?? true, side)
            }
        }
    }

    func testAMagneticOnlyNorthIsNotTrustedForWords() {
        var house = HouseModel.demo
        house.planNorthDeg = 0
        house.northAccuracyDeg = 15            // + 20 degrees declination > 30: not trusted
        house.northSource = .magnetic
        XCTAssertFalse(house.isNorthKnown)
        let line = BestSpotExplain.move(from: .zero, to: CGPoint(x: 0, y: -6 * feet), house: house)
        XCTAssertEqual(line?.text, "About 6 ft toward the top of the plan")
    }

    func testZeroDistanceSaysAlreadyThere() {
        let p = eastOfDemo(8)
        let line = BestSpotExplain.move(from: p, to: p, house: houseNorth(0))
        XCTAssertEqual(line?.text, "You're already there")
        XCTAssertEqual(line?.spoken, "The generator is already at the suggested spot.")
        let tiny = BestSpotExplain.move(from: p, to: CGPoint(x: p.x + 0.1, y: p.y), house: houseNoNorth)
        XCTAssertEqual(tiny?.text, "You're already there")
    }

    func testRounding() {
        XCTAssertEqual(BestSpotExplain.roundedFeet(metres: 0), 0)
        XCTAssertEqual(BestSpotExplain.roundedFeet(metres: 0.6 * feet), 1)
        XCTAssertEqual(BestSpotExplain.roundedFeet(metres: 7.4 * feet), 7)
        XCTAssertEqual(BestSpotExplain.roundedFeet(metres: 9.4 * feet), 9)
        XCTAssertEqual(BestSpotExplain.roundedFeet(metres: 12 * feet), 10)
        XCTAssertEqual(BestSpotExplain.roundedFeet(metres: 18 * feet), 20)
        XCTAssertEqual(BestSpotExplain.roundedFeet(metres: 47 * feet), 45)
        XCTAssertNil(BestSpotExplain.roundedFeet(metres: .nan))
        XCTAssertNil(BestSpotExplain.roundedFeet(metres: .infinity))
        XCTAssertNil(BestSpotExplain.move(from: CGPoint(x: CGFloat.nan, y: 0), to: .zero, house: houseNoNorth))
        // One foot is spoken as "foot".
        XCTAssertEqual(BestSpotExplain.move(from: .zero, to: CGPoint(x: 1 * feet, y: 0), house: houseNorth(0))?.spoken,
                       "About 1 foot east of where it is now.")
    }

    // MARK: - Wording

    func testNoLineSaysSafe() {
        var lines: [BestSpotExplain.Line] = []
        let spots = [BestSpotExplain.Spot(worstPPM: 0.1, distanceToOutline: 8),
                     BestSpotExplain.Spot(worstPPM: 0.1, distanceToOutline: 9, greenNeighbors: 8, gridStep: 1.5),
                     BestSpotExplain.Spot(worstPPM: nil, distanceToOutline: 7, greenNeighbors: 8),
                     BestSpotExplain.Spot(worstPPM: 0.2, distanceToOutline: 7, greenNeighbors: 4, gridStep: 1.5)]
        for b in spots {
            if let l = BestSpotExplain.reason(best: b, among: spots) { lines.append(l) }
            if let l = BestSpotExplain.reason(best: b, among: [b]) { lines.append(l) }
            if let l = BestSpotExplain.edgeLine(best: b) { lines.append(l) }
        }
        for h in [houseNorth(0), houseNoNorth] {
            for to in [CGPoint.zero, CGPoint(x: 3, y: -4), CGPoint(x: -0.3, y: 0), CGPoint(x: 10, y: 10)] {
                if let l = BestSpotExplain.move(from: .zero, to: to, house: h) { lines.append(l) }
            }
        }
        XCTAssertGreaterThan(lines.count, 8)
        for l in lines {
            // the pin is the SUGGESTED spot: nothing shown or spoken says "best"
            XCTAssertFalse(l.text.lowercased().contains("best"), l.text)
            XCTAssertFalse(l.spoken.lowercased().contains("best"), l.spoken)
            XCTAssertFalse(hasWordSafe(l.text), l.text)
            XCTAssertFalse(hasWordSafe(l.spoken), l.spoken)
            XCTAssertFalse(l.text.lowercased().contains("safe"), l.text)
            XCTAssertFalse(l.spoken.lowercased().contains("safe"), l.spoken)
        }
    }
}
