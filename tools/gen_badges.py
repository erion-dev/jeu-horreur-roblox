#!/usr/bin/env python3
"""Icônes des badges Roblox (Config.Badges) dans assets/badges/<Clé>.png, 512 × 512.

Style « Registre de l'internat » (Ui/Kit) : fond d'encre, anneau de laiton (rouge pour la
nuit de cauchemar), un dessin simple au centre et le nom en petites capitales espacées.
Roblox rogne l'icône en cercle : tout tient dans le disque.

    python3 tools/gen_badges.py [--out dossier]

Dépendances : Pillow, numpy ; polices de tools/apercu_ui.py (téléchargées une fois depuis
Google Fonts). Images reproductibles (mêmes octets à chaque fois).
"""

import argparse
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from apercu_ui import font_file  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZE = 512
K = 4  # dessin à 4× puis réduit (bords lisses)
W = SIZE * K
C = W / 2

OS = (232, 226, 208)
OS_PALE = (168, 162, 146)
ENCRE = (10, 10, 9)
SANG = (184, 35, 27)
SANG_VIF = (214, 58, 46)
SOUFFLE = (157, 184, 201)
LAITON = (203, 178, 122)
PAPIER = (214, 202, 172)
ENCRE_PAPIER = (34, 29, 22)
THIN = " "


def track(text):
    return THIN.join(text)


def font(family, weight, size):
    from PIL import ImageFont

    return ImageFont.truetype(font_file(family, weight), int(size * K))


def p(x, y):
    """Coordonnées en pixels de l'icône finale (512) -> dessin à 4×."""
    return (x * K, y * K)


def base(ring):
    """Fond d'encre légèrement éclairé au centre, grain, double anneau."""
    rng = np.random.default_rng(7)
    yy, xx = np.mgrid[0:W, 0:W].astype(np.float32)
    r = np.hypot(xx - C, yy - C) / C
    light = np.clip(1 - r, 0, 1) ** 1.6
    img = np.zeros((W, W, 3), np.float32)
    for i, (a, b) in enumerate(zip(ENCRE, (40, 34, 27))):
        img[..., i] = a + (b - a) * light
    grain = rng.normal(0, 3.2, (W // 4, W // 4)).astype(np.float32)
    grain = np.kron(grain, np.ones((4, 4), np.float32))
    img += grain[..., None]
    im = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), "RGB")
    d = ImageDraw.Draw(im)
    d.ellipse([p(14, 14), p(498, 498)], outline=ring, width=7 * K)
    d.ellipse([p(30, 30), p(482, 482)], outline=tuple(int(c * 0.55) for c in ring), width=2 * K)
    return im, d


def label(d, text, color=OS_PALE, y=404):
    """Nom du badge, réduit s'il ne tient pas dans la corde du cercle à cette hauteur."""
    t = track(text)
    size = 25
    f = font("RobotoCondensed", 700, size)
    while d.textlength(t, font=f) > 290 * K and size > 14:
        size -= 1
        f = font("RobotoCondensed", 700, size)
    w = d.textlength(t, font=f)
    d.text((C - w / 2, (y + (25 - size) / 2) * K), t, font=f, fill=color)


def finish(im, path):
    # Disque : en dehors, transparent (Roblox rogne de toute façon).
    mask = Image.new("L", (W, W), 0)
    ImageDraw.Draw(mask).ellipse([p(6, 6), p(506, 506)], fill=255)
    out = im.convert("RGBA")
    out.putalpha(mask)
    out = out.resize((SIZE, SIZE), Image.LANCZOS)
    out.save(path, optimize=True)


def glow(im, shape_fn, color, radius):
    """Halo : la forme dessinée sur un calque, floutée puis ajoutée."""
    layer = Image.new("RGB", (W, W), (0, 0, 0))
    shape_fn(ImageDraw.Draw(layer), color)
    layer = layer.filter(ImageFilter.GaussianBlur(radius * K))
    a = np.asarray(im).astype(np.int16) + np.asarray(layer).astype(np.int16)
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGB")


# --- Les dessins -------------------------------------------------------------------------


def premiere_evasion(path):
    im, _ = base(LAITON)

    def doorway(d, color):
        d.rounded_rectangle([p(196, 150), p(316, 330)], radius=60 * K, fill=color)
        d.polygon([p(196, 330), p(316, 330), p(372, 372), p(150, 372)], fill=color)

    im = glow(im, doorway, (120, 100, 60), 22)
    d = ImageDraw.Draw(im)
    # Encadrement de la porte, la nuit claire dehors, le battant ouvert vers nous.
    d.rounded_rectangle([p(186, 140), p(326, 334)], radius=68 * K, fill=(48, 40, 30))
    d.rounded_rectangle([p(198, 152), p(314, 330)], radius=58 * K, fill=(198, 186, 150))
    d.ellipse([p(262, 176), p(296, 210)], fill=(245, 240, 222))
    d.ellipse([p(252, 170), p(284, 202)], fill=(198, 186, 150))  # croissant de lune
    d.polygon([p(198, 330), p(314, 330), p(368, 370), p(152, 370)], fill=(150, 136, 100))
    d.polygon([p(198, 160), p(150, 132), p(150, 356), p(198, 330)], fill=(34, 28, 22))
    d.line([p(198, 160), p(150, 132), p(150, 356), p(198, 330)], fill=LAITON, width=3 * K)
    d.ellipse([p(160, 240), p(170, 250)], fill=LAITON)  # poignée
    label(d, "PREMIÈRE ÉVASION", LAITON)
    finish(im, path)


