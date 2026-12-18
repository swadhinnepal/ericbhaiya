# C = leave-one-house-out. Reuses the blind rebuild's cached outer models (/tmp/blind/out/cache/outer_i.json,
# trained by blind/src/run.py with the same recipe) and checks them against blind/spot_predictions.parquet.
import sys, os; sys.path.insert(0, '/tmp/shuffle/src')
from common import *
BL = '/mnt/project-files/co-app/model/validation/round3_v4/revalidation_dec17/blind'
df = load(); HOUSES = sorted(df.base_house.unique()); assert len(HOUSES) == 6
pred = np.full(len(df), np.nan); fold = np.empty(len(df), object)
for i, H in enumerate(HOUSES):
    fn = f'/tmp/blind/out/cache/outer_{i}.json'
    if os.path.exists(fn):
        b = xgb.Booster(); b.load_model(fn)
    else:
        b = fit_mask(df, (df.base_house != H).to_numpy(), tag=f'C_outer{i}')
    te = (df.base_house == H).to_numpy()
    pred[te] = predict_ppm(b, df.loc[te, FEATS].to_numpy()); fold[te] = H
out = df[['case_id', 'merge_id', 'base_house', 'y_peak_ppm', 'y_peak_ppm_upper']].copy(); out['fold'] = fold; out['pred'] = pred
out.to_parquet('/tmp/shuffle/out/C_room_oof.parquet')
# check against blind spot predictions
s = spot_table(df, pred)
bs = pd.read_parquet(f'{BL}/spot_predictions.parquet', columns=['case_id', 'merge_id', 'pred', 'truth'])
m = s.merge(bs, on=['case_id', 'merge_id'], suffixes=('', '_blind'))
d = np.abs(np.log10(m.pred + FLOOR) - np.log10(m.pred_blind + FLOOR)).max()
print('spots', len(s), 'matched', len(m), 'max |dlog10| vs blind', d, 'truth equal', np.allclose(m.truth, m.truth_blind))
fi = json.load(open(f'{BL}/fold_info.json'))
info = {H: dict(m9=fi['folds'][H]['m9']['1.0']['m9'], n_calib_spots=fi['folds'][H]['m9']['1.0']['n_calib_spots'],
                allowed_misses=fi['folds'][H]['m9']['1.0']['allowed_misses']) for H in HOUSES}
json.dump(dict(scheme='C', folds=info, max_abs_dlog10_vs_blind=float(d), n_spots_matched=int(len(m))),
          open('/tmp/shuffle/out/C_info.json', 'w'), indent=1)
print(info)
