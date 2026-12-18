"""
check_plume_port.py - checks the Swift plume port (GenSpot/Services/PlumeModel.swift) and the indoor
temperature part of RoomFeatures.swift against the Python reference (pipeline/plume.py and
pipeline/features.py), on many random cases.

There is no Swift compiler here, so the Swift functions are copied below into Python LINE BY LINE,
in the same order and with Swift's own rules where they differ from Python:
  * Swift's max(a, b) is "b >= a ? b : a" and min(a, b) is "b < a ? b : a" (Python keeps the first
    of two equal values; only the sign of a zero can differ),
  * Swift's ternary "rH > 1e-6 ? max(0.0, along / rH) : 1.0" etc.
The PlumeParams default values are READ FROM PlumeModel.swift itself, so a wrong constant there
fails this check too. If you change PlumeModel.swift, change the copy below the same way.

Cases: random house boxes and points (on the walls and anywhere), generators outside, inside and
behind the house, exhaust pointed toward and away from the house, calm wind (u at u_min, wind 0),
points exactly downwind and upwind of the plume start, a point exactly AT the plume start (r_h = 0),
both the central constants (DEFAULTS) and the cautious ones (Briggs rise on), bbox given and not.

Run:  /tmp/venv/bin/python -I co-app/ios/parity/check_plume_port.py   (python3 -I also works)
Exit code 1 if the worst relative error is above 1e-9.
"""
import math
import os
import random
import re
import sys
import types

HERE = os.path.dirname(os.path.abspath(__file__))
PIPELINE = os.path.abspath(os.path.join(HERE, "..", "..", "pipeline"))
SWIFT_PLUME = os.path.abspath(os.path.join(HERE, "..", "GenSpot", "Services", "PlumeModel.swift"))
sys.path.insert(0, PIPELINE)
try:
    import features
except ImportError:
    sys.modules.setdefault("run_contam", types.ModuleType("run_contam"))
    import features
import plume

REL_TOL = 1e-9


# ============================================================ Swift semantics
def smax(*a):
    """Swift max(x, y, ...): for two values 'y >= x ? y : x', applied left to right."""
    r = a[0]
    for v in a[1:]:
        r = v if v >= r else r
    return r


def smin(*a):
    """Swift min(x, y, ...): for two values 'y < x ? y : x', applied left to right."""
    r = a[0]
    for v in a[1:]:
        r = v if v < r else r
    return r


def py_mod(x, m):
    """PlumeModel.pyMod (fmod, then fix the sign like Python)."""
    r = math.fmod(x, m)
    if r != 0:
        if (m < 0) != (r < 0):
            r += m
    else:
        r = -0.0 if m < 0 else 0.0
    return r


def radians(d):
    return d * (math.pi / 180.0)


# ============================================================ PlumeParams, read from the Swift file
SWIFT_TO_PY = {"jetLen": "jet_len", "uMin": "u_min", "uFrac": "u_frac", "sig0": "sig0",
               "sigthA": "sigth_a", "sigthB": "sigth_b", "sigzA": "sigz_a", "hEff": "h_eff",
               "buoyF13": "buoy_f13", "kPool": "k_pool", "kPoolU": "k_pool_u", "wallGain": "wall_gain",
               "wwFrac": "ww_frac", "angPow": "ang_pow", "shield": "shield", "cavity": "cavity",
               "lwCav": "lw_cav", "lwPow": "lw_pow", "wwPow": "ww_pow"}


def swift_defaults():
    src = open(SWIFT_PLUME).read()
    body = src.split("struct PlumeParams", 1)[1].split("static let defaults", 1)[0]
    vals = {}
    for name, num in re.findall(r"^\s*var (\w+) = ([-0-9.eE]+)", body, re.M):
        vals[name] = float(num)
    return vals


def swift_params(py_params):
    """A Swift PlumeParams with the given Python constants (camelCase keys)."""
    return {sw: float(py_params[pyk]) for sw, pyk in SWIFT_TO_PY.items()}


