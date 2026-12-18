# GenSpot AI model: round 3 results (training table `rooms_v4`, model 3.0)

> **Update, Dec 17 2026 evening: the shipping red line is now 3 ppm** (red if the worst room's middle estimate x kg/h x 3 >= 9 ppm, or closer than 0.9144 m; green unchanged; model 3.0 unchanged). The tables in this file use the earlier 9 ppm red line (k = 1). Numbers for k = 3 are in `model/validation/red_sooner/k_table.md`: at 1 kg/h on hidden houses, >= 70 ppm spots shown yellow drop from 2.8 % to 0.7 % (never-seen townhouses: 3.1 % to 0.6 %), while < 9 ppm spots shown red rise from 3.5 % to 13.4 % (townhouses: 18.7 % to 30.0 %). At the app's 3 kg/h default: 4.2 % to 1.1 % yellow-dangerous, 5 % to 20 % low spots red. Still 0 green on >= 70 ppm spots.

## Round 4 (17 Dec 2026, 22:45-23:15 UTC): model 4.0 tried, NOT shipped - the app keeps model 3.0

We retrained the same recipe on the 6 training houses plus 4 NIST townhouses (AH-A_(1), AH-A_(2), AH-C_(1), AH-C_(2))
and kept the AH-B family out of everything for a pre-registered final test (`validation/round4/RESULTS.md`).
GREEN stayed safe (0 spots >= 70 ppm green in development and on AH-B; 0 >= 9 ppm green on AH-B), but the model
predicts lower CO, so more dangerous spots (>= 70 ppm) get yellow instead of red: detached houses 3.3 % -> 9.9 %
yellow (development), AH-B 2.0 % (3.0) -> 6.3 % (4.0). Likely cause: NIST party walls have no air paths but the
features (like the app) count them as outside walls. Decision fixed before the held-out scoring (pre-registration
Amendment 1): **3.0 stays shipped, nothing below changes**; the 4.0 candidate (Core ML parity passed) is in
`validation/round4/candidate_4.0/`. A copy of the 3.0 files is in `validation/round3_v4/shipped_3.0/`.
Model 3.0 on the held-out AH-B family (already part of the frozen test): >= 70 ppm 98.0 % red / 2.0 % yellow / 0 green.


**Round 2 is kept.** Its tables are in `validation/round2_v3/`; its RESULTS, model and decision block are in
`validation/round2_v3/shipped_v3/`. Round 1 is in `validation/round1/`. This file replaces round 2's.

## Shipping decision rule (Dec 17 2026)

**Read this first.** Since 17 Dec 2026 the app gives a three-level answer. The model (3.0), m9 and the green
test are unchanged; only the red/yellow split and the labels changed. Everything below this section that says
**Higher / Can't tell / Lower** or uses **m70** scores the **retired** rule and is kept as the record.

* **RED "High risk"** (stored as `higher`): generator closer than **0.9144 m (3 ft)** to the house outline, **or**
  the worst room's middle estimate (model ppm x kg/h, **no** multiplier) **>= 9 ppm** (Heme's cautious warning line,
  set from EPA's 8-hour outdoor air standard). Out of range never blocks red.
* **GREEN "Lower risk"** (stored as `lower`): the validated rule: **>= 6.1 m (20 ft)** from the outline (the app is stricter: it needs 6.4 m, 20 ft + 0.3 m wall margin; the validation runs used 6.1 m),
  **worst x m9 < 9 ppm** (m9 **x67.774** at 1 kg/h, **x132.271** at 0.15 kg/h; other sizes use the largest), no
  feature outside the range policy, wind **<= 10 m/s**, an opening leads outside, every opening confirmed, and (app,
  17 Dec) a fresh live NWS forecast: never green on example or hand-set weather. The yard map is the worst over every
  forecast hour; BEST SPOT only for green.
* **YELLOW "Warning"** (stored as `cantTell`): everything else.
* Model unavailable: no verdict at all. CO rate = type x size (CPSC-based): small 1, medium 1.5, large 3 kg/h; size
  "Not sure" = 3 kg/h (**the default**); type "Not sure" counts as conventional; only UL 2201 counts as CO-reducing
  (x0.15). m9 x67.774 applies only at exactly 1 kg/h; every other rate (incl. the default) uses x132.271. m70 decides
  nothing. Held-out results per size: `validation/round3_v4/size_rates.md` (3 kg/h, >= 70 ppm: 95.8 / 4.2 / 0).
  Sibling houses held out together: `validation/round3_v4/family_out.md` (>= 70 ppm, 1 kg/h: 96.7 / 3.3 / 0).

**Held-out numbers** (`validation/round3_v4/three_level_rule.md`; nested leave-one-house-out, rooms as CONTAM has
them, 50,000 spots, **upper** truth, with range policy; red / yellow / green):

| truth (worst room) | 1 kg/h | 0.15 kg/h |
|---|---|---|
| < 9 ppm | 3.2 % / 79.5 % / 17.3 % | 2.4 % / 82.2 % / 15.4 % |
| 9-70 ppm | 52.6 % / 47.4 % / 0.01 % (1 spot) | 61.3 % / 38.7 % / 0 |
| >= 70 ppm | 97.2 % / 2.8 % / 0 | 91.7 % / 8.3 % / 0 |

* Share of all spots at 1 kg/h: red 34 %, yellow 57 %, green 10 % (old rule: Higher 67 %). Green within 20 ft: 0.
  Every merged version (190,204 spots, central truth): >= 70 ppm 98 % red, 2 % yellow, 0 green.
* These were computed with a 0.9 m red distance; at the app's 0.9144 m green is identical and red/yellow move by
  < 0.5 points (1 kg/h >= 70 ppm: 97.2 / 2.8 / 0). Script: `validation/round3_v4/scripts/three_level_eval.py`.
* Reproduced 17 Dec (`validation/round3_v4/revalidation_dec17/README.md`): existing code 97.15 / 2.85 / 0, blind
  rebuild 97.15 / 2.85 / 0, blind at < 0.9144 m 97.19 / 2.81 / 0; 0 of 9,305 dangerous spots green; no leakage.
* Against placement rules (`validation/round3_v4/baseline_compare/README.md`, 1 kg/h, upper truth): Heme green calls
  0 of 9,305 spots >= 70 ppm OK, 1 of 22,505 >= 9 ppm, 4,761 (17.3 %) of 27,495 low spots; the 20 ft rule 362 /
  2,973 / 16,183 (58.9 %); a distance cut tuned for 0 misses at 9 ppm 0 / 1 / 924 (3.4 %). Fair wording: "2-5x more
  truly low spots than a distance rule held to the same miss level" (the ~5x is fragile).
* Every merge version: 7 green spots >= 9 ppm (blind rebuild 8), 7-8 m from the house, truth 17-24 ppm, predicted
  0.08-0.15 ppm; none >= 70.
* Caveats: development score, not a frozen test (alpha, range policy and the 9 ppm red line were chosen on these
  same 6 houses; 35 and 70 ppm red lines were also checked); the range policy blocks all green on DH-B_(2) and
  DH-C_(1); about 4 independent house families; the opening, openings-confirmed and live-forecast checks are not
  modelled in the test. The frozen test on never-seen houses has since been run (next bullet).
* **Frozen test on never-seen houses (done 17 Dec 2026, pre-registered;** `validation/frozen_house/RESULTS.md`**).**
  The shipped model and rule, unchanged, on NIST's 6 attached-house designs (AH-*, townhouses, never used in any
  training, tuning, margin, range or rule decision), 60,000 simulated spots, upper truth. 1 kg/h: >= 70 ppm spots
  96.9 % red / 3.1 % yellow / **0 green** (of 8,573); 2 of 20,736 spots >= 9 ppm green (10 and 22 ppm, 8-9 m away
  downwind of the house); 18.4 % of truly low spots green; the 20 ft rule passed 268 spots >= 70 ppm. 0.15 kg/h:
  0 green >= 9 ppm. Caveats: simulations, attached houses only (no never-seen detached house exists in the release),
  AH-C_(1) (3 storeys) never gets green because of the range policy.
