"""
prj_tools.py - read a NIST CONTAM house file (.prj) and prepare it for a generator CO run.

What it does, in plain words:
  1. Reads the house: its levels (floors), rooms (zones) and leaks/openings (flow paths).
  2. Finds where each outside opening is, using the CONTAM sketch grid (NIST's 2024 house
     files are drawn at 1 grid cell = 1 ft) and the direction the wall faces (wall azimuth).
  3. Writes a new copy of the house file that
       - tracks one pollutant, carbon monoxide (CO),
       - lets our Python script set the outdoor CO and wind pressure at every opening
         (CONTAM calls this "WPC mode"),
       - runs for 8 hours in 5-minute steps,
       - turns the furnace fan and exhaust fans off (power outage).

Nothing here is AI. It is bookkeeping so the physics simulator (ContamX) gets the right inputs.
"""
import math
import re

SECTION_RE = re.compile(r"^\s*(-?\d+)\s+!\s+([a-zA-Z /]+):")


def _find_section(lines, name):
    """Index of the line '<count> ! <name>:'."""
    for i, ln in enumerate(lines):
        m = SECTION_RE.match(ln)
        if m and m.group(2).strip() == name:
            return i, int(m.group(1))
    raise KeyError(name)


def _section_end(lines, start):
    """Index of the '-999' line that closes the section starting at `start`."""
    for j in range(start + 1, len(lines)):
        if lines[j].strip() == "-999":
            return j
    raise ValueError("no -999 after line %d" % start)


# ---------------------------------------------------------------- house data corrections
# DH-B_(1): its exterior-wall leak element "ext_wall" has an effective leakage area of
# 0.00468 m2 per m2 of wall, about 30x the other five NIST houses (0.000124-0.000258).
# That gives ACH50 = 78 straight to outdoors (139 including the ceiling and garage walls,
# which use the same element), while real houses built after 2000 sit around ACH50 2-9.
# NIST TN 2329 (Lima, Persily & Emmerich 2025, Table 21) set every dwelling's leakage from
# a normalized leakage NL by age and floor area: houses built 2000 and later get NL 0.45 for
# 148-223 m2 (DH-B_(1), 174 m2) and NL 0.35 above 223 m2 (its sibling DH-B_(2), 305 m2).
# Both houses are two-story with the same wall construction, so we scale DH-B_(1)'s ext_wall
# element until its NL is 0.45/0.35 times DH-B_(2)'s NL computed the same way from the files:
#   NL(file) DH-B_(2) = 0.261, DH-B_(1) = 10.14  ->  factor = 0.261 * 0.45/0.35 / 10.14 = 0.0329
# (about 1/30, the value the physics review suggested). Result: ELA 0.000154 m2/m2,
# ACH50 2.6 direct / 4.6 including ceiling and garage walls (others: 1.6-3.1 / 2.6-8.7).
# The house FILE is not changed: the correction is applied every time the file is read.
# Cross-check: TN 2329 gives attached-garage walls 2x the house's wall leakage; DH-B_(1)'s
# garage_wall element (0.000176) would imply 0.000088 for ext_wall, i.e. an even tighter
# house (factor 1/53). We use the NL rule because that is how TN 2329 says leakage was set.
LEAK_CORRECTIONS = {
    "DH-B_(1)_23.prj": {"ext_wall": 0.0329},
}


def _scale_leak_elements(lines, factors):
    """Multiply the flow coefficients (and the stored leakage area) of the named plr_leak
    elements by the given factors. Element data line: lam turb expt Cd dP area1 area2 area3 ..."""
    ei, _ = _find_section(lines, "flow elements")
    end = _section_end(lines, ei)
    done = set()
    j = ei + 1
    while j < end:
        p = lines[j].split()
        if len(p) == 4 and p[0].isdigit() and p[3] in factors:
            if not p[2].startswith("plr_leak"):
                raise ValueError("leak correction only for plr_leak elements, got %s" % p[2])
            f = factors[p[3]]
            d = lines[j + 2].split()
            d[0] = "%.6g" % (float(d[0]) * f)        # laminar coefficient
            d[1] = "%.6g" % (float(d[1]) * f)        # turbulent coefficient (sets the flow)
            for k in (5, 6, 7):                     # leakage area per item / length / area
                d[k] = "%.6g" % (float(d[k]) * f)
            lines[j + 2] = " " + " ".join(d)
            done.add(p[3])
            j += 3
        else:
            j += 1
    missing = set(factors) - done
    if missing:
        raise KeyError("leak correction: element(s) not found: %s" % sorted(missing))


