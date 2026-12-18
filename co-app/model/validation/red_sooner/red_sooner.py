import pandas as pd, numpy as np, json, itertools, sys
OUT=sys.argv[1] if len(sys.argv)>1 else '/tmp/red/'
DEV='/mnt/project-files/co-app/model/validation/round3_v4/revalidation_dec17/blind/spot_predictions.parquet'
FRZ='/mnt/project-files/co-app/model/validation/frozen_house/spot_predictions.parquet'
dev=pd.read_parquet(DEV); frz=pd.read_parquet(FRZ)
frz=frz.rename(columns={'d_app':'distance_m'})
M9={1.0:67.774,0.15:132.271}
for q in (1.0,0.15):
    if f'm9_{q}' not in frz: frz[f'm9_{q}']=M9[q]
def levels(d,q,k=1.0,T=None,Dred=None,extra=None):
    w=d.pred.values*q
    red=(d.distance_m.values<0.9144)|(w*k>=9)
    if T is not None: red=(d.distance_m.values<0.9144)|(w>=T)
    if Dred is not None: red|=d.distance_m.values<Dred
    if extra is not None: red|=extra(d)
    green=(d.distance_m.values>=6.1)&(w*d[f'm9_{q}'].values<9)&(~d.blocked.values)&(d.wind.values<=10)
    lv=np.where(red,'RED',np.where(green,'GREEN','YELLOW'))
    return lv
opts={'a current':dict()}
for k in (1.5,2,3,5,10): opts[f'b k={k} (RED if worst*q>={9/k:.2f})']=dict(k=k)
for D in (1.5,3): opts[f'd D_red={D} m']=dict(Dred=D)
# e: combos
for k,D in itertools.product((2,3,5),(1.5,3)): opts[f'e k={k} + D_red={D}']=dict(k=k,Dred=D)
for D,W in itertools.product((6.1,10,15),(2,3)):
    opts[f'e close+calm: dist<{D} & wind<={W}']=dict(extra=(lambda D,W:lambda d:(d.distance_m.values<D)&(d.wind.values<=W))(D,W))
    for k in (2,3):
        opts[f'e k={k} + close+calm dist<{D} & wind<={W}']=dict(k=k,extra=(lambda D,W:lambda d:(d.distance_m.values<D)&(d.wind.values<=W))(D,W))
def score(d,lv,truth):
    r={}
    for name,m in (('hi',truth>=70),('mid',(truth>=9)&(truth<70)),('lo',truth<9)):
        n=int(m.sum()); r[name+'_n']=n
        r[name+'_red']=int((lv[m]=='RED').sum()); r[name+'_yellow']=int((lv[m]=='YELLOW').sum()); r[name+'_green']=int((lv[m]=='GREEN').sum())
        r[name+'_red_pct']=100*r[name+'_red']/max(n,1)
    N=len(lv)
    for L in ('RED','YELLOW','GREEN'): r['share_'+L]=100*(lv==L).mean()
    return r
res={}
for dn,d0 in (('dev',dev),('frozen',frz)):
    for scope,d in (('merge0',d0[d0.merge_id==0].reset_index(drop=True)),('all_merges',d0.reset_index(drop=True))):
        for q in (1.0,0.15):
            for on,kw in opts.items():
                lv=levels(d,q,**kw); res[f"{dn}|{scope}|q={q}|{on}"]=score(d,lv,d.truth.values*q)
# baseline check vs stored levels
chk={}
for q in (1.0,0.15):
    d=dev[dev.merge_id==0]; chk[f'dev_q{q}_match_pct']=float((levels(d.reset_index(drop=True),q)==d[f'level_{q}'].values).mean()*100)
    d=frz[frz.merge_id==0]; chk[f'frz_q{q}_match_pct']=float((levels(d.reset_index(drop=True),q)==d[f'level_{q}'].values).mean()*100)
# yellow-dangerous profile
prof={}
for dn,d0 in (('dev',dev),('frozen',frz)):
  for q in (1.0,0.15):
    d=d0[d0.merge_id==0].reset_index(drop=True); lv=levels(d,q)
    y=d[(lv=="YELLOW")&(d.truth*q>=70)].copy(); y['ratio']=y.truth/y.pred; y['pred_q']=y.pred*q
    prof[f'{dn}|q={q}']=dict(n=len(y),
      distance=y.distance_m.describe(percentiles=[.1,.5,.9]).round(2).to_dict(),
      wind=y.wind.describe(percentiles=[.1,.5,.9]).round(2).to_dict(),
      pred=y.pred.describe(percentiles=[.1,.5,.9]).round(2).to_dict(),
      truth=y.truth.describe(percentiles=[.1,.5,.9]).round(1).to_dict(),
      truth_over_pred=y.ratio.describe(percentiles=[.1,.5,.9]).round(1).to_dict(),
      blocked_share=float(y.blocked.mean()),
      by_house=y.base_house.value_counts().to_dict() if dn=='dev' else y.base_house.value_counts().to_dict(),
      dist_bins=pd.cut(y.distance_m,[0,0.9144,1.5,3,6.1,10,100]).value_counts().sort_index().astype(int).rename(str).to_dict(),
      wind_bins=pd.cut(y.wind,[-1,1,2,3,5,10,100]).value_counts().sort_index().astype(int).rename(str).to_dict(),
      pred_q_bins=pd.cut(y.pred_q,[0,0.5,1,2,3,5,9]).value_counts().sort_index().astype(int).rename(str).to_dict())
json.dump(dict(check=chk,results=res,yellow_dangerous=prof),open(OUT+'results.json','w'),indent=1,default=str)
def row(dn,scope,q,on):
    r=res[f'{dn}|{scope}|q={q}|{on}']
    return f"| {on} | {r['hi_red_pct']:.1f}% ({r['hi_yellow']}Y/{r['hi_n']}) | {r['mid_red_pct']:.1f}% | {r['lo_red_pct']:.1f}% | {r['share_RED']:.1f}/{r['share_YELLOW']:.1f}/{r['share_GREEN']:.1f} |"
md=[]
hdr="| option | >=70 RED (YELLOW/n) | 9-70 RED | <9 false-RED | share R/Y/G % |\n|---|---|---|---|---|"
core=[o for o in opts if not o.startswith('e ')]
for scope in ('merge0','all_merges'):
  for dn in ('dev','frozen'):
    for q in (1.0,0.15):
        md.append(f"\n**{dn}, {scope}, q={q}**\n\n"+hdr)
        for o in core: md.append(row(dn,scope,q,o))
open(OUT+'tables_core.md','w').write('\n'.join(md))
print(json.dumps(chk))
