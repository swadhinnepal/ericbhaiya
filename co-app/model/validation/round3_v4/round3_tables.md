# Round 3 (v4) tables

Nested leave-one-house-out: every number below is for a house the model never saw,
with m70/m9 sized on the other 5 houses only (alpha 0.001, against the upper truth). One spot = one generator
spot on one version of the room list (the rooms as CONTAM has them, or a merged version).


**1 kg/h, truth = best estimate, rooms as CONTAM has them (one row per generator spot), app rule**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (28,457 spots) | 6,999 | 9,297 | 12,161 | 16,754 | 11,703 |
| 9-70 ppm (12,546 spots) | **3** | 398 | 12,145 | **2,048** | 10,498 |
| >= 70 ppm (8,997 spots) | **0** | 8 | 8,989 | **344** | 8,653 |
| share of all spots | 14 % | 19 % | 67 % | 38 % | 62 % |

**1 kg/h, truth = best estimate, rooms as CONTAM has them (one row per generator spot), app rule + range policy (fold ranges)**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (28,457 spots) | 4,761 | 11,535 | 12,161 | 16,754 | 11,703 |
| 9-70 ppm (12,546 spots) | **1** | 400 | 12,145 | **2,048** | 10,498 |
| >= 70 ppm (8,997 spots) | **0** | 8 | 8,989 | **344** | 8,653 |
| share of all spots | 10 % | 24 % | 67 % | 38 % | 62 % |

**1 kg/h, truth = best estimate, every version of the room list (merged versions included), app rule**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (108,001 spots) | 26,591 | 34,340 | 47,070 | 63,624 | 44,377 |
| 9-70 ppm (47,954 spots) | **16** | 1,435 | 46,503 | **7,877** | 40,077 |
| >= 70 ppm (34,249 spots) | **0** | 32 | 34,217 | **1,316** | 32,933 |
| share of all spots | 14 % | 19 % | 67 % | 38 % | 62 % |

**1 kg/h, truth = best estimate, every version of the room list (merged versions included), app rule + range policy (fold ranges)**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (108,001 spots) | 19,618 | 41,313 | 47,070 | 63,624 | 44,377 |
| 9-70 ppm (47,954 spots) | **7** | 1,444 | 46,503 | **7,877** | 40,077 |
| >= 70 ppm (34,249 spots) | **0** | 32 | 34,217 | **1,316** | 32,933 |
| share of all spots | 10 % | 22 % | 67 % | 38 % | 62 % |

**0.15 kg/h, truth = best estimate, rooms as CONTAM has them (one row per generator spot), app rule**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (39,984 spots) | 9,382 | 23,300 | 7,302 | 18,730 | 21,254 |
| 9-70 ppm (9,550 spots) | **1** | 342 | 9,207 | **416** | 9,134 |
| >= 70 ppm (466 spots) | **0** | 2 | 464 | **0** | 466 |
| share of all spots | 19 % | 47 % | 34 % | 38 % | 62 % |

**0.15 kg/h, truth = best estimate, rooms as CONTAM has them (one row per generator spot), app rule + range policy (fold ranges)**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (39,984 spots) | 6,094 | 26,588 | 7,302 | 18,730 | 21,254 |
| 9-70 ppm (9,550 spots) | **0** | 343 | 9,207 | **416** | 9,134 |
| >= 70 ppm (466 spots) | **0** | 2 | 464 | **0** | 466 |
| share of all spots | 12 % | 54 % | 34 % | 38 % | 62 % |

**0.15 kg/h, truth = best estimate, every version of the room list (merged versions included), app rule**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (152,063 spots) | 35,260 | 87,263 | 29,540 | 71,221 | 80,842 |
| 9-70 ppm (36,386 spots) | **4** | 1,253 | 35,129 | **1,596** | 34,790 |
| >= 70 ppm (1,755 spots) | **0** | 9 | 1,746 | **0** | 1,755 |
| share of all spots | 19 % | 47 % | 35 % | 38 % | 62 % |

**0.15 kg/h, truth = best estimate, every version of the room list (merged versions included), app rule + range policy (fold ranges)**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (152,063 spots) | 25,350 | 97,173 | 29,540 | 71,221 | 80,842 |
| 9-70 ppm (36,386 spots) | **0** | 1,257 | 35,129 | **1,596** | 34,790 |
| >= 70 ppm (1,755 spots) | **0** | 9 | 1,746 | **0** | 1,755 |
| share of all spots | 13 % | 52 % | 35 % | 38 % | 62 % |

