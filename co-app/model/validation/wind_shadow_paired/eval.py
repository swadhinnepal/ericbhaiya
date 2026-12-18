"""F2-C: the downwind (wind-shadow) check against the paired-spot miss it never saw, and a by-answer table.

NOT PRE-REGISTERED (see README.md): the F2 judge looked first (read-only, /home/user/f2_scratch/miss2.py, open.py).
The check itself is the one fixed in ../wind_shadow/PREREGISTRATION.md, applied unchanged:
  blocks = wind >= 0.5 m/s  AND  max over rooms of f_gen_downwind_room <= 0  AND  f_house_n_open_win >= 1
A spot the rule calls GREEN becomes YELLOW when blocks is true. Nothing else changes. Simulation only.

Usage: /home/user/pv/bin/python -I eval.py <work_dir> <out_dir>
  work_dir: scratch folder (gets a copy of pipeline/*.py and the AH .prj files; nothing in co-app is edited)
  out_dir:  where results.json is written

Steps (the script stops at the first failed assertion):
  1. Paired spots, rooms as CONTAM has them (merge 0): the judge's numbers are asserted first.
  2. Frozen houses: the code from "FROZEN PART" to the end of the wind-shadow step 3 is a byte copy of
     ../wind_shadow/eval_wind_shadow.py (its lines 87-318; the development step before it is not re-run, its
     published numbers are carried over). It must reproduce ../frozen_house/rates_results.json (84 tables, asserted
     inside the copy) and ../wind_shadow/results.json (every table, summary and list, asserted after it).
  3. By-answer table on the frozen houses (60,000 spots; every merged version as a check), app checks on and rule alone.
  4. Paired spots, extended: every merged room list, the wind band at 0 and 30 degrees applied at every turned wind
     (band code from the copy), the house gates, the share of Lower risk kept split by open windows/doors.
"""
import sys, os, json, math, shutil, glob, types, hashlib, time
import numpy as np, pandas as pd, xgboost as xgb
import pyarrow.parquet as pq

WORK, OUT = sys.argv[1], sys.argv[2]
HERE = '/mnt/project-files/co-app/'
M = HERE + 'model/'
FH = M + 'validation/frozen_house/'
WS = M + 'validation/wind_shadow/'
PS = M + 'validation/paired_spots/'
sha = lambda p: hashlib.sha256(open(p, 'rb').read()).hexdigest()
assert sha(M + 'genspot_xgb.json') == 'e52ba5b2c7b1b2498543f4cda3b6cf541a51a4f3ea2c573bfd581f31eae97cdc'
FO_SHA = sha(M + 'feature_order.json')
assert FO_SHA in ('42f89e68ba9218dd92db4d1a8d7a77ee3c68a202d05773e160d0f1312b0294bc',
                  'ebfa04f1b4bb4c541036c4602bcd59edab606e15674a3f06bd6967d0855e4b5f'), FO_SHA
MY_START = time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime())
PUBWS = json.load(open(WS + 'results.json'))
# the copied step-3 code builds a dict with these three; they are set to the published values so it can be compared whole
PREREG = PUBWS['preregistration']; RUN_START = PUBWS['run_started_utc']; DEV = PUBWS['development']
R2 = lambda x, n: round(float(x), n)
pct = lambda a, b: (round(100.0 * a / b, 1) if b else None)

# ---- the check (../wind_shadow/PREREGISTRATION.md), unchanged
WS_WIND, WS_DOWN, WS_OPEN = 0.5, 0.0, 1.0
def ws_blocks(wind, down, n_open):
    return (np.asarray(wind) >= WS_WIND) & (np.asarray(down) <= WS_DOWN) & (np.asarray(n_open) >= WS_OPEN)

# ---- timing facts (file modification times, UTC), for the honesty note
def mt(p): return time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime(os.path.getmtime(p)))
def stamp(p, key):
    for line in open(p):
        if key in line or line.strip().endswith('UTC 2026'): last = line.strip()
    return last
