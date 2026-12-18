"""
sweep.py - run many generator cases (plume -> CONTAM) for training the app's surrogate.

Each case is drawn by Latin hypercube sampling (every input range is cut into N equal
slices and each slice is used exactly once, so 1,000 cases cover the space evenly):
  house           one of the 6 NIST houses
  distance_m      0.9 - 14 m from the house outline (log-spaced: more cases close in,
                  where CO changes fastest)
  angle_deg       0 - 360, direction of the generator from the house centre
  exhaust         toward / away / side (relative to the house centre)
  wind_speed      0.5 - 10 m/s (log-spaced)
  wind_dir        0 - 360 (direction the wind comes FROM)
  temp_c          outdoor -10 - 35 C (indoor fixed at 20 C)
  leak_factor     0.6 - 1.8 x the house's leakage
  open windows    0, 1 or 2; random rooms, random wall of that room, 0.05 - 0.31 m2

Results are at 1 kg/h CO (CONTAM is linear in the emission rate: scale ppm by kg/h).

--v2 (the big training sweep, Dec 2026) changes this to:
  distance_m      0.9 - 20 m (log)
  wind_speed      85 % of cases 0.5 - 10 m/s (log), 15 % a CALM slice 0.1 - 0.5 m/s
  exhaust         toward / away / side / any random compass direction
  leak_factor     0.6 - 2.0 (the app's year-built range is 0.7 - 1.8)
  open windows    0-3 (35/35/20/10 %), any width 0.4-1.2 m opened 0.1-0.6 m; 20 % of the
                  openings on a ground-floor room are an exterior DOOR (0.9 m wide, 2 m tall,
                  opened 20-100 %)
  house variant   mirror, rotate by 90-degree steps, stretch each plan direction 0.8-1.25x,
                  ceiling height 0.9-1.2x, random leakage per outside wall (see
                  prj_tools.make_variant). 20 % of cases keep the house's real size and
                  leakage (only mirrored/rotated, which changes nothing physically).
                  Column base_house says which NIST house a case came from: validation must
                  hold out all variants of a house together.

--v3 (round 2, Dec 2026: the current training sweep) = the v2 sampling plus:
  indoor_c        indoor temperature of the lived-in rooms, its own input. In a power
                  outage there is no air conditioning, so on a hot day the house sits near
                  the outdoor temperature; on a cold day it is heated or cooling down:
                  outdoor > 20 C: outdoor + U(0, 4); else U(max(outdoor + 3, 10), 22) C
                  (features.indoor_temp_range). Attic/crawlspace follow outdoor.
  NO mirror / rotation variants (they were exact symmetries and added nothing; mirror=False,
                  rot90=0 in every row). Stretch, ceiling height, per-wall leakage and the
                  open windows/doors are kept.
  TWO plume constant sets in ONE CONTAM run (two CO tracers, identical airflows):
                  room_peak_ppm / room_mean_ppm             <- central plume (plume.DEFAULTS)
                  room_peak_ppm_cautious / room_mean_ppm_cautious <- cautious (plume.CAUTIOUS)
  Round-2 physics: plume fixes, DH-B_(1) leakage correction, mole-fraction ppm (see
  ../pipeline/review/ROUND2_CHANGES.md). Re-running --v2 or the v1 sampling today uses the
  round-2 physics too, so it will NOT reproduce sweep_v2.parquet / sweep_001.parquet.

--v4 (round 3, Dec 2026: the app's inputs fell outside the v3 training ranges) = v3 plus:
  stretch         0.55 - 1.25x per plan direction (log; v3: 0.8 - 1.25), so houses go down to
                  small-cottage / apartment size (about 70 m3 and 20 m of outside wall).
  scale_buffers   the leaks between a room and the attic / crawlspace / garage now shrink and
                  grow with the house too (prj_tools.make_variant); before, only the outside
                  walls did, which made shrunken houses far too leaky through the ceiling.
  scale_heights   the ceiling factor ceil_f (0.9 - 1.2) now also makes each storey taller in
                  CONTAM (level heights, wall-leak heights), so an upstairs floor sits 2.19 -
                  2.93 m up (v3: always 2.44 m; the app uses 2.7 m per storey).
  wind_speed      calm slice (15 %) is now 0 - 0.5 m/s (lin), and 1 in 5 calm cases is EXACTLY
                  0 m/s (the app's weather can say 0). Main slice unchanged (0.5 - 10, log).
  open windows    0 - 6 open windows/doors (v3: 0 - 3), at distinct (room, wall) spots on any
                  floor, so one room can have two (on different walls).
                  P(0..6) = 30/28/16/10/7/5/4 %.
  Everything else (distance, temperatures, leak factor, exhaust, plume constants, labels) as v3.
  The per-room table (features.py --v4 rules) also gets the room-MERGE augmentation: see
  features.py and ../model/FEATURE_SPEC.md "Changes in v4".

--open-sides-only (round 5, Dec 2026; for attached houses / townhouses): a generator cannot stand inside
  the neighbour's unit. For a house with shared (party) walls (features.party_sides: outline sides with
  no CONTAM flow path; NIST's AH-* units are interior townhouse units with party walls on two sides) the
  generator is placed only in FRONT of or BEHIND the unit: the angle column picks the open side and a
  position along it (uniform over the unit's width, between the party-wall planes), and distance_m is
  the distance straight out from that side of the building outline (features.building_outline, the
  variant's frame). Everything else is the v4 sampling, case for case (same seed -> same other inputs).
  Houses without party walls are placed exactly as before (angle from the centre).
  /tmp/venv/bin/python sweep.py --v4 --open-sides-only --n 60000 --seed 2329 --out sweep_ah_v5 --no-copy

Run:
  /tmp/venv/bin/python sweep.py --v4 --n 50000 --seed 4 --out sweep_v4 --features v4
  /tmp/venv/bin/python sweep.py --v3 --n 50000 --seed 3 --out sweep_v3 --features v3
  /tmp/venv/bin/python sweep.py --n 1000 --seed 1 --out sweep_001          (v1 sampling)
  /tmp/venv/bin/python sweep.py --n 1000 --seed 1 --out sweep_robust_x2 --plume-scale 2
Output: ../data/sweep/<out>.parquet (+ <out>.manifest.json). Written to /tmp first.
"""
import argparse
import glob
import hashlib
import json
import math
import os
import platform
import random
import shutil
import sys
import time
import traceback
from multiprocessing import Pool

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import plume
import prj_tools
import run_contam as rc

