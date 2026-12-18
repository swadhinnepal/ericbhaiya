"""Round 6: plain markdown tables (red/yellow/green by truth band, 0.15/1/3 kg/h) - D1s vs 3.0 baseline vs round-5 D1 (dev),
D1s vs 3.0 (AH-B), + 20 ft rule. -> /tmp/r6/out/TABLES_dev.md, TABLES_heldout.md"""
import sys, json; sys.path.insert(0, '/tmp/r6/src')
from common import *
BANDS = [('< 9 ppm', lambda t: t < 9), ('9-70 ppm', lambda t: (t >= 9) & (t < 70)), ('>= 70 ppm', lambda t: t >= 70)]
def rows(models, q):
    out = [f'| truth (worst room), {q:g} kg/h | n | ' + ' | '.join(f'{l}: red / yellow / green' for l, _ in models) + ' | 20 ft rule says OK |',
           '|---|---|' + '---|' * len(models) + '---|']
    A0 = models[0][1]
    for bn, f in BANDS:
        n = int(f(A0.truth.to_numpy() * q).sum()); cells = []
        for l, A in models:
            t = A.truth.to_numpy() * q; m = f(t); assert int(m.sum()) == n; lv = levels(A, q); nn = max(n, 1)
            r, y, g = [int(((lv == x) & m).sum()) for x in ('RED', 'YELLOW', 'GREEN')]
            cells.append(f'{100*r/nn:.1f} % / {100*y/nn:.1f} % / ' + (f'**{g}**' if bn != '< 9 ppm' else f'{100*g/nn:.1f} %'))
        ok = int(((A0.d_app.to_numpy() >= 6.1) & f(A0.truth.to_numpy() * q)).sum())
        out.append(f'| {bn} | {n:,} | ' + ' | '.join(cells) + ' | ' + (f'{100*ok/max(n,1):.1f} %' if bn == '< 9 ppm' else f'**{ok}**') + ' |')
    return out
def m0(df): return df[df.merge_id == 0].sort_values('case_id').reset_index(drop=True)
S = m0(pd.read_parquet('/tmp/r6/out/lofo_D1s_spots.parquet')); R5 = m0(pd.read_parquet('/tmp/r5/out/lofo_D1_spots.parquet'))
B = m0(pd.concat([pd.read_parquet('/tmp/r5/out/lofo_base30det_spots.parquet'), pd.read_parquet('/tmp/r5/out/ship30_AHAC_spots.parquet')]))
assert (S.case_id.values == B.case_id.values).all() and (S.case_id.values == R5.case_id.values).all()
md = []
sel_all = np.ones(len(S), bool); sel_det = S.family.isin(DET).to_numpy()
groups = [('all 6 training families (development, never-seen family)', sel_all), ('detached families DH-A, DH-B, DH-C, MH-A', sel_det),
          ('townhouse families AH-A, AH-C', ~sel_det)] + [(f'family {f}', (S.family == f).to_numpy()) for f in ['DH-A', 'DH-B', 'DH-C', 'MH-A', 'AH-A', 'AH-C']]
for grp, sel in groups:
    md += [f'#### Development: {grp} ({int(sel.sum()):,} spots)', '']
    for q in QS3:
        md += rows([('5.1 (D1s)', S[sel]), ('3.0', B[sel]), ('round-5 D1', R5[sel])], q) + ['']
open('/tmp/r6/out/TABLES_dev.md', 'w').write('\n'.join(md) + '\n')
if os.path.exists('/tmp/r6/out/heldout_spots.parquet'):
    H = pd.read_parquet('/tmp/r6/out/heldout_spots.parquet'); H = H[H.merge_id == 0].reset_index(drop=True)
    H3 = H.copy(); H3['pred'] = H3.pred_3_0; H3['blocked'] = H3.blocked_3_0
    H3['m9_1.0'] = REC['decision']['m9']['1']; H3['m9_0.15'] = REC['decision']['m9']['0.15']
    md = []
    for grp, sel in (('AH-B_(1) + AH-B_(2)', np.ones(len(H), bool)), ('AH-B_(1)', (H.base_house == 'AH-B_(1)_23.prj').to_numpy()), ('AH-B_(2)', (H.base_house == 'AH-B_(2)_23.prj').to_numpy())):
        md += [f'#### Held-out {grp} ({int(sel.sum()):,} spots, scored once in round 6)', '']
        for q in QS3:
            md += rows([('5.1 (D1s)', H[sel]), ('3.0', H3[sel])], q) + ['']
    open('/tmp/r6/out/TABLES_heldout.md', 'w').write('\n'.join(md) + '\n')
print('\n'.join(open('/tmp/r6/out/TABLES_dev.md').read().split('\n')[:30]))
