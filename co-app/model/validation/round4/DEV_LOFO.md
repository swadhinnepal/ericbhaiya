# Round 4 development check: nested leave-one-family-out (6 training families, AH-B never loaded)

Every spot is predicted by a model that never saw its design family (siblings held out together). m9 per fold is
sized on inner leave-one-family-out predictions of the other 5 families only (alpha 0.001, upper truth, distance_m >= 6.1,
merge 0); ranges per fold from the other 5 families (all merge ids); 3.0 range-policy sides. Truth = worst room
y_peak_ppm_upper x q. Rule: RED if d_app < 0.9144 m or worst x q >= 9; GREEN if d_app >= 6.1, worst x q x m9 < 9,
wind <= 10, not range-blocked; else YELLOW (d_app = f_gen_dist_house_m, the app distance).

## Pooled, merge 0 (90000 spots)

### 1.0 kg/h

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 ppm | 53617 | 4784 (8.9 %) | 37969 (70.8 %) | 10864 (20.3 %) |
| 9-70 ppm | 21397 | 9749 (45.6 %) | 11645 (54.4 %) | 3 (0.0 %) |
| >=70 ppm | 14986 | 13816 (92.2 %) | 1170 (7.8 %) | 0 (0.0 %) |

GREEN: >= 70 ppm **0**, >= 9 ppm **3** of 36383, < 9 ppm 10864 of 53617 (20.3 %); GREEN share of all spots 12.1 %; GREEN within 20 ft 0.
20 ft rule (d_app >= 6.1 = OK): >= 70 OK 547, >= 9 OK 4541, < 9 OK 29553 (55.1 %).
Without range policy GREEN: <9 13632, 9-70 5, >=70 0. With the sweep distance (distance_m, red < 0.9 m, as the 3.0 development tables): GREEN <9 10896, 9-70 3, >=70 0.

GREEN spots truly >= 9 ppm:

| family | house | d_app m | wind | truth ppm | predicted ppm |
|---|---|---|---|---|---|
| AH-C | AH-C_(2) (merge 0) | 8.6 | 2.6 | 22.2 | 0.118 |
| DH-B | DH-B_(1) (merge 0) | 8.3 | 1.2 | 21.0 | 0.129 |
| DH-C | DH-C_(1) (merge 0) | 6.7 | 5.7 | 18.2 | 0.102 |

### 0.15 kg/h

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 ppm | 73403 | 3559 (4.8 %) | 55917 (76.2 %) | 13927 (19.0 %) |
| 9-70 ppm | 15589 | 7465 (47.9 %) | 8123 (52.1 %) | 1 (0.0 %) |
| >=70 ppm | 1008 | 786 (78.0 %) | 222 (22.0 %) | 0 (0.0 %) |

GREEN: >= 70 ppm **0**, >= 9 ppm **1** of 16597, < 9 ppm 13927 of 73403 (19.0 %); GREEN share of all spots 15.5 %; GREEN within 20 ft 0.
20 ft rule (d_app >= 6.1 = OK): >= 70 OK 0, >= 9 OK 661, < 9 OK 33433 (45.5 %).
Without range policy GREEN: <9 17682, 9-70 1, >=70 0. With the sweep distance (distance_m, red < 0.9 m, as the 3.0 development tables): GREEN <9 13999, 9-70 1, >=70 0.

GREEN spots truly >= 9 ppm:

| family | house | d_app m | wind | truth ppm | predicted ppm |
|---|---|---|---|---|---|
| AH-A | AH-A_(2) (merge 0) | 6.5 | 3.2 | 9.9 | 0.053 |

## Pooled, all merges (343648 spots)

### 1.0 kg/h

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 ppm | 204529 | 18994 (9.3 %) | 142526 (69.7 %) | 43009 (21.0 %) |
| 9-70 ppm | 81908 | 38902 (47.5 %) | 42990 (52.5 %) | 16 (0.0 %) |
| >=70 ppm | 57211 | 52632 (92.0 %) | 4579 (8.0 %) | 0 (0.0 %) |

