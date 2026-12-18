"""feature_ranges in float64 from the training table (as round 4's ranges_f64.py); overwrites /tmp/r5/final/feature_ranges.json."""
import json, pandas as pd, numpy as np
d = json.load(open('/tmp/r5/final/decision_values.json')); feats = d['info']['features']
df = pd.read_parquet('/tmp/r5/data/rooms_r5_train.parquet', columns=feats)
fr = {f: {'min': float(df[f].min()), 'p01': float(df[f].quantile(0.01)), 'p99': float(df[f].quantile(0.99)), 'max': float(df[f].max())} for f in feats}
json.dump(fr, open('/tmp/r5/final/feature_ranges.json', 'w'), indent=1); print(fr['f_house_ext_wall_len_m'], fr['f_house_shared_wall_len_m'])
