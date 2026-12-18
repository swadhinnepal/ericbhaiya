import SwiftUI
import UIKit
import SceneKit
import simd

// MARK: - How much detail to draw
//
// The same scene is used by three screens, so each one picks a budget.
// Fewer streamlines = less maths when the scene is built and fewer triangles to draw.

enum HouseSceneQuality: Equatable {
    case full      // the Results screen: the main picture
    case light     // the Place screen: still rich, but rebuilt whenever the generator moves
    case hero      // the small turning scene on the Home screen

    var exhaustLines: Int {
        switch self {
        case .full: return 170
        case .light: return 110
        case .hero: return 34
        }
    }

    var airLines: Int {
        switch self {
        case .full: return 110
        case .light: return 70
        case .hero: return 26
        }
    }

    /// Lines blown back OUT of each downwind opening.
    var outflowLinesPerOpening: Int {
        switch self {
        case .full: return 4
        case .light: return 3
        case .hero: return 0
        }
    }

    /// Lines through each archway / hallway, from room to room.
    var interiorLinesPerGap: Int {
        switch self {
        case .full: return 3
        case .light: return 2
        case .hero: return 0
        }
    }

    var exhaustBeads: Int {
        switch self {
        case .full: return 60
        case .light: return 36
        case .hero: return 6
        }
    }

    var airBeads: Int {
        switch self {
        case .full: return 30
        case .light: return 18
        case .hero: return 4
        }
    }

    /// Width in pixels of the CO picture painted on the ground (0 = don't paint it).
    var fieldPixels: Int {
        switch self {
        case .full: return 96
        case .light: return 64
        case .hero: return 0
        }
    }

    var framesPerSecond: Int {
        switch self {
        case .full, .light: return 60
        case .hero: return 30
        }
    }
}

// MARK: - Building the scene
//
// Everything here is plain geometry: no physics, no per-frame work. The only things that
// move afterwards are (a) a texture sliding along the streamlines and (b) a few beads and
// arrows running SCNActions, which the graphics chip handles on its own.

enum HouseSceneBuilder {

    /// Names so the view can find the parts it updates while a finger is down.
    enum NodeName {
        static let flow = "flow"
        static let generator = "generator"
        static let generatorTurn = "generatorTurn"
        static let distance = "distance"
    }

    /// Everything except the generator and the distance line (those are rebuilt on their own),
    /// built fresh. The view keeps a HouseSceneWorld instead, so a rebuild only builds the parts
    /// whose inputs changed (update(_:with:options:)).
    static func buildWorld(_ inputs: AirflowInputs, options: HouseSceneOptions) -> SCNNode {
        let world = HouseSceneWorld()
        update(world, with: inputs, options: options)
        return world.root
    }

    /// Brings `world` up to date with these inputs. Each part is built again only when the inputs
    /// it is drawn from changed since the last update: moving the generator rebuilds the CO glow,
    /// the streamlines and nothing else (the walls, the scan, the rooms, the openings and the 20 ft
    /// line stay as they are); a new answer rebuilds the rooms, the openings and the streamlines.
    /// A part that is kept is the very node built last time from the same inputs, and the parts
    /// stay in the same order as before, so the picture is exactly what a fresh build draws.
    static func update(_ world: HouseSceneWorld, with inputs: AirflowInputs, options: HouseSceneOptions) {
        let field = AirflowVelocityField(inputs: inputs)
        let house = inputs.house
        var order: [(node: SCNNode, fresh: Bool)] = []
        // One part: shown or not, the inputs it is drawn from, and how to build it.
        func part<Key: Equatable>(_ name: String, shown: Bool, key: @autoclosure () -> Key,
                                  build: () -> SCNNode?) {
            guard shown else { world.drop(name); return }
            let got = world.part(name, key: key(), build: build)
            if let node = got.node { order.append((node, got.fresh)) }
        }

        // The same parts in the same order as always (it decides which glow is drawn first).
        part("field", shown: options.showCOField && options.quality.fieldPixels > 0,
             key: FieldKey(house: house, generator: inputs.generator, weather: inputs.weather,
                           coKgPerHour: inputs.coKgPerHour, pixels: options.quality.fieldPixels)) {
            groundField(inputs, pixels: options.quality.fieldPixels)
        }
        part("zone", shown: options.showZone && !inputs.zone.isEmpty,
             key: ZoneKey(house: house, zone: inputs.zone)) {
            zoneField(inputs)
        }
        part("grid", shown: true, key: field.world) {
            groundGrid(field.world)
        }
        part("house", shown: true, key: LabelledHouseKey(house: house, showLabels: options.showLabels)) {
            self.house(inputs, options: options)
        }
        part("ghost", shown: options.showGhost, key: GhostKey.now(usingDemoHouse: inputs.usingDemoHouse)) {
            scannedGhost(inputs)
        }
        part("rooms", shown: options.showRooms,
             key: RoomsKey(house: house, roomPPM: inputs.roomPPM, roomLevel: inputs.roomLevel,
                           showLabels: options.showLabels)) {
            rooms(inputs, options: options)
        }
        part("openings", shown: true,
             key: OpeningsKey(house: house, weather: inputs.weather, openingHeat: inputs.openingHeat,
                              showLabels: options.showLabels, loops: options.loops)) {
            openings(inputs, options: options)
        }
        part("ring", shown: options.showRings, key: house) {
            outlineRing(house)
        }
        part("wind", shown: options.showWindArrow,
             key: WindKey(house: house, weather: inputs.weather, sweptWind: inputs.sweptWind)) {
            windArrow(inputs, field: field)
        }
        part("flow", shown: options.showFlow,
             key: FlowKey(house: house, generator: inputs.generator, weather: inputs.weather,
                          openingHeat: inputs.openingHeat, roomPPM: inputs.roomPPM,
                          quality: options.quality, reduceMotion: options.reduceMotion)) {
            let flow = streamlines(inputs, field: field, options: options)
            flow.name = NodeName.flow
            return flow
        }

        // Kept parts are still in the world, in order (the old ones were taken out above). Put
        // each new part in its place between them.
        for (i, entry) in order.enumerated() where entry.fresh {
            world.root.insertChildNode(entry.node, at: i)
        }
    }

    // What each part is drawn from: a part is kept while these are the same.
    private struct FieldKey: Equatable {
        let house: HouseModel, generator: GeneratorPlacement, weather: Weather
        let coKgPerHour: Double, pixels: Int
    }
    private struct ZoneKey: Equatable {
        let house: HouseModel, zone: [AirflowZoneCell]
    }
    private struct LabelledHouseKey: Equatable {
        let house: HouseModel, showLabels: Bool
    }
    private struct RoomsKey: Equatable {
        let house: HouseModel, roomPPM: [UUID: Double], roomLevel: [UUID: RiskLevel], showLabels: Bool
    }
    private struct OpeningsKey: Equatable {
        let house: HouseModel, weather: Weather, openingHeat: [UUID: Double], showLabels: Bool, loops: Bool
    }
    private struct WindKey: Equatable {
        let house: HouseModel, weather: Weather, sweptWind: Prediction.SweptWind?
    }
    private struct FlowKey: Equatable {
        let house: HouseModel, generator: GeneratorPlacement, weather: Weather
        let openingHeat: [UUID: Double], roomPPM: [UUID: Double]
        let quality: HouseSceneQuality, reduceMotion: Bool
    }
    /// The scan ghost is read from files (scannedGhost): it is loaded again when they change.
    private struct GhostKey: Equatable {
        let usingDemoHouse: Bool
        let scanDate: Date?, infoDate: Date?

        static func now(usingDemoHouse: Bool) -> GhostKey {
            guard !usingDemoHouse else { return GhostKey(usingDemoHouse: true, scanDate: nil, infoDate: nil) }
            func modified(_ name: String) -> Date? {
                let path = ScanStore.folder.appendingPathComponent(name).path
                return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
            }
            return GhostKey(usingDemoHouse: false, scanDate: modified("house.usdz"),
                            infoDate: modified("scan_info.json"))
        }
    }

    // MARK: ground CO field

