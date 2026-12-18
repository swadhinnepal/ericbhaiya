import sys, math, json, numpy as np, pandas as pd
sys.path.insert(0, '/mnt/project-files/co-app/pipeline')
import features
from multiprocessing import Pool
FE = features.FEATURES

def wins_of(row, rooms):
    zone_index = {r["zone"]: i for i, r in enumerate(rooms)}
    wins = []; areas = list(row["win_area_m2"]); k = 0
    for j, isw in enumerate(row["op_is_window"]):
        if not isw: continue
        wins.append({"x": float(row["op_x"][j]), "y": float(row["op_y"][j]), "z": float(row["op_z"][j]),
                     "azm": float(row["op_wall_azm"][j]), "area": float(areas[k]), "room": zone_index[int(row["op_zone"][j])]})
        k += 1
    return wins

def feats(row, rooms, wins, gx=None, gy=None, wind_dir=None, outline=None):
    v = features.variant_of(row)
    return features.case_features(rooms, row["gen_x"] if gx is None else gx, row["gen_y"] if gy is None else gy,
        row["exhaust_dir_deg"], row["wind_speed"], row["wind_dir"] if wind_dir is None else wind_dir,
        row["temp_c"], row["leak_factor"], wins, outline or features.building_outline(row["house_name"], v))

def merge_floors(rooms, wins):
    """RoomPlan found no rooms: one 'Scanned space' per floor (bbox of that floor's rooms)."""
    floors = sorted({round(r["floor_z"], 2) for r in rooms})
    out = []; idx = {}
    for fz in floors:
        rs = [i for i, r in enumerate(rooms) if round(r["floor_z"], 2) == fz]
        rect = (min(rooms[i]["rect"][0] for i in rs), max(rooms[i]["rect"][1] for i in rs),
                min(rooms[i]["rect"][2] for i in rs), max(rooms[i]["rect"][3] for i in rs))
        for i in rs: idx[i] = len(out)
        out.append({"rect": rect, "floor_z": fz, "ceiling_h": float(np.mean([rooms[i]["ceiling_h"] for i in rs])),
                    "ext_walls": [w for i in rs for w in rooms[i]["ext_walls"]]})
    w2 = [dict(w, room=idx[w["room"]]) for w in wins]
    return out, w2

def work(args):
    row, seed = args
    rng = np.random.default_rng(seed)
    v = features.variant_of(row)
    rooms = features.house_rooms(row["house_name"], v)
    wins = wins_of(row, rooms)
    outline = features.building_outline(row["house_name"], v)
    res = {"case_id": int(row["case_id"]), "t": float(np.max(row["room_peak_ppm"])), "house": row["base_house"],
           "n_rooms": len(rooms), "d": float(row["distance_m"])}
    res["orig"] = [[f[k] for k in FE] for f in feats(row, rooms, wins, outline=outline)]
    dlt = float(rng.uniform(0, 360)); res["rot_delta"] = dlt
    res["rot"] = [[f[k] for k in FE] for f in feats(row, rooms, wins, wind_dir=(row["wind_dir"] + dlt) % 360, outline=outline)]
    d45 = float(rng.uniform(-45, 45))
    res["rot45"] = [[f[k] for k in FE] for f in feats(row, rooms, wins, wind_dir=(row["wind_dir"] + d45) % 360, outline=outline)]
    m_rooms, m_wins = merge_floors(rooms, wins)
    res["merged"] = [[f[k] for k in FE] for f in feats(row, m_rooms, m_wins, outline=outline)]
    # basement convention: app sets lowest story = 0
    fz_min = min(r["floor_z"] for r in rooms)
    if fz_min < -0.1:
        sh = [dict(r, floor_z=r["floor_z"] - fz_min) for r in rooms]
        res["shift"] = [[f[k] for k in FE] for f in feats(row, sh, [dict(w, z=w["z"] - fz_min) for w in wins], outline=outline)]
    # garage left out of the outline (user did not draw it)
    rr = (min(r["rect"][0] for r in rooms), max(r["rect"][1] for r in rooms), min(r["rect"][2] for r in rooms), max(r["rect"][3] for r in rooms))
    res["nogarage"] = [[f[k] for k in FE] for f in feats(row, rooms, wins, outline=rr)]
    res["garage_matters"] = bool(any(abs(a - b) > 0.05 for a, b in zip(rr, outline)))
    # ray: move the generator straight away from the house centre
    cx, cy = (outline[0] + outline[1]) / 2, (outline[2] + outline[3]) / 2
    ux, uy = row["gen_x"] - cx, row["gen_y"] - cy; n = math.hypot(ux, uy); ux, uy = ux / n, uy / n
    ray = []
    for dist in np.geomspace(0.9, 20, 14):
        lo, hi = 0.0, 200.0
        for _ in range(60):
            mid = (lo + hi) / 2
            if features._rect_dist(cx + mid * ux, cy + mid * uy, outline) < dist: lo = mid
            else: hi = mid
        ray.append([[f[k] for k in FE] for f in feats(row, rooms, wins, gx=cx + hi * ux, gy=cy + hi * uy, outline=outline)])
    res["ray"] = ray
    return res

if __name__ == "__main__":
    S = pd.read_parquet('/mnt/project-files/co-app/data/sweep/sweep_v2.parquet')
    smp = S.sample(1500, random_state=7)
    recs = smp.to_dict("records")
    with Pool(4) as pool:
        out = pool.map(work, [(r, i) for i, r in enumerate(recs)], chunksize=10)
    import pickle
    pickle.dump(out, open('/tmp/senior_review/probe.pkl', 'wb'))
    print("done", len(out))
