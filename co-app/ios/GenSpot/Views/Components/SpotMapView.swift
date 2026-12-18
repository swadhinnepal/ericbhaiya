import SwiftUI
import CoreGraphics

/// The "Where to put it instead" map on Results: the user's own yard from above, coloured for
/// the forecast wind by the SAME THREE LEVELS AS THE RESULT: red "High risk" (a room's predicted CO
/// at or over 9 ppm, Heme's cautious line, or the generator closer than 3 ft), yellow "Warning"
/// (everything in between), green "Lower risk" (the validated cautious rule, only 20 ft or more
/// out). Every Warning square is the same flat yellow: the ppm estimate is hidden on Warning
/// because it could be far too low, so it does not shade the map (see SpotHeat.score(for:)).
///
/// The map shows only the yard: the building's outline box (HouseModel.buildingBounds) grown by
/// the user's YardExtent on each side (5 to 60 ft, 30 ft to start). Most yards are small, so the
/// user drags the four edges (small pill handles at the middle of each edge) to match theirs.
/// Outside the yard stays the plain background. Feet rulers run along the left side and the
/// bottom: ticks every 5 ft out from each wall, labelled every 10 ft with the distance from that
/// wall, the yard's ends always labelled, and the house's own size written between its walls.
///
/// The colours come from the prediction's zone grid (Prediction.zone): the model already tried
/// the generator at every grid square around the house (out to 60 ft), exhaust pointed away, and
/// gave each square the same level rule as the result. With forecast weather each square is its
/// worst over every forecast hour (Prediction.zoneHours), so a green square, and so the SUGGESTED
/// SPOT, stays Lower risk in every hour and "Try the suggested spot" gets the same answer there.
/// Here the squares are rebuilt into a grid and blended smoothly into one soft heat picture,
/// clipped to the yard.
///
/// One rule is drawn in on purpose: nothing within 20 ft of the building is ever green. That is
/// the CPSC minimum, and the model never calls those spots "lower risk" either.
///
/// On top: the house's own top-down plan (rooms with their names, walls, doors and windows, the
/// garage dashed, in the flat plan's look from HousePlanView), the 20 ft line as a dashed amber
/// ring (only the part inside the yard), the SUGGESTED SPOT in this yard (SpotHeat.bestSpot) as a ring
/// in its level's colour with a dashed dimension line from the house labelled in feet, and the
/// generator's current spot as a small glowing white dot marked NOW (when it is in the yard).
/// Tap a spot in the yard to try the generator there: the tap snaps to the centre of the nearest
/// predicted zone square in the yard, so the answer matches a real square's colour, not the
/// blended paint between squares (taps outside the yard, or on the house or garage, are ignored). Nothing here ever calls a spot "safe".
struct SpotMapView: View {
    let house: HouseModel
    let zone: [ZoneCell]
    let generator: GeneratorPlacement
    let yard: YardExtent
    var onTap: ((CGPoint) -> Void)? = nil
    /// Called live while an edge is dragged (and by the VoiceOver adjust action), with the new
    /// extent: whole feet, already clamped to 5...60 ft. nil = the edges can't be moved (no handles).
    var onYardChange: ((YardExtent) -> Void)? = nil

    /// The Warning yellow, between Theme.danger and Theme.lowCO. Also used by the legend.
    static let canTellYellow = Color(red: SpotHeat.yellow.r, green: SpotHeat.yellow.g, blue: SpotHeat.yellow.b)

    /// Room left around the plot for the rulers (points).
    static let leftGutter: CGFloat = 34
    static let bottomGutter: CGFloat = 28
    static let edgePad: CGFloat = 8
    /// When the edges can be dragged, the map also shows this much plain space past each yard
    /// edge (never past 60 ft), so there is room to drag an edge outward. 10 ft.
    static let growRoomMeters = 10 * SpotHeat.metresPerFoot

    /// One of the yard's four edges, on the flat plan (y down, so "top" is the plan's top).
    enum Edge: CaseIterable, Hashable {
        case top, bottom, left, right
        var name: String {
            switch self {
            case .top: return "top"
            case .bottom: return "bottom"
            case .left: return "left"
            case .right: return "right"
            }
        }
        /// True for the top and bottom edges, which run across the screen.
        var runsAcross: Bool { self == .top || self == .bottom }
    }

    /// One edge drag, frozen at its start: which edge, the map layout (scale and offset) when
    /// the finger went down, the yard then, and the last extent sent to onYardChange.
    private struct EdgeDrag {
        let edge: Edge
        let frame: SpotMapFrame
        let startYard: YardExtent
        var last: YardExtent
    }

    /// The drag in progress. A @GestureState, so it goes back to nil by itself when the drag ends
    /// OR is cancelled (a scroll taking over, a phone call), and the map then refits the yard.
    @GestureState private var drag: EdgeDrag? = nil

    /// The heat picture only depends on the zone and the house, not on the yard, so it is kept
    /// between updates: dragging an edge redraws 60 times a second without repainting it.
    @State private var heatCache = HeatCache()

