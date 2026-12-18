import XCTest
import Foundation
@testable import GenSpot

// Coverage3Tests.swift
//
// Pure-logic tests for the weather.gov decoders in Services/WeatherService.swift (ForecastPeriod,
// StationsAnswer, ObservationsAnswer), GeneratorCatalogEntry.fuelShort, and the model's ppm for
// inputs that are not numbers. The JSON below is written inline in the shape api.weather.gov sends
// (forecastHourly periods; /points observationStations; /stations/{id}/observations). No network,
// no real user files.

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONDecoder().decode(T.self, from: Data(json.utf8))
}

/// The forecastHourly answer: {"properties": {"periods": [ ... ]}} (HourlyAnswer is private).
private struct HourlyShape: Decodable {
    struct Properties: Decodable { let periods: [ForecastPeriod] }
    let properties: Properties
}

private let mph = 0.44704

// MARK: - Forecast hours

final class Coverage3ForecastPeriodTests: XCTestCase {

    /// One period the way forecastHourly sends it today.
    private func period(temperature: String = "34", unit: String = "\"F\"",
                        windSpeed: String = "\"5 to 10 mph\"", windDirection: String = "\"SSW\"") throws -> ForecastPeriod {
        let json = """
        {
          "number": 1, "name": "", "startTime": "2026-12-15T22:00:00-06:00",
          "endTime": "2026-12-15T23:00:00-06:00", "isDaytime": false,
          "temperature": \(temperature), "temperatureUnit": \(unit), "temperatureTrend": "",
          "probabilityOfPrecipitation": {"unitCode": "wmoUnit:percent", "value": 2},
          "dewpoint": {"unitCode": "wmoUnit:degC", "value": -3.3333333333333335},
          "relativeHumidity": {"unitCode": "wmoUnit:percent", "value": 64},
          "windSpeed": \(windSpeed), "windDirection": \(windDirection),
          "icon": "https://api.weather.gov/icons/land/night/few?size=small",
          "shortForecast": "Mostly Clear", "detailedForecast": ""
        }
        """
        return try decode(ForecastPeriod.self, json)
    }

    func testRangeGivesBothEndsInMetresPerSecond() throws {
        let p = try period()
        XCTAssertEqual(p.startTime, "2026-12-15T22:00:00-06:00")
        XCTAssertEqual(p.windMetersPerSecond ?? -1, 5 * mph, accuracy: 1e-9)
        XCTAssertEqual(p.windHighMetersPerSecond ?? -1, 10 * mph, accuracy: 1e-9)
        XCTAssertEqual(p.windDirection, "SSW")
        XCTAssertEqual(NWSUnits.degrees(fromCompass: p.windDirection ?? ""), 202.5)
        XCTAssertEqual(p.tempC ?? 0, 1.111, accuracy: 0.001)    // 34 F
    }

    func testOneNumberHasNoUpperEnd() throws {
        let p = try period(windSpeed: "\"10 mph\"", windDirection: "\"W\"")
        XCTAssertEqual(p.windMetersPerSecond ?? -1, 10 * mph, accuracy: 1e-9)
        XCTAssertNil(p.windHighMetersPerSecond)
        XCTAssertEqual(NWSUnits.degrees(fromCompass: p.windDirection ?? ""), 270)
    }

    func testCalmAndZero() throws {
        for text in ["\"0 mph\"", "\"Calm\"", "\"calm\""] {
            let p = try period(windSpeed: text)
            XCTAssertEqual(p.windMetersPerSecond, 0, text)
            XCTAssertNil(p.windHighMetersPerSecond, text)
        }
        let p = try period(windSpeed: "\"Calm to 5 mph\"")
        XCTAssertEqual(p.windMetersPerSecond, 0)
        XCTAssertEqual(p.windHighMetersPerSecond ?? -1, 5 * mph, accuracy: 1e-9)
    }

