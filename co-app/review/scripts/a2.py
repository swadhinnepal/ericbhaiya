import json, numpy as np, pandas as pd, sys
sys.path.insert(0, '/mnt/project-files/co-app/model')
import genspot_common as gc
P = pd.read_parquet('/tmp/genspot_model/out_v2/loho_predictions.parquet')
folds = json.load(open('/mnt/project-files/co-app/model/validation/loho_folds.json'))
R = pd.read_parquet('/mnt/project-files/co-app/data/features/rooms_v2.parquet')
assert (R.case_id.values == P.case_id.values).all() and np.allclose(R.y_peak_ppm.values, P.true_ppm.values)
P['base'] = R.base_house.values
y = gc.to_log(P.true_ppm.values)
houses = sorted(P.house.unique())
L70 = gc.to_log(70.0)

def spot_eval(pred_log, margin_by_house, label):
    df = pd.DataFrame({'case_id': P.case_id, 'house': P.house, 't': P.true_ppm, 'p': pred_log})
    g = df.groupby('case_id').agg(house=('house','first'), t=('t','max'), p=('p','max'))
    m = g.house.map(margin_by_house)
    flag = g.p + m >= L70
    hot = g.t >= 70
    per = g[hot & ~flag].house.value_counts().to_dict()
    print("%-38s misses %5d of %d   false alarms %6d of %d   (misses by house %s; margins x%s)" % (label, (hot&~flag).sum(), hot.sum(), (~hot&flag).sum(), (~hot).sum(), per,
          ",".join("%.0f" % 10**v for v in margin_by_house.values())))
    return g

# --- XGB as shipped (from folds)
mg = {f['held_out']: f['margins_log10']['spot']['1']['0'] for f in folds}
spot_eval(P.xgb_mono.values, mg, "XGB mono + fold spot margin")

# --- a 1-feature line baseline with the SAME nested margin procedure
def line_baseline(xcol_values, label, choose=None):
    pred = np.full(len(P), np.nan); margins = {}
    for h in houses:
        te = (P.house == h).values
        x = xcol_values
        a, b = gc.fit_line(x[~te], y[~te]); pred[te] = a + b * x[te]
        # inner OOF on the 5 training houses
        oof = np.full(len(P), np.nan)
        for k in houses:
            if k == h: continue
            tk = (P.house == k).values; tr = ~te & ~tk
            a2, b2 = gc.fit_line(x[tr], y[tr]); oof[tk] = a2 + b2 * x[tk]
        d = pd.DataFrame({'c': P.case_id[~te], 't': P.true_ppm[~te], 'p': oof[~te]}).groupby('c').max()
        hot = d.t >= 70
        margins[h] = max(0.0, float((L70 - d.p[hot]).max()))
    return spot_eval(pred, margins, label)

dist = np.log10(np.clip(R.distance_m.values, 0.1, None))
line_baseline(dist, "distance line + nested margin")
for f in ['f_plume_house_max_ppm', 'f_plume_house_windward_ppm', 'f_plume_room_max_ppm']:
    x = np.log10(R[f].values + 1e-3)
    line_baseline(x, "%s line + nested margin" % f.replace('f_plume_', 'plume:'))

# --- distance threshold at matched false-alarm count
sp = pd.read_parquet('/tmp/senior_review/spots.parquet')
hot = sp.t >= 70
for target_fa in [20753, 23146]:
    ds = np.sort(sp.d.values)
    best = None
    for dstar in np.linspace(3, 20, 341):
        fa = ((~hot) & (sp.d < dstar)).sum()
        if best is None or abs(fa - target_fa) < abs(best[1] - target_fa): best = (dstar, fa, (hot & (sp.d >= dstar)).sum())
    print("distance threshold with ~%d false alarms: d*=%.2f m (%.0f ft): misses %d, false alarms %d" % (target_fa, best[0], best[0]/0.3048, best[2], best[1]))
# distance threshold sized on 5 training houses for zero misses
tot_m = tot_fa = 0
for h in houses:
    tr = (sp.house != h); te = ~tr
    dstar = sp.d[tr & hot].max() + 1e-9
    tot_m += (te & hot & (sp.d >= dstar)).sum(); tot_fa += (te & ~hot & (sp.d < dstar)).sum()
    print("   held out %s: d* sized on others = %.2f m" % (h, dstar))
print("distance rule sized for 0 misses on 5 houses: misses %d, false alarms %d" % (tot_m, tot_fa))
