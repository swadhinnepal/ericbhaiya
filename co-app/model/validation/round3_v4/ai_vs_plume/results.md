# AI vs plume formula only (round 3, rooms_v4, model 3.0): honest re-run, 17 Dec 2026

Nested leave-one-house-out on the 6 NIST houses. Every method is refitted per fold on the 5 training houses and scored on the held-out house; margins (m9) are sized inside the training houses only, the same way for every method (code of `revalidation_dec17/blind/src`). Development score: the rule settings were chosen on these same 6 houses. Truth is CONTAM simulation, not measurement.

## What the docs claim today (none of it was run on model 3.0)

There is no video script in `co-app/` yet (the video is still to be recorded). The claims the video would draw on:

* `docs/JUDGE_QA.md` Q3, "What does the AI add over your physics formula?": "(Round 2 comparison, model v3, old rule; not re-run on the shipping model.) For the yes/no warning, not much. A straight line on our plume formula, with the same safety margin, catches about as many dangerous spots; the AI gives roughly 5-13 % fewer false alarms at 1 kg/h, and for the low-CO generator the plume line is slightly better. Where the AI clearly wins is the per-room number and the ranking of spots: typical error ×1.98 vs ×3.75, and spot ranking (Spearman) 0.90 vs 0.80."
* `docs/HOW_IT_WORKS.md`, "Does the AI beat plain physics?": same message and a table (XGBoost ×1.98 / 0.855 / 0.899; line on plume formula, house windward ×3.75 / 0.668 / 0.798).
* `obsidian/GenSpot.md`: "for the yes/no warning, the AI is only a little better than a straight line on the plume formula. Where the AI clearly wins is ranking spots and rooms: median error about 2x vs 3.75x for the best physics line, Spearman 0.90 for spots." and "Pitch the AI as ranking spots, which is where it beats physics."
* `docs/pdf_mock_src/body.html` makes no AI-vs-formula claim.

## Verdict

1. **Where the AI clearly wins: the number, the ranking, and RED.** On unseen houses its typical room error is ×1.89 against ×2.83-3.37 for plume-only methods (p90 ×9 vs ×19-199), spot ranking Spearman 0.90 vs 0.77-0.82, and as the RED trigger at 1 kg/h it flags 97.2 % of ≥ 70 ppm spots with 3.5 % false REDs on < 9 ppm spots, which no formula matches (best fitted formula 87.7 % with 4.2 %; even with a threshold tuned after the fact on the test answers, 83-85 %).
2. **Where it does not: GREEN (Lower risk).** With the same nested margin procedure, every plume-only method finds *more* truly low spots than the AI at the same near-zero miss level: 20.2-21.9 % of < 9 ppm spots vs 17.2 % at 1 kg/h, 21.5-23.8 % vs 16.3 % at 0.15 kg/h, with 0 green on ≥ 70 ppm for every method and 1-4 green on ≥ 9 ppm for the formulas vs 0-1 for the AI (of 10,351-22,505); with zero-miss margins the formulas still find 5,382-5,656 vs 4,501 at 1 kg/h with 0-1 green ≥ 9 ppm each, and without the range policy 30-33 % vs 26 %.
3. **At 0.15 kg/h the RED advantage is smaller and mixed:** the fitted formula P2 flags 87.7 % of ≥ 70 ppm spots with 1.5 % false REDs vs the AI's 92.1 % with 2.8 %, and with matched false alarms P2/P3 catch slightly more ≥ 70 ppm spots (97 % vs 92 %) but far fewer ≥ 9 ppm spots (40 % vs 63 %).

**Honest wording for the video** (say only this, or less):

> "We tested the AI against our physics formula on houses neither had seen. The AI's room numbers were much closer: typical error about 1.9 times versus about 2.9 times for the best formula, and it ranked spots better, so it catches more of the dangerous spots for the same number of false alarms. But for saying a spot is lower risk, a simple formula with the same safety margin did just as well, even a little better, so the AI's real job is the room-by-room numbers and the high-risk warning."

