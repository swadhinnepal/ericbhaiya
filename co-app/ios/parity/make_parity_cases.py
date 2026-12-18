"""
make_parity_cases.py - test numbers for the Swift copy of the feature code.

The Core ML model was trained on features made by pipeline/features.py (case_features) and
pipeline/plume.py (co_at_openings). The app makes the same features in Swift
(GenSpot/Services/RoomFeatures.swift and PlumeModel.swift). If the two disagree, the model gets
numbers it never saw in training. This script builds about 20 made-up house situations, computes the
features with the PYTHON reference, and writes them to parity_cases.json. The Swift test
GenSpotTests/FeatureParityTests.swift reads that file and checks the Swift numbers to 1e-6.

Each house is written in the SAME form as the app's HouseModel (HouseModel.swift): screen
coordinates in metres (x right = east, y DOWN = south), walls with isExterior, rooms as centre + size,
openings with outward normal, width, sill height, isOpen and openArea, plus garage rectangles.
The app-side step "HouseModel -> features.py inputs" (exterior wall pieces along each room's edges,
flipping y to north, opening heights, the building outline) is copied below in plain Python, line for
line like RoomFeatures.swift. Everything after that step is the untouched reference code.

v3 (round 2, 15 Dec 2026): plume.py has the round-2 plume (Fix A, Fix B, jet limit toward the house
only, Briggs term) and features.py takes the indoor temperature (f_temp_diff_c = indoor - outdoor).
Each weather has "indoorTempC": a number (the user entered it) or null (not entered: the app and
features.py both use default_indoor_c). See also check_plume_port.py, which tests the Swift plume
port line by line on many random cases.

Run (from anywhere):
    /tmp/venv/bin/python -I co-app/ios/parity/make_parity_cases.py
    (plain python3 -I also works: the CONTAM wrapper that features.py imports is not needed here)
Writes parity_cases.json next to this script and a copy in ../GenSpotTests/ (for the Xcode test target).
"""
import json
import math
import os
import random
import sys
import types

HERE = os.path.dirname(os.path.abspath(__file__))
PIPELINE = os.path.abspath(os.path.join(HERE, "..", "..", "pipeline"))
sys.path.insert(0, PIPELINE)
try:
    import features
except ImportError:
    # features.py imports run_contam (CONTAM itself) for its training helpers. case_features does not
    # use it, so a stand-in module is enough when CONTAM is not installed.
    sys.modules.setdefault("run_contam", types.ModuleType("run_contam"))
    import features
import plume

TOLERANCE = 1e-6        # |swift - python| <= TOLERANCE * max(1, |python|)

# App-side constants (same names and values as in RoomFeatures.swift)
WALL_SNAP_M = 0.3
MIN_PIECE_M = 0.05
PARALLEL_COS = 0.9


# ============================================================ app side: HouseModel -> features.py inputs
def model_rect(room):
    """Room box in the model's map (x0, x1, y0, y1), y pointing north."""
    cx, cy = room["center"]
    w, h = room["size"]
    sx0 = cx - w / 2
    sy0 = cy - h / 2
    sx1 = sx0 + w
    sy1 = sy0 + h
    return (min(sx0, sx1), max(sx0, sx1), -max(sy0, sy1), -min(sy0, sy1))


def building_rect(house):
    """Outline of the whole building: wall ends, room boxes, garage boxes (model map)."""
    b = [math.inf, -math.inf, math.inf, -math.inf]

    def add(x, yn):
        b[0] = min(b[0], x); b[1] = max(b[1], x); b[2] = min(b[2], yn); b[3] = max(b[3], yn)

    for w in house["walls"]:
        add(w["start"][0], -w["start"][1])
        add(w["end"][0], -w["end"][1])
    for r in house["rooms"]:
        x0, x1, y0, y1 = model_rect(r)
        add(x0, y0); add(x1, y1)
    for g in house["garageRects"]:
        gx0, gy0 = g[0], g[1]
        gx1, gy1 = gx0 + g[2], gy0 + g[3]
        add(gx0, -gy0); add(gx1, -gy1)
    if b[0] > b[1]:
        return (0.0, 0.0, 0.0, 0.0)
    return tuple(b)


