# Wind-shadow check: results

Run 2026-12-18 09:24:39 to 2026-12-18 09:28:24 UTC (Dec 18 2026). Package F1-D.
Pre-registration: `PREREGISTRATION.md`, written 2026-12-18 09:22:09 UTC
(sha256 b63b74c0b4ecd6d6...), before the frozen houses were touched with the check.
Script: `eval_wind_shadow.py`. Every number below: `results.json`. Log: `eval.log`.

**Read this first.** The check is **post-hoc**: it was designed after the misses were known. Everything
here is **simulation** (NIST CONTAM plus the team's plume formula), nothing was measured in a house.
There are only **5 distinct simulated spots** where Heme's rule said Lower risk at 9 ppm or more
(3 on the development houses, 2 on the never-seen townhouses; none reached 70 ppm). The check
removes those 5. It cannot be shown to catch a miss nobody has seen yet.

## The check (as pre-registered, unchanged)
A spot the rule calls GREEN becomes YELLOW in a given weather when, in the feature rows the model gets:
wind >= 0.5 m/s **and** the largest `f_gen_downwind_room` over the rooms <= 0 (the generator is
downwind of every room) **and** `f_house_n_open_win` >= 1. RED is never changed.

"Downwind of every room" is a wide area: every spot from which no room lies in the direction the
wind blows, so beside-and-behind spots count too, not only the strip straight behind the house.
On the frozen houses the three conditions hold for 13,379 of 60,000 spots
(22.3 %; 57,305 of 229,956 spot versions over every merged room list).

## Verdict against the pre-registered criteria

| criterion | result | pass |
|---|---|---|
| (a) rule + check alone: GREEN with truth >= 9 ppm is 0 at 1 and 0.45 kg/h, rooms as CONTAM has them and every merged version | 1 kg/h: **0** (0); 0.45 kg/h: **0** (0). Plain rule: 2 (5) and 1 (2) | **yes** |
| (b) it stays 0 at 3 and 1.5 kg/h | 3 kg/h: **0** (0); 1.5 kg/h: **0** (0) | **yes** |
| (c) at 3 kg/h the check keeps at least 40 % of the truly-under-9 GREEN spots, rooms as CONTAM has them and every merged version | **45.9 %** (1,864 of 4,057); every merged version **41.7 %** (6,534 of 15,653) | **yes** |

All three hold, so by the pre-registered rule **the Swift part ships** (`Services/WindShadowGate.swift`).

How much weight this carries:
- **(a) was expected to pass.** The published description of the 2 frozen misses already said
  "generator downwind of the house", with their wind speeds and open counts. What was not known
  before the run was the exact `f_gen_downwind_room` in every room and merged room list (all <= -0.92).
- **(b) could only fail through a coding error**: the plain rule already had 0 there and the check
  only removes green.
- **(c) is the one open question, and it passed narrowly** over the merged room lists
  (41.7 % against a 40 % line).

## Step 1. Development houses: the judge's numbers reproduced
`round3_v4/predictions/v4_spots.parquet` joined with `data/features/rooms_v4.parquet` on `merge_id|case_id`
(1 kg/h, `ans_policy_1`). Every merged version: 19,625 GREEN, 7 with truth >= 9 ppm
(3 distinct spots); the check removes 8,731 GREEN
(44.5 %), 7 of 7 of the misses, and keeps 10,894 of the 19,618 truly-low GREEN (55.5 %).
Rooms as CONTAM has them: 4,762 GREEN, 1 miss, 1,986 removed, 0 misses left.
These equal the judge's exploratory numbers (`/home/user/f1_scratch/dev3.py`); the script asserts them.

| merge, case | house | distance | truth | model | wind | largest f_gen_downwind_room | open |
|---|---|---|---|---|---|---|---|
| merge 0, case 6536 | DH-A_(1) | 7.2 m | 17.02 ppm | 0.1245 ppm | 5.21 m/s | -0.7964 | 2 |
| merge 1, case 6536 | DH-A_(1) | 7.2 m | 17.02 ppm | 0.1328 ppm | 5.21 m/s | -0.7964 | 2 |
| merge 2, case 6536 | DH-A_(1) | 7.2 m | 17.02 ppm | 0.1371 ppm | 5.21 m/s | -0.7964 | 2 |
| merge 3, case 6536 | DH-A_(1) | 7.2 m | 17.02 ppm | 0.1483 ppm | 5.21 m/s | -0.9056 | 2 |
| merge 2, case 15797 | DH-B_(2) | 6.83 m | 24.05 ppm | 0.08 ppm | 2.28 m/s | -0.9964 | 2 |
| merge 1, case 36000 | DH-A_(2) | 7.58 m | 17.35 ppm | 0.1218 ppm | 4.41 m/s | -0.892 | 4 |
| merge 3, case 36000 | DH-A_(2) | 7.58 m | 17.35 ppm | 0.1146 ppm | 4.41 m/s | -0.9661 | 4 |

## Step 2. Frozen houses, plain rule: the published tables reproduced
The copied `frozen_rates_eval.py` code gives all 84 tables of
`../frozen_house/rates_results.json` exactly (every count, every rate, every variant, merge 0 and every
merged version). The script asserts this before the check is looked at.

## Step 3. Frozen houses with the check
60,000 spots on the 6 never-seen NIST attached houses, rooms as CONTAM has them; in brackets every
merged version of the room list (229,956 spot versions). Truth = CONTAM worst room x rate.

### Rule + check alone (the pre-registered comparison)
| rate (kg/h) | GREEN, plain rule | GREEN, rule + check | truly < 9 ppm: before | after | kept | truth >= 9 ppm: before | after | truth >= 70 ppm: before | after |
|---|---|---|---|---|---|---|---|---|---|
| 3 | 4,057 (15,653) | 1,864 (6,534) | 4,057 (15,653) | 1,864 (6,534) | 45.9 % (41.7 %) | 0 (0) | **0** (0) | 0 (0) | 0 (0) |
| 1.5 | 5,422 (20,897) | 2,783 (10,077) | 5,422 (20,897) | 2,783 (10,077) | 51.3 % (48.2 %) | 0 (0) | **0** (0) | 0 (0) | 0 (0) |
| 1 | 7,221 (27,885) | 4,055 (14,858) | 7,219 (27,880) | 4,055 (14,858) | 56.2 % (53.3 %) | 2 (5) | **0** (0) | 0 (0) | 0 (0) |
| 0.45 | 7,475 (28,788) | 4,229 (15,473) | 7,474 (28,786) | 4,229 (15,473) | 56.6 % (53.8 %) | 1 (2) | **0** (0) | 0 (0) | 0 (0) |
| 0.225 | 8,757 (33,546) | 5,184 (18,926) | 8,757 (33,546) | 5,184 (18,926) | 59.2 % (56.4 %) | 0 (0) | **0** (0) | 0 (0) | 0 (0) |
| 0.15 | 9,478 (36,370) | 5,731 (21,030) | 9,478 (36,370) | 5,731 (21,030) | 60.5 % (57.8 %) | 0 (0) | **0** (0) | 0 (0) | 0 (0) |

### What the check removed
| rate | GREEN the check turned to Warning | of them truly >= 9 ppm | of them truly < 9 ppm (the cost) |
|---|---|---|---|
| 3 | 2,193 (9,119) | 0 (0) | 2,193 (9,119) |
| 1.5 | 2,639 (10,820) | 0 (0) | 2,639 (10,820) |
| 1 | 3,166 (13,027) | 2 (5) | 3,164 (13,022) |
| 0.45 | 3,246 (13,315) | 1 (2) | 3,245 (13,313) |
| 0.225 | 3,573 (14,620) | 0 (0) | 3,573 (14,620) |
| 0.15 | 3,747 (15,340) | 0 (0) | 3,747 (15,340) |

At the app's default rate (3 kg/h) and at 1.5 kg/h **every spot the check turned to Warning was truly
under 9 ppm**: there was no miss there to remove. The benefit is at 1 and 0.45 kg/h only.

### With the app's other checks
In the band rows the wind-shadow check is applied the way the app applies it: at the forecast wind and
at every turned wind. "Without" is the published `RESULTS_rates.md` number.

| rate | other checks | GREEN truly < 9 ppm, without the wind-shadow check | with it | GREEN >= 9 ppm, without | with | GREEN >= 70 ppm, with |
|---|---|---|---|---|---|---|
| 3 | rule only | 4,057 (15,653) | 1,864 (6,534) | 0 (0) | 0 (0) | 0 (0) |
| 3 | + wind band, north 0 deg | 2,909 (11,125) | 883 (3,166) | 0 (0) | 0 (0) | 0 (0) |
| 3 | + wind band, north 30 deg | 1,258 (4,733) | 299 (1,135) | 0 (0) | 0 (0) | 0 (0) |
| 3 | + house gates (basement as coded) | 743 (2,960) | 329 (1,206) | 0 (0) | 0 (0) | 0 (0) |
| 3 | + house gates + band 30 deg | 248 (936) | 70 (274) | 0 (0) | 0 (0) | 0 (0) |
| 3 | + named basement only + band 30 deg | 1,119 (4,180) | 269 (1,012) | 0 (0) | 0 (0) | 0 (0) |
| 1.5 | rule only | 5,422 (20,897) | 2,783 (10,077) | 0 (0) | 0 (0) | 0 (0) |
| 1.5 | + wind band, north 0 deg | 4,014 (15,417) | 1,507 (5,491) | 0 (0) | 0 (0) | 0 (0) |
| 1.5 | + wind band, north 30 deg | 1,744 (6,750) | 434 (1,721) | 0 (0) | 0 (0) | 0 (0) |
| 1.5 | + house gates (basement as coded) | 1,081 (4,177) | 543 (2,009) | 0 (0) | 0 (0) | 0 (0) |
| 1.5 | + house gates + band 30 deg | 347 (1,341) | 96 (396) | 0 (0) | 0 (0) | 0 (0) |
| 1.5 | + named basement only + band 30 deg | 1,512 (5,836) | 377 (1,513) | 0 (0) | 0 (0) | 0 (0) |
| 1 | rule only | 7,219 (27,880) | 4,055 (14,858) | 2 (5) | 0 (0) | 0 (0) |
| 1 | + wind band, north 0 deg | 5,759 (22,194) | 2,519 (9,217) | 2 (4) | 0 (0) | 0 (0) |
| 1 | + wind band, north 30 deg | 3,061 (11,752) | 846 (3,315) | 1 (1) | 0 (0) | 0 (0) |
| 1 | + house gates (basement as coded) | 1,524 (5,827) | 875 (3,190) | 0 (0) | 0 (0) | 0 (0) |
| 1 | + house gates + band 30 deg | 650 (2,470) | 195 (776) | 0 (0) | 0 (0) | 0 (0) |
| 1 | + named basement only + band 30 deg | 2,604 (9,976) | 730 (2,862) | 0 (0) | 0 (0) | 0 (0) |
| 0.45 | rule only | 7,474 (28,786) | 4,229 (15,473) | 1 (2) | 0 (0) | 0 (0) |
| 0.45 | + wind band, north 0 deg | 5,978 (23,069) | 2,650 (9,716) | 1 (1) | 0 (0) | 0 (0) |
| 0.45 | + wind band, north 30 deg | 3,260 (12,469) | 912 (3,539) | 1 (1) | 0 (0) | 0 (0) |
| 0.45 | + house gates (basement as coded) | 1,572 (6,012) | 907 (3,310) | 0 (0) | 0 (0) | 0 (0) |
| 0.45 | + house gates + band 30 deg | 699 (2,644) | 212 (833) | 0 (0) | 0 (0) | 0 (0) |
| 0.45 | + named basement only + band 30 deg | 2,772 (10,561) | 786 (3,054) | 0 (0) | 0 (0) | 0 (0) |
| 0.225 | rule only | 8,757 (33,546) | 5,184 (18,926) | 0 (0) | 0 (0) | 0 (0) |
| 0.225 | + wind band, north 0 deg | 7,238 (27,829) | 3,453 (12,614) | 0 (0) | 0 (0) | 0 (0) |
| 0.225 | + wind band, north 30 deg | 4,324 (16,542) | 1,277 (4,946) | 0 (0) | 0 (0) | 0 (0) |
| 0.225 | + house gates (basement as coded) | 1,898 (7,136) | 1,165 (4,165) | 0 (0) | 0 (0) | 0 (0) |
| 0.225 | + house gates + band 30 deg | 947 (3,571) | 293 (1,126) | 0 (0) | 0 (0) | 0 (0) |
| 0.225 | + named basement only + band 30 deg | 3,658 (13,894) | 1,089 (4,206) | 0 (0) | 0 (0) | 0 (0) |
| 0.15 | rule only | 9,478 (36,370) | 5,731 (21,030) | 0 (0) | 0 (0) | 0 (0) |
| 0.15 | + wind band, north 0 deg | 7,986 (30,583) | 3,951 (14,360) | 0 (0) | 0 (0) | 0 (0) |
| 0.15 | + wind band, north 30 deg | 4,985 (19,025) | 1,524 (5,849) | 0 (0) | 0 (0) | 0 (0) |
| 0.15 | + house gates (basement as coded) | 2,061 (7,774) | 1,294 (4,666) | 0 (0) | 0 (0) | 0 (0) |
| 0.15 | + house gates + band 30 deg | 1,095 (4,109) | 346 (1,318) | 0 (0) | 0 (0) | 0 (0) |
| 0.15 | + named basement only + band 30 deg | 4,169 (15,791) | 1,279 (4,887) | 0 (0) | 0 (0) | 0 (0) |

**The cost in plain numbers, 3 kg/h, every check on (house gates + band 30 degrees):** Lower risk falls
from 248 to 70 of 60,000 never-seen spots (0.41 % to 0.12 %), all on one house.
With no basement gate and the band at 30 degrees: 1,258 to 299. The app already answers Warning almost
everywhere; with this check it does so even more often.

> *Note added 18 Dec 2026 (F3-B; the lines above are unchanged):* "answers Warning almost everywhere" is loose. For
> these same 60,000 spots at 3 kg/h with every check on, `../wind_shadow_paired/RESULTS.md` (section 3, by-answer table)
> gives High risk 39,181, Warning 20,749, Lower risk 70: High risk was the most common answer. Of the 60,000 spots,
> 22,455 are at 6.1 m (20 ft) or more, the only ones green is allowed for (`../frozen_house/data/rooms_frozen_ah.parquet`,
> merge 0); all 70 green are on AH-A_(2), 70 of its 3,851 such spots. Both recounted by `../app_claims/check_claims.py`.

### Per house, 3 kg/h, rooms as CONTAM has them (GREEN spots)
| house | truly < 9 ppm spots | GREEN, rule only | + wind-shadow check | + check + band 30 deg | + check + house gates + band 30 deg |
|---|---|---|---|---|---|
| AH-A_(1) | 4,886 | 1,077 | 485 | 81 | 0 |
| AH-A_(2) | 5,132 | 743 | 329 | 70 | 70 |
| AH-B_(1) | 5,679 | 907 | 457 | 72 | 0 |
| AH-B_(2) | 4,814 | 707 | 304 | 46 | 0 |
| AH-C_(1) | 5,026 | 0 | 0 | 0 | 0 |
| AH-C_(2) | 5,588 | 623 | 289 | 30 | 0 |

### The dangerous greens of the plain rule, with the check's three inputs
| rate | room list | house | case | distance | truth | model, worst room | wind | largest f_gen_downwind_room | open | check blocks |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | merge 0 | AH-A_(1) | 3284 | 7.8 m | 10.08 ppm | 0.1073 ppm | 3.36 m/s | -0.9206 | 3 | yes |
| 1 | merge 1 | AH-A_(1) | 3284 | 7.8 m | 10.08 ppm | 0.1016 ppm | 3.36 m/s | -0.9206 | 3 | yes |
| 1 | merge 2 | AH-A_(1) | 3284 | 7.8 m | 10.08 ppm | 0.0795 ppm | 3.36 m/s | -0.9206 | 3 | yes |
| 1 | merge 3 | AH-A_(1) | 3284 | 7.8 m | 10.08 ppm | 0.1083 ppm | 3.36 m/s | -0.9941 | 3 | yes |
| 1 | merge 0 | AH-C_(2) | 15263 | 8.61 m | 22.16 ppm | 0.1041 ppm | 2.56 m/s | -0.9411 | 4 | yes |
| 0.45 | merge 0 | AH-C_(2) | 15263 | 8.61 m | 9.97 ppm | 0.0468 ppm | 2.56 m/s | -0.9411 | 4 | yes |
| 0.45 | merge 3 | AH-C_(2) | 15263 | 8.61 m | 9.97 ppm | 0.0646 ppm | 2.56 m/s | -0.989 | 4 | yes |

Development and frozen together: in all 5 distinct spots the generator was 6.8 to 8.6 m from the
house, the wind 2.3 to 5.2 m/s, 2 to 4 openings open, and `f_gen_downwind_room` at most -0.80 in
every room. The model said 0.05 to 0.15 ppm; the simulation said 10 to 24 ppm.

## Departures from the pre-registration
- **`feature_order.json` hash.** The copied script expected sha256 42f89e68...; the file is now
  ebfa04f1... because `model/update_rule_metadata.py` added descriptive rule notes on Dec 17 23:18 UTC
  (recorded in `model/MANIFEST.json`). The first run stopped at that assertion before reading any
  data. The script now accepts either hash; step 2 shows that what it reads from the file still
  gives the published tables exactly. The model file is unchanged (e52ba5b2...).
- `Pool(4)` became `Pool(2)` (shared machine). No effect on results.
- Nothing else. No threshold was changed and no other check was tried on the frozen houses.

## How the app applies it (CoreMLPredictor.swift)
- After every older rule and gate, so red is exactly what it was (including the High risk that an
  indoor-temperature end can give). The check is read from the same feature rows the model gets.
- For the spot: at its own weather, at each indoor-temperature end and at each turned wind. The
  Warning names the check only when the spot would be Lower risk without it.
- For the yard map: no square is green when the check blocks it in any forecast hour, at an
  indoor-temperature end or at a turned wind.
- Differences from this simulation: the app's green floor is 6.4 m (6.1 m here), and the app counts
  the windows and doors the user marked open.

## Limits
- **Simulation only.** No real house, no real CO reading.
- **Post-hoc, 5 distinct spots.** The check was fitted to the pattern of the misses it is tested on.
  The 9 candidate checks tried on development data all removed 7 of 7 development misses, so this
  result does not show that this check is the right one, only that it is one that works on these.
- **No independent miss exists to test it on.** A pass means "removes the known misses at this
  cost", not "the blind spot is closed". A wind-shadow miss with every window closed, or in wind
  under 0.5 m/s, would not be caught; none has been seen in the simulations.
- **Attached townhouses only** for the never-seen test (NIST's release has no never-seen detached house).
- **Why the model is wrong there is not fixed.** The model still under-predicts in the wind shadow;
  the check only stops Heme from calling those spots Lower risk.

## Two plain sentences the app could show (proposed; not added to any screen by this package)
1. "The few times Heme's tests called a spot Lower risk when the simulation reached 9 ppm or more, the
   generator was downwind of the house with a window or door open."
2. "Heme now shows Warning in that case. This check was added after those misses were found, and it
   has only been tested in simulations."

The shown reason in the app (Warning headline, `WindShadowGate.reason`): "The generator is downwind of
the house with a window or door open. In tests like this Heme's estimate was far too low, so it shows
Warning."

## Note added 2026-12-18 (F2-C): an independent miss now exists
The Limits line "No independent miss exists to test it on" is out of date. The paired-spot runs
(`../paired_spots/`, run 09:25 to 09:27 UTC, after this check was pre-registered at 09:22 UTC, and never used to
design it) hold one Lower-risk miss: 9.43 ppm at 1 kg/h (AH-B (2), 24.8 ft out, wind 9.33 m/s, 3 windows or doors
open). This check blocks it in all 3 versions of its room list, also with the wind band; the basement gate blocks it
too; the wind band alone does not. That analysis is post-hoc, not pre-registered, and it is one case: it does not show
the blind spot is closed. Details and numbers: `../wind_shadow_paired/RESULTS.md` and `results.json` there.
