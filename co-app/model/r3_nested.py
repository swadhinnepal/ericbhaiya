"""
r3_nested.py - round 3: nested leave-one-house-out predictions (6 outer + 15 pair models) for one
feature set / one set of settings. Same procedure as calibrate.py (it reuses its functions), but:
  * --drop removes features (ablation),
  * --params / --ntrees override the round-1 settings (hyperparameter re-check),
  * the cache name says what was run.
  /tmp/venv/bin/python r3_nested.py --table rooms_v4.parquet --tag v4 --name xgb [--drop f_house_n_rooms]
"""
import argparse, json, os, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numpy as np
import genspot_common as gc
import calibrate as cal


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--table", required=True)
    ap.add_argument("--tag", required=True)
    ap.add_argument("--name", default="xgb")
    ap.add_argument("--cache", default="/tmp/v4work/cache")
    ap.add_argument("--drop", default="")
    ap.add_argument("--target", default="y_peak_ppm")
    ap.add_argument("--params", default="", help="json dict overriding calibrate.FIXED_PARAMS")
    ap.add_argument("--ntrees", type=int, default=cal.N_TREES)
    ap.add_argument("--save-outer", default="", help="folder: also save the 6 outer (leave-one-house-out) models")
    a = ap.parse_args()
    df, feats = gc.load_table(a.table)
    drop = [f for f in a.drop.split(",") if f]
    feats = [f for f in feats if f not in drop]
    params = dict(cal.FIXED_PARAMS, **(json.loads(a.params) if a.params else {}))
    X = df[feats].to_numpy(np.float32)
    y = gc.to_log(df[a.target].to_numpy())
    mono, _ = gc.monotone_vector(feats)

    houses = df["base_house"].to_numpy()

    def fp(train, pred):
        m = gc.make_model(params, a.ntrees, mono)
        m.fit(X[train], y[train])
        held = np.unique(houses[~train])
        if a.save_outer and len(held) == 1:
            os.makedirs(a.save_outer, exist_ok=True)
            m.save_model(os.path.join(a.save_outer, "outer_wo_%s.json" % held[0].replace(".prj", "")))
            json.dump({"features": feats}, open(os.path.join(a.save_outer, "features.json"), "w"))
        return m.predict(X[pred])

    path = os.path.join(a.cache, "%s_%s.parquet" % (a.tag, a.name))
    t0 = time.time()
    P = cal.pair_predictions(df, feats, y, fp, a.name, path)
    meta = {"table": a.table, "features": feats, "dropped": drop, "params": params, "ntrees": a.ntrees,
            "target": a.target, "seconds": round(time.time() - t0)}
    json.dump(meta, open(path.replace(".parquet", ".json"), "w"), indent=1)
    print("done", path, meta["seconds"], "s", flush=True)


if __name__ == "__main__":
    main()
