import Foundation
import CoreGraphics

/// How the house was scanned.
///
/// Indoor: you walk through the rooms, so the scan sees the inside of the walls. Everything the phone
/// did not see is "space we know nothing about" - it may be another room, not the outdoors.
/// Outdoor: you walk around the outside of the house, so every wall the scan sees is an outside wall
/// and every window and door it finds really does open to the outdoors.
enum ScanMode: String, Codable, CaseIterable {
    case indoor, outdoor

    var label: String {
        switch self {
        case .indoor: return "Indoor scan"
        case .outdoor: return "Outdoor scan"
        }
    }
}

/// A top-down plan of the house, in metres. x grows to the right, y grows down the screen.
/// Built from the LiDAR scan (see ScanConverter) or the demo house below.
struct HouseModel: Codable, Equatable {
    var walls: [Wall]
    var openings: [Opening]
    var rooms: [Room]
    /// Attached garage (or other non-living parts) as rectangles. Not rooms, but part of the
    /// building outline the wind flows around (FEATURE_SPEC.md: house_rect includes the garage).
    var garageRects: [CGRect] = []
    /// How this plan was scanned. Old saved plans have no scan mode, so they read back as indoor.
    var scanMode: ScanMode = .indoor

    /// Where true north is on this plan. Definition (the one number every wind calculation uses):
    /// the TRUE compass bearing, in degrees clockwise from true north, of the plan's screen-up
    /// direction (-y). 0 = the top of the plan points north, 90 = it points east, 270 = west.
    /// nil = nobody knows (an old saved plan, or the compass never gave a usable reading).
    /// The plan itself comes from ARKit, whose axes point wherever the phone faced when the scan
    /// started, so this is NOT 0 for a real scan. See HouseNorth.swift for the conversions.
    var planNorthDeg: Double?
    /// How sure we are of planNorthDeg, in degrees either way (the compass's own headingAccuracy,
    /// or the spread of its readings during the scan, whichever is worse). nil = not measured.
    var northAccuracyDeg: Double?
    /// Where planNorthDeg came from. Old saved plans have none.
    var northSource: NorthSource = .unknown
    /// The answer to "Attached garage?" (asked with the openings and on the Place screen).
    /// nil = not answered yet: then nothing is Lower risk (GreenGates.garageBlock). true with no
    /// garage in garageRects is not Lower risk either: the 20 ft outline must include the garage.
    /// Old saved plans have none, so they read back as nil and the question is asked.
    var attachedGarage: Bool?
    /// The answer to "Whole home in the plan?" (every floor, and every room where someone sleeps).
    /// A scan covers one floor, so upstairs bedrooms can be missing. nil = not answered yet. Only
    /// Yes allows Lower risk (GreenGates.wholeHomeBlock). Old saved plans read back as nil.
    var wholeHomeInPlan: WholeHomeAnswer?
    /// The answer to "Basement?". A scan puts its lowest floor at 0 m, so the plan alone can't
    /// show a basement. nil = not answered yet. Only No allows Lower risk (GreenGates.basementBlock).
    /// Old saved plans read back as nil.
    var hasBasement: Bool?
    /// The answer to "Windows & doors as marked?" (which ones are open while it runs). nil = not
    /// answered yet. Only Yes allows Lower risk, and only while the openings marked open are still
    /// the ones confirmed (openingsConfirmedOpenIDs). See GreenGates.openingsBlock.
    var openingsAsMarked: Bool?
    /// The openings that were marked open (and lead outside) when the user answered Yes above.
    /// If the marks change after that (in Rooms, or on Check the openings), the answer no longer
    /// holds and the question is asked again.
    var openingsConfirmedOpenIDs: [UUID]?
    /// True when walls, rooms, openings or garage boxes with impossible numbers (not real numbers,
    /// or far bigger than any house: see `maxSideM`) were taken out of this plan when it was read
    /// or converted from a scan (`withoutBadItems`). What is left is fine for the CO model, but the
    /// plan is not the house any more, so GreenGates calls the scan broken: never Lower risk. It is
    /// saved with the plan, so it stays until the next scan. Old saved plans have none (false).
    var droppedBadItems: Bool = false

