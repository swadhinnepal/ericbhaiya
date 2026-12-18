# Round 4 (model 4.0): pre-registration

Written **before any round-4 model was trained** (no XGBoost fit, no round-4 prediction exists). Timestamp at the end
(`date -u` at writing). File written to /tmp/r4/out first, then copied to `model/validation/round4/`.

## What round 4 is
Retrain the same model recipe (30 features, log10 target, round-1/3 hyperparameters, monotone constraints, all from
`model/feature_order.json` of 3.0) on more NIST house designs: the 6 v4 training houses **plus 4 of the 6 NIST
attached houses (townhouses)**. The 30 features do not change (the Swift app ports them exactly).

## Held-out final-test family: **AH-B** (AH-B_(1) and AH-B_(2))
- Kept out of ALL round-4 training, tuning, margin (m9/m70), range and rule decisions. Its rows are not loaded by any
  development script (scripts filter it out on load and assert it is absent).
- Why AH-A or AH-B, not AH-C: AH-C_(1) is the only 3-storey design. Under 3.0 it is entirely range-blocked from GREEN
  (`f_house_height_m`, `f_room_floor_z_m` above the training max). Putting AH-C in training lets 3-storey homes stop
  being range-blocked; holding it out would only re-measure a blocked house.
- Why AH-B rather than AH-A: on substance the two are equivalent for this purpose (both are 1-2 storey units with
  E/W party walls, within the training ranges under 3.0). Because I have **already seen model 3.0's frozen results**
  on all six AH houses (pooled tables, and that the two dangerous GREEN calls were on AH-A_(1) and AH-C_(2)), I did not
  choose on those results: the choice was a pre-declared deterministic draw,
  `random.Random(20261218).choice(['AH-A', 'AH-B'])` -> `AH-B`. It is also the harder test of a known weakness:
  both AH-B units have an attached garage (garage, 1st, attic / garage, 1st, 2nd, attic), and attached-garage spots
  are the model's known blind spot (DH-B misses).
- **Honesty note:** every AH house, AH-B included, was already scored once by model 3.0 in the frozen-house test
  (`validation/frozen_house/`, 17 Dec 19:35-19:42 UTC). No model, margin, range or rule decision was made from that run.
  AH-B is therefore "never trained on, tuned on or used for any decision", not "never looked at".

## Training data (fixed)
- `data/features/rooms_v4.parquet` (sha256 edfe8f27...e9a2c): all rows of DH-A_(1), DH-A_(2), DH-B_(1), DH-B_(2),
  DH-C_(1), MH-A_(1) (50,000 cases, 1,152,807 rows, all merge_ids).
- `model/validation/frozen_house/data/rooms_frozen_ah.parquet` (sha256 dc90deab...b7a8): all rows (all 10,000 cases
  each, all merge_ids) of AH-A_(1), AH-A_(2), AH-C_(1), AH-C_(2). Same 52 columns, same types (checked), same
  pipeline code (byte-identical copy, spot-checked to reproduce v4 cases exactly), same label definitions
  (y_peak_ppm = central plume CONTAM peak, y_peak_ppm_upper = max(central, cautious)). AH case_ids overlap v4 ids,
  so AH case ids are offset by +1,000,000 in all round-4 tables. All 10,000 cases per house are used (no subsample;
  townhouses then make up ~40 % of training cases; stated, not tuned).
