"""Score the SHIPPED GenSpot model + SHIPPED app rule on the frozen NIST attached houses.
Usage: python -I score.py <rooms.parquet> <sweep.parquet> <out_dir>
Rule and metrics exactly as in PREREGISTRATION.md. No tuning of anything here."""
import sys, json, hashlib, math
import numpy as np, pandas as pd, xgboost as xgb
from scipy.stats import spearmanr

ROOMS, SWEEP, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
M = '/mnt/project-files/co-app/model/'
sha = lambda p: hashlib.sha256(open(p, 'rb').read()).hexdigest()
FO = json.load(open(M + 'feature_order.json'))
FEATS = FO['features']; FLOOR = float(FO['target']['ppm_floor'])
DEC = FO['decision']; RP = FO['range_policy']; FR = FO['feature_ranges']
M9 = {1.0: float(DEC['m9']['1']), 0.15: float(DEC['m9']['0.15'])}
RED_D = float(DEC['app_rule']['red']['min_distance_m']); RED_PPM = float(DEC['app_rule']['red']['high_risk_ppm'])
GREEN_D = float(DEC['app_rule']['green']['min_distance_m']); MAXWIND = float(DEC['app_rule']['green']['max_wind_ms'])
TOL = float(RP['tolerance_fraction_of_range'])
assert (RED_D, RED_PPM, GREEN_D, MAXWIND) == (0.9144, 9.0, 6.1, 10.0), (RED_D, RED_PPM, GREEN_D, MAXWIND)
hashes = {'genspot_xgb.json': sha(M + 'genspot_xgb.json'), 'feature_order.json': sha(M + 'feature_order.json'),
          'GenSpotCO.mlmodel': sha(M + 'GenSpotCO.mlmodel')}
assert hashes['genspot_xgb.json'] == 'e52ba5b2c7b1b2498543f4cda3b6cf541a51a4f3ea2c573bfd581f31eae97cdc'
assert hashes['feature_order.json'] == '42f89e68ba9218dd92db4d1a8d7a77ee3c68a202d05773e160d0f1312b0294bc'
assert hashes['GenSpotCO.mlmodel'] == 'c7824f92eb9374095a5ee08fb32451dde44f9e743507caa1c747ded84ac615c0'

R = pd.read_parquet(ROOMS)
TRAIN = {'DH-A_(1)_23.prj', 'DH-A_(2)_23.prj', 'DH-B_(1)_23.prj', 'DH-B_(2)_23.prj', 'DH-C_(1)_23.prj', 'MH-A_(1)_23.prj'}
assert not (set(R.base_house) & TRAIN), 'training house in frozen table!'
n_bad = int((~np.isfinite(R.y_peak_ppm_upper)).sum()); R = R[np.isfinite(R.y_peak_ppm_upper)].reset_index(drop=True)
X32 = R[FEATS].to_numpy(dtype=np.float32)            # inputs rounded to float32 as the app does
assert np.isfinite(X32).all()
B = xgb.Booster(); B.load_model(M + 'genspot_xgb.json')
raw = B.predict(xgb.DMatrix(X32, feature_names=None))
R['pred'] = np.clip(10.0 ** raw.astype(np.float64) - FLOOR, 0, None)

# range policy (shipped feature_ranges, shipped block sides, tolerance)
blk = np.zeros(len(R), bool); block_rooms = {}; Xd = X32.astype(np.float64)
for j, f in enumerate(FEATS):
    lo, hi = FR[f]['min'], FR[f]['max']; tol = TOL * (hi - lo); p = RP['features'][f]
    v = np.zeros(len(R), bool)
    if p['block_lower_below']: v |= Xd[:, j] < lo - tol
    if p['block_lower_above']: v |= Xd[:, j] > hi + tol
    R['blk_' + f] = v; blk |= v
R['blk'] = blk

# front/back flag from the sweep (generator between the two party-wall planes)
S0 = pd.read_parquet(SWEEP, columns=['case_id', 'base_house', 'status', 'gen_x', 'gen_y', 'op_x', 'op_y', 'op_wall_azm', 'wind_speed', 'max_outdoor_ppm', 'max_room_peak_ppm'])
def party_axis(g):
    az = np.concatenate([np.asarray(a) for a in g.op_wall_azm.head(200)])
    ew = np.isin(az, [90.0, 270.0]).sum(); ns = np.isin(az, [0.0, 180.0]).sum()
    return 'x' if ew < ns else 'y'      # party walls on E/W -> band along x
