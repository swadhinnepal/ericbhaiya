# Round 3 (training table `rooms_v4`, model 3.0): what is in this folder

Start with `../../RESULTS.md`. Everything below comes from nested leave-one-house-out tests: a house and ALL its
variants and merged versions are hidden together, and m70/m9 are sized only on the 5 training houses.

| File | What it is |
|---|---|
| `round3_tables.md`, `round3_results.json` | App rule vs CONTAM vs the 20 ft rule. Both truths, both generator sizes, rooms as CONTAM has them and every merged version, with and without the range policy. Split by rooms visible, house size, wind and merge kind; per held-out house; accuracy. |
| `range_policy.json`, `range_policy_table.md` | Per feature and side: does out of range block LOWER? With reasons, min/max and the tolerance. The same block is in `model/feature_order.json` and the `.mlmodel`. |
| `range_probes.md` | The evidence for the policy: CONTAM probes (v4 and v3 physics), the merge probe, and leave-one-house-out checks. |
| `probes_v4phys_v4model.*`, `probes_v3phys_v3model.*` | Full probe tables. Each probe takes 300 situations and moves one input past its boundary. |
| `merge_probe_v3.json` | v3 model on NIST rooms vs rooms merged in pairs vs one room per floor (3,000 spots), with and without `f_house_n_rooms`. |
| `ablation_n_rooms.md`, `eval_v4_ablation.json`, `eval_v3_ablation.json` | Does the model need `f_house_n_rooms`? Verdict: keep. |
| `eval_v3_range_policy.json` | Round-2 (v3) test re-scored with the range policy and with the old any-feature block. |
| `hp_v4.json` | Brief hyperparameter check on v4. Kept the round-1 settings. |
| `demo_house_v4.json`, `demo_house_v3_before.json`, `demo_like_loho.json` | The app's demo house through the app path with the v4 and v3 models, and the leave-one-house-out spots that look like it. |
| `APP_DECISION_RULE_swift.md` | Exactly what CoreMLPredictor must do in round 3, with Swift. |
| `predictions/v4_xgb_nested.parquet` | Leave-one-house-out predictions, one row per room row of `rooms_v4` in table order. Columns: `outer` (model without that house), `wo_<house>` (pair models). log10(ppm + 0.05) at 1 kg/h. |
| `predictions/v4_spots.parquet` | One row per spot (key = merge_id\|case_id): truths, predictions, groups, and the app's answers with and without the policy. |
| `scripts/` | The probe scripts (CONTAM runs: `probe_physics_v4.py`, `probe_physics.py`; merge: `probe_merge.py`), their analysis scripts, and `demo_like.py`. The model scripts are in `model/`. |