    /// "Whole home in the plan?": Yes / No / Not sure.
    enum WholeHomeAnswer: String, Codable, CaseIterable {
        case yes, no, notSure
    }

    init(walls: [Wall], openings: [Opening], rooms: [Room],
         garageRects: [CGRect] = [], scanMode: ScanMode = .indoor,
         planNorthDeg: Double? = nil, northAccuracyDeg: Double? = nil, northSource: NorthSource = .unknown,
         attachedGarage: Bool? = nil, wholeHomeInPlan: WholeHomeAnswer? = nil, hasBasement: Bool? = nil,
         openingsAsMarked: Bool? = nil, openingsConfirmedOpenIDs: [UUID]? = nil,
         droppedBadItems: Bool = false) {
        self.walls = walls
        self.openings = openings
        self.rooms = rooms
        self.garageRects = garageRects
        self.scanMode = scanMode
        self.planNorthDeg = planNorthDeg
        self.northAccuracyDeg = northAccuracyDeg
        self.northSource = northSource
        self.attachedGarage = attachedGarage
        self.wholeHomeInPlan = wholeHomeInPlan
        self.hasBasement = hasBasement
        self.openingsAsMarked = openingsAsMarked
        self.openingsConfirmedOpenIDs = openingsConfirmedOpenIDs
        self.droppedBadItems = droppedBadItems
    }

