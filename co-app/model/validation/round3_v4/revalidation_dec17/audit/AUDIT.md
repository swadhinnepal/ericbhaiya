# GenSpot held-out test: leakage audit (2026-12-17)

What was checked: the round-3 nested leave-one-house-out (LOHO) test of GenSpot, and the three claims quoted in the PDF.
The shared folder was only read. All scratch files are in `/tmp/audit/`:
- `scripts/recompute.py`: my own recomputation of fold margins, range blocks, app answers, claim 2, claim 3 and alpha sensitivity
- `scripts/extra.py`: policy vs no policy, distance baselines tuned with matched alpha, and the 20 m cap
- `scripts/refit.py`: retrains folds with the project code and compares them with the saved predictions
- Outputs: `recompute.json`, `extra.json` and `refit.json`

## Verdict on the claims

| Claim | Result | My numbers |
|---|---|---|
| (1) Nested LOHO: the held-out house is never used in fitting, early stopping, hyperparameters, ranges or m9/m70 | **Holds for every quantity computed inside a fold. The test is still a development score, not a pristine test** (see risks R1–R4) | The outer and pair refits match the saved predictions bit for bit. Margins and range blocks match exactly (details below). |
| (2) 1 kg/h, upper truth, >=70 ppm: 97.2 % red / 2.8 % yellow / 0 green; 0 of 9,305 green vs 362 OK by the 20 ft rule | **Reproduced exactly** | 9,305 spots >=70: red 97.15 %, yellow 2.85 %, green 0. 20 ft rule (6.096 m as in an.py): 362 OK. At the app's 6.1 m: 361. Rest of the table also matches: <9 is 3.2/79.5/17.3 %; 9–70 is 52.6/47.4/0.008 % (1 spot); 0.15 kg/h >=70 is 91.7/8.3/0 (n = 496); share of all spots red 33.7, yellow 56.7, green 9.5 %; 0 green within 20 ft. Every merged version, central truth: 97.6 % red, 0 green. |
| (3) Green finds 4,761 truly low spots vs 924 for a LOHO-tuned distance cut, both at 0 misses at 9 ppm (~5x) | **The numbers reproduce exactly (4,761 / 924 = 5.15x). loho.py tunes each cut on the other 5 houses only. The "~5x" depends on how the comparison is set up** (R5) | Green: 4,761 low, 1 >=9, 0 >=70. LOHO distance: 924 low, 1 >=9, 0 >=70. The cuts were 18.92 m in 5 folds and 18.67 m in the DH-B_(2) fold. |

## (a) Trace: what each model trains on

- **Outer models** (`r3_nested.py` → `calibrate.pair_predictions`):
  - Held-out house h: train on `base_house != h` rows. That is all rows of the other 5 houses: every stretched/leak variant (`variant` m0_r0_sx.._sy.._c..) and every merge level (merge_id 0–3).
  - Grouping is by `base_house`. No `case_id` spans two base houses. All variants are m0_r0, so there are no mirrored or rotated copies, and every augmented row carries its parent's `base_house`.
  - Fixed `FIXED_PARAMS` and `N_TREES = 377`. No early stopping and no eval_set.
- **Pair models**: they train without h and k. Column `wo_h` on house k rows is predicted by the model trained on the other 4 houses.
  - Verified in the saved file: the `wo_<own house>` column is NaN on all of that house's rows and filled everywhere else.
- **Empirical refit** (`refit.py`, the project code on rooms_v4):
  - Outer without MH-A, compared with the saved `outer` on MH-A: max |diff| = 0.0 (bit-identical). RMSE log10 0.681.
  - Pair model without MH-A and DH-A_(1), compared with the saved `wo_MH-A` on DH-A_(1): max |diff| = 0.0.
  - Counterfactual "leaky" model trained on all 6 houses: RMSE on MH-A 0.509, and it differs from the saved predictions by 0.23 log10 on average. So the saved predictions are not from a model that saw the house.
- **m70/m9** (`calibrate.nested_eval`, `r3_eval.evaluate`):
  - For test house h, margins come from `p_wo_h` on spots of the other 5 houses. Those are predicted by pair models that saw neither h nor the calibration house.
  - Settings: truth y_peak_ppm_upper, pooled split-conformal, alpha = 0.001 for both lines. m9 uses only spots >= 6.1 m.
  - Calibration pools all 4 merge versions of the 5 houses.
  - My own implementation gives the saved fold margins to relative diff 0.0. For example, at 1 kg/h m70 ranges x89.4–x104.4 and m9 ranges x56.3–x82.6.
  - Recomputed answers equal `ans_1` and `ans_0.15` on all 190,204 spots: 0 mismatches.
- **Feature ranges** (`r3_eval.blocked_rows`): min/max over the other 5 houses' rows, tolerance 1e-4 × range, sides taken from range_policy.json. Recomputed from rooms_v4: 0 mismatches with `blk_policy`. `ans_policy_*` also has 0 mismatches.
- **Wind > 10 m/s rule**: no spot exceeds 10 m/s, so this rule has no effect on the test.
- **Hyperparameters**:
  - Round 1 (`validate.py`, rooms_v2) ran a properly nested random search (8 configs, inner LOHO over the 5 training houses). The same params won in all 6 folds (depth 8, lr 0.03, mcw 1, colsample 0.6, lambda 3). Per-fold tree counts were 301–500.
  - **N_TREES = 377 is not from a nested fold.** It comes from `train.py`: `gc.tune` over **all 6 houses**, with early stopping on each held-out house; trees = 1.1 × the median stop.
  - Round 3 `r3_hp.py` is an explicitly non-nested check on all 6 houses. It compared 4 configs and kept the round-1 settings even though one alternative was ~1 % better.
  - Possible effect: small. The 4 configs span 0.5757–0.5829 mean-house RMSE (±0.6 %), and the per-fold optimum was the same in all folds. Expected optimism is probably well under 1 % RMSE, and it is not measurable on the safety counts.

