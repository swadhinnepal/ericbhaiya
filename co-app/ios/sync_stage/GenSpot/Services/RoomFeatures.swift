import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// RoomFeatures.swift
//
// Turns the house plan + generator + weather into the 30 numbers ("features") per room that the
// Core ML model reads. It is a line-by-line Swift copy of case_features() in pipeline/features.py,
// and model/FEATURE_SPEC.md explains every number. The model was trained on numbers made by the
// Python code, so the app must make EXACTLY the same numbers (checked to 1e-6 by
// GenSpotTests/FeatureParityTests.swift with cases from ios/parity/make_parity_cases.py).
//
// Two steps:
//   1. RoomFeatures.scene(for:)  converts the app's HouseModel (screen map: y points DOWN) into the
//      model's map (x east, y NORTH): room boxes, exterior wall pieces, open windows and doors,
//      and the outline of the whole building. This part only depends on the house.
//      "North" in the model's map is the TOP OF THE PLAN, which for a real scan is not true north.
//      That is fine because every feature only uses angles BETWEEN the wind and the house, as long
//      as the wind is given in the same map: windFromDeg = HouseModel.planWindFromDegrees(trueFrom:)
//      (rows(house:generator:weather:yearBuilt:) does this). ios/parity/check_north.py checks that
//      turning the plan and its north together leaves all 30 features unchanged.
//   2. FeatureScene.features(...) computes the 30 numbers for every room for one generator spot and
//      one weather. The green-zone map calls this hundreds of times with the same scene, so all the
//      work that does not depend on the generator is done once in step 1.

// MARK: - The house, in the model's map (x east, y north, metres)

/// A straight piece of a room's OUTSIDE wall. azm = compass direction it faces outward.
struct FeatureWallPiece: Equatable {
    var x0: Double
    var y0: Double
    var x1: Double
    var y1: Double
    var azm: Double
    var len: Double
}

/// One room, the way features.py sees it.
struct FeatureRoom: Equatable {
    var rect: FeatureRect        // box to the wall centre lines
    var floorZ: Double           // floor height above the ground, m
    var ceilingH: Double         // room height, m
    var extWalls: [FeatureWallPiece]
}

/// One OPEN window or door. Closed ones are not listed: they count as part of their wall.
struct FeatureOpening: Equatable {
    var x: Double
    var y: Double
    var z: Double                // centre height above the ground, m
    var azm: Double              // compass direction the wall faces outward
    var area: Double             // open area, m2
    var room: Int                // index of its room in the room list
}

// MARK: - Constants and the feature list (same as features.py)

enum RoomFeatures {
    static let mgm3PerPPM = 1.145       // CO: 1 ppm = 1.145 mg/m3
    static let sampleStepM = 1.0        // outside walls are sampled about every 1 m
    static let sampleHeightM = 1.2      // sample height above the room's floor
    static let minSampleZM = 0.3        // basement walls: sample the part above the ground
    static let atticM = 1.22            // roof space above the top ceiling (NIST houses: 4 ft)
    static let noWindowDistM = 50.0     // f_gen_dist_open_win_m when no window is open
    static let windwardFloor = 0.05     // weight floor for walls that do not face the wind
    static let outFace = -1.0           // faces/wind-into value for a room with no outside wall

    /// App-side choices (not in features.py; mirrored in ios/parity/make_parity_cases.py).
    static let wallSnapM = 0.3          // a wall counts as "along" a room edge if both ends are this close
    static let minPieceM = 0.05         // ignore overlaps shorter than this (corner touches)
    static let parallelCos = 0.9        // wall must run along the edge (|cos angle| >= 0.9)

