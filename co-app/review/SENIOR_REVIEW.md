# GenSpot prediction pipeline: senior ML / scientific-computing review

**Reviewer stance.** Harsh, the way a judge with an ML and engineering background would be.
**Scope.** `model/`, `pipeline/features.py`, `data/features/rooms_v2`, the Swift ports and predictor (`ios/GenSpot/Services/*`, `ios/GenSpot/Model/*`) and `docs/`. The physics bugs in `pipeline/review/PHYSICS_REVIEW.md` are not repeated here.
**Date.** 15 Dec 2026, against the round-1 files (model trained 10:00 UTC, `genspot_xgb.json` sha256 `ab6124fd2393f096`).
**Edits.** No file outside `co-app/review/` was changed. Every number below was computed in `/tmp/senior_review/` from `data/features/rooms_v2.parquet`, `data/sweep/sweep_v2.parquet`, the shipped model, and the LOHO predictions that `validate.py` wrote to `/tmp/genspot_model/out_v2/loho_predictions.parquet`. That file is identical in its fold margins to `model/validation/loho_folds.json`. The scripts are listed at the end.

**STATUS: v2.** It has all the findings and the numbers. One ablation, the house-fingerprint run in M7, is still running and is marked *(pending)*.

Severity scale:
* **BLOCKER**: a judge who finds this can fairly say a headline claim is false, or that the app does not do what the poster says.
* **MAJOR**: materially weakens the validation. Fix it before judging.
* **MINOR**: fix if there is time.
* **NIT**: polish.

---

## Summary for the busy reader

**What is genuinely good.**
* The nested leave-one-house-out (LOHO) is mechanically correct. The held-out house is never used for fitting, tuning, early stopping or margin sizing.
* The safety margin is sized on out-of-fold predictions, which is the right way.
* `RESULTS.md` has an honest limits section.
* The Core ML export handles `base_score` and float32 thresholds correctly, which most people get wrong.
* The full-pipeline "move it further away" check mostly holds (see m5).
* At the spot level the model ranks spots well. LOHO Spearman is 0.93-0.95 in every house.

**What is wrong.**
1. **The app does not run the model.** The model's main result is about a decision rule the app does not ship. That shipped rule calls **85 %** of all generator spots "Higher risk", including 62 % of spots beyond 20 ft.
2. **The plan is not tied to north.** So the wind is applied to the house at a random angle.
3. **The headline "6 misses vs 400 for the 20 ft rule" survives, but it is not an ML result.** A two-number straight line on the plume formula, given the same margin procedure, gets **4 misses and fewer false alarms (20,003 vs 20,753)**. All 6 of XGBoost's misses come from one house, DH-B_(1), whose leakage is a known data error. That same house also sets the shipped margin.

**Grade for validation rigor: C overall.**
* B+ for the in-simulator LOHO mechanics.
* D for whether the claims carry over to the app as built and to real houses.

The detailed grade is at the end.

---

## BLOCKERS

### B1. The app does not run the trained model (owner: Swift app)
* `ios/GenSpot/App/AppState.swift:63`: `let predictor: any COPredictor = PlaceholderPredictor()`.
* `CoreMLPredictor` needs a `RoomFeatureBuilding`, and no type in `ios/GenSpot` conforms to it. A grep finds only the protocol and comments (`CoreMLPredictor.swift:10-17`). `RoomFeatures.swift` can compute rows, but nothing adapts it to that protocol.
* So every number in the app today comes from the hand-written placeholder formula (`COPredictor.swift:39-146`). That formula uses `c*0.25*leakFactor*1.4` and is not XGBoost or CONTAM. `HOW_IT_WORKS.md` draws "XGBoost → Core ML model → CO per room in milliseconds".
* `CoreMLPredictor.predict` also falls back to the placeholder when it hits any error (`CoreMLPredictor.swift:161-170`), and it only `print`s the error. In a safety app, a silent switch of model is bad. It should answer "Can't tell" with a visible error.
* **Fix.**
  * Add `struct FeatureBuilder: RoomFeatureBuilding`. It should build **one** `FeatureScene` per house and per call (cache it) and return `RoomFeatures.names → value`.
  * Better: change the protocol to return all rooms' rows at once. As written, the zone grid calls the builder once per room per cell. That is O(rooms²) feature work per cell, and the grid has about 700 cells.
  * Wire `CoreMLPredictor` in `AppState`, and show a "model v… / PLACEHOLDER" badge on Results.
  * Run `GenSpotTests/FeatureParityTests` and `model/coreml_parity_check.py` on the Mac, and save their output in `model/validation/`. No evidence exists that either has ever been run.

