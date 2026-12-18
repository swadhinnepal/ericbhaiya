"""
compare_v2_v3.py - round-2 sanity checks on the v3 training data, and how it differs from v2.

  1. Cautious vs central labels, especially in the regime NIST TN 1666 studied
     (generator straight upwind of the room, wind 3-10 m/s, 4-12 m out). There the cautious
     labels should be at least as high as the central ones: that is what they were fitted for.
  2. v2 -> v3 shift of the labels (by distance, wind, house) and of the features.
  3. Training ranges of every feature (for the app's out-of-range check, senior review M4).

Run:  /tmp/venv/bin/python compare_v2_v3.py [rooms_v3.parquet] [rooms_v2.parquet]
Writes compare_v2_v3.json next to this script and prints a summary.
"""
import json
import os
import sys

import numpy as np
import pandas as pd

HERE = os.path.dirname(os.path.abspath(__file__))
FEAT = os.path.abspath(os.path.join(HERE, "..", "..", "..", "data", "features"))
V3 = sys.argv[1] if len(sys.argv) > 1 else os.path.join(FEAT, "rooms_v3.parquet")
V2 = sys.argv[2] if len(sys.argv) > 2 else os.path.join(FEAT, "rooms_v2.parquet")
sys.path.insert(0, os.path.abspath(os.path.join(HERE, "..", "..")))
import features  # noqa: E402

out = {}
v3 = pd.read_parquet(V3)
if "y_peak_ppm_upper" not in v3.columns:          # tables built before the *_upper columns existed
    v3["y_peak_ppm_upper"] = v3[["y_peak_ppm", "y_peak_ppm_cautious"]].max(axis=1)
print("v3: %d rows, %d cases" % (len(v3), v3.case_id.nunique()))

# ------------------------------------------------------------------ 1. cautious vs central
ratio = (v3.y_peak_ppm_cautious + 0.01) / (v3.y_peak_ppm + 0.01)     # +0.01 ppm: avoid 0/0
regime = ((v3.f_gen_downwind_room > 0.85) & (v3.f_wind_speed_ms >= 3) & (v3.f_wind_speed_ms <= 10)
          & (v3.f_gen_dist_house_m >= 4) & (v3.f_gen_dist_house_m <= 12))
r1666 = ratio[regime]
# strict version: room within ~15 deg of straight downwind AND the wind square onto one of its walls,
# which is the TN 1666 set-up (generator straight out from a window, wind perpendicular to the wall)
strict = regime & (v3.f_gen_downwind_room > 0.966) & (v3.f_room_wind_into_wall > 0.9)
r_strict = ratio[strict]
out["cautious_vs_central"] = {
    "all_rows": {"median_ratio": float(ratio.median()), "share_cautious_ge_central": float((ratio >= 1).mean()),
                 "share_cautious_lt_half_central": float((ratio < 0.5).mean())},
    "tn1666_regime": {"definition": "f_gen_downwind_room > 0.85, wind 3-10 m/s, 4-12 m from the outline",
                      "rows": int(regime.sum()), "median_ratio": float(r1666.median()),
                      "p10_ratio": float(r1666.quantile(0.1)), "p90_ratio": float(r1666.quantile(0.9)),
                      "share_cautious_ge_central": float((r1666 >= 1).mean())},
    "tn1666_regime_strict": {"definition": "as tn1666_regime + f_gen_downwind_room > 0.966 (15 deg) and "
                                           "f_room_wind_into_wall > 0.9",
                             "rows": int(strict.sum()), "median_ratio": float(r_strict.median()),
                             "p10_ratio": float(r_strict.quantile(0.1)), "p90_ratio": float(r_strict.quantile(0.9)),
                             "share_cautious_ge_central": float((r_strict >= 1).mean())},
}
# where is the cautious label LOWER? by distance band, wind blowing generator -> room
aligned = v3.f_gen_downwind_room > 0.85
bands = pd.cut(v3.f_gen_dist_house_m, [0, 2, 4, 7, 12, 20.5])
tab = ratio[aligned].groupby(bands[aligned], observed=True).median()
out["cautious_vs_central"]["median_ratio_aligned_by_distance"] = {str(k): float(v) for k, v in tab.items()}
wb = pd.cut(v3.f_wind_speed_ms, [0, 0.5, 1, 3, 5, 10.5])
tab = ratio[aligned].groupby(wb[aligned], observed=True).median()
out["cautious_vs_central"]["median_ratio_aligned_by_wind"] = {str(k): float(v) for k, v in tab.items()}
print(json.dumps(out["cautious_vs_central"], indent=1))

