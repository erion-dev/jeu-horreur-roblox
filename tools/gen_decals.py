"""
Images du décor de l'internat (Decal de Roblox), générées par script (numpy + Pillow) :

  - salissures posées sur les murs, plafonds et sols : taches d'humidité, moisissure,
    fissures, peinture écaillée, suie, griffures, crasse, toiles d'araignée ;
  - papiers : feuille manuscrite, dessins d'enfants, inscriptions sur les murs,
    règlement de l'internat, calendrier, panneau « Silence », frise de l'alphabet ;
  - tableaux des cadres : portraits sans visage, l'internat la nuit, une mer d'orage ;
  - poussière (particule qui flotte dans le faisceau de la lampe).

Les images ont un canal alpha (PNG RGBA) : le mur reste visible autour d'une tache.
Polices de Google Fonts (licence OFL), téléchargées par tools/apercu_ui.py.

Utilisation (depuis la racine du dépôt) :
  python3 tools/gen_decals.py                         écrit tout dans assets/decals/
  python3 tools/gen_decals.py --seulement tache1,toile seulement ces images
  python3 tools/gen_decals.py --planche fichier.png   planche de toutes les images (contrôle)

Le résultat est toujours le même (graines fixes).
"""

import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apercu_ui  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "decals")

for _family in ("Caveat", "Rock Salt", "Gochi Hand", "Special Elite"):
    apercu_ui.GOOGLE[(_family.replace(" ", ""), 400)] = (_family, 400)


def font(family, size):
    return ImageFont.truetype(apercu_ui.font_file(family.replace(" ", ""), 400), size)


# ---------------------------------------------------------------------------------------
# Outils


def rng(seed):
    return np.random.default_rng(seed)


def noise(h, w, seed, scale=1.0, beta=2.2):
    """Bruit fractal (non raccordable), entre 0 et 1."""
    white = rng(seed).standard_normal((h, w))
    fy = np.fft.fftfreq(h)[:, None] * h
    fx = np.fft.fftfreq(w)[None, :] * w
    f = np.sqrt(fx**2 + fy**2) * scale
    f[0, 0] = 1
    out = np.real(np.fft.ifft2(np.fft.fft2(white) / f ** (beta / 2)))
    out -= out.min()
    return out / (out.max() + 1e-9)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def grid(n, m=None):
    m = m or n
    yy, xx = np.mgrid[0:m, 0:n].astype(np.float32)
    return (xx + 0.5) / n * 2 - 1, (yy + 0.5) / m * 2 - 1


def rgba(color, alpha):
    h, w = alpha.shape
    c = np.ones((h, w, 3)) * np.asarray(color, dtype=np.float64)[None, None, :]
    if np.ndim(color) == 3:
        c = color
    return np.dstack([c, np.clip(alpha, 0, 1)])


def to_image(a):
    return Image.fromarray(np.clip(a * 255 + 0.5, 0, 255).astype(np.uint8), "RGBA")


def blob(n, seed, radius=0.62, rough=0.35):
    """Masque d'une forme irrégulière (0 dehors, 1 au centre) et distance au bord."""
    x, y = grid(n)
    r = np.sqrt(x * x + y * y)
    ang = np.arctan2(y, x)
    g = rng(seed)
    edge = radius + sum(
        g.uniform(-rough, rough) / k * np.cos(k * ang + g.uniform(0, 6.28)) for k in range(2, 9)
    )
    edge = edge + (noise(n, n, seed + 1, 0.5) - 0.5) * rough * 0.5
    return edge - r  # > 0 dedans


def paper_base(w, h, seed, tint=(0.86, 0.82, 0.70), torn=0.0):
    """Feuille de papier jauni (RGBA), bords un peu irréguliers si torn > 0."""
    n1 = noise(h, w, seed, 0.6)
    n2 = noise(h, w, seed + 7, 0.15)
    shade = 0.92 + 0.10 * (n1 - 0.5) - 0.12 * smooth(0.55, 1.0, n2)
    x, y = grid(w, h)
    vign = 1 - 0.18 * (x * x + y * y) ** 1.5
    col = np.dstack([np.full((h, w), c) for c in tint]) * (shade * vign)[..., None]
    alpha = np.ones((h, w))
    if torn > 0:
        e = noise(h, w, seed + 3, 0.2)
        border = np.minimum.reduce([1 - np.abs(x), 1 - np.abs(y)])
        alpha = smooth(0.0, 0.01, border - torn * e)
    return np.dstack([col, alpha])


def draw_layer(w, h):
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img)


def over(base, layer):
    """Compose une image Pillow RGBA par-dessus un tableau RGBA."""
    top = np.asarray(layer, dtype=np.float64) / 255
    a = top[..., 3:4]
    out = base.copy()
    out[..., :3] = top[..., :3] * a + base[..., :3] * (1 - a)
    out[..., 3:4] = np.maximum(base[..., 3:4], a)
    return out


