# F1 judge report: Heme (Standard track), app + repo only

Judge: Fable, Dec 18 2026. Read-only on app code and docs. Paths are relative to `co-app/ios/GenSpot/` unless they start with `model/` or `docs/`. Four wave-7b workers were editing while I read, so line numbers can be off by up to about 20 lines; function names are given where it matters.

## 1. Scores

| Criterion | As it stands | Ceiling after the F1 plan | Biggest gap |
|---|---|---|---|
| Objective & Relevance (10) | 7.5 | 8 | The national need is sourced in `docs/HOW_IT_WORKS.md:15-18`, but nothing in the app says why placement matters, and the repo has no local or community evidence. |
| SI Solution (20) | 16 | 18 | The pipeline is real and complete, but the answer is almost always Warning, the AI's proven strengths are hidden from the user, and three waves of screen changes have never been compiled in Xcode. |
| Research & Accuracy (15) | 11.5 | 13 | Honest and unusually thorough for a school team, but every truth value is a simulation, and the one known blind spot (wind shadow, estimate 100-200 times too low) has no check of its own. |
| Safety (10) | 8.5 | 9.5 | No path to green inside 20 ft found. Gaps: "BEST SPOT" over-promises, the blind spot above, and wording that tells some families never to run a generator. |
| Use & Validation (10) | 4.5 | 5.5 | No user evidence in the repo and no real CO measurement. 661 software tests prove consistency, not usefulness. |
| Originality & Creativity (10) | 8 | 9 | LiDAR scan + trained surrogate + per-room answer + yard map is new. The app never shows the moment where it beats a distance rule. |
| Process & Learning (15) | not assessable | | App-side evidence: `docs/AI_TOOLS_LOG.md`, three pre-registrations, failed rounds 5-6 reported. The log shows AI agents wrote nearly all code; it still has `[eric: confirm ...]` placeholders. |
| Video (10) | not assessable | | |

**(a) As it stands: 56 / 75 = 75 / 100.**
**(b) Realistic ceiling after the code and doc fixes in `F1_plan.md`: 63 / 75 = 84 / 100.**
With eric's own user testing written up, and one real measurement or tracer test, about 66 / 75 (88). Code cannot buy those points.

Codex's 83 is too generous in two places: Use & Validation 9/10 (there is no user or real-world evidence at all) and SI Solution 19/20 (the current screens are unbuilt and the answer is rarely actionable).

## 2. Top deductions, with evidence

