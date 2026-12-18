"""Read-only: share of NZERTF lived-in room volumes that match a room of each training / frozen house
within 3 % (same test as ancestry.py). Usage: python3 -I nzertf_match.py <ancestry.py dir> <nzertf.prj> <out.json> houses..."""
import sys, os, json
sys.path.insert(0, sys.argv[1])
import ancestry as a
nz = a.vols(sys.argv[2])
out = {os.path.basename(p): round(max(a.match(nz, a.vols(p)), a.match(a.vols(p), nz)), 2) for p in sys.argv[4:]}
json.dump({"nzertf_rooms": len(nz), "share_matched": out}, open(sys.argv[3], "w"), indent=1)
print(len(nz), out)
