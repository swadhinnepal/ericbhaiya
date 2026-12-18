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

# ---- SpotHeat.scores
logs = np.log10(np.maximum([c["worst"] for c in zone], 0.001))
pool = sorted(l for l, c in zip(logs, zone) if dist_outline(c["x"], c["y"]) >= FLOOR)
def pct(s, q):
    pos = q * (len(s) - 1); k = int(math.floor(pos)); t = pos - k
    return s[k] if k + 1 >= len(s) else s[k] + (s[k+1] - s[k]) * t
lo, hi = pct(pool, .1), pct(pool, .9); span = hi - lo
scores = [1.0 if c["level"] == "Lower" else (0.5 if not span >= .02 else min(max(1 - (l - lo) / span, 0), 1)) for l, c in zip(logs, zone)]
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
MAPW, MAPH = WPT - 2 * PAD, 300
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
rule_lines = wrap("COMPARED ACROSS YOUR YARD · NOT SAFE · NEVER GREEN INSIDE 20 FT", tag_f, 1.5, MAPW)
y = 26
title_y = y; y += 30 + 8
cap_y = y; y += 14 + 8 + 4
map_y = y; y += MAPH + 8
bar_y = y; y += 4 + 8
ends_y = y; y += 14 + 8
rule_y = y; y += 15 * len(rule_lines) + 10
link_y = y; y += 30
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
text_tracked(d, (PAD*S, cap_y*S), "TONIGHT'S WIND · TAP A SPOT TO TRY IT", tag_f, CAPTION)

# ---- the map (PlanMapper, padding 12)
world = (min(cover[0], hb[0]), min(cover[1], hb[1]), max(cover[2], hb[2]), max(cover[3], hb[3]))
wwd, wht = world[2] - world[0], world[3] - world[1]
sc = min((MAPW - 24) / wwd, (MAPH - 24) / wht)
ox = (MAPW - wwd * sc) / 2 - world[0] * sc + PAD; oy = (MAPH - wht * sc) / 2 - world[1] * sc + map_y
def V(x, y): return ((x * sc + ox) * S, (y * sc + oy) * S)
def VR(x0, y0, x1, y1): a = V(x0, y0); b = V(x1, y1); return [a[0], a[1], b[0], b[1]]
# 1. heat image stretched smoothly
hr = VR(*cover); tw, th = int(round(hr[2] - hr[0])), int(round(hr[3] - hr[1]))
him = Image.fromarray(heat, "RGBa").resize((tw, th), Image.BICUBIC).convert("RGBA")
layer = Image.new("RGBA", img.size, (0, 0, 0, 0)); layer.paste(him, (int(round(hr[0])), int(round(hr[1]))))
img = Image.alpha_composite(img, layer)
# 2. 20 ft dashed rounded rect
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
img = Image.alpha_composite(img, g); d = ImageDraw.Draw(img)
dashed(d, ring, 4, 4, AMBER + (230,), int(1 * S))
lw = track_w("20 FT", tiny_f, 0); d.text(((rr[0] + rr[2]) / 2 - lw / 2, rr[1] - 3 * S - 10 * S), "20 FT", font=tiny_f, fill=AMBER)
# 3. the plan
house = {"rooms": [("Bedroom 1", -4.5, -2.2, 6, 5.3), ("Bedroom 2", -4.5, 2.7, 6, 4.3), ("Living room", 1.0, -2.2, 5, 5.3),
                   ("Kitchen", 5.5, -2.2, 4, 5.3), ("Family room", 3.0, 2.7, 9, 4.3)]}
walls_out = [((-7.5, -4.9), (7.5, -4.9)), ((7.5, -4.9), (7.5, 4.9)), ((7.5, 4.9), (-7.5, 4.9)), ((-7.5, 4.9), (-7.5, -4.9))]
walls_in = [((-1.5, -4.9), (-1.5, 4.9)), ((-7.5, .6), (7.5, .6)), ((3.5, -4.9), (3.5, .6))]
ops = [(-4.5, -4.9, 0, -1, 1.0), (-7.5, -2.2, -1, 0, 1.0), (-4.5, 4.9, 0, 1, 1.0), (-7.5, 2.7, -1, 0, 1.0), (1.0, -4.9, 0, -1, 1.0),
       (2.6, -4.9, 0, -1, .9), (5.5, -4.9, 0, -1, 1.0), (7.5, -1.0, 1, 0, 1.0), (3.0, 4.9, 0, 1, 1.0), (6.0, 4.9, 0, 1, .9)]
