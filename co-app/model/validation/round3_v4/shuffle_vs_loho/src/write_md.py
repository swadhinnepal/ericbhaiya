import json
R = json.load(open('/tmp/shuffle/out/results.json')); S = R['schemes']; X = R['cross_m9_on_LOHO_predictions']
o = []; w = o.append
w('# Shuffled split vs leave-one-house-out (LOHO): how much does a naive split flatter GenSpot\'s CO model?\n')
w('Run 17 Dec 2026 by an AI agent (Claude). Recipe: model/feature_order.json (central target y_peak_ppm, log10(ppm+0.05), 377 trees, same hyperparameters and monotone constraints, nthread 4, seed 0). Data: data/features/rooms_v4.parquet, 1,152,807 room rows, 190,204 spots (case_id x merge_id), 50,000 merge-0 spots, 6 base houses. 1 kg/h only.\n')
w('## What the docs claim\n')
w('- docs/TRAINING_WALKTHROUGH.md, Q2 "Why leave-one-house-out instead of a random 80/20 split?": says a random split puts copies of the test house in training, "so the model recognises it and the score looks too good".')
w('- docs/JUDGE_QA.md, Q7: same argument (a random split puts copies of the test house into training and the model recognises it).')
w('- No video script file was found in co-app/ (top level, docs/, obsidian/); the claim above is the one the video repeats. Neither doc gives a number: until now the random split was never run.\n')
w('## Schemes (all: 5 or 6 outer folds, every row predicted by a model that never trained on it)\n')
w('- **A shuffled rows**: rows randomly in 5 folds, ignoring case and house (merged versions of one case and variants of one house land on both sides).')
w('- **B shuffled cases**: 5 folds by case_id (all merge versions of a case together); houses mixed.')
w('- **C LOHO**: 6 folds by base_house. Uses the blind rebuild\'s cached models; predictions match blind/spot_predictions.parquet exactly (max |diff| 0 in log10 over 190,204 spots).')
w('- Margin m9 sized inside the training part only: A/B use 10 pair models (trained on 3 of 5 folds) predicting the other training folds, same construction as the blind 15 pair models; C uses the blind inner-LOHO m9. Same sizing rule as blind: at most 0.1 % of spots >= 6.1 m with upper truth >= 9 ppm left below 9 after x m9.')
w('- Rule: RED if distance < 0.9144 m or worst predicted room >= 9 ppm; GREEN if distance >= 6.1 m and worst x m9 < 9 and wind <= 10 m/s; else YELLOW. **Range policy skipped in all three schemes** (so C\'s green counts differ slightly from the shipped validation, which applies it). Safety truth: y_peak_ppm_upper, merge_id 0 spots.\n')
w('## 1. Accuracy (central truth)\n')
w('| scheme | room RMSE log10 | room median factor | room p90 factor | room Spearman | spot Spearman | spot median factor |')
w('|---|---|---|---|---|---|---|')
for k, v in S.items():
    w(f"| {v['name']} | {v['room']['rmse_log10']:.3f} | x{v['room']['median_factor']:.2f} | x{v['room']['p90_factor']:.2f} | {v['room']['spearman']:.3f} | {v['spot']['spearman']:.3f} | x{v['spot']['median_factor']:.2f} |")
w('\nRooms = all 1,152,807 rows (all merge levels). Spots = 190,204 (case, merge) worst rooms. Factor = 10^|log10(pred+0.05) - log10(truth+0.05)|.\n')
w('### Error vs truth level (rooms; median factor / p90 factor / median pred:truth)\n')
w('| scheme | truth < 9 ppm | 9-70 ppm | >= 70 ppm |'); w('|---|---|---|---|')
for k, v in S.items():
    b = v['room_by_truth_band']
    w(f"| {v['name']} | " + ' | '.join(f"x{b[t]['median_factor']:.2f} / x{b[t]['p90_factor']:.1f} / {b[t]['median_bias_factor']:.2f}" for t in ('<9', '9-70', '>=70')) + ' |')
w('\n### By house (room RMSE log10 / room p90 factor / room Spearman ; spot median factor)\n')
hs = list(S['C']['by_house'])
w('| house | ' + ' | '.join(S[k]['name'] for k in S) + ' |'); w('|---|---|---|---|')
for H in hs:
    w(f'| {H.replace("_23.prj", "")} | ' + ' | '.join(
        f"{S[k]['by_house'][H]['room']['rmse_log10']:.3f} / x{S[k]['by_house'][H]['room']['p90_factor']:.1f} / {S[k]['by_house'][H]['room']['spearman']:.3f} ; x{S[k]['by_house'][H]['spot']['median_factor']:.2f}" for k in S) + ' |')
w('\n## 2. Margin each scheme says is needed\n')
w('| scheme | m9 per outer fold (sized inside training only) | m9 from the scheme\'s own pooled out-of-fold predictions |'); w('|---|---|---|')
for k, v in S.items():
    w(f"| {v['name']} | " + ', '.join(f'{m:.1f}' for m in v['m9_per_fold'].values()) + f" | {v['m9_pooled_oof']['m9']:.1f} |")
w('\nShipping app m9 at 1 kg/h: 67.774 (from the round-3 LOHO).\n')
w('## 3. Safety, each scheme scored on its own test folds (merge-0 spots, upper truth, 1 kg/h)\n')
w('| scheme | GREEN | RED | YELLOW | GREEN with truth >= 70 | GREEN with truth >= 9 | GREEN with truth < 9 (share of all < 9) |'); w('|---|---|---|---|---|---|---|')
for k, v in S.items():
    s = v['safety_nested']
    w(f"| {v['name']} | {s['n_green']} | {s['n_red']} | {s['n_yellow']} | {s['green_truth_ge70']} | {s['green_truth_ge9']} | {s['green_truth_lt9']} ({100*s['green_share_of_lt9']:.1f} %) |")
