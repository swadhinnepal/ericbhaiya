"""Shipped model 3.0 (genspot_xgb.json e52ba5b2..., shipped m9, ranges, range policy) on an AH table computed with
the v4 rule (shared walls = outside walls, what today's app computes). usage: score30.py <rooms table> <out spots>
<case_id offset>"""
import sys, json, hashlib; sys.path.insert(0, '/tmp/r5/src')
from common import *
tab, out, off = sys.argv[1], sys.argv[2], int(sys.argv[3])
FO = REC; FR = FO['feature_ranges']; M9 = FO['decision']['m9']
assert hashlib.sha256(open('/tmp/r5/data/genspot_xgb_3.0.json', 'rb').read()).hexdigest().startswith('e52ba5b2')
cols = ['case_id', 'base_house', 'merge_id', 'distance_m', 'y_peak_ppm', 'y_peak_ppm_upper'] + FEATS30
df = pd.read_parquet(tab, columns=cols); df['family'] = df.base_house.str.split('_\\(').str[0]; df['case_id'] += off
b = xgb.Booster(); b.load_model('/tmp/r5/data/genspot_xgb_3.0.json')
pred = predict_ppm(b, df[FEATS30].to_numpy(dtype=np.float32))
lo = pd.Series({f: FR[f]['min'] for f in FEATS30}); hi = pd.Series({f: FR[f]['max'] for f in FEATS30})
blk, by = blocked_rooms(df, FEATS30, lo, hi)
s = spot_table(df, pred, blk); s['fold'] = s.family; s['m9_1.0'] = M9['1']; s['m9_0.15'] = M9['0.15']
s.to_parquet(out)
r = df[df.merge_id == 0][['case_id', 'base_house', 'family', 'y_peak_ppm', 'y_peak_ppm_upper']].copy(); r['pred'] = pred[(df.merge_id == 0).to_numpy()]
r.to_parquet(out.replace('_spots', '_rooms_m0'))
print(out, len(s), 'blocking', by, 'families', sorted(s.family.unique()))
