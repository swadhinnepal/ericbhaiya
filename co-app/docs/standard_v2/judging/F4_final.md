# F4 final check: Heme (Standard track), app + repo only, round 4

Judge: Fable, Dec 18 2026, about 12:25 to 12:55 UTC. Read-only on app code and docs. Paths are relative to `co-app/` unless they start with `/home`.

How I checked: read every file F3-A, F3-B and F3-D changed; rebuilt my private Linux harness from the current tree and ran the whole suite (`/home/user/f2_scratch/f4_fulltest.log`: **771 tests, 0 failures, 1 skipped**, build 0 errors, so the lead's count holds); re-ran my 44-case map probe with the new branch order plus 12 edge cases (`/home/user/f2_scratch/F4ProbeTests.swift`, log `f4_probe.log`); recounted the caution-page numbers from the parquet and the two `results.json` files with my own script (`/home/user/f2_scratch/f4_recount.py`); ran `ios/linux_check/ui_lint.py` on all 27 screen files (parse 0, label 0, member 0; the 4 `Int()` notes are the old reviewed ones, none in `ResultsView.swift`); checked the project file's structure by script. I did not run `check_claims.py`, because it rewrites `CLAIMS.md`. Nothing was written to the app tree.

## 1. Scores

| Criterion | Round 1 | Round 2 | Round 3 | (a) Now | (b) Most that code and docs can reach | (c) With eric's in-person work too |
|---|---|---|---|---|---|---|
| Objective & Relevance (10) | 7.5 | 8.0 | 8.0 | 8.0 | 8.0 | 9.5 |
| SI Solution (20) | 16 | 16.5 | 17.0 | 17.25 | 17.5 | 19.25 |
| Research & Accuracy (15) | 11.5 | 13.0 | 13.25 | 13.5 | 13.5 | 13.75 |
| Safety (10) | 8.5 | 9.0 | 9.5 | 9.5 | 9.5 | 9.75 |
| Use & Validation (10) | 4.5 | 5.0 | 5.5 | 5.5 | 5.5 | 8.25 |
| Originality & Creativity (10) | 8 | 8.75 | 9.0 | 9.0 | 9.0 | 9.0 |
| **Total (75)** | **56** | **60.25** | **62.25** | **62.75** | **63** | **69.5** |
| **Out of 100** | **75** | **80** | **83** | **84** | **84** | **about 93** |

Process & Learning (15) and Video (10) are not assessable from the app. Column (b) is (a) plus the held "don't run it here" wording (F2-F, +0.25 SI), which needs eric's yes. Column (c) still holds back 0.5 of SI after a clean build and a good user test, because first users always find something. 100 is not reachable: nothing was measured in a real house.

**Is more code work worth doing tonight? No package that moves the score.** The app is at its code-only ceiling. One short tidy pass is worth doing (section 3, about 25 minutes, no app logic). It does not add points. It removes three things an outside judge could take points for. After it, stop coding.

## 2. F3-A, F3-B and F3-D against the plan

**F3-A (line under the map): passes.**
- North not set: all 12 probe runs now show the new north line (before: 8 blamed the weather, 3 an open window, 1 said "Try farther out"). The map had no Lower risk square in any of them.
- "Past your yard": 13 probe runs, largest distance named 56 ft, and in all 13 dragging the edges gave green. The old 63 ft case now gets the open-window line.
- Tiny yard with a window open now gets the yard-too-small line. A tiny yard with green farther out gets the "about 34 ft" line, which is the more useful one.
- Branch order in `ios/GenSpot/Views/ResultsView.swift:635-680` is as planned: suggested spot, example house, sweep line, all red, the rest. The sweep line never shows with the all-red line or the no-spot line. `forecastOffer` is unchanged.
- "Set north above" is true: the link sits under the headline (`ResultsView.swift:451-457`) whenever north is not set.
- No new line reads as an okay. Each ends "Keep working CO alarms on.", none has "safe", "fine" or "ok", none is over 35 words. The sweep lines are in the Warning colour, and the spot's own headline still says High risk when it is.
- Nothing can show green or hide red: `NextStep` still only picks words.

**F3-B (caution sentence and docs): passes.** My own recount matches every number: 60,000 spots, 22,455 at 6.1 m or more, 3,851 of those on AH-A (2), 70 Lower risk all on AH-A (2), High risk 39,181, Warning 20,749, four of six plans with a floor near -2.9 m, spots from 1.71 to 65.61 ft out. `CLAIMS.md` (12:23 UTC) shows 72 PASS, 0 FAIL, with C45 and D01 to D04. The old phrase is gone from the app and the three front docs. It is left only in the history line of `OVERNIGHT_Dec18.md:22` and under the dated note in `model/validation/wind_shadow/RESULTS.md:141`. The R9 red lines (`docs/HOW_IT_WORKS.md:182`, 3 ppm) are fixed.

**F3-D (test target in the repo's project): passes as far as reading can tell.** `ios/GenSpot.xcodeproj/project.pbxproj` is the Mac's file with the two `DEVELOPMENT_TEAM` lines taken out, and nothing else differs. Braces and brackets balance, all 26 object ids are defined, the test target has `TEST_HOST`, `BUNDLE_LOADER` and the dependency on the app, and inherits iOS 17.0. No personal signing data is left (the bundle id was already in the repo). The two synchronized folders hold only source and resource files, so nothing stray is compiled. It has not been opened in Xcode: that is part of eric's item 1.

## 3. New findings, worst first, and the one tidy pass

1. **The download zip is three days old and holds an older model (repo, should fix).** `ios/GenSpot-ios.zip` is dated Dec 15, 12:42 UTC. Compared with the current `ios/GenSpot/`: 37 files are missing from it, 32 differ, `Resources/GenSpotCO.mlmodel` is one of the 32 (the zip was made before model 3.0 went in), and it has no tests. `ios/XCODE_SETUP.md:5` tells anyone building by hand to start from this zip. A judge who does gets a different app and a different model from the one every result file describes.
   **Fix (5 min):** move the old zip to `ios/backup-pre-heme/`, then build a new `ios/GenSpot-ios.zip` from the current `GenSpot/`, `GenSpotTests/` and `GenSpot.xcodeproj/project.pbxproj`. Move `ios/GenSpot.xcodeproj/project.pbxproj.before_F3D` to `ios/backup-pre-heme/` first, so the project bundle and the zip are clean. Change `XCODE_SETUP.md:5` to say the zip is the same as the three folders in the repo.
2. **Counts in the docs are one step behind (docs, should fix).** F3-A added a test file after F3-D fixed the counts.
   **Fix (10 min):**
   - `ios/XCODE_SETUP.md:26`: 761 tests → 771. `:32`: 45 test files → 46. `:57`: "all 47 files (45 `.swift` + 2 `.json`)" → 48 and 46.
   - `docs/HOW_IT_WORKS.md:11`: the latest Linux run is now 771 tests, 0 failures, 1 skipped (about 12:35 UTC). Add the F3 packages to the list of work not yet rebuilt in Xcode, and say the repo's project file now has the test target but has not been opened in Xcode.
   - `docs/HOW_IT_WORKS.md:177` and `docs/JUDGE_QA.md:95`: the list of lines under the map leaves out the four new cases (north not set; a forecast hour with no wind direction; Heme's example weather; a yard that does not reach 21 ft).
   - `docs/JUDGE_QA.md:97`: "Why did the demo show green" sits two lines under "Green ... never appears on the demo house". Change "the demo" to "your live demonstration".
   - `docs/standard_v2/NUMBERS_CHANGED_Dec18.md`: row 5 still gives only "70 of 60,000". Add a row with the caution page's new sentence (70 of 22,455 spots at 20 ft or more, all on one house plan), so the PDF and the video quote what the app shows.
   - `OVERNIGHT_Dec18.md`: add the F3 line (north line, caution sentence, test target; 771 tests; claims 72 pass).
   - Then re-run `check_claims.py` once (the D rows read these docs) and expect 72 PASS, 0 FAIL.
3. **The north line promises a little too much (app wording, optional).** `ios/GenSpot/Services/NextStep.swift:113`: "It shows no Lower risk until north is set". Probe: a basement home with north not set gets this line, sets north, and still gets no Lower risk (then the basement line shows). The same happens without the live forecast. It is cautious and the next screen tells the truth, so it costs nothing I can score.
   **Fix if the lead wants it (10 min, one string):** replace that middle sentence with "It can't show Lower risk that way: tap Set north above." The whole line is then "The map is the worst of 8 wind directions, because north isn't set. It can't show Lower risk that way: tap Set north above. Keep working CO alarms on." (29 words). No test and no doc pins the old middle sentence (`NextStepSweepTests.swift:76-77` checks the prefix and "Set north" only). Then one full Linux check and `graphify update .` once.

Leave these alone (each is worth nothing, or belongs to F2-F):
- A forecast hour with no wind direction is named under the map only when it is the spot's own worst hour (`ios/GenSpot/Services/CoreMLPredictor.swift:388-399`). The National Weather Service gives a direction whenever there is wind, so this is rare, and the map still shows no green.
- "BEST SPOT" is left in three comments (`Services/COPredictor.swift:19`, `Services/PredictionWorker.swift:402`, `Services/SharedWalls.swift:15`).
- A High risk headline still ends "Try a spot farther from the house" when the whole map is red. The line under the map says the right thing.
- A plain Warning on the downwind side still says "Move it farther". It goes away with F2-F.

## 4. What changed tonight and why it scored higher (75 → 80 → 83 → 84)

1. **The app now explains itself (Objective +0.5, Originality +1).** A "How Heme's AI works" page with the steps, the test results, where it was wrong and the sources. A "Past 20 ft, and still High risk" line and a same-distance line show the moment Heme beats the 20 ft rule.
2. **The known blind spot got its own check (Research +1, Safety +0.5).** The downwind-with-a-window-open check was written down before it was run, passed on the never-seen houses, and later caught one more miss it was not built on. All of it is written up, including that Lower risk got 3.5 times rarer.
3. **Every number on screen is checked against the result files (Research +0.75).** The claims checker reads the app's own sentences: 72 pass, 0 fail. The 6,000-run same-distance test is in. The "Lower risk is rare" sentence now uses the honest count (70 of 22,455 spots at 20 ft or more).
4. **The words under a Warning now point somewhere (SI +1, Safety +0.5).** Basement homes are no longer told never to run a generator, and are told yellow can still be dangerous. "BEST SPOT" became "SUGGESTED SPOT". The line under the map names the real reason there is no green: the whole yard is red, green starts N ft out, a window is marked open, the yard is too small, or north is not set.
5. **The pictures agree with the answer, in units people use (SI +0.25, Use +0.5).** Plan, 3D and AR use the same capped answer as Results. Feet, mph and °F everywhere. Long Warning headlines show the first sentence large and the rest small.
6. **The repo can be checked by someone else (Use +0.5, Research +0.25).** A front-door README, the Linux check (771 tests), a lint of the screens that cannot be compiled here, the in-person kit with a CSV template, and a test target in the repo's Xcode project.

What did not move: Use & Validation is still 5.5 of 10 and Objective 8 of 10. Only people and a phone can move those.

## 5. Final in-person checklist for eric

In order. Full steps are in `docs/standard_v2/IN_PERSON_KIT.md`. **No generator is ever run for any of this.** Points are out of 75, at most.

Two decisions first (3 minutes in all):

- **Decision A.** Answer the card: replace "If no spot shows Lower risk, don't run it here" for every home, the way you already approved for basement homes? I recommend yes. Worth +0.25 SI, and Claude can build it in under an hour.
- **Decision B.** Tell Claude your city or county. A worker then looks for one local fact with a real source (an outage, or CO poisonings near you) for the "How Heme's AI works" page. If no real source turns up in 30 minutes, nothing is added. Worth up to +0.5 Objective.

Then the work:

1. **Build it and run it on the phone.** Who: you. Time: 1 to 2 hours. Do: copy the newest source folders to the Mac (keep the Mac's own project file), press Cmd-B, send Claude any red errors, press Cmd-R on the iPhone, then Cmd-U. Record: the build result, the test counts Xcode shows (Linux shows 771), a screen recording of every tab. Moves: SI +1.5. Nothing from tonight counts until this is done.
2. **Look at tonight's changes on the phone.** Who: you. Time: 15 minutes. Do: open a Warning answer, a map with no green, the map before north is set, and the "How Heme's AI works" page. Record: a screenshot of each, and anything that looks cut off or wrong. Moves: SI (part of the +0.5 in items 2, 4 and 5).
3. **User test.** Who: 5 to 8 adults who own or might use a generator, at least 2 who have run one. Time: 15 minutes each, 2 to 3 hours in all. Do: the same 5 tasks for everyone, no help. Record in `docs/standard_v2/user_test_TEMPLATE.csv`: what they did, where they got stuck, what they think "Warning" means in their own words, whether they would run it at a Warning spot, whether they saw the CO alarm and 911 line, a 1 to 5 trust score. No names: P1, P2 and so on. Moves: Use +2.25, SI +0.25.
4. **One red alert.** Who: you. Time: 15 minutes. Do: get one High risk alert to arrive on the phone. Record: a screenshot with the time. Moves: SI.
5. **AR check.** Who: you. Time: 15 minutes. Do: place the generator in AR at two spots, with a box as the stand-in. Record: the AR distance against the plan distance for both. Moves: SI.
6. **Short interviews.** Who: 3 to 5 generator owners (they can be the same people as item 3), or one fire department or utility contact. Time: 5 minutes each. Ask: where did you put it last outage, how many feet from the house, do you have CO alarms, have you heard of the 20 ft rule? Record: the answers and one quote each, no names. Moves: Objective +1.5 together with Decision B.
7. **Tape-measure check.** Who: you. Time: 30 minutes. Do: 5 spots at your house, a box as the generator. Record: the app's feet, the tape's feet, and whether any spot near 20 ft changed level. Moves: Use +0.5 and Research +0.25, together with item 8.
8. **Wind check.** Who: you. Time: 10 minutes. Do: a ribbon on a stick in the yard against the app's wind arrow, twice. Record: both directions each time. Moves: as item 7.
9. **Largest text and VoiceOver.** Who: you. Time: 10 minutes. Do: go through each screen once with each turned on. Record: a screen recording. Moves: the video and Process (not scored here).
10. **Fill the 9 `[eric: confirm]` rows** in `docs/AI_TOOLS_LOG.md`. Who: you. Time: 20 minutes. Moves: Process (not scored here).
11. **Practice explaining it out loud** with `docs/JUDGE_QA.md`. Who: you, or you and one listener. Time: 1 hour. Moves: Process and the video (not scored here).
12. **Optional: one expert.** Who: a firefighter or an electrician. Time: 30 minutes. Do: show the three answers and the caution page. Record: two things they said. Moves: Safety +0.25.
13. **Optional: Windows PC.** Who: you. Time: 30 minutes. Do: open NIST's net-zero house file in CONTAM 3.4 and save it again (`model/validation/detached_unseen/FEASIBILITY.md`). Claude can then try the never-seen detached-house test. Moves: Research, a long shot.

## 6. For eric

1. The app part scores about 84 out of 100 now. It was 75 at the start of the night. Code alone cannot go higher. With your in-person work it can reach about 93. 100 is not possible, because nothing was measured in a real house.
2. The last fixes are in and checked: 771 tests pass on Linux, and all 72 checks of the app's numbers against the result files pass. Coding is done.
3. Nothing from tonight has been built in Xcode. Do that first: Cmd-B, Cmd-R on the phone, Cmd-U.
4. Two answers are waiting on you: yes or no to replacing "don't run it here" for every home (I say yes), and your city or county for one local fact.
5. Then the people work: test with 5 to 8 people, 3 short interviews, a tape measure, one alert, the AI log, and practice explaining. The steps are in `docs/standard_v2/IN_PERSON_KIT.md`.