    /// Old house_plan.json files were saved before scanMode existed, so anything new is read with
    /// decodeIfPresent and falls back to a sensible value. That way an old plan still opens.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        walls = try c.decode([Wall].self, forKey: .walls)
        openings = try c.decode([Opening].self, forKey: .openings)
        rooms = try c.decode([Room].self, forKey: .rooms)
        garageRects = try c.decodeIfPresent([CGRect].self, forKey: .garageRects) ?? []
        scanMode = try c.decodeIfPresent(ScanMode.self, forKey: .scanMode) ?? .indoor
        // Plans saved before north was recorded: north is unknown, and the app asks for it.
        planNorthDeg = try c.decodeIfPresent(Double.self, forKey: .planNorthDeg)
        northAccuracyDeg = try c.decodeIfPresent(Double.self, forKey: .northAccuracyDeg)
        northSource = (try? c.decodeIfPresent(NorthSource.self, forKey: .northSource)) ?? .unknown
        if planNorthDeg == nil { northSource = .unknown }
        // Plans saved before the garage question: not answered (nil), so the app asks.
        attachedGarage = try c.decodeIfPresent(Bool.self, forKey: .attachedGarage)
        // Plans saved before the other home questions: not answered (nil), so the app asks. An
        // answer this version doesn't know reads back as not answered too.
        wholeHomeInPlan = (try? c.decodeIfPresent(WholeHomeAnswer.self, forKey: .wholeHomeInPlan)) ?? nil
        hasBasement = try c.decodeIfPresent(Bool.self, forKey: .hasBasement)
        openingsAsMarked = try c.decodeIfPresent(Bool.self, forKey: .openingsAsMarked)
        openingsConfirmedOpenIDs = try c.decodeIfPresent([UUID].self, forKey: .openingsConfirmedOpenIDs)
        droppedBadItems = try c.decodeIfPresent(Bool.self, forKey: .droppedBadItems) ?? false
        // A damaged file (a wall 1e9 m long, a room of 1e300 m) must never reach the CO model:
        // RoomFeatures samples every outside wall each metre, so it would hang. Bad items are left
        // out here and the plan is marked (droppedBadItems), so it is never Lower risk. A normal
        // plan comes back exactly as saved.
        self = withoutBadItems()
    }

    enum CodingKeys: String, CodingKey {
        case walls, openings, rooms, garageRects, scanMode
        case planNorthDeg, northAccuracyDeg, northSource
        case attachedGarage
        case wholeHomeInPlan, hasBasement, openingsAsMarked, openingsConfirmedOpenIDs
        case droppedBadItems
    }

    struct Wall: Codable, Equatable, Identifiable {
        var id = UUID()
        var start: CGPoint
        var end: CGPoint
        var isExterior: Bool = true
        /// Does the far side of this wall really face the outdoors? Same thing as isExterior, but the
        /// user can correct it: in an indoor scan a wall with nothing scanned behind it looks like an
        /// outside wall even when the space behind it is just a room nobody scanned.
        var facesOutside: Bool = true
        /// "Shared with a neighbor" (a party wall of a townhouse or duplex). Only an outside wall can
        /// be shared; it stays isExterior. It does NOT change any CO model input (model 3.0 counts
        /// party walls as outside walls, see RoomFeatures.extWallPieces); it keeps generator spots
        /// off the neighbor's side and outside openings off the wall (SharedWalls.swift).
        /// Old saved plans have none, so they read back as false.
        var isShared: Bool = false

        init(id: UUID = UUID(), start: CGPoint, end: CGPoint,
             isExterior: Bool = true, facesOutside: Bool? = nil, isShared: Bool = false) {
            self.id = id
            self.start = start
            self.end = end
            self.isExterior = isExterior
            self.facesOutside = facesOutside ?? isExterior
            self.isShared = isShared && isExterior
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            start = try c.decode(CGPoint.self, forKey: .start)
            end = try c.decode(CGPoint.self, forKey: .end)
            isExterior = try c.decodeIfPresent(Bool.self, forKey: .isExterior) ?? true
            facesOutside = try c.decodeIfPresent(Bool.self, forKey: .facesOutside) ?? isExterior
            // Plans saved before shared walls: not shared. Only an outside wall can be shared.
            isShared = (try c.decodeIfPresent(Bool.self, forKey: .isShared) ?? false) && isExterior
        }

        enum CodingKeys: String, CodingKey {
            case id, start, end, isExterior, facesOutside, isShared
        }
    }

    /// What kind of hole in the wall this is. `opening` is the old name for an archway: scans saved
    /// before archways had their own name still read back as `opening`, and it counts as an archway.
    enum OpeningKind: String, Codable, CaseIterable {
        case window, door, opening, vent, archway, hallway

        var label: String {
            switch self {
            case .window: return "Window"
            case .door: return "Door"
            case .opening: return "Archway"
            case .vent: return "Vent"
            case .archway: return "Archway"
            case .hallway: return "Hallway"
            }
        }

        /// True for the kinds that join two parts of the inside of the house. Outside air does not
        /// come in through these, so by default they do not lead outside.
        /// Legacy `.opening` counts as an archway here.
        var isInteriorByDefault: Bool {
            switch self {
            case .window, .door, .vent: return false
            case .opening, .archway, .hallway: return true
            }
        }
    }

    struct Opening: Codable, Equatable, Identifiable {
        var id = UUID()
        var kind: OpeningKind
        var position: CGPoint           // centre, top-down
        var outwardNormal: CGVector     // unit vector pointing out of the house
        var width: Double               // metres
        var sillHeight: Double          // metres above floor (doors = 0)
        var roomID: UUID?
        /// Is it open tonight (e.g. a window cracked for the extension cord)? Closed openings
        /// count as part of the wall's normal leakage, open ones are modelled separately.
        var isOpen: Bool = false
        /// Open area in m2 (window: width x how far it is opened; door: width x 2 m x fraction).
        var openArea: Double = 0
        /// True only when this opening joins the scanned space to the outdoors. An archway into the
        /// hallway, or a doorway into a room nobody scanned, is NOT a way in for outside air, so it
        /// is false there. Only openings with this set true feed the CO model.
        var leadsOutside: Bool = true
        /// True once the user has confirmed what this opening is. Until then the app shows a
        /// "needs checking" badge, because RoomPlan's guess may be wrong.
        var isLabeled: Bool = false

        /// `leadsOutside: nil` means "work it out from the kind": a window, door or vent leads
        /// outside, an archway or hallway does not.
        init(id: UUID = UUID(), kind: OpeningKind, position: CGPoint, outwardNormal: CGVector,
             width: Double, sillHeight: Double, roomID: UUID? = nil,
             isOpen: Bool = false, openArea: Double = 0,
             leadsOutside: Bool? = nil, isLabeled: Bool = false) {
            self.id = id
            self.kind = kind
            self.position = position
            self.outwardNormal = outwardNormal
            self.width = width
            self.sillHeight = sillHeight
            self.roomID = roomID
            self.isOpen = isOpen
            self.openArea = openArea
            self.leadsOutside = leadsOutside ?? !kind.isInteriorByDefault
            self.isLabeled = isLabeled
        }

        /// Old saved plans have no leadsOutside and no isLabeled, so both fall back to the kind.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            kind = try c.decode(OpeningKind.self, forKey: .kind)
            position = try c.decode(CGPoint.self, forKey: .position)
            outwardNormal = try c.decode(CGVector.self, forKey: .outwardNormal)
            width = try c.decode(Double.self, forKey: .width)
            sillHeight = try c.decode(Double.self, forKey: .sillHeight)
            roomID = try c.decodeIfPresent(UUID.self, forKey: .roomID)
            isOpen = try c.decodeIfPresent(Bool.self, forKey: .isOpen) ?? false
            openArea = try c.decodeIfPresent(Double.self, forKey: .openArea) ?? 0
            leadsOutside = try c.decodeIfPresent(Bool.self, forKey: .leadsOutside) ?? !kind.isInteriorByDefault
            isLabeled = try c.decodeIfPresent(Bool.self, forKey: .isLabeled) ?? false
        }

        enum CodingKeys: String, CodingKey {
            case id, kind, position, outwardNormal, width, sillHeight, roomID
            case isOpen, openArea, leadsOutside, isLabeled
        }
    }

    struct Room: Codable, Equatable, Identifiable {
        var id = UUID()
        var name: String
        var center: CGPoint
        var size: CGSize
        var isBedroom: Bool
        /// Floor height above the ground in metres (0 = ground floor, about 2.7 = upstairs).
        var floorZ: Double = 0
        /// Room height in metres (2.44 if unknown).
        var ceilingHeight: Double = 2.44
        var rect: CGRect { CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                                  width: size.width, height: size.height) }

        init(id: UUID = UUID(), name: String, center: CGPoint, size: CGSize, isBedroom: Bool,
             floorZ: Double = 0, ceilingHeight: Double = 2.44) {
            self.id = id
            self.name = name
            self.center = center
            self.size = size
            self.isBedroom = isBedroom
            self.floorZ = floorZ
            self.ceilingHeight = ceilingHeight
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            name = try c.decode(String.self, forKey: .name)
            center = try c.decode(CGPoint.self, forKey: .center)
            size = try c.decode(CGSize.self, forKey: .size)
            isBedroom = try c.decodeIfPresent(Bool.self, forKey: .isBedroom) ?? false
            floorZ = try c.decodeIfPresent(Double.self, forKey: .floorZ) ?? 0
            ceilingHeight = try c.decodeIfPresent(Double.self, forKey: .ceilingHeight) ?? 2.44
        }

        enum CodingKeys: String, CodingKey {
            case id, name, center, size, isBedroom, floorZ, ceilingHeight
        }
    }

    var bounds: CGRect {
        var pts = walls.flatMap { [$0.start, $0.end] }
        if pts.isEmpty { pts = rooms.map(\.center) }
        guard let first = pts.first else { return .zero }
        var r = CGRect(origin: first, size: .zero)
        for p in pts { r = r.union(CGRect(origin: p, size: .zero)) }
        return r
    }

    /// Outline of the whole building, including an attached garage.
    var buildingBounds: CGRect {
        garageRects.reduce(bounds) { $0.union($1) }
    }

    /// The openings that really join the house to the outdoors. These are the only ones outside air
    /// (and the generator's exhaust) can come in through, so they are the ones the CO model uses.
    var outsideOpenings: [Opening] {
        openings.filter(\.leadsOutside)
    }

    /// The openings the user has not confirmed yet. RoomPlan cannot tell an archway into the hallway
    /// from a doorway to the outside, so these need a look in OpeningLabelView.
    var unlabeledOpenings: [Opening] {
        openings.filter { !$0.isLabeled }
    }

    /// The openings marked open that lead outside: the ones the CO model treats as open
    /// (RoomFeatures: isOpen && leadsOutside). Sorted, so the list is the same every time.
    var markedOpenOutsideIDs: [UUID] {
        openings.filter { $0.isOpen && $0.leadsOutside }.map(\.id).sorted { $0.uuidString < $1.uuidString }
    }

    /// True when the user answered Yes to "Windows & doors as marked?" and the openings marked open
    /// are still exactly the ones they confirmed.
    var openingsMarksConfirmed: Bool {
        guard openingsAsMarked == true, let ids = openingsConfirmedOpenIDs else { return false }
        return Set(ids) == Set(markedOpenOutsideIDs)
    }

    /// What "there is no opening that leads outside" counts as, in metres. It is a real number on
    /// purpose, not infinity: screens turn this distance into feet with Int(), and Int(infinity)
    /// crashes the app. Anything this far away is further than any yard, so every rule that asks
    /// "is it at least 20 ft away?" gives the same answer as infinity would.
    static let noOpeningDistance = 1_000.0

    /// Distance from a point to the nearest opening that leads outside (a window, door or vent).
    /// Archways and hallways are left out on purpose: the 20 ft rule is about how far the generator
    /// is from a way into the house, and an archway in the middle of the house is not one.
    /// With no openings that lead outside at all, the answer is `noOpeningDistance`.
    func nearestOpeningDistance(from p: CGPoint) -> Double {
        let best = outsideOpenings
            .map { Double(hypot($0.position.x - p.x, $0.position.y - p.y)) }
            .filter { $0.isFinite }
            .min()
        return best ?? HouseModel.noOpeningDistance
    }

    func room(for opening: Opening) -> Room? {
        if let id = opening.roomID, let r = rooms.first(where: { $0.id == id }) { return r }
        return rooms.min { a, b in
            hypot(a.center.x - opening.position.x, a.center.y - opening.position.y)
                < hypot(b.center.x - opening.position.x, b.center.y - opening.position.y)
        }
    }
}

