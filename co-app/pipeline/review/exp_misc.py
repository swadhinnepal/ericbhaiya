import os, sys, math, importlib.util
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, "/mnt/project-files/co-app/pipeline")
devnull = os.open(os.devnull, os.O_WRONLY); saved = os.dup(1); os.dup2(devnull, 1); os.dup2(devnull, 2)
import plume, prj_tools, run_contam as rc
from exp_lib import run_detail
spec = importlib.util.spec_from_file_location("pp", os.path.join(os.path.dirname(os.path.abspath(__file__)), "plume_patched.py")); pp = importlib.util.module_from_spec(spec); spec.loader.exec_module(pp)
H = "/mnt/project-files/co-app/data/houses/"
out = []
# --- bug illustration: generator 2 m DOWNWIND (north) of MH-A, wind from south 3 m/s
h = rc.load_house(H + "MH-A_(1)_23.prj"); bb = prj_tools.footprint(h)
gx, gy = rc.place_generator(h, 2.0, 0)   # north of house
gen = {"x": gx, "y": gy, "exhaust_dir": 0.0}
env = h["envelope"]
c0 = plume.co_at_openings(env, gen, 3.0, 180, 1.0, None, bb)
c1 = pp.co_at_openings(env, gen, 3.0, 180, 1.0, {"adv": 0}, bb)
c2 = pp.co_at_openings(env, gen, 3.0, 180, 1.0, None, bb)
south = [i for i, e in enumerate(env) if round(e["wazm"]) == 180]
north = [i for i, e in enumerate(env) if round(e["wazm"]) == 0]
f = lambda c, idx: (min(c[i] for i in idx), max(c[i] for i in idx))
out.append("BUG demo MH-A, gen 2 m north (DOWNWIND), wind from S 3 m/s: south (UPWIND) wall openings mg/m3 orig %.2f-%.2f | gate fix %.2f-%.2f | gate+adv %.3f-%.3f ; north wall (facing gen) orig %.1f-%.1f gate+adv %.1f-%.1f" % (
    *f(c0, south), *f(c1, south), *f(c2, south), *f(c0, north), *f(c2, north)))
# --- dT=+10 C case with orifice window element vs two-way door element (TN 1637 Fig 8 S2)
import tune_plume as tp
t = [x for x in tp.TARGETS if "dT=+10C" in x[0]][0]
for el in ("door", "orifice"):
    prj_tools.WINDOW_ELEMENT = el
    r = run_detail(tp.make_case(t))
    out.append("dT=+10C, 1 m/s, 0.9 m: window element %-7s -> peak %.1f mg/m3 (NIST 15); window flows (kg/s) %s" % (el, r["peak"]*1.145, [tuple(round(v,4) for v in w) for w in r["winflows"]]))
prj_tools.WINDOW_ELEMENT = "door"
# --- indoor temperature assumption: hot day, outdoor 35 C, indoor 20 (AC on) vs 35 (outage) vs 38
base = {"house": H + "DH-A_(1)_23.prj", "distance_m": 2.0, "angle_deg": 180, "exhaust": "toward",
        "wind_speed": 1.0, "wind_dir": 180, "temp_c": 35, "leak_factor": 1.0, "open_windows": [{"room": "living_room", "area": 0.2}]}
for tin in (20, 35, 38):
    r = run_detail(base, zone_temp_k=273.15 + tin)
    out.append("outdoor 35 C, indoor %d C: peak %.1f ppm, ACH %.2f" % (tin, r["peak"], r["ach"]))
base["temp_c"] = -10
for tin in (20, 10, 0):
    r = run_detail(base, zone_temp_k=273.15 + tin)
    out.append("outdoor -10 C, indoor %d C: peak %.1f ppm, ACH %.2f" % (tin, r["peak"], r["ach"]))
os.dup2(saved, 1); print("\n".join(out))
