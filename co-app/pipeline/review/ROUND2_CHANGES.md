# Round 2 changes to the physics pipeline and training data (v3)

15 Dec 2026. Started by the physics agent (10:28-10:43 UTC, cut off by a usage limit), checked and
finished by a second agent (12:03-12:20 UTC). This file says what changed, what the numbers were
before and after, what is still not validated, and how to describe it honestly.

Main outputs:
`data/sweep/sweep_v3.parquet` (+ manifest), `data/features/rooms_v3.parquet` (+ `.json`, `.READY`),
`model/parity_cases.json`, `model/FEATURE_SPEC.md` ("Changes in v3"),
`validation/plume_params_central.json`, `plume_params_cautious.json`, `tn1637_fit_v3.json`,
`plume_v3_vs_nist.csv/.png`, `pipeline/review/round2/compare_v2_v3.py/.json`.

## 1. What changed in the code

| Change | Where | Why (PHYSICS_REVIEW.md finding) |
|---|---|---|
| **Fix A.** Windward-wall build-up only for openings downwind of the generator: factor `max(0, along / r_h)` | `plume.py` part 4b | #2: build-up (×16 in round 1) was put on walls upwind of the generator |
| **Fix B.** Near-field pool = point source in a wind: `× exp(-u·max(r_h - along, 0) / (2k))` | `plume.py` part 2 | #3: the pool spread CO upwind against any wind |
| Exhaust-jet limit (half the distance to the house) only when the exhaust points at the house (`jet_shift`) | `plume.py` | review: an exhaust pointed away was capped too |
| Optional Briggs plume rise `buoy_f13` (0 in the central constants) | `plume.py` part 1 | #1: TN 1666's hot exhaust jet |
| Central constants re-fitted to TN 1637 with the fixes | `plume.DEFAULTS`, `tune_plume.py --fit-central` | fixes change the fit |
| **Second constant set "cautious"**, fitted to TN 1666 with TN 1637 as a soft floor | `plume.CAUTIOUS`, `tune_plume.py --fit-cautious` | #1: the two NIST studies disagree up to ~20× |
| Both plume sets in **one** CONTAM run as two CO tracers (identical airflows) | `run_contam.run_case(extra_plumes=)`, `prj_tools.write_run_file(n_species=)` | the two label sets differ only by the plume |
| **Indoor temperature is an input.** v3 draws it per case: outdoor > 20 °C: outdoor + U(0, 4); else U(max(outdoor + 3, 10), 22) (ends swapped just below 20 °C so the range is never empty). Attic/crawlspace at outdoor, garage half way | `features.indoor_temp_range`, `run_contam`, `prj_tools.zone_temperatures_k`, `sweep.make_cases_v3` | #4: indoor fixed at 20 °C reversed the stack effect on hot days |
| **DH-B_(1) leakage**: its `ext_wall` element × 0.0329, so its blower-door leakage is inside the other houses' range: ACH50 2.57 direct / 4.57 incl. attic and crawlspace (others 1.6-3.1 / 2.6-8.7). Sweep median ACH 6.75 → 0.41 | `prj_tools.LEAK_CORRECTIONS` | #5: walls ~30× too leaky in the source file |
| **Units**: ppm = mole fraction (kg/kg × 28.965/28.010 × 10⁶); outdoor mg/m³ → kg/kg with the air density at the outdoor temperature | `plume.py`, `run_contam.py` | #10: +13 % at -10 °C, -3 % at 35 °C |
| v3 sampling: v2 + indoor temperature; mirror/rotation dropped (exact symmetries); stretch, ceiling, per-wall leakage, 0-3 open windows/doors kept | `sweep.make_cases_v3` | |
| Feature `f_temp_diff_c` = indoor − outdoor (was 20 − outdoor). Same 30 names and order | `features.py` | |
| New label columns `y_*_cautious` and `y_*_upper` = max(central, cautious) per room | `features.build_table` | see section 4 |
| `rooms_<name>.json` now lists every feature's training range (min, p01, p99, max) and the sha256 of the table and sweep; the sweep manifest has the sha256, the command line and `pip freeze` | `features.write_table`, manifest | senior review M4, m1 |