def read_house(path):
    """Parse the parts of a .prj file this project needs. Returns a dict.
    House-specific data corrections (LEAK_CORRECTIONS) are applied here."""
    import os
    with open(path, encoding="latin-1") as f:
        lines = f.read().splitlines()
    corr = LEAK_CORRECTIONS.get(os.path.basename(path))
    if corr:
        _scale_leak_elements(lines, corr)

    # sketch scale (metres per grid cell) is on line 6: "scale us orgRow orgCol invYaxis showGeom"
    scale = float(lines[5].split()[0])

    # ---- levels and their sketch icons
    li, nlev = _find_section(lines, "levels plus icon data")
    levels = {}
    icons = []  # (level_nr, icon_type, col, row, number)
    j = li + 1
    for _ in range(nlev):
        while lines[j].lstrip().startswith("!"):
            j += 1
        parts = lines[j].split()
        lev_nr, ref_ht, del_ht, n_icons = int(parts[0]), float(parts[1]), float(parts[2]), int(parts[3])
        levels[lev_nr] = {"ref_ht": ref_ht, "del_ht": del_ht, "name": parts[-1]}
        j += 1
        if lines[j].lstrip().startswith("!"):
            j += 1
        for _k in range(n_icons):
            p = lines[j].split()
            icons.append((lev_nr, int(p[0]), int(p[1]), int(p[2]), int(p[3])))
            j += 1

    # ---- zones (rooms)
    zi, nz = _find_section(lines, "zones")
    zones = {}
    j = zi + 1
    while len(zones) < nz:
        if lines[j].lstrip().startswith("!"):
            j += 1
            continue
        p = lines[j].split()
        zones[int(p[0])] = {"flags": int(p[1]), "level": int(p[5]), "vol": float(p[7]), "name": p[10]}
        j += 1

    # ---- flow paths
    pi, npaths = _find_section(lines, "flow paths")
    paths = {}
    j = pi + 1
    while len(paths) < npaths:
        if lines[j].lstrip().startswith("!"):
            j += 1
            continue
        p = lines[j].split()
        paths[int(p[0])] = {
            "line": j, "flags": int(p[1]), "from": int(p[2]), "to": int(p[3]),
            "elem": int(p[4]), "wpp": int(p[6]), "level": int(p[10]),
            "relHt": float(p[13]), "mult": float(p[14]), "wPmod": float(p[16]),
            "wazm": float(p[17]),
        }
        j += 1

    # ---- wind pressure profiles: profile nr -> list of (angle_deg, Cp)
    wi, nw = _find_section(lines, "wind pressure profiles")
    profiles = {}
    j = wi + 1
    for _ in range(nw):
        p = lines[j].split()
        nr, npts = int(p[0]), int(p[1])
        j += 2  # header + description line
        pts = []
        for _k in range(npts):
            a, c = lines[j].split()[:2]
            pts.append((float(a), float(c)))
            j += 1
        profiles[nr] = pts

    # ---- locate outside openings (paths that connect to ambient: from == -1)
    # icon types 23/25/27 are flow-path icons; their number is the path number
    path_icon = {}
    for lev, typ, col, row, num in icons:
        if typ in (23, 25, 27) and num in paths and paths[num]["level"] == lev:
            path_icon[num] = (col, row)

    envelope = []
    for nr, p in sorted(paths.items()):
        if p["from"] != -1:
            continue
        col, row = path_icon.get(nr, (None, None))
        if col is None:
            continue
        lev = levels[p["level"]]
        envelope.append({
            "path": nr,
            "zone": p["to"],
            "x": col * scale,            # metres east
            "y": -row * scale,           # metres north (sketch rows grow downward = south)
            "z": lev["ref_ht"] + p["relHt"],
            "wazm": p["wazm"],           # direction the wall faces, degrees from north
            "wPmod": p["wPmod"],
            "wpp": p["wpp"],
            "mult": p["mult"],
            "elem": p["elem"],
        })

    return {"path": path, "lines": lines, "scale": scale, "levels": levels, "zones": zones,
            "paths": paths, "envelope": envelope, "profiles": profiles,
            "leak_correction": dict(corr or {})}


def zone_kind(zone):
    """'room' (lived-in, heated/cooled with the house), 'attic', 'crawl', 'garage' or 'duct'."""
    if zone["flags"] & 8:
        return "duct"                      # simple-AHS supply/return node (fans are off)
    n = zone["name"].lower()
    for k in ("attic", "crawl", "garage"):
        if k in n:
            return k
    return "room"


def zone_temperatures_k(house, indoor_k, outdoor_k):
    """
    Temperature of every zone during a power outage (kelvin):
      rooms and duct nodes  -> indoor temperature (an input of the run)
      attic, crawlspace     -> outdoor temperature (vented spaces outside the insulation)
      attached garage       -> half way between indoor and outdoor (unheated, but shares
                               walls with the house)
    """
    out = {}
    for z, v in house["zones"].items():
        kind = zone_kind(v)
        if kind in ("attic", "crawl"):
            out[z] = outdoor_k
        elif kind == "garage":
            out[z] = 0.5 * (indoor_k + outdoor_k)
        else:
            out[z] = indoor_k
    return out


def ach50(house, leak_factor=1.0):
    """
    Blower-door style leakage of the lived-in rooms (air changes per hour at 50 Pa), from
    the flow coefficients of every leak path that leaves the rooms. Returns (direct, total):
    direct = straight to outdoors; total = also through the ceiling (attic), floor
    (crawlspace) and garage walls, as a blower-door test would measure.
    leak_factor multiplies the outdoor paths, as in write_run_file.
    """
    lines = house["lines"]
    ei, _ = _find_section(lines, "flow elements")
    end = _section_end(lines, ei)
    el = {}
    j = ei + 1
    while j < end:
        p = lines[j].split()
        if len(p) == 4 and p[0].isdigit():
            el[int(p[0])] = (p[2], lines[j + 2].split())
            j += 3
        else:
            j += 1
    rooms = {z for z, v in house["zones"].items() if zone_kind(v) == "room"}
    vol = sum(house["zones"][z]["vol"] for z in rooms)
    direct = total = 0.0
    for p in house["paths"].values():
        if p["elem"] not in el:
            continue
        typ, d = el[p["elem"]]
        if not typ.startswith("plr_leak"):
            continue
        a, b = p["from"], p["to"]
        if (a in rooms) == (b in rooms):
            continue                       # room-to-room (or not touching a room)
        other = b if a in rooms else a
        mult = p["mult"] * (leak_factor if other == -1 else 1.0)
        q = float(d[1]) * mult * 50.0 ** float(d[2])     # kg/s at 50 Pa
        total += q
        if other == -1:
            direct += q
    to_ach = 3600.0 / 1.2041 / vol
    return direct * to_ach, total * to_ach


