import SwiftUI

/// The fixed 3D picture on the Home screen (eric's reference: a curved glass high-rise), with
/// white airflow lines flowing around it and two dotted lines flowing straight through it.
///
/// It is a background picture, not a 3D viewer: there are no gestures and no camera control.
///
/// How it is built, and why it is cheap:
///   - The tower and the streamlines are real 3D shapes (an elliptical, very slightly twisting
///     glass tower on a podium, and streamlines bending around it), projected through one fixed
///     perspective camera. The camera never moves, so ALL of that maths runs once, the first time
///     the view appears, and the finished 2D paths are kept (`HemeTowerModel.shared`).
///   - Every frame only the small bright "pulses" move along the lines (an animated dash phase),
///     at most 30 times a second. The tower and the base lines sit in canvases that are not
///     inside a TimelineView, so they are drawn once and not redrawn every frame.
///   - Reduce Motion, an inactive app or an off-screen Home freezes the pulses (`paused`).
///
/// Everything is drawn in the board's 440 x 640 pt box and scaled to fit the space it is given.
struct HemeTowerView: View {
    /// false freezes the flow (Home is off screen, or the app is in the background).
    var isActive: Bool

    /// Written out by hand so other files can build this view (the private properties below
    /// would otherwise make Swift's own initialiser private).
    init(isActive: Bool = true) {
        self.isActive = isActive
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The flow stops when Reduce Motion is on or when the view is not active.
    private var paused: Bool { reduceMotion || !isActive }

    var body: some View {
        ZStack {
            // 1. The halo, the ground grid and the parts of the streamlines behind the tower.
            Canvas { context, size in
                HemeTowerPainter.drawBehind(in: &context, size: size)
            }

            // 2. The pulses on those back lines (dimmed where the glass covers them).
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused)) { timeline in
                Canvas { context, size in
                    let t = reduceMotion ? HemeTowerPainter.stillTime : timeline.date.timeIntervalSinceReferenceDate
                    HemeTowerPainter.drawBehindPulses(in: &context, size: size, time: t)
                }
            }

            // 3. The tower itself and the streamlines in front of it.
            Canvas { context, size in
                HemeTowerPainter.drawTowerAndFront(in: &context, size: size)
            }

            // 4. The pulses on the front lines and on the lines that go through the tower.
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused)) { timeline in
                Canvas { context, size in
                    let t = reduceMotion ? HemeTowerPainter.stillTime : timeline.date.timeIntervalSinceReferenceDate
                    HemeTowerPainter.drawFrontPulses(in: &context, size: size, time: t)
                }
            }

            // 5. Fade into the black at the top and the bottom (the board's two gradients).
            Canvas { context, size in
                HemeTowerPainter.drawFades(in: &context, size: size)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Illustration: a curved glass tower with white airflow lines flowing around and through it"))
        .accessibilityAddTraits(.isImage)
    }
}

// MARK: - Drawing

private enum HemeTowerPainter {
    /// The board's box for this picture.
    static let refWidth: CGFloat = 440
    static let refHeight: CGFloat = 640
    /// The moment drawn when Reduce Motion is on (any fixed time gives a still picture).
    static let stillTime: Double = 1.3
    /// How fast the pulses travel, in board points per second (board: 80 pt every 3 s).
    static let pulseSpeed: Double = 80.0 / 3.0

    static let background = Color(red: 0.012, green: 0.012, blue: 0.020)   // Theme.background

    /// Scales and centres the board's box in the canvas. Returns the scale.
    @discardableResult
    static func fit(_ context: inout GraphicsContext, size: CGSize) -> CGFloat {
        let s = max(0.01, min(size.width / refWidth, size.height / refHeight))
        context.translateBy(x: (size.width - refWidth * s) / 2, y: (size.height - refHeight * s) / 2)
        context.scaleBy(x: s, y: s)
        return s
    }

    // 1
    static func drawBehind(in context: inout GraphicsContext, size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        let model = HemeTowerModel.shared
        fit(&context, size: size)

        // The soft halo behind the tower (radial, 55 % of the box, centred a little right).
        var halo = context
        halo.translateBy(x: refWidth * 0.55, y: refHeight * 0.45)
        halo.scaleBy(x: 1, y: refHeight / refWidth)
        let r = refWidth * 0.55
        halo.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
                  with: .radialGradient(Gradient(colors: [Color.white.opacity(0.09), Color.white.opacity(0)]),
                                        center: .zero, startRadius: 0, endRadius: r))

