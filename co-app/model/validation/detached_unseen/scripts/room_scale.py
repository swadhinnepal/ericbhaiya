"""Read-only scale test. For every lived-in room, compare its floor area from CONTAM's zone volume
(volume / storey height) with the number of sketch cells the room covers (flood fill with an unmodified
copy of pipeline/prj_tools.room_geometry at 1 unit per cell). If a sketch is drawn to scale, every room
of a house implies the same metres per cell. Usage: python -I room_scale.py <pipeline_copy> <out.json> files..."""
import sys, os, re, json, statistics as st
sys.path.insert(0, sys.argv[1]); import prj_tools as pt
NONROOM = re.compile(r"(?i)attic|crawl|ahu|duct|plenum|exh|central")
def house_min(path):
    L = open(path, encoding="latin-1").read().splitlines()
    li, nlev = pt._find_section(L, "levels plus icon data"); j = li + 1; levels = {}
    for _ in range(nlev):
        while L[j].lstrip().startswith("!"): j += 1
        p = L[j].split(); levels[int(p[0])] = {"ref_ht": float(p[1]), "del_ht": float(p[2]), "name": p[-1]}
        ni = int(p[3]); j += 1
        if L[j].lstrip().startswith("!"): j += 1
        j += ni
    zi, nz = pt._find_section(L, "zones"); zones = {}; j = zi + 1
    while len(zones) < nz:
        if L[j].lstrip().startswith("!"): j += 1; continue
        p = L[j].split(); zones[int(p[0])] = {"flags": int(p[1]), "level": int(p[5]), "vol": float(p[7]), "name": p[10]}; j += 1
    return {"lines": L, "scale": 1.0, "levels": levels, "zones": zones}
res = {}
for path in sys.argv[3:]:
    h = house_min(path)
    ok = lambda z: (h["zones"][z]["flags"] & 8) == 0 and not NONROOM.search(h["zones"][z]["name"])
    g = pt.room_geometry(h, zone_filter=ok)
    mpc = []
    for z, r in g.items():
        a = h["zones"][z]["vol"] / h["levels"][r["level"]]["del_ht"]
        # rect is measured to wall centre lines: (cols+1) x (rows+1) cells for the room's own cells
        x0, x1, y0, y1 = r["rect"]; box = (x1 - x0) * (y1 - y0)
        if box > 0 and a > 0: mpc.append((h["zones"][z]["name"], round((a / box) ** 0.5, 4)))
    v = [m for _, m in mpc]
    res[os.path.basename(path)] = dict(version=h["lines"][0].strip(), n_rooms_drawn=len(v),
        m_per_cell_median=round(st.median(v), 3) if v else None,
        m_per_cell_min=min(v) if v else None, m_per_cell_max=max(v) if v else None,
        max_over_min=round(max(v) / min(v), 2) if v else None, rooms=mpc)
json.dump(res, open(sys.argv[2], "w"), indent=1)
for k, d in res.items():
    print(f"{k:20s} {d['version'][:14]:14s} rooms={d['n_rooms_drawn']:2d} m/cell median={d['m_per_cell_median']} "
          f"min={d['m_per_cell_min']} max={d['m_per_cell_max']} max/min={d['max_over_min']}")
