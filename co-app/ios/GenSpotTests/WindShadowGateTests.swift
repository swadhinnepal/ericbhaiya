import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// WindShadowGateTests.swift
//
// The wind-shadow check (Services/WindShadowGate.swift, used by CoreMLPredictor): a spot is kept
// from Lower risk when the wind is at least 0.5 m/s, the generator is downwind of every room and a
// window or door is open. Caution only: it may turn Lower risk into Warning and nothing else.
// Evidence and limits: co-app/model/validation/wind_shadow/ (post-hoc, simulation only).
//   1. the truth table of WindShadowGate.blocks
//   2. the words (never "safe"; the headline goes through GreenGates.headline)
//   3. the flag equals the Python definition (eval_wind_shadow.py) on the parity cases' own rows
//   4. on every parity case the level with the check is the level without it, or Warning where it
//      was Lower risk; High risk is identical
//   5. the real predictor, with and without the check on the SAME model numbers (see
//      ShadowBlindBuilder): spot, rooms and yard map only lose green, red is identical, the reason
//      is named only where the spot would be Lower risk without the check
//   6. the yard map has no green square where the check blocks
//   7. a twin house with the window closed still gets Lower risk where the open one gets Warning
//   8. the check never hides a High risk that an indoor-temperature end gives (spot and yard map)
// The model tests are skipped if the model can't be loaded (as in CoreMLParityTests). Nothing
// here reads or writes the user's files or settings.

/// The app's own feature rows with the wind-shadow check switched off and the model's numbers
/// unchanged: a house with exactly ONE open window has f_house_n_open_win = 1.0, and this builder
/// hands over the next number below 1.0 instead. The model rounds every input to a 32-bit Float
/// first (GenSpotCOModel.logPeak), and that rounds back to exactly 1.0, so every estimate is the
/// same; WindShadowGate reads the row itself and sees "less than 1 open". So a predictor with this
/// builder is the predictor "without the check", for houses with one open window.
struct ShadowBlindBuilder: RoomFeatureBuilding {
    func builder(for house: HouseModel, yearBuilt: YearBuilt) -> (GeneratorPlacement, Weather) -> [[String: Double]] {
        let real = FeatureBuilder().builder(for: house, yearBuilt: yearBuilt)
        return { g, w in
            real(g, w).map { row in
                var r = row
                if r[WindShadowGate.openKey] == 1.0 { r[WindShadowGate.openKey] = (1.0).nextDown }
                return r
            }
        }
    }
}

final class WindShadowGateTests: XCTestCase {

    // MARK: - Helpers

    private func row(wind: Double?, downwind: Double?, open: Double?) -> [String: Double] {
        var r: [String: Double] = ["f_gen_dist_house_m": 9, "f_temp_diff_c": 2]
        if let wind = wind { r["f_wind_speed_ms"] = wind }
        if let downwind = downwind { r["f_gen_downwind_room"] = downwind }
        if let open = open { r["f_house_n_open_win"] = open }
        return r
    }

    /// Two rooms, both upwind of the generator (generator downwind of both).
    private func rows(wind: Double? = 3, downwind: [Double?] = [-0.9, -0.4], open: Double? = 2) -> [[String: Double]] {
        downwind.map { row(wind: wind, downwind: $0, open: open) }
    }

    private static let predictor: Result<CoreMLPredictor, Error> = CoreMLParityTests.predictor.map { $0.0 }

    private func model() throws -> CoreMLPredictor {
        do { return try Self.predictor.get() } catch {
            throw XCTSkip("GenSpotCO model not available: \(error)")
        }
    }

    private let year = YearBuilt.y1980to2000
    private let type = GeneratorType.conventional

    /// The demo house with one window open (bedroom 1's west window, confirmed as marked), and
    /// north measured to 5 degrees so the wind band is narrow enough for some green to exist.
    private func oneWindowOpen() -> HouseModel {
        var h = HouseModel.demo
        h.openings[1].isOpen = true
        h.openings[1].openArea = 0.3
        h.openingsConfirmedOpenIDs = h.markedOpenOutsideIDs
        h.northSource = .trueNorth
        h.northAccuracyDeg = 5
        return h
    }

