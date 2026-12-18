import pandas as pd, numpy as np, pyarrow.parquet as pq
V='/mnt/project-files/co-app/model/validation/round3_v4/predictions/v4_spots.parquet'
R='/mnt/project-files/co-app/data/features/rooms_v4.parquet'
s=pd.read_parquet(V).reset_index()
r=pq.read_table(R,columns=['case_id','merge_id','q_kg_h','f_gen_downwind_room','f_wind_speed_ms','f_gen_dist_house_m']).to_pandas()
print(s['key'].head(3).tolist(), r.q_kg_h.unique()[:5], r.merge_id.unique())
r['key']=r.merge_id.astype(str)+'|'+r.case_id.astype(str)
g=r.groupby('key').agg(maxcos=('f_gen_downwind_room','max'),wind=('f_wind_speed_ms','first'),dh=('f_gen_dist_house_m','first'))
s=s.merge(g,left_on='key',right_index=True,how='left')
print('unmatched',s.maxcos.isna().sum(), 'd vs dh max diff',(s.d-s.dh).abs().max())
s.to_parquet('/home/user/cmp/spots.parquet')
