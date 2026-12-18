import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// BadWallTests.swift
//
// A wall, room or opening with impossible numbers (NaN, infinity, 1e9 m, from a damaged saved file
// or a runaway scan) must never reach RoomFeatures: it samples each outside wall every metre, so an
// infinite wall crashes and a 1e9 m one hangs. HouseModel.withoutBadItems leaves such items out
// when a plan is read (HouseModel's decoder) or converted (ScanConverter), and marks the plan
// (droppedBadItems) so GreenGates calls it a broken scan: never Lower risk. A normal plan comes
// back exactly as it was. Nothing here reads or writes the app's saved files.

final class BadWallTests: XCTestCase {
    typealias FlatScan = ScanConverter.FlatScan
    typealias Pt = ScanConverter.Pt

    private let demo = HouseModel.demo

    private func roundTrip(_ h: HouseModel) throws -> HouseModel {
        try JSONDecoder().decode(HouseModel.self, from: JSONEncoder().encode(h))
    }

    private func rows(_ h: HouseModel) -> [[Double]] {
        RoomFeatures.rows(house: h, generatorPosition: CGPoint(x: 0, y: 15), exhaustAngle: .pi / 2,
                          windSpeed: 2, windFromDegrees: 200, outdoorTempC: 0, leakFactor: 1)
    }

    /// Every outside-wall piece RoomFeatures would sample is a real number and no longer than a
    /// house side, so sampling finishes at once.
    private func assertFeaturesAreBounded(_ h: HouseModel, file: StaticString = #filePath, line: UInt = #line) {
        let scene = RoomFeatures.scene(for: h)
        for r in scene.rooms {
            for w in r.extWalls {
                XCTAssertTrue(w.len.isFinite && w.len <= HouseModel.maxSideM, "piece \(w.len)", file: file, line: line)
            }
            XCTAssertLessThan(RoomFeatures.wallSamples(r).count, 2_000, file: file, line: line)
        }
    }

    private func wall(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, ext: Bool = true) -> HouseModel.Wall {
        HouseModel.Wall(start: CGPoint(x: x1, y: y1), end: CGPoint(x: x2, y: y2), isExterior: ext)
    }

    // MARK: - A normal house is untouched

    func testDemoHousePassesUnchanged() throws {
        XCTAssertTrue(demo.isUsablePlan)
        XCTAssertFalse(demo.droppedBadItems)
        XCTAssertEqual(demo.withoutBadItems(), demo)
        let read = try roundTrip(demo)
        XCTAssertEqual(read, demo)
        XCTAssertEqual(rows(read), rows(demo), "model inputs must be bit-identical")
        XCTAssertNil(GreenGates.brokenScanDetail(house: read))
        XCTAssertEqual(GreenGates.houseBlock(house: read), GreenGates.houseBlock(house: demo))
    }

    func testOldPlanWithoutTheMarkReadsAsNotDropped() throws {
        let old = Data("{\"walls\": [], \"openings\": [], \"rooms\": []}".utf8)
        let h = try JSONDecoder().decode(HouseModel.self, from: old)
        XCTAssertFalse(h.droppedBadItems)
    }

    func testZeroLengthWallIsKept() {
        // Harmless (the CO model skips it), so it stays and the model inputs don't move.
        var h = demo
        h.walls.append(wall(1, 1, 1, 1))
        XCTAssertTrue(h.isUsablePlan)
        XCTAssertEqual(h.withoutBadItems(), h)
    }

    // MARK: - Bad walls

    func testNaNInsideWallIsDroppedQuietly() {
        var h = demo
        h.walls.append(wall(.nan, 0, 3, 0, ext: false))
        XCTAssertFalse(h.isUsablePlan)
        let clean = h.withoutBadItems()
        XCTAssertEqual(clean.walls, demo.walls)
        XCTAssertFalse(clean.droppedBadItems)
        XCTAssertEqual(rows(clean), rows(demo))
        XCTAssertNil(GreenGates.brokenScanDetail(house: clean))
    }

    func testNaNInfiniteAndHugeOutsideWallsAreDroppedAndBlockGreen() {
        for bad in [wall(.nan, 0, 3, 0), wall(0, 0, .infinity, 0), wall(-.infinity, 2, 4, 2),
                    wall(-5, 4.9, 1e9, 4.9), wall(0, 0, 0, 250), wall(600, 0, 601, 0)] {
            var h = demo
            h.walls.append(bad)
            XCTAssertFalse(h.isUsablePlan, "\(bad)")
            XCTAssertEqual(GreenGates.brokenScanDetail(house: h), GreenGates.brokenBadPlan, "\(bad)")
            let clean = h.withoutBadItems()
            XCTAssertEqual(clean.walls, demo.walls, "\(bad)")
            XCTAssertTrue(clean.droppedBadItems, "\(bad)")
            XCTAssertTrue(clean.isUsablePlan)
            XCTAssertEqual(GreenGates.houseBlock(house: clean),
                           GreenGates.brokenScanReason(GreenGates.brokenBadPlan), "\(bad)")
            assertFeaturesAreBounded(clean)
        }
    }

