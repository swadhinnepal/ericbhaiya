"""
demo_house_check.py - the app's demo house (HouseModel.demo, 5 rooms, one storey, 15 x 9.8 m) on a ring of
generator spots, through the exact app path: HouseModel -> features (ios/parity twin of RoomFeatures.swift)
-> model -> spot rule with the range policy. Run once with the v3 model (before) and once with v4 (after).
No CONTAM truth exists for this made-up house; see RESULTS.md for the CONTAM check on demo-like houses.
  /tmp/venv/bin/python demo_house_check.py --model-dir <dir with genspot_xgb.json + feature_order.json> --out x.json
"""
import argparse, json, math, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numpy as np, xgboost as xgb
import genspot_common as gc
import calibrate as cal


def load_twin(app_parity_dir):
    sys.path.insert(0, app_parity_dir)
    import make_parity_cases as twin
    return twin


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model-dir", required=True)
    ap.add_argument("--twin-dir", default="/mnt/project-files/co-app/ios/parity")
    ap.add_argument("--out", required=True)
    ap.add_argument("--policy", default="", help="range_policy.json; default: feature_order.json range_policy, else block any")
    a = ap.parse_args()
    twin = load_twin(a.twin_dir)
    feats_mod = twin.features
    meta = json.load(open(os.path.join(a.model_dir, "feature_order.json")))
    names = meta["features"]
    rng_ = meta["feature_ranges"]
    pol = (json.load(open(a.policy))["features"] if a.policy else
           (meta.get("range_policy") or {}).get("features"))
    # round 3: out of range only beyond min/max by more than tol x (max - min) (0 for the round-2 app)
    tolf = float((meta.get("range_policy") or {}).get("tolerance_fraction_of_range", 0.0)) if not a.policy else \
        float(json.load(open(a.policy)).get("tolerance_fraction_of_range", 0.0))
    b = xgb.Booster(); b.load_model(os.path.join(a.model_dir, "genspot_xgb.json"))
    dec = meta["decision"]
    house = twin.demo_house()
    rooms, wins0, rect = twin.app_inputs(house)
    hx0, hx1, hy0, hy1 = rect
    cx, cy = (hx0 + hx1) / 2, (hy0 + hy1) / 2
    # a second version with 2 openings open (bedroom 1 north window, living-room door)
    h2 = twin.demo_house()
    h2["openings"][0].update(isOpen=True, openArea=0.3)
    h2["openings"][5].update(isOpen=True, openArea=0.9)
    _, wins2, _ = twin.app_inputs(h2)
    results = []
    for dist in (6.1, 8.0, 10.0, 14.0, 19.5):
        for ang in range(0, 360, 30):
            t = math.radians(ang)
            dx, dy = math.sin(t), math.cos(t)
            # walk out from the centre until the distance to the outline is `dist`
            lo, hi = 0.0, 200.0
            for _ in range(60):
                m = (lo + hi) / 2
                px, py = cx + dx * m, cy + dy * m
                d = math.hypot(max(hx0 - px, 0, px - hx1), max(hy0 - py, 0, py - hy1))
                lo, hi = (m, hi) if d < dist else (lo, m)
            gx, gy = cx + dx * hi, cy + dy * hi
            exh = (ang + 180.0) % 360.0          # exhaust pointing away from the house
            for wind in (0.0, 2.0, 5.0):
                for wfrom in (0.0, 90.0, 180.0, 270.0):
                    for temp in (2.0, 25.0):
                        for wn, wins in (("closed", wins0), ("2 open", wins2)):
                            fr = feats_mod.case_features(rooms, gx, gy, exh, wind, wfrom, temp, 1.0, wins, rect)
                            X = np.array([[f[n] for n in names] for f in fr], np.float32)
                            p = gc.from_log(b.predict(xgb.DMatrix(X, feature_names=names)))
                            out_lo, out_hi, block = [], [], False
                            for j, n in enumerate(names):
                                col = X[:, j].astype(float)
                                tol = tolf * (rng_[n]["max"] - rng_[n]["min"])
                                if (col < rng_[n]["min"] - tol).any():
                                    out_lo.append(n)
                                    block |= bool(pol[n]["block_lower_below"]) if pol else True
                                if (col > rng_[n]["max"] + tol).any():
                                    out_hi.append(n)
                                    block |= bool(pol[n]["block_lower_above"]) if pol else True
                            rec = {"dist": dist, "angle": ang, "wind": wind, "wind_from": wfrom, "temp": temp,
                                   "windows": wn, "worst_ppm_1kg": float(p.max()), "below": out_lo, "above": out_hi,
                                   "blocked": block}
                            for g, key in ((1.0, "1"), (0.15, "0.15")):
                                ans = cal.app_decision(np.array([p.max() * g]), np.array([dist]),
                                                       dec["m70"][key], dec["m9"][key])[0]
                                if block and ans == cal.LOWER:
                                    ans = cal.CANT
                                rec["answer_%s" % key] = cal.ANSWERS[ans]
                            results.append(rec)
    json.dump(results, open(a.out, "w"), indent=1)
    import collections
    for key in ("1", "0.15"):
        c = collections.Counter(r["answer_%s" % key] for r in results)
        print("gen %s kg/h: %s of %d spots x weathers" % (key, dict(c), len(results)))
        for wind in (0.0, 2.0, 5.0):
            c = collections.Counter(r["answer_%s" % key] for r in results if r["wind"] == wind)
            print("   wind %.0f m/s: %s" % (wind, dict(c)))
    oor = collections.Counter(n for r in results for n in r["below"])
    oor2 = collections.Counter(n for r in results for n in r["above"])
    print("out of range below:", dict(oor)); print("out of range above:", dict(oor2))
    print("share blocked:", np.mean([r["blocked"] for r in results]))


if __name__ == "__main__":
    main()