    var body: some View {
        let building = SpotHeat.buildingBox(house)
        let shown = yard.clamped()
        let heat = heatCache.image(for: zone, house: house)
        let green = SpotHeat.greenSpots(zone, house: house, yard: shown)
        let best = SpotHeat.pickBest(green)
        GeometryReader { geo in
            // While an edge is being dragged the layout stays as it was when the finger went down,
            // so the handle stays under the finger. When the drag ends the map refits the new yard.
            let frame = drag?.frame
                ?? Self.fittedFrame(size: geo.size, building: building, yard: shown,
                                    roomToGrow: onYardChange != nil)
            let yardRect = shown.rect(around: building)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    drawMap(in: &ctx, frame: frame, yard: shown, building: building, heat: heat, best: best)
                }
                .contentShape(Rectangle())
                .onTapGesture { location in
                    handleTap(at: location, frame: frame, yardRect: yardRect)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(summary(yard: shown, best: best, green: green)))
                .accessibilityHint(Text("Tap a spot in the yard to try the generator there"))
                .accessibilityAddTraits(.allowsDirectInteraction)

                if let onYardChange = onYardChange {
                    ForEach(Edge.allCases, id: \.self) { edge in
                        edgeHandle(edge, frame: frame, yard: shown, building: building, onChange: onYardChange)
                    }
                }
            }
        }
        .clipped()
        .accessibilityElement(children: .contain)
    }

    /// The layout for a yard: a plot area that leaves the rulers' gutters free (left and bottom),
    /// with the yard (plus room to drag its edges out, when they can be dragged) fitted into it
    /// at one uniform scale, centred.
    static func fittedFrame(size: CGSize, building: CGRect, yard: YardExtent, roomToGrow: Bool) -> SpotMapFrame {
        var fit = yard
        if roomToGrow {
            for edge in Edge.allCases {
                let now = yard.metres(on: edge)
                fit = fit.with(edge, metres: max(now, min(now + growRoomMeters, YardExtent.maxMeters)))
            }
        }
        let plot = CGRect(x: leftGutter, y: edgePad,
                          width: max(1, size.width - leftGutter - edgePad),
                          height: max(1, size.height - edgePad - bottomGutter))
        return SpotMapFrame(world: fit.rect(around: building), plot: plot)
    }

    /// A tap in the yard: turn it into plan metres, snap it to the centre of the nearest predicted
    /// zone square in the yard (SpotHeat.nearestSquare), and pass that on. The heat picture blends
    /// colours between squares, so without the snap a tap could land where no prediction was made
    /// and come back a different level from the colour under the finger. Taps outside the yard (a
    /// few points of slack at its edge) do nothing; the rest are held inside the yard. The house
    /// and the garage (with 40 cm to spare) are not places for a generator, so taps there do nothing.
    private func handleTap(at location: CGPoint, frame: SpotMapFrame, yardRect: CGRect) {
        guard let onTap = onTap else { return }
        let p = frame.toWorld(location)
        let slack = 4 / max(frame.scale, 0.0001)
        guard p.x.isFinite, p.y.isFinite,
              yardRect.insetBy(dx: -slack, dy: -slack).contains(p) else { return }
        let q = CGPoint(x: min(max(p.x, yardRect.minX), yardRect.maxX),
                        y: min(max(p.y, yardRect.minY), yardRect.maxY))
        guard !SpotHeat.isInsideBuilding(q, house: house) else { return }
        guard !SharedWalls.isBlocked(q, house: house) else { return }   // the neighbor's side
        onTap(SpotHeat.nearestSquare(to: q, zone: zone, yardRect: yardRect, house: house) ?? q)
    }

    /// What VoiceOver reads for the map: the yard's size, the levels, and the suggested spot.
    private func summary(yard: YardExtent, best: SpotHeat.BestSpot?, green: [SpotHeat.BestSpot]) -> String {
        func feet(_ m: Double) -> Int { m.isFinite ? Int((m / SpotHeat.metresPerFoot).rounded()) : 0 }
        var s = "Map of your yard: \(feet(yard.top)) feet past the house at the top, "
            + "\(feet(yard.bottom)) at the bottom, \(feet(yard.left)) on the left and \(feet(yard.right)) on the right. "
            + "Coloured by the same three levels as your result: red is high risk, yellow is warning, "
            + "green is lower risk. Nothing within 20 feet is green."
        if house.hasSharedWall { s += " Your neighbor's side of a shared wall is left blank." }
        if let best = best {
            s += " Suggested spot in this yard: about \(feet(best.distanceToOutline)) feet from the house."
            // Why it was picked (only what the ordering used) and how to get there from NOW.
            if let why = SpotHeat.bestSpotReason(best, green: green) { s += " " + why.spoken }
            if let edge = BestSpotExplain.edgeLine(best: SpotHeat.explainSpot(best)) { s += " " + edge.spoken }
            if let move = BestSpotExplain.move(from: generator.position, to: best.point, house: house) { s += " " + move.spoken }
            s += " " + SafetyRules.openingsAssumptionLine(openCount: house.outsideOpenings.filter { $0.isOpen }.count)
        } else {
            if let why = GreenGates.houseBlock(house: house) {
                s += " " + SafetyRules.noGreenText(houseBlock: why)
            } else {
                s += " No lower-risk spot found in this yard."
            }
        }
        return s
    }

    // MARK: edge handles

    /// A small ICE pill at the middle of one yard edge, with a bigger invisible hit area (48 x 44
    /// pt, so at least 44 x 44 to touch). Dragging it moves that edge, in whole feet, live; VoiceOver can step it by 5 ft.
    private func edgeHandle(_ edge: Edge, frame: SpotMapFrame, yard: YardExtent, building: CGRect,
                            onChange: @escaping (YardExtent) -> Void) -> some View {
        let yardV = frame.viewRect(yard.rect(around: building))
        let point: CGPoint
        switch edge {
        case .top: point = CGPoint(x: yardV.midX, y: yardV.minY)
        case .bottom: point = CGPoint(x: yardV.midX, y: yardV.maxY)
        case .left: point = CGPoint(x: yardV.minX, y: yardV.midY)
        case .right: point = CGPoint(x: yardV.maxX, y: yardV.midY)
        }
        let across = edge.runsAcross
        let edgeMetres = yard.metres(on: edge)
        // no Int() trap on a yard value that isn't a real number (the drag clamps it; this is a backstop)
        let feet = edgeMetres.isFinite ? Int((min(max(edgeMetres, 0), 10_000) / SpotHeat.metresPerFoot).rounded()) : 0
        return Capsule()
            .fill(Theme.ice.opacity(0.85))
            .frame(width: across ? 18 : 5, height: across ? 5 : 18)
            .shadow(color: Theme.ice.opacity(0.45), radius: 3)
            .frame(width: across ? 48 : 44, height: across ? 44 : 48)
            .contentShape(Rectangle())
            .highPriorityGesture(
                // Global coordinates: the handle itself moves while it is dragged, so its own
                // (local) coordinates would drift under the finger.
                DragGesture(minimumDistance: 2, coordinateSpace: CoordinateSpace.global)
                    .updating($drag) { value, state, _ in
                        var current = state ?? EdgeDrag(edge: edge, frame: frame, startYard: yard, last: yard)
                        if current.edge != edge {
                            current = EdgeDrag(edge: edge, frame: frame, startYard: yard, last: yard)
                        }
                        let next = Self.draggedYard(current, building: building, translation: value.translation)
                        if next != current.last {
                            current.last = next
                            onChange(next)
                        }
                        state = current
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(Text("Yard edge, \(edge.name)"))
            .accessibilityValue(Text("\(feet) feet"))
            .accessibilityHint(Text("Swipe up or down to move it 5 feet"))
            .accessibilityAdjustableAction { direction in
                let step = 5 * SpotHeat.metresPerFoot
                let now = yard.metres(on: edge)
                let wanted: Double
                switch direction {
                case .increment: wanted = now + step
                case .decrement: wanted = now - step
                default: return
                }
                let next = yard.with(edge, metres: SpotHeat.wholeFeet(wanted)).clamped()
                if next != yard { onChange(next) }
            }
            .position(point)
    }

    /// The yard after dragging one edge by `translation` points, measured with the layout frozen
    /// at the drag's start: points become plan metres at that scale, the edge snaps to whole feet,
    /// it can't go past the frozen map's own edge (the room left to grow), and 5...60 ft holds.
    private static func draggedYard(_ d: EdgeDrag, building: CGRect, translation: CGSize) -> YardExtent {
        let s = Double(max(d.frame.scale, 0.0001))
        let dx = Double(translation.width) / s
        let dy = Double(translation.height) / s
        let start = d.startYard
        let world = d.frame.world
        let wanted: Double
        let limit: Double      // how far this edge can go and still be on the frozen map
        switch d.edge {
        case .top:
            wanted = start.top - dy
            limit = Double(building.minY - world.minY)
        case .bottom:
            wanted = start.bottom + dy
            limit = Double(world.maxY - building.maxY)
        case .left:
            wanted = start.left - dx
            limit = Double(building.minX - world.minX)
        case .right:
            wanted = start.right + dx
            limit = Double(world.maxX - building.maxX)
        }
        guard wanted.isFinite else { return start }
        var m = SpotHeat.wholeFeet(wanted)
        if limit.isFinite { m = min(m, max(limit, start.metres(on: d.edge))) }
        return start.with(d.edge, metres: m).clamped()
    }

    // MARK: drawing

    private func drawMap(in ctx: inout GraphicsContext, frame: SpotMapFrame, yard: YardExtent,
                         building: CGRect, heat: SpotHeat.HeatImage?, best: SpotHeat.BestSpot?) {
        let yardRect = yard.rect(around: building)
        let yardV = frame.viewRect(yardRect)
        let caption8 = Font.system(size: 8, weight: .medium, design: .monospaced)
        let unbounded = CGSize(width: 400, height: 100)

        // Everything that belongs to the yard is clipped to it; outside stays the plain background.
        var inYard = ctx
        inYard.clip(to: Path(yardV))

        // 1. the heat picture, a small image stretched smoothly over the zone grid, shown in the yard
        if let heat = heat {
            inYard.draw(Image(decorative: heat.image, scale: 1).interpolation(.high),
                        in: frame.viewRect(heat.rect))
        }

        // 2. the 20 ft line: every point 20 ft from the house outline box distanceToOutline measures
        //    to (SpotHeat.twentyFootBox; the yard's part of it), the same line as 3D and AR
        let floorM = SafetyRules.cpscFloorMeters
        let outlineBox = SpotHeat.twentyFootBox(house)
        let ringWorld = outlineBox.insetBy(dx: -CGFloat(floorM), dy: -CGFloat(floorM))
        let ringRect = frame.viewRect(ringWorld)
        let ring = Path(roundedRect: ringRect, cornerRadius: frame.len(floorM))
        var amberGlow = inYard
        amberGlow.addFilter(.shadow(color: Theme.amber.opacity(0.6), radius: 3))
        amberGlow.stroke(ring, with: .color(Theme.amber.opacity(0.9)),
                         style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [4, 4]))
        //    its "20 FT MINIMUM" label: above the ring, else below, right or left; only where it sits wholly
        //    inside the yard (a yard under 20 ft on every side shows no label)
        let ringLabel = ctx.resolve(Text("20 FT MINIMUM").font(caption8).foregroundColor(Theme.amber))
        let ringSize = ringLabel.measure(in: unbounded)
        let ringSpots: [(CGPoint, UnitPoint)] = [
            (CGPoint(x: ringRect.midX, y: ringRect.minY - 3), .bottom),
            (CGPoint(x: ringRect.midX, y: ringRect.maxY + 3), .top),
            (CGPoint(x: ringRect.maxX + 3, y: ringRect.midY), .leading),
            (CGPoint(x: ringRect.minX - 3, y: ringRect.midY), .trailing),
        ]
        for (at, anchor) in ringSpots {
            let box = CGRect(x: at.x - anchor.x * ringSize.width, y: at.y - anchor.y * ringSize.height,
                             width: ringSize.width, height: ringSize.height)
            if yardV.insetBy(dx: 2, dy: 2).contains(box) {
                inYard.draw(ringLabel, at: at, anchor: anchor)
                break
            }
        }

        // 3. the yard's edge: a thin ICE line
        ctx.stroke(Path(yardV), with: .color(Theme.ice.opacity(0.45)), lineWidth: 0.8)

        // 4. the building: the scanned house's own flat plan (rooms, walls, doors and windows)
        drawPlan(in: &ctx, map: frame)

        // 5. the best spot in this yard: a dashed dimension line from the house, labelled in feet,
        //    and a ring in its level's colour with a soft glow, marked SUGGESTED SPOT (under the NOW dot)
        if let best = best {
            let colour = Theme.color(for: best.level)
            let b = frame.toView(best.point)
            // from the nearest point of the same outline box its distance is measured to
            let near = CGPoint(x: min(max(best.point.x, outlineBox.minX), outlineBox.maxX),
                               y: min(max(best.point.y, outlineBox.minY), outlineBox.maxY))
            let a = frame.toView(near)
            var dim = Path()
            dim.move(to: a)
            dim.addLine(to: b)
            ctx.stroke(dim, with: .color(Theme.ice.opacity(0.6)),
                       style: StrokeStyle(lineWidth: 0.8, lineCap: .round, dash: [3, 3]))

            let feet = best.distanceToOutline.isFinite
                ? Int((best.distanceToOutline / SpotHeat.metresPerFoot).rounded()) : 0
            let length = hypot(b.x - a.x, b.y - a.y)
            // "N FT FROM HOUSE" (the caption wording used everywhere), on a dark backing at the
            // line's middle, or beside the pin if the line is too short. Where that longer text
            // would run out of the yard (a small yard, a spot near its right edge), the line keeps
            // the old short "N FT": the drawn dimension line already says what it measures.
            var placed: (label: GraphicsContext.ResolvedText, centre: CGPoint, backing: CGRect)?
            for text in ["\(feet) FT FROM HOUSE", "\(feet) FT"] {
                let label = ctx.resolve(Text(text).font(caption8).foregroundColor(Theme.ice))
                let size = label.measure(in: unbounded)
                let centre: CGPoint = length >= size.width + 28
                    ? CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                    : CGPoint(x: b.x + 12 + size.width / 2 + 3, y: b.y)
                let backing = CGRect(x: centre.x - size.width / 2 - 3, y: centre.y - size.height / 2 - 1.5,
                                     width: size.width + 6, height: size.height + 3)
                placed = (label, centre, backing)
                if yardV.insetBy(dx: 2, dy: 2).contains(backing) { break }
            }
            if let placed = placed {
                ctx.fill(Path(roundedRect: placed.backing, cornerRadius: 3),
                         with: .color(Theme.background.opacity(0.85)))
                ctx.draw(placed.label, at: placed.centre, anchor: .center)
            }

            let pin = Path(ellipseIn: CGRect(x: b.x - 8, y: b.y - 8, width: 16, height: 16))
            var pinGlow = ctx
            pinGlow.addFilter(.shadow(color: colour.opacity(0.8), radius: 5))
            pinGlow.stroke(pin, with: .color(colour), lineWidth: 1.6)
            ctx.draw(Text("SUGGESTED SPOT").font(caption8).foregroundColor(colour),
                     at: CGPoint(x: b.x, y: b.y + 11), anchor: .top)
        }

        // 6. the generator's current spot, if it is in the yard: a small glowing white dot, marked NOW
        let g = generator.position
        if g.x.isFinite, g.y.isFinite, yardRect.contains(g) {
            let c = frame.toView(g)
            var dotGlow = ctx
            dotGlow.addFilter(.shadow(color: Color.white.opacity(0.9), radius: 6))
            dotGlow.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(.white))
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18)),
                       with: .color(Color.white.opacity(0.45)), lineWidth: 0.8)
            ctx.draw(Text("NOW").font(caption8).foregroundColor(.white),
                     at: CGPoint(x: c.x, y: c.y - 11), anchor: .bottom)
        }

        // 7. the feet rulers, left and bottom
        drawRulers(in: &ctx, frame: frame, yard: yard, building: building)
    }

    /// The feet rulers: along the bottom (the yard's width) and the left side (its height), each
    /// a thin baseline with a major tick at both house walls and every 10 ft out from each wall,
    /// a minor tick every 5 ft, labels with the distance from that wall in feet (the yard's ends
    /// always, the rest where they don't crowd a neighbour), the house's size between its walls
    /// in ICE, and one "FT" unit in the corner where the two rulers meet.
    private func drawRulers(in ctx: inout GraphicsContext, frame: SpotMapFrame, yard: YardExtent,
                            building: CGRect) {
        let ft = SpotHeat.metresPerFoot
        let yardV = frame.viewRect(yard.rect(around: building))
        let houseV = frame.viewRect(building)
        let font = Font.system(size: 8, weight: .regular, design: .monospaced)
        let ink = GraphicsContext.Shading.color(Theme.caption)
        let lineStyle = StrokeStyle(lineWidth: 0.6, lineCap: .round)
        let unbounded = CGSize(width: 400, height: 100)
        let textCtx = ctx
        func resolved(_ s: String, _ colour: Color) -> GraphicsContext.ResolvedText {
            textCtx.resolve(Text(s).font(font).foregroundColor(colour))
        }
        /// Spans already used by labels on one ruler, so new ones don't sit on them.
        func isFree(_ lo: CGFloat, _ hi: CGFloat, _ taken: [(CGFloat, CGFloat)]) -> Bool {
            !taken.contains { lo < $0.1 && $0.0 < hi }
        }

        // a. bottom ruler, under the yard
        let by = yardV.maxY + 6
        let xTicks = SpotHeat.rulerTicks(wallLow: Double(building.minX), wallHigh: Double(building.maxX),
                                         outLow: yard.left, outHigh: yard.right)
        var bottom = Path()
        bottom.move(to: CGPoint(x: yardV.minX, y: by))
        bottom.addLine(to: CGPoint(x: yardV.maxX, y: by))
        for t in xTicks {
            let x = frame.viewX(t.position)
            bottom.move(to: CGPoint(x: x, y: by))
            bottom.addLine(to: CGPoint(x: x, y: by + (t.major ? 4 : 2.5)))
        }
        ctx.stroke(bottom, with: ink, style: lineStyle)

        var takenX: [(CGFloat, CGFloat)] = []
        let houseWide = resolved("\(Int((Double(building.width) / ft).rounded())) FT", Theme.ice)
        let wideSize = houseWide.measure(in: unbounded)
        ctx.draw(houseWide, at: CGPoint(x: houseV.midX, y: by + 6), anchor: .top)
        takenX.append((houseV.midX - wideSize.width / 2 - 2, houseV.midX + wideSize.width / 2 + 2))
        for t in xTicks.sorted(by: { $0.priority < $1.priority }) {
            guard let text = t.label else { continue }
            let label = resolved(text, Theme.caption)
            let w = label.measure(in: unbounded).width
            let x = frame.viewX(t.position)
            let lo = x - w / 2 - 2, hi = x + w / 2 + 2
            guard t.isYardEnd || isFree(lo, hi, takenX) else { continue }
            takenX.append((lo, hi))
            ctx.draw(label, at: CGPoint(x: x, y: by + 6), anchor: .top)
        }
        // the unit, in the corner left of the bottom ruler (it reads for both rulers)
        ctx.draw(resolved("FT", Theme.caption), at: CGPoint(x: yardV.minX - 9, y: by + 6), anchor: .topTrailing)

        // b. left ruler, beside the yard
        let bx = yardV.minX - 6
        let yTicks = SpotHeat.rulerTicks(wallLow: Double(building.minY), wallHigh: Double(building.maxY),
                                         outLow: yard.top, outHigh: yard.bottom)
        var left = Path()
        left.move(to: CGPoint(x: bx, y: yardV.minY))
        left.addLine(to: CGPoint(x: bx, y: yardV.maxY))
        for t in yTicks {
            let y = frame.viewY(t.position)
            left.move(to: CGPoint(x: bx, y: y))
            left.addLine(to: CGPoint(x: bx - (t.major ? 4 : 2.5), y: y))
        }
        ctx.stroke(left, with: ink, style: lineStyle)

        var takenY: [(CGFloat, CGFloat)] = []
        let houseDeep = resolved("\(Int((Double(building.height) / ft).rounded())) FT", Theme.ice)
        let deepSize = houseDeep.measure(in: unbounded)
        var turned = ctx                                   // the house's depth reads bottom to top
        turned.translateBy(x: bx - 5 - deepSize.height / 2, y: houseV.midY)
        turned.rotate(by: .degrees(-90))
        turned.draw(houseDeep, at: .zero, anchor: .center)
        takenY.append((houseV.midY - deepSize.width / 2 - 2, houseV.midY + deepSize.width / 2 + 2))
        for t in yTicks.sorted(by: { $0.priority < $1.priority }) {
            guard let text = t.label else { continue }
            let label = resolved(text, Theme.caption)
            let h = label.measure(in: unbounded).height
            let y = frame.viewY(t.position)
            let lo = y - h / 2 - 1, hi = y + h / 2 + 1
            guard t.isYardEnd || isFree(lo, hi, takenY) else { continue }
            takenY.append((lo, hi))
            ctx.draw(label, at: CGPoint(x: bx - 6, y: y), anchor: .trailing)
        }
    }

    /// The house's own top-down plan, in the flat plan's look (HousePlanView): a soft dark fill
    /// between the rooms so the heat never shows inside, the garage dashed, every room dark with a
    /// faint ICE wash and edge, the walls (outside ones brighter), the openings as bars along their
    /// walls (amber with a glow where they lead outside, grey inside), and the room names.
    private func drawPlan(in ctx: inout GraphicsContext, map: SpotMapFrame) {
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
        var sharedWalls = Path()
        for wall in house.walls where isFinite(wall.start) && isFinite(wall.end) {
            let a = map.toView(wall.start), b = map.toView(wall.end)
            if wall.isExterior && wall.isShared {
                sharedWalls.move(to: a); sharedWalls.addLine(to: b)
            } else if wall.facesOutside {
                outsideWalls.move(to: a); outsideWalls.addLine(to: b)
            } else {
                insideWalls.move(to: a); insideWalls.addLine(to: b)
            }
        }
        ctx.stroke(insideWalls, with: .color(Color.white.opacity(0.25)),
                   style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
        ctx.stroke(outsideWalls, with: .color(Theme.ice.opacity(0.75)),
                   style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        // walls shared with a neighbor: dashed, dim grey
        ctx.stroke(sharedWalls, with: .color(Theme.airGrey.opacity(0.7)),
                   style: StrokeStyle(lineWidth: 1.6, lineCap: .butt, dash: [3, 3]))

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

/// Plan metres <-> canvas points for SpotMapView: the same maths as PlanMapper (one uniform
/// scale, plan y down = screen y down, toView / toWorld / len), but fitted, centred, into a plot
/// rectangle that leaves the rulers' gutters free instead of an even padding all round.
struct SpotMapFrame {
    /// The plan area fitted into the plot (the yard, plus room to drag its edges out).
    let world: CGRect
    let scale: CGFloat
    let offset: CGPoint

    init(world: CGRect, plot: CGRect) {
        let w = max(world.width, 0.1), h = max(world.height, 0.1)
        let s = min(max(plot.width, 1) / w, max(plot.height, 1) / h)
        let safe: CGFloat = (s.isFinite && s > 0) ? s : 1
        self.world = world
        scale = safe
        offset = CGPoint(x: plot.midX - world.midX * safe, y: plot.midY - world.midY * safe)
    }

    func toView(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * scale + offset.x, y: p.y * scale + offset.y) }
    func toWorld(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - offset.x) / scale, y: (p.y - offset.y) / scale) }
    func len(_ metres: Double) -> CGFloat { CGFloat(metres) * scale }
    func viewX(_ x: Double) -> CGFloat { CGFloat(x) * scale + offset.x }
    func viewY(_ y: Double) -> CGFloat { CGFloat(y) * scale + offset.y }
    func viewRect(_ r: CGRect) -> CGRect {
        CGRect(origin: toView(r.origin), size: CGSize(width: r.width * scale, height: r.height * scale))
    }
}