Do not say: "the AI beats physics at the warning", "the AI finds more lower-risk spots than physics", "×1.98 vs ×3.75" (old model and data), or any "twice as accurate" (×1.89 vs ×2.91 is not 2×).

**Docs to update** (owner decides): JUDGE_QA Q3, HOW_IT_WORKS "Does the AI beat plain physics?", obsidian/GenSpot.md line 67 — the round-2 story ("warning: only a little better; ranking: clearly better") is now *RED: AI clearly better at 1 kg/h; GREEN: formulas slightly better; numbers/ranking: AI clearly better*. New numbers: ×1.89 vs ×2.91 (P2) / ×3.37 (P1), room Spearman 0.859 vs 0.733 / 0.681, spot Spearman 0.901 vs 0.822 / 0.798.

**Side check, not asked for (development score, not adopted):** RED from the AI plus GREEN from P2 with P2's own nested m9 gives 1 kg/h: 0 / 1 / 5,711 green on ≥ 70 / ≥ 9 / < 9 with the AI's 9,044 RED on ≥ 70 and 954 false REDs; 0.15 kg/h: 0 / 1 / 9,440. That is +974 and +2,992 truly low spots over the shipped rule at the same miss counts (`hybrid_side_check.json`, `scripts/hybrid.py`). It would need its own frozen test before shipping.

## Methods in one line each

* **AI**: shipped XGBoost recipe (30 features, 377 trees), the 21 blind-revalidation LOHO models.
* **P1**: one log-log line on the best single plume feature, chosen per fold by training RMSE (it picked `f_plume_house_windward_ppm` in every fold; slope ≈ 0.81).
* **P2**: log-linear least squares on all 8 plume features + log distance + wind.
* **P3**: raw plume, no fit: room = `f_plume_room_max_ppm`, spot = max over rooms. Same units (ppm at 1 kg/h) but **outdoor** air at the walls/windows vs **indoor** room peak, so it reads high (its m9 came out 4.7-11.8 vs 47-139 for the AI) and its p90 error is ×129-199.

## Set-up

* Truth: NIST CONTAM runs of 6 base houses (all variants and merges), per-room 8 h peak CO at 1 kg/h. Accuracy is scored against the **central** label (what every method is fitted to); the safety side against the **upper** label of the worst room, as in `blind/`.
* Every method is refitted per fold on the 5 training houses only (all merge ids, central label, log10(ppm + 0.05)), and scored on the held-out house. The margin m9 is sized inside the training houses only, from inner leave-one-out predictions (fit on 4, predict the 5th, merge_id 0 spots), exactly as `blind/src/run.py`.
* **P1**: one line log10(y + 0.05) = a + b log10(f + 0.05), the feature f chosen per fold by training RMSE among the 8 plume features. It picked `f_plume_house_windward_ppm` in all 6 outer folds.
* **P2**: ordinary least squares on log10(f + 0.05) of all 8 plume features + log10(distance) + wind speed. Still a fitted formula, no trees.
* **P3**: no fitting. Room prediction = `f_plume_room_max_ppm`, so the spot prediction is the highest outdoor plume ppm at any room = the house maximum. Units: both are ppm at 1 kg/h, but P3 is the **outdoor** air at the walls and open windows while the truth is the **indoor** room peak. Indoor CO is never above the outdoor CO (sweep check), so P3 is an upper-side estimate; the m9 procedure can then come out below 1 (it did: 4.7-11.8, against 47-139 for the AI). Note `f_plume_room_max_ppm` is below the room truth in 32% of rooms, because CO also reaches a room through other rooms.
* Rule, same for all methods: RED if distance < 0.9144 m or worst-room prediction x q >= 9 ppm; GREEN if not RED, distance >= 6.1 m, worst x q x m9 < 9, wind <= 10 m/s and the spot is not blocked by the range policy (the same `blocked` flag from `blind/` for every method, because it depends only on the inputs); else YELLOW. Counted on merge_id 0 spots (50,000), truth = worst room upper label x q.
* m9: alpha = 0.001 (allowed misses = floor(0.001 n) in the inner calibration set) and alpha = 0 (zero inner misses). At 0.15 kg/h the inner set has < 1,000 spots, so both alphas are the same there.

