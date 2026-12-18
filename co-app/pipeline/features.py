"""
features.py - turn physics runs into the training table for the app's per-room model.

WHY PER ROOM: we only have 6 real NIST houses, but the app must work on the user's own
house (scanned with Apple RoomPlan). So the model never sees "which house is this".
Instead it sees, for ONE room at a time, simple numbers that the phone can also work out
from its own floor plan and the user's inputs: how far the generator is, whether the
wind blows from the generator toward the room, how big the room is, which windows are
open, and what our outdoor plume formula (plume.py) predicts right outside the room.

Every feature is documented in ../model/FEATURE_SPEC.md (name, unit, how computed) so the
Swift app can compute exactly the same numbers. The per-case function `case_features`
uses only plain math (loops, sqrt, cos) so it ports line by line to Swift.

What the app does NOT know, and so no feature uses: CONTAM's hidden leak paths (where
the cracks are and how big), interior doors, the HVAC ducts, the attic and garage.

Coordinates: metres, x = east, y = north (the app's screen y points DOWN = south, so the
app uses y_north = -y_screen). Directions are compass degrees, clockwise from north.
Wind direction is where the wind comes FROM.

Round 2 (v3, Dec 2026): the indoor temperature is an input (f_temp_diff_c = indoor - outdoor,
was 20 - outdoor), and the table carries a second set of labels from the cautious plume
(y_peak_ppm_cautious, y_mean_ppm_cautious). The f_plume_* features always use the CENTRAL
plume constants (plume.DEFAULTS): the phone ports one plume formula with one set of constants.

Round 3 (v4, Dec 2026): two training-side changes, none in case_features (so no Swift change):
  * every room's outside walls are found the APP's way (app_ext_walls = RoomFeatures.extWallPieces:
    exterior walls along the edges of the room's rectangle), not from NIST's sketch, so the
    training features are exactly the ones the app computes;
  * room-merge augmentation: each case also appears with neighbouring rooms merged (merge_id 1-3:
    partial, one room per floor, one room for the house), as an Apple RoomPlan scan can show
    them. A merged room is the box around its members; its labels are the members' highest peak
    and volume-weighted 8-h mean, so the worst room of a case is the same in every version.
  See ../model/FEATURE_SPEC.md "Changes in v4".

Round 5 (v5, Dec 2026): SHARED (party) walls. The app lets the user mark an outside wall as "shared with a
neighbour" (HouseModel wall isShared). A shared wall is NOT an outside wall: case_features never sees it
(no exterior wall piece, no wall length, no faces-generator / wind-into-wall, no plume sample point),
because air cannot pass it (NIST's attached houses: no flow paths in the side walls, TN 2329).
In training, a NIST house's shared walls are the sketch walls on a side of the building outline that has
NO envelope flow path in CONTAM (party_sides). Detached houses have none, so their features are exactly v4.
Two new house-level columns are written (always; 0 for detached houses): f_house_shared_wall_len_m (sum
over rooms of the shared-wall pieces along the room's edges, found with the same app rule) and
f_room_shared_wall_len_m. Whether the model uses them is the model's choice (model/feature_order.json).
Opt in with shared_walls=True (features.py --v5); without it every function behaves exactly as v4.
  See ../model/FEATURE_SPEC.md "Changes in v5".

Run (makes ../data/features/rooms_<name>.parquet + .json):
  /tmp/venv/bin/python features.py ../data/sweep/sweep_v4.parquet --name v4 --v4 --merge-variants 3
  /tmp/venv/bin/python features.py ../data/sweep/sweep_v3.parquet --name v3        (v3 rules)
"""
import argparse
import json
import math
import random
import os
import shutil
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import plume
import prj_tools
import run_contam as rc

HOUSE_DIR = os.path.abspath(os.path.join(HERE, "..", "data", "houses"))
FEAT_DIR = os.path.abspath(os.path.join(HERE, "..", "data", "features"))

INDOOR_C_V2 = 20.0       # indoor temperature of every round-1 (v1/v2) CONTAM run (deg C)
MGM3_PER_PPM = plume.FEATURE_MGM3_PER_PPM   # fixed 1.145 scale for the plume FEATURES only
SAMPLE_STEP_M = 1.0      # exterior walls are sampled about every 1 m
SAMPLE_HEIGHT_M = 1.2    # sample height above the room's floor (window-ish height)
MIN_SAMPLE_Z_M = 0.3     # basement walls: sample the part above the ground
ATTIC_M = 1.22           # roof space above the top ceiling (NIST houses: 4 ft)
NO_WINDOW_DIST_M = 50.0  # value of f_gen_dist_open_win_m when no window is open
WINDWARD_FLOOR = 0.05    # weight floor for walls that do not face the wind
OUT_FACE = -1.0          # value of faces/wind-into features for a room with no outside wall

# Feature names, in the order the model expects them. Keep in sync with FEATURE_SPEC.md.
FEATURES = [
    # generator position relative to this room
    "f_gen_dist_house_m", "f_gen_dist_room_m", "f_gen_downwind_room", "f_gen_crosswind_room_m",
    "f_exhaust_toward_room",
    # this room
    "f_room_area_m2", "f_room_volume_m3", "f_room_floor_z_m", "f_room_ext_wall_len_m",
    "f_room_faces_gen", "f_room_wind_into_wall",
    # open windows / doors
    "f_room_open_win_area_m2", "f_house_n_open_win", "f_house_open_win_area_m2", "f_gen_dist_open_win_m",
    # weather and whole house
    "f_wind_speed_ms", "f_temp_diff_c", "f_leak_factor", "f_house_volume_m3", "f_house_n_rooms",
    "f_house_height_m", "f_house_ext_wall_len_m",
    # physics features: plume.py's outdoor CO (ppm at 1 kg/h) right outside the walls
    "f_plume_room_max_ppm", "f_plume_room_mean_ppm", "f_plume_room_windward_ppm", "f_plume_room_win_ppm",
    "f_plume_house_max_ppm", "f_plume_house_mean_ppm", "f_plume_house_windward_ppm",
    "f_plume_openwin_flux",
]
ID_COLS = ["case_id", "house_name", "room_name", "is_bedroom", "distance_m", "q_kg_h"]
TARGETS = ["y_peak_ppm", "y_mean_ppm"]                       # central plume (TN 1637 fit)
TARGETS_CAUTIOUS = ["y_peak_ppm_cautious", "y_mean_ppm_cautious"]   # cautious plume (v3 only)
# The cautious plume is NOT higher than the central one in every row (it is lower close in,
# where its long exhaust jet and plume rise carry CO over the house). The upper estimate the
# physics review recommends is the larger of the two, room by room (v3 only).
TARGETS_UPPER = ["y_peak_ppm_upper", "y_mean_ppm_upper"]
# after the targets: base_house/variant for leave-one-house-out; temp_c/indoor_c for analysis
# (the model sees only their difference, f_temp_diff_c)
EXTRA_COLS = ["base_house", "variant", "temp_c", "indoor_c"]
# v4 (room-merge augmentation): which version of the house's room list a row comes from.
#   merge_id        0 = the rooms exactly as CONTAM has them; 1, 2, 3 = merged versions
#   merge_kind      "none", "partial" (some neighbours merged), "per_floor" (one room per floor),
#                   "whole" (one room for the whole house)
#   merge_level     0 = no merging ... 1 = a single room: (n_rooms_true - n_rooms_visible) / (n_rooms_true - 1)
#   n_rooms_true    rooms in the CONTAM house;  n_rooms_visible = rooms the app would see
#                   (= f_house_n_rooms);  n_members = CONTAM rooms inside this (merged) room
MERGE_COLS = ["merge_id", "merge_kind", "merge_level", "n_rooms_true", "n_rooms_visible", "n_members"]
# v5 (shared / party walls): candidate features, written after the 30 v4 features in the v5 table.
#   f_house_shared_wall_len_m  sum over rooms of the SHARED wall pieces along each room's edges (m); 0 = detached
#   f_room_shared_wall_len_m   the same for this room only (m)
SHARED_FEATURES = ["f_house_shared_wall_len_m", "f_room_shared_wall_len_m"]


