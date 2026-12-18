import Foundation
import CoreGraphics

// HouseNorth.swift
//
// Where true north is on the house plan, and the ONE place where a compass direction (the wind
// from the National Weather Service, a compass word on the screen) is turned into a direction on
// the plan, and back.
//
// Why this is needed: the plan comes from RoomPlan/ARKit. ARKit's horizontal axes point wherever
// the phone faced when the scan started, and ScanConverter then turns the plan so the main walls
// run along x and y. So the top of the plan is NOT north for a real scan. The wind is given as a
// true compass direction, so it must be turned by HouseModel.planNorthDeg before it meets the plan.
//
// Conventions (all angles in degrees):
//   - A compass bearing is clockwise from true north, seen from above (0 = N, 90 = E).
//   - A plan angle is clockwise from the top of the plan (screen up, -y), seen from above.
//     The plan is not mirrored (x right, y down, like a map with south at the bottom).
//   - planNorthDeg = the compass bearing of the plan's top. So for any direction:
//         compass bearing = plan angle + planNorthDeg
//         plan angle      = compass bearing - planNorthDeg
//     Example: planNorthDeg = 90 means the top of the plan points east, so north is to the LEFT
//     of the plan (plan angle -90 = 270), and a north wind blows from the left of the plan.

/// Where a house plan's north came from.
enum NorthSource: String, Codable {
    /// Recorded during the scan from the phone's compass, corrected to true north. (Core Location
    /// can only do this when the app may use the location.)
    case trueNorth
    /// Recorded during the scan from the magnetic compass only (no location, so not corrected for
    /// magnetic declination, which is up to about 20 degrees in the United States).
    case magnetic
    /// Set or confirmed by hand on the "Set north" card. The demo house also counts as set by hand:
    /// it is drawn with north at the top.
    case manual
    /// Nobody knows. (Not called "none", so it can never be mixed up with Optional.none.)
    case unknown
}

extension HouseModel {
    /// A north worse than this many degrees either way is not trusted: the app then asks the user
    /// to set it, and predictions take the worst wind direction (SENIOR_REVIEW B2: even a +-45
    /// degree error already misses dangerous spots).
    static let maxNorthErrorDeg = 30.0
    /// Extra error counted for a magnetic-only reading: the magnetic declination we could not
    /// correct for (about -16 to +16 degrees in the lower 48 states, more in Alaska).
    static let magneticDeclinationAllowanceDeg = 20.0

    /// True when we trust planNorthDeg enough to turn the wind with it.
    var isNorthKnown: Bool {
        guard let n = planNorthDeg, n.isFinite else { return false }
        switch northSource {
        case .manual:
            return true
        case .trueNorth:
            return (northAccuracyDeg ?? .infinity) <= HouseModel.maxNorthErrorDeg
        case .magnetic:
            return (northAccuracyDeg ?? .infinity) + HouseModel.magneticDeclinationAllowanceDeg
                <= HouseModel.maxNorthErrorDeg
        case .unknown:
            return false
        }
    }

    /// The north used for drawing and for the arithmetic below: the recorded planNorthDeg if there
    /// is one (even an untrusted one is a better guess than nothing), otherwise 0 (screen up).
    /// Predictions never rely on this when isNorthKnown is false: they take the worst wind
    /// direction instead (NorthSafety in COPredictor.swift).
    var effectivePlanNorthDeg: Double {
        guard let n = planNorthDeg, n.isFinite else { return 0 }
        return HouseModel.normalizedDegrees(n)
    }

    /// Any angle in degrees, as 0 up to (not including) 360. NaN or infinity becomes 0, so a bad
    /// number can never reach a drawing (a NaN coordinate crashes CoreGraphics).
    static func normalizedDegrees(_ d: Double) -> Double {
        guard d.isFinite else { return 0 }
        let r = d.truncatingRemainder(dividingBy: 360)
        let positive = r < 0 ? r + 360 : r
        return positive >= 360 ? 0 : positive
    }

    // MARK: Wind on the plan (every consumer goes through these two)

