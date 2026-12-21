"""
Meubles du jeu fabriqués par script (tools/atelier.py) : chaque fonction « @meuble » assemble un
vrai modèle 3D dans le repère du meuble de Map/Builder (studs, devant vers -Z, sol à Y = 0) et
l'exporte dans assets/models/decor/<Clé>.fbx, avec ses textures dans assets/textures/decor/.

  python3 tools/gen_meubles.py                      tous les meubles (long : ~30 s chacun)
  python3 tools/gen_meubles.py --only Casier Banc   seulement ces clés
  python3 tools/gen_meubles.py --apercu dossier     dessine aussi chaque meuble (relu du FBX)
  python3 tools/gen_meubles.py --part 1/2           la première moitié (deux processus à la fois)
"""

import argparse
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import atelier  # noqa: E402
from atelier import Atelier  # noqa: E402

MEUBLES = {}

# Couleurs moyennes (RVB) proches de celles de Builder.Colors.
BOIS = (96, 66, 44)
SOMBRE = (62, 40, 28)
CLAIR = (128, 96, 64)
FONTE = (58, 56, 54)
METAL = (120, 118, 114)
ACIER = (84, 84, 86)
LAITON = (168, 128, 62)
ROUILLE = (112, 72, 46)
DRAP = (176, 168, 148)
FAIENCE = (206, 204, 194)
EMAIL = (190, 190, 176)
PAPIER = (196, 182, 148)


def meuble(key, **options):
    def register(build):
        MEUBLES[key] = (build, options)
        return build

    return register


# -------------------------------------------------------------------------- dortoirs


@meuble("Casier", wear=0.9)
def casier(a):
    """Casier de vestiaire en tôle peinte : porte emboutie, ouïes, cornière, coups."""
    paint = a.mat("tole", (150, 158, 150))
    dark = a.mat("fonte", (30, 30, 30))
    steel = a.mat("acier", METAL)
    w, h, d = 2.3, 7.0, 2.2
    a.box((w, h - 0.35, d), (0, 0.35 + (h - 0.35) / 2, 0), paint, bevel=0.04)
    a.box((w - 0.1, 0.36, d - 0.2), (0, 0.18, 0.05), dark, bevel=0.02)
    front = -d / 2
    a.box((w - 0.18, 6.3, 0.03), (0, 3.62, front - 0.005), dark, bevel=0.0)
    door = a.box((w - 0.3, 6.18, 0.12), (0, 3.62, front - 0.05), paint, bevel=0.045)
    a.box((w - 0.75, 2.5, 0.05), (0, 3.1, front - 0.12), paint, bevel=0.025)
    a.wobble(door, 0.02, 0.8, 3)
    for y0, n in ((5.35, 5), (1.0, 4)):
        for k in range(n):
            a.box((1.15, 0.13, 0.09), (0, y0 + k * 0.23, front - 0.125), paint, rot=(38, 0, 0), bevel=0.03)
            a.box((1.1, 0.05, 0.02), (0, y0 - 0.07 + k * 0.23, front - 0.115), dark, bevel=0)
    a.box((0.62, 0.32, 0.03), (0, 6.6, front - 0.115), steel, bevel=0.012)
    for x, y in ((-0.26, 6.6), (0.26, 6.6)):
        a.ball((0.05, 0.05, 0.03), (x, y, front - 0.135), steel, seg=8)
    # Poignée encastrée, moraillon du cadenas, charnières.
    a.box((0.34, 0.95, 0.04), (0.72, 3.5, front - 0.12), steel, bevel=0.03)
    a.box((0.2, 0.7, 0.03), (0.72, 3.5, front - 0.14), dark, bevel=0.02)
    a.box((0.1, 0.5, 0.12), (0.72, 3.5, front - 0.17), steel, bevel=0.04)
    a.tube([(0.66, 2.86, front - 0.12), (0.66, 2.8, front - 0.24), (0.78, 2.8, front - 0.24), (0.78, 2.86, front - 0.12)], 0.05, steel, 8, 2)
    for y in (1.2, 3.6, 6.0):
        a.cyl(0.42, 0.11, (-w / 2 + 0.13, y, front - 0.09), steel, seg=10)
    a.box((w + 0.02, 0.1, d + 0.04), (0, h - 0.03, 0), paint, bevel=0.04)


@meuble("Radiateur")
def radiateur(a):
    """Radiateur en fonte à colonnes, avec pieds, moulures, robinet et tuyau."""
    iron = a.mat("fonte", (92, 88, 80), wear=0.7)
    rust = a.mat("oxyde", ROUILLE)
    brass = a.mat("laiton", LAITON)
    n = 10
    for i in range(n):
        x = -1.62 + i * 0.36
        for z in (-0.2, 0.0, 0.2):
            profile = [(0.075, 0.55), (0.085, 0.75), (0.07, 0.95), (0.07, 2.35), (0.085, 2.55), (0.075, 2.72)]
            a.lathe(profile, (x, 0, z), iron, seg=8)
        for y, r in ((0.55, 0.3), (2.72, 0.3)):
            a.ball((0.33, 0.36, 0.72), (x, y, 0), iron, seg=12)
            a.cyl(0.37, 0.24, (x, y, 0), iron, axis="x", seg=10)
        a.box((0.05, 1.5, 0.52), (x, 1.65, 0), iron, bevel=0.02)
    for x in (-1.62, 1.62):
        for z in (-0.22, 0.22):
            a.tube([(x, 0.6, z), (x * 1.02, 0.25, z * 1.25), (x * 1.02, 0.03, z * 1.5)], 0.15, iron, 8, 2)
            a.ball((0.24, 0.1, 0.24), (x * 1.02, 0.05, z * 1.5), iron, seg=10)
    a.tube([(1.8, 0.55, 0), (2.02, 0.55, 0), (2.08, 0.5, 0.03), (2.08, 0.0, 0.03)], 0.17, rust, 10, 3)
    a.cyl(0.22, 0.27, (1.95, 0.55, 0), brass, axis="x", seg=6)
    a.cyl(0.3, 0.2, (2.08, 0.72, 0.03), brass, seg=10)
    a.lathe([(0.05, 0), (0.17, 0.03), (0.19, 0.09), (0.17, 0.15), (0.05, 0.18)], (2.08, 0.86, 0.03), a.mat("bois", SOMBRE), seg=12)
    a.tube([(-1.8, 2.72, 0), (-1.95, 2.72, 0)], 0.12, brass, 8)


def literie(a, color):
    """Matelas à rayures fatigué, oreiller creusé et couverture de laine jetée (simulée)."""
    linen = a.mat("lin", DRAP)
    wool = a.mat("laine", color)
    mattress = a.cushion((3.05, 0.62, 6.5), (0, 0.33, 0), linen, puff=0.16, res=12, sag=lambda x, z: 0.09 * math.exp(-(x**2 + (z + 0.6) ** 2 / 4)))
    pillow = a.cushion(
        (2.15, 0.62, 1.15), (0.1, 0.86, 2.5), linen, rot=(-6, 7, 2), puff=0.62, res=10, seed=2,
        sag=lambda x, z: 0.2 * math.exp(-(x**2 * 3 + z**2 * 6)),
    )
    a.drape((4.3, 4.3), (0.12, 0.95, -1.2), wool, [mattress], res=52, frames=55, thick=0.05, rot=6, ground=False, stiff=3)
    # Drap rabattu sous la couverture.
    a.box((3.0, 0.03, 0.9), (0.05, 0.69, 1.25), linen, rot=(0, 5, 0), bevel=0.01)
    _ = pillow


@meuble("LiterieGrise", tris=9000)
def literie_grise(a):
    literie(a, (92, 96, 88))


@meuble("LiterieRouge", tris=9000, seed=5)
def literie_rouge(a):
    literie(a, (112, 44, 38))


@meuble("LitDeCamp", tex=512)
def lit_de_camp(a):
    """Lit de camp : toile tendue sur deux barres, pieds en X, couverture militaire."""
    steel, canvas, wool = a.mat("fonte", ACIER), a.mat("jute", (120, 108, 78)), a.mat("laine", (92, 44, 40))
    cloth = a.surface(lambda u, v: ((u - 0.5) * 2.9, 1.62 - 0.22 * math.sin(math.pi * u) * (0.6 + 0.4 * math.sin(math.pi * v)), (v - 0.5) * 6.9), 14, 24, canvas, 0.05)
    for x in (-1.42, 1.42):
        a.tube([(x, 1.62, -3.55), (x, 1.62, 3.55)], 0.17, steel, 10)
        for z in (-3.56, 3.56):
            a.ball(0.2, (x, 1.62, z), steel, seg=10)
    for z in (-2.9, 0, 2.9):
        for s in (-1, 1):
            a.tube([(1.42 * s, 1.6, z), (-1.35 * s, 0.05, z + 0.08 * s)], 0.12, steel, 8)
        a.cyl(0.26, 0.1, (0, 0.85, z), steel, axis="z", seg=8)
    cover = a.drape((3.7, 3.7), (0.05, 2.0, -1.3), wool, [cloth], res=36, frames=45, thick=0.05, rot=4, ground=False, stiff=4)
    cover.data.transform(Matrix.Translation(atelier.AXES.to_3x3() @ Vector((0, 0.08, 0))))
    a.cushion((2.0, 0.45, 1.05), (0, 1.86, 2.75), canvas, puff=0.6, res=8, seed=3)


# -------------------------------------------------------------------------- cage


def barreaux(a, x0, x1, y0, y1, z, step, dia, mat, axis="x"):
    n = max(1, round(abs(x1 - x0) / step))
    for i in range(1, n):
        t = x0 + (x1 - x0) * i / n
        p = (t, 0, z) if axis == "x" else (z, 0, t)
        a.tube([(p[0], y0, p[2]), (p[0], (y0 + y1) / 2, p[2]), (p[0], y1, p[2])], dia, mat, 8)


@meuble("Cage", tris=15000)
def cage(a):
    """Cage de retenue : cornières rivetées, barreaux ronds, tôle au sol et au toit."""
    iron, rust = a.mat("fonte", (62, 60, 58)), a.mat("rouille", ROUILLE)
    half, h = 3.0, 7.6
    a.box((6.2, 0.26, 6.2), (0, 0.13, 0), rust, bevel=0.05)
    a.box((5.7, 0.06, 5.7), (0, 0.29, 0), iron, bevel=0.02)
    a.box((6.2, 0.26, 6.2), (0, h + 0.17, 0), rust, bevel=0.05)
    for x in (-half, half):
        for z in (-half, half):
            a.box((0.36, h, 0.09), (x, h / 2, z), iron, bevel=0.02)
            a.box((0.09, h, 0.36), (x, h / 2, z), iron, bevel=0.02)
            for y in (0.7, 2.6, 5.0, 7.0):
                a.ball(0.11, (x, y, z - 0.07), rust, seg=8)
    for y in (0.62, 3.8, h - 0.55):
        a.box((6.0, 0.2, 0.08), (0, y, half), iron, bevel=0.02)
        for x in (-half, half):
            a.box((0.08, 0.2, 6.0), (x, y, 0), iron, bevel=0.02)
        a.box((2.62, 0.2, 0.08), (-1.7, y, -half), iron, bevel=0.02)
    barreaux(a, -half, half, 0.3, h, half, 0.72, 0.15, iron)
    barreaux(a, -half, half, 0.3, h, -half, 0.72, 0.15, iron, "z")
    barreaux(a, -half, half, 0.3, h, half, 0.72, 0.15, iron, "z")
    barreaux(a, -half, -0.3, 0.3, h, -half, 0.72, 0.15, iron)
    a.box((0.14, h, 0.16), (-0.44, h / 2, -half), iron, bevel=0.03)
    # Paillasse, couverture en tas, seau, anneau et chaîne au fond.
    straw = a.mat("jute", (118, 98, 60))
    pad = a.cushion((2.5, 0.42, 4.2), (1.5, 0.52, 0.6), straw, puff=0.4, res=9)
    a.drape((2.6, 2.4), (1.4, 0.95, 1.2), a.mat("laine", (92, 44, 40)), [pad], res=30, frames=40, rot=24, ground=False)
    a.lathe([(0.0, 0.3), (0.36, 0.3), (0.46, 1.2), (0.5, 1.22), (0.46, 1.24), (0.42, 1.18), (0.33, 0.38), (0, 0.38)], (-1.9, 0, 1.9), rust, seg=18, caps=False)
    for i in range(9):
        a.tube([(-0.35 + 0.045 * math.cos(k * 1.05), 4.4 - i * 0.2 + 0.13 * math.sin(k * 1.05), half - 0.16) if i % 2 else (-0.35, 4.4 - i * 0.2 + 0.13 * math.sin(k * 1.05), half - 0.16 + 0.05 * math.cos(k * 1.05)) for k in range(6)], 0.045, iron, 5, closed=True)


