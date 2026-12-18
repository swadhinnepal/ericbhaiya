import Foundation
import CoreGraphics

/// Joins rooms scanned one by one ("Add a room" on the scan screen) into one plan.
///
/// Apple recommends one room per RoomPlan session, so ScanView scans the home room by room in one
/// shared AR session (every room lands in the same coordinates) and Apple's StructureBuilder joins
/// them into one CapturedStructure. ScanConverter.flatScan turns that (or, if joining fails, each
/// room on its own) into a FlatScan, and this file does the rest in plain Swift (no RoomPlan types,
/// so it builds and is tested on Linux, GenSpotTests/ScanMergeTests):
///   1. Walls and openings two neighbouring rooms both saw (a shared wall, the door between them)
///      are kept once.
///   2. Each floor of the house is converted on its own (ScanConverter.convert), all turned by the
///      same angle, and stacked. RoomPlan's floor number (`story`, iOS 17) says which floor a wall,
///      opening or room is on; if RoomPlan gives only one number but the walls clearly stand at
///      two heights (1.5 m or more apart), the heights decide.
///   3. Floor heights: the lowest scanned floor is 0 m (same rule as ScanConverter). A floor above
///      gets its measured height over the lowest one when that is 2 to 4.5 m a storey, else 2.7 m
///      a storey (ScanConverter.storyHeight).
enum ScanMerge {
    typealias FlatScan = ScanConverter.FlatScan
    typealias Pt = ScanConverter.Pt

    // MARK: - Settings (metres)

    /// Two walls side by side closer than this (and overlapping) are the same wall seen from two rooms.
    static let sameWallGap = 0.3
    /// Two openings of the same kind with centres closer than this are the same opening.
    static let sameOpeningGap = 0.6
    /// Wall bottoms this far apart (or more) are on different floors.
    static let storyGap = 1.5
    /// A measured floor-to-floor height outside this range (per storey) is not trusted.
    static let storyStep: ClosedRange<Double> = 2.0...4.5
    /// Only full-height walls (taller than this) tell where a floor is.
    static let fullWall = 1.5

    // MARK: - 1. Joining rooms

    /// All the rooms' walls, openings, floors and room tags in one scan (they share one AR session,
    /// so they are already in the same coordinates). Duplicates are removed later, in `convert`.
    static func combine(_ scans: [FlatScan]) -> FlatScan {
        var out = FlatScan()
        for s in scans {
            out.walls += s.walls
            out.holes += s.holes
            for i in s.floors.indices {
                out.floors.append(s.floors[i])
                out.floorStories.append(s.floorStory(i))
                out.floorHeights.append(s.floorHeight(i) ?? .nan)
            }
            out.rooms += s.rooms
        }
        return out
    }

    /// The same scan with walls and openings that were seen twice kept once.
    static func withoutDuplicates(_ scan: FlatScan) -> FlatScan {
        var out = scan
        out.walls = mergedWalls(scan.walls)
        out.holes = mergedHoles(scan.holes)
        return out
    }

    /// Walls on the same floor (same number, bottoms less than `storyGap` apart) that run along the
    /// same line (within `sameWallGap`, within 10 degrees) and overlap by at least half of the
    /// shorter one become one wall covering both.
    static func mergedWalls(_ walls: [FlatScan.WallLine]) -> [FlatScan.WallLine] {
        var kept: [FlatScan.WallLine] = []
        for w in walls {
            if let k = kept.firstIndex(where: { sameWall($0, w) }) {
                kept[k] = joined(kept[k], w)
            } else {
                kept.append(w)
            }
        }
        return kept
    }

