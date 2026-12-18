import Foundation

/// U.S. units for the words on screen and the words VoiceOver speaks (F1-H).
///
/// Everything inside the app stays in m/s, degrees Celsius and square metres (the model was
/// trained in those, and its 30 inputs must not change). Only the text a person reads or hears is
/// converted here. Pure and Foundation-only, so the Linux check compiles and tests it.
///
/// Each function returns the NUMBER as text (the caller adds " mph", "°F", " sq ft"), and "--" for
/// a value that isn't a real number. A value is capped at +-1,000,000 before it is turned into a
/// whole number, so a huge hand-set or damaged value can never trap `Int(...)`.
enum USUnits {
    /// 1 mph = 0.44704 m/s (exact, by definition).
    static let metersPerSecondPerMph = 0.44704
    /// 1 m² = 10.7639 sq ft (1 m = 3.28084 ft, squared).
    static let squareFeetPerSquareMeter = 10.7639

    // MARK: numbers

    /// Wind speed in whole miles per hour: 1.9 m/s -> "4", 10 m/s -> "22".
    static func mphText(metersPerSecond v: Double) -> String {
        PlaceWeatherCaption.wholeText(v / metersPerSecondPerMph)
    }

    /// Temperature in whole degrees Fahrenheit: 2 °C -> "36", 0 -> "32", 35 -> "95".
    static func fahrenheitText(celsius c: Double) -> String {
        PlaceWeatherCaption.wholeText(c * 9 / 5 + 32)
    }

    /// Area in square feet: whole numbers from 10 sq ft up ("13"), one decimal below that ("0.4"),
    /// because the smallest windows the model saw are under 1 sq ft and "0" would be wrong.
    static func squareFeetText(squareMeters a: Double) -> String {
        let sqft = a * squareFeetPerSquareMeter
        guard sqft.isFinite else { return "--" }
        if abs(sqft) < 10 { return String(format: "%.1f", sqft) }
        return PlaceWeatherCaption.wholeText(sqft)
    }

    // MARK: sentences

    /// "4 mph" (or "-- mph").
    static func mphShown(_ metersPerSecond: Double) -> String {
        mphText(metersPerSecond: metersPerSecond) + " mph"
    }

    /// "4 miles per hour" (or "-- miles per hour": VoiceOver reads the dashes as nothing, so a bad
    /// value says "not known" instead).
    static func mphSpoken(_ metersPerSecond: Double) -> String {
        let t = mphText(metersPerSecond: metersPerSecond)
        return t == "--" ? "speed not known" : (t == "1" ? "1 mile per hour" : "\(t) miles per hour")
    }

    /// "36°F" (or "--°F").
    static func fahrenheitShown(_ celsius: Double) -> String {
        fahrenheitText(celsius: celsius) + "°F"
    }

    /// "36 degrees Fahrenheit" (or "temperature not known").
    static func fahrenheitSpoken(_ celsius: Double) -> String {
        let t = fahrenheitText(celsius: celsius)
        return t == "--" ? "temperature not known" : "\(t) degrees Fahrenheit"
    }

    /// "13 sq ft" (or "-- sq ft").
    static func squareFeetShown(_ squareMeters: Double) -> String {
        squareFeetText(squareMeters: squareMeters) + " sq ft"
    }
}
