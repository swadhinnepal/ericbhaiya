# GenSpot: make RED trigger sooner - tradeoff table

Source: saved spot predictions only, no training. Script: `red_sooner.py` (+`make_md.py`); all numbers in `results.json`; core options for all-merges in `tables_core.md`.
Truth classes are on the **delivered** dose: truth x q (truth is stored at 1 kg/h), so at q=0.15 the >=70 class is smaller (dev 496, townhouse 797 at merge 0). Rule re-implemented from the stored columns; reproduces the stored levels on 99.8% (dev, rounding/m9) and 100% (townhouse) of merge-0 spots. Townhouse uses `d_app` and m9 = 67.774 / 132.271. Green rule unchanged; RED overrides GREEN.

Cells: `>=70 RED% (YELLOW count / n)` | `9-70 RED%` | `<9 false-RED%` | `share RED/YELLOW/GREEN %`. k = multiplier on worst x q (b); RED if worst x q x k >= 9 (equivalent to a threshold T = 9/k ppm, family c, shown once). d = extra RED within D_red m.


## MAIN: merge_id 0

**Development (hidden-house) set, q=1.0**

| option | >=70 RED (Y/n) | 9-70 RED | <9 false-RED | R/Y/G % |
|---|---|---|---|---|
| a current | 97.2% (261/9305) | 52.9% | 3.5% | 34.0/56.6/9.5 |
| b k=1.5 (RED if worst*q>=6.00) | 98.4% (153/9305) | 64.0% | 5.5% | 38.3/52.3/9.5 |
| b k=2 (RED if worst*q>=4.50) | 98.8% (115/9305) | 71.6% | 7.8% | 41.6/48.9/9.5 |
| b k=3 (RED if worst*q>=3.00) | 99.3% (65/9305) | 80.8% | 13.4% | 47.2/43.4/9.5 |
| b k=5 (RED if worst*q>=1.80) | 99.6% (36/9305) | 89.6% | 23.2% | 54.9/35.6/9.5 |
| b k=10 (RED if worst*q>=0.90) | 99.9% (13/9305) | 95.8% | 37.5% | 64.5/26.0/9.5 |
| d D_red=1.5 m | 98.0% (182/9305) | 60.2% | 11.7% | 40.6/49.9/9.5 |
| d D_red=3 m | 99.1% (87/9305) | 71.1% | 24.4% | 50.6/39.9/9.5 |
| e close+calm: dist<6.1 & wind<=3 | 99.1% (80/9305) | 73.2% | 18.3% | 47.8/42.7/9.5 |
| e k=2 + close+calm dist<6.1 & wind<=2 | 99.4% (54/9305) | 79.4% | 16.3% | 48.4/42.1/9.5 |

**Development (hidden-house) set, q=0.15**

| option | >=70 RED (Y/n) | 9-70 RED | <9 false-RED | R/Y/G % |
|---|---|---|---|---|
| a current | 92.1% (39/496) | 61.6% | 2.8% | 15.2/71.9/12.9 |
| b k=1.5 (RED if worst*q>=6.00) | 96.0% (20/496) | 74.2% | 4.7% | 19.3/67.8/12.9 |
| b k=2 (RED if worst*q>=4.50) | 97.8% (11/496) | 81.5% | 6.5% | 22.2/64.9/12.9 |
| b k=3 (RED if worst*q>=3.00) | 99.0% (5/496) | 88.8% | 9.6% | 26.1/61.0/12.9 |
| b k=5 (RED if worst*q>=1.80) | 99.6% (2/496) | 93.9% | 14.6% | 31.0/56.1/12.9 |
| b k=10 (RED if worst*q>=0.90) | 100.0% (0/496) | 97.5% | 22.8% | 38.3/48.8/12.9 |
| d D_red=1.5 m | 97.2% (14/496) | 72.3% | 13.8% | 26.2/61.0/12.9 |
| d D_red=3 m | 100.0% (0/496) | 87.0% | 30.6% | 42.4/44.7/12.9 |
| e close+calm: dist<6.1 & wind<=3 | 99.0% (5/496) | 91.2% | 29.7% | 42.5/44.6/12.9 |
| e k=2 + close+calm dist<6.1 & wind<=2 | 99.4% (3/496) | 93.2% | 24.0% | 38.4/48.7/12.9 |

