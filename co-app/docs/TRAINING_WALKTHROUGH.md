# GenSpot training walkthrough: the code, step by step

This is for eric, to learn how the model is made and to explain it to judges. It follows the order you would run things. For each file: what it does, the few lines worth showing on a slide or in the video (with `file:line`), and one sentence to say to a judge.

Line numbers are for the round-2 files of 15 Dec 2026. If a file changes, search for the quoted text. Round 3 (model 3.0, `rooms_v4`, now shipping) uses the same steps with the `r3_*.py` scripts; its commands are in `model/RESULTS.md` and `RESUME.md`.

**Update 17 Dec 2026: the app's answer changed.** It now gives three levels: **High risk** (red: the worst room's plain middle estimate × 3 ≥ 9 ppm, that is ≥ 3 ppm, or the generator closer than 3 ft = 0.9144 m to the house outline), **Lower risk** (green: the same tested rule as before, see B6), and **Warning** (yellow: everything else). The old labels Higher / Can't tell / Lower and the m70 red line are retired; the walkthrough below says where. Test of the new rule: `model/validation/round3_v4/three_level_rule.md`, recomputed by `model/validation/round3_v4/scripts/three_level_eval.py`.

**Update 18 Dec 2026.** (1) Red now starts sooner: k = 3, so a red line of 3 ppm (`model/validation/red_sooner/k_table.md`); red tables in this file that say 9 ppm used k = 1. Green did not change. (2) The app lets a family mark an outside wall "shared with a neighbor" (townhouse, duplex). That does not change model 3.0's 30 inputs; it blocks generator spots on the neighbor's side and caps them at Warning (`Services/SharedWalls.swift`). (3) Two models that treat shared walls as walls were tried (`model/validation/round5/RESULTS.md`, `round6/RESULTS.md`); both failed the pre-written rule on green spots (5-6 and 5 spots truly 9-70 ppm vs 2 for model 3.0), so **model 3.0 still ships**. (4) Builds: the app compiled and ran in Xcode on eric's Mac at about 10:45 pm CT on Dec 17. That run came before the shared-wall, accessibility and robustness changes in (2); those are not built in Xcode yet (they are checked only by the Linux harness, which does not compile the UI files).

**The whole thing in one breath:** a physics formula puts CO outside every crack of a real NIST house; NIST's CONTAM program moves it room by room for 8 hours; we do that 50,000 times; we describe each room with 30 numbers a phone can compute; XGBoost learns room CO from those numbers; we test it on houses it never saw and size safety multipliers from that test; we copy the trees into Core ML for the iPhone.

## Step 0. Setup

```bash
python3 -m venv /tmp/venv && /tmp/venv/bin/pip install cffi numpy pandas pyarrow matplotlib contamxpy xgboost scikit-learn coremltools
PY=/tmp/venv/bin/python
```
Exact versions are in `model/MANIFEST.json` (`packages`). `contamxpy` is NIST's Python wrapper for the CONTAM engine (ContamX).

---

## Part A. The physics (folder `pipeline/`)

### A1. `plume.py`: CO in the outdoor air at every opening

**What it does.** Given the generator spot, exhaust direction and wind, it returns the CO concentration (mg/m³) right outside every crack, vent, door and open window of the house. Five parts: Gaussian plume, near-field pool, exhaust jet, windward-wall build-up, leeward cavity. Two constant sets: `DEFAULTS` (central, fitted to NIST TN 1637) and `CAUTIOUS` (fitted to NIST TN 1666).

**Lines to show.**
* `pipeline/plume.py:270`, the near-field pool after round-2 fix B (it cannot drift far upwind):
  ```python
  c_pool = q / (2 * math.pi * k * r) * math.exp(-u * max(r_h - along, 0.0) / (2 * k))
  ```
* `pipeline/plume.py:283-284`, fix A (wall build-up only for openings downwind of the generator):
  ```python
  downwind = max(0.0, along / r_h) if r_h > 1e-6 else 1.0
  c *= 1.0 + p["wall_gain"] * into_wall ** p["ang_pow"] * ww_decay * downwind
  ```
* `pipeline/plume.py:199`, the entry point: `def co_at_openings(openings, gen, wind_speed, wind_dir, q_kg_h, params=None, bbox=None):`

**Say it to a judge.** "CONTAM needs to know the CO outside each crack. NIST used big CFD simulations for that; we use a five-part plume formula whose constants we fitted to NIST's published CFD results."

### A2. `tune_plume.py`: fit the plume constants to NIST

**What it does.** Searches for the constants that make plume → CONTAM reproduce NIST's published indoor CO. `--fit-central` fits TN 1637; `--fit-cautious` fits TN 1666 with TN 1637 as a soft floor; `--check` only scores the current constants.

