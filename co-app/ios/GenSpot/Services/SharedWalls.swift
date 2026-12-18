import Foundation
import CoreGraphics

/// Walls shared with a neighbor (party walls): townhouses and duplexes.
///
/// The user marks an outside wall "Shared with a neighbor" in Rooms & openings
/// (HouseModel.Wall.isShared; it stays isExterior). What that changes, and what it does NOT:
///   - The CO model: nothing. The shipped model 3.0 (30 features, v4 rules) was tested on
///     townhouses with their party walls counted as outside walls, so RoomFeatures still uses every
///     isExterior wall (FEATURE_SPEC.md "Changes in v5": the round-5 model that drops shared walls
///     did not ship). SharedWallTests checks the features are the same with and without the flag.
///   - Generator spots: a spot past a shared wall is the neighbor's side. The model was never
///     trained or tested with a generator there (FEATURE_SPEC.md v5 section 5: the townhouse sweep
///     put it only in front of / behind the unit), so such a spot can't be placed, is never green,
///     and the Results map leaves it out (no colour, never a BEST SPOT).
///   - Openings: a window or door that leads outside can't sit on a shared wall. The cautious way
///     (an outside opening adds CO in the model): a wall with such an opening can't be marked
///     shared, and an opening on a shared wall that is switched to "leads outside" unshares it.
/// A house with no shared wall (every detached house) behaves exactly as before: nothing is blocked.
/// Plain maths only (Foundation and CoreGraphics), so it runs anywhere.
enum SharedWalls {
    /// Same constants as RoomFeatures.extWallPieces: a wall (or an opening) lies along a line when
    /// both its ends are within this many metres of it...
    static let snapM = RoomFeatures.wallSnapM
    /// ...and it runs along it (|cos angle| >= 0.9).
    static let parallelCos = RoomFeatures.parallelCos

    /// The short line shown when a spot is refused (Place screen and AR).
    static let neighborSideMessage = "That side is your neighbor's."

    /// One "no generator past here" line: a spot p is past it when (p - point) . outward > 0.
    /// Plan metres, y down the plan, like HouseModel.
    struct Barrier: Equatable {
        let point: CGPoint
        let outward: CGVector
    }

    /// The building outline box the 20 ft distance is measured from (house_rect:
    /// RoomFeatures.buildingRect, every wall end, room box and garage), in plan coordinates.
    /// nil for an empty plan.
    static func outlineBox(_ house: HouseModel) -> CGRect? {
        guard !house.walls.isEmpty || !house.rooms.isEmpty || !house.garageRects.isEmpty else { return nil }
        let r = RoomFeatures.buildingRect(house)          // the model's map: y points north
        guard r.x0.isFinite, r.x1.isFinite, r.y0.isFinite, r.y1.isFinite else { return nil }
        return CGRect(x: r.x0, y: -r.y1, width: r.x1 - r.x0, height: r.y1 - r.y0)
    }

    /// The walls marked shared that count: only an outside wall can be shared.
    static func sharedWalls(_ house: HouseModel) -> [HouseModel.Wall] {
        house.walls.filter { $0.isExterior && $0.isShared }
    }

