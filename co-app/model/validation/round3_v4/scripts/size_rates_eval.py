"""Three-level rule (High risk / Warning / Lower risk) at the app's generator-size CO rates.
Results are written up in ../size_rates.md.

Data: ../predictions/v4_spots.parquet (round-3 nested leave-one-house-out predictions; 190,204 spots,
of which 50,000 are "rooms as CONTAM has them", g_unmerged == True). Fold margins are recomputed with
calibrate.margin (read-only import) and checked against ../round3_results.json "folds".

Rates (kg/h CO), CPSC-based sizes: small 1, medium 1.5, large 3, "Not sure" 3 (default);
CO-reducing (UL 2201) x 0.15: 0.15, 0.225, 0.45. CONTAM is linear in the rate, so ppm = ppm_per_kg x q.

Rule scored (CoreMLPredictor.spotLevel; p_outer = held-out model's middle estimate at 1 kg/h, worst room):
  RED    "High risk":  d < 0.9144 m (3 ft), OR p_outer * q >= 9 ppm.
  GREEN  "Lower risk": d >= 6.1 m AND p_outer * q * m9(q) < 9 AND blk_policy == False (range policy,
                       fold ranges = the other 5 houses) AND wind <= 10 m/s (every spot: max wind in
                       rooms_v4 is 9.9995 m/s, so this gate never fires here).
  YELLOW "Warning":    everything else.
  m9(q), two versions:
    app   : the shipped table {"1": 67.774, "0.15": 132.271}; any other q -> the largest (132.271),
            exactly as GenSpotCOModel.multiplier does.
    nested: the honest held-out twin. Each test house uses m9 sized on the other 5 houses only (as the
            published three_level_rule.md table does): fold m9 at 1 kg/h for q = 1, fold m9 at 0.15 kg/h
            for q = 0.15, and the larger of the two fold values for any other q (the app's "largest" choice).
  Not in the data (app-only gates, they can only turn green into yellow): an opening leads outside,
  every opening confirmed, fresh live NWS forecast / worst forecast hour.
Truth: y_peak_ppm_upper * q (cautious upper truth); the central line uses y_peak_ppm * q.

Step 0 proves the recomputed green equals ans_policy_1 / ans_policy_0.15 == LOWER spot for spot,
and that the shipped-m9 method (ship.shipped_margins: far spots, upper truth, p_outer, all
versions, alpha 0.001) reproduces 67.774 / 132.271 before it is used to say what m9 the other rates would get.

Run:  /home/user/pv/bin/python -I size_rates_eval.py
"""
import json
import os
import sys

sys.dont_write_bytecode = True  # do not write __pycache__ into co-app/model/

import numpy as np
import pandas as pd

HERE = os.path.dirname(os.path.abspath(__file__))
R3 = os.path.join(HERE, "..")
MODEL = os.path.join(HERE, "..", "..", "..")
sys.path.insert(0, MODEL)
import calibrate as cal  # noqa: E402  (read-only use: margin())

SPOTS = os.path.join(R3, "predictions", "v4_spots.parquet")
RESULTS = os.path.join(R3, "round3_results.json")

LOWER = 0
RED_PPM = 9.0           # SafetyRules.highRiskPPM
LOWER_PPM = 9.0         # SafetyRules.lowerPPM
RED_DIST = 0.9144       # 3 ft
CPSC_FLOOR = 6.1        # SafetyRules.cpscFloorMeters
FT20 = 6.096            # 20 ft exactly, for the "green within 20 ft" check
APP_M9 = {1.0: 67.774, 0.15: 132.271}
RATES = (1.0, 1.5, 3.0, 0.15, 0.225, 0.45)
NAMES = {1.0: "small", 1.5: "medium", 3.0: "large / Not sure (default)",
         0.15: "small CO-reducing", 0.225: "medium CO-reducing", 0.45: "large CO-reducing"}


def app_m9(q):
    for k, v in APP_M9.items():
        if abs(k - q) < 1e-6:
            return max(1.0, v)
    return max(1.0, max(APP_M9.values()))


