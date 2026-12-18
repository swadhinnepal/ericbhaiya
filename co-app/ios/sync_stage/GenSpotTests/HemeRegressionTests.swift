import XCTest
import CoreML
@testable import GenSpot

// Independent app regression cases. The house and forecasts are synthetic fixtures.
// These tests check implementation behavior. They do not estimate accuracy on unseen houses.
//
// Written on eric's Mac (Dec 17-18) against the older code, then merged into the cloud master
// (Dec 18). Assertions changed ONLY where a rule has since changed on purpose, each marked
// "MERGE:" below: red now starts at SafetyRules.redLinePPM (3 ppm on the middle estimate), green
// needs SafetyRules.greenMinMeters (6.4 m; 7.4 m for an AR spot), predictions now run off the main
// thread (the AppState tests wait for them), and History needs a saved outline distance.
final class HemeRegressionTests: XCTestCase {
    private let house = HouseModel.demo
    private let site = GeneratorPlacement(position: CGPoint(x: -0.75, y: 10.4), exhaustAngle: .pi / 2)
    private let wind = Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 2)
    private let far = GeneratorPlacement(position: CGPoint(x: -16.038, y: -13.438),
                                         exhaustAngle: atan2(-13.438, -16.038))
    private let catalog = GeneratorCatalog.shared

    private func level(_ ppm: Double, _ metres: Double, margin: Double = 67.774,
                       speed: Double = 2, inRange: Bool = true) -> RiskLevel {
        var weather = wind
        weather.windSpeed = speed
        return CoreMLPredictor.spotLevel(worstPPM: ppm, distanceToOutline: metres,
                                        weather: weather, m9: margin, featuresInRange: inRange)
    }

    func testThreeFootBoundary() {
        XCTAssertEqual(level(0, 0.91), .higher)
        XCTAssertEqual(level(0, 0.9144.nextDown), .higher)
        XCTAssertEqual(level(0, 0.9144), .cantTell)
    }

    func testTwentyFootBoundary() {
        XCTAssertEqual(level(0.05, 6.096), .cantTell)
        XCTAssertEqual(level(0.05, 6.1.nextDown), .cantTell)
        // MERGE: was .lower at 6.1 m. Green now needs SafetyRules.greenMinMeters (20 ft + 0.3 m wall).
        XCTAssertEqual(level(0.05, 6.1), .cantTell)
        XCTAssertEqual(level(0.05, SafetyRules.greenMinMeters.nextDown), .cantTell)
        XCTAssertEqual(level(0.05, SafetyRules.greenMinMeters), .lower)
    }

    func testRedUsesUnscaledNinePPM() {
        // MERGE: was .cantTell just under 9 ppm. Red now starts at SafetyRules.redLinePPM (3 ppm on
        // the middle estimate, unscaled by m9); 9 ppm stays red.
        XCTAssertEqual(SafetyRules.redLinePPM, 3)
        XCTAssertEqual(level(SafetyRules.redLinePPM.nextDown, 7), .cantTell)
        XCTAssertEqual(level(SafetyRules.redLinePPM, 7), .higher)
        XCTAssertEqual(level(9.0.nextDown, 7), .higher)
        XCTAssertEqual(level(9, 7), .higher)
        XCTAssertEqual(level(1, 7), .cantTell)
    }

    func testMarginMustBeStrictlyBelowNine() {
        XCTAssertEqual(level(1, 7, margin: 9), .cantTell)
        XCTAssertEqual(level(1, 7, margin: 9.0.nextDown), .lower)
    }

    func testHighRiskOverridesInvalidRange() {
        XCTAssertEqual(level(9, 7, speed: 12, inRange: false), .higher)
        XCTAssertEqual(level(0, 7, inRange: false), .cantTell)
    }

    func testWindBoundary() {
        XCTAssertEqual(level(0.01, 7, speed: 10), .lower)
        XCTAssertEqual(level(0.01, 7, speed: 10.0.nextUp), .cantTell)
    }

    func testNonfinitePeaksDoNotReturnGreen() {
        XCTAssertNotEqual(level(.nan, 7), .lower)
        XCTAssertEqual(level(.infinity, 7), .higher)
    }

    func testDecisionMatrix() {
        for margin in [67.774, 132.271] {
            let b = 9.0 / margin
            // MERGE: added 3 ppm and 6.4 m boundary values; red at redLinePPM, green from greenMinMeters.
            let red3 = SafetyRules.redLinePPM
            let g = SafetyRules.greenMinMeters
            for ppm in [0, 0.05, b.nextDown, b, b.nextUp, 1, red3.nextDown, red3, 8.999999, 9, 9.001, 70] {
                for d in [0, 0.8999, 0.9, 0.91, 0.9144.nextDown, 0.9144, 1, 6.0959, 6.096, 6.1.nextDown, 6.1, 6.1001,
                          g.nextDown, g, 12] {
                    for speed in [0.0, 2, 10, 10.001] {
                        for valid in [false, true] {
                            let red = ppm >= red3 || d < 0.9144
                            let green = valid && speed <= 10 && d >= g && ppm * margin < 9
                            let expected: RiskLevel = red ? .higher : (green ? .lower : .cantTell)
                            XCTAssertEqual(level(ppm, d, margin: margin, speed: speed, inRange: valid),
                                           expected, "ppm \(ppm), distance \(d), m9 \(margin), speed \(speed), eligible \(valid)")
                        }
                    }
                }
            }
        }
    }

    func testMissingModelThrows() throws {
        #if os(Linux)
        // MERGE: the Linux check's Core ML stand-in finds the model next to the test binary whatever
        // bundle is named, so this can only be checked in Xcode (the test bundle has no model).
        throw XCTSkip("Linux check: the Core ML stand-in ignores the bundle")
        #else
        XCTAssertThrowsError(try CoreMLPredictor(featureBuilder: FeatureBuilder(), bundle: Bundle(for: Self.self)))
        #endif
    }

    func testPlaceholderCannotGiveGreen() {
        let p = PlaceholderPredictor().predict(house: house, generator: site, weather: wind,
                                                yearBuilt: .y1980to2000, generatorType: .lowCO, generatorSize: .small)
        XCTAssertEqual(house.distanceToOutline(from: site.position), 5.5, accuracy: 0.001)
        XCTAssertNotEqual(p.overall, .lower)
        XCTAssertFalse(p.rooms.contains { $0.level == .lower })
        XCTAssertFalse(p.zone.contains { $0.level == .lower })
    }

    func testBestSpotRejectsWarningAndHigh() {
        for level in [RiskLevel.cantTell, .higher] {
            let z = ZoneCell(center: far.position, level: level, worstPPM: 0.01)
            XCTAssertNil(SpotHeat.bestSpot([z], house: house, yard: .default))
        }
    }

    func testBestSpotRechecksDistance() {
        let z = ZoneCell(center: site.position, level: .lower, worstPPM: 0)
        XCTAssertNil(SpotHeat.bestSpot([z], house: house, yard: .default))
    }

    func testSmallYardHasNoPin() throws {
        let p = try predict(house)
        let small = YardExtent(top: 4, bottom: 4, left: 4, right: 4)
        XCTAssertNil(SpotHeat.bestSpot(p.zone, house: house, yard: small))
        XCTAssertNotNil(SpotHeat.bestSpot(p.zone, house: house, yard: .default))
    }

    private func predict(_ plan: HouseModel) throws -> Prediction {
        let model = try CoreMLPredictor(featureBuilder: FeatureBuilder())
        let p = model.predict(house: plan, generator: far, weather: wind,
                              yearBuilt: .y1980to2000, generatorType: .lowCO, generatorSize: .small)
        XCTAssertFalse(p.rooms.isEmpty)
        return p
    }

    private func assertNoGreen(_ p: Prediction, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNotEqual(p.overall, .lower, file: file, line: line)
        XCTAssertFalse(p.rooms.contains { $0.level == .lower }, file: file, line: line)
        XCTAssertFalse(p.zone.contains { $0.level == .lower }, file: file, line: line)
        XCTAssertNil(SpotHeat.bestSpot(p.zone, house: house, yard: .default), file: file, line: line)
    }

    func testUnconfirmedOpeningBlocksGreen() throws {
        var h = house
        h.openings[0].isLabeled = false
        assertNoGreen(try predict(h))
    }

    func testZeroOpeningsBlocksGreen() throws {
        var h = house
        h.openings = []
        assertNoGreen(try predict(h))
    }

    func testUnknownNorthBlocksGreen() throws {
        var h = house
        h.planNorthDeg = nil
        h.northSource = .unknown
        assertNoGreen(try predict(h))
    }

    func testGreenCentersRespectOutline() throws {
        let p = try predict(house)
        XCTAssertEqual(p.overall, .lower)
        let greens = p.zone.filter { $0.level == .lower }
        XCTAssertFalse(greens.isEmpty)
        // MERGE: 6.1 -> SafetyRules.greenMinMeters (6.4 m), today's green floor.
        XCTAssertTrue(greens.allSatisfy { house.distanceToOutline(from: $0.center) >= SafetyRules.greenMinMeters })
    }

    func testCatalogLoadedWithoutDroppingRows() {
        XCTAssertEqual(catalog.models.count, 77)
        XCTAssertEqual(catalog.skipped, 0)
        XCTAssertEqual(Set(catalog.models.map(\.id)).count, 77)
        XCTAssertTrue(catalog.models.allSatisfy { $0.sourceURL != nil && $0.runningWatts > 0 })
    }

    func testEveryCatalogModelIsSearchable() {
        for entry in catalog.models {
            XCTAssertTrue(catalog.search(entry.model).contains { $0.id == entry.id }, entry.model)
        }
    }

    func testCertifiedCatalogEntries() {
        let certified = catalog.models.filter { GeneratorSetup.setting(for: $0).type == .lowCO }
        XCTAssertEqual(Set(certified.map(\.model)), ["RYi2322", "RYi4022X"])
        XCTAssertTrue(certified.allSatisfy { $0.isVerifiedUL2201 })
    }

    func testUnverifiedModelDoesNotQualify() throws {
        var model = try XCTUnwrap(catalog.models.first { $0.isVerifiedUL2201 })
        model.ul2201Source = nil
        XCTAssertEqual(GeneratorSetup.setting(for: model).type, .conventional)
        model.ul2201Source = "http://example.org"
        XCTAssertEqual(GeneratorSetup.setting(for: model).type, .conventional)
    }

    func testShutoffAloneDoesNotQualify() {
        let models = catalog.models.filter { $0.coFeature == "shutoff" }
        XCTAssertFalse(models.isEmpty)
        XCTAssertTrue(models.allSatisfy { GeneratorSetup.setting(for: $0).type == .conventional })
    }

    func testRunningWattsDetermineSize() throws {
        let entry = try XCTUnwrap(catalog.models.first { $0.model == "RYi4022X" })
        XCTAssertEqual(entry.runningWatts, 3400)
        XCTAssertEqual(GeneratorSetup.setting(for: entry).size, .small)
    }

    func testSizeBoundaries() {
        for (w, size) in [(3999.0, GeneratorSize.small), (4000, .medium), (7500, .medium), (7501, .large)] {
            XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: w), size)
        }
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: nil), .unknown)
    }

    func testWattsParsing() {
        for text in ["3.5 kW", "3500", "3500 W", "3,500 watts"] {
            XCTAssertEqual(GeneratorSetup.parseWatts(text), 3500)
        }
        for text in ["", "NaN", "0", "499", "50001", "-3500"] {
            XCTAssertNil(GeneratorSetup.parseWatts(text))
        }
    }

    func testManualWattsAloneCannotSelectLowCO() {
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: 3500).type, .conventional)
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: nil).type, .unknown)
    }

    func testGeneratorNameCleaning() {
        XCTAssertEqual(GeneratorSetup.cleanName("  Backyard  "), "Backyard")
        XCTAssertNil(GeneratorSetup.cleanName("   "))
        XCTAssertEqual(GeneratorSetup.cleanName(String(repeating: "x", count: 100))?.count, 40)
    }

    func testEmissionScaling() {
        for (size, scale) in [(GeneratorSize.small, 1.0), (.medium, 1.5), (.large, 3), (.unknown, 3)] {
            XCTAssertEqual(Emission.coKgPerHour(type: .unknown, size: size), scale)
            XCTAssertEqual(Emission.coKgPerHour(type: .conventional, size: size), scale)
            XCTAssertEqual(Emission.coKgPerHour(type: .lowCO, size: size), 0.15 * scale, accuracy: 1e-8)
        }
    }

    func testModelMarginsAndOtherSizes() throws {
        let model = try CoreMLPredictor(featureBuilder: FeatureBuilder()).coModel
        XCTAssertTrue(model.hasDecisionRule)
        XCTAssertEqual(model.multiplier(model.m9, kgPerHour: 1), 67.774)
        for q in [0.15, 0.225, 0.45, 1.5, 3] {
            XCTAssertEqual(model.multiplier(model.m9, kgPerHour: q), 132.271)
        }
    }

    func testCoreMLBatchAgainstIndividualInference() throws {
        let model = try CoreMLPredictor(featureBuilder: FeatureBuilder())
        let build = FeatureBuilder().builder(for: house, yearBuilt: .y1980to2000)
        let rows = build(site, wind)
        XCTAssertEqual(rows.count, house.rooms.count)
        XCTAssertEqual(model.coModel.featureOrder.count, 30)
        let batch = try model.coModel.logPeak(rows: rows)
        XCTAssertEqual(batch.count, rows.count)
        var peaks = [Double]()
        for (index, row) in rows.enumerated() {
            // MERGE: MLFeatureValue instead of NSNumber (the same input to Core ML; the Linux check's
            // stand-in only reads MLFeatureValue).
            let input = try MLDictionaryFeatureProvider(dictionary: row.mapValues { MLFeatureValue(double: $0) })
            let result = try model.coModel.model.prediction(from: input)
            let logPeak = try XCTUnwrap(result.featureValue(for: "log_peak_ppm")?.doubleValue)
            XCTAssertTrue(logPeak.isFinite)
            XCTAssertEqual(logPeak, batch[index], accuracy: 1e-6)
            peaks.append(max(0, pow(10, logPeak) - 0.05))
        }
        for type in [GeneratorType.lowCO, .conventional] {
            for size in GeneratorSize.allCases {
                let p = model.predictRooms(house: house, generator: site, weather: wind,
                                           yearBuilt: .y1980to2000, generatorType: type, generatorSize: size)
                let expected = peaks.map { $0 * Emission.coKgPerHour(type: type, size: size) }.sorted(by: >)
                XCTAssertEqual(p.rooms.count, expected.count)
                for (r, ppm) in zip(p.rooms, expected) {
                    XCTAssertEqual(r.peakPPM, ppm, accuracy: 0.0001)
                }
            }
        }
    }

    func testTwoHourForecastMap() throws {
        try compareHours([0, 180], type: .conventional)
    }

    func testTwoHourForecastForLowCO() throws {
        try compareHours([0, 180], type: .lowCO)
    }

    func testEightHourForecastMap() throws {
        try compareHours([0, 180, 90, 270, 45, 135, 225, 315], type: .conventional)
    }

    private func compareHours(_ directions: [Double], type: GeneratorType) throws {
        let m = try CoreMLPredictor(featureBuilder: FeatureBuilder())
        let hours = directions.enumerated().map { index, angle in
            Weather(windSpeed: 1 + Double(index) / 2, windFromDegrees: angle, outdoorTempC: 2)
        }
        let all = m.predict(house: house, generator: site, weather: hours[0], mapHours: hours,
                            yearBuilt: .y1980to2000, generatorType: type, generatorSize: .small)
        XCTAssertEqual(all.zoneHours, hours.count)
        XCTAssertFalse(all.zone.isEmpty)
        var ranks = Array(repeating: 0, count: all.zone.count)
        for hour in hours {
            let single = m.predict(house: house, generator: site, weather: hour, yearBuilt: .y1980to2000,
                                   generatorType: type, generatorSize: .small)
            XCTAssertEqual(single.zone.count, all.zone.count)
            for (i, pair) in zip(single.zone, all.zone).enumerated() {
                XCTAssertEqual(pair.0.center, pair.1.center)
                ranks[i] = max(ranks[i], NorthSafety.rank(pair.0.level))
            }
        }
        let mismatches = all.zone.indices.filter { NorthSafety.rank(all.zone[$0].level) != ranks[$0] }
        XCTAssertEqual(mismatches.count, 0)
        let yard = YardExtent(top: 2, bottom: 2, left: 9.144, right: 2)
        if let pin = SpotHeat.bestSpot(all.zone, house: house, yard: yard) {
            for hour in hours {
                let angle = atan2(pin.point.y - house.bounds.midY, pin.point.x - house.bounds.midX)
                let g = GeneratorPlacement(position: pin.point, exhaustAngle: angle)
                let p = m.predictRooms(house: house, generator: g, weather: hour, yearBuilt: .y1980to2000,
                                       generatorType: type, generatorSize: .small)
                XCTAssertEqual(p.overall, .lower)
            }
        }
        print("Forecast \(type) hours=\(hours.count) cells=\(all.zone.count) mismatches=\(mismatches.count) green=\(all.zone.filter { $0.level == .lower }.count)")
    }
}

