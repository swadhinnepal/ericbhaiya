"""Cloud preview of Results > "Where to put it instead" on the demo house.
Same maths as the app: zone grid (CoreMLPredictor.zoneGrid) -> SpotHeat scores/grid/heat image -> SpotMapView drawing."""
import json, math, os, sys
import numpy as np, xgboost as xgb
from PIL import Image, ImageDraw, ImageFilter, ImageFont
CO = "/mnt/project-files/co-app"
sys.path.insert(0, CO + "/model"); sys.path.insert(0, CO + "/ios/parity")
import genspot_common as gc, calibrate as cal
import make_parity_cases as twin

meta = json.load(open(CO + "/ios/GenSpot/Resources/feature_order.json")) if os.path.exists(CO + "/ios/GenSpot/Resources/feature_order.json") else json.load(open(CO + "/model/feature_order.json"))
names = meta["features"]; rng_ = meta["feature_ranges"]; pol = (meta.get("range_policy") or {}).get("features")
tolf = float((meta.get("range_policy") or {}).get("tolerance_fraction_of_range", 0.0))
b = xgb.Booster()
mp = CO + "/model/genspot_xgb.json"
b.load_model(mp)
dec = meta["decision"]
Q = 1.0; KEY = "1"                       # conventional generator (demo default)
WIND, WFROM, TEMP, LEAK = 2.0, 200.0, 2.0, 1.0
FLOOR = 6.096

house = twin.demo_house()
rooms, wins, rect = twin.app_inputs(house)
hx0, hx1, hy0, hy1 = rect
# plan coords (y south): bounds of the walls
W, H = 15.0, 9.8
hb = (-W/2, -H/2, W/2, H/2)
def dist_outline(px, py):               # HouseModel.distanceToOutline (model map has y north)
    x, y = px, -py
    dx = max(hx0 - x, 0, x - hx1); dy = max(hy0 - y, 0, y - hy1)
    return math.hypot(dx, dy)

step = 1.5
bx0, by0, bx1, by1 = hb[0]-14, hb[1]-14, hb[2]+14, hb[3]+14
cells = []
y = by0
while y <= by1 + 1e-9:
    x = bx0
    while x <= bx1 + 1e-9:
        if not (hb[0]-0.3 <= x <= hb[2]+0.3 and hb[1]-0.3 <= y <= hb[3]+0.3):
            away = math.atan2(y - 0.0, x - 0.0)
            gx, gy, exh = twin.model_generator((x, y), away)
            fr = twin.features.case_features(rooms, gx, gy, exh, WIND, WFROM, TEMP, LEAK, wins, rect)
            X = np.array([[f[n] for n in names] for f in fr], np.float32)
            block = False
            for j, n in enumerate(names):
                col = X[:, j].astype(float); tol = tolf * (rng_[n]["max"] - rng_[n]["min"])
                if (col < rng_[n]["min"] - tol).any(): block |= bool(pol[n]["block_lower_below"]) if pol else True
                if (col > rng_[n]["max"] + tol).any(): block |= bool(pol[n]["block_lower_above"]) if pol else True
            cells.append([x, y, X, block])
        x += step
    y += step
allX = np.concatenate([c[2] for c in cells])
p = gc.from_log(b.predict(xgb.DMatrix(allX, feature_names=names)))
n = len(rooms)
out = []
for i, c in enumerate(cells):
    worst = float(p[i*n:(i+1)*n].max()) * Q
    d = dist_outline(c[0], c[1])
    ans = cal.app_decision(np.array([worst]), np.array([d]), dec["m70"][KEY], dec["m9"][KEY])[0]
    if c[3] and ans == cal.LOWER: ans = cal.CANT
    out.append(dict(x=c[0], y=c[1], worst=worst, d=d, level=cal.ANSWERS[ans]))
json.dump(out, open("/home/user/preview/zone.json", "w"))
import collections
print(len(out), "cells", collections.Counter(o["level"] for o in out))
far = [o for o in out if o["d"] >= FLOOR]
w = np.array([o["worst"] for o in far]); print("worst ppm >=20ft: min %.3g p10 %.3g med %.3g p90 %.3g max %.3g" % (w.min(), *np.percentile(w, [10, 50, 90]), w.max()))
