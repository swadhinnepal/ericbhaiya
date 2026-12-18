import sys, math, os
sys.path.insert(0, '/tmp/r5/pipeline')
import run_contam as rc, prj_tools
D = '/tmp/r5/data/houses_ah/'
for f in sorted(os.listdir(D)):
    if not f.endswith('.prj'): continue
    h = rc.load_house(D + f)
    fp = prj_tools.footprint(h)
    geom = prj_tools.room_geometry(h, lambda z: not h['zones'][z]['flags'] & 8)
    print('=====', f, 'footprint', [round(v,2) for v in fp], 'levels', {l: (v['ref_ht'], v['del_ht']) for l, v in h['levels'].items()})
    env = h['envelope']
    from collections import Counter
    print(' envelope paths by azm:', Counter(e['wazm'] for e in env))
    print(' envelope keys', list(env[0].keys()))
    for z, g in sorted(geom.items()):
        zr = rc.is_room(h['zones'][z])
        print('  zone', z, g['name'], 'room' if zr else 'nonroom', 'lev', g['level'], 'rect', [round(v,2) for v in g['rect']])
        for w in g['ext_walls']:
            # envelope paths of this zone near this wall
            n = [e for e in env if e['zone'] == z and abs(e['wazm'] - w['azm']) < 1]
            near = [e for e in n if (abs(e['y'] - w['y0']) < 0.5 and min(w['x0'],w['x1'])-0.5 <= e['x'] <= max(w['x0'],w['x1'])+0.5) if w['azm'] in (0.0,180.0)] if w['azm'] in (0.0,180.0) else [e for e in n if abs(e['x'] - w['x0']) < 0.5 and min(w['y0'],w['y1'])-0.5 <= e['y'] <= max(w['y0'],w['y1'])+0.5]
            print('     wall azm %5.0f (%.2f,%.2f)-(%.2f,%.2f) len %.2f  paths same zone+azm %d, on wall %d' % (w['azm'], w['x0'], w['y0'], w['x1'], w['y1'], w['len'], len(n), len(near)))
