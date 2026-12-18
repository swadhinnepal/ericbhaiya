import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// HistorySharedWallTests.swift
// 1. History's shared-wall cap: a saved Lower risk for a spot that is NOW past a wall shared with a
//    neighbor is shown as Warning (PredictionRecord.sharedWallCap / isSpotPastSharedWall). High risk
//    and Warning never change; a detached house and demo-house records never change.
// 2. The History chart never places a NaN ppm on the scale (HistoryChartRules.plotY / scaleTop).
// 3. AppState.droppedSomething (the house's bad-item cover) is false for a normal plan.
// 4. A watched spot the file refuses is not kept (HourlyCheck.spotToWatch), and clearing leaves
//    nothing for a restart to resume.
// Pure values only. The only files touched are throwaway temporary files, deleted at the end.
final class HistorySharedWallTests: XCTestCase {

    // MARK: - A townhouse 6 m wide (x -3...3), 10 m deep (y -5...5), plan y down

    private let leftID = UUID()

    private func townhouse(leftShared: Bool) -> HouseModel {
        let walls = [
            HouseModel.Wall(start: CGPoint(x: -3, y: -5), end: CGPoint(x: 3, y: -5)),
            HouseModel.Wall(start: CGPoint(x: 3, y: -5), end: CGPoint(x: 3, y: 5)),
            HouseModel.Wall(start: CGPoint(x: 3, y: 5), end: CGPoint(x: -3, y: 5)),
            HouseModel.Wall(id: leftID, start: CGPoint(x: -3, y: 5), end: CGPoint(x: -3, y: -5)),
        ]
        let room = HouseModel.Room(name: "Living room", center: .zero,
                                   size: CGSize(width: 6, height: 10), isBedroom: false)
        let front = HouseModel.Opening(kind: .window, position: CGPoint(x: 0, y: -5),
                                       outwardNormal: CGVector(dx: 0, dy: -1), width: 1, sillHeight: 0.9,
                                       roomID: room.id, isOpen: true, openArea: 0.2, isLabeled: true)
        var h = HouseModel(walls: walls, openings: [front], rooms: [room],
                           planNorthDeg: 0, northSource: .manual, attachedGarage: false,
                           wholeHomeInPlan: .yes, hasBasement: false)
        if leftShared { XCTAssertTrue(h.setWallShared(leftID, true)) }
        return h
    }

    private let neighborSide = (x: -12.0, y: 0.0)     // past the left (shared) wall
    private let frontSpot = (x: 0.0, y: -14.0)        // in front: never past it

    private func record(level: RiskLevel, at spot: (x: Double, y: Double)?, hourly: Bool = true,
                        demo: Bool = false) -> PredictionRecord {
        var r = PredictionRecord(id: UUID(), date: Date(timeIntervalSince1970: 1_800_000_000),
                                 overall: level.rawValue,
                                 rooms: [.init(name: "Living room", isBedroom: false, peakPPM: 2, level: level.rawValue)],
                                 nearestOpeningMeters: 12, windSpeed: 3, windFromDegrees: 180, outdoorTempC: 5,
                                 generatorType: GeneratorType.conventional.rawValue,
                                 usingDemoHouse: demo, isPlaceholder: false,
                                 source: hourly ? .hourly : .tap, isForecast: false,
                                 generatorX: spot?.x, generatorY: spot?.y,
                                 ruleVersion: PredictionRecord.currentRule)
        r.distanceToOutlineMeters = 12
        return r
    }

    /// What History shows for the whole answer: displayLevel, then the shared-wall cap with the
    /// current plan's barriers (as the History screen does).
    private func shown(_ r: PredictionRecord, in house: HouseModel) -> RiskLevel? {
        let past = r.isSpotPastSharedWall(barriers: SharedWalls.barriers(house))
        return PredictionRecord.sharedWallCap(r.displayLevel(now: r.date), spotPastSharedWall: past)
    }

    // MARK: 1. Shared-wall cap

