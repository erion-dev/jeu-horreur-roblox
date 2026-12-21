"""
Objets et décor du jeu fabriqués par script (suite de tools/gen_meubles.py, même atelier) :
fenêtres, groupe électrogène, téléphone, registre, pilier, rambarde, objets oubliés de
l'habillage (peluche, chaussures, manteaux...), tombes, arbres morts et balançoire du dehors.

Repère : celui de l'objet dans Map/Builder, Map/Habillage ou Map/Exterieur (studs). Objets
accrochés au mur : le mur est à Z = 0, l'objet dépasse vers -Z.

  python3 tools/gen_objets.py [--only Clé...] [--apercu dossier]
"""

import math
import os
import random
import sys

import bpy  # noqa: F401 (à charger avant mathutils)
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_meubles as base  # noqa: E402
from gen_meubles import BOIS, CLAIR, DRAP, FONTE, LAITON, METAL, PAPIER, ROUILLE, SOMBRE  # noqa: E402

base.MEUBLES.clear()  # ce fichier a sa propre liste
meuble = base.meuble

VERT_ARMEE = (74, 86, 62)
ROUGE = (138, 40, 32)
GRANIT = (112, 112, 108)
CAOUTCHOUC = (26, 26, 26)
LAINE = ((58, 56, 60), (74, 58, 44), (52, 62, 74), (86, 40, 36))


def anneau(a, center, radius, dia, mat, axis="z", seg=12, tube=6):
    """Anneau de fil autour de l'axe donné."""
    x, y, z = center
    pts = []
    for k in range(seg):
        c, s = radius * math.cos(2 * math.pi * k / seg), radius * math.sin(2 * math.pi * k / seg)
        pts.append({"z": (x + c, y + s, z), "x": (x, y + s, z + c), "y": (x + c, y, z + s)}[axis])
    return a.tube(pts, dia, mat, tube, closed=True)


def chaine(a, p0, p1, dia, mat, link=0.2):
    """Chaîne : maillons ovales alternés de p0 à p1."""
    p0, p1 = Vector(p0), Vector(p1)
    n = max(2, round((p1 - p0).length / (link * 0.72)))
    turn = (p1 - p0).to_track_quat("Y", "Z").to_matrix().to_4x4()
    for k in range(n):
        at = Matrix.Translation(p0.lerp(p1, (k + 0.5) / n)) @ turn @ Matrix.Rotation(math.pi / 2 * (k % 2), 4, "Y")
        pts = [(link * 0.3 * math.cos(t), link * 0.55 * math.sin(t), 0) for t in [i * math.pi / 4 for i in range(8)]]
        a.tube(pts, dia, mat, 5, closed=True, base=at)


# -------------------------------------------------------------------------- bâtiment


def fenetre(a, hang):
    """Fenêtre à petits bois dans l'épaisseur du mur (1 stud), volets de bois contre la façade,
    planches clouées dedans. Baie de 3,5 × 4,6 dont le bas est à 4,7."""
    dark, paint = a.mat("bois", SOMBRE), a.mat("ecaille", (168, 164, 150), along="y")
    stone, leaf = a.mat("pierre", (112, 108, 100)), a.mat("ecaille", (58, 72, 62), along="y")
    rust, nail = a.mat("rouille", ROUILLE), a.mat("fonte", (40, 38, 36))
    w, y0, y1, d = 3.5, 4.7, 9.3, 1.0
    hw, h, ym = w / 2, y1 - y0, (y0 + y1) / 2
    for s in (-1, 1):
        a.box((0.2, h, d), (s * (hw - 0.1), ym, d / 2), dark, bevel=0.02)
    for y in (y0 + 0.1, y1 - 0.1):
        a.box((w - 0.4, 0.2, d), (0, y, d / 2), dark, bevel=0.02)
    sw, sh, zc = w - 0.4, h - 0.4, d / 2
    # Deux vantaux : montants, traverses et petits bois moulurés, espagnolette.
    for s in (-1, 1):
        cx = s * sw / 4
        for x in (cx - sw / 4 + 0.1, cx + sw / 4 - 0.1):
            a.box((0.19, sh, 0.2), (x, ym, zc), paint, bevel=0.035)
        for y in (y0 + 0.31, y1 - 0.31):
            a.box((sw / 2 - 0.3, 0.22, 0.2), (cx, y, zc), paint, bevel=0.035)
        for k in (1, 2):
            a.box((sw / 2 - 0.3, 0.09, 0.15), (cx, y0 + 0.2 + k * sh / 3, zc), paint, bevel=0.03)
    a.box((0.13, sh, 0.1), (0, ym, zc - 0.13), paint, bevel=0.04)
    a.tube([(0, y0 + 0.35, zc - 0.22), (0, y1 - 0.35, zc - 0.22)], 0.06, nail, 6)
    a.box((0.07, 0.42, 0.06), (0.06, ym - 0.2, zc - 0.27), nail, rot=(0, 0, 12), bevel=0.02)
    # Chambranle mouluré et appui dedans.
    for s in (-1, 1):
        a.box((0.34, h + 0.62, 0.14), (s * (hw + 0.17), ym + 0.15, -0.07), dark, bevel=0.02)
        a.box((0.13, h + 0.62, 0.1), (s * (hw + 0.27), ym + 0.15, -0.16), dark, bevel=0.045)
    a.box((w + 0.9, 0.34, 0.16), (0, y1 + 0.17, -0.08), dark, bevel=0.03)
    a.box((w + 1.05, 0.12, 0.28), (0, y1 + 0.38, -0.13), dark, bevel=0.05)
    a.box((w + 1.0, 0.14, 0.62), (0, y0 - 0.07, -0.22), dark, bevel=0.05)
    a.box((w + 0.7, 0.24, 0.12), (0, y0 - 0.26, -0.06), dark, bevel=0.03)
    # Dehors : appui et linteau de pierre, volets à lames.
    a.box((w + 0.8, 0.3, 0.9), (0, y0 - 0.15, d + 0.25), stone, bevel=0.05)
    a.box((w + 0.8, 0.55, 0.6), (0, y1 + 0.275, d + 0.2), stone, bevel=0.05)
    for s in (-1, 1):
        at = Matrix.Translation((s * (hw + 0.95), ym, d + 0.47))
        if hang and s < 0:
            at = at @ Matrix.Translation((0, -0.35, 0)) @ Matrix.Rotation(math.radians(-9), 4, "Z")
        for x in (-0.76, 0.76):
            a.box((0.22, h + 0.2, 0.13), (x, 0, 0), leaf, bevel=0.02, base=at)
        for y in (-h / 2, 0.1, h / 2):
            a.box((1.4, 0.26, 0.12), (0, y, 0), leaf, bevel=0.02, base=at)
        n = 9
        for y0s, y1s in ((-h / 2 + 0.18, -0.05), (0.25, h / 2 - 0.16)):
            for k in range(n):
                if (k * 7 + (3 if s < 0 else 5)) % 13 == 4:
                    continue  # lame tombée
                y = y0s + (k + 0.5) * (y1s - y0s) / n
                a.box((1.34, 0.24, 0.035), (0, y, 0), leaf, rot=(38, 0, a.rand(-1.5, 1.5)), bevel=0, base=at)
        for y in (-h / 2 + 0.6, h / 2 - 0.6):
            a.box((1.5, 0.13, 0.04), (0, y, 0.09), rust, bevel=0.015, base=at)
    # Planches clouées en travers.
    plank = a.mat("planche", CLAIR)
    for i, y in enumerate((5.6, 7.1, 8.4)):
        turn = -12 if i == 1 else 6
        p = a.box((w + 0.9 + a.rand(-0.15, 0.15), 0.56, 0.13), (0, y, -0.33), plank, rot=(0, 0, turn), bevel=0.03)
        a.wobble(p, 0.04, 1.5, i)
        for s in (-1, 1):
            c, t = math.cos(math.radians(turn)), math.sin(math.radians(turn))
            for dy in (-0.12, 0.13):
                a.ball((0.09, 0.09, 0.05), (s * 1.98 * c - dy * t, y + s * 1.98 * t + dy * c, -0.41), nail, seg=6)


@meuble("Fenetre", tris=9000)
def fenetre_droite(a):
    fenetre(a, False)


@meuble("FenetreVolet", tris=9000, seed=4)
def fenetre_volet(a):
    fenetre(a, True)


@meuble("BattantSortie", tris=6000)
def battant_sortie(a):
    """Un battant de la porte de sortie : grosses planches, pentures forgées, clous (centre à
    l'origine : 3,45 × 9,5 × 0,5), les deux faces."""
    wood, iron = a.mat("bois", (92, 62, 40), along="y"), a.mat("rouille", (96, 66, 48))
    w, h = 3.45, 9.5
    n = 5
    for k in range(n):
        a.box((w / n - 0.03, h - a.rand(0, 0.05), 0.32), (-w / 2 + (k + 0.5) * w / n, 0, a.rand(-0.02, 0.02)), wood, bevel=0.05)
    for s in (-1, 1):
        for y in (-h / 2 + 2, h / 2 - 2):
            pts = [(-w / 2 + 0.05, y, s * 0.24), (0.9, y, s * 0.24)]
            a.box((2.75, 0.32, 0.07), (-w / 2 + 1.42, y, s * 0.2), iron, bevel=0.03)
            a.prism([(0, -0.2), (0.42, -0.05), (0.42, 0.05), (0, 0.2), (-0.08, 0)], 0.07, (w / 2 - 0.75, y, s * 0.2), iron, bevel=0.02)
            for k in range(4):
                a.ball((0.13, 0.13, 0.09), (-w / 2 + 0.35 + k * 0.72, y, s * 0.25), iron, seg=8)
            del pts
        a.box((w - 0.1, 0.5, 0.1), (0, 0.1, s * 0.19), wood, bevel=0.03)


