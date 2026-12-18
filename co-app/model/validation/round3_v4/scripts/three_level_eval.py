"""Recompute the three-level (High risk / Warning / Lower risk) held-out table in ../three_level_rule.md.

Data: ../predictions/v4_spots.parquet (round-3 nested leave-one-house-out predictions; 190,204 spots,
of which 50,000 are "rooms as CONTAM has them", g_unmerged == True).

Rule scored (same as the app, except the red distance line, see below):
  RED    (app "High risk"):  generator closer than the red distance to the outline, OR p_outer * g >= 9 ppm
                             (p_outer = held-out model's middle estimate at 1 kg/h; g = CO rate in kg/h).
  GREEN  (app "Lower risk"): ans_policy_<g> == 0 (the saved validated rule: >= 6.1 m, x m9 < 9, range policy).
  YELLOW (app "Warning"):    everything else.
  OLD "Higher" (retired):    ans_policy_<g> == 2 (worst x m70 >= 70 ppm or < 0.9 m).
Truth: y_peak_ppm_upper * g (cautious upper truth); the all-versions line uses y_peak_ppm (central).

The published table was computed with a red distance of 0.9 m. The app uses 0.9144 m (3 ft exactly).
This script prints both, so the difference (spots between 0.9 and 0.9144 m only) is visible.

Run:  /home/user/pv/bin/python -I three_level_eval.py
"""
import os
import sys

import numpy as np
import pandas as pd

HERE = os.path.dirname(os.path.abspath(__file__))
SPOTS = os.path.join(HERE, "..", "predictions", "v4_spots.parquet")

LOWER, CANT_TELL, HIGHER = 0, 1, 2  # encoding of ans_* columns
RED_PPM = 9.0


def table(S, g, red_dist):
    U = S[S.g_unmerged]
    t = U.y_peak_ppm_upper.to_numpy() * g
    d = U.d.to_numpy()
    ans = U["ans_policy_%g" % g].to_numpy()
    red = (d < red_dist) | (U.p_outer.to_numpy() * g >= RED_PPM)
    green = ans == LOWER
    assert not (red & green).any(), "a spot is both red and green"
    yel = ~red & ~green
    old_hi = ans == HIGHER
    rows = []
    for name, m in (("< 9 ppm", t < 9), ("9-70 ppm", (t >= 9) & (t < 70)), (">= 70 ppm", t >= 70)):
        rows.append(dict(truth=name, n=int(m.sum()),
                         red_pct=100 * red[m].mean(), yellow_pct=100 * yel[m].mean(),
                         green_pct=100 * green[m].mean(), green_n=int(green[m].sum()),
                         old_higher_pct=100 * old_hi[m].mean()))
    share = dict(red=100 * red.mean(), yellow=100 * yel.mean(), green=100 * green.mean(),
                 old_higher=100 * old_hi.mean())
    green_within_20ft = int((green & (d < 6.096)).sum())
    return pd.DataFrame(rows), share, green_within_20ft, len(U)


def all_versions(S, red_dist):
    t = S.y_peak_ppm.to_numpy()
    red = (S.d.to_numpy() < red_dist) | (S.p_outer.to_numpy() >= RED_PPM)
    green = S.ans_policy_1.to_numpy() == LOWER
    m = t >= 70
    return dict(n_all=len(S), n_ge70=int(m.sum()), red_pct=100 * red[m].mean(),
                yellow_pct=100 * (~red & ~green)[m].mean(), green_n=int(green[m].sum()))


def main():
    S = pd.read_parquet(SPOTS)
    pd.set_option("display.width", 200)
    for red_dist in (0.9, 0.9144):
        print("=" * 80)
        print("Red distance line: d < %.4f m%s" % (red_dist, "  (published table)" if red_dist == 0.9 else "  (app, 3 ft)"))
        for g in (1.0, 0.15):
            df, share, g20, n = table(S, g, red_dist)
            print("\n%g kg/h, unmerged spots (n = %d), upper truth, with range policy" % (g, n))
            print(df.to_string(index=False, float_format=lambda x: "%.3f" % x))
            print("share of all spots: red %.1f %%, yellow %.1f %%, green %.1f %% (old Higher %.1f %%)"
                  % (share["red"], share["yellow"], share["green"], share["old_higher"]))
            print("green spots within 20 ft (6.096 m): %d" % g20)
        av = all_versions(S, red_dist)
        print("\nEvery merged version (%d spots), 1 kg/h, central truth, >= 70 ppm (n = %d): "
              "red %.1f %%, yellow %.1f %%, green %d" % (av["n_all"], av["n_ge70"], av["red_pct"], av["yellow_pct"], av["green_n"]))
    n_between = int(((S.d >= 0.9) & (S.d < 0.9144)).sum())
    print("\nSpots with 0.9 m <= d < 0.9144 m (all versions): %d" % n_between)
    return 0


if __name__ == "__main__":
    sys.exit(main())
