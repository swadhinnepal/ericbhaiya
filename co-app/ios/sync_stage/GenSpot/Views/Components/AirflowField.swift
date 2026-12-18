import SwiftUI
import UIKit
import simd

// MARK: - What the 3D house scene needs
//
// The 3D scene (HouseScene3D.swift, built by HouseSceneBuilder.swift) is built from these
// numbers. They are copied out of AppState, so when any of them change the scene is rebuilt.
//
// Coordinates: the house plan is top-down in metres (x right, y down the screen).
// In 3D we use x -> x, plan y -> z, and y is UP. So "south" on the plan (down the screen)
// is toward the camera in 3D.

struct AirflowInputs: Equatable {
    var house: HouseModel
    var generator: GeneratorPlacement
    var weather: Weather
    var coKgPerHour: Double
    var usingDemoHouse: Bool
    /// Predicted peak ppm for each room (from the model).
    var roomPPM: [UUID: Double]
    /// Each opening's outdoor CO, 0...1 (from the model).
    var openingHeat: [UUID: Double]
    /// The coarse yard map from the prediction (empty = don't draw it).
    var zone: [AirflowZoneCell] = []
    /// Each room's answer from the prediction (empty before a prediction). Only colours the
    /// room labels and tints: red (High risk) / yellow (Warning) / green (Lower risk) labels.
    var roomLevel: [UUID: RiskLevel] = [:]
    /// Set when the answer is the worst of several wind directions (Prediction.sweptWind): then
    /// `weather` already blows from that direction (NorthSafety.sceneWeather) and the wind tag
    /// names the sweep instead of the forecast direction. nil = the forecast wind, as always.
    var sweptWind: Prediction.SweptWind? = nil
}

/// One square of the yard map, copied out of the prediction so the scene inputs can be compared.
/// (Prediction's own ZoneCell carries a fresh id every time, which would look like a change.)
struct AirflowZoneCell: Equatable {
    var center: CGPoint
    var level: RiskLevel
}

// MARK: - CO colour bar (cool white ICE -> peach -> ember)

/// The colours the scene uses for "how much CO": Heme v2 draws clean air cool white (ICE)
/// and only CO turns orange (ember), the same ramp as Theme.co(t). The stops are the board's
/// exhaust gradient (#DCDFE8 -> #EFB59B -> #FF945C), so the ground, the rooms, the openings
/// and the legend bar all read the same way. (It used to be an engineering blue -> red bar.)
enum CFDPalette {
    /// (position 0...1, red, green, blue)
    static let stops: [(Double, Double, Double, Double)] = [
        (0.00, 0.863, 0.875, 0.910),   // ICE #DCDFE8: clean air
        (0.45, 0.937, 0.710, 0.608),   // #EFB59B: a little CO
        (1.00, 1.000, 0.580, 0.360),   // ember #FF945C: high CO
    ]

    /// The colour at position t (0 = lower CO, 1 = higher CO), as red/green/blue numbers 0...1.
    static func rgb(_ t: Double) -> SIMD3<Double> {
        let t = max(0, min(1, t))
        for i in 1..<stops.count {
            let a = stops[i - 1], b = stops[i]
            if t <= b.0 {
                let f = (t - a.0) / max(0.0001, b.0 - a.0)
                return SIMD3<Double>(a.1 + (b.1 - a.1) * f,
                                     a.2 + (b.2 - a.2) * f,
                                     a.3 + (b.3 - a.3) * f)
            }
        }
        let last = stops[stops.count - 1]
        return SIMD3<Double>(last.1, last.2, last.3)
    }

    /// A UIColor for SceneKit. `brightness` darkens it (on a glowing, additive material,
    /// darker simply means more see-through).
    static func uiColor(_ t: Double, brightness: Double = 1) -> UIColor {
        AirflowColors.ui(rgb(t), brightness: brightness)
    }

    /// The same colours as a SwiftUI gradient, for the legend bar.
    static var gradient: Gradient {
        Gradient(stops: stops.map { s in
            Gradient.Stop(color: Color(red: s.1, green: s.2, blue: s.3), location: s.0)
        })
    }
}