// Exercise production state changes with deterministic forecast data and no network.
extension HemeRegressionTests {
    private func forecast(at date: Date = Date(), direction: Double? = 200, count: Int = 8) -> LiveWeather {
        let hours = (0..<count).map { i in
            WeatherHour(start: date.addingTimeInterval(Double(i * 3600)), windSpeed: 2,
                        windFromDegrees: direction, tempC: 2)
        }
        return LiveWeather(worstCase: wind, hours: hours, fetchedAt: date)
    }

    // MERGE: predictions now run off the main thread (PredictionWorker), so each AppState test is
    // async and waits for the answer (settle) before reading `prediction`. The assertions are the same.
    @MainActor
    private func settle(_ a: AppState) async {
        let end = Date().addingTimeInterval(120)
        repeat {
            try? await Task.sleep(nanoseconds: 5_000_000)
        } while a.isPredicting && Date() < end
        XCTAssertFalse(a.isPredicting, "the answer never came back")
    }

    /// MERGE: `far` is no longer green with the cloud's later GreenGates (gate 2: it doesn't stay low
    /// if the wind turns +-11.25 degrees). These tests need a green spot to take green away from, so
    /// they move the generator to the map's BEST SPOT for the complete forecast (as "Try the best
    /// spot" does) and check it is green there first.
    /// The yard dragged out as far as the Results map allows (60 ft each side): the green squares
    /// for this forecast lie past the default 30 ft yard.
    private var wideYard: YardExtent {
        YardExtent(top: YardExtent.maxMeters, bottom: YardExtent.maxMeters,
                   left: YardExtent.maxMeters, right: YardExtent.maxMeters)
    }

