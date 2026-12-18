"""Apply the pre-registered selection rule to the development results (dev_results.json)."""
import json
R = json.load(open('/tmp/r5/out/dev_results.json'))
stage1 = ['D1', 'D2']; stage2 = ['D1w', 'D2w']
spec = {'D1': ('D1', 1.0, 30), 'D2': ('D2', 1.0, 31), 'D1w': ('D1', 0.25, 30), 'D2w': ('D2', 0.25, 31)}
out = {'rule': 'pre-registered: stage 1 = D1, D2 (weight 1); stage 2 (only if no stage-1 design passes) = D1w, D2w (weight 0.25). '
               'Among passing designs: fewest yellow >= 70 ppm spots in dev (pooled, merge 0, summed over 0.15/1/3 kg/h); within 1 %: fewer '
               'features / weight 1. No pass: no candidate ships; AH-B scored once with D2 (weight 1) for the record.',
       'designs': {}}
for n in stage1 + stage2:
    if n in R:
        c = R[n]['criteria']
        out['designs'][n] = dict(all_pass=c['all_pass'], yellow70_sum=c['yellow70_sum_pooled'],
                                 failed=[f'{k}@{q}' for q, v in c.items() if isinstance(v, dict) for k in ('a_pass', 'b_pass', 'c_pass') if not v[k]])
chosen = None
for stage in (stage1, stage2):
    ok = [n for n in stage if n in R and R[n]['criteria']['all_pass']]
    if ok:
        ok.sort(key=lambda n: (R[n]['criteria']['yellow70_sum_pooled'], spec[n][2], -spec[n][1]))
        best = ok[0]
        for n in ok[1:]:
            if abs(R[n]['criteria']['yellow70_sum_pooled'] - R[best]['criteria']['yellow70_sum_pooled']) <= 0.01 * R[best]['criteria']['yellow70_sum_pooled'] and (spec[n][2], -spec[n][1]) < (spec[best][2], -spec[best][1]):
                best = n
        chosen = best; break
out['chosen'] = chosen; out['ship_possible'] = chosen is not None
out['record_design'] = chosen or 'D2'
out['record_spec'] = dict(zip(('design', 'w_ah', 'n_features'), spec[out['record_design']]))
json.dump(out, open('/tmp/r5/out/design_selection.json', 'w'), indent=1); print(json.dumps(out, indent=1))