    static func sameWall(_ a: FlatScan.WallLine, _ b: FlatScan.WallLine) -> Bool {
        guard a.story == b.story, abs(a.bottom - b.bottom) < storyGap else { return false }
        let la = (a.end - a.start).length, lb = (b.end - b.start).length
        guard la.isFinite, lb.isFinite, la > 0.05, lb > 0.05 else { return false }
        let ua = (a.end - a.start).unit, ub = (b.end - b.start).unit
        guard abs(ua.dot(ub)) > cos(10 * Double.pi / 180) else { return false }
        let n = ua.left
        guard abs((b.start - a.start).dot(n)) < sameWallGap,
              abs((b.end - a.start).dot(n)) < sameWallGap else { return false }
        let t0 = (b.start - a.start).dot(ua), t1 = (b.end - a.start).dot(ua)
        let overlap = min(la, max(t0, t1)) - max(0, min(t0, t1))
        return overlap > 0.2 && overlap >= 0.5 * min(la, lb)
    }

    /// One wall along `a`'s line that covers both.
    private static func joined(_ a: FlatScan.WallLine, _ b: FlatScan.WallLine) -> FlatScan.WallLine {
        let la = (a.end - a.start).length
        let ua = (a.end - a.start).unit
        let t0 = (b.start - a.start).dot(ua), t1 = (b.end - a.start).dot(ua)
        let lo = min(0, t0, t1), hi = max(la, t0, t1)
        let top = max(a.bottom + a.height, b.bottom + b.height)
        let bottom = min(a.bottom, b.bottom)
        return FlatScan.WallLine(start: a.start + ua * lo, end: a.start + ua * hi,
                                 bottom: bottom, height: top - bottom, story: a.story)
    }

    /// Windows (and vents) of the same kind, or doorways of any kind (door, archway, hallway),
    /// on the same floor, in the same wall direction, with centres within `sameOpeningGap`: one
    /// opening, as wide as the wider one. A door wins over an archway (the cautious guess: a door
    /// in an outside wall counts as a way in for outside air).
    static func mergedHoles(_ holes: [FlatScan.Hole]) -> [FlatScan.Hole] {
        var kept: [FlatScan.Hole] = []
        for h in holes {
            if let k = kept.firstIndex(where: { sameHole($0, h) }) {
                var m = kept[k]
                m.width = max(m.width, h.width)
                m.bottom = min(m.bottom, h.bottom)
                if h.kind == .door { m.kind = .door }
                kept[k] = m
            } else {
                kept.append(h)
            }
        }
        return kept
    }

    static func sameHole(_ a: FlatScan.Hole, _ b: FlatScan.Hole) -> Bool {
        guard a.story == b.story, abs(a.bottom - b.bottom) < storyGap,
              family(a.kind) == family(b.kind) else { return false }
        guard a.center.isFinite, b.center.isFinite, (a.center - b.center).length < sameOpeningGap else { return false }
        return abs(a.along.unit.dot(b.along.unit)) > 0.85
    }

    private static func family(_ k: HouseModel.OpeningKind) -> Int {
        switch k {
        case .window: return 0
        case .vent: return 1
        case .door, .opening, .archway, .hallway: return 2
        }
    }

    // MARK: - 2. Floors

    /// The floor numbers that have walls or a floor outline, lowest first.
    static func stories(of scan: FlatScan) -> [Int] {
        var s = Set(scan.walls.map { $0.story })
        for i in scan.floors.indices { s.insert(scan.floorStory(i)) }
        return s.sorted()
    }

    /// The heights the floors stand at: wall bottoms grouped so that each group spans less than
    /// `storyGap`; a group needs at least 2 walls. Lowest first; each is the group's median.
    static func levels(_ bottoms: [Double]) -> [Double] {
        var groups: [[Double]] = []
        for b in bottoms.filter({ $0.isFinite }).sorted() {
            if let first = groups.last?.first, b - first < storyGap {
                groups[groups.count - 1].append(b)
            } else {
                groups.append([b])
            }
        }
        return groups.filter { $0.count >= 2 }.compactMap { median($0) }
    }

