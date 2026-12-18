"""Builds results.md / results.json from compare.py outputs."""
import sys, json, numpy as np, pandas as pd
OUT = sys.argv[1] if len(sys.argv) > 1 else '/tmp/plumecmp/out'
R = json.load(open(f'{OUT}/results_raw.json'))
SP = pd.read_parquet(f'{OUT}/spots_all_methods.parquet')
M4 = ['AI', 'P1', 'P2', 'P3']
NAME = {'AI': 'AI (XGBoost, 30 features)', 'P1': 'P1 best single plume feature, log-log line',
        'P2': 'P2 log-linear fit: 8 plume features + log distance + wind', 'P3': 'P3 raw plume (outdoor ppm at the room / house, no fit)'}
HOUSES = sorted(R['accuracy']['AI']['room_m0_central']['per_house'])
sh = lambda h: h.replace('_23.prj', '')
md = []; J = {'settings': R['settings'], 'checks': R['checks'], 'accuracy': {}, 'safety': {}, 'oracle_red_threshold_check': {}}

# ---------- accuracy tables
def acc_table(lab, title):
    md.extend([f'### {title}', '', '| method | n | median factor | p90 factor | RMSE log10 | median bias log10 | Spearman |', '|---|---|---|---|---|---|---|'])
    for M in M4:
        a = R['accuracy'][M][lab]['pooled']
        md.append(f"| {NAME[M]} | {a['n']} | x{a['median_factor']:.2f} | x{a['p90_factor']:.1f} | {a['rmse_log10']:.3f} | {a['bias_log10']:+.3f} | {a['spearman']:.3f} |")
    md.append('')
    md.extend([f'Per held-out house (median factor / Spearman):', '', '| house | ' + ' | '.join(M4) + ' |', '|---|' + '---|' * 4])
    for h in HOUSES:
        md.append(f'| {sh(h)} | ' + ' | '.join(f"x{R['accuracy'][M][lab]['per_house'][h]['median_factor']:.2f} / {R['accuracy'][M][lab]['per_house'][h]['spearman']:.3f}" for M in M4) + ' |')
    md.append('')
    J['accuracy'][lab] = {M: R['accuracy'][M][lab] for M in M4}

# ---------- safety tables
def pct(a, b): return f'{100*a/b:.1f}%' if b else '-'
def safety_table(key, pol):
    md.extend([f'#### {key.replace("|", ", ")} kg/h, {pol.replace("_", " ")}', '',
               '| method | m9 per fold (min-max) | GREEN on >=70 | GREEN on >=9 | GREEN on <9 (truly low found) | RED on >=70 | YELLOW on >=70 | RED false alarms on <9 |',
               '|---|---|---|---|---|---|---|---|'])
    for M in M4:
        s = R['safety'][M][key]; p = s[pol]['pooled']; m9 = [v['m9'] for v in s['m9_per_fold'].values()]
        md.append(f"| {M} | {min(m9):.1f}-{max(m9):.1f} | {p['green_ge70']} / {p['n_ge70']} | {p['green_ge9']} / {p['n_ge9']} | "
                  f"{p['green_lt9']} / {p['n_lt9']} ({pct(p['green_lt9'], p['n_lt9'])}) | {p['red_ge70']} ({pct(p['red_ge70'], p['n_ge70'])}) | "
                  f"{p['yellow_ge70']} | {p['red_lt9']} ({pct(p['red_lt9'], p['n_lt9'])}) |")
    md.append('')

def safety_per_house(key, pol):
    md.extend([f'Per held-out house, {key.replace("|", ", ")} kg/h, {pol.replace("_", " ")} (GREEN on <9 / GREEN on >=9 / RED on >=70 of n>=70 / RED on <9):', '',
               '| house | ' + ' | '.join(M4) + ' |', '|---|' + '---|' * 4])
    for h in HOUSES:
        cells = []
        for M in M4:
            p = R['safety'][M][key][pol]['per_house'][h]
            cells.append(f"{p['green_lt9']} / {p['green_ge9']} / {p['red_ge70']} of {p['n_ge70']} / {p['red_lt9']}")
        md.append(f'| {sh(h)} | ' + ' | '.join(cells) + ' |')
    md.append('')

# ---------- oracle threshold check (ranking only; tuned on the test spots, so it favours the baselines)
def oracle(q):
    out = {}
    s0 = SP[SP.merge_id == 0]
    ai = s0[s0.method == 'AI']; t = ai.truth.to_numpy() * q
    near = ai.distance_m.to_numpy() < R['settings']['red_distance_m']
    ai_fa = int(((ai.pred.to_numpy() * q >= 9) | near)[t < 9].sum())
    for M in M4:
        s = s0[s0.method == M]; assert (s.case_id.to_numpy() == ai.case_id.to_numpy()).all()
        p = s.pred.to_numpy() * q; p = np.where(near, np.inf, p)
        low = np.sort(p[t < 9])[::-1]
        thr = low[ai_fa] if ai_fa < len(low) else -np.inf      # red if p > thr: exactly ai_fa false alarms (ties aside)
        red = p > thr
        out[M] = dict(false_alarms_lt9=int(red[t < 9].sum()), red_ge70=int(red[t >= 70].sum()), n_ge70=int((t >= 70).sum()),
                      red_ge9=int(red[t >= 9].sum()), n_ge9=int((t >= 9).sum()))
    return out

