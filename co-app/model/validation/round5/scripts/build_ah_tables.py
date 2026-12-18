"""Round 5: per-room tables of the restricted-placement AH sweep. v5 (party walls not exterior + shared columns)
and v4 rules (what shipped model 3.0 / today's app computes). AH-B rows go to SEPARATE files (held out)."""
import sys, json, hashlib, time
sys.path.insert(0, '/tmp/r5/ah/pipeline')
import pandas as pd, numpy as np, features as F
t0 = time.time()
sw = pd.read_parquet('/tmp/sweep_ah_v5.parquet')
assert (sw.status == 'ok').all() and (sw.placement == 'open_sides_only').all()
info = {'party_sides': {h: F.party_sides(h) for h in sorted(sw.house_name.unique())}}
for tag, shared in (('v5', True), ('v4rules', False)):
    t = F.build_table(sw, 4, merge_variants=3, geometry='app', shared_walls=shared)
    fam = t.base_house.str.split('_\\(').str[0]
    for part, sel in (('train', fam != 'AH-B'), ('heldout_AHB', fam == 'AH-B')):
        out = f'/tmp/r5/data/rooms_ah_{tag}_{part}.parquet'
        t[sel].reset_index(drop=True).to_parquet(out, index=False)
        info[f'{tag}_{part}'] = dict(rows=int(sel.sum()), cases=int(t[sel].case_id.nunique()),
                                     houses=sorted(t[sel].base_house.unique()),
                                     sha256=hashlib.sha256(open(out, 'rb').read()).hexdigest())
        print(tag, part, info[f'{tag}_{part}'], f'{time.time()-t0:.0f}s', flush=True)
json.dump(info, open('/tmp/r5/out/ah_tables.json', 'w'), indent=1)
