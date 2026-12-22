"""
Corps de Moui Barley (calcul pur, sans Blender) : corps humain libre de MakeHuman (CC0), déformé
en brute géante et voûtée, avec ses os et ses poids. Utilisé par tools/gen_moui.py.

Repère de MakeHuman pendant le calcul : X vers la gauche de Moui, Y en haut, Z vers l'avant. En
sortie (« Blender ») : X vers sa gauche, -Y vers l'avant, Z en haut, en studs, pieds à Z = 0.
"""

import hashlib
import json
import math
import os
import time
import urllib.request

import numpy as np

COMMIT = "a8bc2d54ff0ac92e78ff71431b1023eda42bf482"
SOURCE = f"https://raw.githubusercontent.com/makehumancommunity/makehuman/{COMMIT}/makehuman/data/"
CACHE = os.path.join(os.path.expanduser("~"), ".cache", "moui-corps")
HAUTEUR = 8.2  # studs (Config.MouiHeight)

MACRO = "macrodetails/"
MIMIQUE = "expression/units/caucasian/"
BRAS = {
    "upperarm-muscle-incr": 0.7,
    "upperarm-fat-incr": 0.5,
    "lowerarm-muscle-incr": 0.8,
    "upperarm-shoulder-muscle-incr": 1,
    "hand-fingers-diameter-incr": 1,
    "lowerarm-fat-incr": 0.6,
    "upperleg-muscle-incr": 0.4,
    "upperleg-fat-incr": 0.4,
}
# (cible de MakeHuman, poids) : corps massif, vieux et gras, cou de taureau, mâchoire lourde, front
# bas, sourcils froncés, bouche ouverte sur les dents ; le visage est de travers.
CIBLES = [
    (MACRO + "caucasian-male-old", 0.7),
    (MACRO + "caucasian-male-young", 0.3),
    (MACRO + "universal-male-old-maxmuscle-maxweight", 1.0),
    # Au-delà du maximum : la différence entre « gros » et « moyen » est ajoutée une seconde fois.
    (MACRO + "universal-male-old-averagemuscle-maxweight", 0.45),
    (MACRO + "universal-male-old-averagemuscle-averageweight", -0.45),
    ("torso/torso-vshape-incr", 0.3),
    ("torso/torso-muscle-dorsi-incr", 0.8),
    ("torso/torso-scale-horiz-incr", 0.5),
    ("torso/torso-scale-depth-incr", 0.6),
    ("stomach/stomach-pregnant-incr", 0.45),
    ("stomach/stomach-tone-decr", 0.8),
    ("armslegs/upperlegs-height-decr", 0.8),  # jambes courtes, buste énorme
    ("armslegs/lowerlegs-height-decr", 0.8),
    ("neck/neck-scale-horiz-incr", 1),
    ("neck/neck-scale-depth-incr", 0.8),
    ("neck/neck-scale-vert-decr", 1),
    ("neck/neck-back-scale-depth-incr", 1),
    ("neck/neck-double-incr", 1),
    ("head/head-square", 0.3),
    ("head/head-round", 0.25),
    ("head/head-fat-incr", 0.7),
    ("head/head-age-incr", 0.6),
    ("head/head-scale-vert-decr", 0.45),
    ("forehead/forehead-nubian-incr", 0.7),
    ("forehead/forehead-trans-backward", 0.35),
    ("forehead/forehead-scale-vert-decr", 0.6),
    ("chin/chin-width-incr", 0.9),
    ("chin/chin-prominent-incr", 0.7),
    ("chin/chin-bones-incr", 0.8),
    ("chin/chin-prognathism-incr", 0.5),
    ("nose/nose-width2-incr", 0.9),
    ("nose/nose-width3-incr", 0.8),
    ("nose/nose-hump-incr", 0.6),
    ("nose/nose-flaring-incr", 0.8),
    ("nose/nose-width1-incr", 0.6),
    ("mouth/mouth-scale-horiz-incr", 0.7),
    ("mouth/mouth-laugh-lines-in", 1),
    ("asym/asym-jaw-1-l", 0.6),
    ("asym/asym-brown-1-r", 0.6),
    ("asym/asym-mouth-1-l", 0.7),
    ("asym/asym-nose-1-r", 0.9),
    ("asym/asym-ear-2-l", 0.8),
    ("asym/asym-cheek-1-r", 0.6),
    (MIMIQUE + "mouth-open", 0.16),
    ("mouth/mouth-angles-down", 1),
    (MIMIQUE + "mouth-upward-retraction", 0.9),
    (MIMIQUE + "mouth-depression-retraction", 0.8),
]
for _s in "lr":
    CIBLES += [(f"armslegs/{_s}-{_k}", _w) for _k, _w in BRAS.items()]
    CIBLES += [
        (f"eyes/{_s}-eye-push1-in", 0.6),
        (f"eyes/{_s}-eye-bag-incr", 1),
        (f"eyes/{_s}-eye-scale-decr", 0.5),
        (f"cheek/{_s}-cheek-bones-incr", 0.5),
        (f"cheek/{_s}-cheek-volume-incr", 0.5),
    ]
