import Foundation
import CoreGraphics
import simd
#if canImport(RoomPlan)
import RoomPlan
#endif

/// Turns Apple's RoomPlan scan into our top-down HouseModel.
///
/// Credit: the hard part is Apple's RoomPlan (iOS 17). It uses the LiDAR scanner and on-device AI to
/// find the walls, windows, doors and floor, and to recognise what kind of room each part of the scan is
/// (bedroom, kitchen ...). This file only does simple geometry on top of RoomPlan's answer:
///   1. Turn the plan so most walls run left-right or up-down on the screen. The CO model wants every
///      room as a rectangle that lines up with x and y (model/FEATURE_SPEC.md).
///   2. Paint the scanned floor onto a grid of 10 cm squares, like pixels in a picture.
///   3. A wall is an OUTSIDE wall where one side of it has no scanned floor.
///   4. Each room RoomPlan recognised "grows" outward from its centre, square by square, until it
///      hits a wall or meets the room growing from the other side (like the paint-bucket tool in a
///      drawing app, started in several rooms at once). The room's rectangle is the box around its squares.
///   5. Each window and door belongs to the room just inside it.
///   6. Every hole in a wall gets a first guess: a window, door or vent in an outside wall leads
///      outdoors; an archway or a doorway between two scanned rooms does not. RoomPlan cannot tell
///      these apart, so the guess is marked "not checked" and the user confirms it in
///      OpeningLabelView. Only openings that lead outside feed the CO model.
enum ScanConverter {

    /// The converted house, plus how far we turned the scan (radians, see `mainWallAngle`).
    /// Anything drawn straight from RoomPlan's own files (like house.usdz) must be turned by this
    /// same angle around the vertical axis (in SceneKit: `node.eulerAngles.y = Float(planRotation)`).
    struct Result {
        var house: HouseModel
        var planRotation: Double
    }

    /// Where north is on the converted plan (HouseModel.planNorthDeg: the compass bearing of the
    /// plan's top, -y), from the compass reading taken during the scan.
    ///   worldMinusZBearingDeg = compass bearing of ARKit's world -z axis (ScanNorth / ScanNorthRecorder)
    ///   planRotation          = this converter's turn, radians (Result.planRotation)
    /// The maths, step by step:
    ///   1. flatScan: plan point before turning = (world x, world z), so the unturned plan's top
    ///      (0, -1) is world -z, whose bearing is W = worldMinusZBearingDeg.
    ///   2. convert's turn(p) = (cosA x + sinA y, cosA y - sinA x). Turning back, the plan's top
    ///      (0, -1) came from (sinA, -cosA) = world (x, z) = (sinA, -cosA).
    ///   3. That direction is clockwise from world -z by atan2(sinA, cosA) = A (A is within
    ///      +-45 degrees), so its bearing is W + A:
    ///          planNorthDeg = W + planRotation in degrees   (then 0 up to 360)
    /// Checked numerically in ios/parity/check_north.py.
    static func planNorthDeg(worldMinusZBearingDeg: Double, planRotation: Double) -> Double {
        HouseModel.normalizedDegrees(worldMinusZBearingDeg + planRotation * 180 / Double.pi)
    }

    // MARK: - Settings (metres)

    /// Size of one grid square.
    private static let cellSize = 0.1
    /// Upper limit on grid squares, so a big house still converts quickly.
    private static let maxCells = 200_000
    /// One storey up is about 2.7 m (floor to floor).
    static let storyHeight = 2.7
    /// Room height when we can't tell (8 ft).
    private static let defaultCeiling = 2.44

    // MARK: - Small helper types

    /// A point or an arrow on the plan, in metres (x to the right, y down the screen).
    struct Pt: Equatable {
        var x: Double
        var y: Double

        init(x: Double, y: Double) { self.x = x; self.y = y }
        init(_ p: CGPoint) { x = Double(p.x); y = Double(p.y) }
        init(_ v: CGVector) { x = Double(v.dx); y = Double(v.dy) }

        static func + (a: Pt, b: Pt) -> Pt { Pt(x: a.x + b.x, y: a.y + b.y) }
        static func - (a: Pt, b: Pt) -> Pt { Pt(x: a.x - b.x, y: a.y - b.y) }
        static func * (a: Pt, k: Double) -> Pt { Pt(x: a.x * k, y: a.y * k) }
        static prefix func - (a: Pt) -> Pt { Pt(x: -a.x, y: -a.y) }

        func dot(_ b: Pt) -> Double { x * b.x + y * b.y }
        var length: Double { (x * x + y * y).squareRoot() }
        /// Same direction, length 1.
        var unit: Pt {
            let l = max(1e-9, length)
            return Pt(x: x / l, y: y / l)
        }
        /// The arrow turned 90 degrees: it points to one side of a wall.
        var left: Pt { Pt(x: -y, y: x) }
        var isFinite: Bool { x.isFinite && y.isFinite }
        var cgPoint: CGPoint { CGPoint(x: x, y: y) }
        var cgVector: CGVector { CGVector(dx: x, dy: y) }
    }

    /// RoomPlan's answer, flattened to the top-down plan. There are no RoomPlan types in here,
    /// so the geometry below is plain Swift that is easy to read (and to test without an iPhone).
    struct FlatScan {
        struct WallLine {
            var start: Pt
            var end: Pt
            var bottom: Double      // height of the wall's lower edge (RoomPlan's y)
            var height: Double
            var story: Int = 0      // which floor (RoomPlan's count, iOS 17; ScanMerge uses it)
        }
        struct Hole {
            var kind: HouseModel.OpeningKind
            var center: Pt
            var along: Pt           // direction along the wall it sits in
            var width: Double
            var bottom: Double      // height of its lower edge (RoomPlan's y)
            var story: Int = 0      // which floor (RoomPlan's count, iOS 17; ScanMerge uses it)
        }
        struct RoomTag {
            var name: String        // "Bedroom", "Kitchen" ... (numbers are added later)
            var isBedroom: Bool
            var center: Pt
            var story: Int          // which floor of the house (RoomPlan's count)
            var height: Double? = nil   // RoomPlan's y of the room's centre, if known (ScanMerge)
        }
        var walls: [WallLine] = []
        /// Windows, doors and open doorways.
        var holes: [Hole] = []
        /// Floor outlines, each a list of corners.
        var floors: [[Pt]] = []
        /// For each floor outline (same order; may be shorter): its floor number and its height
        /// (RoomPlan's y). Only ScanMerge reads these; convert treats all outlines alike.
        var floorStories: [Int] = []
        var floorHeights: [Double] = []

