import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import GenSpot

// PlacementTests.swift
//
// Pure logic behind placing the generator (runs on Linux and in Xcode; no Core ML, no user data):
//   - HouseDistanceCue: in AR (1 m drift) "under 20 ft" lasts until 20 ft + the drift; the Place
//     screens keep 20 ft; distances that aren't real numbers show no number and never trap
//   - PlaceWeatherCaption: the weather line and the whole-number helpers never trap

final class PlacementTests: XCTestCase {

    private let drift = SafetyRules.arDriftMeters

    // MARK: - HouseDistanceCue in AR (position uncertainty)

    func testPlaceScreensKeepThe20FootLine() {
        XCTAssertEqual(HouseDistanceCue(meters: SafetyRules.cpscFloorMeters - 0.01), .under20ft)
        XCTAssertEqual(HouseDistanceCue(meters: SafetyRules.cpscFloorMeters), .clear)
        XCTAssertEqual(HouseDistanceCue.feet(SafetyRules.cpscFloorMeters), 20)
        XCTAssertEqual(HouseDistanceCue.under20ftLimit(positionUncertainty: 0), SafetyRules.cpscFloorMeters)
    }

    func testARSaysUnder20FeetUntil20FeetPlusTheDrift() {
        let limit = SafetyRules.cpscFloorMeters + drift
        XCTAssertEqual(HouseDistanceCue.under20ftLimit(positionUncertainty: drift), limit, accuracy: 1e-12)
        // 20 ft on the plan, but in AR it could really be about 17 ft: still "under 20 ft"
        for d in [SafetyRules.cpscFloorMeters, 6.5, 7.0, limit - 0.001] {
            XCTAssertEqual(HouseDistanceCue(meters: d, positionUncertainty: drift), .under20ft, "\(d) m")
            XCTAssertEqual(HouseDistanceCue.feet(d, positionUncertainty: drift), 19, "\(d) m")
        }
        XCTAssertEqual(HouseDistanceCue(meters: limit, positionUncertainty: drift), .clear)
        XCTAssertEqual(HouseDistanceCue.feet(limit, positionUncertainty: drift), 23)   // 7.1 m = 23.3 ft
        // the 3 ft rule keeps the measured distance, like the predictors
        XCTAssertEqual(HouseDistanceCue(meters: 1.0, positionUncertainty: drift), .under20ft)
        XCTAssertEqual(HouseDistanceCue(meters: 0.5, positionUncertainty: drift), .tooClose)
        XCTAssertEqual(HouseDistanceCue.feet(0.9, positionUncertainty: drift), 2)
    }

    func testARNeverReads20FeetBeforeTheCueClears() {
        var d = 0.0
        while d < 12 {
            let cue = HouseDistanceCue(meters: d, positionUncertainty: drift)
            let ft = HouseDistanceCue.feet(d, positionUncertainty: drift)
            if ft >= 20 { XCTAssertEqual(cue, .clear, "\(d) m") }
            if cue == .clear { XCTAssertGreaterThanOrEqual(d, SafetyRules.cpscFloorMeters + drift) }
            XCTAssertLessThanOrEqual(Double(ft) * 0.3048, d + 1e-9, "never overstates at \(d) m")
            d += 0.01
        }
    }

    func testStrangeUncertaintyNeverEndsTheUnder20FootCueEarly() {
        // a negative uncertainty counts as 0, one that isn't a real number never clears
        XCTAssertEqual(HouseDistanceCue(meters: SafetyRules.cpscFloorMeters, positionUncertainty: -5), .clear)
        XCTAssertEqual(HouseDistanceCue(meters: SafetyRules.cpscFloorMeters - 0.01, positionUncertainty: -5), .under20ft)
        XCTAssertEqual(HouseDistanceCue(meters: 50, positionUncertainty: .nan), .under20ft)
        XCTAssertEqual(HouseDistanceCue(meters: 50, positionUncertainty: .infinity), .under20ft)
        XCTAssertEqual(HouseDistanceCue.feet(50, positionUncertainty: .nan), 19)
    }

    // MARK: - HouseDistanceCue crash guards

    func testDistanceThatIsNotARealNumberShowsNoNumber() {
        for d in [Double.nan, .infinity, -.infinity, .signalingNaN] {
            XCTAssertNil(HouseDistanceCue.shownFeet(d), "\(d)")
            XCTAssertNil(HouseDistanceCue.shownFeet(d, positionUncertainty: drift), "\(d)")
            XCTAssertEqual(HouseDistanceCue.feet(d), 0, "\(d)")     // used as a number only, never shown
            // treated like the predictors treat it (High risk), never as clear of 20 ft
            XCTAssertEqual(HouseDistanceCue(meters: d), .tooClose, "\(d)")
        }
    }