    @MainActor
    private func moveToBestSpot(_ a: AppState) async throws {
        let map = try XCTUnwrap(a.prediction)
        let pin = try XCTUnwrap(SpotHeat.bestSpot(map.zone, house: house, yard: wideYard))
        a.generator = GeneratorPlacement(position: pin.point, exhaustAngle: house.awayExhaustAngle(at: pin.point))
        a.runPrediction()                     // as the Place and Results screens do after a move
        await settle(a)
    }

    @MainActor
    private func withGenerator(_ check: (AppState) async throws -> Void) async rethrows {
        let defaults = UserDefaults.standard
        let old = defaults.data(forKey: SavedGenerator.key)
        defer { defaults.set(old, forKey: SavedGenerator.key) }
        let state = AppState()
        state.useScannedHouse(house)
        state.applyManualGenerator(watts: 3500)
        try await check(state)
    }

    func testIncompleteForecastData() {
        let now = Date()
        let original = forecast(at: now).hours
        XCTAssertTrue(LiveWeather.isComplete(original, fetchedAt: now))
        XCTAssertFalse(LiveWeather.isComplete(Array(original.dropLast()), fetchedAt: now))
        XCTAssertFalse(LiveWeather.isComplete(original, fetchedAt: now.addingTimeInterval(3600)))
        XCTAssertFalse(LiveWeather.isComplete(original, fetchedAt: now.addingTimeInterval(-30)))
        for value: Double? in [nil, -.infinity, .nan, 360, -1] {
            var hours = original
            hours[4].windFromDegrees = value
            XCTAssertFalse(LiveWeather.isComplete(hours, fetchedAt: now))
        }
        var hours = original
        hours[2].start = hours[3].start
        XCTAssertFalse(LiveWeather.isComplete(hours, fetchedAt: now))
        hours = original
        hours[7].start.addTimeInterval(3600)
        XCTAssertFalse(LiveWeather.isComplete(hours, fetchedAt: now))
        hours = original
        hours[6].windSpeed = -1
        XCTAssertFalse(LiveWeather.isComplete(hours, fetchedAt: now))
        hours = original
        hours[0].tempC = .nan
        XCTAssertFalse(LiveWeather.isComplete(hours, fetchedAt: now))
    }