@meuble("Planche", tris=1500, tex=512)
def planche_clouee(a):
    """Planche clouée en travers d'une porte (8,2 de long, centre à l'origine)."""
    plank, nail = a.mat("planche", CLAIR, along="x"), a.mat("fonte", (48, 44, 40))
    p = a.box((8.2, 0.7, 0.2), (0, 0, 0), plank, bevel=0.04, seg=1)
    a.subdivide(p, 0)
    a.wobble(p, 0.05, 1.2, 2)
    for x in (-3.75, -3.5, 3.5, 3.75):
        for s in (-1, 1):
            a.ball((0.11, 0.11, 0.06), (x, 0.13 if abs(x) > 3.6 else -0.14, s * 0.11), nail, seg=8)


@meuble("ChaineCadenas", tris=6000, tex=512)
def chaine_cadenas(a):
    """Chaîne tendue et gros cadenas rouillé de la sortie (X de -2,2 à 2,2, cadenas à -0,4)."""
    iron, rust = a.mat("fonte", (70, 66, 62)), a.mat("rouille", (120, 78, 50))
    brass = a.mat("laiton", LAITON)
    for x0, y0, x1, y1 in ((-2.2, 0.35, 0.0, -0.02), (0.0, -0.02, 2.2, 0.3), (-2.2, -0.35, 0.0, 0.05), (0.0, 0.05, 2.2, -0.4)):
        chaine(a, (x0, y0, 0), (x1, y1, 0), 0.075, iron, 0.3)
    a.box((0.62, 0.62, 0.3), (0, -0.55, -0.16), rust, bevel=0.07)
    a.box((0.42, 0.42, 0.04), (0, -0.55, -0.32), rust, bevel=0.015)
    a.tube([(-0.19, -0.3, -0.16), (-0.19, -0.05, -0.16), (0, 0.1, -0.16), (0.19, -0.05, -0.16), (0.19, -0.3, -0.16)], 0.11, iron, 8, 3)
    a.cyl(0.03, 0.2, (0, -0.5, -0.35), brass, axis="z", seg=12, bevel=0.01)
    a.box((0.05, 0.14, 0.02), (0, -0.53, -0.365), a.mat("fonte", (10, 10, 10)), bevel=0)


@meuble("Rambarde", tris=5000)
def rambarde(a):
    """Module de garde-corps (4 de long) : balustres tournés, lisse et main courante."""
    wood, dark = a.mat("bois", BOIS, along="y"), a.mat("bois", SOMBRE, along="x")
    profile = [(0.09, 0.5), (0.09, 0.85), (0.05, 0.92), (0.1, 1.05), (0.11, 1.35), (0.055, 1.9), (0.05, 2.35), (0.08, 2.45), (0.05, 2.55), (0.09, 2.62), (0.09, 3.3)]
    for k in range(5):
        a.lathe(profile, (-1.6 + k * 0.8, 0, 0), wood, seg=10)
    a.box((4.0, 0.22, 0.28), (0, 0.42, 0), dark, bevel=0.05)
    a.box((4.0, 0.16, 0.3), (0, 3.38, 0), dark, bevel=0.03)
    a.box((4.0, 0.2, 0.46), (0, 3.54, 0), dark, bevel=0.09, seg=3)


@meuble("PoteauRampe", tris=2500, tex=512)
def poteau_rampe(a):
    """Poteau de départ d'un garde-corps : fût tourné, pommeau."""
    wood = a.mat("bois", SOMBRE, along="y")
    a.box((0.46, 1.0, 0.46), (0, 0.5, 0), wood, bevel=0.04)
    a.lathe([(0.2, 1.0), (0.13, 1.1), (0.19, 1.3), (0.2, 1.7), (0.12, 2.5), (0.17, 2.6), (0.12, 2.7), (0.2, 2.8)], (0, 0, 0), wood, seg=16)
    a.box((0.46, 0.75, 0.46), (0, 3.2, 0), wood, bevel=0.04)
    a.box((0.56, 0.1, 0.56), (0, 3.62, 0), wood, bevel=0.03)
    a.lathe([(0.12, 3.66), (0.1, 3.74), (0.21, 3.92), (0.2, 4.08), (0.08, 4.22), (0, 4.25)], (0, 0, 0), wood, seg=16)


@meuble("Pilier", tris=9000)
def pilier(a):
    """Pilier du grand parloir : fût cannelé de bois sombre, piédestal, chapiteau sculpté
    (13 de haut)."""
    wood, gilt = a.mat("bois", (74, 50, 34), along="y"), a.mat("laiton", (140, 108, 58))
    a.box((2.1, 0.35, 2.1), (0, 0.175, 0), wood, bevel=0.05)
    a.box((1.95, 1.9, 1.95), (0, 1.25, 0), wood, bevel=0.05)
    for k in range(4):
        turn = Matrix.Rotation(k * math.pi / 2, 4, "Y")
        for x in (-0.68, 0.68):
            a.box((0.12, 1.5, 0.08), (x, 1.25, -0.99), wood, bevel=0.035, base=turn)
        for y in (0.56, 1.94):
            a.box((1.48, 0.12, 0.08), (0, y, -0.99), wood, bevel=0.035, base=turn)
    a.box((2.1, 0.16, 2.1), (0, 2.26, 0), wood, bevel=0.05)
    a.lathe([(0.95, 2.34), (1.0, 2.45), (0.86, 2.56), (0.84, 2.62), (0.9, 2.72), (0.76, 2.84)], (0, 0, 0), wood, seg=28)

    def shaft(u, v):
        t = u * 2 * math.pi
        r = 0.74 - 0.06 * v - 0.055 * abs(math.sin(t * 8)) ** 0.7
        return (r * math.cos(t), 2.8 + v * 8.4, r * math.sin(t))

    a.surface(shaft, 96, 4, wood)
    a.lathe([(0.7, 11.1), (0.8, 11.2), (0.7, 11.32), (0.72, 11.5), (0.98, 12.1), (1.02, 12.2)], (0, 0, 0), wood, seg=28)
    a.lathe([(0.74, 11.16), (0.82, 11.21), (0.74, 11.26)], (0, 0, 0), gilt, seg=28)
    for k in range(12):
        t = k * math.pi / 6
        c, s = math.cos(t), math.sin(t)
        a.tube([(c * 0.74, 11.4, s * 0.74), (c * 0.9, 11.85, s * 0.9), (c * 1.12, 12.08, s * 1.12), (c * 1.1, 11.92, s * 1.1)], 0.13, wood, 6, 3, dia2=0.05)
    a.box((2.1, 0.3, 2.1), (0, 12.3, 0), wood, bevel=0.06)
    a.box((2.3, 0.55, 2.3), (0, 12.72, 0), wood, bevel=0.09)


# -------------------------------------------------------------------------- meubles du jeu


@meuble("GenerateurChassis", tris=9000)
def generateur_chassis(a):
    """Châssis tubulaire, batterie, tableau de bord et câbles du groupe électrogène."""
    dark, black = a.mat("fonte", (58, 58, 58)), a.mat("caoutchouc", CAOUTCHOUC)
    red, steel, brass = a.mat("tole", ROUGE), a.mat("acier", METAL), a.mat("laiton", LAITON)
    for z in (-0.95, 0.95):
        a.box((5.8, 0.3, 0.12), (0, 0.15, z), dark, bevel=0.03)
        for y in (0.02, 0.28):
            a.box((5.8, 0.05, 0.3), (0, y, z), dark, bevel=0.015)
    for x in (-2.6, 2.6):
        a.box((0.3, 0.2, 2.2), (x, 0.17, 0), dark, bevel=0.03)
    for x in (-1.9, 1.9):
        for z in (-0.8, 0.8):
            a.lathe([(0.17, 0.28), (0.12, 0.38), (0.17, 0.44), (0.12, 0.5), (0.16, 0.56)], (x, 0, z), black, seg=12)
    for z in (-1.05, 1.05):
        a.tube([(-2.75, 0.2, z), (-2.75, 3.35, z), (-2.5, 3.6, z), (2.5, 3.6, z), (2.75, 3.35, z), (2.75, 0.2, z)], 0.16, dark, 10, 2)
    for x in (-2.5, 0, 2.5):
        a.tube([(x, 3.6, -1.05), (x, 3.6, 1.05)], 0.14, dark, 8)
    anneau(a, (0, 3.82, 0), 0.17, 0.08, steel, "z")
    # Batterie : bac à nervures, bouchons, bornes et câbles.
    a.box((0.9, 0.5, 0.55), (2.1, 0.55, -0.35), black, bevel=0.03)
    a.box((0.94, 0.08, 0.59), (2.1, 0.82, -0.35), black, bevel=0.02)
    for k in range(6):
        a.box((0.03, 0.42, 0.57), (1.73 + k * 0.15, 0.53, -0.35), black, bevel=0)
        a.cyl(0.05, 0.09, (1.76 + k * 0.137, 0.88, -0.35), red, seg=8, bevel=0.01)
    a.tube([(1.75, 0.9, -0.5), (1.7, 1.15, -0.5), (1.6, 1.25, 0.1), (1.5, 1.2, 0.9)], 0.08, red, 6, 3)
    a.tube([(2.45, 0.9, -0.5), (2.55, 1.2, -0.62), (2.45, 1.7, -0.75), (2.0, 1.85, -0.9)], 0.08, black, 6, 3)
    # Tableau de bord.
    panel = a.mat("tole", (62, 68, 62))
    for x in (0.65, 1.95):
        a.box((0.08, 0.5, 0.42), (x, 2.05, -0.82), dark, bevel=0.02)
    a.box((1.6, 0.95, 0.16), (1.3, 2.2, -0.99), panel, bevel=0.05)
    dial, glass = a.mat("papier", (210, 200, 170)), a.mat("fonte", (18, 18, 18))
    for x in (0.85, 1.4):
        a.lathe([(0.2, 0), (0.23, 0.02), (0.23, 0.07), (0.19, 0.08), (0.19, 0.05), (0, 0.05)], (x, 2.3, -1.06), brass, rot=(-90, 0, 0), seg=20)
        a.cyl(0.012, 0.37, (x, 2.3, -1.115), dial, axis="z", seg=20, bevel=0)
        for k in range(7):
            t = math.radians(-120 + k * 40)
            a.box((0.012, 0.05, 0.006), (x + 0.14 * math.sin(t), 2.3 + 0.14 * math.cos(t), -1.123), glass, rot=(0, 0, -math.degrees(t)), bevel=0)
        a.box((0.018, 0.15, 0.008), (x + 0.04, 2.34, -1.127), a.mat("email", (150, 30, 26)), rot=(0, 0, -38), bevel=0)
    a.box((1.0, 0.15, 0.03), (1.15, 2.6, -1.075), brass, bevel=0.01)
    a.cyl(0.08, 0.16, (1.85, 2.02, -1.09), steel, axis="z", seg=12, bevel=0.02)
    a.box((0.05, 0.2, 0.08), (1.85, 2.02, -1.15), steel, rot=(18, 0, 0), bevel=0.02)
    a.box((0.34, 0.2, 0.05), (0.8, 1.86, -1.08), glass, bevel=0.015)
    for x in (0.56, 2.04):
        for y in (1.79, 2.61):
            a.ball((0.07, 0.07, 0.04), (x, y, -1.075), steel, seg=6)