// MARK: - Numbers a house plan can't have

extension HouseModel {
    /// The longest a wall, or a room's or garage's side, may be (metres). The biggest test-house
    /// room was 194 m2 (about 14 m a side) and a long outside wall of a big house is about 30 m, so
    /// 200 m is far above any real house and still keeps RoomFeatures' wall samples (one per metre
    /// of outside wall) to a few hundred per wall. The same limit holds for an opening's width and
    /// sill, a room's floor and ceiling height, and (squared) an opening's open area.
    static let maxSideM = 200.0
    /// Every point of the plan must be within this many metres of the plan's 0 point (where the scan
    /// started, inside or right next to the house; the demo house is centred on it). Further out is a
    /// damaged file, and screens that turn distances into whole feet would overflow.
    static let maxCoordinateM = 500.0
    /// The whole plan (walls, rooms, openings, garage) must fit in a box this big (metres). The
    /// biggest test house had 467 m2 of floor (about 22 m a side), so 500 m is a wide margin.
    static let maxPlanSpanM = 500.0

    private static func isSane(_ v: Double, limit: Double) -> Bool { v.isFinite && abs(v) <= limit }
    private static func isSane(_ p: CGPoint) -> Bool {
        isSane(Double(p.x), limit: maxCoordinateM) && isSane(Double(p.y), limit: maxCoordinateM)
    }