    /// A coloured picture lying on the ground: a faint cool white haze = lower CO,
    /// glowing orange (ember) = higher CO.
    /// Each pixel asks AirflowCOField.estimatedGroundCO for the CO at that spot.
    private static func groundField(_ inputs: AirflowInputs, pixels n: Int) -> SCNNode {
        let world = PlanMapper.worldRect(for: inputs.house)
        let houseRect = inputs.house.bounds
        let blow = inputs.house.planBlowVector(for: inputs.weather)   // the same for every pixel
        // Paint straight into a byte buffer and make one picture at the end. Filling each
        // pixel with its own CoreGraphics call was about 9,000 calls per rebuild.
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        func byte(_ v: Double) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        for row in 0..<n {
            for col in 0..<n {
                // pixel (col, row) -> plan point. Row 0 = the top of the plan.
                let fx = (Double(col) + 0.5) / Double(n)
                let fy = (Double(row) + 0.5) / Double(n)
                let p = CGPoint(x: Double(world.minX) + fx * Double(world.width),
                                y: Double(world.minY) + fy * Double(world.height))
                let c = AirflowCOField.estimatedGroundCO(atPlan: p, inputs: inputs, houseRect: houseRect,
                                                         blow: blow)
                let t = AirflowCOField.normalized(c)
                // fade out near the edge so the field has no hard border
                let edge = min(fx, 1 - fx, fy, 1 - fy)
                let vignette = min(1, edge / 0.12)
                // Low CO stays a very faint white haze (so the yard still reads black, like the
                // board); only the plume itself gets bright and orange. On an additive
                // material, darker simply means more see-through.
                let brightness = (0.03 + 0.55 * pow(t, 1.3)) * vignette
                let rgb = CFDPalette.rgb(t) * brightness
                let i = (row * n + col) * 4
                bytes[i] = byte(rgb.x)
                bytes[i + 1] = byte(rgb.y)
                bytes[i + 2] = byte(rgb.z)
                bytes[i + 3] = 255
            }
        }
        let image = rgbaImage(bytes, size: n) ?? UIImage()
        return groundPlane(image: image, world: world, y: 0.01, order: -10)
    }

