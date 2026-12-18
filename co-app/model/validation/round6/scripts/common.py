"""Round 6 common code = round 5 common.py (unchanged; CACHE points to round 5's D1 models, read-only) + calib_m_strat."""
import json, time, os, numpy as np, pandas as pd, xgboost as xgb
DATA = '/tmp/r5/data/rooms_r5_train.parquet'
REC = json.load(open('/tmp/r5/data/feature_order_3.0.json'))   # byte copy of the shipped 3.0 feature_order.json
FEATS30 = REC['features']; TGT = REC['target']; HP = dict(REC['hyperparameters'])
MONO = REC['monotone_constraints']; RP = REC['range_policy']
FLOOR = float(TGT['ppm_floor']); assert TGT['column'] == 'y_peak_ppm' and TGT['quantile_alpha'] is None
NEW = 'f_house_shared_wall_len_m'
DESIGNS = {'D1': FEATS30, 'D2': FEATS30 + [NEW]}
CACHE = '/tmp/r5/cache'; os.makedirs(CACHE, exist_ok=True)
HELD_OUT_FAMILY = 'AH-B'
ALPHA9 = 0.001; ALPHA70 = 0.001; QS = [1.0, 0.15]; QS3 = [0.15, 1.0, 3.0]
K_RED = 3.0
TOL = RP['tolerance_fraction_of_range']
BLOCK = {f: (RP['features'][f]['block_lower_below'], RP['features'][f]['block_lower_above']) for f in FEATS30}
BLOCK[NEW] = (False, True)        # pre-registered: block GREEN above the training max, not below (0 = detached)
DET = ['DH-A', 'DH-B', 'DH-C', 'MH-A']

def load(feats, extra=()):
    cols = ['case_id', 'base_house', 'family', 'merge_id', 'distance_m', 'y_peak_ppm', 'y_peak_ppm_upper'] + list(extra) + list(feats)
    df = pd.read_parquet(DATA, columns=list(dict.fromkeys(cols)))
    assert not (df.family == HELD_OUT_FAMILY).any() and not df.base_house.str.startswith('AH-B').any()
    for f in feats: df[f] = df[f].astype(np.float32)
    return df

def fit(df, feats, train_fams, w_ah=1.0, tag=''):
    tr = df[df.family.isin(train_fams)]
    assert set(tr.family.unique()) == set(train_fams)
    hp = dict(HP); n = hp.pop('n_estimators')
    params = dict(hp); params['nthread'] = 4; params['seed'] = 0
    params['monotone_constraints'] = '(' + ','.join(str(MONO.get(f, 0)) for f in feats) + ')'
    y = np.log10(tr['y_peak_ppm'].to_numpy() + FLOOR)
    w = None if w_ah == 1.0 else np.where(tr.family.str.startswith('AH'), w_ah, 1.0).astype(np.float32)
    d = xgb.QuantileDMatrix(tr[feats].to_numpy(), label=y, weight=w, nthread=4)
    t = time.time(); b = xgb.train(params, d, num_boost_round=n)
    print(f'fit {tag} families={len(train_fams)} rows={len(tr)} feats={len(feats)} w_ah={w_ah} {time.time()-t:.1f}s', flush=True)
    return b

def cached(df, feats, train_fams, w_ah, tag):
    fn = f'{CACHE}/{tag}.json'
    if os.path.exists(fn):
        b = xgb.Booster(); b.load_model(fn); return b
    b = fit(df, feats, train_fams, w_ah, tag); b.save_model(fn); return b

def predict_ppm(b, X):
    p = b.predict(xgb.DMatrix(X, nthread=4))
    return np.clip(10.0 ** p.astype(np.float64) - FLOOR, 0, None)