1. **The usual answer is "Warning", and Warning gives a family nothing to act on (SI, Use).** With every check on, Lower risk went to 0.4 % of all never-seen spots at the default size (`model/validation/frozen_house/RESULTS_rates.md:88`, table row "3 | + house gates + band 30 deg"). Every Warning ends "If no spot shows Lower risk, don't run it here." (`Services/COPredictor.swift:205-211`). The yard map paints all Warning squares one flat yellow (`Views/Components/SpotMapView.swift`, `SpotHeat.score`, ~718-727), so two Warning spots cannot be told apart. The repo's own comparison says the AI's edge is room numbers, ranking and the High risk warning, not Lower risk (`model/validation/round3_v4/ai_vs_plume/results.md`, "Verdict" 1-2). The app hides the first two on Warning and never states the third.
2. **Homes that can never get green are told, in effect, never to run a generator (SI, Safety wording).** A basement, or more than 13 rooms, blocks Lower risk for the whole yard (`Services/GreenGates.swift`, `basementBlock` ~142-153, `blocksForUntestedHouse` ~195-201). Their Warning headline still says "Move it farther from the house ... If no spot shows Lower risk, don't run it here." (`GreenGates.headline` ~504-506 → `SafetyRules.adviceForWarning`, `COPredictor.swift:208-216`). No spot can ever show it. A large share of U.S. homes have basements. This is a dead end, and advice people will ignore.
3. **The known blind spot is described in the repo but not guarded, and the app's sentence about it explains nothing (Research, Safety).** See section 4a. `RESULTS_rates.md:138-140` says the wind band does not catch it and "only the basement gate happens to remove it". `Views/SafetyView.swift:31` gives "2 of 20,736 at 9 ppm or more did" with no ppm, no distance, no cause.
4. **"BEST SPOT" claims more than the model can know (Safety).** It ranks green squares by "least estimated ppm" with a tie tolerance of 1e-9 ppm (`Services/BestSpotExplain.swift:34, 39-51`). Green already needs an estimate under about 0.07-0.13 ppm, the model's floor is 0.05 ppm and its typical error is 2.3 times (`frozen_house/RESULTS.md:78`). So "Lowest estimated indoor CO of the 12 lower-risk spots" (`BestSpotExplain.swift:81`) reports noise as a reason. The pick is one 1.5 m square with no margin for a person pacing it off: a plan-placed spot is treated as exact (`App/AppState.swift:98-99`, "the plan is exact"), while an AR-placed one gets 1 m of doubt.
5. **No AI explanation and no sources in the app (SI, Research, Objective).** The page titled "Stays cautious" with caption "HOW HEME WORKS" (`SafetyView.swift:15`) does not say how it works. Its test rule is one 170-word paragraph of numbers in caption type (`SafetyView.swift:31`). It is reachable only from the bottom of Results (`Views/ResultsView.swift:84-87, 141-154`) and from History (`Views/HistoryView.swift:100-103`), never from Home, Scan or Place. Sources exist only in `docs/JUDGE_QA.md:56-73`.
6. **The app never shows its edge over the 20 ft rule when it matters (Originality).** The only mention is inside that paragraph ("A plain 20 ft rule would have passed 268 of the 8,573"). A red answer at 30 ft says nothing about having passed the 20 ft rule (`Services/CoreMLPredictor.swift`, `predictOrThrow`, `.higher` headlines ~526-536).
7. **Unbuilt screens (SI).** Waves 6, 7 and 7b changed SwiftUI files that only compile in Xcode; the last Xcode build was waves 1-5. `docs/HOW_IT_WORKS.md:11` still says 470 Linux tests (now 661).
8. **Metric weather for U.S. families (SI, Use).** "WIND 1.9 M/S ... 2°C" (`Services/NorthSafety.swift:291`), sliders in m/s and °C (`Views/PlaceGeneratorView.swift:809, 823, 840`), 3D tag (`Views/Components/HouseSceneBuilder.swift:858-860`), History (`Model/PredictionHistory.swift:388-390`), scan errors in m² (`Services/GreenGates.swift:61-62`). Distances are already in feet.
9. **Evidence base is thin and all simulated (Research; not fixable in code).** About 4 independent detached designs for development, 3 townhouse families for the frozen test, no never-seen detached house, truth = NIST CONTAM plus the team's own plume formula. Typical worst-room error 2.3 times, 1 in 10 over 17 times.
10. **No front door to the repo (Research).** `co-app/README.md` does not exist; `model/validation/README.md` lists rounds 1-3 only, not the frozen test, red-sooner or the failed rounds 5-6.

## 3. Bugs and flaws found, worst first

1. **Dead-end advice for no-green homes.** Deduction 2. Files: `GreenGates.swift` (`headline`), `COPredictor.swift:205-216`, `Services/PredictionWorker.swift` (`finalAnswer`). Not a wrong colour; wrong words.
2. **Wind-shadow blind spot has no gate.** Deduction 3. A caution-only check looks feasible (section 4a).
3. **BEST SPOT ranks on sub-resolution differences and has no placement margin.** Deduction 4.
4. **Pictures and AR read the uncapped answer.** Results shows `state.shownPrediction` (green capped to Warning once the forecast is stale, `AppState.swift` ~769-781), but the flat plan (`Views/Components/HousePlanView.swift:44, 233`), the 3D scene inputs (`Views/Components/HouseScene3D.swift:612`, `Views/Components/Airflow3DView.swift:61-69`) and the AR green discs (`Views/ARPlaceView.swift:683`) read `state.prediction`. In the short window before the recompute lands, the picture can show green rooms or discs under a Warning headline. Narrow, but it is two answers on one screen.
5. **Safety page from History has no way back.** `HistoryView.swift:102` sets `state.step = .safety`; the page then shows with no tab selected and no Back (`App/RootView.swift:118-124`). The `dismiss()` at `SafetyView.swift:66` does nothing there.
6. **Home promises what the app marks as illustration.** "SCAN · PLACE · SEE THE AIRFLOW" (`Views/HomeView.swift:70`) against the tag "AIRFLOW AND GLOW ARE ILLUSTRATIVE" (`Airflow3DView.swift:37`).
7. **Stale comments and docs.** `CoreMLPredictor.swift`, `spotLevel` doc comment and nearby (~588, 612, 733, 805-806, 824): "High risk (9 ppm or more)", though red starts at 3 ppm. `docs/HOW_IT_WORKS.md:11` (470 tests) and `:49` (diagram says 533,329 room rows; model 3.0 used 1,152,807, `model/feature_order.json` `n_rows`). `docs/JUDGE_QA.md:61` calls TN 1637's house "manufactured"; `HOW_IT_WORKS.md:83` says "one-story".
8. **Unused entry point.** `AppState.openSafety()` (`AppState.swift:56`) has no callers.

