# Round 5 development check (nested leave-one-family-out; AH-B never loaded)

Written 2026-12-18 04:19:06 UTC, after all 4 pre-registered designs were run and BEFORE AH-B was scored.

Rule = app rule, red k = 3 (RED if d < 0.9144 m or worst x q x 3 >= 9; GREEN if d >= 6.1 m, worst x q x m9 < 9, wind <= 10,
not range-blocked; m9 at 3 kg/h = the larger of the two). Merge 0 (rooms as CONTAM has them), upper truth.
3.0 baseline: detached families = 3.0 recipe in a nested leave-one-family-out over the 4 detached families (round-4
"without townhouse rows"); AH-A, AH-C = shipped 3.0 (v4-rule features, shipped m9 67.774 / 132.271) on the same new spots.

## Pre-registered criteria per design

| design | q kg/h | (a) green >= 70 (merge 0 / all merges) | (b) detached >= 70 shown yellow: 5.0 vs 3.0 (+tol) | (c) green >= 9: 5.0 vs 3.0 (+2) | pass |
|---|---|---|---|---|---|
| D1 | 0.15 | 0 / 0 | 1.61 % vs 1.21 % (+0.40) | 0 vs 0 | yes |
| D1 | 1 | 0 / 0 | 0.89 % vs 0.85 % (+0.30) | 6 vs 2 | **no** |
| D1 | 3 | 0 / 0 | 1.11 % vs 1.13 % (+0.30) | 0 vs 1 | yes |
| D2 | 0.15 | 0 / 0 | 1.81 % vs 1.21 % (+0.40) | 0 vs 0 | **no** |
| D2 | 1 | 0 / 0 | 0.87 % vs 0.85 % (+0.30) | 5 vs 2 | **no** |
| D2 | 3 | 0 / 0 | 1.17 % vs 1.13 % (+0.30) | 0 vs 1 | yes |
| D1w | 0.15 | 0 / 0 | 1.41 % vs 1.21 % (+0.40) | 0 vs 0 | yes |
| D1w | 1 | 0 / 0 | 0.87 % vs 0.85 % (+0.30) | 5 vs 2 | **no** |
| D1w | 3 | 0 / 0 | 1.21 % vs 1.13 % (+0.30) | 0 vs 1 | yes |
| D2w | 0.15 | 0 / 0 | 1.21 % vs 1.21 % (+0.40) | 0 vs 0 | yes |
| D2w | 1 | 0 / 0 | 0.82 % vs 0.85 % (+0.30) | 6 vs 2 | **no** |
| D2w | 3 | 0 / 0 | 1.16 % vs 1.13 % (+0.30) | 0 vs 1 | yes |

D1 = 30 features with the v5 rule (shared walls not outside walls), townhouse weight 1; D2 = D1 + f_house_shared_wall_len_m;
D1w / D2w = the same with townhouse rows weighted 0.25 (stage 2, run because no stage-1 design passed).

