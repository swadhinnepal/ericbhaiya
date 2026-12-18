# Numbers that changed on Dec 18, 2026 (check before you quote)

The drafts `PDF_OUTLINE.md`, `Heme_Standard_MOCK.pdf` and `VIDEO_PLAN.md` were written before tonight's work. This list says which of their numbers changed, which new numbers you may use, and which are still right. The drafts themselves were not edited. Every number here is copied from the source file named beside it; two are worked out from two sourced numbers, and the sum is shown.

All of these are **simulation results** (NIST CONTAM runs), not real measurements.

## Why most numbers changed: the wind-shadow check

Since Dec 18 the app has one more check (`Services/WindShadowGate.swift`): when the generator is downwind of every room, the wind is at least 0.5 m/s and a window or door is open, Lower risk becomes Warning. It only ever turns green into yellow, so every "0 dangerous spots were green" number stays 0, the misses go to 0, and green gets rarer. It was designed **after** the misses were known (post-hoc), then written down before it was run on the never-seen townhouses. Say that whenever you quote the new 0s. Source: `model/validation/wind_shadow/RESULTS.md`.

## Changed: old → new

| # | Where the old number is | Old | New | Source |
|---|---|---|---|---|
| 1 | PDF_OUTLINE "Your to-do list" item 8 (number of automated tests) | 617 ("one review saw 617") | 725 tests, 0 failures, 1 skipped, on the Linux harness (Dec 18, about 10:10 UTC; non-UI files only). **Quote the number Xcode shows you after Cmd-U**, not this one | `docs/HOW_IT_WORKS.md` (build status, line 11); log `/home/user/lc_lead_r2.log` |
| 2 | PDF_OUTLINE section 5: "1 green spot out of 13,200 mid-level spots on the hidden houses" | 1 of 13,200 (9-70 ppm spots called green, development houses, 1 kg/h) | 0 with the wind-shadow check (rooms as CONTAM has them: 1 miss → 0; every merged room version: 7 → 0) | `model/validation/wind_shadow/RESULTS.md`, Step 1 (13,200 from `model/validation/round3_v4/round3_tables.md`) |
| 3 | PDF_OUTLINE section 5: "2 out of 12,163 on the townhouses" | 2 of 12,163 (9-70 ppm, never-seen townhouses, 1 kg/h) | 0 with the check (and 0 at every generator size tested: 3, 1.5, 1, 0.45, 0.225, 0.15 kg/h) | `wind_shadow/RESULTS.md`, Step 3 ("truth >= 9 ppm: after" column); 12,163 from `model/validation/frozen_house/RESULTS.md` section 1 |
| 4 | `docs/HOW_IT_WORKS.md` item 7 and older notes: "2 of 20,736 spots at 9 ppm or more were green" (townhouses, 1 kg/h) | 2 of 20,736 | 0 with the check | `wind_shadow/RESULTS.md`, Step 3; `docs/HOW_IT_WORKS.md`, "The two Lower-risk misses, explained" |
| 5 | How often green shows, default 3 kg/h generator, every app check on, never-seen townhouses | 248 of 60,000 spots (0.41 %) | 70 of 60,000 (0.12 %), about 3.5 times rarer, all 70 on one house (AH-A_(2)) | `wind_shadow/RESULTS.md`, "The cost in plain numbers"; `OVERNIGHT_Dec18.md` |
| 5a | The same count as the app's caution page now says it (quote this, so the PDF and the video match the app) | "70 of 60,000" | "Lower risk is rare: in simulated tests at the default size, 70 of 22,455 spots at 20 ft or more got it, all on one house plan." (22,455 = the spots of the 60,000 at 6.1 m / 20 ft or more, the only ones green is allowed for; 70 of 22,455 = 0.31 %, worked out) | App text: `ios/GenSpot/Services/HemeFacts.swift`; 70: `model/validation/wind_shadow/results.json` (3 kg/h, every check, all AH-A_(2)); 22,455: `model/validation/frozen_house/data/rooms_frozen_ah.parquet`; both checked by `model/validation/app_claims/check_claims.py`, claim C45 |
| 6 | Truly low spots that get green, townhouses, 1 kg/h, rule alone | 7,219 of 39,264 (18.4 %) | 4,055 of 39,264 (10.3 %, worked out: 4,055 ÷ 39,264) | 4,055: `wind_shadow/RESULTS.md` Step 3 table; 39,264 and 18.4 %: `frozen_house/RESULTS.md` section 1 |
| 7 | Development houses, 1 kg/h: "green found 4,761 truly low spots" | 4,761 | 2,776 (worked out: 4,762 green − 1,986 removed by the check, and none of the 2,776 left is 9 ppm or more) | `wind_shadow/RESULTS.md`, Step 1 ("Rooms as CONTAM has them"); old number `docs/HOW_IT_WORKS.md` "Green is rare but trustworthy" |

