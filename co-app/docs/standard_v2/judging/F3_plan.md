# F3 plan: 2 short packages for Opus 5.5 workers, plus 2 held for eric

Written by the F3 judge (Fable), Dec 18 2026. Evidence for every item is in `/home/user/audit/F3_fable.md`. Probe logs: `/home/user/f2_scratch/f3_probe_map.log`, `f3_probe_head.log`.

**After these two packages, stop coding.** The app scores 62.25 of 75 (83). Code and docs can reach 63 (84). F3-A and F3-B are worth +0.5 of 75 together; the held F2-F is worth +0.25 after eric's yes. Nothing else in code is worth a package. I looked at a what-if line, background refresh, naming the yard edge to drag, and changing the High risk headline when the whole map is red, and left them out: each is worth under 0.1, and each adds unbuilt screen code or needs a phone to check.

## Rules for both packages (unchanged from F2)

- Frozen, never touch: model 3.0 and its 30 inputs, the 9 ppm line, m9, k = 3, every green gate (a change may only remove green), the 20 ft floors (6.4 m, 7.4 m in AR), no "safe" in shown text, the CO-alarm + 911 line on every screen, no real-world claims, scans stay on the phone, minimal calm dark screens.
- No Xcode and no phone. Verify with the Linux check (`W=/home/user/lc_<id> bash /mnt/project-files/co-app/ios/linux_check/run.sh`, 0 failures) and by re-reading every SwiftUI edit (braces, iOS 17 APIs only, labels checked with `graphify def NAME`). Then run `ios/linux_check/ui_lint.py` once on the changed view file.
- Edit only the files your package owns. The two packages share no file, so they run in parallel.
- Never invent a number. Every number shown must come from a file you name in your report.
- Use the Graphify map before reading code. Do not run `graphify update`, `extract` or `label`.
- Python: `/home/user/pv/bin/python -I`. Never edit an existing validation result; add a dated note under it.
- Report: every shown string added or changed (old → new), every test line changed, and what eric must look at in Xcode.

**Xcode check needed later:** F3-A (one small SwiftUI edit). F3-B: build only.

---

## F3-A — The line under the map tells the truth when north is not set, and never names a distance the map can't reach

- **Goal:** fix the three wording bugs the probe found. Words only. No level, gate, number or map square changes.
- **Points:** SI +0.25. **Effort:** high (shown safety wording), about 45 minutes. **Xcode check:** yes.
- **Owns:** `Services/NextStep.swift`, `Views/ResultsView.swift`, `GenSpotTests/NextStepTests.swift`, `GenSpotTests/NextStepSweepTests.swift` (new).
- **Evidence:** north not set: the yard was all red in 8 of 12 probe runs and the screen said "Every spot in your yard is High risk in this weather ... Check again when the wind changes"; in the other 4 it blamed an open window (3) or said "Try farther out" (1). One "past your yard" case said 63 ft while the yard stops at 60 ft (`Model/Inputs.swift:364`).
- **Changes**
  1. `NextStep.swift`, new, pure:
     - `static let northUnknownText = "\(NorthSafety.mapCaptionSpoken) It shows no Lower risk until north is set: tap Set north above. Keep working CO alarms on."` (`NorthSafety.mapCaptionSpoken` is "The map is the worst of 8 wind directions, because north isn't set.")
     - `static let missingDirectionText = "\(GreenGates.missingDirectionReason) Check again when the forecast updates. Keep working CO alarms on."`
     - `static let exampleAllRedText = "With Heme's example weather, every spot in your yard is High risk. That is not tonight's weather: get the live forecast below. Keep working CO alarms on."`
     - `static func sweepLine(northKnown: Bool, cause: Prediction.SweptWind.Cause?, allRed: Bool) -> String?`, first match wins: `!northKnown` → `northUnknownText` (north only, not the cause: an old answer may still carry `.northUnknown` just after north was set, and the Set north link is gone by then); cause `.directionMissing` → `missingDirectionText`; cause `.exampleWeather` and `allRed` → `exampleAllRedText`; otherwise nil.
  2. `ResultsView.spotSection` (about 575 and 645 to 670): work out `let sweep = NextStep.sweepLine(northKnown: state.house.isNorthKnown, cause: p.sweptWind?.cause, allRed: counts.rated > 0 && counts.red == counts.rated)`. In the `if let best { } else if state.usingDemoHouse { } else if allRed { } else if state.canShowLowerRisk { }` chain, add `else if let sweep { Text(sweep) ... }` **after the demo-house branch and before `allRed`**, in the Warning colour (`Theme.color(for: .cantTell)`), with the same font and modifiers as the neighbouring lines. When it shows, neither `allRedText` nor `noSpotLine` shows. The `forecastOffer` block stays where it is. Nothing else in the file changes.
  3. `NextStep.yard` (lines 50 to 62): a green square past the yard counts for `nearestGreenOutsideFeet` only when it also lies inside the largest yard the map allows: `SpotHeat.yardRect(YardExtent(top: YardExtent.maxMeters, bottom: YardExtent.maxMeters, left: YardExtent.maxMeters, right: YardExtent.maxMeters), house: house).contains(p)`. So the feet shown are never more than the edges can be dragged to.
  4. `NextStep.noGreenLine` (lines 95 and 96): swap the two branches, so a yard that does not reach the green floor gets the yard-too-small line before the open-window line. Update the doc comment's order.