**Never-seen townhouse set, q=1.0**

| option | >=70 RED (Y/n) | 9-70 RED | <9 false-RED | R/Y/G % |
|---|---|---|---|---|
| a current | 96.9% (265/8573) | 59.7% | 18.7% | 38.2/49.8/12.0 |
| b k=1.5 (RED if worst*q>=6.00) | 98.3% (144/8573) | 69.0% | 22.0% | 42.4/45.6/12.0 |
| b k=2 (RED if worst*q>=4.50) | 99.0% (89/8573) | 75.1% | 24.9% | 45.6/42.3/12.0 |
| b k=3 (RED if worst*q>=3.00) | 99.4% (50/8573) | 83.0% | 30.0% | 50.7/37.3/12.0 |
| b k=5 (RED if worst*q>=1.80) | 99.7% (23/8573) | 90.7% | 38.4% | 57.8/30.2/12.0 |
| b k=10 (RED if worst*q>=0.90) | 99.9% (5/8573) | 96.6% | 49.8% | 66.5/21.5/12.0 |
| d D_red=1.5 m | 97.8% (187/8573) | 66.1% | 24.5% | 43.4/44.6/12.0 |
| d D_red=3 m | 98.9% (92/8573) | 75.0% | 34.2% | 51.7/36.2/12.0 |
| e close+calm: dist<6.1 & wind<=3 | 99.0% (86/8573) | 76.2% | 30.6% | 49.6/38.3/12.0 |
| e k=2 + close+calm dist<6.1 & wind<=2 | 99.3% (57/8573) | 81.2% | 31.0% | 50.9/37.0/12.0 |

**Never-seen townhouse set, q=0.15**

| option | >=70 RED (Y/n) | 9-70 RED | <9 false-RED | R/Y/G % |
|---|---|---|---|---|
| a current | 96.2% (30/797) | 67.1% | 11.2% | 20.3/63.9/15.8 |
| b k=1.5 (RED if worst*q>=6.00) | 98.4% (13/797) | 76.8% | 14.1% | 24.2/60.0/15.8 |
| b k=2 (RED if worst*q>=4.50) | 99.2% (6/797) | 82.6% | 16.2% | 26.9/57.3/15.8 |
| b k=3 (RED if worst*q>=3.00) | 99.7% (2/797) | 88.4% | 19.8% | 30.7/53.5/15.8 |
| b k=5 (RED if worst*q>=1.80) | 100.0% (0/797) | 93.4% | 24.5% | 35.4/48.8/15.8 |
| b k=10 (RED if worst*q>=0.90) | 100.0% (0/797) | 97.5% | 32.1% | 42.4/41.8/15.8 |
| d D_red=1.5 m | 98.1% (15/797) | 75.7% | 20.6% | 29.5/54.7/15.8 |
| d D_red=3 m | 99.9% (1/797) | 87.7% | 35.3% | 43.7/40.5/15.8 |
| e close+calm: dist<6.1 & wind<=3 | 99.9% (1/797) | 92.9% | 35.7% | 44.7/39.5/15.8 |
| e k=2 + close+calm dist<6.1 & wind<=2 | 99.9% (1/797) | 93.4% | 31.3% | 41.1/43.1/15.8 |

## All merges

**Development (hidden-house) set, q=1.0**

