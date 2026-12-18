"""Side check (not asked for, development score): RED from the AI, GREEN from the P2 formula (its own nested m9)."""
import sys, json, numpy as np, pandas as pd
OUT = sys.argv[1] if len(sys.argv) > 1 else '/tmp/plumecmp/out'
R = json.load(open(f'{OUT}/results_raw.json')); SP = pd.read_parquet(f'{OUT}/spots_all_methods.parquet')
ai = SP[(SP.method == 'AI') & (SP.merge_id == 0)].reset_index(drop=True); p2 = SP[(SP.method == 'P2') & (SP.merge_id == 0)].reset_index(drop=True)
assert (ai.case_id == p2.case_id).all()
res = {}
for q in (1.0, 0.15):
    m9 = ai.base_house.map({h: v['m9'] for h, v in R['safety']['P2'][f'alpha=0.001|q={q}']['m9_per_fold'].items()})
    red = (ai.distance_m < 0.9144) | (ai.pred * q >= 9)
    green = ~red & (ai.distance_m >= 6.1) & (p2.pred * q * m9 < 9) & (ai.wind <= 10) & ~ai.blocked.astype(bool)
    t = ai.truth * q
    res[str(q)] = dict(green_ge70=int((green & (t >= 70)).sum()), green_ge9=int((green & (t >= 9)).sum()), green_lt9=int((green & (t < 9)).sum()),
                       n_lt9=int((t < 9).sum()), red_ge70=int((red & (t >= 70)).sum()), red_lt9=int((red & (t < 9)).sum()))
print(json.dumps(res, indent=1)); json.dump(res, open(f'{OUT}/hybrid_side_check.json', 'w'), indent=1)
