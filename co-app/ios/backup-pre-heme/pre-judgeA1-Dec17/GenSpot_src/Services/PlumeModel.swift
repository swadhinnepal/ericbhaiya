import Foundation

// PlumeModel.swift
//
// A line-by-line Swift copy of pipeline/plume.py (the function co_at_openings and its DEFAULTS).
// It answers one question: "how much generator exhaust (CO) is in the OUTDOOR air right next to
// this spot on the house?" The Core ML model uses those numbers as some of its inputs
// (features 23-30 in model/FEATURE_SPEC.md), so this file must give the same numbers as the
// Python file, to about 1e-6. ios/parity/make_parity_cases.py makes the test numbers and
// GenSpotTests/FeatureParityTests.swift checks them. ios/parity/check_plume_port.py checks a
// line-by-line Python copy of this file against plume.py on many random cases.
//
// Round 2 (v3, 15 Dec 2026) changed four things, all copied here from plume.py:
//   Fix A: the windward build-up only counts for spots DOWNWIND of the plume start;
//   Fix B: the near-field "pool" dies away upwind (point source in a wind);
//   the exhaust jet is only limited when it points toward the house (jetShift);
//   Briggs plume rise of hot exhaust (buoyF13), which is 0 in the constants the app uses.
//
// IMPORTANT: everything in this file uses the MODEL's map directions:
//   metres, x points EAST, y points NORTH (the app's screen has y pointing DOWN, i.e. south,
//   so RoomFeatures.swift flips y before calling this file).
//   Directions are compass degrees, clockwise from north (0 = N, 90 = E, 180 = S, 270 = W).
//   The wind direction is where the wind comes FROM (like a weather report).
//
// If you change a number here, change it in plume.py too, rebuild the training table and
// retrain the model. The model only knows the plume as plume.py computed it.

/// One place where we want to know the outdoor CO (a spot on a wall, an open window, ...).
struct PlumePoint: Equatable {
    /// East, metres.
    var x: Double
    /// NORTH, metres (not the screen's y).
    var y: Double
    /// Height above the ground, metres.
    var z: Double
    /// Compass direction the wall faces outward (0 = north, 90 = east, ...).
    var wallAzimuthDeg: Double
}

/// An axis-aligned box in the model's map (x east, y north): from x0 to x1 and from y0 to y1.
/// Same order as the Python tuples (x0, x1, y0, y1).
struct FeatureRect: Equatable {
    var x0: Double
    var x1: Double
    var y0: Double
    var y1: Double
}

/// The plume formula's tunable constants. The default values are plume.DEFAULTS, the
/// "central" constants (fitted on 15 Dec 2026, round 2, by tune_plume.py to NIST TN 1637;
/// see the comments in plume.py). The app never uses plume.CAUTIOUS.
struct PlumeParams: Equatable {
    var jetLen = 0.3066   // m the plume start is pushed out along the exhaust direction [fitted]
    var uMin = 0.3        // m/s smallest local wind near the ground
    var uFrac = 0.6       // local wind at 1-2 m height as a fraction of the 10 m wind
    var sig0 = 0.5        // m starting plume width at the generator
    var sigthA = 0.20     // rad base sideways spread angle
    var sigthB = 0.40     // extra spread angle in light wind (rad * m/s)
    var sigzA = 0.0873    // upward spread per metre travelled                [fitted]
    var hEff = 0.6        // m effective release height (muffler height)
    var buoyF13 = 0.0     // (buoyancy flux, m4/s3)^(1/3) of hot exhaust for Briggs plume rise.
                          // 0 in the central constants: TN 1637's CFD had no hot exhaust.
    var kPool = 0.0104    // m2/s mixing of the "pool" around the generator in calm air [fitted]
    var kPoolU = 1.8535   // extra mixing per m/s of local wind (m)            [fitted]
    var wallGain = 29.4204 // extra build-up on a wall the plume blows straight into [fitted]
    var wwFrac = 0.4424   // windward eddy length as a fraction of Rlw          [fitted]
    var angPow = 2.0      // build-up ~ cos(wind angle to the wall)^2
    var shield = 0.15     // fraction reaching an opening on a wall facing away from the generator
    var cavity = 0.25     // strength of the leeward eddy term (generator upwind)
    var lwCav = 45.0      // strength of the leeward cavity (generator downwind) [TN 1637 Fig. 6]
    var lwPow = 8.0       // sharpness of the leeward cavity edge
    var wwPow = 4.0       // sharpness of the windward eddy edge

    /// plume.DEFAULTS
    static let defaults = PlumeParams()
}

enum PlumeModel {
    /// Python's `x % m` for decimals. Python always gives an answer with the same sign as m
    /// (so -30 % 360 = 330), while Swift's remainder keeps the sign of x (-30). We copy Python.
    static func pyMod(_ x: Double, _ m: Double) -> Double {
        var r = fmod(x, m)
        if r != 0 {
            if (m < 0) != (r < 0) { r += m }
        } else {
            r = (m < 0) ? -0.0 : 0.0
        }
        return r
    }

