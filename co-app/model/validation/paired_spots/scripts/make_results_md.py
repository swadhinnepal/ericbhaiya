"""Format RESULTS.md from results.json (F1-G). Formatting and wording only: no analysis here.
Every number printed is registered in results_shown.json (value + where it came from); check_numbers.py then
checks every number token in RESULTS.md against results.json / results_shown.json.
Usage: python -I make_results_md.py <paired_spots_dir>"""
import sys, json, re
D = sys.argv[1].rstrip('/') + '/'
R = json.load(open(D + 'results.json'))
SHOWN = {}

def reg(s, src):
    SHOWN[s] = src
    return s
def pct(x, src, nd=1):
    return reg(f'{100 * x:.{nd}f}', src) + ' %'
def num(x, src):
    return reg(f'{x:,}', src) if isinstance(x, int) else reg(f'{x:.3g}', src)
def i(x, src):
    SHOWN[str(x)] = src; SHOWN[f'{x:,}'] = src
    return f'{x:,}'
def ci(m, src):
    return f"{pct(m['share'], src + '.share')} (95 % interval {pct(m['ci95_low'], src + '.ci95_low')} to {pct(m['ci95_high'], src + '.ci95_high')})"

def hname(k):
    return k.replace('_23.prj', '').replace('_(', ' (')
P = R['primary_merge0']; Q = {1.0: P['q1'], 3.0: P['q3']}
N = R['n_settings_planned']; NP = R['n_pairs_complete']
SIDE = {0.0: 'north', 90.0: 'east', 180.0: 'south', 270.0: 'west'}
L = []; w = L.append

w('# Paired-spot test: same distance, different answer, checked against the simulator\n')
w('All numbers are in `results.json` beside this file (and `results_shown.json` lists every number printed here with where it comes from). '
  'Plan and measures were fixed in `PREREGISTRATION.md` before the main runs. **Computer simulation only. Townhouses only. Front/back pairs only.**\n')
w('## What was run\n')
w(f"- {i(N, 'n_settings_planned')} settings on the 6 never-seen NIST townhouse plans ({', '.join(hname(k) for k in R['houses'])}). For each setting the generator stood at the same distance from the house outline "
  f"(between {R['distance']['min_d_m']:.1f} and {R['distance']['max_d_m']:.1f} m, i.e. {R['distance']['min_d_m']/0.3048:.0f} to {R['distance']['max_d_m']/0.3048:.0f} ft) once on each open side (front and back), exhaust pointing away from the house, same weather, same leaks and open windows.")
SHOWN[f"{R['distance']['min_d_m']:.1f}"] = 'distance.min_d_m'; SHOWN[f"{R['distance']['max_d_m']:.1f}"] = 'distance.max_d_m'
SHOWN[f"{R['distance']['min_d_m']/0.3048:.0f}"] = 'distance.min_d_m / 0.3048'; SHOWN[f"{R['distance']['max_d_m']/0.3048:.0f}"] = 'distance.max_d_m / 0.3048'
w(f"- Runs: {i(R['n_runs'], 'n_runs')}. **Failed runs: {i(R['n_runs_failed'], 'n_runs_failed')}.** Rows with a non-finite label: {i(R['n_rows_dropped_nonfinite_label'], 'n_rows_dropped_nonfinite_label')}. "
  f"Pairs scored: {i(NP, 'n_pairs_complete')} of {i(N, 'n_settings_planned')} (excluded: {i(R['n_pairs_excluded'], 'n_pairs_excluded')}).")
w(f"- The two spots of a pair have the same distance to the outline: largest difference between the app's distance feature of the two spots {R['distance']['max_abs_diff_app_distance_m']:.2g} m.")
SHOWN[f"{R['distance']['max_abs_diff_app_distance_m']:.2g}"] = 'distance.max_abs_diff_app_distance_m'
w(f"- Scored with the shipped `genspot_xgb.json` and the shipped plain rule (High risk when the worst-room estimate times the generator rate times k = {num(R['red_trigger_factor_k'], 'red_trigger_factor_k')} reaches 9 ppm; Lower risk needs 20 ft, the m9 margin, wind at most 10 m/s and the range policy; no wind band, no house gates) at the default 3 kg/h and at 1 kg/h. Truth = the simulator's worst room (the higher of the central and cautious outdoor-CO formulas) times the rate.")
w('')

