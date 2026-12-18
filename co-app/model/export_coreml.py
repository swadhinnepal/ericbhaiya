"""
export_coreml.py  -  turn the trained XGBoost model into a Core ML model for the iPhone.

    /tmp/venv/bin/python export_coreml.py                       # uses genspot_xgb.json + feature_order.json
    /tmp/venv/bin/python export_coreml.py --model m.json --features f.json --out GenSpotCO.mlmodel

What it does, step by step
--------------------------
1. Reads the XGBoost model file (xgboost's own JSON format) and the list of feature names in order.
2. Copies every tree, node by node, into a Core ML "TreeEnsembleRegressor". We do this ourselves instead of
   calling coremltools.converters.xgboost.convert, because that converter was written for xgboost 1.x and
   silently gets one thing wrong with xgboost 2.x/3.x: it always starts every prediction at 0.5 instead of
   the model's real starting value ("base_score"). The trees would be right and every answer would be off.
3. Saves GenSpotCO.mlmodel with a description, author, licence note, version and the feature order inside.
4. Re-opens the saved .mlmodel, walks its trees with a small evaluator written in plain Python/numpy
   (we cannot run Core ML itself on Linux), and checks it gives the same numbers as xgboost on 10,000 rows,
   including tricky rows: values exactly on a split threshold, just above/below it, and missing values (NaN).
5. Writes parity_rows.csv (test rows + the answer xgboost gives) so coreml_parity_check.py can repeat the
   test on a Mac using the real Core ML engine.

How one tree works (the thing we copy)
--------------------------------------
Each inner node says: "if feature[i] < threshold go to the YES child, else go to the NO child, and if the
value is missing go to <one of them>". Each leaf holds a small number. The model's answer is
    base_score + (leaf reached in tree 1) + (leaf reached in tree 2) + ...   (identity link, e.g. squared error)
xgboost compares in 32-bit floats ("x < t" with both rounded to float32). Core ML stores thresholds as
64-bit doubles. We store the exact float32 threshold, and the Swift code rounds each input to Float before
predicting, so both engines make exactly the same left/right choice at every node.
"""
import argparse
import datetime
import hashlib
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUTPUT_NAME = "log_peak_ppm"

# Objectives whose prediction is just base_score + sum of leaves (no exp / logistic afterwards).
IDENTITY_OBJECTIVES = {
    "reg:squarederror", "reg:linear", "reg:absoluteerror", "reg:quantileerror",
    "reg:pseudohubererror", "reg:squaredlogerror",
}


# ----------------------------------------------------------------------------------------------
# 1. Reading the xgboost model
# ----------------------------------------------------------------------------------------------
def parse_number_list(s):
    """xgboost 3 writes base_score as '[2.8147638E0]'; older versions as '2.8E0'. Return a list of floats."""
    s = str(s).strip().strip("[]")
    return [float(v) for v in s.split(",") if v.strip()]


def load_feature_order(path):
    """feature_order.json may be a plain list of names, or a dict holding the list under some key."""
    with open(path) as f:
        data = json.load(f)
    if isinstance(data, list):
        return [str(n) for n in data], {}
    for key in ("feature_order", "features", "feature_names", "columns"):
        if key in data and isinstance(data[key], list):
            names = data[key]
            if names and isinstance(names[0], dict):          # [{"name": ...}, ...]
                names = [n["name"] for n in names]
            return [str(n) for n in names], data
    raise ValueError(f"Could not find the feature list in {path}")


