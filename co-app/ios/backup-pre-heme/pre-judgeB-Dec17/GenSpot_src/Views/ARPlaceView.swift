import SwiftUI
import Combine
#if !targetEnvironment(simulator)
import ARKit
import RealityKit
#endif

// MARK: - The big idea (read this first)
//
// The house plan (state.house) lives in "plan" coordinates: metres, seen from above,
// x to the right and y down the screen. The AR camera lives in its own "world"
// coordinates: metres too, but its origin and compass direction are wherever the phone
// happened to be when the AR session started. So the two maps don't line up.
//
// To line them up we only need TWO numbers and ONE turn:
//   1. a shared point  -> the user marks a house corner on the ground (point A in AR)
//                          and we know where that corner is on the plan (point C).
//   2. a shared direction -> the user marks a second point along the same wall (point B).
//                          The arrow A->B in AR must point the same way as the wall on the plan.
// The angle between those two arrows is how much we must turn the AR map to fit the plan.
// After that, any AR point P becomes a plan point with:
//      plan = C + rotate(angle) * (P - A)
// Both maps use metres, so there is no stretching. Up/down (AR y) is ignored: we only
// care about the ground, seen from above (AR x -> plan x, AR z -> plan y).

/// Which corner of the house the user is standing at, as a corner of the PLAN: "south" = the bottom
/// of the plan screen. For a scanned plan the top is not really north, so the screen shows
/// label(in:): the corner's real compass direction when north is known, else its place on the plan.
enum HouseCorner: String, CaseIterable, Identifiable {
    case southWest = "South-west"
    case southEast = "South-east"
    case northEast = "North-east"
    case northWest = "North-west"
    var id: String { rawValue }

    /// From the middle of the plan toward this corner (x right, y down).
    var planDirection: CGVector {
        switch self {
        case .southWest: return CGVector(dx: -1, dy: 1)
        case .southEast: return CGVector(dx: 1, dy: 1)
        case .northEast: return CGVector(dx: 1, dy: -1)
        case .northWest: return CGVector(dx: -1, dy: -1)
        }
    }

    /// "North-east" when the plan's north is known; "Bottom-left of the plan" when it isn't.
    func label(in house: HouseModel?) -> String {
        guard let house else { return rawValue }
        if let word = house.compassWord(forPlanDirection: planDirection) { return upperFirst(word) }
        return upperFirst(HouseModel.planSideWord(planDirection)) + " of the plan"
    }
}

/// "north-east" -> "North-east".
private func upperFirst(_ s: String) -> String {
    s.prefix(1).uppercased() + s.dropFirst()
}

/// Which wall, touching that corner, the user walks along for the second mark.
enum CornerWall: String, CaseIterable, Identifiable {
    case southOrNorth   // the wall that runs left-right on the plan
    case eastOrWest     // the wall that runs up-down on the plan
    var id: String { rawValue }

    /// The wall's name as the user sees it: its real compass direction when the plan's north is known
    /// ("South-east wall"), else its side of the plan ("Bottom wall of the plan").
    func label(for corner: HouseCorner, in house: HouseModel?) -> String {
        guard let house else { return label(for: corner) }
        let onLeft = (corner == .southWest || corner == .northWest)
        let onBottom = (corner == .southWest || corner == .southEast)
        let outward = self == .southOrNorth
            ? CGVector(dx: 0, dy: onBottom ? 1 : -1)
            : CGVector(dx: onLeft ? -1 : 1, dy: 0)
        if let word = house.compassWord(forPlanDirection: outward) { return upperFirst(word) + " wall" }
        return upperFirst(HouseModel.planSideWord(outward)) + " wall of the plan"
    }

    /// The wall's name on the plan, counting the top of the plan as north.
    func label(for corner: HouseCorner) -> String {
        switch (self, corner) {
        case (.southOrNorth, .southWest), (.southOrNorth, .southEast): return "South wall"
        case (.southOrNorth, _): return "North wall"
        case (.eastOrWest, .southWest), (.eastOrWest, .northWest): return "West wall"
        case (.eastOrWest, _): return "East wall"
        }
    }
}

