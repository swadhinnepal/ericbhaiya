"""Round 4 final model: fit on all 6 training families (10 houses), m9/m70 from the pooled leave-one-family-out
predictions, feature ranges from all training rows, range policy sides from 3.0 with new min/max.
Writes /tmp/r4/final/{genspot_xgb.json, decision_values.json, feature_ranges.json}. AH-B is never loaded."""
import sys, os, hashlib; sys.path.insert(0, '/tmp/r4/src')
from common import *
OUT = '/tmp/r4/final'; os.makedirs(OUT, exist_ok=True)
df = load()
FAMS = sorted(df.family.unique()); assert FAMS == ['AH-A', 'AH-C', 'DH-A', 'DH-B', 'DH-C', 'MH-A']
b = fit(df, FAMS, tag='final')
mp = f'{OUT}/genspot_xgb.json'; b.save_model(mp)
# determinism check: refit gives identical predictions on a sample
X = df[FEATS].to_numpy()[::97]
p1 = b.predict(xgb.DMatrix(X, nthread=4))
lt = np.log10(df['y_peak_ppm'].to_numpy() + FLOOR); pall = b.predict(xgb.DMatrix(df[FEATS].to_numpy(), nthread=4))
train_rmse = float(np.sqrt(np.mean((pall - lt) ** 2)))
# margins from pooled LOFO outer predictions (merge 0)
S = pd.read_parquet('/tmp/r4/out/lofo_spot_predictions.parquet'); S0 = S[S.merge_id == 0]
dec = {'m9': {}, 'm70': {}, 'm9_raw': {}, 'm70_raw': {}, 'n_calib': {}, 'needed_per_family': {}, 'needed_per_house': {},
       'm9_all_merges_info': {}}
for q, key in ((1.0, '1'), (0.15, '0.15')):
    m9, n9, k9 = calib_m(S0, q, 9.0, ALPHA9, True); m70, n70, k70 = calib_m(S0, q, 70.0, ALPHA70, False)
    dec['m9_raw'][key] = m9; dec['m70_raw'][key] = m70
    dec['m9'][key] = round(m9 * 1.0001, 3); dec['m70'][key] = round(m70 * 1.0001, 3)   # ship.py convention
    dec['n_calib'][key] = dict(m9_spots=n9, m9_allowed_misses=k9, m70_spots=n70, m70_allowed_misses=k70)
    dec['m9_all_merges_info'][key] = calib_m(S, q, 9.0, ALPHA9, True)[0]
    for col, grp in (('fold', 'needed_per_family'), ('base_house', 'needed_per_house')):
        dec[grp][key] = {}
        for g, ss in S0.groupby(col):
            e = {}
            for thr, far, nm in ((9.0, True, 'm9'), (70.0, False, 'm70')):
                sel = ss[((ss.distance_m >= 6.1) if far else True) & (ss.truth * q >= thr)]
                e[nm] = round(float((thr / (sel.pred * q)).max()), 2) if len(sel) else None
            dec[grp][key][g.replace('_23.prj', '')] = e
lo, hi = ranges(df)  # feature_ranges.json is then overwritten in float64 by ranges_f64.py (the shipped ranges)
fr = {f: {'min': float(lo[f]), 'p01': float(df[f].astype(np.float64).quantile(0.01)),
          'p99': float(df[f].astype(np.float64).quantile(0.99)), 'max': float(hi[f])} for f in FEATS}
info = dict(model_sha256=hashlib.sha256(open(mp, 'rb').read()).hexdigest(), train_rmse_log10=train_rmse,
            n_rows=int(len(df)), n_cases=int(df.case_id.nunique()), houses=sorted(df.base_house.unique()), families=FAMS,
            xgboost_version=xgb.__version__)
json.dump(dict(decision=dec, info=info), open(f'{OUT}/decision_values.json', 'w'), indent=1, default=float)
json.dump(fr, open(f'{OUT}/feature_ranges.json', 'w'), indent=1)
np.save(f'{OUT}/det_check_pred.npy', p1)
print(json.dumps(dict(decision={k: dec[k] for k in ('m9', 'm70', 'm9_raw', 'n_calib', 'm9_all_merges_info')}, info=info), indent=1, default=float))
