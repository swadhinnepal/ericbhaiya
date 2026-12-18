# R8 independent judge: Heme app part (Dec 18, ~10:10 UTC)

Read-only. Judged from app source, tests and repo evidence only (no earlier reviews read).

## 1. Scores (app + repo evidence)

| Criterion | Score | Biggest gap (evidence) |
|---|---|---|
| Objective & Relevance | 6/10 | Need is national CPSC counts only; nothing local/community in app or repo (Services/HemeFacts.swift:26) |
| SI Solution | 16/20 | With every gate on, Lower risk almost never appears: 0.8% of truly-low townhouse spots at 3 kg/h before the wind-shadow check (docs/HOW_IT_WORKS.md:265), which keeps only 45.9% of greens (model/validation/wind_shadow/RESULTS.md, step 3). So the AI's actionable output is mostly High risk vs Warning. And the SwiftUI views have not been rebuilt in Xcode since 06:45. |
| Research & Accuracy | 12/15 | Every truth value is simulated. Docs are stale: the build-status line at HOW_IT_WORKS.md:10 still says 470 tests and the Dec 17 build. There is no wind-shadow, How it works, SUGGESTED SPOT or mph text in the docs, and co-app/README.md does not exist yet (half-done). |
| Safety | 8/10 | The no-green-home ending "stay out of the red areas" makes yellow the go-ahead zone for basement homes (Services/COPredictor.swift:224). The windows line understates risk (COPredictor.swift:181). |
| Use & Validation | 5/10 | Simulation-only (pre-registered frozen, paired and wind-shadow tests). No user test, no sensor test, no expert review in the repo. |
| Originality | 8/10 | Strong combination: CONTAM surrogate + RoomPlan + hourly NWS + yard map + same-distance line. The novelty citation is honest that XGBoost-on-CONTAM itself is not new (docs/JUDGE_QA.md:56). |
| Process & Learning | n/a | Not assessable from the app. App-side evidence: AI_TOOLS_LOG has 9 "[eric: confirm]"/TODO placeholders, and almost all code is agent-written (rows 33-36). |
| Video | n/a | Not assessable from the app. |

**(a) As it stands: 55/75 = 73/100.**

**(b) After every fix in section 2: about 60.5/75 = 81/100.** The remaining ~19 points need real-world evidence (section 3): a sensor/tracer ranking test, user testing and expert review. Code cannot produce those.

## 2. Fixable in code/docs, ranked by points per hour (each one checked against the code)

