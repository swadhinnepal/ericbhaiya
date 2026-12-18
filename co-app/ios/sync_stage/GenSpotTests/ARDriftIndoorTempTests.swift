import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// ARDriftIndoorTempTests.swift
//
// Judge round 4, bug 1 / gap 3 and gap 9:
//   - A spot placed in AR carries the AR drift (GeneratorPlacement.positionUncertaintyMeters, 1 m),
//     so Lower risk needs SafetyRules.greenFloorMeters (7.4 m) from the outline for it, in the spot
//     answer and in History. The same spot placed on the plan is decided exactly as before (6.4 m).
//   - With no indoor temperature entered, a spot (or yard square) that would be green must also be
//     green with the indoor temperature at both ends of its range (GreenGates.indoorTempEnds); an
//     end at 9 ppm or more makes it High risk. Only green candidates get the extra runs.
// The model tests use the real trees with a feature builder that hands the model fixed rows (a
// low-CO spot's, or a high-CO spot's for chosen weathers) and counts what it was asked for.
// Nothing here reads or writes the user's files or settings (UserDefaults: a throwaway suite).

/// Hands the model fixed rows: `hot` for weathers where `isHot` is true, else `cool`. Records every
/// weather it was asked for.
final class FixedRowsBuilder: RoomFeatureBuilding {
    let cool: [[String: Double]]
    let hot: [[String: Double]]
    let isHot: (Weather) -> Bool
    private(set) var asked: [Weather] = []

    init(cool: [[String: Double]], hot: [[String: Double]], isHot: @escaping (Weather) -> Bool) {
        self.cool = cool
        self.hot = hot
        self.isHot = isHot
    }

    func builder(for house: HouseModel, yearBuilt: YearBuilt) -> (GeneratorPlacement, Weather) -> [[String: Double]] {
        return { [self] _, w in
            self.asked.append(w)
            return self.isHot(w) ? self.hot : self.cool
        }
    }

    /// How many times the model was asked for a weather with an indoor temperature set (an end).
    var endCalls: Int { asked.filter { $0.indoorTempC != nil }.count }
}

final class ARDriftIndoorTempTests: XCTestCase {

    private let demo = HouseModel.demo
    private let weather = Weather(windSpeed: 3, windFromDegrees: 200, outdoorTempC: 2)
    private let year = YearBuilt.y1980to2000
    private let type = GeneratorType.conventional
    private let size = GeneratorSize.unknown

    private static let predictor: Result<CoreMLPredictor, Error> = CoreMLParityTests.predictor.map { $0.0 }

    private func model() throws -> CoreMLPredictor {
        do { return try Self.predictor.get() } catch {
            throw XCTSkip("GenSpotCO model not available: \(error)")
        }
    }

    /// A point straight out from the demo building's outline box at `d` metres.
    private func spot(at d: Double) -> CGPoint {
        let b = demo.buildingBounds
        return CGPoint(x: b.midX, y: b.maxY + CGFloat(d))
    }

    // MARK: - Rows with low and high CO (found once with the real feature builder and model)

    private struct Rows {
        let cool: [[String: Double]]
        let hot: [[String: Double]]
    }

    private static var cachedRows: Rows?

