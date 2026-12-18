import json, math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
S = 3                                     # px per pt (iPhone @3x)
FLOOR = 6.096
F = "/mnt/project-files/co-app/ios/GenSpot/Resources/Fonts/"
MONO = "/usr/share/fonts/truetype/jetbrains-mono/JetBrainsMono-Medium.ttf"
def font(path, pt): return ImageFont.truetype(path, int(round(pt * S)))
BG = (3, 3, 5); ICE = (220, 223, 232); AMBER = (255, 204, 115); LOW = (115, 242, 179); DANGER = (255, 82, 77)
TEXT = (244, 244, 248); CAPTION = (140, 140, 142); AIRGREY = (140, 140, 148)
RED, YEL, GRN = (1.0, .32, .30), (1.0, .85, .35), (.45, .95, .70)

zone = json.load(open("/home/user/preview/zone.json"))
W_, H_ = 15.0, 9.8
hb = (-W_/2, -H_/2, W_/2, H_/2)
def dist_outline(x, y):
    dx = max(hb[0] - x, 0, x - hb[2]); dy = max(hb[1] - y, 0, y - hb[3]); return math.hypot(dx, dy)

# ---- three tiers (new spotLevel) + SpotHeat.score(for:)
for c in zone:
    if c["d"] < 0.9 or c["worst"] >= 9: c["tier"] = "red"
    elif c["level"] == "Lower": c["tier"] = "green"
    else: c["tier"] = "yellow"
def tier_score(c):
    if c["tier"] == "red": return 0.0
    if c["tier"] == "green": return 1.0
    t = (math.log10(9) - math.log10(max(c["worst"], 1e-6))) / (math.log10(9) - math.log10(0.1))
    return 0.30 + 0.20 * min(max(t, 0), 1)
scores = [tier_score(c) for c in zone]
import collections; print(collections.Counter(c["tier"] for c in zone))
# ---- makeGrid
xs = sorted(set(round(c["x"], 6) for c in zone)); step = 1.5
minX = min(c["x"] for c in zone); minY = min(c["y"] for c in zone)
cols = int(round((max(c["x"] for c in zone) - minX) / step)) + 1
rows = int(round((max(c["y"] for c in zone) - minY) / step)) + 1
grid = [[None] * cols for _ in range(rows)]
for c, s in zip(zone, scores):
    i = int(round((c["x"] - minX) / step)); j = int(round((c["y"] - minY) / step))
    if s > .5 and dist_outline(c["x"], c["y"]) < FLOOR: s = .5
    grid[j][i] = s if grid[j][i] is None else min(grid[j][i], s)
cover = (minX - step/2, minY - step/2, minX - step/2 + cols*step, minY - step/2 + rows*step)
def blend(px, py):
    fx = (px - minX) / step; fy = (py - minY) / step
    x0, y0 = math.floor(fx), math.floor(fy); tx, ty = fx - x0, fy - y0
    sm = wt = 0.0
    for i, j, w in ((x0, y0, (1-tx)*(1-ty)), (x0+1, y0, tx*(1-ty)), (x0, y0+1, (1-tx)*ty), (x0+1, y0+1, tx*ty)):
        if w <= 0 or i < 0 or j < 0 or i >= cols or j >= rows or grid[j][i] is None: continue
        sm += grid[j][i] * w; wt += w
    return None if wt <= 1e-6 else (sm / wt, wt)
def colour(s):
    s = min(max(s, 0), 1)
    a, b, t = (RED, YEL, s / .5) if s <= .5 else (YEL, GRN, (s - .5) / .5)
    return tuple(a[k] + (b[k] - a[k]) * t for k in range(3))
