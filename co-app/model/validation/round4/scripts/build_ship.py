"""Round 4: write /tmp/r4/ship/{genspot_xgb.json, feature_order.json} for model 4.0 from the 3.0 feature_order.json
(every key kept; decision values, ranges, provenance updated). Decision values only come from train_final.py."""
import json, copy, hashlib, shutil, datetime, platform, os
import xgboost as xgb
SHIP = '/tmp/r4/ship/'; os.makedirs(SHIP, exist_ok=True)
old = json.load(open('/tmp/r4/data/feature_order_3.0.json'))
dv = json.load(open('/tmp/r4/final/decision_values.json')); fr = json.load(open('/tmp/r4/final/feature_ranges.json'))
tt = json.load(open('/tmp/r4/out/train_table.json')); dev = json.load(open('/tmp/r4/out/dev_lofo_results.json'))
shutil.copy('/tmp/r4/final/genspot_xgb.json', SHIP + 'genspot_xgb.json')
msha = hashlib.sha256(open(SHIP + 'genspot_xgb.json', 'rb').read()).hexdigest()
assert msha == dv['info']['model_sha256']
fo = copy.deepcopy(old); D = fo['decision']; dec = dv['decision']
D['m9'] = dec['m9']; D['m70'] = dec['m70']
D['how_sized'] = ("Round 4: from the pooled 6-family leave-one-FAMILY-out predictions over the 10 training houses (every "
                  "spot predicted by a model that never saw its design family; sibling plans held out together), rooms as "
                  "CONTAM has them (merge 0), upper truth: at most alpha9 of the spots >= 6.1 m away (sweep distance) whose "
                  "worst room is >= 9 ppm stay below 9 after x m9; m70 sized the same way on spots >= 70 ppm (legacy, decides "
                  "nothing). Values x1.0001 and rounded to 3 decimals as in ship.py.")
D['needed_per_house'] = dec['needed_per_house']; D['needed_per_family'] = dec['needed_per_family']
D['calibration_spots'] = dec['n_calib']
D['nested_loho_result'] = {'note': 'round 4: see validation_three_level and model/validation/round4/DEV_LOFO.md (the round-3 m70-rule tables are in model/validation/round3_v4/shipped_3.0/feature_order.json)'}
D['nested_loho_result_note'] = 'Round 4 replaced the round-3 m70-rule tables with the three-level development and held-out results (validation_three_level).'
D['app_rule']['rule_file'] = 'model/validation/round3_v4/three_level_rule.md (rule); model/validation/round4/RESULTS.md (model 4.0 validation)'
D['app_rule']['same_green_as_before'] = 'Same rule as model 3.0; round 4 changed the model, m9 and feature_ranges only.'
p = dev['pooled']['merge 0']
def ho_text():
    if not os.path.exists('/tmp/r4/out/heldout_results.json'):
        return 'not scored yet'
    h = json.load(open('/tmp/r4/out/heldout_results.json'))['tables']['merge 0']
    o = {}
    for k in ('1', '0.15'):
        for lab, key in (('4.0', 'final'), ('3.0', 'model_3_0')):
            c = h[k][key]['>=70']; n = sum(c.values()); g9 = h[k][key]['9-70']['GREEN'] + c['GREEN']
            lt = h[k][key]['<9']; nl = sum(lt.values())
            o[f'{k}kg_per_h_model_{lab}'] = f">= 70 ppm: {100*c['RED']/n:.1f} % red / {100*c['YELLOW']/n:.1f} % yellow / {c['GREEN']} green of {n}; >= 9 ppm green {g9}; < 9 ppm green {100*lt['GREEN']/nl:.1f} %"
    o['note'] = 'AH-B (AH-B_(1), AH-B_(2)) scored once, merge 0, upper truth, current red rule. Pre-registered pass (0 green >= 70) met; the 4.0 candidate was NOT shipped (amendment 1: lower red catch on detached houses in development, confirmed here on AH-B: 93.7 % vs 98.0 %).'
    return o
