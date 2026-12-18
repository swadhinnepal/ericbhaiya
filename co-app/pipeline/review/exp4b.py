import os, sys, tempfile, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
devnull = os.open(os.devnull, os.O_WRONLY); saved = os.dup(1); os.dup2(devnull, 1); os.dup2(devnull, 2)
from exp_lib import *
H = "/mnt/project-files/co-app/data/houses/"
def native_ach(case):
    house = rc.load_house(case["house"]); windows = rc.resolve_windows(house, case.get("open_windows"))
    wd = tempfile.mkdtemp(); prj = os.path.join(wd, "r.prj")
    prj_tools.write_run_file(house, prj, windows=windows)
    L = open(prj, encoding="latin-1").read().splitlines()
    pi, n = prj_tools._find_section(L, "flow paths"); pe = prj_tools._section_end(L, pi)
    for j in range(pi + 1, pe):
        p = L[j].split()
        if len(p) > 3 and p[0].isdigit() and p[2] == "-1" and int(p[1]) & 2:
            p[1] = str((int(p[1]) & ~6) | 1); L[j] = " ".join(p)
    open(prj, "w", encoding="latin-1").write("\n".join(L) + "\n")
    def set_env(cxl):
        cxl.setAmbtTemperature(case["temp_c"] + 273.15); cxl.setAmbtWindSpeed(case["wind_speed"]); cxl.setAmbtWindDirection(case["wind_dir"])
    cxl = cxLib(prj, 0, True, set_env); cxl.setupSimulation(1)
    for _ in range(3): set_env(cxl); cxl.doSimStep(1)
    rooms = set(rc.room_zones(house)); vol = sum(house["zones"][z]["vol"] for z in rooms); inflow = 0
    for nr, p in house["paths"].items():
        fin = p["from"] not in rooms and p["to"] in rooms; fout = p["from"] in rooms and p["to"] not in rooms
        for f in cxl.getPathFlow(nr):
            if (fin and f > 0) or (fout and f < 0): inflow += abs(f)
    for w in windows: inflow += sum(max(f, 0) for f in cxl.getPathFlow(w["path"]))
    cxl.endSimulation(); shutil.rmtree(wd, ignore_errors=True)
    return inflow / RHO / vol * 3600
out=[]
for hs in ("DH-A_(1)_23.prj", "MH-A_(1)_23.prj", "DH-C_(1)_23.prj"):
  base = {"house": H + hs, "distance_m": 2.0, "angle_deg": 180, "exhaust": "toward", "temp_c": 20, "leak_factor": 1.0}
  for ws, wd_ in ((2, 0), (5, 45), (10, 200)):
    for w in ([], [{"room": "living_room", "area": 0.2}]):
        c = dict(base, wind_speed=ws, wind_dir=wd_, open_windows=w)
        a = run_detail(c)["ach"]; b = native_ach(c)
        out.append("%-16s wind %2d m/s from %3d, windows=%d: ACH script pressures %.3f vs ContamX native %.3f (ratio %.3f)" % (hs, ws, wd_, len(w), a, b, a/b if b else float('nan')))
os.dup2(saved, 1); print("\n".join(out))