/// Keeps SpotMapView's heat picture between updates. It depends only on the zone squares and the
/// house (not on the yard), so dragging a yard edge never repaints it.
private final class HeatCache {
    private var ids: [UUID] = []
    private var house: HouseModel?
    private var heat: SpotHeat.HeatImage?

    func image(for zone: [ZoneCell], house: HouseModel) -> SpotHeat.HeatImage? {
        let ids = zone.map(\.id)
        if let old = self.house, old == house, ids == self.ids { return heat }
        let grid = SpotHeat.makeGrid(zone, house: house)
        heat = grid.flatMap { SpotHeat.heatImage(grid: $0, house: house) }
        self.ids = ids
        self.house = house
        return heat
    }
}

/// Reading and setting one side of the yard by SpotMapView's edge names.
fileprivate extension YardExtent {
    func metres(on edge: SpotMapView.Edge) -> Double {
        switch edge {
        case .top: return top
        case .bottom: return bottom
        case .left: return left
        case .right: return right
        }
    }

    func with(_ edge: SpotMapView.Edge, metres: Double) -> YardExtent {
        var y = self
        switch edge {
        case .top: y.top = metres
        case .bottom: y.bottom = metres
        case .left: y.left = metres
        case .right: y.right = metres
        }
        return y
    }
}