    /// Degrees -> radians, done exactly like Python's math.radians (x * (pi / 180)).
    static func radians(_ degrees: Double) -> Double {
        return degrees * (Double.pi / 180.0)
    }

    /// Radians -> degrees, exactly like Python's math.degrees (x * (180 / pi)).
    static func degrees(_ radians: Double) -> Double {
        return radians * (180.0 / Double.pi)
    }

    /// Size of the house as the wind sees it (plume.house_dims):
    /// height = the highest point we were given, width = how wide the house is across the wind,
    /// rlw = length of the calm "wake" behind the house (ASHRAE: Rlw = BS^0.67 * BL^0.33).
    static func houseDims(points: [PlumePoint], bbox: FeatureRect, windFromDeg: Double)
        -> (height: Double, width: Double, rlw: Double) {
        let lx = bbox.x1 - bbox.x0
        let ly = bbox.y1 - bbox.y0
        let toDir = radians(pyMod(windFromDeg + 180.0, 360.0))
        let wx = sin(toDir)
        let wy = cos(toDir)
        let width = lx * abs(wy) + ly * abs(wx)
        var height = -Double.infinity
        for p in points { height = max(height, p.z) }
        let bs = min(height, width)                 // smaller of height and width
        let bl = min(max(height, width), 8 * bs)    // larger one, at most 8 x the smaller
        let rlw = pow(bs, 0.67) * pow(bl, 0.33)
        return (height, width, rlw)
    }

    /// How far (m) the plume's start point moves along the exhaust direction (plume.jet_shift).
    /// The exhaust jet carries the CO jetLen metres out, but toward the house the start point may
    /// move at most HALF the distance to the house outline (it cannot go through the wall). Only
    /// the part of the move that points at the house counts, so an exhaust pointed sideways or
    /// away from the house gets the full jetLen. A generator inside the outline (for example in
    /// a garage) gets no move at all.
    static func jetShift(genX: Double, genY: Double, exhaustDeg: Double, bbox: FeatureRect,
                         jetLen: Double) -> Double {
        // nearest point of the house outline (a box) to the generator
        let px = min(max(genX, bbox.x0), bbox.x1)
        let py = min(max(genY, bbox.y0), bbox.y1)
        let dOut = hypot(px - genX, py - genY)
        if dOut <= 0.0 {
            return 0.0                      // generator inside the outline
        }
        let ed = radians(exhaustDeg)
        let toward = (sin(ed) * (px - genX) + cos(ed) * (py - genY)) / dOut
        if toward <= 0.0 {
            return jetLen                   // pointing sideways or away: nothing in the way
        }
        return min(jetLen, 0.5 * dOut / toward)
    }