    func testHugeAndNegativeDistancesNeverTrap() {
        XCTAssertEqual(HouseDistanceCue.shownFeet(1e300), 1_000_000)
        XCTAssertEqual(HouseDistanceCue.shownFeet(.greatestFiniteMagnitude), 1_000_000)
        XCTAssertEqual(HouseDistanceCue.shownFeet(-3), 0)
        XCTAssertEqual(HouseDistanceCue(meters: -3), .tooClose)
        XCTAssertEqual(HouseDistanceCue.shownFeet(SafetyRules.cpscFloorMeters - 0.01), 19)
    }

    // MARK: - PlaceWeatherCaption (moved to Services/NorthSafety.swift so it is tested here)

    func testWeatherLineReadsTheRealValues() {
        let w = Weather(windSpeed: 1.9, windFromDegrees: 202.5, outdoorTempC: 2)
        let known = PlaceWeatherCaption.line(label: "TONIGHT", weather: w, northKnown: true)
        XCTAssertEqual(known.text, "TONIGHT · WIND 1.9 M/S FROM SSW · 2°C")
        XCTAssertEqual(known.spoken, "Tonight: wind 1.9 meters per second from SSW, 2 degrees Celsius")
        let unknown = PlaceWeatherCaption.line(label: "TONIGHT", weather: w, northKnown: false)
        XCTAssertEqual(unknown.text, "TONIGHT · WIND 1.9 M/S · WORST OF 8 WIND DIRECTIONS · NORTH NOT SET · 2°C")
        XCTAssertFalse(unknown.text.contains("SSW"))
        XCTAssertFalse(unknown.spoken.contains("SSW"))
        var missing = w
        missing.windDirectionMissing = true
        XCTAssertEqual(PlaceWeatherCaption.line(label: "TONIGHT", weather: missing, northKnown: true).text,
                       "TONIGHT · WIND 1.9 M/S NO DIRECTION · 2°C")
    }

    func testWeatherLineWithBadNumbersNeverTraps() {
        for t in [Double.nan, .infinity, -.infinity] {
            let line = PlaceWeatherCaption.line(label: "TONIGHT",
                                                weather: Weather(windSpeed: 1, windFromDegrees: .nan, outdoorTempC: t),
                                                northKnown: true)
            XCTAssertTrue(line.text.hasSuffix("· --°C"), line.text)
            XCTAssertTrue(line.spoken.hasSuffix("temperature not known"), line.spoken)
        }
        let huge = PlaceWeatherCaption.line(label: "NOW", weather: Weather(windSpeed: 1, windFromDegrees: 90,
                                                                          outdoorTempC: 1e300), northKnown: true)
        XCTAssertTrue(huge.text.hasSuffix("· 1000000°C"), huge.text)
    }

    func testWholeNumbersNeverTrap() {
        XCTAssertEqual(PlaceWeatherCaption.whole(2.5), 3)
        XCTAssertEqual(PlaceWeatherCaption.whole(-2.5), -3)
        XCTAssertEqual(PlaceWeatherCaption.whole(359.9, .towardZero), 359)
        XCTAssertNil(PlaceWeatherCaption.whole(.nan))
        XCTAssertNil(PlaceWeatherCaption.whole(.infinity))
        XCTAssertNil(PlaceWeatherCaption.whole(-.infinity))
        XCTAssertEqual(PlaceWeatherCaption.whole(1e300), 1_000_000)
        XCTAssertEqual(PlaceWeatherCaption.whole(-.greatestFiniteMagnitude), -1_000_000)
        XCTAssertEqual(PlaceWeatherCaption.wholeText(.nan), "--")
        XCTAssertEqual(PlaceWeatherCaption.wholeText(21.4), "21")
        // the Place screen's mph and °F conversions with hand-set extremes
        XCTAssertEqual(PlaceWeatherCaption.wholeText(Double.greatestFiniteMagnitude / 0.44704), "--")  // inf
        XCTAssertEqual(PlaceWeatherCaption.wholeText(1e308 * 9 / 5 + 32), "--")
    }

    func testShownWordsNeverSaySafe() {
        let lines = [PlaceWeatherCaption.line(label: "TONIGHT", weather: Weather(windSpeed: 1, windFromDegrees: 0,
                                                                                 outdoorTempC: .nan), northKnown: false)]
        for l in lines {
            XCTAssertFalse(l.text.lowercased().contains("safe"))
            XCTAssertFalse(l.spoken.lowercased().contains("safe"))
        }
    }
}
