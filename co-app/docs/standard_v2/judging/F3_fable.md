# F3 judge report: Heme (Standard track), app + repo only, round 3

Judge: Fable, Dec 18 2026, about 11:20 to 12:10 UTC. Read-only on app code and docs. Paths are relative to `co-app/ios/GenSpot/` unless they start with `model/`, `docs/` or `/home`.

How I checked: read every file changed since round 2; rebuilt my private copy of the Linux harness from the current tree (`/home/user/lc_F2judge`, build clean) and ran the whole suite there (763 tests, 0 failures, 1 skipped: the app's 761 plus my 2 probes, so the lead's count holds); ran two probes of my own with the real model (`/home/user/lc_F2judge/pkg/Tests/GenSpotTests/F3ProbeTests.swift`, logs `/home/user/f2_scratch/f3_probe_map.log` and `f3_probe_head.log`). The map probe rebuilds the exact line the Results screen puts under the map for 44 cases (north set or not, 0 or 1 window open, 2 generator sizes, 8 kinds of weather) and compares it with the map. Nothing was written to the app tree.

## 1. Scores

| Criterion | Round 2 | (a) As it stands | (b) Most that code and docs can reach | (c) With eric's in-person work too | Biggest gap now |
|---|---|---|---|---|---|
| Objective & Relevance (10) | 8.0 | 8.0 | 8.0 | 9.5 | No local or community evidence. Only eric can get it. |
| SI Solution (20) | 16.5 | 17.0 | 17.5 | 19.25 | Nothing since wave 5 has been built in Xcode. One new wording bug (north not set). The "don't run it here" decision is still open. |
| Research & Accuracy (15) | 13.0 | 13.25 | 13.5 | 13.75 | Every truth value is a simulation. One sentence on the caution page does not match the repo's own table. |
| Safety (10) | 9.0 | 9.5 | 9.5 | 9.75 | No outside review of the wording. |
| Use & Validation (10) | 5.0 | 5.5 | 5.5 | 8.25 | No user has tried it. No real measurement. |
| Originality & Creativity (10) | 8.75 | 9.0 | 9.0 | 9.0 | Earned. |
| **Total (75)** | **60.25** | **62.25** | **63** | **69.5** | |
| **Out of 100** | **80** | **83** | **84** | **about 93** | |

Process & Learning (15) and Video (10) are not assessable from the app. Column (b) counts the held F2-F wording (+0.25), which needs eric's yes first. Column (c) holds back 0.5 of SI even after a clean build and a good user test, because the first real users always find something.

**Is the app at its code-only ceiling? Almost.** Code and docs can still earn about 0.75 of 75, which is 1 point of 100. All of it is in two short bug-fix packages (`F3_plan.md`, about 1.5 hours for two workers). **After those two, stop coding.** Every other point left needs eric in person, or cannot be had at all (a real CO measurement, a never-seen detached house, an outside review). 100 is not reachable.

## 2. New findings, worst first