## 1. Accuracy (the number and the ranking)

### Rooms, merge_id 0 (rooms as CONTAM has them), vs central truth

| method | n | median factor | p90 factor | RMSE log10 | median bias log10 | Spearman |
|---|---|---|---|---|---|---|
| AI (XGBoost, 30 features) | 533331 | x1.89 | x9.2 | 0.572 | -0.000 | 0.859 |
| P1 best single plume feature, log-log line | 533331 | x3.37 | x25.6 | 0.833 | +0.021 | 0.681 |
| P2 log-linear fit: 8 plume features + log distance + wind | 533331 | x2.91 | x19.5 | 0.763 | +0.007 | 0.733 |
| P3 raw plume (outdoor ppm at the room / house, no fit) | 533331 | x2.83 | x199.0 | 1.189 | +0.056 | 0.475 |

Per held-out house (median factor / Spearman):

| house | AI | P1 | P2 | P3 |
|---|---|---|---|---|
| DH-A_(1) | x1.76 / 0.872 | x3.39 / 0.668 | x2.77 / 0.767 | x2.02 / 0.652 |
| DH-A_(2) | x1.89 / 0.853 | x3.57 / 0.637 | x3.00 / 0.725 | x2.41 / 0.428 |
| DH-B_(1) | x1.79 / 0.889 | x3.10 / 0.736 | x2.85 / 0.751 | x3.17 / 0.387 |
| DH-B_(2) | x1.95 / 0.869 | x3.34 / 0.700 | x2.99 / 0.724 | x3.40 / 0.351 |
| DH-C_(1) | x1.96 / 0.840 | x3.57 / 0.685 | x3.12 / 0.733 | x3.18 / 0.554 |
| MH-A_(1) | x1.99 / 0.817 | x3.27 / 0.672 | x2.61 / 0.754 | x2.36 / 0.637 |

### Rooms, all merge ids, vs central truth

| method | n | median factor | p90 factor | RMSE log10 | median bias log10 | Spearman |
|---|---|---|---|---|---|---|
| AI (XGBoost, 30 features) | 1152807 | x1.88 | x9.0 | 0.569 | -0.000 | 0.867 |
| P1 best single plume feature, log-log line | 1152807 | x3.51 | x25.5 | 0.836 | -0.010 | 0.691 |
| P2 log-linear fit: 8 plume features + log distance + wind | 1152807 | x2.94 | x18.7 | 0.759 | -0.000 | 0.747 |
| P3 raw plume (outdoor ppm at the room / house, no fit) | 1152807 | x2.82 | x195.7 | 1.178 | +0.128 | 0.529 |

Per held-out house (median factor / Spearman):

| house | AI | P1 | P2 | P3 |
|---|---|---|---|---|
| DH-A_(1) | x1.75 / 0.882 | x3.51 / 0.681 | x2.78 / 0.776 | x2.13 / 0.668 |
| DH-A_(2) | x1.88 / 0.863 | x3.67 / 0.647 | x3.01 / 0.738 | x2.48 / 0.495 |
| DH-B_(1) | x1.79 / 0.892 | x3.27 / 0.741 | x2.87 / 0.764 | x2.99 / 0.471 |
| DH-B_(2) | x1.94 / 0.876 | x3.50 / 0.704 | x3.01 / 0.739 | x3.21 / 0.427 |
| DH-C_(1) | x1.95 / 0.849 | x3.69 / 0.692 | x3.13 / 0.741 | x3.21 / 0.585 |
| MH-A_(1) | x1.96 / 0.830 | x3.47 / 0.688 | x2.64 / 0.767 | x2.38 / 0.641 |

### Spots (worst room), merge_id 0, vs central worst room