    func testLowerRiskPastANewlySharedWallIsShownAsWarning() {
        let before = townhouse(leftShared: false)
        let after = townhouse(leftShared: true)
        for hourly in [true, false] {          // an observed hourly record and a tap record
            let r = record(level: .lower, at: neighborSide, hourly: hourly)
            XCTAssertEqual(r.displayLevel(now: r.date), .lower, "the record itself still says Lower risk")
            XCTAssertEqual(shown(r, in: before), .lower, "no shared wall yet: unchanged")
            XCTAssertTrue(r.isSpotPastSharedWall(barriers: SharedWalls.barriers(after)))
            XCTAssertEqual(shown(r, in: after), .cantTell, "past the shared wall now: Warning")
        }
    }

    func testFrontSpotKeepsLowerRisk() {
        let r = record(level: .lower, at: frontSpot)
        XCTAssertFalse(r.isSpotPastSharedWall(barriers: SharedWalls.barriers(townhouse(leftShared: true))))
        XCTAssertEqual(shown(r, in: townhouse(leftShared: true)), .lower)
    }

    func testHighRiskAndWarningNeverChange() {
        let h = townhouse(leftShared: true)
        XCTAssertEqual(shown(record(level: .higher, at: neighborSide), in: h), .higher)
        XCTAssertEqual(shown(record(level: .cantTell, at: neighborSide), in: h), .cantTell)
        XCTAssertEqual(PredictionRecord.sharedWallCap(.higher, spotPastSharedWall: true), .higher)
        XCTAssertEqual(PredictionRecord.sharedWallCap(.cantTell, spotPastSharedWall: true), .cantTell)
        XCTAssertNil(PredictionRecord.sharedWallCap(nil, spotPastSharedWall: true))
        XCTAssertEqual(PredictionRecord.sharedWallCap(.lower, spotPastSharedWall: false), .lower)
        XCTAssertEqual(PredictionRecord.sharedWallCap(.lower, spotPastSharedWall: true), .cantTell)
    }

    func testDetachedHouseChangesNothing() {
        let h = townhouse(leftShared: false)
        XCTAssertTrue(SharedWalls.barriers(h).isEmpty)
        let spots: [(x: Double, y: Double)?] = [neighborSide, frontSpot, nil, (x: Double.nan, y: 0)]
        for spot in spots {
            let r = record(level: .lower, at: spot)
            XCTAssertFalse(r.isSpotPastSharedWall(barriers: SharedWalls.barriers(h)))
            XCTAssertEqual(shown(r, in: h), .lower)
        }
    }

    func testDemoHouseRecordIsNotJudgedByTheCurrentPlan() {
        let r = record(level: .lower, at: neighborSide, demo: true)
        XCTAssertFalse(r.isSpotPastSharedWall(barriers: SharedWalls.barriers(townhouse(leftShared: true))))
        XCTAssertEqual(r.displayLevel(now: r.date), .cantTell, "a demo record is never Lower risk anyway")
    }

    func testUnknownSpotCountsAsPastWhenThereIsASharedWall() {
        let barriers = SharedWalls.barriers(townhouse(leftShared: true))
        XCTAssertTrue(record(level: .lower, at: nil).isSpotPastSharedWall(barriers: barriers))
        XCTAssertTrue(record(level: .lower, at: (x: .nan, y: 0)).isSpotPastSharedWall(barriers: barriers))
        XCTAssertTrue(record(level: .lower, at: (x: .infinity, y: 0)).isSpotPastSharedWall(barriers: barriers))
    }

    func testRoomLevelIsCappedToo() {
        let h = townhouse(leftShared: true)
        let r = record(level: .lower, at: neighborSide)
        let past = r.isSpotPastSharedWall(barriers: SharedWalls.barriers(h))
        XCTAssertEqual(r.level(forRoom: "Living room", now: r.date), .lower)
        XCTAssertEqual(PredictionRecord.sharedWallCap(r.level(forRoom: "Living room", now: r.date),
                                                      spotPastSharedWall: past), .cantTell)
    }

    func testReasonTextHasNoForbiddenWord() {
        XCTAssertFalse(GreenGates.sharedWallSpotReason.lowercased().contains("safe"))
        XCTAssertFalse(HourlyCheck.spotNotSavedMessage.lowercased().contains("safe"))
    }

