"""
fill_parity.py - write the shipped model's answers into model/parity_cases.json (field modelOutputs),
so the Swift tests can check the WHOLE app path: features -> Core ML -> ppm -> Lower/Can't tell/Higher.

For each house case it runs the models on the Python reference features (expected.features, the app
path) and stores, per room, the raw model output and ppm at 1 kg/h, plus the spot answer for a
1 kg/h and a 0.15 kg/h generator using the decision block in feature_order.json.

  /tmp/venv/bin/python fill_parity.py --cases ../model/parity_cases.json --model-dir ../model --out /tmp/parity_cases.json
"""
import argparse
import json
import os

import numpy as np
import xgboost as xgb

import genspot_common as gc
import calibrate as cal

MAX_WIND = 10.0  # SafetyRules.maxWind: wind above this -> never LOWER (separate app rule)


def load(model_dir, suffix):
    meta = json.load(open(os.path.join(model_dir, "feature_order%s.json" % suffix)))
    b = xgb.Booster()
    b.load_model(os.path.join(model_dir, "genspot_xgb%s.json" % suffix))
    return b, meta


def spot_answer(X, names, model, meta, ddec, pol, tolf, dist):
    """Full round-3 app rule for one spot (rows X = features of every room, raw, not clamped)."""
    lp = model.predict(xgb.DMatrix(np.asarray(X, np.float32), feature_names=names)).astype(float)
    worst = float(gc.from_log(lp).max())
    Xd = np.asarray(X, float)
    wind = float(Xd[:, names.index("f_wind_speed_ms")].max())
    blocked_by = []
    for j, f in enumerate(names):
        e, r = pol.get(f), meta["feature_ranges"].get(f)
        tol = tolf * (r["max"] - r["min"])
        if e["block_lower_below"] and (Xd[:, j] < r["min"] - tol).any():
            blocked_by.append(f + " below min")
        if e["block_lower_above"] and (Xd[:, j] > r["max"] + tol).any():
            blocked_by.append(f + " above max")
    ans = {}
    for g, key in ((1.0, "1"), (0.15, "0.15")):
        a = cal.app_decision(np.array([worst * g]), np.array([dist]), ddec["m70"][key], ddec["m9"][key])[0]
        if a == cal.LOWER and (wind > MAX_WIND or blocked_by):
            a = cal.CANT
        ans[key] = cal.ANSWERS[a]
    return lp, worst, blocked_by, ans