/// The app's theme colours as plain numbers (same values as Theme.swift), so we can mix them.
enum AirflowColors {
    /// The exhaust (#FF945C). Stays orange in Heme so it never looks like the white air.
    static let ember = SIMD3<Double>(1.00, 0.58, 0.36)
    static let hotEmber = SIMD3<Double>(1.00, 0.72, 0.42)
    /// The far end of the exhaust lines (#EFB59B): still warm, never the white of the air.
    static let exhaustEnd = SIMD3<Double>(0.937, 0.710, 0.608)
    static let amber = SIMD3<Double>(1.00, 0.80, 0.45)
    /// Theme.warning: the yellow of a "Warning" answer.
    static let warning = SIMD3<Double>(1.00, 0.85, 0.35)
    /// Cool white accent ICE #DCDFE8 (Theme.ice). Was a blue in the GenSpot look.
    static let ice = SIMD3<Double>(0.863, 0.875, 0.910)
    /// The house outline (#F4F5FA on the board).
    static let edge = SIMD3<Double>(0.957, 0.961, 0.980)
    /// The flowing air lines: white (#F6F6FE, Theme.airWhite) ... grey (#8C8C94, Theme.airGrey).
    static let airWhite = SIMD3<Double>(0.965, 0.965, 0.996)
    static let airGrey = SIMD3<Double>(0.549, 0.549, 0.580)
    /// Interior gaps (archways and hallways): air moving from room to room, not from outdoors.
    static let violet = SIMD3<Double>(0.74, 0.62, 1.00)
    static let mint = SIMD3<Double>(0.45, 0.95, 0.70)
    /// Theme.danger (#FF524D).
    static let danger = SIMD3<Double>(1.00, 0.32, 0.30)
    static let white = SIMD3<Double>(1, 1, 1)

    /// Turn an rgb triple into a UIColor, dimmed by `brightness` (alpha stays 1).
    static func ui(_ c: SIMD3<Double>, brightness: Double = 1) -> UIColor {
        let k = max(0, brightness)
        return UIColor(red: CGFloat(min(1, c.x * k)),
                       green: CGFloat(min(1, c.y * k)),
                       blue: CGFloat(min(1, c.z * k)),
                       alpha: 1)
    }

    /// The answer's colour as plain numbers (same as Theme.color(for:)).
    static func risk(_ level: RiskLevel) -> SIMD3<Double> {
        switch level {
        case .higher: return danger
        case .cantTell: return warning
        case .lower: return mint
        }
    }
}

// MARK: - Outdoor CO on the ground (the coloured field)

enum AirflowCOField {
    /// PLACEHOLDER. Rough outdoor CO (mg/m3-ish) at one spot on the ground.
    /// It copies the simple plume formula in PlaceholderPredictor (COPredictor.swift):
    /// a calm "pool" around the generator plus a plume that stretches downwind.
    /// When the real model can give an outdoor CO map, replace ONLY this function.
    static func estimatedGroundCO(atPlan p: CGPoint, inputs: AirflowInputs, houseRect: CGRect) -> Double {
        estimatedGroundCO(atPlan: p, inputs: inputs, houseRect: houseRect,
                          blow: inputs.house.planBlowVector(for: inputs.weather))
    }

    /// The same, with the wind on the plan (house.planBlowVector(for: weather)) worked out once by
    /// the caller: the ground picture asks for thousands of spots under the same wind.
    static func estimatedGroundCO(atPlan p: CGPoint, inputs: AirflowInputs, houseRect: CGRect,
                                  blow b: CGVector) -> Double {
        let g = inputs.generator
        let q = inputs.coKgPerHour
        // the exhaust comes out about 1 m from the generator, in the exhaust direction
        let srcX = Double(g.position.x) + cos(g.exhaustAngle)
        let srcY = Double(g.position.y) + sin(g.exhaustAngle)
        let dx = Double(p.x) - srcX, dy = Double(p.y) - srcY
        let r = max(0.5, hypot(dx, dy))
        let u = max(0.3, inputs.weather.windSpeed * 0.6)
        let bx = Double(b.dx), by = Double(b.dy)    // the wind on the plan, turned by north
        let along = dx * bx + dy * by           // how far downwind
        let cross = -dx * by + dy * bx          // how far to the side of the plume
        var c = 70 * q / (u * r)                // calm pool around the generator
        if along > 0 {
            let sigma = 0.5 + along * 0.35      // the plume gets wider as it travels
            let s2 = sigma * sigma
            c += 900 * q / (u * s2) * exp(-cross * cross / (2 * s2))
        }
        // inside the house footprint the walls block most of it
        if houseRect.contains(p) { c *= 0.35 }
        return c
    }

    /// Squash CO onto 0...1 for colouring. A log scale, so both small and big values show.
    static func normalized(_ c: Double) -> Double {
        max(0, min(1, log10(1 + max(0, c)) / log10(1 + 400)))
    }