Checked by the second agent, 15 Dec: `plume.py` contains fixes A and B exactly as in
`review/plume_patched.py` (`ww_gate = 1`, `adv = 1` hard-wired); the jet limit uses the nearest point
of the outline instead of the house centre (a small improvement over the patch). CO mass balance
closes to 2e-8 for both tracers (3 houses, -10 to 33 °C). `tune_plume.py --check` reproduces the
stored fit numbers exactly. The previous agent had coded a different indoor rule
(`[max(10, T-2), max(22, T+4)]`); it was replaced by the rule above **before** the v3 sweep ran.

## 2. Validation before and after (in-sample vs out-of-sample)

rms of ln(ours / NIST), 8-h peak indoor CO at 1 kg/h. From `validation/plume_v3_vs_nist.csv`.

| Constants | TN 1637, weighted fit loss (17 cases) | TN 1637, plain rms (14 non-zero fitted cases) | TN 1666 DH-B_(2) (24) | TN 1666 DH-C_(1) (24) |
|---|---|---|---|---|
| Round 1 (no fixes) | 0.325 | 0.24 | 2.10 (plain 2.21) | 2.25 (plain 2.39) |
| **v3 central** (fixes A+B, refit to TN 1637) | **0.187** | 0.24 | 1.82 (plain 1.94) | 1.96 (plain 2.06) |
| **v3 cautious** (fit to TN 1666 DH-B_(2)) | 0.91 (mostly ABOVE NIST, on purpose) | 1.15 | **0.94** (plain 1.04) | **0.95** (plain 1.02) |

* The TN 1637 gain of the central refit comes mostly from the two "downwind, about zero" cases,
  which the fixes now get right (0.0 instead of 2.9 and 0.45 mg/m³). On the other 14 cases the
  plain rms is unchanged at 0.24. Worst under-prediction on TN 1637: ×1.63 (round 1: ×1.37).
  **All TN 1637 numbers are in-sample** (the constants were fitted to them).
* TN 1666 is **out-of-sample for the central constants**. They are still about 10-22× too low at
  9-11 m in 5-10 m/s wind (round 1: 15-40×), and up to ~90× too HIGH when the exhaust points away
  in 1 m/s wind (TN 1666 found pointing it away cuts indoor CO by 83-97 %; our central jet is only
  0.3 m, so the exhaust direction hardly matters: v3 sweep median worst room 4.9 / 4.8 / 4.9 / 5.1
  ppm for away / random / side / toward).
* DH-C_(1) was never used in any fit, so 0.95 for the cautious set is the closest thing to an
  out-of-sample number, but it is the same NIST study and the same set-up.
* Constants on a fitting limit (reported, not chased): central `jet_len` (0.3 m floor) and
  `k_pool` (0.01 floor); cautious `wall_gain` (40 cap), `k_pool_u` (3 cap), `sigz_a` and `sigth_a`
  (0.03 floors). A constant on its limit means the data do not pin it down, or that the formula is
  being stretched (cautious set) to reach TN 1666's far field.

## 3. The v3 sweep

`python sweep.py --v3 --n 50000 --seed 3 --out sweep_v3 --features v3`: 50,000 cases, **0
failed**, 348 s on 4 cores (0.027 s per CONTAM run with two tracers). 533,329 room rows. Code sha1
`ba67eecef3cf`. A 500-case smoke run (seed 33) passed the same checks first.

Checks (`check_sweep.py`, `check_sweep.py --rooms`, `review/round2/compare_v2_v3.py`):

* NaN 0, inf 0, negative 0, mean ≤ peak everywhere, for both label sets.
* Indoor peak above the highest outdoor CO at any opening: **0** cases (central and cautious).
* Trends: worst-room median falls with distance (28.8, 20.6, 8.1, 1.3, 0.1 ppm for 0.9-2, 2-4, 4-7,
  7-14, 14-20 m) and with wind (28.8, 19.1, 7.8, 1.8, 0.2 ppm from calm to 5-10 m/s).