        // The ground grid.
        context.stroke(model.grid, with: .color(Color.white.opacity(0.07)), lineWidth: 0.8)

        // The streamline pieces behind the tower.
        drawBaseLines(model.backRuns, in: &context)
    }

    // 2
    static func drawBehindPulses(in context: inout GraphicsContext, size: CGSize, time: Double) {
        guard size.width > 1, size.height > 1 else { return }
        let model = HemeTowerModel.shared
        fit(&context, size: size)

        // Outside the tower: full strength.
        var outside = context
        outside.clip(to: model.glass, options: .inverse)
        drawPulses(model.backRuns, in: &outside, time: time)

        // Behind the glass (90 % opaque): only a tenth shows through.
        var inside = context
        inside.clip(to: model.glass)
        inside.opacity = 0.1
        drawPulses(model.backRuns, in: &inside, time: time)
    }

    // 3
    static func drawTowerAndFront(in context: inout GraphicsContext, size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        let model = HemeTowerModel.shared
        fit(&context, size: size)

        // The podium slab (its top and bottom edge) ...
        context.fill(model.podium, with: .color(Color(red: 0.082, green: 0.082, blue: 0.106)))
        context.stroke(model.podium, with: .color(Color.white.opacity(0.35)), lineWidth: 0.8)
        // ... the dark glass lobby under it, and its columns.
        context.fill(model.lobby, with: .color(Color(red: 0.165, green: 0.169, blue: 0.200).opacity(0.8)))
        context.stroke(model.columns, with: .color(Color.white.opacity(0.45)), lineWidth: 1.6)

        // The glass: a faint gradient, lighter on the left (board: #4A4C58 -> #23242C -> #111117).
        let box = model.glassBounds
        var glass = context
        glass.opacity = 0.9
        glass.fill(model.glass,
                   with: .linearGradient(Gradient(stops: [
                        .init(color: Color(red: 0.290, green: 0.298, blue: 0.345), location: 0),
                        .init(color: Color(red: 0.137, green: 0.141, blue: 0.173), location: 0.5),
                        .init(color: Color(red: 0.067, green: 0.067, blue: 0.090), location: 1)
                   ]),
                   startPoint: CGPoint(x: box.minX, y: box.minY),
                   endPoint: CGPoint(x: box.maxX, y: box.minY + box.height * 0.25)))

        // Floor plates seen through the glass, the curtain-wall mullions, then the near edges.
        context.stroke(model.rimsBack, with: .color(Color.white.opacity(0.10)), lineWidth: 0.7)
        context.stroke(model.mullions, with: .color(Color.white.opacity(0.06)), lineWidth: 0.6)
        context.stroke(model.rimsFront,
                       with: .color(Color(red: 0.925, green: 0.929, blue: 0.961).opacity(0.62)),
                       lineWidth: 1)
        context.stroke(model.edges, with: .color(Color.white.opacity(0.5)), lineWidth: 1)

        // The roof.
        context.fill(model.cap, with: .color(Color(red: 0.204, green: 0.208, blue: 0.247).opacity(0.9)))
        context.stroke(model.cap, with: .color(Color.white.opacity(0.7)), lineWidth: 1.2)

        // The streamlines in front of the tower.
        drawBaseLines(model.frontRuns, in: &context)

        // The two dotted lines that go straight through the glass.
        let dotted = StrokeStyle(lineWidth: 1.2, dash: [2, 5])
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 3))
            for run in model.throughRuns {
                layer.stroke(run.path, with: .color(run.color.opacity(run.opacity)), style: dotted)
            }
        }
        for run in model.throughRuns {
            context.stroke(run.path, with: .color(run.color.opacity(run.opacity)), style: dotted)
        }
    }

    // 4
    static func drawFrontPulses(in context: inout GraphicsContext, size: CGSize, time: Double) {
        guard size.width > 1, size.height > 1 else { return }
        let model = HemeTowerModel.shared
        fit(&context, size: size)
        drawPulses(model.frontRuns, in: &context, time: time)
        drawPulses(model.throughRuns, in: &context, time: time)
    }

    // 5
    static func drawFades(in context: inout GraphicsContext, size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        let s = fit(&context, size: size)
        // How far the canvas reaches past the box, in box points.
        let extraX = (size.width / s - refWidth) / 2 + 2
        let extraY = (size.height / s - refHeight) / 2 + 2
        let left = -extraX
        let width = refWidth + extraX * 2

        // Top: solid above the box, then 90 pt fading out.
        if extraY > 2 {
            context.fill(Path(CGRect(x: left, y: -extraY, width: width, height: extraY)), with: .color(background))
        }
        context.fill(Path(CGRect(x: left, y: 0, width: width, height: 90)),
                     with: .linearGradient(Gradient(colors: [background, background.opacity(0)]),
                                           startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: 90)))

        // Bottom: the last 200 pt fade in, fully black by 80 % of the way, solid below the box.
        context.fill(Path(CGRect(x: left, y: refHeight - 200, width: width, height: 200)),
                     with: .linearGradient(Gradient(stops: [
                        .init(color: background.opacity(0), location: 0),
                        .init(color: background, location: 0.8),
                        .init(color: background, location: 1)
                     ]),
                     startPoint: CGPoint(x: 0, y: refHeight - 200), endPoint: CGPoint(x: 0, y: refHeight)))
        if extraY > 2 {
            context.fill(Path(CGRect(x: left, y: refHeight, width: width, height: extraY)), with: .color(background))
        }
    }

    // MARK: helpers

    /// A line with a soft glow (the board's blur 3 merged under the sharp line).
    static func drawBaseLines(_ runs: [HemeTowerRun], in context: inout GraphicsContext) {
        let style = StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round)
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 3))
            for run in runs {
                layer.stroke(run.path, with: .color(run.color.opacity(run.opacity)), style: style)
            }
        }
        for run in runs {
            context.stroke(run.path, with: .color(run.color.opacity(run.opacity)), style: style)
        }
    }

    /// The bright dashes that travel along each line. Only the dash phase changes per frame.
    static func drawPulses(_ runs: [HemeTowerRun], in context: inout GraphicsContext, time: Double) {
        for run in runs {
            let period = Double(run.dashOn + run.dashOff)
            guard period > 0 else { continue }
            let travel = (time + run.delay) * pulseSpeed
            // A positive phase that falls as time goes on moves the dashes forward along the line.
            let phase = period - travel.truncatingRemainder(dividingBy: period)
            let style = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round,
                                    dash: [run.dashOn, run.dashOff], dashPhase: CGFloat(phase))
            context.stroke(run.path, with: .color(run.pulseColor.opacity(0.9)), style: style)
        }
    }
}

