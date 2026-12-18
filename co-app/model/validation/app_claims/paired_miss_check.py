#!/usr/bin/env python3
"""Recompute, from the paired-spot test's own data, whether the app's checks stop its one Lower-risk miss.

Run (needs pandas + pyarrow; read-only on every input):
    /home/user/pv/bin/python -I co-app/model/validation/app_claims/paired_miss_check.py

Inputs (never edited):
- model/validation/paired_spots/posthoc_green_misses.json   the miss: pair 1329, slot 1, 1 kg/h
- model/validation/paired_spots/data/spot_scores_merge0.parquet   its case_id
- model/validation/paired_spots/data/rooms_f1g_main_c*.parquet    its feature rows (one per room)
- model/validation/wind_shadow/PREREGISTRATION.md, paired_spots/PREREGISTRATION.md   the times

The wind-shadow check exactly as Services/WindShadowGate.swift (and wind_shadow/PREREGISTRATION.md):
wind >= 0.5 m/s AND the largest f_gen_downwind_room over the rooms <= 0 AND f_house_n_open_win >= 1.
The basement rule as GreenGates.blocksForUntestedHouse: any room floor below -0.5 m (basementFloorZ).

Writes paired_miss_check.json next to this file (read by check_claims.py, which stays standard-library
only). Simulation only; post-hoc (the miss was seen before this script was written).
"""
from __future__ import annotations

import glob
import json
import re
from pathlib import Path

import pandas as pd

HERE = Path(__file__).resolve().parent
VAL = HERE.parent
PAIRS = VAL / "paired_spots"

MIN_WIND_MS = 0.5          # WindShadowGate.minWindMS
BASEMENT_FLOOR_Z = -0.5    # GreenGates.basementFloorZ


def main() -> int:
    misses = json.loads((PAIRS / "posthoc_green_misses.json").read_text())
    out = {"note": "Recomputed by paired_miss_check.py from paired_spots data. Simulation only, post-hoc.",
           "misses": []}
    scores = pd.read_parquet(PAIRS / "data" / "spot_scores_merge0.parquet")
    rooms = pd.concat([pd.read_parquet(f) for f in sorted(glob.glob(str(PAIRS / "data" / "rooms_f1g_main_c*.parquet")))])
    for q, lst in misses.items():
        for m in lst:
            row = scores[(scores.pair_id == m["pair_id"]) & (scores.slot == m["slot"])]
            assert len(row) == 1, (q, m)
            cid = int(row.case_id.iloc[0])
            r = rooms[(rooms.case_id == cid) & (rooms.merge_id == 0)]
            assert len(r) > 0, cid
            wind = float(r.f_wind_speed_ms.max())
            down = float(r.f_gen_downwind_room.max())
            n_open = float(r.f_house_n_open_win.max())
            floor = float(r.f_room_floor_z_m.min())
            out["misses"].append({
                "q": q, "pair_id": m["pair_id"], "slot": m["slot"], "case_id": cid,
                "house": m["house"], "distance_m": m["distance_m"], "simulated_worst_ppm": m["simulated_worst_ppm"],
                "n_rooms": int(len(r)),
                "wind_ms": round(wind, 3), "max_gen_downwind_room": round(down, 3), "n_open": n_open,
                "lowest_floor_z_m": round(floor, 3),
                "wind_shadow_blocks": bool(wind >= MIN_WIND_MS and down <= 0 and n_open >= 1),
                "basement_blocks": bool(floor < BASEMENT_FLOOR_Z),
            })
    ws_pre = (VAL / "wind_shadow" / "PREREGISTRATION.md").read_text()
    pr_pre = (PAIRS / "PREREGISTRATION.md").read_text()
    a = re.search(r"Written \*\*(\d{4}-\d\d-\d\d \d\d:\d\d) UTC\*\*", ws_pre)
    b = re.search(r"Pre-registration written: \w+ (\w+) (\d+) (\d\d:\d\d):\d\d UTC (\d{4})", pr_pre)
    out["check_prereg_utc"] = a.group(1) if a else None
    out["paired_prereg_utc"] = f"{b.group(4)}-12-{int(b.group(2)):02d} {b.group(3)}" if b and b.group(1) == "Dec" else None
    out["check_fixed_before_paired_test"] = bool(a and b and out["paired_prereg_utc"] and a.group(1) < out["paired_prereg_utc"])
    (HERE / "paired_miss_check.json").write_text(json.dumps(out, indent=1) + "\n")
    print(json.dumps(out, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
