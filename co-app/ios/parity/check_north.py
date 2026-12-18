"""
check_north.py - checks for the "where is north on the plan" maths (SENIOR_REVIEW B2).

The app turns every true wind direction onto the house plan with HouseModel.planNorthDeg
(GenSpot/Model/HouseNorth.swift), and records planNorthDeg during the scan from the phone's compass
and ARKit (ScanNorth.worldMinusZBearing + ScanConverter.planNorthDeg). There is no Swift compiler
here, so the same sums are copied below in plain Python, line for line, and checked:

  1. chain     world (ARKit) -> plan (ScanConverter's turn) -> compass: a direction with a known
               true bearing, carried through ScanConverter's own turn(), must come out with that
               bearing from HouseModel.trueBearing, and the wind vector must match planBlowVector.
  2. compass   one compass reading + the ARKit camera pose gives ARKit's world -z bearing, whichever
               phone axis the compass really measures (top edge or camera direction), within 5 deg.
  3. features  rotating the plan by 90, 180, 270 degrees AND turning north with it leaves all 30
               model features unchanged (pipeline/features.py + the app-side port in
               make_parity_cases.py), for every house case the Swift parity test uses.

Run:   /tmp/venv/bin/python -I co-app/ios/parity/check_north.py      (plain python3 -I works too)
Exits with status 1 if any check fails.
"""
import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import make_parity_cases as mpc          # noqa: E402  (also puts pipeline/ on the path)
import features                          # noqa: E402

FAILS = []


def check(ok, what):
    if not ok:
        FAILS.append(what)


# ============================================================ HouseNorth.swift, copied
def normalized(d):
    if not math.isfinite(d):
        return 0.0
    r = math.fmod(d, 360.0)
    r = r + 360.0 if r < 0 else r
    return 0.0 if r >= 360.0 else r


def plan_wind_from(true_from, plan_north):
    return normalized(true_from - plan_north)


def plan_blow_vector(true_from, plan_north):
    to = math.radians(plan_wind_from(true_from, plan_north) + 180.0)
    return (math.sin(to), -math.cos(to))


def true_bearing_of_plan_dir(vx, vy, plan_north):
    return normalized(math.degrees(math.atan2(vx, -vy)) + plan_north)


def plan_dir_of_true_bearing(b, plan_north):
    a = math.radians(normalized(b - plan_north))
    return (math.sin(a), -math.cos(a))


def scan_plan_north(world_minus_z_bearing, plan_rotation):        # ScanConverter.planNorthDeg
    return normalized(world_minus_z_bearing + math.degrees(plan_rotation))


def world_minus_z_bearing(heading, fx, fz, tx, ty, tz):           # ScanNorth.worldMinusZBearing
    if not math.isfinite(heading) or heading < 0:
        return None
    if ty <= 0.3:
        return None
    fl = math.hypot(fx, fz)
    tl = math.hypot(tx, tz)
    if fl < 0.25 or tl < 0.25:
        return None
    if (fx * tx + fz * tz) / (fl * tl) < math.cos(math.radians(10)):
        return None
    dx = fx / fl + tx / tl
    dz = fz / fl + tz / tl
    return normalized(heading - math.degrees(math.atan2(dx, -dz)))


def ang_diff(a, b):
    d = normalized(a - b)
    return 360 - d if d > 180 else d


# ============================================================ ScanConverter.convert's turn, copied
def turn(p, angle):
    c, s = math.cos(angle), math.sin(angle)
    return (c * p[0] + s * p[1], c * p[1] - s * p[0])


# ============================================================ a real compass, for the checks
# East-North-Up is the truth. ARKit's world is right-handed with y up and its own heading, so it is
# ENU turned about the vertical: world x = cos(g) E + sin(g) N ... built from a random angle g below.
def enu_to_world(g):
    """Returns f(e, n, u) -> (x, y, z) for an ARKit world turned by angle g about the vertical."""
    # Start from the right-handed y-up frame x=E, y=U, z=S (= -N), then turn it about y by g.
    def f(e, n, u):
        x0, y0, z0 = e, u, -n
        c, s = math.cos(g), math.sin(g)
        return (c * x0 - s * z0, y0, s * x0 + c * z0)
    return f