- Party walls: in CONTAM (NIST's files, unmodified) party walls have no flow paths (airtight, adiabatic); in the
  features they count as outside walls, because the app (`features.app_ext_walls` == `RoomFeatures.extWallPieces`)
  cannot tell a party wall from an outside wall in a scan. Kept as is; this is what the app computes.
- Design families: DH-A, DH-B, DH-C, MH-A, AH-A, AH-C in training (6 families, 10 houses); AH-B held out.

## Recipe (unchanged from 3.0)
Features, order, target (log10(y_peak_ppm + 0.05)), hyperparameters (depth 8, lr 0.03, mcw 1, subsample 1,
colsample 0.6, lambda 3, 377 trees, hist, squared error), monotone constraints, nthread 4, seed 0, float32 inputs.
No hyperparameter search.

## Development check (training families only)
Nested leave-one-FAMILY-out over the 6 training families (siblings held out together), code adapted from
`validation/round3_v4/revalidation_dec17/blind/src/` (houses -> families): 15 pair models (all but 2 families) give
inner predictions; for each outer family m9 is sized on the inner predictions of the 5 other families only (alpha
0.001, upper truth, distance_m >= 6.1, merge_id 0, as blind/src), ranges from the 5 training families only (all
merge ids), range-policy sides as in 3.0. Reported: confusion tables (truth band x RED/YELLOW/GREEN, 1 and 0.15 kg/h,
merge 0 and all merges), per family, accuracy, 20 ft rule, compared with model 3.0's hidden-house numbers
(revalidation_dec17 LOHO, family_out.md, and the frozen results for the AH training houses).

## Final model and its decision values (fixed procedure)
- Train on all 10 training houses.
- m9 (q = 1 and 0.15 kg/h) from the pooled leave-one-family-out predictions (each training family predicted by the
  5-family outer model), alpha 0.001, upper truth, distance_m >= 6.1, merge_id 0. m70 sized the same way (alpha70
  0.001, upper truth, spots >= 70 ppm) only for continuity; it decides nothing.
- feature_ranges = min/max over all training rows (all merge ids). range_policy sides unchanged from 3.0 unless the
  data clearly says otherwise (any change will be stated with evidence, and made before the held-out scoring).

## Held-out scoring (done ONCE, with the shipped-to-be model and rule)
Rule (the app's current three-level rule, same as `validation/frozen_house/PREREGISTRATION.md`):
- RED if d < 0.9144 m or worst x q >= 9 ppm (current red rule).
- GREEN if not RED and d >= 6.1 m and worst x q x m9 < 9 and wind <= 10 m/s and no room has a feature outside the new
  feature_ranges on a block_lower side (tolerance 1e-4 x range). m9 = the new round-4 values.
- YELLOW otherwise. d (primary) = f_gen_dist_house_m (app distance to the outline); secondary = distance_m.
- Truth = worst room of y_peak_ppm_upper x q; q = 1 and 0.15 kg/h; merge_id 0 and all merge ids.
- **Red rule may change.** A "red sooner" rule is being decided in parallel (tradeoff table in
  `model/validation/red_sooner/`). I will score both the current red rule (above) and the final chosen red rule. The
  final chosen red rule must be written into `round4/FINAL_RULE.md` **before** the held-out family is scored. If no
  red-sooner decision exists at that moment, the final rule = the current rule, and any red-sooner candidates listed in
  that folder are scored only as secondary, descriptive rows (no decision may be made from them on AH-B).
  GREEN never depends on the red rule except that RED spots cannot be GREEN.

Metrics (same as frozen_house PREREGISTRATION):
1. Confusion table truth band (< 9, 9-70, >= 70) x RED/YELLOW/GREEN at 1 and 0.15 kg/h, merge_id 0 and all merges,
   pooled over AH-B_(1) + AH-B_(2) and per house.
2. **Primary: number of truth >= 70 ppm spots called GREEN.** Also >= 9 ppm spots called GREEN (each listed).
3. Share of truth < 9 ppm spots called GREEN (usefulness).
4. 20 ft rule (d >= 6.1 m = OK) on the same spots.
5. Accuracy at 1 kg/h, merge 0: per room and per spot (worst room) median / p90 error factor, RMSE log10(ppm+0.05),
   Spearman, central and upper truth.
6. Range-policy blocks (share of d >= 6.1, not-RED spots blocked, by feature).
7. Same spots under model 3.0 (from `validation/frozen_house/spot_predictions.parquet`, AH-B rows) and the 20 ft rule.

Pass statement fixed in advance: the safety claim holds on AH-B if **0 truth >= 70 ppm spots are GREEN** at both
generator sizes (merge_id 0 and all merges). Any >= 9 ppm GREEN is reported with details.

**Ship gate (fixed in advance):** 4.0 replaces 3.0 only if (a) the leave-one-family-out development shows 0 GREEN at
>= 70 ppm at both sizes (merge 0 and all merges) and (b) the held-out AH-B test passes the statement above. If either
fails, 3.0 stays shipped and the round-4 files are kept in `round4/` only. No change to the model, margins, ranges or
rule after seeing AH-B. The 6 original houses are re-scored frozen-style with the final model only as an in-sample
sanity check (not a test).

Inputs at writing: model 3.0 genspot_xgb.json e52ba5b2...cdc, feature_order.json 42f89e68...94bc, GenSpotCO.mlmodel
c7824f92...5c0, three_level_rule.md 10279b9b...45d1, frozen spot_predictions.parquet 79116ffc...9144.
Pre-registration written: Thu Dec 17 22:47:48 UTC 2026

---
## AMENDMENT 1 (written after the development check, BEFORE any round-4 prediction on AH-B)

**What the development check showed** (`DEV_LOFO.md`, `diag_weight.csv`; AH-B never loaded):
- The pre-registered GREEN gate (a) passes: 0 GREEN at >= 70 ppm in every family, both sizes, merge 0 and all merges.
- But adding the townhouse rows makes the model predict **lower** CO for the **detached** houses. On the 4 detached
  families (same spots, same procedure, only the weight of the AH rows changed; w = 0 reproduces the 3.0 family-out
  numbers exactly: DH-A 98.6 %, DH-B 93.8 %), the share of >= 70 ppm spots called RED at 1 kg/h falls from
  **96.7 % (w = 0) to 93.0 % (w = 0.25) to 90.1 % (w = 1, the pre-registered recipe)**; YELLOW among those dangerous
  spots goes 304 -> 651 -> 919 of 9,305. Worst-room bias grows by about x1.3-x1.6 too low (DH-A +0.06 -> +0.22 log10).
  It does not buy anything on the unseen townhouse families either (AH-A RED 96.4 % vs 3.0's 97.2 % frozen; AH-C 94.6 %
  vs 95.4 %; GREEN share of truly low spots about the same).
- Most likely cause: NIST's party walls have no air paths, but the features count them as outside walls (as the app
  must), so townhouse rows teach "same features, less CO", which pulls the detached predictions down. The 30 features
  cannot tell the two apart, so this is not fixable inside the brief (no feature change).

**Decision (fixed now, before AH-B is scored):**
1. Added ship gate (c): 4.0 must not lower the >= 70 ppm RED share on the detached families below the same procedure
   without townhouse rows by more than 1 point. The pre-registered 4.0 fails it (90.1 % vs 96.7 %). **So model 3.0
   stays shipped; 4.0 is NOT copied into model/.** The 4.0 candidate (trained exactly as pre-registered) is built,
   exported and parity-checked in `round4/candidate_4.0/` so the decision can be revisited, but nothing in model/ changes.
2. The held-out AH-B test is still run once, exactly as pre-registered, with the 4.0 candidate, for the record (it
   tells whether training on townhouses helps on an unseen townhouse). Its result cannot change decision 1.
3. Red rule: `model/validation/red_sooner/` holds a tradeoff table only (no decision file) at 23:00 UTC. The final rule
   for the AH-B scoring is therefore the current rule (RED if d < 0.9144 m or worst >= 9 ppm); red-sooner options
   b k = 1.5 / 2 / 3, d D_red = 1.5 / 3 m and e (d < 6.1 m and wind <= 3 m/s) are scored as secondary, descriptive rows.
Amendment 1 written: Thu Dec 17 23:02:49 UTC 2026