    @MainActor
    func testMissingDirectionCannotOfferBestSpot() async throws {
        try await withGenerator { a in
            a.generator = far
            a.applyForecast(forecast())
            await settle(a)
            try await moveToBestSpot(a)
            let good = try XCTUnwrap(a.prediction)
            XCTAssertTrue(a.canShowLowerRisk)
            XCTAssertEqual(good.overall, .lower)
            XCTAssertNotNil(SpotHeat.bestSpot(good.zone, house: house, yard: wideYard))   // MERGE: wide yard
            print("Green test: complete 200 degrees", good.zone.filter { $0.level == .lower }.count)
            let control = forecast()
            var hours = control.hours
            hours[5].windFromDegrees = nil
            a.applyForecast(LiveWeather(worstCase: wind, hours: hours, fetchedAt: control.fetchedAt))
            await settle(a)
            XCTAssertFalse(a.canShowLowerRisk)
            XCTAssertNotNil(a.weatherMessage)
            let partial = try XCTUnwrap(a.prediction)
            assertNoGreen(partial)
            XCTAssertNil(SpotHeat.bestSpot(partial.zone, house: house, yard: wideYard))
            print("Green test: one missing direction", partial.zone.filter { $0.level == .lower }.count)
            a.applyForecast(forecast(direction: nil, count: 1))
            await settle(a)
            assertNoGreen(try XCTUnwrap(a.prediction))
            a.generator = far                         // MERGE: back to the original spot for this check
            a.applyForecast(forecast(direction: 315))
            await settle(a)
            // MERGE: was .cantTell. With red now from 3 ppm (SafetyRules.redLinePPM) this spot is
            // High risk with the wind from 315 degrees; either way, never green.
            XCTAssertEqual(a.prediction?.overall, .higher)
        }
    }

