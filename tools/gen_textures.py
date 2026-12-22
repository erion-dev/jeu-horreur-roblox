"""
Images des effets d'écran et de lumière, générées par script (numpy + Pillow) :

  - Trame : lignes de balayage et points de couleur d'un vieil écran (RenduController) ;
  - Grain : grain de pellicule (RenduController), raccordable ;
  - Bande : bande de parasites qui défile (RenduController) ;
  - Vignette : bords et coins assombris (RenduController) ;
  - Halo : lumière dans la brume, sous les lampes et devant les fenêtres (LumiereController) ;
  - Goutte : goutte de pluie (particule de OrageController).

Les matières (murs, sols, bois...) viennent de scans : tools/gen_materiaux.py.

Utilisation (depuis la racine du dépôt) :
  python3 tools/gen_textures.py                          écrit tout dans assets/textures/
  python3 tools/gen_textures.py --seulement halo,grain   seulement ces images

Le résultat est toujours le même (graines fixes) : relancer ne change rien tant que le
script ne change pas.
"""

import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "textures")
written = []


def rng(seed):
    return np.random.default_rng(seed)


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def blur(a, radius):
    """Flou gaussien périodique (par Fourier)."""
    n = a.shape[0]
    f = np.fft.fftfreq(n)
    g = np.exp(-2 * (np.pi * radius) ** 2 * (f[:, None] ** 2 + f[None, :] ** 2))
    return np.real(np.fft.ifft2(np.fft.fft2(a) * g))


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


def trame():
    """Trame de vieil écran : une ligne sombre sur trois au bord adouci, et des colonnes de points
    rouges, verts et bleus très sombres (les luminophores). Un pixel de l'image = un pixel de
    l'écran (RenduController ne l'agrandit que d'un nombre entier : pas de moiré)."""
    n = 48  # multiple de 3 (lignes, couleurs) et de 4 (décalage des points)
    yy, xx = np.mgrid[0:n, 0:n]
    lines = np.array([0.02, 0.09, 0.32])[yy % 3]
    # Une colonne de points sur deux est décalée, comme les briques d'un mur.
    dots = np.where((yy // 3 + xx // 3) % 2 == 0, 0.07, 0.0)
    colors = np.array([[0.30, 0.02, 0.04], [0.02, 0.24, 0.05], [0.03, 0.05, 0.34]])[xx % 3]
    # La ligne sombre reste noire ; les points ne colorent que les lignes claires.
    share = (dots / np.maximum(lines + dots, 1e-6))[..., None]
    save("Trame", np.concatenate([colors * share, (lines + dots)[..., None]], -1), "RGBA")


def grain():
    """Grain de pellicule : grains fins, à peine fondus entre eux, un peu plus serrés par
    endroits. Points noirs, et points blancs bien plus discrets : ils éclaircissent les noirs, et
    trop forts ils feraient de la poussière qui cache les détails dans l'ombre."""
    n = 512
    r = rng(81)
    fine = blur(r.standard_normal((n, n)), 0.45)
    # Amplitude qui varie doucement : le grain n'est pas un voile parfaitement régulier.
    patch = blur(r.standard_normal((n, n)), 5)
    noise = fine / fine.std() * (1 + 0.18 * patch / patch.std())
    level = np.where(noise > 0, 1.0, 0.0)
    alpha = np.clip(np.abs(noise) * np.where(noise > 0, 0.17, 0.42), 0, 1)
    # Points clairs un peu chauds, comme sur une vieille pellicule.
    save("Grain", np.stack([level, level * 0.97, level * 0.9, alpha], -1), "RGBA")


def bande():
    """Bande de parasites (vieille télévision) : lueur douce, hachée de fines lignes, étirée sur
    toute la largeur de l'écran."""
    h, w = 256, 256
    r = rng(103)
    v = (np.arange(h) + 0.5) / h
    # Monte lentement, retombe plus vite : la bande semble tirer l'image vers le bas.
    bell = smooth(0, 0.72, v) * (1 - smooth(0.78, 1, v))
    lines = 0.55 + 0.45 * r.random(h)
    streaks = blur(r.standard_normal((h, w)), 0.1)
    streaks = np.real(
        np.fft.ifft(np.fft.fft(streaks, axis=1) * np.exp(-((np.fft.fftfreq(w) * 60) ** 2)), axis=1)
    )
    streaks = np.clip(0.75 + streaks / streaks.std() * 0.22, 0, 1)
    alpha = bell[:, None] * lines[:, None] * streaks
    tint = np.array([0.86, 1.0, 0.92])
    save("Bande", np.concatenate([np.broadcast_to(tint, (h, w, 3)), alpha[..., None]], -1), "RGBA")


def halo():
    """Halo dans la brume (LumiereController) : doux sur ses quatre bords, le milieu plus clair.
    Le Beam n'en montre que la moitié, du milieu vers un bord : peu importe son sens."""
    n = 256
    t = (np.arange(n) + 0.5) / n * 2 - 1
    bell = np.clip(np.cos(t * np.pi / 2), 0, 1) ** 1.6
    alpha = bell[:, None] * bell[None, :]
    alpha = np.clip(alpha + rng(97).uniform(-0.5, 0.5, (n, n)) / 255, 0, 1)  # évite les paliers
    white = np.ones((n, n))
    save("Halo", np.stack([white, white, white, alpha], -1), "RGBA")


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
    args = sys.argv[1:]
    os.makedirs(OUT, exist_ok=True)
    makers = (trame, grain, bande, vignette, halo, goutte)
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
