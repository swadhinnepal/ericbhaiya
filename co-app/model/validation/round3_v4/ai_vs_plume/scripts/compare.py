"""AI (XGBoost, round 3 / v4) vs plume-formula-only baselines, nested leave-one-house-out.
Reuses blind/src/common.py (load, predict_ppm) and its cached LOHO models (/tmp/blind/out/cache:
outer_i = trained on all houses but house i; pair_ij = trained on all but houses i and j).
Every baseline is fitted per fold on the training houses only (outer: 5 houses; inner for m9: 4 houses)."""
import sys, os, json, itertools, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import *          # load, predict_ppm, FEATS, FLOOR, CACHE, xgb, np, pd
from scipy.stats import spearmanr

T0 = time.time()
OUT = sys.argv[1] if len(sys.argv) > 1 else '/tmp/plumecmp/out'
SAVED = '/mnt/project-files/co-app/model/validation/round3_v4/revalidation_dec17/blind/spot_predictions.parquet'
PLUME = [f for f in FEATS if f.startswith('f_plume_')]; assert len(PLUME) == 8
FFLOOR = 0.05    # floor added to every plume feature before log10 (same as the target floor; flux is m2*ppm)
RED_D = 0.9144; GREEN_D = 6.1; WIND_MAX = 10.0; LINE = 9.0
QS = [1.0, 0.15]; ALPHAS = [0.001, 0.0]
METHODS = ['AI', 'P1', 'P2', 'P3']

df = load()
df['y_peak_ppm_upper'] = df['y_peak_ppm_upper'].astype(np.float64)
HOUSES = sorted(df.base_house.unique()); assert len(HOUSES) == 6
LOGP = {f: np.log10(df[f].to_numpy(np.float64) + FFLOOR) for f in PLUME}
LOGD = np.log10(df['distance_m'].to_numpy(np.float64))
WIND = df['f_wind_speed_ms'].to_numpy(np.float64)
YLOG = np.log10(df['y_peak_ppm'].to_numpy(np.float64) + FLOOR)
HOUSE = df['base_house'].to_numpy()

def ols(X, y):
    X1 = np.column_stack([np.ones(len(y)), X]); c, *_ = np.linalg.lstsq(X1, y, rcond=None)
    return c, float(np.sqrt(np.mean((X1 @ c - y) ** 2)))

def to_ppm(p): return np.clip(10.0 ** p - FLOOR, 0, None)

def fit_baselines(train_houses):
    """returns {method: predictor(idx) -> ppm} plus info, fitted on rows of train_houses (all merge ids)"""
    tr = np.isin(HOUSE, train_houses); y = YLOG[tr]
    # P1: best single plume feature by training-house RMSE (log10 space)
    fits = {f: ols(LOGP[f][tr][:, None], y) for f in PLUME}
    best = min(fits, key=lambda f: fits[f][1]); c1 = fits[best][0]
    # P2: all 8 log plume features + log distance + wind
    X2 = lambda idx: np.column_stack([LOGP[f][idx] for f in PLUME] + [LOGD[idx], WIND[idx]])
    c2, r2 = ols(X2(tr), y)
    pred = {'P1': lambda idx: to_ppm(c1[0] + c1[1] * LOGP[best][idx]),
            'P2': lambda idx: to_ppm(np.column_stack([np.ones(idx.sum() if idx.dtype == bool else len(idx)), X2(idx)]) @ c2),
            'P3': lambda idx: df['f_plume_room_max_ppm'].to_numpy(np.float64)[idx]}
    info = dict(P1_feature=best, P1_coef=c1.tolist(), P1_train_rmse=fits[best][1],
                P1_all_train_rmse={f: fits[f][1] for f in PLUME}, P2_coef=c2.tolist(), P2_train_rmse=r2,
                P2_terms=['const'] + [f'log10({f}+0.05)' for f in PLUME] + ['log10(distance_m)', 'wind_ms'])
    return pred, info

def ai_model(tag):
    b = xgb.Booster(); b.load_model(f'{CACHE}/{tag}.json'); return b

def spot_table(mask, pred):
    t = df.loc[mask, ['case_id', 'merge_id', 'base_house', 'distance_m', 'f_wind_speed_ms', 'y_peak_ppm', 'y_peak_ppm_upper']].copy()
    t['pred'] = pred
    s = t.groupby(['case_id', 'merge_id'], sort=True).agg(
        base_house=('base_house', 'first'), distance_m=('distance_m', 'first'), wind=('f_wind_speed_ms', 'max'),
        truth=('y_peak_ppm_upper', 'max'), truth_c=('y_peak_ppm', 'max'), pred=('pred', 'max'), n_rooms=('pred', 'size')).reset_index()
    return s