| option | >=70 RED (Y/n) | 9-70 RED | <9 false-RED | R/Y/G % |
|---|---|---|---|---|
| a current | 97.3% (974/35420) | 55.3% | 3.9% | 34.9/54.8/10.3 |
| b k=1.5 (RED if worst*q>=6.00) | 98.4% (561/35420) | 66.1% | 6.3% | 39.3/50.4/10.3 |
| b k=2 (RED if worst*q>=4.50) | 98.9% (406/35420) | 73.3% | 9.1% | 42.8/46.9/10.3 |
| b k=3 (RED if worst*q>=3.00) | 99.3% (234/35420) | 82.3% | 15.1% | 48.6/41.1/10.3 |
| b k=5 (RED if worst*q>=1.80) | 99.6% (135/35420) | 90.2% | 24.9% | 56.1/33.6/10.3 |
| b k=10 (RED if worst*q>=0.90) | 99.9% (52/35420) | 96.0% | 38.6% | 65.2/24.5/10.3 |
| d D_red=1.5 m | 98.1% (687/35420) | 62.5% | 12.1% | 41.5/48.2/10.3 |
| d D_red=3 m | 99.1% (313/35420) | 72.9% | 24.7% | 51.3/38.4/10.3 |
| e close+calm: dist<6.1 & wind<=3 | 99.1% (302/35420) | 74.2% | 18.5% | 48.3/41.4/10.3 |
| e k=2 + close+calm dist<6.1 & wind<=2 | 99.4% (197/35420) | 80.3% | 17.1% | 49.2/40.5/10.3 |

**Development (hidden-house) set, q=0.15**

| option | >=70 RED (Y/n) | 9-70 RED | <9 false-RED | R/Y/G % |
|---|---|---|---|---|
| a current | 91.3% (162/1870) | 63.6% | 3.2% | 16.0/70.0/14.0 |
| b k=1.5 (RED if worst*q>=6.00) | 95.3% (87/1870) | 75.7% | 5.4% | 20.1/65.9/14.0 |
| b k=2 (RED if worst*q>=4.50) | 97.5% (47/1870) | 82.5% | 7.3% | 23.0/63.0/14.0 |
| b k=3 (RED if worst*q>=3.00) | 98.9% (20/1870) | 89.4% | 10.6% | 27.0/59.0/14.0 |
| b k=5 (RED if worst*q>=1.80) | 99.5% (10/1870) | 94.2% | 15.6% | 32.0/54.0/14.0 |
| b k=10 (RED if worst*q>=0.90) | 100.0% (0/1870) | 97.6% | 24.0% | 39.3/46.7/14.0 |
| d D_red=1.5 m | 97.0% (57/1870) | 73.9% | 14.2% | 26.8/59.3/14.0 |
| d D_red=3 m | 100.0% (0/1870) | 87.8% | 30.8% | 42.7/43.3/14.0 |
| e close+calm: dist<6.1 & wind<=3 | 99.0% (19/1870) | 91.3% | 29.8% | 42.6/43.4/14.0 |
| e k=2 + close+calm dist<6.1 & wind<=2 | 99.5% (10/1870) | 93.3% | 24.2% | 38.6/47.5/14.0 |

**Never-seen townhouse set, q=1.0**

| option | >=70 RED (Y/n) | 9-70 RED | <9 false-RED | R/Y/G % |
|---|---|---|---|---|
| a current | 97.1% (952/32867) | 62.0% | 19.3% | 39.1/48.8/12.1 |
| b k=1.5 (RED if worst*q>=6.00) | 98.5% (497/32867) | 70.8% | 22.8% | 43.3/44.5/12.1 |
| b k=2 (RED if worst*q>=4.50) | 99.0% (320/32867) | 76.8% | 26.0% | 46.7/41.1/12.1 |
| b k=3 (RED if worst*q>=3.00) | 99.4% (184/32867) | 84.6% | 31.6% | 52.0/35.8/12.1 |
| b k=5 (RED if worst*q>=1.80) | 99.8% (76/32867) | 91.5% | 39.9% | 58.9/29.0/12.1 |
| b k=10 (RED if worst*q>=0.90) | 99.9% (20/32867) | 96.8% | 50.7% | 67.1/20.8/12.1 |
| d D_red=1.5 m | 97.9% (684/32867) | 68.1% | 25.1% | 44.2/43.6/12.1 |
| d D_red=3 m | 99.0% (339/32867) | 76.5% | 34.8% | 52.5/35.4/12.1 |
| e close+calm: dist<6.1 & wind<=3 | 99.1% (288/32867) | 77.4% | 31.2% | 50.2/37.6/12.1 |
| e k=2 + close+calm dist<6.1 & wind<=2 | 99.4% (206/32867) | 82.3% | 31.9% | 51.8/36.1/12.1 |