        func floorStory(_ i: Int) -> Int { i < floorStories.count ? floorStories[i] : 0 }
        func floorHeight(_ i: Int) -> Double? {
            guard i < floorHeights.count, floorHeights[i].isFinite else { return nil }
            return floorHeights[i]
        }
        /// The rooms RoomPlan recognised (its "sections").
        var rooms: [RoomTag] = []
    }

    /// A straight wall on the turned plan.
    fileprivate struct WallSeg {
        var a: Pt
        var b: Pt
        var height: Double
        var length: Double { (b - a).length }
        var dir: Pt { (b - a).unit }
        var mid: Pt { (a + b) * 0.5 }
    }

    /// A piece of wall with one answer: an inside wall, or an outside wall whose outdoor side is `outward`.
    fileprivate struct Piece {
        var a: Pt
        var b: Pt
        var outward: Pt?        // nil = inside wall (scanned floor on both sides)
        var dir: Pt { (b - a).unit }
    }

    /// A rectangle that lines up with x and y.
    fileprivate struct Box {
        var minX: Double
        var maxX: Double
        var minY: Double
        var maxY: Double

        var width: Double { maxX - minX }
        var height: Double { maxY - minY }
        var midX: Double { (minX + maxX) / 2 }
        var midY: Double { (minY + maxY) / 2 }

        func grown(by d: Double) -> Box { Box(minX: minX - d, maxX: maxX + d, minY: minY - d, maxY: maxY + d) }
        func contains(_ p: Pt) -> Bool { p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY }
        func distance(to p: Pt) -> Double {
            let dx = max(minX - p.x, 0, p.x - maxX)
            let dy = max(minY - p.y, 0, p.y - maxY)
            return (dx * dx + dy * dy).squareRoot()
        }

        /// The smallest box around some points (nil if there are none).
        static func around(_ pts: [Pt]) -> Box? {
            let good = pts.filter { $0.isFinite }
            guard let f = good.first else { return nil }
            var b = Box(minX: f.x, maxX: f.x, minY: f.y, maxY: f.y)
            for p in good {
                b.minX = min(b.minX, p.x)
                b.maxX = max(b.maxX, p.x)
                b.minY = min(b.minY, p.y)
                b.maxY = max(b.maxY, p.y)
            }
            return b
        }
    }

    /// A room before it gets its final name.
    fileprivate struct Draft {
        var box: Box
        var name: String
        var isBedroom: Bool
        var story: Int?         // nil = not from RoomPlan's room list
        var region: Int?        // which grown area it came from
    }

    // MARK: - The plan as a grid of small squares

    /// The plan cut into small squares, like the pixels of a picture.
    /// Square number i sits in column i % nx and row i / nx.
    fileprivate struct Grid {
        let x0: Double          // plan position of the grid's top-left corner
        let y0: Double
        let cell: Double        // square size in metres
        let nx: Int             // columns
        let ny: Int             // rows
        var count: Int { nx * ny }

        /// How many squares an area has, and the box around them.
        struct Area {
            var cells: Int
            var box: Box
        }

        init(around box: Box) {
            var size = ScanConverter.cellSize
            let w = max(box.width, size), h = max(box.height, size)
            if (w / size) * (h / size) > Double(ScanConverter.maxCells) {
                size = (w * h / Double(ScanConverter.maxCells)).squareRoot()
            }
            cell = size
            x0 = box.minX
            y0 = box.minY
            nx = max(1, Int((w / size).rounded(.up)))
            ny = max(1, Int((h / size).rounded(.up)))
        }

        /// Column (or row) number of a position. It can be outside the grid.
        func col(_ x: Double) -> Int { Int(max(-1e7, min(1e7, ((x - x0) / cell).rounded(.down)))) }
        func row(_ y: Double) -> Int { Int(max(-1e7, min(1e7, ((y - y0) / cell).rounded(.down)))) }

        /// The square under a point, or nil if the point is off the grid.
        func index(of p: Pt) -> Int? {
            guard p.isFinite else { return nil }
            let c = col(p.x), r = row(p.y)
            guard c >= 0, r >= 0, c < nx, r < ny else { return nil }
            return r * nx + c
        }

        /// The middle of square i.
        func center(_ i: Int) -> Pt {
            Pt(x: x0 + (Double(i % nx) + 0.5) * cell, y: y0 + (Double(i / nx) + 0.5) * cell)
        }

        /// Marks every square whose middle is inside the polygon.
        func paint(_ poly: [Pt], into mask: inout [Bool]) {
            guard poly.count >= 3, let b = Box.around(poly) else { return }
            let c0 = max(0, col(b.minX)), c1 = min(nx - 1, col(b.maxX))
            let r0 = max(0, row(b.minY)), r1 = min(ny - 1, row(b.maxY))
            guard c0 <= c1, r0 <= r1 else { return }
            for r in r0...r1 {
                for c in c0...c1 {
                    let i = r * nx + c
                    if !mask[i] && ScanConverter.isInside(center(i), poly) { mask[i] = true }
                }
            }
        }

        /// Marks the squares along a wall, as a thin line. The line is stretched a little past both
        /// ends so two walls that almost meet at a corner leave no gap.
        func draw(_ a: Pt, _ b: Pt, extend: Double, into mask: inout [Bool]) {
            let len = (b - a).length
            guard len > 1e-6, len.isFinite else { return }
            let u = (b - a) * (1 / len)
            let start = a - u * extend
            let total = len + 2 * extend
            let steps = min(200_000, max(1, Int((total / (cell * 0.5)).rounded(.up))))
            for k in 0...steps {
                let p = start + u * (total * Double(k) / Double(steps))
                if let i = index(of: p) { mask[i] = true }
            }
        }

        /// "Paint bucket": every square in the queue passes its label on to its four neighbours
        /// (left, right, up, down) that are open and have no label yet (-1), and so on.
        /// Afterwards the queue holds every square that was reached.
        func spread(_ queue: inout [Int], labels: inout [Int], open: [Bool]) {
            var head = 0
            func visit(_ j: Int, _ id: Int) {
                if open[j] && labels[j] == -1 {
                    labels[j] = id
                    queue.append(j)
                }
            }
            while head < queue.count {
                let i = queue[head]
                head += 1
                let id = labels[i]
                let c = i % nx
                if c > 0 { visit(i - 1, id) }
                if c < nx - 1 { visit(i + 1, id) }
                if i >= nx { visit(i - nx, id) }
                if i + nx < count { visit(i + nx, id) }
            }
        }

        /// Squares that are walled in: you can't reach them from the edge of the grid without
        /// crossing a wall. Used as the floor when RoomPlan gave no floor outline.
        func walledIn(by walls: [WallSeg]) -> [Bool] {
            var wall = [Bool](repeating: false, count: count)
            for w in walls { draw(w.a, w.b, extend: 0.3, into: &wall) }
            var labels = [Int](repeating: -1, count: count)
            var queue: [Int] = []
            for i in 0..<count {
                let c = i % nx, r = i / nx
                let onEdge = c == 0 || r == 0 || c == nx - 1 || r == ny - 1
                if onEdge && !wall[i] {
                    labels[i] = 0
                    queue.append(i)
                }
            }
            spread(&queue, labels: &labels, open: wall.map { !$0 })
            return (0..<count).map { labels[$0] == -1 && !wall[$0] }
        }

        /// The open square closest to p, at most `reach` metres away.
        func nearestOpen(to p: Pt, open: [Bool], reach: Double) -> Int? {
            guard p.isFinite else { return nil }
            let steps = Int((reach / cell).rounded(.up))
            let pc = col(p.x), pr = row(p.y)
            let c0 = max(0, pc - steps), c1 = min(nx - 1, pc + steps)
            let r0 = max(0, pr - steps), r1 = min(ny - 1, pr + steps)
            guard c0 <= c1, r0 <= r1 else { return nil }
            var best: Int? = nil
            var bestD = reach * reach
            for r in r0...r1 {
                for c in c0...c1 {
                    let i = r * nx + c
                    guard open[i] else { continue }
                    let d = center(i) - p
                    let d2 = d.dot(d)
                    if d2 <= bestD {
                        bestD = d2
                        best = i
                    }
                }
            }
            return best
        }

        /// The average position of the marked squares.
        func average(of mask: [Bool]) -> Pt? {
            var sx = 0.0, sy = 0.0, n = 0.0
            for i in 0..<count where mask[i] {
                let c = center(i)
                sx += c.x
                sy += c.y
                n += 1
            }
            return n > 0 ? Pt(x: sx / n, y: sy / n) : nil
        }

        /// For each label 0..<regions: how many squares it has, and the box around them. The box
        /// ignores the outermost 1.5 % of squares on each side, so a thin strip that leaked under a
        /// door can't stretch the room.
        func areas(labels: [Int], regions: Int) -> [Area?] {
            guard regions > 0 else { return [] }
            var cols = [[Int]](repeating: [Int](repeating: 0, count: nx), count: regions)
            var rows = [[Int]](repeating: [Int](repeating: 0, count: ny), count: regions)
            var cells = [Int](repeating: 0, count: regions)
            for i in 0..<count {
                let k = labels[i]
                guard k >= 0, k < regions else { continue }
                cells[k] += 1
                cols[k][i % nx] += 1
                rows[k][i / nx] += 1
            }
            var result: [Area?] = []
            for k in 0..<regions {
                guard cells[k] > 0 else {
                    result.append(nil)
                    continue
                }
                let cut = Int(Double(cells[k]) * 0.015)
                let xs = ScanConverter.trimmedSpan(cols[k], cut: cut)
                let ys = ScanConverter.trimmedSpan(rows[k], cut: cut)
                let box = Box(minX: x0 + Double(xs.lo) * cell, maxX: x0 + Double(xs.hi + 1) * cell,
                              minY: y0 + Double(ys.lo) * cell, maxY: y0 + Double(ys.hi + 1) * cell)
                result.append(Area(cells: cells[k], box: box))
            }
            return result
        }
    }