    @MainActor
    func testIncompleteWeatherPreservesHigh() async throws {
        try await withGenerator { a in
            a.generator = site
            a.applyForecast(forecast(direction: nil, count: 1))
            await settle(a)
            let p = try XCTUnwrap(a.prediction)
            XCTAssertEqual(p.overall, .higher)
            assertNoGreen(p)
        }
    }

    @MainActor
    func testAuthorizedReturningUserAndManualWeather() async {
        XCTAssertTrue(LocationAsker.authorized(.authorizedWhenInUse))
        XCTAssertTrue(LocationAsker.authorized(.authorizedAlways))
        XCTAssertFalse(LocationAsker.authorized(.denied))
        XCTAssertFalse(LocationAsker.authorized(.restricted))
        XCTAssertFalse(LocationAsker.authorized(.notDetermined))
        await withGenerator { a in
            XCTAssertTrue(a.needsAutomaticWeather)
            a.applyForecast(forecast())
            XCTAssertFalse(a.needsAutomaticWeather)
            a.applyForecast(forecast(at: Date().addingTimeInterval(-10810)))
            XCTAssertFalse(a.canShowLowerRisk)
            XCTAssertTrue(a.needsAutomaticWeather)
            a.weatherSetByHand()
            XCTAssertFalse(a.needsAutomaticWeather)
            XCTAssertFalse(a.canShowLowerRisk)
            await settle(a)
        }
    }

