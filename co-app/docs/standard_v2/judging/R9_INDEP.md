# R9 independent judge: Heme app part (Standard track), Dec 18 2026

Read-only review of app source, tests and repo. Earlier reviews and plans were not read.
Disclosure: running `model/validation/app_claims/check_claims.py` regenerates `CLAIMS.md`. Only its timestamp line changed (65 PASS, 0 FAIL). No other file was touched.
Linux harness re-run by me in a scratch folder (/home/user/lc_r9): build 0 errors, **761 tests, 0 failures, 1 skipped** (testMissingModelThrows, skipped by design on Linux).
UI-lint spot-check: I checked the changed parts of SafetyView, HomeView, ResultsView, ARPlaceView and HistoryView against what they call (QuietLink, HemeLinkRow, RuleCompare.spotLine/sameDistanceLine, AnswerExplain.basedOnLine, NextStep.headlineParts/noGreenLine, BestSpotExplain.edgeLine/move). Every label and member matches, so I agree the lint found no build break. iOS 17 target. The project uses synchronized folders, so new files are picked up.

## 1. Scores
| Criterion | Score | Biggest gap (evidence) |
|---|---|---|
| Objective & Relevance (repo only) | 6/10 | Need shown only with national CPSC numbers (HemeFacts.swift:33; HOW_IT_WORKS.md:16-22). There is no local or community evidence. |
| SI Solution | 16/20 | At the default size, Lower risk came up for 70 of 60,000 never-seen spots, all on one house (HemeFacts.swift:167). Warning squares are one flat yellow (SpotMapView.swift:721-729). In a typical yard the "where to put it" answer comes down to "avoid red". The current tree has not been built in Xcode since 06:45. |
| Research & Accuracy | 12/15 | Simulation only. Typical error is ×2.3, and 1 spot in 10 is off by ×17 or more (JUDGE_QA.md:108). No never-seen detached house was tested (detached_unseen/README.md). The wind-shadow check was designed after the fact on 5 misses. Doc mismatch: HOW_IT_WORKS.md:182 says "9 ppm" but the code makes red at 3 ppm (CoreMLPredictor.swift:897). |
| Safety | 9/10 | Every spec item passes (below). One risk remains: Warning is almost always the answer, so people may start treating it as normal. That is untested with real people. |
| Use & Validation | 3/10 | No user test, no field check, no device-run evidence in the repo (README.md "No user testing"). |
| Originality & Creativity | 8/10 | LiDAR scan, a CONTAM-trained surrogate, the forecast and AR together are new. The AI does no better than a formula at Lower risk (HemeFacts.swift:96). |
| Process & Learning | not assessable | Repo side: AI_TOOLS_LOG, pre-registrations, failed rounds 4-6 kept. |
| Video | not assessable | — |
| **Total** | **54/75 = 72/100** | After the code/doc fixes in section 2: about 55/75 = 73/100 |

Safety spec checks, all verified:
- No "safe" in any shown text (grep, and claims check S01).
- No green within 20 ft. The rule needs ≥6.4 m (CoreMLPredictor.swift:902). The yard map caps any pixel within 6.4 m at yellow, with an extra margin of one pixel (SpotMapView.swift:1061-1075). Green discs in 3D and AR are shrunk to stay out (HouseSceneBuilder.swift:298-303; ARPlaceView.swift:686-698), and AR adds a 1 m drift margin. History has its own floor (PredictionHistory.swift:187-190).
- Warning shows no ppm.
- The alarm and 911 line is on every screen (COPredictor.swift:135; alarmInset in all 13 views).
- If the model fails to load there is no predictor and no verdict (AppState.swift:461-472).
- An answer is redone whenever its inputs change (AppState.swift:724).
- Claims check: 65 PASS.

## 2. Code/doc fixes that add points (most first)
1. **The repo's Xcode project has no test target.** GenSpot.xcodeproj/project.pbxproj has only the app target, so a judge who opens the repo cannot press Cmd-U. Fix: put the Mac's file (ios/mac_snapshot_Dec18/project.pbxproj.current, which has the GenSpotTests target with TEST_HOST) into the repo, after checking it holds no personal signing data. Also fix XCODE_SETUP.md:25, which says "12 test files" (there are 45). Worth about +0.5 (SI, reproducibility).
2. **HOW_IT_WORKS.md:182** says an indoor-temperature end at "9 ppm or more" makes the spot High risk. The code uses redLinePPM = 3 ppm (CoreMLPredictor.swift:654-657 through spotLevel). Change it to 3 ppm. Worth about +0.25 (R&A: claims must match the code).

Nothing else in code is worth doing. A "compare two Warning spots" feature could build on paired_spots measure 2: when the two estimates differ by 3× or more, the simulator ranks the spots the same way 95.8% of the time. But it takes more than an hour, it needs its own pre-registration, and it could make Warning read as okay. Do not build it before a user test.

## 3. Not fixable in code: in-person tasks for the student
1. **Build and run (moves SI).** Do a clean Xcode build, run Cmd-U and the app on the iPhone. Record: the build result, the pass/fail/skip counts Xcode shows, a screen recording of every tab, and one red, one Warning and the map. Put these in a repo folder.
2. **User test (moves U&V the most, and Safety).** Test with 6–8 adults, including at least 2 people who have run a generator. Give each the Warning and Lower-risk screens with no help. Record per person: whether they would run the generator at a Warning spot (yes/no), what they think "Warning" means (in their own words), whether they spotted the CO alarm and 911 line, time to finish a placement, and a 1–5 trust score. Use user_test_TEMPLATE.csv.
3. **Interviews (moves Objective & Relevance).** Talk to 3–5 generator owners, or a fire department, emergency-management or utility contact. Record: where they put their generator last outage, the distance in feet, whether they have CO alarms, and one quote about the need. Use no names.
4. **Measured distance check (moves R&A and U&V).** At 2–3 homes, use a box as the stand-in generator. Never run a generator. At 10 marked spots, compare the app's distance with a tape measure, both on the plan and in AR. Record the error in feet and whether any spot near 20 ft changed level.
5. **Detached-house test (moves R&A).** On a school or friend's Windows PC, convert NIST's net-zero test house with CONTAM 3.4 (detached_unseen/FEASIBILITY.md), so the never-seen detached-house test can run.

## 4. Correctness and safety bugs
None found. I checked the 3 ft and NaN handling, NaN and infinite ppm, the AR drift floor, the capped answer that every view reads (shownPrediction), stale answers, the model-throws path, and the wind-shadow gate on both the spot and the map. The only risk left is that the SwiftUI screens have not been compiled since 06:45; task 3.1 settles it.