def sans_egratignure(path):
    im, d = base(LAITON)
    # Trois griffures pâles, barrées par un cercle de laiton.
    for dx in (-46, 0, 46):
        pts = []
        for i in range(21):
            t = i / 20
            x = 226 + dx + 60 * t + 10 * math.sin(t * math.pi)
            y = 150 + 200 * t
            pts.append(p(x, y))
        for k, (a, b) in enumerate(zip(pts, pts[1:])):
            width = int((4 + 10 * math.sin((k + 0.5) / 20 * math.pi)) * K)
            d.line([a, b], fill=(120, 60, 50), width=width)
    d.ellipse([p(140, 136), p(372, 368)], outline=LAITON, width=14 * K)
    d.line([p(184, 184), p(328, 320)], fill=LAITON, width=14 * K)
    label(d, "SANS UNE ÉGRATIGNURE", LAITON)
    finish(im, path)


def liberateur(path):
    im, d = base(LAITON)
    # Cage au dôme arrondi, porte grande ouverte, et trois traits à la craie.
    x0, x1, y0, y1 = 170, 330, 170, 330
    d.arc([p(x0, y0 - 70), p(x1, y0 + 70)], 180, 360, fill=OS_PALE, width=6 * K)
    d.line([p(x0, y0), p(x1, y0)], fill=OS_PALE, width=6 * K)
    d.line([p(x0 - 8, y1), p(x1 + 8, y1)], fill=OS_PALE, width=8 * K)
    for i in range(6):
        x = x0 + i * (x1 - x0) / 5
        d.line([p(x, y0), p(x, y1)], fill=OS_PALE, width=5 * K)
    # Ouverture (barreaux du milieu enlevés) et porte pivotée vers la droite.
    d.rectangle([p(206, 176), p(294, 326)], fill=(26, 23, 19))
    door = [p(294, 176), p(350, 196), p(350, 346), p(294, 326)]
    d.polygon(door, outline=LAITON, width=4 * K)
    for t in (0.33, 0.66):
        d.line([p(294 + 56 * t, 176 + 20 * t), p(294 + 56 * t, 326 + 20 * t)], fill=LAITON, width=4 * K)
    for i in range(3):
        x = 214 + i * 30
        d.line([p(x, 350), p(x + 6, 386)], fill=(236, 210, 120), width=6 * K)
    label(d, "LIBÉRATEUR", LAITON, y=410)
    finish(im, path)


def nuit_cauchemar(path):
    im, _ = base(SANG)

    def moon(d, color):
        d.ellipse([p(176, 120), p(336, 280)], fill=color)
        d.ellipse([p(206, 104), p(356, 254)], fill=(0, 0, 0))

    im = glow(im, moon, (90, 16, 12), 30)
    d = ImageDraw.Draw(im)
    # Croissant rouge : le disque moins un disque décalé (masque, le fond reste intact).
    crescent = Image.new("L", (W, W), 0)
    cd = ImageDraw.Draw(crescent)
    cd.ellipse([p(176, 120), p(336, 280)], fill=255)
    cd.ellipse([p(206, 104), p(356, 254)], fill=0)
    im.paste(Image.new("RGB", (W, W), SANG_VIF), (0, 0), crescent)
    d = ImageDraw.Draw(im)
    # Deux yeux dans le noir, sous la lune.
    for x in (214, 282):
        d.ellipse([p(x, 300), p(x + 18, 312)], fill=(250, 220, 160))

    def eyes(dr, color):
        for x in (214, 282):
            dr.ellipse([p(x, 300), p(x + 18, 312)], fill=color)

    im = glow(im, eyes, (120, 90, 40), 8)
    d = ImageDraw.Draw(im)
    label(d, "NUIT DE CAUCHEMAR", SANG_VIF)
    finish(im, path)


def archiviste(path):
    im, d = base(LAITON)
    rng = np.random.default_rng(3)
    # Trois pages jaunies en éventail, tapées à la machine.
    for angle, dx in ((-16, -40), (6, 30), (-4, -4)):
        page = Image.new("RGBA", (130 * K, 170 * K), PAPIER + (255,))
        pd = ImageDraw.Draw(page)
        pd.line([(16 * K, 0), (16 * K, 170 * K)], fill=SANG, width=2 * K)
        for row in range(9):
            y = (22 + row * 15) * K
            length = int(rng.integers(60, 96))
            pd.line([(26 * K, y), ((26 + length) * K, y)], fill=ENCRE_PAPIER + (150,), width=3 * K)
        pd.rectangle([(0, 0), (130 * K - 1, 170 * K - 1)], outline=(120, 104, 74, 255), width=2 * K)
        page = page.rotate(angle, resample=Image.BICUBIC, expand=True)
        x = int(C + (dx - page.width / K / 2) * K)
        y = int(C + (-10 - page.height / K / 2) * K)
        im.paste(page, (x, y), page)
    d = ImageDraw.Draw(im)
    f = font("RobotoCondensed", 700, 30)
    t = "8 / 8"
    w = d.textlength(t, font=f)
    d.rounded_rectangle([(C - w / 2 - 14 * K, 330 * K), (C + w / 2 + 14 * K, 372 * K)], radius=5 * K,
                        fill=(30, 26, 20), outline=LAITON, width=3 * K)
    d.text((C - w / 2, 334 * K), t, font=f, fill=LAITON)
    label(d, "ARCHIVISTE", LAITON, y=400)
    finish(im, path)


BADGES = {
    "PremiereEvasion": premiere_evasion,
    "SansEgratignure": sans_egratignure,
    "Liberateur": liberateur,
    "NuitCauchemar": nuit_cauchemar,
    "Archiviste": archiviste,
}


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", default=os.path.join(ROOT, "assets", "badges"))
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    for key, draw in BADGES.items():
        path = os.path.join(args.out, key + ".png")
        draw(path)
        print(path)


if __name__ == "__main__":
    main()
