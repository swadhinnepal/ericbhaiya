import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// NorthTests.swift
//
// Checks the "where is north on the plan" code (Model/HouseNorth.swift, ScanConverter.planNorthDeg,
// Services/NorthSafety.swift). SENIOR_REVIEW B2: a scanned plan is turned however the phone faced,
// so the true wind direction must be turned by HouseModel.planNorthDeg before it meets the plan.
// The same maths is also checked in Python by ios/parity/check_north.py (which can run without a Mac).
// Set-up: same as FeatureParityTests.swift (add this file to the GenSpotTests target, press Cmd-U).

final class NorthTests: XCTestCase {

    /// The demo house, with north set to `north` (or unknown when nil).
    private func demo(north: Double?) -> HouseModel {
        var h = HouseModel.demo
        if let n = north {
            h.setNorthByHand(planNorthDeg: n)
        } else {
            h.planNorthDeg = nil
            h.northSource = .unknown
        }
        return h
    }

    /// Turns a plan 90 degrees clockwise on the screen, (x, y) -> (-y, x), and turns north with it.
    private func turned(_ h: HouseModel) -> HouseModel {
        func p(_ q: CGPoint) -> CGPoint { CGPoint(x: -q.y, y: q.x) }
        func v(_ q: CGVector) -> CGVector { CGVector(dx: -q.dy, dy: q.dx) }
        var out = h
        out.walls = h.walls.map { w in var c = w; c.start = p(w.start); c.end = p(w.end); return c }
        out.rooms = h.rooms.map { r in
            var c = r
            c.center = p(r.center)
            c.size = CGSize(width: r.size.height, height: r.size.width)
            return c
        }
        out.openings = h.openings.map { o in var c = o; c.position = p(o.position); c.outwardNormal = v(o.outwardNormal); return c }
        out.garageRects = h.garageRects.map { g in
            CGRect(x: -(g.minY + g.height), y: g.minX, width: g.height, height: g.width)
        }
        // what was the top of the plan now points right, so the new top's bearing is 90 less
        out.setNorthByHand(planNorthDeg: h.effectivePlanNorthDeg - 90)
        return out
    }

    func testPlanWindFromTrueWind() {
        XCTAssertEqual(demo(north: 0).planWindFromDegrees(trueFrom: 200), 200, accuracy: 1e-9)
        // top of the plan points east: a north wind comes from the plan's left (270)
        let east = demo(north: 90)
        XCTAssertEqual(east.planWindFromDegrees(trueFrom: 0), 270, accuracy: 1e-9)
        // it blows toward the south, which is the plan's right side (+x)
        let b = east.planBlowVector(for: Weather(windSpeed: 2, windFromDegrees: 0, outdoorTempC: 0))
        XCTAssertEqual(Double(b.dx), 1, accuracy: 1e-9)
        XCTAssertEqual(Double(b.dy), 0, accuracy: 1e-9)
        // north = 0 gives exactly the old north-up vector
        let w = Weather(windSpeed: 2, windFromDegrees: 225, outdoorTempC: 0)
        XCTAssertEqual(Double(demo(north: 0).planBlowVector(for: w).dx), Double(w.blowVector.dx), accuracy: 1e-12)
        XCTAssertEqual(Double(demo(north: 0).planBlowVector(for: w).dy), Double(w.blowVector.dy), accuracy: 1e-12)
    }

    /// ARKit world -> ScanConverter's turn -> compass: true north carried through the converter's
    /// own turn must land where planDirection(ofTrueBearing: 0) says.
    func testScanChain() {
        for k in 0..<200 {
            let W = Double(k) * 37.3                                  // bearing of ARKit world -z
            let A = (Double(k % 19) - 9) / 9 * Double.pi / 4          // planRotation, -45...45 degrees
            let w = W * Double.pi / 180
            let northWorld = (x: -sin(w), z: -cos(w))                 // clockwise from -z by -W
            // ScanConverter.convert: turn(p) = (cosA x + sinA y, cosA y - sinA x), plan y = world z
            let px = cos(A) * northWorld.x + sin(A) * northWorld.z
            let py = cos(A) * northWorld.z - sin(A) * northWorld.x
            var h = HouseModel.demo
            h.planNorthDeg = ScanConverter.planNorthDeg(worldMinusZBearingDeg: W, planRotation: A)
            h.northSource = .trueNorth
            h.northAccuracyDeg = 5
            XCTAssertTrue(h.isNorthKnown)
            let n = h.planDirection(ofTrueBearing: 0)
            XCTAssertEqual(Double(n.dx), px, accuracy: 1e-9)
            XCTAssertEqual(Double(n.dy), py, accuracy: 1e-9)
        }
    }