def ext_wall_pieces(rect, walls, shared=False):
    """Exterior wall pieces along the room box's edges (see RoomFeatures.extWallPieces).
    v5 (round 5): a wall with isShared = true (shared with a neighbour, a party wall) is NOT an exterior wall.
    shared=True returns the pieces of the SHARED walls instead (same rule), for f_house_shared_wall_len_m."""
    x0, x1, y0, y1 = rect
    if shared:
        ext = [(w["start"][0], -w["start"][1], w["end"][0], -w["end"][1]) for w in walls if w.get("isShared", False)]
    else:
        ext = [(w["start"][0], -w["start"][1], w["end"][0], -w["end"][1]) for w in walls
               if w["isExterior"] and not w.get("isShared", False)]
    edges = [(True, y1, x0, x1, 0.0), (False, x1, y0, y1, 90.0),
             (True, y0, x0, x1, 180.0), (False, x0, y0, y1, 270.0)]
    pieces = []
    for horiz, c, elo, ehi, azm in edges:
        spans = []
        for ax, ay, bx, by in ext:
            off_a = abs(ay - c) if horiz else abs(ax - c)
            off_b = abs(by - c) if horiz else abs(bx - c)
            al_a = ax if horiz else ay
            al_b = bx if horiz else by
            if off_a > WALL_SNAP_M or off_b > WALL_SNAP_M:
                continue
            length = math.hypot(bx - ax, by - ay)
            if length <= 0 or abs(al_b - al_a) < PARALLEL_COS * length:
                continue
            lo = max(elo, min(al_a, al_b))
            hi = min(ehi, max(al_a, al_b))
            if hi - lo > MIN_PIECE_M:
                spans.append((lo, hi))
        spans.sort()
        merged = []
        for lo, hi in spans:
            if merged and lo <= merged[-1][1]:
                merged[-1] = (merged[-1][0], max(merged[-1][1], hi))
            else:
                merged.append((lo, hi))
        for lo, hi in merged:
            if horiz:
                pieces.append({"x0": lo, "y0": c, "x1": hi, "y1": c, "azm": azm, "len": hi - lo})
            else:
                pieces.append({"x0": c, "y0": lo, "x1": c, "y1": hi, "azm": azm, "len": hi - lo})
    return pieces


def room_for(house, o):
    """HouseModel.room(for:): the opening's own room, else the room whose centre is nearest."""
    if o["room"] is not None:
        return o["room"]
    best, best_d = None, None
    for i, r in enumerate(house["rooms"]):
        d = math.hypot(r["center"][0] - o["position"][0], r["center"][1] - o["position"][1])
        if best is None or d < best_d:
            best, best_d = i, d
    return best


# Same as RoomFeatures.swift (effectiveOpenArea / openingCentreZ): full-height openings.
DOOR_LIKE = ("door", "opening", "archway", "hallway")


def effective_open_area(o):
    if o["openArea"] > 0:
        return o["openArea"]
    if o["kind"] in DOOR_LIKE:
        return max(0.0, o["width"]) * 2.0 * 0.5
    return max(0.04, max(0.0, o["width"]) * 0.15)


def opening_centre_z(o, room):
    if o["kind"] in DOOR_LIKE:
        open_h = 2.0
    else:
        open_h = min(2.0, effective_open_area(o) / o["width"]) if o["width"] > 0 else 0.3
    return room["floorZ"] + o["sillHeight"] + open_h / 2


def compass_deg(dx, dy_screen):
    return math.degrees(math.atan2(dx, -dy_screen)) % 360.0


def model_generator(pos, exhaust_angle):
    return pos[0], -pos[1], (90.0 + exhaust_angle * 180.0 / math.pi) % 360.0


