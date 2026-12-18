import SwiftUI
import UIKit
import SceneKit

// MARK: - The one 3D scene every screen uses
//
// HouseScene3D draws the house, the yard, the generator and the airflow in 3D. The Place
// screen, the Results screen and the little scene on the Home screen are all this view with
// different options.
//
// How it stays fast:
//   - the scene is built ONCE whenever the inputs change, never per frame, and then only the
//     parts whose own inputs changed (HouseSceneWorld): moving the generator doesn't rebuild the
//     walls, the scan, the rooms or the 20 ft line, and the generator itself is only moved
//   - while a finger is dragging (or a slider is moving) only the generator node is moved,
//     and the full rebuild waits until the finger lifts
//   - when the scene is off screen, isPlaying is turned off so it draws nothing at all
//   - a still scene (options.animates == false, the Place screen) runs no looping actions and
//     draws only when something moves, not 60 times a second
//   - with Reduce Motion on (Settings > Accessibility > Motion) nothing moves by itself: no
//     sliding dashes, beads, pulsing or turning; the picture is a still one

/// Where the camera is and whether you can move it.
enum HouseSceneCamera: Equatable {
    case orbit               // drag to turn, pinch to zoom (SceneKit's own camera control)
    case fixedThreeQuarter   // a still 3/4 view from the south-west
    case slowTurntable       // turns by itself, no touching (the Home screen)
}

/// What a one-finger drag does on this scene. (Hashable: the Place screen's picker needs it.)
enum HouseSceneTool: Hashable {
    case lookAround          // turn the camera
    case moveGenerator       // drag the generator on the ground
}

struct HouseSceneOptions: Equatable {
    var showFlow = true
    var showCOField = true
    var showZone = false
    var showRooms = true
    var showLabels = true
    /// The one dashed amber 20 ft line around the house outline (HouseSceneBuilder.outlineRing).
    var showRings = true
    var showWindArrow = true
    var showGhost = true
    /// The generator itself. Off on the Place screen until it has been dragged onto the yard.
    var showGenerator = true
    /// The dotted line with the distance in feet to the house outline (the 20 ft rule's distance).
    var showDistance = true
    /// Can this screen move the generator at all?
    var editableGenerator = false
    var tool: HouseSceneTool = .lookAround
    var camera: HouseSceneCamera = .orbit
    var quality: HouseSceneQuality = .full
    /// False when the scene is off screen or the app is in the background: stop drawing.
    var isActive = true
    /// True while a slider is being dragged: move the generator but don't rebuild yet.
    var liveEdit = false
    /// False = a still scene: no looping decoration (pulsing generator glow, sliding opening
    /// arrows), no bloom, lighter anti-aliasing, and SceneKit draws only when something moves
    /// (a drag, the camera, a rebuild) instead of 60 times a second. The Place screen uses it.
    var animates = true
    /// The system's Reduce Motion setting (HouseScene3D sets it from the environment): nothing
    /// moves by itself, not even on an animated scene. The look (glow, colours) stays the same.
    var reduceMotion = false

    /// Run looping movements (pulsing glow, sliding arrows)?
    var loops: Bool { animates && !reduceMotion }

    /// Do these options draw the same nodes? (The camera and the tool don't change the scene,
    /// so changing them must not throw the scene away and build it again.)
    func drawsSameSceneAs(_ other: HouseSceneOptions) -> Bool {
        showFlow == other.showFlow
            && showCOField == other.showCOField
            && showZone == other.showZone
            && showRooms == other.showRooms
            && showLabels == other.showLabels
            && showRings == other.showRings
            && showWindArrow == other.showWindArrow
            && showGhost == other.showGhost
            && showGenerator == other.showGenerator
            && showDistance == other.showDistance
            && quality == other.quality
            && animates == other.animates
            && reduceMotion == other.reduceMotion
    }
}

// MARK: - Reaching into the scene from SwiftUI

