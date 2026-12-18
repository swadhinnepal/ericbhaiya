import sys, os
root = sys.argv[1]
sys.path.insert(0, root + '/pipeline')
import features as F
print('HOUSE_DIR', F.HOUSE_DIR)
for h in sorted(f for f in os.listdir(F.HOUSE_DIR) if f.endswith('.prj')):
    ps = F.party_sides(h)
    rooms = F.house_rooms(h, None, shared_walls=True)
    sh = sum(w['len'] for r in rooms for w in r['ext_walls'] if w['shared'])
    ex = sum(w['len'] for r in rooms for w in r['ext_walls'] if not w['shared'])
    print(h, 'party sides', ps, 'outline', [round(v, 2) for v in F.building_outline(h)], 'shared len %.1f  ext len %.1f' % (sh, ex))
    for r in rooms:
        for w in r['ext_walls']:
            if w['shared']:
                print('    shared', r['name'], w['azm'], round(w['len'], 2), 'floor', r['floor_z'])