# ---- heatImage (120 px long side)
cw, ch = cover[2] - cover[0], cover[3] - cover[1]
asp = ch / cw
wpx, hpx = (120, max(1, min(120, round(120 * asp)))) if asp <= 1 else (max(1, min(120, round(120 / asp))), 120)
px_, py_ = cw / wpx, ch / hpx; floorM = FLOOR + math.hypot(px_, py_)
heat = np.zeros((hpx, wpx, 4), np.uint8)
for r in range(hpx):
    y = cover[1] + (r + .5) * py_
    for c in range(wpx):
        x = cover[0] + (c + .5) * px_
        bl = blend(x, y)
        if bl is None: continue
        s = min(max(bl[0], 0), 1)
        if s > .5 and dist_outline(x, y) < floorM: s = .5
        col = colour(s); a = .6 * min(1, bl[1] / .25)
        heat[r, c] = [round(col[0]*a*255), round(col[1]*a*255), round(col[2]*a*255), round(a*255)]
# ---- least CO spot
best = None
for c in zone:
    d = dist_outline(c["x"], c["y"])
    if d < FLOOR + .3: continue
    if best is None or c["worst"] < best[2] - 1e-9 or (abs(c["worst"] - best[2]) <= 1e-9 and d < best[3]):
        best = (c["x"], c["y"], c["worst"], d)
print("least CO spot", best)
NOW = (0.0, 9.0)
nowc = min(zone, key=lambda c: math.hypot(c["x"] - NOW[0], c["y"] - NOW[1]))
print("NOW nearest cell", nowc)

# ---- layout (pt)
WPT, PAD = 440, 20
MAPW, MAPH = WPT - 2 * PAD, 330
title_f = font(F + "Outfit-Light.ttf", 22); tag_f = font(MONO, 10); tiny_f = font(MONO, 8)
room_f = font(F + "Outfit-Medium.ttf", 9); link_f = font(F + "Outfit-SemiBold.ttf", 13)
def track_w(txt, f, tr): return sum(f.getlength(ch) for ch in txt) + tr * S * (len(txt) - 1)
def wrap(txt, f, tr, maxw):
    words, lines, cur = txt.split(" "), [], ""
    for w in words:
        t = (cur + " " + w).strip()
        if track_w(t, f, tr) <= maxw * S or not cur: cur = t
        else: lines.append(cur); cur = w
    return lines + [cur]
rule_lines = wrap("SAME LEVELS AS YOUR RESULT · NOT SAFE · NEVER GREEN INSIDE 20 FT", tag_f, 1.5, MAPW)
y = 26
title_y = y; y += 30 + 8
cap_y = y; y += 14 + 8 + 4
map_y = y; y += MAPH + 8
ends_y = y; y += 14 + 8
rule_y = y; y += 15 * len(rule_lines) + 10
link_y = y; y += 76
HPT = y + 10
img = Image.new("RGBA", (WPT * S, HPT * S), BG + (255,))
# faint top glow like the screen's TopGlow
tg = Image.new("RGBA", img.size, (0, 0, 0, 0)); ImageDraw.Draw(tg).ellipse([-200*S, -260*S, 640*S, 120*S], fill=(220, 223, 232, 16))
img = Image.alpha_composite(img, tg.filter(ImageFilter.GaussianBlur(40 * S)))

def glow_layer(draw_fn, radius_pt, strength=1.0):
    L = Image.new("RGBA", img.size, (0, 0, 0, 0)); draw_fn(ImageDraw.Draw(L))
    g = L.filter(ImageFilter.GaussianBlur(radius_pt * S))
    if strength != 1.0:
        a = np.array(g); a[..., 3] = np.clip(a[..., 3].astype(np.float32) * strength, 0, 255).astype(np.uint8); g = Image.fromarray(a)
    return g, L
def text_tracked(d, xy, txt, f, fill, tr=1.5):
    x, yy = xy
    for ch in txt:
        d.text((x, yy), ch, font=f, fill=fill); x += f.getlength(ch) + tr * S

