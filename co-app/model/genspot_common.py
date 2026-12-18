"""
genspot_common.py - shared pieces used by train.py and validate.py.

THE IDEA IN ONE PARAGRAPH (for explaining to judges)
----------------------------------------------------
NIST's CONTAM program takes about a second per house to simulate how carbon
monoxide (CO) from a generator outside spreads room by room over 8 hours. That
is far too slow (and too big) to run on a phone. So we run CONTAM thousands of
times on a computer, and teach a small "surrogate" model (XGBoost = a few
hundred small decision trees whose answers are added up) to reproduce CONTAM's
answer for each room from a handful of numbers ("features") the phone can
compute: how far the generator is, the wind, which way the exhaust points, the
outdoor CO the plume formula predicts at that room's openings, and so on.

WHY LOG SPACE
-------------
Room CO ranges from 0.001 ppm to over 500 ppm. A model trained on raw ppm would
only care about the few huge values. We train on log10(ppm + floor) so that a
"2x too high" error counts the same at 5 ppm and at 500 ppm.

WHY 1 kg/h
----------
CONTAM is linear in the emission rate: double the CO coming out of the
generator and every room doubles. So all training targets are for a 1 kg/h
generator and the app simply multiplies by the real generator's kg/h. This is
exact (not learned), so the model never has to learn it.
"""
import json
import os
import re

import numpy as np
import pandas as pd
import xgboost as xgb

# Values below this (ppm at 1 kg/h) are treated as "basically zero".
# 0.05 ppm at 1 kg/h is 0.0075 ppm for a 0.15 kg/h generator: far below any
# level that matters, but it stops the log from exploding for empty rooms.
PPM_FLOOR = 0.05

# The app's risk rules (ppm in the room, for the user's actual generator).
HIGH_PPM = 70.0   # "higher" risk class at or above this
LOW_PPM = 9.0     # "lower" risk class below this (in between = "moderate")

# Two generator sizes we score: an ordinary 1 kg/h portable generator and a
# 0.15 kg/h "low-CO" model (CO-reducing engines with catalyst/shutoff).
GEN_SIZES_KG_H = (1.0, 0.15)

# Limits so the model stays small enough for Core ML on a phone.
MAX_TREES = 500
MAX_DEPTH = 8

TARGETS = {"peak": "y_peak_ppm", "mean": "y_mean_ppm"}


# ----------------------------------------------------------------------------
# Loading the feature table
# ----------------------------------------------------------------------------
def load_table(parquet_path, feature_json=None):
    """Read the per-room table and the ordered list of feature names.

    Contract (written by the feature-building step):
      case_id, house_name, base_house, room_name, is_bedroom, distance_m,
      q_kg_h, f_* feature columns, y_peak_ppm, y_mean_ppm (at 1 kg/h).
    base_house is the original NIST house that a row came from. Augmented
    copies (mirrored / stretched versions) share it, so holding out by
    base_house really hides the whole house from the model.
    """
    df = pd.read_parquet(parquet_path)
    if feature_json is None:
        feature_json = os.path.splitext(parquet_path)[0] + ".json"
    feats = None
    if os.path.exists(feature_json):
        with open(feature_json) as f:
            j = json.load(f)
        # accept either a plain list or {"features": [...], ...}
        feats = j if isinstance(j, list) else (j.get("features") or j.get("feature_order"))
    if feats is None:
        feats = [c for c in df.columns if c.startswith("f_")]
    missing = [c for c in feats if c not in df.columns]
    if missing:
        raise ValueError("features listed in json but missing from table: %s" % missing)
    if "base_house" not in df.columns:
        df["base_house"] = df["house_name"]
    # Clean house labels for printing (drop ".prj" and the "_23" file suffix).
    df["house_label"] = df["base_house"].astype(str).str.replace(r"(_23)?\.prj$", "", regex=True)
    df = df[np.isfinite(df["y_peak_ppm"]) & np.isfinite(df["y_mean_ppm"])].reset_index(drop=True)
    return df, list(feats)


def to_log(ppm):
    """ppm (at 1 kg/h) -> the number the model learns: log10(ppm + floor)."""
    return np.log10(np.asarray(ppm, dtype=float) + PPM_FLOOR)


def from_log(z):
    """Inverse of to_log (clipped at 0 ppm)."""
    return np.clip(10.0 ** np.asarray(z, dtype=float) - PPM_FLOOR, 0.0, None)