    func testHugeWallInASavedFileIsDroppedOnRead() throws {
        var h = demo
        h.walls.append(wall(-7.5, -4.9, 1e9, -4.9))         // JSON can hold 1e9, not NaN
        let read = try roundTrip(h)
        XCTAssertEqual(read.walls, demo.walls)
        XCTAssertTrue(read.droppedBadItems)
        XCTAssertEqual(GreenGates.brokenScanBlock(house: read),
                       GreenGates.brokenScanReason(GreenGates.brokenBadPlan))
        assertFeaturesAreBounded(read)
        // The mark is saved with the plan: reading it again still blocks green.
        let again = try roundTrip(read)
        XCTAssertTrue(again.droppedBadItems)
        XCTAssertEqual(GreenGates.brokenScanDetail(house: again), GreenGates.brokenBadPlan)
    }

    // MARK: - Bad rooms, openings and garages

    func testHugeRoomInASavedFileNeverReachesTheFeatures() throws {
        var h = demo
        h.rooms[0].size = CGSize(width: 1e9, height: 5.3)   // would be 1e9 wall samples
        XCTAssertFalse(h.isUsablePlan)
        let read = try roundTrip(h)
        XCTAssertEqual(read.rooms.count, demo.rooms.count - 1)
        XCTAssertTrue(read.droppedBadItems)
        XCTAssertTrue(read.isUsablePlan)
        XCTAssertEqual(GreenGates.brokenScanDetail(house: read), GreenGates.brokenBadPlan)
        assertFeaturesAreBounded(read)
    }

    func testBadRoomsOpeningsAndGaragesAreDroppedAndMarked() {
        var rooms = demo.rooms
        rooms[1].center = CGPoint(x: Double.infinity, y: 0)
        rooms[2].ceilingHeight = .nan
        rooms[3].floorZ = 1e12
        var openings = demo.openings
        openings[0].openArea = .nan
        openings[1].width = 1e30
        openings[2].outwardNormal = CGVector(dx: Double.nan, dy: 1)
        openings[3].position = CGPoint(x: 1e6, y: 0)
        var h = demo
        h.rooms = rooms
        h.openings = openings
        h.garageRects = [CGRect(x: 7.5, y: -4, width: Double.infinity, height: 6)]
        XCTAssertFalse(h.isUsablePlan)
        let clean = h.withoutBadItems()
        XCTAssertEqual(clean.rooms.map(\.id), [demo.rooms[0].id, demo.rooms[4].id])
        XCTAssertEqual(clean.openings.map(\.id), demo.openings.dropFirst(4).map(\.id))
        XCTAssertTrue(clean.garageRects.isEmpty)
        XCTAssertTrue(clean.droppedBadItems)
        XCTAssertTrue(clean.isUsablePlan)
        XCTAssertEqual(GreenGates.brokenScanDetail(house: clean), GreenGates.brokenBadPlan)
        assertFeaturesAreBounded(clean)
    }

    func testPlanSpreadWiderThanTheBoxIsABrokenScan() {
        // Every item is fine on its own, but the plan is 600 m across: blocked, nothing dropped.
        var h = demo
        h.walls.append(wall(-300, 0, -299, 0))
        h.walls.append(wall(300, 0, 301, 0))
        XCTAssertTrue(h.walls.allSatisfy(HouseModel.isUsable))
        XCTAssertFalse(h.isUsablePlan)
        XCTAssertEqual(h.withoutBadItems(), h)
        XCTAssertEqual(GreenGates.brokenScanDetail(house: h), GreenGates.brokenBadPlan)
    }

    func testBadPlanReasonIsListedAndPlain() {
        XCTAssertTrue(GreenGates.brokenScanDetails.contains(GreenGates.brokenBadPlan))
        let reason = GreenGates.brokenScanReason(GreenGates.brokenBadPlan)
        XCTAssertTrue(GreenGates.allReasons.contains(reason))
        XCTAssertFalse(reason.lowercased().contains("safe"), reason)
    }

    // MARK: - Scans

    private func P(_ x: Double, _ y: Double) -> Pt { Pt(x: x, y: y) }

    /// An 8 x 6 m one-room scan with a window, like one RoomPlan capture.
    private func boxScan() -> FlatScan {
        var s = FlatScan()
        let c = [P(0, 0), P(8, 0), P(8, 6), P(0, 6)]
        for i in 0..<4 {
            s.walls.append(FlatScan.WallLine(start: c[i], end: c[(i + 1) % 4], bottom: 0, height: 2.5))
        }
        s.floors = [c]
        s.floorStories = [0]
        s.floorHeights = [0]
        s.holes = [FlatScan.Hole(kind: .window, center: P(4, 0), along: P(1, 0), width: 1.2, bottom: 0.9)]
        s.rooms = [FlatScan.RoomTag(name: "Living room", isBedroom: false, center: P(4, 3), story: 0)]
        return s
    }