### B2. The house plan is not tied to true north (owner: Swift app)
* The app treats "top of the plan" as north:
  * `Inputs.swift:11` (wind is "clockwise from north (screen up)");
  * `RoomEditorView.swift:47,503`;
  * `OpeningLabelView.swift:486`.
* The plan comes from RoomPlan/ARKit. Its horizontal axes point wherever the phone faced when the session started (`ARPlaceView.swift:11-13` says so). `ScanConverter` then **rotates** the plan so that the main walls line up with the axes (`ScanConverter.swift:27-33`, `planRotation`). Nothing reads a compass: grepping for `heading`, `CLHeading` and `gravityAndHeading` finds nothing.
* So the NWS wind direction hits the real house at an unknown angle. The wind-dependent features are wrong for a real scan:
  * features 3, 4 and 11;
  * all 8 plume features (23-30), which carry about 75 % of the model's gain.
  * In LOHO the angle was always correct.
* **Measured.** 1,500 random sweep spots (255 of them dangerous), all features recomputed with `features.case_features`, shipped model with the ×18.4 spot margin:

| Wind direction error | Missed dangerous spots | Typical change in worst-room prediction | 90th-pct change |
|---|---|---|---|
| none (correct north) | 0 of 255 | – | – |
| uniform ±45° (rough manual alignment) | 2 of 255 | ×1.20 | ×2.4 |
| uniform 0-360° (no alignment, today) | **6 of 255 (2.4 %)** | ×1.70 | ×6.1 |

  These rows were in the training set, so this is the best case. On an unseen house it will be worse. Compare 2.4 % with the 0.07 % LOHO miss rate that the poster quotes.
* **Fix.**
  * Record the true heading during the scan: run `CLLocationManager.startUpdatingHeading()` at scan start, or run the AR session with `.gravityAndHeading`.
  * Carry it through `ScanConverter` (add `planRotation`) and store `planNorthDeg` in `HouseModel`.
  * Fallback: a required "drag the arrow to north" step, with the phone's compass shown.
  * Convert `wind_from_plan = wind_from_true − planNorthDeg` before building features.
  * Unit test: rotating the plan and north together must leave all 30 features unchanged.

### B3. The validated decision rule is not the shipped one, and the shipped one barely discriminates (owner: Swift app, model, docs)
`RESULTS.md` validates one rule: "worst predicted room ×18.4 ≥ 70 ppm → higher". It calls a per-room margin "not recommended". The app does something else (`CoreMLPredictor.swift:177-202, 273-279`; `SafetyRules.level`, `COPredictor.swift:23-28`):

1. **The room multiplier decides.**
   * The app multiplies every room by the room multiplier: ×72.6 at 1 kg/h and **×182.6** at 0.15 kg/h.
   * The spot becomes "higher" if any room trips it.
   * Within 20 ft, `SafetyRules.level(ppm×mult)` also returns `.higher` when `ppm×72.6 ≥ 9`. That is a raw prediction of only 0.12 ppm.
2. **Distances are measured differently.**
   * The 20 ft floor and the 0.9 m "refuse" check use the distance to the nearest **opening** (`HouseModel.nearestOpeningDistance`).
   * Validation, the 20 ft baseline and the training range all use `distance_m`, the distance to the **building outline including the garage**.
   * A generator 0.3 m from a blank wall is never refused, although the training minimum is 0.9 m.
   * With no opening marked "leads outside", the distance is 1,000 m (`HouseModel.swift:249-260`), and every distance check passes.
3. **"Lower predicted CO" uses the raw prediction against 9 ppm**, with no margin.

**Measured: the app's actual 3-class output vs CONTAM, spot level, LOHO predictions, fold margins, 1 kg/h, distance = building outline:**

| CONTAM worst room | app: Lower | app: Can't tell | app: Higher |
|---|---|---|---|
| < 9 ppm (26,021 spots) | 7,259 | 4 | **18,758 (72 %)** |
| 9-70 ppm (15,871) | 12 | 0 | 15,859 |
| ≥ 70 ppm (8,108) | 0 | 0 | 8,108 |

* At 1 kg/h the app calls **85.5 % of all spots "Higher"**, including **62 % of spots ≥ 20 ft**. "Can't tell" almost never appears. Using distance-to-nearest-opening gives almost the same table.
* At 0.15 kg/h (the low-CO generator), the app calls 69 % of spots Higher. Yet only 259 of 50,000 spots really reach 70 ppm, and 63 % of the spots it flags are really < 9 ppm everywhere. The app would tell a family that bought a low-CO generator that almost everywhere is higher risk.
* The rule that `RESULTS.md` actually validates (spot margin only, plus SafetyRules) gives:
  * 14,772 correct "Lower" calls;
  * 11,018 false "Higher" calls;
  * **365 "Lower" calls where some room is 9-70 ppm**.