GREEN: >= 70 ppm **0**, >= 9 ppm **16** of 139119, < 9 ppm 43009 of 204529 (21.0 %); GREEN share of all spots 12.5 %; GREEN within 20 ft 0.
20 ft rule (d_app >= 6.1 = OK): >= 70 OK 2105, >= 9 OK 17489, < 9 OK 112744 (55.1 %).
Without range policy GREEN: <9 51702, 9-70 23, >=70 0. With the sweep distance (distance_m, red < 0.9 m, as the 3.0 development tables): GREEN <9 43137, 9-70 16, >=70 0.

GREEN spots truly >= 9 ppm:

| family | house | d_app m | wind | truth ppm | predicted ppm |
|---|---|---|---|---|---|
| AH-A | AH-A_(1) (merge 2) | 7.8 | 3.4 | 10.1 | 0.085 |
| AH-A | AH-A_(1) (merge 3) | 7.8 | 3.4 | 10.1 | 0.091 |
| AH-C | AH-C_(2) (merge 0) | 8.6 | 2.6 | 22.2 | 0.118 |
| AH-C | AH-C_(2) (merge 3) | 8.6 | 2.6 | 22.2 | 0.140 |
| DH-A | DH-A_(2) (merge 1) | 7.6 | 4.4 | 17.4 | 0.129 |
| DH-A | DH-A_(2) (merge 3) | 7.6 | 4.4 | 17.4 | 0.127 |
| DH-B | DH-B_(2) (merge 2) | 6.8 | 2.3 | 24.1 | 0.072 |
| DH-B | DH-B_(2) (merge 3) | 6.8 | 2.3 | 24.1 | 0.126 |
| DH-B | DH-B_(1) (merge 0) | 8.3 | 1.2 | 21.0 | 0.129 |
| DH-B | DH-B_(1) (merge 1) | 8.3 | 1.2 | 21.0 | 0.117 |
| DH-B | DH-B_(1) (merge 2) | 8.3 | 1.2 | 21.0 | 0.156 |
| DH-B | DH-B_(1) (merge 3) | 8.3 | 1.2 | 21.0 | 0.083 |
| DH-B | DH-B_(2) (merge 3) | 7.4 | 8.0 | 16.1 | 0.141 |
| DH-C | DH-C_(1) (merge 0) | 6.7 | 5.7 | 18.2 | 0.102 |
| DH-C | DH-C_(1) (merge 1) | 6.7 | 5.7 | 18.2 | 0.100 |
| DH-C | DH-C_(1) (merge 3) | 6.7 | 5.7 | 18.2 | 0.133 |

### 0.15 kg/h

| truth (worst room) | n | RED | YELLOW | GREEN |
|---|---|---|---|---|
| <9 ppm | 280273 | 14313 (5.1 %) | 210961 (75.3 %) | 54999 (19.6 %) |
| 9-70 ppm | 59553 | 29540 (49.6 %) | 30009 (50.4 %) | 4 (0.0 %) |
| >=70 ppm | 3822 | 2972 (77.8 %) | 850 (22.2 %) | 0 (0.0 %) |

GREEN: >= 70 ppm **0**, >= 9 ppm **4** of 63375, < 9 ppm 54999 of 280273 (19.6 %); GREEN share of all spots 16.0 %; GREEN within 20 ft 0.
20 ft rule (d_app >= 6.1 = OK): >= 70 OK 0, >= 9 OK 2550, < 9 OK 127683 (45.6 %).
Without range policy GREEN: <9 66731, 9-70 4, >=70 0. With the sweep distance (distance_m, red < 0.9 m, as the 3.0 development tables): GREEN <9 55270, 9-70 4, >=70 0.

GREEN spots truly >= 9 ppm:

