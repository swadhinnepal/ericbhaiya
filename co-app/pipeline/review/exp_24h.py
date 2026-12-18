import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
devnull = os.open(os.devnull, os.O_WRONLY); saved = os.dup(1); os.dup2(devnull, 1); os.dup2(devnull, 2)
from exp_lib import run_detail
H = "/mnt/project-files/co-app/data/houses/"
out = []
for hs, ws, t in (("DH-C_(1)_23.prj", 1.0, 20), ("DH-A_(1)_23.prj", 2.0, 5), ("MH-A_(1)_23.prj", 3.0, 0)):
    c = {"house": H + hs, "distance_m": 3.0, "angle_deg": 180, "exhaust": "toward", "wind_speed": ws, "wind_dir": 180,
         "temp_c": t, "leak_factor": 1.0, "hours": 24}
    r = run_detail(c)
    s = r["series"][r["worst"]]; n8 = int(8 * 3600 / r["dt"])
    out.append("%s U=%.0f T=%d: ACH %.2f, worst room %s: 8 h value %.2f ppm, 24 h value %.2f ppm (24h/8h = %.2f)" % (hs, ws, t, r["ach"], r["worst"], s[n8 - 1], s[-1], s[-1] / s[n8 - 1]))
os.dup2(saved, 1); print("\n".join(out))
