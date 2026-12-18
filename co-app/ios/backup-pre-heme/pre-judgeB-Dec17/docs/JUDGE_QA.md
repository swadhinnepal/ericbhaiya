# Hard judge questions, with honest answers

For eric. Short answers you can say out loud. Updated 17 Dec 2026 for the shipping three-level answer (**High risk** red / **Warning** yellow / **Lower risk** green, model 3.0). Rule numbers are from `model/validation/round3_v4/three_level_rule.md`, `.../revalidation_dec17/README.md` and `.../baseline_compare/README.md`; other numbers from `model/RESULTS.md`. If a judge pushes, it is fine to say "we don't know yet, and here is how we would find out". Never call a spot "safe", not even "not safe": just don't use the word.

*Before 17 Dec the app said Higher / Can't tell / Lower, and red meant "worst room × m70 (about ×97) ≥ 70 ppm". If a judge saw an older build or screenshot, say so plainly.*

Lines in *italics* are conditions: only say that part if it is true on judging day.

---

**1. How do you know it works in a real house?**
We don't yet. Our "truth" is a simulation: NIST's CONTAM program plus our outdoor plume formula. No CO was measured in a real house, and we never ran a generator. What we did test is whether the AI copies the simulator on house layouts it never saw. The next step is a sensor test with a fire department or university, checking whether spots rank in the same order, not exact ppm.

**2. Why not just run CONTAM on the phone?**
CONTAM needs every leak path and interior connection of the house, which a phone scan cannot see, and it does not run on iOS. Speed is not the main reason: one run takes about 0.03 s on a laptop. The AI learns from numbers the phone *can* compute.

**3. What does the AI add over your physics formula?**
(Round 3 re-run on the shipping model and rule, 17 Dec 2026, `model/validation/round3_v4/ai_vs_plume/results.md`; every method refitted on the same held-out houses, same safety margin.) The AI clearly wins on the per-room number, the ranking and the High-risk warning: typical room error ×1.89 vs ×2.91 for the best fitted formula, spot ranking (Spearman) 0.90 vs 0.82, and at 1 kg/h it flags 97.2 % of the ≥ 70 ppm spots red against 87.7 % for the best formula, with fewer false reds (3.5 % vs 4.2 %). It does not win on Lower risk: with the same margin, the plume formulas find slightly more truly low spots (20-22 % vs 17 %), with 0 green on ≥ 70 ppm for every method. So the AI's real job is the room-by-room numbers and the High-risk warning. (Older docs said ×1.98 vs ×3.75; that was the round-2 model and data.)

**4. What exactly is the AI, and what isn't?**
The AI we built is an XGBoost model: 377 decision trees, each one correcting the earlier ones' errors, that predicts a room's 8-hour peak CO from 30 numbers. The scan uses Apple's RoomPlan, which is Apple's AI, not ours. The plume formula and CONTAM are physics, not AI. The final High risk / Warning / Lower risk answer is a fixed rule.

**5. Your test numbers look too good. 0 dangerous spots called "Lower risk"?**
On houses the model never saw, 0 of 9,305 spots at 70 ppm or more were green (the 20 ft rule called 362 of them OK), and 1 of 22,505 spots at 9 ppm or more. Four honest points. First, the app pays for it with caution: at 1 kg/h only 17.3 % of the truly low spots get green; 79.5 % get a yellow Warning. Second, counted over every merged version of the room list, 7 green spots did reach 9 ppm or more (17-24 ppm, 7-8 m from the house, none near 70). Third, about 3 % of the 70+ ppm spots (2.8 % at 1 kg/h; 4.2 % at the app's default 3 kg/h, `size_rates.md`) are yellow, not red, because red uses the plain estimate; that is why yellow always says CO could still reach dangerous levels. Fourth, we only have 6 house layouts (about 4 families), the range policy blocks all green on 2 of them, and a 7th house, like a real family's, can behave differently. When we held each sibling pair out together (`family_out.md`), 70+ ppm spots were still never green, but red fell slightly (96.7 % vs 97.2 % at 1 kg/h; 95.4 % vs 95.8 % at 3 kg/h) and 2 green spots were truly 13-21 ppm instead of 1.

**6. Was the test set truly unseen?**
For training, early stopping, feature ranges and sizing the safety margin, yes: nested leave-one-house-out, so the test house was never used. On 17 Dec a separate leakage audit and a blind rebuild from scratch both confirmed that and reproduced the numbers. But we chose the features, the miss rate, the range policy, the 9 ppm red line and the model while looking at those same results. So these numbers are a development score, not a final exam. *Next step (say "done" only if it is): freeze everything and test once on NIST's attached-house models, which we have never used.*

**7. Why leave-one-house-out and not a normal random split?**
Our 50,000 runs use stretched and leakier copies of 6 real houses. A random split puts copies of the test house into training, and the model recognises it. Holding out a whole house with every copy is the closest we can get to "a family's new house".

**8. Why 9 ppm? Why the peak? What is 70 ppm for?**
9 ppm is Heme's cautious warning line, set from EPA's 8-hour outdoor air standard. Red ("High risk") means the worst room's plain middle estimate reaches 9 ppm, or the generator is closer than 3 ft. Green ("Lower risk") needs at least 20 ft from the house outline and the worst room × a safety multiplier m9 (×67.774 only for a small conventional generator at exactly 1 kg/h; ×132.271 for every other rate, including the default: generator size "Not sure" counts as large, 3 kg/h, from CPSC's measured CO rates, and UL 2201 CO-reducing is ×0.15) still under 9 ppm, plus in-range inputs, wind up to 10 m/s, openings confirmed and a live forecast. We use the 8-hour peak in each room, which is stricter than an 8-hour average. 70 ppm is only used in our test tables to mark clearly dangerous spots: UL 2034 home CO alarms must sound if CO stays at 70 ppm for 1 to 4 hours.