**Never-seen townhouse set, q=0.15**

| option | >=70 RED (Y/n) | 9-70 RED | <9 false-RED | R/Y/G % |
|---|---|---|---|---|
| a current | 95.6% (134/3043) | 69.1% | 11.8% | 21.1/63.0/15.8 |
| b k=1.5 (RED if worst*q>=6.00) | 98.2% (55/3043) | 78.0% | 14.9% | 25.0/59.2/15.8 |
| b k=2 (RED if worst*q>=4.50) | 99.2% (24/3043) | 83.5% | 17.1% | 27.7/56.4/15.8 |
| b k=3 (RED if worst*q>=3.00) | 99.8% (5/3043) | 89.3% | 20.7% | 31.6/52.6/15.8 |
| b k=5 (RED if worst*q>=1.80) | 100.0% (0/3043) | 93.9% | 25.5% | 36.3/47.9/15.8 |
| b k=10 (RED if worst*q>=0.90) | 100.0% (0/3043) | 97.8% | 33.2% | 43.3/40.8/15.8 |
| d D_red=1.5 m | 97.9% (64/3043) | 77.2% | 21.0% | 30.1/54.1/15.8 |
| d D_red=3 m | 99.8% (6/3043) | 88.7% | 35.5% | 44.0/40.2/15.8 |
| e close+calm: dist<6.1 & wind<=3 | 99.8% (5/3043) | 93.4% | 35.8% | 44.9/39.3/15.8 |
| e k=2 + close+calm dist<6.1 & wind<=2 | 99.9% (3/3043) | 93.7% | 31.6% | 41.4/42.8/15.8 |

## Extra false-RED per extra dangerous spot caught (merge 0, vs current)

| option | dev q=1 | townhouse q=1 | dev q=0.15 | townhouse q=0.15 |
|---|---|---|---|---|
| b k=1.5 (RED if worst*q>=6.00) | 5.3 (108 caught) | 10.7 (121 caught) | 41.2 (19 caught) | 86.2 (17 caught) |
| b k=2 (RED if worst*q>=4.50) | 8.2 (146 caught) | 13.9 (176 caught) | 53.5 (28 caught) | 106.2 (24 caught) |
| b k=3 (RED if worst*q>=3.00) | 13.9 (196 caught) | 20.8 (215 caught) | 80.4 (34 caught) | 154.6 (28 caught) |
| b k=5 (RED if worst*q>=1.80) | 24.1 (225 caught) | 32.1 (242 caught) | 126.5 (37 caught) | 224.1 (30 caught) |
| b k=10 (RED if worst*q>=0.90) | 37.8 (248 caught) | 47.0 (260 caught) | 203.5 (39 caught) | 352.9 (30 caught) |
| d D_red=1.5 m | 28.8 (79 caught) | 29.2 (78 caught) | 175.3 (25 caught) | 316.2 (15 caught) |
| d D_red=3 m | 33.1 (174 caught) | 35.3 (173 caught) | 283.1 (39 caught) | 420.3 (29 caught) |
| e close+calm: dist<6.1 & wind<=3 | 22.5 (181 caught) | 26.3 (179 caught) | 314.3 (34 caught) | 426.9 (29 caught) |
| e k=2 + close+calm dist<6.1 & wind<=2 | 17.0 (207 caught) | 23.3 (208 caught) | 233.8 (36 caught) | 350.1 (29 caught) |