Checked and found sound: no green inside 20 ft in any view (spot, map, 3D, plan, AR, History); NaN never green; model failure shows no verdict; stale green on resume is fixed (`RootView.swift:30-34`, `AppState.appBecameActive`); the "Based on" line is in Results (`ResultsView.swift:432-440`); the in-app numbers at `SafetyView.swift:31` and `limitLines` match `red_sooner/k_table.md`, `frozen_house/RESULTS.md` and `RESULTS_rates.md`. I did not re-run the 661 tests.

## 4. The five questions

**(a) The "2 of 20,736".** From `model/validation/frozen_house/RESULTS.md:53-61` (1 kg/h, never-seen townhouses):

| House | Distance | Wind | Weather, openings | Simulation | Heme's estimate |
|---|---|---|---|---|---|
| AH-A_(1) | 7.8 m (26 ft) | 3.4 m/s, generator downwind of the house | 30 °C out, 34 °C in, 3 open (one a door) | 10.1 ppm | 0.11 ppm |
| AH-C_(2) | 8.6 m (28 ft) | 2.6 m/s, generator downwind of the house | 32 °C out, 33 °C in, 4 windows open | 22.2 ppm | 0.10 ppm |

Both sat in the house's wind shadow on a hot day with windows open; the estimate was 100-200 times too low. Neither reached 70 ppm. With the app's extra checks, the wind band removes the first; the second survives until the basement gate, which only applies because that NIST plan has a basement (`RESULTS_rates.md:110-116`). At the default size (3 kg/h) and at 1.5 kg/h there were no such calls at all; at 0.45 kg/h the second spot appears again at 9.97 ppm.

Is the wording honest? Yes. Is it clear? No. `SafetyView.swift:31` gives the count only, mid-paragraph. A judge will ask "what were they, and what did you do about it". The repo can answer the first; nothing answers the second.

I ran one exploratory check on **development data only** (`/home/user/f1_scratch/dev3.py`, reads `round3_v4/predictions/v4_spots.parquet` and `data/features/rooms_v4.parquet`): all 7 development misses have the generator downwind of every room (`f_gen_downwind_room` ≤ -0.8 for all rooms), 2-4 openings open, indoor within 3 °C of outdoor, 6.8-7.6 m out. A check "generator downwind of every room, wind at least 0.5 m/s, at least one opening open" removes 7 of 7, and 8,731 of 19,625 development greens (44.5 %). I did not run it on the frozen houses, so that test can still be pre-registered (plan package F1-D).

**(b) Does "BEST SPOT" over-promise?** Yes: deduction 4. The honesty lines under it are good ("Dangerous CO levels are still possible"), but the superlative and its stated reason are not supportable. Rename to "SUGGESTED SPOT" and rank first by how many neighbouring squares are also green (room for error). Codex's "LOWEST PREDICTED RISK" keeps the same unsupportable "lowest".