axis = {h: party_axis(g) for h, g in S0.groupby('base_house')}
def fb(r):
    if axis[r.base_house] == 'x':
        xs = np.asarray(r.op_x); return bool(xs.min() <= r.gen_x <= xs.max())
    ys = np.asarray(r.op_y); return bool(ys.min() <= r.gen_y <= ys.max())
S0['front_back'] = [fb(r) for r in S0.itertuples()]
fbmap = S0.set_index('case_id').front_back

g = R.groupby(['case_id', 'merge_id'], sort=True)
S = g.agg(base_house=('base_house', 'first'), d_app=('f_gen_dist_house_m', 'first'), d_app_max=('f_gen_dist_house_m', 'max'),
          d_sweep=('distance_m', 'first'), wind=('f_wind_speed_ms', 'max'),
          truth=('y_peak_ppm_upper', 'max'), truth_central=('y_peak_ppm', 'max'), pred=('pred', 'max'),
          blocked=('blk', 'any'), n_rooms=('pred', 'size')).reset_index()
assert (S.d_app_max - S.d_app).abs().max() < 1e-9
S['front_back'] = S.case_id.map(fbmap).astype(bool)
blockers = R[R.blk].groupby(['case_id', 'merge_id'])[[c for c in R.columns if c.startswith('blk_f_')]].any()

def levels(s, q, dcol='d_app'):
    w = s.pred * q; d = s[dcol]
    red = (d < RED_D) | (w >= RED_PPM)
    green = (~red) & (d >= GREEN_D) & (w * M9[q] < 9) & (s.wind <= MAXWIND) & (~s.blocked)
    return np.where(red, 'RED', np.where(green, 'GREEN', 'YELLOW')), (~red) & (d >= GREEN_D) & (w * M9[q] < 9) & (s.wind <= MAXWIND)

BANDS = [('<9', 0, 9), ('9-70', 9, 70), ('>=70', 70, np.inf)]
def table(s, q, dcol='d_app'):
    lv, green_nb = levels(s, q, dcol); t = s.truth * q; out = {}
    for nm, a, b in BANDS:
        m = ((t >= a) & (t < b)).to_numpy(); n = int(m.sum())
        out[nm] = {'n': n, **{L: int((lv[m] == L).sum()) for L in ('RED', 'YELLOW', 'GREEN')},
                   'GREEN_without_range_policy': int(green_nb[m].sum())}
    ok20 = s[dcol] >= 6.1
    out['rule_20ft'] = {'ge70_OK': int((ok20 & (t >= 70)).sum()), 'ge9_OK': int((ok20 & (t >= 9)).sum()),
                        'lt9_OK': int((ok20 & (t < 9)).sum())}
    far_notred = (s[dcol] >= GREEN_D) & ~((s[dcol] < RED_D) | (s.pred * q >= RED_PPM))
    out['n_spots'] = int(len(s)); out['far_not_red'] = int(far_notred.sum())
    out['blocked_by_range_policy_among_far_not_red'] = int((far_notred & s.blocked).sum())
    out['green_rule_passed_but_blocked'] = int((green_nb & s.blocked).sum())
    return out, lv

res = {'hashes': hashes, 'n_room_rows': int(len(R)), 'n_rows_dropped_nonfinite_label': n_bad,
       'party_axis': axis, 'm9': {str(k): v for k, v in M9.items()}, 'tables': {}, 'per_house': {}}
for q in (1.0, 0.15):
    for mlab, sub in (('merge0', S[S.merge_id == 0]), ('all_merges', S)):
        for slab, ss in (('all_spots', sub), ('front_back', sub[sub.front_back])):
            key = f'q{q}|{mlab}|{slab}'
            res['tables'][key], lv = table(ss, q)
            if mlab == 'merge0' and slab == 'all_spots':
                S.loc[ss.index, f'level_{q}'] = lv
                res['tables'][f'q{q}|merge0|all_spots|SECONDARY_d_sweep'], _ = table(ss, q, 'd_sweep')
        if mlab == 'all_merges':
            _, lvall = table(S, q); S[f'level_all_{q}'] = lvall
    for h, ss in S[S.merge_id == 0].groupby('base_house'):
        res['per_house'].setdefault(h, {})[str(q)], _ = table(ss, q)