    func testMissingOrNullDirectionIsNil() throws {
        XCTAssertNil(try period(windDirection: "null").windDirection)
        let noKey = """
        {"startTime": "2026-12-15T22:00:00-06:00", "temperature": 30, "temperatureUnit": "F",
         "windSpeed": "5 mph"}
        """
        let p = try decode(ForecastPeriod.self, noKey)
        XCTAssertNil(p.windDirection)
        XCTAssertEqual(p.windMetersPerSecond ?? -1, 5 * mph, accuracy: 1e-9)
        // An empty or unknown compass word is not a direction.
        XCTAssertNil(NWSUnits.degrees(fromCompass: try period(windDirection: "\"\"").windDirection ?? ""))
        XCTAssertNil(NWSUnits.degrees(fromCompass: "VRB"))
    }

    func testCelsiusAndFahrenheit() throws {
        XCTAssertEqual(try period(temperature: "32", unit: "\"F\"").tempC ?? 99, 0, accuracy: 1e-9)
        XCTAssertEqual(try period(temperature: "-4", unit: "\"F\"").tempC ?? 99, -20, accuracy: 1e-9)
        XCTAssertEqual(try period(temperature: "5", unit: "\"C\"").tempC ?? 99, 5, accuracy: 1e-9)
        XCTAssertEqual(try period(temperature: "5", unit: "\"c\"").tempC ?? 99, 5, accuracy: 1e-9)
        // No unit: weather.gov's hourly default is Fahrenheit.
        XCTAssertEqual(try period(temperature: "50", unit: "null").tempC ?? 99, 10, accuracy: 1e-9)
    }

    func testNullTemperatureAndUnreadableWindAreNil() throws {
        let p = try period(temperature: "null", windSpeed: "null", windDirection: "null")
        XCTAssertNil(p.tempC)
        XCTAssertNil(p.windMetersPerSecond)
        XCTAssertNil(p.windHighMetersPerSecond)
        XCTAssertNil(try period(windSpeed: "\"\"").windMetersPerSecond)
        XCTAssertNil(try period(windSpeed: "\"gusty\"").windMetersPerSecond)
    }

    func testNewerNumberWithUnitStyle() throws {
        let json = """
        {"startTime": "2026-12-15T22:00:00-06:00",
         "temperature": {"unitCode": "wmoUnit:degC", "value": 1.1},
         "windSpeed": {"unitCode": "wmoUnit:km_h-1", "minValue": 9, "maxValue": 18},
         "windDirection": "N"}
        """
        let p = try decode(ForecastPeriod.self, json)
        XCTAssertEqual(p.tempC ?? 99, 1.1, accuracy: 1e-9)
        XCTAssertEqual(p.windMetersPerSecond ?? -1, 2.5, accuracy: 1e-9)
        XCTAssertEqual(p.windHighMetersPerSecond ?? -1, 5, accuracy: 1e-9)

        let f = """
        {"startTime": "2026-12-15T22:00:00-06:00",
         "temperature": {"unitCode": "wmoUnit:degF", "value": 50},
         "windSpeed": {"unitCode": "wmoUnit:km_h-1", "value": 7.2}}
        """
        let q = try decode(ForecastPeriod.self, f)
        XCTAssertEqual(q.tempC ?? 99, 10, accuracy: 1e-9)
        XCTAssertEqual(q.windMetersPerSecond ?? -1, 2, accuracy: 1e-9)
        XCTAssertNil(q.windHighMetersPerSecond)

        let nulls = """
        {"startTime": "2026-12-15T22:00:00-06:00",
         "temperature": {"unitCode": "wmoUnit:degC", "value": null},
         "windSpeed": {"unitCode": "wmoUnit:km_h-1", "value": null}}
        """
        let n = try decode(ForecastPeriod.self, nulls)
        XCTAssertNil(n.tempC)
        XCTAssertNil(n.windMetersPerSecond)
    }