# ============================================================ indoor temperature (power outage)
def indoor_temp_range(temp_c):
    """
    Plausible indoor temperature (C) of the lived-in rooms during a power outage, for an
    outdoor temperature temp_c. Training (sweep v3) draws uniformly from this range.
      * Warm weather (outdoor above 20 C): no air conditioning, so the house sits at the
        outdoor temperature or up to 4 C above it (people, appliances on the generator, sun
        through the windows):  indoor = T + U(0, 4).
      * Cool weather (outdoor 20 C or below): a furnace may run on the generator, or the
        house is still holding heat, so it is at least 3 C warmer than outside and at least
        10 C, up to a normal 22 C thermostat:  indoor = U(max(T + 3, 10), 22).
        Just below 20 C, T + 3 is above 22 C; then the range is [22, T + 3] (ends swapped
        so the range is never empty).
    This is the round-2 rule set by the project owner (Dec 2026). The stack effect depends on
    indoor - outdoor (feature f_temp_diff_c), which is why the indoor temperature matters.
    """
    t = float(temp_c)
    if t > 20.0:
        return t, t + 4.0
    lo, hi = max(t + 3.0, 10.0), 22.0
    return (lo, hi) if lo <= hi else (hi, lo)


def default_indoor_c(temp_c):
    """What the app should assume when the user does not enter an indoor temperature:
    the middle of indoor_temp_range (e.g. 16 C at 0 C outside, 21.5 C at 18 C, 37 C at 35 C)."""
    lo, hi = indoor_temp_range(temp_c)
    return 0.5 * (lo + hi)


# ============================================================ the portable part (-> Swift)
def _seg_dist(px, py, x0, y0, x1, y1):
    """Shortest distance from point (px, py) to the line segment (x0, y0)-(x1, y1)."""
    dx, dy = x1 - x0, y1 - y0
    L2 = dx * dx + dy * dy
    t = 0.0 if L2 == 0 else max(0.0, min(1.0, ((px - x0) * dx + (py - y0) * dy) / L2))
    return math.hypot(px - (x0 + t * dx), py - (y0 + t * dy))


def _rect_dist(px, py, rect):
    """Distance from a point to an axis-aligned rectangle (0 if inside). rect = (x0, x1, y0, y1)."""
    x0, x1, y0, y1 = rect
    return math.hypot(max(x0 - px, 0.0, px - x1), max(y0 - py, 0.0, py - y1))


def wall_samples(room):
    """Points along the room's exterior walls: (x, y, z, wall facing deg, length weight m)."""
    pts = []
    z = max(room["floor_z"] + SAMPLE_HEIGHT_M, MIN_SAMPLE_Z_M)
    for w in room["ext_walls"]:
        n = max(1, int(math.ceil(w["len"] / SAMPLE_STEP_M - 1e-9)))
        for k in range(n):
            t = (k + 0.5) / n
            pts.append((w["x0"] + t * (w["x1"] - w["x0"]), w["y0"] + t * (w["y1"] - w["y0"]),
                        z, w["azm"], w["len"] / n))
    return pts


