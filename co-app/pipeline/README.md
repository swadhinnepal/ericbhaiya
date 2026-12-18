# Generator CO physics pipeline

Takes a generator spot and the weather, and works out how much carbon monoxide (CO) ends up in each room of a real house over 8 hours. Thousands of these runs become the training data for the app's fast "surrogate" model.

**How one run works:** `plume.py` estimates the CO in the outdoor air next to every crack, vent, door and open window of the house. NIST's CONTAM program (ContamX) then moves that air through the house room by room, every 5 minutes for 8 hours. The results are scaled to 1 kg/h of CO. CONTAM is linear, so for any other generator you multiply by its kg/h.

**Round 5 (v5, 18 Dec 2026) - shared (party) walls, townhouses.** NIST's attached houses (AH-*, `model/validation/frozen_house/houses/`) are interior townhouse units: the side walls to the neighbours have no air paths in CONTAM (TN 2329). v5 lets the app mark a wall as shared (`HouseModel` wall `isShared`); a shared wall is not an outside wall in any feature. Training side: `features.party_sides` (outline sides with no CONTAM envelope path), `features.mark_shared`, `features.py --v5` / `build_table(..., shared_walls=True)` (adds `f_house_shared_wall_len_m`, `f_room_shared_wall_len_m`). Detached houses: v5 == v4 exactly (whole rooms_v4 table checked). Townhouse sweep: `sweep.py --v4 --open-sides-only` puts the generator only in front of / behind a unit with party walls (`sweep.open_side_gen_xy`). Parity cases: `make_parity_cases.py --v5 --out <file> [--feature-order <feature_order.json>]` (adds 24 AH-A/AH-C townhouse cases with `isShared` walls; default run is unchanged v4). Details: `../model/FEATURE_SPEC.md` "Changes in v5"; results: `../model/validation/round5/`. Without `--v5` / `--open-sides-only` every script behaves exactly as before (v4 parity regenerated identically).

**Round 3 (v4, 15 Dec 2026)** - the v3 model could never say "Lower" in the app because real inputs fell outside the training ranges (5-room houses, small scanned spaces, 0 m/s wind, more than 3 open windows). v4 fixes this in the data: houses stretched down to 0.55x (with attic/crawlspace/garage leaks and storey heights scaled to match), wind from exactly 0 m/s, 0-6 open windows/doors, and a **room-merge augmentation** that shows every case also with neighbouring rooms merged (down to one room per floor or one room for the house), the way an Apple RoomPlan scan can show them. Room walls are now found with the app's own rule in training too. Details and numbers: `../model/FEATURE_SPEC.md` "Changes in v4"; check outputs in `review/v4/`. Plume constants and label physics are unchanged from v3.

**Round 2 (v3, 15 Dec 2026)** - what changed and why is in `review/ROUND2_CHANGES.md`. In short: two plume fixes from the physics review (no wall build-up upwind of the generator; the near-field pool cannot spread far upwind), constants re-fitted, a second **cautious** set of plume constants fitted to NIST TN 1666 (run as a second CO tracer in the same CONTAM run, so both label sets see the same airflows), indoor temperature as an input, house DH-B_(1)'s leakage corrected, and ppm computed as a true mole fraction.