@meuble("GenerateurMoteur", tris=16000)
def generateur_moteur(a):
    """Moteur diesel à deux cylindres : bloc, ailettes, volant, lanceur, alternateur,
    réservoir, échappement (la poignée du lanceur reste à part : elle est tirée au jeu)."""
    paint, dark, steel = a.mat("tole", VERT_ARMEE), a.mat("fonte", (62, 60, 58)), a.mat("acier", METAL)
    red, rust, brass = a.mat("tole", ROUGE), a.mat("rouille", ROUILLE), a.mat("laiton", LAITON)
    black = a.mat("caoutchouc", CAOUTCHOUC)
    a.box((2.2, 1.5, 1.5), (-0.9, 1.3, 0.05), paint, bevel=0.12, seg=3)
    a.box((2.05, 0.4, 1.3), (-0.9, 0.62, 0.05), dark, bevel=0.1)
    for x in (-1.75, -1.2, -0.6, -0.05):
        for y in (0.75, 1.85):
            a.cyl(0.08, 0.13, (x, y, -0.71), steel, axis="z", seg=6, bevel=0.01)
    a.box((0.9, 0.7, 0.08), (-0.55, 1.25, -0.72), paint, bevel=0.03)
    for x in (-1.45, -0.4):
        a.cyl(1.0, 0.9, (x, 2.45, 0.05), dark, seg=20)
        for k in range(7):
            a.cyl(0.05, 1.28, (x, 2.08 + k * 0.125, 0.05), steel, seg=20, bevel=0.015)
        a.box((0.86, 0.24, 0.86), (x, 3.05, 0.05), paint, bevel=0.1, seg=3)
        for sx in (-0.32, 0.32):
            for sz in (-0.32, 0.32):
                a.cyl(0.08, 0.1, (x + sx, 3.19, 0.05 + sz), steel, seg=6, bevel=0.01)
        a.cyl(0.32, 0.12, (x + 0.25, 3.27, -0.2), brass, seg=8)
        a.tube([(x + 0.25, 3.42, -0.2), (x + 0.3, 3.55, 0.0), (x + 0.35, 3.3, 0.5), (x + 0.3, 2.2, 0.75)], 0.055, brass, 6, 4)
    # Volant ajouré, lanceur à cordon.
    a.lathe([(0.86, -0.13), (0.9, -0.1), (0.9, 0.1), (0.86, 0.13), (0.72, 0.13), (0.7, 0.05), (0.7, -0.05), (0.72, -0.13), (0.86, -0.13)], (-2.15, 1.35, 0.05), dark, rot=(0, 0, 90), seg=32, caps=False)
    for k in range(5):
        t = 2 * math.pi * k / 5
        a.tube([(-2.15, 1.35 + 0.15 * math.sin(t), 0.05 + 0.15 * math.cos(t)), (-2.15, 1.35 + 0.74 * math.sin(t + 0.25), 0.05 + 0.74 * math.cos(t + 0.25))], 0.15, dark, 8)
    a.cyl(0.42, 0.42, (-2.2, 1.35, 0.05), steel, axis="x", seg=16)
    a.lathe([(0.42, 0), (0.42, 0.18), (0.32, 0.3), (0.12, 0.34), (0.12, 0.4), (0, 0.4)], (-1.6, 1.55, -0.7), red, rot=(-90, 0, 0), seg=24)
    for k in range(8):
        t = k * math.pi / 4
        a.box((0.2, 0.05, 0.03), (-1.6 + 0.27 * math.cos(t), 1.55 + 0.27 * math.sin(t), -1.0), dark, rot=(0, 0, math.degrees(t)), bevel=0)
    a.tube([(-1.6, 1.55, -1.08), (-1.6, 1.55, -1.42)], 0.05, a.mat("jute", DRAP), 6)
    # Alternateur à ouïes, plaque du fabricant.
    a.lathe([(0.55, -0.98), (0.68, -0.9), (0.73, -0.8), (0.73, 0.8), (0.78, 0.86), (0.78, 1.02), (0.6, 1.08), (0.3, 1.1), (0, 1.1)], (1.3, 1.3, 0.05), red, rot=(0, 0, -90), seg=28)
    for k in range(14):
        t = 2 * math.pi * k / 14
        a.box((0.9, 0.05, 0.05), (1.2, 1.3 + 0.74 * math.sin(t), 0.05 + 0.74 * math.cos(t)), red, rot=(-math.degrees(t), 0, 0), bevel=0.015)
    for k in range(6):
        t = 2 * math.pi * k / 6
        a.box((0.03, 0.09, 0.3), (2.39, 1.3 + 0.38 * math.sin(t), 0.05 + 0.38 * math.cos(t)), dark, rot=(90 - math.degrees(t), 0, 0), bevel=0)
    a.box((0.6, 0.3, 0.04), (1.3, 1.45, -0.7), brass, bevel=0.01)
    for x in (0.55, 2.0):
        a.box((0.3, 0.5, 1.1), (x, 0.55, 0.05), dark, bevel=0.05)
    # Réservoir à sangles.
    a.box((2.3, 0.85, 1.3), (1.2, 2.55, 0.05), red, bevel=0.28, seg=4)
    a.box((2.36, 0.06, 1.36), (1.2, 2.52, 0.05), red, bevel=0.02)
    for x in (0.4, 2.0):
        a.box((0.14, 0.93, 1.38), (x, 2.55, 0.05), dark, bevel=0.03)
    a.lathe([(0.16, 0), (0.21, 0.03), (0.21, 0.14), (0.15, 0.18), (0, 0.18)], (1.8, 2.96, 0.2), steel, seg=14)
    a.cyl(0.08, 0.3, (0.9, 2.99, 0.2), brass, seg=16)
    a.tube([(0.1, 2.3, 0.35), (-0.05, 2.0, 0.55), (-0.1, 1.6, 0.8), (-0.3, 1.3, 0.8)], 0.11, black, 8, 4)
    # Échappement, filtre à air.
    a.tube([(-1.45, 2.5, 0.45), (-1.4, 2.55, 0.85), (-1.0, 2.6, 1.0)], 0.26, rust, 10, 3)
    a.tube([(-0.4, 2.5, 0.45), (-0.45, 2.55, 0.85), (-0.8, 2.6, 1.0)], 0.26, rust, 10, 3)
    a.lathe([(0.12, -0.8), (0.27, -0.7), (0.29, 0), (0.27, 0.7), (0.12, 0.8)], (-1.0, 2.6, 1.0), rust, rot=(0, 0, 90), seg=18)
    a.lathe([(0.3, 0), (0.3, 0.12), (0.26, 0.14), (0.26, 0.34), (0.3, 0.36), (0.33, 0.4), (0.33, 0.5), (0.2, 0.55), (0, 0.55)], (-0.35, 1.75, -0.7), dark, rot=(-90, 0, 0), seg=20)


@meuble("Jerrican", tris=2500, tex=512)
def jerrican(a):
    """Jerrican de 20 litres embouti, trois poignées, bec."""
    red, steel = a.mat("tole", (142, 40, 32)), a.mat("acier", METAL)
    a.box((0.55, 1.35, 1.0), (0, 0.675, 0), red, bevel=0.12, seg=3)
    for s in (-1, 1):
        for t in (-36, 36):
            a.box((0.05, 1.05, 0.12), (s * 0.27, 0.66, 0), red, rot=(t, 0, 0), bevel=0.025)
    for x in (-0.16, 0, 0.16):
        a.tube([(x, 1.33, -0.16), (x, 1.5, -0.1), (x, 1.5, 0.3), (x, 1.33, 0.38)], 0.07, red, 8, 3)
    a.cyl(0.22, 0.2, (0, 1.42, -0.37), steel, rot=(-18, 0, 0), seg=12)
    a.box((0.24, 0.05, 0.28), (0, 1.55, -0.38), steel, rot=(-18, 0, 0), bevel=0.02)