    @MainActor
    func testFailedRefreshRevokesGreen() async throws {
        try await withGenerator { a in
            a.generator = far
            a.applyForecast(forecast())
            await settle(a)
            try await moveToBestSpot(a)
            XCTAssertEqual(a.prediction?.overall, .lower)
            a.forecastFailed("Test failure")
            await settle(a)
            assertNoGreen(try XCTUnwrap(a.prediction))
            XCTAssertFalse(a.canShowLowerRisk)
        }
    }

    @MainActor
    func testCertificateCannotBeSelectedManuallyOrRetainedAfterUnlink() async throws {
        let entry = try XCTUnwrap(catalog.models.first { $0.isVerifiedUL2201 })
        await withGenerator { a in
            a.selectGeneratorType(.lowCO)
            XCTAssertEqual(a.assumedKgPerHour, 1)
            a.applyGenerator(entry)
            XCTAssertEqual(a.assumedKgPerHour, 0.15)
            XCTAssertEqual(SavedGenerator.load().generatorType, .lowCO)
            a.generatorSize = .medium
            XCTAssertNil(a.generatorModelID)
            XCTAssertEqual(a.assumedKgPerHour, 1.5)
            a.applyGenerator(entry)
            a.applyManualGenerator(watts: 3500)
            XCTAssertEqual(a.assumedKgPerHour, 1)
            var altered = entry
            altered.ul2201Source = "https://example.org"
            a.applyGenerator(altered)
            XCTAssertEqual(a.assumedKgPerHour, 3)
        }
    }

