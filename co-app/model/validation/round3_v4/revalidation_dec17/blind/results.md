# Blind nested leave-one-house-out test of the GenSpot CO model (independent re-implementation)

Truth = worst room of y_peak_ppm_upper x q. Pooled over the 6 held-out houses.

## merge_id 0: 50000 spots

### q = 1.0 kg/h

a. Three-level answer (with range policy)

| truth | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 | 27495 | 879 (3.20%) | 21879 (79.57%) | 4737 (17.23%) |
| 9-70 | 13200 | 6948 (52.64%) | 6251 (47.36%) | 1 (0.01%) |
| >=70 | 9305 | 9040 (97.15%) | 265 (2.85%) | 0 (0.00%) |

Same without the range policy (GREEN not blocked by out-of-range features):

| truth | RED | YELLOW | GREEN |
|---|---|---|---|
| <9 | 879 | 19558 | 7058 |
| 9-70 | 6948 | 6249 | 3 |
| >=70 | 9040 | 265 | 0 |

b./c. Rules that call a spot OK

| rule | >=70 called OK (of 9305) | >=9 called OK (of 22505) | <9 called OK (of 27495) |
|---|---|---|---|
| 20 ft rule (distance_m >= 6.1) | 361 | 2967 | 16179 (58.8%) |
| distance-only rule tuned per fold (0 misses at 9 ppm on training houses) | 0 | 1 | 924 (3.4%) |
| model GREEN | 0 | 1 | 4737 (17.2%) |

### q = 0.15 kg/h

a. Three-level answer (with range policy)

| truth | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 | 39649 | 959 (2.42%) | 32242 (81.32%) | 6448 (16.26%) |
| 9-70 | 9855 | 6042 (61.31%) | 3813 (38.69%) | 0 (0.00%) |
| >=70 | 496 | 455 (91.73%) | 41 (8.27%) | 0 (0.00%) |

Same without the range policy (GREEN not blocked by out-of-range features):

| truth | RED | YELLOW | GREEN |
|---|---|---|---|
| <9 | 959 | 28873 | 9817 |
| 9-70 | 6042 | 3812 | 1 |
| >=70 | 455 | 41 | 0 |

b./c. Rules that call a spot OK

| rule | >=70 called OK (of 496) | >=9 called OK (of 10351) | <9 called OK (of 39649) |
|---|---|---|---|
| 20 ft rule (distance_m >= 6.1) | 0 | 436 | 18710 (47.2%) |
| distance-only rule tuned per fold (0 misses at 9 ppm on training houses) | 0 | 1 | 10129 (25.5%) |
| model GREEN | 0 | 0 | 6448 (16.3%) |

## all merge_ids: 190204 spots

### q = 1.0 kg/h

a. Three-level answer (with range policy)

| truth | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 | 104348 | 3744 (3.59%) | 81029 (77.65%) | 19575 (18.76%) |
| 9-70 | 50436 | 27796 (55.11%) | 22632 (44.87%) | 8 (0.02%) |
| >=70 | 35420 | 34431 (97.21%) | 989 (2.79%) | 0 (0.00%) |

Same without the range policy (GREEN not blocked by out-of-range features):

| truth | RED | YELLOW | GREEN |
|---|---|---|---|
| <9 | 3744 | 73830 | 26774 |
| 9-70 | 27796 | 22623 | 17 |
| >=70 | 34431 | 989 | 0 |

b./c. Rules that call a spot OK

| rule | >=70 called OK (of 35420) | >=9 called OK (of 85856) | <9 called OK (of 104348) |
|---|---|---|---|
| 20 ft rule (distance_m >= 6.1) | 1380 | 11393 | 61424 (58.9%) |
| distance-only rule tuned per fold (0 misses at 9 ppm on training houses) | 0 | 4 | 3515 (3.4%) |
| model GREEN | 0 | 8 | 19575 (18.8%) |

### q = 0.15 kg/h

a. Three-level answer (with range policy)

| truth | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 | 150783 | 4353 (2.89%) | 119842 (79.48%) | 26588 (17.63%) |
| 9-70 | 37551 | 23771 (63.30%) | 13780 (36.70%) | 0 (0.00%) |
| >=70 | 1870 | 1701 (90.96%) | 169 (9.04%) | 0 (0.00%) |

Same without the range policy (GREEN not blocked by out-of-range features):

| truth | RED | YELLOW | GREEN |
|---|---|---|---|
| <9 | 4353 | 109547 | 36883 |
| 9-70 | 23771 | 13776 | 4 |
| >=70 | 1701 | 169 | 0 |

b./c. Rules that call a spot OK

| rule | >=70 called OK (of 1870) | >=9 called OK (of 39421) | <9 called OK (of 150783) |
|---|---|---|---|
| 20 ft rule (distance_m >= 6.1) | 0 | 1673 | 71144 (47.2%) |
| distance-only rule tuned per fold (0 misses at 9 ppm on training houses) | 0 | 4 | 38506 (25.5%) |
| model GREEN | 0 | 0 | 26588 (17.6%) |

## d. Per held-out house (merge_id 0 / all merge_ids)

