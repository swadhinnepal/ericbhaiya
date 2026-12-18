import XCTest
import CoreGraphics
@testable import GenSpot

/// NextStep.sweepLine: the line under the Results map when the answer is the worst of several wind
/// directions (north not set, a forecast hour with no wind direction, Heme's example weather), and
/// NextStep.yard's "past your yard" distance never naming a spot the map's edges can't reach
/// (F3 judge findings 1 to 3). Words only: nothing here may change a level. Pure; touches no saved
/// user data.
final class NextStepSweepTests: XCTestCase {

    private let feet = 0.3048
    private let causes: [Prediction.SweptWind.Cause?] = [nil, .northUnknown, .directionMissing, .exampleWeather]

    private func words(_ s: String) -> Int {
        s.split(whereSeparator: { $0 == " " || $0 == "\n" }).count
    }

    // MARK: - sweepLine, and its order

    func testNorthNotKnownWinsOverEveryCause() {
        for cause in causes {
            for allRed in [false, true] {
                XCTAssertEqual(NextStep.sweepLine(northKnown: false, cause: cause, allRed: allRed),
                               NextStep.northUnknownText, "\(String(describing: cause)) allRed \(allRed)")
            }
        }
    }

    func testOldNorthUnknownAnswerAfterNorthIsSetGivesNothing() {
        // Just after north is set, the answer on screen may still carry .northUnknown, and the
        // Set north link is already gone: no line that points to it.
        for allRed in [false, true] {
            XCTAssertNil(NextStep.sweepLine(northKnown: true, cause: .northUnknown, allRed: allRed))
        }
    }

    func testMissingDirectionWithNorthKnown() {
        for allRed in [false, true] {
            XCTAssertEqual(NextStep.sweepLine(northKnown: true, cause: .directionMissing, allRed: allRed),
                           NextStep.missingDirectionText)
        }
    }

    func testExampleWeatherOnlyWhenAllRed() {
        XCTAssertEqual(NextStep.sweepLine(northKnown: true, cause: .exampleWeather, allRed: true),
                       NextStep.exampleAllRedText)
        XCTAssertNil(NextStep.sweepLine(northKnown: true, cause: .exampleWeather, allRed: false))
    }

    func testLiveForecastWithNorthKnownGivesNothing() {
        for allRed in [false, true] {
            XCTAssertNil(NextStep.sweepLine(northKnown: true, cause: nil, allRed: allRed))
        }
    }

    // MARK: - wording

    private var sweepLines: [String] {
        [NextStep.northUnknownText, NextStep.missingDirectionText, NextStep.exampleAllRedText]
    }

    func testEverySweepLineKeepsAnAlarmSentenceAndNoOkay() {
        for l in sweepLines {
            let low = l.lowercased()
            XCTAssertFalse(low.contains("safe"), l)
            for word in ["okay", " ok ", " ok.", " ok,", "fine"] { XCTAssertFalse(low.contains(word), l) }
            XCTAssertFalse(low.contains("when the wind changes"), l)
            XCTAssertTrue(l.hasSuffix("Keep working CO alarms on."), l)
            XCTAssertLessThanOrEqual(words(l), 40, l)
        }
    }

    func testSweepLinesReuseTheSharedSentences() {
        // Read from the shared constants, never a copy.
        XCTAssertTrue(NextStep.northUnknownText.hasPrefix(NorthSafety.mapCaptionSpoken))
        XCTAssertTrue(NextStep.northUnknownText.contains("Set north"))
        XCTAssertTrue(NextStep.missingDirectionText.hasPrefix(GreenGates.missingDirectionReason))
        XCTAssertTrue(NextStep.exampleAllRedText.contains("not tonight's weather"))
    }

    // MARK: - "past your yard" stays inside the largest yard the map allows

    private func houseNorth() -> HouseModel {
        var h = HouseModel.demo
        h.setNorthByHand(planNorthDeg: 0)
        return h
    }

