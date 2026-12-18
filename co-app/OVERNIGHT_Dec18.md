# Heme overnight work, Dec 18 2026 (kept up to date as it goes)

eric's ask (3:30 am CT): keep judging and fixing the app non-stop until the usage limit, aim for 100 on the app part, skip anything that needs people in person, then list what eric must do in person. Fable 5.2 leads and judges; Opus 5.5 workers fix. No Mac/Xcode steps tonight.

## Scores (harsh Fable judge, app + repo only, normalised to 100)
- Round 1 (Fable, ~2:30 am CT): 75/100. Ceiling after its plan: ~84; ~88 with user testing.
- Round 2 (Fable, ~5 am CT): 80/100. Code-only ceiling ~84; ~92 with eric's in-person work; Fable says 100 isn't reachable without a real-house measurement, a never-seen detached house and an outside review.
- Independent Opus judge (R8, ~5 am CT, did not see earlier reviews): 73/100, ~81 after code/doc fixes (most of which were then done in round 2).
- Round 3 (Fable, ~6:30 am CT): 83/100. Independent Opus judge R9: 72/100 (it scores Use & Validation 3/10 with no user test yet), no safety bugs.
- FINAL (Fable, ~7:15 am CT): 84/100 (62.75 of 75 assessable). This is the code-only ceiling: no more code work moves the score. With eric's in-person work: about 93. 100 is not reachable without a real-house measurement.
- All judge reports and plans: docs/standard_v2/judging/ (F1-F4 Fable, R8/R9 independent, the Codex review).

## What changed tonight
- Wave 7b: plain wording sweep (feet, "Rooms & openings", "HEME'S GUESS", shorter headlines); impossible weather (temperature outside -90..60 C, NaN wind direction) can never give Lower risk.
- F1-A: new "How Heme's AI works" page (steps, test results, where it was wrong, sources), linked from Home and the caution page; caution page shortened.
- F1-B: homes Heme can never mark green (basement, 14+ rooms) no longer told "don't run it here" (eric approved the words).
- F1-C: "BEST SPOT" is now "SUGGESTED SPOT" and prefers a spot with green all around it; "Past 20 ft, and still High risk" line; same-distance line on the map.
- F1-D: downwind-with-window-open check, pre-registered and passed on the never-seen houses, shipped. It removes the known misses (0 Lower risk at 9 ppm+), but Lower risk gets about 3.5x rarer at the default size (248 -> 70 of 60,000 spots).
- F1-F: plan, 3D and AR pictures use the same capped answer as Results.
- F1-G: same-distance simulator test (6,000 CONTAM runs): when Heme rated two same-distance spots differently, the simulator agreed 94.9% of the time at 3 kg/h (89.3% at 1 kg/h). model/validation/paired_spots/RESULTS.md
- F1-H: wind in mph, temperature in F, areas in sq ft.