def calib_m9(s, q, alpha):
    sel = s[(s.distance_m >= GREEN_D) & (s.truth * q >= LINE)]
    n = len(sel); k = int(np.floor(alpha * n))
    p = sel.pred.to_numpy() * q
    with np.errstate(divide='ignore'):
        r = np.where(p > 0, LINE / p, np.inf)
    r = np.sort(r)[::-1]; m = float(r[k])
    assert (r > m).sum() <= k
    return m, n, k

# ---------------- inner predictions (merge 0 of each held-out pair, models fitted on the other 4) -------------
m0 = (df.merge_id == 0).to_numpy()
inner = {M: {} for M in METHODS}; inner_info = {}
for A, B in itertools.combinations(HOUSES, 2):
    tr4 = [h for h in HOUSES if h not in (A, B)]
    bp, info = fit_baselines(tr4); inner_info[f'{A}|{B}'] = info
    b = ai_model(f'pair_{HOUSES.index(A)}{HOUSES.index(B)}')
    for G in (A, B):
        idx = m0 & (HOUSE == G)
        inner['AI'][(A, B, G)] = spot_table(idx, predict_ppm(b, df.loc[idx, FEATS].to_numpy()))
        for M in ('P1', 'P2', 'P3'):
            inner[M][(A, B, G)] = spot_table(idx, bp[M](idx))
print(f'inner done {time.time()-T0:.0f}s', flush=True)

# ---------------- outer predictions (room level, every row) -------------
room_pred = {M: np.full(len(df), np.nan) for M in METHODS}
outer_info = {}
for i, H in enumerate(HOUSES):
    tr5 = [h for h in HOUSES if h != H]; te = HOUSE == H
    bp, info = fit_baselines(tr5); outer_info[H] = info
    room_pred['AI'][te] = predict_ppm(ai_model(f'outer_{i}'), df.loc[te, FEATS].to_numpy())
    for M in ('P1', 'P2', 'P3'):
        room_pred[M][te] = bp[M](te)
    print(H, 'P1 ->', info['P1_feature'], f'{time.time()-T0:.0f}s', flush=True)
assert all(np.isfinite(v).all() for v in room_pred.values())

saved = pd.read_parquet(SAVED)
allmask = np.ones(len(df), bool)
spots = {M: spot_table(allmask, room_pred[M]) for M in METHODS}
for M in METHODS:
    spots[M] = spots[M].merge(saved[['case_id', 'merge_id', 'blocked', 'fold', 'pred']].rename(columns={'pred': 'pred_saved'}),
                              on=['case_id', 'merge_id'], how='left', validate='1:1')
    assert spots[M].blocked.notna().all()
chk = spots['AI']; rel = np.abs(chk.pred - chk.pred_saved) / np.maximum(chk.pred_saved, 1e-9)
print('AI spot pred vs saved blind predictions: max rel diff', rel.max(), flush=True)
assert rel.max() < 1e-4, 'cached AI models do not reproduce the saved blind predictions'

# ---------------- accuracy metrics -------------
def acc(pred, truth):
    d = np.abs(np.log10(pred + FLOOR) - np.log10(truth + FLOOR))
    return dict(n=int(len(d)), median_factor=float(10 ** np.median(d)), p90_factor=float(10 ** np.quantile(d, 0.9)),
                rmse_log10=float(np.sqrt(np.mean((np.log10(pred + FLOOR) - np.log10(truth + FLOOR)) ** 2))),
                bias_log10=float(np.median(np.log10(pred + FLOOR) - np.log10(truth + FLOOR))),
                spearman=float(spearmanr(pred, truth).statistic))

R = {'settings': dict(red_distance_m=RED_D, green_distance_m=GREEN_D, wind_max=WIND_MAX, line_ppm=LINE, alphas=ALPHAS, qs=QS,
                      plume_feature_floor=FFLOOR, target_floor=FLOOR, plume_features=PLUME),
     'fit_info': dict(outer=outer_info, inner=inner_info), 'accuracy': {}, 'safety': {}}
