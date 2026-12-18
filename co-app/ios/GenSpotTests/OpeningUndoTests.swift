import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// OpeningUndoTests.swift
// The openings plan (Views/OpeningLabelView.swift): OpeningEdits. A switch or a remove can lower
// the predicted CO, so each one must be undoable back to the exact plan it changed, including a
// wall the switch stopped sharing with a neighbor; and a tap must only switch an opening it is
// clearly on. Pure values only: nothing here reads or writes the app's saved files or settings.
final class OpeningUndoTests: XCTestCase {

    // MARK: - A small townhouse: 6 m wide (x -3...3), 10 m deep (y -5...5), plan y down

    private let leftID = UUID()
    private let windowID = UUID()
    private let doorID = UUID()
    private let archID = UUID()

    /// Front window (open, checked), back door (not checked), and an unchecked archway on the
    /// left wall that does not lead outside. The left wall is shared with a neighbor.
    private func townhouse() -> HouseModel {
        let walls = [
            HouseModel.Wall(start: CGPoint(x: -3, y: -5), end: CGPoint(x: 3, y: -5)),
            HouseModel.Wall(start: CGPoint(x: 3, y: -5), end: CGPoint(x: 3, y: 5)),
            HouseModel.Wall(start: CGPoint(x: 3, y: 5), end: CGPoint(x: -3, y: 5)),
            HouseModel.Wall(id: leftID, start: CGPoint(x: -3, y: 5), end: CGPoint(x: -3, y: -5)),
        ]
        let room = HouseModel.Room(name: "Living room", center: CGPoint(x: 0, y: 0),
                                   size: CGSize(width: 6, height: 10), isBedroom: false)
        let openings = [
            HouseModel.Opening(id: windowID, kind: .window, position: CGPoint(x: 0, y: -5),
                               outwardNormal: CGVector(dx: 0, dy: -1), width: 1, sillHeight: 0.9,
                               roomID: room.id, isOpen: true, openArea: 0.2, isLabeled: true),
            HouseModel.Opening(id: doorID, kind: .door, position: CGPoint(x: 1, y: 5),
                               outwardNormal: CGVector(dx: 0, dy: 1), width: 0.9, sillHeight: 0,
                               roomID: room.id, isLabeled: false),
            HouseModel.Opening(id: archID, kind: .archway, position: CGPoint(x: -3, y: -2.5),
                               outwardNormal: CGVector(dx: -1, dy: 0), width: 1, sillHeight: 0,
                               roomID: room.id, isLabeled: false),
        ]
        var h = HouseModel(walls: walls, openings: openings, rooms: [room],
                           planNorthDeg: 0, northSource: .manual, attachedGarage: false,
                           wholeHomeInPlan: .yes, hasBasement: false)
        XCTAssertTrue(h.setWallShared(leftID, true), "test setup: the left wall can be shared")
        return h
    }

    private func wall(_ id: UUID, in h: HouseModel) -> HouseModel.Wall? {
        h.walls.first { $0.id == id }
    }

    private func opening(_ id: UUID, in h: HouseModel) -> HouseModel.Opening? {
        h.openings.first { $0.id == id }
    }

    // MARK: - Switch, then undo

    func testUndoOfOutsideToInsideRestoresExactPlan() throws {
        let original = townhouse()
        var h = original
        let step = try XCTUnwrap(OpeningEdits.flip(windowID, in: &h))
        let w = try XCTUnwrap(opening(windowID, in: h))
        XCTAssertFalse(w.leadsOutside)
        XCTAssertTrue(w.isLabeled)
        XCTAssertFalse(w.isOpen, "an inside opening is not an open window for the model")
        XCTAssertEqual(w.openArea, 0)
        XCTAssertFalse(step.wasRemoved)
        XCTAssertTrue(step.unsharedWallIDs.isEmpty)

        OpeningEdits.undo(step, in: &h)
        XCTAssertEqual(h, original, "window back outside, open, with its open area")
    }

    func testUndoRestoresUncheckedStatusAndKind() throws {
        let original = townhouse()
        var h = original
        let step = try XCTUnwrap(OpeningEdits.flip(doorID, in: &h))
        XCTAssertEqual(opening(doorID, in: h)?.kind, .hallway)
        XCTAssertEqual(opening(doorID, in: h)?.isLabeled, true)
        OpeningEdits.undo(step, in: &h)
        XCTAssertEqual(opening(doorID, in: h)?.kind, .door)
        XCTAssertEqual(opening(doorID, in: h)?.isLabeled, false, "back to needs checking")
        XCTAssertEqual(h, original)
    }