s = S['C']['safety_nested']
w(f"\nOf 50,000 spots: {s['n_truth_ge70']} have upper truth >= 70 ppm, {s['n_truth_ge9']} >= 9 ppm, {s['n_truth_lt9']} < 9 ppm. 2,967 spots are >= 6.1 m away with truth >= 9 (the only ones that can become wrong GREENs); 0.1 % of that is about 3.\n")
w('## 4. Key test: a shuffled-split-sized margin applied to houses the model never saw (LOHO predictions)\n')
w('| m9 used on LOHO predictions | m9 | GREEN | GREEN with truth >= 70 | GREEN with truth >= 9 (rate of 2,967) | GREEN with truth < 9 |'); w('|---|---|---|---|---|---|')
lab = {'A_pooled_oof': 'A shuffled rows, pooled', 'A_median_fold': 'A shuffled rows, median fold', 'A_max_fold': 'A shuffled rows, largest fold',
       'B_pooled_oof': 'B shuffled cases, pooled', 'B_median_fold': 'B shuffled cases, median fold', 'B_max_fold': 'B shuffled cases, largest fold',
       'C_pooled_oof': 'C LOHO, pooled', 'C_median_fold': 'C LOHO, median fold', 'C_max_fold': 'C LOHO, largest fold',
       'shipping_67.774': 'shipping app value', 'LOHO_per_fold_nested': 'C LOHO, nested per fold (honest)'}
for k, n in lab.items():
    v = X[k]; m = v['m9'] if isinstance(v['m9'], str) else f"{v['m9']:.1f}"
    w(f"| {n} | {m} | {v['n_green']} | {v['green_truth_ge70']} | {v['green_truth_ge9']} ({100*v['green_truth_ge9']/2967:.2f} %) | {v['green_truth_lt9']} |")
a = X['A_pooled_oof']
w('\nWrong GREENs with the A-sized margin, by house: ' + ', '.join(f"{h.replace('_23.prj','')} {n}" for h, n in a['by_house_green_ge9'].items()) + '. Worst one: ' +
  f"{a['worst_misses'][0]['base_house'].replace('_23.prj','')}, {a['worst_misses'][0]['distance_m']:.1f} m, upper truth {a['worst_misses'][0]['truth']:.1f} ppm, predicted {a['worst_misses'][0]['pred']:.2f} ppm. All 9 are 9-25 ppm; none >= 70.\n")
w('## Verdict\n')
w('The video\'s story is supported in direction but the effect is modest: a shuffled row split makes the model look about 10 % more accurate (RMSE 0.506 vs 0.569 log10, typical error x1.76 vs x1.88, Spearman 0.894 vs 0.867) and, more importantly, says a safety margin of about x41 is enough (and on its own shuffled test that margin looks fine: 1 wrong green), when hidden houses need about x68-72 (app ships x67.8; pooled LOHO x72.3). '
  'Using that shuffled-split margin on houses the model never trained on calls 9 spots that reach 9 ppm "Lower risk" instead of 3 (0.30 % vs the 0.10 % target, out of 2,967 at-risk spots >= 20 ft), none of them >= 70 ppm; a split that keeps each case together (B) recovers most of the gap (m9 66, 3 wrong greens), so most of the leak comes from merged copies of the same simulation, not only from the house. '
  'The shuffled split also hides which house is hardest: MH-A has the best spot median error of the six under a random split (x1.59, room p90 x7.5) but is the worst house when hidden (room p90 x14.8, Spearman 0.83).\n')
w('### Wording the video can honestly use\n')
w('> "We also tried a normal random split. It made the model look a little better than it is: typical error x1.8 instead of x1.9, and it said a safety margin of about x41 was enough. When we hide a whole house, the margin has to be about x68, the one the app uses. Using the smaller margin on hidden houses let 9 spots that reach 9 ppm be called Lower risk instead of 3, out of almost 3,000, none above 70 ppm. That is why we test by hiding a whole house."\n')
w('Do not say the random split was "much" better or that it would have been dangerous at 70 ppm: the accuracy gap is about 10 % and no >= 70 ppm spot turned green under any margin tested. These are still development numbers on the same 6 houses (see JUDGE_QA Q6).\n')
w('## Caveats\n')
w('- One random seed per split (fold assignment seed 20261217); no repeats, so fold-to-fold spread (A m9 39-54, B 45-61, C 48-93) is the only uncertainty shown.')
w('- Range policy skipped everywhere; the shipped rule also blocks GREEN for out-of-range inputs, which would remove some greens in C (and B/A) but was not applied.')
w('- Under A a spot\'s rooms are predicted by different fold models; the spot uses the largest m9 of those folds. For A inner sizing, inner spots use only the training-part rooms.')
w('- 1 kg/h only; 0.15 kg/h not run.\n')
w('## Files\n')
w('- src/common.py, src/run_split.py (A, B), src/run_loho.py (C, reuses blind cached models and checks them), src/report.py, src/write_md.py')
w('- results.json (all numbers), A_info.json / B_info.json / C_info.json (per-fold m9), A/B/C_room_oof.parquet (per-room out-of-fold predictions), logs')
open('/tmp/shuffle/out/results.md', 'w').write('\n'.join(o) + '\n')
