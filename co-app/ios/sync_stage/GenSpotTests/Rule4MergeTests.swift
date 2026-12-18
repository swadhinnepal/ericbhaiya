import XCTest
import CoreGraphics
@testable import GenSpot

// Rule 4 (merged from eric's Mac, Dec 18): CO-reducing (UL 2201, the x0.15 CO rate) only ever comes
// from a verified catalog entry, never from typed input or a hand-picked type; older records and
// watched spots that can't show that are read cautiously; and Lower risk needs a complete live
// forecast (LiveWeather.isComplete). Pure logic only: no network, no model, and the one AppState
// test puts the saved generator choice back as it was.
final class Rule4MergeTests: XCTestCase {
    private let catalog = GeneratorCatalog.shared

    private func verified() throws -> GeneratorCatalogEntry {
        try XCTUnwrap(catalog.models.first { $0.isVerifiedUL2201 }, "the bundled catalog has UL 2201 models")
    }

    // MARK: Catalog and typed input

    func testOnlyAVerifiedCatalogEntryGivesCOReducing() throws {
        let entry = try verified()
        XCTAssertEqual(GeneratorSetup.setting(for: entry).type, .lowCO)
        for w in [nil, 500, 3500, 9000, 50_000] as [Double?] {
            XCTAssertNotEqual(GeneratorSetup.manualSetting(watts: w).type, .lowCO, "typed \(String(describing: w))")
        }
        var noLink = entry
        noLink.ul2201Source = nil
        XCTAssertEqual(GeneratorSetup.setting(for: noLink).type, .conventional)
    }

    func testSavedCOReducingNeedsAModelInTheCatalog() throws {
        let entry = try verified()
        let small = GeneratorSetup.setting(for: entry).size.rawValue
        // No model id (an old "Label says UL 2201" choice): Conventional, unlinked.
        let typed = SavedGenerator(type: GeneratorType.lowCO.rawValue, size: small, modelName: "Label")
            .sanitized(with: catalog)
        XCTAssertEqual(typed.generatorType, .conventional)
        XCTAssertNil(typed.modelName)
        // A model that is gone: Conventional, unlinked.
        let gone = SavedGenerator(type: GeneratorType.lowCO.rawValue, size: small, modelID: "gone-model",
                                  modelName: "Gone").sanitized(with: catalog)
        XCTAssertEqual(gone.generatorType, .conventional)
        XCTAssertNil(gone.modelID)
        // The verified model itself: CO-reducing again, from today's catalog.
        let kept = SavedGenerator(type: GeneratorType.unknown.rawValue, size: GeneratorSize.large.rawValue,
                                  modelID: entry.id).sanitized(with: catalog)
        XCTAssertEqual(kept.generatorType, .lowCO)
        XCTAssertEqual(kept.modelID, entry.id)
    }

    // MARK: The watched spot (hourly checks)

    func testWatchedSpotCOReducingIsRecheckedAgainstTheCatalog() throws {
        let entry = try verified()
        let size = GeneratorSetup.setting(for: entry).size
        let g = GeneratorPlacement(position: CGPoint(x: 0, y: 20), exhaustAngle: 0)
        var spot = WatchedSpot(generator: g, generatorType: .lowCO, yearBuilt: .unknown,
                               usingDemoHouse: false, house: nil, generatorSize: size,
                               generatorModelID: entry.id)
        XCTAssertEqual(spot.typeRule, PredictionRecord.currentRule)
        XCTAssertEqual(spot.type, .lowCO)
        spot.generatorModelID = nil
        XCTAssertEqual(spot.type, .unknown, "no catalog id")
        spot.generatorModelID = "gone-model"
        XCTAssertEqual(spot.type, .unknown, "not in the catalog")
        if let plain = catalog.models.first(where: { !$0.isVerifiedUL2201 }) {
            spot.generatorModelID = plain.id
            XCTAssertEqual(spot.type, .unknown, "not a verified UL 2201 model")
        }
        spot.generatorModelID = entry.id
        spot.generatorSize = GeneratorSize.large.rawValue
        XCTAssertEqual(spot.type, .unknown, "a different size than the model's")
        spot.generatorSize = size.rawValue
        spot.typeRule = 3
        XCTAssertEqual(spot.type, .unknown, "saved before rule 4")
        spot.typeRule = nil
        XCTAssertEqual(spot.type, .unknown)
        // Conventional is never changed.
        let plainSpot = WatchedSpot(generator: g, generatorType: .conventional, yearBuilt: .unknown,
                                    usingDemoHouse: false, house: nil, generatorSize: .small)
        XCTAssertEqual(plainSpot.type, .conventional)
        // The model id is part of the spot (a new model starts a new watch).
        var other = spot
        other.typeRule = spot.typeRule
        other.generatorModelID = "another"
        XCTAssertFalse(spot.isSameSpot(as: other))
    }

    // MARK: History

    private func lowerPrediction() -> Prediction {
        let room = RoomResult(id: UUID(), name: "Bedroom 1", isBedroom: true, peakPPM: 0.02,
                              level: .lower, reason: "")
        return Prediction(rooms: [room], overall: .lower, headline: "", nearestOpeningMeters: 9,
                          isPlaceholder: false, openingIntensity: [:], zone: [])
    }

    func testRule4RecordsAndTheCapsThatStillApply() {
        XCTAssertEqual(PredictionRecord.currentRule, 4)
        let w = Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 2)
        var r = PredictionRecord(prediction: lowerPrediction(), weather: w, generatorType: .lowCO,
                                 usingDemoHouse: false, distanceToOutline: 8)
        XCTAssertEqual(r.ruleVersion, 4)
        XCTAssertEqual(r.overallLevel, .lower)
        XCTAssertEqual(r.generatorLabel, GeneratorType.lowCO.label)

