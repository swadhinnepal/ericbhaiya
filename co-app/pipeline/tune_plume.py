"""
tune_plume.py - fit the plume constants so plume -> CONTAM reproduces NIST, and compare.

Two NIST computer studies put a 1 kg/h CO generator outside a house with one open window:
  TN 1637 (Wang & Emmerich 2009): one-story manufactured house, CFD0 isothermal RANS CFD
          (no hot exhaust) + CONTAM. Our closest house is MH-A_(1): we open one 0.31 m2
          window in its living room's south wall and put the generator straight out from it.
  TN 1666 (Wang, Emmerich & Powell 2010): two-story house, FDS large-eddy CFD WITH the hot
          (288 C, 7 m/s) exhaust jet, generator upwind of a 0.31 m2 window, wind square to
          the wall. Ours: DH-B_(2) (used for fitting the cautious constants) and DH-C_(1)
          (never fitted: an out-of-sample check).
The two studies disagree by up to ~30x a few metres out (review/PHYSICS_REVIEW.md, finding 1),
so we keep TWO sets of constants (see plume.py):
  central  = fit to TN 1637 only (the app's features use these)
  cautious = fit to TN 1666, with a penalty whenever it falls BELOW a TN 1637 target, so it
             is at least as high as TN 1637 where TN 1637 is the higher study

TN 1637 targets come from its text (exact numbers) or are read off its bar charts (Fig. 7,
Fig. 8: +-20 %). Weights: 1 for text numbers, 0.5 for chart readings, 0.25 for chart readings
whose set-up is ambiguous, 0.3 for the "small" downwind cases. Weight 0 = shown, NOT fitted:
  * 30-degree wind cases: NIST's indoor CO dropped sharply although CO at the walls was HIGHEST
    for that wind; it depends on exactly where the CO sat relative to the window in the CFD,
    which a smooth plume formula can't represent (our model is too HIGH there: conservative);
  * warm-day (+10 C) case: NIST's window became an outflow; in our MH-A house it stays a
    two-way flow (different leak layout), and no plume constant can change that.
Round-2 label fixes (review finding 9):
  * Fig 7 downwind cases: target 0 (was 1). TN 1637 p. 14: the window was "all outflow", indoor
    CO "small"; the bars visible in Fig 7 are the 0.75 % baseline COHb, not CO.
  * Fig 8 7.6 m cases: weight 0.25 (was 0.5). Table 1 builds the environmental runs on the
    best case S12 (7.6 m DOWNWIND, 0.05 m2 window) but Fig 8 is labelled "Perp(180 deg)"; we keep
    the reading generator UPWIND with the 0.31 m2 window, which matches the bar heights (our
    downwind reading gives 0.3 and 0.07 mg/m3 vs NIST 12 and 3). Stated as an assumption.
  * TN 1637 gives S5 (4.6 m) as 21 mg/m3 in one place and 27 in another; we keep 21.
Indoor temperature is 20 C in every NIST case (the studies' set-up); dT = outdoor - indoor.

Fit: Nelder-Mead on the constants (mapped with a logistic function so they always stay inside
their bounds), loss = weighted mean of (ln((ours+1)/(nist+1)))^2. The leeward-cavity strength
lw_cav is set separately from the shading of TN 1637 Fig. 6 (outdoor CO next to the back wall),
because indoor CO is low in the downwind cases (the window is an outflow) and can't constrain it.

Run (each fit takes a few minutes on 4 cores):
  /tmp/venv/bin/python tune_plume.py --fit-central     refit central -> ../validation/tn1637_fit_v3.json
                                                       and plume_params_central.json
  /tmp/venv/bin/python tune_plume.py --fit-cautious    refit cautious -> plume_params_cautious.json
  /tmp/venv/bin/python tune_plume.py --check           score plume.DEFAULTS and plume.CAUTIOUS on both
                                                       studies -> plume_v3_vs_nist.csv + .png
After a fit, copy the printed constants into plume.py (DEFAULTS / CAUTIOUS_OVERRIDES).
"""
import argparse
import csv
import json
import math
import os
import sys
import time
from multiprocessing import Pool

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import plume
import prj_tools
import run_contam as rc