    @MainActor
    func testGeneratorRecalculatesActualCO() async throws {
        let entry = try XCTUnwrap(catalog.models.first { $0.isVerifiedUL2201 })
        try await withGenerator { a in
            a.generator = site
            a.applyGenerator(entry)
            await settle(a)
            let low = try XCTUnwrap(a.prediction?.rooms.map(\.peakPPM).max())
            // MERGE: was .cantTell. The x0.15 UL 2201 estimate here is still at or over 3 ppm, the red
            // line since round 3 (SafetyRules.redLinePPM); the ratio checks below are unchanged.
            XCTAssertGreaterThanOrEqual(low, SafetyRules.redLinePPM)
            XCTAssertEqual(a.prediction?.overall, .higher)
            a.applyManualGenerator(watts: 3500)
            await settle(a)
            let normal = try XCTUnwrap(a.prediction?.rooms.map(\.peakPPM).max())
            XCTAssertEqual(normal * 0.15, low, accuracy: 0.0001)
            XCTAssertEqual(a.prediction?.overall, .higher)
            a.generatorSize = .large
            await settle(a)
            let large = try XCTUnwrap(a.prediction?.rooms.map(\.peakPPM).max())
            XCTAssertEqual(large, 3 * normal, accuracy: 0.0001)
        }
    }