ytrue = df['y_peak_ppm'].to_numpy(np.float64); yup = df['y_peak_ppm_upper'].to_numpy(np.float64)
for M in METHODS:
    a = {}
    for lab, mk in (('room_m0_central', m0), ('room_all_central', allmask)):
        a[lab] = {'pooled': acc(room_pred[M][mk], ytrue[mk])}
        a[lab]['per_house'] = {H: acc(room_pred[M][mk & (HOUSE == H)], ytrue[mk & (HOUSE == H)]) for H in HOUSES}
    s = spots[M]
    for lab, sub in (('spot_m0_central', s[s.merge_id == 0]), ('spot_all_central', s)):
        a[lab] = {'pooled': acc(sub.pred.to_numpy(), sub.truth_c.to_numpy()),
                  'per_house': {H: acc(sub.pred[sub.base_house == H].to_numpy(), sub.truth_c[sub.base_house == H].to_numpy()) for H in HOUSES}}
    sub = s[s.merge_id == 0]
    a['spot_m0_upper'] = {'pooled': acc(sub.pred.to_numpy(), sub.truth.to_numpy()),
                          'per_house': {H: acc(sub.pred[sub.base_house == H].to_numpy(), sub.truth[sub.base_house == H].to_numpy()) for H in HOUSES}}
    R['accuracy'][M] = a
print(f'accuracy done {time.time()-T0:.0f}s', flush=True)

# ---------------- safety side (three-level rule, nested m9) -------------
levels = {}
for M in METHODS:
    R['safety'][M] = {}
    s = spots[M]
    for alpha in ALPHAS:
        for q in QS:
            key = f'alpha={alpha}|q={q}'
            lev = pd.Series('', index=s.index); lev_nb = lev.copy(); m9s = {}
            for H in HOUSES:
                inn = pd.concat([inner[M][(min(H, G), max(H, G), G)] for G in HOUSES if G != H])
                assert H not in set(inn.base_house)
                m9, n, k = calib_m9(inn, q, alpha); m9s[H] = dict(m9=m9, n_calib=n, allowed_misses=k)
                f = (s.base_house == H).to_numpy(); w = s.pred[f] * q
                red = (s.distance_m[f] < RED_D) | (w >= LINE)
                g_nb = (~red) & (s.distance_m[f] >= GREEN_D) & (w * m9 < LINE) & (s.wind[f] <= WIND_MAX)
                green = g_nb & (~s.blocked[f].astype(bool))
                lev[f] = np.where(red, 'RED', np.where(green, 'GREEN', 'YELLOW'))
                lev_nb[f] = np.where(red, 'RED', np.where(g_nb, 'GREEN', 'YELLOW'))
            levels[(M, key)] = lev
            out = {'m9_per_fold': m9s}
            for pol, L in (('with_range_policy', lev), ('no_range_policy', lev_nb)):
                mk = (s.merge_id == 0).to_numpy(); t = s.truth.to_numpy()[mk] * q; LL = L.to_numpy()[mk]; hh = s.base_house.to_numpy()[mk]
                def tally(sel):
                    tt, l = t[sel], LL[sel]
                    return dict(n=int(len(tt)), n_ge70=int((tt >= 70).sum()), n_ge9=int((tt >= 9).sum()), n_lt9=int((tt < 9).sum()),
                                green_ge70=int(((l == 'GREEN') & (tt >= 70)).sum()), green_ge9=int(((l == 'GREEN') & (tt >= 9)).sum()),
                                green_lt9=int(((l == 'GREEN') & (tt < 9)).sum()),
                                red_ge70=int(((l == 'RED') & (tt >= 70)).sum()), yellow_ge70=int(((l == 'YELLOW') & (tt >= 70)).sum()),
                                red_lt9=int(((l == 'RED') & (tt < 9)).sum()), red_ge9=int(((l == 'RED') & (tt >= 9)).sum()),
                                green_all=int((l == 'GREEN').sum()))
                out[pol] = {'pooled': tally(np.ones(len(t), bool)), 'per_house': {H: tally(hh == H) for H in HOUSES}}
            R['safety'][M][key] = out
# check the recomputed AI levels against the saved blind levels (saved used red distance < 0.9 m)
s = spots['AI']; mk = s.distance_m >= RED_D
for q in QS:
    same = (levels[('AI', f'alpha=0.001|q={q}')][mk].to_numpy() == saved.set_index(['case_id', 'merge_id']).loc[
        list(zip(s.case_id[mk], s.merge_id[mk])), f'level_{q}'].to_numpy()).mean()
    R.setdefault('checks', {})[f'AI_levels_match_saved_q={q}_(spots>=0.9144m)'] = float(same)
    print('AI level match vs saved', q, same, flush=True)
R['checks']['AI_spot_pred_max_rel_diff_vs_saved'] = float(rel.max())
R['runtime_s'] = time.time() - T0
json.dump(R, open(f'{OUT}/results_raw.json', 'w'), indent=1, default=float)
pd.concat([spots[M].assign(method=M) for M in METHODS]).drop(columns=['pred_saved']).to_parquet(f'{OUT}/spots_all_methods.parquet')
print('done', R['runtime_s'])