    /// A wall with both ends real numbers within maxCoordinateM, and at most maxSideM long. A wall
    /// of length 0 is fine: the CO model skips it.
    static func isUsable(_ w: Wall) -> Bool {
        guard isSane(w.start), isSane(w.end) else { return false }
        return isSane(Double(hypot(w.end.x - w.start.x, w.end.y - w.start.y)), limit: maxSideM)
    }

    static func isUsable(_ r: Room) -> Bool {
        isSane(r.center) && isSane(Double(r.size.width), limit: maxSideM)
            && isSane(Double(r.size.height), limit: maxSideM)
            && isSane(r.floorZ, limit: maxSideM) && isSane(r.ceilingHeight, limit: maxSideM)
    }

    static func isUsable(_ o: Opening) -> Bool {
        isSane(o.position) && isSane(Double(o.outwardNormal.dx), limit: maxSideM)
            && isSane(Double(o.outwardNormal.dy), limit: maxSideM)
            && isSane(o.width, limit: maxSideM) && isSane(o.sillHeight, limit: maxSideM)
            && isSane(o.openArea, limit: maxSideM * maxSideM)
    }

    static func isUsable(garage g: CGRect) -> Bool {
        isSane(g.origin) && isSane(Double(g.size.width), limit: maxSideM)
            && isSane(Double(g.size.height), limit: maxSideM)
    }

