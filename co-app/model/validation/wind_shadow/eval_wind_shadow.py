"""Wind-shadow check (package F1-D): development reproduction, then the frozen never-seen houses.

Pre-registered in PREREGISTRATION.md (written before this script touched the frozen houses). POST-HOC design:
the check was built after the misses were known. Simulation only.

Usage (model-scoring environment, single machine, 2 worker processes for the turned-wind features):
  /home/user/pv/bin/python -I eval_wind_shadow.py <work_dir> <out_dir>
    work_dir: scratch folder (gets a copy of pipeline/*.py and the AH .prj files, like frozen_rates_eval.py)
    out_dir:  where results.json is written

The check, fixed (PREREGISTRATION.md), on the feature rows the model gets for one spot in one weather:
  blocks = wind >= 0.5 m/s  AND  max over rooms of f_gen_downwind_room <= 0  AND  f_house_n_open_win >= 1
A spot the shipping rule calls GREEN becomes YELLOW when blocks is true. Nothing else changes.

Steps (the script stops at the first one that fails):
  1. Development spots: reproduce the judge's exploratory numbers (/home/user/f1_scratch/dev3.py), joining
     round3_v4/predictions/v4_spots.parquet with data/features/rooms_v4.parquet on "merge_id|case_id"
     (as round3_v4/baseline_compare/run.py does).
  2. Frozen houses, plain rule: the code below from "FROZEN PART" to "END OF COPY" is a copy of
     ../frozen_house/scripts/frozen_rates_eval.py (model, rule, range policy, house gates, wind band; only
     Pool(4) -> Pool(2), and the wind-shadow inputs are kept next to the values it already computes).
     Every one of its tables must equal the published ../frozen_house/rates_results.json exactly.
  3. Frozen houses with the check: alone, and with the app's other checks. In the band variants the check is
     applied at the forecast wind and at every turned wind, as the app would.
"""
import sys, os, json, math, shutil, glob, types, hashlib, time
import numpy as np, pandas as pd, xgboost as xgb
import pyarrow.parquet as pq

WORK, OUT = sys.argv[1], sys.argv[2]
HERE = '/mnt/project-files/co-app/'
M = HERE + 'model/'
FH = M + 'validation/frozen_house/'
WS = M + 'validation/wind_shadow/'
sha = lambda p: hashlib.sha256(open(p, 'rb').read()).hexdigest()
assert sha(M + 'genspot_xgb.json') == 'e52ba5b2c7b1b2498543f4cda3b6cf541a51a4f3ea2c573bfd581f31eae97cdc'
# feature_order.json: 42f89e68... when frozen_rates_eval.py ran; ebfa04f1... since model/update_rule_metadata.py added
# descriptive rule notes on Dec 17 23:18 UTC (additive, see model/MANIFEST.json). Step 2 below proves that everything
# read from it here (features, floor, m9, ranges, range policy) still gives the published tables exactly.
FO_SHA = sha(M + 'feature_order.json')
assert FO_SHA in ('42f89e68ba9218dd92db4d1a8d7a77ee3c68a202d05773e160d0f1312b0294bc',
                  'ebfa04f1b4bb4c541036c4602bcd59edab606e15674a3f06bd6967d0855e4b5f'), FO_SHA
assert os.path.exists(WS + 'PREREGISTRATION.md'), 'pre-registration must exist before this runs'
PREREG = {'sha256': sha(WS + 'PREREGISTRATION.md'),
          'mtime_utc': time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime(os.path.getmtime(WS + 'PREREGISTRATION.md')))}
RUN_START = time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime())

# ---- the check (PREREGISTRATION.md): three numbers per spot, taken from the model's own feature rows
WS_WIND, WS_DOWN, WS_OPEN = 0.5, 0.0, 1.0
def ws_blocks(wind, down, n_open):
    return (np.asarray(wind) >= WS_WIND) & (np.asarray(down) <= WS_DOWN) & (np.asarray(n_open) >= WS_OPEN)

