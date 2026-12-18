"""Refit the final model and compare predictions with the first fit (determinism)."""
import sys; sys.path.insert(0, '/tmp/r4/src')
from common import *
df = load(); b = fit(df, sorted(df.family.unique()), tag='refit')
p = b.predict(xgb.DMatrix(df[FEATS].to_numpy()[::97], nthread=4)); p1 = np.load('/tmp/r4/final/det_check_pred.npy')
b0 = xgb.Booster(); b0.load_model('/tmp/r4/final/genspot_xgb.json')
print('max |refit - first fit|', float(np.abs(p - p1).max()), 'saved model vs first fit', float(np.abs(b0.predict(xgb.DMatrix(df[FEATS].to_numpy()[::97])) - p1).max()))