| house | q | m9 | inner calib spots (allowed misses) | dist cutoff D m0 / all (m) | >=70 GREEN m0 | >=9 GREEN m0 | GREEN m0 | >=70 GREEN all | >=9 GREEN all | GREEN all | spots m0 / all |
|---|---|---|---|---|---|---|---|---|---|---|---|
| DH-A_(1)_23.prj | 1.0 | 56.518 | 2551 (2) | 18.923 / 18.923 | 0 | 1 | 1302 | 0 | 4 | 4869 | 8333 / 30846 |
| DH-A_(1)_23.prj | 0.15 | 91.321 | 384 (0) | 10.694 / 10.694 | 0 | 0 | 1741 | 0 | 0 | 6394 | 8333 / 30846 |
| DH-A_(2)_23.prj | 1.0 | 61.390 | 2501 (2) | 18.923 / 18.923 | 0 | 0 | 1214 | 0 | 2 | 3592 | 8334 / 31438 |
| DH-A_(2)_23.prj | 0.15 | 117.709 | 377 (0) | 10.694 / 10.694 | 0 | 0 | 1639 | 0 | 0 | 4794 | 8334 / 31438 |
| DH-B_(1)_23.prj | 1.0 | 61.247 | 2444 (2) | 18.923 / 18.923 | 0 | 0 | 1149 | 0 | 0 | 4385 | 8333 / 32323 |
| DH-B_(1)_23.prj | 0.15 | 125.224 | 343 (0) | 10.694 / 10.694 | 0 | 0 | 1556 | 0 | 0 | 5898 | 8333 / 32323 |
| DH-B_(2)_23.prj | 1.0 | 69.259 | 2315 (2) | 18.673 / 18.673 | 0 | 0 | 0 | 0 | 2 | 2871 | 8334 / 32654 |
| DH-B_(2)_23.prj | 0.15 | 139.465 | 324 (0) | 10.694 / 10.694 | 0 | 0 | 0 | 0 | 0 | 4052 | 8334 / 32654 |
| DH-C_(1)_23.prj | 1.0 | 47.545 | 2410 (2) | 18.923 / 18.923 | 0 | 0 | 0 | 0 | 0 | 0 | 8332 / 32445 |
| DH-C_(1)_23.prj | 0.15 | 66.022 | 350 (0) | 10.576 / 10.576 | 0 | 0 | 0 | 0 | 0 | 0 | 8332 / 32445 |
| MH-A_(1)_23.prj | 1.0 | 92.920 | 2614 (2) | 18.923 / 18.923 | 0 | 0 | 1073 | 0 | 0 | 3866 | 8334 / 30498 |
| MH-A_(1)_23.prj | 0.15 | 110.811 | 402 (0) | 10.694 / 10.694 | 0 | 0 | 1512 | 0 | 0 | 5450 | 8334 / 30498 |

## Range policy: test rooms out of range on a blocking side, per held-out house

- DH-A_(1)_23.prj: 19 of 138960 rooms; by feature {'f_plume_openwin_flux': 19}
- DH-A_(2)_23.prj: 7720 of 172938 rooms; by feature {'f_room_area_m2': 6512, 'f_room_ext_wall_len_m': 6510, 'f_room_open_win_area_m2': 1, 'f_house_open_win_area_m2': 18, 'f_house_volume_m3': 505}
- DH-B_(1)_23.prj: 1068 of 201587 rooms; by feature {'f_room_area_m2': 258, 'f_room_volume_m3': 129, 'f_house_ext_wall_len_m': 789, 'f_plume_room_mean_ppm': 2}
- DH-B_(2)_23.prj: 143354 of 269869 rooms; by feature {'f_room_volume_m3': 1, 'f_house_n_rooms': 143350, 'f_plume_room_win_ppm': 4}
- DH-C_(1)_23.prj: 91546 of 247413 rooms; by feature {'f_room_floor_z_m': 90571, 'f_gen_dist_open_win_m': 34, 'f_house_ext_wall_len_m': 1362, 'f_plume_room_max_ppm': 17, 'f_plume_room_windward_ppm': 1, 'f_plume_house_max_ppm': 116, 'f_plume_house_windward_ppm': 7}
- MH-A_(1)_23.prj: 10771 of 122040 rooms; by feature {'f_house_volume_m3': 10771, 'f_plume_house_mean_ppm': 26}

Main run runtime: 616 s (21 XGBoost fits, full 377 trees each).

## Notes and deviations
- All 21 fits used the full recipe (377 trees, depth 8, lr 0.03, colsample 0.6, lambda 3, hist, monotone constraints, target log10(y_peak_ppm + 0.05)); seed 0, nthread 4. No tree reduction.
- Inner LOHO: a model trained on 4 houses (all but {H, G}) is the same whether H is outer and G inner or the reverse, so 15 unique 4-house models cover all 30 (outer, inner) pairs. Inner predictions only on merge_id 0 rows of G.
- m9 = the (k+1)-th largest of 9 / (pred_worst x q) over the pooled inner spots (merge 0, distance >= 6.1 m, upper-truth worst x q >= 9), k = floor(0.001 n). At 0.15 kg/h n is 324-402, so k = 0 (m9 = the single largest needed multiplier).
- Leakage asserts: case_id and base_house sets of train and test are disjoint per fold; inner calibration spots never include H.
- Feature ranges per fold = min/max over all rows (all merge_ids) of the 5 training houses; tolerance 1e-4 x range; a spot is blocked if any of its rooms is out on a block_lower side.
- RED as specified in the task: distance < 0.9 m or central worst x q >= 9 ppm (not the shipped m70 rule). Wind per spot = max over its rooms.
- Distance-only rule: D = next float above the largest distance of any training spot with upper-truth worst x q >= 9 (computed from merge-0 training spots for the merge-0 table and from all training spots for the all-merge table; both gave the same D in every fold). Spots at distance >= D are OK.
- Truth is y_peak_ppm_upper (max of central and cautious) throughout; the model is trained on y_peak_ppm (central).