/// The 2D "turn + slide" that takes AR ground points to plan points (and back).
struct PlanAlignment {
    let arOrigin: SIMD2<Double>   // point A in AR, as (world x, world z)
    let planOrigin: CGPoint       // point C on the plan
    let angle: Double             // radians to turn AR arrows so they match the plan

    /// AR world point -> plan point.
    func toPlan(_ w: SIMD3<Float>) -> CGPoint {
        let dx = Double(w.x) - arOrigin.x
        let dz = Double(w.z) - arOrigin.y
        let c = cos(angle), s = sin(angle)
        return CGPoint(x: Double(planOrigin.x) + c * dx - s * dz,
                       y: Double(planOrigin.y) + s * dx + c * dz)
    }

    /// Plan point -> AR world point at ground height y (the same turn, backwards).
    func toWorld(_ p: CGPoint, groundY: Float) -> SIMD3<Float> {
        let dx = Double(p.x - planOrigin.x)
        let dy = Double(p.y - planOrigin.y)
        let c = cos(angle), s = sin(angle)
        return SIMD3<Float>(Float(arOrigin.x + c * dx + s * dy),
                            groundY,
                            Float(arOrigin.y - s * dx + c * dy))
    }

    /// Plan direction -> AR direction (x, z). Used to face labels away from the house.
    func directionToWorld(_ v: CGVector) -> SIMD2<Float> {
        let c = cos(angle), s = sin(angle)
        return SIMD2<Float>(Float(c * v.dx + s * v.dy), Float(-s * v.dx + c * v.dy))
    }

    /// Builds the alignment from the two AR marks (A, B) and the plan corner + wall direction.
    static func make(arA: SIMD3<Float>, arB: SIMD3<Float>, planCorner: CGPoint, planWallDir: CGVector) -> PlanAlignment {
        let ux = Double(arB.x - arA.x), uz = Double(arB.z - arA.z)
        // angle of the plan wall minus angle of the AR arrow = how far to turn
        let angle: Double = Double(atan2(planWallDir.dy, planWallDir.dx)) - atan2(uz, ux)
        return PlanAlignment(arOrigin: SIMD2<Double>(Double(arA.x), Double(arA.z)),
                             planOrigin: planCorner, angle: angle)
    }
}

/// Finds the plan corner + wall direction the user picked.
/// Starts from the corner of the house's bounding box, then snaps to the closest real
/// outside-wall end so L-shaped houses still work.
enum CornerFinder {
    static func find(house: HouseModel, corner: HouseCorner, wall: CornerWall) -> (point: CGPoint, dir: CGVector) {
        let b = house.bounds
        let boxCorner: CGPoint
        switch corner {
        case .southWest: boxCorner = CGPoint(x: b.minX, y: b.maxY)
        case .southEast: boxCorner = CGPoint(x: b.maxX, y: b.maxY)
        case .northEast: boxCorner = CGPoint(x: b.maxX, y: b.minY)
        case .northWest: boxCorner = CGPoint(x: b.minX, y: b.minY)
        }
        // the "ideal" direction: from the corner along the chosen wall, toward the rest of the house
        let onLeft = (corner == .southWest || corner == .northWest)
        let onBottom = (corner == .southWest || corner == .southEast)
        let ideal: CGVector = wall == .southOrNorth
            ? CGVector(dx: onLeft ? 1 : -1, dy: 0)
            : CGVector(dx: 0, dy: onBottom ? -1 : 1)

        func dist(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }

        // 1. snap to the nearest end of an outside wall (if one is within 2 m)
        let outside = house.walls.filter { $0.isExterior }
        let ends = outside.flatMap { [$0.start, $0.end] }
        var point = boxCorner
        if let nearest = ends.min(by: { dist($0, boxCorner) < dist($1, boxCorner) }),
           dist(nearest, boxCorner) < 2.0 {
            point = nearest
        }

        // 2. use the real wall that leaves this corner closest to the ideal direction
        var dir = ideal
        var bestDot = 0.7   // must be within about 45 degrees of the ideal direction
        for w in outside {
            for (from, to) in [(w.start, w.end), (w.end, w.start)] where dist(from, point) < 0.3 {
                let len = dist(from, to)
                guard len > 0.3 else { continue }
                let d = CGVector(dx: (to.x - from.x) / len, dy: (to.y - from.y) / len)
                let dot = d.dx * ideal.dx + d.dy * ideal.dy
                if dot > bestDot { bestDot = dot; dir = d }
            }
        }
        return (point, dir)
    }
}