# =====================================================================================================
# STEP 1: development spots (the data the check was designed on)
# =====================================================================================================
t0 = time.time()
s = pd.read_parquet(M + 'validation/round3_v4/predictions/v4_spots.parquet').reset_index()
r = pq.read_table(HERE + 'data/features/rooms_v4.parquet',
                  columns=['case_id', 'merge_id', 'f_gen_downwind_room', 'f_wind_speed_ms', 'f_house_n_open_win']).to_pandas()
assert not r[['f_gen_downwind_room', 'f_wind_speed_ms', 'f_house_n_open_win']].isna().any().any()
r['key'] = r.merge_id.astype(str) + '|' + r.case_id.astype(str)
g = r.groupby('key').agg(down=('f_gen_downwind_room', 'max'), wind=('f_wind_speed_ms', 'max'),
                         n_open=('f_house_n_open_win', 'max'))
s = s.merge(g, left_on='key', right_index=True, how='left'); del r, g
assert not s.down.isna().any(), 'every development spot must find its feature rows'
def dev_rep(df):
    t = df.y_peak_ppm_upper.values; green = (df.ans_policy_1 == 0).values          # 0 = LOWER, the 1 kg/h answer
    blk = ws_blocks(df.wind.values, df.down.values, df.n_open.values)
    return {'green': int(green.sum()), 'green_ge9': int((green & (t >= 9)).sum()),
            'green_removed_by_check': int((green & blk).sum()),
            'green_ge9_after_check': int((green & ~blk & (t >= 9)).sum()),
            'green_lt9_before': int((green & (t < 9)).sum()), 'green_lt9_after': int((green & ~blk & (t < 9)).sum()),
            'distinct_cases_ge9': int(df.key[green & (t >= 9)].str.split('|').str[1].nunique())}
DEV = {'all_merges': dev_rep(s), 'unmerged': dev_rep(s[s.g_unmerged])}
bad = s[(s.ans_policy_1 == 0) & (s.y_peak_ppm_upper >= 9)]
DEV['misses'] = [{'key': k, 'house': h, 'd_m': round(float(d), 2), 'truth_ppm': round(float(t), 2),
                  'pred_ppm': round(float(p), 4), 'wind_ms': round(float(w), 2), 'down_max': round(float(dn), 4),
                  'n_open': int(n)} for k, h, d, t, p, w, dn, n in
                 zip(bad.key, bad.house, bad.d, bad.y_peak_ppm_upper, bad.p_outer, bad.wind, bad.down, bad.n_open)]
print('STEP 1 development', json.dumps({k: DEV[k] for k in ('all_merges', 'unmerged')}), '%.0fs' % (time.time() - t0), flush=True)
A = DEV['all_merges']; U = DEV['unmerged']
# the judge's numbers (F1_plan.md, F1_fable.md section 4a, dev3.py output)
assert (A['green'], A['green_ge9'], A['green_removed_by_check'], A['green_ge9_after_check']) == (19625, 7, 8731, 0), A
assert (U['green'], U['green_ge9'], U['green_removed_by_check'], U['green_ge9_after_check']) == (4762, 1, 1986, 0), U
DEV['reproduces_judge'] = True
del s, bad

# =====================================================================================================
# FROZEN PART (copy of ../frozen_house/scripts/frozen_rates_eval.py; see the docstring for the 2 changes)
# =====================================================================================================
# ---- pipeline copy (feature code only; CONTAM is not run, so contamxpy is a stub)
os.makedirs(WORK + '/pipeline', exist_ok=True); os.makedirs(WORK + '/data/houses', exist_ok=True)
for f in glob.glob(HERE + 'pipeline/*.py'): shutil.copy(f, WORK + '/pipeline/')
for f in glob.glob(FH + 'houses/*.prj'): shutil.copy(f, WORK + '/data/houses/')
for f in glob.glob(HERE + 'data/houses/*.lb*') + glob.glob(HERE + 'data/houses/*.LB*'): shutil.copy(f, WORK + '/data/houses/')
stub = types.ModuleType('contamxpy'); stub.cxLib = None; sys.modules['contamxpy'] = stub
sys.path.insert(0, WORK + '/pipeline')
import features as F

