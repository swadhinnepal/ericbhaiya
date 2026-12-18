import json, math, numpy as np, pandas as pd, pyarrow.parquet as pq
B='/mnt/project-files/co-app/'
S=pd.read_parquet(B+'model/validation/round3_v4/predictions/v4_spots.parquet')
if 'key' not in S.columns: S=S.reset_index()
U=S[S.g_unmerged]; t=U.y_peak_ppm_upper
o={}
for nm,c in (('no_policy','ans_1'),('policy','ans_policy_1')):
    g=U[c]==0
    o[nm]={'green_ge70':int((g&(t>=70)).sum()),'green_ge9':int((g&(t>=9)).sum()),'green_lt9':int((g&(t<9)).sum()),
           'per_house_green_ge9':{h:int((g&(t>=9)&(U.house==h)).sum()) for h in sorted(U.house.unique())},
           'per_house_green_lt9':{h:int((g&(t<9)&(U.house==h)).sum()) for h in sorted(U.house.unique())}}
    ga=S[c]==0; ta=S.y_peak_ppm_upper
    o[nm]['allversions_green_ge9']=int((ga&(ta>=9)).sum())
o['blocked_share_per_house_unmerged']={h:round(float(U.blk_policy[U.house==h].mean()),3) for h in sorted(U.house.unique())}
# distance baseline tuned on 5 houses with same split-conformal alpha as the app (alpha .001)
def cq(x,alpha):
    x=np.sort(x); n=len(x); k=math.ceil((n+1)*(1-alpha)); return x[min(k,n)-1]
for alpha in (0.0005,0.001,0.002,0.005):
    ok=pd.Series(False,index=U.index); cuts=[]
    for h in sorted(U.house.unique()):
        tr=U[U.house!=h]; D=cq(tr.d[tr.y_peak_ppm_upper>=9].to_numpy(),alpha); cuts.append(round(float(D),2))
        ok|=(U.house==h)&(U.d>D)&(U.d>=6.1)
    o['dist_conformal_alpha_%g'%alpha]={'cuts':cuts,'ok_lt9':int((ok&(t<9)).sum()),'ok_ge9':int((ok&(t>=9)).sum()),'ok_ge70':int((ok&(t>=70)).sum())}
o['d_max']=float(S.d.max()); o['n_unmerged_d_gt_18.92']=int((U.d>18.92).sum())
o['green_d_range']=[float(U.d[U.ans_policy_1==0].min()),float(U.d[U.ans_policy_1==0].median())]
# the one >=9 green spot
x=U[(U.ans_policy_1==0)&(t>=9)]; o['the_green_ge9_spot']=x[['key','house','d','y_peak_ppm','y_peak_ppm_upper','p_outer']].to_dict('records')
# where are >=9 spots far away (what sets the distance cut)
far9=U[(t>=9)].sort_values('d').tail(5)[['house','d','y_peak_ppm_upper']]; o['farthest_ge9_spots']=far9.to_dict('records')
print(json.dumps(o,indent=1,default=str)); json.dump(o,open('/tmp/audit/extra.json','w'),indent=1,default=str)
