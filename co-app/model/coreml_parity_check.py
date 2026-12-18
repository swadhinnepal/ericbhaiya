"""
coreml_parity_check.py  -  run on a Mac to prove the real Core ML engine gives the same answers as XGBoost.

We built GenSpotCO.mlmodel on Linux, where Core ML cannot run. export_coreml.py already checked it with a
Python copy of the Core ML tree rules. This script checks it with Apple's actual Core ML, using the rows and
expected answers that export_coreml.py saved in parity_rows.csv.

On the Mac (Terminal), from the co-app/model folder:
    python3 -m venv ~/genspot-venv
    ~/genspot-venv/bin/pip install coremltools numpy
    ~/genspot-venv/bin/python coreml_parity_check.py
        (or: ... coreml_parity_check.py --model GenSpotCO.mlmodel --rows parity_rows.csv)

PASS means every row matches within 1e-4 (in log units, i.e. about 0.01 % in ppm). XGBoost adds its trees in
32-bit floats, so differences around 1e-5 are normal rounding, not a bug.
"""
import argparse
import csv
import json
import math
import os
import sys
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default=os.path.join(HERE, "GenSpotCO.mlmodel"))
    ap.add_argument("--rows", default=os.path.join(HERE, "parity_rows.csv"))
    ap.add_argument("--tol", type=float, default=1e-4)
    args = ap.parse_args()

    if sys.platform != "darwin":
        sys.exit("This script needs macOS: Core ML predictions only run on Apple platforms.")
    import coremltools as ct

    model = ct.models.MLModel(args.model, compute_units=ct.ComputeUnit.CPU_ONLY)
    spec = model.get_spec()
    names = json.loads(spec.description.metadata.userDefined["feature_order"])
    out_name = spec.description.output[0].name
    print(f"model: {args.model}  version {spec.description.metadata.versionString}, "
          f"{len(names)} inputs, output '{out_name}'")

    with open(args.rows) as f:
        reader = csv.DictReader(f)
        rows = list(reader)
    expected_col = "expected_" + out_name

    errs, kinds, nan_rows = [], [], []
    t0 = time.perf_counter()
    for r in rows:
        # The Swift app rounds every input to Float before predicting; the CSV values already are Float values.
        feats = {n: float(np.float32(float(r[n]))) for n in names}
        got = model.predict(feats)[out_name]
        want = float(r[expected_col])
        errs.append(abs(got - want))
        kinds.append(r.get("row_kind", "?"))
        nan_rows.append(any(math.isnan(v) for v in feats.values()))
    dt = time.perf_counter() - t0

    errs = np.array(errs)
    kinds = np.array(kinds)
    nan_rows = np.array(nan_rows)
    print(f"{len(rows)} rows, {dt / len(rows) * 1e3:.3f} ms per single prediction (Mac CPU, incl. Python overhead)")
    print(f"max abs error: {errs.max():.3e}   mean: {errs.mean():.3e}")
    for k in sorted(set(kinds)):
        m = kinds == k
        print(f"   {k:9s} n={m.sum():5d}  max abs err {errs[m].max():.3e}")
    if nan_rows.any():
        print(f"   rows containing NaN: n={nan_rows.sum()}  max abs err {errs[nan_rows].max():.3e}")
        print(f"   rows without NaN   : n={(~nan_rows).sum()}  max abs err {errs[~nan_rows].max():.3e}")

    ok_no_nan = (~nan_rows).sum() == 0 or errs[~nan_rows].max() < args.tol
    ok_all = errs.max() < args.tol
    if ok_all:
        print("PASS: Core ML matches XGBoost on every row.")
        return 0
    if ok_no_nan:
        print("PARTIAL: rows without missing values match, rows with NaN do not. The app never sends NaN "
              "(FeatureBuilder fills every value), so this is OK for the app, but tell the model thread.")
        return 2
    print("FAIL: Core ML disagrees with XGBoost. Send this output to the model thread.")
    return 1


if __name__ == "__main__":
    sys.exit(main())
