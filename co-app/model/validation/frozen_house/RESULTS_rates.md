# Frozen never-seen houses at the app's real generator rates, with the app's extra green checks

Run 2026-12-17, ~20:20-20:45 UTC. **Post-hoc, not pre-registered**: written after the frozen test (`RESULTS.md`,
`PREREGISTRATION.md`) was scored. Same 60,000 simulated spots on the 6 never-seen NIST attached houses (AH-*), same
shipped model (`genspot_xgb.json` e52ba5b2..., the source of `GenSpotCO.mlmodel`), same `feature_order.json`
(42f89e68...). **Nothing about the model, m9, the 9 ppm line, the feature ranges, the range policy or the rule was
changed.** Script: `scripts/frozen_rates_eval.py`; full numbers: `rates_results.json`; log: `logs/rates_eval.log`.

## What was done
- **Rates** = the app's CO rate (type x size): **3 kg/h** (size "Not sure" = the app's default, or Large),
  **1.5** (Medium), 1 (Small, repeat), **0.45** and **0.225** (UL 2201 x0.15, Large/Not sure and Medium), 0.15 (repeat).
- **m9** as the app picks it (`CoreMLPredictor.multiplier`): x67.774 only at exactly 1 kg/h; **x132.271 for every
  other rate** (incl. 0.15, whose table value is also 132.271).
- **Rule** (`CoreMLPredictor.spotLevel`): RED if d < 0.9144 m or worst x q >= 9; GREEN if d >= 6.1 m and
  worst x q x m9 < 9 and wind <= 10 m/s and the range policy does not block; else YELLOW.
- **Truth** = the frozen `RESULTS.md` truth (CONTAM worst room, max of central and cautious plume) x q (CONTAM is
  linear in the source strength, as in training).
- **Check**: at 1 and 0.15 kg/h the plain rule reproduces the frozen `RESULTS.md` tables exactly
  (1 kg/h: 7,328 / 24,717 / 7,219; 7,265 / 4,896 / 2; 8,308 / 265 / 0), and the script asserts that its predictions,
  range-policy blocks and truth equal the frozen `spot_predictions.parquet`.

**Extra green checks from `GreenGates.swift`** (each can only turn GREEN into YELLOW):
- **Wind-direction band**: a spot stays GREEN only if it is GREEN (same rule, range policy included) with the wind
  turned by every step of `directionBand`: -(e + 11.25) .. +(e + 11.25) degrees in equal steps of at most 10 degrees.
  e = **30 degrees** (north set by hand, the cautious manual-north case; 10 turns of 8.25 degrees) and e = **0**
  (4 turns of 5.625 degrees). The features were recomputed with the unchanged pipeline (`features.rows_for_case`,
  generator, exhaust and everything else fixed; turn 0 reproduces the stored features exactly) and the model re-run:
  2.9 million turned room rows for the 9,877 cases that had a GREEN spot at some rate.
- **Untested house**: any room floor below -0.5 m (basement) or more than 13 rooms.
  - **> 13 rooms never triggers** here (the AH houses have 8-11 rooms).
  - **The basement gate, as coded, blocks 4 of the 6 houses completely**: AH-C_(2) (NIST's lowest level is a
    basement) and AH-A_(1), AH-B_(1), AH-B_(2), where only the stair zone sits on the lower garage level, which
    NIST's CONTAM file puts at -2.2 to -2.9 m. Whether a family in those homes would answer "Basement? Yes" is
    unclear, so a second reading counts only AH-C_(2) ("named basement only").
- Not computable from the simulation (always passed here): the attached-garage question (the outline used already
  includes the garage = "garage in the plan"), a forecast hour without a direction, "an opening leads outside / no
  opening unchecked", and the new "Whole home in the plan?" / "Basement?" / open-windows questions.

## 1. Three-level tables, rooms as CONTAM has them (60,000 spots)

### 3 kg/h (app default: size "Not sure"), m9 x132.271
Shipping rule only:

| truth (worst room) x q | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| < 9 ppm | 31,125 | 6,905 (22.2 %) | 20,163 (64.8 %) | 4,057 (13.0 %) |
| 9-70 ppm | 14,063 | 9,285 (66.0 %) | 4,778 (34.0 %) | **0** |
| >= 70 ppm | 14,812 | 14,224 (96.0 %) | 588 (4.0 %) | **0** |

With the extra checks (house gates + wind band, north error 30 degrees):