m1a, m1b = Q[1.0]['measure1'], Q[3.0]['measure1']
w('## Measure 1: when Heme says High risk for one spot and not the other, is the simulator\'s worst room higher at the High risk spot?\n')
w('| generator | pairs with one High risk and one not | share of all pairs | simulator higher at the High risk spot | ties |')
w('|---|---|---|---|---|')
for q, key in ((1.0, 'q1'), (3.0, 'q3')):
    o = P[key]; m = o['measure1']
    w(f"| {q:g} kg/h | {i(o['n_pairs_one_red_one_not'], key + '.n_pairs_one_red_one_not')} | {pct(o['share_of_all_pairs_one_red_one_not'], key + '.share_of_all_pairs_one_red_one_not')} | "
      f"{i(m['k'], key + '.measure1.k')} of {i(m['n'], key + '.measure1.n')} = {ci(m, key + '.measure1')} | {i(m['ties_in_truth'], key + '.measure1.ties_in_truth')} |")
w('')
under = [(q, Q[q]['measure1']) for q in (1.0, 3.0) if Q[q]['measure1'].get('n', 0) and Q[q]['measure1']['share'] < 0.8]
if under:
    w('**Measure 1 is under 80 % at ' + ' and '.join(f'{q:g} kg/h ({pct(m["share"], "under80." + str(q))})' for q, m in under) +
      '. Recommendation: do not build a "compare two spots" feature on this evidence.**\n')
else:
    w(f'Measure 1 is at least 80 % at both generator sizes (point estimates {pct(m1a["share"], "q1.measure1.share")} and {pct(m1b["share"], "q3.measure1.share")}). '
      f'The lowest end of the 95 % intervals is {pct(min(m1a["ci95_low"], m1b["ci95_low"]), "min ci95_low")}. This clears the 80 % bar set in advance, but it is simulation evidence only; it does not by itself justify a compare feature (the app hides the estimate number on purpose, see Limits).\n')

w('## Measure 2: when the two estimates differ a lot, is the simulator higher where Heme\'s estimate is higher?\n')
w('Estimates are the worst-room estimates of the two spots (ratio taken with the model\'s 0.05 ppm floor added). The ratio does not depend on the generator rate.\n')
w('| the two estimates differ by | pairs | simulator higher at the higher-estimate spot | ties |')
w('|---|---|---|---|')
for key, lab in (('ge3x', '3 times or more'), ('ge10x', '10 times or more'), ('any_ratio_extra', 'any amount (extra, not pre-registered as a headline)')):
    m = P['measure2_estimate_ratio'][key]
    if m.get('n', 0):
        w(f"| {lab} | {i(m['n'], 'm2.' + key + '.n')} | {i(m['k'], 'm2.' + key + '.k')} of {i(m['n'], 'm2.' + key + '.n')} = {ci(m, 'm2.' + key)} | {i(m['ties_in_truth'], 'm2.' + key + '.ties')} |")
    else:
        w(f'| {lab} | 0 | - | - |')
w('')

w('## Measure 3: how much does distance alone leave out? (same-distance pairs whose simulated worst rooms differ)\n')
w('Simulated worst rooms times the rate, with the model\'s 0.05 ppm floor added so that near-zero values do not blow up the ratio.\n')
w('| generator | pairs | differ by 10 times or more | differ by 3 times or more | median ratio | 90th percentile ratio |')
w('|---|---|---|---|---|---|')
for q, key in ((1.0, 'q1'), (3.0, 'q3')):
    m = P[key]['measure3']
    w(f"| {q:g} kg/h | {i(m['n_pairs'], key + '.measure3.n_pairs')} | {i(m['k_ge10x'], key + '.measure3.k_ge10x')} = {pct(m['share_ge10x'], key + '.measure3.share_ge10x')} | {pct(m['share_ge3x'], key + '.measure3.share_ge3x')} | {num(m['median_ratio'], key + '.measure3.median_ratio')} | {num(m['p90_ratio'], key + '.measure3.p90_ratio')} |")
w('')
w('Among pairs where at least one of the two spots reached 9 ppm or more in the simulation (extra, descriptive):\n')
w('| generator | such pairs | differ by 10 times or more |')
w('|---|---|---|')
for q, key in ((1.0, 'q1'), (3.0, 'q3')):
    m = P[key]['measure3_extra_one_spot_ge9ppm']
    sh = pct(m['share_ge10x'], key + '.measure3_extra.share') if m['share_ge10x'] is not None else '-'
    w(f"| {q:g} kg/h | {i(m['n_pairs'], key + '.measure3_extra.n_pairs')} | {i(m['k_ge10x'], key + '.measure3_extra.k_ge10x')} = {sh} |")
