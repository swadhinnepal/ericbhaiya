"""
r3_eval.py - round 3: score nested leave-one-house-out predictions with the ONE app rule
(calibrate.app_decision, margins sized inside the training folds only), for one or more prediction
sets (e.g. baseline vs a feature ablation), with optional breakdowns of the spots by group columns
(rooms visible after merging, house size, calm wind).

  /tmp/venv/bin/python r3_eval.py --table T --pred base=/tmp/.../v3_xgb.parquet --pred drop=... --out x.json
"""
import argparse, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numpy as np, pandas as pd
import genspot_common as gc
import calibrate as cal

TRUTHS = ("y_peak_ppm", "y_peak_ppm_upper")


def spot_key(df):
    """One spot = one generator placement on one representation of a house. v4 tables may carry a
    representation id (merge level); it then becomes part of the key."""
    for c in ("spot_id", "rep_id", "merge_id"):
        if c in df.columns:
            return df[c].astype(str) + "|" + df["case_id"].astype(str)
    return df["case_id"]


RANGE_TOL = 1e-4   # a value counts as out of range only beyond min/max by more than RANGE_TOL x (max - min)


def blocked_rows(df, policy, feats, mode="policy", tol=RANGE_TOL):
    """Per room row: True if one of its features is outside the range of the TRAINING houses of its fold
    (every house except its own) on a side that blocks Lower. mode 'policy' = range_policy sides,
    'any' = any feature on any side (the app before round 3)."""
    out = np.zeros(len(df), bool)
    hv = df["base_house"].to_numpy()
    why = {}
    for h in np.unique(hv):
        te = hv == h
        for f in feats:
            col = df[f].to_numpy()
            lo, hi = col[~te].min(), col[~te].max()
            lo, hi = lo - tol * (hi - lo), hi + tol * (hi - lo)
            p = (policy or {}).get(f, {})
            b_lo = mode == "any" or p.get("block_lower_below", True)
            b_hi = mode == "any" or p.get("block_lower_above", True)
            x = col[te]
            hit = (b_lo & (x < lo)) | (b_hi & (x > hi))
            if hit.any():
                why[f] = why.get(f, 0) + int(hit.sum())
            out[np.where(te)[0][hit]] = True
    return out, why


def spot_table(df, P, group_cols=(), block=None):
    """P: DataFrame with outer, wo_<h> (log10 predictions per room). Returns one row per spot."""
    t = pd.DataFrame({"key": spot_key(df).to_numpy(), "house": df["base_house"].to_numpy(),
                      "d": df["distance_m"].to_numpy()})
    for nm, b in (block or {}).items():
        t["blk_" + nm] = b
    for c in TRUTHS:
        t[c] = df[c].to_numpy()
    for c in P.columns:
        t["p_" + c] = gc.from_log(P[c].to_numpy())
    for g in group_cols:
        t[g] = df[g].to_numpy()
    agg = {"house": "first", "d": "first"}
    agg.update({c: "max" for c in t.columns if c.startswith("p_") or c in TRUTHS})
    agg.update({g: "first" for g in group_cols})
    agg.update({c: "max" for c in t.columns if c.startswith("blk_")})
    return t.groupby("key", sort=False).agg(agg)