**(c) Sources and "How Heme's AI works".** Worth it: about 2.5 points across SI, Research and Objective. It also lets the 170-word paragraph leave the caution page, so the design gets calmer, not busier. Where: one new page, opened by a quiet link from the caution page and from Home. Four one-line steps, what the tests showed, where it was wrong, sources at the bottom.

**(d) "Compare two spots".** Not now. Most answers are Warning with the number hidden on purpose, so a side-by-side has nothing honest to show; "B is lower than A" on two yellow spots reads as an okay, which the spec forbids; the existing data has one spot per weather case, so pairwise ranking under the same weather has never been tested; and it is a new SwiftUI screen nobody can compile here. Cheaper and safer: one line under the map ("same distance, different answer") plus a simulator test of same-distance pairs (F1-C, F1-G).

**(e) Is the edge over 20 ft shown at the moment that matters?** No: deduction 6. Add one line under the headline when a spot is past 20 ft and still High risk.

## 5. Codex's ideas, one by one

| Idea | Verdict | Why |
|---|---|---|
| Sourced line on why placement matters | Accept | On the new page, not on Home. |
| "How the AI works" explanation | Accept | F1-A. |
| Explain the 2 of 20,736 | Accept | In the app (F1-A), in docs (F1-E), and test a guard (F1-D). |
| In-app references | Accept | F1-A; only links already in the docs. |
| Accuracy per emission rate | Already done | `round3_v4/size_rates.md`, `frozen_house/RESULTS_rates.md`. Surface one line. |
| Controlled comparison with the distance rule | Already done | `baseline_compare/README.md`, `frozen_house/RESULTS.md` §3. Surface it in Results (F1-C). |
| How training and test houses were separated | Already done | `HOW_IT_WORKS.md` stage 6, leakage audit. |
| What simulation testing can establish | Accept | One paragraph in docs (F1-E). |
| "Cannot reproduce the simulations" | Reject as stated | `pipeline/README.md` has commands, seeds and hashes. The real gap is no front-door README (F1-E). |
| "BEST SPOT" → "LOWEST PREDICTED RISK" | Adapt | "SUGGESTED SPOT" plus a sturdier pick. |
| Justify ML over a formula; why XGBoost | Adapt | The repo's honest answer is "a formula does as well for Lower risk". Say so; add two Q&A entries (F1-E). |
| A case where the AI changes a placement | Adapt | Same-distance line (F1-C) and a paired simulator test (F1-G). |
| Feature comparison with consumer tools | Already done | `docs/JUDGE_QA.md` question 15. GenCheck/GenDash are not sourced in the repo: don't add them unsourced. |
| "Compare two spots" | Reject for now | Section 4d. |
| AR alignment, notification delivery | eric only | Needs the phone. |

## 6. For eric

1. Your app is careful and honest, but it almost always says "Warning", and Warning doesn't tell a family what to do next. That is the biggest thing holding it back.
2. If a home has a basement, Heme can never show green, yet it still says "if no spot shows Lower risk, don't run it here". That means "never run it". I wrote calmer, true words for that case; you need to say yes or no to them.
3. Twice in the townhouse test Heme said Lower risk where the simulation gave 10 and 22 ppm. Both times the generator was downwind of the house on a hot day with windows open. Say that plainly in the app, and let the workers test a new check for it.
4. "BEST SPOT" promises too much: it picks one small square using differences the model can't really see. Call it "SUGGESTED SPOT" and pick a spot with green all around it.
5. Show your win over the 20 ft rule on the Results screen itself, for example "Past 20 ft and still High risk".
6. Add one short page, "How Heme's AI works": four steps, what the tests showed, where it was wrong, and the sources. Link it from Home. The wall of numbers on the caution page moves there and gets cut down.
7. Don't build "Compare two spots" now. Most answers are Warning with no number, so there is nothing honest to compare yet, and it is risky to add a screen nobody can build here.
8. Show wind in mph and temperature in °F. Families here don't think in m/s and °C.
9. Build it in Xcode and run it on your phone before more is added. Three rounds of screen changes have never been built there.
10. The points you are still missing come from things only you can do: test it with real people and write down what happened, and be able to explain every part yourself, because your own log shows AI wrote most of the code.
