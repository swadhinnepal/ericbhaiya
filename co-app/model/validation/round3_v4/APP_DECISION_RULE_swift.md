## For the app thread: what CoreMLPredictor must do (round 3, model 3.0 trained on rooms_v4)

Read every number from the `.mlmodel` metadata (the same numbers are in `model/feature_order.json`). Do not
hard-code them. The keys are:

* `decision_json`: rule, m70, m9
* `feature_ranges_json`: {feature: [min, max]}
* `range_policy_json` (new): {feature: [blockLowerBelow, blockLowerAbove]}
* `range_tolerance_fraction` (new): "0.0001"

Shipped margins:

| Generator | m70 | m9 |
|---|---|---|
| 1 kg/h | x96.67 | x67.774 |
| 0.15 kg/h | x55.063 | x132.271 |

For any other generator size, use the largest m70 (x96.67) and the largest m9 (x132.271).

### What changed since round 2

1. **Out of range blocks only LOWER, and only on the side that matters.** For each feature,
   `range_policy_json` says whether a value below `min` and/or above `max` blocks a LOWER answer. On the
   other side, use the model as is. Trees are flat outside the range, and there CONTAM's CO goes down or
   stays the same, so the model over-predicts. Out of range never blocks HIGHER. The evidence is in
   `validation/round3_v4/range_probes.md`.
2. **Tolerance.** A value counts as out of range only if it is beyond the range by more than a small margin:
   `x < min - tol` or `x > max + tol`, where `tol = range_tolerance_fraction * (max - min)`. This stops float
   noise at a design bound from blocking. Two real examples:
   * In round 2 the demo house had `f_room_wind_into_wall = 1.0` exactly, above the v3 maximum of
     0.99999999995. That single value blocked every LOWER.
   * The parity cases use `f_leak_factor = 2.0`, against a training max of 1.9999956.
3. **< 0.9 m from the outline = HIGHER** (already the app's rule; `app_decision()` in Python now does the same).
4. The model now covers:
   * 1-15 rooms, including scan merges down to one room
   * houses down to about 67 m3 of volume and 17 m of outside wall
   * wind 0-10 m/s, including exactly 0. `FeatureBuilder.minTrainedWind` can go or stay: CONTAM gives the
     same CO at 0 and 0.1 m/s.
   * 0-6 open windows and doors

```swift
/// One generator spot -> the app's answer. Mirrors app_decision() in model/calibrate.py plus the range policy.
/// worstPPM: highest room peak from the model for this generator size
///           (ppm = (10^output - 0.05) * kgPerHour), no multiplier applied yet.
/// distanceToOutline: metres from the generator to the building outline INCLUDING the garage.
/// rows: the 30 features of every room, in feature_order, BEFORE clamping (the check needs the raw values).
static func spotLevel(worstPPM: Double, distanceToOutline: Double, windSpeed: Double,
                      m70: Double, m9: Double, rows: [[Double]],
                      ranges: [(min: Double, max: Double)],
                      policy: [(blockBelow: Bool, blockAbove: Bool)],
                      tolFraction: Double) -> RiskLevel {
    if distanceToOutline < SafetyRules.minDistanceMeters { return .higher }   // 0.9 m: too close, by rule
    guard worstPPM.isFinite else { return .cantTell }
    if worstPPM * m70 >= SafetyRules.higherPPM { return .higher }            // 70 ppm, in or out of range
    guard windSpeed <= SafetyRules.maxWind else { return .cantTell }           // 10 m/s: separate rule, kept
    for row in rows {                                                          // range policy: blocks Lower only
        for j in 0..<row.count {
            let tol = tolFraction * (ranges[j].max - ranges[j].min)
            if row[j] < ranges[j].min - tol && policy[j].blockBelow { return .cantTell }
            if row[j] > ranges[j].max + tol && policy[j].blockAbove { return .cantTell }
        }
    }
    if distanceToOutline >= SafetyRules.cpscFloorMeters,                       // 6.1 m = 20 ft
       worstPPM * m9 < SafetyRules.lowerPPM { return .lower }                  // 9 ppm
    return .cantTell
}
```

* Round every input to Float before predicting. Core ML runs in Float32, and the parity check is only exact
  with rounded inputs.
* Clamping inputs to [min, max] before predicting is optional: for trees it gives the same output. Always do
  the range check on the raw values.
* No per-room multiplier. Per-room numbers on screen are the model's plain prediction (an estimate), never
  multiplied.
* A "Can't tell" headline should name the reason, using the first blocking feature. Examples: "indoor colder
  than outdoor: outside what the model was trained on", "more than 6 open windows", "more rooms than any house
  the model was trained on".
* "Lower" text must still say "lower predicted CO, not safe; run a CO alarm".

### Tests

`model/parity_cases.json` has two test sets:

* `houseCases[].modelOutputs`: 64 cases, including merged versions. Each has per-room model output, ppm, and
  the full answer at 1 and 0.15 kg/h. `answer` is the full round-3 rule; `answerBeforeWindAndRangePolicy` is
  without the wind and range checks.
* `rangePolicyCases` (new): 12 logic tests. Each takes a real LOWER case and changes one thing. Expected
  answers:
  * Can't tell: indoor colder than outdoor, 8 open windows, house too big, 16 rooms, wind 12 m/s, leak 2.5.
  * LOWER: calm 0 m/s, cosines exactly +1, leak exactly 2.0, generator 25 m away, very cold outside.

  Each test lists the expected `rangePolicyBlocksLowerBy` features.

`model/parity_rows.csv` holds 3,000 feature rows with the expected raw model output, for
`coreml_parity_check.py` on a Mac (tolerance 1e-4 in log units).