HOUSE_DIR = os.path.abspath(os.path.join(HERE, "..", "data", "houses"))
OUT_DIR = os.path.abspath(os.path.join(HERE, "..", "data", "sweep"))
HOUSES = sorted(os.path.basename(p) for p in glob.glob(os.path.join(HOUSE_DIR, "*.prj")))
EXHAUST = ["toward", "away", "side"]
RANGES = {
    "distance_m": [0.9, 14.0, "log"],
    "angle_deg": [0.0, 360.0, "lin"],
    "wind_speed": [0.5, 10.0, "log"],
    "wind_dir": [0.0, 360.0, "lin"],
    "temp_c": [-10.0, 35.0, "lin"],
    "leak_factor": [0.6, 1.8, "lin"],
    "window_area_m2": [0.05, 0.31, "lin"],
}
INDOOR_C = 20.0          # indoor temperature of the v1/v2 samplings (v3 samples it)


# ------------------------------------------------------------------ sampling
def lhs(n, dims, rng):
    """n x dims Latin hypercube in [0, 1)."""
    cols = []
    for _ in range(dims):
        perm = list(range(n))
        rng.shuffle(perm)
        cols.append([(perm[i] + rng.random()) / n for i in range(n)])
    return [[cols[d][i] for d in range(dims)] for i in range(n)]


def _scale(u, lo, hi, kind):
    if kind == "log":
        return math.exp(math.log(lo) + u * (math.log(hi) - math.log(lo)))
    return lo + u * (hi - lo)


def make_cases(n, seed):
    rng = random.Random(seed)
    keys = ["house", "distance_m", "angle_deg", "exhaust", "wind_speed", "wind_dir",
            "temp_c", "leak_factor", "n_windows"]
    U = lhs(n, len(keys), rng)
    cases = []
    for i, u in enumerate(U):
        c = {"case_id": i}
        c["house_name"] = HOUSES[min(int(u[0] * len(HOUSES)), len(HOUSES) - 1)]
        c["house"] = os.path.join(HOUSE_DIR, c["house_name"])
        for j, k in enumerate(keys[1:], start=1):
            if k == "exhaust":
                c[k] = EXHAUST[min(int(u[j] * 3), 2)]
            elif k == "n_windows":
                c[k] = min(int(u[j] * 3), 2)
            else:
                lo, hi, kind = RANGES[k]
                c[k] = _scale(u[j], lo, hi, kind)
        # windows: random rooms (each at most once) and a random wall of that room
        house = rc.load_house(c["house"])
        rooms = [z for z in rc.room_zones(house) if prj_tools.window_candidates(house, z)]
        picks = rng.sample(rooms, min(c["n_windows"], len(rooms)))
        wins = []
        for z in picks:
            spot = rng.choice(sorted(prj_tools.window_candidates(house, z), key=lambda e: e["path"]))
            lo, hi, _ = RANGES["window_area_m2"]
            wins.append({"path": spot["path"], "area": round(lo + rng.random() * (hi - lo), 4)})
        c["open_windows"] = wins
        c["n_windows"] = len(wins)
        cases.append(c)
    return cases


# ------------------------------------------------------------------ v2 cases (augmented)
RANGES_V2 = {
    "distance_m": [0.9, 20.0, "log"],
    "angle_deg": [0.0, 360.0, "lin"],
    "wind_speed": [0.5, 10.0, "log"],
    "wind_speed_calm": [0.1, 0.5, "log"],
    "calm_fraction": 0.15,
    "wind_dir": [0.0, 360.0, "lin"],
    "temp_c": [-10.0, 35.0, "lin"],
    "leak_factor": [0.6, 2.0, "lin"],
    "n_open_probs": [0.35, 0.35, 0.20, 0.10],        # P(0, 1, 2, 3 open windows/doors)
    "window_width_m": [0.4, 1.2, "lin"],
    "window_open_height_m": [0.1, 0.6, "lin"],
    "door_fraction": 0.20, "door_width_m": 0.9, "door_height_m": 2.0, "door_open": [0.2, 1.0, "lin"],
    "door_centre_m": 1.0,
    "stretch": [0.8, 1.25, "log"], "ceil_f": [0.9, 1.2, "lin"], "wall_sigma": 0.35,
    "orig_fraction": 0.20,
}
EXHAUST_V2 = ["toward", "away", "side", "random"]