@meuble("CagePorte")
def cage_porte(a):
    """Porte de la cage : cadre, barreaux, serrure à boîtier et gros cadenas."""
    iron, rust, brass = a.mat("fonte", (62, 60, 58)), a.mat("rouille", ROUILLE), a.mat("laiton", (138, 108, 60))
    h, z = 7.6, -3.0
    for x in (-0.25, 2.75):
        a.box((0.22, h - 0.45, 0.2), (x, h / 2, z), rust, bevel=0.04)
    for y in (0.6, 3.6, h - 0.6):
        a.box((2.9, 0.2, 0.16), (1.25, y, z), rust, bevel=0.04)
    barreaux(a, -0.25, 2.75, 0.6, h - 0.6, z, 0.6, 0.14, iron)
    a.box((0.75, 1.0, 0.24), (2.3, 3.6, z - 0.04), iron, bevel=0.05)
    a.cyl(0.05, 0.22, (2.3, 3.75, z - 0.18), brass, axis="z", seg=12)
    a.box((0.06, 0.2, 0.03), (2.3, 3.68, z - 0.2), a.mat("fonte", (12, 12, 12)), bevel=0)
    a.box((0.46, 0.44, 0.22), (2.42, 2.72, z - 0.26), brass, bevel=0.06)
    a.tube([(2.27, 2.9, z - 0.26), (2.27, 3.12, z - 0.26), (2.42, 3.24, z - 0.26), (2.57, 3.12, z - 0.26), (2.57, 2.9, z - 0.26)], 0.08, iron, 8, 3)
    for y in (1.3, 6.3):
        a.cyl(0.6, 0.2, (-0.36, y, z), iron, seg=10)
        a.box((0.9, 0.24, 0.06), (0.12, y, z - 0.12), iron, bevel=0.02)


# -------------------------------------------------------------------------- réfectoire, église


def plateau(a, w, d, y, thick, mat, boards, along="x", gap=0.025, z0=0.0):
    """Dessus en planches jointives un peu inégales."""
    for i in range(boards):
        step = d / boards
        z = z0 - d / 2 + (i + 0.5) * step
        a.box((w - a.rand(0, 0.06), thick, step - gap), (a.rand(-0.02, 0.02), y + a.rand(-0.012, 0.012), z), mat, rot=(a.rand(-0.4, 0.4), 0, 0), bevel=0.035)


def refectoire(a, length):
    top, dark = a.mat("bois", (112, 80, 52), along="x"), a.mat("bois", (78, 54, 36))
    plateau(a, length, 4.0, 2.86, 0.24, top, 6)
    for z in (-1.75, 1.75):
        a.box((length - 1.0, 0.42, 0.14), (0, 2.52, z), dark, bevel=0.03)
    legs = (-length / 2 + 0.75, 0, length / 2 - 0.75) if length > 12 else (-length / 2 + 0.75, length / 2 - 0.75)
    for x in legs:
        a.box((0.42, 0.3, 3.5), (x, 0.15, 0), dark, bevel=0.06)
        a.box((0.36, 0.3, 3.3), (x, 2.56, 0), dark, bevel=0.05)
        for z in (-0.85, 0.85):
            a.lathe([(0.2, 0.3), (0.24, 0.42), (0.17, 0.6), (0.2, 1.2), (0.26, 1.55), (0.18, 1.8), (0.22, 2.3), (0.2, 2.45)], (x, 0, z), dark, seg=12)
    a.box((length - 1.7, 0.3, 0.3), (0, 0.55, 0), dark, bevel=0.06)
    for z in (-2.9, 2.9):
        plateau(a, length, 1.2, 1.72, 0.2, top, 2, z0=z)
        for x in (-length / 2 + 0.8, 0, length / 2 - 0.8) if length > 12 else (-length / 2 + 0.8, length / 2 - 0.8):
            a.box((0.22, 1.64, 0.95), (x, 0.82, z), dark, bevel=0.05, taper=(1, 0.8))
        a.box((length - 1.5, 0.26, 0.12), (0, 1.0, z), dark, bevel=0.03)


@meuble("Refectoire16", tex=1024)
def refectoire16(a):
    refectoire(a, 16)


@meuble("Refectoire10")
def refectoire10(a):
    refectoire(a, 10)


@meuble("Couverts", tex=512)
def couverts(a):
    """Plateau-repas abandonné : assiette creuse, gobelet renversé, cuillère, croûton."""
    tin, enamel = a.mat("inox", (140, 142, 142)), a.mat("email", EMAIL)
    a.box((1.5, 0.05, 1.0), (0, 0.03, 0), tin, bevel=0.02)
    for x, z, sx, sz in ((0, -0.49, 1.5, 0.05), (0, 0.49, 1.5, 0.05), (-0.74, 0, 0.05, 1.0), (0.74, 0, 0.05, 1.0)):
        a.box((sx, 0.1, sz), (x, 0.08, z), tin, bevel=0.02)
    a.lathe([(0, 0.06), (0.18, 0.06), (0.22, 0.09), (0.34, 0.2), (0.38, 0.21), (0.34, 0.18), (0.2, 0.1), (0, 0.1)], (-0.25, 0, 0), enamel, seg=20, caps=False)
    a.lathe([(0, 0), (0.13, 0), (0.15, 0.4), (0.16, 0.4), (0.14, 0.38), (0.12, 0.03), (0, 0.03)], (0.45, 0.22, 0.12), enamel, rot=(80, 0, 20), seg=14, caps=False)
    a.ball((0.16, 0.05, 0.24), (0.32, 0.1, -0.3), tin, seg=10)
    a.tube([(0.36, 0.09, -0.2), (0.42, 0.13, 0.0), (0.46, 0.09, 0.2)], 0.035, tin, 6, 2)
    bread = a.ball((0.34, 0.2, 0.24), (-0.28, 0.2, 0.03), a.mat("terrecuite", (120, 84, 48)), seg=10)
    a.wobble(bread, 0.05, 4)


@meuble("BancEglise")
def banc_eglise(a):
    """Banc de chapelle à joues découpées, dossier incliné et tasseau (longueur 8)."""
    wood, dark = a.mat("bois", (98, 68, 44), along="x"), a.mat("bois", SOMBRE)
    cheek = [(-0.62, 0.0), (0.72, 0.0), (0.72, 0.25), (0.62, 0.5), (0.66, 1.7), (0.86, 3.2), (0.8, 3.45), (0.62, 3.5), (0.5, 3.3), (0.36, 2.2), (0.2, 1.95), (-0.45, 1.9), (-0.62, 1.7), (-0.5, 0.6), (-0.62, 0.25)]
    for x in (-3.82, 0.0, 3.82):
        a.prism([(-p[0], p[1]) for p in cheek], 0.24, (x, 0, 0), dark, rot=(0, 90, 0), bevel=0.05)
    plateau(a, 7.7, 1.15, 1.78, 0.16, wood, 2, z0=-0.02)
    for y, t in ((2.35, 0.0), (2.85, 0.0), (3.25, 0.0)):
        a.box((7.7, 0.42, 0.1), (0, y, 0.5 + (y - 2.2) * 0.17 + t), wood, rot=(9, 0, 0), bevel=0.03)
    a.box((7.9, 0.16, 0.34), (0, 3.52, 0.74), dark, bevel=0.05)
    a.box((7.4, 0.2, 0.1), (0, 1.5, -0.5), dark, bevel=0.03)


# -------------------------------------------------------------------------- cuisine


def comptoir(a, body, top, steel):
    a.box((4.0, 0.3, 2.1), (0, 0.15, 0.1), a.mat("fonte", (34, 34, 34)), bevel=0.02)
    a.box((4.0, 2.6, 2.36), (0, 1.58, 0), body, bevel=0.02)
    for x in (-1.0, 1.0):
        a.box((1.84, 1.62, 0.1), (x, 1.2, -1.2), body, bevel=0.04)
        if not steel:
            a.box((1.36, 1.14, 0.05), (x, 1.2, -1.27), body, bevel=0.03)
        a.box((1.84, 0.56, 0.1), (x, 2.42, -1.2), body, bevel=0.04)
        brass = a.mat("acier" if steel else "laiton", METAL if steel else LAITON)
        a.tube([(x - 0.28, 2.44, -1.24), (x - 0.28, 2.44, -1.36), (x + 0.28, 2.44, -1.36), (x + 0.28, 2.44, -1.24)], 0.06, brass, 8, 2)
        k = -0.7 if x > 0 else 0.7
        a.tube([(x + k, 1.5, -1.24), (x + k, 1.5, -1.36), (x + k, 1.95, -1.36), (x + k, 1.95, -1.24)], 0.06, brass, 8, 2)
    a.box((4.0, 0.18, 2.72), (0, 3.01, 0), top, bevel=0.04)


@meuble("ComptoirBois")
def comptoir_bois(a):
    comptoir(a, a.mat("bois", (104, 74, 50)), a.mat("inox", (142, 144, 144)), False)


@meuble("ComptoirInox")
def comptoir_inox(a):
    comptoir(a, a.mat("inox", (136, 138, 138)), a.mat("inox", (150, 152, 152)), True)
    steel = a.mat("inox", (150, 152, 152))
    a.box((4.0, 0.5, 0.08), (0, 3.3, 1.3), steel, bevel=0.02)


@meuble("Cuisiniere", tris=14000)
def cuisiniere(a):
    """Fourneau de collectivité en fonte émaillée : four, foyer, plaques, barre, marmite."""
    iron, enamel = a.mat("fonte", (48, 46, 44)), a.mat("email", (70, 84, 76))
    steel, copper = a.mat("acier", METAL), a.mat("laiton", (150, 84, 52))
    a.box((4.9, 2.5, 2.4), (0, 1.55, 0), enamel, bevel=0.08)
    a.box((5.0, 0.2, 2.62), (0, 2.92, 0), iron, bevel=0.05)
    for x in (-2.2, 2.2):
        for z in (-0.95, 0.95):
            a.lathe([(0.12, 0), (0.18, 0.05), (0.12, 0.16), (0.2, 0.36)], (x, 0, z), iron, seg=10)
    for x, w in ((-1.55, 1.5), (0.75, 2.6)):
        a.box((w, 1.4, 0.12), (x, 1.45, -1.23), iron, bevel=0.05)
        a.box((w - 0.4, 1.0, 0.06), (x, 1.45, -1.31), iron, bevel=0.04)
        a.tube([(x - w * 0.3, 2.0, -1.3), (x - w * 0.3, 2.0, -1.46), (x + w * 0.3, 2.0, -1.46), (x + w * 0.3, 2.0, -1.3)], 0.09, steel, 8, 2)
        for y in (1.0, 1.9):
            a.cyl(0.24, 0.12, (x - w / 2 - 0.02, y, -1.25), steel, seg=8)
    a.box((1.3, 0.34, 0.1), (-1.55, 0.52, -1.22), iron, bevel=0.04)
    a.tube([(-2.35, 2.62, -1.2), (-2.35, 2.62, -1.56), (2.35, 2.62, -1.56), (2.35, 2.62, -1.2)], 0.12, steel, 10, 1)
    for x, z, r in ((-1.45, -0.45, 0.62), (-1.45, 0.75, 0.42), (0.3, 0.1, 0.62), (1.7, -0.35, 0.52)):
        for k in (1.0, 0.66, 0.34):
            a.cyl(0.05, 2 * r * k, (x, 3.03 + (1 - k) * 0.02, z), iron, seg=20, bevel=0.015)
    # Marmite cabossée et son couvercle de travers, poêle, louche.
    pot = a.lathe([(0, 0), (0.8, 0), (0.88, 0.1), (0.88, 1.45), (0.95, 1.5), (0.88, 1.55), (0.82, 1.5), (0.82, 0.2), (0, 0.2)], (-1.0, 3.06, 0), steel, seg=26, caps=False)
    a.wobble(pot, 0.025, 1.4, 4)
    a.lathe([(0.98, 0), (0.95, 0.06), (0.5, 0.2), (0.12, 0.24), (0.1, 0.36), (0.16, 0.42), (0, 0.46)], (-0.85, 4.62, 0.1), steel, rot=(7, 0, -6), seg=26)
    for s in (-1, 1):
        a.tube([(-1.0 + s * 0.86, 4.1, -0.25), (-1.0 + s * 1.1, 4.12, -0.2), (-1.0 + s * 1.1, 4.12, 0.2), (-1.0 + s * 0.86, 4.1, 0.25)], 0.09, iron, 8, 2)
    a.lathe([(0, 0), (0.6, 0), (0.74, 0.2), (0.7, 0.2), (0.57, 0.05), (0, 0.05)], (1.35, 3.08, 0.1), copper, seg=24, caps=False)
    a.tube([(2.02, 3.25, 0.1), (2.5, 3.36, 0.2), (3.0, 3.38, 0.32)], 0.1, iron, 8, 2)
    # Tuyau qui monte vers la hotte.
    a.cyl(5.6, 0.6, (1.7, 5.85, 0.85), iron, seg=16)
    for y in (3.4, 5.8, 8.2):
        a.cyl(0.14, 0.7, (1.7, y, 0.85), iron, seg=16)


@meuble("Hotte", tex=512)
def hotte(a):
    steel = a.mat("inox", (126, 126, 122), dirt=1.0)
    a.box((5.6, 1.0, 2.8), (0, 0.72, 0), steel, taper=(0.62, 0.6), bevel=0.03)
    a.box((5.7, 0.26, 2.9), (0, 0.13, 0), steel, bevel=0.03)
    a.box((2.2, 1.4, 1.2), (0, 1.9, 0), steel, bevel=0.03)
    for x in (-2.0, -1.0, 0, 1.0, 2.0):
        a.ball(0.08, (x, 0.13, -1.46), steel, seg=8)