FO = json.load(open(M + 'feature_order.json'))
FEATS = FO['features']; FLOOR = float(FO['target']['ppm_floor'])
DEC = FO['decision']; RP = FO['range_policy']; FR = FO['feature_ranges']; TOL = float(RP['tolerance_fraction_of_range'])
M9TAB = {float(k): float(v) for k, v in DEC['m9'].items()}
assert FEATS == F.FEATURES
def m9_for(q):                                    # CoreMLPredictor.multiplier
    for k, v in M9TAB.items():
        if abs(k - q) < 1e-6: return max(1.0, v)
    return max(1.0, max(M9TAB.values()))
RATES = [3.0, 1.5, 1.0, 0.45, 0.225, 0.15]
RED_D, RED_PPM, GREEN_D, MAXWIND = 0.9144, 9.0, 6.1, 10.0

B = xgb.Booster(); B.load_model(M + 'genspot_xgb.json')
LO = np.array([FR[f]['min'] for f in FEATS]); HI = np.array([FR[f]['max'] for f in FEATS])
BL = np.array([RP['features'][f]['block_lower_below'] for f in FEATS]); BH = np.array([RP['features'][f]['block_lower_above'] for f in FEATS])
def predict(X):                                   # ppm per kg/h, inputs as float32 like the app
    X32 = np.asarray(X, dtype=np.float32)
    raw = B.predict(xgb.DMatrix(X32))
    return np.clip(10.0 ** raw.astype(np.float64) - FLOOR, 0, None)
def blocked(X):
    Xd = np.asarray(X, dtype=np.float32).astype(np.float64); tol = TOL * (HI - LO)
    return ((Xd < LO - tol) & BL).any(1) | ((Xd > HI + tol) & BH).any(1)

# ---- spots (case, merge version) from the frozen feature table
t0 = time.time()
R = pd.read_parquet(FH + 'data/rooms_frozen_ah.parquet', columns=['case_id', 'merge_id', 'base_house', 'y_peak_ppm_upper'] + FEATS)
R = R[np.isfinite(R.y_peak_ppm_upper)].reset_index(drop=True)
assert not R[['f_gen_downwind_room', 'f_wind_speed_ms', 'f_house_n_open_win']].isna().any().any()
R['pred'] = predict(R[FEATS].to_numpy()); R['blk'] = blocked(R[FEATS].to_numpy())
S = R.groupby(['case_id', 'merge_id'], sort=True).agg(
    base_house=('base_house', 'first'), d=('f_gen_dist_house_m', 'first'), wind=('f_wind_speed_ms', 'max'),
    truth=('y_peak_ppm_upper', 'max'), pred=('pred', 'max'), blk=('blk', 'any'),
    n_rooms=('f_house_n_rooms', 'max'), min_floor=('f_room_floor_z_m', 'min'),
    # wind-shadow inputs (added; not used by anything in the copied part)
    ws_down=('f_gen_downwind_room', 'max'), ws_down_min=('f_gen_downwind_room', 'min'),
    ws_open=('f_house_n_open_win', 'max')).reset_index()
del R
# check against the frozen run's own spot table (same predictions, same blocking)
P = pd.read_parquet(FH + 'spot_predictions.parquet', columns=['case_id', 'merge_id', 'pred', 'blocked', 'truth'])
chk = S.merge(P, on=['case_id', 'merge_id'], suffixes=('', '_frozen'))
assert len(chk) == len(S) and np.allclose(chk.pred, chk.pred_frozen, rtol=1e-9, atol=1e-12) \
    and (chk.blk == chk.blocked).all() and np.allclose(chk.truth, chk.truth_frozen)
S['house_block'] = (S.min_floor < -0.5) | (S.n_rooms > 13)
S['named_basement'] = S.base_house.str.startswith('AH-C_(2)') & (S.min_floor < -0.5)
print('spots', len(S), 'loaded in %.0fs' % (time.time() - t0), flush=True)