| family | house | d_app m | wind | truth ppm | predicted ppm |
|---|---|---|---|---|---|
| AH-A | AH-A_(2) (merge 0) | 6.5 | 3.2 | 9.9 | 0.053 |
| AH-A | AH-A_(2) (merge 1) | 6.5 | 3.2 | 9.9 | 0.065 |
| AH-A | AH-A_(2) (merge 2) | 6.5 | 3.2 | 9.9 | 0.055 |
| AH-A | AH-A_(2) (merge 3) | 6.5 | 3.2 | 9.9 | 0.053 |

## Per held-out family (merge 0)

| family | q | fold m9 | >= 70: n / RED / YELLOW / GREEN | >= 9 GREEN | < 9 GREEN share | GREEN share of spots | test rooms range-blocked |
|---|---|---|---|---|---|---|---|
| AH-A | 1.0 | 73.19 | 3107 / 96.4 % / 3.6 % / **0** | 0 | 25.5 % | 16.3 % | 21 of 382904 |
| AH-A | 0.15 | 126.79 | 350 / 92.0 % / 8.0 % / **0** | 1 | 25.6 % | 21.2 % |  |
| AH-C | 1.0 | 60.22 | 2574 / 94.6 % / 5.4 % / **0** | 1 | 9.4 % | 6.3 % | 236085 of 489732 |
| AH-C | 0.15 | 125.00 | 162 / 90.7 % / 9.3 % / **0** | 0 | 9.8 % | 8.4 % |  |
| DH-A | 1.0 | 66.46 | 2901 / 93.1 % / 6.9 % / **0** | 0 | 26.2 % | 15.0 % | 11714 of 311898 |
| DH-A | 0.15 | 150.00 | 181 / 70.7 % / 29.3 % / **0** | 0 | 23.8 % | 19.3 % |  |
| DH-B | 1.0 | 56.05 | 3201 / 86.1 % / 13.9 % / **0** | 1 | 15.1 % | 7.9 % | 143502 of 471456 |
| DH-B | 0.15 | 139.65 | 109 / 62.4 % / 37.6 % / **0** | 0 | 12.9 % | 10.1 % |  |
| DH-C | 1.0 | 65.99 | 1710 / 94.3 % / 5.7 % / **0** | 1 | 25.9 % | 13.6 % | 1396 of 247413 |
| DH-C | 0.15 | 181.43 | 102 / 57.8 % / 42.2 % / **0** | 0 | 22.2 % | 17.1 % |  |
| MH-A | 1.0 | 56.19 | 1493 / 88.2 % / 11.8 % / **0** | 0 | 28.4 % | 16.6 % | 3 of 122040 |
| MH-A | 0.15 | 146.36 | 104 / 59.6 % / 40.4 % / **0** | 0 | 25.0 % | 20.1 % |  |

Range-blocking features per fold (test rooms, all merges): AH-A: {'f_plume_room_win_ppm': 4, 'f_plume_house_mean_ppm': 2, 'f_plume_openwin_flux': 15}; AH-C: {'f_gen_dist_house_m': 80, 'f_gen_dist_room_m': 25, 'f_room_area_m2': 1322, 'f_room_volume_m3': 658, 'f_room_floor_z_m': 92914, 'f_house_height_m': 234635, 'f_plume_room_max_ppm': 9, 'f_plume_room_mean_ppm': 11, 'f_plume_room_windward_ppm': 11, 'f_plume_house_max_ppm': 55, 'f_plume_house_windward_ppm': 1}; DH-A: {'f_room_area_m2': 9282, 'f_room_ext_wall_len_m': 9920, 'f_room_open_win_area_m2': 1, 'f_house_open_win_area_m2': 18, 'f_house_volume_m3': 505}; DH-B: {'f_room_volume_m3': 1, 'f_house_n_rooms': 143350, 'f_house_ext_wall_len_m': 151}; DH-C: {'f_gen_dist_open_win_m': 34, 'f_house_ext_wall_len_m': 1362}; MH-A: {'f_house_volume_m3': 3}

