# Three-level answer at the generator-size CO rates (Dec 17 2026)

The app now scales the CO rate by generator size (CPSC-based): small 1 kg/h, medium 1.5, large 3, **"Not sure" 3 (default)**;
CO-reducing (UL 2201) x 0.15 -> 0.15, 0.225, 0.45. CONTAM is linear in the rate, so ppm = ppm-per-kg x rate.
An outside review said 3 kg/h was never tested and estimated 4.2 % of deadly spots show yellow there. This file tests it.
Nothing was retrained; model, m9 and 9 ppm unchanged. Script: `scripts/size_rates_eval.py`
(`/home/user/pv/bin/python -I scripts/size_rates_eval.py`, ~1 min).

## Rule scored (CoreMLPredictor.spotLevel)
- RED "High risk": < 0.9144 m (3 ft) from the outline, OR worst room middle estimate x rate >= 9 ppm.
- GREEN "Lower risk": >= 6.1 m AND worst x rate x m9 < 9 ppm AND range policy passes AND wind <= 10 m/s
  (every test spot has wind <= 9.9995 m/s, so the wind gate never fires here).
- YELLOW "Warning": everything else.
- **m9**: app table {1: 67.774, 0.15: 132.271}; any other rate uses the largest, **132.271** (GenSpotCOModel.multiplier).
  - Checked: the shipping recipe (ship.py, alpha 0.001, 6 houses, upper truth) gives exactly 67.774 and 132.271 on these
    predictions, and at the new rates would give 1.5: 50.2, 3: 38.1, 0.225: 88.2, 0.45: 127.1. 132.271 is larger than each
    of these, so the app's "largest" choice is on the cautious side at every new rate.
  - Two versions were run. **app** uses the shipped constants. **nested** gives each test house the m9 sized on the other
    5 houses (for other rates, the larger of that fold's two values), as the published table did. They differ only in
    green share (at most 0.4 points). The >= 70 ppm row is identical in both.
- **Reproduction first:** with nested m9, the recomputed green matches `ans_policy_1 == LOWER` and `ans_policy_0.15 == LOWER`
  on **every one of the 190,204 spots (0 mismatches)**. The fold m9 values match round3_results.json exactly. The 1 kg/h table below
  equals three_level_rule.md at 0.9144 m.
- Not in the data (app-only, these can only turn green into yellow): an opening leads outside, openings confirmed, fresh live forecast.

## Held-out results (50,000 unmerged spots, leave-one-house-out, upper truth x rate, app m9)
Red / yellow / green, % of row (spot counts in brackets).

| rate (kg/h) | truth < 9 ppm | 9-70 ppm | **>= 70 ppm** | all spots red / yellow / green | green within 20 ft | green with truth >= 9 / >= 70 |
|---|---|---|---|---|---|---|
| 1 small | 3.5 / 79.4 / 17.1 (n 27,495) | 52.9 / 47.1 / 0.01 [1] (n 13,200) | **97.2 / 2.8 / 0** (n 9,305; 261 yellow) | 34.0 / 56.6 / 9.4 | 0 | 1 / 0 |
| 1.5 medium | 3.9 / 81.9 / 14.2 (n 25,018) | 50.7 / 49.3 / 0.01 [1] (n 12,954) | **96.3 / 3.7 / 0** (n 12,028; 447 yellow) | 38.3 / 54.6 / 7.1 | 0 | 1 / 0 |
| **3 large / Not sure** | 5.2 / 81.3 / 13.5 (n 20,894) | 53.0 / 47.0 / 0 (n 12,587) | **95.8 / 4.2 / 0** (n 16,519; 698 yellow) | 47.2 / 47.2 / 5.6 | 0 | 0 / 0 |
| 0.15 small CO-red. | 2.8 / 81.5 / 15.7 (n 39,649) | 61.6 / 38.4 / 0 (n 9,855) | **92.1 / 7.9 / 0** (n 496; 39 yellow) | 15.2 / 72.3 / 12.5 | 0 | 0 / 0 |
| 0.225 medium CO-red. | 2.9 / 81.5 / 15.6 (n 36,935) | 62.7 / 37.3 / 0 (n 11,802) | **95.3 / 4.8 / 0** (n 1,263; 60 yellow) | 19.3 / 69.1 / 11.5 | 0 | 0 / 0 |
| 0.45 large CO-red. | 3.0 / 82.1 / 14.9 (n 32,548) | 60.0 / 40.1 / 0 (n 13,146) | **97.8 / 2.2 / 0** (n 4,306; 96 yellow) | 26.1 / 64.1 / 9.7 | 0 | 0 / 0 |

- Nested m9 instead of app m9 gives total green of 9.5 / 6.9 / 5.4 / 12.2 / 11.2 / 9.5 % for the six rates. Every other cell is the same.
- Central truth (y_peak_ppm x rate), >= 70 ppm row: red 97.6 / 96.8 / 96.3 / 92.7 / 95.7 / 98.1 %, the rest yellow, 0 green.
- All 190,204 spots (every merged version), central truth, >= 70 ppm: red 97.6 / 96.9 / 96.6 / 92.0 / 95.2 / 98.0 %, 0 green.
- **The review's 4.2 % is confirmed**: at 3 kg/h, 698 of 16,519 truly >= 70 ppm spots are yellow and none are green.
  Why yellow grows from 2.8 % (1 kg/h) to 4.2 % (3 kg/h): at 3 kg/h, "truly >= 70 ppm" also takes in spots at 23-70 ppm
  per kg. In that band about 11 % of spots have a middle estimate under 3 ppm per kg (red needs 9/3 = 3), against 2.9 % of
  spots that are >= 70 ppm per kg.

## Per house at 3 kg/h (each house predicted by a model that never saw it)
| house | spots | green share (app m9) | >= 70 ppm: n, red / yellow / green | green with truth >= 9 |
|---|---|---|---|---|
| DH-A_(1) | 8,333 | 9.9 % | 2,600: 97.1 / 2.9 / 0 | 0 |
| DH-A_(2) | 8,334 | 8.9 % | 2,524: 96.2 / 3.8 / 0 | 0 |
| DH-B_(1) | 8,333 | 6.7 % | 2,770: 94.9 / 5.1 / 0 | 0 |
| DH-B_(2) | 8,334 | **0 %** | 3,081: 93.7 / 6.3 / 0 | 0 |
| DH-C_(1) | 8,332 | **0 %** | 2,967: 96.3 / 3.7 / 0 | 0 |
| MH-A_(1) | 8,334 | 8.3 % | 2,577: 96.8 / 3.2 / 0 | 0 |

**Two houses never get green, at any rate.** The range policy blocks every spot in them:
- DH-B_(2) has 15 rooms, and the training houses have at most 13 (`f_house_n_rooms` above range).
- DH-C_(1) has a basement (room floor at -2.9 m), and none of the training houses has one (`f_room_floor_z_m` below range).

The number of houses, not the rate, causes this. In the app, a house unlike the 6 NIST houses can only get yellow or red.
The worst house for deadly spots shown yellow is DH-B_(2): 6.3 % at 3 kg/h (5.9 % at 1 kg/h).

## For the app's Safety screen (3 lines)
- At the default "Not sure" (3 kg/h): of spots truly at or above 70 ppm, 95.8 % red, 4.2 % yellow, 0 green.
- Medium (1.5 kg/h): 96.3 % red, 3.7 % yellow, 0 green. Small (1 kg/h): 97.2 % red, 2.8 % yellow, 0 green. CO-reducing: 92-98 % red, 0 green.
- At every size, no "Lower risk" spot was within 20 ft or truly at 70 ppm or more. 1 of 50,000 test spots was green but truly 9-70 ppm (at 1 and 1.5 kg/h).

## Caveats
- The truth is CONTAM simulation, not measured CO.
- There are only 6 NIST houses, from about 4 designs. Leave-one-house-out shows how the model does on a house it never saw, but only among these designs.
- The thresholds (9 ppm red line, m9, alpha, range policy) were chosen on these same houses. This is a development score, not a frozen test.
- The rates are fixed CPSC-based values. Real generators vary, and the "Not sure" default of 3 kg/h is the cautious choice, not a measurement.
- The app-only gates (openings, live forecast) are not simulated. They can only make green rarer.
