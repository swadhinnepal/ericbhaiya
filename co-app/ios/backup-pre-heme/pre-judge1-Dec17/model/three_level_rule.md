# Three-level answer (Dec 17 2026): High risk / Warning / Lower risk

eric asked for the answer to match real CO numbers (the app said "Higher risk" next to rooms predicted at 5 and 3 ppm,
because Higher used the model's middle estimate x m70 (~x97) >= 70 ppm).

## The rule (app: CoreMLPredictor.spotLevel, SafetyRules.highRiskPPM)
- RED "High risk": generator < 0.9 m (3 ft) from the outline, OR the worst room's middle estimate >= 9 ppm (EPA 8-hour NAAQS).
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
Script: inline in the app thread (pandas on v4_spots.parquet: red = (d < 0.9) | (p_outer*q >= 9), green = ans_policy == LOWER).