def level(pred, d, wind, blk, q):
    w = pred * q
    red = (d < RED_D) | (w >= RED_PPM)
    green = (~red) & (d >= GREEN_D) & (w * m9_for(q) < 9) & (wind <= MAXWIND) & (~blk)
    return np.where(red, 'RED', np.where(green, 'GREEN', 'YELLOW'))

def band(e):                                      # GreenGates.directionBand
    half = e + 11.25; n = max(1, math.ceil(half / 10.0))
    return [k * half / n for k in range(-n, n + 1)]
TURNS = {e: [t for t in band(e) if t != 0] for e in (30.0, 0.0)}
ALL_TURNS = sorted(set(TURNS[30.0]) | set(TURNS[0.0]))

for q in RATES: S['lv_%g' % q] = level(S.pred.values, S.d.values, S.wind.values, S.blk.values, q)
cand = np.zeros(len(S), bool)
for q in RATES: cand |= (S['lv_%g' % q] == 'GREEN').values
cases = np.unique(S.case_id[cand])
print('candidate spots', int(cand.sum()), 'cases', len(cases), 'turns', ALL_TURNS, flush=True)

# ---- recompute features with the wind turned (only cases with a GREEN spot at some rate)
SW = pd.read_parquet(FH + 'data/frozen_ah.parquet')
cols = [c for c in F._NEEDED if c in SW.columns]
SW = SW[SW.case_id.isin(cases)][cols]
recs = SW.to_dict('records')
from multiprocessing import Pool
def work(rec):
    out = []
    for t in ALL_TURNS:
        r = dict(rec); r['wind_dir'] = (float(rec['wind_dir']) + t) % 360.0
        for row in F.rows_for_case(r, merge_variants=3, geometry='app'):
            out.append((int(row['case_id']), int(row['merge_id']), t, [row[f] for f in FEATS]))
    return out
# parity check: turn 0 reproduces the stored features exactly
r0 = F.rows_for_case(recs[0], merge_variants=3, geometry='app')
Rs = pd.read_parquet(FH + 'data/rooms_frozen_ah.parquet', filters=[('case_id', '==', int(recs[0]['case_id']))])
assert np.abs(pd.DataFrame(r0)[FEATS].to_numpy(float) - Rs[FEATS].to_numpy(float)).max() == 0.0
t0 = time.time()
with Pool(2) as pool: parts = pool.map(work, recs, chunksize=50)        # the original used Pool(4)
rows = [x for p in parts for x in p]
print('turned rows', len(rows), '%.0fs' % (time.time() - t0), flush=True)
T = pd.DataFrame({'case_id': [r[0] for r in rows], 'merge_id': [r[1] for r in rows], 'turn': [r[2] for r in rows]})
X = np.array([r[3] for r in rows], dtype=np.float64); del rows, parts
T['pred'] = predict(X); T['blk'] = blocked(X); T['wind'] = X[:, FEATS.index('f_wind_speed_ms')]
T['d'] = X[:, FEATS.index('f_gen_dist_house_m')]
T['down'] = X[:, FEATS.index('f_gen_downwind_room')]; T['n_open'] = X[:, FEATS.index('f_house_n_open_win')]   # added
assert np.isfinite(T[['down', 'n_open', 'wind']].to_numpy()).all()
TS = T.groupby(['case_id', 'merge_id', 'turn']).agg(pred=('pred', 'max'), blk=('blk', 'any'),
                                                    wind=('wind', 'max'), d=('d', 'first'),
                                                    down=('down', 'max'), n_open=('n_open', 'max')).reset_index()