* Stack effect: house air changes rise with indoor − outdoor (0.25 → 0.61 /h from 0-4 to 20-33 °C).
* House ACH medians 0.26-0.67 /h for all six houses (DH-B_(1) 0.41, was 6.75).
* Distance probe (`check_sweep.py --probe 500`, full pipeline, only the distance moved, 5,335 room
  curves): CO rises by > 20 % (and > 1 ppm) somewhere as the generator moves away on **5.1 %** of
  room curves for the central labels and 3.0 % for the cautious ones; most rises are between 1.0
  and 1.5 m (plume passing over vs hitting the wall). The median worst room falls steadily
  (27.4 ppm at 1 m to 0.0 at 20 m).

## 4. Cautious vs central: the cautious labels are NOT an upper bound

The cautious plume is narrower (`sigth_a` 0.03 vs 0.20), stays lower in the far field
(`sigz_a` 0.03) and builds up more on a windward wall far out, but its 3.3 m exhaust jet and plume
rise put **less** CO on the house close in.

| Where (room rows) | rows | median cautious/central | share cautious ≥ central |
|---|---|---|---|
| All | 533,329 | 1.00 | 56 % (20 % are below half of central) |
| TN 1666-like: wind blows generator → room (cos > 0.85), 3-10 m/s, 4-12 m | 11,755 | 1.19 (p10 0.37, p90 3.4) | 58 % |
| Strict TN 1666 set-up: within 15° of straight downwind, wind square onto a wall | 852 | 1.57 (p10 0.41, p90 4.4) | 67 % |
| Aligned (cos > 0.85), 0-2 m / 2-4 m / 4-7 m / 7-12 m | | 0.38 / 0.32 / 0.50 / 0.76 | |

So in the regime it was fitted for, the cautious set is higher on the median, but not in every
room. **For warnings use `y_peak_ppm_upper` (max of the two, per room)**, as the physics review
recommended. At the sweep level the far-field difference is modest: room-level p90 at 7-12 m is
6.6 ppm (central), 7.1 (cautious), 8.0 (upper), because the big TN 1666 disagreement is
concentrated in the aligned worst case (generator straight upwind of a window, wind square onto
that wall).

## 5. v2 → v3 data shift (rooms_v2 vs rooms_v3, ppm at 1 kg/h)

| | v2 | v3 central | v3 cautious | v3 upper |
|---|---|---|---|---|
| Room peak median / p90 | 2.71 / 47.4 | 0.71 / 35.8 | 0.39 / 25.2 | 0.79 / 37.3 |
| Rooms > 9 ppm / > 70 ppm | 30.5 % / 6.5 % | 22.7 % / 5.1 % | 18.6 % / 3.5 % | 23.6 % / 5.3 % |
| Worst room per case: median / p90 / p99 | 7.9 / 113 / 356 | 4.9 / 113 / 402 | 3.3 / 82 / 272 | 5.8 / 117 / 419 |
| Cases with worst room > 35 ppm | 26.7 % | 25.8 % | 20.6 % | 26.8 % |
| Room median at 0-2 / 7-12 / 12-20 m | 10.1 / 1.0 / 0.5 | 3.0 / 0.28 / 0.02 | 1.6 / 0.18 / 0.02 | 3.2 / 0.33 / 0.03 |
| Room median in 5-10 m/s wind | 0.70 | 0.01 | 0.02 | 0.02 |

* The low and middle of the distribution dropped (room median ÷ 4) because fix B stops the pool
  putting CO upwind and sideways of the generator, and fix A removes the upwind build-up. The high
  tail that drives warnings is about the same (worst-room p90 113 → 113 ppm, p99 356 → 402).
* Features: the plume features' medians dropped for the same reason (`f_plume_room_max_ppm`
  2.63 → 0.61, `f_plume_house_windward_ppm` 4.69 → 2.40); `f_temp_diff_c` median 7.5 → 5.4 °C
  (new definition; range 0-32 °C, never negative).
* Round-1 model results (LOHO ×1.66, margin ×18.4, "6 misses", all from DH-B_(1)) do **not** carry
  over to v3. Re-run everything; do not quote round-1 numbers next to v3 data.

## 6. Parity cases (`model/parity_cases.json`)

48 situations on the six NIST houses (15 of them on stretched variants), 512 rooms: app-form `HouseModel`
inputs (screen metres, y down), generator and exhaust angle in app conventions, weather with
`indoorTempC`, the plume at 9 sample points (central and cautious), all 30 features per room, the
CONTAM truth (central and cautious), and `modelOutputs: null` for the modelling agent. Plus 8 + 8
direct plume checks. Regenerate with `python make_parity_cases.py` (~2 s).

