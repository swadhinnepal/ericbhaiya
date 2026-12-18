# F2 judge report: Heme (Standard track), app + repo only, round 2

Judge: Fable, Dec 18 2026, about 10:00 to 10:45 UTC. Read-only on app code and docs. Paths are relative to `co-app/ios/GenSpot/` unless they start with `model/`, `docs/` or `/home`. F1-E and F1-I were still writing while I read, so their files (`Services/HemeFacts.swift`, `Views/SafetyView.swift`, `Services/GreenGates.swift`, `Views/RoomEditorView.swift`, `Services/SharedWalls.swift`, the docs) may have moved on by a few lines.

How I checked: read every new or changed file from tonight; parsed all 98 Swift files with tree-sitter (0 syntax errors); checked that the components, constants and argument labels used by tonight's new screen code exist (not F1-I's edits, which were still in progress); read the lead's Linux run (725 tests, 0 failures, 1 skipped, started 10:01 UTC, so before F1-I finished); and ran one probe of my own in a private copy of the harness (`/home/user/lc_F2judge/pkg/Tests/GenSpotTests/F2ProbeTests.swift`, log `/home/user/f2_scratch/probe.log`, nothing written to the app tree).

## 1. Scores

| Criterion | Round 1 | (a) As it stands | (b) Most that code and docs can reach | (c) With eric's in-person work too | Biggest gap now |
|---|---|---|---|---|---|
| Objective & Relevance (10) | 7.5 | 8.0 | 8.0 | 9.5 | No local or community evidence. Only eric can get it. |
| SI Solution (20) | 16 | 16.5 | 17.5 | 19.0 | Ten packages of screen changes have never been compiled in Xcode. Lower risk is now close to unreachable, and two common endings give advice that can't work. |
| Research & Accuracy (15) | 11.5 | 13.0 | 13.5 | 13.75 | Every truth value is still a simulation. No never-seen detached house. |
| Safety (10) | 8.5 | 9.0 | 9.5 | 9.5 | The downwind Warning tells people to "move it farther", which does not change that answer. |
| Use & Validation (10) | 4.5 | 5.0 | 5.5 | 8.25 | No user has tried it. No real measurement. |
| Originality & Creativity (10) | 8 | 8.75 | 9.0 | 9.0 | Mostly earned. The same-distance test and the on-screen "Past 20 ft" line did the work. |
| **Total (75)** | **56** | **60.25** | **63** | **69** | |
| **Out of 100** | **75** | **80** | **84** | **92** | |

Process & Learning (15) and Video (10) are still not assessable from the app.

