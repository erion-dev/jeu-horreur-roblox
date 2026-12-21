"""
Matériaux des murs, des sols et du dehors : photos scannées libres (Poly Haven, CC0) préparées
pour les MaterialVariant de Roblox.

Chaque matériau de MATERIAUX donne assets/textures/materiaux/<Nom>_Couleur|Relief|Rugosite|Metal.jpg
et une ligne de materiaux.json, que tools/upload_assets.py lit pour écrire le nœud MaterialService
de default.project.json. Le jeu multiplie la couleur de l'image par Part.Color : l'image est donc
ramenée à une moyenne claire et neutre (l'usure, les taches et les joints restent), et la couleur
des pièces de Map/Builder.luau continue de décider de l'ambiance.

  python3 tools/gen_materiaux.py [--only Nom...] [--planche image.jpg]
"""

import argparse
import json
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import polyhaven  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "textures", "materiaux")
SIZE = 1024
LUMA = np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)

# nom -> matériau de base de Roblox, source Poly Haven, studs par carreau et réglages :
#   defaut   remplace le matériau de base partout (sinon : seulement les pièces qui le nomment)
#   motif    « Organic » casse la répétition (plâtre, béton, terre) ; « Regular » pour les motifs
#   chroma   part des écarts de couleur gardée (1 = tout, 0 = gris)
#   contraste, creux (force de l'ombre des joints), rugueux (ajouté), relief (force), tourne (90°)
MATERIAUX = {
    "PlatreUse": {"base": "Plaster", "source": "painted_plaster_wall", "studs": 11, "defaut": True, "motif": "Organic", "chroma": 0.7, "contraste": 1.7},
    "PlatreEcaille": {"base": "Plaster", "source": "peeling_painted_wall", "studs": 9, "motif": "Organic", "chroma": 0.6, "rugueux": -0.18},
    "PlatreAbime": {"base": "Plaster", "source": "worn_plaster_wall", "studs": 12, "motif": "Organic", "chroma": 0.7},
    "PapierPeint": {"base": "Plaster", "source": "decrepit_wallpaper", "studs": 9, "chroma": 0.6, "contraste": 1.4, "dessin": True},
    "MurCave": {"base": "Slate", "source": "old_stone_wall", "studs": 9, "chroma": 0.6},
    "BriqueUsee": {"base": "Brick", "source": "red_brick_03", "studs": 7, "defaut": True, "chroma": 0.7},
    "Ardoises": {"base": "Slate", "source": "roof_slates_02", "studs": 10, "chroma": 0.7},
    "FaienceMurale": {"base": "CeramicTiles", "source": "tiled_floor_001", "studs": 5.5, "defaut": True, "chroma": 0.35, "contraste": 1.2, "creux": 0.9, "rugueux": -0.22},
    "Damier": {"base": "CeramicTiles", "source": "checkered_pavement_tiles", "studs": 8, "chroma": 0.6, "rugueux": -0.12},
    "CarreauxUses": {"base": "CeramicTiles", "source": "worn_tile_floor", "studs": 8, "chroma": 0.7, "rugueux": -0.1},
    "Tomettes": {"base": "CeramicTiles", "source": "floor_tiles_08", "studs": 8, "chroma": 0.8, "rugueux": -0.1},
    "PointDeHongrie": {"base": "WoodPlanks", "source": "herringbone_parquet", "studs": 9, "chroma": 0.7, "contraste": 1.5, "creux": 0.9, "rugueux": -0.12},
    "PlanchesUsees": {"base": "WoodPlanks", "source": "old_wood_floor", "studs": 8, "defaut": True, "chroma": 0.7},
    "BoisUse": {"base": "Wood", "source": "wood_table_worn", "studs": 5, "defaut": True, "chroma": 0.6, "contraste": 0.8},
    "Lambris": {"base": "Wood", "source": "weathered_brown_planks", "studs": 7, "chroma": 0.35, "tourne": True, "creux": 0.9, "rugueux": -0.1},
    "BetonSale": {"base": "Concrete", "source": "dirty_concrete", "studs": 10, "defaut": True, "motif": "Organic", "chroma": 0.7},
    "BetonFissure": {"base": "Concrete", "source": "damaged_concrete_floor", "studs": 11, "motif": "Organic", "chroma": 0.7},
    "Dalles": {"base": "Slate", "source": "monastery_stone_floor", "studs": 10, "chroma": 0.6},
    "TapisSale": {"base": "Carpet", "source": "dirty_carpet", "studs": 4, "defaut": True, "motif": "Organic", "chroma": 0.1},
    "Paves": {"base": "Cobblestone", "source": "cobblestone_floor_08", "studs": 9, "defaut": True, "chroma": 0.7},
    "TerreEtFeuilles": {"base": "Ground", "source": "brown_mud_leaves_01", "studs": 10, "defaut": True, "motif": "Organic", "chroma": 0.35},
    "MarbreUse": {"base": "Marble", "source": "marble_01", "studs": 8, "chroma": 0.8},
    "TolePeinte": {"base": "Metal", "source": "green_metal_rust", "studs": 6, "defaut": True, "motif": "Organic", "chroma": 0.6, "contraste": 0.8, "metal": 0.55},
    "TissuRude": {"base": "Fabric", "source": "rough_linen", "studs": 2.5, "defaut": True, "chroma": 0.5, "contraste": 0.8},
}