    /// The pure check: every wall, room, opening and garage box is usable (above) and the whole
    /// plan fits in a maxPlanSpanM box. The demo house and every real house pass.
    var isUsablePlan: Bool {
        guard walls.allSatisfy(HouseModel.isUsable), rooms.allSatisfy(HouseModel.isUsable),
              openings.allSatisfy(HouseModel.isUsable),
              garageRects.allSatisfy({ HouseModel.isUsable(garage: $0) }) else { return false }
        var xs: [Double] = [], ys: [Double] = []
        for w in walls { xs += [Double(w.start.x), Double(w.end.x)]; ys += [Double(w.start.y), Double(w.end.y)] }
        for r in rooms {
            xs += [Double(r.center.x - r.size.width / 2), Double(r.center.x + r.size.width / 2)]
            ys += [Double(r.center.y - r.size.height / 2), Double(r.center.y + r.size.height / 2)]
        }
        for o in openings { xs.append(Double(o.position.x)); ys.append(Double(o.position.y)) }
        for g in garageRects {
            xs += [Double(g.origin.x), Double(g.origin.x + g.size.width)]
            ys += [Double(g.origin.y), Double(g.origin.y + g.size.height)]
        }
        guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return true }
        return x1 - x0 <= HouseModel.maxPlanSpanM && y1 - y0 <= HouseModel.maxPlanSpanM
    }

    /// The same plan without the items that are not usable. Only an inside wall with no real
    /// position (NaN or infinity) is left out quietly: inside walls never reach the CO model's
    /// wall samples, so nothing the model sees changes. Anything else left out (an outside wall, a
    /// room, an opening, a garage box, or a wall far too long or far away) sets droppedBadItems, so
    /// the plan counts as a broken scan and is never Lower risk. A plan with nothing bad comes back
    /// unchanged. (A plan whose items are fine but spread wider than maxPlanSpanM keeps them all:
    /// GreenGates.brokenScanDetail catches it through isUsablePlan.)
    func withoutBadItems() -> HouseModel {
        var h = self
        var dropped = false
        h.walls = walls.filter { w in
            if HouseModel.isUsable(w) { return true }
            let noPosition = !(Double(w.start.x).isFinite && Double(w.start.y).isFinite
                               && Double(w.end.x).isFinite && Double(w.end.y).isFinite)
            if !(noPosition && !w.isExterior && !w.facesOutside) { dropped = true }
            return false
        }
        let rooms = h.rooms.filter(HouseModel.isUsable)
        let openings = h.openings.filter(HouseModel.isUsable)
        let garages = h.garageRects.filter { HouseModel.isUsable(garage: $0) }
        if rooms.count != h.rooms.count || openings.count != h.openings.count
            || garages.count != h.garageRects.count { dropped = true }
        h.rooms = rooms
        h.openings = openings
        h.garageRects = garages
        if dropped { h.droppedBadItems = true }
        return h
    }

    /// A number for a screen as a whole number, or nil when it is not a real number or too big to
    /// be one (Int() of those crashes the app). The screen then shows no number.
    static func wholeNumberForScreen(_ v: Double) -> Int? {
        let r = v.rounded()
        guard r.isFinite, abs(r) <= 1_000_000_000 else { return nil }
        return Int(r)
    }
}