**Outcome:** no design passes all development criteria (every design fails (c) at 1 kg/h: 5-6 green spots >= 9 ppm vs 3.0's 2, allowed 4). By the pre-registered rule **no 5.0 candidate ships**; AH-B is scored once with D2 (weight 1) for the record.

## Fold m9 (1 / 0.15 kg/h)

| design | AH-A | AH-C | DH-A | DH-B | DH-C | MH-A |
|---|---|---|---|---|---|---|
| 3.0 baseline | 67.77 / 132.27 (shipped) | 67.77 / 132.27 (shipped) | 74.4 / 75.9 | 75.7 / 136.5 | 70.6 / 120.6 | 74.7 / 110.8 |
| D1 | 72.7 / 124.0 | 47.8 / 193.8 | 90.3 / 237.4 | 60.4 / 217.8 | 61.0 / 162.2 | 67.1 / 151.2 |
| D2 | 62.1 / 145.5 | 55.1 / 141.8 | 91.3 / 229.5 | 68.2 / 285.1 | 63.3 / 197.3 | 83.1 / 204.0 |
| D1w | 60.8 / 131.6 | 64.4 / 155.1 | 93.4 / 153.2 | 56.9 / 252.1 | 56.2 / 172.0 | 73.5 / 142.7 |
| D2w | 68.4 / 111.7 | 66.5 / 143.4 | 91.9 / 128.7 | 67.9 / 240.1 | 59.4 / 146.3 | 72.4 / 122.6 |

## Per family, 1 kg/h (merge 0): >= 70 ppm shown yellow / green >= 9 ppm / green share of < 9 ppm spots

| family | 3.0 | D1 | D2 | D1w | D2w |
|---|---|---|---|---|---|
| DH-A | 7 of 2901 / 0 / 24.7 % | 9 of 2901 / 0 / 23.9 % | 8 of 2901 / 0 / 23.6 % | 8 of 2901 / 0 / 23.0 % | 7 of 2901 / 0 / 23.3 % |
| DH-B | 57 of 3201 / 1 / 12.7 % | 57 of 3201 / 1 / 14.8 % | 54 of 3201 / 1 / 14.3 % | 59 of 3201 / 1 / 14.3 % | 53 of 3201 / 1 / 13.6 % |
| DH-C | 5 of 1710 / 0 / 0.0 % | 4 of 1710 / 1 / 25.3 % | 7 of 1710 / 1 / 25.0 % | 4 of 1710 / 2 / 25.2 % | 6 of 1710 / 2 / 25.2 % |
| MH-A | 10 of 1493 / 0 / 23.2 % | 13 of 1493 / 0 / 27.1 % | 12 of 1493 / 0 / 25.5 % | 10 of 1493 / 0 / 26.0 % | 10 of 1493 / 0 / 25.9 % |
| AH-A | 35 of 4593 / 0 / 31.2 % | 18 of 4593 / 0 / 31.0 % | 17 of 4593 / 0 / 32.6 % | 15 of 4593 / 0 / 32.1 % | 21 of 4593 / 0 / 31.9 % |
| AH-C | 52 of 3837 / 1 / 11.6 % | 40 of 3837 / 4 / 12.4 % | 45 of 3837 / 3 / 10.8 % | 42 of 3837 / 2 / 11.4 % | 41 of 3837 / 3 / 10.3 % |

## Accuracy, 1 kg/h, merge 0 (rooms: central truth; spots: worst room, upper truth): median / p90 error factor, Spearman

| family | 3.0 rooms | D2 rooms | 3.0 spots | D2 spots |
|---|---|---|---|---|
| ALL | x2.11 / x13.7, 0.800 | x2.13 / x12.7, 0.817 | x2.18 / x10.2, 0.887 | x2.29 / x10.0, 0.892 |
| DH-A | x2.01 / x10.9, 0.840 | x1.95 / x9.6, 0.850 | x1.96 / x8.7, 0.893 | x2.05 / x8.5, 0.896 |
| DH-B | x1.95 / x9.1, 0.868 | x2.01 / x9.1, 0.866 | x2.41 / x10.0, 0.912 | x2.71 / x10.6, 0.912 |
| DH-C | x1.96 / x11.0, 0.840 | x2.16 / x12.1, 0.824 | x1.98 / x9.5, 0.885 | x2.25 / x10.2, 0.883 |
| MH-A | x1.99 / x15.7, 0.817 | x1.99 / x14.2, 0.833 | x2.07 / x10.1, 0.877 | x2.12 / x10.0, 0.886 |
| AH-A | x2.27 / x19.3, 0.769 | x2.30 / x15.8, 0.803 | x2.15 / x10.5, 0.903 | x2.40 / x10.3, 0.911 |
| AH-C | x2.40 / x22.7, 0.724 | x2.32 / x19.6, 0.766 | x2.37 / x11.8, 0.864 | x2.16 / x10.2, 0.873 |

## Tables (record design D2 vs 3.0 baseline)

#### Development: all 6 training families (development, never-seen family) (90,000 spots)

| truth (worst room), 0.15 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 70,427 | 9.0 % / 72.9 % / 18.0 % | 10.1 % / 72.4 % / 17.4 % | 47.8 % |
| 9-70 ppm | 18,112 | 84.7 % / 15.3 % / **0** | 86.2 % / 13.8 % / **0** | **779** |
| >= 70 ppm | 1,461 | 98.8 % / 1.2 % / **0** | 98.9 % / 1.1 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 48,463 | 13.1 % / 65.7 % / 21.3 % | 14.4 % / 67.0 % / 18.6 % | 59.5 % |
| 9-70 ppm | 23,802 | 78.2 % / 21.8 % / **5** | 78.3 % / 21.7 % / **2** | **4940** |
| >= 70 ppm | 17,735 | 99.2 % / 0.8 % / **0** | 99.1 % / 0.9 % / **0** | **651** |

| truth (worst room), 3 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 36,778 | 19.5 % / 66.8 % / 13.8 % | 20.7 % / 64.3 % / 15.0 % | 61.7 % |
| 9-70 ppm | 22,667 | 86.4 % / 13.6 % / **0** | 85.7 % / 14.3 % / **1** | **9567** |
| >= 70 ppm | 30,555 | 99.0 % / 1.0 % / **0** | 98.8 % / 1.2 % / **0** | **2200** |

#### Development: detached families DH-A, DH-B, DH-C, MH-A (50,000 spots)

| truth (worst room), 0.15 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 39,649 | 8.5 % / 73.5 % / 18.0 % | 9.9 % / 73.5 % / 16.5 % | 47.2 % |
| 9-70 ppm | 9,855 | 85.4 % / 14.6 % / **0** | 87.4 % / 12.6 % / **0** | **436** |
| >= 70 ppm | 496 | 98.2 % / 1.8 % / **0** | 98.8 % / 1.2 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 27,495 | 11.9 % / 66.9 % / 21.2 % | 14.1 % / 69.2 % / 16.7 % | 58.8 % |
| 9-70 ppm | 13,200 | 77.6 % / 22.4 % / **2** | 79.6 % / 20.4 % / **1** | **2606** |
| >= 70 ppm | 9,305 | 99.1 % / 0.9 % / **0** | 99.2 % / 0.8 % / **0** | **361** |

| truth (worst room), 3 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 20,894 | 19.2 % / 67.9 % / 12.9 % | 21.0 % / 64.2 % / 14.7 % | 60.6 % |
| 9-70 ppm | 12,587 | 85.9 % / 14.1 % / **0** | 86.5 % / 13.5 % / **1** | **5250** |
| >= 70 ppm | 16,519 | 98.8 % / 1.2 % / **0** | 98.9 % / 1.1 % / **0** | **1224** |

#### Development: townhouse families AH-A, AH-C (40,000 spots)

| truth (worst room), 0.15 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 30,778 | 9.8 % / 72.1 % / 18.1 % | 10.4 % / 71.0 % / 18.6 % | 48.6 % |
| 9-70 ppm | 8,257 | 83.9 % / 16.1 % / **0** | 84.8 % / 15.2 % / **0** | **343** |
| >= 70 ppm | 965 | 99.1 % / 0.9 % / **0** | 99.0 % / 1.0 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 20,968 | 14.6 % / 64.0 % / 21.4 % | 14.8 % / 64.1 % / 21.1 % | 60.4 % |
| 9-70 ppm | 10,602 | 79.0 % / 21.0 % / **3** | 76.7 % / 23.3 % / **1** | **2334** |
| >= 70 ppm | 8,430 | 99.3 % / 0.7 % / **0** | 99.0 % / 1.0 % / **0** | **290** |

| truth (worst room), 3 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 15,884 | 19.7 % / 65.3 % / 15.0 % | 20.2 % / 64.5 % / 15.3 % | 63.0 % |
| 9-70 ppm | 10,080 | 87.0 % / 13.0 % / **0** | 84.7 % / 15.3 % / **0** | **4317** |
| >= 70 ppm | 14,036 | 99.1 % / 0.9 % / **0** | 98.8 % / 1.2 % / **0** | **976** |


