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
(Round 2 comparison, model v3, old rule; not re-run on the shipping model.) For the yes/no warning, not much. A straight line on our plume formula, with the same safety margin, catches about as many dangerous spots; the AI gives roughly 5-13 % fewer false alarms at 1 kg/h, and for the low-CO generator the plume line is slightly better. Where the AI clearly wins is the per-room number and the ranking of spots: typical error ×1.98 vs ×3.75, and spot ranking (Spearman) 0.90 vs 0.80. The ranking drives the lower-CO zone map.

**4. What exactly is the AI, and what isn't?**
The AI we built is an XGBoost model: 377 decision trees, each one correcting the earlier ones' errors, that predicts a room's 8-hour peak CO from 30 numbers. The scan uses Apple's RoomPlan, which is Apple's AI, not ours. The plume formula and CONTAM are physics, not AI. The final High risk / Warning / Lower risk answer is a fixed rule.

**5. Your test numbers look too good. 0 dangerous spots called "Lower risk"?**
On houses the model never saw, 0 of 9,305 spots at 70 ppm or more were green (the 20 ft rule called 362 of them OK), and 1 of 22,505 spots at 9 ppm or more. Four honest points. First, the app pays for it with caution: at 1 kg/h only 17.3 % of the truly low spots get green; 79.5 % get a yellow Warning. Second, counted over every merged version of the room list, 7 green spots did reach 9 ppm or more (17-24 ppm, 7-8 m from the house, none near 70). Third, about 3 % of the 70+ ppm spots (2.8 %) are yellow, not red, because red uses the plain estimate; that is why yellow always says CO could still reach dangerous levels. Fourth, we only have 6 house layouts (about 4 families), the range policy blocks all green on 2 of them, and a 7th house, like a real family's, can behave differently.

**6. Was the test set truly unseen?**
For training, early stopping, feature ranges and sizing the safety margin, yes: nested leave-one-house-out, so the test house was never used. On 17 Dec a separate leakage audit and a blind rebuild from scratch both confirmed that and reproduced the numbers. But we chose the features, the miss rate, the range policy, the 9 ppm red line and the model while looking at those same results. So these numbers are a development score, not a final exam. *Next step (say "done" only if it is): freeze everything and test once on NIST's attached-house models, which we have never used.*

**7. Why leave-one-house-out and not a normal random split?**
Our 50,000 runs use stretched and leakier copies of 6 real houses. A random split puts copies of the test house into training, and the model recognises it. Holding out a whole house with every copy is the closest we can get to "a family's new house".

**8. Why 9 ppm? Why the peak? What is 70 ppm for?**
9 ppm is Heme's cautious warning line, set from EPA's 8-hour outdoor air standard. Red ("High risk") means the worst room's plain middle estimate reaches 9 ppm, or the generator is closer than 3 ft. Green ("Lower risk") needs at least 20 ft from the house outline and the worst room × a safety multiplier m9 (×67.774 for an ordinary or "Not sure" generator, ×132.271 for a UL 2201 CO-reducing one) still under 9 ppm, plus in-range inputs, wind up to 10 m/s, openings confirmed and a live forecast. We use the 8-hour peak in each room, which is stricter than an 8-hour average. 70 ppm is only used in our test tables to mark clearly dangerous spots: UL 2034 home CO alarms must sound if CO stays at 70 ppm for 1 to 4 hours.

**9. Your plume formula is fitted to simulations. Which ones, and do they agree?**
Two NIST studies, both computer simulations. TN 1637 (2009) used CFD0, a RANS fluid-dynamics code without the hot exhaust; our main constants match it within about ×1.2-1.3, but that is in-sample because we fitted to it. TN 1666 (2010) used FDS, which includes the hot exhaust, and found much more CO far away; our main formula is about 10-22× too low at 9-11 m in moderate wind. So we fitted a second, cautious set to TN 1666 and size every warning on the higher of the two. Neither study was checked against outdoor measurements.

**10. How often does your app say each answer?**
On the held-out test at 1 kg/h: red 34 %, yellow 57 %, green 10 % of all spots. Inside 20 ft it never says green. Of the spots that truly stay below 9 ppm, 3.2 % are red, 79.5 % yellow and 17.3 % green. (The old rule said "Higher" for 67 % of all spots.)