| truth x q | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| < 9 ppm | 31,125 | 6,905 (22.2 %) | 23,972 (77.0 %) | 248 (0.8 %) |
| 9-70 ppm | 14,063 | 9,285 (66.0 %) | 4,778 (34.0 %) | **0** |
| >= 70 ppm | 14,812 | 14,224 (96.0 %) | 588 (4.0 %) | **0** |

### 1.5 kg/h (Medium), m9 x132.271

| truth x q | n | RED | YELLOW | GREEN (rule only) | GREEN (+ all extra checks, 30 deg) |
|---|---|---|---|---|---|
| < 9 ppm | 36,391 | 7,285 (20.0 %) | 23,684 (65.1 %) | 5,422 (14.9 %) | 347 (1.0 %) |
| 9-70 ppm | 12,797 | 7,729 (60.4 %) | 5,068 (39.6 %) | **0** | **0** |
| >= 70 ppm | 10,812 | 10,434 (96.5 %) | 378 (3.5 %) | **0** | **0** |

(RED is the same with and without the extra checks; the YELLOW column is for the rule only; with the checks every
GREEN that is removed becomes YELLOW.)

### UL 2201 rates, m9 x132.271

| q | truth x q | n | RED | YELLOW | GREEN (rule only) | GREEN (+ all extra, 30 deg) |
|---|---|---|---|---|---|---|
| 0.45 | < 9 | 44,239 | 6,922 (15.6 %) | 29,843 (67.5 %) | 7,474 (16.9 %) | 699 (1.6 %) |
| 0.45 | 9-70 | 11,236 | 7,081 (63.0 %) | 4,154 (37.0 %) | **1** (9.97 ppm) | 0 |
| 0.45 | >= 70 | 4,525 | 4,394 (97.1 %) | 131 (2.9 %) | **0** | 0 |
| 0.225 | < 9 | 48,336 | 6,223 (12.9 %) | 33,356 (69.0 %) | 8,757 (18.1 %) | 947 (2.0 %) |
| 0.225 | 9-70 | 9,886 | 6,595 (66.7 %) | 3,291 (33.3 %) | **0** | 0 |
| 0.225 | >= 70 | 1,778 | 1,714 (96.4 %) | 64 (3.6 %) | **0** | 0 |

## 2. Green share and dangerous greens, with and without the extra checks (merge 0; in brackets: every merged version of the room list, 229,956 spot versions)

| rate | checks | GREEN, share of all spots | GREEN of truly < 9 ppm | GREEN with truth >= 9 | GREEN with truth >= 70 |
|---|---|---|---|---|---|
| **3** | rule only | 6.8 % | 4,057 (13.0 %) | **0** (0) | **0** (0) |
| 3 | + wind band, north 0 deg | 4.9 % | 2,909 (9.3 %) | 0 (0) | 0 (0) |
| 3 | + wind band, north 30 deg | 2.1 % | 1,258 (4.0 %) | 0 (0) | 0 (0) |
| 3 | + house gates (basement as coded) | 1.2 % | 743 (2.4 %) | 0 (0) | 0 (0) |
| 3 | + house gates + band 30 deg | **0.4 %** | 248 (0.8 %) | 0 (0) | 0 (0) |
| 3 | + named basement only + band 30 deg | 1.9 % | 1,119 (3.6 %) | 0 (0) | 0 (0) |
| **1.5** | rule only | 9.0 % | 5,422 (14.9 %) | **0** (0) | **0** (0) |
| 1.5 | + band 0 deg | 6.7 % | 4,014 (11.0 %) | 0 (0) | 0 (0) |
| 1.5 | + band 30 deg | 2.9 % | 1,744 (4.8 %) | 0 (0) | 0 (0) |
| 1.5 | + house gates + band 30 deg | **0.6 %** | 347 (0.9 %) | 0 (0) | 0 (0) |
| 1.5 | + named basement only + band 30 deg | 2.5 % | 1,512 (4.2 %) | 0 (0) | 0 (0) |
| 1 | rule only (= frozen RESULTS.md) | 12.0 % | 7,219 (18.4 %) | **2** (5) | **0** (0) |
| 1 | + band 0 deg | 9.6 % | 5,759 (14.7 %) | 2 (4) | 0 (0) |
| 1 | + band 30 deg | 5.1 % | 3,061 (7.8 %) | **1** (1) | 0 (0) |
| 1 | + house gates + band 30 deg | 1.1 % | 650 (1.7 %) | **0** (0) | 0 (0) |
| 0.45 | rule only | 12.5 % | 7,474 (16.9 %) | **1** (2) | **0** (0) |
| 0.45 | + band 30 deg | 5.4 % | 3,260 (7.4 %) | 1 (1) | 0 (0) |
| 0.45 | + house gates + band 30 deg | 1.2 % | 699 (1.6 %) | 0 (0) | 0 (0) |
| 0.225 | rule only | 14.6 % | 8,757 (18.1 %) | 0 (0) | 0 (0) |
| 0.225 | + house gates + band 30 deg | 1.6 % | 947 (2.0 %) | 0 (0) | 0 (0) |
| 0.15 | rule only (= frozen RESULTS.md) | 15.8 % | 9,478 (18.7 %) | 0 (0) | 0 (0) |
| 0.15 | + house gates + band 30 deg | 1.8 % | 1,095 (2.2 %) | 0 (0) | 0 (0) |

