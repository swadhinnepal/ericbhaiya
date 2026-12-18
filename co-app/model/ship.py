"""
ship.py - ROUND 2: train the models the app ships and write the numbers the app must use.

What it makes (in --out, normally the model/ folder):
  genspot_xgb.json            central model: best estimate of each room's peak CO (shown to the user,
                              used for ranking spots / the green-zone map)
  feature_order.json          its feature order, target transform, the DECISION block (below),
                              training ranges for the out-of-range check, and provenance
  genspot_xgb_<role>.json     (only if --decision-model is not the central model) the model whose
  feature_order_<role>.json   output drives the Lower / Can't tell / Higher answer

The DECISION block (what CoreMLPredictor.swift must do for one generator spot):
  worst  = highest predicted room peak for this generator (ppm, model output -> ppm, x kg/h)
  HIGHER if worst x m70 >= 70 ppm
  LOWER  if distance to the building outline >= 6.1 m (20 ft) AND worst x m9 < 9 ppm
  CAN'T TELL otherwise (and always when closer than 0.9 m, wind > 10 m/s, or any feature is
  outside its training range)
m70 and m9 are sized from leave-one-house-out predictions over all 6 houses (every house predicted
by a model that never saw it), so that no spot of those houses whose CONTAM worst room is >= 70
(or >= 9 ppm and >= 20 ft away) would have been missed. They are per generator size.

Run after calibrate.py (it reuses calibrate.py's cached leave-one-house-out predictions):
  /tmp/venv/bin/python ship.py --table ../data/features/rooms_v3.parquet --out . \
        --decision-model xgb_upper_q90 --decision-truth y_peak_ppm_upper
"""
import argparse
import datetime
import hashlib
import json
import os
import platform

import numpy as np
import pandas as pd

import genspot_common as gc
import calibrate as cal

ROLE_TARGET = {"xgb": ("y_peak_ppm", None), "xgb_upper": ("y_peak_ppm_upper", None),
               "xgb_upper_q90": ("y_peak_ppm_upper", 0.9), "xgb_q90": ("y_peak_ppm", 0.9)}


def shipped_margins(df, outer_log, truth_col, alpha70=0.0, alpha9=0.0):
    """Multipliers from the 6-house leave-one-house-out ('outer') predictions: at most alpha70 of the
    spots >= 70 ppm (alpha9 of the spots >= 9 ppm and >= 20 ft away) stay below the line."""
    import r3_eval
    sp = pd.DataFrame({"case_id": r3_eval.spot_key(df).to_numpy(), "t": df[truth_col].to_numpy(),
                       "p": gc.from_log(outer_log), "d": df["distance_m"].to_numpy(),
                       "house": df["base_house"].to_numpy()})
    sp = sp.groupby("case_id").agg(t=("t", "max"), p=("p", "max"), d=("d", "first"), house=("house", "first"))
    out = {"m70": {}, "m9": {}, "needed_per_house": {}}
    far = (sp["d"] >= cal.CPSC_FLOOR_M).to_numpy()
    for g in cal.GENS:
        k = "%g" % g
        t, p, h = sp["t"].to_numpy(), sp["p"].to_numpy(), sp["house"].to_numpy()
        out["m70"][k] = round(10 ** cal.margin(t, p, h, cal.HIGHER_PPM / g, alpha70, "pooled") * 1.0001, 3)
        out["m9"][k] = round(10 ** cal.margin(t[far], p[far], h[far], cal.LOWER_PPM / g, alpha9, "pooled") * 1.0001, 3)
        out["needed_per_house"][k] = {
            hh.replace("_23.prj", ""): {
                "m70": round(10 ** cal.margin(t[h == hh], p[h == hh], h[h == hh], cal.HIGHER_PPM / g, 0, "pooled"), 2),
                "m9": round(10 ** cal.margin(t[far & (h == hh)], p[far & (h == hh)], h[far & (h == hh)],
                                             cal.LOWER_PPM / g, 0, "pooled"), 2)}
            for hh in np.unique(h)}
    return out


