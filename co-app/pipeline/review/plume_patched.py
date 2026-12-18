"""
plume_patched.py (physics review copy of plume.py) - how much generator CO sits outside each window, door and leak of a house.

CONTAM only moves air between rooms. It must be told the outdoor CO at every opening.
NIST used CFD (a full fluid-dynamics simulation) for that. We use a simple, explainable
plume formula with a few constants tuned so that the whole pipeline (plume -> CONTAM)
reproduces the pattern NIST published in TN 1637 (see tune_plume.py and
../validation/tn1637_comparison.csv).

The formula has five parts:
  1. Gaussian plume  - the wind carries the exhaust downwind and it spreads out sideways
                       and upward as it goes. Standard textbook air-pollution formula,
                       with ground reflection.
  2. Near-field pool - close to the generator the exhaust also spreads in all directions
                       by turbulent mixing. Modelled as steady diffusion from a point
                       source with eddy diffusivity k = k_pool + k_pool_u * wind, so it is
                       strongest in light wind.
  3. Exhaust jet     - the exhaust leaves the muffler fast, so the plume effectively
                       starts a little way out in the exhaust direction.
  4. Windward wall   - air that hits a wall head-on slows and piles up (the windward
                       eddy). Strongest when the wind is square to the wall (factor
                       cos(angle)^2) and only while the generator is inside that eddy
                       (length ~ww_frac*Rlw); beyond it the build-up switches off.
                       Openings on a wall that faces away from the generator are shielded.
  5. Leeward cavity  - behind a house the wind makes a slow eddy ("recirculation zone")
                       of length Rlw = BS^0.67 * BL^0.33 (ASHRAE; BS/BL = smaller/larger of
                       house height and width across the wind; TN 1637 eq. 3). A generator
                       inside it fills it with exhaust that reaches the back wall.
                       A generator upwind also leaks a little exhaust round to the back.

Units: positions in metres, wind speed in m/s, directions in degrees clockwise from north.
Wind direction is where the wind comes FROM (weather convention). CO out in mg/m3.
"""
import math

# Tunable constants.
# FITTED 15 Dec 2026 by tune_plume.py: Nelder-Mead (2 starts, 343 runs of 20 cases) over
# wall_gain, ww_frac, k_pool, k_pool_u, sigz_a, log-error loss, against 16 TN 1637 indoor
# peaks on the MH-A_(1) manufactured house (one 0.31 m2 window, 1 kg/h, 8 h).
# rms log error 0.24 (typical factor 1.3) on the fitted cases; see
# ../validation/tn1637_comparison.csv. k_pool and sigz_a ended on their bounds
# (0.01 and 0.5): the near-field "pool" term does almost all the work and the
# Gaussian plume matters mostly far downwind. lw_cav set separately from the shading of
# TN 1637 Fig. 6 (downwind cases: indoor CO there is low because the window is an
# outflow, so the indoor numbers can't constrain it). Other constants are hand-set
# starting values (physically reasonable, not fitted).
DEFAULTS = {
    "jet_len": 1.0,       # m the plume start is pushed out along the exhaust direction
    "u_min": 0.3,         # m/s floor on local wind near the ground
    "u_frac": 0.6,        # local wind at 1-2 m height as a fraction of the 10 m wind
    "sig0": 0.5,          # m initial plume width at the source
    "sigth_a": 0.20,      # rad base horizontal spread angle
    "sigth_b": 0.40,      # extra spread angle in light wind (rad * m/s)
    "sigz_a": 0.50,       # vertical spread per m travelled                     [fitted]
    "h_eff": 0.6,         # m effective release height (muffler + some rise of hot gas)
    "k_pool": 0.01,       # m2/s eddy diffusivity of the pool term in calm air  [fitted]
    "k_pool_u": 1.574,    # extra diffusivity per m/s of local wind (m): mixing near
                          # the house grows with wind speed                      [fitted]
    "wall_gain": 15.26,    # extra build-up on a wall the plume blows straight into [fitted]
    "ww_frac": 0.447,     # windward eddy length as a fraction of Rlw: build-up only
                          # while the generator is inside it, 1/(1+(d/(ww_frac*Rlw))^4) [fitted]
    "ang_pow": 2.0,       # build-up ~ cos(wind angle to wall)^2, i.e. ~ the wind's
                          # head-on pressure on the wall (fixed, not fitted)
    "shield": 0.15,       # fraction reaching an opening on a wall facing away from the generator
    "cavity": 0.25,       # strength of the leeward eddy term (generator upwind)
    "lw_cav": 45.0,       # strength of the leeward cavity (generator downwind)  [Fig. 6]
    "lw_pow": 8.0,        # sharpness of the leeward cavity edge at distance Rlw (steep:
                          # TN 1637: "well diluted outside the recirculation zone")
    "ww_pow": 4.0,        # sharpness of the windward eddy edge
    # ---- added by the physics review (pipeline/review/PHYSICS_REVIEW.md) ----
    "adv": 1.0,           # 1 = pool term uses the advection-diffusion point-source solution
                          # (CO cannot diffuse far UPWIND against the wind); 0 = old isotropic pool
    "ww_gate": 1.0,       # 1 = windward build-up only for openings DOWNWIND of the generator
                          # (fix for build-up appearing on the upwind wall when the generator
                          # is behind the house); 0 = old behaviour
    "buoy_f13": 0.0,      # (buoyancy flux F, m4/s3)^(1/3) of the hot exhaust for Briggs plume
                          # rise dh = 1.6 F^(1/3) x^(2/3) / u. ~0.35 for a 5 kW generator
                          # (288 C, ~0.009 m3/s exhaust; TN 1666). 0 = off (old behaviour)
    "jet_cap_away": 1.0,  # 1 = old: jet shift capped at half the distance to the house even when
                          # the exhaust points AWAY; 0 = cap only applies when pointing toward the house
}