# ============================================================ PlumeModel.swift, line by line
def house_dims(points, bbox, wind_from_deg):
    lx = bbox[1] - bbox[0]
    ly = bbox[3] - bbox[2]
    to_dir = radians(py_mod(wind_from_deg + 180.0, 360.0))
    wx = math.sin(to_dir)
    wy = math.cos(to_dir)
    width = lx * abs(wy) + ly * abs(wx)
    height = -math.inf
    for p in points:
        height = smax(height, p[2])
    bs = smin(height, width)
    bl = smin(smax(height, width), 8 * bs)
    rlw = math.pow(bs, 0.67) * math.pow(bl, 0.33)
    return height, width, rlw


def jet_shift(gen_x, gen_y, exhaust_deg, bbox, jet_len):
    px = smin(smax(gen_x, bbox[0]), bbox[1])
    py = smin(smax(gen_y, bbox[2]), bbox[3])
    d_out = math.hypot(px - gen_x, py - gen_y)
    if d_out <= 0.0:
        return 0.0
    ed = radians(exhaust_deg)
    toward = (math.sin(ed) * (px - gen_x) + math.cos(ed) * (py - gen_y)) / d_out
    if toward <= 0.0:
        return jet_len
    return smin(jet_len, 0.5 * d_out / toward)


def co_at_openings(points, gen_x, gen_y, exhaust_deg, wind_speed, wind_from_deg, q_kg_per_hour, p, bbox=None):
    """points: list of (x, y, z, wallAzimuthDeg); p: Swift PlumeParams (camelCase dict)."""
    if not points:
        return []
    q = q_kg_per_hour * 1e6 / 3600.0
    u = smax(p["uMin"], p["uFrac"] * wind_speed)
    to_dir = radians(py_mod(wind_from_deg + 180.0, 360.0))
    wx = math.sin(to_dir)
    wy = math.cos(to_dir)

    if bbox is not None:
        box = bbox
    else:
        x0, x1, y0, y1 = math.inf, -math.inf, math.inf, -math.inf
        for o in points:
            x0 = smin(x0, o[0]); x1 = smax(x1, o[0])
            y0 = smin(y0, o[1]); y1 = smax(y1, o[1])
        box = (x0, x1, y0, y1)
    cx = (box[0] + box[1]) / 2
    cy = (box[2] + box[3]) / 2
    d_out = math.hypot(smax(box[0] - gen_x, 0, gen_x - box[1]),
                       smax(box[2] - gen_y, 0, gen_y - box[3]))
    height, width, rlw = house_dims(points, box, wind_from_deg)

    ed = radians(exhaust_deg)
    jl = jet_shift(gen_x, gen_y, exhaust_deg, box, p["jetLen"])
    sx = gen_x + jl * math.sin(ed)
    sy = gen_y + jl * math.cos(ed)
    h = p["hEff"]

    sig_th = smin(p["sigthA"] + p["sigthB"] / u, 1.2)
    k = p["kPool"] + p["kPoolU"] * u

    gen_up = (cx - gen_x) * wx + (cy - gen_y) * wy
    gen_cross = -(gen_x - cx) * wy + (gen_y - cy) * wx
    side = smax(0.0, abs(gen_cross) - width / 2)
    lateral_den = 2 * math.pow(0.3 * rlw, 2)
    lateral = math.exp(-math.pow(side, 2) / lateral_den)
    c_lw = 0.0
    if gen_up < 0:
        a = p["lwCav"] * q / (u * height * width)
        c_lw = a / (1 + math.pow(d_out / rlw, p["lwPow"])) * lateral
    ww_decay = 1.0 / (1 + math.pow(d_out / smax(p["wwFrac"] * rlw, 0.05), p["wwPow"]))
    d_house = math.hypot(cx - gen_x, cy - gen_y)
    house_len = smax(box[1] - box[0], box[3] - box[2])
    tan_sig_th = math.tan(sig_th)

    out = []
    for o in points:
        dx = o[0] - sx
        dy = o[1] - sy
        z = o[2]
        along = dx * wx + dy * wy
        cross = -dx * wy + dy * wx
        r_h = math.hypot(dx, dy)
        r = math.sqrt(dx * dx + dy * dy + math.pow(z - h, 2)) + 0.3

        c_plume = 0.0
        if along > 0.05:
            sy_ = p["sig0"] + along * tan_sig_th
            sz_ = p["sig0"] + p["sigzA"] * along
            hx = h + 1.6 * p["buoyF13"] * math.pow(along, 2.0 / 3.0) / u
            front = q / (2 * math.pi * u * sy_ * sz_)
            sideways = math.exp(-math.pow(cross, 2) / (2 * math.pow(sy_, 2)))
            up = math.exp(-math.pow(z - hx, 2) / (2 * math.pow(sz_, 2)))
            mirror = math.exp(-math.pow(z + hx, 2) / (2 * math.pow(sz_, 2)))
            c_plume = front * sideways * (up + mirror)

        c_pool = q / (2 * math.pi * k * r) * math.exp(-u * smax(r_h - along, 0.0) / (2 * k))

        wazm = radians(o[3])
        nx = math.sin(wazm)
        ny = math.cos(wazm)
        gx = gen_x - o[0]
        gy = gen_y - o[1]
        gd = math.hypot(gx, gy) + 1e-6
        facing = (nx * gx + ny * gy) / gd

        into_wall = -(nx * wx + ny * wy)
        c = c_plume + c_pool
        if into_wall > 0:
            downwind = smax(0.0, along / r_h) if r_h > 1e-6 else 1.0
            c *= 1.0 + p["wallGain"] * math.pow(into_wall, p["angPow"]) * ww_decay * downwind
        if facing < 0:
            c *= p["shield"] + (1 - p["shield"]) * math.pow(1 + facing, 2)

        if into_wall < 0:
            if gen_up > 0:
                c += p["cavity"] * q / (u * math.pow(house_len + d_house, 2)) * (-into_wall)
            c += c_lw * (-into_wall)
        out.append(c)
    return out