* **Same frozen spots at the app's real rates, with the app's extra green checks (post-hoc;**
  `validation/frozen_house/RESULTS_rates.md`**).** 3 kg/h (the default, m9 x132.271): >= 70 ppm 96.0 / 4.0 / **0**;
  **0 green >= 9 ppm**; 13.0 % of truly low spots green (rule only), 4.0 % with the wind-direction band at 30 degrees
  north error, 0.8 % with the band plus the basement / > 13 rooms gates. 1.5 kg/h: 96.5 / 3.5 / 0; 0 green >= 9 ppm;
  14.9 % -> 0.9 %. At 0.45 kg/h (UL 2201, Large) one spot of 9.97 ppm is green under the rule (the same wind-shadow
  spot as the 22 ppm one at 1 kg/h); the wind band does not remove it, the basement gate does.

## Why there is a round 3

With the round-2 model, the app could never say **Lower**. The model's training houses all had 7-15 rooms,
at least 155 m3 of volume and at least 32 m of outside wall, and wind of at least 0.1 m/s. Real scans and
the app's demo house (5 rooms, 15 x 9.8 m) fall outside those ranges. The app refused Lower whenever any
feature was out of range. We ran the demo house through the app path on 2,880 spot x weather combinations,
and every one of them was blocked. Three values did it:

* 5 rooms
* wind exactly 0
* a direction cosine of exactly 1.0, which was "above" the v3 maximum of 0.99999999995

Round 3 fixes this in two ways:

1. **New training data (`rooms_v4`, from the data agent).**
   * Every case is also given as the scan might see it: rooms merged in pairs, one room per floor, or one room
     for the whole house. That makes 1-15 rooms. The peak of a merged room is the highest of its members.
   * Houses scaled down to 0.55x.
   * Wind from exactly 0.
   * 0-6 open windows and doors.
   * Exterior walls found the way the app finds them.

   It has 50,000 cases, 1,152,807 room rows, and the same 6 NIST houses.
2. **A per-feature range policy instead of "any feature out of range blocks Lower".** For each feature and
   each side we checked in CONTAM whether CO goes up or down past the boundary. Only the side where CO can go
   up blocks Lower. Out of range never blocks Higher. See "Range policy" below and
   `validation/round3_v4/range_probes.md`.

The model settings, the app rule and the test procedure are the same as round 2. So are the margin method
and alpha (0.001, against the upper truth). That keeps the numbers comparable.

## The answer in one table (RETIRED rule: Higher = worst x m70 >= 70; see "Shipping decision rule" above)

> The tables in this section score the rule the app used until 17 Dec 2026. Their Lower (green) counts still
> apply to the shipping rule; their Higher / Can't tell split does not.

The app answers one question for a generator spot: **Lower predicted CO / Can't tell / Higher predicted
CO**. It never says "safe". Every number here comes from houses the model never saw (nested leave-one-house-
out, below), judged against NIST CONTAM. Each spot is judged by its worst room. The CPSC "20 feet" rule is
shown next to the app.

The tables use the **full round-3 app rule, including the range policy**. The ranges are those of the 5
training houses of each test, so a held-out house is often "out of range". This blocks more Lower answers
than the app will in practice, where the full v4 ranges apply.

**1 kg/h generator** (ordinary portable). Truth = CONTAM with our best-estimate plume. Rooms as CONTAM has
them, 50,000 spots:

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| below 9 ppm (28,457 spots) | 4,761 | 11,535 | 12,161 | 16,754 | 11,703 |
| 9 to 70 ppm (12,546 spots) | **1** | 400 | 12,145 | **2,048** | 10,498 |
| 70 ppm or more (8,997 spots) | **0** | 8 | 8,989 | **344** | 8,653 |
| share of all spots | 10 % | 24 % | 67 % | 38 % | 62 % |

**0.15 kg/h generator** ("low-CO"):

| CONTAM: worst room | App: Lower | App: Can't tell | App: Higher | 20 ft rule: "OK" | 20 ft rule: "too close" |
|---|---|---|---|---|---|
| below 9 ppm (39,984 spots) | 6,094 | 26,588 | 7,302 | 18,730 | 21,254 |
| 9 to 70 ppm (9,550 spots) | **0** | 343 | 9,207 | **416** | 9,134 |
| 70 ppm or more (466 spots) | **0** | 2 | 464 | 0 | 466 |
| share of all spots | 12 % | 54 % | 34 % | 38 % | 62 % |

In plain words:

* **The app never called a 70 ppm spot "Lower".** At 1 kg/h it said Higher for 8,989 of 8,997 and Can't tell
  for 8. The 20 ft rule called 344 of them "OK".
* **When the app says Lower, it is almost always right.** At 1 kg/h it said Lower 4,762 times. One of those
  spots reached 9-70 ppm; none reached 70. Without the range check it says Lower 7,002 times, and 3 of those
  reach 9-70 ppm. Of the 19,146 spots the 20 ft rule calls OK, 2,392 (12.5 %) reach 9 ppm or more.
