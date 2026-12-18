# How GenSpot works (round 2, model v3)

GenSpot answers one question for one family: if I run my generator *here* tonight, which rooms of my house get the most carbon monoxide (CO)? For each generator spot it gives one of three answers: **Lower predicted CO**, **Can't tell**, or **Higher predicted CO**. It never calls a spot "safe". A battery CO alarm is always required.

Updated 15 Dec 2026 for round 2 (training table `rooms_v3`, Core ML model v2.0). Numbers come from `model/RESULTS.md` and `model/validation/round2_v3/`. Round 1 is archived in `model/validation/round1/`.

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
 50,000 runs ► 533,329 room rows ► XGBoost (377 trees) ► Core ML model ► CO per room in ms
        │                                                       │
 leave-one-house-out test ► safety multipliers m70, m9 ► decision rule: Lower / Can't tell / Higher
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
| **Decision rule** (`app_decision()` in `model/calibrate.py`; Swift copy in `model/validation/round2_v3/APP_DECISION_RULE_swift.md`) | Model output, distance, two multipliers | Lower / Can't tell / Higher | No. A fixed rule whose two numbers were sized by testing. |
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

* **NIST TN 1637** (Wang & Emmerich 2009). A one-story house. The outdoor air was simulated with **CFD0, an isothermal RANS CFD code** (no hot exhaust), coupled to CONTAM. **It is not FDS.** Our **central** constants are fitted to it. Typical error about ×1.2-1.3. This is **in-sample**: we fitted to these exact cases, so it shows the formula *can* match, not that it is right.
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

### 7. Safety margins and the decision rule

The model is a good **ranker**, but on houses it never saw it predicts dangerous rooms too low (about half their true value). So the warning lifts the prediction by a multiplier before comparing it with a line:

1. Run the model on every room. `worst` = highest room peak in ppm × the generator's kg/h.
2. **Higher** if `worst × m70 ≥ 70 ppm`.
3. Otherwise **Lower** if the generator is at least **6.1 m (20 ft) from the building outline, garage included**, **and** `worst × m9 < 9 ppm`.
4. Otherwise **Can't tell**. Also Can't tell when wind is above 10 m/s or any of the 30 features is outside its training range.

App changes (Dec 15, eric), both caution only and both now part of the round 3 rule (model 3.0): (a) closer than 0.9 m (3 ft) to the house is **Higher risk** by rule, checked before the model; (b) `worst × m70 ≥ 70` gives **Higher** even when a feature is outside its training range. Round 3 adds a per-feature range policy: an out-of-range value blocks only **Lower**, and only on the side `range_policy_json` marks (see `model/validation/round3_v4/APP_DECISION_RULE_swift.md`). The Can't tell headline names the first blocking feature in plain words.

| Multiplier (stored in the model file as `decision_json`) | 1 kg/h | 0.15 kg/h |
|---|---|---|
| m70 (the 70 ppm "Higher" line) | ×102.6 | ×46.9 |
| m9 (the 9 ppm "Lower" line) | ×113.7 | ×27.8 |

* **70 ppm**: UL 2034 home CO alarms must sound within 1-4 hours at 70 ppm. **9 ppm**: EPA's 8-hour outdoor standard. We use the 8-hour **peak**, which is stricter than an average.
* **How the multipliers were sized:** on houses the model had not seen, how much did predictions need lifting so that 999 of every 1,000 dangerous spots were caught (`alpha = 0.001`, a split-conformal quantile)? Sized against the **upper** (TN 1666-weighted) label.
* "Catch every single spot" (zero misses) would need ×290 to ×2,800 on v3 and flag 84 % of the spots that stay below 70 ppm. That is useless, so we allow 1 in 1,000.
* Other generator sizes use the larger number of each pair. The per-room numbers on screen are the model's plain estimate, never multiplied.

### 8. Core ML export and parity (`model/export_coreml.py`)

We copy all 377 trees, node by node, into Apple's Core ML format with our own code. The stock converter starts every prediction at 0.5 instead of XGBoost's real starting value (`base_score`), so every answer would be off. We also store each split threshold as the exact 32-bit float XGBoost uses, so the phone makes the same left/right choice at every node.

Parity: the saved `.mlmodel` was walked tree by tree in Python on 10,000 rows (half real rows, half edge cases on thresholds and missing values): **0 rows reached a different leaf; largest difference 4.7e-6** in log10 units. This was a Python walk of the file, not Apple's own engine. The same test still has to be run on a Mac (`model/coreml_parity_check.py`). The model file carries its feature order, decision rule and training ranges inside it.

## Results (round 2, nested leave-one-house-out, 50,000 spots, 6 houses)

Truth = CONTAM with the best-estimate plume. One row per generator spot, judged by its worst room.

**1 kg/h generator (an ordinary portable generator)**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| below 9 ppm (28,647 spots) | 6,251 | 9,885 | 12,511 | 16,831 | 11,816 |
| 9 to 70 ppm (13,152) | **1** | 356 | 12,795 | **2,023** | 11,129 |
| 70 ppm or more (8,201) | **0** | 7 | 8,194 | **291** | 7,910 |
| share of all spots | 13 % | 20 % | 67 % | 38 % | 62 % |

