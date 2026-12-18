import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// SharedWallTests.swift
// Walls shared with a neighbor (townhouses, duplexes): HouseModel.Wall.isShared and SharedWalls.
// The flag must not change any CO model input (model 3.0 counts party walls as outside walls),
// keeps generator spots off the neighbor's side, and keeps outside openings off shared walls.
// Pure values only: nothing here reads or writes the app's saved files or settings.
final class SharedWallTests: XCTestCase {

    // MARK: - A small townhouse: 6 m wide (x -3...3), 10 m deep (y -5...5), plan y down

    private let leftID = UUID()
    private let rightID = UUID()
    private let topID = UUID()
    private let bottomID = UUID()

    /// Two rooms, front window (top), back door (bottom), a window on the right wall, and an
    /// archway on the left wall that does not lead outside. No wall shared.
    private func townhouse() -> HouseModel {
        let walls = [
            HouseModel.Wall(id: topID, start: CGPoint(x: -3, y: -5), end: CGPoint(x: 3, y: -5)),
            HouseModel.Wall(id: rightID, start: CGPoint(x: 3, y: -5), end: CGPoint(x: 3, y: 5)),
            HouseModel.Wall(id: bottomID, start: CGPoint(x: 3, y: 5), end: CGPoint(x: -3, y: 5)),
            HouseModel.Wall(id: leftID, start: CGPoint(x: -3, y: 5), end: CGPoint(x: -3, y: -5)),
            HouseModel.Wall(start: CGPoint(x: -3, y: 0), end: CGPoint(x: 3, y: 0), isExterior: false),
        ]
        let front = HouseModel.Room(name: "Living room", center: CGPoint(x: 0, y: -2.5),
                                    size: CGSize(width: 6, height: 5), isBedroom: false)
        let back = HouseModel.Room(name: "Bedroom 1", center: CGPoint(x: 0, y: 2.5),
                                   size: CGSize(width: 6, height: 5), isBedroom: true)
        let openings = [
            HouseModel.Opening(kind: .window, position: CGPoint(x: 0, y: -5), outwardNormal: CGVector(dx: 0, dy: -1),
                               width: 1, sillHeight: 0.9, roomID: front.id, isOpen: true, openArea: 0.2,
                               isLabeled: true),
            HouseModel.Opening(kind: .door, position: CGPoint(x: 1, y: 5), outwardNormal: CGVector(dx: 0, dy: 1),
                               width: 0.9, sillHeight: 0, roomID: back.id, isLabeled: true),
            HouseModel.Opening(kind: .window, position: CGPoint(x: 3, y: 2.5), outwardNormal: CGVector(dx: 1, dy: 0),
                               width: 1, sillHeight: 0.9, roomID: back.id, isLabeled: true),
            HouseModel.Opening(kind: .archway, position: CGPoint(x: -3, y: -2.5), outwardNormal: CGVector(dx: -1, dy: 0),
                               width: 1, sillHeight: 0, roomID: front.id, isLabeled: true),
        ]
        return HouseModel(walls: walls, openings: openings, rooms: [front, back],
                          planNorthDeg: 0, northSource: .manual, attachedGarage: false,
                          wholeHomeInPlan: .yes, hasBasement: false)
    }

    /// The townhouse with its left wall shared (the right one has an outside window).
    private func leftShared() -> HouseModel {
        var h = townhouse()
        XCTAssertTrue(h.setWallShared(leftID, true))
        return h
    }

    // MARK: - Saved plans

    func testOldJSONWithoutIsSharedDecodesAsFalse() throws {
        // An old saved plan: the same JSON with every "isShared" key taken out.
        var h = townhouse()
        h.walls[3].isShared = true
        let data = try JSONEncoder().encode(h)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var walls = try XCTUnwrap(json["walls"] as? [[String: Any]])
        XCTAssertEqual(walls.filter { $0["isShared"] != nil }.count, walls.count, "new plans save the flag")
        for i in walls.indices { walls[i].removeValue(forKey: "isShared") }
        json["walls"] = walls
        let old = try JSONSerialization.data(withJSONObject: json)
        let back = try JSONDecoder().decode(HouseModel.self, from: old)
        XCTAssertEqual(back.walls.count, h.walls.count)
        XCTAssertFalse(back.walls.contains { $0.isShared })
        XCTAssertFalse(back.hasSharedWall)
        // and a new plan keeps it
        let again = try JSONDecoder().decode(HouseModel.self, from: data)
        XCTAssertTrue(again.walls[3].isShared)
        XCTAssertEqual(again, h)
    }

