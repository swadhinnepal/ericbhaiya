import Foundation
import CoreGraphics

/// Two short captions on the Results screen that show where Heme differs from a plain distance
/// rule ("stay 20 ft away"). Pure arithmetic and strings, no UI, so it is unit tested
/// (GenSpotTests/RuleCompareTests.swift). Neither line changes a level: they only describe the
/// answer that is already on screen.
///
/// Evidence behind the idea: in the simulation tests on 6 never-seen NIST house plans, the 20 ft
/// rule alone passed spots that Heme rated High risk (model/validation/frozen_house/RESULTS.md,
/// section 3). That is a simulation result, not a measurement, so the lines make no number claim.
///
/// Wording rules: never the word "safe"; nothing reads as an okay; High risk stays High risk.
enum RuleCompare {

    /// The line under a High risk headline when the generator is already past 20 ft.
    static let pastTwentyFeetText = "Past 20 ft, and still High risk. 20 ft is a minimum, not a promise."

    /// "Past 20 ft, and still High risk. ..." only for a real High risk answer at the CPSC 20 ft
    /// floor or farther (SafetyRules.cpscFloorMeters, finite), never for the working stand-in or an
    /// answer where the model did not run. nil otherwise.
    static func spotLine(level: RiskLevel, distanceToOutline: Double,
                         isWorking: Bool, didNotRun: Bool) -> String? {
        guard level == .higher, !isWorking, !didNotRun else { return nil }
        guard distanceToOutline.isFinite, distanceToOutline >= SafetyRules.cpscFloorMeters else { return nil }
        return pastTwentyFeetText
    }

    /// Width of one distance band, in feet.
    static let bandFeet = 5.0

    /// "At about N ft, Heme rates part of your yard High risk and part not. Distance alone can't
    /// tell them apart." Looks only at yard squares that are outside the building, not past a
    /// shared wall and at least 20 ft out (SafetyRules.cpscFloorMeters), grouped by distance to the
    /// outline in 5 ft bands (20-25, 25-30, ...). Takes the nearest band that holds at least 2 High
    /// risk squares and at least 2 squares that are not High risk; N is that band's middle in whole
    /// feet (22.5 rounds up). nil when north is unknown, when the answer is a worst-of-directions
    /// sweep (`sweptWind` set), or when no band qualifies.
    static func sameDistanceLine(zone: [ZoneCell], house: HouseModel, yard: YardExtent,
                                 sweptWind: Prediction.SweptWind?) -> (text: String, spoken: String)? {
        guard house.isNorthKnown, sweptWind == nil, !zone.isEmpty else { return nil }
        let area = SpotHeat.yardRect(yard, house: house)
        let barriers = SharedWalls.barriers(house)
        var red: [Int: Int] = [:]
        var other: [Int: Int] = [:]
        for c in zone {
            let p = c.center
            guard p.x.isFinite, p.y.isFinite, area.contains(p),
                  !SpotHeat.isInsideBuilding(p, house: house),
                  !SharedWalls.isBlocked(p, barriers: barriers) else { continue }
            let d = house.distanceToOutline(from: p)
            guard d.isFinite, d >= SafetyRules.cpscFloorMeters else { continue }
            let ft = d / 0.3048
            guard ft < 100_000 else { continue }
            let band = Int((ft / bandFeet).rounded(.down))
            if c.level == .higher { red[band, default: 0] += 1 } else { other[band, default: 0] += 1 }
        }
        let qualifying = red.keys.filter { (red[$0] ?? 0) >= 2 && (other[$0] ?? 0) >= 2 }
        guard let band = qualifying.min() else { return nil }
        let middle = Int((Double(band) * bandFeet + bandFeet / 2).rounded())
        let text = "At about \(middle) ft, Heme rates part of your yard High risk and part not. Distance alone can't tell them apart."
        let spoken = "At about \(middle) feet, Heme rates part of your yard High risk and part not. Distance alone can't tell them apart."
        return (text, spoken)
    }
}