    // MARK: - From the flat scan to the house plan

    /// `mode` says how the scan was taken (see ScanMode). It changes two things:
    ///   - indoor: the scanned floor tells us which walls are outside walls, and an opening with
    ///     scanned floor on both sides is an archway or a hallway inside the house.
    ///   - outdoor: the phone only saw the shell of the building, so every wall is an outside wall
    ///     and every opening it found really does lead outdoors.
    ///
    /// `fixedAngle`: turn by this angle instead of working it out from these walls. ScanMerge uses
    /// it so every floor of a house is turned the same way.
    static func convert(_ scan: FlatScan, mode: ScanMode = .indoor, fixedAngle: Double? = nil) -> Result {
        // 0. Leave out parts with numbers no house has (a damaged or runaway scan). A wall 1e300 m
        // long would overflow the grid below, and the plan made from it would hang the CO model.
        let usable = usableParts(of: scan)
        let scan = usable.scan
        let inputDropped = usable.dropped
        // 1. Turn the plan so most walls run along x or y.
        let angle = fixedAngle ?? mainWallAngle(scan.walls)
        let cosA = cos(angle), sinA = sin(angle)
        func turn(_ p: Pt) -> Pt { Pt(x: cosA * p.x + sinA * p.y, y: cosA * p.y - sinA * p.x) }

        var walls: [WallSeg] = []
        for w in scan.walls {
            var a = turn(w.start), b = turn(w.end)
            straighten(&a, &b)
            let seg = WallSeg(a: a, b: b, height: w.height)
            if a.isFinite && b.isFinite && seg.length > 0.05 { walls.append(seg) }
        }
        var holes: [FlatScan.Hole] = []
        for h in scan.holes {
            var t = h
            t.center = turn(h.center)
            t.along = turn(h.along).unit
            if t.center.isFinite { holes.append(t) }
        }
        var floors: [[Pt]] = []
        for poly in scan.floors where poly.count >= 3 {
            floors.append(poly.map { turn($0) })
        }
        var tags: [FlatScan.RoomTag] = []
        for r in scan.rooms {
            var t = r
            t.center = turn(r.center)
            if t.center.isFinite { tags.append(t) }
        }
        // Lower edges of the full-height walls = where each floor level is (for window sill heights).
        let wallBottoms = scan.walls.filter { $0.height > 1.5 }.map { $0.bottom }.filter { $0.isFinite }

        // 2. A grid of small squares covering every wall and floor corner, plus 1.5 m around.
        let wallEnds = walls.flatMap { [$0.a, $0.b] }
        guard let outline = Box.around(wallEnds + floors.flatMap { $0 }) else {
            // Nothing usable in the scan: one placeholder room, so nothing else breaks.
            let room = HouseModel.Room(name: "Scanned space", center: .zero, size: CGSize(width: 4, height: 4), isBedroom: false)
            return checked(Result(house: HouseModel(walls: [], openings: [], rooms: [room], scanMode: mode),
                                  planRotation: angle), dropped: inputDropped)
        }
        let grid = Grid(around: outline.grown(by: 1.5))
        let cellArea = grid.cell * grid.cell
        func squareMetres(_ mask: [Bool]) -> Double {
            Double(mask.reduce(0) { $0 + ($1 ? 1 : 0) }) * cellArea
        }

        // 3. Where is the floor? Best: RoomPlan's floor outlines. Next best: whatever the walls enclose.
        var floorMask = [Bool](repeating: false, count: grid.count)
        var floorKnown = false
        if mode == .outdoor {
            // Walking around the outside, the floor RoomPlan sees is the ground, not the rooms.
            // What we want instead is the footprint of the building: the area the walls enclose.
            floorMask = grid.walledIn(by: walls)
            floorKnown = squareMetres(floorMask) >= 2
        } else {
            for poly in floors { grid.paint(poly, into: &floorMask) }
            floorKnown = squareMetres(floorMask) >= 2
            if !floorKnown {
                floorMask = grid.walledIn(by: walls)
                floorKnown = squareMetres(floorMask) >= 2
            }
        }
        // The wall lines themselves: rooms can't grow through them.
        var wallMask = [Bool](repeating: false, count: grid.count)
        for w in walls { grid.draw(w.a, w.b, extend: 0.1, into: &wallMask) }

        let wallBox = Box.around(wallEnds) ?? outline
        let middle: Pt = (floorKnown ? grid.average(of: floorMask) : nil) ?? Pt(x: wallBox.midX, y: wallBox.midY)

        // 4. Outside walls.
        var pieces: [Piece] = []
        for w in walls {
            if mode == .outdoor {
                // Walking around the house: every wall the phone saw is part of the outside shell,
                // and the outdoors is the side the user walked on, away from the middle.
                let away = facingAway(w.dir.left, at: w.mid, from: Pt(x: wallBox.midX, y: wallBox.midY))
                pieces.append(Piece(a: w.a, b: w.b, outward: away))
            } else if floorKnown {
                pieces += splitByFloor(w, floor: floorMask, grid: grid, middle: middle)
            } else {
                // No floor information at all: the old simple rule. A wall within 1 m of the
                // edge of the scan is an outside wall.
                let m = w.mid
                let edge = min(m.x - wallBox.minX, wallBox.maxX - m.x, m.y - wallBox.minY, wallBox.maxY - m.y)
                let out: Pt? = edge < 1.0 ? facingAway(w.dir.left, at: m, from: middle) : nil
                pieces.append(Piece(a: w.a, b: w.b, outward: out))
            }
        }

        // 5. Windows, doors, archways and hallways.
        //
        // RoomPlan hands us three kinds of hole: windows, doors and "openings" (a doorway with no
        // door in it, like an archway). It cannot tell us whether the far side of a hole is the
        // outdoors or just the next room, so we work that out here and the user confirms it
        // afterwards in OpeningLabelView. Nothing is marked as checked (isLabeled stays false).
        var openings: [HouseModel.Opening] = []
        for h in holes {
            let host = hostPiece(for: h, in: pieces)
            // Two signs that a hole is inside the house: the wall it sits in has scanned floor on
            // both sides (so it is an inside wall), or the hole itself has floor on both sides.
            let onInsideWall: Bool
            if let host = host {
                onInsideWall = host.outward == nil
            } else {
                onInsideWall = false
            }
            let scannedBothSides = floorKnown && floorOnBothSides(of: h, floor: floorMask, grid: grid)
            let interior = mode == .indoor && (onInsideWall || scannedBothSides)

            var position = h.center
            let outward: Pt
            if let host = host {
                position = closestPoint(on: host, to: h.center)
                outward = host.outward ?? facingAway(host.dir.left, at: position, from: middle)
            } else {
                outward = outdoorSide(of: h, floor: floorKnown ? floorMask : nil, grid: grid, middle: middle)
            }

            // RoomPlan's "opening" is an archway. A door between two scanned rooms is a hallway
            // door. Everything else keeps the kind RoomPlan gave it.
            let kind: HouseModel.OpeningKind
            switch h.kind {
            case .opening, .archway:
                kind = .archway
            case .door, .hallway:
                kind = interior ? .hallway : .door
            default:
                kind = h.kind                               // window, vent
            }
            // Only a window, door or vent in an outside wall is a way in for outside air. An archway
            // or a hallway joins two parts of the inside, so no outside air comes in there. On an
            // outdoor scan everything the phone saw is in the outside shell of the house.
            let leadsOutside = mode == .outdoor || (!interior && !kind.isInteriorByDefault)

            let floorLevel = levelBelow(h.bottom, bottoms: wallBottoms)
            // Only a window or a vent sits above the floor; a door, archway or hallway starts at it.
            let sill: Double = (kind == .window || kind == .vent) ? max(0, h.bottom - floorLevel) : 0
            openings.append(HouseModel.Opening(kind: kind, position: position.cgPoint,
                                               outwardNormal: outward.cgVector,
                                               width: max(0.1, h.width), sillHeight: sill,
                                               leadsOutside: leadsOutside, isLabeled: false))
        }

        // 6. Rooms. The squares a room may grow into: floor that is not under a wall.
        var roomSpace = [Bool](repeating: false, count: grid.count)
        for i in 0..<grid.count where !wallMask[i] {
            roomSpace[i] = floorKnown ? floorMask[i] : wallBox.contains(grid.center(i))
        }

        var labels = [Int](repeating: -1, count: grid.count)
        var regionTags: [FlatScan.RoomTag?] = []    // the recognised room each area grew from (nil = extra space)
        let distinctTags = removeDuplicates(tags)
        if !distinctTags.isEmpty {
            // Every recognised room starts at its centre (moved onto the nearest floor square) ...
            var queue: [Int] = []
            for tag in distinctTags {
                guard let seed = grid.nearestOpen(to: tag.center, open: roomSpace, reach: 2.0),
                      labels[seed] == -1 else { continue }
                labels[seed] = regionTags.count
                regionTags.append(tag)
                queue.append(seed)
            }
            // ... and all of them grow at the same speed. Where no wall separates two rooms,
            // the border ends up halfway between them.
            grid.spread(&queue, labels: &labels, open: roomSpace)

            // Floor that no recognised room reached (a hall, say) becomes a room of its own if it is
            // at least 2.5 m2. Smaller bits (closets) are left out.
            if floorKnown {
                for i in 0..<grid.count where roomSpace[i] && labels[i] == -1 {
                    labels[i] = regionTags.count
                    var part = [i]
                    grid.spread(&part, labels: &labels, open: roomSpace)
                    if Double(part.count) * cellArea >= 2.5 {
                        regionTags.append(nil)
                    } else {
                        for j in part { labels[j] = -2 }
                    }
                }
            }
        }

        func makeDrafts(extraName: String) -> [Draft] {
            var list: [Draft] = []
            let found = grid.areas(labels: labels, regions: regionTags.count)
            for (k, item) in found.enumerated() {
                guard let item = item, Double(item.cells) * cellArea >= 1.0 else { continue }
                let box = snap(item.box, to: walls)
                if let tag = regionTags[k] {
                    list.append(Draft(box: box, name: tag.name, isBedroom: tag.isBedroom, story: tag.story, region: k))
                } else {
                    list.append(Draft(box: box, name: extraName, isBedroom: false, story: nil, region: k))
                }
            }
            return list
        }

        var drafts = makeDrafts(extraName: "Other space")
        if drafts.isEmpty {
            // RoomPlan recognised no rooms (or none of them worked out): one room for the whole scan.
            labels = roomSpace.map { $0 ? 0 : -1 }
            regionTags = [nil]
            drafts = makeDrafts(extraName: "Scanned space")
        }
        if drafts.isEmpty {
            drafts = [Draft(box: wallBox, name: "Scanned space", isBedroom: false, story: nil, region: nil)]
        }

        // 7. Names ("Bedroom 1", "Kitchen" ...), floor height and room height.
        let lowestStory = drafts.compactMap { $0.story }.min() ?? 0
        // Reading order: lower floors first, then top to bottom (in 2 m bands), then left to right.
        drafts.sort { a, b in
            let sa = a.story ?? lowestStory, sb = b.story ?? lowestStory
            if sa != sb { return sa < sb }
            let ba = (a.box.midY / 2).rounded(.down), bb = (b.box.midY / 2).rounded(.down)
            if ba != bb { return ba < bb }
            return a.box.midX < b.box.midX
        }
        var totals: [String: Int] = [:]
        for d in drafts { totals[d.name, default: 0] += 1 }
        var seen: [String: Int] = [:]
        let allHeights = walls.map { $0.height }.filter { $0 > 1.5 }
        var rooms: [HouseModel.Room] = []
        var roomBoxes: [Box] = []
        var roomOfRegion: [Int: Int] = [:]
        for d in drafts {
            seen[d.name, default: 0] += 1
            let numbered = d.isBedroom || (totals[d.name] ?? 0) > 1
            let name = numbered ? "\(d.name) \(seen[d.name] ?? 1)" : d.name
            let floorZ = Double((d.story ?? lowestStory) - lowestStory) * storyHeight
            let around = d.box.grown(by: 0.4)
            let nearby = walls.filter { around.contains($0.mid) && $0.height > 1.5 }.map { $0.height }
            let ceiling = min(5.0, max(2.0, median(nearby) ?? median(allHeights) ?? defaultCeiling))
            let room = HouseModel.Room(name: name,
                                       center: CGPoint(x: d.box.midX, y: d.box.midY),
                                       size: CGSize(width: d.box.width, height: d.box.height),
                                       isBedroom: d.isBedroom,
                                       floorZ: floorZ,
                                       ceilingHeight: ceiling)
            if let r = d.region { roomOfRegion[r] = rooms.count }
            rooms.append(room)
            roomBoxes.append(d.box)
        }

        // 8. Each window and door belongs to the room just inside it (or else the nearest room).
        for i in openings.indices {
            let p = Pt(openings[i].position)
            let inward = -Pt(openings[i].outwardNormal)
            var pick: Int? = nil
            for step in [0.3, 0.6, 1.0] {
                if let c = grid.index(of: p + inward * step), labels[c] >= 0, let r = roomOfRegion[labels[c]] {
                    pick = r
                    break
                }
            }
            if pick == nil {
                pick = roomBoxes.indices.min { roomBoxes[$0].distance(to: p) < roomBoxes[$1].distance(to: p) }
            }
            if let r = pick { openings[i].roomID = rooms[r].id }
        }

        // facesOutside starts out the same as isExterior. The user can correct it later for a wall
        // that only looks like an outside wall because nobody scanned the room behind it.
        let houseWalls = pieces.map {
            HouseModel.Wall(start: $0.a.cgPoint, end: $0.b.cgPoint,
                            isExterior: $0.outward != nil, facesOutside: $0.outward != nil)
        }
        return checked(Result(house: HouseModel(walls: houseWalls, openings: openings, rooms: rooms,
                                                scanMode: mode),
                              planRotation: angle), dropped: inputDropped)
    }

