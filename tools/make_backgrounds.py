"""
NeonPlayer background generator.

Draws original neon wallpapers (still PNGs) and looping animated GIFs from
code only: no photos, no third-party art, so every result belongs to the app.

    python tools/make_backgrounds.py <output folder>
"""
import math
import random
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = Path(sys.argv[1] if len(sys.argv) > 1 else "assets/backgrounds")
OUT.mkdir(parents=True, exist_ok=True)

W, H = 1080, 1920          # phone wallpaper
S = 2                      # supersampling for smooth edges
FONT_IMPACT = "C:/Windows/Fonts/impact.ttf"


# ----------------------------------------------------------------- helpers ---

def hexrgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def vgrad(w, h, stops):
    """Vertical gradient. stops = [(0..1, '#rrggbb'), ...] -> float array HxWx3 (0..1)."""
    ys = np.linspace(0, 1, h)
    out = np.zeros((h, 3))
    pos = [p for p, _ in stops]
    cols = np.array([hexrgb(c) for _, c in stops]) / 255
    for ch in range(3):
        out[:, ch] = np.interp(ys, pos, cols[:, ch])
    return np.repeat(out[:, None, :], w, axis=1)


def to_img(arr):
    return Image.fromarray((np.clip(arr, 0, 1) * 255).astype(np.uint8), "RGB")


def to_arr(img):
    return np.asarray(img.convert("RGB")).astype(np.float64) / 255


def add_glow(base, layer, radii=(6, 18, 48), strength=(1.0, 0.8, 0.6)):
    """Neon: the sharp layer plus several blurred copies, added (screen-like) on base."""
    b = to_arr(base)
    sharp = to_arr(layer)
    acc = b + sharp
    for r, k in zip(radii, strength):
        acc += to_arr(layer.filter(ImageFilter.GaussianBlur(r))) * k
    return to_img(acc)


def blank(w=W * S, h=H * S):
    return Image.new("RGB", (w, h), (0, 0, 0))


def down(img, w=W, h=H):
    return img.resize((w, h), Image.LANCZOS)


def stars(draw, w, h, n, seed, ymax=1.0, size=(1, 3)):
    rnd = random.Random(seed)
    for _ in range(n):
        x, y = rnd.random() * w, rnd.random() * h * ymax
        r = rnd.uniform(*size)
        a = rnd.randint(120, 255)
        draw.ellipse([x - r, y - r, x + r, y + r], fill=(a, a, a))


def noise_overlay(arr, amount=0.025, seed=1):
    rng = np.random.default_rng(seed)
    return arr + rng.normal(0, amount, arr.shape[:2])[..., None]


def save(img, name):
    path = OUT / name
    img.save(path, optimize=True)
    print("ok", path.name, img.size)


# --------------------------------------------------------- 1. gothic moon ---