// MARK: - The 3D model (built once)

/// One piece of a streamline, already projected to the board's 2D box.
private struct HemeTowerRun {
    let path: Path
    let color: Color
    let opacity: Double
    let pulseColor: Color
    let dashOn: CGFloat
    let dashOff: CGFloat
    /// Seconds: staggers the pulses so they do not all move in step.
    let delay: Double
}

/// The fixed camera and the tower, and every path, projected once.
private struct HemeTowerModel {
    static let shared = HemeTowerModel()

    // Camera, fitted to the board's drawing of the tower (board box: 440 x 640 pt).
    // World units: the tower's half-length is 1, its height 3.15; y is up, the ground is y = -0.3.
    private static let distance = 6.49      // camera distance from the tower's axis
    private static let eye = 0.816          // camera height (about floor 9 of 34: it looks up)
    private static let pitch = 0.05         // radians, tilted up a little
    private static let focal = 778.0        // pt per unit at depth 1
    private static let centreX = 232.7      // where the camera's axis lands in the box
    private static let centreY = 356.0

    // The tower: an ellipse in plan (half-axes 1 and 0.22), turned 51 degrees, 34 floors,
    // twisting very slightly (-0.03 rad from bottom to top).
    private static let minor = 0.22
    private static let turn = 0.892
    private static let height = 3.154
    private static let twist = -0.03
    private static let floors = 34
    private static let segments = 96
    private static let ground = -0.3
    private static let slabBottom = -0.055