TIMING = {
    'F1_plan_md_check_defined_mtime': mt('/home/user/audit/F1_plan.md'),
    'wind_shadow_PREREGISTRATION_mtime': mt(WS + 'PREREGISTRATION.md'),
    'wind_shadow_PREREGISTRATION_date_stamp': stamp(WS + 'PREREGISTRATION.md', 'UTC 2026'),
    'wind_shadow_eval_run_started': PUBWS['run_started_utc'], 'wind_shadow_eval_run_finished': PUBWS['run_finished_utc'],
    'paired_PREREGISTRATION_mtime': mt(PS + 'PREREGISTRATION.md'),
    'paired_PREREGISTRATION_date_stamp': stamp(PS + 'PREREGISTRATION.md', 'Pre-registration written'),
    'paired_main_run_started_local_run_main_out_mtime': mt('/home/user/f1g_work/logs/run_main.out'),
    'paired_main_run_first_chunk_done_mtime': mt('/home/user/f1g_work/out/rooms_f1g_main_c0.parquet'),
    'paired_main_run_done_local_main_done_mtime': mt('/home/user/f1g_work/logs/main_done.txt'),
    'paired_results_json_local_mtime': mt('/home/user/f1g_work/score_out/results.json'),
    'paired_results_json_repo_copy_mtime': mt(PS + 'results.json'),
    'judge_miss2_py_mtime': mt('/home/user/f2_scratch/miss2.py'),
    'judge_open_py_mtime': mt('/home/user/f2_scratch/open.py')}
assert TIMING['wind_shadow_PREREGISTRATION_mtime'] < TIMING['paired_main_run_first_chunk_done_mtime'], TIMING
print('timing', json.dumps(TIMING, indent=1), flush=True)

# =====================================================================================================
# STEP 1: the judge's paired-spot numbers (merge 0), asserted before anything else
# =====================================================================================================
t0 = time.time()
SS = pd.read_parquet(PS + 'data/spot_scores_merge0.parquet')
PR = pd.concat([pd.read_parquet(f) for f in sorted(glob.glob(PS + 'data/rooms_f1g_main_c*.parquet'))], ignore_index=True)
g0 = PR[PR.merge_id == 0].groupby('case_id').agg(down=('f_gen_downwind_room', 'max'), n_open=('f_house_n_open_win', 'max'),
                                                 w=('f_wind_speed_ms', 'max'), min_floor=('f_room_floor_z_m', 'min'),
                                                 f_n_rooms=('f_house_n_rooms', 'max'))
J = SS.merge(g0, left_on='case_id', right_index=True, how='left')
assert len(J) == 6000 and not J.down.isna().any() and (J.merge_id == 0).all()
J['ws'] = ws_blocks(J.w.values, J.down.values, J.n_open.values)
J['house_block'] = (J.min_floor < -0.5) | (J.f_n_rooms > 13)
STEP1 = {'n_spots': int(len(J)), 'check_true': int(J.ws.sum()), 'check_true_pct': R2(100 * J.ws.mean(), 1)}
for q, lv in ((1.0, 'lv1'), (3.0, 'lv3')):
    gr = J[J[lv] == 'GREEN']; t = gr.truth.values * q; k = ~gr.ws.values; op = gr.n_open.values >= 1
    STEP1['q%g' % q] = {
        'green_rule': int(len(gr)), 'green_rule_ge9': int((t >= 9).sum()), 'green_rule_ge70': int((t >= 70).sum()),
        'green_rule_max_truth_ppm': R2(t.max(), 2),
        'green_rule_check': int(k.sum()), 'green_rule_check_ge9': int((t[k] >= 9).sum()),
        'green_rule_check_max_truth_ppm': R2(t[k].max(), 2),
        'blocked_by_check': int((~k).sum()), 'blocked_truly_ge9': int(((~k) & (t >= 9)).sum()),
        'blocked_truly_lt9': int(((~k) & (t < 9)).sum()),
        'green_rule_open0': int((~op).sum()), 'green_rule_open1plus': int(op.sum()),
        'green_rule_check_open0': int((k & ~op).sum()), 'green_rule_check_open1plus': int((k & op).sum())}
