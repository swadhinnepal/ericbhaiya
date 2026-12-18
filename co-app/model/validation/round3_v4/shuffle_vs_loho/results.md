# Shuffled split vs leave-one-house-out (LOHO): how much does a naive split flatter GenSpot's CO model?

Run 17 Dec 2026 by an AI agent (Claude). Recipe: model/feature_order.json (central target y_peak_ppm, log10(ppm+0.05), 377 trees, same hyperparameters and monotone constraints, nthread 4, seed 0). Data: data/features/rooms_v4.parquet, 1,152,807 room rows, 190,204 spots (case_id x merge_id), 50,000 merge-0 spots, 6 base houses. 1 kg/h only.

## What the docs claim

- docs/TRAINING_WALKTHROUGH.md, Q2 "Why leave-one-house-out instead of a random 80/20 split?": says a random split puts copies of the test house in training, "so the model recognises it and the score looks too good".
- docs/JUDGE_QA.md, Q7: same argument (a random split puts copies of the test house into training and the model recognises it).
- No video script file was found in co-app/ (top level, docs/, obsidian/); the claim above is the one the video repeats. Neither doc gives a number: until now the random split was never run.

## Schemes (all: 5 or 6 outer folds, every row predicted by a model that never trained on it)

- **A shuffled rows**: rows randomly in 5 folds, ignoring case and house (merged versions of one case and variants of one house land on both sides).
- **B shuffled cases**: 5 folds by case_id (all merge versions of a case together); houses mixed.
- **C LOHO**: 6 folds by base_house. Uses the blind rebuild's cached models; predictions match blind/spot_predictions.parquet exactly (max |diff| 0 in log10 over 190,204 spots).
- Margin m9 sized inside the training part only: A/B use 10 pair models (trained on 3 of 5 folds) predicting the other training folds, same construction as the blind 15 pair models; C uses the blind inner-LOHO m9. Same sizing rule as blind: at most 0.1 % of spots >= 6.1 m with upper truth >= 9 ppm left below 9 after x m9.
- Rule: RED if distance < 0.9144 m or worst predicted room >= 9 ppm; GREEN if distance >= 6.1 m and worst x m9 < 9 and wind <= 10 m/s; else YELLOW. **Range policy skipped in all three schemes** (so C's green counts differ slightly from the shipped validation, which applies it). Safety truth: y_peak_ppm_upper, merge_id 0 spots.

## 1. Accuracy (central truth)

| scheme | room RMSE log10 | room median factor | room p90 factor | room Spearman | spot Spearman | spot median factor |
|---|---|---|---|---|---|---|
| A shuffled rows | 0.506 | x1.76 | x7.19 | 0.894 | 0.920 | x1.80 |
| B shuffled cases | 0.532 | x1.81 | x7.92 | 0.883 | 0.911 | x1.84 |
| C leave-one-house-out | 0.569 | x1.88 | x8.97 | 0.867 | 0.901 | x1.89 |

Rooms = all 1,152,807 rows (all merge levels). Spots = 190,204 (case, merge) worst rooms. Factor = 10^|log10(pred+0.05) - log10(truth+0.05)|.

### Error vs truth level (rooms; median factor / p90 factor / median pred:truth)

| scheme | truth < 9 ppm | 9-70 ppm | >= 70 ppm |
|---|---|---|---|
| A shuffled rows | x1.65 / x6.7 / 1.11 | x2.14 / x8.8 / 0.55 | x1.98 / x8.3 / 0.57 |
| B shuffled cases | x1.69 / x7.3 / 1.11 | x2.21 / x9.9 / 0.54 | x2.05 / x9.3 / 0.55 |
| C leave-one-house-out | x1.75 / x8.3 / 1.14 | x2.36 / x10.8 / 0.52 | x2.11 / x10.7 / 0.55 |

### By house (room RMSE log10 / room p90 factor / room Spearman ; spot median factor)

| house | A shuffled rows | B shuffled cases | C leave-one-house-out |
|---|---|---|---|
| DH-A_(1) | 0.501 / x7.2 / 0.894 ; x1.70 | 0.519 / x7.7 / 0.886 ; x1.73 | 0.530 / x8.0 / 0.882 ; x1.73 |
| DH-A_(2) | 0.501 / x7.1 / 0.881 ; x1.83 | 0.523 / x7.8 / 0.871 ; x1.87 | 0.542 / x8.4 / 0.863 ; x1.89 |
| DH-B_(1) | 0.477 / x6.3 / 0.909 ; x1.78 | 0.501 / x6.9 / 0.899 ; x1.82 | 0.522 / x7.6 / 0.892 ; x1.86 |
| DH-B_(2) | 0.492 / x6.7 / 0.898 ; x1.99 | 0.517 / x7.4 / 0.887 ; x2.04 | 0.541 / x8.1 / 0.876 ; x2.22 |
| DH-C_(1) | 0.548 / x8.5 / 0.877 ; x1.95 | 0.585 / x9.8 / 0.860 ; x2.02 | 0.616 / x10.6 / 0.849 ; x1.88 |
| MH-A_(1) | 0.509 / x7.5 / 0.904 ; x1.59 | 0.532 / x8.2 / 0.896 ; x1.63 | 0.675 / x14.8 / 0.830 ; x1.84 |

## 2. Margin each scheme says is needed

| scheme | m9 per outer fold (sized inside training only) | m9 from the scheme's own pooled out-of-fold predictions |
|---|---|---|
| A shuffled rows | 42.7, 39.1, 54.4, 43.1, 41.1 | 40.7 |
| B shuffled cases | 45.0, 60.5, 57.4, 57.6, 57.9 | 66.4 |
| C leave-one-house-out | 56.5, 61.4, 61.2, 69.3, 47.5, 92.9 | 72.3 |

Shipping app m9 at 1 kg/h: 67.774 (from the round-3 LOHO).

## 3. Safety, each scheme scored on its own test folds (merge-0 spots, upper truth, 1 kg/h)

| scheme | GREEN | RED | YELLOW | GREEN with truth >= 70 | GREEN with truth >= 9 | GREEN with truth < 9 (share of all < 9) |
|---|---|---|---|---|---|---|
| A shuffled rows | 7464 | 16884 | 25652 | 0 | 1 | 7463 (27.1 %) |
| B shuffled cases | 7405 | 16759 | 25836 | 0 | 5 | 7400 (26.9 %) |
| C leave-one-house-out | 7061 | 16975 | 25964 | 0 | 3 | 7058 (25.7 %) |

Of 50,000 spots: 9305 have upper truth >= 70 ppm, 22505 >= 9 ppm, 27495 < 9 ppm. 2,967 spots are >= 6.1 m away with truth >= 9 (the only ones that can become wrong GREENs); 0.1 % of that is about 3.

## 4. Key test: a shuffled-split-sized margin applied to houses the model never saw (LOHO predictions)

| m9 used on LOHO predictions | m9 | GREEN | GREEN with truth >= 70 | GREEN with truth >= 9 (rate of 2,967) | GREEN with truth < 9 |
|---|---|---|---|---|---|
| A shuffled rows, pooled | 40.7 | 7954 | 0 | 9 (0.30 %) | 7945 |
| A shuffled rows, median fold | 42.7 | 7834 | 0 | 7 (0.24 %) | 7827 |
| A shuffled rows, largest fold | 54.4 | 7336 | 0 | 5 (0.17 %) | 7331 |
| B shuffled cases, pooled | 66.4 | 6978 | 0 | 3 (0.10 %) | 6975 |
| B shuffled cases, median fold | 57.6 | 7238 | 0 | 4 (0.13 %) | 7234 |
| B shuffled cases, largest fold | 60.5 | 7147 | 0 | 3 (0.10 %) | 7144 |
| C LOHO, pooled | 72.3 | 6813 | 0 | 2 (0.07 %) | 6811 |
| C LOHO, median fold | 61.3 | 7119 | 0 | 3 (0.10 %) | 7116 |
| C LOHO, largest fold | 92.9 | 6339 | 0 | 0 (0.00 %) | 6339 |
| shipping app value | 67.8 | 6941 | 0 | 3 (0.10 %) | 6938 |
| C LOHO, nested per fold (honest) | per fold | 7061 | 0 | 3 (0.10 %) | 7058 |

Wrong GREENs with the A-sized margin, by house: DH-A_(1) 1, DH-A_(2) 3, DH-B_(1) 0, DH-B_(2) 3, DH-C_(1) 2, MH-A_(1) 0. Worst one: DH-B_(2), 6.8 m, upper truth 24.1 ppm, predicted 0.16 ppm. All 9 are 9-25 ppm; none >= 70.

## Verdict

The video's story is supported in direction but the effect is modest: a shuffled row split makes the model look about 10 % more accurate (RMSE 0.506 vs 0.569 log10, typical error x1.76 vs x1.88, Spearman 0.894 vs 0.867) and, more importantly, says a safety margin of about x41 is enough (and on its own shuffled test that margin looks fine: 1 wrong green), when hidden houses need about x68-72 (app ships x67.8; pooled LOHO x72.3). Using that shuffled-split margin on houses the model never trained on calls 9 spots that reach 9 ppm "Lower risk" instead of 3 (0.30 % vs the 0.10 % target, out of 2,967 at-risk spots >= 20 ft), none of them >= 70 ppm; a split that keeps each case together (B) recovers most of the gap (m9 66, 3 wrong greens), so most of the leak comes from merged copies of the same simulation, not only from the house. The shuffled split also hides which house is hardest: MH-A has the best spot median error of the six under a random split (x1.59, room p90 x7.5) but is the worst house when hidden (room p90 x14.8, Spearman 0.83).

### Wording the video can honestly use

> "We also tried a normal random split. It made the model look a little better than it is: typical error x1.8 instead of x1.9, and it said a safety margin of about x41 was enough. When we hide a whole house, the margin has to be about x68, the one the app uses. Using the smaller margin on hidden houses let 9 spots that reach 9 ppm be called Lower risk instead of 3, out of almost 3,000, none above 70 ppm. That is why we test by hiding a whole house."

Do not say the random split was "much" better or that it would have been dangerous at 70 ppm: the accuracy gap is about 10 % and no >= 70 ppm spot turned green under any margin tested. These are still development numbers on the same 6 houses (see JUDGE_QA Q6).

## Caveats

- One random seed per split (fold assignment seed 20261217); no repeats, so fold-to-fold spread (A m9 39-54, B 45-61, C 48-93) is the only uncertainty shown.
- Range policy skipped everywhere; the shipped rule also blocks GREEN for out-of-range inputs, which would remove some greens in C (and B/A) but was not applied.
- Under A a spot's rooms are predicted by different fold models; the spot uses the largest m9 of those folds. For A inner sizing, inner spots use only the training-part rooms.
- 1 kg/h only; 0.15 kg/h not run.

## Files

- src/common.py, src/run_split.py (A, B), src/run_loho.py (C, reuses blind cached models and checks them), src/report.py, src/write_md.py
- results.json (all numbers), A_info.json / B_info.json / C_info.json (per-fold m9), A/B/C_room_oof.parquet (per-room out-of-fold predictions), logs