def gothic_cathedral():
    w, h = W * S, H * S
    sky = vgrad(w, h, [(0, "#07020f"), (0.45, "#1a0830"), (0.75, "#2b0c3a"), (1, "#0a0410")])
    base = to_img(noise_overlay(sky, 0.01))
    d = ImageDraw.Draw(base)
    stars(d, w, h, 380, 7, ymax=0.6)

    # Moon with halo.
    moon = blank()
    md = ImageDraw.Draw(moon)
    cx, cy, r = w * 0.62, h * 0.24, w * 0.17
    md.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(235, 225, 255))
    base = add_glow(base, moon, radii=(20, 80, 220), strength=(0.9, 0.7, 0.5))
    # Craters.
    d = ImageDraw.Draw(base)
    for dx, dy, rr in [(-0.3, -0.2, 0.18), (0.25, 0.1, 0.12), (-0.05, 0.35, 0.1), (0.35, -0.35, 0.07)]:
        x, y, q = cx + dx * r, cy + dy * r, rr * r
        d.ellipse([x - q, y - q, x + q, y + q], fill=(205, 195, 230))

    # Cathedral silhouette.
    sil = Image.new("L", (w, h), 0)
    sd = ImageDraw.Draw(sil)
    ground = h * 0.86
    def spire(x, top, half):
        sd.polygon([(x - half, ground), (x - half, top + half * 3), (x, top), (x + half, top + half * 3), (x + half, ground)], fill=255)
    sd.rectangle([w * 0.18, h * 0.55, w * 0.82, ground], fill=255)          # nave
    spire(w * 0.5, h * 0.30, w * 0.07)                                      # central tower
    spire(w * 0.28, h * 0.40, w * 0.055)
    spire(w * 0.72, h * 0.40, w * 0.055)
    spire(w * 0.12, h * 0.52, w * 0.035)
    spire(w * 0.88, h * 0.52, w * 0.035)
    for x in np.linspace(w * 0.2, w * 0.8, 9):                              # pinnacles
        sd.polygon([(x - w * 0.012, h * 0.55), (x, h * 0.51), (x + w * 0.012, h * 0.55)], fill=255)
    sd.rectangle([0, ground, w, h], fill=255)
    base.paste((6, 2, 10), mask=sil)

    # Neon rose window + arched windows.
    neon = blank()
    nd = ImageDraw.Draw(neon)
    rcx, rcy, rr = w * 0.5, h * 0.62, w * 0.09
    nd.ellipse([rcx - rr, rcy - rr, rcx + rr, rcy + rr], outline=(255, 40, 120), width=int(7 * S))
    for k in range(12):
        a = k * math.pi / 6
        nd.line([(rcx, rcy), (rcx + rr * math.cos(a), rcy + rr * math.sin(a))], fill=(255, 60, 140), width=int(3 * S))
    nd.ellipse([rcx - rr * 0.35, rcy - rr * 0.35, rcx + rr * 0.35, rcy + rr * 0.35], outline=(255, 120, 200), width=int(4 * S))
    for x in [w * 0.3, w * 0.4, w * 0.6, w * 0.7]:
        top, bw = h * 0.7, w * 0.03
        nd.rectangle([x - bw, top, x + bw, h * 0.8], outline=(160, 60, 255), width=int(4 * S))
        nd.pieslice([x - bw, top - bw, x + bw, top + bw], 180, 360, outline=(160, 60, 255), width=int(4 * S))
    door_w = w * 0.06
    nd.rectangle([w * 0.5 - door_w, h * 0.76, w * 0.5 + door_w, ground], fill=(255, 150, 60))
    base = add_glow(base, neon)

    # Bats.
    d = ImageDraw.Draw(base)
    rnd = random.Random(3)
    for _ in range(9):
        x, y, s = rnd.uniform(0.1, 0.9) * w, rnd.uniform(0.08, 0.45) * h, rnd.uniform(0.012, 0.025) * w
        d.polygon([(x - s * 2, y - s * 0.4), (x - s, y), (x - s * 0.5, y - s * 0.2), (x, y + s * 0.3),
                   (x + s * 0.5, y - s * 0.2), (x + s, y), (x + s * 2, y - s * 0.4), (x + s * 0.8, y + s * 0.5),
                   (x, y + s * 0.6), (x - s * 0.8, y + s * 0.5)], fill=(8, 3, 12))

    # Ground mist.
    mist = vgrad(w, h, [(0, "#000000"), (0.8, "#000000"), (0.9, "#3a1a50"), (1, "#120618")])
    arr = to_arr(base) + mist * 0.5
    save(down(to_img(arr)), "gotico_catedral.png")


# ----------------------------------------------------------- 2. neon rose ---