**0.15 kg/h generator (a "low-CO" generator)**

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| below 9 ppm (40,759) | 14,271 | 19,223 | 7,265 | 18,786 | 21,973 |
| 9 to 70 ppm (8,873) | **0** | 370 | 8,503 | **359** | 8,514 |
| 70 ppm or more (368) | **0** | 4 | 364 | 0 | 368 |
| share of all spots | 29 % | 39 % | 32 % | 38 % | 62 % |

What this means:
* **The app never called a 70+ ppm spot "Lower".** At 1 kg/h it said Higher for 8,194 of 8,201 and Can't tell for 7. The 20 ft rule called 291 of them OK.
* **When the app said Lower, 1 of 6,252 spots reached 9 ppm** (1 kg/h). Of the 19,145 spots the 20 ft rule calls OK, 2,314 (12 %) reach 9 ppm or more.
* **The cost is caution.** At 1 kg/h the app says Higher for **61 %** of the spots that stay below 70 ppm; the 20 ft rule does that for **55 %**. For a normal generator the app is a bit *more* alarmist than the 20 ft rule. For the low-CO generator it is much more selective (15,768 false Higher vs 30,487).
* Every missed warning (Can't tell instead of Higher) was **closer than 3.5 m** to the house, where the app never says Lower.
* Against the cautious upper truth: still no 70+ ppm spot called Lower; 3 of the 6,252 Lower calls reach 9-70 ppm.
* Per held-out house: 4 of 6 houses had no missed 70 ppm spot. The worst house, DH-B_(2), had 6 of 1,522 go to Can't tell.

**Does the AI beat plain physics?** For the yes/no warning, only a little. A straight line on our plume formula, given the same margin procedure, catches about as many dangerous spots; XGBoost raises roughly 5-13 % fewer false alarms at 1 kg/h. For the low-CO generator a plume line is slightly better. The AI clearly wins on **the per-room number and the ranking of spots**:

| Method (rooms of unseen houses) | typical error | Spearman, rooms | Spearman, spots |
|---|---|---|---|
| **XGBoost (shipped)** | **×1.98** | **0.855** | **0.899** |
| Line on plume formula (house windward) | ×3.75 | 0.668 | 0.798 |
| Line on distance only | ×6.72 | 0.349 | 0.490 |

That ranking drives the lower-CO zone map ("this spot gives about 5 times less CO than that one").

## Honest limitations

1. **The truth is a simulation, not a measurement.** CONTAM plus our plume formula. No CO was measured in a real house for this project, and no generator was run.
2. **The plume is fitted to simulations that disagree.** TN 1637 (CFD0, RANS, no hot exhaust) and TN 1666 (FDS, hot exhaust) differ a lot far from the generator. Our central plume is about ×6-7 off TN 1666 on a typical case and 10-22× too low at 9-11 m. That is why margins are sized on the cautious, TN 1666-weighted **upper** label. Neither NIST study was checked against outdoor measurements.
3. **Only 6 base house layouts.** Stretched copies add size variety, not new floor plans. The margin a single house needed for zero misses ranged from ×28 to ×2,154. A 7th house can need more.
4. **Exhaust direction barely affects our plume.** The central jet is only 0.3 m. Median worst room: 4.9 / 4.8 / 4.9 / 5.1 ppm for away / random / side / toward. TN 1666 found that pointing the exhaust away cut indoor CO by 83-97 %. So the app's numbers do not capture that benefit. Still advise pointing it away.
5. **Garage blind spot.** All the worst under-predictions are generators within 3.5 m of DH-B houses next to the attached garage. CO gets in through the garage, and no feature describes the garage's outdoor CO. Garage features are planned for round 3.
6. **Development score, not a final exam.** The miss rate (`alpha`), the model choice and the features were picked while looking at these same leave-one-house-out results. There is **no frozen test house yet**. Plan: test once on NIST's attached-house (AH-*) models, never used so far.
7. **Steady weather, two generator sizes.** Each simulation holds one wind for 8 hours, HVAC off. Margins sized at 1 and 0.15 kg/h only.
8. **The app must run the tested rule.** The senior review found the round-1 app used a placeholder formula, a different rule, and a floor plan not tied to north (wrong wind angle). The round-2 rule and its Swift copy are written. Before quoting any number above for the app, check that the app runs this model and rule, uses the compass heading, includes the garage, and has passed the Mac parity test.

## What it is not

* Not a CO detector. Only a CO alarm measures the air in your home.
* Never "safe". "Lower predicted CO" always comes with "not safe; run a battery CO alarm; never in a garage or on a porch".
* Not tested with a running generator. Real outdoor tests with a fire department or university are the next step, checking the *ranking* of spots rather than exact ppm.

## Where things live

* `co-app/pipeline/`: physics (plume, CONTAM runs, sweep, features). See its README and `review/ROUND2_CHANGES.md`.
* `co-app/model/`: testing (`calibrate.py`), final model (`ship.py`), Core ML export, `RESULTS.md`, `FEATURE_SPEC.md`.
* `co-app/ios/GenSpot/`: the iPhone app (SwiftUI, RoomPlan, ARKit, SceneKit, Core ML).
* `co-app/docs/TRAINING_WALKTHROUGH.md`: the code step by step, with a self-quiz.
* `co-app/docs/JUDGE_QA.md`: hard judge questions with honest answers.
* `co-app/docs/AI_TOOLS_LOG.md`: every AI tool used and what checked it.
