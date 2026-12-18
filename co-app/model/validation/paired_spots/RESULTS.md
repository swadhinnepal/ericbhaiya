# Paired-spot test: same distance, different answer, checked against the simulator

All numbers are in `results.json` beside this file (and `results_shown.json` lists every number printed here with where it comes from). Plan and measures were fixed in `PREREGISTRATION.md` before the main runs. **Computer simulation only. Townhouses only. Front/back pairs only.**

## What was run

- 3,000 settings on the 6 never-seen NIST townhouse plans (AH-A (1), AH-A (2), AH-B (1), AH-B (2), AH-C (1), AH-C (2)). For each setting the generator stood at the same distance from the house outline (between 6.1 and 15.0 m, i.e. 20 to 49 ft) once on each open side (front and back), exhaust pointing away from the house, same weather, same leaks and open windows.
- Runs: 6,000. **Failed runs: 0.** Rows with a non-finite label: 0. Pairs scored: 3,000 of 3,000 (excluded: 0).
- The two spots of a pair have the same distance to the outline: largest difference between the app's distance feature of the two spots 3.6e-15 m.
- Scored with the shipped `genspot_xgb.json` and the shipped plain rule (High risk when the worst-room estimate times the generator rate times k = 3 reaches 9 ppm; Lower risk needs 20 ft, the m9 margin, wind at most 10 m/s and the range policy; no wind band, no house gates) at the default 3 kg/h and at 1 kg/h. Truth = the simulator's worst room (the higher of the central and cautious outdoor-CO formulas) times the rate.

## Measure 1: when Heme says High risk for one spot and not the other, is the simulator's worst room higher at the High risk spot?

| generator | pairs with one High risk and one not | share of all pairs | simulator higher at the High risk spot | ties |
|---|---|---|---|---|
| 1 kg/h | 712 | 23.7 % | 636 of 712 = 89.3 % (95 % interval 86.9 % to 91.6 %) | 0 |
| 3 kg/h | 1,263 | 42.1 % | 1,198 of 1,263 = 94.9 % (95 % interval 93.6 % to 96.0 %) | 0 |

Measure 1 is at least 80 % at both generator sizes (point estimates 89.3 % and 94.9 %). The lowest end of the 95 % intervals is 86.9 %. This clears the 80 % bar set in advance, but it is simulation evidence only; it does not by itself justify a compare feature (the app hides the estimate number on purpose, see Limits).

## Measure 2: when the two estimates differ a lot, is the simulator higher where Heme's estimate is higher?

