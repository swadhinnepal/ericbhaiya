# Heme vs simple placement rules (Dec 17 2026)

Data: predictions/v4_spots.parquet (nested leave-one-house-out, round 3), rooms as CONTAM has them (50,000 spots),
1 kg/h, truth = y_peak_ppm_upper (cautious), Heme green = ans_policy_1 == LOWER, red = d < 0.9 or p_outer >= 9.
Wind direction from rooms_v4.parquet: "downwind" = wind >= 0.5 m/s and no room has f_gen_downwind_room > 0.

| Rule | >= 70 ppm spots called OK (of 9,305) | >= 9 ppm called OK (of 22,505) | low (< 9) spots called OK (of 27,495) |
|---|---|---|---|
| Heme green "Lower risk" | 0 | 1 | 4,761 (17.3 %) |
| 20 ft (6.1 m) | 362 | 2,973 | 16,183 (58.9 %) |
| 20 ft + generator downwind of every room | 166 | 975 | 5,873 (21.4 %) |
| Distance cut tuned on 5 houses for 0 misses at 9 ppm (LOHO) | 0 | 1 | 924 (3.4 %) |
| Distance + downwind tuned the same way | 0 | 4 | 2,357 (8.6 %) |
| Distance cut tuned on 5 houses for 0 misses at 70 ppm (LOHO, ~35 ft) | 1 | 301 | 9,829 (35.7 %) |

Honest reading: at Heme's own goal (keep green spots under 9 ppm), Heme finds about 5x as many low spots as a distance
rule held to the same miss level, and 2x as many as distance + wind. If the only goal were avoiding 70 ppm, a bigger
distance (~35 ft) clears more spots than Heme's green, but lets about 300 spots of 9-70 ppm through.
Calm air: 567 spots >= 70 ppm at 0 m/s; 20 ft calls 44 OK, Heme green 0. Every merged version: an_output.txt.
Scripts: run.py (join wind features), an.py, loho.py.
