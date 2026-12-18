"""Score the paired-spot runs with the SHIPPED model and SHIPPED plain rule (F1-G). Pre-registered in ../PREREGISTRATION.md.
Usage: python -I score_pairs.py <rooms_glob> <sweep_glob> <out_dir> <n_settings_planned>
No tuning of anything here: model, m9, 9 ppm line, 20 ft floor, range policy are the shipped ones (as frozen_house/scripts/score.py)."""
import sys, json, glob, hashlib, math
import numpy as np, pandas as pd, xgboost as xgb

ROOMS_GLOB, SWEEP_GLOB, OUT, N_PLANNED = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
M = '/mnt/project-files/co-app/model/'
sha = lambda p: hashlib.sha256(open(p, 'rb').read()).hexdigest()
FO = json.load(open(M + 'feature_order.json'))
FEATS = FO['features']; FLOOR = float(FO['target']['ppm_floor'])
DEC = FO['decision']; RP = FO['range_policy']; FR = FO['feature_ranges']
M9TAB = {float(k): float(v) for k, v in DEC['m9'].items()}
RED_D = float(DEC['app_rule']['red']['min_distance_m']); RED_PPM = float(DEC['app_rule']['red']['high_risk_ppm'])
GREEN_D = float(DEC['app_rule']['green']['min_distance_m']); MAXWIND = float(DEC['app_rule']['green']['max_wind_ms'])
TOL = float(RP['tolerance_fraction_of_range'])
K_SHIPPED = float(DEC['app_rule']['red']['red_trigger_factor'])      # RED when worst x q x k >= 9 ppm (k = 3 since 2026-12-17 evening)
assert (RED_D, RED_PPM, GREEN_D, MAXWIND, K_SHIPPED) == (0.9144, 9.0, 6.1, 10.0, 3.0)
HASHES = {'genspot_xgb.json': sha(M + 'genspot_xgb.json'), 'feature_order.json': sha(M + 'feature_order.json')}
assert HASHES['genspot_xgb.json'] == 'e52ba5b2c7b1b2498543f4cda3b6cf541a51a4f3ea2c573bfd581f31eae97cdc'
assert HASHES['feature_order.json'] == 'ebfa04f1b4bb4c541036c4602bcd59edab606e15674a3f06bd6967d0855e4b5f'
QS = (1.0, 3.0)
def m9_for(q):                                  # CoreMLPredictor.multiplier: table value at exactly 1 (or 0.15), else the largest
    for k, v in M9TAB.items():
        if abs(k - q) < 1e-6: return max(1.0, v)
    return max(1.0, max(M9TAB.values()))
assert abs(m9_for(1.0) - 67.774) < 1e-9 and abs(m9_for(3.0) - 132.271) < 1e-9
BOOT, BOOT_SEED = 10000, 20261218
TRAIN = {'DH-A_(1)_23.prj', 'DH-A_(2)_23.prj', 'DH-B_(1)_23.prj', 'DH-B_(2)_23.prj', 'DH-C_(1)_23.prj', 'MH-A_(1)_23.prj'}

# ---------------- load
SW = pd.concat([pd.read_parquet(f, columns=['case_id', 'pair_id', 'pair_slot', 'base_house', 'status', 'error', 'gen_side_azm', 'wind_speed', 'wind_dir', 'distance_m', 'n_windows']) for f in sorted(glob.glob(SWEEP_GLOB))], ignore_index=True)
R = pd.concat([pd.read_parquet(f) for f in sorted(glob.glob(ROOMS_GLOB))], ignore_index=True)
assert not (set(R.base_house) & TRAIN), 'training house in table'
n_runs = len(SW); failed = SW[SW.status != 'ok']
n_bad_label = int((~np.isfinite(R.y_peak_ppm_upper)).sum())
bad_cases = set(failed.case_id) | set(R.case_id[~np.isfinite(R.y_peak_ppm_upper)])
R = R[~R.case_id.isin(bad_cases)].reset_index(drop=True)
X32 = R[FEATS].to_numpy(dtype=np.float32); assert np.isfinite(X32).all()
B = xgb.Booster(); B.load_model(M + 'genspot_xgb.json')
raw = B.predict(xgb.DMatrix(X32))
R['pred'] = np.clip(10.0 ** raw.astype(np.float64) - FLOOR, 0, None)
Xd = X32.astype(np.float64); blk = np.zeros(len(R), bool)
for j, f in enumerate(FEATS):
    lo, hi = FR[f]['min'], FR[f]['max']; tol = TOL * (hi - lo); p = RP['features'][f]
    if p['block_lower_below']: blk |= Xd[:, j] < lo - tol
    if p['block_lower_above']: blk |= Xd[:, j] > hi + tol