d.rectangle(VR(*hb), fill=BG + (217,))
for nm, cx, cy, w, h in house["rooms"]:
    r = VR(cx - w/2, cy - h/2, cx + w/2, cy + h/2)
    d.rounded_rectangle(r, radius=2 * S, fill=BG + (255,))
    ov = Image.new("RGBA", img.size, (0, 0, 0, 0)); ImageDraw.Draw(ov).rounded_rectangle(r, radius=2*S, fill=ICE + (18,), outline=ICE + (56,), width=max(1, int(.5*S)))
    img = Image.alpha_composite(img, ov); d = ImageDraw.Draw(img)
for a, b in walls_in: d.line([V(*a), V(*b)], fill=(255, 255, 255, 64), width=int(.8 * S))
ov = Image.new("RGBA", img.size, (0, 0, 0, 0)); od = ImageDraw.Draw(ov)
for a, b in walls_in: od.line([V(*a), V(*b)], fill=(255, 255, 255, 64), width=int(.8 * S))
for a, b in walls_out: od.line([V(*a), V(*b)], fill=ICE + (191,), width=int(1.6 * S))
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
# 4. least CO pin
bx, by = V(best[0], best[1])
g, _ = glow_layer(lambda dd: dd.ellipse([bx - 8*S, by - 8*S, bx + 8*S, by + 8*S], outline=LOW + (230,), width=int(1.6*S) + 2), 5)
img = Image.alpha_composite(img, g); d = ImageDraw.Draw(img)
d.ellipse([bx - 8*S, by - 8*S, bx + 8*S, by + 8*S], outline=LOW, width=int(1.6 * S))
d.text((bx, by + 11 * S), "LEAST CO", font=tiny_f, fill=LOW, anchor="mt")
# 5. NOW dot
nx_, ny_ = V(*NOW)
g, _ = glow_layer(lambda dd: dd.ellipse([nx_ - 6*S, ny_ - 6*S, nx_ + 6*S, ny_ + 6*S], fill=(255, 255, 255, 230)), 6)
img = Image.alpha_composite(img, g); d = ImageDraw.Draw(img)
d.ellipse([nx_ - 4*S, ny_ - 4*S, nx_ + 4*S, ny_ + 4*S], fill=(255, 255, 255))
d.ellipse([nx_ - 9*S, ny_ - 9*S, nx_ + 9*S, ny_ + 9*S], outline=(255, 255, 255, 115), width=int(.8 * S))
d.text((nx_, ny_ - 11 * S), "NOW", font=tiny_f, fill=(255, 255, 255), anchor="mb")
# ---- legend
grad = np.zeros((4 * S, MAPW * S, 4), np.uint8)
for x in range(MAPW * S):
    c = colour(x / (MAPW * S - 1)); grad[:, x] = [int(c[0]*255), int(c[1]*255), int(c[2]*255), 255]
gi = Image.fromarray(grad, "RGBA"); m = Image.new("L", gi.size, 0); ImageDraw.Draw(m).rounded_rectangle([0, 0, gi.size[0]-1, gi.size[1]-1], radius=2*S, fill=255)
bar = Image.new("RGBA", img.size, (0, 0, 0, 0)); bar.paste(gi, (PAD * S, bar_y * S), m)
gl = bar.filter(ImageFilter.GaussianBlur(5 * S)); a = np.array(gl); a[..., 3] = (a[..., 3] * .5).astype(np.uint8)
img = Image.alpha_composite(Image.alpha_composite(img, Image.fromarray(a)), bar); d = ImageDraw.Draw(img)
text_tracked(d, (PAD * S, ends_y * S), "MORE CO", tag_f, DANGER + (217,))
text_tracked(d, ((WPT - PAD) * S - track_w("LESS CO", tag_f, 1.5), ends_y * S), "LESS CO", tag_f, LOW + (217,))
for k, line in enumerate(rule_lines):
    text_tracked(d, (PAD * S, (rule_y + 15 * k) * S), line, tag_f, CAPTION)
d.text((PAD * S, link_y * S), "Try the least-CO spot  →", font=link_f, fill=LOW)
img.convert("RGB").save("/home/user/preview/spot_map_preview.png")
print(img.size)