def fit_full(df, features, target_col, q_alpha):
    X = df[features].to_numpy(dtype=np.float32)
    y = gc.to_log(df[target_col].to_numpy())
    mono, applied = gc.monotone_vector(features)
    if q_alpha is None:
        m = gc.make_model(cal.FIXED_PARAMS, cal.N_TREES, mono)
    else:
        m = gc.make_model(cal.FIXED_PARAMS, cal.N_TREES, mono, objective="reg:quantileerror", alpha=q_alpha)
    m.fit(X, y)
    train_rmse = float(np.sqrt(np.mean((m.predict(X) - y) ** 2)))
    return m, applied, train_rmse


def sha16(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()[:16]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--table", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--cache", default="/tmp/genspot_r2/cache")
    ap.add_argument("--tag", default="v3")
    ap.add_argument("--decision-model", default="xgb")
    ap.add_argument("--decision-truth", default="y_peak_ppm_upper")
    ap.add_argument("--alpha70", type=float, default=0.0)
    ap.add_argument("--alpha9", type=float, default=0.0)
    ap.add_argument("--results", default=None, help="calibrate.py round2_results.json (summary copied in)")
    ap.add_argument("--r3-results", default=None, help="r3_eval.py json: headline copied into decision.nested_loho_result")
    ap.add_argument("--range-policy", default=None, help="range_policy.json (round 3): which side of each feature blocks Lower")
    ap.add_argument("--version-note", default="")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    df, features = gc.load_table(a.table)
    tj = json.load(open(os.path.splitext(a.table)[0] + ".json"))
    roles = ["xgb"] + ([a.decision_model] if a.decision_model != "xgb" else [])
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    # margins (sized on the 6-house leave-one-house-out predictions of the decision model)
    outer = pd.read_parquet(os.path.join(a.cache, "%s_%s.parquet" % (a.tag, a.decision_model)))["outer"].to_numpy()
    dec = shipped_margins(df, outer, a.decision_truth, a.alpha70, a.alpha9)
    # fallback margins for an app that only loads the central model (central predictions, same truth)
    outer_c = pd.read_parquet(os.path.join(a.cache, "%s_xgb.parquet" % a.tag))["outer"].to_numpy()
    dec_central = shipped_margins(df, outer_c, a.decision_truth, a.alpha70, a.alpha9)
    summary = None
    if a.results and os.path.exists(a.results):
        r = json.load(open(a.results))
        summary = {k: {"app": v["app"], "rule_20ft": v["rule_20ft"]} for k, v in r["headline"].items()}
    if a.r3_results and os.path.exists(a.r3_results):
        r = json.load(open(a.r3_results))
        if "overall" not in r:
            r = r.get("xgb", r[list(r)[0]])
        summary = {"all_versions(every merge level)": {
                       k: {"app": v["app"], "app_with_range_policy": v.get("app_policy"), "rule_20ft": v["rule_20ft"]}
                       for k, v in r["overall"].items()}}
        if "tables" in r:
            summary["confusion_tables(truth|kg_per_h|room_list|rule)"] = r["tables"]
            summary["confusion_layout"] = "cm[truth_class][answer]; truth classes <9, 9-70, >=70 ppm; answers Lower, Can't tell, Higher"
    policy = json.load(open(a.range_policy)) if a.range_policy else None

    for role in roles:
        target_col, q_alpha = ROLE_TARGET[role]
        m, applied, train_rmse = fit_full(df, features, target_col, q_alpha)
        suffix = "" if role == "xgb" else "_" + role.replace("xgb_", "")
        mpath = os.path.join(a.out, "genspot_xgb%s.json" % suffix)
        m.save_model(mpath)
        is_decision = role == a.decision_model
        use = dec if is_decision else dec_central
        decision = {
            "rule": ("worst = max over rooms of ppm(model output) x kg_per_h for ONE generator spot; "
                     "HIGHER if distance_to_outline_m < 0.9 (too close, by rule) or worst*m70 >= 70 (also when a "
                     "feature is out of range); else LOWER only if distance_to_outline_m >= 6.1 and worst*m9 < 9 "
                     "and wind <= 10 m/s and no room has a feature outside feature_ranges on a side that "
                     "range_policy marks block_lower; else CANT_TELL. Out of range never blocks Higher. "
                     "Never call anything 'safe'. No per-room multiplier." if policy else
                     "worst = max over rooms of ppm(model output) x kg_per_h for ONE generator spot; "
                     "HIGHER if worst*m70 >= 70; else LOWER if distance_to_outline_m >= 6.1 and worst*m9 < 9; "
                     "else CANT_TELL. Always CANT_TELL if distance_to_outline_m < 0.9, wind > 10 m/s, or any "
                     "feature outside feature_ranges [min, max]. Never call anything 'safe'. No per-room multiplier."),
            "decision_model_file": "GenSpotCO%s.mlmodel" % ("" if a.decision_model == "xgb" else
                                                           "_" + a.decision_model.replace("xgb_", "")),
            "this_file_is_decision_model": is_decision,
            "margins_apply_to": ("this model's output" if is_decision else
                                 "this model's output (fallback only; prefer the decision model)"),
            "m70": use["m70"], "m9": use["m9"],
            "other_generator_sizes": "use the LARGEST m70 and the LARGEST m9 of the listed sizes",
            "calibrated_against": a.decision_truth,
            "how_sized": ("from 6-house leave-one-house-out predictions (every house predicted by a model that "
                          "never saw it): at most alpha70 of the spots whose worst room is >= 70 ppm stay below "
                          "70 after x m70; at most alpha9 of the spots >= 6.1 m away whose worst room is >= 9 ppm "
                          "stay below 9 after x m9. A spot missed by m70 is answered CAN'T TELL, never LOWER, "
                          "unless it also passes the m9 test."),
            "alpha70": a.alpha70, "alpha9": a.alpha9,
            "needed_per_house": use["needed_per_house"],
            "nested_loho_result": summary,
        }
        meta = {
            "features": features,
            "target": {"column": target_col, "quantile_alpha": q_alpha,
                       "transform": "log10(ppm_at_1kg_per_h + ppm_floor)", "log_base": "10",
                       "ppm_floor": gc.PPM_FLOOR,
                       "to_ppm": "ppm = (10**prediction - ppm_floor) * generator_kg_per_h  (clip at 0)"},
            "role": ("central estimate (show this number, rank spots)" if role == "xgb" else
                     "decision model for Lower / Can't tell / Higher (do not show its number as the estimate)"),
            "decision": decision,
            # Kept for the round-1 Swift code (CoreMLPredictor reads spot_multiplier); room multiplier dropped.
            "safety_margin": {"spot_multiplier": use["m70"], "room_multiplier": {},
                              "how_to_use": "round-1 key kept for old app code: spot only; see decision for the full rule"},
            "risk_rules_ppm": {"higher_at_or_above": cal.HIGHER_PPM, "lower_below": cal.LOWER_PPM,
                               "cpsc_floor_m": cal.CPSC_FLOOR_M, "min_distance_m": cal.MIN_DIST_M},
            "feature_ranges": tj.get("feature_ranges"),
            "range_policy": policy,
            "hyperparameters": dict(cal.FIXED_PARAMS, n_estimators=cal.N_TREES, tree_method="hist",
                                    objective="reg:quantileerror" if q_alpha else "reg:squarederror"),
            "monotone_constraints": applied,
            "train_rmse_log10": train_rmse,
            "n_rows": int(len(df)), "n_cases": int(df.case_id.nunique()),
            "houses": sorted(df.base_house.unique()),
            "table": os.path.abspath(a.table),
            "table_sha256": tj.get("sha256_parquet"),
            "source_sweep_sha256": tj.get("source_sweep_sha256"),
            "features_code_sha1": tj.get("features_code_version_sha1"),
            "plume_params_features": tj.get("plume_params_features"),
            "xgboost_version": __import__("xgboost").__version__,
            "python": platform.python_version(),
            "model_sha256_16": sha16(mpath),
            "trained_utc": now,
            "command": "ship.py " + " ".join("--%s %s" % (k.replace("_", "-"), v) for k, v in vars(a).items()),
        }
        with open(os.path.join(a.out, "feature_order%s.json" % suffix), "w") as f:
            json.dump(meta, f, indent=1, default=float)
        print("saved %s (%s, train rmse %.3f); m70 %s m9 %s" % (mpath, role, train_rmse, use["m70"], use["m9"]),
              flush=True)


if __name__ == "__main__":
    main()
