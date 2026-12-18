"""POST-HOC (not pre-registered; written after the main results were read): details of every spot Heme called Lower risk
whose simulated worst room is 9 ppm or more (measure 4), merge 0, q = 1 and 3. Usage: python -I extra_green_misses.py <score_out> <out_json>"""
import sys, json, pandas as pd
S = pd.read_parquet(sys.argv[1].rstrip('/') + '/spot_scores_merge0.parquet')
out = {}
for q in (1.0, 3.0):
    g = S[(S['lv%g' % q] == 'GREEN') & (S.truth * q >= 9)]
    out['q%g' % q] = [{'pair_id': int(r.pair_id), 'slot': int(r.slot), 'house': r.base_house, 'distance_m': round(float(r.d), 2), 'wind_ms': round(float(r.wind), 2),
                       'estimate_worst_ppm': round(float(r.pred * q), 3), 'simulated_worst_ppm': round(float(r.truth * q), 2),
                       'partner_answer': str(S[(S.pair_id == r.pair_id) & (S.slot != r.slot)]['lv%g' % q].iloc[0])} for r in g.itertuples()]
json.dump(out, open(sys.argv[2], 'w'), indent=1); print(json.dumps(out, indent=1))
