import os, sys
sys.path.insert(0, "/mnt/project-files/co-app/pipeline")
devnull = os.open(os.devnull, os.O_WRONLY); saved = os.dup(1); os.dup2(devnull, 1); os.dup2(devnull, 2)
import tune_plume as tp, run_contam as rc
out = []
for ws, nist in ((1, 12), (10, 3)):
    for lab, t in (("as pipeline: upwind, 0.31 m2", ("x", 7.6, 180, ws, 20, 0.31, "T")),
                   ("per Table 1: downwind, 0.05 m2", ("x", 7.6, 0, ws, 20, 0.05, "T"))):
        r = rc.run_case(tp.make_case(t))
        pk = max(r["rooms"][n]["peak"] for n in r["room_names"]) * 1.145
        out.append("7.6 m, %2d m/s, %-32s ours %.2f mg/m3 (NIST %d)" % (ws, lab, pk, nist))
os.dup2(saved, 1); print("\n".join(out))