def spot_table(rows, pred, blk=None):
    t = rows[['case_id', 'merge_id', 'base_house', 'family', 'distance_m', 'f_gen_dist_house_m', 'f_wind_speed_ms',
              'y_peak_ppm_upper', 'y_peak_ppm']].copy()
    t['pred'] = pred; t['blk'] = False if blk is None else blk
    g = t.groupby(['case_id', 'merge_id'], sort=True)
    s = g.agg(base_house=('base_house', 'first'), family=('family', 'first'), distance_m=('distance_m', 'first'),
              dist_max=('distance_m', 'max'), dist_min=('distance_m', 'min'),
              d_app=('f_gen_dist_house_m', 'min'), wind=('f_wind_speed_ms', 'max'), truth=('y_peak_ppm_upper', 'max'),
              truth_central=('y_peak_ppm', 'max'), pred=('pred', 'max'), blocked=('blk', 'any'), n_rooms=('pred', 'size')).reset_index()
    assert (s.dist_max - s.dist_min).abs().max() < 1e-6
    return s.drop(columns=['dist_max', 'dist_min'])

def calib_m(s, q, thr=9.0, alpha=ALPHA9, far_only=True):
    sel = s[((s.distance_m >= 6.1) if far_only else True) & (s.truth * q >= thr)]
    n = len(sel); k = int(np.floor(alpha * n))
    with np.errstate(divide='ignore'):
        r = np.where(sel.pred.to_numpy() * q > 0, thr / (sel.pred.to_numpy() * q), np.inf)
    r = np.sort(r)[::-1]; m = r[k]
    assert (r > m).sum() <= k and (r >= m).sum() > k
    return float(m), n, k

def ranges(rows, feats):
    return rows[feats].min().astype(np.float64), rows[feats].max().astype(np.float64)

def blocked_rooms(X, feats, lo, hi):
    tol = TOL * (hi - lo); blk = np.zeros(len(X), bool); by = {}
    for f in feats:
        bb, ba = BLOCK[f]; x = X[f].astype(np.float64).to_numpy(); v = np.zeros(len(X), bool)
        if bb: v |= x < lo[f] - tol[f]
        if ba: v |= x > hi[f] + tol[f]
        if v.any(): by[f] = int(v.sum())
        blk |= v
    return blk, by

def m9_for(q, m9_1, m9_015):
    return m9_1 if q == 1.0 else m9_015 if q == 0.15 else max(m9_1, m9_015)

def levels(s, q, m9_1='m9_1.0', m9_015='m9_0.15'):
    """app rule, red k = 3. s needs pred, d_app, wind, blocked and m9 columns (or numbers)."""
    m1 = s[m9_1] if isinstance(m9_1, str) else m9_1; m0 = s[m9_015] if isinstance(m9_015, str) else m9_015
    m9 = m1 if q == 1.0 else m0 if q == 0.15 else np.maximum(m1, m0)
    w = s.pred * q
    red = (s.d_app < 0.9144) | (w * K_RED >= 9.0)
    green = (~red) & (s.d_app >= 6.1) & (w * m9 < 9) & (s.wind <= 10) & (~s.blocked)
    return np.where(red, 'RED', np.where(green, 'GREEN', 'YELLOW'))
# ---- round 6: stratified m9 sizing (pre-registered) ----
def calib_m_strat(s, q, thr=9.0, alpha=ALPHA9):
    """alpha-0.001 multiplier computed separately on detached-family spots and townhouse-family spots; returns the larger."""
    out = {}
    for stratum, sel in (('detached', s.family.isin(DET)), ('townhouse', ~s.family.isin(DET))):
        ss = s[sel]
        n_c = int(((ss.distance_m >= 6.1) & (ss.truth * q >= thr)).sum())
        if n_c == 0:
            out[stratum] = None; continue
        m, n, k = calib_m(ss, q, thr, alpha, True); out[stratum] = dict(m9=m, n_calib_spots=n, allowed_misses=k)
    vals = [v['m9'] for v in out.values() if v is not None]
    return float(max(vals)), out