def footprint(house):
    """Bounding box of the house's outside openings on the ground floor and up (metres)."""
    xs = [e["x"] for e in house["envelope"]]
    ys = [e["y"] for e in house["envelope"]]
    return min(xs), max(xs), min(ys), max(ys)


def cp_at(profile, rel_angle_deg):
    """Wind pressure coefficient for a wall, given wind angle relative to the wall's facing."""
    a = rel_angle_deg % 360.0
    pts = profile
    for (a0, c0), (a1, c1) in zip(pts, pts[1:]):
        if a0 <= a <= a1:
            return c0 + (c1 - c0) * (a - a0) / (a1 - a0) if a1 > a0 else c0
    return pts[-1][1]


# ---------------------------------------------------------------- open windows
# An open window is added as a NEW flow path with its own flow element, placed at the
# same spot on the wall as an existing envelope leak of the chosen room, with its centre
# WINDOW_CENTRE_M above that floor. The opening is WINDOW_WIDTH_M wide and area/width
# tall (0.31 m2 -> 0.31 m tall: TN 1637's "12 in opening").
# Element (WINDOW_ELEMENT):
#   "door" (default) - CONTAM's two-way opening (dor_door, the element the NIST files use
#                      for open interior doors), Cd 0.6. With no indoor/outdoor
#                      temperature difference it acts like a plain orifice; with one, air
#                      can go in low and out high at the same time (real for a tall
#                      window opening).
#   "orifice"        - CONTAM's one-way orifice (plr_orfc): air goes either in or out.
# ContamX accepts both (checked). Neither reproduces TN 1637's warm-day (+10 C) case,
# where NIST's window turned into an outflow; "door" was closer on the cold-day case.
WINDOW_WIDTH_M = 1.0
WINDOW_CENTRE_M = 1.2
WINDOW_CD = 0.6
WINDOW_ELEMENT = "door"
_LAM_K = 0.066687   # CONTAM laminar coeff. = _LAM_K * Cd^2 * A * D_hydraulic (checked
                    # against the two orifice/door elements in the NIST files)


def window_candidates(house, zone_nr):
    """Envelope leak locations of one room (one per wall), usable as window spots."""
    best = {}
    for e in house["envelope"]:
        if e["zone"] != zone_nr or house["paths"][e["path"]]["elem"] != _leak_elem_nr(house):
            continue
        key = round(e["wazm"]) % 360
        rel = house["paths"][e["path"]]["relHt"]
        # prefer the mid-height leak of each wall (closest to window height)
        if key not in best or abs(rel - WINDOW_CENTRE_M) < abs(best[key][1] - WINDOW_CENTRE_M):
            best[key] = (e, rel)
    return [v[0] for v in best.values()]


def _leak_elem_nr(house):
    """Element number of the exterior-wall leak element ('extwall')."""
    if "_extwall" not in house:
        lines = house["lines"]
        ei, ne = _find_section(lines, "flow elements")
        house["_extwall"] = None
        for j in range(ei + 1, _section_end(lines, ei)):
            p = lines[j].split()
            if len(p) == 4 and p[3].replace("_", "") == "extwall":
                house["_extwall"] = int(p[0])
    return house["_extwall"]


def window_openings(house, windows):
    """
    windows: list of {"path": envelope path nr whose spot is used, "area": m2,
                      optional "width": m (default WINDOW_WIDTH_M),
                      optional "centre_m": centre height above that floor (default WINDOW_CENTRE_M)}
             (an open DOOR is just a wide, tall opening: e.g. width 0.9, area 1.8, centre 1.0)
    returns envelope-style dicts for the new openings (path numbers assigned in order
    after the house's existing paths), for the plume model and the run file.
    """
    out = []
    base = max(house["paths"])
    by_path = {e["path"]: e for e in house["envelope"]}
    for k, w in enumerate(windows or []):
        src = by_path[w["path"]]
        lev = house["levels"][house["paths"][w["path"]]["level"]]
        e = dict(src)
        centre = float(w.get("centre_m", WINDOW_CENTRE_M))
        e.update({"path": base + 1 + k, "src_path": w["path"], "area": float(w["area"]),
                  "width": float(w.get("width", WINDOW_WIDTH_M)), "centre_m": centre,
                  "z": lev["ref_ht"] + centre, "is_window": True, "mult": 1.0})
        out.append(e)
    return out