HOUSE_DIR = os.path.join(HERE, "..", "data", "houses")
HOUSE = os.path.join(HOUSE_DIR, "MH-A_(1)_23.prj")
HOUSES_66 = {"DH-B_(2)": os.path.join(HOUSE_DIR, "DH-B_(2)_23.prj"),     # fitted (cautious)
             "DH-C_(1)": os.path.join(HOUSE_DIR, "DH-C_(1)_23.prj")}     # never fitted
FIT_HOUSE_66 = "DH-B_(2)"
OUT_DIR = os.path.join(HERE, "..", "validation")
INDOOR_C = 20.0

# ---------------------------------------------------------------- TN 1637 targets
# id, distance from window (m), wind FROM (deg; window faces 180 = south, generator is
# south of it), wind m/s, outdoor C, window m2, exhaust, NIST peak mg/m3, weight, source
TARGETS = [
    ("S1  0.9m upwind, exhaust toward",   0.9, 180, 5, 20, 0.31, "T", 142, 1.0, "text"),
    ("S2  0.9m upwind, exhaust away",     0.9, 180, 5, 20, 0.31, "A", 134, 1.0, "text"),
    ("S5  4.6m upwind",                   4.6, 180, 5, 20, 0.31, "T", 21, 1.0, "text (also given as 27)"),
    ("Fig7 0.9m upwind, 0.05 m2 window",  0.9, 180, 5, 20, 0.05, "T", 129, 0.5, "Fig 7"),
    ("Fig7 4.6m upwind, 0.05 m2 window",  4.6, 180, 5, 20, 0.05, "T", 19, 0.5, "Fig 7"),
    ("Fig7 7.6m upwind",                  7.6, 180, 5, 20, 0.31, "T", 3, 0.5, "Fig 7"),
    ("Fig7 0.9m downwind",                0.9, 0, 5, 20, 0.31, "T", 0, 0.3, "text: small, window all outflow"),
    ("Fig7 4.6m downwind",                4.6, 0, 5, 20, 0.31, "T", 0, 0.3, "text: small, window all outflow"),
    ("Fig8 0.9m, 1 m/s",                  0.9, 180, 1, 20, 0.31, "T", 695, 0.5, "Fig 8"),
    ("Fig8 0.9m, 1 m/s, dT=-20C",         0.9, 180, 1, 0, 0.31, "T", 715, 1.0, "text"),
    ("Fig8 0.9m, 1 m/s, dT=+10C",         0.9, 180, 1, 30, 0.31, "T", 15, 0.0, "Fig 8"),
    ("Fig8 0.9m, 10 m/s",                 0.9, 180, 10, 20, 0.31, "T", 75, 0.5, "Fig 8"),
    ("Fig8 4.6m, 1 m/s",                  4.6, 180, 1, 20, 0.31, "T", 85, 0.5, "Fig 8"),
    ("Fig8 4.6m, 1 m/s, dT=-20C",         4.6, 180, 1, 0, 0.31, "T", 89, 1.0, "text"),
    ("Fig8 4.6m, 10 m/s",                 4.6, 180, 10, 20, 0.31, "T", 20, 0.5, "Fig 8"),
    ("Fig8 7.6m, 1 m/s",                  7.6, 180, 1, 20, 0.31, "T", 12, 0.25, "Fig 8 (set-up ambiguous)"),
    ("Fig8 7.6m, 10 m/s",                 7.6, 180, 10, 20, 0.31, "T", 3, 0.25, "Fig 8 (set-up ambiguous)"),
    ("Fig8 0.9m, 1 m/s, wind 30deg off",  0.9, 210, 1, 20, 0.31, "T", 3, 0.0, "Fig 8"),
    ("Fig8 0.9m, 10 m/s, wind 30deg off", 0.9, 210, 10, 20, 0.31, "T", 3, 0.0, "Fig 8"),
    ("Fig8 4.6m, 1 m/s, wind 30deg off",  4.6, 210, 1, 20, 0.31, "T", 3, 0.0, "Fig 8"),
]
# Outdoor CO next to the back (leeward) wall at window height, generator downwind,
# 5 m/s, read from the grey shading of TN 1637 Fig. 6(b, d, f): low confidence (+-40 %).
CAVITY_TARGETS = [(0.9, 160.0), (4.6, 100.0), (7.6, 5.0)]