100 is not reachable. About 6 of the 75 points need things this project cannot have: a real CO measurement (no generator may be run), a never-seen detached house (none exists in NIST's release), and an outside safety review.

The round-1 ceiling estimate (84) still holds. Tonight's work took the app from 75 to 80; the rest of the way to 84 is in `F2_plan.md`.

## 2. What I found, worst first

### New findings

1. **With one window or door marked open, Lower risk is gone, and the app's words point the wrong way (Safety, SI).** The downwind check blocks every spot that is downwind of the whole house when an opening is open. Those are almost the only spots the model ever rates low. My probe (the 5-room example plan with every home question answered, 6 forecasts, 2 generator sizes, 2 kinds of north): with 1 or 3 openings marked open, the default 30 ft yard had **0 green squares in 47 of 48 runs** (2 squares in the other), and the full 60 ft grid had 0 in 45 of 48. The paired-spot data agrees: at 3 kg/h, of 707 plain-rule Lower-risk spots with an opening open, the check removes 485 (`/home/user/f2_scratch/open.py`), and the wind band removes most of the rest. Yet the headline for such a spot ends "Move it farther from the house ... If no spot shows Lower risk, don't run it here." (`Services/CoreMLPredictor.swift:555` → `Services/GreenGates.swift:540` → `Services/COPredictor.swift:213`). Moving farther out on that side never clears this check. Nothing on screen says that a marked-open window is what removed green.
2. **Lower risk is close to unreachable in a normal yard, and the default yard hides the little there is (SI, Use).** Same probe, every window closed: the 30 ft yard (the default, `Model/Inputs.swift:365`) had 0 green squares in 20 of 24 runs, while the 60 ft grid had green in 18 of 24. The line under the map only says "Try farther out (drag the yard edges)" (`Services/COPredictor.swift:140`, shown from `Views/ResultsView.swift:673-687`). It never says that green exists a known number of feet out. The repo's own count says the same thing: 70 of 60,000 never-seen spots are Lower risk with every check on, all on one house (`model/validation/wind_shadow/RESULTS.md`, "The cost in plain numbers").
3. **In light, shifting wind the whole yard is High risk and the words are a dead end (SI).** Probe, 1 m/s from changing directions: every square of the 30 ft yard was red in 12 of 12 runs, and with size "Not sure" every square out to 60 ft in 6 of 6. The headline still ends "Try a spot farther from the house" (`Services/CoreMLPredictor.swift:536-545`) above a map titled "Where to put it instead" (`Views/ResultsView.swift:555`).
4. **For most homes the final instruction is "don't run it here" (SI, Use; a decision for eric).** Findings 1 to 3 together mean the usual map is red and yellow with no green, and every Warning then ends with `SafetyRules.noLowerSpotStep` (`Services/COPredictor.swift:210`). F1-B fixed this for basement and 14+ room homes only. For everyone else it still reads as "never run your generator", which families in an outage will ignore. This is the same deduction as round 1, number 1, and it is now the largest one left that words can change.
5. **A Warning headline with a reason is 55 to 70 words in 22 pt type (SI, design rule "minimal calm screens").** `Views/ResultsView.swift:426` shows the whole `p.headline` in `.gsLead`. The downwind Warning is 62 words; the basement one is 55. The picture and the map are pushed off the first screen.
6. **One more miss exists, and nobody has written down that the new check catches it (Research).** `model/validation/paired_spots/RESULTS.md`, Measure 4: at 1 kg/h the plain rule called a 9.43 ppm spot Lower risk (pair 1,329, AH-B (2), 25 ft, wind 9.3 m/s, estimate 0.12 ppm). This spot was produced in parallel with the downwind check and was not used to design it. I checked it read-only (`/home/user/f2_scratch/miss2.py`): the largest `f_gen_downwind_room` is -0.81 and 3 openings are open, so the shipped check blocks it. With the check, the Lower-risk spots left in those 6,000 runs top out at 1.19 ppm (1 kg/h, 1,004 spots) and 0.63 ppm (3 kg/h, 442 spots). `model/validation/wind_shadow/RESULTS.md` ("Limits") still says "No independent miss exists to test it on". That is now out of date, in the project's favour.
7. **The caution page's Warning row still tells every home "If no spot shows Lower risk, don't run it here" (wording).** `Views/SafetyView.swift:33`, 55 words in caption type. For a basement home it contradicts the new headline. F1-I owns this file tonight, so it is a follow-up, not a package.
8. **Stale comments where a judge will look (Research, small).** `Services/CoreMLPredictor.swift:873` and `:892` still describe red as "reaches 9 ppm" (red starts at 3 ppm); `:352` and `:1030` say "BEST SPOT"; `App/AppState.swift:85, 576, 783-785` say "Try the best spot". The README sends readers to `CoreMLPredictor.swift` for the rule.
9. **Small:** `AppState.openSafety()` still has no callers (`App/AppState.swift:56`). The "How Heme's AI works" and caution sheets close by dragging only, with no Close button (`Views/HowItWorksView.swift`, `Views/HomeView.swift:44-49`); VoiceOver's escape gesture still works.

### Checked and found sound

- **The downwind check's wiring cannot hide a red or apply twice in a harmful way.** Red is decided before the check everywhere. For the spot it runs last in `spotGateReason` (`CoreMLPredictor.swift:634-690`); for the map, gate 6 still works out every indoor-temperature end before the check is applied (`:775-812`), then the turned winds, then the hours (`windShadowCapped`, `:847-866`). `WindShadowGateTests` pins all of this, including the High-risk-at-a-temperature-end case.
- **Spot and map agree.** Each forecast hour is run for the spot with its own check (`PredictionWorker.swift:305-325`), so an hour that blocks becomes the spot's worst hour, the same hours the map takes the worst over.
- **The suggested spot is only ever a square that passed every check**, and the pick prefers green all round (`SpotMapView.swift:797-852`, `BestSpotExplain.swift:53-66`).
- **Build risk, as far as reading can tell:** the components and constants that tonight's code in `HowItWorksView`, `SafetyView`, `HomeView`, `ResultsView` and `RuleCompare` calls all exist, and the labels I checked match (`QuietLink`, `ScreenTitle`, `MonoCaption`, `HemeLinkRow`, `USUnits`, `SpotHeat`, `BestSpotExplain`); I did not check F1-I's edits to `RoomEditorView`; the Xcode project uses synced folders, so the 5 new files join the build by themselves; `USUnits` conversions are right (1.9 m/s → 4 mph, 2 °C → 36 °F) and guarded against bad numbers.
- **Docs:** `co-app/README.md` exists and its evidence list is in a sensible order; `model/validation/app_claims/CLAIMS.md` reports 62 PASS, 0 FAIL; `docs/HOW_IT_WORKS.md:11` now says honestly which waves are not built in Xcode.
- **Pre-registrations** for the downwind check and the paired-spot test are older than their results and say plainly what was post-hoc.

## 3. Round-1 deductions, one by one

| # | Round-1 deduction | Status | Note |
|---|---|---|---|
| 1 | Usual answer is Warning, with nothing to act on | **Not fixed, and Lower risk got rarer** | Findings 1 to 4. The same-distance line helps a little. |
| 2 | No-green homes told "never run it" | **Fixed** for the headline and the line under the map | Caution page row still says the old sentence (finding 7). |
| 3 | Known blind spot not guarded, not explained | **Fixed** (post-hoc check, honestly labelled; app lines added by F1-I) | Stronger than the repo says: finding 6. |
| 4 | "BEST SPOT" over-promises | **Fixed** | Renamed, sturdier pick, edge line. |
| 5 | No AI explanation, no sources in the app | **Fixed** | `Views/HowItWorksView.swift`, linked from Home. |
| 6 | Edge over the 20 ft rule not shown | **Fixed** | `Services/RuleCompare.swift`; `ResultsView.swift:432`. |
| 7 | Unbuilt screens | **Worse** | Waves 6, 7, 7b and F1-A, C, F, H, I are all unbuilt. Only eric can build. |
| 8 | Metric weather | **Fixed** | F1-I is finishing the last metres in Rooms & openings. |
| 9 | Evidence thin, all simulated | **Partly** | Paired-spot test and the downwind check add evidence; still all simulation, still no never-seen detached house. |
| 10 | No front door to the repo | **Fixed** | README, validation README, claims checker. |
| Bug 4 | Pictures and AR read the uncapped answer | **Fixed** | Only wind and opening-glow reads of `state.prediction` remain. |
| Bug 5 | Caution page from History had no way back | **Fixed** | `SafetyView.swift:19-25`. |
| Bug 6 | Home promised "SEE THE AIRFLOW" | **Fixed** | "SCAN · PLACE · PREDICT". |
| Bug 7 | Stale comments and docs | **Partly** | Docs fixed; code comments not (finding 8). |
| Bug 8 | Unused `openSafety()` | **Not fixed** | Harmless. |

## 4. Deduction table (what still costs points)

| Points lost | Criterion | Why | Evidence | Who can fix |
|---|---|---|---|---|
| 1.5 | SI | Never compiled since wave 5; no proof the current screens run | `docs/HOW_IT_WORKS.md:11` | eric (Xcode, phone) |
| 1.0 | SI | Lower risk nearly unreachable; words for the common no-green cases are generic or wrong | Findings 1 to 4; probe log | Code (F2-A, F2-B), plus eric's decision on one sentence |
| 0.5 | SI | Long headlines; no user feedback on any wording | Finding 5 | Code (F2-A), then eric's user test |
| 0.5 | SI | Notifications and AR alignment unverified on a phone | `Services/RedAlertNotifier.swift:52` | eric |
| 2.0 | Use | No user has tried it | README "Limits" | eric |
| 1.75 | Use | No real measurement; software tests show consistency, not usefulness | `model/validation/README.md` | Not reachable (0.5 with a tape-measure and wind-direction check) |
| 0.75 | Use | Validation write-ups stop short of "what each answer meant" | no by-answer table at the app's settings | Code (F2-C) |
| 1.5 | Research | Simulation-only truth; 12 plans, about 7 designs | `SafetyView.limitLines` | Not reachable |
| 0.5 | Research | No never-seen detached house | `frozen_house/RESULTS.md:115` | Long shot (F2-G) |
| 0.5 | Research | Independent catch of a new miss not written up | Finding 6 | Code (F2-C) |
| 0.5 | Safety | Downwind Warning's advice can't work; caution-page row contradicts the basement headline | Findings 1, 7 | Code (F2-B, follow-up) |
| 0.5 | Safety | No outside review of the wording by a firefighter, electrician or CO expert | none in repo | eric (optional) |
| 2.0 | Objective | No community evidence: who was asked, what they said | none in repo | eric |
| 1.0 | Originality | Ceiling for a surrogate-plus-rule design; the "simple formula does as well for Lower risk" result is honest and costs a little | `round3_v4/ai_vs_plume/results.md` | Not reachable |

## 5. What only eric can do, and what each item is worth

| Do this | Time | Worth (of 75) |
|---|---|---|
| 1. Build the current tree in Xcode, fix what breaks (with Claude), run on the iPhone, press Cmd-U and note the test count | 1 to 2 h | SI +1.5 |
| 2. User test with 5 to 8 people who own or may use a generator. Same 5 tasks each. Write down what they did, where they got stuck and what they said. No generator is run | 2 to 3 h | Use +2.5, SI +0.5 |
| 3. Three to five short interviews: "How do you pick the spot today? Have you heard of the 20 ft rule?" One photo or quote with permission | 1 h | Objective +1.5 |
| 4. Tape-measure check at your house: 5 distances, the app's number against the tape | 30 min | Research +0.25, Use +0.25 |
| 5. Confirm one red-alert notification arrives on the phone, with a screenshot | 15 min | SI, part of item 1 |
| 6. Check AR placement against the plan at two spots | 15 min | SI, part of item 1 |
| 7. Fill the 9 `[eric: confirm]` rows in `docs/AI_TOOLS_LOG.md` | 20 min | Process (not in the 75) |
| 8. Explain each part out loud in your own words, using `docs/JUDGE_QA.md` | 1 h | Process and Video |
| 9. Decide: keep or drop "If no spot shows Lower risk, don't run it here." | 2 min | SI up to +0.5 |
| Optional: show the wording to a firefighter or electrician and note what they said | 30 min | Safety +0.25, Objective +0.25 |

Package F2-D writes a kit with the exact steps, sheets and questions for items 1 to 6.

## 6. For eric

1. The app part scores about 80 out of 100 now, up from 75. Code and docs alone can reach about 84. With your in-person work it can reach about 92. It can't reach 100, because nothing was measured in a real house and no generator may ever be run.
2. Nothing from tonight has been built in Xcode yet. Building it is the first thing to do when you wake up.
3. Heme almost never shows green now. In my test house the normal 30 ft yard had no green spot in 20 of 24 tries. So Heme is really a "where NOT to put it" tool. Say that in your PDF and video.
4. If even one window or door is marked open, green is gone, but the app tells people to "move it farther", which can't help. The workers will fix those words.
5. In light, shifting wind the whole yard turns red and the app still says "try a spot farther". The workers will add a plain line for that.
6. Good news: a second test tonight found one more miss (9 ppm called Lower risk), and the new downwind check caught it without ever having seen it. The workers will write that up.
7. One decision is yours: keep or drop "If no spot shows Lower risk, don't run it here." For most homes it now means "never run it". I would replace it with the words you already approved for basement homes.
8. Your part: build and run it on the phone, test it with 5 to 8 people, do 3 short interviews, check 5 distances with a tape measure, check one alert, fill in the AI log, and practice explaining it. A kit with every step is being written for you.