def _add_windows(lines, house, wins):
    """Append one dor_door element per window and one flow path per window."""
    if not wins:
        return lines
    # elements
    ei, ne = _find_section(lines, "flow elements")
    ee = _section_end(lines, ei)
    new_el = []
    for k, w in enumerate(wins):
        a = w["area"]
        wd = w.get("width", WINDOW_WIDTH_M)
        ht = a / wd
        dh = 4 * a / (2 * (wd + ht))
        lam = _LAM_K * WINDOW_CD ** 2 * a * dh
        turb = WINDOW_CD * a * math.sqrt(2.0)
        w["elem_nr"] = ne + 1 + k
        desc = "Open window %.3f m2 (%.2f m wide x %.3f m tall)" % (a, wd, ht)
        if WINDOW_ELEMENT == "door":
            new_el += ["%d 27 dor_door open_window_%d" % (w["elem_nr"], k + 1), desc,
                       " %.6g %.6g 0.5 0.01 %.4f %.4f %.2f 1 1 1" % (lam, turb, ht, wd, WINDOW_CD)]
        else:
            new_el += ["%d 25 plr_orfc open_window_%d" % (w["elem_nr"], k + 1), desc,
                       " %.6g %.6g 0.5 %.6g %.6g %.2f 30 1 1" % (lam, turb, a, dh, WINDOW_CD)]
    lines[ee:ee] = new_el
    lines[ei] = "%d ! flow elements:" % (ne + len(wins))
    # paths
    pi, npth = _find_section(lines, "flow paths")
    pe = _section_end(lines, pi)
    new_p = []
    for w in wins:
        src = house["paths"][w["src_path"]]
        parts = house["lines"][src["line"]].split()
        parts[0] = str(w["path"])
        parts[1] = str((int(parts[1]) & ~1) | 2 | 4)
        parts[4] = str(w["elem_nr"])
        parts[13] = "%.3f" % w.get("centre_m", WINDOW_CENTRE_M)
        parts[14] = "1"
        new_p.append(" ".join(parts))
    lines[pe:pe] = new_p
    lines[pi] = "%d ! flow paths:" % (npth + len(wins))
    return lines


def write_run_file(house, out_path, hours=8, step_min=5, zone_temp_k=293.15, leak_factor=1.0,
                   windows=None, outdoor_temp_k=None, n_species=1):
    """Write a copy of the house set up for a CO run (see module docstring).
    zone_temp_k:    indoor temperature of the lived-in rooms (K)
    outdoor_temp_k: outdoor temperature (K). If given, attic/crawlspace are set to it and an
                    attached garage half way between (zone_temperatures_k); if None, every
                    zone gets zone_temp_k (the round-1 behaviour).
    windows:        output of window_openings() (optional open windows).
    n_species:      how many CO "tracers" to track. Species 1 is CO from the central plume,
                    species 2 (if asked) is CO from the cautious plume. CO does not react and
                    does not change the airflow, so two tracers in ONE run give exactly the
                    same result as two separate runs (checked in check_sweep.py --species)."""
    lines = list(house["lines"])

    # 1) simulation settings: transient contaminant, run length, time step
    for i, ln in enumerate(lines):
        if ln.startswith("!sim_mf"):
            parts = lines[i + 1].split()
            parts[0] = "2"           # 2 = transient contaminant simulation
            lines[i + 1] = "    " + "  ".join(parts[:1]) + "             " + "  ".join(parts[1:])
        if ln.startswith("!date_st"):
            p = lines[i + 1].split()
            # date_st time_st date_0 time_0 date_1 time_1 t_step t_list t_scrn
            p[1] = "00:00:00"; p[3] = "00:00:00"
            p[5] = "%02d:00:00" % hours
            p[6] = "00:%02d:00" % step_min
            lines[i + 1] = "  " + "  ".join(p)

    # 2) flow paths: outside openings take wind pressure + CO from our script (flags 2|4),
    #    and HVAC / exhaust-fan paths get zero flow (power outage).
    for nr, p in house["paths"].items():
        parts = lines[p["line"]].split()
        f = int(parts[1])
        if p["from"] == -1:
            f = (f & ~1) | 2 | 4
            parts[14] = "%g" % (p["mult"] * leak_factor)   # leakier / tighter house
        parts[1] = str(f)
        if f & 8:                    # simple-AHS supply/return path: design flow -> 0
            parts[18] = "0"
        lines[p["line"]] = " ".join(parts)

    # 3) contaminants: n_species copies of CO (same properties, different names).
    #    Rebuild the contaminants + species block.
    ci, _ = _find_section(lines, "contaminants")
    ce = _section_end(lines, ci)
    names = ["CO", "CO_cautious", "CO_3", "CO_4"][:n_species]
    co_block = ["%d ! contaminants:" % n_species,
                "   " + " ".join(str(i + 1) for i in range(n_species)),
                "%d ! species:" % n_species,
                "! # s t   molwt    mdiam       edens       decay         Dm         CCdef        Cp          Kuv     u[5]      name"]
    for i, nm in enumerate(names):
        co_block += ["  %d 1 0  28.0100  0.0000e+00  0.0000e+00  0.0000e+00  2.0000e-05  0.0000e+00  "
                     "1.0000e+03  0.0000e+00 0 0 0 0 0 %s" % (i + 1, nm),
                     "Carbon monoxide from a portable generator (tracer %d)" % (i + 1)]
    co_block.append("-999")
    lines[ci:ce + 1] = co_block

    # 4) initial zone concentrations: all zero
    zi, _ = _find_section(lines, "initial zone concentrations")
    ze = _section_end(lines, zi)
    nz = len(house["zones"])
    # the count on the header line is (number of zones) x (number of tracers)
    blk = ["%d ! initial zone concentrations:" % (nz * n_species), "! Z#  " + "  ".join(names)]
    blk += ["  %3d" % z + "  0.000e+00" * n_species for z in sorted(house["zones"])]
    blk += ["-999"]
    lines[zi:ze + 1] = blk

    # 5) zone temperatures: rooms at the indoor temperature; attic, crawlspace and garage
    #    follow the outdoor temperature (see zone_temperatures_k)
    temps = (zone_temperatures_k(house, zone_temp_k, outdoor_temp_k) if outdoor_temp_k is not None
             else {z: zone_temp_k for z in house["zones"]})
    zi, nz = _find_section(lines, "zones")
    j = zi + 1
    done = 0
    while done < nz:
        if lines[j].lstrip().startswith("!"):
            j += 1
            continue
        parts = lines[j].split()
        parts[8] = "%.2f" % temps[int(parts[0])]
        lines[j] = " ".join(parts)
        j += 1
        done += 1

    # 6) optional open windows (new elements + paths appended at the end of their lists)
    lines = _add_windows(lines, house, [dict(w) for w in (windows or [])])

    with open(out_path, "w", encoding="latin-1") as f:
        f.write("\n".join(lines) + "\n")
    return out_path