## What the >=70 ppm spots left YELLOW look like (current rule, merge 0)

- **dev|q=1.0** (n=261): distance m {'min': 0.92, '50%': 2.12, '90%': 6.11, 'max': 8.47}; wind m/s {'min': 0.0, '50%': 1.34, '90%': 4.84, 'max': 8.82}; pred(1kg/h) {'min': 0.01, '50%': 5.23, '90%': 8.27, 'max': 8.97}; truth(1kg/h) {'min': 70.0, '50%': 90.5, '90%': 144.1, 'max': 266.6}; truth/pred {'min': 8.2, '50%': 19.6, '90%': 85.2, 'max': 7862.9}; range-blocked 48%. Distance bins {'(0.0, 0.914]': 0, '(0.914, 1.5]': 79, '(1.5, 3.0]': 95, '(3.0, 6.1]': 60, '(6.1, 10.0]': 27, '(10.0, 100.0]': 0}; wind bins {'(-1, 1]': 98, '(1, 2]': 77, '(2, 3]': 29, '(3, 5]': 33, '(5, 10]': 24, '(10, 100]': 0}; worst x q bins {'(0.0, 0.5]': 4, '(0.5, 1.0]': 12, '(1.0, 2.0]': 25, '(2.0, 3.0]': 24, '(3.0, 5.0]': 60, '(5.0, 9.0]': 136}.
- **dev|q=0.15** (n=39): distance m {'min': 0.92, '50%': 1.35, '90%': 2.17, 'max': 2.61}; wind m/s {'min': 0.0, '50%': 1.14, '90%': 3.07, 'max': 4.35}; pred(1kg/h) {'min': 11.11, '50%': 38.35, '90%': 54.67, 'max': 59.19}; truth(1kg/h) {'min': 472.2, '50%': 632.2, '90%': 871.2, 'max': 1012.0}; truth/pred {'min': 8.9, '50%': 16.4, '90%': 45.9, 'max': 80.9}; range-blocked 51%. Distance bins {'(0.0, 0.914]': 0, '(0.914, 1.5]': 25, '(1.5, 3.0]': 14, '(3.0, 6.1]': 0, '(6.1, 10.0]': 0, '(10.0, 100.0]': 0}; wind bins {'(-1, 1]': 18, '(1, 2]': 15, '(2, 3]': 1, '(3, 5]': 5, '(5, 10]': 0, '(10, 100]': 0}; worst x q bins {'(0.0, 0.5]': 0, '(0.5, 1.0]': 0, '(1.0, 2.0]': 3, '(2.0, 3.0]': 2, '(3.0, 5.0]': 7, '(5.0, 9.0]': 27}.
- **frozen|q=1.0** (n=265): distance m {'min': 0.93, '50%': 2.37, '90%': 5.62, 'max': 9.88}; wind m/s {'min': 0.0, '50%': 1.8, '90%': 5.56, 'max': 9.96}; pred(1kg/h) {'min': 0.33, '50%': 5.78, '90%': 8.27, 'max': 8.97}; truth(1kg/h) {'min': 70.2, '50%': 92.0, '90%': 181.3, 'max': 430.3}; truth/pred {'min': 8.2, '50%': 19.2, '90%': 57.0, 'max': 286.9}; range-blocked 37%. Distance bins {'(0.0, 0.914]': 0, '(0.914, 1.5]': 78, '(1.5, 3.0]': 95, '(3.0, 6.1]': 69, '(6.1, 10.0]': 23, '(10.0, 100.0]': 0}; wind bins {'(-1, 1]': 69, '(1, 2]': 79, '(2, 3]': 52, '(3, 5]': 34, '(5, 10]': 31, '(10, 100]': 0}; worst x q bins {'(0.0, 0.5]': 2, '(0.5, 1.0]': 6, '(1.0, 2.0]': 18, '(2.0, 3.0]': 24, '(3.0, 5.0]': 53, '(5.0, 9.0]': 162}.
- **frozen|q=0.15** (n=30): distance m {'min': 0.93, '50%': 1.55, '90%': 2.4, 'max': 4.31}; wind m/s {'min': 0.03, '50%': 0.5, '90%': 1.67, 'max': 3.49}; pred(1kg/h) {'min': 12.37, '50%': 42.3, '90%': 55.6, 'max': 58.63}; truth(1kg/h) {'min': 466.7, '50%': 575.6, '90%': 938.7, 'max': 1148.0}; truth/pred {'min': 8.4, '50%': 14.0, '90%': 24.8, 'max': 47.3}; range-blocked 17%. Distance bins {'(0.0, 0.914]': 0, '(0.914, 1.5]': 15, '(1.5, 3.0]': 14, '(3.0, 6.1]': 1, '(6.1, 10.0]': 0, '(10.0, 100.0]': 0}; wind bins {'(-1, 1]': 23, '(1, 2]': 6, '(2, 3]': 0, '(3, 5]': 1, '(5, 10]': 0, '(10, 100]': 0}; worst x q bins {'(0.0, 0.5]': 0, '(0.5, 1.0]': 0, '(1.0, 2.0]': 1, '(2.0, 3.0]': 1, '(3.0, 5.0]': 5, '(5.0, 9.0]': 23}.

