"""Round 5: training table = rooms_v4 (6 detached houses; v5 features == v4, new columns 0) + AH-A, AH-C (front/back
sweep, v5 features). AH-B is not in it (separate held-out files)."""
import json, hashlib, numpy as np, pandas as pd
V4 = '/tmp/r5/data/rooms_v4.parquet'; AH = '/tmp/r5/data/rooms_ah_v5_train.parquet'
OUT = '/tmp/r5/data/rooms_r5_train.parquet'; OFF = 1_000_000
SH = ['f_house_shared_wall_len_m', 'f_room_shared_wall_len_m']
v = pd.read_parquet(V4); a = pd.read_parquet(AH)
for c in SH: v[c] = 0.0
v = v[list(a.columns)]
assert all(v[c].dtype == a[c].dtype for c in v.columns if c != 'merge_kind'), [(c, v[c].dtype, a[c].dtype) for c in v.columns if v[c].dtype != a[c].dtype]
assert not a.base_house.str.startswith('AH-B').any()
a['case_id'] += OFF; assert v.case_id.max() < OFF
v['source'] = 'rooms_v4'; a['source'] = 'rooms_ah_v5_train'
df = pd.concat([v, a], ignore_index=True)
df['family'] = df.base_house.str.split('_\\(').str[0]
assert sorted(df.family.unique()) == ['AH-A', 'AH-C', 'DH-A', 'DH-B', 'DH-C', 'MH-A']
for s, g in df.groupby('source'):
    print(s, 'upper check', (g.y_peak_ppm_upper - np.maximum(g.y_peak_ppm, g.y_peak_ppm_cautious)).abs().max(), 'rows', len(g), 'NaN', int(g.isna().sum().sum()))
df.to_parquet(OUT, index=False)
info = {'rows': len(df), 'cases': int(df.case_id.nunique()), 'families': sorted(df.family.unique()), 'ah_case_id_offset': OFF,
        'per_house': df.groupby('base_house').agg(rows=('case_id', 'size'), cases=('case_id', 'nunique')).to_dict(orient='index'),
        'sha256': hashlib.sha256(open(OUT, 'rb').read()).hexdigest(),
        'inputs_sha256': {p: hashlib.sha256(open(p, 'rb').read()).hexdigest() for p in (V4, AH)}}
json.dump(info, open('/tmp/r5/out/train_table.json', 'w'), indent=1); print(json.dumps(info, indent=1)[:1500])