# ============================================================ RoomFeatures.swift: indoor temperature
def indoor_temp_range(t):
    if t > 20.0:
        return (t, t + 4.0)
    lo = smax(t + 3.0, 10.0)
    hi = 22.0
    return (lo, hi) if lo <= hi else (hi, lo)


def default_indoor_c(t):
    r = indoor_temp_range(t)
    return 0.5 * (r[0] + r[1])


def temp_diff(temp_c, indoor_temp_c):
    """FeatureScene.features: tIn = indoorTempC ?? defaultIndoorC(outdoorC: tempC); tIn - tempC."""
    t_in = indoor_temp_c if indoor_temp_c is not None else default_indoor_c(temp_c)
    return t_in - temp_c


# ============================================================ random cases
def random_case(rng):
    """One random situation: (points as dicts, gen dict, wind speed, wind from, q, bbox or None)."""
    w = rng.uniform(4, 20); d = rng.uniform(4, 14)
    x0 = rng.uniform(-10, 0); y0 = rng.uniform(-10, 0)
    bbox = (x0, x0 + w, y0, y0 + d)
    pts = []
    for _ in range(rng.randint(1, 25)):
        side = rng.randrange(5)
        z = rng.choice([0.3, 1.2, 1.5, 2.2, 3.9, rng.uniform(0.0, 7.0)])
        if side == 0:
            pts.append({"x": rng.uniform(bbox[0], bbox[1]), "y": bbox[3], "z": z, "wazm": 0.0})
        elif side == 1:
            pts.append({"x": bbox[1], "y": rng.uniform(bbox[2], bbox[3]), "z": z, "wazm": 90.0})
        elif side == 2:
            pts.append({"x": rng.uniform(bbox[0], bbox[1]), "y": bbox[2], "z": z, "wazm": 180.0})
        elif side == 3:
            pts.append({"x": bbox[0], "y": rng.uniform(bbox[2], bbox[3]), "z": z, "wazm": 270.0})
        else:
            pts.append({"x": rng.uniform(-30, 30), "y": rng.uniform(-30, 30), "z": z,
                        "wazm": rng.uniform(-90, 450)})
    # the roof point the app always adds
    pts.append({"x": (bbox[0] + bbox[1]) / 2, "y": (bbox[2] + bbox[3]) / 2, "z": rng.uniform(2.5, 9), "wazm": 0.0})

    cx, cy = (bbox[0] + bbox[1]) / 2, (bbox[2] + bbox[3]) / 2
    kind = rng.randrange(4)
    if kind == 0:                                    # inside the outline (garage)
        gen = {"x": rng.uniform(bbox[0], bbox[1]), "y": rng.uniform(bbox[2], bbox[3])}
    elif kind == 1:                                  # on the outline
        gen = {"x": bbox[1], "y": rng.uniform(bbox[2], bbox[3])}
    else:                                            # outside, 0.2 to 30 m away
        a = rng.uniform(0, 2 * math.pi); dist = rng.uniform(0.2, 30.0)
        gen = {"x": cx + (w / 2 + dist) * math.cos(a), "y": cy + (d / 2 + dist) * math.sin(a)}
    # exhaust: toward the house centre, away from it, or random
    to_house = math.degrees(math.atan2(cx - gen["x"], cy - gen["y"])) % 360.0
    gen["exhaust_dir"] = rng.choice([to_house, (to_house + 180.0) % 360.0, (to_house + 90.0) % 360.0,
                                     rng.uniform(-360, 720)])
    ws = rng.choice([0.0, 0.1, 0.5, 1.0, rng.uniform(0, 12)])        # 0 / 0.1 / 0.5 -> u = u_min
    # wind: from the generator toward the house (house downwind), the other way (generator behind
    # the house), or random
    wd = rng.choice([(to_house + 180.0) % 360.0, to_house, rng.uniform(-100, 460)])
    q = rng.choice([1.0, 0.15, rng.uniform(0.01, 3)])
    use_bbox = rng.random() < 0.85
    return pts, gen, ws, wd, q, (bbox if use_bbox else None)


