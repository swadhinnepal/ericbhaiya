"""Read-only survey of the 2006 NIST detached-house CONTAM files (NISTIR 7330 / CONTAM Case Study 11)
and the 6 training houses. Data only: parses text, runs nothing. Writes a CSV and a JSON summary.
Usage: python3 -I survey_dh.py <dir_2006_DH> <dir_training_houses> <tn2329_txt> <out_dir>"""
import re, sys, glob, os, json, csv, hashlib, statistics as st
SEC = re.compile(r"^\s*(-?\d+)\s+!\s+([a-zA-Z /]+):")
def sec(L, name):
    for i, l in enumerate(L):
        m = SEC.match(l)
        if m and m.group(2).strip() == name: return i, int(m.group(1))
    raise KeyError(name)
NONROOM = re.compile(r"(?i)attic|crawl|ahu|duct|plenum|garage|bsmt|basement")
def parse(path):
    L = open(path, encoding="latin-1").read().splitlines()
    li, nlev = sec(L, "levels plus icon data"); j = li + 1; lev = {}; icons = {}
    for _ in range(nlev):
        while L[j].lstrip().startswith("!"): j += 1
        p = L[j].split(); nr, ref, dh, ni = int(p[0]), float(p[1]), float(p[2]), int(p[3])
        lev[nr] = (ref, dh, p[-1]); j += 1
        if L[j].lstrip().startswith("!"): j += 1
        ic = []
        for _k in range(ni):
            q = L[j].split(); ic.append((int(q[0]), int(q[1]), int(q[2]))); j += 1
        icons[nr] = ic
    zi, nz = sec(L, "zones"); j = zi + 1; zones = []
    while len(zones) < nz:
        if L[j].lstrip().startswith("!"): j += 1; continue
        p = L[j].split(); zones.append((int(p[1]), int(p[5]), float(p[7]), p[10])); j += 1
    pi, npth = sec(L, "flow paths"); j = pi + 1; n_out = 0; k = 0
    while k < npth:
        if L[j].lstrip().startswith("!"): j += 1; continue
        p = L[j].split(); k += 1; j += 1
        if int(p[2]) == -1: n_out += 1
    scale = float(L[5].split()[0]) if (len(L) > 5 and "scale" in L[4]) else None
    isroom = lambda f, n: (f & 8) == 0 and (f & 16) == 0 and not NONROOM.search(n)
    lived_levels = sorted({l for f, l, v, n in zones if isroom(f, n)})
    rooms = [n for f, l, v, n in zones if isroom(f, n)]
    area = sum(v / lev[l][1] for f, l, v, n in zones if isroom(f, n))
    # sketch signature: wall icons (types 14-22) per level, independent of zone volumes
    sig = hashlib.sha1(json.dumps({str(k): sorted((t, c, r) for t, c, r in v if 14 <= t <= 22)
                                   for k, v in sorted(icons.items())}).encode()).hexdigest()[:10]
    # implied metres per grid cell if each lived-in storey filled its wall bounding box
    mpc = []
    for l in lived_levels:
        w = [(c, r) for t, c, r in icons[l] if 14 <= t <= 22]
        a = sum(v / lev[l][1] for f, ll, v, n in zones if ll == l and isroom(f, n))
        levsig = hashlib.sha1(json.dumps(sorted((t, c, r) for t, c, r in icons[l] if 14 <= t <= 22)).encode()).hexdigest()[:10]
        LEVELS.append((os.path.basename(path), lev[l][2], levsig, round(a, 1)))
        if w:
            bb = (max(c for c, r in w) - min(c for c, r in w)) * (max(r for c, r in w) - min(r for c, r in w))
            if bb > 0: mpc.append((a / bb) ** 0.5)
    has_garage = any(re.search(r"(?i)garage", n) for f, l, v, n in zones)
    has_bsmt = any(re.search(r"(?i)bsmt|basement", n) or re.search(r"(?i)basement", lev[l][2]) for f, l, v, n in zones)
    has_crawl = any(re.search(r"(?i)crawl", n) for f, l, v, n in zones)
    return dict(file=os.path.basename(path), version=L[0].strip(), scale_m_per_cell=scale,
                storeys=len(lived_levels), rooms=len(rooms), floor_area_m2=round(area, 1),
                garage=has_garage, basement=has_bsmt, crawlspace=has_crawl, outdoor_paths=n_out,
                sketch=sig, m_per_cell_if_full=round(min(mpc), 3) if mpc else None,
                sha256=hashlib.sha256(open(path, "rb").read()).hexdigest())