def make_cases_v2(n, seed):
    """Latin hypercube over all inputs + house variants (see module docstring)."""
    rng = random.Random(seed)
    R = RANGES_V2
    keys = ["house", "distance_m", "angle_deg", "exhaust", "wind", "wind_dir", "temp_c",
            "leak_factor", "n_windows", "mirror", "rot90", "sx", "sy", "ceil_f", "orig"]
    U = lhs(n, len(keys), rng)
    cases = []
    for i, u in enumerate(U):
        u = dict(zip(keys, u))
        c = {"case_id": i}
        c["house_name"] = HOUSES[min(int(u["house"] * len(HOUSES)), len(HOUSES) - 1)]
        c["base_house"] = c["house_name"]
        c["house"] = os.path.join(HOUSE_DIR, c["house_name"])
        for k in ("distance_m", "angle_deg", "wind_dir", "temp_c", "leak_factor"):
            c[k] = _scale(u[k], *R[k])
        # wind: the bottom 15 % of the hypercube slice is the calm slice
        if u["wind"] < R["calm_fraction"]:
            c["wind_speed"] = _scale(u["wind"] / R["calm_fraction"], *R["wind_speed_calm"])
            c["wind_slice"] = "calm"
        else:
            c["wind_speed"] = _scale((u["wind"] - R["calm_fraction"]) / (1 - R["calm_fraction"]), *R["wind_speed"])
            c["wind_slice"] = "main"
        ex = EXHAUST_V2[min(int(u["exhaust"] * 4), 3)]
        c["exhaust_mode"] = ex
        c["exhaust"] = rng.uniform(0.0, 360.0) if ex == "random" else ex
        # house variant
        c["mirror"] = u["mirror"] < 0.5
        c["rot90"] = min(int(u["rot90"] * 4), 3)
        if u["orig"] < R["orig_fraction"]:
            c["sx"] = c["sy"] = c["ceil_f"] = 1.0
            c["wall_sigma"] = 0.0
        else:
            c["sx"] = _scale(u["sx"], *R["stretch"])
            c["sy"] = _scale(u["sy"], *R["stretch"])
            c["ceil_f"] = _scale(u["ceil_f"], *R["ceil_f"])
            c["wall_sigma"] = R["wall_sigma"]
        c["variant_seed"] = seed * 1000003 + i
        # open windows / doors: how many, in which rooms, on which wall, how wide
        cum, nw = 0.0, 0
        for k, pk in enumerate(R["n_open_probs"]):
            cum += pk
            if u["n_windows"] < cum:
                nw = k
                break
        house = rc.load_house(c["house"])
        rooms = [z for z in rc.room_zones(house) if prj_tools.window_candidates(house, z)]
        picks = rng.sample(rooms, min(nw, len(rooms)))
        wins = []
        for z in picks:
            spot = rng.choice(sorted(prj_tools.window_candidates(house, z), key=lambda e: e["path"]))
            floor = house["levels"][house["zones"][z]["level"]]["ref_ht"]
            if -0.1 <= floor <= 1.0 and rng.random() < R["door_fraction"]:
                width = R["door_width_m"] * _scale(rng.random(), *R["door_open"])
                wins.append({"path": spot["path"], "kind": "door", "width": round(width, 3),
                             "area": round(width * R["door_height_m"], 4), "centre_m": R["door_centre_m"]})
            else:
                width = _scale(rng.random(), *R["window_width_m"])
                height = _scale(rng.random(), *R["window_open_height_m"])
                wins.append({"path": spot["path"], "kind": "window", "width": round(width, 3),
                             "area": round(width * height, 4), "centre_m": prj_tools.WINDOW_CENTRE_M})
        c["open_windows"] = wins
        c["n_windows"] = len(wins)
        cases.append(c)
    return cases