    /// The lines no generator may stand past. Each shared wall is put on the side of the outline
    /// box it lies on (it runs along that side, both ends within 0.3 m of the side's line), and the
    /// spot is blocked past that side's line, outward. A shared wall on no side of the box (an inset
    /// part of an L-shaped plan) blocks past its own line, on the side away from the box's centre.
    /// Empty for a house with no shared wall, so nothing is ever blocked there.
    static func barriers(_ house: HouseModel) -> [Barrier] {
        let shared = sharedWalls(house)
        guard !shared.isEmpty, let box = outlineBox(house) else { return [] }
        // (is the side horizontal?, its fixed coordinate, its outward direction)
        let sides: [(horizontal: Bool, c: CGFloat, outward: CGVector)] = [
            (true, box.minY, CGVector(dx: 0, dy: -1)),     // top of the plan
            (true, box.maxY, CGVector(dx: 0, dy: 1)),      // bottom
            (false, box.minX, CGVector(dx: -1, dy: 0)),    // left
            (false, box.maxX, CGVector(dx: 1, dy: 0)),     // right
        ]
        var out: [Barrier] = []
        func add(_ b: Barrier) { if !out.contains(b) { out.append(b) } }
        for w in shared {
            let ax = Double(w.start.x), ay = Double(w.start.y)
            let bx = Double(w.end.x), by = Double(w.end.y)
            let length = hypot(bx - ax, by - ay)
            guard length.isFinite, length > 0 else { continue }
            var onSide = false
            for s in sides {
                let c = Double(s.c)
                let offA = s.horizontal ? abs(ay - c) : abs(ax - c)
                let offB = s.horizontal ? abs(by - c) : abs(bx - c)
                let along = s.horizontal ? abs(bx - ax) : abs(by - ay)
                guard offA <= snapM, offB <= snapM, along >= parallelCos * length else { continue }
                let point = s.horizontal ? CGPoint(x: box.midX, y: s.c) : CGPoint(x: s.c, y: box.midY)
                add(Barrier(point: point, outward: s.outward))
                onSide = true
            }
            if onSide { continue }
            // Its own line: the normal that points away from the middle of the outline box.
            var nx = -(by - ay) / length, ny = (bx - ax) / length
            let toCentre = (Double(box.midX) - ax) * nx + (Double(box.midY) - ay) * ny
            if toCentre > 0 { nx = -nx; ny = -ny }
            add(Barrier(point: w.start, outward: CGVector(dx: nx, dy: ny)))
        }
        return out
    }

    /// True when p is past one of these lines (strictly: a spot exactly on the line is not).
    /// A spot that isn't a real point (NaN or infinite) is treated as blocked when there is any
    /// line: where it is can't be told, so it is never green and never placed (caution only; with
    /// no lines, every detached house, nothing changes).
    static func isBlocked(_ p: CGPoint, barriers: [Barrier]) -> Bool {
        guard !barriers.isEmpty else { return false }
        let x = Double(p.x), y = Double(p.y)
        guard x.isFinite, y.isFinite else { return true }
        return barriers.contains { b in
            (x - Double(b.point.x)) * Double(b.outward.dx) + (y - Double(b.point.y)) * Double(b.outward.dy) > 1e-6
        }
    }

    /// True when a generator at p would be on the neighbor's side of a shared wall. Always false
    /// for a house with no shared wall.
    static func isBlocked(_ p: CGPoint, house: HouseModel) -> Bool {
        guard house.hasSharedWall else { return false }
        return isBlocked(p, barriers: barriers(house))
    }

    /// p pulled back, square to each line it is past, to just on the allowed side of it (1 mm in),
    /// so a drag slides along the line instead of jumping. Unchanged when p isn't past any line.
    /// A few passes, for a corner where two lines meet.
    static func pulledBack(_ p: CGPoint, barriers: [Barrier]) -> CGPoint {
        var x = Double(p.x), y = Double(p.y)
        guard !barriers.isEmpty, x.isFinite, y.isFinite else { return p }
        for _ in 0..<4 {
            var moved = false
            for b in barriers {
                let ox = Double(b.outward.dx), oy = Double(b.outward.dy)
                let ol = hypot(ox, oy)
                guard ol.isFinite, ol > 1e-9 else { continue }
                let ux = ox / ol, uy = oy / ol
                let past = (x - Double(b.point.x)) * ux + (y - Double(b.point.y)) * uy
                guard past > 0 else { continue }
                x -= (past + 0.001) * ux
                y -= (past + 0.001) * uy
                moved = true
            }
            if !moved { break }
        }
        return CGPoint(x: x, y: y)
    }

    /// Where a generator dragged in the 3D scene goes. `settle` is the scene's own rule (in the yard,
    /// out of the building). The candidate settled; if that is past a shared wall, the candidate
    /// pulled back onto the line and settled; if that is still past one, `current`, the last allowed
    /// spot. So a drag stops at the line and slides along it, and never jumps over and back.
    /// With no barriers (every detached house) it is exactly settle(candidate), as before.
    static func dragSpot(_ candidate: CGPoint, current: CGPoint, barriers: [Barrier],
                         settle: (CGPoint) -> CGPoint) -> CGPoint {
        let spot = settle(candidate)
        guard !barriers.isEmpty, isBlocked(spot, barriers: barriers) else { return spot }
        let slid = settle(pulledBack(candidate, barriers: barriers))
        return isBlocked(slid, barriers: barriers) ? current : slid
    }