def app_inputs(house):
    """(rooms, open_windows, house_rect) for features.case_features, as RoomFeatures.scene(for:)."""
    rooms = []
    for r in house["rooms"]:
        rect = model_rect(r)
        rooms.append({"rect": rect, "floor_z": r["floorZ"], "ceiling_h": r["ceilingHeight"],
                      "ext_walls": ext_wall_pieces(rect, house["walls"]),
                      # v5: shared (party) wall pieces; only f_house_shared_wall_len_m / f_room_shared_wall_len_m use them
                      "shared_walls": ext_wall_pieces(rect, house["walls"], shared=True)})
    wins = []
    for o in house["openings"]:
        if not o["isOpen"]:
            continue
        i = room_for(house, o)
        if i is None:
            continue
        wins.append({"x": o["position"][0], "y": -o["position"][1],
                     "z": opening_centre_z(o, house["rooms"][i]),
                     "azm": compass_deg(o["outwardNormal"][0], o["outwardNormal"][1]),
                     "area": effective_open_area(o), "room": i})
    return rooms, wins, building_rect(house)


# ============================================================ building the made-up houses
def wall(x1, y1, x2, y2, ext=True):
    return {"start": [x1, y1], "end": [x2, y2], "isExterior": ext}


def room(name, cx, cy, w, h, bed=False, fz=0.0, ch=2.44):
    return {"name": name, "center": [cx, cy], "size": [w, h], "isBedroom": bed, "floorZ": fz, "ceilingHeight": ch}


def opening(kind, x, y, nx, ny, room_idx, width=1.0, sill=None, is_open=False, area=0.0):
    if sill is None:
        sill = 0.9 if kind == "window" else (1.8 if kind == "vent" else 0.0)
    return {"kind": kind, "position": [x, y], "outwardNormal": [nx, ny], "width": width, "sillHeight": sill,
            "room": room_idx, "isOpen": is_open, "openArea": area}


def demo_house():
    """HouseModel.demo, copied exactly (one-storey ranch, about 50 x 32 ft)."""
    w, h = 15.0, 9.8
    walls = [wall(-w/2, -h/2, w/2, -h/2), wall(w/2, -h/2, w/2, h/2),
             wall(w/2, h/2, -w/2, h/2), wall(-w/2, h/2, -w/2, -h/2),
             wall(-1.5, -h/2, -1.5, h/2, False), wall(-w/2, 0.6, w/2, 0.6, False),
             wall(3.5, -h/2, 3.5, 0.6, False)]
    rooms = [room("Bedroom 1", -4.5, -2.2, 6, 5.3, True), room("Bedroom 2", -4.5, 2.7, 6, 4.3, True),
             room("Living room", 1.0, -2.2, 5, 5.3), room("Kitchen", 5.5, -2.2, 4, 5.3),
             room("Family room", 3.0, 2.7, 9, 4.3)]

    def op(k, x, y, nx, ny, ri):
        return opening(k, x, y, nx, ny, ri, width=0.9 if k == "door" else 1.0,
                       sill=0.9 if k == "window" else 0.0)
    openings = [op("window", -4.5, -h/2, 0, -1, 0), op("window", -w/2, -2.2, -1, 0, 0),
                op("window", -4.5, h/2, 0, 1, 1), op("window", -w/2, 2.7, -1, 0, 1),
                op("window", 1.0, -h/2, 0, -1, 2), op("door", 2.6, -h/2, 0, -1, 2),
                op("window", 5.5, -h/2, 0, -1, 3), op("vent", w/2, -1.0, 1, 0, 3),
                op("window", 3.0, h/2, 0, 1, 4), op("door", 6.0, h/2, 0, 1, 4)]
    return {"walls": walls, "openings": openings, "rooms": rooms, "garageRects": []}