* **Against the cautious (upper) truth**, which the margins are sized for:
  * 1 kg/h: 10 of 9,305 spots at 70 ppm or more are Can't tell, none Lower; 1 of the 4,762 Lower calls
    reaches 9-70 ppm.
  * 0.15 kg/h: 3 of 496 are Can't tell, none Lower; 0 wrong Lower calls.
* **The price is still caution.** At 1 kg/h the app says Higher for 24,306 of the 41,003 spots that stay
  below 70 ppm (59 %).
* **Merged scans.** Counting every version of the room list (190,204 spots, 1 kg/h, upper truth):
  * Spots at 70 ppm or more: 39 of 35,420 are Can't tell, none Lower. The farthest of them is 6.9 m from the
    house.
  * Lower: 19,625 calls, 7 of them 9-70 ppm. Those 7 come from 3 situations, 6.8-7.6 m away in 2-10 m/s
    wind, with true peaks of 17-24 ppm.
  * The 20 ft rule calls 1,380 of the 70 ppm spots "OK".

All tables, with and without the range policy, both truths, every version: `validation/round3_v4/round3_tables.md`.

## Split by what the scan sees, house size, and calm air

> Retired rule (before 17 Dec 2026): "Higher" / "not Higher" here means worst x m70 >= 70 or < 0.9 m. Lower counts still apply to the shipping green.

1 kg/h, upper truth, every version of the room list, full app rule with range policy. "Wrong Lower" = Lower
but CONTAM reached 9-70 ppm (no Lower ever reached 70). The 0.15 kg/h tables are in `round3_tables.md`. At
0.15 kg/h with the policy, every group below has **0 wrong Lower** and no 70 ppm spot answered Lower.

| Rooms the app sees | spots | >= 70 ppm not Higher | Lower (share) | wrong Lower | 20 ft rule: >= 70 called OK |
|---|---|---|---|---|---|
| 1 room (whole house merged) | 37,427 | 5 of 6,845 | 3,933 (11 %) | 2 | 229 |
| 2-3 rooms | 31,825 | 5 of 6,009 | 3,455 (11 %) | 2 | 239 |
| 4-6 rooms | 35,367 | 4 of 6,471 | 4,191 (12 %) | 1 | 221 |
| 7-10 rooms | 52,146 | 7 of 9,465 | 6,448 (12 %) | 2 | 357 |
| 11-15 rooms | 33,439 | 18 of 6,630 | 1,587 (5 %) | 0 | 334 |

| House volume (unmerged) | spots | >= 70 ppm not Higher | Lower (share) | wrong Lower | 20 ft rule: >= 70 called OK |
|---|---|---|---|---|---|
| < 155 m3 (smaller than any v3 house) | 7,412 | 1 of 1,458 | 646 (9 %) | 0 | 15 |
| 155-300 m3 | 40,720 | 6 of 7,721 | 5,770 (14 %) | 0 | 232 |
| 300-600 m3 | 78,856 | 20 of 15,268 | 8,557 (11 %) | 4 | 658 |
| >= 600 m3 | 63,216 | 12 of 10,973 | 4,641 (7 %) | 3 | 475 |

| Wind | spots | >= 70 ppm not Higher | Lower (share) | wrong Lower | 20 ft rule: >= 70 called OK |
|---|---|---|---|---|---|
| **calm, exactly 0 m/s** | 5,696 | **0 of 2,158** | 215 (4 %) | **0** | **169** |
| 0-0.5 m/s | 22,796 | 0 of 8,807 | 961 (4 %) | 0 | 501 |
| 0.5-2 m/s | 74,793 | 8 of 18,325 | 5,310 (7 %) | 0 | 685 |
| 2-10 m/s | 86,919 | 31 of 6,130 | 13,128 (15 %) | 7 | 25 |

* **Merged scans are handled.** One-room and few-room versions miss no more than the full room list.
  * 5 of 6,845 for whole-house merges, against 10 of 9,305 for the rooms as CONTAM has them.
  * Lower share 11 % against 10 %.

  In round 2 the model had never seen a merged room. On 3,000 spots, merging every floor into one room made
  its worst-room prediction drop x0.68 (median) while the truth did not change.
* **Calm air is where the 20 ft rule fails most.** 169 of the 2,158 spots with 70 ppm or more at 0 m/s are
  20 ft or more from the house. The app answered Higher for all 2,158, and said Lower for only 4 % of calm
  spots, none of them wrong.
