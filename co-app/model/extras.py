"""
extras.py - two small tables a judge understands better than a multiplier (senior review M8):
  1. error of the central model split by how much CO CONTAM really put in the room;
  2. "reliability": for spots whose raw worst-room prediction falls in a band, how often CONTAM
     really reached 9 and 70 ppm.
  /tmp/venv/bin/python extras.py --table ../data/features/rooms_v3.parquet --cache /tmp/genspot_r2/cache --tag v3 --out validation
"""
import argparse
import os

import numpy as np
import pandas as pd

import genspot_common as gc


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--table", required=True)
    ap.add_argument("--cache", required=True)
    ap.add_argument("--tag", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    df, _ = gc.load_table(a.table)
    p = pd.read_parquet(os.path.join(a.cache, "%s_xgb.parquet" % a.tag))["outer"].to_numpy()
    t = df["y_peak_ppm"].to_numpy()
    L = ["# Extra tables (%s, central XGBoost, leave-one-house-out)\n" % a.tag,
         "## Error by true room level (1 kg/h)\n",
         "| CONTAM room peak | rooms | median x-error | median predicted / true | 90th pct x-error |",
         "|---|---|---|---|---|"]
    err = p - gc.to_log(t)
    for lo, hi, lab in ((0, 1, "< 1 ppm"), (1, 9, "1-9"), (9, 70, "9-70"), (70, np.inf, ">= 70")):
        m = (t >= lo) & (t < hi)
        L.append("| %s | %s | x%.2f | x%.2f | x%.1f |" % (lab, f"{m.sum():,}", np.median(10 ** np.abs(err[m])),
                                                        10 ** np.median(err[m]), np.quantile(10 ** np.abs(err[m]), 0.9)))
    sp = pd.DataFrame({"c": df["case_id"].to_numpy(), "t": t, "p": gc.from_log(p)}).groupby("c").max()
    L += ["\n## Spot reliability (raw worst-room prediction, no margin, 1 kg/h)\n",
          "| raw worst-room prediction | spots | CONTAM median | share really >= 9 ppm | share really >= 70 ppm |",
          "|---|---|---|---|---|"]
    for lo, hi in ((0, 1), (1, 3), (3, 9), (9, 20), (20, 40), (40, 70), (70, 150), (150, np.inf)):
        m = (sp.p >= lo) & (sp.p < hi)
        if m.sum():
            L.append("| %s | %s | %.1f | %.1f %% | %.1f %% |" % (
                "%g-%g ppm" % (lo, hi) if np.isfinite(hi) else ">= %g ppm" % lo, f"{m.sum():,}",
                sp.t[m].median(), 100 * (sp.t[m] >= 9).mean(), 100 * (sp.t[m] >= 70).mean()))
    with open(os.path.join(a.out, "extra_tables_%s.md" % a.tag), "w") as f:
        f.write("\n".join(L) + "\n")
    print("\n".join(L))


if __name__ == "__main__":
    main()
