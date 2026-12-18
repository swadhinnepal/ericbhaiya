import json,sys
D=sys.argv[1]; R=json.load(open(D+'results.json')); r=R['results']
core=['a current']+[o for o in sorted({k.split('|',3)[3] for k in r}) if o.startswith('b ')]+['d D_red=1.5 m','d D_red=3 m']
core=['a current','b k=1.5 (RED if worst*q>=6.00)','b k=2 (RED if worst*q>=4.50)','b k=3 (RED if worst*q>=3.00)','b k=5 (RED if worst*q>=1.80)','b k=10 (RED if worst*q>=0.90)','d D_red=1.5 m','d D_red=3 m','e close+calm: dist<6.1 & wind<=3','e k=2 + close+calm dist<6.1 & wind<=2']
L=["# GenSpot: make RED trigger sooner - tradeoff table\n",
"Source: saved spot predictions only, no training. Script: `red_sooner.py` (+`make_md.py`); all numbers in `results.json`; core options for all-merges in `tables_core.md`.",
"Truth classes are on the **delivered** dose: truth x q (truth is stored at 1 kg/h), so at q=0.15 the >=70 class is smaller (dev 496, townhouse 797 at merge 0). Rule re-implemented from the stored columns; reproduces the stored levels on 99.8% (dev, rounding/m9) and 100% (townhouse) of merge-0 spots. Townhouse uses `d_app` and m9 = 67.774 / 132.271. Green rule unchanged; RED overrides GREEN.\n",
"Cells: `>=70 RED% (YELLOW count / n)` | `9-70 RED%` | `<9 false-RED%` | `share RED/YELLOW/GREEN %`. k = multiplier on worst x q (b); RED if worst x q x k >= 9 (equivalent to a threshold T = 9/k ppm, family c, shown once). d = extra RED within D_red m.\n"]
hdr="| option | >=70 RED (Y/n) | 9-70 RED | <9 false-RED | R/Y/G % |\n|---|---|---|---|---|"
def row(dn,sc,q,o):
    x=r[f'{dn}|{sc}|q={q}|{o}']
    return f"| {o} | {x['hi_red_pct']:.1f}% ({x['hi_yellow']}/{x['hi_n']}) | {x['mid_red_pct']:.1f}% | {x['lo_red_pct']:.1f}% | {x['share_RED']:.1f}/{x['share_YELLOW']:.1f}/{x['share_GREEN']:.1f} |"
for sc,t in (('merge0','MAIN: merge_id 0'),('all_merges','All merges')):
  L.append(f"\n## {t}")
  for dn,nm in (('dev','Development (hidden-house) set'),('frozen','Never-seen townhouse set')):
    for q in (1.0,0.15):
      L.append(f"\n**{nm}, q={q}**\n\n"+hdr)
      for o in core: L.append(row(dn,sc,q,o))
L.append("\n## Extra false-RED per extra dangerous spot caught (merge 0, vs current)\n\n| option | dev q=1 | townhouse q=1 | dev q=0.15 | townhouse q=0.15 |\n|---|---|---|---|---|")
for o in core[1:]:
    c=[]
    for dn in ('dev','frozen'):
        pass
    cells=[]
    for dn,q in (('dev',1.0),('frozen',1.0),('dev',0.15),('frozen',0.15)):
        b=r[f'{dn}|merge0|q={q}|a current'];x=r[f'{dn}|merge0|q={q}|{o}']
        cg=b['hi_yellow']-x['hi_yellow'];fr=x['lo_red']-b['lo_red']
        cells.append(f"{fr/max(cg,1):.1f} ({cg} caught)")
    L.append(f"| {o} | "+" | ".join(cells)+" |")
L.append("\n## What the >=70 ppm spots left YELLOW look like (current rule, merge 0)\n")
for k,v in R['yellow_dangerous'].items():
    f=lambda n:{a:b for a,b in v[n].items() if a in('min','50%','90%','max')}
    L.append(f"- **{k}** (n={v['n']}): distance m {f('distance')}; wind m/s {f('wind')}; pred(1kg/h) {f('pred')}; truth(1kg/h) {f('truth')}; truth/pred {f('truth_over_pred')}; range-blocked {v['blocked_share']*100:.0f}%. Distance bins {v['dist_bins']}; wind bins {v['wind_bins']}; worst x q bins {v['pred_q_bins']}.")
L.append("""
Reading: they are close (median ~2 m, none beyond 10 m; 0.9-1.5 m is the biggest single bin), mostly calm-ish (median wind 1.3-1.8 m/s, ~75% <= 3 m/s at q=1), and the model under-predicts them 8x to 100x+ (median ~19x; worst x q is below 9 by construction, mostly 3-9). About 37-48% of them (q=1) are range-blocked, so GREEN was never possible; the fix only changes YELLOW to RED. At q=0.15 they are all within 4.3 m and nearly all <= 3 m/s wind.
A simple "close + calm" extra (dist < 6.1 m and wind <= 3) catches 181 of 261 (dev) / 179 of 265 (townhouse) at q=1 but costs ~22-26 false REDs per catch, 2-3x more than k=2, so it is not a cheap rule. Combos with distance (k + D_red) are on or below the frontier of k alone (e.g. townhouse k=2 + D_red 1.5: 201 caught / 4431 extra false RED vs k=3: 215 / 4468). No combination was clearly better, so nothing here is tuned on dev.

## Recommendation
Raising the multiplier on worst x q (family b/c) catches the most yellow-dangerous spots per false RED: at q=1, k=1.5 costs about 5 (dev) to 11 (townhouse) extra false REDs per dangerous spot caught, k=2 about 8 to 14, k=3 about 14 to 21, whereas distance and close+calm rules cost 17 to 35. The suggested app formula is: RED if distance < 0.9144 m or worst x q x 2 >= 9 (i.e. worst x q >= 4.5 ppm); this cuts YELLOW-dangerous from 261 to 115 (dev) and 265 to 89 (townhouse) at q=1 and lifts 9-70 ppm RED from 53-60% to 72-75% for false RED of 7.8% (dev) / 24.9% (townhouse, 18.7% today), and k=3 (>= 3 ppm) is the next step if more catches are worth ~2x the false reds (dev 65, townhouse 50 left YELLOW). No rule gets the 0.15 kg/h case close to 99% without a large false-RED cost (k=3: 91-92% RED, still 5 / 2 spots missed vs 30-39 currently), and the 9-70 and 'false-RED' costs at q=0.15 are the main reason to keep q in the formula; k is chosen from the table rather than fit, with the townhouse set (never used for tuning) showing the same ordering as dev.
""")
open(D+'results.md','w').write('\n'.join(L))