* **Fix.**
  * Choose one rule. Write a twin of `SafetyRules` + `cautiousLevel` in `validate.py` (`app_decision(...)`). Report its 3-class confusion matrix per held-out house, for both generator sizes.
  * Use the distance to the building outline for both the floor and the refusal, as in training.
  * Drop the room multiplier from the spot decision.
  * Give "Lower" its own margin at 9 ppm, sized the same way as the 70 ppm one.
  * Put the resulting table in RESULTS. Remove the "fewer false alarms than the 20 ft rule" sentence (see M1).

---

## MAJOR

### M1. The ML adds nothing to the safety warning over a one-feature line, and the baselines are straw men (owner: model, docs)
`validate.py` gives XGBoost a margin but uses the distance line and the plume line as raw regressions, with no margin. A raw regression line almost never predicts above the line, so it misses 100 % and 95 % of dangerous spots by construction.

**Measured.** I gave every method the **same nested margin procedure**: sized on inner LOHO over the 5 training houses for zero misses, then applied to the held-out house. Results at the spot level, 1 kg/h, 8,108 dangerous and 41,892 non-dangerous spots:

| Method (same margin procedure for all) | Missed dangerous spots | False alarms | Margin range over folds |
|---|---|---|---|
| **XGBoost, 30 features (shipped)** | 6 (all in DH-B_(1)) | 20,753 | ×15-26 |
| Line on `log f_plume_room_max_ppm` (2 numbers) | **4** | **20,003** | ×12-14 |
| Line on `log f_plume_house_max_ppm` | 2 | 21,363 | ×25-32 |
| Line on `log f_plume_house_windward_ppm` | 2 | 25,657 | ×40-47 |
| Distance line | 0 | 32,593 | ×62-71 |
| Distance threshold sized on 5 houses (10.45 m = 34 ft) | 1 | 31,367 | – |
| Distance threshold at equal false alarms (5.2 m = 17 ft) | 640 | 20,813 | – |
| CPSC 20 ft rule (as in RESULTS) | 400 | 23,146 | – |
| CPSC rule as CPSC states it: ≥ 20 ft **and** exhaust away | 95 | 37,030 | – |

What this means:
* At the operating point the app cares about, XGBoost is no better than a two-parameter line on the plume formula. Its margin is also less stable across folds (×15-26 against ×12-14). The physics formula does the work. Total gain agrees: `f_plume_house_windward_ppm` alone carries 39 % and the 8 plume features about 75 %.
* What XGBoost does add is a better **continuous estimate**: median error ×1.66 against ×2.1, and Spearman 0.87 against 0.74. That matters for the per-room numbers and the green-zone ranking, not for the yes/no warning. Say exactly that.
* Against distance alone, the honest gain is this: to catch almost every dangerous spot by distance you need about **34 ft**. The model and margin catch the same with about **10,600 fewer false alarms** (25 % of the safe spots). That is a real and defensible result. Use it instead of "67× fewer misses than the 20 ft rule".
* The 400 misses of the 20 ft rule split evenly by exhaust direction (random 106, toward 100, side 99, away 95). The simulator gives exhaust direction almost no effect (physics review finding 6). So CPSC's "point the exhaust away" clause gets no credit here, though TN 1666 says it cuts indoor CO by 83-97 %. Do not word the comparison as "CPSC's advice misses 400"; say "a pure 20-ft distance cut misses 400 in our simulator".
* Every count above is **inside the simulator**. Physics review finding 1 shows that the simulator's CO at 9-11 m is 15-40× below NIST's FDS study TN 1666. Spots beyond 20 ft, where the model and the rule disagree, are exactly the least-validated part of the "truth".
* **Fix.** Add these baselines to `validate.py`, using the same margin function for every method. Report a full curve of misses against false alarms for each method; a thresholded line at several margins gives the curve. Rewrite the RESULTS headline around the matched comparison.

### M2. The zero-miss margin is set by one house with a known data error, and its generalisation is overstated (owner: model, docs)
Per held-out house, this is the spot multiplier needed for zero misses at 1 kg/h, against the one sized on the other 5:

| Held-out house | Needed | Got (sized on other 5) | Next-largest needs |
|---|---|---|---|
| DH-A_(1) | ×14.8 | ×26.3 | ×9.7, ×8.3 |
| DH-A_(2) | ×15.0 | ×19.6 | ×10.1, ×9.1 |
| **DH-B_(1)** | **×19.5** | **×15.2** → 6 misses | ×18.8, ×17.6 |
| DH-B_(2) | ×11.5 | ×17.9 | ×11.3, ×9.8 |
| DH-C_(1) | ×6.9 | ×17.6 | ×5.5, ×4.8 |
| MH-A_(1) | ×5.0 | ×18.1 | ×4.5, ×4.3 |

* All 6 LOHO misses come from DH-B_(1). That is the house whose walls are about 30× too leaky (physics review finding 5).
* The shipped ×18.4 is driven by DH-B_(1)'s inner out-of-fold gaps. Five of the six houses needed at most ×15.
* Once the DH-B_(1) fix lands, the margin and the "6 misses" headline will both change. **Do not quote either until it is re-run.**
* The margin is a maximum over 6 houses. Even if the houses were exchangeable, the chance that a 7th house needs more than the worst of 6 is about **1 in 7**. That is before the phone-scan shift (B2, M3, M4).
* "6 of 8,108 (0.07 %)" treats spots as independent. They are not: every miss came from one house, and mirrored copies are exact duplicates. For "does the margin carry over to a new house", the effective sample size is 6.
* **Fix.**
  * Publish the table above.
  * Report misses per house, not a pooled percentage.
  * Say plainly: "with 6 houses we cannot rule out about a 1-in-7 chance that a new house needs a larger margin."
  * Prefer a margin that degrades smoothly (for example ×2 on top of the largest gap, or a margin per distance band) over the bare maximum.
  * Get more houses (M6).

### M3. An attached garage left out of the outline causes real misses (owner: Swift app, docs)
* Training always used the building outline **including** the garage (`features.building_outline`). The app gets the garage only if the user draws it in `RoomEditorView` (`HouseModel.garageRects`). A RoomPlan scan of the living space never contains it.
* **Measured.** On the same 1,500 spots, I recomputed features with the outline drawn around the rooms only, for the 5 houses with a garage. The shipped model with the ×18.4 margin then missed **15 of 219 dangerous spots (6.8 %)**, against 0 of 219 with the garage. The 90th-percentile change in worst-room prediction was ×5.1.
* Garages are the classic CO entry path. A judge will ask about this.
* **Fix.**
  * Make "Is there an attached garage? Which side? About how big?" a **required** step before any result.
  * If the answer is unknown, run both with and without the garage and take the worse.
  * Add this exact test to `validate.py`.

### M4. Shift between the training data and a phone scan is not handled or measured (owner: Swift app, pipeline, model)
* **Number of rooms.**
  * `f_house_n_rooms` takes only 6 values in training (7, 8, 10, 11, 13, 15), one per house.
  * The scan converter falls back to a single "Scanned space" room (`ScanConverter.swift:401, 567-570`). That gives n = 1, far outside training. Trees just clamp it to the nearest training value.
  * **Measured.** Merging each floor's rooms into one "Scanned space" lowers the predicted worst room by about **×0.73 on average** in every house (median change ×1.39, 90th percentile ×2.2). That is a systematic **under**-prediction. In-sample, the ×18 margin still absorbed it.
* **Floor heights.**
  * Training puts the ground floor at z = 0 and the basement at −2.44 m (DH-C_(1)). The manufactured home MH-A_(1) has every room at z = 0.9 m.
  * The app sets the **lowest scanned story** to 0 and uses 2.7 m per storey (`ScanConverter.swift:42, 594`). A scanned basement becomes "ground", and the ground floor becomes 2.7 m.
  * **Measured** on DH-C_(1) by shifting floors as the app would: median change ×1.22, 90th percentile ×1.54.
* **Leakiness.**
  * `f_leak_factor` is a **relative** multiplier on each NIST house's own leakage. Across the 5 good houses, the air changes per hour (ACH) per unit of leak factor range from 0.24 to 0.60. DH-B_(1) gives 5.5.
  * So "leak factor 1.0" is not one physical house. The app maps year built to 0.7-1.8 (`Inputs.swift:56-63`), and its own comment says "to be fitted".
  * The model gives this feature 0.5 % of total gain. So the year-built question the app asks barely changes the answer, while the UI implies it matters.
* **Out-of-range guards.** "Refuses outside its training" (`HOW_IT_WORKS.md`) is only true for distance and wind (`SafetyRules`). Nothing checks:
  * number of rooms;
  * house volume or height;
  * temperature (trained −10 to 35 °C);
  * open-window area (trained 0.04-0.72 m², doors up to 1.8 m²);
  * a mobile home.