# ---------------------------------------------------------------- room geometry from the sketch
# CONTAM's sketchpad is a grid of cells (1 cell = 1 ft in the NIST files). The .prj stores
# only the wall JUNCTIONS (corners, T's, crosses); the straight wall pieces between them
# are implied. Icon numbers below were worked out from the files: with this table every
# junction's arms meet a junction pointing back (0 mismatches over all 6 houses).
#   14 = corner with arms East+South (top-left corner)   15 = South+West (top-right)
#   16 = North+West (bottom-right)                       17 = North+East (bottom-left)
#   18 = T with arms N,E,S   19 = T E,S,W   20 = T N,S,W   21 = T N,E,W   22 = cross
#   5  = zone (room) icon, its number is the zone number; 6 = a zone icon drawn on
#        another level (skipped).
WALL_ARMS = {14: "ES", 15: "SW", 16: "NW", 17: "NE",
             18: "NES", 19: "ESW", 20: "NSW", 21: "NEW", 22: "NESW"}
_STEP = {"N": (0, -1), "S": (0, 1), "E": (1, 0), "W": (-1, 0)}   # (d col, d row)
_AZM = {"N": 0.0, "E": 90.0, "S": 180.0, "W": 270.0}             # outward wall facing


def _icons(house):
    """All sketch icons: list of (level, type, col, row, number)."""
    lines = house["lines"]
    li, nlev = _find_section(lines, "levels plus icon data")
    out, j = [], li + 1
    for _ in range(nlev):
        while lines[j].lstrip().startswith("!"):
            j += 1
        p = lines[j].split()
        lev, ni = int(p[0]), int(p[3])
        j += 1
        if lines[j].lstrip().startswith("!"):
            j += 1
        for _k in range(ni):
            q = lines[j].split()
            out.append((lev, int(q[0]), int(q[1]), int(q[2]), int(q[3])))
            j += 1
    return out