# ---------------------------------------------------------------- TN 1666 targets
# (S, exhaust T=toward / A=away, distance m, wind m/s, NIST max indoor mg/m3, exact?)
# Read off TN 1666 Fig. 8 (+-10 %); 1400 = off the chart (a LOWER bound); "exact" values
# (S27, S31, S32, S35) are numbers from the text. dT = 0, window 0.31 m2, 8 h.
T66 = [(1, "T", 1.8, 1, 1400, 0), (2, "T", 4.6, 1, 468, 0), (3, "T", 9.1, 1, 13, 0), (4, "T", 10.7, 1, 3, 0),
       (5, "T", 1.8, 5, 1400, 0), (6, "T", 4.6, 5, 1310, 0), (7, "T", 9.1, 5, 141, 0), (8, "T", 10.7, 5, 117, 0),
       (9, "T", 1.8, 10, 305, 0), (10, "T", 4.6, 10, 32, 0), (11, "T", 9.1, 10, 46, 0), (12, "T", 10.7, 10, 62, 0),
       (25, "A", 1.8, 1, 110, 0), (26, "A", 4.6, 1, 3, 0), (27, "A", 9.1, 1, 17, 1), (28, "A", 10.7, 1, 2, 0),
       (29, "A", 1.8, 5, 224, 0), (30, "A", 4.6, 5, 97, 0), (31, "A", 9.1, 5, 107, 1), (32, "A", 10.7, 5, 84, 1),
       (33, "A", 1.8, 10, 21, 0), (34, "A", 4.6, 10, 33, 0), (35, "A", 9.1, 10, 31, 1), (36, "A", 10.7, 10, 44, 0)]
OFFSCALE = 1400.0

# ---------------------------------------------------------------- constants that are fitted
# name: (lower, upper bound). Bounds keep the constants physically sensible.
FIT_CENTRAL = {"wall_gain": (0.0, 40.0), "ww_frac": (0.05, 3.0), "k_pool": (0.01, 3.0),
               "k_pool_u": (0.01, 3.0), "sigz_a": (0.05, 0.5), "jet_len": (0.3, 3.0)}
FIT_CAUTIOUS = {"wall_gain": (0.0, 40.0), "ww_frac": (0.1, 3.0), "k_pool_u": (0.05, 3.0),
                "sigz_a": (0.03, 0.5), "sigth_a": (0.03, 0.4), "buoy_f13": (0.0, 0.6),
                "jet_len": (0.3, 4.0), "ww_pow": (1.0, 8.0)}
# cautious loss: under-predicting a TN 1637 target costs this much more than over-predicting it
OVER_WEIGHT_37 = 0.1


# ---------------------------------------------------------------- cases
def window_spot():
    house = rc.load_house(HOUSE)
    names = {v["name"]: z for z, v in house["zones"].items()}
    cands = prj_tools.window_candidates(house, names["living_room"])
    return [c for c in cands if round(c["wazm"]) == 180][0]


def make_case(t):
    """A TN 1637 target row -> a run_case input."""
    _, d, wdir, ws, tout, area, ex, *_ = t
    w = window_spot()
    return {"house": HOUSE, "gen_xy": (w["x"], w["y"] - d),
            "exhaust": 0.0 if ex == "T" else 180.0,
            "wind_speed": ws, "wind_dir": wdir, "temp_c": tout, "indoor_c": INDOOR_C,
            "leak_factor": 1.0, "open_windows": [{"path": w["path"], "area": area}]}


def spot66(house_path):
    """TN 1666 window: the first living-room wall-leak spot of a two-story house."""
    h = rc.load_house(house_path)
    names = {v["name"]: z for z, v in h["zones"].items()}
    c = prj_tools.window_candidates(h, names["living_room"])
    return sorted(c, key=lambda e: e["path"])[0]


