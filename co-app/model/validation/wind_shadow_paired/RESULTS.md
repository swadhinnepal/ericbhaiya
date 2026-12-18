# The downwind check against a miss it never saw, and what each answer meant (F2-C)

Every number below is in `results.json` beside this file (made by `eval.py`; printout in `eval.log`).
**Computer simulation only** (NIST CONTAM plus the team's outdoor-CO formula). Nothing here was measured in a house.

**Read this first: this is not pre-registered.** The F2 judge looked at the rooms-as-CONTAM-has-them result first
(read-only, `/home/user/f2_scratch/miss2.py`, file time 10:07:37 UTC). This folder reproduces it and extends it. What
makes it worth reporting is the order of the two earlier packages (file times, 2026-12-18, UTC, in `results.json`):

| what | time (UTC) |
|---|---|
| the check written down in the F1 plan (`/home/user/audit/F1_plan.md`, section F1-D) | 08:51:46 |
| `../wind_shadow/PREREGISTRATION.md` (the check fixed, thresholds included) | 09:22:09 |
| `../paired_spots/PREREGISTRATION.md` | 09:25:22 |
| paired-spot CONTAM runs: start, first chunk done, all done | 09:25:26, 09:25:41, 09:26:51 |
| paired-spot scores (`results.json`, local work folder) | 09:27:05 |

So the paired-spot runs did not exist when the check was fixed, and they were never used to design it. The check is
applied here exactly as pre-registered: wind at least 0.5 m/s, the largest `f_gen_downwind_room` over the rooms at
most 0 (the generator is downwind of every room), and at least 1 window or door open. No threshold was changed and
no other check was tried.

## 1. The one Lower-risk miss in the paired-spot runs, and which checks block it

The paired-spot test: 3,000 settings on the 6 never-seen NIST townhouse plans, each with a generator at the same
distance (6.1 to 15 m, 20 to 49 ft) in front of and behind the house: 6,000 spots. With the plain rule (no wind band,
no house gates) at 1 kg/h, 1 of 1,794 Lower-risk spots was at 9 ppm or more in the simulation:

| house | distance | wind | windows or doors open | Heme's estimate | simulation | largest `f_gen_downwind_room` | lowest room floor |
|---|---|---|---|---|---|---|---|
| AH-B (2), pair 1,329 (case 2,659) | 7.56 m (24.8 ft) | 9.33 m/s | 3 | 0.124 ppm | 9.43 ppm | -0.8149 | -2.9 m |

The other spot of that pair was Warning. At 3 kg/h this spot is Warning (simulation 28.28 ppm), and no Lower-risk spot
reached 9 ppm.

The spot has 3 versions of its room list (the rooms as CONTAM has them, and 2 merged versions, as a scan might merge
rooms). The plain rule says Lower risk in all 3. What each check does, 1 kg/h:

| room list | rooms | estimate | downwind check | basement gate (lowest floor below -0.5 m) | wind band alone, north error 0 deg | wind band alone, 30 deg | every check on |
|---|---|---|---|---|---|---|---|
| as CONTAM has them | 9 | 0.124 ppm | blocks | blocks | does not block | does not block | Warning |
| merged 1 | 4 | 0.104 ppm | blocks | blocks | does not block | does not block | Warning |
| merged 2 | 3 | 0.106 ppm | blocks | blocks | does not block | does not block | Warning |

**Verdict.** The downwind check catches this miss in every version of the room list, alone and together with the
wind band at 0 and at 30 degrees (the check applied at the forecast wind and at every turned wind, as the app does).
The basement gate also blocks it, because AH-B (2) has a room floor at -2.9 m; that gate depends on the house having a
basement and on the scan or the user reporting it. The wind band alone does not block it. In this simulation the
app's full set of checks would have shown Warning twice over.

Over every version of every paired spot (22,942), the plain rule gave 3 dangerous Lower-risk answers at 1 kg/h, all
versions of this one spot, and 0 at 3 kg/h.

## 2. What the check costs on the paired spots

Lower-risk spots out of 6,000 (rooms as CONTAM has them); in brackets every version of the room list (22,942).
"Kept" = the share of the plain rule's Lower-risk spots still Lower risk. 1,800 of the 6,000 spots had every window
and door closed and 4,200 had at least one open.

**1 kg/h**

| checks | Lower risk | at 9 ppm or more | highest simulation among them | kept | kept, all closed | kept, 1 or more open |
|---|---|---|---|---|---|---|
| plain rule | 1,794 (6,911) | 1 (3) | 9.43 ppm | | | |
| + downwind check | 1,004 (3,705) | 0 (0) | 1.19 ppm | 56.0 % | 100.0 % | 38.6 % |
| + wind band 30 deg, no downwind check | 723 (2,777) | 1 (3) | 9.43 ppm | 40.3 % | 41.4 % | 39.9 % |
| + downwind check + band 0 deg | 582 (2,135) | 0 (0) | 1.19 ppm | 32.4 % | 75.9 % | 15.3 % |
| + downwind check + band 30 deg | 213 (830) | 0 (0) | 1.19 ppm | 11.9 % | 41.4 % | 0.2 % |
| + downwind check + house gates + band 30 deg (every check) | 36 (138) | 0 (0) | 0.08 ppm | 2.0 % | 7.1 % | 0.0 % |

**3 kg/h (the app's default)**

| checks | Lower risk | at 9 ppm or more | highest simulation among them | kept | kept, all closed | kept, 1 or more open |
|---|---|---|---|---|---|---|
| plain rule | 927 (3,470) | 0 (0) | 0.63 ppm | | | |
| + downwind check | 442 (1,493) | 0 (0) | 0.63 ppm | 47.7 % | 100.0 % | 31.4 % |
| + wind band 30 deg, no downwind check | 230 (870) | 0 (0) | 0.52 ppm | 24.8 % | 29.1 % | 23.5 % |
| + downwind check + band 0 deg | 197 (666) | 0 (0) | 0.41 ppm | 21.3 % | 71.4 % | 5.7 % |
| + downwind check + band 30 deg | 64 (239) | 0 (0) | 0.41 ppm | 6.9 % | 29.1 % | 0.0 % |
| + downwind check + house gates + band 30 deg (every check) | 13 (46) | 0 (0) | | 1.4 % | 5.9 % | 0.0 % |

The check never touches a spot with every window and door closed (kept 100.0 %). With at least one open, the check
and the 30-degree band together leave almost nothing: at 3 kg/h, 0 of the plain rule's 707 Lower-risk spots with an
opening open; at 1 kg/h, 3 of 1,287. At 3 kg/h every spot the check removed was truly under 9 ppm (485 of 485): the
benefit is at the small generator only. In this test, Lower risk with a window or door open is close to gone.

## 3. What each answer meant: the 60,000 never-seen spots

`../frozen_house/` (6 never-seen NIST townhouse plans, 60,000 spots, rooms as CONTAM has them). "Every check on" =
the app's rule with its red line (k = 3: High risk once the worst-room estimate reaches 3 ppm), the downwind check, the
wind band at 30 degrees applied at every turned wind, and the house gates as coded (lowest room floor below -0.5 m,
or more than 13 rooms). Each cell: spots, and the share of that answer's spots.

**3 kg/h (the app's default), every check on**

| Heme said | spots | simulation under 9 ppm | 9 to 70 ppm | 70 ppm or more |
|---|---|---|---|---|
| High risk | 39,181 | 11,750 (30.0 %) | 12,743 (32.5 %) | 14,688 (37.5 %) |
| Warning | 20,749 | 19,305 (93.0 %) | 1,320 (6.4 %) | 124 (0.6 %) |
| Lower risk | 70 | 70 (100.0 %) | 0 | 0 |

**3 kg/h, the rule alone** (no downwind check, no band, no house gates): High risk is the same 39,181 spots; Warning
16,762 (15,318 under 9 ppm, 91.4 %; 1,320 at 9 to 70, 7.9 %; 124 at 70 or more, 0.7 %); Lower risk 4,057, all under
9 ppm. The checks only move truly-low spots from Lower risk to Warning.

**1 kg/h, every check on**

| Heme said | spots | simulation under 9 ppm | 9 to 70 ppm | 70 ppm or more |
|---|---|---|---|---|
| High risk | 30,414 | 11,796 (38.8 %) | 10,095 (33.2 %) | 8,523 (28.0 %) |
| Warning | 29,391 | 27,273 (92.8 %) | 2,068 (7.0 %) | 50 (0.2 %) |
| Lower risk | 195 | 195 (100.0 %) | 0 | 0 |

**1 kg/h, the rule alone:** High risk 30,414 (as above); Warning 22,365 (20,249 under 9 ppm, 90.5 %; 2,066 at 9 to
70, 9.2 %; 50 at 70 or more, 0.2 %); Lower risk 7,221, of them 2 at 9 to 70 ppm (the two known frozen-house misses).

Every version of the room list (229,956 spot versions) gives similar shares and also no Lower risk at 9 ppm or
more (`results.json`, `step3_by_answer_frozen`, keys ending `all_merges`). With the downwind check and the band but without the house
gates, Lower risk is 299 spots at 3 kg/h and 846 at 1 kg/h, all under 9 ppm. These tables use the app's red line
(k = 3); the published frozen-house tables use the earlier one (k = 1). Lower risk is the same under both, and the
script asserts that its k = 1 counts equal the published tables cell by cell.

## 4. Three plain sentences for Q&A

1. **Did the downwind check catch a miss it was not built on?** Yes, one: a second simulated test, run after the check
   was fixed, had one Lower-risk spot at 9.43 ppm (1 kg/h); the check turns it into Warning in every version of the
   room list (so does the basement gate).
2. **When Heme says High risk, how often was the simulation at 9 ppm or more?** At the default 3 kg/h, in 70.0 % of
   39,181 never-seen spots (37.5 % were at 70 ppm or more); the other 30.0 % were the price of caution.
3. **How often did a Warning spot reach 70 ppm?** At 3 kg/h, 124 of 20,749 Warning spots (0.6 %); 1,320 more
   (6.4 %) were between 9 and 70 ppm.

## 5. How this was checked

- `eval.py` stops at the first failed assertion. It first asserts the judge's paired-spot numbers: 25.7 % of the
  6,000 spots meet the check's three conditions; at 1 kg/h 1,794 Lower-risk spots, 1 at 9 ppm or more (the spot above),
  1,004 with the check, 0 at 9 ppm or more, highest 1.19 ppm; at 3 kg/h 927 and 442, highest 0.63 ppm.
- The frozen-house and wind-band code is a byte copy of the frozen part of `../wind_shadow/eval_wind_shadow.py`. It
  reproduces all 84 tables of `../frozen_house/rates_results.json` and all 72 tables of `../wind_shadow/results.json`
  exactly (and that file's summaries, per-house counts and miss list) before anything new is computed.
- The paired spots were re-scored with the shipped model; the scores and answers equal F1-G's
  `spot_scores_merge0.parquet` exactly. The turned-wind features (1,912 cases) come from the unmodified pipeline; with the
  wind not turned they reproduce the stored features exactly (asserted).

## 6. Limits

- **Post-hoc and not pre-registered.** The judge saw the main result first. Only the timing of the earlier files (above)
  makes the catch independent of the check's design.
- **One new miss is one case.** It shows the check is not only fitted to the misses it was built on; it does not show
  the blind spot is closed. A downwind miss with every window closed, or in wind under 0.5 m/s, would not be caught.
- **Same 6 townhouse plans as the frozen test**, with new spots (front and back only, 20 to 49 ft) and new weather
  draws. No never-seen detached house.
- **Simulation only.** The truth is CONTAM with an outdoor-CO formula; Heme was trained on the same kind of simulation.
  The weather and openings are sampler draws, not a weather record, so the shares are not how often things happen.
- The house gates here are the simulation's version (room floor below -0.5 m, more than 13 rooms); in the app they
  depend on the scan and the user's answers.
