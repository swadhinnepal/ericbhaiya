# F2 plan: 6 work packages for parallel Opus 5.5 workers, plus 1 held for eric

Written by the F2 judge (Fable), Dec 18 2026. Evidence for every item is in `/home/user/audit/F2_fable.md`. Packages are ordered by rubric points per hour.

**The app is near its code-only ceiling.** It scores 60.25 of 75 (80) now; code and docs can reach about 63 (84). This plan is worth about +2 to +2.75 of 75. Everything after that needs eric in person. So the plan is short on purpose.

## Rules for every package (on top of `/home/user/round3/common.md` and the F1 rules)

- Frozen, never touch: model 3.0 and its 30 inputs, the 9 ppm line, m9, k = 3, every existing green gate (a new check may only remove green), the 20 ft floors (6.4 m, 7.4 m in AR), no "safe" in shown text, the CO-alarm + 911 line on every screen, no real-world claims, scans stay on the phone, minimal calm dark screens.
- No Xcode and no phone tonight. Verify with the Linux check (`W=/home/user/lc_<id> bash /mnt/project-files/co-app/ios/linux_check/run.sh`, 0 failures) and by re-reading every SwiftUI edit: braces balanced, iOS 17 APIs only, labels checked against the declaration with `graphify def NAME`.
- Edit only the files your package owns. **Never touch the files F1-E and F1-I are working on:** `co-app/README.md`, `docs/HOW_IT_WORKS.md`, `docs/JUDGE_QA.md`, `docs/AI_TOOLS_LOG.md`, `model/validation/README.md`, `model/validation/app_claims/`, `Services/HemeFacts.swift`, `Views/HowItWorksView.swift`, `Views/SafetyView.swift`, `Services/GreenGates.swift`, `Views/RoomEditorView.swift`, `Services/SharedWalls.swift`, `GenSpotTests/HemeFactsTests.swift`, `GenSpotTests/F1ITests.swift`.
- Shared test files: as in F1. Change only single lines that pin wording your package changed, in one batch at the end, and list each one. Never weaken a safety assertion.
- Never invent a number. Every number shown or written must come from a file you name in your report.
- Use the Graphify map before reading code (`graphify def|callers|outline`). Do not run `graphify update`, `extract` or `label`.
- Python: model scoring with `/home/user/pv/bin/python -I`; simulations with `/tmp/venv/bin/python -I`. Never edit `pipeline/*.py` or an existing validation folder: copy what you need into your own new folder.
- Report as in common.md, plus every shown string added or changed (old → new) and what must be looked at in Xcode.

**Waves.** Wave 1 in parallel: F2-B, F2-A, F2-C, F2-D, F2-G. Wave 2: F2-E, after F2-A, F2-B and F1-I have all reported. F2-F waits for eric.
**Xcode check needed later:** F2-A (SwiftUI). F2-B is covered by the Linux check. F2-C, F2-D, F2-E and F2-G have no app code.

---

## F2-B — The downwind Warning says what would not change it

- **Goal:** a spot that only the downwind check kept from Lower risk stops being told "Move it farther from the house", which can never clear that check. Wording only. No level, gate or number changes.
- **Points:** Safety +0.25, SI +0.25. **Effort:** high (safety wording). **Xcode check:** build only.
- **Owns:** `Services/WindShadowGate.swift`, `Services/CoreMLPredictor.swift`, `GenSpotTests/WindShadowWordsTests.swift` (new).
- **Changes**
  1. `WindShadowGate.swift`: add
     - `static let advice = "Farther out on this side won't change that while one is marked open. Keep the exhaust pointed away from doors and windows. \(SafetyRules.noLowerSpotStep) Keep a CO alarm on."`
     - `static func headline(distanceToOutline d: Double) -> String`: when `d` is finite and at least `SafetyRules.cpscFloorMeters`, return `"\(SafetyRules.warningLead) \(reason) \(advice)"`; otherwise return `GreenGates.headline(reason: reason, distanceToOutline: d)` (the existing under-20 ft ending; it should not happen for this reason, but it must stay the firm one if it does).
     - `reason` stays byte-identical (tests, the claims checker and F1-I pin it).
  2. `CoreMLPredictor.predictOrThrow`, the `.cantTell` headline (about line 555): `headline = why == WindShadowGate.reason ? WindShadowGate.headline(distanceToOutline: outline) : GreenGates.headline(reason: why, distanceToOutline: outline)`. Nothing else in that switch changes. `PredictionWorkflow.finalAnswer` still replaces the headline for the demo house and for a missing live forecast, as today.
  3. Comments only, same file: the `spotLevel` doc comment (about 873) and the inline note (about 892) say red is "reaches 9 ppm"; make them say red starts at `SafetyRules.redLinePPM` (3 ppm, a third of the 9 ppm line, `model/validation/red_sooner/k_table.md`). Replace "BEST SPOT" with "SUGGESTED SPOT" in comments (about 352 and 1030).
