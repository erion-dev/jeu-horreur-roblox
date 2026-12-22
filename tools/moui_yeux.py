"""
Yeux de Moui Barley (images peintes, sans Blender) : œil droit mort et laiteux, œil gauche ambre,
injecté de sang, pupille en tête d'épingle. Utilisé par tools/gen_moui.py.
"""

import math

import numpy as np


def periodic_signal(rng, n, kmin, kmax, count):
    """Signal qui fait le tour de l'œil (périodique), entre -1 et 1 : fibres de l'iris."""
    phi = np.linspace(0, math.tau, n, endpoint=False)
    s = np.zeros(n)
    for _ in range(count):
        k = int(rng.integers(kmin, kmax + 1))
        s += np.sin(k * phi + rng.uniform(0, math.tau)) / math.sqrt(k)
    return s / (np.abs(s).max() + 1e-9)


def clouds(rng, w, h, octaves=((6, 4, 1.0), (14, 8, 0.5), (32, 16, 0.25))):
    """Bruit doux entre 0 et 1, raccordé à gauche et à droite (autour de l'œil)."""
    total = np.zeros((h, w))
    for cx, cy, amp in octaves:
        grid = rng.random((cy + 1, cx))
        gx = np.arange(w) / w * cx
        gy = np.arange(h) / h * cy
        x0 = np.floor(gx).astype(int)
        fx = gx - x0
        y0 = np.floor(gy).astype(int)
        fy = (gy - y0)[:, None]
        x1 = (x0 + 1) % cx
        top = grid[y0][:, x0] * (1 - fx) + grid[y0][:, x1] * fx
        bottom = grid[y0 + 1][:, x0] * (1 - fx) + grid[y0 + 1][:, x1] * fx
        total += amp * (top * (1 - fy) + bottom * fy)
    total -= total.min()
    return total / total.max()


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def lerp_rgb(base, color, f):
    return base * (1 - f[..., None]) + np.array(color, float) * f[..., None]


def draw_veins(layer, rng, count, theta_iris, color, size):
    """Veines de la sclère : partent du fond de l'œil et rampent vers l'iris en se ramifiant."""
    from PIL import ImageDraw

    draw = ImageDraw.Draw(layer)
    w, h = layer.size

    def walk(theta, phi, heading, width, stop, depth):
        pts = []
        while theta > stop and len(pts) < 200:
            pts.append((phi / math.tau * w, theta / 180 * h))
            heading = max(-1.2, min(1.2, heading + rng.normal(0, 0.3)))
            theta -= 0.8 * math.cos(heading)
            phi += math.radians(0.8 * math.sin(heading)) / max(0.2, math.sin(math.radians(theta)))
            if depth < 2 and rng.random() < 0.05:
                walk(
                    theta,
                    phi,
                    heading + rng.choice((-0.8, 0.8)),
                    width * 0.6,
                    stop + rng.uniform(4, 14),
                    depth + 1,
                )
        for i, (a, b) in enumerate(zip(pts, pts[1:])):
            k = 1 - i / max(1, len(pts))
            px = max(1, round(width * (0.35 + 0.65 * k) * size))
            alpha = int(150 + 80 * k)
            for shift in (-w, 0, w):  # raccord autour de l'œil
                draw.line([(a[0] + shift, a[1]), (b[0] + shift, b[1])], fill=(*color, alpha), width=px)

    for _ in range(count):
        walk(
            rng.uniform(58, 100),
            rng.uniform(0, math.tau),
            rng.normal(0, 0.3),
            rng.uniform(1.2, 2.6),
            theta_iris + 2 + rng.uniform(0, 20),
            0,
        )


