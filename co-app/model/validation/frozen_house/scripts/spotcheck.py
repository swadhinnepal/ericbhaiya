# Spot check: the frozen pipeline COPY reproduces the shipped v4 training sweep on the training houses.
import sys, json, numpy as np, pandas as pd
sys.path.insert(0, '/tmp/frozen/pipeline')
import sweep, plume
sweep.HOUSE_DIR = '/mnt/project-files/co-app/data/houses'
import glob, os
sweep.HOUSES = sorted(os.path.basename(p) for p in glob.glob(os.path.join(sweep.HOUSE_DIR, '*.prj')))
cases = sweep.make_cases_v4(50000, 4)
ids = [0, 1, 777, 4242, 12345, 23456, 34567, 49999]
ref = pd.read_parquet('/mnt/project-files/co-app/data/sweep/sweep_v4.parquet',
                      columns=['case_id', 'house_name', 'distance_m', 'room_peak_ppm', 'room_peak_ppm_cautious', 'max_room_peak_ppm'],
                      filters=[('case_id', 'in', ids)]).set_index('case_id')
out = []
for i in ids:
    r = sweep.run_one((cases[i], None, {'cautious': plume.CAUTIOUS}))
    a = np.array(r['room_peak_ppm']); b = np.array(ref.loc[i, 'room_peak_ppm'])
    ac = np.array(r['room_peak_ppm_cautious']); bc = np.array(ref.loc[i, 'room_peak_ppm_cautious'])
    d = float(max(np.max(np.abs(a - b) / np.maximum(b, 1e-12)), np.max(np.abs(ac - bc) / np.maximum(bc, 1e-12))))
    out.append(dict(case_id=i, house=r['house_name'], distance_m=round(r['distance_m'], 3), same_house=r['house_name'] == ref.loc[i, 'house_name'],
                    max_peak_copy=r['max_room_peak_ppm'], max_peak_shipped=float(ref.loc[i, 'max_room_peak_ppm']), max_rel_diff_rooms=d))
    print(out[-1], flush=True)
json.dump(out, open('/tmp/frozen/out/training_house_spotcheck.json', 'w'), indent=1)