/// Lets a SwiftUI screen ask the scene something only the SCNView knows: which spot on the ground
/// is under a point on the screen. The Place screen keeps one in @State and passes it to
/// HouseScene3D, which hooks it up to its coordinator. Holding it does nothing on its own.
@MainActor
final class HouseSceneHandle {
    fileprivate weak var coordinator: HouseScene3D.Coordinator?

    nonisolated init() {}

    /// Puts the generator on the ground under `point` (in the SCNView's own coordinates), kept in
    /// the yard and out of the building. False when there is no scene yet, the scene can't move the
    /// generator, or the point is the sky rather than the ground; nothing changes then.
    @discardableResult
    func dropGenerator(at point: CGPoint) -> Bool {
        coordinator?.dropGenerator(at: point) ?? false
    }
}

// MARK: - SceneKit inside SwiftUI

struct HouseScene3D: UIViewRepresentable {
    let inputs: AirflowInputs
    var options = HouseSceneOptions()
    /// Give this when the screen lets you move the generator.
    var generator: Binding<GeneratorPlacement>? = nil
    /// Turns true while a finger is dragging the generator, false when it lifts.
    var isDragging: Binding<Bool>? = nil
    /// Give this to drop the generator from outside the scene (the Place screen's tray).
    var handle: HouseSceneHandle? = nil
    /// Called once when a drag of the generator ends stopped at a wall shared with a neighbor (the
    /// Place screen then says why). The scene never sets a spot past one itself.
    var onNeighborSide: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// The options as drawn: with Reduce Motion on, nothing loops.
    private func drawnOptions(_ context: Context) -> HouseSceneOptions {
        var o = options
        if context.environment.accessibilityReduceMotion { o.reduceMotion = true }
        return o
    }

    func makeUIView(context: Context) -> SCNView {
        let options = drawnOptions(context)
        let view = SCNView(frame: .zero, options: nil)
        view.backgroundColor = UIColor(Theme.background)
        view.antialiasingMode = Coordinator.antialiasing(for: options)
        view.rendersContinuously = options.animates && !options.reduceMotion
        view.isPlaying = true                  // a still scene still plays; it just draws only on change
        view.preferredFramesPerSecond = options.quality.framesPerSecond
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        // the Home screen's scene turns by itself and must not swallow the scroll
        view.isUserInteractionEnabled = options.camera != .slowTurntable

        let coordinator = context.coordinator
        coordinator.attach(view)
        coordinator.generatorBinding = generator
        coordinator.draggingBinding = isDragging
        coordinator.onNeighborSide = onNeighborSide
        handle?.coordinator = coordinator
        coordinator.show(inputs, options: options)
        coordinator.apply(options)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        let options = drawnOptions(context)
        let coordinator = context.coordinator
        coordinator.generatorBinding = generator
        coordinator.draggingBinding = isDragging
        coordinator.onNeighborSide = onNeighborSide
        handle?.coordinator = coordinator
        coordinator.show(inputs, options: options)
        coordinator.apply(options)
    }

    static func dismantleUIView(_ view: SCNView, coordinator: Coordinator) {
        coordinator.clear()
        view.isPlaying = false
        view.scene = nil
    }

    /// Keeps the scene, the camera and the last inputs between SwiftUI updates.
    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let scene = SCNScene()
        let cameraRig = SCNNode()        // the turntable the camera hangs on
        let cameraNode = SCNNode()

        private weak var view: SCNView?
        /// The house, yard and airflow: always in the scene, its parts rebuilt only when they change.
        private let world = HouseSceneWorld()
        private var generatorNode: SCNNode?
        /// What the generator node was built with (a new one is built only when these change).
        private var generatorLook: (quality: HouseSceneQuality, loops: Bool)?
        private var generatorTurn: SCNNode?
        private var distanceNode: SCNNode?
        private var flowNode: SCNNode?

