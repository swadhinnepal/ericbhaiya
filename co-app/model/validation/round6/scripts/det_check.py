"""Round 6: check that the re-used round-5 D1 model files are what a fresh fit gives (refit one pair model)."""
import sys; sys.path.insert(0, '/tmp/r6/src')
from common import *
feats = DESIGNS['D1']; df = load(feats)
FAMS = sorted(df.family.unique()); A, B = 'AH-A', 'DH-B'; tr = [h for h in FAMS if h not in (A, B)]
b_new = fit(df, feats, tr, 1.0, tag='refit_check')
b_old = xgb.Booster(); b_old.load_model(f'{CACHE}/D1_pair_{A}_{B}.json')
X = df[df.family.isin([A, B])][feats].to_numpy()
d = float(np.abs(b_new.predict(xgb.DMatrix(X, nthread=4)) - b_old.predict(xgb.DMatrix(X, nthread=4))).max())
res = dict(pair=[A, B], train_families=tr, n_rows_checked=int(len(X)), max_abs_diff_log10=d, passed=d <= 1e-6, xgboost=xgb.__version__)
json.dump(res, open('/tmp/r6/out/reuse_check.json', 'w'), indent=1); print(res)