    /// `cool`: real rows of the demo house whose worst room times m9 is under 9 ppm with every
    /// feature in range (green at any distance past the floor); `hot`: real rows whose worst room
    /// is 9 ppm or more.
    private func rows() throws -> Rows {
        if let r = Self.cachedRows { return r }
        let m = try model()
        let make = FeatureBuilder().builder(for: demo, yearBuilt: year)
        let q = Emission.coKgPerHour(type: type, size: size)
        let m9 = m.coModel.multiplier(m.coModel.m9, kgPerHour: q)
        let hb = demo.bounds
        func worst(_ rows: [[String: Double]]) throws -> Double {
            try m.coModel.logPeak(rows: rows).map { m.coModel.ppm(fromLog: $0, kgPerHour: q) }.max() ?? 0
        }
        var cool: [[String: Double]]?
        var hot: [[String: Double]]?
        let b = demo.buildingBounds
        let far: [CGPoint] = [CGPoint(x: b.midX, y: b.maxY + 17), CGPoint(x: b.midX, y: b.minY - 17),
                              CGPoint(x: b.minX - 17, y: b.midY), CGPoint(x: b.maxX + 17, y: b.midY)]
        let near: [CGPoint] = [CGPoint(x: b.midX, y: b.maxY + 1.2), CGPoint(x: b.midX, y: b.minY - 1.2),
                               CGPoint(x: b.minX - 1.2, y: b.midY), CGPoint(x: b.maxX + 1.2, y: b.midY)]
        for from in stride(from: 0.0, to: 360.0, by: 45.0) {
            var w = weather
            w.windFromDegrees = from
            for p in far where cool == nil {
                let g = GeneratorPlacement(position: p, exhaustAngle: HouseModel.awayExhaustAngle(at: p, from: hb))
                let r = make(g, w)
                if try CoreMLPredictor.spotLevel(worstPPM: worst(r), distanceToOutline: 17, weather: weather, m9: m9,
                                                 featuresInRange: r.allSatisfy { m.coModel.allowsLower($0) }) == .lower {
                    cool = r
                }
            }
            for p in near where hot == nil {
                // Exhaust pointed at the house.
                let g = GeneratorPlacement(position: p, exhaustAngle: HouseModel.awayExhaustAngle(at: p, from: hb) + .pi)
                let r = make(g, w)
                if try worst(r) >= SafetyRules.redLinePPM { hot = r }
            }
        }
        guard let c = cool, let h = hot else { throw XCTSkip("no green or no red rows found for the demo house") }
        let r = Rows(cool: c, hot: h)
        Self.cachedRows = r
        return r
    }

    private func predictor(_ builder: FixedRowsBuilder, zoneStep: CGFloat = 1.5) throws -> CoreMLPredictor {
        var p = CoreMLPredictor(coModel: try model().coModel, featureBuilder: builder)
        p.zoneStep = zoneStep
        return p
    }

    private func roomsOnly(_ p: CoreMLPredictor, at point: CGPoint, drift: Double = 0,
                           weather w: Weather? = nil) -> Prediction {
        let g = GeneratorPlacement(position: point, exhaustAngle: HouseModel.awayExhaustAngle(at: point, from: demo.bounds),
                                   positionUncertaintyMeters: drift)
        return p.predictRooms(house: demo, generator: g, weather: w ?? weather, yearBuilt: year,
                              generatorType: type, generatorSize: size)
    }

    // MARK: - AR drift: the rule

    func testGreenFloorAddsThePositionUncertainty() {
        XCTAssertEqual(SafetyRules.arDriftMeters, 1.0)
        XCTAssertEqual(SafetyRules.greenFloorMeters(positionUncertainty: 0), SafetyRules.greenMinMeters)
        XCTAssertEqual(SafetyRules.greenFloorMeters(positionUncertainty: 1), SafetyRules.greenMinMeters + 1, accuracy: 1e-12)
        XCTAssertEqual(SafetyRules.greenFloorMeters(positionUncertainty: -3), SafetyRules.greenMinMeters)
        XCTAssertEqual(SafetyRules.greenFloorMeters(positionUncertainty: .nan), .infinity)
        let m9 = 3.0
        for d in [6.4, 6.9, 7.39] {
            XCTAssertEqual(CoreMLPredictor.spotLevel(worstPPM: 0.5, distanceToOutline: d, weather: weather, m9: m9,
                                                     featuresInRange: true, positionUncertaintyMeters: 1), .cantTell, "\(d) m in AR")
            XCTAssertEqual(CoreMLPredictor.spotLevel(worstPPM: 0.5, distanceToOutline: d, weather: weather, m9: m9,
                                                     featuresInRange: true), .lower, "\(d) m on the plan")
        }
        XCTAssertEqual(CoreMLPredictor.spotLevel(worstPPM: 0.5, distanceToOutline: 7.4, weather: weather, m9: m9,
                                                 featuresInRange: true, positionUncertaintyMeters: 1), .lower)
        // Red rules unchanged: under 3 ft, and 9 ppm.
        XCTAssertEqual(CoreMLPredictor.spotLevel(worstPPM: 0.5, distanceToOutline: 0.5, weather: weather, m9: m9,
                                                 featuresInRange: true, positionUncertaintyMeters: 1), .higher)
        XCTAssertEqual(CoreMLPredictor.spotLevel(worstPPM: 9, distanceToOutline: 6.9, weather: weather, m9: m9,
                                                 featuresInRange: true, positionUncertaintyMeters: 1), .higher)
        XCTAssertFalse(SafetyRules.arDriftReason.lowercased().contains("safe"))
        XCTAssertTrue(GreenGates.allReasons.contains(SafetyRules.arDriftReason))
    }

