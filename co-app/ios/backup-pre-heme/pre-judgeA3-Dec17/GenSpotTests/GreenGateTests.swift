import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// GreenGateTests.swift
//
// Checks the caution-only gates on "Lower risk" (Services/GreenGates.swift): each one can only turn
// a would-be green answer into Warning, with a reason, and never touches High risk.
//   1. untested houses (a basement, more than 13 rooms)
//   2. the wind turned through its uncertainty band (north accuracy + 11.25 degrees)
//   3. a forecast hour with wind but no direction
//   4. the attached-garage question
// The pure functions are tested first; the last tests run the real Core ML predictor (skipped if
// the model can't be loaded, as in CoreMLParityTests).

final class GreenGateTests: XCTestCase {

    // MARK: - Helpers

    /// The demo house with the garage question answered No (as shipped).
    private var demo: HouseModel { HouseModel.demo }

    /// A plain house of `n` rooms in a row (3 x 3 m each), ground floor, garage answered No.
    private func house(rooms n: Int) -> HouseModel {
        let rooms = (0..<n).map { i in
            HouseModel.Room(name: "Room \(i + 1)", center: CGPoint(x: Double(i) * 3, y: 0),
                            size: CGSize(width: 3, height: 3), isBedroom: false)
        }
        return HouseModel(walls: [], openings: [], rooms: rooms, planNorthDeg: 0, northSource: .manual,
                          attachedGarage: false)
    }

    private let windy = Weather(windSpeed: 3, windFromDegrees: 200, outdoorTempC: 2)

    // MARK: - 1. Houses outside the tested ones

    func testBasementBlocksGreen() {
        var h = demo
        h.rooms[0].floorZ = -2.4                       // RoomEditorView's "Basement"
        XCTAssertEqual(GreenGates.blocksForUntestedHouse(house: h), GreenGates.basementReason)
        h.rooms[0].floorZ = -2.9                       // the held-out test house DH-C_(1)
        XCTAssertEqual(GreenGates.blocksForUntestedHouse(house: h), GreenGates.basementReason)
        h.rooms[0].floorZ = -0.51
        XCTAssertEqual(GreenGates.blocksForUntestedHouse(house: h), GreenGates.basementReason)
        h.rooms[0].floorZ = .nan                       // not a real number: counted as a basement
        XCTAssertEqual(GreenGates.blocksForUntestedHouse(house: h), GreenGates.basementReason)
    }

    func testGroundAndUpstairsFloorsPass() {
        var h = demo
        XCTAssertNil(GreenGates.blocksForUntestedHouse(house: h))
        h.rooms[0].floorZ = -0.5                       // the line itself is not a basement
        XCTAssertNil(GreenGates.blocksForUntestedHouse(house: h))
        h.rooms[0].floorZ = 2.7                        // upstairs
        XCTAssertNil(GreenGates.blocksForUntestedHouse(house: h))
    }

    func testFourteenRoomsBlocksAndThirteenPasses() {
        XCTAssertNil(GreenGates.blocksForUntestedHouse(house: house(rooms: 13)))
        XCTAssertEqual(GreenGates.blocksForUntestedHouse(house: house(rooms: 14)), GreenGates.manyRoomsReason)
        XCTAssertEqual(GreenGates.blocksForUntestedHouse(house: house(rooms: 15)), GreenGates.manyRoomsReason)
        XCTAssertEqual(GreenGates.maxTestedRooms, 13)
    }

    /// The gate counts rooms and floors exactly as the model gets them (f_house_n_rooms,
    /// f_room_floor_z_m), so it can't disagree with what the model sees.
    func testRoomCountAndFloorAreTheModelsFeatures() {
        var h = demo
        h.rooms[1].floorZ = 2.7
        let rows = FeatureBuilder().builder(for: h, yearBuilt: .y1980to2000)(
            GeneratorPlacement(position: CGPoint(x: 0, y: 15), exhaustAngle: Double.pi / 2), windy)
        XCTAssertEqual(rows.count, h.rooms.count)
        for (room, row) in zip(h.rooms, rows) {
            XCTAssertEqual(row["f_house_n_rooms"] ?? -1, Double(h.rooms.count), accuracy: 1e-9)
            XCTAssertEqual(row["f_room_floor_z_m"] ?? -99, room.floorZ, accuracy: 1e-9)
        }
    }

    // MARK: - 4. Attached garage

