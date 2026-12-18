# Heme in-person kit (for eric, Dec 18 to Dec 23, 2026)

Everything here is a job only you can do. No code can earn these points. Each job says how long it takes, what to bring, the steps, what to write down, and which rubric part it helps.

Written Dec 18 2026 by a Claude Opus 5.5 worker (list it in `docs/AI_TOOLS_LOG.md`). Nothing here is a result yet: every result line is blank until you fill it in.

## Safety rules for every job (never break these)

1. **Never run a generator for any job here.** Not for a test, not for a photo, not for the video. If one is in a shot, it is switched off with no fuel.
2. **Never put a generator near the house to "check" anything.** For the tape-measure and AR checks, use a box, cone or bucket as a stand-in.
3. **No CO, CO2 tracer or smoke experiments**, unless a qualified adult (fire department, university mentor) runs them. That is a "Next Steps" item, not this week.
4. **Other people's homes:** scan someone's home only with their OK (and a parent's OK if they are under 18). The scan stays on the phone. Never put their floor plan, address, street photo or name in the PDF or video.
5. **No names or addresses in the write-up.** Use P1, P2... for testers and H1, H2... for households. A first name in the video only with their spoken OK on camera.
6. If anyone says a CO alarm went off for real, that is not a test: everyone outside, call 911.

## The plan for the 5 days

| Day | Jobs | Time |
|---|---|---|
| Fri Dec 18 | Job 1 Build and run. Job 4 Red-alert check. Job 5 Tape measure. Job 6 AR and wind check | about 3 h |
| Sat Dec 19 to Sun Dec 20 | Job 2 User test (5 to 8 people). Job 3 Interviews (3 to 5 owners). Do them on the same visits | about 4 to 5 h |
| Mon Dec 21 | Run the summary script. Put the tables in the PDF. Job 7 AI log | about 2 h |
| Tue Dec 22 | Job 8 Practice explaining. Film the video | about 3 h |
| Wed Dec 23 | Final read, export, submit **before noon** (deadline 4 PM CT) | 1 h |

## Which rubric part each job helps

| Job | Rubric part |
|---|---|
| 1 Build and run, 4 red alert, 6 AR | SI Solution (20): proof the app really runs on a phone |
| 2 User test | Use & Validation (10): the biggest gap. Also SI (wording that real people understand) |
| 3 Interviews | Objective & Relevance (10): community insight |
| 5 Tape measure, 6 wind | Use & Validation and Research & Accuracy: a small real-world check |
| 7 AI log, 8 Explaining | Process & Learning (15) and the video: your own words |

---

## Job 1. Build and run in Xcode (1 to 2 h)

**Bring:** MacBook with Xcode, iPhone 18 Pro Max, its cable.

**Steps**
1. Copy the newest app files to the Mac the way `ios/XCODE_SETUP.md` says (copy the source folders; do **not** copy the project file over your Mac project).
2. Open the project in Xcode. Pick your iPhone at the top.
3. Press **Cmd-B** (build). If red errors show, screenshot the whole red list and paste it in the Claude thread. Fix, then build again until it says "Build Succeeded".
4. Press **Cmd-R** (run). Heme opens on the phone. Tap through every tab once: Home, Scan, Place, Results, History, Safety, "How Heme's AI works".
5. Pick an iPhone simulator at the top, then press **Cmd-U** (run the tests). Wait for it to finish. Open the Test navigator (diamond icon on the left).
6. Optional, 10 min (an outside judge asked for it): on the phone, turn on the largest text size (Settings > Accessibility > Display & Text Size > Larger Text) and VoiceOver, and go through each screen once. Screen-record it (Control Center > Screen Recording). Write down anything that is cut off or read out wrong.

**Write down**
- Build: succeeded / failed. Date and time: ______
- Tests: ______ passed, ______ failed, ______ skipped (use the number Xcode shows, not any number from the docs)
- Any red error text, word for word: ______

**Screenshots (keep all, they go in the PDF and video):** "Build Succeeded"; the test result summary; Home; a finished scan; the Place screen with the generator; one red result; the "Where to put it instead" map; the Safety page.

---

## Job 2. User test (5 to 8 people, about 15 min each)

**Who:** 5 to 8 people from **at least 3 different households** (more is better; an outside judge suggested 5 households). Adults who own a generator or might use one are best. **Never anyone on your team**, and not someone who has already seen Heme. Anyone under 18 needs a parent's OK.

**Bring:** your iPhone with the newest build, a timer (second phone or watch), the sheet `user_test_TEMPLATE.csv` (or a paper copy of the codes below), a pen.

**Where:** at your house is easiest (they scan one room of your house). At their home only if they say yes to a scan; the scan stays on your phone and is never shared.

**Read this out loud first (the consent line)**
> "I'm testing an app I made for a school AI challenge. It guesses where carbon monoxide from a generator could go. You'll try five small tasks and answer a few questions. I'm testing the app, not you. I'll only write notes, no recording and no names. We will not run a generator. You can stop any time. Is that OK?"

Only go on if they say yes (and a parent says yes for anyone under 18). Write `yes` in the consent column.

**Rules while they try it:** don't help or hint. If they are stuck for 2 minutes, say "let's move on" and mark the task `fail`. Write down **where** they got stuck.

**The five tasks** (codes T1 to T5; time each one in seconds)

| Code | Say to them | Pass if... |
|---|---|---|
| T1 | "Scan one room of this house." (No LiDAR time? "Open the example house.") | The room shows on the plan without your help |
| T2 | "Put the generator somewhere in the yard and get Heme's answer." | They place it and tap Predict CO and an answer shows |
| T3 | "Tell me out loud what that answer means." | They name the color's meaning and do **not** call a yellow or green spot "safe" or "fine" |
| T4 | "Find a better spot for the generator." | They use the "Where to put it instead" map and point at a better spot, or say no spot shows Lower risk |
| T5 | "Find where Heme says what it can't know." | They reach "What Heme can't know" on the Safety page within 60 seconds |

**The three understanding questions** (codes Q1 to Q3; write their words, then mark right or wrong)

| Code | Ask | Counts as right |
|---|---|---|
| Q1 | "What does yellow mean?" | Something like: Heme can't say it's lower risk; CO could still get in; a warning, not an OK |
| Q2 | "Can you run it at a yellow spot?" | They do **not** say "yes, it's fine". Right answers: move it farther / try another spot / if no spot shows Lower risk, don't run it there / keep a CO alarm on |
| Q3 | "What do you do when the CO alarm sounds?" | Get everyone outside and call 911 |

Q2 is the most important one. If anyone reads Warning as "OK to run", write their exact words: that is the main thing a judge will look for.

**Five ratings** (codes R1 to R5; 1 = strongly disagree, 5 = strongly agree)
- R1 "It was easy to use."
- R2 "I understood the answer."
- R3 "I'd trust it more than the 20 ft rule alone."
- R4 "The wording was calm."
- R5 "I'd use it in a power outage."

**Three things they said** (codes S1 to S3): write their words exactly, in quotes.

**After each person:** if they scanned their own home, ask if they want it deleted now (Safety > "Delete all my data" deletes **everything** on your phone, including your own scan; so it's easier to test at your house).

**After everyone:** write 2 or 3 changes you would make because of what you saw (even if you can't make them before Dec 23). Judges score "what you changed because of testing". If you do change a word in the app with Claude's help, write down what and why.

**Write down** (in `user_test_TEMPLATE.csv`, one row per person per code; see "Filling the CSV" at the end).

**Helps:** Use & Validation (biggest gap), SI Solution.

---

## Job 3. Interviews with generator owners (3 to 5 people, 5 min each)

**Who:** people who own a generator (neighbors, family friends, people at church or a store, a hardware-store worker). They can be the same people as Job 2, but ask the interview questions **before** they see Heme, so the app doesn't change their answers.

**Consent line:** "I'm doing a school project on generator safety. Can I ask you five quick questions? No names, just notes."

**Questions**
1. "When you run your generator, how do you pick the spot?"
2. "Have you heard of keeping it 20 feet from the house?"
3. "Where does the cord go into the house: a window, a door, the garage?"
4. "Do you have CO alarms? Where?"
5. "What would make you move it somewhere else?"

**Write down** (one line per person, no names):

| Person | Household | How they pick the spot | Heard of 20 ft? | Cord goes in through | CO alarms | What would make them move it |
|---|---|---|---|---|---|---|
| I1 | H_ | | | | | |
| I2 | H_ | | | | | |
| I3 | H_ | | | | | |

Also: one quote you can use in the PDF ("Can I quote you without your name?"), and one photo only with their OK (no house numbers, faces or street signs).

If you can: one local outage or storm with a source (a local news story, your utility's outage page) for the "community story" box.

**Helps:** Objective & Relevance (community insight).

---

## Job 4. Red-alert notification check (15 min)

**Bring:** your iPhone. Your own scan (the example house never sends alerts).

**Steps**
1. On the Place screen of **your own scanned house**, drag the generator right against a wall on the plan (under 3 ft). This is only on the screen; nothing is put outside.
2. Tap **Predict CO**. It must say High risk (under 3 ft is always High risk).
3. When the phone asks to allow notifications, tap **Allow**. (Missed it? Settings > Notifications > Heme > Allow.)
4. Keep Heme open on the screen. An alert should arrive. If nothing comes in 2 minutes, close Heme and open it again once.
5. Screenshot the alert (side button + volume up), on the lock screen if you can.
6. Clean up: move the generator back to a normal spot and tap Predict CO again, so the test alert stops.

**Write down:** alert arrived: yes / no; how many seconds after Predict CO: ______; the alert's words: ______.

**Helps:** SI Solution (a feature proven on the phone).

---

## Job 5. Tape-measure check at your house (30 min)

**Bring:** a 50 ft or 100 ft tape, a helper, a box or cone as the stand-in generator (never a real generator), your iPhone.

**Steps** (5 spots, all outside, all at least 3 ft from the house)
1. Put the box at a spot in the yard.
2. In Heme, **Place in AR**, line up, and place the generator where the box is. Write the feet Heme shows ("Placed __ ft from the house", or "__ FT FROM HOUSE" on the Place screen).
3. Tape from the box to the nearest house wall, straight out. Write the feet.
4. Repeat at 5 spots: try about 10 ft, 15 ft, 20 ft, 25 ft and 30 ft.

| Spot | Heme says (ft) | Tape (ft) | Difference (ft) |
|---|---|---|---|
| A | | | |
| B | | | |
| C | | | |
| D | | | |
| E | | | |

**Write down:** the largest difference: ______ ft.

**What to expect (so it doesn't surprise you):** Heme measures to the scanned wall lines, which sit near the inside face of the wall, so it may read a little farther than your tape. AR placement can also drift by about 3 ft (`docs/HOW_IT_WORKS.md`, "Spots placed in AR"). That is why Heme needs about 24 ft for green when you place in AR. Report whatever you get. A big difference is a finding, not a failure.

**Helps:** Use & Validation, Research & Accuracy (a small real-world check).

---

## Job 6. AR check and wind check (15 min each)

**AR check.** Place the stand-in box at 2 spots. Place it in AR, tap Done, and look at the plan. Does the generator on the plan sit where the box really is (same side, about the same distance)? Screenshot both. Write: spot 1 matches yes/no, spot 2 matches yes/no, notes.

**Wind check.** Tie a ribbon to a stick in the open yard, away from the house. Compare where the ribbon says the wind comes **from** with Heme's wind line on the Place screen ("WIND 4 MPH FROM SSW" style; tap Weather and use live weather). The ribbon blows **away** from where the wind comes from. Do it twice, at two different times. Heme uses the National Weather Service forecast for your area, so small differences near a house are normal. Write: time, wind from (ribbon: N, NE, E...), wind from (Heme), same or within one step (e.g. S vs SSW) or not.

No CO, no generator, no smoke.

**Helps:** SI Solution (AR works on a real phone), Use & Validation.

---

## Job 7. Fill the AI_TOOLS_LOG placeholders (20 min)

Open `docs/AI_TOOLS_LOG.md` and search for `[eric:`. There were 13 lines with one on Dec 18. For each, replace the bracket with the true answer in your own words (which model, which build result, which worker did what). If you don't know, write "not sure" instead of guessing. Add any tool that is missing (icon or logo tool, Higgsfield, any grammar tool). Leaving a tool out can disqualify the entry.

**Helps:** Process & Learning; protects against disqualification.

---

## Job 8. Practice explaining each part (1 h)

Say each part out loud in 30 seconds, without reading, then check yourself against `docs/JUDGE_QA.md` and `docs/HOW_IT_WORKS.md`:
1. The problem, with your community story from Job 3.
2. What Heme does (scan, place, answer).
3. How the AI works (CONTAM simulations, XGBoost, 30 numbers from the phone).
4. What the three colors mean, and why green is rare.
5. How you tested it, and that every test is a simulation, not a real house.
6. What went wrong and what you learned.
7. What users told you (Job 2), and what you changed.
8. What you would do next (a real-world check with a fire department or university, with a tracer gas, never a generator).

Before you say any number, check it in `NUMBERS_CHANGED_Dec18.md`: several changed on Dec 18.

**Helps:** Process & Learning, the video, and any judge Q&A.

---

## Optional (30 min): one expert's view

Show the three answers and the Safety page to a firefighter, fire marshal or licensed electrician. Ask: "Is anything here wrong or confusing?" Write down two things they said, and ask if you may quote them by job title only.

**Helps:** Safety, Objective.

---

## Filling the CSV and making the PDF table

`user_test_TEMPLATE.csv` has one row per person per code. Columns:

| Column | What goes in it |
|---|---|
| `tester` | P1, P2... (never a name) |
| `household` | H1, H2... (same letter for people who live together) |
| `consent` | `yes` only if they agreed (rows without `yes` are left out) |
| `owns_generator` | yes / no / maybe |
| `code` | T1-T5, Q1-Q3, R1-R5, S1-S3 (already filled for P1 to P8) |
| `result` | T: `pass` or `fail`. Q: `right` or `wrong`. R: a number 1 to 5. S: leave empty |
| `seconds` | T rows only: time for the task |
| `notes` | where they got stuck (T), their words (Q), the quote (S) |

Leave rows empty for people you didn't test; the script skips them. Then run, in the `docs/standard_v2/` folder:

```
python3 summarize_user_test.py user_test_TEMPLATE.csv
```

It prints the tables for the PDF (testers, households, tasks passed, median time, quiz right, mean ratings) and every quote. Copy the tables into the PDF's Table 4 and the video's scene 7. It never adds rows you didn't type. With an empty sheet it prints "no data yet".

## Checklist before you submit

- [ ] Build result and test count from Xcode (Job 1)
- [ ] 5 to 8 testers, 3+ households, table from the script (Job 2)
- [ ] 3 to 5 interview lines and one quote (Job 3)
- [ ] Alert screenshot (Job 4)
- [ ] Tape table and largest difference (Job 5)
- [ ] AR and wind notes (Job 6)
- [ ] No `[eric:` left in the AI log (Job 7)
- [ ] Every number checked against `NUMBERS_CHANGED_Dec18.md`
- [ ] No names, addresses or other people's floor plans in the PDF or video
- [ ] No sentence says "safe", "tested in real houses" or claims a measurement you didn't make
