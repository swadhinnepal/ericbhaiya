# GenSpot AI model: round 2 results (training table `rooms_v3`)

**Round 1 is kept in `validation/round1/`** (its RESULTS, tables, model and predictions). This file replaces it.

## The answer in one table

The app answers one question for a generator spot: **Lower predicted CO / Can't tell / Higher predicted CO**. It never says "safe".
We tested the exact rule the app will run (below) on houses the model never saw, against NIST CONTAM, and put the
CPSC "20 feet" rule next to it. One row per generator spot, judged by the worst room of the house. 50,000 spots, 6 NIST houses.

**1 kg/h generator** (an ordinary portable generator), truth = CONTAM with our best-estimate plume:

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" (20 ft or more) | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| below 9 ppm (28,647 spots) | 6,251 | 9,885 | 12,511 | 16,831 | 11,816 |
| 9 to 70 ppm (13,152 spots) | **1** | 356 | 12,795 | **2,023** | 11,129 |
| 70 ppm or more (8,201 spots) | **0** | 7 | 8,194 | **291** | 7,910 |
| share of all spots | 13 % | 20 % | 67 % | 38 % | 62 % |

**0.15 kg/h generator** (a "low-CO" generator):

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| below 9 ppm (40,759 spots) | 14,271 | 19,223 | 7,265 | 18,786 | 21,973 |
| 9 to 70 ppm (8,873 spots) | **0** | 370 | 8,503 | **359** | 8,514 |
| 70 ppm or more (368 spots) | **0** | 4 | 364 | 0 | 368 |
| share of all spots | 29 % | 39 % | 32 % | 38 % | 62 % |

In plain words (1 kg/h):

* **The app never called a dangerous spot "Lower".** Of the 8,201 spots where some room reached 70 ppm, it said Higher for
  8,194 and Can't tell for 7. The 20 ft rule said "OK" for 291 of them (they were more than 20 ft away).
* **When the app says Lower, it is almost always right.** It said Lower for 6,252 spots, and only 1 of them reached even
  9 ppm (it reached between 9 and 70). Of the 19,145 spots the 20 ft rule calls OK, 2,314 (12 %) reach 9 ppm or more.
* **The price is caution.** The app says Higher for 25,306 of the 41,799 spots that stay below 70 ppm (61 %). The 20 ft
  rule does that for 22,945 (55 %). For the low-CO generator the app is much more selective than the rule: 15,768 false
  "Higher" against 30,487.
* Every spot where the warning was missed is **closer than 3.5 m (11 ft)** to the house, where the app never says Lower.
* **Beyond 20 ft the app does not just say "OK".** Of the spots 20 ft or more away, it says Lower for 33 %, Can't tell
  for 21 % and Higher for 46 % (1 kg/h). With the low-CO generator: Lower 75 %, Can't tell 20 %, Higher 6 %.

![app answers vs CONTAM](validation/round2_v3/round2_confusion.png)

**Against the cautious truth as well.** The warning margins were sized against `y_peak_ppm_upper`: room by room, the
larger of the best-estimate CONTAM run and a second run whose plume follows NIST's other study (TN 1666, FDS). Judged
against that upper truth, the app still never calls a 70 ppm spot Lower (11 of 8,511 Can't tell at 1 kg/h, 4 of 398 at
0.15 kg/h), and 3 of its 6,252 Lower calls reach 9-70 ppm. The 20 ft rule calls 313 of those 8,511 spots OK.
All tables: `validation/round2_v3/round2_tables.md`.

## What the app must do (the rule we validated is the rule we ship)

The senior review (B3) found that round 1 validated one rule and the app ran another, which called 85 % of spots
"Higher". Round 2 has **one rule**, written once in Python (`app_decision()` in `calibrate.py`) and once for Swift
(`validation/round2_v3/APP_DECISION_RULE_swift.md`):

1. Run the model on every room. `worst` = the highest room peak, in ppm, times the generator's kg/h.
2. **Higher** if `worst × m70 ≥ 70 ppm`.
3. Otherwise **Lower** if the generator is at least 6.1 m (20 ft) from the building outline (garage included) **and**
   `worst × m9 < 9 ppm`.
