"""Round 4 development report: tables from the nested leave-one-family-out run + model 3.0 comparisons."""
import json, numpy as np, pandas as pd
from scipy.stats import spearmanr
S = pd.read_parquet('/tmp/r4/out/lofo_spot_predictions.parquet')
R = pd.read_parquet('/tmp/r4/out/lofo_room_predictions_m0.parquet')
F = json.load(open('/tmp/r4/out/lofo_fold_info.json'))
FZ = '/mnt/project-files/co-app/model/validation/frozen_house/'
R3 = '/mnt/project-files/co-app/model/validation/round3_v4/'
QS = ['1.0', '0.15']; LV = ['RED', 'YELLOW', 'GREEN']; BANDS = ['<9', '9-70', '>=70']
FLOOR = 0.05
def band(t): return np.where(t >= 70, '>=70', np.where(t >= 9, '9-70', '<9'))
def cm(t, lev):
    tab = pd.crosstab(pd.Categorical(band(t), BANDS), pd.Categorical(lev, LV), dropna=False)
    return tab.reindex(index=BANDS, columns=LV, fill_value=0)
def acc(truth, pred):
    lt = np.log10(np.asarray(truth) + FLOOR); lp = np.log10(np.asarray(pred) + FLOOR); e = np.abs(lt - lp)
    return dict(n=int(len(e)), median_factor=float(10 ** np.median(e)), p90_factor=float(10 ** np.quantile(e, 0.9)),
                rmse_log10=float(np.sqrt(np.mean((lt - lp) ** 2))), bias_log10=float(np.mean(lt - lp)),
                spearman=float(spearmanr(truth, pred).statistic), share_truth_gt_10x_pred=float(np.mean(lt - lp > 1)))
out = {'pooled': {}, 'per_family': {}, 'accuracy': {}, 'compare_3_0': {}}
md = ['# Round 4 development check: nested leave-one-family-out (6 training families, AH-B never loaded)', '',
      'Every spot is predicted by a model that never saw its design family (siblings held out together). m9 per fold is',
      'sized on inner leave-one-family-out predictions of the other 5 families only (alpha 0.001, upper truth, distance_m >= 6.1,',
      'merge 0); ranges per fold from the other 5 families (all merge ids); 3.0 range-policy sides. Truth = worst room',
      'y_peak_ppm_upper x q. Rule: RED if d_app < 0.9144 m or worst x q >= 9; GREEN if d_app >= 6.1, worst x q x m9 < 9,',
      'wind <= 10, not range-blocked; else YELLOW (d_app = f_gen_dist_house_m, the app distance).', '']
for sub, SS in (('merge 0', S[S.merge_id == 0]), ('all merges', S)):
    out['pooled'][sub] = {}
    md += [f'## Pooled, {sub} ({len(SS)} spots)', '']
    for q in QS:
        t = SS.truth * float(q); r = {}
        tab = cm(t, SS['level_' + q]); r['confusion'] = tab.to_dict(orient='index')
        nb = np.where(SS['green_noblock_' + q], 'GREEN', np.where(SS['level_' + q] == 'GREEN', 'YELLOW', SS['level_' + q]))
        r['confusion_without_range_policy'] = cm(t, nb).to_dict(orient='index')
        r['confusion_sweep_distance'] = cm(t, SS['level_sweepd_' + q]).to_dict(orient='index')
        ok20 = SS.d_app >= 6.1; g = SS['level_' + q] == 'GREEN'
        r['rule_20ft'] = dict(ge70_ok=int((ok20 & (t >= 70)).sum()), ge9_ok=int((ok20 & (t >= 9)).sum()), lt9_ok=int((ok20 & (t < 9)).sum()))
        r['green'] = dict(ge70=int((g & (t >= 70)).sum()), ge9=int((g & (t >= 9)).sum()), lt9=int((g & (t < 9)).sum()),
                          n_lt9=int((t < 9).sum()), n_ge9=int((t >= 9).sum()), n_ge70=int((t >= 70).sum()), share_all=float(g.mean()),
                          green_within_20ft=int((g & (SS.d_app < 6.1)).sum()))
        r['green_ge9_details'] = SS[g & (t >= 9)][['fold', 'base_house', 'case_id', 'merge_id', 'd_app', 'distance_m', 'wind', 'truth', 'pred']].assign(truth_q=lambda x: x.truth * float(q), pred_q=lambda x: x.pred * float(q)).to_dict(orient='records')
        out['pooled'][sub][q] = r
        md += [f'### {q} kg/h', '', '| truth (worst room) | n | RED | YELLOW | GREEN |', '|---|---|---|---|---|']
        for bb in BANDS:
            row = tab.loc[bb]; n = int(row.sum())
            md.append(f'| {bb} ppm | {n} | ' + ' | '.join(f'{int(row[l])} ({100*row[l]/max(n,1):.1f} %)' for l in LV) + ' |')
        G = r['green']; T = r['rule_20ft']
        md += ['', f"GREEN: >= 70 ppm **{G['ge70']}**, >= 9 ppm **{G['ge9']}** of {G['n_ge9']}, < 9 ppm {G['lt9']} of {G['n_lt9']} "
               f"({100*G['lt9']/max(G['n_lt9'],1):.1f} %); GREEN share of all spots {100*G['share_all']:.1f} %; GREEN within 20 ft {G['green_within_20ft']}.",
               f"20 ft rule (d_app >= 6.1 = OK): >= 70 OK {T['ge70_ok']}, >= 9 OK {T['ge9_ok']}, < 9 OK {T['lt9_ok']} ({100*T['lt9_ok']/max(G['n_lt9'],1):.1f} %).",
               'Without range policy GREEN: ' + ', '.join(f"{bb} {r['confusion_without_range_policy'][bb]['GREEN']}" for bb in BANDS) +
               '. With the sweep distance (distance_m, red < 0.9 m, as the 3.0 development tables): GREEN ' +
               ', '.join(f"{bb} {r['confusion_sweep_distance'][bb]['GREEN']}" for bb in BANDS) + '.', '']
        if r['green_ge9_details']:
            md += ['GREEN spots truly >= 9 ppm:', '', '| family | house | d_app m | wind | truth ppm | predicted ppm |', '|---|---|---|---|---|---|']
            for d in r['green_ge9_details']:
                md.append(f"| {d['fold']} | {d['base_house'][:-7]} (merge {d['merge_id']}) | {d['d_app']:.1f} | {d['wind']:.1f} | {d['truth_q']:.1f} | {d['pred_q']:.3f} |")
            md.append('')
