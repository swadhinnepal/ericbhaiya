"""
make_parity_cases.py - test cases for the Swift port, built from the REAL NIST houses.

For about 50 situations (6 NIST houses, some stretched variants; generator 0.9-20 m; calm to
10 m/s; cold to hot; open windows and doors; every exhaust direction) this writes
../model/parity_cases.json with, for each case:
  house          the house in the app's own HouseModel form (HouseModel.swift): screen metres
                 (x right = east, y DOWN = south), exterior wall pieces, rooms as centre + size,
                 the open windows/doors as Openings (kind, position, outwardNormal, width,
                 sillHeight, room index, isOpen, openArea), garage rectangles [x, y, w, h]
  generator      position (screen) + exhaustAngle (radians, screen: 0 = +x, pi/2 = down)
  weather        windSpeed (m/s at 10 m), windFromDegrees, outdoorTempC, indoorTempC
  leakFactor
  expected       what the app must compute from that HouseModel, by the Python reference:
                 houseRect, generator in the model map (y north), rooms (rect, floorZ, ceilingH,
                 extWalls), openWindows, and the 30 features of every room (central plume).
  plumeSamples   central (and cautious) plume CO in mg/m3 at a few points around the house
  training       the same situation as the TRAINING pipeline saw it (NIST sketch geometry):
                 its 30 features per room, and the largest difference from the app-path features
                 (the app's rectangle rooms cannot represent L-shaped rooms exactly)
  contamTruth    CONTAM's answer: peak and 8-h mean ppm per room at 1 kg/h, central and cautious
  modelOutputs   null: the modelling agent fills in its predictions per room later
plus plumeCases / plumeCasesCautious: direct checks of plume.co_at_openings on random points.

v4 (round 3, Dec 2026): the cases follow the v4 sweep (make_cases_v4: houses stretched down to
0.55x, storeys scaled with the ceiling factor, wind down to exactly 0 m/s, up to 6 open windows/
doors), and the room walls are found the app's way in BOTH paths (features.app_ext_walls), so
the app path and the training path now agree to rounding. A third of the cases come a
second time with MERGED rooms (features.room_versions: partial / per_floor / whole house), the
way a RoomPlan scan can show them: house.rooms then holds the merged rooms, and contamTruth gives
each merged room the highest peak of its member rooms and the volume-weighted 8-h mean
(source.mergeKind, source.memberRooms say which). Generator distances stay within the training
range (0.9 - 20 m).

The top-level layout is a superset of ios/GenSpotTests/parity_cases.json, so the existing
FeatureParityTests.swift can read it once RoomFeatures takes an indoor temperature.

The "app side" (HouseModel -> features.py inputs) is the Python twin of RoomFeatures.swift kept in
../ios/parity/make_parity_cases.py; this script imports it rather than copying it.

Run:  /tmp/venv/bin/python make_parity_cases.py          (about 30 s; runs CONTAM 48 times)
"""
import json
import math
import os
import random
import shutil
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import features
import plume
import prj_tools
import run_contam as rc
import sweep

sys.path.insert(0, os.path.abspath(os.path.join(HERE, "..", "ios", "parity")))
import make_parity_cases as app          # the Python twin of the app's RoomFeatures.swift

OUT = os.path.abspath(os.path.join(HERE, "..", "model", "parity_cases.json"))
TOLERANCE = 1e-6


# ------------------------------------------------------------ NIST house -> HouseModel (screen frame)
def to_screen(x, y_north):
    return [x, -y_north]


V5 = False                # set by --v5 (round 5): shared (party) walls are marked isShared in HouseModel.walls
NAMES = list(features.FEATURES)   # feature columns written (v5: the model's feature list, --feature-order)


