import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// ShownAnswerTests.swift
//
// F1-F: the flat plan (HousePlanView), the 3D scene (the airflow inputs in HouseScene3D, Airflow3DView's
// VoiceOver sentence) and the AR green discs (in the AR placement view) now read
// AppState.shownPrediction, the same capped answer Results shows. These tests pin the pure rule
// behind it, AppState.shown(_:lowerAllowed:distanceToOutline:): when Lower risk can't be shown, no
// Lower risk is left anywhere a picture reads a level (the spot, each room, each yard square), and
// nothing is ever made greener or less cautious. Pure: no AppState instance, no user data.

final class ShownAnswerTests: XCTestCase {

    // MARK: helpers

    private let roomIDs = (0..<3).map { _ in UUID() }
    private let openingID = UUID()

    private func answer(_ overall: RiskLevel, rooms: [RiskLevel], zone: [RiskLevel]) -> Prediction {
        Prediction(rooms: rooms.enumerated().map { i, level in
                       RoomResult(id: roomIDs[i], name: "Room \(i)", isBedroom: i == 0,
                                  peakPPM: Double(i) + 0.5, level: level, reason: "r\(i)")
                   },
                   overall: overall, headline: "original",
                   nearestOpeningMeters: 8, isPlaceholder: false,
                   openingIntensity: [openingID: 0.4],
                   zone: zone.enumerated().map { i, level in
                       ZoneCell(center: CGPoint(x: Double(i), y: 12), level: level, worstPPM: Double(i))
                   })
    }

    private func assertNoLower(_ p: Prediction?, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let p = p else { return XCTFail("\(what): no answer", file: file, line: line) }
        XCTAssertNotEqual(p.overall, .lower, "\(what): spot", file: file, line: line)
        XCTAssertFalse(p.rooms.contains { $0.level == .lower }, "\(what): a room", file: file, line: line)
        XCTAssertFalse(p.zone.contains { $0.level == .lower }, "\(what): a yard square", file: file, line: line)
    }

    /// Answers that are green in exactly one place each, and one green everywhere.
    private var greenSomewhere: [(String, Prediction)] {
        [("green spot only", answer(.lower, rooms: [.cantTell, .higher], zone: [.cantTell, .higher])),
         ("green room only", answer(.cantTell, rooms: [.lower, .higher], zone: [.cantTell])),
         ("green square only", answer(.cantTell, rooms: [.cantTell], zone: [.higher, .lower])),
         ("green everywhere", answer(.lower, rooms: [.lower, .lower, .lower], zone: [.lower, .lower]))]
    }

    // MARK: Lower risk can't be shown

    func testNoLowerRiskLeftWhenLowerRiskCantBeShown() {
        for (what, p) in greenSomewhere {
            for d in [2.0, 8.0, Double.nan] {
                assertNoLower(AppState.shown(p, lowerAllowed: false, distanceToOutline: d), "\(what) at \(d) m")
            }
        }
    }

    func testCappedGreenBecomesWarningNotHighRisk() {
        let p = answer(.lower, rooms: [.lower, .cantTell], zone: [.lower, .cantTell])
        let s = AppState.shown(p, lowerAllowed: false, distanceToOutline: 8)
        XCTAssertEqual(s?.overall, .cantTell)
        XCTAssertEqual(s?.rooms.map(\.level), [.cantTell, .cantTell])
        XCTAssertEqual(s?.zone.map(\.level), [.cantTell, .cantTell])
    }

    func testHighRiskIsNeverChanged() {
        for (what, p) in greenSomewhere {
            let s = AppState.shown(p, lowerAllowed: false, distanceToOutline: 8)
            if p.overall == .higher { XCTAssertEqual(s?.overall, .higher, what) }
            for (before, after) in zip(p.rooms, s?.rooms ?? []) where before.level == .higher {
                XCTAssertEqual(after.level, .higher, "\(what): red room stays red")
            }
            for (before, after) in zip(p.zone, s?.zone ?? []) where before.level == .higher {
                XCTAssertEqual(after.level, .higher, "\(what): red square stays red")
            }
        }
        let red = answer(.higher, rooms: [.higher, .higher], zone: [.higher])
        let s = AppState.shown(red, lowerAllowed: false, distanceToOutline: 2)
        XCTAssertEqual(s?.overall, .higher)
        XCTAssertEqual(s?.headline, "original")
        XCTAssertEqual(s?.rooms.map(\.level), [.higher, .higher])
        XCTAssertEqual(s?.zone.map(\.level), [.higher])
    }

    /// What the pictures read besides the level (room id and ppm, square centre, opening glow,
    /// room count) is the same before and after the cap, so only colours can change.
    func testCapKeepsEverythingThePicturesReadExceptTheLevel() {
        let p = answer(.lower, rooms: [.lower, .higher, .cantTell], zone: [.lower, .higher])
        guard let s = AppState.shown(p, lowerAllowed: false, distanceToOutline: 8) else { return XCTFail() }
        XCTAssertEqual(s.rooms.map(\.id), p.rooms.map(\.id))
        XCTAssertEqual(s.rooms.map(\.peakPPM), p.rooms.map(\.peakPPM))
        XCTAssertEqual(s.rooms.map(\.name), p.rooms.map(\.name))
        XCTAssertEqual(s.zone.map(\.center), p.zone.map(\.center))
        XCTAssertEqual(s.zone.map(\.worstPPM), p.zone.map(\.worstPPM))
        XCTAssertEqual(s.openingIntensity, p.openingIntensity)
    }

    // MARK: Lower risk can be shown

    func testAnswerUnchangedWhenLowerRiskAllowed() {
        for (what, p) in greenSomewhere {
            for d in [2.0, 8.0] {
                let s = AppState.shown(p, lowerAllowed: true, distanceToOutline: d)
                XCTAssertEqual(s?.overall, p.overall, what)
                XCTAssertEqual(s?.headline, p.headline, what)
                XCTAssertEqual(s?.rooms.map(\.level), p.rooms.map(\.level), what)
                XCTAssertEqual(s?.rooms.map(\.peakPPM), p.rooms.map(\.peakPPM), what)
                XCTAssertEqual(s?.zone.map(\.level), p.zone.map(\.level), what)
                XCTAssertEqual(s?.zone.map(\.id), p.zone.map(\.id), "\(what): the very same squares")
            }
        }
    }

    func testNoAnswerStaysNoAnswer() {
        XCTAssertNil(AppState.shown(nil, lowerAllowed: false, distanceToOutline: 8))
        XCTAssertNil(AppState.shown(nil, lowerAllowed: true, distanceToOutline: 8))
    }
}
