"""In-sample sanity (NOT a test): the 4.0 candidate + current rule on the 6 original v4 houses (they are in its training)."""
import json, sys, numpy as np, pandas as pd, xgboost as xgb; sys.path.insert(0, '/tmp/r4/src')
from common import spot_table
FO = json.load(open('/tmp/r4/ship/feature_order.json')); FEATS = FO['features']; M9 = FO['decision']['m9']; FR = FO['feature_ranges']; RP = FO['range_policy']
df = pd.read_parquet('/tmp/r4/data/rooms_v4.parquet', columns=['case_id', 'base_house', 'merge_id', 'distance_m', 'y_peak_ppm', 'y_peak_ppm_upper'] + FEATS)
df['family'] = df.base_house.str.split('_\\(').str[0]
b = xgb.Booster(); b.load_model('/tmp/r4/ship/genspot_xgb.json')
pred = np.clip(10 ** b.predict(xgb.DMatrix(df[FEATS].to_numpy(np.float32))).astype(float) - 0.05, 0, None)
blk = np.zeros(len(df), bool)
for f in FEATS:
    lo, hi = FR[f]['min'], FR[f]['max']; t = RP['tolerance_fraction_of_range'] * (hi - lo); e = RP['features'][f]
    if e['block_lower_below']: blk |= df[f].to_numpy(float) < lo - t
    if e['block_lower_above']: blk |= df[f].to_numpy(float) > hi + t
s = spot_table(df, pred); tmp = df[['case_id', 'merge_id']].assign(b=blk).groupby(['case_id', 'merge_id']).b.any().rename('blocked').reset_index()
s = s.merge(tmp, on=['case_id', 'merge_id'])
out = {}; BANDS = ['<9', '9-70', '>=70']
for sub, ss in (('merge 0', s[s.merge_id == 0]), ('all merges', s)):
    for q, k in ((1.0, '1'), (0.15, '0.15')):
        w = ss.pred * q; red = (ss.d_app < 0.9144) | (w >= 9); green = ~red & (ss.d_app >= 6.1) & (w * M9[k] < 9) & (ss.wind <= 10) & ~ss.blocked
        lev = np.where(red, 'RED', np.where(green, 'GREEN', 'YELLOW')); t = ss.truth * q
        band = np.where(t >= 70, '>=70', np.where(t >= 9, '9-70', '<9'))
        out[f'{sub}|{k}'] = pd.crosstab(band, lev).reindex(index=BANDS, columns=['RED', 'YELLOW', 'GREEN'], fill_value=0).to_dict(orient='index')
        out[f'{sub}|{k}']['blocked_rooms'] = int(blk.sum())
json.dump(out, open('/tmp/r4/out/sanity_v4_houses_in_sample.json', 'w'), indent=1); print(json.dumps(out, indent=0))