Every variant at every rate: `rates_results.json` -> `tables` (keys `q<rate>|merge0|<variant>` and `|all_merges|`).

## 3. The dangerous greens, spot by spot
- The 2 frozen-test greens at 1 kg/h (10.1 ppm on AH-A_(1), 22.2 ppm on AH-C_(2); `RESULTS.md` section 2): the
  wind band at north error 30 degrees removes the 10.1 ppm spot but **not** the 22.2 ppm one (case 15263, 8.6 m,
  2.6 m/s, the model says 0.10 ppm and still says < 0.13 ppm with the wind turned by up to 41 degrees). Only the
  basement gate removes it (AH-C_(2) has a basement).
- **New at 0.45 kg/h (UL 2201, Large/Not sure)**: the same spot (case 15263) is truly 9.97 ppm and the rule says
  GREEN (model 0.047 ppm; m9 x132 gives 6.2 < 9). Not removed by the band; removed by the basement gate. It is the
  one GREEN >= 9 ppm at that rate (2 over all merged versions).
- At the app's default 3 kg/h and at 1.5 kg/h: **0 GREEN with truth >= 9 ppm and 0 with truth >= 70 ppm**, with or
  without the extra checks, in every merged version.

## 4. Per house (3 kg/h, merge 0, GREEN spots / truly < 9 ppm spots)
| house | rule only | + band 30 deg | + house gates + band 30 deg |
|---|---|---|---|
| AH-A_(1) | 1,077 / 4,886 | 391 | 0 (basement gate: stair zone at -2.2..-2.9 m) |
| AH-A_(2) | 743 / 5,132 | 248 | **248** |
| AH-B_(1) | 907 / 5,679 | 276 | 0 (basement gate, stair zone) |
| AH-B_(2) | 707 / 4,814 | 204 | 0 (basement gate, stair zone) |
| AH-C_(1) | 0 / 5,026 | 0 | 0 (range policy: 3 storeys taller than any training house) |
| AH-C_(2) | 623 / 5,588 | 139 | 0 (basement gate, real basement) |

## What this means (plain words)
- **At the app's real default (3 kg/h) and at Medium (1.5 kg/h), no never-seen spot at 9 ppm or more was rated
  Lower risk**, with or without the extra checks. At 3 kg/h, 96.0 % of the >= 70 ppm spots are High risk and 4.0 %
  Warning (development: 95.8 / 4.2 / 0, `../round3_v4/size_rates.md`).
- **The price is caution.** At 3 kg/h the rule alone gives Lower risk to 13.0 % of truly low spots; the wind band at
  30 degrees cuts that to 4.0 %; with the basement gate as coded only 0.8 % remain, all on one house (AH-A_(2)).
  On these townhouses about 1 truly low spot in 5 (22 % at 3 kg/h) is **red**: the app sees the party walls as
  outside walls, so it over-predicts near them (over-caution, not a miss).
- **The wind band does not catch the known blind spot** (generator 8-9 m away in the house's wind shadow, model ~100x
  too low): one 22 ppm spot at 1 kg/h and the same spot at 9.97 ppm at 0.45 kg/h stay GREEN under the band; on these
  houses only the basement gate happens to remove it.
- **Limits**: simulations, not measurements; attached townhouses only (no never-seen detached house exists in NIST's
  release); post-hoc analysis; the basement gate's effect here depends on how NIST's files place the garage level,
  which a phone scan would not reproduce (`ScanConverter` puts the lowest scanned storey at 0 m, so in the app the
  gate depends on how a basement gets into the plan and on the user's "Basement?" answer, not on scan heights); the AH-C_(1) 3-storey house never gets GREEN.