    /// The same house with that window closed again.
    private func allClosed() -> HouseModel {
        var h = oneWindowOpen()
        h.openings[1].isOpen = false
        h.openings[1].openArea = 0
        h.openingsConfirmedOpenIDs = h.markedOpenOutsideIDs
        return h
    }

    private func placement(_ p: CGPoint, _ h: HouseModel) -> GeneratorPlacement {
        GeneratorPlacement(position: p, exhaustAngle: HouseModel.awayExhaustAngle(at: p, from: h.bounds))
    }

    /// Spots on rings around the house: 8 directions at 7.5, 10, 14 and 19 m from the outline box.
    private func ringSpots(_ h: HouseModel) -> [CGPoint] {
        let b = h.buildingBounds
        var out: [CGPoint] = []
        for d in [7.5, 10.0, 14.0, 19.0] {
            let x0 = Double(b.minX) - d, x1 = Double(b.maxX) + d, xm = Double(b.midX)
            let y0 = Double(b.minY) - d, y1 = Double(b.maxY) + d, ym = Double(b.midY)
            out += [CGPoint(x: xm, y: y1), CGPoint(x: xm, y: y0), CGPoint(x: x0, y: ym), CGPoint(x: x1, y: ym),
                    CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y0), CGPoint(x: x0, y: y1), CGPoint(x: x1, y: y1)]
        }
        return out
    }

    // MARK: - 1. Truth table

    func testBlocksOnlyWhenAllThreeConditionsHold() {
        XCTAssertTrue(WindShadowGate.blocks(rows: rows()), "wind 3 m/s, downwind of every room, 2 open")

        // calm wind
        XCTAssertFalse(WindShadowGate.blocks(rows: rows(wind: 0)))
        XCTAssertFalse(WindShadowGate.blocks(rows: rows(wind: 0.49)))
        XCTAssertFalse(WindShadowGate.blocks(rows: rows(wind: (0.5).nextDown)))
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(wind: 0.5)), "0.5 m/s itself counts as wind")
        XCTAssertEqual(WindShadowGate.minWindMS, 0.5)

        // no opening open
        XCTAssertFalse(WindShadowGate.blocks(rows: rows(open: 0)))
        XCTAssertFalse(WindShadowGate.blocks(rows: rows(open: (1.0).nextDown)))
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(open: 1)), "one open window is enough")
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(open: 6)))

        // one room downwind of the generator: the generator is not in the house's wind shadow
        XCTAssertFalse(WindShadowGate.blocks(rows: rows(downwind: [-0.9, 0.2])))
        XCTAssertFalse(WindShadowGate.blocks(rows: rows(downwind: [0.01, -1, -1])))
        XCTAssertFalse(WindShadowGate.blocks(rows: rows(downwind: [1, 1])))
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(downwind: [-1, 0])), "exactly crosswind counts as not downwind")
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(downwind: [-0.0])))
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(downwind: [-0.8])), "a one-room house")

        // two conditions out of three are never enough
        XCTAssertFalse(WindShadowGate.blocks(rows: rows(wind: 0.2, downwind: [-1], open: 3)))
        XCTAssertFalse(WindShadowGate.blocks(rows: rows(wind: 5, downwind: [0.5], open: 3)))
        XCTAssertFalse(WindShadowGate.blocks(rows: rows(wind: 5, downwind: [-1], open: 0)))
    }

    func testEmptyRowsDoNotBlock() {
        XCTAssertFalse(WindShadowGate.blocks(rows: []))
    }

    /// A value the check needs that is missing or not a real number: it can't rule the pattern
    /// out, so it blocks. (The model refuses such rows anyway, so no answer is green with them.)
    func testMissingOrBrokenValueBlocks() {
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(wind: nil)))
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(downwind: [-1, nil])))
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(open: nil)))
        XCTAssertTrue(WindShadowGate.blocks(rows: [[:]]))
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(wind: .nan)))
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(wind: 0, downwind: [.nan])))
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(wind: 0, open: .infinity)))
        // Even when another condition already fails for the rows that can be read.
        XCTAssertTrue(WindShadowGate.blocks(rows: rows(wind: 0, downwind: [0.9, nil], open: 0)))
    }

    // MARK: - 2. Words

    func testReasonWords() {
        XCTAssertEqual(WindShadowGate.reason,
                       "The generator is downwind of the house with a window or door open. In tests like this Heme's estimate was far too low, so it shows Warning.")
        let headline = GreenGates.headline(reason: WindShadowGate.reason, distanceToOutline: 9)
        XCTAssertTrue(headline.hasPrefix(SafetyRules.warningLead))
        XCTAssertTrue(headline.contains(WindShadowGate.reason))
        for text in [WindShadowGate.reason, headline,
                     GreenGates.headline(reason: WindShadowGate.reason, distanceToOutline: 3)] {
            XCTAssertFalse(text.lowercased().contains("safe"), text)
            XCTAssertFalse(text.contains("  "), text)
        }
    }

    // MARK: - 3. The flag is the Python definition

    /// eval_wind_shadow.py: blocks = wind >= 0.5 and max(f_gen_downwind_room) <= 0 and
    /// f_house_n_open_win >= 1, on the spot's own feature rows. Worked out here straight from the
    /// reference file's numbers (by column), then compared with WindShadowGate on the same rows.
    func testFlagMatchesThePythonDefinitionOnParityCases() throws {
        let d = try CoreMLParityTests.cases.get()
        let iw = try XCTUnwrap(d.featureNames.firstIndex(of: "f_wind_speed_ms"))
        let id = try XCTUnwrap(d.featureNames.firstIndex(of: "f_gen_downwind_room"))
        let io = try XCTUnwrap(d.featureNames.firstIndex(of: "f_house_n_open_win"))
        var flagged = 0
        for c in d.houseCases {
            let m = c.expected.features
            let wind = m.map { $0[iw] }.max() ?? 0
            let down = m.map { $0[id] }.max() ?? 1
            let open = m.map { $0[io] }.max() ?? 0
            let python = wind >= 0.5 && down <= 0 && open >= 1
            let rs = m.map { Dictionary(uniqueKeysWithValues: zip(d.featureNames, $0)) }
            XCTAssertEqual(WindShadowGate.blocks(rows: rs), python, c.name)
            if python { flagged += 1 }
        }
        // Counted with Python on the same file (model_parity_cases.json, 64 house cases).
        XCTAssertEqual(d.houseCases.count, 64)
        XCTAssertEqual(flagged, 8)
    }

    // MARK: - 4. Parity cases: only green can change

    /// For every reference case and three generator rates: the level with the check (the same
    /// rule, with the check able to take Lower risk away) is the level without it, or Warning
    /// where it was Lower risk. High risk and Warning never change.
    func testParityCasesOnlyLoseGreen() throws {
        let m = try model().coModel
        let d = try CoreMLParityTests.cases.get()
        var lost = 0, kept = 0, red = 0, yellow = 0
        for c in d.houseCases {
            let o = c.modelOutputs
            let rs = c.expected.features.map { Dictionary(uniqueKeysWithValues: zip(d.featureNames, $0)) }
            let logs = try m.logPeak(rows: rs)
            let inRange = rs.allSatisfy { m.allowsLower($0) }
            let blocks = WindShadowGate.blocks(rows: rs)
            let w = Weather(windSpeed: o.windSpeedMS, windFromDegrees: 0, outdoorTempC: 0)
            for q in [3.0, 1.0, 0.15] {
                let ppms = logs.map { m.ppm(fromLog: $0, kgPerHour: q) }
                let m9 = m.multiplier(m.m9, kgPerHour: q)
                let without = CoreMLPredictor.spotLevel(roomPPMs: ppms, distanceToOutline: o.distanceToOutlineM,
                                                        weather: w, m9: m9, featuresInRange: inRange)
                let with = CoreMLPredictor.spotLevel(roomPPMs: ppms, distanceToOutline: o.distanceToOutlineM,
                                                     weather: w, m9: m9, featuresInRange: inRange && !blocks)
                switch without {
                case .higher:
                    XCTAssertEqual(with, .higher, "\(c.name) @\(q): red must not change")
                    red += 1
                case .cantTell:
                    XCTAssertEqual(with, .cantTell, "\(c.name) @\(q)")
                    yellow += 1
                case .lower:
                    XCTAssertEqual(with, blocks ? .cantTell : .lower, "\(c.name) @\(q)")
                    if blocks { lost += 1 } else { kept += 1 }
                }
                XCTAssertEqual(with == .higher, without == .higher, "\(c.name) @\(q)")
            }
        }
        // The file exercises every branch, so this can't pass by having nothing to check.
        XCTAssertGreaterThan(lost, 0, "no Lower risk case in the wind shadow")
        XCTAssertGreaterThan(kept, 0, "no Lower risk case outside the wind shadow")
        XCTAssertGreaterThan(red, 0)
        XCTAssertGreaterThan(yellow, 0)
    }

    // MARK: - 5. The real predictor, with and without the check

    /// The blind builder really is "the same model numbers, check off".
    func testBlindBuilderKeepsTheModelsNumbers() throws {
        let m = try model()
        let h = oneWindowOpen()
        let w = Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: 12, indoorTempC: 18)
        // The plan's y axis points down the screen: with north at the top, south of the house is +y.
        let g = placement(CGPoint(x: 0, y: 4.9 + 10), h)
        let real = FeatureBuilder().builder(for: h, yearBuilt: year)(g, w)
        let blind = ShadowBlindBuilder().builder(for: h, yearBuilt: year)(g, w)
        XCTAssertEqual(real.count, h.rooms.count)
        XCTAssertEqual(real.first?[WindShadowGate.openKey], 1.0, "this house has exactly one open window")
        XCTAssertTrue(WindShadowGate.blocks(rows: real), "wind from the north, generator south of the house")
        XCTAssertFalse(WindShadowGate.blocks(rows: blind))
        XCTAssertEqual(try m.coModel.logPeak(rows: real), try m.coModel.logPeak(rows: blind))
        XCTAssertEqual(real.map { m.coModel.allowsLower($0) }, blind.map { m.coModel.allowsLower($0) })
    }

    /// Spot by spot, with the indoor temperature entered and not entered (gate 6 on), for winds
    /// from four sides and a calm one: the answer with the check is the answer without it, except
    /// that Lower risk can become Warning, and then the reason is WindShadowGate.reason.
    func testSpotOnlyLosesGreenAndRedIsIdentical() throws {
        let with = try model()
        let without = CoreMLPredictor(coModel: with.coModel, featureBuilder: ShadowBlindBuilder())
        let h = oneWindowOpen()
        var lost = 0, kept = 0, red = 0
        var weathers: [Weather] = []
        for from in [0.0, 90, 180, 270] {
            weathers.append(Weather(windSpeed: 3, windFromDegrees: from, outdoorTempC: 12, indoorTempC: 18))
            weathers.append(Weather(windSpeed: 2, windFromDegrees: from, outdoorTempC: 24))
        }
        weathers.append(Weather(windSpeed: 0.3, windFromDegrees: 0, outdoorTempC: 12, indoorTempC: 18))
        for size in [GeneratorSize.unknown, .small] {
            for w in weathers {
                for p in ringSpots(h) {
                    let g = placement(p, h)
                    let a = with.predictRooms(house: h, generator: g, weather: w, yearBuilt: year,
                                              generatorType: type, generatorSize: size)
                    let b = without.predictRooms(house: h, generator: g, weather: w, yearBuilt: year,
                                                 generatorType: type, generatorSize: size)
                    let tag = "spot \(p), wind \(w.windSpeed) from \(w.windFromDegrees), \(size.rawValue)"
                    XCTAssertFalse(a.didNotRun || b.didNotRun, tag)
                    // Same model numbers.
                    XCTAssertEqual(a.rooms.map(\.peakPPM).sorted(), b.rooms.map(\.peakPPM).sorted(), tag)
                    // Red identical: the spot and every room.
                    XCTAssertEqual(a.overall == .higher, b.overall == .higher, tag)
                    XCTAssertEqual(Set(a.rooms.filter { $0.level == .higher }.map(\.id)),
                                   Set(b.rooms.filter { $0.level == .higher }.map(\.id)), tag)
                    if b.overall == .higher { red += 1 }
                    if a.overall == b.overall {
                        // Nothing changed: the same words and the same (older) reason.
                        XCTAssertEqual(a.headline, b.headline, tag)
                        XCTAssertEqual(a.greenGateReason, b.greenGateReason, tag)
                        XCTAssertNotEqual(a.greenGateReason, WindShadowGate.reason, tag)
                        if a.overall == .lower { kept += 1 }
                    } else {
                        // The only change allowed: Lower risk became Warning, with this reason.
                        XCTAssertEqual(b.overall, .lower, tag)
                        XCTAssertEqual(a.overall, .cantTell, tag)
                        XCTAssertEqual(a.greenGateReason, WindShadowGate.reason, tag)
                        XCTAssertEqual(a.headline, WindShadowGate.headline(
                                           distanceToOutline: h.distanceToOutline(from: p)), tag)
                        XCTAssertFalse(a.rooms.contains { $0.level == .lower }, tag)
                        XCTAssertFalse(a.headline.lowercased().contains("safe"), tag)
                        lost += 1
                    }
                    if w.windSpeed < WindShadowGate.minWindMS {
                        XCTAssertEqual(a.overall, b.overall, "calm wind: the check never acts. \(tag)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(lost, 0, "no spot lost Lower risk to the check: the test checked nothing")
        XCTAssertGreaterThan(kept, 0, "no spot kept Lower risk")
        XCTAssertGreaterThan(red, 0, "no High risk spot checked")
    }

    // MARK: - 6. The yard map

    /// The yard map over two forecast hours (winds from opposite sides): square by square it only
    /// loses green against the map without the check, red is identical, and no green square is
    /// left where the check blocks in either hour.
    func testYardMapOnlyLosesGreenAndHasNoGreenWhereTheCheckBlocks() throws {
        let with = try model()
        let without = CoreMLPredictor(coModel: with.coModel, featureBuilder: ShadowBlindBuilder())
        let h = oneWindowOpen()
        let rowsFor = FeatureBuilder().builder(for: h, yearBuilt: year)
        let hourSets: [[Weather]] = [
            [Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: 12, indoorTempC: 18)],
            [Weather(windSpeed: 2, windFromDegrees: 90, outdoorTempC: 24)],                    // gate 6 on
            [Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: 12, indoorTempC: 18),
             Weather(windSpeed: 3, windFromDegrees: 180, outdoorTempC: 12, indoorTempC: 18)],
        ]
        var lost = 0, kept = 0, red = 0
        for hours in hourSets {
            let g = placement(CGPoint(x: 0, y: 4.9 + 12), h)
            let a = with.predict(house: h, generator: g, weather: hours[0], mapHours: hours, yearBuilt: year,
                                 generatorType: type, generatorSize: .small)
            let b = without.predict(house: h, generator: g, weather: hours[0], mapHours: hours, yearBuilt: year,
                                    generatorType: type, generatorSize: .small)
            XCTAssertFalse(a.zone.isEmpty)
            XCTAssertEqual(a.zone.count, b.zone.count)
            XCTAssertEqual(a.zoneHours, hours.count)
            for (x, y) in zip(a.zone, b.zone) {
                XCTAssertEqual(x.center, y.center)
                XCTAssertEqual(x.level == .higher, y.level == .higher, "red square changed at \(x.center)")
                if y.level == .higher { red += 1 }
                let blocks = hours.contains { WindShadowGate.blocks(rows: rowsFor(placement(x.center, h), $0)) }
                switch (y.level, x.level) {
                case (.lower, .lower):
                    XCTAssertFalse(blocks, "green square at \(x.center) where the check blocks")
                    kept += 1
                case (.lower, .cantTell):
                    lost += 1                       // by the check at an hour, or at a turned wind
                default:
                    XCTAssertEqual(x.level, y.level, "square \(x.center) changed other than green to Warning")
                }
                if blocks { XCTAssertNotEqual(x.level, .lower, "green square at \(x.center) where the check blocks") }
            }
        }
        XCTAssertGreaterThan(lost, 0, "no square lost green to the check: the test checked nothing")
        XCTAssertGreaterThan(kept, 0, "no square kept green")
        XCTAssertGreaterThan(red, 0)
    }

    // MARK: - 7. The twin with the window closed

    /// The same spots, wind and house: with one window open and the generator in the wind shadow
    /// the answer is Warning with the wind-shadow reason (and would be Lower risk without the
    /// check); with that window closed (nothing open, so the check has nothing to say) it is
    /// still Lower risk.
    func testClosedWindowTwinStillGetsLowerRisk() throws {
        let m = try model()
        let blind = CoreMLPredictor(coModel: m.coModel, featureBuilder: ShadowBlindBuilder())
        let open = oneWindowOpen(), closed = allClosed()
        // Wind from the north; the spots are south of the house (+y), 14 and 19 m from its outline box.
        let w = Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: 12, indoorTempC: 18)
        for p in [CGPoint(x: 0, y: 18.9), CGPoint(x: 0, y: 23.9), CGPoint(x: -17.5, y: 14.9), CGPoint(x: 17.5, y: 14.9)] {
            let g = placement(p, open)
            XCTAssertGreaterThanOrEqual(open.distanceToOutline(from: p), SafetyRules.greenMinMeters)
            XCTAssertTrue(WindShadowGate.blocks(rows: FeatureBuilder().builder(for: open, yearBuilt: year)(g, w)), "spot \(p)")
            let would = blind.predictRooms(house: open, generator: g, weather: w, yearBuilt: year,
                                           generatorType: type, generatorSize: .small)
            XCTAssertEqual(would.overall, .lower, "without the check, spot \(p)")
            let a = m.predictRooms(house: open, generator: g, weather: w, yearBuilt: year,
                                   generatorType: type, generatorSize: .small)
            XCTAssertEqual(a.overall, .cantTell, "window open, spot \(p)")
            XCTAssertEqual(a.greenGateReason, WindShadowGate.reason, "spot \(p)")
            XCTAssertTrue(a.headline.contains(WindShadowGate.reason), "spot \(p)")
            XCTAssertFalse(a.rooms.contains { $0.level == .lower }, "spot \(p)")
            XCTAssertFalse(WindShadowGate.blocks(rows: FeatureBuilder().builder(for: closed, yearBuilt: year)(g, w)),
                           "nothing open: the check does not block")
            let t = m.predictRooms(house: closed, generator: g, weather: w, yearBuilt: year,
                                   generatorType: type, generatorSize: .small)
            XCTAssertEqual(t.overall, .lower, "window closed, spot \(p): \(t.headline)")
            XCTAssertNil(t.greenGateReason, "spot \(p)")
        }
    }

    // MARK: - 8. The check never hides a High risk

    /// With no indoor temperature entered, a spot or square that is Lower risk must also be
    /// worked out at both ends of the indoor range, and an end at the red line makes it High risk
    /// (gate 6). The wind-shadow check comes after that, so it must never turn such a High risk
    /// into Warning. Fixed rows: `cool` rows (Lower risk, in the wind shadow, one window open) for
    /// every weather except the warm end of the indoor range, which gets `hot` rows.
    func testWindShadowNeverHidesAnIndoorTemperatureEndThatIsHighRisk() throws {
        let m = try model()
        let h = oneWindowOpen()
        let make = FeatureBuilder().builder(for: h, yearBuilt: year)
        let q = Emission.coKgPerHour(type: type, size: .small)
        let m9 = m.coModel.multiplier(m.coModel.m9, kgPerHour: q)
        func worst(_ rows: [[String: Double]]) throws -> Double {
            try m.coModel.logPeak(rows: rows).map { m.coModel.ppm(fromLog: $0, kgPerHour: q) }.max() ?? 0
        }
        // cool: 19 m south of the house with the wind from the north (the wind shadow).
        let entered = Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: 12, indoorTempC: 18)
        let cool = make(placement(CGPoint(x: 0, y: 23.9), h), entered)
        // hot: 1.2 m from the wall on the upwind side, exhaust pointed at the house.
        let near = CGPoint(x: 0, y: -4.9 - 1.2)
        let hot = make(GeneratorPlacement(position: near,
                                          exhaustAngle: HouseModel.awayExhaustAngle(at: near, from: h.bounds) + .pi), entered)
        XCTAssertTrue(WindShadowGate.blocks(rows: cool))
        XCTAssertTrue(cool.allSatisfy { m.coModel.allowsLower($0) })
        XCTAssertLessThan(try worst(cool) * m9, SafetyRules.lowerPPM)
        XCTAssertGreaterThanOrEqual(try worst(hot), SafetyRules.redLinePPM)

        let notEntered = Weather(windSpeed: 3, windFromDegrees: 0, outdoorTempC: 12)
        let ends = GreenGates.indoorTempEnds(notEntered)
        XCTAssertEqual(ends.count, 2)
        let warmEnd = try XCTUnwrap(ends.last?.indoorTempC)
        let blindCool = cool.map { row -> [String: Double] in
            var r = row
            r[WindShadowGate.openKey] = (1.0).nextDown
            return r
        }
        XCTAssertFalse(WindShadowGate.blocks(rows: blindCool))
        var with = CoreMLPredictor(coModel: m.coModel, featureBuilder:
            FixedRowsBuilder(cool: cool, hot: hot, isHot: { $0.indoorTempC == warmEnd }))
        var without = CoreMLPredictor(coModel: m.coModel, featureBuilder:
            FixedRowsBuilder(cool: blindCool, hot: hot, isHot: { $0.indoorTempC == warmEnd }))
        with.zoneStep = 3
        without.zoneStep = 3
        let g = placement(CGPoint(x: 0, y: 4.9 + 12), h)
        let a = with.predict(house: h, generator: g, weather: notEntered, mapHours: [notEntered], yearBuilt: year,
                             generatorType: type, generatorSize: .small)
        let b = without.predict(house: h, generator: g, weather: notEntered, mapHours: [notEntered], yearBuilt: year,
                                generatorType: type, generatorSize: .small)
        // The spot: High risk without the check, and still High risk with it, in the same words.
        XCTAssertEqual(b.overall, .higher)
        XCTAssertEqual(a.overall, .higher)
        XCTAssertEqual(a.headline, b.headline)
        XCTAssertEqual(Set(a.rooms.filter { $0.level == .higher }.map(\.id)),
                       Set(b.rooms.filter { $0.level == .higher }.map(\.id)))
        // The map: every square that is red without the check is red with it.
        XCTAssertFalse(a.zone.isEmpty)
        XCTAssertEqual(a.zone.count, b.zone.count)
        var redPastTheFloor = 0
        for (x, y) in zip(a.zone, b.zone) {
            XCTAssertEqual(x.level == .higher, y.level == .higher, "red square changed at \(x.center)")
            XCTAssertNotEqual(x.level, .lower)
            if y.level == .higher, h.distanceToOutline(from: y.center) >= SafetyRules.greenMinMeters { redPastTheFloor += 1 }
        }
        XCTAssertGreaterThan(redPastTheFloor, 0, "no square was made High risk by the warm end: the test checked nothing")
    }
}
