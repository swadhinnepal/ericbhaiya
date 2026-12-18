import sys, math, numpy as np, pandas as pd
a = pd.read_parquet("/mnt/project-files/co-app/data/sweep/sweep_001.parquet").set_index("case_id")
b = pd.read_parquet(sys.argv[1]).set_index("case_id")
d = a[["house_name","distance_m","angle_deg","wind_dir","wind_speed","max_room_peak_ppm","max_bedroom_peak_ppm"]].copy()
d["new"] = b.max_room_peak_ppm
# generator position relative to the wind: angle between (house centre -> generator) and wind travel direction
rel = ((d.angle_deg - ((d.wind_dir + 180) % 360) + 180) % 360) - 180
d["pos"] = pd.cut(rel.abs(), [0, 45, 135, 180], labels=["downwind of house", "beside", "upwind of house"], include_lowest=True)
d["ratio"] = (d.new + 0.01) / (d.max_room_peak_ppm + 0.01)
print("cases", len(d))
print(d.groupby("pos", observed=True).agg(n=("ratio","size"), old_median_ppm=("max_room_peak_ppm","median"), new_median_ppm=("new","median"),
      ratio_median=("ratio","median"), ratio_p10=("ratio", lambda s: s.quantile(.1)), ratio_p90=("ratio", lambda s: s.quantile(.9))).round(3).to_string())
print("overall median ratio %.3f; cases changed by >2x: %d; cases where old>35ppm & new<35ppm: %d; old<35 & new>35: %d" % (
    d.ratio.median(), ((d.ratio > 2) | (d.ratio < 0.5)).sum(), ((d.max_room_peak_ppm > 35) & (d.new < 35)).sum(), ((d.max_room_peak_ppm < 35) & (d.new > 35)).sum()))