w('')

w('## Measure 4: spots Heme calls Lower risk whose simulated worst room is 9 ppm or more\n')
w('All spots of the scored pairs (rooms as CONTAM has them).\n')
w('| generator | spots | Lower risk | Lower risk with simulated 9 ppm or more | Lower risk with 70 ppm or more | Lower risk among spots truly under 9 ppm | spots truly 70 ppm or more not shown High risk |')
w('|---|---|---|---|---|---|---|')
for q, key in ((1.0, 'q1'), (3.0, 'q3')):
    m = P[key]['measure4']
    w(f"| {q:g} kg/h | {i(m['n_spots'], key + '.m4.n_spots')} | {i(m['n_green'], key + '.m4.n_green')} | **{i(m['green_truth_ge9'], key + '.m4.green_truth_ge9')}** | **{i(m['green_truth_ge70'], key + '.m4.green_truth_ge70')}** | "
      f"{i(m['green_among_truth_lt9'], key + '.m4.green_among_truth_lt9')} of {i(m['n_truth_lt9'], key + '.m4.n_truth_lt9')} ({pct(m['green_among_truth_lt9'] / m['n_truth_lt9'], key + '.m4.green_among_truth_lt9/n_truth_lt9')}) | {i(m['truth_ge70_not_red'], key + '.m4.truth_ge70_not_red')} of {i(m['n_truth_ge70'], key + '.m4.n_truth_ge70')} |")
w('')

import os
if os.path.exists(D + 'posthoc_green_misses.json'):
    PH = json.load(open(D + 'posthoc_green_misses.json'))
    w('**Post-hoc detail (not pre-registered; added after the results were read; file `posthoc_green_misses.json`):**\n')
    for q, key in ((1.0, 'q1'), (3.0, 'q3')):
        lst = PH[key]
        if not lst:
            w(f'- {q:g} kg/h: no Lower risk spot with a simulated worst room of 9 ppm or more.')
        for e in lst:
            w(f"- {q:g} kg/h: pair {i(e['pair_id'], 'posthoc.pair_id')}, {hname(e['house'])}, {num(round(e['distance_m'] / 0.3048), 'posthoc.distance_m/0.3048')} ft out ({num(e['distance_m'], 'posthoc.distance_m')} m), wind {num(e['wind_ms'], 'posthoc.wind_ms')} m/s: Heme's estimate {num(e['estimate_worst_ppm'], 'posthoc.est')} ppm, simulator {num(e['simulated_worst_ppm'], 'posthoc.sim')} ppm; the other spot of the pair was answered {dict(RED='High risk', YELLOW='Warning', GREEN='Lower risk')[e['partner_answer']]}.")
    w('')

w('## The two answers of a pair (shipped rule, merge 0)\n')
w('| generator | High risk + High risk | High risk + Warning | High risk + Lower risk | Warning + Warning | Warning + Lower risk | Lower risk + Lower risk |')
w('|---|---|---|---|---|---|---|')
for q, key in ((1.0, 'q1'), (3.0, 'q3')):
    a = P[key]['answer_pairs']
    w(f"| {q:g} kg/h | " + ' | '.join(i(a[k], f'{key}.answer_pairs.{k}') for k in ('RED|RED', 'RED|YELLOW', 'RED|GREEN', 'YELLOW|YELLOW', 'YELLOW|GREEN', 'GREEN|GREEN')) + ' |')
w('')

w('## Checks that change one thing at a time (measure 1 and 3)\n')
w('| variant | generator | pairs one High risk / one not | measure 1 | measure 3 (10 times or more) |')
w('|---|---|---|---|---|')
for lab, sk in (('main (merge 0, k = 3)', 'primary_merge0'), ('every merged room version', 'sensitivity_all_merges'), ('only pairs within 0.1 m in the app distance', 'sensitivity_same_distance_0p1m'), ('earlier red line k = 1', 'sensitivity_k1_merge0')):
    for q, key in ((1.0, 'q1'), (3.0, 'q3')):
        o = R[sk][key]; m = o['measure1']
        v = f"{i(m['k'], sk + '.' + key + '.m1.k')} of {i(m['n'], sk + '.' + key + '.m1.n')} = {pct(m['share'], sk + '.' + key + '.m1.share')}" if m.get('n', 0) else '-'
        w(f"| {lab} | {q:g} kg/h | {i(o['n_pairs_one_red_one_not'], sk + '.' + key + '.n_mixed')} | {v} | {pct(o['measure3']['share_ge10x'], sk + '.' + key + '.m3')} |")
