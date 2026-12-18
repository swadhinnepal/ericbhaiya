"""Exploratory (NOT pre-registered) breakdowns, run after the pre-registered scoring."""
import sys, json, numpy as np, pandas as pd
OUT = sys.argv[1]; SWEEP = sys.argv[2]
S = pd.read_parquet(OUT + '/spot_predictions.parquet'); R = pd.read_parquet(OUT + '/room_predictions.parquet')
F = 0.05
def acc(t, p):
    lr = np.log10(t + F) - np.log10(p + F); fac = 10 ** np.abs(lr)
    from scipy.stats import spearmanr
    return dict(n=int(len(t)), factor_median=round(float(np.median(fac)), 2), factor_p90=round(float(np.quantile(fac, .9)), 1),
                rmse_log10=round(float(np.sqrt(np.mean(lr ** 2))), 3), spearman=round(float(spearmanr(t, p).statistic), 3),
                share_under_10x=round(float(np.mean(lr > 1)), 4))
s0 = S[S.merge_id == 0]; fb = s0.set_index('case_id').front_back
R0 = R[R.merge_id == 0].copy(); R0['fb'] = R0.case_id.map(fb)
out = {'room_central_front_back': acc(R0[R0.fb].y_peak_ppm.values, R0[R0.fb].pred.values),
       'room_central_beyond_party_plane': acc(R0[~R0.fb].y_peak_ppm.values, R0[~R0.fb].pred.values),
       'spot_upper_front_back': acc(s0[s0.front_back].truth.values, s0[s0.front_back].pred.values),
       'spot_upper_beyond_party_plane': acc(s0[~s0.front_back].truth.values, s0[~s0.front_back].pred.values)}
# by distance band, spot level, upper truth
for a, b in ((0, 2), (2, 6.1), (6.1, 12), (12, 21)):
    m = (s0.d_app >= a) & (s0.d_app < b)
    out[f'spot_upper_d_{a}-{b}'] = acc(s0[m].truth.values, s0[m].pred.values)
# details of the >=9 GREEN spots from the sweep
sw = pd.read_parquet(SWEEP, columns=['case_id', 'house_name', 'distance_m', 'angle_deg', 'wind_speed', 'wind_dir', 'temp_c', 'indoor_c',
                                    'leak_factor', 'exhaust', 'n_windows', 'win_room', 'win_kind', 'worst_room', 'sx', 'sy', 'ceil_f',
                                    'max_room_peak_ppm', 'max_room_peak_ppm_cautious', 'max_outdoor_ppm', 'nearest_opening_m', 'house_ach'],
                     filters=[('case_id', 'in', [3284, 15263])])
out['green_ge9_cases'] = json.loads(sw.to_json(orient='records'))
json.dump(out, open(OUT + '/extras_posthoc.json', 'w'), indent=1)
print(json.dumps(out, indent=1))