/// The plain maths behind SpotMapView: rebuild the zone grid, blend it, and paint it into a
/// small image. Nothing here touches the screen or AppState, so it runs anywhere (no actor).
enum SpotHeat {
    /// The three levels' colours (High risk, Warning, Lower risk), as plain sRGB numbers.
    static let red: (r: Double, g: Double, b: Double) = (1.00, 0.32, 0.30)      // Theme.danger
    static let yellow: (r: Double, g: Double, b: Double) = (1.00, 0.85, 0.35)   // Warning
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

    /// A square's colour score, from the same three levels as the result (its ZoneCell.level,
    /// which the zone grid works out with the same rule as the verdict):
    ///   High risk  (.higher)   -> 0, red
    ///   Lower risk (.lower)    -> 1, green
    ///   Warning    (.cantTell) -> 0.5, one flat yellow. The ppm estimate is hidden on
    ///                             Warning (it could be far too low), so it never shades the map.
    /// A Warning square never reaches green, and makeGrid / heatImage still hold everything
    /// inside 20 ft at 0.5 or below.
    static func score(for cell: ZoneCell) -> Double {
        switch cell.level {
        case .higher:
            return 0
        case .lower:
            return 1
        case .cantTell:
            return 0.5
        }
    }

    /// Metres in one foot. The map and its rulers work in plan metres and show whole feet.
    static let metresPerFoot = 0.3048