md += ['# AI vs plume formula only: GenSpot round 3 (rooms_v4, model 3.0), nested leave-one-house-out', '',
       'Scripts: `scripts/compare.py` (fits + predictions + metrics), `scripts/report.py` (this file), `scripts/common.py` (unchanged copy of `revalidation_dec17/blind/src/common.py`). '
       'AI predictions come from the 21 cached blind-revalidation models (6 outer + 15 pair); they reproduce the saved `blind/spot_predictions.parquet` exactly '
       f"(max relative difference {R['checks']['AI_spot_pred_max_rel_diff_vs_saved']:.1g}; AI levels identical to the saved ones on every spot >= 0.9144 m).", '',
       '## Set-up', '',
       '* Truth: NIST CONTAM runs of 6 base houses (all variants and merges), per-room 8 h peak CO at 1 kg/h. Accuracy is scored against the **central** label (what every method is fitted to); the safety side against the **upper** label of the worst room, as in `blind/`.',
       '* Every method is refitted per fold on the 5 training houses only (all merge ids, central label, log10(ppm + 0.05)), and scored on the held-out house. The margin m9 is sized inside the training houses only, from inner leave-one-out predictions (fit on 4, predict the 5th, merge_id 0 spots), exactly as `blind/src/run.py`.',
       f"* **P1**: one line log10(y + 0.05) = a + b log10(f + 0.05), the feature f chosen per fold by training RMSE among the 8 plume features. It picked `f_plume_house_windward_ppm` in all 6 outer folds.",
       '* **P2**: ordinary least squares on log10(f + 0.05) of all 8 plume features + log10(distance) + wind speed. Still a fitted formula, no trees.',
       '* **P3**: no fitting. Room prediction = `f_plume_room_max_ppm`, so the spot prediction is the highest outdoor plume ppm at any room = the house maximum. Units: both are ppm at 1 kg/h, but P3 is the **outdoor** air at the walls and open windows while the truth is the **indoor** room peak. Indoor CO is never above the outdoor CO (sweep check), so P3 is an upper-side estimate; the m9 procedure can then come out below 1 (it did: 4.7-11.8, against 47-139 for the AI). Note `f_plume_room_max_ppm` is below the room truth in 32% of rooms, because CO also reaches a room through other rooms.',
       '* Rule, same for all methods: RED if distance < 0.9144 m or worst-room prediction x q >= 9 ppm; GREEN if not RED, distance >= 6.1 m, worst x q x m9 < 9, wind <= 10 m/s and the spot is not blocked by the range policy (the same `blocked` flag from `blind/` for every method, because it depends only on the inputs); else YELLOW. Counted on merge_id 0 spots (50,000), truth = worst room upper label x q.',
       '* m9: alpha = 0.001 (allowed misses = floor(0.001 n) in the inner calibration set) and alpha = 0 (zero inner misses). At 0.15 kg/h the inner set has < 1,000 spots, so both alphas are the same there.', '']

md += ['## 1. Accuracy (the number and the ranking)', '']
acc_table('room_m0_central', 'Rooms, merge_id 0 (rooms as CONTAM has them), vs central truth')
acc_table('room_all_central', 'Rooms, all merge ids, vs central truth')
acc_table('spot_m0_central', 'Spots (worst room), merge_id 0, vs central worst room')
acc_table('spot_m0_upper', 'Spots (worst room), merge_id 0, vs upper worst room (the safety truth)')

md += ['## 2. Safety side: the three-level answer', '']
for key in ('alpha=0.001|q=1.0', 'alpha=0.001|q=0.15', 'alpha=0.0|q=1.0'):
    for pol in ('with_range_policy', 'no_range_policy'):
        safety_table(key, pol)
md += ['(alpha = 0 at 0.15 kg/h is identical to alpha = 0.001: zero misses allowed in both.)', '']
safety_per_house('alpha=0.001|q=1.0', 'with_range_policy')
safety_per_house('alpha=0.001|q=0.15', 'with_range_policy')
for key in R['safety']['AI']:
    J['safety'][key] = {M: R['safety'][M][key] for M in M4}

md += ['## 3. Ranking-only check for RED (oracle threshold, favours the baselines)', '',
       'The RED line uses the plain prediction, so a baseline that is biased low at the worst room is penalised for its bias, not only its ranking. '
       'Here each method gets its own RED threshold chosen **on the test spots** so that it raises exactly as many false REDs on < 9 ppm spots as the AI does (merge_id 0, distance < 0.9144 m always RED). '
       'This is not a valid rule (tuned on the answers); it only asks which method ranks dangerous spots better.', '']
for q in (1.0, 0.15):
    o = oracle(q); J['oracle_red_threshold_check'][str(q)] = o
    md += [f'q = {q} kg/h:', '', '| method | false REDs on <9 (fixed) | RED on >=70 | RED on >=9 |', '|---|---|---|---|']
    for M in M4:
        v = o[M]; md.append(f"| {M} | {v['false_alarms_lt9']} | {v['red_ge70']} / {v['n_ge70']} ({pct(v['red_ge70'], v['n_ge70'])}) | {v['red_ge9']} / {v['n_ge9']} ({pct(v['red_ge9'], v['n_ge9'])}) |")
    md.append('')

md += ['## Fit details', '', '| fold (held out) | P1 feature | P1 slope | P2 train RMSE log10 |', '|---|---|---|---|']
for h, fi in R['fit_info']['outer'].items():
    md.append(f"| {sh(h)} | {fi['P1_feature']} | {fi['P1_coef'][1]:.3f} | {fi['P2_train_rmse']:.3f} |")
J['fit_info_outer'] = R['fit_info']['outer']
open(f'{OUT}/tables.md', 'w').write('\n'.join(md) + '\n')
json.dump(J, open(f'{OUT}/results.json', 'w'), indent=1, default=float)
print('\n'.join(md))