* **The 11-15 room group** holds most of the "70 ppm but Can't tell" spots (18 of 39), and 16 of those 18
  are in DH-B_(2). That house has the hardest garage-side spots (below) and is the only one with 15 rooms.

## The app's demo house now gets Lower where CONTAM agrees

> Retired rule (before 17 Dec 2026): "Higher" / "not Higher" here means worst x m70 >= 70 or < 0.9 m. Lower counts still apply to the shipping green.

`HouseModel.demo` (5 rooms, one storey, 351 m3, 49 m of outside wall) was run through the exact app path.
That path is the Python twin of the Swift feature code, then the model, then the rule with the range policy.
We used 2,880 spot x weather combinations: 5 distances from 6.1 to 19.5 m, 12 directions, wind 0, 2 and 5
m/s from 4 directions, 2 temperatures, windows closed or 2 open.

| | Round 2 (v3 model, any-feature block) | Round 3 (v4 model, range policy) |
|---|---|---|
| 1 kg/h: Lower / Can't tell / Higher | 0 / 1,669 / 1,211 | **1,144 / 493 / 1,243** |
| 0.15 kg/h: Lower / Can't tell / Higher | 0 / 2,704 / 176 | **1,513 / 1,189 / 178** |
| combinations blocked by the range check | 100 % | 0 % |

There is no CONTAM model of the demo house itself. As a check, we took the leave-one-house-out spots that
look like it:

* 6.1 m or more away, 4-6 rooms visible, one storey, 250-500 m3
* 1,606 spots from DH-A_(1), DH-A_(2) and MH-A_(1), each predicted by a model that never saw that house

| 1 kg/h, by distance | 6.1-8 m | 8-10 m | 10-14 m | 14-20 m |
|---|---|---|---|---|
| Demo house: Lower | 19 % | 27 % (8 m) | 39 % (10 m) | 54-59 % (14 / 19.5 m) |
| Demo-like test spots: Lower | 21 % | 31 % | 46 % | 56 % |
| Demo-like test spots: CONTAM below 9 ppm | 63 % | 82 % | 98 % | 99 % |
| Demo-like test spots: wrong Lower | 0 | 0 | 0 | 0 |

Over all demo-like spots: Lower 40 % at 1 kg/h and 49 % at 0.15 kg/h, with 0 wrong Lower and no 70 ppm spot
missed. The demo house gets Lower 40 % and 53 % of the time. The demo house is now treated like the test
houses it resembles, and on those houses CONTAM agrees with every Lower.

Files: `validation/round3_v4/demo_house_v4.json`, `demo_house_v3_before.json`, `demo_like_loho.json`.

## Range policy (which side of each feature blocks Lower)

Rule of thumb: trees are flat outside the training range. Where CONTAM's CO goes **up** past a boundary, the
model under-predicts there, so we block Lower. Where it goes **down or stays the same**, the model
over-predicts (cautious), so we do not block. Every "yes" and "no" below is backed by a CONTAM probe: 300
situations, one input moved past the boundary. Some also rest on leave-one-house-out evidence. There are
10 below-blocks and 20 above-blocks over 30 features. Full table with reasons: `validation/round3_v4/range_policy_table.md`.

| Feature | Below min blocks Lower? | Above max blocks Lower? | Main evidence |
|---|---|---|---|
| distance to house / room | yes (< 0.9 m is Higher by rule) | no | CONTAM: 25 / 30 / 40 m vs 20 m gives x0.72 / 0.56 / 0.38 |
| crosswind distance | no (0 is the bound) | no | as distance |
| 4 direction cosines | no | no | bounded to [-1, 1]; never block (round-2 demo bug) |
| room area / volume | yes | yes (usually a merge) | v3 test: the only wrong Lower at 0.15 kg/h had a room bigger than training; merge probe x0.68 |
| room height above ground (`floor_z`) | yes (deeper basement) | yes (3rd storey) | no data |
| room outside wall | no (0 = interior) | yes | as room area |
| open window area (room / house), open windows | no | **yes** | CONTAM 8 / 10 windows vs 6: higher in 23-36 %, p90 x1.37-1.59 |
| distance to nearest open window | yes (< 0.9 m) | no (capped at 50 m) | by definition |
| wind | no (0 is in v4) | no | CONTAM 12 / 15 vs 10 m/s: x0.84 / 0.68; app's own "> 10 m/s = Can't tell" rule stays |
| indoor - outdoor temperature | **yes (indoor colder)** | no | CONTAM -3 / -6 C vs 0: higher in 50-57 %; model error tail x5.4 -> x31-37 |
| leak factor | no (tighter = less CO) | yes | CONTAM 2.5 / 3.0 vs 2.0: x1.02, higher in 52 % (never fires: app uses 0.7-1.8) |
| house volume / outside wall | **yes (smaller)** | yes (bigger: mixed) | CONTAM 0.45 / 0.40x vs 0.55x: x1.10 / 1.16; 1.5x vs 1.25x: far spots higher in 42 %, p90 x1.46 |
| room count | yes (cannot fire: v4 has 1) | yes | v3 test: all 3 wrong Lowers at 1 kg/h were in the house with more rooms than training |
| house height | no | yes (3rd storey) | ceiling probe neutral; an extra storey is not in the NIST set |
| plume features (outdoor CO) | no | yes | monotone increasing: flat trees under-predict above the max |

