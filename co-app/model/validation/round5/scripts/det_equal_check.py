"""Round 5: rebuild the 6 detached training houses' table (rooms_v4) with the v5 feature code
(shared_walls=True) and assert v5 == v4 exactly in every v4 column; the new shared-wall columns are 0."""
import sys, json, time, hashlib
sys.path.insert(0, '/tmp/r5/det/pipeline')
import pandas as pd, numpy as np, features as F
t0 = time.time()
sw = pd.read_parquet('/tmp/r5/data/sweep_v4.parquet')
v4 = pd.read_parquet('/tmp/r5/data/rooms_v4.parquet')
print('party sides', {h: F.party_sides(h) for h in sorted(sw.house_name.unique())})
t5 = F.build_table(sw, 4, merge_variants=3, geometry='app', shared_walls=True)
print('built', len(t5), 'rows', f'{time.time()-t0:.0f}s', flush=True)
assert len(t5) == len(v4), (len(t5), len(v4))
res = {'n_rows': len(t5), 'columns_compared': [], 'max_abs_diff': {}}
for c in v4.columns:
    a, b = t5[c], v4[c]
    if a.dtype.kind in 'fi':
        d = float(np.nanmax(np.abs(a.to_numpy(np.float64) - b.to_numpy(np.float64)))) if len(a) else 0.0
        res['max_abs_diff'][c] = d
        assert d == 0.0, (c, d)
    else:
        assert (a.astype(str).to_numpy() == b.astype(str).to_numpy()).all(), c
    res['columns_compared'].append(c)
for c in F.SHARED_FEATURES:
    assert (t5[c] == 0).all(), c
    res['new_column_' + c] = 'all 0'
res['result'] = 'PASS: v5 features == v4 features exactly (all %d v4 columns, %d rows); new columns all 0' % (len(v4.columns), len(v4))
res['rooms_v4_sha256'] = hashlib.sha256(open('/tmp/r5/data/rooms_v4.parquet', 'rb').read()).hexdigest()
res['runtime_s'] = time.time() - t0
json.dump(res, open('/tmp/r5/out/det_v5_equals_v4.json', 'w'), indent=1)
print(res['result'])
