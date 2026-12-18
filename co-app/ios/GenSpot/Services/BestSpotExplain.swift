import Foundation
import CoreGraphics

/// Plain words for the SUGGESTED SPOT on the Results map (SpotHeat.bestSpot): why that square was
/// picked over the other green ("Lower risk") squares, and how far and which way to move the
/// generator to get there. Pure arithmetic and strings, no UI, so it is unit tested
/// (GenSpotTests/BestSpotExplainTests.swift).
///
/// The pick is a preference between squares, not a new rating: it only reorders squares that were already
/// green (SpotHeat.greenSpots: green, in the yard, outside the building, not past a shared wall,
/// SafetyRules.greenMinMeters or more from the outline). It can never add a square.
///
/// Honesty rules:
/// - The reason only names what the ordering really used (ranksBefore below, which IS the order
///   SpotHeat.bestSpot runs): how many of the 8 squares around it are also green (room for error
///   in where the generator really ends up), then the least estimated CO in the worst room, then
///   the shorter distance to the house outline. Wind and openings went into every square's
///   estimate but the ordering never compares them, so the reason never claims them.
/// - Two squares' estimated ppm are NOT a reason to prefer one: green needs an estimate under
///   about 0.07-0.13 ppm and the model's typical error is about 2.3 times
///   (model/validation/frozen_house/RESULTS.md), so a difference that small is below what the
///   model can tell apart. ppm only breaks a tie between equally roomy squares, and is never shown.
/// - Directions use compass words only when the plan's north is trusted (HouseModel.isNorthKnown,
///   through HouseModel.compassWord). Otherwise they name the side of the plan as drawn (the
///   Results map is the plan with its top up), never a compass word that could be wrong.
enum BestSpotExplain {

    /// One green square as the ranking sees it.
    struct Spot: Equatable {
        /// Estimated peak ppm in the worst room with the generator there; nil if none.
        var worstPPM: Double?
        /// Metres from the square to the house outline box (HouseModel.distanceToOutline).
        var distanceToOutline: Double
        /// How many of the 8 squares one grid step away are also green (0...8): room for error in
        /// where the generator really ends up.
        var greenNeighbors: Int = 0
        /// The yard grid's step in metres (0 when unknown); only used to say "N ft each way".
        var gridStep: Double = 0
    }

    /// All 8 neighbours green: the square sits well inside the lower-risk area.
    static let fullNeighborhood = 8

    /// A line for the screen and the same line for VoiceOver (words, not "ft" or "·").
    struct Line: Equatable {
        var text: String
        var spoken: String
    }

    /// Two ppm values closer than this count as a tie (then the shorter distance wins).
    static let ppmTieTolerance = 1e-9

    /// THE suggested-spot order (SpotHeat.bestSpot uses exactly this): true when `a` comes before `b`.
    ///   1. more green squares around it (room for error);
    ///   2. on a tie, the least estimated ppm in the worst room (a square with no ppm after one with);
    ///   3. on a tie, the nearer square to the house outline (a shorter cord run).
    static func ranksBefore(_ a: Spot, _ b: Spot) -> Bool {
        if a.greenNeighbors != b.greenNeighbors { return a.greenNeighbors > b.greenNeighbors }
        switch (a.worstPPM, b.worstPPM) {
        case let (x?, y?):
            if abs(x - y) > ppmTieTolerance { return x < y }
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        case (.none, .none):
            break
        }
        return a.distanceToOutline < b.distanceToOutline
    }

    // MARK: Why this spot

    /// Why `best` was picked over the other green squares in `green` (which should include it):
    ///   - the only one:       "The only lower-risk spot in this yard"
    ///   - 8 green neighbours: "Lower risk all around it, about 5 ft each way"
    ///   - fewer:              "Most room for error of the 12 lower-risk spots"
    /// nil when there is nothing honest to say (no green squares, or a broken number).
    static func reason(best: Spot, among green: [Spot]) -> Line? {
        guard !green.isEmpty, best.distanceToOutline.isFinite else { return nil }
        let n = max(green.count, 1)
        if n == 1 {
            let s = "The only lower-risk spot in this yard"
            return Line(text: s, spoken: s + ".")
        }
        if best.greenNeighbors >= fullNeighborhood {
            if let ft = wholeFeet(step: best.gridStep) {
                let unit = ft == 1 ? "foot" : "feet"
                return Line(text: "Lower risk all around it, about \(ft) ft each way",
                            spoken: "Lower risk all around it, about \(ft) \(unit) each way.")
            }
            let s = "Lower risk all around it"
            return Line(text: s, spoken: s + ".")
        }
        let s = "Most room for error of the \(n) lower-risk spots"
        return Line(text: s, spoken: s + ".")
    }

    /// The grid step in whole feet (at least 1); nil when unknown or broken.
    static func wholeFeet(step metres: Double) -> Int? {
        guard metres.isFinite, metres > 0, metres < 1_000 else { return nil }
        return max(1, Int((metres / 0.3048).rounded()))
    }

    /// The extra line under the suggested spot when it has fewer than 8 green neighbours: it sits
    /// at the edge of the lower-risk area, so a small error in where the generator is put could
    /// leave it outside. nil when all 8 neighbours are green.
    static func edgeLine(best: Spot) -> Line? {
        guard best.greenNeighbors < fullNeighborhood else { return nil }
        let s = "At the edge of the lower-risk area. Measure the distance when you place it."
        return Line(text: s, spoken: s)
    }

    // MARK: How to get there

    /// A move length in feet, rounded the way it is shown: whole feet under 10 ft, the nearest
    /// 5 ft from there. 0 means "already there" (under half a foot). nil for a broken number.
    static func roundedFeet(metres: Double) -> Int? {
        guard metres.isFinite, metres >= 0 else { return nil }
        let ft = metres / 0.3048
        guard ft < 100_000 else { return nil }
        if ft < 0.5 { return 0 }
        if ft < 10 { return max(1, Int(ft.rounded())) }
        return Int((ft / 5).rounded()) * 5
    }

    /// How far and which way from the generator's spot `from` to the suggested spot `to` (plan metres):
    ///   - north known:     "About 18 ft north-west of where it is now"
    ///   - north not known: "About 18 ft toward the top-left of the plan"
    ///   - same spot:       "You're already there"
    /// nil for broken coordinates.
    static func move(from: CGPoint, to: CGPoint, house: HouseModel) -> Line? {
        guard from.x.isFinite, from.y.isFinite, to.x.isFinite, to.y.isFinite else { return nil }
        let v = CGVector(dx: to.x - from.x, dy: to.y - from.y)
        guard let feet = roundedFeet(metres: Double(hypot(v.dx, v.dy))) else { return nil }
        if feet == 0 {
            return Line(text: "You're already there", spoken: "The generator is already at the suggested spot.")
        }
        let unit = feet == 1 ? "foot" : "feet"
        if let word = house.compassWord(forPlanDirection: v) {
            return Line(text: "About \(feet) ft \(word) of where it is now",
                        spoken: "About \(feet) \(unit) \(word) of where it is now.")
        }
        let side = HouseModel.planSideWord(v)
        return Line(text: "About \(feet) ft toward the \(side) of the plan",
                    spoken: "About \(feet) \(unit) from where it is now, toward the \(side) of the plan.")
    }
}