**Tolerance.** A value is out of range only beyond min/max by more than 1e-4 x (max - min). This stops float
noise at a design bound from blocking, such as a cosine of exactly 1.0 or a leak factor of exactly 2.0
against a training max of 1.9999956.

What the policy buys in the leave-one-house-out test (every version, 1 kg/h, upper truth):

| Rule | Lower calls | wrong (9-70 ppm) |
|---|---|---|
| no range check | 26,607 | 16 |
| this policy | 19,625 | 7 |
| round 2's any-feature block | 18,599 | 7 |

The policy is as safe as the old rule in this test. Its real gain is in the app, where the old rule blocked
every spot of the demo house and the new one blocks none. At the shipped margins, none of the 300 probe
situations past any boundary was a wrong Lower. The blocks guard against the direction of the physics and a
growing error tail, not against a wrong Lower we have already seen.

## Is `f_house_n_rooms` needed? Keep it.

The room count is the feature most likely to be wrong after a scan, so we retrained without it. We ran the
same nested test on both tables (`validation/round3_v4/ablation_n_rooms.md`):

* **v3:** median error x1.980 vs x1.964 without it. 1 kg/h misses 11 vs 11. Lower 6,252 vs 6,212. Wrong
  Lower 3 vs 4.
* **v4:** median error x1.938 vs x1.938. Spearman identical. Misses 39 vs 35, all Can't tell in both. Lower
  26,607 vs 26,064. Wrong Lower 16 vs 15.

No measurable difference either way, so we **keep** it and the Swift port does not change. The merge probe
showed the room count is not what makes merged scans fragile: merging every floor into one room made the
v3 model's worst-room prediction fall x0.68 both with and without the feature. Dropping all 4
house-geometry features (tried on v3) did not help either.

## How we tested it

* **Nested leave one house out, as in round 2.** For each of the 6 houses: hide the house, then train on the
  other 5. Hiding a house hides **all its variants and all its merged versions**. Size m70 and m9 using only
  the training houses' own held-out predictions, from 15 pair models. Then test on the hidden house. The
  hidden house is never used for training or for sizing a margin.
* **The unit is the generator spot on one version of the room list**, judged by its worst room. The
  headline uses the rooms as CONTAM has them (50,000 spots). The "every version" numbers add the three
  merged versions (190,204 spots). Merged versions of a spot are not independent of each other: they share
  the same CONTAM run.
* **Hyperparameters, checked briefly on v4.** We fitted 4 settings on half the cases, as 6 leave-one-house-out
  fits each (`hp_v4.json`):

  | Setting | mean house RMSE (log10) |
  |---|---|
  | round 1 (shipped) | 0.5812 |
  | learning rate 0.05 | 0.5807 |
  | min child weight 10, colsample 0.8, 500 trees | 0.5757 |
  | depth 6, learning rate 0.05, lambda 10, 500 trees | 0.5829 |

  The best alternative is about 1 % better on every house, which is too small to change the shipped
  settings. It is a candidate for the next round.
* The final model is trained on all 1,152,807 rows. Its margins are sized the same way over all 6 houses:

  | | 1 kg/h | 0.15 kg/h |
  |---|---|---|
  | m70 | x96.67 | x55.06 |
  | m9 | x67.77 | x132.27 |

  For other generator sizes, use the largest of each.

### Per held-out house (1 kg/h, upper truth, every version, app rule without the range check)