    func testRestoreRequiresCurrentCatalogCertificate() throws {
        let entry = try XCTUnwrap(catalog.models.first { $0.isVerifiedUL2201 })
        var saved = SavedGenerator(type: GeneratorType.lowCO.rawValue, size: GeneratorSize.small.rawValue)
        XCTAssertEqual(saved.sanitized(with: catalog).generatorType, .conventional)
        saved.modelID = "missing"
        XCTAssertEqual(saved.sanitized(with: catalog).generatorType, .conventional)
        saved.modelID = entry.id
        XCTAssertEqual(saved.sanitized(with: catalog).generatorType, .lowCO)
        saved.modelID = catalog.models.first { !$0.isVerifiedUL2201 }?.id
        XCTAssertEqual(saved.sanitized(with: catalog).generatorType, .conventional)
    }

    func testHourlyWatchNeedsMatchingCatalogIDAndSize() throws {
        let entry = try XCTUnwrap(catalog.models.first { $0.isVerifiedUL2201 })
        var watch = WatchedSpot(generator: far, generatorType: .lowCO, yearBuilt: .y1980to2000,
                                usingDemoHouse: false, house: house, generatorSize: .small)
        XCTAssertEqual(watch.type, .unknown)
        watch.generatorModelID = entry.id
        XCTAssertEqual(watch.type, .lowCO)
        watch.generatorSize = GeneratorSize.medium.rawValue
        XCTAssertEqual(watch.type, .unknown)
        watch.typeRule = 3
        watch.generatorSize = GeneratorSize.small.rawValue
        XCTAssertEqual(watch.type, .unknown)
    }

    func testUnverifiedHistoricalLowerIsCapped() throws {
        let p = try predict(house)
        // MERGE: History now shows Lower risk only with a saved outline distance at or past the green
        // floor (PredictionRecord.cappedForSource), so the record saves it, as AppState does.
        var record = PredictionRecord(prediction: p, weather: wind, generatorType: .lowCO, usingDemoHouse: false,
                                      distanceToOutline: house.distanceToOutline(from: far.position))
        XCTAssertEqual(record.overallLevel, .lower)
        record.ruleVersion = 3
        XCTAssertEqual(record.overallLevel, .cantTell)
        record.overall = RiskLevel.higher.rawValue
        XCTAssertEqual(record.overallLevel, .higher)
    }
}

extension HemeRegressionTests {
    /// Compare the batched map with independently evaluated placements across all six scales.
    /// This exercises arithmetic and app consistency, not accuracy against measured CO.
    func testAllEmissionRatesMapAgainstRooms() throws {
        let predictor = try CoreMLPredictor(featureBuilder: FeatureBuilder())
        for type in [GeneratorType.conventional, .lowCO] {
            for size in [GeneratorSize.small, .medium, .large] {
                let q = Emission.coKgPerHour(type: type, size: size)
                let map = predictor.predict(house: house, generator: far, weather: wind,
                                            yearBuilt: .y1980to2000, generatorType: type, generatorSize: size)
                XCTAssertFalse(map.zone.isEmpty)
                var mismatches = 0
                var largestDifference = 0.0
                for cell in map.zone {
                    let g = GeneratorPlacement(position: cell.center, exhaustAngle: house.awayExhaustAngle(at: cell.center))
                    let result = predictor.predictRooms(house: house, generator: g, weather: wind,
                                                        yearBuilt: .y1980to2000, generatorType: type, generatorSize: size)
                    if cell.level != result.overall { mismatches += 1 }
                    let peak = try XCTUnwrap(result.rooms.map(\.peakPPM).max())
                    let difference = abs(peak - (try XCTUnwrap(cell.worstPPM)))
                    largestDifference = max(difference, largestDifference)
                    if cell.level == .lower {
                        // MERGE: 6.1 -> SafetyRules.greenMinMeters (6.4 m).
                        XCTAssertGreaterThanOrEqual(house.distanceToOutline(from: cell.center), SafetyRules.greenMinMeters)
                    }
                }
                print("Rate check kg/h=\(q) cells=\(map.zone.count) mismatches=\(mismatches) largestPPMDifference=\(largestDifference)")
                XCTAssertEqual(mismatches, 0)
                XCTAssertLessThanOrEqual(largestDifference, 0.0001)
            }
        }
    }
}
