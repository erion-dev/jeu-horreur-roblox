"""
Matériel médical de l'infirmerie (cinématique du réveil de Moui) fabriqué par script, même atelier
que tools/gen_meubles.py : respirateur à soufflet, moniteur cardiaque, pied à perfusion et son flacon,
masque moulé sur son visage, sangles de cuir, électrodes à poire, lampe d'alarme.

Repère : celui de chaque appareil dans src/shared/Infirmerie.luau (studs, devant vers -Z). Ce qui
bouge ou s'allume (écran, aiguille, voyant, cloche de verre, verre de l'alarme) reste une pièce à part.

  python3 tools/gen_infirmerie.py [--only Clé...] [--apercu dossier]
"""

import math
import os
import sys

import bpy  # isort: skip (avant mathutils)
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_meubles as base
from gen_meubles import DRAP, FONTE, LAITON, METAL, PAPIER
from gen_objets import CAOUTCHOUC, anneau

base.MEUBLES.clear()  # ce fichier a sa propre liste
meuble = base.meuble

EMAIL = (172, 168, 148)  # émail crème jauni
MARTELE = (104, 112, 108)  # tôle martelée gris-vert
BAKELITE = (24, 22, 21)
ENCRE = (44, 38, 36)


def roulette(a, at, turn=0.0, dia=0.4):
    """Roulette d'hôpital : fourche, bandage de caoutchouc, moyeu ; `at` : haut de la fourche."""
    steel, black = a.mat("acier", METAL), a.mat("caoutchouc", CAOUTCHOUC)
    m = Matrix.Translation(at) @ Matrix.Rotation(math.radians(turn), 4, "Y")
    h = at[1] - dia / 2
    a.cyl(0.06, 0.2, (0, -0.02, 0), steel, seg=12, bevel=0.015, base=m)
    for x in (-0.09, 0.09):
        a.box((0.035, h, 0.13), (x, -h / 2, 0.04), steel, bevel=0.012, base=m)
    r = dia / 2
    a.lathe([(r - 0.05, -0.05), (r, -0.035), (r, 0.035), (r - 0.05, 0.05)], (0, -h, 0.05), black, rot=(0, 0, 90), seg=20, base=m)
    a.cyl(0.13, dia * 0.42, (0, -h, 0.05), steel, axis="x", seg=12, bevel=0.015, base=m)
    a.cyl(0.24, 0.07, (0, -h, 0.05), steel, axis="x", seg=6, bevel=0.01, base=m)


def vis(a, x, y, z, mat, dia=0.06):
    """Tête de vis fendue sur une face avant."""
    a.cyl(0.025, dia, (x, y, z), mat, axis="z", seg=8, bevel=0.008)
    a.box((dia * 0.8, 0.012, 0.012), (x, y, z - 0.012), a.mat("fonte", FONTE), rot=(0, 0, a.rand(0, 180)), bevel=0)


def cadran(a, x, y, z, r, n=11, sweep=220):
    """Manomètre : lunette de laiton, fond de papier jauni, graduations (l'aiguille est à part)."""
    brass, paper, ink = a.mat("laiton", LAITON), a.mat("papier", (206, 192, 156)), a.mat("papier", ENCRE)
    a.lathe([(r, 0), (r + 0.04, 0.02), (r + 0.04, 0.07), (r - 0.01, 0.1), (r - 0.02, 0.05), (0, 0.05)], (x, y, z), brass, rot=(-90, 0, 0), seg=32)
    a.cyl(0.01, 2 * r - 0.05, (x, y, z - 0.055), paper, axis="z", seg=32, bevel=0)
    for k in range(n):
        t = math.radians(-sweep / 2 + sweep * k / (n - 1))
        long = 0.055 if k % 2 == 0 else 0.03
        d = r - 0.045 - long / 2
        a.box((0.012, long, 0.006), (x + d * math.sin(t), y + d * math.cos(t), z - 0.063), ink, rot=(0, 0, -math.degrees(t)), bevel=0)
    a.box((r * 0.7, 0.03, 0.006), (x, y - r * 0.45, z - 0.063), ink, bevel=0)