* **Fix.**
  * Add an out-of-range check over all 30 features, using per-feature [min, max] from the training table stored in `feature_order.json`. Answer "Can't tell" when any feature is out of range.
  * Fix the floor convention: ground floor = 0, basement negative.
  * Either make `f_leak_factor` physical, by giving every house an absolute ACH50 × multiplier in training and asking or estimating ACH50 in the app, or drop it and say so.
  * Require at least 2 rooms. Otherwise show "Can't tell: split the scan into rooms".

### M5. Weather handling in the app does not match what was simulated (owner: Swift app)
* The simulations hold **one constant wind for 8 hours**. The app's "worst case" (`WeatherService.swift:104-113`) combines the **calmest** hour's speed and direction with the **coldest** hour's temperature. That weather may never occur.
* Calm-hour wind directions are the least reliable part of a forecast.
* The model says direction matters a lot, and calm is not always worst. The wall build-up term peaks in moderate wind blowing at the house.
* **Fix.** Predict each of the 8 forecast hours, which is cheap, and report the worst hour. Also show the spread across hours as uncertainty. Say "steady wind assumed" in the docs.

### M6. There is no untouched test house, and design choices were made by looking at the LOHO results (owner: model, pipeline)
* The model's fitting, tuning and margin never see the held-out house. But the feature set, `WINDWARD_FLOOR`, the log floor, "spot rather than room", miss rate = 0, and the move from draft to v2 were all chosen after looking at pooled LOHO results on the same 6 houses. Round 2 will do the same again.
* So the LOHO numbers are a development score, not a final test.
* `data/houses/floorplans2024.pdf` lists **5 attached-house models (AH-A23 (1), (2), AH-B23 (1), (2), AH-C23 (1)) and 5 apartment models** from the same NIST release. Their `.prj` files were not used.
* **Fix.**
  * Get the AH-* `.prj` files from NIST.
  * Treat party walls as non-exterior.
  * **Freeze** the model and the decision rule, then run them **once** on the AH houses.
  * Report that result as the headline "never-seen house" test, whatever it shows. It is the strongest single thing the project can add to its validation.

### M7. House-level features act as a house ID (owner: model)
* `f_house_n_rooms` is a perfect house identifier. `f_house_volume_m3`, `f_house_height_m` and `f_house_ext_wall_len_m` vary only through stretching. `f_room_floor_z_m = 0.9` exists only in MH-A_(1).
* Trees can use these to memorise per-house quirks. This shows as training RMSE 0.32 against LOHO 0.41. It also explains why a new layout can end up wherever the tree's edge bins fall.
* Ablation (LOHO on a 160k-row subset, same settings, with and without the 4 house-geometry features): *(pending; see the table appended below when it finishes)*.
* **Fix.** Use physically normalised versions (room volume / house volume; ext wall length / perimeter) or drop them. Report the ablation either way.

### M8. Documents claim things that are not true or not yet done (owner: docs)
* `HOW_IT_WORKS.md`: "Cautious estimate. Warnings use a high (90th percentile) estimate".
  * No 90th-percentile model ships. The model predicts roughly the median in log space.
  * `Inputs.swift:85` (`peakPPM // cautious (90th percentile) estimate`) repeats the error.
  * The quantile model that exists is the 95th percentile, and it is not exported.
* `HOW_IT_WORKS.md`: "Refuses outside its training". Only distance and wind are checked (M4).
* `HOW_IT_WORKS.md`: "eric's own house is a 7th test house the model never saw". The repo holds no data or results for it. It also has no CO ground truth, so it would test the scan, not the accuracy. Remove it or reword it as a plan.
* `HOW_IT_WORKS.md`: "matches NIST TN 1637 within about 1.3x". That is on the cases the constants were **fitted** to, so it is in-sample. The out-of-sample comparison with TN 1666 is 15-40× off at 9-11 m (physics review). State both.
* `HOW_IT_WORKS.md` / `genspot_common.py:6`: "about a second per house … cannot run on an iPhone".
  * The sweep manifest measures **0.033 s per case per worker** (`sweep_v2.manifest.json`). So speed is not the honest reason for the surrogate.
  * The honest reason: CONTAM needs a leakage-path network the phone cannot measure, and ContamX is not packaged for iOS.
* `RESULTS.md`: "We checked the shipped model on 2,000 random rooms: it makes no such violations."
  * No script in the repo does this.
  * A one-feature-at-a-time check is guaranteed by construction, so it proves nothing.
  * Replace it with the full-pipeline check in m5.