@meuble("Telephone", tris=6000, tex=512)
def telephone(a):
    """Téléphone de bakélite à cadran : combiné sur sa fourche, cordon tressé."""
    black, ivory = a.mat("faience", (20, 18, 17)), a.mat("faience", (206, 196, 168))
    chrome, cord = a.mat("inox", (170, 170, 170)), a.mat("jute", (40, 34, 30))
    outline = [(-0.42, 0.0), (0.42, 0.0), (0.42, 0.1), (0.24, 0.42), (0.12, 0.47), (-0.1, 0.47), (-0.2, 0.42), (-0.42, 0.14)]
    body = a.prism([(z, y) for z, y in outline], 1.0, (0, 0, 0.02), black, rot=(0, -90, 0), bevel=0.07)
    _ = body
    a.box((1.06, 0.06, 0.92), (0, 0.03, 0.02), black, bevel=0.025)
    slope = Matrix.Translation((0, 0.3, -0.25)) @ Matrix.Rotation(math.radians(38), 4, "X")
    a.lathe([(0.26, 0), (0.27, 0.03), (0.24, 0.05), (0, 0.05)], (0, 0, 0), chrome, seg=28, base=slope)
    a.lathe([(0.23, 0.05), (0.23, 0.065), (0, 0.065)], (0, 0, 0), ivory, seg=28, base=slope)
    a.lathe([(0.22, 0.075), (0.22, 0.095), (0, 0.095)], (0, 0, 0), black, seg=28, base=slope)
    for k in range(10):
        t = math.radians(-60 + k * 30)
        a.cyl(0.012, 0.075, (0.165 * math.cos(t), 0.098, 0.165 * math.sin(t)), ivory, seg=10, bevel=0, base=slope)
    a.cyl(0.02, 0.15, (0, 0.1, 0), ivory, seg=16, bevel=0.005, base=slope)
    a.tube([(0.2, 0.1, -0.1), (0.24, 0.15, -0.14), (0.27, 0.08, -0.17)], 0.03, chrome, 6, 2, base=slope)
    for x in (-0.36, 0.36):
        a.tube([(x * 0.6, 0.44, 0.18), (x, 0.52, 0.18), (x * 1.06, 0.62, 0.18)], 0.09, black, 8, 3)
        a.tube([(x, 0.53, 0.06), (x, 0.53, 0.3)], 0.07, black, 8)
    a.tube([(-0.5, 0.6, 0.18), (-0.3, 0.72, 0.18), (0, 0.76, 0.18), (0.3, 0.72, 0.18), (0.5, 0.6, 0.18)], 0.17, black, 12, 4)
    for x, r in ((-0.55, 12), (0.55, -12)):
        a.lathe([(0.1, 0.16), (0.13, 0.12), (0.19, 0.04), (0.2, 0.0), (0.17, -0.03), (0, -0.03)], (x, 0.5, 0.18), black, rot=(0, 0, r), seg=18)
    pts = [(-0.58, 0.48, 0.24), (-0.7, 0.2, 0.42), (-0.6, 0.05, 0.6), (-0.2, 0.04, 0.66), (0.1, 0.08, 0.5), (0.1, 0.12, 0.42)]
    a.tube(pts, 0.05, cord, 6, 5)


@meuble("Registre", tris=12000)
def registre(a):
    """Pupitre à signer : pied sculpté, tablette inclinée, gros livre ouvert, encrier et plume ;
    à côté, guéridon de fer avec sa lampe à huile (verre et flamme restent à part)."""
    dark, wood = a.mat("bois", SOMBRE), a.mat("bois", BOIS, along="y")
    a.box((2.8, 0.16, 2.2), (0, 0.08, 0.3), dark, bevel=0.05)
    a.box((2.4, 0.16, 1.8), (0, 0.24, 0.3), dark, bevel=0.06)
    a.box((1.1, 2.9, 1.1), (0, 1.75, 0.3), wood, bevel=0.03)
    a.box((1.42, 0.22, 1.42), (0, 0.42, 0.3), dark, bevel=0.08, seg=3)
    a.box((1.36, 0.18, 1.36), (0, 3.2, 0.3), dark, bevel=0.07, seg=3)
    for k in range(4):
        turn = Matrix.Translation((0, 0, 0.3)) @ Matrix.Rotation(k * math.pi / 2, 4, "Y")
        for x in (-0.4, 0.4):
            a.box((0.07, 2.2, 0.06), (x, 1.82, -0.56), dark, bevel=0.025, base=turn)
        for y in (0.74, 2.9):
            a.box((0.87, 0.07, 0.06), (0, y, -0.56), dark, bevel=0.025, base=turn)
        a.box((0.5, 1.8, 0.05), (0, 1.82, -0.555), wood, bevel=0.04, base=turn)
    top = Matrix.Translation((0, 3.55, 0.2)) @ Matrix.Rotation(math.radians(-18), 4, "X")
    for k in range(4):
        a.box((3.4, 0.18, 0.61), (0, a.rand(-0.008, 0.008), -0.93 + k * 0.62), dark, bevel=0.03, base=top)
    a.box((3.44, 0.26, 0.14), (0, 0.16, -1.24), dark, bevel=0.05, base=top)
    cover, page = a.mat("cuir", (108, 40, 34)), a.mat("papier", (200, 186, 150))
    a.box((3.0, 0.07, 2.05), (0, 0.13, 0), cover, bevel=0.025, base=top)
    a.tube([(0, 0.17, -1.0), (0, 0.17, 1.0)], 0.2, cover, 10, base=top)
    ink = a.mat("papier", (52, 44, 50))
    for s in (-1, 1):

        def leaf(u, v, s=s):
            x = u * 1.4
            y = 0.18 + 0.2 * math.sin(math.pi * min(1, u * 1.15 + 0.12)) * (1 - 0.45 * u)
            p = top @ Vector((s * x, y, (v - 0.5) * 1.88))
            return tuple(p)

        a.surface(leaf, 14, 4, page, 0.02)
        a.box((1.36, 0.1, 1.86), (s * 0.7, 0.2, 0), page, bevel=0.01, base=top)
        for i in range(7):
            w = a.rand(0.55, 1.05)
            u = 0.28 + w / 2 / 1.4
            slope = -s * math.degrees(math.atan(0.2 * math.pi * 1.0 * math.cos(math.pi * min(1, u * 1.15 + 0.12)) / 1.4)) * 0.8
            y = 0.197 + 0.2 * math.sin(math.pi * min(1, u * 1.15 + 0.12)) * (1 - 0.45 * u)
            a.box((w, 0.008, 0.035), (s * u * 1.4, y + 0.012, 0.72 - i * 0.24), ink, rot=(0, a.rand(-1, 1), -slope), bevel=0, base=top)
    a.box((0.12, 0.015, 1.1), (0.05, 0.3, -1.0), a.mat("lin", (150, 30, 26)), rot=(4, 0, 0), bevel=0, base=top)
    glass = a.mat("faience", (24, 28, 40))
    a.lathe([(0.17, 0), (0.19, 0.03), (0.19, 0.2), (0.1, 0.26), (0.1, 0.32), (0.13, 0.34), (0.08, 0.34), (0.08, 0.3), (0, 0.3)], (1.45, 0.1, 0.75), glass, seg=16, base=top)
    a.tube([(1.45, 0.3, 0.75), (1.4, 0.8, 0.82), (1.28, 1.35, 1.05)], 0.035, page, 6, 3, base=top)

    def feather(u, v):
        t = 0.25 + 0.75 * u
        c = Vector((1.45, 0.3, 0.75)).lerp(Vector((1.28, 1.35, 1.05)), t) + Vector((0.02, 0.03, 0)) * math.sin(t * 3)
        w = 0.13 * math.sin(math.pi * min(1, u * 0.9 + 0.1)) ** 0.6
        return tuple(top @ (c + Vector((0.5, 0.1, -0.85)) * (v - 0.5) * 2 * w))

    a.surface(feather, 12, 2, a.mat("papier", (214, 208, 192)), 0.012)
    # Guéridon et réservoir de la lampe.
    iron, brass = a.mat("fonte", FONTE), a.mat("laiton", LAITON)
    at = (-2.4, 0, 0.3)
    a.lathe([(0.09, 0.15), (0.05, 0.3), (0.05, 1.4), (0.1, 1.5), (0.05, 1.6), (0.05, 2.9), (0.12, 3.1)], at, iron, seg=10)
    for k in range(3):
        t = k * 2 * math.pi / 3 + 0.5
        c, s = math.cos(t), math.sin(t)
        a.tube([(-2.4, 0.7, 0.3), (-2.4 + c * 0.35, 0.45, 0.3 + s * 0.35), (-2.4 + c * 0.55, 0.06, 0.3 + s * 0.55), (-2.4 + c * 0.72, 0.1, 0.3 + s * 0.72)], 0.08, iron, 8, 3)
    a.lathe([(0.7, 3.12), (0.74, 3.16), (0.74, 3.22), (0.68, 3.27), (0, 3.27)], at, dark, seg=28)
    a.lathe([(0.3, 3.27), (0.3, 3.32), (0.14, 3.38), (0.2, 3.46), (0.34, 3.55), (0.34, 3.64), (0.2, 3.7), (0.2, 3.78), (0.25, 3.8), (0.25, 3.84), (0.1, 3.84)], at, brass, seg=24)


# -------------------------------------------------------------------------- habillage : murs


@meuble("CadreSimple", tris=2500, tex=512)
def cadre_simple(a):
    """Cadre mouluré vide (4 × 3, centre à l'origine, mur à Z = 0) : lièges, ardoises, enseignes."""
    wood, dark = a.mat("bois", BOIS, along="x"), a.mat("bois", BOIS, along="y")
    for s in (-1, 1):
        a.box((4.0, 0.17, 0.12), (0, s * 1.415, -0.06), wood, bevel=0.02)
        a.box((4.0, 0.08, 0.17), (0, s * 1.46, -0.085), wood, bevel=0.035)
        a.box((3.7, 0.05, 0.13), (0, s * 1.335, -0.065), wood, bevel=0.02)
        a.box((0.17, 2.68, 0.121), (s * 1.915, 0, -0.06), dark, bevel=0.02)
        a.box((0.08, 3.0, 0.171), (s * 1.96, 0, -0.085), dark, bevel=0.035)
        a.box((0.05, 2.65, 0.131), (s * 1.835, 0, -0.065), dark, bevel=0.02)