def case_features(rooms, gen_x, gen_y, exhaust_deg, wind_speed, wind_from_deg, temp_c,
                  leak_factor, open_windows, house_rect=None, plume_params=None, indoor_c=None):
    """
    One feature row per room, for one situation.
      temp_c       outdoor temperature (C); indoor_c = indoor temperature of the lived-in rooms
                   (C), None = default_indoor_c(temp_c)
      rooms        list of {rect (x0, x1, y0, y1), floor_z, ceiling_h, ext_walls [{x0, y0, x1, y1, azm, len}]}
      gen_x, gen_y generator position; exhaust_deg = compass direction the exhaust points
      open_windows list of {x, y, z (centre height above ground), azm (wall facing), area m2, room (index)}
      house_rect   (x0, x1, y0, y1) outline of the whole BUILDING, including an attached garage
                   (the wind flows round the whole building). Default: box around the rooms.
    Returns a list (same order as rooms) of dicts {feature name: value}.
    """
    t_in = default_indoor_c(temp_c) if indoor_c is None else indoor_c
    # --- unit vector the wind blows TOWARD (x east, y north)
    to = math.radians(wind_from_deg + 180.0)
    wx, wy = math.sin(to), math.cos(to)
    ex, ey = math.sin(math.radians(exhaust_deg)), math.cos(math.radians(exhaust_deg))

    # --- whole-house numbers
    if house_rect is None:
        house_rect = (min(r["rect"][0] for r in rooms), max(r["rect"][1] for r in rooms),
                      min(r["rect"][2] for r in rooms), max(r["rect"][3] for r in rooms))
    hx0, hx1, hy0, hy1 = house_rect
    area = [(r["rect"][1] - r["rect"][0]) * (r["rect"][3] - r["rect"][2]) for r in rooms]
    vol = [a * r["ceiling_h"] for a, r in zip(area, rooms)]
    house_height = max(r["floor_z"] + r["ceiling_h"] for r in rooms)
    ext_len = [sum(w["len"] for w in r["ext_walls"]) for r in rooms]
    # v5: shared (party) wall pieces of each room (optional; only used for the two shared-wall columns).
    # They are NOT in ext_walls, so nothing else below sees them.
    sh_len = [sum(w["len"] for w in r.get("shared_walls", ())) for r in rooms]

    # --- every point where outdoor CO is needed: wall samples of every room, then windows
    pts, owner, weight, is_win = [], [], [], []
    for i, r in enumerate(rooms):
        for (x, y, z, azm, wt) in wall_samples(r):
            pts.append({"x": x, "y": y, "z": z, "wazm": azm}); owner.append(i); weight.append(wt); is_win.append(False)
    for w in open_windows:
        pts.append({"x": w["x"], "y": w["y"], "z": w["z"], "wazm": w["azm"]})
        owner.append(w["room"]); weight.append(0.0); is_win.append(True)
    # one extra point at roof height, only so plume.py sees the house's true height
    # (it takes the height from the highest point it is given); its value is not used
    pts.append({"x": (hx0 + hx1) / 2, "y": (hy0 + hy1) / 2, "z": house_height + ATTIC_M, "wazm": 0.0})
    gen = {"x": gen_x, "y": gen_y, "exhaust_dir": exhaust_deg}
    conc = plume.co_at_openings(pts, gen, wind_speed, wind_from_deg, 1.0, plume_params, house_rect)
    ppm = [c / MGM3_PER_PPM for c in conc[:-1]]

    # how squarely the wind hits each point's wall (+1 head-on, -1 wall faces downwind)
    into = [-(math.sin(math.radians(p["wazm"])) * wx + math.cos(math.radians(p["wazm"])) * wy) for p in pts[:-1]]
    ww = [wt * max(WINDWARD_FLOOR, a) for wt, a in zip(weight, into)]

    # house-level physics features
    wall_idx = [k for k in range(len(ppm)) if not is_win[k]]
    win_idx = [k for k in range(len(ppm)) if is_win[k]]
    tot_w = sum(weight[k] for k in wall_idx)
    tot_ww = sum(ww[k] for k in wall_idx)
    house_max = max(ppm) if ppm else 0.0
    house_mean = sum(ppm[k] * weight[k] for k in wall_idx) / tot_w if tot_w > 0 else 0.0
    house_wind = sum(ppm[k] * ww[k] for k in wall_idx) / tot_ww if tot_ww > 0 else 0.0
    win_flux = sum(open_windows[j]["area"] * ppm[k] for j, k in enumerate(win_idx))
    n_win = len(open_windows)
    win_area = sum(w["area"] for w in open_windows)
    d_win = min([math.hypot(w["x"] - gen_x, w["y"] - gen_y) for w in open_windows] or [NO_WINDOW_DIST_M])

    rows = []
    for i, r in enumerate(rooms):
        x0, x1, y0, y1 = r["rect"]
        cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
        vx, vy = cx - gen_x, cy - gen_y                 # generator -> room centre
        vd = math.hypot(vx, vy)
        # distance to the nearest exterior wall of the room (or to the room if it has none)
        if r["ext_walls"]:
            d_room = min(_seg_dist(gen_x, gen_y, w["x0"], w["y0"], w["x1"], w["y1"]) for w in r["ext_walls"])
        else:
            d_room = _rect_dist(gen_x, gen_y, r["rect"])
        # do the room's outside walls face the generator / the wind? (best wall)
        faces, wind_in = OUT_FACE, OUT_FACE
        for w in r["ext_walls"]:
            nx, ny = math.sin(math.radians(w["azm"])), math.cos(math.radians(w["azm"]))
            mx, my = (w["x0"] + w["x1"]) / 2, (w["y0"] + w["y1"]) / 2
            gx, gy = gen_x - mx, gen_y - my
            gd = math.hypot(gx, gy)
            faces = max(faces, (nx * gx + ny * gy) / gd if gd > 1e-6 else 1.0)
            wind_in = max(wind_in, -(nx * wx + ny * wy))
        mine = [k for k in wall_idx if owner[k] == i]
        mine_win = [k for k in win_idx if owner[k] == i]
        sw = sum(weight[k] for k in mine)
        sww = sum(ww[k] for k in mine)
        rows.append({
            "f_gen_dist_house_m": _rect_dist(gen_x, gen_y, house_rect),
            "f_gen_dist_room_m": d_room,
            "f_gen_downwind_room": (vx * wx + vy * wy) / vd if vd > 1e-6 else 0.0,
            "f_gen_crosswind_room_m": abs(-vx * wy + vy * wx),
            "f_exhaust_toward_room": (vx * ex + vy * ey) / vd if vd > 1e-6 else 0.0,
            "f_room_area_m2": area[i],
            "f_room_volume_m3": vol[i],
            "f_room_floor_z_m": r["floor_z"],
            "f_room_ext_wall_len_m": ext_len[i],
            "f_room_faces_gen": faces,
            "f_room_wind_into_wall": wind_in,
            "f_room_open_win_area_m2": sum(w["area"] for w in open_windows if w["room"] == i),
            "f_house_n_open_win": float(n_win),
            "f_house_open_win_area_m2": win_area,
            "f_gen_dist_open_win_m": min(d_win, NO_WINDOW_DIST_M),
            "f_wind_speed_ms": wind_speed,
            "f_temp_diff_c": t_in - temp_c,
            "f_leak_factor": leak_factor,
            "f_house_volume_m3": sum(vol),
            "f_house_n_rooms": float(len(rooms)),
            "f_house_height_m": house_height,
            "f_house_ext_wall_len_m": sum(ext_len),
            "f_plume_room_max_ppm": max([ppm[k] for k in mine + mine_win] or [0.0]),
            "f_plume_room_mean_ppm": sum(ppm[k] * weight[k] for k in mine) / sw if sw > 0 else 0.0,
            "f_plume_room_windward_ppm": sum(ppm[k] * ww[k] for k in mine) / sww if sww > 0 else 0.0,
            "f_plume_room_win_ppm": max([ppm[k] for k in mine_win] or [0.0]),
            "f_plume_house_max_ppm": house_max,
            "f_plume_house_mean_ppm": house_mean,
            "f_plume_house_windward_ppm": house_wind,
            "f_plume_openwin_flux": win_flux,
        })
        if "shared_walls" in r:                         # v5 columns (only when the caller gives shared walls)
            rows[-1]["f_house_shared_wall_len_m"] = sum(sh_len)
            rows[-1]["f_room_shared_wall_len_m"] = sh_len[i]
    return rows


