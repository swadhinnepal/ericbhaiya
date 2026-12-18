"""Round 6 (copy of round-5 score_heldout.py) held-out test: score AH-B (AH-B_(1), AH-B_(2); front/back sweep) ONCE with the round-6 D1s final model
(/tmp/r6/ship, v5 features) and with shipped model 3.0 (v4-rule features, shipped m9/ranges), same spots, app rule red k = 3.
Writes /tmp/r6/out/heldout_spots.parquet, heldout_results.json."""
import json, hashlib, sys; sys.path.insert(0, '/tmp/r6/src')
from common import *
from scipy.stats import spearmanr
SHIP = '/tmp/r6/ship/'
T5 = '/tmp/r5/data/rooms_ah_v5_heldout_AHB.parquet'; T4 = '/tmp/r5/data/rooms_ah_v4rules_heldout_AHB.parquet'
FO = json.load(open(SHIP + 'feature_order.json')); F5 = FO['features']; FR5 = FO['feature_ranges']; M5 = FO['decision']['m9']
RP5 = FO['range_policy']['features']
FR3 = REC['feature_ranges']; M3 = REC['decision']['m9']; RP3 = RP['features']
hashes = {p: hashlib.sha256(open(p, 'rb').read()).hexdigest() for p in (SHIP + 'genspot_xgb.json', SHIP + 'feature_order.json', T5, T4, '/tmp/r5/data/genspot_xgb_3.0.json')}
def blocked(df, feats, FR, RPF):
    blk = np.zeros(len(df), bool); by = {}
    for f in feats:
        lo, hi = FR[f]['min'], FR[f]['max']; tol = TOL * (hi - lo); e = RPF[f]
        x = df[f].to_numpy(np.float64); v = np.zeros(len(df), bool)
        if e['block_lower_below']: v |= x < lo - tol
        if e['block_lower_above']: v |= x > hi + tol
        if v.any(): by[f] = int(v.sum())
        blk |= v
    return blk, by
def run(tab, feats, model, FR, RPF, m9):
    cols = ['case_id', 'base_house', 'merge_id', 'room_name', 'distance_m', 'y_peak_ppm', 'y_peak_ppm_upper'] + list(dict.fromkeys(feats + FEATS30))
    df = pd.read_parquet(tab, columns=cols); df['family'] = df.base_house.str.split('_\\(').str[0]
    assert sorted(df.base_house.unique()) == ['AH-B_(1)_23.prj', 'AH-B_(2)_23.prj']
    b = xgb.Booster(); b.load_model(model)
    pred = predict_ppm(b, df[feats].to_numpy(np.float32)); blk, by = blocked(df, feats, FR, RPF)
    s = spot_table(df, pred, blk); s['m9_1.0'] = m9['1']; s['m9_0.15'] = m9['0.15']
    r = df[df.merge_id == 0][['case_id', 'base_house', 'room_name', 'y_peak_ppm', 'y_peak_ppm_upper']].copy(); r['pred'] = pred[(df.merge_id == 0).to_numpy()]
    return s, r, by
S5, R5, by5 = run(T5, F5, SHIP + 'genspot_xgb.json', FR5, RP5, M5)
S3, R3, by3 = run(T4, FEATS30, '/tmp/r5/data/genspot_xgb_3.0.json', FR3, RP3, M3)
key = ['case_id', 'merge_id']
m = S5.merge(S3[key + ['truth', 'd_app']], on=key, suffixes=('', '_3'), validate='one_to_one')
assert len(m) == len(S5) == len(S3) and np.allclose(m.truth, m.truth_3) and np.allclose(m.d_app, m.d_app_3)
BANDS = ['<9', '9-70', '>=70']; LV = ['RED', 'YELLOW', 'GREEN']
def band(t): return np.where(t >= 70, '>=70', np.where(t >= 9, '9-70', '<9'))
def cm(t, lev):
    return pd.crosstab(pd.Categorical(band(t), BANDS), pd.Categorical(lev, LV), dropna=False).reindex(index=BANDS, columns=LV, fill_value=0)
def acc(truth, pred):
    lt = np.log10(np.asarray(truth) + FLOOR); lp = np.log10(np.asarray(pred) + FLOOR); e = np.abs(lt - lp)
    return dict(n=int(len(e)), median_factor=float(10 ** np.median(e)), p90_factor=float(10 ** np.quantile(e, 0.9)),
                bias_log10=float(np.mean(lt - lp)), spearman=float(spearmanr(truth, pred).statistic))
