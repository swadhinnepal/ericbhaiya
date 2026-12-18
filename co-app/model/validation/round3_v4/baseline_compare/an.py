import pandas as pd, numpy as np
s=pd.read_parquet('spots.parquet')
def rep(s,label,q=1.0,ansc='ans_policy_1'):
    t=s.y_peak_ppm_upper*q
    hi=t>=70; mid=(t>=9)&(t<70); lo=t<9; ge9=t>=9
    F=6.096
    D70=s.d[hi].max(); D9=s.d[ge9].max()
    rules={
     'Heme green':s[ansc]==0,
     '20 ft':s.d>=F,
     '20 ft + downwind (wind>=0.5, no room downwind of gen)':(s.d>=F)&(s.wind>=0.5)&(s.maxcos<=0),
     f'distance tuned to 0 misses >=70 (>= {D70:.1f} m)':s.d>D70,
     f'distance tuned to 0 misses >=9 (>= {D9:.1f} m)':s.d>D9,
    }
    red=(s.d<0.9)|(s.p_outer*q>=9)
    print(f'\n== {label}  q={q}  spots {len(s)}  >=70:{hi.sum()}  9-70:{mid.sum()}  <9:{lo.sum()}')
    for k,ok in rules.items():
        print(f'{k:60s} OK>=70 {int((ok&hi).sum()):5d} ({(ok&hi).sum()/hi.sum()*100:5.1f}%)  OK 9-70 {int((ok&mid).sum()):5d}  OK>=9 {int((ok&ge9).sum()):5d} ({(ok&ge9).sum()/ge9.sum()*100:4.1f}%)  low passed {int((ok&lo).sum()):6d} ({(ok&lo).sum()/lo.sum()*100:4.1f}%)  OKshare {ok.mean()*100:4.1f}%')
    g=s[ansc]==0; y=~red&~g
    for nm,m in [('>=70',hi),('9-70',mid),('<9',lo)]:
        print(f'Heme 3-level {nm}: red {red[m].mean()*100:.1f}% yellow {y[m].mean()*100:.1f}% green {g[m].mean()*100:.2f}%')
    # within the 20ft-OK group
    ok20=s.d>=F
    print('among spots 20 ft calls OK:', ok20.sum(), ' >=70 there', (ok20&hi).sum(), ' Heme red/yellow/green on those:', (red&ok20&hi).sum(), (y&ok20&hi).sum(), (g&ok20&hi).sum())
    print('  >=9 there',(ok20&ge9).sum(),' Heme green on those', (g&ok20&ge9).sum(), ' Heme red on those', (red&ok20&ge9).sum())
    print('  low there',(ok20&lo).sum(),' Heme green', (g&ok20&lo).sum())
    for w in ['0 m/s (calm)']:
        m=s.g_wind==w
        print('calm: >=70',(hi&m).sum(),' 20ft OK',(ok20&hi&m).sum(),' Heme green',(g&hi&m).sum())
u=s[s.g_unmerged]
rep(u,'unmerged')
rep(u,'unmerged',0.15,'ans_policy_0.15')
rep(s,'all versions')