key = pd.MultiIndex.from_frame(S[['case_id', 'merge_id']])
for e in (30.0, 0.0):
    for q in RATES:
        sub = TS[TS.turn.isin(TURNS[e])].copy()
        sub['g'] = level(sub.pred.values, sub.d.values, sub.wind.values, sub.blk.values, q) == 'GREEN'
        allg = sub.groupby(['case_id', 'merge_id']).g.all()
        ok = allg.reindex(key).fillna(False).to_numpy()      # spots never recomputed were never GREEN anyway
        S['band%g_ok_%g' % (e, q)] = ok
        # added: the same band with the wind-shadow check applied at every turned wind too
        sub['gw'] = sub.g & ~ws_blocks(sub.wind.values, sub.down.values, sub.n_open.values)
        allgw = sub.groupby(['case_id', 'merge_id']).gw.all()
        S['bandws%g_ok_%g' % (e, q)] = allgw.reindex(key).fillna(False).to_numpy()

# ---- tables
BANDS = [('<9', 0, 9), ('9-70', 9, 70), ('>=70', 70, np.inf)]
def tab(s, lv, q):
    t = s.truth.values * q; out = {}
    for nm, a, b in BANDS:
        m = (t >= a) & (t < b)
        out[nm] = {'n': int(m.sum()), **{L: int((lv[m] == L).sum()) for L in ('RED', 'YELLOW', 'GREEN')}}
    g = lv == 'GREEN'
    out['green_share_all_spots'] = round(float(g.mean()), 4)
    out['green_share_of_lt9'] = round(float(g[t < 9].mean()), 4) if (t < 9).any() else None
    out['green_truth_ge9'] = int((g & (t >= 9)).sum()); out['green_truth_ge70'] = int((g & (t >= 70)).sum())
    out['green_ge9_details'] = [{'case_id': int(r.case_id), 'merge_id': int(r.merge_id), 'house': r.base_house,
                                 'd_m': round(float(r.d), 2), 'wind_ms': round(float(r.wind), 2),
                                 'truth_ppm': round(float(r.truth * q), 2), 'pred_worst_ppm': round(float(r.pred * q), 4)}
                                for r in s[g & (t >= 9)].itertuples()][:20]
    out['n_spots'] = int(len(s))
    return out
def variants(s, q):
    base = s['lv_%g' % q].values
    v = {'shipping_rule': base}
    for e in (0.0, 30.0):
        v['+band_north%g' % e] = np.where((base == 'GREEN') & ~s['band%g_ok_%g' % (e, q)].values, 'YELLOW', base)
    hb = np.where((base == 'GREEN') & s.house_block.values, 'YELLOW', base); v['+house_blocks'] = hb
    for e in (0.0, 30.0):
        v['+house_blocks+band_north%g' % e] = np.where((hb == 'GREEN') & ~s['band%g_ok_%g' % (e, q)].values, 'YELLOW', hb)
    # sensitivity: only the house NIST labels as having a basement level (AH-C_(2)) counts as a basement
    tb = np.where((base == 'GREEN') & s.named_basement.values, 'YELLOW', base)
    v['+named_basement_only+band_north30'] = np.where((tb == 'GREEN') & ~s['band30_ok_%g' % q].values, 'YELLOW', tb)
    return v
plain = {}
for mlab, s in (('merge0', S[S.merge_id == 0]), ('all_merges', S)):
    s = s.reset_index(drop=True)
    for q in RATES:
        for vn, lv in variants(s, q).items():
            plain[f'q{q:g}|{mlab}|{vn}'] = tab(s, lv, q)
# =====================================================================================================
# END OF COPY
# =====================================================================================================

# ---- STEP 2: the plain-rule tables must equal the published ones exactly, before the check is looked at
PUB = json.load(open(FH + 'rates_results.json'))
plain_rt = json.loads(json.dumps(plain, default=float))
assert set(plain_rt) == set(PUB['tables']) and len(plain_rt) == 84, (len(plain_rt), len(PUB['tables']))
diff = [k for k in plain_rt if plain_rt[k] != PUB['tables'][k]]
assert not diff, 'plain-rule tables differ from the published rates_results.json: %s' % diff[:5]
assert PUB['band_turns_deg'] == {str(e): TURNS[e] for e in TURNS} and PUB['n_candidate_cases_recomputed'] == int(len(cases))
print('STEP 2 frozen plain rule: all %d tables equal ../frozen_house/rates_results.json' % len(plain_rt), flush=True)

