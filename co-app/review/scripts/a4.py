import json, numpy as np, pandas as pd, sys
sys.path.insert(0, '/mnt/project-files/co-app/model')
import genspot_common as gc
P = pd.read_parquet('/tmp/genspot_model/out_v2/loho_predictions.parquet')
t = P.true_ppm.values; p = gc.from_log(P.xgb_mono.values)
err = P.xgb_mono.values - gc.to_log(t)
for lo, hi in [(0, 1), (1, 9), (9, 70), (70, 1e9)]:
    s = (t >= lo) & (t < hi)
    print("rooms truth %5g-%-5g n=%6d  median |factor| x%.2f  median ratio pred/true x%.2f  p90 |factor| x%.2f" % (lo, hi, s.sum(), 10**np.median(np.abs(err[s])), 10**np.median(err[s]), 10**np.quantile(np.abs(err[s]), .9)))
g = P.groupby('case_id').agg(t=('true_ppm', 'max'), p=('xgb_mono', 'max'), h=('house','first'))
g['pp'] = gc.from_log(g.p)
bins = [0, 1, 3, 9, 20, 40, 70, 150, 1e9]
g['bin'] = pd.cut(g.pp, bins, right=False)
tab = g.groupby('bin', observed=True).agg(n=('t', 'size'), med_true=('t', 'median'), p_ge9=('t', lambda s: (s >= 9).mean()), p_ge70=('t', lambda s: (s >= 70).mean()), p95_true=('t', lambda s: s.quantile(.95)))
print("\nSpot-level reliability (worst room, 1 kg/h, LOHO): given the model's raw worst-room prediction, what does CONTAM say?")
print(tab.to_string(float_format=lambda v: "%.3g" % v))
# spearman by house at spot level
from scipy.stats import spearmanr
print("\nspot-level Spearman by house:", {h: round(spearmanr(gg.t, gg.p).statistic, 3) for h, gg in g.groupby('h')})