    /// Feature names, in the order the model expects them (features.FEATURES).
    static let names: [String] = [
        // generator position relative to this room
        "f_gen_dist_house_m", "f_gen_dist_room_m", "f_gen_downwind_room", "f_gen_crosswind_room_m",
        "f_exhaust_toward_room",
        // this room
        "f_room_area_m2", "f_room_volume_m3", "f_room_floor_z_m", "f_room_ext_wall_len_m",
        "f_room_faces_gen", "f_room_wind_into_wall",
        // open windows / doors
        "f_room_open_win_area_m2", "f_house_n_open_win", "f_house_open_win_area_m2", "f_gen_dist_open_win_m",
        // weather and whole house
        "f_wind_speed_ms", "f_temp_diff_c", "f_leak_factor", "f_house_volume_m3", "f_house_n_rooms",
        "f_house_height_m", "f_house_ext_wall_len_m",
        // physics: plume.py's outdoor CO (ppm at 1 kg/h) right outside the walls
        "f_plume_room_max_ppm", "f_plume_room_mean_ppm", "f_plume_room_windward_ppm", "f_plume_room_win_ppm",
        "f_plume_house_max_ppm", "f_plume_house_mean_ppm", "f_plume_house_windward_ppm",
        "f_plume_openwin_flux",
    ]

    // MARK: Indoor temperature (features.indoor_temp_range and features.default_indoor_c)

    /// Plausible indoor temperature (deg C) of the lived-in rooms during a power outage, for an
    /// outdoor temperature t. Training (sweep v3) drew the indoor temperature evenly from this range.
    ///   Outdoor above 20 C: no air conditioning, so indoor = outdoor up to outdoor + 4.
    ///   Outdoor 20 C or below: indoor = max(outdoor + 3, 10) up to 22. Just below 20 C,
    ///   outdoor + 3 is above 22; then the two ends swap, so the range is never empty.
    static func indoorTempRange(outdoorC t: Double) -> (lo: Double, hi: Double) {
        if t > 20.0 {
            return (lo: t, hi: t + 4.0)
        }
        let lo = max(t + 3.0, 10.0)
        let hi = 22.0
        return lo <= hi ? (lo: lo, hi: hi) : (lo: hi, hi: lo)
    }

    /// The indoor temperature to assume when the user did not enter one: the middle of
    /// indoorTempRange (16 C at 0 C outside, 21.5 C at 18 C, 37 C at 35 C).
    static func defaultIndoorC(outdoorC t: Double) -> Double {
        let r = indoorTempRange(outdoorC: t)
        return 0.5 * (r.lo + r.hi)
    }

    // MARK: Small geometry helpers (features._seg_dist and features._rect_dist)

    /// Shortest distance from point (px, py) to the line segment (x0, y0)-(x1, y1).
    static func segDist(_ px: Double, _ py: Double, _ x0: Double, _ y0: Double,
                        _ x1: Double, _ y1: Double) -> Double {
        let dx = x1 - x0, dy = y1 - y0
        let l2 = dx * dx + dy * dy
        let t = l2 == 0 ? 0.0 : max(0.0, min(1.0, ((px - x0) * dx + (py - y0) * dy) / l2))
        return hypot(px - (x0 + t * dx), py - (y0 + t * dy))
    }

    /// Distance from a point to a box (0 if the point is inside).
    static func rectDist(_ px: Double, _ py: Double, _ r: FeatureRect) -> Double {
        return hypot(max(r.x0 - px, 0.0, px - r.x1), max(r.y0 - py, 0.0, py - r.y1))
    }

    /// Sample points along a room's outside walls (features.wall_samples):
    /// each wall of length L is cut into n = ceil(L / 1 m) equal parts, one point in the middle of
    /// each part, at 1.2 m above the room's floor. Weight = L / n metres of wall.
    static func wallSamples(_ room: FeatureRoom) -> [(point: PlumePoint, weight: Double)] {
        var pts: [(point: PlumePoint, weight: Double)] = []
        let z = max(room.floorZ + sampleHeightM, minSampleZM)
        for w in room.extWalls {
            let n = max(1, Int(ceil(w.len / sampleStepM - 1e-9)))
            for k in 0..<n {
                let t = (Double(k) + 0.5) / Double(n)
                let p = PlumePoint(x: w.x0 + t * (w.x1 - w.x0), y: w.y0 + t * (w.y1 - w.y0),
                                   z: z, wallAzimuthDeg: w.azm)
                pts.append((point: p, weight: w.len / Double(n)))
            }
        }
        return pts
    }