    func testWholeHourlyAnswerAndMissingStartTime() throws {
        let json = """
        {"@context": [], "type": "Feature", "geometry": null,
         "properties": {"units": "us", "forecastGenerator": "HourlyForecastGenerator",
          "periods": [
            {"startTime": "2026-12-15T22:00:00-06:00", "temperature": 34, "temperatureUnit": "F",
             "windSpeed": "5 to 10 mph", "windDirection": "SSW"},
            {"startTime": "2026-12-15T23:00:00-06:00", "temperature": 33, "temperatureUnit": "F",
             "windSpeed": "5 mph", "windDirection": "S"}
          ]}}
        """
        let a = try decode(HourlyShape.self, json)
        XCTAssertEqual(a.properties.periods.count, 2)
        XCTAssertEqual(a.properties.periods[1].windDirection, "S")
        // startTime is required: a period without it is not an hour the app can place.
        XCTAssertThrowsError(try decode(ForecastPeriod.self, #"{"temperature": 34, "windSpeed": "5 mph"}"#))
    }
}

// MARK: - Nearest station

final class Coverage3StationsTests: XCTestCase {

    func testFeatureIdentifierComesFirst() throws {
        let json = """
        {"type": "FeatureCollection",
         "features": [
           {"id": "https://api.weather.gov/stations/KAUS", "type": "Feature",
            "geometry": {"type": "Point", "coordinates": [-97.68, 30.18]},
            "properties": {"@id": "https://api.weather.gov/stations/KAUS", "@type": "wx:ObservationStation",
                           "stationIdentifier": "KAUS", "name": "Austin-Bergstrom International Airport",
                           "timeZone": "America/Chicago"}},
           {"id": "https://api.weather.gov/stations/KATT", "type": "Feature",
            "properties": {"stationIdentifier": "KATT"}}
         ],
         "observationStations": ["https://api.weather.gov/stations/KAUS",
                                 "https://api.weather.gov/stations/KATT"]}
        """
        XCTAssertEqual(try decode(StationsAnswer.self, json).firstStationID, "KAUS")
    }

    func testFallsBackToTheLinkList() throws {
        let json = #"{"features": [], "observationStations": ["https://api.weather.gov/stations/KEDC"]}"#
        XCTAssertEqual(try decode(StationsAnswer.self, json).firstStationID, "KEDC")
        let nullProps = #"{"features": [{"properties": null}], "observationStations": ["https://api.weather.gov/stations/KEDC"]}"#
        XCTAssertEqual(try decode(StationsAnswer.self, nullProps).firstStationID, "KEDC")
    }

    func testOddIdentifiersAreNeverUsedInALink() throws {
        let json = """
        {"features": [{"properties": {"stationIdentifier": "K AUS/../x"}}],
         "observationStations": ["https://api.weather.gov/stations/K%2FX"]}
        """
        XCTAssertNil(try decode(StationsAnswer.self, json).firstStationID)
        XCTAssertNil(try decode(StationsAnswer.self, "{}").firstStationID)
        XCTAssertFalse(StationsAnswer.isPlainID(""))
        XCTAssertFalse(StationsAnswer.isPlainID("ABCDEFGHIJKLM"))   // 13 characters
        XCTAssertTrue(StationsAnswer.isPlainID("ABCDEFGHIJKL"))
        XCTAssertFalse(StationsAnswer.isPlainID("KÅUS"))
    }
}

// MARK: - Station observations

final class Coverage3ObservationsTests: XCTestCase {

    /// One observation feature in the /stations/{id}/observations shape.
    private func feature(time: String = "2026-12-15T04:53:00+00:00",
                         temp: String = #"{"unitCode": "wmoUnit:degC", "value": 5.6, "qualityControl": "V"}"#,
                         speed: String = #"{"unitCode": "wmoUnit:km_h-1", "value": 18, "qualityControl": "V"}"#,
                         direction: String = #"{"unitCode": "wmoUnit:degree_(angle)", "value": 200, "qualityControl": "V"}"#) -> String {
        """
        {"id": "https://api.weather.gov/stations/KAUS/observations/\(time)", "type": "Feature",
         "geometry": {"type": "Point", "coordinates": [-97.68, 30.18]},
         "properties": {"@id": "https://api.weather.gov/stations/KAUS/observations/\(time)",
                        "station": "https://api.weather.gov/stations/KAUS",
                        "timestamp": "\(time)", "textDescription": "Clear",
                        "temperature": \(temp),
                        "dewpoint": {"unitCode": "wmoUnit:degC", "value": -1.1, "qualityControl": "V"},
                        "windDirection": \(direction),
                        "windSpeed": \(speed),
                        "windGust": {"unitCode": "wmoUnit:km_h-1", "value": null, "qualityControl": "Z"},
                        "barometricPressure": {"unitCode": "wmoUnit:Pa", "value": 102000, "qualityControl": "V"}}}
        """
    }

    private func readings(_ features: [String]) throws -> [ObservationReading] {
        try decode(ObservationsAnswer.self,
                   #"{"type": "FeatureCollection", "features": ["# + features.joined(separator: ",") + "]}").readings()
    }

    func testOrdinaryObservation() throws {
        let r = try readings([feature()])
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r[0].windSpeed, 5, accuracy: 1e-9)          // 18 km/h
        XCTAssertEqual(r[0].windFrom, 200)
        XCTAssertEqual(r[0].tempC, 5.6, accuracy: 1e-9)
        XCTAssertEqual(r[0].date, Date(timeIntervalSince1970: 1_797_310_380))  // 2026-12-15 04:53 UTC
    }

    func testFractionalSecondsAndZulu() throws {
        let r = try readings([feature(time: "2026-12-15T04:53:00.000+00:00"), feature(time: "2026-12-15T05:53:00Z")])
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r[1].date.timeIntervalSince(r[0].date), 3600)
    }

    func testCalmWithNullDirection() throws {
        let r = try readings([feature(speed: #"{"unitCode": "wmoUnit:km_h-1", "value": 0, "qualityControl": "V"}"#,
                                      direction: #"{"unitCode": "wmoUnit:degree_(angle)", "value": null, "qualityControl": "Z"}"#)])
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r[0].windSpeed, 0)
        XCTAssertNil(r[0].windFrom)
    }

    func testMissingOrOddDirectionIsNil() throws {
        let noDir = try readings([feature(direction: "null")])
        XCTAssertEqual(noDir.count, 1)
        XCTAssertNil(noDir[0].windFrom)
        XCTAssertNil(try readings([feature(direction: #"{"unitCode": "wmoUnit:degree_(angle)", "value": 400}"#)])[0].windFrom)
        XCTAssertNil(try readings([feature(direction: #"{"unitCode": "wmoUnit:degree_(angle)", "value": -10}"#)])[0].windFrom)
        XCTAssertEqual(try readings([feature(direction: #"{"unitCode": "wmoUnit:degree_(angle)", "value": 360}"#)])[0].windFrom, 0)
    }

    func testNullSpeedOrTemperatureDropsOnlyThatReading() throws {
        let r = try readings([
            feature(time: "2026-12-15T01:53:00+00:00",
                    speed: #"{"unitCode": "wmoUnit:km_h-1", "value": null, "qualityControl": "Z"}"#),
            feature(time: "2026-12-15T02:53:00+00:00",
                    temp: #"{"unitCode": "wmoUnit:degC", "value": null, "qualityControl": "Z"}"#),
            feature(time: "2026-12-15T03:53:00+00:00",
                    speed: #"{"unitCode": "wmoUnit:km_h-1", "value": -3}"#),
            feature(time: "2026-12-15T04:53:00+00:00")
        ])
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r.first?.windFrom, 200)
    }

    func testOtherUnits() throws {
        let r = try readings([
            feature(temp: #"{"unitCode": "wmoUnit:degF", "value": 41}"#,
                    speed: #"{"unitCode": "wmoUnit:m_s-1", "value": 3.5}"#),
            feature(speed: #"{"unitCode": "wmoUnit:kn", "value": 10}"#),
            feature(speed: #"{"value": 36}"#)                     // no unit: km/h, weather.gov's default
        ])
        XCTAssertEqual(r.count, 3)
        XCTAssertEqual(r[0].tempC, 5, accuracy: 1e-9)
        XCTAssertEqual(r[0].windSpeed, 3.5, accuracy: 1e-9)
        XCTAssertEqual(r[1].windSpeed, 5.14444, accuracy: 1e-9)
        XCTAssertEqual(r[2].windSpeed, 10, accuracy: 1e-9)
    }

    func testOneBrokenObservationDoesNotSpoilTheOthers() throws {
        let broken = #"{"type": "Feature", "properties": {"timestamp": 12, "temperature": "warm"}}"#
        let noProps = #"{"type": "Feature"}"#
        let badTime = feature(time: "yesterday")
        let r = try readings([broken, noProps, badTime, feature()])
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(try readings([]).count, 0)
        XCTAssertEqual(try decode(ObservationsAnswer.self, "{}").readings().count, 0)
    }
}

// MARK: - Catalog fuel words

final class Coverage3FuelShortTests: XCTestCase {
    private func entry(fuel: String) -> GeneratorCatalogEntry {
        GeneratorCatalogEntry(id: "x-y", brand: "X", model: "Y", aliases: nil, runningWatts: 3000,
                              startingWatts: nil, fuel: fuel, inverter: false, coFeature: nil,
                              coFeatureName: nil, ul2201Source: nil, source: "https://example.com/x",
                              sourceName: nil)
    }

    func testOrdinaryFuelText() {
        XCTAssertEqual(entry(fuel: "Gasoline").fuelShort, "Gasoline")
        XCTAssertEqual(entry(fuel: "Dual fuel (gasoline/propane)").fuelShort, "Dual fuel")
        XCTAssertEqual(entry(fuel: "  Tri fuel  (gas/propane/natural gas)").fuelShort, "Tri fuel")
    }

    func testTextStartingWithABracket() {
        // Was "odd)": split dropped the empty piece before "(".
        XCTAssertEqual(entry(fuel: "(odd)").fuelShort, "odd")
        XCTAssertEqual(entry(fuel: " (propane) ").fuelShort, "propane")
        XCTAssertEqual(entry(fuel: "() Gasoline").fuelShort, "Gasoline")
        XCTAssertEqual(entry(fuel: "(a) (b)").fuelShort, "a")
    }

    func testStrayBracketsAndEmptyText() {
        XCTAssertEqual(entry(fuel: "Gasoline)").fuelShort, "Gasoline")
        XCTAssertEqual(entry(fuel: "Propane (").fuelShort, "Propane")
        XCTAssertEqual(entry(fuel: "").fuelShort, "")
        XCTAssertEqual(entry(fuel: "   ").fuelShort, "")
        XCTAssertEqual(entry(fuel: "()").fuelShort, "")
        for f in ["(odd)", "(", ")", "((x))", "Gas (CARB"] {
            let s = entry(fuel: f).fuelShort
            XCTAssertFalse(s.contains("(") || s.contains(")"), "\(f) -> \(s)")
        }
        XCTAssertTrue(entry(fuel: "(odd)").caption.hasSuffix(" running · odd · regular"))
    }
}

// MARK: - The model's ppm for inputs that are not numbers

final class Coverage3ModelPPMTests: XCTestCase {
    func testNonNumberGeneratorRateNeverGivesAGreenNumber() throws {
        let m: GenSpotCOModel
        do { m = try CoreMLParityTests.predictor.get().0.coModel } catch {
            throw XCTSkip("GenSpotCO model not available: \(error)")
        }
        let w = Weather(windSpeed: 3, windFromDegrees: 270, outdoorTempC: 5)
        for q in [Double.nan, -.infinity] {
            let ppm = m.ppm(fromLog: 0.5, kgPerHour: q)
            XCTAssertTrue(ppm.isNaN, "kg/h \(q) -> \(ppm)")
            XCTAssertEqual(PPMText.number(ppm), "—")
            XCTAssertNotEqual(CoreMLPredictor.spotLevel(worstPPM: ppm, distanceToOutline: 30, weather: w,
                                                        m9: 67.774, featuresInRange: true), .lower)
        }
        XCTAssertEqual(m.ppm(fromLog: 1e6, kgPerHour: 1), 1_000_000)    // overflow: capped, still red
    }
}
