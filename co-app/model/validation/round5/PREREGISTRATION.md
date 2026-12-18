# Round 5 (candidate 5.0, shared-wall-aware model): pre-registration

Written **before any round-5 model was trained** (no XGBoost fit and no model prediction of any kind on the round-5
data exists at writing). Timestamp at the end (`date -u` at writing). Written to /tmp/r5/out first, then copied here.

## What is new in round 5
1. **Features v5 (shared walls).** The app will let the user mark an outside wall as "shared with a neighbour"
   (HouseModel wall `isShared`). A shared wall is **not** an outside wall: it gives no exterior wall piece, no wall
   length (room or house), no faces-generator / wind-into-wall value and no plume sample point. Code:
   `pipeline/features.py` (`party_sides`, `mark_shared`, `building_ext_walls(shared=...)`, `visible_rooms(...,
   shared_walls)`, `rows_for_case(..., shared_walls=True)`). The outline (`f_gen_dist_house_m`, plume house box) is
   unchanged. Two candidate columns are written: `f_house_shared_wall_len_m`, `f_room_shared_wall_len_m` (0 for
   detached houses).
   - **Party walls in the NIST AH files** (`party_sides`): an outline side with no CONTAM envelope flow path facing
     that way on that side's line. Result: AH-A_(1), AH-A_(2), AH-B_(1), AH-B_(2), AH-C_(1): E and W; AH-C_(2): N and S
     (its one azimuth-0 path is a roof path at the centre of the attic, not on the N wall). Detached houses: none.
     Matches NIST TN 2329 (Feb 2025), "Type of Household": *"The attached dwellings were modeled as single townhouses
     with no leakage paths in the sidewalls between the adjoining units. This arrangement is consistent with an interior
     unit where the outdoor environment only interacts with the front and back walls"* (nvlpubs.nist.gov/nistpubs/
     TechnicalNotes/NIST.TN.2329.pdf, sha256 9c0c12e1...253b5). No AH model has an exposed side (no end unit).
   - **Detached houses unchanged (checked, done):** the whole rooms_v4 table (1,152,807 rows, 6 houses, all merge ids)
     rebuilt with the v5 code equals rooms_v4.parquet exactly in all 52 columns (max abs difference 0.0); the two new
     columns are all 0 (`det_v5_equals_v4.json`).