| method | n | median factor | p90 factor | RMSE log10 | median bias log10 | Spearman |
|---|---|---|---|---|---|---|
| AI (XGBoost, 30 features) | 50000 | x1.92 | x8.5 | 0.565 | -0.092 | 0.901 |
| P1 best single plume feature, log-log line | 50000 | x5.84 | x29.6 | 0.933 | -0.593 | 0.798 |
| P2 log-linear fit: 8 plume features + log distance + wind | 50000 | x3.14 | x15.9 | 0.752 | -0.266 | 0.822 |
| P3 raw plume (outdoor ppm at the room / house, no fit) | 50000 | x2.42 | x145.0 | 1.092 | +0.378 | 0.769 |

Per held-out house (median factor / Spearman):

| house | AI | P1 | P2 | P3 |
|---|---|---|---|---|
| DH-A_(1) | x1.74 / 0.917 | x4.94 / 0.803 | x2.87 / 0.825 | x2.51 / 0.767 |
| DH-A_(2) | x1.93 / 0.905 | x5.13 / 0.783 | x3.16 / 0.802 | x2.76 / 0.756 |
| DH-B_(1) | x1.87 / 0.917 | x6.04 / 0.813 | x3.23 / 0.835 | x2.34 / 0.795 |
| DH-B_(2) | x2.37 / 0.918 | x7.93 / 0.826 | x3.63 / 0.845 | x2.19 / 0.822 |
| DH-C_(1) | x1.87 / 0.885 | x6.40 / 0.791 | x3.37 / 0.809 | x2.58 / 0.781 |
| MH-A_(1) | x1.84 / 0.887 | x5.03 / 0.799 | x2.75 / 0.819 | x2.30 / 0.707 |

### Spots (worst room), merge_id 0, vs upper worst room (the safety truth)

| method | n | median factor | p90 factor | RMSE log10 | median bias log10 | Spearman |
|---|---|---|---|---|---|---|
| AI (XGBoost, 30 features) | 50000 | x2.07 | x8.9 | 0.580 | -0.145 | 0.899 |
| P1 best single plume feature, log-log line | 50000 | x6.69 | x30.0 | 0.957 | -0.670 | 0.796 |
| P2 log-linear fit: 8 plume features + log distance + wind | 50000 | x3.50 | x16.3 | 0.768 | -0.327 | 0.817 |
| P3 raw plume (outdoor ppm at the room / house, no fit) | 50000 | x2.39 | x129.2 | 1.071 | +0.350 | 0.760 |

Per held-out house (median factor / Spearman):

| house | AI | P1 | P2 | P3 |
|---|---|---|---|---|
| DH-A_(1) | x1.84 / 0.915 | x5.59 / 0.801 | x3.13 / 0.821 | x2.46 / 0.759 |
| DH-A_(2) | x2.05 / 0.901 | x5.84 / 0.780 | x3.42 / 0.795 | x2.75 / 0.745 |
| DH-B_(1) | x2.01 / 0.917 | x6.89 / 0.813 | x3.59 / 0.833 | x2.29 / 0.788 |
| DH-B_(2) | x2.56 / 0.917 | x8.69 / 0.826 | x3.96 / 0.843 | x2.16 / 0.815 |
| DH-C_(1) | x1.98 / 0.885 | x7.12 / 0.793 | x3.64 / 0.808 | x2.51 / 0.777 |
| MH-A_(1) | x2.07 / 0.877 | x6.25 / 0.789 | x3.31 / 0.808 | x2.27 / 0.688 |

## 2. Safety side: the three-level answer

#### alpha=0.001, q=1.0 kg/h, with range policy

| method | m9 per fold (min-max) | GREEN on >=70 | GREEN on >=9 | GREEN on <9 (truly low found) | RED on >=70 | YELLOW on >=70 | RED false alarms on <9 |
|---|---|---|---|---|---|---|---|
| AI | 47.5-92.9 | 0 / 9305 | 1 / 22505 | 4737 / 27495 (17.2%) | 9044 (97.2%) | 261 | 954 (3.5%) |
| P1 | 64.0-68.6 | 0 / 9305 | 4 / 22505 | 6024 / 27495 (21.9%) | 4691 (50.4%) | 4614 | 328 (1.2%) |
| P2 | 29.9-37.1 | 0 / 9305 | 1 / 22505 | 5711 / 27495 (20.8%) | 8157 (87.7%) | 1148 | 1153 (4.2%) |
| P3 | 5.3-6.5 | 0 / 9305 | 1 / 22505 | 5551 / 27495 (20.2%) | 9290 (99.8%) | 15 | 10240 (37.2%) |

