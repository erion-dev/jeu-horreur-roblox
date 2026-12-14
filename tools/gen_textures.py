"""
Textures du jeu générées par script (numpy + Pillow), toutes raccordables (elles se
répètent sans couture) :

  - matières de l'internat (MaterialVariant de Roblox) : couleur, relief (normal map au
    format OpenGL de Roblox, réglé par l'inclinaison moyenne de la surface), rugosité, et
    métal pour le métal peint écaillé. Les couleurs sont très claires (moyenne 0,86) :
    Roblox les multiplie par la couleur de chaque pièce, donc les murs, sols et meubles
    gardent leurs teintes ;
  - effets d'écran (RenduController) : grain de pellicule, trame (lignes et points),
    vignette ;
  - goutte de pluie (particule de OrageController, dehors devant les fenêtres).

Utilisation (depuis la racine du dépôt) :
  python3 tools/gen_textures.py                 écrit tout dans assets/textures/
  python3 tools/gen_textures.py --heights DIR   écrit aussi les cartes de hauteur et la
                                                pente du relief par pixel (aperçus Blender)
  python3 tools/gen_textures.py --seulement goutte,grain   seulement ces images

Le résultat est toujours le même (graines fixes) : relancer ne change rien tant que le
script ne change pas.
"""

import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "textures")


# ---------------------------------------------------------------------------------------
# Bruits périodiques


def rng(seed):
    return np.random.default_rng(seed)


def spectral(n, seed, beta=2.0, low=1.0, high=None, stretch=(1.0, 1.0)):
    """Bruit fractal périodique : bruit blanc filtré en 1/f^beta dans le domaine de Fourier.
    stretch étire le bruit (x, y) : (6, 1) donne des fibres horizontales."""
    white = rng(seed).standard_normal((n, n))
    fy = np.fft.fftfreq(n)[:, None] * n
    fx = np.fft.fftfreq(n)[None, :] * n
    f = np.sqrt((fx * stretch[0]) ** 2 + (fy * stretch[1]) ** 2)
    f[0, 0] = 1
    amp = 1.0 / f ** (beta / 2)
    amp[f < low] = 0
    if high:
        amp *= np.exp(-((f / high) ** 2))
    out = np.real(np.fft.ifft2(np.fft.fft2(white) * amp))
    out -= out.mean()
    return out / (out.std() + 1e-9)