## Files
| File | What it does |
|---|---|
| `prj_tools.py` | Reads a NIST CONTAM house file (`../data/houses/*.prj`). It finds where every outside opening is, adds open windows if asked, and writes a run copy set up for CO: 8 h, HVAC off, wind and CO supplied by our script. `make_variant` makes the stretched house variants; `room_adjacency` (v4) finds which rooms share a wall. |
| `plume.py` | The outdoor CO formula. It has a near-field pool, a Gaussian plume, a windward-wall build-up and a leeward-cavity term. Two sets of constants: `DEFAULTS` ("central", fitted to NIST TN 1637; the app's features use only these) and `CAUTIOUS` (fitted to NIST TN 1666; second set of training labels). The comments above them say how they were fitted. |
| `run_contam.py` | `run_case(case)` does one complete run and returns the peak and 8-h mean ppm for every room, the whole-house air changes per hour and the flow through each window. `python run_contam.py <house.prj>` runs a demo case. |
| `tune_plume.py` | Fits the plume constants. `--fit-central` matches NIST TN 1637; `--fit-cautious` matches NIST TN 1666 with TN 1637 as a soft floor. Writes `../validation/plume_params_central.json` / `plume_params_cautious.json` and `tn1637_fit_v3.json`. `--check` scores the current constants against both studies without fitting (`../validation/plume_v3_vs_nist.csv`, `.png`). |
| `sweep.py` | Runs a Latin-hypercube sweep on 4 cores. Each run gets its own ContamX and temp folder. It writes `../data/sweep/<name>.parquet` plus a manifest JSON with the seed, ranges, code hash and timing. |
| `check_sweep.py` | Sanity-checks a sweep file: failures, NaN or negative values, indoor CO above outdoor CO, and the trends with distance and wind. `--rooms` checks a feature table (v4: also that every merged version keeps the same worst room). `--coverage rooms_<name>.json` checks that the app's demo house and the parity cases fall inside the training ranges. `--probe N` moves only the generator distance in N situations to find any room whose CO goes up as the generator moves away. |
| `features.py` | Turns a sweep into the per-room training table `../data/features/rooms_<name>.parquet`, with one row per (case, room). It contains only numbers the phone can compute (see `../model/FEATURE_SPEC.md`). `case_features()` is the part that gets ported to Swift. `indoor_temp_range()` is the indoor-temperature rule used for training and for the app's default. v4 (`--v4`): `app_ext_walls()` finds room walls the app's way (= `RoomFeatures.extWallPieces`), and `merge_partitions()` / `visible_rooms()` / `room_versions()` add the merged-room versions of every case. |
| `make_parity_cases.py` | Writes `../model/parity_cases.json`: 48 situations on the NIST houses (v4: a quarter on small variants, wind down to 0, up to 6 open) plus 16 merged-room versions, in the app's own `HouseModel` form, with the plume values, every feature of every room and CONTAM's answer (central and cautious, per visible room), for testing the Swift port. |
| `review/round2/compare_v2_v3.py` | v2 → v3 comparison and the cautious-vs-central check in the TN 1666 regime (`compare_v2_v3.json`). |

## How to run
```bash
PY=/tmp/venv/bin/python            # needs contamxpy, numpy, pandas, pyarrow, matplotlib
cd /mnt/project-files/co-app/pipeline
$PY tune_plume.py --check          # how well do we match NIST right now? (~2 s)
$PY sweep.py --n 1000 --seed 1 --out sweep_001                         # ~4 s on 4 cores
$PY sweep.py --n 1000 --seed 1 --out sweep_robust_x2 --plume-scale 2   # robustness set
$PY check_sweep.py ../data/sweep/sweep_001.parquet
$PY features.py ../data/sweep/sweep_001.parquet --name 001                # per-room table (~1 s)

# round-3 (v4) training data: 50k cases (~10 min on 4 cores), then the per-room table with the
# room-merge augmentation (~1 min). Write to /tmp first, check, then copy to ../data/.
$PY sweep.py --v4 --n 500 --seed 44 --out smoke_v4 --features smoke_v4 --no-copy      # smoke test first
$PY sweep.py --v4 --n 50000 --seed 4 --out sweep_v4 --no-copy                          # -> /tmp/sweep_v4.parquet
$PY features.py /tmp/sweep_v4.parquet --name v4 --v4 --merge-variants 3 --no-copy      # -> /tmp/rooms_v4.parquet
$PY check_sweep.py /tmp/sweep_v4.parquet
$PY check_sweep.py --rooms /tmp/rooms_v4.parquet          # incl. merged worst room == unmerged worst room
$PY check_sweep.py --coverage /tmp/rooms_v4.json          # demo house + parity cases inside the ranges?
$PY make_parity_cases.py                                  # ../model/parity_cases.json (v4)

# round-2 training sweep: 50k cases, central + cautious labels, + per-room table (~4 min on 4 cores)
$PY sweep.py --v3 --n 500 --seed 33 --out smoke_v3 --features smoke_v3 --no-copy   # smoke test first
$PY sweep.py --v3 --n 50000 --seed 3 --out sweep_v3 --features v3
$PY check_sweep.py ../data/sweep/sweep_v3.parquet
$PY check_sweep.py --rooms ../data/features/rooms_v3.parquet
$PY check_sweep.py --probe 300
$PY review/round2/compare_v2_v3.py            # v2 -> v3 shift, cautious vs central
$PY make_parity_cases.py                      # ../model/parity_cases.json (a few seconds)
# (round 1: sweep.py --v2 --n 50000 --seed 2 --out sweep_v2 --features v2; today it would use the
#  round-2 physics, so it will not reproduce sweep_v2.parquet)
```

## v4 additions (`--v4`)
- **Stretch 0.55-1.25x** per direction (log). **`scale_buffers`**: the leaks between a room and the
  attic / crawlspace (ceilings, floors) scale with plan area, walls to the garage with the mean
  stretch x ceiling factor, so a shrunken house is not far too leaky through its full-size ceiling
  (blower-door ACH50 incl. ceiling at 0.55x: 11-12 instead of 22-24). **`scale_heights`**: the
  ceiling factor also makes each storey taller in CONTAM (upstairs floor 2.19-2.93 m).
- **Wind** calm slice 0-0.5 m/s with a fifth exactly 0 m/s (ContamX runs fine at 0; the plume
  floors the local wind at 0.3 m/s). **0-6 open windows/doors** at distinct (room, wall) spots.
- **Room merges** (table only, no extra CONTAM runs): `merge_id` 0 = CONTAM's rooms, 1-3 = random
  merges of rooms on the same floor that share a wall (partial, one room per floor, one room for
  the house). A merged room is the box around its members, its labels are the members' highest
  peak and volume-weighted mean, so the worst room of a case never changes. Keep all versions of
  a case in the same validation fold.
- **Walls the app's way**: every room's outside walls are found with the app's rule
  (`features.app_ext_walls`), so training features equal what the app computes.

## House variants (augmentation, `--v2` and `--v3`)
There are only 6 NIST houses, so every v2 case runs on a **variant** of one of them
(`prj_tools.make_variant`):
- **Mirrored and/or rotated by 90° steps.** These are exact symmetries. The wind and the generator
  direction are already random over 360°, so they add no new physics. They are used as a test:
  the same physical situation in a turned house gives the same room CO and the same features,
  to about 1e-13.
- **Stretched** 0.8–1.25× east-west and north-south. Room volumes scale with the floor area and
  each wall's leakage scales with its length.
- **Ceiling height** changed 0.9–1.2×.
- **Random leakage on each outside wall**: a factor of 0.5–2, from a log-normal with σ 0.35.
- **0–3 open windows or doors** of random size.
- 20 % of cases keep each house's real size and leakage.
- **v3 drops the mirror/rotation step** (it added no new physics) and adds the indoor temperature.

A variant is **not** a new house: it has the same rooms and the same connections. The column
`base_house` says which NIST house a case came from. Validation must hold out every variant of a
house together (leave-one-house-out on `base_house`).
If the venv is missing, rebuild it with `python3 -m venv /tmp/venv && /tmp/venv/bin/pip install cffi numpy pandas pyarrow matplotlib contamxpy`. ContamX prints a lot of callback noise. The scripts hide it in worker processes.

## Case inputs (`run_case`)
| Input | Meaning |
|---|---|
| `house` | Path to the house file. |
| `distance_m`, `angle_deg` | The generator is placed this far from the house outline, in this direction from the house centre. Use `gen_xy` to give an exact spot instead. |
| `exhaust` | `toward`, `away`, `side`, or a compass direction in degrees. |
| `wind_speed` (m/s), `wind_dir` | `wind_dir` is the direction the wind comes **from**. |
| `temp_c` | Outdoor temperature (°C). |
| `indoor_c` | Indoor temperature of the lived-in rooms (°C, default 20). Attic and crawlspace are at the outdoor temperature, an attached garage half way. The v3 sweep draws it from `features.indoor_temp_range`: outdoor > 20 °C: outdoor + U(0, 4); else U(max(outdoor + 3, 10), 22). |
| `leak_factor` | Multiplies the house's leakage. |
| `open_windows` | A list such as `[{"room": "living_room", "wall": 180, "area": 0.31}]` or `[{"path": 89, "area": 0.05}]`. |

## Things to know
- An **open window** is a new CONTAM two-way opening, 1 m wide and area/1 m tall. It sits at an existing wall-leak spot of that room, 1.2 m above the floor.
- **Validation:** see `../validation/` and `review/ROUND2_CHANGES.md`. TN 1637 used CFD0, an isothermal RANS CFD code (no hot exhaust); TN 1666 used FDS, a large-eddy CFD code with the hot exhaust jet. Neither was checked against real outdoor measurements. The central fit matches TN 1637 within a typical factor of 1.2 (rms log 0.19) on the cases it was **fitted to** (in-sample). It does **not** reproduce NIST's big drop for wind 30° off the window, or the warm-day case where NIST's window turned into an outflow (not fitted). Against TN 1666 (never fitted by the central constants) they are still about 10-22× too low at 9-11 m in 5-10 m/s wind (round 1: 15-40×); that is why the cautious labels exist.
- **House DH-B_(1)** has about 30× leakier outside walls than the other NIST files (0.0047 vs about 0.0002 m² per m²), which gave about 6.5 air changes per hour in round 1. That is probably a typo in the source file. Since round 2, `prj_tools.LEAK_CORRECTIONS` scales its `ext_wall` element by 0.0329, which puts its blower-door leakage (ACH50 2.6 direct, 4.6 including attic/crawlspace) inside the other five houses' range (1.6-3.1 / 2.6-8.7). `house_ach` is saved for every run.