# per family
md += ['## Per held-out family (merge 0)', '',
       '| family | q | fold m9 | >= 70: n / RED / YELLOW / GREEN | >= 9 GREEN | < 9 GREEN share | GREEN share of spots | test rooms range-blocked |', '|---|---|---|---|---|---|---|---|']
for fam, fi in F['folds'].items():
    SS = S[(S.merge_id == 0) & (S.fold == fam)]; out['per_family'][fam] = {}
    for q in QS:
        t = SS.truth * float(q); lev = SS['level_' + q]; tab = cm(t, lev); n70 = int(tab.loc['>=70'].sum())
        d = dict(m9=fi['m9'][q]['m9'], n_spots=len(SS), confusion=tab.to_dict(orient='index'),
                 ge9_green=int(((lev == 'GREEN') & (t >= 9)).sum()), lt9_green_share=float(((lev == 'GREEN') & (t < 9)).sum() / max((t < 9).sum(), 1)),
                 green_share=float((lev == 'GREEN').mean()))
        out['per_family'][fam][q] = d
        md.append(f"| {fam} | {q} | {d['m9']:.2f} | {n70} / " + ' / '.join(f"{100*tab.loc['>=70', l]/max(n70,1):.1f} %" for l in ['RED', 'YELLOW']) +
                  f" / **{int(tab.loc['>=70', 'GREEN'])}** | {d['ge9_green']} | {100*d['lt9_green_share']:.1f} % | {100*d['green_share']:.1f} % | "
                  + (f"{fi['n_rooms_out_of_range']} of {fi['n_test_rooms']}" if q == '1.0' else '') + ' |')
md += ['', 'Range-blocking features per fold (test rooms, all merges): ' + '; '.join(f"{k}: {v['n_rooms_blocking'] or 'none'}" for k, v in F['folds'].items()), '']
# accuracy
md += ['## Accuracy (1 kg/h, merge 0)', '', '| set | rooms central: median / p90 factor | rooms RMSE log10 / Spearman | rooms bias log10 (neg = too high) | spots (worst, upper): median / p90 / Spearman |', '|---|---|---|---|---|']
S0 = S[S.merge_id == 0]
for fam in ['ALL'] + list(F['folds']):
    rr = R if fam == 'ALL' else R[R.family == fam]; ss = S0 if fam == 'ALL' else S0[S0.fold == fam]
    a = acc(rr.y_peak_ppm, rr.pred); b = acc(ss.truth, ss.pred)
    out['accuracy'][fam] = dict(rooms_central=a, spots_upper=b)
    md.append(f"| {fam} | x{a['median_factor']:.2f} / x{a['p90_factor']:.1f} | {a['rmse_log10']:.3f} / {a['spearman']:.3f} | {a['bias_log10']:+.2f} | x{b['median_factor']:.2f} / x{b['p90_factor']:.1f} / {b['spearman']:.3f} |")
