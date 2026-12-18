"""Summarise room_scale_*.json (read-only). Usage: python3 -I scale_summary.py <data_dir>"""
import json, sys, os, statistics as st
d = sys.argv[1]
def summ(name):
    r = json.load(open(os.path.join(d, name)))
    med = [v["m_per_cell_median"] for v in r.values() if v["m_per_cell_median"]]
    spr = [v["max_over_min"] for v in r.values() if v["max_over_min"]]
    return dict(files=len(r), per_file_median_m_per_cell_min=min(med), per_file_median_m_per_cell_max=max(med),
                files_within_5pct_of_0_3048=sum(abs(m / 0.3048 - 1) <= 0.05 for m in med),
                within_house_max_over_min_median=round(st.median(spr), 2), within_house_max_over_min_max=max(spr),
                per_file={k: v["m_per_cell_median"] for k, v in r.items()})
out = {"nist_2024_training_and_frozen": summ("room_scale_training.json"),
       "nistir7330_2006_detached": summ("room_scale_2006.json"),
       "case19_nzertf_and_mhb": summ("room_scale_cs19.json")}
json.dump(out, open(os.path.join(d, "room_scale_summary.json"), "w"), indent=1)
for k, v in out.items(): print(k, {a: b for a, b in v.items() if a != "per_file"})
