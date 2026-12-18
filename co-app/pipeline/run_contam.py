"""
run_contam.py - one full physics run: plume model -> CONTAM -> CO in every room.

Inputs (a "case"): house file, generator spot and exhaust direction, wind speed and
direction, outdoor and indoor temperature, house leakiness, CO emission rate, optional
open windows.
Output: CO (ppm) in each room every 5 minutes for 8 hours, summarised as the peak and
the 8-hour average per room, plus airflow checks (whole-house air changes per hour and
the net flow through each open window).

CONTAM's answer is linear in the emission rate (no chemistry, fixed airflows), so the
sweep runs at 1 kg/h and the app scales to the generator's rate.

Fixes (Dec 2026 check):
  * wind pressure: the PRJ "wPmod" is a modifier on the wind PRESSURE (CONTAM applies
    Pw = 0.5*rho*wPmod*Cp*U^2). We had squared it as a speed modifier, which made all
    wind pressures 0.36x too small. Verified: our pressures now give the same airflows
    as ContamX's own wind calculation (0.30 ACH at 5 m/s, 0.75 at 10 m/s for MH-A).
  * open windows (TN 1637 had one) - see prj_tools.window_openings.
Round 2 (Dec 2026, review/ROUND2_CHANGES.md):
  * indoor temperature is an input (case["indoor_c"], default 20 C). In a power outage
    there is no air conditioning, so a fixed 20 C house on a 35 C day was impossible and
    reversed the stack effect. Attic/crawlspace follow the outdoor temperature.
  * units: outdoor mg/m3 -> kg/kg uses the density of air at the OUTDOOR temperature, and
    ppm is a mole fraction (kg/kg x 28.965/28.010 x 1e6), the same at any temperature.
    (Before: fixed 20 C density and the 25 C factor 1.145 -> +13 % at -10 C, -3 % at 35 C.)
  * extra_plumes: a second plume (the cautious constants) can ride along in the SAME
    CONTAM run as a second CO tracer, so both labels see exactly the same airflows.
"""
import math
import os
import sys
import tempfile

from contamxpy import cxLib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import plume
import prj_tools

RHO = 1.2041                 # kg/m3 air at 20 C: only used to turn kg/s flows into m3/h
_HOUSE_CACHE = {}


def load_house(prj_path):
    if prj_path not in _HOUSE_CACHE:
        _HOUSE_CACHE[prj_path] = prj_tools.read_house(prj_path)
    return _HOUSE_CACHE[prj_path]


def is_room(zone):
    """Occupied room (not attic / garage / crawlspace / HVAC duct node)."""
    return prj_tools.zone_kind(zone) == "room"


def room_zones(house):
    return [z for z, v in house["zones"].items() if is_room(v)]


def place_generator(house, distance_m, angle_deg):
    """Generator `distance_m` from the house outline, in direction `angle_deg` from its centre."""
    x0, x1, y0, y1 = prj_tools.footprint(house)
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    a = math.radians(angle_deg)
    dx, dy = math.sin(a), math.cos(a)
    # distance from the rectangle grows monotonically along the ray: bisection
    def dist(t):
        px, py = cx + dx * t, cy + dy * t
        return math.hypot(max(x0 - px, 0, px - x1), max(y0 - py, 0, py - y1))
    lo, hi = 0.0, 1.0
    while dist(hi) < distance_m:
        hi *= 2
    for _ in range(50):
        mid = (lo + hi) / 2
        lo, hi = (mid, hi) if dist(mid) < distance_m else (lo, mid)
    return cx + dx * hi, cy + dy * hi


def nearest_opening_distance(openings, gx, gy):
    return min(math.hypot(e["x"] - gx, e["y"] - gy) for e in openings)


def exhaust_direction(house, gx, gy, ex):
    """Compass direction the exhaust points: 'toward' / 'away' / 'side' (relative to the
    house centre) or a number of degrees."""
    x0, x1, y0, y1 = prj_tools.footprint(house)
    to_house = math.degrees(math.atan2((x0 + x1) / 2 - gx, (y0 + y1) / 2 - gy)) % 360
    if ex == "toward":
        return to_house
    if ex == "away":
        return (to_house + 180) % 360
    if ex == "side":
        return (to_house + 90) % 360
    return float(ex) % 360


def resolve_windows(house, spec):
    """
    spec: list of windows, each either
          {"path": envelope path nr, "area": m2}  or  {"room": name, "wall": azimuth, "area": m2}
          ("wall" optional: first candidate wall of that room).
    """
    out = []
    names = {v["name"]: z for z, v in house["zones"].items()}
    for w in spec or []:
        # optional per-window "width" (m) and "centre_m" (centre height above the floor)
        extra = {k: float(w[k]) for k in ("width", "centre_m") if k in w}
        if "path" in w:
            out.append(dict(extra, path=int(w["path"]), area=float(w.get("area", 0.31))))
            continue
        cands = prj_tools.window_candidates(house, names[w["room"]])
        if "wall" in w:
            cands = [c for c in cands if abs(((c["wazm"] - w["wall"]) + 180) % 360 - 180) < 1] or cands
        out.append(dict(extra, path=cands[0]["path"], area=float(w.get("area", 0.31))))
    return prj_tools.window_openings(house, out)