**Measured train/app gap (senior review m3).** The file also holds the features the training
pipeline computed from NIST's sketch geometry for the same situation. For most rooms they agree to
1e-15, but the app's rectangle rooms and wall snapping give: `f_house_ext_wall_len_m` about 10 %
different in every house; `f_room_ext_wall_len_m` > 50 % off in 8 % of rooms; room plume features
> 50 % off in about 2 % of rooms (worst: ×48 on `f_plume_room_max_ppm` in one DH-C_(1) room, ×21 in
one DH-B_(1) room, where the app gives a room an exterior wall piece that training does not). This
is a real train/app shift for the app thread to look at; the Swift port must match `expected`, not
`training`.

## 7. Senior review items in this scope

Done here: indoor temperature (physics review #4), DH-B_(1) leakage (the data error behind M2),
feature training ranges in `rooms_v3.json` (M4), table/sweep sha256 + command + `pip freeze`
(m1), parity cases regenerated from the new `plume.py` (m2), FEATURE_SPEC "Floors" paragraph (NIT),
honest TN 1637/TN 1666 wording (M8, physics side).

Left for others (not done here):
* **M4 leakage is relative, not physical.** `f_leak_factor` multiplies each house's own leakage;
  the same factor means different real houses. Option: give every row an absolute ACH50
  (`prj_tools.ach50` of its variant × leak factor) and let the app estimate ACH50. Needs a decision.
* **M7 house-level features act as a house ID** (`f_house_n_rooms` has 6 values). Model side:
  ablation or normalised versions.
* **M6 no untouched test house.** The AH-* (attached) and apartment `.prj` files from the same NIST
  release are not in `data/houses/`. Getting them is the strongest validation step left.
* **M4 floors/scan conventions, M3 garage outline, B1-B3**: app thread.
* m1: `co-app/` is still not a git repository.
* The central plume's exhaust direction has almost no effect (finding 6); only the cautious set
  has a real jet. Unresolved; a model trained on the central labels will not reward pointing the
  exhaust away, which is conservative, but the app should not claim the direction matters much.

## 8. What remains unvalidated

* **No field measurements.** Both NIST studies are computer simulations (TN 1637: CFD0, isothermal
  RANS, no hot exhaust; TN 1666: FDS large-eddy simulation with the hot exhaust jet). NIST itself
  says experiments are needed. Our plume is a fit to those simulations, not to measured CO.
* The two NIST studies disagree with each other up to ~20× a few metres out; no single smooth
  formula matches both. The central and cautious labels bracket some of this, not all of it.
* Oblique wind (30° off the window) is over-predicted 16-150× vs TN 1637 (central constants; excluded from the fit;
  conservative). The TN 1637 warm-day case (window turns into an outflow) is not reproduced.
* The indoor-temperature rule is an assumption about outages, not data.
* Steady wind for 8 hours, all interior doors open, HVAC off, 1 kg/h (results scale linearly).
* Six NIST house plans (plus stretched variants); every variant keeps its house's room layout.

## 9. Honest wording for judges

> "The indoor half of our physics is NIST's own CONTAM program running NIST's own house models; we
> checked that it conserves CO mass and gives the same answer at any time step. The outdoor half is
> a simple plume formula. We fitted one set of its constants to NIST Technical Note 1637 (Wang &
> Emmerich 2009: a one-story house, simulated with CFD0, an isothermal RANS CFD code, plus CONTAM),
> where it matches within a typical factor of 1.2 on the cases we fitted. NIST's follow-up study,
> TN 1666 (Wang, Emmerich & Powell 2010: two-story houses, simulated with FDS including the hot
> exhaust jet), found much more CO 9-11 m away in moderate wind; our first constants are 10-20×
> lower there. So we fitted a second, 'cautious' set to TN 1666 and train on both, using the higher
> of the two for warnings. Neither NIST study was checked against real outdoor measurements, so our
> numbers are model estimates for a 1 kg/h generator in steady wind over 8 hours, not measurements.
> A battery CO alarm inside the house is still essential."

Do not say "validated against NIST" without "in-sample for TN 1637"; do not say TN 1637 used FDS;
do not call any distance or room safe.