def crayon(draw, points, color, width, seed, passes=3):
    """Trait de craie grasse : plusieurs passages tremblés."""
    g = rng(seed)
    for p in range(passes):
        pts = [(x + g.normal(0, width * 0.25), y + g.normal(0, width * 0.25)) for x, y in points]
        a = int(150 + 80 * g.random())
        draw.line(pts, fill=(*color, a), width=max(1, int(width * (0.6 + 0.5 * g.random()))), joint="curve")


def wax(img, seed, strength=0.5):
    """Grain de la craie grasse : trous dans le trait."""
    a = np.asarray(img, dtype=np.float64) / 255
    h, w = a.shape[:2]
    n = noise(h, w, seed, 0.02, 1.0)
    a[..., 3] *= 1 - strength * smooth(0.45, 0.75, n)
    return Image.fromarray((a * 255).astype(np.uint8), "RGBA")


def circle_pts(cx, cy, rx, ry, k=40, start=0.0, end=2 * math.pi):
    return [(cx + rx * math.cos(start + (end - start) * i / k), cy + ry * math.sin(start + (end - start) * i / k)) for i in range(k + 1)]


# ---------------------------------------------------------------------------------------
# Salissures


def tache(seed):
    n = 512
    d = blob(n, seed, 0.55, 0.4)
    inside = smooth(0.0, 0.12, d)
    rim = np.exp(-(d / 0.025) ** 2) * 0.9 + np.exp(-((d - 0.09) / 0.02) ** 2) * 0.45
    tex = noise(n, n, seed + 5, 0.3)
    alpha = np.clip(inside * (0.28 + 0.25 * tex) + rim * (0.55 + 0.3 * tex), 0, 0.85)
    col = np.dstack([0.42 + 0.08 * tex, 0.33 + 0.06 * tex, 0.18 + 0.04 * tex])
    return np.dstack([col, alpha * smooth(-0.02, 0.0, d + 0.02)])


def moisissure():
    n = 512
    d = blob(n, 41, 0.5, 0.45)
    g = rng(42)
    spots = np.zeros((n, n))
    x, y = grid(n)
    for _ in range(260):
        cx, cy = g.normal(0, 0.35, 2)
        r = g.uniform(0.008, 0.05)
        spots = np.maximum(spots, smooth(r, r * 0.4, np.sqrt((x - cx) ** 2 + (y - cy) ** 2)))
    fine = smooth(0.55, 0.8, noise(n, n, 43, 0.05, 1.4))
    alpha = np.clip((spots * 0.9 + fine * 0.55) * smooth(-0.15, 0.1, d), 0, 0.9)
    tone = noise(n, n, 44, 0.4)
    col = np.dstack([0.10 + 0.06 * tone, 0.13 + 0.06 * tone, 0.08 + 0.03 * tone])
    return np.dstack([col, alpha])


def fissure(seed):
    n = 512
    img, draw = draw_layer(n, n)
    g = rng(seed)

    def branch(x, y, ang, length, width, depth):
        steps = int(length / 9)
        for _ in range(steps):
            ang += g.normal(0, 0.35)
            nx, ny = x + math.cos(ang) * 9, y + math.sin(ang) * 9
            draw.line([(x, y), (nx, ny)], fill=(28, 24, 20, 230), width=max(1, int(width)))
            draw.line([(x + 1.5, y + 1.5), (nx + 1.5, ny + 1.5)], fill=(255, 250, 235, 50), width=1)
            x, y = nx, ny
            width *= 0.985
            if depth < 3 and g.random() < 0.07:
                branch(x, y, ang + g.choice([-1, 1]) * g.uniform(0.5, 1.1), length * 0.45, width * 0.7, depth + 1)

    branch(n * 0.5, 8, math.pi / 2 + g.normal(0, 0.2), n * 1.1, 4.0, 0)
    img = img.filter(ImageFilter.GaussianBlur(0.6))
    return np.asarray(img, dtype=np.float64) / 255


def ecaille():
    n = 512
    d = blob(n, 61, 0.5, 0.5)
    tex = noise(n, n, 62, 0.25)
    core = smooth(0.0, 0.02, d)
    edge = np.exp(-(d / 0.018) ** 2)
    shadow = np.exp(-((d + 0.025) / 0.02) ** 2)
    alpha = np.clip(core * 0.95 + edge * 0.9 + shadow * 0.5, 0, 1)
    plaster = np.dstack([0.62 + 0.1 * tex, 0.58 + 0.1 * tex, 0.52 + 0.09 * tex])
    flake = np.dstack([np.full((n, n), 0.88), np.full((n, n), 0.86), np.full((n, n), 0.78)])
    dark = np.zeros((n, n, 3)) + 0.12
    w_edge = (edge / (core + edge + shadow + 1e-6))[..., None]
    w_shadow = (shadow * (1 - core) / (core + edge + shadow + 1e-6))[..., None]
    col = plaster * (1 - w_edge - w_shadow) + flake * w_edge + dark * w_shadow
    return np.dstack([col, alpha])