@meuble("Crucifix", tris=4000, tex=512)
def crucifix(a):
    """Crucifix de bois noirci (2 de haut, centre à l'origine) : embouts et couronne."""
    wood, brass = a.mat("bois", (58, 40, 28), along="y"), a.mat("laiton", (122, 98, 58))
    a.box((0.22, 2.0, 0.12), (0, 0, -0.06), wood, bevel=0.03)
    a.box((1.1, 0.22, 0.12), (0, 0.42, -0.061), a.mat("bois", (58, 40, 28), along="x"), bevel=0.03)
    for x, y in ((0, 0.98), (0, -0.98), (0.53, 0.42), (-0.53, 0.42)):
        a.box((0.27, 0.27, 0.14), (x, y, -0.07), brass, rot=(0, 0, 45), bevel=0.03)
    anneau(a, (0, 0.42, -0.13), 0.24, 0.035, brass, "z", 20)
    a.box((0.28, 0.13, 0.03), (0, 0.76, -0.13), brass, bevel=0.01)
    a.ball((0.16, 0.16, 0.08), (0, 0.42, -0.13), brass, seg=10)


@meuble("Patere", tris=3000, tex=512)
def patere(a):
    """Barre de patères murale (module de 1,2 : un crochet double), planche moulurée."""
    wood, iron = a.mat("bois", SOMBRE, along="x"), a.mat("fonte", FONTE)
    a.box((1.2, 0.45, 0.1), (0, 0, -0.05), wood, bevel=0.02)
    a.box((1.2, 0.08, 0.14), (0, 0.2, -0.07), wood, bevel=0.03)
    a.box((0.13, 0.32, 0.03), (0, 0, -0.115), iron, bevel=0.015)
    a.tube([(0, 0.08, -0.12), (0, 0.06, -0.28), (0, 0.14, -0.4), (0, 0.24, -0.38)], 0.055, iron, 8, 4)
    a.ball(0.1, (0, 0.25, -0.37), iron, seg=8)
    a.tube([(0, -0.08, -0.12), (0, -0.14, -0.2), (0, -0.09, -0.28), (0, -0.03, -0.27)], 0.05, iron, 8, 3)


@meuble("Manteau", tris=6000)
def manteau(a):
    """Manteau d'élève pendu à une patère (haut à Y = 0, bas à -2,9, mur derrière)."""
    coat = a.mat("laine", (120, 116, 112))

    def body(u, v):
        ang = v * 2 * math.pi
        w = 0.13 + 0.36 * min(1, u * 4.5) ** 0.75 + 0.1 * u
        d = 0.1 + 0.08 * min(1, u * 5) + 0.07 * u
        fold = 1 + 0.17 * u * math.sin(ang * 6 + 0.7) + 0.05 * math.sin(ang * 3 + u * 5)
        x = math.cos(ang) * w * fold + 0.05 * u * math.sin(u * 4)
        return (x, -u * 2.55 - 0.15 * max(0, abs(math.cos(ang)) - 0.45) * min(1, u * 6), -0.3 + math.sin(ang) * d * fold)

    a.surface(body, 30, 40, coat, 0.03)
    for s in (-1, 1):
        a.tube([(s * 0.4, -0.38, -0.3), (s * 0.55, -0.85, -0.32), (s * 0.57, -1.5, -0.3), (s * 0.52, -2.05, -0.36)], 0.25, coat, 12, 5, dia2=0.29)
        a.box((0.2, 0.62, 0.05), (s * 0.12, -0.36, -0.5), coat, rot=(6, 0, s * 17), bevel=0.02)
    a.tube([(-0.11, 0.02, -0.2), (0, 0.06, -0.38), (0.11, 0.02, -0.2)], 0.1, coat, 8, 3)
    for y in (-0.85, -1.2, -1.55):
        a.ball((0.085, 0.085, 0.045), (0.05, y, -0.53), a.mat("cuir", (52, 36, 26)), seg=8)


@meuble("Serviette", tris=2500, tex=512)
def serviette(a):
    """Serviette de toilette pendue à un crochet (haut à Y = 0, bas à -1,75)."""
    cloth = a.mat("lin", (186, 182, 168))

    def sheet(u, v):
        w = 0.12 + 0.36 * min(1, v * 2.2) ** 0.8
        x = (u - 0.5) * 2 * w
        z = -0.3 - 0.1 * (0.4 + v) * math.sin(u * 17 + v * 2) * min(1, v * 3 + 0.25)
        return (x + 0.03 * math.sin(v * 5), -v * 1.72 - 0.08 * math.sin(u * 5), z)

    a.surface(sheet, 34, 22, cloth, 0.03)
    stripe = a.mat("lin", (96, 110, 128))
    for v0 in (0.86, 0.91):
        a.surface(lambda u, v, v0=v0: tuple(Vector(sheet(u, v0 + v * 0.025)) + Vector((0, 0, -0.022))), 34, 1, stripe, 0.004)


@meuble("Applique", tris=4000, tex=512)
def applique(a):
    """Applique à gaz éteinte : platine et bras de laiton, tulipe de verre dépoli."""
    brass, glass = a.mat("laiton", (128, 102, 60)), a.mat("faience", (196, 184, 156))
    a.lathe([(0.24, 0), (0.24, 0.03), (0.16, 0.08), (0.08, 0.1), (0, 0.1)], (0, 0, 0), brass, rot=(-90, 0, 0), seg=20)
    a.tube([(0, 0, -0.08), (0, -0.12, -0.25), (0, -0.05, -0.45), (0, 0.12, -0.52)], 0.07, brass, 8, 4)
    a.tube([(0, -0.02, -0.1), (0, 0.14, -0.2), (0, 0.06, -0.3)], 0.035, brass, 6, 4)
    a.lathe([(0.05, 0.08), (0.17, 0.13), (0.18, 0.17), (0.09, 0.2)], (0, 0, -0.52), brass, seg=18)
    a.lathe([(0.12, 0.17), (0.2, 0.26), (0.22, 0.4), (0.18, 0.55), (0.24, 0.68), (0.22, 0.68), (0.16, 0.55), (0.2, 0.4), (0.18, 0.27), (0.1, 0.19)], (0, 0, -0.52), glass, seg=24, caps=False)


@meuble("EtagereMurale", tris=9000)
def etagere_murale(a):
    """Étagère de 4 studs sur consoles de fonte : livres, bocaux, boîte (dessus à Y = 0,06)."""
    wood, iron = a.mat("bois", BOIS, along="x"), a.mat("fonte", FONTE)
    a.box((4.0, 0.12, 0.72), (0, 0, -0.36), wood, bevel=0.03)
    for x in (-1.5, 1.5):
        a.box((0.09, 0.62, 0.05), (x, -0.36, -0.03), iron, bevel=0.02)
        a.tube([(x, -0.6, -0.05), (x, -0.32, -0.18), (x, -0.1, -0.58)], 0.06, iron, 6, 4)
        a.tube([(x, -0.36, -0.06), (x, -0.24, -0.16), (x, -0.1, -0.2)], 0.045, iron, 6, 3)
    colors = ((96, 40, 36), (46, 58, 80), (58, 74, 50), (110, 88, 60), (50, 46, 42))
    page = a.mat("papier", PAPIER)
    x, k = -1.85, 0
    while x < -0.35:
        t, h, d = a.rand(0.13, 0.24), a.rand(0.66, 0.95), a.rand(0.48, 0.58)
        lean = 14 if x > -0.65 else a.rand(-1, 1)
        at = Matrix.Translation((x + t / 2 + (0.1 if lean > 5 else 0), 0.06, -0.34)) @ Matrix.Rotation(math.radians(lean), 4, "Z")
        a.box((t, h, d), (0, h / 2, 0), a.mat("relie", colors[k % 5]), bevel=0.02, base=at)
        a.box((t - 0.05, h - 0.03, d - 0.02), (0, h / 2 + 0.018, 0.02), page, bevel=0, base=at)
        x += t + 0.012
        k += 1
    jar = [(0.17, 0), (0.18, 0.03), (0.18, 0.36), (0.13, 0.43), (0.13, 0.47)]
    for x, tone, s in ((0.15, (84, 104, 74), 1.0), (0.58, (124, 88, 52), 1.2), (0.98, (96, 98, 108), 0.9)):
        a.lathe([(r * s, y * s) for r, y in jar], (x, 0.06, -0.36), a.mat("faience", tone), seg=18)
        a.lathe([(0.15 * s, 0.44 * s), (0.155 * s, 0.52 * s), (0, 0.52 * s)], (x, 0.06, -0.36), a.mat("laiton", (120, 100, 64)), seg=18)
        a.box((0.2 * s, 0.16 * s, 0.01), (x, 0.06 + 0.2 * s, -0.36 - 0.181 * s), page, bevel=0)
    a.box((0.62, 0.34, 0.5), (1.55, 0.23, -0.36), a.mat("tole", (112, 60, 44)), rot=(0, 8, 0), bevel=0.04)
    a.box((0.66, 0.08, 0.54), (1.55, 0.4, -0.36), a.mat("tole", (112, 60, 44)), rot=(0, 8, 0), bevel=0.03)


@meuble("HorlogeMurale", tris=4000, tex=512)
def horloge_murale(a):
    """Horloge ronde d'école (diamètre 1,7) : lunette de bois, verre bombé, arrêtée à 1 h 13."""
    wood, brass = a.mat("bois", SOMBRE), a.mat("laiton", LAITON)
    dial, black = a.mat("papier", (214, 204, 176)), a.mat("fonte", (20, 18, 18))
    a.lathe([(0.8, 0), (0.86, 0.04), (0.86, 0.14), (0.8, 0.22), (0.72, 0.24), (0.66, 0.2), (0.66, 0.14), (0, 0.14)], (0, 0, 0), wood, rot=(-90, 0, 0), seg=40)
    a.lathe([(0.68, 0.19), (0.67, 0.22), (0.63, 0.2)], (0, 0, 0), brass, rot=(-90, 0, 0), seg=40, caps=False)
    a.cyl(0.01, 1.3, (0, 0, -0.15), dial, axis="z", seg=40, bevel=0)
    for k in range(60):
        t = k * math.pi / 30
        big = k % 5 == 0
        a.box((0.035 if big else 0.01, 0.11 if big else 0.035, 0.006), ((0.52 if big else 0.58) * math.sin(t), (0.52 if big else 0.58) * math.cos(t), -0.158), black, rot=(0, 0, -math.degrees(t)), bevel=0)
    for length, w, t in ((0.34, 0.05, 36), (0.5, 0.032, 78)):
        r = math.radians(t)
        a.box((w, length, 0.012), (length * 0.42 * math.sin(r), length * 0.42 * math.cos(r), -0.175), black, rot=(0, 0, -t), bevel=0)
    a.ball((0.08, 0.08, 0.05), (0, 0, -0.18), brass, seg=10)


