"""Write review/before_after_tn1637_tn1666.csv: original constants vs fixes A+B (+ joint-fit variants if present)."""
import csv, json, os, sys
from multiprocessing import Pool
sys.argv = [sys.argv[0]]
import tune_joint as tj
configs = [("original (pipeline DEFAULTS)", {"adv": 0, "ww_gate": 0}),
           ("fix A+B (gate + advection), same fitted constants", {})]
for name, path in (("joint refit TN1637+TN1666 (diagnostic only)", "out/joint_fit.json"),
                   ("TN1666-weighted refit (conservative variant)", "out66/joint_fit.json")):
    if os.path.exists(path):
        configs.append((name, json.load(open(path))["params"]))
pool = Pool(4, initializer=tj._quiet)
rows = []; summ = []
for name, p in configs:
    r37, r66 = tj.evaluate(pool, dict(tj.plume.DEFAULTS, **p))
    summ.append((name, (tj.loss37(r37)) ** .5, (tj.loss66(r66)) ** .5))
    for t, v in zip(tj.tp.TARGETS, r37):
        rows.append({"config": name, "study": "TN1637 (CFD0, 1-story MH-A)", "case": t[0], "nist_mgm3": t[7],
                     "fit_weight": t[8], "ours_mgm3": round(v, 2), "ratio": round(v / t[7], 3)})
    for t, v in zip(tj.b66.T, r66):
        rows.append({"config": name, "study": "TN1666 (FDS hot exhaust, 2-story; ours DH-B_(2))",
                     "case": "S%d exhaust %s d=%.1f m U=%d m/s" % t[:4], "nist_mgm3": t[4],
                     "fit_weight": "", "ours_mgm3": round(v, 2), "ratio": round(v / t[4], 3)})
with open("before_after_tn1637_tn1666.csv", "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
for s in summ: print("%-55s rms log err TN1637(fitted) %.3f  TN1666 %.3f" % s)
