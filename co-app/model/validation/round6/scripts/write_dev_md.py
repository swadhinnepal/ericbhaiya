"""DEV.md for round 6 (written before AH-B is scored)."""
import json, time
R = json.load(open('/tmp/r6/out/dev_results.json')); c = R['D1s']['criteria']; F = R['D1s']['fold_info']['folds']
R5 = json.load(open('/tmp/r5/out/lofo_D1_info.json'))['folds']; B = json.load(open('/tmp/r5/out/lofo_base30det_info.json'))['folds']
md = ['# Round 6 development check: D1s (round-5 D1 models + stratified m9), nested leave-one-family-out; AH-B never loaded', '',
      f'Written {time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime())} UTC, after the single pre-registered design was run and BEFORE AH-B was scored.', '',
      'Re-use check: pair model (train AH-C, DH-A, DH-C, MH-A) refitted from scratch = round-5 cached model (max |diff| 0.0 log10 on 854,360 rows).',
      "Pooled (round-5 way) fold m9 recomputed from the re-used models = round 5's D1 values exactly.", '',
      '## Pre-registered criteria (development)', '',
      '| q kg/h | (a) green >= 70 (merge 0 / all merges) | (b) detached >= 70 shown yellow: 5.1 vs 3.0 (+tol) | (c) green >= 9: 5.1 vs 3.0 (limit 3.0 + 2) | pass |', '|---|---|---|---|---|']
for q in ['0.15', '1.0', '3.0']:
    v = c[q]
    md.append(f"| {float(q):g} | {v['a_green70_merge0']} / {v['a_green70_all']} | {100*v['b_yellow70_share_5']:.2f} % vs {100*v['b_yellow70_share_3']:.2f} % (+{100*v['b_tol']:.2f}) | "
              f"{v['c_green9_5']} vs {v['c_green9_3']} | {'yes' if v['a_pass'] and v['b_pass'] and v['c_pass'] else '**no**'} |")
md += ['', "**Outcome: D1s fails (c) at 1 kg/h (5 green spots at 9-70 ppm vs 3.0's 2; limit 4). By the pre-registration no candidate ships "
       "and no further design is tried.** The final D1s model is still trained and AH-B scored once, for the record.", '',
       '## Fold m9 at 1 kg/h: stratified (detached stratum / townhouse stratum -> larger) vs round 5 pooled vs 3.0 baseline', '',
       '| outer fold | detached-spot m9 | townhouse-spot m9 | D1s m9 (larger) | round 5 D1 pooled m9 | 3.0 baseline |', '|---|---|---|---|---|---|']
for f in ['AH-A', 'AH-C', 'DH-A', 'DH-B', 'DH-C', 'MH-A']:
    m = F[f]['m9']['1.0']; st = m['strata']
    b = '67.77 (shipped)' if f.startswith('AH') else f"{B[f]['m9']['1.0']['m9']:.1f}"
    md.append(f"| {f} | {st['detached']['m9']:.1f} (n {st['detached']['n_calib_spots']}, k {st['detached']['allowed_misses']}) | "
              f"{st['townhouse']['m9']:.1f} (n {st['townhouse']['n_calib_spots']}, k {st['townhouse']['allowed_misses']}) | **{m['m9']:.1f}** | {R5[f]['m9']['1.0']['m9']:.1f} | {b} |")
md += ['', 'At 0.15 kg/h the detached stratum is always the larger, so the 0.15 kg/h m9 (also used at 3 kg/h) equals round 5 in every fold:',
       ' / '.join(f"{f} {F[f]['m9']['0.15']['m9']:.1f}" for f in ['AH-A', 'AH-C', 'DH-A', 'DH-B', 'DH-C', 'MH-A']) + '.', '',
       '## The 5 green spots with truth >= 9 ppm at 1 kg/h (merge 0)', '',
       '| fold | house | case | distance to house m | wind m/s | true worst room ppm | model worst room ppm | fold m9 | m9 needed to make it yellow |', '|---|---|---|---|---|---|---|---|---|',
       '| AH-C | AH-C_(2) | 1000318 | 9.10 | 1.9 | 11.4 | 0.115 | 51.8 | 78.4 |',
       '| AH-C | AH-C_(2) | 1015263 | 8.61 | 2.6 | 22.2 | 0.124 | 51.8 | 72.9 |',
       '| AH-C | AH-C_(2) | 1034852 | 6.80 | 4.7 | 22.6 | 0.156 | 51.8 | 57.8 |',
       '| AH-C | AH-C_(2) | 1038056 | 7.93 | 4.8 | 20.9 | 0.118 | 51.8 | 76.3 |',
       '| DH-B | DH-B_(1) | 37595 | 8.34 | 1.2 | 21.0 | 0.108 | 72.2 | 83.3 (3.0 also green here) |', '',
       "Stratification removed round 5's DH-C_(1) spot (DH-C fold m9 61.0 -> 89.4). It could not help the AH-C fold: when AH-C is the "
       'never-seen family, the townhouse stratum is AH-A alone (m9 32.1) and the detached stratum gives 51.8 (round 5 pooled: 47.8). '
       "So the AH-C failures are not caused by mixing house types in the pool: no training family needs as large an m9 as AH-C_(2)'s "
       'wind-shadow spots (58-78). 3.0 baseline green >= 9 at 1 kg/h: the DH-B_(1) spot above and AH-C_(2) case 1015263.', '',
       '## Cost: green share of truly < 9 ppm spots (merge 0), dev', '', '| group | q | 5.1 (D1s) | 3.0 | round-5 D1 |', '|---|---|---|---|---|']
for grp in ['pooled', 'detached', 'AH']:
    for q in ['0.15', '1.0', '3.0']:
        def sh(s): d = s['merge0'][q][grp]; return f"{100*d['green_lt9']/d['n_lt9']:.1f} %"
        md.append(f"| {grp if grp != 'AH' else 'townhouse'} | {float(q):g} | {sh(R['D1s']['summary'])} | {sh(R['baseline_3.0'])} | {sh(R['round5_D1'])} |")
md += ['', '## Tables (D1s vs 3.0 baseline vs round-5 D1; per family below)', '', open('/tmp/r6/out/TABLES_dev.md').read()]
open('/tmp/r6/out/DEV.md', 'w').write('\n'.join(md) + '\n'); print('\n'.join(md[:60]))