@meuble("Sonnerie", tris=5000, tex=512)
def sonnerie(a):
    """Sonnerie électrique d'école : timbre rouge, marteau, boîtier et gaine."""
    red, iron, steel = a.mat("email", (146, 38, 32)), a.mat("fonte", FONTE), a.mat("acier", METAL)
    a.box((0.52, 0.95, 0.07), (0, -0.12, -0.035), iron, bevel=0.03)
    a.lathe([(0.37, 0.08), (0.385, 0.1), (0.36, 0.17), (0.25, 0.27), (0.08, 0.32), (0.06, 0.32), (0.06, 0.36), (0, 0.36)], (0, 0.05, 0), red, rot=(-90, 0, 0), seg=32)
    a.lathe([(0.35, 0.09), (0.32, 0.1), (0.2, 0.24)], (0, 0.05, 0), steel, rot=(-90, 0, 0), seg=32, caps=False)
    a.cyl(0.06, 0.12, (0, 0.05, -0.38), steel, axis="z", seg=6, bevel=0.01)
    a.box((0.36, 0.32, 0.26), (0, -0.5, -0.17), iron, bevel=0.05)
    a.tube([(0.02, -0.4, -0.2), (0.04, -0.33, -0.22), (0.05, -0.37, -0.12)], 0.04, steel, 6, 2)
    a.ball(0.13, (0.05, -0.35, -0.13), steel, seg=10)
    a.tube([(0.18, 0.3, -0.04), (0.18, 1.9, -0.04)], 0.07, iron, 8)
    for y in (0.7, 1.5):
        a.box((0.22, 0.07, 0.04), (0.18, y, -0.05), steel, bevel=0.015)


@meuble("ComtoiseGalerie", tris=12000)
def comtoise_galerie(a):
    """Caisse d'horloge de parquet (9 de haut), porte du bas ouverte sur le balancier : cadran,
    aiguilles, tige, poids et balancier restent des pièces du jeu, qui bougent."""
    wood, dark = a.mat("bois", (84, 54, 36), along="y"), a.mat("bois", (54, 34, 24), along="x")
    brass = a.mat("laiton", LAITON)
    for x in (-0.86, 0.86):
        a.box((0.28, 6.0, 1.25), (x, 3.5, 0), wood, bevel=0.04)
        a.lathe([(0.1, 0.75), (0.13, 0.85), (0.08, 0.95), (0.1, 2.0), (0.1, 5.0), (0.07, 6.0), (0.13, 6.1), (0.1, 6.2)], (x * 1.06, 0, -0.64), wood, seg=12)
    a.box((1.6, 6.0, 0.1), (0, 3.5, 0.58), dark, bevel=0)
    a.box((1.5, 1.35, 0.14), (0, 1.35, -0.58), wood, bevel=0.03)
    a.box((1.1, 0.95, 0.1), (0, 1.35, -0.64), wood, bevel=0.06, seg=3)
    for y in (2.1, 5.62):
        a.box((1.5, 0.18, 0.14), (0, y, -0.72), dark, bevel=0.05)
    for x in (-0.68, 0.68):
        a.box((0.15, 3.5, 0.12), (x, 3.86, -0.72), wood, bevel=0.045)
    a.box((1.5, 0.8, 0.14), (0, 6.1, -0.58), wood, bevel=0.03)
    for y, w, d, h in ((0.2, 2.45, 1.6, 0.4), (0.5, 2.3, 1.5, 0.2), (0.68, 2.2, 1.44, 0.14), (6.5, 2.3, 1.5, 0.16), (6.64, 2.5, 1.62, 0.12)):
        a.box((w, h, d), (0, y, 0), dark, bevel=min(0.07, h * 0.4), seg=3)
    # Tête : fenêtre du cadran, colonnettes, fronton à volutes, pommeaux.
    for x in (-1.0, 1.0):
        a.box((0.42, 1.7, 1.4), (x, 7.55, 0.02), wood, bevel=0.03)
        a.lathe([(0.1, 6.72), (0.13, 6.8), (0.08, 6.9), (0.085, 8.15), (0.13, 8.25), (0.1, 8.34)], (x * 1.08, 0, -0.76), wood, seg=12)
    a.box((1.6, 1.7, 0.6), (0, 7.55, 0.36), dark, bevel=0)
    for y in (6.76, 8.33):
        a.box((1.62, 0.1, 0.16), (0, y, -0.68), wood, bevel=0.03)
    anneau(a, (0, 7.5, -0.76), 0.79, 0.09, brass, "z", 36, 8)
    a.box((2.6, 0.14, 1.66), (0, 8.46, 0), dark, bevel=0.05, seg=3)
    arch = [(-1.2, 0), (1.2, 0), (1.2, 0.12)] + [(1.2 - 1.05 * t, 0.12 + 0.55 * math.sin(t * math.pi / 2) ** 1.5) for t in (0.2, 0.4, 0.6, 0.8, 1)]
    arch += [(-x, y) for x, y in reversed(arch[3:])] + [(-1.2, 0.12)]
    a.prism(arch, 0.2, (0, 8.52, -0.62), dark, bevel=0.04)
    for x, y, s in ((-1.12, 8.62, 0.8), (1.12, 8.62, 0.8), (0, 9.12, 1.0)):
        a.lathe([(0.09 * s, 0), (0.05 * s, 0.05 * s), (0.14 * s, 0.17 * s), (0.12 * s, 0.27 * s), (0.03 * s, 0.36 * s), (0, 0.46 * s)], (x, y, -0.62), brass, seg=14)


# -------------------------------------------------------------------------- habillage : sol


@meuble("Peluche", tris=7000, tex=512)
def peluche(a):
    """Ours en peluche assis, rapiécé, un œil arraché (hauteur 1,1, regarde vers -Z)."""
    fur, pale = a.mat("laine", (128, 96, 66), scale=0.5), a.mat("jute", (160, 132, 100), scale=0.5)
    dark, thread = a.mat("faience", (18, 16, 14)), a.mat("jute", (60, 30, 26))
    parts = [
        a.ball((0.6, 0.66, 0.54), (0, 0.32, 0.02), fur, seg=24),
        a.ball((0.5, 0.46, 0.46), (0.02, 0.82, -0.02), fur, rot=(6, 0, -7), seg=24),
    ]
    for s in (-1, 1):
        parts.append(a.lathe([(0.0, -0.05), (0.09, -0.04), (0.1, 0.02), (0.06, 0.05), (0, 0.05)], (s * 0.2 + 0.03, 1.03 - s * 0.02, 0.0), fur, rot=(-90, 0, 0), seg=16))
        a.lathe([(0.0, 0.045), (0.06, 0.05), (0, 0.055)], (s * 0.2 + 0.03, 1.03 - s * 0.02, -0.01), pale, rot=(-90, 0, 0), seg=12)
        parts.append(a.tube([(s * 0.24, 0.52, -0.02), (s * 0.38, 0.38, -0.1), (s * 0.4, 0.22, -0.2)], 0.2, fur, 14, 4, dia2=0.17))
        parts.append(a.ball((0.18, 0.18, 0.18), (s * 0.4, 0.21, -0.21), fur, seg=14))
        parts.append(a.tube([(s * 0.15, 0.14, -0.1), (s * 0.24, 0.13, -0.32), (s * 0.27, 0.13, -0.44)], 0.24, fur, 14, 3, dia2=0.21))
        parts.append(a.ball((0.23, 0.25, 0.14), (s * 0.275, 0.14, -0.46), fur, seg=14))
        a.ball((0.17, 0.18, 0.05), (s * 0.275, 0.145, -0.52), pale, seg=14)
    for i, p in enumerate(parts):
        a.wobble(p, 0.03, 4.5, i)
    a.ball((0.38, 0.42, 0.14), (0, 0.3, -0.21), pale, seg=16)
    a.ball((0.22, 0.17, 0.18), (0.02, 0.76, -0.22), pale, seg=16)
    a.ball((0.085, 0.06, 0.05), (0.02, 0.81, -0.305), dark, seg=10)
    a.tube([(0.02, 0.78, -0.312), (0.02, 0.74, -0.31), (0.07, 0.715, -0.295)], 0.012, dark, 5, 3)
    a.tube([(0.02, 0.74, -0.31), (-0.03, 0.715, -0.297)], 0.012, dark, 5, 2)
    a.ball(0.06, (-0.08, 0.89, -0.215), dark, seg=10)
    a.tube([(0.12, 0.89, -0.22), (0.13, 0.82, -0.26), (0.115, 0.74, -0.27)], 0.01, thread, 5, 3)
    for k in range(5):
        a.tube([(-0.03, 0.42 - k * 0.055, -0.29), (0.05, 0.43 - k * 0.055, -0.29)], 0.012, thread, 5)
    a.box((0.16, 0.14, 0.02), (-0.2, 0.42, -0.215), a.mat("lin", (120, 52, 46)), rot=(-14, 38, 8), bevel=0.005)


