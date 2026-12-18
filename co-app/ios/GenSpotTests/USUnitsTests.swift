import XCTest
@testable import GenSpot

/// F1-H: weather and areas are shown and spoken in U.S. units (mph, °F, sq ft). Inside the app
/// everything stays m/s, °C and m², so these tests only look at the words, plus one check that the
/// model's inputs are not touched by the caption code.
final class USUnitsTests: XCTestCase {
    func testWindConversions() {
        XCTAssertEqual(USUnits.mphText(metersPerSecond: 0), "0")
        XCTAssertEqual(USUnits.mphText(metersPerSecond: 1.9), "4")
        XCTAssertEqual(USUnits.mphText(metersPerSecond: 10), "22")
        XCTAssertEqual(USUnits.mphShown(1.9), "4 mph")
        XCTAssertEqual(USUnits.mphSpoken(1.9), "4 miles per hour")
        XCTAssertEqual(USUnits.mphSpoken(0.44704), "1 mile per hour")
    }

    func testTemperatureConversions() {
        XCTAssertEqual(USUnits.fahrenheitText(celsius: -10), "14")
        XCTAssertEqual(USUnits.fahrenheitText(celsius: 0), "32")
        XCTAssertEqual(USUnits.fahrenheitText(celsius: 2), "36")
        XCTAssertEqual(USUnits.fahrenheitText(celsius: 35), "95")
        XCTAssertEqual(USUnits.fahrenheitShown(2), "36°F")
        XCTAssertEqual(USUnits.fahrenheitSpoken(2), "36 degrees Fahrenheit")
    }

    func testAreaConversions() {
        XCTAssertEqual(USUnits.squareFeetText(squareMeters: 1.2), "13")      // 12.9 sq ft
        XCTAssertEqual(USUnits.squareFeetText(squareMeters: 1.0), "11")
        XCTAssertEqual(USUnits.squareFeetText(squareMeters: 0.5), "5.4")     // small areas keep a decimal
        XCTAssertEqual(USUnits.squareFeetText(squareMeters: 0.04), "0.4")    // smallest trained window
        XCTAssertEqual(USUnits.squareFeetText(squareMeters: 0), "0.0")
        XCTAssertEqual(USUnits.squareFeetShown(1.2), "13 sq ft")
    }

    func testNotARealNumberGivesDashes() {
        for bad in [Double.nan, .infinity, -.infinity] {
            XCTAssertEqual(USUnits.mphText(metersPerSecond: bad), "--")
            XCTAssertEqual(USUnits.fahrenheitText(celsius: bad), "--")
            XCTAssertEqual(USUnits.squareFeetText(squareMeters: bad), "--")
            XCTAssertEqual(USUnits.mphSpoken(bad), "speed not known")
            XCTAssertEqual(USUnits.fahrenheitSpoken(bad), "temperature not known")
        }
        // huge but finite values are capped, never a trap
        XCTAssertEqual(USUnits.mphText(metersPerSecond: 1e300), "1000000")
        XCTAssertEqual(USUnits.fahrenheitText(celsius: -1e300), "-1000000")
        XCTAssertEqual(USUnits.squareFeetText(squareMeters: 1e300), "1000000")
        // a value that overflows when converted is "--", not a trap
        XCTAssertEqual(USUnits.squareFeetText(squareMeters: Double.greatestFiniteMagnitude), "--")
        XCTAssertEqual(USUnits.fahrenheitText(celsius: Double.greatestFiniteMagnitude), "--")
    }

    func testCaptionSpeaksAndShowsUSUnits() {
        let w = Weather(windSpeed: 1.9, windFromDegrees: 202.5, outdoorTempC: 2)
        let line = PlaceWeatherCaption.line(label: "TONIGHT", weather: w, northKnown: true)
        XCTAssertEqual(line.text, "TONIGHT · WIND 4 MPH FROM SSW · 36°F")
        XCTAssertEqual(line.spoken, "Tonight: wind 4 miles per hour from SSW, 36 degrees Fahrenheit")
        for t in [line.text, line.spoken] {
            XCTAssertTrue(t.uppercased().contains("MPH") || t.contains("miles per hour"))
            XCTAssertFalse(t.contains("M/S"))
            XCTAssertFalse(t.contains("°C"))
            XCTAssertFalse(t.contains("Celsius"))
            XCTAssertFalse(t.contains("meters"))
        }
    }