def room_geometry(house, zone_filter=None, keep_cells=False):
    """
    Rebuild each room's floor-plan rectangle and its EXTERIOR wall pieces from the sketch.

    Method (per level):
      1. draw every wall: walk from each junction along each of its arms to the next junction
      2. flood-fill the empty cells starting at each room's zone icon -> the room's cells
      3. flood-fill from the edge of the grid -> the cells that are outdoors
      4. a wall cell is EXTERIOR for a room if the room is on one side and outdoors on the other
    Returns {zone_nr: {...}} with, in metres (x east, y north, same frame as the envelope):
      rect      (x0, x1, y0, y1) bounding box of the room, measured to wall centre lines
                (this is what the app's axis-aligned Room rectangle is)
      floor_z   floor height above ground (level reference height), ceiling_h (level height)
      ext_walls list of {x0, y0, x1, y1, azm, len}: straight exterior wall pieces with the
                compass direction they face (0 = N, 90 = E, ...)
      n_cells   floor area in cells (for checking against CONTAM's zone volume)
    zone_filter: optional function(zone_nr) -> bool, e.g. occupied rooms only.
    keep_cells:  also return each room's sketch cells ("cells") and its level's wall cells
                 ("wall_cells"); room_adjacency() uses them (v4).
    """
    s = house["scale"]
    nrows, ncols = (int(v) for v in house["lines"][3].split()[:2])
    icons = _icons(house)
    out = {}
    for lev in sorted(house["levels"]):
        junc = {(c, r): WALL_ARMS[t] for l, t, c, r, n in icons if l == lev and t in WALL_ARMS}
        if not junc:
            continue
        wall = set(junc)
        for (c, r), arms in junc.items():
            for a in arms:
                dc, dr = _STEP[a]
                x, y = c + dc, r + dr
                while 0 <= x <= ncols + 1 and 0 <= y <= nrows + 1 and (x, y) not in junc:
                    wall.add((x, y))
                    x, y = x + dc, y + dr

        def fill(seeds):
            seen, stack = set(), [p for p in seeds if p not in wall]
            while stack:
                p = stack.pop()
                if p in seen:
                    continue
                seen.add(p)
                for dc, dr in _STEP.values():
                    q = (p[0] + dc, p[1] + dr)
                    if q not in seen and q not in wall and -1 <= q[0] <= ncols + 1 and -1 <= q[1] <= nrows + 1:
                        stack.append(q)
            return seen

        border = [(c, -1) for c in range(-1, ncols + 2)] + [(-1, r) for r in range(-1, nrows + 2)]
        outside = fill(border)
        for l, t, c, r, z in icons:
            if l != lev or t != 5 or z not in house["zones"]:
                continue
            if house["zones"][z]["level"] != lev or (zone_filter and not zone_filter(z)):
                continue
            cells = fill([(c, r)])
            if not cells or cells & outside:
                continue   # zone icon not inside a closed set of walls
            cmin = min(p[0] for p in cells); cmax = max(p[0] for p in cells)
            rmin = min(p[1] for p in cells); rmax = max(p[1] for p in cells)
            # rectangle to the wall centre lines (one cell beyond the room's own cells)
            x0, x1 = (cmin - 1) * s, (cmax + 1) * s
            y0, y1 = -(rmax + 1) * s, -(rmin - 1) * s
            # exterior wall cells, grouped by facing direction and wall line
            runs = {}
            for (pc, pr) in cells:
                for d, (dc, dr) in _STEP.items():
                    w = (pc + dc, pr + dr)
                    if w in wall and (w[0] + dc, w[1] + dr) in outside:
                        key = (d, w[1] if d in "NS" else w[0])     # wall line
                        runs.setdefault(key, set()).add(w[0] if d in "NS" else w[1])
            ext = []
            for (d, line), pos in sorted(runs.items()):
                pos = sorted(pos)
                # split into contiguous pieces
                pieces, start = [], pos[0]
                for a, b in zip(pos, pos[1:]):
                    if b != a + 1:
                        pieces.append((start, a)); start = b
                pieces.append((start, pos[-1]))
                for a, b in pieces:
                    if d in "NS":
                        ya = -line * s
                        xa = x0 if a <= cmin else (a - 0.5) * s
                        xb = x1 if b >= cmax else (b + 0.5) * s
                        ext.append({"x0": xa, "y0": ya, "x1": xb, "y1": ya, "azm": _AZM[d], "len": xb - xa})
                    else:
                        xa = line * s
                        yb = y1 if a <= rmin else -(a - 0.5) * s
                        ya = y0 if b >= rmax else -(b + 0.5) * s
                        ext.append({"x0": xa, "y0": ya, "x1": xa, "y1": yb, "azm": _AZM[d], "len": yb - ya})
            out[z] = {"zone": z, "name": house["zones"][z]["name"], "level": lev,
                      "rect": (x0, x1, y0, y1), "floor_z": house["levels"][lev]["ref_ht"],
                      "ceiling_h": house["levels"][lev]["del_ht"], "ext_walls": ext,
                      "n_cells": len(cells)}
            if keep_cells:
                out[z]["cells"] = frozenset(cells)
                out[z]["wall_cells"] = wall
    return out


def room_adjacency(house, zone_filter=None, min_shared_m=0.5):
    """
    Which rooms share a wall (v4, for the room-merge augmentation in features.py).
    Two rooms on the SAME level are neighbours if a straight wall separates them: a room cell,
    then one wall cell, then a cell of the other room, in a straight line (N, E, S or W).
    The number of such wall cells times the grid size is the length of their shared wall.
    Returns {(zone_a, zone_b): shared wall length in m} with zone_a < zone_b, for pairs sharing
    at least min_shared_m. Rooms that only touch at a corner are not neighbours. Rooms on
    different floors are never neighbours here (the app scans each floor as its own rooms).
    """
    s = house["scale"]
    geom = room_geometry(house, zone_filter, keep_cells=True)
    owner = {}
    for z, g in geom.items():
        for c in g["cells"]:
            owner[(g["level"], c)] = z
    shared = {}
    for z, g in geom.items():
        lev, wall = g["level"], g["wall_cells"]
        for (pc, pr) in g["cells"]:
            for dc, dr in _STEP.values():
                w = (pc + dc, pr + dr)
                if w not in wall:
                    continue
                other = owner.get((lev, (w[0] + dc, w[1] + dr)))
                if other is None or other == z:
                    continue
                key = (min(z, other), max(z, other))
                shared.setdefault(key, set()).add(w)
    return {k: len(v) * s for k, v in sorted(shared.items()) if len(v) * s >= min_shared_m}