// MARK: - The screen

/// Stand in the yard, line the AR camera up with the house, then tap where the generator goes.
struct ARPlaceView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
#if targetEnvironment(simulator)
            noARCard
#else
            if ARWorldTrackingConfiguration.isSupported {
                ARPlaceContent(onDone: done)
            } else {
                noARCard
            }
#endif
        }
        .preferredColorScheme(.dark)
    }

    private func done() {
        state.step = .place
        dismiss()
    }

    /// No AR here (the Simulator, or an iPhone without world tracking): say so, and one way out.
    private var noARCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            ScreenTitle(title: "AR needs a real iPhone", caption: "BEST WITH LIDAR")
            Text("Drag the generator on the Place screen instead.")
                .font(.gsBody)
                .foregroundStyle(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            AlarmReminder()
            GlowButton(title: "Done", systemImage: "checkmark", showsArrow: false, action: done)
        }
        .padding(Theme.Space.xl)
        .background(alignment: .top) {
            TopGlow().ignoresSafeArea()
        }
    }
}

#if !targetEnvironment(simulator)

/// What the user is doing right now.
enum ARPlacePhase {
    case markCorner      // tap "Mark house corner"
    case markAlong       // tap "Mark along wall"
    case aligned         // the plan is lined up; tap "Place generator here"
}

/// The camera, the buttons and the readouts. Heme v2 layout (board frame "Place-AR"):
/// tags top left, the live distance big at top right, the step's instruction, one glowing
/// action, then Re-align and Done along the bottom.
private struct ARPlaceContent: View {
    @EnvironmentObject var state: AppState
    @StateObject private var ar = ARPlaceController()
    let onDone: () -> Void

