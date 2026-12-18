"""Round 6 development: nested leave-one-FAMILY-out for design D1s = round-5 D1 models (re-used from /tmp/r5/cache)
with STRATIFIED m9 (per fold: max of the detached-spot and townhouse-spot alpha-0.001 multipliers on the inner
predictions of its 5 training families). AH-B never loaded. Writes /tmp/r6/out/lofo_D1s_{spots,rooms_m0,info}."""
import sys, itertools; sys.path.insert(0, '/tmp/r6/src')
from common import *
name = 'D1s'; tagname = 'D1'; feats = DESIGNS['D1']; w_ah = 1.0; T0 = time.time()
df = load(feats + ['f_gen_dist_house_m', 'f_wind_speed_ms'])
FAMS = sorted(df.family.unique()); print(name, FAMS, flush=True)
inner = {}; m0 = df[df.merge_id == 0]
for A, B in itertools.combinations(FAMS, 2):
    fn = f'{CACHE}/{tagname}_pair_{A}_{B}.json'; assert os.path.exists(fn), fn
    b = xgb.Booster(); b.load_model(fn)
    for G in (A, B):
        rows = m0[m0.family == G]
        inner[(frozenset((A, B)), G)] = spot_table(rows, predict_ppm(b, rows[feats].to_numpy()))
print('pairs done', f'{time.time()-T0:.0f}s', flush=True)
info = {'name': name, 'design': 'D1 (round-5 models) + stratified m9', 'w_ah': w_ah, 'features': feats, 'families': FAMS, 'folds': {}}
allspots = []; allrooms = []; innerspots = []
for H in FAMS:
    trainF = [h for h in FAMS if h != H]
    tr_rows = df[df.family.isin(trainF)]; te_rows = df[df.family == H]
    assert not set(tr_rows.base_house) & set(te_rows.base_house)
    inn = pd.concat([inner[(frozenset((H, G)), G)] for G in trainF]); assert H not in set(inn.family)
    i2 = inn.copy(); i2['outer_fold'] = H; innerspots.append(i2)
    m9 = {}; mi = {}
    for q in QS:
        m9[q], strata = calib_m_strat(inn, q)
        mp, n, k = calib_m(inn, q)
        mi[str(q)] = dict(m9=m9[q], strata=strata, pooled_round5_way=dict(m9=mp, n_calib_spots=n, allowed_misses=k))
    lo, hi = ranges(tr_rows, feats); blk, by = blocked_rooms(te_rows, feats, lo, hi)
    fn = f'{CACHE}/{tagname}_outer_{H}.json'; assert os.path.exists(fn), fn
    b = xgb.Booster(); b.load_model(fn)
    pred = predict_ppm(b, te_rows[feats].to_numpy())
    s = spot_table(te_rows, pred, blk); s['fold'] = H
    for q in QS: s[f'm9_{q}'] = m9[q]
    r = te_rows[te_rows.merge_id == 0][['case_id', 'base_house', 'family', 'y_peak_ppm', 'y_peak_ppm_upper']].copy()
    r['pred'] = pred[(te_rows.merge_id == 0).to_numpy()]; allrooms.append(r)
    info['folds'][H] = dict(m9=mi, n_rooms_blocking=by, n_rooms_out_of_range=int(blk.sum()), n_test_rooms=len(te_rows), train_families=trainF)
    allspots.append(s); print(H, json.dumps(mi, default=float), by, f'{time.time()-T0:.0f}s', flush=True)
pd.concat(allspots, ignore_index=True).to_parquet(f'/tmp/r6/out/lofo_{name}_spots.parquet')
pd.concat(allrooms, ignore_index=True).to_parquet(f'/tmp/r6/out/lofo_{name}_rooms_m0.parquet')
pd.concat(innerspots, ignore_index=True).to_parquet(f'/tmp/r6/out/lofo_{name}_inner_spots.parquet')
info['runtime_s'] = time.time() - T0
json.dump(info, open(f'/tmp/r6/out/lofo_{name}_info.json', 'w'), indent=1, default=float); print('done', info['runtime_s'])
