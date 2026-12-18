"""Round 4 diagnostic (development only, AH-B never loaded): does adding the townhouse rows hurt the detached
families? For each detached family held out, train on the other 5 training families with the AH rows weighted
w in {0, 0.25, 1} (w=1 = the round-4 LOFO outer model, cached). Report >= 70 ppm RED catch (RED = d_app < 0.9144 or
worst >= 9 at 1 kg/h), worst-room bias / accuracy, all on merge 0 spots."""
import sys, os; sys.path.insert(0, '/tmp/r4/src')
from common import *
from scipy.stats import spearmanr
df = load()
FAMS = sorted(df.family.unique())
def fitw(train_fams, w_ah, tag):
    fn = f'{CACHE}/diag_{tag}.json'
    if os.path.exists(fn):
        b = xgb.Booster(); b.load_model(fn); return b
    tr = df[df.family.isin(train_fams)]
    if w_ah == 0: tr = tr[~tr.family.str.startswith('AH')]
    w = np.where(tr.family.str.startswith('AH'), w_ah, 1.0).astype(np.float32)
    hp = dict(HP); n = hp.pop('n_estimators'); params = dict(hp, nthread=4, seed=0)
    params['monotone_constraints'] = '(' + ','.join(str(MONO.get(f, 0)) for f in FEATS) + ')'
    d = xgb.QuantileDMatrix(tr[FEATS].to_numpy(), label=np.log10(tr.y_peak_ppm.to_numpy() + FLOOR), weight=w, nthread=4)
    t = time.time(); b = xgb.train(params, d, num_boost_round=n); b.save_model(fn)
    print(f'fit {tag} rows={len(tr)} {time.time()-t:.0f}s', flush=True); return b
rows = []
for H in ['DH-A', 'DH-B', 'DH-C', 'MH-A', 'AH-A', 'AH-C']:
    trainF = [f for f in FAMS if f != H]
    te = df[(df.family == H) & (df.merge_id == 0)]
    for w in ([0.0, 0.25, 1.0] if H.startswith('DH') or H.startswith('MH') else [0.25, 1.0]):
        if w == 1.0:
            b = xgb.Booster(); b.load_model(f'{CACHE}/outer_{H}.json')
        else:
            b = fitw(trainF, w, f'{H}_w{w}')
        s = spot_table(te, predict_ppm(b, te[FEATS].to_numpy()))
        hot = s.truth >= 70; red = (s.d_app < 0.9144) | (s.pred >= 9)
        lt, lp = np.log10(s.truth + FLOOR), np.log10(s.pred + FLOOR)
        rows.append(dict(family=H, w_ah=w, n70=int(hot.sum()), red70=float(red[hot].mean()), yellow70=int((hot & ~red).sum()),
                         red_9_70=float(red[(s.truth >= 9) & ~hot].mean()), false_red_lt9=float(red[s.truth < 9].mean()),
                         bias_log10=float(np.mean(lt - lp)), median_factor=float(10 ** np.median(np.abs(lt - lp))),
                         spearman=float(spearmanr(s.truth, s.pred).statistic)))
        print(rows[-1], flush=True)
R = pd.DataFrame(rows); R.to_csv('/tmp/r4/out/diag_weight.csv', index=False)
det = R[~R.family.str.startswith('AH')]
for w, g in det.groupby('w_ah'):
    print('detached pooled w=', w, 'RED>=70', (g.red70 * g.n70).sum() / g.n70.sum(), 'yellow70', g.yellow70.sum(), 'of', g.n70.sum())