def grid_house(rng, ncols, nrows, split_ext=False, ceiling=2.44, floor_z=0.0, x_off=0.0, y_off=0.0):
    """Rooms on a grid of columns/rows with random widths. Outside walls round the outline (in one piece,
    or one piece per room edge if split_ext), inside walls on the grid lines."""
    cw = [round(rng.uniform(2.5, 6.0), 3) for _ in range(ncols)]
    rh = [round(rng.uniform(2.5, 5.5), 3) for _ in range(nrows)]
    xs = [x_off]
    for v in cw:
        xs.append(round(xs[-1] + v, 6))
    ys = [y_off]
    for v in rh:
        ys.append(round(ys[-1] + v, 6))
    W0, W1, H0, H1 = xs[0], xs[-1], ys[0], ys[-1]
    walls = []
    if split_ext:
        for i in range(ncols):
            walls.append(wall(xs[i], H0, xs[i + 1], H0)); walls.append(wall(xs[i + 1], H1, xs[i], H1))
        for j in range(nrows):
            walls.append(wall(W1, ys[j], W1, ys[j + 1])); walls.append(wall(W0, ys[j + 1], W0, ys[j]))
    else:
        walls += [wall(W0, H0, W1, H0), wall(W1, H0, W1, H1), wall(W1, H1, W0, H1), wall(W0, H1, W0, H0)]
    for i in range(1, ncols):
        walls.append(wall(xs[i], H0, xs[i], H1, False))
    for j in range(1, nrows):
        walls.append(wall(W0, ys[j], W1, ys[j], False))
    rooms = []
    for j in range(nrows):
        for i in range(ncols):
            rooms.append(room("Room %d-%d" % (j, i), (xs[i] + xs[i + 1]) / 2, (ys[j] + ys[j + 1]) / 2,
                              cw[i], rh[j], bed=rng.random() < 0.4, fz=floor_z, ch=ceiling))
    return {"walls": walls, "openings": [], "rooms": rooms, "garageRects": []}, xs, ys


def add_random_openings(rng, house, xs, ys, n, p_open=0.4):
    """Windows and doors on outside edges of edge rooms, some of them open."""
    ncols, nrows = len(xs) - 1, len(ys) - 1
    for _ in range(n):
        side = rng.choice("NESW")
        if side in "NS":
            i = rng.randrange(ncols); j = 0 if side == "N" else nrows - 1
            x = round(rng.uniform(xs[i] + 0.6, xs[i + 1] - 0.6), 3)
            y = ys[0] if side == "N" else ys[-1]
            nx, ny = 0.0, (-1.0 if side == "N" else 1.0)
        else:
            j = rng.randrange(nrows); i = ncols - 1 if side == "E" else 0
            y = round(rng.uniform(ys[j] + 0.6, ys[j + 1] - 0.6), 3)
            x = xs[-1] if side == "E" else xs[0]
            nx, ny = (1.0 if side == "E" else -1.0), 0.0
        kind = rng.choice(["window", "window", "window", "door", "vent"])
        is_open = rng.random() < p_open
        width = 0.9 if kind == "door" else (0.3 if kind == "vent" else round(rng.uniform(0.6, 1.5), 2))
        if kind == "door":
            area = round(width * 2.0 * rng.uniform(0.2, 1.0), 4)
        elif kind == "vent":
            area = 0.05
        else:
            area = round(width * rng.uniform(0.05, 0.5), 4)
        house["openings"].append(opening(kind, x, y, nx, ny, j * ncols + i, width=width,
                                         is_open=is_open, area=area if is_open else 0.0))


def situation(name, house, gen_pos, exhaust, wind_speed, wind_from, temp, leak, indoor=None):
    # indoor = indoor temperature the user entered (C), or None = not entered (default_indoor_c)
    return {"name": name, "house": house, "generator": {"position": list(gen_pos), "exhaustAngle": exhaust},
            "weather": {"windSpeed": wind_speed, "windFromDegrees": wind_from, "outdoorTempC": temp,
                        "indoorTempC": indoor},
            "leakFactor": leak}