def load_xgb_json(path):
    with open(path) as f:
        raw = json.load(f)
    learner = raw["learner"]
    gb = learner["gradient_booster"]
    if gb["name"] != "gbtree":
        raise ValueError(f"Only gbtree models are supported (got {gb['name']}).")
    model = gb["model"]
    param = learner["learner_model_param"]
    if int(param.get("num_class", 0)) > 1 or int(param.get("num_target", 1)) > 1:
        raise ValueError("Only single-output regression models are supported.")
    if int(model["gbtree_model_param"].get("num_parallel_tree", "1")) != 1:
        print("note: num_parallel_tree > 1 (random-forest style); every tree is still just summed.")
    objective = learner["objective"]["name"]
    base_score = parse_number_list(param["base_score"])
    if len(base_score) != 1:
        raise ValueError(f"Expected one base_score, got {base_score}")
    return raw, objective, base_score[0], model["trees"], learner.get("feature_names", []), learner.get("attributes", {})


# ----------------------------------------------------------------------------------------------
# 2. Building the Core ML spec
# ----------------------------------------------------------------------------------------------
def build_spec(trees, feature_names, base_margin, metadata, feature_docs=None, n_trees=None):
    from coremltools.models.tree_ensemble import TreeEnsembleRegressor

    builder = TreeEnsembleRegressor(features=feature_names, target=OUTPUT_NAME)
    builder.set_default_prediction_value(float(base_margin))   # <- the bit the stock converter gets wrong

    use = trees if n_trees is None else trees[:n_trees]
    for t_id, t in enumerate(use):
        if any(int(s) != 0 for s in t.get("split_type", [])):
            raise ValueError("Categorical splits are not supported by this exporter.")
        left, right = t["left_children"], t["right_children"]
        cond, feat, dleft = t["split_conditions"], t["split_indices"], t["default_left"]
        for n in range(len(left)):
            if left[n] == -1:                                   # leaf: xgboost keeps its value in split_conditions
                builder.add_leaf_node(t_id, n, float(np.float32(cond[n])))
            else:
                builder.add_branch_node(
                    t_id, n,
                    feature_index=int(feat[n]),
                    feature_value=float(np.float32(cond[n])),   # exact float32 threshold, stored as double
                    branch_mode="BranchOnValueLessThan",        # xgboost: x < threshold  -> "yes" (left) child
                    true_child_id=int(left[n]),
                    false_child_id=int(right[n]),
                    missing_value_tracks_true_child=bool(int(dleft[n])),  # NaN goes left if default_left
                )

    spec = builder.spec
    # Tree ensembles exist since Core ML 1 (iOS 11). Keeping the version low means Xcode never asks for a
    # newer iOS than the app's iOS 17 target.
    spec.specificationVersion = 1

    md = spec.description.metadata
    md.author = metadata["author"]
    md.shortDescription = metadata["short_description"]
    md.license = metadata["license"]
    md.versionString = metadata["version"]
    for k, v in metadata["user_defined"].items():
        md.userDefined[k] = str(v)

    feature_docs = feature_docs or {}
    for inp in spec.description.input:
        inp.shortDescription = feature_docs.get(inp.name, "Model feature (see model/FEATURE_SPEC.md)")
    ud = metadata["user_defined"]
    base = "10" if ud["log_base"] == "10" else "e"
    spec.description.output[0].shortDescription = (
        f"log{'10' if base == '10' else ''}(peak indoor CO ppm + floor) for 1 kg/h of generator CO. "
        f"ppm = ({'10^value' if base == '10' else 'exp(value)'} - {ud['ppm_floor']}) * kgPerHour, clipped at 0.")
    return spec


def read_feature_docs(path, names):
    """Optional: pull a one-line description for each feature out of FEATURE_SPEC.md (markdown table rows
    such as | 1 | `f_gen_dist_house_m` | m | Distance from ... |). Missing file -> no descriptions, fine."""
    docs = {}
    if not os.path.exists(path):
        return docs
    wanted = set(names)
    for line in open(path, encoding="utf-8"):
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        for i, c in enumerate(cells):
            name = c.strip("`* ")
            if name in wanted and name not in docs:
                rest = [x for x in cells[i + 1:] if x]
                unit = f"[{rest[0]}] " if len(rest) >= 2 else ""
                docs[name] = (unit + (rest[-1] if rest else "")).replace("`", "")[:300]
                break
    return docs


