"""Year-built "Not sure" probe: which leak factor makes the model predict the MOST indoor CO?
Results are written up in ../leak_probe.md.

The app's year-built picker (ios/GenSpot/Model/Inputs.swift, YearBuilt.leakFactor) sets ONE model input,
f_leak_factor (RoomFeatures.swift, feature 18): Before 1960 -> 1.8, 1960-1980 -> 1.4, 1980-2000 -> 1.0 (default),
After 2000 -> 0.7. Nothing else in the model's input depends on it.

Probe: a random sample of unmerged spots (rooms as CONTAM has them, merge_id 0) from rooms_v4, stratified by house.
For each spot, every room's f_leak_factor is set to each value, all other inputs kept, and the worst-room ppm at
1 kg/h is predicted
  (a) with the SHIPPED booster (model/genspot_xgb.json, = GenSpotCO.mlmodel), and
  (b) with the leave-one-house-out outer model of the spot's own house (a model that never saw that house;
      same settings as the shipped model, refit and cached in /tmp/family_out/cache).
Also a sweep over the whole training range of f_leak_factor (0.6 .. 2.0) with the shipped booster.

Run:  /home/user/pv/bin/python -I leak_probe.py
"""
import json
import os
import sys

sys.dont_write_bytecode = True

import numpy as np
import pandas as pd
import xgboost as xgb

HERE = os.path.dirname(os.path.abspath(__file__))
R3 = os.path.abspath(os.path.join(HERE, ".."))
MODEL = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, MODEL)
import genspot_common as gc  # noqa: E402  (read-only)
import calibrate as cal  # noqa: E402  (read-only)

FO = json.load(open(os.path.join(MODEL, "feature_order.json")))
FEATS = FO["features"]
CACHE = "/tmp/family_out/cache"
APP = {"Before 1960": 1.8, "1960-1980": 1.4, "1980-2000 (default)": 1.0, "After 2000": 0.7}
N_PER_HOUSE = 1000
OUT = os.path.join(R3, "leak_probe.json")