def evaluate(S, alpha70=0.001, alpha9=0.001, cal_truth="y_peak_ppm_upper", group_cols=()):
    ans, folds, keep = cal.nested_eval(S, "p_outer", cal_truth, alpha70, alpha9, "pooled")
    out = {"folds": folds, "overall": {}, "per_house": {}, "groups": {}}
    r20 = cal.rule_20ft(S["d"].to_numpy())
    blk = {c[4:]: S[c].to_numpy().astype(bool) for c in S.columns if c.startswith("blk_")}
    for truth in TRUTHS:
        for g in cal.GENS:
            k = "%s|%g" % (truth, g)
            out["overall"][k] = {"app": cal.summarize_answers(S, truth, ans[g], keep, g),
                                 "rule_20ft": cal.summarize_answers(S, truth, r20, keep, g)}
            for nm, b in blk.items():
                a2 = ans[g].copy()
                a2[b & (a2 == cal.LOWER)] = cal.CANT
                out["overall"][k]["app_" + nm] = cal.summarize_answers(S, truth, a2, keep, g)
                out["overall"][k]["share_spots_blocked_" + nm] = float(b.mean())
            out["per_house"][k] = {h: cal.summarize_answers(S, truth, ans[g], (S["house"] == h).to_numpy(), g)
                                   for h in sorted(S["house"].unique())}
            for gc_ in group_cols:
                vals = S[gc_].to_numpy()
                out["groups"].setdefault(gc_, {})[k] = {
                    str(v): {"app": cal.summarize_answers(S, truth, ans[g], vals == v, g),
                             "rule_20ft": cal.summarize_answers(S, truth, r20, vals == v, g)}
                    for v in pd.unique(vals)}
    return out, ans


def accuracy(df, P, S):
    a = gc.accuracy_metrics(df["y_peak_ppm"].to_numpy(), P["outer"].to_numpy())
    a["spot_spearman"] = gc.spearman(np.log10(S["y_peak_ppm"] + 0.05), np.log10(S["p_outer"] + 0.05))
    a["by_house"] = {h: gc.accuracy_metrics(df.loc[df.base_house == h, "y_peak_ppm"].to_numpy(),
                                            P.loc[df.base_house == h, "outer"].to_numpy())
                     for h in sorted(df.base_house.unique())}
    return a


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--table", required=True)
    ap.add_argument("--pred", action="append", required=True, help="name=path.parquet")
    ap.add_argument("--out", required=True)
    ap.add_argument("--groups", default="")
    ap.add_argument("--alpha", type=float, default=0.001)
    ap.add_argument("--range-policy", default="", help="range_policy.json: also score the app with the policy")
    ap.add_argument("--block-any", action="store_true", help="also score the old 'any feature out of range' block")
    a = ap.parse_args()
    df = pd.read_parquet(a.table)
    df = df[np.isfinite(df["y_peak_ppm"]) & np.isfinite(df["y_mean_ppm"])].reset_index(drop=True)
    groups = [g for g in a.groups.split(",") if g]
    res = {}
    for spec in a.pred:
        nm, path = spec.split("=", 1)
        P = pd.read_parquet(path)
        mj = path.replace(".parquet", ".json")
        feats = json.load(open(mj))["features"] if os.path.exists(mj) else [c for c in df.columns if c.startswith("f_")]
        block, why = {}, {}
        if a.range_policy:
            pol = json.load(open(a.range_policy))["features"]
            block["policy"], why["policy"] = blocked_rows(df, pol, feats, "policy")
        if a.block_any:
            block["any"], why["any"] = blocked_rows(df, None, feats, "any")
        S = spot_table(df, P, groups, block)
        r, _ = evaluate(S, a.alpha, a.alpha, group_cols=groups)
        r["accuracy"] = accuracy(df, P, S)
        r["blocked_rows_by_feature"] = why
        res[nm] = r
        o = r["overall"]
        for k in ("y_peak_ppm_upper|1", "y_peak_ppm_upper|0.15", "y_peak_ppm|1"):
          for an in [c for c in o[k] if c.startswith("app")]:
            x = o[k][an]
            print("  [%s]" % an, end="")
            print("%-12s %-22s miss70 %3d/%5d hot->Lower %d  falseHigher %6d/%6d  Lower %6d  Lower>=9 %3d" % (
                nm, k, x["miss70"], x["n_hot"], x["hot_called_lower"], x["false_higher"], x["n_cold"],
                x["n_lower"], x["lower_but_ge9"]))
        ac = r["accuracy"]
        print("%-12s median x%.3f p90 x%.2f spearman rooms %.3f spots %.3f" % (
            nm, ac["median_factor"], ac["p90_factor"], ac["spearman"], ac["spot_spearman"]), flush=True)
    json.dump(res, open(a.out, "w"), indent=1, default=float)


if __name__ == "__main__":
    main()
