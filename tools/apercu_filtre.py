"""
Aperçu du filtre d'écran du jeu (RenduController + étalonnage de Lighting) posé sur une image
rendue sans étalonnage (tools/apercu_scene.py --brut), en 1080p : les lignes de balayage n'ont de
sens qu'à la taille réelle de l'écran. Les réglages sont lus dans Config.luau et
default.project.json ; les formules des effets de Roblox sont approchées.

  python3 tools/apercu_filtre.py --image brute.png --out filtre.png [--danger 1] [--bande 0.4]
          [--config autre/Config.luau --projet autre/default.project.json --images autre/dossier]
"""

import argparse
import json
import os
import re

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def number(text, key, default=None):
    found = re.search(rf"\b{key} = (-?[\d.]+)", text)
    return float(found.group(1)) if found else default


def correct(img, saturation, contrast, brightness, tint):
    """ColorCorrectionEffect."""
    gray = (img @ np.array([0.299, 0.587, 0.114]))[..., None]
    img = gray + (img - gray) * (1 + saturation)
    img = (img - 0.5) * (1 + contrast) + 0.5 + brightness
    return np.clip(img * np.array(tint), 0, 1)


def over(img, layer, transparency):
    """Calque RGBA (0 à 1) posé sur l'image, avec ImageTransparency."""
    alpha = layer[..., 3:] * (1 - transparency)
    return img * (1 - alpha) + layer[..., :3] * alpha


def tile(path, w, h, size=None, offset=(0, 0)):
    layer = Image.open(path).convert("RGBA")
    if size and size != layer.width:
        layer = layer.resize((size, size), Image.NEAREST)
    a = np.asarray(layer).astype(np.float32) / 255
    ys = (np.arange(h) + offset[1]) % a.shape[0]
    xs = (np.arange(w) + offset[0]) % a.shape[1]
    return a[ys][:, xs]


def stretch(path, w, h):
    return (
        np.asarray(Image.open(path).convert("RGBA").resize((w, h), Image.BILINEAR)).astype(np.float32) / 255
    )


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--image", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--config", default=os.path.join(ROOT, "src/shared/Config.luau"))
    parser.add_argument("--projet", default=os.path.join(ROOT, "default.project.json"))
    parser.add_argument("--images", default=os.path.join(ROOT, "assets/textures"))
    parser.add_argument("--danger", type=float, default=0, help="0 = calme, 1 = poursuite")
    parser.add_argument("--bande", type=float, help="place de la bande de parasites (0 à 1)")
    args = parser.parse_args()

    with open(args.config, encoding="utf-8") as f:
        rendu = re.search(r"^Config\.Rendu = \{.*?^\}", f.read(), re.DOTALL | re.MULTILINE).group(0)
    with open(args.projet, encoding="utf-8") as f:
        lighting = json.load(f)["tree"]["Lighting"]
    source = Image.open(args.image).convert("RGB")
    w, h = source.size
    img = np.asarray(source).astype(np.float32) / 255
    level = args.danger

    bloom = lighting["Halo"]["$properties"]
    bright = np.clip(img - 0.75, 0, 1) * 4
    glow = Image.fromarray((np.clip(bright, 0, 1) * 255).astype(np.uint8))
    glow = (
        np.asarray(glow.filter(ImageFilter.GaussianBlur(bloom["Size"] * h / 1080))).astype(np.float32) / 255
    )
    img = np.clip(img + glow * bloom["Intensity"] * 0.5, 0, 1)

    grade = lighting["Etalonnage"]["$properties"]
    img = correct(img, grade["Saturation"], grade["Contrast"], grade["Brightness"], grade["TintColor"])
    if level > 0:
        d = re.search(r"Danger = \{ Contrast = ([\d.-]+), Saturation = ([\d.-]+), .*?\(([\d, ]+)\)", rendu)
        tint = 1 + (np.array([int(v) for v in d.group(3).split(",")]) / 255 - 1) * level
        img = correct(img, float(d.group(2)) * level, float(d.group(1)) * level, 0, tint)

    def mix(key):
        calm = number(rendu, key)
        return calm + (number(rendu, key + "Danger", calm) - calm) * level

    path = os.path.join(args.images, "Bande.png")
    band = re.search(r"\n\tBande = \{.*?\n\t\}", rendu, re.DOTALL)
    if args.bande is not None and band and os.path.exists(path):
        calm, danger = number(band.group(0), "Calme"), number(band.group(0), "Danger")
        tall = int(number(band.group(0), "Haut") * h)
        layer = np.zeros((h, w, 4), np.float32)
        top = int(-tall + args.bande * (h + tall))
        a, b = max(top, 0), min(top + tall, h)
        layer[a:b] = stretch(path, w, tall)[a - top : b - top]
        img = over(img, layer, calm + (danger - calm) * level)
    size = number(rendu, "GrainTaille")  # (ancien réglage : grain rétréci)
    img = over(
        img, tile(os.path.join(args.images, "Grain.png"), w, h, size and int(size), (37, 91)), mix("Grain")
    )
    path = os.path.join(args.images, "Trame.png")
    if number(rendu, "Trame") is not None and os.path.exists(path):
        img = over(img, tile(path, w, h), number(rendu, "Trame"))
    img = over(img, stretch(os.path.join(args.images, "Vignette.png"), w, h), mix("Vignette"))
    Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)).save(args.out)


if __name__ == "__main__":
    main()
