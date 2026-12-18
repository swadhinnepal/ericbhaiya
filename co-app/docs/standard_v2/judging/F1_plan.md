# F1 plan: 8 work packages for parallel Opus 5.5 workers

Written by the F1 judge (Fable), Dec 18 2026. Evidence for every item is in `/home/user/audit/F1_fable.md`. Packages are ordered by rubric points per hour. Estimated total: about +7 of 75 assessable points (56 → 63), after overlap.

## Rules for every package (on top of `/home/user/round3/common.md`)

- Start only after wave 7b has reported. Re-read every file you own first: 7b changed wording and line numbers. Line numbers below are approximate; find the function by name.
- Frozen, never touch: model 3.0 and its 30 inputs, the 9 ppm line, m9, k = 3, every existing green gate (new checks may only remove green), the 20 ft floors (6.4 m, 7.4 m in AR), no "safe" in shown text, the CO-alarm + 911 line on every screen, no real-world claims. The shared-wall model does not ship.
- Edit only the files your package owns. New files are yours. Do not run `graphify extract`, `label` or `update`.
- **Shared test files.** Existing files in `GenSpotTests/` belong to nobody. You may change only lines that pin wording or behaviour your package changed. Do it in one batch at the end of your work: re-read the file fresh, replace single lines in place (never rewrite the file), wait 10 s, re-read, and confirm both your change and the rest of the file are intact. List every changed test line in your report. Never weaken a safety assertion to make it pass.
- Never invent a number. Every number shown in the app or written in a doc must come from a file named in your package, and your report must name that file.
- Linux check must end with 0 failures: `W=/home/user/lc_<id> bash /mnt/project-files/co-app/ios/linux_check/run.sh`. SwiftUI files do not compile there: re-read each edit, balance braces, iOS 17 APIs only, keep view bodies small.
- Python: simulations with `/tmp/venv/bin/python -I` (contamxpy, pandas, pyarrow); model scoring with `/home/user/pv/bin/python -I` (xgboost, pandas, pyarrow). If either environment is missing, stop and report; do not rebuild it silently. Never edit `pipeline/*.py` or any existing validation folder: copy what you need into your own new folder.
- Report as in common.md, plus: every shown string added or changed (old → new), and what must be looked at in Xcode.

**Waves.** Wave 1 in parallel: F1-A, F1-B, F1-C, F1-D, F1-F, F1-G. Wave 2 after F1-A lands: F1-E, F1-H.
**Xcode-only check needed:** F1-A, F1-C, F1-F, F1-H (they edit SwiftUI files). F1-B and F1-D are fully covered by the Linux check. F1-E and F1-G have no app code.

**Two decisions for eric before work starts:** the new words for no-green homes (F1-B), and mph/°F instead of m/s/°C (F1-H). Default for both: do it.

---

## F1-A — "How Heme's AI works", sources, a readable caution page, a link on Home