    /// Room ppm onto 0...1 for colouring (about 100 ppm = full red).
    static func normalizedPPM(_ ppm: Double) -> Double {
        max(0, min(1, ppm / 100))
    }
}

// MARK: - The air velocity field (how the streamlines move)

/// A SIMPLE, made-up wind field that looks like a CFD picture. It is a VISUAL of the idea,
/// not the CO calculation. Velocity at any 3D point =
///   wind (slower near the ground)
/// + exhaust jet out of the generator (fades within a few metres, warm so it rises a bit)
/// + bending up and around the house box (air can't go through walls)
/// + a slow "wake" behind the house
/// + a pull INTO the windward openings, and a push OUT of the downwind ones
/// + a gentle swirl so the lines look alive.
///
/// Which way the air goes at an opening is the important part:
///   - only an opening that leads outside can swap air with the yard
///   - the wind blowing at a wall pushes outdoor air IN through its openings (windward side)
///   - on the downwind and the side walls the wind pulls indoor air OUT
///   - archways and hallways are gaps INSIDE the house: they move air between rooms only,
///     and never bring outdoor air in.
struct AirflowVelocityField {
    /// Each streamline gets a few random numbers so they don't all lie on top of each other.
    struct LineStyle {
        var side: Double      // drift across the wind (makes the plume fan out)
        var rise: Double      // slow upward drift (m/s)
        var phase: Double     // shifts the swirl pattern
        var isExhaust: Bool
    }

    /// An opening that leads outside, and which way the air goes through it.
    struct Vent {
        let id: UUID
        let point: SIMD3<Double>
        /// Unit vector pointing out of the house.
        let normal: SIMD3<Double>
        /// + = outdoor air comes IN here, - = indoor air goes OUT here. Size 0...1.
        let flow: Double
        /// How much of the generator's plume reaches it, 0...1.
        let heat: Double
    }

    static let houseHeight = 2.5     // wall height drawn in the scene
    static let roofHeight = 2.8      // the box the air flows over

    let wind: SIMD3<Double>          // unit vector the wind blows toward (flat)
    let crossWind: SIMD3<Double>     // unit vector 90 degrees to the wind (flat)
    let speed: Double                // wind speed used for drawing (m/s)
    let boxMin: SIMD3<Double>
    let boxMax: SIMD3<Double>
    let source: SIMD3<Double>        // where the exhaust leaves the generator
    let jetDir: SIMD3<Double>
    let vents: [Vent]
    let world: CGRect                // the yard, in plan metres

    init(inputs: AirflowInputs) {
        let b = inputs.house.planBlowVector(for: inputs.weather)    // the wind on the plan, turned by north
        let blow = SIMD3<Double>(Double(b.dx), 0, Double(b.dy))
        wind = blow
        crossWind = SIMD3<Double>(-Double(b.dy), 0, Double(b.dx))
        speed = max(0.35, inputs.weather.windSpeed * 0.6)

        let hb = inputs.house.bounds
        boxMin = SIMD3<Double>(Double(hb.minX), 0, Double(hb.minY))
        boxMax = SIMD3<Double>(Double(hb.maxX), AirflowVelocityField.roofHeight, Double(hb.maxY))
        world = PlanMapper.worldRect(for: inputs.house)

        let g = inputs.generator
        let jet = SIMD3<Double>(cos(g.exhaustAngle), 0, sin(g.exhaustAngle))
        jetDir = jet
        source = SIMD3<Double>(Double(g.position.x), 0.3, Double(g.position.y)) + jet * 0.35

        // Only openings that lead outside swap air with the yard.
        var list: [Vent] = []
        for o in inputs.house.outsideOpenings {
            let n = SIMD3<Double>(Double(o.outwardNormal.dx), 0, Double(o.outwardNormal.dy))
            let span = AirflowVelocityField.openingSpan(o)
            let centre = SIMD3<Double>(Double(o.position.x), span.bottom + span.height / 2, Double(o.position.y))
            list.append(Vent(id: o.id,
                             point: centre + n * 0.05,
                             normal: n,
                             flow: AirflowVelocityField.flowDirection(for: o, blow: b),
                             heat: inputs.openingHeat[o.id] ?? 0))
        }
        vents = list
    }

    // MARK: which way the air goes at an opening