```bash
cd /mnt/project-files/co-app/pipeline
$PY tune_plume.py --check          # how well do we match NIST right now? (~2 s)
```
Output: `validation/plume_v3_vs_nist.csv/.png`, `validation/tn1637_fit_v3.json`.

**Numbers.** Central vs TN 1637: typical ×1.2-1.3 (in-sample, fitted). Central vs TN 1666 (not fitted): about ×6-7 off on a typical case, 10-22× too low at 9-11 m in 5-10 m/s wind. Cautious vs TN 1666: about ×2.6 (rms log 0.94).

**Say it to a judge.** "TN 1637 used CFD0, a RANS code without hot exhaust; TN 1666 used FDS with the hot exhaust. They disagree far from the generator, so we fitted one constant set to each and size our warnings on the higher of the two."

### A3. `prj_tools.py` + `run_contam.py`: one CONTAM run

**What it does.** `prj_tools.py` reads a NIST house file, finds every outside opening, adds open windows, fixes DH-B_(1)'s leakage (`LEAK_CORRECTIONS`), and writes a run file (8 h, HVAC off). `run_contam.run_case(case)` (`pipeline/run_contam.py:118`) puts the plume CO at each opening, runs ContamX in 5-minute steps, and returns each room's peak and 8-hour mean ppm at 1 kg/h. Both plume sets ride in the same run as two CO tracers.

```bash
$PY run_contam.py ../data/houses/<house>.prj     # one demo case
```

**Say it to a judge.** "CONTAM is NIST's own airflow program on NIST's own house models; we checked it conserves CO mass to 2 parts in 100 million."

### A4. `sweep.py`: 50,000 runs

**What it does.** Draws 50,000 situations by Latin hypercube sampling and runs them on 4 cores. Each case uses a house *variant* (stretched, different ceiling height, random leakage per wall, 0-3 open windows/doors). v3 adds indoor temperature.

**Lines to show.**
* `pipeline/sweep.py:230`: `def make_cases_v3(n, seed):`
* `pipeline/sweep.py:250-251`, indoor temperature drawn from the plausible range for that outdoor temperature:
  ```python
  lo, hi = features.indoor_temp_range(c["temp_c"])
  c["indoor_c"] = lo + u["indoor"] * (hi - lo)
  ```

```bash
$PY sweep.py --v3 --n 500 --seed 33 --out smoke_v3 --features smoke_v3 --no-copy   # smoke test first
$PY sweep.py --v3 --n 50000 --seed 3 --out sweep_v3 --features v3                  # ~6 min on 4 cores
```
Output: `data/sweep/sweep_v3.parquet` + manifest (seed, ranges, code hash, timing). 50,000 cases, 0 failed, 348 s.

**Say it to a judge.** "We only have 6 real house layouts, so we ran 50,000 situations on stretched and leakier versions of them. A stretched house is not a new house, which is why we test by holding out whole houses."

### A5. `check_sweep.py`: sanity checks

```bash
$PY check_sweep.py ../data/sweep/sweep_v3.parquet          # failures, NaN, indoor > outdoor
$PY check_sweep.py --rooms ../data/features/rooms_v3.parquet
$PY check_sweep.py --probe 300                              # move only the distance: does CO fall?
```
Results: 0 failed runs, 0 rooms with CO above the outdoor CO, median worst room falls steadily from 27.4 ppm at 1 m to 0 at 20 m. About 5 % of room curves rise somewhere as the generator moves away (mostly 1.0-1.5 m, plume passing over the roof vs hitting the wall).

**Say it to a judge.** "Before training we checked the physics behaves: no room ever had more CO than the air outside, and CO falls with distance."

### A6. `features.py`: the 30 numbers per room

**What it does.** Turns each run into one row per room: 30 features the phone can compute + the CONTAM answers (labels). `case_features()` is the part ported to Swift.

**Lines to show.**
* `pipeline/features.py:58-73`, the feature list (`FEATURES = [...]`): generator geometry, room, open windows, house and weather, plume.
* `pipeline/features.py:247`: `"f_temp_diff_c": t_in - temp_c,` (indoor minus outdoor; round 1 wrongly assumed 20 °C indoors)
* `pipeline/features.py:253`: `"f_plume_room_max_ppm": max([ppm[k] for k in mine + mine_win] or [0.0]),` (the physics formula as an input to the AI)
* `pipeline/features.py:399`, the upper label used for warnings:
  ```python
  t.insert(at, "y_peak_ppm_upper", t[["y_peak_ppm", "y_peak_ppm_cautious"]].max(axis=1))
  ```

