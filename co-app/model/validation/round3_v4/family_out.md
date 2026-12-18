# Leave-family-out test (Dec 17 2026)

**Question (outside review):** DH-A_(1)/DH-A_(2) and DH-B_(1)/DH-B_(2) are sibling plans. In leave-one-house-out (LOHO),
a held-out DH-A_(1) still has its sibling in training, so its score may be too good. Here each sibling pair is held out
**together**, and the model, m9 and range limits come from the other 4 houses only.
DH-C_(1) and MH-A_(1) have no sibling, so their LOHO results already are leave-family-out.

Script: `scripts/family_out_eval.py` (`/home/user/pv/bin/python -I scripts/family_out_eval.py`). Full retrain, no shortcuts:
13 XGBoost fits with the shipped settings (377 trees, depth 8, lr 0.03, colsample 0.6, lambda 3, hist, same monotone
constraints, all rows of rooms_v4). **Runtime 125 s on 4 CPUs.** Outputs: `family_out.json`, `predictions/family_out_spots.parquet`.
Check first: the same code refit the saved LOHO model for DH-A_(1) **bit for bit** (max difference 0.0 vs `v4_xgb_nested.parquet`),
and the LOHO numbers below match `size_rates.md`.

## How it was scored
- Rule = the app's: RED if < 0.9144 m or worst room x rate >= 9 ppm; GREEN if >= 6.1 m, worst x rate x m9 < 9, range policy
  passes (ranges from the 4 training houses), wind <= 10 m/s; else YELLOW. Truth = worst room `y_peak_ppm_upper` x rate.
  Unmerged spots (rooms as CONTAM has them). Rates 1 kg/h (small) and 3 kg/h (large / "Not sure", the default).
- m9 sized on the 4 training houses only, as the published nested method does (alpha 0.001, spots >= 6.1 m, upper truth):
  each training house predicted by a model fit on the other 3 (**inner LOHO**, the main numbers). At 3 kg/h the larger
  of the fold's two values is used, like the app. A stricter variant (**inner LOFO**: the training house's sibling is
  also left out) and the shipped constants (67.774 / 132.271) were also run; see below.
- m9 values: fold DH-A 56.3 (1 kg/h) / 89.2 (3 kg/h); fold DH-B 54.4 / 204.1. (LOHO folds: DH-A 56.3-61.4 / 125.5-165.9,
  DH-B 62.3-75.0 / 140.7-150.2.)

## Results: family held out vs leave-one-house-out (same houses)
Of spots truly >= 70 ppm: red / yellow / green %. "Green >= 9 / >= 70" = green spots whose truth is at least 9 / 70 ppm.

| houses | rate | test | >= 70 ppm spots: red / yellow / green | green share of all spots | green >= 9 / >= 70 |
|---|---|---|---|---|---|
| **DH-A_(1) + DH-A_(2)** (16,667 spots) | 1 kg/h | family out | 98.6 / 1.4 / **0** (n 2,901) | 15.2 % | 1 / 0 |
| | | LOHO | 98.6 / 1.4 / 0 | 15.1 % | 1 / 0 |
| | 3 kg/h | family out | 96.7 / 3.3 / **0** (n 5,124) | 10.1 % | 1 / 0 |
| | | LOHO | 96.7 / 3.3 / 0 | 9.2 % | 0 / 0 |
| **DH-B_(1) + DH-B_(2)** (16,667 spots) | 1 kg/h | family out | **93.8 / 6.2** / **0** (n 3,201) | 7.3 % | 1 / 0 |
| | | LOHO | 95.2 / 4.8 / 0 | 6.9 % | 0 / 0 |
| | 3 kg/h | family out | **93.3 / 6.7** / **0** (n 5,851) | 2.8 % | 0 / 0 |
| | | LOHO | 94.3 / 5.7 / 0 | 3.2 % | 0 / 0 |