    // MARK: - Parts no house has

    /// The scan without the parts whose numbers no house has: a wall longer than
    /// HouseModel.maxSideM, a window or door wider than that, or any point further than
    /// HouseModel.maxCoordinateM from where the scan started. `dropped` is true when anything was
    /// left out: then the plan is marked (HouseModel.droppedBadItems), a broken scan that is never
    /// Lower risk. Points that aren't real numbers at all are left for `convert`, which has always
    /// skipped those walls, windows and room tags quietly; a floor outline with one is left out here.
    /// A normal scan comes back unchanged.
    static func usableParts(of scan: FlatScan) -> (scan: FlatScan, dropped: Bool) {
        let far = HouseModel.maxCoordinateM, long = HouseModel.maxSideM
        func near(_ p: Pt) -> Bool { abs(p.x) <= far && abs(p.y) <= far }
        var out = scan
        var dropped = false
        out.walls = scan.walls.filter { w in
            guard w.start.isFinite, w.end.isFinite else { return true }     // convert skips these
            if near(w.start), near(w.end), (w.end - w.start).length <= long { return true }
            dropped = true
            return false
        }
        out.holes = scan.holes.filter { h in
            guard h.center.isFinite else { return true }                     // convert skips these
            if near(h.center), h.width.isFinite, abs(h.width) <= long { return true }
            dropped = true
            return false
        }
        out.rooms = scan.rooms.filter { t in
            guard t.center.isFinite else { return true }                     // convert skips these
            if near(t.center) { return true }
            dropped = true
            return false
        }
        out.floors = []
        out.floorStories = []
        out.floorHeights = []
        for i in scan.floors.indices {
            let poly = scan.floors[i]
            if !poly.allSatisfy({ $0.isFinite && near($0) }) {
                dropped = true
                continue
            }
            out.floors.append(poly)
            if i < scan.floorStories.count { out.floorStories.append(scan.floorStories[i]) }
            if i < scan.floorHeights.count { out.floorHeights.append(scan.floorHeights[i]) }
        }
        return (out, dropped)
    }