    /// features.case_features, for code that already has the Python-style inputs (and for tests).
    /// Returns one row of 30 numbers per room, in the order of `names`.
    /// tempC is the outdoor temperature; indoorTempC nil = defaultIndoorC(outdoorC: tempC).
    static func caseFeatures(rooms: [FeatureRoom], genX: Double, genY: Double, exhaustDeg: Double,
                             windSpeed: Double, windFromDeg: Double, tempC: Double, leakFactor: Double,
                             openWindows: [FeatureOpening], houseRect: FeatureRect? = nil,
                             plumeParams: PlumeParams = .defaults, indoorTempC: Double? = nil) -> [[Double]] {
        let scene = FeatureScene(rooms: rooms, openings: openWindows, houseRect: houseRect)
        return scene.features(genX: genX, genY: genY, exhaustDeg: exhaustDeg, windSpeed: windSpeed,
                              windFromDeg: windFromDeg, tempC: tempC, leakFactor: leakFactor,
                              indoorTempC: indoorTempC, plumeParams: plumeParams)
    }
}

// MARK: - A house ready for feature building (everything that does not depend on the generator)

struct FeatureScene {
    let rooms: [FeatureRoom]
    /// Open windows and doors only.
    let openings: [FeatureOpening]
    /// Outline of the whole BUILDING (rooms + attached garage), model map.
    let houseRect: FeatureRect

    // Precomputed numbers (features.py computes the same ones at the top of case_features).
    let area: [Double]
    let vol: [Double]
    let extLen: [Double]
    let houseHeight: Double
    /// Every point where the outdoor CO is needed: wall samples of every room, then the open windows,
    /// then ONE roof point (only there so the plume formula sees the house's true height).
    let points: [PlumePoint]
    let owner: [Int]          // which room each point belongs to (roof point: -1)
    let weight: [Double]      // metres of wall (0 for windows)
    let isWindow: [Bool]
    let wallIdx: [Int]        // indices of wall samples
    let winIdx: [Int]         // indices of window points
    let roomWallIdx: [[Int]]  // per room: its wall samples
    let roomWinIdx: [[Int]]   // per room: its open windows

    init(rooms: [FeatureRoom], openings: [FeatureOpening], houseRect: FeatureRect? = nil) {
        // default outline: a box around the rooms (as in features.py)
        var box = FeatureRect(x0: 0, x1: 0, y0: 0, y1: 0)
        if let given = houseRect {
            box = given
        } else if let first = rooms.first {
            box = first.rect
            for r in rooms {
                box.x0 = min(box.x0, r.rect.x0); box.x1 = max(box.x1, r.rect.x1)
                box.y0 = min(box.y0, r.rect.y0); box.y1 = max(box.y1, r.rect.y1)
            }
        }
        // room sizes, the house height (top of the highest room) and outside wall lengths
        var areas: [Double] = [], vols: [Double] = [], lens: [Double] = []
        var top = rooms.isEmpty ? 0.0 : -Double.infinity
        for r in rooms {
            let a = (r.rect.x1 - r.rect.x0) * (r.rect.y1 - r.rect.y0)
            areas.append(a)
            vols.append(a * r.ceilingH)
            top = max(top, r.floorZ + r.ceilingH)
            var len = 0.0
            for w in r.extWalls { len += w.len }
            lens.append(len)
        }

        // the sample points: every room's wall samples, then the open windows, then the roof point
        var pts: [PlumePoint] = [], own: [Int] = [], wt: [Double] = [], isW: [Bool] = []
        for (i, r) in rooms.enumerated() {
            for s in RoomFeatures.wallSamples(r) {
                pts.append(s.point); own.append(i); wt.append(s.weight); isW.append(false)
            }
        }
        for w in openings {
            pts.append(PlumePoint(x: w.x, y: w.y, z: w.z, wallAzimuthDeg: w.azm))
            own.append(w.room); wt.append(0.0); isW.append(true)
        }
        pts.append(PlumePoint(x: (box.x0 + box.x1) / 2, y: (box.y0 + box.y1) / 2,
                              z: top + RoomFeatures.atticM, wallAzimuthDeg: 0.0))
        own.append(-1); wt.append(0.0); isW.append(false)

        // which points belong to which room (the roof point, the last one, belongs to none)
        var wIdx: [Int] = [], oIdx: [Int] = []
        var perRoomWall = Array(repeating: [Int](), count: rooms.count)
        var perRoomWin = Array(repeating: [Int](), count: rooms.count)
        for k in 0..<(pts.count - 1) {
            let o = own[k]
            if isW[k] {
                oIdx.append(k)
                if o >= 0 && o < rooms.count { perRoomWin[o].append(k) }
            } else {
                wIdx.append(k)
                if o >= 0 && o < rooms.count { perRoomWall[o].append(k) }
            }
        }

        self.rooms = rooms
        self.openings = openings
        self.houseRect = box
        self.area = areas
        self.vol = vols
        self.extLen = lens
        self.houseHeight = top
        self.points = pts
        self.owner = own
        self.weight = wt
        self.isWindow = isW
        self.wallIdx = wIdx
        self.winIdx = oIdx
        self.roomWallIdx = perRoomWall
        self.roomWinIdx = perRoomWin
    }