**9. Your plume formula is fitted to simulations. Which ones, and do they agree?**
Two NIST studies, both computer simulations. TN 1637 (2009) used CFD0, a RANS fluid-dynamics code without the hot exhaust; our main constants match it within about ×1.2-1.3, but that is in-sample because we fitted to it. TN 1666 (2010) used FDS, which includes the hot exhaust, and found much more CO far away; our main formula is about 10-22× too low at 9-11 m in moderate wind. So we fitted a second, cautious set to TN 1666 and size every warning on the higher of the two. Neither study was checked against outdoor measurements.

**10. How often does your app say each answer?**
On the held-out test at 1 kg/h: red 34 %, yellow 57 %, green 10 % of all spots; at the default 3 kg/h (size "Not sure"): red 47 %, yellow 47 %, green 6 %. Inside 20 ft it never says green. Of the spots that truly stay below 9 ppm, 3.2 % are red, 79.5 % yellow and 17.3 % green. (The old rule said "Higher" for 67 % of all spots.)

**11. Does pointing the exhaust away matter in your model?**
Barely, and that is a known weakness. NIST TN 1666 found pointing the exhaust away cut indoor CO by 83-97 %. Our main plume has a very short exhaust jet (0.3 m), so the direction hardly changes our numbers (median worst room 4.9 vs 5.1 ppm, away vs toward). We still tell people to point it away, but we do not claim our numbers show the benefit.

**12. What about the attached garage?**
That is our biggest known blind spot. All the worst under-predictions are generators within 3.5 m of houses with an attached garage, where CO enters through the garage. None of our 30 inputs describes the CO outside the garage. The fix, for the next round, is two garage features. The app also measures distance to the outline including the garage, and it asks whether there is an attached garage: until that is answered (and a "Yes" garage is in the plan), it never shows Lower risk.

**13. Is the model on the phone the same as in Python?**
We copied the 377 trees into Core ML with our own code, because Apple's converter starts every answer at the wrong value. We store each threshold as the exact 32-bit number XGBoost uses. A tree-by-tree check of the saved model 3.0 file on 10,000 rows gave 0 different leaves and a largest error of 5.4e-6 (log10 units). *If done: we repeated it with Core ML on a Mac / iPhone.* If not done, say it is the next check.

**14. What if the scan is wrong: north, the garage, one big room?**
These are real risks the senior review measured on round 1. If the plan is not tied to north, the wind hits the house at the wrong angle (it made round 1 miss 2.4 % of dangerous spots). Leaving out the garage made it miss 6.8 %. Merging rooms into one lowered the worst-room prediction. When an input is outside the training range on the side that could hide more CO, the app will not say green; it says Warning and names the reason. *Only claim compass alignment and garage input if the app does them.*