**11. Does pointing the exhaust away matter in your model?**
Barely, and that is a known weakness. NIST TN 1666 found pointing the exhaust away cut indoor CO by 83-97 %. Our main plume has a very short exhaust jet (0.3 m), so the direction hardly changes our numbers (median worst room 4.9 vs 5.1 ppm, away vs toward). We still tell people to point it away, but we do not claim our numbers show the benefit.

**12. What about the attached garage?**
That is our biggest known blind spot. All the worst under-predictions are generators within 3.5 m of houses with an attached garage, where CO enters through the garage. None of our 30 inputs describes the CO outside the garage. The fix, for the next round, is two garage features. The app also measures distance to the outline including the garage. *Only say "the app asks about the garage" if it does.*

**13. Is the model on the phone the same as in Python?**
We copied the 377 trees into Core ML with our own code, because Apple's converter starts every answer at the wrong value. We store each threshold as the exact 32-bit number XGBoost uses. A tree-by-tree check of the saved model 3.0 file on 10,000 rows gave 0 different leaves and a largest error of 5.4e-6 (log10 units). *If done: we repeated it with Core ML on a Mac / iPhone.* If not done, say it is the next check.

**14. What if the scan is wrong: north, the garage, one big room?**
These are real risks the senior review measured on round 1. If the plan is not tied to north, the wind hits the house at the wrong angle (it made round 1 miss 2.4 % of dangerous spots). Leaving out the garage made it miss 6.8 %. Merging rooms into one lowered the worst-room prediction. When an input is outside the training range on the side that could hide more CO, the app will not say green; it says Warning and names the reason. *Only claim compass alignment and garage input if the app does them.*

**15. Is anyone else doing this? What is new here?**
Training a machine-learning model, including XGBoost, on CONTAM simulations is not new; a 2026 paper already trained XGBoost on CONTAM data (*citation to confirm, see below*). What is new is the combination: a phone LiDAR scan of the family's own house, a plume formula tuned to NIST's generator studies, a CONTAM-trained surrogate small enough to run on the phone, and per-home, per-spot guidance (High risk / Warning / Lower risk) on the device, with safety margins tested on houses the model never saw.

**16. Is this a CO detector? Could it give false reassurance?**
No, it is not a detector, and it never uses the word "safe". Green says exactly: "Lower predicted risk. Dangerous CO levels are still possible. Always use working CO alarms." Yellow says CO could still reach dangerous levels. If the model file cannot load, the app gives no answer at all rather than a guess. Results tell the family to keep working CO alarms, never run a generator in a garage or on a porch, and get outside and call 911 if the alarm sounds.

**17. What would change your mind?**
A real measurement that disagrees with the ranking: for example, a spot the app calls Lower risk showing more CO than a spot it calls High risk. That is exactly what a sensor test would check.

---

## Citation to confirm (novelty question)

eric: before judging, find and add the exact citation for the 2026 paper that trained XGBoost on CONTAM data (title, authors, journal, year, DOI). A quick web search on 15 Dec 2026 did not confirm it. One search lead, **not confirmed** to be the right paper or to use CONTAM: a White Rose eprint titled "Interpretable Machine Learning for Occupant-Specific PM2.5 Exposure Assessment" (https://eprints.whiterose.ac.uk/id/eprint/238283). Also check the research brief from the research thread, which collected surrogate-model papers. Do not cite anything you have not opened and read.

## Words to avoid

* "Safe" in any form ("not safe", "safe spot", "safer"), "risk-free", "guaranteed".
* The old labels "Higher", "Can't tell", "Lower" (the app now says High risk, Warning, Lower risk).
* "Yellow is okay" or "Warning is fine for a short time".
* "Validated against NIST" without "in-sample for TN 1637".
* "TN 1637 used FDS" (it used CFD0; TN 1666 used FDS).
* "Tested in real houses" or "accurate to X ppm in your home".
* "The AI beats physics" without saying "for ranking and room numbers, not for the yes/no warning".
