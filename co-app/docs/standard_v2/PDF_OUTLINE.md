# Heme PDF outline (High School Standard Track, v2)

This is the plan for the written PDF. The mock that follows it is `Heme_Standard_MOCK.pdf` in this folder. Yellow boxes in the mock are yours to write. Everything in the mock is a first-person draft for you to rewrite in your own words.

## The rules (guidebook pp. 17-18, 23-24)

- One PDF, 30 MB or less.
- Title page plus at most 10 pages. The mock is title page plus exactly 10.
- 12 point text or larger. The mock's smallest text is 12 pt.
- Sections in this order: Title page, Summary, The Objective, The Solution, Safety, Learning Achievements, Next Steps, References and Acknowledgements.
- Summary is 1 page at most.
- Every AI tool has to be named. Leaving one out can disqualify the entry.
- Due December 23, 4 PM Central.

## Page budget

| Section | Mock pages | Length | Rubric points it feeds |
|---|---|---|---|
| Title page | not counted | 1 | none |
| 1. Summary | 1 | about 0.6 page | all (first impression) |
| 2. The Objective | 1 to 2 | about 1.4 pages | Objective and community relevance, 10 |
| 3. The Solution | 3 to 5 | about 2.5 pages | SI Solution, 20. Originality and Creativity, 10 |
| 4. Safety | 5 to 6 | about 0.8 page | Safety, 10 |
| 5. Learning Achievements | 6 to 9 | about 3 pages | Process and Learning, 15. Research and Accuracy, 15. Use and Validation, 10 |
| 6. Next Steps | 9 | about 0.5 page | Use and Validation, Process |
| 7. References, AI tools, Acknowledgements | 9 to 10 | about 1.2 pages | Research and Accuracy |

Page 10 has only about 15% of empty room. When you fill a yellow box, replace the placeholder text. Do not add on top of it, or the PDF goes to 11 pages.

The video (10 points) is planned in `VIDEO_PLAN.md`.

## Section by section

### Title page
Project name (Heme), one-line description, track, team name, your name, grade, school, city and state, Team Leader, date. Logo.

**You fill in:** school, grade, city, Team Leader name.

### 1. Summary (1 page max)
1. The problem in two sentences: people run generators too close to the house after storms, and CO gets inside.
2. What Heme does: scan the house, place the generator, see a color for that spot before starting it.
3. How it works in one sentence: an AI model trained on NIST house simulations.
4. The main result: on 50,000 test spots, Heme's green let through 0 of 9,305 deadly spots. The 20 foot rule let through 362.
5. The honest limit: all tests are against computer simulations, not a real generator. Heme never says "safe".
6. What comes next.

### 2. The Objective
- **Your community story** (yellow box). One real storm or outage near you, and what people did with generators.
- **A photo** from your neighborhood (yellow box).
- **Table 1: neighbor survey** (yellow box). Ask 10 to 20 homes: do you own a generator, where do you run it, do you know the 20 foot rule, do you have a CO alarm.
- Who is affected and why the current advice is not enough.
- National facts with sources (CPSC, CDC).

This section is worth 10 points and judges score local evidence. The survey is the fastest way to earn them.

### 3. The Solution
- **What exists today** (table): CO alarms, the 20 foot rule, generator shutoff sensors, and Heme. What each one does and misses. Includes the line that I searched and did not find an app that does this.
- **Figure 1:** the four steps. Simulate, train the AI, on the phone, answer.
- **How it works**, four short numbered paragraphs.
- **Table 2: the three answers.** High risk (red), Warning (yellow), Lower risk (green), and the exact rule for each.
- **Figure 2:** phone screenshots (yellow boxes) and the yard map.
- **Why AI, and why this is creative.** Includes the honest part: a simple formula finds slightly more green spots, but the AI is more accurate and catches more red.

**You fill in:** 3 real screenshots from your iPhone (scan, place, result).

### 4. Safety
- Physical: no generator was ever run for this project. Heme never says "safe". Red inside 3 feet no matter what. Green is never allowed inside 20 feet.
- Emotional: the wording avoids scaring people or giving false comfort.
- Data: the scan stays on the phone.
- Limits: what Heme does not know (attached garages, shared walls, unusual houses).

### 5. Learning Achievements
- **Roles** (yellow box): who did what. What you did, what the AI tools did.
- **Table 3: timeline**, December 15 to 18. Check the dates.
- **How I checked the work:** hide one house, then a never-used set of townhouses with the rules written down first.
- **Figure 3: results bars.** Hidden houses and never-used townhouses, next to the 20 foot rule.
- Accuracy in plain numbers, including the misses: 1 green spot out of 13,200 mid-level spots on the hidden houses, 2 out of 12,163 on the townhouses.
- **Four things that went wrong** and what I learned from each.
- **Table 4: user test** (yellow box). 8 to 10 people try the app.
- **What I researched and learned** (yellow box).

### 6. Next Steps
- A real-world check using harmless CO₂ as a tracer, with an adult, never a generator.
- Garages and shared walls.
- **If I advance to regionals** (the guidebook asks for this).
- What it would take to release the app.

### 7. References and Acknowledgements
- 21 numbered references with short links.
- **Table: every AI and SI tool I used**, and what for.
- **Acknowledgements** (yellow box).

**You fill in:** any tool not listed (for example the icon or logo tool), and the people who helped.

## Your to-do list for the PDF

1. Community story and photo.
2. Neighbor survey, 10 to 20 homes.
3. Three iPhone screenshots.
4. Roles, and who the Team Leader is.
5. Check the timeline dates.
6. User test with 8 to 10 people, then fill Table 4.
7. "What I researched and learned" in your own words.
8. The number of automated tests. One review saw 617. Use the number Xcode shows you.
9. Any missing AI tool, and acknowledgements.
10. Rewrite every section in your own voice.

## Things to check before you submit

- **Screenshot text.** Words inside the map picture and phone screenshots print smaller than 12 pt. The rule is about document text, so this is probably fine, but keep screenshots large and explain them in the caption.
- **CPSC death total.** Our notes have two different totals for the same report (789 and 742 to 749). The mock leaves the total out. Open the report and check before you quote one.
- **Red line change.** The townhouse test rules were written down while the red line was 9 ppm. Red moved to 3 ppm after. Only the green results were fixed in advance. The mock says this. Keep it.
- **No "safe", no real generator claims.** Every result is against a simulation.
- Export, then check: 11 pages total, under 30 MB, links work.

## Where the numbers come from

All in `co-app/model/validation/round3_v4/`: `red_sooner/k_table.md` (hidden houses, current rule), `frozen_house/RESULTS.md` (never-used townhouses), `baseline_compare/README.md` (20 foot rule and distance rules), `ai_vs_plume/results.md` (AI vs formula), `shuffle_vs_loho/results.md` (41 vs 72 margin).
