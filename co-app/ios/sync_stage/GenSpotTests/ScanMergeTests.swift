import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// ScanMergeTests.swift
//
// Checks Services/ScanMerge.swift: rooms scanned one by one ("Add a room") joined into one plan.
// Plain geometry on ScanConverter.FlatScan (no RoomPlan), so it runs on Linux too. Nothing here
// reads or writes the app's saved files.

final class ScanMergeTests: XCTestCase {
    typealias FlatScan = ScanConverter.FlatScan
    typealias Pt = ScanConverter.Pt

    private func P(_ x: Double, _ y: Double) -> Pt { Pt(x: x, y: y) }

    /// One scanned room: a box of 4 walls (2.5 m high) standing at `bottom`, its floor outline and
    /// its room tag (RoomPlan's section), like one RoomPlan capture.
    private func room(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, bottom: Double = 0,
                      story: Int = 0, name: String, bedroom: Bool = false) -> FlatScan {
        var s = FlatScan()
        let c = [P(x0, y0), P(x1, y0), P(x1, y1), P(x0, y1)]
        for i in 0..<4 {
            s.walls.append(FlatScan.WallLine(start: c[i], end: c[(i + 1) % 4], bottom: bottom, height: 2.5, story: story))
        }
        s.floors = [c]
        s.floorStories = [story]
        s.floorHeights = [bottom]
        s.rooms = [FlatScan.RoomTag(name: name, isBedroom: bedroom, center: P((x0 + x1) / 2, (y0 + y1) / 2),
                                    story: story, height: bottom + 0.2)]
        return s
    }

    private func hole(_ kind: HouseModel.OpeningKind, _ x: Double, _ y: Double, along: Pt,
                      bottom: Double, story: Int = 0, width: Double = 0.9) -> FlatScan.Hole {
        FlatScan.Hole(kind: kind, center: P(x, y), along: along, width: width, bottom: bottom, story: story)
    }

    /// Living room (0..5 x 0..4) and a bedroom (5..9 x 0..4), scanned one after the other. Both
    /// captures see the wall between them (the bedroom's copy 5 cm off) and the door in it.
    private func twoRoomsDownstairs() -> [FlatScan] {
        var a = room(0, 0, 5, 4, name: "Living room")
        a.holes = [hole(.window, 2.5, 0, along: P(1, 0), bottom: 0.9, width: 1.2),
                   hole(.door, 0, 2, along: P(0, 1), bottom: 0),
                   hole(.door, 5, 2, along: P(0, 1), bottom: 0)]
        var b = room(5.05, 0, 9, 4, name: "Bedroom", bedroom: true)
        b.holes = [hole(.window, 7, 4, along: P(1, 0), bottom: 0.9, width: 1.2),
                   hole(.door, 5.05, 2.1, along: P(0, 1), bottom: 0, width: 0.8)]
        return [a, b]
    }

    /// A bedroom upstairs, over the living room (walls 2.8 m higher). RoomPlan gave it the same
    /// floor number as downstairs (`story`), so only the heights tell.
    private func upstairsBedroom(story: Int = 0, bottom: Double = 2.8) -> FlatScan {
        var c = room(0, 0, 5, 4, bottom: bottom, story: story, name: "Bedroom", bedroom: true)
        c.holes = [hole(.window, 2.5, 0, along: P(1, 0), bottom: bottom + 0.9, story: story, width: 1.2)]
        return c
    }

    private func area(_ h: HouseModel) -> Double {
        h.rooms.reduce(0) { $0 + Double($1.size.width * $1.size.height) }
    }

    // MARK: - Joining

    func testSharedWallAndDoorKeptOnce() {
        let joined = ScanMerge.withoutDuplicates(ScanMerge.combine(twoRoomsDownstairs()))
        XCTAssertEqual(joined.walls.count, 7, "the wall between the rooms is one wall")
        XCTAssertEqual(joined.holes.count, 4, "the door between the rooms is one door")
        XCTAssertEqual(joined.floors.count, 2)
        XCTAssertEqual(joined.rooms.count, 2)
        // The joined wall covers both copies.
        let shared = joined.walls.filter { abs($0.start.x - 5) < 0.1 && abs($0.end.x - 5) < 0.1 }
        XCTAssertEqual(shared.count, 1)
        if let w = shared.first {
            XCTAssertEqual(min(w.start.y, w.end.y), 0, accuracy: 1e-9)
            XCTAssertEqual(max(w.start.y, w.end.y), 4, accuracy: 1e-9)
        }
    }

