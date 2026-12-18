import json, numpy as np, pandas as pd
S = pd.read_parquet('/tmp/blind/out/spot_predictions.parquet')
F = json.load(open('/tmp/blind/out/fold_info.json'))
QS = ['1.0', '0.15']; LV = ['RED', 'YELLOW', 'GREEN']; BANDS = ['<9', '9-70', '>=70']
def band(t): return np.where(t >= 70, '>=70', np.where(t >= 9, '9-70', '<9'))
out = {'runtime_s_main': F['runtime_s'], 'subsets': {}, 'per_house': {}}
md = ['# Blind nested leave-one-house-out test of the GenSpot CO model (independent re-implementation)', '',
      'Truth = worst room of y_peak_ppm_upper x q. Pooled over the 6 held-out houses.', '']
for sub, SS in (('merge_id 0', S[S.merge_id == 0]), ('all merge_ids', S)):
    lab = 'm0' if sub == 'merge_id 0' else 'all'
    out['subsets'][sub] = {}
    md += [f'## {sub}: {len(SS)} spots', '']
    for q in QS:
        qf = float(q); t = SS.truth * qf; b = band(t); r = {}
        def cm(levels):
            tab = pd.crosstab(pd.Categorical(b, BANDS), pd.Categorical(levels, LV), dropna=False)
            return tab.reindex(index=BANDS, columns=LV, fill_value=0)
        tab = cm(SS['level_' + q])
        tabnb = cm(np.where(SS['green_noblock_' + q], 'GREEN', SS['level_' + q].where(SS['level_' + q] != 'GREEN', 'YELLOW')))
        r['confusion'] = tab.to_dict(orient='index'); r['confusion_without_range_policy'] = tabnb.to_dict(orient='index')
        md += [f'### q = {q} kg/h', '', 'a. Three-level answer (with range policy)', '',
               '| truth | n | RED | YELLOW | GREEN |', '|---|---|---|---|---|']
        for bb in BANDS:
            row = tab.loc[bb]; n = int(row.sum())
            md.append(f'| {bb} | {n} | ' + ' | '.join(f'{int(row[l])} ({100*row[l]/max(n,1):.2f}%)' for l in LV) + ' |')
        md += ['', 'Same without the range policy (GREEN not blocked by out-of-range features):', '',
               '| truth | RED | YELLOW | GREEN |', '|---|---|---|---|']
        for bb in BANDS:
            md.append(f'| {bb} | ' + ' | '.join(str(int(tabnb.loc[bb, l])) for l in LV) + ' |')
        n70, n9, nlt = int((t >= 70).sum()), int((t >= 9).sum()), int((t < 9).sum())
        rules = {'20 ft rule (distance_m >= 6.1)': SS.distance_m >= 6.1,
                 'distance-only rule tuned per fold (0 misses at 9 ppm on training houses)': SS[f'dist_ok_{lab}_{q}'],
                 'model GREEN': SS['level_' + q] == 'GREEN'}
        md += ['', 'b./c. Rules that call a spot OK', '', f'| rule | >=70 called OK (of {n70}) | >=9 called OK (of {n9}) | <9 called OK (of {nlt}) |', '|---|---|---|---|']
        r['rules'] = {}
        for name, ok in rules.items():
            ok = ok.to_numpy()
            v = dict(ge70_ok=int((ok & (t >= 70)).sum()), ge9_ok=int((ok & (t >= 9)).sum()), lt9_ok=int((ok & (t < 9)).sum()),
                     n_ge70=n70, n_ge9=n9, n_lt9=nlt)
            r['rules'][name] = v
            md.append(f"| {name} | {v['ge70_ok']} | {v['ge9_ok']} | {v['lt9_ok']} ({100*v['lt9_ok']/max(nlt,1):.1f}%) |")
        md.append('')
        out['subsets'][sub][q] = r
md += ['## d. Per held-out house (merge_id 0 / all merge_ids)', '',
       '| house | q | m9 | inner calib spots (allowed misses) | dist cutoff D m0 / all (m) | >=70 GREEN m0 | >=9 GREEN m0 | GREEN m0 | >=70 GREEN all | >=9 GREEN all | GREEN all | spots m0 / all |', '|' + '---|' * 12]
for h, fi in F['folds'].items():
    out['per_house'][h] = {}
    for q in QS:
        qf = float(q); d = {}
        for lab, SS in (('m0', S[(S.merge_id == 0) & (S.fold == h)]), ('all', S[S.fold == h])):
            g = SS['level_' + q] == 'GREEN'; t = SS.truth * qf
            d[lab] = dict(ge70_green=int((g & (t >= 70)).sum()), ge9_green=int((g & (t >= 9)).sum()), green=int(g.sum()), n=len(SS))
        mi = fi['m9'][q]
        out['per_house'][h][q] = dict(m9=mi['m9'], n_calib=mi['n_calib_spots'], Dcut_m0=fi['Dcut'][f'm0|{q}'], Dcut_all=fi['Dcut'][f'all|{q}'], **{f'{k}_{lab}': v for lab in d for k, v in d[lab].items()})
        md.append(f"| {h} | {q} | {mi['m9']:.3f} | {mi['n_calib_spots']} ({mi['allowed_misses']}) | {fi['Dcut'][f'm0|{q}']:.3f} / {fi['Dcut'][f'all|{q}']:.3f} | {d['m0']['ge70_green']} | {d['m0']['ge9_green']} | {d['m0']['green']} | {d['all']['ge70_green']} | {d['all']['ge9_green']} | {d['all']['green']} | {d['m0']['n']} / {d['all']['n']} |")
md += ['', '## Range policy: test rooms out of range on a blocking side, per held-out house', '']
for h, fi in F['folds'].items():
    md.append(f"- {h}: {fi['n_rooms_out_of_range']} of {fi['n_test_rooms']} rooms; by feature {fi['n_rooms_blocking']}")
out['fold_info'] = F['folds']
md += ['', f"Main run runtime: {F['runtime_s']:.0f} s (21 XGBoost fits, full 377 trees each)."]
open('/tmp/blind/out/results.md', 'w').write('\n'.join(md) + '\n')
json.dump(out, open('/tmp/blind/out/results.json', 'w'), indent=1, default=float)
print('\n'.join(md))