def build_cases():
    rng = random.Random(20261215)
    cases = []

    # 1-3: the app's demo house (case 1 = the app's default state when it starts)
    cases.append(situation("demo house, app start state", demo_house(), (0.0, 9.0), math.pi / 2, 2.0, 200.0, 2.0, 1.0))
    h = demo_house()
    h["openings"][0].update(isOpen=True, openArea=0.3)        # bedroom 1 north window
    h["openings"][5].update(isOpen=True, openArea=0.9)        # living room door
    cases.append(situation("demo, 2 open, generator west", h, (-12.0, -2.0), math.pi, 4.0, 270.0, -5.0, 1.4))
    h = demo_house()
    h["openings"][7].update(isOpen=True, openArea=0.05)       # kitchen vent
    h["openings"][6].update(isOpen=True, openArea=0.0)        # kitchen window: open, no area -> app default
    cases.append(situation("demo, 1.5 m from vent, light east wind", h, (9.0, -1.0), 0.0, 0.5, 90.0, 10.0, 1.8))

    # 4: one room, far generator, strong north wind
    one = {"walls": [wall(0, 0, 8, 0), wall(8, 0, 8, 6), wall(8, 6, 0, 6), wall(0, 6, 0, 0)],
           "rooms": [room("Studio", 4, 3, 8, 6, True)],
           "openings": [opening("window", 4, 0, 0, -1, 0, is_open=True, area=0.4),
                        opening("door", 8, 3, 1, 0, 0, width=0.9)], "garageRects": []}
    cases.append(situation("one room, far, strong wind", one, (4.0, -30.0), -math.pi / 2, 8.0, 0.0, -15.0, 0.7))

    # 5: generator INSIDE the attached garage (distance to the building = 0)
    g = json.loads(json.dumps(one))
    g["garageRects"] = [[8.0, 0.0, 6.0, 6.0]]
    cases.append(situation("generator in attached garage", g, (11.0, 3.0), 0.3, 3.0, 45.0, 0.0, 1.0))

    # 6: garage on the windward side, generator beside it
    g2 = json.loads(json.dumps(one))
    g2["garageRects"] = [[-6.5, 0.0, 6.5, 7.0]]
    cases.append(situation("garage outline, generator beside it", g2, (-9.0, 8.5), 2.2, 5.0, 300.0, 5.0, 1.4))

    # 7: two storeys: same footprint upstairs (floorZ 2.7), taller ceilings downstairs
    two, xs, ys = grid_house(rng, 2, 1, ceiling=2.6)
    up = []
    for r in two["rooms"]:
        u = dict(r); u["name"] = r["name"] + " (up)"; u["floorZ"] = 2.7; u["ceilingHeight"] = 2.44; up.append(u)
    two["rooms"] += up
    two["openings"].append(opening("window", (xs[0] + xs[1]) / 2, ys[0], 0, -1, 2, is_open=True, area=0.25))
    two["openings"][-1]["sillHeight"] = 0.8
    two["openings"].append(opening("door", xs[-1], (ys[0] + ys[1]) / 2, 1, 0, 1, width=0.9, is_open=True, area=1.2))
    cases.append(situation("two storeys", two, (xs[0] + 1.0, ys[0] - 5.0), math.pi * 1.5, 2.5, 160.0, -2.0, 1.0))

    # 8: 3 x 3 grid: the middle room has no outside wall
    g3, xs, ys = grid_house(rng, 3, 3, split_ext=True)
    add_random_openings(rng, g3, xs, ys, 8, p_open=0.5)
    cases.append(situation("3x3 grid, interior room, split outside walls", g3, (xs[-1] + 6.0, ys[1]), 0.0,
                           1.2, 75.0, 12.0, 1.8))

    # 9: messy scan: duplicate, overlapping, slightly offset, diagonal and stub walls
    messy = {"walls": [wall(0, 0, 5, 0), wall(4, 0.05, 10, 0.05), wall(3, 0, 6, 0),     # top: 3 overlapping
                       wall(10, 0, 10, 4), wall(10.2, 4, 10.2, 7),                      # right, 2nd piece 0.2 m out
                       wall(10, 7, 0, 7),                                               # bottom
                       wall(0, 7, 0, 3.5), wall(0.1, 3.5, 0.1, 0),                      # left in two pieces
                       wall(0, 2, 0.25, 2.2),                                           # short stub near the left edge
                       wall(6, 7, 7.5, 6.2),                                            # diagonal piece near the bottom
                       wall(5, 0, 5, 7, False)],                                        # inside wall
             "rooms": [room("West", 2.5, 3.5, 5, 7, True), room("East", 7.5, 3.5, 5, 7)],
             "openings": [opening("window", 2.0, 0, 0, -1, 0, is_open=True, area=0.2),
                          opening("window", 10.1, 5.0, 1, 0, 1, is_open=True, area=0.6),
                          opening("door", 7.0, 7.0, 0, 1, None, width=0.9, is_open=True, area=0.0)],
             "garageRects": []}
    cases.append(situation("messy scanned walls, opening without room id", messy, (13.0, 9.0), 0.8,
                           3.5, 315.0, 8.0, 1.0))

    # 10: odd angles: exhaust beyond 2 pi, wind from almost north, calm wind
    h = demo_house()
    h["openings"][8].update(isOpen=True, openArea=0.12)
    cases.append(situation("exhaust angle 7 rad, wind 359.9 deg", h, (2.0, 12.0), 7.0, 3.0, 359.9, 15.0, 0.7))
    cases.append(situation("calm wind (0 m/s), exhaust toward house", demo_house(), (-3.0, -8.0), math.pi / 2,
                           0.0, 0.0, 20.0, 1.0))
    cases.append(situation("negative exhaust angle, very close to wall", demo_house(), (-8.3, 1.0), -2.5,
                           6.0, 225.0, -10.0, 1.4))

    # 13-20: random grid houses, random spots and weather
    for n in range(8):
        nc, nr = rng.randint(1, 4), rng.randint(1, 3)
        gh, xs, ys = grid_house(rng, nc, nr, split_ext=rng.random() < 0.5, ceiling=round(rng.uniform(2.3, 3.0), 2),
                                x_off=round(rng.uniform(-10, 0), 2), y_off=round(rng.uniform(-8, 0), 2))
        add_random_openings(rng, gh, xs, ys, rng.randint(0, 7))
        if rng.random() < 0.3:
            gh["garageRects"] = [[xs[-1], ys[0], round(rng.uniform(3, 6), 2), round(ys[-1] - ys[0], 3)]]
        cx, cy = (xs[0] + xs[-1]) / 2, (ys[0] + ys[-1]) / 2
        ang = rng.uniform(0, 2 * math.pi)
        dist = rng.uniform(1.0, 25.0)
        half = max(xs[-1] - xs[0], ys[-1] - ys[0]) / 2
        gx = round(cx + (half + dist) * math.cos(ang), 3)
        gy = round(cy + (half + dist) * math.sin(ang), 3)
        exhaust = round(rng.uniform(-math.pi, 3 * math.pi), 4)
        cases.append(situation("random house %d (%dx%d)" % (n + 1, nc, nr), gh, (gx, gy), exhaust,
                               round(rng.uniform(0, 10), 2), round(rng.uniform(0, 360), 1),
                               round(rng.uniform(-15, 25), 1), rng.choice([0.7, 1.0, 1.4, 1.8])))

    # 21-26 (v3): indoor temperature entered by the user, and round-2 plume situations
    h = demo_house()
    h["openings"][0].update(isOpen=True, openArea=0.3)
    cases.append(situation("v3: indoor 21 C entered, cold day", h, (0.0, 9.0), math.pi / 2, 2.0, 200.0,
                           -5.0, 1.0, indoor=21.0))
    cases.append(situation("v3: hot day, indoor 33 C entered", demo_house(), (10.0, 0.0), 0.0, 3.0, 90.0,
                           31.0, 1.4, indoor=33.0))
    cases.append(situation("v3: just below 20 C, default indoor (range ends swapped)", demo_house(),
                           (-10.0, -3.0), math.pi, 1.0, 270.0, 19.5, 1.0))
    cases.append(situation("v3: indoor = outdoor entered", one, (4.0, 8.0), math.pi / 2, 5.0, 180.0,
                           25.0, 0.7, indoor=25.0))
    h = demo_house()
    h["openings"][8].update(isOpen=True, openArea=0.3)        # family room window on the south wall
    # generator south of the house in a north wind (downwind of it), exhaust pointed south, away
    cases.append(situation("v3: generator downwind of house, exhaust away", h, (0.0, 10.0), math.pi / 2,
                           4.0, 0.0, 5.0, 1.0, indoor=18.0))
    # generator north of the house in a north wind (upwind), exhaust pointed south at the house,
    # wind so light that the local wind is u_min
    cases.append(situation("v3: exhaust toward house, calm", h, (0.0, -9.0), math.pi / 2, 0.2, 0.0,
                           0.0, 1.8))
    return cases


