### AH-B, merge 0

**1 kg/h, model 4.0 candidate + current rule (final)**

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 ppm | 13142 | 1915 (14.6 %) | 8228 (62.6 %) | 2999 (22.8 %) |
| 9-70 ppm | 3966 | 2012 (50.7 %) | 1954 (49.3 %) | 0 (0.0 %) |
| >=70 ppm | 2892 | 2709 (93.7 %) | 183 (6.3 %) | 0 (0.0 %) |

**1 kg/h, model 3.0 (shipped) + current rule, same spots**

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 ppm | 13142 | 2580 (19.6 %) | 7769 (59.1 %) | 2793 (21.3 %) |
| 9-70 ppm | 3966 | 2402 (60.6 %) | 1564 (39.4 %) | 0 (0.0 %) |
| >=70 ppm | 2892 | 2833 (98.0 %) | 59 (2.0 %) | 0 (0.0 %) |

| rule | >= 70 called OK/GREEN | >= 9 called OK/GREEN | < 9 called OK/GREEN |
|---|---|---|---|
| 20 ft rule (d_app >= 6.1) | 82 of 2892 | 755 of 6858 | 6752 of 13142 (51.4 %) |
| 4.0 GREEN | **0** | **0** | 2999 (22.8 %) |
| 3.0 GREEN | 0 | 0 | 2793 (21.3 %) |

4.0 GREEN without range policy: <9 2999, 9-70 0, >=70 0; with the sweep distance: <9 3026, 9-70 0, >=70 0.

Red-rule options (descriptive; GREEN can only shrink): >= 70 ppm RED / YELLOW, 9-70 RED %, < 9 false RED %:

| red rule | >= 70 RED (YELLOW) | 9-70 RED | < 9 RED |
|---|---|---|---|
| current | 93.7 % (183) | 50.7 % | 14.6 % |
| final | 93.7 % (183) | 50.7 % | 14.6 % |
| secondary:b_k1.5 | 96.6 % (98) | 61.5 % | 18.3 % |
| secondary:b_k2_suggested | 98.1 % (55) | 69.0 % | 21.6 % |
| secondary:b_k3 | 99.2 % (24) | 78.2 % | 27.0 % |
| secondary:d_Dred1.5 | 95.9 % (118) | 58.7 % | 21.5 % |
| secondary:d_Dred3 | 98.0 % (58) | 69.8 % | 32.2 % |
| secondary:e_close_calm | 97.7 % (66) | 72.6 % | 28.7 % |

**0.15 kg/h, model 4.0 candidate + current rule (final)**

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 ppm | 16843 | 1234 (7.3 %) | 11921 (70.8 %) | 3688 (21.9 %) |
| 9-70 ppm | 2872 | 1539 (53.6 %) | 1333 (46.4 %) | 0 (0.0 %) |
| >=70 ppm | 285 | 238 (83.5 %) | 47 (16.5 %) | 0 (0.0 %) |

**0.15 kg/h, model 3.0 (shipped) + current rule, same spots**

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 ppm | 16843 | 2001 (11.9 %) | 11150 (66.2 %) | 3692 (21.9 %) |
| 9-70 ppm | 2872 | 1985 (69.1 %) | 887 (30.9 %) | 0 (0.0 %) |
| >=70 ppm | 285 | 279 (97.9 %) | 6 (2.1 %) | 0 (0.0 %) |

| rule | >= 70 called OK/GREEN | >= 9 called OK/GREEN | < 9 called OK/GREEN |
|---|---|---|---|
| 20 ft rule (d_app >= 6.1) | 0 of 285 | 101 of 3157 | 7406 of 16843 (44.0 %) |
| 4.0 GREEN | **0** | **0** | 3688 (21.9 %) |
| 3.0 GREEN | 0 | 0 | 3692 (21.9 %) |

4.0 GREEN without range policy: <9 3688, 9-70 0, >=70 0; with the sweep distance: <9 3736, 9-70 0, >=70 0.

Red-rule options (descriptive; GREEN can only shrink): >= 70 ppm RED / YELLOW, 9-70 RED %, < 9 false RED %:

| red rule | >= 70 RED (YELLOW) | 9-70 RED | < 9 RED |
|---|---|---|---|
| current | 83.5 % (47) | 53.6 % | 7.3 % |
| final | 83.5 % (47) | 53.6 % | 7.3 % |
| secondary:b_k1.5 | 88.8 % (32) | 64.1 % | 9.1 % |
| secondary:b_k2_suggested | 92.3 % (22) | 70.8 % | 10.7 % |
| secondary:b_k3 | 95.8 % (12) | 80.2 % | 13.6 % |
| secondary:d_Dred1.5 | 93.0 % (20) | 66.4 % | 18.1 % |
| secondary:d_Dred3 | 99.6 % (1) | 85.1 % | 34.2 % |
| secondary:e_close_calm | 98.6 % (4) | 90.0 % | 34.8 % |