> Retired rule (before 17 Dec 2026): "Higher" / "not Higher" here means worst x m70 >= 70 or < 0.9 m. Lower counts still apply to the shipping green.

| Held-out house | spots | >= 70 not Higher / all | Lower | Lower but >= 9 | m70 / m9 this test got |
|---|---|---|---|---|---|
| DH-A_(1) | 30,846 | 0 / 5,708 | 4,874 | 4 | x104.4 / x56.3 |
| DH-A_(2) | 31,438 | 0 / 5,118 | 4,624 | 3 | x91.5 / x61.4 |
| DH-B_(1) | 32,323 | 7 / 5,997 | 4,527 | 0 | x96.3 / x62.3 |
| DH-B_(2) | 32,654 | 28 / 6,472 | 3,978 | 1 | x89.4 / x75.0 |
| DH-C_(1) | 32,445 | 0 / 6,647 | 4,126 | 8 | x92.9 / x58.0 |
| MH-A_(1) | 30,498 | 4 / 5,478 | 4,478 | 0 | x90.9 / x82.6 |

4 of 6 held-out houses missed no 70 ppm spot. Every miss was answered Can't tell, never Lower. DH-B_(2)
again holds most misses: its garage-side spots are predicted far too low. For zero misses on its own, that
house would need an m70 of x4,800. A 7th house, such as a family's own, can need more than any of the 6.

## What changed from round 2 (v3) to round 3 (v4)

> Retired rule (before 17 Dec 2026): "Higher" / "not Higher" here means worst x m70 >= 70 or < 0.9 m. Lower counts still apply to the shipping green.

Same rule, same nested test, same settings. The 50,000 spots are not the same: v4 samples calm air, smaller
houses and more open windows, so the columns describe different mixes of situations.

| | Round 2 (v3) | Round 3 (v4, rooms as CONTAM has them) |
|---|---|---|
| Median room error / Spearman, rooms / Spearman, spots | x1.98 / 0.855 / 0.899 | x1.95 / 0.860 / 0.901 |
| 1 kg/h: >= 70 spots not Higher / of them Lower | 7 of 8,201 / 0 | 8 of 8,997 / 0 |
| 1 kg/h: Lower calls (no range check) / of them 9-70 ppm | 6,252 / 1 | 7,002 / 3 |
| 1 kg/h: Lower with range check / of them 9-70 ppm | 1,885 (any feature) / 0 | 4,762 (policy) / 1 |
| 1 kg/h: false Higher (of spots < 70 ppm) | 25,306 of 41,799 (61 %) | 24,306 of 41,003 (59 %) |
| 0.15 kg/h: Lower (no range check) / with range check | 14,271 / 4,434 | 9,383 / 6,094 |
| Margins m70 / m9, 1 kg/h | x102.6 / x113.7 | x96.7 / x67.8 |
| Margins m70 / m9, 0.15 kg/h | x46.9 / x27.8 | x55.1 / **x132.3** |
| Demo house: Lower at 1 / 0.15 kg/h (of 2,880) | 0 / 0 | 1,144 / 1,513 |
| Merged scans | never trained; prediction fell x0.68 | trained; no extra misses |

* **Accuracy is about the same, slightly better.** That is despite harder data: calm air, tiny houses, many
  open windows.
* **The low-CO generator got more cautious.** Its Lower line (m9 at 0.15 kg/h) went from x27.8 to x132. At
  that generator size, only about 440 far-away situations reach 9 ppm (1,673 counting merged versions), so
  the 1-in-1,000 quantile is in effect the worst single case. Two cases set it:
  * DH-C_(1) at 7.9 m, true 68 ppm at 1 kg/h, predicted 0.5
  * DH-B_(1) at 6.9 m, true 83 ppm, predicted 0.6-0.9

  Both are in light wind (1.7-2.1 m/s) with almost no indoor-outdoor temperature difference and 2-3 windows
  open. Without the range check, the low-CO generator now gets Lower at 19 % of spots instead of 29 %. With it,
  the share is 12 % instead of 9 %, because the new policy blocks far less than round 2's any-feature
  block. The
  margin did its job: no wrong Lower at 0.15 kg/h.
* **The ordinary generator's Lower line relaxed** (m9 x114 -> x68). Lower calls rose, and wrong Lowers went
  from 1 to 3 without the range check, or 1 with it. All of them are below 70 ppm.
