# Frozen-house test: pre-registration

Written **before any frozen-house prediction was made or looked at**: 2026-12-17 19:35 UTC
(file written to /tmp/frozen/out first, then copied here; the `date -u` stamp at the end is the time of writing).
Only a 120-case smoke sweep (pipeline run check: 0 failures) has been run on these houses; no model output on them has been computed.

## Houses (never used in any training, tuning, margin, range or rule decision)
Source: NIST CONTAM Case Study 20, "A Collection of Dwellings to Represent the U.S. Housing Stock: 2024 Update"
(Lima, Persily & Emmerich, NIST TN 2329, 2025), page https://www.nist.gov/el/beed/nist-multizone-modeling/case-studies/case-20
("CONTAM Projects [suit_of_homes_2024.zip]" -> https://www.nist.gov/document/suite-homes-2024 ->
302 -> https://www.nist.gov/system/files/documents/noindex/2025/09/29/suit_of_homes_2024.zip,
346,341 bytes, sha256 80f56be7907fe6baa8e64f9cf4e6b99db33c0595df9698d881d1d161c7526d16).

The zip holds 18 .prj files: the 6 training houses (DH-A_(1), DH-A_(2), DH-B_(1), DH-B_(2), DH-C_(1), MH-A_(1);
byte-identical to data/houses/, same sha256), 6 apartments (APT-3A/3B, multi-unit buildings: out of the app's scope,
not used) and **6 attached houses** - the only never-seen house designs in the release:

| house | sha256 | storeys (CONTAM levels) | party walls (sides without outside openings) |
|---|---|---|---|
| AH-A_(1)_23.prj | 266fc131c7288e86898319e7e0a901987d628475497a9493efb498c403e5d5a5 | garage, 1st floor, attic | E/W |
| AH-A_(2)_23.prj | a85019407665576d2ef8d375c93341f599b76979b92fcd6672c62cf41418921b | 1st, 2nd, attic | E/W |
| AH-B_(1)_23.prj | 85f29a21cd80f8b576bcba4a4342cdf429193d363ca6cf36d89905726bd72788 | garage, 1st, attic | E/W |
| AH-B_(2)_23.prj | 87bc81145b2066ff7a0ba0b6d38ba9b409a3efc5ac584bef7553aa62460beefa | garage, 1st, 2nd, attic | E/W |
| AH-C_(1)_23.prj | 3ea0fdc8e2daab282215fa0a2feced5092f47da976ca8e09d6a66400099af741 | 1st, 2nd, 3rd, attic | E/W |
| AH-C_(2)_23.prj | bd67f8e4b7a3a03ac450a17a583448341a27382a378eb272123258571f23ea1a | basement, 1st, 2nd, attic | N/S |

**There is no never-seen detached/manufactured house in the release**, so every frozen house is an attached
house (townhouse / row house unit). Results are therefore reported as "attached houses", not as a test of
detached homes. AH-x_(1)/(2) are sibling plans (3 design families A, B, C).