    /// An opaque n x n picture from RGBA bytes.
    private static func rgbaImage(_ bytes: [UInt8], size n: Int) -> UIImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cg = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true,
                               intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: cg)
    }

    /// The prediction's yard map: a soft dot for every square it looked at.
    private static func zoneField(_ inputs: AirflowInputs) -> SCNNode {
        let world = PlanMapper.worldRect(for: inputs.house)
        let n = 128
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: n, height: n), format: format)
        let image = renderer.image { ctx in
            let dot = CGFloat(n) * CGFloat(1.9 / max(1, Double(world.width)))
            // Green dots are shrunk so the whole dot (plus about 1.5 px of texture smoothing) stays
            // at or beyond 20 ft + 0.3 m (SafetyRules.greenMinMeters) from the house outline.
            let pxM = Double(max(world.width, world.height)) / Double(n)
            let spreadM = 1.5 * pxM
            let pxPerMX = CGFloat(n) / CGFloat(max(0.1, world.width))
            let pxPerMY = CGFloat(n) / CGFloat(max(0.1, world.height))
            // Past a wall shared with a neighbor: out of scope, no colour at all.
            let neighborSide = SharedWalls.barriers(inputs.house)
            for cell in inputs.zone {
                if SharedWalls.isBlocked(cell.center, barriers: neighborSide) { continue }
                let fx = (Double(cell.center.x) - Double(world.minX)) / Double(max(0.1, world.width))
                let fy = (Double(cell.center.y) - Double(world.minY)) / Double(max(0.1, world.height))
                guard fx > -0.05, fx < 1.05, fy > -0.05, fy < 1.05 else { continue }
                let c = CGPoint(x: CGFloat(fx) * CGFloat(n), y: CGFloat(fy) * CGFloat(n))
                let colour = UIColor(Theme.color(for: cell.level))
                if cell.level == .lower {
                    let d = inputs.house.distanceToOutline(from: cell.center)
                    guard d.isFinite else { continue }   // unknown distance: draw no green
                    let rM = min(0.95, d - SafetyRules.greenMinMeters - spreadM)
                    if rM < 0.15 { continue }
                    colour.withAlphaComponent(0.30).setFill()
                    let w = 2 * CGFloat(rM) * pxPerMX, h = 2 * CGFloat(rM) * pxPerMY
                    ctx.cgContext.fillEllipse(in: CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h))
                    continue
                }
                colour.withAlphaComponent(0.16).setFill()
                ctx.cgContext.fillEllipse(in: CGRect(x: c.x - dot / 2, y: c.y - dot / 2, width: dot, height: dot))
            }
        }
        return groundPlane(image: image, world: world, y: 0.03, order: -8)
    }

    /// A flat picture lying on the yard.
    private static func groundPlane(image: UIImage, world: CGRect, y: Double, order: Int) -> SCNNode {
        let plane = SCNPlane(width: world.width, height: world.height)
        let m = glowMaterial(.white)
        m.diffuse.contents = image
        // Smooth between pixels and between mip levels: without this the small picture is
        // drawn as big hard-edged squares.
        m.diffuse.magnificationFilter = .linear
        m.diffuse.minificationFilter = .linear
        m.diffuse.mipFilter = .linear
        m.diffuse.wrapS = .clamp
        m.diffuse.wrapT = .clamp
        plane.materials = [m]
        let node = SCNNode(geometry: plane)
        node.eulerAngles.x = -.pi / 2                // lie flat, facing up
        node.position = SCNVector3(x: Float(world.midX), y: Float(y), z: Float(world.midY))
        node.renderingOrder = order
        return node
    }

    /// Faint 2 m grid on the yard, like the flat plan (the board's white at 6 %).
    private static func groundGrid(_ world: CGRect) -> SCNNode {
        var pts: [SCNVector3] = []
        // A plan with a wall far away (a stray scan line, or a damaged file) must not build
        // millions of lines, or loop forever where x + 2 == x: no grid then (a picture only).
        guard SafetyRules.gridSteps(over: world, by: 2),
              Double(world.width) / 2 < 2_000, Double(world.height) / 2 < 2_000 else {
            return SCNNode()
        }
        var x = (Double(world.minX) / 2).rounded(.down) * 2
        while x <= Double(world.maxX) {
            pts.append(SCNVector3(x: Float(x), y: 0.02, z: Float(world.minY)))
            pts.append(SCNVector3(x: Float(x), y: 0.02, z: Float(world.maxY)))
            x += 2
        }
        var z = (Double(world.minY) / 2).rounded(.down) * 2
        while z <= Double(world.maxY) {
            pts.append(SCNVector3(x: Float(world.minX), y: 0.02, z: Float(z)))
            pts.append(SCNVector3(x: Float(world.maxX), y: 0.02, z: Float(z)))
            z += 2
        }
        return SCNNode(geometry: lineGeometry(pts, color: AirflowColors.ui(AirflowColors.white, brightness: 0.06)))
    }

    // MARK: house

    /// Walls as see-through glowing panels with bright edges, a floor slab and the garage.
    /// A wall that faces the outdoors is drawn brightest: that is the shell the wind hits.
    private static func house(_ inputs: AirflowInputs, options: HouseSceneOptions) -> SCNNode {
        let node = SCNNode()
        let h = AirflowVelocityField.houseHeight
        let house = inputs.house

        // floor slab
        let b = house.bounds
        if b.width > 0.1 && b.height > 0.1 {
            let slab = SCNBox(width: b.width, height: 0.08, length: b.height, chamferRadius: 0)
            slab.materials = [glowMaterial(AirflowColors.ui(AirflowColors.ice, brightness: 0.05))]
            let s = SCNNode(geometry: slab)
            s.position = SCNVector3(x: Float(b.midX), y: 0.04, z: Float(b.midY))
            node.addChildNode(s)
        }

        // the attached garage: a faint box, part of the building the wind flows around
        for g in house.garageRects where g.width > 0.1 && g.height > 0.1 {
            let box = SCNBox(width: g.width, height: CGFloat(h), length: g.height, chamferRadius: 0.05)
            box.materials = [glowMaterial(AirflowColors.ui(AirflowColors.ice, brightness: 0.04))]
            let n = SCNNode(geometry: box)
            n.position = SCNVector3(x: Float(g.midX), y: Float(h / 2), z: Float(g.midY))
            node.addChildNode(n)
            if options.showLabels {
                let tag = label("GARAGE", size: 9, color: AirflowColors.ui(AirflowColors.white, brightness: 0.62))
                tag.position = SCNVector3(x: Float(g.midX), y: Float(h + 0.4), z: Float(g.midY))
                node.addChildNode(tag)
            }
        }

        // walls: a panel each, and their outlines collected into line drawings.
        // Heme v2: cool white glass (the board's white at ~5 %), not blue. The panels are
        // additive, so overlapping walls add up; that is why these numbers are small.
        let outsidePanel = glowMaterial(AirflowColors.ui(AirflowColors.ice, brightness: 0.08))
        let shellPanel = glowMaterial(AirflowColors.ui(AirflowColors.ice, brightness: 0.06))
        let interiorPanel = glowMaterial(AirflowColors.ui(AirflowColors.ice, brightness: 0.035))
        var bright: [SCNVector3] = []
        var mid: [SCNVector3] = []
        var dim: [SCNVector3] = []
        var shared: [SCNVector3] = []
        for wall in house.walls {
            let ax = Double(wall.start.x), az = Double(wall.start.y)
            let bx = Double(wall.end.x), bz = Double(wall.end.y)
            let length = hypot(bx - ax, bz - az)
            // isFinite: an infinite wall would never finish the dashed edges below.
            guard length > 0.05, length.isFinite else { continue }
            let panel = SCNPlane(width: CGFloat(length), height: CGFloat(h))
            if wall.isExterior && wall.isShared {
                // Shared with a neighbor: a faint panel, its top and bottom edges dashed dim grey.
                panel.materials = [interiorPanel]
                let p = SCNNode(geometry: panel)
                p.position = SCNVector3(x: Float((ax + bx) / 2), y: Float(h / 2), z: Float((az + bz) / 2))
                p.eulerAngles.y = Float(yawAngle(dx: bx - ax, dz: bz - az))
                node.addChildNode(p)
                let dash = 0.3, gap = 0.2
                var s = 0.0
                while s < length && shared.count < 40_000 {   // 40,000: about 2.5 km of dashes
                    let e = min(length, s + dash)
                    let x0 = ax + (bx - ax) * s / length, z0 = az + (bz - az) * s / length
                    let x1 = ax + (bx - ax) * e / length, z1 = az + (bz - az) * e / length
                    for y in [0.03, h] {
                        shared.append(SCNVector3(x: Float(x0), y: Float(y), z: Float(z0)))
                        shared.append(SCNVector3(x: Float(x1), y: Float(y), z: Float(z1)))
                    }
                    s += dash + gap
                }
                continue
            }
            if wall.facesOutside {
                panel.materials = [outsidePanel]
            } else if wall.isExterior {
                panel.materials = [shellPanel]
            } else {
                panel.materials = [interiorPanel]
            }
            let p = SCNNode(geometry: panel)
            p.position = SCNVector3(x: Float((ax + bx) / 2), y: Float(h / 2), z: Float((az + bz) / 2))
            p.eulerAngles.y = Float(yawAngle(dx: bx - ax, dz: bz - az))
            node.addChildNode(p)

            let a0 = SCNVector3(x: Float(ax), y: 0.03, z: Float(az)), b0 = SCNVector3(x: Float(bx), y: 0.03, z: Float(bz))
            let a1 = SCNVector3(x: Float(ax), y: Float(h), z: Float(az)), b1 = SCNVector3(x: Float(bx), y: Float(h), z: Float(bz))
            let edges = [a0, b0, a1, b1, a0, a1, b0, b1]
            if wall.facesOutside {
                bright += edges
            } else if wall.isExterior {
                mid += edges
            } else {
                dim += edges
            }
        }
        // edges: the board's #F4F5FA at 85 % for the shell the wind hits, softer inside
        if !bright.isEmpty { node.addChildNode(SCNNode(geometry: lineGeometry(bright, color: AirflowColors.ui(AirflowColors.edge, brightness: 0.85)))) }
        if !mid.isEmpty { node.addChildNode(SCNNode(geometry: lineGeometry(mid, color: AirflowColors.ui(AirflowColors.edge, brightness: 0.55)))) }
        if !dim.isEmpty { node.addChildNode(SCNNode(geometry: lineGeometry(dim, color: AirflowColors.ui(AirflowColors.ice, brightness: 0.28)))) }
        if !shared.isEmpty { node.addChildNode(SCNNode(geometry: lineGeometry(shared, color: UIColor(white: 0.55, alpha: 0.6)))) }
        return node
    }

    /// The LiDAR scan itself (RoomPlan's house.usdz) as a faint ghost, when there is one.
    /// RoomPlan uses the same metres and the same x / z as our plan, but ScanConverter turned
    /// the plan to line the walls up with x and y, so the ghost is turned by the same angle.
    private static func scannedGhost(_ inputs: AirflowInputs) -> SCNNode? {
        guard !inputs.usingDemoHouse else { return nil }
        let url = ScanStore.folder.appendingPathComponent("house.usdz")
        guard FileManager.default.fileExists(atPath: url.path),
              let loaded = try? SCNScene(url: url, options: nil) else { return nil }
        let ghost = SCNNode()
        for child in loaded.rootNode.childNodes { ghost.addChildNode(child) }
        let m = glowMaterial(AirflowColors.ui(AirflowColors.ice, brightness: 0.06))
        ghost.enumerateHierarchy { node, _ in
            if let g = node.geometry { g.materials = [m] }
        }
        // put the scan's floor on our ground (RoomPlan's origin is where the phone started)
        let (low, _) = ghost.boundingBox
        let holder = SCNNode()
        holder.addChildNode(ghost)
        ghost.position = SCNVector3(x: 0, y: -low.y, z: 0)
        if let data = try? Data(contentsOf: ScanStore.folder.appendingPathComponent("scan_info.json")),
           let info = try? JSONDecoder().decode(ScanStore.ScanInfo.self, from: data) {
            holder.eulerAngles.y = Float(info.planRotation)
        }
        return holder
    }

    // MARK: rooms

    /// Each room as a faint glowing box with a floating label that always turns to face you.
    /// Like the board: before a prediction the label is just the name in soft white; after
    /// one it is "Name · ppm" in the room's answer colour (red / yellow / green), and the box
    /// is tinted cool white (Lower risk), yellow (Warning) or ember (High risk).
    private static func rooms(_ inputs: AirflowInputs, options: HouseSceneOptions) -> SCNNode {
        let node = SCNNode()
        for room in inputs.house.rooms {
            let ppmValue = inputs.roomPPM[room.id]
            let ppm = ppmValue ?? 0
            let level = inputs.roomLevel[room.id]
            let t = AirflowCOField.normalizedPPM(ppm)
            let rgb = CFDPalette.rgb(t)
            let w = max(0.3, Double(room.size.width) - 0.25)
            let l = max(0.3, Double(room.size.height) - 0.25)
            let boxHeight = max(1.4, room.ceilingHeight - 0.25)
            let box = SCNBox(width: CGFloat(w), height: CGFloat(boxHeight), length: CGFloat(l), chamferRadius: 0.05)
            let tint: UIColor
            if let level = level {
                switch level {
                case .higher: tint = AirflowColors.ui(AirflowColors.ember, brightness: 0.12)
                case .cantTell: tint = AirflowColors.ui(AirflowColors.warning, brightness: 0.07)
                case .lower: tint = AirflowColors.ui(AirflowColors.ice, brightness: 0.045)
                }
            } else {
                tint = AirflowColors.ui(rgb, brightness: 0.045 + 0.08 * t)
            }
            box.materials = [glowMaterial(tint)]
            let b = SCNNode(geometry: box)
            let floor = room.floorZ
            b.position = SCNVector3(x: Float(room.center.x), y: Float(floor + boxHeight / 2), z: Float(room.center.y))
            node.addChildNode(b)

            guard options.showLabels else { continue }
            let top = floor + boxHeight
            let text: String
            let colour: UIColor
            if ppmValue != nil, level == .cantTell {
                // No number on Warning: the estimate could be far too low (SafetyRules.showsPPM).
                text = "\(room.name) · \(SafetyRules.hiddenPPMWord)"
                colour = AirflowColors.ui(AirflowColors.risk(.cantTell), brightness: 1)
            } else if ppmValue != nil {
                text = "\(room.name) · \(PPMText.number(ppm))"   // "<1", never a measured-looking 0
                if let level = level {
                    colour = AirflowColors.ui(AirflowColors.risk(level), brightness: 1)
                } else {
                    colour = AirflowColors.ui(rgb, brightness: 1)
                }
            } else {
                text = room.name
                colour = AirflowColors.ui(AirflowColors.white, brightness: 0.62)
            }
            let tag = label(text, size: 11, color: colour)
            tag.position = SCNVector3(x: Float(room.center.x), y: Float(top + 0.75), z: Float(room.center.y))
            node.addChildNode(tag)
        }
        return node
    }

    // MARK: openings (the in / out arrows)

    /// Every window, door, vent, archway and hallway:
    ///   - a bright strip on the wall, plus a soft halo
    ///   - outside openings get an arrow THROUGH the wall: pointing in where outdoor air comes
    ///     in (coloured by how much CO is in that air: cool white ... ember), pointing out
    ///     where indoor air leaves (cool white)
    ///   - archways and hallways get a violet arrow with a head at both ends: air moves between
    ///     the two rooms, never in from outdoors
    ///   - anything not labelled yet gets an amber question mark
    private static func openings(_ inputs: AirflowInputs, options: HouseSceneOptions) -> SCNNode {
        let node = SCNNode()
        let blow = inputs.house.planBlowVector(for: inputs.weather)   // turned by the plan's north
        for o in inputs.house.openings {
            let heat = inputs.openingHeat[o.id] ?? 0
            let span = AirflowVelocityField.openingSpan(o)
            let nx = Double(o.outwardNormal.dx), nz = Double(o.outwardNormal.dy)
            let along = yawAngle(dx: -nz, dz: nx)
            let flow = AirflowVelocityField.flowDirection(for: o, blow: blow)
            let middle = span.bottom + span.height / 2
            let centre = SCNVector3(x: Float(Double(o.position.x) + nx * 0.04),
                                    y: Float(middle),
                                    z: Float(Double(o.position.y) + nz * 0.04))

            // what colour is this opening tonight?
            let rgb: SIMD3<Double>
            if !o.leadsOutside {
                rgb = AirflowColors.violet                    // inside the house
            } else if flow > 0 {
                rgb = CFDPalette.rgb(heat)                    // air coming in, coloured by its CO
            } else {
                rgb = AirflowColors.ice                       // indoor air going out
            }

            let strip = SCNPlane(width: CGFloat(max(0.2, o.width)), height: CGFloat(span.height))
            strip.materials = [glowMaterial(AirflowColors.ui(rgb, brightness: o.leadsOutside ? 0.9 : 0.45))]
            let s = SCNNode(geometry: strip)
            s.position = centre
            s.eulerAngles.y = Float(along)
            node.addChildNode(s)

            // a soft halo around it, brighter when more CO reaches it
            let halo = SCNPlane(width: CGFloat(max(0.2, o.width) + 0.8), height: CGFloat(span.height + 0.8))
            halo.cornerRadius = 0.4
            let haloGlow = o.leadsOutside ? 0.12 + 0.25 * heat : 0.08
            halo.materials = [glowMaterial(AirflowColors.ui(rgb, brightness: haloGlow))]
            let hn = SCNNode(geometry: halo)
            hn.position = centre
            hn.eulerAngles.y = Float(along)
            node.addChildNode(hn)

            // the arrow
            let aim = SCNNode()
            aim.position = centre
            if o.leadsOutside {
                // in: along -normal (into the house). out: along +normal.
                let dx = flow > 0 ? -nx : nx
                let dz = flow > 0 ? -nz : nz
                aim.eulerAngles.y = Float(yawAngle(dx: dx, dz: dz))
                let size = 0.5 + 0.5 * min(1, abs(flow))
                let a = arrow(length: 0.7 + 0.5 * size, thickness: 0.09,
                              color: AirflowColors.ui(rgb, brightness: flow > 0 ? 1 : 0.75))
                a.position = SCNVector3(x: 0.1, y: 0, z: 0)
                if options.loops {             // a still scene (or Reduce Motion) keeps the arrow, not sliding
                    a.runAction(SCNAction.repeatForever(SCNAction.sequence([
                        SCNAction.moveBy(x: 0.22, y: 0, z: 0, duration: 0.9),
                        SCNAction.moveBy(x: -0.22, y: 0, z: 0, duration: 0.01),
                        SCNAction.wait(duration: 0.3),
                    ])))
                }
                aim.addChildNode(a)
            } else {
                // an interior gap: one arrow each way, so it reads as "air moves between rooms"
                aim.eulerAngles.y = Float(yawAngle(dx: nx, dz: nz))
                let colour = AirflowColors.ui(AirflowColors.violet, brightness: 0.9)
                let out = arrow(length: 0.55, thickness: 0.07, color: colour)
                out.position = SCNVector3(x: 0.12, y: 0, z: 0)
                aim.addChildNode(out)
                let back = arrow(length: 0.55, thickness: 0.07, color: colour)
                back.position = SCNVector3(x: -0.12, y: 0, z: 0)
                back.eulerAngles.y = .pi
                aim.addChildNode(back)
            }
            node.addChildNode(aim)

            guard options.showLabels else { continue }
            // Only the openings where the air really moves get words, so the picture stays readable.
            let text: String?
            let textColour: SIMD3<Double>
            if !o.leadsOutside {
                text = o.kind.label.uppercased()              // ARCHWAY / HALLWAY
                textColour = AirflowColors.violet
            } else if flow > 0.3 {
                text = "AIR IN"
                textColour = rgb
            } else if flow < -0.3 {
                text = "AIR OUT"
                textColour = AirflowColors.ice
            } else {
                text = nil                                    // a side wall: the arrow says enough
                textColour = AirflowColors.ice
            }
            if let text {
                let tag = label(text, size: 9, color: AirflowColors.ui(textColour, brightness: 1))
                tag.position = SCNVector3(x: centre.x, y: Float(span.bottom + span.height + 0.35), z: centre.z)
                node.addChildNode(tag)
            }

            // not labelled yet: say so, so it can be fixed on the Rooms & windows screen
            if !o.isLabeled {
                let ask = label("? NOT LABELLED", size: 9, color: AirflowColors.ui(AirflowColors.amber, brightness: 1))
                ask.position = SCNVector3(x: centre.x, y: Float(span.bottom + span.height + 0.72), z: centre.z)
                node.addChildNode(ask)
            }
        }
        return node
    }

    // MARK: 20 ft line

    /// One dashed amber line on the ground, 20 ft (SafetyRules.cpscFloorMeters, 6.1 m) from the
    /// house OUTLINE all the way around: the outline box (walls, rooms and attached garage, the box
    /// HouseModel.distanceToOutline(from:) measures to) grown by 20 ft, with corners rounded at a
    /// 20 ft radius. That is the CPSC distance the answer uses. It is not drawn around windows and
    /// doors: 20 ft from an opening is not enough when the wall next to it is closer.
    private static func outlineRing(_ house: HouseModel) -> SCNNode {
        let dashes = dashSegments(closed: house.twentyFootRing(), dash: 0.55, gap: 0.45)
        guard !dashes.isEmpty else { return SCNNode() }
        let halfWidth = 0.04
        var verts: [SCNVector3] = []
        var idx: [UInt32] = []
        for (p0, p1) in dashes {
            let x0 = Double(p0.x), z0 = Double(p0.y), x1 = Double(p1.x), z1 = Double(p1.y)
            let len = max(1e-6, hypot(x1 - x0, z1 - z0))
            // the side direction of this dash, on the ground
            let nx = -(z1 - z0) / len * halfWidth, nz = (x1 - x0) / len * halfWidth
            let base = UInt32(verts.count)
            verts.append(SCNVector3(x: Float(x0 - nx), y: 0.03, z: Float(z0 - nz)))
            verts.append(SCNVector3(x: Float(x0 + nx), y: 0.03, z: Float(z0 + nz)))
            verts.append(SCNVector3(x: Float(x1 - nx), y: 0.03, z: Float(z1 - nz)))
            verts.append(SCNVector3(x: Float(x1 + nx), y: 0.03, z: Float(z1 + nz)))
            idx += [base, base + 1, base + 2, base + 2, base + 1, base + 3]
        }
        let geo = SCNGeometry(sources: [SCNGeometrySource(vertices: verts)],
                              elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        // the board's amber at 80 %, softly glowing (kept amber: it carries meaning); double-sided
        geo.materials = [glowMaterial(AirflowColors.ui(AirflowColors.amber, brightness: 0.55))]
        return SCNNode(geometry: geo)
    }

    /// Cuts a closed line (the last point joins back to the first) into dashes `dash` metres long
    /// with `gap` metres between them, measured along the line. Each dash is given by its two end
    /// points (a dash that runs over a bend is drawn straight, which is fine for short dashes).
    static func dashSegments(closed pts: [CGPoint], dash: Double, gap: Double) -> [(CGPoint, CGPoint)] {
        guard pts.count >= 2, dash > 0, gap >= 0 else { return [] }
        let ring = pts + [pts[0]]
        // the distance along the line at each point
        var along: [Double] = [0]
        for i in 1..<ring.count {
            along.append(along[i - 1] + Double(hypot(ring[i].x - ring[i - 1].x, ring[i].y - ring[i - 1].y)))
        }
        guard let total = along.last, total > 0 else { return [] }
        // the point at distance s along the line
        func point(at s: Double) -> CGPoint {
            var i = 1
            while i < ring.count - 1 && along[i] < s { i += 1 }
            let span = along[i] - along[i - 1]
            let t = span > 0 ? min(max((s - along[i - 1]) / span, 0), 1) : 0
            let a = ring[i - 1], b = ring[i]
            return CGPoint(x: Double(a.x) + (Double(b.x) - Double(a.x)) * t,
                           y: Double(a.y) + (Double(b.y) - Double(a.y)) * t)
        }
        var out: [(CGPoint, CGPoint)] = []
        var s = 0.0
        while s < total && out.count < 4000 {
            out.append((point(at: s), point(at: min(s + dash, total))))
            s += dash + gap
        }
        return out
    }

    /// The point of the house outline box nearest to `p` (the point the 20 ft rule measures to), or
    /// nil for an empty plan. Inside the box it is `p` itself (distance 0).
    static func nearestOutlinePoint(to p: CGPoint, house: HouseModel) -> CGPoint? {
        guard let b = house.twentyFootOutlineBox else { return nil }
        return CGPoint(x: min(max(p.x, b.minX), b.maxX), y: min(max(p.y, b.minY), b.maxY))
    }

    // MARK: generator

    /// A small glowing ember box sitting on the ground, with an arrow showing where the
    /// exhaust points. The arrow is inside a child node called "generatorTurn", so the view
    /// can turn it while a finger is down without building anything again.
    static func buildGenerator(_ g: GeneratorPlacement, quality: HouseSceneQuality,
                               animates: Bool = true) -> SCNNode {
        let node = SCNNode()
        node.name = NodeName.generator
        node.position = SCNVector3(x: Float(g.position.x), y: 0, z: Float(g.position.y))

        let turn = SCNNode()                 // everything inside points along +x = exhaust
        turn.name = NodeName.generatorTurn
        turn.eulerAngles.y = Float(yawAngle(dx: cos(g.exhaustAngle), dz: sin(g.exhaustAngle)))
        node.addChildNode(turn)

        let body = SCNBox(width: 0.6, height: 0.45, length: 0.45, chamferRadius: 0.04)
        body.materials = [glowMaterial(AirflowColors.ui(AirflowColors.ember, brightness: 0.85))]
        let bodyNode = SCNNode(geometry: body)
        bodyNode.position = SCNVector3(x: 0, y: 0.23, z: 0)
        turn.addChildNode(bodyNode)

        // exhaust arrow
        let a = arrow(length: 1.3, thickness: 0.11, color: AirflowColors.ui(AirflowColors.ember, brightness: 1))
        a.position = SCNVector3(x: 0.3, y: 0.3, z: 0)
        turn.addChildNode(a)

        // a ring flat on the ground, so you can see exactly which square it stands on
        let ring = SCNTube(innerRadius: 0.62, outerRadius: 0.72, height: 0.01)
        ring.radialSegmentCount = 36
        ring.materials = [glowMaterial(AirflowColors.ui(AirflowColors.ember, brightness: 0.7))]
        let ringNode = SCNNode(geometry: ring)
        ringNode.position = SCNVector3(x: 0, y: 0.02, z: 0)
        node.addChildNode(ringNode)

        // a softly pulsing glow ball around it (still, on a scene that doesn't animate)
        let halo = SCNSphere(radius: 0.7)
        halo.segmentCount = 16
        halo.materials = [glowMaterial(AirflowColors.ui(AirflowColors.ember, brightness: 0.12))]
        let haloNode = SCNNode(geometry: halo)
        haloNode.position = SCNVector3(x: 0, y: 0.3, z: 0)
        let pulse = SCNAction.sequence([SCNAction.scale(to: 1.2, duration: 0.8),
                                        SCNAction.scale(to: 1.0, duration: 0.8)])
        if animates { haloNode.runAction(SCNAction.repeatForever(pulse)) }
        node.addChildNode(haloNode)

        if quality != .hero {
            let tag = label("GENERATOR", size: 9, color: AirflowColors.ui(AirflowColors.ember, brightness: 1))
            tag.position = SCNVector3(x: 0, y: 1.25, z: 0)
            node.addChildNode(tag)
        }
        return node
    }

    /// A dotted line from the generator to the nearest point of the house OUTLINE (walls, rooms and
    /// attached garage), with the distance in feet. That is the distance the 20 ft (6.1 m) CPSC
    /// minimum is measured with (HouseModel.distanceToOutline(from:)), and it is written next to it.
    static func buildDistanceMarker(from generator: CGPoint, house: HouseModel) -> SCNNode {
        let node = SCNNode()
        node.name = NodeName.distance
        let metres = house.distanceToOutline(from: generator)
        // A spot or plan that isn't a real number gives no marker: Int(...) below (and in
        // HouseDistanceCue.feet) traps on NaN and infinity.
        guard let o = nearestOutlinePoint(to: generator, house: house), metres.isFinite else { return node }
        // rounded down, and never "20 FT" while still under 20 ft (the same feet as the Place screen)
        let feet = HouseDistanceCue.feet(metres)
        // the same colours as the Place screen's cue (HouseDistanceCue): red under 3 ft, Warning
        // yellow under 20 ft, neutral beyond (never green: distance alone is not Lower risk)
        let rgb: SIMD3<Double>
        switch HouseDistanceCue(meters: metres) {
        case .tooClose: rgb = AirflowColors.danger
        case .under20ft: rgb = AirflowColors.warning
        case .clear: rgb = AirflowColors.ice
        }

        // a dotted line, drawn as short segments
        let a = SIMD3<Double>(Double(generator.x), 0.12, Double(generator.y))
        let b = SIMD3<Double>(Double(o.x), 0.12, Double(o.y))
        let steps = max(4, min(20_000, Int(min(metres / 0.35, 20_000))))
        var pts: [SCNVector3] = []
        for i in 0..<steps {
            let t0 = Double(i) / Double(steps)
            let t1 = t0 + 0.5 / Double(steps)
            let p0 = a + (b - a) * t0, p1 = a + (b - a) * t1
            pts.append(SCNVector3(x: Float(p0.x), y: Float(p0.y), z: Float(p0.z)))
            pts.append(SCNVector3(x: Float(p1.x), y: Float(p1.y), z: Float(p1.z)))
        }
        node.addChildNode(SCNNode(geometry: lineGeometry(pts, color: AirflowColors.ui(rgb, brightness: 0.9))))

        let text = "\(feet) FT FROM HOUSE · 20 FT MINIMUM"
        let tag = label(text, size: 9, color: AirflowColors.ui(rgb, brightness: 1))
        let mid = (a + b) / 2
        tag.position = SCNVector3(x: Float(mid.x), y: 0.75, z: Float(mid.z))
        node.addChildNode(tag)
        return node
    }

    // MARK: wind arrow

    private static func windArrow(_ inputs: AirflowInputs, field: AirflowVelocityField) -> SCNNode {
        let world = field.world
        let reach = Double(min(world.width, world.height)) / 2 - 2
        let base = SIMD3<Double>(Double(world.midX), 3.5, Double(world.midY)) - field.wind * reach
        let node = SCNNode()
        node.position = SCNVector3(x: Float(base.x), y: Float(base.y), z: Float(base.z))

        // A forecast hour with wind but no direction (Weather.windDirectionMissing), or a direction
        // that isn't a real number (GreenGates.directionIsMissing): its direction is only a
        // stand-in, so no arrow is drawn and the words say so.
        let directionMissing = GreenGates.directionIsMissing(inputs.weather)
        if !directionMissing {
            let turn = SCNNode()
            turn.eulerAngles.y = Float(yawAngle(dx: field.wind.x, dz: field.wind.z))
            node.addChildNode(turn)
            let a = arrow(length: 1.6, thickness: 0.16, color: AirflowColors.ui(AirflowColors.ice, brightness: 0.8))
            turn.addChildNode(a)
        }

        // The answer is the worst of several directions (Prediction.sweptWind): the arrow and the
        // plume show that direction, so the words name the sweep, never a forecast direction.
        let text: String
        if let swept = inputs.sweptWind {
            text = swept.sceneTag
        } else if directionMissing {
            text = "WIND \(USUnits.mphText(metersPerSecond: inputs.weather.windSpeed)) MPH · NO DIRECTION"
        } else {
            text = "WIND \(USUnits.mphText(metersPerSecond: inputs.weather.windSpeed)) MPH FROM \(inputs.weather.windFromCompass)"
        }
        let tag = label(text, size: 9, color: AirflowColors.ui(AirflowColors.ice, brightness: 0.85))
        tag.position = SCNVector3(x: 0, y: 0.6, z: 0)
        node.addChildNode(tag)
        return node
    }

    // MARK: streamlines

    /// Traces all the streamlines once, then draws them as glowing ribbons with flowing dashes,
    /// plus some beads that ride along them. Four kinds of line (Heme v2 board):
    ///   - orange: the generator's exhaust (ember #FF945C), cooling to peach as it mixes but
    ///     never turning white, so exhaust can always be told apart from air
    ///   - white: outdoor air arriving from upwind, white (#F6F6FE) fading to grey (#8C8C94)
    ///   - white leaving a wall: indoor air pushed OUT of a downwind opening
    ///   - violet inside the house: air moving from room to room through an archway or hallway
    private static func streamlines(_ inputs: AirflowInputs, field: AirflowVelocityField,
                                    options: HouseSceneOptions) -> SCNNode {
        var rng = SeededRandom(seed: 7)
        let step = 0.18
        let quality = options.quality
        // Reduce Motion: the dashes stay where they are and no beads ride the lines (a still picture)
        let moving = !options.reduceMotion

        // exhaust: starts at the muffler, each line with its own drift so the plume fans out
        var exhaust: [[SIMD3<Double>]] = []
        for _ in 0..<quality.exhaustLines {
            let style = AirflowVelocityField.LineStyle(side: (rng.next() + rng.next() - 1) * 0.45,
                                                       rise: rng.next() * 0.05,
                                                       phase: rng.next() * 6.28,
                                                       isExhaust: true)
            let jitter = SIMD3<Double>((rng.next() - 0.5) * 0.25, (rng.next() - 0.5) * 0.2, (rng.next() - 0.5) * 0.25)
            let path = field.trace(from: field.source + jitter, style: style, step: step, maxSteps: 170)
            if path.count > 3 { exhaust.append(path) }
        }

        // outdoor air: starts along the upwind edge of the yard, at different heights
        var air: [[SIMD3<Double>]] = []
        let world = field.world
        let centre = SIMD3<Double>(Double(world.midX), 0, Double(world.midY))
        let halfSize = Double(max(world.width, world.height)) / 2
        let upwind = centre - field.wind * (halfSize * 0.95)
        var tries = 0
        while air.count < quality.airLines && tries < quality.airLines * 3 {
            tries += 1
            let side = (rng.next() - 0.5) * 2 * halfSize
            let height = 0.3 + 4.2 * pow(rng.next(), 1.5)       // more lines near the ground
            let start = upwind + field.crossWind * side + SIMD3<Double>(0, height, 0)
            guard start.x > Double(world.minX) - 2, start.x < Double(world.maxX) + 2,
                  start.z > Double(world.minY) - 2, start.z < Double(world.maxY) + 2 else { continue }
            let style = AirflowVelocityField.LineStyle(side: (rng.next() - 0.5) * 0.08,
                                                       rise: 0,
                                                       phase: rng.next() * 6.28,
                                                       isExhaust: false)
            let path = field.trace(from: start, style: style, step: step, maxSteps: 240)
            if path.count > 3 { air.append(path) }
        }

        // indoor air leaving the downwind openings
        var outflow: [[SIMD3<Double>]] = []
        for vent in field.vents where vent.flow < -0.1 && outflow.count < maxOutflowLines {
            for _ in 0..<quality.outflowLinesPerOpening {
                let spread = SIMD3<Double>((rng.next() - 0.5) * 0.3, (rng.next() - 0.5) * 0.3, (rng.next() - 0.5) * 0.3)
                let style = AirflowVelocityField.LineStyle(side: (rng.next() - 0.5) * 0.3,
                                                           rise: 0.02,
                                                           phase: rng.next() * 6.28,
                                                           isExhaust: false)
                let start = vent.point + vent.normal * 0.2 + spread
                let path = field.trace(from: start, style: style, step: step, maxSteps: 120)
                if path.count > 3 { outflow.append(path) }
            }
        }

        let node = SCNNode()
        // exhaust: ember at the generator, cooling to peach and dimming by ~14 m of travel
        if !exhaust.isEmpty {
            let exhaustTex = streakTexture(from: AirflowColors.ember, to: AirflowColors.exhaustEnd, fadeTo: 0.35, glow: 1.0)
            node.addChildNode(SCNNode(geometry: ribbonGeometry(exhaust, width: 0.06, fadeLength: 14,
                                                                dashSpacing: 2.4, rng: &rng,
                                                                texture: exhaustTex, secondsPerDash: 1.1, slides: moving)))
        }
        // air: white flowing dashes on a soft white line, going grey as it travels (the grey
        // end is already the fade, so it never sinks into the black)
        if !air.isEmpty {
            let airTex = streakTexture(from: AirflowColors.airWhite, to: AirflowColors.airGrey, fadeTo: 1.0, glow: 0.72,
                                       gapLevel: 0.3)
            node.addChildNode(SCNNode(geometry: ribbonGeometry(air, width: 0.04, fadeLength: 40,
                                                                dashSpacing: 3.5, rng: &rng,
                                                                texture: airTex, secondsPerDash: 2.0, slides: moving)))
        }
        // leaving the house: a touch brighter than the arriving air, so you can see it go
        if !outflow.isEmpty {
            let outTex = streakTexture(from: AirflowColors.airWhite, to: AirflowColors.airGrey, fadeTo: 0.8, glow: 0.85,
                                       gapLevel: 0.3)
            node.addChildNode(SCNNode(geometry: ribbonGeometry(outflow, width: 0.045, fadeLength: 9,
                                                                dashSpacing: 2.0, rng: &rng,
                                                                texture: outTex, secondsPerDash: 1.3, slides: moving)))
        }

        // room to room, through the archways and hallways
        for (bucket, paths) in interiorPaths(inputs, quality: quality) {
            let heat = Double(bucket) / 3.0
            let tex = streakTexture(from: CFDPalette.rgb(heat), to: AirflowColors.violet, fadeTo: 0.5, glow: 0.8)
            node.addChildNode(SCNNode(geometry: ribbonGeometry(paths, width: 0.05, fadeLength: 8,
                                                                dashSpacing: 1.8, rng: &rng,
                                                                texture: tex, secondsPerDash: 1.6, slides: moving)))
            if moving, let first = paths.first {
                let bead = SCNSphere(radius: 0.06)
                bead.segmentCount = 8
                bead.materials = [glowMaterial(AirflowColors.ui(AirflowColors.violet, brightness: 1))]
                node.addChildNode(self.bead(on: first, geometry: bead, speed: max(0.8, field.speed), fadeTo: 0.2, rng: &rng))
            }
        }

        // beads riding along some of the lines
        let speed = max(1.2, field.speed * 2.2)
        let exhaustBead = SCNSphere(radius: 0.07)
        exhaustBead.segmentCount = 8
        exhaustBead.materials = [glowMaterial(AirflowColors.ui(AirflowColors.ember, brightness: 1))]
        for path in exhaust.prefix(moving ? quality.exhaustBeads : 0) {
            node.addChildNode(bead(on: path, geometry: exhaustBead, speed: speed, fadeTo: 0.1, rng: &rng))
        }
        let airBead = SCNSphere(radius: 0.045)
        airBead.segmentCount = 8
        airBead.materials = [glowMaterial(AirflowColors.ui(AirflowColors.airWhite, brightness: 0.8))]
        for path in air.prefix(moving ? quality.airBeads : 0) {
            node.addChildNode(bead(on: path, geometry: airBead, speed: speed, fadeTo: 0.3, rng: &rng))
        }
        return node
    }

    /// Smooth curves through every archway and hallway, from one room to the next.
    /// The air goes the way the wind is already pushing it through the house.
    /// Grouped 0...3 by how much CO the room it leaves has, so each group can have its colour.
    private static func interiorPaths(_ inputs: AirflowInputs, quality: HouseSceneQuality) -> [Int: [[SIMD3<Double>]]] {
        guard quality.interiorLinesPerGap > 0 else { return [:] }
        let house = inputs.house
        let b = house.planBlowVector(for: inputs.weather)              // turned by the plan's north
        let windX = Double(b.dx), windZ = Double(b.dy)
        var groups: [Int: [[SIMD3<Double>]]] = [:]

        var lines = 0
        for o in house.openings where !o.leadsOutside && lines < maxInteriorLines {
            lines += quality.interiorLinesPerGap
            let nx = Double(o.outwardNormal.dx), nz = Double(o.outwardNormal.dy)
            let ox = Double(o.position.x), oz = Double(o.position.y)
            // look 1.2 m out each side of the gap for the rooms it joins
            var endA = CGPoint(x: ox + nx * 1.6, y: oz + nz * 1.6)
            var endB = CGPoint(x: ox - nx * 1.6, y: oz - nz * 1.6)
            var heatA = 0.0, heatB = 0.0
            if let roomA = room(at: endA, in: house) {
                endA = roomA.center
                heatA = AirflowCOField.normalizedPPM(inputs.roomPPM[roomA.id] ?? 0)
            }
            if let roomB = room(at: endB, in: house) {
                endB = roomB.center
                heatB = AirflowCOField.normalizedPPM(inputs.roomPPM[roomB.id] ?? 0)
            }
            // which way does the air go? the way the wind is blowing through the house
            var from = endA, to = endB, heat = heatA
            if (Double(endB.x - endA.x) * windX + Double(endB.y - endA.y) * windZ) < 0 {
                from = endB; to = endA; heat = heatB
            }

            let span = AirflowVelocityField.openingSpan(o)
            let gapY = span.bottom + span.height * 0.55
            let bucket = max(0, min(3, Int((heat * 3).rounded())))
            for line in 0..<quality.interiorLinesPerGap {
                // spread the lines across the width of the gap
                let offset = (Double(line) - Double(quality.interiorLinesPerGap - 1) / 2) * (o.width * 0.3)
                let sideX = -nz * offset, sideZ = nx * offset
                let a = SIMD3<Double>(Double(from.x) + sideX, gapY, Double(from.y) + sideZ)
                let m = SIMD3<Double>(ox + sideX, gapY, oz + sideZ)
                let c = SIMD3<Double>(Double(to.x) + sideX, gapY, Double(to.y) + sideZ)
                var path: [SIMD3<Double>] = []
                let steps = 26
                for i in 0...steps {
                    let t = Double(i) / Double(steps)
                    let u = 1 - t
                    path.append(a * (u * u) + m * (2 * u * t) + c * (t * t))
                }
                groups[bucket, default: []].append(path)
            }
        }
        return groups
    }

    /// Which room is at this spot on the plan?
    private static func room(at p: CGPoint, in house: HouseModel) -> HouseModel.Room? {
        house.rooms.first { $0.rect.insetBy(dx: -0.3, dy: -0.3).contains(p) }
    }

    /// The streak picture that slides along the lines.
    /// Left -> right (u) = one dash: dim tail ... bright head, then a gap. It repeats.
    /// Top -> bottom (v) = how far the air has travelled: start colour ... end colour.
    /// The picture is mirrored top/bottom, and we only use its top half (v from 0 to 0.5).
    /// That way it looks right whichever way up SceneKit reads textures.
    /// `gapLevel` is how bright the line is between dashes (0...1 of the dash), so a line can
    /// stay visible as a soft base with the bright dash flowing along it (the board's look).
    private static func streakTexture(from a: SIMD3<Double>, to b: SIMD3<Double>, fadeTo: Double, glow: Double,
                                      gapLevel: Double = 0.16) -> UIImage {
        // The same few pictures every rebuild (about 4,000 one-pixel fills each): paint each once.
        let key = "\(a.x),\(a.y),\(a.z)|\(b.x),\(b.y),\(b.z)|\(fadeTo)|\(glow)|\(gapLevel)" as NSString
        if let kept = streakTextures.object(forKey: key) { return kept }
        let image = paintStreakTexture(from: a, to: b, fadeTo: fadeTo, glow: glow, gapLevel: gapLevel)
        streakTextures.setObject(image, forKey: key)
        return image
    }

    /// Streak pictures already painted, by their colours and levels (NSCache: thread-safe, and
    /// the system may empty it when memory is low; they are then simply painted again).
    private static let streakTextures = NSCache<NSString, UIImage>()

    /// Most outflow streamlines in one scene, and most room-to-room lines (far above any real
    /// house: about 15 downwind openings x 4, 20 archways x 3), so a damaged plan with thousands of
    /// openings cannot build an endless scene.
    private static let maxOutflowLines = 400
    private static let maxInteriorLines = 300

    private static func paintStreakTexture(from a: SIMD3<Double>, to b: SIMD3<Double>, fadeTo: Double,
                                           glow: Double, gapLevel: Double) -> UIImage {
        let w = 128, h = 33
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format)
        return renderer.image { ctx in
            for row in 0..<h {
                let y = Double(row) / Double(h - 1)
                let travel = 1 - abs(1 - 2 * y)          // 0 at top, 1 in the middle, 0 at bottom
                let base = a + (b - a) * travel
                let fade = 1 - (1 - fadeTo) * travel
                for col in 0..<w {
                    let f = Double(col) / Double(w)
                    let dash = f < 0.45 ? 0 : pow((f - 0.45) / 0.55, 2.2)
                    var colour = base
                    if f > 0.9 { colour = base + (AirflowColors.white - base) * 0.5 }   // white-hot head
                    let k = (gapLevel + (1 - gapLevel) * dash) * fade * glow
                    AirflowColors.ui(colour, brightness: k).setFill()
                    ctx.fill(CGRect(x: col, y: row, width: 1, height: 1))
                }
            }
        }
    }

    /// All the streamlines of one kind as ONE geometry (one draw call). Each line is a thin
    /// "plus"-shaped ribbon (two flat strips at right angles) so it shows from every camera angle.
    /// u = distance along the line / dashSpacing (+ a random shift per line), so the dashes
    /// don't all line up. The material's texture is slid along u forever: that's the flow.
    private static func ribbonGeometry(_ paths: [[SIMD3<Double>]], width: Double, fadeLength: Double,
                                       dashSpacing: Double, rng: inout SeededRandom,
                                       texture: UIImage, secondsPerDash: Double,
                                       slides: Bool = true) -> SCNGeometry {
        var verts: [SCNVector3] = []
        var uvs: [CGPoint] = []
        var idx: [UInt32] = []
        let up = SIMD3<Double>(0, 1, 0)

        for path in paths {
            let n = path.count
            guard n > 1 else { continue }
            let shift = rng.next() * 10
            var travelled = 0.0
            let first = UInt32(verts.count)
            for i in 0..<n {
                if i > 0 { travelled += simd_length(path[i] - path[i - 1]) }
                // direction of the line here
                let ahead = path[min(n - 1, i + 1)], behind = path[max(0, i - 1)]
                var dir = ahead - behind
                let dl = simd_length(dir)
                dir = dl > 0.000001 ? dir / dl : SIMD3<Double>(1, 0, 0)
                // two sideways directions at right angles to the line and to each other
                var side1 = simd_cross(dir, up)
                let s1 = simd_length(side1)
                side1 = s1 > 0.000001 ? side1 / s1 : SIMD3<Double>(1, 0, 0)
                let side2 = simd_normalize(simd_cross(dir, side1))
                // thinner at both ends
                let taper = min(1, Double(i) / 4 + 0.25, Double(n - 1 - i) / 4 + 0.25)
                let half = width / 2 * taper
                let p = path[i]
                // (four appends, not a loop over a new 4-point array: no allocation per point)
                let q0 = p - side1 * half, q1 = p + side1 * half
                let q2 = p - side2 * half, q3 = p + side2 * half
                verts.append(SCNVector3(x: Float(q0.x), y: Float(q0.y), z: Float(q0.z)))
                verts.append(SCNVector3(x: Float(q1.x), y: Float(q1.y), z: Float(q1.z)))
                verts.append(SCNVector3(x: Float(q2.x), y: Float(q2.y), z: Float(q2.z)))
                verts.append(SCNVector3(x: Float(q3.x), y: Float(q3.y), z: Float(q3.z)))
                let u = travelled / dashSpacing + shift
                let v = 0.01 + 0.48 * min(1, travelled / fadeLength)
                let uv = CGPoint(x: u, y: v)
                for _ in 0..<4 { uvs.append(uv) }
            }
            // join point i to point i+1 with two quads (one per strip)
            for i in 0..<(n - 1) {
                let a = first + UInt32(i * 4), b = a + 4
                idx += [a, a + 1, b, b, a + 1, b + 1]                 // strip 1
                idx += [a + 2, a + 3, b + 2, b + 2, a + 3, b + 3]     // strip 2
            }
        }

        let geo = SCNGeometry(sources: [SCNGeometrySource(vertices: verts),
                                        SCNGeometrySource(textureCoordinates: uvs)],
                              elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        let m = glowMaterial(.white)
        m.diffuse.contents = texture
        m.diffuse.wrapS = .repeat
        m.diffuse.wrapT = .clamp
        // THE FLOW: slide the texture one whole dash along the lines, over and over.
        // (The texture coordinate u gets +offset; going from 0 to -1 makes the dashes move
        // forward along the line, from the generator / upwind side toward downwind.)
        // Not with Reduce Motion (slides == false): the dashes then stand still.
        if slides {
            let slide = CABasicAnimation(keyPath: "contentsTransform")
            slide.fromValue = NSValue(scnMatrix4: SCNMatrix4Identity)
            slide.toValue = NSValue(scnMatrix4: SCNMatrix4MakeTranslation(-1, 0, 0))
            slide.duration = secondsPerDash
            slide.repeatCount = .infinity
            m.diffuse.addAnimation(slide, forKey: "flow")
        }
        geo.materials = [m]
        return geo
    }

    /// A little glowing ball that rides along one streamline, fades, then starts again.
    private static func bead(on path: [SIMD3<Double>], geometry: SCNGeometry, speed: Double,
                             fadeTo: Double, rng: inout SeededRandom) -> SCNNode {
        let node = SCNNode(geometry: geometry)
        let start = path[0]
        node.position = SCNVector3(x: Float(start.x), y: Float(start.y), z: Float(start.z))
        node.opacity = 0

        // hop along every 3rd point
        var moves: [SCNAction] = []
        var total = 0.0
        var last = start
        var i = 3
        while i < path.count {
            let p = path[i]
            let dt = max(0.01, simd_length(p - last) / speed)
            moves.append(SCNAction.move(to: SCNVector3(x: Float(p.x), y: Float(p.y), z: Float(p.z)), duration: dt))
            total += dt
            last = p
            i += 3
        }
        guard !moves.isEmpty else { return node }
        let ride = SCNAction.group([SCNAction.sequence(moves),
                                    SCNAction.fadeOpacity(to: CGFloat(fadeTo), duration: total)])
        let loop = SCNAction.sequence([
            SCNAction.move(to: SCNVector3(x: Float(start.x), y: Float(start.y), z: Float(start.z)), duration: 0),
            SCNAction.fadeOpacity(to: 1, duration: 0.1),
            ride,
            SCNAction.fadeOpacity(to: 0, duration: 0.2),
        ])
        node.runAction(SCNAction.sequence([SCNAction.wait(duration: rng.next() * total),
                                           SCNAction.repeatForever(loop)]))
        return node
    }

    // MARK: small helpers

    /// An arrow lying along the node's +x axis: a thin shaft and a cone tip.
    static func arrow(length: Double, thickness: Double, color: UIColor) -> SCNNode {
        let node = SCNNode()
        let head = thickness * 2.2
        let shaftLength = max(0.05, length - head)
        let material = glowMaterial(color)

        let shaft = SCNCylinder(radius: CGFloat(thickness * 0.35), height: CGFloat(shaftLength))
        shaft.materials = [material]
        let shaftNode = SCNNode(geometry: shaft)
        shaftNode.eulerAngles.z = -.pi / 2                     // the cylinder's own y axis -> +x
        shaftNode.position = SCNVector3(x: Float(shaftLength / 2), y: 0, z: 0)
        node.addChildNode(shaftNode)

        let tip = SCNCone(topRadius: 0, bottomRadius: CGFloat(thickness), height: CGFloat(head))
        tip.materials = [material]
        let tipNode = SCNNode(geometry: tip)
        tipNode.eulerAngles.z = -.pi / 2
        tipNode.position = SCNVector3(x: Float(shaftLength + head / 2), y: 0, z: 0)
        node.addChildNode(tipNode)
        return node
    }

    /// A glowing material: ignores lights, adds its colour on top of what's behind it
    /// (so overlapping glows get brighter), and never hides things behind it.
    static func glowMaterial(_ color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        m.blendMode = .add
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        return m
    }

    /// Straight line segments: points come in pairs (start, end).
    static func lineGeometry(_ pairs: [SCNVector3], color: UIColor) -> SCNGeometry {
        let idx = (0..<pairs.count).map { UInt32($0) }
        let geo = SCNGeometry(sources: [SCNGeometrySource(vertices: pairs)],
                              elements: [SCNGeometryElement(indices: idx, primitiveType: .line)])
        geo.materials = [glowMaterial(color)]
        return geo
    }

    /// Floating text that always turns to face the camera.
    static func label(_ string: String, size: CGFloat, color: UIColor) -> SCNNode {
        let text = SCNText(string: string, extrusionDepth: 0)
        text.font = UIFont.monospacedSystemFont(ofSize: size, weight: .semibold)
        text.flatness = 0.2
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        m.isDoubleSided = true
        m.readsFromDepthBuffer = false       // always drawn on top, so it stays readable
        m.writesToDepthBuffer = false
        text.materials = [m]

        let textNode = SCNNode(geometry: text)
        let (low, high) = text.boundingBox
        textNode.pivot = SCNMatrix4MakeTranslation((low.x + high.x) / 2, (low.y + high.y) / 2, 0)
        textNode.scale = SCNVector3(x: 0.025, y: 0.025, z: 0.025)
        textNode.renderingOrder = 100

        let holder = SCNNode()
        holder.addChildNode(textNode)
        holder.constraints = [SCNBillboardConstraint()]
        return holder
    }

    /// The turn around the up axis that points a node's +x along (dx, dz) on the ground.
    /// (Turning by angle t sends +x to (cos t, -sin t) in (x, z), so t = atan2(-dz, dx).)
    static func yawAngle(dx: Double, dz: Double) -> Double {
        atan2(-dz, dx)
    }
}

