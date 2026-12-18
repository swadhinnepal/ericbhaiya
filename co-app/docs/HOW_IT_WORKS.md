# How Heme works (model 3.0, three-level answer)

Heme (the app's code and model files still use its old name, GenSpot) answers one question for one family: if I run my generator *here*, which rooms of my house get the most carbon monoxide (CO)? For each generator spot it gives one of three answers:

* **High risk** (red): the worst room's predicted CO (middle estimate) reaches 3 ppm, a third of Heme's 9 ppm line because the estimate can be several times too low, or the generator is closer than 3 ft to the house.
* **Lower risk** (green): only when the tested "lower" rule passes (stage 7), the live weather forecast loaded, and the house is a real scan (never the demo house). The app then says: "Lower predicted risk for the next 8 forecast hours, if windows and doors stay as marked. Opening any window or door can change this: check again. Dangerous CO is still possible: use working CO alarms."
* **Warning** (yellow): everything else. Warning never means "okay": CO could still reach dangerous levels.

The app never uses the word "safe". Working CO alarms are always required.

*Build status, 18 Dec 2026:* the last Xcode build on eric's Mac was at about 12:40 am CT on Dec 18 (about 06:45 UTC), covering the changes up to wave 5, and it compiled and ran (the XCTest target ran there at the earlier build, about 10:45 pm CT on Dec 17). Everything changed after it (waves 6, 7 and 7b, the F1 packages: the "How Heme's AI works" page, the wind-shadow check, the suggested spot, mph and °F; and the F2 packages: the line under the map when no spot is Lower risk, the new Warning and Lower-risk wording, and the rest; and the F3 packages: the line under the map before north is set, the caution page's Lower-risk sentence, and the GenSpotTests target added to the repo's project file) was made and tested in the cloud only and is **not yet rebuilt in Xcode**. The repo's `ios/GenSpot.xcodeproj` now has the test target but has not been opened in Xcode. The latest Linux harness run (`ios/linux_check/`, which compiles the 30 non-UI app files and skips the 27 UI files; Dec 18, about 13:00 UTC) ran 771 tests with 0 failures and 1 skipped (`testMissingModelThrows`, Linux only). Neither is a real-world test: all answers are still checked only against simulations.

## Why this matters

* **People die from this every year.** The U.S. Consumer Product Safety Commission (CPSC) counted 742 carbon monoxide deaths associated with portable generators from 2012 to 2022 (749 for all generators), in its latest generator report (July 2023, Table 1): https://www.cpsc.gov/s3fs-public/Generators-and-OEDT-CO-Poisoning-Fatalities-Report-2023-final.pdf?VersionId=4OFh0HpOo9Qm.UhT2hGJHFdLPJTyZK7E . CPSC's 2026 winter-storm safety release puts the average at about 100 U.S. deaths a year from portable-generator CO poisoning (from its annual estimates): https://www.cpsc.gov/Newsroom/News-Releases/2026/As-Winter-Storms-Threaten-Millions-in-the-US-CPSC-Issues-Safety-Tips-to-Help-Families-Prevent-Carbon-Monoxide-Poisoning-and-Fires
* **Most of these deaths happen at home.** In the same 2012-2022 report, residential locations account for 77 % of generator-related CO deaths. Power outages, mostly from weather (ice/snow storms, hurricanes/tropical storms), are one of the three most common reasons the generator was running; temporary outages were involved in 18 % of generator deaths. So outages are a common setting, not the majority of cases.
* **CPSC's advice, which Heme keeps:** run a portable generator outside only, at least 20 feet from the house; point the exhaust away from the home and other buildings people can enter; never run it in a home, garage, basement, crawlspace or shed (opening doors or windows does not ventilate enough); and install battery-operated or battery-backup CO alarms on each level and outside sleeping areas (2026 release above). Heme's green answer never goes inside CPSC's 20 ft.
* **What is missing:** the 20 ft advice is one number for every house. It cannot say which rooms of *this* house get the most CO from *this* spot in *tonight's* wind. That is the gap Heme tries to fill.

## Who Heme is for, and its limits

* **For:** a household that is about to run a portable generator during a power outage and has to choose where to put it.
* **Needs:** an iPhone or iPad with LiDAR to scan the home (Apple RoomPlan). Without LiDAR, the app runs only on its built-in demo house, which is an example, not your home.
* **Limits:**
  * No LiDAR means demo only. The demo house never shows green; the best it can show is Warning.
  * Green needs the live National Weather Service forecast, so it needs internet. Without the live forecast, the app never shows green.
  * Every number comes from simulated houses (NIST CONTAM plus our plume formula), not from CO measured in real homes. See "Honest limitations" below.
  * It is not a CO detector. Working CO alarms are always required.

Updated 17 Dec 2026 for the shipping rule (three levels since 17 Dec; model 3.0 trained on `rooms_v4`). The rule and its numbers come from `model/validation/round3_v4/three_level_rule.md`, `model/validation/round3_v4/revalidation_dec17/README.md` and `model/validation/round3_v4/baseline_compare/README.md`. Stages 1-6 below were written for round 2 (`rooms_v3`, 533,329 room rows). Round 3 kept the same physics, model settings and test, and added merged-room versions, smaller houses, calm wind and 0-6 open windows: 50,000 cases and 1,152,807 room rows (`model/RESULTS.md`). Round 1 is archived in `model/validation/round1/`.

*Before 17 Dec 2026* the app used three different labels (Higher / Can't tell / Lower) and a different red line: worst room × a multiplier m70 (about ×97) ≥ 70 ppm. That made it say "Higher risk" next to rooms predicted at 3 and 5 ppm, so eric asked for the answer to match real CO numbers. The green test did not change.

## The big picture

```
 SLOW PHYSICS (once, on a computer)                  FAST AI (every tap, on the iPhone)
 ──────────────────────────────────                  ──────────────────────────────────
 6 NIST house files (real U.S. house types)          LiDAR scan of YOUR house (Apple RoomPlan)
   + stretched / leakier variants                               │
        │                                             you place the generator (drag or AR)
 plume.py: CO in the yard air at every crack,                   │
 vent, door and open window (formula tuned            tonight's wind + temperature (NWS)
 to NIST simulation studies TN 1637 / TN 1666)        + indoor temperature
        │                                                       │
 NIST CONTAM: moves that air room by room,            features.py logic ported to Swift:
 every 5 min for 8 hours                              30 numbers per room
        │                                                       │
 50,000 runs ► 1,152,807 room rows ► XGBoost (377 trees) ► Core ML model ► CO per room in ms
        │                                                       │
 leave-one-house-out test ► safety multiplier m9 ► answer: High risk / Warning / Lower risk
                                                                │
                                                      Results: rooms, lower-CO zone, 3D airflow
```

The physics is slow and needs things a phone cannot see (every hidden crack in the walls). So we run it 50,000 times ahead of time and teach a small AI model to copy its answers from things a phone *can* measure.

## Which parts are AI and which are not

| Part | Input | Output | Is it AI? |
|---|---|---|---|
| **Room scan** (`ScanView.swift`, `ScanConverter.swift`) | iPhone LiDAR | Walls, windows, doors in metres | Yes, but it is **Apple's** AI (RoomPlan). We credit it. |
| **Plume formula** (`pipeline/plume.py`) | Generator spot, exhaust direction, wind | CO in the outdoor air at each opening | No. A physics formula with constants fitted to NIST simulation results. |
| **CONTAM** (`pipeline/run_contam.py`) | House file + outdoor CO + wind and temperatures | CO in every room every 5 min for 8 h | No. NIST's airflow simulator. |
| **Surrogate model** (`model/ship.py`, tested by `model/calibrate.py`) | 30 numbers about one room and the situation | That room's 8-hour peak CO | **Yes. This is the AI we built**: XGBoost trained on CONTAM's answers. |
| **Decision rule** (`CoreMLPredictor.spotLevel()` and `SafetyRules` in the app; scored in Python by `model/validation/round3_v4/scripts/three_level_eval.py`) | Model output, distance to the house outline, one multiplier (m9), wind, training ranges, openings, weather source | High risk / Warning / Lower risk | No. A fixed rule. Its one multiplier was sized by testing. |
| **3D airflow view** (`Airflow3DView.swift`) | House, generator, wind | Animated streamlines | No. A picture of the idea. The numbers come from the model. |

## Stage by stage, in plain words

### 1. The outdoor plume formula (`pipeline/plume.py`)

CONTAM only moves air between rooms. It must be told how much CO is in the outdoor air at every opening. NIST used big fluid-dynamics (CFD) simulations for that. We use a short formula with five parts:

1. **Gaussian plume.** The wind carries the exhaust; it spreads sideways and upward. Standard textbook air-pollution formula.
2. **Near-field "pool".** Close to the generator, exhaust also spreads by turbulent mixing. Round 2 fix B: it can only spread a short way *against* the wind (about 3 m), not equally in every direction.
3. **Exhaust jet.** The plume starts a short distance out from the muffler. That start point can move at most half way toward the house.
4. **Windward-wall build-up.** Air piles up on a wall the wind hits head-on. Round 2 fix A: only for openings *downwind* of the generator.
5. **Leeward cavity.** Behind the house, in its wind shadow, CO can collect.

The constants were fitted to two NIST studies. Both are **computer simulations, not measurements**:

* **NIST TN 1637** (Wang & Emmerich 2009). A one-story house, based on a manufactured house on the NIST campus. The outdoor air was simulated with **CFD0, an isothermal RANS CFD code** (no hot exhaust), coupled to CONTAM. **It is not FDS.** Our **central** constants are fitted to it. Typical error about ×1.2-1.3. This is **in-sample**: we fitted to these exact cases, so it shows the formula *can* match, not that it is right.
* **NIST TN 1666** (Wang, Emmerich & Powell 2010). Two-story houses, simulated with **FDS, a large-eddy CFD code that includes the hot exhaust jet**. It finds much more CO far from the generator. Our central constants are about **×6-7 off on a typical TN 1666 case** and **10-22× too low at 9-11 m in 5-10 m/s wind**. So we fitted a second, **cautious** set of constants to TN 1666.

Both plume sets run in the same CONTAM run as two CO tracers, so they see exactly the same airflows. Each room gets three labels: **central**, **cautious**, and **upper = the larger of the two, room by room**. The warning margins are sized against **upper**. The cautious label alone is *not* always higher (it is lower than central in 44 % of rooms, because its long jet carries CO past the house close in). That is why we take the max.

### 2. CONTAM (`pipeline/run_contam.py`, `pipeline/prj_tools.py`)

CONTAM is NIST's multizone airflow program. Given a house file (every room, crack and vent, and their sizes), the wind, and the indoor and outdoor temperatures, it works out how air flows between rooms and the outside, and moves CO with that air. We run it for 8 hours in 5-minute steps, HVAC off (a power outage). We keep each room's **8-hour peak** and **8-hour mean** CO.

CONTAM is linear in the emission rate, so everything is computed at **1 kg/h** of CO and scaled. A 0.15 kg/h "low-CO" generator gives 0.15 times the ppm.

Round 2 physics fixes:
* **Indoor temperature is now an input.** Round 1 assumed 20 °C indoors, which reversed the stack effect on hot days. Training rule: outdoor above 20 °C → indoor = outdoor + 0 to 4 °C; otherwise indoor between max(outdoor + 3, 10) and 22 °C.
* **House DH-B_(1)'s leakage fixed.** Its NIST file had outside walls about 30× leakier than the other houses (probably a typo). Scaled by 0.0329 into the other five houses' range.
* **ppm is a true mole fraction**, using the air density at the real outdoor temperature (round 1 was 13 % high at -10 °C).
* Checks: CO mass balance closes to 2e-8. No room's CO was ever above the outdoor CO.

### 3. The 50,000-case sweep and augmentation (`pipeline/sweep.py`)

We only have **6 NIST house layouts**: DH-A_(1), DH-A_(2), DH-B_(1), DH-B_(2), DH-C_(1) (detached houses) and MH-A_(1) (a manufactured home). The sweep draws 50,000 situations by Latin hypercube sampling (each input range is cut into equal slices and each slice is used once, so the space is covered evenly):

* generator 0.9-20 m from the house (more cases close in), in any direction around it;
* exhaust toward / away / sideways / any compass direction;
* wind 0.5-10 m/s (85 % of cases) plus a calm slice 0.1-0.5 m/s (15 %), from any direction;
* outdoor -10 to 35 °C, indoor by the rule above;
* house leakage 0.6-2.0×; 0-3 open windows or doors.

**Augmentation:** each case runs on a *variant* of a NIST house: stretched 0.8-1.25× in each direction, ceiling 0.9-1.2×, random leakage on each outside wall. 20 % keep the real house. A variant is **not** a new house: it has the same rooms and connections. That is why testing holds out whole houses (stage 6).

Result: 50,000 runs, 0 failed, 348 s on 4 cores → `data/sweep/sweep_v3.parquet`.

### 4. The 30 per-room features (`pipeline/features.py`, `model/FEATURE_SPEC.md`)

The model never sees "which house is this". It sees **one room at a time**, described by 30 numbers the phone can also compute from its own scan:

* **Generator vs room (5):** distance to the house and to this room; is the room downwind of the generator; sideways offset; does the exhaust point at the room.
* **Room (6):** floor area, volume, floor height, outside-wall length, does the room face the generator, does the wind blow into its wall.
* **Open windows (4):** open area in this room and in the house, number open, distance from the generator to the nearest open window.
* **House and weather (7):** wind speed, indoor minus outdoor temperature, leak factor, house volume, number of rooms, house height, outside-wall length.
* **Plume formula (8):** what the central plume formula predicts outside this room and the house (max, mean, windward-weighted, at windows, flow into open windows).

Why per room? With 6 houses, a "per house" model would see 6 kinds of house. Per room it learns from 533,329 rows of "this kind of room, this far from a generator, in this wind". That is the only way it has a chance on a 7th house, like yours.

Table: `data/features/rooms_v3.parquet`, 533,329 rows, no missing values.

### 5. XGBoost: a boosted tree ensemble (`model/ship.py`, `model/genspot_common.py`)

A **decision tree** asks yes/no questions ("is the generator closer than 3.2 m?", "is the wind above 2 m/s?") and ends in a leaf holding a number. One tree is crude. **Boosting** builds trees one after another: each new tree is trained to fix the errors the earlier trees still make. The answer is a starting value plus the sum of the leaves reached in all 377 trees. XGBoost is a widely used library that does this.

Settings: 377 trees, depth 8, learning rate 0.03. Two physics rules are built in as **monotone constraints**: more distance can never raise the prediction, and more plume CO can never lower it.

The model learns **log10(ppm + 0.05)**, not ppm. Room peak CO in the table runs from almost zero to about 2,000 ppm at 1 kg/h (median room 0.7 ppm; a quarter of rooms below 0.01 ppm). On plain ppm, training would only care about the few huge values. On a log scale "2× too high" counts the same at 1 ppm as at 100 ppm.

The settings came from round 1's nested search and were **not re-searched** on v3 (time box).

### 6. Leave-one-house-out testing, and why (`model/calibrate.py`)

If we held out random rows, the test would contain stretched copies of the training houses. The model would recognise the house, and the score would look better than it is. So we hold out **a whole house with all its variants**:

* For each of the 6 houses: hide it, train on the other 5, test on the hidden one.
* **Nested:** the safety multipliers must also be sized without the test house. That needs predictions for the 5 training houses from models that did not see them. So we train a model for every pair of hidden houses (15 "pair models") plus 6 "outer" models. The test house is never used for training, early stopping or sizing a margin.
* The unit of judgement is the **generator spot, judged by its worst room**, because that is the question the app answers.

### 7. The safety margin and the three-level answer

The model is a good **ranker**, but on houses it never saw it predicts dangerous rooms too low (about half their true value). So before it may say **Lower risk**, the app lifts the prediction by a multiplier, m9.

1. Run the model on every room. `worst` = highest room peak in ppm × the generator's kg/h. This is the model's **middle estimate**, with no multiplier.
2. **High risk** (red) if the generator is closer than **3 ft (0.9144 m)** to the house outline (checked before the model), **or** `worst × k ≥ 9 ppm` with k = 3 (`SafetyRules.redTriggerFactor`), i.e. `worst ≥ 3 ppm`. Out-of-range inputs never stop a red answer.
   *Why k = 3 (Dec 17 2026, eric approved red sooner):* `model/validation/red_sooner/k_table.md` (model 3.0, upper truth). At 3 kg/h, spots truly at 70 ppm or more shown yellow fell from 4.2 % to 1.1 % on the hidden-house test and from 4.0 % to 0.8 % on the never-seen townhouses; at 1 kg/h from 2.8 % to 0.7 %. The cost: more spots truly under 9 ppm shown red (3 kg/h: 5 % to 20 %; townhouses 22 % to 38 %). Those spots move from yellow to red, never from green: green needs `worst × m9 < 9` with m9 ≥ 67.774, so green is unchanged and still gets 0 spots at 70 ppm or more. The validation tables earlier in this file used k = 1 (red at 9 ppm) unless they say otherwise.
3. **Lower risk** (green) only if **all** of these hold:
   * the generator is at least **20 ft (6.1 m) from the building outline, garage included** (the app itself needs 6.4 m, stricter than the validated rule: see the green distance margin below);
   * `worst × m9 < 9 ppm`;
   * no input is outside the training range on a side the range policy marks (see `model/validation/round3_v4/APP_DECISION_RULE_swift.md`);
   * wind is at most **10 m/s**;
   * an opening leads outside, and every opening has been confirmed (inside or outside) on the openings screen;
   * the weather is a **fresh live NWS forecast**. Green is never shown on example or hand-set weather. The yard map uses the worst answer over every forecast hour, and the BEST SPOT pin only appears on a green square.
4. Otherwise **Warning** (yellow). The Warning headline names the first reason in plain words.

If the model file cannot load, the app gives **no answer at all** (no colours), never a guess.

**CO rate (generator size).** The rate is type × size, from CPSC's measured CO rates: small (under 4,000 W) **1 kg/h**, medium (4,000-7,500 W) **1.5 kg/h**, large (over 7,500 W) **3 kg/h**, and size **"Not sure" = 3 kg/h, the default** (the cautious choice). Generator type "Not sure" counts as conventional. Only a **UL 2201**-listed generator counts as CO-reducing (×0.15: 0.15 / 0.225 / 0.45 kg/h); PGMA G300 only covers the automatic shutoff, so it does not count. No size goes below NIST's validated 1 kg/h. **Fuel and inverter don't change the rate:** CPSC sets one CO limit for every fuel and gives CO rates by engine size only, and no CPSC, NIST or EPA measurement shows propane, natural gas or an inverter reliably lowers CO per hour (`ios/catalog_research/fuel_inverter.md`); a dual-fuel model is sized from its gasoline (highest) running watts. The "Your generator" sheet shows the fuel and Inverter / Regular with one line saying so. CONTAM is linear in the rate, so the model's ppm per kg/h is simply multiplied.

| Multiplier m9 (stored in the model file as `decision_json`) | exactly 1 kg/h (small conventional) | exactly 0.15 kg/h (small UL 2201) | any other rate, incl. the default 3 kg/h |
|---|---|---|---|
| m9 (the 9 ppm "Lower risk" line) | ×67.774 | ×132.271 | ×132.271 (the largest) |

Held-out results at every size are in `model/validation/round3_v4/size_rates.md`. At the default 3 kg/h, of spots truly at 70 ppm or more: **95.8 % red, 4.2 % yellow, 0 green** (1 kg/h: 97.2 / 2.8 / 0).

**Extra caution in the app (Dec 17 2026).** A **Warning** shows no ppm number, only the reason, so a yellow spot never reads like a safe number. Lower risk is withheld (shown as Warning, with the reason) when, checked in this order (`Services/GreenGates.swift`): the scan looks broken; the answer to "is your whole home in the plan?" is No or not sure (rooms and floors are added one by one with **Add a room**, which Heme merges with Apple's `StructureBuilder`); the house has a basement (the question, then a room marked Basement); the attached-garage question is unanswered, or a "Yes" garage is not in the plan; the windows and doors are not confirmed as marked (they start closed, and the answer depends on which are open); the house has more than 13 rooms (the test gave no green on such houses). After those come the weather checks: the spot would not stay green if the wind turned within the forecast's direction band (and north's uncertainty), or a forecast hour has wind but no direction. Last comes the **wind-shadow check** (18 Dec 2026, `Services/WindShadowGate.swift`): no Lower risk when the generator is downwind of every room, the wind is at least 0.5 m/s and a window or door is open, at the forecast wind, at each indoor-temperature end and at each turned wind (`model/validation/wind_shadow/RESULTS.md`; see "The two Lower-risk misses, explained" below). Older gates in the model code and the app still apply (openings, range policy, the demo house, the live forecast). These can only turn green into yellow; they never touch red, m9 or the 9 ppm line. Phone alerts: if an hourly check finds a red hour, Heme sends one alert, but the hourly checks only run **while the app is open on screen**, so nothing is checked or sent while it is closed or in the background.

**What the Warning and no-spot lines say (18 Dec 2026).** Wording only; no level, gate or number changes.
* A spot that only the wind-shadow check kept from Lower risk, 20 ft or more out, ends: "Farther out on this side won't change that while one is marked open." (`Services/WindShadowGate.swift`), because moving out on the same side keeps the generator downwind of the house.
* A home that can never get Lower risk (a basement, or more than 13 rooms) gets an ending that says what Heme can still do ("It can still show High risk: stay out of the red areas ...") and now also "Yellow areas can still reach dangerous CO." (`SafetyRules.noGreenHomeYellowStep`, `Services/COPredictor.swift`), so "stay out of the red areas" can't read as "yellow is okay".
* When no spot in the yard is Lower risk, the line under the map names the reason (`Services/NextStep.swift`): every spot in the yard is High risk in this weather; or Lower-risk spots start about N ft from the house, past the yard drawn; or a window or door is marked open, and Heme shows no Lower risk downwind of the house while one is; or the yard drawn doesn't reach 21 ft from the house. Each keeps "If no spot shows Lower risk, don't run it here." and a CO alarm line. When the map is the worst of 8 wind directions, the line says why instead: north isn't set (with "tap Set north above"), or a forecast hour has wind but no direction; and with Heme's example weather and every spot High risk, it says that is not tonight's weather and points to the live forecast. These end with a CO alarm line too.
* The caution page says: "Lower risk is rare: in simulated tests at the default size, 70 of 22,455 spots at 20 ft or more got it, all on one house plan." (`Services/HemeFacts.swift`; the 70 is the every-check count at 3 kg/h in `model/validation/wind_shadow/results.json`, all on AH-A_(2); the 22,455 are the spots of the 60,000 at 6.1 m (20 ft) or more, the only ones green is allowed for, counted from `model/validation/frozen_house/data/rooms_frozen_ah.parquet`; both checked by `model/validation/app_claims/check_claims.py`, claim C45).

* Green distance margin: green needs the spot at least **6.4 m** (about 21 ft) from the house: 20 ft = 6.1 m, plus 0.3 m because distance is measured to the scanned wall lines, which sit near the inner face, so wall thickness, eaves and porches aren't counted. The drawn amber line and the "under 20 ft" advice stay at 20 ft. History shows any older green record closer than 6.4 m as Warning.
* Spots placed in AR: the AR alignment can drift by about 1 m (3 ft), so Lower risk for a spot placed in AR needs at least 7.4 m (about 24 ft) from the house outline, the 6.4 m green floor plus 1 m. Moving the generator on the plan afterwards brings it back to 6.4 m. The 3 ft High-risk rule and the "under 20 ft" advice use the measured distance as before, and History keeps the 7.4 m floor for AR spots.
* Indoor temperature: if you don't enter one, Heme uses the middle of the range the model was trained on. A spot or yard square that would be Lower risk must also be Lower risk with the indoor temperature at both the low and the high end of that range, in every forecast hour; otherwise it is Warning, and if either end's worst-room estimate reaches 3 ppm (the red line, `SafetyRules.redLinePPM`, k = 3) it is High risk. If you enter an indoor temperature on the Place screen, Heme uses only that one.
* Wind ranges: when the National Weather Service gives a range such as "5 to 10 mph", the hour is also checked at the upper end and gets the worse of the two answers, so the spot must be green at **both ends** of the range.
* The hourly watch **stops when the plan changes** (a rescan, room or opening edits, home-question answers, north, or switching between the demo and your scan): the watched spot, its scheduled alerts and its upcoming forecast hours are dropped until Predict CO is tapped again, so alerts and History never use an old house.

* **9 ppm** is Heme's cautious warning line, set from EPA's 8-hour outdoor air standard. We compare it with each room's 8-hour **peak**, which is stricter than an 8-hour average. In the test tables, **70 ppm** marks clearly dangerous spots: UL 2034 home CO alarms must sound if CO stays at 70 ppm for 1 to 4 hours.
* **How m9 was sized:** on houses the model had not seen, how much did predictions need lifting so that 999 of every 1,000 spots that reach 9 ppm (at 20 ft or more) were kept out of green (`alpha = 0.001`, a split-conformal quantile)? Sized against the cautious **upper** (TN 1666-weighted) label. For a 1 kg/h generator, green needs a worst-room middle estimate below about 0.13 ppm (9 ÷ 67.774); at the default 3 kg/h, below about 0.023 ppm per kg/h (9 ÷ 3 ÷ 132.271).
* Every rate other than exactly 1 or 0.15 kg/h uses the largest m9 (×132.271), which is larger than the m9 the same recipe would give at 1.5, 3, 0.225 or 0.45 kg/h (`size_rates.md`). The per-room numbers on screen are the model's plain estimate, never multiplied.
* Red turns on at a predicted 3 ppm (k = 3), well under the 9 ppm line, because the model often predicts too low on a new house. Some truly dangerous spots still end up yellow, not red (hidden-house test, k = 3: 0.7 % of the ≥ 70 ppm spots at 1 kg/h, 1.1 % at the default 3 kg/h; at the old k = 1 line it was 2.8 % and 4.2 %). That is why yellow always says CO could still reach dangerous levels.

*Before 17 Dec 2026:* red was "Higher" when `worst × m70 ≥ 70 ppm` (m70 ×96.67 at 1 kg/h, ×55.06 at 0.15 kg/h; round 2 had ×102.6 / ×46.9, and m9 ×113.7 / ×27.8). m70 is still stored in the model file but decides nothing now.

### 8. Core ML export and parity (`model/export_coreml.py`)

We copy all 377 trees, node by node, into Apple's Core ML format with our own code. The stock converter starts every prediction at 0.5 instead of XGBoost's real starting value (`base_score`), so every answer would be off. We also store each split threshold as the exact 32-bit float XGBoost uses, so the phone makes the same left/right choice at every node.

Parity: the saved `.mlmodel` was walked tree by tree in Python on 10,000 rows (half real rows, half edge cases on thresholds and missing values): **0 rows reached a different leaf; largest difference 5.4e-6** in log10 units for model 3.0 (4.7e-6 for round 2's v2.0). This was a Python walk of the file, not Apple's own engine. The same test still has to be run on a Mac (`model/coreml_parity_check.py`). The model file carries its feature order, decision rule and training ranges inside it.

## Results (shipping rule, nested leave-one-house-out, 50,000 spots, 6 houses)

From `model/validation/round3_v4/three_level_rule.md`. Truth = CONTAM with the **cautious upper** plume label. Rooms as CONTAM has them, with the range policy. One row per generator spot, judged by its worst room. Each cell is red / yellow / green.

| CONTAM: worst room | 1 kg/h (ordinary generator) | 0.15 kg/h (UL 2201 CO-reducing) |
|---|---|---|
| below 9 ppm | 3.2 % / 79.5 % / 17.3 % | 2.4 % / 82.2 % / 15.4 % |
| 9 to 70 ppm | 52.6 % / 47.4 % / 0.01 % (1 spot) | 61.3 % / 38.7 % / 0 |
| 70 ppm or more | 97.2 % / 2.8 % / **0** | 91.7 % / 8.3 % / **0** |

Share of all spots at 1 kg/h: red 34 %, yellow 57 %, green 10 %. **No green spot within 20 ft.** Counting every merged version of the room list (190,204 spots, central truth): spots ≥ 70 ppm were 98 % red, 2 % yellow, 0 green.

This table used a 0.9 m red distance; the app uses 0.9144 m (3 ft). Re-run at 0.9144 m with `scripts/three_level_eval.py`, green is identical and red/yellow move by less than half a point (1 kg/h, ≥ 70 ppm: 97.2 % / 2.8 % / 0).

**Compared with simple placement rules** (`baseline_compare/README.md`, 1 kg/h, upper truth):

| Rule | ≥ 70 ppm spots called OK (of 9,305) | ≥ 9 ppm called OK (of 22,505) | low (< 9) spots called OK (of 27,495) |
|---|---|---|---|
| Heme green "Lower risk" | **0** | 1 | 4,761 (17.3 %) |
| 20 ft (6.1 m) | 362 | 2,973 | 16,183 (58.9 %) |
| Distance cut tuned on 5 houses for 0 misses at 9 ppm | 0 | 1 | 924 (3.4 %) |

What this means:
* **The app never called a 70+ ppm spot green.** 0 of 9,305; the 20 ft rule called 362 of them OK. Re-checked on 17 Dec by recomputing with the existing code and by a blind rebuild written from scratch (also at the exact 3 ft line): 0 every time (`revalidation_dec17/README.md`).
* **Green is rare but trustworthy.** At 1 kg/h it found 4,761 truly low spots, 1 spot of 9-70 ppm, none of 70+. Fair wording: green finds 2-5× more truly low spots than a distance rule held to the same miss level (the ~5× figure is fragile: it depends on one spot and on the 20 m edge of the sweep).
* **Over every merged version, 7 green spots reached 9 ppm or more** (a blind rebuild found 8). They were 7-8 m from the house, truly 17-24 ppm, predicted 0.08-0.15 ppm (100-300× too low), all from 3 situations. None reached 70 ppm.
* **The cost is caution.** Most truly low spots (79.5 % at 1 kg/h) get a yellow Warning, not green.
* **Yellow is not "okay".** 2.8 % of the 70+ ppm spots are yellow, not red, because red uses the plain estimate. Yellow says so in its headline.
* **No leakage.** A leakage audit found the held-out house (all its variants and merges) is never used for fitting, feature ranges or sizing m9.
* **Sibling houses held out together.** DH-A_(1)/(2) and DH-B_(1)/(2) are sibling plans, so a leave-one-house-out test still trains on the sibling. Holding each pair out together (model, m9 and ranges from the other 4 houses; `model/validation/round3_v4/family_out.md`): over all 6 houses, spots ≥ 70 ppm were **96.7 % red, 3.3 % yellow, 0 green at 1 kg/h** (95.4 / 4.6 / 0 at 3 kg/h), against 97.2 / 2.8 / 0 (95.8 / 4.2 / 0) leave-one-house-out. Room errors grow about 5-11 %; the shift from red to yellow is mostly in DH-B. At 1 kg/h, 2 green spots were truly 13-21 ppm (1 spot leave-one-house-out). Still 0 green at 70 ppm or more.

*Before 17 Dec 2026* the old rule said "Higher" for 67 % of all spots at 1 kg/h, including 40.9 % of the spots that stay below 9 ppm. Round-2 tables (model v3) are in `model/validation/round2_v3/`.

**Does the AI beat plain physics?** (Round 3 re-run on the shipping model 3.0 and rule, 17 Dec 2026: `model/validation/round3_v4/ai_vs_plume/results.md`. Every method refitted per fold, m9 sized the same way for each.) **For the number, the ranking and High risk (red): yes, clearly.** At 1 kg/h the AI flags 97.2 % of the ≥ 70 ppm spots red with 3.5 % false reds; the best fitted formula flags 87.7 % with 4.2 %. **For Lower risk (green): no.** With the same safety margin, the plume formulas find slightly more truly low spots (20-22 % vs 17 % at 1 kg/h), with 0 green on ≥ 70 ppm for every method.

| Method (rooms of unseen houses, central truth) | typical error | Spearman, rooms | Spearman, spots |
|---|---|---|---|
| **XGBoost (shipped)** | **×1.89** | **0.859** | **0.901** |
| Fitted formula: 8 plume features + distance + wind | ×2.91 | 0.733 | 0.822 |
| Line on one plume feature (house windward) | ×3.37 | 0.681 | 0.798 |

Fair wording: the AI's room numbers are much closer (about ×1.9 vs ×2.9 for the best formula) and it ranks spots better, so it catches more dangerous spots for the same false alarms; for saying a spot is lower risk, a simple formula with the same margin does as well or a little better. (The round-2 figures ×1.98 vs ×3.75 were for the old model and data.)

That ranking drives the lower-CO zone map. (An earlier version of this page said a spot could give "about 5 times less CO" than another; no test backs that number, so it was removed. The ~5× in `baseline_compare/README.md` measures something else: how many truly low spots Heme's green finds compared with a distance rule held to the same miss level, 4,761 vs 924 at 1 kg/h.)

## Shared walls (townhouses and duplexes), 18 Dec 2026

In Rooms & openings a family can mark an outside wall "Shared with a neighbor" (`HouseModel.Wall.isShared`, `Services/SharedWalls.swift`). What it does:

* **It does not change the model.** None of model 3.0's 30 inputs changes: the app still counts a shared wall as an outside wall, which is how model 3.0 was tested on townhouses (`GenSpotTests/SharedWallTests.swift` checks the inputs are the same with and without the mark).
* **No generator spot past a shared wall.** That side is the neighbor's unit, where the model was never trained. The app refuses such a spot ("That side is your neighbor's."), and a spot saved before the wall was marked is capped at Warning (`GreenGates`, section 7). The yard map leaves those squares out.
* **No outside window or door on a shared wall.** A wall with one can't be marked shared, and switching an opening to "leads outside" unmarks its wall.
* A house with no shared wall (every detached house) behaves exactly as before.

**A shared-wall-aware model was tried twice and did not ship. Model 3.0 still ships.** Round 5 (`model/validation/round5/RESULTS.md`) trained a model that treats shared walls as walls, not outside walls (FEATURE_SPEC "Changes in v5", marked NOT SHIPPED). It fixed the round-4 problem, but in the never-seen-family check at 1 kg/h it called 5-6 spots Lower risk whose true worst room was 9-70 ppm, where 3.0 called 2 (the limit was 4), so it failed the rule written down before training. Round 6 (`round6/RESULTS.md`) changed only how the margin is sized and was the one allowed retry: it still called 5 against 3.0's 2 (limit 4), and four of the five were in one house family (AH-C_(2)) that is unlike the others. Neither round changed the app's model, m9 or the 9 ppm line. All of this is simulation only.

## What simulation testing can and cannot show

Every test in this file compares Heme with a simulator (NIST CONTAM plus our plume formula), never with CO measured in a house.

**What it can show:**
* That the AI copies the simulator on floor plans it never saw: whole houses held out in development, and the frozen test on NIST townhouse plans never used for anything (stage 6, limitation 7).
* How often the rule (and the 20 ft rule it is compared with) misses against the simulator: dangerous spots called Lower risk, dangerous spots shown Warning instead of High risk, and how many truly low spots get green.
* Whether a check written down in advance passes on new simulated houses (the frozen test, the wind-shadow check, the paired-spot test).

**What it cannot show:**
* That the simulator matches a real house. CONTAM and the plume formula are models; the plume is fitted to two NIST simulation studies that disagree with each other (limitation 2), and neither was checked against outdoor measurements.
* How far off a real placement is: a family pacing off a spot, scan errors, an AR spot that drifts, a wall the scan missed.
* What real people do: windows opened later, a door left open, a generator moved, gusts, the neighbors' houses.

Only a test with a running generator and CO sensors at a real house can answer those. Until then Heme says "simulation" next to every result, and a CO alarm stays required.

## The two Lower-risk misses, explained

On the frozen test (6 never-seen NIST townhouse plans, 1 kg/h, the plain rule), Heme said Lower risk for 2 of the 20,736 spots whose simulated worst room reached 9 ppm or more (`model/validation/frozen_house/RESULTS.md`, section 2):

| House | Distance | Wind | Weather, openings | Simulation | Heme's estimate |
|---|---|---|---|---|---|
| AH-A_(1) | 7.8 m (25.6 ft) | 3.4 m/s, generator downwind of the house | 30 °C out, 34 °C in, 3 open (one a door) | 10.1 ppm | 0.11 ppm |
| AH-C_(2) | 8.6 m (28.2 ft) | 2.6 m/s, generator downwind of the house | 32 °C out, 33 °C in, 4 windows open | 22.2 ppm | 0.10 ppm |

**What happened.** Both generators sat in the house's wind shadow on a hot day with openings open. The plume formula's leeward-cavity term carries CO back to the open windows, and the model under-predicted by about 100-200 times. Neither reached 70 ppm. The same pattern caused the development misses (7-8 m, 17-24 ppm, predicted 0.08-0.15 ppm).

**What the app's older checks did** (`frozen_house/RESULTS_rates.md`, section 3, post-hoc). The wind-direction band (north error 30 degrees) removes the 10.1 ppm spot but **not** the 22.2 ppm one: the model still says under 0.13 ppm with the wind turned by up to 41 degrees. Only the basement gate removed it, and only because that NIST plan (AH-C_(2)) has a basement. At 0.45 kg/h (UL 2201, Large or Not sure) the same spot is 9.97 ppm and the rule again said Lower risk; again only the basement gate removed it. At the default 3 kg/h and at 1.5 kg/h there were no such spots at all.

**What the wind-shadow check does** (`model/validation/wind_shadow/RESULTS.md`, `PREREGISTRATION.md`, `results.json`; ships as `Services/WindShadowGate.swift`). Lower risk becomes Warning when the generator is downwind of every room, the wind is at least 0.5 m/s and a window or door is open. Read with care:
* **It is post-hoc.** It was designed **after** these misses were known, from their pattern, then written down (pre-registered) before it was run on the townhouses. Simulation only.
* **It removes every known miss.** All 5 distinct simulated spots where the rule said Lower risk at 9 ppm or more (3 in development, these 2 on the townhouses) are removed. With the check, Lower risk at 9 ppm or more is 0 at every generator size tested (3, 1.5, 1, 0.45, 0.225 and 0.15 kg/h), for the room list as CONTAM has it and every merged version. It passed all three pre-registered criteria.
* **One new miss, caught.** When this was first written no independent miss existed. Since then one has (next section): a spot from the paired-spot runs, made after the check was fixed. One case shows the check is not only fitted to the misses it was built on; it does not show the blind spot is closed. A wind-shadow miss with every window closed, or in wind under 0.5 m/s, would not be caught (none has been seen in the simulations). The model is still wrong in the wind shadow; the check only stops Heme from calling those spots Lower risk.
* **The cost: Lower risk gets rarer.** At the default 3 kg/h, the rule plus the check keeps 45.9 % of the truly-low Lower-risk spots (1,864 of 4,057). With every app check on (house gates and the wind band at 30 degrees), Lower risk falls from 248 to 70 of the 60,000 never-seen spots (0.41 % to 0.12 %), about 3.5 times rarer, all 70 on one house (AH-A_(2)). Every spot it turned to Warning at 3 kg/h was truly under 9 ppm: at the default size there was no miss to remove, so there the check only adds caution. In that same test, every check on, Heme said 39,181 High risk, 20,749 Warning and 70 Lower risk of the 60,000 spots (from 2 ft to 66 ft out; `model/validation/wind_shadow_paired/RESULTS.md`, section 3); the checks only move truly-low spots from Lower risk to Warning.

### A third miss, never seen when the check was fixed

`model/validation/wind_shadow_paired/RESULTS.md` (post-hoc, not pre-registered: the F2 judge looked at the result first). The paired-spot runs (`model/validation/paired_spots/`, 6,000 spots on the 6 never-seen townhouse plans) were made after the wind-shadow check was written down, and were never used to design it. With the plain rule at 1 kg/h, 1 of 1,794 Lower-risk spots was at 9 ppm or more:

| House | Distance | Wind | Openings | Simulation | Heme's estimate |
|---|---|---|---|---|---|
| AH-B (2) | 7.56 m (24.8 ft) | 9.33 m/s, generator downwind of every room | 3 open | 9.43 ppm | 0.124 ppm |

The wind-shadow check, applied exactly as pre-registered, turns it into Warning in every version of the room list (as CONTAM has it and 2 merged versions). The basement gate also blocks it (that plan has a room floor at -2.9 m). The wind band alone does not. At 3 kg/h this spot is Warning by the plain rule (28.28 ppm), and no Lower-risk spot reached 9 ppm.

### What each answer meant on the never-seen townhouses

`model/validation/wind_shadow_paired/RESULTS.md`, section 3: the 60,000 never-seen spots of `../frozen_house/`, rooms as CONTAM has them, at the default **3 kg/h**, with every check on (red at 3 ppm, the wind-shadow check, the wind band at 30 degrees, and the house gates). Each cell: spots, and the share of that answer's spots. Simulation only.

| Heme said | spots | simulation under 9 ppm | 9 to 70 ppm | 70 ppm or more |
|---|---|---|---|---|
| High risk | 39,181 | 11,750 (30.0 %) | 12,743 (32.5 %) | 14,688 (37.5 %) |
| Warning | 20,749 | 19,305 (93.0 %) | 1,320 (6.4 %) | 124 (0.6 %) |
| Lower risk | 70 | 70 (100.0 %) | 0 | 0 |

So High risk was at 9 ppm or more in 70.0 % of its spots (the other 30.0 % are the price of caution); 124 Warning spots (0.6 %) reached 70 ppm, which is why Warning never means "okay"; Lower risk was rare and every one was under 9 ppm.

## Limits and uncertainty

Heme gives an estimate from a simulation, not a CO reading. It was tested only on simulated NIST house plans: 12 plans, about 7 designs (6 development plans, about 4 designs, and the 6 frozen townhouse plans, 3 designs), and never with a running generator (`model/validation/frozen_house/RESULTS.md`, "Limits, stated plainly"; limitation 6 below).

The estimate can be several times off. On the townhouse plans it never saw (1 kg/h), the worst room's estimate was typically off by ×2.31, and 9 in 10 spots were within ×17.1 (`frozen_house/RESULTS.md`, section 4). The error there is mostly too high, because the app reads shared walls as outside walls. In 3.6 % of rooms the true CO was more than 10 times the estimate. That is why red starts at 3 ppm, a third of the 9 ppm line. Beyond 20 ft, where Lower risk is possible, the typical error was ×1.90 and 9 in 10 were within ×6.4.

No never-seen detached house was tested: NIST's 83 older detached-house models (2006) and its net-zero test-house model (2019) could not be used, because they are in old CONTAM formats and the 2006 models are not drawn to scale (`model/validation/detached_unseen/README.md`, `FEASIBILITY.md`).

Real wind gusts, open doors, garages and neighbors' homes change what happens, and the tests do not cover them well. Only a CO alarm measures real CO. The Safety screen shows the same points under "What Heme can't know".

## Honest limitations

1. **The truth is a simulation, not a measurement.** CONTAM plus our plume formula. No CO was measured in a real house for this project, and no generator was run.
2. **The plume is fitted to simulations that disagree.** TN 1637 (CFD0, RANS, no hot exhaust) and TN 1666 (FDS, hot exhaust) differ a lot far from the generator. Our central plume is about ×6-7 off TN 1666 on a typical case and 10-22× too low at 9-11 m. That is why margins are sized on the cautious, TN 1666-weighted **upper** label. Neither NIST study was checked against outdoor measurements.
3. **Only 6 base house layouts.** Stretched copies add size variety, not new floor plans. In round 2 the margin a single house needed for zero misses ranged from ×28 to ×2,154 (round 3, old m70 rule: DH-B_(2) alone would need ×4,800). A 7th house can need more.
4. **Exhaust direction barely affects our plume.** The central jet is only 0.3 m. Median worst room: 4.9 / 4.8 / 4.9 / 5.1 ppm for away / random / side / toward. TN 1666 found that pointing the exhaust away cut indoor CO by 83-97 %. So the app's numbers do not capture that benefit. Still advise pointing it away.
5. **Garage blind spot.** All the worst under-predictions are generators within 3.5 m of DH-B houses next to the attached garage. CO gets in through the garage, and no feature describes the garage's outdoor CO. Garage features are still to do (they were not added in round 3).
6. **Development score, not a final exam.** The miss rate (`alpha`), the range policy, the 9 ppm line (then also the red line; red now starts at 3 ppm, k = 3), the model choice and the features were picked while looking at these same leave-one-house-out results on the same 6 houses (about 4 independent house families). The range policy blocks all green on 2 held-out houses, so every green in the test comes from 4 houses. Since then a **frozen test** has been run (see the next item), but these leave-one-house-out tables stay a development score.
7. **Frozen test on never-seen houses (17 Dec 2026).** Pre-registered before any prediction was made (`model/validation/frozen_house/PREREGISTRATION.md`, `RESULTS.md`): the shipped model and rule, unchanged, on NIST's 6 attached-house designs (AH-*, townhouses), never used for anything before, 60,000 simulated spots. At 1 kg/h, **0 of 8,573 spots at 70 ppm or more were green** (at the old 9 ppm red line, k = 1: 96.9 % red, 3.1 % yellow; at the shipping 3 ppm line, k = 3: 99.4 % red, 0.6 % yellow); 2 of 20,736 spots at 9 ppm or more were green (10 and 22 ppm, 8-9 m away downwind of the house, the same blind spot as in development); 18.4 % of the truly low spots were green; the 20 ft rule passed 268 spots at 70 ppm or more. At the app's real rates (post-hoc, `model/validation/frozen_house/RESULTS_rates.md`): at the **default 3 kg/h** (m9 ×132.271), 70+ ppm spots were, at k = 3, 99.2 % red, 0.8 % yellow, **0 green, and 0 green at 9 ppm or more** (at the old k = 1 line: 96.0 % / 4.0 %); at 1.5 kg/h, k = 3: 99.3 % red, 0.7 % yellow (k = 1: 96.5 / 3.5), also 0 green at 9 ppm or more. The app's extra green checks make green much rarer: at 3 kg/h, 13.0 % of the truly low spots are green by the rule alone, 4.0 % once the spot must stay green with the wind turned by ±41 degrees (north set by hand), 0.8 % once the basement gate is added. The wind band does **not** remove the 22 ppm blind spot (nor the same spot at 9.97 ppm at 0.45 kg/h, UL 2201 Large); only the basement gate does, on that house. (Since 18 Dec the wind-shadow check also removes both; see "The two Lower-risk misses, explained".) Caveats: still simulations, not measurements; attached townhouses only (NIST's release has no never-seen detached house); the 3-storey AH-C_(1) never gets green (taller than any training house, so the range policy blocks it); the app sees the party walls as outside walls, so about 3 in 10 truly low spots are red at 1 kg/h and about 4 in 10 at 3 kg/h at the shipping 3 ppm line (about 1 in 5 at the old 9 ppm line) (over-caution, not a miss).
8. **Steady weather, two generator sizes.** Each simulation holds one wind for 8 hours, HVAC off. Margins sized at 1 and 0.15 kg/h only.
9. **The app must run the tested rule.** The senior review found the round-1 app used a placeholder formula, a different rule, and a floor plan not tied to north (wrong wind angle). Today the app has no placeholder: if the model cannot load, it gives no answer. The test does not model the "opening leads outside", "openings confirmed" or live-forecast checks; they only make green rarer. Before quoting any number above for the app, check that the app runs model 3.0 and this rule, uses the compass heading, includes the garage, and has passed the Mac parity test.
10. **The numbers check the rule against CONTAM simulations, not real houses.**
11. **The scan covers one floor at a time.** Upstairs bedrooms or a basement can be missing from the plan. So Lower risk is withheld until the family answers **"Whole home in the plan?"** (only Yes allows it), **"Basement?"** and **"Attached garage?"** (a Yes needs the garage drawn in the plan), and confirms which windows and doors are open. Until then the answer is Warning with the reason. (These questions are being added on 17 Dec 2026; check the build before quoting them.) Homes with a basement or more than 13 rooms never get Lower risk, because no test house like them got any.
12. **Alerts only partly work with the app closed.** The hourly checks run only while Heme is open. But red forecast hours found at the last check are scheduled as phone notifications, which can fire with the app closed (being added on 17 Dec 2026). A new forecast is not fetched in the background, so a later change in the weather is not seen until Heme is opened again. A CO alarm is still the only thing that watches the air.
13. **Your data stays on the phone, and you can wipe it.** The floor plan, answers and history are kept on the phone (the forecast request sends the National Weather Service only a location rounded to 2 decimals); **"Delete all my data"** (Safety screen) removes everything Heme keeps.

## What it is not

* Not a CO detector. Only a CO alarm measures the air in your home.
* Never "safe": the app does not use the word at all. Green always says "Lower predicted risk for the next 8 forecast hours, if windows and doors stay as marked. Opening any window or door can change this: check again. Dangerous CO is still possible: use working CO alarms." (the number of hours matches the forecast actually covered). Green shows its ppm as "under 1 ppm", never "0 ppm", because it is an estimate, not a reading. Green needs the live forecast and is never shown on the demo house. The app reminds people to keep working CO alarms, never to run a generator in a garage or on a porch, and to get outside and call 911 if the alarm sounds.
* Not tested with a running generator. Real outdoor tests with a fire department or university are the next step, checking the *ranking* of spots rather than exact ppm.

## Where things live

* `co-app/pipeline/`: physics (plume, CONTAM runs, sweep, features). See its README and `review/ROUND2_CHANGES.md`.
* `co-app/model/`: testing (`calibrate.py`, `r3_*.py`), final model (`ship.py`), Core ML export, `RESULTS.md`, `FEATURE_SPEC.md`. The shipping rule's test: `model/validation/round3_v4/three_level_rule.md`; at every generator size: `size_rates.md`; with sibling houses held out together: `family_out.md` (same folder).
* `co-app/ios/GenSpot/`: the iPhone app (SwiftUI, RoomPlan, ARKit, SceneKit, Core ML).
* `co-app/docs/TRAINING_WALKTHROUGH.md`: the code step by step, with a self-quiz.
* `co-app/docs/JUDGE_QA.md`: hard judge questions with honest answers.
* `co-app/README.md`: the front door: what Heme is, a map of the repo and the evidence in reading order.
* `co-app/docs/AI_TOOLS_LOG.md`: every AI tool used and what checked it.
* `co-app/model/validation/wind_shadow_paired/`: the third miss and what each answer meant; `co-app/model/validation/detached_unseen/`: why no never-seen detached house was tested.
* `co-app/model/validation/app_claims/`: `check_claims.py` checks every number the app shows against the validation files; the result is `CLAIMS.md`.