- **Tests**
  - `NextStepSweepTests.swift`: `sweepLine` for every cause, with north known and not, all red and not (north not known wins over everything; cause `.northUnknown` with north now known gives nil; example weather only when all red; nil for a live forecast with north known and no sweep); each new string keeps an alarm sentence, is at most 40 words, has no "safe", "fine", "ok" or "okay", and does not contain "when the wind changes"; a synthetic zone with its only green square 62 ft out gives `nearestGreenOutsideFeet == nil`, and one at 45 ft still gives 45 or 46; with the real model, the example plan with north cleared (`planNorthDeg = nil`, `northSource = .unknown`) and a west wind gives a map with no `.lower` square, and `sweepLine` returns `northUnknownText`.
  - `NextStepTests.swift`: change only the lines that pin the old order of the open-window and small-yard branches, and list them.
- **Acceptance:** Linux check 0 failures; `ui_lint.py` 0 findings on `ResultsView.swift`; `allRedText`, `beyondYardText` and `openMarkedText` are byte-identical to today; `p.headline` is unchanged everywhere.
- **For eric in Xcode:** clear north on a scan (or use an old one), open Results, and check the line under the map says to set north.

## F3-B — The "Lower risk is rare" sentence matches the result files

- **Goal:** one shown sentence and four doc sentences say something the repo's own tables support. No app logic changes.
- **Points:** Research +0.25. **Effort:** medium, about 40 minutes. **Xcode check:** build only.
- **Owns:** `Services/HemeFacts.swift`, `GenSpotTests/F2HTests.swift` (one test), `model/validation/app_claims/check_claims.py` and `CLAIMS.md`, `README.md` (line 73), `docs/HOW_IT_WORKS.md` (lines 178 and 288), `docs/JUDGE_QA.md` (line 95), comments only in `Services/WindShadowGate.swift` (lines 13 to 16) and `App/AppState.swift` (lines 85, 408, 576, 580, 783, 785, 1220).
- **Evidence:** "Expect Warning most of the time: ... 70 of 60,000 spots got Lower risk." But `model/validation/wind_shadow_paired/RESULTS.md:94-100` (same spots, same size, every check on) says High risk 39,181, Warning 20,749, Lower risk 70. And only 22,455 of the 60,000 spots are at 20 ft or more (the judge's count from `model/validation/frozen_house/data/rooms_frozen_ah.parquet`, `merge_id == 0`, one row per house and case, `f_gen_dist_house_m >= 6.1`); all 70 are on AH-A (2), which has 3,851 such spots.
- **Changes**
  1. `check_claims.py`: add checks that recompute, from the parquet and the two `results.json` files: spots at 6.1 m or more = 22,455; GREEN = 70 in `q3|merge0|rule+check+house_blocks+band_north30`; all 70 on one house (the per-house table in `wind_shadow/RESULTS.md`, or recomputed); RED 39,181 and YELLOW 20,749 in `step3_by_answer_frozen["q3|merge0|app_checks_k3"]`. If your count differs from 22,455, stop and report the difference; do not ship a number you did not recompute.
  2. `HemeFacts.cautionLowerRare` → `"Lower risk is rare: in simulated tests at the default size, 70 of 22,455 spots at 20 ft or more got it, all on one house plan."` (24 words). Rewrite its doc comment with both sources and the note that 6.1 m is the rule's 20 ft floor.
  3. `F2HTests.testCautionPageSaysLowerRiskIsRare`: pin the new prefix "Lower risk is rare", "70 of 22,455", "simulated", at most 25 words; assert it does not contain "Expect Warning".
  4. Docs: `README.md:73` → "The estimate can be several times off, so Heme is cautious: Lower risk is rare (70 of 22,455 never-seen spots at 20 ft or more at the default size), and most answers are High risk or Warning." Quote the new sentence in `HOW_IT_WORKS.md:178` and `JUDGE_QA.md:95`. In `HOW_IT_WORKS.md:288` replace "Heme already answers Warning almost everywhere" with the by-answer counts (39,181 High risk, 20,749 Warning, 70 Lower risk of 60,000, spots from 2 ft to 66 ft out). Add one Q&A line to `JUDGE_QA.md`: "Why did the demo show green if it is 70 of 60,000?" with the answer: most test spots were closer than 20 ft, and four of the six test plans have a basement-level floor, so the rule blocks them; on the one plan that could get green it was 70 of 3,851 spots at 20 ft or more.
  5. Under `model/validation/wind_shadow/RESULTS.md` add one dated note (do not edit line 138): the phrase "answers Warning almost everywhere" is loose; see the by-answer table in `../wind_shadow_paired/RESULTS.md`.
  6. Comments only: `WindShadowGate.swift:15` now says the check later caught one miss it was not built on (`model/validation/wind_shadow_paired/`), post-hoc, one case. `AppState.swift`: "BEST SPOT" → "SUGGESTED SPOT", "Try the best spot" → "Try the suggested spot".
- **Acceptance:** `check_claims.py` passes with the new checks and `CLAIMS.md` is regenerated; Linux check 0 failures; `grep -rn "Expect Warning most" co-app --include=*.swift --include=*.md` finds only history files and the dated note.

---

## Held for eric's yes: F2-F — "If no spot shows Lower risk, don't run it here."

Unchanged from `F2_plan.md`. Still recommended: yes. Worth SI +0.25. Two notes from this round for whoever builds it:

- `GreenGates.withNoGreenHomeEnding` only acts when the headline contains `SafetyRules.noLowerSpotStep` (`Services/GreenGates.swift:235`). If the new endings drop that sentence, basement homes silently lose their own ending. Re-point the guard and keep `NoGreenHomeTests` green.
- The new ending also fixes finding 7 (a plain Warning on the downwind side saying "Move it farther"), because it no longer promises that farther helps. `WindShadowGate.advice`, `NextStep.beyondYardText` and `NextStep.openMarkedText` carry the old sentence too: update them in the same pass.

## Held for eric's answer: F3-C — One local fact on the "How Heme's AI works" page

- **Why it is held:** it needs eric's city or county (one word from him), and the fact must be real.
- **What:** one line after `HemeFacts.why` with a number, a year and a source a judge can open (a state health department, CPSC, the National Weather Service or a named news report on a local outage and its CO poisonings). The same line goes in `docs/HOW_IT_WORKS.md` with its URL, and `check_claims.py` gets the URL and the quoted number. If no citable local source is found in 30 minutes, add nothing and say so.
- **Owns:** `Services/HemeFacts.swift` (after F3-B has landed), `GenSpotTests/HemeFactsTests.swift`, `docs/HOW_IT_WORKS.md` (the need paragraph), `model/validation/app_claims/`. **Points:** Objective +0.25 to +0.5. **Effort:** medium.

## Not packages

- After both packages land: one full Linux check, then `graphify update .` once, then add one line to `OVERNIGHT_Dec18.md`.
- Only eric: the checklist in `F3_fable.md`, section 5.