- **Goal:** a first-time user and a judge can learn in under a minute what the AI is, what the tests showed, where it was wrong and where the facts come from. The caution page loses its 170-word paragraph.
- **Points:** SI +1.0, Research +0.75, Objective +0.5, Originality +0.25. **Effort:** high. **Xcode check:** yes.
- **Owns:** `Views/SafetyView.swift`, `Views/HomeView.swift`, `Views/HowItWorksView.swift` (new), `Services/HemeFacts.swift` (new, Foundation only), `GenSpotTests/HemeFactsTests.swift` (new).
- **Changes**
  1. `Services/HemeFacts.swift`: `enum HemeFacts` holding every string below as `static let`, each with a comment naming its source file and value. The views only lay these out.
  2. `Views/HowItWorksView.swift`: one scrolling page in the existing look (`ScreenTitle`, `MonoCaption`, `Hairline`, `.alarmInset()`, `TopGlow`), no cards, no pictures. `ScreenTitle(title: "How Heme's AI works", caption: "TRAINED ON SIMULATIONS · NOT A CO SENSOR")`. Sections, each a `MonoCaption` header and short lines:
     - WHY: "About 100 people a year die in the U.S. from portable-generator CO (CPSC). The usual advice is one distance for every house: 20 ft." (`docs/HOW_IT_WORKS.md:15`)
     - FOUR STEPS (icon, title, one line):
       - "Scan" — "Your iPhone's LiDAR maps your rooms, windows and doors (Apple RoomPlan)."
       - "Physics, done ahead of time" — "NIST's CONTAM airflow simulator was run 50,000 times on 6 NIST house plans, with a generator at different spots, winds and temperatures."
       - "The AI" — "A small model (377 decision trees, XGBoost) learned to copy those results from 30 numbers per room: distances, openings, wind, temperature and room size."
       - "Your answer" — "On your phone it estimates each room's peak CO for every forecast hour. Fixed rules, not the AI, then choose High risk, Warning or Lower risk."
       (`model/feature_order.json`: `n_cases` 50000, 6 houses, `n_estimators` 377, 30 features.)
     - WHAT THE TESTS SHOWED:
       - "Tested on 6 NIST house plans Heme never saw: 60,000 simulated generator spots." (`frozen_house/RESULTS.md`)
       - "At the default generator size, 99% of the spots at 70 ppm or more were High risk, the rest Warning, none Lower risk." (`red_sooner/k_table.md`, never-seen townhouses, 3 kg/h, k 3: 0.8 % yellow of 14,812, green 0)
       - "The price is caution: 38% of the spots truly under 9 ppm were also shown High risk." (same row: 37.8 %)
       - "For a small generator (1 kg/h), the 20 ft rule alone passed 268 of the 8,573 spots at 70 ppm or more. Heme passed none." (`frozen_house/RESULTS.md` §3)
       - "A simple formula picked Lower-risk spots about as well as the AI. The AI's edge is the room-by-room estimate and the High risk warning." (`round3_v4/ai_vs_plume/results.md`, Verdict 1-2)
     - WHERE IT WAS WRONG:
       - "Twice in 20,736 never-seen spots at 9 ppm or more, Heme said Lower risk (small generator, 1 kg/h)."
       - "The simulation gave 10 and 22 ppm. Heme's estimate was 0.1 ppm."
       - "Both were 26 to 28 ft out, downwind of the house, on a hot day with windows open."
       - "Neither reached 70 ppm. At the default size there were none."
       (`frozen_house/RESULTS.md:53-61`: 7.8 m and 8.6 m, 10.1 and 22.2 ppm, estimates 0.11 and 0.10; `RESULTS_rates.md` §3 for the default size.) Give no placement advice from this: it rests on 2 simulated cases.
     - SOURCES: one line each, "name — what Heme uses it for". Make a tappable `Link` only for URLs already written in `docs/HOW_IT_WORKS.md:15`, `docs/JUDGE_QA.md:56-73` or `model/validation/frozen_house/SOURCES.md`; everything else is plain text. Include: CPSC generator CO deaths report 2012-2022 (the need); CPSC generator advice (20 ft, exhaust away, CO alarms); NIST CONTAM (airflow simulator); NIST TN 2329 (the house plans); NIST TN 1637 and TN 1666 (outdoor CO formula fitted to these simulations); EPA 8-hour outdoor CO standard (the 9 ppm line); UL 2034 (70 ppm alarm level); UL 2201 (CO-reducing generators); National Weather Service forecast; Apple RoomPlan; XGBoost.
     - Last line: "Every test here is a computer simulation, not a measurement."
  3. `Views/SafetyView.swift`: caption "HOW HEME WORKS" → "WHAT THE THREE ANSWERS MEAN". Replace the body of the rule "Tested on simulated houses" (`SafetyView.swift:31`) with: "60,000 simulated spots on 6 house plans Heme never saw. None of the spots at 70 ppm or more got Lower risk. Simulations, not measurements." Directly under it add `QuietLink(title: "How Heme's AI works", hint: "Opens how the answer is made, what the tests showed and the sources")` that presents `HowItWorksView` as a sheet (same sheet modifiers as `ResultsView.swift:126-132`). Keep the three answer rows, Generator size, Phone alerts, Your data, WHAT HEME CAN'T KNOW, Delete, ALWAYS, `limitLines` and `privacyLine` unchanged. When the page is shown as a screen (`state.step == .safety`, opened from History), show `QuietLink(title: "Back to History")` at the top that sets `state.step = .history`.
  4. `Views/HomeView.swift`: caption "SCAN · PLACE · SEE THE AIRFLOW" → "SCAN · PLACE · PREDICT" (the airflow lines are tagged illustrative, `Airflow3DView.swift:37`). Add one `QuietLink(title: "How Heme's AI works")` under Start (above History) that presents `HowItWorksView` as a sheet. Home must still fit one screen without scrolling at default text size.