def house_model(house_file, variant, case_row, rooms, vis=None, group_of=None):
    """The NIST house (or variant) as the app's HouseModel JSON, with the case's open windows.
    rooms = the CONTAM rooms (features.house_rooms); vis / group_of (optional) = the merged room
    list the app would see (features.visible_rooms) and {CONTAM room index: merged room index}."""
    _, geom = features._house_geom(house_file, variant)
    vis = vis if vis is not None else rooms
    group_of = group_of if group_of is not None else {i: i for i in range(len(rooms))}
    # the building's exterior walls (every room's sketch walls, each once): the same list that
    # features.building_ext_walls gives the training table
    if V5:
        # v5: outside walls, then the walls shared with a neighbour (isExterior true AND isShared true: the
        # user marks an outside wall as shared; a shared wall is never an exterior wall piece)
        walls = [{"start": to_screen(x0, y0), "end": to_screen(x1, y1), "isExterior": True, "isShared": False}
                 for (x0, y0, x1, y1) in features.building_ext_walls(rooms, shared=False)]
        walls += [{"start": to_screen(x0, y0), "end": to_screen(x1, y1), "isExterior": True, "isShared": True}
                  for (x0, y0, x1, y1) in features.building_ext_walls(rooms, shared=True)]
    else:
        walls = [{"start": to_screen(x0, y0), "end": to_screen(x1, y1), "isExterior": True}
                 for (x0, y0, x1, y1) in features.building_ext_walls(rooms)]
    jrooms = []
    for r in vis:
        x0, x1, y0, y1 = r["rect"]
        jrooms.append({"name": r["name"], "center": [(x0 + x1) / 2, -(y0 + y1) / 2], "size": [x1 - x0, y1 - y0],
                       "isBedroom": bool(r["is_bedroom"]), "floorZ": r["floor_z"], "ceilingHeight": r["ceiling_h"]})
    garages = []
    for z, g in geom.items():
        if prj_tools.zone_kind({"flags": 0, "name": g["name"]}) == "garage" and "attic" not in g["name"].lower():
            x0, x1, y0, y1 = g["rect"]
            garages.append([x0, -y1, x1 - x0, y1 - y0])          # CGRect: origin = top-left on screen
    # open windows/doors of the case -> app Openings. Training put a window's centre 1.2 m above
    # the floor and a door's 1.0 m; the app puts it at floorZ + sill + open height / 2, so the
    # sill is chosen to land on the same height. The sill is measured from the opening's OWN
    # floor; in a merged room spanning two floors the app (and the training table) put it on
    # the merged room's floor instead (features.rows_for_case).
    zone_index = {r["zone"]: i for i, r in enumerate(rooms)}
    openings = []
    k = 0
    for j, isw in enumerate(case_row["op_is_window"]):
        if not isw:
            continue
        kind = case_row["win_kind"][k]
        width = float(case_row["win_width_m"][k])
        area = float(case_row["win_area_m2"][k])
        azm = float(case_row["op_wall_azm"][j])
        if kind == "door":
            sill = 0.0
        else:
            sill = prj_tools.WINDOW_CENTRE_M - (area / width) / 2
        openings.append({"kind": kind, "position": to_screen(float(case_row["op_x"][j]), float(case_row["op_y"][j])),
                         "outwardNormal": [math.sin(math.radians(azm)), -math.cos(math.radians(azm))],
                         "width": width, "sillHeight": sill, "room": group_of[zone_index[int(case_row["op_zone"][j])]],
                         "isOpen": True, "openArea": area})
        k += 1
    return {"walls": walls, "rooms": jrooms, "openings": openings, "garageRects": garages,
            "scanMode": "outdoor"}