def suie():
    w, h = 512, 512
    x, y = grid(w, h)
    up = (1 - y) / 2  # 0 en bas, 1 en haut
    n = noise(h, w, 71, 0.35)
    width = 0.25 + 0.55 * up
    plume = smooth(width, width * 0.2, np.abs(x + (n - 0.5) * 0.4 * up))
    alpha = plume * smooth(0.0, 0.25, 1 - up) * (0.35 + 0.5 * n) * (0.3 + 0.7 * up) * smooth(1.0, 0.75, up)
    return rgba((0.05, 0.045, 0.04), alpha * 1.4)


def griffures():
    n = 512
    img, draw = draw_layer(n, n)
    g = rng(81)
    for k in range(4):
        x0 = 150 + k * 62 + g.normal(0, 6)
        pts = []
        for i in range(30):
            t = i / 29
            pts.append((x0 + 40 * t + 18 * math.sin(t * 2.4) + g.normal(0, 1.2), 40 + 430 * t + g.normal(0, 1.2)))
        wmax = 13 - abs(k - 1.5) * 2
        for i in range(len(pts) - 1):
            t = i / (len(pts) - 1)
            wd = max(1, wmax * math.sin(math.pi * min(1, t * 1.15)) ** 0.6)
            a, b = pts[i], pts[i + 1]
            draw.line([a, b], fill=(18, 14, 12, 235), width=int(wd))
            draw.line([(a[0] + wd * 0.55, a[1]), (b[0] + wd * 0.55, b[1])], fill=(225, 214, 190, 120), width=max(1, int(wd * 0.35)))
    return np.asarray(img.filter(ImageFilter.GaussianBlur(0.8)), dtype=np.float64) / 255


def crasse():
    n = 512
    d = blob(n, 91, 0.6, 0.45)
    tex = noise(n, n, 92, 0.12, 1.6)
    alpha = smooth(-0.2, 0.25, d) * (0.25 + 0.55 * smooth(0.3, 0.8, tex))
    col = np.dstack([0.16 + 0.05 * tex, 0.12 + 0.04 * tex, 0.08 + 0.03 * tex])
    return np.dstack([col, np.clip(alpha, 0, 0.8)])


def toile():
    """Toile d'araignée dans un coin : le coin est en haut à gauche de l'image."""
    n = 512
    img, draw = draw_layer(n, n)
    g = rng(101)
    rays = [math.radians(a) for a in np.linspace(3, 87, 9) + g.normal(0, 3, 9)]
    length = [n * g.uniform(0.75, 1.0) for _ in rays]
    for a, ln in zip(rays, length):
        draw.line([(0, 0), (math.cos(a) * ln, math.sin(a) * ln)], fill=(235, 235, 230, 150), width=2)
    r = 22.0
    while r < n * 0.85:
        pts = []
        for a, ln in zip(rays, length):
            rr = min(r * g.uniform(0.94, 1.06), ln)
            pts.append((math.cos(a) * rr, math.sin(a) * rr))
        for i in range(len(pts) - 1):
            # Fil qui pend un peu entre deux rayons.
            (x1, y1), (x2, y2) = pts[i], pts[i + 1]
            mx, my = (x1 + x2) / 2 + 5, (y1 + y2) / 2 + 5
            draw.line([(x1, y1), (mx, my), (x2, y2)], fill=(230, 230, 225, int(120 * (1 - r / n) + 40)), width=1)
        r *= g.uniform(1.12, 1.22)
    # Lambeaux de poussière accrochés.
    a = np.asarray(img, dtype=np.float64) / 255
    x, y = np.mgrid[0:n, 0:n].astype(np.float32) / n
    dust = smooth(0.55, 0.9, noise(n, n, 102, 0.08)) * smooth(0.9, 0.1, np.sqrt(x * x + y * y)) * 0.35
    a[..., :3] = np.where(a[..., 3:4] > 0, a[..., :3], 0.8)
    a[..., 3] = np.clip(a[..., 3] + dust, 0, 1)
    return a


# ---------------------------------------------------------------------------------------
# Papiers