// MARK: - The world, kept between rebuilds

/// The house, the yard and the airflow as one node that stays in the scene, with each part
/// remembered next to the inputs it was built from (HouseSceneBuilder.update). Kept parts never
/// leave the scene, so their sliding dashes, beads and arrows carry on without a jump.
/// Used on the main thread only (the scene's coordinator owns it).
final class HouseSceneWorld {
    let root = SCNNode()

    private struct Slot {
        let key: Any
        let node: SCNNode?
    }
    private var slots: [String: Slot] = [:]

    /// The part called `name`: the one already in the world when it was built from an equal
    /// `key` (fresh == false), otherwise a new one from `build`, not yet in the world (fresh ==
    /// true; the old one is stopped and taken out).
    fileprivate func part<Key: Equatable>(_ name: String, key: Key,
                                          build: () -> SCNNode?) -> (node: SCNNode?, fresh: Bool) {
        if let slot = slots[name], let old = slot.key as? Key, old == key {
            return (slot.node, false)
        }
        drop(name)
        let node = build()
        slots[name] = Slot(key: key, node: node)
        return (node, true)
    }

    /// Takes the part called `name` out of the world (a part this update doesn't show).
    fileprivate func drop(_ name: String) {
        guard let slot = slots.removeValue(forKey: name), let node = slot.node else { return }
        Self.stop(node)
    }