@meuble("CaisseBois")
def caisse_bois(a):
    """Caisse en planches clouées, marque au pochoir effacée (cube de 1)."""
    wood, pale = a.mat("planche", (132, 104, 70)), a.mat("planche", (112, 86, 58))
    s = 2.4
    a.box((s - 0.24, s - 0.12, s - 0.24), (0, s / 2, 0), a.mat("fonte", (22, 18, 14)), bevel=0)
    n = 5
    for i in range(n):
        y = 0.1 + (i + 0.5) * (s - 0.2) / n
        h = (s - 0.2) / n - 0.05
        for z in (-1, 1):
            a.box((s - 0.1, h, 0.1), (a.rand(-0.02, 0.02), y, z * (s / 2 - 0.12)), wood, rot=(0, 0, a.rand(-0.6, 0.6)), bevel=0.025)
            a.box((0.1, h, s - 0.24), (z * (s / 2 - 0.12), y, 0), wood, rot=(a.rand(-0.6, 0.6), 0, 0), bevel=0.025)
    for i in range(n):
        z = (i + 0.5) * s / n - s / 2
        a.box((s, 0.1, s / n - 0.05), (a.rand(-0.03, 0.03), s - 0.05, z), wood, bevel=0.025)
    nail = a.mat("oxyde", ROUILLE)
    for x in (-1, 1):
        for z in (-1, 1):
            a.box((0.3, s - 0.02, 0.08), (x * (s / 2 - 0.17), s / 2, z * (s / 2 - 0.03)), pale, bevel=0.03)
            a.box((0.08, s - 0.02, 0.3), (x * (s / 2 - 0.03), s / 2, z * (s / 2 - 0.17)), pale, bevel=0.03)
            for y in (0.35, 1.2, 2.05):
                a.ball(0.07, (x * (s / 2 - 0.17), y, z * (s / 2 + 0.015)), nail, seg=6)
    for z in (-1, 1):
        a.box((2.75, 0.24, 0.07), (0, s / 2, z * (s / 2 - 0.04)), pale, rot=(0, 0, 41), bevel=0.03)


@meuble("CaisseProvisions", tris=14000)
def caisse_provisions(a):
    """Caisse ouverte pleine de provisions : pains, jambon ficelé, bocaux, conserves, paille."""
    wood = a.mat("planche", (140, 110, 76))
    straw, crust = a.mat("jute", (150, 126, 74)), a.mat("terrecuite", (150, 100, 54))
    w, h, d = 3.0, 1.6, 2.2
    for i in range(3):
        y = 0.12 + (i + 0.5) * (h - 0.12) / 3
        for z in (-1, 1):
            a.box((w, 0.44, 0.1), (0, y, z * (d / 2 - 0.06)), wood, rot=(0, 0, a.rand(-0.6, 0.6)), bevel=0.03)
        for x in (-1, 1):
            a.box((0.1, 0.44, d - 0.2), (x * (w / 2 - 0.06), y, 0), wood, bevel=0.03)
    for x in (-1, 1):
        for z in (-1, 1):
            a.box((0.24, h + 0.05, 0.24), (x * (w / 2 - 0.2), h / 2, z * (d / 2 - 0.2)), wood, bevel=0.03)
    bed = a.cushion((w - 0.2, 0.7, d - 0.2), (0, 1.05, 0), straw, puff=0.15, res=16, seed=2)
    a.wobble(bed, 0.12, 3.5, 2)
    for x, z, r in ((-1.0, -0.35, 12), (-0.35, -0.45, -14), (-0.75, 0.35, 70)):
        loaf = a.ball((1.25, 0.6, 0.6), (x, 1.62, z), crust, rot=(0, r, 4), seg=18)
        a.wobble(loaf, 0.04, 2.6, x)
    ham = a.lathe([(0, 0), (0.3, 0.05), (0.5, 0.4), (0.48, 0.8), (0.26, 1.2), (0.12, 1.4), (0.13, 1.6), (0, 1.66)], (0.35, 1.85, 0.25), a.mat("chair", (132, 60, 44)), rot=(78, 40, 0), seg=18)
    a.wobble(ham, 0.05, 1.6)
    label = a.mat("papier", (182, 160, 116))
    tin = a.mat("inox", (146, 146, 142))
    for x, z, rx in ((0.95, -0.5, 0), (1.12, 0.12, 0), (0.55, -0.62, 82)):
        a.cyl(0.7, 0.52, (x, 1.75, z), tin, rot=(rx, 20, 0), seg=20)
        a.cyl(0.46, 0.535, (x, 1.75, z), label, rot=(rx, 20, 0), seg=20, bevel=0)


@meuble("Carcasse", tris=7000)
def carcasse(a):
    """Demi-carcasse pendue à son crochet : côtes, gras, os du jarret (haut à 3,9 + crochet)."""
    meat, fat, steel = a.mat("chair", (122, 40, 36)), a.mat("cire", (196, 170, 140)), a.mat("acier", METAL)

    def shape(u, v):
        t = u
        w = 0.3 + 0.62 * math.sin(min(1, t * 1.25) * math.pi * 0.62) ** 1.2 - 0.28 * max(0, t - 0.72) * 3
        w = max(0.12, w)
        ang = v * 2 * math.pi
        rib = 0.045 * math.cos(t * 58) * max(0, math.sin(ang)) * (1 if 0.35 < t < 0.8 else 0.2)
        return (math.cos(ang) * w * 0.78, 3.9 - t * 3.7, math.sin(ang) * (w * 0.5 + rib) - 0.05 * math.sin(t * 6))

    body = a.surface(shape, 46, 22, meat)
    a.wobble(body, 0.05, 1.7)
    back = a.surface(lambda u, v: tuple(c * k + o for c, k, o in zip(shape(0.12 + u * 0.8, 0.55 + v * 0.4), (1.03, 1, 1.06), (0, 0, 0))), 24, 10, fat, 0.03)
    a.wobble(back, 0.05, 1.7)
    bone = a.mat("cire", (206, 192, 162))
    a.tube([(0, 3.5, 0), (0.04, 3.95, 0), (0, 4.15, 0)], 0.2, bone, 10, 2, dia2=0.26)
    a.tube([(0, 6.0, 0), (0, 4.7, 0), (0.1, 4.2, 0.16), (0.0, 3.9, 0.22), (-0.12, 4.05, 0.05)], 0.09, steel, 8, 3)
    a.tube([(0, 5.9, 0), (0.12, 6.1, 0), (0, 6.3, 0), (-0.12, 6.1, 0), (-0.02, 5.95, 0)], 0.07, steel, 8, 2)


# -------------------------------------------------------------------------- étagères garnies


def rayonnage(a, wood):
    """Travée de 4 × 7,2 × 2 : tablettes à 0,4 / 2,4 / 4,4 / 6,4. Renvoie les hauteurs."""
    if wood:
        oak, dark = a.mat("bois", (98, 70, 46), along="x"), a.mat("bois", SOMBRE)
        for x in (-1.92, 1.92):
            a.box((0.16, 7.2, 1.95), (x, 3.6, 0), dark, bevel=0.03)
            a.box((0.24, 7.0, 0.1), (x, 3.5, -0.98), dark, bevel=0.035)
        a.box((3.9, 7.0, 0.08), (0, 3.6, 0.94), dark, bevel=0)
        for y in (0.4, 2.4, 4.4, 6.4):
            a.box((3.72, 0.15, 1.9), (0, y, 0), oak, bevel=0.03)
            a.box((3.72, 0.2, 0.08), (0, y - 0.02, -0.97), dark, bevel=0.03)
        a.box((4.0, 0.3, 2.06), (0, 7.2, 0), dark, bevel=0.06)
        a.box((3.9, 0.34, 1.9), (0, 0.17, 0), dark, bevel=0.03)
    else:
        steel, iron = a.mat("tole", (104, 112, 106)), a.mat("fonte", (62, 64, 64))
        for x in (-1.92, 1.92):
            for z in (-0.92, 0.92):
                a.box((0.16, 7.2, 0.05), (x, 3.6, z), iron, bevel=0.012)
                a.box((0.05, 7.2, 0.16), (x + (0.06 if x > 0 else -0.06), 3.6, z - math.copysign(0.05, z)), iron, bevel=0.012)
        for y in (0.4, 2.4, 4.4, 6.4):
            a.box((3.9, 0.06, 1.9), (0, y + 0.04, 0), steel, bevel=0.02)
            for z in (-0.93, 0.93):
                a.box((3.9, 0.2, 0.05), (0, y - 0.03, z), steel, bevel=0.015)
        for s in (-1, 1):
            a.tube([(-1.9 * s, 0.6, 0.96), (1.9 * s, 6.3, 0.96)], 0.06, iron, 6)
    return (0.48, 2.48, 4.48, 6.48)


TRANCHES = ((92, 44, 40), (58, 70, 92), (62, 80, 54), (120, 92, 56), (46, 38, 34), (104, 82, 60))


@meuble("RayonLivres", tris=16000, seed=7)
def rayon_livres(a):
    levels = rayonnage(a, True)
    pages = a.mat("papier", (186, 170, 134))
    gilt = a.mat("laiton", (150, 118, 58))
    for y in levels[:3]:
        x = -1.78
        while x < 1.62:
            if a.rng.random() < 0.09:
                x += a.rand(0.25, 0.6)
                continue
            w, h, d = a.rand(0.13, 0.3), a.rand(1.0, 1.55), a.rand(1.0, 1.3)
            if x + w > 1.8:
                break
            lean = a.rand(8, 16) if a.rng.random() < 0.07 else a.rand(-0.8, 0.8)
            base = a.place((x + w / 2 + (0.12 if lean > 5 else 0), y, a.rand(-0.12, 0.1)), (0, a.rand(-2, 2), -lean))
            cover = a.mat("relie", a.rng.choice(TRANCHES))
            a.box((w, h, d), (0, h / 2, 0), cover, bevel=0.025, seg=1, base=base)
            a.box((w * 0.72, 0.02, d * 0.94), (0, h + 0.002, 0.02), pages, bevel=0, base=base)
            if a.rng.random() < 0.6:
                for k in (0.16, 0.8):
                    a.box((w + 0.012, 0.035, 0.03), (0, h * k, -d / 2), gilt, bevel=0, base=base)
            x += w + 0.012 + (0.28 if lean > 5 else 0)
    # Dessus : une pile couchée et un livre ouvert.
    y = levels[3]
    for i in range(4):
        a.box((1.35 - i * 0.05, 0.17, 1.0), (-0.9 + a.rand(-0.05, 0.05), y + 0.09 + i * 0.18, 0), a.mat("relie", TRANCHES[i]), rot=(0, a.rand(-12, 12), 0), bevel=0.025, seg=1)


@meuble("RayonBocaux", tris=16000, seed=3)
def rayon_bocaux(a):
    levels = rayonnage(a, False)
    lid = a.mat("oxyde", (120, 84, 54))
    fills = [a.mat("faience", c, rough=0.12, dirt=0.9) for c in ((96, 74, 36), (74, 84, 44), (108, 48, 30), (128, 112, 74), (48, 42, 34))]
    label = a.mat("papier", PAPIER)
    for y in levels:
        x = -1.6
        while x < 1.65:
            if a.rng.random() < 0.8:
                r, h = a.rand(0.22, 0.31), a.rand(0.7, 1.15)
                for z in (0.4, -0.35) if a.rng.random() < 0.6 else (a.rand(-0.4, 0.3),):
                    a.lathe([(0, 0), (r * 0.92, 0), (r, 0.06), (r, h * 0.78), (r * 0.72, h * 0.9), (r * 0.72, h)], (x, y, z), a.rng.choice(fills), seg=12)
                    a.cyl(0.12, r * 1.62, (x, y + h + 0.03, z), lid, seg=12, bevel=0.02)
                    if z < 0 and a.rng.random() < 0.7:
                        a.box((r * 1.1, h * 0.32, 0.02), (x, y + h * 0.42, z - r - 0.003), label, bevel=0)
            x += a.rand(0.58, 0.8)


@meuble("RayonClasseurs", tris=14000, seed=9)
def rayon_classeurs(a):
    levels = rayonnage(a, False)
    label = a.mat("papier", PAPIER)
    steel = a.mat("acier", METAL)
    covers = [a.mat("carton", c) for c in ((96, 52, 42), (66, 74, 88), (112, 92, 62), (60, 58, 52))]
    for y in levels[:3]:
        x = -1.78
        while x < 1.5:
            if a.rng.random() < 0.12:
                x += a.rand(0.4, 0.8)
                continue
            w = a.rand(0.28, 0.42)
            base = a.place((x + w / 2, y, a.rand(-0.1, 0.1)), (0, 0, a.rand(-1, 1)))
            a.box((w, 1.4, 1.35), (0, 0.7, 0), a.rng.choice(covers), bevel=0.025, seg=1, base=base)
            a.box((w * 0.7, 0.5, 0.01), (0, 0.95, -0.683), label, bevel=0, base=base)
            a.lathe([(0.05, 0), (0.05, 0.02)], (0, 0.3, -0.69), steel, rot=(90, 0, 0), seg=8, base=base)
            x += w + 0.02
    for x, w in ((-1.0, 1.4), (0.75, 1.6)):
        a.box((w, 0.9, 1.5), (x, levels[3] + 0.45, 0), a.mat("carton", (140, 112, 76)), rot=(0, a.rand(-5, 5), 0), bevel=0.03)
        a.box((w + 0.06, 0.2, 1.56), (x, levels[3] + 0.88, 0), a.mat("carton", (126, 100, 68)), rot=(0, a.rand(-5, 5), 0), bevel=0.03)