def gothic_rose():
    w, h = W * S, H * S
    bg = vgrad(w, h, [(0, "#0b0006"), (0.5, "#16000b"), (1, "#050003")])
    base = to_img(noise_overlay(bg, 0.012, 2))
    neon = blank()
    nd = ImageDraw.Draw(neon)
    cx, cy = w * 0.5, h * 0.4
    red, pink = (255, 25, 60), (255, 90, 140)
    lw = int(6 * S)
    # Rose head seen from the side: a tight bud in the middle wrapped by
    # overlapping petals that open outward (each petal is a rounded "U").
    def petal(px, py, pw, ph, tilt, col):
        pts = []
        for a in np.linspace(math.pi * 0.05, math.pi * 0.95, 30):
            x = -pw * math.cos(a)
            y = ph * math.sin(a) ** 0.7
            xr = x * math.cos(tilt) - y * math.sin(tilt)
            yr = x * math.sin(tilt) + y * math.cos(tilt)
            pts.append((px + xr, py + yr))
        nd.line(pts, fill=col, width=lw, joint="curve")
    bud_w = w * 0.06
    nd.arc([cx - bud_w, cy - h * 0.035, cx + bud_w, cy + h * 0.02], 180, 360, fill=pink, width=lw)
    nd.arc([cx - bud_w * 0.55, cy - h * 0.045, cx + bud_w * 0.9, cy + h * 0.005], 170, 350, fill=red, width=lw)
    for (dx, dy, pw, ph, tilt, col) in [
        (0, 0.0, 0.09, 0.05, 0.0, red),
        (-0.07, -0.01, 0.07, 0.06, 0.35, pink),
        (0.07, -0.01, 0.07, 0.06, -0.35, pink),
        (-0.12, 0.02, 0.08, 0.07, 0.6, red),
        (0.12, 0.02, 0.08, 0.07, -0.6, red),
        (0, 0.035, 0.16, 0.07, 0.0, pink),
    ]:
        petal(cx + dx * w, cy + dy * h, pw * w, ph * h, tilt, col)
    # Sepals under the flower.
    for side in (-1, 0, 1):
        nd.line([(cx, cy + h * 0.1), (cx + side * w * 0.07, cy + h * 0.125)], fill=(60, 255, 140), width=int(4 * S))
    # Stem with thorns and leaves.
    stem = [(cx + w * 0.03 * math.sin(t * 6), cy + h * 0.12 + t * h * 0.5) for t in np.linspace(0, 1, 60)]
    nd.line(stem, fill=(60, 255, 140), width=int(5 * S), joint="curve")
    for t in (0.18, 0.37, 0.56, 0.75):
        x, y = stem[int(t * 59)]
        s = 1 if int(t * 10) % 2 else -1
        nd.line([(x, y), (x + s * w * 0.03, y - h * 0.01)], fill=(60, 255, 140), width=int(4 * S))
    for t, s in ((0.3, -1), (0.5, 1)):
        x, y = stem[int(t * 59)]
        leaf = [(x + s * w * 0.15 * u, y - h * 0.05 * math.sin(u * math.pi) - h * 0.02 * u) for u in np.linspace(0, 1, 20)]
        leaf += [(x + s * w * 0.15 * u, y + h * 0.02 * math.sin(u * math.pi) - h * 0.02 * u) for u in np.linspace(1, 0, 20)]
        nd.line(leaf + [leaf[0]], fill=(60, 255, 140), width=int(4 * S))
    # Falling petals.
    rnd = random.Random(11)
    for _ in range(7):
        x, y, s = rnd.uniform(0.15, 0.85) * w, rnd.uniform(0.55, 0.95) * h, rnd.uniform(0.012, 0.022) * w
        nd.ellipse([x - s, y - s * 0.6, x + s, y + s * 0.6], outline=pink, width=int(3 * S))
    base = add_glow(base, neon, radii=(8, 26, 70), strength=(1, 0.9, 0.7))
    save(down(base), "gotico_rosa.png")


# --------------------------------------------------------- 3. biker road ---

def biker_road():
    w, h = W * S, H * S
    horizon = h * 0.52
    sky = vgrad(w, h, [(0, "#0a0420"), (0.3, "#3a0c4a"), (0.47, "#ff3d6e"), (0.52, "#ffb347"), (0.53, "#120614"), (1, "#05020a")])
    base = to_img(sky)
    d = ImageDraw.Draw(base)
    stars(d, w, h, 220, 5, ymax=0.3)
    # Retro sun with bands.
    sun = blank()
    sd = ImageDraw.Draw(sun)
    r = w * 0.26
    sd.ellipse([w / 2 - r, horizon - r * 1.1, w / 2 + r, horizon + r * 0.9], fill=(255, 140, 60))
    base = add_glow(base, sun, radii=(30, 90), strength=(0.6, 0.5))
    d = ImageDraw.Draw(base)
    for k in range(7):
        y = horizon - r * 0.9 + k * r * 0.17
        d.rectangle([0, y, w, y + r * 0.03 * (k + 1) * 0.6], fill=tuple(int(v * 255) for v in sky[int(y), 0]))
    # Mountains.
    rnd = random.Random(4)
    pts = [(0, horizon)]
    for x in np.linspace(0, w, 24):
        pts.append((x, horizon - rnd.uniform(0.01, 0.09) * h * (0.5 + 0.5 * abs(x / w - 0.5) * 2)))
    pts.append((w, horizon))
    d.polygon(pts, fill=(25, 6, 40))
    d.rectangle([0, horizon, w, h], fill=(10, 4, 16))
    # Road in perspective + neon grid.
    neon = blank()
    nd = ImageDraw.Draw(neon)
    vx = w / 2
    nd.polygon([(vx - w * 0.01, horizon), (vx + w * 0.01, horizon), (w * 0.95, h), (w * 0.05, h)], fill=(20, 10, 30))
    for side in (-1, 1):
        nd.line([(vx + side * w * 0.01, horizon), (vx + side * w * 0.45, h)], fill=(255, 40, 200), width=int(5 * S))
    for k in range(14):
        t0, t1 = (k / 14) ** 2, ((k + 0.45) / 14) ** 2
        y0, y1 = horizon + (h - horizon) * t0, horizon + (h - horizon) * t1
        nd.polygon([(vx - 2 * S - 8 * S * t0, y0), (vx + 2 * S + 8 * S * t0, y0), (vx + 2 * S + 8 * S * t1, y1), (vx - 2 * S - 8 * S * t1, y1)], fill=(255, 220, 120))
    for k in range(1, 12):
        y = horizon + (h - horizon) * (k / 12) ** 2.2
        nd.line([(0, y), (w, y)], fill=(120, 40, 255), width=int(2 * S))
    base = add_glow(base, neon, radii=(5, 16, 40), strength=(0.9, 0.7, 0.5))
    # Motorcycle + rider silhouette riding away from us.
    d = ImageDraw.Draw(base)
    bx, by, s = w * 0.5, h * 0.8, w * 0.0026
    dark = (6, 2, 10)
    d.ellipse([bx - 34 * s, by - 10 * s, bx + 34 * s, by + 60 * s], fill=dark)        # rear wheel
    d.rounded_rectangle([bx - 70 * s, by - 70 * s, bx + 70 * s, by + 5 * s], 30 * s, fill=dark)  # body
    d.polygon([(bx - 60 * s, by - 60 * s), (bx - 45 * s, by - 160 * s), (bx + 45 * s, by - 160 * s), (bx + 60 * s, by - 60 * s)], fill=dark)  # torso
    d.ellipse([bx - 34 * s, by - 235 * s, bx + 34 * s, by - 160 * s], fill=dark)      # helmet
    d.line([(bx - 45 * s, by - 140 * s), (bx - 110 * s, by - 95 * s)], fill=dark, width=int(26 * s))  # arms
    d.line([(bx + 45 * s, by - 140 * s), (bx + 110 * s, by - 95 * s)], fill=dark, width=int(26 * s))
    d.line([(bx - 120 * s, by - 95 * s), (bx + 120 * s, by - 95 * s)], fill=dark, width=int(12 * s))  # handlebar
    tail = blank()
    td = ImageDraw.Draw(tail)
    td.rounded_rectangle([bx - 26 * s, by - 30 * s, bx + 26 * s, by - 14 * s], 6 * s, fill=(255, 20, 40))
    td.line([(bx - 32 * s, by - 222 * s), (bx + 32 * s, by - 222 * s)], fill=(0, 230, 255), width=int(5 * s))  # helmet stripe
    base = add_glow(base, tail, radii=(6, 20, 50), strength=(1, 0.9, 0.6))
    save(down(base), "biker_carretera.png")