2. **Townhouse generator placement (done):** NIST's units are interior units, so a generator cannot stand beside them
   (that is inside the neighbour's unit). The 6 AH houses were re-swept with `sweep.py --v4 --open-sides-only --n 60000
   --seed 2329` (same seed and v4 sampling as the frozen-house sweep, so every other input is the same case for case):
   the angle column now picks the front or back side and a position along it (uniform over the unit's width), and the
   generator stands distance_m (0.9-20 m, log) straight out from that side of the building outline. 60,000 cases,
   0 failed, sweep checks pass (`logs/check_sweep_ah_v5.log`). d_app (`f_gen_dist_house_m`) = distance_m to 4e-15.
   The 6 detached houses reuse the v4 runs unchanged.
   - AH-B rows are written to separate files (`rooms_ah_*_heldout_AHB.parquet`) that no development script reads.

## Held-out final family: **AH-B** (AH-B_(1), AH-B_(2)) - same as round 4
Honesty note: AH-B was already scored by model 3.0 (frozen-house test, 17 Dec) and by the 4.0 candidate (round 4,
17 Dec), on the OLD sweep (generators all round the unit). It was never used for training, tuning, m9, ranges or any
rule. In round 5 its new (front/back) cases were simulated together with the other AH houses and the pooled sweep
check (`check_sweep.py`) printed label statistics per house (median peak, ACH) - no model output. No development
script loads AH-B rows (asserted). AH-B is scored once, at the end, by the final candidate and by model 3.0.

## Training families (fixed)
6 detached (rooms_v4: DH-A_(1), DH-A_(2), DH-B_(1), DH-B_(2), DH-C_(1), MH-A_(1); v5 features == v4) + AH-A_(1),
AH-A_(2), AH-C_(1), AH-C_(2) (new front/back sweep, v5 features; case ids + 1,000,000). All rows, all merge ids.
Families: DH-A, DH-B, DH-C, MH-A, AH-A, AH-C.

## Recipe (unchanged from 3.0 except the feature list)
Target log10(y_peak_ppm + 0.05), depth 8, lr 0.03, mcw 1, subsample 1, colsample 0.6, lambda 3, 377 trees, hist,
squared error, 3.0's monotone constraints (new column: 0 = none), nthread 4, seed 0, float32 inputs. No
hyperparameter search.

## Designs tried in development (in this order; nothing else)
- **D1**: the 30 features of 3.0, computed with the v5 rule (shared walls not outside walls). Townhouse row weight 1.
- **D2**: D1 + `f_house_shared_wall_len_m` (31 features). Weight 1. Range policy for the new feature: block GREEN
  above the training max, not below (0 = detached).
- Only if neither D1 nor D2 passes all development criteria: **D1w, D2w** = the same with townhouse rows weighted 0.25.
- Selection among designs that pass all development criteria: the one with the fewest yellow >= 70 ppm spots in
  development (pooled 6 families, merge 0, summed over 0.15 / 1 / 3 kg/h); if the two counts are within 1 % of each
  other, the one with fewer features / weight 1. If no design passes, **no candidate ships**; AH-B is still scored once
  with D2 (weight 1) for the record.

## Rule (app rule, red k = 3), for 5.0 and for 3.0 alike
worst = max over rooms of the model's middle estimate x q (kg/h). RED if d_app < 0.9144 m or worst x 3 >= 9 ppm.
GREEN if not RED, d_app >= 6.1 m, worst x m9 < 9, wind <= 10 m/s and no room is out of range on a range_policy
block side (tolerance 1e-4 x range). YELLOW otherwise. d_app = `f_gen_dist_house_m`. m9: key 1 at 1 kg/h, key 0.15 at
0.15 kg/h, the **largest** m9 at 3 kg/h (as the app). Truth = worst room of y_peak_ppm_upper x q.
Model 3.0 = the shipped model (`model/genspot_xgb.json` e52ba5b2..., m9 67.774 / 132.271, shipped ranges and range
policy), fed the features today's app computes (v4 rule: shared walls counted as outside walls).

## Development check (training families only)
Nested leave-one-FAMILY-out over the 6 training families (siblings together), as round 4: 15 pair models give inner
predictions; for each outer family, m9 (q = 1 and 0.15) sized on the inner predictions of the other 5 families only
(alpha 0.001, upper truth, distance_m >= 6.1, merge 0); ranges from the other 5 families (all merge ids).
**3.0 baseline, same procedure:** detached families: 3.0's recipe (v4 features, detached rows only) in a nested
leave-one-family-out over the 4 detached families (6 pair models for m9, ranges from the 3 training families) = the
round-4 "without townhouse rows" procedure; AH-A and AH-C: shipped 3.0 on the same new spots (it never saw an AH house).

## SHIP CRITERIA (all must hold; 5.0 vs 3.0 under the same k = 3 rule, same spots)
- **(a)** 0 GREEN on truth >= 70 ppm spots, at 0.15, 1 and 3 kg/h: in development (pooled 6 families) and on AH-B;
  merge 0 and all merged versions.
- **(b)** Share of truth >= 70 ppm spots shown YELLOW not worse than 3.0's, at each of 0.15 / 1 / 3 kg/h, merge 0:
  (i) detached development families pooled (DH-A, DH-B, DH-C, MH-A) vs the 3.0 baseline above; (ii) AH-B vs shipped
  3.0. Tolerance: 5.0 share <= 3.0 share + max(0.3 percentage points, 2 spots / n).
- **(c)** GREEN on truth >= 9 ppm spots: 5.0 count <= 3.0 count + 2, at each of 0.15 / 1 / 3 kg/h, merge 0, in
  development (pooled 6 families) and on AH-B separately.
- **(d)** Core ML parity passes (custom builder `export_coreml.py`: 0 leaf mismatches, max |difference| < 1e-4 log10
  on >= 10,000 rows), and parity_cases.json refilled with the candidate.
Secondary (reported, decide nothing): GREEN share of truly < 9 ppm spots, accuracy (median / p90 error factor,
Spearman), per family tables, AH-A/AH-C yellow shares vs shipped 3.0, 20 ft rule.

## Final candidate (fixed procedure, after the design is chosen in development)
Train on all 6 training families (10 houses). m9 (1, 0.15) from the pooled leave-one-family-out outer predictions
(alpha 0.001, upper truth, distance_m >= 6.1, merge 0; x1.0001, 3 decimals, as ship.py); m70 the same way for
continuity only. feature_ranges = min/max over all training rows; range_policy sides = 3.0's (+ D2's new feature as
above). No change after AH-B is scored. If all criteria hold: write `round5/candidate_5.0/` (model, feature_order.json
version 5.0 with decision incl. app_rule k = 3, ranges, range_policy, GenSpotCO.mlmodel, parity_cases.json with
modelOutputs). `model/` is not touched in any case.
Pre-registration written: Fri Dec 18 03:44:59 UTC 2026