* `RESULTS.md`: "the model with the margin … raises fewer false alarms than the rule". The shipped app never calls a spot within 20 ft "Lower", so the app can **never** have fewer false alarms than the 20 ft rule. (And see B3.)
* `RESULTS.md`: "1.66x typical error". This is pooled over all rooms, and 70 % of them are below 9 ppm. Stratified by true CONTAM value, LOHO:

| True room peak (1 kg/h) | Rooms | Median error factor | Median pred / true | 90th pct factor |
|---|---|---|---|---|
| < 1 ppm | 167,532 | ×1.55 | ×1.27 (high) | ×5.2 |
| 1-9 | 202,937 | ×1.60 | ×0.93 | ×3.9 |
| 9-70 | 128,117 | ×1.85 | ×0.67 (low) | ×5.0 |
| ≥ 70 | 34,743 | ×1.97 | **×0.53 (low)** | ×6.8 |

  Put this table in RESULTS. The rooms that matter are predicted about **half** their true value on a typical day. That is why the margin is needed.
* "XGBoost: 377 small decision trees". These are depth-8 trees with up to 256 leaves each. "Small" is a stretch, and an ML judge will notice.

---

## MINOR

### m1. Reproducibility (owner: model, pipeline)
* `co-app/` has no git repository. Code versions are only the `code_version_sha1` hash of the pipeline files in the sweep manifest.
* `train.py`, `validate.py` and `genspot_common.py` were modified at 10:13. The shipped `genspot_xgb.json` and `feature_order.json` were written at 10:01. So the shipped model was made by a slightly different version of the code than the one in the folder.
* `loho_predictions.parquet`, the basis of every RESULTS number, exists only in `/tmp/genspot_model/out_v2/` and will disappear. Copy it into `model/validation/`.
* `feature_order.json` records an absolute table path, but no table sha256, sweep seed, feature-code sha, plume parameters, Python version or package lock. There is no `requirements.txt`.
* **Fix.**
  * `git init` the project, and commit before every training run.
  * Write `model/MANIFEST.json` with: sha256 of the table and sweep, code shas, `plume.DEFAULTS`, seeds, `pip freeze`, the command line, and wall time.
  * Copy the LOHO predictions into `model/validation/`.
  * Determinism: two identical fits of the shipped settings *(pending; result appended below)*.

### m2. The physics, the Swift port and the model can drift apart (owner: model, Swift app, pipeline)
* The pipeline agent is changing `plume.py` now. The model, `features.py`, `PlumeModel.swift` (hard-coded `PlumeParams`) and `ios/parity/parity_cases.json` must all change together.
* Nothing checks this at run time. The `.mlmodel` metadata holds the model sha but **not** the plume parameters or the features-code sha. Confirmed by reading `GenSpotCO.mlmodel` user metadata.
* **Fix.**
  * Store `plume_params_json` and `features_code_sha` in the `.mlmodel` metadata.
  * At startup in Swift, compare them with `PlumeParams.defaults`. If they differ, refuse with "Can't tell".
  * Regenerate the parity cases from the new `plume.py`.

### m3. The Swift parity test cannot catch convention mismatches (owner: Swift app)
* `ios/parity/make_parity_cases.py` ports the **app's** HouseModel→features step to Python "line for line like RoomFeatures.swift", then feeds that to `case_features`.
* That catches porting bugs. It cannot catch differences between how **training** got exterior walls (CONTAM sketch, `prj_tools.room_geometry`) and how the **app** gets them (RoomPlan walls snapped within 0.3 m). Examples:
  * a wall shared with an unscanned garage counts as exterior in the scan, but is interior in training;
  * RoomPlan measures wall surfaces, while training uses wall centre lines;
  * window centre heights differ.
* **Fix.** Build one NIST house by hand as a `HouseModel` (from `floorplans2024.pdf`), run the app path, and compare with the `rooms_v2` rows for the same case. Report the feature differences.
* Related latent issue: `RoomFeatures.extWallPieces` reads `isExterior` (`RoomFeatures.swift:486`), while the drawing and labelling code read `facesOutside`. Once the user can correct a wall, the model will ignore the correction. Use one flag.

### m4. Hyperparameter search details (owner: model)
* Inner tuning uses early stopping on the inner held-out house and scores on that same house (`genspot_common.py:231-234`). The inner scores are therefore slightly optimistic. The outer folds stay clean. Say so in RESULTS.
* The search covers only 8 configs, and the chosen tree count hit the 500 cap in 3 of 6 folds.
* The quantile model reuses the squared-error settings, so its numbers are not tuned.