# --------------------------------------------------------- 4. flame helmet ---

def biker_helmet():
    w, h = W * S, H * S
    bg = vgrad(w, h, [(0, "#05030a"), (0.6, "#120612"), (1, "#1c0606")])
    base = to_img(noise_overlay(bg, 0.012, 3))
    cx, cy, r = w * 0.5, h * 0.48, w * 0.3
    # Flames streaming back from the helmet: separate curved tongues, outlined
    # in neon with only a faint fill, so they read as fire and not a block.
    fl = blank()
    fd = ImageDraw.Draw(fl)
    rnd = random.Random(8)
    for i in range(11):
        base_y = cy - r * 0.55 + i * r * 0.11
        length = r * rnd.uniform(0.9, 1.6)
        thick = r * rnd.uniform(0.07, 0.12)
        x0 = cx - r * 0.55
        top, bot = [], []
        for u in np.linspace(0, 1, 30):
            x = x0 - u * length
            wav = math.sin(u * math.pi * 2.2 + i) * r * 0.05 * u
            half = thick * (1 - u) ** 0.8
            top.append((x, base_y + wav - half))
            bot.append((x, base_y + wav + half))
        poly = top + bot[::-1]
        col = [(255, 70, 0), (255, 150, 0), (255, 220, 70)][i % 3]
        fd.polygon(poly, fill=tuple(int(c * 0.25) for c in col))
        fd.line(poly + [poly[0]], fill=col, width=int(3 * S), joint="curve")
    base = add_glow(base, fl, radii=(8, 30, 80), strength=(0.8, 0.6, 0.4))
    # Helmet (side view) as dark shape with neon outline.
    d = ImageDraw.Draw(base)
    helmet = [(cx - r, cy + r * 0.45)]
    helmet += [(cx + r * math.cos(a), cy + r * 0.95 * math.sin(a)) for a in np.linspace(math.pi * 0.98, math.pi * 2.08, 60)]
    helmet += [(cx + r * 1.05, cy + r * 0.3), (cx + r * 0.95, cy + r * 0.62), (cx - r * 0.2, cy + r * 0.62), (cx - r * 0.55, cy + r * 0.5)]
    d.polygon(helmet, fill=(12, 6, 14))
    neon = blank()
    nd = ImageDraw.Draw(neon)
    nd.line(helmet + [helmet[0]], fill=(0, 229, 255), width=int(7 * S), joint="curve")
    visor = [(cx - r * 0.05, cy - r * 0.15), (cx + r * 0.95, cy - r * 0.2), (cx + r * 1.02, cy + r * 0.25), (cx + r * 0.05, cy + r * 0.28)]
    nd.polygon(visor, outline=(255, 43, 214), width=int(6 * S))
    nd.line([(cx - r * 0.9, cy - r * 0.05), (cx + r * 0.0, cy - r * 0.75)], fill=(255, 43, 214), width=int(5 * S))
    base = add_glow(base, neon)
    d = ImageDraw.Draw(base)
    d.polygon(visor, fill=(30, 8, 40))
    font = ImageFont.truetype(FONT_IMPACT, int(150 * S))
    t = blank()
    ImageDraw.Draw(t).text((w / 2, h * 0.8), "RIDE FREE", font=font, anchor="mm", fill=(255, 150, 40))
    base = add_glow(base, t, radii=(8, 30), strength=(1, 0.7))
    save(down(base), "biker_casco.png")