def bouton(a, x, y, z, dia, mat, steel, turn=0.0):
    """Bouton molette cannelé avec son repère."""
    a.cyl(0.03, dia * 1.25, (x, y, z), steel, axis="z", seg=20, bevel=0.008)
    r = dia / 2
    a.lathe([(r, 0), (r, 0.07), (r * 0.86, 0.1), (0, 0.1)], (x, y, z), mat, rot=(-90, 0, 0), seg=20)
    for k in range(10):
        t = 2 * math.pi * k / 10
        a.box((0.022, 0.022, 0.07), (x + r * math.cos(t), y + r * math.sin(t), z - 0.045), mat, rot=(0, 0, math.degrees(t)), bevel=0.006)
    t = math.radians(turn)
    a.box((0.014, r * 0.8, 0.008), (x + r * 0.45 * math.sin(t), y + r * 0.45 * math.cos(t), z - 0.102), a.mat("papier", PAPIER), rot=(0, 0, -turn), bevel=0)


# ------------------------------------------------------------------------------ respirateur


@meuble("Respirateur", tris=17000, tex=2048)
def respirateur(a):
    """Respirateur à soufflet des années 50 : meuble émaillé écaillé sur roulettes, tableau de
    bakélite, manomètre, vannes, bouteille d'oxygène sanglée, colonnettes autour de la cloche."""
    enamel, dark = a.mat("email", EMAIL), a.mat("fonte", FONTE)
    steel, brass = a.mat("acier", METAL), a.mat("laiton", LAITON)
    black, rubber = a.mat("faience", BAKELITE), a.mat("caoutchouc", CAOUTCHOUC)
    for x in (-0.68, 0.68):
        for z in (-0.52, 0.52):
            roulette(a, (x, 0.56, z), a.rand(-60, 60))
    a.box((1.8, 0.16, 1.5), (0, 0.64, 0), dark, bevel=0.04)
    a.box((1.86, 0.07, 1.56), (0, 0.73, 0), rubber, bevel=0.025)
    a.box((1.7, 2.24, 1.4), (0, 1.88, 0), enamel, bevel=0.13, seg=4)
    # Portes du bas : charnières, ouïes, loquet ; joints de tôle.
    for s in (-1, 1):
        a.box((0.74, 0.84, 0.05), (s * 0.39, 1.27, -0.7), enamel, bevel=0.03, seg=3)
        for k in range(4):
            a.box((0.44, 0.035, 0.05), (s * 0.4, 1.36 + k * 0.08, -0.725), enamel, rot=(28, 0, 0), bevel=0.01)
        for y in (0.98, 1.56):
            a.cyl(0.12, 0.05, (s * 0.78, y, -0.72), steel, seg=8, bevel=0.01)
    a.box((0.07, 0.2, 0.06), (0.07, 1.3, -0.74), steel, bevel=0.02)
    a.cyl(0.05, 0.1, (0.07, 1.3, -0.77), steel, axis="z", seg=10, bevel=0.015)
    for s in (-1, 1):  # flancs : ouïes
        for k in range(6):
            a.box((0.05, 0.035, 0.8), (s * 0.85, 1.15 + k * 0.09, 0.05), enamel, rot=(0, 0, s * 30), bevel=0.01)
    # Tableau.
    a.box((1.46, 1.02, 0.05), (0, 2.34, -0.7), steel, bevel=0.03)
    a.box((1.36, 0.92, 0.06), (0, 2.34, -0.72), black, bevel=0.025)
    cadran(a, 0.3, 2.4, -0.735, 0.27)
    bouton(a, -0.44, 2.1, -0.75, 0.19, black, steel, -40)
    bouton(a, -0.14, 2.1, -0.75, 0.15, black, steel, 65)
    for x in (0.12, 0.3, 0.48):
        a.cyl(0.03, 0.08, (x, 1.99, -0.755), steel, axis="z", seg=8, bevel=0.006)
        a.cyl(0.12, 0.03, (x, 2.01, -0.82), steel, rot=(70 if x == 0.3 else 110, 0, 0), seg=6, bevel=0.005)
    a.box((0.56, 0.12, 0.02), (-0.3, 2.35, -0.755), brass, bevel=0.005)
    for k, w in enumerate((0.4, 0.26)):
        a.box((w, 0.018, 0.006), (-0.3, 2.375 - k * 0.045, -0.768), a.mat("papier", ENCRE), bevel=0)
    a.lathe([(0.1, 0), (0.12, 0.02), (0.12, 0.04), (0.08, 0.05), (0, 0.05)], (0.58, 2.72, -0.735), brass, rot=(-90, 0, 0), seg=16)
    for x in (-0.64, 0.64):
        for y in (1.93, 2.75):
            vis(a, x, y, -0.755, steel)
    # Sortie du tuyau : raccord vissé de laiton et vanne à croisillon.
    a.lathe([(0.2, 0), (0.2, 0.05), (0.13, 0.07), (0.13, 0.12), (0.17, 0.13), (0.17, 0.2), (0.12, 0.22), (0.12, 0.24), (0, 0.24)], (-0.45, 2.75, -0.7), brass, rot=(-90, 0, 0), seg=18)
    for k in range(8):
        t = 2 * math.pi * k / 8
        a.box((0.03, 0.03, 0.06), (-0.45 + 0.17 * math.cos(t), 2.75 + 0.17 * math.sin(t), -0.865), brass, rot=(0, 0, math.degrees(t)), bevel=0.006)
    # Dessus : plateau, socle de la cloche, colonnettes, couvercle, tuyauterie.
    a.box((1.8, 0.12, 1.5), (0, 3.06, 0), steel, bevel=0.04)
    a.lathe([(0.74, 3.1), (0.74, 3.17), (0.69, 3.2), (0.66, 3.2), (0.66, 3.14), (0, 3.14)], (0, 0, 0), brass, seg=36)
    for k in range(3):
        t = 2 * math.pi * k / 3 + 0.52
        x, z = 0.73 * math.cos(t), 0.73 * math.sin(t)
        a.cyl(2.36, 0.055, (x, 4.3, z), steel, seg=8, bevel=0.01)
        for y in (3.16, 5.62):
            a.cyl(0.07, 0.13, (x, y, z), brass, seg=6, bevel=0.012)
    a.lathe([(0.66, 5.4), (0.8, 5.42), (0.82, 5.47), (0.8, 5.52), (0.5, 5.58), (0.2, 5.64), (0.2, 5.72), (0.13, 5.75), (0, 5.75)], (0, 0, 0), steel, seg=36)
    anneau(a, (0, 5.83, 0), 0.1, 0.045, brass, "z")
    a.tube([(0.4, 5.55, 0.2), (0.42, 5.78, 0.24), (0.55, 5.9, 0.5), (0.72, 5.7, 0.8), (0.76, 5.0, 0.86), (0.76, 3.6, 0.86), (0.7, 3.12, 0.62)], 0.1, brass, 8, 4)
    # Barre de poussée.
    a.tube([(-0.74, 3.08, 0.66), (-0.74, 3.36, 0.82), (-0.62, 3.46, 0.88), (0.42, 3.46, 0.88), (0.54, 3.36, 0.82), (0.54, 3.08, 0.66)], 0.09, steel, 8, 3)
    # Bouteille d'oxygène sanglée au flanc.
    paint = a.mat("tole", (58, 66, 62))
    a.lathe([(0.16, 0.76), (0.2, 0.8), (0.2, 2.2), (0.17, 2.34), (0.09, 2.42), (0.09, 2.5), (0, 2.5)], (-1.08, 0, 0.25), paint, seg=20)
    a.box((0.3, 0.08, 0.5), (-0.98, 0.75, 0.25), dark, bevel=0.02)
    for y in (1.15, 1.95):
        a.lathe([(0.207, -0.05), (0.215, -0.04), (0.215, 0.04), (0.207, 0.05)], (-1.08, y, 0.25), a.mat("cuir", (74, 48, 32)), seg=20, caps=False)
        a.box((0.1, 0.09, 0.12), (-0.88, y, 0.25), steel, bevel=0.015)
    a.cyl(0.13, 0.12, (-1.08, 2.56, 0.25), brass, seg=6, bevel=0.015)
    a.cyl(0.05, 0.24, (-1.08, 2.66, 0.25), a.mat("tole", (138, 40, 32)), seg=8, bevel=0.015)
    a.tube([(-1.08, 2.55, 0.19), (-1.08, 2.62, -0.05), (-1.05, 2.9, -0.2), (-0.9, 3.0, -0.2), (-0.8, 2.8, -0.2)], 0.06, brass, 6, 4)