@meuble("RayonCaisses", tris=14000, seed=11)
def rayon_caisses(a):
    levels = rayonnage(a, False)
    card, wood = a.mat("carton", (142, 112, 74)), a.mat("planche", (128, 100, 68))
    tin, rope = a.mat("oxyde", (120, 96, 72)), a.mat("jute", (150, 128, 88))
    for i, y in enumerate(levels):
        x = -1.75
        while x < 1.2:
            w = a.rand(0.8, 1.45)
            if x + w > 1.85:
                break
            h, d, kind = a.rand(0.7, 1.5), a.rand(1.2, 1.7), a.rng.random()
            base = a.place((x + w / 2, y, 0), (0, a.rand(-5, 5), 0))
            if kind < 0.45:
                box = a.box((w, h, d), (0, h / 2, 0), card, bevel=0.03, base=base)
                a.wobble(box, 0.03, 1.2, i)
                a.box((0.16, 0.012, d), (0, h + 0.004, 0), a.mat("carton", (164, 140, 98)), bevel=0, base=base)
                a.box((w * 0.4, 0.26, 0.012), (0, h * 0.55, -d / 2 - 0.01), a.mat("papier", PAPIER), bevel=0, base=base)
            elif kind < 0.8:
                for k in range(3):
                    a.box((w, h / 3 - 0.04, d), (0, (k + 0.5) * h / 3, 0), wood, bevel=0.03, base=base)
                for s in (-1, 1):
                    a.box((0.14, h, 0.05), (s * (w / 2 - 0.12), h / 2, -d / 2 - 0.02), wood, bevel=0.02, base=base)
                a.tube([(-0.2, h * 0.62, -d / 2 - 0.02), (-0.16, h * 0.5, -d / 2 - 0.1), (0.16, h * 0.5, -d / 2 - 0.1), (0.2, h * 0.62, -d / 2 - 0.02)], 0.06, rope, 6, 2, base=base)
            else:
                r = min(w, 0.95) / 2
                a.lathe([(0, 0), (r, 0), (r + 0.03, 0.05), (r, 0.1), (r, h * 0.8), (r + 0.03, h * 0.84), (r * 0.9, h * 0.9), (0, h * 0.92)], (0, 0, 0), tin, seg=18, base=base)
            x += w + a.rand(0.06, 0.35)


# -------------------------------------------------------------------------- sanitaires


@meuble("Lavabo")
def lavabo(a):
    """Lavabo sur colonne en faïence ébréchée, robinets en laiton, miroir piqué au mur."""
    china = a.mat("faience", (186, 188, 178))
    brass, dark = a.mat("laiton", (140, 116, 74)), a.mat("fonte", (28, 28, 28))
    a.lathe([(0.52, 0), (0.55, 0.08), (0.42, 0.3), (0.3, 0.7), (0.28, 1.8), (0.4, 2.5), (0.46, 2.7)], (0, 0, 0.12), china, seg=20)

    def bowl(u, v):
        ang = v * 2 * math.pi
        prof = [(0.35, 2.55), (0.75, 2.75), (0.98, 3.1), (1.02, 3.32), (0.98, 3.36), (0.86, 3.34), (0.72, 3.0), (0.4, 2.82), (0.02, 2.8)]
        k = u * (len(prof) - 1)
        i = min(int(k), len(prof) - 2)
        f = k - i
        r, y = (prof[i][j] + (prof[i + 1][j] - prof[i][j]) * f for j in (0, 1))
        c, s = math.cos(ang), math.sin(ang)
        q = (abs(c) ** 3.2 + abs(s) ** 3.2) ** (-1 / 3.2)
        return (c * q * r * 1.02, y, s * q * r * 0.76 - 0.2)

    a.surface(bowl, 24, 36, china)
    a.box((2.04, 0.55, 0.2), (0, 3.45, 0.52), china, bevel=0.07)
    for x in (-0.5, 0.5):
        a.lathe([(0.1, 0), (0.06, 0.05), (0.06, 0.2), (0.09, 0.24), (0, 0.27)], (x, 3.34, 0.36), brass, seg=10)
        a.box((0.36, 0.07, 0.07), (x, 3.58, 0.36), brass, bevel=0.025)
        a.box((0.07, 0.07, 0.36), (x, 3.58, 0.36), brass, bevel=0.025)
    a.tube([(0, 3.34, 0.4), (0, 3.7, 0.38), (0, 3.78, 0.15), (0, 3.62, -0.08)], 0.12, brass, 10, 3)
    a.cyl(0.04, 0.2, (0, 2.83, -0.2), dark, seg=12, bevel=0)
    a.tube([(0.2, 2.6, 0.3), (0.2, 1.4, 0.34), (0.2, 1.1, 0.5), (0.2, 1.1, 0.62)], 0.13, a.mat("oxyde", ROUILLE), 8, 2)
    # Miroir : glace ternie (lisse, sombre) dans un cadre de métal, tablette de verre.
    a.box((1.72, 2.12, 0.04), (0, 5.4, 0.52), a.mat("inox", (96, 104, 104), rough=0.1, bump=0.02, wear=0), bevel=0)
    frame = a.mat("oxyde", (104, 92, 76))
    for x in (-0.9, 0.9):
        a.box((0.1, 2.3, 0.1), (x, 5.4, 0.5), frame, bevel=0.03)
    for y in (4.3, 6.5):
        a.box((1.9, 0.1, 0.1), (0, y, 0.5), frame, bevel=0.03)


@meuble("CuvetteWC")
def cuvette(a):
    """Cuvette ancienne, abattant en bois, réservoir haut et sa chaîne."""
    china, wood = a.mat("faience", (184, 184, 172)), a.mat("bois", (92, 62, 42))
    iron, brass = a.mat("fonte", (60, 58, 56)), a.mat("laiton", (140, 116, 74))
    a.lathe([(0.55, 0), (0.58, 0.1), (0.4, 0.35), (0.36, 0.7), (0.62, 1.15), (0.72, 1.32), (0.7, 1.36), (0.52, 1.3), (0.36, 0.9), (0.1, 0.7), (0, 0.7)], (0, 0, 0.95), china, seg=24, caps=False)
    a.box((0.7, 0.9, 0.9), (0, 0.55, 1.65), china, bevel=0.16)
    seat = [(0.74 * math.cos(t) * (1 if math.sin(t) < 0 else 0.92), 0.86 * math.sin(t)) for t in [k * math.pi / 12 for k in range(24)]]
    a.tube([(x, 1.43, 0.95 + z) for x, z in seat], 0.26, wood, 8, closed=True)
    a.box((1.42, 0.09, 1.6), (0, 2.15, 1.72), wood, rot=(-80, 0, 0), bevel=0.04)
    a.box((1.7, 1.2, 0.75), (0, 5.7, 2.1), iron, bevel=0.1)
    a.box((1.8, 0.14, 0.85), (0, 6.36, 2.1), iron, bevel=0.05)
    a.tube([(0, 5.1, 2.2), (0, 2.6, 2.25), (0, 1.0, 2.1), (0, 0.9, 1.8)], 0.2, a.mat("oxyde", ROUILLE), 10, 3)
    a.tube([(0.75, 6.2, 1.9), (1.05, 6.25, 1.7), (1.1, 6.15, 1.65)], 0.07, iron, 6, 1)
    a.tube([(1.1, 6.15, 1.65), (1.1, 3.8, 1.66)], 0.035, brass, 5)
    a.lathe([(0.05, 0), (0.1, 0.1), (0.09, 0.34), (0.05, 0.4)], (1.1, 3.42, 1.66), china, seg=10)


@meuble("CloisonWC", tex=1024)
def cloison_wc(a):
    """Cloison de cabinet en bois peint écaillé (5 de profond), poteau et pied réglable."""
    paint, iron = a.mat("tole", (150, 158, 146)), a.mat("fonte", (62, 60, 58))
    a.box((0.14, 5.9, 4.9), (0, 3.75, 0), paint, bevel=0.03)
    a.box((0.3, 6.5, 0.3), (0, 3.55, -2.42), paint, bevel=0.04)
    a.box((0.22, 0.2, 5.0), (0, 6.72, 0), paint, bevel=0.03)
    for z in (-2.42, 2.2):
        a.cyl(0.8, 0.16, (0, 0.4, z), iron, seg=10)
        a.cyl(0.08, 0.4, (0, 0.04, z), iron, seg=12)


@meuble("PorteWC", tex=512)
def porte_wc(a):
    """Porte de cabinet à lames, charnière à gauche (origine au milieu)."""
    paint, iron = a.mat("ecaille", (82, 92, 96), bump=0.35), a.mat("fonte", (62, 60, 58))
    for i in range(5):
        a.box((0.56, 5.6, 0.1), (-1.15 + i * 0.575, 2.8, 0), paint, bevel=0.025)
    for y in (0.7, 2.8, 4.9):
        a.box((2.8, 0.36, 0.08), (0, y, 0.08), paint, bevel=0.025)
    a.box((0.5, 0.16, 0.12), (1.1, 3.0, -0.1), iron, bevel=0.03)
    a.cyl(0.06, 0.3, (1.1, 3.0, -0.07), iron, axis="z", seg=14)
    for y in (0.7, 4.9):
        a.box((0.9, 0.16, 0.05), (-1.0, y, -0.07), iron, bevel=0.015)


@meuble("Douche", tex=512)
def douche(a):
    """Colonne de douche rouillée : tuyau, pomme en arrosoir, robinet à croisillon, collier."""
    pipe, brass = a.mat("oxyde", (120, 84, 60)), a.mat("laiton", (134, 112, 74))
    a.tube([(0, 2.7, -0.18), (0, 7.3, -0.18), (0, 7.75, -0.35), (0, 7.8, -0.75), (0, 7.62, -1.05)], 0.16, pipe, 10, 3)
    a.lathe([(0.42, 0), (0.44, 0.05), (0.38, 0.12), (0.12, 0.3), (0.1, 0.42)], (0, 7.3, -1.08), brass, rot=(-10, 0, 0), seg=20)
    for y in (3.4, 5.4, 7.0):
        a.box((0.34, 0.14, 0.2), (0, y, -0.1), pipe, bevel=0.03)
    for x in (-0.38, 0.38):
        a.tube([(0, 3.9, -0.18), (x, 3.9, -0.18)], 0.13, brass, 8)
        a.cyl(0.24, 0.17, (x, 3.9, -0.32), brass, axis="z", seg=10)
        a.box((0.4, 0.08, 0.08), (x, 3.9, -0.46), brass, rot=(0, 0, 20), bevel=0.03)
        a.box((0.08, 0.4, 0.08), (x, 3.9, -0.46), brass, rot=(0, 0, 20), bevel=0.03)
    a.box((0.9, 0.1, 0.5), (0.0, 3.0, -0.35), pipe, bevel=0.03)
    a.box((0.34, 0.16, 0.24), (0.2, 3.13, -0.36), a.mat("cire", (176, 164, 128)), rot=(0, 20, 0), bevel=0.07)


@meuble("CloisonDouche", tex=1024)
def cloison_douche(a):
    """Cloison de douche carrelée (3,5 de profond), nez arrondi, carreaux manquants."""
    tile, joint = a.mat("faience", (176, 180, 168)), a.mat("beton", (104, 100, 92))
    a.box((0.2, 7.0, 3.44), (0, 3.6, -1.75), joint, bevel=0.02)
    s = 0.58
    for sx in (-1, 1):
        for i in range(12):
            for j in range(6):
                if a.rng.random() < 0.05:
                    continue
                a.box((0.05, s - 0.04, s - 0.04), (sx * 0.115, 0.4 + i * s, -0.32 - j * s + 0.0), tile, bevel=0.016, seg=1)
    a.box((0.32, 0.12, 3.5), (0, 7.12, -1.75), tile, bevel=0.05)
    a.box((0.32, 7.0, 0.12), (0, 3.6, -3.48), tile, bevel=0.05)


# -------------------------------------------------------------------------- bureaux


