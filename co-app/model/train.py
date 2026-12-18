"""
ROUND-1 SCRIPT (kept for the record). The shipped round-2 model is made by ship.py and tested by
calibrate.py; running this file would overwrite feature_order.json in the round-1 format (room multipliers).

train.py - train the GenSpot surrogate model that ships in the iPhone app.

    /tmp/venv/bin/python train.py --table ../data/features/rooms_v2.parquet

What it does, step by step
--------------------------
1. Reads the per-room feature table (one row = one room in one simulated
   generator placement; the answer column is CONTAM's peak CO in that room
   for a 1 kg/h generator).
2. Turns the answer into log10(ppm + 0.05) so small and large values matter
   equally (see genspot_common.py).
3. Hyperparameter search: tries --n-configs random settings (tree depth,
   learning rate, ...). Each setting is scored by leave-one-house-out over
   the training houses: train on 5 houses, test on the 6th, repeat. The best
   average wins. The number of trees comes from early stopping, capped at 500.
4. Safety margin: re-runs leave-one-house-out with the winning settings on
   every row, so each room is predicted by a model that never saw its house.
   From those predictions it finds the smallest multiplier that would have
   caught all but --miss-rate of the rooms (and, separately, the generator
   spots, judged by their worst room) that CONTAM put at >= 70 ppm - one
   multiplier per generator size (1 kg/h and 0.15 kg/h). The app uses the
   margin only for the warning "could this reach the higher-risk line?",
   never for the number it shows.
5. Trains the final model on ALL houses with the winning settings and saves:
     genspot_xgb.json       the trees, in XGBoost's own JSON format
     feature_order.json     feature names in the exact order the model expects,
                            the target transform, hyperparameters, monotonic
                            constraints and the safety margin.
   (--target mean trains the 8-hour-average model instead: genspot_xgb_mean.json.)

Monotonic constraints (on by default, --no-monotone turns them off): the
model is forced so that moving the generator further away can never raise the
predicted CO, and more outdoor CO at the room's openings can never lower it.
validate.py measures what this costs in accuracy.
"""
import argparse
import datetime
import json
import os
import time

import numpy as np

import genspot_common as gc

HERE = os.path.dirname(os.path.abspath(__file__))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--table", required=True)
    ap.add_argument("--features", default=None)
    ap.add_argument("--target", default="peak", choices=list(gc.TARGETS))
    ap.add_argument("--n-configs", type=int, default=8)
    ap.add_argument("--search-rows", type=int, default=120000,
                    help="hyperparameter search uses a random subset of whole cases of about this many rows")
    ap.add_argument("--no-monotone", action="store_true")
    ap.add_argument("--miss-rate", type=float, default=0.0,
                    help="share of >=70 ppm rooms/spots the margin may still miss in leave-one-house-out (0 = none)")
    ap.add_argument("--out", default=HERE)
    a = ap.parse_args()

    t0 = time.time()
    df, features = gc.load_table(a.table, a.features)
    target_col = gc.TARGETS[a.target]
    mono, applied = gc.monotone_vector(features, enabled=not a.no_monotone)
    print("table: %d rooms, %d cases, houses: %s" % (len(df), df.case_id.nunique(),
                                                     sorted(df.house_label.unique())))
    print("monotonic constraints:", applied or "none")

    # --- 3. hyperparameter search (leave-one-house-out inside the data) ---
    params, n_trees, cv_rmse = gc.tune(df, features, target_col, mono, n_configs=a.n_configs,
                                       max_rows=a.search_rows, verbose=True)
    print("best:", params, "trees:", n_trees, "LOHO rmse log10 (search subset): %.4f" % cv_rmse)

    # --- 4. safety margin from out-of-fold (unseen-house) predictions ---
    oof = gc.inner_oof(df, features, target_col, params, n_trees, mono)
    cv_rmse = float(np.sqrt(np.mean((oof - gc.to_log(df[target_col].to_numpy())) ** 2)))
    allm = gc.margins_from_oof(df[target_col].to_numpy(), oof, df["case_id"].to_numpy())
    mult = {lvl: {g: {r: round(10 ** m, 2) for r, m in d.items()} for g, d in v.items()}
            for lvl, v in allm.items()}
    rate = "%g" % a.miss_rate
    print("safety multipliers (allowed LOHO miss rate %s):" % rate)
    for lvl in mult:
        for g in mult[lvl]:
            print("   %-4s %5s kg/h  x%.2f   (all rates: %s)" % (lvl, g, mult[lvl][g][rate], mult[lvl][g]))

    # --- 5. final model on all houses ---
    X = df[features].to_numpy(dtype=np.float32)
    y = gc.to_log(df[target_col].to_numpy())
    model = gc.make_model(params, n_trees, mono)
    model.fit(X, y)
    booster = model.get_booster()
    booster.feature_names = list(features)          # names travel with the model file

    suffix = "" if a.target == "peak" else "_" + a.target
    model_path = os.path.join(a.out, "genspot_xgb%s.json" % suffix)
    booster.save_model(model_path)
    train_rmse = float(np.sqrt(np.mean((model.predict(X) - y) ** 2)))

    meta = {
        "features": list(features),
        "target": {
            "column": target_col,
            "transform": "log10(ppm_at_1kg_per_h + ppm_floor)",
            "log_base": "10",
            "ppm_floor": gc.PPM_FLOOR,
            "to_ppm": "ppm = (10**prediction - ppm_floor) * generator_kg_per_h  (clip at 0)",
        },
        "safety_margin": {
            "allowed_loho_miss_rate": a.miss_rate,
            "spot_multiplier": {g: mult["spot"][g][rate] for g in mult["spot"]},
            "room_multiplier": {g: mult["room"][g][rate] for g in mult["room"]},
            "multipliers_by_allowed_miss_rate": mult,
            "how_to_use": (
                "Keys are generator sizes in kg/h. Never show a multiplied number as the room's CO. "
                "spot_multiplier: for 'could ANY room reach 70 ppm with the generator here?' - "
                "take the highest predicted room ppm for the spot, multiply, compare with 70. "
                "room_multiplier: the same test for one room on its own (much larger, because single "
                "rooms of an unseen house are harder than the worst room). For generator sizes between "
                "0.15 and 1 kg/h use the larger of the two multipliers. Sized from leave-one-house-out "
                "predictions on all 6 houses so that at most allowed_loho_miss_rate of the rooms/spots "
                "CONTAM put at >= 70 ppm would still be called below 70."),
        },
        "risk_rules_ppm": {"higher_at_or_above": gc.HIGH_PPM, "lower_below": gc.LOW_PPM},
        "hyperparameters": dict(params, n_estimators=n_trees, tree_method="hist",
                                objective="reg:squarederror"),
        "monotone_constraints": applied,
        "loho_rmse_log10_all_rows": round(cv_rmse, 4),
        "train_rmse_log10": round(train_rmse, 4),
        "n_rows": int(len(df)), "n_cases": int(df.case_id.nunique()),
        "houses": sorted(map(str, df.base_house.unique())),
        "table": os.path.abspath(a.table),
        "xgboost_version": __import__("xgboost").__version__,
        "trained_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    fo_path = os.path.join(a.out, "feature_order%s.json" % suffix)
    with open(fo_path, "w") as f:
        json.dump(meta, f, indent=1)
    print("saved %s (%d trees, depth <= %d) and %s in %.1f min" % (
        model_path, n_trees, params["max_depth"], fo_path, (time.time() - t0) / 60))


if __name__ == "__main__":
    main()