def run_case(case, workdir=None, keep=False, plume_params=None, want_series=False,
             extra_plumes=None, mass_balance=False):
    """
    case keys: house (path), distance_m, angle_deg (or gen_xy=(x, y) metres in sketch coords),
               exhaust ("toward" | "away" | "side" | degrees), wind_speed, wind_dir (from, deg),
               temp_c (outdoor), indoor_c (lived-in rooms, default 20), leak_factor,
               q_kg_h (default 1.0), hours (8), open_windows: list (see resolve_windows).
    plume_params: plume constants for the main CO tracer (None = plume.DEFAULTS, central).
    extra_plumes: optional {name: plume constants}, e.g. {"cautious": plume.CAUTIOUS}. Each
                  becomes one more CO tracer in the same run; results under out["extra"][name].
    mass_balance: also add up the CO that came in and went out through every outside
                  opening, and how much is stored in the house at the end (check only).
    """
    house = load_house(case["house"])
    hours = case.get("hours", 8)
    if case.get("gen_xy") is not None:
        gx, gy = case["gen_xy"]
    else:
        gx, gy = place_generator(house, case["distance_m"], case["angle_deg"])
    bbox = prj_tools.footprint(house)
    gen = {"x": gx, "y": gy, "exhaust_dir": exhaust_direction(house, gx, gy, case.get("exhaust", "away"))}

    windows = resolve_windows(house, case.get("open_windows"))
    env = house["envelope"] + windows
    sets = [("main", plume_params)] + list((extra_plumes or {}).items())
    concs = [plume.co_at_openings(env, gen, case["wind_speed"], case["wind_dir"],
                                  case.get("q_kg_h", 1.0), prm, bbox) for _, prm in sets]
    t_out_c = case.get("temp_c", 20.0)
    t_in_c = case.get("indoor_c", 20.0)
    # kg CO per kg outdoor air at each opening, one list per tracer
    mf_out = {e["path"]: [plume.mgm3_to_mass_fraction(c[i], t_out_c) for c in concs]
              for i, e in enumerate(env)}
    by_path = {e["path"]: e for e in env}

    # wind pressure on each opening: Pw = 0.5 * rho * wPmod * Cp(angle) * U^2
    # (wPmod is CONTAM's terrain/height modifier on the wind pressure, ~0.36 here)
    def wp_for(e):
        prof = house["profiles"].get(e["wpp"])
        if not prof:
            return 0.0
        rel = case["wind_dir"] - e["wazm"]
        return 0.5 * RHO * e["wPmod"] * case["wind_speed"] ** 2 * prj_tools.cp_at(prof, rel)

    own_dir = workdir is None
    workdir = workdir or tempfile.mkdtemp(prefix="cx_")
    run_prj = os.path.join(workdir, "run.prj")
    ns = len(sets)
    prj_tools.write_run_file(house, run_prj, hours=hours, zone_temp_k=t_in_c + 273.15,
                             outdoor_temp_k=t_out_c + 273.15,
                             leak_factor=case.get("leak_factor", 1.0), windows=windows, n_species=ns)

    def set_env(cxl):
        cxl.setAmbtTemperature(t_out_c + 273.15)
        cxl.setAmbtWindSpeed(case["wind_speed"])
        cxl.setAmbtWindDirection(case["wind_dir"] % 360)
        for pth in cxl.envPaths:
            e = by_path.get(pth.nr)
            if e is None:          # e.g. HVAC outdoor-air intakes (fans are off)
                cxl.setEnvelopeWP(pth.envIndex, 0.0)
                for s in range(ns):
                    cxl.setEnvelopeMF(pth.envIndex, s, 0.0)
                continue
            cxl.setEnvelopeWP(pth.envIndex, wp_for(e))
            for s in range(ns):
                cxl.setEnvelopeMF(pth.envIndex, s, mf_out[pth.nr][s])

    cxl = cxLib(run_prj, 1, True, set_env)
    cxl.setupSimulation(1)
    dt = cxl.getSimTimeStep()
    nsteps = int(round(hours * 3600 / dt))
    zones = [z for z in cxl.zones]
    series = [{z.name: [] for z in zones} for _ in range(ns)]
    amb = [pth.nr for pth in cxl.envPaths if pth.nr in by_path]
    m_in = [0.0] * ns
    m_out = [0.0] * ns
    for _ in range(nsteps):
        set_env(cxl)            # steady weather; kept per step so the loop can take a schedule
        cxl.doSimStep(1)
        for s in range(ns):
            for z in zones:
                series[s][z.name].append(plume.mass_fraction_to_ppm(cxl.getZoneMassFraction(z.nr, s)))
        if mass_balance:
            # CO mass through each outside opening this step (kg). Positive flow = into the
            # house, carrying outdoor air; negative = out, carrying the zone's air.
            for nr in amb:
                to_zone = by_path[nr]["zone"]
                for f in cxl.getPathFlow(nr):
                    for s in range(ns):
                        if f > 0:
                            m_in[s] += f * mf_out[nr][s] * dt
                        else:
                            m_out[s] += -f * cxl.getZoneMassFraction(to_zone, s) * dt

    # airflow check (weather is steady, so the last step is representative)
    rooms = set(room_zones(house))
    vol = sum(house["zones"][z]["vol"] for z in rooms)
    inflow = 0.0
    for nr, p in house["paths"].items():
        fin = p["from"] not in rooms and p["to"] in rooms
        fout = p["from"] in rooms and p["to"] not in rooms
        for f in cxl.getPathFlow(nr):
            if (fin and f > 0) or (fout and f < 0):
                inflow += abs(f)
    win_flow = []
    for w in windows:
        f0, f1 = cxl.getPathFlow(w["path"])
        win_flow.append({"in_m3h": (max(f0, 0) + max(f1, 0)) / RHO * 3600,
                         "out_m3h": (max(-f0, 0) + max(-f1, 0)) / RHO * 3600})
        inflow += max(f0, 0) + max(f1, 0)
    stored = [0.0] * ns
    if mass_balance:
        temps = prj_tools.zone_temperatures_k(house, t_in_c + 273.15, t_out_c + 273.15)
        for z in zones:
            m_air = plume.air_density(temps[z.nr] - 273.15) * house["zones"][z.nr]["vol"]
            for s in range(ns):
                stored[s] += cxl.getZoneMassFraction(z.nr, s) * m_air
    cxl.endSimulation()
    if own_dir and not keep:
        try:
            for f in os.listdir(workdir):
                os.remove(os.path.join(workdir, f))
            os.rmdir(workdir)
        except OSError:
            pass

    def summary(s):
        return {name: {"peak": max(v), "mean": sum(v) / len(v)} for name, v in series[s].items()}

    out = {
        "gen": gen,
        "nearest_opening_m": nearest_opening_distance(env, gx, gy),
        "outdoor_at_openings_mgm3": {e["path"]: c for e, c in zip(env, concs[0])},
        "rooms": summary(0),
        "room_names": [house["zones"][z]["name"] for z in sorted(rooms)],
        "ach": inflow / RHO / vol * 3600 if vol else float("nan"),
        "windows": [dict(w, **f) for w, f in zip(windows, win_flow)],
        "temp_out_c": t_out_c, "temp_in_c": t_in_c,
        "extra": {},
    }
    for s, (name, _) in enumerate(sets[1:], start=1):
        out["extra"][name] = {"rooms": summary(s),
                              "outdoor_at_openings_mgm3": {e["path"]: c for e, c in zip(env, concs[s])}}
    if mass_balance:
        names = [n for n, _ in sets]
        out["mass_balance"] = {n: {"in_kg": m_in[s], "out_kg": m_out[s], "stored_kg": stored[s],
                                   "error_frac": (m_in[s] - m_out[s] - stored[s]) / m_in[s] if m_in[s] > 0 else 0.0}
                               for s, n in enumerate(names)}
    if want_series:
        out["series"] = series[0]
    return out


