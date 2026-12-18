# Heme video plan, Standard Track (version 2)

Written Dec 18, 2026 for eric to rewrite in his own words. The video is worth 10 points: "clear, engaging, and demonstrates the feasibility and potential of the proposal."

## The idea in one line

One story, told in order: **my street, the problem, the real app on my phone, how I know it works, what it can't do.** The app is on screen for more than a third of the video, because seeing it work is the proof.

## Rules this plan follows

- 4:00 maximum. Judges stop watching at 4:00, and credits count. This plan ends at 3:55.
- Filmed horizontally. Phone screen recordings are vertical, so put them in the middle of a dark frame with a caption beside them.
- Link with no password, 300 MB or less. Test it on two computers without signing in.
- Must include things that are **not** in the PDF. Here those are scene 6 (the shuffled test) and seeing the app run live.
- Never film a running generator. Use it switched off and with no fuel.
- Words to avoid: safe, safer, guaranteed, "tested in real houses", "accurate to X ppm".

## What changed from version 1, and why

| Change | Why |
|---|---|
| Opens on a person and a place, not a statistic | Standard Track scores community relevance. A local story is also a stronger hook. |
| New 12-second moment: two spots at the same distance get different answers | This is the clearest proof that Heme does more than the 20 ft rule. It also earns Originality, the first tie-break. |
| "What surprised me" now has a real number (41 vs 72) | The shuffled test has now been run. A number is more convincing than a claim. |
| New result: houses never used at all | The frozen test on 6 NIST townhouses was done on Dec 17. It is the strongest evidence you have. |
| All numbers use the shipping rule (red from 3 ppm) | Version 1 used the older 9 ppm red line. |
| Narration cut from about 600 words to about 520 | Version 1 ran long. A calm pace is about 135 words a minute. |

## Script

Narration is about 519 words, which is about 3:45 of speech at a calm pace. Lines in [brackets] are for eric to fill in with real facts.

### 1. My street (0:00 to 0:22)

**Show:** Your street or house at dusk. A real photo from an outage if you have one. Then a family or neighbor's generator, switched off.

**Say:** "[Your story, two sentences. Example: In the (month, year) storm, my street lost power for (N) days. (N) of my neighbors ran generators.] Every year, about a hundred Americans die from generator carbon monoxide. Some of them did put it outside, just too close to a door or window."

### 2. The gap (0:22 to 0:42)

**Show:** The yard with "20 ft" drawn on screen. Then a CO alarm on a wall.

**Say:** "The advice is one number: keep it twenty feet from the house. But wind, the shape of the house and open windows all change where the exhaust goes. A CO alarm matters, but it only sounds after the gas is inside. I wanted a tool that helps before the engine starts. I call it Heme."

### 3. Into the app (0:42 to 0:46)

**Show:** The Higgsfield clip: the camera pushes from you holding the iPhone into the screen and lands on Heme's Home screen. Cut straight to your real screen recording of the same screen.

**Say:** Nothing. Let the music carry it.

### 4. The real app (0:46 to 1:42)

**Show:** Real screen recordings only, with you over the shoulder in two shots: the LiDAR scan, checking windows and doors, picking the generator, placing it in AR, the red result with room numbers, the yard map ("where to put it instead"), then a green result.

**Say:** "First I scan the house. The phone finds the rooms, doors and windows. I mark which windows are open and pick my generator. Then I place it in AR, right where it would sit outside. Heme checks the wind forecast and answers in about a second. By the back door, it says High risk, and shows which room would get the most carbon monoxide. Now watch this. These two spots are the same distance from the house. One is red and one is green, because of the wind and the windows. A fixed distance can't tell you that. Heme never says a spot is safe. Green means lower predicted risk, and you still need a CO alarm."

*Film what the app really shows at your house. Change the words to match it. If you cannot find two same-distance spots with different colors on the day, say "these two spots" and show any two spots with different answers.*

### 5. How it works (1:42 to 2:12)

**Show:** A NIST house model open in CONTAM on the computer. The simulation runs scrolling. Then a simple four-box diagram: scan, 30 numbers, model, answer.

**Say:** "How does a phone know? Scientists at NIST have a program called CONTAM that simulates how gas moves through a house. A phone can't run it. So I ran it fifty thousand times on NIST house models, with different winds, distances and open windows. Then I trained an AI model called XGBoost to copy those results using thirty numbers a phone can measure."

### 6. The test that almost fooled me (2:12 to 2:42, video only)

**Show:** Six house icons. Shuffle them like cards, with a big "41". Then pull one house out, grey it, with a big "72".

**Say:** "The biggest lesson was how to test it. My runs are copies of six houses. When I shuffled them all together, the model had already seen each test house, and the test said a safety margin of forty-one was enough. When I hid one whole house at a time, the honest answer was seventy-two. A family's house is always new to the model, so I only trust the second test."

### 7. A neighbor tries it (2:42 to 2:57)

**Show:** A neighbor or family member using the app on their own: scanning, placing, reading the result. Get their permission first, and a parent's if they are under 18.

