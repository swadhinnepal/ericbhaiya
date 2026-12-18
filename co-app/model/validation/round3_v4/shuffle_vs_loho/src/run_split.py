# Usage: run_split.py A|B   A = shuffled row 5-fold, B = 5-fold grouped by case_id (houses mixed)
import sys, os, itertools; sys.path.insert(0, '/tmp/shuffle/src')
from common import *
S = sys.argv[1]; T0 = time.time()
df = load(); K = 5
rng = np.random.default_rng(20261217)
if S == 'A':
    fold = rng.permutation(np.arange(len(df)) % K)
elif S == 'B':
    cases = np.sort(df.case_id.unique()); perm = rng.permutation(len(cases))
    cf = pd.Series(perm % K, index=cases)
    fold = cf.loc[df.case_id].to_numpy()
else:
    raise SystemExit('A or B')
df['fold'] = fold
if S == 'B':
    assert df.groupby('case_id').fold.nunique().max() == 1
print(S, 'fold sizes', np.bincount(fold), flush=True)

def model(train_folds, tag):
    fn = f'{CACHE}/{S}_{tag}.json'
    if os.path.exists(fn):
        b = xgb.Booster(); b.load_model(fn); return b
    b = fit_mask(df, df.fold.isin(train_folds).to_numpy(), tag=f'{S}_{tag}'); b.save_model(fn); return b

# outer: OOF predictions for every row
oof = np.full(len(df), np.nan)
for k in range(K):
    b = model([j for j in range(K) if j != k], f'outer{k}')
    te = (df.fold == k).to_numpy()
    oof[te] = predict_ppm(b, df.loc[te, FEATS].to_numpy())
    print(f'outer {k} done {time.time()-T0:.0f}s', flush=True)
assert not np.isnan(oof).any()
out = df[['case_id', 'merge_id', 'base_house', 'fold', 'y_peak_ppm', 'y_peak_ppm_upper']].copy(); out['pred'] = oof
out.to_parquet(f'/tmp/shuffle/out/{S}_room_oof.parquet')

# inner: pair models (train on folds except {k,j}) predict merge-0 rows of fold j -> calibration for outer fold k
m0 = df[df.merge_id == 0]
innerpred = {}
for k, j in itertools.combinations(range(K), 2):
    b = model([f for f in range(K) if f not in (k, j)], f'pair{k}{j}')
    for G in (k, j):
        r = m0[m0.fold == G]
        innerpred[(frozenset((k, j)), G)] = pd.Series(predict_ppm(b, r[FEATS].to_numpy()), index=r.index)
    print(f'pair {k}{j} done {time.time()-T0:.0f}s', flush=True)
info = {}
for k in range(K):
    tr_idx = m0.index[m0.fold != k]
    p = pd.concat([innerpred[(frozenset((k, j)), j)] for j in range(K) if j != k]).loc[tr_idx]
    rows = m0.loc[tr_idx]
    # spots built from the training-part rooms only (for A some rooms of a spot sit in test fold k and are left out)
    s = spot_table(rows, p.to_numpy())
    m9, n, a = calib_m9(s)
    info[k] = dict(m9=m9, n_calib_spots=n, allowed_misses=a, n_inner_spots=len(s))
    print(S, 'fold', k, info[k], flush=True)
json.dump(dict(scheme=S, folds=info, fold_sizes=np.bincount(fold).tolist(), runtime_s=time.time()-T0),
          open(f'/tmp/shuffle/out/{S}_info.json', 'w'), indent=1)
print('done', time.time() - T0, flush=True)
