"""Round 6 (copy of round-5 train_final.py; m9 STRATIFIED as pre-registered) final model: fit on all 6 training families (10 houses) with the chosen design; m9/m70 from the pooled
leave-one-family-out (outer) predictions of that design; feature ranges from all training rows (float64).
usage: train_final.py <lofo name> <design> <w_ah>. AH-B is never loaded."""
import sys, os, hashlib; sys.path.insert(0, '/tmp/r6/src')
from common import *
name, design, w_ah = sys.argv[1], sys.argv[2], float(sys.argv[3]); feats = DESIGNS[design]
OUT = '/tmp/r6/final'; os.makedirs(OUT, exist_ok=True)
df = load(feats + [f for f in FEATS30 if f not in feats])
FAMS = sorted(df.family.unique()); assert FAMS == ['AH-A', 'AH-C', 'DH-A', 'DH-B', 'DH-C', 'MH-A']
b = fit(df, feats, FAMS, w_ah, tag='final')
mp = f'{OUT}/genspot_xgb.json'; b.save_model(mp)
pall = b.predict(xgb.DMatrix(df[feats].to_numpy(), nthread=4)); lt = np.log10(df['y_peak_ppm'].to_numpy() + FLOOR)
train_rmse = float(np.sqrt(np.mean((pall - lt) ** 2)))
b2 = fit(df, feats, FAMS, w_ah, tag='final_refit_det_check')
p2 = b2.predict(xgb.DMatrix(df[feats].to_numpy()[::97], nthread=4)); det_diff = float(np.abs(p2 - pall[::97]).max())
S = pd.read_parquet(f'/tmp/r6/out/lofo_{name}_spots.parquet'); S0 = S[S.merge_id == 0]
dec = {'m9': {}, 'm70': {}, 'm9_raw': {}, 'm70_raw': {}, 'n_calib': {}, 'needed_per_family': {}, 'needed_per_house': {}}
for q, key in ((1.0, '1'), (0.15, '0.15')):
    m9, strata = calib_m_strat(S0, q, 9.0, ALPHA9); m9p, n9, k9 = calib_m(S0, q, 9.0, ALPHA9, True); m70, n70, k70 = calib_m(S0, q, 70.0, ALPHA70, False)
    dec.setdefault('m9_strata', {})[key] = strata; dec.setdefault('m9_pooled_round5_way_raw', {})[key] = m9p
    dec['m9_raw'][key] = m9; dec['m70_raw'][key] = m70
    dec['m9'][key] = round(m9 * 1.0001, 3); dec['m70'][key] = round(m70 * 1.0001, 3)
    dec['n_calib'][key] = dict(m9_spots=n9, m9_allowed_misses=k9, m70_spots=n70, m70_allowed_misses=k70)
    for col, grp in (('fold', 'needed_per_family'), ('base_house', 'needed_per_house')):
        dec[grp][key] = {}
        for g, ss in S0.groupby(col):
            e = {}
            for thr, far, nm in ((9.0, True, 'm9'), (70.0, False, 'm70')):
                sel = ss[((ss.distance_m >= 6.1) if far else True) & (ss.truth * q >= thr)]
                e[nm] = round(float((thr / (sel.pred * q)).max()), 2) if len(sel) else None
            dec[grp][key][g.replace('_23.prj', '')] = e
X = df[feats].astype(np.float64)
fr = {f: {'min': float(X[f].min()), 'p01': float(X[f].quantile(0.01)), 'p99': float(X[f].quantile(0.99)), 'max': float(X[f].max())} for f in feats}
info = dict(model_sha256=hashlib.sha256(open(mp, 'rb').read()).hexdigest(), train_rmse_log10=train_rmse, refit_max_abs_diff=det_diff,
            n_rows=int(len(df)), n_cases=int(df.case_id.nunique()), houses=sorted(df.base_house.unique()), families=FAMS,
            design=design, w_ah=w_ah, features=feats, lofo_name=name, xgboost_version=xgb.__version__)
json.dump(dict(decision=dec, info=info), open(f'{OUT}/decision_values.json', 'w'), indent=1, default=float)
json.dump(fr, open(f'{OUT}/feature_ranges.json', 'w'), indent=1)
print(json.dumps(dict(decision={k: dec[k] for k in ('m9', 'm70', 'm9_raw', 'n_calib')}, info=info), indent=1, default=float))
