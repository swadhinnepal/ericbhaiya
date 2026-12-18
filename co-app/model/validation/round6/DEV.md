# Round 6 development check: D1s (round-5 D1 models + stratified m9), nested leave-one-family-out; AH-B never loaded

Written 2026-12-18 04:28:04 UTC, after the single pre-registered design was run and BEFORE AH-B was scored.

Re-use check: pair model (train AH-C, DH-A, DH-C, MH-A) refitted from scratch = round-5 cached model (max |diff| 0.0 log10 on 854,360 rows).
Pooled (round-5 way) fold m9 recomputed from the re-used models = round 5's D1 values exactly.

## Pre-registered criteria (development)

| q kg/h | (a) green >= 70 (merge 0 / all merges) | (b) detached >= 70 shown yellow: 5.1 vs 3.0 (+tol) | (c) green >= 9: 5.1 vs 3.0 (limit 3.0 + 2) | pass |
|---|---|---|---|---|
| 0.15 | 0 / 0 | 1.61 % vs 1.21 % (+0.40) | 0 vs 0 | yes |
| 1 | 0 / 0 | 0.89 % vs 0.85 % (+0.30) | 5 vs 2 | **no** |
| 3 | 0 / 0 | 1.11 % vs 1.13 % (+0.30) | 0 vs 1 | yes |