### m5. The monotone claim versus the full pipeline (owner: docs)
* Monotone constraints only promise "this one feature up, the others fixed".
* **Measured with the full pipeline.** I moved the generator straight away from the house along 1,500 rays, 14 steps from 0.9 to 20 m, recomputing every feature. The worst-room prediction rises by more than ×1.25 somewhere farther out on **3.0 %** of rays, and by more than ×2 on 0.1 %. The maximum rise is ×2.3. The prediction at 20 m never exceeds the one at 0.9 m.
* This is a good result. Report it in place of the "2,000 random rooms" sentence. A rise is not automatically wrong: the leeward cavity is real physics.

### m6. Generator emission is fixed at two sizes (owner: Swift app, docs)
* The app offers only 1.0 and 0.15 kg/h (`Inputs.swift:66-72`). Real emissions vary a lot with engine size and load. The 1 kg/h value is NIST's figure for one about-5 kW unit near full load.
* The model scales linearly, which is fine. But the margins were sized only at those two values.
* **Fix.** State the assumption on the results screen. Optionally add a "large generator (2 kg/h)" option that uses the 1 kg/h margins, which is conservative.

### m7. The log floor and the metrics (owner: model)
* `PPM_FLOOR = 0.05` at 1 kg/h is fine for the 9 and 70 ppm lines at both generator sizes.
* But it compresses errors for the 31 % of rooms under 1 ppm, which helps the pooled median look good (m8 table).
* The float32 handling is correct: thresholds are exact float32, and Swift rounds inputs with `Float(v)`. The NaN guard in Swift is good.

---

## NIT

* `RESULTS.md` calls the 95th-percentile model "a 95th-percentile model". It is a quantile **regression** in log space, with uncalibrated coverage. Report its actual LOHO coverage (the share of rooms below the q95 prediction).
* `validate.py` and `RESULTS.md` call the distance and plume regressions "baselines", but give them no margin. Rename them "raw regression lines" or fix them (M1).
* `FEATURE_SPEC.md` "Floors" still says "The app's `HouseModel` has no floors yet". It now does (`Room.floorZ`); update it.
* The 3-class output collapses to 2 classes in practice. "Can't tell" appears in 4 of 50,000 spots at 1 kg/h (B3). Either give it a real band or drop it.
* `SafetyRules.higherPPM` is commented "EPA/CPSC-style alarm territory". Cite UL 2034 (70 ppm alarms within 60-240 min) and EPA's 9 ppm 8-h NAAQS explicitly. The app compares the 8-h **peak** with an 8-h **average** standard; that is conservative, so say so.

---

## What is already right (say so to judges)

* LOHO holds out every variant of a house: `base_house` grouping, checked in `validate.py:77-78`.
* Hyperparameters, early stopping and margins all come from inner folds only (`validate.py:83-98`).
* The Core ML export avoids the coremltools xgboost-converter `base_score` bug. It stores float32 thresholds exactly, sends NaN to the default branch, and checks leaf by leaf against xgboost on 10,000 rows including edge cases.
* At the spot level the raw model is reasonably calibrated in the middle of the range. LOHO worst-room prediction against CONTAM:

| Raw worst-room prediction (1 kg/h) | Spots | CONTAM median | P(CONTAM ≥ 9) | P(CONTAM ≥ 70) |
|---|---|---|---|---|
| < 1 ppm | 9,194 | 0.52 | 0.2 % | 0 |
| 1-3 | 9,952 | 2.2 | 5 % | 0 |
| 3-9 | 9,964 | 7.1 | **38 %** | 0.3 % |
| 9-20 | 6,010 | 19.6 | 85 % | 2.9 % |
| 20-40 | 5,156 | 39.5 | 96 % | 19 % |
| 40-70 | 3,636 | 68.9 | 98 % | 49 % |
| 70-150 | 3,635 | 115 | 99 % | 78 % |
| ≥ 150 | 2,453 | 199 | 100 % | 94 % |

  This table is easier for a judge to understand than a multiplier. A "Lower" call on a raw prediction of 3-9 ppm is wrong at 9 ppm 38 % of the time. That is why "Lower" needs its own margin (B3).
* Spot ranking is strong in every held-out house (Spearman 0.93-0.95). The green-zone map ("this spot gives about 5× less CO than that one") is the most defensible use of the model. Lean the pitch on it.

---

## What a judge will ask, with honest answers

