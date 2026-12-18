"""
plume.py - how much generator CO sits outside each window, door and leak of a house.

CONTAM only moves air between rooms. It must be told the outdoor CO at every opening.
NIST used CFD (a full fluid-dynamics simulation) for that. We use a simple, explainable
plume formula with a few constants tuned so that the whole pipeline (plume -> CONTAM)
reproduces NIST's published results (see tune_plume.py and ../validation/).

The formula has five parts:
  1. Gaussian plume  - the wind carries the exhaust downwind and it spreads out sideways
                       and upward as it goes. Standard textbook air-pollution formula,
                       with ground reflection. Optional Briggs plume rise for hot exhaust
                       (used only by the CAUTIOUS constants, see below).
  2. Near-field pool - close to the generator the exhaust also spreads by turbulent
                       mixing. Modelled as the exact steady solution for a point source
                       in a uniform wind with eddy diffusivity k = k_pool + k_pool_u * wind:
                       C = q / (2 pi k r) * exp(-u (r_h - x) / (2 k)).
                       Straight downwind (x = r_h) this is the plain 1/r "pool"; UPWIND it
                       dies away over about 2k/u (~3 m): CO cannot drift far against the wind.
  3. Exhaust jet     - the exhaust leaves the muffler fast, so the plume effectively
                       starts jet_len metres out in the exhaust direction. That start point
                       may move at most HALF WAY toward the house (it cannot pass through
                       the wall); an exhaust pointed away from the house is not limited.
  4. Windward wall   - air that hits a wall head-on slows and piles up (the windward
                       eddy). Strongest when the wind is square to the wall (factor
                       cos(angle)^2), only while the generator is inside that eddy
                       (length ~ww_frac*Rlw), and only for openings that are DOWNWIND of
                       the generator (factor max(0, cos angle between the wind and the
                       generator->opening line)): exhaust cannot pile up on a wall that the
                       wind carries it away from. Openings on a wall that faces away from
                       the generator are shielded.
  5. Leeward cavity  - behind a house the wind makes a slow eddy ("recirculation zone")
                       of length Rlw = BS^0.67 * BL^0.33 (ASHRAE; BS/BL = smaller/larger of
                       house height and width across the wind; TN 1637 eq. 3). A generator
                       inside it fills it with exhaust that reaches the back wall.
                       A generator upwind also leaks a little exhaust round to the back.

Round-2 changes (Dec 2026, see review/ROUND2_CHANGES.md): parts 2 (upwind decay), 3 (jet
limit only toward the house) and 4 (downwind gate) were fixed after the physics review
found CO being put on walls UPWIND of the generator.

TWO SETS OF CONSTANTS. NIST's two generator studies disagree by up to ~30x a few metres
out, and no single smooth formula matches both (review/PHYSICS_REVIEW.md, finding 1):
  DEFAULTS ("central")  - fitted to NIST TN 1637 (Wang & Emmerich 2009: one-story house,
                          CFD0 isothermal RANS CFD + CONTAM). The app computes its model
                          inputs (features) with THESE constants only.
  CAUTIOUS              - fitted mainly to NIST TN 1666 (Wang, Emmerich & Powell 2010: two-
                          story house, FDS large-eddy CFD with the hot exhaust jet), with a
                          heavy penalty for falling below TN 1637. Used only to make a second,
                          more cautious set of training labels (not for the app's features).

Units: positions in metres, wind speed in m/s, directions in degrees clockwise from north.
Wind direction is where the wind comes FROM (weather convention). CO out in mg/m3.
"""
import math