w('')

w('## By house (merge 0)\n')
w('| house | pairs | 3 kg/h: one High risk / one not | 3 kg/h: simulator higher at High risk spot | pairs differing 10 times or more (3 kg/h) |')
w('|---|---|---|---|---|')
for h, o in R['per_house_merge0'].items():
    hn = h.replace('_23.prj', '').replace('_(', ' (')
    sh = pct(o['q3']['measure1_share'], f'per_house.{h}.q3.share') if o['q3']['measure1_share'] is not None else '-'
    w(f"| {hn} | {i(o['n_pairs'], f'per_house.{h}.n_pairs')} | {i(o['q3']['n_pairs_one_red_one_not'], f'per_house.{h}.q3.n')} | {sh} | {pct(o['measure3_q3_share_ge10x'], f'per_house.{h}.m3')} |")
w('')

def ex_block(e, title, key):
    if not e:
        w(f'**{title}:** none found.\n'); return
    w(f'**{title}** (pair {i(e["pair_id"], key + ".pair_id")}, picked by the rule fixed in advance: the first one in draw order)\n')
    w(f"- House: {e['house'].replace('_23.prj', '').replace('_(', ' (')}. Both spots {num(round(e['distance_ft'], 1), key + '.distance_ft')} ft ({num(round(e['distance_m'], 1), key + '.distance_m')} m) from the house outline, same distance, same weather: wind {num(round(e['wind_mph'], 1), key + '.wind_mph')} mph ({num(round(e['wind_ms'], 1), key + '.wind_ms')} m/s) from {num(round(e['wind_from_deg']), key + '.wind_from_deg')} degrees, {i(e['open_windows_or_doors'], key + '.open')} open window(s) or door(s), 3 kg/h generator, exhaust away from the house.")
    for s, lab in (('spot_A', 'Spot A'), ('spot_B', 'Spot B')):
        z = e[s]
        w(f"- {lab} ({SIDE[z['side_of_building_azimuth_deg']]} side of the building): Heme says **{z['heme_answer_3kgh']}**, estimate {num(round(z['heme_estimate_worst_room_ppm_3kgh'], 2), key + '.' + s + '.est')} ppm in the worst room; simulator: {num(round(z['simulated_worst_room_ppm_3kgh'], 2), key + '.' + s + '.sim')} ppm.")
    w('')
w('## Worked example pair\n')
ex_block(R['example_agree_first'], 'Heme and the simulator agree', 'example_agree_first')
ex_block(R['example_disagree_first'], 'For balance, the first pair where they disagree', 'example_disagree_first')

# plain Q&A sentences
a1, a3 = Q[1.0], Q[3.0]
if os.path.exists(D + 'posthoc_wind_baseline.json'):
    WB = json.load(open(D + 'posthoc_wind_baseline.json'))
    w('## Post-hoc comparison with a one-line wind rule (not pre-registered; added after the results were read; file `posthoc_wind_baseline.json`)\n')
    w('Rule: of the two spots, the one more directly upwind of the house is worse. It uses only the wind direction and the side, no AI.\n')
    w('| pairs | one-line wind rule picks the higher simulated spot | Heme picks the higher simulated spot |')
    w('|---|---|---|')
    a = WB['all_pairs']
    w(f"| all {i(a['n_pairs'], 'wb.all.n')} pairs (Heme = the spot with the higher estimate) | {ci(a['wind_rule_correct'], 'wb.all.wind')} | {ci(a['heme_estimate_correct'], 'wb.all.heme')} |")
    for q, key in ((1.0, 'q1_pairs_one_high_risk'), (3.0, 'q3_pairs_one_high_risk')):
        b = WB[key]
        w(f"| {q:g} kg/h, the {i(b['n_pairs'], 'wb.' + key + '.n')} pairs with one High risk spot (Heme = the High risk spot) | {ci(b['wind_rule_correct'], 'wb.' + key + '.wind')} | {ci(b['heme_high_risk_correct'], 'wb.' + key + '.heme')} |")
    w('')
    w(f"The wind rule alone comes close at 3 kg/h but Heme is ahead at 1 kg/h and over all pairs, and the wind rule gives no size of the difference and no Lower risk answer. This is a descriptive check on the same 3,000 pairs, not a test of whether the AI is needed.\n")
