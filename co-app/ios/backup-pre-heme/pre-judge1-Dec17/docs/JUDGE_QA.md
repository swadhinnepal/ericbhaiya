# Hard judge questions, with honest answers

For eric. Short answers you can say out loud. Numbers are from `model/RESULTS.md` (round 2, 15 Dec 2026). If a judge pushes, it is fine to say "we don't know yet, and here is how we would find out". Never call a spot "safe".

Lines in *italics* are conditions: only say that part if it is true on judging day.

---

**1. How do you know it works in a real house?**
We don't yet. Our "truth" is a simulation: NIST's CONTAM program plus our outdoor plume formula. No CO was measured in a real house, and we never ran a generator. What we did test is whether the AI copies the simulator on house layouts it never saw. The next step is a sensor test with a fire department or university, checking whether spots rank in the same order, not exact ppm.

**2. Why not just run CONTAM on the phone?**
CONTAM needs every leak path and interior connection of the house, which a phone scan cannot see, and it does not run on iOS. Speed is not the main reason: one run takes about 0.03 s on a laptop. The AI learns from numbers the phone *can* compute.

**3. What does the AI add over your physics formula?**
For the yes/no warning, not much. A straight line on our plume formula, with the same safety margin, catches about as many dangerous spots; the AI gives roughly 5-13 % fewer false alarms at 1 kg/h, and for the low-CO generator the plume line is slightly better. Where the AI clearly wins is the per-room number and the ranking of spots: typical error ×1.98 vs ×3.75, and spot ranking (Spearman) 0.90 vs 0.80. The ranking drives the lower-CO zone map.

**4. What exactly is the AI, and what isn't?**
The AI we built is an XGBoost model: 377 decision trees, each one correcting the earlier ones' errors, that predicts a room's 8-hour peak CO from 30 numbers. The scan uses Apple's RoomPlan, which is Apple's AI, not ours. The plume formula and CONTAM are physics, not AI. The final Lower / Can't tell / Higher answer is a fixed rule.

**5. Your test numbers look too good. 0 dangerous spots called "Lower"?**
Three honest points. First, the app pays for it with caution: at 1 kg/h it says Higher for 61 % of spots that stay below 70 ppm (the 20 ft rule: 55 %). Second, count by house, not by spot: we only have 6 house layouts, and 4 of 6 had no missed warning. Third, the multiplier a single house needed ranged from ×28 to ×2,154, so a 7th house, like a real family's, can need more than any of ours.

**6. Was the test set truly unseen?**
For training, early stopping and sizing the safety margin, yes: nested leave-one-house-out, so the test house was never used. But we chose the features, the miss rate and the model while looking at those same results. So these numbers are a development score, not a final exam. *Next step (say "done" only if it is): freeze everything and test once on NIST's attached-house models, which we have never used.*

**7. Why leave-one-house-out and not a normal random split?**
Our 50,000 runs use stretched and leakier copies of 6 real houses. A random split puts copies of the test house into training, and the model recognises it. Holding out a whole house with every copy is the closest we can get to "a family's new house".

**8. Why 70 ppm and 9 ppm? Why the peak?**
70 ppm is the level at which UL 2034 home CO alarms must sound within 1-4 hours. 9 ppm is the EPA 8-hour outdoor standard. We use the 8-hour peak in each room, which is stricter than an 8-hour average.

**9. Your plume formula is fitted to simulations. Which ones, and do they agree?**
Two NIST studies, both computer simulations. TN 1637 (2009) used CFD0, a RANS fluid-dynamics code without the hot exhaust; our main constants match it within about ×1.2-1.3, but that is in-sample because we fitted to it. TN 1666 (2010) used FDS, which includes the hot exhaust, and found much more CO far away; our main formula is about 10-22× too low at 9-11 m in moderate wind. So we fitted a second, cautious set to TN 1666 and size every warning on the higher of the two. Neither study was checked against outdoor measurements.