    func testNormalScanIsUnchanged() {
        let s = boxScan()
        let parts = ScanConverter.usableParts(of: s)
        XCTAssertFalse(parts.dropped)
        XCTAssertEqual(parts.scan.walls.count, s.walls.count)
        XCTAssertEqual(parts.scan.floors, s.floors)
        XCTAssertEqual(parts.scan.floorStories, s.floorStories)
        XCTAssertEqual(parts.scan.floorHeights, s.floorHeights)
        let h = ScanConverter.convert(s).house
        XCTAssertFalse(h.droppedBadItems)
        XCTAssertTrue(h.isUsablePlan)
        XCTAssertEqual(h.withoutBadItems(), h)
        XCTAssertNotEqual(GreenGates.brokenScanDetail(house: h), GreenGates.brokenBadPlan)
    }

    func testScanWithRunawayWallsIsMarkedBroken() {
        for far in [1e9, 1e300] {
            var s = boxScan()
            s.walls.append(FlatScan.WallLine(start: P(0, 0), end: P(far, 0), bottom: 0, height: 2.5))
            let h = ScanConverter.convert(s).house                  // must not trap or hang
            XCTAssertTrue(h.droppedBadItems, "\(far)")
            XCTAssertTrue(h.isUsablePlan, "\(far)")
            XCTAssertEqual(GreenGates.brokenScanDetail(house: h), GreenGates.brokenBadPlan, "\(far)")
            assertFeaturesAreBounded(h)
        }
    }

    func testScanWithFarFloorOrWindowIsMarkedBroken() {
        var s = boxScan()
        s.floors.append([P(0, 0), P(1e9, 0), P(1e9, 1e9)])
        s.floorStories.append(0)
        s.floorHeights.append(0)
        var parts = ScanConverter.usableParts(of: s)
        XCTAssertTrue(parts.dropped)
        XCTAssertEqual(parts.scan.floors.count, 1)
        XCTAssertEqual(parts.scan.floorStories.count, 1)
        XCTAssertTrue(ScanConverter.convert(s).house.droppedBadItems)

        s = boxScan()
        s.holes.append(FlatScan.Hole(kind: .door, center: P(4, 6), along: P(1, 0), width: .infinity, bottom: 0))
        parts = ScanConverter.usableParts(of: s)
        XCTAssertTrue(parts.dropped)
        XCTAssertEqual(parts.scan.holes.count, 1)
        XCTAssertTrue(ScanConverter.convert(s).house.droppedBadItems)
    }

    func testNaNScanWallIsStillSkippedQuietly() {
        // convert has always skipped walls that aren't real numbers; that stays as it was.
        var s = boxScan()
        s.walls.append(FlatScan.WallLine(start: P(.nan, 0), end: P(3, 0), bottom: 0, height: 2.5))
        XCTAssertFalse(ScanConverter.usableParts(of: s).dropped)
        let h = ScanConverter.convert(s).house
        XCTAssertFalse(h.droppedBadItems)
        XCTAssertTrue(h.isUsablePlan)
    }

    // MARK: - The predictor never sees a bad plan

    func testPredictorOnAReadBackBadPlanFinishesAndIsNeverGreen() throws {
        let p: CoreMLPredictor
        do { p = try CoreMLParityTests.predictor.get().0 } catch {
            throw XCTSkip("GenSpotCO model not available: \(error)")
        }
        var h = demo
        h.planNorthDeg = 0
        h.walls.append(wall(-7.5, -4.9, 1e9, -4.9))
        h.rooms[4].size = CGSize(width: 1e9, height: 1e9)
        let read = try roundTrip(h)
        XCTAssertTrue(read.isUsablePlan, "only usable items reach the predictor")
        let spot = GeneratorPlacement(position: CGPoint(x: 0, y: 30), exhaustAngle: .pi / 2)
        let a = p.predict(house: read, generator: spot, weather: Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 0),
                          yearBuilt: .unknown, generatorType: .conventional, generatorSize: .medium)
        XCTAssertNotEqual(a.overall, .lower)
        XCTAssertFalse(a.zone.contains { $0.level == .lower })
        XCTAssertFalse(a.rooms.contains { $0.level == .lower })
    }

    // MARK: - Numbers on screen

    func testWholeNumberForScreenNeverTraps() {
        XCTAssertNil(HouseModel.wholeNumberForScreen(.nan))
        XCTAssertNil(HouseModel.wholeNumberForScreen(.infinity))
        XCTAssertNil(HouseModel.wholeNumberForScreen(-.infinity))
        XCTAssertNil(HouseModel.wholeNumberForScreen(1e300))
        XCTAssertEqual(HouseModel.wholeNumberForScreen(12.4), 12)
        XCTAssertEqual(HouseModel.wholeNumberForScreen(12.5), 13)
        XCTAssertEqual(HouseModel.wholeNumberForScreen(-3.6), -4)
        XCTAssertEqual(HouseModel.wholeNumberForScreen(0), 0)
    }
}
