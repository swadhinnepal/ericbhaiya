import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// FeatureParityTests.swift
//
// Checks that the app's Swift feature code (Services/RoomFeatures.swift and Services/PlumeModel.swift)
// gives the SAME numbers as the Python code the model was trained with (pipeline/features.py and
// pipeline/plume.py). If they disagree, the Core ML model is fed numbers it never saw in training.
//
// The expected numbers are in parity_cases.json, written by ios/parity/make_parity_cases.py:
// 20 made-up houses (the demo house, garages, two storeys, an inside room, messy scanned walls,
// random houses), each with a generator spot, weather and some open windows, plus 6 direct plume checks.
// Every number must match to 1e-6 (relative to the number's size when it is bigger than 1).
//
// ONE-TIME SET-UP IN XCODE (the project has no test target yet):
//   1. File > New > Target... > iOS > Unit Testing Bundle. Product Name: GenSpotTests,
//      Target to be Tested: GenSpot. (If Xcode adds its own template test file, you can delete it.)
//   2. Make sure this file and parity_cases.json (both in the GenSpotTests folder) belong to the
//      GenSpotTests target: select each one, File inspector (right panel) > Target Membership.
//   3. Pick an iPhone simulator and press Cmd-U.
// If parity_cases.json is not in the test bundle, the test also looks for it next to this source file
// and in ios/parity/ (works on the simulator, because it can read files on the Mac).

final class FeatureParityTests: XCTestCase {

    // MARK: - The JSON layout (written by make_parity_cases.py)

    struct ParityFile: Decodable {
        let tolerance: Double
        let featureNames: [String]
        let plumeCases: [PlumeCase]
        let houseCases: [HouseCase]
    }

    struct PlumeCase: Decodable {
        let name: String
        let points: [[Double]]            // x, y (north), z, wall facing (deg)
        let genX: Double
        let genY: Double
        let exhaustDeg: Double
        let windSpeed: Double
        let windFromDeg: Double
        let q: Double
        let bbox: [Double]?               // x0, x1, y0, y1 or null
        let expectedMgM3: [Double]
    }

    struct HouseCase: Decodable {
        let name: String
        let house: JHouse
        let generator: JGenerator
        let weather: JWeather
        let leakFactor: Double
        let expected: JExpected
    }

    // The house, in the same form as HouseModel (screen map, y down)
    struct JHouse: Decodable {
        let walls: [JWall]
        let rooms: [JRoom]
        let openings: [JOpening]
        let garageRects: [[Double]]       // x, y, width, height
    }
    struct JWall: Decodable {
        let start: [Double]
        let end: [Double]
        let isExterior: Bool
    }
    struct JRoom: Decodable {
        let name: String
        let center: [Double]
        let size: [Double]
        let isBedroom: Bool
        let floorZ: Double
        let ceilingHeight: Double
    }
    struct JOpening: Decodable {
        let kind: String
        let position: [Double]
        let outwardNormal: [Double]
        let width: Double
        let sillHeight: Double
        let room: Int?                    // index into rooms, or null = "nearest room"
        let isOpen: Bool
        let openArea: Double
    }
    struct JGenerator: Decodable {
        let position: [Double]
        let exhaustAngle: Double
    }
    struct JWeather: Decodable {
        let windSpeed: Double
        let windFromDegrees: Double
        let outdoorTempC: Double
        let indoorTempC: Double?          // null or missing = not entered (use the default)
    }

    // What the Python reference computed (model map, y north)
    struct JExpected: Decodable {
        let houseRect: [Double]
        let generator: JModelGenerator
        let rooms: [JFeatureRoom]
        let openWindows: [JFeatureOpening]
        let features: [[Double]]
    }
    struct JModelGenerator: Decodable {
        let x: Double
        let y: Double
        let exhaustDeg: Double
    }
    struct JFeatureRoom: Decodable {
        let rect: [Double]
        let floorZ: Double
        let ceilingH: Double
        let extWalls: [JPiece]
    }
    struct JPiece: Decodable {
        let x0: Double
        let y0: Double
        let x1: Double
        let y1: Double
        let azm: Double
        let len: Double
    }
    struct JFeatureOpening: Decodable {
        let x: Double
        let y: Double
        let z: Double
        let azm: Double
        let area: Double
        let room: Int
    }

    // MARK: - Helpers

