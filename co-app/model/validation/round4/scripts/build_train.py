"""Round 4: build the training table = rooms_v4 (6 houses) + AH-A_(1), AH-A_(2), AH-C_(1), AH-C_(2).
AH-B (held-out family) rows are dropped here and never written to the training table."""
import json, hashlib, numpy as np, pandas as pd
V4 = '/tmp/r4/data/rooms_v4.parquet'; AH = '/tmp/r4/data/rooms_frozen_ah.parquet'
OUT = '/tmp/r4/data/rooms_r4_train.parquet'
HELD_OUT_FAMILY = 'AH-B'
AH_OFFSET = 1_000_000

def family(h): return h.split('_(')[0]

v = pd.read_parquet(V4); a = pd.read_parquet(AH)
assert list(v.columns) == list(a.columns), 'column order/names differ'
assert all(v[c].dtype == a[c].dtype for c in v.columns), 'dtypes differ'
assert v.case_id.max() < AH_OFFSET
a = a[a.base_house.map(family) != HELD_OUT_FAMILY].copy()
assert not a.base_house.str.startswith('AH-B').any()
a['case_id'] = a['case_id'] + AH_OFFSET
v['source'] = 'rooms_v4'; a['source'] = 'rooms_frozen_ah'
df = pd.concat([v, a], ignore_index=True)
df['family'] = df.base_house.map(family)
assert not (df.family == HELD_OUT_FAMILY).any()
# label definition check: upper = max(central, cautious) in both sources
for s, g in df.groupby('source'):
    d = (g.y_peak_ppm_upper - np.maximum(g.y_peak_ppm, g.y_peak_ppm_cautious)).abs().max()
    print(s, 'max |upper - max(central,cautious)|', d, 'rows', len(g), 'cases', g.case_id.nunique(), 'NaN', int(g.isna().sum().sum()))
assert df.groupby(['case_id', 'merge_id']).base_house.nunique().max() == 1
df.to_parquet(OUT, index=False)
info = {'rows': len(df), 'cases': int(df.case_id.nunique()), 'houses': sorted(df.base_house.unique()),
        'families': sorted(df.family.unique()), 'held_out_family': HELD_OUT_FAMILY, 'ah_case_id_offset': AH_OFFSET,
        'per_house': df.groupby('base_house').agg(rows=('case_id', 'size'), cases=('case_id', 'nunique')).to_dict(orient='index'),
        'sha256': hashlib.sha256(open(OUT, 'rb').read()).hexdigest(),
        'inputs_sha256': {V4: hashlib.sha256(open(V4, 'rb').read()).hexdigest(), AH: hashlib.sha256(open(AH, 'rb').read()).hexdigest()}}
json.dump(info, open('/tmp/r4/out/train_table.json', 'w'), indent=1)
print(json.dumps(info, indent=1))
