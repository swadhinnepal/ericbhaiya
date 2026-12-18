# Never-seen detached house: feasibility (gate 1)

Checked 2026-12-18, 10:33-10:45 UTC (worker F2-G, plan `F2_plan.md` package F2-G).
**Result: gate 1 fails. Work stopped before gate 2.** No pipeline CONTAM run, no label, no
pre-registration and no model prediction was made. The model, rule and app are untouched.

## What was looked for, and where
Public CONTAM project files of detached houses other than the 6 training plans, on nist.gov only.

| Source | What it holds | Format |
|---|---|---|
| **A.** CONTAM Case Study 11, "A Collection of Homes Representing U.S. Housing Stock" (Persily, Musser & Leber 2006, NISTIR 7330). Page https://www.nist.gov/el/beed/nist-multizone-modeling/case-studies/case-11 . "CONTAM Projects" https://www.nist.gov/document/cs11-contamprojectszip -> 302 -> https://www.nist.gov/system/files/documents/2018/03/16/cs11-contamprojects.zip (2,057,139 bytes, sha256 b1a77bbc84a59469efb5df8dd1e9327089394c0be80dc58e7a3c0fd440d5cd0e); "Floor Plans" .../cs11-floorplans.zip (1,307,133 bytes, sha256 708f8c4147a5e9df69feb287673ca3058801872da684c3cc3003631276aece52) | 209 dwellings: **83 detached (DH-1 to DH-83)**, 53 attached, 4 manufactured, 69 apartments | all 83 detached files: `ContamW 2.4a` |
| **B.** CONTAM Case Study 19, "Estimating real-time infiltration for use in residential ventilation control" (Ng et al. 2019). "Case Study Data" https://www.nist.gov/document/casestudy19data -> 302 -> https://www.nist.gov/system/files/documents/2024/06/05/casestudy19data.zip (1,523,294 bytes, sha256 3d8cec255ca7081ac319de65e81078128ca51200ebff7f565b2deb5169b22384) | detailed models of NIST's **Net-Zero Energy Residential Test Facility (NZERTF)**, a detached house with 2 storeys above a basement, and of a manufactured test house (MH-B); simplified versions of both | all 40 .prj files: `ContamW 3.2` |

Also checked, nothing usable: CONTAM case studies 1-5, 10, 15-18 (no house project files; 15 is commercial
buildings); data.nist.gov searches "CONTAM", "multizone", "dwelling", "CONTAM house", "NZERTF airflow" (the only
CONTAM house files are the ViPER set, which are single-zone models behind a registration form).

Reference documents (nvlpubs.nist.gov): NIST TN 2329 (sha256 9c0c12e1...53b5), NISTIR 7330 (b76480c9...758e),
CONTAM 3.4 user guide NIST TN 1887r1 (ccdca593...be30).

## The four checks