    /// Outdoor CO (mg/m3) at each point, for a generator giving off qKgPerHour kg/h of CO.
    /// This is plume.co_at_openings(points, gen, wind_speed, wind_dir, q_kg_h, params, bbox).
    ///   genX, genY   generator position (x east, y NORTH), metres
    ///   exhaustDeg   compass direction the exhaust points toward
    ///   windSpeed    m/s at 10 m height; windFromDeg = where the wind comes FROM
    ///   bbox         outline of the whole building (nil: a box around the points, like Python)
    static func coAtOpenings(_ points: [PlumePoint], genX: Double, genY: Double, exhaustDeg: Double,
                             windSpeed: Double, windFromDeg: Double, qKgPerHour: Double,
                             params p: PlumeParams = .defaults, bbox: FeatureRect? = nil) -> [Double] {
        if points.isEmpty { return [] }
        let q = qKgPerHour * 1e6 / 3600.0                    // mg/s
        let u = max(p.uMin, p.uFrac * windSpeed)              // local wind, m/s
        let toDir = radians(pyMod(windFromDeg + 180.0, 360.0))  // direction the wind blows TOWARD
        let wx = sin(toDir)                                   // unit vector (east, north)
        let wy = cos(toDir)

        let box: FeatureRect
        if let b = bbox {
            box = b
        } else {
            var x0 = Double.infinity, x1 = -Double.infinity, y0 = Double.infinity, y1 = -Double.infinity
            for o in points {
                x0 = min(x0, o.x); x1 = max(x1, o.x)
                y0 = min(y0, o.y); y1 = max(y1, o.y)
            }
            box = FeatureRect(x0: x0, x1: x1, y0: y0, y1: y1)
        }
        let cx = (box.x0 + box.x1) / 2
        let cy = (box.y0 + box.y1) / 2
        // how far the generator is from the house outline (0 if inside it)
        let dOut = hypot(max(box.x0 - genX, 0, genX - box.x1),
                         max(box.y0 - genY, 0, genY - box.y1))
        let dims = houseDims(points: points, bbox: box, windFromDeg: windFromDeg)
        let height = dims.height, width = dims.width, rlw = dims.rlw

        // 3) exhaust jet: the plume really starts a little way out along the exhaust direction
        //    (toward the house, never more than half way to it)
        let ed = radians(exhaustDeg)
        let jl = jetShift(genX: genX, genY: genY, exhaustDeg: exhaustDeg, bbox: box, jetLen: p.jetLen)
        let sx = genX + jl * sin(ed)
        let sy = genY + jl * cos(ed)
        let h = p.hEff

        let sigTh = min(p.sigthA + p.sigthB / u, 1.2)
        let k = p.kPool + p.kPoolU * u

        // where is the generator compared with the house and the wind?
        let genUp = (cx - genX) * wx + (cy - genY) * wy          // > 0: generator is upwind of the centre
        let genCross = -(genX - cx) * wy + (genY - cy) * wx       // sideways offset from the centre
        let side = max(0.0, abs(genCross) - width / 2)
        let lateralDen = 2 * pow(0.3 * rlw, 2)
        let lateral = exp(-pow(side, 2) / lateralDen)
        // 5b) leeward cavity: generator downwind of the house, within about Rlw of it
        var cLw = 0.0
        if genUp < 0 {
            let a = p.lwCav * q / (u * height * width)
            cLw = a / (1 + pow(dOut / rlw, p.lwPow)) * lateral
        }
        let wwDecay = 1.0 / (1 + pow(dOut / max(p.wwFrac * rlw, 0.05), p.wwPow))
        let dHouse = hypot(cx - genX, cy - genY)
        let houseLen = max(box.x1 - box.x0, box.y1 - box.y0)
        let tanSigTh = tan(sigTh)

        var out: [Double] = []
        out.reserveCapacity(points.count)
        for o in points {
            let dx = o.x - sx
            let dy = o.y - sy
            let z = o.z
            let along = dx * wx + dy * wy                // metres downwind of the plume start
            let cross = -dx * wy + dy * wx               // metres to the side of the plume's centre line
            let rH = hypot(dx, dy)                       // horizontal distance plume start -> point
            let r = sqrt(dx * dx + dy * dy + pow(z - h, 2)) + 0.3

            // 1) Gaussian plume (only downwind): the wind carries the exhaust and it spreads out.
            //    hx = release height plus Briggs rise of hot exhaust (no rise when buoyF13 is 0).
            var cPlume = 0.0
            if along > 0.05 {
                let sy_ = p.sig0 + along * tanSigTh
                let sz_ = p.sig0 + p.sigzA * along
                let hx = h + 1.6 * p.buoyF13 * pow(along, 2.0 / 3.0) / u
                let front = q / (2 * Double.pi * u * sy_ * sz_)
                let sideways = exp(-pow(cross, 2) / (2 * pow(sy_, 2)))
                let up = exp(-pow(z - hx, 2) / (2 * pow(sz_, 2)))
                let mirror = exp(-pow(z + hx, 2) / (2 * pow(sz_, 2)))   // reflection off the ground
                cPlume = front * sideways * (up + mirror)
            }

            // 2) near-field "pool" around the generator: a point source in a wind. The exp() factor
            //    is 1 straight downwind and dies away upwind over about 2k/u metres, so the CO
            //    cannot spread far against the wind. Horizontal distances only.
            let cPool = q / (2 * Double.pi * k * r) * exp(-u * max(rH - along, 0.0) / (2 * k))

            // 4a) does this wall face the generator?
            let wazm = radians(o.wallAzimuthDeg)
            let nx = sin(wazm)
            let ny = cos(wazm)
            let gx = genX - o.x
            let gy = genY - o.y
            let gd = hypot(gx, gy) + 1e-6
            let facing = (nx * gx + ny * gy) / gd       // +1 wall faces the generator, -1 faces away

            // 4b) wind blowing into this wall piles the exhaust up against it, but only if the wind
            //     carries the exhaust toward this spot (the spot is downwind of the plume start)
            let intoWall = -(nx * wx + ny * wy)          // +1 when the wind blows straight at the wall
            var c = cPlume + cPool
            if intoWall > 0 {
                let downwind = rH > 1e-6 ? max(0.0, along / rH) : 1.0
                c *= 1.0 + p.wallGain * pow(intoWall, p.angPow) * wwDecay * downwind
            }
            if facing < 0 {
                c *= p.shield + (1 - p.shield) * pow(1 + facing, 2)
            }

            if intoWall < 0 {
                // 5a) generator upwind: a little exhaust curls round to the back of the house
                if genUp > 0 {
                    c += p.cavity * q / (u * pow(houseLen + dHouse, 2)) * (-intoWall)
                }
                // 5b) generator downwind inside the leeward cavity
                c += cLw * (-intoWall)
            }
            out.append(c)
        }
        return out
    }

    /// CO: 1 ppm = 1.145 mg/m3 (at 25 C, 1 atm), as in plume.mgm3_to_ppm.
    static let mgm3PerPPM = 1.145
}
