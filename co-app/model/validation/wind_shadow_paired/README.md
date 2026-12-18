# wind_shadow_paired (F2-C)

Two pieces of evidence, simulation only. Nothing ships from this folder.

1. The downwind check (`../wind_shadow/`, "the check") against the one Lower-risk miss in the paired-spot runs
   (`../paired_spots/`), which was not used to design the check.
2. A by-answer table on the 60,000 never-seen spots of `../frozen_house/`: when Heme said High risk, Warning or
   Lower risk, what the simulation said.

## Honesty note (written first, before `eval.py` was run)

**This is not pre-registered.** The F2 judge looked first, read-only (`/home/user/f2_scratch/miss2.py`, `open.py`),
and saw the result for the rooms as CONTAM has them (merge 0) before this folder existed. This folder reproduces
those numbers, then extends them (every merged room list, the wind band, the house gates, a by-answer table).
All of it is post-hoc.

What makes it worth reporting anyway: the timing of the two earlier packages, from the file times.
- The check was fixed in words in the F1 plan (`/home/user/audit/F1_plan.md`, section F1-D, file time
  08:51:46 UTC on 2026-12-18) and in `../wind_shadow/PREREGISTRATION.md` (file time 09:22:09 UTC).
- The paired-spot test was pre-registered later (`../paired_spots/PREREGISTRATION.md`, stamp 09:25:22 UTC). Its
  6,000 CONTAM runs ran 09:25:26 to 09:26:51 UTC and its scores (`results.json`) were written 09:27:05 UTC
  (local work folder `/home/user/f1g_work/`; the copies in `../paired_spots/` are dated 09:27 to 09:29 UTC).
- So the paired-spot runs did not exist when the check was fixed, and they were never used to design it.
- The check is applied here exactly as pre-registered: wind >= 0.5 m/s, the largest `f_gen_downwind_room`
  over the rooms <= 0, and `f_house_n_open_win` >= 1. No threshold was changed. No other check was tried.

## Files
- `eval.py` - the whole analysis. It stops at the first failed assertion. Run:
  `/home/user/pv/bin/python -I eval.py <work_dir> <out_dir>` (work_dir: scratch folder for a pipeline copy).
  Order: (1) the judge's paired-spot numbers are asserted; (2) the frozen-house code copied from
  `../wind_shadow/eval_wind_shadow.py` must reproduce `../frozen_house/rates_results.json` (84 tables) and
  `../wind_shadow/results.json` (72 tables) exactly; (3) paired spots: every merged room list, wind band,
  house gates; (4) the by-answer table.
- `results.json` - every number. `RESULTS.md` - tables and plain sentences; every number in it is in `results.json`.
- `eval.log` - the run's printout.

Inputs are read only; nothing in `pipeline/`, `../paired_spots/`, `../wind_shadow/` or `../frozen_house/` is edited.
