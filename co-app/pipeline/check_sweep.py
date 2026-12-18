"""
check_sweep.py - sanity checks on a sweep file: failures, NaN/negative/absurd values,
physics checks (indoor CO can't beat the highest outdoor CO at an opening; CO should
fall with distance and with wind), and a short summary.

Run: /tmp/venv/bin/python check_sweep.py ../data/sweep/sweep_v3.parquet
     /tmp/venv/bin/python check_sweep.py --rooms ../data/features/rooms_v3.parquet
     /tmp/venv/bin/python check_sweep.py --coverage ../data/features/rooms_v4.json   # app inputs in range?
     /tmp/venv/bin/python check_sweep.py --probe 300        # distance experiment (runs CONTAM)
     /tmp/venv/bin/python check_sweep.py --massbalance 40   # mass balance + tracer check (runs CONTAM)
     (add --v4 to --probe / --massbalance to draw the situations like the v4 sweep)

--probe N: takes N random v3 situations and moves ONLY the generator distance
(1 -> 20 m, same direction, wind, house, windows), so we can see whether indoor CO really
falls as the generator moves away, and find the situations where it does not.
--massbalance N: re-runs N random v3 cases while adding up every gram of CO that comes in and
goes out through the outside openings; in - out - stored must be ~0. It also re-runs a few
cases with the cautious plume alone, to show the second CO tracer gives the same numbers as
a separate run.
"""
import os
import sys

import numpy as np
import pandas as pd

MGM3 = 1.145      # round-1 sweeps only (v1/v2 stored ppm with this factor)