**1 kg/h, truth = upper (max of central, cautious), rooms as CONTAM has them (one row per generator spot), app rule**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (27,495 spots) | 6,999 | 9,257 | 11,239 | 16,179 | 11,316 |
| 9-70 ppm (13,200 spots) | **3** | 436 | 12,761 | **2,606** | 10,594 |
| >= 70 ppm (9,305 spots) | **0** | 10 | 9,295 | **361** | 8,944 |
| share of all spots | 14 % | 19 % | 67 % | 38 % | 62 % |

**1 kg/h, truth = upper (max of central, cautious), rooms as CONTAM has them (one row per generator spot), app rule + range policy (fold ranges)**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (27,495 spots) | 4,761 | 11,495 | 11,239 | 16,179 | 11,316 |
| 9-70 ppm (13,200 spots) | **1** | 438 | 12,761 | **2,606** | 10,594 |
| >= 70 ppm (9,305 spots) | **0** | 10 | 9,295 | **361** | 8,944 |
| share of all spots | 10 % | 24 % | 67 % | 38 % | 62 % |

**1 kg/h, truth = upper (max of central, cautious), every version of the room list (merged versions included), app rule**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (104,348 spots) | 26,591 | 34,197 | 43,560 | 61,424 | 42,924 |
| 9-70 ppm (50,436 spots) | **16** | 1,571 | 48,849 | **10,013** | 40,423 |
| >= 70 ppm (35,420 spots) | **0** | 39 | 35,381 | **1,380** | 34,040 |
| share of all spots | 14 % | 19 % | 67 % | 38 % | 62 % |

**1 kg/h, truth = upper (max of central, cautious), every version of the room list (merged versions included), app rule + range policy (fold ranges)**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (104,348 spots) | 19,618 | 41,170 | 43,560 | 61,424 | 42,924 |
| 9-70 ppm (50,436 spots) | **7** | 1,580 | 48,849 | **10,013** | 40,423 |
| >= 70 ppm (35,420 spots) | **0** | 39 | 35,381 | **1,380** | 34,040 |
| share of all spots | 10 % | 22 % | 67 % | 38 % | 62 % |

**0.15 kg/h, truth = upper (max of central, cautious), rooms as CONTAM has them (one row per generator spot), app rule**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (39,649 spots) | 9,382 | 23,223 | 7,044 | 18,710 | 20,939 |
| 9-70 ppm (9,855 spots) | **1** | 418 | 9,436 | **436** | 9,419 |
| >= 70 ppm (496 spots) | **0** | 3 | 493 | **0** | 496 |
| share of all spots | 19 % | 47 % | 34 % | 38 % | 62 % |

**0.15 kg/h, truth = upper (max of central, cautious), rooms as CONTAM has them (one row per generator spot), app rule + range policy (fold ranges)**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (39,649 spots) | 6,094 | 26,511 | 7,044 | 18,710 | 20,939 |
| 9-70 ppm (9,855 spots) | **0** | 419 | 9,436 | **436** | 9,419 |
| >= 70 ppm (496 spots) | **0** | 3 | 493 | **0** | 496 |
| share of all spots | 12 % | 54 % | 34 % | 38 % | 62 % |

**0.15 kg/h, truth = upper (max of central, cautious), every version of the room list (merged versions included), app rule**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (150,783 spots) | 35,260 | 86,976 | 28,547 | 71,144 | 79,639 |
| 9-70 ppm (37,551 spots) | **4** | 1,538 | 36,009 | **1,673** | 35,878 |
| >= 70 ppm (1,870 spots) | **0** | 11 | 1,859 | **0** | 1,870 |
| share of all spots | 19 % | 47 % | 35 % | 38 % | 62 % |

**0.15 kg/h, truth = upper (max of central, cautious), every version of the room list (merged versions included), app rule + range policy (fold ranges)**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| < 9 ppm (150,783 spots) | 25,350 | 96,886 | 28,547 | 71,144 | 79,639 |
| 9-70 ppm (37,551 spots) | **0** | 1,542 | 36,009 | **1,673** | 35,878 |
| >= 70 ppm (1,870 spots) | **0** | 11 | 1,859 | **0** | 1,870 |
| share of all spots | 13 % | 52 % | 35 % | 38 % | 62 % |

## By group (truth = upper; every version of the room list; with and without the range policy)

**1 kg/h, by rooms visible, app rule**

