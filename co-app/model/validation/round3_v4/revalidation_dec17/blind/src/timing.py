import sys; sys.path.insert(0,'/tmp/blind/src')
from common import *
df = load(); H = sorted(df.base_house.unique()); print(H)
b = fit(df, H[:4], n_estimators=40, tag='timing')
