"""Round 4 held-out test: score AH-B (AH-B_(1), AH-B_(2)) ONCE with the shipped-to-be model 4.0 + rule.
Inputs fixed before running: /tmp/r4/ship/genspot_xgb.json, /tmp/r4/ship/feature_order.json, /tmp/r4/out/FINAL_RULE.json.
Also: model 3.0 on the same spots (frozen_house/spot_predictions.parquet + room_predictions.parquet) and the 20 ft rule."""
import json, hashlib, sys, numpy as np, pandas as pd, xgboost as xgb
from scipy.stats import spearmanr
SHIP = '/tmp/r4/ship/'; FZ = '/mnt/project-files/co-app/model/validation/frozen_house/'
AH = '/tmp/r4/data/rooms_frozen_ah.parquet'
FO = json.load(open(SHIP + 'feature_order.json')); RULE = json.load(open('/tmp/r4/out/FINAL_RULE.json'))
FEATS = FO['features']; FLOOR = FO['target']['ppm_floor']; M9 = FO['decision']['m9']
RP = FO['range_policy']; FR = FO['feature_ranges']; TOL = RP['tolerance_fraction_of_range']
QS = [(1.0, '1'), (0.15, '0.15')]; LV = ['RED', 'YELLOW', 'GREEN']; BANDS = ['<9', '9-70', '>=70']
hashes = {p: hashlib.sha256(open(p, 'rb').read()).hexdigest() for p in (SHIP + 'genspot_xgb.json', SHIP + 'feature_order.json', '/tmp/r4/out/FINAL_RULE.json', AH)}
cols = ['case_id', 'base_house', 'merge_id', 'room_name', 'distance_m', 'y_peak_ppm', 'y_peak_ppm_upper'] + FEATS
df = pd.read_parquet(AH, columns=list(dict.fromkeys(cols)))
df = df[df.base_house.str.startswith('AH-B')].reset_index(drop=True)
assert sorted(df.base_house.unique()) == ['AH-B_(1)_23.prj', 'AH-B_(2)_23.prj']
X = df[FEATS].to_numpy(dtype=np.float32)
b = xgb.Booster(); b.load_model(SHIP + 'genspot_xgb.json'); b.set_param({'nthread': 4})
df['pred'] = np.clip(10.0 ** b.predict(xgb.DMatrix(X, nthread=4)).astype(np.float64) - FLOOR, 0, None)
# range policy (rooms)
blk = np.zeros(len(df), bool); by = {}
for j, f in enumerate(FEATS):
    lo, hi = FR[f]['min'], FR[f]['max']; tol = TOL * (hi - lo); e = RP['features'][f]
    x = df[f].to_numpy(dtype=np.float64); v = np.zeros(len(df), bool)
    if e['block_lower_below']: v |= x < lo - tol
    if e['block_lower_above']: v |= x > hi + tol
    if v.any(): by[f] = int(v.sum())
    blk |= v
df['blk'] = blk
g = df.groupby(['case_id', 'merge_id'], sort=True)
S = g.agg(base_house=('base_house', 'first'), d_app=('f_gen_dist_house_m', 'min'), d_sweep=('distance_m', 'first'),
          wind=('f_wind_speed_ms', 'max'), truth=('y_peak_ppm_upper', 'max'), truth_central=('y_peak_ppm', 'max'),
          pred=('pred', 'max'), blocked=('blk', 'any'), n_rooms=('pred', 'size')).reset_index()
fz = pd.read_parquet(FZ + 'spot_predictions.parquet'); fz = fz[fz.base_house.str.startswith('AH-B')]
m = S.merge(fz[['case_id', 'merge_id', 'truth', 'pred', 'front_back', 'level_all_1.0', 'level_all_0.15', 'blocked']].rename(
    columns={'truth': 'truth_fz', 'pred': 'pred_3_0', 'level_all_1.0': 'lev30_1', 'level_all_0.15': 'lev30_0.15', 'blocked': 'blocked_3_0'}),
    on=['case_id', 'merge_id'], how='left', validate='one_to_one')
