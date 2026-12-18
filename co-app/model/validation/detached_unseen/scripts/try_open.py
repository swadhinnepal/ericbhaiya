import sys, os
from contamxpy import cxLib
p = sys.argv[1]
os.chdir(os.path.dirname(p))
cxl = cxLib(os.path.basename(p), 1, True, None)
try:
    print("version:", cxl.getVersion())
except Exception as e:
    print("ver err", e)
cxl.setupSimulation(1)
print("setup ok; nZones", getattr(cxl, 'nZones', None))