1. **When north is not set, the line under the map blames the weather (SI; new in round 2's code).** With north unknown the map is the worst of 8 wind directions and can never be green (`Services/CoreMLPredictor.swift:369`, `Services/NorthSafety.swift:259`). My probe: the yard was all red in 8 of 12 such runs, and the screen then says "Every spot in your yard is High risk in this weather. Don't run it here now. Check again when the wind changes." (`Services/NextStep.swift:67`, shown from `Views/ResultsView.swift:575` and `:658`). The wind changing will not help. Setting north will. In the other 4 runs the line blamed an open window (3) or said "Try farther out" (1), which cannot help either (`Views/ResultsView.swift:666` → `NextStep.swift:90-98`: no branch knows about north). A compass reading that is off by more than 30 degrees is not trusted (`Model/HouseNorth.swift:50`), so a new user can meet this on the first run. It errs on the cautious side, so it costs SI, not Safety.
2. **The same red line is shown with Heme's example weather (SI).** `ResultsView.swift:575` shows `allRedText` "with or without the live forecast". With the example weather, "in this weather ... Don't run it here now" is about made-up weather, not tonight (`Services/PredictionWorker.swift:132`, `:196`).
3. **"Lower-risk spots start about 63 ft from the house" when the yard can only be dragged to 60 ft (SI, small).** Probe case: one window open, size Not sure, one-hour west wind. The grid reaches about 62 ft per side, the yard stops at 60 ft (`Model/Inputs.swift:364`), and `NextStep.yard` counts green squares past that (`NextStep.swift:55-62`). The user drags every edge to the limit, sees no green, and the line still says 63 ft. In the other 13 "past your yard" cases the promise was true (dragging the edges to N ft gave 1 to 19 green squares).
4. **"Expect Warning most of the time" does not match the table next to it (Research).** `Services/HemeFacts.swift:174`, shown on the caution page; repeated in `README.md:73`, `docs/HOW_IT_WORKS.md:178` and `:288`, `docs/JUDGE_QA.md:95`. The by-answer table for the same 60,000 spots at the same default size says High risk 39,181 (65 %), Warning 20,749 (35 %), Lower risk 70 (`model/validation/wind_shadow_paired/RESULTS.md:94-100`). So the common answer in that test was High risk, not Warning.
5. **"70 of 60,000": the number is exact, the denominator is padded (Research, Q&A risk).** Exact source: `model/validation/wind_shadow/results.json`, table `q3|merge0|rule+check+house_blocks+band_north30` (GREEN 70, n_spots 60000); the same figure is in `wind_shadow/RESULTS.md:136-137` and the per-house table under it. I checked the spots (`frozen_house/data/rooms_frozen_ah.parquet`): they run from 1.7 ft to 66 ft out, and only 22,455 of the 60,000 are at 20 ft or more, where green is allowed at all. Four of the six plans have a floor at -2.9 m, so the basement rule blocks every spot on them. All 70 are on one plan (AH-A (2): 70 of its 3,851 spots at 20 ft or more, 1.8 %). The honest sentence is "70 of 22,455 spots at 20 ft or more, all on one house plan". The app's version makes Lower risk look about 15 times rarer than it is for a home with no basement. A judge who sees green in the demo will ask.
6. **A tiny yard with a window marked open gets the window line (SI, tiny).** `NextStep.swift:95-96`: the open-window branch comes before the yard-too-small branch. In a yard that does not reach 21 ft, no square can be green whatever the windows are.
7. **A plain Warning on the downwind side still says "Move it farther from the house" (SI, small; goes away with F2-F).** Probe: one window open, west wind, generator 25 ft east: the generic ending (`Services/COPredictor.swift:216`). At 45 ft east the downwind check takes over and says "Farther out on this side won't change that". Two answers on one line of sight that disagree. F2-B fixed the second; the first is the sentence eric has not decided on.
8. **A High risk headline still ends "Try a spot farther from the house" when every square out to 60 ft is red (SI, tiny).** `Services/CoreMLPredictor.swift:548-551`. The line under the map now says the right thing, so I would leave this.
9. **Stale comments (tiny).** `Services/WindShadowGate.swift:15` still says the check "cannot show that it would catch a new one" (it did: `wind_shadow_paired/`). `App/AppState.swift:85, 408, 576, 580, 783, 785, 1220` still say "BEST SPOT" / "Try the best spot". `AppState.openSafety()` (`:56`) still has no caller.

### Checked and found sound

- **Nothing new can show green or hide red.** `NextStep` only picks words. Its counts use the same tests as `SpotHeat.greenSpots` (`Views/Components/SpotMapView.swift:799`). `shownPrediction` still caps the spot, rooms and every map square (`App/AppState.swift:769-780`, `Services/COPredictor.swift:392`).
- **The split headline.** `NextStep.headlineParts` splits only a headline that starts with the Warning lead. High risk and Lower risk stay whole and large. VoiceOver reads the whole headline as one heading (`Views/ResultsView.swift:466-483`). The `do { }` block inside the view builder compiles (I built the same shape with Swift 6.1).
- **The downwind headline and the basement ending cannot collide.** `spotGateReason` names a house reason first (`Services/CoreMLPredictor.swift:635`), so a basement home never gets the downwind reason, and `withNoGreenHomeEnding` replaces the ending for the rest. Probe: all 6 basement spots got the basement words, with "Yellow areas can still reach dangerous CO."
- **The open-window line tells the truth.** Same weather and size, windows closed against one open: green squares on the whole grid fell from 297 to 0, 279 to 0, 124 to 0 and 87 to 0.
- **The all-red line never sat above a map with yellow in it.** In all 12 all-red cases there was no yellow square inside 20 ft either.
- **The two late `Int()` guards** (`Views/Components/SpotMapView.swift:203-205`, `Views/Components/HouseScene3D.swift:375-376`) are type-correct as far as reading can tell.
- **F2-C's evidence is honest.** `wind_shadow_paired/` says it is post-hoc, shows the file times, and reproduces every older table before adding its own.
- **F2-G stopped at gate 1 for real reasons**, recorded with hashes (`model/validation/detached_unseen/FEASIBILITY.md`).
- **Docs are in step with the code** apart from finding 4. `docs/HOW_IT_WORKS.md:11` says plainly what has not been built in Xcode.
- **Tests:** my own run of the current tree: 761 app tests, 0 failures, 1 skipped (`/home/user/f2_scratch/f3_fulltest.log`). The claims checker's last report is 65 PASS, 0 FAIL (`model/validation/app_claims/CLAIMS.md`); I did not re-run it, because it rewrites that file.

## 3. Round-2 findings, one by one

| # | Round-2 finding | Status | Note |
|---|---|---|---|
| 1 | One open window removes green, and the words pointed the wrong way | **Fixed** for the downwind spot and for the line under the map | A plain Warning on that side still says "Move it farther" (finding 7) |
| 2 | Green nearly unreachable in the default yard, and nothing said where it starts | **Fixed** (the "about N ft" line) | New small bug: finding 3 |
| 3 | Light shifting wind: whole yard red, words a dead end | **Fixed** under the map | New bug when north is not set: finding 1 |
| 4 | For most homes the last word is "don't run it here" | **Not fixed** | Waiting for eric's decision (F2-F) |
| 5 | 55 to 70 word headline in large type | **Fixed in code** | Not seen on a phone yet |
| 6 | New miss caught, not written up | **Fixed** | `wind_shadow_paired/`, the app page and the docs |
| 7 | Caution page Warning row, 55 words, old sentence for basement homes | **Partly** | 30 words now (`Services/HemeFacts.swift:167`); the sentence follows F2-F |
| 8 | Stale comments | **Partly** | `CoreMLPredictor.swift` fixed; `AppState.swift` not (finding 9) |
| 9 | Unused `openSafety()`, sheets with no Close button | **Not fixed** | Harmless |
| R8-1 | Green depends on windows the user marks once | **Partly** | The Lower-risk headline and the map legend now say "Opening any window or door can change this: check again" |
| R8-2 | Basement ending made yellow read as okay | **Fixed** | `Services/COPredictor.swift:229-230` |

## 4. Deduction table (what still costs points)

| Points lost | Criterion | Why | Evidence | Who can fix |
|---|---|---|---|---|
| 1.5 | SI | Nothing since wave 5 compiled or run; no proof the current screens work | `docs/HOW_IT_WORKS.md:11` | eric (Xcode, phone) |
| 0.5 | SI | Alerts and AR placement never checked on a phone | `Services/RedAlertNotifier.swift:52` | eric |
| 0.5 | SI | Lower risk is rare, and the usual ending is still "don't run it here" | `Services/COPredictor.swift:213, 216`; finding 7 | 0.25 by code after eric's yes (F2-F); 0.25 is the model's limit |
| 0.25 | SI | Wrong line under the map when north is not set or the weather is the example; "63 ft" past a 60 ft map | findings 1 to 3, 6 | Code (F3-A) |
| 0.25 | SI | No user feedback on any wording | none in repo | eric (user test) |
| 2.5 | Use | No user has tried it | `README.md` "Limits" | eric |
| 1.75 | Use | No real measurement | `model/validation/README.md` | 0.5 with a tape-measure and wind check; the rest not reachable |
| 0.25 | Use | Software tests show the parts agree, not that the advice helps | by-answer table is the best there is | Not reachable |
| 1.0 | Research | Simulation-only truth; 12 plans, about 7 designs | `Views/SafetyView.swift` limit lines | Not reachable |
| 0.5 | Research | No never-seen detached house | `model/validation/detached_unseen/README.md` | Long shot: eric's Windows PC (checklist item 14) |
| 0.25 | Research | A shown sentence and its denominator do not match the result files | findings 4, 5 | Code (F3-B) |
| 0.5 | Safety | No outside review by a firefighter, electrician or CO expert | none in repo | eric (optional) |
| 2.0 | Objective | No community evidence | none in repo | eric (interviews; one local fact) |
| 1.0 | Originality | Ceiling for a surrogate-plus-rules design | `model/validation/round3_v4/ai_vs_plume/results.md` | Not reachable |

## 5. Final in-person checklist for eric

In order. Items 1 to 3 come first because everything else depends on them. Full steps for each are in `docs/standard_v2/IN_PERSON_KIT.md`. **No generator is ever run for any of this.**

1. **Build it and run it on the phone.** Just you. 1 to 2 hours. Copy the newest files to the Mac, press Cmd-B, send Claude any red errors, then Cmd-R on the iPhone, then Cmd-U and write down how many tests passed. Worth the most: without it nothing from tonight counts.
2. **Answer the decision card.** Just you. 2 minutes. "Replace 'don't run it here' for every home?" I recommend yes.
3. **Tell Claude your city or county.** Just you. 1 minute. A worker can then add one local fact with a real source (an outage, or CO poisonings near you).
4. **Look at tonight's changes on the phone.** Just you. 15 minutes. A Warning answer (short first line, smaller text under it), the line under the map with no green, the "How Heme's AI works" page, and the map before north is set. Screenshot each.
5. **User test.** 5 to 8 people who own or might use a generator, 15 minutes each, 2 to 3 hours in all. The same 5 tasks for everyone. Write down what they did, where they got stuck and what they said. Fill in `user_test_TEMPLATE.csv`.
6. **Short interviews.** 3 to 5 generator owners, 5 minutes each. They can be the same people as item 5. "How do you pick the spot today? Have you heard of the 20 ft rule?"
7. **Tape-measure check.** Just you. 30 minutes. 5 distances at your house: the app's feet against the tape. Use a box as the generator.
8. **Wind check.** Just you. 10 minutes. A ribbon on a stick in the yard against the app's wind arrow, twice.
9. **One red alert.** Just you. 15 minutes. Get one High risk alert on the phone and screenshot it.
10. **AR check.** Just you. 15 minutes. Place the generator in AR at two spots and compare with the plan.
11. **Largest text and VoiceOver.** Just you. 10 minutes. Go through each screen once and screen-record it.
12. **Fill the 9 `[eric: confirm]` rows** in `docs/AI_TOOLS_LOG.md`. Just you. 20 minutes.
13. **Practice explaining it out loud** with `docs/JUDGE_QA.md`. Just you, or one listener. 1 hour.
14. **Optional: one expert.** A firefighter or electrician, 30 minutes. Show the three answers and the caution page. Write down two things they said.
15. **Optional: Windows PC.** Just you. 30 minutes. Open NIST's net-zero house file in CONTAM 3.4 and re-save it (`model/validation/detached_unseen/FEASIBILITY.md`). Claude can then try the never-seen detached-house test.

What each is worth (of 75), at most: item 1 +1.5 SI; items 4, 9, 10 +0.5 SI; item 5 +2.25 Use and +0.25 SI; items 3 and 6 +1.5 Objective; items 7 and 8 +0.5 Use and +0.25 Research; item 14 +0.25 Safety; items 11 to 13 help Process and the video, which I do not score here.

## 6. For eric

1. The app part scores about 83 out of 100 now (75 at the start of the night, 80 at round 2). Code alone can reach about 84. With your in-person work, about 93. 100 is not possible: nothing was measured in a real house.
2. I found one real bug from tonight's work: before north is set, the app says "check again when the wind changes" when the fix is to set north. Two small packages fix that and one sentence that does not match the test table. After those, stop coding.
3. Nothing from tonight has been built in Xcode. Do that first when you wake up.
4. One decision is waiting on you: replace "If no spot shows Lower risk, don't run it here" for every home. I say yes.
5. Tell Claude your city or county, so the app can show one local fact with a real source.
6. Then the people work: test with 5 to 8 people, 3 short interviews, a tape measure, one alert, the AI log, and practice explaining. The steps are in `docs/standard_v2/IN_PERSON_KIT.md`.