def papier():
    w, h = 512, 640
    base = paper_base(w, h, 111, torn=0.03)
    img, draw = draw_layer(w, h)
    f = font("Caveat", 30)
    lines = [
        "Mardi. Le surveillant n'est pas",
        "revenu de la cave. On a entendu",
        "marcher toute la nuit au-dessus",
        "du dortoir. Jeanne dit que c'est",
        "lui qui a mangé les provisions.",
        "",
        "Il ne faut pas courir.",
        "Il ne faut pas faire de bruit.",
        "Il entend tout. Il sent la peur.",
        "",
        "Si tu lis ça, cache-toi dans",
        "l'armoire et retiens ton souffle.",
    ]
    g = rng(112)
    for i, line in enumerate(lines):
        draw.text((46 + g.normal(0, 2), 50 + i * 44), line, font=f, fill=(34, 38, 70, 225))
    for i in range(13):
        y = 84 + i * 44
        draw.line([(30, y), (w - 30, y)], fill=(120, 140, 170, 60), width=1)
    return over(base, img)


def dessin(kind):
    w, h = 512, 400
    base = paper_base(w, h, 120 + kind, tint=(0.93, 0.92, 0.88), torn=0.02)
    img, draw = draw_layer(w, h)
    s = 130 + kind
    if kind == 1:
        # Maison, soleil et deux enfants.
        crayon(draw, [(130, 300), (130, 190), (250, 190), (250, 300), (130, 300)], (170, 60, 40), 7, s)
        crayon(draw, [(118, 196), (190, 120), (262, 196)], (120, 40, 30), 7, s + 1)
        crayon(draw, [(176, 300), (176, 250), (204, 250), (204, 300)], (90, 60, 40), 6, s + 2)
        crayon(draw, circle_pts(420, 80, 38, 38), (240, 190, 40), 8, s + 3)
        for k in range(8):
            a = k * math.pi / 4
            crayon(draw, [(420 + 50 * math.cos(a), 80 + 50 * math.sin(a)), (420 + 72 * math.cos(a), 80 + 72 * math.sin(a))], (240, 180, 40), 5, s + 4 + k)
        for i, cx in enumerate((320, 380)):
            col = (60, 90, 180) if i == 0 else (200, 60, 120)
            crayon(draw, circle_pts(cx, 230, 15, 15), col, 5, s + 20 + i)
            crayon(draw, [(cx, 245), (cx, 300), (cx - 14, 335)], col, 5, s + 22 + i)
            crayon(draw, [(cx, 300), (cx + 14, 335)], col, 5, s + 24 + i)
            crayon(draw, [(cx - 22, 265), (cx + 22, 265)], col, 5, s + 26 + i)
        crayon(draw, [(20, 340), (492, 340)], (70, 140, 60), 9, s + 30)
        draw.text((30, 20), "MA MAISON", font=font("Gochi Hand", 34), fill=(60, 60, 140, 220))
    elif kind == 2:
        # Les enfants et une énorme silhouette noire aux yeux rouges.
        for k in range(26):
            y = 70 + k * 9
            crayon(draw, [(270 + 30 * math.sin(k), y), (460 - 25 * math.cos(k * 1.3), y + 4)], (25, 22, 25), 10, s + k, passes=2)
        crayon(draw, circle_pts(365, 70, 58, 50), (25, 22, 25), 12, s + 40)
        crayon(draw, [(270, 120), (215, 250), (200, 300)], (25, 22, 25), 12, s + 41)
        crayon(draw, [(460, 120), (500, 250)], (25, 22, 25), 12, s + 42)
        for ex in (345, 390):
            crayon(draw, circle_pts(ex, 66, 9, 6), (220, 30, 30), 7, s + 43 + ex)
        crayon(draw, [(335, 98), (360, 106), (390, 98)], (200, 30, 30), 5, s + 50)
        for i, cx in enumerate((70, 120, 170)):
            col = [(60, 90, 180), (200, 60, 120), (60, 150, 80)][i]
            crayon(draw, circle_pts(cx, 270, 12, 12), col, 4, s + 60 + i)
            crayon(draw, [(cx, 282), (cx, 325), (cx - 12, 355)], col, 4, s + 63 + i)
            crayon(draw, [(cx, 325), (cx + 12, 355)], col, 4, s + 66 + i)
        draw.text((40, 24), "MOUI", font=font("Gochi Hand", 46), fill=(160, 20, 20, 230))
    else:
        # Un lit, et des mains qui sortent de dessous.
        crayon(draw, [(80, 250), (430, 250), (430, 300), (80, 300), (80, 250)], (90, 70, 130), 7, s)
        crayon(draw, [(80, 300), (80, 340)], (90, 70, 130), 6, s + 1)
        crayon(draw, [(430, 300), (430, 340)], (90, 70, 130), 6, s + 2)
        crayon(draw, circle_pts(130, 232, 26, 18), (230, 230, 230), 6, s + 3)
        crayon(draw, circle_pts(135, 228, 12, 12), (220, 170, 120), 6, s + 4)
        for k, x in enumerate((180, 300)):
            crayon(draw, [(x, 300), (x - 10, 345), (x - 30, 360)], (20, 20, 20), 6, s + 10 + k)
            for f_ in range(4):
                crayon(draw, [(x - 30, 360), (x - 46 + f_ * 8, 378)], (20, 20, 20), 4, s + 20 + k * 4 + f_)
        crayon(draw, [(20, 360), (490, 360)], (30, 30, 30), 3, s + 40)
        draw.text((60, 40), "IL VIENT LA NUIT", font=font("Gochi Hand", 40), fill=(40, 40, 40, 230))
    img = wax(img, s + 99, 0.45)
    return over(base, img)


