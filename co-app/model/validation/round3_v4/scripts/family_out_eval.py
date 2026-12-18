"""Leave-FAMILY-out test of the round-3 (v4) model and the shipping three-level rule.
Results are written up in ../family_out.md.

Why: DH-A_(1)/DH-A_(2) and DH-B_(1)/DH-B_(2) are sibling plans. In leave-one-house-out, a held-out DH-A_(1) still has
its sibling DH-A_(2) in training. Here the whole family is held out together:
  fold DH-A: train on DH-B_(1), DH-B_(2), DH-C_(1), MH-A_(1); test DH-A_(1) + DH-A_(2)
  fold DH-B: train on DH-A_(1), DH-A_(2), DH-C_(1), MH-A_(1); test DH-B_(1) + DH-B_(2)
DH-C_(1) and MH-A_(1) are single-member families, so their leave-one-house-out results already are leave-family-out.

Same procedure as the shipped round-3 model (calibrate.FIXED_PARAMS, 377 trees, hist, monotone constraints from
genspot_common, target log10(y_peak_ppm + 0.05), every row of rooms_v4 incl. merged versions; identical to the
saved nested leave-one-house-out run, which is checked first by refitting one LOHO outer model).

m9 (from the training houses only, as in the published nested procedure; calibrate.margin, alpha 0.001, pooled,
upper truth, spots >= 6.1 m, every merged version):
  inner-LOHO (primary, mirrors the published "pair" models): each of the 4 training houses is predicted by a model
             trained on the other 3 training houses.
  inner-LOFO (stricter): each training house is predicted by a model that also lacks its sibling
             (DH-B_(1) and DH-B_(2) by a model trained on DH-C_(1) + MH-A_(1) only, etc.).
  app      : the shipped constants (1 kg/h 67.774, any other rate 132.271). NOT held-out: they were sized on all 6
             houses' leave-one-house-out predictions, which include the held-out family.
At 3 kg/h the nested versions use the larger of the fold's m9(1) and m9(0.15), as the app's "largest" rule does.

Rule (CoreMLPredictor.spotLevel): RED d < 0.9144 m or p*q >= 9; GREEN d >= 6.1 and p*q*m9 < 9 and range policy
passes (ranges from the 4 training houses, all versions, tolerance 1e-4 x range) and wind <= 10 m/s; else YELLOW.
Truth: worst room y_peak_ppm_upper x q. Scored on unmerged spots (merge_id 0).

Run:  /home/user/pv/bin/python -I family_out_eval.py      (~10-25 min on 4 CPUs; models cached in /tmp/family_out)
"""
import json
import os
import sys
import time

sys.dont_write_bytecode = True

import numpy as np
import pandas as pd

HERE = os.path.dirname(os.path.abspath(__file__))
R3 = os.path.abspath(os.path.join(HERE, ".."))
MODEL = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, MODEL)
import genspot_common as gc  # noqa: E402  (read-only)
import calibrate as cal  # noqa: E402  (read-only)

CACHE = "/tmp/family_out/cache"
OUT_SPOTS = os.path.join(R3, "predictions", "family_out_spots.parquet")
OUT_JSON = os.path.join(R3, "family_out.json")
FO = json.load(open(os.path.join(MODEL, "feature_order.json")))
POL = FO["range_policy"]["features"]
TOL = FO["range_policy"]["tolerance_fraction_of_range"]
APP_M9 = {1.0: 67.774, 0.15: 132.271}
RED_DIST, CPSC, PPM9, WIND_MAX = 0.9144, 6.1, 9.0, 10.0
QS = (1.0, 3.0)
FAMILY = {"DH-A_(1)_23.prj": "DH-A", "DH-A_(2)_23.prj": "DH-A", "DH-B_(1)_23.prj": "DH-B",
          "DH-B_(2)_23.prj": "DH-B", "DH-C_(1)_23.prj": "DH-C", "MH-A_(1)_23.prj": "MH-A"}
T0 = time.time()


def log(*a):
    print("[%4.0fs]" % (time.time() - T0), *a, flush=True)