# ----------------------------------------------------------- 5. gym barbell ---

def gym_barbell():
    w, h = W * S, H * S
    bg = vgrad(w, h, [(0, "#020a10"), (0.5, "#06141c"), (1, "#020507")])
    base = to_img(noise_overlay(bg, 0.012, 4))
    d = ImageDraw.Draw(base)
    # Spotlight cone.
    cone = Image.new("L", (w, h), 0)
    ImageDraw.Draw(cone).polygon([(w * 0.42, 0), (w * 0.58, 0), (w * 0.95, h * 0.75), (w * 0.05, h * 0.75)], fill=60)
    cone = cone.filter(ImageFilter.GaussianBlur(60 * S))
    base = Image.composite(Image.new("RGB", (w, h), (40, 120, 160)), base, cone)
    neon = blank()
    nd = ImageDraw.Draw(neon)
    cy = h * 0.42
    cyan, mag = (0, 229, 255), (255, 43, 214)
    nd.line([(w * 0.08, cy), (w * 0.92, cy)], fill=cyan, width=int(10 * S))
    for side in (-1, 1):
        for k, (pw, ph) in enumerate([(0.035, 0.12), (0.03, 0.1), (0.025, 0.075)]):
            x = w / 2 + side * w * (0.27 + k * 0.045)
            nd.rounded_rectangle([x - w * pw / 2, cy - h * ph / 2, x + w * pw / 2, cy + h * ph / 2], 10 * S, outline=mag if k == 0 else cyan, width=int(7 * S))
        x = w / 2 + side * w * 0.22
        nd.rectangle([x - w * 0.012, cy - h * 0.018, x + w * 0.012, cy + h * 0.018], fill=cyan)
    # Heartbeat line.
    pts, y0 = [], h * 0.58
    for x in np.linspace(w * 0.06, w * 0.94, 200):
        u = (x / w - 0.5) * 10
        y = y0 - (h * 0.06 * math.exp(-((u - 0.3) ** 2) * 8) - h * 0.025 * math.exp(-((u + 0.2) ** 2) * 20))
        pts.append((x, y))
    nd.line(pts, fill=mag, width=int(6 * S), joint="curve")
    font = ImageFont.truetype(FONT_IMPACT, int(170 * S))
    nd.text((w / 2, h * 0.73), "NO PAIN", font=font, anchor="mm", fill=cyan)
    nd.text((w / 2, h * 0.82), "NO GAIN", font=font, anchor="mm", fill=mag)
    base = add_glow(base, neon)
    save(down(base), "gym_pesas.png")


# ------------------------------------------------------------- 6. lifter ---