    /// The converted plan, checked: items that are still not usable (HouseModel.withoutBadItems)
    /// are left out, and the plan is marked when anything was left out here or before.
    static func checked(_ result: Result, dropped: Bool) -> Result {
        var r = result
        r.house = r.house.withoutBadItems()
        if dropped { r.house.droppedBadItems = true }
        return r
    }

    // MARK: - Geometry helpers

    /// The direction most walls run in, between -45 and +45 degrees (in radians).
    /// Trick: multiply each wall's angle by 4. Walls at 0, 90, 180 and 270 degrees then all point the
    /// same way, so their average (longer walls count more) gives the house's "grid" direction.
    static func mainWallAngle(_ walls: [FlatScan.WallLine]) -> Double {
        var sx = 0.0, sy = 0.0
        for w in walls {
            let d = w.end - w.start
            let len = d.length
            guard len > 0.3, len.isFinite else { continue }
            let a = 4 * atan2(d.y, d.x)
            sx += len * cos(a)
            sy += len * sin(a)
        }
        guard sx * sx + sy * sy > 1e-9 else { return 0 }
        return atan2(sy, sx) / 4
    }

    /// Makes a wall that is within 6 degrees of level (or upright) exactly level (or upright).
    private static func straighten(_ a: inout Pt, _ b: inout Pt) {
        let tilt = atan2(abs(b.y - a.y), abs(b.x - a.x))     // 0 = left-right, pi/2 = up-down
        let limit = 6.0 * Double.pi / 180
        if tilt < limit {
            let y = (a.y + b.y) / 2
            a.y = y
            b.y = y
        } else if tilt > Double.pi / 2 - limit {
            let x = (a.x + b.x) / 2
            a.x = x
            b.x = x
        }
    }