# ============================================================ the app's room walls (-> Swift, already there)
# The app does not know which wall belongs to which room. It has a list of the house's walls
# (HouseModel.walls, each marked isExterior) and one rectangle per room. RoomFeatures.swift
# (extWallPieces) gives a room every piece of exterior wall that runs ALONG one of the 4 edges
# of its rectangle. Since v4 the training table uses exactly this rule too (app_ext_walls), so
# the model is trained on the walls the app will really find, also for merged rooms.
WALL_SNAP_M = 0.3      # a wall counts as "along" an edge if both its ends are this close to it
MIN_PIECE_M = 0.05     # ignore overlaps shorter than this (corner touches)
PARALLEL_COS = 0.9     # the wall must run along the edge (|cos angle| >= 0.9)


def app_ext_walls(rect, walls):
    """
    Exterior wall pieces of a room, found the app's way (RoomFeatures.extWallPieces):
      rect  = the room's rectangle (x0, x1, y0, y1), x east, y north
      walls = the building's exterior walls, a list of (x0, y0, x1, y1) segments (all floors)
    For each edge of the rectangle (north, east, south, west, in that order), take every wall
    whose two ends are both within WALL_SNAP_M of the edge's line and which runs along it, cut
    it to the edge's length, join overlapping bits, and put the pieces ON the edge, facing out.
    Returns [{x0, y0, x1, y1, azm, len}], pieces running from the smaller coordinate to the larger.
    """
    x0, x1, y0, y1 = rect
    edges = [(True, y1, x0, x1, 0.0), (False, x1, y0, y1, 90.0),
             (True, y0, x0, x1, 180.0), (False, x0, y0, y1, 270.0)]
    pieces = []
    for horiz, c, elo, ehi, azm in edges:
        spans = []
        for ax, ay, bx, by in walls:
            off_a = abs(ay - c) if horiz else abs(ax - c)      # how far each end is from the edge line
            off_b = abs(by - c) if horiz else abs(bx - c)
            al_a = ax if horiz else ay                          # position along the edge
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
        for lo, hi in spans:                                   # join overlapping spans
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


# ============================================================ training-side helpers (Python only)
_GEOM = {}
_ZONE_VOL = {}
_ADJ = {}
MERGE_SEED = 4004      # merged versions are random but repeatable: seed = MERGE_SEED * 1000003 + case_id


def building_ext_walls(rooms, shared=None):
    """The building's exterior walls as the app's HouseModel would list them: every exterior wall
    piece of every lived-in room (all floors), each one once (the same list make_parity_cases.py
    writes into the app's HouseModel). Walls to the garage are NOT exterior (the garage is a zone).
    v5: shared=None (default, v4) -> every wall; shared=False -> only walls NOT marked shared (the
    outside walls the features use); shared=True -> only the walls marked shared (party walls).
    A wall is marked shared by house_rooms(..., shared_walls=True) (key "shared" on the wall piece)."""
    walls, seen = [], set()
    for r in rooms:
        for w in r["ext_walls"]:
            if shared is not None and bool(w.get("shared", False)) != shared:
                continue
            key = tuple(round(v, 6) for v in (w["x0"], w["y0"], w["x1"], w["y1"]))
            if key in seen:
                continue
            seen.add(key)
            walls.append((w["x0"], w["y0"], w["x1"], w["y1"]))
    return walls


_PARTY = {}
PARTY_PATH_SNAP_M = 0.5     # an envelope path within this of a side's outline line opens that side
SIDE_AZM = {"N": 0.0, "E": 90.0, "S": 180.0, "W": 270.0}


def party_sides(house_file):
    """
    v5: the sides (compass azimuths of the outward wall normal, 0/90/180/270) of the building outline
    that are SHARED with a neighbour (party walls), read from CONTAM: a side is shared if NO envelope
    flow path (leak, vent, door) of the house faces that way (path wall azimuth) and sits on that
    side's outline line (within PARTY_PATH_SNAP_M). NIST TN 2329: the attached dwellings (AH-*) are
    interior townhouse units "with no leakage paths in the sidewalls between the adjoining units".
    Roof/floor paths (not on a side's line) do not count. Detached houses: empty (checked).
    Frame = the base house (no variant)."""
    if house_file not in _PARTY:
        house = rc.load_house(os.path.join(HOUSE_DIR, house_file))
        x0, x1, y0, y1 = building_outline(house_file)
        line = {"N": ("y", y1), "S": ("y", y0), "E": ("x", x1), "W": ("x", x0)}
        out = []
        for side, azm in SIDE_AZM.items():
            ax, c = line[side]
            hit = [e for e in house["envelope"] if abs(((e["wazm"] - azm) + 180) % 360 - 180) < 1.0
                   and abs((e["x"] if ax == "x" else e["y"]) - c) <= PARTY_PATH_SNAP_M]
            if not hit:
                out.append(azm)
        _PARTY[house_file] = sorted(out)
    return _PARTY[house_file]


def mark_shared(rooms, house_file, variant=None):
    """v5: set w["shared"] on every room's sketch exterior wall piece that lies on a shared side of the
    building outline (party_sides): same facing (within 1 deg) and within WALL_SNAP_M of that side's
    line in the variant's frame. Returns the rooms (walls copied, the cached geometry is not changed)."""
    v = variant or {}
    sides = [prj_tools.transform_azm(a, v) % 360.0 if v else a for a in party_sides(house_file)]
    x0, x1, y0, y1 = building_outline(house_file, v)
    line = {0.0: ("y", y1), 180.0: ("y", y0), 90.0: ("x", x1), 270.0: ("x", x0)}
    out = []
    for r in rooms:
        walls = []
        for w in r["ext_walls"]:
            sh = False
            for a in sides:
                if abs(((w["azm"] - a) + 180) % 360 - 180) < 1.0:
                    ax, c = line[min(line, key=lambda k: abs(((k - a) + 180) % 360 - 180))]
                    a0, a1 = (w["x0"], w["x1"]) if ax == "x" else (w["y0"], w["y1"])
                    if abs(a0 - c) <= WALL_SNAP_M and abs(a1 - c) <= WALL_SNAP_M:
                        sh = True
            walls.append(dict(w, shared=sh))
        out.append(dict(r, ext_walls=walls))
    return out


