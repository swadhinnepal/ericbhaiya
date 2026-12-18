import sys, json, numpy as np, pandas as pd, time
sys.path.insert(0, '/mnt/project-files/co-app/model')
import genspot_common as gc
df, feats = gc.load_table('/mnt/project-files/co-app/data/features/rooms_v2.parquet')
df = gc.subsample_cases(df, 160000, seed=1)
params = {"max_depth": 8, "learning_rate": 0.03, "min_child_weight": 1, "subsample": 1.0, "colsample_bytree": 0.6, "reg_lambda": 3.0}
HOUSE = ["f_house_n_rooms", "f_house_volume_m3", "f_house_height_m", "f_house_ext_wall_len_m"]
y = gc.to_log(df.y_peak_ppm.values)
out = {}
for name, fs in [("all30", feats), ("no_house_geom", [f for f in feats if f not in HOUSE])]:
    mono, _ = gc.monotone_vector(fs)
    X = df[fs].to_numpy(np.float32)
    pred = np.full(len(df), np.nan)
    t0 = time.time()
    for h in sorted(df.base_house.unique()):
        te = (df.base_house == h).values
        m = gc.make_model(params, 377, mono); m.fit(X[~te], y[~te]); pred[te] = m.predict(X[te])
    per = {h: float(np.sqrt(np.mean((pred[(df.base_house==h).values] - y[(df.base_house==h).values])**2))) for h in sorted(df.base_house.unique())}
    out[name] = {"rmse_all": float(np.sqrt(np.mean((pred-y)**2))), "per_house": per, "s": time.time()-t0}
    print(name, json.dumps(out[name]), flush=True)
# determinism: same fit twice
mono, _ = gc.monotone_vector(feats); X = df[feats].to_numpy(np.float32)
te = (df.base_house == sorted(df.base_house.unique())[0]).values
p1 = gc.make_model(params, 100, mono).fit(X[~te], y[~te]).predict(X[te])
p2 = gc.make_model(params, 100, mono).fit(X[~te], y[~te]).predict(X[te])
print("determinism: max |diff| between two identical fits =", float(np.abs(p1-p2).max()))
