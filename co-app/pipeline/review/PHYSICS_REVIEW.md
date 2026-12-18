# GenSpot physics red-team review

Reviewed: `pipeline/plume.py`, `prj_tools.py`, `run_contam.py`, `sweep.py`, `tune_plume.py`, `check_sweep.py`, `validation/tn1637_*`, and `data/sweep/sweep_001` plus the x0.5 and x2 robustness sweeps. Reviewed 15 Dec 2026.
No pipeline file was edited. Everything in this folder (`pipeline/review/`) is new: the experiment scripts, a patched plume (`plume_patched.py`, `plume_patched.diff`), a second NIST benchmark (`tn1666_bench.py`), a joint-fit tool (`tune_joint.py`) and their outputs.

## Summary

- **The CONTAM half of the pipeline is sound.** Mass balance closes exactly, results scale exactly with emission rate, and the time step does not matter. The script-supplied wind pressures match ContamX's own within 0-10 %. Fans and the furnace blower are really off, and the geometry mapping is consistent. Details are in section 3.
- **The outdoor plume half has two real bugs and one big validation gap.**
  1. **Bug A:** the "windward build-up" multiplier (×16) is applied to walls that are upwind of the generator.
  2. **Bug B:** the "pool" term spreads CO upwind against any wind.
  3. **Validation gap:** the plume was tuned only to TN 1637, a one-story house with isothermal RANS CFD and no hot exhaust. Against NIST's own follow-up study TN 1666 (two-story house, FDS LES, hot 288 °C exhaust jet), the pipeline is **15-40× too low at 9-11 m in 5-10 m/s wind**. That is the regime where the app would tell a user that a spot is low-risk.
- **Two modelling assumptions in the sweep bias results.** First, indoor air is fixed at 20 °C during a power outage while outdoor air goes up to 35 °C. On a hot day this forces a reverse stack effect and cut indoor CO by about 3× in our test. Second, house DH-B_(1) has a leakage typo (ACH50 ≈ 80-140).
- **The sweeps need to be re-run** for Bugs A and B, the indoor-temperature fix and the DH-B_(1) fix (findings 2, 3, 4 and 5). The plume fixes change 441 of the 1000 cases by more than 2×.

Wording to correct before judging: **TN 1637 did not use FDS.** It used CFD0, an isothermal RANS code that ignores exhaust heat and jet speed. FDS was used in TN 1666. The README and the pitch should say "tuned to NIST TN 1637 (CFD0 RANS CFD + CONTAM)".

---

## 1. Ranked findings

Severity: **BUG** = code does something physically wrong. **QA** = questionable assumption that changes results. **FINE** = checked and OK.