for _s in ("left", "right"):
    CIBLES += [
        (MIMIQUE + f"eyebrows-{_s}-down", 1.3),
        (MIMIQUE + f"nose-{_s}-elevation", 1),
        (MIMIQUE + f"eye-{_s}-slit", 0.2),
    ]

# Os de Moui -> (parent, articulation de MakeHuman). G = son côté gauche (X > 0 ici).
OS = {
    "Bassin": (None, "spine05"),
    "Ventre": ("Bassin", "spine04"),
    "Poitrine": ("Ventre", "spine02"),
    "Cou": ("Poitrine", "neck01"),
    "Tete": ("Cou", "head"),
    "Machoire": ("Tete", "jaw"),
}
for _c, _s in (("G", "L"), ("D", "R")):
    OS |= {
        "Epaule" + _c: ("Poitrine", "clavicle." + _s),
        "Bras" + _c: ("Epaule" + _c, "upperarm01." + _s),
        "AvantBras" + _c: ("Bras" + _c, "lowerarm01." + _s),
        "Main" + _c: ("AvantBras" + _c, "wrist." + _s),
        "Doigts" + _c: ("Main" + _c, "finger3-1." + _s),
        "Phalanges" + _c: ("Doigts" + _c, "finger3-2." + _s),
        "Pouce" + _c: ("Main" + _c, "finger1-2." + _s),
        "Cuisse" + _c: ("Bassin", "upperleg01." + _s),
        "Jambe" + _c: ("Cuisse" + _c, "lowerleg01." + _s),
        "Pied" + _c: ("Jambe" + _c, "foot." + _s),
    }
NOMS = list(OS)  # (« Cles », le trousseau qui pend à la ceinture, est ajouté par gen_moui.py)


def empreinte(*chemins, texte=""):
    """Résumé du contenu de ces fichiers (clé des calculs gardés dans le cache)."""
    h = hashlib.sha256(texte.encode())
    for chemin in chemins:
        with open(chemin, "rb") as f:
            h.update(f.read())
    return h.hexdigest()[:16]