# ------------------------------------------------------------ the cases
def build_cases(seed=20261215):
    """48 v4-style cases: every house, spread over distance, wind (incl. exactly 0), temperature,
    0 - 6 open windows/doors, exhaust; a quarter on SMALL variants (0.55 - 0.7x per direction),
    some on the v4 pool's variants, the rest at the real house size."""
    rng = random.Random(seed)
    cases = []
    dists = [0.9, 1.2, 1.8, 2.5, 3.5, 4.6, 6.0, 7.6, 9.1, 11.0, 14.0, 19.0]
    winds = [0.0, 0.1, 0.3, 0.5, 0.7, 1.0, 2.0, 3.0, 5.0, 7.5, 9.9]     # 11 values: i*5 visits all of them
    temps = [-10.0, -2.0, 5.0, 12.0, 18.0, 22.0, 27.0, 32.0, 35.0]
    exhausts = ["toward", "away", "side", "random"]
    n_open = [0, 1, 1, 2, 3, 4, 6]
    base = sweep.make_cases_v4(400, seed)          # a pool of v4 cases to borrow variants from
    for i in range(48):
        c = dict(base[i])
        c["case_id"] = i
        c["house_name"] = sweep.HOUSES[i % len(sweep.HOUSES)]
        c["base_house"] = c["house_name"]
        c["house"] = os.path.join(sweep.HOUSE_DIR, c["house_name"])
        # distance to the outline, kept inside the training range 0.9 - 20 m
        c["distance_m"] = min(19.9, dists[i % len(dists)] * (1.0 + 0.05 * rng.random()))
        c["angle_deg"] = rng.uniform(0, 360)
        c["wind_speed"] = winds[(i * 5) % len(winds)]
        c["wind_slice"] = "calm" if c["wind_speed"] < 0.5 else "main"
        # wind blowing from the generator toward the house in half the cases (the worst case)
        c["wind_dir"] = (c["angle_deg"] + rng.uniform(-30, 30)) % 360 if i % 2 == 0 else rng.uniform(0, 360)
        c["temp_c"] = temps[(i * 7) % len(temps)]
        lo, hi = features.indoor_temp_range(c["temp_c"])
        c["indoor_c"] = lo + rng.random() * (hi - lo)
        c["leak_factor"] = [0.6, 0.8, 1.0, 1.4, 1.8, 2.0][(i * 11) % 6]
        ex = exhausts[i % 4]
        c["exhaust_mode"] = ex
        c["exhaust"] = rng.uniform(0, 360) if ex == "random" else ex
        if i % 4 == 1:                                # a quarter: SMALL houses (cottage / apartment size)
            c.update(sx=rng.uniform(0.55, 0.7), sy=rng.uniform(0.55, 0.7), ceil_f=rng.uniform(0.9, 1.2),
                     wall_sigma=sweep.RANGES_V4["wall_sigma"])
        elif i % 3 != 0:                              # most of the rest: the real house size
            c.update(sx=1.0, sy=1.0, ceil_f=1.0, wall_sigma=0.0)
        # open windows/doors: re-drawn for this house (the borrowed case may be another house)
        house = rc.load_house(c["house"])
        c["open_windows"] = sweep._pick_openings_v4(house, n_open[i % len(n_open)], rng, sweep.RANGES_V4)
        c["n_windows"] = len(c["open_windows"])
        cases.append(c)
    return cases


AH_DIR = os.path.abspath(os.path.join(HERE, "..", "model", "validation", "frozen_house", "houses"))
AH_PARITY_HOUSES = ["AH-A_(1)_23.prj", "AH-A_(2)_23.prj", "AH-C_(1)_23.prj", "AH-C_(2)_23.prj"]   # not AH-B (held out)