mrow = J[(J.lv1 == 'GREEN') & (J.truth >= 9)]
assert len(mrow) == 1
m = mrow.iloc[0]
partner = SS[(SS.pair_id == m.pair_id) & (SS.case_id != m.case_id)].iloc[0]
STEP1['miss'] = {'case_id': int(m.case_id), 'pair_id': int(m.pair_id), 'house': m.base_house, 'd_m': R2(m.d, 2),
                 'd_ft': R2(m.d / 0.3048, 1), 'truth_ppm_1kgh': R2(m.truth, 2), 'pred_ppm_1kgh': R2(m.pred, 3),
                 'wind_ms': R2(m.w, 2), 'down_max': R2(m.down, 2), 'down_max_4dp': R2(m.down, 4), 'n_open': int(m.n_open),
                 'min_room_floor_z_m': R2(m.min_floor, 2), 'n_rooms': int(m.f_n_rooms), 'level_1kgh': m.lv1,
                 'level_3kgh': m.lv3, 'truth_ppm_3kgh': R2(m.truth * 3, 2),
                 'check_blocks': bool(m.ws), 'house_gate_blocks_basement_as_coded': bool(m.house_block),
                 'partner_level_1kgh': partner.lv1, 'truth_ppm_1kgh_1dp': R2(m.truth, 1)}
s1, s3, mm = STEP1['q1'], STEP1['q3'], STEP1['miss']
# the judge's numbers (F2_plan.md, F2-C step 1; F2_fable.md finding 6)
assert STEP1['check_true_pct'] == 25.7, STEP1
assert (s1['green_rule'], s1['green_rule_ge9'], s1['green_rule_check'], s1['green_rule_check_ge9'],
        s1['green_rule_check_max_truth_ppm']) == (1794, 1, 1004, 0, 1.19), s1
assert (s3['green_rule'], s3['green_rule_ge9'], s3['green_rule_check'], s3['green_rule_check_ge9'],
        s3['green_rule_check_max_truth_ppm']) == (927, 0, 442, 0, 0.63), s3
assert (mm['case_id'], mm['pair_id'], mm['house'], mm['truth_ppm_1kgh'], mm['pred_ppm_1kgh'], mm['down_max'],
        mm['n_open'], mm['wind_ms'], mm['check_blocks']) == (2659, 1329, 'AH-B_(2)_23.prj', 9.43, 0.124, -0.81, 3, 9.33, True), mm
STEP1['judge_numbers_reproduced'] = True
print('STEP 1 paired merge 0: judge numbers reproduced', json.dumps(STEP1), '%.0fs' % (time.time() - t0), flush=True)
del J, g0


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

# =====================================================================================================
# END OF THE BYTE COPY of ../wind_shadow/eval_wind_shadow.py lines 87-318
# STEP 2 (cont.): the copied step 3 must equal the published ../wind_shadow/results.json
# =====================================================================================================
res_rt = json.loads(json.dumps(res, default=float))
for key in ('tables', 'summary', 'per_house_green_3kgh_merge0', 'plain_rule_dangerous_greens', 'flag_share',
            'm9_used', 'band_turns_deg', 'check', 'frozen_plain_rule_reproduced'):
    assert res_rt[key] == PUBWS[key], 'differs from ../wind_shadow/results.json: ' + key
print('STEP 2 frozen: rates_results.json (84 tables) and wind_shadow/results.json (%d tables) reproduced exactly'
      % len(res_rt['tables']), flush=True)
FROZEN_REPRO = {'rates_results_tables_equal': len(plain_rt), 'wind_shadow_tables_equal': len(res_rt['tables']),
                'also_equal': ['summary', 'per_house_green_3kgh_merge0', 'plain_rule_dangerous_greens', 'flag_share',
                               'm9_used', 'band_turns_deg'],
                'wind_shadow_results_sha256': sha(WS + 'results.json'),
                'development_step': 'not re-run; published values carried over (not used below)'}
FS = S                                              # frozen spot table, kept for step 3
del T, TS, X, SW, recs

# =====================================================================================================
# STEP 3: by-answer table on the frozen houses
# The copied level() uses the earlier red line (worst x q >= 9). The app ships k = 3 (worst x q x 3 >= 9), read here from
# feature_order.json. GREEN is the same under both (asserted), so only the High risk / Warning split moves.
# =====================================================================================================
K_APP = float(DEC['app_rule']['red']['red_trigger_factor']); assert K_APP == 3.0
def level_k(pred, d, wind, blk, q, k):
    w = pred * q
    red = (d < RED_D) | (w * k >= RED_PPM)
    green = (~red) & (d >= GREEN_D) & (w * m9_for(q) < 9) & (wind <= MAXWIND) & (~blk)
    return np.where(red, 'RED', np.where(green, 'GREEN', 'YELLOW'))