1. **"How do you know it works in a real house?"** We don't yet. The "truth" is CONTAM plus our plume formula. No CO was measured. We tested whether the AI copies the simulator on house layouts it never saw (6 NIST houses). NIST's own FDS study shows our outdoor plume is 15-40× too low at 9-11 m in strong wind, so we call those spots "Can't tell", not "Lower". *(Only say the last part once the app does it.)*
2. **"Why not just run CONTAM?"** CONTAM needs every leak path and interior connection, which a phone scan cannot see, and the engine is not available on iOS. Speed is not the reason: a run takes 0.03 s on a laptop. The surrogate learns from features the phone can compute.
3. **"What does the AI add over your physics formula?"** For the yes/no warning, almost nothing: a straight line on the plume formula with the same safety margin does as well. The AI improves the per-room CO estimate (typical error ×2.1 → ×1.66) and the ranking of spots (Spearman 0.74 → 0.87). That ranking drives the green-zone map. *(This is honest, and judges respect it.)*
4. **"6 misses out of 8,108 sounds too good."** All 6 are in one house, DH-B_(1), whose NIST file has a leakage error. The margin is the largest gap across 6 houses, so a 7th house has about a 1-in-7 chance of needing more. With 6 houses, the honest unit of evidence is houses, not spots.
5. **"How often does your app say 'Higher risk'?"** Answer with the real number for the rule you ship, from the `app_decision` table (B3). Today's code says 85 %. If you don't know the number, that is the worst possible answer.
6. **"Was the test set truly unseen?"** For fitting, tuning and margin, yes: nested leave-one-house-out. But we designed features and thresholds while looking at those same results. So we froze the model and tested it once on NIST's attached-house models. *(Only if M6 is done.)*
7. **"What if the scan is wrong: north, garage, one big room?"** Give the measured numbers (B2, M3, M4) and the guards you added.
8. **"Why 70 and 9 ppm? Why the peak?"** UL 2034 home alarms sound at 70 ppm within 1-4 hours. 9 ppm is EPA's 8-hour outdoor standard. We use the 8-hour peak, which is stricter than an 8-hour average.
9. **"Is the model on the phone the same as in Python?"** It was exported with exact float32 thresholds and checked tree by tree on 10,000 rows. *(After the fix:)* We also checked it on the iPhone with Core ML, and the Swift feature code against Python on N cases (attach the logs).
10. **"What would make you change your mind?"** A real CO measurement disagreeing in direction or rank, for example a spot the app calls lower showing higher CO. The next step is a sensor test with a fire department or university, using the ranking of spots, not absolute ppm.
11. **"Is this a CO detector? Could it give false reassurance?"** No, and the app never says "safe". Every result tells the family to run a battery CO alarm. *(Make sure "Lower predicted CO" carries this every time it appears.)*

---

## Overall grade for validation rigor

| Aspect | Grade | Why |
|---|---|---|
| ML hygiene inside the simulator (grouped CV, nested tuning, out-of-fold margin) | **B+** | Done properly. Minus: no frozen test house, decisions made from the pooled LOHO, inner early stopping. |
| Fair baselines and metric choice | **C−** | Baselines without a margin are straw men. Pooled metrics are dominated by easy rooms. The spot-level unit is good. |
| Uncertainty and generalisation claims | **C−** | Extreme-value margin from 6 houses, driven by a data error. Correlated spots counted as independent. |
| Agreement between what is validated and what ships | **D** | The app uses the placeholder. The shipped rule differs and flags 85 %. There is no north reference. Garage and room-split shifts are unguarded. |
| Reproducibility | **C** | Seeds and a manifest exist. No git, prediction files in /tmp, code changed after training, no lock file. |
| Honesty of the write-up | **B−** | The limits section is better than most. Several specific overclaims (M8). |
| **Overall** | **C** | The engine is sound. The claims run ahead of the product. Fixing B1-B3 and M1-M3 would raise this to B+/A−. Adding the frozen AH-house test (M6) would make it A−. |

---

## Scripts (scratch, reproducible)
All in `/tmp/senior_review/`:
* `a1.py`: reproduces 6 / 20,753; per-house required margins; 20 ft misses by exhaust mode.
* `a2.py`: every baseline with the same nested margin; distance thresholds.
* `a3.py`: the app's `SafetyRules` + `cautiousLevel` as shipped, as a 3-class confusion matrix.
* `a4.py`: error stratified by CONTAM level; spot reliability table.
* `probe.py` / `probe_an.py`: features recomputed with wind rotated, floors merged, basement shifted, garage left out, and generator moved along rays; scored with the shipped model.
* `fp.py`: house-fingerprint ablation and determinism check.

They read only the shared files, and copies are in `co-app/review/scripts/`.
