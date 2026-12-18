"""Feature ranges in float64 (as 3.0 did) from all round-4 training rows (overwrites /tmp/r4/final/feature_ranges.json)."""
import json, sys, numpy as np, pandas as pd; sys.path.insert(0, '/tmp/r4/src')
from common import DATA, FEATS, HELD_OUT_FAMILY
df = pd.read_parquet(DATA, columns=FEATS + ['family']); assert not (df.family == HELD_OUT_FAMILY).any()
fr = {f: {'min': float(df[f].min()), 'p01': float(df[f].quantile(0.01)), 'p99': float(df[f].quantile(0.99)), 'max': float(df[f].max())} for f in FEATS}
json.dump(fr, open('/tmp/r4/final/feature_ranges.json', 'w'), indent=1); print({k: (round(v['min'], 4), round(v['max'], 4)) for k, v in fr.items()})
