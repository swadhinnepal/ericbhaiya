"""Round 5: plain markdown tables (red/yellow/green by truth band, 0.15/1/3 kg/h) for dev (record design vs 3.0 baseline)
and AH-B (5.0 vs 3.0), + 20 ft rule. usage: tables.py <lofo name> -> /tmp/r5/out/TABLES.md"""
import sys, json; sys.path.insert(0, '/tmp/r5/src')
from common import *
name = sys.argv[1]
BANDS = [('< 9 ppm', lambda t: t < 9), ('9-70 ppm', lambda t: (t >= 9) & (t < 70)), ('>= 70 ppm', lambda t: t >= 70)]
def rows(A, B, q, label_a, label_b):
    la, lb = levels(A, q), levels(B, q); ta, tb = A.truth.to_numpy() * q, B.truth.to_numpy() * q
    out = [f'| truth (worst room), {q:g} kg/h | n | {label_a}: red / yellow / green | {label_b}: red / yellow / green | 20 ft rule says OK |', '|---|---|---|---|---|']
    for bn, f in BANDS:
        ma, mb = f(ta), f(tb); n = int(ma.sum()); assert n == int(mb.sum())
        def fmt(l, m):
            nn = max(int(m.sum()), 1); r, y, g = [int(((l == x) & m).sum()) for x in ('RED', 'YELLOW', 'GREEN')]
            return f'{100*r/nn:.1f} % / {100*y/nn:.1f} % / ' + (f'**{g}**' if bn != '< 9 ppm' else f'{100*g/nn:.1f} %')
        ok = int(((A.d_app.to_numpy() >= 6.1) & ma).sum())
        out.append(f'| {bn} | {n:,} | {fmt(la, ma)} | {fmt(lb, mb)} | ' + (f'{100*ok/max(n,1):.1f} %' if bn == '< 9 ppm' else f'**{ok}**') + ' |')
    return out
md = []
S = pd.read_parquet(f'/tmp/r5/out/lofo_{name}_spots.parquet'); S = S[S.merge_id == 0].sort_values(['case_id']).reset_index(drop=True)
B = pd.concat([pd.read_parquet('/tmp/r5/out/lofo_base30det_spots.parquet'), pd.read_parquet('/tmp/r5/out/ship30_AHAC_spots.parquet')])
B = B[B.merge_id == 0].sort_values(['case_id']).reset_index(drop=True); assert (S.case_id.values == B.case_id.values).all()
for grp, sel in (('all 6 training families (development, never-seen family)', np.ones(len(S), bool)),
                 ('detached families DH-A, DH-B, DH-C, MH-A', S.family.isin(DET).to_numpy()),
                 ('townhouse families AH-A, AH-C', ~S.family.isin(DET).to_numpy())):
    md += [f'#### Development: {grp} ({int(sel.sum()):,} spots)', '']
    for q in QS3:
        md += rows(S[sel], B[sel], q, '5.0', '3.0') + ['']
open('/tmp/r5/out/TABLES_dev.md', 'w').write('\n'.join(md) + '\n')
if os.path.exists('/tmp/r5/out/heldout_spots.parquet'):
    H = pd.read_parquet('/tmp/r5/out/heldout_spots.parquet'); H = H[H.merge_id == 0].reset_index(drop=True)
    H3 = H.copy(); H3['pred'] = H3.pred_3_0; H3['blocked'] = H3.blocked_3_0
    H3['m9_1.0'] = REC['decision']['m9']['1']; H3['m9_0.15'] = REC['decision']['m9']['0.15']
    md = [f'#### Held-out AH-B (AH-B_(1) + AH-B_(2), {len(H):,} spots, scored once)', '']
    for q in QS3:
        md += rows(H, H3, q, '5.0', '3.0') + ['']
    open('/tmp/r5/out/TABLES_heldout.md', 'w').write('\n'.join(md) + '\n')
print(open('/tmp/r5/out/TABLES_dev.md').read()[:3000])