Reading: they are close (median ~2 m, none beyond 10 m; 0.9-1.5 m is the biggest single bin), mostly calm-ish (median wind 1.3-1.8 m/s, ~75% <= 3 m/s at q=1), and the model under-predicts them 8x to 100x+ (median ~19x; worst x q is below 9 by construction, mostly 3-9). About 37-48% of them (q=1) are range-blocked, so GREEN was never possible; the fix only changes YELLOW to RED. At q=0.15 they are all within 4.3 m and nearly all <= 3 m/s wind.
A simple "close + calm" extra (dist < 6.1 m and wind <= 3) catches 181 of 261 (dev) / 179 of 265 (townhouse) at q=1 but costs ~22-26 false REDs per catch, 2-3x more than k=2, so it is not a cheap rule. Combos with distance (k + D_red) are on or below the frontier of k alone (e.g. townhouse k=2 + D_red 1.5: 201 caught / 4431 extra false RED vs k=3: 215 / 4468). No combination was clearly better, so nothing here is tuned on dev.

## Recommendation
Raising the multiplier on worst x q (family b/c) catches the most yellow-dangerous spots per false RED: at q=1, k=1.5 costs about 5 (dev) to 11 (townhouse) extra false REDs per dangerous spot caught, k=2 about 8 to 14, k=3 about 14 to 21, whereas distance and close+calm rules cost 17 to 35. The suggested app formula is: RED if distance < 0.9144 m or worst x q x 2 >= 9 (i.e. worst x q >= 4.5 ppm); this cuts YELLOW-dangerous from 261 to 115 (dev) and 265 to 89 (townhouse) at q=1 and lifts 9-70 ppm RED from 53-60% to 72-75% for false RED of 7.8% (dev) / 24.9% (townhouse, 18.7% today), and k=3 (>= 3 ppm) is the next step if more catches are worth ~2x the false reds (dev 65, townhouse 50 left YELLOW). No rule gets the 0.15 kg/h case close to 99% without a large false-RED cost (k=3: 91-92% RED, still 5 / 2 spots missed vs 30-39 currently), and the 9-70 and 'false-RED' costs at q=0.15 are the main reason to keep q in the formula; k is chosen from the table rather than fit, with the townhouse set (never used for tuning) showing the same ordering as dev.