## New numbers you may use (none were in the drafts)

| What | Number | Source |
|---|---|---|
| Wind-shadow check: share of truly low green spots it keeps, 3 kg/h | 45.9 % (1,864 of 4,057) | `wind_shadow/RESULTS.md`, verdict (c) |
| Distinct simulated spots where the old rule said green at 9 ppm or more (all removed by the check) | 5 (3 development, 2 townhouses); none reached 70 ppm | `wind_shadow/RESULTS.md`, "Read this first" |
| Same-distance test: when Heme gave one of two same-distance spots High risk and the other not, the simulator agreed the High risk spot was worse | 94.9 % of 1,263 pairs at 3 kg/h; 89.3 % of 712 pairs at 1 kg/h | `model/validation/paired_spots/RESULTS.md`, Measure 1 |
| Same-distance test size | 6,000 CONTAM runs, 3,000 pairs, 6 never-seen townhouse plans, 0 failed runs | `paired_spots/RESULTS.md`, "What was run" |
| Same-distance spots whose simulated worst rooms differ 10 times or more | 49.2 % at 3 kg/h (43.5 % at 1 kg/h) | `paired_spots/RESULTS.md`, Measure 3 |
| A one-line wind rule ("the spot upwind of the house is worse") on the same pairs, 3 kg/h, post-hoc | 92.8 % vs Heme's 94.9 % (Heme is ahead by more at 1 kg/h: 80.6 % vs 89.3 %) | `paired_spots/RESULTS.md`, "Post-hoc comparison with a one-line wind rule" |

## Still right (tonight did not change these)

| Number in the drafts | Source |
|---|---|
| 0 of 9,305 spots at 70 ppm or more called green; the 20 ft rule called 362 of them OK (hidden houses) | `round3_v4/baseline_compare/README.md`; `docs/HOW_IT_WORKS.md` table |
| 0 of 8,573 on the never-seen townhouses | `frozen_house/RESULTS.md`; the check only removes green, so it stays 0 (`wind_shadow/RESULTS.md`: 70 ppm+ green 0 in every table) |
| Margin 41 (shuffled) vs 72 (hiding whole houses) | `round3_v4/shuffle_vs_loho/results.md` |
| Red from 3 ppm (a third of the 9 ppm line); red under 3 ft; green needs 20 ft or more | app rules, unchanged tonight (`docs/HOW_IT_WORKS.md`) |
| "Off by two times or more" (typical error ×1.9 to ×2.4) | `frozen_house/RESULTS.md` section 4 |

## Words and screens that changed (affect screenshots and the script)

- The map pin says **SUGGESTED SPOT**, not "BEST SPOT" (`OVERNIGHT_Dec18.md`, F1-C).
- Wind is in **mph**, temperature in **°F**, areas in **sq ft** (F1-H).
- New page "How Heme's AI works", linked from Home and the Safety page (F1-A).
- New line "Past 20 ft, and still High risk" on the map (F1-C).
- New Warning reason: "The generator is downwind of the house with a window or door open..." (`wind_shadow/RESULTS.md`, last section).

Take every screenshot **after** you build the new version (Kit Job 1), or the pictures won't match the app.

## Video scene 4 warning

The script says "One is red and one is green." Green is now rare: at 3 kg/h, only 272 of 3,000 same-distance pairs were High risk + Lower risk even before the app's extra checks (`paired_spots/RESULTS.md`, "The two answers of a pair"), and the checks make green rarer still. A red spot next to a yellow spot at the same distance is much more likely. Film what your phone really shows and say "one is red and one is not", which matches the 94.9 % result.
