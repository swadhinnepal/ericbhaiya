import SwiftUI

/// A softly turning ball of glowing dots. Used for rooms (bigger, warmer = more CO: cool
/// white ICE ... ember, see Theme.co) and as decoration. Inspired by clustered network
/// visualisations. The default colour is Heme's cool white ICE.
struct ParticleCloud: View {
    var seed: Int = 1
    var color: Color = Theme.ice
    var count: Int = 600
    var spin: Double = 0.15

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                ctx.blendMode = .plusLighter
                let r = min(size.width, size.height) * 0.45
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                var rng = SeededRandom(seed: UInt64(seed))
                let a = t * spin
                for _ in 0..<count {
                    // random point in a ball, denser toward the middle
                    let u = rng.next(), v = rng.next(), w = rng.next()
                    let theta = 2 * Double.pi * u
                    let phi = acos(2 * v - 1)
                    let rad = pow(w, 0.6)
                    var x = sin(phi) * cos(theta) * rad
                    let y = cos(phi) * rad
                    var z = sin(phi) * sin(theta) * rad
                    // rotate around the vertical axis
                    let xr = x * cos(a) - z * sin(a)
                    z = x * sin(a) + z * cos(a); x = xr
                    let depth = (z + 1) / 2                      // 0 back ... 1 front
                    let p = CGPoint(x: c.x + x * r, y: c.y + y * r)
                    let s = 0.6 + depth * 1.4
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)),
                             with: .color(color.opacity(0.25 + depth * 0.6)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Small repeatable random generator so clouds look the same every frame.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double((state >> 33) & 0xFFFFFF) / Double(0xFFFFFF)
    }
}
