import XCTest
import Foundation
import CoreGraphics
@testable import GenSpot

/// CornerFinder (AR alignment): the point is always a real vertex of the house outline, and the
/// direction is the outline edge leaving it closest to the ideal wall direction.
final class CornerFinderTests: XCTestCase {

    private func house(_ loop: [CGPoint], garage: [CGRect] = []) -> HouseModel {
        var walls: [HouseModel.Wall] = []
        for i in loop.indices {
            walls.append(HouseModel.Wall(start: loop[i], end: loop[(i + 1) % loop.count]))
        }
        return HouseModel(walls: walls, openings: [], rooms: [], garageRects: garage)
    }

    private func assertPoint(_ a: CGPoint, _ x: Double, _ y: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Double(a.x), x, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(Double(a.y), y, accuracy: 1e-6, file: file, line: line)
    }

    func testRectangleHouse() {
        let h = house([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 8), CGPoint(x: 0, y: 8)])
        let sw = CornerFinder.find(house: h, east: false, south: true, wallRunsLeftRight: true)
        assertPoint(sw.point, 0, 8)
        XCTAssertEqual(Double(sw.dir.dx), 1, accuracy: 1e-6)
        XCTAssertEqual(Double(sw.dir.dy), 0, accuracy: 1e-6)
        let ne = CornerFinder.find(house: h, east: true, south: false, wallRunsLeftRight: false)
        assertPoint(ne.point, 10, 0)
        XCTAssertEqual(Double(ne.dir.dy), 1, accuracy: 1e-6)     // down the east wall
    }

    func testLShapedHouseBoxCornerEmpty() {
        // L: the north-east part (x 6...10, y 0...4) is missing, so the box corner (10, 0) is in the air.
        let h = house([CGPoint(x: 0, y: 0), CGPoint(x: 6, y: 0), CGPoint(x: 6, y: 4), CGPoint(x: 10, y: 4),
                       CGPoint(x: 10, y: 8), CGPoint(x: 0, y: 8)])
        let r = CornerFinder.find(house: h, east: true, south: false, wallRunsLeftRight: true)
        // Nearest real vertex to (10, 0) is (6, 0) (distance 4) or (10, 4) (distance 4): either is on the outline.
        let onOutline = h.walls.contains { w in
            (abs(w.start.x - r.point.x) < 1e-6 && abs(w.start.y - r.point.y) < 1e-6)
            || (abs(w.end.x - r.point.x) < 1e-6 && abs(w.end.y - r.point.y) < 1e-6)
        }
        XCTAssertTrue(onOutline)
        XCTAssertFalse(abs(r.point.x - 10) < 1e-6 && abs(r.point.y) < 1e-6)
        XCTAssertEqual(Double(hypot(r.dir.dx, r.dir.dy)), 1, accuracy: 1e-6)
        // Along the top wall, heading west from the vertex: that is the edge closest to (-1, 0).
        let sw = CornerFinder.find(house: h, east: true, south: false, wallRunsLeftRight: true)
        if abs(sw.point.x - 6) < 1e-6 { XCTAssertEqual(Double(sw.dir.dx), -1, accuracy: 1e-6) }
    }

    func testGarageExtendsTheOutline() {
        // A 10 x 8 house with a garage stuck on the east side (x 10...16, y 2...8).
        let garage = CGRect(x: 10, y: 2, width: 6, height: 6)
        let h = house([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 8), CGPoint(x: 0, y: 8)],
                      garage: [garage])
        // South-east corner of the outline box is the garage corner (16, 8).
        let se = CornerFinder.find(house: h, east: true, south: true, wallRunsLeftRight: true)
        assertPoint(se.point, 16, 8)
        XCTAssertEqual(Double(se.dir.dx), -1, accuracy: 1e-6)    // west along the garage's south side
        // North-east: the box corner (16, 0) is empty; the nearest real vertex is the garage corner (16, 2).
        let ne = CornerFinder.find(house: h, east: true, south: false, wallRunsLeftRight: false)
        assertPoint(ne.point, 16, 2)
        XCTAssertEqual(Double(ne.dir.dy), 1, accuracy: 1e-6)
    }

    func testEmptyPlanFallsBackToIdeal() {
        let h = HouseModel(walls: [], openings: [], rooms: [])
        let r = CornerFinder.find(house: h, east: false, south: true, wallRunsLeftRight: true)
        XCTAssertEqual(Double(r.dir.dx), 1)
    }
}