R['blk'] = blk
S = R.groupby(['case_id', 'merge_id'], sort=True).agg(
    base_house=('base_house', 'first'), d=('f_gen_dist_house_m', 'first'), d_max=('f_gen_dist_house_m', 'max'),
    wind=('f_wind_speed_ms', 'max'), truth=('y_peak_ppm_upper', 'max'), pred=('pred', 'max'),
    blocked=('blk', 'any'), n_rooms=('pred', 'size')).reset_index()
assert (S.d_max - S.d).abs().max() < 1e-9
S['pair_id'] = S.case_id // 2; S['slot'] = S.case_id % 2
meta = SW.set_index('case_id')
assert (meta.loc[S.case_id, 'pair_id'].to_numpy() == S.pair_id.to_numpy()).all() and (meta.loc[S.case_id, 'pair_slot'].to_numpy() == S.slot.to_numpy()).all()

def level(s, q, k):
    w = s.pred * q
    red = (s.d < RED_D) | (w * k >= RED_PPM)
    green = (~red) & (s.d >= GREEN_D) & (w * m9_for(q) < 9) & (s.wind <= MAXWIND) & (~s.blocked)
    return np.where(red, 'RED', np.where(green, 'GREEN', 'YELLOW'))
for q in QS:
    S['lv%g' % q] = level(S, q, K_SHIPPED)          # shipped rule, k = 3
    S['lvk1_%g' % q] = level(S, q, 1.0)             # sensitivity: the earlier 9 ppm red line (k = 1), as in frozen_house/

def pairs_of(S, merge):
    """one row per pair, spot A (slot 0) and spot B (slot 1), both present"""
    s = S[S.merge_id == merge] if merge is not None else S
    a = s[s.slot == 0].set_index(['pair_id', 'merge_id']); b = s[s.slot == 1].set_index(['pair_id', 'merge_id'])
    idx = a.index.intersection(b.index)
    P = a.loc[idx].add_suffix('_A').join(b.loc[idx].add_suffix('_B')).reset_index()
    return P
def boot_ci(success, cluster, rng):
    """share and 95 % percentile bootstrap interval, resampling settings (pair_id) with replacement"""
    success = np.asarray(success, float); cluster = np.asarray(cluster)
    if len(success) == 0: return None
    ids, inv = np.unique(cluster, return_inverse=True)
    k = np.bincount(inv, weights=success, minlength=len(ids)); n = np.bincount(inv, minlength=len(ids)).astype(float)
    draw = rng.integers(0, len(ids), size=(BOOT, len(ids)))
    sh = k[draw].sum(1) / n[draw].sum(1)
    return {'n': int(len(success)), 'k': int(success.sum()), 'share': float(success.mean()),
            'ci95_low': float(np.quantile(sh, 0.025)), 'ci95_high': float(np.quantile(sh, 0.975))}