# ---------------------------------------------------------------- constants
# CENTRAL constants. FITTED 15 Dec 2026 by tune_plume.py (round 2): Nelder-Mead on the logs
# of the [fitted] constants against 17 TN 1637 indoor peaks (MH-A_(1) house, one open window,
# 1 kg/h, 8 h). See ../validation/tn1637_fit_v3.json and plume_params_central.json.
# Constants marked [bound] ended on a fitting limit (reported honestly, not hidden): jet_len at
# its 0.3 m floor (TN 1637 shows almost no effect of the exhaust direction: 142 vs 134 mg/m3)
# and k_pool at 0.01 (it hardly matters: k = k_pool + k_pool_u * u with u >= 0.3 m/s).
# rms log error 0.187 on the fitted TN 1637 cases (typical factor 1.2); round 1 had 0.325
# on the same corrected targets.
# lw_cav is set separately from the shading of TN 1637 Fig. 6 (outdoor CO at the back wall).
# Other constants are hand-set, physically reasonable starting values (not fitted).
DEFAULTS = {
    "jet_len": 0.3066,    # m the plume start is pushed out along the exhaust direction [fitted, bound]
    "u_min": 0.3,         # m/s floor on local wind near the ground
    "u_frac": 0.6,        # local wind at 1-2 m height as a fraction of the 10 m wind
    "sig0": 0.5,          # m initial plume width at the source
    "sigth_a": 0.20,      # rad base horizontal spread angle
    "sigth_b": 0.40,      # extra spread angle in light wind (rad * m/s)
    "sigz_a": 0.0873,     # vertical spread per m travelled                        [fitted]
    "h_eff": 0.6,         # m effective release height (muffler height)
    "buoy_f13": 0.0,      # (buoyancy flux F, m4/s3)^(1/3) of the hot exhaust, Briggs rise
                          # dh = 1.6 F^(1/3) x^(2/3) / u. 0 here: TN 1637's CFD had no hot
                          # exhaust, so the central constants must not add plume rise.
    "k_pool": 0.0104,     # m2/s eddy diffusivity of the pool term in calm air [fitted, bound]
    "k_pool_u": 1.8535,   # extra diffusivity per m/s of local wind (m)            [fitted]
    "wall_gain": 29.4204, # extra build-up on a wall the plume blows straight into [fitted]
    "ww_frac": 0.4424,    # windward eddy length as a fraction of Rlw: build-up only
                          # while the generator is inside it, 1/(1+(d/(ww_frac*Rlw))^ww_pow) [fitted]
    "ang_pow": 2.0,       # build-up ~ cos(wind angle to wall)^2, i.e. ~ the wind's
                          # head-on pressure on the wall (fixed, not fitted)
    "shield": 0.15,       # fraction reaching an opening on a wall facing away from the generator
    "cavity": 0.25,       # strength of the leeward eddy term (generator upwind)
    "lw_cav": 45.0,       # strength of the leeward cavity (generator downwind)     [Fig. 6]
    "lw_pow": 8.0,        # sharpness of the leeward cavity edge at distance Rlw (steep:
                          # TN 1637: "well diluted outside the recirculation zone")
    "ww_pow": 4.0,        # sharpness of the windward eddy edge
}

# CAUTIOUS constants: only the values that differ from DEFAULTS. FITTED 15 Dec 2026 by
# tune_plume.py --fit-cautious (../validation/plume_params_cautious.json): Nelder-Mead (2 starts)
# on 24 TN 1666 cases (DH-B_(2) house) + the 17 TN 1637 cases, where falling BELOW a TN 1637
# number costs 10x more than exceeding it. rms log error: TN 1666 0.94 on DH-B_(2) and 0.95 on
# DH-C_(1) (never fitted; round 1: 2.10 / 2.25); TN 1637 0.91 (mostly ABOVE NIST, on purpose).
# It still falls up to 1.8x below TN 1637 at 0.9 m (S1, 10 m/s), so it is NOT higher than the
# central constants everywhere: an upper estimate is max(central, cautious).
# Five constants ended on a fitting limit [bound]: the formula is being stretched to reach
# TN 1666's far field (a narrow, hot plume that stays near window height in moderate wind).
CAUTIOUS_OVERRIDES = {
    "wall_gain": 39.9989,   # [bound] windward build-up
    "ww_frac": 0.1578,      # windward eddy length / Rlw
    "ww_pow": 1.0962,       # slow fade of the windward build-up with distance
    "k_pool_u": 2.9999,     # [bound] pool diffusivity per m/s of wind
    "sigz_a": 0.0300,       # [bound] vertical spread per m (about Pasquill class D-E)
    "sigth_a": 0.0300,      # [bound] base horizontal spread angle (rad)
    "buoy_f13": 0.2912,     # Briggs plume rise of the hot exhaust (physical value ~0.35)
    "jet_len": 3.2691,      # m the exhaust jet carries the plume start
}

CAUTIOUS = dict(DEFAULTS, **CAUTIOUS_OVERRIDES)
PARAM_SETS = {"central": DEFAULTS, "cautious": CAUTIOUS}

# Which constants are multiplied in the robustness sweep (x0.5 / x2).
FITTED = ("k_pool", "k_pool_u", "sigz_a", "wall_gain", "ww_frac", "lw_cav")


# ---------------------------------------------------------------- unit conversions
# ppm of a gas is a MOLE fraction (parts per million of molecules), so it does not change
# with temperature; mg/m3 does (warm air is thinner). CONTAM works in kg of CO per kg of air.
M_AIR = 28.965           # g/mol, dry air
M_CO = 28.010            # g/mol, carbon monoxide
P_ATM = 101325.0         # Pa
R_AIR = 287.055          # J/(kg K), gas constant of dry air
FEATURE_MGM3_PER_PPM = 1.145   # fixed scale for the app's plume FEATURES (CO at 25 C, 1 atm).
                               # It is only a unit scale for model inputs, so it never changes.