#### alpha=0.001, q=1.0 kg/h, no range policy

| method | m9 per fold (min-max) | GREEN on >=70 | GREEN on >=9 | GREEN on <9 (truly low found) | RED on >=70 | YELLOW on >=70 | RED false alarms on <9 |
|---|---|---|---|---|---|---|---|
| AI | 47.5-92.9 | 0 / 9305 | 3 / 22505 | 7058 / 27495 (25.7%) | 9044 (97.2%) | 261 | 954 (3.5%) |
| P1 | 64.0-68.6 | 0 / 9305 | 4 / 22505 | 8985 / 27495 (32.7%) | 4691 (50.4%) | 4614 | 328 (1.2%) |
| P2 | 29.9-37.1 | 0 / 9305 | 4 / 22505 | 8584 / 27495 (31.2%) | 8157 (87.7%) | 1148 | 1153 (4.2%) |
| P3 | 5.3-6.5 | 0 / 9305 | 3 / 22505 | 8269 / 27495 (30.1%) | 9290 (99.8%) | 15 | 10240 (37.2%) |

#### alpha=0.001, q=0.15 kg/h, with range policy

| method | m9 per fold (min-max) | GREEN on >=70 | GREEN on >=9 | GREEN on <9 (truly low found) | RED on >=70 | YELLOW on >=70 | RED false alarms on <9 |
|---|---|---|---|---|---|---|---|
| AI | 66.0-139.5 | 0 / 496 | 0 / 10351 | 6448 / 39649 (16.3%) | 457 (92.1%) | 39 | 1091 (2.8%) |
| P1 | 76.9-98.0 | 0 / 496 | 1 / 10351 | 8524 / 39649 (21.5%) | 122 (24.6%) | 374 | 168 (0.4%) |
| P2 | 21.6-29.0 | 0 / 496 | 1 / 10351 | 9440 / 39649 (23.8%) | 435 (87.7%) | 61 | 585 (1.5%) |
| P3 | 4.7-11.8 | 0 / 496 | 3 / 10351 | 8825 / 39649 (22.3%) | 496 (100.0%) | 0 | 8704 (22.0%) |

#### alpha=0.001, q=0.15 kg/h, no range policy

| method | m9 per fold (min-max) | GREEN on >=70 | GREEN on >=9 | GREEN on <9 (truly low found) | RED on >=70 | YELLOW on >=70 | RED false alarms on <9 |
|---|---|---|---|---|---|---|---|
| AI | 66.0-139.5 | 0 / 496 | 1 / 10351 | 9817 / 39649 (24.8%) | 457 (92.1%) | 39 | 1091 (2.8%) |
| P1 | 76.9-98.0 | 0 / 496 | 1 / 10351 | 12915 / 39649 (32.6%) | 122 (24.6%) | 374 | 168 (0.4%) |
| P2 | 21.6-29.0 | 0 / 496 | 1 / 10351 | 14497 / 39649 (36.6%) | 435 (87.7%) | 61 | 585 (1.5%) |
| P3 | 4.7-11.8 | 0 / 496 | 3 / 10351 | 12934 / 39649 (32.6%) | 496 (100.0%) | 0 | 8704 (22.0%) |

#### alpha=0.0, q=1.0 kg/h, with range policy

| method | m9 per fold (min-max) | GREEN on >=70 | GREEN on >=9 | GREEN on <9 (truly low found) | RED on >=70 | YELLOW on >=70 | RED false alarms on <9 |
|---|---|---|---|---|---|---|---|
| AI | 59.7-101.8 | 0 / 9305 | 1 / 22505 | 4501 / 27495 (16.4%) | 9044 (97.2%) | 261 | 954 (3.5%) |
| P1 | 74.4-99.4 | 0 / 9305 | 1 / 22505 | 5656 / 27495 (20.6%) | 4691 (50.4%) | 4614 | 328 (1.2%) |
| P2 | 33.9-42.7 | 0 / 9305 | 0 / 22505 | 5502 / 27495 (20.0%) | 8157 (87.7%) | 1148 | 1153 (4.2%) |
| P3 | 6.5-7.1 | 0 / 9305 | 1 / 22505 | 5382 / 27495 (19.6%) | 9290 (99.8%) | 15 | 10240 (37.2%) |

