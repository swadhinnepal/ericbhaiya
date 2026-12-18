"""Decision-relevant view of the physics probes: far spots only (>= 6.1 m, where Lower can be said).
For each probe value: truth/prediction tail (how much the model under-predicts the worst room), and how
often the v3 app rule (shipped m9) would have said Lower while CONTAM (upper) reaches 9 ppm."""
import sys, os, json, glob
import numpy as np, pandas as pd
sys.path.insert(0, "/mnt/project-files/co-app/model")
import genspot_common as gc, xgboost as xgb
OUTER = sys.argv[1]
M9 = {1.0: 113.678, 0.15: 27.843}
M70 = {1.0: 102.62, 0.15: 46.904}
feats = json.load(open(os.path.join(OUTER, "features.json")))["features"]
models = {}
for p in glob.glob(os.path.join(OUTER, "outer_wo_*.json")):
    b = xgb.Booster(); b.load_model(p); models[os.path.basename(p)[9:-5]] = b
res = {}
for f in sorted(glob.glob("/tmp/v4work/probes/*.parquet")):
    name = os.path.basename(f)[:-8]
    df = pd.read_parquet(f)
    df["pred"] = np.nan
    for h, b in models.items():
        m = df["house"].str.replace(".prj", "", regex=False) == h
        df.loc[m, "pred"] = gc.from_log(b.predict(xgb.DMatrix(df.loc[m, feats].to_numpy(np.float32), feature_names=feats)))
    g = df.groupby(["base_id", "value"]).agg(yu=("y_upper", "max"), pred=("pred", "max"), d=("d_out", "first")).reset_index()
    g = g[g.d >= 6.1]
    print("\n== %s (far spots)" % name)
    res[name] = {}
    for v in pd.unique(df["value"]):
        x = g[g.value == v]
        r = np.log10((x.yu + 0.05) / (x.pred + 0.05))
        line = {"n": int(len(x)), "q95_truth_over_pred": float(10 ** np.quantile(r, 0.95)),
                "max_truth_over_pred": float(10 ** r.max())}
        for gen in (1.0, 0.15):
            hot9 = x.yu * gen >= 9
            lower = (x.pred * gen * M9[gen] < 9) & ~(x.pred * gen * M70[gen] >= 70)
            line["n_ge9_%g" % gen] = int(hot9.sum())
            line["lower_%g" % gen] = int(lower.sum())
            line["wrong_lower_%g" % gen] = int((hot9 & lower).sum())
            # largest multiplier any >= 9 ppm spot needed (what m9 would have to be)
            need = (9 / gen) / np.maximum(x.pred[hot9], 1e-6)
            line["max_needed_m9_%g" % gen] = float(need.max()) if hot9.any() else 0.0
        res[name][v] = line
        print("  %-7s n %3d  truth/pred q95 x%6.2f max x%8.1f | 1 kg/h: >=9 %3d Lower %3d wrong %d need m9 %7.1f | 0.15: >=9 %3d Lower %3d wrong %d need m9 %6.1f" % (
            v, line["n"], line["q95_truth_over_pred"], line["max_truth_over_pred"], line["n_ge9_1"], line["lower_1"],
            line["wrong_lower_1"], line["max_needed_m9_1"], line["n_ge9_0.15"], line["lower_0.15"],
            line["wrong_lower_0.15"], line["max_needed_m9_0.15"]))
json.dump(res, open("/tmp/v4work/probe_far_summary.json", "w"), indent=1)