def bearing_of_world_dir(dx, dz, g):
    """True bearing of a level ARKit direction, worked out from ENU (no app formula used)."""
    c, s = math.cos(g), math.sin(g)
    # invert the turn about y: (x0, z0) = R(-g) (x, z)
    x0 = c * dx + s * dz
    z0 = -s * dx + c * dz
    e, n = x0, -z0
    return normalized(math.degrees(math.atan2(e, n)))


def check_chain(rng):
    worst = 0.0
    for _ in range(5000):
        g = rng.uniform(-math.pi, math.pi)                  # ARKit's unknown heading
        to_world = enu_to_world(g)
        x, _, z = to_world(0.0, 1.0, 0.0)                   # true north, in ARKit
        W = bearing_of_world_dir(0.0, -1.0, g)              # bearing of world -z (what the compass gives us)
        check(ang_diff(bearing_of_world_dir(x, z, g), 0.0) < 1e-9, "north is not bearing 0")
        A = rng.uniform(-math.pi / 4, math.pi / 4)          # ScanConverter's planRotation
        N = scan_plan_north(W, A)
        # (a) true north carried through turn() must be planDirection(ofTrueBearing: 0)
        p = turn((x, z), A)
        q = plan_dir_of_true_bearing(0.0, N)
        worst = max(worst, abs(p[0] - q[0]), abs(p[1] - q[1]))
        # (b) any direction: bearing from ENU == HouseModel.trueBearing of its turned plan vector
        b = rng.uniform(0, 360)
        e, n = math.sin(math.radians(b)), math.cos(math.radians(b))
        wx, _, wz = to_world(e, n, 0.0)
        pv = turn((wx, wz), A)
        worst = max(worst, ang_diff(true_bearing_of_plan_dir(pv[0], pv[1], N), b) / 1000)
        check(ang_diff(true_bearing_of_plan_dir(pv[0], pv[1], N), b) < 1e-7, "trueBearing wrong")
        # (c) wind from true F blows toward bearing F + 180: its turned plan vector == planBlowVector
        F = rng.uniform(0, 360)
        e, n = math.sin(math.radians(F + 180)), math.cos(math.radians(F + 180))
        wx, _, wz = to_world(e, n, 0.0)
        pv = turn((wx, wz), A)
        bv = plan_blow_vector(F, N)
        worst = max(worst, abs(pv[0] - bv[0]), abs(pv[1] - bv[1]))
    check(worst < 1e-9, "chain error %.3g" % worst)
    print("1. chain    world -> plan -> compass, 5000 random headings/turns: worst error %.2e  %s"
          % (worst, "OK" if worst < 1e-9 else "FAIL"))


def check_compass(rng):
    tried = used = 0
    worst = {"top": 0.0, "camera": 0.0}
    for _ in range(20000):
        g = rng.uniform(-math.pi, math.pi)
        W = bearing_of_world_dir(0.0, -1.0, g)
        to_world = enu_to_world(g)
        yaw = rng.uniform(0, 360)                           # where the camera looks (true bearing)
        pitch = math.radians(rng.uniform(-30, 80))          # + = camera tipped down
        roll = math.radians(rng.gauss(0, 6))                # phone leaning sideways
        h = (math.sin(math.radians(yaw)), math.cos(math.radians(yaw)), 0.0)        # ENU, level
        up = (0.0, 0.0, 1.0)
        f = tuple(math.cos(pitch) * h[i] - math.sin(pitch) * up[i] for i in range(3))
        t = tuple(math.sin(pitch) * h[i] + math.cos(pitch) * up[i] for i in range(3))
        # roll the top edge about the camera axis (Rodrigues; t is perpendicular to f)
        fxt = (f[1] * t[2] - f[2] * t[1], f[2] * t[0] - f[0] * t[2], f[0] * t[1] - f[1] * t[0])
        t = tuple(math.cos(roll) * t[i] + math.sin(roll) * fxt[i] for i in range(3))
        fw = to_world(*f)
        tw = to_world(*t)
        tried += 1
        for meaning, vec in (("top", t), ("camera", f)):
            if math.hypot(vec[0], vec[1]) < 1e-6:
                continue
            heading = normalized(math.degrees(math.atan2(vec[0], vec[1])))
            got = world_minus_z_bearing(heading, fw[0], fw[2], tw[0], tw[1], tw[2])
            if got is None:
                continue
            if meaning == "top":
                used += 1
            worst[meaning] = max(worst[meaning], ang_diff(got, W))
    ok = worst["top"] <= 5.01 and worst["camera"] <= 5.01
    check(ok, "compass reading error %s" % worst)
    print("2. compass  20000 random phone poses, %.0f%% usable: worst error %.2f deg if the compass "
          "measures the top edge, %.2f deg if it measures the camera direction  %s"
          % (100.0 * used / tried, worst["top"], worst["camera"], "OK" if ok else "FAIL"))