def inscription(kind):
    w, h = 1024, 384
    img, draw = draw_layer(w, h)
    g = rng(140 + kind)
    if kind == 1:
        text, fnt, col = "IL ENTEND TOUT", font("Rock Salt", 92), (40, 18, 14)
    elif kind == 2:
        text, fnt, col = "NE COURS PAS", font("Rock Salt", 104), (30, 26, 24)
    else:
        text, fnt, col = None, None, (35, 30, 28)
    if text:
        x = 40
        for ch in text:
            draw.text((x, 120 + g.normal(0, 8)), ch, font=fnt, fill=(*col, int(200 + 40 * g.random())))
            x += draw.textlength(ch, font=fnt) * 0.98
    else:
        # Bâtons pour compter les nuits, gravés par paquets de cinq.
        x = 40
        for group in range(9):
            for k in range(4):
                xx = x + k * 26
                draw.line([(xx, 80 + g.normal(0, 4)), (xx + g.normal(0, 4), 300 + g.normal(0, 4))], fill=(*col, 220), width=7)
            draw.line([(x - 14, 260), (x + 96, 110)], fill=(*col, 220), width=7)
            x += 128 if group < 7 else 0
            if x > w - 120:
                break
    img = wax(img.filter(ImageFilter.GaussianBlur(0.7)), 150 + kind, 0.35)
    return np.asarray(img, dtype=np.float64) / 255


def reglement():
    w, h = 512, 720
    base = paper_base(w, h, 160, tint=(0.88, 0.85, 0.74))
    img, draw = draw_layer(w, h)
    title = font("Special Elite", 34)
    body = font("Special Elite", 21)
    draw.text((w / 2, 52), "RÈGLEMENT", font=title, fill=(30, 28, 26, 235), anchor="mm")
    draw.text((w / 2, 88), "DE L'INTERNAT", font=font("Special Elite", 26), fill=(30, 28, 26, 235), anchor="mm")
    draw.line([(60, 116), (w - 60, 116)], fill=(30, 28, 26, 200), width=2)
    rules = [
        "1. Le silence est exigé dans",
        "   les couloirs à toute heure.",
        "2. Il est interdit de courir.",
        "3. Extinction des feux : 21 h.",
        "   Aucun élève hors de son lit.",
        "4. L'accès à la cave et au",
        "   grenier est strictement",
        "   défendu.",
        "5. Les provisions de la cuisine",
        "   sont comptées chaque soir.",
        "6. Tout manquement sera",
        "   signalé au surveillant,",
        "   qui ramènera l'élève.",
    ]
    for i, line in enumerate(rules):
        draw.text((52, 140 + i * 36), line, font=body, fill=(36, 33, 30, 230))
    draw.text((w - 60, h - 70), "Le Directeur", font=font("Caveat", 34), fill=(40, 40, 80, 220), anchor="rm")
    # Tampon à l'encre rouge passée.
    stamp, sd = draw_layer(w, h)
    sd.ellipse((60, h - 150, 190, h - 40), outline=(150, 40, 40, 150), width=5)
    sd.text((125, h - 95), "VU", font=font("Special Elite", 30), fill=(150, 40, 40, 150), anchor="mm")
    stamp = stamp.rotate(-14, center=(125, h - 95))
    return over(over(base, img), stamp)