def room_neighbours(house_file):
    """Pairs (i, j) of room indices (house_rooms order) on the same floor that share a wall of at
    least 0.5 m (prj_tools.room_adjacency). Stretching a house does not change who is next to whom."""
    if house_file not in _ADJ:
        house = rc.load_house(os.path.join(HOUSE_DIR, house_file))
        zones, _ = _house_geom(house_file, {})
        idx = {z: i for i, z in enumerate(zones)}
        adj = prj_tools.room_adjacency(house, lambda z: rc.is_room(house["zones"][z]))
        _ADJ[house_file] = sorted((idx[a], idx[b]) for (a, b) in adj if a in idx and b in idx)
    return _ADJ[house_file]


def merge_partitions(rooms, pairs, n_variants, rng):
    """
    Up to n_variants random ways to merge the rooms, the way an Apple RoomPlan scan can show them
    (an open kitchen + dining room as one room, a closet or hall swallowed by its neighbour, one
    room per floor, or one "Scanned space" for the whole house). Rules:
      * only NEIGHBOURS merge: rooms on the same floor that share a wall (pairs);
      * variants 1 .. n-1 are "partial": pick a target count t uniformly between the fewest rooms
        reachable that way (one per connected part of each floor) and n_rooms - 1, then merge a
        random neighbouring pair of groups, again and again, until t groups are left;
      * the last variant is "whole" (one room for the whole house) or, for a house with more
        than one floor, half of the time "per_floor" (all neighbours merged: one room per floor);
      * a version identical to one already made is skipped.
    Returns [(kind, groups)], groups = lists of room indices, each group sorted, groups in order
    of their first room.
    """
    n = len(rooms)

    def find(parent, i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    def groups_of(parent):
        g = {}
        for i in range(n):
            g.setdefault(find(parent, i), []).append(i)
        return sorted(g.values(), key=lambda m: m[0])

    full = list(range(n))
    for i, j in pairs:
        a, b = find(full, i), find(full, j)
        if a != b:
            full[b] = a
    per_floor = groups_of(full)
    n_floors = len(set(round(r["floor_z"], 3) for r in rooms))
    seen = {tuple((i,) for i in range(n))}
    out = []
    for k in range(n_variants):
        if k == n_variants - 1:
            kind = "whole" if (n_floors == 1 or rng.random() < 0.5) else "per_floor"
        else:
            kind = "partial"
        if kind == "whole":
            groups = [list(range(n))]
        elif kind == "per_floor":
            groups = per_floor
        else:
            if len(per_floor) > n - 1:
                continue                                  # nothing can merge
            t = rng.randint(len(per_floor), n - 1)
            parent = list(range(n))
            count = n
            while count > t:
                cand = [(i, j) for (i, j) in pairs if find(parent, i) != find(parent, j)]
                i, j = rng.choice(cand)
                parent[find(parent, j)] = find(parent, i)
                count -= 1
            groups = groups_of(parent)
            if groups == per_floor:
                kind = "whole" if len(groups) == 1 else "per_floor"
        key = tuple(tuple(g) for g in groups)
        if key in seen:
            continue
        seen.add(key)
        out.append((kind, groups))
    return out


def visible_rooms(rooms, groups, walls, shared_walls=None):
    """
    The room list the app would see when the CONTAM rooms are merged into `groups`.
    A merged room is what ScanConverter makes of a merged region: an axis-aligned box.
      rect       = the box around the members' rectangles
      floor_z    = the lowest member's floor;  ceiling_h = highest member top - floor_z
                   (same-floor merges keep their floor and height; a whole-house room of a
                   two-storey house is one tall room from the ground floor to the top ceiling)
      ext_walls  = app_ext_walls(rect, walls): the building's exterior walls along the box edges
      name       = member names joined with "+";  is_bedroom = any member is a bedroom
    A one-room group is the room itself, but its walls are also found with app_ext_walls.
    v5: shared_walls (list of segments, or None = v4) -> r["shared_walls"] = app_ext_walls(rect,
    shared_walls): the shared (party) wall pieces along the box edges; `walls` must then hold only
    the walls NOT marked shared, so a shared wall is never an exterior piece.
    """
    out = []
    for g in groups:
        mem = [rooms[i] for i in g]
        if len(g) == 1:
            r = dict(mem[0])
        else:
            fz = min(m["floor_z"] for m in mem)
            top = max(m["floor_z"] + m["ceiling_h"] for m in mem)
            r = {"zone": None, "name": "+".join(m["name"] for m in mem),
                 "is_bedroom": any(m["is_bedroom"] for m in mem),
                 "rect": (min(m["rect"][0] for m in mem), max(m["rect"][1] for m in mem),
                          min(m["rect"][2] for m in mem), max(m["rect"][3] for m in mem)),
                 "floor_z": fz, "ceiling_h": top - fz}
        r["ext_walls"] = app_ext_walls(r["rect"], walls)
        if shared_walls is not None:
            r["shared_walls"] = app_ext_walls(r["rect"], shared_walls)
        r["members"] = list(g)
        out.append(r)
    return out


def house_rooms(house_file, variant=None, shared_walls=False):
    """The app-style room list for a NIST house (optionally a variant), in CONTAM room order
    (the order of room_names / room_peak_ppm in the sweep). v5: shared_walls=True marks the party
    walls (mark_shared: key "shared" on each exterior wall piece)."""
    v = variant or {}
    zones, geom = _house_geom(house_file, v)
    rooms = []
    for z in zones:
        g = geom[z]
        rooms.append({"zone": z, "name": g["name"], "is_bedroom": g["name"].lower().startswith("bedroom"),
                      "rect": g["rect"], "floor_z": g["floor_z"], "ceiling_h": g["ceiling_h"],
                      "ext_walls": g["ext_walls"],
                      # CONTAM's own room volume (scaled like prj_tools.make_variant does): used to
                      # average the 8-hour mean over the members of a merged room
                      "vol_contam": _ZONE_VOL[house_file][z] * v.get("sx", 1.0) * v.get("sy", 1.0)
                      * v.get("ceil_f", 1.0)})
    if shared_walls:
        rooms = mark_shared(rooms, house_file, v)
    return rooms


def _house_geom(house_file, v):
    """(occupied room zone numbers, geometry of EVERY zone incl. garage/attic) for a variant."""
    if house_file not in _GEOM:          # the sketch is read once per house (slow part)
        house = rc.load_house(os.path.join(HOUSE_DIR, house_file))
        zones = rc.room_zones(house)
        allz = prj_tools.room_geometry(house, lambda z: not house["zones"][z]["flags"] & 8)
        _GEOM[house_file] = (sorted(zones), allz)
        _ZONE_VOL[house_file] = {z: house["zones"][z]["vol"] for z in zones}
    zones, base = _GEOM[house_file]
    if not v:
        return zones, base
    levels = None
    if v.get("scale_heights"):          # v4: taller storeys -> new floor heights
        levels = prj_tools.scaled_levels(rc.load_house(os.path.join(HOUSE_DIR, house_file)), v.get("ceil_f", 1.0))
    return zones, prj_tools.variant_room_geometry(base, v, levels)


def building_outline(house_file, variant=None):
    """Bounding box of the whole building (rooms + garage + attic outline) - what the
    plume formula treats as "the house". The app should include an attached garage."""
    _, geom = _house_geom(house_file, variant or {})
    return (min(g["rect"][0] for g in geom.values()), max(g["rect"][1] for g in geom.values()),
            min(g["rect"][2] for g in geom.values()), max(g["rect"][3] for g in geom.values()))


def variant_of(row):
    """Variant dict from a sweep row (sweep_001 has none -> identity)."""
    v = {}
    for k in ("mirror", "rot90", "sx", "sy", "ceil_f", "scale_heights"):
        if k in row and row[k] is not None and not (isinstance(row[k], float) and math.isnan(row[k])):
            v[k] = row[k]
    if "mirror" in v:
        v["mirror"] = bool(v["mirror"]); v["rot90"] = int(v.get("rot90", 0))
    if not v.get("scale_heights"):
        v.pop("scale_heights", None)        # v1-v3 rows: keep the variant dict as it was
    return v


def variant_tag(v):
    if not v:
        return "orig"
    return "m%d_r%d_sx%.2f_sy%.2f_c%.2f" % (int(v.get("mirror", 0)), int(v.get("rot90", 0)),
                                            v.get("sx", 1.0), v.get("sy", 1.0), v.get("ceil_f", 1.0))


def room_versions(row, rooms, merge_variants):
    """The versions of a case's room list: [(merge_id, kind, groups of room indices)].
    merge_id 0 is the rooms as CONTAM has them; 1.. are merge_partitions() with a random generator
    seeded by the case id, so the same case always gets the same merges."""
    versions = [(0, "none", [[i] for i in range(len(rooms))])]
    if merge_variants:
        rng = random.Random(MERGE_SEED * 1000003 + int(row["case_id"]))
        parts = merge_partitions(rooms, room_neighbours(row["house_name"]), merge_variants, rng)
        versions += [(m + 1, kind, groups) for m, (kind, groups) in enumerate(parts)]
    return versions


def rows_for_case(row, plume_params=None, merge_variants=0, geometry="sketch", shared_walls=False):
    """
    All per-room table rows for one sweep row (a dict).
      geometry        "sketch": each room's exterior walls come from NIST's sketch (v1-v3);
                      "app": they are found the app's way, app_ext_walls (v4; see FEATURE_SPEC)
      merge_variants  v4: besides the rooms as CONTAM has them (merge_id 0), also emit up to this
                      many MERGED versions of the room list (merge_partitions). Needs geometry "app".
    Labels of a merged room: peak = the highest peak of its member rooms (central and cautious
    each), 8-h mean = the volume-weighted mean of the members' means (CONTAM room volumes).
    So the worst room of every case keeps exactly the same peak in every version.
      shared_walls    v5 (needs geometry "app"): party walls (party_sides) are not exterior walls, and
                      the rows get the SHARED_FEATURES columns. False = exactly v4.
    """
    if shared_walls and geometry != "app":
        raise ValueError("shared walls are only defined with geometry='app'")
    if row.get("status") != "ok":
        return []
    if merge_variants and geometry != "app":
        raise ValueError("merged rooms are only defined with geometry='app'")
    v = variant_of(row)
    rooms = house_rooms(row["house_name"], v, shared_walls=shared_walls)
    names = list(row["room_names"])
    assert names == [r["name"] for r in rooms], (row["house_name"], names)
    zone_index = {r["zone"]: i for i, r in enumerate(rooms)}
    # open windows: they are the op_* entries flagged op_is_window, in the same order as win_*
    wins = []
    areas = list(row["win_area_m2"])
    k = 0
    for j, isw in enumerate(row["op_is_window"]):
        if not isw:
            continue
        wins.append({"x": float(row["op_x"][j]), "y": float(row["op_y"][j]), "z": float(row["op_z"][j]),
                     "azm": float(row["op_wall_azm"][j]), "area": float(areas[k]),
                     "room": zone_index[int(row["op_zone"][j])]})
        k += 1
    t_in = row.get("indoor_c")
    if t_in is None or (isinstance(t_in, float) and math.isnan(t_in)):
        t_in = INDOOR_C_V2                     # round-1 sweeps: indoor was always 20 C
    cautious = row.get("room_peak_ppm_cautious") is not None
    q = float(row.get("q_kg_h", 1.0))
    outline = building_outline(row["house_name"], v)
    n_true = len(rooms)

    versions = room_versions(row, rooms, merge_variants)
    if geometry == "app" and shared_walls:
        walls = building_ext_walls(rooms, shared=False)           # outside walls only
        sh_walls = building_ext_walls(rooms, shared=True)         # party walls
    else:
        walls = building_ext_walls(rooms) if geometry == "app" else None
        sh_walls = None

    pk, mn = row["room_peak_ppm"], row["room_mean_ppm"]
    pkc = row["room_peak_ppm_cautious"] if cautious else None
    mnc = row["room_mean_ppm_cautious"] if cautious else None
    out = []
    for merge_id, kind, groups in versions:
        if geometry == "app":
            vis = visible_rooms(rooms, groups, walls, sh_walls)
        else:
            vis = [dict(rooms[g[0]], members=g) for g in groups]
        group_of = {i: gi for gi, g in enumerate(groups) for i in g}
        # open windows move to their merged room. The app puts an opening at its room's floor +
        # sill + half its height, so if the merged room's floor is lower (a whole-house room of a
        # two-storey house) the opening's height is re-based on that floor, as the app would.
        vwins = []
        for w in wins:
            gi = group_of[w["room"]]
            own_floor, new_floor = rooms[w["room"]]["floor_z"], vis[gi]["floor_z"]
            z = w["z"] if new_floor == own_floor else new_floor + (w["z"] - own_floor)
            vwins.append(dict(w, room=gi, z=z))
        feats = case_features(vis, row["gen_x"], row["gen_y"], row["exhaust_dir_deg"], row["wind_speed"],
                              row["wind_dir"], row["temp_c"], row["leak_factor"], vwins, outline,
                              plume_params, indoor_c=float(t_in))
        n_vis = len(vis)
        for r, f in zip(vis, feats):
            mem = r["members"]
            vol = [rooms[i]["vol_contam"] for i in mem]
            d = {"case_id": int(row["case_id"]), "house_name": row["house_name"], "room_name": r["name"],
                 "is_bedroom": bool(r["is_bedroom"]), "distance_m": float(row["distance_m"]), "q_kg_h": q}
            d.update(f)
            d["y_peak_ppm"] = max(float(pk[i]) for i in mem) / q
            d["y_mean_ppm"] = sum(float(mn[i]) * vv for i, vv in zip(mem, vol)) / sum(vol) / q
            if cautious:
                d["y_peak_ppm_cautious"] = max(float(pkc[i]) for i in mem) / q
                d["y_mean_ppm_cautious"] = sum(float(mnc[i]) * vv for i, vv in zip(mem, vol)) / sum(vol) / q
            d["base_house"] = row.get("base_house") or row["house_name"]
            d["variant"] = variant_tag(v)
            d["temp_c"] = float(row["temp_c"])
            d["indoor_c"] = float(t_in)
            if merge_variants:
                d["merge_id"] = merge_id
                d["merge_kind"] = kind
                d["merge_level"] = (n_true - n_vis) / (n_true - 1) if n_true > 1 else 0.0
                d["n_rooms_true"] = n_true
                d["n_rooms_visible"] = n_vis
                d["n_members"] = len(mem)
            out.append(d)
    return out


_NEEDED = ["case_id", "status", "house_name", "base_house", "mirror", "rot90", "sx", "sy", "ceil_f", "scale_heights",
           "room_names", "op_is_window", "op_x", "op_y", "op_z", "op_wall_azm", "op_zone", "win_area_m2",
           "gen_x", "gen_y", "exhaust_dir_deg", "wind_speed", "wind_dir", "temp_c", "indoor_c", "leak_factor",
           "distance_m", "q_kg_h", "room_peak_ppm", "room_mean_ppm",
           "room_peak_ppm_cautious", "room_mean_ppm_cautious"]


def _chunk(args):
    """Rows of a block of sweep rows, as a small DataFrame (keeps the memory low: 1M+ rows as
    Python dicts would take several GB)."""
    import pandas as pd
    recs, merge_variants, geometry, columns = args[:4]
    shared_walls = args[4] if len(args) > 4 else False
    out = []
    for r in recs:
        out.extend(rows_for_case(r, merge_variants=merge_variants, geometry=geometry, shared_walls=shared_walls))
    return pd.DataFrame(out, columns=columns)


def build_table(df, workers=4, merge_variants=0, geometry="sketch", shared_walls=False):
    """Per-room feature table (pandas DataFrame) from a sweep DataFrame.
    v3: build_table(df).  v4: build_table(df, merge_variants=3, geometry="app").
    v5: build_table(df, merge_variants=3, geometry="app", shared_walls=True): + SHARED_FEATURES columns
    right after the 30 features (party walls are not exterior walls)."""
    import pandas as pd
    cols = [c for c in _NEEDED if c in df.columns]
    recs = df[cols].to_dict("records")
    has_cautious = "room_peak_ppm_cautious" in df.columns
    targets = TARGETS + (TARGETS_CAUTIOUS if has_cautious else [])
    columns = (ID_COLS + FEATURES + (SHARED_FEATURES if shared_walls else []) + targets + EXTRA_COLS
               + (MERGE_COLS if merge_variants else []))
    step = 500
    parts = [(recs[i:i + step], merge_variants, geometry, columns, shared_walls) for i in range(0, len(recs), step)]
    if workers > 1 and len(recs) > 2000:
        from multiprocessing import Pool
        with Pool(workers) as pool:
            frames = pool.map(_chunk, parts)
    else:
        frames = [_chunk(p) for p in parts]
    t = pd.concat(frames, ignore_index=True) if frames else pd.DataFrame(columns=columns)
    if has_cautious:
        # upper estimate = max(central, cautious), room by room; inserted right after the targets
        at = t.columns.get_loc("y_mean_ppm_cautious") + 1
        t.insert(at, "y_peak_ppm_upper", t[["y_peak_ppm", "y_peak_ppm_cautious"]].max(axis=1))
        t.insert(at + 1, "y_mean_ppm_upper", t[["y_mean_ppm", "y_mean_ppm_cautious"]].max(axis=1))
    if merge_variants:
        t["merge_kind"] = t["merge_kind"].astype("category")
        for c in ("merge_id", "n_rooms_true", "n_rooms_visible", "n_members"):
            t[c] = t[c].astype("int16")
    return t


def feature_ranges(t):
    """{feature: {min, p01, p99, max}} over a feature table (for out-of-range checks)."""
    out = {}
    for f in FEATURES + [c for c in SHARED_FEATURES if c in t.columns]:
        col = t[f]
        out[f] = {"min": float(col.min()), "p01": float(col.quantile(0.01)),
                  "p99": float(col.quantile(0.99)), "max": float(col.max())}
    return out


# The limits the v4 sweep SAMPLED some inputs over (or that hold by definition). The observed
# min / max in feature_ranges can sit a hair inside them (e.g. wind 9.999 instead of 10), so the
# app's out-of-range check should use these where they are given, and feature_ranges elsewhere.
DESIGN_RANGES_V4 = {
    "f_gen_dist_house_m": [0.9, 20.0],        # sampled distance to the building outline
    "f_gen_dist_room_m": [0.9, None],         # a room wall is never closer than the outline
    "f_gen_crosswind_room_m": [0.0, None],    # an absolute value
    "f_house_n_open_win": [0, 6],             # sampled 0 - 6 open windows / doors
    "f_gen_dist_open_win_m": [None, 50.0],    # capped at 50 (= no open window)
    "f_wind_speed_ms": [0.0, 10.0],           # calm slice 0 - 0.5 (incl. exactly 0), main 0.5 - 10
    "f_temp_diff_c": [0.0, 32.0],             # indoor - outdoor: 0 .. 22 - (-10)
    "f_leak_factor": [0.6, 2.0],              # sampled leak factor
    # cosines: always between -1 and +1 (clamp, never refuse, a value of exactly 1.0)
    "f_gen_downwind_room": [-1.0, 1.0], "f_exhaust_toward_room": [-1.0, 1.0],
    "f_room_faces_gen": [-1.0, 1.0], "f_room_wind_into_wall": [-1.0, 1.0],
}


def v4_meta(t, merge_variants):
    """Extra notes for rooms_v4.json: how the rows split over the merged versions."""
    vis = t.groupby(["case_id", "merge_id"]).n_rooms_visible.first()
    return {
        "geometry": "app: every room's exterior walls found with app_ext_walls (RoomFeatures.extWallPieces)",
        "merge_augmentation": {
            "merge_variants_per_case": merge_variants, "merge_seed": MERGE_SEED,
            "rule": ("merge_id 0 = CONTAM's rooms; 1..n = merges of same-floor neighbours (shared wall >= 0.5 m), "
                     "partial (random target count), per_floor or whole house; merged room = box around the "
                     "members, lowest floor, height to the highest ceiling, app_ext_walls; peak label = max of "
                     "members, 8-h mean = CONTAM-volume-weighted mean; *_upper = max(central, cautious) of the row"),
            "rows_by_merge_kind": {str(k): int(v) for k, v in t.merge_kind.value_counts().items()},
            "room_lists_by_merge_kind": {str(k): int(v) for k, v in
                                         t.groupby(["case_id", "merge_id"]).merge_kind.first().value_counts().items()},
            "room_lists_by_n_rooms_visible": {int(k): int(v) for k, v in vis.value_counts().sort_index().items()},
            "rows_by_n_rooms_visible": {int(k): int(v) for k, v in
                                        t.n_rooms_visible.value_counts().sort_index().items()},
        },
        "merge_columns": MERGE_COLS,
        "design_ranges": DESIGN_RANGES_V4,
        "design_ranges_note": ("Limits the sweep sampled these inputs over (or that hold by definition; None = "
                               "use feature_ranges). Observed min/max in feature_ranges can sit a hair inside them. "
                               "For the app's out-of-range check use design_ranges where given, else feature_ranges."),
    }


def write_table(t, name, meta=None, copy=True):
    """Write rooms_<name>.parquet + rooms_<name>.json, via /tmp, then copy to data/features/."""
    os.makedirs(FEAT_DIR, exist_ok=True)
    tmp = os.path.join("/tmp", "rooms_%s" % name)
    t.to_parquet(tmp + ".parquet", index=False)
    targets = [c for c in TARGETS + TARGETS_CAUTIOUS + TARGETS_UPPER if c in t.columns]
    extra = EXTRA_COLS + [c for c in MERGE_COLS if c in t.columns]
    info = {"features": FEATURES, "id_columns": ID_COLS, "targets": targets, "extra_columns": extra,
            "n_rows": int(len(t)), "n_cases": int(t.case_id.nunique()),
            "units": "targets in ppm (mole fraction) at 1 kg/h CO (scale linearly with kg/h); "
                     "features: see model/FEATURE_SPEC.md",
            "group_column_for_validation": "base_house (hold out all variants of a house together)",
            # training range of every feature: the app should answer "Can't tell" outside it
            # (senior review M4). p01/p99 show where the data thins out.
            "feature_ranges": feature_ranges(t)}
    if "y_peak_ppm_cautious" in t.columns:
        info["targets_note"] = ("y_peak_ppm / y_mean_ppm: central plume (NIST TN 1637 fit). *_cautious: cautious "
                                "plume (NIST TN 1666 fit, TN 1637 as a soft floor), same CONTAM run. The cautious "
                                "label is not higher in every row; *_upper = max(central, cautious) per room. "
                                "All f_plume_* features use the central plume.")
    info.update(meta or {})
    with open(tmp + ".json", "w") as f:
        json.dump(info, f, indent=1)
    if not copy:
        return tmp + ".parquet"
    for ext in (".parquet", ".json"):
        shutil.copy(tmp + ext, os.path.join(FEAT_DIR, "rooms_%s%s" % (name, ext)))
    return os.path.join(FEAT_DIR, "rooms_%s.parquet" % name)


def main():
    import pandas as pd
    ap = argparse.ArgumentParser()
    ap.add_argument("sweep", help="sweep parquet file")
    ap.add_argument("--name", required=True, help="output name: rooms_<name>.parquet")
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--limit", type=int, default=0, help="use only the first N cases (draft tables)")
    ap.add_argument("--v4", action="store_true",
                    help="v4 table: walls found the app's way + room-merge augmentation (--merge-variants)")
    ap.add_argument("--merge-variants", type=int, default=3,
                    help="with --v4: merged versions of every case's room list (besides the unmerged one)")
    ap.add_argument("--v5", action="store_true",
                    help="v4 + shared (party) walls are not exterior walls, + SHARED_FEATURES columns")
    ap.add_argument("--no-copy", action="store_true", help="write to /tmp only")
    a = ap.parse_args()
    if a.v5:
        a.v4 = True
    t0 = time.time()
    df = pd.read_parquet(a.sweep)
    if a.limit:
        df = df.iloc[:a.limit]
    mv = a.merge_variants if a.v4 else 0
    t = build_table(df, a.workers, merge_variants=mv, geometry=("app" if a.v4 else "sketch"), shared_walls=a.v5)
    src_manifest = os.path.splitext(a.sweep)[0] + ".manifest.json"
    meta = {"source_sweep": os.path.basename(a.sweep), "created": time.strftime("%Y-%m-%d %H:%M:%S")}
    if os.path.exists(src_manifest):
        with open(src_manifest) as f:
            meta["source_code_version_sha1"] = json.load(f).get("code_version_sha1")
    from sweep import code_version
    meta["features_code_version_sha1"] = code_version()
    if a.v4:
        meta.update(v4_meta(t, mv))
    if a.v5:
        meta["shared_walls"] = {"rule": "party walls = sketch exterior walls on an outline side with no CONTAM envelope "
                                         "path (features.party_sides); not exterior walls in any feature",
                                "party_sides_by_house": {h: party_sides(h) for h in sorted(t.house_name.unique())},
                                "shared_features": SHARED_FEATURES}
    path = write_table(t, a.name, meta, copy=not a.no_copy)
    print("wrote %s: %d rows from %d cases in %.1f s" % (path, len(t), t.case_id.nunique(), time.time() - t0))


if __name__ == "__main__":
    main()