def make_cases_v3(n, seed):
    """v2 sampling + indoor temperature, without the mirror/rotation symmetries.
    Every input gets its own Latin-hypercube column (see make_cases_v2 for the others)."""
    import features
    rng = random.Random(seed)
    R = RANGES_V2
    keys = ["house", "distance_m", "angle_deg", "exhaust", "wind", "wind_dir", "temp_c", "indoor",
            "leak_factor", "n_windows", "sx", "sy", "ceil_f", "orig"]
    U = lhs(n, len(keys), rng)
    cases = []
    for i, u in enumerate(U):
        u = dict(zip(keys, u))
        c = {"case_id": i}
        c["house_name"] = HOUSES[min(int(u["house"] * len(HOUSES)), len(HOUSES) - 1)]
        c["base_house"] = c["house_name"]
        c["house"] = os.path.join(HOUSE_DIR, c["house_name"])
        for k in ("distance_m", "angle_deg", "wind_dir", "temp_c", "leak_factor"):
            c[k] = _scale(u[k], *R[k])
        # indoor temperature: its own hypercube column, spread over the plausible range for
        # this outdoor temperature (so every outdoor temperature gets the whole range)
        lo, hi = features.indoor_temp_range(c["temp_c"])
        c["indoor_c"] = lo + u["indoor"] * (hi - lo)
        if u["wind"] < R["calm_fraction"]:
            c["wind_speed"] = _scale(u["wind"] / R["calm_fraction"], *R["wind_speed_calm"])
            c["wind_slice"] = "calm"
        else:
            c["wind_speed"] = _scale((u["wind"] - R["calm_fraction"]) / (1 - R["calm_fraction"]), *R["wind_speed"])
            c["wind_slice"] = "main"
        ex = EXHAUST_V2[min(int(u["exhaust"] * 4), 3)]
        c["exhaust_mode"] = ex
        c["exhaust"] = rng.uniform(0.0, 360.0) if ex == "random" else ex
        c["mirror"], c["rot90"] = False, 0           # symmetries dropped in v3
        if u["orig"] < R["orig_fraction"]:
            c["sx"] = c["sy"] = c["ceil_f"] = 1.0
            c["wall_sigma"] = 0.0
        else:
            c["sx"] = _scale(u["sx"], *R["stretch"])
            c["sy"] = _scale(u["sy"], *R["stretch"])
            c["ceil_f"] = _scale(u["ceil_f"], *R["ceil_f"])
            c["wall_sigma"] = R["wall_sigma"]
        c["variant_seed"] = seed * 1000003 + i
        cum, nw = 0.0, 0
        for k, pk in enumerate(R["n_open_probs"]):
            cum += pk
            if u["n_windows"] < cum:
                nw = k
                break
        house = rc.load_house(c["house"])
        rooms = [z for z in rc.room_zones(house) if prj_tools.window_candidates(house, z)]
        picks = rng.sample(rooms, min(nw, len(rooms)))
        wins = []
        for z in picks:
            spot = rng.choice(sorted(prj_tools.window_candidates(house, z), key=lambda e: e["path"]))
            floor = house["levels"][house["zones"][z]["level"]]["ref_ht"]
            if -0.1 <= floor <= 1.0 and rng.random() < R["door_fraction"]:
                width = R["door_width_m"] * _scale(rng.random(), *R["door_open"])
                wins.append({"path": spot["path"], "kind": "door", "width": round(width, 3),
                             "area": round(width * R["door_height_m"], 4), "centre_m": R["door_centre_m"]})
            else:
                width = _scale(rng.random(), *R["window_width_m"])
                height = _scale(rng.random(), *R["window_open_height_m"])
                wins.append({"path": spot["path"], "kind": "window", "width": round(width, 3),
                             "area": round(width * height, 4), "centre_m": prj_tools.WINDOW_CENTRE_M})
        c["open_windows"] = wins
        c["n_windows"] = len(wins)
        cases.append(c)
    return cases


# ------------------------------------------------------------------ v4 cases (round 3)
RANGES_V4 = dict(RANGES_V2)
RANGES_V4.update({
    "stretch": [0.55, 1.25, "log"],                  # v3: 0.8 - 1.25
    "wind_speed_calm": [0.0, 0.5, "lin"],            # v3: 0.1 - 0.5 (log)
    "calm_exact_zero_fraction": 0.20,                # of the calm slice: exactly 0 m/s
    "n_open_probs": [0.30, 0.28, 0.16, 0.10, 0.07, 0.05, 0.04],   # P(0 .. 6 open windows/doors)
    "scale_buffers": True,
    "scale_heights": True,                           # ceil_f also makes the storeys taller in CONTAM
})


def _pick_openings_v4(house, nw, rng, R):
    """nw open windows/doors at DISTINCT (room, wall) spots of the lived-in rooms, on any floor.
    A room can get two openings if they are on different walls. Doors only on a ground-floor
    room (floor -0.1 .. 1.0 m), 20 % of those openings; the rest are windows (as in v2/v3)."""
    spots = []
    for z in sorted(rc.room_zones(house)):
        for e in sorted(prj_tools.window_candidates(house, z), key=lambda e: e["path"]):
            spots.append((z, e))
    picks = rng.sample(spots, min(nw, len(spots)))
    wins = []
    for z, spot in picks:
        floor = house["levels"][house["zones"][z]["level"]]["ref_ht"]
        if -0.1 <= floor <= 1.0 and rng.random() < R["door_fraction"]:
            width = R["door_width_m"] * _scale(rng.random(), *R["door_open"])
            wins.append({"path": spot["path"], "kind": "door", "width": round(width, 3),
                         "area": round(width * R["door_height_m"], 4), "centre_m": R["door_centre_m"]})
        else:
            width = _scale(rng.random(), *R["window_width_m"])
            height = _scale(rng.random(), *R["window_open_height_m"])
            wins.append({"path": spot["path"], "kind": "window", "width": round(width, 3),
                         "area": round(width * height, 4), "centre_m": prj_tools.WINDOW_CENTRE_M})
    return wins


def open_side_gen_xy(house_name, variant, u_angle, distance_m):
    """--open-sides-only: generator position in front of / behind a unit with party walls.
    u_angle in [0, 1) picks the open side (sides not in features.party_sides, in N, E, S, W order)
    and the position along it (uniform over the outline's width); the generator stands distance_m
    straight out from that side of the building outline (variant frame). Returns (x, y, side azm,
    along fraction) or None for a house without party walls."""
    import features
    party = features.party_sides(house_name)
    if not party:
        return None
    open_azm = [a for a in (0.0, 90.0, 180.0, 270.0) if a not in party]
    k = min(int(u_angle * len(open_azm)), len(open_azm) - 1)
    t = u_angle * len(open_azm) - k
    x0, x1, y0, y1 = features.building_outline(house_name, variant)
    a = open_azm[k]
    if a == 0.0:
        return x0 + t * (x1 - x0), y1 + distance_m, a, t
    if a == 180.0:
        return x0 + t * (x1 - x0), y0 - distance_m, a, t
    if a == 90.0:
        return x1 + distance_m, y0 + t * (y1 - y0), a, t
    return x0 - distance_m, y0 + t * (y1 - y0), a, t