assert m.truth_fz.notna().all() and np.allclose(m.truth, m.truth_fz, rtol=1e-6); S = m

def level(s, q, key, red_ppm, red_d, red_mult=1.0, calm_d=0.0, calm_wind=-1.0, dcol='d_app', pred='pred', blocked='blocked', m9=None):
    w = s[pred] * q; m9 = M9[key] if m9 is None else m9
    red = (s[dcol] < red_d) | (w * red_mult >= red_ppm) | ((s[dcol] < calm_d) & (s.wind <= calm_wind))
    green = (~red) & (s[dcol] >= 6.1) & (w * m9 < 9) & (s.wind <= 10) & (~s[blocked])
    return np.where(red, 'RED', np.where(green, 'GREEN', 'YELLOW')), (~red) & (s[dcol] >= 6.1) & (w * m9 < 9) & (s.wind <= 10)
def band(t): return np.where(t >= 70, '>=70', np.where(t >= 9, '9-70', '<9'))
def cm(t, lev):
    return pd.crosstab(pd.Categorical(band(t), BANDS), pd.Categorical(lev, LV), dropna=False).reindex(index=BANDS, columns=LV, fill_value=0)
def acc(truth, pred):
    lt = np.log10(np.asarray(truth) + FLOOR); lp = np.log10(np.asarray(pred) + FLOOR); e = np.abs(lt - lp)
    return dict(n=int(len(e)), median_factor=float(10 ** np.median(e)), p90_factor=float(10 ** np.quantile(e, 0.9)),
                rmse_log10=float(np.sqrt(np.mean((lt - lp) ** 2))), bias_log10=float(np.mean(lt - lp)),
                spearman=float(spearmanr(truth, pred).statistic), share_truth_gt_10x_pred=float(np.mean(lt - lp > 1)))

RULES = {'current': dict(red_ppm=9.0, red_d=0.9144, red_mult=1.0)}
RULES['final'] = {k: RULE[k] for k in ('red_ppm', 'red_d', 'red_mult', 'calm_d', 'calm_wind') if k in RULE}
for k, v in RULE.get('secondary', {}).items(): RULES['secondary:' + k] = v
for q, key in QS:
    for rn, rp in RULES.items():
        S[f'lev_{rn}_{key}'], S[f'gnb_{rn}_{key}'] = level(S, q, key, **rp)
    S[f'lev_sweepd_{key}'], _ = level(S, q, key, 9.0, 0.9, dcol='d_sweep')
res = {'hashes': hashes, 'rule_used': RULES, 'm9': M9, 'tables': {}, 'per_house': {}, 'green_ge9_details': {}, 'model_3_0': {},
       'rule_20ft': {}, 'range_policy': {'rooms_blocking_by_feature': by}, 'accuracy': {}, 'front_back': {}}
md = []
for sub, SS in (('merge 0', S[S.merge_id == 0]), ('all merges', S)):
    res['tables'][sub] = {}
    for q, key in QS:
        t = SS.truth * q; r = {}
        for rn in RULES:
            r[rn] = cm(t, SS[f'lev_{rn}_{key}']).to_dict(orient='index')
        nb = np.where(SS[f'gnb_final_{key}'], 'GREEN', np.where(SS[f'lev_final_{key}'] == 'GREEN', 'YELLOW', SS[f'lev_final_{key}']))
        r['final_without_range_policy'] = cm(t, nb).to_dict(orient='index')
        r['final_sweep_distance'] = cm(t, SS[f'lev_sweepd_{key}']).to_dict(orient='index')
        r['model_3_0'] = cm(t, SS[f'lev30_{key}']).to_dict(orient='index')
        ok = SS.d_app >= 6.1
        r['rule_20ft'] = dict(ge70_ok=int((ok & (t >= 70)).sum()), ge9_ok=int((ok & (t >= 9)).sum()), lt9_ok=int((ok & (t < 9)).sum()),
                              n_ge70=int((t >= 70).sum()), n_ge9=int((t >= 9).sum()), n_lt9=int((t < 9).sum()))
        gmask = SS[f'lev_final_{key}'] == 'GREEN'
        res['green_ge9_details'][f'{sub}|{key}'] = SS[gmask & (t >= 9)][['base_house', 'case_id', 'merge_id', 'd_app', 'd_sweep', 'wind', 'truth', 'pred', 'pred_3_0']].assign(
            truth_q=lambda x: x.truth * q, pred_q=lambda x: x.pred * q).to_dict(orient='records')
        res['tables'][sub][key] = r
