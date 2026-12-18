"""Check that every number in RESULTS.md is in results.json (directly, or as registered in results_shown.json by
make_results_md.py with its source path in results.json) or is a fixed rule/design parameter from PREREGISTRATION.md.
Usage: python -I check_numbers.py <paired_spots_dir>"""
import sys, re, json
D = sys.argv[1].rstrip('/') + '/'
txt = open(D + 'RESULTS.md').read(); R = json.load(open(D + 'results.json')); SH = json.load(open(D + 'results_shown.json'))
# fixed parameters written in PREREGISTRATION.md (rule, thresholds, sampler ranges, publication numbers) - not results
PARAM = {'0', '1', '2', '3', '4', '6', '8', '9', '10', '15', '20', '70', '80', '95', '0.05', '0.1', '6.1', '1637', '1666', '0.3048'}
leaves = []
def walk(o):
    if isinstance(o, dict):
        for v in o.values(): walk(v)
    elif isinstance(o, list):
        for v in o: walk(v)
    elif isinstance(o, (int, float)) and not isinstance(o, bool): leaves.append(o)
walk(R)
def in_json(tok):
    t = float(tok.replace(',', ''))
    for v in leaves:
        for sc in (1, 100):
            for nd in (0, 1, 2, 3):
                if abs(round(v * sc, nd) - t) < 1e-9 or f'{v * sc:.3g}' == tok: return True
    return False
body = re.sub(r'\d{4}-\d\d-\d\d \d\d:\d\d', ' ', txt)       # the time of the pre-registration
body = re.sub(r'`[^`]*`', ' ', body)                      # code spans (file names) are not results
body = re.sub(r'\(AH-[ABC] \(\d\)[^)]*\)', ' ', body)    # list of house names
body = re.sub(r'AH-[ABC] \(\d\)', ' ', body)
bad, via_param = [], set()
for m in re.finditer(r'(?<![\w.])\d[\d,]*(?:\.\d+)?(?:e-?\d+)?', body):
    tok = m.group(0).rstrip(',')
    if tok in SH or in_json(tok): continue
    if tok in PARAM: via_param.add(tok); continue
    bad.append(tok)
print('numbers not found in results.json / registered:', sorted(set(bad)))
print('fixed parameters used:', sorted(via_param))
sys.exit(1 if bad else 0)