        private var lastInputs: AirflowInputs?      // what the scene was BUILT from
        private var lastOptions: HouseSceneOptions?
        private var lastHouse: HouseModel?
        private var lastCamera: HouseSceneCamera?
        private var lastFeet = -1             // a key for the distance line now shown (updateDistance)
        /// The exact spot and house the distance line now shown was drawn from.
        private var distanceFrom: (spot: CGPoint, house: HouseModel)?
        private var lastReduceMotion: Bool?   // what the camera was aimed with (the turntable spin)

        private var isDraggingGenerator = false
        private var cameraTarget = SCNVector3Zero
        private var pinchStart = SCNVector3Zero
        private var rotationStart = 0.0

        private var pan: UIPanGestureRecognizer?
        private var pinch: UIPinchGestureRecognizer?
        private var twist: UIRotationGestureRecognizer?

        var generatorBinding: Binding<GeneratorPlacement>?
        var draggingBinding: Binding<Bool>?
        var onNeighborSide: (() -> Void)?
        /// True while the finger is past a shared wall's line (the generator waits at the line).
        private var dragStoppedAtSharedWall = false

        override init() {
            super.init()
            scene.background.contents = UIColor(Theme.background)

            let camera = SCNCamera()
            camera.fieldOfView = 45
            camera.zNear = 0.1
            camera.zFar = 400
            // HDR + bloom = the soft glow around bright lines
            camera.wantsHDR = true
            camera.wantsExposureAdaptation = false
            camera.bloomIntensity = 1.1
            camera.bloomThreshold = 0.45
            camera.bloomBlurRadius = 7
            cameraNode.camera = camera
            cameraRig.addChildNode(cameraNode)
            scene.rootNode.addChildNode(cameraRig)
            scene.rootNode.addChildNode(world.root)
        }

        // MARK: setting up

