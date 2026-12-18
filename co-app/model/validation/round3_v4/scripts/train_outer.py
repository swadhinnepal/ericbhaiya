"""Train the 6 leave-one-house-out 'outer' models on a table (same settings as calibrate.py) and save them,
so physics probes can be scored by a model that never saw the probed house."""
import sys, os, time, json
sys.path.insert(0, "/mnt/project-files/co-app/model")
import numpy as np
import genspot_common as gc
import calibrate as cal
table, out = sys.argv[1], sys.argv[2]
drop = sys.argv[3].split(",") if len(sys.argv) > 3 and sys.argv[3] else []
os.makedirs(out, exist_ok=True)
df, feats = gc.load_table(table)
feats = [f for f in feats if f not in drop]
X = df[feats].to_numpy(np.float32); y = gc.to_log(df["y_peak_ppm"].to_numpy())
mono, _ = gc.monotone_vector(feats)
hl = df["base_house"].to_numpy()
t0 = time.time()
for h in sorted(set(hl)):
    m = gc.make_model(cal.FIXED_PARAMS, cal.N_TREES, mono)
    m.fit(X[hl != h], y[hl != h])
    m.save_model(os.path.join(out, "outer_wo_%s.json" % h.replace(".prj", "")))
    print(h, round(time.time() - t0), flush=True)
json.dump({"features": feats}, open(os.path.join(out, "features.json"), "w"))