def main():
    os.makedirs(CACHE, exist_ok=True)
    df, feats = gc.load_table(FO["table"])
    assert feats == FO["features"], "feature order differs from feature_order.json"
    hv = df["base_house"].to_numpy()
    houses = sorted(np.unique(hv))
    assert houses == sorted(FAMILY)
    X = df[feats].to_numpy(np.float32)
    y = gc.to_log(df["y_peak_ppm"].to_numpy())
    mono, _ = gc.monotone_vector(feats)
    assert dict((f, m) for f, m in zip(feats, mono) if m) == FO["monotone_constraints"]
    log("table", len(df), "rows")

    def model_pred(train_houses, pred_mask):
        """log10 predictions for pred_mask rows by a model trained on exactly train_houses (cached)."""
        tag = "train_" + "".join(str(houses.index(h)) for h in sorted(train_houses))
        fn = os.path.join(CACHE, tag + ".json")
        import xgboost as xgb
        if os.path.exists(fn):
            m = xgb.XGBRegressor()
            m.load_model(fn)
        else:
            tr = np.isin(hv, list(train_houses))
            assert not (tr & pred_mask).any(), "training rows overlap predicted rows"
            m = gc.make_model(cal.FIXED_PARAMS, cal.N_TREES, mono)
            t = time.time()
            m.fit(X[tr], y[tr])
            m.save_model(fn)
            log("fit %s (%s) rows %d, %.0f s" % (tag, ", ".join(h[:8] for h in sorted(train_houses)), tr.sum(),
                                                time.time() - t))
        return m.predict(X[pred_mask])

    # ---- Step 0: reproduce one saved leave-one-house-out outer model (same code path, same settings)
    NP = pd.read_parquet(os.path.join(R3, "predictions", "v4_xgb_nested.parquet"))
    assert len(NP) == len(df)
    chk = "DH-A_(1)_23.prj"
    te = hv == chk
    p = model_pred([h for h in houses if h != chk], te)
    diff = float(np.abs(p - NP["outer"].to_numpy()[te]).max())
    log("Step 0: refit LOHO outer for %s, max |log10 diff| vs saved v4_xgb_nested = %.2e" % (chk, diff))

    # ---- predictions: outer (family held out), inner LOHO and inner LOFO for the training houses
    P = pd.DataFrame(index=df.index)
    for c in ("fam_outer", "in_loho_A", "in_lofo_A", "in_loho_B", "in_lofo_B"):
        P[c] = np.nan
    folds = {"DH-A": ["DH-A_(1)_23.prj", "DH-A_(2)_23.prj"], "DH-B": ["DH-B_(1)_23.prj", "DH-B_(2)_23.prj"]}
    for fam, held in folds.items():
        k = fam[-1]
        T = [h for h in houses if h not in held]
        te = np.isin(hv, held)
        P.loc[te, "fam_outer"] = model_pred(T, te)
        for G in T:
            g = hv == G
            P.loc[g, "in_loho_" + k] = model_pred([h for h in T if h != G], g)
            P.loc[g, "in_lofo_" + k] = model_pred([h for h in T if FAMILY[h] != FAMILY[G]], g)
    P["loho_outer"] = NP["outer"].to_numpy()

    # ---- range-policy block per room row (ranges from the fold's training houses, every version)
    blk = np.zeros(len(df), bool)
    blk_why = {}
    for fam, held in folds.items():
        te = np.isin(hv, held)
        for f in feats:
            col = df[f].to_numpy()
            lo, hi = col[~te].min(), col[~te].max()
            tol = TOL * (hi - lo)
            x = col[te]
            hit = (POL[f]["block_lower_below"] & (x < lo - tol)) | (POL[f]["block_lower_above"] & (x > hi + tol))
            if hit.any():
                blk_why.setdefault(fam, {})[f] = int(hit.sum())
            blk[np.where(te)[0][hit]] = True
    log("range-policy blocked rows:", blk_why)

    # ---- spot table (key = merge_id|case_id, worst room)
    t = pd.DataFrame({"key": df["merge_id"].astype(str) + "|" + df["case_id"].astype(str),
                      "house": hv, "d": df["distance_m"].to_numpy(), "merge_id": df["merge_id"].to_numpy(),
                      "wind": df["f_wind_speed_ms"].to_numpy(), "blk": blk,
                      "y_peak_ppm": df["y_peak_ppm"].to_numpy(), "y_peak_ppm_upper": df["y_peak_ppm_upper"].to_numpy()})
    for c in P.columns:
        t["p_" + c] = gc.from_log(P[c].to_numpy())
    agg = {"house": "first", "d": "first", "merge_id": "first", "wind": "max", "blk": "max",
           "y_peak_ppm": "max", "y_peak_ppm_upper": "max"}
    agg.update({c: "max" for c in t.columns if c.startswith("p_")})
    S = t.groupby("key", sort=False).agg(agg)
    log("spots", len(S))

    # ---- LOHO reference for the same houses (saved v4_spots: blk_policy, p_outer, nested fold m9)
    V = pd.read_parquet(os.path.join(R3, "predictions", "v4_spots.parquet"))
    S = S.join(V[["p_outer", "blk_policy"]], how="left")
    assert S["p_outer"].notna().all()
    assert np.allclose(S["p_outer"], S["p_loho_outer"], rtol=1e-5, atol=1e-6)
    loho_m9 = {}
    vh, vd, vt = V.house.to_numpy(), V.d.to_numpy(), V.y_peak_ppm_upper.to_numpy()
    for h in houses:
        c = (vh != h) & (vd >= cal.CPSC_FLOOR_M)
        loho_m9[h] = {g: 10 ** cal.margin(vt[c], V["p_wo_" + h].to_numpy()[c], vh[c], PPM9 / g, 0.001, "pooled")
                      for g in (1.0, 0.15)}

    # ---- family m9 from the training houses only
    fam_m9 = {}
    for fam, held in folds.items():
        k = fam[-1]
        c = (~S.house.isin(held)).to_numpy() & (S.d.to_numpy() >= cal.CPSC_FLOOR_M)
        tc, hc = S.y_peak_ppm_upper.to_numpy()[c], S.house.to_numpy()[c]
        fam_m9[fam] = {}
        for ver in ("loho", "lofo"):
            pc = S["p_in_%s_%s" % (ver, k)].to_numpy()[c]
            assert np.isfinite(pc).all()
            fam_m9[fam]["inner_" + ver] = {g: 10 ** cal.margin(tc, pc, hc, PPM9 / g, 0.001, "pooled")
                                           for g in (1.0, 0.15)}
    log("family m9:", json.dumps(fam_m9, default=float))
    log("LOHO m9:", json.dumps({h[:8]: v for h, v in loho_m9.items()}, default=float))

    def m9_at(d, q):
        if abs(q - 1.0) < 1e-6:
            return max(1.0, d[1.0])
        if abs(q - 0.15) < 1e-6:
            return max(1.0, d[0.15])
        return max(1.0, max(d.values()))

    def app_m9(q):
        return APP_M9[1.0] if abs(q - 1.0) < 1e-6 else (APP_M9[0.15] if abs(q - 0.15) < 1e-6 else max(APP_M9.values()))

    def score(U, pcol, blkcol, m9, q):
        d, p = U.d.to_numpy(), U[pcol].to_numpy() * q
        red = (d < RED_DIST) | (p >= PPM9)
        green = (d >= CPSC) & (p * m9 < PPM9) & ~U[blkcol].to_numpy().astype(bool) & (U.wind.to_numpy() <= WIND_MAX)
        assert not (red & green).any()
        tr = U.y_peak_ppm_upper.to_numpy() * q
        hot = tr >= 70
        yel = ~red & ~green
        return dict(n=int(len(U)), n_ge70=int(hot.sum()),
                    red_ge70=float(100 * red[hot].mean()), yellow_ge70=float(100 * yel[hot].mean()),
                    green_ge70_n=int((green & hot).sum()), yellow_ge70_n=int((yel & hot).sum()),
                    green_share=float(100 * green.mean()), green_n=int(green.sum()),
                    green_truth_ge9=int((green & (tr >= 9)).sum()), green_truth_ge70=int((green & hot).sum()),
                    green_within_20ft=int((green & (d < 6.096)).sum()),
                    red_share=float(100 * red.mean()), yellow_share=float(100 * yel.mean()),
                    lt9_green=float(100 * green[tr < 9].mean()), n_lt9=int((tr < 9).sum()))

    U = S[S.merge_id == 0]
    assert len(U) == 50000
    res = {"step0_refit_max_abs_log10_diff": diff, "family_m9": fam_m9, "loho_m9": loho_m9,
           "range_blocked_rows": blk_why, "tables": {}, "accuracy": {}}
    for fam, held in folds.items():
        for scope in [fam] + held:
            hs = held if scope == fam else [scope]
            u = U[U.house.isin(hs)]
            for q in QS:
                row = {}
                for ver in ("inner_loho", "inner_lofo"):
                    row["family-out, m9 " + ver] = score(u, "p_fam_outer", "blk", m9_at(fam_m9[fam][ver], q), q)
                row["family-out, app m9"] = score(u, "p_fam_outer", "blk", app_m9(q), q)
                m9v = np.concatenate([np.full((u.house == h).sum(), m9_at(loho_m9[h], q)) for h in hs])
                u2 = pd.concat([u[u.house == h] for h in hs])
                row["LOHO, nested m9"] = score(u2, "p_outer", "blk_policy", m9v, q)
                row["LOHO, app m9"] = score(u, "p_outer", "blk_policy", app_m9(q), q)
                res["tables"]["%s|%g" % (scope, q)] = row
        # accuracy, room rows of the held-out family (every version) and unmerged spots
        te = np.isin(hv, held)
        ytrue = df["y_peak_ppm"].to_numpy()[te]
        for nm, col in (("family-out", "fam_outer"), ("LOHO", "loho_outer")):
            a = gc.accuracy_metrics(ytrue, P[col].to_numpy()[te])
            u = U[U.house.isin(held)]
            a["spot_spearman_unmerged"] = gc.spearman(np.log10(u.y_peak_ppm + 0.05), np.log10(u["p_" + col] + 0.05))
            a["spot_median_ratio_pred_over_truth_unmerged"] = float(np.median((u["p_" + col] + 0.05) / (u.y_peak_ppm + 0.05)))
            res["accuracy"]["%s|%s" % (fam, nm)] = a

    # ---- print
    for k, row in res["tables"].items():
        print("\n== %s kg/h" % k.replace("|", " @ "))
        for nm, r in row.items():
            print("  %-30s n=%5d >=70: n=%5d red %5.1f%% yel %4.1f%% (%d) green %d | green share %5.2f%% (%d) "
                  "green truth>=9 %d >=70 %d within20ft %d" % (
                      nm, r["n"], r["n_ge70"], r["red_ge70"], r["yellow_ge70"], r["yellow_ge70_n"], r["green_ge70_n"],
                      r["green_share"], r["green_n"], r["green_truth_ge9"], r["green_truth_ge70"], r["green_within_20ft"]))
    print("\naccuracy (room rows of the held-out family, every version; log10(ppm+0.05) at 1 kg/h):")
    for k, a in res["accuracy"].items():
        print("  %-18s rmse %.3f bias %+.3f median factor x%.2f p90 x%.2f spearman rooms %.3f spots %.3f "
              "median spot pred/truth %.2f" % (k, a["rmse_log10"], a["bias_log10"], a["median_factor"], a["p90_factor"],
                                               a["spearman"], a["spot_spearman_unmerged"],
                                               a["spot_median_ratio_pred_over_truth_unmerged"]))
    res["runtime_s"] = time.time() - T0
    json.dump(res, open(OUT_JSON, "w"), indent=1, default=float)
    keep = S[S.house.isin(sum(folds.values(), []))][
        ["house", "d", "merge_id", "wind", "blk", "y_peak_ppm", "y_peak_ppm_upper", "p_fam_outer", "p_outer", "blk_policy"]]
    keep.to_parquet(OUT_SPOTS)
    log("done; wrote", OUT_JSON, OUT_SPOTS)
    return 0


if __name__ == "__main__":
    sys.exit(main())