# ----------------------------------------------------------------------------
# Monotonic constraints
# ----------------------------------------------------------------------------
# XGBoost can be told "the prediction may only go DOWN when this feature goes
# up (everything else held fixed)". Physics says room CO cannot rise as the
# generator moves further away, and cannot fall as the outdoor CO the plume
# formula predicts at the room's openings rises. Enforcing this means the app
# can never show the nonsense "move the generator further away -> more CO".
# Rules are matched by feature name so they keep working if new features are
# added. Only clear-cut physical directions are constrained.
MONOTONE_RULES = [
    # (regex on feature name, direction)  -1 = decreasing, +1 = increasing
    (r"^f_gen_dist_(house|room|open_win)_m$", -1),        # generator distance to house / room / open window
    (r"^f_(log_)?(gen_)?dist(ance)?(_m)?$", -1),
    (r"^f_(log_)?distance_m$", -1),
    (r"^f_(log_)?dist_ft$", -1),
    (r"^f_(log_)?nearest_open(ing)?(_dist)?(_m)?$", -1),
    (r"^f_(log_)?room_open(ing)?_dist(_min)?(_m)?$", -1),
    (r"^f_(log_)?room_(min_)?dist(_m)?$", -1),
    (r"^f_(log_)?plume.*$", +1),                          # outdoor CO / CO inflow from plume formula
    (r"^f_(log_)?c_out.*$", +1),
]


def monotone_vector(features, enabled=True):
    """Return (tuple for xgboost, dict feature->direction actually applied)."""
    applied = {}
    vec = []
    for f in features:
        d = 0
        if enabled:
            for pat, direction in MONOTONE_RULES:
                if re.match(pat, f):
                    d = direction
                    break
        vec.append(d)
        if d:
            applied[f] = d
    return tuple(vec), applied


# ----------------------------------------------------------------------------
# The model
# ----------------------------------------------------------------------------
# A small search space. Every option respects the phone-size limits.
SEARCH_SPACE = {
    "max_depth": [4, 5, 6, 7, 8],
    "learning_rate": [0.03, 0.05, 0.08, 0.12],
    "min_child_weight": [1, 3, 10, 30],
    "subsample": [0.7, 0.85, 1.0],
    "colsample_bytree": [0.6, 0.8, 1.0],
    "reg_lambda": [0.5, 1.0, 3.0, 10.0],
}


def sample_configs(n, seed=0):
    """Random search: n configurations drawn from SEARCH_SPACE (repeatable)."""
    rng = np.random.default_rng(seed)
    out = []
    seen = set()
    while len(out) < n:
        c = {k: v[rng.integers(len(v))] for k, v in SEARCH_SPACE.items()}
        key = tuple(sorted(c.items()))
        if key not in seen:
            seen.add(key)
            out.append(c)
    return out


def make_model(params, n_trees, monotone, objective="reg:squarederror", alpha=None,
               early_stop=None, n_jobs=4):
    kw = dict(
        n_estimators=int(n_trees),
        max_depth=int(params["max_depth"]),
        learning_rate=float(params["learning_rate"]),
        min_child_weight=float(params["min_child_weight"]),
        subsample=float(params["subsample"]),
        colsample_bytree=float(params["colsample_bytree"]),
        reg_lambda=float(params["reg_lambda"]),
        tree_method="hist",
        objective=objective,
        monotone_constraints=monotone,
        n_jobs=n_jobs,
        random_state=0,
    )
    if alpha is not None:
        kw["quantile_alpha"] = alpha
    if early_stop:
        kw["early_stopping_rounds"] = early_stop
    return xgb.XGBRegressor(**kw)


def subsample_cases(df, max_rows, seed=0):
    """Keep whole cases (all rooms of a placement), a random share per house,
    so that roughly max_rows rows remain. Used only to make the hyperparameter
    search fast on the big table; the final models use every row."""
    if max_rows is None or len(df) <= max_rows:
        return df.reset_index(drop=True)
    frac = max_rows / len(df)
    rng = np.random.default_rng(seed)
    keep = []
    for h, g in df.groupby("base_house"):
        cases = g["case_id"].unique()
        k = max(1, int(round(len(cases) * frac)))
        keep.append(rng.choice(cases, size=k, replace=False))
    keep = np.concatenate(keep)
    return df[df["case_id"].isin(keep)].reset_index(drop=True)


