# >>> ROUND 6 (shared-wall model 5.1): DONE 2026-12-18 04:31 UTC - 5.1 NOT SHIPPED, app keeps model 3.0 <<<
- Pre-registered retry of round 5 D1 with stratified m9 (max of detached-only and townhouse-only sizing). Passed (a) 0 green >=70 ppm, (b) yellow-dangerous, AH-B record; FAILED (c) at 1 kg/h: 5 green on 9-70 ppm spots vs 3.0's 2 (limit 4).
- Cause: AH-C_(2) wind-shadow spots (11-23 ppm, 6.8-9.1 m) unlike every family m9 can be sized on. Per pre-registration, no further designs.
- App: 3.0 was trained with shared walls counted as outside walls, so any 'shared wall' switch must NOT change 3.0's feature inputs (placement blocking only).
- Files: model/validation/round6/ (RESULTS.md, TABLES_*), round5/.

# >>> ROUND 5 (shared-wall-aware candidate 5.0): DONE 2026-12-18 04:25 UTC - 5.0 NOT SHIPPED, app keeps model 3.0 <<<
* Output: model/validation/round5/ (RESULTS.md = verdict + tables + student sentences; PREREGISTRATION.md 03:44:59 UTC;
  DEV.md (4 designs, written before AH-B); STATUS.md; candidate_5.0_NOT_SHIPPED/; data/ (sweep_ah_v5 + spot predictions);
  scripts/ (paths point to /tmp/r5); backup_pre_v5/ (pipeline, twin, FEATURE_SPEC before edits)).
* Party walls: NIST TN 2329 says AH-* are interior townhouse units, no leakage in side walls. features.party_sides finds
  them from CONTAM (no envelope path on that outline side): AH-A/B/C_(1), AH-A/B_(2) E+W; AH-C_(2) N+S. No end units.
* Features v5 (pipeline/features.py, opt-in shared_walls=True / --v5): walls flagged shared (HouseModel isShared) are
  not outside walls (no wall piece / length / faces / wind-into / plume sample); outline unchanged; optional
  f_house_shared_wall_len_m. Detached: v5 == v4 exactly on all 1,152,807 rows. FEATURE_SPEC "Changes in v5" (marked
  NOT SHIPPED). App twin ios/parity/make_parity_cases.py honours isShared (default unchanged).
* Sweep: sweep.py --v4 --open-sides-only --n 60000 --seed 2329 (generator only front/back of AH units). 0 failed.
* Result: all 4 pre-registered designs (D1 30 feat, D2 +shared length, D1w/D2w townhouse weight 0.25) FAIL dev
  criterion (c) at 1 kg/h: 5-6 green spots at 9-70 ppm vs 3.0's 2 (allowed 4; all 11-23 ppm wind-shadow, 6.7-9.1 m).
  (a) 0 green >= 70 everywhere; round-4 regression fixed (detached >= 70 red, old k=1: 96.7 -> 90.1 (r4) -> 96.3 % (r5)).
  AH-B scored once for the record with D2: passes everything (>= 70 yellow 0.07 % vs 3.0 0.24 %, 0 green >= 9).
* App note: do NOT let a shared-wall switch change 3.0's inputs (3.0 was trained with shared walls as outside walls).
* Open: (c) failure is m9 sizing on a pool incl. townhouse families (lower fold m9); stair-window height gap in AH
  phantom stair zones (15 % of AH open windows; documented); plume ignores neighbouring buildings.

# >>> ROUND 4 (model 4.0): DONE 2026-12-17 23:15 UTC - 4.0 NOT SHIPPED, app keeps model 3.0 <<<
* Output: model/validation/round4/ (RESULTS.md = verdict + tables + app-note text; PREREGISTRATION.md 22:47 UTC +
  Amendment 1 23:02 UTC; DEV_LOFO.md; HELDOUT_AHB.md; diag_weight.csv; candidate_4.0/; scripts/; STATUS.md).
* Training tried: rooms_v4 (6 houses) + AH-A_(1), AH-A_(2), AH-C_(1), AH-C_(2); held-out family AH-B (scored once).
* Result: GREEN safe everywhere (0 >= 70 ppm green; AH-B 0 >= 9 green) but RED catch of >= 70 ppm spots drops
  (detached dev 96.7 -> 90.1 %; AH-B 98.0 % (3.0) -> 93.7 % (4.0)): townhouse party walls are airtight in CONTAM but
  counted as outside walls by the features/app, so the model learns lower CO. Fix needs a new input (attached yes/no).