def main(path):
    d = pd.read_parquet(path)
    ok = d[d.status == "ok"].copy()
    print("%s: %d cases, %d ok, %d failed" % (path, len(d), len(ok), (d.status != "ok").sum()))
    allpk = np.concatenate(ok.room_peak_ppm.map(np.asarray).values)
    allmn = np.concatenate(ok.room_mean_ppm.map(np.asarray).values)
    print("room values: %d  NaN %d  negative %d  (min %.3g)  >5000 ppm %d"
          % (allpk.size, np.isnan(allpk).sum() + np.isnan(allmn).sum(),
             (allpk < -1e-9).sum() + (allmn < -1e-9).sum(), allpk.min(), (allpk > 5000).sum()))
    print("mean <= peak everywhere:", bool((allmn <= allpk + 1e-9).all()))
    if "max_outdoor_ppm" in ok:       # v3: stored in ppm at the outdoor temperature
        out_max = ok.max_outdoor_ppm
    else:
        out_max = ok.op_outdoor_co_mgm3.map(max) / MGM3
    viol = ok.max_room_peak_ppm > out_max * 1.001
    print("indoor peak > highest outdoor value at any opening:", int(viol.sum()))
    if "max_room_peak_ppm_cautious" in ok:
        import plume
        tk = ok.temp_c.to_numpy()
        out_c = np.array([plume.mass_fraction_to_ppm(plume.mgm3_to_mass_fraction(max(v), t))
                          for v, t in zip(ok.op_outdoor_co_mgm3_cautious, tk)])
        pkc = np.concatenate(ok.room_peak_ppm_cautious.map(np.asarray).values)
        mnc = np.concatenate(ok.room_mean_ppm_cautious.map(np.asarray).values)
        print("CAUTIOUS labels: NaN %d  negative %d  mean<=peak %s  indoor peak > highest outdoor: %d"
              % (np.isnan(pkc).sum() + np.isnan(mnc).sum(), (pkc < -1e-9).sum() + (mnc < -1e-9).sum(),
                 bool((mnc <= pkc + 1e-9).all()), int((ok.max_room_peak_ppm_cautious > out_c * 1.001).sum())))
        r = (pkc + 0.1) / (allpk + 0.1)
        print("room peak cautious/central: p10 %.2f  median %.2f  p90 %.2f  share cautious < central/2: %.1f %%"
              % (np.quantile(r, .1), np.median(r), np.quantile(r, .9), 100 * (r < 0.5).mean()))
        pc = ok.max_room_peak_ppm_cautious
        print("max-room peak ppm CAUTIOUS: p10 %.1f p25 %.1f median %.1f p75 %.1f p90 %.1f max %.0f; > 35 ppm %.0f %%"
              % tuple([pc.quantile(q) for q in (.1, .25, .5, .75, .9)] + [pc.max(), 100 * (pc > 35).mean()]))
    if ok.indoor_c.nunique() > 1:
        dt = pd.cut(ok.indoor_c - ok.temp_c, [-3, 0, 4, 10, 20, 33])
        print("median max-room peak by indoor - outdoor (C):",
              ok.groupby(dt, observed=True).max_room_peak_ppm.median().round(1).to_dict())
        print("median house ACH by indoor - outdoor (C):", ok.groupby(dt, observed=True).house_ach.median().round(2).to_dict())
    print("house ACH by house (median):")
    print(ok.groupby("house_name").house_ach.median().round(2).to_string())
    p = ok.max_room_peak_ppm
    print("max-room peak ppm (1 kg/h): min %.2f p10 %.1f p25 %.1f median %.1f p75 %.1f p90 %.1f max %.0f"
          % tuple([p.min()] + [p.quantile(q) for q in (.1, .25, .5, .75, .9)] + [p.max()]))
    print("share of cases with max-room peak > 35 ppm (1 kg/h): %.0f %%" % (100 * (p > 35).mean()))
    bins = pd.cut(ok.distance_m, [0.9, 2, 4, 7, 14, 20])
    print("median max-room peak by distance:", ok.groupby(bins, observed=True).max_room_peak_ppm.median().round(1).to_dict())
    if "max_room_peak_ppm_cautious" in ok:
        print("  ... CAUTIOUS:", ok.groupby(bins, observed=True).max_room_peak_ppm_cautious.median().round(1).to_dict())
    bins = pd.cut(ok.wind_speed, [0.0, 0.5, 1, 2, 5, 10])
    print("median max-room peak by wind:", ok.groupby(bins, observed=True).max_room_peak_ppm.median().round(1).to_dict())
    if "max_room_peak_ppm_cautious" in ok:
        print("  ... CAUTIOUS:", ok.groupby(bins, observed=True).max_room_peak_ppm_cautious.median().round(1).to_dict())
    print("median by n_windows:", ok.groupby("n_windows").max_room_peak_ppm.median().round(1).to_dict())
    ex = "exhaust_mode" if "exhaust_mode" in ok else "exhaust"     # v2: 'random' = any direction
    print("median by exhaust:", ok.groupby(ex).max_room_peak_ppm.median().round(1).to_dict())
    print("run time per case: mean %.3f s, max %.3f s" % (ok.run_s.mean(), ok.run_s.max()))
    if "base_house" in ok:   # v2 sweeps
        print("median max-room peak by base house:", ok.groupby("base_house").max_room_peak_ppm.median().round(1).to_dict())
        print("median max-room peak by wind slice:", ok.groupby("wind_slice").max_room_peak_ppm.median().round(1).to_dict())
        print("median house ACH by wind slice:", ok.groupby("wind_slice").house_ach.median().round(2).to_dict())
        st = pd.cut(ok.sx * ok.sy, [0.29, 0.45, 0.64, 0.8, 0.95, 1.05, 1.2, 1.6])
        print("median house ACH by plan-area stretch sx*sy:", ok.groupby(st, observed=True).house_ach.median().round(2).to_dict())
        print("cases per variant: mirror", ok.mirror.value_counts().to_dict(), " rot90", ok.rot90.value_counts().sort_index().to_dict())
        print("median house ACH by base house:", ok.groupby("base_house").house_ach.median().round(2).to_dict())
        kinds = pd.Series([k for l in ok.win_kind for k in l])
        print("open windows/doors:", kinds.value_counts().to_dict())
        print("cases by number of open windows/doors:", ok.n_windows.value_counts().sort_index().to_dict())
        print("wind: exactly 0 m/s in %d cases; calm slice (<0.5 m/s) %d; min %.3f max %.2f"
              % (int((ok.wind_speed == 0).sum()), int((ok.wind_speed < 0.5).sum()), ok.wind_speed.min(), ok.wind_speed.max()))
        if (ok.wind_speed == 0).any():
            print("  median house ACH at 0 m/s: %.3f (min %.3f), median max-room peak %.1f ppm"
                  % (ok[ok.wind_speed == 0].house_ach.median(), ok[ok.wind_speed == 0].house_ach.min(),
                     ok[ok.wind_speed == 0].max_room_peak_ppm.median()))
        print("stretch sx: min %.3f max %.3f; plan-area factor sx*sy: min %.3f" % (ok.sx.min(), ok.sx.max(), (ok.sx * ok.sy).min()))