    func testOnlyAnOutsideWallCanBeShared() throws {
        let inside = HouseModel.Wall(start: .zero, end: CGPoint(x: 1, y: 0), isExterior: false, isShared: true)
        XCTAssertFalse(inside.isShared)
        var h = townhouse()
        let insideID = h.walls[4].id
        XCTAssertFalse(h.canShareWall(insideID))
        XCTAssertFalse(h.setWallShared(insideID, true))
        XCTAssertFalse(h.walls[4].isShared)
        // decoding can't make an inside wall shared either
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(h.walls[4])) as? [String: Any])
        json["isShared"] = true
        let w = try JSONDecoder().decode(HouseModel.Wall.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(w.isShared)
    }

    // MARK: - The CO model's inputs don't change

    func testFeaturesIdenticalWithAndWithoutSharedWall() {
        let plain = townhouse()
        var shared = plain
        shared.walls[3].isShared = true      // left
        XCTAssertTrue(shared.hasSharedWall)
        for spot in [CGPoint(x: 0, y: -12), CGPoint(x: 0, y: 14), CGPoint(x: 8, y: 0)] {
            for wind in [0.0, 90.0, 225.0] {
                let a = RoomFeatures.rows(house: plain, generatorPosition: spot, exhaustAngle: 1.0,
                                          windSpeed: 2.5, windFromDegrees: wind, outdoorTempC: 2,
                                          leakFactor: 1.0, indoorTempC: nil)
                let b = RoomFeatures.rows(house: shared, generatorPosition: spot, exhaustAngle: 1.0,
                                          windSpeed: 2.5, windFromDegrees: wind, outdoorTempC: 2,
                                          leakFactor: 1.0, indoorTempC: nil)
                XCTAssertEqual(a.count, plain.rooms.count)
                XCTAssertEqual(a.map { $0.map(\.bitPattern) }, b.map { $0.map(\.bitPattern) },
                               "features changed at \(spot), wind \(wind)")
            }
        }
        // and the outside wall pieces themselves
        for room in plain.rooms {
            let rect = RoomFeatures.modelRect(room)
            XCTAssertEqual(RoomFeatures.extWallPieces(rect: rect, walls: plain.walls),
                           RoomFeatures.extWallPieces(rect: rect, walls: shared.walls))
        }
    }

    // MARK: - Spots past a shared wall

    func testSpotBeyondSharedSideIsBlockedFrontAndBackAreNot() {
        let h = leftShared()
        XCTAssertEqual(SharedWalls.barriers(h).count, 1)
        XCTAssertTrue(SharedWalls.isBlocked(CGPoint(x: -10, y: 0), house: h))       // beside, neighbor's side
        XCTAssertTrue(SharedWalls.isBlocked(CGPoint(x: -3.5, y: -12), house: h))    // past the side's line
        XCTAssertFalse(SharedWalls.isBlocked(CGPoint(x: 0, y: -12), house: h))      // in front
        XCTAssertFalse(SharedWalls.isBlocked(CGPoint(x: -2.5, y: 14), house: h))    // behind
        XCTAssertFalse(SharedWalls.isBlocked(CGPoint(x: 10, y: 0), house: h))       // the other side
        XCTAssertFalse(SharedWalls.isBlocked(CGPoint(x: -3, y: -12), house: h))     // exactly on the line
        XCTAssertEqual(GreenGates.sharedWallSpotBlock(house: h, spot: CGPoint(x: -10, y: 0)),
                       GreenGates.sharedWallSpotReason)
        XCTAssertNil(GreenGates.sharedWallSpotBlock(house: h, spot: CGPoint(x: 0, y: -12)))
    }

    func testBothSidesSharedBlocksBothSides() {
        var h = townhouse()
        h.openings.remove(at: 2)                     // no window on the right wall
        XCTAssertTrue(h.setWallShared(leftID, true))
        XCTAssertTrue(h.setWallShared(rightID, true))
        XCTAssertTrue(SharedWalls.isBlocked(CGPoint(x: -9, y: 1), house: h))
        XCTAssertTrue(SharedWalls.isBlocked(CGPoint(x: 9, y: 1), house: h))
        XCTAssertFalse(SharedWalls.isBlocked(CGPoint(x: 0, y: -9), house: h))
        XCTAssertFalse(SharedWalls.isBlocked(CGPoint(x: 0, y: 9), house: h))
    }

    func testSharedWallOnNoOutlineSideUsesItsOwnLine() {
        // An L-shaped plan: the outline box reaches x = 6 (a wing at the back), the shared wall is
        // the front part's right wall at x = 3, which lies on no side of the box.
        var h = townhouse()
        h.walls.append(HouseModel.Wall(start: CGPoint(x: 3, y: 2), end: CGPoint(x: 6, y: 2)))
        h.walls.append(HouseModel.Wall(start: CGPoint(x: 6, y: 2), end: CGPoint(x: 6, y: 5)))
        h.walls.append(HouseModel.Wall(start: CGPoint(x: 6, y: 5), end: CGPoint(x: 3, y: 5)))
        let inset = HouseModel.Wall(start: CGPoint(x: 3, y: -5), end: CGPoint(x: 3, y: 2))
        h.walls[1] = HouseModel.Wall(id: rightID, start: inset.start, end: inset.end)
        h.openings.remove(at: 2)
        XCTAssertTrue(h.setWallShared(rightID, true))
        let b = SharedWalls.barriers(h)
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual(b.first?.outward.dx ?? 0, 1, accuracy: 1e-9)      // away from the box's middle
        XCTAssertTrue(SharedWalls.isBlocked(CGPoint(x: 4, y: -10), house: h))
        XCTAssertFalse(SharedWalls.isBlocked(CGPoint(x: 0, y: -10), house: h))
    }

    func testDetachedHouseBlocksNothing() {
        for h in [townhouse(), HouseModel.demo] {
            XCTAssertFalse(h.hasSharedWall)
            XCTAssertTrue(SharedWalls.barriers(h).isEmpty)
            for x in stride(from: -30.0, through: 30.0, by: 2.5) {
                for y in stride(from: -30.0, through: 30.0, by: 2.5) {
                    XCTAssertFalse(SharedWalls.isBlocked(CGPoint(x: x, y: y), house: h))
                    XCTAssertNil(GreenGates.sharedWallSpotBlock(house: h, spot: CGPoint(x: x, y: y)))
                }
            }
            // the starting spot is the old one: 25 ft off the bottom side
            let b = h.bounds
            XCTAssertEqual(SharedWalls.startingSpot(for: h), CGPoint(x: b.midX, y: b.maxY + 7.6))
        }
    }

    func testStartingSpotAvoidsSharedSide() {
        var h = townhouse()
        h.openings.remove(at: 1)                      // no door on the bottom wall
        XCTAssertTrue(h.setWallShared(bottomID, true))
        let start = SharedWalls.startingSpot(for: h)
        XCTAssertFalse(SharedWalls.isBlocked(start, house: h))
        XCTAssertEqual(start, CGPoint(x: 0, y: -5 - 7.6))
    }

    // MARK: - Openings and shared walls

    func testWallWithOutsideOpeningCannotBeShared() {
        var h = townhouse()
        XCTAssertFalse(h.canShareWall(rightID))       // the window there leads outside
        XCTAssertFalse(h.setWallShared(rightID, true))
        XCTAssertFalse(h.walls[1].isShared)
        XCTAssertTrue(h.canShareWall(leftID))         // only an archway (inside) on the left wall
        XCTAssertFalse(h.canShareWall(topID))
        XCTAssertFalse(h.canShareWall(bottomID))
        // switching it off always works
        XCTAssertTrue(h.setWallShared(leftID, true))
        XCTAssertTrue(h.setWallShared(leftID, false))
        XCTAssertFalse(h.walls[3].isShared)
    }

    func testOpeningSwitchedToLeadOutsideUnsharesItsWall() {
        var h = leftShared()
        XCTAssertFalse(h.unshareWallsUnderOutsideOpenings())   // nothing to do yet
        XCTAssertTrue(h.walls[3].isShared)
        // the archway on the shared wall is switched to a door that leads outside
        h.openings[3].leadsOutside = true
        h.openings[3].kind = .door
        XCTAssertTrue(h.unshareWallsUnderOutsideOpenings())
        XCTAssertFalse(h.walls[3].isShared)
        XCTAssertFalse(h.hasSharedWall)
    }

    func testOpeningMatchingUsesTheWallGeometry() {
        let h = townhouse()
        let right = h.walls[1], left = h.walls[3], top = h.walls[0]
        let rightWindow = h.openings[2]
        XCTAssertTrue(SharedWalls.opening(rightWindow, liesOn: right))
        XCTAssertFalse(SharedWalls.opening(rightWindow, liesOn: left))
        XCTAssertFalse(SharedWalls.opening(rightWindow, liesOn: top))
        // 0.25 m off the line still counts; 0.5 m does not
        var near = rightWindow
        near.position.x = 3.25
        XCTAssertTrue(SharedWalls.opening(near, liesOn: right))
        near.position.x = 3.5
        XCTAssertFalse(SharedWalls.opening(near, liesOn: right))
        // across the wall (not parallel) does not count
        var across = rightWindow
        across.outwardNormal = CGVector(dx: 0, dy: 1)
        XCTAssertFalse(SharedWalls.opening(across, liesOn: right))
        // on the wall's line but past its end does not count
        var past = rightWindow
        past.position.y = 9
        XCTAssertFalse(SharedWalls.opening(past, liesOn: right))
        XCTAssertEqual(h.outsideOpenings(on: right).map(\.id), [rightWindow.id])
        XCTAssertTrue(h.outsideOpenings(on: left).isEmpty)
    }

    // MARK: - GreenGates: never green past a shared wall

    private func prediction(_ overall: RiskLevel, zone: [ZoneCell]) -> Prediction {
        let level: RiskLevel = overall == .lower ? .lower : overall
        let rooms = [RoomResult(id: UUID(), name: "Bedroom 1", isBedroom: true, peakPPM: 0.05,
                                level: level, reason: "r")]
        return Prediction(rooms: rooms, overall: overall, headline: "original", nearestOpeningMeters: 12,
                          isPlaceholder: false, openingIntensity: [:], zone: zone, zoneHours: 2)
    }

    private let neighborCell = ZoneCell(center: CGPoint(x: -12, y: 0), level: .lower, worstPPM: 0.01)
    private let frontCell = ZoneCell(center: CGPoint(x: 0, y: -14), level: .lower, worstPPM: 0.05)
    private let redCell = ZoneCell(center: CGPoint(x: -4, y: 0), level: .higher, worstPPM: 20)

    func testGreenGatesCapsSpotPastSharedWallAtWarning() {
        let h = leftShared()
        let blockedSpot = CGPoint(x: -12, y: 0)
        let p = GreenGates.cappedForSharedWalls(prediction(.lower, zone: [neighborCell, frontCell, redCell]),
                                                house: h, spot: blockedSpot)
        XCTAssertEqual(p.overall, .cantTell)
        XCTAssertFalse(p.rooms.contains { $0.level == .lower })
        XCTAssertEqual(p.greenGateReason, GreenGates.sharedWallSpotReason)
        XCTAssertTrue(p.headline.contains(GreenGates.sharedWallSpotReason))
        XCTAssertTrue(p.headline.hasPrefix(SafetyRules.warningLead))
        XCTAssertEqual(p.rooms.first?.peakPPM, 0.05)
        XCTAssertEqual(p.zoneHours, 2)
        // the neighbor's square is not green; the front square still is; red stays red
        XCTAssertEqual(p.zone.map(\.level), [.cantTell, .lower, .higher])

        // a Warning there names this reason too
        let w = GreenGates.cappedForSharedWalls(prediction(.cantTell, zone: []), house: h, spot: blockedSpot)
        XCTAssertEqual(w.overall, .cantTell)
        XCTAssertTrue(w.headline.contains(GreenGates.sharedWallSpotReason))

        // red stays possible, with its own headline
        let r = GreenGates.cappedForSharedWalls(prediction(.higher, zone: [neighborCell]), house: h, spot: blockedSpot)
        XCTAssertEqual(r.overall, .higher)
        XCTAssertEqual(r.headline, "original")
        XCTAssertEqual(r.rooms.first?.level, .higher)
        XCTAssertEqual(r.zone.first?.level, .cantTell)

        // a spot in front keeps its green; only the neighbor's square changes
        let f = GreenGates.cappedForSharedWalls(prediction(.lower, zone: [neighborCell, frontCell]),
                                                house: h, spot: CGPoint(x: 0, y: -14))
        XCTAssertEqual(f.overall, .lower)
        XCTAssertEqual(f.headline, "original")
        XCTAssertNil(f.greenGateReason)
        XCTAssertEqual(f.zone.map(\.level), [.cantTell, .lower])
    }

    func testGreenGatesLeavesDetachedHouseAlone() {
        let h = townhouse()
        let p = GreenGates.cappedForSharedWalls(prediction(.lower, zone: [neighborCell, frontCell]),
                                                house: h, spot: CGPoint(x: -12, y: 0))
        XCTAssertEqual(p.overall, .lower)
        XCTAssertEqual(p.headline, "original")
        XCTAssertEqual(p.zone.map(\.level), [.lower, .lower])
        XCTAssertEqual(p.zone.map(\.id), [neighborCell.id, frontCell.id])
    }

    func testNewWordsNeverSaySafe() {
        let words = [GreenGates.sharedWallSpotReason, SharedWalls.neighborSideMessage,
                     GreenGates.headline(reason: GreenGates.sharedWallSpotReason, distanceToOutline: 3),
                     GreenGates.headline(reason: GreenGates.sharedWallSpotReason, distanceToOutline: 10)]
        for s in words { XCTAssertFalse(s.lowercased().contains("safe"), s) }
        XCTAssertTrue(GreenGates.allReasons.contains(GreenGates.sharedWallSpotReason))
    }

    // MARK: - The Results map (SpotHeat)

    func testSpotHeatNeverPicksABlockedSquare() throws {
        let h = leftShared()
        // A grid of green squares 1.5 m apart all round, at least 20 ft + 0.3 m out. The neighbor's
        // side gets the LEAST ppm, so it would win if it were allowed.
        var zone: [ZoneCell] = []
        for i in -16...16 {
            for j in -16...16 {
                let p = CGPoint(x: Double(i) * 1.5, y: Double(j) * 1.5)
                guard h.distanceToOutline(from: p) >= SafetyRules.greenMinMeters + 0.5 else { continue }
                let ppm = p.x < -3 ? 0.001 : 0.05 + Double(abs(i) + abs(j)) * 0.001
                zone.append(ZoneCell(center: p, level: .lower, worstPPM: ppm))
            }
        }
        XCTAssertTrue(zone.contains { SharedWalls.isBlocked($0.center, house: h) })
        let yard = YardExtent(top: 18, bottom: 18, left: 18, right: 18)
        let best = try XCTUnwrap(SpotHeat.bestSpot(zone, house: h, yard: yard))
        XCTAssertFalse(SharedWalls.isBlocked(best.point, house: h))

        // a tap on the neighbor's side never snaps to a square there
        let area = SpotHeat.yardRect(yard, house: h)
        if let q = SpotHeat.nearestSquare(to: CGPoint(x: -15, y: 0), zone: zone, yardRect: area, house: h) {
            XCTAssertFalse(SharedWalls.isBlocked(q, house: h))
        }

        // the drawn grid has no square (no colour) past the shared wall
        let grid = try XCTUnwrap(SpotHeat.makeGrid(zone, house: h))
        for j in 0..<grid.rows {
            for i in 0..<grid.cols {
                let c = CGPoint(x: grid.minX + CGFloat(i) * grid.step, y: grid.minY + CGFloat(j) * grid.step)
                if SharedWalls.isBlocked(c, house: h) { XCTAssertNil(grid.score(i, j), "\(c)") }
            }
        }

        // with no shared wall, the neighbor's side would have been picked: the check above matters
        let detached = try XCTUnwrap(SpotHeat.bestSpot(zone, house: townhouse(), yard: yard))
        XCTAssertLessThan(detached.point.x, -3)
    }

    // MARK: - The core answer path: PredictionWorkflow.finalAnswer and hourlyAnswer

    private let blockedSpot = CGPoint(x: -12, y: 0)
    private let frontSpot = CGPoint(x: 0, y: -14)

    func testFinalAnswerCapsSpotPastSharedWall() {
        let h = leftShared()
        let d = h.distanceToOutline(from: blockedSpot)
        let p = PredictionWorkflow.finalAnswer(prediction(.lower, zone: [neighborCell, frontCell, redCell]),
                                               usingDemoHouse: false, lowerAllowed: true,
                                               distanceToOutline: d, forecastHourCount: 8,
                                               house: h, spot: blockedSpot)
        XCTAssertEqual(p.overall, .cantTell)
        XCTAssertEqual(p.greenGateReason, GreenGates.sharedWallSpotReason)
        XCTAssertTrue(p.headline.contains(GreenGates.sharedWallSpotReason))
        XCTAssertFalse(p.headline.contains(GreenGates.sharedWallNote))     // its reason already says it
        XCTAssertFalse(p.rooms.contains { $0.level == .lower })
        XCTAssertEqual(p.zone.map(\.level), [.cantTell, .lower, .higher])

        // red stays red, headline untouched, no note
        let red = PredictionWorkflow.finalAnswer(prediction(.higher, zone: [neighborCell]),
                                                 usingDemoHouse: false, lowerAllowed: true,
                                                 distanceToOutline: d, forecastHourCount: 8,
                                                 house: h, spot: blockedSpot)
        XCTAssertEqual(red.overall, .higher)
        XCTAssertEqual(red.headline, "original")
        XCTAssertEqual(red.zone.first?.level, .cantTell)

        // a spot in front stays green, with the short note after its headline
        let front = PredictionWorkflow.finalAnswer(prediction(.lower, zone: [neighborCell, frontCell]),
                                                   usingDemoHouse: false, lowerAllowed: true,
                                                   distanceToOutline: 9, forecastHourCount: 8,
                                                   house: h, spot: frontSpot)
        XCTAssertEqual(front.overall, .lower)
        XCTAssertNil(front.greenGateReason)
        XCTAssertEqual(front.headline, SafetyRules.lowerHeadlineFor(forecastHours: 8) + " " + GreenGates.sharedWallNote)
        XCTAssertEqual(front.zone.map(\.level), [.cantTell, .lower])
    }

    /// finalAnswer with the house is exactly the old AppState sequence (finalAnswer, then
    /// cappedForSharedWalls when the house has a shared wall), plus the note; without a house, or for
    /// a detached house, it is finalAnswer as before.
    func testFinalAnswerMatchesOldAppStateSequence() {
        let shared = leftShared()
        let detached = townhouse()
        for level in [RiskLevel.lower, .cantTell, .higher] {
            for demo in [false, true] {
                for allowed in [false, true] {
                    for spot in [blockedSpot, frontSpot] {
                        let raw = prediction(level, zone: [neighborCell, frontCell, redCell])
                        let d = shared.distanceToOutline(from: spot)
                        let old = PredictionWorkflow.finalAnswer(raw, usingDemoHouse: demo, lowerAllowed: allowed,
                                                                 distanceToOutline: d, forecastHourCount: 5,
                                                                 house: nil, spot: nil)
                        let expected = GreenGates.withSharedWallNote(
                            GreenGates.cappedForSharedWalls(old, house: shared, spot: spot), house: shared)
                        let now = PredictionWorkflow.finalAnswer(raw, usingDemoHouse: demo, lowerAllowed: allowed,
                                                                 distanceToOutline: d, forecastHourCount: 5,
                                                                 house: shared, spot: spot)
                        let tag = "\(level) demo \(demo) allowed \(allowed) \(spot)"
                        assertSame(now, expected, tag)
                        if level == .higher { XCTAssertEqual(now.overall, .higher, tag) }
                        if spot == blockedSpot { XCTAssertNotEqual(now.overall, .lower, tag) }
                        // detached: nothing changes
                        let plain = PredictionWorkflow.finalAnswer(raw, usingDemoHouse: demo, lowerAllowed: allowed,
                                                                   distanceToOutline: d, forecastHourCount: 5,
                                                                   house: detached, spot: spot)
                        assertSame(plain, old, tag)
                    }
                }
            }
        }
    }

    func testHourlyAnswerCapsDemoHouseAndSharedWalls() {
        let shared = leftShared()
        // demo house: Lower becomes Warning with the demo headline (front spot), as AppState did
        let demo = PredictionWorkflow.hourlyAnswer(prediction(.lower, zone: []), usingDemoHouse: true,
                                                   house: townhouse(), spot: frontSpot)
        XCTAssertEqual(demo.overall, .cantTell)
        XCTAssertEqual(demo.headline, SafetyRules.demoHouseHeadline(
            distanceToOutline: townhouse().distanceToOutline(from: frontSpot)))
        // past a shared wall: never green, the shared-wall reason named
        let blocked = PredictionWorkflow.hourlyAnswer(prediction(.lower, zone: []), usingDemoHouse: false,
                                                      house: shared, spot: blockedSpot)
        XCTAssertEqual(blocked.overall, .cantTell)
        XCTAssertEqual(blocked.greenGateReason, GreenGates.sharedWallSpotReason)
        // red stays red
        let red = PredictionWorkflow.hourlyAnswer(prediction(.higher, zone: []), usingDemoHouse: true,
                                                  house: shared, spot: blockedSpot)
        XCTAssertEqual(red.overall, .higher)
        XCTAssertEqual(red.headline, "original")
        // detached, not the demo house: unchanged
        let plain = PredictionWorkflow.hourlyAnswer(prediction(.lower, zone: [frontCell]), usingDemoHouse: false,
                                                    house: townhouse(), spot: blockedSpot)
        assertSame(plain, prediction(.lower, zone: [frontCell]), "detached")
    }

    func testSharedWallNote() {
        let shared = leftShared()
        let warning = prediction(.cantTell, zone: [])
        let noted = GreenGates.withSharedWallNote(warning, house: shared)
        XCTAssertEqual(noted.headline, "original " + GreenGates.sharedWallNote)
        XCTAssertEqual(noted.overall, .cantTell)
        // once only
        XCTAssertEqual(GreenGates.withSharedWallNote(noted, house: shared).headline, noted.headline)
        // not for a detached house, a red answer, or one that didn't run
        XCTAssertEqual(GreenGates.withSharedWallNote(warning, house: townhouse()).headline, "original")
        XCTAssertEqual(GreenGates.withSharedWallNote(prediction(.higher, zone: []), house: shared).headline, "original")
        let failed = Prediction(rooms: [], overall: .cantTell, headline: "x", nearestOpeningMeters: 1,
                                isPlaceholder: false, openingIntensity: [:], zone: [], didNotRun: true)
        XCTAssertEqual(GreenGates.withSharedWallNote(failed, house: shared).headline, "x")
        XCTAssertFalse(GreenGates.sharedWallNote.lowercased().contains("safe"))
    }

    private func assertSame(_ a: Prediction, _ b: Prediction, _ tag: String,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.overall, b.overall, tag, file: file, line: line)
        XCTAssertEqual(a.headline, b.headline, tag, file: file, line: line)
        XCTAssertEqual(a.greenGateReason, b.greenGateReason, tag, file: file, line: line)
        XCTAssertEqual(a.didNotRun, b.didNotRun, tag, file: file, line: line)
        XCTAssertEqual(a.zoneHours, b.zoneHours, tag, file: file, line: line)
        XCTAssertEqual(a.rooms.map(\.level), b.rooms.map(\.level), tag, file: file, line: line)
        XCTAssertEqual(a.rooms.map(\.peakPPM), b.rooms.map(\.peakPPM), tag, file: file, line: line)
        XCTAssertEqual(a.zone.map(\.level), b.zone.map(\.level), tag, file: file, line: line)
    }

    // MARK: - The 3D drag (SharedWalls.dragSpot)

    func testDragStopsAtTheSharedWallLine() {
        let h = leftShared()
        let barriers = SharedWalls.barriers(h)
        XCTAssertFalse(barriers.isEmpty)
        let current = CGPoint(x: 0, y: -12)
        let identity: (CGPoint) -> CGPoint = { $0 }
        // an allowed spot: as it is
        XCTAssertEqual(SharedWalls.dragSpot(CGPoint(x: 2, y: -12), current: current, barriers: barriers,
                                            settle: identity), CGPoint(x: 2, y: -12))
        // past the line in the yard in front: slides along the line (x just right of -3, same y)
        let slid = SharedWalls.dragSpot(CGPoint(x: -9, y: -12), current: current, barriers: barriers, settle: identity)
        XCTAssertFalse(SharedWalls.isBlocked(slid, barriers: barriers))
        XCTAssertEqual(Double(slid.y), -12, accuracy: 1e-9)
        XCTAssertEqual(Double(slid.x), -3, accuracy: 0.01)
        // past the line beside the house: the line is inside the 40 cm keep-out, which pushes it back
        // out past the line, so it stays at the last allowed spot
        let keepOut = h.bounds.insetBy(dx: -0.4, dy: -0.4)
        let pushLeft: (CGPoint) -> CGPoint = { p in
            keepOut.contains(p) ? CGPoint(x: keepOut.minX - 0.05, y: p.y) : p
        }
        XCTAssertEqual(SharedWalls.dragSpot(CGPoint(x: -9, y: 0), current: current, barriers: barriers,
                                            settle: pushLeft), current)
        // a detached house: exactly settle(candidate), as before
        XCTAssertEqual(SharedWalls.dragSpot(CGPoint(x: -9, y: 0), current: current, barriers: [],
                                            settle: identity), CGPoint(x: -9, y: 0))
    }

    func testPulledBackAtACorner() {
        // two lines by hand: left (x = -3) and top (y = -5)
        let b = [SharedWalls.Barrier(point: CGPoint(x: -3, y: 0), outward: CGVector(dx: -1, dy: 0)),
                 SharedWalls.Barrier(point: CGPoint(x: 0, y: -5), outward: CGVector(dx: 0, dy: -1))]
        let p = SharedWalls.pulledBack(CGPoint(x: -10, y: -10), barriers: b)
        XCTAssertFalse(SharedWalls.isBlocked(p, barriers: b))
        XCTAssertEqual(Double(p.x), -3, accuracy: 0.01)
        XCTAssertEqual(Double(p.y), -5, accuracy: 0.01)
        XCTAssertEqual(SharedWalls.pulledBack(CGPoint(x: 1, y: 1), barriers: b), CGPoint(x: 1, y: 1))
    }

    // MARK: - VoiceOver names for the walls (Rooms & openings)

    func testWallNamesForVoiceOver() {
        var h = leftShared()
        let listed = SharedWalls.listedWalls(h)
        XCTAssertEqual(Set(listed.map(\.id)), [topID, rightID, bottomID, leftID])   // not the inside wall
        let left = h.walls.first { $0.id == leftID }!
        let right = h.walls.first { $0.id == rightID }!
        let top = h.walls.first { $0.id == topID }!
        // north set, plan top = north
        XCTAssertEqual(SharedWalls.spokenName(of: left, in: h), "West wall, 10 meters, shared with a neighbor")
        XCTAssertEqual(SharedWalls.spokenName(of: right, in: h), "East wall, 10 meters")
        XCTAssertEqual(SharedWalls.spokenName(of: top, in: h), "North wall, 6 meters")
        // north not set: the side of the plan, never a compass word
        h.planNorthDeg = nil
        h.northSource = .unknown
        XCTAssertFalse(h.isNorthKnown)
        XCTAssertEqual(SharedWalls.spokenName(of: left, in: h), "Left wall of the plan, 10 meters, shared with a neighbor")
        XCTAssertEqual(SharedWalls.spokenName(of: top, in: h), "Top wall of the plan, 6 meters")
        for w in listed { XCTAssertFalse(SharedWalls.spokenName(of: w, in: h).lowercased().contains("safe")) }
    }

    /// Outside walls on the same side with the same length get their place along the side, so
    /// VoiceOver never reads two walls the same: top side in 2 pieces, bottom in 3, left in 4.
    func testSameSideSameLengthWallNamesAreUnique() {
        func wall(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat) -> HouseModel.Wall {
            HouseModel.Wall(start: CGPoint(x: ax, y: ay), end: CGPoint(x: bx, y: by))
        }
        let walls = [
            wall(-3, -5, 0, -5), wall(0, -5, 3, -5),                          // top: 3 m, 3 m
            wall(3, -5, 3, 5),                                                // right: 10 m
            wall(3, 5, 1, 5), wall(1, 5, -1, 5), wall(-1, 5, -3, 5),          // bottom: 2 m x 3
            wall(-3, 5, -3, 2.5), wall(-3, 2.5, -3, 0), wall(-3, 0, -3, -2.5), wall(-3, -2.5, -3, -5),  // left: 2.5 m x 4
        ]
        let room = HouseModel.Room(name: "Living room", center: .zero, size: CGSize(width: 6, height: 10),
                                   isBedroom: false)
        var h = HouseModel(walls: walls, openings: [], rooms: [room],
                           planNorthDeg: 0, northSource: .manual, attachedGarage: false,
                           wholeHomeInPlan: .yes, hasBasement: false)
        func names() -> [String] { h.walls.map { SharedWalls.spokenName(of: $0, in: h) } }

        // north set, plan top = north
        XCTAssertEqual(names(), [
            "North wall, west end, 3 meters", "North wall, east end, 3 meters",
            "East wall, 10 meters",
            "South wall, east end, 2 meters", "South wall, middle, 2 meters", "South wall, west end, 2 meters",
            "West wall, south end, 3 meters", "West wall, second from the south, 3 meters",
            "West wall, third from the south, 3 meters", "West wall, north end, 3 meters",
        ])
        XCTAssertEqual(Set(names()).count, h.walls.count, "every name is different")
        // the order the walls are drawn in doesn't change a wall's name
        let shuffled = HouseModel(walls: h.walls.reversed(), openings: [], rooms: [room],
                                  planNorthDeg: 0, northSource: .manual, attachedGarage: false,
                                  wholeHomeInPlan: .yes, hasBasement: false)
        for w in h.walls {
            XCTAssertEqual(SharedWalls.spokenName(of: w, in: shuffled), SharedWalls.spokenName(of: w, in: h))
        }

        // shared: only ", shared with a neighbor" is added; the place word stays
        XCTAssertTrue(h.setWallShared(h.walls[0].id, true))
        XCTAssertEqual(SharedWalls.spokenName(of: h.walls[0], in: h),
                       "North wall, west end, 3 meters, shared with a neighbor")
        XCTAssertEqual(SharedWalls.spokenName(of: h.walls[1], in: h), "North wall, east end, 3 meters")

        // north not set: the side of the plan, never a compass word
        h.planNorthDeg = nil
        h.northSource = .unknown
        XCTAssertFalse(h.isNorthKnown)
        XCTAssertEqual(SharedWalls.spokenName(of: h.walls[0], in: h),
                       "Top wall of the plan, left end, 3 meters, shared with a neighbor")
        XCTAssertEqual(SharedWalls.spokenName(of: h.walls[1], in: h), "Top wall of the plan, right end, 3 meters")
        XCTAssertEqual(SharedWalls.spokenName(of: h.walls[7], in: h),
                       "Left wall of the plan, second from the bottom, 3 meters")
        XCTAssertEqual(Set(names()).count, h.walls.count, "every name is different")
        for n in names() {
            XCTAssertFalse(n.lowercased().contains("safe"))
            XCTAssertFalse(["north", "south", "east", "west"].contains { n.lowercased().contains($0) })
        }
    }

    /// A spot that isn't a real point can't be shown to be on the user's side: with a shared wall
    /// it counts as blocked (never green); a detached house is unchanged.
    func testNonFiniteSpotIsBlockedOnlyWithASharedWall() {
        let shared = leftShared()
        for bad in [CGPoint(x: CGFloat.nan, y: 0), CGPoint(x: 0, y: CGFloat.infinity)] {
            XCTAssertTrue(SharedWalls.isBlocked(bad, house: shared))
            XCTAssertFalse(SharedWalls.isBlocked(bad, house: townhouse()))
            let p = PredictionWorkflow.sharedWallCaps(prediction(.lower, zone: [frontCell]), house: shared, spot: bad)
            XCTAssertNotEqual(p.overall, .lower)
        }
        XCTAssertFalse(SharedWalls.isBlocked(frontSpot, house: shared))
    }

    // MARK: - unshareWallsUnderOutsideOpenings (@discardableResult)

    func testUnshareCanBeCalledWithoutUsingItsResult() {
        var h = leftShared()
        h.unshareWallsUnderOutsideOpenings()            // no unused-result warning
        XCTAssertTrue(h.walls.first { $0.id == leftID }!.isShared)
        // an outside window put on the shared wall: it stops being shared
        h.openings.append(HouseModel.Opening(kind: .window, position: CGPoint(x: -3, y: 2.5),
                                             outwardNormal: CGVector(dx: -1, dy: 0), width: 1, sillHeight: 0.9,
                                             roomID: h.rooms[1].id, isLabeled: true))
        h.unshareWallsUnderOutsideOpenings()
        XCTAssertFalse(h.hasSharedWall)
    }

    // MARK: - The Place screen's weather line (iOS only: it lives in PlaceGeneratorView.swift)

    #if canImport(UIKit)
    func testPlaceWeatherLineWithoutNorthNamesNoDirection() {
        let w = Weather(windSpeed: 1.9, windFromDegrees: 202.5, outdoorTempC: 2)
        let known = PlaceWeatherCaption.line(label: "TONIGHT", weather: w, northKnown: true)
        XCTAssertEqual(known.text, "TONIGHT · WIND 1.9 M/S FROM SSW · 2°C")
        let unknown = PlaceWeatherCaption.line(label: "TONIGHT", weather: w, northKnown: false)
        XCTAssertEqual(unknown.text, "TONIGHT · WIND 1.9 M/S · WORST OF 8 WIND DIRECTIONS · NORTH NOT SET · 2°C")
        XCTAssertFalse(unknown.text.contains("SSW"))
        XCTAssertFalse(unknown.spoken.contains("SSW"))
        XCTAssertTrue(unknown.text.contains(Prediction.SweptWind(fromDegrees: 0, directionCount: 8,
                                                                 cause: .northUnknown).sceneTag))
        var missing = w
        missing.windDirectionMissing = true
        XCTAssertEqual(PlaceWeatherCaption.line(label: "TONIGHT", weather: missing, northKnown: true).text,
                       "TONIGHT · WIND 1.9 M/S NO DIRECTION · 2°C")
    }
    #endif
}