# ---- STEP 3: the check
S['ws'] = ws_blocks(S.wind.values, S.ws_down.values, S.ws_open.values)
def ws_variants(s, q):
    base = s['lv_%g' % q].values
    cut = (base == 'GREEN') & s.ws.values
    w = np.where(cut, 'YELLOW', base)
    v = {'rule+check': w}
    for e in (0.0, 30.0):
        v['rule+check+band_north%g' % e] = np.where((w == 'GREEN') & ~s['bandws%g_ok_%g' % (e, q)].values, 'YELLOW', w)
    hb = np.where((w == 'GREEN') & s.house_block.values, 'YELLOW', w); v['rule+check+house_blocks'] = hb
    v['rule+check+house_blocks+band_north30'] = np.where((hb == 'GREEN') & ~s['bandws30_ok_%g' % q].values, 'YELLOW', hb)
    tb = np.where((w == 'GREEN') & s.named_basement.values, 'YELLOW', w)
    v['rule+check+named_basement_only+band_north30'] = np.where((tb == 'GREEN') & ~s['bandws30_ok_%g' % q].values, 'YELLOW', tb)
    return v
res = {'note': 'post-hoc check, pre-registered before the frozen run; simulation only; see PREREGISTRATION.md and RESULTS.md',
       'preregistration': PREREG, 'run_started_utc': RUN_START,
       'feature_order_sha256': FO_SHA, 'model_sha256': sha(M + 'genspot_xgb.json'),
       'check': {'wind_ms_at_least': WS_WIND, 'max_f_gen_downwind_room_at_most': WS_DOWN, 'f_house_n_open_win_at_least': WS_OPEN},
       'development': DEV,
       'frozen_plain_rule_reproduced': {'tables_compared': len(plain_rt), 'all_equal': True,
                                        'published_file': 'model/validation/frozen_house/rates_results.json',
                                        'published_sha256': sha(FH + 'rates_results.json')},
       'm9_used': {str(q): m9_for(q) for q in RATES}, 'band_turns_deg': {str(e): TURNS[e] for e in TURNS},
       'tables': {}, 'summary': {}, 'per_house_green_3kgh_merge0': {}, 'plain_rule_dangerous_greens': {}, 'flag_share': {}}