    /// Cuts a wall into pieces and decides for each piece: inside wall, or outside wall (and which
    /// side is outdoors). Every half metre along the wall we look 0.3 m and 0.6 m to each side.
    /// Scanned floor on both sides = inside wall. No floor on one side = that side is outdoors (or a part
    /// of the house nobody scanned, which we also count as outside, to stay on the cautious side).
    private static func splitByFloor(_ w: WallSeg, floor: [Bool], grid: Grid, middle: Pt) -> [Piece] {
        let len = w.length
        let n = max(1, Int((len / 0.5).rounded(.up)))
        let step = len / Double(n)
        let u = w.dir
        let left = u.left

        // One answer per look: 0 = inside wall, +1 = outdoors on the left side, -1 = on the right side.
        var answers: [Int] = []
        for k in 0..<n {
            let p = w.a + u * (step * (Double(k) + 0.5))
            let floorLeft = hasFloor(p + left * 0.3, floor, grid) || hasFloor(p + left * 0.6, floor, grid)
            let floorRight = hasFloor(p - left * 0.3, floor, grid) || hasFloor(p - left * 0.6, floor, grid)
            if floorLeft && floorRight {
                answers.append(0)
            } else if floorRight {
                answers.append(1)
            } else if floorLeft {
                answers.append(-1)
            } else {
                // no floor on either side: point away from the middle of the house
                answers.append((p - middle).dot(left) >= 0 ? 1 : -1)
            }
        }

        // Neighbouring looks with the same answer form a run.
        struct Run {
            var answer: Int
            var from: Int       // first look
            var to: Int         // one past the last look
            var size: Int { to - from }
        }
        var runs: [Run] = []
        for (k, answer) in answers.enumerated() {
            if let last = runs.last, last.answer == answer {
                runs[runs.count - 1].to = k + 1
            } else {
                runs.append(Run(answer: answer, from: k, to: k + 1))
            }
        }
        // Runs shorter than 0.9 m are probably noise: the longer neighbour swallows them.
        while runs.count > 1 {
            guard let k = runs.indices.min(by: { runs[$0].size < runs[$1].size }),
                  Double(runs[k].size) * step < 0.9 else { break }
            let before = k > 0 ? runs[k - 1].size : -1
            let after = k < runs.count - 1 ? runs[k + 1].size : -1
            if before >= after {
                runs[k - 1].to = runs[k].to
            } else {
                runs[k + 1].from = runs[k].from
            }
            runs.remove(at: k)
            // neighbours that now give the same answer become one run
            var j = 1
            while j < runs.count {
                if runs[j].answer == runs[j - 1].answer {
                    runs[j - 1].to = runs[j].to
                    runs.remove(at: j)
                } else {
                    j += 1
                }
            }
        }

        var pieces: [Piece] = []
        for r in runs {
            let a = w.a + u * (Double(r.from) * step)
            let b = w.a + u * (Double(r.to) * step)
            let out: Pt? = r.answer == 0 ? nil : (r.answer > 0 ? left : -left)
            pieces.append(Piece(a: a, b: b, outward: out))
        }
        return pieces
    }

    private static func hasFloor(_ p: Pt, _ floor: [Bool], _ grid: Grid) -> Bool {
        guard let i = grid.index(of: p) else { return false }
        return floor[i]
    }

    /// Scanned floor on BOTH sides of a window, door or archway means it joins two spaces the user
    /// walked through, so it is inside the house and not a way in from outdoors.
    private static func floorOnBothSides(of h: FlatScan.Hole, floor: [Bool], grid: Grid) -> Bool {
        let n = h.along.left        // across the hole, to one side of the wall
        let oneSide = hasFloor(h.center + n * 0.4, floor, grid) || hasFloor(h.center + n * 0.8, floor, grid)
        let other = hasFloor(h.center - n * 0.4, floor, grid) || hasFloor(h.center - n * 0.8, floor, grid)
        return oneSide && other
    }

    /// Flips an arrow, if needed, so it points away from the middle of the house.
    private static func facingAway(_ n: Pt, at p: Pt, from middle: Pt) -> Pt {
        (p - middle).dot(n) >= 0 ? n : -n
    }

    /// The wall piece a window or door sits in: roughly parallel, within 40 cm of its line.
    private static func hostPiece(for h: FlatScan.Hole, in pieces: [Piece]) -> Piece? {
        var best: Piece? = nil
        var bestScore = Double.infinity
        for piece in pieces {
            let d = piece.b - piece.a
            let len = d.length
            guard len > 0.05 else { continue }
            let u = d * (1 / len)
            guard abs(u.dot(h.along)) > 0.85 else { continue }      // within about 30 degrees
            let t = (h.center - piece.a).dot(u)                      // how far along the wall
            let off = abs((h.center - piece.a).dot(u.left))          // how far from the wall's line
            let overhang = max(0, -t, t - len)                       // past either end
            guard off < 0.4, overhang < 0.3 else { continue }
            let score = off + overhang
            if score < bestScore {
                bestScore = score
                best = piece
            }
        }
        return best
    }

    private static func closestPoint(on piece: Piece, to q: Pt) -> Pt {
        let ab = piece.b - piece.a
        let l2 = ab.dot(ab)
        guard l2 > 1e-12 else { return piece.a }
        let t = max(0, min(1, (q - piece.a).dot(ab) / l2))
        return piece.a + ab * t
    }