    let grid: Path
    let podium: Path
    let lobby: Path
    let columns: Path
    let glass: Path
    let glassBounds: CGRect
    let rimsBack: Path
    let rimsFront: Path
    let mullions: Path
    let edges: Path
    let cap: Path
    let backRuns: [HemeTowerRun]
    let frontRuns: [HemeTowerRun]
    let throughRuns: [HemeTowerRun]

    private struct V3 {
        var x: Double
        var y: Double
        var z: Double
    }

    // MARK: projection

    /// Camera space: (right, up, depth). Depth grows away from the camera.
    private static func cameraSpace(_ p: V3) -> V3 {
        let cp = cos(pitch), sp = sin(pitch)
        let rx = p.x, ry = p.y - eye, rz = p.z - distance
        return V3(x: rx, y: ry * cp + rz * sp, z: ry * sp - rz * cp)
    }

    private static func project(_ p: V3) -> CGPoint {
        let c = cameraSpace(p)
        let depth = max(0.05, c.z)
        return CGPoint(x: centreX + focal * c.x / depth, y: centreY - focal * c.y / depth)
    }

    /// The height whose point at lateral depth `z` lands at `boardY` in the box (used to place
    /// the streamlines at the same heights as on the board).
    private static func heightFor(boardY: Double, z: Double) -> Double {
        let cp = cos(pitch), sp = sin(pitch)
        let k = (centreY - boardY) / focal
        let rz = z - distance
        return eye - rz * (sp + k * cp) / (cp - k * sp)
    }

    // MARK: the tower's plan

    /// A point on the tower's outline at angle t, height y, scaled (1 = the tower's own glass).
    private static func plan(_ t: Double, _ y: Double, _ scale: Double = 1) -> V3 {
        let ang = turn + twist * (y / height)
        let ca = cos(ang), sa = sin(ang)
        let ex = scale * cos(t), ez = scale * minor * sin(t)
        return V3(x: ex * ca - ez * sa, y: y, z: ex * sa + ez * ca)
    }

    /// Does the outline at angle t face the camera?
    private static func facesCamera(_ t: Double, _ y: Double) -> Bool {
        let ang = turn + twist * (y / height)
        let ca = cos(ang), sa = sin(ang)
        let nx = minor * cos(t), nz = sin(t)
        let wx = nx * ca - nz * sa, wz = nx * sa + nz * ca
        let p = plan(t, y)
        return wx * (0 - p.x) + wz * (distance - p.z) > 0
    }

    private static func angle(_ k: Int) -> Double {
        Double(k) * 2 * Double.pi / Double(segments)
    }