def check_rooms(path):
    """Checks on a per-room feature table (features.py output)."""
    t = pd.read_parquet(path)
    f = [c for c in t.columns if c.startswith("f_")]
    print("%s: %d rows, %d cases, %d features" % (path, len(t), t.case_id.nunique(), len(f)))
    ys = [c for c in ("y_peak_ppm", "y_mean_ppm", "y_peak_ppm_cautious", "y_mean_ppm_cautious") if c in t]
    vals = t[f + ys].to_numpy(float)
    bad_mean = int((t.y_mean_ppm > t.y_peak_ppm + 1e-9).sum())
    if "y_peak_ppm_cautious" in t:
        bad_mean += int((t.y_mean_ppm_cautious > t.y_peak_ppm_cautious + 1e-9).sum())
    print("targets: %s" % ys)
    print("NaN %d  inf %d  negative targets %d  mean>peak %d"
          % (np.isnan(vals).sum(), np.isinf(vals).sum(), int((t[ys] < -1e-9).sum().sum()), bad_mean))
    print("feature ranges (min / median / max):")
    print(t[f].describe(percentiles=[.5]).T[["min", "50%", "max"]].round(3).to_string())
    rho = t[f + ["y_peak_ppm"]].corr(method="spearman")["y_peak_ppm"].drop("y_peak_ppm")
    print("Spearman correlation of each feature with y_peak_ppm (strongest first):")
    print(rho.reindex(rho.abs().sort_values(ascending=False).index).round(3).to_string())
    b = pd.cut(t.f_gen_dist_room_m, [0, 2, 4, 8, 16, 60])
    print("median room peak by generator->room distance:", t.groupby(b, observed=True).y_peak_ppm.median().round(2).to_dict())
    print("rows per base house:", t.groupby("base_house").size().to_dict())
    if "y_peak_ppm_cautious" in t:
        print("median room peak cautious by generator->room distance:",
              t.groupby(b, observed=True).y_peak_ppm_cautious.median().round(2).to_dict())
    if "merge_id" in t:
        check_merges(t)


def check_merges(t):
    """v4 room-merge augmentation: every merged version of a case must keep the same worst room
    (same highest peak, for every label set), and the merge columns must agree with the features."""
    print("== merge augmentation")
    print("rows by merge kind:", t.merge_kind.value_counts().to_dict())
    lists = t.groupby(["case_id", "merge_id"]).agg(n=("n_rooms_visible", "first"), rows=("room_name", "size"),
                                                   fn=("f_house_n_rooms", "first"), true=("n_rooms_true", "first"))
    print("room lists: %d (%.2f per case)" % (len(lists), len(lists) / t.case_id.nunique()))
    print("n_rooms_visible == rows in the list == f_house_n_rooms:",
          bool((lists.n == lists.rows).all() and (lists.n == lists.fn).all()))
    print("room lists by n_rooms_visible:", lists.n.value_counts().sort_index().to_dict())
    print("rows by f_house_n_rooms:", t.f_house_n_rooms.astype(int).value_counts().sort_index().to_dict())
    base = t[t.merge_id == 0]
    print("unmerged lists have n_rooms_true rooms:", bool((lists.xs(0, level="merge_id").n
                                                          == lists.xs(0, level="merge_id").true).all()))
    for y in [c for c in ("y_peak_ppm", "y_peak_ppm_cautious", "y_peak_ppm_upper") if c in t]:
        w = t.groupby(["case_id", "merge_id"])[y].max()
        w0 = base.groupby("case_id")[y].max()
        d = (w - w0.reindex(w.index.get_level_values(0)).to_numpy()).abs()
        print("worst-room %s: largest |merged - unmerged| over %d room lists = %.3g" % (y, len(w), d.max()))
    for pkc, mnc in (("y_peak_ppm", "y_mean_ppm"), ("y_peak_ppm_cautious", "y_mean_ppm_cautious"),
                     ("y_peak_ppm_upper", "y_mean_ppm_upper")):
        if pkc in t:
            print("%s <= %s in every row: %s" % (mnc, pkc, bool((t[mnc] <= t[pkc] + 1e-9).all())))
    if "y_peak_ppm_cautious" in t:
        print("upper = max(central, cautious) in every row:",
              bool(np.allclose(t.y_peak_ppm_upper, np.maximum(t.y_peak_ppm, t.y_peak_ppm_cautious))
                   and np.allclose(t.y_mean_ppm_upper, np.maximum(t.y_mean_ppm, t.y_mean_ppm_cautious))))
    m = t[t.n_members > 1]
    print("merged rooms: %d rows; members per merged room: median %d, max %d" %
          (len(m), int(m.n_members.median()) if len(m) else 0, int(m.n_members.max()) if len(m) else 0))
    print("house volume (m3) by merge kind, min/median:",
          t.groupby("merge_kind", observed=True).f_house_volume_m3.agg(["min", "median"]).round(1).to_dict("index"))
    print("house ext wall (m) by merge kind, min/median:",
          t.groupby("merge_kind", observed=True).f_house_ext_wall_len_m.agg(["min", "median"]).round(1).to_dict("index"))