    /// For a window or door that isn't on any wall we know: its outdoor side is the side with no floor.
    private static func outdoorSide(of h: FlatScan.Hole, floor: [Bool]?, grid: Grid, middle: Pt) -> Pt {
        let n = h.along.left
        if let floor = floor {
            let l = hasFloor(h.center + n * 0.4, floor, grid) || hasFloor(h.center + n * 0.8, floor, grid)
            let r = hasFloor(h.center - n * 0.4, floor, grid) || hasFloor(h.center - n * 0.8, floor, grid)
            if r && !l { return n }
            if l && !r { return -n }
        }
        return facingAway(n, at: h.center, from: middle)
    }

    /// The floor level under a window: the highest wall bottom that is not above the window.
    private static func levelBelow(_ y: Double, bottoms: [Double]) -> Double {
        let below = bottoms.filter { $0 <= y + 0.15 }
        return below.max() ?? bottoms.min() ?? y
    }

    /// Moves each side of a room's box onto a wall line if one runs within 35 cm of it, so the
    /// rectangle sits on the wall lines (FEATURE_SPEC: rectangles are measured to the walls).
    private static func snap(_ box: Box, to walls: [WallSeg]) -> Box {
        let reach = 0.35
        var edges = [box.minX, box.maxX, box.minY, box.maxY]
        var best = [reach, reach, reach, reach]
        for w in walls {
            if w.a.x == w.b.x {
                // an up-down wall: it can carry the left or right side of the box
                let overlap = min(max(w.a.y, w.b.y), box.maxY) - max(min(w.a.y, w.b.y), box.minY)
                guard overlap >= min(0.5, 0.3 * box.height) else { continue }
                for k in 0...1 {
                    let d = abs(w.a.x - (k == 0 ? box.minX : box.maxX))
                    if d < best[k] {
                        best[k] = d
                        edges[k] = w.a.x
                    }
                }
            } else if w.a.y == w.b.y {
                // a left-right wall: it can carry the top or bottom side of the box
                let overlap = min(max(w.a.x, w.b.x), box.maxX) - max(min(w.a.x, w.b.x), box.minX)
                guard overlap >= min(0.5, 0.3 * box.width) else { continue }
                for k in 2...3 {
                    let d = abs(w.a.y - (k == 2 ? box.minY : box.maxY))
                    if d < best[k] {
                        best[k] = d
                        edges[k] = w.a.y
                    }
                }
            }
        }
        guard edges[1] - edges[0] > 0.5, edges[3] - edges[2] > 0.5 else { return box }
        return Box(minX: edges[0], maxX: edges[1], minY: edges[2], maxY: edges[3])
    }

    /// RoomPlan sometimes lists the same room twice. Keep one if two of the same kind are within 1 m.
    private static func removeDuplicates(_ tags: [FlatScan.RoomTag]) -> [FlatScan.RoomTag] {
        var kept: [FlatScan.RoomTag] = []
        for t in tags {
            let twin = kept.contains { $0.name == t.name && $0.story == t.story && ($0.center - t.center).length < 1.0 }
            if !twin { kept.append(t) }
        }
        return kept
    }

    /// First and last slot of a list of counts, skipping up to `cut` counts at each end.
    private static func trimmedSpan(_ h: [Int], cut: Int) -> (lo: Int, hi: Int) {
        var lo = 0, sum = 0
        while lo < h.count - 1 {
            sum += h[lo]
            if sum > cut { break }
            lo += 1
        }
        var hi = h.count - 1
        sum = 0
        while hi > 0 {
            sum += h[hi]
            if sum > cut { break }
            hi -= 1
        }
        return lo <= hi ? (lo, hi) : (lo, lo)
    }