def paint_eye(kind, rng, size=512):
    """Texture d'un globe oculaire, en coordonnées de la sphère UV : ligne du haut = centre
    de la pupille, puis on s'éloigne de la pupille en descendant ; colonnes = tour de l'œil."""
    from PIL import Image, ImageFilter

    w = h = size
    y, _ = np.mgrid[0:h, 0:w]
    theta = (y + 0.5) / h * 180.0  # degrés depuis le centre de la pupille
    t_iris = 27.0
    cloud = clouds(rng, w, h)
    cloud2 = clouds(rng, w, h, ((10, 10, 1.0), (40, 40, 0.5)))

    # Sclère : blanc jauni, rosée et irritée vers les coins, taches de jaunisse.
    base = (220, 204, 158) if kind == "amber" else (214, 208, 178)
    col = np.ones((h, w, 3)) * np.array(base, float)
    col = lerp_rgb(col, (204, 132, 116), smoothstep(36, 80, theta) * (0.55 + 0.45 * cloud))
    col = lerp_rgb(col, (196, 172, 100), smoothstep(0.55, 0.8, cloud2) * 0.35)
    if kind == "amber":  # vaisseau éclaté au coin de l'œil
        hem = smoothstep(0.62, 0.72, clouds(rng, w, h, ((5, 3, 1.0), (16, 10, 0.4))))
        hem *= smoothstep(30, 42, theta) * (1 - smoothstep(64, 80, theta))
        col = lerp_rgb(col, (138, 20, 18), hem * 0.85)

    # Iris : fibres en rayons, collerette claire, petites cryptes sombres, bord foncé.
    s = theta / t_iris
    fib = (
        periodic_signal(rng, w, 40, 180, 70)[None, :] * (1 - s)
        + periodic_signal(rng, w, 40, 180, 70)[None, :] * s
    )
    ring_r = 0.42 + 0.05 * periodic_signal(rng, w, 8, 24, 10)[None, :]
    collarette = np.exp(-(((s - ring_r) / 0.05) ** 2))
    if kind == "amber":
        inner, outer, light, dark = (128, 62, 14), (214, 166, 52), (236, 200, 96), (70, 40, 14)
    else:
        inner, outer, light, dark = (88, 98, 104), (132, 142, 142), (170, 176, 172), (60, 66, 70)
    iris = lerp_rgb(np.ones((h, w, 3)) * np.array(inner, float), outer, smoothstep(0.3, 0.75, s))
    iris *= (1 + 0.26 * fib)[..., None]
    iris = lerp_rgb(iris, light, collarette * 0.45)
    crypts = (
        smoothstep(0.7, 0.85, clouds(rng, w, h, ((60, 24, 1.0),)))
        * smoothstep(0.45, 0.6, s)
        * (1 - smoothstep(0.85, 0.95, s))
    )
    iris = lerp_rgb(iris, dark, crypts * 0.6)
    iris = lerp_rgb(iris, dark, smoothstep(0.82, 1.0, s) * 0.85)  # anneau sombre du bord
    in_iris = 1 - smoothstep(t_iris - 0.6, t_iris + 1.2, theta)
    col = col * (1 - in_iris[..., None]) + iris * in_iris[..., None]

    # Pupille : minuscule et fixe (œil jaune), plus large et voilée (œil laiteux).
    t_pupil = 4.2 if kind == "amber" else 7.5
    pupil = 1 - smoothstep(t_pupil - 0.5, t_pupil + 0.6, theta)
    col = lerp_rgb(col, (10, 7, 6), pupil)

    img = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8), "RGB")
    # Veines : un calque dessiné en double taille (lignes nettes), puis un halo rouge flou.
    big = Image.new("RGBA", (w * 2, h * 2), (0, 0, 0, 0))
    if kind == "amber":
        draw_veins(big, rng, 85, t_iris, (150, 20, 22), 2.0)
    else:
        draw_veins(big, rng, 35, t_iris, (158, 72, 66), 1.6)
    veins = big.resize((w, h), Image.LANCZOS)
    haze = veins.filter(ImageFilter.GaussianBlur(5))
    haze.putalpha(haze.getchannel("A").point(lambda a: int(a * 0.55)))
    img = Image.alpha_composite(img.convert("RGBA"), haze)
    img = Image.alpha_composite(img, veins).convert("RGB")

    if kind == "milky":  # cataracte : voile blanc laiteux sur l'iris et la pupille
        col = np.asarray(img, float)
        film = np.clip(1 - theta / 36, 0, 1) ** 0.55 * (0.6 + 0.4 * cloud2)
        col = lerp_rgb(col, (222, 224, 214), film * 0.72)
        img = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8), "RGB")
    return img