    /// + = outdoor air comes IN, - = indoor air goes OUT. Size 0...1.
    /// The wind pushes air in on the wall it hits, and sucks air out of the other walls.
    /// Openings that don't lead outside (archways, hallways) always give 0.
    static func flowDirection(for o: HouseModel.Opening, blow: CGVector) -> Double {
        guard o.leadsOutside else { return 0 }
        let n = SIMD3<Double>(Double(o.outwardNormal.dx), 0, Double(o.outwardNormal.dy))
        let b = SIMD3<Double>(Double(blow.dx), 0, Double(blow.dy))
        // +1 = the wind blows straight at this opening, -1 = straight away from it
        let windward = -simd_dot(n, b)
        if windward > 0.15 { return min(1, windward) }          // pushed in
        if windward < -0.15 { return max(-1, windward * 0.8) }  // downwind: drawn out
        return -0.25                                            // side wall: the wind slides past and draws a little out
    }

    /// Does outdoor air come in at this opening tonight?
    static func bringsAirIn(_ o: HouseModel.Opening, blow: CGVector) -> Bool {
        flowDirection(for: o, blow: blow) > 0
    }

    /// How high an opening sits on the wall: bottom edge and height, in metres.
    /// (Written with ifs, not a switch, so a new kind of opening can never stop this compiling.)
    static func openingSpan(_ o: HouseModel.Opening) -> (bottom: Double, height: Double) {
        if o.kind == .window { return (o.sillHeight > 0 ? o.sillHeight : 0.9, 1.2) }
        if o.kind == .vent { return (max(0.3, o.sillHeight), 0.3) }
        if o.kind == .door { return (0, 2.03) }
        if o.kind == .archway { return (0, 2.1) }
        if o.kind == .hallway { return (0, 2.2) }
        return (0, 2.1)                                          // .opening and anything new
    }

    // MARK: velocity

    func velocity(at p: SIMD3<Double>, style: LineStyle) -> SIMD3<Double> {
        // 1. the wind, a bit slower near the ground (friction with the grass)
        let h = max(0, p.y)
        var v = wind * (speed * (0.55 + 0.45 * min(1, h / 3)))

        // 2. this line's own drift, so the plume fans out like a real one
        v += crossWind * (style.side * speed)
        v += SIMD3<Double>(0, style.rise, 0)

        // 3. a gentle swirl (turbulence)
        let ph = style.phase
        v.x += 0.22 * sin(p.z * 0.55 + ph)
        v.z += 0.22 * cos(p.x * 0.45 - ph)
        v.y += 0.06 * sin(p.x * 0.7 + p.z * 0.4 + ph)

        // 4. the exhaust jet: strong at the muffler, gone after a few metres. Hot gas rises a little.
        if style.isExhaust {
            let d = simd_length(p - source)
            v += jetDir * (2.4 * exp(-d / 1.2))
            v.y += 0.12 * exp(-d / 2.5)
        }

        // 5. the house is in the way
        v = bendAroundHouse(p, v)

        // 6. openings: the windward ones pull air in, the others blow air out
        for vent in vents {
            let to = vent.point - p
            let dist = simd_length(to)
            guard dist > 0.001 else { continue }
            if vent.flow > 0 {
                // pulled in. Exhaust is pulled harder where the plume is already strong.
                let pull = style.isExhaust ? (0.35 * vent.flow + 0.8 * vent.heat) : 0.35 * vent.flow
                if pull > 0 && dist < 2.2 {
                    v += to / dist * (pull * speed * 1.3 * (1 - dist / 2.2))
                }
            } else if vent.flow < 0 {
                // indoor air leaving: a small jet straight out of the opening, which then
                // bends downwind like everything else
                let push = -vent.flow
                if dist < 1.8 {
                    v += vent.normal * (push * speed * 1.1 * (1 - dist / 1.8))
                }
            }
        }
        return v
    }