    func testDifferentWallsAreNotJoined() {
        let a = FlatScan.WallLine(start: P(0, 0), end: P(4, 0), bottom: 0, height: 2.5)
        // parallel but 1 m away, at right angles, end to end without overlap, on another floor
        XCTAssertFalse(ScanMerge.sameWall(a, FlatScan.WallLine(start: P(0, 1), end: P(4, 1), bottom: 0, height: 2.5)))
        XCTAssertFalse(ScanMerge.sameWall(a, FlatScan.WallLine(start: P(0, 0), end: P(0, 4), bottom: 0, height: 2.5)))
        XCTAssertFalse(ScanMerge.sameWall(a, FlatScan.WallLine(start: P(4.1, 0), end: P(8, 0), bottom: 0, height: 2.5)))
        XCTAssertFalse(ScanMerge.sameWall(a, FlatScan.WallLine(start: P(0, 0), end: P(4, 0), bottom: 2.8, height: 2.5, story: 1)))
        XCTAssertTrue(ScanMerge.sameWall(a, FlatScan.WallLine(start: P(3.9, 0.1), end: P(1, 0.1), bottom: 0, height: 2.4)))
        // A window and a door at the same place are two openings.
        let w = hole(.window, 1, 0, along: P(1, 0), bottom: 0.9)
        XCTAssertFalse(ScanMerge.sameHole(w, hole(.door, 1, 0, along: P(1, 0), bottom: 0)))
        XCTAssertTrue(ScanMerge.sameHole(hole(.archway, 1, 0, along: P(1, 0), bottom: 0),
                                         hole(.door, 1.2, 0, along: P(-1, 0), bottom: 0)))
        // A door wins over an archway, and the wider width is kept.
        let merged = ScanMerge.mergedHoles([hole(.archway, 1, 0, along: P(1, 0), bottom: 0, width: 0.8),
                                            hole(.door, 1.2, 0, along: P(1, 0), bottom: 0, width: 0.9)])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.kind, .door)
        XCTAssertEqual(merged.first?.width ?? 0, 0.9, accuracy: 1e-9)
    }

    func testTwoRoomsOnOneFloorMakeAGoodPlan() {
        let result = ScanMerge.convert(ScanMerge.combine(twoRoomsDownstairs()), mode: .indoor)
        let h = result.house
        XCTAssertEqual(h.rooms.count, 2)
        XCTAssertEqual(Set(h.rooms.map { $0.name }), ["Living room", "Bedroom 1"])
        XCTAssertEqual(area(h), 36, accuracy: 2.5)
        XCTAssertTrue(h.rooms.allSatisfy { $0.floorZ == 0 })
        // The door between the rooms leads inside; the front door and both windows lead outside.
        XCTAssertEqual(h.openings.count, 4)
        XCTAssertEqual(h.outsideOpenings.count, 3)
        XCTAssertEqual(h.openings.filter { !$0.leadsOutside }.count, 1)
        // The broken-scan check passes for a good merge.
        XCTAssertNil(GreenGates.brokenScanDetail(house: h))
        // Without StructureBuilder the same rooms make the same plan, with every room kept.
        let fallback = ScanMerge.convertWithoutStructure(twoRoomsDownstairs(), mode: .indoor)
        XCTAssertNil(fallback.keptRoom)
        XCTAssertEqual(fallback.result.house.rooms.count, 2)
    }

    func testOneRoomIsConvertedExactlyAsBefore() {
        var a = room(0, 0, 5, 4, name: "Living room")
        a.holes = [hole(.window, 2.5, 0, along: P(1, 0), bottom: 0.9, width: 1.2)]
        let before = ScanConverter.convert(a, mode: .indoor).house
        let now = ScanMerge.convert(a, mode: .indoor).house
        XCTAssertEqual(now.rooms.map { $0.name }, before.rooms.map { $0.name })
        XCTAssertEqual(now.rooms.map { $0.rect }, before.rooms.map { $0.rect })
        XCTAssertEqual(now.rooms.map { $0.floorZ }, before.rooms.map { $0.floorZ })
        XCTAssertEqual(now.walls.map { [$0.start, $0.end] }, before.walls.map { [$0.start, $0.end] })
        XCTAssertEqual(now.openings.map { $0.position }, before.openings.map { $0.position })
        XCTAssertNil(ScanMerge.convertWithoutStructure([a]).keptRoom)
    }

    // MARK: - Floors

    func testUpstairsFoundByHeightWhenRoomPlanGivesOneFloorNumber() {
        let scans = twoRoomsDownstairs() + [upstairsBedroom()]
        let h = ScanMerge.convert(ScanMerge.combine(scans), mode: .indoor).house
        XCTAssertEqual(h.rooms.count, 3)
        let up = h.rooms.filter { $0.floorZ > 1 }
        XCTAssertEqual(up.count, 1)
        XCTAssertEqual(up.first?.floorZ ?? 0, 2.8, accuracy: 1e-6, "measured floor-to-floor height")
        XCTAssertEqual(h.rooms.filter { $0.floorZ == 0 }.count, 2)
        // Bedrooms numbered across the whole home, downstairs first.
        XCTAssertEqual(h.rooms.filter { $0.isBedroom }.map { $0.name }, ["Bedroom 1", "Bedroom 2"])
        XCTAssertEqual(up.first?.name, "Bedroom 2")
        // The upstairs window belongs to the upstairs room; its sill is measured from that floor.
        let upWindow = h.openings.first { $0.roomID == up.first?.id }
        XCTAssertNotNil(upWindow)
        XCTAssertEqual(upWindow?.sillHeight ?? 0, 0.9, accuracy: 1e-6)
        // Rooms on top of each other on different floors are fine for the broken-scan check.
        XCTAssertNil(GreenGates.brokenScanDetail(house: h))
    }

    func testRoomPlanFloorNumbersAreUsed() {
        let down = twoRoomsDownstairs()
        let h = ScanMerge.convert(ScanMerge.combine(down + [upstairsBedroom(story: 1, bottom: 3.1)]), mode: .indoor).house
        XCTAssertEqual(h.rooms.filter { $0.floorZ > 1 }.first?.floorZ ?? 0, 3.1, accuracy: 1e-6)
    }

    func testFloorHeightFallsBackTo2Point7() {
        // RoomPlan says floor 1, but the walls say 9 m up: not a believable storey.
        let h = ScanMerge.convert(ScanMerge.combine(twoRoomsDownstairs() + [upstairsBedroom(story: 1, bottom: 9)]),
                                  mode: .indoor).house
        XCTAssertEqual(h.rooms.filter { $0.floorZ > 1 }.first?.floorZ ?? 0, ScanConverter.storyHeight, accuracy: 1e-9)
        // And with no heights at all (every wall at 0 m), 2.7 m per storey.
        var s = FlatScan()
        s.walls = [FlatScan.WallLine(start: P(0, 0), end: P(4, 0), bottom: 0, height: 2.5, story: 0),
                   FlatScan.WallLine(start: P(0, 0), end: P(4, 0), bottom: 0, height: 2.5, story: 2)]
        let z = ScanMerge.floorHeights(of: s, stories: [0, 2])
        XCTAssertEqual(z[0], 0)
        XCTAssertEqual(z[2] ?? 0, 2 * ScanConverter.storyHeight, accuracy: 1e-9)
    }

    func testLowestScannedFloorIsAtZero() {
        // A basement (RoomPlan floor -1, 2.6 m below) and the ground floor: the basement is 0 m,
        // the ground floor 2.6 m (ScanConverter's rule; the Basement question covers the rest).
        let basement = room(0, 0, 5, 4, bottom: -2.6, story: -1, name: "Room")
        var ground = room(0, 0, 5, 4, bottom: 0, story: 0, name: "Living room")
        ground.holes = [hole(.window, 2.5, 0, along: P(1, 0), bottom: 0.9, width: 1.2)]
        let h = ScanMerge.convert(ScanMerge.combine([basement, ground]), mode: .indoor).house
        XCTAssertEqual(h.rooms.map { $0.floorZ }.min(), 0)
        XCTAssertEqual(h.rooms.map { $0.floorZ }.max() ?? 0, 2.6, accuracy: 1e-6)
        XCTAssertFalse(h.rooms.contains { $0.floorZ < 0 })
    }

    func testLevels() {
        // Wall bottoms: a floor at 0 (with a landing wall at 1.4), one at 2.8, and one stray wall.
        let lv = ScanMerge.levels([0, 0.02, 0.05, 1.4, 2.8, 2.81, 6.0])
        XCTAssertEqual(lv.count, 2)
        XCTAssertEqual(lv[0], 0.05, accuracy: 1e-9)
        XCTAssertEqual(lv[1], 2.81, accuracy: 1e-9)
        XCTAssertEqual(ScanMerge.levels([0.1, 0, Double.nan]).count, 1)
    }

    // MARK: - Names and caption

    func testRenumbered() {
        func r(_ name: String, bed: Bool = false) -> HouseModel.Room {
            HouseModel.Room(name: name, center: .zero, size: CGSize(width: 3, height: 3), isBedroom: bed)
        }
        let out = ScanMerge.renumbered([r("Bedroom 1", bed: true), r("Kitchen"), r("Bedroom 1", bed: true),
                                        r("Living room"), r("Bathroom"), r("Bathroom")])
        XCTAssertEqual(out.map { $0.name }, ["Bedroom 1", "Kitchen", "Bedroom 2", "Living room", "Bathroom 1", "Bathroom 2"])
    }

    func testRoomCaption() {
        XCTAssertEqual(ScanMerge.roomCaption(room: 2, walls: 5, windows: 1, doors: 2), "Room 2 · 5 walls · 1 window · 2 doors")
        XCTAssertEqual(ScanMerge.roomCaption(room: 1, walls: 1, windows: 0, doors: 1), "Room 1 · 1 wall · 0 windows · 1 door")
        XCTAssertFalse(ScanMerge.roomCaption(room: 1, walls: 4, windows: 1, doors: 1).lowercased().contains("safe"))
    }

    func testFloorArea() {
        XCTAssertEqual(ScanMerge.floorArea(room(0, 0, 5, 4, name: "Room")), 20, accuracy: 1e-9)
        var noFloor = room(0, 0, 3, 2, name: "Room")
        noFloor.floors = []
        XCTAssertEqual(ScanMerge.floorArea(noFloor), 6, accuracy: 1e-9)
    }
}
