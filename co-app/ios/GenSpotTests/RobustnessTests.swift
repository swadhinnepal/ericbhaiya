import XCTest
import CoreGraphics
@testable import GenSpot

/// Bad or unusual data must never crash, hang or turn green: empty houses, numbers that aren't
/// real (NaN, infinity), plans far from 0, damaged History files. When data is bad the answer is
/// no answer or Warning, never Lower risk. Nothing here touches the real History file.
final class RobustnessTests: XCTestCase {

    // MARK: - Helpers

    private func room(_ name: String, x: Double, y: Double, w: Double = 4, h: Double = 4) -> HouseModel.Room {
        HouseModel.Room(name: name, center: CGPoint(x: x, y: y), size: CGSize(width: w, height: h), isBedroom: false)
    }

    private func answered(_ house: HouseModel) -> HouseModel {
        var h = house
        h.planNorthDeg = 0
        h.northSource = .manual
        h.attachedGarage = false
        h.wholeHomeInPlan = .yes
        h.hasBasement = false
        h.openingsAsMarked = true
        h.openingsConfirmedOpenIDs = []
        return h
    }

    private let farSpot = GeneratorPlacement(position: CGPoint(x: 0, y: 20), exhaustAngle: .pi / 2)
    private let night = Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 0)

    private func model() throws -> CoreMLPredictor {
        do { return try CoreMLParityTests.predictor.get().0 } catch {
            throw XCTSkip("GenSpotCO model not available: \(error)")
        }
    }

    // MARK: - Empty and tiny houses through the real model

    func testLogPeakWithNoRowsGivesNoValues() throws {
        let p = try model()
        XCTAssertEqual(try p.coModel.logPeak(rows: []), [])
    }

    func testHouseWithNoRoomsIsNeverGreenAndDoesNotCrash() throws {
        let p = try model()
        let empty = answered(HouseModel(walls: [], openings: [], rooms: []))
        let a = p.predict(house: empty, generator: farSpot, weather: night,
                          yearBuilt: .unknown, generatorType: .conventional, generatorSize: .medium)
        XCTAssertNotEqual(a.overall, .lower)
        XCTAssertTrue(a.rooms.isEmpty)
        XCTAssertFalse(a.zone.contains { $0.level == .lower })
        let r = p.predictRooms(house: empty, generator: farSpot, weather: night,
                               yearBuilt: .unknown, generatorType: .conventional, generatorSize: .medium)
        XCTAssertNotEqual(r.overall, .lower)
    }

    func testSingleRoomWithNoWallsOrOpeningsIsNeverGreen() throws {
        let p = try model()
        let one = answered(HouseModel(walls: [], openings: [], rooms: [room("Room", x: 0, y: 0)]))
        let a = p.predict(house: one, generator: farSpot, weather: night,
                          yearBuilt: .unknown, generatorType: .conventional, generatorSize: .medium)
        XCTAssertNotEqual(a.overall, .lower)
        XCTAssertFalse(a.zone.contains { $0.level == .lower })
        XCTAssertFalse(a.headline.lowercased().contains("safe"), a.headline)
    }

    func testManyRoomsGiveOneAnswerPerRoom() throws {
        let p = try model()
        // 36 small rooms in a 6 x 6 block: bigger than any trained house, so never green.
        var rooms: [HouseModel.Room] = []
        for i in 0..<36 { rooms.append(room("Room \(i + 1)", x: Double(i % 6) * 3, y: Double(i / 6) * 3, w: 3, h: 3)) }
        let big = answered(HouseModel(walls: [], openings: [], rooms: rooms))
        let spot = GeneratorPlacement(position: CGPoint(x: 7.5, y: 40), exhaustAngle: .pi / 2)
        let a = p.predictRooms(house: big, generator: spot, weather: night,
                               yearBuilt: .unknown, generatorType: .conventional, generatorSize: .medium)
        if !a.didNotRun { XCTAssertEqual(a.rooms.count, 36) }
        XCTAssertNotEqual(a.overall, .lower)
        for r in a.rooms { XCTAssertTrue(r.peakPPM.isFinite && r.peakPPM >= 0, "\(r.name): \(r.peakPPM)") }
    }

    // MARK: - Numbers that aren't real

    func testWholeFeetNeverTraps() {
        XCTAssertEqual(SafetyRules.wholeFeet(.nan), 0)
        XCTAssertEqual(SafetyRules.wholeFeet(.infinity), 99_999)
        XCTAssertEqual(SafetyRules.wholeFeet(-.infinity), 0)
        XCTAssertEqual(SafetyRules.wholeFeet(1e300), 99_999)
        XCTAssertEqual(SafetyRules.wholeFeet(-5), 0)
        // Normal distances read exactly as before: Int((metres / 0.3048).rounded()).
        for m in [0.01, 0.9144, 3.048, 6.1, 6.4, 12.34, 55.5, 1_000] {
            XCTAssertEqual(SafetyRules.wholeFeet(m), Int((m / 0.3048).rounded()), "\(m)")
        }
    }

    func testKgTextNeverTraps() {
        XCTAssertEqual(Emission.kgText(1), "1")
        XCTAssertEqual(Emission.kgText(0.15), "0.15")
        _ = Emission.kgText(.infinity)
        _ = Emission.kgText(-.infinity)
        _ = Emission.kgText(.nan)
        _ = Emission.kgText(1e300)
    }

    func testSpotLevelWithNaNIsNeverGreen() {
        let levels = [
            CoreMLPredictor.spotLevel(worstPPM: .nan, distanceToOutline: 30, weather: night, m9: 70, featuresInRange: true),
            CoreMLPredictor.spotLevel(worstPPM: 0.001, distanceToOutline: .nan, weather: night, m9: 70, featuresInRange: true),
            CoreMLPredictor.spotLevel(worstPPM: 0.001, distanceToOutline: 30, weather: night, m9: .nan, featuresInRange: true),
            CoreMLPredictor.spotLevel(worstPPM: 0.001, distanceToOutline: 30,
                                      weather: Weather(windSpeed: .nan, windFromDegrees: 0, outdoorTempC: 0),
                                      m9: 70, featuresInRange: true),
            CoreMLPredictor.spotLevel(worstPPM: 0.001, distanceToOutline: 30, weather: night, m9: 70,
                                      featuresInRange: true, positionUncertaintyMeters: .nan),
        ]
        for (i, l) in levels.enumerated() { XCTAssertNotEqual(l, .lower, "case \(i)") }
    }

    // MARK: - Yard grids that can't step

    func testGridStepsRejectsBoxesWhereAStepDoesNotMove() {
        XCTAssertTrue(SafetyRules.gridSteps(over: CGRect(x: -30, y: -30, width: 60, height: 60), by: 1.5))
        XCTAssertFalse(SafetyRules.gridSteps(over: CGRect(x: 1e17, y: 0, width: 100, height: 100), by: 1.5))
        XCTAssertFalse(SafetyRules.gridSteps(over: CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 10), by: 1.5))
        XCTAssertFalse(SafetyRules.gridSteps(over: CGRect(x: 0, y: 0, width: 10, height: 10), by: 0))
        XCTAssertFalse(SafetyRules.gridSteps(over: CGRect(x: 0, y: 0, width: 10, height: 10), by: .nan))
    }

    /// A plan far from 0 (a damaged file): x + 1.5 == x there, which used to loop forever.
    func testPlaceholderYardMapFarFromZeroFinishes() {
        let x0 = 1e17
        let w = [HouseModel.Wall(start: CGPoint(x: x0, y: 0), end: CGPoint(x: x0 + 64, y: 0)),
                 HouseModel.Wall(start: CGPoint(x: x0 + 64, y: 0), end: CGPoint(x: x0 + 64, y: 10))]
        let o = HouseModel.Opening(kind: .window, position: CGPoint(x: x0 + 32, y: 0),
                                   outwardNormal: CGVector(dx: 0, dy: -1), width: 1, sillHeight: 0.9,
                                   isLabeled: true)
        let house = answered(HouseModel(walls: w, openings: [o], rooms: [room("Room", x: x0 + 32, y: 5)]))
        let spot = GeneratorPlacement(position: CGPoint(x: x0 + 32, y: -20), exhaustAngle: -.pi / 2)
        let a = PlaceholderPredictor().predict(house: house, generator: spot, weather: night,
                                               yearBuilt: .unknown, generatorType: .conventional,
                                               generatorSize: .medium)
        XCTAssertNotEqual(a.overall, .lower)
        XCTAssertFalse(a.zone.contains { $0.level == .lower })
    }

    // MARK: - History files

    private func record(ppm: Double = 3, wind: Double = 2) -> PredictionRecord {
        let p = Prediction(rooms: [RoomResult(id: UUID(), name: "Kitchen", isBedroom: false, peakPPM: ppm,
                                              level: .cantTell, reason: "")],
                           overall: .cantTell, headline: "Warning", nearestOpeningMeters: 8,
                           isPlaceholder: false, openingIntensity: [:], zone: [])
        return PredictionRecord(prediction: p, weather: Weather(windSpeed: wind, windFromDegrees: 200, outdoorTempC: 0),
                                generatorType: .conventional, usingDemoHouse: false, distanceToOutline: 7)
    }

    func testHistoryKeepsGoodRecordsAroundADamagedOne() throws {
        let data = try XCTUnwrap(PredictionHistory.encodeRecords([record(), record(ppm: 12)]))
        var text = try XCTUnwrap(String(data: data, encoding: .utf8))
        // Put a damaged record (no id, a level that is a number) between the two good ones.
        let cut = try XCTUnwrap(text.range(of: "},{"))
        text.replaceSubrange(cut, with: "},{\"overall\":5,\"rooms\":\"x\"},{")
        let read = try XCTUnwrap(PredictionHistory.decodeRecords(Data(text.utf8)))
        XCTAssertEqual(read.count, 2)
        XCTAssertEqual(read.map { $0.rooms.first?.peakPPM }, [3, 12])
    }

    func testHistoryWithNonFiniteNumbersStillSavesAndIsNeverGreen() throws {
        var r = record(ppm: .nan, wind: .infinity)
        r.overall = RiskLevel.lower.rawValue
        r.distanceToOutlineMeters = .nan
        r.generatorX = -.infinity
        let data = try XCTUnwrap(PredictionHistory.encodeRecords([r, record()]),
                                 "one NaN must not stop the whole file from saving")
        let read = try XCTUnwrap(PredictionHistory.decodeRecords(data))
        XCTAssertEqual(read.count, 2)
        XCTAssertTrue(read[0].windSpeed.isInfinite)
        XCTAssertTrue(read[0].rooms[0].peakPPM.isNaN)
        XCTAssertNotEqual(read[0].displayLevel(now: Date()), .lower)
        XCTAssertEqual(PredictionRecord.feetText(read[0].distanceToOutlineMeters ?? .nan), "—")
    }

    func testHistoryReadsPlainOldFilesAndRejectsGarbage() throws {
        // A file written the old way (plain JSONEncoder) reads back the same.
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let old = try enc.encode([record()])
        XCTAssertEqual(PredictionHistory.decodeRecords(old)?.count, 1)
        XCTAssertNil(PredictionHistory.decodeRecords(Data("not json".utf8)))
        XCTAssertNil(PredictionHistory.decodeRecords(Data("{\"records\": []}".utf8)))
        XCTAssertEqual(PredictionHistory.decodeRecords(Data("[]".utf8))?.count, 0)
    }

    // MARK: - Saved plans and generator choice

    func testDamagedHousePlanThrowsInsteadOfCrashing() {
        let dec = JSONDecoder()
        XCTAssertThrowsError(try dec.decode(HouseModel.self, from: Data("{}".utf8)))
        XCTAssertThrowsError(try dec.decode(HouseModel.self, from: Data("{\"walls\": 3}".utf8)))
        // The oldest plan shape (walls, openings and rooms only) still opens, with every home
        // question unanswered, so nothing is green until they are answered.
        let oldPlan = Data("{\"walls\": [], \"openings\": [], \"rooms\": []}".utf8)
        let h = try? dec.decode(HouseModel.self, from: oldPlan)
        XCTAssertNotNil(h)
        XCTAssertNil(h?.attachedGarage)
        XCTAssertNil(h?.planNorthDeg)
    }

    func testDamagedGeneratorChoiceFallsBackToNotSure() {
        let defaults = UserDefaults(suiteName: "RobustnessTests-\(UUID().uuidString)")!
        defaults.set(Data("{\"type\": 7}".utf8), forKey: SavedGenerator.key)
        XCTAssertEqual(SavedGenerator.load(from: defaults), .notSure)
        defaults.set(Data("{\"type\": \"CO-reducing (UL 2201 / PGMA G300)\", \"size\": \"Huge\", \"manualWatts\": -5}".utf8),
                     forKey: SavedGenerator.key)
        let s = SavedGenerator.load(from: defaults)
        XCTAssertNotEqual(s.generatorType, .lowCO, "CO-reducing needs a verified catalog entry")
        XCTAssertEqual(s.generatorSize, .unknown)
        XCTAssertNil(s.manualWatts)
    }

    // MARK: - Forecasts with no hours

    func testForecastWithNoHoursGivesNoWeather() {
        XCTAssertNil(WeatherService.worstCase(of: [], fallbackWindFrom: 200))
        XCTAssertFalse(LiveWeather.isComplete([], fetchedAt: Date()))
        XCTAssertTrue(CoreMLPredictor.otherHours([], besides: night).isEmpty)
    }
}