def main():
    cols = ["case_id", "merge_id", "base_house", "distance_m", "y_peak_ppm"] + FEATS
    df = pd.read_parquet(FO["table"], columns=cols)
    df = df[df.merge_id == 0].reset_index(drop=True)
    houses = sorted(df.base_house.unique())
    rng = np.random.default_rng(0)
    pick = []
    for h in houses:
        cases = np.unique(df.case_id[df.base_house == h].to_numpy())
        pick += list(rng.choice(cases, size=min(N_PER_HOUSE, len(cases)), replace=False))
    D = df[df.case_id.isin(pick)].reset_index(drop=True)
    lf = df["f_leak_factor"].to_numpy()
    rp = FO["range_policy"]["features"]["f_leak_factor"]
    out = {"n_spots": int(D.case_id.nunique()), "n_rooms": len(D),
           "training_range": [rp["min"], rp["max"]], "block_lower_below": rp["block_lower_below"],
           "block_lower_above": rp["block_lower_above"],
           "training_quantiles": {str(q): float(np.quantile(lf, q)) for q in (0, 0.05, 0.25, 0.5, 0.75, 0.95, 1)}}
    print("spots", out["n_spots"], "rooms", len(D), "f_leak_factor training range", out["training_range"],
          "quantiles", out["training_quantiles"])

    shipped = xgb.Booster()
    shipped.load_model(os.path.join(MODEL, "genspot_xgb.json"))
    mono, _ = gc.monotone_vector(FEATS)
    full, _ = gc.load_table(FO["table"])

    def loho_model(h):
        tag = "train_" + "".join(str(houses.index(x)) for x in houses if x != h)
        fn = os.path.join(CACHE, tag + ".json")
        if not os.path.exists(fn):
            os.makedirs(CACHE, exist_ok=True)
            tr = (full.base_house != h).to_numpy()
            m = gc.make_model(cal.FIXED_PARAMS, cal.N_TREES, mono)
            m.fit(full[FEATS].to_numpy(np.float32)[tr], gc.to_log(full["y_peak_ppm"].to_numpy()[tr]))
            m.save_model(fn)
            print("fit", tag, flush=True)
        b = xgb.Booster()
        b.load_model(fn)
        return b

    loho = {h: loho_model(h) for h in houses}

    def worst(values, which):
        res = {}
        for nm, v in values.items():
            X = D[FEATS].to_numpy(np.float32).copy()
            X[:, FEATS.index("f_leak_factor")] = v
            if which == "shipped":
                p = shipped.predict(xgb.DMatrix(X, feature_names=FEATS))
            else:
                p = np.empty(len(D), np.float32)
                for h in houses:
                    k = (D.base_house == h).to_numpy()
                    p[k] = loho[h].predict(xgb.DMatrix(X[k]))
            t = pd.DataFrame({"case": D.case_id.to_numpy(), "p": gc.from_log(p)})
            res[nm] = t.groupby("case").p.max()
        return pd.DataFrame(res)

    for which in ("shipped", "loho"):
        W = worst(APP, which)
        hot0 = (W["1980-2000 (default)"] * 3 >= 9).to_numpy()
        top = W.to_numpy().argmax(axis=1)
        ties = (W.to_numpy() == W.to_numpy().max(axis=1, keepdims=True)).sum(axis=1) > 1
        r = {"share_highest": {nm: float((top == i).mean()) for i, nm in enumerate(W.columns)},
             "share_highest_strict": {nm: float(((top == i) & ~ties).mean()) for i, nm in enumerate(W.columns)},
             "share_ties": float(ties.mean())}
        for nm in W.columns:
            w = W[nm].to_numpy()
            r[nm] = {"p50": float(np.quantile(w, .5)), "p90": float(np.quantile(w, .9)), "p99": float(np.quantile(w, .99)),
                     "mean": float(w.mean()), "ratio_vs_1.0_p10_p50_p90": [float(x) for x in np.quantile((w + 0.05) / (W["1980-2000 (default)"] + 0.05), [.1, .5, .9])],
                     "green_eligible_at_3kgh_pct": float(100 * (w * 3 * 132.271 < 9).mean()),
                     "red_at_3kgh_pct": float(100 * (w * 3 >= 9).mean()),
                     "red_at_1kgh_pct": float(100 * (w >= 9).mean())}
        # how often the oldest-house factor (1.8) is NOT the most cautious by a real margin (> 10 % below the max)
        mx = W.max(axis=1)
        r["share_1.8_more_than_10pct_below_max"] = float(((W["Before 1960"] + 0.05) < 0.9 * (mx + 0.05)).mean())
        r["share_1.8_more_than_10pct_below_max_hot"] = float(((W["Before 1960"] + 0.05) < 0.9 * (mx + 0.05))[hot0].mean())
        # which factor gives the highest prediction among spots that matter (worst >= 3 ppm/kg at the default)
        hot = (W["1980-2000 (default)"] * 3 >= 9).to_numpy()
        r["share_highest_hot"] = {nm: float((top[hot] == i).mean()) for i, nm in enumerate(W.columns)}
        out[which] = r
        print("\n==", which)
        print(json.dumps(r, indent=1))

    grid = np.round(np.arange(0.6, 2.0001, 0.1), 2)
    G = worst({"%.1f" % v: float(v) for v in grid}, "shipped")
    base = G["1.0"]
    sweep = {c: {"median_ratio_vs_1.0": float(np.median((G[c] + 0.05) / (base + 0.05))), "p90_ppm": float(np.quantile(G[c], .9)),
                 "p99_ppm": float(np.quantile(G[c], .99))} for c in G.columns}
    argmax = G.to_numpy().argmax(axis=1)
    sweep_share = {G.columns[i]: float((argmax == i).mean()) for i in range(len(G.columns))}
    out["sweep_shipped"] = sweep
    out["sweep_share_highest"] = sweep_share
    print("\n== sweep (shipped)")
    for c in G.columns:
        print("  %s  median ratio vs 1.0 %.3f  p90 %.2f  p99 %.2f  share highest %.3f" % (
            c, sweep[c]["median_ratio_vs_1.0"], sweep[c]["p90_ppm"], sweep[c]["p99_ppm"], sweep_share[c]))
    json.dump(out, open(OUT, "w"), indent=1)
    print("wrote", OUT)


if __name__ == "__main__":
    sys.exit(main())
