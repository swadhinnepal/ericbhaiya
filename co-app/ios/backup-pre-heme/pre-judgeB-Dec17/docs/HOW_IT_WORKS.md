# How Heme works (model 3.0, three-level answer)

Heme (the app's code and model files still use its old name, GenSpot) answers one question for one family: if I run my generator *here*, which rooms of my house get the most carbon monoxide (CO)? For each generator spot it gives one of three answers:

* **High risk** (red): the worst room's predicted CO reaches 9 ppm, or the generator is closer than 3 ft to the house.
* **Lower risk** (green): only when the tested "lower" rule passes (stage 7), the live weather forecast loaded, and the house is a real scan (never the demo house). The app then says: "Lower predicted risk for this spot over the next 8 forecast hours. Dangerous CO levels are still possible. Always use working CO alarms."
* **Warning** (yellow): everything else. Warning never means "okay": CO could still reach dangerous levels.

The app never uses the word "safe". Working CO alarms are always required.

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
 50,000 runs ► 533,329 room rows ► XGBoost (377 trees) ► Core ML model ► CO per room in ms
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

### 7. The safety margin and the three-level answer

The model is a good **ranker**, but on houses it never saw it predicts dangerous rooms too low (about half their true value). So before it may say **Lower risk**, the app lifts the prediction by a multiplier, m9.

1. Run the model on every room. `worst` = highest room peak in ppm × the generator's kg/h. This is the model's **middle estimate**, with no multiplier.
2. **High risk** (red) if the generator is closer than **3 ft (0.9144 m)** to the house outline (checked before the model), **or** `worst ≥ 9 ppm`. Out-of-range inputs never stop a red answer.
3. **Lower risk** (green) only if **all** of these hold:
   * the generator is at least **20 ft (6.1 m) from the building outline, garage included**;
   * `worst × m9 < 9 ppm`;
   * no input is outside the training range on a side the range policy marks (see `model/validation/round3_v4/APP_DECISION_RULE_swift.md`);
   * wind is at most **10 m/s**;
   * an opening leads outside, and every opening has been confirmed (inside or outside) on the openings screen;
   * the weather is a **fresh live NWS forecast**. Green is never shown on example or hand-set weather. The yard map uses the worst answer over every forecast hour, and the BEST SPOT pin only appears on a green square.
4. Otherwise **Warning** (yellow). The Warning headline names the first reason in plain words.

If the model file cannot load, the app gives **no answer at all** (no colours), never a guess.

**CO rate (generator size).** The rate is type × size, from CPSC's measured CO rates: small (under 4,000 W) **1 kg/h**, medium (4,000-7,500 W) **1.5 kg/h**, large (over 7,500 W) **3 kg/h**, and size **"Not sure" = 3 kg/h, the default** (the cautious choice). Generator type "Not sure" counts as conventional. Only a **UL 2201**-listed generator counts as CO-reducing (×0.15: 0.15 / 0.225 / 0.45 kg/h); PGMA G300 only covers the automatic shutoff, so it does not count. No size goes below NIST's validated 1 kg/h. CONTAM is linear in the rate, so the model's ppm per kg/h is simply multiplied.

| Multiplier m9 (stored in the model file as `decision_json`) | exactly 1 kg/h (small conventional) | exactly 0.15 kg/h (small UL 2201) | any other rate, incl. the default 3 kg/h |
|---|---|---|---|
| m9 (the 9 ppm "Lower risk" line) | ×67.774 | ×132.271 | ×132.271 (the largest) |

Held-out results at every size are in `model/validation/round3_v4/size_rates.md`. At the default 3 kg/h, of spots truly at 70 ppm or more: **95.8 % red, 4.2 % yellow, 0 green** (1 kg/h: 97.2 / 2.8 / 0).

**Extra caution in the app (Dec 17 2026).** A **Warning** shows no ppm number, only the reason, so a yellow spot never reads like a safe number. Lower risk is withheld (shown as Warning, with the reason) when: the house has a basement or more than 13 rooms (the test gave no green on such houses); the spot would not stay green if the wind turned within the forecast's direction band (and north's uncertainty); a forecast hour has wind but no direction; or the attached-garage question is unanswered, or a "Yes" garage is not in the plan. These can only turn green into yellow; they never touch red, m9 or the 9 ppm line. Phone alerts: if an hourly check finds a red hour, Heme sends one alert, but the hourly checks only run **while the app is open on screen**, so nothing is checked or sent while it is closed or in the background.