@meuble("Soufflet", tris=7000, tex=1024)
def soufflet(a):
    """Soufflet de caoutchouc à dix plis (Infirmerie l'étire en hauteur), disque d'acier dessus."""
    rubber, steel = a.mat("cuir", (52, 44, 38), wear=0.9), a.mat("acier", METAL)
    folds, h = 10, 1.4
    profile = [(0.44, 0.0)]
    for k in range(folds):
        y = 0.03 + (h - 0.06) * k / folds
        d = (h - 0.06) / folds
        profile += [(0.43, y), (0.5, y + 0.36 * d), (0.525, y + 0.5 * d), (0.5, y + 0.64 * d)]
    profile += [(0.43, h - 0.03), (0.44, h)]
    skin = a.lathe(profile, (0, 0, 0), rubber, seg=36)
    a.wobble(skin, 0.012, 3)
    a.lathe([(0.46, h - 0.02), (0.48, h), (0.48, h + 0.05), (0.44, h + 0.07), (0.12, h + 0.07), (0.1, h + 0.14), (0, h + 0.14)], (0, 0, 0), steel, seg=30)


# --------------------------------------------------------------------------------- moniteur


@meuble("Moniteur", tris=15000, tex=2048)
def moniteur(a):
    """Oscilloscope cardiaque des années 60 sur pied roulant : coffret de tôle martelée, visière,
    boutons, ouïes, poignée (l'écran est à part)."""
    case, dark = a.mat("tole", MARTELE), a.mat("fonte", FONTE)
    steel, black = a.mat("acier", METAL), a.mat("faience", BAKELITE)
    paper, ink = a.mat("papier", PAPIER), a.mat("papier", ENCRE)
    for k in range(4):
        turn = Matrix.Rotation(math.radians(45 + 90 * k), 4, "Y")
        a.tube([(0.0, 0.5, 0), (0.2, 0.42, 0), (0.62, 0.34, 0)], 0.13, dark, 10, 3, base=turn, dia2=0.09)
        x, z = 0.62 * math.cos(math.radians(45 + 90 * k)), -0.62 * math.sin(math.radians(45 + 90 * k))
        roulette(a, (x, 0.34, z), 30 * k, 0.24)
    a.lathe([(0.13, 0.3), (0.17, 0.36), (0.17, 0.56), (0.09, 0.66), (0.07, 0.7), (0.07, 2.5), (0.1, 2.52), (0.1, 2.74), (0.055, 2.78), (0.055, 4.05), (0.3, 4.08), (0.3, 4.14)], (0, 0, 0), steel, seg=16)
    a.cyl(0.16, 0.05, (0.15, 2.63, 0), steel, axis="x", seg=8, bevel=0.01)
    a.ball(0.14, (0.25, 2.63, 0), black, seg=10)
    a.box((0.7, 0.05, 0.6), (0, 4.1, 0.1), dark, bevel=0.015)
    # Coffret, arrière du tube, poignée.
    a.box((1.7, 1.3, 0.86), (0, 4.76, 0.06), case, bevel=0.1, seg=4)
    a.box((1.3, 1.0, 0.5), (0, 4.76, 0.66), case, bevel=0.14, seg=4)
    a.cyl(0.24, 0.5, (0, 4.76, 0.98), black, axis="z", seg=20)
    for s in (-1, 1):
        for k in range(7):
            a.box((0.05, 0.04, 0.5), (s * 0.85, 4.46 + k * 0.1, 0.1), dark, rot=(0, 0, s * 25), bevel=0.01)
        a.box((0.14, 0.08, 0.1), (s * 0.5, 5.43, 0.06), steel, bevel=0.02)
    a.tube([(-0.5, 5.44, 0.06), (-0.48, 5.6, 0.06), (-0.36, 5.66, 0.06), (0.36, 5.66, 0.06), (0.48, 5.6, 0.06), (0.5, 5.44, 0.06)], 0.09, black, 10, 3)
    # Façade : cadre de l'écran, visière, boutons, prises.
    a.box((1.6, 1.2, 0.04), (0, 4.76, -0.375), steel, bevel=0.015)
    for y, t in ((5.31, 0.06), (4.33, 0.06)):
        a.box((1.42, t, 0.12), (0, y, -0.42), black, bevel=0.025)
    for x in (-0.68, 0.68):
        a.box((0.06, 1.04, 0.12), (x, 4.82, -0.42), black, bevel=0.025)
    a.box((1.5, 0.045, 0.34), (0, 5.36, -0.52), case, rot=(-6, 0, 0), bevel=0.015)
    for s in (-1, 1):
        a.prism([(-0.36, 5.38), (-0.36, 4.75), (-0.69, 5.38)], 0.04, (s * 0.74, 0, 0), case, rot=(0, -90, 0), bevel=0.01)
    for k, turn in enumerate((-60, 20, 110, -15)):
        bouton(a, -0.6 + k * 0.22, 4.22, -0.395, 0.11, black, steel, turn)
    a.lathe([(0.06, 0), (0.06, 0.05), (0.04, 0.07), (0, 0.07)], (0.32, 4.22, -0.395), a.mat("faience", (150, 34, 26)), rot=(-90, 0, 0), seg=12)
    a.box((0.34, 0.1, 0.015), (0.58, 4.22, -0.4), paper, bevel=0.004)
    for k, w in enumerate((0.26, 0.18)):
        a.box((w, 0.014, 0.006), (0.58, 4.24 - k * 0.035, -0.41), ink, bevel=0)
    for x in (-0.76, 0.76):
        for y in (4.2, 5.32):
            vis(a, x, y, -0.4, steel, 0.05)
    a.box((0.06, 0.4, 0.4), (0.86, 4.3, -0.05), black, bevel=0.02)
    for y in (4.2, 4.3, 4.4):
        a.lathe([(0.05, 0), (0.05, 0.06), (0.035, 0.07), (0, 0.07)], (0.88, y, -0.05), a.mat("laiton", LAITON), rot=(0, 0, -90), seg=10)
    a.tube([(0.3, 4.6, 0.85), (0.35, 4.2, 1.05), (0.2, 3.0, 0.5), (0.1, 1.6, 0.15), (0.12, 0.7, 0.15), (0.3, 0.1, 0.5)], 0.06, a.mat("caoutchouc", CAOUTCHOUC), 6, 5)