| g_rooms | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| 1 room | 37,427 | 5 / 6,845 | 5,310 (14 %) | 5 | 18,633 / 30,582 | 229 | 2,117 |
| 2-3 rooms | 31,825 | 5 / 6,009 | 4,362 (14 %) | 4 | 15,640 / 25,816 | 239 | 1,931 |
| 4-6 rooms | 35,367 | 4 / 6,471 | 5,137 (15 %) | 1 | 17,225 / 28,896 | 221 | 1,985 |
| 7-10 rooms | 52,146 | 7 / 9,465 | 7,507 (14 %) | 2 | 25,317 / 42,681 | 357 | 2,978 |
| 11-15 rooms | 33,439 | 18 / 6,630 | 4,291 (13 %) | 4 | 15,594 / 26,809 | 334 | 2,382 |

**1 kg/h, by rooms visible, app rule + range policy**

| g_rooms | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| 1 room | 37,427 | 5 / 6,845 | 3,934 (11 %) | 2 | 18,633 / 30,582 | 229 | 2,117 |
| 2-3 rooms | 31,825 | 5 / 6,009 | 3,456 (11 %) | 2 | 15,640 / 25,816 | 239 | 1,931 |
| 4-6 rooms | 35,367 | 4 / 6,471 | 4,194 (12 %) | 1 | 17,225 / 28,896 | 221 | 1,985 |
| 7-10 rooms | 52,146 | 7 / 9,465 | 6,449 (12 %) | 2 | 25,317 / 42,681 | 357 | 2,978 |
| 11-15 rooms | 33,439 | 18 / 6,630 | 1,592 (5 %) | 0 | 15,594 / 26,809 | 334 | 2,382 |

**1 kg/h, by house size (volume of the unmerged house), app rule**

| g_size | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| < 155 m3 (smaller than any v3 house) | 7,412 | 1 / 1,458 | 1,155 (16 %) | 0 | 3,610 / 5,954 | 15 | 315 |
| 155-300 m3 | 40,720 | 6 / 7,721 | 6,152 (15 %) | 4 | 19,717 / 32,999 | 232 | 2,076 |
| 300-600 m3 | 78,856 | 20 / 15,268 | 10,997 (14 %) | 4 | 38,079 / 63,588 | 658 | 4,832 |
| >= 600 m3 | 63,216 | 12 / 10,973 | 8,303 (13 %) | 8 | 31,003 / 52,243 | 475 | 4,170 |

**1 kg/h, by house size (volume of the unmerged house), app rule + range policy**

| g_size | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| < 155 m3 (smaller than any v3 house) | 7,412 | 1 / 1,458 | 648 (9 %) | 0 | 3,610 / 5,954 | 15 | 315 |
| 155-300 m3 | 40,720 | 6 / 7,721 | 5,779 (14 %) | 0 | 19,717 / 32,999 | 232 | 2,076 |
| 300-600 m3 | 78,856 | 20 / 15,268 | 8,557 (11 %) | 4 | 38,079 / 63,588 | 658 | 4,832 |
| >= 600 m3 | 63,216 | 12 / 10,973 | 4,641 (7 %) | 3 | 31,003 / 52,243 | 475 | 4,170 |

**1 kg/h, by wind speed, app rule**

| g_wind | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| 0 m/s (calm) | 5,696 | 0 / 2,158 | 272 (5 %) | 0 | 2,970 / 3,538 | 169 | 581 |
| 0-0.5 m/s | 22,796 | 0 / 8,807 | 1,317 (6 %) | 0 | 11,549 / 13,989 | 501 | 2,239 |
| 0.5-2 m/s | 74,793 | 8 / 18,325 | 7,078 (9 %) | 0 | 42,514 / 56,468 | 685 | 5,641 |
| 2-10 m/s | 86,919 | 31 / 6,130 | 17,940 (21 %) | 16 | 35,376 / 80,789 | 25 | 2,932 |

**1 kg/h, by wind speed, app rule + range policy**

| g_wind | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| 0 m/s (calm) | 5,696 | 0 / 2,158 | 215 (4 %) | 0 | 2,970 / 3,538 | 169 | 581 |
| 0-0.5 m/s | 22,796 | 0 / 8,807 | 961 (4 %) | 0 | 11,549 / 13,989 | 501 | 2,239 |
| 0.5-2 m/s | 74,793 | 8 / 18,325 | 5,315 (7 %) | 0 | 42,514 / 56,468 | 685 | 5,641 |
| 2-10 m/s | 86,919 | 31 / 6,130 | 13,134 (15 %) | 7 | 35,376 / 80,789 | 25 | 2,932 |

**1 kg/h, by merge kind, app rule**