    static func loadCases() throws -> ParityFile {
        var places: [URL] = []
        if let u = Bundle(for: FeatureParityTests.self).url(forResource: "parity_cases", withExtension: "json") {
            places.append(u)
        }
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        places.append(here.appendingPathComponent("parity_cases.json"))
        places.append(here.deletingLastPathComponent().appendingPathComponent("parity")
                          .appendingPathComponent("parity_cases.json"))
        for u in places where FileManager.default.fileExists(atPath: u.path) {
            return try JSONDecoder().decode(ParityFile.self, from: Data(contentsOf: u))
        }
        throw NSError(domain: "FeatureParityTests", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "parity_cases.json not found: add it to the GenSpotTests target, "
                + "or run ios/parity/make_parity_cases.py"])
    }

    /// Builds the app's own HouseModel from the JSON house.
    static func makeHouse(_ j: JHouse) -> HouseModel {
        let rooms = j.rooms.map { r in
            HouseModel.Room(name: r.name, center: CGPoint(x: r.center[0], y: r.center[1]),
                            size: CGSize(width: r.size[0], height: r.size[1]), isBedroom: r.isBedroom,
                            floorZ: r.floorZ, ceilingHeight: r.ceilingHeight)
        }
        let walls = j.walls.map { w in
            HouseModel.Wall(start: CGPoint(x: w.start[0], y: w.start[1]),
                            end: CGPoint(x: w.end[0], y: w.end[1]), isExterior: w.isExterior)
        }
        let openings = j.openings.map { o in
            HouseModel.Opening(kind: HouseModel.OpeningKind(rawValue: o.kind) ?? .window,
                               position: CGPoint(x: o.position[0], y: o.position[1]),
                               outwardNormal: CGVector(dx: o.outwardNormal[0], dy: o.outwardNormal[1]),
                               width: o.width, sillHeight: o.sillHeight,
                               roomID: o.room.map { rooms[$0].id },
                               isOpen: o.isOpen, openArea: o.openArea)
        }
        let garages = j.garageRects.map { g in CGRect(x: g[0], y: g[1], width: g[2], height: g[3]) }
        return HouseModel(walls: walls, openings: openings, rooms: rooms, garageRects: garages)
    }

    /// |got - want| <= tol, or tol x |want| when want is bigger than 1.
    func assertClose(_ got: Double, _ want: Double, _ tol: Double, _ what: String,
                     file: StaticString = #filePath, line: UInt = #line) {
        let ok = abs(got - want) <= tol * max(1, abs(want))
        XCTAssertTrue(ok, "\(what): Swift \(got) vs Python \(want)", file: file, line: line)
    }

    // MARK: - Tests

    func testFeatureNamesAndOrderMatchPython() throws {
        let data = try Self.loadCases()
        XCTAssertEqual(RoomFeatures.names.count, 30)
        XCTAssertEqual(RoomFeatures.names, data.featureNames)
    }

    /// plume.co_at_openings vs PlumeModel.coAtOpenings, point by point (mg/m3).
    func testPlumeMatchesPython() throws {
        let data = try Self.loadCases()
        for c in data.plumeCases {
            let pts = c.points.map { PlumePoint(x: $0[0], y: $0[1], z: $0[2], wallAzimuthDeg: $0[3]) }
            let box = c.bbox.map { FeatureRect(x0: $0[0], x1: $0[1], y0: $0[2], y1: $0[3]) }
            let got = PlumeModel.coAtOpenings(pts, genX: c.genX, genY: c.genY, exhaustDeg: c.exhaustDeg,
                                              windSpeed: c.windSpeed, windFromDeg: c.windFromDeg,
                                              qKgPerHour: c.q, bbox: box)
            XCTAssertEqual(got.count, c.expectedMgM3.count, c.name)
            for (k, pair) in zip(got, c.expectedMgM3).enumerated() {
                assertClose(pair.0, pair.1, data.tolerance, "\(c.name), point \(k)")
            }
        }
    }

    /// The whole path the app uses: HouseModel -> RoomFeatures -> 30 numbers per room.
    func testRoomFeaturesMatchPython() throws {
        let data = try Self.loadCases()
        let tol = data.tolerance
        for c in data.houseCases {
            let house = Self.makeHouse(c.house)
            let e = c.expected

            // 1. House -> the model's map: building outline, outside wall pieces, open windows
            let scene = RoomFeatures.scene(for: house)
            let r = scene.houseRect
            for (a, b) in zip([r.x0, r.x1, r.y0, r.y1], e.houseRect) {
                assertClose(a, b, tol, "\(c.name): building outline")
            }
            XCTAssertEqual(scene.rooms.count, e.rooms.count, c.name)
            for (i, pair) in zip(scene.rooms, e.rooms).enumerated() {
                let (got, want) = pair
                let rr = got.rect
                for (a, b) in zip([rr.x0, rr.x1, rr.y0, rr.y1], want.rect) {
                    assertClose(a, b, tol, "\(c.name), room \(i): box")
                }
                XCTAssertEqual(got.extWalls.count, want.extWalls.count,
                               "\(c.name), room \(i): number of outside wall pieces")
                for (p, q) in zip(got.extWalls, want.extWalls) {
                    for (a, b) in zip([p.x0, p.y0, p.x1, p.y1, p.azm, p.len], [q.x0, q.y0, q.x1, q.y1, q.azm, q.len]) {
                        assertClose(a, b, tol, "\(c.name), room \(i): outside wall piece")
                    }
                }
            }
            XCTAssertEqual(scene.openings.count, e.openWindows.count, "\(c.name): number of open windows/doors")
            for (got, want) in zip(scene.openings, e.openWindows) {
                XCTAssertEqual(got.room, want.room, "\(c.name): room of an open window")
                for (a, b) in zip([got.x, got.y, got.z, got.azm, got.area], [want.x, want.y, want.z, want.azm, want.area]) {
                    assertClose(a, b, tol, "\(c.name): open window")
                }
            }

            // 2. Generator: y flipped to north, exhaust angle turned into a compass direction
            let genPos = CGPoint(x: c.generator.position[0], y: c.generator.position[1])
            let g = RoomFeatures.modelGenerator(position: genPos, exhaustAngle: c.generator.exhaustAngle)
            assertClose(g.x, e.generator.x, tol, "\(c.name): generator x")
            assertClose(g.y, e.generator.y, tol, "\(c.name): generator y")
            assertClose(g.exhaustDeg, e.generator.exhaustDeg, tol, "\(c.name): exhaust direction")

            // 3. The 30 features of every room
            let rows = RoomFeatures.rows(house: house, generatorPosition: genPos,
                                         exhaustAngle: c.generator.exhaustAngle,
                                         windSpeed: c.weather.windSpeed,
                                         windFromDegrees: c.weather.windFromDegrees,
                                         outdoorTempC: c.weather.outdoorTempC, leakFactor: c.leakFactor,
                                         indoorTempC: c.weather.indoorTempC)
            XCTAssertEqual(rows.count, e.features.count, "\(c.name): number of rooms")
            for (i, pair) in zip(rows, e.features).enumerated() {
                let (got, want) = pair
                XCTAssertEqual(got.count, 30, "\(c.name), room \(i): row length")
                for (k, v) in zip(got, want).enumerated() {
                    assertClose(v.0, v.1, tol, "\(c.name), room \(i), \(data.featureNames[k])")
                }
            }
        }
    }

    /// Only the port of case_features, fed the Python-side inputs directly. If this passes but the test
    /// above fails, the problem is in turning HouseModel into those inputs (walls, windows, outline).
    func testCaseFeaturesFromPythonInputs() throws {
        let data = try Self.loadCases()
        for c in data.houseCases {
            let e = c.expected
            let rooms = e.rooms.map { r in
                FeatureRoom(rect: FeatureRect(x0: r.rect[0], x1: r.rect[1], y0: r.rect[2], y1: r.rect[3]),
                            floorZ: r.floorZ, ceilingH: r.ceilingH,
                            extWalls: r.extWalls.map {
                                FeatureWallPiece(x0: $0.x0, y0: $0.y0, x1: $0.x1, y1: $0.y1, azm: $0.azm, len: $0.len)
                            })
            }
            let windows = e.openWindows.map {
                FeatureOpening(x: $0.x, y: $0.y, z: $0.z, azm: $0.azm, area: $0.area, room: $0.room)
            }
            let box = FeatureRect(x0: e.houseRect[0], x1: e.houseRect[1], y0: e.houseRect[2], y1: e.houseRect[3])
            let rows = RoomFeatures.caseFeatures(rooms: rooms, genX: e.generator.x, genY: e.generator.y,
                                                 exhaustDeg: e.generator.exhaustDeg,
                                                 windSpeed: c.weather.windSpeed,
                                                 windFromDeg: c.weather.windFromDegrees,
                                                 tempC: c.weather.outdoorTempC, leakFactor: c.leakFactor,
                                                 openWindows: windows, houseRect: box,
                                                 indoorTempC: c.weather.indoorTempC)
            XCTAssertEqual(rows.count, e.features.count, c.name)
            for (i, pair) in zip(rows, e.features).enumerated() {
                for (k, v) in zip(pair.0, pair.1).enumerated() {
                    assertClose(v.0, v.1, data.tolerance, "\(c.name), room \(i), \(data.featureNames[k])")
                }
            }
        }
    }

    /// The built-in demo house gives one finite row of 30 numbers per room.
    func testDemoHouseGivesFiniteFeatures() {
        let rows = RoomFeatures.rows(house: .demo, generatorPosition: CGPoint(x: 0, y: 9),
                                     exhaustAngle: .pi / 2, windSpeed: 2, windFromDegrees: 200,
                                     outdoorTempC: 2, leakFactor: 1.0)
        XCTAssertEqual(rows.count, HouseModel.demo.rooms.count)
        for row in rows {
            XCTAssertEqual(row.count, 30)
            XCTAssertTrue(row.allSatisfy { $0.isFinite })
        }
    }
}
