"""Round 5 development: nested leave-one-FAMILY-out for one design (AH-B never loaded).
usage: run_lofo.py <name> <design D1|D2> <w_ah> [families: all|det]
'det' = the 3.0 baseline: 30 features, detached families only (round-4 'without townhouse rows' procedure)."""
import sys, itertools; sys.path.insert(0, '/tmp/r5/src')
from common import *
name, design, w_ah = sys.argv[1], sys.argv[2], float(sys.argv[3]); fams_arg = sys.argv[4] if len(sys.argv) > 4 else 'all'
feats = DESIGNS[design]; T0 = time.time()
df = load(feats + [f for f in FEATS30 if f not in feats] + ['f_gen_dist_house_m', 'f_wind_speed_ms'])
if fams_arg == 'det':
    df = df[df.family.isin(DET)].reset_index(drop=True); assert design == 'D1'
FAMS = sorted(df.family.unique()); print(name, design, w_ah, FAMS, flush=True)
inner = {}; m0 = df[df.merge_id == 0]
for A, B in itertools.combinations(FAMS, 2):
    tr = [h for h in FAMS if h not in (A, B)]
    b = cached(df, feats, tr, w_ah, f'{name}_pair_{A}_{B}')
    for G in (A, B):
        rows = m0[m0.family == G]
        inner[(frozenset((A, B)), G)] = spot_table(rows, predict_ppm(b, rows[feats].to_numpy()))
print('pairs done', f'{time.time()-T0:.0f}s', flush=True)
info = {'name': name, 'design': design, 'w_ah': w_ah, 'features': feats, 'families': FAMS, 'folds': {}}; allspots = []; allrooms = []
for H in FAMS:
    trainF = [h for h in FAMS if h != H]
    tr_rows = df[df.family.isin(trainF)]; te_rows = df[df.family == H]
    assert not set(tr_rows.base_house) & set(te_rows.base_house)
    inn = pd.concat([inner[(frozenset((H, G)), G)] for G in trainF]); assert H not in set(inn.family)
    m9 = {}; mi = {}
    for q in QS:
        m9[q], n, k = calib_m(inn, q); mi[str(q)] = dict(m9=m9[q], n_calib_spots=n, allowed_misses=k)
    lo, hi = ranges(tr_rows, feats); blk, by = blocked_rooms(te_rows, feats, lo, hi)
    b = cached(df, feats, trainF, w_ah, f'{name}_outer_{H}')
    pred = predict_ppm(b, te_rows[feats].to_numpy())
    s = spot_table(te_rows, pred, blk); s['fold'] = H
    for q in QS: s[f'm9_{q}'] = m9[q]
    r = te_rows[te_rows.merge_id == 0][['case_id', 'base_house', 'family', 'y_peak_ppm', 'y_peak_ppm_upper']].copy()
    r['pred'] = pred[(te_rows.merge_id == 0).to_numpy()]; allrooms.append(r)
    info['folds'][H] = dict(m9=mi, n_rooms_blocking=by, n_rooms_out_of_range=int(blk.sum()), n_test_rooms=len(te_rows), train_families=trainF)
    allspots.append(s); print(H, mi, by, f'{time.time()-T0:.0f}s', flush=True)
pd.concat(allspots, ignore_index=True).to_parquet(f'/tmp/r5/out/lofo_{name}_spots.parquet')
pd.concat(allrooms, ignore_index=True).to_parquet(f'/tmp/r5/out/lofo_{name}_rooms_m0.parquet')
info['runtime_s'] = time.time() - T0
json.dump(info, open(f'/tmp/r5/out/lofo_{name}_info.json', 'w'), indent=1, default=float); print('done', info['runtime_s'])
