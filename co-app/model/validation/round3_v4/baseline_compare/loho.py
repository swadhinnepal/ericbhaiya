import pandas as pd, numpy as np
s=pd.read_parquet('spots.parquet'); s=s[s.g_unmerged]
t=s.y_peak_ppm_upper; s=s.assign(hi=t>=70, ge9=t>=9, lo=t<9)
for thr,col in [(70,'hi'),(9,'ge9')]:
  for name,extra in [('distance only',None),('distance + downwind',True)]:
    ok_all=pd.Series(False,index=s.index)
    for h in s.house.unique():
        tr=s[s.house!=h]; te=s.house==h
        m=tr[col] if extra is None else tr[col]&(tr.wind>=0.5)&(tr.maxcos<=0)
        D=tr.d[m].max()
        ok=(s.d>D) if extra is None else (s.d>D)&(s.wind>=0.5)&(s.maxcos<=0)
        ok_all|=ok&te
    print(f'tuned on 5 houses for 0 misses at {thr}: {name:22s} OK>=70 {int((ok_all&s.hi).sum())}  OK>=9 {int((ok_all&s.ge9).sum())}  low passed {int((ok_all&s.lo).sum())} ({(ok_all&s.lo).mean()/s.lo.mean()*100:.1f}%)')
