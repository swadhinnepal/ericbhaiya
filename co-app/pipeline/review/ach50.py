import sys, glob, os
sys.path.insert(0, "/mnt/project-files/co-app/pipeline")
import prj_tools, run_contam as rc
RHO=1.2041
for f in sorted(glob.glob("/mnt/project-files/co-app/data/houses/*.prj")):
    h = prj_tools.read_house(f); lines=h["lines"]
    ei,_=prj_tools._find_section(lines,"flow elements"); end=prj_tools._section_end(lines,ei)
    els={}; j=ei+1
    while j<end:
        p=lines[j].split()
        if len(p)>=4 and p[0].isdigit(): els[int(p[0])]=(p[2],p[3],lines[j+2].split()); j+=3
        else: j+=1
    rooms=set(rc.room_zones(h)); vol=sum(h["zones"][z]["vol"] for z in rooms)
    buf={z for z,v in h["zones"].items() if not v["flags"]&8 and z not in rooms}  # attic/crawl/garage
    q50=0; q50d=0
    for nr,p in h["paths"].items():
        a,b=p["from"],p["to"]
        if p["elem"]==0: continue
        typ,name,d=els[p["elem"]]
        if not typ.startswith("plr") or name in ("stair",): continue
        q=float(d[1])*p["mult"]*50**float(d[2])
        ins = (a in rooms) + (b in rooms)
        if ins==1:
            other = b if a in rooms else a
            if other==-1: q50d+=q; q50+=q
            elif other in buf: q50+=q
    afl = vol/2.44
    print("%-18s room vol %4.0f m3  ACH50 direct-to-outdoor %.1f  incl. ceiling/floor/garage %.1f" % (os.path.basename(f), vol, q50d/RHO*3600/vol, q50/RHO*3600/vol))
