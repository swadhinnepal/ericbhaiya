import XCTest
import Foundation
@testable import GenSpot

// ScanFlagTests.swift
//
// A multi-floor scan keeps the "bad items were left out" mark (HouseModel.droppedBadItems) of any
// floor. Plain geometry on ScanConverter.FlatScan; nothing here touches saved files.

final class ScanFlagTests: XCTestCase {
    typealias FlatScan = ScanConverter.FlatScan
    typealias Pt = ScanConverter.Pt

    private func P(_ x: Double, _ y: Double) -> Pt { Pt(x: x, y: y) }

    private func box(bottom: Double, story: Int, name: String) -> FlatScan {
        var s = FlatScan()
        let c = [P(0, 0), P(5, 0), P(5, 4), P(0, 4)]
        for i in 0..<4 {
            s.walls.append(FlatScan.WallLine(start: c[i], end: c[(i + 1) % 4], bottom: bottom, height: 2.5, story: story))
        }
        s.floors = [c]
        s.floorStories = [story]
        s.floorHeights = [bottom]
        s.rooms = [FlatScan.RoomTag(name: name, isBedroom: false, center: P(2.5, 2), story: story, height: bottom + 0.2)]
        return s
    }

    private func twoFloors(badUpstairs: Bool) -> [FlatScan] {
        let down = box(bottom: 0, story: 0, name: "Living room")
        var up = box(bottom: 2.8, story: 1, name: "Bedroom")
        if badUpstairs {
            // A window far wider than any house: left out, so that floor is marked.
            up.holes = [FlatScan.Hole(kind: .window, center: P(2.5, 0), along: P(1, 0), width: 5000,
                                      bottom: 3.7, story: 1)]
        }
        return [down, up]
    }

    func testMultiFloorMergeKeepsDroppedFlag() {
        let r = ScanMerge.convertWithoutStructure(twoFloors(badUpstairs: true)).result
        XCTAssertGreaterThan(Set(r.house.rooms.map { $0.floorZ }).count, 1, "should be two floors")
        XCTAssertTrue(r.house.droppedBadItems)
    }

    func testCleanMultiFloorMergeIsNotFlagged() {
        let r = ScanMerge.convertWithoutStructure(twoFloors(badUpstairs: false)).result
        XCTAssertGreaterThan(Set(r.house.rooms.map { $0.floorZ }).count, 1, "should be two floors")
        XCTAssertFalse(r.house.droppedBadItems)
        XCTAssertEqual(r.house.rooms.count, 2)
        XCTAssertEqual(r.house.walls.count, 8)
    }

    func testCleanMergeSameAsBeforeThroughConvert() {
        let r = ScanMerge.convert(ScanMerge.combine(twoFloors(badUpstairs: false)))
        XCTAssertFalse(r.house.droppedBadItems)
        XCTAssertEqual(r.house.walls.count, 8)
    }
}