    /// Air can't go through the house. Near a wall we remove the part of the velocity that
    /// points INTO the wall, send some of it up over the roof, and speed it up around corners.
    private func bendAroundHouse(_ p: SIMD3<Double>, _ vIn: SIMD3<Double>) -> SIMD3<Double> {
        var v = vIn
        let closest = p.clamped(lowerBound: boxMin, upperBound: boxMax)
        let gap = p - closest
        let d = simd_length(gap)
        let reach = 2.4
        if d < reach {
            let n = d > 0.000001 ? gap / d : insideNormal(p)
            var w = 1 - d / reach
            w = w * w * (3 - 2 * w)                   // smooth 0...1, strongest at the wall
            let vn = simd_dot(v, n)
            if vn < 0 {
                v -= n * (vn * w)                     // stop flowing into the wall
                if abs(n.y) < 0.5 { v.y += -vn * w * 0.7 }   // climb up and over the roof
                v *= 1 + 0.35 * w                     // squeeze = a little faster
            }
        }

        // the "wake": behind the house the air slows, dips down and curls
        let centre = (boxMin + boxMax) / 2
        let half = (boxMax - boxMin) / 2
        let rel = p - centre
        let along = simd_dot(rel, wind)
        let cross = simd_dot(rel, crossWind)
        let halfAlong = abs(wind.x) * half.x + abs(wind.z) * half.z
        let halfCross = max(0.5, abs(crossWind.x) * half.x + abs(crossWind.z) * half.z)
        let behind = along - halfAlong
        let wakeLength = 3 * AirflowVelocityField.roofHeight
        if behind > 0 && behind < wakeLength && abs(cross) < halfCross && p.y < AirflowVelocityField.roofHeight * 1.3 {
            let k = (1 - behind / wakeLength) * (1 - abs(cross) / halfCross)
            v -= wind * (speed * 0.55 * k)
            v.y -= 0.25 * k
            v += crossWind * (sin(behind * 1.2 + cross) * 0.3 * k * speed)
        }
        return v
    }

    /// If a point is inside the house box, the direction to the nearest outside face.
    /// (The nearest face wins; on a tie the first in this order: -x, +x, -z, +z, up. No array is
    /// made, because tracing calls this for every step inside the box.)
    private func insideNormal(_ p: SIMD3<Double>) -> SIMD3<Double> {
        var best = p.x - boxMin.x
        var normal = SIMD3<Double>(-1, 0, 0)
        if boxMax.x - p.x < best { best = boxMax.x - p.x; normal = SIMD3<Double>(1, 0, 0) }
        if p.z - boxMin.z < best { best = p.z - boxMin.z; normal = SIMD3<Double>(0, 0, -1) }
        if boxMax.z - p.z < best { best = boxMax.z - p.z; normal = SIMD3<Double>(0, 0, 1) }
        if boxMax.y - p.y < best { normal = SIMD3<Double>(0, 1, 0) }
        return normal
    }

    private func pushOutOfHouse(_ p: SIMD3<Double>) -> SIMD3<Double> {
        guard p.x > boxMin.x, p.x < boxMax.x, p.z > boxMin.z, p.z < boxMax.z, p.y < boxMax.y else { return p }
        let n = insideNormal(p)
        var q = p
        if n.x < 0 { q.x = boxMin.x - 0.03 }
        if n.x > 0 { q.x = boxMax.x + 0.03 }
        if n.z < 0 { q.z = boxMin.z - 0.03 }
        if n.z > 0 { q.z = boxMax.z + 0.03 }
        if n.y > 0 { q.y = boxMax.y + 0.03 }
        return q
    }

    private func isInWorld(_ p: SIMD3<Double>) -> Bool {
        p.x > Double(world.minX) - 3 && p.x < Double(world.maxX) + 3 &&
            p.z > Double(world.minY) - 3 && p.z < Double(world.maxY) + 3 && p.y < 10
    }

    // MARK: tracing

    /// Follow the air from `start`, one small step at a time, and return the points.
    /// Fixed step length, so the points are evenly spaced (handy for the moving dashes).
    /// Stops when the line leaves the yard, or when it is drawn in through an opening
    /// that outdoor air actually enters tonight.
    func trace(from start: SIMD3<Double>, style: LineStyle, step: Double, maxSteps: Int) -> [SIMD3<Double>] {
        var pts: [SIMD3<Double>] = [start]
        pts.reserveCapacity(maxSteps + 1)
        var p = start
        for _ in 0..<maxSteps {
            // "midpoint" method: look half a step ahead for a smoother curve
            let v1 = velocity(at: p, style: style)
            let l1 = simd_length(v1)
            if l1 < 0.00001 { break }
            let mid = p + v1 / l1 * (step * 0.5)
            let v2 = velocity(at: mid, style: style)
            let l2 = simd_length(v2)
            if l2 < 0.00001 { break }
            p += v2 / l2 * step
            p.y = max(0.06, p.y)
            p = pushOutOfHouse(p)

            // went in through an opening that lets air in? finish the line there
            var swallowed: SIMD3<Double>?
            for vent in vents where vent.flow > 0 {
                if simd_length(vent.point - p) < 0.35 { swallowed = vent.point; break }
            }
            if let end = swallowed { pts.append(end); break }

            pts.append(p)
            if !isInWorld(p) { break }
        }
        return pts
    }
}