def case66(t, house_path):
    """A TN 1666 row -> run_case input: generator straight out from the window, wind square
    to that wall blowing toward the house, exhaust toward (T) or away from (A) the window."""
    w = spot66(house_path)
    a = math.radians(w["wazm"])
    d = t[2]
    return {"house": house_path, "gen_xy": (w["x"] + d * math.sin(a), w["y"] + d * math.cos(a)),
            "exhaust": (w["wazm"] + 180) % 360 if t[1] == "T" else w["wazm"],
            "wind_speed": t[3], "wind_dir": w["wazm"], "temp_c": INDOOR_C, "indoor_c": INDOOR_C,
            "leak_factor": 1.0, "open_windows": [{"path": w["path"], "area": 0.31}]}


def _quiet():
    devnull = os.open(os.devnull, os.O_WRONLY)
    os.dup2(devnull, 1)
    os.dup2(devnull, 2)


def _one(args):
    """Peak indoor CO of the worst room (mg/m3 at the indoor temperature) + details."""
    case, params = args
    r = rc.run_case(case, plume_params=params)
    names = r["room_names"]
    worst = max(names, key=lambda n: r["rooms"][n]["peak"])
    win = r["windows"][0]
    return {"peak_mgm3": plume.ppm_to_mgm3(r["rooms"][worst]["peak"], case["indoor_c"]),
            "worst_room": worst, "c_win_mgm3": r["outdoor_at_openings_mgm3"][win["path"]],
            "win_in_m3h": win["in_m3h"], "win_out_m3h": win["out_m3h"], "ach": r["ach"]}


def all_cases(houses66=(FIT_HOUSE_66,)):
    cases = [("TN1637", "MH-A_(1)", t, make_case(t)) for t in TARGETS]
    for h in houses66:
        cases += [("TN1666", h, t, case66(t, HOUSES_66[h])) for t in T66]
    return cases


def evaluate(pool, params, houses66=(FIT_HOUSE_66,)):
    cases = all_cases(houses66)
    res = pool.map(_one, [(c[3], params) for c in cases])
    return [(c[0], c[1], c[2], r) for c, r in zip(cases, res)]


# ---------------------------------------------------------------- losses
def _err(ours, nist):
    return math.log((ours + 1.0) / (nist + 1.0))


def loss37(res, over_weight=1.0):
    """Weighted mean squared log error on the TN 1637 targets. over_weight < 1 makes
    over-prediction cheaper than under-prediction (used by the cautious fit)."""
    num = den = 0.0
    for study, _, t, r in res:
        if study != "TN1637" or t[8] == 0:
            continue
        e = _err(r["peak_mgm3"], t[7])
        num += t[8] * e * e * (over_weight if e > 0 else 1.0)
        den += t[8]
    return num / den


def loss66(res, house=FIT_HOUSE_66):
    """Weighted mean squared log error on TN 1666 (exact text values weight 1, chart 0.5).
    An off-chart NIST value (1400 = lower bound) costs nothing if ours is also >= 1400."""
    num = den = 0.0
    for study, h, t, r in res:
        if study != "TN1666" or h != house:
            continue
        v = r["peak_mgm3"]
        e = 0.0 if (t[4] >= OFFSCALE and v >= OFFSCALE) else _err(v, t[4])
        w = 1.0 if t[5] else 0.5
        num += w * e * e
        den += w
    return num / den


# ---------------------------------------------------------------- leeward cavity (Fig. 6)
def cavity_outdoor(params, d):
    """Outdoor CO at the back-wall window spot, generator d m downwind (wind from N)."""
    house = rc.load_house(HOUSE)
    w = window_spot()
    gen = {"x": w["x"], "y": w["y"] - d, "exhaust_dir": 0.0}
    # pass the whole envelope (house height and Rlw come from it); read the window spot
    ops = house["envelope"] + [w]
    return plume.co_at_openings(ops, gen, 5.0, 0.0, 1.0, params, prj_tools.footprint(house))[-1]


