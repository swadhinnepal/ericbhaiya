---
tags: [project, ai, si-challenge]
status: active
updated: 2026-12-15
---
# GenSpot

My Presidential SI Challenge entry (High School Trailblazer Track). GenSpot is an iPhone app that scans your house with LiDAR, lets you place a portable generator in the yard, and predicts which rooms would get the most carbon monoxide (CO) tonight. For each spot it gives one of three answers: **Higher risk**, **Can't tell (move it farther)**, or **Lower predicted CO**. It never says "safe".

Code: `Documents/GenSpot` (open `GenSpot.xcodeproj` in Xcode). The master copy of the code, model and docs is in the Claude project files under `co-app/`.

> [!warning] Rules I never break
> - Never say "safe". Only 3 answers: Higher risk / Can't tell / Lower predicted CO.
> - Nothing closer than CPSC's 20 ft (6.1 m) is ever "Lower".
> - Always tell people to run a battery CO alarm.
> - The scan stays on the phone. The only thing sent out is a rounded location, to the National Weather Service, for tonight's wind.
> - Never run a real generator (not for testing, not for the video).
> - Credit Apple RoomPlan for the room scan.
> - I write the PDF narrative and record the video myself. Every AI tool I use gets logged and cited.

## The problem
- Portable generators kill nearly 100 people a year in the U.S. with CO (CPSC, Jan 2026), often when the generator is outside but too close to the house.
- The official advice is one rule for every house: at least 20 ft away, exhaust pointed away. Real houses differ (windows, vents, wind, which side the bedrooms are on).
- No app predicts CO room by room for your own house. Generator apps like GenCheck and GenDash only do power load and fuel.
- NIST has simulation studies of generator CO (TN 1637, TN 1666) but no real outdoor-at-a-distance measurements.

## How it works (big picture)
```
 SLOW PHYSICS (once, on a computer)              FAST AI (every tap, on the iPhone)
 6 NIST house files (real U.S. house types)      LiDAR scan of MY house (Apple RoomPlan)
   + stretched / leakier variants                  -> place the generator (drag in 3D or AR)
 plume formula: CO in the yard air at every        -> tonight's wind + temperature (NWS)
 crack, vent, door, open window (tuned to NIST       + indoor temperature
 TN 1637 / TN 1666)                                -> 30 numbers per room (same math, in Swift)
 NIST CONTAM: moves that air room by room,         -> Core ML model -> CO per room in ms
 every 5 min for 8 hours                           -> decision rule -> Higher / Can't tell / Lower
 50,000 runs -> 533,329 room rows -> XGBoost       -> Results: rooms, lower-CO zone, 3D airflow
```
The physics is slow and needs things a phone can't see (every hidden crack in the walls). So it runs 50,000 times ahead of time, and a small AI model learns to copy its answers from things a phone *can* measure.

| Part | Is it AI? |
|---|---|
| Room scan (RoomPlan) | Yes, but it's **Apple's** AI. Credit it. |
| Plume formula | No. Physics formula with constants fitted to NIST simulations. |
| CONTAM | No. NIST's airflow simulator. |
| **CO model (XGBoost)** | **Yes. This is the AI I built.** Trained on CONTAM's answers. |
| Decision rule | No. A fixed rule whose two numbers were sized by testing. |
| 3D airflow lines | No. A picture of the idea. The numbers come from the model. |

## The AI model
- **Training data:** 6 NIST house layouts (DH-A1, DH-A2, DH-B1, DH-B2, DH-C1 and the manufactured home MH-A1, from NIST Case Study 20). 50,000 CONTAM runs (ContamX 3.4.1 via `contamxpy`), 8 hours each, HVAC off (power outage). Generator 0.9 to 20 m from the house, wind 0.1 to 10 m/s, outdoor -10 to 35 °C, 0 to 3 open windows, leaky and tight houses. Houses stretched 0.8 to 1.25x for variety. 0 failed runs.
- **One row per room, 30 features:** distances, downwind or not, exhaust direction, room size and floor, outside wall, open windows, wind, temperature gap, leakage, house size, plus 8 numbers from the plume formula. 533,329 rows.
- **Model:** XGBoost, 377 trees, depth 8, learning rate 0.03. Built-in physics rules: more distance can never raise CO, more plume CO can never lower it. It predicts log10(ppm + 0.05).
- **Testing:** leave one house out, nested. Hide a house, train on the other 5, size the safety margins on those 5 only, then test on the hidden one. Repeat for all 6.
- **On the phone:** exported to Core ML (`GenSpotCO.mlmodel`, 4.3 MB). The Swift port of the plume formula was checked against the Python (0.0 difference on 318,101 values). The full Core ML check on the Mac is still to do.