    // MARK: - AR drift: the spot answer

    /// An AR-placed spot at 6.9 m is never green; the same spot placed on the plan is decided as before.
    func testARSpotAt6point9MetresIsNeverGreen() throws {
        let r = try rows()
        let b = FixedRowsBuilder(cool: r.cool, hot: r.hot, isHot: { _ in false })
        let p = try predictor(b)
        let at = spot(at: 6.9)
        XCTAssertEqual(demo.distanceToOutline(from: at), 6.9, accuracy: 1e-6)
        let plan = roomsOnly(p, at: at)
        XCTAssertEqual(plan.overall, .lower, "on the plan: 6.9 m is past the 6.4 m floor")
        let ar = roomsOnly(p, at: at, drift: SafetyRules.arDriftMeters)
        XCTAssertEqual(ar.overall, .cantTell)
        XCTAssertFalse(ar.rooms.contains { $0.level == .lower })
        XCTAssertEqual(ar.greenGateReason, SafetyRules.arDriftReason)
        XCTAssertTrue(ar.headline.hasPrefix(SafetyRules.warningLead))
        XCTAssertTrue(ar.headline.contains(SafetyRules.arDriftReason))
        XCTAssertFalse(ar.headline.lowercased().contains("safe"))
        // Same room estimates: only the level changes.
        XCTAssertEqual(ar.rooms.map(\.peakPPM), plan.rooms.map(\.peakPPM))
        // Past 7.4 m an AR spot can be green again.
        XCTAssertEqual(roomsOnly(p, at: spot(at: 7.5), drift: SafetyRules.arDriftMeters).overall, .lower)
        // The whole answer (with the yard map) too; the map itself doesn't depend on the spot.
        var coarse = p
        coarse.zoneStep = 6
        let g = GeneratorPlacement(position: at, exhaustAngle: HouseModel.awayExhaustAngle(at: at, from: demo.bounds),
                                   positionUncertaintyMeters: SafetyRules.arDriftMeters)
        let full = coarse.predict(house: demo, generator: g, weather: weather, mapHours: [weather],
                                  yearBuilt: year, generatorType: type, generatorSize: size)
        XCTAssertNotEqual(full.overall, .lower)
    }

    /// A High-risk spot is the same whether it was placed in AR or on the plan.
    func testARDriftNeverTouchesHighRisk() throws {
        let r = try rows()
        let p = try predictor(FixedRowsBuilder(cool: r.cool, hot: r.hot, isHot: { _ in true }))
        for d in [0.5, 3.0, 6.9, 12.0] {
            let plan = roomsOnly(p, at: spot(at: d))
            let ar = roomsOnly(p, at: spot(at: d), drift: SafetyRules.arDriftMeters)
            XCTAssertEqual(plan.overall, .higher, "\(d) m")
            XCTAssertEqual(ar.overall, .higher, "\(d) m")
            XCTAssertEqual(ar.headline, plan.headline, "\(d) m")
        }
    }

    // MARK: - AR drift: AppState and History

    @MainActor
    func testPlacingInARSetsTheDriftAndAPlanMoveClearsIt() {
        let state = AppState(predictor: FakePredictor(delay: 0.01))
        state.placeGeneratorFromAR(at: CGPoint(x: 3, y: 14), exhaustAngle: 1)
        XCTAssertTrue(state.generatorPlaced)
        XCTAssertEqual(state.generator.positionUncertaintyMeters, SafetyRules.arDriftMeters)
        XCTAssertEqual(state.generator.position, CGPoint(x: 3, y: 14))
        // Turning the exhaust keeps it (the generator is still where AR put it).
        state.generator.exhaustAngle = 2
        XCTAssertEqual(state.generator.positionUncertaintyMeters, SafetyRules.arDriftMeters)
        // Placing it again in AR keeps it too.
        state.placeGeneratorFromAR(at: CGPoint(x: 4, y: 14), exhaustAngle: 1)
        XCTAssertEqual(state.generator.positionUncertaintyMeters, SafetyRules.arDriftMeters)
        // Any move on the plan (or "Try the best spot", which sets a copy) sets it back to 0.
        state.generator.position = CGPoint(x: 5, y: 14)
        XCTAssertEqual(state.generator.positionUncertaintyMeters, 0)
        state.placeGeneratorFromAR(at: CGPoint(x: 4, y: 14), exhaustAngle: 1)
        var g = state.generator
        g.position = CGPoint(x: 6, y: 15)
        state.generator = g
        XCTAssertEqual(state.generator.positionUncertaintyMeters, 0)
    }