4. Otherwise **Can't tell**. Also Can't tell when the generator is closer than 0.9 m, the wind is above 10 m/s, or any
   feature is outside its training range (`feature_ranges` in `feature_order.json`).

| Multiplier (inside the model file as `decision_json`) | 1 kg/h | 0.15 kg/h |
|---|---|---|
| m70, for the 70 ppm "Higher" line | ×102.6 | ×46.9 |
| m9, for the 9 ppm "Lower" line | ×113.7 | ×27.8 |

Other generator sizes use the larger number of each pair. The per-room numbers on screen are the model's plain
prediction, never multiplied. There is no per-room multiplier any more, and no "9 ppm within 20 ft = Higher" step.

**Recommendation for the app:** closer than 0.9 m is outside the training data, so the rule answers Can't tell, as
`SafetyRules` does today. Physics leaves no doubt that closer is worse, so showing that case as **Higher** ("too close
to the house") would be the safer wording. The test above never hits this case (all spots are 0.9 m or more away).

**Why the multipliers are so big.** The model is a good *ranker* but it predicts the dangerous rooms too low (table below:
about half their true value). The multipliers are how much we had to lift its predictions on houses it had not seen so
that 999 of every 1,000 dangerous spots were caught. They were sized on the 5 training houses only, then tested on the
6th. In the final model file they are sized the same way over all 6 houses.

## How we tested it

* **Leave one house out, nested.** For each of the 6 houses: hide the house, train on the other 5, and size m70 and m9
  using only those 5. To size a margin honestly you need predictions for the training houses made by models that did not
  see them, so we trained a model for every pair of hidden houses (15 "pair models") plus 6 "outer" models. The hidden
  house is never used for training, early stopping or sizing a margin.
* **The unit is the generator spot**, judged by its worst room, because that is the question the app answers.
* Settings: the same XGBoost settings that round 1's nested search picked in all 6 folds (depth 8, learning rate 0.03,
  377 trees, monotone in distance and plume features). They were **not** searched again on v3 (time box).