// MARK: - Demo house (a one-story ranch, about 50 x 32 ft) so the app works before a scan

extension HouseModel {
    static let demo: HouseModel = {
        let w = 15.0, h = 9.8
        func wall(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, ext: Bool = true) -> Wall {
            Wall(start: CGPoint(x: x1, y: y1), end: CGPoint(x: x2, y: y2), isExterior: ext)
        }
        let walls = [
            wall(-w/2, -h/2, w/2, -h/2), wall(w/2, -h/2, w/2, h/2),
            wall(w/2, h/2, -w/2, h/2), wall(-w/2, h/2, -w/2, -h/2),
            wall(-1.5, -h/2, -1.5, h/2, ext: false), wall(-w/2, 0.6, w/2, 0.6, ext: false),
            wall(3.5, -h/2, 3.5, 0.6, ext: false),
        ]
        let bed1 = Room(name: "Bedroom 1", center: CGPoint(x: -4.5, y: -2.2), size: CGSize(width: 6, height: 5.3), isBedroom: true)
        let bed2 = Room(name: "Bedroom 2", center: CGPoint(x: -4.5, y: 2.7), size: CGSize(width: 6, height: 4.3), isBedroom: true)
        let living = Room(name: "Living room", center: CGPoint(x: 1.0, y: -2.2), size: CGSize(width: 5, height: 5.3), isBedroom: false)
        let kitchen = Room(name: "Kitchen", center: CGPoint(x: 5.5, y: -2.2), size: CGSize(width: 4, height: 5.3), isBedroom: false)
        let family = Room(name: "Family room", center: CGPoint(x: 3.0, y: 2.7), size: CGSize(width: 9, height: 4.3), isBedroom: false)

        func op(_ k: OpeningKind, _ x: Double, _ y: Double, _ nx: Double, _ ny: Double, _ room: Room) -> Opening {
            Opening(kind: k, position: CGPoint(x: x, y: y), outwardNormal: CGVector(dx: nx, dy: ny),
                    width: k == .door ? 0.9 : 1.0, sillHeight: k == .window ? 0.9 : 0, roomID: room.id,
                    isLabeled: true)
        }
        // The demo house is made up, so its openings are already labelled: every one of them is a
        // window, door or vent in an outside wall, and all of them lead outside.
        let openings = [
            op(.window, -4.5, -h/2, 0, -1, bed1), op(.window, -w/2, -2.2, -1, 0, bed1),
            op(.window, -4.5, h/2, 0, 1, bed2), op(.window, -w/2, 2.7, -1, 0, bed2),
            op(.window, 1.0, -h/2, 0, -1, living), op(.door, 2.6, -h/2, 0, -1, living),
            op(.window, 5.5, -h/2, 0, -1, kitchen), op(.vent, w/2, -1.0, 1, 0, kitchen),
            op(.window, 3.0, h/2, 0, 1, family), op(.door, 6.0, h/2, 0, 1, family),
        ]
        // The demo house is drawn with north at the top of the plan, so north is known: 0 degrees.
        // It has no garage, and says so (attachedGarage: false), so the garage question is answered.
        // The other home questions are answered too: one floor, all of it in the plan, no basement,
        // every window and door closed as marked. (Nothing on the demo house is Lower risk anyway:
        // SafetyRules.demoHouseHeadline.)
        return HouseModel(walls: walls, openings: openings, rooms: [bed1, bed2, living, kitchen, family],
                          planNorthDeg: 0, northSource: .manual, attachedGarage: false,
                          wholeHomeInPlan: .yes, hasBasement: false,
                          openingsAsMarked: true, openingsConfirmedOpenIDs: [])
    }()
}
