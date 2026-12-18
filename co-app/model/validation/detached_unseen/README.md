# Never-seen detached house test: stopped at gate 1

**Status (2026-12-18, 10:45 UTC): stopped. No simulation, pre-registration or model prediction was made.**
This is a feasibility record, not a test result. Details and evidence: `FEASIBILITY.md`.

## What was tried
The frozen-house test (`../frozen_house/`) used the only never-seen house designs in NIST's 2024 collection, all
townhouses. This package looked on nist.gov for CONTAM files of detached houses the model never saw, to run the
same test on them (plan `F2_plan.md`, package F2-G, with two stop gates).

Two sources exist:
1. **NIST's 2006 collection** (CONTAM Case Study 11, NISTIR 7330): 83 detached-house models.
2. **NIST's net-zero test house** (CONTAM Case Study 19, 2019): one detailed model of a real detached house.

## Why it stopped
- The simulator here (ContamX 3.4) will not open either set: they are in CONTAM 2.4a and 3.2 formats. NIST's
  converters are Windows programs, which this run may not download and run. Editing the files to make them load is
  not allowed.
- The 2006 models are not drawn to scale (NIST TN 2329 says so, and the files confirm it), so the outside openings
  cannot be placed in metres. The pipeline needs that to put CO at each opening.
- One 2024 training house shares 7 of 8 room sizes with a 2006 plan, so part of the 2006 set is not truly
  never-seen.

## What this means
The frozen-house limit stands: Heme has no simulation test on a detached house it never saw. The plainer wording is
now: NIST publishes 83 older detached-house models and one test-house model, and none of them can be used with this
pipeline as published.

Possible next step (one house only, needs a Windows PC): convert the net-zero test house with NIST's CONTAM 3.4,
then run gate 2 here. See `FEASIBILITY.md`, "What could unblock it".

## Files
- `FEASIBILITY.md`: the four checks for both sources, with URLs, hashes and numbers.
- `data/`: `house_survey.csv` (every 2006 detached file and the 6 training houses), `house_survey_case19.csv`,
  `room_scale_*.json` and `room_scale_summary.json` (the scale test), `training_ancestry.json` and
  `nzertf_vs_training_volume_match.json` (the same-design test), `house_survey_summary.json`.
- `scripts/`: the read-only scripts that made `data/` (standard library, plus an unmodified copy of
  `pipeline/prj_tools.py` for `room_scale.py`; all 8 pipeline files byte-identical, `logs/pipeline_copy_cmp.txt`).
- `logs/`: ContamX's refusal for each format, the scale test's output.

Downloaded NIST files were kept outside the repo (local scratch) and only read as data.