def pair_measures(P, rng, q_list=QS, pref='lv'):
    out = {'n_pairs': int(len(P))}
    ta, tb = P.truth_A.to_numpy(), P.truth_B.to_numpy(); pa, pb = P.pred_A.to_numpy(), P.pred_B.to_numpy()
    cl = P.pair_id.to_numpy()
    # measure 2 (q-independent): the spot with the higher estimate has the higher simulated worst room
    ratio_est = np.maximum(pa + FLOOR, pb + FLOOR) / np.minimum(pa + FLOOR, pb + FLOOR)
    est_hi_A = pa > pb; tie_est = pa == pb
    m2 = {}
    for nm, thr in (('ge3x', 3.0), ('ge10x', 10.0), ('any_ratio_extra', 1.0)):
        m = (ratio_est >= thr) & ~tie_est
        succ = np.where(est_hi_A, ta > tb, tb > ta)[m]
        d = boot_ci(succ, cl[m], rng) or {'n': 0}
        d['ties_in_truth'] = int((ta[m] == tb[m]).sum()); m2[nm] = d
    out['measure2_estimate_ratio'] = m2
    for q in q_list:
        o = {}
        la, lb = P[pref + '%g_A' % q].to_numpy(), P[pref + '%g_B' % q].to_numpy()
        ra, rb = la == 'RED', lb == 'RED'
        mixed = ra ^ rb
        succ = np.where(ra, ta > tb, tb > ta)[mixed]
        o['n_pairs_one_red_one_not'] = int(mixed.sum()); o['share_of_all_pairs_one_red_one_not'] = float(mixed.mean())
        o['measure1'] = boot_ci(succ, cl[mixed], rng) or {'n': 0}
        o['measure1']['ties_in_truth'] = int((ta[mixed] == tb[mixed]).sum())
        # extra: how the pairs split by the two answers
        o['answer_pairs'] = {f'{x}|{y}': int(((la == x) & (lb == y)).sum() + (((la == y) & (lb == x)).sum() if x != y else 0))
                             for x, y in (('RED', 'RED'), ('RED', 'YELLOW'), ('RED', 'GREEN'), ('YELLOW', 'YELLOW'), ('YELLOW', 'GREEN'), ('GREEN', 'GREEN'))}
        # measure 3: simulated worst rooms differ by >= 10x (and >= 3x), values x q, with the model's 0.05 ppm floor
        wa, wb = ta * q + FLOOR, tb * q + FLOOR
        tr = np.maximum(wa, wb) / np.minimum(wa, wb)
        o['measure3'] = {'n_pairs': int(len(tr)), 'share_ge10x': float((tr >= 10).mean()), 'k_ge10x': int((tr >= 10).sum()),
                         'share_ge3x': float((tr >= 3).mean()), 'median_ratio': float(np.median(tr)), 'p90_ratio': float(np.quantile(tr, .9))}
        rel = np.maximum(ta, tb) * q >= 9
        o['measure3_extra_one_spot_ge9ppm'] = {'n_pairs': int(rel.sum()), 'share_ge10x': float((tr[rel] >= 10).mean()) if rel.any() else None,
                                               'k_ge10x': int((tr[rel] >= 10).sum())}
        out['q%g' % q] = o
    return out

def spot_measure4(s, q, pref='lv'):
    lv = s[pref + '%g' % q].to_numpy(); t = s.truth.to_numpy() * q; g = lv == 'GREEN'
    return {'n_spots': int(len(s)), 'n_green': int(g.sum()), 'green_truth_ge9': int((g & (t >= 9)).sum()), 'green_truth_ge70': int((g & (t >= 70)).sum()),
            'n_truth_lt9': int((t < 9).sum()), 'green_among_truth_lt9': int((g & (t < 9)).sum()),
            'n_red': int((lv == 'RED').sum()), 'red_truth_ge9': int(((lv == 'RED') & (t >= 9)).sum()),
            'n_truth_ge9': int((t >= 9).sum()), 'n_truth_ge70': int((t >= 70).sum()),
            'truth_ge70_not_red': int(((lv != 'RED') & (t >= 70)).sum()),
            'truth_ge9_not_red': int(((lv != 'RED') & (t >= 9)).sum())}

rng = np.random.default_rng(BOOT_SEED)
S0 = S[S.merge_id == 0]
# pairs where both spots survive (no failed run / nonfinite label)
P0 = pairs_of(S, 0)
res = {'hashes': HASHES, 'n_settings_planned': N_PLANNED, 'n_runs': int(n_runs), 'n_runs_failed': int(len(failed)),
       'failed_case_ids': [int(x) for x in failed.case_id.tolist()], 'failed_errors': sorted(set(failed.error.astype(str)))[:10],
       'n_rows_dropped_nonfinite_label': n_bad_label,
       'n_pairs_complete': int(len(P0)), 'n_pairs_excluded': int(N_PLANNED - len(P0)),
       'houses': {h: int((P0.base_house_A == h).sum()) for h in sorted(P0.base_house_A.unique())},
       'm9': {str(q): m9_for(q) for q in QS}, 'red_trigger_factor_k': K_SHIPPED, 'boot': {'resamples': BOOT, 'seed': BOOT_SEED, 'unit': 'setting (pair)'}}