- **Full new headline, for the report:** "Warning: CO could still reach dangerous levels here. The generator is downwind of the house with a window or door open. In tests like this Heme's estimate was far too low, so it shows Warning. Farther out on this side won't change that while one is marked open. Keep the exhaust pointed away from doors and windows. If no spot shows Lower risk, don't run it here. Keep a CO alarm on."
- **Tests (`WindShadowWordsTests.swift`):** the headline starts with `warningLead`, contains `reason` once and `noLowerSpotStep` once, ends "Keep a CO alarm on.", and does not contain "Move it farther"; with the real model, the four spots of `WindShadowGateTests.testClosedWindowTwinStillGetsLowerRisk` give exactly `WindShadowGate.headline(...)`; a NaN or 3 m distance gives the under-20 ft ending; every other gate reason still gives `GreenGates.headline` byte for byte (windShiftReason, indoorTempReason, basementReason); levels, rooms, zone and `greenGateReason` are equal before and after for all parity cases; no new string contains "safe", "fine", "ok" or "okay".
- **Acceptance:** Linux check 0 failures; the report lists any line changed in `WindShadowGateTests.swift` or `DecisionRuleTests.swift`.

## F2-A — Results: a specific next step when no spot is Lower risk, and a shorter headline

- **Goal:** when the map has no green, the line under it names the real reason and the one thing that could change it. The long Warning headline stops filling the first screen. No level changes anywhere.
- **Points:** SI +0.5, Use +0.25. **Effort:** high. **Xcode check:** yes.
- **Owns:** `Views/ResultsView.swift`, `Services/NextStep.swift` (new, Foundation + CoreGraphics only so the Linux check compiles it), `GenSpotTests/NextStepTests.swift` (new).
- **Evidence (judge's probe, `/home/user/f2_scratch/probe.log`):** example plan, every home question answered. With every window closed the default 30 ft yard had 0 green squares in 20 of 24 runs while the 60 ft grid had green in 18 of 24. With an opening marked open: 0 green in the 30 ft yard in 47 of 48 runs. In 1 m/s shifting wind every 30 ft yard square was High risk in 12 of 12 runs.
- **Changes**
  1. `Services/NextStep.swift`, `enum NextStep` (pure):
     - `struct Yard: Equatable { var rated: Int; var red: Int; var green: Int; var nearestGreenOutsideFeet: Int? }`
     - `static func yard(zone: [ZoneCell], house: HouseModel, yard: YardExtent) -> Yard`. `rated`: squares with a finite centre, inside `SpotHeat.yardRect`, not `SpotHeat.isInsideBuilding`, not `SharedWalls.isBlocked`, and at least `SafetyRules.cpscFloorMeters` from the outline. `red`: of those, `.higher`. `green`: `SpotHeat.greenSpots(...).count`. `nearestGreenOutsideFeet`: over `.lower` squares that pass the same tests except that they lie outside the yard rect and are at least `SafetyRules.greenMinMeters` out, the smallest outline distance in whole feet, rounded up; nil when there is none.
     - `static let allRedText = "Every spot in your yard is High risk in this weather. Don't run it here now. Check again when the wind changes. Keep working CO alarms on."`
     - `static func beyondYardText(feet n: Int) -> String` = "Lower-risk spots start about \(n) ft from the house, past the yard you drew. Drag the map's edges if your yard reaches that far. \(SafetyRules.noLowerSpotStep) Keep working CO alarms on."
     - `static func openMarkedText(count n: Int) -> String`: for 1, "No lower-risk spot in this yard. A window or door is marked open, and Heme shows no Lower risk downwind of the house while one is. \(SafetyRules.noLowerSpotStep) Keep working CO alarms on."; for more, the same with "\(n) windows or doors are marked open". (Source: the check itself, `Services/WindShadowGate.swift`; it applies from 0.5 m/s of wind.)
     - `static func noGreenLine(yard: Yard, houseBlock: String?, openCount: Int, yardReachesGreenFloor: Bool) -> String`, first match wins: a house block → `SafetyRules.noGreenText(houseBlock:)` (unchanged); `rated > 0 && red == rated` → `allRedText`; `nearestGreenOutsideFeet` → `beyondYardText`; `openCount >= 1` → `openMarkedText`; yard does not reach the floor → the existing "Your yard doesn't reach 21 ft ..." sentence plus `SafetyRules.noLowerSpot`; otherwise `SafetyRules.noLowerSpot`.
     - `static func headlineParts(_ headline: String) -> (lead: String, rest: String?)`: when the headline starts with `SafetyRules.warningLead` and more text follows, `lead` is `warningLead` and `rest` is the remainder, trimmed; otherwise `(headline, nil)`. High risk and Lower risk headlines are never split (a room name may contain a full stop, and the Lower risk caveat must stay large).
  2. `ResultsView.noSpotLine` (about 673): keep the corner test, then return `NextStep.noGreenLine(...)` with `GreenGates.houseBlock(house:)`, `openOutsideCount` and the corner result.
  3. `ResultsView.spotSection` (about 550): work out `NextStep.yard(...)` once. When `rated > 0 && red == rated` and not `state.isPredicting`, show `NextStep.allRedText` in the High risk colour whether or not the live forecast is in use, and do not also show `noSpotLine`. The `forecastOffer` block stays where it is.
  4. `ResultsView.answer` (about 426): show `headlineParts(p.headline).lead` in `.gsLead` and, when there is one, `rest` in `.gsBody`, both `Theme.text`, in one `VStack(alignment: .leading, spacing: Theme.Space.xs)` with `.accessibilityElement(children: .ignore)`, `.accessibilityLabel(Text(p.headline))` and `.accessibilityAddTraits(.isHeader)`. The VoiceOver announcement (`announce`) keeps the whole headline.
- **Tests (`NextStepTests.swift`):** synthetic zones for each branch of `noGreenLine` and their order (house block beats all red; all red beats beyond; beyond beats open; open beats the plain line); `nearestGreenOutsideFeet` rounds up, ignores squares inside the building, past a shared wall, under 6.4 m or with broken coordinates, and is nil when the yard already holds green; `green` equals `SpotHeat.greenSpots(...).count`; `headlineParts` splits every Warning built by `GreenGates.headline`, `WindShadowGate.reason` and `SafetyRules.adviceForNoGreenHome`, joins back to the original with one space, and leaves `lowerHeadline`, a High risk headline, the working stand-in and `didNotRunReason` whole; every new string keeps an alarm sentence, and none contains "safe", "fine", "ok" or "okay"; each new line is at most 40 words.
- **Acceptance:** Linux check 0 failures; with the real model, the example plan with one window marked open and a west wind gives `openMarkedText`, and with a 1 m/s wind from 8 directions gives `allRedText`; `p.headline` itself is unchanged everywhere (History, alerts and the tests still see the whole sentence).

## F2-C — The downwind check against a miss it never saw, and what each answer meant

- **Goal:** two pieces of evidence the repo is missing. (1) The paired-spot runs hold one Lower-risk miss (9.43 ppm) that was not used to design the downwind check; show whether the check catches it. (2) A by-answer table: when Heme said High risk, Warning or Lower risk, what was the simulated truth? Evidence only; nothing ships.
- **Points:** Research +0.5, Use +0.25. **Effort:** high. **Xcode check:** no.
- **Owns:** `model/validation/wind_shadow_paired/` (new: `README.md`, `eval.py`, `results.json`, `RESULTS.md`).
- **Honesty note to write first, in `README.md`:** this is **not pre-registered**. The judge looked first, read-only (`/home/user/f2_scratch/miss2.py`, `open.py`), and saw the result. What makes it worth reporting: the 6,000 paired-spot runs (`model/validation/paired_spots/`, results written 09:27 UTC) were made in parallel with the check (`wind_shadow/PREREGISTRATION.md`, 09:22 UTC) and were never used to design it, and the check is applied exactly as pre-registered there, with no threshold changed.
- **Steps**
  1. Reproduce the judge's numbers from `paired_spots/data/spot_scores_merge0.parquet` joined to `rooms_f1g_main_c*.parquet` (merge 0, largest `f_gen_downwind_room`, `f_house_n_open_win`, `f_wind_speed_ms` per case): 25.7 % of the 6,000 spots meet the three conditions; at 1 kg/h 1,794 Lower-risk spots, 1 at 9 ppm or more (case 2659: 9.43 ppm, estimate 0.124, largest downwind value -0.81, 3 open, wind 9.33 m/s), and with the check 1,004 Lower-risk spots, 0 at 9 ppm or more, highest truth 1.19 ppm; at 3 kg/h 927 → 442, highest truth 0.63 ppm. The script asserts these before anything else.
  2. Extend: every merged room version; the check together with the wind band at 0 and 30 degrees, applied at every turned wind (copy the band code from `wind_shadow/eval_wind_shadow.py`, which must first reproduce its own published tables); the share of Lower-risk spots kept, split by "no opening open" and "at least one open".
  3. By-answer table on the 60,000 never-seen spots (`frozen_house/data/rooms_frozen_ah.parquet`) at 3 and 1 kg/h, with the app's checks on (rule, downwind check, band 30 degrees, house gates as coded) and also the rule alone: for each answer, the count and the share with truth under 9 ppm, 9 to 70 ppm and 70 ppm or more.
  4. `RESULTS.md`: the tables; three plain sentences for Q&A (one for the caught miss, one for "when Heme says High risk, how often was the simulation at 9 ppm or more", one for "how often a Warning spot reached 70 ppm"); limits (same 6 townhouse plans as the frozen test, new spots and weather; simulation only; one new miss is one case; post-hoc).
  5. Put in your report, do not edit other files: one line each for `model/validation/README.md` and `co-app/README.md`, a replacement for the sentence "No independent miss exists to test it on" in `wind_shadow/RESULTS.md`, and one proposed app sentence of at most 25 words.
- **Acceptance:** every number in `RESULTS.md` is in `results.json`; step 1's assertions pass; the report says plainly whether the check caught the new miss in every merged version and with the band.

## F2-D — The in-person kit for eric

- **Goal:** eric can do every in-person job in one afternoon without asking what to do next, and what he writes down drops straight into the PDF. Docs only. These jobs are worth up to about +6 of 75 and no code can earn them.
- **Points:** 0 tonight; unlocks Use +2.75, Objective +1.5, SI +2. **Effort:** medium. **Xcode check:** no.
- **Owns:** `docs/standard_v2/IN_PERSON_KIT.md`, `docs/standard_v2/user_test_TEMPLATE.csv`, `docs/standard_v2/summarize_user_test.py`, `docs/standard_v2/NUMBERS_CHANGED_Dec18.md` (all new).
- **Changes**
  1. `IN_PERSON_KIT.md`, plain words, one page per job, each with time needed, what to bring, steps, and what to write down:
     - Build and run: open Xcode, build, run on the iPhone, press Cmd-U, write down the test count and any red error text. Point to `ios/XCODE_SETUP.md`.
     - User test, 5 to 8 people, 15 minutes each: one consent sentence to read aloud (a parent for anyone under 18; nothing is recorded but notes; **no generator is run**); five tasks with a pass mark each (scan one room or open the example house; place the generator; say out loud what the answer means; find a better spot on the map; find where Heme says what it can't know); time per task; where they got stuck; three things they said; five 1-to-5 ratings (easy to use, I understood the answer, I'd trust it more than a 20 ft rule alone, the wording was calm, I'd use it in an outage).
     - Interviews, 3 to 5 generator owners, 5 minutes each: how do you pick the spot today; do you know the 20 ft advice; where does the cord go in; do you have CO alarms; what would make you move it.
     - Tape-measure check: 5 distances (generator spot to the nearest wall), the app's feet against the tape, a small table, and the largest difference.
     - Wind check: a ribbon on a stick in the yard against the app's wind arrow, twice. No CO, no generator.
     - Alert check: steps to get one High risk alert on the phone and screenshot it.
     - AR check: place the generator in AR at two spots and compare with the plan.
     - Optional: show the three answers and the caution page to a firefighter or electrician and write down two things they said.
  2. `user_test_TEMPLATE.csv`: one row per tester and task, with the columns the kit names.
  3. `summarize_user_test.py` (standard library only): reads the filled CSV and prints the table for the PDF (testers, tasks passed, median time, mean ratings) and a list of quotes. It prints "no data yet" for the empty template and never makes up a row.
  4. `NUMBERS_CHANGED_Dec18.md`: every number in `docs/standard_v2/PDF_OUTLINE.md` and `VIDEO_PLAN.md` that tonight's work changed or added (the downwind check: `model/validation/wind_shadow/RESULTS.md`; the same-distance test: `paired_spots/RESULTS.md`; the test count from the latest Linux run), old value → new value → source file. Do not edit the outline or the video plan.
- **Acceptance:** the script runs on the template with `/home/user/pv/bin/python -I`; the kit has no number without a source file; no sentence claims a test result that does not exist yet.

## F2-E — Symbol and label check for the 27 SwiftUI files (wave 2, report only)

- **Goal:** find build breaks before eric presses Build. Ten packages of SwiftUI edits have never been compiled, and the Linux check skips those files.
- **Points:** 0 direct; protects about 1.5 SI points that depend on a clean build. **Effort:** high. **Xcode check:** no.
- **Owns:** `ios/linux_check/ui_lint.py`, `ios/linux_check/UI_LINT.md` (both new). Fixes nothing in the app.
- **Changes**
  1. `ui_lint.py` (tree-sitter-swift, already installed with Graphify; run with `python3 -I`): index every app declaration (types, stored properties with their defaults and order for memberwise initialisers, explicit initialisers, methods, static members, enum cases) from `ios/GenSpot/**/*.swift`. For each file the Linux check skips (`$W/logs/files.txt`, "skipped"), check every use that resolves to an app-defined name: the member exists; the argument labels match one overload or the memberwise initialiser; no required argument is missing.
  2. Also list: `.onChange(of:)` closures with one parameter; any API from a short iOS 18+ list (`MeshGradient`, `@Entry`, `Tab(` inside `TabView`, `.onScrollGeometryChange`, `.navigationTransition`, `ScrollPosition`); every `Int(` applied to a value not checked with `isFinite` in a view.
  3. Calibration: run the same check on the 29 files the Linux check does compile. They are known to build, so any finding there is a bug in the lint; fix the lint until that count is 0, and say how many kinds of call it cannot judge.
  4. `UI_LINT.md`: findings as `file:line`, what is wrong, the declaration it conflicts with, and a suggested one-line fix; then the list of things only Xcode can tell.
- **Acceptance:** 0 findings on the compiled files; every finding on the UI files was checked by hand against the declaration; the report names the owner package of each affected file so the main session can route the fix.

## F2-G — A never-seen detached house (long shot, with two gates)

- **Goal:** the frozen test has only townhouses. Try to add detached houses the model never saw. Stop early if it is not sound.
- **Points:** Research +0.5 to +0.75, Use +0.25, only if both gates pass. **Effort:** xhigh. **Xcode check:** no.
- **Owns:** `model/validation/detached_unseen/` (new).
- **Steps**
  1. **Gate 1, 45 minutes.** Look for public CONTAM project files of detached houses that are not the 6 training plans: NIST's older collection of U.S. dwellings (NISTIR 7330, on nist.gov; the 2024 release in `frozen_house/SOURCES.md` calls itself its update; confirm both). Check and write to `FEASIBILITY.md`: the download works and the terms allow use; `contamxpy` opens the files, or a documented converter does; the plans give opening positions the pipeline can use the way it does for the 2024 files; and the plans are not the same designs as the 6 training houses (compare floor area, storeys, room count and layout; if the 2024 plans were derived from them, use only other design families). If any check fails, stop and report. Do not draw a house by hand and do not edit a `.prj` to make it load.
  2. **Gate 2.** With an unmodified copy of `pipeline/`, 100 cases on one such house: 0 failed runs and finite labels. Otherwise stop and report.
  3. `PREREGISTRATION.md` before any prediction: 3 houses from at least 2 design families, 5,000 spots each with the v4 sampler and a fixed seed; the shipped model, rule and downwind check, unchanged; measures and pass marks copied from `frozen_house/PREREGISTRATION.md` (Lower risk at 70 ppm or more: 0; Lower risk at 9 ppm or more: count and the 5 worst; share of 70 ppm or more shown High risk, at 1 and 3 kg/h).
  4. Run, score, `RESULTS.md` with the tables, a pass or fail per mark, and limits (old plans, simulation only, the same simulator as training).
- **Acceptance:** `FEASIBILITY.md` exists whatever happens; the pre-registration is older than the results; `cmp` shows the pipeline copy is byte-identical; a failed mark is reported as plainly as a pass.

---

## Held for eric's yes: F2-F — The sentence "If no spot shows Lower risk, don't run it here."

- **Why it is held:** it changes the app's most common safety sentence. eric approved the same kind of change for basement homes (F1-B). He has not approved it for every home, and an earlier outside review asked for the current sentence.
- **The case for changing it:** Lower risk is now so rare (70 of 60,000 never-seen spots with every check on; none in a 30 ft yard in 20 of 24 probe runs) that for most homes this sentence means "never run your generator". Families in an outage will ignore that. CPSC's own advice is 20 ft, exhaust away, CO alarms.
- **Proposed words (eric to approve or change):** a Warning at 20 ft or more ends "Heme can't show this spot as Lower risk. Stay out of the red areas, at least 20 ft out, with the exhaust pointed away. Keep a CO alarm on." Under 20 ft: "Move it at least 20 ft from the house, out of the red areas, with the exhaust pointed away. Keep a CO alarm on." Under the map: "No lower-risk spot in this yard. The map still shows where High risk is: stay out of the red areas, at least 20 ft out, exhaust pointed away. Keep working CO alarms on."
- **If eric says yes:** owns `Services/COPredictor.swift`, `Services/PredictionWorker.swift`, `GenSpotTests/NoGreenYardTests.swift` (new). Change `warningAdvice`, `warningAdviceUnder20ft` and `noLowerSpot`; keep `noLowerSpotStep` as a constant so F2-A and F2-B still compile, and update their endings in a second pass. **Effort:** high. **Points:** SI up to +0.5. The caution page row (`Views/SafetyView.swift:33`) must change in the same pass.

## Not packages: follow-ups for the main session

- After F1-I reports: the caution page's Warning row (`Views/SafetyView.swift:33`) is 55 words and still says the old sentence to basement homes. Shorten it, and settle its last sentence with F2-F.
- After F2-C reports and F1-E has finished: add its one-line pointers to `model/validation/README.md` and `co-app/README.md`, fix the "No independent miss exists" sentence in `wind_shadow/RESULTS.md` with a dated note, and consider its app sentence for `Services/HemeFacts.swift` (then re-run `app_claims/check_claims.py`).
- After every package lands: one full Linux check, then `graphify update .` once.
- Only eric: the list in `F2_fable.md` section 5.
