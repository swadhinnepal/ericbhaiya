"""
range_policy.py - round 3: for every model input, does being OUTSIDE the training range block "Lower"?

Trees are flat outside the training range: the model answers as if the input sat on the boundary.
That is harmless when moving past the boundary LOWERS the true CO (the model then over-predicts),
and dangerous when it RAISES it (the model under-predicts, so a "Lower" could be wrong).
The direction was measured with the physics (plume + NIST CONTAM, ~13,000 runs in 7 probes, see
validation/round3_v4/range_probes.md) and, for the scan-only inputs (rooms, room size), with the
leave-one-house-out model on merged rooms. Where we have no evidence, the policy blocks Lower.
Out of range NEVER blocks "Higher" (worst x m70 >= 70 is Higher in or out of range).

Writes range_policy.json (machine form, also embedded in feature_order.json) and range_policy.md.
  /tmp/venv/bin/python range_policy.py --out-dir validation/round3_v4
"""
import argparse, json, os

Y, N = True, False
TOL = 1e-4  # out of range only beyond min/max by more than TOL x (max - min): float noise at a design bound is not "out"
BOUNDED = ("never out of range in practice: a direction cosine bounded to [-1, 1]; the app should clamp "
           "to [min, max] instead of refusing (in v4 some training min/max sit a hair inside +-1, e.g. "
           "0.9999999997, so an exact -1 or +1 would otherwise count as out of range)")
DIST = ("CONTAM (300 situations, v4 physics): moving the generator from 20 m to 25 / 30 / 40 m lowers the worst "
        "room to x0.72 / x0.56 / x0.38 (median), higher in 1 % of situations; the leave-one-house-out v4 model's "
        "truth/prediction q95 falls from x2.1 to x1.5. The model is monotone in distance, so flat trees "
        "over-predict out there (conservative)")
WIN = ("CONTAM (300 situations, v4 physics): with 8 / 10 openings instead of 6 (the v4 maximum), the worst room "
       "is higher in 23 / 36 % of situations >= 6.1 m (p90 x1.37 / x1.59, median x1.00). More openings let more "
       "CO in, so this is the unsafe direction, although the v4 model's error tail did not grow in the probe "
       "(truth/prediction q95 x7.4 -> x6.7 / x6.1). Cheap to block: the user can close windows")
PLUME_HI = ("beyond the largest outdoor CO in training; the model is monotone increasing in every plume "
            "feature, so flat trees UNDER-predict above the max. In practice these spots are Higher anyway")
PLUME_LO = ("less outdoor CO than anything in training means less indoor CO (monotone increasing feature): "
            "flat trees over-predict (conservative)")
SMALL = ("CONTAM size probe (300 situations, v4 physics, plan scaled 0.4 / 0.45x vs the v4 minimum 0.55x at "
         "the same distance): the worst room rises x1.16 / x1.10 (median, all spots); at >= 6.1 m x1.04 / x1.03, "
         "higher in 55-58 %, p90 x1.23 / x1.14. Smaller is the (mildly) unsafe direction; the v4 model coped "
         "in the probe (truth/prediction q95 x5.0 -> x4.6) but there is no training house that small")
BIG = ("CONTAM size probe (300 situations, v4 physics): 1.5x plan vs the v4 maximum 1.25x lowers the worst room "
       "over all spots (x0.87 median) because air changes fall, but at the spots that can be Lower (>= 6.1 m) "
       "it is mixed: median x0.98, yet higher in 42 % of situations with p90 x1.46 - as large as the open-window "
       "case we block. The v4 model's error tail barely moved (truth/prediction q95 x6.0 -> x6.2, m9 needed "
       "x7.7 -> x8.2, far below the shipped m9), so the evidence is mixed rather than unsafe; we block because "
       "a house this big (> 2,200 m3 / > 186 m of outside wall) is rare, so blocking costs almost nothing")
MERGE = ("a scan that merges rooms: with v3 (no merges in training) the leave-one-house-out model's worst-room "
         "prediction fell x0.92 (median; p10 x0.56) when rooms were merged pairwise and x0.68 (p10 x0.35) when "
         "every floor became one room (3,000 spots), and the far-spot truth/prediction q95 grew x7.2 -> x13. "
         "Fewer / bigger rooms than training is the unsafe direction")

