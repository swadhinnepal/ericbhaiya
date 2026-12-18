# Paired-spot test: pre-registration

Written **before any main run and before any main-run result was computed or looked at**. Time of writing: see the `date -u`
stamp at the end of this file. Package F1-G (evidence only; nothing ships from this).

## Question
When Heme rates two spots at the **same distance** from the house differently, does the simulator agree?

## Pilot (excluded from every result)
Before writing this file, a pilot of **20 runs (10 settings, seed 99)** was run with the same driver, 2 worker processes, only to time the
pipeline and to debug the scoring script. **Pilot data are not used in any table or number of `RESULTS.md`.**
Timing (this machine, 4 shared cores, 2 processes): the 20 runs took 0.1-0.2 s of CONTAM wall time (0.010 s per run per worker) and
0.71-0.77 s for the whole driver run including Python start-up and the per-room feature table (4 repeats). That is about 30 s of CONTAM
for 6,000 runs plus a feature-table step I estimate at a few minutes, far below the 60-minute budget. **So the time budget does not limit
the size here: N is set by the plan's target cap, N = 3,000 settings (6,000 runs).** (The scoring script was tested on the 10 pilot pairs only.)

## Houses
The 6 never-seen NIST attached-house (townhouse) plans in `../frozen_house/houses/` (AH-A_(1), AH-A_(2), AH-B_(1), AH-B_(2), AH-C_(1), AH-C_(2); NIST TN 2329 /
CONTAM case study 20). The shipped model is in-sample on the 6 development houses, so those are not used. Each AH plan has party walls on two sides
(`features.party_sides`), leaving exactly two open sides (the driver asserts this).

## Pipeline: unmodified
A copy of the 8 `pipeline/*.py` files is used in `/home/user/f1g_work/pipeline/` (local disk), with `../data/houses/` = the 6 AH `.prj` files + the NIST library
files, as in the frozen test. Byte comparison with `co-app/pipeline/` before the main run: `logs/pipeline_cmp_before.txt` (8 of 8 identical);
the comparison is repeated after the run (`logs/pipeline_cmp_after.txt`). The driver `scripts/make_pairs.py` does not edit any pipeline file: it calls
`sweep.make_cases_v4(..., open_sides_only=True)` and `sweep.open_side_gen_xy` and then lets `sweep.main()` run the cases and build the per-room table
(`--v4 --open-sides-only --features ... --merge-variants 3`), by replacing the case list inside its own process.

## Sampling
- **N = 3,000 settings, sampler seed 5101** (not used before: training 4, frozen test 2329). Everything except the generator position and exhaust
  comes from `sweep.make_cases_v4`: house (Latin-hypercube column), house variant (stretch 0.55-1.25, ceiling factor, per-wall leakage), wind speed 0-10 m/s
  (calm slice 0-0.5, one fifth of it exactly 0), wind direction, outdoor and indoor temperature, leakage factor 0.6-2.0, 0-6 open windows or doors.
- **Distance:** one draw per setting, uniform between 6.1 and 15 m (20 to 49 ft) from the building outline, from its own `random.Random(5101*7+13)`; this replaces the v4
  sampler's distance (0.9-20 m, log).
- **Placement:** the same distance and the same fraction along the unit's width (taken from the setting's own angle draw), once on the first open side and
  once on the second open side (sides in N, E, S, W order; "spot A" and "spot B"), by `open_side_gen_xy`. The two cases of a setting share the house
  variant (same `variant_seed`), weather, leaks and openings.
