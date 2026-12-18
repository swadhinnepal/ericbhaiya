# Independent recomputation of claims (2) and (3) from v4_spots.parquet + rooms_v4.parquet.
import json, math, numpy as np, pandas as pd, pyarrow.parquet as pq
B='/mnt/project-files/co-app/'
S=pd.read_parquet(B+'model/validation/round3_v4/predictions/v4_spots.parquet')
if 'key' not in S.columns: S=S.reset_index()
houses=sorted(S.house.unique()); hv=S.house.to_numpy(); d=S.d.to_numpy(); tU=S.y_peak_ppm_upper.to_numpy()
out={}
# ---- 1. nested margins, own implementation ----
def q(g,alpha):
    g=np.sort(g); n=len(g)
    if alpha<=0: return g[-1]
    k=math.ceil((n+1)*(1-alpha)); return g[min(k,n)-1]
def marg(t,p,thr,alpha):
    hot=t>=thr
    if not hot.any(): return 0.0
    return max(0.0,q(np.log10(thr)-np.log10(np.maximum(p[hot],1e-6)),alpha))
def answers(alpha, m_override=None):
    ans={g:np.full(len(S),-1) for g in (1.0,0.15)}; folds={}
    for h in houses:
        te=hv==h; cal=~te; pc=S['p_wo_'+h].to_numpy()[cal]; tc=tU[cal]; far=d[cal]>=6.1
        assert np.isfinite(pc).all() and np.isnan(S['p_wo_'+h].to_numpy()[te]).all()
        for g in (1.0,0.15):
            m70=10**marg(tc,pc,70/g,alpha); m9=10**marg(tc[far],pc[far],9/g,alpha)
            folds[(h,g)]=(m70,m9)
            w=S.p_outer.to_numpy()[te]*g; a=np.full(te.sum(),1)
            hi=w*m70>=70; lo=(~hi)&(d[te]>=6.1)&(w*m9<9); a[hi]=2; a[lo]=0; a[d[te]<0.9]=2
            ans[g][te]=a
    return ans,folds
ans,folds=answers(0.001)
saved=json.load(open(B+'model/validation/round3_v4/round3_results.json'))['folds']
out['margin_max_rel_diff_vs_saved']=max(abs(folds[(f['test_house'],g)][i]/f['%g'%g][k]-1) for f in saved for g in (1.0,0.15) for i,k in ((0,'m70'),(1,'m9')))
out['ans_mismatch_1']=int((ans[1.0]!=S.ans_1).sum()); out['ans_mismatch_0.15']=int((ans[0.15]!=S['ans_0.15']).sum())
# ---- 2. range-policy block, own implementation from rooms_v4 ----
feats=json.load(open(B+'data/features/rooms_v4.json'))['features']
pol=json.load(open(B+'model/validation/round3_v4/range_policy.json'))['features']
R=pq.read_table(B+'data/features/rooms_v4.parquet',columns=['case_id','merge_id','base_house','y_peak_ppm','y_mean_ppm']+feats).to_pandas()
R=R[np.isfinite(R.y_peak_ppm)&np.isfinite(R.y_mean_ppm)].reset_index(drop=True)
blk=np.zeros(len(R),bool); rh=R.base_house.to_numpy()
for h in houses:
    te=rh==h
    for f in feats:
        c=R[f].to_numpy(); lo,hi=c[~te].min(),c[~te].max(); w=hi-lo; lo-=1e-4*w; hi+=1e-4*w
        p=pol.get(f,{}); x=c[te]
        hit=(p.get('block_lower_below',True)&(x<lo))|(p.get('block_lower_above',True)&(x>hi))
        blk[np.where(te)[0][hit]]=True
R['key']=R.merge_id.astype(str)+'|'+R.case_id.astype(str); R['blk']=blk
kb=R.groupby('key').blk.max()
R['wind']=R.f_wind_speed_ms
S=S.set_index('key'); S['blk_mine']=kb.reindex(S.index).to_numpy(); S['wind_max']=R.groupby('key').wind.max().reindex(S.index).to_numpy()
S['ans_mine_1']=ans[1.0]; S['ans_mine_015']=ans[0.15]
out['blk_mismatch']=int((S.blk_mine!=S.blk_policy).sum()); out['wind_gt10_spots']=int((S.wind_max>10).sum())
for g,c,cm in ((1.0,'ans_policy_1','ans_mine_1'),(0.15,'ans_policy_0.15','ans_mine_015')):
    a=S[cm].to_numpy().copy(); a[S.blk_mine.to_numpy()&(a==0)]=1; S[cm+'_pol']=a
    out['ans_policy_mismatch_%g'%g]=int((a!=S[c]).sum())
