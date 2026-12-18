"""Round 6: one pre-registered design (D1s); ship possible only if all development criteria pass."""
import json
R = json.load(open('/tmp/r6/out/dev_results.json')); c = R['D1s']['criteria']
out = {'rule': 'pre-registered round 6: single design D1s (round-5 D1 + stratified m9). Ship possible only if (a), (b)(i), (c) pass in development; then AH-B (a), (b)(ii), (c) and (d) must also hold. No other design.',
       'designs': {'D1s': dict(all_pass=c['all_pass'], yellow70_sum=c['yellow70_sum_pooled'],
                               failed=[f'{k}@{q}' for q, v in c.items() if isinstance(v, dict) for k in ('a_pass', 'b_pass', 'c_pass') if not v[k]])},
       'chosen': 'D1s' if c['all_pass'] else None, 'ship_possible': bool(c['all_pass']), 'record_design': 'D1s',
       'record_spec': dict(design='D1 (30 features, v5 rule) + stratified m9', w_ah=1.0, n_features=30)}
json.dump(out, open('/tmp/r6/out/design_selection.json', 'w'), indent=1); print(json.dumps(out, indent=1))
