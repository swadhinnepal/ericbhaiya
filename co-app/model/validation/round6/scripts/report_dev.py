"""Round 6 (copy of round 5 report_dev.py; D1s read from /tmp/r6/out, 3.0 baseline and round-5 D1 from /tmp/r5/out) development report for one or more designs vs the 3.0 baseline (pre-registered criteria a, b(i), c in dev).
usage: report_dev.py D1 D2 ..."""
import sys, json; sys.path.insert(0, '/tmp/r6/src')
from common import *
from scipy.stats import spearmanr
BANDS = ['<9', '9-70', '>=70']; LV = ['RED', 'YELLOW', 'GREEN']
def band(t): return np.where(t >= 70, '>=70', np.where(t >= 9, '9-70', '<9'))
def cm(t, lev):
    return pd.crosstab(pd.Categorical(band(t), BANDS), pd.Categorical(lev, LV), dropna=False).reindex(index=BANDS, columns=LV, fill_value=0)
def acc(truth, pred):
    lt = np.log10(np.asarray(truth) + FLOOR); lp = np.log10(np.asarray(pred) + FLOOR); e = np.abs(lt - lp)
    return dict(n=int(len(e)), median_factor=float(10 ** np.median(e)), p90_factor=float(10 ** np.quantile(e, 0.9)),
                bias_log10=float(np.mean(lt - lp)), spearman=float(spearmanr(truth, pred).statistic))
base = pd.concat([pd.read_parquet('/tmp/r5/out/lofo_base30det_spots.parquet'), pd.read_parquet('/tmp/r5/out/ship30_AHAC_spots.parquet')], ignore_index=True)
baser = pd.concat([pd.read_parquet('/tmp/r5/out/lofo_base30det_rooms_m0.parquet'), pd.read_parquet('/tmp/r5/out/ship30_AHAC_rooms_m0.parquet')], ignore_index=True)
def summarize(S, label):
    out = {}
    for sub, SS in (('merge0', S[S.merge_id == 0]), ('all', S)):
        out[sub] = {}
        for q in QS3:
            t = SS.truth * q; lev = levels(SS, q); tab = cm(t, lev)
            d = {'confusion': tab.to_dict(orient='index')}
            for grp, sel in (('pooled', np.ones(len(SS), bool)), ('detached', SS.family.isin(DET).to_numpy()), ('AH', ~SS.family.isin(DET).to_numpy())):
                tt = t[sel]; ll = lev[sel]; n70 = int((tt >= 70).sum())
                d[grp] = dict(n70=n70, yellow70=int(((tt >= 70) & (ll == 'YELLOW')).sum()), green70=int(((tt >= 70) & (ll == 'GREEN')).sum()),
                              red70=int(((tt >= 70) & (ll == 'RED')).sum()), green9=int(((tt >= 9) & (ll == 'GREEN')).sum()),
                              n_lt9=int((tt < 9).sum()), green_lt9=int(((tt < 9) & (ll == 'GREEN')).sum()), n_spots=int(sel.sum()),
                              red_lt9=int(((tt < 9) & (ll == 'RED')).sum()))
            for fam in sorted(SS.family.unique()):
                sel = (SS.family == fam).to_numpy(); tt = t[sel]; ll = lev[sel]; n70 = int((tt >= 70).sum())
                d['fam_' + fam] = dict(n70=n70, yellow70=int(((tt >= 70) & (ll == 'YELLOW')).sum()), green70=int(((tt >= 70) & (ll == 'GREEN')).sum()),
                                       green9=int(((tt >= 9) & (ll == 'GREEN')).sum()), n_lt9=int((tt < 9).sum()), green_lt9=int(((tt < 9) & (ll == 'GREEN')).sum()))
            out[sub][str(q)] = d
    return out
res = {'baseline_3.0': summarize(base, '3.0'), 'round5_D1': summarize(pd.read_parquet('/tmp/r5/out/lofo_D1_spots.parquet'), 'r5D1')}
for name in sys.argv[1:]:
    S = pd.read_parquet(f'/tmp/r6/out/lofo_{name}_spots.parquet')
    key = ['case_id', 'merge_id']
    m = S[key + ['truth']].merge(base[key + ['truth']], on=key, how='outer', indicator=True)
    assert (m._merge == 'both').all() and np.allclose(m.truth_x, m.truth_y), name
    r = summarize(S, name); crit = {}
    for q in QS3:
        b0 = res['baseline_3.0']['merge0'][str(q)]; d0 = r['merge0'][str(q)]
        a_ok = r['merge0'][str(q)]['pooled']['green70'] == 0 and r['all'][str(q)]['pooled']['green70'] == 0
        n = d0['detached']['n70']; tol = max(0.003, 2.0 / n)
        sh5 = d0['detached']['yellow70'] / n; sh3 = b0['detached']['yellow70'] / n
        c_ok = d0['pooled']['green9'] <= b0['pooled']['green9'] + 2
        crit[str(q)] = dict(a_green70_merge0=d0['pooled']['green70'], a_green70_all=r['all'][str(q)]['pooled']['green70'], a_pass=a_ok,
                            b_yellow70_share_5=sh5, b_yellow70_share_3=sh3, b_tol=tol, b_pass=bool(sh5 <= sh3 + tol + 1e-12),
                            c_green9_5=d0['pooled']['green9'], c_green9_3=b0['pooled']['green9'], c_pass=bool(c_ok))
    crit['all_pass'] = all(v['a_pass'] and v['b_pass'] and v['c_pass'] for v in crit.values() if isinstance(v, dict))
    crit['yellow70_sum_pooled'] = sum(r['merge0'][str(q)]['pooled']['yellow70'] for q in QS3)
    R = pd.read_parquet(f'/tmp/r6/out/lofo_{name}_rooms_m0.parquet'); S0 = S[S.merge_id == 0]; B0 = base[base.merge_id == 0]
    r['accuracy'] = {}
    for fam in ['ALL'] + sorted(S0.family.unique()):
        sel = (lambda x: x) if fam == 'ALL' else (lambda x: x[x.family == fam])
        r['accuracy'][fam] = {'5_rooms_central': acc(sel(R).y_peak_ppm, sel(R).pred), '3_rooms_central': acc(sel(baser).y_peak_ppm, sel(baser).pred),
                              '5_spots_upper': acc(sel(S0).truth, sel(S0).pred), '3_spots_upper': acc(sel(B0).truth, sel(B0).pred)}
    res[name] = dict(summary=r, criteria=crit, fold_info=json.load(open(f'/tmp/r6/out/lofo_{name}_info.json')))
    print(name, json.dumps(crit, indent=0, default=float))
json.dump(res, open('/tmp/r6/out/dev_results.json', 'w'), indent=1, default=float)
