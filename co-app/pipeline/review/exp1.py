import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
devnull = os.open(os.devnull, os.O_WRONLY); saved = os.dup(1); os.dup2(devnull, 1); os.dup2(devnull, 2)
from exp_lib import *
H = "/mnt/project-files/co-app/data/houses/"
base = {"house": H + "DH-A_(1)_23.prj", "distance_m": 2.0, "angle_deg": 180, "exhaust": "toward",
        "wind_speed": 2.0, "wind_dir": 180, "temp_c": 0, "leak_factor": 1.0,
        "open_windows": [{"room": "living_room", "area": 0.2}]}
out = []
r5 = run_detail(base); r1 = run_detail(base, step_min=1)
out.append("E1 time step: peak ppm 5-min %.3f vs 1-min %.3f (diff %.2f%%); 8h mean %.3f vs %.3f" % (
    r5["peak"], r1["peak"], 100*(r5["peak"]/r1["peak"]-1),
    sum(r5["series"][r5["worst"]])/len(r5["series"][r5["worst"]]), sum(r1["series"][r1["worst"]])/len(r1["series"][r1["worst"]])))
r2 = run_detail(dict(base, q_kg_h=2.0))
out.append("E2 linearity: q=2 / q=1 peak ratio = %.6f" % (r2["peak"]/r5["peak"]))
for r, lab in ((r5, "5-min"), (r1, "1-min")):
    out.append("E3 mass balance (%s): in %.4f g, out %.4f g, stored %.4f g, imbalance (in-out-stored)/in = %.3f%%" % (
        lab, r["m_in"]*1e3, r["m_out"]*1e3, r["stored"]*1e3, 100*(r["m_in"]-r["m_out"]-r["stored"])/r["m_in"]))
# E4 native-wind vs WPC pressures, several wind speeds/directions, no window and with window
for ws, wd_ in ((2, 0), (5, 45), (10, 200)):
    for w in ([], [{"room": "living_room", "area": 0.2}]):
        c = dict(base, wind_speed=ws, wind_dir=wd_, temp_c=20, open_windows=w)
        a = run_detail(c); b = run_detail(c, native_wind=True)
        out.append("E4 wind %2d m/s from %3d, windows=%d: ACH WPC-pressures %.3f vs ContamX-native %.3f; peak %.2f vs %.2f ppm" % (ws, wd_, len(w), a["ach"], b["ach"], a["peak"], b["peak"]))
# E6 density used for kg/kg at cold outdoor temp
c = dict(base, temp_c=-10)
a = run_detail(c); b = run_detail(c, mf_rho=101325/(287.055*263.15))
out.append("E6 outdoor -10C: peak with rho=1.2041 %.3f vs rho(outdoor)=%.4f -> %.3f ppm (%.1f%%)" % (a["peak"], 101325/(287.055*263.15), b["peak"], 100*(b["peak"]/a["peak"]-1)))
os.dup2(saved, 1)
print("\n".join(out))