dd = (P0.d_A - P0.d_B).abs()
res['distance'] = {'max_abs_diff_app_distance_m': float(dd.max()), 'min_d_m': float(min(P0.d_A.min(), P0.d_B.min())), 'max_d_m': float(max(P0.d_A.max(), P0.d_B.max())),
                   'share_pairs_diff_gt_0p5m': float((dd > 0.5).mean())}
res['primary_merge0'] = pair_measures(P0, rng)
S0p = S0[S0.pair_id.isin(set(P0.pair_id))]                      # spots of complete pairs only
for q in QS: res['primary_merge0']['q%g' % q]['measure4'] = spot_measure4(S0p, q)
# sensitivity: every merged room version (same merge_id in both spots of a pair)
Pall = pairs_of(S, None)
res['sensitivity_all_merges'] = pair_measures(Pall, rng)
Sp = S[S.pair_id.isin(set(P0.pair_id))]
for q in QS: res['sensitivity_all_merges']['q%g' % q]['measure4'] = spot_measure4(Sp, q)
# sensitivity: the earlier red line (k = 1)
res['sensitivity_k1_merge0'] = pair_measures(P0, rng, pref='lvk1_')
for q in QS: res['sensitivity_k1_merge0']['q%g' % q]['measure4'] = spot_measure4(S0p, q, 'lvk1_')
# sensitivity: only pairs whose app distances agree within 0.1 m
P01 = P0[(P0.d_A - P0.d_B).abs() <= 0.1]
res['sensitivity_same_distance_0p1m'] = pair_measures(P01, rng)
# per house, measure 1 (merge 0)
ph = {}
for h, ph_ in P0.groupby('base_house_A'):
    r = pair_measures(ph_, np.random.default_rng(BOOT_SEED + 1), QS)
    ph[h] = {'n_pairs': r['n_pairs'], **{'q%g' % q: {'n_pairs_one_red_one_not': r['q%g' % q]['n_pairs_one_red_one_not'],
             'measure1_share': r['q%g' % q]['measure1'].get('share'), 'measure1_n': r['q%g' % q]['measure1']['n']} for q in QS},
             'measure3_q3_share_ge10x': r['q3']['measure3']['share_ge10x']}
res['per_house_merge0'] = ph
# worked example (selection rule fixed in the pre-registration): q = 3, merge 0
def example(P, agree):
    la, lb = P['lv3_A'].to_numpy(), P['lv3_B'].to_numpy(); ra, rb = la == 'RED', lb == 'RED'
    mixed = ra ^ rb; ok = np.where(ra, P.truth_A > P.truth_B, P.truth_B > P.truth_A)
    sel = P[mixed & (ok if agree else ~ok)].sort_values('pair_id')
    if not len(sel): return None
    r = sel.iloc[0]; i = int(r.pair_id); m = meta.loc[2 * i]; mB = meta.loc[2 * i + 1]
    nm = {'RED': 'High risk', 'YELLOW': 'Warning', 'GREEN': 'Lower risk'}
    def spot(sl, row, mm):
        return {'side_of_building_azimuth_deg': float(mm.gen_side_azm), 'heme_answer_3kgh': nm[row['lv3_' + sl]],
                'heme_estimate_worst_room_ppm_3kgh': float(row['pred_' + sl] * 3), 'simulated_worst_room_ppm_3kgh': float(row['truth_' + sl] * 3)}
    return {'pair_id': i, 'house': str(r.base_house_A), 'distance_ft': float(r.d_A / 0.3048), 'distance_m': float(r.d_A),
            'wind_ms': float(m.wind_speed), 'wind_mph': float(m.wind_speed * 2.23694), 'wind_from_deg': float(m.wind_dir), 'open_windows_or_doors': int(m.n_windows),
            'spot_A': spot('A', r, m), 'spot_B': spot('B', r, mB)}
res['example_agree_first'] = example(P0, True); res['example_disagree_first'] = example(P0, False)
json.dump(res, open(OUT + '/results.json', 'w'), indent=1, default=float)
S0.drop(columns=[]).to_parquet(OUT + '/spot_scores_merge0.parquet', index=False)
print(json.dumps({k: res[k] for k in ('n_runs', 'n_runs_failed', 'n_pairs_complete', 'distance')}, indent=1))
for q in QS:
    o = res['primary_merge0']['q%g' % q]; print(q, o['measure1'], o['measure3']['share_ge10x'], o['measure4'])
print(res['primary_merge0']['measure2_estimate_ratio'])
