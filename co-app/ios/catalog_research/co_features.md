# Portable generator CO: standards, rule status, feature names, emission data

Checked 2026-12-17. "UNCONFIRMED" marks anything not verified from a primary page this session.

## 1. UL 2201 (Standard for Carbon Monoxide (CO) Emission Rate of Portable Generators)

- Requires BOTH a low CO emission rate AND a CO shutoff. A UL 2201 generator therefore also has a shutoff; a shutoff alone is not UL 2201.
- Emission limit: maximum **weighted CO emission rate of 150 g/h**, one limit for all sizes (CPSC lists 150 g/h for all four size classes: handheld, Class 1, Class 2 single, Class 2 twin).
- Shutoff: the unit must shut off when CO measured 1 ft above the generator's top centre reaches **150 ppm averaged over 10 minutes, or 400 ppm instantaneous**.
- Edition: Second Edition, published January 9, 2018 (the shutoff requirement was added in this revision). CPSC: "UL 2201 has no effective date" (it is voluntary). A 2020-03-06 revision appears in the UL standards shop listing (UNCONFIRMED what it changed).
- UL says how makers hit the emission limit is not prescribed; electronic fuel injection is its example.
- Sources:
  - CPSC staff, *Briefing Package on Assessment of Portable Generator Voluntary Standards*, Feb 16 2022, sec. 2.4 and Table 4: https://www.cpsc.gov/s3fs-public/Briefing-Package-on-Portable-Generator-Voluntary-Standards.pdf
  - CPSC SNPR, 88 FR 24346 (Apr 20 2023), which cites UL 2201 sec. 5.2.8 and 5.3.3: https://www.federalregister.gov/documents/2023/04/20/2023-07870/safety-standard-for-portable-generators
  - UL, "Low Carbon Monoxide ANSI/UL 2201 Portable Generators": https://www.ul.com/news/low-carbon-monoxide-ansiul-2201-portable-generators

### How many models meet it
- CPSC 2022: "compliance with UL 2201 appears to be minimal". Only four brands it reviewed cited G300 or UL 2201. Three brands had a reduced-CO model that staff expected to meet 150 g/h but that was **not advertised** as meeting UL 2201.
- CPSC 2023 SNPR: one surveyed (unnamed) manufacturer said its models comply with UL 2201. Staff estimated about 5% of all units also meet UL 2201's emission limit.
- Neither CPSC document names a UL 2201 model. The only model named by the certifier is the Ryobi RY907022FI (UL release, March 2018). Ryobi's own page also claims UL 2201 for the RYi4022X inverter. See `ul2201.json`.
- Consumer Reports wrote that UL 2201 had been adopted by Techtronic Industries (TTI, the maker of Ryobi) and by Echo. CR named no Echo model, and no Echo page stating UL 2201 could be fetched, so no Echo model is in `ul2201.json`. A dealer page for the Echo EGi-4000 lists "UL Listed: Yes" and "ECHO COntrol" but gives no standard number.
  https://www.consumerreports.org/portable-generators/new-safety-feature-on-portable-generators-could-save-lives-consumer-reports-tests-show
- UL's brochure says "multiple portable generators" have been certified but names none. UL says certified models are in UL Product iQ (login required; not checked).

## 2. ANSI/PGMA G300 (PGMA's safety and performance standard)

- **No CO emission-rate limit.** It only requires an on-board CO sensor and automatic shutoff, plus labels and indicators.
- G300-2023 (ANSI-approved Dec 19 2023, **effective Jan 1 2025**): the engine must shut off before CO, measured 1–2 in above the top centre of the generator, exceeds **600 ppm, or a 10-minute rolling average of 400 ppm**. The sensing element must meet selected UL 2034 (CO alarm) tests. After a shutoff it must show a red indicator for at least 5 minutes. Remote start is disabled after a CO shutoff. Scope: portable generators of 15 kW or less.
  Source: https://www.pgmaonline.com/pdfs/ANSI_PGMA_G300-2023.pdf