| Check | A: 2006 detached houses (83 files) | B: NZERTF (case 19) |
|---|---|---|
| 1. Download works; terms allow use | **Pass.** NIST "Copyright & Disclaimers" (https://www.nist.gov/copyrights-disclaimers): information on NIST sites is "public information and may be distributed or copied". | **Pass** (same page). |
| 2. `contamxpy` opens the files, or a documented converter does | **Fail.** ContamX 3.4.1.7 (contamxpy 0.0.9) stops on read: "Version string is too short: 2.4a" (`logs/contamx_open_DH-1_2.4a.xlog`). The documented converters are ContamW 3.4 (File > Open, then save) and `prjup.exe` (TN 1887r1, utility program list and "Converting Projects from Previous Versions"). Both are Windows programs that would have to be downloaded and run; this run may not execute downloaded programs and has no Windows. Changing the version line by hand would be editing a .prj to make it load, which the plan forbids. | **Fail.** Same stop: "Version string is too short: 3.2" (`logs/contamx_open_NZERTF-B1N_0_3.2.xlog`). Same converters, same reason. |
| 3. Opening positions usable the way the pipeline uses the 2024 files (sketch grid x scale) | **Fail, even after conversion.** NIST TN 2329 section 4: "the past CONTAM models are not built to scale". None of the 83 files has a sketch-scale line (`data/house_survey.csv`, `scale_m_per_cell` empty). Test (`scripts/room_scale.py`, using an unmodified copy of `pipeline/prj_tools.room_geometry`): each room's floor area from its CONTAM volume against the sketch cells it covers. The 12 NIST 2024 files (6 training + 6 frozen) give 0.300-0.305 m per cell, i.e. 1 ft, in 12 of 12. The 83 old files give 0.193-0.460 m per cell, only 7 of 83 within 5 % of 1 ft, and rooms inside one house disagree more (median max/min 1.62 against 1.35) (`data/room_scale_summary.json`). Placing openings would need our own scale guess for each house, which is drawing the house by hand. | **Likely pass after conversion.** Scale line 0.1 m per cell, geometry shown; the rooms give a median of 0.100 m per cell (`data/room_scale_cs19.json`). The MH-B model fails: its scale line says 1.0, its rooms give 0.139. |
| 4. Not the same designs as the 6 training houses | **Partly fails.** The 2024 plans were not drawn independently of this set. Training house DH-A23 (1) shares 7 of its 8 room volumes with the 2006 plan DH-B(1) (files DH-1, 13, 30, 35, 53, 64, 79, 82), 6 of them to within 0.02 % (bedroom 61.6175 vs 61.6073 m3, baths 22.2004 vs 22.1968 m3; zone volumes in `DH-1.prj` and `data/houses/DH-A_(1)_23.prj`); training house MH-A23 (1) shares 5 of 7 with plan DH-A(2) (e.g. DH-5). The other 4 training houses match 30-40 % of their rooms (`data/training_ancestry.json`); the 2006 plans reuse standard room sizes, so partial matches do not prove a shared layout. Under the plan's rule only families DH-C to DH-G could have been used. | **Pass.** A real house on the NIST campus. At most 26 % of its 19 room volumes match any training or frozen house (against 88 % for the derived pair above; `data/nzertf_vs_training_volume_match.json`). 2 storeys above a basement, no garage, 244 m2 of rooms above grade, 123 outside flow paths (`data/house_survey_case19.csv`). |

**Gate 1: fail for both sources** (check 2 for both; check 3 as well for the 2006 set). As the brief says, stop and report.

## How the candidates differ from the training houses (for the record)
- Training: 6 NIST 2024 plans, CONTAM 3.4, drawn at 1 ft per cell: 5 detached (1-3 levels, 174-313 m2 of rooms,
  all with a garage, one with a basement) and 1 manufactured house (`data/house_survey.csv`, rows "2024 training").
- 2006 set: older CONTAM 2.4a models from 1997 survey data, not to scale, 1-3 storeys, 86-362 m2 of rooms, 35 plan
  codes in 7 families (DH-A to DH-G) (`data/house_survey_summary.json`).
- NZERTF: one 2012 house, detailed model with heat-recovery ventilator and heat-pump systems, duct segments and a
  weather-file reference, modelled at 0.1 m per cell.

## What could unblock it (not done here)
- **Only source B is worth trying, and it gives one house from one design family**, short of the plan's 3 houses from
  2 families. On a Windows PC with CONTAM 3.4 installed from NIST: open
  `Simplified and detailed models NZERTF for Table 10 results/BWI/Detailed-1.prj` (sha256
  d258a47f26af36761dbbc10ea1d826697a8ecf233ca5fc209637794a2c48d9cd) in ContamW, save it as a 3.4 file, keep both
  hashes. Then run gate 2 here (100 cases, unmodified pipeline copy, 0 failed runs, finite labels) before any
  pre-registration. Gate 2 may still fail: the pipeline's run-file writer was written for the 2024 files, and this
  model has HVAC systems, ducts and a weather file.
- Source A cannot be used honestly with this pipeline: the houses have no scale.
- Ask NIST (contacts on the case-study pages) whether to-scale CONTAM 3.4 versions of the 2006 detached houses exist.