    func testHistoryKeepsTheARGreenFloor() {
        let p = Prediction(rooms: [RoomResult(id: UUID(), name: "Bedroom 1", isBedroom: true, peakPPM: 1,
                                              level: .lower, reason: "")],
                           overall: .lower, headline: SafetyRules.lowerHeadline, nearestOpeningMeters: 8,
                           isPlaceholder: false, openingIntensity: [:], zone: [])
        let now = Date()
        func record(_ d: Double, _ u: Double?) -> PredictionRecord {
            PredictionRecord(prediction: p, weather: weather, generatorType: type, usingDemoHouse: false,
                             date: now, source: .tap, distanceToOutline: d, computedAt: now,
                             positionUncertaintyMeters: u)
        }
        XCTAssertEqual(record(6.9, nil).displayLevel(now: now), .lower, "a plan spot at 6.9 m: as before")
        XCTAssertEqual(record(6.9, 0).displayLevel(now: now), .lower)
        XCTAssertNil(record(6.9, 0).positionUncertaintyMeters, "plan spots save nothing new")
        XCTAssertEqual(record(6.9, 1).displayLevel(now: now), .cantTell, "an AR spot at 6.9 m")
        XCTAssertEqual(record(7.4, 1).displayLevel(now: now), .lower)
        XCTAssertEqual(record(7.4, .nan).displayLevel(now: now), .cantTell)
        // Saved and read back (older files without the field still open: nil).
        let enc = JSONEncoder()
        let dec = JSONDecoder()
        for r in [record(6.9, 1), record(6.9, nil), record(7.4, .infinity)] {
            guard let data = try? enc.encode(r), let back = try? dec.decode(PredictionRecord.self, from: data) else {
                return XCTFail("record didn't save")
            }
            XCTAssertEqual(back.positionUncertaintyMeters, r.positionUncertaintyMeters)
            XCTAssertEqual(back.displayLevel(now: now), r.displayLevel(now: now))
        }
    }