    var body: some View {
        ZStack {
            ARCameraView(controller: ar)
                .ignoresSafeArea()

            // A soft dark fade behind the bottom controls, so the words stay readable on a
            // bright camera picture. It never catches touches.
            VStack {
                Spacer()
                LinearGradient(colors: [Color.clear, Color.black.opacity(0.6)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 320)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            crosshair

            VStack(spacing: Theme.Space.sm + 2) {
                topBar
                Spacer()
                controls
            }
            .padding(.horizontal, Theme.Space.xl)
            .padding(.top, Theme.Space.xs)
            .padding(.bottom, Theme.Space.sm)
        }
        .onAppear { ar.state = state }
        // runPrediction() works the answer out off the main thread, so right after "Place generator
        // here" the prediction is only the stand-in (no green). Redraw the green spots when the
        // real answer arrives.
        .onChange(of: state.isPredicting) { _, busy in
            if !busy { ar.predictionArrived() }
        }
    }

    // a small glowing ring in the middle of the screen: whatever is under it gets marked
    private var crosshair: some View {
        ZStack {
            Circle().stroke(Theme.amber.opacity(0.9), lineWidth: 1.5).frame(width: 34, height: 34)
            Circle().fill(Theme.amber).frame(width: 5, height: 5)
        }
        .shadow(color: Theme.amber.opacity(0.8), radius: 8)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var topBar: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Tag(text: ar.hasGround ? "GROUND FOUND" : "LOOKING FOR GROUND…",
                    color: ar.hasGround ? Theme.lowCO : Theme.amber)
                if ar.phase == .aligned {
                    Tag(text: "Never closer than 20 ft", color: Theme.amber)
                }
            }
            Spacer()
            if let d = ar.liveHouseDistance {
                // measured to the house outline, the distance the 3 ft and 20 ft rules use
                let cue = HouseDistanceCue(meters: d)
                let ft = HouseDistanceCue.feet(d)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(ft) ft")
                        .font(.custom(HemeFonts.semibold, size: 30, relativeTo: .title))
                        .foregroundStyle(cue.color)
                        .shadow(color: cue.color.opacity(0.7), radius: 10)
                    Text(cue == .tooClose ? "from house · under 3 ft"
                         : (cue == .under20ft ? "from house · under 20 ft" : "from house"))
                        .font(.gsTag)
                        .foregroundStyle(Theme.dim)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(cue == .tooClose
                    ? "\(ft) feet from the house. Under 3 feet: High risk."
                    : (cue == .under20ft
                        ? "\(ft) feet from the house. Under the 20 foot minimum."
                        : "\(ft) feet from the house.")))
            }
        }
    }

    private var controls: some View {
        VStack(spacing: Theme.Space.sm + 2) {
            // what to do now (it changes with each step)
            Text(ar.message)
                .font(.gsCaption)
                .foregroundStyle(Color.white.opacity(0.85))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .shadow(color: Color.black.opacity(0.8), radius: 4)
                .frame(maxWidth: .infinity)

            AlarmReminder()
                .shadow(color: Color.black.opacity(0.8), radius: 4)

            if ar.phase != .aligned {
                // pick the corner you are standing at and the wall you will walk along
                HStack {
                    Picker("Corner", selection: $ar.corner) {
                        ForEach(HouseCorner.allCases) { Text($0.label(in: state.house)).tag($0) }
                    }
                    Spacer()
                    Picker("Wall", selection: $ar.wall) {
                        ForEach(CornerWall.allCases) { Text($0.label(for: ar.corner, in: state.house)).tag($0) }
                    }
                }
                .font(.caption)
                .tint(Theme.amber)
            }

            switch ar.phase {
            case .markCorner:
                GlowButton(title: "Mark house corner", color: Theme.amber) {
                    ar.markCorner()
                }
            case .markAlong:
                GlowButton(title: "Mark along wall", color: Theme.amber) {
                    ar.markAlong()
                }
            case .aligned:
                GlowButton(title: "Place generator here", color: Theme.ember) {
                    ar.placeGenerator()
                }
            }

            HStack(spacing: Theme.Space.sm + 2) {
                Button {
                    ar.restartAlignment()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.footnote)
                        Text("Re-align")
                    }
                    .font(.custom(HemeFonts.regular, size: 15, relativeTo: .subheadline))
                    .foregroundStyle(Theme.dim)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityHint(Text("Starts the corner marks again"))

                Button(action: onDone) {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 15, weight: .light))
                        Text("Done")
                            .tracking(1)
                    }
                    .font(.custom(HemeFonts.regular, size: 17, relativeTo: .body))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityHint(Text("Goes back to Place"))
            }
        }
    }
}

// MARK: - The AR camera (RealityKit's ARView inside SwiftUI)

private struct ARCameraView: UIViewRepresentable {
    let controller: ARPlaceController

    func makeUIView(context: Context) -> ARView {
        // we set up the AR session ourselves so we can switch on what we need
        let view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)

        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal]                    // find the ground
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh                   // LiDAR mesh: better aiming at the ground
        }
        config.environmentTexturing = .none
        view.session.run(config)

        controller.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {}

    static func dismantleUIView(_ uiView: ARView, coordinator: ()) {
        uiView.session.pause()   // stop the camera when the screen closes
    }
}

// MARK: - The brains: marks, alignment, placement and the glowing overlay

@MainActor
final class ARPlaceController: ObservableObject {
    @Published var phase: ARPlacePhase = .markCorner
    @Published var corner: HouseCorner = .southWest
    @Published var wall: CornerWall = .southOrNorth
    @Published var hasGround = false
    /// Metres from the aimed spot to the house outline (nil until aligned and aiming at ground).
    @Published var liveHouseDistance: Double?
    @Published var message = "Stand outside. Aim the ring at the bottom of a house corner, where the wall meets the ground, then tap Mark house corner."

    weak var state: AppState?

    private weak var arView: ARView?
    private var updateSubscription: Cancellable?
    private var timeSinceLastCheck: Double = 0

    private var cornerMark: SIMD3<Float>?
    private var alignment: PlanAlignment?
    private var groundY: Float = 0