- **Tests (`HemeFactsTests.swift`):** no string contains "safe" (case-insensitive); every line is at most 40 words; the four steps are four; the strings contain exactly these figures: 50,000 / 377 / 30 / 60,000 / 99% / 38% / 268 / 8,573 / 20,736 / 10 and 22 / 26 to 28; every source URL starts with `https://` and parses; no line claims a measurement (no "measured", "real home", "in real").
- **Acceptance:** Linux check 0 failures; both pages keep the pinned CO-alarm line; VoiceOver reads each row as one element; no number on either page is missing from the source list in `HemeFacts.swift` comments.

## F1-B — No-green homes: end the dead end (wording only; eric must approve the words)

- **Goal:** a home that can never get Lower risk (basement, more than 13 rooms) stops being told "If no spot shows Lower risk, don't run it here", which for that home means "never". It is told what Heme can still do. No level, number or gate changes.
- **Points:** SI +0.5, Use +0.5, Safety +0.25. **Effort:** high (safety wording). **Xcode check:** build only.
- **Owns:** `Services/COPredictor.swift`, `Services/GreenGates.swift`, `Services/PredictionWorker.swift`, `GenSpotTests/NoGreenHomeTests.swift` (new).
- **Changes**
  1. `GreenGates.structuralNoGreenReason(house:) -> String?`: `basementReason` when `hasBasement == true` or any room floor is below `basementFloorZ` or not finite; `manyRoomsReason` when `rooms.count > maxTestedRooms`; else nil. Not for unanswered questions, a broken scan, the garage, unconfirmed openings or shared walls: the user can fix those.
  2. New strings in `SafetyRules`:
     - `noGreenHomeAdvice` = "It can still show High risk: stay out of the red areas, at least 20 ft out, with the exhaust pointed away. Keep a CO alarm on."
     - `noGreenHomeAdviceUnder20ft` = "It can still show High risk. Move it at least 20 ft from the house, out of the red areas, with the exhaust pointed away. Keep a CO alarm on."
  3. `GreenGates.withNoGreenHomeEnding(_ p: Prediction, house:, distanceToOutline:) -> Prediction`: only when the structural reason is not nil, `p.overall == .cantTell` and `!p.didNotRun`. The new headline is `warningLead` + the structural reason + the advice for that distance (the under-20 ft one when the distance is under `cpscFloorMeters` or not finite). Use the `SafetyRules` constants, never copied literals. Rooms, levels, zone, ppm, `greenGateReason`: untouched. High risk answers: untouched. Leave the headline as it is when it tells the user to mark or confirm openings (`noOutsideOpeningHeadline`, `confirmOpeningsReason`): the openings change the High risk estimate too, so that step still matters.
  4. Call it last in `PredictionWorkflow.finalAnswer` and `hourlyAnswer` (`PredictionWorker.swift`), after the shared-wall caps. The working stand-in keeps its own headline.
  5. `SafetyRules.noGreenText(houseBlock:)`: when the block is a structural reason, return "\(reason) The map still shows where High risk is. Keep working CO alarms on."
  6. `GreenGates.swift:61-62`: "less than 20 m² of floor" → "less than about 215 sq ft of floor"; "more than 1,000 m² of floor" → "more than about 10,800 sq ft of floor" (20 m² = 215 sq ft, 1,000 m² = 10,764 sq ft).
  7. Code comment with the evidence for "can still show High risk": `model/validation/round3_v4/size_rates.md`, per-house table at 3 kg/h: the basement house DH-C_(1) and the 15-room DH-B_(2), each held out, had 96.3 % and 93.7 % of their spots at 70 ppm or more shown High risk, none Lower risk.