def add_wind_line_points(pts, gen, ws, wd, bbox, params):
    """Points exactly downwind and upwind of the plume start, and one exactly AT it (r_h = 0)."""
    box = bbox
    if box is None:
        xs = [o["x"] for o in pts]; ys = [o["y"] for o in pts]
        box = (min(xs), max(xs), min(ys), max(ys))
    jl = plume.jet_shift(gen, box, params["jet_len"])
    ed = math.radians(gen["exhaust_dir"])
    sx, sy = gen["x"] + jl * math.sin(ed), gen["y"] + jl * math.cos(ed)
    to = math.radians((wd + 180.0) % 360.0)
    extra = [{"x": sx, "y": sy, "z": 1.2, "wazm": 0.0}]
    for dist in (0.5, 2.0, 7.0, -0.5, -2.0, -7.0):
        for az in (0.0, 90.0, 180.0, 270.0):
            extra.append({"x": sx + dist * math.sin(to), "y": sy + dist * math.cos(to), "z": 1.2, "wazm": az})
    return pts + extra


def main():
    rng = random.Random(15122026)
    sw_def = swift_defaults()
    # 1. the Swift constants must be plume.DEFAULTS, every one of them
    want = swift_params(plume.DEFAULTS)
    bad = {k: (sw_def.get(k), v) for k, v in want.items() if sw_def.get(k) != v}
    extra_keys = set(sw_def) - set(want)
    print("PlumeParams in PlumeModel.swift vs plume.DEFAULTS: %d constants, %s"
          % (len(want), "all equal" if not bad and not extra_keys else "DIFFERENT: %r %r" % (bad, extra_keys)))
    ok = not bad and not extra_keys

    # 2. co_at_openings: Swift copy vs plume.py
    worst_abs = 0.0; worst_rel = 0.0; n_vals = 0; worst_case = None; n_cases = 0
    for which, pyp in (("central", plume.DEFAULTS), ("cautious", plume.CAUTIOUS)):
        swp = swift_params(pyp) if which == "cautious" else sw_def   # central: the Swift file's own numbers
        for i in range(6000):
            pts, gen, ws, wd, q, bbox = random_case(rng)
            if i % 2 == 0:
                pts = add_wind_line_points(pts, gen, ws, wd, bbox, pyp)
            ref = plume.co_at_openings(pts, gen, ws, wd, q, None if which == "central" else pyp, bbox)
            got = co_at_openings([(o["x"], o["y"], o["z"], o["wazm"]) for o in pts], gen["x"], gen["y"],
                                 gen["exhaust_dir"], ws, wd, q, swp, bbox)
            n_cases += 1
            for a, b in zip(got, ref):
                n_vals += 1
                ab = abs(a - b)
                rel = ab / abs(b) if b != 0 else (0.0 if a == 0 else math.inf)
                worst_abs = max(worst_abs, ab)
                if rel > worst_rel:
                    worst_rel = rel; worst_case = (which, i, a, b)
            assert len(got) == len(ref)
    print("co_at_openings: %d cases (central + cautious), %d values: worst abs error %.3e mg/m3, "
          "worst relative error %.3e" % (n_cases, n_vals, worst_abs, worst_rel))
    if worst_rel > REL_TOL:
        print("  worst case:", worst_case)
        ok = False

    # 2b. jet_shift on its own (the four branches)
    worst_jet = 0.0
    for _ in range(20000):
        pts, gen, ws, wd, q, bbox = random_case(rng)
        box = bbox or (-5.0, 5.0, -3.0, 3.0)
        a = jet_shift(gen["x"], gen["y"], gen["exhaust_dir"], box, sw_def["jetLen"])
        b = plume.jet_shift(gen, box, plume.DEFAULTS["jet_len"])
        worst_jet = max(worst_jet, abs(a - b))
    print("jet_shift: 20000 cases, worst abs error %.3e m" % worst_jet)
    ok = ok and worst_jet <= 1e-12

    # 3. indoor temperature: default and f_temp_diff_c vs features.py
    worst_t = 0.0
    temps = [x / 4.0 for x in range(-160, 201)] + [19.0, 19.5, 19.999, 20.0, 20.0001, -7.0]
    for t in temps:
        worst_t = max(worst_t, abs(default_indoor_c(t) - features.default_indoor_c(t)))
        lo, hi = indoor_temp_range(t)
        plo, phi = features.indoor_temp_range(t)
        worst_t = max(worst_t, abs(lo - plo), abs(hi - phi))
    # f_temp_diff_c through case_features, with and without an entered indoor temperature
    room = {"rect": (0.0, 6.0, 0.0, 4.0), "floor_z": 0.0, "ceiling_h": 2.44,
            "ext_walls": [{"x0": 0.0, "y0": 4.0, "x1": 6.0, "y1": 4.0, "azm": 0.0, "len": 6.0}]}
    n_t = 0
    for _ in range(300):
        t = rng.uniform(-20, 40)
        ind = rng.choice([None, None, rng.uniform(t, t + 32)])
        row = features.case_features([room], 3.0, 10.0, 180.0, 2.0, 0.0, t, 1.0, [], None, None, indoor_c=ind)[0]
        worst_t = max(worst_t, abs(temp_diff(t, ind) - row["f_temp_diff_c"]))
        n_t += 1
    print("indoor temperature: %d outdoor temps + %d case_features rows: worst abs error %.3e C"
          % (len(temps), n_t, worst_t))
    print("  examples: default indoor at 0 C = %g, at 18 C = %g, at 19.5 C = %g, at 35 C = %g"
          % (default_indoor_c(0.0), default_indoor_c(18.0), default_indoor_c(19.5), default_indoor_c(35.0)))
    ok = ok and worst_t == 0.0

    print("RESULT:", "PASS" if ok else "FAIL")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