def gym_lifter():
    w, h = W * S, H * S
    bg = vgrad(w, h, [(0, "#08020f"), (0.55, "#1b0a2e"), (1, "#05030a")])
    base = to_img(noise_overlay(bg, 0.012, 5))
    # Back light behind the athlete.
    halo = blank()
    hd = ImageDraw.Draw(halo)
    hd.ellipse([w * 0.18, h * 0.22, w * 0.82, h * 0.62], fill=(110, 40, 220))
    base = add_glow(base, halo.filter(ImageFilter.GaussianBlur(80 * S)), radii=(1,), strength=(0.2,))
    # Athlete silhouette holding a bar overhead (front view).
    sil = Image.new("L", (w, h), 0)
    sd = ImageDraw.Draw(sil)
    cx, s = w * 0.5, w * 0.0021
    head_y = h * 0.44
    sd.ellipse([cx - 32 * s, head_y - 40 * s, cx + 32 * s, head_y + 30 * s], fill=255)
    sd.rectangle([cx - 16 * s, head_y + 25 * s, cx + 16 * s, head_y + 50 * s], fill=255)          # neck
    sd.polygon([(cx - 105 * s, head_y + 60 * s), (cx + 105 * s, head_y + 60 * s), (cx + 60 * s, head_y + 260 * s), (cx - 60 * s, head_y + 260 * s)], fill=255)  # V torso
    sd.ellipse([cx - 120 * s, head_y + 40 * s, cx - 60 * s, head_y + 110 * s], fill=255)         # shoulders
    sd.ellipse([cx + 60 * s, head_y + 40 * s, cx + 120 * s, head_y + 110 * s], fill=255)
    for side in (-1, 1):
        sd.line([(cx + side * 100 * s, head_y + 70 * s), (cx + side * 150 * s, head_y - 40 * s), (cx + side * 160 * s, head_y - 150 * s)], fill=255, width=int(44 * s), joint="curve")  # arms up
        sd.line([(cx + side * 40 * s, head_y + 250 * s), (cx + side * 70 * s, head_y + 420 * s), (cx + side * 80 * s, head_y + 600 * s)], fill=255, width=int(62 * s), joint="curve")  # legs
    sd.polygon([(cx - 70 * s, head_y + 240 * s), (cx + 70 * s, head_y + 240 * s), (cx + 80 * s, head_y + 320 * s), (cx - 80 * s, head_y + 320 * s)], fill=255)  # hips
    base.paste((4, 2, 8), mask=sil)
    # Rim light = outline of the silhouette in neon.
    edge = sil.filter(ImageFilter.FIND_EDGES).filter(ImageFilter.MaxFilter(5))
    rim = Image.new("RGB", (w, h), (0, 0, 0))
    rim.paste((0, 229, 255), mask=edge)
    neon = blank()
    nd = ImageDraw.Draw(neon)
    bar_y = head_y - 155 * s
    nd.line([(cx - 330 * s, bar_y), (cx + 330 * s, bar_y)], fill=(230, 230, 255), width=int(10 * s))
    for side in (-1, 1):
        for k in range(2):
            x = cx + side * (250 + k * 40) * s
            nd.rounded_rectangle([x - 15 * s, bar_y - 90 * s, x + 15 * s, bar_y + 90 * s], 8 * s, outline=(255, 43, 214), width=int(8 * s))
    base = add_glow(base, rim, radii=(4, 14, 40), strength=(0.9, 0.7, 0.4))
    base = add_glow(base, neon)
    font = ImageFont.truetype(FONT_IMPACT, int(150 * S))
    t = blank()
    ImageDraw.Draw(t).text((w / 2, h * 0.86), "BEAST MODE", font=font, anchor="mm", fill=(255, 43, 214))
    base = add_glow(base, t, radii=(8, 30), strength=(1, 0.7))
    save(down(base), "gym_atleta.png")


# ===================================================== animated (looping) ===

AW, AH, FR = 432, 768, 30   # GIF size and frames (2.5 s at 12 fps)