    func testGarageQuestion() {
        var h = demo
        XCTAssertEqual(h.attachedGarage, false, "the demo house answers the garage question")
        XCTAssertNil(GreenGates.garageBlock(house: h))

        h.attachedGarage = nil
        XCTAssertEqual(GreenGates.garageBlock(house: h), GreenGates.garageUnansweredReason)

        h.attachedGarage = true                         // Yes, but no garage in the plan
        XCTAssertEqual(GreenGates.garageBlock(house: h), GreenGates.garageNotInPlanReason)

        h.garageRects = [CGRect(x: 7.5, y: -4.9, width: 6, height: 6.7)]
        XCTAssertNil(GreenGates.garageBlock(house: h), "Yes with the garage in the plan")

        h.attachedGarage = nil                          // a garage drawn in the plan answers it
        XCTAssertNil(GreenGates.garageBlock(house: h))

        h.garageRects = []
        h.attachedGarage = false
        XCTAssertNil(GreenGates.garageBlock(house: h), "No")
    }

    /// The first gate that blocks gives the reason: an untested house before the garage question.
    func testHouseGateOrder() {
        var h = demo
        h.attachedGarage = nil
        h.rooms[0].floorZ = -2.4
        XCTAssertEqual(GreenGates.houseBlock(house: h), GreenGates.basementReason)
        h.rooms[0].floorZ = 0
        XCTAssertEqual(GreenGates.houseBlock(house: h), GreenGates.garageUnansweredReason)
        h.attachedGarage = false
        XCTAssertNil(GreenGates.houseBlock(house: h))
    }

    /// Saved plans from before the question load with no answer (so it is asked), and an answer
    /// survives saving. The answer is part of the house's equality (and so of the yard-map cache).
    func testGarageAnswerIsSavedAndOldPlansLoad() throws {
        let data = try JSONEncoder().encode(demo)
        XCTAssertEqual(try JSONDecoder().decode(HouseModel.self, from: data).attachedGarage, false)

        var yes = demo
        yes.attachedGarage = true
        let back = try JSONDecoder().decode(HouseModel.self, from: JSONEncoder().encode(yes))
        XCTAssertEqual(back.attachedGarage, true)

        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        dict.removeValue(forKey: "attachedGarage")
        let old = try JSONDecoder().decode(HouseModel.self, from: JSONSerialization.data(withJSONObject: dict))
        XCTAssertNil(old.attachedGarage)
        XCTAssertEqual(old.rooms.count, demo.rooms.count)

        var unanswered = demo
        unanswered.attachedGarage = nil
        XCTAssertNotEqual(unanswered, demo)
    }

    // MARK: - 2. Wind-direction band

    func testDirectionBandCoversNorthAccuracyPlusHalfACompassStep() {
        for acc in [0.0, 5, 10, 12.5, 20, 30] {
            let band = GreenGates.directionBand(northAccuracyDeg: acc)
            let half = acc + 11.25
            XCTAssertEqual(band.first ?? 0, -half, accuracy: 1e-9, "acc \(acc)")
            XCTAssertEqual(band.last ?? 0, half, accuracy: 1e-9, "acc \(acc)")
            XCTAssertTrue(band.contains(where: { abs($0) < 1e-12 }), "the forecast direction itself, acc \(acc)")
            XCTAssertEqual(band, band.sorted(), "acc \(acc)")
            for (a, b) in zip(band, band.dropFirst()) {
                XCTAssertLessThanOrEqual(b - a, GreenGates.directionStepDeg + 1e-9, "acc \(acc)")
                XCTAssertGreaterThan(b - a, 5, "steps of about 10 degrees, acc \(acc)")
            }
            for (x, y) in zip(band, band.reversed()) {
                XCTAssertEqual(x, -y, accuracy: 1e-9, "symmetric, acc \(acc)")
            }
        }
    }

    func testDirectionBandForBadAccuracyIsTheWidest() {
        let widest = GreenGates.directionBand(northAccuracyDeg: HouseModel.maxNorthErrorDeg)
        XCTAssertEqual(widest.last ?? 0, 41.25, accuracy: 1e-9)
        XCTAssertEqual(GreenGates.directionBand(northAccuracyDeg: .nan), widest)
        XCTAssertEqual(GreenGates.directionBand(northAccuracyDeg: -3), widest)
        XCTAssertEqual(GreenGates.directionBand(northAccuracyDeg: .infinity), widest)
        XCTAssertEqual(GreenGates.directionBand(northAccuracyDeg: 90), widest)
    }

