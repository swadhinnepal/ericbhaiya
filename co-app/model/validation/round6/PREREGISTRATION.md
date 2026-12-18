# Round 6 (candidate 5.1): one pre-registered retry with stratified margin sizing - pre-registration

Written **before any round-6 computation**: no stratified m9 has been computed, no round-6 model has been trained or
run, and AH-B has not been touched in round 6. Timestamp at the end (`date -u` at writing). Written to /tmp/r6/out
first, then copied to model/validation/round6/.

## Why this round
Round 5 (model/validation/round5/RESULTS.md) failed only criterion (c) (green on truth 9-70 ppm spots in nested
leave-one-family-out at 1 kg/h: D1 6, D2 5, D1w 5, D2w 6 vs 3.0's 2; limit 4). Diagnosis: m9 sized on a pool that mixes
townhouse and detached families came out low in some folds (D1: AH-C fold 47.8, DH-B 60.4, DH-C 61.0 vs 3.0's 67.8 and
the 3.0-baseline DH-C fold 70.6), so a few wind-shadow spots turned green. This retry changes **only how m9 is sized**.
**This is the one and only round-6 design. No other design may be tried. If it fails, no candidate ships and there are
no further designs.**

## Design D1s (fixed)
- **Model = round 5's D1, unchanged:** the 30 features of 3.0 computed with the v5 shared-wall rule (walls flagged
  isShared are not outside walls; FEATURE_SPEC v5), no new feature, townhouse rows weight 1, same training data
  (6 detached houses DH-A_(1), DH-A_(2), DH-B_(1), DH-B_(2), DH-C_(1), MH-A_(1) + AH-A_(1), AH-A_(2), AH-C_(1),
  AH-C_(2); table /tmp/r5/data/rooms_r5_train.parquet, all merge ids), same recipe (3.0's: target
  log10(y_peak_ppm + 0.05), depth 8, lr 0.03, mcw 1, subsample 1, colsample 0.6, lambda 3, 377 trees, hist, squared
  error, 3.0 monotone constraints, nthread 4, seed 0, float32 inputs). No hyperparameter search.
- **Development models are re-used, not refitted:** the 15 inner pair models and 6 outer models of the nested
  leave-one-family-out are exactly round 5's D1 models (same data, recipe, seed); they are loaded from round 5's cache
  (/tmp/r5/cache/D1_pair_*.json, D1_outer_*.json). Check before use: one pair model is refitted from scratch and must
  give the same predictions (max |difference| <= 1e-6 log10). Fold feature ranges / range blocks: as round 5 D1
  (ranges from the 5 training families, 3.0's range_policy sides). Predictions are recomputed from the models.
- **The only change - STRATIFIED m9 sizing.** Wherever m9 is sized:
  - each outer fold: from the inner leave-one-family-out predictions on its 5 training families (merge 0);
  - the final model: from the pooled 6-family leave-one-family-out (outer) predictions (merge 0);
  the alpha-0.001 multiplier is computed **separately** on the detached-family spots (DH-A, DH-B, DH-C, MH-A) and on
  the townhouse-family spots (AH-A, AH-C) present in that pool, each with exactly round 5's procedure (`calib_m`: upper
  truth = worst room y_peak_ppm_upper x q, sweep distance_m >= 6.1 m, spots with truth x q >= 9 ppm, k = floor(0.001 n)
  misses allowed), and **m9 = the LARGER of the two**. Done per generator size as in round 5: q = 1 (key "1") and
  q = 0.15 (key "0.15"); 3 kg/h uses the larger of the two m9 values (as the app). If a stratum has no calibration spot
  its multiplier is not defined and the other stratum's is used (not expected to happen).
  Final: x1.0001, rounded to 3 decimals (as ship.py / round 5). m70 (legacy, decides nothing): sized as in round 5
  (pooled, not stratified), for continuity only.

## App rule (red k = 3), for 5.1 and 3.0 alike (unchanged from round 5)
worst = max over rooms of the model's middle estimate x q. RED if d_app < 0.9144 m or worst x 3 >= 9 ppm. GREEN if not
RED, d_app >= 6.1 m, worst x m9 < 9, wind <= 10 m/s and no room out of range on a range_policy block side (tolerance
1e-4 x range). YELLOW otherwise. d_app = f_gen_dist_house_m. Truth = worst room of y_peak_ppm_upper x q.

