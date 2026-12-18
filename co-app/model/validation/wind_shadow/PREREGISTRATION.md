# Wind-shadow check: pre-registration

Written **2026-12-18 09:22 UTC**, before anything was computed on the frozen houses (NIST attached
houses AH-*) with this check. Package F1-D. The `date -u` stamp at the end is the time of writing.
This file is not edited after the frozen run; anything that has to be added goes in `RESULTS.md`.

## What this is, and what it is not
- **Post-hoc.** The check was designed after the misses were known. It is not a prediction made blind.
- **Simulation only.** Truth is NIST CONTAM plus the team's plume formula, as in every other validation
  here. Nothing was measured in a real house.
- **Very few known misses.** Heme's rule has called a spot Lower risk at 9 ppm or more in
  **5 distinct simulated spots**: 3 on the development houses (cases 6536, 15797, 36000; 7 counting
  every merged version of the room list) and 2 on the frozen houses (10.1 and 22.2 ppm at 1 kg/h;
  5 counting merged versions, 4 of them versions of one spot). The plan's "9 known cases" is 7 + 2.
  None reached 70 ppm.
- The check can only turn Lower risk into Warning. Model 3.0, its 30 inputs, the 9 ppm line, m9,
  the red rule (k = 3) and every existing green gate stay as they are.

## What was already known when this was written
Development data (used to design the check; the frozen houses were not):
- The judge's exploratory script `/home/user/f1_scratch/dev3.py` (development spots only,
  `round3_v4/predictions/v4_spots.parquet` joined with `data/features/rooms_v4.parquet`) tried
  **9 candidate checks**. Every one of them removed 7 of 7 development misses. The one fixed below
  removed 8,731 of 19,625 development greens (44.5 %); the others removed 17 % to 71 %. So the
  7 of 7 is not evidence that this check is better than the others, and with 3 distinct spots it
  could hardly have been anything else.
- I re-ran that script once, unchanged, before writing this (development data only).

Frozen houses (published before this package, `../frozen_house/RESULTS.md` section 2 and
`RESULTS_rates.md` section 3):
- The 2 frozen misses are described as "generator downwind of the house", wind 3.4 and 2.6 m/s,
  3 and 4 openings open. So **two of the check's three conditions are already known to hold for
  both, and the third is described in words.** Criterion (a) is therefore expected to pass for the
  rooms as CONTAM has them. That is a consistency check, not an independent confirmation.
- Not known: the value of `f_gen_downwind_room` in each room of those spots and of their merged
  versions (on the development houses it changed with merging), and what the check costs on the
  frozen houses (criterion (c)). No feature of the frozen houses has been read for this package
  before this file was written; only column names were listed.
- The frozen houses hold no other miss. **Whether the check would catch a new, unseen miss cannot
  be tested with the data that exists.**

## The check (fixed; no threshold will be changed after the frozen run)
For one spot (one generator position, one version of the room list, one weather), using the
feature rows the model is given, one row per room, values as stored (64-bit, no rounding):

    blocks = (wind >= 0.5) AND (down <= 0) AND (n_open >= 1)
    wind   = f_wind_speed_ms          (the same in every row; the largest is taken)
    down   = the largest f_gen_downwind_room over the spot's rooms
             (<= 0 in every room: the wind does not blow from the generator toward any room,
              so the generator is downwind of every room)
    n_open = f_house_n_open_win       (open windows and doors; the same in every row; the largest is taken)

A spot the shipping rule calls GREEN becomes YELLOW when `blocks` is true. RED and YELLOW are
never changed. A spot with no rows is not blocked by this check (it is not GREEN anyway).

## Data, model, rule (all unchanged)
- Frozen spots: `../frozen_house/data/rooms_frozen_ah.parquet` (60,000 cases, 229,956 spot
  versions over every merged room list). Truth = `y_peak_ppm_upper` (CONTAM worst room, larger of
  the central and cautious plume) x rate.
- Model `model/genspot_xgb.json` (sha256 e52ba5b2...), `model/feature_order.json` (42f89e68...).
- Shipping rule exactly as in `../frozen_house/scripts/frozen_rates_eval.py` (copied, not edited):
  RED if d < 0.9144 m or worst x q >= 9; GREEN if d >= 6.1 m and worst x q x m9 < 9 and
  wind <= 10 m/s and the range policy does not block; else YELLOW. m9 as the app picks it.
- Rates: 3, 1.5, 1, 0.45, 0.225, 0.15 kg/h.

## Order of work (the script stops if a step fails)
1. Development: reproduce the judge's numbers (19,625 greens, 7 at 9 ppm or more, the check
   removes 7 of 7 and 8,731 greens).
2. Frozen, plain rule: every table of the copied script must equal the published
   `../frozen_house/rates_results.json` exactly (all 84 tables), before the check is added.
3. Frozen, with the check: the tables below.

## Pass criteria
"Rule + check alone" = the shipping rule, then this check, without the wind band or the house gates.
"Dangerous green" = GREEN with truth x rate >= 9 ppm.

- **(a)** Dangerous greens with rule + check alone are **0 at 1 kg/h and 0 at 0.45 kg/h**, for the
  rooms as CONTAM has them (merge 0, 60,000 spots) **and** over every merged version (229,956).
  (Plain rule, published: 2 and 5 at 1 kg/h; 1 and 2 at 0.45 kg/h.)
- **(b)** Dangerous greens with rule + check alone stay **0 at 3 kg/h and 0 at 1.5 kg/h**, merge 0
  and every merged version. (The plain rule already has 0 there and the check only removes green,
  so (b) can only fail through a coding error. It is a guard, not evidence.)
- **(c)** At 3 kg/h the check keeps **at least 40 %** of the GREEN spots with truth x 3 < 9 ppm
  that the plain rule gives: kept / before >= 0.40, for merge 0 (before = 4,057, published)
  **and** over every merged version. Both must hold. (The plan's wording does not say which room
  list; requiring both is fixed here, before the run.)

**The Swift part ships only if (a), (b) and (c) all hold.** If any fails: no Swift change, no
other check is tried on the frozen houses in this package, and the result is reported as
"not shipped" with the numbers.

## Also reported (not pass criteria)
- For every rate, merge 0 and every merged version: GREEN before and after, GREEN with truth at
  9 or more and at 70 or more, GREEN of the truly-under-9 spots, with:
  the check alone; the check + wind band (north error 30 and 0 degrees); the check + house gates;
  the check + house gates + band 30 degrees; the check + named basement only + band 30 degrees.
- In the band variants the check is applied the way the app would apply it: at the forecast wind
  **and** at every turned wind (a spot must be GREEN and not blocked at every turn). The turned
  feature rows come from the unchanged pipeline, as in the copied script.
- Per house at 3 kg/h: GREEN before and after.
- How many of the GREEN spots the check blocks were truly at 9 ppm or more (hits) and how many
  were truly under 9 (the cost), per rate.
- The check's three inputs for each dangerous green of the plain rule.

## Limits that will be stated whatever the result
Simulation only; attached townhouses only (no never-seen detached house exists in NIST's release);
post-hoc; 5 distinct known misses; a pass here means "removes the misses we already knew and
costs this much", not "the blind spot is closed".

Fri Dec 18 09:22:08 UTC 2026