def air_density(temp_c):
    """Density of dry air (kg/m3) at temp_c and 1 atm (ideal gas)."""
    return P_ATM / (R_AIR * (temp_c + 273.15))


def mgm3_to_mass_fraction(c_mg_m3, temp_c=20.0):
    """CO concentration (mg/m3) in air at temp_c -> kg CO per kg air (what CONTAM uses)."""
    return c_mg_m3 * 1e-6 / air_density(temp_c)


def mass_fraction_to_ppm(mf):
    """kg CO per kg air -> ppm (mole fraction x 1e6). Independent of temperature."""
    return mf * (M_AIR / M_CO) * 1e6


def ppm_to_mgm3(ppm, temp_c=20.0):
    """ppm -> mg/m3 at temp_c (for comparing with NIST, which reports mg/m3)."""
    return ppm * 1e-6 / (M_AIR / M_CO) * air_density(temp_c) * 1e6


def mgm3_to_ppm(c_mg_m3):
    """Outdoor plume value -> 'feature ppm' (fixed 25 C scale, see FEATURE_MGM3_PER_PPM)."""
    return c_mg_m3 / FEATURE_MGM3_PER_PPM


# ---------------------------------------------------------------- geometry helpers
def house_dims(openings, bbox, wind_dir):
    """(height, width across the wind, Rlw) of the house."""
    if bbox:
        lx, ly = bbox[1] - bbox[0], bbox[3] - bbox[2]
    else:
        xs = [o["x"] for o in openings]; ys = [o["y"] for o in openings]
        lx, ly = max(xs) - min(xs), max(ys) - min(ys)
    to_dir = math.radians((wind_dir + 180.0) % 360.0)
    wx, wy = math.sin(to_dir), math.cos(to_dir)
    width = lx * abs(wy) + ly * abs(wx)
    height = max(o["z"] for o in openings)
    bs, bl = min(height, width), max(height, width)
    bl = min(bl, 8 * bs)
    rlw = bs ** 0.67 * bl ** 0.33
    return height, width, rlw


def jet_shift(gen, bbox, jet_len):
    """
    How far (m) the plume's virtual start point moves along the exhaust direction.
    The exhaust jet carries the CO jet_len metres out, but the start point may move at
    most HALF the distance to the house outline in the direction of the house (it cannot
    go through the wall). Only the part of the shift that points at the house counts, so
    an exhaust pointed sideways or away from the house gets the full jet_len.
    """
    x0, x1, y0, y1 = bbox
    # nearest point of the house outline (a rectangle) to the generator
    px = min(max(gen["x"], x0), x1)
    py = min(max(gen["y"], y0), y1)
    d_out = math.hypot(px - gen["x"], py - gen["y"])
    if d_out <= 0.0:
        return 0.0                      # generator inside the outline (e.g. a garage)
    ed = math.radians(gen["exhaust_dir"])
    toward = (math.sin(ed) * (px - gen["x"]) + math.cos(ed) * (py - gen["y"])) / d_out
    if toward <= 0.0:
        return jet_len                  # pointing sideways or away: nothing in the way
    return min(jet_len, 0.5 * d_out / toward)