Output: `data/features/rooms_v3.parquet` (533,329 rows, 0 missing) + `rooms_v3.json` (each feature's training range, for the app's out-of-range check).

**Say it to a judge.** "The model never sees which house it is. It sees one room at a time, described by numbers the phone can measure, including what the plume formula predicts outside that room."

### A7. `make_parity_cases.py`: test cases for the Swift port

```bash
$PY make_parity_cases.py          # ../model/parity_cases.json: 48 cases, 512 rooms
```
Writes situations in the app's own house format with every feature and CONTAM's answer, so the Swift feature code can be checked number by number against Python.

---

## Part B. The AI (folder `model/`)

### B1. `genspot_common.py`: shared pieces

**Lines to show.**
* `model/genspot_common.py:39` and `:91-93`, the log target:
  ```python
  PPM_FLOOR = 0.05
  def to_log(ppm):
      return np.log10(np.asarray(ppm, dtype=float) + PPM_FLOOR)
  ```
* `model/genspot_common.py:111-120`, monotone rules: distance features `-1` (farther can never predict more), plume features `+1` (more outdoor CO can never predict less).

**Say it to a judge.** "We train on the logarithm so being 2 times off counts the same at 1 ppm and at 100 ppm, and we force the model to obey two physics rules: farther is never worse, more outdoor CO is never better."

### B2. `calibrate.py`: the honest test (run this first, ~15 min)

**What it does.** Defines the round-2 rule (`app_decision`; its red part is retired, see B6), builds nested leave-one-house-out predictions (6 outer + 15 pair models), sizes the margins on training houses only, and compares XGBoost with physics baselines using the same procedure.

**Lines to show.**
* `model/calibrate.py:51-53`, the model settings: depth 8, learning rate 0.03, `N_TREES = 377`.
* `model/calibrate.py:93-96`, the round-2 rule (before 17 Dec 2026; today only the `lo` line, the green test, is still used):
  ```python
  hi = worst_ppm * m70 >= HIGHER_PPM
  lo = (~hi) & (dist_m >= CPSC_FLOOR_M) & (worst_ppm * m9 < LOWER_PPM)
  out[hi] = HIGHER
  out[lo] = LOWER
  ```
* `model/calibrate.py:145-152`, outer and pair models (`# 6 outer models`, `# 15 pair models`).
* `model/calibrate.py:230-231`, the split-conformal quantile (allow `alpha` = 1 in 1,000 misses):
  ```python
  k = int(math.ceil((n + 1) * (1 - alpha)))
  return float(g[min(k, n) - 1])
  ```
* `model/calibrate.py:254-257`, margins sized on the calibration houses only, then applied to the test house.

```bash
cd /mnt/project-files/co-app/model
$PY calibrate.py --table ../data/features/rooms_v3.parquet --out validation/round2_v3 --tag v3 \
   --targets y_peak_ppm,y_peak_ppm_upper --quantile-target y_peak_ppm_upper \
   --decision-model xgb --decision-truth y_peak_ppm_upper --alpha70 0.001 --alpha9 0.001
```

**Say it to a judge.** "Every number we report comes from a house the model never saw, and even the safety margin for that house was sized without it."

### B3. `report.py` and `extras.py`: tables and charts

```bash
$PY report.py --res validation/round2_v3
$PY extras.py --table ../data/features/rooms_v3.parquet --cache <calibrate cache> --tag v3 --out validation/round2_v3
```
Output: `validation/round2_v3/round2_tables.md`, `round2_confusion.png` (the 3 × 3 table vs the 20 ft rule), `round2_tradeoff.png` (misses vs false alarms for every method), `extra_tables_v3.md` (error by CO level).

### B4. `ship.py`: the final model

**What it does.** Trains the final model on **all 6 houses**, sizes m70 and m9 from leave-one-house-out predictions over all 6 houses, and writes `genspot_xgb.json` and `feature_order.json` (feature order, log transform, the `decision` block, training ranges, hashes).

**Lines to show.**
* `model/ship.py:65-74`, training:
  ```python
  X = df[features].to_numpy(dtype=np.float32)
  y = gc.to_log(df[target_col].to_numpy())
  mono, applied = gc.monotone_vector(features)
  m = gc.make_model(cal.FIXED_PARAMS, cal.N_TREES, mono)
  m.fit(X, y)
  ```
* `model/ship.py:56`, the 70 ppm multiplier m70 (retired from the app on 17 Dec 2026; the next line sizes m9, still used for green, the same way):
  `out["m70"][k] = round(10 ** cal.margin(t, p, h, cal.HIGHER_PPM / g, alpha70, "pooled") * 1.0001, 3)`