# Which constants are multiplied in the robustness sweep (x0.5 / x2).
FITTED = ("k_pool", "k_pool_u", "sigz_a", "wall_gain", "ww_frac", "lw_cav")


def _wrap(a):
    return (a + 180.0) % 360.0 - 180.0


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


def co_at_openings(openings, gen, wind_speed, wind_dir, q_kg_h, params=None, bbox=None):
    """
    openings: list of dicts with x, y, z, wazm (wall facing, deg)
    gen:      dict with x, y, exhaust_dir (deg the exhaust points toward)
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

    # exhaust jet: virtual source pushed out (never more than half way to the house)
    ed = math.radians(gen["exhaust_dir"])
    to_c = math.atan2(cx - gen["x"], cy - gen["y"])
    toward_house = math.cos(ed - to_c)               # +1 exhaust points at the house centre
    if p["jet_cap_away"] or toward_house > 0:
        jl = min(p["jet_len"], 0.5 * d_out) if d_out > 0 else 0.0
    else:
        jl = p["jet_len"]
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
        along = dx * wx + dy * wy
        cross = -dx * wy + dy * wx
        r = math.sqrt(dx * dx + dy * dy + (z - h) ** 2) + 0.3

        # 1) Gaussian plume (only downwind)
        c_plume = 0.0
        if along > 0.05:
            sy_ = p["sig0"] + along * math.tan(sig_th)
            sz_ = p["sig0"] + p["sigz_a"] * along
            hx = h + 1.6 * p["buoy_f13"] * along ** (2.0 / 3.0) / u     # Briggs buoyant rise
            c_plume = (q / (2 * math.pi * u * sy_ * sz_)
                       * math.exp(-cross ** 2 / (2 * sy_ ** 2))
                       * (math.exp(-(z - hx) ** 2 / (2 * sz_ ** 2)) + math.exp(-(z + hx) ** 2 / (2 * sz_ ** 2))))

        # 2) calm-air pool around the generator (all directions, ground-reflected)
        c_pool = q / (2 * math.pi * k * r)
        if p["adv"]:
            # steady point source in a uniform wind u with eddy diffusivity k (ground-reflected):
            # C = q / (2 pi k r) * exp(-u (r - x) / (2 k)), x = distance downwind. Equal to the old
            # pool straight downwind, but decays upwind on the length scale 2k/u (~3 m here).
            # horizontal only: near the wall vertical mixing is fast, so height does not count
            # as "upwind" distance
            r_h = math.hypot(dx, dy)
            c_pool *= math.exp(-p["adv"] * u * max(r_h - along, 0.0) / (2 * k))

        # 4a) which way does this wall face relative to the generator?
        nx, ny = math.sin(math.radians(o["wazm"])), math.cos(math.radians(o["wazm"]))
        gx, gy = gen["x"] - o["x"], gen["y"] - o["y"]
        gd = math.hypot(gx, gy) + 1e-6
        facing = (nx * gx + ny * gy) / gd            # +1 wall faces the generator, -1 faces away

        # 4b) wind blowing into this wall -> build-up (fades fast for oblique wind)
        into_wall = -(nx * wx + ny * wy)             # +1 when wind blows straight at the wall
        c = c_plume + c_pool
        if into_wall > 0:
            gate = 1.0
            if p["ww_gate"]:
                # build-up needs the generator's plume to be blown INTO this wall: opening must be
                # downwind of the source (cos of angle between wind and source->opening >= 0)
                dh = math.hypot(dx, dy)
                gate = max(0.0, along / dh) if dh > 1e-6 else 1.0
            c *= 1.0 + p["wall_gain"] * into_wall ** p["ang_pow"] * ww_decay * gate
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


def mgm3_to_mass_fraction(c_mg_m3, rho_air=1.2041):
    return c_mg_m3 * 1e-6 / rho_air


def mgm3_to_ppm(c_mg_m3):
    return c_mg_m3 / 1.145       # CO at 25 C, 1 atm: 1 ppm = 1.145 mg/m3