@meuble("Bureau", tris=14000)
def bureau(a):
    """Bureau à deux caissons, sous-main en cuir, lampe de banquier, encrier, papiers."""
    wood, dark = a.mat("bois", (104, 72, 46), along="x"), a.mat("bois", (72, 48, 32))
    brass, green = a.mat("laiton", LAITON), a.mat("cuir", (44, 60, 46))
    a.box((7.0, 0.24, 3.4), (0, 3.03, 0), wood, bevel=0.07)
    a.box((6.8, 0.12, 3.2), (0, 2.86, 0), dark, bevel=0.03)
    for x in (-2.7, 2.7):
        a.box((1.42, 2.5, 3.0), (x, 1.55, 0), dark, bevel=0.04)
        a.box((1.55, 0.3, 3.12), (x, 0.16, 0), dark, bevel=0.05)
        for k in range(3):
            a.box((1.2, 0.74, 0.1), (x, 0.74 + k * 0.82, -1.52), wood, bevel=0.035)
            a.box((0.96, 0.5, 0.05), (x, 0.74 + k * 0.82, -1.575), wood, bevel=0.02)
            a.tube([(x - 0.2, 0.8 + k * 0.82, -1.58), (x - 0.17, 0.72 + k * 0.82, -1.68), (x + 0.17, 0.72 + k * 0.82, -1.68), (x + 0.2, 0.8 + k * 0.82, -1.58)], 0.05, brass, 6, 2)
    a.box((3.9, 0.5, 0.1), (0, 2.6, -1.42), wood, bevel=0.03)
    a.box((3.9, 1.9, 0.1), (0, 1.9, 1.3), dark, bevel=0.02)
    a.box((2.8, 0.04, 1.9), (-0.2, 3.17, -0.45), green, bevel=0.015)
    paper = a.mat("papier", PAPIER)
    for i in range(6):
        a.box((0.9, 0.012, 1.2), (a.rand(-1.6, 1.2), 3.2 + i * 0.008, a.rand(-0.8, 0.5)), paper, rot=(0, a.rand(-40, 40), 0), bevel=0)
    for i in range(3):
        a.box((1.0 - i * 0.06, 0.2, 1.3), (-2.6, 3.26 + i * 0.2, 0.75), a.mat("relie", TRANCHES[i]), rot=(0, a.rand(-14, 14), 0), bevel=0.03)
    ink = a.mat("faience", (18, 20, 28))
    a.lathe([(0.2, 0), (0.2, 0.12), (0.09, 0.2), (0.1, 0.27)], (1.35, 3.16, 0.75), ink, seg=12)
    a.tube([(1.35, 3.3, 0.75), (1.55, 3.8, 0.95), (1.8, 4.2, 1.02)], 0.05, a.mat("papier", (206, 200, 184)), 5, 3, dia2=0.14)
    # Lampe de banquier (l'ampoule qui éclaire est une pièce du jeu, sous l'abat-jour).
    a.lathe([(0.4, 0), (0.42, 0.05), (0.3, 0.12), (0.08, 0.2), (0.06, 0.8), (0.1, 0.86), (0.05, 0.94), (0.05, 1.3)], (2.3, 3.15, 0.9), brass, seg=18)
    a.lathe([(0.62, 0), (0.6, 0.1), (0.42, 0.42), (0.2, 0.56), (0.1, 0.6), (0.08, 0.7), (0, 0.74), (0, 0.55), (0.38, 0.38), (0.57, 0.02)], (2.3, 4.32, 0.9), a.mat("faience", (40, 76, 52)), seg=24, caps=False)


@meuble("ClasseurMetal")
def classeur_metal(a):
    """Classeur à quatre tiroirs en tôle, celui du haut entrouvert sur ses dossiers."""
    paint, steel = a.mat("tole", (84, 96, 104)), a.mat("acier", METAL)
    paper, card = a.mat("papier", PAPIER), a.mat("carton", (150, 120, 78))
    a.box((2.0, 5.0, 2.1), (0, 2.5, 0.05), paint, bevel=0.05)
    for i in range(4):
        out = 0.55 if i == 3 else 0.0
        y, z = 0.72 + i * 1.18, -1.06 - out
        a.box((1.78, 1.08, 0.12), (0, y, z), paint, bevel=0.045)
        if out:
            a.box((1.6, 0.8, out), (0, y - 0.08, z + out / 2 + 0.04), paint, bevel=0.01)
            for k in range(7):
                a.box((1.45, 0.9, 0.03), (a.rand(-0.03, 0.03), y + 0.12 + a.rand(-0.03, 0.06), z + 0.1 + k * 0.065), card if k % 3 else paper, rot=(a.rand(-6, 10), 0, a.rand(-2, 2)), bevel=0)
        a.box((0.56, 0.26, 0.03), (0, y + 0.24, z - 0.075), steel, bevel=0.01)
        a.box((0.46, 0.17, 0.02), (0, y + 0.24, z - 0.088), paper, bevel=0)
        a.tube([(-0.3, y - 0.1, z - 0.06), (-0.26, y - 0.14, z - 0.18), (0.26, y - 0.14, z - 0.18), (0.3, y - 0.1, z - 0.06)], 0.07, steel, 8, 2)
    a.cyl(0.04, 0.16, (0.75, 4.75, -1.02), steel, axis="z", seg=12)


@meuble("Portemanteau", tris=12000)
def portemanteau(a):
    """Perroquet en bois courbé avec un vieux manteau et une écharpe."""
    wood = a.mat("bois", (74, 46, 30))
    a.lathe([(0.2, 0.25), (0.14, 0.4), (0.12, 1.2), (0.17, 1.5), (0.11, 1.7), (0.1, 5.6), (0.17, 5.9), (0.12, 6.1), (0.12, 6.5), (0.2, 6.62), (0.17, 6.8), (0, 6.92)], (0, 0, 0), wood, seg=14)
    for k in range(4):
        t = k * math.pi / 2 + math.pi / 4
        c, s = math.cos(t), math.sin(t)
        a.tube([(c * 0.1, 1.5, s * 0.1), (c * 0.55, 0.9, s * 0.55), (c * 0.8, 0.12, s * 0.8), (c * 0.98, 0.07, s * 0.98)], 0.13, wood, 8, 3)
        a.tube([(c * 0.1, 6.0, s * 0.1), (c * 0.45, 5.85, s * 0.45), (c * 0.68, 6.2, s * 0.68), (c * 0.6, 6.5, s * 0.6)], 0.1, wood, 8, 3)
        a.ball(0.16, (c * 0.6, 6.52, s * 0.6), wood, seg=8)
        a.tube([(c * 0.12, 5.4, s * 0.12), (c * 0.45, 5.35, s * 0.45), (c * 0.5, 5.6, s * 0.5)], 0.08, wood, 6, 3)
    coat = a.mat("laine", (62, 66, 74))

    def body(u, v):
        # u : du col à l'ourlet ; v : tour. Épaules pentues, plis qui s'ouvrent vers le bas.
        ang = v * 2 * math.pi
        y = 6.05 - u * 3.75
        w = 0.24 + 0.56 * min(1, u * 5.5) ** 0.7 + 0.16 * u
        d = 0.16 + 0.13 * min(1, u * 5) + 0.16 * u
        fold = 1 + 0.16 * u * math.sin(ang * 7 + 1.2) + 0.05 * math.sin(ang * 3 + u * 6)
        return (0.3 + math.cos(ang) * w * fold, y - 0.18 * max(0, abs(math.cos(ang)) - 0.5) * min(1, u * 6), -0.55 + math.sin(ang) * d * fold)

    a.surface(body, 34, 44, coat, 0.03)
    for s in (-1, 1):
        a.tube([(0.3 + s * 0.6, 5.6, -0.55), (0.3 + s * 0.86, 5.0, -0.6), (0.3 + s * 0.92, 4.0, -0.62), (0.3 + s * 0.86, 3.15, -0.7)], 0.36, coat, 12, 5, dia2=0.42)
        a.box((0.28, 0.85, 0.06), (0.3 + s * 0.17, 5.55, -0.84), coat, rot=(8, 0, s * 18), bevel=0.02)
    for y in (4.9, 4.4, 3.9):
        a.ball((0.12, 0.12, 0.06), (0.36, y, -0.93), a.mat("cuir", (40, 28, 20)), seg=8)
    a.tube([(-0.55, 6.35, 0.4), (-0.62, 5.9, 0.5), (-0.6, 4.6, 0.52), (-0.62, 3.7, 0.5)], 0.2, a.mat("laine", (108, 40, 36)), 8, 4, dia2=0.34)


@meuble("PlanteMorte", tris=9000)
def plante(a):
    """Pot en terre cuite ébréché, terre sèche, plante morte et feuilles tombées."""
    pot, soil = a.mat("terrecuite", (138, 82, 58)), a.mat("terre", (58, 44, 32))
    stem, leaf = a.mat("brut", (94, 78, 52)), a.mat("laine", (104, 80, 46), bump=0.2)
    body = a.lathe([(0, 0.02), (0.55, 0), (0.6, 0.08), (0.82, 1.4), (0.92, 1.42), (0.95, 1.72), (0.88, 1.78), (0.8, 1.74), (0.76, 1.4), (0, 1.4)], (0, 0, 0), pot, seg=26, caps=False)
    a.wobble(body, 0.02, 1.5)
    earth = a.cyl(0.2, 1.56, (0, 1.55, 0), soil, seg=22)
    a.wobble(earth, 0.06, 3)
    for i in range(9):
        t = i * 2.4
        r, h = a.rand(0.5, 1.15), a.rand(1.4, 2.9)
        pts = [(0.1 * math.cos(t), 1.6, 0.1 * math.sin(t)), (r * 0.35 * math.cos(t), 1.6 + h * 0.6, r * 0.35 * math.sin(t)), (r * 0.8 * math.cos(t + 0.2), 1.6 + h, r * 0.8 * math.sin(t + 0.2)), (r * 1.2 * math.cos(t + 0.3), 1.6 + h * 0.8, r * 1.2 * math.sin(t + 0.3))]
        a.tube(pts, 0.1, stem, 6, 4, dia2=0.03)
        for k in range(5):
            f = 0.45 + k * 0.13
            p = Vector(pts[1]).lerp(Vector(pts[3]), min(1, f)) + Vector((0, 0.12 * (1 - f), 0))
            yaw, droop, size = a.rand(0, 6.28), a.rand(30, 85), a.rand(0.35, 0.7)

            def blade(u, v, p=p, yaw=yaw, droop=math.radians(droop), size=size):
                w = math.sin(math.pi * min(1, u * 0.92 + 0.06)) * size * 0.24
                x, y = u * size * math.cos(droop), -u * size * math.sin(droop) + 0.1 * math.sin(u * 5)
                z = (v - 0.5) * 2 * w
                return (p.x + x * math.cos(yaw) - z * math.sin(yaw), p.y + y + abs(v - 0.5) * 0.12, p.z + x * math.sin(yaw) + z * math.cos(yaw))

            a.surface(blade, 6, 2, leaf, 0.012)
    for i in range(7):
        t, r = i * 1.9, a.rand(0.95, 1.35)
        cx, cz, yaw = r * math.cos(t), r * math.sin(t), a.rand(0, 6.28)
        a.surface(lambda u, v, cx=cx, cz=cz, yaw=yaw: (cx + (u - 0.5) * 0.5 * math.cos(yaw) - (v - 0.5) * 0.3 * math.sin(math.pi * u) * math.sin(yaw), 0.02 + 0.07 * abs(u - 0.5) + 0.06 * abs(v - 0.5), cz + (u - 0.5) * 0.5 * math.sin(yaw) + (v - 0.5) * 0.3 * math.sin(math.pi * u) * math.cos(yaw)), 5, 2, leaf, 0.012)


# -------------------------------------------------------------------------- infirmerie


@meuble("LitInfirmerie", tris=16000)
def lit_infirmerie(a):
    """Lit d'hôpital géant (celui de Moui) : matelas à 2,6 du sol, ridelle relevée à +X."""
    enamel, iron, steel = a.mat("email", EMAIL), a.mat("fonte", (62, 62, 62)), a.mat("acier", METAL)
    linen, blood = a.mat("lin", DRAP), a.mat("chair", (74, 18, 14), rough=0.6)
    hw, hl = 2.8, 5.5
    for x in (-hw + 0.15, hw - 0.15):
        a.tube([(x, 1.0, hl - 0.15), (x, 5.35, hl - 0.15)], 0.28, enamel, 12)
        a.tube([(x, 1.0, -hl + 0.15), (x, 3.85, -hl + 0.15)], 0.28, enamel, 12)
        a.ball(0.36, (x, 5.45, hl - 0.15), enamel, seg=12)
        a.ball(0.36, (x, 3.95, -hl + 0.15), enamel, seg=12)
        for z in (-hl + 0.45, hl - 0.45):
            a.box((0.3, 0.9, 0.3), (x * 0.96, 1.35, z), iron, bevel=0.05)
            for s in (-0.12, 0.12):
                a.box((0.05, 0.5, 0.26), (x * 0.96 + s, 0.62, z - 0.05), iron, bevel=0.015)
            a.cyl(0.16, 0.62, (x * 0.96, 0.31, z - 0.1), a.mat("caoutchouc", (34, 32, 30)), axis="x", seg=20)
            a.cyl(0.2, 0.24, (x * 0.96, 0.31, z - 0.1), steel, axis="x", seg=12)
        a.box((0.22, 0.34, hl * 2 - 0.3), (x * 0.96, 1.85, 0), enamel, bevel=0.05)
    for z, y0, y1 in ((hl - 0.15, 2.3, 5.2), (-hl + 0.15, 2.2, 3.7)):
        for y in (y0, y1):
            a.tube([(-hw + 0.15, y, z), (hw - 0.15, y, z)], 0.22, enamel, 10)
        for k in range(-3, 4):
            a.tube([(k * 0.66, y0, z), (k * 0.66, y1, z)], 0.12, enamel, 8)
    for z in (-3.6, 0, 3.6):
        a.box((hw * 2 - 0.5, 0.2, 0.2), (0, 1.85, z), iron, bevel=0.04)
    a.box((hw * 2 - 0.4, 0.08, hl * 2 - 0.5), (0, 2.02, 0), iron, bevel=0)
    a.cushion((hw * 2 - 0.35, 0.58, hl * 2 - 0.5), (0, 2.31, 0), linen, puff=0.14, res=16, sag=lambda x, z: 0.05 * math.exp(-(x * x / 2 + z * z / 9)))
    a.cushion((2.9, 0.62, 1.7), (0, 2.88, hl - 1.3), linen, rot=(-5, 3, 0), puff=0.6, res=10, seed=4, sag=lambda x, z: 0.16 * math.exp(-(x * x * 2 + z * z * 5)))
    for x, z, w, d in ((1.2, 1.5, 1.7, 1.2), (-1.4, -2.4, 1.0, 1.5), (0.4, 3.0, 0.9, 0.7), (1.7, 0.2, 0.6, 0.5)):
        blot = a.ball((w, 0.05, d), (x, 2.605, z), blood, rot=(0, a.rand(0, 180), 0), seg=20)
        a.wobble(blot, 0.1, 1.8, x)
        for v in blot.data.vertices:
            v.co.z = min(max(v.co.z, 2.55), 2.612)
    # Sangles de cuir défaites.
    belt = a.mat("cuir", (74, 50, 34))
    for z in (-2.2, 1.6):
        a.tube([(hw - 0.4, 2.62, z), (hw + 0.02, 2.5, z), (hw + 0.12, 1.9, z + 0.1), (hw + 0.1, 1.2, z + 0.2)], 0.1, belt, 6, 3)
        a.box((0.06, 0.3, 0.3), (hw + 0.14, 1.15, z + 0.2), steel, bevel=0.02)
    for y in (3.3, 4.0):
        a.tube([(hw + 0.12, y, -3.2), (hw + 0.12, y, 3.8)], 0.13, steel, 8)
    for z in (-3.2, -1.45, 0.3, 2.05, 3.8):
        a.tube([(hw + 0.12, 1.85, z), (hw + 0.12, 4.0, z)], 0.11, steel, 8)
    a.tube([(-hw - 0.1, 1.5, -3.2), (-hw - 0.1, 1.5, 3.8)], 0.13, steel, 8)
    a.tube([(-hw - 0.1, 1.1, -3.2), (-hw - 0.1, 1.1, 3.8)], 0.13, steel, 8)
    for z in (-3.2, 0.3, 3.8):
        a.tube([(-hw - 0.02, 1.9, z), (-hw - 0.1, 1.1, z)], 0.11, steel, 8)
    a.box((1.0, 1.35, 0.06), (0.9, 3.0, -hl - 0.05), a.mat("bois", SOMBRE), bevel=0.02)
    a.box((0.82, 1.05, 0.02), (0.9, 2.95, -hl - 0.09), a.mat("papier", PAPIER), bevel=0)
    a.box((0.34, 0.14, 0.06), (0.9, 3.62, -hl - 0.1), steel, bevel=0.02)
    a.tube([(-1.2, 1.7, -hl), (-1.2, 1.4, -hl - 0.1), (-1.2, 1.4, -hl - 0.4), (-0.9, 1.4, -hl - 0.4), (-0.9, 1.4, -hl - 0.7)], 0.1, iron, 8, 1)


