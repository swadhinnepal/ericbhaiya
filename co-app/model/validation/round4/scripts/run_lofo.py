"""Round 4 development check: nested leave-one-FAMILY-out over the 6 training families (adapted from
revalidation_dec17/blind/src/run.py). AH-B is not in the table (asserted in load())."""
import sys, os, itertools; sys.path.insert(0, '/tmp/r4/src')
from common import *
T0 = time.time()
df = load()
FAMS = sorted(df.family.unique()); assert FAMS == ['AH-A', 'AH-C', 'DH-A', 'DH-B', 'DH-C', 'MH-A'], FAMS

def cached_model(train_fams, tag):
    fn = f'{CACHE}/{tag}.json'
    if os.path.exists(fn):
        b = xgb.Booster(); b.load_model(fn); return b
    b = fit(df, train_fams, tag=tag); b.save_model(fn); return b

inner = {}
m0 = df[df.merge_id == 0]
for A, B in itertools.combinations(FAMS, 2):
    tr = [h for h in FAMS if h not in (A, B)]
    b = cached_model(tr, f'pair_{A}_{B}')
    for G in (A, B):
        rows = m0[m0.family == G]
        inner[(frozenset((A, B)), G)] = spot_table(rows, predict_ppm(b, rows[FEATS].to_numpy()))
print('pairs done', f'{time.time()-T0:.0f}s', flush=True)

results = {'folds': {}}; allspots = []; allrooms = []
for H in FAMS:
    trainF = [h for h in FAMS if h != H]
    tr_rows = df[df.family.isin(trainF)]; te_rows = df[df.family == H]
    assert not set(tr_rows.case_id.unique()) & set(te_rows.case_id.unique())
    assert not set(tr_rows.base_house.unique()) & set(te_rows.base_house.unique())
    inn = pd.concat([inner[(frozenset((H, G)), G)] for G in trainF])
    assert H not in set(inn.family)
    m9 = {}; m9info = {}
    for q in QS:
        m9[q], n, k = calib_m(inn, q); m9info[str(q)] = dict(m9=m9[q], n_calib_spots=n, allowed_misses=k)
    lo, hi = ranges(tr_rows)
    blk, blk_by = blocked_rooms(te_rows, lo, hi)
    b = cached_model(trainF, f'outer_{H}')
    pred = predict_ppm(b, te_rows[FEATS].to_numpy())
    tmp = te_rows[['case_id', 'merge_id']].copy(); tmp['blk'] = blk
    s = spot_table(te_rows, pred)
    s = s.merge(tmp.groupby(['case_id', 'merge_id']).blk.any().rename('blocked').reset_index(), on=['case_id', 'merge_id'])
    s['fold'] = H
    for q in QS:
        qs = str(q)
        s['level_' + qs], s['green_noblock_' + qs] = levels(s, q, m9[q], 'd_app', 0.9144)
        s['level_sweepd_' + qs], _ = levels(s, q, m9[q], 'distance_m', 0.9)
        s['m9_' + qs] = m9[q]
    r = te_rows[te_rows.merge_id == 0][['case_id', 'base_house', 'family', 'y_peak_ppm', 'y_peak_ppm_upper', 'distance_m']].copy()
    r['pred'] = pred[(te_rows.merge_id == 0).to_numpy()]
    allrooms.append(r)
    results['folds'][H] = dict(m9=m9info, n_rooms_blocking=blk_by, n_rooms_out_of_range=int(blk.sum()),
                               n_test_rooms=len(te_rows), n_train_rows=len(tr_rows), train_families=trainF,
                               test_houses=sorted(te_rows.base_house.unique()))
    allspots.append(s)
    print(H, m9info, f'{time.time()-T0:.0f}s', flush=True)

S = pd.concat(allspots, ignore_index=True)
S.to_parquet('/tmp/r4/out/lofo_spot_predictions.parquet')
pd.concat(allrooms, ignore_index=True).to_parquet('/tmp/r4/out/lofo_room_predictions_m0.parquet')
results['runtime_s'] = time.time() - T0
json.dump(results, open('/tmp/r4/out/lofo_fold_info.json', 'w'), indent=1, default=float)
print('done', results['runtime_s'])
