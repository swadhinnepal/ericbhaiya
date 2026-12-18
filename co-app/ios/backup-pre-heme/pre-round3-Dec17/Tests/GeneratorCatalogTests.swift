import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// GeneratorCatalogTests.swift
//
// "Your generator" (Model/GeneratorCatalog.swift, Views/GeneratorLookupView.swift).
// The first tests check the bundled Resources/GeneratorCatalog.json, whatever it holds (they pass
// with an empty catalog too). Search, size and type rules use a small catalog made here, so they
// don't depend on the bundled data.
// Set-up: add this file to the GenSpotTests target (like the other test files), press Cmd-U.

final class GeneratorCatalogTests: XCTestCase {

    // MARK: - The bundled catalog

    private func bundledData() throws -> Data {
        let bundles = [Bundle(for: GeneratorCatalogBundleToken.self), Bundle.main]
        for b in bundles {
            if let url = b.url(forResource: GeneratorCatalog.fileName, withExtension: "json") {
                return try Data(contentsOf: url)
            }
        }
        XCTFail("GeneratorCatalog.json is not in the app bundle")
        throw CocoaError(.fileNoSuchFile)
    }

    /// The models array exactly as written in the file (before any entry is skipped).
    private func rawModels() throws -> [[String: Any]] {
        let obj = try JSONSerialization.jsonObject(with: bundledData())
        let root = try XCTUnwrap(obj as? [String: Any], "the catalog's top level must be an object")
        return try XCTUnwrap(root["models"] as? [[String: Any]], "the catalog needs a models array")
    }

    func testCatalogLoadsFromAppBundle() throws {
        let data = try bundledData()
        let catalog = try GeneratorCatalog.decode(data)
        XCTAssertGreaterThanOrEqual(catalog.version, 1)
        XCTAssertFalse(catalog.checked.isEmpty, "the catalog needs a checked date")
        XCTAssertNotEqual(catalog.checkedText, catalog.checked, "checked must be yyyy-MM-dd")
        // Nothing in the file may be quietly dropped (bad entry, no https source, repeated id...).
        XCTAssertEqual(catalog.skipped, 0, "entries in GeneratorCatalog.json were skipped")
        XCTAssertEqual(catalog.models.count, try rawModels().count)
        // The app's own loader finds the same file.
        XCTAssertEqual(GeneratorCatalog.load().models.count, catalog.models.count)
    }

    func testCatalogIDsAreUnique() throws {
        let ids = try rawModels().compactMap { ($0["id"] as? String)?.lowercased() }
        XCTAssertEqual(ids.count, try rawModels().count, "every entry needs a string id")
        XCTAssertEqual(Set(ids).count, ids.count, "repeated ids: \(ids.filter { id in ids.filter { $0 == id }.count > 1 })")
    }

    func testEveryCatalogEntryIsSourced() throws {
        let catalog = try GeneratorCatalog.decode(bundledData())
        for e in catalog.models {
            XCTAssertTrue(GeneratorCatalog.isHTTPS(e.source), "\(e.id): source must be https")
            XCTAssertGreaterThan(e.runningWatts, 0, "\(e.id): running watts")
            if let s = e.startingWatts {
                XCTAssertGreaterThanOrEqual(s, e.runningWatts, "\(e.id): starting watts below running")
            }
            let feature = try XCTUnwrap(e.coFeature, "\(e.id): coFeature missing")
            XCTAssertTrue(["none", "shutoff", "ul2201", "unknown"].contains(feature),
                          "\(e.id): coFeature \(feature)")
            if e.coFeatureKind == .ul2201 {
                XCTAssertTrue(GeneratorCatalog.isHTTPS(e.ul2201Source), "\(e.id): ul2201 needs an https ul2201Source")
                XCTAssertEqual(GeneratorSetup.setting(for: e).type, .lowCO)
            } else {
                XCTAssertEqual(GeneratorSetup.setting(for: e).type, .conventional, "\(e.id)")
            }
        }
    }

