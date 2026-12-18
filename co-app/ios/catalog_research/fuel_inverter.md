# Fuel type and inverter vs regular: do they change a portable generator's CO rate?

Checked 2026-12-17 (worker "fuel-inverter"). Primary sources only for decisions; quotes are short
and exact as read on the page. "NOT FOUND" means I looked and the source does not say it.

## Questions
1. Does a portable generator running on propane (LPG) or natural gas emit reliably less CO per hour
   than the same (or a similar) generator on gasoline?
2. Does an inverter generator emit reliably less CO per hour than a conventional ("regular") one of
   similar output, and under what load?

## Answer in one line each
1. **No primary source shows it.** CPSC treats propane units as the same CO hazard, sets one CO limit
   for every fuel, and estimates gaseous-fuelled (NG/LP) home standby generators at a CO rate as high
   as mid-size gasoline portables. The only measured comparison found is one modified 2 kW unit on
   natural gas (not LPG, % by volume, not g/h).
2. **No primary source shows it.** No CPSC, NIST or EPA document found measures inverter vs
   conventional CO. CPSC and NIST group CO rates by engine size class only. NIST's carbureted tests
   found CO rate only clearly load-dependent at low oxygen, so an inverter's lower engine speed at
   light load is not shown to give a reliably lower rate.

## Sources

### CPSC 2016 proposed rule (NPR), 81 FR 83556, Nov 21 2016
https://www.govinfo.gov/content/pkg/FR-2016-11-21/html/2016-26962.htm
- Propane: "portable generators powered by engines fueled by liquid propane (LP) present similar risks of CO poisoning."
- Covers units that run on "gasoline, LP and natural gas".
- Incidents (footnote 18): of 510 incidents with a known fuel, 99 % were gasoline; "three involved propane-fueled generators".
  (Few propane deaths reflects how few propane units are in use; CPSC draws no lower-CO conclusion from it.)
- Load: the weighted CO rate is measured over six modes from full load (mode 1) to no load (mode 6);
  "46.7 percent of the engine's maximum power represents the weighted load profile". Proposed limits
  and baseline rates are by engine class (handheld, Class 1, Class 2 single/twin), not by fuel or inverter.
- Inverter: NOT FOUND in the parts read (first 100,000 + remaining characters checked).

### CPSC 2023 supplemental proposed rule (SNPR), 88 FR 24346, Apr 20 2023
https://www.federalregister.gov/documents/2023/04/20/2023-07870/safety-standard-for-portable-generators
- One weighted CO limit, 150 g/h, for all in-scope generators "fueled by gasoline, LPG, or natural gas".
- UL 2201 applies to spark-ignited engines "for each fuel type recommended by the manufacturer"
  (so a UL 2201 dual-fuel unit is tested on each fuel).
- Its contents list a section "Elimination of LPG and Dual Fuel Generators From the Market"; its body
  could not be retrieved (page truncated, host blocked for direct download). UNCONFIRMED what it says.
- Inverter: NOT FOUND in the parts read.

### CPSC staff, "Stationary Generators: The Carbon Monoxide Poisoning Hazard and Recommendations for Mitigation", June 2025
https://www.cpsc.gov/s3fs-public/Report-on-stationary-gen-CO-hazard-FINAL.pdf
- Home standby generators run on "either natural gas (NG) or liquid propane (LP)"; incidents involve
  mostly 22 kW natural-gas units, with indoor CO "as high as 170 ppmv".
- Staff estimate for a stationary (NG/LP) generator: 1678 g/h, which "exceeds the CO emission rate of
  all but the highest ratedpower gasoline-fueled portable generators" (mid-size portables: about 1550 g/h).
- Footnote: some EPA-certified air-cooled NG/LP engines of 10-25 kW are "below 20 g/kW-h": gaseous
  engines CAN be low, but it is engine-specific, not a property of the fuel.

### CPSC staff briefing package on voluntary standards, Feb 16 2022
https://www.cpsc.gov/s3fs-public/Briefing-Package-on-Portable-Generator-Voluntary-Standards.pdf
- "Most of the generators involved in fatal CO poisonings in CPSC's databases were gasoline-fueled."
- Table 4 weighted CO rates are by size class only (baseline 300 / 600 / 1,570 / 3,030 g/h; UL 2201 150 g/h).
- "For dual-fuel generators, running wattage based on gasoline is what is noted in the table."
- No CO data by fuel or for inverters.

### EPA small spark-ignition engine standards, 40 CFR 1054.105
https://www.law.cornell.edu/cfr/text/40/1054.105
- CO standard 610 g/kW-hr for Class I and Class II nonhandheld engines, whatever the fuel; fuel only
  changes how hydrocarbons are counted. Certification does not make LPG engines lower in CO.

### NIST TN 1781 (Emmerich, Persily, Wang, 2013), garage/shed tests of portable generators
https://nvlpubs.nist.gov/nistpubs/TechnicalNotes/NIST.TN.1781.pdf
- Carbureted 5-5.5 kW units: about 500 g/h near normal oxygen, up to nearly 4,000 g/h near 17 % O2.
- "the emission rate is only clearly load-dependent when the O2 drops below about 19 %".
- No inverter generator described; no propane runs.
- NIST news on it (500-4,000 g/h): https://www.nist.gov/news-events/news/2013/07/study-provides-details-portable-generator-emissions-and-carbon-monoxide

### NIST TN 2202, Simulation of Residential CO Exposures
https://tsapps.nist.gov/publication/get_pdf.cfm?pub_id=934158
- Uses CPSC's CO rates by size class (300 / 600 / 1570 / 3030 g/h; UL 2201 150 g/h). No fuel or inverter split.

### NIST TN 1834 (draft CO emission-rate test method)
https://tsapps.nist.gov/publication/get_pdf.cfm?pub_id=916137
- Tests at 100 % and 50 % of rated output; CO "can increase dramatically" as oxygen falls. No inverter or LPG data.

### CPSC answers to questions for the record on the 2016 NPR
https://www.cpsc.gov/s3fs-public/Safety%20Standard%20for%20Portable%20Generators%20NPR%20Questions%20for%20the%20Record%20110116.pdf
- Inverter mentioned only for sales ("more expensive handheld units with inverter technology"), not CO.

### Peer-reviewed (not CPSC/NIST/EPA)
- Herkowiak et al. 2023, Energies 16(22):7580, https://www.mdpi.com/1996-1073/16/22/7580
  One 2 kW generator with a MODIFIED fuel system: natural gas gave lower CO (% by volume) than
  gasoline at the loads reported. Not LPG, not g/h, one unit, gasoline value at 50 % load flagged as
  anomalous by the authors. Not enough to say a factory dual-fuel unit makes reliably less CO.

## Decision for Heme
- **The CO rate does not change** for fuel or inverter. No primary measurement shows a reliable
  reduction for either, so the hard rule (never lower without one) applies. No source shows a reliable
  increase either, so no extra caution is added to the rate. Size and UL 2201 still decide the rate.
- **Size of a dual/tri-fuel unit comes from its highest running watts** (the gasoline rating, which
  is what `runningWatts` holds; propane/NG figures in `notes` are lower). Same engine on every fuel.
- **No "Which fuel will you run?" question**: the answer would change nothing.
- **No manual fuel or inverter picker** for hand-set generators: it would change nothing.
- The sheet shows the fuel and "Inverter" / "Regular" for a picked model, with one plain line on what
  it means for the CO estimate (e.g. "Propane still makes CO; no test shows reliably less. Heme uses
  the same rate."). Search matches fuel and inverter words.
