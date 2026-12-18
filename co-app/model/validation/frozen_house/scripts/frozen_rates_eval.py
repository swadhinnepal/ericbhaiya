"""Frozen never-seen houses (NIST attached houses AH-*) re-scored at the app's REAL generator rates,
with the app's extra GreenGates checks that can be computed from the simulation data.

Post-hoc (NOT pre-registered): written 2026-12-17 after the frozen test (RESULTS.md) was done.
Nothing about the model, m9, the 9 ppm line, feature ranges, range policy or the rule is changed.

Usage:
  python -I frozen_rates_eval.py <work_dir> <out_dir>
    work_dir: scratch folder; gets a copy of ../../../../pipeline/*.py and the AH .prj files + NIST
              library files (the same layout the frozen sweep used: <work>/pipeline, <work>/data/houses)
    out_dir:  where rates_results.json is written

Rates (kg/h, = the app's GeneratorType.coKgPerHour x GeneratorSize.emissionScale):
  3.0   conventional, size "Not sure" (the app's default) or Large
  1.5   conventional, Medium
  1.0   conventional, Small (repeat of the frozen test, as a check)
  0.45  UL 2201 (x0.15), Large / Not sure
  0.225 UL 2201, Medium
  0.15  UL 2201, Small (repeat of the frozen test, as a check)
m9 as CoreMLPredictor.multiplier: the table value when the rate is 1 or 0.15, else the LARGEST m9 (132.271).

Shipping three-level rule (CoreMLPredictor.spotLevel), worst = max over the spot's rooms of the model's ppm x q:
  RED    d < 0.9144 m or worst >= 9
  GREEN  d >= 6.1 m and worst x m9 < 9 and wind <= 10 m/s and range policy does not block
  YELLOW otherwise
Truth = the frozen RESULTS.md truth (CONTAM worst room, max of central and cautious plume, y_peak_ppm_upper) x q
(CONTAM is linear in the source, as in the training labels).

Extra green checks (GreenGates.swift), each can only turn GREEN into YELLOW:
  house:  any room floor < -0.5 m (basement) or more than 13 rooms (f_house_n_rooms)
  band:   the spot must stay GREEN (same spotLevel incl. range policy) with the wind direction turned by every
          step of GreenGates.directionBand(northError): -(e + 11.25) .. +(e + 11.25) in equal steps <= 10 deg.
          e = 30 deg (north set by hand / unknown accuracy: HouseModel.maxNorthErrorDeg) and e = 0 (perfect north).
          Exhaust direction, generator position and everything else unchanged; features recomputed with the
          unchanged pipeline (features.rows_for_case), the model re-run on them.
  Not computable here (always passed in the simulation): attached-garage question (the sweep's outline already
  includes the garage = "garage in the plan"), missing forecast direction (every case has a direction),
  "an opening leads outside / no opening unchecked".
"""
import sys, os, json, math, shutil, glob, types, hashlib, time
import numpy as np, pandas as pd, xgboost as xgb

WORK, OUT = sys.argv[1], sys.argv[2]
HERE = '/mnt/project-files/co-app/'
M = HERE + 'model/'
FH = M + 'validation/frozen_house/'
sha = lambda p: hashlib.sha256(open(p, 'rb').read()).hexdigest()
assert sha(M + 'genspot_xgb.json') == 'e52ba5b2c7b1b2498543f4cda3b6cf541a51a4f3ea2c573bfd581f31eae97cdc'
assert sha(M + 'feature_order.json') == '42f89e68ba9218dd92db4d1a8d7a77ee3c68a202d05773e160d0f1312b0294bc'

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
R['pred'] = predict(R[FEATS].to_numpy()); R['blk'] = blocked(R[FEATS].to_numpy())
S = R.groupby(['case_id', 'merge_id'], sort=True).agg(
    base_house=('base_house', 'first'), d=('f_gen_dist_house_m', 'first'), wind=('f_wind_speed_ms', 'max'),
    truth=('y_peak_ppm_upper', 'max'), pred=('pred', 'max'), blk=('blk', 'any'),
    n_rooms=('f_house_n_rooms', 'max'), min_floor=('f_room_floor_z_m', 'min')).reset_index()