# ----------------------------------------------------------------------------------------------
# 3. A tiny Core ML tree-ensemble evaluator (reads the saved protobuf, not the xgboost file)
# ----------------------------------------------------------------------------------------------
def spec_to_arrays(spec):
    """Turn the protobuf trees into numpy arrays so we can evaluate thousands of rows quickly."""
    from coremltools.proto import TreeEnsemble_pb2 as TE
    te = spec.treeEnsembleRegressor.treeEnsemble
    LT = TE.TreeEnsembleParameters.TreeNode.BranchOnValueLessThan
    LEAF = TE.TreeEnsembleParameters.TreeNode.LeafNode
    trees = {}
    for node in te.nodes:
        trees.setdefault(node.treeId, []).append(node)
    out = []
    for tid in sorted(trees):
        nodes = trees[tid]
        size = max(n.nodeId for n in nodes) + 1
        is_leaf = np.zeros(size, bool)
        feat = np.zeros(size, np.int64)
        thr = np.zeros(size, np.float64)
        tchild = np.zeros(size, np.int64)
        fchild = np.zeros(size, np.int64)
        miss_true = np.zeros(size, bool)
        value = np.zeros(size, np.float64)
        for n in nodes:
            i = n.nodeId
            if n.nodeBehavior == LEAF:
                is_leaf[i] = True
                value[i] = sum(e.evaluationValue for e in n.evaluationInfo)
                tchild[i] = fchild[i] = i
            elif n.nodeBehavior == LT:
                feat[i], thr[i] = n.branchFeatureIndex, n.branchFeatureValue
                tchild[i], fchild[i] = n.trueChildNodeId, n.falseChildNodeId
                miss_true[i] = n.missingValueTracksTrueChild
            else:
                raise ValueError("Unexpected branch mode in spec")
        out.append((is_leaf, feat, thr, tchild, fchild, miss_true, value))
    base = list(te.basePredictionValue)
    assert spec.treeEnsembleRegressor.postEvaluationTransform == 0, "expected NoTransform"
    return out, base[0]


def evaluate_spec(arrays, base, X):
    """Core ML rule at each branch: NaN -> follow missingValueTracksTrueChild; else x < threshold -> true child.
    Comparison done in float64 (doubles), the way Core ML stores the numbers."""
    X = np.asarray(X, np.float64)
    rows = np.arange(len(X))
    total = np.full(len(X), base, np.float64)
    for is_leaf, feat, thr, tchild, fchild, miss_true, value in arrays:
        node = np.zeros(len(X), np.int64)
        while True:
            active = ~is_leaf[node]
            if not active.any():
                break
            x = X[rows, feat[node]]
            go_true = np.where(np.isnan(x), miss_true[node], x < thr[node])
            nxt = np.where(go_true, tchild[node], fchild[node])
            node = np.where(active, nxt, node)
        total += value[node]
    return total