## Results (1 kg/h generator, 50,000 spots, houses the model never saw)
| CONTAM worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule says "OK" |
|---|---|---|---|---|
| below 9 ppm (28,647 spots) | 6,251 | 9,885 | 12,511 | 16,831 |
| 9 to 70 ppm (13,152) | **1** | 356 | 12,795 | **2,023** |
| 70 ppm or more (8,201) | **0** | 7 | 8,194 | **291** |

- **The app never called a dangerous spot "Lower":** 0 of 8,201 spots where a room reached 70 ppm. The 20 ft rule said "OK" for 291 of them.
- **When it says Lower, it's almost always right:** 1 of 6,252 Lower calls reached even 9 ppm. Of the spots the 20 ft rule calls OK, 12% reach 9 ppm or more.
- **The price is caution:** it says Higher a lot (67% of spots at 1 kg/h).
- **Honest part:** for the yes/no warning, the AI is only a little better than a straight line on the plume formula. Where the AI clearly wins is **ranking spots and rooms**: median error about 2x vs 3.75x for the best physics line, Spearman 0.90 for spots. That ranking is what powers the lower-CO zone map.

## Warning rules (what the app says)
1. Run the model on every room. `worst` = the highest room CO.
2. **Higher** if `worst x m70 >= 70 ppm` (m70 = 102.6 for 1 kg/h, 46.9 for 0.15 kg/h).
3. **Lower** only if the generator is at least 20 ft from the house outline (garage included) **and** `worst x m9 < 9 ppm` (m9 = 113.7 / 27.8).
4. Otherwise **Can't tell**. Also Can't tell when the wind is over 10 m/s or the house or weather is outside what the model learned from.

Changes made in the app on Dec 15 (both only add caution):
- **Under 3 ft from the house = Higher risk by rule**, without asking the model. ("Anything on the wall is bad.")
- **A high prediction is always Higher**, even outside the training range. Being out of range can only block "Lower", never a warning.
- "Can't tell" now says the real reason (for example, "this house has fewer rooms than the NIST test houses").

## The app (screens)
- **Intro + Home:** glowing 3D house, the problem in one line, Start or "try it on the demo house".
- **Scan:** Apple RoomPlan LiDAR scan, indoor or outdoor mode. After the scan, label each opening (window, door, archway, hallway, vent) and whether it leads outside. Records true north from the compass during the scan.
- **Rooms & windows:** fix room names, bedrooms, openings, and north.
- **Place:** drag the generator in 3D, two fingers to turn the exhaust, or place it in AR on the real lawn. Live weather from the National Weather Service or set it by hand, plus indoor temperature. Shows feet to the nearest opening and the 20 ft minimum.
- **Results:** the big answer, peak ppm and room, 3D airflow with glowing orange-to-blue streamlines, the shaded lower-CO zone, room by room with reasons, and "Always run a CO alarm".
- **Safety:** how GenSpot stays cautious, credits (Apple RoomPlan, NIST CONTAM).

## Tech
- Swift, SwiftUI, iOS 17+, Xcode synced-folder project
- RoomPlan (scan), ARKit/RealityKit (AR placement), SceneKit (3D view), CoreLocation (compass, true north), Core ML (model)
- Python: CONTAM (`contamxpy`), XGBoost, coremltools
- Claude (Opus 5.5) helped build the code and pipeline. Logged in `co-app/docs/AI_TOOLS_LOG.md`.

## Decisions
- Three answers, never "safe", because a model can be wrong and a CO alarm is the only real check.
- Per-room model, not per-house: with 6 houses, per-room gives 533,329 examples instead of 6 kinds of house.
- Safety margins sized so that 999 of 1,000 dangerous spots get caught on houses the model never saw.
- The rule we tested is the exact rule the app runs (written once in Python, once in Swift).
- Margins sized on the cautious "upper" truth (the worse of two NIST plume studies), because the two studies disagree.
- Pitch the AI as **ranking spots**, which is where it beats physics. Don't claim it beats the 20 ft rule at everything.
- Unknown north: try all 8 wind directions, use the worst, and never say Lower.
- My house will be the 7th test house in the video. A generator is never running on film.

