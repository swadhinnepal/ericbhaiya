"""Tables from heldout_results.json (AH-B, scored once)."""
import json
R = json.load(open('/tmp/r4/out/heldout_results.json'))
BANDS = ['<9', '9-70', '>=70']; LV = ['RED', 'YELLOW', 'GREEN']
md = []
def tab(c, title):
    out = [f'**{title}**', '', '| truth (worst room) | n | RED | YELLOW | GREEN |', '|---|---|---|---|---|']
    for b in BANDS:
        n = sum(c[b].values())
        out.append(f'| {b} ppm | {n} | ' + ' | '.join(f"{c[b][l]} ({100*c[b][l]/max(n,1):.1f} %)" for l in LV) + ' |')
    return out + ['']
for sub in ('merge 0', 'all merges'):
    md += [f'### AH-B, {sub}', '']
    for key, q in (('1', 1.0), ('0.15', 0.15)):
        T = R['tables'][sub][key]
        md += tab(T['final'], f'{key} kg/h, model 4.0 candidate + current rule (final)')
        md += tab(T['model_3_0'], f'{key} kg/h, model 3.0 (shipped) + current rule, same spots')
        r = T['rule_20ft']
        g4 = {b: T['final'][b]['GREEN'] for b in BANDS}; g3 = {b: T['model_3_0'][b]['GREEN'] for b in BANDS}
        md += ['| rule | >= 70 called OK/GREEN | >= 9 called OK/GREEN | < 9 called OK/GREEN |', '|---|---|---|---|',
               f"| 20 ft rule (d_app >= 6.1) | {r['ge70_ok']} of {r['n_ge70']} | {r['ge9_ok']} of {r['n_ge9']} | {r['lt9_ok']} of {r['n_lt9']} ({100*r['lt9_ok']/max(r['n_lt9'],1):.1f} %) |",
               f"| 4.0 GREEN | **{g4['>=70']}** | **{g4['9-70'] + g4['>=70']}** | {g4['<9']} ({100*g4['<9']/max(r['n_lt9'],1):.1f} %) |",
               f"| 3.0 GREEN | {g3['>=70']} | {g3['9-70'] + g3['>=70']} | {g3['<9']} ({100*g3['<9']/max(r['n_lt9'],1):.1f} %) |", '']
        nb = T['final_without_range_policy']; sd = T['final_sweep_distance']
        md += [f"4.0 GREEN without range policy: " + ', '.join(f"{b} {nb[b]['GREEN']}" for b in BANDS) +
               f"; with the sweep distance: " + ', '.join(f"{b} {sd[b]['GREEN']}" for b in BANDS) + '.', '']
        if sub == 'merge 0':
            md += ['Red-rule options (descriptive; GREEN can only shrink): >= 70 ppm RED / YELLOW, 9-70 RED %, < 9 false RED %:', '',
                   '| red rule | >= 70 RED (YELLOW) | 9-70 RED | < 9 RED |', '|---|---|---|---|']
            for rn, c in T.items():
                if rn in ('current', 'final') or rn.startswith('secondary'):
                    n70 = sum(c['>=70'].values()); n9 = sum(c['9-70'].values()); nl = sum(c['<9'].values())
                    md.append(f"| {rn} | {100*c['>=70']['RED']/n70:.1f} % ({c['>=70']['YELLOW']}) | {100*c['9-70']['RED']/n9:.1f} % | {100*c['<9']['RED']/nl:.1f} % |")
            md.append('')
md += ['### Per house (merge 0, 1 kg/h): >= 70 ppm RED / YELLOW / GREEN; GREEN >= 9; GREEN share of < 9', '',
       '| house | model | >= 70 | >= 9 GREEN | < 9 GREEN | 20 ft rule >= 70 OK |', '|---|---|---|---|---|---|']
for h, d in R['per_house'].items():
    for lab, k in (('4.0', 'final'), ('3.0', 'model_3_0')):
        c = d['1'][k]; n70 = sum(c['>=70'].values()); nl = sum(c['<9'].values())
        md.append(f"| {h[:-7]} | {lab} | {c['>=70']['RED']} / {c['>=70']['YELLOW']} / **{c['>=70']['GREEN']}** of {n70} | {c['9-70']['GREEN'] + c['>=70']['GREEN']} | {100*c['<9']['GREEN']/nl:.1f} % | {d['1']['rule_20ft_ge70_ok']} |")
fb = R['front_back']
md += ['', f"Front/back subset (generator between the party-wall planes, merge 0, n = {fb['1']['n']}), 1 kg/h >= 70 ppm: 4.0 "
       + ' / '.join(str(fb['1']['final']['>=70'][l]) for l in LV) + ' ; 3.0 ' + ' / '.join(str(fb['1']['model_3_0']['>=70'][l]) for l in LV)
       + f" (RED / YELLOW / GREEN); >= 9 GREEN 4.0 {fb['1']['final']['9-70']['GREEN']}, 3.0 {fb['1']['model_3_0']['9-70']['GREEN']}.", '']
md += ['### Accuracy on AH-B (1 kg/h, merge 0)', '', '| model | rooms central: median / p90, RMSE, Spearman, bias | spots upper: median / p90, Spearman, bias |', '|---|---|---|']
for lab in ('4.0', '3.0'):
    a = R['accuracy'][lab]['rooms_central']; b = R['accuracy'][lab]['spots_upper']
    md.append(f"| {lab} | x{a['median_factor']:.2f} / x{a['p90_factor']:.1f}, {a['rmse_log10']:.3f}, {a['spearman']:.3f}, {a['bias_log10']:+.2f} | x{b['median_factor']:.2f} / x{b['p90_factor']:.1f}, {b['spearman']:.3f}, {b['bias_log10']:+.2f} |")
rp = R['range_policy']
md += ['', f"Range policy (1 kg/h, merge 0): {rp['blocked']} of {rp['n_far_not_red']} far, not-RED spots blocked (3.0: {rp['blocked_3_0']}); rooms blocking by feature: {rp['rooms_blocking_by_feature'] or 'none'}.", '']
d = R['green_ge9_details']
md += ['GREEN spots truly >= 9 ppm (4.0, final rule): ' + ('; '.join(f"{k}: " + ', '.join(f"{x['base_house'][:-7]} merge {x['merge_id']} d {x['d_app']:.1f} m wind {x['wind']:.1f} truth {x['truth_q']:.1f} pred {x['pred_q']:.3f} (3.0 pred {x['pred_3_0']*float(k.split('|')[1]):.3f})" for x in v) for k, v in d.items() if v) or 'none'), '']
open('/tmp/r4/out/HELDOUT_AHB.md', 'w').write('\n'.join(md) + '\n'); print('\n'.join(md))