def tune(df, features, target_col, monotone, n_configs=12, seed=0, max_rows=60000, verbose=False):
    """Pick hyperparameters using ONLY the rows passed in (the training houses).

    Inner loop = leave-one-house-out over the training houses: for each config,
    train on all-but-one training house, score on the one left out. The number
    of trees is chosen by early stopping (capped at MAX_TREES). The config with
    the lowest average per-house log10 RMSE wins. On a big table the search runs
    on a random subset of whole cases (max_rows) to keep it fast.

    Returns (best_params, best_n_trees, best_inner_rmse_log10).
    """
    df = subsample_cases(df, max_rows, seed)
    houses = sorted(df["base_house"].unique())
    X = df[features].to_numpy(dtype=np.float32)
    y = to_log(df[target_col].to_numpy())
    masks = {h: (df["base_house"] == h).to_numpy() for h in houses}
    best = None
    for ci, p in enumerate(sample_configs(n_configs, seed)):
        per_house, iters = [], []
        for h in houses:
            te = masks[h]
            m = make_model(p, MAX_TREES, monotone, early_stop=30)
            m.fit(X[~te], y[~te], eval_set=[(X[te], y[te])], verbose=False)
            pr = m.predict(X[te], iteration_range=(0, m.best_iteration + 1))
            per_house.append(np.sqrt(np.mean((pr - y[te]) ** 2)))
            iters.append(m.best_iteration + 1)
        # score = mean over houses of per-house RMSE (so every house counts equally)
        score = float(np.mean(per_house))
        # Trees: median early-stopping point, a bit more because the final
        # model sees more data; never above the phone limit.
        n_trees = int(min(MAX_TREES, max(50, np.median(iters) * 1.1)))
        if verbose:
            print("   config %2d  rmse_log10 %.4f  trees %3d  %s" % (ci, score, n_trees, p), flush=True)
        if best is None or score < best[0]:
            best = (score, p, n_trees)
    return best[1], best[2], best[0]


def inner_oof(df, features, target_col, params, n_trees, monotone):
    """Leave-one-house-out predictions for every row of df with FIXED settings.
    Each row is predicted by a model that never saw its house. These errors
    size the safety margin (see margin_for_zero_misses)."""
    X = df[features].to_numpy(dtype=np.float32)
    y = to_log(df[target_col].to_numpy())
    oof = np.full(len(df), np.nan)
    for h in sorted(df["base_house"].unique()):
        te = (df["base_house"] == h).to_numpy()
        m = make_model(params, n_trees, monotone)
        m.fit(X[~te], y[~te])
        oof[te] = m.predict(X[te])
    return oof


# ----------------------------------------------------------------------------
# Safety margin
# ----------------------------------------------------------------------------
def safety_margin(true_ppm_1kg, pred_log, miss_rate=0.0, gen_sizes=GEN_SIZES_KG_H, threshold=HIGH_PPM):
    """Extra log10 amount to add to predictions (multiplier = 10**margin) so
    that at most `miss_rate` of the rows whose true value is >= threshold
    would still be predicted below it - for every generator size.
    miss_rate = 0 means "catch every one of them" (the largest gap decides).

    Must be called on OUT-OF-FOLD predictions (rows predicted by a model that
    never saw their house), otherwise the margin would be far too small.
    """
    need = 0.0
    for q in gen_sizes:
        thr_1kg = threshold / q                     # the same line in 1 kg/h units
        hot = true_ppm_1kg >= thr_1kg
        if hot.any():
            gap = to_log(thr_1kg) - pred_log[hot]   # how far below the line we predicted
            need = max(need, float(np.quantile(gap, 1.0 - miss_rate, method="higher")))
    return max(0.0, need)


MISS_RATES = (0.0, 0.001, 0.005, 0.01, 0.02)


def margins_from_oof(true_ppm_1kg, pred_log, case_id, rates=MISS_RATES, gen_sizes=GEN_SIZES_KG_H):
    """All the safety margins (log10) we may want, from out-of-fold predictions.

    level "room": each room on its own ("is THIS room >= 70 ppm?")
    level "spot": the worst room of the house for one generator spot
                  ("could ANY room reach 70 ppm with the generator here?")
    One margin per generator size, because the 70 ppm line sits at a
    different place in 1 kg/h units (70 for 1 kg/h, 467 for 0.15 kg/h) and
    the model is less accurate for the rarer, more extreme values.
    Returns {level: {gen_size: {miss_rate: margin_log10}}} with string keys.
    """
    t = np.asarray(true_ppm_1kg, dtype=float)
    p = np.asarray(pred_log, dtype=float)
    g = pd.DataFrame({"c": np.asarray(case_id), "t": t, "p": p}).groupby("c").max()
    out = {}
    for level, (tt, pp) in (("room", (t, p)), ("spot", (g["t"].to_numpy(), g["p"].to_numpy()))):
        out[level] = {"%g" % q: {"%g" % r: safety_margin(tt, pp, miss_rate=r, gen_sizes=(q,))
                                 for r in rates} for q in gen_sizes}
    return out