def recolor(lv_old, lv_k):
    """apply the checks' Warning (only GREEN -> YELLOW) found with the old red line on top of the k = 3 levels"""
    return np.where((lv_k == 'GREEN') & (lv_old != 'GREEN'), 'YELLOW', lv_k)
def by_answer(lv, t):
    out = {}
    for L in ('RED', 'YELLOW', 'GREEN'):
        mk = lv == L; n = int(mk.sum())
        a, b, c = int((mk & (t < 9)).sum()), int((mk & (t >= 9) & (t < 70)).sum()), int((mk & (t >= 70)).sum())
        out[L] = {'n': n, 'lt9': a, '9to70': b, 'ge70': c, 'pct_lt9': pct(a, n), 'pct_9to70': pct(b, n), 'pct_ge70': pct(c, n),
                  'ge9': b + c, 'pct_ge9': pct(b + c, n)}
    out['n_spots'] = int(len(t)); out['n_truth_ge9'] = int((t >= 9).sum()); out['n_truth_ge70'] = int((t >= 70).sum())
    out['n_truth_lt9'] = int((t < 9).sum())
    return out
BYANS = {}
for mlab, s in (('merge0', FS[FS.merge_id == 0]), ('all_merges', FS)):
    s = s.reset_index(drop=True)
    for q in (3.0, 1.0):
        t = s.truth.values * q
        old = s['lv_%g' % q].values
        new = level_k(s.pred.values, s.d.values, s.wind.values, s.blk.values, q, K_APP)
        assert ((old == 'GREEN') == (new == 'GREEN')).all()
        v = ws_variants(s, q)
        app_old = v['rule+check+house_blocks+band_north30']
        # cross-check with the published tables (old red line), level by level and band by band
        for vn, lv, pub in (('rule_alone', old, PUB['tables'][f'q{q:g}|{mlab}|shipping_rule']),
                            ('app', app_old, PUBWS['tables'][f'q{q:g}|{mlab}|rule+check+house_blocks+band_north30'])):
            for nm, a, b in BANDS:
                mk = (t >= a) & (t < b)
                for L in ('RED', 'YELLOW', 'GREEN'): assert int((lv[mk] == L).sum()) == pub[nm][L], (vn, q, mlab, nm, L)
        BYANS[f'q{q:g}|{mlab}|rule_alone_k3'] = by_answer(new, t)
        BYANS[f'q{q:g}|{mlab}|app_checks_k3'] = by_answer(recolor(app_old, new), t)
        BYANS[f'q{q:g}|{mlab}|rule+check+band30_no_house_gates_k3'] = by_answer(recolor(v['rule+check+band_north30'], new), t)
        BYANS[f'q{q:g}|{mlab}|rule_alone_k1_published_red_line'] = by_answer(old, t)
        BYANS[f'q{q:g}|{mlab}|app_checks_k1_published_red_line'] = by_answer(app_old, t)
print('STEP 3 by-answer', json.dumps({k: {L: BYANS[k][L]['n'] for L in ('RED', 'YELLOW', 'GREEN')} for k in BYANS}), flush=True)

# =====================================================================================================
# STEP 4: paired spots, extended (every merged room list, wind band with the check at every turned wind, house gates)
# =====================================================================================================
t0 = time.time()
assert np.isfinite(PR.y_peak_ppm_upper).all()
PR['pred'] = predict(PR[FEATS].to_numpy()); PR['blk'] = blocked(PR[FEATS].to_numpy())
SP = PR.groupby(['case_id', 'merge_id'], sort=True).agg(
    base_house=('base_house', 'first'), d=('f_gen_dist_house_m', 'first'), wind=('f_wind_speed_ms', 'max'),
    truth=('y_peak_ppm_upper', 'max'), pred=('pred', 'max'), blk=('blk', 'any'),
    n_rooms=('f_house_n_rooms', 'max'), min_floor=('f_room_floor_z_m', 'min'),
    ws_down=('f_gen_downwind_room', 'max'), ws_open=('f_house_n_open_win', 'max')).reset_index()
