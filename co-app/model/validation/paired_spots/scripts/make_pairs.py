"""Paired-spot driver (F1-G). Draws N *settings* with the pipeline's own v4 sampler (sweep.make_cases_v4,
open_sides_only=True, fixed seed), then for every setting makes TWO cases that are identical except for the
generator position: the same distance to the building outline (one draw, uniform 6.1-15 m, own seeded RNG),
the same fraction along the unit's width, once on the first open side and once on the second open side
(front / back of an attached unit; sweep.open_side_gen_xy), exhaust pointed away from the house.
The pipeline files are used UNMODIFIED: this driver only replaces the case list that sweep.main() runs
(monkey-patch of sweep.make_cases_v4 in this process; nothing in pipeline/ is edited).

Usage: python -I make_pairs.py WORK SEED N START END OUT WORKERS
   WORK  folder holding pipeline/ (byte copy) and data/houses/ (6 AH .prj + NIST library files)
   N     total number of settings (the Latin hypercube depends on N); START:END = slice of settings to run now
   OUT   name; writes /tmp/<OUT>.parquet (sweep) and /tmp/rooms_<OUT>.parquet (per-room features), see sweep.py"""
import sys, os, random
WORK, SEED, N, START, END, OUT, WORKERS = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), sys.argv[6], sys.argv[7]
sys.path.insert(0, WORK + '/pipeline')
import sweep, features

D_LO, D_HI = 6.1, 15.0

def paired_cases(n, seed):
    base = sweep.make_cases_v4(n, seed, open_sides_only=True)
    rng = random.Random(seed * 7 + 13)               # own RNG for the distance draw, one draw per setting
    out = []
    for i, c in enumerate(base):
        d = rng.uniform(D_LO, D_HI)
        party = features.party_sides(c['house_name'])
        open_azm = [a for a in (0.0, 90.0, 180.0, 270.0) if a not in party]
        assert len(open_azm) == 2, (c['house_name'], party)
        u2 = (c['angle_deg'] / 360.0) * 2.0
        t = u2 - int(u2)                              # position along the side, the same for both spots
        v = {'mirror': False, 'rot90': 0, 'sx': c['sx'], 'sy': c['sy'], 'ceil_f': c['ceil_f'],
             'scale_heights': c['scale_heights']}
        for j, u_angle in enumerate((t / 2.0, 0.5 + t / 2.0)):
            g = sweep.open_side_gen_xy(c['house_name'], v, u_angle, d)
            assert g is not None and g[2] == open_azm[j], (g, open_azm)
            cc = dict(c)
            cc.update({'case_id': 2 * i + j, 'pair_id': i, 'pair_slot': j, 'distance_m': d,
                       'gen_xy': (g[0], g[1]), 'gen_side_azm': g[2], 'gen_along': g[3],
                       'placement': 'pair_open_sides', 'exhaust': 'away', 'exhaust_mode': 'away'})
            out.append(cc)
    return out

ALL = paired_cases(N, SEED)
SLICE = [c for c in ALL if START <= c['pair_id'] < END]
sweep.make_cases_v4 = lambda n, seed, open_sides_only=False: SLICE
sys.argv = ['sweep.py', '--v4', '--open-sides-only', '--n', str(len(SLICE)), '--seed', str(SEED), '--out', OUT,
            '--features', OUT, '--no-copy', '--workers', str(WORKERS)]
sweep.main()