Estimates are the worst-room estimates of the two spots (ratio taken with the model's 0.05 ppm floor added). The ratio does not depend on the generator rate.

| the two estimates differ by | pairs | simulator higher at the higher-estimate spot | ties |
|---|---|---|---|
| 3 times or more | 1,858 | 1,780 of 1,858 = 95.8 % (95 % interval 94.9 % to 96.7 %) | 0 |
| 10 times or more | 1,054 | 1,047 of 1,054 = 99.3 % (95 % interval 98.8 % to 99.8 %) | 0 |
| any amount (extra, not pre-registered as a headline) | 2,983 | 2,600 of 2,983 = 87.2 % (95 % interval 85.9 % to 88.3 %) | 0 |

## Measure 3: how much does distance alone leave out? (same-distance pairs whose simulated worst rooms differ)

Simulated worst rooms times the rate, with the model's 0.05 ppm floor added so that near-zero values do not blow up the ratio.

| generator | pairs | differ by 10 times or more | differ by 3 times or more | median ratio | 90th percentile ratio |
|---|---|---|---|---|---|
| 1 kg/h | 3,000 | 1,304 = 43.5 % | 69.0 % | 7.18 | 93.8 |
| 3 kg/h | 3,000 | 1,475 = 49.2 % | 74.8 % | 9.53 | 242 |

Among pairs where at least one of the two spots reached 9 ppm or more in the simulation (extra, descriptive):

| generator | such pairs | differ by 10 times or more |
|---|---|---|
| 1 kg/h | 688 | 278 = 40.4 % |
| 3 kg/h | 1,657 | 882 = 53.2 % |

## Measure 4: spots Heme calls Lower risk whose simulated worst room is 9 ppm or more

All spots of the scored pairs (rooms as CONTAM has them).

| generator | spots | Lower risk | Lower risk with simulated 9 ppm or more | Lower risk with 70 ppm or more | Lower risk among spots truly under 9 ppm | spots truly 70 ppm or more not shown High risk |
|---|---|---|---|---|---|---|
| 1 kg/h | 6,000 | 1,794 | **1** | **0** | 1,793 of 5,098 (35.2 %) | 0 of 88 |
| 3 kg/h | 6,000 | 927 | **0** | **0** | 927 of 3,850 (24.1 %) | 7 of 283 |

**Post-hoc detail (not pre-registered; added after the results were read; file `posthoc_green_misses.json`):**

- 1 kg/h: pair 1,329, AH-B (2), 25 ft out (7.56 m), wind 9.33 m/s: Heme's estimate 0.124 ppm, simulator 9.43 ppm; the other spot of the pair was answered Warning.
- 3 kg/h: no Lower risk spot with a simulated worst room of 9 ppm or more.

## The two answers of a pair (shipped rule, merge 0)

| generator | High risk + High risk | High risk + Warning | High risk + Lower risk | Warning + Warning | Warning + Lower risk | Lower risk + Lower risk |
|---|---|---|---|---|---|---|
| 1 kg/h | 276 | 513 | 199 | 794 | 841 | 377 |
| 3 kg/h | 634 | 991 | 272 | 581 | 389 | 133 |

## Checks that change one thing at a time (measure 1 and 3)

| variant | generator | pairs one High risk / one not | measure 1 | measure 3 (10 times or more) |
|---|---|---|---|---|
| main (merge 0, k = 3) | 1 kg/h | 712 | 636 of 712 = 89.3 % | 43.5 % |
| main (merge 0, k = 3) | 3 kg/h | 1,263 | 1,198 of 1,263 = 94.9 % | 49.2 % |
| every merged room version | 1 kg/h | 2,875 | 2,564 of 2,875 = 89.2 % | 43.5 % |
| every merged room version | 3 kg/h | 4,732 | 4,510 of 4,732 = 95.3 % | 49.2 % |
| only pairs within 0.1 m in the app distance | 1 kg/h | 712 | 636 of 712 = 89.3 % | 43.5 % |
| only pairs within 0.1 m in the app distance | 3 kg/h | 1,263 | 1,198 of 1,263 = 94.9 % | 49.2 % |
| earlier red line k = 1 | 1 kg/h | 179 | 151 of 179 = 84.4 % | 43.5 % |
| earlier red line k = 1 | 3 kg/h | 712 | 636 of 712 = 89.3 % | 49.2 % |

## By house (merge 0)

| house | pairs | 3 kg/h: one High risk / one not | 3 kg/h: simulator higher at High risk spot | pairs differing 10 times or more (3 kg/h) |
|---|---|---|---|---|
| AH-A (1) | 500 | 293 | 98.0 % | 59.2 % |
| AH-A (2) | 500 | 184 | 96.7 % | 47.0 % |
| AH-B (1) | 500 | 237 | 98.7 % | 55.0 % |
| AH-B (2) | 500 | 202 | 90.6 % | 42.0 % |
| AH-C (1) | 500 | 135 | 87.4 % | 37.2 % |
| AH-C (2) | 500 | 212 | 93.4 % | 54.6 % |

## Worked example pair

**Heme and the simulator agree** (pair 0, picked by the rule fixed in advance: the first one in draw order)

- House: AH-B (1). Both spots 39 ft (11.9 m) from the house outline, same distance, same weather: wind 0.2 mph (0.1 m/s) from 203 degrees, 2 open window(s) or door(s), 3 kg/h generator, exhaust away from the house.
- Spot A (north side of the building): Heme says **Warning**, estimate 0.92 ppm in the worst room; simulator: 1.51 ppm.
- Spot B (south side of the building): Heme says **High risk**, estimate 12.9 ppm in the worst room; simulator: 24.9 ppm.

**For balance, the first pair where they disagree** (pair 16, picked by the rule fixed in advance: the first one in draw order)

- House: AH-B (2). Both spots 20.8 ft (6.3 m) from the house outline, same distance, same weather: wind 2.2 mph (1 m/s) from 77 degrees, 1 open window(s) or door(s), 3 kg/h generator, exhaust away from the house.
- Spot A (north side of the building): Heme says **High risk**, estimate 3.07 ppm in the worst room; simulator: 4.67 ppm.
- Spot B (south side of the building): Heme says **Warning**, estimate 2.5 ppm in the worst room; simulator: 5.09 ppm.

## Post-hoc comparison with a one-line wind rule (not pre-registered; added after the results were read; file `posthoc_wind_baseline.json`)

Rule: of the two spots, the one more directly upwind of the house is worse. It uses only the wind direction and the side, no AI.

| pairs | one-line wind rule picks the higher simulated spot | Heme picks the higher simulated spot |
|---|---|---|
| all 3,000 pairs (Heme = the spot with the higher estimate) | 78.2 % (95 % interval 76.7 % to 79.7 %) | 87.0 % (95 % interval 85.7 % to 88.2 %) |
| 1 kg/h, the 712 pairs with one High risk spot (Heme = the High risk spot) | 80.6 % (95 % interval 77.7 % to 83.6 %) | 89.3 % (95 % interval 86.9 % to 91.6 %) |
| 3 kg/h, the 1,263 pairs with one High risk spot (Heme = the High risk spot) | 92.8 % (95 % interval 91.3 % to 94.1 %) | 94.9 % (95 % interval 93.6 % to 96.0 %) |

The wind rule alone comes close at 3 kg/h but Heme is ahead at 1 kg/h and over all pairs, and the wind rule gives no size of the difference and no Lower risk answer. This is a descriptive check on the same 3,000 pairs, not a test of whether the AI is needed.

## Three plain sentences for Q&A

1. **Does Heme tell two spots at the same distance apart?** In simulation, when Heme gave one of two same-distance spots High risk and the other not, the simulator's worst room was higher at the High risk spot in 94.9 % of 1,263 pairs at the default 3 kg/h generator (89.3 % of 712 at 1 kg/h).
2. **Why not just use distance?** In 49.2 % of the same-distance pairs the simulated worst rooms differed by 10 times or more (3 kg/h), so one distance for every spot treats very different air alike.
3. **Did Heme ever call a bad spot Lower risk here?** Of 927 spots Heme called Lower risk at 3 kg/h, 0 had a simulated worst room of 9 ppm or more (1 of 1,794 at 1 kg/h); these are simulations of townhouse front and back spots, not measurements.

## Pre-registration, pilot, pipeline, and what changed after the results

- `PREREGISTRATION.md` (written 2026-12-18 09:25 UTC) is older than `results.json`; it fixed the houses, sampler seed, N, rule, measures, bootstrap and the 80 % decision rule before the main runs.
- A pilot of 20 runs was done before it to time the run and to debug the scoring script. **It is not used in any number here.** Timing: 6,000 runs took about a minute and a half in total (6 chunks, 2 processes, `logs/main_c*.log`), so N = 3,000 is the plan's cap, not a time limit.
- The pipeline copy used was byte-identical to `pipeline/` (8 of 8 files, `cmp`) before and after the run: `logs/pipeline_cmp_before.txt`, `logs/pipeline_cmp_after.txt`.
- `score_pairs.py`, `make_pairs.py` and `run_main.sh` are unchanged since the pre-registration (hashes in `scripts/SHA256SUMS_prereg.txt`). After the results were read, `make_results_md.py` and `check_numbers.py` were extended, and two **post-hoc, descriptive** scripts were added (`extra_green_misses.py`, `extra_wind_baseline.py`); both are labelled post-hoc above and change no pre-registered number.
- Measure 2 "any amount" and the sensitivity checks are extras; the headline numbers are the pre-registered ones.

## Limits

- **Simulation only.** The "truth" is the CONTAM airflow model with an outdoor-CO formula fitted to NIST CFD studies (TN 1637, TN 1666). Heme was trained on the same kind of simulation, so agreement here shows that the AI copies the simulator at spots it has not seen. It does not show that the simulator matches a real house.
- **Townhouses only:** the 6 NIST attached-house plans that were never used in training (their party walls have no air paths in CONTAM). Detached houses are not tested here.
- **Front/back pairs only:** one spot on each open side, same distance and same position along the unit, exhaust pointing away from the house. Spots to the side, spots closer than 6.1 m (20 ft) or further out than 15 m, and other exhaust directions are not tested here.
- The settings are draws from the training sampler (wind 0-10 m/s, temperatures, leakage, 0-6 open windows or doors), not a weather record, so shares are not how often things happen in real life.
- The app hides the estimate number on purpose, so a side-by-side of two spots would have little honest to show. Nothing ships from this test.
- Pairs are not independent of their setting: intervals resample settings, not spots.