    // MARK: 2. NaN ppm off the chart's scale

    func testPlotYPutsANonFinitePPMInTheRowUnderTheScale() {
        let yTop = 20.0
        let row = HistoryChartRules.warningRow(yTop: yTop).mid
        for level in [RiskLevel.higher, .lower] {
            XCTAssertEqual(HistoryChartRules.plotY(ppm: 12, level: level, yTop: yTop), 12)
            for bad in [Double.nan, .infinity, -.infinity] {
                let y = HistoryChartRules.plotY(ppm: bad, level: level, yTop: yTop)
                XCTAssertTrue(y.isFinite)
                XCTAssertEqual(y, row)
            }
        }
        XCTAssertEqual(HistoryChartRules.plotY(ppm: .nan, level: .cantTell, yTop: yTop), row)
        XCTAssertEqual(HistoryChartRules.plotY(ppm: .nan, level: nil, yTop: yTop), row)
        XCTAssertTrue(HistoryChartRules.plotY(ppm: .nan, level: .higher, yTop: .nan).isFinite)
    }

    func testScaleTopIgnoresNonFinitePPM() {
        let top = HistoryChartRules.scaleTop(ppms: [.nan, 7, .infinity, 30],
                                             levels: [.higher, .lower, .higher, .cantTell])
        XCTAssertEqual(top, 7)
    }

    // MARK: 3. Bad-item cover leaves a normal plan alone

    func testNormalPlanHasNothingDropped() {
        let h = townhouse(leftShared: true)
        XCTAssertFalse(AppState.droppedSomething(from: h, to: h.withoutBadItems()))
        XCTAssertEqual(h.withoutBadItems(), h)
        XCTAssertFalse(AppState.droppedSomething(from: .demo, to: HouseModel.demo.withoutBadItems()))
    }

    func testPlanWithABadOutsideWallIsCleaned() {
        var h = townhouse(leftShared: false)
        h.walls.append(HouseModel.Wall(start: CGPoint(x: Double.nan, y: 0), end: CGPoint(x: 3, y: 0)))
        let clean = h.withoutBadItems()
        XCTAssertTrue(AppState.droppedSomething(from: h, to: clean))
        XCTAssertTrue(clean.droppedBadItems)
        XCTAssertFalse(AppState.droppedSomething(from: clean, to: clean.withoutBadItems()), "cleaning twice is a no-op")
    }

    // MARK: 4. A refused watched spot is not kept

    private func spot(x: Double, y: Double) -> WatchedSpot {
        WatchedSpot(generator: GeneratorPlacement(position: CGPoint(x: x, y: y), exhaustAngle: 0.5),
                    generatorType: .conventional, yearBuilt: .after2000,
                    usingDemoHouse: false, house: nil,
                    savedAt: Date(timeIntervalSince1970: 1_800_000_000))
    }

    func testSpotToWatchKeepsOnlyASavedSpot() {
        let good = spot(x: 0, y: -14)
        XCTAssertEqual(HourlyCheck.spotToWatch(good, saved: true), good)
        XCTAssertNil(HourlyCheck.spotToWatch(good, saved: false))
    }

    func testRefusedSpotThenClearLeavesNothingToResume() {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-watched-spot-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let older = spot(x: 0, y: -14)
        XCTAssertTrue(WatchedSpotStore.save(older, to: file))
        let bad = spot(x: .nan, y: 0)
        let saved = WatchedSpotStore.save(bad, to: file)
        XCTAssertFalse(saved, "a spot that isn't a real point is refused")
        XCTAssertEqual(WatchedSpotStore.load(from: file)?.generatorX, older.generatorX,
                       "the file still holds the older spot")
        XCTAssertNil(HourlyCheck.spotToWatch(bad, saved: saved), "so nothing is watched in memory")
        WatchedSpotStore.clear(at: file)        // and AppState clears the file too
        XCTAssertNil(WatchedSpotStore.load(from: file), "a restart can't resume the older spot")
    }
}