    /// THE conversion of a wind direction: `trueFrom` is where the wind comes FROM as a true
    /// compass bearing (what the NWS gives and the UI shows); the answer is where it comes from
    /// as a plan angle (clockwise from the top of the plan), 0 up to 360:
    ///     planFrom = trueFrom - planNorthDeg
    /// This is what the feature code (RoomFeatures/PlumeModel) calls "windFromDeg": the model's
    /// map has "north" = the top of the plan.
    func planWindFromDegrees(trueFrom: Double) -> Double {
        let from = trueFrom.isFinite ? trueFrom : 0
        return HouseModel.normalizedDegrees(from - effectivePlanNorthDeg)
    }

    /// Unit vector the wind blows TOWARD, on the plan (x right, y down the screen).
    /// With planNorthDeg = 0 this is exactly Weather.blowVector.
    func planBlowVector(for weather: Weather) -> CGVector {
        let to = (planWindFromDegrees(trueFrom: weather.safeWindFromDegrees) + 180) * Double.pi / 180
        return CGVector(dx: sin(to), dy: -cos(to))
    }

    // MARK: Compass directions on the plan

    /// True compass bearing (0 up to 360) of a direction drawn on the plan. nil for a zero vector.
    func trueBearing(ofPlanDirection v: CGVector) -> Double? {
        let planAngle = atan2(Double(v.dx), Double(-v.dy)) * 180 / Double.pi    // clockwise from plan top
        guard planAngle.isFinite, v.dx != 0 || v.dy != 0 else { return nil }
        return HouseModel.normalizedDegrees(planAngle + effectivePlanNorthDeg)
    }

    /// Unit vector on the plan (x right, y down) that points toward a true compass bearing.
    /// North on the plan is planDirection(ofTrueBearing: 0).
    func planDirection(ofTrueBearing bearing: Double) -> CGVector {
        let a = HouseModel.normalizedDegrees(bearing - effectivePlanNorthDeg) * Double.pi / 180
        return CGVector(dx: sin(a), dy: -cos(a))
    }

    /// "north-east" etc. for a direction on the plan, when north is known. nil when it is not:
    /// then the caller names the side of the plan instead (planSideWord), never a compass word
    /// that could be wrong.
    func compassWord(forPlanDirection v: CGVector) -> String? {
        guard isNorthKnown, let b = trueBearing(ofPlanDirection: v) else { return nil }
        return HouseModel.compassWord8(bearing: b)
    }

    /// The 8 compass words, lower case: 0 -> "north", 45 -> "north-east" ...
    static func compassWord8(bearing: Double) -> String {
        let names = ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
        let k = Int((normalizedDegrees(bearing) + 22.5) / 45) % 8
        return names[max(0, min(7, k))]
    }

    /// Which side of the plan a direction points to, in words: "top", "top-right", "right" ...
    static func planSideWord(_ v: CGVector) -> String {
        let a = atan2(Double(v.dx), Double(-v.dy)) * 180 / Double.pi
        guard a.isFinite, v.dx != 0 || v.dy != 0 else { return "outside" }
        let names = ["top", "top-right", "right", "bottom-right", "bottom", "bottom-left", "left", "top-left"]
        let k = Int((normalizedDegrees(a) + 22.5) / 45) % 8
        return names[max(0, min(7, k))]
    }

    /// A direction on the plan as words for the screen: "north-east" when north is known, otherwise
    /// "the top-right of the plan".
    func directionWords(forPlanDirection v: CGVector) -> String {
        if let word = compassWord(forPlanDirection: v) { return word }
        return "the \(HouseModel.planSideWord(v)) of the plan"
    }

    // MARK: North from the scan

    /// Stores the compass reading taken during the scan. `planRotation` is ScanConverter's turn of
    /// this plan (radians). No reading (no compass, or the phone was never held so a reading could
    /// be trusted) leaves north unknown, so the app asks for it.
    mutating func setNorth(fromScan reading: ScanNorthReading?, planRotation: Double) {
        guard let r = reading, r.worldMinusZBearingDeg.isFinite, planRotation.isFinite else {
            planNorthDeg = nil
            northAccuracyDeg = nil
            northSource = .unknown
            return
        }
        planNorthDeg = ScanConverter.planNorthDeg(worldMinusZBearingDeg: r.worldMinusZBearingDeg,
                                                  planRotation: planRotation)
        northAccuracyDeg = r.accuracyDeg.isFinite ? r.accuracyDeg : nil
        northSource = r.source
    }

