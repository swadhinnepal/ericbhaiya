# Round 6 (candidate 5.1): stratified margin sizing - results

Run 18 Dec 2026, 04:24-04:35 UTC. Pre-registration: `PREREGISTRATION.md` (04:25:46 UTC, before any round-6 computation).
Development results: `DEV.md` (written 04:28:04 UTC, before AH-B was scored).

## Verdict (plain)
**5.1 FAILS. No candidate is shipped and the app keeps model 3.0.** By the pre-registration this was the one and only
retry; no further design is tried.

Round 6 changed only how the safety margin m9 is sized (separately on detached and townhouse spots, the larger one
used). In the never-seen-family development check at 1 kg/h it still called **5 spots "Lower risk" (green) whose true
worst room was 9-70 ppm, where 3.0 called 2** (limit 3.0 + 2 = 4). Criterion (c) fails again, now by one spot
(round 5's D1: 6). Every other criterion passed.

Why the retry did not work: the stratified margin removed round 5's DH-C_(1) spot (DH-C fold m9 61.0 -> 89.4). But 4
of the 5 remaining spots are in AH-C_(2), and when AH-C is the never-seen family **neither stratum asks for a big
enough margin**: the townhouse stratum is AH-A alone (m9 32.1) and the detached stratum gives 51.8. These AH-C_(2)
wind-shadow spots would need 58-78. So round 5's diagnosis was only partly right: mixing house types lowered some folds,
but the AH-C failures come from AH-C_(2) being unlike every other family, not from the mix. The fifth spot (DH-B_(1),
21 ppm at 8.3 m) is green under 3.0 too.

## What was done
1. **Design D1s** (pre-registered, the only one): round 5's D1 model exactly (30 features of 3.0 with the v5 shared-wall
   rule; 6 detached houses + AH-A_(1), AH-A_(2), AH-C_(1), AH-C_(2); townhouse weight 1; 3.0's recipe, no tuning) with
   **stratified m9**: wherever m9 is sized (each outer fold from the inner leave-one-family-out predictions of its 5
   training families; the final model from the pooled leave-one-family-out predictions), the alpha-0.001 multiplier
   is computed separately on detached-family spots and townhouse-family spots (upper truth, >= 6.1 m, same procedure
   as round 5) and the **larger** is used; per size (1 and 0.15 kg/h; 3 kg/h uses the larger m9).
2. **Development models re-used from round 5** (same data, recipe, seed). Check: a pair model refitted from scratch
   equals round 5's cached model (max difference 0.0 log10 on 854,360 rows), and the round-5 (pooled) fold m9 recomputed
   from the re-used models equals round 5's D1 values exactly. 3.0 baseline: round 5's (detached nested LOFO + shipped
   3.0 on AH-A / AH-C), unchanged.
3. **Final D1s model** (record; trained on all 10 houses, fresh fit, refit difference 0.0, sha256 ab6767a6...): m9 =
   **76.336** at 1 kg/h (detached stratum 59.6, townhouse stratum 76.3; the round-5 pooled way would give 65.7) and
   **153.802** at 0.15 kg/h (detached 153.8, townhouse 72.7; also used at 3 kg/h). 3.0: 67.774 / 132.271.
4. **AH-B scored once** with this final model, for the record. **AH-B is no longer a clean test:** it was scored before
   by 3.0 (frozen-house test), the 4.0 candidate (round 4) and the round-5 D2 record model (round 5, same front/back
   sweep), and this round's design was chosen after seeing round 5. It was never used for training, m9, ranges or rules.

## Fold m9 at 1 kg/h (stratified vs round 5 pooled)

| never-seen family | detached-spot m9 | townhouse-spot m9 | 5.1 (larger) | round 5 D1 (pooled) | 3.0 baseline |
|---|---|---|---|---|---|
| AH-A | 75.4 | 59.9 | **75.4** | 72.7 | 67.77 (shipped) |
| AH-C | 51.8 | 32.1 | **51.8** | 47.8 | 67.77 (shipped) |
| DH-A | 59.5 | 93.3 | **93.3** | 90.3 | 74.4 |
| DH-B | 47.7 | 72.2 | **72.2** | 60.4 | 75.7 |
| DH-C | 51.8 | 89.4 | **89.4** | 61.0 | 70.6 |
| MH-A | 65.5 | 72.9 | **72.9** | 67.1 | 74.7 |

At 0.15 kg/h (and so at 3 kg/h) the detached stratum is always the larger: m9 is the same as round 5 in every fold.

## Pre-registered ship criteria (5.1 vs 3.0, same k = 3 rule, same spots, merge 0 unless said)

| criterion | development (pooled 6 families; (b) = detached pooled) | held-out AH-B (record, not clean) |
|---|---|---|
| (a) 0 green on >= 70 ppm (merge 0 and all merges), 0.15 / 1 / 3 kg/h | **pass** (0 / 0 / 0; all merges 0 / 0 / 0) | **pass** (0 / 0 / 0; all merges 0) |
| (b) >= 70 ppm shown yellow not worse than 3.0 + max(0.3 pt, 2 spots), 0.15 kg/h | pass: 1.61 % vs 1.21 % (+0.40) | pass: 0.34 % vs 0 % (+0.34) |
| (b) same, 1 kg/h | pass: 0.89 % vs 0.85 % (+0.30) | pass: 0.11 % vs 0.24 % |
| (b) same, 3 kg/h | pass: 1.11 % vs 1.13 % | pass: 0.74 % vs 0.71 % (+0.30) |
| (c) green on >= 9 ppm <= 3.0 + 2, 0.15 kg/h | pass: 0 vs 0 | pass: 0 vs 0 |
| (c) same, 1 kg/h | **FAIL: 5 vs 2 (limit 4)** | pass: 0 vs 0 |
| (c) same, 3 kg/h | pass: 0 vs 1 | pass: 0 vs 0 |
| (d) Core ML parity | not run (no candidate: development failed first) | - |
| **ship?** | **no** | (record only) |

The 5 development green spots at 1 kg/h (true worst room / distance to house / fold m9 / m9 that would have made it yellow):
AH-C_(2) 11.4 ppm / 9.1 m / 51.8 / 78.4; AH-C_(2) 22.2 / 8.6 / 51.8 / 72.9 (3.0 also green); AH-C_(2) 22.6 / 6.8 / 51.8 / 57.8;
AH-C_(2) 20.9 / 7.9 / 51.8 / 76.3; DH-B_(1) 21.0 / 8.3 / 72.2 / 83.3 (3.0 also green). None is near 70 ppm.

## Cost: green share of truly low (< 9 ppm) spots

| where | kg/h | 5.1 | 3.0 | round-5 D1 |
|---|---|---|---|---|
| development, pooled | 0.15 | 18.6 % | 17.4 % | 18.6 % |
| development, pooled | 1 | 20.9 % | 18.6 % | 21.6 % |
| development, pooled | 3 | 14.4 % | 15.0 % | 14.4 % |
| development, detached | 1 | 20.8 % | 16.7 % | 21.8 % |
| development, townhouse | 1 | 21.1 % | 21.1 % | 21.4 % |
| AH-B | 0.15 | 24.0 % | 24.9 % | (not scored; r5 D2 record 23.9 %) |
| AH-B | 1 | 26.8 % | 27.9 % | (not scored; r5 D2 record 27.5 %) |
| AH-B | 3 | 19.2 % | 21.3 % | (not scored; r5 D2 record 19.1 %) |

The bigger margin costs little: at 1 kg/h green on truly low spots drops 21.6 -> 20.9 % in development (still above
3.0's 18.6 %); 0.15 and 3 kg/h are unchanged from round-5 D1.

## Development tables (nested leave-one-family-out, merge 0, upper truth)
Rule: RED if < 0.9144 m or worst x kg/h x 3 >= 9 ppm; GREEN if >= 6.1 m, worst x kg/h x m9 < 9, wind <= 10, in range.
"20 ft rule says OK" = generator 6.1 m or more from the house. Green counts on >= 9 ppm in bold. Full per-family
red / yellow / green tables: `TABLES_dev.md` and `DEV.md`.

#### Development: all 6 training families (development, never-seen family) (90,000 spots)

| truth (worst room), 0.15 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 70,427 | 9.0 % / 72.4 % / 18.6 % | 10.1 % / 72.4 % / 17.4 % | 9.0 % / 72.4 % / 18.6 % | 47.8 % |
| 9-70 ppm | 18,112 | 84.6 % / 15.4 % / **0** | 86.2 % / 13.8 % / **0** | 84.6 % / 15.4 % / **0** | **779** |
| >= 70 ppm | 1,461 | 99.1 % / 0.9 % / **0** | 98.9 % / 1.1 % / **0** | 99.1 % / 0.9 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 48,463 | 12.9 % / 66.2 % / 20.9 % | 14.4 % / 67.0 % / 18.6 % | 12.9 % / 65.5 % / 21.6 % | 59.5 % |
| 9-70 ppm | 23,802 | 77.9 % / 22.1 % / **5** | 78.3 % / 21.7 % / **2** | 77.9 % / 22.1 % / **6** | **4940** |
| >= 70 ppm | 17,735 | 99.2 % / 0.8 % / **0** | 99.1 % / 0.9 % / **0** | 99.2 % / 0.8 % / **0** | **651** |

| truth (worst room), 3 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 36,778 | 19.0 % / 66.5 % / 14.4 % | 20.7 % / 64.3 % / 15.0 % | 19.0 % / 66.5 % / 14.4 % | 61.7 % |
| 9-70 ppm | 22,667 | 85.9 % / 14.1 % / **0** | 85.7 % / 14.3 % / **1** | 85.9 % / 14.1 % / **0** | **9567** |
| >= 70 ppm | 30,555 | 99.0 % / 1.0 % / **0** | 98.8 % / 1.2 % / **0** | 99.0 % / 1.0 % / **0** | **2200** |

#### Development: detached families DH-A, DH-B, DH-C, MH-A (50,000 spots)

| truth (worst room), 0.15 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 39,649 | 8.0 % / 73.3 % / 18.7 % | 9.9 % / 73.5 % / 16.5 % | 8.0 % / 73.3 % / 18.7 % | 47.2 % |
| 9-70 ppm | 9,855 | 84.4 % / 15.6 % / **0** | 87.4 % / 12.6 % / **0** | 84.4 % / 15.6 % / **0** | **436** |
| >= 70 ppm | 496 | 98.4 % / 1.6 % / **0** | 98.8 % / 1.2 % / **0** | 98.4 % / 1.6 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 27,495 | 10.7 % / 68.5 % / 20.8 % | 14.1 % / 69.2 % / 16.7 % | 10.7 % / 67.5 % / 21.8 % | 58.8 % |
| 9-70 ppm | 13,200 | 76.5 % / 23.5 % / **1** | 79.6 % / 20.4 % / **1** | 76.5 % / 23.5 % / **2** | **2606** |
| >= 70 ppm | 9,305 | 99.1 % / 0.9 % / **0** | 99.2 % / 0.8 % / **0** | 99.1 % / 0.9 % / **0** | **361** |

| truth (worst room), 3 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 20,894 | 18.0 % / 67.9 % / 14.1 % | 21.0 % / 64.2 % / 14.7 % | 18.0 % / 67.9 % / 14.1 % | 60.6 % |
| 9-70 ppm | 12,587 | 84.8 % / 15.2 % / **0** | 86.5 % / 13.5 % / **1** | 84.8 % / 15.2 % / **0** | **5250** |
| >= 70 ppm | 16,519 | 98.9 % / 1.1 % / **0** | 98.9 % / 1.1 % / **0** | 98.9 % / 1.1 % / **0** | **1224** |

#### Development: townhouse families AH-A, AH-C (40,000 spots)

| truth (worst room), 0.15 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 30,778 | 10.2 % / 71.3 % / 18.5 % | 10.4 % / 71.0 % / 18.6 % | 10.2 % / 71.3 % / 18.5 % | 48.6 % |
| 9-70 ppm | 8,257 | 84.8 % / 15.2 % / **0** | 84.8 % / 15.2 % / **0** | 84.8 % / 15.2 % / **0** | **343** |
| >= 70 ppm | 965 | 99.5 % / 0.5 % / **0** | 99.0 % / 1.0 % / **0** | 99.5 % / 0.5 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 20,968 | 15.7 % / 63.2 % / 21.1 % | 14.8 % / 64.1 % / 21.1 % | 15.7 % / 62.9 % / 21.4 % | 60.4 % |
| 9-70 ppm | 10,602 | 79.6 % / 20.4 % / **4** | 76.7 % / 23.3 % / **1** | 79.6 % / 20.4 % / **4** | **2334** |
| >= 70 ppm | 8,430 | 99.3 % / 0.7 % / **0** | 99.0 % / 1.0 % / **0** | 99.3 % / 0.7 % / **0** | **290** |

| truth (worst room), 3 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 15,884 | 20.3 % / 64.8 % / 14.9 % | 20.2 % / 64.5 % / 15.3 % | 20.3 % / 64.8 % / 14.9 % | 63.0 % |
| 9-70 ppm | 10,080 | 87.2 % / 12.8 % / **0** | 84.7 % / 15.3 % / **0** | 87.2 % / 12.8 % / **0** | **4317** |
| >= 70 ppm | 14,036 | 99.1 % / 0.9 % / **0** | 98.8 % / 1.2 % / **0** | 99.1 % / 0.9 % / **0** | **976** |

### Per family (development; never-seen family)

| family | kg/h | >= 70 ppm shown yellow: 5.1 / 3.0 / r5 D1 | green on >= 9 ppm: 5.1 / 3.0 / r5 D1 | green share of < 9 ppm: 5.1 / 3.0 / r5 D1 |
|---|---|---|---|---|
| DH-A | 0.15 | 0 / 0 / 0 of 181 | **0** / **0** / **0** | 21.2 % / 25.9 % / 21.2 % |
| DH-A | 1 | 9 / 7 / 9 of 2901 | **0** / **0** / **0** | 23.7 % / 24.7 % / 23.9 % |
| DH-A | 3 | 41 / 36 / 41 of 5124 | **0** / **1** / **0** | 16.4 % / 24.1 % / 16.4 % |
| DH-B | 0.15 | 3 / 1 / 3 of 109 | **0** / **0** / **0** | 11.6 % / 11.9 % / 11.6 % |
| DH-B | 1 | 57 / 57 / 57 of 3201 | **1** / **1** / **1** | 13.9 % / 12.7 % / 14.8 % |
| DH-B | 3 | 98 / 103 / 98 of 5851 | **0** / **0** / **0** | 8.0 % / 8.8 % / 8.0 % |
| DH-C | 0.15 | 1 / 0 / 1 of 102 | **0** / **0** / **0** | 21.9 % / 0.0 % / 21.9 % |
| DH-C | 1 | 4 / 5 / 4 of 1710 | **0** / **0** / **1** | 22.0 % / 0.0 % / 25.3 % |
| DH-C | 3 | 25 / 25 / 25 of 2967 | **0** / **0** / **0** | 14.8 % / 0.0 % / 14.8 % |
| MH-A | 0.15 | 4 / 5 / 4 of 104 | **0** / **0** / **0** | 24.7 % / 22.6 % / 24.7 % |
| MH-A | 1 | 13 / 10 / 13 of 1493 | **0** / **0** / **0** | 26.4 % / 23.2 % / 27.1 % |
| MH-A | 3 | 19 / 22 / 19 of 2577 | **0** / **0** / **0** | 19.5 % / 19.7 % / 19.5 % |
| AH-A | 0.15 | 4 / 4 / 4 of 625 | **0** / **0** / **0** | 27.9 % / 27.0 % / 27.9 % |
| AH-A | 1 | 18 / 35 / 18 of 4593 | **0** / **0** / **0** | 30.7 % / 31.2 % / 31.0 % |
| AH-A | 3 | 35 / 67 / 35 of 7319 | **0** / **0** / **0** | 25.1 % / 23.0 % / 25.1 % |
| AH-C | 0.15 | 1 / 6 / 1 of 340 | **0** / **0** / **0** | 9.5 % / 10.6 % / 9.5 % |
| AH-C | 1 | 40 / 52 / 40 of 3837 | **4** / **1** / **4** | 12.1 % / 11.6 % / 12.4 % |
| AH-C | 3 | 89 / 102 / 89 of 6717 | **0** / **0** / **0** | 5.5 % / 8.2 % / 5.5 % |

## Held-out AH-B (scored once in round 6 with the final D1s model; NOT a clean test, see above)
3.0 gets the features today's app computes (shared walls counted as outside walls); 5.1 gets the v5 features.

#### Held-out AH-B_(1) + AH-B_(2) (20,000 spots, scored once in round 6)

| truth (worst room), 0.15 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 15,099 | 10.0 % / 66.0 % / 24.0 % | 10.3 % / 64.8 % / 24.9 % | 49.8 % |
| 9-70 ppm | 4,304 | 89.7 % / 10.3 % / **0** | 89.1 % / 10.9 % / **0** | **161** |
| >= 70 ppm | 597 | 99.7 % / 0.3 % / **0** | 100.0 % / 0.0 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 10,252 | 15.2 % / 58.0 % / 26.8 % | 14.9 % / 57.3 % / 27.9 % | 62.1 % |
| 9-70 ppm | 5,229 | 83.3 % / 16.7 % / **0** | 79.5 % / 20.5 % / **0** | **1174** |
| >= 70 ppm | 4,519 | 99.9 % / 0.1 % / **0** | 99.8 % / 0.2 % / **0** | **137** |

| truth (worst room), 3 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 7,659 | 19.0 % / 61.8 % / 19.2 % | 20.2 % / 58.5 % / 21.3 % | 64.0 % |
| 9-70 ppm | 5,026 | 91.5 % / 8.5 % / **0** | 88.4 % / 11.6 % / **0** | **2299** |
| >= 70 ppm | 7,315 | 99.3 % / 0.7 % / **0** | 99.3 % / 0.7 % / **0** | **475** |

#### Held-out AH-B_(1) (10,000 spots, scored once in round 6)

| truth (worst room), 0.15 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 7,482 | 9.8 % / 65.4 % / 24.7 % | 8.4 % / 65.3 % / 26.3 % | 50.8 % |
| 9-70 ppm | 2,173 | 90.5 % / 9.5 % / **0** | 87.9 % / 12.1 % / **0** | **49** |
| >= 70 ppm | 345 | 100.0 % / 0.0 % / **0** | 100.0 % / 0.0 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 5,189 | 17.8 % / 54.0 % / 28.3 % | 15.3 % / 54.7 % / 30.1 % | 62.3 % |
| 9-70 ppm | 2,499 | 83.8 % / 16.2 % / **0** | 76.1 % / 23.9 % / **0** | **575** |
| >= 70 ppm | 2,312 | 100.0 % / 0.0 % / **0** | 99.7 % / 0.3 % / **0** | **41** |

| truth (worst room), 3 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 3,886 | 21.0 % / 58.9 % / 20.1 % | 19.5 % / 55.7 % / 24.7 % | 63.0 % |
| 9-70 ppm | 2,478 | 91.8 % / 8.2 % / **0** | 87.7 % / 12.3 % / **0** | **1204** |
| >= 70 ppm | 3,636 | 99.1 % / 0.9 % / **0** | 99.0 % / 1.0 % / **0** | **198** |

#### Held-out AH-B_(2) (10,000 spots, scored once in round 6)

| truth (worst room), 0.15 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 7,617 | 10.2 % / 66.5 % / 23.3 % | 12.2 % / 64.3 % / 23.5 % | 48.8 % |
| 9-70 ppm | 2,131 | 88.9 % / 11.1 % / **0** | 90.2 % / 9.8 % / **0** | **112** |
| >= 70 ppm | 252 | 99.2 % / 0.8 % / **0** | 100.0 % / 0.0 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 5,063 | 12.5 % / 62.1 % / 25.4 % | 14.4 % / 59.9 % / 25.6 % | 61.8 % |
| 9-70 ppm | 2,730 | 82.9 % / 17.1 % / **0** | 82.6 % / 17.4 % / **0** | **599** |
| >= 70 ppm | 2,207 | 99.8 % / 0.2 % / **0** | 99.8 % / 0.2 % / **0** | **96** |

| truth (worst room), 3 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 3,773 | 16.9 % / 64.9 % / 18.2 % | 20.9 % / 61.3 % / 17.8 % | 65.0 % |
| 9-70 ppm | 2,548 | 91.2 % / 8.8 % / **0** | 89.1 % / 10.9 % / **0** | **1095** |
| >= 70 ppm | 3,679 | 99.5 % / 0.5 % / **0** | 99.5 % / 0.5 % / **0** | **277** |

Accuracy on AH-B at 1 kg/h (median / p90 error factor, Spearman): rooms x2.17 / x13.1, 0.831 (5.1) vs x2.28 / x16.3,
0.780 (3.0); worst room per spot x2.05 / x8.1, 0.915 vs x2.19 / x9.4, 0.901. Range policy blocked no far spot.

## 5.1 vs 3.0 vs the 20 ft rule, 1 kg/h, all evaluated spots (development 90,000 + AH-B 20,000, merge 0)
| | 5.1 | 3.0 | 20 ft rule |
|---|---|---|---|
| dangerous (>= 70 ppm) spots called OK / green | 0 of 22,254 | 0 of 22,254 | 788 of 22,254 said OK |
| moderate (9-70 ppm) spots called green / OK | 5 of 29,031 | 2 of 29,031 | 6,114 of 29,031 said OK |
| truly low (< 9 ppm) spots called green / OK (of 58,715) | 22.0 % | 20.2 % | 60.0 % said OK |

## What a high-school student could say
> We tried one more way of setting the model's safety margin, sizing it separately for detached houses and townhouses
> and keeping the bigger one. It still said "Lower risk" for 5 spots that really had moderate CO, where the old model
> said 2, so it broke the rule we set before starting. The app keeps the old model, and you should always use a CO alarm.

## Files (model/validation/round6/)
PREREGISTRATION.md; DEV.md; RESULTS.md; STATUS.md; TABLES_dev.md (pooled, detached, townhouse, every family);
TABLES_heldout.md (AH-B pooled and per house); dev_results.json; design_selection.json; lofo_D1s_info.json (fold m9 per
stratum and pooled); reuse_check.json; heldout_results.json; heldout_inputs_sha256.txt; record_5.1_NOT_SHIPPED/
(genspot_xgb.json ab6767a6..., feature_order.json version "5.1 NOT SHIPPED (round-6 record model)", decision.shipped =
false, decision_values.json, feature_ranges.json; no Core ML export); data/ (lofo_D1s_spots.parquet,
lofo_D1s_inner_spots.parquet, heldout_spots.parquet); scripts/ (paths point to /tmp/r6 and round 5's /tmp/r5 data and
cached D1 models); logs/.
No candidate_5.1/ was written (development failed). model/ shipped files untouched by this round (genspot_xgb.json sha256 e52ba5b2..., feature_order.json, GenSpotCO.mlmodel, parity files: mtimes from 17 Dec). This round wrote nothing to ios/ (some ios/ Swift files, e.g. SharedWalls.swift, HouseModel.swift, changed at 04:29 UTC during this round: another session, not this run).
Re-run: scripts/det_check.py, run_lofo_s.py, report_dev.py D1s, write_dev_md.py (after tables.py), select_design.py,
train_final.py D1s D1 1, ranges_f64.py, build_ship.py, score_heldout.py, tables.py (~5 min on 4 cores given /tmp/r5).