SP['pair_id'] = SP.case_id // 2
PQ = (1.0, 3.0)
for q in PQ: SP['lv_%g' % q] = level_k(SP.pred.values, SP.d.values, SP.wind.values, SP.blk.values, q, K_APP)
# same scores as F1-G's spot_scores_merge0.parquet (shipped model, shipped rule, k = 3)
c = SP[SP.merge_id == 0].merge(SS, on=['case_id', 'merge_id'], suffixes=('', '_ps'))
assert len(c) == 6000 and np.allclose(c.pred, c.pred_ps, rtol=1e-9, atol=1e-12) and (c.blk == c.blocked).all() \
    and np.allclose(c.truth, c.truth_ps) and (c.lv_1 == c.lv1).all() and (c.lv_3 == c.lv3).all()
SP['house_block'] = (SP.min_floor < -0.5) | (SP.n_rooms > 13)
SP['ws'] = ws_blocks(SP.wind.values, SP.ws_down.values, SP.ws_open.values)
pcand = np.zeros(len(SP), bool)
for q in PQ: pcand |= (SP['lv_%g' % q] == 'GREEN').values
pcases = np.unique(SP.case_id[pcand])
SWP = pd.concat([pd.read_parquet(f) for f in sorted(glob.glob(PS + 'data/f1g_main_c*.parquet'))], ignore_index=True)
cols = [cc for cc in F._NEEDED if cc in SWP.columns]
assert set(F._NEEDED) - set(cols) <= set(), set(F._NEEDED) - set(cols)
SWP = SWP[SWP.case_id.isin(pcases)][cols]
precs = SWP.to_dict('records')
# parity: turn 0 reproduces the stored paired features exactly (all merged versions), first 5 cases
for rec in precs[:5]:
    rr = pd.DataFrame(F.rows_for_case(rec, merge_variants=3, geometry='app'))
    st = PR[PR.case_id == int(rec['case_id'])]
    assert len(rr) == len(st) and np.abs(rr[FEATS].to_numpy(float) - st[FEATS].to_numpy(float)).max() == 0.0
t1 = time.time()
with Pool(2) as pool: pparts = pool.map(work, precs, chunksize=50)
prows = [x for p in pparts for x in p]
print('paired: candidate spots', int(pcand.sum()), 'cases', len(pcases), 'turned rows', len(prows), '%.0fs' % (time.time() - t1), flush=True)
PT = pd.DataFrame({'case_id': [r[0] for r in prows], 'merge_id': [r[1] for r in prows], 'turn': [r[2] for r in prows]})
PX = np.array([r[3] for r in prows], dtype=np.float64); del prows, pparts
PT['pred'] = predict(PX); PT['blk'] = blocked(PX); PT['wind'] = PX[:, FEATS.index('f_wind_speed_ms')]
PT['d'] = PX[:, FEATS.index('f_gen_dist_house_m')]
PT['down'] = PX[:, FEATS.index('f_gen_downwind_room')]; PT['n_open'] = PX[:, FEATS.index('f_house_n_open_win')]
PTS = PT.groupby(['case_id', 'merge_id', 'turn']).agg(pred=('pred', 'max'), blk=('blk', 'any'), wind=('wind', 'max'),
                                                      d=('d', 'first'), down=('down', 'max'), n_open=('n_open', 'max')).reset_index()
pkey = pd.MultiIndex.from_frame(SP[['case_id', 'merge_id']])
for e in (30.0, 0.0):
    for q in PQ:
        sub = PTS[PTS.turn.isin(TURNS[e])].copy()
        assert sub.groupby(['case_id', 'merge_id']).size().eq(len(TURNS[e])).all()
        sub['g'] = level_k(sub.pred.values, sub.d.values, sub.wind.values, sub.blk.values, q, K_APP) == 'GREEN'
        SP['band%g_ok_%g' % (e, q)] = sub.groupby(['case_id', 'merge_id']).g.all().reindex(pkey).fillna(False).to_numpy()
        sub['gw'] = sub.g & ~ws_blocks(sub.wind.values, sub.down.values, sub.n_open.values)
        SP['bandws%g_ok_%g' % (e, q)] = sub.groupby(['case_id', 'merge_id']).gw.all().reindex(pkey).fillna(False).to_numpy()