def max_outdoor_ppm(out):
    """Highest outdoor CO at any opening of a run, in ppm (mole fraction, outdoor temperature),
    for the check 'indoor CO can never be higher than the highest outdoor CO'."""
    c = max(out["outdoor_at_openings_mgm3"].values())
    return plume.mass_fraction_to_ppm(plume.mgm3_to_mass_fraction(c, out["temp_out_c"]))


if __name__ == "__main__":
    import time
    h = sys.argv[1]
    t = time.time()
    r = run_case({"house": h, "distance_m": 4.6, "angle_deg": 0, "exhaust": "toward",
                  "wind_speed": 2.0, "wind_dir": 0, "temp_c": 0, "indoor_c": 18, "leak_factor": 1.0},
                 extra_plumes={"cautious": plume.CAUTIOUS}, mass_balance=True)
    print("run time %.2f s, ACH %.2f" % (time.time() - t, r["ach"]))
    print("generator", r["gen"], "nearest opening %.1f m" % r["nearest_opening_m"])
    for k, v in r["rooms"].items():
        c = r["extra"]["cautious"]["rooms"][k]
        print("%-24s peak %8.1f ppm  mean %8.1f ppm | cautious peak %8.1f  mean %8.1f"
              % (k, v["peak"], v["mean"], c["peak"], c["mean"]))
    print("mass balance:", {k: round(v["error_frac"], 6) for k, v in r["mass_balance"].items()})