POLICY = {
    "f_gen_dist_house_m": (Y, "closer than 0.9 m: outside training; the app answers Higher by rule",
                           N, DIST),
    "f_gen_dist_room_m": (Y, "closer than any training spot: generator against the wall (Higher by the 0.9 m rule)",
                          N, DIST),
    "f_gen_downwind_room": (N, BOUNDED, N, BOUNDED),
    "f_gen_crosswind_room_m": (N, "0 is the physical lower bound (room centre on the wind line); the training min "
                                  "is 4e-6 m (v4), so exactly 0 must not count as out of range",
                               N, "farther to the side of the wind line = further from the plume: same evidence "
                                  "as distance (" + DIST[:60] + "...)"),
    "f_exhaust_toward_room": (N, BOUNDED, N, BOUNDED),
    "f_room_area_m2": (Y, "smaller than any training room: no data; a small room with an outside wall fills "
                          "fastest (high air-change rate)",
                       Y, "a room bigger than any training room is usually a scan merge, which hides its worst part: "
                          "the only wrong Lower at 0.15 kg/h in the v3 leave-one-house-out test (DH-A_(2)) had a room "
                          "bigger than any training room; " + MERGE),
    "f_room_volume_m3": (Y, "as f_room_area_m2 (below)", Y, "as f_room_area_m2 (above)"),
    "f_room_floor_z_m": (Y, "basement deeper than any training basement: no data",
                         Y, "a floor higher than the 2nd storey: no data (stack effect and plume height differ)"),
    "f_room_ext_wall_len_m": (N, "0 is the physical lower bound (interior room)",
                              Y, "a longer outside wall than any training room is a merged/very large room: as "
                                 "f_room_area_m2 (above)"),
    "f_room_faces_gen": (N, BOUNDED + "; -1 = no outside wall, which is in training", N, BOUNDED),
    "f_room_wind_into_wall": (N, BOUNDED + "; -1 = no outside wall, which is in training", N, BOUNDED),
    "f_room_open_win_area_m2": (N, "0 = nothing open, which is in training",
                                Y, "a bigger open area than training (e.g. a wide sliding door wide open): " + WIN),
    "f_house_n_open_win": (N, "0 = nothing open, which is in training", Y, WIN),
    "f_house_open_win_area_m2": (N, "0 = nothing open, which is in training", Y, WIN),
    "f_gen_dist_open_win_m": (Y, "an open window closer than 0.9 m: the generator is against the house (Higher by rule)",
                              N, "capped at 50 m by definition (50 = no window open), so never above"),
    "f_wind_speed_ms": (N, "0 m/s is in v4 training (cannot be below). Evidence kept from v3: CONTAM wind 0 vs "
                           "0.1 m/s changed the worst room by x1.000 (median; >= 6.1 m p90 x1.03): the plume formula "
                           "floors the local wind at 0.3 m/s and wind pressure is negligible that low",
                        N, "CONTAM (v4 physics): 12 / 15 m/s vs 10 m/s lowers the worst room (x0.84 / x0.68 median, "
                           "higher in 0 % of situations >= 6.1 m); v4 model error tail x9.4 -> x9.7 / x10.0. "
                           "NOTE: the app's separate rule 'wind > 10 m/s -> Can't tell' (steady-wind assumption, "
                           "forecast gusts) is kept; this entry only says the range itself is not the reason"),
    "f_temp_diff_c": (Y, "indoor colder than outdoor (e.g. generator-powered air conditioning on a hot day): CONTAM "
                         "(300 situations, v4 physics) shows the reversed stack effect raises the worst room in 50-57 % "
                         "of situations >= 6.1 m (median x1.02-x1.10, p90 x235 because the boundary case is near zero), "
                         "and the v4 leave-one-house-out model's truth/prediction q95 jumps x5.4 -> x31-x37 (m9 needed "
                         "at 0.15 kg/h x49; v3: 2 of 121 far situations were a WRONG Lower). Clear evidence: block",
                      N, "very cold outside (indoor - outdoor 42 / 52 C vs 32 C): CONTAM worst room x0.97 / x0.94 "
                         "(median; >= 6.1 m p90 x1.07-x1.08); v4 model error tail unchanged (q95 x4.3 -> x4.2)"),
    "f_leak_factor": (N, "tighter house: CONTAM (v4 physics) 0.3 vs 0.6 lowers the worst room (x0.82 median; "
                         ">= 6.1 m x0.92, higher in 7 %)",
                      Y, "leakier house: CONTAM 2.5 / 3.0 vs 2.0 raises it (x1.02 median, higher in 52 % of "
                         "situations >= 6.1 m, p90 x1.11-x1.19). The app maps year built to 0.7-1.8, so this never "
                         "fires today"),
    "f_house_volume_m3": (Y, SMALL, Y, BIG),
    "f_house_n_rooms": (Y, MERGE + " (v4 trains merges down to 1 room, so this side cannot fire on v4: 0 rooms means no scan)",
                        Y, "a finer split than any training house: no evidence, and in the v3 leave-one-house-out "
                           "test all 3 wrong Lower calls at 1 kg/h were in the held-out house with more rooms than "
                           "any training house (DH-B_(2), 15 vs 13)"),
    "f_house_height_m": (N, "CONTAM ceiling probe (v4 physics, 0.8x vs 0.9x): worst room x1.00 (median; >= 6.1 m "
                            "x0.99, p90 x1.05); v4 model error tail x4.7 -> x4.4",
                         Y, "taller than any training house = a 3rd storey: not in the NIST set (a 1.35x ceiling "
                            "probe gave x1.01 median, p90 x1.37, but an extra storey is not a taller ceiling)"),
    "f_house_ext_wall_len_m": (Y, SMALL, Y, BIG),
    "f_plume_room_max_ppm": (N, "0 is the physical lower bound", Y, PLUME_HI),
    "f_plume_room_mean_ppm": (N, "0 is the physical lower bound", Y, PLUME_HI),
    "f_plume_room_windward_ppm": (N, "0 is the physical lower bound", Y, PLUME_HI),
    "f_plume_room_win_ppm": (N, "0 is the physical lower bound", Y, PLUME_HI),
    "f_plume_house_max_ppm": (N, PLUME_LO, Y, PLUME_HI),
    "f_plume_house_mean_ppm": (N, PLUME_LO, Y, PLUME_HI),
    "f_plume_house_windward_ppm": (N, PLUME_LO, Y, PLUME_HI),
    "f_plume_openwin_flux": (N, "0 is the physical lower bound", Y, PLUME_HI),
}