* model/ is unchanged (3.0; sha256 checked). Copy of 3.0 in model/validation/round3_v4/shipped_3.0/. model/RESULTS.md
  gained a round-4 section at the top. Candidate 4.0 (m9 60.676 / 170.37, Core ML parity 0 mismatches) in
  round4/candidate_4.0/ if the decision is revisited (Swift tests hard-code 3.0's m9).
* Scratch: /tmp/r4 (lost on restart; everything needed is in round4/).

# >>> v4 TRAINING DATA: DONE 2026-12-15 16:10 UTC (thread "v4 training data") <<<
Goal: fix the app's out-of-range blocker in the DATA. Plume constants / label physics unchanged.
* Data: data/sweep/sweep_v4.parquet (+manifest; 50,000 runs, 0 failed, 603 s, seed 4, code sha1 1c17e07fd7ec,
  sha256 2ec92c2c...), data/features/rooms_v4.parquet (1,152,807 rows, sha256 edfe8f27...) + rooms_v4.json
  (feature_ranges + design_ranges + merge stats) + rooms_v4.READY (16:02 UTC).
* What v4 is: stretch 0.55-1.25 (+ attic/crawl/garage leaks and storey heights scaled: make_variant keys
  scale_buffers / scale_heights), calm 0-0.5 m/s with 1,500 cases at exactly 0, 0-6 open windows/doors, every
  room's walls found with the APP's rule (features.app_ext_walls == RoomFeatures.extWallPieces), and the room-merge
  augmentation (merge_id 0-3; peak = max of members, mean = volume-weighted). No Swift change needed.
* Checks (pipeline/review/v4/): sweep + rooms checks pass; merged worst room == unmerged worst room in all 190,204
  room lists (central, cautious, upper); mass balance 9.7e-6 (same without the v4 scaling); distance probe 7.2 %
  rising curves (v3 5.1 %, mostly 1.0 -> 1.5 m); v3 vs v4 labels agree on shared conditions (compare_v3_v4.txt).
  Coverage (check_sweep.py --coverage): demo house 0 % out of range (96,000 room situations), v4 parity 0/565.
* Docs: model/FEATURE_SPEC.md "Changes in v4", pipeline/README.md, model/parity_cases.json v4 (64 cases incl. 16
  merged, modelOutputs empty; v3 file kept as model/parity_cases_v3.json).
* Code edits AFTER the sweep (output verified identical): features.room_versions refactor, DESIGN_RANGES_V4,
  docstrings; check_sweep.py (--coverage, merge checks, --v4 for probe/massbalance); make_parity_cases.py v4.
* Open (data side): floor-blind wall rule (app + training; needs a floor per HouseModel.Wall), ScanConverter drops
  closets < 2.5 m2 (training never drops a room), basement windows sit below ground (v2-v4 behaviour), density
  is thin at the small end (983 room lists < 100 m3), garage features (open item 2 below) not done.
* Re-run: see pipeline/README.md "round-3 (v4)" commands; /tmp/v4_backup/ holds pre-v4 copies of the scripts.

# GenSpot model pipeline: where things stand (updated 2026-12-15 12:20 UTC / 6:20 AM CT)

Owner: thread "Train GenSpot CO prediction model". Usage limit hit at 10:45 UTC; all agents stopped mid-round-2.

## Done
- Round 1 (rooms_v2, 50k cases, 533k rooms): XGBoost LOHO median error 1.66x, Spearman 0.87; spot margin x18.4 -> 6 misses / 8,108 dangerous spots vs 400 for the 20 ft rule. model/RESULTS.md, model/validation/.
- Core ML export (custom builder, parity 4e-6): model/GenSpotCO.mlmodel (v2), model/export_coreml.py, ios/.../CoreMLPredictor.swift.
- Physics red-team: pipeline/review/PHYSICS_REVIEW.md.
- Senior review of round 1: review/SENIOR_REVIEW.md (grade C; blockers B1 app doesn't run model, B2 plan not tied to north, B3 shipped rule != validated rule; plume-only line nearly matches XGBoost on the spot rule).
- Round 2 partial (by physics agent, before cut-off): plume.py fixes A+B promoted, indoor temp + DH-B_(1) leakage fix in prj_tools.py/run_contam.py, re-tune -> validation/tn1637_fit_v3.json (TN 1637 rms 0.19), plume_params_central.json, plume_params_cautious.json, plume_v3_vs_nist.csv/png; sweep.py/features.py/make_parity_cases.py edited (not yet run at scale).
- Round 2 physics/data DONE (12:03-12:20 UTC, second agent): partial edits verified (fixes A/B match the review patch, mass balance 2e-8, DH-B_(1) ACH50 now in range, NIST scores reproduce); indoor-temp rule corrected to the owner's rule (outdoor>20: +U(0,4); else U(max(T+3,10),22)) BEFORE the run. Sweep v3: 50,000 cases, 0 failed, 348 s -> data/sweep/sweep_v3.parquet (+manifest, sha1 ba67eecef3cf); data/features/rooms_v3.parquet (533,329 rows, 0 NaN; labels central, cautious, upper=max) + rooms_v3.json (feature ranges, sha256) + **rooms_v3.READY (12:13 UTC)**. All checks pass (indoor<=outdoor 0 violations, distance/wind trends). Finding: cautious labels are NOT an upper bound (20 % of rooms < half central) -> use y_*_upper. model/FEATURE_SPEC.md "Changes in v3", pipeline/README.md, model/parity_cases.json (48 cases, 512 rooms), pipeline/review/ROUND2_CHANGES.md, pipeline/review/round2/compare_v2_v3.py/.json.

## Next
1. (done, see above) Round-2 physics + v3 data. Stopped there: nothing half-finished in pipeline/. Open physics items are listed in pipeline/review/ROUND2_CHANGES.md section 7 (absolute ACH50 vs relative leak factor, AH-* test houses, central plume ignores exhaust direction, app-vs-training feature gap in ~2 % of rooms measured in parity_cases.json).
2. Model v3: DONE 12:40 UTC (round-2 model agent). model/RESULTS.md rewritten; shipped model/GenSpotCO.mlmodel v2.0 (central XGBoost on rooms_v3, Python-walk parity 0 leaf mismatches / 4.7e-6 log10) + feature_order.json 'decision' block; parity_cases.json modelOutputs filled; round 1 in model/validation/round1/. Open items listed under 'Round 2 model' below.
3. App-side blockers (B1-B3) handed to the app thread. Also for the app: port FEATURE_SPEC "Changes in v3" (indoor temp input, f_temp_diff_c = indoor - outdoor, plume fixes A/B + jet limit + new constants in PlumeModel.swift), test against model/parity_cases.json (ios/GenSpotTests/parity_cases.json is still round 1).
4. Docs: docs/HOW_IT_WORKS.md teaching walkthrough + AI_TOOLS_LOG.md; cite 2026 XGBoost-on-CONTAM paper for novelty framing.

## Round 2 model (model agent, 12:03-13:15 UTC) - resume here
* Scripts (all in model/): calibrate.py (the ONE app rule app_decision(); nested leave-one-house-out with 15 pair models + 6 outer
  models; margin methods + baselines, same procedure), report.py (tables + 2 charts), ship.py (final model + feature_order.json
  decision block), export_coreml.py (now also writes decision_json, feature_ranges_json, training_table_sha256 into the .mlmodel),
  extras.py (error by CO level, spot reliability), fill_parity.py (modelOutputs in parity_cases.json).
* Shipped rule (v3): central model; HIGHER if worst room x m70 >= 70; LOWER if >= 6.1 m from outline and worst x m9 < 9; else CAN'T TELL.
  m70 x102.6 / x46.9, m9 x113.7 / x27.8 (1 / 0.15 kg/h), sized vs y_peak_ppm_upper, alpha 0.001 (zero-miss is x300-x2800 on v3: unusable).
* Results: model/validation/round2_v3/ (tables, json, charts, LOHO predictions), round 1 archived in model/validation/round1/.
* Re-run everything: cd model; python calibrate.py --table ../data/features/rooms_v3.parquet --out validation/round2_v3 --tag v3
  --targets y_peak_ppm,y_peak_ppm_upper --quantile-target y_peak_ppm_upper --decision-model xgb --decision-truth y_peak_ppm_upper
  --alpha70 0.001 --alpha9 0.001 (about 15 min, 4 cores); python report.py --res validation/round2_v3; python ship.py --table
  ../data/features/rooms_v3.parquet --out . --decision-model xgb --decision-truth y_peak_ppm_upper --alpha70 0.001 --alpha9 0.001;
  python export_coreml.py --version 2.0; python fill_parity.py --cases parity_cases.json --model-dir . --out parity_cases.json
* DONE (12:40 UTC): v3 nested test, v2 comparison (validation/round2_v2/), shipped model + Core ML export + parity, RESULTS.md,
  MANIFEST.json (hashes, pip freeze, commands), validation/README.md. Determinism: two identical fits -> identical predictions.
* OPEN (in priority order):
  1. App thread: implement validation/round2_v3/APP_DECISION_RULE_swift.md (spot rule, m70/m9 from decision_json, distance to
     OUTLINE incl. garage, no room multiplier, out-of-range -> Can't tell); run coreml_parity_check.py + FeatureParityTests on a Mac.
  2. Data/features: garage blind spot. All worst misses are generators < 3.5 m from DH-B houses next to the attached garage;
     no feature sees the garage's outdoor CO. Add f_plume_garage_max_ppm, f_gen_dist_garage_m in pipeline/features.py (v4).
  3. Frozen never-seen-house test on NIST AH-* houses (senior review M6). alpha 0.001 and model choice were picked on LOHO.
  4. Hyperparameters were reused from round 1 (not re-searched on v3); 8-hour mean model (genspot_xgb_mean.json) is still v2.
  5. Consider showing "< 0.9 m" as Higher ("too close") instead of Can't tell (SafetyRules refuses today).
  6. If pipeline/make_parity_cases.py is re-run, re-run model/fill_parity.py (it overwrites modelOutputs).


## Round 3 model (v4) - model agent, 15:35-16:35 UTC - DONE, resume here
* Why: real app inputs fell outside the v3 training ranges (5 rooms, small houses, wind 0, > 3 open windows) and the app
  blocked Lower when ANY feature was out of range, so it never said Lower (demo house: 100 % blocked).
* SHIPPED (model/): GenSpotCO.mlmodel 3.0 (sha256 cc819117..., parity 0 leaf mismatches / 5.4e-6 log10 on 10,000 rows),
  genspot_xgb.json (e52ba5b2...), feature_order.json (decision + feature_ranges + NEW range_policy block), parity_rows.csv,
  parity_cases.json (64 v4 cases: modelOutputs with the full round-3 rule + NEW rangePolicyCases, 12 logic tests),
  RESULTS.md (round 3), MANIFEST.json. Round 2 archived in model/validation/round2_v3/shipped_v3/.
* Rule (same as round 2 plus): < 0.9 m -> HIGHER; worst x m70 >= 70 -> HIGHER even out of range; LOWER blocked only by
  range_policy sides (tolerance 1e-4 x range) or wind > 10 m/s. m70 x96.67 / x55.06, m9 x67.77 / x132.27 (1 / 0.15 kg/h).
  Swift: model/validation/round3_v4/APP_DECISION_RULE_swift.md (reads range_policy_json + range_tolerance_fraction).
* Results (nested LOHO, unmerged, 1 kg/h, best estimate, with policy): >= 70 ppm: 0 Lower, 8 of 8,997 Can't tell; Lower 4,762
  with 1 at 9-70 ppm; 20 ft rule calls 344 of the >= 70 spots OK. 0.15 kg/h: 0 wrong Lower. Calm (0 m/s): 0 of 2,158 missed.
  Demo house: 1 kg/h Lower 1,144 / 2,880 (v3: 0); LOHO demo-like spots: Lower 40 %, 0 wrong.
* Decisions: keep f_house_n_rooms (ablation v3 + v4: no measurable difference); keep round-1 hyperparameters (best alt
  mcw 10 / colsample 0.8 / 500 trees only ~1 % lower RMSE); house volume / ext wall ABOVE max also blocks (far spots higher
  in 42 %, p90 x1.46; costs ~nothing).
* All evidence: model/validation/round3_v4/ (README.md lists files). Scratch + caches: /tmp/v4work (cache/, outer_v4/,
  probes_v4/; lost on restart, everything needed is in the shared folder).
* Re-run (cd model; ~30 min on 4 cores + CONTAM probes): r3_nested.py --table ../data/features/rooms_v4.parquet --tag v4
  --name xgb --cache <c>; range_policy.py --out-dir validation/round3_v4 --table-json ../data/features/rooms_v4.json;
  r3_report.py --table ... --pred <c>/v4_xgb.parquet --range-policy validation/round3_v4/range_policy.json --out
  validation/round3_v4 --tag v4; ship.py --table ... --out . --cache <c> --tag v4 --decision-model xgb --decision-truth
  y_peak_ppm_upper --alpha70 0.001 --alpha9 0.001 --range-policy validation/round3_v4/range_policy.json --r3-results
  validation/round3_v4/round3_results.json; export_coreml.py --version 3.0 --train-sample ../data/features/rooms_v4.parquet
  (copy FEATURE_SPEC.md next to --features if writing elsewhere); fill_parity.py --cases parity_cases.json --model-dir . --out
  parity_cases.json; demo_house_check.py --model-dir . --out validation/round3_v4/demo_house_v4.json.
* OPEN: (1) app thread: replace ios Resources model with model/GenSpotCO.mlmodel 3.0 and implement the round-3 Swift rule,
  run coreml_parity_check.py + parity tests incl. rangePolicyCases on a Mac; (2) frozen never-seen-house test (NIST AH-*,
  senior review M6) still not done; (3) garage features (DH-B_(2) misses need m70 x4,800); (4) AI-vs-plume-line baselines
  not rerun on v4 (round-2 comparison stands for v3); (5) no CONTAM model of the demo house (check uses demo-like LOHO
  spots); (6) 0.15 kg/h m9 is set by 2 far situations (x132), so the low-CO generator gets fewer Lower than in round 2;
  (7) > 15 scanned rooms blocks Lower (check real scan room counts); (8) if make_parity_cases.py is re-run, re-run
  fill_parity.py.