    func testNorthErrorBySource() {
        var h = demo
        h.setNorthByHand(planNorthDeg: 10)              // by hand: no measured accuracy
        XCTAssertEqual(GreenGates.northErrorDeg(house: h), HouseModel.maxNorthErrorDeg, accuracy: 1e-9)
        h.northSource = .trueNorth
        h.northAccuracyDeg = 12
        XCTAssertEqual(GreenGates.northErrorDeg(house: h), 12, accuracy: 1e-9)
        h.northSource = .magnetic
        h.northAccuracyDeg = 5
        XCTAssertEqual(GreenGates.northErrorDeg(house: h),
                       5 + HouseModel.magneticDeclinationAllowanceDeg, accuracy: 1e-9)
        h.northSource = .trueNorth
        h.northAccuracyDeg = .nan
        XCTAssertEqual(GreenGates.northErrorDeg(house: h), HouseModel.maxNorthErrorDeg, accuracy: 1e-9)
    }

    func testShiftedWeathersAreEveryOtherTurnOfEveryHour() {
        let a = Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 4)
        let b = Weather(windSpeed: 4, windFromDegrees: 350, outdoorTempC: 3)
        let acc = 10.0
        let turns = GreenGates.directionBand(northAccuracyDeg: acc).filter { $0 != 0 }
        let shifted = GreenGates.shiftedWeathers([a, b], northAccuracyDeg: acc)
        XCTAssertEqual(shifted.count, 2 * turns.count)
        XCTAssertFalse(shifted.contains(a))
        XCTAssertFalse(shifted.contains(b))
        for t in turns {
            for h in [a, b] {
                let want = HouseModel.normalizedDegrees(h.windFromDegrees + t)
                XCTAssertTrue(shifted.contains { $0.windSpeed == h.windSpeed && abs($0.windFromDegrees - want) < 1e-9 },
                              "turn \(t) of \(h.windFromDegrees)")
            }
        }
        // The biggest turns first (so most squares drop out early).
        let firstTurn = abs(shifted[0].windFromDegrees - 200) > 180
            ? 360 - abs(shifted[0].windFromDegrees - 200) : abs(shifted[0].windFromDegrees - 200)
        XCTAssertEqual(firstTurn, 21.25, accuracy: 1e-9)
        for w in shifted {
            XCTAssertTrue(w.windFromDegrees >= 0 && w.windFromDegrees < 360)
            XCTAssertFalse(w.windDirectionMissing)
        }
    }

    // MARK: - 3. Missing forecast direction

    func testForecastHourWithWindButNoDirectionIsMarked() {
        let missing = GreenGates.forecastHourWeather(windSpeed: 3, windFromDegrees: nil, fallbackFrom: 200,
                                                     outdoorTempC: 2, indoorTempC: nil)
        XCTAssertTrue(missing.windDirectionMissing)
        XCTAssertEqual(missing.windFromDegrees, 200, accuracy: 1e-9, "kept only for the drawings")

        let given = GreenGates.forecastHourWeather(windSpeed: 3, windFromDegrees: 90, fallbackFrom: 200,
                                                   outdoorTempC: 2, indoorTempC: 20)
        XCTAssertFalse(given.windDirectionMissing)
        XCTAssertEqual(given.windFromDegrees, 90, accuracy: 1e-9)
        XCTAssertEqual(given.indoorTempC ?? 0, 20, accuracy: 1e-9)

        let calm = GreenGates.forecastHourWeather(windSpeed: 0, windFromDegrees: nil, fallbackFrom: 200,
                                                  outdoorTempC: 2, indoorTempC: nil)
        XCTAssertFalse(calm.windDirectionMissing, "a calm hour with no direction is not marked")
        let negative = GreenGates.forecastHourWeather(windSpeed: -1, windFromDegrees: nil, fallbackFrom: 200,
                                                      outdoorTempC: 2, indoorTempC: nil)
        XCTAssertEqual(negative.windSpeed, 0)
        XCTAssertFalse(negative.windDirectionMissing)
    }

    /// A missing direction never yields green, and never changes High risk or Warning.
    func testMissingDirectionNeverYieldsGreen() {
        let missing = GreenGates.forecastHourWeather(windSpeed: 1, windFromDegrees: nil, fallbackFrom: 200,
                                                     outdoorTempC: 2, indoorTempC: nil)
        XCTAssertEqual(GreenGates.level(.lower, for: missing), .cantTell)
        XCTAssertEqual(GreenGates.level(.cantTell, for: missing), .cantTell)
        XCTAssertEqual(GreenGates.level(.higher, for: missing), .higher)
        XCTAssertEqual(GreenGates.level(.lower, for: windy), .lower)
        XCTAssertTrue(GreenGates.anyDirectionMissing([windy, missing]))
        XCTAssertFalse(GreenGates.anyDirectionMissing([windy]))
        XCTAssertTrue(GreenGates.shiftedWeathers([missing], northAccuracyDeg: 10).isEmpty,
                      "a missing hour is never swept for green: it can't be green")
    }

    /// Such an hour is worked out for the 8 directions of NorthSafety, each with a real direction.
    func testMissingDirectionExpandsToEightDirections() {
        var missing = windy
        missing.windDirectionMissing = true
        let worked = GreenGates.expandingMissingDirections([windy, missing])
        XCTAssertEqual(worked.first, windy)
        XCTAssertEqual(worked.count, 1 + NorthSafety.sweepDegrees.count)
        XCTAssertFalse(worked.contains { $0.windDirectionMissing })
        XCTAssertEqual(Set(worked.dropFirst().map(\.windFromDegrees)), Set(NorthSafety.sweepDegrees))
        XCTAssertFalse(NorthSafety.sweepWeathers(missing).contains { $0.windDirectionMissing })
    }

    /// The 8-direction worst case for a missing direction is never green, and says why.
    func testWorstCaseForMissingDirectionIsNeverGreen() {
        let h = demo
        let g = GeneratorPlacement(position: CGPoint(x: 0, y: 20), exhaustAngle: Double.pi / 2)
        let rooms = h.rooms.map { RoomResult(id: $0.id, name: $0.name, isBedroom: $0.isBedroom,
                                             peakPPM: 0.1, level: .lower, reason: "") }
        let green = Prediction(rooms: rooms, overall: .lower, headline: SafetyRules.lowerHeadline,
                               nearestOpeningMeters: 15, isPlaceholder: false, openingIntensity: [:],
                               zone: [ZoneCell(center: CGPoint(x: 0, y: 20), level: .lower, worstPPM: 0.1)])
        let worst = NorthSafety.worstCase(of: Array(repeating: green, count: 8), house: h, generator: g,
                                          cause: .directionMissing)
        XCTAssertNotEqual(worst.overall, .lower)
        XCTAssertFalse(worst.rooms.contains { $0.level == .lower })
        XCTAssertFalse(worst.zone.contains { $0.level == .lower })
        XCTAssertTrue(worst.headline.contains(GreenGates.missingDirectionReason))
        XCTAssertFalse(worst.headline.contains("North isn't set"))
    }

    // MARK: - Words

    func testNoReasonSaysSafe() {
        var shown = GreenGates.allReasons
        for r in GreenGates.allReasons {
            shown.append(GreenGates.headline(reason: r, distanceToOutline: 3))
            shown.append(GreenGates.headline(reason: r, distanceToOutline: 10))
        }
        for s in shown {
            XCTAssertFalse(s.lowercased().contains("safe"), s)
            XCTAssertFalse(s.isEmpty)
        }
        // Every gate's reason is in the list.
        for r in [GreenGates.basementReason, GreenGates.manyRoomsReason, GreenGates.garageUnansweredReason,
                  GreenGates.garageNotInPlanReason, GreenGates.missingDirectionReason, GreenGates.windShiftReason] {
            XCTAssertTrue(GreenGates.allReasons.contains(r))
        }
    }

    // MARK: - With the real model

    /// The same loaded model as CoreMLParityTests (loaded once).
    private static let predictor: Result<CoreMLPredictor, Error> = CoreMLParityTests.predictor.map { $0.0 }

    private func model() throws -> CoreMLPredictor {
        do { return try Self.predictor.get() } catch {
            throw XCTSkip("GenSpotCO model not available: \(error)")
        }
    }

    private let spots: [CGPoint] = [CGPoint(x: 0, y: 4.9 + 12), CGPoint(x: -7.5 - 15, y: 0),
                                    CGPoint(x: 0, y: -4.9 - 7), CGPoint(x: 7.5 + 2, y: 0),
                                    CGPoint(x: 0, y: 4.9 + 0.5)]

    private func noGreen(_ p: Prediction, _ why: String) {
        XCTAssertNotEqual(p.overall, .lower, why)
        XCTAssertFalse(p.rooms.contains { $0.level == .lower }, why)
        XCTAssertFalse(p.zone.contains { $0.level == .lower }, why)
    }

    /// A gate changes only green: every High risk (spot, room, yard square) is the same with the
    /// garage question unanswered as with it answered No.
    func testGatesNeverTouchHighRisk() throws {
        let m = try model()
        var unanswered = demo
        unanswered.attachedGarage = nil
        for spot in spots {
            let g = GeneratorPlacement(position: spot, exhaustAngle: HouseModel.awayExhaustAngle(at: spot, from: demo.bounds))
            let a = m.predict(house: demo, generator: g, weather: windy, yearBuilt: .y1980to2000,
                              generatorType: .conventional, generatorSize: .unknown)
            let b = m.predict(house: unanswered, generator: g, weather: windy, yearBuilt: .y1980to2000,
                              generatorType: .conventional, generatorSize: .unknown)
            noGreen(b, "garage unanswered, spot \(spot)")
            XCTAssertEqual(a.overall == .higher, b.overall == .higher, "spot \(spot)")
            XCTAssertEqual(Set(a.rooms.filter { $0.level == .higher }.map(\.id)),
                           Set(b.rooms.filter { $0.level == .higher }.map(\.id)), "spot \(spot)")
            XCTAssertEqual(a.zone.count, b.zone.count)
            for (x, y) in zip(a.zone, b.zone) {
                XCTAssertEqual(x.level == .higher, y.level == .higher)
            }
            if a.overall == .lower {
                XCTAssertEqual(b.greenGateReason, GreenGates.garageUnansweredReason)
                XCTAssertTrue(b.headline.contains(GreenGates.garageUnansweredReason))
            }
        }
    }

    func testBasementAndManyRoomsNeverGreen() throws {
        let m = try model()
        var basement = demo
        basement.rooms[0].floorZ = -2.4
        for spot in spots {
            let g = GeneratorPlacement(position: spot, exhaustAngle: HouseModel.awayExhaustAngle(at: spot, from: demo.bounds))
            noGreen(m.predict(house: basement, generator: g, weather: windy, yearBuilt: .y1980to2000,
                              generatorType: .conventional, generatorSize: .unknown), "basement, spot \(spot)")
        }
    }

    /// An hour with wind and no direction: never green (spot, rooms, map), and never less serious
    /// than any one of the 8 directions.
    func testMissingDirectionIsNeverGreenAndNeverLessCautious() throws {
        let m = try model()
        let missing = GreenGates.forecastHourWeather(windSpeed: 2, windFromDegrees: nil, fallbackFrom: 200,
                                                     outdoorTempC: 2, indoorTempC: nil)
        for spot in spots {
            let g = GeneratorPlacement(position: spot, exhaustAngle: HouseModel.awayExhaustAngle(at: spot, from: demo.bounds))
            let p = m.predict(house: demo, generator: g, weather: missing, mapHours: [missing, windy],
                              yearBuilt: .y1980to2000, generatorType: .conventional, generatorSize: .unknown)
            noGreen(p, "missing direction, spot \(spot)")
            for w in NorthSafety.sweepWeathers(missing) {
                let one = m.predictRooms(house: demo, generator: g, weather: w, yearBuilt: .y1980to2000,
                                         generatorType: .conventional, generatorSize: .unknown)
                XCTAssertGreaterThanOrEqual(NorthSafety.rank(p.overall), NorthSafety.rank(one.overall),
                                            "spot \(spot), wind from \(w.windFromDegrees)")
            }
            // Another hour with no direction blocks green for the spot too.
            let q = m.predict(house: demo, generator: g, weather: windy, mapHours: [windy, missing],
                              yearBuilt: .y1980to2000, generatorType: .conventional, generatorSize: .unknown)
            noGreen(q, "another hour missing its direction, spot \(spot)")
        }
    }

    /// Gate 2 on the spot: a green answer stays green with the wind turned to the edges of its band
    /// (checked here with the rooms-only rule at the band's two ends, which the gate also checked).
    func testGreenSpotIsGreenAtTheEdgesOfItsBand() throws {
        let m = try model()
        let band = GreenGates.directionBand(northAccuracyDeg: GreenGates.northErrorDeg(house: demo))
        for spot in spots {
            let g = GeneratorPlacement(position: spot, exhaustAngle: HouseModel.awayExhaustAngle(at: spot, from: demo.bounds))
            let p = m.predictRooms(house: demo, generator: g, weather: windy, yearBuilt: .y1980to2000,
                                   generatorType: .conventional, generatorSize: .unknown)
            guard p.overall == .lower else {
                if p.greenGateReason != nil { XCTAssertEqual(p.overall, .cantTell) }
                continue
            }
            for t in [band.first ?? 0, band.last ?? 0] {
                var w = windy
                w.windFromDegrees = HouseModel.normalizedDegrees(windy.windFromDegrees + t)
                let edge = m.predictRooms(house: demo, generator: g, weather: w, yearBuilt: .y1980to2000,
                                          generatorType: .conventional, generatorSize: .unknown)
                XCTAssertNotEqual(edge.overall, .higher, "green at \(spot), but red with the wind turned \(t)")
                let worst = edge.rooms.map(\.peakPPM).max() ?? 0
                XCTAssertLessThan(worst, SafetyRules.highRiskPPM)
            }
        }
    }
}