# --------------------------------------------------------------------------------- perfusion


@meuble("PiedPerfusion", tris=8000, tex=1024)
def pied_perfusion(a):
    """Pied à perfusion chromé piqué de rouille : quatre branches, colonne à coulisse, crochets."""
    steel, dark = a.mat("acier", METAL), a.mat("fonte", FONTE)
    for k in range(4):
        t = math.radians(45 + 90 * k)
        c, s = math.cos(t), -math.sin(t)
        a.tube([(0, 0.52, 0), (c * 0.3, 0.42, s * 0.3), (c * 0.7, 0.24, s * 0.7), (c * 0.85, 0.22, s * 0.85)], 0.11, dark, 8, 3, dia2=0.08)
        roulette(a, (c * 0.83, 0.24, s * 0.83), 40 * k, 0.17)
    a.lathe([(0.1, 0.34), (0.14, 0.4), (0.14, 0.6), (0.08, 0.68), (0.06, 0.72), (0.06, 3.7), (0.09, 3.72), (0.09, 3.95), (0.035, 4.0), (0.035, 6.45), (0.06, 6.47), (0.06, 6.55), (0, 6.58)], (0, 0, 0), steel, seg=14)
    a.cyl(0.14, 0.04, (0.14, 3.84, 0), steel, axis="x", seg=8, bevel=0.008)
    for r in (0, 60, 120):
        a.box((0.05, 0.26, 0.05), (0.23, 3.84, 0), dark, rot=(r, 0, 0), bevel=0.015)
    for s in (-1, 1):
        a.tube([(0, 6.5, 0), (s * 0.2, 6.56, 0), (s * 0.34, 6.5, 0), (s * 0.38, 6.38, 0), (s * 0.43, 6.36, 0), (s * 0.48, 6.42, 0), (s * 0.49, 6.5, 0)], 0.045, steel, 8, 4)


