# model/validation: which folder is which

Everything here is a **simulation** test (NIST CONTAM plus the team's plume formula). Nothing was measured in a
real house. Folders marked **not shipped** are kept on purpose: they are the honest record of what did not work.
The shipped model is still model 3.0.

## Start here (the evidence in reading order)

* `round3_v4/` - **current** (round 3, `rooms_v4`, model 3.0): the development test (nested leave-one-house-out on
  the 6 training houses). Start with `three_level_rule.md` (the shipping High risk / Warning / Lower risk rule),
  then `baseline_compare/README.md` (Heme vs the 20 ft rule and tuned distance rules), `ai_vs_plume/results.md`
  (does the AI beat the physics formula? yes for room numbers, ranking and red; no for green),
  `size_rates.md` (every generator size), `family_out.md` (sibling houses held out together) and
  `revalidation_dec17/README.md` (leakage audit and blind rebuild). Other contents:
  * `round3_tables.md` (all tables, including splits by rooms visible, house size, wind and merge kind)
  * `range_policy.json` and `range_probes.md` (which side of each feature blocks Lower, and why)
  * the `f_house_n_rooms` ablation, the hyperparameter check and the demo-house check
  * `APP_DECISION_RULE_swift.md`
  * `predictions/`

  See its README.md.
* `frozen_house/` - the pre-registered **frozen test**: the shipped model and rule, unchanged, on NIST's 6 attached
  houses (townhouses) never used for anything before, 60,000 simulated spots (`PREREGISTRATION.md`, `RESULTS.md`).
  `RESULTS_rates.md` (post-hoc) re-scores the same spots at the app's real generator rates with the app's extra
  green checks.
* `red_sooner/` - why red starts at 3 ppm (k = 3): red line against missed dangerous spots and extra red, on the
  hidden-house test and the never-seen townhouses (`k_table.md`).
* `wind_shadow/` - the wind-shadow (downwind-with-an-opening) check, package F1-D. Designed after the known
  Lower-risk misses (post-hoc), pre-registered before it was run on the townhouses; it passed all three
  pre-registered criteria and ships as `Services/WindShadowGate.swift`. It removes the known misses and makes Lower
  risk rarer (`PREREGISTRATION.md`, `RESULTS.md`, `results.json`).
* `paired_spots/` - same distance, different answer (F1-G): same-distance front/back pairs on the never-seen
  townhouses; is the simulator higher where Heme says High risk? Evidence only, nothing ships (`README.md`,
  `RESULTS.md`).
* `wind_shadow_paired/` - post-hoc (F2-C): the downwind check catches the one paired-spot Lower-risk miss it was never built on, and what High risk, Warning and Lower risk meant on the never-seen townhouses (`README.md`, `RESULTS.md`).
* `detached_unseen/` - stopped at its first gate (F2-G), no test run: NIST's 83 older detached-house models (2006) and
  the net-zero test-house model (2019) could not be used (old CONTAM formats; the 2006 models are not drawn to
  scale), so no never-seen detached house was tested (`README.md`, `FEASIBILITY.md`).
* `app_claims/` - `check_claims.py` reads the app's shown text and checks every number against the files in this
  folder; the result is `CLAIMS.md` (PASS / FAIL per claim).

## Tried and not shipped (kept as the record)

* `round4/` - **not shipped.** Model 4.0 candidate, trained with more NIST house designs (the townhouses). It kept
  0 dangerous spots green but predicted lower CO, so more truly dangerous spots got Warning instead of High risk
  (`RESULTS.md`, "Verdict").
* `round5/` - **not shipped.** Candidate 5.0, a shared-wall-aware model; it failed the rule written down before
  training (`RESULTS.md`).
* `round6/` - **not shipped.** Candidate 5.1, stratified margin sizing, the one allowed retry; it also failed, and
  no further design was tried (`RESULTS.md`).

## Older rounds

* `round2_v3/` - round 2 (`rooms_v3`), kept. Contents:
  * `round2_tables.md`, `round2_results.json` and `round2_tradeoff.json` (includes the AI vs plume-line
    baselines)
  * charts and `extra_tables_v3.md`
  * the round-2 Swift rule
  * `predictions/`
  * `shipped_v3/` (the round-2 model, `feature_order.json`, RESULTS, MANIFEST and scripts, as shipped)
* `round2_v2/` - the round-2 test run on the round-1 table `rooms_v2` (for the v2 -> v3 comparison).
* `round1/` - everything from round 1 (RESULTS, model, margins, LOHO predictions).
* The loose files in this folder (`loho_folds.json`, `margin_tradeoff.csv`, `validation_by_house.csv`,
  `validation_summary.json`, `validation_tables.md`) and `draft/`, `mean/` are ROUND 1 (copies are in `round1/`).