    /// A length rounded to whole feet, back in metres.
    static func wholeFeet(_ metres: Double) -> Double {
        (metres / metresPerFoot).rounded() * metresPerFoot
    }

    /// The building's outline box (HouseModel.buildingBounds), or a 10 m box round the origin if
    /// it is not a usable rectangle, so a broken plan can't put NaN into the drawing.
    static func buildingBox(_ house: HouseModel) -> CGRect {
        let b = house.buildingBounds
        guard !b.isNull, b.origin.x.isFinite, b.origin.y.isFinite, b.width.isFinite, b.height.isFinite else {
            return CGRect(x: -5, y: -5, width: 10, height: 10)
        }
        return b
    }

    /// The box the 20 ft rule is measured from (HouseModel.twentyFootOutlineBox, exactly the box
    /// distanceToOutline uses), so the map's 20 FT line is the rule's line. Falls back to
    /// buildingBox when that box is missing (an empty plan) or not a usable rectangle.
    static func twentyFootBox(_ house: HouseModel) -> CGRect {
        guard let b = house.twentyFootOutlineBox, !b.isNull,
              b.origin.x.isFinite, b.origin.y.isFinite, b.width.isFinite, b.height.isFinite else {
            return buildingBox(house)
        }
        return b
    }

    /// The yard on the plan: the building's outline box grown by the (clamped) yard extent.
    static func yardRect(_ yard: YardExtent, house: HouseModel) -> CGRect {
        yard.clamped().rect(around: buildingBox(house))
    }