# ============================================================ rotating a house (app form) by 90 deg
def rot_pt(p):
    """Turn a plan point 90 degrees clockwise on the screen (x right, y down): (x, y) -> (-y, x)."""
    return [-p[1], p[0]]


def rotate_case(c):
    h = c["house"]
    house = {
        "walls": [dict(w, start=rot_pt(w["start"]), end=rot_pt(w["end"])) for w in h["walls"]],
        "rooms": [dict(r, center=rot_pt(r["center"]), size=[r["size"][1], r["size"][0]]) for r in h["rooms"]],
        "openings": [dict(o, position=rot_pt(o["position"]), outwardNormal=rot_pt(o["outwardNormal"]))
                     for o in h["openings"]],
        # CGRect [x, y, w, h]: corners (x, y) and (x + w, y + h) go to (-y, x) and (-(y + h), x + w)
        "garageRects": [[-(g[1] + g[3]), g[0], g[3], g[2]] for g in h["garageRects"]],
    }
    gen = {"position": rot_pt(c["generator"]["position"]),
           "exhaustAngle": c["generator"]["exhaustAngle"] + math.pi / 2}
    return dict(c, house=house, generator=gen)


def case_rows(c, plan_north, true_from):
    rooms, wins, rect = mpc.app_inputs(c["house"])
    gx, gy, exh = mpc.model_generator(c["generator"]["position"], c["generator"]["exhaustAngle"])
    w = c["weather"]
    rows = features.case_features(rooms, gx, gy, exh, w["windSpeed"], plan_wind_from(true_from, plan_north),
                                  w["outdoorTempC"], c["leakFactor"], wins, rect)
    return [[float(r[n]) for n in features.FEATURES] for r in rows]


def check_features(rng):
    worst = 0.0
    worst_name = ""
    n_rows = 0
    cases = mpc.build_cases()
    for c in cases:
        north = rng.uniform(0, 360)                         # the original plan's planNorthDeg
        true_from = c["weather"]["windFromDegrees"]         # NWS wind, a TRUE direction
        base = case_rows(c, north, true_from)
        r = c
        n = north
        for k in (1, 2, 3):
            r = rotate_case(r)
            n = normalized(n - 90.0)                        # content turned clockwise: plan top is now 90 deg less
            rows = case_rows(r, n, true_from)
            check(len(rows) == len(base), "row count changed: " + c["name"])
            for a_row, b_row in zip(base, rows):
                for j, (a, b) in enumerate(zip(a_row, b_row)):
                    err = abs(a - b) / max(1.0, abs(a))
                    if err > worst:
                        worst, worst_name = err, "%s, %d x 90 deg, %s" % (c["name"], k, features.FEATURES[j])
            n_rows += len(rows)
    ok = worst < 1e-9
    check(ok, "features changed under rotation: %.3g (%s)" % (worst, worst_name))
    print("3. features %d house cases x 3 turns (%d room rows x 30 features): worst relative change %.2e%s  %s"
          % (len(cases), n_rows, worst, (" (" + worst_name + ")") if worst > 0 else "", "OK" if ok else "FAIL"))

    # And the opposite, to show the check can fail: turn the plan but forget to turn north.
    c = cases[0]
    base = case_rows(c, 0.0, c["weather"]["windFromDegrees"])
    wrong = case_rows(rotate_case(c), 0.0, c["weather"]["windFromDegrees"])
    diff = max(abs(a - b) / max(1.0, abs(a)) for ar, br in zip(base, wrong) for a, b in zip(ar, br))
    check(diff > 1e-3, "control: forgetting north should change the features")
    print("   control: same turn with north left at 0 changes the features by up to %.0f%% (as it should)"
          % (100 * diff))


def main():
    rng = random.Random(20261215)
    check_chain(rng)
    check_compass(rng)
    check_features(rng)
    if FAILS:
        print("FAILED:")
        for f in FAILS[:20]:
            print("  " + f)
        sys.exit(1)
    print("all north checks passed")


if __name__ == "__main__":
    main()
