"""Read-only: for each training house, find 2006 NISTIR 7330 detached files whose room volumes match
(same multiset of lived-in room volumes within 3 %). Data only."""
import re, sys, glob, os, json
SEC = re.compile(r"^\s*(-?\d+)\s+!\s+([a-zA-Z /]+):")
NONROOM = re.compile(r"(?i)attic|crawl|ahu|duct|plenum|garage|bsmt|basement|exh|central")
def vols(path):
    L = open(path, encoding="latin-1").read().splitlines()
    i = next(k for k, l in enumerate(L) if SEC.match(l) and SEC.match(l).group(2).strip() == "zones")
    n = int(SEC.match(L[i]).group(1)); out = []; j = i + 1
    while len(out) < n:
        if L[j].lstrip().startswith("!"): j += 1; continue
        p = L[j].split(); out.append((int(p[1]), float(p[7]), p[10])); j += 1
    return sorted(v for f, v, nm in out if (f & 8) == 0 and (f & 16) == 0 and not NONROOM.search(nm))
def match(a, b):
    if not a or not b: return 0.0
    b = list(b); hit = 0
    for v in a:
        k = min(range(len(b)), key=lambda i: abs(b[i] - v)) if b else None
        if k is not None and abs(b[k] - v) <= 0.03 * v: hit += 1; b.pop(k)
    return hit / max(len(a), len(b) + hit)
def main():
    d06, dtr, tn = sys.argv[1:4]
    plan = {}
    for line in open(tn, encoding="utf-8", errors="replace"):
        m = re.match(r"^\s*(DH-\d+)\s+(?:\S+\s+){7}\S+\s+(DH-[A-G]\(\d+\))", line)
        if m: plan[m.group(1)] = m.group(2)
    old = {os.path.basename(p)[:-4]: vols(p) for p in glob.glob(os.path.join(d06, "DH-*.prj"))}
    old.update({os.path.basename(p)[:-4]: vols(p) for p in glob.glob(os.path.join(os.path.dirname(d06.rstrip('/')), "MH", "MH-*.prj"))})
    res = {}
    for p in sorted(glob.glob(os.path.join(dtr, "*.prj"))):
        t = vols(p)
        sc = sorted(((match(t, v), k) for k, v in old.items()), reverse=True)[:4]
        res[os.path.basename(p)] = [dict(file=k, plan=plan.get(k, "MH" if k.startswith("MH") else "?"), share_rooms_matched=round(s, 2)) for s, k in sc]
        print(os.path.basename(p), len(t), "rooms;", [(r["file"], r["plan"], r["share_rooms_matched"]) for r in res[os.path.basename(p)]])
    json.dump(res, open(sys.argv[4], "w"), indent=1)

if __name__ == "__main__":
    main()