Per house, family out vs LOHO (>= 70 ppm: red / yellow %; green share):
- DH-A_(1): 1 kg/h 98.4 / 1.6 vs 98.4 / 1.6, green 15.9 vs 15.6 %; 3 kg/h 96.8 / 3.2 vs 97.1 / 2.9, green 10.9 vs 10.0 %.
- DH-A_(2): 1 kg/h 98.9 / 1.1 vs 98.7 / 1.3, green 14.4 vs 14.6 %; 3 kg/h 96.5 / 3.5 vs 96.2 / 3.8, green 9.3 vs 8.4 %.
- DH-B_(1): 1 kg/h **94.5 / 5.5 vs 96.4 / 3.6**, green 14.6 vs 13.8 %; 3 kg/h 93.6 / 6.4 vs 94.9 / 5.1, green 5.7 vs 6.3 %.
- DH-B_(2): 1 kg/h 93.2 / 6.8 vs 94.1 / 5.9; 3 kg/h 93.0 / 7.0 vs 93.7 / 6.3; green 0 in both (15 rooms, above the training range).

**All 6 houses, leave-family-out** (these two folds + the existing DH-C_(1) and MH-A_(1) folds, 50,000 spots):
- 1 kg/h: >= 70 ppm **96.7 % red, 3.3 % yellow, 0 green** (LOHO: 97.2 / 2.8 / 0). Green 9.7 % of spots; 2 green spots truly >= 9 ppm (LOHO: 1); 0 green within 20 ft.
- 3 kg/h ("Not sure"): >= 70 ppm **95.4 % red, 4.6 % yellow, 0 green** (LOHO: 95.8 / 4.2 / 0). Green 5.6 %; 1 green spot truly >= 9 ppm (LOHO: 0).

Accuracy on the held-out family (room rows, central truth), family out vs LOHO:
DH-A typical error x2.07 vs x1.90 (RMSE log10 0.60 vs 0.54), spot Spearman 0.895 vs 0.911;
DH-B x1.99 vs x1.91 (0.56 vs 0.54), spot Spearman 0.913 vs 0.915. DH-B predictions run lower (median spot prediction/truth 0.60 vs 0.65).

## What it means
- **The sibling effect is real but small.** Without the sibling in training, errors grow by about 5-10 % and, for DH-B,
  1-2 points of the >= 70 ppm spots move from red to yellow (DH-B_(1) at 1 kg/h: 3.6 % -> 5.5 % yellow). DH-A barely changes.
- **The safety claim holds:** with the whole family hidden, **0 truly >= 70 ppm spots were green**, at both rates, and no green spot was within 20 ft.
- **The "Lower risk" misses grow by one or two spots.** Family out gave 1 green spot truly >= 9 ppm in each family
  (DH-A_(2): 6.1 m, truth 12.6 ppm at 1 kg/h, predicted 0.12; DH-A_(2): 7.8 m, truth 22 ppm at 3 kg/h, predicted 0.10;
  DH-B_(1): 8.3 m, truth 21 ppm at 1 kg/h, predicted 0.11). Same failure type as the known LOHO misses (7-8 m, ~100-200x under-prediction).
- Green share does not drop: the m9 sized without the family came out similar or smaller at 1 kg/h (54-56 vs 56-75).

## Variants
- **Inner LOFO m9** (stricter: training houses also lose their sibling when m9 is sized): m9 at 1 kg/h rises to 74.9 (DH-A) / 64.8 (DH-B);
  3 kg/h unchanged. Red/yellow identical; green share 14.1 % (DH-A) / 7.0 % (DH-B) at 1 kg/h; the DH-A >= 9 ppm green at 1 kg/h disappears, the others remain.
- **Shipped m9 constants** (67.774 / 132.271; not held out, they were sized with all 6 houses): red/yellow identical; green 14.4 % / 8.9 % (DH-A, 1 / 3 kg/h),
  6.9 % / 3.5 % (DH-B); green >= 9 ppm: DH-A 1 at 1 kg/h, 0 at 3 kg/h; DH-B 1 at 1 kg/h, 0 at 3 kg/h; >= 70: 0.

## Caveats
- Truth is CONTAM simulation, not measured CO. Still only about 4 house designs; a family-out test of 2 folds is small.
- Development score: the rule settings (9 ppm, alpha, range policy) were chosen on these same 6 houses.
- Range limits from 4 houses block 1.7 % of DH-A spots (larger rooms / wall lengths than the others; LOHO 0.3 %) and all of DH-B_(2) (as in LOHO).
- The app-only gates (openings confirmed, live forecast, and the new caution gates) are not simulated; they can only make green rarer.