## (c) Leakage and optimistic-bias risks, ranked

| # | Risk | Severity | Evidence / size |
|---|---|---|---|
| R1 | **The range policy (which side of each feature blocks Lower) was designed after seeing LOHO wrong-Lower calls on these same 6 houses.** range_policy.py cites the v3 LOHO misses as reasons: the "more rooms than any training house" block cites DH-B_(2), the "room bigger than training" block cites DH-A_(2), and temp-diff cites v3 LOHO wrong Lowers. | **Medium-high** | With the policy, held-out DH-B_(2) and DH-C_(1) have **100 % of spots blocked** (0 green), so all 4,761 greens come from 4 houses. Without the policy: 3 green spots >=9 (1 in DH-A_(1), 2 in DH-C_(1)) and 6,999 green low spots; all versions 16 vs 7. **The "0 misses" headline partly depends on a rule fitted to earlier test failures.** The ranges themselves are computed per fold (clean). |
| R2 | **alpha = 0.001 and calibrating against the upper truth were chosen in round 2** from a sweep over 8 alphas × 2 margin procedures, scored on the same 6-house nested test. | **Medium** | The >=70 result is robust to alpha. The ">=9 green = 1" result and the 4,761 count are tuned numbers. See the alpha table below. |
| R3 | **The three-level red line (9 ppm on the central estimate) was chosen after seeing these held-out numbers.** three_level_rule.md says 35 and 70 ppm were also checked and 9 was kept for "best catch rate". | **Low-medium** | Selection among 3 options on the test. It affects only the red/yellow split (97.2 % red) and not green, so the "0 green" part is unaffected. |
| R4 | **There are only 4 independent house families.** DH-A_(1)/(2) and DH-B_(1)/(2) are different plans (8 vs 10 and 11 vs 15 rooms; unstretched volume 508 vs 1,084 and 461 vs 851 m3), so they are not duplicates. But each has a sibling of the same NIST archetype in training. | **Low-medium** | Unmerged RMSE log10: houses with a sibling score 0.524–0.550; houses without one score DH-C 0.622 and MH-A 0.692. That fits sibling help but does not prove it. A leave-family-out run would tell (not done). Also: every design decision over 3 rounds (features, f_house_n_rooms ablation, policy, alpha, rule) used the same 6 houses, so the LOHO numbers are a development score. |
| R5 | **The claim-3 baseline is framed favourably and is fragile.** (a) The distance cut is set by the single farthest >=9 ppm spot (18.92 m, DH-B_(2)), and the sweep caps distance at 20 m (`design_ranges` [0.9, 20]). So 924 is simply the count of low spots in the 18.9–20 m sliver: 895 unmerged spots lie beyond 18.92 m. (b) Heme is tuned at alpha 0.001, while distance is tuned for zero misses on the training houses. | **Medium (framing, not leakage)** | Same alpha procedure for distance (split-conformal on 5 houses): alpha 0.001 gives 4,107 low and 19 >=9 green; alpha 0.0005 gives 3,093 low and 12 >=9. Heme at alpha 0 gives 2,172 low and 0 >=9, which is **~2.4x** the 924 at fewer misses. So "~5x at the same test miss level (1 spot)" is literally true, but how large the ratio is depends on the 20 m sampling cap and on the alpha choice. |
| R6 | **N_TREES = 377 came from an all-6-house tune** (train.py, round 1, rooms_v2). r3_hp.py is a non-nested all-6 check. | **Low** | Params are identical across nested folds. Config spread is about ±0.6 % RMSE. |
| R7 | **Round-1 inner tuning used early stopping on the inner held-out house.** | **Negligible** | Inner level only, and the outer house is excluded. |
| R8 | **Small mismatches in what is scored.** The 20 ft rule in an.py uses 6.096 m and the app uses 6.1 m (362 vs 361 dangerous spots called OK). The "an opening leads outside" condition for green is not modelled in the eval. | **Negligible** | Both are conservative or immaterial. |

### Alpha sensitivity (R2)

1 kg/h, unmerged spots, upper truth, with the range policy.

| alpha | low spots green | >=9 spots green (all versions) | >=70 spots green |
|---|---|---|---|
| 0 | 2,172 | 0 (0) | 0 |
| 0.0005 | 4,495 | 1 (5) | 0 |
| **0.001** | **4,761** | **1 (7)** | 0 |
| 0.002 | 5,036 | 3 (12) | 0 |
| 0.005 | 5,745 | 8 (39) | 0 |
| 0.01 | 6,244 | 18 (73) | 0 |

**No direct leakage was found.** Inside a fold, the held-out house (with all its variants and merges) never enters fitting, early stopping, margins or ranges. I verified this in code and empirically.

The optimism comes from **design choices made by looking at LOHO results on the same 6 houses**: R1 (range policy), R2 (alpha) and R3 (red line), plus the small number of house families (R4). The >=70 ppm safety result (0 green; 97 % red) is robust to all of these. The "1 green >=9" and "4,761 green / ~5x" figures are not.

The honest fix is one of two:
- Report these figures as development scores.
- Freeze rule, alpha and policy, then test on new houses (or at least run a leave-family-out check).

Also show the sensitivity table above.
