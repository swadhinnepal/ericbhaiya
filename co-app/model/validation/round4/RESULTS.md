# Round 4 (model 4.0 candidate): more NIST house designs - results

Run 17 Dec 2026, 22:45-23:15 UTC. Pre-registration: `PREREGISTRATION.md` (22:47 UTC, before any fit) and its
**Amendment 1** (23:02 UTC, after the development check, before any prediction on the held-out family).

## Verdict (plain)
**Model 4.0 is not shipped. The app keeps model 3.0** (`model/` is unchanged; 3.0 is also archived in
`model/validation/round3_v4/shipped_3.0/`). The 4.0 candidate is built, exported (Core ML parity passes) and
kept in `candidate_4.0/` in case the decision is revisited.

Why: adding the 4 townhouses kept the GREEN ("Lower risk") safety record (0 dangerous spots green, in development
and on the held-out townhouse family) but made the model predict **lower** CO, so more truly dangerous spots
(>= 70 ppm) get the yellow "Warning" instead of red "High risk":
- detached houses (development, never-seen families): 3.3 % -> **9.9 %** yellow (304 -> 919 of 9,305 spots);
- the held-out townhouse family AH-B: 2.0 % (model 3.0) -> **6.3 %** (4.0) yellow (59 -> 183 of 2,892).

It bought very little in return: about +1.5 points more GREEN on truly low spots (AH-B 21.3 % -> 22.8 %) and
3-storey homes would no longer be range-blocked from GREEN. The likely cause is built into the data: NIST's
townhouse party walls have no air paths in CONTAM, but the features (like the app) count them as outside walls,
so the townhouse rows teach "same features, less CO". The 30 features cannot tell the two cases apart, so this
cannot be fixed without a new input (for example "attached house: yes / no").

## What was done
- **Held-out family: AH-B** (AH-B_(1), AH-B_(2)), chosen by a pre-declared draw between AH-A and AH-B (AH-C kept
  in training so 3-storey homes are covered). Honesty note: model 3.0 had already scored all 6 AH houses once
  (frozen-house test, 17 Dec) with no decision made from it.
- **Training data**: rooms_v4 (6 houses, 50,000 cases) + AH-A_(1), AH-A_(2), AH-C_(1), AH-C_(2) (40,000 cases, from
  the frozen-house sweep, same v4 code and columns; schema and label definitions checked identical; AH case ids
  +1,000,000). 2,025,443 rows, 90,000 cases, 10 houses, 6 design families. Same recipe as 3.0 (30 features,
  log10 target, hyperparameters, monotone constraints). Party walls: no flow paths in CONTAM, counted as outside
  walls in the features (checked on AH-A_(2) E/W and AH-C_(2) N/S): kept, as the app cannot tell them apart.
- **Development check**: nested leave-one-FAMILY-out (siblings together), 21 fits; m9 per fold from inner
  leave-one-family-out on the training families only (alpha 0.001, upper truth, >= 6.1 m), ranges per fold from
  the training families, 3.0 range-policy sides.
- **Final candidate**: fit on all 10 houses; m9 / m70 from the pooled leave-one-family-out predictions; ranges from
  all training rows; then AH-B scored once.

## 1. Development (nested leave-one-family-out, rooms as CONTAM has them, upper truth)
Rule: RED if < 0.9144 m or worst >= 9 ppm; GREEN if >= 6.1 m, worst x m9 < 9, wind <= 10, range policy passes.

| truth (worst room), 1 kg/h | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| < 9 ppm | 53,617 | 8.9 % | 70.8 % | 20.3 % |
| 9-70 ppm | 21,397 | 45.6 % | 54.4 % | 3 spots |
| >= 70 ppm | 14,986 | 92.2 % | 7.8 % | **0** |

0.15 kg/h: >= 70 ppm 78.0 % / 22.0 % / **0** (of 1,008); 1 green spot >= 9 ppm (9.9 ppm, AH-A_(2)); 19.0 % of
low spots green. All merged versions (343,648): 0 green >= 70 at both sizes; 16 (1 kg/h) and 4 (0.15) green
spots at 9.9-24 ppm, all 6.5-8.6 m from the house (the known wind-shadow case). 20 ft rule: 547 spots >= 70 ppm "OK".