@meuble("FlaconPerfusion", tris=9000, tex=1024)
def flacon(a):
    """Flacon de verre renversé dans son étrier de fil, étiquette tachée, compte-gouttes ;
    origine : le crochet, le tout pend dessous."""
    glass, liquid = a.mat("faience", (120, 118, 92)), a.mat("faience", (124, 88, 30))
    steel, rubber = a.mat("acier", METAL), a.mat("caoutchouc", (120, 52, 40))
    anneau(a, (0, -0.02, 0), 0.05, 0.022, steel, "z", 12, 6)
    a.lathe([(0.0, -0.18), (0.17, -0.18), (0.22, -0.21), (0.235, -0.27), (0.235, -0.4)], (0, 0, 0), glass, seg=28, caps=False)
    a.lathe([(0.235, -0.4), (0.235, -0.72), (0.2, -0.8), (0.1, -0.86), (0.08, -0.88), (0.08, -0.93), (0.1, -0.94), (0.1, -0.98), (0.0, -0.98)], (0, 0, 0), liquid, seg=28, caps=False)
    paper, ink = a.mat("papier", (186, 172, 136)), a.mat("papier", ENCRE)

    def label(u, v):
        t = math.radians(-150 + 120 * u)
        return (0.242 * math.cos(t), -0.66 + 0.3 * v, 0.242 * math.sin(t))

    a.surface(label, 14, 2, paper, 0.006)
    for k in range(4):
        w = (0.8, 0.6, 0.72, 0.4)[k]

        def line(u, v, k=k, w=w):
            t = math.radians(-90 - 50 * w + 100 * w * u)
            return (0.247 * math.cos(t), -0.45 - 0.055 * k + 0.016 * v, 0.247 * math.sin(t))

        a.surface(line, 8, 1, ink, 0.004)
    for t in (0, 90, 180, 270):
        c, s = math.cos(math.radians(t + 20)), math.sin(math.radians(t + 20))
        a.tube([(0, -0.07, 0), (c * 0.14, -0.12, s * 0.14), (c * 0.255, -0.24, s * 0.255), (c * 0.258, -0.72, s * 0.258), (c * 0.2, -0.83, s * 0.2)], 0.018, steel, 5, 3)
    for y, r in ((-0.3, 0.258), (-0.7, 0.258), (-0.83, 0.2)):
        anneau(a, (0, y, 0), r, 0.018, steel, "y", 28, 5)
    a.lathe([(0.105, -0.93), (0.115, -0.95), (0.115, -1.0), (0.05, -1.02), (0, -1.02)], (0, 0, 0), rubber, seg=16)
    a.lathe([(0.03, -1.0), (0.055, -1.03), (0.055, -1.12), (0.02, -1.16), (0, -1.16)], (0, 0, 0), glass, seg=12)


