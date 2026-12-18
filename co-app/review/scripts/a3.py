import json, numpy as np, pandas as pd, sys
sys.path.insert(0, '/mnt/project-files/co-app/model')
import genspot_common as gc
P = pd.read_parquet('/tmp/genspot_model/out_v2/loho_predictions.parquet')
folds = json.load(open('/mnt/project-files/co-app/model/validation/loho_folds.json'))
sp = pd.read_parquet('/tmp/senior_review/spots.parquet')
mg = {f['held_out']: f['margins_log10'] for f in folds}
P['ppm1'] = gc.from_log(P.xgb_mono.values)
P = P.join(sp[['nearest_opening_m']], on='case_id')

def level(ppm, d):
    # SafetyRules.level, vectorised. 0 lower, 1 cantTell, 2 higher
    out = np.where(ppm >= 70, 2, np.where(d < 6.1, np.where(ppm >= 9, 2, 1), np.where(ppm < 9, 0, 1)))
    return np.where(d < 0.9, 1, out)

def app(q, dcol, use_room=True, use_spot=True, mult_room=None, mult_spot=None):
    key = '%g' % q
    mr = P.house.map(lambda h: 10**mg[h]['room'][key]['0']).values if mult_room is None else mult_room
    ms = P.house.map(lambda h: 10**mg[h]['spot'][key]['0']).values if mult_spot is None else mult_spot
    ppm = P.ppm1.values * q
    d = P[dcol].values
    plain = level(ppm, d)
    room_lv = np.where((level(ppm * mr, d) == 2) & use_room, 2, plain)
    df = pd.DataFrame({'c': P.case_id.values, 'lv': room_lv, 'ppm': ppm, 'ms': ms, 'd': d, 't': P.true_ppm.values * q})
    g = df.groupby('c').agg(anyhi=('lv', lambda s: (s == 2).any()), anyct=('lv', lambda s: (s == 1).any()),
                            worst=('ppm', 'max'), ms=('ms', 'first'), d=('d', 'first'), t=('t', 'max'))
    sp_plain = level(g.worst.values, g.d.values)
    sp_m = level(g.worst.values * g.ms.values, g.d.values)
    spot_hi = (sp_m == 2) & use_spot
    overall = np.where(spot_hi | g.anyhi.values, 2, np.where(g.anyct.values, 1, 0))
    tc = np.digitize(g.t.values, [9, 70])  # 0 <9, 1 9-70, 2 >=70
    tab = pd.crosstab(pd.Series(tc, name='CONTAM worst room'), pd.Series(overall, name='app says'))
    tab.index = ['<9 ppm', '9-70', '>=70'][:len(tab.index)] if len(tab.index)==3 else tab.index
    tab.columns = [{0: 'Lower', 1: "Can't tell", 2: 'Higher'}[c] for c in tab.columns]
    return tab, g, overall, tc

for q in (1.0, 0.15):
    for dcol in ('distance_m', 'nearest_opening_m'):
        tab, g, ov, tc = app(q, dcol)
        print("\n=== app rule as shipped, q=%g kg/h, distance=%s ===" % (q, dcol)); print(tab.to_string())
        far = g.d.values >= 6.1
        print("  share of ALL spots called Higher: %.1f%%; of spots >=20 ft called Higher: %.1f%%; Lower: %.1f%%" % (100*(ov==2).mean(), 100*(ov[far]==2).mean(), 100*(ov==0).mean()))
        print("  truth <9 everywhere: %d spots; app Higher on them: %d (%.0f%%)" % ((tc==0).sum(), ((tc==0)&(ov==2)).sum(), 100*((tc==0)&(ov==2)).sum()/(tc==0).sum()))
        print("  'Lower' while some room >=9: %d; while >=70: %d" % (((ov==0)&(tc>=1)).sum(), ((ov==0)&(tc==2)).sum()))
    # spot-only rule (what RESULTS validates), for comparison
    tab, g, ov, tc = app(q, 'distance_m', use_room=False)
    print("\n=== spot-margin-only rule (as RESULTS describes) + SafetyRules, q=%g, distance_m ===" % q); print(tab.to_string())
    print("  'Lower' while some room >=9: %d" % (((ov==0)&(tc>=1)).sum()))