```bash
$PY ship.py --table ../data/features/rooms_v3.parquet --out . --decision-model xgb \
   --decision-truth y_peak_ppm_upper --alpha70 0.001 --alpha9 0.001
```
Result (round 2, v3): m70 ×102.6 / ×46.9 and m9 ×113.7 / ×27.8 (1 / 0.15 kg/h). Two identical fits give identical predictions (deterministic).
Shipping model 3.0 (round 3, v4): **m9 ×67.774 (1 kg/h) / ×132.271 (0.15 kg/h)**; the app uses ×132.271, the largest, for every other rate, including the default 3 kg/h. m70 (×96.67 / ×55.063) is still stored but no longer decides anything.

**Say it to a judge.** "The test told us how far off the model can be on a new house; the final model carries that safety multiplier inside it, and the app needs it before it will ever show green."

### B5. `export_coreml.py`: onto the iPhone

**What it does.** Copies every tree into a Core ML `TreeEnsembleRegressor` with our own code, saves `GenSpotCO.mlmodel` with the feature order and decision rule inside, then re-reads the saved file and checks it against XGBoost on 10,000 rows.

**Lines to show.**
* `model/export_coreml.py:88`: reads XGBoost's real `base_score` (the stock converter assumes 0.5).
* `model/export_coreml.py:116`: `feature_value=float(np.float32(cond[n])),   # exact float32 threshold, stored as double`
* `model/export_coreml.py:452-453`: leaf-path check, comparing which leaf each tree picks.

```bash
$PY export_coreml.py --version 2.0
$PY fill_parity.py --cases parity_cases.json --model-dir . --out parity_cases.json
# on a Mac, with the real Core ML engine:
python coreml_parity_check.py      # uses parity_rows.csv
```
Result: 0 rows with a different leaf, largest error 4.7e-6 (log10) in the Python walk. Still to repeat on a Mac.

**Say it to a judge.** "We wrote our own exporter because Apple's converter silently starts every answer at the wrong value, and we proved the phone file picks the same leaf as Python in every tree on 10,000 rows."

### B6. What the app does with it (shipping rule since 17 Dec 2026)

In the app: `CoreMLPredictor.spotLevel()`, thresholds in `SafetyRules` (`Services/COPredictor.swift`). Per room: `ppm = (10^output - 0.05) × kg/h`; `worst` = the highest room.
* **High risk** (red): closer than 0.9144 m (3 ft) to the outline, **or** `worst × 3 ≥ 9 ppm`, so red starts at 3 ppm (k = 3, `SafetyRules.redTriggerFactor`). Out-of-range inputs never stop red.
* **Lower risk** (green): ≥ 6.4 m from the outline (garage included): 20 ft (6.1 m) plus 0.3 m because distance is measured to the scanned wall lines, so the app is stricter than the validated rule (which used 6.1 m); a spot placed in AR needs 1 m more (7.4 m) for AR drift **and** `worst × m9 < 9` **and** no input out of range on a side the range policy marks (`model/validation/round3_v4/APP_DECISION_RULE_swift.md`) **and** wind ≤ 10 m/s **and** an opening leads outside **and** every opening confirmed **and** a fresh live NWS forecast (never green on example or hand-set weather). The yard map takes the worst over every forecast hour; the BEST SPOT pin only marks green.
* **Warning** (yellow): everything else.
* No model file → no answer at all. CO rate = type × size (CPSC-based): small 1 kg/h, medium 1.5, large 3, size "Not sure" 3 (the default); type "Not sure" counts as conventional; only UL 2201 counts as CO-reducing (×0.15). m9 is ×67.774 only at exactly 1 kg/h; every other rate uses ×132.271. Held-out results per size: `validation/round3_v4/size_rates.md` (default 3 kg/h, ≥ 70 ppm spots: 95.8 % red, 4.2 % yellow, 0 green).
* Caution-only gates (`Services/GreenGates.swift`): Lower risk is withheld when the house has a basement or more than 13 rooms, when the spot would not stay green if the wind turned within the forecast's direction band, when a forecast hour has wind but no direction, or when the attached-garage question is unanswered (or a "Yes" garage is not in the plan). A Warning shows no ppm number. Red-hour phone alerts come from the hourly check, which runs only while the app is open.

To score this rule on the held-out predictions: `$PY validation/round3_v4/scripts/three_level_eval.py`.

*Before 17 Dec 2026* (`model/validation/round2_v3/APP_DECISION_RULE_swift.md`): worst × m70 ≥ 70 → Higher; the same green test → Lower; else Can't tell.

