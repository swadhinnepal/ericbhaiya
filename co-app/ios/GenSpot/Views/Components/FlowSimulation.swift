import SwiftUI

/// The glowing airflow picture. Two kinds of streaks (coloured by HousePlanView, Heme v2):
///   - white ... grey streaks: outdoor air flowing with the wind and around the house
///   - ember streaks: generator exhaust, cooling toward peach as it mixes (never white)
/// This is a VISUAL of the idea, not the CO calculation. The numbers come from the model.
final class FlowSimulation {
    struct Particle {
        var trail: [CGPoint]      // newest last, world metres
        var age: Double
        var life: Double
        var exhaust: Bool
    }

    private(set) var particles: [Particle] = []
    private var rng = SeededRandom(seed: 42)
    private var lastTime: Double?

    var house: HouseModel = .demo
    var generator = GeneratorPlacement(position: .zero, exhaustAngle: 0)
    var weather = Weather(windSpeed: 2, windFromDegrees: 200, outdoorTempC: 0)
    var world: CGRect = .zero
    var exhaustCount = 260
    var airCount = 220
    let trailLength = 14
    /// The most particles of each kind (exhaust, air), whatever the counts above are set to: every
    /// particle is moved on every frame on the main thread.
    static let maxPerKind = 1_000
    private var houseBounds: CGRect = .zero   // house.bounds, computed once per frame
    private var blow = CGVector(dx: 0, dy: 1) // house.planBlowVector(for: weather), once per frame

    func step(now: Double) {
        let dt = min(0.05, now - (lastTime ?? now))
        lastTime = now
        houseBounds = house.bounds
        blow = house.planBlowVector(for: weather)
        if particles.isEmpty { seed() }
        let field = world.insetBy(dx: -2, dy: -2)
        // Each particle is changed where it lies in the array (particles[i].x = ...), never copied
        // out and written back: a copy would share its trail, so every append would copy the
        // whole trail into a new array, for every particle on every frame.
        for i in particles.indices {
            let age = particles[i].age + dt
            let exhaust = particles[i].exhaust
            let last = particles[i].trail.last
            if age > particles[i].life || !field.contains(last ?? .zero) {
                respawn(i)
                continue
            }
            guard let pos = last else { continue }
            particles[i].age = age
            let v = velocity(at: pos, exhaust: exhaust, age: age, t: now)
            var next = CGPoint(x: pos.x + v.dx * dt * 3, y: pos.y + v.dy * dt * 3)
            next = pushOutOfHouse(next)
            particles[i].trail.append(next)
            let extra = particles[i].trail.count - trailLength
            if extra > 0 { particles[i].trail.removeFirst(extra) }
        }
    }

    func reset() { particles.removeAll(); lastTime = nil }

    private func seed() {
        let exhaustN = min(max(0, exhaustCount), Self.maxPerKind)   // below 0 would trap in 0..<n
        let airN = min(max(0, airCount), Self.maxPerKind)
        particles = (0..<exhaustN).map { _ in var p = spawn(exhaust: true); p.age = rng.next() * p.life; return p }
            + (0..<airN).map { _ in var p = spawn(exhaust: false); p.age = rng.next() * p.life; return p }
    }

    private func spawn(exhaust: Bool) -> Particle {
        let start = spawnPoint(exhaust: exhaust)
        var trail: [CGPoint] = []
        trail.reserveCapacity(trailLength + 1)
        trail.append(start.point)
        return Particle(trail: trail, age: 0, life: start.life, exhaust: exhaust)
    }

    /// Starts particle i again, reusing its trail's memory instead of making a new array.
    private func respawn(_ i: Int) {
        let start = spawnPoint(exhaust: particles[i].exhaust)
        particles[i].trail.removeAll(keepingCapacity: true)
        particles[i].trail.append(start.point)
        particles[i].age = 0
        particles[i].life = start.life
    }

    /// Where a new particle starts and how long it lives (the random numbers in the same order
    /// as always).
    private func spawnPoint(exhaust: Bool) -> (point: CGPoint, life: Double) {
        if exhaust {
            let j = 0.25
            let p = CGPoint(x: generator.position.x + (rng.next() - 0.5) * j,
                            y: generator.position.y + (rng.next() - 0.5) * j)
            return (p, 2.5 + rng.next() * 3.5)
        } else {
            // enter from the upwind edge of the yard
            let b = blow                                     // the wind on the plan, turned by north
            let c = CGPoint(x: world.midX, y: world.midY)
            let back = CGPoint(x: c.x - b.dx * world.width / 2, y: c.y - b.dy * world.height / 2)
            let side = (rng.next() - 0.5) * max(world.width, world.height)
            let p = CGPoint(x: back.x - b.dy * side, y: back.y + b.dx * side)
            return (p, 6 + rng.next() * 4)
        }
    }

    private func velocity(at p: CGPoint, exhaust: Bool, age: Double, t: Double) -> CGVector {
        let u = max(0.35, weather.windSpeed * 0.6)
        let b = blow                                        // the wind on the plan, turned by north
        var v = CGVector(dx: b.dx * u, dy: b.dy * u)
        // gentle swirl so streaks look alive (and calm air meanders)
        let px = Double(p.x), py = Double(p.y)
        let n1: Double = sin(px * 0.35 + t * 0.7) + cos(py * 0.3 - t * 0.5)
        let n2: Double = cos(px * 0.28 - t * 0.6) - sin(py * 0.33 + t * 0.4)
        let wobble: Double = 0.35 + 0.6 / u
        v.dx += CGFloat(n1 * wobble * 0.5); v.dy += CGFloat(n2 * wobble * 0.5)
        // exhaust jet out of the muffler, fading in the first second
        if exhaust {
            let jet = max(0, 1.2 - age) * 2.2
            v.dx += cos(generator.exhaustAngle) * jet
            v.dy += sin(generator.exhaustAngle) * jet
        }
        // flow bends around the house: push sideways near the walls
        let r = houseBounds.insetBy(dx: -1.2, dy: -1.2)
        if r.contains(p) {
            let c = CGPoint(x: houseBounds.midX, y: houseBounds.midY)
            let away = CGVector(dx: p.x - c.x, dy: p.y - c.y)
            let l = max(0.1, hypot(away.dx, away.dy))
            v.dx += away.dx / l * u * 0.9; v.dy += away.dy / l * u * 0.9
        }
        return v
    }

    private func pushOutOfHouse(_ p: CGPoint) -> CGPoint {
        let r = houseBounds
        guard r.contains(p) else { return p }
        let dl = p.x - r.minX, dr = r.maxX - p.x, dt = p.y - r.minY, db = r.maxY - p.y
        let m = min(dl, dr, dt, db)
        if m == dl { return CGPoint(x: r.minX - 0.05, y: p.y) }
        if m == dr { return CGPoint(x: r.maxX + 0.05, y: p.y) }
        if m == dt { return CGPoint(x: p.x, y: r.minY - 0.05) }
        return CGPoint(x: p.x, y: r.maxY + 0.05)
    }
}
