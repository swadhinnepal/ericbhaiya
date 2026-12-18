"""Round 4 common code (adapted from revalidation_dec17/blind/src/common.py: same recipe, families instead of houses)."""
import json, time, numpy as np, pandas as pd, xgboost as xgb
DATA = '/tmp/r4/data/rooms_r4_train.parquet'
REC = json.load(open('/tmp/r4/data/feature_order_3.0.json'))   # byte copy of the shipped 3.0 feature_order.json
FEATS = REC['features']; TGT = REC['target']; HP = dict(REC['hyperparameters'])
MONO = REC['monotone_constraints']; RP = REC['range_policy']
FLOOR = float(TGT['ppm_floor']); assert TGT['column'] == 'y_peak_ppm' and TGT['quantile_alpha'] is None
CACHE = '/tmp/r4/cache'
HELD_OUT_FAMILY = 'AH-B'
ALPHA9 = 0.001; ALPHA70 = 0.001; QS = [1.0, 0.15]
TOL = RP['tolerance_fraction_of_range']
BLOCK = {f: (RP['features'][f]['block_lower_below'], RP['features'][f]['block_lower_above']) for f in FEATS}

def load(extra=()):
    cols = ['case_id', 'base_house', 'family', 'merge_id', 'distance_m', 'y_peak_ppm', 'y_peak_ppm_upper'] + list(extra) + FEATS
    df = pd.read_parquet(DATA, columns=list(dict.fromkeys(cols)))
    assert not (df.family == HELD_OUT_FAMILY).any() and not df.base_house.str.startswith('AH-B').any()
    for f in FEATS: df[f] = df[f].astype(np.float32)
    return df

def fit(df, train_fams, tag='', n_estimators=None):
    tr = df[df.family.isin(train_fams)]
    assert set(tr.family.unique()) == set(train_fams)
    hp = dict(HP); n = hp.pop('n_estimators') if n_estimators is None else n_estimators; hp.pop('n_estimators', None)
    params = dict(hp); params['nthread'] = 4; params['seed'] = 0
    params['monotone_constraints'] = '(' + ','.join(str(MONO.get(f, 0)) for f in FEATS) + ')'
    y = np.log10(tr['y_peak_ppm'].to_numpy() + FLOOR)
    d = xgb.QuantileDMatrix(tr[FEATS].to_numpy(), label=y, nthread=4)
    t = time.time(); b = xgb.train(params, d, num_boost_round=n)
    print(f'fit {tag} families={len(train_fams)} rows={len(tr)} trees={n} {time.time()-t:.1f}s', flush=True)
    return b

def predict_ppm(b, X):
    p = b.predict(xgb.DMatrix(X, nthread=4))
    return np.clip(10.0 ** p.astype(np.float64) - FLOOR, 0, None)

def spot_table(rows, pred):
    """rows: room rows; pred: per-room ppm at 1 kg/h -> one row per (case_id, merge_id)"""
    t = rows[['case_id', 'merge_id', 'base_house', 'family', 'distance_m', 'f_gen_dist_house_m', 'f_wind_speed_ms',
              'y_peak_ppm_upper', 'y_peak_ppm']].copy()
    t['pred'] = pred
    g = t.groupby(['case_id', 'merge_id'], sort=True)
    s = g.agg(base_house=('base_house', 'first'), family=('family', 'first'), distance_m=('distance_m', 'first'),
              dist_max=('distance_m', 'max'), dist_min=('distance_m', 'min'),
              d_app=('f_gen_dist_house_m', 'min'), d_app_max=('f_gen_dist_house_m', 'max'),
              wind=('f_wind_speed_ms', 'max'), truth=('y_peak_ppm_upper', 'max'), truth_central=('y_peak_ppm', 'max'),
              pred=('pred', 'max'), n_rooms=('pred', 'size')).reset_index()
    assert (s.dist_max - s.dist_min).abs().max() < 1e-6
    return s.drop(columns=['dist_max', 'dist_min'])

def calib_m(s, q, thr=9.0, alpha=ALPHA9, far_only=True):
    """smallest m such that among spots (distance_m >= 6.1 if far_only) with truth*q >= thr,
    the share with pred*q*m < thr is <= alpha"""
    sel = s[((s.distance_m >= 6.1) if far_only else True) & (s.truth * q >= thr)]
    n = len(sel); k = int(np.floor(alpha * n))
    with np.errstate(divide='ignore'):
        r = np.where(sel.pred.to_numpy() * q > 0, thr / (sel.pred.to_numpy() * q), np.inf)
    r = np.sort(r)[::-1]
    m = r[k]
    assert (r > m).sum() <= k and (r >= m).sum() > k
    return float(m), n, k

def ranges(rows):
    lo = rows[FEATS].min().astype(np.float64); hi = rows[FEATS].max().astype(np.float64)
    return lo, hi

def blocked_rooms(X, lo, hi):
    """X: DataFrame of features (test rooms). Returns bool array (room blocks GREEN) and per-feature counts."""
    tol = TOL * (hi - lo)
    blk = np.zeros(len(X), bool); by = {}
    for f in FEATS:
        bb, ba = BLOCK[f]
        x = X[f].astype(np.float64).to_numpy(); v = np.zeros(len(X), bool)
        if bb: v |= x < lo[f] - tol[f]
        if ba: v |= x > hi[f] + tol[f]
        if v.any(): by[f] = int(v.sum())
        blk |= v
    return blk, by

def levels(s, q, m9, dist_col='d_app', red_d=0.9144, red_ppm=9.0):
    w = s.pred * q
    red = (s[dist_col] < red_d) | (w >= red_ppm)
    green = (~red) & (s[dist_col] >= 6.1) & (w * m9 < 9) & (s.wind <= 10) & (~s.blocked)
    return np.where(red, 'RED', np.where(green, 'GREEN', 'YELLOW')), (~red) & (s[dist_col] >= 6.1) & (w * m9 < 9) & (s.wind <= 10)