    // things drawn in AR
    private let rootAnchor = AnchorEntity(world: SIMD3<Float>(0, 0, 0))
    private let overlayLayer = Entity()        // the 20 ft line, its labels and the opening dots
    private let zoneLayer = Entity()           // soft green "Lower risk" spots
    private var reticle: ModelEntity?          // follows the aim point on the ground
    private var aimLine: ModelEntity?          // aim point -> nearest point of the house outline (live)
    private var generatorMarker = Entity()     // the placed generator
    private var generatorLine: ModelEntity?    // placed generator -> nearest point of the house outline
    private var markEntities: [Entity] = []    // little pins for the two alignment marks

    func attach(to view: ARView) {
        arView = view
        view.scene.addAnchor(rootAnchor)
        rootAnchor.addChild(overlayLayer)
        rootAnchor.addChild(zoneLayer)
        rootAnchor.addChild(generatorMarker)

        // aim reticle: two flat discs, a faint big one under a bright small one = "glow"
        let r = ModelEntity(mesh: Self.disc(radius: 0.12), materials: [Self.glow(UIColor(Theme.amber), 0.9)])
        let halo = ModelEntity(mesh: Self.disc(radius: 0.25), materials: [Self.glow(UIColor(Theme.amber), 0.25)])
        halo.position.y = -0.002
        r.addChild(halo)
        r.isEnabled = false
        rootAnchor.addChild(r)
        reticle = r

        let line = Self.lineEntity(color: UIColor(Theme.ice))
        line.isEnabled = false
        rootAnchor.addChild(line)
        aimLine = line

        // check the aim point about 10 times a second (every frame is more than we need)
        // Task { @MainActor in } is always safe, even if RealityKit ever calls this off the main thread.
        updateSubscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            let dt = event.deltaTime
            Task { @MainActor in
                guard let self else { return }
                self.timeSinceLastCheck += dt
                if self.timeSinceLastCheck >= 0.1 {
                    self.timeSinceLastCheck = 0
                    self.updateAim()
                }
            }
        }
    }

    // MARK: Buttons

    func markCorner() {
        guard let hit = groundHitAtCentre() else {
            message = "Can't see the ground there yet. Move the phone slowly side to side, then try again."
            return
        }
        cornerMark = hit
        groundY = hit.y
        addMarkPin(at: hit)
        phase = .markAlong
        message = "Now walk a few steps along the \(wall.label(for: corner, in: state?.house).lowercased()) and aim at its bottom edge, then tap Mark along wall."
    }

    func markAlong() {
        guard let a = cornerMark, let state else { return }
        guard let b = groundHitAtCentre() else {
            message = "Can't see the ground there yet. Move the phone slowly, then try again."
            return
        }
        // the two marks must be far enough apart to give a good direction
        let apart = simd_distance(SIMD2<Float>(a.x, a.z), SIMD2<Float>(b.x, b.z))
        guard apart > 1.0 else {
            message = "Those marks are too close (\(String(format: "%.1f", apart)) m). Walk at least 2 m along the wall and try again."
            return
        }
        addMarkPin(at: b)
        let target = CornerFinder.find(house: state.house, corner: corner, wall: wall)
        alignment = PlanAlignment.make(arA: a, arB: b, planCorner: target.point, planWallDir: target.dir)
        phase = .aligned
        message = "Lined up. The dashed amber line is 20 ft from the house all the way around. Stand where it would go and aim at the ground."
        buildTwentyFootLine()
        buildZoneSpots()
    }

    func placeGenerator() {
        guard let alignment, let state else { return }
        guard let hit = groundHitAtCentre() else {
            message = "Can't see the ground there. Aim lower and try again."
            return
        }
        groundY = hit.y
        let p = alignment.toPlan(hit)

        // exhaust points straight away from the middle of the house
        let c = state.house.bounds
        let away = atan2(p.y - c.midY, p.x - c.midX)
        state.generator.position = p
        state.generator.exhaustAngle = away
        state.generatorPlaced = true        // even if it landed on the very same spot
        state.runPrediction()

        drawGenerator(at: hit, planPoint: p)
        buildZoneSpots()

        let outline = state.house.distanceToOutline(from: p)
        let ft = HouseDistanceCue.feet(outline)
        switch HouseDistanceCue(meters: outline) {
        case .tooClose:
            message = "Placed only \(ft) ft from the house: High risk. Never closer than 20 ft: move it farther out and place it again."
        case .under20ft:
            message = "Placed \(ft) ft from the house, under 20 ft. Never closer than 20 ft: move it farther out and place it again."
        case .clear:
            if state.house.nearestOpeningDistance(from: p) >= HouseModel.noOpeningDistance {
                message = "Placed \(ft) ft from the house. No opening is marked as leading outside yet, so the answer can only be a Warning. Label your doors and windows first."
            } else {
                message = "Placed \(ft) ft from the house. Tap Done to see the prediction on the plan."
            }
        }
    }

    /// The answer for the inputs on screen has arrived (AppState.isPredicting turned false):
    /// draw the green spots from it. Nothing to draw before the house is lined up.
    func predictionArrived() {
        guard alignment != nil else { return }
        buildZoneSpots()
    }

    func restartAlignment() {
        cornerMark = nil
        alignment = nil
        phase = .markCorner
        liveHouseDistance = nil
        markEntities.forEach { $0.removeFromParent() }
        markEntities = []
        Self.removeAllChildren(of: overlayLayer)
        Self.removeAllChildren(of: zoneLayer)
        Self.removeAllChildren(of: generatorMarker)
        generatorLine = nil
        aimLine?.isEnabled = false
        message = "Stand outside. Aim the ring at the bottom of a house corner, where the wall meets the ground, then tap Mark house corner."
    }

    // MARK: Aiming (runs ~10 times a second)

    private func updateAim() {
        guard let hit = groundHitAtCentre() else {
            hasGround = false
            reticle?.isEnabled = false
            aimLine?.isEnabled = false
            if phase == .aligned { liveHouseDistance = nil }
            return
        }
        hasGround = true
        reticle?.isEnabled = true
        reticle?.position = hit + SIMD3<Float>(0, 0.01, 0)   // a hair above the ground so it doesn't flicker

        guard let alignment, let state, let line = aimLine else { return }
        let p = alignment.toPlan(hit)
        let outline = state.house.distanceToOutline(from: p)
        liveHouseDistance = outline
        // the guide line runs to the nearest point of the house outline (the point the 3 ft and
        // 20 ft rules measure to, the same as the number at the top), coloured by that distance
        guard let o = Self.outlineGuideTarget(from: p, house: state.house) else {
            line.isEnabled = false
            return
        }

        let target = alignment.toWorld(o, groundY: hit.y)
        Self.stretch(line, from: hit, to: target)
        line.model?.materials = [Self.glow(UIColor(HouseDistanceCue(meters: outline).color), 0.9)]
        line.isEnabled = true
    }

    /// Shoots a ray from the middle of the screen and returns where it hits the ground.
    private func groundHitAtCentre() -> SIMD3<Float>? {
        guard let view = arView, view.bounds.width > 0 else { return nil }
        let centre = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        // .estimatedPlane uses detected planes and (on LiDAR phones) the scene mesh
        guard let result = view.raycast(from: centre, allowing: .estimatedPlane, alignment: .horizontal).first else {
            return nil
        }
        let t = result.worldTransform
        return SIMD3<Float>(t.columns.3.x, t.columns.3.y, t.columns.3.z)
    }

    /// Where a guide line from plan point `p` ends: the nearest point of the house outline box
    /// (HouseSceneBuilder.nearestOutlinePoint, the point distanceToOutline measures to). nil for an
    /// empty plan, or when `p` is on or inside the outline (no line to draw).
    static func outlineGuideTarget(from p: CGPoint, house: HouseModel) -> CGPoint? {
        guard let o = HouseSceneBuilder.nearestOutlinePoint(to: p, house: house) else { return nil }
        guard hypot(o.x - p.x, o.y - p.y) > 0.05 else { return nil }
        return o
    }

    // MARK: Drawing

    /// The 20 ft line on the ground: one dashed amber line 20 ft (CPSC) from the house OUTLINE all the
    /// way around (garage included; HouseModel.twentyFootRing), the distance the answer uses. A small
    /// dot still marks each window, door and vent, but the 20 ft is measured from the house, not from them.
    private func buildTwentyFootLine() {
        Self.removeAllChildren(of: overlayLayer)
        guard let alignment, let state else { return }
        let y = groundY + 0.015
        let lineColour = UIColor(Theme.amber)

        for o in state.house.outsideOpenings {
            // the opening itself: a small bright dot
            let dot = ModelEntity(mesh: Self.disc(radius: 0.15), materials: [Self.glow(UIColor(Theme.ember), 0.95)])
            dot.position = alignment.toWorld(o.position, groundY: y)
            overlayLayer.addChild(dot)
        }

        // the line, made of short flat dashes (one 1 m box, stretched to each dash's length)
        let dashMesh = MeshResource.generateBox(size: SIMD3<Float>(1, 0.004, 0.05))
        let dashMaterial = Self.glow(lineColour, 0.75)
        let dashes = HouseSceneBuilder.dashSegments(closed: state.house.twentyFootRing(), dash: 0.8, gap: 0.6)
        for (p0, p1) in dashes {
            let a = alignment.toWorld(p0, groundY: y)
            let b = alignment.toWorld(p1, groundY: y)
            let dx = b.x - a.x, dz = b.z - a.z
            let dash = ModelEntity(mesh: dashMesh, materials: [dashMaterial])
            dash.position = (a + b) / 2
            dash.scale = SIMD3<Float>(max(0.01, (dx * dx + dz * dz).squareRoot()), 1, 1)
            // turning around the up axis by angle t sends +x to (cos t, -sin t) in (x, z)
            dash.orientation = simd_quatf(angle: atan2(-dz, dx), axis: SIMD3<Float>(0, 1, 0))
            overlayLayer.addChild(dash)
        }

        // a standing label just outside the line in the middle of each side, facing the yard
        guard let box = state.house.twentyFootOutlineBox else { return }
        let r = CGFloat(SafetyRules.cpscFloorMeters + 0.3)
        let sides: [(CGPoint, CGVector)] = [
            (CGPoint(x: box.midX, y: box.minY - r), CGVector(dx: 0, dy: -1)),
            (CGPoint(x: box.maxX + r, y: box.midY), CGVector(dx: 1, dy: 0)),
            (CGPoint(x: box.midX, y: box.maxY + r), CGVector(dx: 0, dy: 1)),
            (CGPoint(x: box.minX - r, y: box.midY), CGVector(dx: -1, dy: 0)),
        ]
        let textMesh = MeshResource.generateText("Never closer than 20 ft",
                                                 extrusionDepth: 0.005,
                                                 font: .systemFont(ofSize: 0.18, weight: .semibold))
        for (spot, normal) in sides {
            let out = alignment.directionToWorld(normal)
            let outLen = max(0.0001, simd_length(out))
            let n = out / outLen
            let label = ModelEntity(mesh: textMesh, materials: [Self.glow(lineColour, 0.95)])
            let holder = Entity()
            holder.position = alignment.toWorld(spot, groundY: groundY + 0.065)
            // text faces +z; turn it so it faces the outward direction (toward someone in the yard)
            holder.orientation = simd_quatf(angle: atan2(n.x, n.y), axis: SIMD3<Float>(0, 1, 0))
            label.position.x = -textMesh.bounds.center.x   // centre the words on the spot
            holder.addChild(label)
            overlayLayer.addChild(holder)
        }
    }

    /// Soft green spots where the answer is "Lower risk". The whole spot stays 20 ft or more from the house outline.
    private func buildZoneSpots() {
        Self.removeAllChildren(of: zoneLayer)
        guard let alignment, let state, state.isModelAvailable, let prediction = state.prediction else { return }
        let material = Self.glow(UIColor(Theme.lowCO), 0.18)
        let floorM = SafetyRules.cpscFloorMeters
        var count = 0
        for cell in prediction.zone where cell.level == .lower {
            // The whole disc must stay at or beyond 20 ft from the house OUTLINE: shrink it, or skip it.
            let d = state.house.distanceToOutline(from: cell.center)
            // 1 m extra: AR alignment can drift, so green stays well clear of the 20 ft line.
            let r = min(0.5, d - floorM - 1.0)
            if r < 0.15 { continue }
            let spot = ModelEntity(mesh: Self.disc(radius: Float(r)), materials: [material])
            spot.position = alignment.toWorld(cell.center, groundY: groundY + 0.005)
            zoneLayer.addChild(spot)
            count += 1
            if count >= 600 { break }   // keep the phone fast
        }
    }

    /// The glowing ember disc at the generator, plus a fixed line to the nearest point of the house
    /// outline (the distance the 3 ft and 20 ft rules use).
    private func drawGenerator(at hit: SIMD3<Float>, planPoint p: CGPoint) {
        Self.removeAllChildren(of: generatorMarker)
        guard let alignment, let state else { return }

        let base = hit + SIMD3<Float>(0, 0.02, 0)
        let core = ModelEntity(mesh: Self.disc(radius: 0.3), materials: [Self.glow(UIColor(Theme.ember), 0.95)])
        let halo = ModelEntity(mesh: Self.disc(radius: 0.6), materials: [Self.glow(UIColor(Theme.ember), 0.3)])
        let outer = ModelEntity(mesh: Self.disc(radius: 1.0), materials: [Self.glow(UIColor(Theme.ember), 0.12)])
        core.position = base
        halo.position = base - SIMD3<Float>(0, 0.004, 0)
        outer.position = base - SIMD3<Float>(0, 0.008, 0)
        // a small box standing on the disc so you can see it from far away
        let box = ModelEntity(mesh: .generateBox(size: SIMD3<Float>(0.5, 0.4, 0.35), cornerRadius: 0.04),
                              materials: [Self.glow(UIColor(Theme.ember), 0.6)])
        box.position = base + SIMD3<Float>(0, 0.2, 0)
        [outer, halo, core, box].forEach { generatorMarker.addChild($0) }

        if let o = Self.outlineGuideTarget(from: p, house: state.house) {
            let cue = HouseDistanceCue(meters: state.house.distanceToOutline(from: p))
            let line = Self.lineEntity(color: UIColor(cue == .clear ? Theme.ember : cue.color))
            Self.stretch(line, from: base, to: alignment.toWorld(o, groundY: base.y))
            generatorMarker.addChild(line)
            generatorLine = line
        }
    }

    private func addMarkPin(at p: SIMD3<Float>) {
        let pin = ModelEntity(mesh: .generateSphere(radius: 0.06), materials: [Self.glow(UIColor(Theme.ice), 0.95)])
        pin.position = p + SIMD3<Float>(0, 0.06, 0)
        rootAnchor.addChild(pin)
        markEntities.append(pin)
    }

    // MARK: Small drawing helpers

    /// A flat circle lying on the ground (a rounded square whose corners are fully round).
    static func disc(radius: Float) -> MeshResource {
        MeshResource.generatePlane(width: radius * 2, depth: radius * 2, cornerRadius: radius)
    }

    /// A glowing-looking material: unlit (ignores real-world lighting) and see-through.
    static func glow(_ color: UIColor, _ opacity: Float) -> UnlitMaterial {
        var m = UnlitMaterial(color: color)
        m.blending = .transparent(opacity: .init(scale: opacity))
        return m
    }

    /// A thin bar, 1 m long along x. `stretch` sizes and turns it to join two points.
    static func lineEntity(color: UIColor) -> ModelEntity {
        ModelEntity(mesh: .generateBox(size: SIMD3<Float>(1, 0.01, 0.03)), materials: [glow(color, 0.9)])
    }

    static func stretch(_ line: ModelEntity, from a: SIMD3<Float>, to b: SIMD3<Float>) {
        let dx = b.x - a.x, dz = b.z - a.z
        let length = max(0.01, (dx * dx + dz * dz).squareRoot())
        line.position = (a + b) / 2 + SIMD3<Float>(0, 0.01, 0)
        line.scale = SIMD3<Float>(length, 1, 1)
        // turning around the up axis by angle t sends +x to (cos t, -sin t) in (x, z)
        line.orientation = simd_quatf(angle: atan2(-dz, dx), axis: SIMD3<Float>(0, 1, 0))
    }

    static func removeAllChildren(of e: Entity) {
        for child in Array(e.children) { child.removeFromParent() }
    }
}

#endif