        func attach(_ view: SCNView) {
            self.view = view
            view.scene = scene
            view.pointOfView = cameraNode

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            pan.isEnabled = false
            view.addGestureRecognizer(pan)
            self.pan = pan

            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            pinch.delegate = self
            pinch.isEnabled = false
            view.addGestureRecognizer(pinch)
            self.pinch = pinch

            let twist = UIRotationGestureRecognizer(target: self, action: #selector(handleTwist(_:)))
            twist.delegate = self
            twist.isEnabled = false
            view.addGestureRecognizer(twist)
            self.twist = twist
        }

        /// Two fingers may zoom and turn the exhaust at the same time.
        /// Only our own three recognizers ask this, and they are switched on only while
        /// SceneKit's camera control is off, so the only pair this ever allows is pinch + turn.
        nonisolated func gestureRecognizer(_ g: UIGestureRecognizer,
                                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        // MARK: building

        /// Build the scene if something changed. While a finger or a slider is moving, only the
        /// generator is moved and `lastInputs` is left alone, so the next quiet update rebuilds.
        func show(_ inputs: AirflowInputs, options: HouseSceneOptions) {
            let live = isDraggingGenerator || options.liveEdit
            if live {
                placeGenerator(inputs.generator)
                updateDistance(inputs, options: options)
                return
            }
            let sameScene = lastOptions.map { $0.drawsSameSceneAs(options) } ?? false
            guard inputs != lastInputs || !sameScene else { return }
            lastInputs = inputs
            rebuild(inputs, options: options)
        }

        private func rebuild(_ inputs: AirflowInputs, options: HouseSceneOptions) {
            // only the parts whose inputs changed are built again (HouseSceneBuilder.update)
            HouseSceneBuilder.update(world, with: inputs, options: options)
            flowNode = world.root.childNode(withName: HouseSceneBuilder.NodeName.flow, recursively: false)

            // not drawn until it has been placed (placeGenerator does nothing while these are nil).
            // The same generator node is kept and only moved (placeGenerator sets exactly the spot
            // and turn buildGenerator would); a new one only when its look changes.
            if options.showGenerator {
                if let look = generatorLook, generatorNode != nil,
                   look.quality == options.quality, look.loops == options.loops {
                    placeGenerator(inputs.generator)
                } else {
                    removeGenerator()
                    let gen = HouseSceneBuilder.buildGenerator(inputs.generator, quality: options.quality,
                                                               animates: options.loops)
                    // before the distance line, as always (it is added again below)
                    if let distance = distanceNode, distance.parent === scene.rootNode,
                       let at = scene.rootNode.childNodes.firstIndex(of: distance) {
                        scene.rootNode.insertChildNode(gen, at: at)
                    } else {
                        scene.rootNode.addChildNode(gen)
                    }
                    generatorNode = gen
                    generatorTurn = gen.childNode(withName: HouseSceneBuilder.NodeName.generatorTurn, recursively: false)
                    generatorLook = (options.quality, options.loops)
                }
            } else {
                removeGenerator()
            }

            // The distance line is drawn again unless it was drawn from exactly this spot and house
            // (while a finger is down it is only redrawn every foot or so: not exact).
            if !options.showDistance {
                removeDistance()
            } else if let from = distanceFrom, distanceNode != nil,
                      from.spot == inputs.generator.position, from.house == inputs.house {
                // already exact
            } else {
                removeDistance()
                updateDistance(inputs, options: options)
            }

            // only move the camera when the house itself changes, so a new generator spot
            // doesn't throw away the angle the user picked
            if inputs.house != lastHouse || options.camera != lastCamera {
                lastHouse = inputs.house
                aimCamera(at: inputs.house, options: options)
            }
        }

        func clear() {
            world.clear()
            removeGenerator()
            removeDistance()
            flowNode = nil
        }

        private func removeGenerator() {
            if let node = generatorNode {
                node.enumerateHierarchy { child, _ in child.removeAllActions() }
                node.removeFromParentNode()
            }
            generatorNode = nil
            generatorTurn = nil
            generatorLook = nil
        }

        private func removeDistance() {
            distanceNode?.removeFromParentNode()
            distanceNode = nil
            distanceFrom = nil
            lastFeet = -1
        }

        /// Move the generator's marker and point its exhaust arrow. No geometry is built here,
        /// so this is cheap enough to run on every touch.
        private func placeGenerator(_ g: GeneratorPlacement) {
            generatorNode?.position = SCNVector3(x: Float(g.position.x), y: 0, z: Float(g.position.y))
            generatorTurn?.eulerAngles.y = Float(HouseSceneBuilder.yawAngle(dx: cos(g.exhaustAngle),
                                                                           dz: sin(g.exhaustAngle)))
        }

        /// The dotted line to the nearest point of the house outline (the distance the 20 ft rule
        /// uses). It is only rebuilt when the feet or that point move by about a foot, because
        /// building text is the slow part.
        private func updateDistance(_ inputs: AirflowInputs, options: HouseSceneOptions) {
            guard options.showDistance else { return }
            let g = inputs.generator.position
            guard let o = HouseSceneBuilder.nearestOutlinePoint(to: g, house: inputs.house),
                  o.x.isFinite, o.y.isFinite, abs(o.x) < 1e6, abs(o.y) < 1e6 else { return }   // no Int() trap
            let feet = HouseDistanceCue.feet(inputs.house.distanceToOutline(from: g))
            // one number for "same feet, same end point to within a foot" (0.3 m steps)
            let ox = Int((Double(o.x) / 0.3).rounded()), oy = Int((Double(o.y) / 0.3).rounded())
            let key = (feet &* 1_000_003) ^ (ox &* 7_919) ^ oy
            guard key != lastFeet || distanceNode == nil else { return }
            lastFeet = key
            distanceNode?.removeFromParentNode()
            let node = HouseSceneBuilder.buildDistanceMarker(from: g, house: inputs.house)
            scene.rootNode.addChildNode(node)
            distanceNode = node
            distanceFrom = (g, inputs.house)
        }

        // MARK: the camera

        /// Start at a 3/4 view: from the south-west, looking down at about 35 degrees.
        private func aimCamera(at house: HouseModel, options: HouseSceneOptions) {
            lastCamera = options.camera
            lastReduceMotion = options.reduceMotion
            let b = house.buildingBounds
            let cx = Float(b.midX), cz = Float(b.midY)
            let size = Float(max(b.width, b.height))
            let r = size / 2 + 11
            let target = SCNVector3(x: cx, y: 0.8, z: cz)
            cameraTarget = target

            cameraRig.removeAllActions()
            if options.camera == .slowTurntable {
                // the camera hangs off a turntable at the middle of the house and goes round
                cameraRig.position = target
                cameraRig.eulerAngles = SCNVector3Zero
                let away = r * 1.15, high = r * 0.6
                cameraNode.position = SCNVector3(x: 0, y: high, z: away)
                cameraNode.eulerAngles = SCNVector3(x: -atan2(high, away), y: 0, z: 0)
                // Reduce Motion: the same view, standing still
                if !options.reduceMotion {
                    let spin = SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 54)
                    cameraRig.runAction(SCNAction.repeatForever(spin))
                }
            } else {
                cameraRig.position = SCNVector3Zero
                cameraRig.eulerAngles = SCNVector3Zero
                cameraNode.position = SCNVector3(x: cx - 0.55 * r, y: 0.85 * r, z: cz + 1.1 * r)
                cameraNode.look(at: target)
            }
            view?.defaultCameraController.target = target
        }

        // MARK: what the view does with the options

        func apply(_ options: HouseSceneOptions) {
            defer { lastOptions = options }
            guard let view = view else { return }

            let editing = options.editableGenerator && options.tool == .moveGenerator
            pan?.isEnabled = editing
            pinch?.isEnabled = editing
            twist?.isEnabled = editing
            // SceneKit's own camera control and our generator dragging never run together
            view.allowsCameraControl = (options.camera == .orbit) && !editing
            view.isUserInteractionEnabled = options.camera != .slowTurntable

            // A still scene (animates == false) has nothing looping and does not render
            // continuously, so SceneKit draws a frame only when a node or the camera moves: all
            // that dragging the generator, dropping it from the tray and orbiting need.
            view.isPlaying = options.isActive
            // Reduce Motion: nothing loops, so draw only on change too
            view.rendersContinuously = options.isActive && options.animates && !options.reduceMotion
            view.preferredFramesPerSecond = options.quality.framesPerSecond
            let aa = Self.antialiasing(for: options)
            if view.antialiasingMode != aa { view.antialiasingMode = aa }
            // HDR + bloom are extra full-screen passes on every frame: only for animated scenes
            if let camera = cameraNode.camera, camera.wantsHDR != options.animates {
                camera.wantsHDR = options.animates
                camera.bloomIntensity = options.animates ? 1.1 : 0
            }

            // (Reduce Motion switched while the Home screen's turntable shows: start or stop its turn)
            let spinChanged = options.camera == .slowTurntable && options.reduceMotion != lastReduceMotion
            if options.camera != lastCamera || spinChanged, let house = lastInputs?.house {
                aimCamera(at: house, options: options)
            }
        }

        /// 4x on the big Results scene, 2x on the small Home scene and on a still scene.
        nonisolated static func antialiasing(for options: HouseSceneOptions) -> SCNAntialiasingMode {
            (options.quality == .hero || !options.animates) ? .multisampling2X : .multisampling4X
        }

        // MARK: dragging the generator

        @objc private func handlePan(_ g: UIPanGestureRecognizer) {
            guard let view = view, generatorBinding != nil else { return }
            switch g.state {
            case .began:
                isDraggingGenerator = true
                dragStoppedAtSharedWall = false
                draggingBinding?.wrappedValue = true
                flowNode?.opacity = 0.3              // the plume is about to be worked out again
                moveGenerator(toward: g.location(in: view), in: view)
            case .changed:
                moveGenerator(toward: g.location(in: view), in: view)
            case .ended, .cancelled, .failed:
                isDraggingGenerator = false
                flowNode?.opacity = 1
                draggingBinding?.wrappedValue = false
                // let go while stopped at a shared wall: say why, once (not on every step of
                // the drag, so the line under the scene doesn't blink on and off)
                if dragStoppedAtSharedWall {
                    dragStoppedAtSharedWall = false
                    onNeighborSide?()
                }
            default:
                break
            }
        }

        /// Two fingers: pinch to zoom in and out while moving the generator.
        @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
            if g.state == .began { pinchStart = cameraNode.position; return }
            guard g.state == .changed else { return }
            let scale = Float(max(0.2, min(5, g.scale)))
            let dx = pinchStart.x - cameraTarget.x
            let dy = pinchStart.y - cameraTarget.y
            let dz = pinchStart.z - cameraTarget.z
            let length = max(0.001, sqrt(dx * dx + dy * dy + dz * dz))
            let wanted = min(max(length / scale, 6), 160)       // 6 m ... 160 m away
            let k = wanted / length
            cameraNode.position = SCNVector3(x: cameraTarget.x + dx * k,
                                             y: cameraTarget.y + dy * k,
                                             z: cameraTarget.z + dz * k)
        }

