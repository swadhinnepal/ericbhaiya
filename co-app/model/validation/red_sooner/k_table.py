# Red-sooner k table at app generator sizes (model 3.0). RED: d<0.9144 or worst*q*k>=9. GREEN unchanged.
import pandas as pd, numpy as np, json
DEV='/mnt/project-files/co-app/model/validation/round3_v4/revalidation_dec17/blind/spot_predictions.parquet'
FRZ='/mnt/project-files/co-app/model/validation/frozen_house/spot_predictions.parquet'
dev=pd.read_parquet(DEV); frz=pd.read_parquet(FRZ).rename(columns={'d_app':'distance_m'})
M9={1.0:67.774,0.15:132.271}
def m9col(d,q):
    if q in (1.0,0.15):
        return d[f'm9_{q}'].values if f'm9_{q}' in d else np.full(len(d),M9[q])
    # other sizes: app uses the LARGEST m9 of the listed sizes
    a=d['m9_1.0'].values if 'm9_1.0' in d else np.full(len(d),M9[1.0])
    b=d['m9_0.15'].values if 'm9_0.15' in d else np.full(len(d),M9[0.15])
    return np.maximum(a,b)
rows=[]; out={}
for dn,d0 in (('hidden-house (6 detached)',dev),('never-seen townhouses',frz)):
    d=d0[d0.merge_id==0].reset_index(drop=True)
    for q in (0.15,1.0,1.5,3.0):
        t=d.truth.values*q; w=d.pred.values*q
        green=(d.distance_m.values>=6.1)&(w*m9col(d,q)<9)&(~d.blocked.values)&(d.wind.values<=10)
        for k in (1,1.5,2,3,4.5):
            red=(d.distance_m.values<0.9144)|(w*k>=9)
            lv=np.where(red,'R',np.where(green,'G','Y'))
            hi=t>=70; mid=(t>=9)&(t<70); lo=t<9
            r=dict(n_hi=int(hi.sum()),hi_yellow_pct=100*(lv[hi]=='Y').mean(),hi_green=int((lv[hi]=='G').sum()),
                   mid_yellow_pct=100*(lv[mid]=='Y').mean(),lo_red_pct=100*(lv[lo]=='R').mean(),
                   R=100*(lv=='R').mean(),Y=100*(lv=='Y').mean(),G=100*(lv=='G').mean())
            out[f'{dn}|q={q}|k={k}']=r
            rows.append(f"| {dn} | {q:g} | {k:g} ({9/k:.1f} ppm) | {r['hi_yellow_pct']:.1f}% of {r['n_hi']} (G {r['hi_green']}) | {r['mid_yellow_pct']:.1f}% | {r['lo_red_pct']:.1f}% | {r['R']:.0f}/{r['Y']:.0f}/{r['G']:.0f} |")
md="# Red-sooner k at app generator sizes (model 3.0, rooms as CONTAM has them, upper truth)\n\nRED if distance < 0.9144 m or worst middle estimate x q x k >= 9 ppm. GREEN unchanged (m9 for sizes other than 1 and 0.15 kg/h = largest m9, 132.271). Truth scaled by q.\n\n| test set | kg/h | k (red line) | >=70 ppm shown yellow | 9-70 shown yellow | <9 shown red | all spots R/Y/G % |\n|---|---|---|---|---|---|---|\n"+"\n".join(rows)+"\n"
open('/tmp/red2/k_table.md','w').write(md); json.dump(out,open('/tmp/red2/k_table.json','w'),indent=1)
print(md)