    /// Square to a wall, pointing away from the middle of the outline box (out of the house for an
    /// outside wall). nil for a wall with no length or an empty plan.
    static func outward(of w: HouseModel.Wall, in house: HouseModel) -> CGVector? {
        let ax = Double(w.start.x), ay = Double(w.start.y)
        let dx = Double(w.end.x) - ax, dy = Double(w.end.y) - ay
        let length = hypot(dx, dy)
        guard length.isFinite, length > 1e-6, let box = outlineBox(house) else { return nil }
        var nx = -dy / length, ny = dx / length
        let mx = ax + dx / 2, my = ay + dy / 2
        if (Double(box.midX) - mx) * nx + (Double(box.midY) - my) * ny > 0 { nx = -nx; ny = -ny }
        return CGVector(dx: nx, dy: ny)
    }

    /// The outside walls VoiceOver can pick on the Rooms & openings plan (the plan is tap-only),
    /// in the plan's order: every outside wall at least 0.3 m long.
    static func listedWalls(_ house: HouseModel) -> [HouseModel.Wall] {
        house.walls.filter { w in
            let length = hypot(Double(w.end.x - w.start.x), Double(w.end.y - w.start.y))
            return w.isExterior && length.isFinite && length >= snapM
        }
    }

    /// A wall's name for VoiceOver: "North-east wall, 20 feet" when north is set, "Left wall of the
    /// plan, 20 feet" when it isn't (never a compass word that could be wrong), then ", shared with
    /// a neighbor" when it is. Two listed walls that would get the same side and length also get
    /// their place along that side, so every listed name is different: "North wall, west end,
    /// 20 feet" / "North wall, east end, 20 feet" ("left end" / "right end" without north); a
    /// third one between them is "middle", and with four or more the inner ones are "second from the
    /// west" and so on. Whether a wall is shared doesn't change its place word, so a name only gains
    /// or loses ", shared with a neighbor" when it is switched.
    static func spokenName(of w: HouseModel.Wall, in house: HouseModel) -> String {
        let base = sideAndSize(of: w, in: house)
        var name = base.side
        if let place = placeAlongSide(of: w, in: house, side: base.side, size: base.size) {
            name += ", " + place
        }
        name += ", " + base.size
        if w.isExterior && w.isShared { name += ", shared with a neighbor" }
        return name
    }

    /// "North wall" / "Left wall of the plan" / "Outside wall", and "20 feet" / "under 1 foot".
    private static func sideAndSize(of w: HouseModel.Wall, in house: HouseModel) -> (side: String, size: String) {
        let length = hypot(Double(w.end.x - w.start.x), Double(w.end.y - w.start.y))
        var side = "Outside wall"
        if let n = outward(of: w, in: house) {
            if let word = house.compassWord(forPlanDirection: n) {
                side = word.prefix(1).uppercased() + word.dropFirst() + " wall"
            } else {
                let word = HouseModel.planSideWord(n)
                side = word.prefix(1).uppercased() + word.dropFirst() + " wall of the plan"
            }
        }
        // Spoken in feet (U.S. units); the plan stays in metres. ShownFeet guards NaN/inf/huge.
        return (side, ShownFeet.spokenLength(meters: length))
    }