    /// Outdoor CO in ppm (at 1 kg/h) at each of the given points, for this house and generator.
    /// The roof point is added so the plume formula sees the same house height as for the features.
    func plumePPM(at extra: [PlumePoint], genX: Double, genY: Double, exhaustDeg: Double,
                  windSpeed: Double, windFromDeg: Double, plumeParams: PlumeParams = .defaults) -> [Double] {
        guard let roof = points.last else { return [] }
        let conc = PlumeModel.coAtOpenings(extra + [roof], genX: genX, genY: genY, exhaustDeg: exhaustDeg,
                                           windSpeed: windSpeed, windFromDeg: windFromDeg, qKgPerHour: 1.0,
                                           params: plumeParams, bbox: houseRect)
        return conc.dropLast().map { $0 / RoomFeatures.mgm3PerPPM }
    }

    /// The 30 features for every room (features.case_features), one row per room, in the order of
    /// RoomFeatures.names. Generator position and directions are in the model's map (y NORTH).
    /// tempC is the outdoor temperature. indoorTempC is the indoor temperature the user entered;
    /// nil means "not entered" and uses RoomFeatures.defaultIndoorC(outdoorC: tempC), like Python.
    func features(genX: Double, genY: Double, exhaustDeg: Double, windSpeed: Double, windFromDeg: Double,
                  tempC: Double, leakFactor: Double, indoorTempC: Double? = nil,
                  plumeParams: PlumeParams = .defaults) -> [[Double]] {
        if rooms.isEmpty { return [] }
        let tIn = indoorTempC ?? RoomFeatures.defaultIndoorC(outdoorC: tempC)
        // unit vector the wind blows TOWARD (x east, y north), and the exhaust direction
        let to = PlumeModel.radians(windFromDeg + 180.0)
        let wx = sin(to), wy = cos(to)
        let ex = sin(PlumeModel.radians(exhaustDeg)), ey = cos(PlumeModel.radians(exhaustDeg))

        // outdoor CO at every point, in ppm at 1 kg/h; the roof point's value is thrown away
        let conc = PlumeModel.coAtOpenings(points, genX: genX, genY: genY, exhaustDeg: exhaustDeg,
                                           windSpeed: windSpeed, windFromDeg: windFromDeg, qKgPerHour: 1.0,
                                           params: plumeParams, bbox: houseRect)
        let nPts = points.count - 1
        var ppm = [Double](repeating: 0, count: nPts)
        for k in 0..<nPts { ppm[k] = conc[k] / RoomFeatures.mgm3PerPPM }

        // how squarely the wind hits each point's wall (+1 head-on, -1 wall faces downwind)
        var ww = [Double](repeating: 0, count: nPts)
        for k in 0..<nPts {
            let a = PlumeModel.radians(points[k].wallAzimuthDeg)
            let into = -(sin(a) * wx + cos(a) * wy)
            ww[k] = weight[k] * max(RoomFeatures.windwardFloor, into)
        }

        // whole-house physics features
        var totW = 0.0, totWW = 0.0, sumPW = 0.0, sumPWW = 0.0
        for k in wallIdx {
            totW += weight[k]; totWW += ww[k]
            sumPW += ppm[k] * weight[k]; sumPWW += ppm[k] * ww[k]
        }
        var houseMax = 0.0
        if nPts > 0 {
            houseMax = ppm[0]
            for v in ppm { houseMax = max(houseMax, v) }
        }
        let houseMean = totW > 0 ? sumPW / totW : 0.0
        let houseWind = totWW > 0 ? sumPWW / totWW : 0.0
        var winFlux = 0.0
        for (j, k) in winIdx.enumerated() { winFlux += openings[j].area * ppm[k] }
        let nWin = Double(openings.count)
        var winArea = 0.0
        for w in openings { winArea += w.area }
        var dWin = RoomFeatures.noWindowDistM
        if !openings.isEmpty {
            dWin = Double.infinity
            for w in openings { dWin = min(dWin, hypot(w.x - genX, w.y - genY)) }
        }
        let houseVol = vol.reduce(0.0, +)
        let houseExtLen = extLen.reduce(0.0, +)
        let distHouse = RoomFeatures.rectDist(genX, genY, houseRect)

        var rows: [[Double]] = []
        rows.reserveCapacity(rooms.count)
        for (i, r) in rooms.enumerated() {
            let cx = (r.rect.x0 + r.rect.x1) / 2, cy = (r.rect.y0 + r.rect.y1) / 2
            let vx = cx - genX, vy = cy - genY                 // generator -> room centre
            let vd = hypot(vx, vy)
            // distance to the nearest outside wall of the room (or to the room if it has none)
            var dRoom: Double
            if r.extWalls.isEmpty {
                dRoom = RoomFeatures.rectDist(genX, genY, r.rect)
            } else {
                dRoom = Double.infinity
                for w in r.extWalls {
                    dRoom = min(dRoom, RoomFeatures.segDist(genX, genY, w.x0, w.y0, w.x1, w.y1))
                }
            }
            // do the room's outside walls face the generator / the wind? (best wall)
            var faces = RoomFeatures.outFace, windIn = RoomFeatures.outFace
            for w in r.extWalls {
                let a = PlumeModel.radians(w.azm)
                let nx = sin(a), ny = cos(a)
                let mx = (w.x0 + w.x1) / 2, my = (w.y0 + w.y1) / 2
                let gx = genX - mx, gy = genY - my
                let gd = hypot(gx, gy)
                faces = max(faces, gd > 1e-6 ? (nx * gx + ny * gy) / gd : 1.0)
                windIn = max(windIn, -(nx * wx + ny * wy))
            }
            let mine = roomWallIdx[i]
            let mineWin = roomWinIdx[i]
            var sw = 0.0, sww = 0.0, spw = 0.0, spww = 0.0
            for k in mine {
                sw += weight[k]; sww += ww[k]
                spw += ppm[k] * weight[k]; spww += ppm[k] * ww[k]
            }
            var roomMax = 0.0
            if !(mine.isEmpty && mineWin.isEmpty) {
                roomMax = -Double.infinity
                for k in mine { roomMax = max(roomMax, ppm[k]) }
                for k in mineWin { roomMax = max(roomMax, ppm[k]) }
            }
            var roomWin = 0.0
            if !mineWin.isEmpty {
                roomWin = -Double.infinity
                for k in mineWin { roomWin = max(roomWin, ppm[k]) }
            }
            var roomWinArea = 0.0
            for w in openings where w.room == i { roomWinArea += w.area }

            let downwind = vd > 1e-6 ? (vx * wx + vy * wy) / vd : 0.0
            let crosswind = abs(-vx * wy + vy * wx)
            let exhaustToward = vd > 1e-6 ? (vx * ex + vy * ey) / vd : 0.0
            let roomMean = sw > 0 ? spw / sw : 0.0
            let roomWindward = sww > 0 ? spww / sww : 0.0
            let tempDiff = tIn - tempC
            let winDist = min(dWin, RoomFeatures.noWindowDistM)
            let nRooms = Double(rooms.count)

            var row: [Double] = []
            row.reserveCapacity(30)
            row.append(distHouse)        //  1 f_gen_dist_house_m
            row.append(dRoom)            //  2 f_gen_dist_room_m
            row.append(downwind)         //  3 f_gen_downwind_room
            row.append(crosswind)        //  4 f_gen_crosswind_room_m
            row.append(exhaustToward)    //  5 f_exhaust_toward_room
            row.append(area[i])          //  6 f_room_area_m2
            row.append(vol[i])           //  7 f_room_volume_m3
            row.append(r.floorZ)         //  8 f_room_floor_z_m
            row.append(extLen[i])        //  9 f_room_ext_wall_len_m
            row.append(faces)            // 10 f_room_faces_gen
            row.append(windIn)           // 11 f_room_wind_into_wall
            row.append(roomWinArea)      // 12 f_room_open_win_area_m2
            row.append(nWin)             // 13 f_house_n_open_win
            row.append(winArea)          // 14 f_house_open_win_area_m2
            row.append(winDist)          // 15 f_gen_dist_open_win_m
            row.append(windSpeed)        // 16 f_wind_speed_ms
            row.append(tempDiff)         // 17 f_temp_diff_c
            row.append(leakFactor)       // 18 f_leak_factor
            row.append(houseVol)         // 19 f_house_volume_m3
            row.append(nRooms)           // 20 f_house_n_rooms
            row.append(houseHeight)      // 21 f_house_height_m
            row.append(houseExtLen)      // 22 f_house_ext_wall_len_m
            row.append(roomMax)          // 23 f_plume_room_max_ppm
            row.append(roomMean)         // 24 f_plume_room_mean_ppm
            row.append(roomWindward)     // 25 f_plume_room_windward_ppm
            row.append(roomWin)          // 26 f_plume_room_win_ppm
            row.append(houseMax)         // 27 f_plume_house_max_ppm
            row.append(houseMean)        // 28 f_plume_house_mean_ppm
            row.append(houseWind)        // 29 f_plume_house_windward_ppm
            row.append(winFlux)          // 30 f_plume_openwin_flux
            rows.append(row)
        }
        return rows
    }
}

