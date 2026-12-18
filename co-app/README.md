# Heme: where to put a portable generator so less carbon monoxide gets into your house

Heme is an iPhone app (in the code and model files it still has its old name, GenSpot). A family scans its home
with the iPhone's LiDAR (Apple RoomPlan), drops the generator on the plan or in the yard (AR), and Heme estimates
the carbon monoxide (CO) each room would get, using tonight's National Weather Service wind forecast and a small AI
model (XGBoost, run on the phone through Core ML) trained on NIST CONTAM airflow simulations.

**Every test result in this repo is a computer simulation, not a measurement.** No CO was measured in a real
house and no generator was run. No user-test results are claimed. Heme is not a CO alarm: working CO alarms are
always needed.

## The three answers

| Answer | When |
|---|---|
| **High risk** (red) | the worst room's estimate reaches 3 ppm, or the generator is closer than 3 ft to the house |
| **Warning** (yellow) | everything else. It never means "okay": CO could still reach dangerous levels |
| **Lower risk** (green) | only at 20 ft or more, with a wide tested margin, a live forecast, a real scan and every extra check passed |

The app never uses the word "safe". The full rule: `docs/HOW_IT_WORKS.md`, section 7.

## Map of the repo

| Folder | What is there |
|---|---|
| `ios/GenSpot/` | The SwiftUI app (`App/`, `Model/`, `Services/`, `Views/`). The rule is in `Services/CoreMLPredictor.swift` and `Services/GreenGates.swift`; every number on the "How Heme's AI works" page is in `Services/HemeFacts.swift` with its source file |
| `ios/GenSpotTests/` | XCTest unit tests (run in Xcode, or on Linux with `ios/linux_check/run.sh`) |
| `pipeline/` | The physics: plume formula, CONTAM runs, the 50,000-case sweep, the 30 per-room features |
| `model/` | Training (`ship.py`), testing (`calibrate.py`, `r3_*.py`), Core ML export (`export_coreml.py`), the model files, `RESULTS.md`, `FEATURE_SPEC.md` |
| `model/validation/` | Every test, one folder each. Its `README.md` says which folder is which |
| `docs/` | `HOW_IT_WORKS.md` (start here), `JUDGE_QA.md` (hard questions, honest answers), `TRAINING_WALKTHROUGH.md`, `AI_TOOLS_LOG.md` (every AI tool used and what checked it) |

## The evidence, in reading order

1. `model/validation/round3_v4/three_level_rule.md`: the shipping rule on the 6 development houses
   (nested leave-one-house-out). A development score, not a final exam.
2. `model/validation/round3_v4/baseline_compare/README.md`: Heme against the 20 ft rule and tuned distance rules.
3. `model/validation/round3_v4/ai_vs_plume/results.md`: does the AI beat the physics formula? Yes for room numbers,
   ranking and High risk; **no** for Lower risk, where a formula with the same margin does as well.
4. `model/validation/frozen_house/RESULTS.md`: the pre-registered frozen test on 6 NIST townhouse plans never used
   before (`PREREGISTRATION.md` was written first). `RESULTS_rates.md` re-scores it at the app's real rates (post-hoc).
5. `model/validation/red_sooner/k_table.md`: why red starts at 3 ppm.
6. `model/validation/wind_shadow/RESULTS.md`: the check added for the known Lower-risk misses (post-hoc,
   pre-registered before its townhouse run).
7. `model/validation/paired_spots/RESULTS.md`: two spots at the same distance, different answers, checked against
   the simulator.
   - `model/validation/wind_shadow_paired/RESULTS.md` (post-hoc): the downwind check catches the one paired-spot miss it never saw; what each answer meant.
8. Failed and not shipped, kept on purpose: `model/validation/round4/RESULTS.md`, `model/validation/round5/RESULTS.md`
   and `model/validation/round6/RESULTS.md`.
9. `model/validation/app_claims/CLAIMS.md`: every number the app shows, checked by script against these files.

## How to reproduce

* Physics and training data: `pipeline/README.md`, section "How to run" (commands, seeds, run times).
* Model: `model/ship.py` (final model), `model/calibrate.py` and `model/r3_*.py` (held-out tests),
  `model/export_coreml.py` (Core ML copy), `model/coreml_parity_check.py` (parity on a Mac).
* Each validation folder keeps its own scripts (for example `model/validation/round3_v4/scripts/three_level_eval.py`,
  `model/validation/frozen_house/scripts/`, `model/validation/wind_shadow/eval_wind_shadow.py`).
* App logic without Xcode: `bash ios/linux_check/run.sh` compiles the non-UI Swift files on Linux and runs the unit
  tests against the real model trees. The SwiftUI screens need Xcode: `ios/XCODE_SETUP.md`.
* Shown numbers: `/home/user/pv/bin/python -I model/validation/app_claims/check_claims.py` (any Python 3 works; it
  uses the standard library only).

## Limits, plainly

* Simulation only: NIST CONTAM plus the team's plume formula, fitted to two NIST simulation studies. Not checked
  against real CO.
* Few houses: 6 development plans (about 4 designs) and 6 never-seen townhouse plans (3 designs); NIST's 2024 release
  has no never-seen detached house.
* No never-seen detached house was tested: NIST's 83 older detached-house models (2006) and its net-zero test-house
  model (2019) could not be used (old CONTAM formats; the 2006 models are not drawn to scale). See
  `model/validation/detached_unseen/README.md`.
* The estimate can be several times off, so Heme is cautious: Lower risk is rare (70 of 22,455 never-seen spots at 20 ft or more at the default size), and most answers are High risk or Warning.
* No user testing is reported in this repo.
* More: `docs/HOW_IT_WORKS.md`, "Honest limitations", and "What simulation testing can and cannot show".