**15. Is anyone else doing this? What is new here?**
Training XGBoost on CONTAM simulations is not new: Abdalla and Peng (2026) trained an XGBoost metamodel on CONTAM-EnergyPlus co-simulations of 2,729 zones in UK university buildings, for outdoor PM2.5 that gets indoors (not CO, not generators). *Interpretable machine learning for occupant-specific PM2.5 exposure assessment in higher education buildings*, Journal of Building Engineering 121, 115632 (2026), DOI 10.1016/j.jobe.2026.115632 as listed on the record: https://eprints.whiterose.ac.uk/id/eprint/238283 (we opened the record and the PDF). What is new is the combination: a phone LiDAR scan of the family's own house, a plume formula tuned to NIST's generator studies, a CONTAM-trained surrogate small enough to run on the phone, and per-home, per-spot guidance (High risk / Warning / Lower risk) on the device, with safety margins tested on houses the model never saw.

| What exists | What it does | What it does not do | Source |
|---|---|---|---|
| CPSC 20 ft guidance | Run outside only, at least 20 ft from the house, exhaust pointed away, CO alarms | A rule of thumb for every house: no per-house or per-room prediction, no wind | https://www.cpsc.gov/Newsroom/News-Releases/2026/As-Winter-Storms-Threaten-Millions-in-the-US-CPSC-Issues-Safety-Tips-to-Help-Families-Prevent-Carbon-Monoxide-Poisoning-and-Fires |
| NIST TN 1637 (Wang and Emmerich, 2009) | CONTAM + CFD0 simulations of generator distance, exhaust direction, wind and window opening for one manufactured house | Simulation-only research on fixed houses; not a consumer tool | https://tsapps.nist.gov/publication/get_pdf.cfm?pub_id=902935 |
| NIST TN 1666 (Wang, Emmerich and Powell, 2010) | CONTAM + CFD0 + FDS simulations of distance and exhaust direction for a two-story house | Simulation-only research; not a consumer tool | https://www.nist.gov/publications/modeling-effects-outdoor-gasoline-powered-generator-use-indoor-carbon-monoxide-0 |
| Generator wattage / sizing calculators | Add up appliance watts to size a generator | No CO prediction, no placement advice | https://www.omnicalculator.com/everyday-life/generator-wattage |
| Smart CO alarms with phone apps | Send a phone alert when CO is present | Detect CO after it is in the home; no prediction before you start the generator | https://www.kidde.com/products/smart-co-alarms |
| CPSC fatality report, generators 2011-2021 (Hnatov, June 2022) | Counts 814 generator CO deaths; about 81 % residential; 22 deaths with the generator outside near a window, door or other opening | Counts deaths after the fact; gives no per-house placement answer. Heme tries to predict before the generator starts | https://www.cpsc.gov/s3fs-public/Fatal-Incidents-Associated-with-Non-Fire-Carbon-Monoxide-Poisioning-from-Engine-Driven-Generators-and-Other-Engine-Driven-Tools-2011-2021.pdf |
| CDC MMWR 55(9), CO poisonings after hurricanes Katrina/Rita, 2005 (2006) | Generators in 25 of 27 incidents; of 18 households, half had the generator outside but on average 3.2 ft from the home | Field report showing "outside" is not enough; no tool | https://www.cdc.gov/mmwr/preview/mmwrhtml/mm5509a4.htm |
| CDC MMWR 61(44), CO exposures after Hurricane Sandy (2012) | 263 poison-center CO exposures in 8 states; cites a minimum 25 ft placement distance | Fixed distance for every house; no wind, layout or room detail | https://www.cdc.gov/mmwr/preview/mmwrhtml/mm6144a5.htm |
| CPSC staff, stationary (standby) generators and CO, Hurricane Ida case study (June 2025) | 105 affected homes; exhaust travelled at least 25 ft, so the 5 ft NFPA 37 clearance is inadequate; recommends at least 25 ft to openings | Installed standby units, field investigation; not portable generators, no prediction | https://www.cpsc.gov/s3fs-public/Report-on-stationary-gen-CO-hazard-FINAL.pdf |
| NIST, Persily et al., CO exposure from portable generators in U.S. residences (Indoor Air 2014) | About 100,000 CONTAM runs of 87 dwellings, varying generator location, emission rate and weather | Population-level research; Heme turns CONTAM runs into a per-house answer on a phone | https://www.nist.gov/publications/simulation-study-carbon-monoxide-exposure-portable-generators-us-residences |
| NIST TN 1925 (Emmerich, Polidoro, Dols, 2016) | CONTAM runs of generators in garages, basements, crawlspaces and rooms of 40 buildings; lower emission rates cut peak CO 40 % to over 90 % | Generators inside or attached to the building; Heme covers generators outside | https://nvlpubs.nist.gov/nistpubs/TechnicalNotes/NIST.TN.1925.pdf |
| NIST TN 2049 (Emmerich et al., 2019) | Measured CO from 5 generators with a simulated CO shutoff in a test house and garage, and checked CONTAM against the measurements | Lab measurements of shutoffs in one test house; not placement advice | https://nvlpubs.nist.gov/nistpubs/TechnicalNotes/NIST.TN.2049.pdf |
| NIST TN 2202 (Emmerich et al., NIST and CPSC, 2022) | About 140,000 CONTAM runs in 40 buildings, with and without PGMA G300 / UL 2201 CO mitigation | Supports standards, not one family's yard; Heme uses the same idea that UL 2201 lowers emissions | https://nvlpubs.nist.gov/nistpubs/TechnicalNotes/NIST.TN.2202.pdf |
| Wang and Geyer, geometry-conditioned neural networks for indoor environments (arXiv 2610.15885) | U-Net surrogates of OpenFOAM CFD predict indoor airflow and temperature in about 0.1 s vs 5-10 min per CFD case | Surrogate idea is shared; it covers airflow/temperature in single rooms, not CO from an outdoor source | https://arxiv.org/pdf/2610.15885 |
| **Heme** | Per-house, per-room CO prediction from a phone LiDAR scan, using an XGBoost surrogate trained on NIST CONTAM runs, with a tested three-level rule | Not a detector; simulated houses, not measured | `model/validation/round3_v4/baseline_compare/README.md` |

