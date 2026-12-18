import sys, json, numpy as np, pandas as pd
f = sys.argv[1]
df = pd.read_parquet(f)
M9 = {1.0: 113.678, 0.15: 27.843}; M70 = {1.0: 102.62, 0.15: 46.904}
out = {}
for how in ("orig", "half", "floor"):
    r = np.log10((df["pred_" + how] + 0.05) / (df["pred_orig"] + 0.05))
    t = np.log10((df.truth_upper + 0.05) / (df["pred_" + how] + 0.05))
    far = df.d >= 6.1
    line = {"n_rooms_median": float(df["n_" + how].median()),
            "pred_vs_orig_median": float(10 ** np.median(r)), "pred_vs_orig_p10": float(10 ** np.quantile(r, 0.1)),
            "share_pred_lower_than_orig": float((r < -0.01).mean()),
            "truth_over_pred_q95_far": float(10 ** np.quantile(t[far], 0.95)), "truth_over_pred_max_far": float(10 ** t[far].max())}
    for g in (1.0, 0.15):
        hot9 = far & (df.truth_upper * g >= 9)
        p = df["pred_" + how] * g
        low = far & (p * M9[g] < 9) & ~(p * M70[g] >= 70)
        hot70 = df.truth_upper * g >= 70
        line["far_ge9_%g" % g] = int(hot9.sum()); line["lower_%g" % g] = int(low.sum())
        line["wrong_lower_%g" % g] = int((hot9 & low).sum())
        line["ge70_not_higher_%g" % g] = int((hot70 & ~(p * M70[g] >= 70)).sum())
        line["n_ge70_%g" % g] = int(hot70.sum())
        need = (9 / g) / np.maximum(df.loc[hot9, "pred_" + how], 1e-6)
        line["max_needed_m9_%g" % g] = float(need.max()) if hot9.any() else 0
    out[how] = line
    print(how, json.dumps({k: round(v, 3) for k, v in line.items()}))
json.dump(out, open(f.replace(".parquet", "_summary.json"), "w"), indent=1)
