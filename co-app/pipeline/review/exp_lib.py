"""Experiment helpers for the physics review (does not modify the pipeline)."""
import math, os, sys, tempfile, shutil
sys.path.insert(0, "/mnt/project-files/co-app/pipeline")
from contamxpy import cxLib
import plume, prj_tools, run_contam as rc

RHO = 1.2041

def run_detail(case, step_min=5, plume_mod=None, native_wind=False, zone_temp_k=293.15,
               mf_rho=None, plume_params=None):
    """Re-implementation of run_contam.run_case that also records path flows for a mass balance.
    native_wind: let ContamX compute envelope wind pressures itself (flag 1) instead of WPC pressures.
    mf_rho: density used for mg/m3 -> kg/kg at the openings (default 1.2041 like the pipeline)."""
    pm = plume_mod or plume
    house = rc.load_house(case["house"])
    hours = case.get("hours", 8)
    if case.get("gen_xy") is not None:
        gx, gy = case["gen_xy"]
    else:
        gx, gy = rc.place_generator(house, case["distance_m"], case["angle_deg"])
    bbox = prj_tools.footprint(house)
    cx, cy = (bbox[0] + bbox[1]) / 2, (bbox[2] + bbox[3]) / 2
    to_house = math.degrees(math.atan2(cx - gx, cy - gy)) % 360
    ex = case.get("exhaust", "away")
    ex_dir = {"toward": to_house, "away": (to_house + 180) % 360, "side": (to_house + 90) % 360}.get(ex)
    if ex_dir is None: ex_dir = float(ex) % 360
    gen = {"x": gx, "y": gy, "exhaust_dir": ex_dir}
    windows = rc.resolve_windows(house, case.get("open_windows"))
    env = house["envelope"] + windows
    conc = pm.co_at_openings(env, gen, case["wind_speed"], case["wind_dir"], case.get("q_kg_h", 1.0),
                             plume_params, bbox)
    by_path = {e["path"]: (e, c) for e, c in zip(env, conc)}
    def wp_for(e):
        prof = house["profiles"].get(e["wpp"])
        if not prof: return 0.0
        return 0.5 * RHO * e["wPmod"] * case["wind_speed"] ** 2 * prj_tools.cp_at(prof, case["wind_dir"] - e["wazm"])
    wd = tempfile.mkdtemp(prefix="rv_")
    run_prj = os.path.join(wd, "run.prj")
    prj_tools.write_run_file(house, run_prj, hours=hours, step_min=step_min, zone_temp_k=zone_temp_k,
                             leak_factor=case.get("leak_factor", 1.0), windows=windows)
    if native_wind:
        L = open(run_prj, encoding="latin-1").read().splitlines()
        pi, n = prj_tools._find_section(L, "flow paths")
        pe = prj_tools._section_end(L, pi)
        for j in range(pi + 1, pe):
            p = L[j].split()
            if len(p) > 3 and p[0].isdigit() and p[2] == "-1" and int(p[1]) & 2:
                p[1] = str((int(p[1]) & ~2) | 1 | 4); L[j] = " ".join(p)
        open(run_prj, "w", encoding="latin-1").write("\n".join(L) + "\n")
    t_amb = case.get("temp_c", 20.0) + 273.15
    rho_mf = mf_rho if mf_rho else RHO
    def set_env(cxl):
        cxl.setAmbtTemperature(t_amb)
        cxl.setAmbtWindSpeed(case["wind_speed"])
        cxl.setAmbtWindDirection(case["wind_dir"] % 360)
        for pth in cxl.envPaths:
            item = by_path.get(pth.nr)
            if item is None:
                if not native_wind: cxl.setEnvelopeWP(pth.envIndex, 0.0)
                cxl.setEnvelopeMF(pth.envIndex, 0, 0.0); continue
            e, c = item
            if not native_wind: cxl.setEnvelopeWP(pth.envIndex, wp_for(e))
            cxl.setEnvelopeMF(pth.envIndex, 0, c * 1e-6 / rho_mf)
    cxl = cxLib(run_prj, 0 if native_wind else 1, True, set_env)
    cxl.setupSimulation(1)
    dt = cxl.getSimTimeStep()
    nsteps = int(round(hours * 3600 / dt))
    zones = list(cxl.zones)
    zvol = {z: house["zones"][z]["vol"] for z in house["zones"]}
    allp = sorted(house["paths"]) + [w["path"] for w in windows]
    amb_paths = [nr for nr in allp if (house["paths"].get(nr, {"from": -1})["from"] == -1) or nr in [w["path"] for w in windows]]
    pto = {nr: house["paths"][nr]["to"] if nr in house["paths"] else next(w["zone"] for w in windows if w["path"] == nr) for nr in amb_paths}
    mf_out = {nr: (by_path[nr][1] * 1e-6 / rho_mf if nr in by_path else 0.0) for nr in amb_paths}
    series = {z.name: [] for z in zones}
    m_in = m_out = 0.0
    for _ in range(nsteps):
        set_env(cxl); cxl.doSimStep(1)
        mf = {z.nr: cxl.getZoneMassFraction(z.nr, 0) for z in zones}
        for nr in amb_paths:
            for f in cxl.getPathFlow(nr):
                if f > 0: m_in += f * mf_out[nr] * dt
                else: m_out += -f * mf[pto[nr]] * dt
        for z in zones:
            series[z.name].append(mf[z.nr] * RHO * 1e6 / rc.MGM3_PER_PPM)
    # mass stored (zone density at zone temperature)
    rho_z = 101325 / (287.055 * zone_temp_k)
    stored = sum(mf[z.nr] * rho_z * zvol[z.nr] for z in zones)
    rooms = set(rc.room_zones(house))
    vol = sum(house["zones"][z]["vol"] for z in rooms)
    inflow = 0.0
    for nr, p in house["paths"].items():
        fin = p["from"] not in rooms and p["to"] in rooms
        fout = p["from"] in rooms and p["to"] not in rooms
        for f in cxl.getPathFlow(nr):
            if (fin and f > 0) or (fout and f < 0): inflow += abs(f)
    for w in windows:
        inflow += sum(max(f, 0) for f in cxl.getPathFlow(w["path"]))
    winflows = [cxl.getPathFlow(w["path"]) for w in windows]
    cxl.endSimulation()
    shutil.rmtree(wd, ignore_errors=True)
    names = [house["zones"][z]["name"] for z in sorted(rooms)]
    return {"series": series, "names": names, "dt": dt, "m_in": m_in, "m_out": m_out, "stored": stored,
            "ach": inflow / RHO / vol * 3600, "conc": dict(zip([e["path"] for e in env], conc)),
            "peak": max(max(series[n]) for n in names), "winflows": winflows,
            "worst": max(names, key=lambda n: max(series[n]))}
