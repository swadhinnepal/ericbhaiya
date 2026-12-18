"""
probe_physics.py - Phase 1 range-policy evidence from the PHYSICS (CONTAM), not from the model.

For each input that the app can push outside the training range, take realistic base situations
(the v3 sampler, sweep.make_cases_v3), move ONE input across the training boundary, re-run
plume -> CONTAM, and record the worst-room 8-h peak (central and upper = max(central, cautious)).
Question per feature and side: beyond the boundary, does true CO go UP (flat tree extrapolation
under-predicts -> must block Lower) or DOWN / stay (flat extrapolation over-predicts -> conservative)?
Also recomputes the 30 features for every probe run and scores them with the leave-one-house-out
outer model that never saw that house, so we can see model/truth beyond the boundary.

Output: /tmp/v4work/probes/<probe>.parquet (one row per run) and a summary json.
"""
import copy, json, math, os, random, sys, time
from multiprocessing import Pool
sys.path.insert(0, "/tmp/v4work/pipe_v4")
import numpy as np, pandas as pd
import sweep, plume, features, glob
HD = "/mnt/project-files/co-app/data/houses"
sweep.HOUSE_DIR = HD
sweep.HOUSES = sorted(os.path.basename(p) for p in glob.glob(os.path.join(HD, "*.prj")))
features.HOUSE_DIR = HD

OUT = "/tmp/v4work/probes_v4"
os.makedirs(OUT, exist_ok=True)
EXTRA = {"cautious": plume.CAUTIOUS}


def run(c):
    r = sweep.run_one((c, None, EXTRA))
    if r.get("status") != "ok":
        return {"status": "failed", "error": r.get("error", "")}
    fr = features.rows_for_case(dict(r, status="ok"), geometry="app")
    return {"status": "ok", "row": r, "feat": fr}


def base_cases(n, seed, far_only=False, calm_only=False):
    cs = sweep.make_cases_v4(n * 4, seed)
    rng = random.Random(seed)
    rng.shuffle(cs)
    out = []
    for c in cs:
        if far_only and c["distance_m"] < 6.1:
            continue
        if calm_only and c["wind_speed"] > 0.5:
            continue
        out.append(c)
        if len(out) == n:
            break
    return out


def probe_defs(n):
    P = {}
    # 1. wind below 0.1 m/s (calm) and above 10 m/s
    b = base_cases(n, 101)
    P["wind"] = [(c, "wind_speed", v) for c in b for v in (0.0, 0.1, 0.3, 1.0, 10.0, 12.0, 15.0)]
    # 2. whole-house size (plan stretch sx = sy): volume, ext wall, room sizes
    b = base_cases(n, 102)
    P["size"] = [(c, "scale", v) for c in b for v in (0.4, 0.45, 0.55, 0.7, 1.0, 1.25, 1.5)]
    # 3. ceiling height factor
    b = base_cases(n, 103)
    P["ceiling"] = [(c, "ceil_f", v) for c in b for v in (0.8, 0.9, 1.0, 1.2, 1.35)]
    # 4. leakage factor
    b = base_cases(n, 104)
    P["leak"] = [(c, "leak_factor", v) for c in b for v in (0.3, 0.45, 0.6, 1.0, 2.0, 2.5, 3.0)]
    # 5. indoor - outdoor temperature: below 0 (indoor colder) and above 32 (very cold outside)
    b = base_cases(n, 105)
    P["temp"] = [(c, "tdiff", v) for c in b for v in ("hot-6", "hot-3", "hot0", "cold32", "cold42", "cold52")]
    # 6. open windows: 0, 3 (v3 max), 4, 6, 8
    b = base_cases(n, 106)
    P["windows"] = [(c, "n_open", v) for c in b for v in (0, 3, 6, 8, 10)]
    # 7. generator distance beyond 20 m
    b = base_cases(n, 107)
    P["distance"] = [(c, "distance_m", v) for c in b for v in (10.0, 15.0, 20.0, 25.0, 30.0, 40.0)]
    return P


def apply(c, what, v, rng):
    c = copy.deepcopy(c)
    c["probe_what"], c["probe_value"] = what, str(v)
    if what == "wind_speed":
        c["wind_speed"] = v
    elif what == "scale":
        c["sx"] = c["sy"] = v
        c["wall_sigma"] = 0.0
        c["scale_buffers"] = True
    elif what == "ceil_f":
        c["ceil_f"] = v
    elif what == "leak_factor":
        c["leak_factor"] = v
    elif what == "distance_m":
        c["distance_m"] = v
    elif what == "tdiff":
        if v.startswith("hot"):          # hot day, indoor at or below outdoor
            c["temp_c"] = 30.0
            c["indoor_c"] = 30.0 + float(v[3:])
        else:                            # cold day: indoor 21.8 C, outdoor 21.8 - diff
            d = float(v[4:])
            c["indoor_c"] = 21.8
            c["temp_c"] = 21.8 - d
    elif what == "n_open":
        import run_contam as rc, prj_tools
        house = rc.load_house(c["house"])
        rooms = [z for z in rc.room_zones(house) if prj_tools.window_candidates(house, z)]
        r2 = random.Random(c["variant_seed"])
        wins = []
        cand = []
        for z in rooms:
            for s in sorted(prj_tools.window_candidates(house, z), key=lambda e: e["path"]):
                cand.append(s)
        r2.shuffle(cand)
        for s in cand[:v]:
            width = 0.8; height = 0.35   # same opening each time, so only the count changes
            wins.append({"path": s["path"], "kind": "window", "width": width, "area": round(width * height, 4),
                         "centre_m": prj_tools.WINDOW_CENTRE_M})
        c["open_windows"] = wins
        c["n_windows"] = len(wins)
    return c


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 120
    which = sys.argv[2].split(",") if len(sys.argv) > 2 else None
    P = probe_defs(n)
    rng = random.Random(0)
    for name, items in P.items():
        if which and name not in which:
            continue
        t0 = time.time()
        cases = []
        for k, (c, what, v) in enumerate(items):
            cc = apply(c, what, v, rng)
            cc["base_id"] = c["case_id"]
            cc["case_id"] = k
            cases.append(cc)
        with Pool(int(os.environ.get("NW", "2")), initializer=sweep._quiet) as pool:
            res = pool.map(run, cases, chunksize=8)
        recs = []
        for cc, r in zip(cases, res):
            if r["status"] != "ok":
                continue
            row = r["row"]
            pk = np.array(row["room_peak_ppm"], float)
            pkc = np.array(row["room_peak_ppm_cautious"], float)
            for i, f in enumerate(r["feat"]):
                d = {"probe": name, "base_id": cc["base_id"], "value": cc["probe_value"], "house": cc["base_house"],
                     "room": f["room_name"], "d_out": row["distance_m"], "wind": row["wind_speed"],
                     "y": pk[i], "y_upper": max(pk[i], pkc[i]), "ach": row["house_ach"]}
                d.update({k: f[k] for k in features.FEATURES})
                recs.append(d)
        df = pd.DataFrame(recs)
        df.to_parquet(os.path.join(OUT, name + ".parquet"))
        print(name, len(cases), "runs", len(df), "rooms", round(time.time() - t0, 1), "s", flush=True)


if __name__ == "__main__":
    main()