# ----------------------------------------------------------------------------
# Metrics
# ----------------------------------------------------------------------------
def spearman(a, b):
    from scipy.stats import spearmanr
    if len(a) < 3:
        return float("nan")
    return float(spearmanr(a, b).statistic)


def accuracy_metrics(true_ppm_1kg, pred_log):
    """Continuous accuracy: RMSE of log10, factor errors, rank correlation."""
    t = to_log(true_ppm_1kg)
    err = pred_log - t
    factor = 10 ** np.abs(err)       # 1.0 = perfect, 2.0 = off by 2x either way
    return {
        "n": int(len(t)),
        "rmse_log10": float(np.sqrt(np.mean(err ** 2))),
        "bias_log10": float(np.mean(err)),
        "median_factor": float(np.median(factor)),
        "p90_factor": float(np.quantile(factor, 0.9)),
        "spearman": spearman(t, pred_log),
    }


def risk_metrics(true_ppm_1kg, pred_ppm_1kg, gen_sizes=GEN_SIZES_KG_H):
    """Risk-class metrics using the app's rules for each generator size.

    dangerous_miss_70: CONTAM says >= 70 ppm, prediction says < 70 ppm.
    dangerous_miss_9:  CONTAM says >= 9 ppm, prediction says < 9 ppm (would
                       wrongly be labelled the "lower" class).
    false_alarm_70:    prediction >= 70 ppm but CONTAM < 70 ppm (over-warning).
    false_alarm_9:     prediction >= 9 ppm but CONTAM < 9 ppm.
    class_acc:         share of rooms put in the same of the three classes.
    """
    out = {}
    for q in gen_sizes:
        t = np.asarray(true_ppm_1kg) * q
        p = np.asarray(pred_ppm_1kg) * q
        tag = "%gkg" % q
        for thr, name in ((HIGH_PPM, "70"), (LOW_PPM, "9")):
            out["n_true_ge%s_%s" % (name, tag)] = int((t >= thr).sum())
            out["miss%s_%s" % (name, tag)] = int(((t >= thr) & (p < thr)).sum())
            out["falarm%s_%s" % (name, tag)] = int(((t < thr) & (p >= thr)).sum())
        tc = np.digitize(t, [LOW_PPM, HIGH_PPM])
        pc = np.digitize(p, [LOW_PPM, HIGH_PPM])
        out["class_acc_%s" % tag] = float((tc == pc).mean())
    return out


def rule_20ft_metrics(true_ppm_1kg, distance_m, gen_sizes=GEN_SIZES_KG_H):
    """The CPSC '20 feet from the house' rule as a classifier: 6.1 m or more =
    called OK (below both thresholds), closer = called dangerous."""
    out = {}
    far = np.asarray(distance_m) >= 6.1
    for q in gen_sizes:
        t = np.asarray(true_ppm_1kg) * q
        tag = "%gkg" % q
        out["n_true_ge70_%s" % tag] = int((t >= HIGH_PPM).sum())
        out["n_true_ge9_%s" % tag] = int((t >= LOW_PPM).sum())
        out["miss70_%s" % tag] = int(((t >= HIGH_PPM) & far).sum())   # >=70 but beyond 20 ft
        out["miss9_%s" % tag] = int(((t >= LOW_PPM) & far).sum())     # >=9 but beyond 20 ft
        out["close_but_lt9_%s" % tag] = int(((t < LOW_PPM) & ~far).sum())
        out["n_close"] = int((~far).sum())
        out["falarm70_%s" % tag] = int(((t < HIGH_PPM) & ~far).sum())
        out["falarm9_%s" % tag] = int(((t < LOW_PPM) & ~far).sum())
    return out


def fit_line(x, y):
    """Least-squares straight line y = a + b*x (used for the simple baselines)."""
    A = np.vstack([np.ones_like(x), x]).T
    coef, *_ = np.linalg.lstsq(A, y, rcond=None)
    return coef


def pick_plume_feature(features):
    """The single 'physics' feature for baseline (c): the room-level outdoor CO
    from the plume formula. Picks the best-matching name."""
    prefs = [r"plume.*room.*max", r"room.*plume.*max", r"plume.*room", r"room.*plume",
             r"c_out.*room", r"plume.*max", r"plume"]
    for pat in prefs:
        for f in features:
            if re.search(pat, f):
                return f
    return None


def pick_distance_feature(df):
    """Distance used for the distance-only baseline: generator distance (m)."""
    return np.log10(np.clip(df["distance_m"].to_numpy(dtype=float), 0.1, None))