- G300-2018 (per CPSC 2022): shutoff before a 10-minute rolling average of 400 ppm or 800 ppm instantaneous. It also required a red shutoff indicator for at least 5 minutes, a warning label, an exhaust-direction arrow, self-monitoring and tamper resistance.
- In CPSC's 2022 simulation of 511 baseline deaths, G300 units averted about 86.6% of deaths and UL 2201 units nearly 100%. Staff concluded UL 2201's CO requirements are more effective.
- In a Dec 1 2025 letter to PGMA, CPSC staff said social-media videos show how to bypass G300 CO shutoffs on many brands. Staff asked PGMA to require that a generator cannot run when its sensor is bypassed.
  https://www.cpsc.gov/s3fs-public/PGMA-Letter-Tamper-Resistance-CLEARED.pdf
- Consumer Reports found that every CO-shutoff model shut off in a closed chamber, but none shut off when the door was open and exhaust blew inside. Its top CO-safety score needs a shutoff AND low CO output. https://www.consumerreports.org/portable-generators/how-consumer-reports-tests-generators-for-safety/

## 3. CPSC rulemaking (RIN 3041-AC36, proposed 16 CFR Part 1281)

- 2006 ANPRM (71 FR 74472).
- **Nov 21 2016 NPRM** (81 FR 83556): proposed weighted CO limits by engine class:
  - Handheld (≤80 cc): 75 g/h
  - Class 1 (>80 to <225 cc): 75 g/h
  - Class 2 single-cylinder (≥225 cc): 150 g/h
  - Class 2 twin-cylinder: 300 g/h

  There was no shutoff requirement. https://www.govinfo.gov/content/pkg/FR-2016-11-21/html/2016-26962.htm
- Notices of availability followed in 2019 and 2020, and the staff voluntary-standards assessment in Feb 2022.
- **Apr 20 2023 SNPR** (88 FR 24346; comments closed Jun 20 2023): it proposes UL 2201-style requirements, a **single 150 g/h weighted limit plus shutoff at 400 ppm instantaneous or 150 ppm 10-minute average**.
- **2024–2026:** no final rule. The Fall 2024 agenda lists it at "Final Rule Stage", with staff redacting data for a notice of availability and assessing the revised PGMA standard. The 2026 Unified Agenda (91 FR 53086, Aug 14 2026, information as of Nov 2025) still lists it at Final Rule Stage. Its next step is "Staff Sends NOA for Data to Commission 07/2026", and no Federal Register notice of that was found by Dec 17 2026.
  - https://www.reginfo.gov/public/do/eAgendaViewRule?pubId=202410&RIN=3041-AC36
  - https://www.reginfo.gov/public/do/eAgendaViewRule?pubId=202510&RIN=3041-AC36
  - https://www.govinfo.gov/content/pkg/FR-2026-08-14/pdf/2026-16614.pdf
- So there is **no mandatory US CO emission standard** for portable generators. UL 2201 and G300 are voluntary.

## 4. Maker names for CO shutoff features (these are shutoffs, NOT UL 2201)

The app can say: "A CO shutoff only turns the engine off; it does not lower the CO the engine makes. That is not UL 2201."

| Brand | Feature name | Evidence |
|---|---|---|
| Briggs & Stratton | CO Guard | Maker page title "CO Guard® Carbon Monoxide Shutdown": https://www.briggsandstratton.com/en-us/innovations/portable-generators/co-guard |
| Champion | CO Shield | Maker page title "CO Shield™ – Carbon Monoxide Auto-Shutoff": https://www.championpowerequipment.com/coshield/ |
| Honda | CO-MINDER | Maker page title "CO-MINDER™ : Advanced Carbon Monoxide Detection System": https://powerequipment.honda.com/generators/co-minder |
| Predator (Harbor Freight) | CO SECURE | Page "CO Secure Generator Safety": https://www.harborfreight.com/co-secure-generator-safety |
| Ryobi | CO DETECT | https://www.ryobitools.com/products/46396024183. The RYi4022X pairs it with a UL 2201 claim, so CO DETECT by itself is still just the shutoff. |
| Echo | ECHO COntrol | Dealer listing: "Senses and manages carbon monoxide output". https://www.powerequipmentdirect.com/ECHO-EGI-4000/p109262.html |
| Westinghouse | CO Sensor | From a search result only: a westinghouse.com "co-sensor" product collection exists. |
| DuroMax | CO Alert | UNCONFIRMED: duromaxpower.com has a "co-safety" page that could not be read. |
| Generac | COsense | UNCONFIRMED this session (page fetch budget ran out). |
| Firman | CO Guard / CO shutdown | UNCONFIRMED. |
| WEN | CO Watchdog | UNCONFIRMED. |