def make_cases_v4(n, seed, open_sides_only=False):
    """v3 sampling with smaller houses, wind down to exactly 0 and 0 - 6 open windows/doors
    (see the module docstring). Every input has its own Latin-hypercube column.
    open_sides_only (round 5): generators of houses with party walls only in front / behind
    (open_side_gen_xy); every other input is drawn exactly as without it."""
    import features
    rng = random.Random(seed)
    R = RANGES_V4
    keys = ["house", "distance_m", "angle_deg", "exhaust", "wind", "wind_dir", "temp_c", "indoor",
            "leak_factor", "n_windows", "sx", "sy", "ceil_f", "orig"]
    U = lhs(n, len(keys), rng)
    cases = []
    for i, u in enumerate(U):
        u = dict(zip(keys, u))
        c = {"case_id": i}
        c["house_name"] = HOUSES[min(int(u["house"] * len(HOUSES)), len(HOUSES) - 1)]
        c["base_house"] = c["house_name"]
        c["house"] = os.path.join(HOUSE_DIR, c["house_name"])
        for k in ("distance_m", "angle_deg", "wind_dir", "temp_c", "leak_factor"):
            c[k] = _scale(u[k], *R[k])
        lo, hi = features.indoor_temp_range(c["temp_c"])
        c["indoor_c"] = lo + u["indoor"] * (hi - lo)
        # wind: the bottom 15 % of the hypercube column is the calm slice 0 - 0.5 m/s; the
        # bottom fifth of that slice is exactly 0 m/s (no wind at all)
        if u["wind"] < R["calm_fraction"]:
            uc = u["wind"] / R["calm_fraction"]               # 0..1 inside the calm slice
            z0 = R["calm_exact_zero_fraction"]
            c["wind_speed"] = 0.0 if uc < z0 else _scale((uc - z0) / (1 - z0), *R["wind_speed_calm"])
            c["wind_slice"] = "calm"
        else:
            c["wind_speed"] = _scale((u["wind"] - R["calm_fraction"]) / (1 - R["calm_fraction"]), *R["wind_speed"])
            c["wind_slice"] = "main"
        ex = EXHAUST_V2[min(int(u["exhaust"] * 4), 3)]
        c["exhaust_mode"] = ex
        c["exhaust"] = rng.uniform(0.0, 360.0) if ex == "random" else ex
        c["mirror"], c["rot90"] = False, 0
        if u["orig"] < R["orig_fraction"]:
            c["sx"] = c["sy"] = c["ceil_f"] = 1.0
            c["wall_sigma"] = 0.0
        else:
            c["sx"] = _scale(u["sx"], *R["stretch"])
            c["sy"] = _scale(u["sy"], *R["stretch"])
            c["ceil_f"] = _scale(u["ceil_f"], *R["ceil_f"])
            c["wall_sigma"] = R["wall_sigma"]
        c["scale_buffers"] = R["scale_buffers"]
        c["scale_heights"] = R["scale_heights"]
        c["variant_seed"] = seed * 1000003 + i
        cum, nw = 0.0, len(R["n_open_probs"]) - 1
        for k, pk in enumerate(R["n_open_probs"]):
            cum += pk
            if u["n_windows"] < cum:
                nw = k
                break
        house = rc.load_house(c["house"])
        c["open_windows"] = _pick_openings_v4(house, nw, rng, R)
        c["n_windows"] = len(c["open_windows"])
        if open_sides_only:
            v = {"mirror": False, "rot90": 0, "sx": c["sx"], "sy": c["sy"], "ceil_f": c["ceil_f"],
                 "scale_heights": c["scale_heights"]}
            g = open_side_gen_xy(c["house_name"], v, u["angle_deg"], c["distance_m"])
            if g is not None:
                c["gen_xy"] = (g[0], g[1])
                c["gen_side_azm"], c["gen_along"] = g[2], g[3]
                c["placement"] = "open_sides_only"
            else:
                c["placement"] = "angle_from_centre"
        cases.append(c)
    return cases


_VARIANT_KEYS = ("mirror", "rot90", "sx", "sy", "ceil_f", "wall_sigma")


def _use_variant(case):
    """Build this case's house variant and register it in run_contam's house cache under a
    unique name, so run_contam.run_case runs on it. Returns (case copy, cache key)."""
    if "mirror" not in case:
        return case, None
    base = rc.load_house(case["house"])
    v = {k: case[k] for k in _VARIANT_KEYS}
    v["seed"] = case["variant_seed"]
    for k in ("scale_buffers", "scale_heights"):  # v4: attic/crawl/garage leaks, storey heights
        if case.get(k):
            v[k] = True
    key = "%s#variant%d" % (case["house"], case["case_id"])
    rc._HOUSE_CACHE[key] = prj_tools.make_variant(base, v)
    return dict(case, house=key), key


# ------------------------------------------------------------------ one run
def _quiet():
    """ContamX prints callback noise; silence this worker's stdout/stderr."""
    devnull = os.open(os.devnull, os.O_WRONLY)
    os.dup2(devnull, 1)
    os.dup2(devnull, 2)