def unit(a):
    """Ramène entre 0 et 1."""
    lo, hi = a.min(), a.max()
    return (a - lo) / (hi - lo + 1e-9)


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def worley(n, cells, seed):
    """Voronoï périodique : distances F1 et F2 au point le plus proche (en pixels)."""
    jitter = rng(seed).random((cells, cells, 2))
    size = n / cells
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    cy, cx = (yy // size).astype(int), (xx // size).astype(int)
    f1 = np.full((n, n), 1e9, np.float32)
    f2 = np.full((n, n), 1e9, np.float32)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            ny, nx = (cy + dy) % cells, (cx + dx) % cells
            py = (cy + dy + jitter[ny, nx, 0]) * size
            px = (cx + dx + jitter[ny, nx, 1]) * size
            d = np.sqrt((yy - py) ** 2 + (xx - px) ** 2)
            f2 = np.where(d < f1, f1, np.minimum(f2, d))
            f1 = np.minimum(f1, d)
    return f1, f2


def warp(a, dx, dy):
    """Déforme une image périodique par un champ de déplacement (en pixels)."""
    n = a.shape[0]
    yy, xx = np.mgrid[0:n, 0:n]
    return a[(yy + dy).astype(int) % n, (xx + dx).astype(int) % n]


def blur(a, radius):
    """Flou gaussien périodique (par Fourier)."""
    n = a.shape[0]
    f = np.fft.fftfreq(n)
    g = np.exp(-2 * (np.pi * radius) ** 2 * (f[:, None] ** 2 + f[None, :] ** 2))
    return np.real(np.fft.ifft2(np.fft.fft2(a) * g))


def cracks(n, seed, density=0.5, width=1.4):
    """Fissures : bords de cellules de Voronoï déformés, gardés seulement par endroits."""
    f1, f2 = worley(n, 6, seed)
    edge = f2 - f1
    wx = spectral(n, seed + 1, beta=2.4, low=2) * n * 0.012
    wy = spectral(n, seed + 2, beta=2.4, low=2) * n * 0.012
    edge = warp(edge, wx, wy)
    line = 1 - smooth(0, width * n / 1024 * 2, edge)
    mask = smooth(1 - density - 0.15, 1 - density + 0.15, unit(spectral(n, seed + 3, beta=3, low=1)))
    return line * mask


def normal_map(height, tilt):
    """Carte de hauteur → normal map OpenGL (vert vers le haut de l'image), périodique.
    La force du relief est choisie pour que la surface penche en moyenne de `tilt` degrés :
    trop fort, un mur paraît granuleux et sombre sous une lumière rasante."""
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.5
    gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 0.5
    slope = np.sqrt(gx * gx + gy * gy)
    low, high = 1e-4, 1e5
    for _ in range(40):  # recherche de la force par dichotomie (échelle logarithmique)
        strength = np.sqrt(low * high)
        if np.degrees(np.arctan(slope * strength)).mean() > tilt:
            high = strength
        else:
            low = strength
    nx, ny, nz = -gx * strength, gy * strength, np.ones_like(height)
    length = np.sqrt(nx * nx + ny * ny + nz * nz)
    return np.stack([nx, ny, nz], -1) / length[..., None] * 0.5 + 0.5, strength


# ---------------------------------------------------------------------------------------
# Écriture


written = []


def save(name, data, mode="RGB"):
    path = os.path.join(OUT, name + ".png")
    data = np.clip(data, 0, 1)
    if mode == "L":
        img = Image.fromarray((data * 255 + 0.5).astype(np.uint8), "L")
    elif mode == "RGBA":
        img = Image.fromarray((data * 255 + 0.5).astype(np.uint8), "RGBA")
    else:
        img = Image.fromarray((data[..., :3] * 255 + 0.5).astype(np.uint8), "RGB")
    img.save(path, optimize=True)
    written.append(path)


heights_dir = None


COLOR_MEAN = 0.86  # luminosité moyenne des textures de couleur (elles assombrissent Part.Color)


def material(name, color, height, tilt, rough, metal=None):
    color = np.clip(color * (COLOR_MEAN / color.mean()), 0, 1)
    save(f"{name}_Couleur", color)
    normals, strength = normal_map(height, tilt)
    save(f"{name}_Relief", normals)
    save(f"{name}_Rugosite", rough, "L")
    if metal is not None:
        save(f"{name}_Metal", metal, "L")
    if heights_dir:  # pour un aperçu Blender : hauteur 0..1 et pente par pixel (relief)
        Image.fromarray((unit(height) * 65535).astype(np.uint16)).save(os.path.join(heights_dir, f"{name}_Hauteur.png"))
        with open(os.path.join(heights_dir, f"{name}_Hauteur.txt"), "w") as file:
            file.write(f"{strength * float(height.max() - height.min()) / height.shape[0]}\n")


def tint(gray, rgb):
    return gray[..., None] * np.array(rgb)[None, None, :]


def mix(a, b, t):
    a, b, t = np.asarray(a), np.asarray(b), np.asarray(t)
    if max(a.ndim, b.ndim) == 3 and t.ndim == 2:
        t = t[..., None]  # même mélange pour R, V et B
    return a + (b - a) * t


# ---------------------------------------------------------------------------------------
# Matières


def platre():
    """Murs et plafonds : plâtre bosselé, taches d'humidité, fissures, crasse."""
    n = 1024
    bumps = spectral(n, 11, beta=2.2, low=4) * 0.5 + spectral(n, 12, beta=1.2, low=60, high=300) * 0.35
    trowel = spectral(n, 13, beta=3.0, low=2, stretch=(1.0, 2.5)) * 0.6
    crack = cracks(n, 14, density=0.35)
    pits_f1, _ = worley(n, 24, 15)
    pits = (1 - smooth(0, 5, pits_f1)) * (unit(spectral(n, 16, beta=1, low=8)) > 0.8)
    height = bumps + trowel - crack * 2.5 - pits * 1.5

    stain_field = unit(spectral(n, 17, beta=3.2, low=1))
    stain = smooth(0.58, 0.75, stain_field)
    tide = smooth(0.0, 0.02, np.abs(stain_field - 0.6) * -1 + 0.02)  # auréole au bord des taches
    dirt = unit(spectral(n, 18, beta=1.6, low=20))
    drips = smooth(0.62, 0.9, unit(spectral(n, 19, beta=2.0, low=2, stretch=(1.0, 12.0))))
    gray = 0.93 - 0.06 * unit(bumps) - 0.12 * smooth(0.55, 0.95, dirt) - 0.35 * crack - 0.25 * pits
    gray -= 0.1 * drips
    color = tint(gray, (1.0, 1.0, 0.98))
    color = mix(color, color * np.array([0.78, 0.7, 0.55]), stain * 0.85)
    color = mix(color, color * np.array([0.62, 0.55, 0.45]), tide * 0.6)
    rough = 0.86 + 0.08 * unit(bumps) - 0.12 * stain
    material("Platre", color, height, 9, rough)


def carrelage():
    """Sols carrelés et faïence : carreaux d'un stud (8 x 8 par texture), joints sales,
    coins ébréchés, quelques carreaux fendus ou tachés."""
    n, count = 1024, 8
    r = rng(21)
    size = n / count
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    ty, tx = (yy // size).astype(int), (xx // size).astype(int)
    ly, lx = yy - ty * size, xx - tx * size
    edge = np.minimum(np.minimum(lx, size - 1 - lx), np.minimum(ly, size - 1 - ly))
    grout_w = 4.5
    tile = smooth(grout_w - 0.5, grout_w + 3.5, edge)

    per_tile = r.random((count, count))
    tilt_x, tilt_y = r.normal(0, 1, (count, count)), r.normal(0, 1, (count, count))
    tilt = (tilt_x[ty, tx] * (lx / size - 0.5) + tilt_y[ty, tx] * (ly / size - 0.5)) * 0.25
    chip = np.zeros((n, n), np.float32)
    for _ in range(26):  # éclats dans les coins
        cy, cx = r.integers(0, count + 1) * size, r.integers(0, count + 1) * size
        rad = r.uniform(6, 16)
        d = np.sqrt(((yy - cy + n / 2) % n - n / 2) ** 2 + ((xx - cx + n / 2) % n - n / 2) ** 2)
        chip = np.maximum(chip, 1 - smooth(rad * 0.6, rad, d + spectral(n, 22, beta=1.5, low=30) * 2))
    broken = (per_tile > 0.9)[ty, tx]
    crack = cracks(n, 23, density=0.9, width=1.0) * broken
    surface = spectral(n, 24, beta=2.0, low=8) * 0.08
    height = tile * (1 + tilt + surface) - chip * tile * 0.7 - crack * 0.6

    dirt = unit(spectral(n, 25, beta=1.8, low=6))
    tone = 0.9 + (per_tile[ty, tx] - 0.5) * 0.12
    stained = (r.random((count, count)) > 0.85)[ty, tx] * smooth(0.4, 0.7, unit(spectral(n, 26, beta=2.5, low=3)))
    grime_edge = 1 - smooth(grout_w, grout_w + 14, edge)
    gray_tile = tone - 0.1 * grime_edge * dirt - 0.18 * smooth(0.6, 0.95, dirt) - 0.3 * crack
    gray = mix(np.full((n, n), 0.34) - 0.12 * dirt, gray_tile, tile)
    gray = gray - chip * 0.25 * tile
    color = tint(gray, (1.0, 0.99, 0.96))
    color = mix(color, color * np.array([0.8, 0.74, 0.6]), stained * 0.7)
    rough = mix(np.full((n, n), 0.95), 0.4 + 0.2 * smooth(0.5, 0.9, dirt) + 0.15 * stained, tile)
    rough = np.maximum(rough, chip * 0.8)
    material("Carrelage", color, height, 9, rough)


def planches(n, seed, rows, seams=True):
    """Planches de bois horizontales : veines, nœuds, joints décalés, rayures."""
    r = rng(seed)
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    rows = rows if seams else 1
    row_h = n / rows
    row = (yy // row_h).astype(int)
    ly = yy - row * row_h
    # Chaque rangée : 2 ou 3 planches, joints décalés.
    board = np.zeros((n, n), int)
    end_dist = np.full((n, n), 1e9, np.float32)
    for i in range(rows if seams else 0):
        cuts = np.sort(r.uniform(0, n, r.integers(2, 4)))
        sel = row == i
        x = xx[sel]
        idx = np.searchsorted(cuts, x) % len(cuts)
        board[sel] = idx + i * 10
        d = np.min(np.abs(((x[:, None] - cuts[None, :]) + n / 2) % n - n / 2), axis=1)
        end_dist[sel] = d
    ids = np.unique(board)
    shift = {b: r.uniform(0, n) for b in ids}
    tone = {b: r.uniform(-0.07, 0.07) for b in ids}
    sx = np.vectorize(shift.get)(board).astype(np.float32)
    tn = np.vectorize(tone.get)(board).astype(np.float32)

    fibers = spectral(n, seed + 1, beta=1.8, low=3, stretch=(14.0, 1.0))
    rings_src = spectral(n, seed + 2, beta=2.6, low=1, stretch=(6.0, 1.0))
    xs = (xx + sx).astype(int) % n
    ys = yy.astype(int)
    fib = fibers[ys, xs]
    rings = np.sin((ly / row_h * (3 if seams else 9) + rings_src[ys, xs] * 1.6) * np.pi * 2)
    knots_f1, _ = worley(n, 5, seed + 3)
    knot = (1 - smooth(0, n * 0.018, knots_f1)) * (unit(spectral(n, seed + 4, beta=1, low=2)) > 0.6)
    scratch = np.clip(spectral(n, seed + 5, beta=0.6, low=40, stretch=(20.0, 1.0)) - 2.6, 0, 1)
    wear = unit(spectral(n, seed + 6, beta=3, low=1))

    groove = np.ones((n, n), np.float32)
    if seams:
        groove = smooth(0.5, 3.0, np.minimum(ly, row_h - 1 - ly)) * smooth(0.5, 2.5, end_dist)
    height = groove * (1 + fib * 0.05 + rings * 0.03 - scratch * 0.15) - knot * 0.08
    gray = 0.84 + tn + fib * 0.07 + rings * 0.08 - knot * 0.3 + scratch * 0.08 - (1 - groove) * 0.5
    gray += (wear - 0.5) * 0.08
    rough = 0.62 + 0.12 * fib - 0.12 * wear + (1 - groove) * 0.3
    return gray, height, rough


def parquet():
    gray, height, rough = planches(1024, 31, 8)
    material("Parquet", tint(gray, (1.0, 0.96, 0.9)), height, 8, rough)


def bois():
    gray, height, rough = planches(512, 41, 4, seams=False)
    material("Bois", tint(gray, (1.0, 0.96, 0.9)), height, 5, rough)


def metal():
    """Casiers, lits, barreaux, portes : métal peint, écaillé (métal nu brossé dessous),
    rayé, avec des plaques de rouille piquée. La peinture garde la couleur de la pièce."""
    n = 512
    brushed = spectral(n, 51, beta=1.4, low=10, stretch=(25.0, 1.0))
    rust_field = unit(spectral(n, 52, beta=2.6, low=1) + spectral(n, 53, beta=1.2, low=20) * 0.35)
    rust = smooth(0.57, 0.67, rust_field)
    pits_f1, _ = worley(n, 40, 54)
    pits = (1 - smooth(0, 3, pits_f1)) * rust
    scratch = np.clip(spectral(n, 55, beta=0.5, low=30, stretch=(18.0, 1.0)) - 2.4, 0, 1)
    flakes = unit(spectral(n, 56, beta=1.6, low=12))
    chips_field = unit(spectral(n, 57, beta=2.0, low=6) + spectral(n, 58, beta=1.0, low=40) * 0.3)
    chips = smooth(0.66, 0.69, chips_field) * (1 - rust)  # peinture partie : métal nu
    bare = np.maximum(chips, scratch)
    height = brushed * 0.04 + (1 - bare) * 0.12 + rust * (0.4 + flakes * 0.5) - pits * 0.6 - scratch * 0.1

    paint_col = tint(0.9 + brushed * 0.015, (1.0, 1.0, 1.0))
    bare_col = tint(0.97 + brushed * 0.03, (1.0, 1.0, 1.0))
    rust_col = tint(0.55 + flakes * 0.3, (1.0, 0.62, 0.42))
    color = mix(mix(paint_col, bare_col, bare), rust_col, rust)
    color = color * (1 - pits[..., None] * 0.5)
    rough = (0.55 + brushed * 0.04) * (1 - bare) + (0.32 + brushed * 0.05) * bare
    rough = rough + (0.92 - rough) * rust
    metalness = (0.12 + 0.8 * bare) * (1 - rust)
    material("Metal", color, height, 6, rough, metalness)


def beton():
    """Sols de béton : pores, granulats, taches, fissures."""
    n = 1024
    pores_f1, _ = worley(n, 90, 61)
    pores = (1 - smooth(0, 2.2, pores_f1)) * (unit(spectral(n, 62, beta=1, low=40)) > 0.55)
    grain = spectral(n, 63, beta=1.0, low=80, high=400)
    lumps = spectral(n, 64, beta=2.4, low=3)
    crack = cracks(n, 65, density=0.4)
    height = lumps * 0.25 + grain * 0.15 - pores * 0.8 - crack * 2.0
    stain = smooth(0.55, 0.8, unit(spectral(n, 66, beta=3, low=1)))
    gray = 0.86 + grain * 0.03 + lumps * 0.03 - pores * 0.3 - crack * 0.35 - stain * 0.22
    color = tint(gray, (1.0, 0.99, 0.97))
    rough = 0.9 - stain * 0.25
    material("Beton", color, height, 12, rough)


def tissu():
    """Draps, matelas, couvertures : toile tissée, fibres, taches jaunies."""
    n = 512
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    f = 2 * np.pi * 64 / n
    warp_ = np.sin(xx * f) * 0.5 + 0.5
    weft = np.sin(yy * f) * 0.5 + 0.5
    checker = (np.floor(xx * 64 / n) + np.floor(yy * 64 / n)) % 2
    weave = np.where(checker > 0, warp_ * (0.6 + 0.4 * weft), weft * (0.6 + 0.4 * warp_))
    fuzz = spectral(n, 71, beta=1.2, low=20)
    stain_field = unit(spectral(n, 72, beta=3, low=1))
    stain = smooth(0.62, 0.78, stain_field)
    height = weave * 0.6 + fuzz * 0.1
    gray = 0.86 + weave * 0.08 + fuzz * 0.03
    color = tint(gray, (1.0, 1.0, 0.98))
    color = mix(color, color * np.array([0.85, 0.78, 0.58]), stain * 0.8)
    rough = np.full((n, n), 0.97)
    material("Tissu", color, height, 12, rough)


# ---------------------------------------------------------------------------------------
# Effets d'écran


def grain():
    """Grain de pellicule : points noirs et points blancs plus discrets, semi-transparents
    (les points blancs éclaircissent les noirs : moins forts, l'ombre reste profonde)."""
    n = 256
    noise = rng(81).standard_normal((n, n))
    noise = noise * 0.75 + blur(noise, 0.7) * 0.6
    level = np.where(noise > 0, 1.0, 0.0)
    alpha = np.clip(np.abs(noise) * np.where(noise > 0, 0.3, 0.45), 0, 1)
    save("Grain", np.stack([level, level, level, alpha], -1), "RGBA")


def trame():
    """Trame façon vieil écran : une ligne sombre sur trois et une fine trame de points
    (matrice de Bayer 4 x 4)."""
    n = 48
    yy, xx = np.mgrid[0:n, 0:n]
    lines = (yy % 3 == 2) * 0.32
    bayer = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16.0
    dots = (bayer[yy % 4, xx % 4] > 0.7) * 0.1
    alpha = np.clip(lines + dots, 0, 1)
    zero = np.zeros((n, n))
    save("Trame", np.stack([zero, zero, zero, alpha], -1), "RGBA")


def vignette():
    """Vignette : bords et coins assombris, centre intact (étirée à la taille de l'écran)."""
    n = 512
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    u, v = (xx + 0.5) / n * 2 - 1, (yy + 0.5) / n * 2 - 1
    d = np.sqrt(u * u * 0.85 + v * v)
    alpha = smooth(0.45, 1.25, d) ** 1.4
    noise = blur(rng(91).standard_normal((n, n)), 6) * 0.04  # évite les paliers
    alpha = np.clip(alpha + noise * alpha, 0, 1)
    zero = np.zeros((n, n))
    save("Vignette", np.stack([zero, zero, zero, alpha], -1), "RGBA")


def goutte():
    """Goutte de pluie qui tombe (particule carrée de OrageController) : trait vertical fin et
    flou, qui s'efface aux deux bouts."""
    n = 128
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    u = (xx + 0.5 - n / 2) / 2.2
    v = (yy + 0.5) / n
    alpha = np.exp(-u * u) * smooth(0.0, 0.3, v) * (1 - smooth(0.65, 1.0, v)) * 0.9
    one = np.ones((n, n))
    save("Goutte", np.stack([one, one, one, alpha], -1), "RGBA")


def main():
    global heights_dir
    args = sys.argv[1:]
    if "--heights" in args:
        heights_dir = args[args.index("--heights") + 1]
        os.makedirs(heights_dir, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)
    makers = (platre, carrelage, parquet, bois, metal, beton, tissu, grain, trame, vignette, goutte)
    if "--seulement" in args:
        names = args[args.index("--seulement") + 1].split(",")
        makers = tuple(m for m in makers if m.__name__ in names)
    for make in makers:
        make()
        print("ok", make.__name__, flush=True)
    total = sum(os.path.getsize(p) for p in written)
    print(f"{len(written)} images dans {os.path.relpath(OUT, ROOT)} ({total / 1e6:.1f} Mo)")


if __name__ == "__main__":
    main()