    /// A square `ft` feet east of the demo house's outline (the box edge is at x = 7.5).
    private func east(_ ft: Double, _ level: RiskLevel, y: Double = 0) -> ZoneCell {
        ZoneCell(center: CGPoint(x: 7.5 + ft * feet, y: y), level: level, worstPPM: level == .cantTell ? nil : 1)
    }

    func testGreenPastTheLargestYardIsNotNamed() {
        let h = houseNorth()
        // 62 ft: past the 60 ft the edges can be dragged to (YardExtent.maxMeters).
        XCTAssertGreaterThan(62 * feet, YardExtent.maxMeters)
        let far = NextStep.yard(zone: [east(21, .higher), east(62, .lower, y: 1)], house: h, yard: .default)
        XCTAssertEqual(far.green, 0)
        XCTAssertNil(far.nearestGreenOutsideFeet)
        // 45 ft: past the 30 ft yard, inside the largest one: still named.
        let near = NextStep.yard(zone: [east(21, .higher), east(45, .lower, y: 1)], house: h, yard: .default)
        let n = near.nearestGreenOutsideFeet
        XCTAssertNotNil(n)
        if let n { XCTAssertTrue(n == 45 || n == 46, "\(n)") }
        // Both: the reachable one is named.
        let both = NextStep.yard(zone: [east(62, .lower), east(45, .lower, y: 1)], house: h, yard: .default)
        XCTAssertNotNil(both.nearestGreenOutsideFeet)
        XCTAssertLessThanOrEqual(both.nearestGreenOutsideFeet ?? 999, 46)
    }

    func testNamedFeetNeverPassTheLargestYard() {
        let h = houseNorth()
        // A row of green squares east of the house, 21 to 70 ft out: whatever is named must be
        // reachable by dragging the east edge to 60 ft.
        for start in stride(from: 31.0, through: 70.0, by: 1.0) {
            let zone = [east(21, .higher)] + stride(from: start, through: 70.0, by: 1.0).map { east($0, .lower, y: 1) }
            let y = NextStep.yard(zone: zone, house: h, yard: .default)
            if let n = y.nearestGreenOutsideFeet {
                XCTAssertLessThanOrEqual(Double(n) * feet, YardExtent.maxMeters + feet, "start \(start): \(n) ft")
            }
        }
    }

    // MARK: - With the real model: north cleared

    private static let predictor: Result<CoreMLPredictor, Error> = CoreMLParityTests.predictor.map { $0.0 }

    private func model() throws -> CoreMLPredictor {
        do { return try Self.predictor.get() } catch {
            throw XCTSkip("GenSpotCO model not available: \(error)")
        }
    }

    /// Steady west wind, about 3 m/s, 5 °C.
    private let westWind: [Weather] = (0..<8).map {
        Weather(windSpeed: 3 + Double($0 % 3) * 0.3, windFromDegrees: 270 + Double($0 % 3) * 10 - 10, outdoorTempC: 5)
    }

    func testRealModelNorthClearedShowsNoGreenAndSaysSetNorth() throws {
        let m = try model()
        var h = HouseModel.demo
        h.planNorthDeg = nil
        h.northSource = .unknown
        XCTAssertFalse(h.isNorthKnown)
        let spot = CGPoint(x: 0, y: 12.9)
        let g = GeneratorPlacement(position: spot, exhaustAngle: HouseModel.awayExhaustAngle(at: spot, from: h.bounds))
        let p = m.predict(house: h, generator: g, weather: westWind[0], mapHours: westWind, yearBuilt: .y1980to2000,
                          generatorType: .conventional, generatorSize: .small)
        XCTAssertFalse(p.zone.isEmpty)
        XCTAssertFalse(p.zone.contains { $0.level == .lower }, "north unknown: never a Lower risk square")
        XCTAssertNotEqual(p.overall, .lower)
        let counts = NextStep.yard(zone: p.zone, house: h, yard: .default)
        XCTAssertEqual(counts.green, 0)
        XCTAssertEqual(NextStep.sweepLine(northKnown: h.isNorthKnown, cause: p.sweptWind?.cause,
                                          allRed: counts.rated > 0 && counts.red == counts.rated),
                       NextStep.northUnknownText)
    }
}