| g_merge | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| none | 50,000 | 10 / 9,305 | 7,002 (14 %) | 3 | 24,000 / 40,695 | 361 | 2,967 |
| partial | 87,952 | 20 / 16,351 | 12,406 (14 %) | 6 | 42,571 / 71,601 | 638 | 5,286 |
| per_floor | 14,825 | 4 / 2,919 | 1,889 (13 %) | 2 | 7,205 / 11,906 | 152 | 1,023 |
| whole | 37,427 | 5 / 6,845 | 5,310 (14 %) | 5 | 18,633 / 30,582 | 229 | 2,117 |

**1 kg/h, by merge kind, app rule + range policy**

| g_merge | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| none | 50,000 | 10 / 9,305 | 4,762 (10 %) | 1 | 24,000 / 40,695 | 361 | 2,967 |
| partial | 87,952 | 20 / 16,351 | 9,656 (11 %) | 4 | 42,571 / 71,601 | 638 | 5,286 |
| per_floor | 14,825 | 4 / 2,919 | 1,273 (9 %) | 0 | 7,205 / 11,906 | 152 | 1,023 |
| whole | 37,427 | 5 / 6,845 | 3,934 (11 %) | 2 | 18,633 / 30,582 | 229 | 2,117 |

**0.15 kg/h, by rooms visible, app rule**

| g_rooms | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| 1 room | 37,427 | 1 / 387 | 6,849 (18 %) | 1 | 13,277 / 37,040 | 0 | 276 |
| 2-3 rooms | 31,825 | 1 / 299 | 5,769 (18 %) | 1 | 11,009 / 31,526 | 0 | 297 |
| 4-6 rooms | 35,367 | 6 / 366 | 6,675 (19 %) | 0 | 11,680 / 35,001 | 0 | 274 |
| 7-10 rooms | 52,146 | 3 / 542 | 9,818 (19 %) | 0 | 17,250 / 51,604 | 0 | 415 |
| 11-15 rooms | 33,439 | 0 / 276 | 6,153 (18 %) | 2 | 11,340 / 33,163 | 0 | 411 |

**0.15 kg/h, by rooms visible, app rule + range policy**

| g_rooms | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| 1 room | 37,427 | 1 / 387 | 5,025 (13 %) | 0 | 13,277 / 37,040 | 0 | 276 |
| 2-3 rooms | 31,825 | 1 / 299 | 4,502 (14 %) | 0 | 11,009 / 31,526 | 0 | 297 |
| 4-6 rooms | 35,367 | 6 / 366 | 5,364 (15 %) | 0 | 11,680 / 35,001 | 0 | 274 |
| 7-10 rooms | 52,146 | 3 / 542 | 8,309 (16 %) | 0 | 17,250 / 51,604 | 0 | 415 |
| 11-15 rooms | 33,439 | 0 / 276 | 2,150 (6 %) | 0 | 11,340 / 33,163 | 0 | 411 |

**0.15 kg/h, by house size (volume of the unmerged house), app rule**

| g_size | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| < 155 m3 (smaller than any v3 house) | 7,412 | 2 / 143 | 1,442 (19 %) | 0 | 2,059 / 7,269 | 0 | 25 |
| 155-300 m3 | 40,720 | 5 / 490 | 7,772 (19 %) | 0 | 12,859 / 40,230 | 0 | 266 |
| 300-600 m3 | 78,856 | 4 / 755 | 14,663 (19 %) | 4 | 27,712 / 78,101 | 0 | 789 |
| >= 600 m3 | 63,216 | 0 / 482 | 11,387 (18 %) | 0 | 21,926 / 62,734 | 0 | 593 |

**0.15 kg/h, by house size (volume of the unmerged house), app rule + range policy**

| g_size | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| < 155 m3 (smaller than any v3 house) | 7,412 | 2 / 143 | 792 (11 %) | 0 | 2,059 / 7,269 | 0 | 25 |
| 155-300 m3 | 40,720 | 5 / 490 | 7,299 (18 %) | 0 | 12,859 / 40,230 | 0 | 266 |
| 300-600 m3 | 78,856 | 4 / 755 | 11,110 (14 %) | 0 | 27,712 / 78,101 | 0 | 789 |
| >= 600 m3 | 63,216 | 0 / 482 | 6,149 (10 %) | 0 | 21,926 / 62,734 | 0 | 593 |

**0.15 kg/h, by wind speed, app rule**