- **Exhaust:** pointing away from the house for all 6,000 runs (override of the v4 sampler's exhaust column, as the plan asks).
- 6,000 CONTAM runs, run in 6 chunks of 500 settings (`scripts/run_main.sh`), 2 worker processes. Central and cautious plume labels as in training.
- Failed runs are counted and reported; a pair with a failed or non-finite spot is excluded from all measures and counted as excluded.

## Scoring (shipped, frozen)
`scripts/score_pairs.py`. Model `model/genspot_xgb.json` (sha256 e52ba5b2c7b1b2498543f4cda3b6cf541a51a4f3ea2c573bfd581f31eae97cdc, the same as in the frozen test);
`model/feature_order.json` sha256 **ebfa04f1b4bb4c541036c4602bcd59edab606e15674a3f06bd6967d0855e4b5f** (the frozen test used 42f89e68...; the file was updated on 2026-12-17
evening to ship the red trigger factor k = 3; the model and m9 are unchanged). Per room: ppm = clip(10^output - 0.05, 0), inputs as float32. Spot worst = max over rooms
(rooms as CONTAM has them, merge_id 0, is the primary version). Plain rule at **q = 1 and q = 3 kg/h**, as `frozen_house/scripts/score.py` and `frozen_rates_eval.py` (no wind band, no house gates):
- High risk (RED) if distance < 0.9144 m or worst x q x k >= 9 ppm, **k = 3** (shipped). k = 1 (the earlier red line used in `frozen_house/`) is reported as a check.
- Lower risk (GREEN) if not High risk and distance >= 6.1 m and worst x q x m9 < 9 and wind <= 10 m/s and the range policy does not block; m9 = 67.774 at exactly 1 kg/h, 132.271 otherwise.
- Warning otherwise. Distance = `f_gen_dist_house_m`, the app's own distance to the outline.
- Truth = worst room of `y_peak_ppm_upper` (higher of central and cautious plume) x q.

## Measures (fixed in advance)
A **pair** = the two spots of one setting. Primary version: merge_id 0. "Higher" is strictly higher (ties are counted and reported).
1. Among pairs where **exactly one spot is High risk**, the share where the simulator's worst room is higher at the High risk spot. At q = 1 and q = 3. 95 % interval: percentile bootstrap,
   10,000 resamples of settings with replacement, numpy `default_rng(20261218)`.
2. Among pairs whose **worst-room estimates differ by 3 times or more**, and by **10 times or more** (ratio of (estimate + 0.05 ppm); independent of q), the share where the simulator's worst room is higher at the spot with the higher estimate. Same bootstrap. (All-pairs version reported as an extra.)
3. The share of pairs whose **simulated worst rooms differ by 10 times or more** (ratio of (truth x q + 0.05 ppm)); also 3 times or more, the median and 90th percentile ratio, and the same among pairs where one spot reaches 9 ppm or more (descriptive).
4. The number of spots Heme calls **Lower risk whose simulated worst room is 9 ppm or more** (and 70 ppm or more), over all scored spots, at q = 1 and 3. Also green among spots truly under 9 ppm (usefulness) and spots truly >= 70 ppm not shown High risk.

**Decision rule for the headline:** if measure 1 is **under 80 %** (point estimate) at either generator size, `RESULTS.md` says so plainly and recommends against any future "compare two spots" feature on this evidence.
If it is at least 80 % at both, `RESULTS.md` says it clears the bar, reports the lower end of the intervals, and still does not claim that a compare feature is justified (simulation only).
Checks that change one thing at a time, all reported, none replacing the primary: every merged room version (same merge_id in both spots); only pairs whose two app distances agree within 0.1 m; k = 1; per house.
No change to the model, m9, the 9 ppm line, the range policy or the rule after seeing results.

**Worked example (selection rule):** at q = 3, merge 0, among pairs with exactly one High risk spot, the pair with the **lowest setting number** where the simulator agrees (higher at the High risk spot); for balance also the lowest-numbered pair where it disagrees. Shown: house, distance in ft, wind, both simulated values, both Heme answers.

## Files and checks
Scripts (all written before the main run; the results file is produced by `score_pairs.py`, the markdown by `make_results_md.py`, which only formats, then `check_numbers.py` checks every number in `RESULTS.md` against `results.json`):
sha256 of the scripts at the time of writing: see `scripts/SHA256SUMS_prereg.txt`.
`RESULTS.md` will state the pipeline `cmp` result, the failed-run count, and the pair counts. Simulation only; townhouses only; front/back pairs only.

Pre-registration written: Fri Dec 18 09:25:22 UTC 2026
