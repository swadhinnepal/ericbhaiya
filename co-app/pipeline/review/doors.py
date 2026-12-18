import sys, glob, os
sys.path.insert(0, "/mnt/project-files/co-app/pipeline")
import prj_tools, run_contam as rc
for f in sorted(glob.glob("/mnt/project-files/co-app/data/houses/*.prj")):
    h = prj_tools.read_house(f); L = h["lines"]
    ei,_ = prj_tools._find_section(L, "flow elements"); end = prj_tools._section_end(L, ei)
    names = {}
    for j in range(ei+1, end):
        p = L[j].split()
        if len(p) == 4 and p[0].isdigit(): names[int(p[0])] = (p[2], p[3])
    rooms = set(rc.room_zones(h))
    openc = {z: 0 for z in rooms}; closedc = {z: 0 for z in rooms}
    for nr, p in h["paths"].items():
        if p["from"] in rooms and p["to"] in rooms:
            typ, nm = names.get(p["elem"], ("", ""))
            for z in (p["from"], p["to"]):
                if typ == "dor_door" or nm in ("stair",): openc[z] += 1
                elif "door" in nm: closedc[z] += 1
    sched = [nr for nr, p in h["paths"].items() if L[p["line"]].split()[8] != "0"]
    iso = [h["zones"][z]["name"] for z in rooms if openc[z] == 0]
    print("%-18s rooms with NO open interior door (only closed-door leaks): %s | paths with schedules: %s" % (os.path.basename(f), iso, sched))