## Accuracy (1 kg/h, merge 0)

| set | rooms central: median / p90 factor | rooms RMSE log10 / Spearman | rooms bias log10 (neg = too high) | spots (worst, upper): median / p90 / Spearman |
|---|---|---|---|---|
| ALL | x2.25 / x14.7 | 0.705 / 0.783 | -0.05 | x2.48 / x13.1 / 0.847 |
| AH-A | x2.30 / x18.9 | 0.767 / 0.769 | -0.21 | x2.20 / x12.3 / 0.847 |
| AH-C | x2.51 / x26.5 | 0.845 / 0.698 | -0.29 | x2.43 / x15.8 / 0.793 |
| DH-A | x2.07 / x9.5 | 0.576 / 0.848 | +0.03 | x2.41 / x10.7 / 0.893 |
| DH-B | x2.14 / x10.0 | 0.592 / 0.864 | +0.14 | x2.96 / x13.3 / 0.904 |
| DH-C | x2.35 / x15.0 | 0.692 / 0.805 | +0.13 | x2.64 / x13.2 / 0.874 |
| MH-A | x2.07 / x14.4 | 0.664 / 0.830 | +0.01 | x2.33 / x13.6 / 0.880 |

## Model 3.0 on the same designs (its own never-seen-house numbers)

AH-A and AH-C: model 3.0 frozen test (never trained on any AH house) vs round-4 leave-one-family-out (the other AH
family + the 6 v4 houses in training). Same spots (merge 0, 1 kg/h; 3.0 used its shipped m9 67.774, ranges from v4).

| family | model | >= 70: RED / YELLOW / GREEN | >= 9 GREEN | < 9 GREEN share | rooms central: median / p90, Spearman | spots: median / p90, Spearman |
|---|---|---|---|---|---|---|
| AH-A | 3.0 (frozen) | 97.2 % / 2.8 % / 0 | 1 | 25.2 % | x2.29 / x22.4, 0.761 | x2.15 / x14.1, 0.834 |
| AH-A | 4.0 dev (LOFO) | 96.4 % / 3.6 % / 0 | 0 | 25.5 % | x2.30 / x18.9, 0.769 | x2.20 / x12.3, 0.847 |
| AH-C | 3.0 (frozen) | 95.4 % / 4.6 % / 0 | 1 | 9.0 % | x2.58 / x31.4, 0.690 | x2.47 / x18.0, 0.780 |
| AH-C | 4.0 dev (LOFO) | 94.6 % / 5.4 % / 0 | 1 | 9.4 % | x2.51 / x26.5, 0.698 | x2.43 / x15.8, 0.793 |

DH-A and DH-B: model 3.0 leave-family-out (`round3_v4/family_out.md`, 4 training houses) vs round 4 LOFO, same spots,
worst room vs upper truth, 1 kg/h merge 0:

| family | 3.0 family-out: median / p90, Spearman | 4.0 LOFO: median / p90, Spearman | n spots |
|---|---|---|---|
| DH-A | x1.96 / x8.7, 0.893 | x2.41 / x10.7, 0.893 | 16667 |
| DH-B | x2.41 / x10.0, 0.912 | x2.96 / x13.3, 0.904 | 16667 |

Model 3.0 pooled never-seen numbers for reference (1 kg/h, merge 0, upper truth): leave-one-house-out (revalidation_dec17)
>= 70 ppm 97.2 / 2.8 / 0 (of 9,305), >= 9 GREEN 1, < 9 GREEN 17.2 %; leave-family-out (family_out.md) 96.7 / 3.3 / 0,
2 GREEN >= 9, GREEN 9.7 % of spots; frozen AH (6 houses) 96.9 / 3.1 / 0 (of 8,573), 2 GREEN >= 9, < 9 GREEN 18.4 %.