# title + caption
g, L = glow_layer(lambda d: d.text((PAD*S, title_y*S), "Where to put it instead", font=title_f, fill=(255, 255, 255, 90)), 7)
img = Image.alpha_composite(img, g)
d = ImageDraw.Draw(img)
d.text((PAD*S, title_y*S), "Where to put it instead", font=title_f, fill=TEXT)
text_tracked(d, (PAD*S, cap_y*S), "TONIGHT'S WIND · DRAG THE EDGES TO FIT YOUR YARD", tag_f, CAPTION)

# ---- the map (SpotMapFrame: yard 30 ft each side + 10 ft room to grow, gutters L34 B28 else 8)
FTM = 0.3048
YARD = 30 * FTM; GROW = 10 * FTM
yard = (hb[0] - YARD, hb[1] - YARD, hb[2] + YARD, hb[3] + YARD)
world = (hb[0] - YARD - GROW, hb[1] - YARD - GROW, hb[2] + YARD + GROW, hb[3] + YARD + GROW)
plot = (34, 8, MAPW - 8, MAPH - 28)
wwd, wht = world[2] - world[0], world[3] - world[1]
sc = min((plot[2] - plot[0]) / wwd, (plot[3] - plot[1]) / wht)
pmx, pmy = (plot[0] + plot[2]) / 2, (plot[1] + plot[3]) / 2
ox = pmx - (world[0] + world[2]) / 2 * sc + PAD; oy = pmy - (world[1] + world[3]) / 2 * sc + map_y
def V(x, y): return ((x * sc + ox) * S, (y * sc + oy) * S)
def VR(x0, y0, x1, y1): a = V(x0, y0); b = V(x1, y1); return [a[0], a[1], b[0], b[1]]
yr = VR(*yard)
yard_mask = Image.new("L", img.size, 0); ImageDraw.Draw(yard_mask).rectangle(yr, fill=255)
def clip_comp(base, layer):
    a_ = np.array(layer); a_[..., 3] = (a_[..., 3].astype(np.uint16) * np.array(yard_mask) // 255).astype(np.uint8)
    return Image.alpha_composite(base, Image.fromarray(a_))
# 1. heat image, clipped to the yard
hr = VR(*cover); tw, th = int(round(hr[2] - hr[0])), int(round(hr[3] - hr[1]))
him = Image.fromarray(heat, "RGBa").resize((tw, th), Image.BICUBIC).convert("RGBA")
layer = Image.new("RGBA", img.size, (0, 0, 0, 0)); layer.paste(him, (int(round(hr[0])), int(round(hr[1]))))
img = clip_comp(img, layer)
# yard edge
ov = Image.new("RGBA", img.size, (0, 0, 0, 0)); ImageDraw.Draw(ov).rectangle(yr, outline=ICE + (115,), width=S)
img = Image.alpha_composite(img, ov)
# 2. 20 ft ring clipped to yard
rr = VR(hb[0] - FLOOR, hb[1] - FLOOR, hb[2] + FLOOR, hb[3] + FLOOR); rad = FLOOR * sc * S
def rounded_pts(r, rad, n=24):
    x0, y0, x1, y1 = r; pts = []
    for cx, cy, a0 in ((x1-rad, y0+rad, -90), (x1-rad, y1-rad, 0), (x0+rad, y1-rad, 90), (x0+rad, y0+rad, 180)):
        for k in range(n + 1):
            a = math.radians(a0 + 90 * k / n); pts.append((cx + rad * math.cos(a), cy + rad * math.sin(a)))
    return pts + [pts[0]]
def dashed(d, pts, dash, gap, fill, width):
    on, rem = True, dash * S
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        seg = math.hypot(x1 - x0, y1 - y0); t = 0
        while seg - t > 1e-6:
            m = min(rem, seg - t); a = (x0 + (x1-x0)*t/seg, y0 + (y1-y0)*t/seg); b = (x0 + (x1-x0)*(t+m)/seg, y0 + (y1-y0)*(t+m)/seg)
            if on: d.line([a, b], fill=fill, width=width)
            t += m; rem -= m
            if rem <= 1e-6: on = not on; rem = (dash if on else gap) * S
ring = rounded_pts(rr, rad)
g, _ = glow_layer(lambda dd: dashed(dd, ring, 4, 4, AMBER + (200,), 2 * S), 3)
img = clip_comp(img, g)
L = Image.new("RGBA", img.size, (0, 0, 0, 0)); dashed(ImageDraw.Draw(L), ring, 4, 4, AMBER + (230,), int(1 * S)); img = clip_comp(img, L)
d = ImageDraw.Draw(img)
d.text(((rr[0] + rr[2]) / 2, rr[1] - 3 * S), "20 FT", font=tiny_f, fill=AMBER, anchor="mb")
# 3. the plan
house = {"rooms": [("Bedroom 1", -4.5, -2.2, 6, 5.3), ("Bedroom 2", -4.5, 2.7, 6, 4.3), ("Living room", 1.0, -2.2, 5, 5.3),
                   ("Kitchen", 5.5, -2.2, 4, 5.3), ("Family room", 3.0, 2.7, 9, 4.3)]}
walls_out = [((-7.5, -4.9), (7.5, -4.9)), ((7.5, -4.9), (7.5, 4.9)), ((7.5, 4.9), (-7.5, 4.9)), ((-7.5, 4.9), (-7.5, -4.9))]
walls_in = [((-1.5, -4.9), (-1.5, 4.9)), ((-7.5, .6), (7.5, .6)), ((3.5, -4.9), (3.5, .6))]
ops = [(-4.5, -4.9, 0, -1, 1.0), (-7.5, -2.2, -1, 0, 1.0), (-4.5, 4.9, 0, 1, 1.0), (-7.5, 2.7, -1, 0, 1.0), (1.0, -4.9, 0, -1, 1.0),
       (2.6, -4.9, 0, -1, .9), (5.5, -4.9, 0, -1, 1.0), (7.5, -1.0, 1, 0, 1.0), (3.0, 4.9, 0, 1, 1.0), (6.0, 4.9, 0, 1, .9)]
d.rectangle(VR(*hb), fill=BG + (255,))
for nm, cx, cy, w, h in house["rooms"]:
    r = VR(cx - w/2, cy - h/2, cx + w/2, cy + h/2)
    ov = Image.new("RGBA", img.size, (0, 0, 0, 0)); ImageDraw.Draw(ov).rounded_rectangle(r, radius=2*S, fill=ICE + (18,), outline=ICE + (56,), width=max(1, int(.5*S)))
    img = Image.alpha_composite(img, ov)
ov = Image.new("RGBA", img.size, (0, 0, 0, 0)); od = ImageDraw.Draw(ov)
for a_, b_ in walls_in: od.line([V(*a_), V(*b_)], fill=(255, 255, 255, 64), width=int(.8 * S))
for a_, b_ in walls_out: od.line([V(*a_), V(*b_)], fill=ICE + (191,), width=int(1.6 * S))
img = Image.alpha_composite(img, ov)
bars = []
for x, y0, nx, ny, w in ops:
    al = (-ny, nx); hw = w / 2
    bars.append((V(x + al[0]*hw, y0 + al[1]*hw), V(x - al[0]*hw, y0 - al[1]*hw)))
g, _ = glow_layer(lambda dd: [dd.line(bb, fill=AMBER + (190,), width=3 * S) for bb in bars], 4)
img = Image.alpha_composite(img, g); d = ImageDraw.Draw(img)
for bb in bars: d.line(bb, fill=AMBER, width=3 * S)
for nm, cx, cy, w, h in house["rooms"]:
    r = VR(cx - w/2, cy - h/2, cx + w/2, cy + h/2); tw_ = room_f.getlength(nm)
    if tw_ + 6 * S <= r[2] - r[0]:
        d.text(((r[0] + r[2]) / 2, (r[1] + r[3]) / 2), nm, font=room_f, fill=CAPTION, anchor="mm")
# rulers
def ticks(lo_wall, hi_wall, out_lo, out_hi):
    T = [(lo_wall, True, None), (hi_wall, True, None)]
    for side, wall, out in ((-1, lo_wall, out_lo), (1, hi_wall, out_hi)):
        k = 5
        while k * FTM <= out + 1e-6:
            T.append((wall + side * k * FTM, k % 10 == 0, str(k) if k % 10 == 0 else None)); k += 5
        endft = round(out / FTM)
        if endft % 5: T.append((wall + side * out, True, str(endft)))
        else: T = [(p, m, (str(endft) if abs(p - (wall + side * out)) < 1e-6 else l)) for p, m, l in T]
    return T
ink = CAPTION
yv = VR(*yard); hv = VR(*hb)
by = yv[3] + 6 * S
d.line([(yv[0], by), (yv[2], by)], fill=ink, width=2)
for p, major, lab in ticks(hb[0], hb[2], YARD, YARD):
    x = V(p, 0)[0]; d.line([(x, by), (x, by + (4 if major else 2.5) * S)], fill=ink, width=2)
    if lab: d.text((x, by + 6 * S), lab, font=tiny_f, fill=ink, anchor="mt")
d.text(((hv[0] + hv[2]) / 2, by + 6 * S), "%d FT" % round(15 / FTM), font=tiny_f, fill=ICE, anchor="mt")
d.text((yv[0] - 9 * S, by + 6 * S), "FT", font=tiny_f, fill=ink, anchor="rt")
bx = yv[0] - 6 * S
d.line([(bx, yv[1]), (bx, yv[3])], fill=ink, width=2)
for p, major, lab in ticks(hb[1], hb[3], YARD, YARD):
    y_ = V(0, p)[1]; d.line([(bx, y_), (bx - (4 if major else 2.5) * S, y_)], fill=ink, width=2)
    if lab: d.text((bx - 6 * S, y_), lab, font=tiny_f, fill=ink, anchor="rm")
txt = Image.new("RGBA", (80 * S, 14 * S), (0, 0, 0, 0)); ImageDraw.Draw(txt).text((40 * S, 7 * S), "%d FT" % round(9.8 / FTM), font=tiny_f, fill=ICE, anchor="mm")
txt = txt.rotate(90, expand=True); cyh = (hv[1] + hv[3]) / 2
img.alpha_composite(txt, (int(bx - 12 * S - txt.size[0] / 2), int(cyh - txt.size[1] / 2))); d = ImageDraw.Draw(img)
# handles
for (hx, hy, across) in (((yv[0]+yv[2])/2, yv[1], True), ((yv[0]+yv[2])/2, yv[3], True), (yv[0], (yv[1]+yv[3])/2, False), (yv[2], (yv[1]+yv[3])/2, False)):
    w_, h_ = (18, 5) if across else (5, 18)
    d.rounded_rectangle([hx - w_/2*S, hy - h_/2*S, hx + w_/2*S, hy + h_/2*S], radius=2.5*S, fill=ICE + (217,))
# 4. best spot in the yard
def rank(c):
    lv = {"green": 0, "yellow": 1, "red": 2}[c["tier"]]
    return (lv, 0 if c["d"] >= FLOOR else 1, c["worst"], c["d"])
cand = [c for c in zone if yard[0] <= c["x"] <= yard[2] and yard[1] <= c["y"] <= yard[3]
        and not (hb[0]-.4 <= c["x"] <= hb[2]+.4 and hb[1]-.4 <= c["y"] <= hb[3]+.4)]
bestc = min(cand, key=rank); best = (bestc["x"], bestc["y"]); print("BEST", bestc, "ft", round(bestc["d"] / FTM))
bcol = {"green": LOW, "yellow": (255, 217, 89), "red": DANGER}[bestc["tier"]]
# dimension line from nearest point on the house box
nx0 = min(max(best[0], hb[0]), hb[2]); ny0 = min(max(best[1], hb[1]), hb[3])
pa, pb = V(nx0, ny0), V(*best)
dashed(d, [pa, pb], 3, 3, ICE + (153,), 2)
mx, my = (pa[0] + pb[0]) / 2, (pa[1] + pb[1]) / 2; lab = "%d FT" % round(bestc["d"] / FTM)
lw_ = tiny_f.getlength(lab)
d.rounded_rectangle([mx - lw_/2 - 3*S, my - 6*S, mx + lw_/2 + 3*S, my + 6*S], radius=3*S, fill=BG + (230,))
d.text((mx, my), lab, font=tiny_f, fill=ICE, anchor="mm")
bx_, by_ = pb
g, _ = glow_layer(lambda dd: dd.ellipse([bx_ - 8*S, by_ - 8*S, bx_ + 8*S, by_ + 8*S], outline=bcol + (230,), width=int(1.6*S) + 2), 5)
img = Image.alpha_composite(img, g); d = ImageDraw.Draw(img)
d.ellipse([bx_ - 8*S, by_ - 8*S, bx_ + 8*S, by_ + 8*S], outline=bcol, width=int(1.6 * S))
d.text((bx_, by_ + 11 * S), "BEST SPOT", font=tiny_f, fill=bcol, anchor="mt")
# 5. NOW dot
nx_, ny_ = V(*NOW)
g, _ = glow_layer(lambda dd: dd.ellipse([nx_ - 6*S, ny_ - 6*S, nx_ + 6*S, ny_ + 6*S], fill=(255, 255, 255, 230)), 6)
img = Image.alpha_composite(img, g); d = ImageDraw.Draw(img)
d.ellipse([nx_ - 4*S, ny_ - 4*S, nx_ + 4*S, ny_ + 4*S], fill=(255, 255, 255))
d.ellipse([nx_ - 9*S, ny_ - 9*S, nx_ + 9*S, ny_ + 9*S], outline=(255, 255, 255, 115), width=int(.8 * S))
d.text((nx_, ny_ - 11 * S), "NOW", font=tiny_f, fill=(255, 255, 255), anchor="mb")
# ---- legend: three dots + words
xx = PAD * S; yy = ends_y * S
for word, col in (("HIGH RISK", DANGER), ("WARNING", (255, 217, 89)), ("LOWER RISK", LOW)):
    cy_ = yy + 7 * S
    g, _ = glow_layer(lambda dd: dd.ellipse([xx, cy_ - 3*S, xx + 6*S, cy_ + 3*S], fill=col + (255,)), 4)
    img = Image.alpha_composite(img, g); d = ImageDraw.Draw(img)
    d.ellipse([xx, cy_ - 3*S, xx + 6*S, cy_ + 3*S], fill=col)
    text_tracked(d, (xx + 10 * S, yy), word, tag_f, col + (217,))
    xx += 10 * S + track_w(word, tag_f, 1.5) + 12 * S
for k, line in enumerate(rule_lines):
    text_tracked(d, (PAD * S, (rule_y + 15 * k) * S), line, tag_f, CAPTION)
cap_f = font(F + "Outfit-Regular.ttf", 13)
ft_ = round(bestc["d"] / FTM)
line = "Best spot: about %d ft from the house. Lower risk tonight, not the same as safe." % ft_
words, rows_, cur = line.split(" "), [], ""
for w in words:
    t = (cur + " " + w).strip()
    if cap_f.getlength(t) <= MAPW * S or not cur: cur = t
    else: rows_.append(cur); cur = w
rows_.append(cur)
for k, r_ in enumerate(rows_): d.text((PAD * S, (link_y + 18 * k) * S), r_, font=cap_f, fill=bcol)
d.text((PAD * S, (link_y + 18 * len(rows_) + 10) * S), "Try the best spot  →", font=link_f, fill=bcol)
img.convert("RGB").save("/home/user/preview/spot_map_preview_yard.png")
print(img.size)