### Old files (round 1, kept for the record)

`model/train.py` and `model/validate.py` made the round-1 model. Do not run `train.py`: it would overwrite `feature_order.json` in the old format. The round-1 results are in `model/validation/round1/`.

---

## Self-quiz (cover the answers)

**1. Why does the model predict per room and not per house?**
We have only 6 house layouts. A per-house model would learn from 6 kinds of house and memorise them. Per room, it learns from 533,329 rows of "this kind of room, this far from a generator, in this wind", which is what can carry over to a 7th house.

**2. Why leave-one-house-out instead of a random 80/20 split?**
The rows include stretched copies of the same 6 houses. A random split puts copies of the test house in training, so the model recognises it and the score looks too good. Holding out a whole house with all its variants imitates a new family's house.

**3. Why is it "nested"?**
The safety multipliers are also learned from data. If we sized them using the test house, the test would be unfair. So for each test house we size the margins with predictions from models that saw neither the test house nor the house being predicted (15 pair models + 6 outer models).

**4. Why train on log10(ppm + 0.05)?**
Room peak CO in the table runs from almost zero to about 2,000 ppm at 1 kg/h (median 0.7 ppm). On plain ppm, training only cares about the few huge values. On a log scale, "2× off" costs the same at any level. The 0.05 avoids log of zero.

**5. What does m9 = ×67.774 mean?**
On houses it never saw, the model sometimes predicts dangerous rooms far too low. To keep 999 of every 1,000 spots that reach 9 ppm (at 20 ft or more) out of green, we had to multiply its worst-room prediction by 67.774 before comparing with 9 ppm. So for a small conventional generator (exactly 1 kg/h) the app only shows Lower risk if the raw worst-room prediction is below about 0.13 ppm. Every other rate, including the default (size "Not sure" = 3 kg/h) and every UL 2201 CO-reducing generator, uses the larger multiplier, 132.271: at 3 kg/h green needs a raw prediction below about 0.023 ppm per kg/h. (Before 17 Dec the red "Higher" answer used a second multiplier, m70; it is retired.)

**6. Why does the app never use the word "safe"?**
Because the truth is a simulation, not a measurement; the model was tested on only 6 house layouts; the plume studies disagree far out; and real houses have garages, weather changes and things we did not simulate. Green says "Lower predicted risk for the next 8 forecast hours, if windows and doors stay as marked. Opening any window or door can change this: check again. Dangerous CO is still possible: use working CO alarms." Working CO alarms are always required.

**7. What is AI and what is physics?**
Physics: the plume formula (fitted to NIST simulations) and CONTAM (NIST's simulator). AI we built: the XGBoost model that copies CONTAM's answers from 30 numbers. AI we did not build: Apple RoomPlan for the scan. Not AI: the decision rule (fixed thresholds; its one multiplier, m9, was sized by testing).

**8. Does the AI beat the physics formula?**
(Round 3 re-run on the shipping model and rule, `model/validation/round3_v4/ai_vs_plume/results.md`.) For the room numbers, the ranking and High risk, yes, clearly: typical room error ×1.89 vs ×2.91 for the best fitted plume formula, spot ranking (Spearman) 0.90 vs 0.82, and at 1 kg/h 97.2 % of ≥ 70 ppm spots red vs 87.7 %. For Lower risk, no: with the same margin the formulas find slightly more truly low spots (20-22 % vs 17 %), all with 0 green at ≥ 70 ppm. (The old ×1.98 vs ×3.75 was the round-2 model.)

**9. What is the cost of the app's caution?**
On the held-out test at 1 kg/h, of the spots that truly stay below 9 ppm, only 17.3 % get green; 79.5 % get a yellow Warning and 3.2 % red. In return no 70+ ppm spot was green (0 of 9,305; the 20 ft rule called 362 OK), and only 1 spot of 9-70 ppm was green. Counting every merged version of the room list, 7 green spots reached 9 ppm or more (none 70). And 2.8 % of the 70+ ppm spots are yellow, not red (4.2 % at the default 3 kg/h), which is why yellow always warns that CO could still reach dangerous levels. With each sibling pair of houses held out together (`family_out.md`), still 0 green at 70+ ppm; red 96.7 % instead of 97.2 % at 1 kg/h.

**10. What is the biggest known blind spot, and how would you fix it?**
The attached garage. All the worst under-predictions are generators within 3.5 m of DH-B houses next to the garage; no feature describes the CO outside the garage. Fix: add garage features (`f_plume_garage_max_ppm`, `f_gen_dist_garage_m`; planned for round 3 but not done yet), and test once on NIST's never-used attached houses.