## Honest limitations
- The "truth" is a simulation (CONTAM + plume formula), not real CO measurements.
- The two NIST plume studies disagree a lot far from the generator, so margins are big.
- Only 6 base house layouts. A 7th house can need a bigger margin than any of them.
- Exhaust direction barely changes the plume formula, but NIST TN 1666 found pointing it away cut indoor CO by 83 to 97%. Still tell people to point it away.
- Garage blind spot: the worst misses are generators close to attached garages.
- No frozen test house yet (plan: NIST's attached houses, AH-*).
- Model 3.0 covers 1 to 15 rooms, smaller houses, calm air (0 wind) and up to 6 open windows and doors. Over 15 rooms still can't get "Lower".

## Current state (Dec 15, 10:20 AM)
- All 33 Swift files + the Core ML model **built clean on the first try** (9:24 AM) and ran in the iPhone 18 Pro simulator with real AI answers.
- The newest fixes (high CO always Higher, real Can't tell reasons, calm wind) are on the Mac but need one more Run in Xcode.
- Model 3.0 (v4) is done and in the app code: merged rooms (like a real scan), smaller houses, wind from 0, up to 6 open windows and doors. The demo house went from 0% Lower to 40%. It still has to be copied to the Mac and built.
- iPhone: needs to be plugged in and unlocked so Xcode can see it.

## To do
- [ ] Rebuild in Xcode (Run, then Replace) and check the new messages
- [ ] Plug in my iPhone and run it on the phone
- [ ] Copy model 3.0 + code to the Mac, build, and re-run the parity check
- [ ] Run the Core ML parity check on the Mac (48 cases)
- [ ] Scan my house and check the north arrow
- [ ] Frozen test on NIST AH-* houses
- [ ] Garage features
- [ ] Register the team with a Team Leader (teacher) by **Dec 18, 5 pm ET**
- [ ] Write the PDF myself and record the video, due **Dec 23, 5 pm ET**
- [ ] Keep the AI tools log up to date and cite every AI tool

## Deadlines and submission rules
- **Dec 18, 2026, 5:00 pm ET (4:00 pm my time):** team registered by a Team Leader
- **Dec 23, 2026, 5:00 pm ET (4:00 pm my time):** PDF and video submitted
- PDF: one file, 30 MB max, 10 pages + title page, 12 pt font or bigger. Sections in order: Title, Summary (1 page), Objective, Solution, Safety, Research Supporting the Novel Approach, Learning Achievements, Next Steps, References.
- Video: 4 min max, 300 MB, link with no password.
- Scoring: SI Solution 20, Use and Validation 20, Research Supporting Novelty 15 (first tie-break), Process and Learning 15, National Challenge 10, Safety 10, Video 10.

## Links
- Game plan: https://claude.ai/artifact/PdMWrq2JGGdi5zqQpQDKX8
- Research brief (rules + sourced facts): https://claude.ai/artifact/UbVmPcg5xmwm7zDarFCgCY
- Trailblazer fit review: https://claude.ai/artifact/J7vBNWTt63EgqAt5jARJQN
- Docs in `co-app/docs/`: HOW_IT_WORKS (full explanation), TRAINING_WALKTHROUGH (the code step by step, with a quiz), JUDGE_QA (hard judge questions), AI_TOOLS_LOG
- Full results: `co-app/model/RESULTS.md`

## Log
- 2026-12-15 ~2:00 AM: Picked GenSpot over Settlement Watch. Gate: a full CONTAM run + 1,000 sweep runs by Dec 17 (passed).
- 2026-12-15 2:37 AM: Xcode project and signing set up on my Mac.
- 2026-12-15 4:39 AM: First full build ran in the simulator: Home, Scan, demo house, Place, Results.
- 2026-12-15 6:00-6:40 AM: True north from the compass, the new physics (v3) ported to Swift, UI fixes (bigger Place scene, smooth CO glow, Home title, Scan buttons).
- 2026-12-15 6:50 AM: Model v3 done. Tested rule: 0 of 8,201 dangerous spots called Lower.
- 2026-12-15 9:24 AM: All 33 files + the AI model built clean on the first try. Real AI answers in the simulator.
- 2026-12-15 9:31 AM: Under 3 ft from the house is now Higher risk by rule. Airflow tag says "Airflow lines are illustrative".
- 2026-12-15 9:35 AM: Found the demo house (5 rooms) is outside the model's training (7 to 15 rooms), so it said Can't tell everywhere. Fixed the app so high CO always warns and Can't tell gives the real reason. Model v4 started to cover smaller houses.
- 2026-12-15 10:30 AM: Model 3.0 (v4) ready. Out of range now only blocks "Lower", and only where it matters. Put it in the app code; the Mac went offline before it could be copied.
