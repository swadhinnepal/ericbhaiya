# Round 5 (candidate 5.0): shared-wall-aware model - results

Run 18 Dec 2026, 03:33-04:25 UTC. Pre-registration: `PREREGISTRATION.md` (03:44:59 UTC, before any model was trained).
Development results for all designs: `DEV.md` (written 04:19 UTC, before AH-B was scored).

## Verdict (plain)
**5.0 is NOT shipped. The app keeps model 3.0** (`model/` model files unchanged; sha256 checked). By the pre-registered
rule, a candidate ships only if a design passes every development criterion first, and **none of the 4 pre-registered
designs did**: each failed criterion (c) at 1 kg/h - in the never-seen-family development check it called **5-6 spots
"Lower risk" (green) whose true worst room was 9-70 ppm, where 3.0 called 2** (allowed: 3.0 + 2 = 4). All of these are
11-23 ppm, 6.7-9.1 m from the house, the known "wind shadow" case; none is near 70 ppm.

Everything else went the right way:
- **The round-4 problem is fixed.** Treating shared walls as walls (not outside walls) removes most of the "townhouses
  make detached houses look safer" effect: with the old 9 ppm red line, detached >= 70 ppm spots called red went
  96.7 % (no townhouses) -> 90.1 % (round 4) -> **96.3 %** (round 5, D2). With the app's red rule (k = 3) the detached
  dangerous spots shown yellow are 0.87 % (5.0) vs 0.85 % (3.0) at 1 kg/h.
- **0 green on >= 70 ppm spots** everywhere (development and AH-B, 0.15 / 1 / 3 kg/h, every merged room version).
- **Held-out AH-B (scored once, for the record): every criterion passes.** Dangerous (>= 70 ppm) spots shown yellow:
  0.07 % (5.0) vs 0.24 % (3.0) at 1 kg/h; 0 green >= 9 ppm for both; accuracy better (room p90 error x13.3 vs x16.3).
- Core ML export of the record model passes parity (0 leaf mismatches, 4.7e-6 log10 on 10,000 rows).

The record model (design D2) is kept in `candidate_5.0_NOT_SHIPPED/` (feature_order.json says "NOT SHIPPED",
decision.shipped = false) in case the criteria are revisited. Nothing was changed after AH-B was scored.

## What was done
1. **Party walls found in NIST's files.** NIST TN 2329 (Feb 2025): the attached dwellings are "single townhouses with no
   leakage paths in the sidewalls between the adjoining units ... an interior unit where the outdoor environment only
   interacts with the front and back walls". In CONTAM: an outline side is shared if no envelope flow path faces that
   way on that side's line (`features.party_sides`). Result: AH-A_(1), AH-A_(2), AH-B_(1), AH-B_(2), AH-C_(1) share E
   and W; AH-C_(2) shares N and S (its one N-facing path is a roof path). No AH model has an exposed (end-unit) side.
   Detached houses: none.
2. **Features v5** (`pipeline/features.py`, `model/FEATURE_SPEC.md` "Changes in v5"): new per-wall input `isShared`.
   A shared wall is not an outside wall: no exterior wall piece, so no room / house wall length, no faces-generator /
   wind-into-wall, no plume sample point. The outline (distance to the house, plume box) is unchanged. Candidate
   feature `f_house_shared_wall_len_m` (0 for detached houses). **Detached houses: v5 == v4 exactly** (the whole v4
   training table rebuilt with the v5 code: 1,152,807 rows, all 52 columns, max difference 0.0; new columns all 0).
