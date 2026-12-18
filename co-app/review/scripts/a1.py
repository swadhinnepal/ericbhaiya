import json, numpy as np, pandas as pd, sys
sys.path.insert(0, '/mnt/project-files/co-app/model')
import genspot_common as gc
P = pd.read_parquet('/tmp/genspot_model/out_v2/loho_predictions.parquet')
folds = json.load(open('/mnt/project-files/co-app/model/validation/loho_folds.json'))
folds2 = json.load(open('/tmp/genspot_model/out_v2/loho_folds.json'))
print("folds identical to /tmp copy:", folds == folds2)
S = pd.read_parquet('/mnt/project-files/co-app/data/sweep/sweep_v2.parquet',
    columns=['case_id','base_house','distance_m','exhaust_mode','exhaust_dir_deg','gen_x','gen_y','wind_speed','wind_dir','nearest_opening_m','house_ach','leak_factor','n_windows','mirror','rot90','sx','sy'])
mg = {f['held_out']: f['margins_log10'] for f in folds}
P['m_spot1'] = P.house.map(lambda h: mg[h]['spot']['1']['0'])
P['m_spot015'] = P.house.map(lambda h: mg[h]['spot']['0.15']['0'])
P['m_room1'] = P.house.map(lambda h: mg[h]['room']['1']['0'])
P['m_room015'] = P.house.map(lambda h: mg[h]['room']['0.15']['0'])
for h in sorted(mg): print(h, "spot x%.1f / x%.1f  room x%.1f / x%.1f" % tuple(10**mg[h][l][g]['0'] for l,g in [('spot','1'),('spot','0.15'),('room','1'),('room','0.15')]))
P['pred_ppm'] = gc.from_log(P.xgb_mono)
g = P.groupby('case_id').agg(house=('house','first'), t=('true_ppm','max'), p=('xgb_mono','max'), d=('distance_m','first'),
     ms1=('m_spot1','first'), ms015=('m_spot015','first'), mr1=('m_room1','first'), mr015=('m_room015','first'),
     pl=('plume_only','max'))
# room-level max of (pred + room margin) -> same as max pred + margin since margin const per house
g = g.join(S.set_index('case_id')[['exhaust_mode','exhaust_dir_deg','gen_x','gen_y','nearest_opening_m','house_ach','leak_factor','wind_speed','n_windows']])
g.to_parquet('/tmp/senior_review/spots.parquet')
q=1.0
hot = g.t*q >= 70
flag = gc.from_log(g.p + g.ms1)*q >= 70
print("\nREPRO spot margin 1kg/h: misses %d of %d, false alarms %d of %d" % ((hot & ~flag).sum(), hot.sum(), (~hot & flag).sum(), (~hot).sum()))
print("misses by house:", g[hot & ~flag].house.value_counts().to_dict())
print("hot by house:", g[hot].house.value_counts().to_dict())
# required margin per house for zero spot misses (1 kg/h)
print("\nRequired spot margin per held-out house (zero misses, 1 kg/h) vs margin sized on other 5:")
for h, gg in g.groupby('house'):
    hh = gg[gg.t >= 70]
    need = (gc.to_log(70.0) - hh.p).max()
    gap = gc.to_log(70.0) - hh.p
    srt = np.sort(gap.values)[::-1]
    print("  %-9s need x%6.1f  got x%5.1f   2nd/3rd/5th largest need x%.1f x%.1f x%.1f   n_hot %d" % (h, 10**need, 10**gg.ms1.iloc[0], 10**srt[1], 10**srt[2], 10**srt[4], len(hh)))
# exhaust mode of the 400 far misses of the 20 ft rule
far = g.d >= 6.1
print("\n20ft rule misses (hot & far):", (hot & far).sum())
print(g[hot & far].exhaust_mode.value_counts().to_dict())
print("all spots exhaust mode:", g.exhaust_mode.value_counts().to_dict())
# exhaust pointing toward house centre? compute angle between exhaust and vector gen->house centre is not available; use mode
fa20 = (~hot & ~far).sum()
print("20ft false alarms:", fa20)
# 20ft + exhaust-away rule variant: OK only if far AND mode != 'toward'
ok2 = far & (g.exhaust_mode != 'toward')
print("20ft+not-toward: misses %d, false alarms %d" % ((hot & ok2).sum(), (~hot & ~ok2).sum()))
ok3 = far & (g.exhaust_mode == 'away')
print("20ft+away only: misses %d, false alarms %d" % ((hot & ok3).sum(), (~hot & ~ok3).sum()))