def fit_cavity(params):
    best = None
    for lw in [x * 2.5 for x in range(2, 121)]:
        p = dict(params, lw_cav=lw)
        e = sum(math.log((cavity_outdoor(p, d) + 1) / (c + 1)) ** 2 for d, c in CAVITY_TARGETS)
        if best is None or e < best[0]:
            best = (e, lw)
    return best[1]


# ---------------------------------------------------------------- optimiser
def nelder_mead(f, x0, step=0.4, iters=200, tol=1e-5):
    """Plain Nelder-Mead simplex search (no derivatives needed)."""
    n = len(x0)
    pts = [list(x0)] + [[x0[j] + (step if j == i else 0) for j in range(n)] for i in range(n)]
    vals = [f(p) for p in pts]
    it = 0
    for it in range(iters):
        order = sorted(range(n + 1), key=lambda i: vals[i])
        pts = [pts[i] for i in order]; vals = [vals[i] for i in order]
        if vals[-1] - vals[0] < tol:
            break
        cen = [sum(p[j] for p in pts[:-1]) / n for j in range(n)]
        xr = [cen[j] + (cen[j] - pts[-1][j]) for j in range(n)]; fr = f(xr)
        if fr < vals[0]:
            xe = [cen[j] + 2 * (cen[j] - pts[-1][j]) for j in range(n)]; fe = f(xe)
            pts[-1], vals[-1] = (xe, fe) if fe < fr else (xr, fr)
        elif fr < vals[-2]:
            pts[-1], vals[-1] = xr, fr
        else:
            xc = [cen[j] + 0.5 * (pts[-1][j] - cen[j]) for j in range(n)]; fc = f(xc)
            if fc < vals[-1]:
                pts[-1], vals[-1] = xc, fc
            else:
                for i in range(1, n + 1):
                    pts[i] = [pts[0][j] + 0.5 * (pts[i][j] - pts[0][j]) for j in range(n)]
                    vals[i] = f(pts[i])
    i = min(range(n + 1), key=lambda i: vals[i])
    return pts[i], vals[i], it


def to_params(x, keys, base):
    """Optimiser coordinates -> constants. A logistic map keeps every constant inside its bounds."""
    p = dict(base)
    for (k, (lo, hi)), v in zip(keys.items(), x):
        p[k] = lo + (hi - lo) / (1.0 + math.exp(-v))
    return p


def from_params(p, keys):
    out = []
    for k, (lo, hi) in keys.items():
        f = min(max((p[k] - lo) / (hi - lo), 1e-3), 1 - 1e-3)
        out.append(math.log(f / (1 - f)))
    return out


def at_bounds(p, keys):
    """Constants that ended within 1 % of a fitting limit (reported, not hidden)."""
    out = []
    for k, (lo, hi) in keys.items():
        if (p[k] - lo) / (hi - lo) < 0.01:
            out.append("%s at lower bound %g" % (k, lo))
        elif (hi - p[k]) / (hi - lo) < 0.01:
            out.append("%s at upper bound %g" % (k, hi))
    return out


def fit(pool, keys, base, objective, starts, iters):
    n = [0]

    def f(x):
        n[0] += 1
        return objective(to_params(x, keys, base))
    best = None
    for s in starts:
        x, v, it = nelder_mead(f, s, step=0.6, iters=iters)
        print("  Nelder-Mead: loss %.4f after %d iterations" % (v, it), flush=True)
        if best is None or v < best[1]:
            best = (x, v)
    return to_params(best[0], keys, base), best[1], n[0]


# ---------------------------------------------------------------- reporting
def rms_summary(res):
    """rms log errors (fitted TN 1637 cases; TN 1666 per house) and typical factors."""
    s = {"rms_log_tn1637_fitted": math.sqrt(loss37(res))}
    for h in sorted({r[1] for r in res if r[0] == "TN1666"}):
        s["rms_log_tn1666_" + h] = math.sqrt(loss66(res, h))
    under = [_err(r["peak_mgm3"], t[7]) for st, _, t, r in res if st == "TN1637" and t[8] > 0]
    s["tn1637_worst_under_factor"] = math.exp(-min(under))
    return s