def plume_cases():
    """Direct checks of plume.co_at_openings (mg/m3), with and without a building outline."""
    rng = random.Random(7)
    out = []
    for n in range(6):
        pts = [{"x": round(rng.uniform(-10, 10), 3), "y": round(rng.uniform(-8, 8), 3),
                "z": round(rng.uniform(0.3, 6.0), 3), "wazm": rng.choice([0.0, 90.0, 180.0, 270.0, 37.5])}
               for _ in range(12)]
        bbox = None if n == 0 else (-10.0, 10.0, -8.0, 8.0 + n)
        gen = {"x": round(rng.uniform(-20, 20), 3), "y": round(rng.uniform(-20, 20), 3),
               "exhaust_dir": round(rng.uniform(0, 360), 2)}
        if n == 5:
            gen["x"], gen["y"] = 0.0, 0.0                   # inside the outline: no exhaust jet
        ws, wd, q = round(rng.uniform(0, 10), 2), round(rng.uniform(0, 360), 1), rng.choice([1.0, 0.15])
        add(out, "plume %d" % (n + 1), pts, gen, ws, wd, q, bbox)

    # v3 (round 2) situations: a house box (-6, 6, -4, 4), points round its walls and on the wind line
    bbox = (-6.0, 6.0, -4.0, 4.0)
    ring = []
    for x in (-5.0, -2.0, 0.0, 2.0, 5.0):
        ring.append({"x": x, "y": 4.0, "z": 1.2, "wazm": 0.0})
        ring.append({"x": x, "y": -4.0, "z": 1.2, "wazm": 180.0})
    for y in (-3.0, 0.0, 3.0):
        ring.append({"x": 6.0, "y": y, "z": 1.2, "wazm": 90.0})
        ring.append({"x": -6.0, "y": y, "z": 1.2, "wazm": 270.0})
    v3 = [
        # (name, generator, wind speed, wind FROM). Wind from 180 = a south wind blowing north, so a
        # generator north of the house is behind it (downwind).
        ("v3: generator behind house, exhaust away", {"x": 0.0, "y": 9.0, "exhaust_dir": 0.0}, 4.0, 180.0),
        ("v3: generator behind house, exhaust toward", {"x": 0.0, "y": 9.0, "exhaust_dir": 180.0}, 4.0, 180.0),
        ("v3: generator upwind, exhaust toward, calm", {"x": 0.0, "y": 8.0, "exhaust_dir": 180.0}, 0.0, 0.0),
        ("v3: generator at a corner, exhaust sideways", {"x": 8.0, "y": -6.0, "exhaust_dir": 45.0}, 6.0, 300.0),
    ]
    for name, gen, ws, wd in v3:
        # add points exactly downwind and upwind of the plume start
        jl = plume.jet_shift(gen, bbox, plume.DEFAULTS["jet_len"])
        ed = math.radians(gen["exhaust_dir"])
        sx, sy = gen["x"] + jl * math.sin(ed), gen["y"] + jl * math.cos(ed)
        to = math.radians((wd + 180.0) % 360.0)
        extra = [{"x": sx + d * math.sin(to), "y": sy + d * math.cos(to), "z": 1.2, "wazm": a}
                 for d in (3.0, -3.0) for a in (0.0, 180.0)]
        add(out, name, ring + extra, gen, ws, wd, 1.0, bbox)
    return out


