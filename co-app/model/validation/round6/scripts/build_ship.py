"""Round 6 (copy of round-5 build_ship.py): write /tmp/r6/ship/{genspot_xgb.json, feature_order.json} for the D1s model (5.1 candidate if it passes, else the record model) from the shipped 3.0
feature_order.json (every key kept; features, decision values, ranges, range policy, provenance updated)."""
import json, copy, hashlib, shutil, datetime, platform, os, sys
import xgboost as xgb
sys.path.insert(0, '/tmp/r6/src'); from common import NEW, BLOCK
SHIP = '/tmp/r6/ship/'; os.makedirs(SHIP, exist_ok=True)
old = json.load(open('/tmp/r5/data/feature_order_3.0.json'))
dv = json.load(open('/tmp/r6/final/decision_values.json')); fr = json.load(open('/tmp/r6/final/feature_ranges.json'))
tt = json.load(open('/tmp/r5/out/train_table.json')); sel = json.load(open('/tmp/r6/out/design_selection.json'))
shutil.copy('/tmp/r6/final/genspot_xgb.json', SHIP + 'genspot_xgb.json')
msha = hashlib.sha256(open(SHIP + 'genspot_xgb.json', 'rb').read()).hexdigest(); assert msha == dv['info']['model_sha256']
feats = dv['info']['features']
fo = copy.deepcopy(old); D = fo['decision']; dec = dv['decision']
fo['features'] = feats
D['m9'] = dec['m9']; D['m70'] = dec['m70']
D['how_sized'] = ("Round 6 (STRATIFIED, pre-registered): m9 = the LARGER of two alpha-0.001 multipliers, one sized on the detached-family spots (DH-A, DH-B, DH-C, MH-A) and one on the townhouse-family spots (AH-A, AH-C) of the pooled 6-family leave-one-FAMILY-out predictions (DH-A, DH-B, DH-C, MH-A, AH-A, AH-C; every "
                  "spot predicted by a model that never saw its design family, sibling plans together), rooms as CONTAM has them "
                  "(merge 0), upper truth: at most alpha9 of the spots >= 6.1 m away (sweep distance) whose worst room is >= 9 ppm "
                  "stay below 9 after x m9 (per stratum); m70 pooled as in round 5 on spots >= 70 ppm (legacy, decides nothing). x1.0001, 3 decimals.")
D['needed_per_house'] = dec['needed_per_house']; D['needed_per_family'] = dec['needed_per_family']; D['calibration_spots'] = dec['n_calib']
D['nested_loho_result'] = {'note': 'round 6: see model/validation/round6/RESULTS.md and DEV.md'}; D['m9_strata'] = dec['m9_strata']; D['m9_pooled_round5_way_raw'] = dec['m9_pooled_round5_way_raw']
D['app_rule']['rule_file'] = 'model/validation/round3_v4/three_level_rule.md (rule); model/validation/round6/RESULTS.md (model 5.1 validation)'
D['app_rule']['same_green_as_before'] = 'Same rule as model 3.0 (red k = 3); rounds 5-6 changed the features (shared walls), the model, m9 (stratified sizing) and feature_ranges.'
assert D['app_rule']['red']['red_trigger_factor'] == 3.0
D['shipped'] = False
fo['feature_ranges'] = fr
rp = fo['range_policy']; rp['version'] = 'round 5 (rooms_v4 + AH-A, AH-C with shared walls): sides unchanged from round 3, min/max recomputed from the round-5 training rows'
for f in feats:
    if f not in rp['features']:
        rp['features'][f] = {'block_lower_below': BLOCK[f][0], 'block_lower_above': BLOCK[f][1],
                             'why_below': '0 = detached house (the training minimum); less shared wall = detached-like, covered',
                             'why_above': 'more shared wall than any training house: no evidence there, so GREEN is blocked (pre-registered)'}
    rp['features'][f]['min'] = fr[f]['min']; rp['features'][f]['max'] = fr[f]['max']
fo['hyperparameter_check'] = dict(old['hyperparameter_check'], round5='not re-searched (pre-registered: same recipe as 3.0)')
fo['train_rmse_log10'] = dv['info']['train_rmse_log10']; fo['n_rows'] = dv['info']['n_rows']; fo['n_cases'] = dv['info']['n_cases']
fo['houses'] = dv['info']['houses']; fo['families'] = dv['info']['families']; fo['held_out_family'] = 'AH-B'
fo['townhouse_row_weight'] = dv['info']['w_ah']; fo['design'] = dict(sel, chosen=dv['info']['design'])
fo['table'] = 'data/features/rooms_v4.parquet (all; v5 features == v4) + round-5 AH sweep (sweep.py --v4 --open-sides-only --seed 2329) AH-A_(1), AH-A_(2), AH-C_(1), AH-C_(2) with features.py --v5 rules (case_id + 1,000,000)'
fo['table_sha256'] = tt['sha256']; fo['table_inputs_sha256'] = tt['inputs_sha256']
fo['source_sweep_sha256'] = {'sweep_v4': old['source_sweep_sha256'], 'sweep_ah_v5': 'see model/validation/round5/data/sweep_ah_v5.manifest.json'}
fo['table_note'] = 'combined table built by model/validation/round5/scripts/build_train.py'
fo['feature_rules'] = 'v5 (model/FEATURE_SPEC.md "Changes in v5"): walls marked isShared are not outside walls; detached houses identical to v4'
fo['shared_walls'] = ('HouseModel walls with isShared = true (walls shared with a neighbour) are skipped in extWallPieces, so they give no '
                      'wall length, faces/wind-into value or plume sample point. ' + ('f_house_shared_wall_len_m = sum over rooms of the shared '
                      'pieces along the room edges (same rule).' if NEW in feats else 'The model does not use a shared-wall length feature.'))
fo['features_code_sha1'] = 'pipeline/features.py v5 (round 5)'; fo['feature_spec_note'] = 'Features follow model/FEATURE_SPEC.md v5 ("Changes in v5": walls with isShared are not outside walls) with the 30 features of 3.0; no shared-wall length feature.'
fo['xgboost_version'] = xgb.__version__; fo['python'] = platform.python_version(); fo['model_sha256_16'] = msha[:16]
fo['trained_utc'] = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
fo['command'] = 'model/validation/round5/scripts: build_train.py, run_lofo.py (D1 models); model/validation/round6/scripts: run_lofo_s.py; report_dev.py; train_final.py; build_ship.py (xgb.train, QuantileDMatrix, nthread 4, seed 0)'
PASS = sel['ship_possible']
D['shipped'] = False
fo['model_version'] = '5.1 candidate' if PASS else '5.1 NOT SHIPPED (round-6 record model)'
fo['model_version_note'] = ('5.1 CANDIDATE (round 6: round-5 D1 + stratified m9). Not in model/: the main session swaps it in after the app team ports FEATURE_SPEC "Changes in v5".' if PASS else 'NOT SHIPPED: round 6 failed pre-registered development criterion (c); kept for the record only (AH-B scored once with it).')
json.dump(fo, open(SHIP + 'feature_order.json', 'w'), indent=1, default=float)
print('features', len(feats), 'm9', D['m9'], 'm70', D['m70'])