## Comparisons with 3.0 (unchanged from round 5; same spot predictions re-used)
- Development 3.0 baseline: detached families = 3.0 recipe (v4 features, detached rows only) in nested
  leave-one-family-out over the 4 detached families (round 5's lofo_base30det; its m9 pools contain only detached
  spots, so stratification would not change it); AH-A, AH-C = shipped 3.0 (v4-rule features, shipped m9 67.774 /
  132.271, shipped ranges) on the same spots (round 5's ship30_AHAC).
- AH-B: shipped 3.0 on the v4-rule AH-B table, as round 5.

## SHIP CRITERIA (exactly round 5's; all must hold; 5.1 vs 3.0, same k = 3 rule, same spots)
- **(a)** 0 GREEN on truth >= 70 ppm spots at 0.15, 1 and 3 kg/h: development (pooled 6 families) and AH-B; merge 0
  and all merged versions.
- **(b)** Share of truth >= 70 ppm spots shown YELLOW not worse than 3.0's at each of 0.15 / 1 / 3 kg/h, merge 0:
  (i) detached development families pooled vs the 3.0 baseline; (ii) AH-B vs shipped 3.0. Tolerance: 5.1 share <=
  3.0 share + max(0.3 percentage points, 2 spots / n).
- **(c)** GREEN on truth >= 9 ppm spots: 5.1 count <= 3.0 count + 2 at each of 0.15 / 1 / 3 kg/h, merge 0, in
  development (pooled 6 families) and on AH-B separately.
- **(d)** Core ML parity passes (export_coreml.py custom builder: 0 leaf mismatches, max |difference| < 1e-4 log10 on
  >= 10,000 rows) and parity_cases.json refilled with the candidate.
Decision: ship (write candidate_5.1/) only if (a), (b)(i), (c) hold in development AND (a), (b)(ii), (c) hold on AH-B
AND (d) holds.

## Held-out AH-B (honesty)
AH-B (AH-B_(1), AH-B_(2), front/back sweep) is scored **once**, at the end, with the final D1s model (and shipped
3.0), for the record and for the AH-B parts of (a)-(c). **It is no longer a clean test:** AH-B was scored before by
model 3.0 (frozen-house test), the 4.0 candidate (round 4) and the round-5 D2 record model (round 5, on this same
front/back sweep), and round 6's design was chosen after seeing round 5's results. It was never used for training,
m9, ranges or any rule. No development script loads AH-B rows (asserted). The ship decision rests on the development
criteria plus AH-B (a)-(c) holding.

## Final model (fixed procedure)
Fit D1 on all 6 training families (10 houses; fresh fit + refit determinism check). m9 stratified as above from the
pooled D1s outer predictions. feature_ranges = min/max over all training rows (float64); range_policy sides = 3.0's
(30 features, no new feature). The final model is trained and AH-B scored whether or not development passes (record).
Nothing is changed after AH-B is scored. If all criteria hold: write model/validation/round6/candidate_5.1/
(genspot_xgb.json; feature_order.json version "5.1 candidate" with decision incl. app_rule k = 3, m9, ranges,
range_policy, note that features follow FEATURE_SPEC v5 with 30 features; GenSpotCO.mlmodel via export_coreml.py with
parity passing; parity_cases.json with modelOutputs and app-rule levels at 0.15 / 1 / 3 kg/h incl. townhouse cases with
isShared walls). Shipped files in model/ (genspot_xgb.json, feature_order.json, GenSpotCO.mlmodel, parity files) and
ios/ are not touched in any case.

## Reported, decides nothing
Cost: GREEN share of truly < 9 ppm spots vs 3.0 and vs round 5 D1 (dev pooled / detached / townhouse, AH-B), at 0.15 /
1 / 3 kg/h; fold m9 (pooled-round-5 vs stratified); per-family tables; 20 ft rule.
Pre-registration written: Fri Dec 18 04:25:46 UTC 2026