* **The "is the AI better than a plume line" comparison was not rerun on v4.** The round-2 result (the AI
  is a little better for the warning and much better for the number and the ranking) applies to v3. It is
  in `validation/round2_v3/round2_tables.md`.

## Limits: please read

1. **The truth is a simulation.** It is CONTAM plus our outdoor plume formula. The best-estimate plume was fitted
   to NIST TN 1637 (CFD0); the cautious one to TN 1666 (FDS). Margins are sized against the larger of the two.
   No CO was measured in a real house.
2. **Only 6 house layouts.** Scaled and merged copies add variety, not new floor plans. The margin a house
   needs for zero misses on its own ranges widely (DH-B_(2): x4,800 at 1 kg/h). A 7th house can need more.
   Garage-side spots near DH-B houses are the known blind spot. The fix, garage features, is still to do.
3. **Settings and thresholds were chosen while looking at these results**, so this is a development score,
   not a final exam. The frozen test on houses never used at all (NIST's attached houses, senior review M6)
   was run on 17 Dec 2026 (`validation/frozen_house/RESULTS.md`, `RESULTS_rates.md`): 0 green on >= 70 ppm at every
   rate, but those are attached townhouses only, and still simulations.
4. **Merged versions are made from the same CONTAM runs.** They test what the scan shows the model, not new
   physics. The "every version" counts are therefore not 190,204 independent situations.
5. **The demo house has no CONTAM truth.** Its check rests on the test houses that look like it.
6. **Steady weather, HVAC off, two generator sizes (1 and 0.15 kg/h).**
7. **The app must match the tested pipeline**: compass heading, garage drawn, features as in the parity
   twin, inputs rounded to Float. Otherwise the numbers above do not apply.

## Files

| File | What it is |
|---|---|
| `GenSpotCO.mlmodel` | Core ML model **3.0** (377 trees, 30 inputs), sha256 starts `cc819117d5ffcdf5`. Metadata: `feature_order`, `decision_json` (rule, m70, m9), `feature_ranges_json`, **`range_policy_json`** ({feature: [blockLowerBelow, blockLowerAbove]}), **`range_tolerance_fraction`**, `training_table_sha256`. Built with our own tree copier, not the stock converter. Parity: walked tree by tree against xgboost on 10,000 rows (half real v4 rows, half edge, threshold and NaN cases). 0 rows took a different leaf; the largest error was 5.4e-6 in log10 units. Repeat on a Mac with `coreml_parity_check.py` and `parity_rows.csv`. |
| `genspot_xgb.json`, `feature_order.json` | The trained model (sha256 starts `e52ba5b2c7b1b249`) and its facts. These include the `decision` block (with the round-3 rule text and the nested results), `feature_ranges`, the new `range_policy` block (per feature: `block_lower_below`, `block_lower_above`, the reasons, min/max; plus `tolerance_fraction_of_range` and `how_to_use`), and the table hash (`rooms_v4`, sha256 `edfe8f27…`). |
| `parity_cases.json` | The data agent's 64 app-path cases (with merged versions). `modelOutputs` holds the model's answer for each, with the full round-3 rule. New: `rangePolicyCases`, 12 one-change logic tests for the Swift range check. |
| `validation/round3_v4/` | Round-3 tables, JSON, range policy and its evidence, ablation, hyperparameter check, demo-house check, Swift rule, scripts, and the leave-one-house-out predictions. |
| `calibrate.py` | The round-3 rule as tested (`app_decision()`, Higher under 0.9 m; its m70 red part is retired, its green test still ships) and the round-2 machinery. |
| `r3_nested.py`, `r3_eval.py`, `r3_report.py`, `r3_hp.py` | Round 3: nested leave-one-house-out (all merges of a house held out together), evaluation with the range policy, tables by group, hyperparameter check. |
| `range_policy.py`, `probe_report.py` | Writes `range_policy.json`; turns the CONTAM probes into the evidence tables. |
| `ship.py`, `export_coreml.py`, `fill_parity.py`, `demo_house_check.py` | Final model + decision block; Core ML export and parity; parity-case outputs; demo house through the app path. |
| `validation/round2_v3/` | Round 2 (kept), including `shipped_v3/` (the round-2 model and its RESULTS). |

Re-run: see `RESUME.md`, section "Round 3 model (v4)". The model part takes about 30 minutes on 4 cores; the
CONTAM range probes take longer.
