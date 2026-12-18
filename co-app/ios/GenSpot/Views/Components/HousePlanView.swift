import SwiftUI

/// The flat "Flat plan" picture: the house from above, drawn in soft cool white lines
/// (Heme v2: ICE #DCDFE8 rooms and walls, white flowing air, orange exhaust). The main
/// pictures in the app are now 3D (HouseScene3D); this stays as the optional flat view and
/// as the little plan on the Rooms & windows screen. It can show:
///   - the airflow animation (exhaust + wind streaks)
///   - the green/amber/red zone map from the prediction
///   - glowing particle clouds on each room after a prediction, white ... orange = more CO
/// An attached garage is drawn faintly (dashed): part of the building, not a room.
/// Openings that lead outside get an arrow: pointing in where outdoor air comes in tonight,
/// pointing out where indoor air leaves. Archways and hallways are violet, with an arrow head
/// at both ends, because they only move air between rooms.
/// Drag the generator to move it when `editable` is true.
/// Walls shared with a neighbor (townhouses, duplexes) are drawn dashed and dim grey. With
/// `onWallTap` set (Rooms & openings), a tap near an outside wall passes that wall's id on.
struct HousePlanView: View {
    /// Archways and hallways: air moving from room to room, not in from outdoors.
    private let violet = Color(red: 0.74, green: 0.62, blue: 1.00)

    @EnvironmentObject var state: AppState
    var showFlow = true
    var showZone = false
    var editable = false
    var tilt: Double = 0          // degrees of 3D tilt for the "hologram" look
    var margin: Double = 12       // metres of yard shown around the building
    /// Called with the id of the outside wall nearest a tap (within about a fingertip), when set.
    var onWallTap: ((UUID) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The plan's small labels (room names, "Garage") grow with Dynamic Type, up to 1.6x.
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var sim = FlowSimulation()
    /// True while the finger is past a wall shared with a neighbor (the generator waits at the
    /// line). Said once when the drag ends, so "That side is your neighbor's." doesn't blink.
    @State private var dragStoppedAtSharedWall = false

    var body: some View {
        GeometryReader { geo in
            // the whole building (house + attached garage) with a yard around it
            let world = state.house.buildingBounds.insetBy(dx: -margin, dy: -margin)
            let map = PlanMapper(world: world, size: geo.size)
            ZStack {
                // shownPrediction: the same capped answer Results shows (Lower risk turns Warning once the
                // forecast can no longer back it), so the plan never shows green under a Warning headline.
                if showZone, let pred = state.shownPrediction { zoneLayer(pred, map: map) }
                staticLayer(map: map)
                // nothing of the generator (marker, exhaust, airflow) until it has been placed;
                // a drag on an editable plan places it (AppState.generator's didSet)
                if state.generatorPlaced {
                    if showFlow { flowLayer(map: map, world: world) }
                    generatorMarker(map: map)
                }
            }
            .overlay {
                // Rooms & openings: tap an outside wall to mark it shared with a neighbor (or not)
                if let onWallTap = onWallTap {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            if let id = outsideWall(near: location, map: map) { onWallTap(id) }
                        }
                }
            }
            .overlay(alignment: .topTrailing) {
                northBadge
                    .padding(Theme.Space.sm)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                guard editable else { return }
                let current = state.generator.position
                let spot = allowedSpot(map.toWorld(g.location), world: world, current: current)
                if spot != current {
                    state.generator.position = spot
                }
            }.onEnded { _ in
                guard editable else { return }
                // let go while stopped at a shared wall: say why, once
                if dragStoppedAtSharedWall {
                    dragStoppedAtSharedWall = false
                    state.noteNeighborSideRefused()
                    Haptics.warning()
                }
                state.runPrediction()
            }, including: editable ? .all : .subviews)
        }
        .rotation3DEffect(.degrees(tilt), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
    }