Per family (1 kg/h, merge 0), with the same procedure without the townhouse rows (= model 3.0's recipe):

| held-out family | >= 70 ppm RED, round 4 | same, no townhouse rows | green >= 9 | low spots green | fold m9 |
|---|---|---|---|---|---|
| DH-A | 93.1 % | 98.6 % | 0 | 26.2 % | 66.5 |
| DH-B | 86.1 % | 93.8 % | 1 | 15.1 % | 56.0 |
| DH-C | 94.3 % | 98.7 % | 1 | 25.9 % | 66.0 |
| MH-A | 88.2 % | 97.1 % | 0 | 28.4 % | 56.2 |
| AH-A | 96.4 % | (3.0 frozen: 97.2 %) | 0 | 25.5 % | 73.2 |
| AH-C | 94.6 % | (3.0 frozen: 95.4 %) | 1 | 9.4 % | 60.2 |

Dose-response (`diag_weight.csv`): townhouse rows at weight 0 / 0.25 / 1 -> detached >= 70 ppm RED 96.7 / 93.0 /
90.1 %. Accuracy on detached worst rooms gets worse too (DH-A median error x1.96 -> x2.41, DH-B x2.41 -> x2.96,
same spots), with the model now too low (bias +0.22 log10 on DH-A). On the townhouse families accuracy improves
only slightly (AH-A p90 x14.1 -> x12.3; AH-C x18.0 -> x15.8).

## 2. Held-out test: AH-B, scored once (rooms as CONTAM has them, 20,000 spots, upper truth)
Final rule = the current app rule (no red-sooner decision existed at 23:04 UTC; `FINAL_RULE.md`).

| truth (worst room), 1 kg/h | n | 4.0: RED / YELLOW / GREEN | 3.0 (shipped): RED / YELLOW / GREEN | 20 ft rule "OK" |
|---|---|---|---|---|
| < 9 ppm | 13,142 | 14.6 % / 62.6 % / **22.8 %** | 19.6 % / 59.1 % / 21.3 % | 51.4 % |
| 9-70 ppm | 3,966 | 50.7 % / 49.3 % / **0** | 60.6 % / 39.4 % / 0 | 673 |
| >= 70 ppm | 2,892 | 93.7 % / 6.3 % / **0** | 98.0 % / 2.0 % / 0 | **82** |

| truth, 0.15 kg/h | n | 4.0 | 3.0 | 20 ft rule "OK" |
|---|---|---|---|---|
| < 9 ppm | 16,843 | 7.3 / 70.8 / 21.9 % | 11.9 / 66.2 / 21.9 % | 44.0 % |
| 9-70 ppm | 2,872 | 53.6 / 46.4 / **0** | 69.1 / 30.9 / 0 | 101 |
| >= 70 ppm | 285 | 83.5 / 16.5 / **0** | 97.9 / 2.1 / 0 | 0 |

- **Pre-registered pass statement met:** 0 green at >= 70 ppm (and 0 at >= 9 ppm) at both sizes, merge 0 and all
  76,512 merged versions. Per house: AH-B_(1) 0 / AH-B_(2) 0. Range policy blocked nothing on AH-B.
- Accuracy (1 kg/h): rooms median x2.43 both; p90 x18.2 (4.0) vs x23.6 (3.0); bias -0.12 vs -0.26 log10 (3.0
  over-predicts these townhouses, which made it more cautious). Worst room per spot: Spearman 0.80 vs 0.78.
- Red-rule options (descriptive only, `HELDOUT_AHB.md`): with the suggested "red sooner" k = 2 (worst >= 4.5 ppm),
  4.0 would call 98.1 % of >= 70 ppm spots red on AH-B (3.0 with the current rule: 98.0 %).
- In-sample sanity on the 6 original houses (training data, not a test): >= 70 ppm 96.4 % red, 0 green; 0 green >= 9.

## 3. The 4.0 candidate (NOT shipped), for reference
`candidate_4.0/`: genspot_xgb.json (sha256 9e53ece4...), feature_order.json (model_version "4.0 candidate",
decision.shipped false), GenSpotCO.mlmodel (custom builder; parity 0 leaf mismatches / 4.8e-6 log10 on 10,000
rows), parity_rows.csv, parity_cases.json (refilled with fill_parity.py), SHA256SUMS.txt. Determinism: a refit gives
identical predictions (max difference 0.0, `det_check.log`). Train RMSE log10 0.587 (3.0: 0.502 on its 6 houses).
- m9: **60.676** (1 kg/h), **170.37** (0.15 kg/h) (3.0: 67.774 / 132.271). m70 (legacy) 115.305 / 157.376.
  Note: the app uses the largest m9 for every size other than 1 kg/h, so the default 3 kg/h would use 170.37.
- feature_ranges changed: f_house_height_m max 5.85 -> 8.78 m, f_room_floor_z_m max 2.93 -> 5.85 m (3-storey
  homes in range), f_room_area_m2 min 1.37 -> 0.91, f_room_volume_m3 min 3.09 -> 2.03, f_gen_dist_house_m /
  f_gen_dist_room_m min 0.90 -> 0.52 m, plume feature maxima up (e.g. f_plume_room_max_ppm 5,173 -> 8,556).
  range_policy sides unchanged (no evidence to change them); tolerance 1e-4.
- If adopted, the Swift tests that hard-code 67.774 / 132.271 (CoreMLParityTests, DecisionRuleTests) need the new values.

## Limits
Simulations only (NIST CONTAM + the same plume model), not measurements. Townhouses only for the held-out test.
The detached-house regression is measured on 4 families (DH-A, DH-B, DH-C, MH-A). The townhouse/detached mismatch is
our best explanation, not proven room by room.

## For the app's built-in validation notes (3-4 sentences)
> We also tried training the model on four more NIST house designs (townhouses) and tested it on a fifth design
> family it had never seen. It still never rated a spot with 70 ppm or more as "Lower risk", but it rated more of
> those dangerous spots "Warning" instead of "High risk" (6 % vs 2 % on the new townhouses, 10 % vs 3 % on detached
> houses), because walls shared with a neighbour let no air through and the app cannot tell them from outside walls.
> So the app keeps the earlier model. These are computer simulations, not measurements; always use a CO alarm.

## Files
PREREGISTRATION.md (+ Amendment 1), FINAL_RULE.md/.json, DEV_LOFO.md, dev_lofo_results.json, lofo_fold_info.json,
diag_weight.csv, HELDOUT_AHB.md, heldout_results.json, heldout_inputs_sha256.txt, train_table.json, STATUS.md,
data/ (lofo_spot_predictions.parquet, heldout_spot_predictions.parquet, sanity_v4_houses_in_sample.json),
scripts/ (build_train, common, run_lofo, report_lofo, diag_weight, train_final, ranges_f64, build_ship,
score_heldout, report_heldout, sanity_v4_houses, det_check), candidate_4.0/.
Re-run: `/tmp/venv/bin/python -I scripts/<name>.py` in that order (paths inside point to /tmp/r4; copy the two
input tables there first; ~10 min on 4 cores).
