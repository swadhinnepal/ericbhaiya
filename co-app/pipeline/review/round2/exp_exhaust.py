"""
exp_exhaust.py - round-2 experiment: can a physically justified change make the exhaust
direction matter (as NIST TN 1666 found) without breaking the TN 1637 fit?

TN 1637 (isothermal CFD): exhaust toward vs away at 0.9 m -> 142 vs 134 mg/m3 (ratio 0.94).
TN 1666 (hot 288 C, 7 m/s jet): away/toward ratio 0.006-0.08 at 1.8-4.6 m, 0.7-1.3 at 9-11 m.

Variants scored (TN 1637 rms log error on the fitted cases; away/toward ratios on TN 1666, DH-B_(2)):
  A  central constants (round 2): jet limited only toward the house, jet_len fitted (-> 0.3 m)
  B  central + Briggs plume rise with the PHYSICAL buoyancy of a 5 kW generator exhaust
     (F^(1/3) = 0.35 m^(4/3)/s: ~0.009 m3/s at 288 C), other constants refitted to TN 1637
  C  B + a longer jet (jet_len fixed at 2 m, the momentum length of a 7 m/s exhaust in calm air)
  D  cautious constants (fitted to TN 1666 with TN 1637 as a floor)
Run: /tmp/venv/bin/python exp_exhaust.py   (about 5 min) -> prints a table, writes exp_exhaust.json
"""
import json, math, os, sys
from multiprocessing import Pool
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", ".."))
import plume
import tune_plume as tp

PAIRS = [(1.8, 1), (4.6, 1), (9.1, 1), (10.7, 1), (1.8, 5), (4.6, 5), (9.1, 5), (10.7, 5),
         (1.8, 10), (4.6, 10), (9.1, 10), (10.7, 10)]


def ratios(res):
    """away/toward per (distance, wind) on TN 1666 DH-B_(2), and S2/S1 on TN 1637."""
    v66 = {(t[1], t[2], t[3]): r["peak_mgm3"] for s, h, t, r in res if s == "TN1666" and h == "DH-B_(2)"}
    n66 = {(t[1], t[2], t[3]): t[4] for t in tp.T66}
    out = {"tn1637_S2_over_S1": None, "tn1666": []}
    v37 = {t[0]: r["peak_mgm3"] for s, h, t, r in res if s == "TN1637"}
    out["tn1637_S2_over_S1"] = v37["S2  0.9m upwind, exhaust away"] / v37["S1  0.9m upwind, exhaust toward"]
    for d, u in PAIRS:
        out["tn1666"].append({"d": d, "U": u, "nist_A_over_T": n66[("A", d, u)] / n66[("T", d, u)],
                              "ours_A_over_T": v66[("A", d, u)] / v66[("T", d, u)]})
    return out


if __name__ == "__main__":
    pool = Pool(4, initializer=tp._quiet)
    variants = {}
    variants["A central"] = dict(plume.DEFAULTS)
    keys = {k: v for k, v in tp.FIT_CENTRAL.items() if k != "jet_len"}
    for name, extra in (("B central + physical plume rise, refit", {"buoy_f13": 0.35}),
                        ("C B + 2 m jet, refit", {"buoy_f13": 0.35, "jet_len": 2.0})):
        base = dict(plume.DEFAULTS, **extra)
        p, v, n = tp.fit(pool, keys, base, lambda q: tp.loss37(tp.evaluate(pool, q, ())),
                         [tp.from_params(base, keys)], 200)
        variants[name] = p
    variants["D cautious"] = dict(plume.CAUTIOUS)
    out = {}
    print("%-40s %8s %9s | away/toward on TN 1666 (DH-B_(2)) at d m / U m/s" % ("variant", "rms37", "S2/S1"))
    nist = None
    for name, p in variants.items():
        res = tp.evaluate(pool, p)
        r = ratios(res)
        r["rms_log_tn1637"] = math.sqrt(tp.loss37(res))
        r["rms_log_tn1666_DH-B_(2)"] = math.sqrt(tp.loss66(res))
        r["params"] = p
        out[name] = r
        nist = [x["nist_A_over_T"] for x in r["tn1666"]]
        print("%-40s %8.3f %9.2f | %s" % (name, r["rms_log_tn1637"], r["tn1637_S2_over_S1"],
                                          " ".join("%.2f" % x["ours_A_over_T"] for x in r["tn1666"])))
    print("%-40s %8s %9.2f | %s" % ("NIST", "", 134 / 142, " ".join("%.3f" % x for x in nist)))
    print("pairs:", PAIRS)
    json.dump(out, open(os.path.join(HERE, "exp_exhaust.json"), "w"), indent=1)
    pool.close()