#### alpha=0.0, q=1.0 kg/h, no range policy

| method | m9 per fold (min-max) | GREEN on >=70 | GREEN on >=9 | GREEN on <9 (truly low found) | RED on >=70 | YELLOW on >=70 | RED false alarms on <9 |
|---|---|---|---|---|---|---|---|
| AI | 59.7-101.8 | 0 / 9305 | 3 / 22505 | 6650 / 27495 (24.2%) | 9044 (97.2%) | 261 | 954 (3.5%) |
| P1 | 74.4-99.4 | 0 / 9305 | 1 / 22505 | 8372 / 27495 (30.4%) | 4691 (50.4%) | 4614 | 328 (1.2%) |
| P2 | 33.9-42.7 | 0 / 9305 | 2 / 22505 | 8270 / 27495 (30.1%) | 8157 (87.7%) | 1148 | 1153 (4.2%) |
| P3 | 6.5-7.1 | 0 / 9305 | 1 / 22505 | 7942 / 27495 (28.9%) | 9290 (99.8%) | 15 | 10240 (37.2%) |

(alpha = 0 at 0.15 kg/h is identical to alpha = 0.001: zero misses allowed in both.)

Per held-out house, alpha=0.001, q=1.0 kg/h, with range policy (GREEN on <9 / GREEN on >=9 / RED on >=70 of n>=70 / RED on <9):

| house | AI | P1 | P2 | P3 |
|---|---|---|---|---|
| DH-A_(1) | 1301 / 1 / 1520 of 1544 / 152 | 1563 / 2 / 849 of 1544 / 65 | 1475 / 0 / 1403 of 1544 / 200 | 1437 / 0 / 1544 of 1544 / 1767 |
| DH-A_(2) | 1214 / 0 / 1340 of 1357 / 180 | 1539 / 1 / 696 of 1357 / 78 | 1455 / 1 / 1177 of 1357 / 275 | 1343 / 0 / 1357 of 1357 / 1886 |
| DH-B_(1) | 1149 / 0 / 1494 of 1550 / 95 | 1481 / 1 / 754 of 1550 / 31 | 1416 / 0 / 1320 of 1550 / 145 | 1396 / 1 / 1547 of 1550 / 1666 |
| DH-B_(2) | 0 / 0 / 1553 of 1651 / 56 | 0 / 0 / 729 of 1651 / 34 | 0 / 0 / 1342 of 1651 / 90 | 0 / 0 / 1640 of 1651 / 1481 |
| DH-C_(1) | 0 / 0 / 1687 of 1710 / 256 | 0 / 0 / 829 of 1710 / 91 | 0 / 0 / 1522 of 1710 / 238 | 0 / 0 / 1710 of 1710 / 1824 |
| MH-A_(1) | 1073 / 0 / 1450 of 1493 / 215 | 1441 / 0 / 834 of 1493 / 29 | 1365 / 0 / 1393 of 1493 / 205 | 1375 / 0 / 1492 of 1493 / 1616 |

Per held-out house, alpha=0.001, q=0.15 kg/h, with range policy (GREEN on <9 / GREEN on >=9 / RED on >=70 of n>=70 / RED on <9):