def calendrier():
    w, h = 512, 640
    base = paper_base(w, h, 170, tint=(0.90, 0.88, 0.80))
    img, draw = draw_layer(w, h)
    draw.rectangle((0, 0, w, 120), fill=(120, 40, 36, 230))
    draw.text((w / 2, 60), "NOVEMBRE 1963", font=font("Special Elite", 40), fill=(240, 230, 210, 240), anchor="mm")
    days = "LMMJVSD"
    cell = (w - 40) / 7
    for i, d in enumerate(days):
        draw.text((20 + cell * (i + 0.5), 150), d, font=font("Special Elite", 26), fill=(40, 36, 32, 230), anchor="mm")
    day = 1
    pen = font("Special Elite", 28)
    g = rng(171)
    for row in range(5):
        for col in range(7):
            if row == 0 and col < 4:
                continue
            if day > 30:
                break
            cx, cy = 20 + cell * (col + 0.5), 200 + row * 84
            draw.text((cx, cy), str(day), font=pen, fill=(40, 36, 32, 230), anchor="mm")
            if day < 23:
                # Les jours passés sont barrés au crayon, le dernier entouré de rouge.
                draw.line([(cx - 26 + g.normal(0, 2), cy - 22), (cx + 26, cy + 22 + g.normal(0, 2))], fill=(50, 50, 60, 190), width=4)
                draw.line([(cx + 26, cy - 22), (cx - 26 + g.normal(0, 2), cy + 22)], fill=(50, 50, 60, 190), width=4)
            elif day == 23:
                draw.ellipse((cx - 32, cy - 30, cx + 32, cy + 30), outline=(170, 30, 30, 220), width=5)
            draw.rectangle((cx - cell / 2, cy - 42, cx + cell / 2, cy + 42), outline=(60, 50, 40, 60), width=1)
            day += 1
    return over(base, img)


def silence():
    w, h = 768, 256
    base = paper_base(w, h, 180, tint=(0.80, 0.76, 0.62))
    img, draw = draw_layer(w, h)
    draw.rectangle((14, 14, w - 14, h - 14), outline=(40, 34, 28, 230), width=6)
    draw.text((w / 2, h / 2), "SILENCE", font=font("Special Elite", 120), fill=(36, 30, 26, 240), anchor="mm")
    return over(base, img)


def alphabet():
    w, h = 1024, 256
    base = paper_base(w, h, 190, tint=(0.88, 0.86, 0.78))
    img, draw = draw_layer(w, h)
    f = font("Caveat", 120)
    letters = "Aa Bb Cc Dd Ee"
    draw.text((w / 2, h / 2 - 6), letters, font=f, fill=(30, 40, 90, 235), anchor="mm")
    draw.line([(30, 196), (w - 30, 196)], fill=(150, 60, 60, 120), width=3)
    return over(base, img)


def cadran():
    """Cadran émaillé d'une horloge comtoise : chiffres romains, fêlure, coins transparents."""
    n = 512
    x, y = grid(n)
    r = np.sqrt(x * x + y * y)
    base = paper_base(n, n, 200, tint=(0.88, 0.85, 0.76))
    base[..., 3] = smooth(0.985, 0.955, r)
    img, draw = draw_layer(n, n)
    c = n / 2
    for k in range(60):
        a = k / 60 * 2 * math.pi
        r0 = 0.86 if k % 5 == 0 else 0.9
        draw.line(
            [(c + math.sin(a) * c * r0, c - math.cos(a) * c * r0), (c + math.sin(a) * c * 0.94, c - math.cos(a) * c * 0.94)],
            fill=(30, 26, 22, 230),
            width=5 if k % 5 == 0 else 2,
        )
    draw.ellipse((c - c * 0.95, c - c * 0.95, c + c * 0.95, c + c * 0.95), outline=(30, 26, 22, 220), width=3)
    draw.ellipse((c - c * 0.84, c - c * 0.84, c + c * 0.84, c + c * 0.84), outline=(30, 26, 22, 150), width=2)
    roman = ["XII", "I", "II", "III", "IIII", "V", "VI", "VII", "VIII", "IX", "X", "XI"]
    f = font("Special Elite", 46)
    for k, txt in enumerate(roman):
        a = k / 12 * 2 * math.pi
        layer, d = draw_layer(n, n)
        d.text((c, c - c * 0.7), txt, font=f, fill=(28, 24, 20, 240), anchor="mm")
        img.alpha_composite(layer.rotate(-math.degrees(a), center=(c, c)))
    draw = ImageDraw.Draw(img)
    draw.text((c, c + c * 0.36), "INTERNAT", font=font("Special Elite", 26), fill=(60, 40, 30, 200), anchor="mm")
    # Fêlure de l'émail.
    g = rng(201)
    pts = [(c + 40, c - 210)]
    for _ in range(9):
        px, py = pts[-1]
        pts.append((px + g.normal(-6, 10), py + g.uniform(18, 34)))
    draw.line(pts, fill=(40, 30, 24, 170), width=2)
    out = over(base, img)
    out[..., :3] *= (1 - 0.3 * smooth(0.5, 1.0, r))[..., None]
    return out


# ---------------------------------------------------------------------------------------
# Tableaux