def skater(img, x, y, s, col=(6, 3, 12), rim=None, t=0.0):
    """Skateboarder seen from behind in a relaxed riding stance (knees bent,
    arms loose for balance, hair blowing). Drawn at 4x and scaled down so the
    small figure keeps smooth edges. Optional neon rim light."""
    k = 4
    box = int(110 * s * k)
    layer = Image.new("L", (box, box), 0)
    d = ImageDraw.Draw(layer)
    cx, by = box / 2, box * 0.92
    u = s * k
    sway = math.sin(2 * math.pi * t * 2) * 2 * u
    lw = lambda v: max(2, int(v * u))
    # Board with wheels.
    d.rounded_rectangle([cx - 24 * u, by - 3 * u, cx + 24 * u, by + 2 * u], 3 * u, fill=255)
    for wx in (-15, 15):
        d.ellipse([cx + wx * u - 3 * u, by, cx + wx * u + 3 * u, by + 6 * u], fill=255)
    # Legs: bent knees, feet apart on the board.
    hip_y = by - 34 * u
    for side in (-1, 1):
        d.line([(cx + side * 5 * u, hip_y), (cx + side * 13 * u, by - 18 * u), (cx + side * 11 * u, by - 3 * u)], fill=255, width=lw(7), joint="curve")
    # Shorts/hips and hoodie with a bit of volume.
    d.polygon([(cx - 11 * u, hip_y - 4 * u), (cx + 11 * u, hip_y - 4 * u), (cx + 12 * u, hip_y + 6 * u), (cx - 12 * u, hip_y + 6 * u)], fill=255)
    d.polygon([(cx - 13 * u + sway * 0.3, hip_y - 30 * u), (cx + 13 * u + sway * 0.3, hip_y - 30 * u),
               (cx + 12 * u, hip_y - 2 * u), (cx - 12 * u, hip_y - 2 * u)], fill=255)
    # Arms out and slightly down, elbows bent.
    for side in (-1, 1):
        sh = (cx + side * 12 * u + sway * 0.3, hip_y - 27 * u)
        el = (cx + side * 25 * u, hip_y - 18 * u + side * sway * 0.3)
        ha = (cx + side * 36 * u, hip_y - 20 * u - side * sway * 0.5)
        d.line([sh, el, ha], fill=255, width=lw(5), joint="curve")
    # Head with hair blowing back to one side.
    hx, hy = cx + sway * 0.4, hip_y - 38 * u
    d.ellipse([hx - 7 * u, hy - 8 * u, hx + 7 * u, hy + 7 * u], fill=255)
    d.polygon([(hx - 6 * u, hy - 4 * u), (hx + 5 * u, hy - 7 * u), (hx + 16 * u, hy - 2 * u + sway), (hx + 6 * u, hy + 4 * u)], fill=255)
    layer = layer.resize((box // k, box // k), Image.LANCZOS)
    ox, oy = int(x - layer.width / 2), int(y - layer.height * 0.92)
    if rim:
        edge = layer.filter(ImageFilter.FIND_EDGES).filter(ImageFilter.GaussianBlur(1.2))
        img.paste(rim, (ox, oy), edge)
    img.paste(col, (ox, oy), layer)


def puffy_cloud(d, x, y, size, seed, fill):
    """Cumulus made of overlapping puffs with a flatter base."""
    rnd = random.Random(seed)
    for _ in range(14):
        px = x + rnd.uniform(-1, 1) * size
        py = y - abs(rnd.gauss(0, 0.35)) * size
        r = size * rnd.uniform(0.25, 0.55) * (1 - abs(px - x) / (size * 1.6))
        d.ellipse([px - r, py - r, px + r, py + r * 0.8], fill=fill)
    d.rectangle([x - size * 1.05, y - size * 0.05, x + size * 1.05, y + size * 0.12], fill=fill)


def night_city_frames():
    """Downhill ride at dusk toward a valley full of city lights."""
    rnd = random.Random(21)
    lights = [(rnd.random(), rnd.random() ** 0.7, rnd.random(), rnd.choice([(255, 200, 120), (255, 170, 80), (255, 240, 200), (120, 200, 255)])) for _ in range(900)]
    clouds = [(rnd.random(), rnd.uniform(0.05, 0.22), rnd.uniform(0.15, 0.35), rnd.uniform(0.03, 0.06)) for _ in range(8)]
    frames = []
    horizon = AH * 0.34
    for f in range(FR):
        t = f / FR
        sky = vgrad(AW, AH, [(0, "#0d1640"), (0.2, "#3a3a7a"), (0.3, "#ff8a5c"), (0.34, "#ffc27a"), (0.35, "#1a2350"), (1, "#0a0f24")])
        img = to_img(sky)
        d = ImageDraw.Draw(img, "RGBA")
        # Sunset clouds drifting (wrap around for a seamless loop).
        cl = Image.new("RGBA", (AW, AH), (0, 0, 0, 0))
        cd = ImageDraw.Draw(cl)
        for i, (cx, cy, cw, ch) in enumerate(clouds):
            x = ((cx + t * 0.5) % 1.3 - 0.15) * AW
            puffy_cloud(cd, x, cy * AH, cw * AW * 0.5, i, (255, 175, 140, 110))
        cl = cl.filter(ImageFilter.GaussianBlur(3))
        img = Image.alpha_composite(img.convert("RGBA"), cl).convert("RGB")
        d = ImageDraw.Draw(img, "RGBA")
        # City lights twinkling below the horizon (phase per light -> loops).
        for lx, ly, ph, col in lights:
            y = horizon + ly * AH * 0.45
            x = lx * AW
            a = int(150 + 100 * math.sin(2 * math.pi * (t + ph)))
            r = 0.6 + ly * 1.6
            d.ellipse([x - r, y - r, x + r, y + r], fill=col + (a,))
        img = img.filter(ImageFilter.GaussianBlur(0.4))
        glow = img.filter(ImageFilter.GaussianBlur(6))
        img = Image.blend(img, Image.fromarray(np.clip(np.asarray(img).astype(int) + np.asarray(glow).astype(int) // 2, 0, 255).astype(np.uint8)), 0.6)
        d = ImageDraw.Draw(img, "RGBA")
        # Road going down the hill, dashes moving toward us.
        d.polygon([(AW * 0.47, AH * 0.7), (AW * 0.53, AH * 0.7), (AW * 0.95, AH), (AW * 0.05, AH)], fill=(40, 44, 70, 255))
        for k in range(8):
            u = ((k + t) / 8)
            y0 = AH * 0.7 + AH * 0.3 * u ** 2
            y1 = AH * 0.7 + AH * 0.3 * (u + 0.05) ** 2
            wd = 1 + 6 * u
            d.polygon([(AW / 2 - wd, y0), (AW / 2 + wd, y0), (AW / 2 + wd * 1.2, y1), (AW / 2 - wd * 1.2, y1)], fill=(255, 210, 140, 230))
        # Skater, with a tiny bob in time with the loop and a warm rim light.
        bob = 2 * math.sin(2 * math.pi * t * 2)
        skater(img, AW * 0.5, AH * 0.9 + bob, 1.35, col=(8, 6, 18), rim=(255, 170, 110), t=t)
        frames.append(img)
    return frames


def sky_ribbon_frames():
    """Skating on a glowing ribbon through the clouds, far above a city."""
    rnd = random.Random(9)
    clouds = [(rnd.random(), rnd.random(), rnd.uniform(0.08, 0.2)) for _ in range(14)]
    city = [(rnd.random(), rnd.uniform(0.72, 1.0)) for _ in range(500)]
    frames = []
    for f in range(FR):
        t = f / FR
        sky = vgrad(AW, AH, [(0, "#1f5fd6"), (0.5, "#4fa3f0"), (1, "#bfe6ff")])
        img = to_img(sky)
        d = ImageDraw.Draw(img, "RGBA")
        for cx, cy in city:
            x, y = cx * AW, cy * AH
            d.rectangle([x, y, x + 2, y + 3], fill=(30, 90, 140, 160))
        # Clouds flowing downward (we move forward), wrapping for the loop.
        cl = Image.new("RGBA", (AW, AH), (0, 0, 0, 0))
        cd = ImageDraw.Draw(cl)
        for i, (cx, cy, cs) in enumerate(clouds):
            y = ((cy + t) % 1.3 - 0.15) * AH
            r = cs * AW * (0.5 + 0.7 * (y / AH))   # nearer = bigger
            puffy_cloud(cd, cx * AW, y, r, i, (255, 255, 255, 150))
        cl = cl.filter(ImageFilter.GaussianBlur(4))
        img = Image.alpha_composite(img.convert("RGBA"), cl).convert("RGB")
        # The ribbon: a wide translucent S-curve from bottom to the top.
        rib = Image.new("RGBA", (AW, AH), (0, 0, 0, 0))
        rd = ImageDraw.Draw(rib)
        pts = [(AW * (0.5 + 0.28 * math.sin(u * 3.2 + 0.6)), AH * (1.05 - u * 1.1)) for u in np.linspace(0, 1, 80)]
        for i in range(len(pts) - 1):
            wdt = int(60 * (1 - i / len(pts)) + 6)
            rd.line([pts[i], pts[i + 1]], fill=(150, 240, 255, 150), width=wdt)
        # Pink light streaks travelling up the ribbon.
        streak = Image.new("RGBA", (AW, AH), (0, 0, 0, 0))
        sd = ImageDraw.Draw(streak)
        for k in range(3):
            u0 = ((t + k / 3) % 1)
            i0, i1 = int(u0 * 70), int(u0 * 70) + 12
            seg = pts[i0:min(i1, len(pts))]
            if len(seg) > 1:
                sd.line(seg, fill=(255, 70, 210, 255), width=7, joint="curve")
        glow = rib.filter(ImageFilter.GaussianBlur(10))
        img = Image.alpha_composite(img.convert("RGBA"), glow)
        img = Image.alpha_composite(img, rib)
        img = Image.alpha_composite(img, streak.filter(ImageFilter.GaussianBlur(6)))
        img = Image.alpha_composite(img, streak).convert("RGB")
        bob = 3 * math.sin(2 * math.pi * t * 2)
        skater(img, pts[14][0], pts[14][1] - 4 + bob, 1.6, col=(24, 30, 52), rim=(255, 255, 255), t=t)
        frames.append(img)
    return frames


def save_gif(frames, name):
    path = OUT / name
    pal = [f.quantize(colors=160, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.FLOYDSTEINBERG) for f in frames]
    # Full frames, no inter-frame optimisation: it left rectangular artifacts.
    pal[0].save(path, save_all=True, append_images=pal[1:], duration=83, loop=0, optimize=False, disposal=2)
    print("ok", path.name, f"{path.stat().st_size / 1e6:.1f} MB")


if __name__ == "__main__":
    gothic_cathedral()
    gothic_rose()
    biker_road()
    biker_helmet()
    gym_barbell()
    gym_lifter()
    save_gif(night_city_frames(), "animado_ciudad_nocturna.gif")
    save_gif(sky_ribbon_frames(), "animado_ruta_cielo.gif")