        // Saved before rule 4: Lower is shown as Warning, and CO-reducing says it is unverified.
        r.ruleVersion = 3
        XCTAssertEqual(r.overallLevel, .cantTell)
        XCTAssertEqual(r.level(forRoom: "Bedroom 1"), .cantTell)
        XCTAssertEqual(r.generatorLabel, "CO-reducing (previous setting, unverified)")
        XCTAssertFalse(r.generatorLabel.lowercased().contains("safe"))
        r.ruleVersion = 2
        XCTAssertEqual(r.generatorLabel, "CO-reducing (UL 2201 or PGMA G300)")
        r.ruleVersion = 4

        // The other History caps still apply under rule 4 (cappedForSource).
        var close = r
        close.distanceToOutlineMeters = SafetyRules.greenMinMeters.nextDown
        XCTAssertEqual(close.overallLevel, .cantTell, "under the green floor")
        close.distanceToOutlineMeters = nil
        XCTAssertEqual(close.overallLevel, .cantTell, "no saved distance")
        var ar = r
        ar.distanceToOutlineMeters = 7.0
        ar.positionUncertaintyMeters = SafetyRules.arDriftMeters
        XCTAssertEqual(ar.overallLevel, .cantTell, "an AR spot under 7.4 m")
        var demo = r
        demo.usingDemoHouse = true
        XCTAssertEqual(demo.overallLevel, .cantTell, "the demo house")
        var placeholder = r
        placeholder.isPlaceholder = true
        XCTAssertEqual(placeholder.overallLevel, .cantTell, "the placeholder formula")

        // High risk is never changed by any of it.
        var red = r
        red.overall = RiskLevel.higher.rawValue
        red.ruleVersion = 3
        XCTAssertEqual(red.overallLevel, .higher)
    }

    // MARK: Complete forecast

    private func hours(from start: Date, speed: Double = 2, direction: Double? = 200) -> [WeatherHour] {
        (0..<WeatherService.hoursToCheck).map {
            WeatherHour(start: start.addingTimeInterval(Double($0) * 3600), windSpeed: speed,
                        windFromDegrees: direction, tempC: 2)
        }
    }

    func testCompleteForecastRules() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let fetched = start.addingTimeInterval(600)
        XCTAssertTrue(LiveWeather.isComplete(hours(from: start), fetchedAt: fetched))
        // A calm hour may have no direction (direction doesn't matter in calm air, GreenGates gate 3).
        var calm = hours(from: start)
        calm[3] = WeatherHour(start: calm[3].start, windSpeed: 0, windFromDegrees: nil, tempC: 2)
        XCTAssertTrue(LiveWeather.isComplete(calm, fetchedAt: fetched))
        // An hour with wind needs one.
        var windy = hours(from: start)
        windy[3].windFromDegrees = nil
        XCTAssertFalse(LiveWeather.isComplete(windy, fetchedAt: fetched))
        // Too few hours, or a download made after the first hour ended.
        XCTAssertFalse(LiveWeather.isComplete(Array(hours(from: start).prefix(7)), fetchedAt: fetched))
        XCTAssertFalse(LiveWeather.isComplete(hours(from: start), fetchedAt: start.addingTimeInterval(3600)))
        XCTAssertFalse(LiveWeather.isComplete([], fetchedAt: fetched))
    }

    func testShownTextHasNoSafe() {
        for text in [SafetyRules.needsForecastReason, AppState.incompleteForecastMessage,
                     AppState.forecastNotCurrentLabel, GeneratorLookupView.manualNote] {
            XCTAssertFalse(text.lowercased().contains("safe"), text)
        }
        XCTAssertTrue(SafetyRules.needsForecastReason.contains(SafetyRules.liveForecastButtonTitle))
    }

    // MARK: AppState: CO-reducing can't be set by hand

    @MainActor
    func testAppStateCOReducingOnlyFromTheCatalog() throws {
        let entry = try verified()
        let defaults = UserDefaults.standard
        let old = defaults.data(forKey: SavedGenerator.key)
        defer { defaults.set(old, forKey: SavedGenerator.key) }

        let a = AppState(predictor: nil)            // no model: nothing is worked out
        a.applyManualGenerator(watts: 3500)
        XCTAssertEqual(a.generatorType, .conventional)
        a.selectGeneratorType(.lowCO)
        XCTAssertEqual(a.generatorType, .conventional, "the Type picker can't pick CO-reducing")
        a.applyGenerator(entry)
        XCTAssertEqual(a.generatorType, .lowCO)
        XCTAssertEqual(a.generatorModelID, entry.id)
        // Changing the size unlinks the model, and CO-reducing goes with it.
        a.generatorSize = .large
        XCTAssertNil(a.generatorModelID)
        XCTAssertEqual(a.generatorType, .conventional)
        // A hand-picked type unlinks the model too.
        a.applyGenerator(entry)
        a.selectGeneratorType(.unknown)
        XCTAssertNil(a.generatorModelID)
        XCTAssertEqual(a.generatorType, .unknown)
        // An entry that isn't exactly the bundled one: Not sure / Not sure.
        var altered = entry
        altered.runningWatts = 9000
        a.applyGenerator(altered)
        XCTAssertEqual(a.generatorType, .unknown)
        XCTAssertEqual(a.generatorSize, .unknown)
        XCTAssertNil(a.generatorModelID)
    }
}
