"""Add the shipping app rule (red k = 3, three levels) answers at 0.15 / 1 / 3 kg/h to every parity house case (modelOutputs.appRuleK3)."""
import json, sys
J = json.load(open(sys.argv[1])); fo = json.load(open(sys.argv[2])); m9 = fo['decision']['m9']; k = fo['decision']['app_rule']['red']['red_trigger_factor']
assert k == 3.0
for c in J['houseCases']:
    mo = c['modelOutputs']; worst = max(mo['peakPPMPer1kg']); d = mo['distanceToOutlineM']
    out = {}
    for q in (0.15, 1.0, 3.0):
        key = '%g' % q; mm = m9.get(key, max(m9.values())) if key in m9 else max(m9.values())
        w = worst * q
        if d < 0.9144 or w * k >= 9.0: lev = 'High risk'
        elif d >= 6.1 and w * mm < 9.0 and mo['windSpeedMS'] <= 10.0 and not mo['rangePolicyBlocksLowerBy']: lev = 'Lower risk'
        else: lev = 'Warning'
        out[key] = {'worstPPM': round(w, 6), 'm9': mm, 'redTriggerFactor': k, 'level': lev}
    mo['appRuleK3'] = out
J['appRuleK3Note'] = ('modelOutputs.appRuleK3: the shipping three-level app rule (feature_order.json decision.app_rule): High risk if distance < 0.9144 m '
                      'or worst x kg/h x 3 >= 9; Lower risk if distance >= 6.1 m, worst x kg/h x m9 < 9 (m9 of that size, else the largest), wind <= 10 '
                      'and no range-policy block; else Warning. The older answers field is the legacy m70 rule (kept as in 3.0).')
json.dump(J, open(sys.argv[3], 'w'), indent=1); print('k3 answers added', len(J['houseCases']))
