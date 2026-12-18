import sys, os, itertools; sys.path.insert(0, '/tmp/blind/src')
from common import *
T0 = time.time()
df = load()
HOUSES = sorted(df.base_house.unique()); assert len(HOUSES) == 6
QS = [1.0, 0.15]; ALPHA9 = 0.001
blockfeat = {f: (RP['features'][f]['block_lower_below'], RP['features'][f]['block_lower_above']) for f in FEATS}
TOL = RP['tolerance_fraction_of_range']

def cached_model(train_houses, tag):
    fn = f'{CACHE}/{tag}.json'
    if os.path.exists(fn):
        b = xgb.Booster(); b.load_model(fn); return b
    b = fit(df, train_houses, tag=tag); b.save_model(fn); return b

def spot_table(rows, pred):
    """rows: room rows; pred: per-room ppm at 1 kg/h -> one row per (case_id, merge_id)"""
    t = rows[['case_id', 'merge_id', 'base_house', 'distance_m', 'f_wind_speed_ms', 'y_peak_ppm_upper']].copy()
    t['pred'] = pred
    g = t.groupby(['case_id', 'merge_id'], sort=True)
    s = g.agg(base_house=('base_house', 'first'), distance_m=('distance_m', 'first'), dist_max=('distance_m', 'max'),
              dist_min=('distance_m', 'min'), wind=('f_wind_speed_ms', 'max'),
              truth=('y_peak_ppm_upper', 'max'), pred=('pred', 'max'), n_rooms=('pred', 'size')).reset_index()
    assert (s.dist_max - s.dist_min).abs().max() < 1e-6
    return s.drop(columns=['dist_max', 'dist_min'])

def calib_m9(s, q):
    """smallest m such that among spots dist>=6.1 & truth*q>=9, share with pred*q*m<9 is <= ALPHA9"""
    sel = s[(s.distance_m >= 6.1) & (s.truth * q >= 9)]
    n = len(sel); k = int(np.floor(ALPHA9 * n))
    with np.errstate(divide='ignore'):
        r = np.where(sel.pred.to_numpy() * q > 0, 9.0 / (sel.pred.to_numpy() * q), np.inf)
    r = np.sort(r)[::-1]
    m = r[k]  # spots with r > m (strict misses) number <= k
    assert (r > m).sum() <= k and (r >= m).sum() > k
    return float(m), n, k

# ---- 15 pair models (train on 4 houses = all but {A,B}) -> inner predictions, merge 0 rows only
inner = {}   # (excluded pair frozenset, predicted house) -> spot table
m0 = df[df.merge_id == 0]
for A, B in itertools.combinations(HOUSES, 2):
    tr = [h for h in HOUSES if h not in (A, B)]
    b = cached_model(tr, f'pair_{HOUSES.index(A)}{HOUSES.index(B)}')
    for G in (A, B):
        rows = m0[m0.base_house == G]
        inner[(frozenset((A, B)), G)] = spot_table(rows, predict_ppm(b, rows[FEATS].to_numpy()))

results = {'folds': {}}
allspots = []
for H in HOUSES:
    trainH = [h for h in HOUSES if h != H]
    tr_rows = df[df.base_house.isin(trainH)]; te_rows = df[df.base_house == H]
    # leakage asserts
    assert not set(tr_rows.case_id.unique()) & set(te_rows.case_id.unique())
    assert not set(tr_rows.base_house.unique()) & set(te_rows.base_house.unique())
    # m9 from inner LOHO on the 5 training houses
    inn = pd.concat([inner[(frozenset((H, G)), G)] for G in trainH])
    assert H not in set(inn.base_house)
    m9 = {}; m9info = {}
    for q in QS:
        m9[q], n, k = calib_m9(inn, q); m9info[str(q)] = dict(m9=m9[q], n_calib_spots=n, allowed_misses=k)
    # ranges from training houses only (all merge ids)
    lo = tr_rows[FEATS].min().astype(np.float64); hi = tr_rows[FEATS].max().astype(np.float64)
    tol = TOL * (hi - lo)
    X = te_rows[FEATS].astype(np.float64)
    blk = np.zeros(len(te_rows), bool); blk_by = {}
    for f in FEATS:
        bb, ba = blockfeat[f]
        v = np.zeros(len(te_rows), bool)
        if bb: v |= (X[f] < lo[f] - tol[f]).to_numpy()
        if ba: v |= (X[f] > hi[f] + tol[f]).to_numpy()
        if v.any(): blk_by[f] = int(v.sum())
        blk |= v
    # distance-only rule cutoff from training houses
    trs = tr_rows.groupby(['case_id', 'merge_id']).agg(d=('distance_m', 'first'), t=('y_peak_ppm_upper', 'max')).reset_index()
    Dcut = {}
    for q in QS:
        for lab, ss in (('m0', trs[trs.merge_id == 0]), ('all', trs)):
            hot = ss[ss.t * q >= 9]
            Dcut[f'{lab}|{q}'] = float(np.nextafter(hot.d.max(), np.inf)) if len(hot) else 0.0
    # outer model
    b = cached_model(trainH, f'outer_{HOUSES.index(H)}')
    pred = predict_ppm(b, te_rows[FEATS].to_numpy())
    tmp = te_rows[['case_id', 'merge_id']].copy(); tmp['blk'] = blk
    s = spot_table(te_rows, pred)
    s = s.merge(tmp.groupby(['case_id', 'merge_id']).blk.any().rename('blocked').reset_index(), on=['case_id', 'merge_id'])
    s['fold'] = H
    for q in QS:
        qs = str(q); w = s.pred * q
        red = (s.distance_m < 0.9) | (w >= 9)
        green = (~red) & (s.distance_m >= 6.1) & (w * m9[q] < 9) & (s.wind <= 10) & (~s.blocked)
        s['level_' + qs] = np.where(red, 'RED', np.where(green, 'GREEN', 'YELLOW'))
        s['m9_' + qs] = m9[q]
        s['green_noblock_' + qs] = (~red) & (s.distance_m >= 6.1) & (w * m9[q] < 9) & (s.wind <= 10)
        for lab in ('m0', 'all'):
            s[f'dist_ok_{lab}_{qs}'] = s.distance_m >= Dcut[f'{lab}|{q}']
    results['folds'][H] = dict(m9=m9info, Dcut=Dcut, n_rooms_blocking=blk_by, n_rooms_out_of_range=int(blk.sum()),
                               n_test_rooms=len(te_rows), n_train_rows=len(tr_rows))
    allspots.append(s)
    print(H, m9info, Dcut, f'{time.time()-T0:.0f}s', flush=True)

S = pd.concat(allspots, ignore_index=True)
S.to_parquet('/tmp/blind/out/spot_predictions.parquet')
results['runtime_s'] = time.time() - T0
json.dump(results, open('/tmp/blind/out/fold_info.json', 'w'), indent=1, default=float)
print('done', results['runtime_s'])