# ---------------------------------------------------------------- house variants (augmentation)
# With only 6 NIST houses, we make "variants" of each one. IMPORTANT for honest testing:
# a variant is still the same house (same rooms, same connections), so validation must hold
# out every variant of a house together (column base_house in the sweep).
#
#   mirror  - flip east <-> west.  rot90 - turn the house 0/90/180/270 degrees clockwise.
#             These two are exact SYMMETRIES: the wind and generator direction are already
#             drawn at random from all 360 degrees, and the NIST wind-pressure curves are
#             symmetric, so they add no new physics. They are used to test that the pipeline
#             and the features really are direction-independent.
#   sx, sy  - stretch the plan east-west / north-south (e.g. 0.8-1.25). Changes room sizes,
#             wall lengths and the distances from the generator: genuinely new geometry.
#             Zone volumes scale by sx*sy; each wall's leakage scales with its length.
#   ceil_f  - ceiling-height factor: room volumes and wall leakage x ceil_f.
#   wall_sigma, seed - every exterior wall of every room gets its own random leakage
#             multiplier exp(N(0, wall_sigma)), clipped to 0.5-2. Real houses do not leak
#             evenly and the app cannot know where the cracks are, so the model must learn
#             to live with that.
#   scale_buffers (v4) - ALSO scale the leaks between a lived-in room and the attic, the
#             crawlspace or the garage, like the outside walls. Up to v3 only the outside
#             paths were scaled, so a house shrunk to 0.8 x 0.8 kept its full-size ceiling
#             leakage (1.56x too much for its ceiling area). v4 shrinks houses down to
#             0.55 x 0.55 (0.30 of the plan area), where that would be 3.3x too much.
#             Ceiling (room -> attic) and floor (room -> crawlspace) leaks: x sx*sy (area).
#             Walls to the garage or the garage attic: x sqrt(sx*sy)*ceil_f (their direction
#             is not stored, so the mean stretch is used for their length).
#             Room-to-room walls and doors are not scaled (doors do not shrink with the house).
#   scale_heights (v4) - ceil_f also makes every storey with lived-in rooms TALLER in CONTAM
#             (scaled_levels): level heights, the floors above it, and the heights of the wall
#             leaks on it. Up to v3 ceil_f only changed volumes and wall leakage, so an upstairs
#             floor was always 2.44 m above the ground, while the app puts it at 2.7 m.

def _element_names(house):
    """flow element number -> name (e.g. 'ext_wall', 'attic_vent')."""
    lines = house["lines"]
    ei, _ = _find_section(lines, "flow elements")
    names = {}
    for j in range(ei + 1, _section_end(lines, ei)):
        p = lines[j].split()
        if len(p) == 4 and p[0].isdigit():
            names[int(p[0])] = p[3]
    return names


def transform_xy(x, y, v):
    """Move a plan point (metres, x east, y north) into variant v's frame:
    stretch, then mirror east-west, then rotate clockwise by 90 degrees rot90 times."""
    x, y = x * v.get("sx", 1.0), y * v.get("sy", 1.0)
    if v.get("mirror"):
        x = -x
    for _ in range(int(v.get("rot90", 0)) % 4):
        x, y = y, -x                  # 90 deg clockwise (north -> east)
    return x, y


def transform_azm(a, v):
    """Compass direction a wall faces, in variant v's frame."""
    if v.get("mirror"):
        a = -a
    return (a + 90.0 * int(v.get("rot90", 0))) % 360.0


def scaled_levels(house, cf):
    """
    Level heights when every storey that has lived-in rooms is cf times taller (v4, scale_heights).
    The ground floor (the level at 0 m) stays at 0; levels above move up, a basement goes down.
    Attic, roof and crawlspace levels keep their own height but move with the storeys below them.
    Gaps between levels in the file (if any) are kept. Returns {level: {ref_ht, del_ht, name}}.
    """
    room_levels = {z["level"] for z in house["zones"].values() if zone_kind(z) == "room"}
    levs = sorted(house["levels"], key=lambda k: house["levels"][k]["ref_ht"])
    old = house["levels"]
    new = {k: dict(old[k]) for k in levs}
    for k in levs:
        if k in room_levels:
            new[k]["del_ht"] = old[k]["del_ht"] * cf
    i0 = min(range(len(levs)), key=lambda i: abs(old[levs[i]]["ref_ht"]))   # the ground level
    for i in range(i0 + 1, len(levs)):                                       # going up
        a, b = levs[i - 1], levs[i]
        gap = old[b]["ref_ht"] - (old[a]["ref_ht"] + old[a]["del_ht"])
        new[b]["ref_ht"] = new[a]["ref_ht"] + new[a]["del_ht"] + gap
    for i in range(i0 - 1, -1, -1):                                          # going down
        a, b = levs[i], levs[i + 1]
        gap = old[b]["ref_ht"] - (old[a]["ref_ht"] + old[a]["del_ht"])
        new[a]["ref_ht"] = new[b]["ref_ht"] - gap - new[a]["del_ht"]
    return new