# ----------------------------------------------------------------------------------------------
# 4. Test rows
# ----------------------------------------------------------------------------------------------
def make_test_rows(trees, n_features, rng, n=10_000, train_sample=None):
    """Random + edge-case rows. All values are float32-representable (Swift rounds inputs to Float)."""
    # every (feature, threshold) pair used anywhere in the model
    pairs = []
    for t in trees:
        for l, f, c in zip(t["left_children"], t["split_indices"], t["split_conditions"]):
            if l != -1:
                pairs.append((int(f), np.float32(c)))
    pairs = np.array(pairs, dtype=object)
    thr_by_feat = {}
    for f, c in pairs:
        thr_by_feat.setdefault(f, []).append(c)

    # a realistic spread per feature: use the thresholds' own range (works without training data)
    lo = np.array([min(thr_by_feat.get(f, [0.0])) for f in range(n_features)], np.float64)
    hi = np.array([max(thr_by_feat.get(f, [1.0])) for f in range(n_features)], np.float64)
    span = np.maximum(hi - lo, 1e-3)

    def random_rows(k):
        return lo - 0.2 * span + rng.random((k, n_features)) * 1.4 * span

    parts, kinds = [], []
    n_rand = n * 3 // 10
    R = random_rows(n_rand)
    if train_sample is not None and len(train_sample):
        m = min(len(train_sample), n_rand // 2)
        R[:m] = train_sample[rng.choice(len(train_sample), m, replace=False)]
    parts.append(R); kinds += ["random"] * n_rand

    # rows with 1-4 features set EXACTLY on a threshold, or one float32 step below/above it
    n_thr = n * 5 // 10
    T = random_rows(n_thr)
    for r in range(n_thr):
        for _ in range(rng.integers(1, 5)):
            f, c = pairs[rng.integers(len(pairs))]
            mode = rng.integers(3)
            c = np.float32(c)
            if mode == 1:
                c = np.nextafter(c, np.float32(-np.inf))
            elif mode == 2:
                c = np.nextafter(c, np.float32(np.inf))
            T[r, f] = c
    parts.append(T); kinds += ["threshold"] * n_thr

    # missing values: some NaN, many NaN, all NaN
    n_nan = n - n_rand - n_thr - 200
    N = random_rows(n_nan)
    for r in range(n_nan):
        p = [0.05, 0.3, 0.8][r % 3]
        N[r, rng.random(n_features) < p] = np.nan
    N[0, :] = np.nan
    parts.append(N); kinds += ["nan"] * n_nan

    # extreme magnitudes
    E = random_rows(200)
    E[rng.random(E.shape) < 0.3] = 1e30
    E[rng.random(E.shape) < 0.3] = -1e30
    E[0, :] = 0.0
    parts.append(E); kinds += ["extreme"] * 200

    X = np.vstack(parts).astype(np.float32).astype(np.float64)   # float32-representable
    return X, np.array(kinds)


# ----------------------------------------------------------------------------------------------
# main
# ----------------------------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--model", default=os.path.join(HERE, "genspot_xgb.json"))
    ap.add_argument("--features", default=os.path.join(HERE, "feature_order.json"))
    ap.add_argument("--out", default=os.path.join(HERE, "GenSpotCO.mlmodel"))
    ap.add_argument("--parity-csv", default=os.path.join(HERE, "parity_rows.csv"))
    ap.add_argument("--parity-csv-rows", type=int, default=3000)
    ap.add_argument("--ppm-floor", type=float, default=None,
                    help="target was log(ppm + floor). Default: read from feature_order.json / TARGET doc, else 1.0")
    ap.add_argument("--log-base", default=None, choices=["e", "10"], help="default: read from feature_order.json, else e")
    ap.add_argument("--version", default="1.0")
    ap.add_argument("--use-best-iteration", action="store_true",
                    help="keep only trees up to best_iteration (if training used early stopping)")
    ap.add_argument("--n-test", type=int, default=10_000)
    ap.add_argument("--train-sample", default=None, help="optional .parquet/.csv of real feature rows for tests")
    args = ap.parse_args()

    import xgboost as xgb

    raw, objective, base_score, trees, xgb_names, attributes = load_xgb_json(args.model)
    names, fo_extra = load_feature_order(args.features)
    if xgb_names and list(xgb_names) != names:
        raise SystemExit(f"feature_order.json does not match the model's own feature names:\n{names}\n{xgb_names}")
    n_feat = int(raw["learner"]["learner_model_param"]["num_feature"])
    if n_feat != len(names):
        raise SystemExit(f"Model has {n_feat} features but feature_order.json lists {len(names)}")
    if objective not in IDENTITY_OBJECTIVES:
        raise SystemExit(f"Objective {objective} has a link function (exp/logistic). Not supported here.")

    # target transform: CLI > feature_order.json fields > defaults
    floor = args.ppm_floor
    log_base = args.log_base
    tgt = fo_extra.get("target", {}) if isinstance(fo_extra.get("target"), dict) else fo_extra
    if floor is None:
        for k in ("ppm_floor", "floor", "log_floor", "epsilon", "eps"):
            if k in tgt:
                floor = float(tgt[k]); break
    if log_base is None:
        lb = str(tgt.get("log_base", tgt.get("transform", "e")))
        log_base = "10" if "10" in lb else "e"
    if floor is None:
        floor = 1.0
        print("WARNING: ppm floor not documented anywhere I looked; using 1.0. Pass --ppm-floor to fix.")

    # safety margin from training (train.py): only for the ">= 70 ppm" higher-risk check
    # train.py gives two kinds, each per generator size in kg/h:
    #   spot: "could ANY room reach 70 ppm with the generator here?" (worst room x multiplier >= 70)
    #   room: the same test for one room on its own
    sm = fo_extra.get("safety_margin", {}) if isinstance(fo_extra.get("safety_margin"), dict) else {}
    if "spot_multiplier" in sm or "room_multiplier" in sm:
        safety = {"spot": {str(k): float(v) for k, v in sm.get("spot_multiplier", {}).items()},
                  "room": {str(k): float(v) for k, v in sm.get("room_multiplier", {}).items()}}
    elif "multiplier" in sm:                                   # older single-number format
        safety = {"spot": {"any": float(sm["multiplier"])}, "room": {"any": float(sm["multiplier"])}}
    else:
        safety = {"spot": {}, "room": {}}
        print("note: no safety_margin in feature_order.json; the app will use multiplier 1")
    print(f"safety margins stored in the model: {safety}")

    n_trees = None
    if args.use_best_iteration and "best_iteration" in attributes:
        n_trees = int(attributes["best_iteration"]) + 1
    if "best_iteration" in attributes and not args.use_best_iteration:
        print(f"note: model has best_iteration={attributes['best_iteration']} but all {len(trees)} trees are "
              "exported (same as Booster.predict on the saved file). Use --use-best-iteration to cut.")

    booster = xgb.Booster()
    booster.load_model(args.model)
    booster.set_param({"nthread": 4})
    used_trees = trees if n_trees is None else trees[:n_trees]
    iter_range = (0, 0) if n_trees is None else (0, n_trees)

    sha = hashlib.sha256(open(args.model, "rb").read()).hexdigest()[:16]
    metadata = {
        "author": "eric / GenSpot",
        "short_description": (
            "GenSpot surrogate model: predicts the peak indoor carbon monoxide in one room from a portable "
            "generator running outside, for 1 kg/h of CO. One row per room. Output is "
            f"log{'10' if log_base == '10' else ''}(peak ppm + {floor:g}). "
            "Gradient-boosted trees (XGBoost) trained on NIST CONTAM simulations. Not a safety device: "
            "always use a CO alarm."),
        "license": ("Model by eric / GenSpot (Presidential AI Challenge entry). Training data are simulations "
                    "run with NIST CONTAM (public-domain software from the U.S. National Institute of "
                    "Standards and Technology) and NIST house models; NIST does not endorse this model."),
        "version": args.version,
        "user_defined": {
            "feature_order": json.dumps(names),
            "output_name": OUTPUT_NAME,
            "target_transform": str(tgt.get("transform",
                                            f"log{'' if log_base == 'e' else '10'}(peak_ppm_per_kg_per_h + ppm_floor)")),
            "log_base": log_base,
            "ppm_floor": repr(floor),
            "scale_by_kg_per_hour": "true",
            "to_ppm": str(tgt.get("to_ppm", "ppm = (base**value - ppm_floor) * kg_per_h, clip at 0")),
            "safety_margin_json": json.dumps(safety),
            "safety_margin_use": str(sm.get("how_to_use",
                                     "higher-risk if ppm * multiplier >= 70 (the >= 70 check only)")),
            "inputs_rounded_to_float32": "true",
            # Round 2: the full Lower / Can't tell / Higher rule and its multipliers (see ship.py), the
            # training range of every feature (answer "Can't tell" outside it), and where the data came from.
            "model_role": str(fo_extra.get("role", "central estimate")),
            "decision_json": json.dumps(fo_extra.get("decision", {}), default=float),
            "feature_ranges_json": json.dumps({k: [v.get("min"), v.get("max")] for k, v in
                                               (fo_extra.get("feature_ranges") or {}).items()}),
            # Round 3: which side of each feature's training range blocks a LOWER answer (never HIGHER).
            # {feature: [block_lower_below, block_lower_above]}; full reasons in feature_order.json range_policy.
            "range_policy_json": json.dumps({k: [bool(v.get("block_lower_below", True)), bool(v.get("block_lower_above", True))]
                                             for k, v in ((fo_extra.get("range_policy") or {}).get("features") or {}).items()}),
            # out of range only beyond [min - tol, max + tol], tol = this fraction x (max - min)
            "range_tolerance_fraction": str((fo_extra.get("range_policy") or {}).get("tolerance_fraction_of_range", 0.0)),
            "training_table_sha256": str(fo_extra.get("table_sha256", "")),
            "features_code_sha1": str(fo_extra.get("features_code_sha1", "")),
            "plume_params_features": str(fo_extra.get("plume_params_features", "")),
            "xgboost_objective": objective,
            "xgboost_version": ".".join(map(str, raw.get("version", []))),
            "base_score": repr(base_score),
            "n_trees": str(len(used_trees)),
            "source_model_sha256_16": sha,
            "exported_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        },
    }

    # the starting value (margin) is base_score for identity objectives; double-check against xgboost itself
    base_margin = base_score
    docs = read_feature_docs(os.path.join(os.path.dirname(os.path.abspath(args.features)), "FEATURE_SPEC.md"), names)
    print(f"feature descriptions found in FEATURE_SPEC.md: {len(docs)}/{len(names)}")
    spec = build_spec(used_trees, names, base_margin, metadata, feature_docs=docs, n_trees=None)

    import coremltools as ct
    from coremltools.models.utils import save_spec
    tmp_out = "/tmp/_genspot_export_" + os.path.basename(args.out)
    save_spec(spec, tmp_out)
    with open(tmp_out, "rb") as fsrc, open(args.out, "wb") as fdst:
        fdst.write(fsrc.read())
    size_kb = os.path.getsize(tmp_out) / 1024
    print(f"wrote {args.out}  ({size_kb:.0f} KB, {len(used_trees)} trees, {len(names)} inputs, "
          f"base_score={base_score:.7g}, objective={objective})")

    # ---------------- parity: reload the saved file and walk it ----------------
    reloaded = ct.utils.load_spec(tmp_out)
    arrays, base = spec_to_arrays(reloaded)
    rng = np.random.default_rng(12345)
    train_sample = None
    if not args.train_sample and isinstance(fo_extra.get("table"), str) and os.path.exists(fo_extra["table"]):
        args.train_sample = fo_extra["table"]          # train.py records the training table's path
    if args.train_sample:
        print(f"using real feature rows from {args.train_sample} for half of the random test rows")
        import pandas as pd
        df = pd.read_parquet(args.train_sample, columns=names) if args.train_sample.endswith(".parquet") else pd.read_csv(args.train_sample)
        train_sample = df[names].to_numpy(np.float64)
    X, kinds = make_test_rows(used_trees, len(names), rng, n=args.n_test, train_sample=train_sample)

    dm = xgb.DMatrix(X.astype(np.float32), feature_names=names, missing=np.nan)
    want = booster.predict(dm, iteration_range=iter_range).astype(np.float64)
    want_margin = booster.predict(dm, output_margin=True, iteration_range=iter_range).astype(np.float64)
    if np.max(np.abs(want - want_margin)) > 1e-6:
        raise SystemExit("xgboost applies a link function after the trees; this exporter assumes none.")
    got = evaluate_spec(arrays, base, X)

    # leaf-path check: compare which leaf each tree picks (exact, no float tolerance needed)
    leaves_xgb = booster.predict(dm, pred_leaf=True, iteration_range=iter_range).reshape(len(X), -1)
    leaves_cm = coreml_leaf_ids(arrays, X)
    path_mismatch = int((leaves_xgb != leaves_cm).any(axis=1).sum())

    err = np.abs(got - want)
    print(f"\nPARITY (Core ML spec walked in Python vs xgboost Booster.predict), {len(X)} rows:")
    print(f"  rows with any tree taking a different leaf: {path_mismatch}")
    print(f"  max abs error  : {err.max():.3e}   (log units)")
    print(f"  mean abs error : {err.mean():.3e}")
    for k in np.unique(kinds):
        m = kinds == k
        print(f"    {k:9s} n={m.sum():5d}  max abs err {err[m].max():.3e}")
    ppm_rel = np.abs(np.expm1(err)) if log_base == "e" else np.abs(10 ** err - 1)
    print(f"  worst relative error in (ppm+floor): {ppm_rel.max():.2e}")

    # what if the app forgot to round inputs to Float? (fresh double rows, not float32-representable)
    Xd = make_test_rows(used_trees, len(names), np.random.default_rng(7), n=2000)[0]
    Xd = Xd + (rng.random(Xd.shape) - 0.5) * 1e-7 * np.maximum(np.abs(Xd), 1)
    w2 = booster.predict(xgb.DMatrix(Xd.astype(np.float32), feature_names=names), iteration_range=iter_range)
    g_unrounded = evaluate_spec(arrays, base, Xd)
    g_rounded = evaluate_spec(arrays, base, Xd.astype(np.float32).astype(np.float64))
    print(f"  (doubles NOT rounded to Float first: max err {np.abs(g_unrounded - w2).max():.3e}; "
          f"rounded: {np.abs(g_rounded - w2).max():.3e})")

    # ---------------- CSV for the Mac check ----------------
    k = min(args.parity_csv_rows, len(X))
    pick = np.sort(rng.choice(len(X), k, replace=False))
    tmp_csv = "/tmp/_genspot_parity_rows.csv"
    with open(tmp_csv, "w") as f:
        f.write(",".join(names + ["row_kind", "expected_" + OUTPUT_NAME]) + "\n")
        for i in pick:
            vals = ["nan" if math.isnan(v) else "%.9g" % v for v in X[i]]
            f.write(",".join(vals + [kinds[i], "%.9g" % want[i]]) + "\n")
    with open(tmp_csv, "rb") as fsrc, open(args.parity_csv, "wb") as fdst:
        fdst.write(fsrc.read())
    print(f"wrote {args.parity_csv} ({k} rows) for model/coreml_parity_check.py on a Mac")
    return 0 if path_mismatch == 0 and err.max() < 1e-4 else 1


def coreml_leaf_ids(arrays, X):
    """Which node index each tree ends at (same numbering as xgboost, since we copied ids 1:1)."""
    X = np.asarray(X, np.float64)
    rows = np.arange(len(X))
    out = np.zeros((len(X), len(arrays)), np.int64)
    for t, (is_leaf, feat, thr, tchild, fchild, miss_true, value) in enumerate(arrays):
        node = np.zeros(len(X), np.int64)
        while (~is_leaf[node]).any():
            x = X[rows, feat[node]]
            go_true = np.where(np.isnan(x), miss_true[node], x < thr[node])
            node = np.where(is_leaf[node], node, np.where(go_true, tchild[node], fchild[node]))
        out[:, t] = node
    return out


if __name__ == "__main__":
    sys.exit(main())