* The "allowed misses" setting (`alpha` = 0.001: at most 1 in 1,000 calibration spots may stay below the line) was chosen
  after looking at these same leave-one-house-out results. The numbers here are therefore a development score, not a
  final exam. A frozen test on houses never used at all (NIST's attached houses) is still to do (senior review M6).

### Per held-out house (1 kg/h, best-estimate truth)

| Held-out house | spots ≥ 70 ppm | not called Higher | Lower calls | Lower but ≥ 9 ppm | false Higher | 20 ft rule: ≥ 70 called OK | median room error | Spearman (rooms) |
|---|---|---|---|---|---|---|---|---|
| DH-A_(1) | 1,377 | 0 | 1,092 | 0 | 4,331 of 6,956 | 34 | ×1.90 | 0.87 |
| DH-A_(2) | 1,181 | 0 | 1,085 | 0 | 4,351 of 7,153 | 35 | ×1.97 | 0.85 |
| DH-B_(1) | 1,346 | 1 | 895 | 0 | 4,003 of 6,987 | 69 | ×1.90 | 0.89 |
| DH-B_(2) | 1,522 | 6 | 1,215 | 1 | 3,526 of 6,811 | 71 | ×1.98 | 0.86 |
| DH-C_(1) | 1,563 | 0 | 874 | 0 | 4,474 of 6,770 | 63 | ×1.99 | 0.84 |
| MH-A_(1) | 1,212 | 0 | 1,091 | 0 | 4,621 of 7,122 | 19 | ×2.24 | 0.81 |

Count misses per house, not as a pooled percentage: with 6 houses, the honest unit of evidence is the house. 4 of 6 held-out
houses had no miss. The margins each fold got (sized on the other 5) ranged from ×73 to ×123 for m70. The margin a house
would have needed for zero misses on its own ranged from ×28 (DH-C_(1)) to ×2,154 (DH-B_(2)) at 1 kg/h. A 7th house, such
as a family's own, can need more than any of the 6.

## Does the AI beat simple physics? (senior review M1)

Every method below got the **same** nested margin procedure: same rule, same allowed share of misses (alpha = 0.001),
sized on the training houses only. Truth = upper (the one the margins are sized for).

| Method | 1 kg/h: ≥ 70 not Higher (of 8,511) | false Higher (of 41,489) | Lower calls | Lower but ≥ 9 | 0.15 kg/h: ≥ 70 not Higher (of 398) | false Higher (of 49,602) | Lower calls |
|---|---|---|---|---|---|---|---|
| **XGBoost, 30 features (shipped)** | 11 | 25,000 | 6,252 | 3 | 4 | 15,738 | 14,271 |
| XGBoost trained on the upper labels | 12 | 24,749 | 6,663 | 3 | 2 | 15,571 | 13,741 |
| XGBoost 90th-percentile model + margin | 14 | 26,755 | 6,825 | 9 | 11 | 14,455 | 16,168 |
| Straight line on the plume formula (room max) | 9 | 26,842 | 6,253 | 4 | 22 | 13,532 | 13,590 |
| Straight line on the plume formula (house windward) | 11 | 28,212 | 6,791 | 3 | 1 | 11,042 | 12,225 |
| Straight line on distance only | 1 | 30,055 | 1,290 | 4 | 2 | 27,118 | 9,985 |
| CPSC 20 ft rule (no margin) | 313 called OK | 22,657 | 19,145 "OK" | 2,896 | 0 | 30,457 | 19,145 "OK" |

![misses vs false alarms](validation/round2_v3/round2_tradeoff.png)

(The chart uses the best-estimate truth; the table above uses the upper truth. The order of the methods is the same.)

**Honest answer.**

* **For the yes/no warning, the AI is only a little better than a straight line on our plume formula.** At 1 kg/h it raises
  roughly 5-13 % fewer false alarms than the plume lines for about the same misses (chart, left). For the low-CO generator, the
  line on the house-windward plume value is actually better (1 miss and 11,042 false alarms, against 4 and 15,738). The
  physics formula does most of the work for the warning.
* **Where the AI clearly wins is the number itself and the ranking of spots** (rooms of houses it never saw):

| Method | median error | 9 in 10 rooms within | Spearman, rooms | Spearman, spots (worst room) |
|---|---|---|---|---|
| **XGBoost (shipped)** | **×1.98** | ×8.8 | **0.855** | **0.899** |
| Line on plume formula (house windward) | ×3.75 | ×25 | 0.668 | 0.798 |
| Line on plume formula (room max) | ×4.33 | ×49 | 0.474 | 0.777 |
| Line on distance only | ×6.72 | ×45 | 0.349 | 0.490 |

  That ranking is what drives the green-zone map ("this spot gives about 5 times less CO than that one"). It is the most
  defensible use of the AI, and the gap to the physics line grew: round 1 had ×1.66 against ×2.1 for the best plume line, round 2 has ×1.98 against ×3.75.
* Against distance alone, the gain is real: to catch the dangerous spots a distance line needs 5,000 more false alarms and
  gives a fifth of the Lower calls.

## Ways of sizing the uncertainty that we compared

All nested, all on the same predictions (full table: `validation/round2_v3/round2_tables.md`, section B).

* **One flat zero-miss multiplier (round 1's method) breaks on v3.** A handful of spots are predicted 100 to 2,000 times
  too low, so "catch every training spot" needs ×290 to ×2,800 and flags 84 % of the spots that stay below 70 ppm. We
  allow 1 in 1,000 calibration spots to be missed (a split-conformal quantile instead of the maximum). The test houses
  then lost 7-11 of about 8,200 dangerous spots to Can't tell, all within 3.5 m of the house, and none to Lower.
* **Per-house quantile** (every training house must meet the miss rate on its own) is more cautious than the pooled
  quantile at the same alpha: at alpha 0.005, 20 misses and 21,779 false alarms against 45 and 14,904. It is the better
  choice if houses, not spots, are the unit that must carry over. At alpha 0.001 it equals the zero-miss maximum
  (each house has only about 1,300 dangerous spots), so it is not usable at the level we ship.
* **A 90th-percentile (quantile) XGBoost model with a conformal margin on top** was the best method on the round-1 data
  (about 3 times more correct Lower calls). On v3 it is no better than the central model plus a margin and misses more at
  0.15 kg/h, so we ship one model. A separate model trained on the upper labels gave the same answers as the central model.
* **What the misses are.** All the worst under-predictions are generators within 3.5 m of DH-B houses, often next to the
  attached garage. CO gets in through the garage, and no feature describes the garage's outdoor CO (the plume features
  only look at living-room walls). In v2 the near-field "pool" spread far enough that the room features still saw it; the
  v3 plume fix B makes it fall off sharply upwind, so this blind spot now shows. **Fix for round 3:** add garage features
  (`f_plume_garage_max_ppm`, `f_gen_dist_garage_m`) in `pipeline/features.py`.

## How much does the model under-predict? (senior review M8)

Rooms of held-out houses, 1 kg/h, v3:

| CONTAM room peak | rooms | typical error | typical prediction / truth | 9 in 10 within |
|---|---|---|---|---|
| < 1 ppm | 286,005 | ×1.77 | ×1.28 (too high) | ×7.8 |
| 1-9 ppm | 126,063 | ×2.12 | ×0.66 | ×7.6 |
| 9-70 ppm | 94,054 | ×2.52 | ×0.47 | ×11.9 |
| ≥ 70 ppm | 27,207 | ×2.38 | **×0.46 (too low)** | ×18.9 |

And the other way round: for spots whose raw worst-room prediction is 3-9 ppm, CONTAM really reaches 9 ppm in 53 % of them
and 70 ppm in 2.4 %. That is why "Lower" needs its own margin. Table: `validation/round2_v3/extra_tables_v3.md`.

## What changed from round 1 (v2 data) to round 2 (v3 data)

The same round-2 test (same rule, same nested procedure, models trained on all rows) was first run on the round-1 table
`rooms_v2`. Full tables: `validation/round2_v2/round2_tables.md`.

| | v2 (round-1 data) | v3 (round-2 data) |
|---|---|---|
| Typical room error / Spearman, rooms / Spearman, spots | ×1.66 / 0.868 / 0.931 | ×1.98 / 0.855 / 0.899 |
| Zero-miss m70 that each test house got (1 kg/h) | ×17 to ×25 | ×290 to ×2,800 |
| App rule with zero-miss margins, 1 kg/h: ≥ 70 not Higher / false Higher / Lower calls / Lower but ≥ 9 | 3 / 20,653 / 4,451 / 4 | 1 / 35,214 / 5,109 / 1 |
| App rule with alpha 0.001, 1 kg/h (same four numbers) | 11 / 17,570 / 4,772 / 4 | 10 / 23,444 / 6,645 / 2 |
| Plume line (room max), zero-miss margins, 1 kg/h | 4 / 20,003 / 11,015 / 0 | 1 / 36,845 / 4,768 / 0 |
| 20 ft rule: dangerous spots it calls OK (1 kg/h) | 400 of 8,108 | 291 of 8,201 |

(Truth = best-estimate CONTAM in both columns; v2 has no upper label.)

* **On v2 the senior review was right: the AI's edge was accuracy, not the warning.** With the same margin procedure,
  the plume line (room max) caught as many dangerous spots (4 vs 3 missed) and gave **2.5 times more correct Lower calls**
  (11,015 vs 4,451). The 90th-percentile model did the same (1 missed, 11,520 Lower calls).
* **DH-B_(1), the house whose round-1 leakage data were 30× too leaky,** held all 3 of XGBoost's misses and all 4 of its
  wrong Lower calls at 1 kg/h. Leaving it out of both calibration and testing: 1 miss in 6,412 dangerous spots and no wrong
  Lower call. But at 0.15 kg/h leaving it out *shrank* the margins and produced 4 misses instead of 1: with so few houses,
  the margin depends on which house happens to be the worst one.
* **v3 is harder.** The indoor temperature now varies (so the stack effect can push either way), DH-B_(1)'s leakage is
  fixed, and the plume fixes make CO close to the house depend sharply on where the leaks are. The typical room error grew
  from ×1.66 to ×1.98, and the zero-miss margin stopped working (a few garage-side spots, see above). DH-B_(1) is no longer
  the odd one out on v3 (×1.90 typical error, Spearman 0.89); the worst spots now sit at DH-B_(2).
* **The physics lines got much worse on v3** (best plume line ×2.0 → ×3.75 typical error), so the AI's accuracy edge grew,
  while for the warning the two are still close.

## Limits: please read

1. **The truth is a simulation.** CONTAM plus our outdoor plume formula. The best-estimate plume was fitted to NIST TN 1637
   (CFD0, a RANS CFD model); the cautious plume to TN 1666 (FDS). The two NIST studies disagree a lot far from the generator (round 1's plume was 15-40× below
   TN 1666 at 9-11 m in strong wind), which is why the warnings are sized against the larger of the two. No CO was measured in a real house.
2. **Only 6 house layouts.** Stretched copies add size variety, not new floor plans. The margin a house needs for zero
   misses ranged from ×28 to ×2,154. A 7th house can need more. Two-storey houses, basements and attached garages are
   lightly covered, and the garage path is a known blind spot of the features (above).
3. **Settings and thresholds were chosen while looking at these results** (development score, not a final exam).
   Nested models used the round-1 settings without a new search.
4. **The app is not yet the tested pipeline.** The senior review found that the app runs a placeholder formula (B1) and
   that the scanned plan is not tied to north (B2). A random wind direction error made the round-1 model miss 2.4 % of
   dangerous spots. Until the app reads a compass heading, a real house sees the wind at the wrong angle, and none of the
   numbers above apply. The garage must be drawn: leaving it out made round 1 miss 6.8 % of dangerous spots (M3).
5. **Steady weather.** Each simulation holds one wind for 8 hours. HVAC is off.
6. **Two generator sizes.** The margins were sized at 1 and 0.15 kg/h only.

## Files

| File | What it is |
|---|---|
| `GenSpotCO.mlmodel` | Core ML model v2.0 (377 trees, 30 inputs). Metadata holds `feature_order`, `decision_json` (the rule and m70/m9), `feature_ranges_json`, `training_table_sha256`. Parity: the saved file was walked tree by tree in Python against xgboost on 10,000 rows (half from `rooms_v3`, half edge cases): 0 rows with a different leaf, largest error 4.7e-6 in log10 units. Repeat on a Mac with `coreml_parity_check.py` and `parity_rows.csv`. |
| `genspot_xgb.json`, `feature_order.json` | The trained model and its facts: feature order, target transform, the `decision` block, training ranges, table and code hashes. |
| `parity_cases.json` | The data agent's 48 app-path cases; `modelOutputs` now holds the model's answer for each (log output, ppm per room, the spot answer at 1 and 0.15 kg/h). |
| `calibrate.py` | Round-2 test: the app rule, nested leave-one-house-out with pair models, all margin methods and baselines. |
| `report.py`, `extras.py` | Tables and charts from `calibrate.py`'s output. |
| `ship.py` | Trains the final model on all rows and writes `feature_order.json` with the decision block. |
| `export_coreml.py` | XGBoost to Core ML with our own tree copier (the stock converter gets `base_score` wrong) and the parity check. |
| `fill_parity.py` | Writes `modelOutputs` into `parity_cases.json`. |
| `validation/round2_v3/` | Round-2 tables, JSON, charts, Swift rule, and the leave-one-house-out predictions (`predictions/`). |
| `validation/round2_v2/` | The same test on round-1 data (v2), for the v2 → v3 comparison. |
| `validation/round1/` | Everything from round 1. |
| `train.py`, `validate.py`, `genspot_xgb_mean.json` | Round-1 scripts and the round-1 8-hour-average model (v2, not retrained). |

Re-run (4 cores, about 20 minutes): see `RESUME.md`, section "Round 2 model".
