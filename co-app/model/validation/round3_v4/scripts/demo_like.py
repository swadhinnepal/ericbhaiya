import sys, json
sys.path.insert(0, '/tmp/v4work/model')
import numpy as np, pandas as pd
import r3_eval
df = pd.read_parquet('/tmp/v4work/data/rooms_v4.parquet', columns=['case_id','merge_id','base_house','distance_m','f_house_n_rooms','f_house_height_m','f_house_volume_m3','f_wind_speed_ms','y_peak_ppm_upper'])
df['key'] = r3_eval.spot_key(df).to_numpy()
H = df.groupby('key').agg(n=('f_house_n_rooms','first'), hh=('f_house_height_m','max'), vol=('f_house_volume_m3','first'), wind=('f_wind_speed_ms','first'))
S = pd.read_parquet('/tmp/v4work/r3out/predictions/v4_spots.parquet')
S = S.join(H, on=S.index if 'key' not in S.columns else 'key') if 'key' in S.columns else S.join(H)
print(len(S), S[['n','hh','vol']].isna().sum().to_dict())
far = S.d >= 6.1
like = far & S.n.between(4, 6) & (S.hh < 3.2) & S.vol.between(250, 500)
out = {}
for nm, m in (('all spots >= 6.1 m (every house, every version)', far), ('demo-like: >= 6.1 m, 4-6 rooms visible, one storey (height < 3.2 m), 250-500 m3', like)):
    r = {'spots': int(m.sum()), 'houses': sorted(S.house[m].str.replace('_23.prj','').unique())}
    for g in ('1','0.15'):
        gg = float(g); t = S.y_peak_ppm_upper[m] * gg
        for pol in ('ans_policy_%s' % g,):
            a = S.loc[m, pol]
            r[g] = {'contam_truth_lt9_share': round(float((t < 9).mean()), 3), 'contam_truth_ge70_share': round(float((t >= 70).mean()), 3),
                    'Lower': int((a == 0).sum()), 'Lower_share': round(float((a == 0).mean()), 3),
                    'Lower_but_truth_ge9': int(((a == 0) & (t >= 9)).sum()), 'ge70_not_Higher': int(((a != 2) & (t >= 70)).sum()),
                    'CantTell': int((a == 1).sum()), 'Higher': int((a == 2).sum()),
                    'share_of_truly_lt9_that_got_Lower': round(float(((a == 0) & (t < 9)).sum() / max(1, (t < 9).sum())), 3)}
    out[nm] = r
# by distance band for demo-like
bands = [(6.1, 8), (8, 10), (10, 14), (14, 20.1)]
out['demo-like by distance (1 kg/h)'] = {}
for lo, hi in bands:
    m = like & (S.d >= lo) & (S.d < hi); a = S.loc[m, 'ans_policy_1']; t = S.y_peak_ppm_upper[m]
    out['demo-like by distance (1 kg/h)']['%g-%g m' % (lo, hi)] = {'spots': int(m.sum()), 'Lower_share': round(float((a == 0).mean()), 3),
        'contam_lt9_share': round(float((t < 9).mean()), 3), 'Lower_but_ge9': int(((a == 0) & (t >= 9)).sum())}
json.dump(out, open('/tmp/v4work/r3out/demo_like_loho.json', 'w'), indent=1)
print(json.dumps(out, indent=1))
