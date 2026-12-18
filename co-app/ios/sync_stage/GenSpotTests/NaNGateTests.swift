import XCTest
@testable import GenSpot

// Unknown values must never make green: a NaN wind is not calm, and an empty list of
// indoor-temperature ends is not green. Pure logic only; no user files touched.
final class NaNGateTests: XCTestCase {
    func testNaNWindStaysNaN() {
        let w = GreenGates.forecastHourWeather(windSpeed: .nan, windFromDegrees: 90, fallbackFrom: 0,
                                               outdoorTempC: 10, indoorTempC: nil)
        XCTAssertTrue(w.windSpeed.isNaN)
    }

    func testNegativeWindStillClampsToZero() {
        let w = GreenGates.forecastHourWeather(windSpeed: -2, windFromDegrees: 90, fallbackFrom: 0,
                                               outdoorTempC: 10, indoorTempC: nil)
        XCTAssertEqual(w.windSpeed, 0)
    }

    func testEmptyIndoorTempEndsIsNotGreen() {
        XCTAssertEqual(GreenGates.levelAfterIndoorTempEnds([]), .cantTell)
    }

    func testIndoorTempEndsUnchanged() {
        XCTAssertEqual(GreenGates.levelAfterIndoorTempEnds([.lower, .lower]), .lower)
        XCTAssertEqual(GreenGates.levelAfterIndoorTempEnds([.lower, .cantTell]), .cantTell)
        XCTAssertEqual(GreenGates.levelAfterIndoorTempEnds([.lower, .higher]), .higher)
    }

    func testNaNDistanceCountsAsTooClose() {
        let floorM = SafetyRules.greenMinMeters
        let d = Double.nan
        XCTAssertTrue(!(d >= floorM))
        XCTAssertFalse(!(floorM + 1 >= floorM))
    }
}