def fold_m9(S):
    """{house: {1.0: m9, 0.15: m9}} sized on the other 5 houses (calibrate.nested_eval, alpha 0.001, pooled)."""
    hv, d, t = S.house.to_numpy(), S.d.to_numpy(), S.y_peak_ppm_upper.to_numpy()
    out = {}
    for h in sorted(np.unique(hv)):
        c = hv != h
        pc = S["p_wo_" + h].to_numpy()[c]
        far = d[c] >= cal.CPSC_FLOOR_M
        out[h] = {g: 10 ** cal.margin(t[c][far], pc[far], hv[c][far], LOWER_PPM / g, 0.001, "pooled")
                  for g in (1.0, 0.15)}
    return out


def nested_m9_vec(S, fm, q):
    hv = S.house.to_numpy()
    m = np.empty(len(S))
    for h, v in fm.items():
        if abs(q - 1.0) < 1e-6:
            x = v[1.0]
        elif abs(q - 0.15) < 1e-6:
            x = v[0.15]
        else:
            x = max(v.values())
        m[hv == h] = max(1.0, x)
    return m


def levels(S, q, m9):
    d, p = S.d.to_numpy(), S.p_outer.to_numpy() * q
    red = (d < RED_DIST) | (p >= RED_PPM)
    green = (d >= CPSC_FLOOR) & (p * m9 < LOWER_PPM) & ~S.blk_policy.to_numpy().astype(bool)
    # wind <= 10 m/s: true for every spot (max 9.9995 m/s), nothing to remove
    assert not (red & green).any()
    return red, green


def table(S, q, red, green, truth_col):
    t = S[truth_col].to_numpy() * q
    yel = ~red & ~green
    rows = []
    for name, m in (("< 9 ppm", t < 9), ("9-70 ppm", (t >= 9) & (t < 70)), (">= 70 ppm", t >= 70)):
        rows.append(dict(truth=name, n=int(m.sum()),
                         red_n=int(red[m].sum()), yellow_n=int(yel[m].sum()), green_n=int(green[m].sum()),
                         red_pct=100 * red[m].mean(), yellow_pct=100 * yel[m].mean(), green_pct=100 * green[m].mean()))
    d = S.d.to_numpy()
    summ = dict(n=len(S), red=100 * red.mean(), yellow=100 * yel.mean(), green=100 * green.mean(),
                green_n=int(green.sum()), green_within_20ft=int((green & (d < FT20)).sum()),
                green_truth_ge9=int((green & (t >= 9)).sum()), green_truth_ge70=int((green & (t >= 70)).sum()))
    return pd.DataFrame(rows), summ


def shipped_style_m9(S, q):
    """ship.shipped_margins recipe on these spots, with the shipped settings (MANIFEST.json margins: alpha9 0.001,
    pooled, upper truth): far spots, p_outer (6-house leave-one-house-out), every version, x 1.0001, 3 decimals."""
    far = S.d.to_numpy() >= cal.CPSC_FLOOR_M
    t, p, h = S.y_peak_ppm_upper.to_numpy()[far], S.p_outer.to_numpy()[far], S.house.to_numpy()[far]
    return round(10 ** cal.margin(t, p, h, LOWER_PPM / q, 0.001, "pooled") * 1.0001, 3)