    func testNoShownCatalogTextSaysSafe() throws {
        let bundled = try GeneratorCatalog.decode(bundledData())
        for e in try bundled.models + fixture().models {
            for s in e.shownStrings {
                XCTAssertFalse(s.lowercased().contains("safe"), "\(e.id): \(s)")
            }
        }
        XCTAssertFalse(bundled.checkedText.lowercased().contains("safe"))
        XCTAssertFalse(GeneratorSetup.coRateNote.lowercased().contains("safe"))
    }

    /// The catalog holds no CO rate per model: the sheet must say it uses the size group's typical
    /// rate, and every model lands on one of the size-group rates (small 1, medium 1.5, large or
    /// Not sure 3; x0.15 when UL 2201 certified).
    func testCatalogUsesTheSizeGroupRateNotAPerModelRate() throws {
        let note = GeneratorSetup.coRateNote
        XCTAssertTrue(note.contains("size group"), note)
        XCTAssertTrue(note.contains("not a measurement"), note)
        let groupRates: [Double] = [1.0, 1.5, 3.0, 0.15, 0.225, 0.45]
        let bundled = try GeneratorCatalog.decode(bundledData())
        for e in try bundled.models + fixture().models {
            let setting = GeneratorSetup.setting(for: e)
            let kg = Emission.coKgPerHour(type: setting.type, size: setting.size)
            XCTAssertTrue(groupRates.contains { abs($0 - kg) < 1e-9 }, "\(e.id): \(kg) kg/h")
        }
    }

    // MARK: - A small catalog made here

    private let fixtureJSON = """
    {
      "version": 1,
      "checked": "2026-12-17",
      "models": [
        {"id": "honda-eu2200i", "brand": "Honda", "model": "EU2200i", "aliases": ["EU2200ITAN", "Companion"],
         "runningWatts": 1800, "startingWatts": 2200, "fuel": "Gasoline", "inverter": true,
         "coFeature": "shutoff", "coFeatureName": "CO-MINDER", "ul2201Source": null,
         "source": "https://example.com/honda", "sourceName": "Maker page", "sourceQuote": "1800 W", "notes": null},
        {"id": "generac-gp6500", "brand": "Generac", "model": "GP6500", "aliases": [],
         "runningWatts": 6500, "startingWatts": 8125, "fuel": "Gasoline", "inverter": false,
         "coFeature": "shutoff", "coFeatureName": "CO-SENSE", "ul2201Source": null,
         "source": "https://example.com/generac", "sourceName": "Maker page"},
        {"id": "champion-100xyz", "brand": "Champion", "model": "100xyz 4500-Watt Dual Fuel Inverter", "aliases": ["4500 Inverter"],
         "runningWatts": 3500, "startingWatts": 4500, "fuel": "Dual fuel (gasoline/propane)", "inverter": true,
         "coFeature": "unknown", "coFeatureName": null, "ul2201Source": null,
         "source": "https://example.com/champion", "sourceName": "Maker page"},
        {"id": "big-9000", "brand": "Bigco", "model": "B9000", "runningWatts": 9000, "startingWatts": null,
         "fuel": "Tri fuel", "inverter": false, "coFeature": "ul2201", "ul2201Source": "https://example.com/ul",
         "source": "https://example.com/big"},
        {"id": "claims-ul", "brand": "Claimco", "model": "C4000", "runningWatts": 4000,
         "fuel": "Gasoline", "inverter": false, "coFeature": "ul2201", "ul2201Source": "http://example.com/not-https",
         "source": "https://example.com/claimco"},
        {"id": "none-7500", "brand": "Plainco", "model": "P7500", "runningWatts": 7500,
         "fuel": "Gasoline", "inverter": false, "coFeature": "none", "source": "https://example.com/plain"},
        {"id": "bad-no-source", "brand": "Nosource", "model": "N1", "runningWatts": 3000,
         "fuel": "Gasoline", "inverter": false, "coFeature": "none", "source": "http://example.com"},
        {"id": "bad-watts", "brand": "Badwatts", "model": "W1", "runningWatts": 0,
         "fuel": "Gasoline", "inverter": false, "coFeature": "none", "source": "https://example.com"},
        {"id": "honda-eu2200i", "brand": "Honda", "model": "EU2200i copy", "runningWatts": 1800,
         "fuel": "Gasoline", "inverter": true, "coFeature": "shutoff", "source": "https://example.com/dupe"},
        {"brand": "Broken"}
      ]
    }
    """

