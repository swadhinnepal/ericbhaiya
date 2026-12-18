import SwiftUI
import CoreGraphics

/// The "Where to put it instead" map on Results: the yard from above, coloured for tonight's
/// wind by predicted CO COMPARED ACROSS THIS YARD: green where a generator would put the least
/// CO into the house, red where it would put the most, yellow in between.
///
/// It is a comparison, not the Higher / Can't tell / Lower answer. The answer multiplies the
/// predicted ppm by large safety margins, so almost every square in a yard comes out "Higher"
/// and a map of the answer was solid red. The model's central estimate is meant for ranking
/// spots, so the map ranks the squares by it instead (see SpotHeat.scores).
///
/// The colours come from the prediction's zone grid (Prediction.zone): the model already tried
/// the generator at every grid square around the house, exhaust pointed away. Here the squares
/// are rebuilt into a grid and blended smoothly, so the map reads as one soft heat picture
/// instead of the faint dots the 3D scene used to show.
///
/// One rule is drawn in on purpose: nothing within 20 ft of the building is ever green, even
/// where it has the least CO in the yard. That is the CPSC minimum, and the model never calls
/// those spots "lower" either.
///
/// On top: the house's own top-down plan (rooms with their names, walls, doors and windows, the
/// garage dashed, in the flat plan's look from HousePlanView), the 20 ft line as a dashed
/// amber ring, the least-CO spot as a green ring marked LEAST CO, and the generator's current
/// spot as a small glowing white dot marked NOW.
/// Tap a spot in the yard to try the generator there (taps on the house or garage are ignored).
struct SpotMapView: View {
    let house: HouseModel
    let zone: [ZoneCell]
    let generator: GeneratorPlacement
    var onTap: ((CGPoint) -> Void)? = nil

    /// The middle yellow, between Theme.danger and Theme.lowCO. Also used by the legend.
    static let canTellYellow = Color(red: SpotHeat.yellow.r, green: SpotHeat.yellow.g, blue: SpotHeat.yellow.b)