**10. How often does your app say "Higher"?**
At 1 kg/h: Higher 67 %, Can't tell 20 %, Lower 13 % of all spots. For a 0.15 kg/h low-CO generator: Higher 32 %, Can't tell 39 %, Lower 29 %. Beyond 20 ft with a normal generator it still says Higher for 46 % of spots, because distance alone does not make a spot low-CO.

**11. Does pointing the exhaust away matter in your model?**
Barely, and that is a known weakness. NIST TN 1666 found pointing the exhaust away cut indoor CO by 83-97 %. Our main plume has a very short exhaust jet (0.3 m), so the direction hardly changes our numbers (median worst room 4.9 vs 5.1 ppm, away vs toward). We still tell people to point it away, but we do not claim our numbers show the benefit.

**12. What about the attached garage?**
That is our biggest known blind spot. All the worst under-predictions are generators within 3.5 m of houses with an attached garage, where CO enters through the garage. None of our 30 inputs describes the CO outside the garage. The fix, for the next round, is two garage features. The app also measures distance to the outline including the garage. *Only say "the app asks about the garage" if it does.*

**13. Is the model on the phone the same as in Python?**
We copied the 377 trees into Core ML with our own code, because Apple's converter starts every answer at the wrong value. We store each threshold as the exact 32-bit number XGBoost uses. A tree-by-tree check of the saved file on 10,000 rows gave 0 different leaves and a largest error of 4.7e-6. *If done: we repeated it with Core ML on a Mac / iPhone.* If not done, say it is the next check.

**14. What if the scan is wrong: north, the garage, one big room?**
These are real risks the senior review measured on round 1. If the plan is not tied to north, the wind hits the house at the wrong angle (it made round 1 miss 2.4 % of dangerous spots). Leaving out the garage made it miss 6.8 %. Merging rooms into one lowered the worst-room prediction. The app answers "Can't tell" when any input is outside the training range. *Only claim compass alignment and garage input if the app does them.*

**15. Is anyone else doing this? What is new here?**
Training a machine-learning model, including XGBoost, on CONTAM simulations is not new; a 2026 paper already trained XGBoost on CONTAM data (*citation to confirm, see below*). What is new is the combination: a phone LiDAR scan of the family's own house, a plume formula tuned to NIST's generator studies, a CONTAM-trained surrogate small enough to run on the phone, and per-home, per-spot guidance (Lower / Can't tell / Higher) on the device, with safety margins tested on houses the model never saw.

**16. Is this a CO detector? Could it give false reassurance?**
No, it is not a detector, and it never says "safe". "Lower predicted CO" means lower than other spots in our simulations. Every result tells the family to run a battery CO alarm and never run a generator in a garage or on a porch.

**17. What would change your mind?**
A real measurement that disagrees with the ranking: for example, a spot the app calls Lower showing more CO than a spot it calls Higher. That is exactly what a sensor test would check.

---

## Citation to confirm (novelty question)

eric: before judging, find and add the exact citation for the 2026 paper that trained XGBoost on CONTAM data (title, authors, journal, year, DOI). A quick web search on 15 Dec 2026 did not confirm it. One search lead, **not confirmed** to be the right paper or to use CONTAM: a White Rose eprint titled "Interpretable Machine Learning for Occupant-Specific PM2.5 Exposure Assessment" (https://eprints.whiterose.ac.uk/id/eprint/238283). Also check the research brief from the research thread, which collected surrogate-model papers. Do not cite anything you have not opened and read.

## Words to avoid

* "Safe", "risk-free", "guaranteed".
* "Validated against NIST" without "in-sample for TN 1637".
* "TN 1637 used FDS" (it used CFD0; TN 1666 used FDS).
* "Tested in real houses" or "accurate to X ppm in your home".
* "The AI beats physics" without saying "for ranking and room numbers, not for the yes/no warning".