    func testInsideToOutsideUnsharesWallAndUndoSharesItAgain() throws {
        let original = townhouse()
        XCTAssertEqual(wall(leftID, in: original)?.isShared, true)
        var h = original
        let step = try XCTUnwrap(OpeningEdits.flip(archID, in: &h))
        let a = try XCTUnwrap(opening(archID, in: h))
        XCTAssertTrue(a.leadsOutside)
        XCTAssertEqual(a.kind, .door, "an archway that leads outside is sized as a doorway")
        XCTAssertEqual(wall(leftID, in: h)?.isShared, false,
                       "an outside opening can't sit on a shared wall")
        XCTAssertEqual(step.unsharedWallIDs, [leftID])

        OpeningEdits.undo(step, in: &h)
        XCTAssertEqual(wall(leftID, in: h)?.isShared, true, "undo shares the wall again")
        XCTAssertEqual(opening(archID, in: h)?.kind, .archway)
        XCTAssertEqual(opening(archID, in: h)?.leadsOutside, false)
        XCTAssertEqual(opening(archID, in: h)?.isLabeled, false)
        XCTAssertEqual(h, original)
    }

    func testFlipMissingOpeningDoesNothing() {
        var h = townhouse()
        let before = h
        XCTAssertNil(OpeningEdits.flip(UUID(), in: &h))
        XCTAssertNil(OpeningEdits.remove(UUID(), in: &h))
        XCTAssertEqual(h, before)
    }

    // MARK: - Remove, then undo

    func testUndoOfRemovePutsOpeningBackInItsPlace() throws {
        let original = townhouse()
        var h = original
        let step = try XCTUnwrap(OpeningEdits.remove(doorID, in: &h))
        XCTAssertTrue(step.wasRemoved)
        XCTAssertEqual(step.index, 1)
        XCTAssertNil(opening(doorID, in: h))
        XCTAssertEqual(h.openings.count, 2)
        XCTAssertEqual(h.outsideOpenings.count, 1, "removing an outside opening leaves fewer ways in")

        OpeningEdits.undo(step, in: &h)
        XCTAssertEqual(h.openings.map(\.id), [windowID, doorID, archID])
        XCTAssertEqual(h, original)
    }

    func testUndoOfRemoveKeepsLaterUnrelatedChanges() throws {
        var h = townhouse()
        let window = try XCTUnwrap(opening(windowID, in: h))
        let step = try XCTUnwrap(OpeningEdits.remove(windowID, in: &h))
        h.hasBasement = true                       // a home question answered after the remove
        h.openings.removeLast()                    // and the last opening gone too
        OpeningEdits.undo(step, in: &h)
        XCTAssertEqual(h.hasBasement, true)
        XCTAssertEqual(h.openings.map(\.id), [windowID, doorID], "index clamped to the list")
        XCTAssertEqual(opening(windowID, in: h), window)
    }

    func testUndoNeverLeavesOutsideOpeningOnSharedWall() throws {
        // Switch the archway outside (wall unshared), then the user adds another outside opening
        // on that wall some other way before undoing: undo must not share the wall under it.
        var h = townhouse()
        let step = try XCTUnwrap(OpeningEdits.flip(archID, in: &h))
        h.openings.append(HouseModel.Opening(kind: .window, position: CGPoint(x: -3, y: 2.5),
                                             outwardNormal: CGVector(dx: -1, dy: 0),
                                             width: 1, sillHeight: 0.9))
        OpeningEdits.undo(step, in: &h)
        XCTAssertEqual(opening(archID, in: h)?.leadsOutside, false)
        XCTAssertEqual(wall(leftID, in: h)?.isShared, false, "the cautious way")
    }

    // MARK: - Which opening a tap means

    func testTapPicksOnlyAClearNearestWithinReach() {
        let a = UUID(), b = UUID()
        XCTAssertEqual(OpeningEdits.pick([(id: a, distance: 3), (id: b, distance: 40)]), a)
        XCTAssertEqual(OpeningEdits.pick([(id: a, distance: 21)]), a)
        XCTAssertNil(OpeningEdits.pick([(id: a, distance: 22)]), "22 pt and beyond is bare plan")
        XCTAssertNil(OpeningEdits.pick([(id: a, distance: 25), (id: b, distance: 40)]),
                     "the old 30 pt reach no longer switches anything")
        XCTAssertNil(OpeningEdits.pick([(id: a, distance: 6), (id: b, distance: 12)]),
                     "a toss-up between two switches neither")
        XCTAssertEqual(OpeningEdits.pick([(id: b, distance: 18), (id: a, distance: 4)]), a)
        XCTAssertNil(OpeningEdits.pick([(id: a, distance: 5), (id: b, distance: 5)]))
        XCTAssertNil(OpeningEdits.pick([]))
        XCTAssertNil(OpeningEdits.pick([(id: a, distance: .nan), (id: b, distance: .infinity)]))
        XCTAssertEqual(OpeningEdits.pick([(id: a, distance: .nan), (id: b, distance: 2)]), b)
    }

    func testTapNumbers() {
        XCTAssertEqual(OpeningEdits.tapReach, 22, "half of the 44 pt smallest tap target")
        XCTAssertLessThan(OpeningEdits.tapClearWin, OpeningEdits.tapReach)
    }
}