    /// The wall's place among the listed walls with the same side and length, or nil when it has
    /// that name alone. They are ordered along the side (by their middles; a tie keeps the plan's
    /// order), so the words always differ. Without a usable direction: "first", "second"... in the
    /// plan's order.
    private static func placeAlongSide(of w: HouseModel.Wall, in house: HouseModel,
                                       side: String, size: String) -> String? {
        var pool = listedWalls(house)
        if !pool.contains(where: { $0.id == w.id }) { pool.append(w) }
        let group = pool.filter { other in
            if other.id == w.id { return true }
            let b = sideAndSize(of: other, in: house)
            return b.side == side && b.size == size
        }
        guard group.count > 1 else { return nil }
        let planOrder = { (x: HouseModel.Wall) -> Int in house.walls.firstIndex { $0.id == x.id } ?? Int.max }
        let byPlan = group.sorted { planOrder($0) < planOrder($1) }
        // One direction for the whole group (the sum of their outward directions, which share a
        // side word), so every wall in it is placed in the same order.
        var nx = 0.0, ny = 0.0
        for x in byPlan {
            if let o = outward(of: x, in: house) { nx += Double(o.dx); ny += Double(o.dy) }
        }
        let nl = hypot(nx, ny)
        guard nl.isFinite, nl > 1e-6 else {
            let i = byPlan.firstIndex { $0.id == w.id } ?? 0
            return ordinal(i + 1)
        }
        // Along the side: the outward direction turned a quarter.
        let t = CGVector(dx: -ny / nl, dy: nx / nl)
        func along(_ x: HouseModel.Wall) -> Double {
            let mx = (Double(x.start.x) + Double(x.end.x)) / 2, my = (Double(x.start.y) + Double(x.end.y)) / 2
            let v = mx * Double(t.dx) + my * Double(t.dy)
            return v.isFinite ? v : 0
        }
        let ordered = byPlan.sorted { a, b in
            let sa = along(a), sb = along(b)
            if abs(sa - sb) > 1e-6 { return sa < sb }
            return planOrder(a) < planOrder(b)
        }
        let i = ordered.firstIndex { $0.id == w.id } ?? 0
        let low = CGVector(dx: -t.dx, dy: -t.dy)
        let lowWord = house.compassWord(forPlanDirection: low) ?? HouseModel.planSideWord(low)
        let highWord = house.compassWord(forPlanDirection: t) ?? HouseModel.planSideWord(t)
        if i == 0 { return lowWord + " end" }
        if i == ordered.count - 1 { return highWord + " end" }
        if ordered.count == 3 { return "middle" }
        return ordinal(i + 1) + " from the " + lowWord
    }

    private static func ordinal(_ k: Int) -> String {
        let words = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"]
        return (1...words.count).contains(k) ? words[k - 1] : "number \(k)"
    }

    /// Where the generator starts for a new plan: 25 ft (7.6 m) off the plan's bottom side, as
    /// before; if that is the neighbor's side, the top, then the right, then the left side.
    static func startingSpot(for house: HouseModel) -> CGPoint {
        let b = house.bounds
        let out: CGFloat = 7.6
        let spots = [CGPoint(x: b.midX, y: b.maxY + out), CGPoint(x: b.midX, y: b.minY - out),
                     CGPoint(x: b.maxX + out, y: b.midY), CGPoint(x: b.minX - out, y: b.midY)]
        let open = barriers(house)
        return spots.first { !isBlocked($0, barriers: open) } ?? spots[0]
    }

    /// Does this opening sit on this wall? The extWallPieces rule: the opening runs along the wall
    /// (|cos| >= 0.9; its direction is square to its outward normal) and both its ends are within
    /// 0.3 m of the wall's line. Its centre must also fall on the wall's length (0.3 m slack at each
    /// end), so a window on one stretch of a long straight side isn't put on every wall in line with
    /// it. An opening with no usable normal is checked by its centre alone.
    static func opening(_ o: HouseModel.Opening, liesOn w: HouseModel.Wall) -> Bool {
        let ax = Double(w.start.x), ay = Double(w.start.y)
        let dx = Double(w.end.x) - ax, dy = Double(w.end.y) - ay
        let length = hypot(dx, dy)
        guard length.isFinite, length > 0 else { return false }
        let ux = dx / length, uy = dy / length
        let px = Double(o.position.x), py = Double(o.position.y)
        guard px.isFinite, py.isFinite else { return false }
        var ends = [(px, py)]
        let nx = Double(o.outwardNormal.dx), ny = Double(o.outwardNormal.dy)
        let nl = hypot(nx, ny)
        if nl.isFinite, nl > 1e-6 {
            let tx = -ny / nl, ty = nx / nl                 // along the opening
            guard abs(tx * ux + ty * uy) >= parallelCos else { return false }
            let half = o.width.isFinite ? max(0, o.width) / 2 : 0
            ends = [(px - tx * half, py - ty * half), (px + tx * half, py + ty * half)]
        }
        for (ex, ey) in ends {
            let off = abs((ex - ax) * uy - (ey - ay) * ux)   // distance from the wall's line
            guard off <= snapM else { return false }
        }
        let s = (px - ax) * ux + (py - ay) * uy             // the centre's place along the wall
        return s >= -snapM && s <= length + snapM
    }
}

extension HouseModel {
    /// True when any outside wall is marked shared with a neighbor.
    var hasSharedWall: Bool {
        walls.contains { $0.isExterior && $0.isShared }
    }