def opening_features(env, gen, wind_dir, conc, conc_cautious=None):
    """Per-opening geometry a surrogate needs (lists, one entry per opening)."""
    to = math.radians((wind_dir + 180.0) % 360.0)
    wx, wy = math.sin(to), math.cos(to)
    f = {k: [] for k in ("op_path", "op_zone", "op_is_window", "op_x", "op_y", "op_z", "op_wall_azm",
                         "op_dist_m", "op_bearing_deg", "op_downwindness", "op_wind_into_wall",
                         "op_wall_faces_gen", "op_outdoor_co_mgm3")}
    for e, c in zip(env, conc):
        dx, dy = e["x"] - gen["x"], e["y"] - gen["y"]
        d = math.hypot(dx, dy)
        nx, ny = math.sin(math.radians(e["wazm"])), math.cos(math.radians(e["wazm"]))
        f["op_path"].append(int(e["path"]))
        f["op_zone"].append(int(e["zone"]))
        f["op_is_window"].append(bool(e.get("is_window", False)))
        f["op_x"].append(round(e["x"], 3)); f["op_y"].append(round(e["y"], 3)); f["op_z"].append(round(e["z"], 3))
        f["op_wall_azm"].append(float(e["wazm"]))
        f["op_dist_m"].append(round(d, 3))
        f["op_bearing_deg"].append(round(math.degrees(math.atan2(dx, dy)) % 360, 2))
        # +1: opening is straight downwind of the generator, -1: straight upwind
        f["op_downwindness"].append(round((dx * wx + dy * wy) / d, 4) if d > 1e-6 else 0.0)
        f["op_wind_into_wall"].append(round(-(nx * wx + ny * wy), 4))
        f["op_wall_faces_gen"].append(round(-(nx * dx + ny * dy) / d, 4) if d > 1e-6 else 0.0)
        f["op_outdoor_co_mgm3"].append(float(c))
    if conc_cautious is not None:
        f["op_outdoor_co_mgm3_cautious"] = [float(c) for c in conc_cautious]
    return f


def run_one(args):
    """One sweep case. args = (case, plume_params) or (case, plume_params, extra_plumes);
    extra_plumes = {"cautious": constants} adds the cautious labels (v3)."""
    case, plume_params = args[0], args[1]
    extra = args[2] if len(args) > 2 else None
    t0 = time.time()
    row = {k: v for k, v in case.items() if k not in ("house", "open_windows")}
    if not isinstance(row.get("exhaust"), str):
        row["exhaust"] = "%.2f" % row["exhaust"]          # a random compass direction
    key = None
    try:
        case, key = _use_variant(case)
        r = rc.run_case(case, plume_params=plume_params, extra_plumes=extra)
        house = rc.load_house(case["house"])
        names = r["room_names"]
        peaks = [r["rooms"][n]["peak"] for n in names]
        means = [r["rooms"][n]["mean"] for n in names]
        bed = [n.lower().startswith("bedroom") for n in names]
        env = house["envelope"] + r["windows"]
        conc = [r["outdoor_at_openings_mgm3"][e["path"]] for e in env]
        _, width, rlw = plume.house_dims(env, prj_tools.footprint(house), case["wind_dir"])
        row.update({
            "status": "ok", "error": "",
            "gen_x": r["gen"]["x"], "gen_y": r["gen"]["y"], "exhaust_dir_deg": r["gen"]["exhaust_dir"],
            "indoor_c": case.get("indoor_c", INDOOR_C), "q_kg_h": 1.0,
            "room_names": names, "room_is_bedroom": bed,
            "room_peak_ppm": peaks, "room_mean_ppm": means,
            "max_room_peak_ppm": max(peaks), "max_room_mean_ppm": max(means),
            "max_bedroom_peak_ppm": max([p for p, b in zip(peaks, bed) if b], default=float("nan")),
            "max_bedroom_mean_ppm": max([m for m, b in zip(means, bed) if b], default=float("nan")),
            "worst_room": names[peaks.index(max(peaks))],
            "nearest_opening_m": r["nearest_opening_m"],
            "house_ach": r["ach"], "rlw_m": rlw, "house_width_across_wind_m": width,
            "win_room": [house["zones"][w["zone"]]["name"] for w in r["windows"]],
            "win_wall_azm": [float(w["wazm"]) for w in r["windows"]],
            "win_area_m2": [w["area"] for w in r["windows"]],
            "win_in_m3h": [w["in_m3h"] for w in r["windows"]],
            "win_out_m3h": [w["out_m3h"] for w in r["windows"]],
        })
        if "mirror" in case:     # v2: what kind of opening, how wide, wall leak multipliers
            row["win_kind"] = [w.get("kind", "window") for w in case["open_windows"]]
            row["win_width_m"] = [float(w.get("width", prj_tools.WINDOW_WIDTH_M)) for w in case["open_windows"]]
            row["wall_leak_mult_json"] = json.dumps(house.get("wall_leak_mult", {}))
        conc_c = None
        if extra and "cautious" in extra:       # v3: second set of labels, same airflows
            rcau = r["extra"]["cautious"]
            pk_c = [rcau["rooms"][n]["peak"] for n in names]
            mn_c = [rcau["rooms"][n]["mean"] for n in names]
            conc_c = [rcau["outdoor_at_openings_mgm3"][e["path"]] for e in env]
            row.update({"room_peak_ppm_cautious": pk_c, "room_mean_ppm_cautious": mn_c,
                        "max_room_peak_ppm_cautious": max(pk_c), "max_room_mean_ppm_cautious": max(mn_c)})
        # highest outdoor CO at any opening, in ppm at the outdoor temperature (indoor can't beat it)
        row["max_outdoor_ppm"] = rc.max_outdoor_ppm(r)
        row.update(opening_features(env, r["gen"], case["wind_dir"], conc, conc_c))
    except Exception as exc:  # keep going; failures are recorded and counted
        row.update({"status": "failed", "error": "%s: %s" % (type(exc).__name__, exc),
                    "traceback": traceback.format_exc()[-2000:]})
    finally:
        if key:
            rc._HOUSE_CACHE.pop(key, None)    # variants are used once: free the memory
    row["run_s"] = time.time() - t0
    return row


