# Adapted from revalidation_dec17/blind/src/common.py: same recipe, same fit settings (nthread 4, seed 0).
import json, time, numpy as np, pandas as pd, xgboost as xgb
DATA = '/mnt/project-files/co-app/data/features/rooms_v4.parquet'
REC = json.load(open('/mnt/project-files/co-app/model/feature_order.json'))
FEATS = REC['features']; TGT = REC['target']; HP = dict(REC['hyperparameters'])
MONO = REC['monotone_constraints']
FLOOR = float(TGT['ppm_floor']); assert TGT['column'] == 'y_peak_ppm' and TGT['quantile_alpha'] is None
CACHE = '/tmp/shuffle/out/cache'
ALPHA9 = 0.001

def load():
    cols = ['case_id', 'base_house', 'merge_id', 'distance_m', 'y_peak_ppm', 'y_peak_ppm_upper'] + FEATS
    df = pd.read_parquet(DATA, columns=cols)
    for f in FEATS: df[f] = df[f].astype(np.float32)
    return df.reset_index(drop=True)

def fit_mask(df, mask, tag=''):
    tr = df[mask]
    hp = dict(HP); n = hp.pop('n_estimators')
    params = dict(hp); params['nthread'] = 4; params['seed'] = 0
    params['monotone_constraints'] = '(' + ','.join(str(MONO.get(f, 0)) for f in FEATS) + ')'
    y = np.log10(tr['y_peak_ppm'].to_numpy() + FLOOR)
    d = xgb.QuantileDMatrix(tr[FEATS].to_numpy(), label=y, nthread=4)
    t = time.time(); b = xgb.train(params, d, num_boost_round=n)
    print(f'fit {tag} rows={len(tr)} trees={n} {time.time()-t:.1f}s', flush=True)
    return b

def predict_ppm(b, X):
    p = b.predict(xgb.DMatrix(X, nthread=4))
    return np.clip(10.0 ** p.astype(np.float64) - FLOOR, 0, None)

def spot_table(rows, pred):
    """one row per (case_id, merge_id): worst room pred, worst central truth, worst upper truth"""
    t = rows[['case_id', 'merge_id', 'base_house', 'distance_m', 'f_wind_speed_ms', 'y_peak_ppm', 'y_peak_ppm_upper']].copy()
    t['pred'] = pred
    g = t.groupby(['case_id', 'merge_id'], sort=True)
    return g.agg(base_house=('base_house', 'first'), distance_m=('distance_m', 'first'),
                 wind=('f_wind_speed_ms', 'max'), truth_c=('y_peak_ppm', 'max'),
                 truth=('y_peak_ppm_upper', 'max'), pred=('pred', 'max'), n_rooms=('pred', 'size')).reset_index()

def calib_m9(s, q=1.0):
    """same as blind/src/run.py: smallest m s.t. among spots dist>=6.1 & truth*q>=9, share with pred*q*m<9 <= ALPHA9"""
    sel = s[(s.distance_m >= 6.1) & (s.truth * q >= 9)]
    n = len(sel); k = int(np.floor(ALPHA9 * n))
    with np.errstate(divide='ignore'):
        r = np.where(sel.pred.to_numpy() * q > 0, 9.0 / (sel.pred.to_numpy() * q), np.inf)
    r = np.sort(r)[::-1]
    m = r[k]
    assert (r > m).sum() <= k and (r >= m).sum() > k
    return float(m), n, k

def levels(s, m9):
    """three-level rule, range policy skipped. m9 scalar or per-row array."""
    red = (s.distance_m < 0.9144) | (s.pred >= 9)
    green = (~red) & (s.distance_m >= 6.1) & (s.pred * m9 < 9) & (s.wind <= 10)
    return np.where(red, 'RED', np.where(green, 'GREEN', 'YELLOW'))