# ------------------------------------------------------------------------- ce qu'il a sur lui

BOUCHE = Vector((0, 7.2, -1.62))  # Cinematique.MASK_POINT : centre du masque (repère de Moui)


def visage():
    """Son visage et son cou (assets/models/MouiBarley.fbx) dans le repère du modèle."""
    import apercu_moui

    avant = set(bpy.data.objects)
    _, morceaux = apercu_moui.charger(False)
    verts, faces = [], []
    for o in morceaux:
        if o.name.split(".")[0] in ("Visage", "Corps"):
            debut = len(verts)
            verts += [Vector((-p.x, p.z, p.y)) for p in (o.matrix_world @ v.co for v in o.data.vertices)]
            faces += [[debut + i for i in p.vertices] for p in o.data.polygons]
    arbre = BVHTree.FromPolygons(verts, faces)
    for o in set(bpy.data.objects) - avant:
        bpy.data.objects.remove(o, do_unlink=True)
    return arbre


@meuble("MasqueRespirateur", tris=9000, tex=1024)
def masque(a):
    """Masque de caoutchouc moulé sur son nez et sa bouche : bourrelet, coque, raccord de laiton,
    harnais de cuir qui fait le tour du crâne. Origine : BOUCHE."""
    face = visage()
    rubber, brass = a.mat("caoutchouc", (34, 32, 30), rough=0.5), a.mat("laiton", LAITON)
    leather, steel = a.mat("cuir", (84, 54, 34)), a.mat("acier", METAL)

    def front(x, y):
        """Peau sous le point (x, y), vue de face."""
        hit = face.ray_cast(Vector((x, y, -6)), Vector((0, 0, 1)))[0]
        return hit.z if hit else -1.1

    def rim(t):
        """Bord du masque : de l'arête du nez (étroit, les yeux restent libres) au menton."""
        c, s = math.cos(t), math.sin(t)
        x = 0.34 * c * (1 - 0.74 * max(s, 0) ** 1.3)
        y = 7.14 + (0.29 * s if s > 0 else 0.32 * s)
        return Vector((x, y, front(x, y)))

    n = 40
    pts = [rim(2 * math.pi * k / n) for k in range(n)]
    for _ in range(3):  # le bourrelet ne suit pas chaque ride
        pts = [Vector((p.x, p.y, (pts[k - 1].z + 2 * p.z + pts[(k + 1) % n].z) / 4)) for k, p in enumerate(pts)]
    a.tube([tuple(p - BOUCHE + Vector((0, 0, -0.02))) for p in pts], 0.13, rubber, 10, closed=True)
    a.tube([tuple((p - BOUCHE) * 0.9 + Vector((0, 0, -0.09))) for p in pts], 0.07, rubber, 8, closed=True)
    tip = Vector((0, 7.08, min(p.z for p in pts) - 0.2)) - BOUCHE  # devant la bouche

    def shell(u, v):
        p = (pts[round(u * n) % n] - BOUCHE) * 0.93 + Vector((0, 0, -0.05))
        t = 2 * math.pi * u
        q = tip + Vector((0.13 * math.cos(t), 0.13 * math.sin(t), 0))
        out = p.lerp(q, v)
        out.z = p.z + (q.z - p.z) * math.sin(v * math.pi / 2) ** 0.8  # bombé
        grow = 1 + 0.16 * math.sin(math.pi * v)
        out.x, out.y = tip.x + (out.x - tip.x) * grow, tip.y + (out.y - tip.y) * grow
        return tuple(out)

    a.surface(shell, n, 9, rubber, 0.03)
    m = Matrix.Translation(tip) @ Matrix.Rotation(math.radians(-90), 4, "X")  # axe vers l'avant
    a.lathe([(0.17, -0.03), (0.18, 0.0), (0.18, 0.04), (0.14, 0.06), (0.12, 0.09), (0.12, 0.14), (0.15, 0.15), (0.15, 0.2), (0.12, 0.22), (0, 0.22)], (0, 0, 0), brass, seg=20, base=m)
    for k in range(6):
        t = 2 * math.pi * k / 6
        a.cyl(0.03, 0.035, (0.155 * math.cos(t), 0.045, 0.155 * math.sin(t)), steel, seg=6, bevel=0.006, base=m)
    for s in (-1, 1):  # soupapes de côté
        a.lathe([(0.075, 0), (0.08, 0.02), (0.08, 0.05), (0.06, 0.07), (0, 0.07)], (tip.x + s * 0.21, tip.y + 0.13, tip.z + 0.13), brass, rot=(-62, 0, -s * 42), seg=14)
    print("Infirmerie.Mask.Inlet :", [round(v, 3) for v in tip + Vector((0, 0, -0.22))])

    # Harnais : deux sangles de chaque côté, plaquées sur les joues, jointes derrière le crâne.
    axis = Vector((0, 0, -1.08))

    def around(deg, y):
        """Peau à l'angle `deg` (0 = devant, 90 = sa droite, 180 = derrière), à la hauteur y."""
        t = math.radians(deg)
        d = Vector((math.sin(t), 0, -math.cos(t)))
        hit = face.ray_cast(Vector((axis.x, y, axis.z)) + d * 0.8, -d)[0]
        return (hit if hit else Vector((axis.x, y, axis.z)) + d * 0.55), d

    def strap(y0, y1, start, lift):
        rows = []
        for k in range(49):
            deg = start + (360 - 2 * start) * k / 48
            u = 1 - abs(deg - 180) / (180 - start)
            rows.append((deg, y0 + (y1 - y0) * u ** 0.8))
        path = []
        for deg, y in rows:
            p, d = around(deg, y)
            path.append((p + d * lift, d))
        for _ in range(4):
            path = [path[0]] + [((path[k - 1][0] + path[k][0] * 2 + path[k + 1][0]) / 4, path[k][1]) for k in range(1, len(path) - 1)] + [path[-1]]

        def band(u, v):
            p, d = path[round(u * 48)]
            return tuple(p - BOUCHE + Vector((0, (v - 0.5) * 0.13, 0)) + d * 0.012 * math.sin(math.pi * v))

        a.surface(band, 48, 3, leather, 0.035)
        for k in (3, 45):
            p, d = path[k]
            turn = Matrix.Translation(p + d * 0.03 - BOUCHE) @ (-d).to_track_quat("Z", "Y").to_matrix().to_4x4()
            for x in (-0.05, 0.05):
                a.box((0.022, 0.19, 0.022), (x, 0, 0), brass, bevel=0.006, base=turn)
            for y in (-0.085, 0.085):
                a.box((0.12, 0.022, 0.022), (0, y, 0), brass, bevel=0.006, base=turn)
            a.box((0.1, 0.018, 0.018), (0, 0, -0.018), steel, bevel=0.004, base=turn)

    strap(7.27, 7.62, 27, 0.035)
    strap(7.04, 7.2, 25, 0.035)
    p, d = around(180, 7.4)
    a.box((0.1, 0.5, 0.04), tuple(p + d * 0.06 - BOUCHE), leather, bevel=0.012)


