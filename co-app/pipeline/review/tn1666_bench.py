"""
tn1666_bench.py - OUT-OF-SAMPLE check of the pipeline against NIST TN 1666 (Wang, Emmerich &
Powell 2010, Phase II: two-story house, FDS LES with a hot (288 C, 7 m/s) exhaust jet,
1 kg/h CO, 0.31 m2 window in the wall facing the generator, generator UPWIND, wind
perpendicular to that wall, dT = 0, 8 h). NIST values read off TN 1666 Fig. 8 (+-10 %;
values > 1400 are off-scale and shown as 1400 = lower bound; S27/S31/S32/S35 are exact text values).
None of these were used in fitting. Our houses are not NIST's DH-10, so expect only
order-of-magnitude agreement; the point is the TREND with distance and exhaust direction.

Usage: python tn1666_bench.py [plume_module_path]   (default: the pipeline's plume.py)
"""
import importlib.util, math, os, sys
from multiprocessing import Pool
PIPE = "/mnt/project-files/co-app/pipeline"
sys.path.insert(0, PIPE)
PLUME = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1].endswith(".py") else None

def _load():
    if PLUME:
        spec = importlib.util.spec_from_file_location("plume", PLUME)
        m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); sys.modules["plume"] = m
    import run_contam as rc, prj_tools
    return rc, prj_tools

# (S, exhaust, distance m, wind m/s, NIST max indoor mg/m3, exact?)
T = [(1,"T",1.8,1,1400,0),(2,"T",4.6,1,468,0),(3,"T",9.1,1,13,0),(4,"T",10.7,1,3,0),
     (5,"T",1.8,5,1400,0),(6,"T",4.6,5,1310,0),(7,"T",9.1,5,141,0),(8,"T",10.7,5,117,0),
     (9,"T",1.8,10,305,0),(10,"T",4.6,10,32,0),(11,"T",9.1,10,46,0),(12,"T",10.7,10,62,0),
     (25,"A",1.8,1,110,0),(26,"A",4.6,1,3,0),(27,"A",9.1,1,17,1),(28,"A",10.7,1,2,0),
     (29,"A",1.8,5,224,0),(30,"A",4.6,5,97,0),(31,"A",9.1,5,107,1),(32,"A",10.7,5,84,1),
     (33,"A",1.8,10,21,0),(34,"A",4.6,10,33,0),(35,"A",9.1,10,31,1),(36,"A",10.7,10,44,0)]
HOUSES = ["DH-B_(2)_23.prj", "DH-C_(1)_23.prj"]

def spot(rc, prj_tools, house_path):
    h = rc.load_house(house_path)
    names = {v["name"]: z for z, v in h["zones"].items()}
    c = prj_tools.window_candidates(h, names["living_room"])
    return sorted(c, key=lambda e: e["path"])[0]

def one(args):
    devnull = os.open(os.devnull, os.O_WRONLY); os.dup2(devnull, 1); os.dup2(devnull, 2)
    t, hp = args
    rc, prj_tools = _load()
    w = spot(rc, prj_tools, hp)
    a = math.radians(w["wazm"]); d = t[2]
    gx, gy = w["x"] + d * math.sin(a), w["y"] + d * math.cos(a)
    case = {"house": hp, "gen_xy": (gx, gy), "exhaust": (w["wazm"] + 180) % 360 if t[1] == "T" else w["wazm"],
            "wind_speed": t[3], "wind_dir": w["wazm"], "temp_c": 20.0, "leak_factor": 1.0,
            "open_windows": [{"path": w["path"], "area": 0.31}]}
    r = rc.run_case(case)
    pk = max(r["rooms"][n]["peak"] for n in r["room_names"]) * rc.MGM3_PER_PPM
    return pk, r["outdoor_at_openings_mgm3"][r["windows"][0]["path"]]

if __name__ == "__main__":
    H = "/mnt/project-files/co-app/data/houses/"
    jobs = [(t, H + h) for h in HOUSES for t in T]
    with Pool(4) as p:
        res = p.map(one, jobs)
    n = len(T)
    print("TN 1666 check, plume =", PLUME or "pipeline plume.py")
    print("%-4s %-3s %5s %4s %8s | %-26s | %-26s" % ("S", "ex", "d_m", "U", "NIST", HOUSES[0] + " ours (x)", HOUSES[1] + " ours (x)"))
    logs = {h: [] for h in HOUSES}
    for i, t in enumerate(T):
        cells = []
        for k, h in enumerate(HOUSES):
            pk, cw = res[k * n + i]
            cells.append("%8.1f (x%6.2f)" % (pk, pk / t[4]))
            if not (t[4] >= 1400 and pk >= 1400):
                logs[h].append(math.log((pk + 1) / (t[4] + 1)))
        print("S%-3d %-3s %5.1f %4d %8.0f | %-26s | %-26s" % (t[0], t[1], t[2], t[3], t[4], cells[0], cells[1]))
    for h in HOUSES:
        L = logs[h]; far = [l for l, t in zip(L, T) if t[2] >= 9]
        print("%s: rms log error %.2f (typical factor %.1f); mean log ratio at 9.1-10.7 m: %.2f (factor %.2f)" % (
            h, math.sqrt(sum(x * x for x in L) / len(L)), math.exp(math.sqrt(sum(x * x for x in L) / len(L))),
            sum(far) / len(far), math.exp(sum(far) / len(far))))