def policy_cases(J, names, model, meta, ddec, pol, tolf):
    """Synthetic logic tests for the range policy and the wind rule (round 3). Each takes the feature rows of a
    real case that is LOWER at both sizes, changes ONE thing, and records the full app answer. The changed rows
    are not physically consistent (only one feature moves): they test the Swift rule, not the physics."""
    if not pol:
        return []
    base = next((c for c in J["houseCases"]
                 if all(c["modelOutputs"]["answers"][k]["answer"] == "Lower" for k in ("1", "0.15"))), None)
    if base is None:
        return []
    X0 = [list(map(float, r)) for r in base["expected"]["features"]]
    dist = float(base["modelOutputs"]["distanceToOutlineM"])
    edits = [
        ("unchanged", {}, "Lower expected: the base case"),
        ("indoor colder than outdoor", {"f_temp_diff_c": -3.0}, "temp_diff below min blocks Lower"),
        ("8 open windows", {"f_house_n_open_win": 8.0}, "n_open_win above max blocks Lower"),
        ("house bigger than training", {"f_house_volume_m3": 3000.0}, "house volume above max blocks Lower"),
        ("more rooms than training", {"f_house_n_rooms": 16.0}, "n_rooms above max blocks Lower"),
        ("wind 12 m/s", {"f_wind_speed_ms": 12.0}, "wind > 10 m/s: separate rule, Lower blocked"),
        ("calm, exactly 0 m/s", {"f_wind_speed_ms": 0.0}, "in range in v4: does not block"),
        ("cosines exactly +1", {"f_gen_downwind_room": 1.0, "f_room_faces_gen": 1.0, "f_room_wind_into_wall": 1.0,
                                "f_exhaust_toward_room": 1.0}, "bounded features never block (policy no/no)"),
        ("leak factor exactly 2.0", {"f_leak_factor": 2.0}, "within tolerance of the training max: does not block"),
        ("leak factor 2.5", {"f_leak_factor": 2.5}, "leak above max blocks Lower"),
        ("generator 25 m away", {"f_gen_dist_house_m": 25.0}, "distance above max does not block (CO falls)"),
        ("very cold outside", {"f_temp_diff_c": 45.0}, "temp_diff above max does not block"),
    ]
    out = []
    for name, ch, why in edits:
        X = [r[:] for r in X0]
        for f, v in ch.items():
            j = names.index(f)
            for r in X:
                r[j] = v
        lp, worst, blocked_by, ans = spot_answer(X, names, model, meta, ddec, pol, tolf, dist)
        out.append({"name": name, "baseCase": base["name"], "set": ch, "why": why,
                    "features": X, "distanceToOutlineM": dist,
                    "logPeakPPM": [round(float(v), 7) for v in lp], "worstPPMPer1kg": round(worst, 6),
                    "rangePolicyBlocksLowerBy": blocked_by, "answers": ans})
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cases", required=True)
    ap.add_argument("--model-dir", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    J = json.load(open(a.cases))
    central, meta = load(a.model_dir, "")
    dec = meta["decision"]
    dfile = dec["decision_model_file"]
    dsuffix = "" if dfile == "GenSpotCO.mlmodel" else dfile.replace("GenSpotCO", "").replace(".mlmodel", "")
    dmodel, dmeta = (central, meta) if dsuffix == "" else load(a.model_dir, dsuffix)
    ddec = dmeta["decision"]
    names = meta["features"]
    pol = (meta.get("range_policy") or {}).get("features")
    tolf = float((meta.get("range_policy") or {}).get("tolerance_fraction_of_range", 0.0))
    for c in J["houseCases"]:
        X = np.asarray(c["expected"]["features"], dtype=np.float32)
        dm = xgb.DMatrix(X, feature_names=names)
        lc = central.predict(dm).astype(float)
        ld = dmodel.predict(dm).astype(float)
        dist = float(c.get("source", {}).get("distanceToOutlineM", c["expected"]["features"][0][0]))
        out = {"centralModelSha256_16": meta["model_sha256_16"],
               "logPeakPPM": [round(v, 7) for v in lc],
               "peakPPMPer1kg": [round(float(v), 6) for v in gc.from_log(lc)],
               "distanceToOutlineM": dist, "answers": {}}
        if dsuffix:
            out["decisionModelSha256_16"] = dmeta["model_sha256_16"]
            out["decisionLogPeakPPM"] = [round(v, 7) for v in ld]
        worst = float(gc.from_log(ld).max())
        # round 3: wind > 10 m/s and the per-feature range policy can only turn LOWER into CANT_TELL
        Xd = np.asarray(c["expected"]["features"], dtype=float)
        wind = float(Xd[:, names.index("f_wind_speed_ms")].max())
        blocked_by = []
        if pol:
            for j, f in enumerate(names):
                e, r = pol.get(f), (meta.get("feature_ranges") or {}).get(f)
                if not e or not r:
                    continue
                tol = tolf * (r["max"] - r["min"])
                if e["block_lower_below"] and (Xd[:, j] < r["min"] - tol).any():
                    blocked_by.append(f + " below min")
                if e["block_lower_above"] and (Xd[:, j] > r["max"] + tol).any():
                    blocked_by.append(f + " above max")
        out["windSpeedMS"] = wind
        out["rangePolicyBlocksLowerBy"] = blocked_by
        for g, key in ((1.0, "1"), (0.15, "0.15")):
            m70, m9 = ddec["m70"][key], ddec["m9"][key]
            ans0 = cal.app_decision(np.array([worst * g]), np.array([dist]), m70, m9)[0]
            ans = ans0
            if ans == cal.LOWER and (wind > MAX_WIND or (pol and blocked_by)):
                ans = cal.CANT
            out["answers"][key] = {"worstPPM": round(worst * g, 6), "m70": m70, "m9": m9,
                                   "answer": cal.ANSWERS[ans],
                                   "answerBeforeWindAndRangePolicy": cal.ANSWERS[ans0]}
        c["modelOutputs"] = out
    J["rangePolicyCases"] = policy_cases(J, names, central, meta, ddec, pol, tolf)
    J["modelOutputsNote"] = ("modelOutputs: shipped model run on expected.features (app path). answers use "
                             "feature_order.json decision (worst room of the decision model x kg/h, m70/m9, 20 ft "
                             "floor via distanceToOutlineM, HIGHER under 0.9 m). 'answer' is the full round-3 app rule: LOWER becomes "
                             "CANT_TELL when wind > 10 m/s or a room has a feature outside feature_ranges on a side "
                             "that feature_order.json range_policy marks block_lower (listed in "
                             "rangePolicyBlocksLowerBy); 'answerBeforeWindAndRangePolicy' is without those two checks.")
    with open(a.out, "w") as f:
        json.dump(J, f, indent=1)
    print("filled", len(J["houseCases"]), "cases ->", a.out)


if __name__ == "__main__":
    main()