def laniere(a, bout):
    """Maillon de sangle (0,5 stud, mis bout à bout par Infirmerie) : cuir épais, bords lustrés, deux
    coutures ; `bout` : l'extrémité arrachée, vers +X."""
    leather, thread = a.mat("cuir", (72, 44, 28)), a.mat("lin", DRAP)
    hole = a.mat("fonte", (18, 14, 12))
    tear = [a.rand(0.02, 0.2) for _ in range(13)]

    def band(u, v):
        end = 0.25 - (tear[min(12, round(v * 12))] * max(0, (u - 0.5) / 0.5) if bout else 0)
        return (-0.25 + (end + 0.25) * u, 0.02 * (1 - (2 * v - 1) ** 6), (v - 0.5) * 0.42)

    a.surface(band, 8, 12, leather, 0.055)
    for z in (-0.165, 0.165):
        for k in range(3 if bout else 6):
            a.box((0.055, 0.014, 0.016), (-0.21 + k * 0.084, 0.022, z), thread, bevel=0)
    a.cyl(0.012, 0.06, (-0.1 if bout else 0, 0.022, 0), hole, seg=10, bevel=0)


@meuble("Sangle", tris=900, tex=512)
def sangle(a):
    laniere(a, False)


@meuble("SangleBout", tris=900, tex=512)
def sangle_bout(a):
    laniere(a, True)