def varnish(a, seed):
    """Vernis jauni et craquelures d'un vieux tableau."""
    h, w = a.shape[:2]
    a = a.copy()
    a[..., :3] = a[..., :3] * np.array([1.0, 0.9, 0.62]) * 0.92 + np.array([0.03, 0.02, 0.0])
    cells = noise(h, w, seed, 0.03, 0.8)
    crack = np.exp(-(((cells * 40) % 1 - 0.5) / 0.035) ** 2) * 0.18
    a[..., :3] *= (1 - crack)[..., None]
    x, y = grid(w, h)
    a[..., :3] *= (1 - 0.45 * np.clip(x * x + y * y, 0, 1.5) ** 1.2)[..., None]
    return a


def brush(h, w, seed, stretch=6):
    n = noise(h, w, seed, 0.08, 1.6)
    k = np.ones((1, stretch)) / stretch
    from numpy.lib.stride_tricks import sliding_window_view

    pad = np.pad(n, ((0, 0), (stretch // 2, stretch - stretch // 2 - 1)), mode="edge")
    return (sliding_window_view(pad, stretch, axis=1) * k[0]).sum(-1)


def portrait(seed, female):
    w, h = 512, 640
    x, y = grid(w, h)
    b = brush(h, w, seed)
    bg = np.dstack([0.16 + 0.06 * b, 0.12 + 0.05 * b, 0.08 + 0.03 * b])
    # Épaules et vêtement sombre.
    shoulders = smooth(0.02, -0.02, (x / 0.85) ** 2 + ((y - 1.05) / 0.62) ** 2 - 1)
    head_y = -0.18
    head = smooth(0.03, -0.03, (x / 0.27) ** 2 + ((y - head_y) / 0.36) ** 2 - 1)
    neck = smooth(0.02, -0.02, np.abs(x) - 0.11) * (y > head_y) * (y < 0.5)
    img = bg.copy()
    cloth = np.array([0.08, 0.07, 0.07]) if not female else np.array([0.18, 0.08, 0.10])
    img = img * (1 - shoulders[..., None]) + (cloth + 0.04 * b[..., None]) * shoulders[..., None]
    skin = np.array([0.62, 0.50, 0.40])
    light = np.clip(0.75 - 0.6 * (x + 0.15), 0.25, 1.0)
    face = skin * (light * (0.85 + 0.15 * b))[..., None]
    m = np.clip(head + neck, 0, 1)[..., None]
    img = img * (1 - m) + face * m
    if female:
        hair = smooth(0.03, -0.03, (x / 0.36) ** 2 + ((y - head_y + 0.08) / 0.42) ** 2 - 1) * (1 - head * smooth(-0.1, 0.05, y - head_y + 0.05))
        img = img * (1 - hair[..., None]) + np.array([0.12, 0.08, 0.05]) * hair[..., None]
    # Le visage est gratté : traits clairs et sombres en travers.
    g = rng(seed + 3)
    layer, draw = draw_layer(w, h)
    for _ in range(70):
        cx = w / 2 + g.normal(0, 40)
        cy = h * (0.5 + head_y / 2) + g.normal(0, 50)
        a = g.uniform(-0.6, 0.6) + math.pi / 2
        ln = g.uniform(30, 110)
        col = (25, 20, 18, 200) if g.random() < 0.6 else (190, 170, 140, 160)
        draw.line([(cx - math.cos(a) * ln / 2, cy - math.sin(a) * ln / 2), (cx + math.cos(a) * ln / 2, cy + math.sin(a) * ln / 2)], fill=col, width=int(g.uniform(2, 5)))
    out = np.dstack([img, np.ones((h, w))])
    out = over(out, layer.filter(ImageFilter.GaussianBlur(0.8)))
    return varnish(out, seed + 9)


def internat_nuit():
    w, h = 640, 480
    x, y = grid(w, h)
    b = brush(h, w, 201)
    sky = np.dstack([0.10 + 0.08 * (1 - y), 0.12 + 0.08 * (1 - y), 0.18 + 0.10 * (1 - y)]) * (0.85 + 0.25 * b[..., None])
    hills = smooth(0.01, -0.01, y - (0.45 + 0.08 * np.sin(x * 3.1) + 0.04 * np.sin(x * 7 + 1)))
    img = sky * (1 - hills[..., None]) + np.array([0.06, 0.07, 0.05]) * hills[..., None]
    # Le bâtiment : un rectangle sombre, un toit, des fenêtres dont une seule éclairée.
    bx = (np.abs(x - 0.05) < 0.45) & (y > -0.05) & (y < 0.5)
    roof = (y > -0.25) & (y <= -0.05) & (np.abs(x - 0.05) < 0.45 - (y + 0.05) * -1.2)
    house = (bx | roof).astype(np.float64)
    img = img * (1 - house[..., None]) + np.array([0.04, 0.04, 0.05]) * house[..., None]
    for i in range(6):
        for j in range(2):
            wx, wy = -0.3 + i * 0.13, 0.08 + j * 0.2
            win = (np.abs(x - wx) < 0.03) & (np.abs(y - wy) < 0.05)
            lit = i == 4 and j == 0
            col = np.array([0.95, 0.75, 0.35]) if lit else np.array([0.10, 0.11, 0.14])
            img = np.where(win[..., None], col, img)
    moonlight = np.exp(-(((x + 0.62) ** 2 + (y + 0.55) ** 2) / 0.012))
    img = img + np.array([0.6, 0.6, 0.5]) * moonlight[..., None]
    out = np.dstack([np.clip(img, 0, 1), np.ones((h, w))])
    return varnish(out, 202)


def mer_orage():
    w, h = 640, 480
    x, y = grid(w, h)
    b = brush(h, w, 211, 9)
    sky = np.dstack([0.22 + 0.15 * b, 0.22 + 0.14 * b, 0.20 + 0.12 * b]) * (0.7 + 0.3 * (1 - y[..., None]) / 2)
    horizon = 0.15 + 0.05 * np.sin(x * 9) * b
    sea = smooth(-0.01, 0.01, y - horizon)
    water = np.dstack([0.08 + 0.1 * b, 0.12 + 0.1 * b, 0.12 + 0.08 * b])
    foam = smooth(0.7, 0.9, brush(h, w, 212, 14)) * sea * 0.6
    img = sky * (1 - sea[..., None]) + water * sea[..., None]
    img = img + foam[..., None] * 0.6
    # Le voilier penché au loin.
    hull = (np.abs(x - 0.25) < 0.12 - (y - 0.12) * 0.5) & (y > 0.1) & (y < 0.16)
    sail = (x > 0.2) & (x < 0.2 + (0.1 - y) * 0.5) & (y > -0.25) & (y < 0.1)
    boat = (hull | sail).astype(np.float64)
    img = img * (1 - boat[..., None]) + np.array([0.05, 0.04, 0.04]) * boat[..., None]
    out = np.dstack([np.clip(img, 0, 1), np.ones((h, w))])
    return varnish(out, 213)


def poussiere():
    n = 64
    x, y = grid(n)
    alpha = np.exp(-(x * x + y * y) / 0.18)
    return rgba((1.0, 1.0, 1.0), alpha)


# ---------------------------------------------------------------------------------------

MAKERS = {
    "Tache1": lambda: tache(11),
    "Tache2": lambda: tache(23),
    "Moisissure": moisissure,
    "Fissure1": lambda: fissure(51),
    "Fissure2": lambda: fissure(57),
    "Ecaille": ecaille,
    "Suie": suie,
    "Griffures": griffures,
    "Crasse": crasse,
    "Toile": toile,
    "Papier": papier,
    "Dessin1": lambda: dessin(1),
    "Dessin2": lambda: dessin(2),
    "Dessin3": lambda: dessin(3),
    "Inscription1": lambda: inscription(1),
    "Inscription2": lambda: inscription(2),
    "Inscription3": lambda: inscription(3),
    "Reglement": reglement,
    "Calendrier": calendrier,
    "Silence": silence,
    "Alphabet": alphabet,
    "Portrait1": lambda: portrait(301, False),
    "Portrait2": lambda: portrait(302, True),
    "Internat": internat_nuit,
    "Mer": mer_orage,
    "Poussiere": poussiere,
    "Cadran": cadran,
}


def main():
    args = sys.argv[1:]
    names = list(MAKERS)
    if "--seulement" in args:
        wanted = {s.lower() for s in args[args.index("--seulement") + 1].split(",")}
        names = [n for n in names if n.lower() in wanted]
    os.makedirs(OUT, exist_ok=True)
    for name in names:
        to_image(MAKERS[name]()).save(os.path.join(OUT, name + ".png"), optimize=True)
        print("ok", name, flush=True)
    if "--planche" in args:
        path = args[args.index("--planche") + 1]
        thumbs = []
        for name in MAKERS:
            img = Image.open(os.path.join(OUT, name + ".png"))
            img.thumbnail((240, 240))
            cell = Image.new("RGBA", (256, 256), (120, 112, 100, 255))
            cell.alpha_composite(img, ((256 - img.width) // 2, (256 - img.height) // 2))
            thumbs.append(cell)
        cols = 7
        rows = (len(thumbs) + cols - 1) // cols
        sheet = Image.new("RGBA", (cols * 256, rows * 256), (0, 0, 0, 255))
        for i, t in enumerate(thumbs):
            sheet.paste(t, ((i % cols) * 256, (i // cols) * 256))
        sheet.convert("RGB").save(path)


if __name__ == "__main__":
    main()