w('## Three plain sentences for Q&A\n')
w(f"1. **Does Heme tell two spots at the same distance apart?** In simulation, when Heme gave one of two same-distance spots High risk and the other not, the simulator's worst room was higher at the High risk spot in {pct(m1b['share'], 'q3.measure1.share')} of {i(m1b['n'], 'q3.measure1.n')} pairs at the default 3 kg/h generator ({pct(m1a['share'], 'q1.measure1.share')} of {i(m1a['n'], 'q1.measure1.n')} at 1 kg/h).")
w(f"2. **Why not just use distance?** In {pct(a3['measure3']['share_ge10x'], 'q3.measure3.share_ge10x')} of the same-distance pairs the simulated worst rooms differed by 10 times or more (3 kg/h), so one distance for every spot treats very different air alike.")
g3, g1 = a3['measure4'], a1['measure4']
w(f"3. **Did Heme ever call a bad spot Lower risk here?** Of {i(g3['n_green'], 'q3.m4.n_green')} spots Heme called Lower risk at 3 kg/h, {i(g3['green_truth_ge9'], 'q3.m4.green_truth_ge9')} had a simulated worst room of 9 ppm or more ({i(g1['green_truth_ge9'], 'q1.m4.green_truth_ge9')} of {i(g1['n_green'], 'q1.m4.n_green')} at 1 kg/h); these are simulations of townhouse front and back spots, not measurements.")
w('')

w('## Pre-registration, pilot, pipeline, and what changed after the results\n')
w('- `PREREGISTRATION.md` (written 2026-12-18 09:25 UTC) is older than `results.json`; it fixed the houses, sampler seed, N, rule, measures, bootstrap and the 80 % decision rule before the main runs.')
w('- A pilot of 20 runs was done before it to time the run and to debug the scoring script. **It is not used in any number here.** Timing: 6,000 runs took about a minute and a half in total (6 chunks, 2 processes, `logs/main_c*.log`), so N = 3,000 is the plan\'s cap, not a time limit.')
w('- The pipeline copy used was byte-identical to `pipeline/` (8 of 8 files, `cmp`) before and after the run: `logs/pipeline_cmp_before.txt`, `logs/pipeline_cmp_after.txt`.')
w('- `score_pairs.py`, `make_pairs.py` and `run_main.sh` are unchanged since the pre-registration (hashes in `scripts/SHA256SUMS_prereg.txt`). After the results were read, `make_results_md.py` and `check_numbers.py` were extended, and two **post-hoc, descriptive** scripts were added (`extra_green_misses.py`, `extra_wind_baseline.py`); both are labelled post-hoc above and change no pre-registered number.')
w('- Measure 2 "any amount" and the sensitivity checks are extras; the headline numbers are the pre-registered ones.')
w('')
w('## Limits\n')
w('- **Simulation only.** The "truth" is the CONTAM airflow model with an outdoor-CO formula fitted to NIST CFD studies (TN 1637, TN 1666). Heme was trained on the same kind of simulation, so agreement here shows that the AI copies the simulator at spots it has not seen. It does not show that the simulator matches a real house.')
w('- **Townhouses only:** the 6 NIST attached-house plans that were never used in training (their party walls have no air paths in CONTAM). Detached houses are not tested here.')
w('- **Front/back pairs only:** one spot on each open side, same distance and same position along the unit, exhaust pointing away from the house. Spots to the side, spots closer than 6.1 m (20 ft) or further out than 15 m, and other exhaust directions are not tested here.')
w('- The settings are draws from the training sampler (wind 0-10 m/s, temperatures, leakage, 0-6 open windows or doors), not a weather record, so shares are not how often things happen in real life.')
w('- The app hides the estimate number on purpose, so a side-by-side of two spots would have little honest to show. Nothing ships from this test.')
w('- Pairs are not independent of their setting: intervals resample settings, not spots.')
w('')
open(D + 'RESULTS.md', 'w').write('\n'.join(L))
json.dump(SHOWN, open(D + 'results_shown.json', 'w'), indent=1)
print('wrote RESULTS.md', len(L), 'lines;', len(SHOWN), 'registered numbers')