    var body: some View {
        // A few thousand squares at most, so this is cheap enough to redo on every update.
        let grid = SpotHeat.makeGrid(zone, house: house)
        let world = SpotHeat.worldRect(grid: grid, house: house)
        let heat = grid.flatMap { SpotHeat.heatImage(grid: $0, house: house) }
        let best = SpotHeat.leastCOSpot(zone, house: house)
        GeometryReader { geo in
            let map = PlanMapper(world: world, size: geo.size)
            Canvas { ctx, _ in
                drawMap(in: &ctx, map: map, heat: heat, best: best)
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                handleTap(at: location, map: map, world: world)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Map of the yard, coloured by predicted CO compared across your yard: green has the least, red the most. Nothing within 20 feet is green. The least-CO spot is marked."))
        .accessibilityHint(Text("Tap a spot to try the generator there"))
        .accessibilityAddTraits(.allowsDirectInteraction)
    }

    /// A tap in the yard: turn it into plan metres and pass it on. The house and the garage
    /// (with 40 cm to spare) are not places for a generator, so taps there do nothing.
    private func handleTap(at location: CGPoint, map: PlanMapper, world: CGRect) {
        guard let onTap = onTap else { return }
        var p = map.toWorld(location)
        p.x = min(max(p.x, world.minX), world.maxX)
        p.y = min(max(p.y, world.minY), world.maxY)
        guard !SpotHeat.isInsideBuilding(p, house: house) else { return }
        onTap(p)
    }

    // MARK: drawing

    private func drawMap(in ctx: inout GraphicsContext, map: PlanMapper, heat: SpotHeat.HeatImage?,
                         best: CGPoint?) {
        func viewRect(_ r: CGRect) -> CGRect {
            CGRect(origin: map.toView(r.origin),
                   size: CGSize(width: map.len(Double(r.width)), height: map.len(Double(r.height))))
        }

        // 1. the heat picture, a small image stretched smoothly over the yard
        if let heat = heat {
            ctx.draw(Image(decorative: heat.image, scale: 1).interpolation(.high),
                     in: viewRect(heat.rect))
        }

        // 2. the 20 ft line: every point 20 ft from the building's outline box
        let floorM = SafetyRules.cpscFloorMeters
        let ringRect = viewRect(house.buildingBounds.insetBy(dx: -CGFloat(floorM), dy: -CGFloat(floorM)))
        let ring = Path(roundedRect: ringRect, cornerRadius: map.len(floorM))
        var amberGlow = ctx
        amberGlow.addFilter(.shadow(color: Theme.amber.opacity(0.6), radius: 3))
        amberGlow.stroke(ring, with: .color(Theme.amber.opacity(0.9)),
                         style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [4, 4]))
        ctx.draw(Text("20 FT")
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundColor(Theme.amber),
                 at: CGPoint(x: ringRect.midX, y: ringRect.minY - 3), anchor: .bottom)

        // 3. the building: the scanned house's own flat plan (rooms, walls, doors and windows)
        drawPlan(in: &ctx, map: map)

        // 4. the least-CO spot: a green ring with a soft glow, marked LEAST CO (under the NOW dot)
        if let best = best {
            let b = map.toView(best)
            let ringPath = Path(ellipseIn: CGRect(x: b.x - 8, y: b.y - 8, width: 16, height: 16))
            var greenGlow = ctx
            greenGlow.addFilter(.shadow(color: Theme.lowCO.opacity(0.8), radius: 5))
            greenGlow.stroke(ringPath, with: .color(Theme.lowCO), lineWidth: 1.6)
            ctx.draw(Text("LEAST CO")
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .foregroundColor(Theme.lowCO),
                     at: CGPoint(x: b.x, y: b.y + 11), anchor: .top)
        }

        // 5. the generator's current spot: a small glowing white dot, marked NOW
        let c = map.toView(generator.position)
        var dotGlow = ctx
        dotGlow.addFilter(.shadow(color: Color.white.opacity(0.9), radius: 6))
        dotGlow.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(.white))
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18)),
                   with: .color(Color.white.opacity(0.45)), lineWidth: 0.8)
        ctx.draw(Text("NOW")
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundColor(.white),
                 at: CGPoint(x: c.x, y: c.y - 11), anchor: .bottom)
    }

    /// The house's own top-down plan, in the flat plan's look (HousePlanView): a soft dark fill
    /// between the rooms so the heat never shows inside, the garage dashed, every room dark with a
    /// faint ICE wash and edge, the walls (outside ones brighter), the openings as bars along their
    /// walls (amber with a glow where they lead outside, grey inside), and the room names.
    private func drawPlan(in ctx: inout GraphicsContext, map: PlanMapper) {
        func isFinite(_ p: CGPoint) -> Bool { p.x.isFinite && p.y.isFinite }
        func isUsable(_ r: CGRect) -> Bool {
            r.origin.x.isFinite && r.origin.y.isFinite && r.width.isFinite && r.height.isFinite
                && r.width > 0 && r.height > 0
        }
        func viewRect(_ r: CGRect) -> CGRect {
            CGRect(origin: map.toView(r.origin),
                   size: CGSize(width: map.len(Double(r.width)), height: map.len(Double(r.height))))
        }

        let rooms = house.rooms.filter { isUsable($0.rect) }
        let garages = house.garageRects.filter { isUsable($0) }

        // a. between the rooms: a soft dark fill over the house's outline (no edge), so gaps
        //    between scanned rooms don't let the heat colours show inside the house
        var footprint = rooms.reduce(CGRect.null) { $0.union($1.rect) }
        let bounds = house.bounds
        if isUsable(bounds) { footprint = footprint.union(bounds) }
        if !footprint.isNull, isUsable(footprint) {
            ctx.fill(Path(viewRect(footprint)), with: .color(Theme.background.opacity(0.85)))
        }

        // b. the attached garage: dark, with a dashed ICE edge
        for g in garages {
            let shape = Path(roundedRect: viewRect(g), cornerRadius: 3)
            ctx.fill(shape, with: .color(Theme.background))
            ctx.stroke(shape, with: .color(Theme.ice.opacity(0.55)),
                       style: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
        }

        // c. the rooms: dark (no heat inside), a faint cool white floor and a thin edge
        for room in rooms {
            let shape = Path(roundedRect: viewRect(room.rect), cornerRadius: 2)
            ctx.fill(shape, with: .color(Theme.background))
            ctx.fill(shape, with: .color(Theme.ice.opacity(0.07)))
            ctx.stroke(shape, with: .color(Theme.ice.opacity(0.22)), lineWidth: 0.5)
        }

        // d. the walls: inside ones thin and faint, outside-facing ones brighter and thicker
        var insideWalls = Path()
        var outsideWalls = Path()
        for wall in house.walls where isFinite(wall.start) && isFinite(wall.end) {
            let a = map.toView(wall.start), b = map.toView(wall.end)
            if wall.facesOutside {
                outsideWalls.move(to: a); outsideWalls.addLine(to: b)
            } else {
                insideWalls.move(to: a); insideWalls.addLine(to: b)
            }
        }
        ctx.stroke(insideWalls, with: .color(Color.white.opacity(0.25)),
                   style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
        ctx.stroke(outsideWalls, with: .color(Theme.ice.opacity(0.75)),
                   style: StrokeStyle(lineWidth: 1.6, lineCap: .round))

        // e. the openings: a bar along the wall, as wide as the opening (as OpeningLabelView.barEnds)
        var insideBars = Path()
        var outsideBars = Path()
        for o in house.openings where isFinite(o.position) {
            let nx = o.outwardNormal.dx, ny = o.outwardNormal.dy
            let length = hypot(nx, ny)
            guard length > 0.0001, length.isFinite else { continue }
            let along = CGVector(dx: -ny / length, dy: nx / length)    // turned 90 degrees: along the wall
            let width = o.width.isFinite ? max(0.2, o.width) : 0.2
            let half = CGFloat(width / 2)
            let a = CGPoint(x: o.position.x + along.dx * half, y: o.position.y + along.dy * half)
            let b = CGPoint(x: o.position.x - along.dx * half, y: o.position.y - along.dy * half)
            if o.leadsOutside {
                outsideBars.move(to: map.toView(a)); outsideBars.addLine(to: map.toView(b))
            } else {
                insideBars.move(to: map.toView(a)); insideBars.addLine(to: map.toView(b))
            }
        }
        ctx.stroke(insideBars, with: .color(Theme.airGrey),
                   style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        var barGlow = ctx
        barGlow.addFilter(.shadow(color: Theme.amber.opacity(0.7), radius: 4))
        barGlow.stroke(outsideBars, with: .color(Theme.amber),
                       style: StrokeStyle(lineWidth: 3, lineCap: .round))

        // f. the labels: each room's name at its centre, and GARAGE, only where they fit
        for room in rooms {
            let r = viewRect(room.rect)
            let name = room.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let label = ctx.resolve(Text(name)
                                        .font(.system(size: 9, weight: .medium, design: .rounded))
                                        .foregroundColor(Theme.caption))
            let size = label.measure(in: CGSize(width: CGFloat.greatestFiniteMagnitude,
                                                height: CGFloat.greatestFiniteMagnitude))
            guard size.width + 6 <= r.width, size.height + 2 <= r.height else { continue }
            ctx.draw(label, at: CGPoint(x: r.midX, y: r.midY), anchor: .center)
        }
        for g in garages {
            let r = viewRect(g)
            let label = ctx.resolve(Text("GARAGE")
                                        .font(.system(size: 7, weight: .medium, design: .monospaced))
                                        .foregroundColor(Theme.caption))
            let size = label.measure(in: CGSize(width: CGFloat.greatestFiniteMagnitude,
                                                height: CGFloat.greatestFiniteMagnitude))
            guard size.width + 6 <= r.width, size.height + 2 <= r.height else { continue }
            ctx.draw(label, at: CGPoint(x: r.midX, y: r.midY), anchor: .center)
        }
    }
}

/// The plain maths behind SpotMapView: rebuild the zone grid, blend it, and paint it into a
/// small image. Nothing here touches the screen or AppState, so it runs anywhere (no actor).
enum SpotHeat {
    /// The most, middling and least predicted CO in this yard, as plain sRGB numbers.
    static let red: (r: Double, g: Double, b: Double) = (1.00, 0.32, 0.30)      // Theme.danger
    static let yellow: (r: Double, g: Double, b: Double) = (1.00, 0.85, 0.35)
    static let green: (r: Double, g: Double, b: Double) = (0.45, 0.95, 0.70)    // Theme.lowCO
    /// How strongly the colours show over the black background.
    static let alpha = 0.6
    /// About this many pixels on the image's long side. The view stretches it smoothly.
    static let longSide = 120

    /// The zone squares put back into a grid. `scores` is row by row, nil where there is no
    /// square (inside the house).
    struct HeatGrid {
        let minX: CGFloat
        let minY: CGFloat
        let step: CGFloat
        let cols: Int
        let rows: Int
        let scores: [Double?]

        func score(_ i: Int, _ j: Int) -> Double? {
            guard i >= 0, j >= 0, i < cols, j < rows else { return nil }
            return scores[j * cols + i]
        }

        /// The area the squares cover: their centres plus half a square on every side.
        var coverRect: CGRect {
            CGRect(x: minX - step / 2, y: minY - step / 2,
                   width: CGFloat(cols) * step, height: CGFloat(rows) * step)
        }
    }

    /// The finished heat picture and the plan rectangle (metres) it covers.
    struct HeatImage {
        let image: CGImage
        let rect: CGRect
    }

    /// The old score from the official answer: 0 = higher, 0.5 = can't tell, 1 = lower.
    /// Only used when the predictor gave no ppm numbers (see scores(for:house:)).
    static func score(for level: RiskLevel) -> Double {
        switch level {
        case .higher: return 0
        case .cantTell: return 0.5
        case .lower: return 1
        }
    }

    /// Each square's colour score, 0 (red, the most predicted CO in this yard) to 1 (green, the
    /// least). This is a comparison across the yard, not the Higher / Can't tell / Lower answer:
    /// the answer's safety margins (about x97 for a 1 kg/h generator) make nearly every square
    /// "Higher", which painted the whole map red. The model's central estimate is meant to rank
    /// spots, so the squares are ranked by it.
    ///
    /// With a finite worstPPM on every square (and at least 4 squares): work in log10 ppm, take
    /// the 10th and 90th percentiles of the squares at least 20 ft out (or of all squares if
    /// fewer than 4 are), and spread the scores between them. A square the answer calls "lower"
    /// is always 1. A flat yard (less than 0.02 log10 between the two) is all 0.5.
    /// Otherwise (no ppm numbers) it falls back to the answer's level scores.
    static func scores(for cells: [ZoneCell], house: HouseModel) -> [Double] {
        let levelScores = cells.map { score(for: $0.level) }
        guard cells.count >= 4 else { return levelScores }
        var logs: [Double] = []
        logs.reserveCapacity(cells.count)
        for c in cells {
            guard let ppm = c.worstPPM, ppm.isFinite else { return levelScores }
            logs.append(log10(max(ppm, 0.001)))
        }
        var pool: [Double] = []
        for (k, c) in cells.enumerated()
        where house.distanceToOutline(from: c.center) >= SafetyRules.cpscFloorMeters {
            pool.append(logs[k])
        }
        if pool.count < 4 { pool = logs }
        pool.sort()
        let lo = percentile(pool, 0.10)
        let hi = percentile(pool, 0.90)
        let span = hi - lo
        var out: [Double] = []
        out.reserveCapacity(cells.count)
        for (k, c) in cells.enumerated() {
            if c.level == .lower {
                out.append(1)
            } else if !(span >= 0.02) {
                out.append(0.5)                                   // a flat yard: nothing stands out
            } else {
                out.append(min(max(1 - (logs[k] - lo) / span, 0), 1))
            }
        }
        return out
    }

    /// The q-th percentile (0...1) of an already sorted, non-empty list, with straight-line
    /// interpolation between neighbours.
    static func percentile(_ sorted: [Double], _ q: Double) -> Double {
        guard let first = sorted.first, let last = sorted.last else { return 0 }
        guard sorted.count > 1 else { return first }
        let pos = min(max(q, 0), 1) * Double(sorted.count - 1)
        let k = Int(pos.rounded(.down))
        guard k + 1 < sorted.count else { return last }
        let t = pos - Double(k)
        return sorted[k] + (sorted[k + 1] - sorted[k]) * t
    }

    /// The square with the least predicted CO in the worst room, at least 20 ft (plus 30 cm)
    /// from the building outline. Ties go to the square nearer the house (an easier cord run).
    /// nil when no square qualifies or the predictor gave no ppm numbers.
    static func leastCOSpot(_ zone: [ZoneCell], house: HouseModel) -> CGPoint? {
        let minDistance = SafetyRules.cpscFloorMeters + 0.3
        var best: (point: CGPoint, ppm: Double, distance: Double)?
        for c in zone {
            guard let ppm = c.worstPPM, ppm.isFinite,
                  c.center.x.isFinite, c.center.y.isFinite else { continue }
            let d = house.distanceToOutline(from: c.center)
            guard d.isFinite, d >= minDistance else { continue }
            if let b = best {
                if ppm < b.ppm - 1e-9 || (abs(ppm - b.ppm) <= 1e-9 && d < b.distance) {
                    best = (point: c.center, ppm: ppm, distance: d)
                }
            } else {
                best = (point: c.center, ppm: ppm, distance: d)
            }
        }
        return best?.point
    }

    /// Rebuilds the regular grid from the cell centres: the corner is the smallest x and y, the
    /// square size is the smallest gap between two different x values (or y values if there is
    /// only one column), and each centre is rounded to its grid square. Each square's score comes
    /// from scores(for:house:), the CO compared across this yard, and is held at yellow or
    /// below for squares closer than 20 ft to the building.
    static func makeGrid(_ zone: [ZoneCell], house: HouseModel) -> HeatGrid? {
        let cells = zone.filter { $0.center.x.isFinite && $0.center.y.isFinite }
        guard let first = cells.first else { return nil }
        let cellScores = SpotHeat.scores(for: cells, house: house)
        var minX = first.center.x, maxX = first.center.x
        var minY = first.center.y, maxY = first.center.y
        for c in cells {
            minX = min(minX, c.center.x); maxX = max(maxX, c.center.x)
            minY = min(minY, c.center.y); maxY = max(maxY, c.center.y)
        }
        let step = smallestGap(cells.map(\.center.x)) ?? smallestGap(cells.map(\.center.y)) ?? 1.5
        guard step.isFinite, step > 0 else { return nil }
        let cols = Int(((maxX - minX) / step).rounded()) + 1
        let rows = Int(((maxY - minY) / step).rounded()) + 1
        // The predictors cap the grid at a few thousand squares; anything far bigger means the
        // centres were not on a grid at all, so draw no map rather than a wrong one.
        guard cols > 0, rows > 0, cols <= 2_000, rows <= 2_000, cols * rows <= 250_000 else { return nil }
        var gridScores = [Double?](repeating: nil, count: cols * rows)
        for (k, c) in cells.enumerated() {
            let i = Int(((c.center.x - minX) / step).rounded())
            let j = Int(((c.center.y - minY) / step).rounded())
            guard i >= 0, j >= 0, i < cols, j < rows else { continue }
            var s = k < cellScores.count ? cellScores[k] : score(for: c.level)
            if s > 0.5, house.distanceToOutline(from: c.center) < SafetyRules.cpscFloorMeters { s = 0.5 }
            // Two centres on one square (should not happen): keep the lower score.
            if let old = gridScores[j * cols + i] { gridScores[j * cols + i] = min(old, s) } else { gridScores[j * cols + i] = s }
        }
        return HeatGrid(minX: minX, minY: minY, step: step, cols: cols, rows: rows, scores: gridScores)
    }

    /// The smallest gap between two different values, ignoring floating-point crumbs.
    static func smallestGap(_ values: [CGFloat]) -> CGFloat? {
        let sorted = values.sorted()
        var best: CGFloat?
        for k in sorted.indices.dropFirst() {
            let gap = sorted[k] - sorted[k - 1]
            if gap > 0.001, gap < (best ?? .infinity) { best = gap }
        }
        return best
    }

    /// The plan area the map shows: the squares plus half a square, and the whole building.
    static func worldRect(grid: HeatGrid?, house: HouseModel) -> CGRect {
        guard let grid = grid else { return house.buildingBounds.insetBy(dx: -12, dy: -12) }
        return grid.coverRect.union(house.buildingBounds)
    }

    /// Inside the house or the attached garage, with 40 cm to spare (same as the plan's rule).
    static func isInsideBuilding(_ p: CGPoint, house: HouseModel) -> Bool {
        if house.bounds.insetBy(dx: -0.4, dy: -0.4).contains(p) { return true }
        return house.garageRects.contains { $0.insetBy(dx: -0.4, dy: -0.4).contains(p) }
    }

    /// The blended score at a plan point: the four nearest square centres, weighted by how close
    /// they are (bilinear), counting only the squares that exist. Also returns how much of the
    /// weight was there, so pixels next to the house can fade out instead of ending hard.
    static func blend(_ grid: HeatGrid, at p: CGPoint) -> (score: Double, weight: Double)? {
        let fx = Double((p.x - grid.minX) / grid.step)
        let fy = Double((p.y - grid.minY) / grid.step)
        let x0 = fx.rounded(.down), y0 = fy.rounded(.down)
        guard x0.isFinite, y0.isFinite, abs(x0) < 1e6, abs(y0) < 1e6 else { return nil }
        let i0 = Int(x0), j0 = Int(y0)
        let tx = fx - x0, ty = fy - y0
        let corners: [(Int, Int, Double)] = [
            (i0, j0, (1 - tx) * (1 - ty)),
            (i0 + 1, j0, tx * (1 - ty)),
            (i0, j0 + 1, (1 - tx) * ty),
            (i0 + 1, j0 + 1, tx * ty),
        ]
        var sum = 0.0, weight = 0.0
        for (i, j, w) in corners {
            guard w > 0, let s = grid.score(i, j) else { continue }
            sum += s * w
            weight += w
        }
        guard weight > 1e-6 else { return nil }
        return (score: sum / weight, weight: weight)
    }

    /// Red at 0 (the most CO in this yard), yellow at 0.5, green at 1 (the least).
    static func colour(for score: Double) -> (r: Double, g: Double, b: Double) {
        let s = min(max(score, 0), 1)
        func mix(_ a: (r: Double, g: Double, b: Double), _ b: (r: Double, g: Double, b: Double),
                 _ t: Double) -> (r: Double, g: Double, b: Double) {
            (r: a.r + (b.r - a.r) * t, g: a.g + (b.g - a.g) * t, b: a.b + (b.b - a.b) * t)
        }
        return s <= 0.5 ? mix(red, yellow, s / 0.5) : mix(yellow, green, (s - 0.5) / 0.5)
    }

    /// Paints the blended grid into a small image (about 120 px on its long side) that covers
    /// the squares' area. Pixels with no square nearby (inside the house) stay clear.
    ///
    /// SAFETY: any pixel closer than 20 ft to the building outline (the same distance the spot
    /// rule uses) is held at yellow or below, never green. The limit is pushed out by one pixel so
    /// the smooth stretching on screen cannot blend a green pixel back inside the line.
    static func heatImage(grid: HeatGrid, house: HouseModel) -> HeatImage? {
        let rect = grid.coverRect
        guard rect.width > 0, rect.height > 0, rect.width.isFinite, rect.height.isFinite else { return nil }
        let aspect = Double(rect.height / rect.width)
        let width: Int, height: Int
        if aspect <= 1 {
            width = longSide
            height = max(1, min(longSide, Int((Double(longSide) * aspect).rounded())))
        } else {
            height = longSide
            width = max(1, min(longSide, Int((Double(longSide) / aspect).rounded())))
        }
        let px = rect.width / CGFloat(width), py = rect.height / CGFloat(height)
        let floorM = SafetyRules.cpscFloorMeters + Double(hypot(px, py))

        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for row in 0..<height {
            let y = rect.minY + (CGFloat(row) + 0.5) * py
            for col in 0..<width {
                let p = CGPoint(x: rect.minX + (CGFloat(col) + 0.5) * px, y: y)
                guard let b = blend(grid, at: p) else { continue }
                var s = min(max(b.score, 0), 1)
                if s > 0.5, house.distanceToOutline(from: p) < floorM { s = 0.5 }   // never green inside 20 ft
                let c = colour(for: s)
                let a = alpha * min(1, b.weight / 0.25)       // soft edge next to the house
                let k = (row * width + col) * 4
                rgba[k] = UInt8((c.r * a * 255).rounded())       // premultiplied
                rgba[k + 1] = UInt8((c.g * a * 255).rounded())
                rgba[k + 2] = UInt8((c.b * a * 255).rounded())
                rgba[k + 3] = UInt8((a * 255).rounded())
            }
        }
        guard let image = makeImage(width: width, height: height, rgba: rgba) else { return nil }
        return HeatImage(image: image, rect: rect)
    }

    /// An sRGB image from premultiplied RGBA bytes, 8 bits each, row 0 at the top.
    static func makeImage(width: Int, height: Int, rgba: [UInt8]) -> CGImage? {
        guard width > 0, height > 0, rgba.count == width * height * 4,
              let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