**Say:** "[One real result from your user test. Example: I asked (N) neighbors to try it. (N) finished without help, and (N) knew that green does not mean safe.]"

### 8. Results and limits (2:57 to 3:37)

**Show:** Two number cards. Card 1: "Dangerous spots called OK: Heme 0, 20 ft rule 362." Card 2: "Houses never used: 0 of 8,573." Then plain text: "Simulation, not a CO meter."

**Say:** "So does it work? On hidden houses, there were about nine thousand truly dangerous spots. Heme called none of them green. The twenty foot rule called three hundred sixty-two of them okay. Then I froze the app and tested once on six townhouse designs it had never used. Again, zero dangerous spots were green. But I have to be honest. These are simulations, not real measurements. A room's number can be off by two times or more, and attached garages are a weak spot. That is why Heme works next to a CO alarm, not instead of one."

### 9. Close (3:37 to 3:55)

**Show:** You, on camera, outside. Then the Heme logo on black with small text: "AI tools used are listed in the written proposal."

**Say:** "Next, I'll test it in real houses with a harmless tracer gas, and with [my local fire department]. Heme can't stop the next storm. But it can help my neighbors choose a better spot before they pull the cord."

## Timing check

| Scene | Seconds | Words (about) |
|---|---|---|
| 1 My street | 22 | 49 |
| 2 The gap | 20 | 55 |
| 3 Into the app | 4 | 0 |
| 4 The real app | 56 | 117 |
| 5 How it works | 30 | 63 |
| 6 The test that almost fooled me | 30 | 70 |
| 7 A neighbor tries it | 15 | 28 |
| 8 Results and limits | 40 | 98 |
| 9 Close | 18 | 39 |
| **Total** | **3:55** | **about 519, counting the example lines in brackets** |

If the read-through goes past 3:50, cut in this order: the last sentence of scene 5, the "attached garages" words in scene 8, then shorten the scan narration in scene 4. Do not cut the app footage.

## Where each number comes from

| What you say | Source file in co-app/model/validation/ |
|---|---|
| 0 of 9,305 dangerous spots green; 20 ft rule called 362 OK | round3_v4/baseline_compare/README.md (hidden-house test, 1 kg/h generator, 70 ppm or more) |
| 0 of 8,573 on never-used townhouses | frozen_house/RESULTS.md (test rule written down before any prediction) |
| Margin 41 vs 72 | round3_v4/shuffle_vs_loho/results.md (40.7 shuffled, 72.3 hiding whole houses) |
| "Off by two times or more" | frozen_house/RESULTS.md section 4 (typical error 1.9 to 2.4 times) |
| "About a hundred Americans a year" | CPSC news release, January 2026 |

"Dangerous" here means the worst room reaches 70 ppm or more, the level where home CO alarms must sound within 1 to 4 hours. Say that on a caption if a judge might wonder.

## Shot list

Film everything in landscape. Record narration separately so you can redo lines.

- [ ] Your street or house at dusk; outage photo if you have one (scene 1)
- [ ] A generator, off and with no fuel (scenes 1, 2)
- [ ] A CO alarm on a wall (scene 2)
- [ ] You holding the iPhone with Heme's Home screen showing: the start frame for Higgsfield (scene 3)
- [ ] Screen recording: scan, check openings, choose generator, AR placement, red result, yard map, green result (scene 4)
- [ ] Screen recording: two spots at the same distance with different answers (scene 4)
- [ ] Over-the-shoulder shots of you scanning and placing (scene 4)
- [ ] Computer screen: a NIST house in CONTAM, and the simulation runs (scene 5)
- [ ] Four-box diagram: scan, 30 numbers, model, answer (scene 5)
- [ ] Animation or whiteboard: six houses, "41" and "72" (scene 6)
- [ ] A neighbor using the app, with permission (scene 7)
- [ ] Number cards: "0 vs 362" and "0 of 8,573" (scene 8)
- [ ] You on camera for the close; logo end card with the AI tools line (scene 9)
- [ ] Full read-through with a timer: 3:50 or less
- [ ] Upload early; test the link on two computers with no sign-in

## The Higgsfield transition (scene 3)

1. Start image: a still of you holding the iPhone with Heme's Home screen visible.
2. End image, if the model accepts one: a screenshot of the real Home screen.
3. Prompt: "Smooth cinematic push-in toward the iPhone screen in the person's hand. The camera passes through the glass into the glowing app screen, with white airflow lines streaming past. It ends full-frame on the app's home screen on black. No text, no new interface. 4 seconds."
4. Use it only as a transition. Every app screen after it must be a real recording. List Higgsfield in the PDF's AI tools table.

## Before you film

- [ ] The newest app build is on your iPhone and the Results screen shows all three levels.
- [ ] You have done one full dry run at your house and know which spots give red and green.
- [ ] Your user test is done, so scene 7 has a real number.
- [ ] You have written your own lines for scenes 1, 7 and 9.