# ---- 3. three-level rule (claim 2), unmerged, upper truth ----
U=S[S.g_unmerged]
out['n_unmerged']=len(U)
for g,cm in ((1.0,'ans_mine_1_pol'),(0.15,'ans_mine_015_pol')):
    t=U.y_peak_ppm_upper*g; red=(U.d<0.9)|(U.p_outer*g>=9); green=U[cm]==0; yel=~red&~green
    assert not (red&green).any()
    r={}
    for nm,m in (('lt9',t<9),('9to70',(t>=9)&(t<70)),('ge70',t>=70)):
        r[nm]={'n':int(m.sum()),'red%':round(100*red[m].mean(),2),'yellow%':round(100*yel[m].mean(),2),'green%':round(100*green[m].mean(),3),'green_n':int(green[m].sum())}
    r['share_all']={'red':round(100*red.mean(),1),'yellow':round(100*yel.mean(),1),'green':round(100*green.mean(),1)}
    r['20ft_OK_on_ge70']=int(((U.d>=6.096)&(t>=70)).sum()); r['20ft_OK_on_ge70_at_6.1']=int(((U.d>=6.1)&(t>=70)).sum())
    r['green_within_20ft']=int((green&(U.d<6.1)).sum())
    r['OLD_higher_pct']={nm:round(100*(U[cm]==2)[m].mean(),1) for nm,m in (('lt9',t<9),('9to70',(t>=9)&(t<70)),('ge70',t>=70))}
    out['three_level_%g'%g]=r
# all versions, central truth
t=S.y_peak_ppm; red=(S.d<0.9)|(S.p_outer>=9); green=S.ans_mine_1_pol==0
m=t>=70; out['allversions_central_ge70']={'n':int(m.sum()),'red%':round(100*red[m].mean(),1),'green_n':int(green[m].sum())}
# ---- 4. baseline compare (claim 3): own LOHO distance cut, unmerged, upper truth, 1 kg/h ----
t=U.y_peak_ppm_upper; green=U.ans_mine_1_pol==0
okd=pd.Series(False,index=U.index); cuts={}
for h in houses:
    tr=U[U.house!=h]; D=tr.d[tr.y_peak_ppm_upper>=9].max(); cuts[h]=round(float(D),2)
    okd|=(U.house==h)&(U.d>D)
out['claim3']={'green_lt9':int((green&(t<9)).sum()),'green_ge9':int((green&(t>=9)).sum()),'green_ge70':int((green&(t>=70)).sum()),
  'loho_dist_lt9':int((okd&(t<9)).sum()),'loho_dist_ge9':int((okd&(t>=9)).sum()),'loho_dist_ge70':int((okd&(t>=70)).sum()),'cuts_m':cuts,
  'n_lt9':int((t<9).sum()),'n_ge9':int((t>=9).sum()),'n_ge70':int((t>=70).sum()),
  'ratio':round((green&(t<9)).sum()/max(1,(okd&(t<9)).sum()),2)}
# oracle (pooled 6-house) distance cut for comparison
D6=U.d[t>=9].max(); out['claim3']['pooled6_cut_m']=round(float(D6),2); out['claim3']['pooled6_dist_lt9']=int(((U.d>D6)&(t<9)).sum())
# ---- 5. alpha sensitivity (development-choice check) ----
sens={}
for al in (0.0,0.0005,0.001,0.002,0.005,0.01):
    a,_=answers(al); a1=a[1.0].copy(); a1[S.blk_mine.to_numpy()&(a1==0)]=1
    um=S.g_unmerged.to_numpy(); tt=S.y_peak_ppm_upper.to_numpy()
    g=(a1==0)&um
    sens[al]={'green_ge70':int((g&(tt>=70)).sum()),'green_ge9':int((g&(tt>=9)).sum()),'green_lt9':int((g&(tt<9)).sum()),
              'green_ge9_allversions':int(((a1==0)&(tt>=9)).sum())}
out['alpha_sensitivity_1kg_unmerged_upper']=sens
# per-house green>=9 at alpha .001
gg=(S.ans_mine_1_pol==0)&S.g_unmerged
out['per_house_green_lt9']={h:int((gg&(S.house==h)&(S.y_peak_ppm_upper<9)).sum()) for h in houses}
out['per_house_green_ge9']={h:int((gg&(S.house==h)&(S.y_peak_ppm_upper>=9)).sum()) for h in houses}
out['folds_mine']={'%s|%g'%(h,g):[round(v[0],2),round(v[1],2)] for (h,g),v in folds.items()}
json.dump(out,open('/tmp/audit/recompute.json','w'),indent=1,default=str)
print(json.dumps(out,indent=1,default=str))