def row(q, b):
    c = p[q]['confusion'][b]; n = sum(c.values())
    return f"{100*c['RED']/n:.1f} % red / {100*c['YELLOW']/n:.1f} % yellow / {c['GREEN']} green ({100*c['GREEN']/n:.2f} %) of {n}"
D['validation_three_level'] = {
    'status': 'Round 4 (model 4.0). Development = nested leave-one-family-out over the 6 training families (10 houses); held-out test = NIST AH-B family (AH-B_(1), AH-B_(2)), never used for training, tuning, m9, ranges or rule. See model/validation/round4/RESULTS.md.',
    'sources': ['model/validation/round4/RESULTS.md', 'model/validation/round4/DEV_LOFO.md', 'model/validation/round4/PREREGISTRATION.md'],
    'dev_lofo_1kg_per_h': {'truth_lt_9ppm': row('1.0', '<9'), 'truth_9_to_70ppm': row('1.0', '9-70'), 'truth_ge_70ppm': row('1.0', '>=70')},
    'dev_lofo_0.15kg_per_h': {'truth_lt_9ppm': row('0.15', '<9'), 'truth_9_to_70ppm': row('0.15', '9-70'), 'truth_ge_70ppm': row('0.15', '>=70')},
    'held_out_AH_B': ho_text(),
    'previous_3_0': 'model/validation/round3_v4/shipped_3.0/feature_order.json validation_three_level',
}
# feature ranges + range policy (sides unchanged; min/max from all training rows)
fo['feature_ranges'] = fr
rp = fo['range_policy']; rp['version'] = 'round 4 (rooms_v4 + AH-A, AH-C): sides unchanged from round 3, min/max recomputed from the round-4 training rows'
for f, e in rp['features'].items():
    e['min'] = fr[f]['min']; e['max'] = fr[f]['max']
fo['hyperparameter_check'] = dict(old['hyperparameter_check'], round4='not re-searched (pre-registered: same recipe as 3.0)')
fo['train_rmse_log10'] = dv['info']['train_rmse_log10']; fo['n_rows'] = dv['info']['n_rows']; fo['n_cases'] = dv['info']['n_cases']
fo['houses'] = dv['info']['houses']; fo['families'] = dv['info']['families']; fo['held_out_family'] = 'AH-B'
fo['table'] = 'data/features/rooms_v4.parquet (all) + model/validation/frozen_house/data/rooms_frozen_ah.parquet (AH-A_(1), AH-A_(2), AH-C_(1), AH-C_(2); case_id + 1,000,000)'
fo['table_sha256'] = tt['sha256']; fo['table_inputs_sha256'] = {'rooms_v4.parquet': tt['inputs_sha256']['/tmp/r4/data/rooms_v4.parquet'], 'rooms_frozen_ah.parquet': tt['inputs_sha256']['/tmp/r4/data/rooms_frozen_ah.parquet']}
fo['source_sweep_sha256'] = {'sweep_v4': old['source_sweep_sha256'], 'frozen_ah': 'see model/validation/frozen_house/data/frozen_ah.manifest.json'}
fo['table_note'] = 'combined table built by model/validation/round4/scripts/build_train.py (byte-identical /tmp copies; sha256 checked)'
fo['party_walls'] = 'NIST attached houses: party walls have no flow paths in CONTAM (airtight); the features count them as outside walls because the app cannot tell them apart in a scan (checked: AH-A_(2) E/W and AH-C_(2) N/S party walls appear in the app wall list).'
fo['xgboost_version'] = xgb.__version__; fo['python'] = platform.python_version(); fo['model_sha256_16'] = msha[:16]
fo['trained_utc'] = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
fo['command'] = 'model/validation/round4/scripts: build_train.py; run_lofo.py; report_lofo.py; train_final.py; build_ship.py (xgb.train, QuantileDMatrix, nthread 4, seed 0)'
fo['model_version'] = '4.0 (round 4, rooms_v4 + 4 NIST attached houses)'
json.dump(fo, open(SHIP + 'feature_order.json', 'w'), indent=1, default=float)
print('m9', D['m9'], 'm70', D['m70']); print(json.dumps(D['validation_three_level'], indent=1))