def build_cases_ah(seed=20261218, per_house=6, first_id=100):
    """v5: townhouse cases on NIST attached houses (party walls on two sides, features.party_sides). The
    generator stands only in front of / behind the unit (sweep.open_side_gen_xy), as in the round-5 sweep.
    The house is given by its absolute path (features joins it with HOUSE_DIR, which keeps an absolute path)."""
    rng = random.Random(seed)
    base = sweep.make_cases_v4(400, seed)
    dists = [0.9, 1.5, 3.0, 6.3, 9.0, 15.0]
    winds = [0.0, 0.4, 1.5, 3.0, 6.0, 9.5]
    temps = [-8.0, 4.0, 15.0, 24.0, 33.0, 10.0]
    n_open = [0, 1, 2, 3, 4, 6]
    cases = []
    i = 0
    for h in AH_PARITY_HOUSES:
        for k in range(per_house):
            c = dict(base[i])
            c["case_id"] = first_id + i
            path = os.path.join(AH_DIR, h)
            c["house_name"] = path
            c["base_house"] = h
            c["house"] = path
            c["distance_m"] = dists[k] * (1.0 + 0.05 * rng.random())
            c["wind_speed"] = winds[(k + i) % 6]
            c["wind_slice"] = "calm" if c["wind_speed"] < 0.5 else "main"
            c["temp_c"] = temps[(k * 5 + i) % 6]
            lo, hi = features.indoor_temp_range(c["temp_c"])
            c["indoor_c"] = lo + rng.random() * (hi - lo)
            c["leak_factor"] = [0.6, 1.0, 1.4, 2.0][i % 4]
            ex = ["toward", "away", "side", "random"][i % 4]
            c["exhaust_mode"] = ex
            c["exhaust"] = rng.uniform(0, 360) if ex == "random" else ex
            if k % 3 == 1:
                c.update(sx=rng.uniform(0.55, 0.8), sy=rng.uniform(0.55, 0.8), ceil_f=rng.uniform(0.9, 1.2),
                         wall_sigma=sweep.RANGES_V4["wall_sigma"])
            else:
                c.update(sx=1.0, sy=1.0, ceil_f=1.0, wall_sigma=0.0)
            v = {"mirror": False, "rot90": 0, "sx": c["sx"], "sy": c["sy"], "ceil_f": c["ceil_f"],
                 "scale_heights": c.get("scale_heights", True)}
            u = rng.random()
            g = sweep.open_side_gen_xy(path, v, u, c["distance_m"])
            c["gen_xy"] = (g[0], g[1]); c["gen_side_azm"], c["gen_along"] = g[2], g[3]
            c["placement"] = "open_sides_only"
            c["angle_deg"] = u * 360.0
            # half the cases: wind blowing from the generator toward the unit (the worst case)
            to_house = {0.0: 180.0, 180.0: 0.0, 90.0: 270.0, 270.0: 90.0}[g[2]]
            c["wind_dir"] = ((to_house + 180.0) + rng.uniform(-30, 30)) % 360 if k % 2 == 0 else rng.uniform(0, 360)
            house = rc.load_house(path)
            c["open_windows"] = sweep._pick_openings_v4(house, n_open[k], rng, sweep.RANGES_V4)
            c["n_windows"] = len(c["open_windows"])
            cases.append(c)
            i += 1
    return cases


def plume_point_cases(params, seed):
    """Direct checks of plume.co_at_openings (mg/m3) on random points (same layout as before)."""
    rng = random.Random(seed)
    out = []
    for n in range(8):
        pts = [{"x": round(rng.uniform(-10, 10), 3), "y": round(rng.uniform(-8, 8), 3),
                "z": round(rng.uniform(0.3, 6.0), 3), "wazm": rng.choice([0.0, 90.0, 180.0, 270.0, 37.5])}
               for _ in range(12)]
        bbox = None if n == 0 else (-10.0, 10.0, -8.0, 8.0 + n)
        gen = {"x": round(rng.uniform(-20, 20), 3), "y": round(rng.uniform(-20, 20), 3),
               "exhaust_dir": round(rng.uniform(0, 360), 2)}
        if n == 5:
            gen["x"], gen["y"] = 0.0, 0.0                    # inside the outline: no exhaust jet
        if n == 6:
            gen["x"], gen["y"] = 10.4, 0.0                   # 0.4 m from the east wall
            gen["exhaust_dir"] = 270.0 + rng.uniform(-60, 60)   # pointing roughly at the house
        ws, wd, q = round(rng.uniform(0, 10), 2), round(rng.uniform(0, 360), 1), rng.choice([1.0, 0.15])
        if n == 7:
            ws = 0.0                                         # calm
        conc = plume.co_at_openings(pts, gen, ws, wd, q, params, bbox)
        out.append({"name": "plume %d" % (n + 1),
                    "points": [[p["x"], p["y"], p["z"], p["wazm"]] for p in pts],
                    "genX": gen["x"], "genY": gen["y"], "exhaustDeg": gen["exhaust_dir"],
                    "windSpeed": ws, "windFromDeg": wd, "q": q,
                    "bbox": list(bbox) if bbox else None, "expectedMgM3": conc})
    return out


