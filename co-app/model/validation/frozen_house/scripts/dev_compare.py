"""Same accuracy statistics on the LOHO development predictions (6 training houses, each predicted by a model
that never saw it), for an apples-to-apples comparison with the frozen houses."""
import json, numpy as np, pandas as pd
from scipy.stats import spearmanr
B = '/mnt/project-files/co-app/'
R = pd.read_parquet(B + 'data/features/rooms_v4.parquet', columns=['case_id', 'merge_id', 'base_house', 'y_peak_ppm', 'y_peak_ppm_upper', 'f_gen_dist_house_m'])
P = pd.read_parquet(B + 'model/validation/round3_v4/predictions/v4_xgb_nested.parquet', columns=['outer'])
print(len(R), len(P))
assert len(R) == len(P)
R['pred'] = np.clip(10 ** P.outer.to_numpy().astype(np.float64) - 0.05, 0, None)
R = R[np.isfinite(R.y_peak_ppm_upper)]
F = 0.05
def acc(t, p):
    lr = np.log10(t + F) - np.log10(p + F); fac = 10 ** np.abs(lr)
    return dict(n=int(len(t)), factor_median=round(float(np.median(fac)), 2), factor_p90=round(float(np.quantile(fac, .9)), 1),
                rmse_log10=round(float(np.sqrt(np.mean(lr ** 2))), 3), bias_log10=round(float(np.mean(lr)), 3),
                spearman=round(float(spearmanr(t, p).statistic), 3), share_under_10x=round(float(np.mean(lr > 1)), 4))
R0 = R[R.merge_id == 0]
s0 = R0.groupby('case_id').agg(t=('y_peak_ppm_upper', 'max'), tc=('y_peak_ppm', 'max'), p=('pred', 'max'), d=('f_gen_dist_house_m', 'first'))
out = {'room_central': acc(R0.y_peak_ppm.values, R0.pred.values), 'room_upper': acc(R0.y_peak_ppm_upper.values, R0.pred.values),
       'spot_worst_central': acc(s0.tc.values, s0.p.values), 'spot_worst_upper': acc(s0.t.values, s0.p.values)}
for a, b in ((0, 2), (2, 6.1), (6.1, 12), (12, 21)):
    m = (s0.d >= a) & (s0.d < b); out[f'spot_upper_d_{a}-{b}'] = acc(s0[m].t.values, s0[m].p.values)
json.dump(out, open('/tmp/frozen/out/dev_loho_accuracy_same_stats.json', 'w'), indent=1)
print(json.dumps(out, indent=1))