- **Tests (`NoGreenHomeTests.swift`):** basement house and 14-room house: every Warning headline starts with `warningLead`, contains the structural reason once, does not contain `noLowerSpotStep`, ends "Keep a CO alarm on."; under 20 ft it says "at least 20 ft"; High risk headlines are byte-identical before and after; a house with no structural block is byte-identical before and after; levels, rooms and zone are equal before and after for all of them; the hourly path gets the same ending; no new string contains "safe" or reads as an okay ("fine", "ok", "okay").
- **Acceptance:** Linux check 0 failures; your report lists the exact final headline for a basement home at 25 ft and at 12 ft.

## F1-C — Results: show the edge over the 20 ft rule; make the suggested spot honest and sturdier

- **Goal:** the user sees, on the answer itself, where Heme differs from a distance rule. The spot pin stops claiming "best" and prefers a spot with room for error. No level changes anywhere.
- **Points:** Originality +0.75, Safety +0.5, SI +0.5. **Effort:** high. **Xcode check:** yes.
- **Owns:** `Views/ResultsView.swift`, `Views/Components/SpotMapView.swift`, `Services/BestSpotExplain.swift`, `Services/RuleCompare.swift` (new), `GenSpotTests/RuleCompareTests.swift` (new), `GenSpotTests/BestSpotExplainTests.swift`.
- **Changes**
  1. `Services/RuleCompare.swift` (pure):
     - `spotLine(level:distanceToOutline:isWorking:didNotRun:) -> String?`: for a High risk answer at `cpscFloorMeters` or more (finite), not the working stand-in, not `didNotRun`: "Past 20 ft, and still High risk. 20 ft is a minimum, not a promise." Otherwise nil.
     - `sameDistanceLine(zone:house:yard:sweptWind:) -> (text: String, spoken: String)?`: use only squares inside the yard, outside the building, not past a shared wall, 20 ft or more out. Group them by distance to the outline in 5 ft bands. Take the nearest band that holds at least 2 High risk squares and at least 2 squares that are not High risk. Return "At about N ft, Heme rates part of your yard High risk and part not. Distance alone can't tell them apart." (N = the band's middle, whole feet). nil when north is unknown, when the answer is a worst-of-directions sweep (`sweptWind != nil`), or when no band qualifies.
  2. `ResultsView.swift`: show `spotLine` under the headline, above the "Based on" line, caption size, in the High risk colour. Show `sameDistanceLine` under the map legend in the dim caption style. Not while `state.isPredicting`.
  3. Rename, everywhere shown or spoken: map pin "BEST SPOT" → "SUGGESTED SPOT" (`SpotMapView.swift` ~375 and its VoiceOver text ~174); "Try the best spot" → "Try the suggested spot" and its hint; "Best lower-risk spot: about N ft from the house." → "Suggested spot: about N ft from the house."; the no-number fallback "Best lower-risk spot." → "Suggested spot."; spoken "already at the best spot" → "already at the suggested spot". The Swift names (`bestSpot`, `tryBestSpot`) stay.
  4. Sturdier pick. `SpotHeat.BestSpot` gains `greenNeighbors: Int` (0...8): how many of the 8 squares one grid step away are also in `greenSpots`. `BestSpotExplain.ranksBefore` order becomes: more green neighbours first; then lower estimated ppm (as now); then nearer the house (as now).
  5. `BestSpotExplain.reason` texts: one green square → "The only lower-risk spot in this yard" (unchanged). Otherwise, 8 green neighbours → "Lower risk all around it, about N ft each way" (N = the grid step in whole feet); fewer → "Most room for error of the N lower-risk spots". Remove "Lowest estimated indoor CO ..." and "Tied for lowest ...": differences that small are below what the model can tell apart (green needs under about 0.07-0.13 ppm; typical error 2.3 times, `frozen_house/RESULTS.md:78`).
  6. When the suggested spot has fewer than 8 green neighbours, add one dim line under its lead: "At the edge of the lower-risk area. Measure the distance when you place it."
- **Tests:** `RuleCompareTests.swift`: High risk at 25 ft gives the line; at 15 ft, Warning, Lower risk, working stand-in, didNotRun, NaN distance give nil; a synthetic zone with red and yellow at the same distance gives the line with the right N; all one level, north unknown, swept wind, or squares only inside 20 ft give nil; no string contains "safe". `BestSpotExplainTests.swift`: an inside square beats an edge square that has a lower ppm; equal neighbours fall back to ppm then distance; the three reason texts; `greenNeighbors` on a 3×3 and an L-shaped green patch; nothing shown contains "best" or "BEST".
- **Acceptance:** Linux check 0 failures (`SpotHeat` is extracted for Linux by `run.sh`); a test proves `greenSpots` returns the same set of squares as before (only the order of preference changed); the pin still appears only on a green square at 6.4 m or more.

## F1-D — Wind-shadow blind spot: pre-register, test, then add a caution-only check

- **Goal:** close the one known case where Heme said Lower risk at 10-24 ppm, or show plainly that the check does not work. Green can only get rarer.
- **Points:** Research +1.0, Safety +0.5. **Effort:** xhigh. **Xcode check:** no (Linux covers it).
- **Owns:** `co-app/model/validation/wind_shadow/` (new: `PREREGISTRATION.md`, `eval_wind_shadow.py`, `results.json`, `RESULTS.md`), `Services/WindShadowGate.swift` (new), `Services/CoreMLPredictor.swift`, `GenSpotTests/WindShadowGateTests.swift` (new).
- **Background:** the 7 development misses and the 2 frozen-test misses share one pattern (`frozen_house/RESULTS.md:53-61`, `RESULTS_rates.md:138-140`). The judge's exploratory run on development data only (`/home/user/f1_scratch/dev3.py`) found that the check below removes 7 of 7 development misses and 8,731 of 19,625 development greens (44.5 %). It has not been run on the frozen houses.
- **Steps**
  1. Write `PREREGISTRATION.md` before computing anything on the frozen houses with the check. Say it is post-hoc (designed after the misses were known). The check, fixed: a spot is blocked from Lower risk in a given weather when wind speed is at least 0.5 m/s AND every room has `f_gen_downwind_room` ≤ 0 (the generator is downwind of every room) AND `f_house_n_open_win` ≥ 1. Pass criteria: (a) on the frozen houses, rule + check alone, Lower risk with truth at 9 ppm or more is 0 at 1 and 0.45 kg/h, rooms as CONTAM has them and every merged version; (b) it stays 0 at 3 and 1.5 kg/h; (c) at 3 kg/h on the frozen houses the check keeps at least 40 % of the truly-under-9 greens the plain rule gives. Ship the Swift part only if (a), (b) and (c) all hold.
  2. `eval_wind_shadow.py`: first reproduce the judge's development numbers (join `round3_v4/predictions/v4_spots.parquet` with `data/features/rooms_v4.parquet` on `merge_id|case_id`, as `baseline_compare/run.py` does). Then score the frozen houses, starting from a copy of `frozen_house/scripts/frozen_rates_eval.py` (it must first reproduce that file's plain-rule tables exactly). Report for every rate: greens before and after, greens with truth at 9 or more and at 70 or more, with the check alone and with the app's other checks (wind band 30 degrees, house gates).
  3. `RESULTS.md`: the tables, pass or fail against each criterion, limits (simulation only, post-hoc, 9 known cases), and two plain sentences the app could show. Do not edit `SafetyView.swift` or `HemeFacts.swift`; put the proposed sentences in your report.
  4. Only if it passed: `Services/WindShadowGate.swift` with `static func blocks(rows: [[String: Double]]) -> Bool` (the same three conditions, read from the feature rows the model gets; an empty list does not block) and `static let reason = "The generator is downwind of the house with a window or door open. In tests like this Heme's estimate was far too low, so it shows Warning."` In `CoreMLPredictor.swift`, everywhere a green decision uses `featuresInRange` built from rows (the spot, `spotGateReason`'s turned winds, `spotLevels`, `zoneGrid`, `worstZone`, both loops of `gatedZone`), pass `inRange && !WindShadowGate.blocks(thoseRows)`. Red is decided before `featuresInRange` in `spotLevel`, so red cannot change. In `predictOrThrow`'s Warning headlines, name `WindShadowGate.reason` (through `GreenGates.headline(reason:distanceToOutline:)`) only when the spot would be Lower risk without this check.
- **Tests (`WindShadowGateTests.swift`):** truth table (calm wind, no opening open, one room downwind, all conditions met, empty rows, missing key); over every case in `GenSpotTests/model_parity_cases.json`, the level with the check equals the level without it, or is Warning where it was Lower risk, and red is identical; the yard map has no green square where the check blocks; the gate flag matches the Python definition on the parity cases' own feature values. If an existing test expected Lower risk and now gets Warning from this check, keep its meaning: add a twin with the windows closed that still expects Lower risk, and assert Warning plus `WindShadowGate.reason` on the original.
- **Acceptance:** `PREREGISTRATION.md` is older than `results.json`; the eval script reproduces the published plain-rule tables before adding the check; Linux check 0 failures; the report says "shipped" or "not shipped" with the three criteria.

## F1-E — Repo front door, claims check, doc fixes (wave 2, after F1-A)

- **Goal:** a judge opening the repo finds the evidence in one click, and every number the app shows is machine-checked against the validation files.
- **Points:** Research +0.5, Use +0.25 (and evidence for Process & Learning). **Effort:** medium. **Xcode check:** no.
- **Owns:** `co-app/README.md` (new), `co-app/docs/HOW_IT_WORKS.md`, `co-app/docs/JUDGE_QA.md`, `co-app/docs/AI_TOOLS_LOG.md`, `co-app/model/validation/README.md`, `co-app/model/validation/app_claims/` (new: `check_claims.py`, `CLAIMS.md`).
- **Changes**
  1. `README.md`, one page: what Heme is; the three answers; a map of the repo (app, tests, pipeline, model, validation); the evidence in reading order (`frozen_house/`, `round3_v4/three_level_rule.md`, `baseline_compare/`, `ai_vs_plume/`, `red_sooner/`, failed rounds `round5/` and `round6/`); how to reproduce (point to `pipeline/README.md` "How to run", the model scripts and `ios/linux_check/run.sh`); limits (simulation only, no user-test results claimed).
  2. `model/validation/README.md`: add `frozen_house/`, `red_sooner/`, `round4/`, `round5/` and `round6/` (failed, not shipped), `app_claims/`, and `wind_shadow/` and `paired_spots/` if those folders exist when you run. One line each, taken from that folder's own README or RESULTS.
  3. `app_claims/check_claims.py`: for each number shown in `Services/HemeFacts.swift`, `Views/SafetyView.swift` (`limitLines` and the rule bodies) and `ResultsView.modelCaption`, recompute or read the value from `frozen_house/results.json`, `frozen_house/rates_results.json`, `red_sooner/k_table.json`, `round3_v4/` files or `model/feature_order.json`, and print PASS or FAIL per claim. Write the table to `CLAIMS.md` (claim, shown text, source file, value, PASS/FAIL). Report any FAIL; do not edit app files.
  4. `HOW_IT_WORKS.md`: fix the build-status line (~11) using the test count your own Linux run prints, and say the latest screens are not yet rebuilt in Xcode unless the main session tells you they were; fix the diagram (~49) to "50,000 runs ► 1,152,807 room rows" (`model/feature_order.json` `n_rows`); add a short section "What simulation testing can and cannot show" (can: the model copies the simulator on floor plans it never saw, and how often the rule misses against the simulator; cannot: that the simulator matches a real house, real placement error, real behaviour) with no new numbers; add "The two Lower-risk misses, explained" from `frozen_house/RESULTS.md` §2 and `RESULTS_rates.md` §3, including that only the basement gate removed the 22 ppm spot, and the F1-D result if `wind_shadow/RESULTS.md` exists.
  5. `JUDGE_QA.md`: add "Why XGBoost?" (30 tabular inputs, built-in monotone rules for distance and outdoor CO, 377 trees run in milliseconds on the phone, exact Core ML copy; and the honest line from `ai_vs_plume/results.md` that a formula does as well for Lower risk); add "Show one case where Heme and the 20 ft rule disagree" (`frozen_house/RESULTS.md` §3, plus `paired_spots/RESULTS.md` if it exists). Open the TN 1637 link at `JUDGE_QA.md:61` and make its description agree with `HOW_IT_WORKS.md:83`; if you cannot open it, flag it instead of editing.
  6. `AI_TOOLS_LOG.md`: add rows for waves 6, 7, 7b and F1 (tool, what it did, what checked it). Leave eric's `[eric: confirm ...]` placeholders for eric.
- **Acceptance:** `check_claims.py` runs with `/home/user/pv/bin/python -I` and prints no FAIL (or every FAIL is in your report); every path named in `README.md` exists.

## F1-F — One answer everywhere: pictures and AR use the capped answer

- **Goal:** the flat plan, the 3D scene and the AR discs can never show green while the headline has already been capped to Warning.
- **Points:** Safety +0.25. **Effort:** medium. **Xcode check:** yes.
- **Owns:** `Views/Components/HousePlanView.swift`, `Views/Components/Airflow3DView.swift`, `Views/Components/HouseScene3D.swift`, `Views/ARPlaceView.swift`, `GenSpotTests/ShownAnswerTests.swift` (new).
- **Changes:** read `state.shownPrediction` instead of `state.prediction` for anything that draws or speaks a level, a room colour or a zone: `HousePlanView.swift:44, 233`; `Airflow3DView.swift:61-69`; the `airflowInputs` extension in `HouseScene3D.swift` (~612: room levels, room ppm and zone); `ARPlaceView.swift:683`. Wind and opening-glow reads may stay. `shownPrediction` only ever turns Lower risk into Warning (`AppState.shown`), so nothing can get greener.
- **Tests (`ShownAnswerTests.swift`):** `AppState.shown` with `lowerAllowed: false` leaves no `.lower` in `overall`, any room or any zone square, for answers that are green in each of those three places; with `lowerAllowed: true` it returns the answer unchanged; High risk rooms and squares are never changed.
- **Acceptance:** Linux check 0 failures; `grep -n "state\.prediction\|state?\.prediction" Views/` shows only reads that cannot colour anything (list them in the report).

## F1-G — Paired-spot test: same distance, different answer, checked against the simulator

- **Goal:** evidence for the originality claim. When Heme rates two spots at the same distance differently, does the simulator agree? Evidence only: nothing ships from this.
- **Points:** Originality +0.5, Research +0.5, Use +0.25. **Effort:** xhigh. **Xcode check:** no.
- **Owns:** `co-app/model/validation/paired_spots/` (new: `PREREGISTRATION.md`, scripts, data, `RESULTS.md`).
- **Steps**
  1. `PREREGISTRATION.md` first. Houses: the 6 never-seen NIST townhouse plans in `frozen_house/houses/` (the shipped model is in-sample on the 6 development houses, so they are not used). Draw 3,000 settings (house variant, wind speed and direction, temperatures, leakage, open windows) with the v4 sampler and a fixed seed. For each setting place the generator twice at the same distance to the outline (one draw between 6.1 and 15 m), once in front of the unit and once behind it, exhaust pointed away (use the pipeline's open-side placement, `sweep.open_side_gen_xy`). 6,000 CONTAM runs through an unmodified copy of the pipeline.
  2. Score with the shipped `model/genspot_xgb.json` and the shipped rule at 1 and 3 kg/h (plain rule, as `frozen_house/scripts/score.py` does).
  3. Pre-registered measures: (1) among pairs where Heme gives one spot High risk and the other not, the share where the simulator's worst room is higher at the High risk spot, with a bootstrap 95 % interval; (2) the same for pairs whose estimates differ by 3 times or more, and by 10 times or more; (3) the share of same-distance pairs whose simulated worst rooms differ by 10 times or more (how much distance alone leaves out); (4) the number of spots Heme calls Lower risk whose simulated worst room is 9 ppm or more.
  4. `RESULTS.md`: the tables; one worked example pair (house, distance in ft, wind, both simulated values, both Heme answers); three plain sentences for Q&A; limits (townhouses only, simulation only, front/back pairs only). If measure (1) is under 80 %, say so plainly and recommend against any future compare feature.
- **Acceptance:** the pre-registration is older than the results; the pipeline copy is byte-identical to `pipeline/` (show the `cmp` result); 0 failed runs or the failures are counted; every number in `RESULTS.md` is in a results JSON beside it.

## F1-H — Weather in mph and °F (wave 2; skip if eric prefers metric)

- **Goal:** a U.S. family reads the weather in the units they use. Internal values stay in m/s and °C; only shown and spoken text changes.
- **Points:** SI +0.25, Use +0.25. **Effort:** medium. **Xcode check:** yes.
- **Owns:** `Services/NorthSafety.swift` (only `PlaceWeatherCaption`), `Views/PlaceGeneratorView.swift`, `Views/Components/HouseSceneBuilder.swift`, `Model/PredictionHistory.swift` (only `windText`), `Views/RoomEditorView.swift`, `Views/HistoryView.swift`, `Services/USUnits.swift` (new), `GenSpotTests/USUnitsTests.swift` (new).
- **Changes**
  1. `Services/USUnits.swift` (pure): `mphText(metersPerSecond:)`, `fahrenheitText(celsius:)`, `squareFeetText(squareMeters:)`, whole numbers, with the same not-a-number guards as `PlaceWeatherCaption.wholeText` ("--" for a value that isn't real; never `Int(...)` on an unchecked value). 1 mph = 0.44704 m/s; °F = °C × 9/5 + 32; 1 m² = 10.7639 sq ft.
  2. Shown text: "TONIGHT · WIND 1.9 M/S FROM SSW · 2°C" → "TONIGHT · WIND 4 MPH FROM SSW · 36°F" (`NorthSafety.swift` ~291, spoken "miles per hour", "degrees Fahrenheit"); Place weather sheet: "Wind 4 mph", "Outside 36°F", "Inside 68°F · typical in an outage" / "· set by hand", detail line "4 mph · 36°F · ..." (`PlaceGeneratorView.swift` ~708, 731, 768, 809-811, 823-825, 840, 864); 3D tag "WIND 4 MPH FROM SSW" / "WIND 4 MPH · NO DIRECTION" (`HouseSceneBuilder.swift` ~858-860); History "wind 4 mph from SW" (`PredictionHistory.swift` ~388-390); Rooms & openings "Open area 13 sq ft" and its range line (`RoomEditorView.swift` ~249, 645, 650). Sliders keep their internal steps and ranges.
  3. Leave ppm, kg/h and every distance in feet as they are.
- **Tests (`USUnitsTests.swift`):** known conversions (0, 1.9 m/s → 4 mph, 10 m/s → 22 mph; -10, 0, 2, 35 °C → 14, 32, 36, 95 °F); NaN and infinity give "--"; the caption for a sample weather has "MPH" and "°F" and no "M/S" or "°C"; the no-direction and north-unknown captions keep their wording.
- **Acceptance:** Linux check 0 failures; `grep -rn 'm/s\|M/S\|°C\|Celsius\|m²' Views Services Model` shows no shown or spoken text left (comments and `WeatherService` parsing are fine); the model's inputs are unchanged (the parity tests still pass).

---

## Not packages: only eric can do these

- Build the current tree in Xcode, run it on the iPhone, and run the XCTest target there. Do this before wave 1 if possible, and again after each wave.
- Approve or change the F1-B words. Say yes or no to F1-H.
- User testing with real families, written up with what they did and said.
- Fill the `[eric: confirm ...]` placeholders in `docs/AI_TOOLS_LOG.md`.
- After F1-D reports: decide whether the app's "Where it was wrong" lines should add what the new check does (a one-line follow-up in `Services/HemeFacts.swift`).
