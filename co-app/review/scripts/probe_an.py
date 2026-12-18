import pickle, numpy as np, pandas as pd, xgboost as xgb, sys
sys.path.insert(0, '/mnt/project-files/co-app/model')
import genspot_common as gc
out = pickle.load(open('/tmp/senior_review/probe.pkl', 'rb'))
b = xgb.Booster(); b.load_model('/mnt/project-files/co-app/model/genspot_xgb.json')
FE = b.feature_names
# batch every row set into one matrix
blocks, keys = [], []
for i, r in enumerate(out):
    for k in ('orig', 'rot', 'rot45', 'merged', 'nogarage', 'shift'):
        if k in r: blocks.append(np.asarray(r[k], dtype=np.float32)); keys.append((i, k, None))
    for j, x in enumerate(r['ray']):
        blocks.append(np.asarray(x, dtype=np.float32)); keys.append((i, 'ray', j))
X = np.vstack(blocks)
pr = gc.from_log(b.predict(xgb.DMatrix(X, feature_names=FE)))
pos = 0; res = [dict() for _ in out]; rays = [np.zeros(14) for _ in out]
for (i, k, j), blk in zip(keys, blocks):
    m = pr[pos:pos + len(blk)].max(); pos += len(blk)
    if k == 'ray': rays[i][j] = m
    else: res[i][k] = m
M = 18.39
recs = []
for r, d, ray in zip(out, res, rays):
    rec = {'t': r['t'], 'house': r['house'], 'd': r['d'], 'delta': r['rot_delta'], 'garage': r['garage_matters'], 'merged_nrooms': len(r['merged'])}
    rec.update(d)
    rec['ray_rise_any'] = float(max(ray[j] / max(ray[i], 1e-9) for i in range(14) for j in range(i + 1, 14)))
    rec['ray_far_over_near'] = float(ray[-1] / max(ray[0], 1e-9))
    recs.append(rec)
D = pd.DataFrame(recs)
hot = D.t >= 70
print("n spots", len(D), "hot", hot.sum())
for k in ['orig', 'rot45', 'rot', 'merged', 'nogarage']:
    miss = (hot & (D[k] * M < 70)).sum(); fa = (~hot & (D[k] * M >= 70)).sum()
    lr = np.log10(D[k] + 0.05) - np.log10(D['orig'] + 0.05)
    print("%-9s spot misses (x18.4) %3d of %d   false alarms %5d of %d   median |change| vs orig x%.2f   90th pct x%.2f  mean log %+.3f" % (k, miss, hot.sum(), fa, (~hot).sum(), 10**np.median(np.abs(lr)), 10**np.quantile(np.abs(lr), .9), lr.mean()))
sh = D.dropna(subset=['shift'])
hs = sh.t >= 70
lr = np.log10(sh['shift'] + 0.05) - np.log10(sh['orig'] + 0.05)
print("basement shift (n=%d, houses %s): misses orig %d -> shifted %d of %d; median change x%.2f, 90th x%.2f, mean log change %+.3f" % (len(sh), sh.house.unique(), (hs & (sh.orig*M<70)).sum(), (hs & (sh['shift']*M<70)).sum(), hs.sum(), 10**np.median(np.abs(lr)), 10**np.quantile(np.abs(lr), .9), lr.mean()))
g = D[D.garage]
lr = np.log10(g['nogarage'] + 0.05) - np.log10(g['orig'] + 0.05)
print("garage omitted (n=%d, houses %s): median change x%.2f, 90th x%.2f; misses %d -> %d of %d" % (len(g), g.house.unique(), 10**np.median(np.abs(lr)), 10**np.quantile(np.abs(lr), .9), ((g.t>=70)&(g.orig*M<70)).sum(), ((g.t>=70)&(g.nogarage*M<70)).sum(), (g.t>=70).sum()))
print("merged rooms per house:", D.groupby('house').merged_nrooms.first().to_dict())
for h, gg in D.groupby('house'):
    lr = np.log10(gg['merged'] + 0.05) - np.log10(gg['orig'] + 0.05)
    print("   merged %-16s mean log change %+.2f (x%.2f)  misses %d->%d of %d" % (h, lr.mean(), 10**lr.mean(), ((gg.t>=70)&(gg.orig*M<70)).sum(), ((gg.t>=70)&(gg.merged*M<70)).sum(), (gg.t>=70).sum()))
print("ray: share of rays where worst-room prediction RISES >1.25x farther out: %.1f%%, >2x: %.1f%%, >5x: %.1f%%; max x%.1f" % (100*(D.ray_rise_any>1.25).mean(), 100*(D.ray_rise_any>2).mean(), 100*(D.ray_rise_any>5).mean(), D.ray_rise_any.max()))
print("ray: share where 20 m prediction > 0.9 m prediction: %.1f%%" % (100*(D.ray_far_over_near > 1).mean()))
D.to_parquet('/tmp/senior_review/probe_res.parquet')