res = {'hashes': hashes, 'm9_5': M5, 'm9_3': M3, 'blocking_rooms_5': by5, 'blocking_rooms_3': by3, 'tables': {}, 'criteria': {}, 'green_ge9': {}, 'per_house': {}}
for sub, sel5, sel3 in (('merge0', S5.merge_id == 0, S3.merge_id == 0), ('all', S5.merge_id >= 0, S3.merge_id >= 0)):
    res['tables'][sub] = {}
    for q in QS3:
        A, B = S5[sel5], S3[sel3]; la, lb = levels(A, q), levels(B, q); t = A.truth * q
        res['tables'][sub][str(q)] = {'5.0': cm(t, la).to_dict(orient='index'), '3.0': cm(B.truth * q, lb).to_dict(orient='index'),
                                      '20ft_ok': {bb: int(((A.d_app >= 6.1) & (band(t) == bb)).sum()) for bb in BANDS}}
        if sub == 'merge0':
            n70 = int((t >= 70).sum()); y5 = int(((t >= 70) & (la == 'YELLOW')).sum()); y3 = int(((B.truth * q >= 70) & (lb == 'YELLOW')).sum())
            g9_5 = int(((t >= 9) & (la == 'GREEN')).sum()); g9_3 = int(((B.truth * q >= 9) & (lb == 'GREEN')).sum())
            tol = max(0.003, 2.0 / max(n70, 1))
            res['criteria'][str(q)] = dict(n70=n70, yellow70_5=y5, yellow70_3=y3, share5=y5 / max(n70, 1), share3=y3 / max(n70, 1), tol=tol,
                                           b_pass=bool(y5 / max(n70, 1) <= y3 / max(n70, 1) + tol + 1e-12), green9_5=g9_5, green9_3=g9_3,
                                           c_pass=bool(g9_5 <= g9_3 + 2))
            res['green_ge9'][str(q)] = {'5.0': A[(t >= 9) & (la == 'GREEN')][['base_house', 'case_id', 'd_app', 'wind', 'truth', 'pred']].to_dict(orient='records'),
                                        '3.0': B[(B.truth * q >= 9) & (lb == 'GREEN')][['base_house', 'case_id', 'd_app', 'wind', 'truth', 'pred']].to_dict(orient='records')}
            for h in sorted(A.base_house.unique()):
                res['per_house'].setdefault(h, {})[str(q)] = {'5.0': cm(t[A.base_house == h], la[(A.base_house == h).to_numpy()]).to_dict(orient='index'),
                                                              '3.0': cm(B.truth[B.base_house == h] * q, lb[(B.base_house == h).to_numpy()]).to_dict(orient='index')}
    for q in QS3:
        res['criteria'].setdefault('a_' + sub, {})[str(q)] = dict(green70_5=res['tables'][sub][str(q)]['5.0']['>=70']['GREEN'], green70_3=res['tables'][sub][str(q)]['3.0']['>=70']['GREEN'])
res['criteria']['a_pass'] = all(v['green70_5'] == 0 for sub in ('a_merge0', 'a_all') for v in res['criteria'][sub].values())
res['criteria']['b_pass'] = all(res['criteria'][str(q)]['b_pass'] for q in QS3); res['criteria']['c_pass'] = all(res['criteria'][str(q)]['c_pass'] for q in QS3)
mr = R5.merge(R3[['case_id', 'room_name', 'pred']].rename(columns={'pred': 'pred3'}), on=['case_id', 'room_name'], validate='one_to_one')
A0 = S5[S5.merge_id == 0]; B0 = S3[S3.merge_id == 0]
res['accuracy'] = {'5.0': {'rooms_central': acc(mr.y_peak_ppm, mr.pred), 'spots_upper': acc(A0.truth, A0.pred)},
                   '3.0': {'rooms_central': acc(mr.y_peak_ppm, mr.pred3), 'spots_upper': acc(B0.truth, B0.pred)}}
res['range_policy'] = {'far_not_red_1kg': int(((A0.d_app >= 6.1) & (levels(A0, 1.0) != 'RED')).sum()), 'blocked_5': int((A0.blocked & (A0.d_app >= 6.1)).sum()),
                       'blocked_3': int((B0.blocked & (B0.d_app >= 6.1)).sum())}
res['n_spots_merge0'] = int(len(A0)); res['n_spot_versions'] = int(len(S5))
S5.merge(S3[key + ['pred', 'blocked']].rename(columns={'pred': 'pred_3_0', 'blocked': 'blocked_3_0'}), on=key).to_parquet('/tmp/r6/out/heldout_spots.parquet')
json.dump(res, open('/tmp/r6/out/heldout_results.json', 'w'), indent=1, default=float)
print(json.dumps({k: res[k] for k in ('criteria', 'm9_5', 'blocking_rooms_5', 'range_policy', 'accuracy')}, indent=1, default=float))