| # | Severity | Finding | Re-run sweeps? |
|---|---|---|---|
| 1 | QA (HIGH, safety-relevant) | Far-field decay contradicts NIST TN 1637's successor TN 1666 by 15-40× | Yes, or add an uncertainty band (see fix) |
| 2 | BUG (HIGH) | Windward build-up applied to openings upwind of the generator | Yes |
| 3 | BUG / QA (MEDIUM) | Isotropic "pool" term puts CO upwind against the wind | Yes (same run as #2) |
| 4 | QA (HIGH) | Indoor fixed at 20 °C in an outage while outdoor is -10 to 35 °C | Yes |
| 5 | Data error (HIGH for 1/6 of data) | DH-B_(1) wall leakage about 30× too high (ACH50 ≈ 78-139) | Yes (that house) |
| 6 | QA (MEDIUM) | Exhaust direction has almost no effect; TN 1666 says pointing it away cuts indoor CO by 83-97 % | Optional |
| 7 | QA (MEDIUM, conservative) | Oblique wind (30°) overpredicted 14-123× vs TN 1637; excluded from the fit | No; state it |
| 8 | Expected (LOW) | TN 1637 warm-day (+10 °C) case 36× high: a house-leakage difference, not a code bug | No |
| 9 | LOW | Target labelling issues in `tune_plume.TARGETS` (7.6 m Fig 8 cases; "≈1" downwind cases) | No |
| 10 | LOW | Density / ppm conversion ignores outdoor temperature (+13 % at -10 °C, -3 % at 35 °C) | Optional (can rescale) |
| 11 | QA (LOW-MED) | Fixed 8 h, steady wind, all interior doors open, pool + plume double-counts the source | No; state it |
| 12 | FINE | Mass balance, linearity, time step, wind pressures, fans off, geometry, indoor ≤ outdoor, distance/wind trends | No |

### Finding 1: the far field is not validated, and NIST's FDS study disagrees by 15-40× (QA, HIGH)

**Evidence.** `tn1666_bench.py` is an out-of-sample check that is not used in any fit. It places a generator straight out from a 0.31 m² first-floor window of our two-story houses, with the wind perpendicular, ΔT = 0, 1 kg/h and 8 h. It then compares with TN 1666 Fig. 8. The NIST bars were read off the figure (±10 %); S27, S31, S32 and S35 are exact values from the text. Our houses are not NIST's DH-10, so only order of magnitude is meaningful. The result is:

| TN 1666 case | NIST max indoor (mg/m³) | ours, DH-B_(2) | ours, DH-C_(1) |
|---|---|---|---|
| S2 toward, 4.6 m, 1 m/s | 468 | 188 (×0.40) | 97 (×0.21) |
| S6 toward, 4.6 m, 5 m/s | 1310 | 71 (×0.05) | 37 (×0.03) |
| S7 toward, 9.1 m, 5 m/s | 141 | 5.5 (×0.04) | 3.8 (×0.03) |
| S8 toward, 10.7 m, 5 m/s | 117 | 3.4 (×0.03) | 2.6 (×0.02) |
| S11 toward, 9.1 m, 10 m/s | 46 | 3.1 (×0.07) | 2.2 (×0.05) |
| S31 away, 9.1 m, 5 m/s | 107 (text) | 4.0 (×0.04) | 2.8 (×0.03) |
| S32 away, 10.7 m, 5 m/s | 84 (text) | 2.6 (×0.03) | 2.0 (×0.02) |
| S25 away, 1.8 m, 1 m/s | 110 | 503 (×4.6) | 473 (×4.3) |
| S3 toward, 9.1 m, 1 m/s | 13 | 15.6 (×1.2) | 10.6 (×0.8) |

Overall rms log error is 2.03 (DH-B_(2)) and 2.17 (DH-C_(1)), typical factor 8. At 9.1-10.7 m the mean ratio is ×0.17 and ×0.13. In TN 1637 (rms 0.24) the pipeline looks good only because that is the study it was tuned to.

**Why.** There are three reasons.
- `sigz_a` and `k_pool` ended on their bounds in the TN 1637 fit. The Gaussian plume is spread over about 5 m vertically by 9 m out, about 5-10× more than neutral-atmosphere dispersion. The model is therefore effectively a 1/r near-field term that switches off steeply (`ww_pow` = 4) outside about 0.45 Rlw.
- TN 1637's CFD0 was isothermal RANS. TN 1666 found that the hot exhaust jet together with 5 m/s wind "pushes the CO plume down" onto a two-story house, and that 9-11 m was not far enough in that case.
- The pipeline cannot represent either effect.

**Is it fixable by refitting?** Not with this formula. `tune_joint.py` adds TN 1666 to the loss with four switchable extras in `plume_patched.py`: Briggs buoyant plume rise, an uncapped exhaust jet and fatter tails. The best joint fit gave TN 1637 rms 0.85 and TN 1666 rms 1.20 (`out/joint_fit.json`). A fit weighted toward TN 1666 gave TN 1637 1.16 and TN 1666 0.90 (`out66/joint_fit.json`). Both pushed constants to their bounds. The two NIST studies are mutually inconsistent for a smooth formula, so model-form uncertainty is about 10× in this regime. The x0.5 and x2 robustness sweeps do **not** capture this: they move the 7-14 m median only from 1.5 to 2.2-2.3 ppm.

**Sweep-level effect.** Running the TN 1666-weighted variant through the whole sweep (`sweep/tn1666variant.parquet`) changes the 7-14 m band only modestly: p90 goes from 5.4 to 9.4 ppm per kg/h, and the fraction of cases above 35 ppm goes from 19 % to 18 %. The disagreement is concentrated in the **aligned worst case**: generator directly upwind of an open window, with the wind square to that wall. That is exactly the case a user standing outside a window will ask about.

**Proposed fix (choose one; the first two are minimal):**
1. Do not let the app present any distance up to about 11 m (the furthest NIST modelled) as low-risk when the wind blows from the generator toward the house at 3-7 m/s. Show the TN 1666 number as the reference case.
2. Train the surrogate on two plume variants and report the higher value: the current TN 1637 fit with fixes A and B, plus the TN 1666-weighted variant. Alternatively, report "central (TN 1637) / upper (TN 1666)". Both can be run with `sweep_patched.py` (set `PLUME_PARAMS` to the `out66/joint_fit.json` params).
3. Long-term: replace the plume with a building-wake dispersion model, such as the ASHRAE Handbook Ch. 45 "Building air intake and exhaust design" dilution equations or a stagnation-zone model, and validate it against measured data (section 4).

### Finding 2: windward build-up is applied to walls upwind of the generator (BUG, HIGH)

**Code:** `plume.py`, `co_at_openings`, step 4b. `c *= 1 + wall_gain * into_wall**2 * ww_decay` runs for every opening on a windward wall. `ww_decay` depends only on the generator's distance from the house outline, not on whether the plume is blown toward that wall. When the generator is **downwind** of the house, the **upwind** wall still gets ×(1 + 15.26 × decay) applied to the 1/r pool term. That wall faces the clean incoming air, and it is where infiltration enters.

**Evidence** (`exp_misc.py`): MH-A, generator 2 m north (downwind), wind from the south at 3 m/s.

| | Outdoor CO at the upwind (south) wall openings |
|---|---|
| Original | 2.9-3.1 mg/m³ |
| Fix A | 0.21 mg/m³ |
| Fixes A + B | 0.000 mg/m³ |

The north wall, which faces the generator, is almost unchanged (107 → 105 mg/m³). The same bug produces the TN 1637 "0.9 m downwind" overprediction: 2.85 mg/m³ against NIST ≈ 0-1.

**Fix A** (in `plume_patched.py`, switch `ww_gate`): multiply the build-up by `max(0, cos θ)`, where θ is the angle between the wind direction and the source→opening direction. TN 1637 upwind cases are unchanged (θ = 0).

**Sweep impact** (`cmp_sweep.py`, same 1000 cases): Fix A alone changes 199 cases by more than 2×. Forty cases move from above 35 ppm/(kg/h) to below; none move upward. The current data therefore **overpredicts** for side and downwind placements.

### Finding 3: the "pool" term diffuses CO upwind against the wind (BUG/QA, MEDIUM)

`c_pool = q / (2π k r)` is isotropic. With wind, it gives the same CO 3 m upwind as 3 m downwind. Two consequences follow:
- It does not conserve mass: the flux through a downwind plane diverges logarithmically.
- It feeds Bug A.

**Fix B** (`adv` switch): multiply by `exp(-u (r_h - x) / (2k))`. Here r_h is the horizontal distance from the source to the opening and x is its downwind part. This turns the term into the exact steady advection-diffusion solution for a point source, a textbook result: it equals the old term straight downwind and decays upwind over 2k/u ≈ 3 m. Vertical offset is deliberately ignored because vertical mixing near walls is fast. A first version that included it lowered the 0.9 m TN 1637 cases by 20-35 %.

**Before/after on TN 1637** (`before_after_tn1637_tn1666.csv`, same fitted constants):

| TN 1637 case | NIST | Original | Fixes A + B |
|---|---|---|---|
| S1 0.9 m upwind (toward) | 142 | 137.4 | 137.1 |
| S5 4.6 m upwind | 21 | 25.7 | 25.6 |
| Fig 8 0.9 m, 1 m/s | 695 | 578 | 577 |
| Fig 8 0.9 m, 1 m/s, ΔT -20 | 715 | 556 | 497 |
| Fig 8 7.6 m, 10 m/s | 3 | 2.97 | 3.0 |
| Fig 7 0.9 m downwind | ≈0-1 | 2.85 | 0.0 |
| Fig 7 4.6 m downwind | ≈0-1 | 0.45 | 0.0 |
| Fig 8 0.9 m, 1 m/s, 30° wind (not fitted) | 3 | 427 | 369 |
| **rms log error (fitted cases)** | | **0.243** | **0.283** |

The rms rises only because the two downwind targets were entered as "1" while ours is now about 0. In the figure NIST's red bars are also about 0 (finding 9), so the agreement is really no worse. TN 1666 rms is unchanged (2.10).

**Sweep impact of A + B:** 441 of 1000 cases change by more than 2×, and 51 drop below 35 ppm/(kg/h). By generator position relative to the wind, the median ratio is:

| Generator position | Median ratio (new/old) | p10-p90 |
|---|---|---|
| Downwind of house | 0.90 | 0.01-0.97 |
| Beside house | 0.34 | 0.01-0.96 |
| Upwind of house | 0.78 | 0.36-0.96 |

**Re-run** `sweep_001` and the robustness sweeps with the patched plume. After that, re-running `tune_plume.py` is recommended; the upwind constants should barely move.

### Finding 4: indoor temperature fixed at 20 °C during a power outage (QA, HIGH)

`prj_tools.write_run_file` sets every zone, including attic, crawlspace and garage, to 293.15 K. The sweep samples outdoor -10 to 35 °C. With no power there is no air conditioning, so a 35 °C day with a 20 °C house cannot happen. The 15 K inversion drives a reverse stack effect that pushes air **out** of low openings and windows.

**Evidence** (`exp_misc.py`; DH-A_(1), generator 2 m, 1 m/s, 0.2 m² window):

| Outdoor | Indoor | Peak CO | ACH |
|---|---|---|---|
| 35 °C | 20 °C (current) | **23 ppm** | 0.35 |
| 35 °C | 35 °C | **70 ppm** | 0.04 |
| 35 °C | 38 °C | 70 ppm | 0.13 |
| -10 °C | 20 °C | 51 ppm | 0.60 |
| -10 °C | 10 °C | 52 ppm | 0.48 |
| -10 °C | 0 °C | 54 ppm | 0.32 |

About a third of the sweep has outdoor temperatures above 20 °C, and summer hurricane outages are the main real-world case.

**Fix.** Sample indoor temperature as its own input. For example, use indoor = outdoor + U(0, 4) K when outdoor > 20 °C (no air conditioning, some internal or solar gain). Otherwise draw indoor from U(max(outdoor + 3, 10), 22) °C (a gas furnace may or may not run on the generator). Also set attic and crawlspace to outdoor temperature. Then add `indoor_c` to the surrogate inputs; the app can default it and let the user override. **Re-run sweeps.**

### Finding 5: DH-B_(1) leakage is about 30× too high (data error, HIGH for that house)

`ach50.py` computes envelope leakage from the PRJ element coefficients (direct to outdoors / including ceiling, floor and garage leaks):

| House | ACH50 (direct) | ACH50 (incl. ceiling/floor/garage) |
|---|---|---|
| DH-A_(1) | 3.1 | 8.1 |
| DH-A_(2) | 2.0 | 6.2 |
| **DH-B_(1)** | **78** | **139** |
| DH-B_(2) | 1.9 | 3.6 |
| DH-C_(1) | 1.6 | 2.6 |
| MH-A_(1) | 3.1 | 8.7 |

DH-B_(1)'s exterior-wall ELA is 0.00468 m²/m² against 0.00012-0.00026 for the others. NIST TN 2329 (the 2025 report documenting these dwellings) gives normalized leakage of 0.35-0.53 for homes built in 2000 or later, which is consistent with the other five houses (roughly ACH50 3-9). Nothing in real housing reaches ACH50 ≈ 100. This house is one sixth of the training data, and its median natural ACH is 6.5 against 0.25-0.58 for the rest.

**Fix.** In the run copy, scale DH-B_(1)'s `extwall` element (and the garage-wall element if it scales with it) by 1/30. That gives an ELA of about 0.000156 m²/m² and ACH50 of about 2.6 direct. Alternatively, drop the house. The house file itself should not be edited, so apply the change in `write_run_file` or via `leak_factor` = 0.033 for that house only. **Re-run that house's cases.**

### Finding 6: exhaust direction is almost ignored (QA, MEDIUM)

TN 1637 is isothermal and found 142 (toward) against 134 (away) mg/m³. Our model is slightly reversed: away 170 > toward 137. The cause is that the virtual-source shift is capped at half the distance to the house and lowers the plume relative to the window.

TN 1666, with a real hot 7 m/s jet, found that pointing the exhaust away cut the envelope maximum to 17 % and indoor CO to 3 % in the best cases. At 1.8 m, ours is 4-5× too high for "away". The sweep median is only 1.4× different between toward and away.

**Proposed fix.** The patch adds an uncapped "away" jet (`jet_cap_away` = 0) and Briggs plume rise Δh = 1.6 F^(1/3) x^(2/3) / u (`buoy_f13`). For a 5 kW generator, F^(1/3) is about 0.35, from about 0.009 m³/s of exhaust at 288 °C. Both are off by default because they only help when refitted (finding 1). At minimum, the app should not tell users that exhaust direction does not matter; NIST's own recommendation is to point it away.

### Finding 7: wind 30° off the window is overpredicted 14-123× (QA, MEDIUM, conservative)

These three TN 1637 cases are weighted 0. NIST reports a sharp drop for oblique wind even though envelope CO was highest at 210°. The smooth formula (cos² angle) cannot reproduce that. Fixes A + B reduce ours a little (427 → 369 mg/m³).

Most real wind is oblique, so in those cases the model is probably **conservative** (too high). Accuracy claims should be limited to "wind roughly square to the wall". Do not treat this as fixable by tuning.

### Finding 8: warm-day (+10 °C) case 36× high (expected, LOW)

In TN 1637 the window reversed to outflow. In ours it carries two-way flow (in 92, out 50 m³/h). Switching the window to a one-way orifice still gives 467 mg/m³ (`exp_misc.py`). So this is MH-A's leak layout and neutral-plane height, not a code error. It does show how sensitive window flow direction is to ΔT, which is why finding 4 matters.

### Finding 9: labels in `tune_plume.TARGETS` (LOW)

- **The 7.6 m Fig 8 cases are ambiguous.** TN 1637 Table 1 lists the 7.6 m environmental runs (S7-9, S16-18, S25-27, S34-36) as the "best" baseline: generator **downwind**, 0.05 m² window. The Fig 8 header says "Perp(180°)". The pipeline models them as upwind with 0.31 m². Ours under each reading (`exp_76.py`):

  | Case | Upwind, 0.31 m² | Downwind, 0.05 m² | NIST |
  |---|---|---|---|
  | 7.6 m, 1 m/s | 14.9 | 0.34 | 12 |
  | 7.6 m, 10 m/s | 2.97 | 0.07 | 3 |

  The upwind reading matches the bar heights better, but this should be stated as an assumption.
- **The "Fig7 downwind ≈ 1 mg/m³" targets are closer to 0.** The visible bars are the 0.75 % baseline COHb, not CO.
- All other targets checked against the TN 1637 text and figures are correct (142, 134, 21, 129, 19, 3, 695, 715, 15, 75, 85, 89, 20, 12, 3).

### Finding 10: unit conversion (LOW)

Units are right: mg/m³ → kg/kg via 1e-6/ρ, `setEnvelopeMF` takes kg/kg, and the mass balance closes. Two details are off:
- ρ is fixed at 1.2041 regardless of outdoor temperature.
- ppm uses 1.145 mg/m³ (25 °C) while zones are at 20 °C (1.165).

Since ppm is a mole fraction, it is conserved: ppm = mass fraction × (28.96/28.01) × 10⁶. The pipeline's indoor ppm is **+13 % at -10 °C** (conservative), **+1.7 % at 20 °C** and **-3 % at 35 °C**. Test E6 found -10.2 % at -10 °C when only ρ was corrected.

Fix in `run_contam.py`:
```python
rho_out = 101325.0 / (287.055 * t_amb)
cxl.setEnvelopeMF(pth.envIndex, 0, c * 1e-6 / rho_out)
...
series[z.name].append(mf * (28.96 / 28.01) * 1e6)       # ppm = mole fraction
```
No re-run is strictly needed; this can be applied as a rescale.

### Finding 11: other assumptions to state (QA, LOW-MEDIUM)

- **8 h horizon.** The peak is the 8 h value, and tight houses are not at steady state by then. DH-C_(1) at 1 m/s rose from 158 ppm at 8 h to 330 ppm at 24 h (×2.1). DH-A_(1): ×1.13. MH-A_(1): ×1.02 (`exp_24h.py`). Overnight runs with refuelling can exceed the 8 h value.
- **Steady wind for 8 h.** Real wind meanders, which spreads the plume. Perpendicular-wind cases are a fixed-direction worst case.
- **All interior doors open in all six houses** (`doors.py`). Closed bedroom doors would change room-to-room results.
- **Plume plus pool counts the source twice.** Each term carries the full emission, so far downwind the model has up to 2× the emitted mass flux. The fit absorbs this.
- **Emission rate.** 1 kg/h is NIST's "5 kW near full load" value. TN 1781 measured about 0.5 kg/h near ambient O₂ for unmodified carbureted units, and low-CO (UL 2201 / EFI + catalyst) units are much lower. Linear scaling handles this, so the app just needs a sensible kg/h per generator class.

### Finding 12: checked and fine

| Check | Result | Script |
|---|---|---|
| Time step 5 min vs 1 min | Peak changes 0.19 %, 8 h mean 0.08 % | `exp1.py` (E1) |
| Mass balance (whole house, integrated) | in - out - stored = 0.000 % of in (35.16 g in, 23.98 g out, 11.18 g stored) | `exp1.py` (E3) |
| Linearity in emission | q = 2 / q = 1 peak ratio = 2.000000 | `exp1.py` (E2) |
| Script wind pressures vs ContamX native | ACH ratio 0.91-1.00 across 3 houses, 3 winds, with and without window (lowest with an open window and oblique wind) | `exp4b.py` |
| HVAC/fans off | Every scheduled path in all 6 houses is a simple-AHS path, and their flows are zeroed | `doors.py` + manual check |
| Geometry (sketch y-sign vs wall azimuth) | All wall openings point outward from the house centre; the only exceptions are roof/attic placeholders with azimuth 0 | inline check |
| Indoor ≤ highest outdoor value at any opening | 0 violations in 3 × 1000 cases | `check_sweep.py` |
| CO falls with distance and wind (sweep medians) | Yes, monotone | `check_sweep.py` |
| Gaussian plume formula | Correct ground-reflected form with consistent units (mg/s, m/s, m → mg/m³) | — |
| Leeward cavity (Rlw = BS^0.67 BL^0.33) | Matches ASHRAE / TN 1637 eq. 3; Fig 6 back-wall checks ×0.42, ×0.63, ×4.5 | — |
| Natural ACH of the 5 non-typo houses | 0.25-0.58, consistent with ACH50 ≈ 3-9 and NIST TN 2329 values for homes built 2000 or later | `ach50.py` |
| Initial conditions | 0 everywhere | — |

---

## 2. Files in this folder

| File | What |
|---|---|
| `plume_patched.py` / `plume_patched.diff` | Drop-in plume with fixes A (`ww_gate`) and B (`adv`) on by default, plus optional `buoy_f13` (Briggs rise) and `jet_cap_away`. With `{"adv":0,"ww_gate":0}` it reproduces `sweep_001` exactly (verified: all 1000 ratios = 1.000). |
| `before_after_tn1637_tn1666.csv` | Every TN 1637 and TN 1666 case for 4 configurations: original, fixes A+B, joint refit, TN 1666-weighted refit. |
| `tn1666_bench.py` | Out-of-sample check against TN 1666 Fig. 8 (2 houses × 24 cases). Run: `python tn1666_bench.py [plume.py path]`. |
| `tune_joint.py` | Scores or refits `plume_patched.py` against both NIST studies; writes only to `--out`. `out/` and `out66/` hold the two refits plus logs. |
| `sweep_patched.py`, `cmp_sweep.py` | Re-run the same 1000 sweep cases with the patched plume (output in `review/sweep/`, never `data/sweep/`) and compare case by case. `sweep/fixAB.parquet` and `sweep/tn1666variant.parquet` are included. |
| `exp_lib.py`, `exp1.py`, `exp4b.py`, `exp_misc.py`, `exp_24h.py`, `exp_76.py`, `ach50.py`, `doors.py`, `houses_info.py` | The experiments quoted above. |

To adopt fixes A + B, replace `pipeline/plume.py` with `plume_patched.py` (after the other sweeps finish), re-run `tune_plume.py`, then re-run `sweep.py` for `sweep_001` and the x0.5 and x2 sets. Apply findings 4 and 5 in the same re-run.

## 3. What the student can honestly say to judges

> "The indoor half of our physics is NIST's own CONTAM program running NIST's own house models. We checked that it conserves CO mass exactly and that the results don't depend on the time step. The outdoor half is a simple plume formula we tuned to one NIST computer-simulation study (TN 1637, a one-story house). It matches that study within about a factor of 1.3. However, NIST's follow-up study (TN 1666) on a two-story house, which included the hot exhaust, found much more CO at 9-11 m in moderate wind than our formula predicts, up to 30 times more. So our far-distance predictions are the least certain part of the app, and we don't use them to call any distance risk-free. Neither NIST study was checked against real outdoor measurements. Our numbers are model estimates for a 1 kg/h generator in steady wind over 8 hours, not measurements. A CO alarm inside the house is still essential."

Shorter version: *"Accurate to about ×1.3 against the NIST simulation we tuned to, but up to ×30 uncertain at 9-11 m compared with NIST's later study. We treat far distances as uncertain, not as free of risk."*

## 4. External checks (real measurements)

- **No published field measurements of outdoor-generator CO versus distance at a house were found.** TN 1666 itself says "lack of experimental data" and recommends experiments. That gap is worth stating.
- **NIST TN 2049 (2019)** and **TN 2200** (Emmerich, Zimmerman et al.) contain **measured** indoor CO in the NIST test house with the generator **outside the garage at the open bay door**, exhaust into the garage. Peak house CO was 15-58 ppm for standard units and below 5 ppm for UL 2201 low-CO units, with emission rates measured in the same program. Replicating one of these tests in CONTAM would independently check the CONTAM half and the near-field (distance ≈ 0) limit.
- **NIST TN 1781 (2013)** gives measured generator CO emission rates: about 0.5 kg/h near ambient O₂ for unmodified carbureted units, rising to about 4 kg/h at low O₂. This is a check on the kg/h the app assumes, not on the plume.
- **Cheap DIY check:** a calibrated CO data logger at a window, with the generator at 2, 5 and 10 m on a steady-wind day. Do it only with adult supervision, outdoors, with nobody inside the house. Even 3-4 points would make the far-field claim testable.

## 5. Sources

- [NIST TN 1637](https://nvlpubs.nist.gov/nistpubs/Legacy/TN/nbstechnicalnote1637.pdf): Wang & Emmerich 2009 (CFD0 + CONTAM, one-story MH; Table 1, Figs 7-8)
- [NIST TN 1666](https://tsapps.nist.gov/publication/get_pdf.cfm?pub_id=905887): Wang, Emmerich & Powell 2010, Phase II (FDS, two-story, hot exhaust; Fig. 8) ([landing page](https://www.nist.gov/node/614101))
- [NIST TN 1781](https://nvlpubs.nist.gov/nistpubs/TechnicalNotes/NIST.TN.1781.pdf): Emmerich, Persily & Wang 2013 (measured emission rates, attached-garage tests)
- [NIST TN 2049](https://nvlpubs.nist.gov/nistpubs/TechnicalNotes/NIST.TN.2049.pdf) and [NIST TN 2200](https://nvlpubs.nist.gov/nistpubs/TechnicalNotes/NIST.TN.2200.pdf): measured test-house CO, including generator outside the garage
- [NIST TN 2329](https://nvlpubs.nist.gov/nistpubs/TechnicalNotes/NIST.TN.2329.pdf): Lima, Persily & Emmerich 2025, "A Collection of Dwellings to Represent the U.S. Housing Stock" (normalized leakage Table 21) ([landing page](https://www.nist.gov/node/1874251))