    /// The openings that lead outside and sit on this wall (SharedWalls.opening(_:liesOn:)).
    func outsideOpenings(on wall: Wall) -> [Opening] {
        outsideOpenings.filter { SharedWalls.opening($0, liesOn: wall) }
    }

    /// Can this wall be marked shared? Only an outside wall, and only with no window or door that
    /// leads outside on it.
    func canShareWall(_ id: UUID) -> Bool {
        guard let w = walls.first(where: { $0.id == id }), w.isExterior else { return false }
        return outsideOpenings(on: w).isEmpty
    }

    /// Marks a wall shared or not. Turning it off always works; turning it on is refused (false,
    /// nothing changes) unless canShareWall.
    @discardableResult
    mutating func setWallShared(_ id: UUID, _ shared: Bool) -> Bool {
        guard let i = walls.firstIndex(where: { $0.id == id }) else { return false }
        if shared && !canShareWall(id) { return false }
        if walls[i].isShared != shared { walls[i].isShared = shared }
        return true
    }

    /// A window or door that leads outside can't sit on a shared wall: every shared wall with one
    /// on it stops being shared (the cautious way). Also clears the flag on any wall that isn't an
    /// outside wall. True when something changed.
    @discardableResult
    mutating func unshareWallsUnderOutsideOpenings() -> Bool {
        guard walls.contains(where: { $0.isShared }) else { return false }
        var changed = false
        for i in walls.indices where walls[i].isShared {
            if !walls[i].isExterior || !outsideOpenings(on: walls[i]).isEmpty {
                walls[i].isShared = false
                changed = true
            }
        }
        return changed
    }
}

/// Lengths in U.S. units for the words on screen and the words VoiceOver speaks (F1-I). The plan,
/// the sliders and the model stay in metres; only the text changes. Pure and Foundation-only (the
/// Linux check tests it). A value that isn't a real number gives "--" (or "length not known" when
/// spoken), and every value is capped before it becomes a whole number, so Int(...) never traps.
enum ShownFeet {
    /// 1 ft = 0.3048 m and 1 in = 0.0254 m (exact, by definition).
    static let metersPerFoot = 0.3048
    static let metersPerInch = 0.0254
    /// Above this many feet the text stops growing (no real room or wall is anywhere near it).
    static let capFeet = 100_000.0

    /// Whole feet, rounded to nearest (3.0 m -> 10, 4.0 m -> 13), or nil for NaN/inf. Never negative.
    static func wholeFeet(meters m: Double) -> Int? {
        guard m.isFinite else { return nil }
        let ft = min(max(m / metersPerFoot, 0), capFeet)
        return Int(ft.rounded())
    }

    /// Whole inches (1.0 m -> 39), or nil for NaN/inf. Never negative.
    static func wholeInches(meters m: Double) -> Int? {
        guard m.isFinite else { return nil }
        let inches = min(max(m / metersPerInch, 0), capFeet * 12)
        return Int(inches.rounded())
    }

    /// A room's size: "10 × 13 ft" for 3.0 × 4.0 m ("-- × 13 ft" when a side isn't a number).
    static func roomSize(widthMeters w: Double, depthMeters d: Double) -> String {
        let a = wholeFeet(meters: w).map { "\($0)" } ?? "--"
        let b = wholeFeet(meters: d).map { "\($0)" } ?? "--"
        return "\(a) × \(b) ft"
    }

    /// A short length in feet and inches: 1.0 m -> "3 ft 3 in", 0.9144 m -> "3 ft", 0.2 m -> "8 in",
    /// 0 -> "0 in", NaN -> "--".
    static func feetAndInches(meters m: Double) -> String {
        guard let total = wholeInches(meters: m) else { return "--" }
        let ft = total / 12, inch = total % 12
        if ft == 0 { return "\(inch) in" }
        if inch == 0 { return "\(ft) ft" }
        return "\(ft) ft \(inch) in"
    }

    /// A wall's length for VoiceOver: "33 feet", "1 foot", "under 1 foot" (rounds to 0), or
    /// "length not known" for NaN/inf.
    static func spokenLength(meters m: Double) -> String {
        guard let ft = wholeFeet(meters: m) else { return "length not known" }
        if ft < 1 { return "under 1 foot" }
        return ft == 1 ? "1 foot" : "\(ft) feet"
    }
}