    private func fixture() throws -> GeneratorCatalog {
        try GeneratorCatalog.decode(Data(fixtureJSON.utf8))
    }

    private func entry(_ id: String) throws -> GeneratorCatalogEntry {
        try XCTUnwrap(fixture().entry(id: id), "no \(id) in the fixture")
    }

    func testBadEntriesAreSkippedNotFatal() throws {
        let c = try fixture()
        XCTAssertEqual(c.models.count, 6)
        XCTAssertEqual(c.skipped, 4)       // http source, 0 W, repeated id, broken entry
        XCTAssertNil(c.entry(id: "bad-no-source"))
        XCTAssertEqual(c.entry(id: "honda-eu2200i")?.model, "EU2200i")      // the first of a repeated id
        XCTAssertNoThrow(try GeneratorCatalog.decode(Data(#"{"models": []}"#.utf8)))
    }

    // MARK: - Size

    func testSizeBoundaries() {
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: 3999), .small)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: 4000), .medium)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: 7500), .medium)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: 7501), .large)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: nil), .unknown)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: 0), .unknown)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: -5), .unknown)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: .nan), .unknown)
    }

    // MARK: - Type

    func testShutoffAndUnknownNeverGiveLowCO() throws {
        XCTAssertEqual(GeneratorSetup.setting(for: try entry("honda-eu2200i")),
                       GeneratorSetting(type: .conventional, size: .small))
        XCTAssertEqual(GeneratorSetup.setting(for: try entry("generac-gp6500")),
                       GeneratorSetting(type: .conventional, size: .medium))
        XCTAssertEqual(GeneratorSetup.setting(for: try entry("champion-100xyz")),
                       GeneratorSetting(type: .conventional, size: .small))
        XCTAssertEqual(GeneratorSetup.setting(for: try entry("none-7500")),
                       GeneratorSetting(type: .conventional, size: .medium))
        for e in try fixture().models where e.coFeatureKind != .ul2201 {
            XCTAssertNotEqual(GeneratorSetup.setting(for: e).type, .lowCO, e.id)
        }
    }

    func testUL2201NeedsAnHTTPSSource() throws {
        XCTAssertEqual(GeneratorSetup.setting(for: try entry("big-9000")),
                       GeneratorSetting(type: .lowCO, size: .large))
        // Says ul2201, but the link isn't https: Conventional, and the claim isn't shown.
        let claims = try entry("claims-ul")
        XCTAssertEqual(GeneratorSetup.setting(for: claims), GeneratorSetting(type: .conventional, size: .medium))
        XCTAssertFalse(claims.coFeatureText?.contains("UL 2201") ?? false)
        var noLink = claims
        noLink.ul2201Source = nil
        XCTAssertEqual(GeneratorSetup.setting(for: noLink).type, .conventional)
        noLink.ul2201Source = "   "
        XCTAssertEqual(GeneratorSetup.setting(for: noLink).type, .conventional)
    }

    func testShutoffTextSaysItDoesNotLowerCO() throws {
        let text = try XCTUnwrap(try entry("honda-eu2200i").coFeatureText)
        XCTAssertTrue(text.contains("CO-MINDER"))
        XCTAssertTrue(text.contains("doesn't lower the CO"))
        XCTAssertEqual(try entry("big-9000").coFeatureText, "Certified to UL 2201 (lower CO emissions)")
    }

    func testCaption() throws {
        let c = try entry("champion-100xyz").caption
        XCTAssertTrue(c.contains("running"))
        XCTAssertTrue(c.contains("Dual fuel"))
        XCTAssertFalse(c.contains("("))
        XCTAssertTrue(c.hasSuffix("inverter"))
        XCTAssertFalse(try entry("generac-gp6500").caption.contains("inverter"))
    }

    // MARK: - Typed in by hand

    func testManualEntry() {
        // Nothing entered: both stay Not sure.
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: nil, labelSaysUL2201: false),
                       GeneratorSetting(type: .unknown, size: .unknown))
        // The switch alone: CO-reducing, size still Not sure.
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: nil, labelSaysUL2201: true),
                       GeneratorSetting(type: .lowCO, size: .unknown))
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: 3500, labelSaysUL2201: false),
                       GeneratorSetting(type: .conventional, size: .small))
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: 9500, labelSaysUL2201: true),
                       GeneratorSetting(type: .lowCO, size: .large))
        // Out of range (a kW number typed as watts): size stays Not sure.
        XCTAssertEqual(GeneratorSetup.manualSetting(watts: 5, labelSaysUL2201: false).size, .unknown)
    }

    func testParseWatts() {
        XCTAssertNil(GeneratorSetup.parseWatts(""))
        XCTAssertNil(GeneratorSetup.parseWatts("   "))
        XCTAssertNil(GeneratorSetup.parseWatts("abc"))
        XCTAssertNil(GeneratorSetup.parseWatts("5"))            // too small to be a generator: Not sure
        XCTAssertNil(GeneratorSetup.parseWatts("999999"))
        XCTAssertEqual(GeneratorSetup.parseWatts("3500"), 3500)
        XCTAssertEqual(GeneratorSetup.parseWatts("3,500"), 3500)
        XCTAssertEqual(GeneratorSetup.parseWatts("3500 W"), 3500)
        XCTAssertEqual(GeneratorSetup.parseWatts("3.5 kW"), 3500)
        XCTAssertEqual(GeneratorSetup.sizeClass(runningWatts: GeneratorSetup.parseWatts("")), .unknown)
    }

    func testNameIsTrimmedAndCapped() {
        XCTAssertNil(GeneratorSetup.cleanName("   "))
        XCTAssertNil(GeneratorSetup.cleanName(nil))
        XCTAssertEqual(GeneratorSetup.cleanName(" Dad's generator "), "Dad's generator")
        XCTAssertEqual(GeneratorSetup.cleanName(String(repeating: "a", count: 100))?.count,
                       GeneratorSetup.maxNameLength)
    }

    // MARK: - Search

    func testSearch() throws {
        let c = try fixture()
        XCTAssertEqual(c.search("eu2200").first?.id, "honda-eu2200i")
        XCTAssertEqual(c.search("EU-2200").first?.id, "honda-eu2200i")
        XCTAssertEqual(c.search("honda eu2200i").first?.id, "honda-eu2200i")
        XCTAssertEqual(c.search("companion").first?.id, "honda-eu2200i")       // alias
        XCTAssertEqual(c.search("gp 6500").first?.id, "generac-gp6500")
        XCTAssertEqual(c.search("GP6500").first?.id, "generac-gp6500")
        XCTAssertEqual(c.search("generac gp-6500").first?.id, "generac-gp6500")
        XCTAssertEqual(c.search("champion 4500").first?.id, "champion-100xyz")
        XCTAssertEqual(c.search("hon").map(\.id), ["honda-eu2200i"])
        XCTAssertTrue(c.search("zzzz").isEmpty)
        XCTAssertEqual(c.search("").count, c.models.count)
        XCTAssertEqual(c.search(" - ").count, c.models.count)
    }

    // MARK: - Saved choice

    func testSavedChoiceRoundTripsAndIsChecked() throws {
        let suite = "heme.tests.generator.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let c = try fixture()

        XCTAssertEqual(SavedGenerator.load(from: defaults, catalog: c), .notSure)

        let manual = SavedGenerator(type: GeneratorType.conventional.rawValue,
                                    size: GeneratorSize.small.rawValue,
                                    name: "Dad's generator", manualWatts: 3500)
        manual.save(to: defaults)
        XCTAssertEqual(SavedGenerator.load(from: defaults, catalog: c), manual)

        // A picked model gets its type and size from the catalog again.
        SavedGenerator(type: GeneratorType.lowCO.rawValue, size: GeneratorSize.small.rawValue,
                       modelID: "generac-gp6500", modelName: "old").save(to: defaults)
        let fromCatalog = SavedGenerator.load(from: defaults, catalog: c)
        XCTAssertEqual(fromCatalog.generatorType, .conventional)
        XCTAssertEqual(fromCatalog.generatorSize, .medium)
        XCTAssertEqual(fromCatalog.modelName, "Generac GP6500")

        // A picked model that is no longer in the catalog can't stay CO-reducing.
        SavedGenerator(type: GeneratorType.lowCO.rawValue, size: GeneratorSize.large.rawValue,
                       modelID: "gone-1", modelName: "Gone 1").save(to: defaults)
        let gone = SavedGenerator.load(from: defaults, catalog: c)
        XCTAssertEqual(gone.generatorType, .conventional)
        XCTAssertEqual(gone.generatorSize, .large)

        // Unknown raw values read back as Not sure.
        SavedGenerator(type: "Rocket", size: "Huge").save(to: defaults)
        XCTAssertEqual(SavedGenerator.load(from: defaults, catalog: c), .notSure)

        // Something that isn't a SavedGenerator: Not sure.
        defaults.set(Data("nope".utf8), forKey: SavedGenerator.key)
        XCTAssertEqual(SavedGenerator.load(from: defaults, catalog: c), .notSure)
    }

    // MARK: - History

    func testOldRecordWithoutGeneratorModelStillDecodes() throws {
        let old = """
        {"id": "9E5B9C2A-6C1B-4B9B-9F0E-0D2B1A3C4D5E", "date": "2026-12-01T20:00:00Z",
         "overall": "Higher risk", "rooms": [{"name": "Bedroom 1", "isBedroom": true, "peakPPM": 12, "level": "Higher risk"}],
         "nearestOpeningMeters": 3, "windSpeed": 2, "windFromDegrees": 200, "outdoorTempC": 2,
         "generatorType": "Conventional", "usingDemoHouse": false, "isPlaceholder": false,
         "ruleVersion": 3, "generatorSize": "Small"}
        """
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let rec = try dec.decode(PredictionRecord.self, from: Data(old.utf8))
        XCTAssertNil(rec.generatorModel)
        XCTAssertEqual(rec.generatorSizeLabel, GeneratorSize.small.label)

        // A new record keeps the name through a save and load.
        var named = rec
        named.generatorModel = "Honda EU2200i"
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let back = try dec.decode(PredictionRecord.self, from: enc.encode(named))
        XCTAssertEqual(back.generatorModel, "Honda EU2200i")
    }

    func testWatchedSpotNameIsNotPartOfTheSpot() {
        let g = GeneratorPlacement(position: CGPoint(x: 1, y: 9), exhaustAngle: 0)
        let a = WatchedSpot(generator: g, generatorType: .conventional, yearBuilt: .y1980to2000,
                            usingDemoHouse: true, house: nil, generatorSize: .small,
                            generatorModel: "Honda EU2200i")
        let b = WatchedSpot(generator: g, generatorType: .conventional, yearBuilt: .y1980to2000,
                            usingDemoHouse: true, house: nil, generatorSize: .small,
                            generatorModel: "Dad's generator")
        XCTAssertTrue(a.isSameSpot(as: b))
        let c = WatchedSpot(generator: g, generatorType: .conventional, yearBuilt: .y1980to2000,
                            usingDemoHouse: true, house: nil, generatorSize: .large,
                            generatorModel: "Honda EU2200i")
        XCTAssertFalse(a.isSameSpot(as: c))
    }
}
