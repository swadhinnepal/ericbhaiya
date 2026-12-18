# Year built "Not sure": which leak factor gives the most indoor CO? (Dec 17 2026)

**Recommendation: "Not sure" should use the Before 1960 leak factor (1.8).**

The year-built picker (`ios/GenSpot/Model/Inputs.swift`, `YearBuilt.leakFactor`) sets one model input, `f_leak_factor`
(`RoomFeatures.swift`, feature 18): Before 1960 = 1.8, 1960-1980 = 1.4, 1980-2000 = 1.0 (today's default), After 2000 = 0.7.
Nothing else the model sees depends on it. (The app's no-model placeholder map also multiplies by it, and there 1.8 is
simply the largest.)

Script: `scripts/leak_probe.py` (`/home/user/pv/bin/python -I scripts/leak_probe.py`, ~2 min). Output: `leak_probe.json`.
Sample: 6,000 unmerged spots (1,000 random spots per house, seed 0; 64,000 rooms). For each spot, every room's leak factor
is set to each value, everything else kept, and the worst room is predicted at 1 kg/h by
(a) the **shipped model** (`genspot_xgb.json` = GenSpotCO.mlmodel) and
(b) each spot's **leave-one-house-out model** (never saw that house; same settings).

## Results (worst room, ppm at 1 kg/h)

| leak factor | highest of the 4 (all spots) | highest (spots red at 3 kg/h) | p50 | p90 | p99 | vs 1.0: p10 / median / p90 | red at 3 kg/h | could be green at 3 kg/h* |
|---|---|---|---|---|---|---|---|---|
| **1.8 Before 1960** | **67 %** | **81 %** | 2.69 | **95.1** | **417** | 0.95 / 1.06 / 1.21 | **48.4 %** | **8.90 %** |
| 1.4 1960-1980 | 13 % | 9 % | 2.62 | 90.2 | 398 | 0.98 / 1.04 / 1.11 | 47.9 % | 8.90 % |
| 1.0 1980-2000 (default) | 4 % | 4 % | 2.49 | 85.8 | 384 | 1 | 47.2 % | 9.12 % |
| 0.7 After 2000 | 16 % | 5 % | 2.35 | 79.2 | 372 | 0.88 / 0.96 / 1.04 | 46.2 % | 9.03 % |

Shipped model. *worst x 3 x 132.271 < 9, ignoring the distance and range gates. Ties counted for each tied value (3.4 % of spots).

Leave-one-house-out models agree: 1.8 is highest for 65 % of spots (79 % of red spots); p90 105 / 99 / 90 / 85 ppm and
p99 422 / 398 / 387 / 396 ppm for 1.8 / 1.4 / 1.0 / 0.7.

- **1.8 gives the highest prediction most often and the highest p90 and p99**, in both models. It is the most cautious choice.
- The effect is modest: going from 1.0 to 1.8 raises the typical worst room by about 6 % (p90 of spots +21 %), and red at
  3 kg/h from 47.2 % to 48.4 % of spots. The leak factor matters much less to the model than distance and wind.
- The model is not perfectly monotone in this input (it has no constraint on it): for 16 % of spots 0.7 is the highest,
  mostly spots with very low CO. Among spots that are red at 3 kg/h, 1.8 is more than 10 % below the highest value for only 2.5 %.
- **Training range:** `f_leak_factor` runs 0.600-2.000 in rooms_v4 (spread fairly evenly; median 1.30). All four app values
  (0.7-1.8) are inside it, so none of them triggers the range policy. (The policy blocks Lower only above 2.0.)
- A sweep over the whole training range (0.6-2.0, shipped model) keeps rising to 2.0 (median x1.08 vs 1.0, p90 100 ppm),
  but 2.0 sits on the edge of the training data and is not one of the picker's values. 1.8 is the most cautious value the picker already uses.

## Caveats
- This is the model's response, not a CONTAM re-run: it says what the app will predict, not what CONTAM would say for a leakier house.
- Physically, a leakier envelope is expected to let more outdoor CO in, so 1.8 should also be the cautious choice there (not checked with new CONTAM runs here).