def make_variant(house, v):
    """
    Return a NEW house dict (the original is not changed) for variant v, a dict with keys
    mirror (bool), rot90 (0-3), sx, sy, ceil_f, wall_sigma, seed. Missing keys = no change.
    Only things the run uses are changed: envelope positions/facings/leakage, path
    multipliers, and zone volumes (in the dict AND in the file lines written for ContamX).
    """
    import copy
    import random as _random
    sx, sy, cf = v.get("sx", 1.0), v.get("sy", 1.0), v.get("ceil_f", 1.0)
    h = dict(house)
    h["lines"] = list(house["lines"])
    h["paths"] = copy.deepcopy(house["paths"])
    h["zones"] = copy.deepcopy(house["zones"])
    h["variant"] = dict(v)
    names = _element_names(house)
    rng = _random.Random(v.get("seed", 0))
    sig = v.get("wall_sigma", 0.0)

    # leakage multiplier for each path that crosses the outside wall
    wall_rand = {}
    for nr, p in sorted(h["paths"].items()):
        if p["from"] != -1:
            continue
        el = names.get(p["elem"], "")
        if el.endswith("wall"):                       # wall leaks: scale with wall size
            length = sx if round(p["wazm"]) % 180 == 0 else sy   # N/S walls run east-west
            key = (p["to"], round(p["wazm"]) % 360)
            if key not in wall_rand:
                wall_rand[key] = min(2.0, max(0.5, math.exp(rng.gauss(0.0, sig)))) if sig > 0 else 1.0
            p["mult"] *= length * cf * wall_rand[key]
        elif "vent" in el:                            # attic / crawlspace vents: scale with area
            p["mult"] *= sx * sy
        p["wazm"] = transform_azm(p["wazm"], v)

    # v4: leaks between a lived-in room and a buffer zone (attic, crawlspace, garage)
    if v.get("scale_buffers"):
        for nr, p in sorted(h["paths"].items()):
            if p["from"] == -1 or p["to"] == -1:
                continue
            za, zb = h["zones"].get(p["from"]), h["zones"].get(p["to"])
            if za is None or zb is None:
                continue
            ka, kb = zone_kind(za), zone_kind(zb)
            if "duct" in (ka, kb) or (ka == "room") == (kb == "room"):
                continue                              # HVAC node, or room-room / buffer-buffer
            if not names.get(p["elem"], "").replace("_", "").endswith("wall"):
                continue                              # only leak elements ("ext_wall", "garage_wall")
            buf = zb if ka == "room" else za
            if "garage" in buf["name"].lower():        # wall to the garage / garage attic
                p["mult"] *= math.sqrt(sx * sy) * cf
            else:                                     # ceiling to the attic, floor to the crawlspace
                p["mult"] *= sx * sy
            parts = h["lines"][p["line"]].split()
            parts[14] = "%g" % p["mult"]              # write it into the run file too
            h["lines"][p["line"]] = " ".join(parts)

    # v4: taller (or lower) storeys: level heights and the heights of the leaks on them
    if v.get("scale_heights") and cf != 1.0:
        h["levels"] = scaled_levels(house, cf)
        li, nlev = _find_section(h["lines"], "levels plus icon data")
        j = li + 1
        for _ in range(nlev):                               # rewrite the level lines (as read_house reads them)
            while h["lines"][j].lstrip().startswith("!"):
                j += 1
            parts = h["lines"][j].split()
            lev = h["levels"][int(parts[0])]
            parts[1], parts[2] = "%.4f" % lev["ref_ht"], "%.4f" % lev["del_ht"]
            h["lines"][j] = "  " + " ".join(parts)
            j += 1
            if h["lines"][j].lstrip().startswith("!"):
                j += 1
            j += int(parts[3])                              # skip this level's icons
        room_levels = {z["level"] for z in h["zones"].values() if zone_kind(z) == "room"}
        for nr, p in h["paths"].items():
            # a wall leak spreads over the taller wall; a door keeps its height above the floor
            if p["level"] in room_levels and "door" not in names.get(p["elem"], "") and p["relHt"] > 0:
                p["relHt"] *= cf
                parts = h["lines"][p["line"]].split()
                parts[13] = "%.4f" % p["relHt"]
                h["lines"][p["line"]] = " ".join(parts)

    env = []
    for e in house["envelope"]:
        e2 = dict(e)
        e2["x"], e2["y"] = transform_xy(e["x"], e["y"], v)
        e2["wazm"] = h["paths"][e["path"]]["wazm"]
        e2["mult"] = h["paths"][e["path"]]["mult"]
        pth = h["paths"][e["path"]]
        e2["z"] = h["levels"][pth["level"]]["ref_ht"] + pth["relHt"]
        env.append(e2)
    h["envelope"] = env

    # zone volumes: plan area x sx*sy, occupied rooms also x ceiling factor
    zi, nz = _find_section(h["lines"], "zones")
    j, done = zi + 1, 0
    while done < nz:
        if h["lines"][j].lstrip().startswith("!"):
            j += 1
            continue
        parts = h["lines"][j].split()
        z = int(parts[0])
        zone = h["zones"][z]
        if not zone["flags"] & 8:                     # not an HVAC duct node
            room = not any(k in zone["name"].lower() for k in ("attic", "garage", "crawl"))
            zone["vol"] *= sx * sy * (cf if room else 1.0)
            parts[7] = "%.4f" % zone["vol"]
            h["lines"][j] = " ".join(parts)
        j += 1
        done += 1
    h["wall_leak_mult"] = {"%d_%d" % k: round(f, 4) for k, f in wall_rand.items()}
    return h


def variant_room_geometry(base_geom, v, levels=None):
    """room_geometry() output moved into variant v's frame (rect stays axis-aligned).
    levels: the variant's level heights (scaled_levels) when v has scale_heights (v4): then each
    room's floor_z is its level's new height."""
    out = {}
    for z, r in base_geom.items():
        x0, x1, y0, y1 = r["rect"]
        pa = transform_xy(x0, y0, v); pb = transform_xy(x1, y1, v)
        rect = (min(pa[0], pb[0]), max(pa[0], pb[0]), min(pa[1], pb[1]), max(pa[1], pb[1]))
        walls = []
        for w in r["ext_walls"]:
            a = transform_xy(w["x0"], w["y0"], v); b = transform_xy(w["x1"], w["y1"], v)
            walls.append({"x0": a[0], "y0": a[1], "x1": b[0], "y1": b[1],
                          "azm": transform_azm(w["azm"], v), "len": math.hypot(b[0] - a[0], b[1] - a[1])})
        out[z] = dict(r, rect=rect, ext_walls=walls,
                      ceiling_h=r["ceiling_h"] * v.get("ceil_f", 1.0))
        if v.get("scale_heights") and levels is not None:
            out[z]["floor_z"] = levels[r["level"]]["ref_ht"]
    return out