## Pipeline
Exact copy of pipeline/*.py (all 8 files byte-identical to /mnt/project-files/co-app/pipeline/, checked with cmp)
in /tmp/frozen/pipeline/, with ../data/houses/ = the 6 AH .prj files + the release's library files. **No code
change**: the AH files parse with the existing reader; NIST models the party walls with no flow paths (no
leakage to the neighbour), so CONTAM treats them as airtight and adiabatic, and the plume only reaches the
front/back openings. The app's feature code (features.app_ext_walls) sees every outline wall, party walls
included, as an exterior wall - this is what the app would compute from a scan, so it is kept.

## Sampling (identical to the v4 training sweep, only the house list and seed differ)
`sweep.py --v4 --n 60000 --seed 2329` (about 10,000 cases per house, the house is a Latin-hypercube column),
then `features.py --v4 --merge-variants 3` (merge_id 0 = CONTAM rooms, 1-3 = room merges as in v4).
v4 ranges: generator distance 0.9-20 m (log) from the openings' bounding box, any direction; wind 0-10 m/s
(calm slice 0-0.5 incl. exactly 0); temperatures -10..35 C outdoor, indoor from features.indoor_temp_range;
leak factor 0.6-1.8 (+ per-wall sigma); stretch 0.55-1.25 per direction, ceiling factor, scale_buffers,
scale_heights; 0-6 open windows/doors; exhaust toward/away/side/random. Central and cautious plume labels.
If the full run cannot finish by 21:00 UTC, the first completed subset by case_id is used (stated).

## Model and rule (shipped, frozen)
- model: model/genspot_xgb.json sha256 e52ba5b2c7b1b2498543f4cda3b6cf541a51a4f3ea2c573bfd581f31eae97cdc
  (source of model/GenSpotCO.mlmodel sha256 c7824f92eb9374095a5ee08fb32451dde44f9e743507caa1c747ded84ac615c0);
  model/feature_order.json sha256 42f89e68ba9218dd92db4d1a8d7a77ee3c68a202d05773e160d0f1312b0294bc;
  three_level_rule.md sha256 10279b9bd2229e69e41f3e82be2709fbb4ebc15f4bfc6ed98500b48b9bde45d1.
- prediction: xgboost Booster from genspot_xgb.json, the 30 features in feature_order.json order, cast to float32
  (as the app does); ppm per room = clip(10**out - 0.05, 0) x q.
- worst = max over the visible rooms of the spot.
- **RED** if d < 0.9144 m or worst >= 9 ppm.
- **GREEN** if not RED and d >= 6.1 m and worst x m9 < 9 and wind <= 10 m/s and no room of the spot has a feature
  outside the shipped feature_ranges on a block_lower side of range_policy (tolerance 1e-4 x (max - min)).
  m9 = decision.m9: 67.774 at 1 kg/h, 132.271 at 0.15 kg/h. (The app's "an opening leads outside / no opening
  unchecked" conditions are always met in the simulation.)
- **YELLOW** otherwise.
- d (primary) = f_gen_dist_house_m, the app's own distance to the building outline (incl. garage). Secondary:
  the sweep's distance_m (distance to the openings' bounding box, what the LOHO development tables used).
- Truth = worst room of y_peak_ppm_upper (max of central and cautious plume CONTAM peaks) x q, as in v4.
- q = 1 and 0.15 kg/h.

## Metrics (fixed in advance)
1. Confusion table truth band (<9, 9-70, >=70) x RED/YELLOW/GREEN, at 1 and 0.15 kg/h, merge_id 0 and all merges;
   pooled over the 6 houses and per house.
2. **Primary safety metric: number of truth >= 70 ppm spots called GREEN.** Also >= 9 ppm spots called GREEN.
3. Share of truth < 9 spots called GREEN (usefulness).
4. 20 ft rule (d >= 6.1 m = OK) on the same spots: >= 70 and >= 9 called OK, < 9 called OK.
5. Accuracy at 1 kg/h, merge_id 0, central label y_peak_ppm (what the model was trained on) and upper label:
   per room truth/prediction factor median and p90 (|log10| based), RMSE of log10(ppm+0.05), Spearman rank
   correlation; per spot (worst room) the same.
6. Share of spots (d >= 6.1 m, not RED) where the range policy blocks GREEN, and which features block.
7. Subsets: (a) all spots; (b) "front/back" spots = the generator lies between the two party-wall planes
   (realistic for a townhouse; spots beyond a party-wall plane would be on/inside the neighbour's lot and CONTAM
   gives that side no openings). Both are reported; neither is dropped.
8. Comparison with the LOHO development numbers (revalidation_dec17: >=70 ppm 97 % red / 3 % yellow / 0 green;
   0 of 9,305 green; ~17 % of <9 spots green).

Pass/fail statement fixed in advance: the safety claim holds on the frozen houses if **0 truth >= 70 ppm spots are
GREEN** at both generator sizes (merge_id 0 and all merges). Any >= 9 ppm GREEN is reported with its details.
**No change to the model, margins, ranges or rule after seeing the results.**
Pre-registration written: Thu Dec 17 19:35:04 UTC 2026