    /// Turning the plan and its north together must not change any of the 30 features.
    func testFeaturesDoNotChangeWhenPlanAndNorthTurnTogether() {
        var h = demo(north: 37)
        h.openings[0].isOpen = true
        h.openings[0].openArea = 0.3
        h.garageRects = [CGRect(x: 7.5, y: -3, width: 6.1, height: 6.1)]
        var g = GeneratorPlacement(position: CGPoint(x: 2, y: 11), exhaustAngle: 0.4)
        let weather = Weather(windSpeed: 3, windFromDegrees: 230, outdoorTempC: 1)
        let base = RoomFeatures.rows(house: h, generator: g, weather: weather, yearBuilt: .y1980to2000)
        var t = h
        for _ in 0..<3 {
            t = turned(t)
            g = GeneratorPlacement(position: CGPoint(x: -g.position.y, y: g.position.x),
                                   exhaustAngle: g.exhaustAngle + Double.pi / 2)
            let rows = RoomFeatures.rows(house: t, generator: g, weather: weather, yearBuilt: .y1980to2000)
            XCTAssertEqual(rows.count, base.count)
            for (a, b) in zip(base, rows) {
                for (x, y) in zip(a, b) {
                    XCTAssertEqual(x, y, accuracy: 1e-6 * max(1, abs(x)))
                }
            }
        }
    }

    /// North unknown: never "Lower predicted CO", and never less serious than any single wind direction.
    func testUnknownNorthIsNeverLessCautious() {
        let predictor = PlaceholderPredictor()
        let unknown = demo(north: nil)
        let known = demo(north: 0)
        XCTAssertFalse(unknown.isNorthKnown)
        let spots = [CGPoint(x: 0, y: 40), CGPoint(x: -14, y: -2), CGPoint(x: 0, y: 11.5), CGPoint(x: 15, y: -1)]
        for spot in spots {
            let g = GeneratorPlacement(position: spot, exhaustAngle: Double.pi / 2)
            let worst = predictor.predict(house: unknown, generator: g,
                                          weather: Weather(windSpeed: 1, windFromDegrees: 200, outdoorTempC: 0),
                                          yearBuilt: .y1980to2000, generatorType: .conventional)
            XCTAssertNotEqual(worst.overall, .lower)
            XCTAssertFalse(worst.rooms.contains { $0.level == .lower })
            XCTAssertFalse(worst.zone.contains { $0.level == .lower })
            for d in NorthSafety.sweepDegrees {
                let one = predictor.predict(house: known, generator: g,
                                            weather: Weather(windSpeed: 1, windFromDegrees: d, outdoorTempC: 0),
                                            yearBuilt: .y1980to2000, generatorType: .conventional)
                XCTAssertGreaterThanOrEqual(NorthSafety.rank(worst.overall), NorthSafety.rank(one.overall))
            }
        }
    }

    /// A plan saved before north existed still opens, with north unknown; a new one keeps its north.
    func testOldPlansLoadWithUnknownNorth() throws {
        let data = try JSONEncoder().encode(demo(north: 123))
        let back = try JSONDecoder().decode(HouseModel.self, from: data)
        XCTAssertEqual(back.planNorthDeg ?? -1, 123, accuracy: 1e-9)
        XCTAssertEqual(back.northSource, .manual)

        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        dict.removeValue(forKey: "planNorthDeg")
        dict.removeValue(forKey: "northAccuracyDeg")
        dict.removeValue(forKey: "northSource")
        let old = try JSONDecoder().decode(HouseModel.self, from: JSONSerialization.data(withJSONObject: dict))
        XCTAssertNil(old.planNorthDeg)
        XCTAssertEqual(old.northSource, .unknown)
        XCTAssertFalse(old.isNorthKnown)
    }
}
