# GenSpot per-room model: feature specification

This file defines every input ("feature") of the per-room CO model. The Swift app must compute
**exactly** the same numbers, in the same order, before it calls the Core ML model.
The reference code is `pipeline/features.py`, in the function `case_features()`. It uses only
loops, `sqrt`, `sin`, `cos` and `atan2`, so it can be ported to Swift line by line.

## Changes in v5 (round 5, 18 Dec 2026: walls shared with a neighbour) - read this first

**Status: NOT SHIPPED (round 5 result).** The shipped model is still 3.0 (30 features, v4 rules). The v5 rules below are
what the round-5 model (`model/validation/round5/`, record model in `candidate_5.0_NOT_SHIPPED/`, 31 features) was trained
and tested with. It did not pass the pre-registered development criteria, so nothing here needs porting now; the spec is
kept exact so a later model can use it. For a detached house (no wall marked shared) every v5 feature is **identical** to v4 (checked on the whole
v4 training table: 1,152,807 rows, max difference 0.0), so existing parity tests stay valid.

**Why.** In NIST's attached houses (townhouses AH-*) the side walls between units have **no air paths** in CONTAM
(NIST TN 2329: *"no leakage paths in the sidewalls between the adjoining units ... the outdoor environment only
interacts with the front and back walls"*). The app counted them as outside walls, so a townhouse looked like a
house with outside walls on all sides; training on townhouses then taught "same features, less CO" and pulled
detached-house predictions down (round 4).

**1. New input: a per-wall "shared" flag.** `HouseModel.Wall` gets `isShared: Bool` (default `false`). The user
marks an outside wall as "shared with a neighbour"; it keeps `isExterior = true` and gets `isShared = true`
(the parity file writes shared walls exactly like that). Anything else about the house is unchanged.

**2. A shared wall is NOT an outside wall - everywhere.** In `RoomFeatures.extWallPieces` use only walls with
`isExterior && !isShared` (Python: `ios/parity/make_parity_cases.ext_wall_pieces`, training:
`features.building_ext_walls(rooms, shared=False)` -> `features.app_ext_walls`). Because every wall-based number is
built from these pieces, this one filter changes, with no other code change:
* `f_room_ext_wall_len_m`, `f_house_ext_wall_len_m` (no shared length);
* `f_gen_dist_room_m` (distance to the nearest NON-shared outside wall piece; a room with none uses the distance to
  its rectangle, as before);
* `f_room_faces_gen`, `f_room_wind_into_wall` (best non-shared wall; -1 if the room has none, as before);
* the wall **sample points** of the plume features (no sample on a shared wall), so `f_plume_room_*`,
  `f_plume_house_mean/windward/max_ppm` only see outside walls and open windows.
NOT changed: the building outline `house_rect` (still the bounding box of ALL walls, rooms and garages, shared walls
included), so `f_gen_dist_house_m`, the plume's house box, the roof point and the 20 ft / 3 ft distances are the same.
Open windows/doors are unchanged (an opening should never sit on a shared wall; the app may refuse one there).

**3. New feature (only if the model's `feature_order.json` lists it):**
`f_house_shared_wall_len_m` (m) = sum over the visible rooms of the lengths of the SHARED wall pieces along each
room's rectangle edges, found with exactly the `extWallPieces` rule (same constants: both ends within 0.3 m of the
edge line, |cos| >= 0.9, pieces > 0.05 m, overlaps joined) applied to the walls with `isShared == true`. 0 for a
house with no shared wall. Like `f_house_ext_wall_len_m` it is a per-room sum, so a shared wall seen by two rooms (or
by rooms on two floors along the same line) counts twice. The training table also carries
`f_room_shared_wall_len_m` (this room's share) for analysis; no model uses it.

**4. Training data (how party walls were found).** `features.party_sides(house)`: an outline side (N/E/S/W) is
shared if no CONTAM envelope flow path faces that way on that side's line (within 0.5 m). AH-A_(1), AH-A_(2),
AH-B_(1), AH-B_(2), AH-C_(1): E and W; AH-C_(2): N and S; detached houses: none. `features.mark_shared` then flags
every room's sketch outside-wall piece that lies on a shared side (same facing, both ends within 0.3 m of the line),
in the variant's frame. Tables: `features.py --v5` (= `--v4` + shared walls + the two shared columns).

**5. Townhouse generator placement.** A generator cannot stand inside the neighbour's unit, so the round-5
townhouse sweep (`sweep.py --v4 --open-sides-only`) puts it only in front of / behind the unit: the side and the
position along it (uniform over the unit's width) come from the angle column, the distance (0.9-20 m, log) is
straight out from that side of the outline. **App:** for a house with shared walls, a generator spot beside a
shared wall (inside the neighbour's footprint) is not a valid spot; the model was not trained there.

**6. Known gap (same kind as v4, documented, not fixed):** in the NIST AH files the stair zone spans two levels
(a CONTAM phantom zone), so an open window on its upper part sits at the upper floor's height in CONTAM (and in the
training features), while the app puts every opening at its room's `floorZ + sill + half the open height`. In the
v5 parity cases this is the only app-vs-training difference (window plume features of stair rooms, AH cases only).
15 % of the open windows in the AH training cases are such stair windows; DH-B_(1) has 839 of 83,500 in v4.

## Changes in v4 (round 3, 15 Dec 2026) - read this first

**Why.** The v3 model ran in the app on the Mac and could never say "Lower": many real inputs were
outside the training ranges. `f_house_n_rooms` was trained on 7-15 rooms only (the demo house has 5;
RoomPlan merges closets, halls and baths or gives one "Scanned space"), house volume started at
155 m³, outside wall at 32 m, wind at 0.1 m/s, and at most 3 windows/doors were open. v4 fixes this
in the DATA, so the model is trained and validated there.

**Files.** `data/features/rooms_v4.parquet` (1,152,807 rows) + `rooms_v4.json`, built from
`data/sweep/sweep_v4.parquet` (50,000 CONTAM runs, central + cautious labels, same plume constants
and label physics as v3). **The 30 feature names, their order and `case_features()` are unchanged:
`RoomFeatures.swift` and `PlumeModel.swift` need NO change for v4.** Retrain the model on v4 and
take the out-of-range limits from `rooms_v4.json` (see 6). The test file is the regenerated
`model/parity_cases.json` (v4; the v3 one is kept as `model/parity_cases_v3.json`).

**1. Training now finds every room's outside walls the APP's way.** Up to v3 each room got its
outside walls from NIST's sketch. The app cannot know those: it gives a room every piece of an
exterior wall (`isExterior`) that runs along one of the 4 edges of its rectangle
(`RoomFeatures.extWallPieces`). v4 uses exactly that rule for every row (`features.app_ext_walls`,
same constants: both wall ends within 0.3 m of the edge line, |cos| ≥ 0.9, pieces > 0.05 m,
overlaps joined), applied to the building's exterior walls (`features.building_ext_walls`: every
room's sketch walls, all floors, each once - the same list `make_parity_cases.py` puts in
`HouseModel.walls`). So the features the model is trained on are the ones the app computes: in
`parity_cases.json` the app path and the training path now agree to 3.5e-5 (window heights are
stored to the mm in the sweep), where v3 had big gaps in ~2 % of rooms.
What changes against v3 (same rooms): an L-shaped room's box also collects neighbours' outside
walls that lie on its box edges (e.g. DH-B_(1) living room 12.2 → 20.7 m), and because the rule
does not know floors, a room can pick up the outside wall of the floor below on the same line
(DH-C_(1) upstairs bathroom_2 gets the basement's west wall). `f_room_ext_wall_len_m` changes in
18 % of rooms; `f_house_ext_wall_len_m` (now a sum that can count a wall twice) and the house-mean
plume features change a little in every row. **Known flaw, same in app and training:** the wall
rule is floor-blind. Fixing it needs a floor per wall in `HouseModel` (ScanConverter knows each
wall's bottom height) and a retrain; until then keep app and training identical, as now.

**2. Room-merge augmentation (training side only; no CONTAM runs).** Every case appears in up to
4 versions of its room list, column `merge_id`:
* `merge_id 0` (`merge_kind "none"`): the CONTAM rooms as they are (533,331 rows).
* `merge_id 1, 2` (`"partial"`): pick a target number of rooms t, uniformly from (number of
  connected same-floor groups) to (rooms - 1); then merge a random pair of NEIGHBOURING groups,
  again and again, until t are left. Neighbours = two rooms on the same level whose sketch cells
  are separated by a single wall cell along at least 0.5 m (`prj_tools.room_adjacency`). Rooms on
  different floors never merge here.
* `merge_id 3`: one-storey house → `"whole"` (one room); two or three storeys → half `"whole"`, half
  `"per_floor"` (every neighbour merged: one room per floor).
* A version identical to an earlier one is dropped (190,204 room lists, 3.8 per case). The merges
  are random but repeatable: `random.Random(4004 * 1000003 + case_id)` (`features.room_versions`).

A merged room is what ScanConverter makes of a merged region (the box around its floor squares,
snapped to the wall lines):
* `rect` = the bounding box of the members' rectangles. For an L-shaped group the box is bigger
  than the floor, and boxes can overlap other rooms - exactly as in the app.
* `floor_z` = the lowest member's floor; `ceiling_h` = (highest member floor_z + ceiling_h) -
  floor_z. A same-floor merge keeps its floor and height; a whole-house room of a two-storey
  house is one room from the lowest floor to the top ceiling. **App:** if a scan of a house with
  several storeys gives a single room, give it `floorZ` = lowest floor and `ceilingHeight` = the
  full height of the living space (ScanConverter's 2.0-5.0 m clamp covers two storeys).
* outside walls = `app_ext_walls(rect, building walls)` (rule 1). `is_bedroom` = any member is a
  bedroom; `room_name` = member names joined with "+".
* open windows/doors go to the merged room that contains their room. Their height is moved onto
  the merged room's floor, `z = floor_z(merged) + (z - floor_z(own room))`, because the app puts
  an opening at its room's `floorZ + sill + half the open height`.
* every house-level feature is recomputed from the visible (merged) room list, as the app does:
  `f_house_n_rooms` = number of visible rooms, `f_house_volume_m3` = sum of the visible boxes'
  volumes (can exceed the real volume when boxes overlap), `f_house_ext_wall_len_m`,
  `f_house_height_m`, and the house plume features over the visible rooms' wall samples. The
  building outline (incl. garage) does not change.

Labels of a merged room (all at 1 kg/h): `y_peak_ppm` = the highest member peak, `y_peak_ppm_cautious`
the same with the cautious labels; `y_mean_ppm(_cautious)` = Σ Vᵢ·meanᵢ / Σ Vᵢ with Vᵢ = the members'
CONTAM zone volumes (variant-scaled); `*_upper` = max(central, cautious) of the row, as in v3. So the
worst room of every case has exactly the same peak in every version (checked on all 190,204 room
lists: difference 0 for central, cautious and upper).

New columns after `indoor_c`: `merge_id`, `merge_kind`, `merge_level` ((n_true - n_visible) /
(n_true - 1): 0 = no merging, 1 = one room), `n_rooms_true`, `n_rooms_visible` (= `f_house_n_rooms`),
`n_members`. Room lists by number of visible rooms: 1: 37,427; 2: 16,784; 3: 15,041; 4: 11,914;
5: 11,576; 6: 11,877; 7-15: 85,585. **Validation:** every version of a case comes from ONE CONTAM run,
so keep all `merge_id`s of a case (and all variants of a house: `base_house`) in the same fold.
Merged rows are 54 % of the table; weight or subsample them if they should not dominate.
Not represented: ScanConverter DROPS floor pieces under 2.5 m² (closets); training never drops a room.

**3. Smaller houses, physically scaled.** The plan stretch is now 0.55-1.25× per direction (v3:
0.8-1.25), log-uniform, so houses go down to cottage / small-apartment size: house volume 67-2,206 m³
(1 % below 125 m³; 7,850 room lists below the old 155 m³ minimum), outside wall 16.9-186 m (12,080
room lists below the old 32 m). Two fixes keep the shrunken houses physical (`prj_tools.make_variant`):
* `scale_buffers`: the leaks between a room and the attic or crawlspace (ceilings, floors) now scale
  with plan area (sx·sy), and walls to the garage with the mean stretch × ceil_f. Before, only the
  outside walls scaled, so a 0.55 × 0.55 house kept its full-size ceiling leakage: blower-door ACH50
  (incl. ceiling) was 22-24 for the small DH-A_(1)/MH-A_(1) variants, now 11-12, i.e. it rises like
  1/size (surface/volume) as it should. Median CONTAM air change rate: 0.89 /h at sx·sy < 0.45,
  0.46 /h at > 1.25.
* `scale_heights`: the ceiling factor ceil_f (0.9-1.2) now also makes each storey with rooms
  taller in CONTAM (level heights, wall-leak heights; `prj_tools.scaled_levels`). Upstairs
  `f_room_floor_z_m` is now 2.19-2.93 m (v3: always 2.44; the app uses 2.7 m per storey), a basement
  -2.19 to -2.93 m. MH-A_(1)'s floor stays 0.91 m (its crawlspace keeps its height).
On the conditions v3 also covered (≤ 3 open, wind ≥ 0.1 m/s) the v4 sweep matches v3 within
sampling noise: median max-room peak v4 / v3 = 4.6 / 5.2 ppm for real-size houses and 4.6 / 4.9 ppm
for stretches in v3's 0.8-1.25 range (p90 108 / 113 and 102 / 113 ppm;
`pipeline/review/v4/compare_v3_v4.txt`).

**4. Wind from exactly 0 m/s.** The calm slice (15 % of cases) is now 0-0.5 m/s, and a fifth of it is
exactly 0 (1,500 cases). The plume formula floors the local wind at `u_min` = 0.3 m/s
(`u = max(u_min, 0.6·U)`), so every wind below 0.5 m/s gives the same outdoor plume; CONTAM gets zero
wind pressure and only the stack effect moves air (median 0.36 air changes per hour at 0 m/s,
lowest 0.002 when indoor ≈ outdoor temperature). All 1,500 runs completed.

**5. 0-6 open windows/doors** (v3: 0-3), P = 30/28/16/10/7/5/4 %, at distinct (room, wall) spots of
any floor (a room can get two on different walls), doors on ground-floor rooms only (20 %).
`f_house_open_win_area_m2` now reaches 6.3 m².

**6. Training ranges for the app's out-of-range check.** `rooms_v4.json` has `feature_ranges`
(observed min / p01 / p99 / max) and NEW `design_ranges`: the limits the sweep sampled over, or that
hold by definition. The observed min/max can sit a hair inside them (wind 9.999 instead of 10), so
**use `design_ranges` where given, else `feature_ranges` min/max**:
`f_gen_dist_house_m` 0.9-20, `f_gen_dist_room_m` ≥ 0.9, `f_gen_crosswind_room_m` ≥ 0,
`f_house_n_open_win` 0-6, `f_gen_dist_open_win_m` ≤ 50, `f_wind_speed_ms` 0-10, `f_temp_diff_c`
0-32, `f_leak_factor` 0.6-2.0, and the four cosines (`f_gen_downwind_room`, `f_exhaust_toward_room`,
`f_room_faces_gen`, `f_room_wind_into_wall`) -1 to 1 (clamp them, never refuse exactly 1.0). Main v4 ranges: `f_house_n_rooms` 1-15, `f_house_volume_m3`
66.9-2,206, `f_house_ext_wall_len_m` 16.9-186, `f_house_height_m` 2.19-5.85, `f_room_floor_z_m`
-2.93-2.93, `f_room_area_m2` 1.37-482, `f_room_ext_wall_len_m` 0-79.

**7. Coverage check** (`pipeline/check_sweep.py --coverage data/features/rooms_v4.json`, output in
`pipeline/review/v4/coverage_v4.txt`): the app's demo house (5 rooms, 15 × 9.8 m) over 96,000 room
situations (generator 0.9-20 m all round, wind 0-10 m/s, -10-35 °C, leak 0.7-1.8, 0/1/3/6 open):
**0 % out of range** (v3: 100 %, f_house_n_rooms). `model/parity_cases.json` (v4): 0 of 565 rooms.
`ios/parity/parity_cases.json`: only its deliberate edge cases (generator inside the garage, 30 m
away, 0.8 m from a wall). Still outside training, by design: generator closer than 0.9 m or farther
than 20 m from the outline, more than 6 open windows/doors, wind above 10 m/s, indoor colder than
outdoor, a living space lower than 2.19 m (`f_house_height_m`).

## Changes in v3 (round 2, 15 Dec 2026) - read this first

The training table is now `data/features/rooms_v3.parquet` (+ `rooms_v3.json`), built from
`data/sweep/sweep_v3.parquet`. **The 30 feature names and their order did not change**, but two
things the Swift app computes did, so a model trained on v3 is wrong with a round-1 app, and the
other way round. Change `RoomFeatures.swift`, `PlumeModel.swift` and the model together, then
check them against `model/parity_cases.json` (regenerated for v3).

**1. A new app input: indoor temperature.** In a power outage there is no air conditioning, so
"indoor is always 20 °C" was wrong (it reversed the stack effect on hot days).

* `f_temp_diff_c` (feature 17) is now **`indoor_c - outdoor_c`**. In v1/v2 it was `20 - outdoor_c`.
  Same name, same sign convention (positive = warmer inside, which drives the stack effect).
* If the user does not enter an indoor temperature, the app uses the middle of the range the
  training drew from (`features.indoor_temp_range` / `default_indoor_c`):
  * outdoor above 20 °C: indoor = outdoor + U(0, 4) → default `outdoor + 2`;
  * outdoor 20 °C or below: indoor = U(max(outdoor + 3, 10), 22) → default the middle of that
    (16 °C at 0 °C outside, 21.5 °C at 18 °C). Just below 20 °C, where outdoor + 3 > 22, the
    range is [22, outdoor + 3].
* Training covered indoor - outdoor from 0 to 32 °C. Indoor is never colder than outdoor in
  training; refuse (show "Warning", formerly "Can't tell") or clamp if the user enters that.
* CONTAM used this indoor temperature for every lived-in room; attic and crawlspace were at the
  outdoor temperature and the attached garage half way between.

**2. The plume formula behind features 23-30 changed** (`pipeline/plume.py`, `co_at_openings`).
Port these four changes into `PlumeModel.swift`, and replace the constants:

* **Fix A, windward build-up only downwind of the generator.** The wall build-up factor gets a
  gate: `c *= 1 + wall_gain · into^ang_pow · ww_decay · gate`, with
  `gate = max(0, along / r_h)` (1 if `r_h < 1e-6`). `along` is the opening's distance downwind of
  the plume start (`dx·w_x + dy·w_y`) and `r_h = sqrt(dx² + dy²)` (horizontal). Before, a
  generator behind the house put build-up on the upwind wall.
* **Fix B, the near-field "pool" cannot spread far upwind.** The pool term becomes the steady
  solution for a point source in a wind:
  `c_pool = q / (2π·k·r) · exp(-u · max(r_h - along, 0) / (2k))`, with `k = k_pool + k_pool_u·u`
  and `r` the 3-D distance + 0.3 m as before. Straight downwind the factor is 1; upwind it dies
  away over about `2k/u`.
* **Exhaust jet limit only toward the house.** The plume start moves `jl` metres along the
  exhaust direction, where (see `plume.jet_shift`): take the nearest point P of `house_rect` to
  the generator and its distance `d_out`. If `d_out = 0`, `jl = 0`. Let
  `toward = (e · (P - gen)) / d_out`. If `toward <= 0`, `jl = jet_len`; otherwise
  `jl = min(jet_len, 0.5 · d_out / toward)`. (Round 1 capped it at half the distance even when the
  exhaust pointed away from the house.)
* **Briggs plume rise (optional, 0 in the app).** In the Gaussian term the release height becomes
  `hx = h_eff + 1.6 · buoy_f13 · along^(2/3) / u` in both the direct and the reflected exponent.
  `buoy_f13 = 0` in the central constants, so `hx = h_eff`; it is only non-zero in the cautious
  constants, which the app does not use.
* **New central constants** (`plume.DEFAULTS`, also in `validation/plume_params_central.json`):
  `jet_len 0.3066, k_pool 0.0104, k_pool_u 1.8535, wall_gain 29.4204, ww_frac 0.4424,
  sigz_a 0.0873`; unchanged: `u_min 0.3, u_frac 0.6, sig0 0.5, sigth_a 0.20, sigth_b 0.40,
  h_eff 0.6, ang_pow 2, shield 0.15, cavity 0.25, lw_cav 45, lw_pow 8, ww_pow 4`, `buoy_f13 0`.
  `jet_len` and `k_pool` ended on the lower limits of the fit (0.3 m and 0.01 m²/s): TN 1637
  hardly constrains them. They are honest fit results, not tuned to look nice.
* Feature ppm still uses the fixed scale `ppm = mg/m³ / 1.145` (a unit scale for model inputs
  only; the labels use a temperature-aware conversion, see below).

**3. Labels.** The table has three label pairs (all ppm, mole fraction, at 1 kg/h):

| Columns | Plume constants | Meaning |
|---|---|---|
| `y_peak_ppm`, `y_mean_ppm` | central (`plume.DEFAULTS`, fitted to NIST TN 1637) | best estimate |
| `y_peak_ppm_cautious`, `y_mean_ppm_cautious` | cautious (`plume.CAUTIOUS`, fitted to NIST TN 1666, TN 1637 as a soft floor) | the other NIST study's behaviour |
| `y_peak_ppm_upper`, `y_mean_ppm_upper` | max of the two, room by room | upper estimate |

The cautious plume is narrower and carries CO further downwind, but its long exhaust jet and
plume rise put **less** CO on the house close in. So the cautious label is **not** higher in
every row (see `pipeline/review/ROUND2_CHANGES.md`). For a warning, use `*_upper`. The
**features** always use the central plume: the app ports one formula with one set of constants.

**4. Other physics behind the labels (no app change needed).** Labels are now mole-fraction ppm
(CONTAM's kg/kg × 28.965/28.010 × 10⁶), and the outdoor plume (mg/m³) is turned into kg/kg with
the air density at the outdoor temperature (before: fixed 20 °C density and the 25 °C factor
1.145, which was 13 % high at -10 °C). House DH-B_(1)'s exterior-wall leakage was scaled by
0.0329 into the range of the other NIST houses (ACH50 2.6 straight to outdoors, was about 30×
too leaky). Mirror and rotation variants were dropped (exact symmetries); stretch, ceiling
height, per-wall leakage and open windows/doors are kept, so `variant` tags look like
`m0_r0_sx1.07_sy0.91_c1.12`.

**5. New columns** after the targets: `temp_c` (outdoor) and `indoor_c`, for analysis only (the
model sees their difference). `rooms_v3.json` also lists each feature's training range
(`feature_ranges`) for the app's out-of-range check (senior review M4).

## What one row is

One row describes **one room in one situation**. A situation is a generator spot and exhaust
direction, the weather, how leaky the house is, and which windows are open. The model predicts
two numbers for that room:

| Target | Unit | Meaning |
|---|---|---|
| `y_peak_ppm` | ppm | highest CO in the room during 8 hours of running |
| `y_mean_ppm` | ppm | average CO in the room over those 8 hours |

The targets are for **1 kg/h of CO**. CONTAM is linear in the emission rate, so the app
multiplies the prediction by the generator's kg/h (`GeneratorType.coKgPerHour`).

The model is per room, and it never sees which NIST house a row came from. That is what lets it
work on a house it has never seen, such as the student's own scanned house.

## Table layout (`data/features/rooms_<name>.parquet`)

The columns come in this order:

1. `case_id`, `house_name`, `room_name`, `is_bedroom`, `distance_m`, `q_kg_h`. These identify the
   row and are **not** model inputs. `distance_m` is the distance the sweep used when it placed the
   generator, measured to the building outline. It equals `f_gen_dist_house_m`. Use the `f_`
   column as the model input.
2. The 30 `f_*` features listed below, in the same order as in `rooms_<name>.json`.
3. `y_peak_ppm`, `y_mean_ppm`; in v3 also `y_peak_ppm_cautious`, `y_mean_ppm_cautious`,
   `y_peak_ppm_upper`, `y_mean_ppm_upper` (see "Changes in v3"). In v4 a merged room's labels
   are the max peak / volume-weighted mean of its member rooms (see "Changes in v4").
4. `base_house` and `variant` (and in v3 `temp_c`, `indoor_c`, for analysis only). `base_house` names the NIST house that a row (and its variants)
   came from. For leave-one-house-out testing, hold out every row with the same `base_house`
   together. `variant` is a tag such as `m1_r2_sx1.07_sy0.91_c1.12`: mirrored, rotated 2x90°,
   stretched, ceiling factor. Rows tagged `orig` came from sweep_001, which has no variants.
   v3 has no mirror/rotation, so its tags start `m0_r0_`.
5. v4 only: `merge_id`, `merge_kind`, `merge_level`, `n_rooms_true`, `n_rooms_visible`, `n_members`
   (which version of the room list a row belongs to; see "Changes in v4").

## Coordinates and conventions

* Positions are in metres in the house's plan. **x points east, y points north.** On the app's
  screen y points down (south), so the app uses `y_north = -y_screen`.
* Directions are compass degrees, clockwise from north.
* The wind direction is where the wind comes **from**. Its unit travel vector is
  `w = (sin(from+180°), cos(from+180°))`.
* The exhaust direction is where the exhaust points. Its unit vector is
  `e = (sin(exh), cos(exh))`. The app stores `exhaustAngle` in radians in screen coordinates
  (0 = +x, π/2 = down the screen), so it converts with
  `exh_deg = (90 + exhaustAngle*180/π) mod 360` (screen +x = east = 90°, screen down = south = 180°).
* Indoor temperature: an input since v3 (`indoorTempC`). If the user gives none, use
  `default_indoor_c(outdoor)` (see "Changes in v3"). In v1/v2 it was fixed at 20 °C.

### Room geometry the app must provide

For each room:

* `rect`: an axis-aligned rectangle (x0, x1, y0, y1), measured to the wall centre lines.
* `floor_z`: the floor height above the ground, in m. Use 0 for a one-storey scan.
* `ceiling_h`: the room height, in m. Use 2.44 if it is unknown.
* `ext_walls`: the room's **exterior wall pieces**. Each piece is a straight segment (x0, y0)-(x1, y1)
  with `azm`, the compass direction it faces outward (0 = N, 90 = E, 180 = S, 270 = W), and `len`
  in m. The app finds them as the parts of `HouseModel.walls` that have `isExterior == true` and
  lie along the room rectangle's edges (within about 0.3 m). Each piece's `azm` comes from the
  outward normal of that wall. If a room has no exterior wall, its list is empty.

**Closed windows and doors are NOT separate openings.** CONTAM spreads a house's leakage
evenly over each exterior wall, so a closed window counts as part of its wall. The only openings
that count are the **open** ones (see below).

### Open windows and doors

For each opening the user marks as open:

* `x, y`: the centre position in plan (`Opening.position`).
* `z`: the centre height above the ground, = room `floor_z` + centre height. In training, windows
  had their centre at 1.2 m and doors at 1.0 m. In the app, use the sill height plus half the
  open height.
* `azm`: the compass direction of the outward normal (from `outwardNormal`).
* `area`: the open area in m². For a window this is width × how far it is opened. For a door it
  is width × 2.0 m × the fraction it is open. Training covered windows of 0.04–0.72 m² and
  doors of 0.36–1.8 m².
* `room`: which room it belongs to.

### Sample points (used by the physics features)

* **Wall samples.** Each exterior wall piece of length L is cut into `n = max(1, ceil(L / 1.0 m))`
  equal parts. A sample point sits at the centre of each part, at height
  `z = max(floor_z + 1.2, 0.3)`. Its facing is the wall's `azm` and its weight is `L/n` (metres
  of wall).
* **Window samples.** There is one point per open window or door, at (x, y, z, azm) as above.
* **Roof point.** One extra point at the centre of the house rectangle, with height
  `house_height + 1.22` and facing 0. It is there only because `plume.co_at_openings` takes the
  house's height from the highest point it is given. Its value is thrown away.
* **One call per situation.** Call `plume.co_at_openings(points, gen, wind_speed, wind_from, q=1.0,
  params=nil, bbox=house_rect)` once with all the points. Convert each result to ppm with
  `ppm = mg/m³ / 1.145`.
* `house_rect` is the bounding box of the whole **building**, including an attached garage.
  The wind flows around the whole building, and the CONTAM runs used this same outline. If the
  user's garage is attached, the app must include it in the outline, either by scanning it as a
  non-living "room" or by letting the user draw it. It must **not** be included in the room list.
  Leaving out an attached garage moved the plume numbers by more than 2× in 19 % of rooms
  (tested on sweep_001). With the full outline, only 2 % of rooms differ by more than 2×.
* `into_k = -(sin(azm_k)·w_x + cos(azm_k)·w_y)` is how squarely the wind blows into the wall
  at point k: +1 when it blows straight at the wall, -1 when the wall faces downwind.
* The windward weight of a wall sample is `ww_k = weight_k · max(0.05, into_k)`.

## The 30 features

Below, "room centre" means the centre of `rect`. `v` is the vector from the generator to the room
centre, and `|v|` is its length.

| # | Name | Unit | How it is computed |
|---|---|---|---|
| 1 | `f_gen_dist_house_m` | m | Distance from the generator to `house_rect`, the building outline including the garage (0 if inside). |
| 2 | `f_gen_dist_room_m` | m | Shortest distance from the generator to any of the room's exterior wall segments (point-to-segment distance). If the room has no exterior wall, the distance to the room rectangle. |
| 3 | `f_gen_downwind_room` | – (-1…1) | `(v·w)/|v|`: +1 if the room is straight downwind of the generator, -1 if straight upwind. 0 if `|v|≈0`. |
| 4 | `f_gen_crosswind_room_m` | m | `|−v_x·w_y + v_y·w_x|`: how far the room centre sits to the side of the wind line through the generator. |
| 5 | `f_exhaust_toward_room` | – (-1…1) | `(v·e)/|v|`: +1 if the exhaust points straight at the room. |
| 6 | `f_room_area_m2` | m² | Width × depth of `rect`. An L-shaped room's rectangle overestimates its area, and does so the same way in training. |
| 7 | `f_room_volume_m3` | m³ | `f_room_area_m2 × ceiling_h`. |
| 8 | `f_room_floor_z_m` | m | The room's floor height above the ground (basement < 0). |
| 9 | `f_room_ext_wall_len_m` | m | Total length of the room's exterior wall pieces (0 for an interior room). |
| 10 | `f_room_faces_gen` | – (-1…1) | For each exterior wall piece, with outward normal n and midpoint m: `n·(gen−m)/|gen−m|`. The feature is the maximum over the pieces, where +1 means a wall looks straight at the generator. It is -1 if the room has no exterior wall. |
| 11 | `f_room_wind_into_wall` | – (-1…1) | The maximum over exterior wall pieces of `-(n·w)`, where +1 means the wind blows straight into one of the room's walls. It is -1 if the room has no exterior wall. |
| 12 | `f_room_open_win_area_m2` | m² | Total open area of the open windows and doors in **this** room. |
| 13 | `f_house_n_open_win` | count | Number of open windows and doors in the whole house. |
| 14 | `f_house_open_win_area_m2` | m² | Their total open area. |
| 15 | `f_gen_dist_open_win_m` | m | Distance from the generator to the nearest open window or door anywhere in the house. It is 50 if none is open, and is capped at 50. |
| 16 | `f_wind_speed_ms` | m/s | Wind speed at 10 m height (weather report). |
| 17 | `f_temp_diff_c` | °C | `indoor − outdoor temperature` (v3; it was `20 − outdoor` in v1/v2). Positive means it is colder outside, which drives the stack effect. Trained on 0 to 32. |
| 18 | `f_leak_factor` | – | Leakiness from the year built (`YearBuilt.leakFactor`, 0.7–1.8; trained on 0.6–2.0). |
| 19 | `f_house_volume_m3` | m³ | Sum of `f_room_volume_m3` over all rooms. |
| 20 | `f_house_n_rooms` | count | Number of rooms in the room list (occupied rooms only: no garage, attic or crawlspace). A merged room counts once (v4: trained on 1-15). |
| 21 | `f_house_height_m` | m | The maximum over rooms of `floor_z + ceiling_h`, which is the top of the living space. |
| 22 | `f_house_ext_wall_len_m` | m | Sum of `f_room_ext_wall_len_m` over all rooms (all floors). |
| 23 | `f_plume_room_max_ppm` | ppm | The highest plume CO among this room's wall samples and open-window samples. It is 0 if the room has neither. |
| 24 | `f_plume_room_mean_ppm` | ppm | The wall-length-weighted mean plume CO over this room's wall samples, `Σ ppm·weight / Σ weight`. It is 0 if the room has none. |
| 25 | `f_plume_room_windward_ppm` | ppm | The same mean but weighted with `ww` (windward walls count more), `Σ ppm·ww / Σ ww`. It is 0 if the room has no wall samples. |
| 26 | `f_plume_room_win_ppm` | ppm | The highest plume CO at this room's open windows and doors. It is 0 if none is open. |
| 27 | `f_plume_house_max_ppm` | ppm | The highest plume CO over every sample in the house (walls and open windows). |
| 28 | `f_plume_house_mean_ppm` | ppm | The wall-length-weighted mean over every wall sample in the house. |
| 29 | `f_plume_house_windward_ppm` | ppm | The `ww`-weighted mean over every wall sample in the house. |
| 30 | `f_plume_openwin_flux` | m²·ppm | `Σ area × ppm` over all open windows and doors in the house: a rough "how much CO can blow in through open windows". |
| (31) | `f_house_shared_wall_len_m` | m | v5 only, used only by a model whose feature_order.json lists it (round-5 record model; not 3.0): sum over rooms of the pieces of walls marked shared (isShared) along the room edges, same rule as the exterior pieces. 0 for a detached house. |

All plume values are at 1 kg/h and use `plume.DEFAULTS`, the constants in `plume.py`. If those
constants change, rebuild the feature tables and retrain. Features 23–30 come from the plume
formula, so the Swift port of `plume.co_at_openings` has to match the Python version. The test is
`model/parity_cases.json` (made by `pipeline/make_parity_cases.py`): it has the app-form inputs,
the plume values at sample points and every feature of every room; Swift should agree to about
1e-6.

## How the training data relates to the app (be honest with judges)

* **What CONTAM knows that the features do not.** CONTAM knows exactly where each leak path is
  and how big it is, which interior doors are open, the attic, the garage and the crawlspace. The
  features cannot see any of this. In the v2 sweep the leakage of every exterior wall was also
  multiplied by a random factor (0.5–2), so the model is trained to cope with not knowing where
  the cracks are.
* **Where CONTAM samples the outdoor CO.** In the NIST files each wall's leak sits at one sketch
  icon, usually near one **end** of the wall, at three heights. The features instead sample the
  whole wall at 1.2 m. On sweep_001, the plume CO at the icons and the feature's wall average
  agree to within 2× for 98 % of rooms (median ratio 1.01). The remaining differences happen when
  the generator is close to a long wall.
* **Floors.** `HouseModel` rooms have `floorZ`. Training puts the ground floor at 0, upstairs at
  its real height and a basement below 0 (DH-C_(1): −2.44 m); the manufactured home MH-A_(1) has
  every room at 0.9 m. The app must use the same convention (ground floor = 0), not "lowest
  scanned storey = 0" (senior review M4).
* **House DH-B_(1)** has outside walls about 30× leakier than the other five NIST files
  in the source file (probably an error). Up to v2 it was used as is (about 6.5 air changes per
  hour). In v3 its exterior-wall leakage is scaled by 0.0329 into the other houses' range
  (`prj_tools.LEAK_CORRECTIONS`).
* **v4 augmentation.** Plans stretched 0.55-1.25× per direction with attic/crawlspace/garage leaks
  and storey heights scaled to match, and every case also as merged-room versions (rooms that share
  a wall merged, down to one room per floor or one room for the house). Room walls are found with the
  app's own rule (`app_ext_walls`). See "Changes in v4".
* **Augmentation.** Mirror and rotation variants are exact symmetries. They were tested: the room
  CO and every feature match to about 1e-13, so they add no new information, and v3 drops them.
  Stretching (0.8–1.25× per direction), ceiling height (0.9–1.2×) and per-wall leakage give
  genuinely different numbers, but every variant still has the same room layout and connections
  as its NIST house.