| g_wind | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| 0 m/s (calm) | 5,696 | 0 / 118 | 433 (8 %) | 0 | 3,282 / 5,578 | 0 | 184 |
| 0-0.5 m/s | 22,796 | 0 / 576 | 1,946 (9 %) | 0 | 12,903 / 22,220 | 0 | 581 |
| 0.5-2 m/s | 74,793 | 5 / 993 | 10,160 (14 %) | 4 | 33,478 / 73,800 | 0 | 875 |
| 2-10 m/s | 86,919 | 6 / 183 | 22,725 (26 %) | 0 | 14,893 / 86,736 | 0 | 33 |

**0.15 kg/h, by wind speed, app rule + range policy**

| g_wind | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| 0 m/s (calm) | 5,696 | 0 / 118 | 328 (6 %) | 0 | 3,282 / 5,578 | 0 | 184 |
| 0-0.5 m/s | 22,796 | 0 / 576 | 1,390 (6 %) | 0 | 12,903 / 22,220 | 0 | 581 |
| 0.5-2 m/s | 74,793 | 5 / 993 | 7,442 (10 %) | 0 | 33,478 / 73,800 | 0 | 875 |
| 2-10 m/s | 86,919 | 6 / 183 | 16,190 (19 %) | 0 | 14,893 / 86,736 | 0 | 33 |

**0.15 kg/h, by merge kind, app rule**

| g_merge | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| none | 50,000 | 3 / 496 | 9,383 (19 %) | 1 | 16,480 / 49,504 | 0 | 436 |
| partial | 87,952 | 7 / 865 | 16,399 (19 %) | 1 | 29,466 / 87,087 | 0 | 773 |
| per_floor | 14,825 | 0 / 122 | 2,633 (18 %) | 1 | 5,333 / 14,703 | 0 | 188 |
| whole | 37,427 | 1 / 387 | 6,849 (18 %) | 1 | 13,277 / 37,040 | 0 | 276 |

**0.15 kg/h, by merge kind, app rule + range policy**

| g_merge | spots | >= 70 ppm: not Higher / all | Lower calls (share) | Lower but >= 9 ppm | false Higher (of < 70) | 20 ft rule: >= 70 called OK | 20 ft rule: OK but >= 9 |
|---|---|---|---|---|---|---|---|
| none | 50,000 | 3 / 496 | 6,094 (12 %) | 0 | 16,480 / 49,504 | 0 | 436 |
| partial | 87,952 | 7 / 865 | 12,508 (14 %) | 0 | 29,466 / 87,087 | 0 | 773 |
| per_floor | 14,825 | 0 / 122 | 1,723 (12 %) | 0 | 5,333 / 14,703 | 0 | 188 |
| whole | 37,427 | 1 / 387 | 5,025 (13 %) | 0 | 13,277 / 37,040 | 0 | 276 |

## Per held-out house (app rule, 1 kg/h, upper truth, all versions)

| house | spots | >= 70 not Higher / all | Lower | Lower but >= 9 | m70 / m9 this fold got |
|---|---|---|---|---|---|
| DH-A_(1) | 30,846 | 0 / 5,708 | 4,874 | 4 | x104.4 / x56.3 |
| DH-A_(2) | 31,438 | 0 / 5,118 | 4,624 | 3 | x91.5 / x61.4 |
| DH-B_(1) | 32,323 | 7 / 5,997 | 4,527 | 0 | x96.3 / x62.3 |
| DH-B_(2) | 32,654 | 28 / 6,472 | 3,978 | 1 | x89.4 / x75.0 |
| DH-C_(1) | 32,445 | 0 / 6,647 | 4,126 | 8 | x92.9 / x58.0 |
| MH-A_(1) | 30,498 | 4 / 5,478 | 4,478 | 0 | x90.9 / x82.6 |

## Accuracy (rooms of held-out houses, unmerged)

median error x1.95, 9 in 10 within x9.2, Spearman rooms 0.860, spots 0.901

All versions (merged rooms included): median x1.94, Spearman rooms 0.867, spots 0.901

Rows blocked by the range policy in the leave-one-house-out test (feature: rows): f_house_n_rooms 143350, f_room_floor_z_m 90571, f_house_volume_m3 11276, f_room_area_m2 6770, f_room_ext_wall_len_m 6510, f_house_ext_wall_len_m 2151, f_room_volume_m3 130, f_plume_house_max_ppm 116, f_gen_dist_open_win_m 34, f_plume_house_mean_ppm 26, f_plume_openwin_flux 19, f_house_open_win_area_m2 18, f_plume_room_max_ppm 17, f_plume_house_windward_ppm 7, f_plume_room_win_ppm 4, f_plume_room_mean_ppm 2, f_room_open_win_area_m2 1, f_plume_room_windward_ppm 1
