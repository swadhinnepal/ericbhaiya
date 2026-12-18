## For the app thread: exactly what CoreMLPredictor must do

The numbers come from `decision_json` inside the `.mlmodel` (also `feature_order.json` → `decision`).

```swift
/// One generator spot -> the app's answer. Mirrors app_decision() in model/calibrate.py.
/// worstPPM: highest room peak from the DECISION model for this generator size
///           (ppm = (10^output - 0.05) * kgPerHour), no multiplier applied yet.
/// distanceToOutline: metres from the generator to the building outline INCLUDING the garage
///           (the distance the model was trained and tested with, not nearest-opening distance).
static func spotLevel(worstPPM: Double, distanceToOutline: Double, windSpeed: Double,
                      m70: Double, m9: Double, featuresInRange: Bool) -> RiskLevel {
    guard worstPPM.isFinite, featuresInRange,
          distanceToOutline >= SafetyRules.minDistanceMeters,      // 0.9 m
          windSpeed <= SafetyRules.maxWind else { return .cantTell }
    if worstPPM * m70 >= SafetyRules.higherPPM { return .higher }    // 70 ppm
    if distanceToOutline >= SafetyRules.cpscFloorMeters,             // 6.1 m = 20 ft
       worstPPM * m9 < SafetyRules.lowerPPM { return .lower }        // 9 ppm
    return .cantTell
}
```

* No per-room multiplier and no "9 ppm within 20 ft = higher" step for the spot answer (those made 85 % of spots "higher").
* For a generator size that is not exactly 1 or 0.15 kg/h, use the largest m70 and the largest m9 in the table.
* Per-room numbers on screen come from the CENTRAL model (`GenSpotCO.mlmodel`) without any multiplier; say "estimate".
* "Lower" text must still say "lower predicted CO, not safe; run a CO alarm".