* **9 ppm** is Heme's cautious warning line, set from EPA's 8-hour outdoor air standard. We compare it with each room's 8-hour **peak**, which is stricter than an 8-hour average. In the test tables, **70 ppm** marks clearly dangerous spots: UL 2034 home CO alarms must sound if CO stays at 70 ppm for 1 to 4 hours.
* **How m9 was sized:** on houses the model had not seen, how much did predictions need lifting so that 999 of every 1,000 spots that reach 9 ppm (at 20 ft or more) were kept out of green (`alpha = 0.001`, a split-conformal quantile)? Sized against the cautious **upper** (TN 1666-weighted) label. For a 1 kg/h generator, green needs a worst-room middle estimate below about 0.13 ppm (9 ÷ 67.774); at the default 3 kg/h, below about 0.023 ppm per kg/h (9 ÷ 3 ÷ 132.271).
* Every rate other than exactly 1 or 0.15 kg/h uses the largest m9 (×132.271), which is larger than the m9 the same recipe would give at 1.5, 3, 0.225 or 0.45 kg/h (`size_rates.md`). The per-room numbers on screen are the model's plain estimate, never multiplied.
* The red line uses no multiplier on purpose: it should match the real number a family sees. Because the model often predicts too low on a new house, some truly dangerous spots end up yellow, not red (2.8 % of the ≥ 70 ppm test spots at 1 kg/h, 4.2 % at the default 3 kg/h). That is why yellow always says CO could still reach dangerous levels.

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

## Honest limitations

1. **The truth is a simulation, not a measurement.** CONTAM plus our plume formula. No CO was measured in a real house for this project, and no generator was run.
2. **The plume is fitted to simulations that disagree.** TN 1637 (CFD0, RANS, no hot exhaust) and TN 1666 (FDS, hot exhaust) differ a lot far from the generator. Our central plume is about ×6-7 off TN 1666 on a typical case and 10-22× too low at 9-11 m. That is why margins are sized on the cautious, TN 1666-weighted **upper** label. Neither NIST study was checked against outdoor measurements.
3. **Only 6 base house layouts.** Stretched copies add size variety, not new floor plans. In round 2 the margin a single house needed for zero misses ranged from ×28 to ×2,154 (round 3, old m70 rule: DH-B_(2) alone would need ×4,800). A 7th house can need more.
4. **Exhaust direction barely affects our plume.** The central jet is only 0.3 m. Median worst room: 4.9 / 4.8 / 4.9 / 5.1 ppm for away / random / side / toward. TN 1666 found that pointing the exhaust away cut indoor CO by 83-97 %. So the app's numbers do not capture that benefit. Still advise pointing it away.
5. **Garage blind spot.** All the worst under-predictions are generators within 3.5 m of DH-B houses next to the attached garage. CO gets in through the garage, and no feature describes the garage's outdoor CO. Garage features are still to do (they were not added in round 3).
6. **Development score, not a final exam.** The miss rate (`alpha`), the range policy, the 9 ppm red line, the model choice and the features were picked while looking at these same leave-one-house-out results on the same 6 houses (about 4 independent house families). The range policy blocks all green on 2 held-out houses, so every green in the test comes from 4 houses. There is **no frozen test house yet**. Plan: test once on NIST's attached-house (AH-*) models, never used so far.
7. **Steady weather, two generator sizes.** Each simulation holds one wind for 8 hours, HVAC off. Margins sized at 1 and 0.15 kg/h only.
8. **The app must run the tested rule.** The senior review found the round-1 app used a placeholder formula, a different rule, and a floor plan not tied to north (wrong wind angle). Today the app has no placeholder: if the model cannot load, it gives no answer. The test does not model the "opening leads outside", "openings confirmed" or live-forecast checks; they only make green rarer. Before quoting any number above for the app, check that the app runs model 3.0 and this rule, uses the compass heading, includes the garage, and has passed the Mac parity test.
9. **The numbers check the rule against CONTAM simulations, not real houses.**

## What it is not

* Not a CO detector. Only a CO alarm measures the air in your home.
* Never "safe": the app does not use the word at all. Green always says "Lower predicted risk for this spot over the next 8 forecast hours. Dangerous CO levels are still possible. Always use working CO alarms." Green needs the live forecast and is never shown on the demo house. The app reminds people to keep working CO alarms, never to run a generator in a garage or on a porch, and to get outside and call 911 if the alarm sounds.
* Not tested with a running generator. Real outdoor tests with a fire department or university are the next step, checking the *ranking* of spots rather than exact ppm.

## Where things live

* `co-app/pipeline/`: physics (plume, CONTAM runs, sweep, features). See its README and `review/ROUND2_CHANGES.md`.
* `co-app/model/`: testing (`calibrate.py`, `r3_*.py`), final model (`ship.py`), Core ML export, `RESULTS.md`, `FEATURE_SPEC.md`. The shipping rule's test: `model/validation/round3_v4/three_level_rule.md`; at every generator size: `size_rates.md`; with sibling houses held out together: `family_out.md` (same folder).
* `co-app/ios/GenSpot/`: the iPhone app (SwiftUI, RoomPlan, ARKit, SceneKit, Core ML).
* `co-app/docs/TRAINING_WALKTHROUGH.md`: the code step by step, with a self-quiz.
* `co-app/docs/JUDGE_QA.md`: hard judge questions with honest answers.
* `co-app/docs/AI_TOOLS_LOG.md`: every AI tool used and what checked it.
