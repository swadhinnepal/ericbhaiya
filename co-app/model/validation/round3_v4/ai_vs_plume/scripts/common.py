import json, time, numpy as np, pandas as pd, xgboost as xgb
DATA = '/mnt/project-files/co-app/data/features/rooms_v4.parquet'
REC = json.load(open('/mnt/project-files/co-app/model/feature_order.json'))
# only the allowed recipe keys are used below
FEATS = REC['features']; TGT = REC['target']; HP = dict(REC['hyperparameters'])
MONO = REC['monotone_constraints']; RP = REC['range_policy']
FLOOR = float(TGT['ppm_floor']); assert TGT['column'] == 'y_peak_ppm' and TGT['quantile_alpha'] is None
CACHE = '/tmp/blind/out/cache'

def load():
    cols = ['case_id', 'base_house', 'merge_id', 'distance_m', 'y_peak_ppm', 'y_peak_ppm_upper'] + FEATS
    df = pd.read_parquet(DATA, columns=cols)
    for f in FEATS: df[f] = df[f].astype(np.float32)
    return df

def fit(df, train_houses, n_estimators=None, tag=''):
    tr = df[df.base_house.isin(train_houses)]
    assert set(tr.base_house.unique()) == set(train_houses)
    hp = dict(HP); n = hp.pop('n_estimators') if n_estimators is None else n_estimators; hp.pop('n_estimators', None)
    params = dict(hp); params['nthread'] = 4; params['seed'] = 0
    params['monotone_constraints'] = '(' + ','.join(str(MONO.get(f, 0)) for f in FEATS) + ')'
    y = np.log10(tr['y_peak_ppm'].to_numpy() + FLOOR)
    d = xgb.QuantileDMatrix(tr[FEATS].to_numpy(), label=y, nthread=4)
    t = time.time(); b = xgb.train(params, d, num_boost_round=n)
    print(f'fit {tag} houses={len(train_houses)} rows={len(tr)} trees={n} {time.time()-t:.1f}s', flush=True)
    return b

def predict_ppm(b, X):
    p = b.predict(xgb.DMatrix(X, nthread=4))
    return np.clip(10.0 ** p.astype(np.float64) - FLOOR, 0, None)
