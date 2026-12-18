import sys; sys.path.insert(0, '/tmp/shuffle/src')
from common import *
from scipy.stats import spearmanr
O = '/tmp/shuffle/out'
df = load()[['case_id', 'merge_id', 'base_house', 'distance_m', 'f_wind_speed_ms', 'y_peak_ppm', 'y_peak_ppm_upper']]
NAMES = {'A': 'A shuffled rows', 'B': 'B shuffled cases', 'C': 'C leave-one-house-out'}
R = {'schemes': {}}
L = lambda x: np.log10(x + FLOOR)

def acc(y, p):
    d = L(p) - L(y); f = 10 ** np.abs(d)
    return dict(n=int(len(y)), rmse_log10=float(np.sqrt(np.mean(d ** 2))), median_factor=float(np.median(f)),
                p90_factor=float(np.quantile(f, 0.9)), spearman=float(spearmanr(y, p).statistic),
                median_bias_factor=float(10 ** np.median(d)))

def safety(s, m9):
    lv = levels(s, m9); g = lv == 'GREEN'; t = s.truth.to_numpy()
    return dict(n_spots=int(len(s)), n_green=int(g.sum()), n_red=int((lv == 'RED').sum()), n_yellow=int((lv == 'YELLOW').sum()),
                n_truth_ge9=int((t >= 9).sum()), n_truth_ge70=int((t >= 70).sum()), n_truth_lt9=int((t < 9).sum()),
                green_truth_ge70=int((g & (t >= 70)).sum()), green_truth_ge9=int((g & (t >= 9)).sum()),
                green_truth_lt9=int((g & (t < 9)).sum()),
                green_share_of_lt9=float((g & (t < 9)).sum() / max((t < 9).sum(), 1)))

spots = {}
for S in 'ABC':
    r = pd.read_parquet(f'{O}/{S}_room_oof.parquet'); info = json.load(open(f'{O}/{S}_info.json'))
    assert (r.case_id.to_numpy() == df.case_id.to_numpy()).all()
    p = r.pred.to_numpy(); y = df.y_peak_ppm.to_numpy()
    room = acc(y, p)
    sp = spot_table(df, p)
    spot = acc(sp.truth_c.to_numpy(), sp.pred.to_numpy())
    # error vs truth bands (room level, central truth)
    bands = {}
    for lab, lo, hi in (('<9', -1, 9), ('9-70', 9, 70), ('>=70', 70, np.inf)):
        k = (y >= lo) & (y < hi) if lo >= 0 else (y < hi)
        d = L(p[k]) - L(y[k])
        bands[lab] = dict(n=int(k.sum()), median_factor=float(np.median(10 ** np.abs(d))), p90_factor=float(np.quantile(10 ** np.abs(d), .9)),
                          median_bias_factor=float(10 ** np.median(d)))
    byh = {}
    for H in sorted(df.base_house.unique()):
        k = (df.base_house == H).to_numpy(); ks = (sp.base_house == H).to_numpy()
        byh[H] = dict(room=acc(y[k], p[k]), spot=acc(sp.truth_c[ks].to_numpy(), sp.pred[ks].to_numpy()))
    # safety: merge 0 spots, upper truth, per-fold m9 sized inside the training part
    s0 = sp[sp.merge_id == 0].reset_index(drop=True)
    fm9 = {str(k): v['m9'] for k, v in info['folds'].items()}
    rr = r[r.merge_id == 0]
    sf = rr.groupby(['case_id', 'merge_id']).fold.agg(lambda x: max(fm9[str(f)] for f in set(x)))  # A: rooms of one spot can sit in several folds -> largest m9 of those folds
    s0['m9'] = sf.loc[list(zip(s0.case_id, s0.merge_id))].to_numpy()
    saf = safety(s0, s0.m9.to_numpy())
    pooled = calib_m9(s0)  # the single m9 one would size from this scheme's own out-of-fold predictions
    R['schemes'][S] = dict(name=NAMES[S], room=room, spot=spot, room_by_truth_band=bands, by_house=byh,
                           m9_per_fold=fm9, m9_pooled_oof=dict(m9=pooled[0], n_calib_spots=pooled[1], allowed_misses=pooled[2]),
                           safety_nested=saf)
    spots[S] = s0
    print(S, room, spot, saf, fm9, pooled, flush=True)

# cross: shuffled-split-sized m9 applied to LOHO predictions
C = spots['C']; cross = {}
for S in 'ABC':
    for lab, m in (('pooled_oof', R['schemes'][S]['m9_pooled_oof']['m9']), ('max_fold', max(R['schemes'][S]['m9_per_fold'].values())),
                   ('median_fold', float(np.median(list(R['schemes'][S]['m9_per_fold'].values()))))):
        cross[f'{S}_{lab}'] = dict(m9=m, **safety(C, m))
cross['shipping_67.774'] = dict(m9=67.774, **safety(C, 67.774))
cross['LOHO_per_fold_nested'] = dict(m9='per fold', **R['schemes']['C']['safety_nested'])
# greens on LOHO with A/B m9: by house
for S in 'AB':
    m = R['schemes'][S]['m9_pooled_oof']['m9']; lv = levels(C, m); g = lv == 'GREEN'
    cross[f'{S}_pooled_oof']['by_house_green_ge9'] = {H: int((g & (C.truth >= 9) & (C.base_house == H)).sum()) for H in sorted(C.base_house.unique())}
    cross[f'{S}_pooled_oof']['by_house_green_ge70'] = {H: int((g & (C.truth >= 70) & (C.base_house == H)).sum()) for H in sorted(C.base_house.unique())}
    cross[f'{S}_pooled_oof']['worst_misses'] = C[g & (C.truth >= 9)].sort_values('truth', ascending=False).head(10)[
        ['case_id', 'base_house', 'distance_m', 'wind', 'truth', 'pred']].to_dict('records')
R['cross_m9_on_LOHO_predictions'] = cross
R['notes'] = dict(range_policy='skipped in all three schemes (green needs distance>=6.1 m, worst x m9 < 9, wind <= 10 only)',
                  red='distance_m < 0.9144 or worst pred >= 9 ppm', kg_per_h=1.0, alpha9=ALPHA9,
                  accuracy_truth='central y_peak_ppm; rooms = all merge levels; spots = (case_id, merge_id) worst room',
                  safety_truth='y_peak_ppm_upper, merge_id 0 spots only',
                  A_spots='under a row split a spot\'s rooms are predicted by different fold models; spot worst = max over rooms of out-of-fold preds; the spot uses the largest m9 of the folds its rooms fall in',
                  inner_A_B='m9 for outer fold k sized from 10 pair models (trained on 3 of 5 folds) predicting the other training folds; for A, inner spots are built only from the training-part rooms')
json.dump(R, open(f'{O}/results.json', 'w'), indent=1, default=lambda o: o.item() if hasattr(o, 'item') else str(o))
print(json.dumps(cross, indent=1, default=str))
