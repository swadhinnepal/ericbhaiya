import Foundation

/// How a predicted ppm number is shown. A model estimate under 1 ppm is never shown as "0":
/// "0 ppm" reads as a measured zero, and the validation has green misses where the truth was
/// far higher. Under 1 it says "under 1" (the same rule as SafetyRules.ppmWords). Foundation only.
///
/// A value that is not a number (NaN) or is minus infinity is not an estimate at all, so it shows
/// "—" / "ppm unknown", never "<1", "under 1" or "0": a broken number must not read as low CO.
/// Plus infinity (an overflow of a huge estimate) shows the 1,000,000 cap, like SafetyRules.displayPPM.
enum PPMText {
    /// Shown for the big number when the estimate is not a usable number.
    static let unknownNumber = "—"
    /// The same, in rows and lists.
    static let unknownWithUnit = "ppm unknown"
    /// The same, for VoiceOver.
    static let unknownSpoken = "an unknown number of parts per million"

    /// True when `ppm` is not a usable estimate: NaN or minus infinity (what SafetyRules.displayPPM
    /// turns into NaN).
    static func isUnknown(_ ppm: Double) -> Bool { ppm.isNaN || ppm == -.infinity }

    /// The clamp SafetyRules.displayPPM applies to a usable value (+infinity -> 1,000,000,
    /// 0...1,000,000), repeated here so the file stands alone and Int(...) can never trap.
    /// Callers check isUnknown first; NaN / -infinity are never passed to Int(...).
    private static func clamped(_ ppm: Double) -> Double {
        guard ppm.isFinite else { return ppm > 0 ? 1_000_000 : 0 }
        return min(max(0, ppm), 1_000_000)
    }

    /// True when the shown number would round down to 0. False for an unknown value (it shows "—").
    static func isUnderOne(_ ppm: Double) -> Bool { !isUnknown(ppm) && clamped(ppm) < 1 }

    /// The big number: "<1", the whole number ("14"), or "—" when unknown.
    static func number(_ ppm: Double) -> String {
        if isUnknown(ppm) { return unknownNumber }
        return isUnderOne(ppm) ? "<1" : "\(Int(clamped(ppm)))"
    }

    /// With the unit, for rows and lists: "under 1 ppm", "14 ppm", or "ppm unknown".
    static func withUnit(_ ppm: Double) -> String {
        if isUnknown(ppm) { return unknownWithUnit }
        return isUnderOne(ppm) ? "under 1 ppm" : "\(Int(clamped(ppm))) ppm"
    }

    /// For VoiceOver: "under 1 part per million, an estimate", "14 parts per million", or
    /// "an unknown number of parts per million".
    static func spoken(_ ppm: Double) -> String {
        if isUnknown(ppm) { return unknownSpoken }
        return isUnderOne(ppm) ? "under 1 part per million, an estimate" : "\(Int(clamped(ppm))) parts per million"
    }

    /// The full VoiceOver phrase: "Predicted peak, an estimate, 14 parts per million",
    /// "Predicted peak, under 1 part per million, an estimate", or "Predicted peak, unknown".
    static func spokenPeak(_ ppm: Double) -> String {
        if isUnknown(ppm) { return "Predicted peak, unknown" }
        return isUnderOne(ppm) ? "Predicted peak, \(spoken(ppm))" : "Predicted peak, an estimate, \(spoken(ppm))"
    }
}