# every spot that was GREEN at some rate got all its turns
assert SP[pcand].set_index(['case_id', 'merge_id']).index.isin(PTS.set_index(['case_id', 'merge_id']).index).all()

def cut(lv, mask): return np.where((lv == 'GREEN') & mask, 'YELLOW', lv)
def pvariants(s, q):
    base = s['lv_%g' % q].values; w = cut(base, s.ws.values)
    v = {'rule': base, 'rule+check': w}
    for e in (0.0, 30.0): v['rule+band_north%g' % e] = cut(base, ~s['band%g_ok_%g' % (e, q)].values)
    for e in (0.0, 30.0): v['rule+check+band_north%g' % e] = cut(w, ~s['bandws%g_ok_%g' % (e, q)].values)
    v['rule+house_blocks'] = cut(base, s.house_block.values)
    hb = cut(w, s.house_block.values); v['rule+check+house_blocks'] = hb
    v['rule+check+house_blocks+band_north30'] = cut(hb, ~s['bandws30_ok_%g' % q].values)
    return v
PAIRED = {}
for mlab, s in (('merge0', SP[SP.merge_id == 0]), ('all_merges', SP)):
    s = s.reset_index(drop=True); op = s.ws_open.values >= 1
    for q in PQ:
        t = s.truth.values * q; vv = pvariants(s, q); base = vv['rule']; gb = base == 'GREEN'
        for vn, lv in vv.items():
            assert ((lv == 'RED') == (base == 'RED')).all() and not ((lv == 'GREEN') & ~gb).any()
            g = lv == 'GREEN'
            PAIRED[f'q{q:g}|{mlab}|{vn}'] = {
                'n_spots': int(len(s)), 'green': int(g.sum()), 'green_lt9': int((g & (t < 9)).sum()),
                'green_ge9': int((g & (t >= 9)).sum()), 'green_ge70': int((g & (t >= 70)).sum()),
                'green_max_truth_ppm': (R2(t[g].max(), 2) if g.any() else None),
                'green_open0': int((g & ~op).sum()), 'green_open1plus': int((g & op).sum()),
                'kept_pct_of_rule_green': pct(int(g.sum()), int(gb.sum())),
                'kept_pct_open0': pct(int((g & ~op).sum()), int((gb & ~op).sum())),
                'kept_pct_open1plus': pct(int((g & op).sum()), int((gb & op).sum())),
                'removed_truly_ge9': int((gb & ~g & (t >= 9)).sum()), 'removed_truly_lt9': int((gb & ~g & (t < 9)).sum())}
        PAIRED[f'q{q:g}|{mlab}|spots_open0'] = int((~op).sum()); PAIRED[f'q{q:g}|{mlab}|spots_open1plus'] = int(op.sum())
        PAIRED[f'q{q:g}|{mlab}|check_true'] = int(s.ws.sum())
# every plain-rule dangerous green in the paired runs, every merged version, and what each check does to it
MISSES = []
for q in PQ:
    vv = pvariants(SP, q); t = SP.truth.values * q
    for i in np.where((vv['rule'] == 'GREEN') & (t >= 9))[0]:
        r = SP.iloc[i]
        MISSES.append({'q_kgh': q, 'case_id': int(r.case_id), 'merge_id': int(r.merge_id), 'house': r.base_house,
                       'd_m': R2(r.d, 2), 'truth_ppm': R2(r.truth * q, 2), 'pred_worst_ppm': R2(r.pred * q, 3),
                       'wind_ms': R2(r.wind, 2), 'down_max': R2(r.ws_down, 4), 'n_open': int(r.ws_open),
                       'min_room_floor_z_m': R2(r.min_floor, 2), 'n_rooms': int(r.n_rooms),
                       'check_blocks': bool(r.ws), 'house_gate_blocks': bool(r.house_block),
                       'band0_alone_blocks': bool(not r['band0_ok_%g' % q]), 'band30_alone_blocks': bool(not r['band30_ok_%g' % q]),
                       'levels': {vn: lv[i] for vn, lv in vv.items()}})