def add(out, name, pts, gen, ws, wd, q, bbox):
    conc = plume.co_at_openings(pts, gen, ws, wd, q, None, bbox)
    out.append({"name": name,
                "points": [[p["x"], p["y"], p["z"], p["wazm"]] for p in pts],
                "genX": gen["x"], "genY": gen["y"], "exhaustDeg": gen["exhaust_dir"],
                "windSpeed": ws, "windFromDeg": wd, "q": q,
                "bbox": list(bbox) if bbox else None, "expectedMgM3": conc})


def main():
    cases_out = []
    for c in build_cases():
        house = c["house"]
        rooms, wins, rect = app_inputs(house)
        gx, gy, exh = model_generator(c["generator"]["position"], c["generator"]["exhaustAngle"])
        w = c["weather"]
        rows = features.case_features(rooms, gx, gy, exh, w["windSpeed"], w["windFromDegrees"],
                                      w["outdoorTempC"], c["leakFactor"], wins, rect,
                                      indoor_c=w["indoorTempC"])
        feats = [[float(r[name]) for name in features.FEATURES] for r in rows]
        for row in feats:
            assert all(math.isfinite(v) for v in row), c["name"]
        c["expected"] = {
            "houseRect": list(rect),
            "generator": {"x": gx, "y": gy, "exhaustDeg": exh},
            "rooms": [{"rect": list(r["rect"]), "floorZ": r["floor_z"], "ceilingH": r["ceiling_h"],
                       "extWalls": r["ext_walls"]} for r in rooms],
            "openWindows": wins,
            "features": feats,
        }
        cases_out.append(c)

    doc = {
        "about": ("v3 (round 2). Expected features from pipeline/features.py case_features + plume.py for "
                  "made-up houses in the app's HouseModel form. weather.indoorTempC null = not entered "
                  "(default_indoor_c). Checked by GenSpotTests/FeatureParityTests.swift."),
        "generatedBy": "ios/parity/make_parity_cases.py",
        "tolerance": TOLERANCE,
        "featureNames": list(features.FEATURES),
        "plumeCases": plume_cases(),
        "houseCases": cases_out,
    }
    text = json.dumps(doc, indent=1, allow_nan=False)
    targets = [os.path.join(HERE, "parity_cases.json"),
               os.path.abspath(os.path.join(HERE, "..", "GenSpotTests", "parity_cases.json"))]
    for path in targets:
        tmp = os.path.join("/tmp", "parity_cases_%d.json" % os.getpid())
        with open(tmp, "w") as f:
            f.write(text)
        with open(tmp) as fsrc, open(path, "w") as fdst:
            fdst.write(fsrc.read())
        os.remove(tmp)
    n_rooms = sum(len(c["expected"]["features"]) for c in cases_out)
    n_open = sum(len(c["expected"]["openWindows"]) for c in cases_out)
    print("wrote %d house cases (%d room rows, %d open windows/doors) and %d plume cases to:"
          % (len(cases_out), n_rooms, n_open, len(doc["plumeCases"])))
    for p in targets:
        print("  " + p)


if __name__ == "__main__":
    main()
