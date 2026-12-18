# Range policy: evidence (round 3)

**The question.** A tree model cannot extrapolate. Outside the training range it gives the same answer as at
the edge. So for each feature and each side we ask: past this boundary, does the real (CONTAM) CO in the worst
room go **up**? If it does, a flat model under-predicts there, so an out-of-range value must block LOWER. If CO
goes **down or stays the same**, the flat model over-predicts, which is the cautious direction, and blocking
would only throw away good answers. Out of range never blocks HIGHER. HIGHER is still given when
`worst x m70 >= 70`, in or out of range.

The policy itself is in `range_policy.json` (machine form, also embedded in `model/feature_order.json` and
in the `.mlmodel` as `range_policy_json`). `range_policy_table.md` has one line per feature with the reason.

## How the probes were made

* **Physics probes (CONTAM).** We took 300 realistic situations from the v4 sampler (random house, spot,
  weather and windows). In each one we moved ONE input across its training boundary and kept everything else
  fixed, then reran plume -> CONTAM. We recorded the worst-room 8-hour peak (upper label). We report:
  * the ratio to the same situation at the boundary (median over all spots, and median and p90 over spots
    >= 6.1 m, because only those can be LOWER)
  * the share of situations where CO went up.

  Script: `scripts/probe_physics_v4.py` (v3 physics: `scripts/probe_physics.py`).
* **Model check on the same runs.** We recomputed the 30 features of every probe run (app geometry) and scored
  them with the leave-one-house-out model that never saw that house. We report:
  * how far it under-predicts the worst room (q95 of truth / prediction, spots >= 6.1 m)
  * the m9 a LOWER call would have needed to stay right on every >= 9 ppm spot.

  At the shipped v4 margins (m9 x67.8 at 1 kg/h, x132 at 0.15 kg/h), **none** of the probe situations
  past any boundary was a wrong LOWER. The blocks below are about the direction of the physics and the growth
  of the error tail, not about a wrong LOWER we already saw.
* **Merge probe (v3 model).** The question: what happens when the scan merges rooms? We took 3,000 spots and
  recomputed the features for (a) the NIST rooms, (b) neighbouring rooms merged in pairs until about half are
  left, and (c) one room per floor. We scored each version with the v3 leave-one-house-out model. CONTAM
  truth does not change, because it is the same house and the same air. Script: `scripts/probe_merge.py`.
* **Leave-one-house-out (LOHO) check.** For each held-out house we used the ranges of the 5 training houses,
  to see what the policy does on a house the model never saw (`round3_tables.md`).

## Physics probe results (v4 physics, v4 boundaries, v4 LOHO model)

Full tables are in `probes_v4phys_v4model.md` and `.json`. The v3 versions (`probes_v3phys_v3model.*`) were
used for the wind 0 vs 0.1 m/s question, which was a v3 boundary.