def load(source, kind):
    path = polyhaven.texture(source, kind)
    if not path:
        return None
    img = Image.open(path)
    if img.mode.startswith("I"):
        arr = np.asarray(img, dtype=np.float32)
        img = Image.fromarray((arr / 257).clip(0, 255).astype(np.uint8))
    return np.asarray(img.convert("RGB").resize((SIZE, SIZE), Image.LANCZOS), dtype=np.float32) / 255


def linear(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def color_map(o):
    """Couleur ramenée à une moyenne claire : moyenne neutre, écarts gardés, blancs adoucis."""
    px = linear(load(o["source"], "Diffuse"))
    ao = load(o["source"], "AO")
    if ao is not None:
        px = px * (1 - o.get("creux", 0.55) * (1 - ao[:, :, :1]))
    lum = px @ LUMA
    rel = lum / max(float(lum.mean()), 1e-4)
    rel = rel ** o.get("contraste", 1)
    rel /= rel.mean()
    tint = px / np.maximum(px @ LUMA, 1e-4)[..., None]
    mean = tint.reshape(-1, 3).mean(0)
    tint = 1 + (tint / mean - 1) * o.get("chroma", 0.7)
    level = 0.52  # moyenne en lumière linéaire (0,75 en sRGB)
    value = rel * level
    # Les reflets clairs s'arrondissent au lieu d'être coupés.
    value = np.where(value > 0.7, 0.7 + 0.3 * np.tanh((value - 0.7) / 0.3), value)
    return srgb(np.clip(value[..., None] * tint, 0, 1))


def wallpaper():
    """Motif de papier peint (damas et rayures), à moitié effacé : facteur de couleur 0,6 à 1."""
    n = SIZE
    y, x = np.mgrid[0:n, 0:n].astype(np.float32) / n
    cols, rows = 6, 5
    value = np.ones((n, n), dtype=np.float32)
    # Rayures : une large et deux filets par colonne.
    u = (x * cols) % 1
    value -= 0.1 * (np.abs(u - 0.5) > 0.36)
    value -= 0.16 * ((np.abs(np.abs(u - 0.5) - 0.36) < 0.012) | (np.abs(np.abs(u - 0.5) - 0.39) < 0.006))
    # Palmette de damas au milieu de chaque colonne, décalée une colonne sur deux.
    shift = 0.5 * (np.floor(x * cols) % 2)
    v = (y * rows + shift) % 1 - 0.5
    a, b = (u - 0.5) * (n / cols) / (n / rows), v
    r, t = np.hypot(a, b), np.arctan2(a, -b)
    petals = 0.2 + 0.075 * np.cos(5 * t) + 0.05 * np.cos(2 * t)
    leaf = (r < petals) & (np.abs(r - petals * 0.72) > 0.012) & (np.abs(r - petals * 0.4) > 0.01)
    stem = (np.abs(a - 0.03 * np.sin(b * 18)) < 0.008) & (np.abs(b) > 0.24)
    dots = np.hypot(np.abs(a) - 0.13, np.abs(b) - 0.31) < 0.022
    value -= 0.24 * (leaf | stem | dots)
    # Effacé par endroits (bruit doux raccordable).
    fade = np.zeros((n, n), dtype=np.float32)
    rng = np.random.default_rng(7)
    for f in (2, 3, 5, 9):
        p, q, w = rng.uniform(0, 6.28, 3)
        fade += np.sin(2 * np.pi * f * x + p + 2 * np.sin(2 * np.pi * y + w)) * np.sin(2 * np.pi * f * y + q) / f
    keep = np.clip(0.62 + 0.55 * fade, 0.12, 1)
    return 1 - (1 - value) * keep


def save(name, kind, px, quality):
    path = os.path.join(OUT, f"{name}_{kind}.jpg")
    img = Image.fromarray((np.clip(px, 0, 1) * 255 + 0.5).astype(np.uint8))
    img.save(path, quality=quality, subsampling=0)
    return os.path.relpath(path, os.path.join(ROOT, "assets"))


def make(name, o):
    def spin(px):
        return np.rot90(px) if o.get("tourne") else px

    color = spin(color_map(o))
    if o.get("dessin"):
        color = color * wallpaper()[..., None]
    maps = {"couleur": save(name, "Couleur", color, 90)}
    normal = load(o["source"], "nor_gl")
    if o.get("relief"):
        normal[:, :, :2] = 0.5 + (normal[:, :, :2] - 0.5) * o["relief"]
    if o.get("tourne"):
        # Quart de tour : le relief tourne aussi (x, y) -> (-y, x).
        normal = np.rot90(normal)
        normal = np.stack([1 - normal[:, :, 1], normal[:, :, 0], normal[:, :, 2]], 2)
    maps["relief"] = save(name, "Relief", normal, 94)
    rough = spin(load(o["source"], "Rough"))[:, :, :1]
    rough = np.repeat(np.clip(rough + o.get("rugueux", 0), 0.12, 1), 3, 2)
    maps["rugosite"] = save(name, "Rugosite", rough, 88)
    if "metal" in o:
        metal = load(o["source"], "Metal")
        # Sans carte de métal : le métal nu est là où la surface est la plus lisse.
        if metal is None:
            r = rough[:, :, :1]
            metal = np.repeat(np.clip(1.5 - r * 1.3, 0, 1), 3, 2)
        maps["metal"] = save(name, "Metal", metal * o["metal"] / max(float(metal.mean()), 0.05), 85)
    return {
        "base": o["base"],
        "studs": o["studs"],
        "defaut": bool(o.get("defaut")),
        "motif": o.get("motif", "Regular"),
        "maps": maps,
        "source": o["source"],
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--planche")
    args = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    listing = os.path.join(OUT, "materiaux.json")
    sheet = json.load(open(listing, encoding="utf-8")) if os.path.exists(listing) else {}
    for name in args.only or MATERIAUX:
        sheet[name] = make(name, MATERIAUX[name])
        print("fini", name, flush=True)
    sheet = {name: sheet[name] for name in MATERIAUX if name in sheet}
    with open(listing, "w", encoding="utf-8") as file:
        json.dump(sheet, file, indent=1, ensure_ascii=False)
        file.write("\n")
    if args.planche:
        from PIL import ImageDraw

        cols, s = 6, 300
        names = list(sheet)
        board = Image.new("RGB", (cols * s, -(-len(names) // cols) * s))
        draw = ImageDraw.Draw(board)
        for i, name in enumerate(names):
            img = Image.open(os.path.join(ROOT, "assets", sheet[name]["maps"]["couleur"])).resize((s, s), Image.LANCZOS)
            x, y = i % cols * s, i // cols * s
            board.paste(img, (x, y))
            draw.rectangle((x, y, x + 150, y + 14), fill=(0, 0, 0))
            draw.text((x + 4, y + 2), f"{name} ({sheet[name]['base']})", fill=(255, 220, 120))
        board.save(args.planche, quality=88)


if __name__ == "__main__":
    main()
