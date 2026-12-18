"""POST-HOC (not pre-registered; written after the main results were read): is Heme's pair ordering better than a one-line wind rule?
Rule: of the two spots, the one more directly UPWIND of the house centre is worse (larger cos(side azimuth - wind-from direction)).
Same pairs, same truth (simulator worst room, y_peak_ppm_upper, merge 0) as score_pairs.py; Heme's side = the spot with the higher estimate.
Usage: python -I extra_wind_baseline.py <score_out> <sweep_glob> <out_json>"""
import sys, json, glob, math
import numpy as np, pandas as pd
S = pd.read_parquet(sys.argv[1].rstrip('/') + '/spot_scores_merge0.parquet')
SW = pd.concat([pd.read_parquet(f, columns=['case_id', 'gen_side_azm', 'wind_dir', 'wind_speed']) for f in sorted(glob.glob(sys.argv[2]))]).set_index('case_id')
A = S[S.slot == 0].set_index('pair_id'); B = S[S.slot == 1].set_index('pair_id'); idx = A.index.intersection(B.index); A, B = A.loc[idx], B.loc[idx]
cA = np.cos(np.radians(SW.loc[A.case_id, 'gen_side_azm'].to_numpy() - SW.loc[A.case_id, 'wind_dir'].to_numpy()))
cB = np.cos(np.radians(SW.loc[B.case_id, 'gen_side_azm'].to_numpy() - SW.loc[B.case_id, 'wind_dir'].to_numpy()))
wind_pick_A = cA > cB
truth_A_higher = A.truth.to_numpy() > B.truth.to_numpy()
heme_pick_A = A.pred.to_numpy() > B.pred.to_numpy()
rng = np.random.default_rng(20261218); ids = np.arange(len(A))
def boot(succ):
    succ = np.asarray(succ, float); d = rng.integers(0, len(succ), size=(10000, len(succ))); sh = succ[d].mean(1)
    return {'n': int(len(succ)), 'k': int(succ.sum()), 'share': float(succ.mean()), 'ci95_low': float(np.quantile(sh, .025)), 'ci95_high': float(np.quantile(sh, .975))}
out = {'all_pairs': {'n_pairs': int(len(A)), 'wind_rule_correct': boot(wind_pick_A == truth_A_higher), 'heme_estimate_correct': boot(heme_pick_A == truth_A_higher)}}
for q in (1.0, 3.0):
    red_A = (A['lv%g' % q] == 'RED').to_numpy(); red_B = (B['lv%g' % q] == 'RED').to_numpy(); mixed = red_A ^ red_B
    # on the pairs with one High risk spot: Heme's pick is the High risk spot; the wind rule picks the more upwind spot
    out['q%g_pairs_one_high_risk' % q] = {'n_pairs': int(mixed.sum()), 'wind_rule_correct': boot((wind_pick_A == truth_A_higher)[mixed]),
        'heme_high_risk_correct': boot((red_A == truth_A_higher)[mixed]), 'wind_rule_agrees_with_heme_high_risk_spot': float((wind_pick_A == red_A)[mixed].mean())}
json.dump(out, open(sys.argv[3], 'w'), indent=1); print(json.dumps(out, indent=1))
