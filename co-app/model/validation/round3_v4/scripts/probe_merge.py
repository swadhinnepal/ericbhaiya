"""
probe_merge.py - what happens to the v3 model when a scan merges rooms (fewer, bigger rooms)?
The physics (CONTAM truth) does not change: the same house, the same air. Only the app's picture of it
changes. For sweep_v3 cases we recompute the 30 features for
   orig  : the NIST rooms (as in training)
   half  : adjacent rooms on the same floor merged pairwise until about half the rooms are left
   floor : every floor merged into one room (RoomPlan 'one big space')
and score each with the leave-one-house-out outer model that never saw the house.
"""
import json, math, os, random, sys, glob
sys.path.insert(0, "/tmp/v4work/pipe_snapshot")
sys.path.insert(0, "/mnt/project-files/co-app/model")
import numpy as np, pandas as pd, xgboost as xgb
import features
features.HOUSE_DIR = "/mnt/project-files/co-app/data/houses"
import genspot_common as gc

N = int(sys.argv[1]) if len(sys.argv) > 1 else 3000
OUTER = sys.argv[2] if len(sys.argv) > 2 else "/tmp/v4work/outer_v3"


def touching(a, b, tol=0.35):
    ax0, ax1, ay0, ay1 = a["rect"]; bx0, bx1, by0, by1 = b["rect"]
    if abs(a["floor_z"] - b["floor_z"]) > 0.1:
        return False
    ox = min(ax1, bx1) - max(ax0, bx0)
    oy = min(ay1, by1) - max(ay0, by0)
    return (ox > -tol and oy > 0.5) or (oy > -tol and ox > 0.5)


def merge(group):
    x0 = min(r["rect"][0] for r in group); x1 = max(r["rect"][1] for r in group)
    y0 = min(r["rect"][2] for r in group); y1 = max(r["rect"][3] for r in group)
    vol = sum((r["rect"][1] - r["rect"][0]) * (r["rect"][3] - r["rect"][2]) * r["ceiling_h"] for r in group)
    area = sum((r["rect"][1] - r["rect"][0]) * (r["rect"][3] - r["rect"][2]) for r in group)
    return {"rect": (x0, x1, y0, y1), "floor_z": min(r["floor_z"] for r in group),
            "ceiling_h": vol / area, "ext_walls": [w for r in group for w in r["ext_walls"]],
            "members": [m for r in group for m in (r["members"] if "members" in r else [r["idx"]])]}


def merged_rooms(rooms, how, rng):
    rs = [dict(r, idx=i, members=[i]) for i, r in enumerate(rooms)]
    if how == "floor":
        fl = {}
        for r in rs:
            fl.setdefault(round(r["floor_z"], 1), []).append(r)
        return [merge(g) for g in fl.values()]
    target = max(1, int(math.ceil(len(rs) / 2)))
    while len(rs) > target:
        pairs = [(i, j) for i in range(len(rs)) for j in range(i + 1, len(rs)) if touching(rs[i], rs[j])]
        if not pairs:
            break
        i, j = rng.choice(pairs)
        m = merge([rs[i], rs[j]])
        rs = [r for k, r in enumerate(rs) if k not in (i, j)] + [m]
    return rs


def main():
    cols = [c for c in features._NEEDED]
    sw = pd.read_parquet("/mnt/project-files/co-app/data/sweep/sweep_v3.parquet", columns=cols + ["room_peak_ppm_cautious"])
    sw = sw[sw.status == "ok"].sample(N, random_state=5)
    feats = json.load(open(os.path.join(OUTER, "features.json")))["features"]
    models = {}
    for p in glob.glob(os.path.join(OUTER, "outer_wo_*.json")):
        b = xgb.Booster(); b.load_model(p); b.set_param({"nthread": 1}); models[os.path.basename(p)[9:-5]] = b
    rng = random.Random(1)
    out = []
    for _, row in sw.iterrows():
        row = row.to_dict()
        v = features.variant_of(row)
        rooms = features.house_rooms(row["house_name"], v)
        zone_index = {r["zone"]: i for i, r in enumerate(rooms)}
        wins, k = [], 0
        for j, isw in enumerate(row["op_is_window"]):
            if not isw:
                continue
            wins.append({"x": float(row["op_x"][j]), "y": float(row["op_y"][j]), "z": float(row["op_z"][j]),
                         "azm": float(row["op_wall_azm"][j]), "area": float(row["win_area_m2"][k]),
                         "room": zone_index[int(row["op_zone"][j])]})
            k += 1
        outline = features.building_outline(row["house_name"], v)
        args = (row["gen_x"], row["gen_y"], row["exhaust_dir_deg"], row["wind_speed"], row["wind_dir"],
                row["temp_c"], row["leak_factor"])
        y = np.maximum(np.array(row["room_peak_ppm"], float), np.array(row["room_peak_ppm_cautious"], float))
        yc = np.array(row["room_peak_ppm"], float)
        b = models[row["base_house"].replace(".prj", "")]
        rec = {"case_id": row["case_id"], "house": row["base_house"], "d": row["distance_m"],
               "truth_upper": float(y.max()), "truth": float(yc.max()), "n_orig": len(rooms)}
        for how in ("orig", "half", "floor"):
            rs = rooms if how == "orig" else merged_rooms(rooms, how, rng)
            if how != "orig":
                mp = {}
                for ni, r in enumerate(rs):
                    for m in r["members"]:
                        mp[m] = ni
                w2 = [dict(w, room=mp[w["room"]]) for w in wins]
            else:
                w2 = wins
            fr = features.case_features(rs, *args, w2, outline, None, indoor_c=float(row["indoor_c"]))
            X = np.array([[f[c] for c in feats] for f in fr], np.float32)
            p = gc.from_log(b.predict(xgb.DMatrix(X, feature_names=feats)))
            rec["pred_" + how] = float(p.max())
            rec["n_" + how] = len(rs)
            rec["vol_" + how] = fr[0]["f_house_volume_m3"]
            rec["maxarea_" + how] = max(f["f_room_area_m2"] for f in fr)
        out.append(rec)
    df = pd.DataFrame(out)
    df.to_parquet("/tmp/v4work/probes_merge_%s.parquet" % os.path.basename(OUTER))
    print(df.describe().T.to_string())


if __name__ == "__main__":
    main()