    func testWatchedSpotKeepsItsDriftOnlyForTheSameSpot() throws {
        let suite = "GenSpotTests.ardrift.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let g = GeneratorPlacement(position: CGPoint(x: 2, y: 13), exhaustAngle: 0.5,
                                   positionUncertaintyMeters: SafetyRules.arDriftMeters)
        let spot = WatchedSpot(generator: g, generatorType: type, yearBuilt: year, usingDemoHouse: false, house: nil)
        AppState.saveWatchedSpotDrift(g, in: defaults)
        let stored = defaults.array(forKey: AppState.watchedSpotDriftKey) as? [Double]
        XCTAssertEqual(AppState.watchedSpotDrift(stored: stored, spot: spot), SafetyRules.arDriftMeters)
        var moved = g
        moved.position.x += 1
        let other = WatchedSpot(generator: moved, generatorType: type, yearBuilt: year, usingDemoHouse: false, house: nil)
        XCTAssertEqual(AppState.watchedSpotDrift(stored: stored, spot: other), 0)
        XCTAssertEqual(AppState.watchedSpotDrift(stored: nil, spot: spot), 0)
        // A plan spot removes it.
        var plan = g
        plan.positionUncertaintyMeters = 0
        AppState.saveWatchedSpotDrift(plan, in: defaults)
        XCTAssertNil(defaults.object(forKey: AppState.watchedSpotDriftKey))
        XCTAssertTrue(AppState.watchedSpotDriftKey.hasPrefix("heme."), "Delete all my data removes it")
        XCTAssertTrue(HemeLocalData.settingsKeys.contains(AppState.watchedSpotDriftKey))
    }

    // MARK: - Indoor temperature ends: the pure parts

    func testIndoorTempEndsAreTheRangeEnds() {
        let ends = GreenGates.indoorTempEnds(weather)
        let r = RoomFeatures.indoorTempRange(outdoorC: weather.outdoorTempC)
        XCTAssertEqual(ends.map(\.indoorTempC), [r.lo, r.hi])
        XCTAssertTrue(ends.allSatisfy { $0.windSpeed == weather.windSpeed && $0.windFromDegrees == weather.windFromDegrees })
        // Entered by the user: that one is used, no ends.
        var entered = weather
        entered.indoorTempC = 18
        XCTAssertEqual(GreenGates.indoorTempEnds(entered), [])
        // No direction (never green anyway) or a temperature that isn't a number: none.
        var missing = weather
        missing.windDirectionMissing = true
        XCTAssertEqual(GreenGates.indoorTempEnds(missing), [])
        var nan = weather
        nan.outdoorTempC = .nan
        XCTAssertEqual(GreenGates.indoorTempEnds(nan), [])
        // Every hour, duplicates once.
        var warm = weather
        warm.outdoorTempC = 25
        XCTAssertEqual(GreenGates.indoorTempEnds(of: [weather, warm, weather]).count, 4)
        // The combining rule.
        XCTAssertEqual(GreenGates.levelAfterIndoorTempEnds([.lower, .lower]), .lower)
        XCTAssertEqual(GreenGates.levelAfterIndoorTempEnds([.lower, .cantTell]), .cantTell)
        XCTAssertEqual(GreenGates.levelAfterIndoorTempEnds([.cantTell, .higher]), .higher)
        XCTAssertFalse(GreenGates.indoorTempReason.lowercased().contains("safe"))
        XCTAssertTrue(GreenGates.allReasons.contains(GreenGates.indoorTempReason))
    }

    // MARK: - Indoor temperature ends: the predictor

    /// Only the high-end indoor temperature gives high CO: never green, and High risk (that end
    /// reaches 9 ppm, so the worst is taken), for the spot and for every yard square.
    func testOnlyTheHighEndHighIsNeverGreen() throws {
        let r = try rows()
        let hi = RoomFeatures.indoorTempRange(outdoorC: weather.outdoorTempC).hi
        let b = FixedRowsBuilder(cool: r.cool, hot: r.hot, isHot: { $0.indoorTempC == hi })
        let p = try predictor(b, zoneStep: 6)
        let at = spot(at: 10)
        let spotOnly = roomsOnly(p, at: at)
        XCTAssertEqual(spotOnly.overall, .higher)
        XCTAssertFalse(spotOnly.rooms.contains { $0.level == .lower })
        XCTAssertTrue(spotOnly.rooms.contains { $0.level == .higher })
        XCTAssertTrue(spotOnly.headline.hasPrefix("High risk"))
        XCTAssertGreaterThan(b.endCalls, 0)

        let g = GeneratorPlacement(position: at, exhaustAngle: HouseModel.awayExhaustAngle(at: at, from: demo.bounds))
        let full = p.predict(house: demo, generator: g, weather: weather, mapHours: [weather],
                             yearBuilt: year, generatorType: type, generatorSize: size)
        XCTAssertEqual(full.overall, .higher)
        XCTAssertFalse(full.zone.isEmpty)
        XCTAssertFalse(full.zone.contains { $0.level == .lower }, "no yard square stays green")

        // An end that is out of the trained range (Warning, not red) gives Warning with the reason.
        // (Inside colder than outside: the range policy blocks Lower on f_temp_diff_c.)
        var odd = r.cool
        for i in odd.indices { odd[i]["f_temp_diff_c"] = -10 }
        XCTAssertFalse(odd.allSatisfy { try! model().coModel.allowsLower($0) })
        let w = try predictor(FixedRowsBuilder(cool: r.cool, hot: odd, isHot: { $0.indoorTempC == hi }))
        let warn = roomsOnly(w, at: at)
        if warn.overall != .higher {     // the trees may still put that row at 9 ppm or more
            XCTAssertEqual(warn.overall, .cantTell)
            XCTAssertEqual(warn.greenGateReason, GreenGates.indoorTempReason)
            XCTAssertTrue(warn.headline.contains(GreenGates.indoorTempReason))
        }
    }

    /// Every forecast hour: only the second hour's high end is high, so the forecast answer (the
    /// worst hour) is never green, and High risk.
    func testEachForecastHourChecksItsEnds() throws {
        let r = try rows()
        var later = weather
        later.outdoorTempC = 10
        let hi = RoomFeatures.indoorTempRange(outdoorC: later.outdoorTempC).hi
        let b = FixedRowsBuilder(cool: r.cool, hot: r.hot,
                                 isHot: { $0.outdoorTempC == later.outdoorTempC && $0.indoorTempC == hi })
        let p = try predictor(b, zoneStep: 6)
        let at = spot(at: 10)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let job = PredictionJob(house: demo,
                                generator: GeneratorPlacement(position: at, exhaustAngle: HouseModel.awayExhaustAngle(at: at, from: demo.bounds)),
                                weather: weather,
                                forecastHours: [(start: start, weather: weather),
                                                (start: start.addingTimeInterval(3600), weather: later)],
                                yearBuilt: year, generatorType: type, generatorSize: size)
        let out = try XCTUnwrap(PredictionWorkflow.compute(job, with: p, isCurrent: { true }))
        XCTAssertEqual(out.answer.overall, .higher)
        XCTAssertEqual(out.weather.outdoorTempC, later.outdoorTempC)
        XCTAssertFalse(out.answer.zone.contains { $0.level == .lower })
    }

    /// Both ends low: exactly the answer as with the middle indoor temperature entered by hand
    /// (spot, rooms and yard map), and 2 extra runs per hour for the green spot.
    func testBothEndsLowGivesTheSameAnswer() throws {
        let r = try rows()
        let b = FixedRowsBuilder(cool: r.cool, hot: r.hot, isHot: { _ in false })
        let p = try predictor(b, zoneStep: 6)
        let at = spot(at: 10)
        let g = GeneratorPlacement(position: at, exhaustAngle: HouseModel.awayExhaustAngle(at: at, from: demo.bounds))
        var entered = weather
        entered.indoorTempC = RoomFeatures.defaultIndoorC(outdoorC: weather.outdoorTempC)
        let a = p.predict(house: demo, generator: g, weather: weather, mapHours: [weather],
                          yearBuilt: year, generatorType: type, generatorSize: size)
        let e = try predictor(FixedRowsBuilder(cool: r.cool, hot: r.hot, isHot: { _ in false }), zoneStep: 6)
            .predict(house: demo, generator: g, weather: entered, mapHours: [entered],
                     yearBuilt: year, generatorType: type, generatorSize: size)
        XCTAssertEqual(a.overall, .lower)
        XCTAssertEqual(a.overall, e.overall)
        XCTAssertEqual(a.headline, e.headline)
        XCTAssertNil(a.greenGateReason)
        XCTAssertEqual(a.rooms.map(\.peakPPM), e.rooms.map(\.peakPPM))
        XCTAssertEqual(a.rooms.map(\.level), e.rooms.map(\.level))
        XCTAssertEqual(a.zone.map(\.level), e.zone.map(\.level))
        XCTAssertTrue(a.zone.contains { $0.level == .lower })

        let spotRuns = FixedRowsBuilder(cool: r.cool, hot: r.hot, isHot: { _ in false })
        _ = roomsOnly(try predictor(spotRuns), at: at)
        XCTAssertEqual(spotRuns.endCalls, 2, "one hour: the low and the high end, once each")
    }

    /// No extra model runs for spots that aren't green anyway (too close, or High risk), nor when
    /// the user entered an indoor temperature (that one is used, and green stays green).
    func testNoExtraRunsForNonGreenOrEnteredTemperature() throws {
        let r = try rows()
        let hi = RoomFeatures.indoorTempRange(outdoorC: weather.outdoorTempC).hi
        let hotAtEnd: (Weather) -> Bool = { $0.indoorTempC == hi }

        let close = FixedRowsBuilder(cool: r.cool, hot: r.hot, isHot: hotAtEnd)
        XCTAssertEqual(roomsOnly(try predictor(close), at: spot(at: 5)).overall, .cantTell)   // under 6.4 m
        XCTAssertEqual(close.endCalls, 0)

        let ar = FixedRowsBuilder(cool: r.cool, hot: r.hot, isHot: hotAtEnd)
        XCTAssertEqual(roomsOnly(try predictor(ar), at: spot(at: 6.9), drift: SafetyRules.arDriftMeters).overall, .cantTell)
        XCTAssertEqual(ar.endCalls, 0)

        let red = FixedRowsBuilder(cool: r.hot, hot: r.hot, isHot: { _ in true })
        XCTAssertEqual(roomsOnly(try predictor(red), at: spot(at: 10)).overall, .higher)
        XCTAssertEqual(red.endCalls, 0)

        let typed = FixedRowsBuilder(cool: r.cool, hot: r.hot, isHot: { $0.indoorTempC == hi })
        var entered = weather
        entered.indoorTempC = 15
        XCTAssertEqual(roomsOnly(try predictor(typed), at: spot(at: 10), weather: entered).overall, .lower)
        XCTAssertTrue(typed.asked.allSatisfy { $0.indoorTempC == 15 }, "only the entered temperature is used")
    }
}