        /// Two fingers turning: point the exhaust somewhere else.
        @objc private func handleTwist(_ g: UIRotationGestureRecognizer) {
            guard let binding = generatorBinding else { return }
            if g.state == .began { rotationStart = Double(g.rotation); return }
            guard g.state == .changed else { return }
            let delta = Double(g.rotation) - rotationStart
            rotationStart = Double(g.rotation)
            let a = binding.wrappedValue.exhaustAngle + delta
            // keep it inside -pi...pi, which is what the slider on the Place screen uses
            binding.wrappedValue.exhaustAngle = atan2(sin(a), cos(a))
        }

        /// Where on the ground (y = 0) is this point on the screen?
        /// Two points of the same screen spot, one on the near clipping plane and one on the
        /// far one, make a line through the scene; we find where that line crosses the ground.
        private func groundPoint(_ point: CGPoint, in view: SCNView) -> CGPoint? {
            let near = view.unprojectPoint(SCNVector3(x: Float(point.x), y: Float(point.y), z: 0))
            let far = view.unprojectPoint(SCNVector3(x: Float(point.x), y: Float(point.y), z: 1))
            let drop = far.y - near.y
            guard abs(drop) > 0.0001 else { return nil }
            let t = -near.y / drop
            guard t > 0, t <= 1 else { return nil }             // the ground is behind the camera
            return CGPoint(x: CGFloat(near.x + (far.x - near.x) * t),
                           y: CGFloat(near.z + (far.z - near.z) * t))
        }