def code_version():
    h = hashlib.sha1()
    for f in sorted(glob.glob(os.path.join(HERE, "*.py"))):
        with open(f, "rb") as fh:
            h.update(os.path.basename(f).encode() + fh.read())
    return h.hexdigest()[:12]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--n", type=int, default=1000)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--out", default="sweep_001")
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--plume-scale", type=float, default=1.0,
                    help="multiply the fitted plume constants (plume.FITTED) by this")
    ap.add_argument("--v2", action="store_true",
                    help="augmented v2 sampling (wider ranges, house variants, doors); see docstring")
    ap.add_argument("--v3", action="store_true",
                    help="v2 + indoor temperature, no mirror/rotation, central AND cautious labels")
    ap.add_argument("--v4", action="store_true",
                    help="v3 + smaller houses (stretch 0.55-1.25), wind from exactly 0, 0-6 open "
                         "windows/doors; the table gets the room-merge augmentation (features.py)")
    ap.add_argument("--merge-variants", type=int, default=3,
                    help="v4 table: merged-room versions of every case (besides the unmerged one)")
    ap.add_argument("--open-sides-only", action="store_true",
                    help="round 5: houses with party walls get generators only in front / behind (see docstring)")
    ap.add_argument("--features", default="",
                    help="also build the per-room table ../data/features/rooms_<this>.parquet")
    ap.add_argument("--no-copy", action="store_true", help="write to /tmp only (test runs)")
    a = ap.parse_args()

    import pandas as pd
    import pyarrow as pa
    import pyarrow.parquet as pq
    t0 = time.time()
    if a.v4:
        cases = make_cases_v4(a.n, a.seed, open_sides_only=a.open_sides_only)
    elif a.v3:
        cases = make_cases_v3(a.n, a.seed)
    else:
        cases = make_cases_v2(a.n, a.seed) if a.v2 else make_cases(a.n, a.seed)
    params = None
    if a.plume_scale != 1.0:
        params = {k: plume.DEFAULTS[k] * a.plume_scale for k in plume.FITTED}
    labels2 = a.v3 or a.v4                  # central AND cautious labels (v3, v4)
    extra = {"cautious": plume.CAUTIOUS} if labels2 else None
    # results are collected in blocks of 5,000 and packed into compact Arrow tables
    # (50,000 rows of Python lists would use several GB of memory)
    tables, rows = [], []

    def pack():
        if rows:
            rows.sort(key=lambda r: r["case_id"])
            tables.append(pa.Table.from_pandas(pd.DataFrame(rows), preserve_index=False))
            rows.clear()

    with Pool(a.workers, initializer=_quiet) as pool:
        for i, row in enumerate(pool.imap(run_one, [(c, params, extra) for c in cases], chunksize=8)):
            rows.append(row)
            if (i + 1) % 5000 == 0:
                pack()
            if (i + 1) % (1000 if a.n >= 10000 else 100) == 0:
                print("%d/%d  %.0f s" % (i + 1, len(cases), time.time() - t0), flush=True)
    pack()
    wall = time.time() - t0
    table = pa.concat_tables(tables, promote_options="default")
    table = table.append_column("plume_scale", pa.array([a.plume_scale] * table.num_rows))

    tmp = os.path.join("/tmp", a.out)
    ext = ".parquet"
    pq.write_table(table, tmp + ext)
    stat_cols = ["status", "run_s", "max_room_peak_ppm"]
    df = table.select(stat_cols).to_pandas()
    del table, tables

    ok = df[df.status == "ok"]
    manifest = {
        "file": a.out + ext, "n_cases": len(df), "n_ok": int(len(ok)),
        "n_failed": int((df.status != "ok").sum()),
        "seed": a.seed, "sampling": "Latin hypercube (stdlib random), log-spaced where noted",
        "houses": HOUSES,
        "exhaust_options": EXHAUST_V2 if (a.v2 or labels2) else EXHAUST,
        "n_windows_options": (list(range(7)) if a.v4 else [0, 1, 2, 3] if (a.v2 or a.v3) else [0, 1, 2]),
        "ranges": RANGES_V4 if a.v4 else RANGES_V2 if (a.v2 or a.v3) else RANGES,
        "indoor_temp_c": ("sampled: T_out > 20 C: T_out + U(0, 4); else U(max(T_out + 3, 10), 22) C (features.indoor_temp_range); "
                          "attic/crawlspace = outdoor, garage = mean of indoor and outdoor") if labels2 else INDOOR_C,
        "emission_kg_h": 1.0,
        "hours": 8, "time_step_min": 5,
        "units": {"room_*_ppm": "ppm = mole fraction x 1e6 (kg/kg x 28.965/28.010 x 1e6; round 2)",
                  "op_outdoor_co_mgm3": "mg/m3 (converted to kg/kg with the air density at the outdoor temperature)",
                  "max_outdoor_ppm": "highest outdoor CO at any opening, ppm"},
        "plume_scale": a.plume_scale,
        "plume_params": dict(plume.DEFAULTS, **(params or {})),
        "plume_params_cautious": plume.CAUTIOUS if labels2 else None,
        "label_sets": ({"central": "room_peak_ppm, room_mean_ppm (plume.DEFAULTS, fitted to NIST TN 1637)",
                        "cautious": "room_peak_ppm_cautious, room_mean_ppm_cautious (plume.CAUTIOUS, fitted to "
                                    "NIST TN 1666 with TN 1637 as a floor); same CONTAM run, second CO tracer"}
                       if labels2 else None),
        "house_leak_corrections": prj_tools.LEAK_CORRECTIONS,
        "code_version_sha1": code_version(),
        "contamx": "contamxpy 0.0.9 / ContamX 3.4.1",
        "python": platform.python_version(), "workers": a.workers,
        "wall_time_s": round(wall, 1),
        "mean_run_s_per_case_per_worker": round(float(df.run_s.mean()), 4),
        "created": time.strftime("%Y-%m-%d %H:%M:%S"),
        "columns_note": ("One row per case. room_* lists are aligned with room_names. "
                         "op_* lists have one entry per outside opening (leaks, vents, doors "
                         "and the added open windows); op_downwindness = cos(angle between the "
                         "wind's travel direction and generator->opening), +1 straight downwind. "
                         "op_wind_into_wall = +1 wind blows straight at that wall. "
                         "op_wall_faces_gen = +1 wall faces the generator."),
    }
    if a.v4:
        manifest["augmentation_note"] = (
            "v4: each case runs on a VARIANT of one of the 6 NIST houses: stretched (sx, sy 0.55-1.25), ceiling "
            "factor (ceil_f), random leakage per outside wall (wall_sigma, variant_seed; wall_leak_mult_json), and "
            "(scale_buffers) the room-attic/crawlspace leaks scaled with plan area and room-garage walls with the "
            "mean stretch x ceil_f. No mirror/rotation. 0-6 open windows/doors at distinct (room, wall) spots. "
            "(scale_heights) storeys ceil_f times taller in CONTAM too. Calm slice 0-0.5 m/s with 20 % of it exactly 0. Variants are NOT new houses: use base_house to hold "
            "out all variants of a house in validation. Positions are in the variant's own frame.")
    elif a.v3:
        manifest["augmentation_note"] = (
            "Each case runs on a VARIANT of one of the 6 NIST houses: stretched (sx, sy), ceiling factor "
            "(ceil_f), random leakage per outside wall (wall_sigma, variant_seed; wall_leak_mult_json). "
            "No mirror/rotation in v3 (mirror=False, rot90=0). Variants are NOT new houses: use base_house "
            "to hold out all variants of a house in validation. Positions are in the variant's own frame.")
    elif a.v2:
        manifest["augmentation_note"] = (
            "Each case runs on a VARIANT of one of the 6 NIST houses (columns mirror, rot90, sx, sy, "
            "ceil_f, wall_sigma, variant_seed; wall_leak_mult_json = the random leakage multiplier "
            "of each (zone, wall facing)). Variants are NOT new houses: use base_house to hold out "
            "all variants of a house in validation. Positions (gen_x, gen_y, op_x, op_y) are in the "
            "variant's own frame. mirror/rot90 are exact symmetries (no new physics).")
    if a.open_sides_only:
        import features
        manifest["placement_note"] = (
            "--open-sides-only (round 5): for houses with party walls (features.party_sides) the generator is only "
            "in front of / behind the unit: the angle column picks the open side and the position along it "
            "(uniform over the outline width), distance_m = distance straight out from that side of "
            "features.building_outline (variant frame); columns gen_side_azm, gen_along, placement.")
        manifest["party_sides"] = {h: features.party_sides(h) for h in HOUSES}
    with open(tmp + ".manifest.json", "w") as f:
        json.dump(manifest, f, indent=1)
    if not a.no_copy:
        os.makedirs(OUT_DIR, exist_ok=True)
        shutil.copy(tmp + ext, os.path.join(OUT_DIR, a.out + ext))
        shutil.copy(tmp + ".manifest.json", os.path.join(OUT_DIR, a.out + ".manifest.json"))

    print("done: %d ok, %d failed, %.1f s wall, %.3f s/run/worker"
          % (manifest["n_ok"], manifest["n_failed"], wall, manifest["mean_run_s_per_case_per_worker"]))
    if len(ok):
        p = ok.max_room_peak_ppm
        print("max-room peak ppm: min %.2f  p10 %.1f  median %.1f  p90 %.1f  max %.0f"
              % (p.min(), p.quantile(.1), p.median(), p.quantile(.9), p.max()))

    if a.features:
        import features
        t1 = time.time()
        full = pd.read_parquet(tmp + ext, columns=None)
        t = features.build_table(full, a.workers, merge_variants=(a.merge_variants if a.v4 else 0),
                                 geometry=("app" if a.v4 else "sketch"))
        del full
        meta = {"source_sweep": a.out + ext, "source_code_version_sha1": manifest["code_version_sha1"],
                "features_code_version_sha1": manifest["code_version_sha1"],
                "created": time.strftime("%Y-%m-%d %H:%M:%S")}
        if a.v4:
            meta.update(features.v4_meta(t, a.merge_variants))
        if a.no_copy:
            t.to_parquet("/tmp/rooms_%s.parquet" % a.features, index=False)
            path = "/tmp/rooms_%s.parquet" % a.features
        else:
            path = features.write_table(t, a.features, meta)
        print("features: %d rows -> %s (%.0f s)" % (len(t), path, time.time() - t1))


if __name__ == "__main__":
    main()
