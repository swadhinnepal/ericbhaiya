"""
r3_hp.py - brief hyperparameter re-check on a table (round 1's settings were reused in rounds 2 and 3).
Plain leave-one-house-out (6 outer fits per setting) on a fixed random half of the generator spots of every
house (all their merged versions kept together), scored by the mean over houses of the log10 RMSE (every
house counts the same, as in round 1's search), median error and worst-room Spearman on unmerged rooms.
This is a development check on the same 6 houses, not a nested search.
"""
import argparse, json, os, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numpy as np, pandas as pd
import genspot_common as gc
import calibrate as cal

CONFIGS = {
    "round1 (shipped)": (dict(cal.FIXED_PARAMS), cal.N_TREES),
    "lr 0.05": (dict(cal.FIXED_PARAMS, learning_rate=0.05), cal.N_TREES),
    "mcw 10, col 0.8, 500 trees": (dict(cal.FIXED_PARAMS, min_child_weight=10, colsample_bytree=0.8), 500),
    "depth 6, lr 0.05, lambda 10, 500 trees": (dict(cal.FIXED_PARAMS, max_depth=6, learning_rate=0.05,
                                                     min_child_weight=3, colsample_bytree=0.8, reg_lambda=10.0), 500),
}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--table", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--frac", type=float, default=0.5)
    a = ap.parse_args()
    df, feats = gc.load_table(a.table)
    rng = np.random.default_rng(11)
    cases = df["case_id"].unique()
    keep = set(rng.choice(cases, int(len(cases) * a.frac), replace=False))
    df = df[df["case_id"].isin(keep)].reset_index(drop=True)
    X = df[feats].to_numpy(np.float32)
    y = gc.to_log(df["y_peak_ppm"].to_numpy())
    mono, _ = gc.monotone_vector(feats)
    hv = df["base_house"].to_numpy()
    m0 = (df["merge_id"] == 0).to_numpy() if "merge_id" in df.columns else np.ones(len(df), bool)
    res = {}
    for name, (p, nt) in CONFIGS.items():
        t0 = time.time()
        pred = np.full(len(df), np.nan)
        per_house = {}
        for h in sorted(set(hv)):
            te = hv == h
            m = gc.make_model(p, nt, mono)
            m.fit(X[~te], y[~te])
            pred[te] = m.predict(X[te])
            per_house[h] = float(np.sqrt(np.mean((pred[te] - y[te]) ** 2)))
        acc = gc.accuracy_metrics(df["y_peak_ppm"].to_numpy()[m0], pred[m0])
        sp = pd.DataFrame({"c": df["case_id"][m0], "t": y[m0], "p": pred[m0]}).groupby("c").max()
        res[name] = {"params": p, "n_trees": nt, "mean_house_rmse_log10": float(np.mean(list(per_house.values()))),
                     "per_house_rmse": per_house, "median_factor_unmerged": acc["median_factor"],
                     "spearman_rooms_unmerged": acc["spearman"], "spearman_spots_unmerged": gc.spearman(sp.t, sp.p),
                     "seconds": round(time.time() - t0)}
        print("%-40s house-RMSE %.4f  median x%.3f  spearman rooms %.3f spots %.3f  (%d s)" % (
            name, res[name]["mean_house_rmse_log10"], acc["median_factor"], acc["spearman"],
            res[name]["spearman_spots_unmerged"], res[name]["seconds"]), flush=True)
        json.dump(res, open(a.out, "w"), indent=1)


if __name__ == "__main__":
    main()