# ------------------------------------------------------------------ do the app's inputs fall inside the training ranges?
def coverage(json_path, parity_files=None, n_spots=24):
    """
    Feature ranges of a training table (rooms_<name>.json, "feature_ranges") against what the app
    computes for
      * the app's demo house (HouseModel.demo, 5 rooms, 15 x 9.8 m) over a grid of generator spots
        (0.9 - 20 m from the outline, all around), winds 0 - 10 m/s from 8 directions, -10..35 C
        outdoors (default indoor), leak factor 0.7 - 1.8 (the app's YearBuilt range) and 0, 1, 3
        or 6 open windows/doors, and
      * every case of the parity files (their "expected.features", computed the app's way).
    Prints, per feature, how many of these rows fall outside [min, max] of the training table.
    """
    import itertools
    import json
    import math
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "ios", "parity")))
    import features
    import importlib
    app = importlib.import_module("make_parity_cases")
    if not hasattr(app, "demo_house"):          # got pipeline/make_parity_cases.py: load the app twin by path
        import importlib.util
        spec = importlib.util.spec_from_file_location("app_twin", os.path.join(
            os.path.dirname(os.path.abspath(__file__)), "..", "ios", "parity", "make_parity_cases.py"))
        app = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(app)
    meta = json.load(open(json_path))
    rng_ = meta["feature_ranges"]
    names = features.FEATURES
    lo = np.array([rng_[f]["min"] for f in names])
    hi = np.array([rng_[f]["max"] for f in names])
    # where the table lists the limits the sweep SAMPLED over (design_ranges, v4), use them: the
    # observed min/max can sit a hair inside (wind 9.999 instead of 10)
    for f, (dlo, dhi) in (meta.get("design_ranges") or {}).items():
        j = names.index(f)
        if dlo is not None:
            lo[j] = min(lo[j], dlo)
        if dhi is not None:
            hi[j] = max(hi[j], dhi)

    def report(title, rows, labels=None):
        X = np.asarray(rows, float)
        out = (X < lo - 1e-9) | (X > hi + 1e-9)
        print("%s: %d rooms, %d with ANY feature out of range (%.1f %%)" % (title, len(X), int(out.any(axis=1).sum()),
                                                                          100.0 * out.any(axis=1).mean()))
        for j in np.where(out.any(axis=0))[0]:
            col = X[:, j]
            print("   %-28s out %6d (%.1f %%)  app values %.3g..%.3g  training %.3g..%.3g"
                  % (names[j], int(out[:, j].sum()), 100.0 * out[:, j].mean(), col.min(), col.max(), lo[j], hi[j]))
        if labels is not None and out.any():
            bad = sorted(set(labels[i] for i in np.where(out.any(axis=1))[0]))
            print("   cases with an out-of-range room:", bad[:12], "..." if len(bad) > 12 else "")
        return out

    # ---- the demo house
    house = app.demo_house()
    rooms, _, rect = app.app_inputs(house)
    x0, x1, y0, y1 = rect
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    rows = []
    rows_by_nopen = {}
    for k_open in (0, 1, 3, 6):
        h = app.demo_house()
        for j, o in enumerate(h["openings"]):
            o["isOpen"] = j < k_open
            o["openArea"] = (0.9 * 2.0 * 0.5) if o["kind"] == "door" else 0.15
        a_rooms, a_wins, a_rect = app.app_inputs(h)
        for d, ang, ws, wd, tc, lf in itertools.product(
                (0.9, 2.0, 4.6, 9.0, 20.0), range(0, 360, 360 // n_spots * 3), (0.0, 0.3, 2.0, 6.0, 10.0),
                (0, 90, 225), (-10.0, 5.0, 22.0, 35.0), (0.7, 1.8)):
            # generator d metres from the outline, in direction ang from the house centre
            a = math.radians(ang)
            dx, dy = math.sin(a), math.cos(a)
            t_lo, t_hi = 0.0, 50.0
            for _ in range(60):
                m = (t_lo + t_hi) / 2
                px, py = cx + dx * m, cy + dy * m
                dist = math.hypot(max(x0 - px, 0, px - x1), max(y0 - py, 0, py - y1))
                t_lo, t_hi = (m, t_hi) if dist < d else (t_lo, m)
            gx, gy = cx + dx * t_hi, cy + dy * t_hi
            exh = (math.degrees(math.atan2(cx - gx, cy - gy)) + 180.0) % 360      # exhaust pointing away
            fr = features.case_features(a_rooms, gx, gy, exh, ws, wd, tc, lf, a_wins, a_rect)
            rr = [[r[n] for n in names] for r in fr]
            rows += rr
            rows_by_nopen.setdefault(k_open, []).extend(rr)
    print("== coverage of %s" % json_path)
    report("demo house (all settings)", rows)
    for k_open, rr in rows_by_nopen.items():
        report("   demo house, %d open" % k_open, rr)
    # ---- parity cases
    for pf in parity_files or []:
        if not os.path.exists(pf):
            continue
        doc = json.load(open(pf))
        rows, labels = [], []
        for c in doc.get("houseCases", doc.get("cases", [])):
            exp = c.get("expected", {})
            for r in exp.get("features", []):
                rows.append(r)
                labels.append(c.get("name", "?"))
        if rows:
            report("parity file %s" % os.path.relpath(pf), rows, labels)


def distance_probe(n, seed=99, dists=(1.0, 1.5, 2.0, 3.0, 4.5, 7.0, 10.0, 15.0, 20.0), v4=False):
    """Move only the generator distance; count rooms whose CO goes UP as it moves away.
    v4=True: situations drawn like the v4 sweep (small houses, wind from 0, up to 6 open)."""
    import sys
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import sweep
    cases = sweep.make_cases_v4(n, seed) if v4 else sweep.make_cases_v3(n, seed)
    import plume
    jobs = [(dict(c, distance_m=d, case_id=c["case_id"] * 100 + k), None, {"cautious": plume.CAUTIOUS})
            for c in cases for k, d in enumerate(dists)]
    from multiprocessing import Pool
    with Pool(4, initializer=sweep._quiet) as pool:
        res = pool.map(sweep.run_one, jobs, chunksize=8)
    res = pd.DataFrame(res)
    res["base_id"] = res.case_id // 100
    for col in ("room_peak_ppm", "room_peak_ppm_cautious"):
        print("== labels:", col)
        _probe_report(res, col, dists, n)
    return res


def _probe_report(res, col, dists, n):
    nrooms = rises = big = 0
    examples = []
    for cid, g in res.groupby("base_id"):
        g = g.sort_values("distance_m")
        pk = np.array(g[col].tolist())                   # distances x rooms
        for j, name in enumerate(g.room_names.iloc[0]):
            y = pk[:, j]
            nrooms += 1
            # a "rise": CO at a farther distance is >20 % and >1 ppm above CO at any closer one
            run_max = np.maximum.accumulate(y)
            jump = y[1:] - run_max[:-1]
            if (jump > np.maximum(1.0, 0.2 * run_max[:-1])).any():
                rises += 1
                k = int(np.argmax(jump))
                big += y.max() > 35
                r0 = g.iloc[0]
                examples.append({"house": r0.house_name, "room": name, "wind": round(r0.wind_speed, 2),
                                 "slice": r0.wind_slice, "exhaust": r0.exhaust_mode,
                                 "from_d": dists[k], "to_d": dists[k + 1],
                                 "ppm_before": round(run_max[k], 1), "ppm_after": round(y[k + 1], 1),
                                 "n_windows": int(r0.n_windows)})
    print("distance probe: %d situations x %d distances, %d room curves" % (n, len(dists), nrooms))
    print("rooms where CO RISES as the generator moves away (>20 %% and >1 ppm): %d (%.1f %%), "
          "%d of them reach >35 ppm somewhere" % (rises, 100.0 * rises / max(nrooms, 1), big))
    med = res.groupby("distance_m")[col].apply(lambda v: float(np.median([max(x) for x in v])))
    print("median max-room peak vs distance:", med.round(1).to_dict())
    if examples:
        ex = pd.DataFrame(examples)
        print("where the rises happen (counts):")
        print("  by wind slice:", ex.slice.value_counts().to_dict())
        print("  by exhaust:", ex.exhaust.value_counts().to_dict())
        print("  by first distance of the rise:", ex.from_d.value_counts().sort_index().to_dict())
        print(ex.sort_values("ppm_after", ascending=False).head(12).to_string(index=False))


def mass_balance(n, seed=7, v4=False):
    """Re-run n random v3 cases with CO bookkeeping (in - out - stored = 0) for both tracers,
    and check that the second (cautious) tracer equals a separate cautious-only run."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import sweep
    from multiprocessing import Pool
    cases = sweep.make_cases_v4(n, seed) if v4 else sweep.make_cases_v3(n, seed)
    with Pool(4, initializer=sweep._quiet) as pool:
        res = pool.map(_mb_one, cases, chunksize=2)
    errs = [abs(e) for r in res for e in r[0]]
    print("mass balance over %d cases x 2 tracers: max |in - out - stored| = %.2e of the CO that came in "
          "(median %.1e)" % (n, max(errs), float(np.median(errs))))
    d = [r[1] for r in res if r[1] is not None]
    print("cautious tracer vs separate cautious-only run (%d cases): max relative difference %.1e" % (len(d), max(d)))


def _mb_one(case):
    import plume
    import run_contam as rc
    import sweep
    c, key = sweep._use_variant(case)
    try:
        r = rc.run_case(c, extra_plumes={"cautious": plume.CAUTIOUS}, mass_balance=True)
        errs = [v["error_frac"] for v in r["mass_balance"].values()]
        diff = None
        if case["case_id"] % 5 == 0:
            alone = rc.run_case(c, plume_params=plume.CAUTIOUS)
            diff = max(abs(alone["rooms"][nm]["peak"] - r["extra"]["cautious"]["rooms"][nm]["peak"])
                       / max(alone["rooms"][nm]["peak"], 1e-12) for nm in r["room_names"])
    finally:
        rc._HOUSE_CACHE.pop(key, None)
    return errs, diff


if __name__ == "__main__":
    args = sys.argv[1:]
    v4 = "--v4" in args                     # draw the situations like the v4 sweep
    args = [a for a in args if a != "--v4"]
    if args and args[0] == "--massbalance":
        mass_balance(int(args[1]) if len(args) > 1 else 40, v4=v4)
    elif args and args[0] == "--probe":
        distance_probe(int(args[1]) if len(args) > 1 else 200, v4=v4)
    elif args and args[0] == "--coverage":
        here = os.path.dirname(os.path.abspath(__file__))
        coverage(args[1], [os.path.join(here, "..", "model", "parity_cases.json"),
                           os.path.join(here, "..", "ios", "parity", "parity_cases.json")] + args[2:])
    elif args and args[0] == "--rooms":
        for f in args[1:]:
            check_rooms(f)
            print()
    else:
        for f in args:
            main(f)
            print()