// MARK: - From the app's HouseModel (screen map, y DOWN) to the model's map (y NORTH)

extension RoomFeatures {
    /// Everything about the house the features need, converted to the model's map.
    static func scene(for house: HouseModel) -> FeatureScene {
        let rooms = house.rooms.map { featureRoom($0, walls: house.walls) }
        var openOnes: [FeatureOpening] = []
        for o in house.openings where o.isOpen && o.leadsOutside {
            guard let room = house.room(for: o),
                  let idx = house.rooms.firstIndex(where: { $0.id == room.id }) else { continue }
            openOnes.append(FeatureOpening(x: Double(o.position.x), y: -Double(o.position.y),
                                       z: openingCentreZ(o, room: room),
                                       azm: compassDegrees(of: o.outwardNormal),
                                       area: effectiveOpenArea(o), room: idx))
        }
        return FeatureScene(rooms: rooms, openings: openOnes, houseRect: buildingRect(house))
    }

    /// The 30 features for every room of the house (same order as house.rooms), from plain numbers.
    /// generatorPosition is in the app's map (screen, y down); exhaustAngle in screen radians
    /// (0 = +x, pi/2 = down the screen). windFromDegrees here is a PLAN direction (clockwise from
    /// the top of the plan), not a true compass bearing: the model's map calls the top of the plan
    /// "north". Callers with a true wind direction use the Weather version below, which converts it.
    /// indoorTempC nil = the user gave no indoor temperature (use defaultIndoorC).
    static func rows(house: HouseModel, generatorPosition: CGPoint, exhaustAngle: Double,
                     windSpeed: Double, windFromDegrees: Double, outdoorTempC: Double,
                     leakFactor: Double, indoorTempC: Double? = nil) -> [[Double]] {
        let g = modelGenerator(position: generatorPosition, exhaustAngle: exhaustAngle)
        return scene(for: house).features(genX: g.x, genY: g.y, exhaustDeg: g.exhaustDeg,
                                          windSpeed: windSpeed, windFromDeg: windFromDegrees,
                                          tempC: outdoorTempC, leakFactor: leakFactor,
                                          indoorTempC: indoorTempC)
    }