@meuble("BouteilleOxygene", tex=512)
def bouteille(a):
    """Bouteille d'oxygène peinte, écaillée, robinet, manomètre, chapeau (haut 5,2)."""
    paint, brass, steel = a.mat("tole", (62, 96, 70)), a.mat("laiton", LAITON), a.mat("acier", METAL)
    a.lathe([(0.36, 0), (0.42, 0.06), (0.42, 3.95), (0.4, 4.15), (0.3, 4.4), (0.16, 4.52), (0.14, 4.62)], (0, 0, 0), paint, seg=22)
    a.cyl(0.5, 0.86, (0, 2.8, 0), a.mat("papier", (182, 176, 150)), seg=22, bevel=0)
    a.cyl(0.16, 0.36, (0, 4.6, 0), steel, seg=12)
    a.cyl(0.42, 0.2, (0, 4.85, 0), brass, seg=10)
    a.lathe([(0.05, 0), (0.24, 0.03), (0.26, 0.08), (0.24, 0.13), (0.05, 0.15)], (0, 5.05, 0), steel, seg=12)
    a.tube([(0, 4.85, 0), (0, 4.85, -0.4)], 0.14, brass, 8)
    a.cyl(0.12, 0.4, (0.0, 4.85, -0.46), brass, axis="z", seg=16)
    a.cyl(0.02, 0.33, (0.0, 4.85, -0.53), a.mat("papier", (214, 210, 196)), axis="z", seg=16, bevel=0)
    a.tube([(0.1, 4.8, 0), (0.35, 4.6, -0.1), (0.42, 3.6, -0.3), (0.3, 2.4, -0.44), (0.1, 1.9, -0.44)], 0.08, a.mat("caoutchouc", (70, 44, 34)), 6, 4)


@meuble("Pharmacie", tris=14000, seed=4)
def pharmacie(a):
    """Armoire à pharmacie émaillée : flacons derrière les portes (la vitre est du jeu)."""
    enamel, steel, dark = a.mat("email", EMAIL), a.mat("acier", METAL), a.mat("tole", (92, 98, 92))
    a.box((3.2, 2.1, 1.4), (0, 1.35, 0), enamel, bevel=0.05)
    a.box((3.0, 0.3, 1.2), (0, 0.15, 0), a.mat("fonte", (40, 40, 40)), bevel=0.02)
    a.box((3.2, 4.1, 0.08), (0, 4.45, 0.66), dark, bevel=0)
    for x in (-1.55, 1.55):
        a.box((0.1, 4.1, 1.4), (x, 4.45, 0), enamel, bevel=0.03)
    a.box((3.3, 0.16, 1.5), (0, 6.52, 0), enamel, bevel=0.05)
    glass = [a.mat("faience", c, rough=0.1) for c in ((92, 56, 28), (54, 74, 60), (168, 170, 160), (70, 82, 96))]
    cork, label = a.mat("carton", (150, 116, 78)), a.mat("papier", (206, 198, 174))
    for y in (2.44, 3.5, 4.55, 5.6):
        a.box((3.0, 0.07, 1.15), (0, y, 0.05), steel, bevel=0.015)
        x = -1.35
        while x < 1.3:
            if a.rng.random() < 0.85:
                r, h = a.rand(0.09, 0.17), a.rand(0.4, 0.78)
                z = a.rand(-0.3, 0.2)
                a.lathe([(0, 0), (r, 0), (r, h * 0.62), (r * 0.42, h * 0.78), (r * 0.42, h * 0.92), (r * 0.55, h * 0.93), (r * 0.55, h)], (x, y + 0.035, z), a.rng.choice(glass), seg=10)
                a.cyl(0.08, r * 0.8, (x, y + 0.05 + h, z), cork, seg=8, bevel=0.01)
                a.box((r * 1.3, h * 0.3, 0.01), (x, y + 0.035 + h * 0.32, z - r - 0.003), label, bevel=0)
            x += a.rand(0.3, 0.46)
    for s in (-1, 1):
        x = s * 0.79
        for dx in (-0.7, 0.7):
            a.box((0.14, 4.0, 0.1), (x + dx, 4.45, -0.72), enamel, bevel=0.03)
        for y in (2.5, 6.4):
            a.box((1.54, 0.16, 0.1), (x, y, -0.72), enamel, bevel=0.03)
        a.box((1.45, 1.5, 0.1), (x, 1.35, -0.72), enamel, bevel=0.04)
        a.cyl(0.14, 0.13, (s * 0.2, 4.3, -0.82), steel, axis="z", seg=10)
        a.tube([(x - 0.22, 1.85, -0.76), (x - 0.22, 1.85, -0.88), (x + 0.22, 1.85, -0.88), (x + 0.22, 1.85, -0.76)], 0.06, steel, 6, 2)
    red = a.mat("email", (140, 40, 32))
    a.box((0.8, 0.24, 0.05), (0, 6.95, -0.7), red, bevel=0.015)
    a.box((0.24, 0.8, 0.05), (0, 6.95, -0.7), red, bevel=0.015)
    a.box((1.1, 1.1, 0.06), (0, 6.95, -0.66), enamel, bevel=0.03)


@meuble("RideauHopital", tris=9000)
def rideau_hopital(a):
    """Rideau d'hôpital plissé, taché, sur anneaux (pan de 3 × 8,6, haut en Y = 8,6)."""
    cloth, steel = a.mat("lin", (128, 144, 130)), a.mat("acier", METAL)

    def fold(u, v):
        x = (u - 0.5) * 3.0
        w = 0.55 + 0.45 * v
        z = 0.17 * w * math.sin(u * 2 * math.pi * 7 + 0.5 * math.sin(v * 5)) + 0.05 * math.sin(u * 23 + v * 7)
        return (x * (0.96 + 0.05 * v) + 0.05 * math.sin(v * 6 + u * 9), 8.4 * (1 - v) + (0.05 * math.sin(u * 2 * math.pi * 7) if v == 0 else 0), z)

    a.surface(fold, 98, 26, cloth, 0.02)
    for k in range(8):
        x = -1.4 + k * 0.4
        a.tube([(x, 8.5 + 0.12 * math.sin(t), 0.12 * math.cos(t)) for t in [i * math.pi / 4 for i in range(8)]], 0.035, steel, 5, closed=True)


# -------------------------------------------------------------------------- classe, chapelle, buanderie


@meuble("CadreTableau")
def cadre_tableau(a):
    """Cadre du tableau noir (l'ardoise et la craie sont des pièces du jeu) et son auget."""
    wood = a.mat("bois", (96, 66, 42), along="x")
    for y in (3.68, 7.52):
        a.box((9.5, 0.3, 0.26), (0, y, -0.02), wood, bevel=0.05)
        a.box((9.2, 0.1, 0.34), (0, y + (0.14 if y < 5 else -0.14), -0.02), wood, bevel=0.03)
    for x in (-4.62, 4.62):
        a.box((0.3, 4.1, 0.26), (x, 5.6, -0.02), wood, bevel=0.05)
    a.box((8.4, 0.08, 0.5), (0, 3.82, -0.32), wood, bevel=0.02)
    a.box((8.4, 0.16, 0.06), (0, 3.88, -0.56), wood, bevel=0.02)
    chalk = a.mat("cire", (214, 212, 204), rough=0.95)
    for x, r in ((1.5, 80), (1.95, 100), (-2.2, 75)):
        a.cyl(0.36, 0.09, (x, 3.91, -0.36), chalk, rot=(90, 0, r), seg=8)
    a.box((0.8, 0.2, 0.32), (-1.2, 3.96, -0.36), a.mat("laine", (84, 78, 70)), rot=(0, 8, 0), bevel=0.04)
    a.box((0.82, 0.1, 0.34), (-1.2, 4.08, -0.36), wood, rot=(0, 8, 0), bevel=0.03)


@meuble("Pupitre", tris=11000)
def pupitre(a):
    """Pupitre d'écolier : joues de fonte ajourées, abattant usé, banc soudé, encrier."""
    wood, iron = a.mat("bois", (116, 82, 52), along="x"), a.mat("fonte", (50, 50, 50))
    for i, z in enumerate((-0.56, 0.06, 0.66)):
        a.box((3.2, 0.14, 0.58), (0, 2.86 + (0.06 - z) * -0.12, z), wood, rot=(-7 if i else 0, 0, 0), bevel=0.035)
    a.box((3.0, 0.08, 1.5), (0, 2.18, 0.05), wood, bevel=0.02)
    a.box((3.0, 0.62, 0.1), (0, 2.5, -0.78), wood, bevel=0.03)
    for x in (-1.46, 1.46):
        a.box((0.1, 0.62, 1.5), (x, 2.5, 0.02), wood, bevel=0.03)
        loop = [(x, 2.2, -0.7), (x, 1.4, -0.25), (x, 0.5, -0.55), (x, 0.08, -0.85)]
        a.tube(loop, 0.17, iron, 8, 3)
        a.tube([(x, 2.2, 0.7), (x, 1.4, 0.2), (x, 0.5, 0.55), (x, 0.08, 0.85)], 0.17, iron, 8, 3)
        a.tube([(x, 1.32, 0.0 + 0.26 * math.cos(t)) if False else (x, 1.32 + 0.3 * math.sin(t), 0.26 * math.cos(t)) for t in [k * math.pi / 6 for k in range(12)]], 0.09, iron, 6, closed=True)
        a.tube([(x, 0.12, -0.85), (x, 0.12, 2.75)], 0.2, iron, 8)
        a.tube([(x, 1.68, 1.75), (x, 0.9, 2.05), (x, 0.12, 1.75)], 0.15, iron, 8, 3)
        a.tube([(x, 0.12, 2.65), (x, 1.0, 2.35), (x, 1.75, 2.6), (x, 3.0, 2.86)], 0.15, iron, 8, 3)
    a.tube([(-1.46, 0.9, -0.38), (1.46, 0.9, -0.38)], 0.12, iron, 8)
    plateau(a, 3.1, 1.15, 1.74, 0.12, wood, 2, z0=2.1)
    for y in (2.45, 2.85):
        a.box((3.1, 0.32, 0.1), (0, y, 2.74 + (y - 2.45) * 0.15), wood, rot=(9, 0, 0), bevel=0.03)
    a.lathe([(0.15, 0), (0.15, 0.06), (0.1, 0.07), (0.1, 0.02), (0, 0.02)], (1.15, 2.94, -0.58), a.mat("faience", (190, 188, 176)), seg=14, caps=False)
    a.box((2.2, 0.05, 0.12), (-0.2, 2.94, -0.6), a.mat("fonte", (24, 18, 14)), bevel=0)