- F1-E / F1-I: repo front door (co-app/README.md); claims checker (model/validation/app_claims/check_claims.py: every number on the app's info pages checked against the result files, 65 pass, 0 fail); docs updated; downwind check explained on the How it works page; room sizes and openings in feet.
- Round 2 (F2): a specific line under the map when no spot is Lower risk (whole yard red / green starts N ft past your yard / a window is marked open); the downwind Warning no longer says "move it farther"; basement homes also told "Yellow areas can still reach dangerous CO"; Lower-risk headline now says opening ANY window or door can change it; caution page says "Expect Warning most of the time" (70 of 60,000 test spots got Lower risk); a third never-seen miss (9.4 ppm, found by the same-distance test) is caught by the downwind check, which was fixed before that test ran (model/validation/wind_shadow_paired/).
- Round 3 (F3) and the tidy pass: the line under the map before north is set says the map is the worst of 8 wind directions and "It can't show Lower risk that way: tap Set north above." (F3-A, wording tightened in the tidy pass); the caution page's Lower-risk sentence is now "70 of 22,455 spots at 20 ft or more, all on one house plan" (F3-B); the repo's GenSpot.xcodeproj has the GenSpotTests target (F3-D). Tidy pass: GenSpot-ios.zip rebuilt from the current GenSpot/, GenSpotTests/ and GenSpot.xcodeproj/ (current model; old zip and the pre-F3D project file moved to ios/backup-pre-heme/); doc counts updated. Linux: 771 tests, 0 failures, 1 skipped (~13:00 UTC).
- Never-seen detached house: NIST's published detached-house files can't be used (old CONTAM format, the 2006 ones not drawn to scale). Recorded in model/validation/detached_unseen/. Optional: open NIST's NZERTF file in CONTAM 3.4 on the Windows PC and re-save it, then it can be tested.
- Build safety: a lint of all 27 screen files found no build breaks (ios/linux_check/UI_LINT.md). Linux: 761 tests, 0 failures. Nothing since ~12:45 am CT has been built in Xcode yet.
- Waiting on eric: the decision card "Replace 'don't run it here' for every home?" (recommended: yes).
- In-person kit with every step, a CSV template and a summariser: docs/standard_v2/IN_PERSON_KIT.md. Numbers that changed tonight (for the PDF/video): docs/standard_v2/NUMBERS_CHANGED_Dec18.md.

## What only eric can do (final, in order; full steps in docs/standard_v2/IN_PERSON_KIT.md; never run a generator for any of it)

Two decisions first (3 minutes):
- A. Answer the card: replace "If no spot shows Lower risk, don't run it here" for every home, like basement homes? (Recommended: yes. Claude builds it in under an hour. +0.25)
- B. Tell Claude your city or county, so one sourced local fact can go on the "How Heme's AI works" page. (Up to +0.5 Objective)

Then:
1. Build and run (1-2 h): copy the newest source folders to the Mac (keep the Mac's own project file), Cmd-B (send Claude any red errors), Cmd-R on the iPhone, Cmd-U. Record the build result, Xcode's test counts (Linux shows 771) and a screen recording of every tab. Nothing from tonight counts until this is done. (SI +1.5)
2. Look at tonight's changes on the phone (15 min): a Warning answer, a map with no green, the map before north is set, the "How Heme's AI works" page. Screenshot each; note anything cut off.
3. User test (2-3 h): 5-8 adults who own or might use a generator (2+ who have run one), 15 min each, same 5 tasks, no help. Record in docs/standard_v2/user_test_TEMPLATE.csv: where they got stuck, what "Warning" means in their words, would they run it at a Warning spot, did they see the CO alarm/911 line, trust 1-5. No names (P1, P2...). (Use & Validation +2.25, the biggest gain)
4. One red alert (15 min): get a High risk alert to arrive on the phone; screenshot with the time.
5. AR check (15 min): place the generator in AR at 2 spots (a box as stand-in); compare AR feet with plan feet.
6. Interviews (5 min each): 3-5 generator owners, or a fire department/utility contact. Where did you put it last outage, how many feet, CO alarms, heard of the 20 ft rule? One quote each, no names. (Objective +1.5 with decision B)
7. Tape-measure check (30 min): 5 spots at your house, app feet vs tape feet; did any spot near 20 ft change level?
8. Wind check (10 min): a ribbon on a stick vs the app's wind arrow, twice.
9. Largest text + VoiceOver (10 min): one pass through each screen, screen-recorded.
10. Fill the [eric: confirm] rows in docs/AI_TOOLS_LOG.md (20 min).
11. Practice explaining it out loud with docs/JUDGE_QA.md (1 h).
12. Optional: a firefighter or electrician looks at the three answers and the caution page; write down two things they said. (Safety +0.25)
13. Optional: on the Windows PC, open NIST's net-zero house file in CONTAM 3.4 and save it again (model/validation/detached_unseen/FEASIBILITY.md); then Claude can try a never-seen detached house.

Numbers that changed tonight (for the PDF and video): docs/standard_v2/NUMBERS_CHANGED_Dec18.md.