# ---------------------------------------------------------------- the formula
def co_at_openings(openings, gen, wind_speed, wind_dir, q_kg_h, params=None, bbox=None):
    """
    openings: list of dicts with x, y, z, wazm (wall facing, deg)
    gen:      dict with x, y, exhaust_dir (deg the exhaust points toward)
    params:   constants to use instead of DEFAULTS (e.g. CAUTIOUS); missing keys = DEFAULTS
    bbox:     (x0, x1, y0, y1) outline of the whole building; default = box round the openings
    returns:  list of CO concentrations in mg/m3, one per opening
    """
    p = dict(DEFAULTS)
    if params:
        p.update(params)
    q = q_kg_h * 1e6 / 3600.0                  # mg/s
    u = max(p["u_min"], p["u_frac"] * wind_speed)
    to_dir = math.radians((wind_dir + 180.0) % 360.0)   # direction the wind blows toward
    wx, wy = math.sin(to_dir), math.cos(to_dir)          # unit vector (east, north)

    if bbox is None:
        xs = [o["x"] for o in openings]; ys = [o["y"] for o in openings]
        bbox = (min(xs), max(xs), min(ys), max(ys))
    cx, cy = (bbox[0] + bbox[1]) / 2, (bbox[2] + bbox[3]) / 2
    # generator distance from the house outline
    d_out = math.hypot(max(bbox[0] - gen["x"], 0, gen["x"] - bbox[1]),
                       max(bbox[2] - gen["y"], 0, gen["y"] - bbox[3]))
    height, width, rlw = house_dims(openings, bbox, wind_dir)

    # 3) exhaust jet: virtual source pushed out along the exhaust direction
    ed = math.radians(gen["exhaust_dir"])
    jl = jet_shift(gen, bbox, p["jet_len"])
    sx = gen["x"] + jl * math.sin(ed)
    sy = gen["y"] + jl * math.cos(ed)
    h = p["h_eff"]

    sig_th = min(p["sigth_a"] + p["sigth_b"] / u, 1.2)
    k = p["k_pool"] + p["k_pool_u"] * u

    # where is the generator relative to the house and wind?
    gen_up = (cx - gen["x"]) * wx + (cy - gen["y"]) * wy        # >0: generator upwind of centre
    gen_cross = -(gen["x"] - cx) * wy + (gen["y"] - cy) * wx   # sideways offset from centre
    lateral = math.exp(-max(0.0, abs(gen_cross) - width / 2) ** 2 / (2 * (0.3 * rlw) ** 2))
    # leeward cavity concentration (generator downwind, within ~Rlw of the house)
    c_lw = 0.0
    if gen_up < 0:
        c_lw = (p["lw_cav"] * q / (u * height * width)
                / (1 + (d_out / rlw) ** p["lw_pow"]) * lateral)
    ww_decay = 1.0 / (1 + (d_out / max(p["ww_frac"] * rlw, 0.05)) ** p["ww_pow"])
    d_house = math.hypot(cx - gen["x"], cy - gen["y"])
    house_len = max(bbox[1] - bbox[0], bbox[3] - bbox[2])

    out = []
    for o in openings:
        dx, dy = o["x"] - sx, o["y"] - sy
        z = o["z"]
        along = dx * wx + dy * wy                     # metres downwind of the source
        cross = -dx * wy + dy * wx                    # metres to the side of the wind line
        r_h = math.hypot(dx, dy)                      # horizontal distance source -> opening
        r = math.sqrt(dx * dx + dy * dy + (z - h) ** 2) + 0.3

        # 1) Gaussian plume (only downwind), with optional Briggs rise of the hot exhaust
        c_plume = 0.0
        if along > 0.05:
            sy_ = p["sig0"] + along * math.tan(sig_th)
            sz_ = p["sig0"] + p["sigz_a"] * along
            hx = h + 1.6 * p["buoy_f13"] * along ** (2.0 / 3.0) / u
            c_plume = (q / (2 * math.pi * u * sy_ * sz_)
                       * math.exp(-cross ** 2 / (2 * sy_ ** 2))
                       * (math.exp(-(z - hx) ** 2 / (2 * sz_ ** 2)) + math.exp(-(z + hx) ** 2 / (2 * sz_ ** 2))))

        # 2) near-field pool: point source in a uniform wind (ground-reflected). The exp()
        #    factor is 1 straight downwind and shrinks upwind over the length 2k/u.
        #    Horizontal distances only: near a wall vertical mixing is fast, so being higher
        #    up does not count as being "upwind".
        c_pool = q / (2 * math.pi * k * r) * math.exp(-u * max(r_h - along, 0.0) / (2 * k))

        # 4a) which way does this wall face relative to the generator?
        nx, ny = math.sin(math.radians(o["wazm"])), math.cos(math.radians(o["wazm"]))
        gx, gy = gen["x"] - o["x"], gen["y"] - o["y"]
        gd = math.hypot(gx, gy) + 1e-6
        facing = (nx * gx + ny * gy) / gd            # +1 wall faces the generator, -1 faces away

        # 4b) wind blowing into this wall -> build-up (fades fast for oblique wind), but only
        #     if the wind carries the exhaust toward this opening (opening downwind of source)
        into_wall = -(nx * wx + ny * wy)             # +1 when wind blows straight at the wall
        c = c_plume + c_pool
        if into_wall > 0:
            downwind = max(0.0, along / r_h) if r_h > 1e-6 else 1.0
            c *= 1.0 + p["wall_gain"] * into_wall ** p["ang_pow"] * ww_decay * downwind
        if facing < 0:
            c *= p["shield"] + (1 - p["shield"]) * (1 + facing) ** 2

        if into_wall < 0:
            # 5a) generator upwind: a little exhaust reaches the back via the wake
            if gen_up > 0:
                c += p["cavity"] * q / (u * (house_len + d_house) ** 2) * (-into_wall)
            # 5b) generator downwind inside the leeward cavity
            c += c_lw * (-into_wall)

        out.append(c)
    return out