@meuble("Autel", tris=15000)
def autel(a):
    """Maître-autel : emmarchement de pierre, table moulurée, nappe à dentelle, tabernacle, croix."""
    stone, marble = a.mat("pierre", (112, 106, 96)), a.mat("marbre", (168, 158, 140))
    linen, red, gilt = a.mat("lin", (186, 178, 158)), a.mat("laine", (104, 34, 32)), a.mat("laiton", LAITON)
    dark = a.mat("bois", SOMBRE)
    a.box((10, 0.26, 6), (0, 0.13, 0.5), stone, bevel=0.06)
    a.box((9.2, 0.26, 5.0), (0, 0.38, 0.9), stone, bevel=0.06)
    a.box((6.6, 0.34, 2.5), (0, 0.66, 1), marble, bevel=0.07)
    a.box((6.2, 2.5, 2.1), (0, 2.0, 1), marble, bevel=0.04)
    a.box((7.0, 0.34, 2.7), (0, 3.52, 1), marble, bevel=0.1)
    for x in (-2.75, 2.75):
        a.lathe([(0.3, 0), (0.32, 0.16), (0.2, 0.3), (0.2, 2.1), (0.3, 2.3), (0.32, 2.46)], (x, 0.84, -0.12), marble, seg=16)
    # Nappe qui tombe de chaque côté avec un bord festonné ; parement brodé.
    a.surface(lambda u, v: ((u - 0.5) * 7.3, 3.72, -0.42 + v * 2.84), 20, 6, linen, 0.03)

    def side(u, v, s):
        return (s * (3.66 + 0.05 * math.sin(u * 30) * v), 3.72 - v * (1.5 + 0.06 * abs(math.sin(u * math.pi * 7))), -0.42 + u * 2.84)

    for s in (-1, 1):
        a.surface(lambda u, v, s=s: side(u, v, s), 40, 6, linen, 0.03)
    a.surface(lambda u, v: ((u - 0.5) * 7.3, 3.72 - v * (0.5 + 0.1 * abs(math.sin(u * math.pi * 16))), -0.44 - 0.02 * math.sin(u * 40)), 96, 4, linen, 0.02)
    a.box((3.0, 2.1, 0.05), (0, 2.15, -0.1), red, bevel=0.01)
    a.box((0.22, 1.5, 0.04), (0, 2.2, -0.14), gilt, bevel=0.01)
    a.box((0.9, 0.22, 0.04), (0, 2.5, -0.14), gilt, bevel=0.01)
    a.box((1.6, 1.3, 0.9), (0, 4.4, 1.9), gilt, bevel=0.05)
    a.prism([(-0.95, 0), (0.95, 0), (0, 0.6)], 1.0, (0, 5.05, 1.9), gilt, bevel=0.04)
    a.box((0.9, 0.95, 0.06), (0, 4.4, 1.43), dark, bevel=0.03)
    a.box((0.1, 0.5, 0.05), (0, 4.45, 1.39), gilt, bevel=0.01)
    a.box((0.3, 0.1, 0.05), (0, 4.55, 1.39), gilt, bevel=0.01)
    a.box((0.42, 4.6, 0.3), (0, 7.4, 2.7), dark, bevel=0.06)
    a.box((2.6, 0.42, 0.3), (0, 8.4, 2.7), dark, bevel=0.06)
    for x, h in ((-2.8, 1.4), (-1.6, 1.0), (1.6, 1.0), (2.8, 1.4)):
        a.lathe([(0.24, 0), (0.24, 0.04), (0.08, 0.1), (0.06, 0.18), (0.16, 0.24), (0.16, 0.27)], (x, 3.74, 1.3), gilt, seg=14)
        wax = a.lathe([(0.12, 0), (0.11, h - 0.12), (0.09, h), (0.03, h - 0.03), (0, h - 0.03)], (x, 3.98, 1.3), a.mat("cire", (206, 194, 158)), seg=12)
        a.wobble(wax, 0.015, 3, x)
        for k in range(3):
            t = a.rand(0, 6.28)
            a.ball((0.05, a.rand(0.2, 0.5), 0.05), (x + 0.11 * math.cos(t), 3.98 + h - 0.25, 1.3 + 0.11 * math.sin(t)), a.mat("cire", (206, 194, 158)), seg=6)


@meuble("DrapPendu", tris=6000, tex=1024)
def drap_pendu(a):
    """Drap mouillé qui pend d'une corde (2,6 de large, haut à Y = 0, bas à -4,1), pinces."""
    cloth = a.mat("lin", (172, 164, 146))

    def sheet(u, v):
        x = (u - 0.5) * 2.6
        sag = 0.09 * math.sin(math.pi * ((u * 2) % 1)) * (1 - v)
        z = (0.05 + 0.13 * v) * math.sin(u * 15 + 1.5 * math.sin(v * 3)) + 0.05 * math.sin(v * 9 + u * 4)
        return (x * (1 - 0.05 * math.sin(v * math.pi)), -v * 4.1 - sag - 0.12 * v * math.sin(u * 3), z)

    a.surface(sheet, 44, 34, cloth, 0.02)
    a.surface(lambda u, v: ((u - 0.5) * 2.6, -v * 0.42 + 0.03, 0.06 + 0.02 * math.sin(u * 15)), 24, 3, cloth, 0.02)
    for x in (-1.2, 0.0, 1.2):
        for s in (-0.05, 0.05):
            a.box((0.1, 0.42, 0.07), (x, -0.08, s * 1.3), a.mat("bois", CLAIR), rot=(s * 60, 0, 0), bevel=0.015)


@meuble("PoteauLinge", tex=512)
def poteau_linge(a):
    wood = a.mat("brut", (92, 70, 48))
    a.box((0.3, 7.4, 0.3), (0, 3.7, 0), wood, bevel=0.05)
    a.box((1.6, 0.2, 0.24), (0, 0.1, 0), wood, bevel=0.04)
    a.box((0.24, 0.2, 1.6), (0, 0.12, 0), wood, bevel=0.04)
    for s in (-1, 1):
        a.box((0.14, 1.2, 0.14), (s * 0.36, 0.55, 0), wood, rot=(0, 0, s * 38), bevel=0.03)
        a.box((0.14, 1.2, 0.14), (0, 0.55, s * 0.36), wood, rot=(-s * 38, 0, 0), bevel=0.03)
    a.tube([(-0.2, 7.1, 0), (0.0, 7.1, 0.2), (0.2, 7.1, 0), (0, 7.1, -0.2)], 0.07, a.mat("jute", (150, 132, 98)), 6, 2, closed=True)


@meuble("Lavoir")
def lavoir(a):
    """Baquet de zinc sur tréteaux, planche à laver, linge trempé."""
    wood, zinc = a.mat("brut", (96, 74, 52)), a.mat("inox", (128, 130, 130))
    for x in (-1.4, 1.4):
        a.box((0.3, 0.26, 2.5), (x, 1.9, 0), wood, bevel=0.05)
        for z in (-0.85, 0.85):
            a.box((0.22, 1.95, 0.22), (x, 0.95, z * 1.12), wood, rot=(z * 9, 0, 0), bevel=0.04)
        a.box((0.16, 0.16, 1.9), (x, 0.7, 0), wood, bevel=0.03)

    def tub(u, v):
        ang = v * 2 * math.pi
        prof = [(0.02, 2.06), (0.84, 2.06), (0.88, 2.12), (0.99, 3.2), (1.03, 3.28), (0.99, 3.34), (0.95, 3.28), (0.85, 2.2), (0.8, 2.14), (0.02, 2.14)]
        k = u * (len(prof) - 1)
        i = min(int(k), len(prof) - 2)
        r = prof[i][0] + (prof[i + 1][0] - prof[i][0]) * (k - i)
        y = prof[i][1] + (prof[i + 1][1] - prof[i][1]) * (k - i)
        c, s = math.cos(ang), math.sin(ang)
        q = (abs(c) ** 5 + abs(s) ** 5) ** (-1 / 5)
        return (c * q * r * 2.0, y, s * q * r * 1.3)

    a.surface(tub, 27, 44, zinc)
    for x in (-2.05, 2.05):
        a.tube([(x, 2.9, -0.35), (x * 1.09, 2.85, -0.3), (x * 1.09, 2.85, 0.3), (x, 2.9, 0.35)], 0.09, zinc, 8, 2)
    board = a.place((1.0, 3.35, 0.62), (-20, 0, 0))
    for x in (-0.66, 0.66):
        a.box((0.14, 2.4, 0.16), (x, 0, 0), wood, bevel=0.03, base=board)
    a.box((1.3, 0.3, 0.12), (0, 1.0, 0), wood, bevel=0.03, base=board)
    for k in range(12):
        a.cyl(1.24, 0.13, (0, -1.0 + k * 0.145, 0), zinc, axis="x", seg=8, bevel=0, base=board)
    rag = a.cushion((1.7, 0.45, 1.3), (-0.9, 2.95, 0.1), a.mat("lin", (150, 144, 128)), puff=0.5, res=12, seed=5)
    a.wobble(rag, 0.22, 1.9, 2)


def couvert(a, build, size, start, res=72, quality=6):
    """Meuble oublié sous un drap : le drap est simulé, le meuble (caché) est retiré."""
    solids = build(a)
    a.drape(size, start, a.mat("lin", (164, 156, 138), scale=1.4), solids, res=res, frames=75, thick=0.03, quality=quality)
    a.remove(*solids)


@meuble("DrapFauteuil", tris=9000)
def drap_fauteuil(a):
    ghost = a.mat("papier", PAPIER)

    def build(a):
        return [
            a.box((2.7, 1.5, 2.3), (0, 0.75, 0), ghost, bevel=0.25),
            a.box((2.7, 3.6, 0.8), (0, 1.9, 0.95), ghost, bevel=0.3),
            a.box((0.6, 2.2, 2.3), (-1.2, 1.1, 0), ghost, bevel=0.25),
            a.box((0.6, 2.2, 2.3), (1.2, 1.1, 0), ghost, bevel=0.25),
        ]

    couvert(a, build, (7.4, 7.4), (0, 4.0, 0.1))


@meuble("DrapTable", tris=9000)
def drap_table(a):
    ghost = a.mat("papier", PAPIER)

    def build(a):
        return [
            a.box((4.4, 2.7, 2.2), (0, 1.35, 0), ghost, bevel=0.12),
            a.box((1.1, 0.9, 0.9), (-1.1, 3.1, 0.2), ghost, bevel=0.2),
            a.lathe([(0.3, 0), (0.42, 0.5), (0.2, 1.0), (0.26, 1.15)], (0.9, 2.7, -0.1), ghost, seg=12),
        ]

    couvert(a, build, (8.4, 6.6), (0, 4.15, 0))


@meuble("DrapHaut", tris=9000)
def drap_haut(a):
    """Forme haute sous un drap : on dirait quelqu'un debout."""
    ghost = a.mat("papier", PAPIER)

    def build(a):
        # Une seule forme lisse (épaules, cou, tête) : le tissu ne se coince nulle part.
        profile = [(0.95, 0), (0.92, 2.4), (0.95, 3.4), (0.8, 4.0), (0.45, 4.35), (0.5, 4.75), (0.55, 5.15), (0.42, 5.5), (0.2, 5.68), (0.0, 5.72)]
        return [a.lathe(profile, (0, 0, 0), ghost, seg=20)]

    couvert(a, build, (8.2, 8.2), (0, 5.95, 0), quality=14, res=48)