Consumer Reports lists the marketing names "CO Guard", "CO Protect", "CO Detect", "CO Shield" and "CO Sense" as signs of a CO safety feature, without tying them to a standard.

## 5. Official CO emission data by generator size

- **CPSC 2016 NPRM, Table 4: "Modeled CO Emission Rates … for Baseline Carbureted Generators."** These are average weighted CO rates **at 17% O2** (inside a garage, where oxygen is depleted):

  | Category (engine) | CO at 17% O2 | Run time | Heat release |
  |---|---|---|---|
  | Handheld (≤80 cc) | 900 g/h | 8 h | 2 kW |
  | Class 1 (>80 to <225 cc) | 1,800 g/h | 9 h | 6 kW |
  | Class 2 single-cylinder (≥225 cc) | 4,700 g/h | 10 h | 13 kW |
  | Class 2 twin-cylinder | 9,100 g/h | 9 h | 25 kW |

  CPSC built these by multiplying the normal-oxygen rate by 3. The normal-air rates are therefore about **300 / 600 / 1,570 / 3,030 g/h**. These are DERIVED by dividing by 3, not printed in the NPRM.
  https://www.govinfo.gov/content/pkg/FR-2016-11-21/html/2016-26962.htm
- **CPSC staff (PGMA summit, Mar 17 2016; SAE SETC presentation):** a typical carbureted **5 kW** generator emits "nominally 1500 g/hr" weighted CO in normal air. For comparison, an idling late-1990s mid-size car emits about 2.4–5.4 g/h. The carbureted unit's CO rate rose about 3-fold at 17% O2. CPSC's EFI, closed-loop, catalyst prototype (8.2 kW Class 2 engine) cut CO by 93–97%, and its CO did not rise at 17% O2.
  - https://www.cpsc.gov/s3fs-public/PGMAsummitCPSCstaffpresentation_2.pdf
  - https://www.cpsc.gov/s3fs-public/PresentationSAE_SETC.pdf
- **Other measured values cited in the 2016 NPRM:**
  - University of Alabama low-CO prototype (built from a 5.0 kW carbureted unit, tested at end of life): 26.10 g/h weighted. Other tests gave 23.47 and 19.38 g/h.
  - EPA: two carbureted OEM engines averaged 1,760 g/h. The best EFI/catalyst versions averaged 565 g/h.
  - CPSC fuel-injected tests in normal air:
    - 670 g/h: 10.5 kW twin-cylinder, no catalyst
    - 560 g/h: 5.5 kW single-cylinder
    - 81 g/h: 5.5 kW with closed-loop control and catalyst
- **Implied ratio for the app's 0.15x factor:** UL 2201 caps emissions at 150 g/h. A typical 5 kW carbureted unit emits about 1,500 g/h, so UL 2201 is roughly 0.1x for a mid-size unit. A small Class 1 unit (about 600 g/h, derived) would be about 0.25x. This is my arithmetic, not a CPSC figure. CPSC's 2016 NPRM expected reductions of about 75% for the smallest class up to about 90% for the largest.
- NIST: the NPRM reports NIST garage tests showing the prototype gave about 97% less garage CO, with no absolute g/h figures. UNCONFIRMED: NIST g/h values by size.