    /// The suggested place for the generator inside the user's yard (always a green square).
    struct BestSpot {
        /// The zone square's centre, plan metres.
        let point: CGPoint
        /// Its level, as the map shows it (a "Lower risk" square closer than 20 ft counts as a
        /// Warning here, the same as the map's never-green-inside-20-ft rule).
        let level: RiskLevel
        /// Metres from the square to the building outline box (HouseModel.distanceToOutline).
        let distanceToOutline: Double
        /// The predicted peak ppm in the worst room with the generator there; nil if none.
        let worstPPM: Double?
        /// How many of the 8 squares one grid step away are also in greenSpots (0...8).
        let greenNeighbors: Int
        /// The zone grid's step in metres (0 when it can't be worked out).
        let gridStep: Double
    }

    /// The suggested GREEN ("Lower risk") zone square inside the yard (and not on the house or garage).
    /// Only a green square is ever offered: a Warning or High risk square is never suggested. A green
    /// square is by rule at least 20 ft (CPSC) from the building outline. greenSpots decides WHICH
    /// squares are allowed; the order of preference (BestSpotExplain.ranksBefore) only chooses among
    /// them, so it can never add a square or move the pin onto a square greenSpots would not offer:
    ///   1. the most green squares around it (room for error in where the generator ends up);
    ///   2. the least predicted ppm in the worst room (squares with no ppm last);
    ///   3. the nearer square (a shorter cord run).
    /// nil when no green square lies in the yard (the screen then says there is no lower-risk spot).
    static func bestSpot(_ zone: [ZoneCell], house: HouseModel, yard: YardExtent) -> BestSpot? {
        pickBest(greenSpots(zone, house: house, yard: yard))
    }