3. **Townhouse generator placement.** The 6 AH houses were re-swept (`sweep.py --v4 --open-sides-only --n 60000 --seed
   2329`: same v4 sampling and seed as the frozen-house test, so every other input is the same case for case): the
   generator stands only in front of or behind the unit (position uniform across the unit's width, 0.9-20 m straight
   out), never beside a shared wall (that is inside the neighbour's unit). 60,000 runs, 0 failed, all sweep checks pass.
   The 6 detached houses reuse the v4 runs unchanged.
4. **Training:** 6 detached houses + AH-A_(1), AH-A_(2), AH-C_(1), AH-C_(2) (2,025,443 rows, 90,000 cases); same recipe
   as 3.0 (377 trees, depth 8, monotone constraints, no tuning). **Held out:** AH-B (already scored by 3.0 and the 4.0
   candidate on the old sweep; never trained or tuned on).
5. **Development:** nested leave-one-family-out (siblings together), m9 sized inside the training families only (alpha
   0.001, upper truth, >= 6.1 m), ranges from the training families. 3.0 baseline, same procedure: the 3.0 recipe on the
   detached families only (the round-4 "without townhouse rows" procedure; reproduces round 4's 96.7 % / 304 exactly),
   and shipped 3.0 on the new AH-A / AH-C spots. Designs (pre-registered order): D1 = 30 features with the v5 rule;
   D2 = D1 + `f_house_shared_wall_len_m`; then D1w / D2w = townhouse rows weighted 0.25.

## Pre-registered ship criteria (vs 3.0, same k = 3 rule, same spots)

| criterion | development (D1 / D2 / D1w / D2w) | held-out AH-B (record model D2) |
|---|---|---|
| (a) 0 green on >= 70 ppm, 0.15 / 1 / 3 kg/h, merge 0 and all merges | pass / pass / pass / pass | pass (0 / 0 / 0) |
| (b) >= 70 ppm shown yellow not worse than 3.0 (+ max(0.3 pt, 2 spots)) | pass / **fail at 0.15** (1.81 % vs 1.21 %) / pass / pass | pass (0.34 % vs 0 % at 0.15, tolerance 0.34; 0.07 vs 0.24 % at 1; 0.71 vs 0.71 % at 3) |
| (c) green on >= 9 ppm <= 3.0 + 2 spots | **fail at 1 kg/h**: 6 / 5 / 5 / 6 vs 2 | pass (0 vs 0 at every size) |
| (d) Core ML parity | (record model) pass: 0 leaf mismatches, 4.7e-6 | - |
| **ship?** | **no design passes -> not shipped** | (for the record) |

The green >= 9 ppm spots in development at 1 kg/h (D2): AH-C_(2) x3 (11.4, 22.2, 20.9 ppm; 7.9-9.1 m), DH-B_(1) x1
(21.0 ppm, 8.3 m; 3.0 also green there), DH-C_(1) x1 (18.2 ppm, 6.7 m). 3.0's two: the same DH-B_(1) spot and one
AH-C_(2) spot (22.2 ppm). Cause: m9 sized on 5 families (incl. the easier townhouse families) comes out lower for some
folds (e.g. AH-C fold 47.8-66.5 vs shipped 67.8; DH-C fold 56-63 vs 70.6), so a few more wind-shadow spots turn green.

Counting every merged room version too (development, 1 kg/h): green on 9-70 ppm spots 16 (D2) vs 7 (3.0); 0.15 kg/h 1 vs 1;
3 kg/h 0 vs 1 (secondary; the criterion uses merge 0).

## Development tables (nested leave-one-family-out, record design D2 vs 3.0 baseline, rooms as CONTAM has them)
Rule: RED if < 0.9144 m or worst x kg/h x 3 >= 9 ppm; GREEN if >= 6.1 m, worst x kg/h x m9 < 9, wind <= 10, in range.
"20 ft rule says OK" = generator 6.1 m or more from the house (the simple rule the app replaces). Green counts in bold.
D1, D1w and D2w tables are in `DEV.md` (per-family table there too).

#### Development: all 6 training families (development, never-seen family) (90,000 spots)

| truth (worst room), 0.15 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 70,427 | 9.0 % / 72.9 % / 18.0 % | 10.1 % / 72.4 % / 17.4 % | 47.8 % |
| 9-70 ppm | 18,112 | 84.7 % / 15.3 % / **0** | 86.2 % / 13.8 % / **0** | **779** |
| >= 70 ppm | 1,461 | 98.8 % / 1.2 % / **0** | 98.9 % / 1.1 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 48,463 | 13.1 % / 65.7 % / 21.3 % | 14.4 % / 67.0 % / 18.6 % | 59.5 % |
| 9-70 ppm | 23,802 | 78.2 % / 21.8 % / **5** | 78.3 % / 21.7 % / **2** | **4940** |
| >= 70 ppm | 17,735 | 99.2 % / 0.8 % / **0** | 99.1 % / 0.9 % / **0** | **651** |

| truth (worst room), 3 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 36,778 | 19.5 % / 66.8 % / 13.8 % | 20.7 % / 64.3 % / 15.0 % | 61.7 % |
| 9-70 ppm | 22,667 | 86.4 % / 13.6 % / **0** | 85.7 % / 14.3 % / **1** | **9567** |
| >= 70 ppm | 30,555 | 99.0 % / 1.0 % / **0** | 98.8 % / 1.2 % / **0** | **2200** |

#### Development: detached families DH-A, DH-B, DH-C, MH-A (50,000 spots)

| truth (worst room), 0.15 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 39,649 | 8.5 % / 73.5 % / 18.0 % | 9.9 % / 73.5 % / 16.5 % | 47.2 % |
| 9-70 ppm | 9,855 | 85.4 % / 14.6 % / **0** | 87.4 % / 12.6 % / **0** | **436** |
| >= 70 ppm | 496 | 98.2 % / 1.8 % / **0** | 98.8 % / 1.2 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 27,495 | 11.9 % / 66.9 % / 21.2 % | 14.1 % / 69.2 % / 16.7 % | 58.8 % |
| 9-70 ppm | 13,200 | 77.6 % / 22.4 % / **2** | 79.6 % / 20.4 % / **1** | **2606** |
| >= 70 ppm | 9,305 | 99.1 % / 0.9 % / **0** | 99.2 % / 0.8 % / **0** | **361** |

| truth (worst room), 3 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 20,894 | 19.2 % / 67.9 % / 12.9 % | 21.0 % / 64.2 % / 14.7 % | 60.6 % |
| 9-70 ppm | 12,587 | 85.9 % / 14.1 % / **0** | 86.5 % / 13.5 % / **1** | **5250** |
| >= 70 ppm | 16,519 | 98.8 % / 1.2 % / **0** | 98.9 % / 1.1 % / **0** | **1224** |

#### Development: townhouse families AH-A, AH-C (40,000 spots)

| truth (worst room), 0.15 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 30,778 | 9.8 % / 72.1 % / 18.1 % | 10.4 % / 71.0 % / 18.6 % | 48.6 % |
| 9-70 ppm | 8,257 | 83.9 % / 16.1 % / **0** | 84.8 % / 15.2 % / **0** | **343** |
| >= 70 ppm | 965 | 99.1 % / 0.9 % / **0** | 99.0 % / 1.0 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 20,968 | 14.6 % / 64.0 % / 21.4 % | 14.8 % / 64.1 % / 21.1 % | 60.4 % |
| 9-70 ppm | 10,602 | 79.0 % / 21.0 % / **3** | 76.7 % / 23.3 % / **1** | **2334** |
| >= 70 ppm | 8,430 | 99.3 % / 0.7 % / **0** | 99.0 % / 1.0 % / **0** | **290** |

| truth (worst room), 3 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 15,884 | 19.7 % / 65.3 % / 15.0 % | 20.2 % / 64.5 % / 15.3 % | 63.0 % |
| 9-70 ppm | 10,080 | 87.0 % / 13.0 % / **0** | 84.7 % / 15.3 % / **0** | **4317** |
| >= 70 ppm | 14,036 | 99.1 % / 0.9 % / **0** | 98.8 % / 1.2 % / **0** | **976** |

## Held-out test: AH-B, scored once (5.0 record model vs shipped 3.0, same spots)
3.0 is fed the features today's app computes (shared walls counted as outside walls); 5.0 gets the v5 features.

| truth (worst room), 0.15 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 15,099 | 9.5 % / 66.6 % / 23.9 % | 10.3 % / 64.8 % / 24.9 % | 49.8 % |
| 9-70 ppm | 4,304 | 88.8 % / 11.2 % / **0** | 89.1 % / 10.9 % / **0** | **161** |
| >= 70 ppm | 597 | 99.7 % / 0.3 % / **0** | 100.0 % / 0.0 % / **0** | **0** |

| truth (worst room), 1 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 10,252 | 14.4 % / 58.0 % / 27.5 % | 14.9 % / 57.3 % / 27.9 % | 62.1 % |
| 9-70 ppm | 5,229 | 82.5 % / 17.5 % / **0** | 79.5 % / 20.5 % / **0** | **1174** |
| >= 70 ppm | 4,519 | 99.9 % / 0.1 % / **0** | 99.8 % / 0.2 % / **0** | **137** |

| truth (worst room), 3 kg/h | n | 5.0: red / yellow / green | 3.0: red / yellow / green | 20 ft rule says OK |
|---|---|---|---|---|
| < 9 ppm | 7,659 | 19.1 % / 61.8 % / 19.1 % | 20.2 % / 58.5 % / 21.3 % | 64.0 % |
| 9-70 ppm | 5,026 | 91.4 % / 8.6 % / **0** | 88.4 % / 11.6 % / **0** | **2299** |
| >= 70 ppm | 7,315 | 99.3 % / 0.7 % / **0** | 99.3 % / 0.7 % / **0** | **475** |

All merged room versions (76,512): 0 green >= 70 and 0 green >= 9 for both models at every size. Per house at 1 kg/h,
>= 70 ppm shown yellow: AH-B_(1) 0 (5.0) vs 7 (3.0); AH-B_(2) 3 vs 4. Range policy blocked no far spot (either model).
m9 of the record model: 71.726 (1 kg/h), 165.613 (0.15 kg/h; also used at 3 kg/h) vs 3.0's 67.774 / 132.271.

## Secondary metrics
- Green on truly low (< 9 ppm) spots, 1 kg/h: development 21.3 % (5.0) vs 18.6 % (3.0) pooled (detached 21.2 vs 16.7 %,
  townhouses 21.4 vs 21.1 %); AH-B 27.5 vs 27.9 %. At 3 kg/h 5.0 gives a little less green (dev 13.8 vs 15.0 %; AH-B
  19.1 vs 21.3 %), because its 0.15 kg/h m9 (used for every size other than 1 kg/h) is larger.
- Accuracy at 1 kg/h (median / p90 error factor, Spearman): development rooms x2.13 / x12.7, 0.817 (5.0) vs x2.11 /
  x13.7, 0.800 (3.0); AH-B rooms x2.19 / x13.3, 0.832 vs x2.28 / x16.3, 0.780; AH-B worst room per spot x2.10 / x8.3,
  0.913 vs x2.19 / x9.4, 0.901.

## For the app team
- **Do not let a "shared wall" switch change model 3.0's inputs.** 3.0 was trained with shared walls counted as outside
  walls; if the app removes them from the features while running 3.0, the model gets inputs it was not trained on.
  The switch can still be stored (e.g. for a future model, and to stop generator spots beside a shared wall, which are
  inside the neighbour's unit).
- If a later round adopts v5: port `FEATURE_SPEC.md` "Changes in v5" (one filter in `extWallPieces` + the optional
  shared-length feature); test with `candidate_5.0_NOT_SHIPPED/parity_cases.json` (96 cases incl. 24 townhouse cases with
  `isShared` walls; `modelOutputs.appRuleK3` has the k = 3 levels at 0.15 / 1 / 3 kg/h).

## Limits (honest)
- Simulations only (NIST CONTAM + our plume formula), no measurements. The townhouse plume still treats the unit as a
  lone box: the neighbours' buildings are not in the wind or plume model (only their airtight walls are, via CONTAM).
- NIST's party walls are perfectly airtight (TN 2329 says this is "not necessarily a reasonable assumption in all
  cases"). Real shared walls leak a little, so real townhouses may get somewhat more CO from a neighbour's side.
- Only 3 townhouse design families exist (2 in training, 1 held out), all interior units; no end units.
- AH-B had been scored before (3.0, 4.0 candidate, old sweep). Its new front/back cases were run together with the other
  AH houses, and the pooled sweep check printed per-house label statistics (no model output) before scoring.
- Known feature gap (same kind as v4's DH-B_(1)): NIST's two-level stair zones put an open stair window at the upper
  floor's height in CONTAM, while the app puts it at the room's floor + sill; 15 % of open windows in the AH training
  cases. Documented in FEATURE_SPEC v5 item 6, not fixed.
- The ship criteria count single spots (c: "+2"), so the decision rests on 3-4 borderline spots out of ~23,800 truly
  9-70 ppm spots; we kept to the pre-registered rule.

## What a high-school student could say
> We taught the computer model which walls are shared with the neighbours' homes, because air cannot get through
> those walls. That fixed last round's problem: the model no longer thinks dangerous spots next to ordinary houses are
> safer than they are. But in our test on house designs it had never seen, it said "Lower risk" for a few more spots
> that really had moderate CO (5 instead of 2, out of about 24,000), which broke a rule we set before starting.
> So the app keeps the earlier model; these are computer simulations, and you should always use a CO alarm.

## Files (model/validation/round5/)
PREREGISTRATION.md; DEV.md (all designs, per family, accuracy); RESULTS.md; STATUS.md; TABLES_dev.md, TABLES_heldout.md;
dev_results.json, design_selection.json, heldout_results.json, heldout_inputs_sha256.txt, det_v5_equals_v4.json,
ah_tables.json, train_table.json, lofo_*_info.json (fold m9, range blocks); parity_cases_v5_all32.json (v5 parity cases
with both shared-wall columns, unfilled); candidate_5.0_NOT_SHIPPED/ (genspot_xgb.json 418eefb7..., feature_order.json,
GenSpotCO.mlmodel f8a785e5..., parity_rows.csv, parity_cases.json filled, decision_values.json, feature_ranges.json,
SHA256SUMS.txt); data/ (sweep_ah_v5.parquet + manifest, spot predictions of every design / baseline / AH-B,
NIST_TN2329_text.txt); scripts/; logs/; backup_pre_v5/ (pipeline + FEATURE_SPEC + app twin before the v5 edits).
Code changed (backward compatible; default = v4 behaviour, checked): pipeline/features.py, sweep.py,
make_parity_cases.py, README.md; ios/parity/make_parity_cases.py (app twin: `isShared` filter); model/FEATURE_SPEC.md
("Changes in v5" + row 31).
Re-run (paths inside point to /tmp/r5): features `--v5` tables via scripts/build_ah_tables.py, build_train.py,
run_lofo.py (base30det / D1 / D2 / D1w / D2w), score30.py, report_dev.py, select_design.py, write_dev_md.py,
train_final.py, ranges_f64.py, build_ship.py, export_coreml.py, score_heldout.py, tables.py (~45 min on 4 cores).
