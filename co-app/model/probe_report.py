"""
probe_report.py - turn the CONTAM range probes into the evidence table of the range policy.
For each probe (one input moved across its training boundary, everything else fixed, ~300 situations):
  physics : worst-room CONTAM peak (upper label) at each value / at the boundary value, median and p90,
            over all spots and over spots >= 6.1 m (where Lower can be said); share of situations higher
  model   : the leave-one-house-out model that never saw the house, on spots >= 6.1 m: q95 of
            truth/prediction (how far the model under-predicts the worst room) and the multiplier m9 a
            Lower call would have needed for every >= 9 ppm spot (shipped m9: see decision block)
  /tmp/venv/bin/python probe_report.py --probes DIR --outer DIR --refs '{"size": "0.55", ...}' --md out.md --json out.json
"""
import argparse, glob, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numpy as np, pandas as pd, xgboost as xgb
import genspot_common as gc

LABEL = {"wind": "wind speed (m/s)", "size": "plan scale sx = sy", "ceiling": "ceiling factor",
         "leak": "leak factor", "temp": "indoor - outdoor", "windows": "open windows",
         "distance": "distance to outline (m)"}
TEMP = {"hot-6": "-6 C (hot day, indoor colder)", "hot-3": "-3 C", "hot0": "0 C", "cold32": "32 C",
        "cold42": "42 C", "cold52": "52 C"}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--probes", required=True)
    ap.add_argument("--outer", required=True)
    ap.add_argument("--refs", required=True, help='json {probe: [boundary values]}')
    ap.add_argument("--m9", default='{"1": 113.678, "0.15": 27.843}')
    ap.add_argument("--md", required=True)
    ap.add_argument("--json", required=True)
    ap.add_argument("--title", default="")
    a = ap.parse_args()
    refs = json.loads(a.refs)
    m9 = {float(k): v for k, v in json.loads(a.m9).items()}
    feats = json.load(open(os.path.join(a.outer, "features.json")))["features"]
    models = {}
    for p in glob.glob(os.path.join(a.outer, "outer_wo_*.json")):
        b = xgb.Booster(); b.load_model(p); models[os.path.basename(p)[9:-5]] = b
    md = ["### %s" % a.title if a.title else ""]
    allres = {}
    for f in sorted(glob.glob(os.path.join(a.probes, "*.parquet"))):
        name = os.path.basename(f)[:-8]
        if name not in refs:
            continue
        df = pd.read_parquet(f)
        df["pred"] = np.nan
        for h, b in models.items():
            m = (df["house"].str.replace(".prj", "", regex=False) == h).to_numpy()
            if m.any():
                df.loc[m, "pred"] = gc.from_log(b.predict(xgb.DMatrix(df.loc[m, feats].to_numpy(np.float32),
                                                                      feature_names=feats)))
        g = df.groupby(["base_id", "value"]).agg(yu=("y_upper", "max"), pred=("pred", "max"),
                                                  d=("d_out", "first")).reset_index()
        vals = list(pd.unique(df["value"]))
        for ref in refs[name]:
            base = g[g.value == ref].set_index("base_id")
            md += ["", "**%s, boundary = %s** (%d situations, %d of them >= 6.1 m)" % (
                       LABEL[name], TEMP.get(ref, ref), base.shape[0], int((base.d >= 6.1).sum())), "",
                   "| value | CONTAM worst room vs boundary: median (all spots) | median (>= 6.1 m) | p90 (>= 6.1 m) | higher in (>= 6.1 m) | model: truth/pred q95 (>= 6.1 m) | m9 needed, 1 kg/h | m9 needed, 0.15 kg/h |",
                   "|---|---|---|---|---|---|---|---|"]
            for v in vals:
                x = g[g.value == v].set_index("base_id")
                j = x.merge(base, left_index=True, right_index=True, suffixes=("", "_ref"))
                j = j[(j.yu_ref > 0.05) | (j.yu > 0.05)]
                r = np.log10((j.yu + 0.05) / (j.yu_ref + 0.05))
                far = (j.d >= 6.1).to_numpy()
                xf = x[x.d >= 6.1]
                tp = np.log10((xf.yu + 0.05) / (xf.pred + 0.05))
                need = {}
                for gen in (1.0, 0.15):
                    hot = xf.yu * gen >= 9
                    need[gen] = float(((9 / gen) / np.maximum(xf.pred[hot], 1e-6)).max()) if hot.any() else float("nan")
                line = {"n": int(len(j)), "median_all": float(10 ** np.median(r)),
                        "median_far": float(10 ** np.median(r[far])), "p90_far": float(10 ** np.quantile(r[far], 0.9)),
                        "share_higher_far": float((r[far] > np.log10(1.02)).mean()),
                        "model_q95_truth_over_pred_far": float(10 ** np.quantile(tp, 0.95)),
                        "m9_needed_1": need[1.0], "m9_needed_0.15": need[0.15],
                        "wrong_lower_1": int(((xf.yu >= 9) & (xf.pred * m9[1.0] < 9)).sum()),
                        "wrong_lower_0.15": int(((xf.yu * 0.15 >= 9) & (xf.pred * 0.15 * m9[0.15] < 9)).sum())}
                allres["%s|%s|%s" % (name, ref, v)] = line
                bold = "**" if v == ref else ""
                md.append("| %s%s%s | x%.2f | x%.2f | x%.2f | %.0f %% | x%.1f | %s | %s |" % (
                    bold, TEMP.get(v, v), bold, line["median_all"], line["median_far"], line["p90_far"],
                    100 * line["share_higher_far"], line["model_q95_truth_over_pred_far"],
                    "-" if np.isnan(need[1.0]) else "x%.1f" % need[1.0],
                    "-" if np.isnan(need[0.15]) else "x%.1f" % need[0.15]))
    open(a.md, "w").write("\n".join(md) + "\n")
    json.dump(allres, open(a.json, "w"), indent=1)
    print("wrote", a.md)


if __name__ == "__main__":
    main()