for h, SS in S[S.merge_id == 0].groupby('base_house'):
    res['per_house'][h] = {key: {'final': cm(SS.truth * q, SS[f'lev_final_{key}']).to_dict(orient='index'),
                                 'current': cm(SS.truth * q, SS[f'lev_current_{key}']).to_dict(orient='index'),
                                 'model_3_0': cm(SS.truth * q, SS[f'lev30_{key}']).to_dict(orient='index'),
                                 'rule_20ft_ge70_ok': int(((SS.d_app >= 6.1) & (SS.truth * q >= 70)).sum())} for q, key in QS}
FB = S[(S.merge_id == 0) & (S.front_back)]
res['front_back'] = {key: {'final': cm(FB.truth * q, FB[f'lev_final_{key}']).to_dict(orient='index'),
                           'model_3_0': cm(FB.truth * q, FB[f'lev30_{key}']).to_dict(orient='index'), 'n': len(FB)} for q, key in QS}
# range policy: among d_app >= 6.1 and not RED at 1 kg/h (merge 0)
S0 = S[S.merge_id == 0]; far = (S0.d_app >= 6.1) & (S0.lev_final_1 != 'RED')
res['range_policy'].update(n_far_not_red=int(far.sum()), blocked=int((far & S0.blocked).sum()),
                           would_be_green_but_blocked=int((S0.gnb_final_1 & S0.blocked).sum()),
                           blocked_3_0=int((far & S0.blocked_3_0).sum()))
# accuracy (1 kg/h, merge 0)
R0 = df[df.merge_id == 0]
fzr = pd.read_parquet(FZ + 'room_predictions.parquet'); fzr = fzr[fzr.base_house.str.startswith('AH-B') & (fzr.merge_id == 0)]
mr = R0[['case_id', 'base_house', 'room_name', 'y_peak_ppm', 'y_peak_ppm_upper', 'pred']].merge(
    fzr[['case_id', 'base_house', 'room_name', 'pred']].rename(columns={'pred': 'pred_3_0'}), on=['case_id', 'base_house', 'room_name'], how='left', validate='one_to_one')
assert mr.pred_3_0.notna().all()
for lab, col in (('4.0', 'pred'), ('3.0', 'pred_3_0')):
    res['accuracy'][lab] = {'rooms_central': acc(mr.y_peak_ppm, mr[col]), 'rooms_upper': acc(mr.y_peak_ppm_upper, mr[col]),
                            'spots_upper': acc(S0.truth, S0[col if col == 'pred' else 'pred_3_0']),
                            'spots_central': acc(S0.truth_central, S0[col if col == 'pred' else 'pred_3_0'])}
    for h in sorted(S0.base_house.unique()):
        res['accuracy'][lab][h] = {'rooms_central': acc(mr[mr.base_house == h].y_peak_ppm, mr[mr.base_house == h][col]),
                                   'spots_upper': acc(S0[S0.base_house == h].truth, S0[S0.base_house == h][col if col == 'pred' else 'pred_3_0'])}
res['n_spots_merge0'] = int(len(S0)); res['n_spot_versions'] = int(len(S)); res['n_room_rows'] = int(len(df))
S.to_parquet('/tmp/r4/out/heldout_spot_predictions.parquet')
json.dump(res, open('/tmp/r4/out/heldout_results.json', 'w'), indent=1, default=float)
print(json.dumps({k: res[k] for k in ('tables', 'green_ge9_details', 'range_policy')}, indent=1, default=float)[:20000])
