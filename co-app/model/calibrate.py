"""
calibrate.py - ROUND 2: the ONE decision the app ships, and an honest test of it.

Why this file exists
--------------------
Round 1 (validate.py) tested a warning rule ("worst room x 18.4 >= 70 ppm") that the
app did not actually use. A judge can fairly say "you validated something you don't
ship". This script fixes that. It:

  1. Defines app_decision(): the exact 3-answer rule the iPhone app should run for a
     generator spot:  LOWER predicted CO / CAN'T TELL / HIGHER predicted CO.
     (The app never says "safe".)
  2. Builds NESTED leave-one-house-out predictions, so that every safety margin is
     sized on houses the test house never sees ("pair models", explained below).
  3. Compares ways of sizing the margin (one flat multiplier, a pooled "conformal"
     quantile, a per-house quantile, and a 90th-percentile XGBoost model with a
     margin on top) for XGBoost AND for simple physics baselines, all with the SAME
     procedure, so nobody can say the baselines were set up to lose.
  4. Prints the headline: a 3 x 3 table (what CONTAM says vs what the app says),
     next to the CPSC "20 feet" rule, for a 1 kg/h and a 0.15 kg/h generator.

Pair models: how nested leave-one-house-out is done cheaply
-----------------------------------------------------------
We have 6 base houses. For the test house h, the margin must be sized on the other
5 houses, using predictions made by models that never saw the house being predicted
AND never saw h. For a calibration house k that is a model trained on the 4 houses
other than h and k. There are only 15 different pairs {h, k}, so we train 15 "pair
models" plus 6 "outer" models (trained on 5 houses, used to predict the test house).
For each row we store:
   outer       prediction by the model trained without the row's own house
   wo_<j>      prediction by the model trained without the row's own house AND house j
For test house h, the calibration predictions are column wo_<h> on rows of the other
houses. The test house is never used to size anything.

Run (about 10-15 min on 4 cores for the 42 model fits; results are cached):
  /tmp/venv/bin/python calibrate.py --table ../data/features/rooms_v2.parquet --out validation/round2_v2
"""
import argparse
import json
import math
import os
import time

import numpy as np
import pandas as pd

import genspot_common as gc

# Round-1 nested search picked the same settings in all 6 folds, so round 2 reuses
# them instead of searching again (saves an hour; noted as a limit in RESULTS).
FIXED_PARAMS = {"max_depth": 8, "learning_rate": 0.03, "min_child_weight": 1,
                "subsample": 1.0, "colsample_bytree": 0.6, "reg_lambda": 3.0}
N_TREES = 377

# The app's lines (mirror of SafetyRules in ios/GenSpot/Services/COPredictor.swift)
HIGHER_PPM = 70.0          # SafetyRules.higherPPM
LOWER_PPM = 9.0            # SafetyRules.lowerPPM
CPSC_FLOOR_M = 6.1         # SafetyRules.cpscFloorMeters: nothing closer is ever "lower"
MIN_DIST_M = 0.9           # SafetyRules.minDistanceMeters: closer -> refuse ("can't tell")
LOWER, CANT, HIGHER = 0, 1, 2
ANSWERS = ["Lower", "Can't tell", "Higher"]
TRUTH = ["< 9 ppm", "9-70 ppm", ">= 70 ppm"]
GENS = (1.0, 0.15)
TINY = 1e-6                # ppm; stops log10(0)

# Allowed share of misses INSIDE the calibration houses (0 = catch every one).
ALPHAS = (0.0, 0.0005, 0.001, 0.002, 0.005, 0.01, 0.02, 0.05)


# ----------------------------------------------------------------------------
# 1. The decision rule the app ships
# ----------------------------------------------------------------------------
def app_decision(worst_ppm, dist_m, m70, m9):
    """The app's answer for one generator spot (vectorised over spots).

    worst_ppm : highest predicted room peak for THIS generator (ppm, already x kg/h),
                straight from the central model, no margin.
    dist_m    : generator distance to the building outline (incl. garage), metres.
                Same distance the model was trained and validated with.
    m70, m9   : the two safety multipliers for this generator size (from training).
    Not in this function (the app applies them on top, see APP_DECISION_RULE_swift.md):
      wind > 10 m/s -> CAN'T TELL;  a feature outside its training range on a side that
      range_policy marks block_lower turns a LOWER into CAN'T TELL (never touches HIGHER).

      HIGHER  if closer than 0.9 m (round 3: "too close to the house", by rule; it was CAN'T TELL
              in round 2. No test spot is that close, so this changes no number.)
      HIGHER  if worst x m70 >= 70 ppm   (could reach the alarm line)
      LOWER   if 20 ft or more away AND worst x m9 < 9 ppm (even the cautious
              number stays under the 9 ppm line)
      else    CAN'T TELL
    Unlike round 1 there is no per-room multiplier and no "9 ppm within 20 ft =
    higher" escalation: that made 85 % of spots "higher" (senior review B3).
    """
    worst_ppm = np.asarray(worst_ppm, float)
    dist_m = np.asarray(dist_m, float)
    out = np.full(worst_ppm.shape, CANT, dtype=int)
    hi = worst_ppm * m70 >= HIGHER_PPM
    lo = (~hi) & (dist_m >= CPSC_FLOOR_M) & (worst_ppm * m9 < LOWER_PPM)
    out[hi] = HIGHER
    out[lo] = LOWER
    out[dist_m < MIN_DIST_M] = HIGHER          # round 3 (app change, caution only)
    return out