    /// If RoomPlan gave every wall the same floor number but the walls stand at two or more heights,
    /// number the floors by height instead (0 = lowest). Otherwise the scan is returned unchanged.
    static func withStoriesFromHeights(_ scan: FlatScan) -> FlatScan {
        guard Set(scan.walls.map { $0.story }).count <= 1 else { return scan }
        let lv = levels(scan.walls.filter { $0.height > fullWall }.map { $0.bottom })
        guard lv.count > 1 else { return scan }
        /// The highest level not above y (with 30 cm to spare); 0 if unknown.
        func story(at y: Double?) -> Int {
            guard let y = y, y.isFinite else { return 0 }
            return lv.lastIndex(where: { $0 <= y + 0.3 }) ?? 0
        }
        var out = scan
        for i in out.walls.indices { out.walls[i].story = story(at: out.walls[i].bottom) }
        for i in out.holes.indices { out.holes[i].story = story(at: out.holes[i].bottom) }
        out.floorStories = out.floors.indices.map { story(at: scan.floorHeight($0)) }
        for i in out.rooms.indices { out.rooms[i].story = story(at: out.rooms[i].height) }
        return out
    }

    /// Floor height (m) of each floor number: the lowest is 0; a higher one gets its measured
    /// height over the lowest when that is `storyStep` per storey, else 2.7 m per storey. Each floor
    /// is at least 2 m above the one below.
    static func floorHeights(of scan: FlatScan, stories: [Int]) -> [Int: Double] {
        guard let lowest = stories.first else { return [:] }
        func level(_ st: Int) -> Double? {
            let walls = scan.walls.filter { $0.story == st && $0.height > fullWall }.map { $0.bottom }
            if let m = median(walls.filter { $0.isFinite }) { return m }
            return median(scan.floors.indices.filter { scan.floorStory($0) == st }.compactMap { scan.floorHeight($0) })
        }
        let base = level(lowest)
        var out: [Int: Double] = [lowest: 0]
        var below = 0.0
        for st in stories.dropFirst() {
            let steps = Double(max(1, st - lowest))
            var z = steps * ScanConverter.storyHeight
            if let base = base, let l = level(st) {
                let perStorey = (l - base) / steps
                if storyStep.contains(perStorey) { z = l - base }
            }
            z = max(z, below + storyStep.lowerBound)
            out[st] = z
            below = z
        }
        return out
    }

    /// The floor number in `list` closest to `s` (an opening or room tag on a floor with no walls).
    private static func nearest(_ s: Int, in list: [Int]) -> Int {
        list.min { abs($0 - s) < abs($1 - s) } ?? s
    }

    // MARK: - 3. Converting

    /// The whole home from a merged scan (a CapturedStructure, or rooms joined by `combine`).
    /// One floor: exactly ScanConverter.convert. Several: each floor converted on its own, all
    /// turned by the same angle, then stacked with `floorHeights`.
    static func convert(_ scan: FlatScan, mode: ScanMode = .indoor) -> ScanConverter.Result {
        let scan = withoutDuplicates(withStoriesFromHeights(scan))   // floors first: never join walls of two floors
        let list = stories(of: scan)
        guard list.count > 1 else { return ScanConverter.convert(scan, mode: mode) }

        let angle = ScanConverter.mainWallAngle(scan.walls)
        let heights = floorHeights(of: scan, stories: list)
        var walls: [HouseModel.Wall] = []
        var openings: [HouseModel.Opening] = []
        var rooms: [HouseModel.Room] = []
        var droppedAny = false   // a floor that had bad items left out marks the whole home
        for st in list {
            var part = FlatScan()
            part.walls = scan.walls.filter { $0.story == st }
            part.holes = scan.holes.filter { nearest($0.story, in: list) == st }
            for i in scan.floors.indices where scan.floorStory(i) == st {
                part.floors.append(scan.floors[i])
                part.floorStories.append(st)
                part.floorHeights.append(scan.floorHeight(i) ?? .nan)
            }
            part.rooms = scan.rooms.filter { nearest($0.story, in: list) == st }.map { tag in
                var t = tag
                t.story = st
                return t
            }
            let r = ScanConverter.convert(part, mode: mode, fixedAngle: angle)
            let z = heights[st] ?? 0
            rooms += r.house.rooms.map { room in
                var copy = room
                copy.floorZ = z
                return copy
            }
            walls += r.house.walls
            openings += r.house.openings
            if r.house.droppedBadItems { droppedAny = true }
        }
        let house = HouseModel(walls: walls, openings: openings, rooms: renumbered(rooms), scanMode: mode,
                               droppedBadItems: droppedAny)
        return ScanConverter.checked(ScanConverter.Result(house: house, planRotation: angle), dropped: droppedAny)
    }

