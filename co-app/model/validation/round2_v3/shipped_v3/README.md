# Round 2 shipped model (v3 table), archived 15 Dec 2026 16:08 UTC before round 3 overwrote model/

Copies of what `model/` held at the end of round 2: `GenSpotCO.mlmodel` (v2.0, sha256 89e89f5af7e707d2...),
`genspot_xgb.json`, `feature_order.json` (decision block: m70 x102.6 / x46.9, m9 x113.7 / x27.8),
`RESULTS.md`, `parity_rows.csv`, `MANIFEST.json`, and the round-2 versions of `calibrate.py`, `ship.py`,
`export_coreml.py`. The round-2 tables, charts and leave-one-house-out predictions are one folder up
(`validation/round2_v3/`). `parity_cases.json` is not here: the data agent regenerated it for v4 at 16:05
before this archive was made (the v3 test cases had 48 house cases; the app copy is still in
`ios/GenSpotTests/parity_cases.json`, round 1 format).