    /// Every square bestSpot chooses from, in zone order: green, inside the yard, not on the house
    /// or garage, not past a shared wall, and at least SafetyRules.greenMinMeters from the outline.
    /// Each carries greenNeighbors: how many of the 8 squares one grid step away are also in this list.
    static func greenSpots(_ zone: [ZoneCell], house: HouseModel, yard: YardExtent) -> [BestSpot] {
        let area = yardRect(yard, house: house)
        let floorM = SafetyRules.greenMinMeters     // 20 ft + 0.3 m wall margin
        let neighborSide = SharedWalls.barriers(house)   // past a shared wall: never offered
        var found: [(point: CGPoint, distance: Double, ppm: Double?)] = []
        for c in zone {
            let p = c.center
            guard p.x.isFinite, p.y.isFinite, area.contains(p), !isInsideBuilding(p, house: house) else { continue }
            guard !SharedWalls.isBlocked(p, barriers: neighborSide) else { continue }   // out of scope
            let d = house.distanceToOutline(from: p)
            guard d.isFinite else { continue }
            guard c.level == .lower, d >= floorM else { continue }     // green only, never inside 20 ft
            let ppm: Double? = c.worstPPM.flatMap { $0.isFinite ? $0 : nil }
            found.append((p, d, ppm))
        }
        // Grid squares as makeGrid puts them (same step, same rounding), to count green neighbours.
        let finite = zone.map(\.center).filter { $0.x.isFinite && $0.y.isFinite }
        let step = smallestGap(finite.map(\.x)) ?? smallestGap(finite.map(\.y)) ?? 0
        let minX = finite.map(\.x).min() ?? 0
        let minY = finite.map(\.y).min() ?? 0
        func cell(_ p: CGPoint) -> (Int, Int)? {
            guard step.isFinite, step > 0 else { return nil }
            let i = ((p.x - minX) / step).rounded(), j = ((p.y - minY) / step).rounded()
            guard abs(i) < 100_000, abs(j) < 100_000 else { return nil }
            return (Int(i), Int(j))
        }
        var occupied = Set<[Int]>()
        for f in found { if let (i, j) = cell(f.point) { occupied.insert([i, j]) } }
        return found.map { f in
            var around = 0
            if let (i, j) = cell(f.point) {
                for di in -1...1 {
                    for dj in -1...1 where !(di == 0 && dj == 0) {
                        if occupied.contains([i + di, j + dj]) { around += 1 }
                    }
                }
            }
            return BestSpot(point: f.point, level: .lower, distanceToOutline: f.distance, worstPPM: f.ppm,
                            greenNeighbors: min(around, 8), gridStep: step.isFinite && step > 0 ? Double(step) : 0)
        }
    }

    /// The first of `spots` that nothing after it ranks before (BestSpotExplain.ranksBefore);
    /// nil for none. On an exact tie the earlier square stays. Only reorders: the result is always
    /// one of `spots`.
    static func pickBest(_ spots: [BestSpot]) -> BestSpot? {
        var best: BestSpot?
        for spot in spots {
            if let b = best {
                if BestSpotExplain.ranksBefore(explainSpot(spot), explainSpot(b)) { best = spot }
            } else {
                best = spot
            }
        }
        return best
    }

    /// A square as BestSpotExplain sees it (its ranking inputs only).
    static func explainSpot(_ s: BestSpot) -> BestSpotExplain.Spot {
        BestSpotExplain.Spot(worstPPM: s.worstPPM, distanceToOutline: s.distanceToOutline,
                             greenNeighbors: s.greenNeighbors, gridStep: s.gridStep)
    }

    /// Why `best` was picked over the other squares in `green` (greenSpots), in a few words.
    static func bestSpotReason(_ best: BestSpot, green: [BestSpot]) -> BestSpotExplain.Line? {
        BestSpotExplain.reason(best: explainSpot(best), among: green.map(explainSpot))
    }

    /// The centre of the zone square nearest to `p` that lies in the yard and not on the house or
    /// garage (the same squares bestSpot looks at). A tap is moved here so the generator sits where
    /// the model really made a prediction. nil when no square is in the yard.
    static func nearestSquare(to p: CGPoint, zone: [ZoneCell], yardRect: CGRect, house: HouseModel) -> CGPoint? {
        guard p.x.isFinite, p.y.isFinite else { return nil }
        let area = yardRect.insetBy(dx: -0.001, dy: -0.001)
        let neighborSide = SharedWalls.barriers(house)
        var best: CGPoint?
        var bestDistance = CGFloat.infinity
        for c in zone {
            let q = c.center
            guard q.x.isFinite, q.y.isFinite, area.contains(q), !isInsideBuilding(q, house: house) else { continue }
            guard !SharedWalls.isBlocked(q, barriers: neighborSide) else { continue }   // the neighbor's side
            let d = hypot(q.x - p.x, q.y - p.y)
            if d < bestDistance {
                bestDistance = d
                best = q
            }
        }
        return best
    }

