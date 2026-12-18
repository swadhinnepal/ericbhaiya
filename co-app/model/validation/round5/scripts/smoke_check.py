import sys
root = sys.argv[1]; sw = sys.argv[2]
sys.path.insert(0, root + '/pipeline')
import pandas as pd, numpy as np, features as F
df = pd.read_parquet(sw)
print(df.status.value_counts().to_dict(), df.placement.value_counts().to_dict())
t5 = F.build_table(df, 1, merge_variants=3, geometry='app', shared_walls=True)
t4 = F.build_table(df, 1, merge_variants=3, geometry='app', shared_walls=False)
m0 = t5[t5.merge_id == 0]
g = m0.groupby('case_id').agg(d=('distance_m', 'first'), dapp=('f_gen_dist_house_m', 'min'), dmax=('f_gen_dist_house_m', 'max'), h=('house_name', 'first'))
print('max |d_app - distance_m|', (g.d - g.dapp).abs().max(), (g.dmax - g.dapp).abs().max())
# generator in party strips?
bad = 0
for _, r in df.iterrows():
    v = F.variant_of(r.to_dict()); x0, x1, y0, y1 = F.building_outline(r.house_name, v)
    ps = F.party_sides(r.house_name)
    if 90.0 in ps and not (x0 - 1e-6 <= r.gen_x <= x1 + 1e-6): bad += 1
    if 0.0 in ps and not (y0 - 1e-6 <= r.gen_y <= y1 + 1e-6): bad += 1
print('generators outside the front/back strip:', bad)
print('rows v5', len(t5), 'v4', len(t4))
same_cols = [c for c in t4.columns]
diff = {f: float((t5[f] - t4[f]).abs().max()) for f in F.FEATURES}
print('features changed by v5 (max abs diff):', {k: round(v, 3) for k, v in diff.items() if v > 0})
print(t5.groupby('house_name')[['f_house_shared_wall_len_m', 'f_house_ext_wall_len_m']].agg(['min', 'max']))
print('labels identical:', all((t5[c] == t4[c]).all() for c in ['y_peak_ppm', 'y_peak_ppm_upper', 'room_name', 'merge_id']))