1. **Rebuild in Xcode and run XCTest on the Mac, before anything else (gating).** 17 view files plus the new HowItWorksView changed after 06:45. I diffed each one against ios/sync_stage (07:21) and checked the component labels: ScreenTitle(title:caption:), MonoCaption(_:color:), QuietLink, HemeLinkRow, alarmInset(), Theme.Space.lg, DynamicTypeSize cases, shownPrediction, SpotHeat.greenSpots/pickBest, and the BestSpotExplain/RuleCompare signatures. I also searched for iOS 18-only APIs and found none. **I found no compile error.** The 06:45-07:21 edits to AppState and RootView have no baseline to diff against. If the build fails, the app scores 0. Protects everything.
2. **Paired-test miss: HemeFacts.swift:85-99.** "Twice in 20,736" leaves out the third never-seen miss: paired_spots pair 1329, 9.43 ppm, Lower risk at 1 kg/h (posthoc_green_misses.json). I checked its feature rows (rooms_f1g_main_c*.parquet, case 2659): wind 9.33 m/s, largest f_gen_downwind_room -0.81, 3 openings open, stair floor -2.9 m. So WindShadowGate.blocks is true, and the basement gate also blocks it. That miss surfaced *after* the wind-shadow pre-registration (09:22 vs 09:27). It is the only out-of-sample hit for the check (1 of 1). Add it to the page and to wind_shadow/RESULTS.md, labelled post-hoc. +1 (R&A/U&V).
3. **Say how rare Lower risk is.** The old caution text ("Lower risk is rare ... expect Warning") was removed from SafetyView.swift:39-41 and is not in HemeFacts. Recompute the rate with the wind-shadow check and add one line. +0.5 to +1 (claims match evidence).
4. **Windows wording: COPredictor.swift:181.** "Opening one near the generator can change this" is too narrow. The wind-shadow misses involve *any* open window with the generator downwind. Openings default to closed (HouseModel.swift:217), so the gate (WindShadowGate.swift:49) never fires for a family that later opens windows. Say "Opening any window or door can change this: check again." Stronger option: run the gate as if at least 1 opening were open. +0.5 Safety.
5. **Basement ending: COPredictor.swift:224-226.** Keep the advice, but add that yellow areas can still reach dangerous CO. Right now Warning reads as okay for these homes. +0.5 Safety.
6. **Docs.** Update the build status at HOW_IT_WORKS.md:10 (719 Linux tests; Xcode 06:45 Dec 18). Add the wind-shadow check, the paired test, the How it works page, SUGGESTED SPOT and mph. Write co-app/README.md. Fix the doc line numbers that HemeFacts cites as they shift. Workers are on this now. +1 R&A.
7. **Local need line in HemeFacts.why**, with a real local source [inferred: the team is in Central time; the KAUS example in HistoryView suggests Texas]. +0.5 O&R.
8. **(More than 1 h) Model-based "what-if" explanations.** Re-run the model with the nearest open window closed, or with the spot 10 ft farther out. Today's "Based on:" is a fixed-order heuristic, not attribution (AnswerExplain.swift:13-17). +1 SI.
9. **(More than 1 h) Background refresh (BGAppRefreshTask).** Checks now run only while the app is open (RedAlertNotifier.swift:52). This is honest, but weak. +0.5.

## 3. Not fixable in code: in-person tasks for the student

1. **Device check (Mac + LiDAR iPhone).** Build, run XCTest, then go through every screen at the largest text size and with VoiceOver. Screen-record it; that recording is evidence and video footage.
2. **User test.** Use 8-10 adults from at least 5 households who are not on the team and have never seen Heme. Each one scans a room and places a generator. Record: time to finish, errors, a 3-question quiz ("What does yellow mean? Can you run it at a yellow spot? What do you do if the alarm sounds?"), a SUS score, and whether anyone reads Warning as okay. Log any changes you make because of the test.
3. **Real-world ranking test.** With 1 fire department or university mentor, at 1-2 houses, compare 2-3 same-distance spots. Use a CO2 tracer, or a supervised generator, with 4-6 data-logging meters in rooms. Record ppm per minute for 1 h, a handheld anemometer reading, and which windows are open. Report whether Heme's ranking matched; ranking only, not ppm.
4. **Expert review.** 1-2 experts (fire marshal, industrial hygienist, ER/poison-center clinician) review the three levels, the 20 ft rule and the wording. Get a signed quote.
5. **Community need.** Survey 30+ local residents: do they own a generator, how far away do they run it, do they have a CO alarm. Also find one local outage/CO incident with a citable source.
6. **Paperwork.** Fill in the 9 placeholders in AI_TOOLS_LOG yourself, and write the PDF and the video in your own words.

## 4. Correctness/safety bugs (worst first)

1. COPredictor.swift:181 + HouseModel.swift:217 + WindShadowGate.swift:49: the wind-shadow protection depends on a window state the user enters once and that changes overnight. Green becomes easier when everything is marked closed.
2. COPredictor.swift:224: the basement ending makes yellow effectively actionable.
3. No crash, NaN or green-inside-20-ft path found. I checked the map pixel clamp (SpotMapView.swift:1072-1073), greenSpots (SpotMapView.swift:803), the AR discs (ARPlaceView.swift:684-698), the shownPrediction cap (AppState.swift:769-780) and the gate order (CoreMLPredictor.swift:466-520, 622-689, 739-870). The latest Linux harness run (lc_F1D) shows 719 tests, 0 failures.