def print_table(res, title):
    print("==", title)
    for study, h, t, r in res:
        if study == "TN1637":
            ratio = ("x%5.2f" % (r["peak_mgm3"] / t[7])) if t[7] > 0 else "NIST~0"
            print("  TN1637 %-36s NIST %6.1f  ours %7.1f  (%s)%s" % (
                t[0], t[7], r["peak_mgm3"], ratio, "" if t[8] else "  [not fitted]"))
        else:
            print("  TN1666 %-8s S%-2d %s d=%4.1f U=%2d          NIST %6.0f  ours %7.1f  (x%5.2f)" % (
                h, t[0], t[1], t[2], t[3], t[4], r["peak_mgm3"], r["peak_mgm3"] / t[4]))
    print("  " + ", ".join("%s %.3f" % kv for kv in rms_summary(res).items()), flush=True)


def write_params_json(name, params, info):
    os.makedirs(OUT_DIR, exist_ok=True)
    doc = {"name": name, "params": params,
           "differs_from_central": {k: v for k, v in params.items() if plume.DEFAULTS.get(k) != v}
           if name == "cautious" else None}
    doc.update(info)
    path = os.path.join(OUT_DIR, "plume_params_%s.json" % name)
    with open(path, "w") as f:
        json.dump(doc, f, indent=1)
    return path