### AH-B, all merges

**1 kg/h, model 4.0 candidate + current rule (final)**

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 ppm | 50289 | 7359 (14.6 %) | 31434 (62.5 %) | 11496 (22.9 %) |
| 9-70 ppm | 15147 | 8101 (53.5 %) | 7046 (46.5 %) | 0 (0.0 %) |
| >=70 ppm | 11076 | 10451 (94.4 %) | 625 (5.6 %) | 0 (0.0 %) |

**1 kg/h, model 3.0 (shipped) + current rule, same spots**

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 ppm | 50289 | 10062 (20.0 %) | 29560 (58.8 %) | 10667 (21.2 %) |
| 9-70 ppm | 15147 | 9583 (63.3 %) | 5564 (36.7 %) | 0 (0.0 %) |
| >=70 ppm | 11076 | 10862 (98.1 %) | 214 (1.9 %) | 0 (0.0 %) |

| rule | >= 70 called OK/GREEN | >= 9 called OK/GREEN | < 9 called OK/GREEN |
|---|---|---|---|
| 20 ft rule (d_app >= 6.1) | 314 of 11076 | 2884 of 26223 | 25865 of 50289 (51.4 %) |
| 4.0 GREEN | **0** | **0** | 11496 (22.9 %) |
| 3.0 GREEN | 0 | 0 | 10667 (21.2 %) |

4.0 GREEN without range policy: <9 11496, 9-70 0, >=70 0; with the sweep distance: <9 11599, 9-70 0, >=70 0.

**0.15 kg/h, model 4.0 candidate + current rule (final)**

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 ppm | 64431 | 4935 (7.7 %) | 45479 (70.6 %) | 14017 (21.8 %) |
| 9-70 ppm | 10990 | 6228 (56.7 %) | 4762 (43.3 %) | 0 (0.0 %) |
| >=70 ppm | 1091 | 916 (84.0 %) | 175 (16.0 %) | 0 (0.0 %) |

**0.15 kg/h, model 3.0 (shipped) + current rule, same spots**

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 ppm | 64431 | 7810 (12.1 %) | 42539 (66.0 %) | 14082 (21.9 %) |
| 9-70 ppm | 10990 | 7805 (71.0 %) | 3185 (29.0 %) | 0 (0.0 %) |
| >=70 ppm | 1091 | 1058 (97.0 %) | 33 (3.0 %) | 0 (0.0 %) |

| rule | >= 70 called OK/GREEN | >= 9 called OK/GREEN | < 9 called OK/GREEN |
|---|---|---|---|
| 20 ft rule (d_app >= 6.1) | 0 of 1091 | 388 of 12081 | 28361 of 64431 (44.0 %) |
| 4.0 GREEN | **0** | **0** | 14017 (21.8 %) |
| 3.0 GREEN | 0 | 0 | 14082 (21.9 %) |

4.0 GREEN without range policy: <9 14017, 9-70 0, >=70 0; with the sweep distance: <9 14197, 9-70 0, >=70 0.

### Per house (merge 0, 1 kg/h): >= 70 ppm RED / YELLOW / GREEN; GREEN >= 9; GREEN share of < 9

| house | model | >= 70 | >= 9 GREEN | < 9 GREEN | 20 ft rule >= 70 OK |
|---|---|---|---|---|---|
| AH-B_(1) | 4.0 | 1317 / 62 / **0** of 1379 | 0 | 22.0 % | 30 |
| AH-B_(1) | 3.0 | 1351 / 28 / **0** of 1379 | 0 | 20.9 % | 30 |
| AH-B_(2) | 4.0 | 1392 / 121 / **0** of 1513 | 0 | 23.7 % | 52 |
| AH-B_(2) | 3.0 | 1482 / 31 / **0** of 1513 | 0 | 21.6 % | 52 |

Front/back subset (generator between the party-wall planes, merge 0, n = 4750), 1 kg/h >= 70 ppm: 4.0 1291 / 110 / 0 ; 3.0 1373 / 28 / 0 (RED / YELLOW / GREEN); >= 9 GREEN 4.0 0, 3.0 0.

### Accuracy on AH-B (1 kg/h, merge 0)

| model | rooms central: median / p90, RMSE, Spearman, bias | spots upper: median / p90, Spearman, bias |
|---|---|---|
| 4.0 | x2.43 / x18.2, 0.754, 0.750, -0.12 | x2.45 / x15.4, 0.804, -0.01 |
| 3.0 | x2.43 / x23.6, 0.826, 0.739, -0.26 | x2.35 / x20.3, 0.783, -0.17 |

Range policy (1 kg/h, merge 0): 0 of 7235 far, not-RED spots blocked (3.0: 0); rooms blocking by feature: {'f_room_volume_m3': 15}.

GREEN spots truly >= 9 ppm (4.0, final rule): none

