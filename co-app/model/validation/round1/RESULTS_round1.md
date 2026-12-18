# GenSpot AI model: training and honest test results

**What the model does.** It takes about 30 numbers that the phone can work out for one room. These include how far the generator is, the wind, which way the exhaust points, and the outdoor CO that our plume formula predicts on that room's walls. From these it predicts the **peak carbon monoxide (CO) in that room over 8 hours**, as NIST CONTAM would calculate it. The model is XGBoost: 377 small decision trees whose answers are added together. On the phone it runs in milliseconds. CONTAM is too slow and too big to run there.

**What it was trained on.** The table `rooms_v2` holds 533,329 rooms from 50,000 simulated generator placements around **6 NIST house plans**. The houses also appear as stretched, mirrored and rotated copies. Every answer is a CONTAM simulation for a 1 kg/h generator. CONTAM is linear, so the app multiplies by the real generator's kg/h. That step is exact physics, not something the model learned.

> **Important.** The "truth" here is a simulation (CONTAM plus a plume formula tuned to NIST's CFD study TN 1637). It is not a measurement in a real house. The model can only be as right as those simulations. The app should never tell anyone that a spot is "safe". A working CO alarm is always needed.

## How we tested it: leave-one-house-out

The model must work on a family's own house, which it has never seen. So for each of the 6 houses we:

1. **hid the whole house**, including every stretched, mirrored or rotated copy of it;
2. chose the settings and sized the safety margin using **only the other 5 houses**. Choosing the settings was itself a leave-one-house-out test inside those 5 houses;
3. predicted every room of the hidden house and compared the result with CONTAM.

Every number below comes from houses the model did not see while it was trained or tuned.

We count results in two ways:

* **Room level:** "is this room at or above 70 ppm?" Each room of each placement counts once (533,329 in total).
* **Spot level:** "with the generator *here*, does **any** room reach 70 ppm?" This uses the worst room of the house, and each placement counts once (50,000 in total). It is the question the user actually asks. It is also the fair comparison with the "20 feet" rule, which only looks at the spot.

The app's risk lines are **higher** at 70 ppm or more and **lower** below 9 ppm. They are checked for a normal **1 kg/h** generator and for a **0.15 kg/h** low-CO generator.

## Main results (all 6 held-out houses together)

**How close are the numbers?** (room level, peak ppm)

| Method | Typical error (median) | 9 in 10 rooms within | Rank agreement with CONTAM (Spearman, 1 = perfect) |
|---|---|---|---|
| Distance-only line | 3.2x | 14x | 0.54 |
| Plume formula only (one feature, straight line)* | 2.1x | 9.1x | 0.74 |
| **GenSpot XGBoost model (monotone)** | **1.66x** | **4.7x** | **0.87** |
| XGBoost without monotone rules | 1.60x | 4.5x | 0.88 |

\* The single plume feature whose straight line best fits the training houses. It was the house-level, wind-weighted wall average in 5 of the 6 folds.

"1.66x" means that the typical room is predicted within a factor of 1.66 of CONTAM, either too high or too low. RMSE in log10 units is 0.41 for the model, 0.57 for the plume line and 0.70 for the distance line.

**Dangerous misses at the spot level, 1 kg/h generator** (8,108 of the 50,000 spots really put some room at 70 ppm or more):

| Method | Dangerous misses (really >= 70, called below 70) | False alarms (really < 70, called >= 70) |
|---|---|---|
| CPSC "20 feet" rule (>= 6.1 m = OK) | 400 (4.9 %) | 23,146 of 41,892 |
| Distance-only line | 8,108 (100 %) | 0 |
| Plume formula only | 7,683 (95 %) | 103 |
| XGBoost, raw prediction | 2,971 (37 %) | 951 |
| XGBoost 95th-percentile model | 267 (3.3 %) | 5,722 |
| **XGBoost + safety margin (x15 to x26, sized on the training houses)** | **6 (0.07 %)** | **20,753** |

![dangerous misses](dangerous_misses_vs_20ft.png)

**What this means.** The raw model is good at *ranking* spots and gives a sensible typical number. For the worst rooms, though, it **predicts too low**, and on its own it misses about a third of the dangerous spots. It must not be used for a warning without the safety margin. With the margin, it misses 6 dangerous spots out of 8,108. That is 67 times fewer than the 20 ft rule (400), and it also gives slightly fewer false alarms (20,753 against 23,146). The model with the margin catches more of the dangerous spots *and* raises fewer false alarms than the rule.

For the **0.15 kg/h** low-CO generator, only 259 spots reach 70 ppm, and all of them are closer than 20 ft. The 20 ft rule misses 0 of them but raises 30,595 false alarms. The model with its 0.15 kg/h margin (x12 to x19) misses 2 and raises 11,501 false alarms.

### The 20 ft rule on its own (spot level)

* Of the spots where some room reaches 70 ppm or more (1 kg/h), **400 of 8,108 (4.9 %) are beyond 20 ft**. Of the spots where some room reaches 9 ppm or more, 2,532 of 23,979 (10.6 %) are beyond 20 ft. At room level, 1,816 rooms at 70 ppm or more are beyond 20 ft.
* Of the 30,854 spots closer than 20 ft, **9,407 (30 %) keep every room below 9 ppm** with a 1 kg/h generator. With a 0.15 kg/h generator the figure is 22,167 (72 %). So the 20 ft rule gives a wrong answer in both directions. Wind direction, exhaust direction and which wall faces the generator matter a lot.
* These counts depend on how the sweep chose placements: distances from 0.9 to 20 m, spread evenly on a log scale, with random wind. They are not a survey of real-world generator use.

### Per held-out house (XGBoost, monotone, raw prediction)

| Held-out house | Rooms | Median error | 90 % within | Spearman | Rooms >= 70 missed | Spots >= 70 missed (raw) | Spots >= 70 missed, 20 ft rule |
|---|---|---|---|---|---|---|---|
| DH-A_(1) | 66,672 | 1.58x | 4.1x | 0.89 | 2,143 of 4,572 | 416 of 1,293 | 47 |
| DH-A_(2) | 83,330 | 1.68x | 4.7x | 0.86 | 2,048 of 3,702 | 402 of 1,077 | 42 |
| DH-B_(1) | 91,663 | 1.67x | 4.7x | 0.91 | 6,293 of 9,792 | 693 of 1,696 | 98 |
| DH-B_(2) | 125,010 | 1.63x | 4.1x | 0.88 | 3,641 of 5,964 | 666 of 1,336 | 91 |
| DH-C_(1) | 108,316 | 1.70x | 5.8x | 0.84 | 2,503 of 6,304 | 417 of 1,435 | 90 |
| MH-A_(1) | 58,338 | 1.67x | 4.8x | 0.87 | 2,266 of 4,409 | 377 of 1,271 | 32 |
| **All** | 533,329 | **1.66x** | **4.7x** | **0.87** | 18,894 of 34,743 | 2,971 of 8,108 | 400 |

With the safety margin, the per-house spot misses at 70 ppm (1 kg/h) total 6 over all 6 houses.

![predicted vs CONTAM](loho_pred_vs_contam.png)

## The safety margin

**How it is chosen without cheating.** Inside the 5 training houses, every house is predicted by a model that did not see it. We then find the smallest multiplier that lifts *all* of those training-house spots that really reach 70 ppm up to the line. That multiplier is then applied, unchanged, to the hidden 6th house. For the shipped model the same thing is done over all 6 houses.

**The margins in the shipped model** (`feature_order.json` → `safety_margin`):

| Used for | 1 kg/h generator | 0.15 kg/h generator |
|---|---|---|
| **Spot warning:** worst predicted room x multiplier >= 70 ppm? | **x18.4** | **x17.0** |
| Single-room warning (not recommended, see below) | x73 | x183 |

For generator sizes between these two, use the larger multiplier (x18.4). The margin is used **only** for the "could this reach the higher-risk line?" warning. The app should still show the unmultiplied prediction as the estimate.

**What the margin costs.** Each held-out house got the margin sized on the other 5 houses:

| Spot margin sized for... | Multiplier | Dangerous misses (1 kg/h) | False alarms | Spots called "lower" (< 9 ppm) |
|---|---|---|---|---|
| 0 misses in training houses (**chosen**) | x15 to x26 | **6 of 8,108** | 20,753 of 41,892 (50 %) | 8 % |
| at most 0.1 % misses | x11 to x16 | 12 | 17,307 (41 %) | 12 % |
| at most 0.5 % misses | x6 to x7 | 46 | 11,508 (27 %) | 23 % |
| at most 1 % misses | x5 | 95 | 9,333 (22 %) | 29 % |
| 20 ft rule, for comparison | - | 400 | 23,146 (55 %) | - |

The price of nearly zero misses is that half of the spots that really stay below 70 ppm also get the "higher" warning. Even then, the warning is a little more selective than the 20 ft rule and far less likely to miss a dangerous spot.

**Why not a per-room margin?** Making sure that *each individual room* of an unseen house is never under-called needs a multiplier of x54 to x136. That would flag 74 % of all rooms. A single room is much harder to predict than the worst room of the house, because CO that gets in through one room spreads to the others in ways that depend on the inside layout. We therefore recommend that the warning applies to the generator spot, using the worst room. The per-room numbers can still be shown as a ranking ("this bedroom gets the most CO").

**A 95th-percentile model instead of a margin?** We also trained a quantile model that aims at the 95th percentile instead of the middle. It misses 267 dangerous spots with 5,722 false alarms. That is better than the 20 ft rule on both counts, but it still misses too many to be the only warning.

## Monotonic constraints: worth it

We told XGBoost that **moving the generator further away can never raise the predicted CO**, and that more outdoor CO at the walls can never lower it. This applies to 3 distance features and 8 plume features, with everything else held fixed. Without these rules a tree model can produce odd results, such as "move it 1 m further and the bedroom gets worse". We checked the shipped model on 2,000 random rooms: it makes no such violations.

| | Monotone (shipped) | No constraints |
|---|---|---|
| RMSE (log10) | 0.408 | 0.397 |
| Median error | 1.66x | 1.60x |
| Spearman | 0.869 | 0.876 |
| Dangerous spot misses, raw (1 kg/h) | 2,971 | 3,094 |
| Dangerous room misses, raw (1 kg/h) | 18,894 | 19,635 |

The constraints cost about 3 % in RMSE (1.60x becomes 1.66x typical error), and they slightly *reduce* the number of dangerous misses. We kept them.

## Final model settings (the shipped `genspot_xgb.json`)

* **Target:** log10(peak ppm at 1 kg/h + 0.05). In the app: ppm = (10^output − 0.05) × generator kg/h.
* **Trees:** 377 trees, max depth 8, learning rate 0.03, min_child_weight 1, subsample 1.0, colsample_bytree 0.6, reg_lambda 3.0, tree_method hist, squared-error loss. The file is 10.7 MB as JSON.
* **Search:** a random search over 8 settings. Each was scored by leave-one-house-out over the training houses, on a random 120,000-row subset of whole placements, with early stopping. Tree depth was limited to 8 and the number of trees to 500 so the model fits on a phone. The same setting won in all 6 test folds: depth 8 with learning rate 0.03. Its tree count was 301 to 500 and hit the 500 cap in 3 folds, so a larger phone budget might gain a little accuracy.
* **Leave-one-house-out RMSE of the final settings:** 0.41 in log10, over all 533,329 rooms. On the training data the RMSE is 0.32. That gap is the honest cost of meeting a new house.
* **8-hour average model:** `genspot_xgb_mean.json` and `feature_order_mean.json`, trained the same way: 130 trees, depth 8. It is optional. The app's risk lines use the *peak*, and the average is harder to predict. In leave-one-house-out its median error is 1.81x (peak: 1.66x), its Spearman is 0.83 (peak: 0.87) and its RMSE is 0.46 log10 (peak: 0.41). Full tables are in `validation/mean/`.

## Earlier tables

* `rooms_draft` (the 1,000-placement sweep_001, no house copies), with the same code: median error 1.75x, Spearman 0.83, RMSE 0.43. The spot margin was x5 to x8 and missed 2 of 132 dangerous spots, against 7 for the 20 ft rule. See `validation/draft/`.
* The 50 times larger v2 table improved the typical error only a little (1.75x became 1.66x). That fits the idea that the real limit is **having only 6 different house layouts**, not the number of simulations.

## Limits: please read

1. **The model predicts too low for the worst rooms of a house it has not seen.** On its own it misses about half of the rooms at 70 ppm or more and about a third of such spots. The worst misses are rooms where little CO reaches their own walls but a lot reaches the house. CO gets in through another room, or rises to an upper floor, and spreads inside. The features cannot see interior doors, stairs or the leaks in each wall. The safety margin covers this, at the cost of many false alarms.
2. **Only 6 real house layouts.** The stretched and mirrored copies add variety in size but not new floor plans. The right multiplier changed from x15 to x26 depending on which house was held out. A seventh house, such as the user's own, could need more. Two-storey houses, basements and attached garages are only lightly covered. Generators bigger than 1 kg/h were not tested separately.
3. **The "truth" is a simulation, not a measurement.** CONTAM is NIST's validated tool, but our outdoor plume formula was tuned to a handful of NIST CFD cases. It does not reproduce every one of them; see `../validation/`. HVAC was off, indoor temperature was fixed at 20 °C, and house DH-B_(1) probably has a leakage typo in the NIST file, about 30 times too leaky. No real-house CO measurements were used.

## Files

| File | What it is |
|---|---|
| `genspot_xgb.json` | The trained model, in XGBoost's own JSON format. `export_coreml.py` turns it into Core ML. |
| `feature_order.json` | The 30 feature names in order, the target transform (`ppm_floor` 0.05, `log_base` 10), the hyperparameters, the monotone constraints and the safety multipliers. |
| `train.py` | Trains the shipped model: search, safety margin, final fit. Run `python train.py --table ../data/features/rooms_v2.parquet` (about 3 min on 4 cores). |
| `validate.py` | The leave-one-house-out test. It writes everything in `validation/` and both charts (about 20 min). |
| `genspot_common.py` | Shared code: loading, log transform, monotone rules, search, margin and metrics. |
| `validation/validation_tables.md` | All the tables, generated automatically, including 9 ppm misses and the 0.15 kg/h generator. |
| `validation/margin_tradeoff.csv` | Misses and false alarms for every margin choice. |
| `validation/validation_by_house.csv`, `loho_folds.json`, `validation_summary.json` | Raw numbers, the settings chosen in each test, and the margins. |
