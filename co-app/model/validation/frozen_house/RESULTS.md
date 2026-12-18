# Frozen-house test: shipped GenSpot model + shipped app rule on never-seen NIST houses

Run 2026-12-17, 19:35-19:42 UTC. Pre-registration: `PREREGISTRATION.md` (written 19:35 UTC, before any model output on
these houses; the scoring script was then debugged on a 120-case smoke sweep, separate from the 60,000 cases
scored here). **Nothing about the model, margins (m9), feature ranges, range policy or rule was changed after scoring.**

## What was tested
- **Houses:** the 6 **attached houses** of NIST's 2024 dwelling collection (CONTAM Case Study 20 / NIST TN 2329):
  AH-A_(1), AH-A_(2), AH-B_(1), AH-B_(2), AH-C_(1), AH-C_(2) (townhouse / row-house units, 1-3 storeys, party walls
  on two sides). They were never used in any training, tuning, margin, range or rule decision. The release contains
  **no other never-seen single-family design**: its 6 detached/manufactured houses are exactly the 6 training houses
  (byte-identical files), and the other 6 files are multi-unit apartment buildings (out of the app's scope, not used).
  Source URLs and hashes: `SOURCES.md`.
- **Physics/labels:** an unmodified copy of the pipeline (all .py byte-identical; it reproduces 8 spot-checked
  v4 training cases exactly, max relative difference 0.0: `training_house_spotcheck.json`). `sweep.py --v4 --n 60000
  --seed 2329` (10,000 cases per house, same v4 ranges), `features.py --v4 --merge-variants 3`. 60,000 cases, 0 failed.
  Checks (`logs/`): no NaN or negative values, indoor never above the highest outdoor CO at any opening, CO falls with
  distance and wind, merged versions keep the same worst room in all 229,956 room lists.
- **Model:** `genspot_xgb.json` (sha256 e52ba5b2...cdc, the source of `GenSpotCO.mlmodel` c7824f92...5c0), inputs cast
  to float32. **Rule:** RED if distance to outline < 0.9144 m or worst room x q >= 9 ppm; GREEN if >= 6.1 m and
  worst x q x m9 < 9 (m9 = 67.774 at 1 kg/h, 132.271 at 0.15 kg/h) and wind <= 10 m/s and the range policy does not
  block; else YELLOW. Distance = the app's own `f_gen_dist_house_m`. Truth = CONTAM worst room, max of central and
  cautious plume (upper), as in v4.

## 1. Three-level answer vs CONTAM, 1 kg/h, rooms as CONTAM has them (60,000 spots)

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| < 9 ppm | 39,264 | 7,328 (18.7 %) | 24,717 (63.0 %) | **7,219 (18.4 %)** |
| 9-70 ppm | 12,163 | 7,265 (59.7 %) | 4,896 (40.3 %) | **2 (0.02 %)** |
| >= 70 ppm | 8,573 | 8,308 (96.9 %) | 265 (3.1 %) | **0** |

0.15 kg/h (CO-reducing generator), same spots:

| truth | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| < 9 ppm | 50,597 | 5,670 (11.2 %) | 35,449 (70.1 %) | 9,478 (18.7 %) |
| 9-70 ppm | 8,606 | 5,772 (67.1 %) | 2,834 (32.9 %) | **0** |
| >= 70 ppm | 797 | 767 (96.2 %) | 30 (3.8 %) | **0** |

All merged versions of the room list (229,956 spot versions):

| q | >= 70: n / RED / YELLOW / GREEN | >= 9 GREEN | < 9 GREEN |
|---|---|---|---|
| 1 kg/h | 32,867 / 31,915 / 952 / **0** | **5** (4 = merge versions of one spot) of 79,486 | 27,880 of 150,470 (18.5 %) |
| 0.15 kg/h | 3,043 / 2,909 / 134 / **0** | **0** of 36,035 | 36,370 of 193,921 (18.8 %) |

Generator only in front of / behind the unit (between the party-wall planes; 13,409 spots), 1 kg/h, merge 0:
>= 70: 3,792 -> 3,672 RED / 120 YELLOW / **0 GREEN**; 9-70: 1 GREEN of 3,837; < 9: 898 GREEN of 5,780 (15.5 %).
Secondary distance (the sweep's distance to the openings' box, as the development tables used): >= 70 -> 0 GREEN,
>= 9 -> 2 GREEN, < 9 -> 7,273 GREEN. Per-house tables: `results.json` -> `per_house`.

## 2. The two dangerous GREEN calls (>= 9 ppm called Lower risk)
| house | distance | wind | weather | truth | model worst room |
|---|---|---|---|---|---|
| AH-A_(1) | 7.8 m | 3.4 m/s, generator downwind of the house | 30 C out, 34 C in, 3 open (incl. a door) | 10.1 ppm | 0.11 ppm |
| AH-C_(2) | 8.6 m | 2.6 m/s, generator downwind of the house | 32 C out, 33 C in, 4 windows open | 22.2 ppm | 0.10 ppm |

Same pattern as the development caveat (7-8 m, 17-24 ppm, predicted 0.08-0.15): the generator sits in the house's
wind shadow, the plume's leeward-cavity term carries CO back to the open windows, and the model under-predicts
~100-200x. Both are far below 70 ppm. At 0.15 kg/h there are none.

## 3. 20 ft rule on the same spots (1 kg/h, merge 0)
| rule | >= 70 called OK (of 8,573) | >= 9 called OK (of 20,736) | < 9 called OK (of 39,264) |
|---|---|---|---|
| 20 ft rule (>= 6.1 m) | 268 (3.1 %) | 2,329 | 20,126 (51.3 %) |
| app GREEN | **0** | **2** | 7,219 (18.4 %) |

At 0.15 kg/h: 20 ft rule 0 / 326 / 22,129; app GREEN 0 / 0 / 9,478.

## 4. Accuracy (1 kg/h, rooms as CONTAM has them) - frozen vs leave-one-house-out development, same code
| | frozen AH houses | development (LOHO, 6 training houses) |
|---|---|---|
| rooms, central truth: median error factor / 9 in 10 within | x2.44 / x25.9 | x1.89 / x9.2 |
| rooms: RMSE log10, Spearman | 0.84, 0.73 | 0.57, 0.86 |
| rooms: mean log10(truth/pred) (negative = model too high) | -0.28 (model ~1.9x too high) | -0.03 |
| rooms: share where truth > 10x prediction | 3.6 % | 3.8 % |
| worst room per spot (upper): median / p90 factor, Spearman | x2.31 / x17.1, 0.80 | x2.07 / x8.9, 0.90 |
| spots 6.1-12 m (where GREEN is possible): median / p90, Spearman | x1.90 / x6.4, 0.85 | x2.00 / x6.8, 0.88 |
| spots 12-20 m | x1.33 / x2.9, 0.90 | x1.30 / x2.9, 0.92 |
| spots 0-2 m | x3.86 / x49, 0.66 | x2.56 / x13, 0.86 |

(Post-hoc, not pre-registered: `extras_posthoc.json`, `dev_loho_accuracy_same_stats.json`.) The model is clearly less
accurate on the attached houses close to the house, and the error is mostly **over**-prediction: NIST's units have no
openings in the party walls, but the app (and the training features) see those walls as outside walls. Spots in front
of / behind the unit are scored about as well as in development (worst-room Spearman 0.88, p90 x11.8). Beyond 6.1 m,
where GREEN can happen, accuracy matches development. The share of large under-predictions (> 10x) is the same (3.6 % vs 3.8 %).

## 5. Range policy
At 1 kg/h, 3,813 of the 21,254 spots that are >= 6.1 m and not RED (17.9 %) were blocked from GREEN (-> YELLOW);
1,512 of them would otherwise have been GREEN (all truly < 9 ppm; without the policy GREEN would still be 0 at >= 70
and 2 at >= 9). **AH-C_(1) (3 storeys, house height 6.6-8.8 m, rooms up to 5.9 m above ground) is blocked
completely** by `f_house_height_m` and `f_room_floor_z_m` (training max 5.85 m / 2.93 m), so that house never gets
GREEN; AH-C_(2) is blocked on 9 % of far spots (small stretched rooms: `f_room_area_m2` 306 spots, `f_room_volume_m3` 151).
The other 4 houses are never blocked. Distances < 0.9 m to the outline (min 0.52 m) are RED by the 3 ft rule.

## Comparison with the development (LOHO) numbers
| | development (revalidation_dec17, 1 kg/h, merge 0) | frozen AH houses |
|---|---|---|
| >= 70 ppm spots | 97.2 % RED / 2.8 % YELLOW / **0 GREEN** (of 9,305) | 96.9 % RED / 3.1 % YELLOW / **0 GREEN** (of 8,573) |
| >= 9 ppm called GREEN | 1 of 22,505 | 2 of 20,736 |
| < 9 ppm spots called GREEN | 17.2 % | 18.4 % |
| 20 ft rule: >= 70 called OK | 361 (3.9 %) | 268 (3.1 %) |
| 0.15 kg/h: >= 70 GREEN / >= 9 GREEN | 0 / 0 | 0 / 0 |

## Verdict
**Pre-registered pass criterion met: 0 of the >= 70 ppm spots were called GREEN, at both generator sizes, for the
CONTAM room list and every merged version.** The three-level split on never-seen designs is almost identical to the
development numbers (97 % / 3 % / 0 for >= 70 ppm; ~18 % of truly low spots get GREEN). Two spots at 10 and 22 ppm
(0.01 % of >= 9 ppm spots) were called GREEN, in the same known blind spot as in development (generator 8-9 m away in
the house's wind shadow on a warm day with windows open). The model's ppm numbers are less accurate on these houses
near the walls (mostly too high, because the party walls are treated as outside walls), so the app's ppm estimate
should not be read as precise; the GREEN/RED decision held up.

Limits, stated plainly: (1) every frozen house is an attached house - no never-seen detached house exists in NIST's
release, so this does not directly test detached homes; (2) truth is still a simulation (same NIST CONTAM, same
plume formula used for training), so this tests new floor plans, not the physics, and nothing here is a measurement;
(3) 3 design families (A, B, C), each with a sibling; (4) the generator spots follow the training sampling, not real
placements; (5) one of the 6 houses (3-storey AH-C_(1)) is entirely outside the GREEN-allowed range, so the app
answers YELLOW there instead of GREEN.

## For the app's validation notes (3-4 sentences)
> We also tested the app, unchanged, on 6 NIST townhouse designs it had never seen in any training or tuning
> (60,000 simulated generator spots). None of the 8,573 spots where the simulation gave 70 ppm or more was rated
> Lower risk (97 % High risk, 3 % Warning), and 2 spots at 10 and 22 ppm (out of 20,736 at 9 ppm or more) were rated
> Lower risk, both 8-9 m away downwind of the house. Lower risk was given to 18 % of the truly low spots, while the
> 20 ft rule alone would have passed 268 spots at 70 ppm or more. These are computer simulations, not measurements,
> and no never-seen detached house was available; always use a CO alarm.

## Files
- `PREREGISTRATION.md`, `RESULTS.md` (this), `results.json` (all pre-registered tables, per house, range policy, accuracy),
  `SOURCES.md` (URLs, hashes), `STATUS.md`
- `spot_predictions.parquet` (one row per spot version: truth, prediction, level, blocked, front_back),
  `room_predictions.parquet`
- `extras_posthoc.json`, `dev_loho_accuracy_same_stats.json`, `training_house_spotcheck.json` (post-hoc / checks)
- `data/frozen_ah.parquet` + `.manifest.json` (sweep), `data/rooms_frozen_ah.parquet` + `.json` (feature table)
- `scripts/` (score.py, extras.py, dev_compare.py, spotcheck.py), `logs/` (sweep, check_sweep, check rooms)
- Houses: `houses/AH-*.prj` (NIST files, unmodified)