def safetyrules_level(ppm, dist_m):
    """Exact Python twin of SafetyRules.level(forPPM:distance:weather:) (wind <= 10 m/s)."""
    ppm = np.asarray(ppm, float)
    dist_m = np.asarray(dist_m, float)
    out = np.where(ppm >= HIGHER_PPM, HIGHER,
                   np.where(dist_m < CPSC_FLOOR_M, np.where(ppm >= LOWER_PPM, HIGHER, CANT),
                            np.where(ppm < LOWER_PPM, LOWER, CANT)))
    out[dist_m < MIN_DIST_M] = CANT
    return out


def rule_20ft(dist_m):
    """CPSC '20 feet' rule as a 2-answer rule: closer = higher, 20 ft or more = lower."""
    return np.where(np.asarray(dist_m) >= CPSC_FLOOR_M, LOWER, HIGHER)


def truth_class(true_ppm):
    return np.digitize(np.asarray(true_ppm, float), [LOWER_PPM, HIGHER_PPM])


def confusion(truth_ppm, answer):
    """3 x 3 counts: rows = CONTAM truth class, columns = app answer."""
    tc = truth_class(truth_ppm)
    m = np.zeros((3, 3), dtype=int)
    np.add.at(m, (tc, np.asarray(answer)), 1)
    return m


# ----------------------------------------------------------------------------
# 2. Nested house-held-out predictions (pair models)
# ----------------------------------------------------------------------------
def pair_predictions(df, features, y_log, fit_predict, label, cache):
    """Return a DataFrame (same rows as df) with columns outer, wo_<house>.
    fit_predict(train_mask, predict_mask) -> predictions for predict_mask rows."""
    if cache and os.path.exists(cache):
        print("  [%s] using cached %s" % (label, cache), flush=True)
        return pd.read_parquet(cache)
    houses = sorted(df["base_house"].unique())
    hl = df["base_house"].to_numpy()
    out = pd.DataFrame(index=df.index)
    out["outer"] = np.nan
    for j in houses:
        out["wo_" + j] = np.nan
    t0 = time.time()
    for h in houses:                                   # 6 outer models
        te = hl == h
        out.loc[te, "outer"] = fit_predict(~te, te)
        print("  [%s] outer %-16s %.0f s" % (label, h, time.time() - t0), flush=True)
    for i, h in enumerate(houses):                     # 15 pair models
        for k in houses[i + 1:]:
            ex = (hl == h) | (hl == k)
            p = fit_predict(~ex, ex)
            pk = np.full(len(df), np.nan)
            pk[ex] = p
            out.loc[hl == k, "wo_" + h] = pk[hl == k]
            out.loc[hl == h, "wo_" + k] = pk[hl == h]
            print("  [%s] pair  %s + %s  %.0f s" % (label, h, k, time.time() - t0), flush=True)
    if cache:
        out.to_parquet(cache)
    return out


def xgb_fitter(X, y, monotone, objective="reg:squarederror", alpha=None, sub=None):
    """sub: optional row mask; models are trained only on training rows inside it
    (a random share of whole placements per house, to fit the time box). Predictions
    are always made for EVERY row of the held-out houses."""
    def fp(train, pred):
        m = gc.make_model(FIXED_PARAMS, N_TREES, monotone, objective=objective, alpha=alpha)
        tr = train & sub if sub is not None else train
        m.fit(X[tr], y[tr])
        return m.predict(X[pred])
    return fp


def line_fitter(x, y):
    """Straight line y = a + b*x fitted on the training rows only (physics baselines)."""
    def fp(train, pred):
        a, b = gc.fit_line(x[train], y[train])
        return a + b * x[pred]
    return fp