def main():
    S = pd.read_parquet(SPOTS)
    pd.set_option("display.width", 200)
    ff = lambda x: "%.2f" % x  # noqa: E731

    # ---- Step 0a: fold m9 recomputed == round3_results.json folds
    fm = fold_m9(S)
    saved = {f["test_house"]: f for f in json.load(open(RESULTS))["folds"]}
    worst = max(abs(fm[h][g] / saved[h]["%g" % g]["m9"] - 1) for h in fm for g in (1.0, 0.15))
    print("Step 0a: fold m9 recomputed vs round3_results.json, worst relative difference %.2e" % worst)
    for h in fm:
        print("  %-16s m9(1) %.3f   m9(0.15) %.3f   largest %.3f" % (h, fm[h][1.0], fm[h][0.15], max(fm[h].values())))

    # ---- Step 0b: recomputed green == ans_policy_<g> == LOWER, spot for spot (all 190,204 spots)
    for g in (1.0, 0.15):
        _, green = levels(S, g, nested_m9_vec(S, fm, g))
        ref = S["ans_policy_%g" % g].to_numpy() == LOWER
        print("Step 0b: q=%g recomputed green vs ans_policy_%g == LOWER: mismatches %d of %d (all versions), "
              "%d of %d (unmerged)" % (g, g, int((green != ref).sum()), len(S),
                                       int((green != ref)[S.g_unmerged.to_numpy()].sum()), int(S.g_unmerged.sum())))

    # ---- Step 0c: shipped m9 recipe reproduces the app table, then what it would give at the new rates
    print("Step 0c: m9 by the shipping recipe (alpha 0.001, all 6 houses, upper truth):")
    for q in RATES:
        print("  q=%-5g m9 the recipe gives %.3f   app uses %.3f%s" % (
            q, shipped_style_m9(S, q), app_m9(q), "" if q in APP_M9 else "  (largest of the table)"))

    U = S[S.g_unmerged].copy()
    fm_vec = {q: nested_m9_vec(U, fm, q) for q in RATES}
    out = {}
    for q in RATES:
        for ver in ("nested", "app"):
            m9 = fm_vec[q] if ver == "nested" else app_m9(q)
            red, green = levels(U, q, m9)
            for truth_col in ("y_peak_ppm_upper", "y_peak_ppm"):
                df, summ = table(U, q, red, green, truth_col)
                out[(q, ver, truth_col)] = (df, summ)
                print("\n" + "=" * 90)
                print("q = %g kg/h (%s), m9 = %s, truth = %s x q, unmerged spots n = %d" % (
                    q, NAMES[q], "nested fold values" if ver == "nested" else "%.3f (app)" % app_m9(q),
                    truth_col, summ["n"]))
                print(df.to_string(index=False, float_format=ff))
                print("share of all spots: red %.1f %%, yellow %.1f %%, green %.1f %% (%d); green within 20 ft: %d; "
                      "green with truth >= 9: %d, >= 70: %d" % (
                          summ["red"], summ["yellow"], summ["green"], summ["green_n"], summ["green_within_20ft"],
                          summ["green_truth_ge9"], summ["green_truth_ge70"]))

    # ---- every merged version, central truth, >= 70 ppm (nested m9)
    print("\n" + "=" * 90)
    print("Every version (%d spots), central truth y_peak_ppm x q, >= 70 ppm, nested m9:" % len(S))
    for q in RATES:
        red, green = levels(S, q, nested_m9_vec(S, fm, q))
        m = S.y_peak_ppm.to_numpy() * q >= 70
        print("  q=%-5g n=%6d red %.1f %%, yellow %.1f %%, green %d" % (
            q, int(m.sum()), 100 * red[m].mean(), 100 * (~red & ~green)[m].mean(), int(green[m].sum())))

    # ---- per house (leave-one-house-out: each house predicted by a model that never saw it)
    print("\n" + "=" * 90)
    print("Per house, unmerged spots, upper truth:")
    for q in (3.0, 1.5, 1.0, 0.45):
        print("\n q = %g kg/h" % q)
        print("  %-16s %6s | %-34s | %-34s | %s" % ("house", "spots", "green share nested (app m9)",
                                                     ">= 70 ppm: n, red %, yellow %, green", "green truth >= 9"))
        rn, gn = levels(U, q, fm_vec[q])
        ra, ga = levels(U, q, app_m9(q))
        t = U.y_peak_ppm_upper.to_numpy() * q
        hv = U.house.to_numpy()
        for h in sorted(np.unique(hv)):
            k = hv == h
            hot = k & (t >= 70)
            print("  %-16s %6d | %6.2f %% (%5d)  app %6.2f %% (%5d) | %5d, %5.1f %%, %4.1f %%, %d | %d" % (
                h.replace("_23.prj", ""), int(k.sum()), 100 * gn[k].mean(), int(gn[k].sum()),
                100 * ga[k].mean(), int(ga[k].sum()), int(hot.sum()),
                100 * rn[hot].mean() if hot.any() else float("nan"),
                100 * (~rn & ~gn)[hot].mean() if hot.any() else float("nan"), int(gn[hot].sum()),
                int((gn & k & (t >= 9)).sum())))
    return 0


if __name__ == "__main__":
    sys.exit(main())
