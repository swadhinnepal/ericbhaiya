# Three-level answer (Dec 17 2026): High risk / Warning / Lower risk

eric asked for the answer to match real CO numbers (the app said "Higher risk" next to rooms predicted at 5 and 3 ppm,
because Higher used the model's middle estimate x m70 (~x97) >= 70 ppm).

> **Update, Dec 17 2026 evening: the shipping red line is now 3 ppm** (red if the worst room's middle estimate x kg/h x 3 >= 9 ppm, or closer than 0.9144 m; green unchanged; model 3.0 unchanged). The tables in this file use the earlier 9 ppm red line (k = 1). Numbers for k = 3 are in `model/validation/red_sooner/k_table.md`: at 1 kg/h on hidden houses, >= 70 ppm spots shown yellow drop from 2.8 % to 0.7 % (never-seen townhouses: 3.1 % to 0.6 %), while < 9 ppm spots shown red rise from 3.5 % to 13.4 % (townhouses: 18.7 % to 30.0 %). At the app's 3 kg/h default: 4.2 % to 1.1 % yellow-dangerous, 5 % to 20 % low spots red. Still 0 green on >= 70 ppm spots.

## The rule (app: CoreMLPredictor.spotLevel, SafetyRules.highRiskPPM)
- RED "High risk": generator < 0.9144 m (3 ft exactly) from the outline, OR the worst room's middle estimate >= 9 ppm (EPA 8-hour NAAQS).
  Note: the held-out table below was computed with a red distance of 0.9 m, not 0.9144 m. That only changes spots between
  0.9 and 0.9144 m (985 of 190,204 spots, all versions); the table at 0.9144 m is printed by the script, see "Script" below.
- GREEN "Lower risk": unchanged validated rule: >= 6.1 m (20 ft), worst x m9 < 9 ppm, range policy, wind <= 10 m/s, an opening leads outside.
- YELLOW "Warning": everything else.
m70 no longer decides anything. Enum cases/raw values unchanged (.higher/.cantTell/.lower); labels via RiskLevel.label.
History records saved before this (ruleVersion nil) are re-read by the same three levels from their stored ppm.

## Held-out test (predictions/v4_spots.parquet, rooms as CONTAM has them, 50,000 spots, upper truth, with range policy)
| truth (worst room) | 1 kg/h NEW red / yellow / green | 1 kg/h OLD Higher | 0.15 kg/h NEW red / yellow / green | 0.15 kg/h OLD Higher |
|---|---|---|---|---|
| < 9 ppm | 3.2 % / 79.5 % / 17.3 % | 40.9 % | 2.4 % / 82.2 % / 15.4 % | 17.8 % |
| 9-70 ppm | 52.6 % / 47.4 % / 0.01 % (1 spot) | 96.7 % | 61.3 % / 38.7 % / 0 | 95.7 % |
| >= 70 ppm | 97.2 % / 2.8 % / 0 | 99.9 % | 91.7 % / 8.3 % / 0 | 99.4 % |
Share of all spots at 1 kg/h: red 34 %, yellow 57 %, green 10 % (old: Higher 67 %). Green within 20 ft: 0.
Every merged version (190,204 spots, central truth): >= 70 ppm 98 % red, 2 % yellow, 0 green.
Also checked red at 35 ppm (>= 70 caught 82-84 %) and 70 ppm (62-65 %); 9 ppm kept (eric's pick, best catch rate, few false reds).
(The 35 and 70 ppm red-line checks are not in the script; they are from the original inline run.)
Script: scripts/three_level_eval.py (`/home/user/pv/bin/python -I scripts/three_level_eval.py`), re-run Dec 17 2026: it
reproduces every number in the table above at d < 0.9 m (red = (d < 0.9) | (p_outer*g >= 9), green = ans_policy_<g> == LOWER).
(Originally computed inline in the app thread; the script replaces that.)
At the app's exact 3 ft line (d < 0.9144 m) the only changes are in the red/yellow split, green is identical:
| truth (worst room) | 1 kg/h red / yellow / green at 0.9144 m | 0.15 kg/h red / yellow / green at 0.9144 m |
|---|---|---|
| < 9 ppm | 3.5 % / 79.2 % / 17.3 % | 2.8 % / 81.9 % / 15.4 % |
| 9-70 ppm | 52.9 % / 47.1 % / 0.01 % (1 spot) | 61.6 % / 38.4 % / 0 |
| >= 70 ppm | 97.2 % / 2.8 % / 0 | 92.1 % / 7.9 % / 0 |
Share of all spots at 1 kg/h: red 34.0 %, yellow 56.5 %, green 9.5 %. Every merged version, central truth: >= 70 ppm 97.6 % red, 0 green.
The independent blind rebuild (revalidation_dec17/README.md) got 97.19 / 2.81 / 0 for >= 70 ppm at 0.9144 m.

Not modelled in this table (green only gets stricter in the app): "an opening leads outside", "every opening confirmed",
and (from Dec 17) green only on a fresh live NWS forecast, with the yard map taking the worst forecast hour.