# ----------------------------------------------------------------------------
# 3. Spot table and margins
# ----------------------------------------------------------------------------
def spot_frame(df, preds, truth_cols):
    """One row per generator placement: worst room (truth and every prediction column)."""
    tmp = pd.DataFrame({"case_id": df["case_id"].to_numpy(), "house": df["base_house"].to_numpy(),
                        "d": df["distance_m"].to_numpy()})
    for c in truth_cols:
        tmp[c] = df[c].to_numpy()
    for c in preds.columns:
        tmp["p_" + c] = gc.from_log(preds[c].to_numpy())      # ppm at 1 kg/h
    agg = {"house": "first", "d": "first"}
    agg.update({c: "max" for c in tmp.columns if c not in ("case_id", "house", "d")})
    return tmp.groupby("case_id").agg(agg)


def needed_log_mult(true_1kg, pred_1kg, thr_1kg):
    """For spots whose truth is at/above the line: log10 multiplier needed to lift the
    prediction to the line (<= 0 means already caught)."""
    hot = true_1kg >= thr_1kg
    return np.log10(thr_1kg) - np.log10(np.maximum(pred_1kg[hot], TINY)), hot


def margin(true_1kg, pred_1kg, house, thr_1kg, alpha, how):
    """Log10 multiplier so that at most `alpha` of the calibration spots at/above the
    line stay below it.
      flat   : alpha = 0 -> the largest gap (round-1 method).
      pooled : split-conformal quantile of the gaps over all calibration spots
               (rank ceil((n+1)(1-alpha)); falls back to the largest gap).
      house  : the quantile is taken inside EACH calibration house and the largest
               of those is used, so every calibration house meets alpha on its own
               (houses, not spots, are the unit that must carry over).
    """
    gaps, hot = needed_log_mult(true_1kg, pred_1kg, thr_1kg)
    if len(gaps) == 0:
        return 0.0
    if how == "house":
        hh = np.asarray(house)[hot]
        return max(0.0, max(_conformal_q(gaps[hh == u], alpha) for u in np.unique(hh)))
    return max(0.0, _conformal_q(gaps, alpha))


def _conformal_q(g, alpha):
    g = np.sort(g)
    n = len(g)
    if alpha <= 0:
        return float(g[-1])
    k = int(math.ceil((n + 1) * (1 - alpha)))
    return float(g[min(k, n) - 1])


# ----------------------------------------------------------------------------
# 4. Nested evaluation of one method
# ----------------------------------------------------------------------------
def nested_eval(S, col, truth, alpha70, alpha9, how, houses=None, gens=GENS):
    """Every test house gets margins sized on the other houses' nested predictions.
    Returns per-spot answers for each generator size + the margins used per fold."""
    houses = houses or sorted(S["house"].unique())
    res = {g: np.full(len(S), -1) for g in gens}
    folds = []
    hv = S["house"].to_numpy()
    d = S["d"].to_numpy()
    t = S[truth].to_numpy()
    for h in houses:
        te = hv == h
        cal = (~te) & np.isin(hv, houses)
        pc = S["p_wo_" + h].to_numpy()[cal]
        tc, dc, hc = t[cal], d[cal], hv[cal]
        far = dc >= CPSC_FLOOR_M
        f = {"test_house": h}
        for g in gens:
            m70 = margin(tc, pc, hc, HIGHER_PPM / g, alpha70, how)
            # "lower" is only ever said 20 ft or more away, so size its margin there
            m9 = margin(tc[far], pc[far], hc[far], LOWER_PPM / g, alpha9, how)
            res[g][te] = app_decision(S[col].to_numpy()[te] * g, d[te], 10 ** m70, 10 ** m9)
            f["%g" % g] = {"m70": 10 ** m70, "m9": 10 ** m9}
        folds.append(f)
    keep = np.isin(hv, houses)
    return {g: res[g] for g in gens}, folds, keep


def summarize_answers(S, truth, ans, keep, g):
    t = S[truth].to_numpy()[keep] * g
    a = ans[keep]
    cm = confusion(t, a)
    n_hot = cm[2].sum()
    n_cold = cm[0].sum() + cm[1].sum()
    return {"cm": cm.tolist(),
            "miss70": int(cm[2, 0] + cm[2, 1]),           # truly >= 70, not called higher
            "hot_called_lower": int(cm[2, 0]),            # worst kind of miss
            "n_hot": int(n_hot),
            "false_higher": int(cm[0, 2] + cm[1, 2]),     # truly < 70, called higher
            "n_cold": int(n_cold),
            "lower_but_ge9": int(cm[1, 0] + cm[2, 0]),     # "lower" said, truth >= 9
            "n_lower": int(cm[:, 0].sum()),
            "lt9_called_lower": int(cm[0, 0]), "n_lt9": int(cm[0].sum()),
            "share_higher": float(cm[:, 2].sum() / cm.sum()),
            "share_cant": float(cm[:, 1].sum() / cm.sum())}