def build(features=None, ranges=None):
    feats = features or list(POLICY)
    out = {}
    for f in feats:
        b_lo, why_lo, b_hi, why_hi = POLICY.get(f, (Y, "new feature: no evidence yet, block", Y,
                                                    "new feature: no evidence yet, block"))
        e = {"block_lower_below": b_lo, "block_lower_above": b_hi, "why_below": why_lo, "why_above": why_hi}
        if ranges and f in ranges:
            e["min"], e["max"] = ranges[f]["min"], ranges[f]["max"]
        out[f] = e
    return {"version": "round 3 (v4)",
            "tolerance_fraction_of_range": TOL,
            "how_to_use": ("For each room and each feature f with training range [min, max] (feature_ranges), "
                           "let tol = tolerance_fraction_of_range x (max - min): "
                           "if f < min - tol and block_lower_below, or f > max + tol and block_lower_above, this generator "
                           "spot cannot be LOWER (answer CANT_TELL, unless worst x m70 >= 70 -> HIGHER). A side "
                           "marked false does not block: flat extrapolation is conservative there (CO goes down "
                           "or does not change beyond the boundary), so use the model as is (clamping the input "
                           "to [min, max] gives the same tree output). The tolerance stops float noise at a design "
                           "bound (e.g. leak factor exactly 2.0 vs a training max of 1.9999956, a cosine of exactly "
                           "1.0) from counting as out of range. Out of range never blocks HIGHER. The "
                           "separate rules stay: < 0.9 m from the outline -> HIGHER; wind > 10 m/s -> CANT_TELL; "
                           "LOWER only >= 6.1 m from the outline."),
            "evidence": "validation/round3_v4/range_probes.md",
            "features": out}


def markdown(pol):
    L = ["| # | Feature | Below min blocks Lower? | Why (below) | Above max blocks Lower? | Why (above) |",
         "|---|---|---|---|---|---|"]
    for i, (f, e) in enumerate(pol["features"].items(), 1):
        L.append("| %d | `%s` | **%s** | %s | **%s** | %s |" % (
            i, f, "yes" if e["block_lower_below"] else "no", e["why_below"],
            "yes" if e["block_lower_above"] else "no", e["why_above"]))
    return "\n".join(L)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--table-json", default=None, help="rooms_vX.json: feature list + ranges")
    a = ap.parse_args()
    feats, ranges = None, None
    if a.table_json:
        tj = json.load(open(a.table_json))
        feats, ranges = tj["features"], tj.get("feature_ranges")
    pol = build(feats, ranges)
    os.makedirs(a.out_dir, exist_ok=True)
    json.dump(pol, open(os.path.join(a.out_dir, "range_policy.json"), "w"), indent=1)
    open(os.path.join(a.out_dir, "range_policy_table.md"), "w").write(markdown(pol) + "\n")
    print("wrote", a.out_dir, sum(e["block_lower_below"] for e in pol["features"].values()), "below-blocks,",
          sum(e["block_lower_above"] for e in pol["features"].values()), "above-blocks")