@meuble("Chaussures", tris=5000, tex=512)
def chaussures(a):
    """Paire de souliers d'enfant montants, lacets défaits, l'un couché sur le côté."""
    leather, sole = a.mat("cuir", (74, 48, 34), scale=0.6), a.mat("caoutchouc", (30, 26, 22))
    lace = a.mat("jute", (120, 104, 78))

    def shoe(at):
        # Coupe le long du pied : largeur, hauteur du dessus (talon à Z = +0,42, pointe à -0,45).
        steps = [(0.42, 0.11, 0.36), (0.36, 0.15, 0.42), (0.2, 0.155, 0.43), (0.06, 0.15, 0.36), (-0.1, 0.16, 0.26), (-0.28, 0.175, 0.21), (-0.4, 0.14, 0.17), (-0.46, 0.05, 0.09)]

        def skin(u, v):
            i = min(len(steps) - 2, int(u * (len(steps) - 1)))
            f = u * (len(steps) - 1) - i
            z, w, h = (steps[i][k] * (1 - f) + steps[i + 1][k] * f for k in range(3))
            t = math.pi * v
            return tuple(at @ Vector((math.cos(t) * w * (1 - 0.25 * math.sin(t) ** 3), 0.07 + math.sin(t) ** 0.7 * (h - 0.07), z)))

        a.surface(skin, 28, 16, leather, 0.015)
        outline = [(0.12, 0.44), (0.165, 0.3), (0.14, 0.02), (0.18, -0.25), (0.13, -0.43), (0.0, -0.49), (-0.13, -0.43), (-0.18, -0.25), (-0.14, 0.02), (-0.165, 0.3), (-0.12, 0.44), (0, 0.47)]
        a.prism([(x, -z) for x, z in outline], 0.06, (0, 0.035, 0), sole, rot=(-90, 0, 0), bevel=0.015, base=at)
        a.box((0.27, 0.07, 0.25), (0, 0.03, 0.32), sole, bevel=0.02, base=at)
        a.ball((0.2, 0.05, 0.27), (0, 0.43, 0.24), a.mat("fonte", (12, 10, 9)), seg=14, base=at)
        a.tube([(-0.1, 0.42, 0.12), (0, 0.46, 0.1), (0.1, 0.42, 0.12)], 0.03, leather, 6, 2, base=at)
        for k in range(4):
            z, y = 0.08 - k * 0.075, 0.395 - k * 0.04
            a.tube([(-0.07, y, z), (0, y + 0.03, z - 0.02), (0.07, y, z)], 0.022, lace, 5, 2, base=at)
        a.tube([(0.05, 0.4, 0.1), (0.15, 0.36, 0.05), (0.2, 0.2, -0.05), (0.26, 0.03, -0.12)], 0.02, lace, 5, 3, base=at)
        a.tube([(-0.05, 0.4, 0.1), (-0.16, 0.34, 0.1), (-0.21, 0.15, 0.05), (-0.3, 0.03, -0.02)], 0.02, lace, 5, 3, base=at)

    shoe(Matrix.Translation((-0.26, 0, 0)) @ Matrix.Rotation(math.radians(8), 4, "Y"))
    shoe(Matrix.Translation((0.36, 0.17, 0.12)) @ Matrix.Rotation(math.radians(-32), 4, "Y") @ Matrix.Rotation(math.radians(83), 4, "Z") @ Matrix.Translation((0, -0.2, 0)))


@meuble("SeauFer", tris=4000, tex=512)
def seau_fer(a):
    """Seau de zinc cabossé plein d'eau grise, anse rabattue."""
    zinc, water = a.mat("oxyde", (150, 146, 138)), a.mat("faience", (52, 60, 58))
    body = a.lathe([(0.34, 0), (0.36, 0.03), (0.38, 0.1), (0.47, 0.84), (0.5, 0.88), (0.5, 0.92), (0.46, 0.92), (0.45, 0.84), (0.35, 0.1), (0, 0.08)], (0, 0, 0), zinc, seg=28, caps=False)
    a.wobble(body, 0.03, 2.2, 1)
    for y in (0.3, 0.62):
        anneau(a, (0, y, 0), 0.38 + y * 0.11, 0.035, zinc, "y", 28, 5)
    a.cyl(0.02, 0.86, (0, 0.76, 0), water, seg=24, bevel=0)
    for s in (-1, 1):
        a.box((0.05, 0.16, 0.12), (s * 0.49, 0.82, 0), zinc, bevel=0.015)
    a.tube([(-0.51, 0.83, 0), (-0.45, 0.9, -0.3), (0, 0.96, -0.52), (0.45, 0.9, -0.3), (0.51, 0.83, 0)], 0.04, a.mat("fonte", FONTE), 6, 4)
    a.tube([(-0.12, 0.955, -0.51), (0.12, 0.955, -0.51)], 0.09, a.mat("bois", CLAIR), 8)


@meuble("Bougies", tris=5000, tex=512)
def bougies(a):
    """Bougies fondues sur le sol dans leur flaque de cire (les flammes restent des pièces du
    jeu ; mèches en Habillage.Bougies)."""
    wax, wick = a.mat("cire", (206, 194, 160)), a.mat("fonte", (16, 14, 12))
    puddle = a.lathe([(0.62, 0), (0.6, 0.03), (0.4, 0.05), (0, 0.055)], (0, 0, 0), wax, seg=30)
    a.wobble(puddle, 0.09, 2.4, 3)
    for x, z, h, r in ((0, 0.04, 0.78, 0.1), (0.27, -0.12, 0.5, 0.09), (-0.25, -0.16, 0.36, 0.1), (-0.12, 0.3, 0.56, 0.08), (0.22, 0.26, 0.24, 0.1)):
        body = a.lathe([(r * 1.5, 0), (r * 1.1, 0.06), (r, 0.14), (r * 0.97, h - 0.04), (r * 1.04, h), (r * 0.85, h + 0.01), (r * 0.6, h - 0.05), (0, h - 0.06)], (x, 0, z), wax, seg=16, caps=False)
        a.wobble(body, 0.02, 6, x * 9)
        for _ in range(4):
            t, drop = a.rand(0, 6.28), a.rand(0.3, 0.85) * h
            c, s = math.cos(t) * r, math.sin(t) * r
            a.tube([(x + c * 0.95, h, z + s * 0.95), (x + c * 1.06, h - drop * 0.5, z + s * 1.06), (x + c * 1.05, h - drop, z + s * 1.05)], 0.035, wax, 6, 2, dia2=0.055)
        a.tube([(x, h - 0.06, z), (x + 0.01, h + 0.06, z)], 0.018, wick, 5)


@meuble("PileLivres", tris=3000, tex=512)
def pile_livres(a):
    """Trois livres tombés en pile, l'un ouvert dessus face contre terre."""
    page = a.mat("papier", PAPIER)
    y = 0
    for k, (w, h, d, color, turn) in enumerate(((0.78, 0.17, 1.0, (96, 40, 36), 8), (0.7, 0.14, 0.92, (46, 58, 80), -22), (0.72, 0.2, 0.95, (64, 78, 54), 35))):
        at = Matrix.Translation((0.03 * k, y, 0.02 * k)) @ Matrix.Rotation(math.radians(turn), 4, "Y")
        cover = a.mat("relie", color)
        for yy in (0.012, h - 0.012):
            a.box((w, 0.025, d), (0, yy, 0), cover, bevel=0.008, base=at)
        a.tube([(-w / 2, h / 2, -d / 2), (-w / 2, h / 2, d / 2)], h, cover, 10, base=at)
        a.box((w - 0.05, h - 0.05, d - 0.05), (0.0, h / 2, 0), page, bevel=0, base=at)
        y += h
    at = Matrix.Translation((0.05, y, 0)) @ Matrix.Rotation(math.radians(-50), 4, "Y")
    for s in (-1, 1):
        a.box((0.56, 0.025, 0.8), (s * 0.24, 0.1, 0), a.mat("relie", (112, 90, 62)), rot=(0, 0, -s * 20), bevel=0.008, base=at)
        a.box((0.52, 0.05, 0.76), (s * 0.235, 0.065, 0), page, rot=(0, 0, -s * 20), bevel=0, base=at)


@meuble("Valise", tris=6000, tex=512)
def valise(a):
    """Vieille valise de carton bouilli : coins de laiton, sangles, poignée (2 × 0,65 × 1,3)."""
    shell, strap, brass = a.mat("cuir", (124, 84, 56)), a.mat("cuir", (58, 42, 32)), a.mat("laiton", (136, 110, 66))
    a.box((2.0, 0.36, 1.3), (0, 0.18, 0), shell, bevel=0.07, seg=3)
    a.box((2.02, 0.28, 1.32), (0, 0.5, 0), shell, bevel=0.08, seg=3)
    a.box((2.03, 0.03, 1.33), (0, 0.36, 0), strap, bevel=0.01)
    for x in (-0.55, 0.55):
        a.box((0.15, 0.68, 1.35), (x, 0.33, 0), strap, bevel=0.03)
        a.box((0.22, 0.14, 0.04), (x, 0.38, -0.69), brass, bevel=0.015)
    for x in (-0.95, 0.95):
        for z in (-0.6, 0.6):
            for y in (0.07, 0.58):
                a.box((0.2, 0.16, 0.2), (x, y, z), brass, bevel=0.06)
    a.tube([(-0.3, 0.4, -0.66), (-0.24, 0.4, -0.82), (0.24, 0.4, -0.82), (0.3, 0.4, -0.66)], 0.09, strap, 8, 3)
    for x in (-0.3, 0.3):
        anneau(a, (x, 0.4, -0.68), 0.06, 0.03, brass, "x", 10, 5)
    a.box((0.5, 0.012, 0.34), (0.05, 0.645, 0.15), a.mat("papier", (180, 150, 100)), rot=(0, 14, 0), bevel=0)


# -------------------------------------------------------------------------- dehors