    /// Same, from the app's own input types. weather.windFromDegrees is the TRUE compass direction;
    /// it is turned onto the plan here, with the house's north (HouseModel.planWindFromDegrees).
    /// When north is unknown that assumes the top of the plan is north, so the predictors try every
    /// wind direction instead of trusting one (NorthSafety in COPredictor.swift).
    static func rows(house: HouseModel, generator: GeneratorPlacement, weather: Weather,
                     yearBuilt: YearBuilt) -> [[Double]] {
        return rows(house: house, generatorPosition: generator.position, exhaustAngle: generator.exhaustAngle,
                    windSpeed: weather.windSpeed,
                    windFromDegrees: house.planWindFromDegrees(trueFrom: weather.windFromDegrees),
                    outdoorTempC: weather.outdoorTempC, leakFactor: yearBuilt.leakFactor,
                    indoorTempC: weather.indoorTempC)
    }

    /// Generator in the model's map: y flipped to point north, and the exhaust angle turned into a
    /// compass direction: exh_deg = (90 + exhaustAngle * 180 / pi) mod 360
    /// (screen +x = east = 90 deg, screen down = south = 180 deg).
    static func modelGenerator(position: CGPoint, exhaustAngle: Double) -> (x: Double, y: Double, exhaustDeg: Double) {
        let deg = PlumeModel.pyMod(90.0 + exhaustAngle * 180.0 / Double.pi, 360.0)
        return (Double(position.x), -Double(position.y), deg)
    }