def compare(pool):
    """Score round-1, central and cautious on both studies -> plume_v3_vs_nist.csv + .png."""
    houses = tuple(HOUSES_66)
    sets = [("central", plume.DEFAULTS), ("cautious", plume.CAUTIOUS)]
    results = {name: evaluate(pool, prm, houses) for name, prm in sets}
    ref_path = os.path.join(OUT_DIR, "nist_round1_results.json")
    ref = json.load(open(ref_path)) if os.path.exists(ref_path) else None
    rows = []
    for i, (study, h, t, _) in enumerate(results["central"]):
        nist = t[7] if study == "TN1637" else t[4]
        key = "%s|%s|%s" % (study, h, t[0])
        row = {"study": study, "house": h,
               "case": t[0] if study == "TN1637" else "S%d exhaust %s, %.1f m, %d m/s" % t[:4],
               "nist_mgm3": nist,
               "nist_note": (t[9] if study == "TN1637" else ("text" if t[5] else "Fig 8" + (" (off chart: lower bound)" if nist >= OFFSCALE else ""))),
               "fit_weight_central": t[8] if study == "TN1637" else 0,
               "used_in_cautious_fit": (study == "TN1637" and t[8] > 0) or (study == "TN1666" and h == FIT_HOUSE_66)}
        if ref and key in ref["peaks"]:
            row["round1_mgm3"] = round(ref["peaks"][key], 2)
        for name, _ in sets:
            v = results[name][i][3]["peak_mgm3"]
            row[name + "_mgm3"] = round(v, 2)
            row[name + "_ratio"] = round(v / nist, 3) if nist > 0 else ""
        if ref and key in ref["peaks"]:
            row["round1_ratio"] = round(ref["peaks"][key] / nist, 3) if nist > 0 else ""
        rows.append(row)
    for d, c in CAVITY_TARGETS:
        row = {"study": "TN1637 Fig6 (outdoor)", "house": "MH-A_(1)",
               "case": "outdoor CO at back wall, generator %.1f m downwind, 5 m/s" % d,
               "nist_mgm3": c, "nist_note": "Fig 6 shading (+-40 %)", "fit_weight_central": "lw_cav only",
               "used_in_cautious_fit": False}
        for name, prm in sets:
            v = cavity_outdoor(prm, d)
            row[name + "_mgm3"] = round(v, 2); row[name + "_ratio"] = round(v / c, 3)
        rows.append(row)
    fields = ["study", "house", "case", "nist_mgm3", "nist_note", "fit_weight_central", "used_in_cautious_fit",
              "round1_mgm3", "round1_ratio", "central_mgm3", "central_ratio", "cautious_mgm3", "cautious_ratio"]
    path = os.path.join(OUT_DIR, "plume_v3_vs_nist.csv")
    with open(path, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        w.writerows(rows)
    summary = {name: rms_summary(results[name]) for name, _ in sets}
    if ref:
        summary["round1"] = ref["summary"]
    plot(rows, summary)
    return path, summary, results


def plot(rows, summary):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    panels = [("TN1637", "MH-A_(1)", "NIST TN 1637 (CFD0, isothermal, one-story) - ours: MH-A_(1)"),
              ("TN1666", "DH-B_(2)", "NIST TN 1666 (FDS, hot exhaust, two-story) - ours: DH-B_(2) [cautious fit]"),
              ("TN1666", "DH-C_(1)", "NIST TN 1666 - ours: DH-C_(1) [never fitted]")]
    fig, axes = plt.subplots(1, 3, figsize=(19, 10), gridspec_kw={"width_ratios": [1, 1, 1]})
    colors = {"nist": "#333333", "round1": "#BBBBBB", "central": "#2F6DB5", "cautious": "#D9822B"}
    for ax, (study, house, title) in zip(axes, panels):
        rs = [r for r in rows if r["study"] == study and r["house"] == house]
        y = list(range(len(rs)))
        hgt = 0.2
        ax.barh([i - 1.5 * hgt for i in y], [max(r["nist_mgm3"], 0.05) for r in rs], height=hgt,
                color=colors["nist"], label="NIST")
        if any("round1_mgm3" in r for r in rs):
            ax.barh([i - 0.5 * hgt for i in y], [max(r.get("round1_mgm3", 0) or 0, 0.05) for r in rs], height=hgt,
                    color=colors["round1"], label="ours round 1")
        ax.barh([i + 0.5 * hgt for i in y], [max(r["central_mgm3"], 0.05) for r in rs], height=hgt,
                color=colors["central"], label="ours v3 central")
        ax.barh([i + 1.5 * hgt for i in y], [max(r["cautious_mgm3"], 0.05) for r in rs], height=hgt,
                color=colors["cautious"], label="ours v3 cautious")
        ax.set_xscale("log")
        ax.set_xlim(0.05, 5000)
        ax.set_yticks(y)
        lab = []
        for r in rs:
            s = r["case"]
            if study == "TN1637" and r["fit_weight_central"] == 0:
                s += " [not fitted]"
            if r["nist_mgm3"] == 0:
                s += " [NIST ~0]"
            if r["nist_mgm3"] >= OFFSCALE:
                s += " [NIST >=1400]"
            lab.append(s)
        ax.set_yticklabels(lab, fontsize=7.5)
        ax.invert_yaxis()
        ax.set_title(title, fontsize=9)
        ax.set_xlabel("peak indoor CO, mg/m3 (worst room, 8 h, 1 kg/h; log scale)")
        ax.grid(axis="x", which="both", alpha=0.25)
        key = "rms_log_tn1637_fitted" if study == "TN1637" else "rms_log_tn1666_" + house
        txt = "rms log error: " + ", ".join("%s %.2f" % (n, summary[n][key]) for n in ("round1", "central", "cautious")
                                             if n in summary and key in summary[n])
        ax.text(0.02, -0.07, txt, transform=ax.transAxes, fontsize=8, va="top")
    handles, labels = axes[0].get_legend_handles_labels()
    fig.legend(handles, labels, loc="lower center", ncol=4, fontsize=9, frameon=False)
    fig.suptitle("Plume + CONTAM vs NIST, generator 1 kg/h, one open 0.31 m2 window unless noted. "
                 "rms log error 0.69 = typical factor 2; 2.3 = factor 10", fontsize=10)
    fig.tight_layout(rect=(0, 0.03, 1, 1))
    fig.savefig(os.path.join(OUT_DIR, "plume_v3_vs_nist.png"), dpi=120)
    plt.close(fig)


# ---------------------------------------------------------------- main
def main():
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--fit-central", action="store_true")
    g.add_argument("--fit-cautious", action="store_true")
    g.add_argument("--check", action="store_true")
    ap.add_argument("--iters", type=int, default=250)
    ap.add_argument("--polish", action="store_true", help="--fit-central: restart only from plume.DEFAULTS")
    a = ap.parse_args()
    pool = Pool(4, initializer=_quiet)
    t0 = time.time()

    if a.fit_central:
        base = dict(plume.DEFAULTS)
        res0 = evaluate(pool, base)
        print_table(res0, "central, current constants")
        keys = FIT_CENTRAL
        x0 = from_params(base, keys)
        starts = [x0, from_params(dict(base, wall_gain=5.0, ww_frac=0.6, k_pool=0.1, k_pool_u=0.6,
                                       sigz_a=0.12, jet_len=1.0), keys)]
        if a.polish:                    # restart only from the current constants (fresh simplex)
            starts = [x0]
        params, v, nev = fit(pool, keys, base, lambda p: loss37(evaluate(pool, p, ())), starts, a.iters)
        # the pool term also reaches the back wall, so set lw_cav with the fitted constants
        params["lw_cav"] = fit_cavity(params)
        res = evaluate(pool, params, tuple(HOUSES_66))
        print_table(res, "central, FITTED")
        info = {"mode": "fit-central", "target_study": "NIST TN 1637 (MH-A_(1))",
                "loss": loss37(res), "evaluations": nev, "fit_keys": keys,
                "constants_at_bounds": at_bounds(params, keys), "lw_cav_from": "TN 1637 Fig 6 shading",
                "seconds": round(time.time() - t0, 1), "created": time.strftime("%Y-%m-%d %H:%M:%S")}
        info.update(rms_summary(res))
        info["targets"] = [{"case": t[0], "nist_mgm3": t[7], "weight": t[8], "source": t[9],
                            "ours_mgm3": round(r["peak_mgm3"], 2)} for s, _, t, r in res if s == "TN1637"]
        with open(os.path.join(OUT_DIR, "tn1637_fit_v3.json"), "w") as f:
            json.dump(dict(info, params=params), f, indent=1)
        print("wrote", write_params_json("central", params, info))
        print("DEFAULTS (central) =", json.dumps({k: round(params[k], 4) for k in list(keys) + ["lw_cav"]}))

    elif a.fit_cautious:
        base = dict(plume.DEFAULTS)
        keys = FIT_CAUTIOUS

        def objective(p):
            res = evaluate(pool, p)
            return loss66(res) + loss37(res, over_weight=OVER_WEIGHT_37)
        # start from the physics review's TN 1666-weighted refit (review/out66) and from central
        review66 = {"wall_gain": 10.45, "ww_frac": 0.94, "k_pool_u": 2.9, "sigz_a": 0.035, "sigth_a": 0.035,
                    "buoy_f13": 0.28, "jet_len": 2.35, "ww_pow": 1.51}
        starts = [from_params(dict(base, **review66), keys), from_params(dict(base, buoy_f13=0.3), keys)]
        params, v, nev = fit(pool, keys, base, objective, starts, a.iters)
        res = evaluate(pool, params, tuple(HOUSES_66))
        print_table(res, "cautious, FITTED")
        info = {"mode": "fit-cautious",
                "target_study": "NIST TN 1666 (DH-B_(2)); TN 1637 (MH-A_(1)) as a floor",
                "loss": v, "loss_definition": ("rms-log loss on TN 1666 (DH-B_(2), symmetric) + TN 1637 loss "
                                               "in which over-prediction costs %.2f of under-prediction"
                                               % OVER_WEIGHT_37),
                "evaluations": nev, "fit_keys": keys, "constants_at_bounds": at_bounds(params, keys),
                "seconds": round(time.time() - t0, 1), "created": time.strftime("%Y-%m-%d %H:%M:%S")}
        info.update(rms_summary(res))
        print("wrote", write_params_json("cautious", params, info))
        print("CAUTIOUS_OVERRIDES =", json.dumps({k: round(params[k], 4) for k in keys}))

    else:
        path, summary, _ = compare(pool)
        print(json.dumps(summary, indent=1))
        print("->", path)
    pool.close()
    print("%.0f s" % (time.time() - t0))


if __name__ == "__main__":
    main()
