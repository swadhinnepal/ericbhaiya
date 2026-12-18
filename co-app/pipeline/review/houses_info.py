import sys, math, glob, os
sys.path.insert(0, "/mnt/project-files/co-app/pipeline")
import prj_tools, plume, run_contam as rc
RHO=1.2041
for f in sorted(glob.glob("/mnt/project-files/co-app/data/houses/*.prj")):
    h = prj_tools.read_house(f)
    lines = h["lines"]
    # elements
    ei, ne = prj_tools._find_section(lines, "flow elements")
    els = {}
    j = ei+1
    end = prj_tools._section_end(lines, ei)
    while j < end:
        p = lines[j].split()
        if len(p) >= 4 and p[0].isdigit():
            nr, typ, name = int(p[0]), p[2], p[3]
            data = lines[j+2].split()
            els[nr] = (typ, name, data)
            j += 3
        else:
            j += 1
    rooms = rc.room_zones(h)
    vol = sum(h["zones"][z]["vol"] for z in rooms)
    volall = sum(v["vol"] for z,v in h["zones"].items() if not v["flags"] & 8)
    # Q50 through envelope paths into conditioned rooms (blower door: rooms at -50 Pa vs outdoors)
    q50 = 0.0; wallA = 0.0; ela_ext = None
    for nr, p in h["paths"].items():
        if p["from"] != -1 or p["to"] not in rooms or p["elem"] == 0: continue
        typ, name, d = els[p["elem"]]
        turb, n = float(d[1]), float(d[2])
        if typ.startswith("plr"):
            q50 += turb * p["mult"] * 50**n
        if name.replace("_","") == "extwall":
            wallA += p["mult"]; ela_ext = float(d[7]) if typ=="plr_leak3" else None
    levs = sorted(h["levels"].items())
    x0,x1,y0,y1 = prj_tools.footprint(h)
    H = max(e["z"] for e in h["envelope"])
    fans = [(nr, els[p["elem"]][0], els[p["elem"]][1]) for nr,p in h["paths"].items() if p["elem"] and els.get(p["elem"],("",""))[0].startswith("fan")]
    print("%-18s levels=%s rooms=%d roomvol=%.0f m3 footprint %.1fx%.1f m, top opening z=%.1f m; extwall ELA/A=%s, wall area %.0f m2; Q50=%.0f m3/h ACH50(rooms)=%.1f; fan paths=%s; zones=%s" % (
        os.path.basename(f), [(n, v["name"], v["ref_ht"]) for n,v in levs], len(rooms), vol, x1-x0, y1-y0, H, ela_ext, wallA,
        q50/RHO*3600, q50/RHO*3600/vol, fans, [h["zones"][z]["name"] for z in rooms]))
