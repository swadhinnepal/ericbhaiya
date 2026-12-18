"""
tune_joint.py - physics-review tool: score (and optionally refit) plume_patched.py against
BOTH NIST TN 1637 (one-story, CFD0, isothermal) and NIST TN 1666 (two-story, FDS, hot exhaust).
Does not touch the pipeline's own files; writes only to the folder given by --out.

  python tune_joint.py --check [--params '{"adv":0,"ww_gate":0}']   score given params
  python tune_joint.py --fit  --out DIR                              joint refit
"""
import argparse, importlib.util, json, math, os, sys
from multiprocessing import Pool
HERE = os.path.dirname(os.path.abspath(__file__))
PIPE = "/mnt/project-files/co-app/pipeline"
sys.path.insert(0, PIPE)
spec = importlib.util.spec_from_file_location("plume", os.path.join(HERE, "plume_patched.py"))
plume = importlib.util.module_from_spec(spec); spec.loader.exec_module(plume); sys.modules["plume"] = plume
import run_contam as rc, prj_tools, tune_plume as tp
sys.path.insert(0, HERE)
import tn1666_bench as b66

H = "/mnt/project-files/co-app/data/houses/"
H66 = H + "DH-B_(2)_23.prj"

def case66(t, hp=H66):
    w = b66.spot(rc, prj_tools, hp)
    a = math.radians(w["wazm"]); d = t[2]
    return {"house": hp, "gen_xy": (w["x"] + d * math.sin(a), w["y"] + d * math.cos(a)),
            "exhaust": (w["wazm"] + 180) % 360 if t[1] == "T" else w["wazm"],
            "wind_speed": t[3], "wind_dir": w["wazm"], "temp_c": 20.0, "leak_factor": 1.0,
            "open_windows": [{"path": w["path"], "area": 0.31}]}

def _quiet():
    d = os.open(os.devnull, os.O_WRONLY); os.dup2(d, 1); os.dup2(d, 2)

def _run(args):
    case, params = args
    r = rc.run_case(case, plume_params=params)
    return max(r["rooms"][n]["peak"] for n in r["room_names"]) * rc.MGM3_PER_PPM

def evaluate(pool, params):
    cases = [tp.make_case(t) for t in tp.TARGETS] + [case66(t) for t in b66.T]
    res = pool.map(_run, [(c, params) for c in cases])
    return res[:len(tp.TARGETS)], res[len(tp.TARGETS):]

def loss37(r):
    num = den = 0
    for t, v in zip(tp.TARGETS, r):
        num += t[8] * math.log((v + 1) / (t[7] + 1)) ** 2; den += t[8]
    return num / den

def loss66(r):
    num = den = 0
    for t, v in zip(b66.T, r):
        if t[4] >= 1400 and v >= 1400: e = 0.0          # off-scale lower bound satisfied
        else: e = math.log((v + 1) / (t[4] + 1))
        w = 1.0 if t[5] else 0.5
        num += w * e * e; den += w
    return num / den

def report(r37, r66, title):
    print("==", title)
    for t, v in zip(tp.TARGETS, r37):
        print("  TN1637 %-36s NIST %6.1f ours %7.1f  x%.2f%s" % (t[0], t[7], v, v / t[7], "" if t[8] else "  [w=0]"))
    for t, v in zip(b66.T, r66):
        print("  TN1666 S%-2d %s d=%4.1f U=%2d          NIST %6.0f ours %7.1f  x%.2f" % (t[0], t[1], t[2], t[3], t[4], v, v / t[4]))
    print("  rms log error: TN1637 fitted cases %.3f | TN1666 (DH-B_(2)) %.3f" % (math.sqrt(loss37(r37)), math.sqrt(loss66(r66))))

FIT = {  # name: (lo, hi)
    "wall_gain": (0.0, 40.0), "ww_frac": (0.1, 3.0), "k_pool_u": (0.05, 3.0), "sigz_a": (0.03, 0.5),
    "sigth_a": (0.03, 0.4), "buoy_f13": (0.0, 0.6), "jet_len": (0.3, 4.0), "ww_pow": (1.0, 8.0)}

def to_params(x, base):
    p = dict(base)
    for (k, (lo, hi)), v in zip(FIT.items(), x):
        p[k] = min(max(lo + (hi - lo) / (1 + math.exp(-v)), lo), hi)   # logistic: always in bounds
    return p

def from_params(p):
    out = []
    for k, (lo, hi) in FIT.items():
        f = min(max((p[k] - lo) / (hi - lo), 1e-3), 1 - 1e-3)
        out.append(math.log(f / (1 - f)))
    return out

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true"); ap.add_argument("--fit", action="store_true")
    ap.add_argument("--params", default="{}"); ap.add_argument("--w66", type=float, default=1.0)
    ap.add_argument("--out", default=os.path.join(HERE, "out"))
    a = ap.parse_args()
    base = dict(plume.DEFAULTS, **json.loads(a.params))
    pool = Pool(4, initializer=_quiet)
    r37, r66 = evaluate(pool, base)
    report(r37, r66, "params: " + a.params)
    if a.fit:
        n = [0]
        def f(x):
            n[0] += 1
            r37, r66 = evaluate(pool, to_params(x, base))
            return loss37(r37) + a.w66 * loss66(r66)
        best = None
        for start in (from_params(base), [v * 0.5 for v in from_params(base)]):
            x, v, it = tp.nelder_mead(f, start, step=0.6, iters=250)
            print("NM: loss %.4f after %d iters" % (v, it), flush=True)
            if best is None or v < best[1]: best = (x, v)
        p = to_params(best[0], base)
        r37, r66 = evaluate(pool, p)
        report(r37, r66, "JOINT FIT")
        os.makedirs(a.out, exist_ok=True)
        json.dump({"params": p, "fit_keys": list(FIT), "evaluations": n[0],
                   "rms_log_tn1637": math.sqrt(loss37(r37)), "rms_log_tn1666": math.sqrt(loss66(r66))},
                  open(os.path.join(a.out, "joint_fit.json"), "w"), indent=1)
        print(json.dumps({k: round(p[k], 4) for k in FIT}))
    pool.close()