    /// When Apple's StructureBuilder could not join the rooms: the rooms as scanned, in the shared
    /// AR coordinates. If that plan has rooms on top of each other or far too much floor (the AR
    /// session lost its place between rooms), only the biggest room is kept: `keptRoom` is its
    /// index (nil = every room is in the plan). The scan screen tells the user either way.
    struct Fallback {
        var result: ScanConverter.Result
        var keptRoom: Int?
    }

    static func convertWithoutStructure(_ scans: [FlatScan], mode: ScanMode = .indoor) -> Fallback {
        let joined = convert(combine(scans), mode: mode)
        guard scans.count > 1 else { return Fallback(result: joined, keptRoom: nil) }
        let problem = GreenGates.brokenScanDetail(house: joined.house)
        guard problem == GreenGates.brokenDuplicateRooms || problem == GreenGates.brokenTooMuchFloor else {
            return Fallback(result: joined, keptRoom: nil)
        }
        let sizes = scans.map { floorArea($0) }
        let biggest = sizes.indices.max { sizes[$0] < sizes[$1] } ?? 0
        return Fallback(result: ScanConverter.convert(scans[biggest], mode: mode), keptRoom: biggest)
    }

    /// Floor area of a scan (m2): its floor outlines, or else the box around its walls.
    static func floorArea(_ scan: FlatScan) -> Double {
        var total = 0.0
        for poly in scan.floors where poly.count >= 3 {
            var s = 0.0
            for i in poly.indices {
                let a = poly[i], b = poly[(i + 1) % poly.count]
                s += a.x * b.y - b.x * a.y
            }
            if s.isFinite { total += abs(s) / 2 }
        }
        if total > 0 { return total }
        let pts = scan.walls.flatMap { [$0.start, $0.end] }.filter { $0.isFinite }
        guard let minX = pts.map({ $0.x }).min(), let maxX = pts.map({ $0.x }).max(),
              let minY = pts.map({ $0.y }).min(), let maxY = pts.map({ $0.y }).max() else { return 0 }
        return (maxX - minX) * (maxY - minY)
    }

    /// Room names numbered across the whole home, the same rule as ScanConverter (bedrooms always,
    /// other kinds when there is more than one): "Bedroom 1" downstairs and "Bedroom 2" upstairs.
    /// `rooms` must already be in reading order (lower floors first).
    static func renumbered(_ rooms: [HouseModel.Room]) -> [HouseModel.Room] {
        func base(_ name: String) -> String {
            let parts = name.split(separator: " ")
            if parts.count > 1, let last = parts.last, Int(last) != nil {
                return parts.dropLast().joined(separator: " ")
            }
            return name
        }
        var totals: [String: Int] = [:]
        for r in rooms { totals[base(r.name), default: 0] += 1 }
        var seen: [String: Int] = [:]
        return rooms.map { r in
            var copy = r
            let b = base(r.name)
            seen[b, default: 0] += 1
            let numbered = r.isBedroom || (totals[b] ?? 0) > 1
            copy.name = numbered ? "\(b) \(seen[b] ?? 1)" : b
            return copy
        }
    }

    // MARK: - The scan screen's caption

    /// "Room 2 · 5 walls · 1 window · 2 doors" (MonoCaption shows it in capitals).
    static func roomCaption(room: Int, walls: Int, windows: Int, doors: Int) -> String {
        func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
        return ["Room \(room)", count(walls, "wall", "walls"), count(windows, "window", "windows"),
                count(doors, "door", "doors")].joined(separator: " · ")
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        return s[s.count / 2]
    }
}