@meuble("BoucleSangle", tris=1800, tex=512)
def boucle(a):
    """Boucle de laiton à ardillon et son passant de cuir."""
    brass, leather = a.mat("laiton", LAITON), a.mat("cuir", (72, 44, 28))
    a.tube([(-0.16, 0.05, -0.27), (0.16, 0.05, -0.27), (0.18, 0.05, -0.22), (0.18, 0.05, 0.22), (0.16, 0.05, 0.27), (-0.16, 0.05, 0.27), (-0.18, 0.05, 0.22), (-0.18, 0.05, -0.22)], 0.06, brass, 8, 2, closed=True)
    a.tube([(0, 0.06, -0.27), (0, 0.06, 0.27)], 0.05, brass, 8)
    a.tube([(0, 0.09, 0), (0.12, 0.1, 0), (0.21, 0.08, 0)], 0.045, brass, 8, 2)
    a.box((0.12, 0.13, 0.48), (-0.36, 0.03, 0), leather, bevel=0.02)


@meuble("Electrode", tris=1800, tex=512)
def electrode(a):
    """Électrode à poire : ventouse nickelée, poire de caoutchouc rouge, borne du fil ; la peau est
    à X = 0, elle dépasse vers +X."""
    steel, rubber = a.mat("inox", (176, 176, 172)), a.mat("caoutchouc", (112, 40, 32), rough=0.45)
    turn = Matrix.Rotation(math.radians(-90), 4, "Z")
    a.lathe([(0.15, -0.02), (0.16, 0.0), (0.13, 0.05), (0.06, 0.08), (0.05, 0.12), (0, 0.12)], (0, 0, 0), steel, seg=22, base=turn)
    a.lathe([(0.05, 0.1), (0.075, 0.12), (0.115, 0.2), (0.115, 0.26), (0.08, 0.33), (0, 0.35)], (0, 0, 0), rubber, seg=18, base=turn)
    a.cyl(0.12, 0.035, (0.09, 0.09, 0), a.mat("laiton", LAITON), seg=8, bevel=0.006)


@meuble("LampeAlarme", tris=6000, tex=1024)
def lampe_alarme(a):
    """Lampe d'alarme : platine et socle de fonte, cage de fil, gaine jusqu'au plafond (le verre rouge
    est à part, centré en (0, -0,05, -0,15))."""
    dark, steel, red = a.mat("fonte", FONTE), a.mat("acier", METAL), a.mat("tole", (120, 34, 28))
    a.box((0.86, 0.86, 0.06), (0, -0.05, 0.27), red, bevel=0.02)
    for x in (-0.34, 0.34):
        for y in (-0.39, 0.29):
            vis(a, x, y, 0.235, steel, 0.08)
    a.lathe([(0.38, 0), (0.38, 0.05), (0.35, 0.09), (0.35, 0.2), (0.33, 0.22), (0, 0.22)], (0, -0.05, 0.24), dark, rot=(-90, 0, 0), seg=26)
    for k in range(6):
        t = math.pi * k / 6
        c, s = math.cos(t), math.sin(t)
        pts = [(0.36, 0.06), (0.36, -0.14), (0.3, -0.36), (0.16, -0.49), (0, -0.53)]
        path = [(c * r, -0.05 + s * r, z) for r, z in pts] + [(-c * r, -0.05 - s * r, z) for r, z in pts[-2::-1]]
        a.tube(path, 0.03, steel, 6, 2)
    for r, z in ((0.365, -0.1), (0.31, -0.35)):
        anneau(a, (0, -0.05, z), r, 0.03, steel, "z", 28, 6)
    a.tube([(0, 0.3, 0.2), (0, 0.5, 0.2), (0, 1.9, 0.2)], 0.1, dark, 8)
    for y in (0.75, 1.6):
        a.box((0.24, 0.07, 0.08), (0, y, 0.24), steel, bevel=0.015)


if __name__ == "__main__":
    base.main()