LEVELS = []
d06, dtrain, tn, out = sys.argv[1:5]
plan = {}
for line in open(tn, encoding="utf-8", errors="replace"):
    m = re.match(r"^\s*(DH-\d+)\s+(?:\S+\s+){7}\S+\s+(DH-[A-G]\(\d+\))", line)
    if m: plan[m.group(1)] = m.group(2)
rows = []
for p in sorted(glob.glob(os.path.join(d06, "DH-*.prj")), key=lambda s: int(re.findall(r"\d+", os.path.basename(s))[0])):
    r = parse(p); r["set"] = "2006 (NISTIR 7330)"; r["plan"] = plan.get(r["file"][:-4], "?"); rows.append(r)
for p in sorted(glob.glob(os.path.join(dtrain, "*.prj"))):
    r = parse(p); r["set"] = "2024 training"; r["plan"] = r["file"].split("_23")[0]; rows.append(r)
os.makedirs(out, exist_ok=True)
cols = ["set", "file", "plan", "version", "scale_m_per_cell", "storeys", "rooms", "floor_area_m2", "garage",
        "basement", "crawlspace", "outdoor_paths", "sketch", "m_per_cell_if_full", "sha256"]
with open(os.path.join(out, "house_survey.csv"), "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=cols); w.writeheader(); [w.writerow({c: r[c] for c in cols}) for r in rows]
old = [r for r in rows if r["set"].startswith("2006")]
groups = {}
for r in old: groups.setdefault(r["sketch"], []).append(r)
reuse = []
for s, g in groups.items():
    if len(g) > 1:
        a = [r["floor_area_m2"] for r in g]
        reuse.append(dict(sketch=s, files=[r["file"] for r in g], plans=sorted({r["plan"] for r in g}),
                          floor_area_min=min(a), floor_area_max=max(a), ratio=round(max(a) / min(a), 2)))
reuse.sort(key=lambda d: -d["ratio"])
old_files = {r["file"] for r in old}
lg = {}
for fn, ln, sg, a in LEVELS:
    if fn in old_files: lg.setdefault(sg, []).append((fn, ln, a))
level_reuse = []
for sg, g in lg.items():
    a = [x[2] for x in g]
    if len(g) > 1 and min(a) > 0:
        level_reuse.append(dict(storey_sketch=sg, members=[f"{x[0]}:{x[1]}:{x[2]}" for x in g],
                                area_min=min(a), area_max=max(a), ratio=round(max(a) / min(a), 2)))
level_reuse.sort(key=lambda d: -d["ratio"])
mp = [r["m_per_cell_if_full"] for r in old if r["m_per_cell_if_full"]]
fam = {}
for r in old: fam.setdefault(r["plan"][:4], []).append(r)
summary = dict(
    n_2006_DH=len(old), versions=sorted({r["version"] for r in old}),
    n_with_scale_line=sum(r["scale_m_per_cell"] is not None for r in old),
    n_plan_codes=len({r["plan"] for r in old}), n_distinct_sketches=len(groups),
    sketches_shared_by_2plus_files=len(reuse),
    sketches_shared_with_area_ratio_ge_1_5=sum(d["ratio"] >= 1.5 for d in reuse),
    worst_reuse=reuse[:3],
    storey_sketches_drawn_identically_but_area_differs_ge_1_2=sum(d["ratio"] >= 1.2 for d in level_reuse),
    storey_sketch_reuse_worst=level_reuse[:6],
    n_2006_files_storey_bigger_than_its_wall_box_at_1ft_per_cell=sum(m > 0.3048 for m in mp),
    families={k: dict(n_files=len(v), plans=sorted({r["plan"] for r in v}),
                      storeys=sorted({r["storeys"] for r in v}),
                      floor_area_m2=[min(r["floor_area_m2"] for r in v), max(r["floor_area_m2"] for r in v)],
                      rooms=[min(r["rooms"] for r in v), max(r["rooms"] for r in v)])
              for k, v in sorted(fam.items())},
    training=[{c: r[c] for c in ["file", "version", "scale_m_per_cell", "storeys", "rooms", "floor_area_m2",
                                  "garage", "basement", "crawlspace", "outdoor_paths"]} for r in rows if r["set"] == "2024 training"],
    plan_codes_found_in_tn2329=len(plan))
json.dump(summary, open(os.path.join(out, "house_survey_summary.json"), "w"), indent=1)
print(json.dumps(summary, indent=1)[:6000])