@meuble("Chaudiere", tris=16000)
def chaudiere(a):
    """Chaudière à charbon : corps riveté couché, façade de fonte, manomètre, volants, tas."""
    iron, rust, steel = a.mat("fonte", (66, 60, 56)), a.mat("rouille", (108, 70, 48)), a.mat("acier", METAL)
    brick, brass = a.mat("terrecuite", (112, 74, 58)), a.mat("laiton", LAITON)
    a.box((7.0, 0.6, 4.0), (0, 0.3, 0), a.mat("beton", (92, 88, 82)), bevel=0.08)
    for r in range(3):
        for k in range(12):
            if r % 2 == 0 or k < 11:
                a.box((0.54, 0.3, 0.24), (-3.02 + k * 0.55 + (r % 2) * 0.27, 0.76 + r * 0.33, -1.7), brick, bevel=0.03, seg=1)
    a.lathe([(1.7, -3.2), (1.86, -3.1), (1.88, 3.1), (1.7, 3.2)], (0, 3.0, 0), rust, rot=(0, 0, 90), seg=36)
    for x in (-3.0, -1.0, 1.0, 3.0):
        a.lathe([(1.88, -0.12), (1.95, -0.1), (1.95, 0.1), (1.88, 0.12)], (x, 3.0, 0), iron, rot=(0, 0, 90), seg=36, caps=False)
        for k in range(18):
            t = k * math.pi / 9
            a.ball(0.12, (x, 3.0 + 1.96 * math.sin(t), 1.96 * math.cos(t)), iron, seg=6)
    a.box((2.4, 2.2, 0.3), (-1.4, 2.0, -1.88), iron, bevel=0.08)
    a.prism([(0.98 * math.cos(t), 0.98 * math.sin(t)) for t in [k * math.pi / 10 for k in range(20)]], 0.3, (-1.4, 3.25, -1.86), iron, bevel=0.05)
    # Porte du foyer entrouverte : la lueur (pièce « Foyer » du jeu) est derrière la grille.
    for x in (-2.05, -0.75):
        a.box((0.24, 1.5, 0.16), (x, 2.0, -2.08), rust, bevel=0.04)
    for y in (1.3, 2.7):
        a.box((1.54, 0.24, 0.16), (-1.4, y, -2.08), rust, bevel=0.04)
    for k in range(4):
        a.box((0.1, 1.3, 0.1), (-1.82 + k * 0.28, 2.0, -2.16), iron, bevel=0.02)
    a.box((0.5, 0.12, 0.1), (-0.65, 2.0, -2.2), steel, bevel=0.03)
    a.cyl(0.16, 0.86, (1.6, 3.6, -1.95), brass, axis="z", seg=24)
    a.cyl(0.02, 0.72, (1.6, 3.6, -2.04), a.mat("papier", (206, 200, 180)), axis="z", seg=24, bevel=0)
    a.box((0.04, 0.3, 0.02), (1.66, 3.7, -2.06), a.mat("fonte", (18, 16, 14)), rot=(0, 0, -32), bevel=0)
    a.tube([(1.6, 3.2, -1.9), (1.6, 2.4, -1.95), (2.2, 2.2, -1.95)], 0.13, brass, 8, 2)
    for x, y in ((2.5, 2.2), (0.4, 1.7)):
        a.cyl(0.3, 0.14, (x, y, -2.0), steel, axis="z", seg=8)
        a.tube([(x + 0.36 * math.cos(t), y + 0.36 * math.sin(t), -2.16) for t in [k * math.pi / 8 for k in range(16)]], 0.09, rust, 6, closed=True)
        for t in (0, math.pi / 2):
            a.box((0.7, 0.07, 0.05), (x, y, -2.16), rust, rot=(0, 0, math.degrees(t)), bevel=0.02)
    for x, z in ((-2.2, 0.8), (0.4, 1.0), (2.4, 1.2)):
        a.lathe([(0.42, 0), (0.42, 0.12), (0.27, 0.14), (0.27, 1.8), (0.4, 1.82), (0.4, 1.95)], (x, 4.7, z), rust, seg=16)
    for k in range(26):
        t, r = a.rand(0, 6.28), a.rand(0, 0.85)
        coal = a.ball((a.rand(0.2, 0.42), a.rand(0.16, 0.3), a.rand(0.2, 0.4)), (2.6 + r * math.cos(t), 0.66 + (0.85 - r) * 0.42, -1.2 + r * 0.6 * math.sin(t)), a.mat("fonte", (22, 21, 22), rough=0.4), rot=(a.rand(0, 90), a.rand(0, 90), 0), seg=6)
        _ = coal


# -------------------------------------------------------------------------- portes et murs


@meuble("PorteBois", tris=6000)
def porte_bois(a):
    """Battant de porte à deux panneaux par face, poignées de laiton (origine au centre).
    3,9 × 8,4 × 0,25 : ajusté à chaque passage par DecorService."""
    wood, dark = a.mat("bois", (98, 68, 44), along="y"), a.mat("bois", (78, 54, 36), along="y")
    brass, iron = a.mat("laiton", (140, 108, 62)), a.mat("fonte", (54, 50, 46))
    w, h, t = 3.9, 8.4, 0.25
    for x in (-w / 2 + 0.3, w / 2 - 0.3):
        a.box((0.6, h, t), (x, 0, 0), wood, bevel=0.03)
    for y, s in ((-h / 2 + 0.5, 1.0), (-0.35, 0.7), (h / 2 - 0.35, 0.7)):
        a.box((w - 1.16, s, t * 0.98), (0, y, 0), a.mat("bois", (98, 68, 44), along="x"), bevel=0.03)
    for y0, y1 in ((-h / 2 + 1.0, -0.7), (0.0, h / 2 - 0.7)):
        a.box((w - 1.16, y1 - y0, 0.1), (0, (y0 + y1) / 2, 0), dark, bevel=0)
        for s in (-1, 1):
            a.box((w - 1.56, y1 - y0 - 0.4, 0.05), (0, (y0 + y1) / 2, s * 0.06), dark, bevel=0.045)
            for x in (-1, 1):
                a.box((0.08, y1 - y0, 0.06), (x * (w / 2 - 0.63), (y0 + y1) / 2, s * 0.085), wood, bevel=0.03)
            for y in (y0 + 0.04, y1 - 0.04):
                a.box((w - 1.2, 0.08, 0.06), (0, y, s * 0.085), wood, bevel=0.03)
    for s in (-1, 1):
        x = w / 2 - 0.42
        a.box((0.3, 1.0, 0.04), (x, -0.1, s * (t / 2 + 0.01)), brass, bevel=0.015)
        a.tube([(x, 0.12, s * t / 2), (x, 0.12, s * (t / 2 + 0.2)), (x - 0.12, 0.12, s * (t / 2 + 0.24)), (x - 0.52, 0.08, s * (t / 2 + 0.22))], 0.09, brass, 8, 3)
        a.cyl(0.02, 0.1, (x, -0.35, s * (t / 2 + 0.035)), a.mat("fonte", (12, 10, 10)), axis="z", seg=10, bevel=0)
    for y in (-0.36, 0.0, 0.36):
        a.cyl(0.55, 0.17, (-w / 2 + 0.02, y * h, 0), iron, seg=10)
        for s in (-1, 1):
            a.box((0.34, 0.5, 0.03), (-w / 2 + 0.2, y * h, s * (t / 2 + 0.005)), iron, bevel=0.01)


@meuble("GrandePorte", tris=14000)
def grande_porte(a):
    """Grande porte à deux battants cloutée, chambranle mouluré, heurtoirs (la plaque est du jeu)."""
    oak, dark = a.mat("bois", (86, 58, 38), along="y"), a.mat("bois", (60, 40, 28), along="y")
    iron, brass = a.mat("fonte", (48, 46, 44)), a.mat("laiton", (140, 108, 62))
    for x in (-3.85, 3.85):
        a.box((0.6, 10.6, 0.5), (x, 5.3, -0.15), dark, bevel=0.06)
        a.box((0.3, 10.6, 0.62), (x, 5.3, -0.2), dark, bevel=0.08)
        a.box((0.72, 1.0, 0.68), (x, 0.5, -0.2), dark, bevel=0.05)
    a.box((8.4, 0.6, 0.6), (0, 10.6, -0.18), dark, bevel=0.08)
    a.box((8.8, 0.2, 0.76), (0, 10.96, -0.22), dark, bevel=0.06)
    for s in (-1, 1):
        for k in range(5):
            a.box((0.68, 10.2, 0.22), (s * (0.38 + k * 0.695), 5.14, -0.26), oak, bevel=0.035)
        cx = s * 1.78
        for y in (0.7, 5.2, 9.6):
            a.box((3.4, 0.62, 0.1), (cx, y, -0.42), dark, bevel=0.04)
            for k in range(6):
                a.lathe([(0.1, 0), (0.09, 0.04), (0, 0.1)], (s * (0.35 + k * 0.57), y, -0.47), iron, rot=(-90, 0, 0), seg=8)
        for y in (1.6, 8.7):
            a.box((2.6, 0.3, 0.06), (s * 2.2, y, -0.39), iron, bevel=0.02)
            a.ball((0.44, 0.44, 0.08), (s * 0.95, y, -0.39), iron, seg=12)
        a.box((0.34, 1.3, 0.06), (s * 0.4, 4.6, -0.4), brass, bevel=0.02)
        a.tube([(s * 0.4, 5.0, -0.42), (s * 0.4, 5.0, -0.7), (s * 0.4, 4.3, -0.7), (s * 0.4, 4.3, -0.42)], 0.13, brass, 10, 2)
        ring = [(s * 1.78 + 0.36 * math.sin(t), 6.35 - 0.36 * math.cos(t), -0.56) for t in [k * math.pi / 8 for k in range(16)]]
        a.tube(ring, 0.1, iron, 8, closed=True)
        a.ball((0.4, 0.4, 0.3), (s * 1.78, 6.72, -0.46), iron, seg=12)


@meuble("Neon", tex=512)
def neon(a):
    """Réglette de tube fluorescent : tôle pliée émaillée, douilles, chaînettes (dessus à 0)."""
    enamel, dark = a.mat("email", (150, 152, 142)), a.mat("fonte", (40, 40, 40))
    a.box((5.0, 0.16, 0.5), (0, -0.1, 0), enamel, bevel=0.04)
    for s in (-1, 1):
        a.box((5.0, 0.05, 0.42), (0, -0.2, s * 0.38), enamel, rot=(s * 26, 0, 0), bevel=0.012)
    for x in (-2.36, 2.36):
        a.box((0.2, 0.42, 0.3), (x, -0.36, 0), enamel, bevel=0.04)
        a.cyl(0.1, 0.27, (x * 0.965, -0.45, 0), dark, axis="x", seg=12)
        a.box((0.06, 0.32, 1.0), (x * 1.045, -0.18, 0), enamel, bevel=0.015)


@meuble("Ampoule", tex=512)
def ampoule(a):
    """Douille de laiton et abat-jour de tôle émaillée d'une ampoule pendue (centre de l'ampoule à 0)."""
    enamel, brass, black = a.mat("email", (58, 72, 62)), a.mat("laiton", LAITON), a.mat("caoutchouc", (24, 22, 20))
    a.lathe([(1.05, 0.05), (1.08, 0.08), (0.95, 0.2), (0.6, 0.45), (0.26, 0.62), (0.2, 0.8), (0.0, 0.84), (0.0, 0.78), (0.17, 0.75), (0.23, 0.58), (0.58, 0.4), (0.92, 0.16), (1.02, 0.05)], (0, 0, 0), enamel, seg=28, caps=False)
    a.cyl(0.32, 0.26, (0, 0.42, 0), brass, seg=14)
    a.cyl(0.24, 0.16, (0, 0.92, 0), black, seg=10)


# -------------------------------------------------------------------------- lancement


def preview(key, folder):
    """Dessine le FBX relu avec ses textures, comme Roblox le montrera (trois quarts)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    objs = atelier_scene(key)
    scene = bpy.context.scene
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in objs:
        for v in o.data.vertices:
            w = o.matrix_world @ v.co
            lo, hi = Vector(map(min, lo, w)), Vector(map(max, hi, w))
    r, t = (hi - lo).length / 2, (lo + hi) / 2
    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    cam.data.angle = math.radians(32)
    way = Vector((-0.6, 1, 0.42)).normalized()
    cam.location = t + way * r / math.sin(math.radians(16)) * 0.98
    cam.rotation_euler = (-way).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(cam)
    scene.camera = cam
    for loc, energy, size, color in (
        (way * 2.2 * r + Vector((-1.2 * r, 0, 1.1 * r)), 42, 1.0, (1, 0.95, 0.86)),
        (Vector((1.8, 0.3, 0.9)) * r, 22, 1.5, (0.72, 0.82, 1)),
        (Vector((0.2, -1.6, 1.6)) * r, 30, 1.2, (0.9, 0.95, 1)),
    ):
        light = bpy.data.lights.new("L", "AREA")
        light.energy, light.size, light.color = energy * r * r, size * r, color
        o = bpy.data.objects.new("L", light)
        o.location = t + loc
        o.rotation_euler = (-loc).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(o)
    bpy.ops.mesh.primitive_plane_add(size=60 * r, location=(t.x, t.y, lo.z))
    ground = bpy.data.materials.new("Sol")
    ground.use_nodes = True
    ground.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.09, 0.09, 0.1, 1)
    bpy.context.object.data.materials.append(ground)
    world = bpy.data.worlds.new("Monde")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.05, 0.05, 0.06, 1)
    scene.world = world
    scene.render.engine = "CYCLES"
    scene.cycles.samples, scene.cycles.use_denoising = 24, True
    scene.render.threads_mode, scene.render.threads = "FIXED", int(os.environ.get("MOUI_FILS", "2"))
    scene.render.resolution_x = scene.render.resolution_y = 480
    scene.view_settings.view_transform = "Standard"
    os.makedirs(folder, exist_ok=True)
    scene.render.filepath = os.path.join(folder, key + ".png")
    bpy.ops.render.render(write_still=True)


def atelier_scene(key):
    """Importe assets/models/decor/<clé>.fbx et lui remet ses textures complètes."""
    import json

    before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=os.path.join(atelier.MODELS, key + ".fbx"))
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    with open(os.path.join(atelier.MODELS, key + ".json"), encoding="utf-8") as file:
        sheet = json.load(file)
    for o in objs:
        maps = sheet["surfaces"].get(o.name.split(".")[0])
        if maps:
            o.data.materials.clear()
            o.data.materials.append(atelier.pbr_material(o.name, maps, sheet.get("alpha")))
    return objs


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", nargs="*")
    parser.add_argument("--apercu")
    parser.add_argument("--part", help="k/n : seulement la k-ième part sur n")
    parser.add_argument("--dessin", action="store_true", help="redessiner sans refabriquer")
    args = parser.parse_args()
    keys = args.only or list(MEUBLES)
    if args.part:
        k, n = (int(v) for v in args.part.split("/"))
        keys = keys[k - 1 :: n]
    for key in keys:
        build, options = MEUBLES[key]
        options = dict(options)
        finish = {k: options.pop(k) for k in ("tris", "samples") if k in options}
        if not args.dessin:
            workshop = Atelier(key, **options)
            build(workshop)
            workshop.finish(**{"tris": 12000, **finish})
        if args.apercu:
            preview(key, args.apercu)


if __name__ == "__main__":
    main()
    