def fichier(chemin):
    """Fichier de MakeHuman, gardé dans le cache."""
    path = os.path.join(CACHE, chemin)
    if not os.path.exists(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        for essai in range(4):
            try:
                urllib.request.urlretrieve(SOURCE + chemin, path + ".part")
                break
            except OSError:
                if essai == 3:
                    raise
                time.sleep(1 + essai)
        os.replace(path + ".part", path)
    return path


def lire_obj(path):
    """Sommets, coordonnées de texture et faces ([(sommet, texture)…]) de chaque groupe."""
    verts, uvs, groupes, courant = [], [], {}, ""
    with open(path) as f:
        for ligne in f:
            mots = ligne.split()
            if not mots:
                continue
            if mots[0] == "v":
                verts.append([float(t) for t in mots[1:4]])
            elif mots[0] == "vt":
                uvs.append([float(t) for t in mots[1:3]])
            elif mots[0] == "g":
                courant = mots[1]
            elif mots[0] == "f":
                groupes.setdefault(courant, []).append(
                    [tuple(int(x) - 1 for x in t.split("/")[:2]) for t in mots[1:]]
                )
    return np.array(verts), np.array(uvs), groupes


def lire_cible(nom):
    ix, delta = [], []
    with open(fichier(f"targets/{nom}.target")) as f:
        for ligne in f:
            mots = ligne.split()
            if len(mots) == 4 and mots[0][0] != "#":
                ix.append(int(mots[0]))
                delta.append([float(t) for t in mots[1:]])
    return np.array(ix, dtype=int), np.array(delta).reshape(-1, 3)


def rotation(axe, degres):
    a = math.radians(degres)
    x, y, z = np.asarray(axe, float) / np.linalg.norm(axe)
    c, s = math.cos(a), math.sin(a)
    k = 1 - c
    return np.array(
        [
            [c + x * x * k, x * y * k - z * s, x * z * k + y * s],
            [y * x * k + z * s, c + y * y * k, y * z * k - x * s],
            [z * x * k - y * s, z * y * k + x * s, c + z * z * k],
        ]
    )


def os_de(b):
    """Os de Moui qui porte cet os de MakeHuman."""
    c = {"L": "G", "R": "D"}.get(b[-1], "") if "." in b else ""
    b = b.split(".")[0]
    if b in ("root", "pelvis", "spine05"):
        return "Bassin"
    if b in ("spine04", "spine03"):
        return "Ventre"
    if b in ("spine02", "spine01", "breast"):
        return "Poitrine"
    if b.startswith("neck"):
        return "Cou"
    if b == "jaw" or b.startswith(("tongue", "special04", "oris01", "oris02", "oris06", "oris07")):
        return "Machoire"
    if b.startswith(("clavicle", "shoulder")):
        return "Epaule" + c
    if b.startswith("upperarm"):
        return "Bras" + c
    if b.startswith("lowerarm"):
        return "AvantBras" + c
    if b.startswith(("wrist", "metacarpal", "finger1-1")):
        return "Main" + c
    if b.startswith("finger1"):
        return "Pouce" + c
    if b.startswith("finger"):
        return ("Doigts" if b.endswith("-1") else "Phalanges") + c
    if b.startswith("upperleg"):
        return "Cuisse" + c
    if b.startswith("lowerleg"):
        return "Jambe" + c
    if b.startswith(("foot", "toe")):
        return "Pied" + c
    return "Tete"  # muscles du visage


class Corps:
    """verts (tous les sommets de MakeHuman, repère Blender), uvs, groupes, poids (sommets × NOMS),
    os (nom -> position), tete (matrice : colonnes = gauche, haut, avant de sa tête)."""

    def __init__(self, bouche=None):
        self.verts, self.uvs, self.groupes = lire_obj(fichier("3dobjs/base.obj"))
        for nom, w in CIBLES:
            if bouche is not None and nom == MIMIQUE + "mouth-open":
                w = bouche
            ix, delta = lire_cible(nom)
            if len(ix):
                self.verts[ix] += w * delta
        with open(fichier("rigs/default.mhskel")) as f:
            squelette = json.load(f)
        with open(fichier("rigs/default_weights.mhw")) as f:
            brut = json.load(f)["weights"]
        self.bones, self.joints = squelette["bones"], squelette["joints"]
        self.brut = {}
        for b, paires in brut.items():
            if b in self.bones and paires:
                a = np.array(paires)
                self.brut[b] = (a[:, 0].astype(int), a[:, 1])
        self._muscler()
        self._voute()
        self._sortir()

    def tetes(self):
        j = {n: self.verts[ix].mean(0) for n, ix in self.joints.items()}
        return {b: j[d["head"]] for b, d in self.bones.items()}

    def masque(self, choix):
        w = np.zeros(len(self.verts))
        for b, (ix, p) in self.brut.items():
            if choix(b):
                np.add.at(w, ix, p)
        return np.clip(w, 0, 1)

    def _epaissir(self, debut, cote, a, b, k):
        """Épaissit un membre autour de l'axe a → b."""
        w = self.masque(lambda n: n.startswith(debut) and n.endswith("." + cote))[:, None]
        axe = (b - a) / np.linalg.norm(b - a)
        r = self.verts - a
        self.verts = self.verts + w * (k - 1) * (r - (r @ axe)[:, None] * axe)

    def _muscler(self):
        h = self.tetes()
        for c in "LR":
            coude, poignet = h["lowerarm01." + c], h["wrist." + c]
            self._epaissir("upperarm", c, h["upperarm01." + c], coude, 1.22)
            self._epaissir("lowerarm", c, coude, poignet, 1.28)
            main = self.masque(
                lambda n, c=c: n.endswith("." + c) and n.startswith(("wrist", "finger", "metacarpal"))
            )
            self.verts = self.verts + main[:, None] * 0.38 * (self.verts - poignet)
            self._epaissir("upperleg", c, h["upperleg01." + c], h["lowerleg01." + c], 1.12)
            self._epaissir("lowerleg", c, h["lowerleg01." + c], h["foot." + c], 1.25)
        # Ventre : une masse large et basse qui tombe par-dessus la ceinture.
        tronc = self.masque(lambda n: n.startswith(("spine", "root", "pelvis", "breast")))
        centre = np.array([0, (h["spine05"][1] + h["spine04"][1]) / 2 + 0.1, h["spine04"][2]])
        r = self.verts - centre
        bosse = np.exp(-((r[:, 0] / 3.2) ** 4 + (r[:, 1] / 1.9) ** 2)) * tronc
        devant = np.clip((r[:, 2] + 0.6) / 2.2, 0, 1)
        rayon = np.linalg.norm(r * [0.75, 0.55, 1], axis=1) + 1e-6
        # Chaque point du ventre est tiré vers une grosse forme ronde (pas de pointe au nombril).
        cible = r * (2.8 / rayon)[:, None]
        tire = np.where(rayon < 2.8, 0.7, 0.15) * bosse * devant
        self.verts = self.verts + tire[:, None] * (cible - r) - (bosse * devant * 0.18)[:, None] * [0, 1, 0]

    def _voute(self):
        """Posture de repos : dos voûté, tête basse tendue vers l'avant, bras pendants écartés."""
        x, y, z = [1, 0, 0], [0, 1, 0], [0, 0, 1]
        tours = {
            "spine03": rotation(x, 6),
            "spine02": rotation(x, 12),
            "spine01": rotation(x, 14),
            "neck01": rotation(x, 8),
            "neck02": rotation(x, -6),
            "neck03": rotation(x, -10),
            "head": rotation(x, -20),
        }
        for c, s in (("L", 1), ("R", -1)):
            tours["shoulder01." + c] = rotation(y, -10 * s)
            tours["upperarm01." + c] = rotation(z, -13 * s) @ rotation(y, 2 * s)
            tours["lowerarm01." + c] = rotation(y, -16 * s)
            tours["upperleg01." + c] = rotation(z, 3 * s)
        h = self.tetes()
        tour, place = {}, {}

        def visite(b):
            if b in tour:
                return
            parent = self.bones[b]["parent"]
            if parent:
                visite(parent)
                rp, tp = tour[parent], place[parent]
            else:
                rp, tp = np.eye(3), np.zeros(3)
            local = tours.get(b, np.eye(3))
            tour[b] = rp @ local
            place[b] = rp @ (h[b] - local @ h[b]) + tp

        for b in self.bones:
            visite(b)
        out, total = np.zeros_like(self.verts), np.zeros(len(self.verts))
        for b, (ix, w) in self.brut.items():
            np.add.at(out, ix, w[:, None] * (self.verts[ix] @ tour[b].T + place[b]))
            np.add.at(total, ix, w)
        libre = total < 1e-6
        out[~libre] /= total[~libre][:, None]
        out[libre] = self.verts[libre]
        self.verts = out
        self.articulations = {b: tour[b] @ h[b] + place[b] for b in self.bones}
        self.tete = tour["head"]

    def _sortir(self):
        corps = sorted({v for f in self.groupes["body"] for v, _ in f})
        bas, haut = self.verts[corps][:, 1].min(), self.verts[corps][:, 1].max()
        k = HAUTEUR / (haut - bas)
        self.echelle = k

        def blender(p):
            p = (np.atleast_2d(p) - [0, bas, 0]) * k
            return np.stack([p[:, 0], -p[:, 2], p[:, 1]], 1)

        self.verts = blender(self.verts)
        self.articulations = {b: blender(p)[0] for b, p in self.articulations.items()}
        self.os = {n: self.articulations[j] for n, (_, j) in OS.items()}
        t = self.tete
        self.tete = np.stack([t[0], -t[2], t[1]])  # lignes = axes de Blender, colonnes = tête
        self.poids = np.zeros((len(self.verts), len(NOMS)))
        for b, (ix, w) in self.brut.items():
            np.add.at(self.poids[:, NOMS.index(os_de(b))], ix, w)
        total = self.poids.sum(1, keepdims=True)
        self.poids /= np.where(total > 0, total, 1)
        self.principal = np.array(NOMS)[self.poids.argmax(1)]

    def centre(self, groupe):
        return self.verts[sorted({v for f in self.groupes[groupe] for v, _ in f})]


if __name__ == "__main__":
    c = Corps()
    print("échelle", round(c.echelle, 4))
    for n, p in c.os.items():
        print(f"{n:12s}", p.round(2))
    for g in ("helper-l-eye", "helper-r-eye", "helper-upper-teeth", "helper-lower-teeth", "helper-tongue"):
        p = c.centre(g)
        print(g, p.mean(0).round(3), (p.max(0) - p.min(0)).round(3))
