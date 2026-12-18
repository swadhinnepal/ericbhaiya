# Does the model need `f_house_n_rooms`? (round 3 ablation)

**Why we asked.** A phone scan can merge or split rooms, so the room count is the feature most likely to be
wrong in the app. If the model does just as well without it, dropping it would remove one fragile input. It
would also change the Swift port (29 inputs instead of 30).

**How we tested it.** For each table, we ran the same nested leave-one-house-out test twice: once with all 30
features and once without `f_house_n_rooms`. Both runs used the same settings, the same app rule, and alpha
0.001 against the upper truth. On v3 we also tried dropping all 4 house-geometry features (room count,
volume, height, outside wall).

**v3 (round-2 table, 50,000 spots):**

| Features | median error | 9 in 10 within | Spearman rooms / spots | 1 kg/h: >= 70 not Higher / false Higher / Lower / Lower but >= 9 | 0.15 kg/h: same four |
|---|---|---|---|---|---|
| all 30 (shipped) | x1.980 | x8.84 | 0.855 / 0.899 | 11 / 25,000 / 6,252 / 3 | 4 / 15,738 / 14,271 / 1 |
| without `f_house_n_rooms` | x1.964 | x8.74 | 0.856 / 0.900 | 11 / 25,248 / 6,212 / 4 | 2 / 15,979 / 14,372 / 1 |
| without the 4 house-geometry features | x1.966 | x9.17 | 0.848 / 0.902 | 11 / 25,003 / 6,295 / 3 | 5 / 16,018 / 14,053 / 1 |

**v4 (round-3 table, every version of the room list, 190,204 spots):**

| Features | median error | 9 in 10 within | Spearman rooms / spots | 1 kg/h: >= 70 not Higher / false Higher / Lower / Lower but >= 9 | with range policy: Lower / Lower but >= 9 | 0.15 kg/h: >= 70 not Higher / Lower / Lower but >= 9 | with range policy: Lower / Lower but >= 9 |
|---|---|---|---|---|---|---|---|
| all 30 (shipped) | x1.938 | x8.98 | 0.867 / 0.901 | 39 / 92,409 / 26,607 / 16 | 19,625 / 7 | 11 / 35,264 / 4 | 25,350 / 0 |
| without `f_house_n_rooms` | x1.938 | x8.99 | 0.867 / 0.901 | 35 / 92,224 / 26,064 / 15 | 20,343 / 7 | 8 / 35,044 / 4 | 26,743 / 0 |

In both runs, none of the ">= 70 not Higher" spots was answered Lower: they were all Can't tell.

The merge probe (`range_probes.md`) also asked whether the room count is what makes merged scans fragile.
It is not. With one room per floor, the v3 model's predicted worst room fell x0.68 (median) both with and
without the feature.

**Verdict: keep `f_house_n_rooms`.** Dropping it made no measurable difference to accuracy, misses or wrong
Lower calls on either table. The small differences go both ways and are within run-to-run noise. Without
clear evidence there is no reason to change the Swift port.

The one visible effect is with the range policy. Without the feature there is nothing to range-check, so the
fold test blocks fewer spots: 20,343 Lower instead of 19,625, with the same 7 wrong. That comes from one
house, DH-B_(2), which has more rooms (15) than the other five (at most 13). It is not a gain in the model.

Cost of keeping it: a scan with more than 15 rooms gets Can't tell instead of Lower. That is the policy's
"above max" side for this feature, which we kept because in v3 all 3 wrong Lowers at 1 kg/h came from the
house with more rooms than any training house. The app team should check how many rooms real scans produce.

Files: `eval_v4_ablation.json`, `eval_v3_ablation.json`. Predictions: `/tmp/v4work/cache/` (not copied: 45 MB
each).