def stele(a, mat, w, h, t, z=0.0, y0=0.0, top="rond"):
    """Pierre dressée au sommet arrondi ou en ogive, ébréchée."""
    pts = [(-w / 2, 0), (w / 2, 0), (w / 2, h - w / 2)]
    if top == "rond":
        pts += [(w / 2 * math.cos(t0), h - w / 2 + w / 2 * math.sin(t0)) for t0 in [k * math.pi / 10 for k in range(1, 10)]]
    else:
        pts += [(w / 2 * (1 - k / 6) ** 0.7, h - w / 2 + w * 0.75 * (k / 6)) for k in range(1, 6)] + [(0, h + w * 0.25)]
        pts += [(-w / 2 * (1 - k / 6) ** 0.7, h - w / 2 + w * 0.75 * (k / 6)) for k in range(5, 0, -1)]
    pts.append((-w / 2, h - w / 2))
    obj = a.prism(pts, t, (0, y0, z), mat, bevel=0.05)
    return obj


@meuble("TombeStele", tris=3500)
def tombe_stele(a):
    """Stèle arrondie sur son socle, croix en creux, épitaphe usée, mousse (regarde vers -Z)."""
    stone, dark = a.mat("pierre", GRANIT), a.mat("pierre", (58, 58, 56))
    a.box((2.4, 0.45, 1.1), (0, 0.1, 0), stone, bevel=0.08)
    s = stele(a, stone, 1.8, 3.4, 0.42, y0=0.25)
    a.wobble(s, 0.03, 1.5, 4)
    a.box((0.13, 0.9, 0.03), (0, 2.75, -0.21), dark, bevel=0)
    a.box((0.55, 0.13, 0.03), (0, 2.95, -0.21), dark, bevel=0)
    for k, w in enumerate((1.1, 0.8, 1.2, 0.6)):
        a.box((w, 0.06, 0.02), (a.rand(-0.05, 0.05), 1.85 - k * 0.24, -0.21), dark, bevel=0)
    a.box((2.2, 0.12, 3.4), (0, 0.02, -2.0), a.mat("terre", (62, 54, 42)), bevel=0.04)


@meuble("TombeCroix", tris=3500)
def tombe_croix(a):
    """Croix celtique de granit sur trois degrés."""
    stone = a.mat("pierre", (104, 106, 102))
    for w, h, y in ((1.7, 0.3, 0.05), (1.3, 0.3, 0.33), (0.9, 0.35, 0.64)):
        a.box((w, h, w * 0.75), (0, y, 0), stone, bevel=0.05)
    a.box((0.46, 3.3, 0.36), (0, 2.4, 0), stone, bevel=0.06, taper=(0.82, 0.85))
    a.box((1.8, 0.42, 0.32), (0, 3.15, 0), stone, bevel=0.06)
    anneau(a, (0, 3.15, 0), 0.62, 0.22, stone, "z", 28, 8)
    a.ball((0.34, 0.34, 0.46), (0, 3.15, 0), stone, seg=12)


@meuble("TombeDalle", tris=4000)
def tombe_dalle(a):
    """Dalle couchée fendue et sa stèle en ogive, vase renversé (dalle vers -Z)."""
    stone, dark = a.mat("pierre", (108, 108, 102)), a.mat("pierre", (54, 54, 52))
    for z, d, turn in ((-0.2, 1.9, 1.5), (-2.05, 1.7, -3)):
        slab = a.box((2.2, 0.36, d), (0, 0.18, z), stone, rot=(turn, turn, 0), bevel=0.07)
        a.wobble(slab, 0.04, 1.5, z)
    a.box((2.0, 0.4, 0.7), (0, 0.15, 1.2), stone, bevel=0.06)
    stele(a, stone, 1.6, 2.1, 0.36, z=1.2, y0=0.3, top="ogive")
    a.box((0.1, 0.6, 0.03), (0, 1.95, 1.01), dark, bevel=0)
    a.box((0.36, 0.1, 0.03), (0, 2.08, 1.01), dark, bevel=0)
    for k, w in enumerate((0.9, 0.7)):
        a.box((w, 0.06, 0.02), (0, 1.35 - k * 0.24, 1.01), dark, bevel=0)
    a.lathe([(0.14, 0), (0.2, 0.05), (0.12, 0.15), (0.24, 0.5), (0.27, 0.55), (0.22, 0.53), (0.1, 0.2), (0, 0.18)], (0.7, 0.58, -0.4), a.mat("fonte", FONTE), rot=(84, 0, 35), seg=16, caps=False)


@meuble("Calvaire", tris=5000)
def calvaire(a):
    """Grande croix de pierre du cimetière sur son emmarchement (hauteur 9)."""
    stone = a.mat("pierre", (110, 106, 96))
    for w, h, y in ((3.6, 0.5, 0.05), (2.8, 0.5, 0.5), (2.0, 0.6, 1.0)):
        a.box((w, h, w), (0, y, 0), stone, bevel=0.09)
    a.lathe([(0.7, 1.28), (0.62, 1.4), (0.42, 1.6), (0.36, 2.0), (0.31, 6.2), (0.42, 6.35), (0.34, 6.5)], (0, 0, 0), stone, seg=8)
    a.box((0.55, 2.9, 0.5), (0, 7.8, 0), stone, bevel=0.09)
    a.box((3.4, 0.55, 0.48), (0, 7.9, 0), stone, bevel=0.09)
    for x, y in ((-1.7, 7.9), (1.7, 7.9), (0, 9.2)):
        a.ball((0.6, 0.6, 0.5), (x, y, 0), stone, seg=10)


@meuble("Balancoire", tris=6000)
def balancoire(a):
    """Balançoire rouillée : deux chevalets, un siège intact, l'autre pend d'une chaîne (haut
    de la barre à Y = 8)."""
    rust, iron, wood = a.mat("rouille", ROUILLE), a.mat("fonte", (74, 66, 60)), a.mat("planche", CLAIR, along="x")
    for x in (-4.5, 4.5):
        for z in (-2.2, 2.2):
            a.tube([(x, -0.3, z), (x, 8, 0)], 0.32, rust, 12)
        a.tube([(x, 3.0, -1.4), (x, 3.0, 1.4)], 0.2, rust, 8)
        a.ball(0.46, (x, 8, 0), rust, seg=10)
    a.tube([(-4.8, 8, 0), (4.8, 8, 0)], 0.36, rust, 12)
    for x in (-2.7, -1.3):
        chaine(a, (x, 7.85, 0), (x, 2.2, 0), 0.05, iron, 0.42)
        anneau(a, (x, 7.95, 0), 0.24, 0.07, iron, "x", 12, 6)
    a.box((1.8, 0.16, 0.8), (-2, 2.1, 0), wood, bevel=0.04)
    chaine(a, (2.6, 7.85, 0), (2.9, 2.7, 0.35), 0.05, iron, 0.42)
    anneau(a, (2.6, 7.95, 0), 0.24, 0.07, iron, "x", 12, 6)
    chaine(a, (4.0, 7.85, 0), (4.0, 5.6, 0), 0.05, iron, 0.42)
    a.box((1.8, 0.16, 0.8), (2.8, 1.8, 0.4), wood, rot=(0, 0, 68), bevel=0.04)


def arbre(a, seed, height, spread):
    """Arbre mort : tronc tordu, racines, branches qui se divisent trois fois."""
    bark = a.mat("brut", (92, 80, 68), scale=1.6, along="y")
    rng = random.Random(seed)

    def wander(p, d, length, n, twist, up):
        pts = [p]
        for k in range(n):
            d = (d + Vector((rng.uniform(-twist, twist), rng.uniform(-twist, twist) * 0.6 + up, rng.uniform(-twist, twist)))).normalized()
            p = p + d * (length / n)
            pts.append(p)
        return pts, d

    trunk, end = wander(Vector((0, -0.4, 0)), Vector((rng.uniform(-0.12, 0.12), 1, rng.uniform(-0.12, 0.12))).normalized(), height * 0.62, 6, 0.16, 0.12)
    r0 = height * 0.115
    t = a.tube(trunk, r0, bark, 14, 3, dia2=r0 * 0.5)
    a.wobble(t, r0 * 0.14, 1.1, seed)
    for k in range(6):
        ang = k * 1.05 + rng.uniform(-0.25, 0.25)
        c, s = math.cos(ang), math.sin(ang)
        reach = r0 * rng.uniform(1.3, 2.1)
        a.tube([(c * r0 * 0.15, 1.1, s * r0 * 0.15), (c * r0 * 0.55, 0.35, s * r0 * 0.55), (c * reach, -0.15, s * reach)], r0 * 0.45, bark, 8, 3, dia2=r0 * 0.12)

    def branch(p, d, length, dia, depth):
        pts, out = wander(p, d, length, 4 if depth else 5, 0.42, 0.06)
        a.tube(pts, dia, bark, 9 if depth == 0 else (6 if depth == 1 else 4), 2 if depth < 2 else 0, dia2=dia * (0.42 if depth < 2 else 0.25))
        if depth >= 3:
            return
        for k in range(3 if depth == 0 else 2):
            at = pts[rng.randint(2, len(pts) - 1)] if k else pts[-1]
            side = Vector((rng.uniform(-1, 1), rng.uniform(-0.15, 0.9), rng.uniform(-1, 1))).normalized()
            branch(at, (out * 0.6 + side * 0.9).normalized(), length * rng.uniform(0.5, 0.72), dia * 0.5, depth + 1)

    n = 6
    for k in range(n):
        ang = k * 2 * math.pi / n + rng.uniform(-0.4, 0.4)
        at = trunk[rng.randint(3, 6)] if k else trunk[-1]
        d = Vector((math.cos(ang) * spread, rng.uniform(0.45, 1.0), math.sin(ang) * spread)).normalized()
        branch(at, d, height * rng.uniform(0.3, 0.42), r0 * 0.42, 0)
    _ = end


@meuble("ArbreMort", tris=9000, seed=3)
def arbre_mort(a):
    arbre(a, 11, 20, 1.0)


@meuble("ArbreMortB", tris=9000, seed=8)
def arbre_mort_b(a):
    arbre(a, 29, 17, 1.35)


@meuble("ArbreMortC", tris=9000, seed=9)
def arbre_mort_c(a):
    arbre(a, 47, 23, 0.8)


if __name__ == "__main__":
    base.main()
