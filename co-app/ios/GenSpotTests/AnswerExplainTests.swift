import XCTest
import CoreGraphics
@testable import GenSpot

/// AnswerExplain: the "Based on:" input facts behind a room's answer and the spot's worst room.
/// All on the demo house (15 x 9.8 m, north at the top of the plan), with the generator 4.1 m
/// (13 ft) south of the Family room's window. Pure: no user data is read or written.
final class AnswerExplainTests: XCTestCase {

    private let demo = HouseModel.demo
    /// 4.1 m straight south of the Family room window at (3, 4.9) and of the south wall.
    private let south = GeneratorPlacement(position: CGPoint(x: 3, y: 9), exhaustAngle: .pi / 2)
    /// Wind FROM the south: blows from the generator toward the house.
    private let fromSouth = Weather(windSpeed: 3, windFromDegrees: 180, outdoorTempC: 2)
    /// Wind FROM the north: blows from the house toward the generator.
    private let fromNorth = Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: 2)

    private func room(_ name: String, in house: HouseModel) -> HouseModel.Room {
        house.rooms.first { $0.name == name }!
    }

    /// The demo house with the Family room's south window marked open.
    private func familyWindowOpen() -> HouseModel {
        var h = demo
        let i = h.openings.firstIndex { $0.kind == .window && $0.position == CGPoint(x: 3.0, y: 4.9) }!
        h.openings[i].isOpen = true
        return h
    }

    private func prediction(worst: HouseModel.Room, sweptFrom: Double? = nil, didNotRun: Bool = false) -> Prediction {
        var p = Prediction(rooms: [RoomResult(id: worst.id, name: worst.name, isBedroom: worst.isBedroom,
                                              peakPPM: 2, level: .cantTell, reason: "")],
                           overall: .cantTell, headline: SafetyRules.warningLead,
                           nearestOpeningMeters: 4.1, isPlaceholder: false, openingIntensity: [:], zone: [],
                           didNotRun: didNotRun)
        if let d = sweptFrom {
            p.sweptWind = Prediction.SweptWind(fromDegrees: d, directionCount: 8, cause: .northUnknown)
        }
        return p
    }

    // MARK: Facts for known spots

    func testOpenWindowAndWindTowardTheRoom() {
        let h = familyWindowOpen()
        let facts = AnswerExplain.roomFacts(for: room("Family room", in: h), house: h, generator: south,
                                            weather: fromSouth)
        XCTAssertEqual(facts.map(\.text), ["Open window 13 ft from the generator",
                                           "Wind from the generator toward this room",
                                           "Generator 13 ft from the house"])
        XCTAssertEqual(AnswerExplain.roomReason(for: room("Family room", in: h), house: h, generator: south,
                                                weather: fromSouth),
                       "Based on: open window 13 ft from the generator; wind from the generator toward this room.")
    }

    func testClosedWindowWhenNoneIsOpen() {
        let facts = AnswerExplain.roomFacts(for: room("Family room", in: demo), house: demo, generator: south,
                                            weather: fromSouth)
        XCTAssertEqual(facts.first?.text, "Closed window 13 ft from the generator")
    }

    func testOpenOneIsNamedBeforeANearerClosedOne() {
        // Open only the Family room door (6, 4.9): 5.1 m away, farther than the closed window.
        var h = demo
        let i = h.openings.firstIndex { $0.kind == .door && $0.position == CGPoint(x: 6.0, y: 4.9) }!
        h.openings[i].isOpen = true
        let facts = AnswerExplain.roomFacts(for: room("Family room", in: h), house: h, generator: south,
                                            weather: fromSouth)
        XCTAssertEqual(facts.first?.text, "Open door 17 ft from the generator")
    }

    func testWindAwayGivesNoWindFact() {
        let h = familyWindowOpen()
        let facts = AnswerExplain.roomFacts(for: room("Family room", in: h), house: h, generator: south,
                                            weather: fromNorth)
        XCTAssertFalse(facts.contains { $0.kind == .wind })
        XCTAssertEqual(AnswerExplain.roomReason(for: room("Family room", in: h), house: h, generator: south,
                                                weather: fromNorth),
                       "Based on: open window 13 ft from the generator; generator 13 ft from the house.")
    }

    func testWindTowardMatchesTheFeatureRows() {
        // The wind fact uses the features' own geometry: whenever it is given, the model's row for
        // that room has f_gen_downwind_room > 0.5 and f_room_wind_into_wall > 0.
        let names = RoomFeatures.names
        let down = names.firstIndex(of: "f_gen_downwind_room")!
        let into = names.firstIndex(of: "f_room_wind_into_wall")!
        for deg in stride(from: 0.0, to: 360.0, by: 15.0) {
            let w = Weather(windSpeed: 3, windFromDegrees: deg, outdoorTempC: 2)
            let rows = RoomFeatures.rows(house: demo, generator: south, weather: w, yearBuilt: .unknown)
            for (k, r) in demo.rooms.enumerated() {
                let says = AnswerExplain.windBlowsTowardRoom(r, house: demo, generator: south, weather: w)
                let model = rows[k][down] > AnswerExplain.downwindCos && rows[k][into] > 0
                XCTAssertEqual(says, model, "\(r.name) wind from \(deg)")
            }
        }
    }

    func testWindIsTurnedByTheHousesNorth() {
        // The plan's top points east (90): a true north wind then blows across the plan from its
        // left, and a true WEST wind blows from the plan's bottom, from the generator to the house.
        var h = familyWindowOpen()
        h.planNorthDeg = 90
        let family = room("Family room", in: h)
        let west = Weather(windSpeed: 3, windFromDegrees: 270, outdoorTempC: 2)
        XCTAssertTrue(AnswerExplain.windBlowsTowardRoom(family, house: h, generator: south, weather: west))
        XCTAssertFalse(AnswerExplain.windBlowsTowardRoom(family, house: h, generator: south, weather: fromSouth))
    }

    func testNoOutsideOpeningNamesTheOutsideWall() {
        // Nothing leads outside from Bedroom 2: its nearest outside wall (the south wall, placed on
        // the room's edge at y = 4.85 as the features place it: 4.15 m away) is used.
        var h = demo
        let bed2 = room("Bedroom 2", in: h)
        let plan = h
        h.openings.removeAll { plan.room(for: $0)?.id == bed2.id }
        let g = GeneratorPlacement(position: CGPoint(x: -4.5, y: 9), exhaustAngle: .pi / 2)
        let facts = AnswerExplain.roomFacts(for: bed2, house: h, generator: g, weather: fromNorth)
        XCTAssertEqual(facts.first?.text, "Outside wall 14 ft from the generator")
    }

    func testGeneratorAgainstTheHouseComesFirst() {
        let g = GeneratorPlacement(position: CGPoint(x: 3, y: 5.2), exhaustAngle: .pi / 2)
        let facts = AnswerExplain.roomFacts(for: room("Family room", in: demo), house: demo, generator: g,
                                            weather: fromSouth)
        XCTAssertEqual(facts.first?.text, "Generator right against the house")
    }

    func testAttachedGarageIsTheLastFact() {
        var h = demo
        h.attachedGarage = true
        let facts = AnswerExplain.roomFacts(for: room("Family room", in: h), house: h, generator: south,
                                            weather: fromNorth)
        XCTAssertEqual(facts.last?.text, "Attached garage")
    }

    // MARK: The spot's line

    func testSpotLineNamesTheWorstRoom() {
        let h = familyWindowOpen()
        let p = prediction(worst: room("Family room", in: h))
        XCTAssertEqual(AnswerExplain.basedOnLine(for: p, house: h, generator: south, weather: fromSouth,
                                                 generatorType: .conventional, generatorSize: .large),
                       "Based on: open window in Family room, 13 ft from the generator; wind from the generator toward Family room; generator 13 ft from the house.")
        // Wind away: the size takes the third place.
        XCTAssertEqual(AnswerExplain.basedOnLine(for: p, house: h, generator: south, weather: fromNorth,
                                                 generatorType: .lowCO, generatorSize: .unknown),
                       "Based on: open window in Family room, 13 ft from the generator; generator 13 ft from the house; CO-reducing generator size not set, so counted as large.")
    }

    func testSweptWindSaysItWasTheWorstDirectionTried() {
        var h = familyWindowOpen()
        h.planNorthDeg = nil
        h.northSource = .unknown
        let family = room("Family room", in: h)
        // North unknown and nothing swept: no wind fact (the direction can't be put on the plan).
        let plain = AnswerExplain.spotFacts(for: prediction(worst: family), house: h, generator: south,
                                            weather: fromSouth, generatorType: .conventional, generatorSize: .small)
        XCTAssertFalse(plain.contains { $0.kind == .wind })
        // Swept: the direction that gave the answer, said as such.
        let swept = AnswerExplain.spotFacts(for: prediction(worst: family, sweptFrom: 180), house: h,
                                            generator: south, weather: fromNorth,
                                            generatorType: .conventional, generatorSize: .small)
        XCTAssertEqual(swept.first { $0.kind == .wind }?.phrase,
                       "wind from the generator toward Family room (worst direction tried)")
    }

    func testMissingDirectionGivesNoWindFact() {
        let h = familyWindowOpen()
        var w = fromSouth
        w.windDirectionMissing = true
        XCTAssertFalse(AnswerExplain.roomFacts(for: room("Family room", in: h), house: h, generator: south,
                                               weather: w).contains { $0.kind == .wind })
    }

    // MARK: Honest words

    func testNoFactClaimsCauseOrSaysSafe() {
        let banned = ["safe", "because", "caus", "chose", "decid", "due to", "model", "measur", "proves"]
        var lines: [String] = []
        let houses = [demo, familyWindowOpen()]
        for h in houses {
            for x in stride(from: -14.0, through: 14.0, by: 3.5) {
                for y in stride(from: -12.0, through: 12.0, by: 3.0) {
                    let g = GeneratorPlacement(position: CGPoint(x: x, y: y), exhaustAngle: 0)
                    for deg in stride(from: 0.0, to: 360.0, by: 45.0) {
                        let w = Weather(windSpeed: 2, windFromDegrees: deg, outdoorTempC: 2)
                        for r in h.rooms {
                            lines.append(AnswerExplain.roomReason(for: r, house: h, generator: g, weather: w))
                            let p = prediction(worst: r)
                            for size in GeneratorSize.allCases {
                                lines.append(AnswerExplain.basedOnLine(for: p, house: h, generator: g, weather: w,
                                                                       generatorType: .lowCO, generatorSize: size) ?? "")
                            }
                        }
                    }
                }
            }
        }
        for line in lines where !line.isEmpty {
            XCTAssertTrue(line.hasPrefix("Based on: "), line)
            for word in banned { XCTAssertFalse(line.lowercased().contains(word), "\(word): \(line)") }
        }
        XCTAssertGreaterThan(lines.filter { !$0.isEmpty }.count, 100)
    }

    // MARK: Bad or empty inputs

    func testNotARealNumberGivesNoFacts() {
        let family = room("Family room", in: demo)
        for v in [Double.nan, .infinity, -.infinity] {
            let g = GeneratorPlacement(position: CGPoint(x: v, y: 9), exhaustAngle: .nan)
            XCTAssertEqual(AnswerExplain.roomFacts(for: family, house: demo, generator: g, weather: fromSouth), [])
            XCTAssertEqual(AnswerExplain.roomReason(for: family, house: demo, generator: g, weather: fromSouth), "")
            XCTAssertNil(AnswerExplain.basedOnLine(for: prediction(worst: family), house: demo, generator: g,
                                                   weather: fromSouth, generatorType: .unknown, generatorSize: .unknown))
        }
        // A wind that is not a number: no wind fact (and no crash), the distances stay.
        let badWind = Weather(windSpeed: .nan, windFromDegrees: .nan, outdoorTempC: .nan)
        let facts = AnswerExplain.roomFacts(for: family, house: demo, generator: south, weather: badWind)
        XCTAssertFalse(facts.contains { $0.kind == .wind })
        XCTAssertFalse(facts.isEmpty)
        // A room whose numbers are not real: nothing.
        let broken = HouseModel.Room(name: "Broken", center: CGPoint(x: Double.nan, y: 0),
                                     size: CGSize(width: 3, height: 3), isBedroom: false)
        var h = demo
        h.rooms.append(broken)
        XCTAssertEqual(AnswerExplain.roomFacts(for: broken, house: h, generator: south, weather: fromSouth), [])
    }

    func testEmptyHouseAndNoAnswerGiveNoLine() {
        let empty = HouseModel(walls: [], openings: [], rooms: [])
        let none = Prediction(rooms: [], overall: .cantTell, headline: "", nearestOpeningMeters: 0,
                              isPlaceholder: false, openingIntensity: [:], zone: [])
        XCTAssertNil(AnswerExplain.basedOnLine(for: none, house: empty, generator: south, weather: fromSouth,
                                               generatorType: .conventional, generatorSize: .large))
        // A room the house doesn't have.
        let stray = HouseModel.Room(name: "Elsewhere", center: .zero, size: CGSize(width: 3, height: 3), isBedroom: false)
        XCTAssertEqual(AnswerExplain.roomFacts(for: stray, house: empty, generator: south, weather: fromSouth), [])
        XCTAssertNil(AnswerExplain.basedOnLine(for: prediction(worst: stray), house: empty, generator: south,
                                               weather: fromSouth, generatorType: .conventional, generatorSize: .large))
        // The model didn't run: no line.
        let family = room("Family room", in: demo)
        XCTAssertNil(AnswerExplain.basedOnLine(for: prediction(worst: family, didNotRun: true), house: demo,
                                               generator: south, weather: fromSouth,
                                               generatorType: .conventional, generatorSize: .large))
        XCTAssertNil(AnswerExplain.line([]))
    }

    // MARK: The predictors use it

    func testPlaceholderRoomsCarryTheFacts() {
        let h = familyWindowOpen()
        let p = PlaceholderPredictor().predict(house: h, generator: south, weather: fromSouth, yearBuilt: .unknown,
                                               generatorType: .conventional, generatorSize: .medium)
        XCTAssertEqual(p.rooms.count, h.rooms.count)
        for r in p.rooms {
            let want = AnswerExplain.roomReason(for: room(r.name, in: h), house: h, generator: south, weather: fromSouth)
            XCTAssertEqual(r.reason, want, r.name)
        }
        XCTAssertFalse(p.headline.lowercased().contains("safe"))
    }

    func testCoreMLRoomsCarryTheFactsAndHeadlineRulesHold() throws {
        let model: CoreMLPredictor
        do { model = try CoreMLParityTests.loadPredictor().0 } catch { throw XCTSkip("model not available: \(error)") }
        let h = familyWindowOpen()
        for g in [south, GeneratorPlacement(position: CGPoint(x: 3, y: 20), exhaustAngle: .pi / 2)] {
            for w in [fromSouth, fromNorth] {
                let p = model.predictRooms(house: h, generator: g, weather: w, yearBuilt: .unknown,
                                           generatorType: .conventional, generatorSize: .medium)
                XCTAssertFalse(p.didNotRun)
                for r in p.rooms {
                    let want = AnswerExplain.roomReason(for: room(r.name, in: h), house: h, generator: g, weather: w)
                    XCTAssertEqual(r.reason, want, r.name)
                    XCTAssertFalse(r.reason.isEmpty, r.name)
                }
                // The existing headline rules are untouched.
                if p.overall == .cantTell { XCTAssertTrue(p.headline.hasPrefix(SafetyRules.warningLead), p.headline) }
                if p.overall == .higher { XCTAssertTrue(p.headline.hasPrefix("High risk"), p.headline) }
                XCTAssertFalse(p.headline.lowercased().contains("safe"), p.headline)
                let line = AnswerExplain.basedOnLine(for: p, house: h, generator: g, weather: w,
                                                     generatorType: .conventional, generatorSize: .medium)
                XCTAssertNotNil(line)
            }
        }
    }
}
