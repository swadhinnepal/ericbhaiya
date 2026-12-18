import sys, os, json, glob
import numpy as np, pandas as pd
sys.path.insert(0, "/mnt/project-files/co-app/model")
import genspot_common as gc
import xgboost as xgb
PD = "/tmp/v4work/probes_v4"
OUTER = sys.argv[1] if len(sys.argv) > 1 else "/tmp/v4work/outer_v3"
REF = {"wind": "0.0", "size": "0.55", "ceiling": "0.9", "leak": "0.6", "temp": "hot0", "windows": "6", "distance": "20.0"}
REF_HI = {"wind": "10.0", "size": "1.25", "ceiling": "1.2", "leak": "2.0", "temp": "cold32", "windows": "6", "distance": "20.0"}
models = {}
if os.path.exists(os.path.join(OUTER, "features.json")):
    feats = json.load(open(os.path.join(OUTER, "features.json")))["features"]
    for p in glob.glob(os.path.join(OUTER, "outer_wo_*.json")):
        b = xgb.Booster(); b.load_model(p)
        models[os.path.basename(p)[9:-5]] = b
summary = {}
for f in sorted(glob.glob(os.path.join(PD, "*.parquet"))):
    name = os.path.basename(f)[:-8]
    df = pd.read_parquet(f)
    if models:
        df["pred"] = np.nan
        for h, b in models.items():
            m = df["house"].str.replace(".prj", "", regex=False) == h
            if m.any():
                df.loc[m, "pred"] = gc.from_log(b.predict(xgb.DMatrix(df.loc[m, feats].to_numpy(np.float32), feature_names=feats)))
    g = df.groupby(["base_id", "value"]).agg(y=("y", "max"), yu=("y_upper", "max"), d=("d_out", "first"),
                                              pred=("pred", "max") if models else ("y", "max"),
                                              vol=("f_house_volume_m3", "first"), wall=("f_house_ext_wall_len_m", "first"),
                                              nwin=("f_house_n_open_win", "first"), ach=("ach", "first"),
                                              tdiff=("f_temp_diff_c", "first"), rarea=("f_room_area_m2", "min")).reset_index()
    vals = list(pd.unique(df["value"]))
    print("\n== %s  (%d base situations)" % (name, g.base_id.nunique()))
    out = {}
    for ref in sorted({REF[name], REF_HI[name]}):
        base = g[g.value == ref].set_index("base_id")
        for v in vals:
            x = g[g.value == v].set_index("base_id")
            j = x.merge(base, left_index=True, right_index=True, suffixes=("", "_ref"))
            ok = (j["y_ref"] > 0.05) | (j["y"] > 0.05)
            j = j[ok]
            r = np.log10((j["yu"] + 0.05) / (j["yu_ref"] + 0.05))
            rc = np.log10((j["y"] + 0.05) / (j["y_ref"] + 0.05))
            line = {"n": int(len(j)), "median_ratio_upper": float(10 ** np.median(r)),
                    "share_higher_than_ref": float((r > np.log10(1.02)).mean()),
                    "p90_ratio_upper": float(10 ** np.quantile(r, 0.9)),
                    "median_ratio_central": float(10 ** np.median(rc))}
            far = j["d"] >= 6.1
            if far.any():
                rf = r[far]
                line.update({"far_n": int(far.sum()), "far_median_ratio_upper": float(10 ** np.median(rf)),
                             "far_share_higher": float((rf > np.log10(1.02)).mean()), "far_p90_ratio_upper": float(10 ** np.quantile(rf, 0.9))})
            if models:
                mt = np.log10((j["pred"] + 0.05) / (j["y"] + 0.05))
                line["median_model_over_truth"] = float(10 ** np.median(mt))
                line["p10_model_over_truth"] = float(10 ** np.quantile(mt, 0.1))
            line.update({"median_house_vol": float(j["vol"].median()), "median_ext_wall": float(j["wall"].median()),
                         "median_ach": float(j["ach"].median()), "tdiff": float(j["tdiff"].median()),
                         "min_room_area": float(j["rarea"].median())})
            out["%s vs %s" % (v, ref)] = line
            print("  %-8s vs %-7s n %4d  truth(upper) median x%.3f  p90 x%.2f  higher in %3.0f%%  | far: x%.3f p90 x%.2f higher %3.0f%% | model/truth med x%.2f p10 x%.2f | vol %.0f wall %.0f ach %.2f" % (
                v, ref, line["n"], line["median_ratio_upper"], line["p90_ratio_upper"], 100 * line["share_higher_than_ref"],
                line.get("far_median_ratio_upper", np.nan), line.get("far_p90_ratio_upper", np.nan), 100 * line.get("far_share_higher", np.nan),
                line.get("median_model_over_truth", np.nan), line.get("p10_model_over_truth", np.nan),
                line["median_house_vol"], line["median_ext_wall"], line["median_ach"]))
    summary[name] = out
json.dump(summary, open("/tmp/v4work/probe_summary_v4phys.json", "w"), indent=1)