    func testCaptionKeepsItsOtherWordings() {
        let w = Weather(windSpeed: 1.9, windFromDegrees: 202.5, outdoorTempC: 2)
        let unknown = PlaceWeatherCaption.line(label: "TONIGHT", weather: w, northKnown: false)
        XCTAssertEqual(unknown.text, "TONIGHT · WIND 4 MPH · WORST OF 8 WIND DIRECTIONS · NORTH NOT SET · 36°F")
        var missing = w
        missing.windDirectionMissing = true
        let none = PlaceWeatherCaption.line(label: "TONIGHT", weather: missing, northKnown: true)
        XCTAssertEqual(none.text, "TONIGHT · WIND 4 MPH NO DIRECTION · 36°F")
        XCTAssertTrue(none.spoken.contains("no direction in the forecast"))
    }

    /// A direction that is NaN or infinite counts as missing for the green gate
    /// (GreenGates.directionIsMissing); the words must say "NO DIRECTION" too, not the stand-in
    /// "FROM N". Shown text only: the level and the gate are not touched.
    func testNonFiniteDirectionIsShownAsNoDirection() {
        for d in [Double.nan, .infinity, -.infinity] {
            let w = Weather(windSpeed: 1.9, windFromDegrees: d, outdoorTempC: 2)
            XCTAssertFalse(w.windDirectionMissing)
            XCTAssertTrue(GreenGates.directionIsMissing(w))
            let line = PlaceWeatherCaption.line(label: "TONIGHT", weather: w, northKnown: true)
            XCTAssertEqual(line.text, "TONIGHT · WIND 4 MPH NO DIRECTION · 36°F", "\(d)")
            XCTAssertTrue(line.spoken.contains("no direction in the forecast"), line.spoken)
            XCTAssertFalse(line.text.contains(" FROM "), line.text)
            XCTAssertFalse(line.spoken.contains(" from "), line.spoken)
        }
        // a real direction is still named
        let ok = Weather(windSpeed: 1.9, windFromDegrees: 90, outdoorTempC: 2)
        XCTAssertTrue(PlaceWeatherCaption.line(label: "TONIGHT", weather: ok, northKnown: true).text.contains("FROM E"))
        // the flag and the stand-in direction stay what they were (no gate or level changes)
        var nan = ok
        nan.windFromDegrees = .nan
        XCTAssertFalse(nan.windDirectionMissing)
    }

    func testHistoryWindTextUsesMphAndNoDirectionForNonFinite() {
        let p = Prediction(rooms: [], overall: .cantTell, headline: "", nearestOpeningMeters: 7,
                           isPlaceholder: false, openingIntensity: [:], zone: [])
        let w = Weather(windSpeed: 1.9, windFromDegrees: 225, outdoorTempC: 2)
        var r = PredictionRecord(prediction: p, weather: w, generatorType: .conventional, usingDemoHouse: false)
        XCTAssertEqual(r.windText, "wind 4 mph from SW")
        r.windFromDegrees = .nan
        XCTAssertEqual(r.windText, "wind 4 mph, no direction")
        r.windFromDegrees = 225
        r.windSpeed = .nan
        XCTAssertEqual(r.windText, "wind -- mph from SW")
    }

    func testNoShownWordSaysSafe() {
        let w = Weather(windSpeed: 1, windFromDegrees: .nan, outdoorTempC: .nan)
        let line = PlaceWeatherCaption.line(label: "NOW", weather: w, northKnown: true)
        for t in [line.text, line.spoken, USUnits.mphSpoken(3), USUnits.fahrenheitSpoken(3), USUnits.squareFeetShown(1)] {
            XCTAssertFalse(t.lowercased().contains("safe"))
        }
    }

    /// The model's inputs stay m/s and °C: building a caption leaves the weather untouched.
    func testCaptionDoesNotChangeTheWeatherValues() {
        let w = Weather(windSpeed: 1.9, windFromDegrees: 202.5, outdoorTempC: 2)
        _ = PlaceWeatherCaption.line(label: "TONIGHT", weather: w, northKnown: true)
        XCTAssertEqual(w.windSpeed, 1.9)
        XCTAssertEqual(w.outdoorTempC, 2)
        XCTAssertEqual(w.windFromDegrees, 202.5)
    }
}