| house | AI | P1 | P2 | P3 |
|---|---|---|---|---|
| DH-A_(1) | 1741 / 0 / 105 of 107 / 173 | 2280 / 1 / 30 of 107 / 24 | 2417 / 0 / 91 of 107 / 71 | 2169 / 0 / 107 of 107 / 1508 |
| DH-A_(2) | 1639 / 0 / 71 of 74 / 145 | 2155 / 0 / 24 of 74 / 27 | 2386 / 0 / 70 of 74 / 124 | 2109 / 0 / 74 of 74 / 1558 |
| DH-B_(1) | 1556 / 0 / 49 of 49 / 164 | 2085 / 0 / 14 of 49 / 29 | 2434 / 1 / 44 of 49 / 102 | 2015 / 0 / 49 of 49 / 1363 |
| DH-B_(2) | 0 / 0 / 44 of 60 / 82 | 0 / 0 / 9 of 60 / 25 | 0 / 0 / 55 of 60 / 83 | 0 / 0 / 60 of 60 / 1306 |
| DH-C_(1) | 0 / 0 / 98 of 102 / 270 | 0 / 0 / 42 of 102 / 42 | 0 / 0 / 97 of 102 / 165 | 0 / 0 / 102 of 102 / 1534 |
| MH-A_(1) | 1512 / 0 / 90 of 104 / 257 | 2004 / 0 / 3 of 104 / 21 | 2203 / 0 / 78 of 104 / 40 | 2532 / 3 / 104 of 104 / 1435 |

## 3. Ranking-only check for RED (oracle threshold, favours the baselines)

The RED line uses the plain prediction, so a baseline that is biased low at the worst room is penalised for its bias, not only its ranking. Here each method gets its own RED threshold chosen **on the test spots** so that it raises exactly as many false REDs on < 9 ppm spots as the AI does (merge_id 0, distance < 0.9144 m always RED). This is not a valid rule (tuned on the answers); it only asks which method ranks dangerous spots better.

q = 1.0 kg/h:

| method | false REDs on <9 (fixed) | RED on >=70 | RED on >=9 |
|---|---|---|---|
| AI | 954 | 9044 / 9305 (97.2%) | 16027 / 22505 (71.2%) |
| P1 | 954 | 7708 / 9305 (82.8%) | 12343 / 22505 (54.8%) |
| P2 | 954 | 7786 / 9305 (83.7%) | 12069 / 22505 (53.6%) |
| P3 | 954 | 7921 / 9305 (85.1%) | 11020 / 22505 (49.0%) |

q = 0.15 kg/h:

| method | false REDs on <9 (fixed) | RED on >=70 | RED on >=9 |
|---|---|---|---|
| AI | 1091 | 457 / 496 (92.1%) | 6534 / 10351 (63.1%) |
| P1 | 1091 | 436 / 496 (87.9%) | 3831 / 10351 (37.0%) |
| P2 | 1091 | 481 / 496 (97.0%) | 4119 / 10351 (39.8%) |
| P3 | 1091 | 478 / 496 (96.4%) | 4156 / 10351 (40.2%) |

## Fit details

| fold (held out) | P1 feature | P1 slope | P2 train RMSE log10 |
|---|---|---|---|
| DH-A_(1) | f_plume_house_windward_ppm | 0.816 | 0.754 |
| DH-A_(2) | f_plume_house_windward_ppm | 0.824 | 0.753 |
| DH-B_(1) | f_plume_house_windward_ppm | 0.803 | 0.754 |
| DH-B_(2) | f_plume_house_windward_ppm | 0.808 | 0.751 |
| DH-C_(1) | f_plume_house_windward_ppm | 0.818 | 0.744 |
| MH-A_(1) | f_plume_house_windward_ppm | 0.808 | 0.752 |

## Files

`results.json` (all metrics, per house, per fold m9 and fit coefficients), `results_raw.json` (as written by compare.py, including inner-fold fits), `hybrid_side_check.json`, `spots_all_methods.parquet` (one row per spot x method: pred, truth upper, truth central, blocked), `scripts/compare.py`, `scripts/report.py`, `scripts/hybrid.py`, `scripts/common.py`, `run.log`. Re-run: `python scripts/compare.py OUTDIR && python scripts/report.py OUTDIR && python scripts/hybrid.py OUTDIR` (compare.py needs the cached models in `/tmp/blind/out/cache`; if gone, re-run `revalidation_dec17/blind/src/run.py` first, ~21 fits). Runtime about 1 minute.