        /// A generator dropped from the tray: put it on the ground under `point` (in this SCNView's
        /// coordinates), kept in the yard and out of the building. False when there is no view, no
        /// binding, no house yet, or the point doesn't land on the ground.
        func dropGenerator(at point: CGPoint) -> Bool {
            guard let view = view,
                  let binding = generatorBinding,
                  let house = lastInputs?.house,
                  let ground = groundPoint(point, in: view) else { return false }
            // A drop past a shared wall is set as it is, so AppState refuses it and counts the
            // refusal (the Place screen checks that to say why and not mark the generator placed).
            let spot = yardSpot(ground, house: house)
            if spot != binding.wrappedValue.position {
                binding.wrappedValue.position = spot
            }
            return true
        }

        private func moveGenerator(toward screenPoint: CGPoint, in view: SCNView) {
            guard let binding = generatorBinding,
                  let house = lastInputs?.house,
                  let ground = groundPoint(screenPoint, in: view) else { return }
            let current = binding.wrappedValue.position
            let spot = allowedSpot(ground, house: house, current: current)
            if spot != current {
                binding.wrappedValue.position = spot
            }
        }

        /// Where a drag puts the generator: in the yard and out of the building (yardSpot), and
        /// never past a wall shared with a neighbor: there it waits at the line, sliding along it,
        /// or stays at `current`, the last allowed spot (SharedWalls.dragSpot). It is never set
        /// past the line and refused by AppState, so it doesn't flicker. Also notes whether the
        /// finger is past the line, for onNeighborSide when the drag ends. A house with no shared
        /// wall: exactly yardSpot, as before.
        private func allowedSpot(_ p: CGPoint, house: HouseModel, current: CGPoint) -> CGPoint {
            let barriers = SharedWalls.barriers(house)
            guard !barriers.isEmpty else {
                dragStoppedAtSharedWall = false
                return yardSpot(p, house: house)
            }
            dragStoppedAtSharedWall = SharedWalls.isBlocked(yardSpot(p, house: house), barriers: barriers)
            return SharedWalls.dragSpot(p, current: current, barriers: barriers) { candidate in
                yardSpot(candidate, house: house)
            }
        }