# model 3.0 comparison
md += ['', '## Model 3.0 on the same designs (its own never-seen-house numbers)', '']
fz = pd.read_parquet(FZ + 'spot_predictions.parquet'); fzr = pd.read_parquet(FZ + 'room_predictions.parquet')
fz['family'] = fz.base_house.str.split('_\\(').str[0]; fzr['family'] = fzr.base_house.str.split('_\\(').str[0]
md += ['AH-A and AH-C: model 3.0 frozen test (never trained on any AH house) vs round-4 leave-one-family-out (the other AH',
       'family + the 6 v4 houses in training). Same spots (merge 0, 1 kg/h; 3.0 used its shipped m9 67.774, ranges from v4).', '',
       '| family | model | >= 70: RED / YELLOW / GREEN | >= 9 GREEN | < 9 GREEN share | rooms central: median / p90, Spearman | spots: median / p90, Spearman |', '|---|---|---|---|---|---|---|']
for fam in ['AH-A', 'AH-C']:
    for lab in ('3.0 (frozen)', '4.0 dev (LOFO)'):
        if lab.startswith('3.0'):
            ss = fz[(fz.family == fam) & (fz.merge_id == 0)]; lev = ss['level_1.0']; t = ss.truth; rr = fzr[(fzr.family == fam) & (fzr.merge_id == 0)]
        else:
            ss = S0[S0.fold == fam]; lev = ss['level_1.0']; t = ss.truth; rr = R[R.family == fam]
        tab = cm(t, lev); n70 = int(tab.loc['>=70'].sum()); a = acc(rr.y_peak_ppm, rr.pred); b = acc(ss.truth, ss.pred)
        g = lev == 'GREEN'
        out['compare_3_0'][f'{fam}|{lab}'] = dict(confusion=tab.to_dict(orient='index'), rooms=a, spots=b)
        md.append(f"| {fam} | {lab} | " + ' / '.join(f"{100*tab.loc['>=70', l]/max(n70,1):.1f} %" for l in ['RED', 'YELLOW']) + f" / {int(tab.loc['>=70','GREEN'])}"
                  f" | {int((g & (t >= 9)).sum())} | {100*(g & (t < 9)).sum()/max((t < 9).sum(),1):.1f} % | x{a['median_factor']:.2f} / x{a['p90_factor']:.1f}, {a['spearman']:.3f} | x{b['median_factor']:.2f} / x{b['p90_factor']:.1f}, {b['spearman']:.3f} |")
# DH-A / DH-B: 3.0 family-out spots, worst-room accuracy on same spots
fo = pd.read_parquet(R3 + 'predictions/family_out_spots.parquet'); fo = fo[fo.merge_id == 0].copy()
fo['case_id'] = fo.index.str.split('|').str[1].astype(int)
md += ['', 'DH-A and DH-B: model 3.0 leave-family-out (`round3_v4/family_out.md`, 4 training houses) vs round 4 LOFO, same spots,',
       'worst room vs upper truth, 1 kg/h merge 0:', '', '| family | 3.0 family-out: median / p90, Spearman | 4.0 LOFO: median / p90, Spearman | n spots |', '|---|---|---|---|']
for fam in ['DH-A', 'DH-B']:
    a3 = fo[fo.house.str.startswith(fam)]; m = a3.merge(S0[S0.fold == fam][['case_id', 'pred', 'truth']], on='case_id', how='inner')
    assert len(m) == len(a3) and np.allclose(m.truth, m.y_peak_ppm_upper, rtol=1e-6)
    x = acc(m.truth, m.p_fam_outer); y = acc(m.truth, m.pred)
    out['compare_3_0'][f'{fam}|spots'] = {'3.0_family_out': x, '4.0_lofo': y}
    md.append(f"| {fam} | x{x['median_factor']:.2f} / x{x['p90_factor']:.1f}, {x['spearman']:.3f} | x{y['median_factor']:.2f} / x{y['p90_factor']:.1f}, {y['spearman']:.3f} | {len(m)} |")
md += ['', 'Model 3.0 pooled never-seen numbers for reference (1 kg/h, merge 0, upper truth): leave-one-house-out (revalidation_dec17)',
       '>= 70 ppm 97.2 / 2.8 / 0 (of 9,305), >= 9 GREEN 1, < 9 GREEN 17.2 %; leave-family-out (family_out.md) 96.7 / 3.3 / 0,',
       '2 GREEN >= 9, GREEN 9.7 % of spots; frozen AH (6 houses) 96.9 / 3.1 / 0 (of 8,573), 2 GREEN >= 9, < 9 GREEN 18.4 %.', '']
open('/tmp/r4/out/DEV_LOFO.md', 'w').write('\n'.join(md) + '\n')
json.dump(out, open('/tmp/r4/out/dev_lofo_results.json', 'w'), indent=1, default=float)
print('\n'.join(md))