def sample_points(rect, gx, gy, wind_from):
    """A few outdoor points: 2 m off the middle of each side of the building at 1.2 m and 4 m
    height, and 3 m downwind of the generator."""
    x0, x1, y0, y1 = rect
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    pts = []
    for z in (1.2, 4.0):
        pts += [{"x": cx, "y": y1 + 2, "z": z, "wazm": 0.0}, {"x": x1 + 2, "y": cy, "z": z, "wazm": 90.0},
                {"x": cx, "y": y0 - 2, "z": z, "wazm": 180.0}, {"x": x0 - 2, "y": cy, "z": z, "wazm": 270.0}]
    to = math.radians(wind_from + 180)
    pts.append({"x": gx + 3 * math.sin(to), "y": gy + 3 * math.cos(to), "z": 1.2, "wazm": (wind_from + 180) % 360})
    return pts


MERGE_VARIANTS = 3        # as the v4 table (features.py --v4 --merge-variants 3)


def main():
    global V5, NAMES, OUT
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("--v5", action="store_true", help="round 5: shared walls + townhouse cases")
    ap.add_argument("--out", default=OUT)
    ap.add_argument("--feature-order", default="", help="v5: feature_order.json whose 'features' list is written")
    a = ap.parse_args()
    V5, OUT = a.v5, a.out
    if a.feature_order:
        NAMES = json.load(open(a.feature_order))["features"]
    elif V5:
        NAMES = list(features.FEATURES) + list(features.SHARED_FEATURES)
    t0 = time.time()
    cases = build_cases() + (build_cases_ah() if V5 else [])
    jobs = [(c, None, {"cautious": plume.CAUTIOUS}) for c in cases]
    from multiprocessing import Pool
    with Pool(4, initializer=sweep._quiet) as pool:
        rows = pool.map(sweep.run_one, jobs)
    out_cases = []
    worst_gap = 0.0
    kinds_used = {}
    for c, row in zip(cases, rows):
        assert row["status"] == "ok", row.get("error")
        v = features.variant_of(row)
        rooms = features.house_rooms(row["house_name"], v, shared_walls=V5)
        walls = features.building_ext_walls(rooms, shared=False) if V5 else features.building_ext_walls(rooms)
        sh_walls = features.building_ext_walls(rooms, shared=True) if V5 else None
        # the training rows of this case, every version of its room list (as in rooms_v4.parquet)
        trows = features.rows_for_case(row, merge_variants=MERGE_VARIANTS, geometry="app", shared_walls=V5)
        versions = features.room_versions(row, rooms, MERGE_VARIANTS)
        # every case unmerged; a third of them (2 of every 6, spread so every house gets some) also
        # once MERGED: the version whose kind (partial / per_floor / whole) has been used least so
        # far, so all kinds appear
        i = c["case_id"]
        picks = [versions[0]]
        if i % 6 in ((i // 6) % 6, (i // 6 + 3) % 6) and len(versions) > 1:
            picks.append(min(versions[1:], key=lambda ver: kinds_used.get(ver[1], 0)))
            kinds_used[picks[-1][1]] = kinds_used.get(picks[-1][1], 0) + 1
        for merge_id, kind, groups in picks:
            vis = features.visible_rooms(rooms, groups, walls, sh_walls)
            group_of = {i: gi for gi, g in enumerate(groups) for i in g}
            hm = house_model(row["house_name"], v, row, rooms, vis, group_of)
            # ---- the app path: HouseModel -> features (Python twin of RoomFeatures.swift)
            a_rooms, a_wins, a_rect = app.app_inputs(hm)
            gpos = to_screen(row["gen_x"], row["gen_y"])
            exh_angle = math.radians(row["exhaust_dir_deg"] - 90.0)
            gx, gy, exh = app.model_generator(gpos, exh_angle)
            feats = features.case_features(a_rooms, gx, gy, exh, row["wind_speed"], row["wind_dir"], row["temp_c"],
                                           row["leak_factor"], a_wins, a_rect, indoor_c=row["indoor_c"])
            f_app = [[float(r[n]) for n in NAMES] for r in feats]
            # ---- the training path, as in rooms_v4.parquet (this merge version's rows)
            trow = [r for r in trows if r["merge_id"] == merge_id]
            assert [r["room_name"] for r in trow] == [r["name"] for r in vis]
            f_train = [[float(r[n]) for n in NAMES] for r in trow]
            gaps = []
            for fa, ft in zip(f_app, f_train):
                gaps.append(max(abs(p - q) / max(1.0, abs(q)) for p, q in zip(fa, ft)))
            worst_gap = max(worst_gap, max(gaps))
            # ---- plume at a few points (model map, y north)
            pts = sample_points(a_rect, gx, gy, row["wind_dir"])
            pc = plume.co_at_openings(pts, {"x": gx, "y": gy, "exhaust_dir": exh}, row["wind_speed"], row["wind_dir"],
                                      1.0, None, a_rect)
            pk = plume.co_at_openings(pts, {"x": gx, "y": gy, "exhaust_dir": exh}, row["wind_speed"], row["wind_dir"],
                                      1.0, plume.CAUTIOUS, a_rect)
            names = list(row["room_names"])
            tag = "" if merge_id == 0 else " MERGED %s %d rooms" % (kind, len(vis))
            out_cases.append({
                "name": "%02d %s%s d=%.1fm U=%.1fm/s %s T=%.0f/%.0fC %d open%s" % (
                    c["case_id"], os.path.basename(row["house_name"]).replace("_23.prj", ""),
                    " small" if c["case_id"] % 4 == 1 else "", row["distance_m"], row["wind_speed"],
                    row["exhaust_mode"], row["temp_c"], row["indoor_c"], row["n_windows"], tag),
                "house": hm,
                "generator": {"position": gpos, "exhaustAngle": exh_angle},
                "weather": {"windSpeed": row["wind_speed"], "windFromDegrees": row["wind_dir"],
                            "outdoorTempC": row["temp_c"], "indoorTempC": row["indoor_c"]},
                "leakFactor": row["leak_factor"],
                "expected": {"houseRect": list(a_rect), "generator": {"x": gx, "y": gy, "exhaustDeg": exh},
                             "rooms": [{"rect": list(r["rect"]), "floorZ": r["floor_z"], "ceilingH": r["ceiling_h"],
                                        "extWalls": r["ext_walls"]} for r in a_rooms],
                             "openWindows": a_wins, "features": f_app},
                "plumeSamples": {"points": [[p["x"], p["y"], p["z"], p["wazm"]] for p in pts], "bbox": list(a_rect),
                                 "q": 1.0, "centralMgM3": pc, "cautiousMgM3": pk},
                "training": {"features": f_train, "maxRelGapAppVsTrainingPerRoom": gaps,
                             "houseRect": list(features.building_outline(row["house_name"], v)),
                             "sharedWalls": bool(V5),
                             "note": ("features as the v4 training table computed them (rooms_v4.parquet, merge_id "
                                      "%d): walls found the app's way, so they should equal expected.features" % merge_id)},
                "source": {"baseHouse": os.path.basename(row["base_house"]), "variant": features.variant_tag(v),
                           "sharedWallSides": features.party_sides(row["house_name"]) if V5 else None,
                           "placement": c.get("placement", "angle_from_centre"),
                           "sx": row["sx"], "sy": row["sy"], "ceilF": row["ceil_f"], "wallSigma": row["wall_sigma"],
                           "distanceToOutlineM": row["distance_m"], "angleDeg": row["angle_deg"],
                           "exhaustMode": row["exhaust_mode"], "exhaust": row["exhaust"],
                           "openWindowsSweepSpec": c["open_windows"],
                           "mergeId": merge_id, "mergeKind": kind,
                           "memberRooms": [[names[i] for i in g] for g in groups]},
                "contamTruth": {"q_kg_h": 1.0, "units": "ppm (mole fraction) at 1 kg/h; scale linearly with kg/h",
                                "note": ("one value per room in house.rooms. A merged room gets the highest peak of "
                                         "its member rooms and their volume-weighted 8-h mean (unmergedRooms has the "
                                         "CONTAM rooms themselves)."),
                                "roomNames": [r["name"] for r in vis],
                                "peakPPM": [float(r["y_peak_ppm"]) for r in trow],
                                "meanPPM": [float(r["y_mean_ppm"]) for r in trow],
                                "peakPPMCautious": [float(r["y_peak_ppm_cautious"]) for r in trow],
                                "meanPPMCautious": [float(r["y_mean_ppm_cautious"]) for r in trow],
                                "unmergedRooms": {"roomNames": names,
                                                  "peakPPM": list(map(float, row["room_peak_ppm"])),
                                                  "meanPPM": list(map(float, row["room_mean_ppm"])),
                                                  "peakPPMCautious": list(map(float, row["room_peak_ppm_cautious"])),
                                                  "meanPPMCautious": list(map(float, row["room_mean_ppm_cautious"]))},
                                "houseACH": row["house_ach"], "maxOutdoorPPM": row["max_outdoor_ppm"]},
                "modelOutputs": None,
            })
    doc = {
        "about": ("v4 parity cases built from the six NIST houses (incl. small 0.55-0.7x variants, wind 0, up to 6 "
                  "open windows/doors, and merged-room versions): app-form inputs, the Python reference features "
                  "(central plume), plume values at sample points, the training-path features (rooms_v4 rules), "
                  "and the CONTAM truth (central and cautious labels, per visible room). modelOutputs is left null "
                  "for the modelling agent (model/fill_parity.py)."),
        "generatedBy": "pipeline/make_parity_cases.py",
        "version": "v5" if V5 else "v4",
        "created": time.strftime("%Y-%m-%d %H:%M:%S"),
        "codeVersionSha1": sweep.code_version(),
        "tolerance": TOLERANCE,
        "featureNames": list(NAMES),
        "sharedWallsNote": ("v5: HouseModel walls carry isShared (a wall shared with a neighbour, a party wall). A shared "
                            "wall is never an exterior wall piece (no wall length, faces/wind-into, plume samples); "
                            "f_house_shared_wall_len_m = sum over rooms of the shared pieces found with the same "
                            "extWallPieces rule. Cases 100+ are NIST attached houses (AH-A, AH-C; generator only "
                            "in front of / behind the unit)." if V5 else None),
        "conventions": ("screen metres (x east, y DOWN = south) in house/generator; model map (x east, y NORTH) in "
                        "expected/plumeSamples/training. Compass degrees clockwise from north; wind FROM. "
                        "f_temp_diff_c = indoorTempC - outdoorTempC. Plume features use plume.DEFAULTS (central)."),
        "plumeParamsCentral": plume.DEFAULTS,
        "plumeParamsCautious": plume.CAUTIOUS,
        "indoorTempDefaultRule": "if the user gives no indoor temperature: middle of features.indoor_temp_range(T): T > 20 C: [T, T+4]; else [max(T+3, 10), 22] (ends swapped if reversed)",
        "plumeCases": plume_point_cases(None, 7),
        "plumeCasesCautious": plume_point_cases(plume.CAUTIOUS, 8),
        "houseCases": out_cases,
    }
    text = json.dumps(doc, indent=1, allow_nan=False)
    tmp = "/tmp/parity_cases_%s.json" % ("v5" if V5 else "v4")
    with open(tmp, "w") as f:
        f.write(text)
    shutil.copy(tmp, OUT)
    n_rooms = sum(len(c["expected"]["features"]) for c in out_cases)
    n_merged = sum(1 for c in out_cases if c["source"]["mergeId"] > 0)
    print("wrote %s: %d house cases (%d merged; %d rooms), %d + %d plume cases; largest app-vs-training feature "
          "gap %.3g (%.0f s)" % (OUT, len(out_cases), n_merged, n_rooms, len(doc["plumeCases"]),
                                 len(doc["plumeCasesCautious"]), worst_gap, time.time() - t0))


if __name__ == "__main__":
    main()