**Outcome: D1s fails (c) at 1 kg/h (5 green spots at 9-70 ppm vs 3.0's 2; limit 4). By the pre-registration no candidate ships and no further design is tried.** The final D1s model is still trained and AH-B scored once, for the record.

## Fold m9 at 1 kg/h: stratified (detached stratum / townhouse stratum -> larger) vs round 5 pooled vs 3.0 baseline

| outer fold | detached-spot m9 | townhouse-spot m9 | D1s m9 (larger) | round 5 D1 pooled m9 | 3.0 baseline |
|---|---|---|---|---|---|
| AH-A | 75.4 (n 2967, k 2) | 59.9 (n 1351, k 1) | **75.4** | 72.7 | 67.77 (shipped) |
| AH-C | 51.8 (n 2967, k 2) | 32.1 (n 1273, k 1) | **51.8** | 47.8 | 67.77 (shipped) |
| DH-A | 59.5 (n 2085, k 2) | 93.3 (n 2624, k 2) | **93.3** | 90.3 | 74.4 |
| DH-B | 47.7 (n 1792, k 1) | 72.2 (n 2624, k 2) | **72.2** | 60.4 | 75.7 |
| DH-C | 51.8 (n 2410, k 2) | 89.4 (n 2624, k 2) | **89.4** | 61.0 | 70.6 |
| MH-A | 65.5 (n 2614, k 2) | 72.9 (n 2624, k 2) | **72.9** | 67.1 | 74.7 |

At 0.15 kg/h the detached stratum is always the larger, so the 0.15 kg/h m9 (also used at 3 kg/h) equals round 5 in every fold:
AH-A 124.0 / AH-C 193.8 / DH-A 237.4 / DH-B 217.8 / DH-C 162.2 / MH-A 151.2.

## The 5 green spots with truth >= 9 ppm at 1 kg/h (merge 0)

| fold | house | case | distance to house m | wind m/s | true worst room ppm | model worst room ppm | fold m9 | m9 needed to make it yellow |
|---|---|---|---|---|---|---|---|---|
| AH-C | AH-C_(2) | 1000318 | 9.10 | 1.9 | 11.4 | 0.115 | 51.8 | 78.4 |
| AH-C | AH-C_(2) | 1015263 | 8.61 | 2.6 | 22.2 | 0.124 | 51.8 | 72.9 |
| AH-C | AH-C_(2) | 1034852 | 6.80 | 4.7 | 22.6 | 0.156 | 51.8 | 57.8 |
| AH-C | AH-C_(2) | 1038056 | 7.93 | 4.8 | 20.9 | 0.118 | 51.8 | 76.3 |
| DH-B | DH-B_(1) | 37595 | 8.34 | 1.2 | 21.0 | 0.108 | 72.2 | 83.3 (3.0 also green here) |

Stratification removed round 5's DH-C_(1) spot (DH-C fold m9 61.0 -> 89.4). It could not help the AH-C fold: when AH-C is the never-seen family, the townhouse stratum is AH-A alone (m9 32.1) and the detached stratum gives 51.8 (round 5 pooled: 47.8). So the AH-C failures are not caused by mixing house types in the pool: no training family needs as large an m9 as AH-C_(2)'s wind-shadow spots (58-78). 3.0 baseline green >= 9 at 1 kg/h: the DH-B_(1) spot above and AH-C_(2) case 1015263.

## Cost: green share of truly < 9 ppm spots (merge 0), dev

| group | q | 5.1 (D1s) | 3.0 | round-5 D1 |
|---|---|---|---|---|
| pooled | 0.15 | 18.6 % | 17.4 % | 18.6 % |
| pooled | 1 | 20.9 % | 18.6 % | 21.6 % |
| pooled | 3 | 14.4 % | 15.0 % | 14.4 % |
| detached | 0.15 | 18.7 % | 16.5 % | 18.7 % |
| detached | 1 | 20.8 % | 16.7 % | 21.8 % |
| detached | 3 | 14.1 % | 14.7 % | 14.1 % |
| townhouse | 0.15 | 18.5 % | 18.6 % | 18.5 % |
| townhouse | 1 | 21.1 % | 21.1 % | 21.4 % |
| townhouse | 3 | 14.9 % | 15.3 % | 14.9 % |

## Tables (D1s vs 3.0 baseline vs round-5 D1; per family below)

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

#### Development: family DH-A (16,667 spots)

| truth (worst room), 0.15 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 13,481 | 9.3 % / 69.5 % / 21.2 % | 11.5 % / 62.6 % / 25.9 % | 9.3 % / 69.5 % / 21.2 % | 46.9 % |
| 9-70 ppm | 3,005 | 89.9 % / 10.1 % / **0** | 92.3 % / 7.7 % / **0** | 89.9 % / 10.1 % / **0** | **111** |
| >= 70 ppm | 181 | 100.0 % / 0.0 % / **0** | 100.0 % / 0.0 % / **0** | 100.0 % / 0.0 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 9,546 | 13.6 % / 62.7 % / 23.7 % | 17.5 % / 57.8 % / 24.7 % | 13.6 % / 62.6 % / 23.9 % | 58.2 % |
| 9-70 ppm | 4,220 | 80.9 % / 19.1 % / **0** | 83.3 % / 16.7 % / **0** | 80.9 % / 19.1 % / **0** | **787** |
| >= 70 ppm | 2,901 | 99.7 % / 0.3 % / **0** | 99.8 % / 0.2 % / **0** | 99.7 % / 0.3 % / **0** | **95** |

| truth (worst room), 3 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 7,294 | 21.3 % / 62.3 % / 16.4 % | 24.9 % / 51.0 % / 24.1 % | 21.3 % / 62.3 % / 16.4 % | 60.7 % |
| 9-70 ppm | 4,249 | 88.6 % / 11.4 % / **0** | 89.2 % / 10.8 % / **1** | 88.6 % / 11.4 % / **0** | **1665** |
| >= 70 ppm | 5,124 | 99.2 % / 0.8 % / **0** | 99.3 % / 0.7 % / **0** | 99.2 % / 0.8 % / **0** | **343** |

#### Development: family DH-B (16,667 spots)

| truth (worst room), 0.15 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 13,045 | 5.5 % / 82.9 % / 11.6 % | 7.2 % / 80.9 % / 11.9 % | 5.5 % / 82.9 % / 11.6 % | 47.8 % |
| 9-70 ppm | 3,513 | 76.0 % / 24.0 % / **0** | 79.8 % / 20.2 % / **0** | 76.0 % / 24.0 % / **0** | **205** |
| >= 70 ppm | 109 | 97.2 % / 2.8 % / **0** | 99.1 % / 0.9 % / **0** | 97.2 % / 2.8 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 8,721 | 5.3 % / 80.8 % / 13.9 % | 7.6 % / 79.7 % / 12.7 % | 5.3 % / 79.9 % / 14.8 % | 60.4 % |
| 9-70 ppm | 4,745 | 69.7 % / 30.3 % / **1** | 73.8 % / 26.2 % / **1** | 69.7 % / 30.3 % / **1** | **1013** |
| >= 70 ppm | 3,201 | 98.2 % / 1.8 % / **0** | 98.2 % / 1.8 % / **0** | 98.2 % / 1.8 % / **0** | **162** |

| truth (worst room), 3 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 6,532 | 10.1 % / 81.9 % / 8.0 % | 12.2 % / 79.0 % / 8.8 % | 10.1 % / 81.9 % / 8.0 % | 61.9 % |
| 9-70 ppm | 4,284 | 78.2 % / 21.8 % / **0** | 82.0 % / 18.0 % / **0** | 78.2 % / 21.8 % / **0** | **1874** |
| >= 70 ppm | 5,851 | 98.3 % / 1.7 % / **0** | 98.2 % / 1.8 % / **0** | 98.3 % / 1.7 % / **0** | **525** |

#### Development: family DH-C (8,332 spots)

| truth (worst room), 0.15 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 6,434 | 9.9 % / 68.2 % / 21.9 % | 12.2 % / 87.8 % / 0.0 % | 9.9 % / 68.2 % / 21.9 % | 47.8 % |
| 9-70 ppm | 1,796 | 90.8 % / 9.2 % / **0** | 93.7 % / 6.3 % / **0** | 90.8 % / 9.2 % / **0** | **86** |
| >= 70 ppm | 102 | 99.0 % / 1.0 % / **0** | 100.0 % / 0.0 % / **0** | 99.0 % / 1.0 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 4,370 | 12.8 % / 65.2 % / 22.0 % | 16.3 % / 83.7 % / 0.0 % | 12.8 % / 61.9 % / 25.3 % | 59.5 % |
| 9-70 ppm | 2,252 | 77.3 % / 22.7 % / **0** | 80.4 % / 19.6 % / **0** | 77.3 % / 22.7 % / **1** | **482** |
| >= 70 ppm | 1,710 | 99.8 % / 0.2 % / **0** | 99.7 % / 0.3 % / **0** | 99.8 % / 0.2 % / **0** | **75** |

| truth (worst room), 3 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 3,293 | 21.0 % / 64.2 % / 14.8 % | 23.8 % / 76.2 % / 0.0 % | 21.0 % / 64.2 % / 14.8 % | 60.9 % |
| 9-70 ppm | 2,072 | 84.6 % / 15.4 % / **0** | 86.0 % / 14.0 % / **0** | 84.6 % / 15.4 % / **0** | **905** |
| >= 70 ppm | 2,967 | 99.2 % / 0.8 % / **0** | 99.2 % / 0.8 % / **0** | 99.2 % / 0.8 % / **0** | **247** |

#### Development: family MH-A (8,334 spots)

| truth (worst room), 0.15 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 6,689 | 8.3 % / 67.0 % / 24.7 % | 9.9 % / 67.5 % / 22.6 % | 8.3 % / 67.0 % / 24.7 % | 46.0 % |
| 9-70 ppm | 1,541 | 85.6 % / 14.4 % / **0** | 88.0 % / 12.0 % / **0** | 85.6 % / 14.4 % / **0** | **34** |
| >= 70 ppm | 104 | 96.2 % / 3.8 % / **0** | 95.2 % / 4.8 % / **0** | 96.2 % / 3.8 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 4,858 | 13.0 % / 60.6 % / 26.4 % | 17.1 % / 59.7 % / 23.2 % | 13.0 % / 59.9 % / 27.1 % | 56.8 % |
| 9-70 ppm | 1,983 | 82.3 % / 17.7 % / **0** | 84.9 % / 15.1 % / **0** | 82.3 % / 17.7 % / **0** | **324** |
| >= 70 ppm | 1,493 | 99.1 % / 0.9 % / **0** | 99.3 % / 0.7 % / **0** | 99.1 % / 0.9 % / **0** | **29** |

| truth (worst room), 3 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 3,775 | 22.9 % / 57.6 % / 19.5 % | 26.5 % / 53.8 % / 19.7 % | 22.9 % / 57.6 % / 19.5 % | 58.1 % |
| 9-70 ppm | 1,982 | 91.3 % / 8.7 % / **0** | 91.3 % / 8.7 % / **0** | 91.3 % / 8.7 % / **0** | **806** |
| >= 70 ppm | 2,577 | 99.3 % / 0.7 % / **0** | 99.1 % / 0.9 % / **0** | 99.3 % / 0.7 % / **0** | **109** |

#### Development: family AH-A (20,000 spots)

| truth (worst room), 0.15 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 15,014 | 6.6 % / 65.4 % / 27.9 % | 8.4 % / 64.6 % / 27.0 % | 6.6 % / 65.4 % / 27.9 % | 50.7 % |
| 9-70 ppm | 4,361 | 84.6 % / 15.4 % / **0** | 86.6 % / 13.4 % / **0** | 84.6 % / 15.4 % / **0** | **143** |
| >= 70 ppm | 625 | 99.4 % / 0.6 % / **0** | 99.4 % / 0.6 % / **0** | 99.4 % / 0.6 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 10,168 | 12.5 % / 56.8 % / 30.7 % | 13.4 % / 55.4 % / 31.2 % | 12.5 % / 56.5 % / 31.0 % | 63.8 % |
| 9-70 ppm | 5,239 | 78.5 % / 21.5 % / **0** | 76.7 % / 23.3 % / **0** | 78.5 % / 21.5 % / **0** | **1158** |
| >= 70 ppm | 4,593 | 99.6 % / 0.4 % / **0** | 99.2 % / 0.8 % / **0** | 99.6 % / 0.4 % / **0** | **115** |

| truth (worst room), 3 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 7,641 | 15.7 % / 59.2 % / 25.1 % | 17.1 % / 59.8 % / 23.0 % | 15.7 % / 59.2 % / 25.1 % | 65.7 % |
| 9-70 ppm | 5,040 | 87.2 % / 12.8 % / **0** | 86.5 % / 13.5 % / **0** | 87.2 % / 12.8 % / **0** | **2312** |
| >= 70 ppm | 7,319 | 99.5 % / 0.5 % / **0** | 99.1 % / 0.9 % / **0** | 99.5 % / 0.5 % / **0** | **426** |

#### Development: family AH-C (20,000 spots)

| truth (worst room), 0.15 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 15,764 | 13.6 % / 76.9 % / 9.5 % | 12.3 % / 77.1 % / 10.6 % | 13.6 % / 76.9 % / 9.5 % | 46.5 % |
| 9-70 ppm | 3,896 | 85.1 % / 14.9 % / **0** | 82.7 % / 17.3 % / **0** | 85.1 % / 14.9 % / **0** | **200** |
| >= 70 ppm | 340 | 99.7 % / 0.3 % / **0** | 98.2 % / 1.8 % / **0** | 99.7 % / 0.3 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 10,800 | 18.7 % / 69.2 % / 12.1 % | 16.1 % / 72.3 % / 11.6 % | 18.7 % / 68.9 % / 12.4 % | 57.3 % |
| 9-70 ppm | 5,363 | 80.7 % / 19.2 % / **4** | 76.7 % / 23.3 % / **1** | 80.7 % / 19.2 % / **4** | **1176** |
| >= 70 ppm | 3,837 | 99.0 % / 1.0 % / **0** | 98.6 % / 1.4 % / **0** | 99.0 % / 1.0 % / **0** | **175** |

| truth (worst room), 3 kg/h | n | 5.1 (D1s): red / yellow / green | 3.0: red / yellow / green | round-5 D1: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|---|
| < 9 ppm | 8,243 | 24.6 % / 69.9 % / 5.5 % | 23.0 % / 68.8 % / 8.2 % | 24.6 % / 69.9 % / 5.5 % | 60.5 % |
| 9-70 ppm | 5,040 | 87.1 % / 12.9 % / **0** | 82.8 % / 17.2 % / **0** | 87.1 % / 12.9 % / **0** | **2005** |
| >= 70 ppm | 6,717 | 98.7 % / 1.3 % / **0** | 98.5 % / 1.5 % / **0** | 98.7 % / 1.3 % / **0** | **550** |