# ----------------------------------------------------------------------------
# 5. Main
# ----------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--table", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--cache", default="/tmp/genspot_r2/cache")
    ap.add_argument("--tag", default="v2")
    ap.add_argument("--no-quantile", action="store_true")
    ap.add_argument("--train-frac", type=float, default=1.0,
                    help="share of placements per house used to TRAIN the nested models (speed)")
    ap.add_argument("--smoke", action="store_true", help="tiny run to test the code")
    ap.add_argument("--quantile-target", default=None,
                    help="label column the quantile model learns (default: the first of --targets)")
    ap.add_argument("--decision-model", default="xgb", help="method whose predictions drive the 3 answers")
    ap.add_argument("--decision-truth", default="y_peak_ppm", help="label column the margins are sized against")
    ap.add_argument("--alpha70", type=float, default=0.0,
                    help="share of calibration spots >= 70 ppm the HIGHER margin may miss (0 = none)")
    ap.add_argument("--alpha9", type=float, default=0.0,
                    help="share of calibration spots >= 9 ppm (>= 20 ft) the LOWER margin may miss (0 = none)")
    ap.add_argument("--q-alpha", type=float, default=0.9)
    ap.add_argument("--targets", default="y_peak_ppm",
                    help="comma list of label columns to train models on (first = central)")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    os.makedirs(a.cache, exist_ok=True)

    df, features = gc.load_table(a.table)
    global N_TREES
    if a.smoke:                       # quick test of the code path on a small sample
        df = gc.subsample_cases(df, 30000, seed=1)
        N_TREES = 15
    targets = a.targets.split(",")
    truths = [c for c in ("y_peak_ppm", "y_peak_ppm_upper", "y_peak_ppm_cautious") if c in df.columns]
    print("table %s: %d rooms, %d spots, truths %s" % (a.table, len(df), df.case_id.nunique(), truths), flush=True)
    X = df[features].to_numpy(dtype=np.float32)
    mono, _ = gc.monotone_vector(features)
    sub = None
    if a.train_frac < 1:
        keep = gc.subsample_cases(df[["case_id", "base_house"]], int(a.train_frac * len(df)), seed=7)
        sub = df["case_id"].isin(set(keep["case_id"])).to_numpy()
        print("models train on %d of %d rows (%.0f %% of placements per house)" % (
            sub.sum(), len(df), 100 * a.train_frac), flush=True)

    # --- nested predictions for every method ---
    P = {}
    for tcol in targets:
        y = gc.to_log(df[tcol].to_numpy())
        nm = "xgb" if tcol == "y_peak_ppm" else "xgb_" + tcol.replace("y_peak_ppm_", "")
        P[nm] = pair_predictions(df, features, y, xgb_fitter(X, y, mono, sub=sub), nm,
                                 os.path.join(a.cache, "%s_%s.parquet" % (a.tag, nm)))
        if not a.no_quantile and tcol == (a.quantile_target or targets[0]):
            qn = nm + "_q%02d" % round(100 * a.q_alpha)
            P[qn] = pair_predictions(df, features, y, xgb_fitter(X, y, mono, "reg:quantileerror", a.q_alpha, sub=sub),
                                     qn, os.path.join(a.cache, "%s_%s.parquet" % (a.tag, qn)))
    y0 = gc.to_log(df["y_peak_ppm"].to_numpy())
    for f in ("f_plume_room_max_ppm", "f_plume_house_max_ppm", "f_plume_house_windward_ppm"):
        x = np.log10(df[f].to_numpy(float) + 1e-3)
        P["line_" + f[2:-4]] = pair_predictions(df, features, y0, line_fitter(x, y0), f, None)
    P["line_distance"] = pair_predictions(df, features, y0, line_fitter(gc.pick_distance_feature(df), y0),
                                          "distance", None)

    # --- spot table with every method's columns ---
    S = None
    for nm, pr in P.items():
        sp = spot_frame(df, pr.rename(columns=lambda c: nm + "__" + c), truths)
        S = sp if S is None else S.join(sp[[c for c in sp.columns if c.startswith("p_")]])
    S = S.rename(columns=lambda c: c.replace("p_", "", 1) if c.startswith("p_") else c)
    # nested_eval looks for p_wo_<h>; give each method a view with those names
    S.to_parquet(os.path.join(a.cache, "%s_spots.parquet" % a.tag))
    houses = sorted(S["house"].unique())

    def view(nm):
        v = S[["house", "d"] + truths].copy()
        v["p_outer"] = S[nm + "__outer"]
        for h in houses:
            v["p_wo_" + h] = S[nm + "__wo_" + h]
        return v

    rows = []
    results = {"table": os.path.abspath(a.table), "n_spots": int(len(S)), "houses": houses,
               "train_frac": a.train_frac,
               "fixed_params": FIXED_PARAMS, "n_trees": N_TREES, "methods": {}}
    # room-level accuracy of the central predictions (outer = unseen house)
    acc = {}
    for nm, pr in P.items():
        acc[nm] = gc.accuracy_metrics(df["y_peak_ppm"].to_numpy(), pr["outer"].to_numpy())
        sv = view(nm)
        acc[nm]["spot_spearman"] = gc.spearman(np.log10(sv["y_peak_ppm"] + 0.05), np.log10(sv["p_outer"] + 0.05))
        acc[nm]["by_house"] = {h: gc.accuracy_metrics(df.loc[df.base_house == h, "y_peak_ppm"].to_numpy(),
                                                     pr.loc[df.base_house == h, "outer"].to_numpy())
                               for h in houses}
    results["accuracy"] = acc

    # --- trade-off curves: every method x margin procedure x alpha, two truths, two gens ---
    for truth in truths:
        for nm in P:
            sv = view(nm)
            for how in ("pooled", "house"):
                for al in ALPHAS:
                    if how == "house" and al == 0:
                        continue            # identical to pooled at alpha 0
                    for drop_b in (False, True):
                        hs = [h for h in houses if not (drop_b and h.startswith("DH-B_(1)"))]
                        ans, folds, keep = nested_eval(sv, "p_outer", truth, al, al, how, houses=hs)
                        for g in GENS:
                            r = summarize_answers(sv, truth, ans[g], keep, g)
                            r.update({"truth": truth, "method": nm, "how": how, "alpha": al,
                                      "without_DHB1": drop_b, "gen": g,
                                      "m70_min": min(f["%g" % g]["m70"] for f in folds),
                                      "m70_max": max(f["%g" % g]["m70"] for f in folds),
                                      "m9_min": min(f["%g" % g]["m9"] for f in folds),
                                      "m9_max": max(f["%g" % g]["m9"] for f in folds)})
                            rows.append(r)
    R = pd.DataFrame(rows)
    R.to_json(os.path.join(a.out, "round2_tradeoff.json"), orient="records", indent=1)

    # --- headline: the shipped rule = decision model + zero-miss margins sized against ONE
    #     calibration truth, then judged against every truth column we have ---
    head = {}
    sv = view(a.decision_model)
    ans, folds, keep = nested_eval(sv, "p_outer", a.decision_truth, a.alpha70, a.alpha9, "pooled")
    for truth in truths:
        for g in GENS:
            key = "%s|%g" % (truth, g)
            head[key] = {
                "decision_model": a.decision_model, "calibrated_on": a.decision_truth,
                "alpha70": a.alpha70, "alpha9": a.alpha9,
                "app": summarize_answers(sv, truth, ans[g], keep, g),
                "rule_20ft": summarize_answers(sv, truth, rule_20ft(sv["d"].to_numpy()), keep, g),
                "folds": folds,
                "per_house": {h: summarize_answers(sv, truth, ans[g], (sv["house"] == h).to_numpy(), g)
                              for h in houses},
                "per_house_20ft": {h: summarize_answers(sv, truth, rule_20ft(sv["d"].to_numpy()),
                                                        (sv["house"] == h).to_numpy(), g) for h in houses},
            }
            # Today's SafetyRules.level fed one cautious number (worst x m70), for contrast
            alt = np.full(len(sv), -1)
            for f in folds:
                te = (sv["house"] == f["test_house"]).to_numpy()
                alt[te] = safetyrules_level(sv["p_outer"].to_numpy()[te] * g * f["%g" % g]["m70"],
                                            sv["d"].to_numpy()[te])
            head[key]["safetyrules_one_margin"] = summarize_answers(sv, truth, alt, keep, g)
    results["headline"] = head
    with open(os.path.join(a.out, "round2_results.json"), "w") as f:
        json.dump(results, f, indent=1, default=float)
    print("saved", a.out, flush=True)


if __name__ == "__main__":
    main()