| Probe (boundary -> beyond) | CONTAM worst room vs boundary | Spots >= 6.1 m: higher in / p90 | LOHO model error tail (q95 truth/pred, >= 6.1 m) | Verdict |
|---|---|---|---|---|
| indoor - outdoor 0 C -> -3 / -6 C (indoor colder) | x1.01 / x1.15 | 50-57 % / p90 x235 | **x5.4 -> x31-37** (m9 needed at 0.15 kg/h x49) | **block below** |
| indoor - outdoor 32 C -> 42 / 52 C | x0.97 / x0.94 | 14 % / p90 x1.07-1.08 | x4.3 -> x4.2 | no block above |
| plan scale 0.55 -> 0.45 / 0.40 (smaller house) | x1.10 / x1.16 | 55-58 % / p90 x1.14-1.23 | x5.0 -> x4.6 | **block below** (mildly unsafe direction, no training house that small) |
| plan scale 1.25 -> 1.5 (bigger house) | x0.87 | 42 % / p90 x1.46 | x6.0 -> x6.2 | **block above** (mixed far from the house; a house this big is rare, so blocking costs almost nothing) |
| open windows 6 -> 8 / 10 | x1.00 | 23-36 % / p90 x1.37-1.59 | x7.4 -> x6.7 / x6.1 | **block above** (more CO gets in; the user can close windows) |
| leak 2.0 -> 2.5 / 3.0 | x1.02 | 52 % / p90 x1.11-1.19 | x4.2 -> x4.4-4.5 | **block above** (the app maps year built to 0.7-1.8, so this never fires) |
| leak 0.6 -> 0.45 / 0.3 (tighter) | x0.93 / x0.82 | 7 % / p90 x1.00-1.01 | x4.1 -> x4.0 | no block below |
| ceiling 0.9 -> 0.8 | x1.00 | 25 % / p90 x1.05 | x4.7 -> x4.4 | no block below |
| ceiling 1.2 -> 1.35 | x0.99 | 48 % / p90 x1.37 | x5.6 -> x6.0 | house height: **block above** (a taller house than training means a 3rd storey, which is not in the NIST set) |
| wind 10 -> 12 / 15 m/s | x0.84 / x0.68 | 0 % | x9.4 -> x9.7 / x10.0 | no block above (the app's separate "wind > 10 m/s -> Can't tell" rule stays) |
| wind 0 vs 0.1 m/s (v3 boundary; 0 is in v4 training) | x1.000 | p90 x1.03 (v3 physics) | unchanged | no block (and v4 now trains on exactly 0) |
| distance 20 -> 25 / 30 / 40 m | x0.72 / x0.56 / x0.38 | 1 % | x2.1 -> x1.5 | no block above |

Plume features (outdoor CO at the room or house): the model is monotone increasing in them. Above the max,
flat trees under-predict, so **block above**. Below the min they over-predict, so no block. Direction cosines
(`f_gen_downwind_room`, `f_exhaust_toward_room`, `f_room_faces_gen`, `f_room_wind_into_wall`) are bounded to
[-1, 1] and never block.

**Float noise at a design bound.** In round 2 the demo house had `f_room_wind_into_wall = 1.0` exactly, which
is above the v3 maximum of 0.99999999995. That one value blocked every LOWER. The data agent's parity cases
had the same problem with `f_leak_factor = 2.0` against a training max of 1.9999956. Since round 3, a value
counts as out of range only if it is beyond min/max by more than `tolerance_fraction_of_range` (1e-4) x
(max - min).

## Merge probe (why fewer, bigger rooms is the unsafe direction)

v3 LOHO model, 3,000 spots. CONTAM truth is the same for all three versions.

| Room list | rooms (median) | predicted worst room vs NIST rooms: median / p10 | far-spot truth/pred q95 | m9 needed 1 kg/h / 0.15 kg/h |
|---|---|---|---|---|
| NIST rooms | 11 | x1.00 / x1.00 | x7.2 | x15.0 / x12.4 |
| pairs merged (about half) | 6 | **x0.92 / x0.56** | x9.3 | x27.9 / x13.3 |
| one room per floor | 2 | **x0.68 / x0.35** | x13.0 | x33.3 / x27.6 |
| same, model without `f_house_n_rooms` (one room per floor) | 2 | x0.68 / x0.38 | x12.2 | x33.5 / x16.9 |

Merging hides the worst part of a merged room, so the predicted worst room falls while the truth does not.
Removing `f_house_n_rooms` does not fix this (last row), so the room count is not what makes merges fragile.
v4 now trains on merged versions down to 1 room, with the label of a merged room = max of its members. The
v4 LOHO results by merge kind (`round3_tables.md`) show no extra misses for merged versions: ">= 70 not
Higher" is 10 / 9,305 unmerged and 5 / 6,845 for one room per house. A room bigger than any training room
(`f_room_area_m2` / `f_room_volume_m3` / `f_room_ext_wall_len_m` above max) still blocks LOWER.

## Leave-one-house-out evidence

* **v3:** all 3 wrong LOWERs at 1 kg/h (house DH-B_(2)) had `f_house_n_rooms` above the training max (15 vs
  13). The only wrong LOWER at 0.15 kg/h (DH-A_(2)) had a room bigger than any training room. With the policy
  and fold ranges, LOWER fell from 6,252 to 1,890 with 0 wrong. The round-2 rule (block on any feature) gave
  1,885 with 0 wrong.
* **v4, every version of the room list, 190,204 spots, 1 kg/h, upper truth:**

  | Rule | LOWER answers | wrong (true CO 9-70 ppm) | true CO >= 70 ppm |
  |---|---|---|---|
  | app rule, no range check | 26,607 | 16 | 0 |
  | with this policy | 19,625 | 7 | 0 |
  | round-2 "any feature" block | 18,599 | 7 | 0 |

  The 7 left come from 3 situations: 6.8-7.6 m away, wind 2-10 m/s, true peak 17-24 ppm. At 0.15 kg/h the
  policy gives 25,350 LOWER with 0 wrong.
* In these fold tests most blocks come from house-level differences between the 6 NIST houses: room count
  (DH-B_(2) has 15 rooms, the others have at most 13) and basement depth. In the app, the full v4 ranges
  apply (1-15 rooms, houses down to about 67 m3), so real scans are blocked much less often. The demo house
  is not blocked at all (`demo_house_v4.json`).