for mlab, s in (('merge0', S[S.merge_id == 0]), ('all_merges', S)):
    s = s.reset_index(drop=True)
    res['flag_share'][mlab] = {'n_spots': int(len(s)), 'check_true': int(s.ws.sum()), 'share': round(float(s.ws.mean()), 4)}
    for q in RATES:
        t = s.truth.values * q
        base = s['lv_%g' % q].values
        allv = {'rule': base}; allv.update(ws_variants(s, q))
        for vn, lv in allv.items():
            if vn != 'rule': res['tables'][f'q{q:g}|{mlab}|{vn}'] = tab(s, lv, q)
            # RED may never change
            assert ((lv == 'RED') == (base == 'RED')).all() and not ((lv == 'GREEN') & (base != 'GREEN')).any()
        gb = base == 'GREEN'; ga = allv['rule+check'] == 'GREEN'
        res['summary'][f'q{q:g}|{mlab}'] = {
            'green_before': int(gb.sum()), 'green_after': int(ga.sum()),
            'green_lt9_before': int((gb & (t < 9)).sum()), 'green_lt9_after': int((ga & (t < 9)).sum()),
            'kept_share_of_lt9_greens': round(float((ga & (t < 9)).sum() / max(1, (gb & (t < 9)).sum())), 4),
            'green_ge9_before': int((gb & (t >= 9)).sum()), 'green_ge9_after': int((ga & (t >= 9)).sum()),
            'green_ge70_before': int((gb & (t >= 70)).sum()), 'green_ge70_after': int((ga & (t >= 70)).sum()),
            'blocked_greens_truly_ge9_hits': int((gb & ~ga & (t >= 9)).sum()),
            'blocked_greens_truly_lt9_cost': int((gb & ~ga & (t < 9)).sum()),
            'with_other_checks': {vn: {'green': int((lv == 'GREEN').sum()), 'green_lt9': int(((lv == 'GREEN') & (t < 9)).sum()),
                                       'green_ge9': int(((lv == 'GREEN') & (t >= 9)).sum()),
                                       'green_ge70': int(((lv == 'GREEN') & (t >= 70)).sum())}
                                  for vn, lv in allv.items()},
            'published_plain_with_other_checks': {vn: {'green_lt9': PUB['tables'][f'q{q:g}|{mlab}|{vn}']['<9']['GREEN'],
                                                       'green_ge9': PUB['tables'][f'q{q:g}|{mlab}|{vn}']['green_truth_ge9']}
                                                  for vn in ('shipping_rule', '+band_north0', '+band_north30', '+house_blocks',
                                                             '+house_blocks+band_north30', '+named_basement_only+band_north30')}}
        d = s[gb & (t >= 9)]
        res['plain_rule_dangerous_greens'][f'q{q:g}|{mlab}'] = [
            {'case_id': int(r.case_id), 'merge_id': int(r.merge_id), 'house': r.base_house, 'd_m': round(float(r.d), 2),
             'truth_ppm': round(float(r.truth * q), 2), 'pred_worst_ppm': round(float(r.pred * q), 4),
             'wind_ms': round(float(r.wind), 2), 'down_max': round(float(r.ws_down), 4), 'down_min': round(float(r.ws_down_min), 4),
             'n_open': int(r.ws_open), 'check_blocks': bool(r.ws)} for r in d.itertuples()]
        if mlab == 'merge0' and q == 3.0:
            for h in sorted(s.base_house.unique()):
                m = (s.base_house == h).values
                res['per_house_green_3kgh_merge0'][h] = {
                    'lt9': int((t[m] < 9).sum()), 'green_rule': int(gb[m].sum()), 'green_rule+check': int(ga[m].sum()),
                    **{vn: int((lv[m] == 'GREEN').sum()) for vn, lv in allv.items() if vn not in ('rule', 'rule+check')}}

# ---- pass criteria (PREREGISTRATION.md)
sm = res['summary']
a = {f'q{q:g}|{m}': sm[f'q{q:g}|{m}']['green_ge9_after'] for q in (1.0, 0.45) for m in ('merge0', 'all_merges')}
b = {f'q{q:g}|{m}': sm[f'q{q:g}|{m}']['green_ge9_after'] for q in (3.0, 1.5) for m in ('merge0', 'all_merges')}
c = {m: sm[f'q3|{m}']['kept_share_of_lt9_greens'] for m in ('merge0', 'all_merges')}
c_counts = {m: [sm[f'q3|{m}']['green_lt9_after'], sm[f'q3|{m}']['green_lt9_before']] for m in ('merge0', 'all_merges')}
res['criteria'] = {
    'a_dangerous_greens_at_1_and_0.45': a, 'a_pass': all(v == 0 for v in a.values()),
    'b_dangerous_greens_at_3_and_1.5': b, 'b_pass': all(v == 0 for v in b.values()),
    'c_kept_share_of_lt9_greens_at_3': c, 'c_kept_over_before': c_counts,
    'c_pass': all((n / max(1, d)) >= 0.40 for n, d in c_counts.values())}
res['criteria']['all_pass_ship_swift'] = bool(res['criteria']['a_pass'] and res['criteria']['b_pass'] and res['criteria']['c_pass'])
res['run_finished_utc'] = time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime())
os.makedirs(OUT, exist_ok=True)
json.dump(res, open(OUT + '/results.json', 'w'), indent=1, default=float)
print('STEP 3 criteria', json.dumps(res['criteria'], indent=1))
for k, v in sm.items():
    print(k, {x: v[x] for x in ('green_before', 'green_after', 'green_lt9_before', 'green_lt9_after', 'kept_share_of_lt9_greens',
                                'green_ge9_before', 'green_ge9_after', 'green_ge70_after')})