    /// One tick on a feet ruler, at a plan coordinate (x for the bottom ruler, y for the left).
    struct RulerTick {
        let position: Double
        let major: Bool
        /// Feet from the nearer house wall, or nil for no label (minor ticks and the walls).
        let label: String?
        /// The yard's own end: always labelled.
        let isYardEnd: Bool
        /// Lower is labelled first (the yard's ends, then out from the walls).
        let priority: Int
    }

    /// A ruler's ticks along one axis: a major tick at each house wall (wallLow, wallHigh), then
    /// every 5 ft outward from each wall (every 10 ft major and labelled with its distance from
    /// that wall in feet), up to the yard's end, which gets its own labelled major tick.
    static func rulerTicks(wallLow: Double, wallHigh: Double, outLow: Double, outHigh: Double) -> [RulerTick] {
        var ticks = [RulerTick(position: wallLow, major: true, label: nil, isYardEnd: false, priority: 1_000),
                     RulerTick(position: wallHigh, major: true, label: nil, isYardEnd: false, priority: 1_000)]
        let sides: [(wall: Double, out: Double, sign: Double)] = [(wallLow, outLow, -1), (wallHigh, outHigh, 1)]
        for side in sides {
            guard side.wall.isFinite, side.out.isFinite, side.out > 0 else { continue }
            let endFeet = Int((side.out / metresPerFoot).rounded())
            var k = 1
            while k * 5 < endFeet, k < 100 {
                let feet = k * 5
                let major = feet % 10 == 0
                ticks.append(RulerTick(position: side.wall + side.sign * Double(feet) * metresPerFoot,
                                       major: major, label: major ? "\(feet)" : nil,
                                       isYardEnd: false, priority: 1 + k))
                k += 1
            }
            ticks.append(RulerTick(position: side.wall + side.sign * side.out, major: true,
                                   label: "\(endFeet)", isYardEnd: true, priority: 0))
        }
        return ticks
    }

    /// Rebuilds the regular grid from the cell centres: the corner is the smallest x and y, the
    /// square size is the smallest gap between two different x values (or y values if there is
    /// only one column), and each centre is rounded to its grid square. Each square's score comes
    /// from score(for:), the result's own three levels, and is held at yellow or below for
    /// squares closer than 20 ft to the building.
    static func makeGrid(_ zone: [ZoneCell], house: HouseModel) -> HeatGrid? {
        let cells = zone.filter { $0.center.x.isFinite && $0.center.y.isFinite }
        guard let first = cells.first else { return nil }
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
        let neighborSide = SharedWalls.barriers(house)
        for c in cells {
            let i = Int(((c.center.x - minX) / step).rounded())
            let j = Int(((c.center.y - minY) / step).rounded())
            guard i >= 0, j >= 0, i < cols, j < rows else { continue }
            // Past a wall shared with a neighbor: out of scope, no square (no colour) at all.
            if SharedWalls.isBlocked(c.center, barriers: neighborSide) { continue }
            var s = score(for: c)
            if s > 0.5, !(house.distanceToOutline(from: c.center) >= SafetyRules.greenMinMeters) { s = 0.5 }   // NaN counts as too close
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

    /// The score of the existing square whose centre is nearest to p (nil if none of the four
    /// around it exists). heatImage only lets a pixel go green-tinted when this square is green,
    /// so blending never paints green over a Warning square.
    static func nearestScore(_ grid: HeatGrid, at p: CGPoint) -> Double? {
        let fx = Double((p.x - grid.minX) / grid.step)
        let fy = Double((p.y - grid.minY) / grid.step)
        let x0 = fx.rounded(.down), y0 = fy.rounded(.down)
        guard x0.isFinite, y0.isFinite, abs(x0) < 1e6, abs(y0) < 1e6 else { return nil }
        let i0 = Int(x0), j0 = Int(y0)
        var best: Double?
        var bestDistance = Double.infinity
        for (i, j) in [(i0, j0), (i0 + 1, j0), (i0, j0 + 1), (i0 + 1, j0 + 1)] {
            guard let s = grid.score(i, j) else { continue }
            let dx = fx - Double(i), dy = fy - Double(j)
            let d = dx * dx + dy * dy
            if d < bestDistance {
                bestDistance = d
                best = s
            }
        }
        return best
    }

    /// Red at 0 (High risk), yellow at 0.5 (Warning), green at 1
    /// (Lower risk). Blended scores between squares give the soft edges between the levels.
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
    /// the smooth stretching on screen cannot blend a green pixel back inside the line. A pixel is
    /// also held at yellow or below unless its nearest square is green, so the soft edge between
    /// a Warning square and a green one never looks greenish over the Warning square.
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
        let floorM = SafetyRules.greenMinMeters + Double(hypot(px, py))   // 20 ft + 0.3 m wall margin

        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let neighborSide = SharedWalls.barriers(house)
        for row in 0..<height {
            let y = rect.minY + (CGFloat(row) + 0.5) * py
            for col in 0..<width {
                let p = CGPoint(x: rect.minX + (CGFloat(col) + 0.5) * px, y: y)
                // past a wall shared with a neighbor: out of scope, left clear (a sharp edge)
                if SharedWalls.isBlocked(p, barriers: neighborSide) { continue }
                guard let b = blend(grid, at: p) else { continue }
                var s = min(max(b.score, 0), 1)
                // green-tinted only when the nearest square is itself green (Lower risk)
                if s > 0.5, (nearestScore(grid, at: p) ?? 0) <= 0.5 { s = 0.5 }
                if s > 0.5, !(house.distanceToOutline(from: p) >= floorM) { s = 0.5 }   // never green inside 20 ft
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