del R
# check against the frozen run's own spot table (same predictions, same blocking)
P = pd.read_parquet(FH + 'spot_predictions.parquet', columns=['case_id', 'merge_id', 'pred', 'blocked', 'truth'])
chk = S.merge(P, on=['case_id', 'merge_id'], suffixes=('', '_frozen'))
assert len(chk) == len(S) and np.allclose(chk.pred, chk.pred_frozen, rtol=1e-9, atol=1e-12) \
    and (chk.blk == chk.blocked).all() and np.allclose(chk.truth, chk.truth_frozen)
S['house_block'] = (S.min_floor < -0.5) | (S.n_rooms > 13)
# The gate as coded: any room floor < -0.5 m. In AH-A_(1), AH-B_(1), AH-B_(2) only the stair zone sits on the lower
# (garage) level, which NIST's CONTAM file puts at -2.2..-2.9 m; AH-C_(2) is the one house whose lowest level NIST
# names a basement (PREREGISTRATION.md). Both readings are reported.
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
with Pool(4) as pool: parts = pool.map(work, recs, chunksize=50)
rows = [x for p in parts for x in p]
print('turned rows', len(rows), '%.0fs' % (time.time() - t0), flush=True)
T = pd.DataFrame({'case_id': [r[0] for r in rows], 'merge_id': [r[1] for r in rows], 'turn': [r[2] for r in rows]})
X = np.array([r[3] for r in rows], dtype=np.float64); del rows, parts
T['pred'] = predict(X); T['blk'] = blocked(X); T['wind'] = X[:, FEATS.index('f_wind_speed_ms')]
T['d'] = X[:, FEATS.index('f_gen_dist_house_m')]
TS = T.groupby(['case_id', 'merge_id', 'turn']).agg(pred=('pred', 'max'), blk=('blk', 'any'),
                                                    wind=('wind', 'max'), d=('d', 'first')).reset_index()
key = pd.MultiIndex.from_frame(S[['case_id', 'merge_id']])
for e in (30.0, 0.0):
    for q in RATES:
        sub = TS[TS.turn.isin(TURNS[e])].copy()
        sub['g'] = level(sub.pred.values, sub.d.values, sub.wind.values, sub.blk.values, q) == 'GREEN'
        allg = sub.groupby(['case_id', 'merge_id']).g.all()
        ok = allg.reindex(key).fillna(False).to_numpy()      # spots never recomputed were never GREEN anyway
        S['band%g_ok_%g' % (e, q)] = ok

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
res = {'note': 'post-hoc, not pre-registered; see scripts/frozen_rates_eval.py docstring',
       'm9_used': {str(q): m9_for(q) for q in RATES}, 'band_turns_deg': {str(e): TURNS[e] for e in TURNS},
       'n_candidate_cases_recomputed': int(len(cases)), 'tables': {}, 'per_house_green': {}, 'house_block_spots': {}}
for mlab, s in (('merge0', S[S.merge_id == 0]), ('all_merges', S)):
    s = s.reset_index(drop=True)
    res['house_block_spots'][mlab] = {'basement': int((s.min_floor < -0.5).sum()), 'gt13_rooms': int((s.n_rooms > 13).sum()),
                                      'by_house': s.groupby('base_house').house_block.mean().round(4).to_dict()}
    for q in RATES:
        for vn, lv in variants(s, q).items():
            res['tables'][f'q{q:g}|{mlab}|{vn}'] = tab(s, lv, q)
            if mlab == 'merge0':
                res['per_house_green'].setdefault(f'q{q:g}|{vn}', {})
                for h in sorted(s.base_house.unique()):
                    m = (s.base_house == h).values; t = s.truth.values[m] * q; g = lv[m] == 'GREEN'
                    res['per_house_green'][f'q{q:g}|{vn}'][h] = {'green': int(g.sum()), 'lt9': int((t < 9).sum()),
                                                                'green_ge9': int((g & (t >= 9)).sum())}
os.makedirs(OUT, exist_ok=True)
json.dump(res, open(OUT + '/rates_results.json', 'w'), indent=1, default=float)
for k, v in res['tables'].items():
    if '|merge0|' in k:
        print(k, {b: [v[b]['n'], v[b]['RED'], v[b]['YELLOW'], v[b]['GREEN']] for b in ('<9', '9-70', '>=70')},
              'green%', v['green_share_all_spots'], 'ge9', v['green_truth_ge9'], 'ge70', v['green_truth_ge70'])
print(json.dumps(res['house_block_spots'], indent=1))