    private static func ring(_ y: Double, _ scale: Double) -> Path {
        var path = Path()
        for k in 0..<segments {
            let pt = project(plan(angle(k), y, scale))
            if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }

    // MARK: build

    private init() {
        let m = HemeTowerModel.self
        let n = m.segments

        // Ground grid.
        var grid = Path()
        for i in -6...6 {
            let d = Double(i) * 0.6
            grid.move(to: m.project(V3(x: d, y: m.ground, z: -3.0)))
            grid.addLine(to: m.project(V3(x: d, y: m.ground, z: 4.5)))
            grid.move(to: m.project(V3(x: -4.0, y: m.ground, z: d)))
            grid.addLine(to: m.project(V3(x: 4.0, y: m.ground, z: d)))
        }
        self.grid = grid

        // Podium slab: its top and bottom edge.
        var podium = m.ring(0, 1.28)
        podium.addPath(m.ring(m.slabBottom, 1.28))
        self.podium = podium

        // Lobby: the near faces of a smaller ellipse under the slab.
        var lobby = Path()
        for k in 0..<n {
            let t0 = m.angle(k), t1 = m.angle(k + 1)
            guard m.facesCamera((t0 + t1) / 2, 0) else { continue }
            let a = m.plan(t0, 0, 0.82), b = m.plan(t1, 0, 0.82)
            lobby.move(to: m.project(V3(x: a.x, y: m.ground, z: a.z)))
            lobby.addLine(to: m.project(V3(x: b.x, y: m.ground, z: b.z)))
            lobby.addLine(to: m.project(V3(x: b.x, y: m.slabBottom, z: b.z)))
            lobby.addLine(to: m.project(V3(x: a.x, y: m.slabBottom, z: a.z)))
            lobby.closeSubpath()
        }
        self.lobby = lobby

        // Columns round the edge of the slab.
        var columns = Path()
        for k in 0..<14 {
            let t = Double(k) * 2 * Double.pi / 14
            guard m.facesCamera(t, 0) else { continue }
            let p = m.plan(t, 0, 1.15)
            columns.move(to: m.project(V3(x: p.x, y: m.slabBottom, z: p.z)))
            columns.addLine(to: m.project(V3(x: p.x, y: m.ground, z: p.z)))
        }
        self.columns = columns

        // Glass: the near faces of the tower, one quad per segment (all wound the same way,
        // so together they fill the tower's outline).
        var glass = Path()
        var leftmost = CGPoint(x: 10_000, y: 0), leftmostTop = CGPoint.zero
        var rightmost = CGPoint(x: -10_000, y: 0), rightmostTop = CGPoint.zero
        for k in 0..<n {
            let t0 = m.angle(k), t1 = m.angle(k + 1)
            guard m.facesCamera((t0 + t1) / 2, m.height / 2) else { continue }
            let a0 = m.project(m.plan(t0, 0)), b0 = m.project(m.plan(t1, 0))
            let b1 = m.project(m.plan(t1, m.height)), a1 = m.project(m.plan(t0, m.height))
            glass.move(to: a0)
            glass.addLine(to: b0)
            glass.addLine(to: b1)
            glass.addLine(to: a1)
            glass.closeSubpath()
            for (bottom, top) in [(a0, a1), (b0, b1)] {
                if bottom.x < leftmost.x { leftmost = bottom; leftmostTop = top }
                if bottom.x > rightmost.x { rightmost = bottom; rightmostTop = top }
            }
        }
        self.glass = glass
        self.glassBounds = glass.boundingRect

        // The two outline edges, from the bottom to the top.
        var edges = Path()
        edges.move(to: leftmost)
        edges.addLine(to: leftmostTop)
        edges.move(to: rightmost)
        edges.addLine(to: rightmostTop)
        self.edges = edges

        // Floor plates: the near half of each rim bright, the far half faint.
        var rimsFront = Path()
        var rimsBack = Path()
        for j in 0...m.floors {
            let y = m.height * Double(j) / Double(m.floors)
            var runFacing: Bool? = nil
            var run: [CGPoint] = []
            for k in 0...n {
                let t = m.angle(k % n)
                let facing = m.facesCamera(t, y)
                let pt = m.project(m.plan(t, y))
                if facing != runFacing {
                    if let f = runFacing, run.count > 1 {
                        run.append(pt)                       // join the two halves without a gap
                        if f { rimsFront.addLines(run) } else { rimsBack.addLines(run) }
                    }
                    run = [pt]
                    runFacing = facing
                } else {
                    run.append(pt)
                }
            }
            if let f = runFacing, run.count > 1 {
                if f { rimsFront.addLines(run) } else { rimsBack.addLines(run) }
            }
        }
        self.rimsFront = rimsFront
        self.rimsBack = rimsBack

        // Curtain-wall mullions on the near side (they follow the slight twist).
        var mullions = Path()
        for k in stride(from: 0, to: n, by: 4) {
            let t = m.angle(k)
            guard m.facesCamera(t, m.height / 2) else { continue }
            var pts: [CGPoint] = []
            for i in 0...5 {
                pts.append(m.project(m.plan(t, m.height * Double(i) / 5)))
            }
            mullions.addLines(pts)
        }
        self.mullions = mullions

        // The roof outline.
        self.cap = m.ring(m.height, 1)

        // Streamlines: 7 heights (grey at the bottom to white at the top), at each one a line
        // that passes behind the tower and one that passes in front, both bending round it.
        let flowAngle = 0.2
        let fx = cos(flowAngle), fz = sin(flowAngle)        // the wind's direction (plan)
        let lx = -fz, lz = fx                               // sideways, towards the camera
        let boardHeights: [Double] = [445, 395, 342, 293, 233, 182, 145]
        let shuffle: [Double] = [-2, 0, 2, -1, 1, -2, 0]
        var back: [HemeTowerRun] = []
        var front: [HemeTowerRun] = []
        var lineIndex = 0
        for level in 0..<boardHeights.count {
            let shade = Double(level) / Double(boardHeights.count - 1)
            let colour = hemeAirShade(shade)
            for passesInFront in [false, true] {
                let offset = (passesInFront ? 1.25 : -0.45) + 0.04 * shuffle[level]
                let target = boardHeights[level] + (passesInFront ? 8 : 0)
                let h = m.heightFor(boardY: target, z: lz * offset)
                let delay = Double(lineIndex) * 0.37
                lineIndex += 1

                // Sample the line in 3D, and note for each point whether it is behind the tower.
                var pts: [CGPoint] = []
                var behind: [Bool] = []
                let count = 200
                for i in 0...count {
                    let s = -6.0 + 12.0 * Double(i) / Double(count)
                    let bend = 1.05 * 1.05 * offset / (s * s + offset * offset)   // flow round a post
                    let lat = offset + bend * 0.5
                    let y = h + 0.05 * sin(1.1 * s + Double(level) * 1.3)
                    let p = V3(x: fx * s + lx * lat, y: y, z: fz * s + lz * lat)
                    let depth = m.cameraSpace(p).z
                    guard depth > 0.1 else { continue }
                    let axisDepth = m.cameraSpace(V3(x: 0, y: y, z: 0)).z
                    pts.append(m.project(p))
                    behind.append(depth > axisDepth)
                }

                // Split it into pieces in front of / behind the tower.
                var start = 0
                while start < pts.count {
                    var end = start
                    while end + 1 < pts.count && behind[end + 1] == behind[start] { end += 1 }
                    // share the joining point so the pieces meet
                    let last = min(end + 1, pts.count - 1)
                    if last > start {
                        var path = Path()
                        path.addLines(Array(pts[start...last]))
                        let isBehind = behind[start]
                        let opacity: Double
                        if isBehind {
                            opacity = level < 4 ? 0.60 : 0.66     // never fades into the black
                        } else {
                            opacity = level < 4 ? 0.68 : 0.80
                        }
                        let run = HemeTowerRun(path: path, color: colour, opacity: opacity, pulseColor: colour,
                                               dashOn: 10, dashOff: 70, delay: delay)
                        if isBehind { back.append(run) } else { front.append(run) }
                    }
                    start = end + 1
                }
            }
        }
        self.backRuns = back
        self.frontRuns = front

        // Two dotted lines straight through the tower, each with a white pulse.
        var through: [HemeTowerRun] = []
        let throughLines: [(Double, Double)] = [(372, 0.28), (258, 0.64)]
        for (i, line) in throughLines.enumerated() {
            let h = m.heightFor(boardY: line.0, z: 0)
            var path = Path()
            var started = false
            for k in 0...110 {
                let s = -6.0 + 12.0 * Double(k) / 110.0
                let p = V3(x: fx * s, y: h + 0.02 * sin(s), z: fz * s)
                guard m.cameraSpace(p).z > 0.1 else { continue }
                let pt = m.project(p)
                if started { path.addLine(to: pt) } else { path.move(to: pt); started = true }
            }
            through.append(HemeTowerRun(path: path, color: hemeAirShade(line.1), opacity: 0.75,
                                        pulseColor: Color.white, dashOn: 14, dashOff: 90,
                                        delay: 0.9 + Double(i) * 1.1))
        }
        self.throughRuns = through
    }
}

/// The airflow whites: 0 = Theme.airGrey (#8C8C94) ... 1 = Theme.airWhite (#F6F6FE).
private func hemeAirShade(_ t: Double) -> Color {
    let t = max(0, min(1, t))
    let grey = (r: 0.549, g: 0.549, b: 0.580)
    let white = (r: 0.965, g: 0.965, b: 0.996)
    return Color(red: grey.r + (white.r - grey.r) * t,
                 green: grey.g + (white.g - grey.g) * t,
                 blue: grey.b + (white.b - grey.b) * t)
}