# the miss's case in every version of its room list (merged or not), at 1 kg/h: does the rule call it Lower risk, and what each check does
MISS_CASE = []
vv1 = pvariants(SP, 1.0)
for i in np.where(SP.case_id.values == STEP1['miss']['case_id'])[0]:
    r = SP.iloc[i]
    MISS_CASE.append({'merge_id': int(r.merge_id), 'n_rooms': int(r.n_rooms), 'truth_ppm_1kgh': R2(r.truth, 2),
                      'pred_worst_ppm_1kgh': R2(r.pred, 3), 'pred_x_m9_1kgh': R2(r.pred * m9_for(1.0), 2),
                      'down_max': R2(r.ws_down, 4), 'check_blocks': bool(r.ws), 'house_gate_blocks': bool(r.house_block),
                      'band0_alone_blocks': bool(not r['band0_ok_1']), 'band30_alone_blocks': bool(not r['band30_ok_1']),
                      'levels_1kgh': {vn: lv[i] for vn, lv in vv1.items()}})
print('STEP 4 miss case, every room-list version:', json.dumps(MISS_CASE), flush=True)
print('STEP 4 paired dangerous greens of the plain rule (every merge):', json.dumps(MISSES), flush=True)
print('STEP 4', json.dumps({k: (v if not isinstance(v, dict) else {x: v[x] for x in ('green', 'green_ge9', 'green_max_truth_ppm')})
                            for k, v in PAIRED.items()}), '%.0fs' % (time.time() - t0), flush=True)

OUTJ = {'note': 'F2-C. NOT pre-registered (post-hoc; the F2 judge saw the merge-0 result first). The check is applied exactly as '
                'in ../wind_shadow/PREREGISTRATION.md. Simulation only (NIST CONTAM + plume formula). See README.md, RESULTS.md.',
        'run_started_utc': MY_START, 'timing_utc': TIMING,
        'inputs_sha256': {'genspot_xgb.json': sha(M + 'genspot_xgb.json'), 'feature_order.json': FO_SHA,
                          'paired_spot_scores_merge0.parquet': sha(PS + 'data/spot_scores_merge0.parquet'),
                          'wind_shadow_PREREGISTRATION.md': sha(WS + 'PREREGISTRATION.md'),
                          'wind_shadow_eval_wind_shadow.py': sha(WS + 'eval_wind_shadow.py')},
        'check': {'wind_ms_at_least': WS_WIND, 'max_f_gen_downwind_room_at_most': WS_DOWN, 'f_house_n_open_win_at_least': WS_OPEN},
        'red_trigger_factor_k_app': K_APP, 'm9': {'1': m9_for(1.0), '3': m9_for(3.0)}, 'band_turns_deg': {str(e): TURNS[e] for e in TURNS},
        'constants_used_in_text': {'truth_lines_ppm': [9, 70], 'green_floor_m': GREEN_D, 'green_floor_ft': 20,
                                   'max_wind_for_green_ms': MAXWIND, 'rates_kgh': [1, 3], 'band_north_error_deg': [0, 30],
                                   'basement_gate_lowest_floor_below_m': -0.5, 'room_gate_more_than': 13,
                                   'n_house_plans': int(FS.base_house.nunique()), 'n_frozen_spots_merge0': int((FS.merge_id == 0).sum()),
                                   'n_frozen_spot_versions': int(len(FS)), 'n_paired_settings': int(SP.pair_id.nunique()),
                                   'n_versions_of_miss_case': len(MISS_CASE),
                                   'paired_distance_range_m': [6.1, 15.0], 'paired_distance_range_ft': [20, 49]},
        'step1_judge_numbers_paired_merge0': STEP1,
        'step2_frozen_reproduced': FROZEN_REPRO,
        'step3_by_answer_frozen': BYANS,
        'step4_paired': {'n_spots_merge0': int((SP.merge_id == 0).sum()), 'n_spot_versions_all_merges': int(len(SP)),
                         'n_candidate_cases_turned': int(len(pcases)), 'tables': PAIRED, 'plain_rule_dangerous_greens': MISSES,
                         'miss_case_every_room_list_version_1kgh': MISS_CASE},
        'run_finished_utc': time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime())}
os.makedirs(OUT, exist_ok=True)
json.dump(OUTJ, open(OUT + '/results.json', 'w'), indent=1, default=float)
print('wrote', OUT + '/results.json', flush=True)