    /// North set (or confirmed) by hand: `bearing` is planNorthDeg, the compass bearing of the
    /// top of the plan.
    mutating func setNorthByHand(planNorthDeg bearing: Double) {
        planNorthDeg = HouseModel.normalizedDegrees(bearing)
        northAccuracyDeg = nil
        northSource = .manual
    }
}

// MARK: - The compass reading taken while scanning

/// What ScanNorthRecorder measured during a scan: which compass bearing ARKit's world -z axis
/// points to. It belongs to that one AR session (each session has its own axes).
struct ScanNorthReading: Equatable {
    /// Compass bearing (degrees clockwise from north) of ARKit's world -z axis, seen from above.
    var worldMinusZBearingDeg: Double
    /// Degrees either way: the compass's headingAccuracy or the spread of the readings, whichever
    /// is worse.
    var accuracyDeg: Double
    /// .trueNorth or .magnetic.
    var source: NorthSource
    /// How many readings were averaged.
    var samples: Int
}

/// The arithmetic of one compass reading during the scan. Plain numbers only (no ARKit), so it
/// can be checked without an iPhone (ios/parity/check_north.py does the same sums in Python).
enum ScanNorth {
    /// ARKit's world, seen from above: x to the right and z toward the bottom, exactly like the
    /// plan before ScanConverter turns it (plan x = world x, plan y = world z). ARKit's world is
    /// right-handed with y up, so this view is not mirrored: it is a compass map turned by some
    /// angle W = the bearing of world -z. For a level direction (dx, dz):
    ///     bearing = W + atan2(dx, -dz)          (atan2(dx, -dz) = clockwise from -z)
    /// One compass reading H of a direction we also know in ARKit (dx, dz) gives
    ///     W = H - atan2(dx, -dz).
    ///
    /// Which direction does the compass measure? Core Location reports the heading of the top of
    /// the phone (headingOrientation .portrait) when it lies flat, and it is not documented exactly
    /// what it reports for a phone held upright, as when scanning. So a reading is only used when
    /// the two candidates agree: the phone is upright in portrait and tipped forward (camera aimed
    /// down at the walls and floor, as RoomPlan asks), so the level part of the phone's top edge
    /// and the level part of the camera's view point the same way, within 10 degrees. Then either
    /// meaning gives the same bearing (to within 5 degrees), and we use the direction halfway
    /// between them.
    ///
    ///   forward = where the back camera looks, in ARKit world (-z column of the camera transform)
    ///   top     = the phone's top edge, in ARKit world (-x column of the camera transform: ARKit's
    ///             camera x axis runs along the long side of the phone toward the Home-button end)
    /// Returns W in degrees (0 up to 360), or nil if this reading can't be trusted.
    static func worldMinusZBearing(headingDeg: Double,
                                   forwardX fx: Double, forwardZ fz: Double,
                                   topX tx: Double, topY ty: Double, topZ tz: Double) -> Double? {
        guard headingDeg.isFinite, headingDeg >= 0 else { return nil }   // < 0 = no reading
        guard ty > 0.3 else { return nil }                                // upright, top edge up
        let fl = (fx * fx + fz * fz).squareRoot()
        let tl = (tx * tx + tz * tz).squareRoot()
        guard fl.isFinite, tl.isFinite, fl >= 0.25, tl >= 0.25 else { return nil }
        let cosBetween = (fx * tx + fz * tz) / (fl * tl)
        guard cosBetween >= cos(10 * Double.pi / 180) else { return nil }
        let dx = fx / fl + tx / tl
        let dz = fz / fl + tz / tl
        let clockwiseFromMinusZ = atan2(dx, -dz) * 180 / Double.pi
        guard clockwiseFromMinusZ.isFinite else { return nil }
        return HouseModel.normalizedDegrees(headingDeg - clockwiseFromMinusZ)
    }

    /// Smallest difference between two angles in degrees (0...180).
    static func angleDifference(_ a: Double, _ b: Double) -> Double {
        let d = HouseModel.normalizedDegrees(a - b)
        return d > 180 ? 360 - d : d
    }
}