    /// Is point p inside the polygon? Count how many edges a line going right from p crosses:
    /// an odd number means inside.
    private static func isInside(_ p: Pt, _ poly: [Pt]) -> Bool {
        var inside = false
        var j = poly.count - 1
        for i in 0..<poly.count {
            let a = poly[i], b = poly[j]
            if (a.y > p.y) != (b.y > p.y) {
                let x = a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y)
                if p.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    private static func distance(_ p: Pt, toSegment a: Pt, _ b: Pt) -> Double {
        let ab = b - a
        let l2 = ab.dot(ab)
        guard l2 > 1e-12 else { return (p - a).length }
        let t = max(0, min(1, (p - a).dot(ab) / l2))
        return (p - (a + ab * t)).length
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        return s[s.count / 2]
    }

    /// The outline around some points, like a rubber band stretched around pins ("convex hull").
    static func convexHull(_ pts: [Pt]) -> [Pt] {
        let s = pts.filter { $0.isFinite }.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard s.count >= 3 else { return s }
        func turnsLeft(_ o: Pt, _ a: Pt, _ b: Pt) -> Bool {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) > 0
        }
        var lower: [Pt] = []
        for p in s {
            while lower.count >= 2 && !turnsLeft(lower[lower.count - 2], lower[lower.count - 1], p) { lower.removeLast() }
            lower.append(p)
        }
        var upper: [Pt] = []
        for p in s.reversed() {
            while upper.count >= 2 && !turnsLeft(upper[upper.count - 2], upper[upper.count - 1], p) { upper.removeLast() }
            upper.append(p)
        }
        lower.removeLast()
        upper.removeLast()
        return lower + upper
    }

    /// RoomPlan's floor corners can be read two ways: relative to the floor's own position, or as
    /// plain room coordinates. We try both readings (a and b) and keep the one whose corners land on
    /// the scanned walls. If that doesn't decide it, we keep the one that is flat and centred where
    /// RoomPlan says the floor is.
    static func pickOutline(_ a: [Pt], heightsA: [Double], or b: [Pt], heightsB: [Double],
                            center: Pt, walls: [FlatScan.WallLine]) -> [Pt] {
        func shareOnWalls(_ poly: [Pt]) -> Double {
            guard !walls.isEmpty, !poly.isEmpty else { return 0 }
            var hits = 0
            for p in poly {
                for w in walls where distance(p, toSegment: w.start, w.end) < 0.5 {
                    hits += 1
                    break
                }
            }
            return Double(hits) / Double(poly.count)
        }
        func untidiness(_ poly: [Pt], _ heights: [Double]) -> Double {
            let spread = (heights.max() ?? 0) - (heights.min() ?? 0)     // a floor should be flat
            var sum = Pt(x: 0, y: 0)
            for p in poly { sum = sum + p }
            let mid = sum * (1 / Double(max(1, poly.count)))
            return spread + (mid - center).length
        }
        let shareA = shareOnWalls(a), shareB = shareOnWalls(b)
        if abs(shareA - shareB) > 0.15 { return shareA > shareB ? a : b }
        return untidiness(a, heightsA) <= untidiness(b, heightsB) ? a : b
    }

    // MARK: - Reading Apple's RoomPlan result

#if canImport(RoomPlan)
    /// Reads Apple's RoomPlan result and converts it. Floors and room types need iOS 17.
    @available(iOS 17.0, *)
    static func convert(_ room: CapturedRoom, mode: ScanMode = .indoor) -> Result {
        convert(flatScan(of: room), mode: mode)
    }

    /// Same as `convert`, for code that only needs the house.
    @available(iOS 17.0, *)
    static func houseModel(from room: CapturedRoom, mode: ScanMode = .indoor) -> HouseModel {
        convert(room, mode: mode).house
    }

    /// Several rooms scanned one by one (Add a room) and joined by Apple's StructureBuilder into one
    /// CapturedStructure. ScanMerge converts each floor on its own and stacks them.
    @available(iOS 17.0, *)
    static func convert(_ structure: CapturedStructure, mode: ScanMode = .indoor) -> Result {
        let usable = usableParts(of: flatScan(of: structure))
        return checked(ScanMerge.convert(usable.scan, mode: mode), dropped: usable.dropped)
    }

    /// Copies what we need out of RoomPlan's result for one room (one capture).
    @available(iOS 17.0, *)
    static func flatScan(of room: CapturedRoom) -> FlatScan {
        flatScan(walls: room.walls, windows: room.windows, doors: room.doors, openings: room.openings,
                 floors: room.floors, sections: room.sections)
    }

    /// The same for a merged structure (CapturedStructure.Surface and .Section are the same types
    /// as CapturedRoom's: Apple's docs declare them as typealiases).
    @available(iOS 17.0, *)
    static func flatScan(of structure: CapturedStructure) -> FlatScan {
        flatScan(walls: structure.walls, windows: structure.windows, doors: structure.doors,
                 openings: structure.openings, floors: structure.floors, sections: structure.sections)
    }

    /// Copies what we need out of RoomPlan's result.
    /// RoomPlan uses metres with y pointing up. Seen from above, the plan is (x, z): screen y = RoomPlan z.
    /// Every surface and section also keeps its floor number (`story`, iOS 17) for ScanMerge.
    @available(iOS 17.0, *)
    private static func flatScan(walls: [CapturedRoom.Surface], windows: [CapturedRoom.Surface],
                                 doors: [CapturedRoom.Surface], openings: [CapturedRoom.Surface],
                                 floors: [CapturedRoom.Surface], sections: [CapturedRoom.Section]) -> FlatScan {
        var scan = FlatScan()

        for w in walls {
            let c = planPoint(w.transform), d = planDir(w.transform)
            let half = Double(w.dimensions.x) / 2
            let height = Double(w.dimensions.y)
            let bottom = Double(w.transform.columns.3.y) - height / 2
            scan.walls.append(FlatScan.WallLine(start: c - d * half, end: c + d * half, bottom: bottom,
                                                height: height, story: w.story))
        }

        func hole(_ s: CapturedRoom.Surface, _ kind: HouseModel.OpeningKind) -> FlatScan.Hole {
            let height = Double(s.dimensions.y)
            return FlatScan.Hole(kind: kind, center: planPoint(s.transform), along: planDir(s.transform),
                                 width: Double(s.dimensions.x), bottom: Double(s.transform.columns.3.y) - height / 2,
                                 story: s.story)
        }
        for s in windows { scan.holes.append(hole(s, .window)) }
        for s in doors { scan.holes.append(hole(s, .door)) }
        // RoomPlan's "openings" are doorways with no door in them, which is what we call an archway.
        for s in openings { scan.holes.append(hole(s, .archway)) }

        // iOS 17: the floor, as an outline.
        for f in floors {
            let outline = floorOutline(f, walls: scan.walls)
            if outline.count >= 3 {
                scan.floors.append(outline)
                scan.floorStories.append(f.story)
                scan.floorHeights.append(Double(f.transform.columns.3.y))
            }
        }

        // iOS 17: the rooms RoomPlan recognised ("sections"), each with a kind, a centre and a floor number.
        for section in sections {
            let name: String
            var bedroom = false
            switch section.label {
            case .bedroom:
                name = "Bedroom"
                bedroom = true
            case .bathroom:
                name = "Bathroom"
            case .kitchen:
                name = "Kitchen"
            case .livingRoom:
                name = "Living room"
            case .diningRoom:
                name = "Dining room"
            default:
                name = "Room"       // .unidentified, or a kind of room added in a later iOS
            }
            let c = section.center
            scan.rooms.append(FlatScan.RoomTag(name: name, isBedroom: bedroom,
                                               center: Pt(x: Double(c.x), y: Double(c.z)),
                                               story: section.story, height: Double(c.y)))
        }
        return scan
    }

    /// The floor's outline seen from above, from RoomPlan's floor corners (`polygonCorners`, iOS 17).
    /// If a floor has no corners, we use the box from its size and position instead.
    @available(iOS 17.0, *)
    private static func floorOutline(_ f: CapturedRoom.Surface, walls: [FlatScan.WallLine]) -> [Pt] {
        let t = f.transform
        let corners = f.polygonCorners
        guard corners.count >= 3 else { return boxOutline(t, f.dimensions) }
        var moved: [Pt] = []
        var movedHeights: [Double] = []
        var plain: [Pt] = []
        var plainHeights: [Double] = []
        for c in corners {
            let w = t * simd_float4(c.x, c.y, c.z, 1)       // the corner moved by the floor's position
            moved.append(Pt(x: Double(w.x), y: Double(w.z)))
            movedHeights.append(Double(w.y))
            plain.append(Pt(x: Double(c.x), y: Double(c.z)))
            plainHeights.append(Double(c.y))
        }
        return pickOutline(moved, heightsA: movedHeights, or: plain, heightsB: plainHeights,
                           center: planPoint(t), walls: walls)
    }

    /// The footprint of a surface's box, seen from above.
    private static func boxOutline(_ t: simd_float4x4, _ d: simd_float3) -> [Pt] {
        var pts: [Pt] = []
        let signs: [Float] = [-0.5, 0.5]
        for sx in signs {
            for sy in signs {
                for sz in signs {
                    let w = t * simd_float4(sx * d.x, sy * d.y, sz * d.z, 1)
                    pts.append(Pt(x: Double(w.x), y: Double(w.z)))
                }
            }
        }
        return convexHull(pts)
    }

    /// Where a surface is, seen from above.
    private static func planPoint(_ t: simd_float4x4) -> Pt {
        Pt(x: Double(t.columns.3.x), y: Double(t.columns.3.z))
    }

    /// The direction a surface runs in (its own x axis), seen from above.
    private static func planDir(_ t: simd_float4x4) -> Pt {
        Pt(x: Double(t.columns.0.x), y: Double(t.columns.0.z)).unit
    }
#endif
}