    /// Empties the world (the scene is going away).
    func clear() {
        for slot in slots.values {
            if let node = slot.node { Self.stop(node) }
        }
        slots.removeAll()
    }

    /// Stops a part's looping actions and takes it out, as the old full rebuild did.
    private static func stop(_ node: SCNNode) {
        node.enumerateHierarchy { child, _ in child.removeAllActions() }
        node.removeFromParentNode()
    }
}

// MARK: - The 20 ft line, shared by the 3D scene, the flat plan and AR placement

extension HouseModel {
    /// The building outline box the 20 ft rule is measured from, in plan metres (y down the plan):
    /// exactly the box HouseModel.distanceToOutline(from:) uses (RoomFeatures.buildingRect: every
    /// wall end, every room box and every attached garage). nil for an empty plan.
    var twentyFootOutlineBox: CGRect? {
        guard !walls.isEmpty || !rooms.isEmpty || !garageRects.isEmpty else { return nil }
        let r = RoomFeatures.buildingRect(self)          // the model's map: y points north
        guard r.x0.isFinite, r.x1.isFinite, r.y0.isFinite, r.y1.isFinite else { return nil }
        return CGRect(x: r.x0, y: -r.y1, width: r.x1 - r.x0, height: r.y1 - r.y0)
    }

    /// Points on the 20 ft line, going once around the house: every point exactly
    /// SafetyRules.cpscFloorMeters from the outline box, so the box grown by 20 ft with its corners
    /// rounded at a 20 ft radius (the same line as the Results map's 20 FT line). `perCorner` steps
    /// on each quarter circle. The line is closed: the last point joins back to the first.
    /// Empty for an empty plan.
    func twentyFootRing(perCorner: Int = 12) -> [CGPoint] {
        guard let b = twentyFootOutlineBox else { return [] }
        let r = SafetyRules.cpscFloorMeters
        let n = max(1, perCorner)
        // each corner of the box, and where its quarter circle starts (plan angles: 0 = +x, 90 = +y)
        let corners: [(centre: CGPoint, start: Double)] = [
            (CGPoint(x: b.maxX, y: b.maxY), 0),
            (CGPoint(x: b.minX, y: b.maxY), Double.pi / 2),
            (CGPoint(x: b.minX, y: b.minY), Double.pi),
            (CGPoint(x: b.maxX, y: b.minY), 3 * Double.pi / 2),
        ]
        var pts: [CGPoint] = []
        for corner in corners {
            for i in 0...n {
                let a = corner.start + Double(i) / Double(n) * Double.pi / 2
                pts.append(CGPoint(x: Double(corner.centre.x) + cos(a) * r,
                                   y: Double(corner.centre.y) + sin(a) * r))
            }
        }
        return pts
    }
}