# >=9 GREEN details (any q, any merge)
det = []
for q in (1.0, 0.15):
    lv, _ = levels(S, q)
    m = (lv == 'GREEN') & (S.truth * q >= 9)
    for r in S[m].itertuples():
        det.append({'q': q, 'case_id': int(r.case_id), 'merge_id': int(r.merge_id), 'house': r.base_house, 'd_app': round(r.d_app, 2),
                    'wind': round(r.wind, 2), 'truth_ppm': round(r.truth * q, 2), 'pred_worst_ppm': round(r.pred * q, 3), 'front_back': bool(r.front_back)})
res['green_ge9_details'] = det

# range-policy blocking features (merge0, spots >= 6.1 m and not red at 1 kg/h)
s0 = S[S.merge_id == 0]; far = s0[(s0.d_app >= 6.1) & (s0.pred < 9)]
bk = blockers.reindex(pd.MultiIndex.from_frame(far[['case_id', 'merge_id']])).fillna(False)
res['range_policy'] = {'far_spots_q1_merge0': int(len(far)), 'blocked': int(far.blocked.sum()),
                       'share_blocked': round(float(far.blocked.mean()), 4),
                       'spots_blocked_by_feature': {c[4:]: int(bk[c].sum()) for c in bk.columns if bk[c].sum() > 0},
                       'per_house_share_blocked': {h: round(float(x.blocked.mean()), 4) for h, x in far.groupby('base_house')}}
rr = R[R.blk & (R.merge_id == 0)]
res['range_policy']['rooms_out_of_range_by_feature_merge0'] = {f: {'n_rooms': int(rr['blk_' + f].sum()),
    'frozen_min': float(R[f].min()), 'frozen_max': float(R[f].max()), 'train_min': FR[f]['min'], 'train_max': FR[f]['max']}
    for f in FEATS if rr['blk_' + f].sum() > 0}

# accuracy at 1 kg/h, merge 0
def acc(t, p):
    lr = np.log10(t + FLOOR) - np.log10(p + FLOOR); fac = 10 ** np.abs(lr)
    return {'n': int(len(t)), 'factor_median': round(float(np.median(fac)), 3), 'factor_p90': round(float(np.quantile(fac, .9)), 3),
            'rmse_log10': round(float(np.sqrt(np.mean(lr ** 2))), 4), 'bias_log10_truth_minus_pred': round(float(np.mean(lr)), 4),
            'spearman': round(float(spearmanr(t, p).statistic), 4),
            'share_truth_gt_2x_pred': round(float(np.mean(lr > math.log10(2))), 4),
            'share_truth_gt_10x_pred': round(float(np.mean(lr > 1)), 4)}
R0 = R[R.merge_id == 0]
res['accuracy'] = {'room_central': acc(R0.y_peak_ppm.to_numpy(), R0.pred.to_numpy()),
                   'room_upper': acc(R0.y_peak_ppm_upper.to_numpy(), R0.pred.to_numpy()),
                   'spot_worst_central': acc(s0.truth_central.to_numpy(), s0.pred.to_numpy()),
                   'spot_worst_upper': acc(s0.truth.to_numpy(), s0.pred.to_numpy()),
                   'per_house_room_central': {h: acc(x.y_peak_ppm.to_numpy(), x.pred.to_numpy()) for h, x in R0.groupby('base_house')}}
res['truth_distribution_merge0_q1'] = {nm: int(((s0.truth >= a) & (s0.truth < b)).sum()) for nm, a, b in BANDS}
res['n_spots_merge0'] = int(len(s0)); res['n_front_back_merge0'] = int(s0.front_back.sum())
json.dump(res, open(OUT + '/results.json', 'w'), indent=1, default=float)
S.to_parquet(OUT + '/spot_predictions.parquet', index=False)
R[['case_id', 'merge_id', 'base_house', 'room_name', 'y_peak_ppm', 'y_peak_ppm_upper', 'pred', 'blk']].to_parquet(OUT + '/room_predictions.parquet', index=False)
print(json.dumps({k: res['tables'][k] for k in res['tables'] if 'merge0|all_spots' in k}, indent=1))
print(json.dumps(res['accuracy']['room_central'])); print(json.dumps(res['range_policy']['spots_blocked_by_feature']))
print('green>=9:', len(det))