# ------------------------------------------------------------------ 2. v2 -> v3 shift
def label_stats(df, col="y_peak_ppm"):
    case_max = df.groupby("case_id")[col].max()
    return {"rows": int(len(df)), "cases": int(df.case_id.nunique()),
            "room_peak_quantiles": {q: float(df[col].quantile(q)) for q in (0.1, 0.5, 0.9, 0.99)},
            "case_max_quantiles": {q: float(case_max.quantile(q)) for q in (0.1, 0.5, 0.9, 0.99)},
            "share_cases_max_room_gt_35ppm": float((case_max > 35).mean()),
            "share_rooms_gt_9ppm": float((df[col] > 9).mean()),
            "share_rooms_gt_70ppm": float((df[col] > 70).mean())}


def by_band(df, col="y_peak_ppm"):
    d = pd.cut(df.f_gen_dist_house_m, [0, 2, 4, 7, 12, 20.5])
    w = pd.cut(df.f_wind_speed_ms, [0, 0.5, 1, 3, 5, 10.5])
    return {"median_by_distance": {str(k): float(v) for k, v in df.groupby(d, observed=True)[col].median().items()},
            "p90_by_distance": {str(k): float(v) for k, v in df.groupby(d, observed=True)[col].quantile(0.9).items()},
            "median_by_wind": {str(k): float(v) for k, v in df.groupby(w, observed=True)[col].median().items()},
            "median_by_base_house": {k: float(v) for k, v in df.groupby("base_house")[col].median().items()}}


if os.path.exists(V2):
    cols = ["case_id", "y_peak_ppm", "f_gen_dist_house_m", "f_wind_speed_ms", "base_house"] + features.FEATURES
    v2 = pd.read_parquet(V2, columns=list(dict.fromkeys(cols)))
    out["v2"] = dict(label_stats(v2), **by_band(v2))
    out["v3_central"] = dict(label_stats(v3), **by_band(v3))
    out["v3_cautious"] = dict(label_stats(v3, "y_peak_ppm_cautious"), **by_band(v3, "y_peak_ppm_cautious"))
    out["v3_upper"] = dict(label_stats(v3, "y_peak_ppm_upper"), **by_band(v3, "y_peak_ppm_upper"))
    # feature shift: median and p99 of each feature, v2 vs v3
    fs = {}
    for f in features.FEATURES:
        fs[f] = {"v2_median": float(v2[f].median()), "v3_median": float(v3[f].median()),
                 "v2_p99": float(v2[f].quantile(0.99)), "v3_p99": float(v3[f].quantile(0.99))}
    out["feature_shift"] = fs
    for k in ("v2", "v3_central", "v3_cautious", "v3_upper"):
        s = out[k]
        print("%-11s rooms>9ppm %.3f  rooms>70ppm %.3f  cases max>35 %.3f  room median %.2f  p90 %.1f"
              % (k, s["share_rooms_gt_9ppm"], s["share_rooms_gt_70ppm"], s["share_cases_max_room_gt_35ppm"],
                 s["room_peak_quantiles"][0.5], s["room_peak_quantiles"][0.9]))
        print("            median by distance", {a: round(b, 2) for a, b in s["median_by_distance"].items()})
        print("            median by wind    ", {a: round(b, 2) for a, b in s["median_by_wind"].items()})
        print("            median by house   ", {a[:8]: round(b, 2) for a, b in s["median_by_base_house"].items()})
    print("features whose median moved by > 25 % (v2 -> v3):")
    for f, s in fs.items():
        a, b = s["v2_median"], s["v3_median"]
        if abs(b - a) > 0.25 * max(abs(a), 1e-9) and max(abs(a), abs(b)) > 1e-6:
            print("   %-28s %10.4g -> %10.4g" % (f, a, b))

# ------------------------------------------------------------------ 3. training ranges
out["feature_ranges_v3"] = {f: {"min": float(v3[f].min()), "p01": float(v3[f].quantile(0.01)),
                                "p99": float(v3[f].quantile(0.99)), "max": float(v3[f].max())}
                            for f in features.FEATURES}
path = os.path.join(HERE, "compare_v2_v3.json")
with open(path, "w") as fh:
    json.dump(out, fh, indent=1, default=str)
print("->", path)
