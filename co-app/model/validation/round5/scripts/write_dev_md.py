"""DEV.md: development results of the 4 pre-registered designs vs the 3.0 baseline (written before AH-B is scored)."""
import json, time
R = json.load(open('/tmp/r5/out/dev_results.json')); SEL = json.load(open('/tmp/r5/out/design_selection.json'))
md = ['# Round 5 development check (nested leave-one-family-out; AH-B never loaded)', '',
      f'Written {time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime())} UTC, after all 4 pre-registered designs were run and BEFORE AH-B was scored.', '',
      'Rule = app rule, red k = 3 (RED if d < 0.9144 m or worst x q x 3 >= 9; GREEN if d >= 6.1 m, worst x q x m9 < 9, wind <= 10,',
      'not range-blocked; m9 at 3 kg/h = the larger of the two). Merge 0 (rooms as CONTAM has them), upper truth.',
      '3.0 baseline: detached families = 3.0 recipe in a nested leave-one-family-out over the 4 detached families (round-4',
      '"without townhouse rows"); AH-A, AH-C = shipped 3.0 (v4-rule features, shipped m9 67.774 / 132.271) on the same new spots.', '',
      '## Pre-registered criteria per design', '',
      '| design | q kg/h | (a) green >= 70 (merge 0 / all merges) | (b) detached >= 70 shown yellow: 5.0 vs 3.0 (+tol) | (c) green >= 9: 5.0 vs 3.0 (+2) | pass |',
      '|---|---|---|---|---|---|']
for n in ['D1', 'D2', 'D1w', 'D2w']:
    c = R[n]['criteria']
    for q in ['0.15', '1.0', '3.0']:
        v = c[q]
        md.append(f"| {n} | {float(q):g} | {v['a_green70_merge0']} / {v['a_green70_all']} | {100*v['b_yellow70_share_5']:.2f} % vs {100*v['b_yellow70_share_3']:.2f} % (+{100*v['b_tol']:.2f}) | "
                  f"{v['c_green9_5']} vs {v['c_green9_3']} | {'yes' if v['a_pass'] and v['b_pass'] and v['c_pass'] else '**no**'} |")
md += ['', 'D1 = 30 features with the v5 rule (shared walls not outside walls), townhouse weight 1; D2 = D1 + f_house_shared_wall_len_m;',
       'D1w / D2w = the same with townhouse rows weighted 0.25 (stage 2, run because no stage-1 design passed).', '',
       f"**Outcome:** no design passes all development criteria (every design fails (c) at 1 kg/h: 5-6 green spots >= 9 ppm vs 3.0's 2, allowed 4). "
       "By the pre-registered rule **no 5.0 candidate ships**; AH-B is scored once with D2 (weight 1) for the record.", '',
       '## Fold m9 (1 / 0.15 kg/h)', '', '| design | ' + ' | '.join(['AH-A', 'AH-C', 'DH-A', 'DH-B', 'DH-C', 'MH-A']) + ' |', '|---|' + '---|' * 6]
B = json.load(open('/tmp/r5/out/lofo_base30det_info.json'))
md.append('| 3.0 baseline | 67.77 / 132.27 (shipped) | 67.77 / 132.27 (shipped) | ' + ' | '.join(f"{B['folds'][f]['m9']['1.0']['m9']:.1f} / {B['folds'][f]['m9']['0.15']['m9']:.1f}" for f in ['DH-A', 'DH-B', 'DH-C', 'MH-A']) + ' |')
for n in ['D1', 'D2', 'D1w', 'D2w']:
    F = R[n]['fold_info']['folds']
    md.append(f'| {n} | ' + ' | '.join(f"{F[f]['m9']['1.0']['m9']:.1f} / {F[f]['m9']['0.15']['m9']:.1f}" for f in ['AH-A', 'AH-C', 'DH-A', 'DH-B', 'DH-C', 'MH-A']) + ' |')
md += ['', '## Per family, 1 kg/h (merge 0): >= 70 ppm shown yellow / green >= 9 ppm / green share of < 9 ppm spots', '',
       '| family | 3.0 | D1 | D2 | D1w | D2w |', '|---|---|---|---|---|---|']
def cell(s, f):
    d = s['merge0']['1.0']['fam_' + f]
    return f"{d['yellow70']} of {d['n70']} / {d['green9']} / {100*d['green_lt9']/max(d['n_lt9'],1):.1f} %"
for f in ['DH-A', 'DH-B', 'DH-C', 'MH-A', 'AH-A', 'AH-C']:
    md.append(f'| {f} | ' + cell(R['baseline_3.0'], f) + ' | ' + ' | '.join(cell(R[n]['summary'], f) for n in ['D1', 'D2', 'D1w', 'D2w']) + ' |')
md += ['', '## Accuracy, 1 kg/h, merge 0 (rooms: central truth; spots: worst room, upper truth): median / p90 error factor, Spearman', '',
       '| family | 3.0 rooms | D2 rooms | 3.0 spots | D2 spots |', '|---|---|---|---|---|']
A = R['D2']['summary']['accuracy']
for f in ['ALL', 'DH-A', 'DH-B', 'DH-C', 'MH-A', 'AH-A', 'AH-C']:
    a = A[f]
    md.append(f"| {f} | x{a['3_rooms_central']['median_factor']:.2f} / x{a['3_rooms_central']['p90_factor']:.1f}, {a['3_rooms_central']['spearman']:.3f} | "
              f"x{a['5_rooms_central']['median_factor']:.2f} / x{a['5_rooms_central']['p90_factor']:.1f}, {a['5_rooms_central']['spearman']:.3f} | "
              f"x{a['3_spots_upper']['median_factor']:.2f} / x{a['3_spots_upper']['p90_factor']:.1f}, {a['3_spots_upper']['spearman']:.3f} | "
              f"x{a['5_spots_upper']['median_factor']:.2f} / x{a['5_spots_upper']['p90_factor']:.1f}, {a['5_spots_upper']['spearman']:.3f} |")
md += ['', '## Tables (record design D2 vs 3.0 baseline)', '', open('/tmp/r5/out/TABLES_dev.md').read()]
open('/tmp/r5/out/DEV.md', 'w').write('\n'.join(md) + '\n'); print('\n'.join(md[:60]))