        /// Keep the generator in the yard and out of the building: it can't stand in the house
        /// or in the garage, so it is pushed to the nearest outside edge with 40 cm to spare.
        private func yardSpot(_ p: CGPoint, house: HouseModel) -> CGPoint {
            let yard = PlanMapper.worldRect(for: house)
            var spot = CGPoint(x: min(max(p.x, yard.minX), yard.maxX),
                               y: min(max(p.y, yard.minY), yard.maxY))
            var blocks = [house.bounds]
            blocks.append(contentsOf: house.garageRects)
            for block in blocks {
                let keepOut = block.insetBy(dx: -0.4, dy: -0.4)
                guard keepOut.contains(spot) else { continue }
                // out of the nearest side
                let left = spot.x - keepOut.minX, right = keepOut.maxX - spot.x
                let top = spot.y - keepOut.minY, bottom = keepOut.maxY - spot.y
                let least = min(left, right, top, bottom)
                if least == left { spot.x = keepOut.minX - 0.05 }
                else if least == right { spot.x = keepOut.maxX + 0.05 }
                else if least == top { spot.y = keepOut.minY - 0.05 }
                else { spot.y = keepOut.maxY + 0.05 }
            }
            return spot
        }
    }
}

// MARK: - The numbers the scene is built from

extension AppState {
    /// Copies everything the 3D scene needs out of the shared state. The scene is rebuilt
    /// only when one of these numbers changes.
    var airflowInputs: AirflowInputs {
        var ppm: [UUID: Double] = [:]
        var levels: [UUID: RiskLevel] = [:]
        // Room colours, room ppm and the yard squares come from the capped answer Results shows
        // (shownPrediction: Lower risk becomes Warning once the forecast can no longer back it),
        // so the 3D scene never shows green under a Warning headline. Wind and opening glow below
        // are not levels and still read `prediction` (the cap leaves them unchanged anyway).
        let answer = shownPrediction
        for r in answer?.rooms ?? [] {
            ppm[r.id] = r.peakPPM
            levels[r.id] = r.level
        }
        let cells = (answer?.zone ?? []).map { AirflowZoneCell(center: $0.center, level: $0.level) }
        // With north unknown (or no direction in the forecast hour, or example weather) the answer
        // is the worst of several wind directions: draw the one that gave it, not the forecast's.
        let shown = NorthSafety.sceneWeather(weather, sweptWind: prediction?.sweptWind, house: house)
        return AirflowInputs(house: house,
                             generator: generator,
                             weather: shown.weather,
                             coKgPerHour: assumedKgPerHour,   // type x size, the same rate the answer uses
                             usingDemoHouse: usingDemoHouse,
                             roomPPM: ppm,
                             openingHeat: prediction?.openingIntensity ?? [:],
                             zone: cells,
                             roomLevel: levels,
                             sweptWind: shown.sweep)
    }
}
