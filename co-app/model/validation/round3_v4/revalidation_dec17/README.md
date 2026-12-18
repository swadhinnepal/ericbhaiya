# Re-validation of the held-out test (Dec 17 2026, 12:10-12:35 UTC)

eric asked whether the test numbers came from data the model was trained on, and asked for the tests to be re-run.

Two independent checks:
1. **blind/**: a fresh agent rewrote nested leave-one-house-out from scratch (own code, 21 XGBoost fits) without seeing the quoted numbers.
2. **audit/**: a second agent traced the existing code for leakage, retrained two folds bit for bit, and recomputed the quoted numbers from the saved predictions.

## Verdict: no leakage; headline numbers reproduce
- In every fold, the held-out house (all variants and merges) is never used for fitting, feature ranges or margin (m9) calibration. Code asserts it; the retrained MH-A fold matches the saved predictions exactly; a model that had seen MH-A would score RMSE 0.51 on it vs 0.68 in the saved test.

| Quoted (1 kg/h, upper truth, 50,000 spots) | Existing code recomputed | Blind rebuild | Blind, exact app red line (< 0.9144 m) |
|---|---|---|---|
| >=70 ppm spots: 97.2 % red / 2.8 % yellow / 0 green | 97.15 / 2.85 / 0 | 97.15 / 2.85 / 0 | 97.19 / 2.81 / 0 |
| 0 of 9,305 dangerous spots green | 0 | 0 | 0 |
| 20 ft rule calls 362 of them OK | 362 (20 ft = 6.096 m); 361 at 6.1 m | 361 (6.1 m) | - |
| green finds 4,761 truly low spots vs 924 for a tuned distance cut | 4,761 vs 924 | 4,737 vs 924 (seed) | - |
| "7 Lower >= 9 ppm" (model file, every merge version) | 7 (central and upper truth both 7) | 8 | - |

## Caveats to state honestly
1. **Development score, not a frozen test.** The 0.1 % alpha, the range policy and the 9 ppm red line were chosen while looking at LOHO results on these same 6 houses. The range policy blocks all green on DH-B_(2) and DH-C_(1), so every green comes from 4 houses. Without it, 3 spots >= 9 ppm would be green (still 0 >= 70).
2. **The "~5x" is fragile.** The tuned distance cut (18.9 m) is set by a single spot, and the sweep stops at 20 m. At alpha 0 the model gets 2,172 low spots with 0 >= 9 green, about 2.4x. Safer wording: "2-5x more truly low spots than a distance rule held to the same miss level".
3. Tree count (377) was tuned on all 6 houses (effect < 1 % RMSE).
4. Only ~4 independent house families (DH-A and DH-B each have a sibling plan).
5. A green call that was really >= 9 ppm: 7-8 m from the house, truth 17-24 ppm, predicted 0.08-0.15 ppm (100-300x underprediction), all from 3 situations.

Fix for 1 and 4: score a frozen house never used in any decision (NIST AH-* attached houses).
