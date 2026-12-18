import sys, os, time, json
sys.dont_write_bytecode=True
sys.path.insert(0,'/mnt/project-files/co-app/model')
import numpy as np, pandas as pd
import genspot_common as gc, calibrate as cal
df, feats = gc.load_table('/mnt/project-files/co-app/data/features/rooms_v4.parquet')
P = pd.read_parquet('/mnt/project-files/co-app/model/validation/round3_v4/predictions/v4_xgb_nested.parquet')
print('rows', len(df), len(P), flush=True)
X = df[feats].to_numpy(np.float32); y = gc.to_log(df['y_peak_ppm'].to_numpy())
mono,_ = gc.monotone_vector(feats); hv = df['base_house'].to_numpy()
H='MH-A_(1)_23.prj'; K='DH-A_(1)_23.prj'
res={}
def fit(train):
    m=gc.make_model(cal.FIXED_PARAMS, cal.N_TREES, mono); m.fit(X[train], y[train]); return m
t0=time.time()
te=hv==H
m=fit(~te); p=m.predict(X[te]); s=P['outer'].to_numpy()[te]
res['outer_MH-A']={'max_abs_diff_log10':float(np.max(np.abs(p-s))),'mean_abs_diff':float(np.mean(np.abs(p-s))),'rmse_vs_truth_refit':float(np.sqrt(np.mean((p-y[te])**2))),'rmse_vs_truth_saved':float(np.sqrt(np.mean((s-y[te])**2)))}
print(res, time.time()-t0, flush=True)
ex=(hv==H)|(hv==K)
m=fit(~ex); tk=hv==K; p=m.predict(X[tk]); s=P['wo_'+H].to_numpy()[tk]
res['pair_MH-A+DH-A1_on_DH-A1']={'max_abs_diff_log10':float(np.max(np.abs(p-s))),'mean_abs_diff':float(np.mean(np.abs(p-s)))}
print(res, time.time()-t0, flush=True)
m=fit(np.ones(len(df),bool)); p=m.predict(X[te])
res['LEAKY_all6_on_MH-A']={'rmse_vs_truth':float(np.sqrt(np.mean((p-y[te])**2))),'mean_abs_diff_vs_saved_outer':float(np.mean(np.abs(p-P['outer'].to_numpy()[te])))}
print(res, time.time()-t0, flush=True)
json.dump(res, open('/tmp/audit/refit.json','w'), indent=1)