    /// Where north really is on this plan: the arrow is turned by the plan's north (the top of a
    /// scanned plan is not north). Amber "N?" while north isn't set.
    private var northBadge: some View {
        let known = state.house.isNorthKnown
        let colour = known ? Theme.ice : Theme.amber
        let arrowAngle = HouseModel.normalizedDegrees(-state.house.effectivePlanNorthDeg)
        return VStack(spacing: 1) {
            Image(systemName: "location.north.fill")
                .font(.system(size: 13, weight: .semibold))
                .rotationEffect(.degrees(arrowAngle))
            Text(known ? "N" : "N?")
                .font(.gsTag)
        }
        .foregroundStyle(colour)
        .frame(width: 34, height: 40)
        .background(
            RoundedRectangle(cornerRadius: Theme.Corner.small)
                .fill(Theme.background.opacity(0.7))
                .overlay(RoundedRectangle(cornerRadius: Theme.Corner.small)
                    .stroke(colour.opacity(0.5), lineWidth: 0.5)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(known
            ? "North is \(Int(arrowAngle.rounded()) % 360) degrees clockwise from the top of the plan"
            : "North is not set for this plan"))
    }

    /// The outside wall nearest a tap (screen points), if one is within 24 pt: about a fingertip.
    private func outsideWall(near point: CGPoint, map: PlanMapper) -> UUID? {
        var bestID: UUID?
        var bestDistance: CGFloat = 24
        for wall in state.house.walls where wall.isExterior {
            let a = map.toView(wall.start), b = map.toView(wall.end)
            let dx = b.x - a.x, dy = b.y - a.y
            let lengthSq = dx * dx + dy * dy
            guard lengthSq.isFinite, lengthSq > 0.0001 else { continue }
            let t = min(1, max(0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSq))
            let d = hypot(point.x - (a.x + t * dx), point.y - (a.y + t * dy))
            if d.isFinite, d < bestDistance {
                bestDistance = d
                bestID = wall.id
            }
        }
        return bestID
    }

    /// Where a drag on the plan puts the generator: in the shown yard and not in the building (else
    /// it stays put), and never past a wall shared with a neighbor: there it waits at the line,
    /// sliding along it, or stays at `current` (SharedWalls.dragSpot, as in HouseScene3D). So it is
    /// never set past the line and refused by AppState. Also notes whether the finger is past the
    /// line, for the message when the drag ends. A house with no shared wall: as before.
    private func allowedSpot(_ p: CGPoint, world: CGRect, current: CGPoint) -> CGPoint {
        let settle: (CGPoint) -> CGPoint = { candidate in
            let q = CGPoint(x: min(max(candidate.x, world.minX), world.maxX),
                            y: min(max(candidate.y, world.minY), world.maxY))
            return isInsideBuilding(q) ? current : q
        }
        let barriers = SharedWalls.barriers(state.house)
        guard !barriers.isEmpty else {
            dragStoppedAtSharedWall = false
            return settle(p)
        }
        dragStoppedAtSharedWall = SharedWalls.isBlocked(settle(p), barriers: barriers)
        return SharedWalls.dragSpot(p, current: current, barriers: barriers, settle: settle)
    }

    /// Inside the house or the attached garage (with 40 cm to spare)? The generator can't go there.
    private func isInsideBuilding(_ p: CGPoint) -> Bool {
        if state.house.bounds.insetBy(dx: -0.4, dy: -0.4).contains(p) { return true }
        return state.house.garageRects.contains { $0.insetBy(dx: -0.4, dy: -0.4).contains(p) }
    }

    // MARK: layers

    private func staticLayer(map: PlanMapper) -> some View {
        Canvas { ctx, _ in
            // faint yard grid
            let w = map.world
            var grid = Path()
            var x = (w.minX / 2).rounded(.down) * 2
            while x <= w.maxX { grid.move(to: map.toView(CGPoint(x: x, y: w.minY))); grid.addLine(to: map.toView(CGPoint(x: x, y: w.maxY))); x += 2 }
            var y = (w.minY / 2).rounded(.down) * 2
            while y <= w.maxY { grid.move(to: map.toView(CGPoint(x: w.minX, y: y))); grid.addLine(to: map.toView(CGPoint(x: w.maxX, y: y))); y += 2 }
            ctx.stroke(grid, with: .color(.white.opacity(0.035)), lineWidth: 0.5)

            // the 20 ft line: 20 ft (CPSC distance) from the house OUTLINE, garage included, all the
            // way around (HouseModel.twentyFootRing), as a faint dashed glow. Not around the openings:
            // the rule is measured from the house.
            let ringPoints = state.house.twentyFootRing().map { map.toView($0) }
            if let first = ringPoints.first {
                var ring = Path()
                ring.move(to: first)
                for p in ringPoints.dropFirst() { ring.addLine(to: p) }
                ring.closeSubpath()
                ctx.stroke(ring, with: .color(Theme.amber.opacity(0.35)),
                           style: StrokeStyle(lineWidth: 0.6, lineJoin: .round, dash: [2, 4]))
            }

            // rooms: a faint cool white floor with a thin edge (the board's ICE at 7 % / 22 %)
            for room in state.house.rooms {
                let r = CGRect(origin: map.toView(room.rect.origin),
                               size: CGSize(width: map.len(Double(room.rect.width)), height: map.len(Double(room.rect.height))))
                let shape = Path(roundedRect: r, cornerRadius: 3)
                ctx.fill(shape, with: .color(Theme.ice.opacity(0.07)))
                ctx.stroke(shape, with: .color(Theme.ice.opacity(0.22)), lineWidth: 0.5)
            }

            // attached garage: dashed white outline, with a small label
            for g in state.house.garageRects {
                let r = CGRect(origin: map.toView(g.origin),
                               size: CGSize(width: map.len(Double(g.width)), height: map.len(Double(g.height))))
                let shape = Path(roundedRect: r, cornerRadius: 3)
                ctx.fill(shape, with: .color(Theme.ice.opacity(0.03)))
                ctx.stroke(shape, with: .color(Color.white.opacity(0.62)), style: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
                ctx.draw(Text("Garage")
                            .font(.system(size: 10 * textSize.planLabelScale, design: .rounded))
                            .foregroundColor(Color.white.opacity(0.62)),
                         at: CGPoint(x: r.midX, y: r.midY))
            }

            // walls: cool white, the outside shell brighter, with a soft glow
            ctx.addFilter(.shadow(color: Theme.ice.opacity(0.5), radius: 3))
            for wall in state.house.walls {
                var p = Path()
                p.move(to: map.toView(wall.start)); p.addLine(to: map.toView(wall.end))
                if wall.isExterior && wall.isShared {
                    // shared with a neighbor: dashed, dim grey
                    ctx.stroke(p, with: .color(Theme.airGrey.opacity(0.75)),
                               style: StrokeStyle(lineWidth: 2, lineCap: .butt, dash: [4, 3]))
                } else if wall.isExterior {
                    ctx.stroke(p, with: .color(Theme.ice.opacity(0.6)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                } else {
                    ctx.stroke(p, with: .color(Color.white.opacity(0.22)), lineWidth: 1)
                }
            }
        }
        .overlay(roomsLayer(map: map))
        .overlay(openingsLayer(map: map))
        .allowsHitTesting(false)
    }

    private func roomsLayer(map: PlanMapper) -> some View {
        ZStack {
            ForEach(state.house.rooms) { room in
                let result = state.shownPrediction?.rooms.first { $0.id == room.id }   // capped, as Results shows
                let heat = min(1, (result?.peakPPM ?? 0) / 150)
                let c = map.toView(room.center)
                let d = max(30, min(map.len(room.size.width), map.len(room.size.height)) * 0.8)
                // The cloud only carries meaning once there is a prediction (white ... orange
                // = more CO). Before that the board shows just the room and its name.
                if result != nil {
                    ParticleCloud(seed: abs(room.id.hashValue % 1000), color: Theme.co(heat), count: 180 + Int(heat * 400), spin: 0.1 + heat * 0.3)
                        .frame(width: d, height: d)
                        .position(c)
                        .opacity(0.55 + heat * 0.45)
                }
                Text(room.name)
                    .font(.system(size: 10 * textSize.planLabelScale, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .shadow(color: Theme.background, radius: 2)
                    .position(x: c.x, y: result != nil ? c.y + d / 2 + 6 : c.y)
            }
        }
    }

    private func openingsLayer(map: PlanMapper) -> some View {
        Canvas { ctx, _ in
            ctx.blendMode = .plusLighter
            // North unknown (or no direction): draw the worst-case wind that made the answer.
            let shown = NorthSafety.sceneWeather(state.weather, sweptWind: state.prediction?.sweptWind,
                                                 house: state.house).weather
            let blow = state.house.planBlowVector(for: shown)   // turned by the plan's north
            for o in state.house.openings {
                let heat = state.prediction?.openingIntensity[o.id] ?? 0
                let c = map.toView(o.position)
                let half = map.len(o.width / 2)
                let along = CGVector(dx: -o.outwardNormal.dy, dy: o.outwardNormal.dx)
                var p = Path()
                p.move(to: CGPoint(x: c.x - along.dx * half, y: c.y - along.dy * half))
                p.addLine(to: CGPoint(x: c.x + along.dx * half, y: c.y + along.dy * half))

                // which way does the air go here tonight?
                let comesIn = AirflowVelocityField.bringsAirIn(o, blow: blow)
                let col: Color
                if !o.leadsOutside {
                    col = violet                                   // inside the house
                } else if o.kind == .vent {
                    col = Theme.amber
                } else {
                    col = comesIn ? Theme.co(heat) : Theme.ice
                }

                if o.isOpen && o.leadsOutside {
                    // open tonight: a wide amber halo
                    var halo = ctx
                    halo.addFilter(.shadow(color: Theme.amber, radius: 10))
                    halo.stroke(p, with: .color(Theme.amber.opacity(0.45)), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                }

                // the arrow: in through the openings the wind pushes into, out of the others.
                // Archways and hallways get a head each way (air moves between rooms).
                var arrow = Path()
                let n = o.outwardNormal
                if o.leadsOutside {
                    let sign: CGFloat = comesIn ? -1 : 1           // -1 = pointing indoors
                    let tail = CGPoint(x: c.x - n.dx * 4 * sign, y: c.y - n.dy * 4 * sign)
                    let head = CGPoint(x: c.x + n.dx * 13 * sign, y: c.y + n.dy * 13 * sign)
                    arrow.move(to: tail)
                    arrow.addLine(to: head)
                    arrow.addLine(to: CGPoint(x: head.x - (n.dx * sign + along.dx) * 4,
                                              y: head.y - (n.dy * sign + along.dy) * 4))
                    arrow.move(to: head)
                    arrow.addLine(to: CGPoint(x: head.x - (n.dx * sign - along.dx) * 4,
                                              y: head.y - (n.dy * sign - along.dy) * 4))
                } else {
                    for sign in [CGFloat(1), CGFloat(-1)] {
                        let head = CGPoint(x: c.x + n.dx * 10 * sign, y: c.y + n.dy * 10 * sign)
                        arrow.move(to: c)
                        arrow.addLine(to: head)
                        arrow.addLine(to: CGPoint(x: head.x - (n.dx * sign + along.dx) * 3.5,
                                                  y: head.y - (n.dy * sign + along.dy) * 3.5))
                        arrow.move(to: head)
                        arrow.addLine(to: CGPoint(x: head.x - (n.dx * sign - along.dx) * 3.5,
                                                  y: head.y - (n.dy * sign - along.dy) * 3.5))
                    }
                }
                var a = ctx
                a.addFilter(.shadow(color: col, radius: 5))
                a.stroke(arrow, with: .color(col.opacity(0.9)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))

                var g = ctx
                g.addFilter(.shadow(color: col, radius: 5 + heat * 8))
                let width: CGFloat = o.kind == .door ? 3 : 2.2
                let dash: StrokeStyle = o.leadsOutside
                    ? StrokeStyle(lineWidth: width, lineCap: .round)
                    : StrokeStyle(lineWidth: width, lineCap: .round, dash: [3, 3])
                g.stroke(p, with: .color(col), style: dash)
            }
        }
    }

    private func zoneLayer(_ pred: Prediction, map: PlanMapper) -> some View {
        // Yellow and red are drawn with a soft blur. Green is drawn separately: each green dot is
        // shrunk so its whole disc, plus the little the small blur can spread, stays at or beyond
        // 20 ft + 0.3 m (SafetyRules.greenMinMeters) from the house OUTLINE. Nothing inside 20 ft may ever look green.
        let house = state.house
        let floorM = SafetyRules.greenMinMeters     // 20 ft + 0.3 m wall margin (green only)
        let pxPerMetre = max(0.01, map.len(1))
        let greenBlur: CGFloat = 3
        let spreadM = Double(greenBlur * 2.5 / pxPerMetre)   // how far the blur can reach, in metres
        // Past a wall shared with a neighbor: out of scope, no colour at all.
        let neighborSide = SharedWalls.barriers(house)
        return ZStack {
            Canvas { ctx, _ in
                ctx.addFilter(.blur(radius: 6))
                let cell = map.len(1.6)
                for z in pred.zone where z.level != .lower {
                    if SharedWalls.isBlocked(z.center, barriers: neighborSide) { continue }
                    let c = map.toView(z.center)
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - cell / 2, y: c.y - cell / 2, width: cell, height: cell)),
                             with: .color(Theme.color(for: z.level).opacity(0.18)))
                }
            }
            Canvas { ctx, _ in
                ctx.addFilter(.blur(radius: greenBlur))
                for z in pred.zone where z.level == .lower {
                    if SharedWalls.isBlocked(z.center, barriers: neighborSide) { continue }
                    let d = house.distanceToOutline(from: z.center)
                    guard d.isFinite else { continue }   // unknown distance: draw no green
                    let rM = min(0.8, d - floorM - spreadM)
                    if rM < 0.15 { continue }
                    let c = map.toView(z.center)
                    let r = map.len(rM)
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                             with: .color(Theme.color(for: .lower).opacity(0.32)))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func flowLayer(map: PlanMapper, world: CGRect) -> some View {
        TimelineView(.animation(paused: reduceMotion)) { tl in
            Canvas { ctx, _ in
                sim.house = state.house
                sim.generator = state.generator
                sim.weather = NorthSafety.sceneWeather(state.weather, sweptWind: state.prediction?.sweptWind,
                                                       house: state.house).weather
                sim.world = world
                sim.step(now: tl.date.timeIntervalSinceReferenceDate)
                ctx.blendMode = .plusLighter
                for p in sim.particles where p.trail.count > 1 {
                    let fade = 1 - p.age / p.life
                    // exhaust: orange, cooling toward peach but never white (so it is never
                    // mistaken for air). Air: white when fresh, grey as it travels on.
                    let col: Color = p.exhaust
                        ? Theme.co(max(0.45, 1 - p.age / (p.life * 0.9)))
                        : (p.age < p.life * 0.5 ? Theme.airWhite : Theme.airGrey)
                    var path = Path()
                    path.move(to: map.toView(p.trail[0]))
                    for q in p.trail.dropFirst() { path.addLine(to: map.toView(q)) }
                    ctx.stroke(path, with: .color(col.opacity((p.exhaust ? 0.85 : 0.62) * fade)),
                               style: StrokeStyle(lineWidth: p.exhaust ? 1.6 : 1.0, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func generatorMarker(map: PlanMapper) -> some View {
        let c = map.toView(state.generator.position)
        return ZStack {
            Circle().fill(Theme.ember).frame(width: 12, height: 12).shadow(color: Theme.ember, radius: 10)
            Circle().stroke(Theme.ember.opacity(0.6), lineWidth: 1).frame(width: 26, height: 26)
            // exhaust direction tick
            Rectangle().fill(Theme.ember).frame(width: 14, height: 2)
                .offset(x: 13)
                .rotationEffect(.radians(state.generator.exhaustAngle))
        }
        .position(c)
        .allowsHitTesting(false)
    }
}

extension DynamicTypeSize {
    /// How much the 10 pt labels drawn on the plans grow: 1x up to the default size, then
    /// a step per size, capped at 1.6x so names don't run over the drawing.
    var planLabelScale: CGFloat {
        switch self {
        case .xSmall, .small, .medium, .large: return 1.0
        case .xLarge: return 1.1
        case .xxLarge: return 1.2
        case .xxxLarge: return 1.3
        case .accessibility1: return 1.4
        case .accessibility2: return 1.5
        default: return 1.6
        }
    }
}