    /// Compass direction (0 = N, 90 = E, ...) of a direction given in screen coordinates (y down).
    static func compassDegrees(of v: CGVector) -> Double {
        let east = Double(v.dx), north = -Double(v.dy)
        return PlumeModel.pyMod(PlumeModel.degrees(atan2(east, north)), 360.0)
    }

    /// A room's box in the model's map. The screen box runs from (cx - w/2) to (cx - w/2) + w, and the
    /// y flip swaps its top and bottom.
    static func modelRect(_ room: HouseModel.Room) -> FeatureRect {
        let w = Double(room.size.width), h = Double(room.size.height)
        let sx0 = Double(room.center.x) - w / 2, sy0 = Double(room.center.y) - h / 2
        let sx1 = sx0 + w, sy1 = sy0 + h
        return FeatureRect(x0: min(sx0, sx1), x1: max(sx0, sx1), y0: -max(sy0, sy1), y1: -min(sy0, sy1))
    }

    /// Outline of the whole building in the model's map: every wall end, every room box and every
    /// garage box (FEATURE_SPEC.md: house_rect must include an attached garage).
    static func buildingRect(_ house: HouseModel) -> FeatureRect {
        var x0 = Double.infinity, x1 = -Double.infinity, y0 = Double.infinity, y1 = -Double.infinity
        func add(_ x: Double, _ yNorth: Double) {
            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, yNorth); y1 = max(y1, yNorth)
        }
        for w in house.walls {
            add(Double(w.start.x), -Double(w.start.y))
            add(Double(w.end.x), -Double(w.end.y))
        }
        for r in house.rooms {
            let b = modelRect(r)
            add(b.x0, b.y0); add(b.x1, b.y1)
        }
        for g in house.garageRects {
            let gx0 = Double(g.origin.x), gy0 = Double(g.origin.y)
            let gx1 = gx0 + Double(g.size.width), gy1 = gy0 + Double(g.size.height)
            add(gx0, -gy0); add(gx1, -gy1)
        }
        if x0 > x1 { return FeatureRect(x0: 0, x1: 0, y0: 0, y1: 0) }   // empty house
        return FeatureRect(x0: x0, x1: x1, y0: y0, y1: y1)
    }

    /// The room's OUTSIDE wall pieces: parts of exterior walls (isExterior == true) that run along one
    /// of the room box's 4 edges, with both wall ends within 0.3 m of that edge. Each piece is placed
    /// ON the room's edge (the box is measured to wall centre lines), clipped to the edge, and
    /// overlapping pieces are merged so a wall scanned twice is not counted twice.
    /// Edge order: north (azm 0), east (90), south (180), west (270). Pieces run from the smaller
    /// coordinate to the larger one, like prj_tools.room_geometry.
    static func extWallPieces(rect r: FeatureRect, walls: [HouseModel.Wall]) -> [FeatureWallPiece] {
        // exterior walls in the model's map
        var ext: [(ax: Double, ay: Double, bx: Double, by: Double)] = []
        // Shared walls (Wall.isShared) stay in ON PURPOSE: model 3.0 (v4 rules) was tested on
        // townhouses with party walls counted as outside walls. A future model trained with the v5
        // rules (FEATURE_SPEC.md "Changes in v5") filters here: `w.isExterior && !w.isShared`.
        for w in walls where w.isExterior {
            ext.append((Double(w.start.x), -Double(w.start.y), Double(w.end.x), -Double(w.end.y)))
        }
        // (is the edge horizontal?, its fixed coordinate, its start, its end, facing)
        let edges: [(horizontal: Bool, c: Double, lo: Double, hi: Double, azm: Double)] = [
            (true, r.y1, r.x0, r.x1, 0.0),      // north edge
            (false, r.x1, r.y0, r.y1, 90.0),    // east edge
            (true, r.y0, r.x0, r.x1, 180.0),    // south edge
            (false, r.x0, r.y0, r.y1, 270.0),   // west edge
        ]
        var pieces: [FeatureWallPiece] = []
        for e in edges {
            var spans: [(lo: Double, hi: Double)] = []
            for w in ext {
                // distance of each wall end from the edge line, and position along the edge
                let offA = e.horizontal ? abs(w.ay - e.c) : abs(w.ax - e.c)
                let offB = e.horizontal ? abs(w.by - e.c) : abs(w.bx - e.c)
                let alongA = e.horizontal ? w.ax : w.ay
                let alongB = e.horizontal ? w.bx : w.by
                if offA > wallSnapM || offB > wallSnapM { continue }
                let length = hypot(w.bx - w.ax, w.by - w.ay)
                if length <= 0 || abs(alongB - alongA) < parallelCos * length { continue }
                let lo = max(e.lo, min(alongA, alongB))
                let hi = min(e.hi, max(alongA, alongB))
                if hi - lo > minPieceM { spans.append((lo, hi)) }
            }
            spans.sort { $0.lo != $1.lo ? $0.lo < $1.lo : $0.hi < $1.hi }
            var merged: [(lo: Double, hi: Double)] = []
            for s in spans {
                if let last = merged.last, s.lo <= last.hi {
                    merged[merged.count - 1].hi = max(last.hi, s.hi)
                } else {
                    merged.append(s)
                }
            }
            for m in merged {
                if e.horizontal {
                    pieces.append(FeatureWallPiece(x0: m.lo, y0: e.c, x1: m.hi, y1: e.c, azm: e.azm, len: m.hi - m.lo))
                } else {
                    pieces.append(FeatureWallPiece(x0: e.c, y0: m.lo, x1: e.c, y1: m.hi, azm: e.azm, len: m.hi - m.lo))
                }
            }
        }
        return pieces
    }

    static func featureRoom(_ room: HouseModel.Room, walls: [HouseModel.Wall]) -> FeatureRoom {
        let rect = modelRect(room)
        return FeatureRoom(rect: rect, floorZ: room.floorZ, ceilingH: room.ceilingHeight,
                           extWalls: extWallPieces(rect: rect, walls: walls))
    }

    /// Open area to use for an open window or door. If the app marked it open but has no area yet,
    /// assume a window opened 15 cm (at least 0.04 m2, the smallest training window) or a door half
    /// open (width x 2 m x 0.5). Mirrored in make_parity_cases.py.
    static func effectiveOpenArea(_ o: HouseModel.Opening) -> Double {
        if o.openArea > 0 { return o.openArea }
        switch o.kind {
        case .door, .opening, .archway, .hallway: return max(0, o.width) * 2.0 * 0.5
        default: return max(0.04, max(0, o.width) * 0.15)          // window, vent
        }
    }

    /// Centre height of an opening above the ground (FEATURE_SPEC.md: floor + sill + half the open
    /// height). Doors and plain openings are 2 m tall when open (centre 1.0 m above the sill, as in
    /// training). A window's open height is its open area / its width (at most 2 m).
    static func openingCentreZ(_ o: HouseModel.Opening, room: HouseModel.Room) -> Double {
        let openHeight: Double
        switch o.kind {
        case .door, .opening, .archway, .hallway:
            openHeight = 2.0
        default:                                                     // window, vent
            openHeight = o.width > 0 ? min(2.0, effectiveOpenArea(o) / o.width) : 0.3
        }
        return room.floorZ + o.sillHeight + openHeight / 2
    }
}