Heme vs the 20 ft rule (simulation only: nested leave-one-house-out, round 3, 1 kg/h, truth = cautious upper label, from `baseline_compare/README.md`):

| Rule | >= 70 ppm spots called OK (of 9,305) | >= 9 ppm called OK (of 22,505) | low (< 9) spots called OK (of 27,495) |
|---|---|---|---|
| Heme green "Lower risk" | 0 | 1 | 4,761 (17.3 %) |
| 20 ft (6.1 m) | 362 | 2,973 | 16,183 (58.9 %) |

In a search on 17 Dec we did not find any app or tool that predicts indoor CO for a chosen generator spot at a particular house; public guidance is a fixed distance (20 ft from CPSC, 25 ft in the CDC Sandy report and CPSC's standby-generator report). Say "we did not find one", not "there is none".

Say it this way: in our simulations, the 20 ft rule alone let 362 very dangerous spots through and Heme's green let none through; the price is that Heme calls far fewer spots green. These are simulated houses, not measurements.

**16. Is this a CO detector? Could it give false reassurance?**
No, it is not a detector, and it never uses the word "safe". Green says exactly: "Lower predicted risk for this spot over the next 8 forecast hours. Dangerous CO levels are still possible. Always use working CO alarms." Green needs the live forecast and never appears on the demo house. Yellow says CO could still reach dangerous levels. If the model file cannot load, the app gives no answer at all rather than a guess. Results tell the family to keep working CO alarms, never run a generator in a garage or on a porch, and get outside and call 911 if the alarm sounds.

**17. What would change your mind?**
A real measurement that disagrees with the ranking: for example, a spot the app calls Lower risk showing more CO than a spot it calls High risk. That is exactly what a sensor test would check.

---

## Novelty citation (checked 17 Dec 2026)

The 2026 XGBoost-on-CONTAM paper in question 15 is confirmed: Abdalla, T. and Peng, C., "Interpretable machine learning for occupant-specific PM2.5 exposure assessment in higher education buildings", Journal of Building Engineering 121, 115632 (2026), DOI 10.1016/j.jobe.2026.115632 (as listed on https://eprints.whiterose.ac.uk/id/eprint/238283). It uses CONTAM-EnergyPlus co-simulation and XGBoost for PM2.5, not CO and not generators. Do not cite anything you have not opened and read.

## Words to avoid

* "Safe" in any form ("not safe", "safe spot", "safer"), "risk-free", "guaranteed".
* The old labels "Higher", "Can't tell", "Lower" (the app now says High risk, Warning, Lower risk).
* "Yellow is okay" or "Warning is fine for a short time".
* "Validated against NIST" without "in-sample for TN 1637".
* "TN 1637 used FDS" (it used CFD0; TN 1666 used FDS).
* "Tested in real houses" or "accurate to X ppm in your home".
* "The AI beats physics" without saying "for room numbers, ranking and High risk, not for Lower risk".
