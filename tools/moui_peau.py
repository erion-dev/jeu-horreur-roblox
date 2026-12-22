"""
Peau de Moui Barley : sculpture fine (rides, plis, cicatrices, veines, marques du masque de
l'infirmerie, plaies) et couleur de chaque sommet du corps très détaillé. Calcul pur (numpy) :
tools/gen_moui.py donne les sommets, reçoit le déplacement et les couleurs.

Rien de sanglant ni de frais : taches sèches, croûtes, crasse (classification d'âge du jeu).
"""

import math
from itertools import pairwise

import numpy as np


def srgb(r, g, b):
    c = np.array([r, g, b], float) / 255
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


PEAU = srgb(164, 141, 126)
PALE = srgb(186, 168, 150)
ROUGE = srgb(142, 78, 66)
BLEU = srgb(98, 88, 98)
JAUNE = srgb(158, 136, 92)
VIOLET = srgb(92, 58, 66)
CRASSE = srgb(52, 39, 30)
SEC = srgb(58, 20, 14)  # sang séché, brun
VIF = srgb(100, 42, 35)  # chair à vif
CICATRICE = srgb(178, 138, 128)


def bruit(p, taille, graine=0):
    """Bruit doux entre -1 et 1 (valeurs aux coins d'une grille, mélangées)."""
    q = p / taille + np.array([17.3, 41.7, 73.1]) + graine * 7.77
    i = np.floor(q).astype(np.int64)
    f = q - i
    u = f * f * f * (f * (f * 6 - 15) + 10)
    total = np.zeros(len(p))
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                h = (i[:, 0] + dx) * 73856093 ^ (i[:, 1] + dy) * 19349663 ^ (i[:, 2] + dz) * 83492791
                h = ((h ^ graine * 1013) * 2654435761) & 0xFFFFFFFF
                h = ((h ^ (h >> 15)) * 2246822519) & 0xFFFFFFFF
                v = ((h ^ (h >> 13)) & 0xFFFF) / 32767.5 - 1
                w = np.abs(1 - dx - u[:, 0]) * np.abs(1 - dy - u[:, 1]) * np.abs(1 - dz - u[:, 2])
                total += v * w
    return total


def nuage(p, taille, octaves=4, graine=0):
    total, poids, somme = np.zeros(len(p)), 1.0, 0.0
    for k in range(octaves):
        total += poids * bruit(p, taille / 2**k, graine + k * 31)
        somme += poids
        poids *= 0.55
    return total / somme * 1.6


def marche(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


class Peau:
    """p : sommets (N × 3, Blender), n : normales, toucher(point) : point de la peau le plus proche,
    lancer(origine, direction) : premier point de peau touché, corps : moui_corps.Corps,
    zone : os dominant de chaque sommet, part_tete : poids de la tête (0 à 1)."""

    def __init__(self, p, n, zone, part_tete, corps, toucher, lancer, graine=1963):
        self.p, self.n, self.zone, self.corps = p, n, zone, corps
        self.toucher, self.lancer = toucher, lancer
        self.rng = np.random.default_rng(graine)
        self.relief = np.zeros(len(p))
        self.couches = {
            k: np.zeros(len(p))
            for k in (
                "rouge",
                "bleu",
                "violet",
                "crasse",
                "sec",
                "vif",
                "cicatrice",
                "pale",
                "jaune",
                "humide",
            )
        }
        self.yeux = (corps.centre("helper-l-eye").mean(0) + corps.centre("helper-r-eye").mean(0)) / 2
        self.v = (p - self.yeux) @ corps.tete  # repère du visage : gauche, haut, avant
        self.dedans = marche(0.2, 0.8, part_tete)  # 1 sur la tête, fondu dans le cou
        self.visage = part_tete > 0.3

    # --- Outils ---

    def monde(self, u, v, w):
        return self.yeux + self.corps.tete @ np.array([u, v, w], float)

    def face(self, u, v):
        """Point du visage vu de face."""
        avant = self.corps.tete[:, 2]
        return self.lancer(self.monde(u, v, 1.0), -avant)

    def crane(self, azimut, hauteur):
        """Point du crâne : azimut (0 devant, 90 à sa gauche), hauteur (0 à la tempe, 90 en haut)."""
        a, h = math.radians(azimut), math.radians(hauteur)
        d = np.array([math.sin(a) * math.cos(h), math.sin(h), math.cos(a) * math.cos(h)])
        centre = self.monde(0, 0.1, -0.4)
        d = self.corps.tete @ d
        return self.lancer(centre + d * 3, -d)

    def ligne(self, points, trembler=0.0, pas=0.03):
        """Ligne brisée posée sur la peau, irrégulière."""
        points = [np.asarray(q, float) for q in points if q is not None]
        fine = [points[0]]
        for a, b in pairwise(points):
            k = max(1, int(np.linalg.norm(b - a) / pas))
            for i in range(1, k + 1):
                q = a + (b - a) * i / k
                if trembler and i < k:
                    q = q + self.rng.normal(0, trembler, 3)
                fine.append(self.toucher(q))
        return np.array(fine)

    def distance(self, ligne, portee):
        """Sommets proches d'une ligne : (indices, distance, avancée 0 → 1 le long de la ligne)."""
        bas, haut = ligne.min(0) - portee, ligne.max(0) + portee
        ix = np.nonzero(((self.p >= bas) & (self.p <= haut)).all(1))[0]
        q = self.p[ix]
        meilleur, long = np.full(len(ix), 1e9), np.zeros(len(ix))
        if len(ligne) == 1:
            return ix, np.linalg.norm(q - ligne[0], axis=1), long
        for k, (a, b) in enumerate(pairwise(ligne)):
            ab = b - a
            t = np.clip(((q - a) @ ab) / max(ab @ ab, 1e-12), 0, 1)
            d = np.linalg.norm(q - a - t[:, None] * ab, axis=1)
            mieux = d < meilleur
            meilleur[mieux] = d[mieux]
            long[mieux] = (k + t[mieux]) / (len(ligne) - 1)
        garde = meilleur < portee
        return ix[garde], meilleur[garde], long[garde]

    def trait(
        self, ligne, largeur, hauteur, bourrelet=0.0, effile=0.35, couche=None, force=1.0, flou=1.0, seul=None
    ):
        """Creux (hauteur < 0) ou bosse (> 0) le long d'une ligne, effilée aux bouts ; bourrelet :
        peau repoussée de chaque côté ; couche : couleur déposée au même endroit."""
        ix, d, s = self.distance(ligne, largeur * 4)
        if seul is not None:
            garde = seul[ix]
            ix, d, s = ix[garde], d[garde], s[garde]
        hauteur = hauteur * (1 + 0.45 * bruit(self.p[ix], 0.11, 7))
        bout = marche(0, effile, s) * marche(0, effile, 1 - s) if effile else 1.0
        coeur = np.exp(-((d / largeur) ** 2)) * bout
        self.relief[ix] += hauteur * coeur
        if bourrelet:
            self.relief[ix] += bourrelet * np.exp(-(((d - 1.9 * largeur) / largeur) ** 2)) * bout
        if couche:
            tache = np.exp(-((d / (largeur * flou)) ** 2)) * bout * force
            self.couches[couche][ix] = np.maximum(self.couches[couche][ix], tache)
        return ix, d, coeur

    def rond(self, centre, rayon, hauteur=0.0, couche=None, force=1.0, dur=2):
        ix, d, _ = self.distance(np.array([centre]), rayon * 2.2)
        k = np.exp(-((d / rayon) ** (2 * dur) if dur > 1 else (d / rayon) ** 2))
        self.relief[ix] += hauteur * k
        if couche:
            self.couches[couche][ix] = np.maximum(self.couches[couche][ix], k * force)
        return ix, d, k

    def veine(self, depart, vers, longueur, largeur=0.011, hauteur=0.009, branches=2, bleu=0.5):
        """Veine gonflée qui serpente, avec des branches."""
        q = self.toucher(np.asarray(depart, float))
        d = np.asarray(vers, float) / np.linalg.norm(vers)
        points, pas = [q], 0.045
        for _ in range(int(longueur / pas)):
            d = d + self.rng.normal(0, 0.33, 3)
            d /= np.linalg.norm(d)
            q = self.toucher(q + d * pas)
            points.append(q)
            d = 0.75 * d + 0.25 * np.asarray(vers, float) / np.linalg.norm(vers)
        ligne = np.array(points)
        self.trait(ligne, largeur, hauteur, effile=0.3, couche="bleu", force=bleu, flou=1.7)
        for _ in range(branches):
            k = self.rng.integers(1, max(2, len(points) - 2))
            self.veine(
                points[k],
                np.asarray(vers, float) + self.rng.normal(0, 0.7, 3),
                longueur * 0.45,
                largeur * 0.75,
                hauteur * 0.7,
                0,
                bleu * 0.8,
            )

    # --- Tête ---

    def tete(self):
        u, v, w = self.v.T
        r = self.rng
        dans = self.dedans

        def bosse(cu, cv, ru, rv, h, devant=True):
            m = np.exp(-(((u - cu) / ru) ** 2) - ((v - cv) / rv) ** 2) * dans
            if devant:
                m = m * marche(-0.25, 0.0, w)
            self.relief += h * m
            return m

        # Arcade sourcilière lourde, pommettes, tempes creuses, menton.
        for s in (1, -1):
            bosse(s * 0.15, 0.115, 0.13, 0.035, 0.034)
            bosse(s * 0.27, 0.075, 0.07, 0.04, 0.016)
            bosse(s * 0.3, -0.16, 0.08, 0.06, 0.016)
            bosse(s * 0.38, 0.08, 0.07, 0.14, -0.02, False)
            bosse(s * 0.36, -0.42, 0.1, 0.13, 0.03, False)  # mâchoires serrées
            bosse(s * 0.24, -0.33, 0.06, 0.09, -0.02)  # joues creusées
        # Rides du front, creusées par la colère (elles plongent vers le nez).
        for k, haut in enumerate((0.18, 0.245, 0.32, 0.39)):
            large = 0.36 - 0.035 * k
            pts = [
                self.face(
                    x,
                    haut
                    - 0.05 * math.exp(-(((x - 0.01 * k) / 0.1) ** 2))
                    + 0.014 * math.sin(11 * x + 2.3 * k)
                    - 0.2 * x * x,
                )
                for x in np.linspace(-large - 0.03 * (k % 2), large, 9)
            ]
            self.trait(
                self.ligne(pts, 0.006),
                0.019,
                -0.017 + 0.002 * k,
                0.012,
                effile=0.45,
                couche="crasse",
                force=0.3,
            )
        # Rides du lion : deux plis profonds entre les sourcils, un pli en travers du nez.
        for s, x in ((1, 0.034), (-1, 0.03)):
            self.trait(
                self.ligne(
                    [
                        self.face(s * x, 0.0),
                        self.face(s * x * 1.3, 0.07),
                        self.face(s * x * 0.8, 0.15 + 0.02 * s),
                    ],
                    0.003,
                ),
                0.015,
                -0.027,
                0.013,
                couche="crasse",
                force=0.45,
            )
        self.trait(
            self.ligne([self.face(-0.06, 0.0), self.face(0, -0.022), self.face(0.06, 0.004)], 0.002),
            0.01,
            -0.016,
            0.005,
            couche="crasse",
            force=0.4,
        )
        self.trait(
            self.ligne([self.face(-0.05, -0.05), self.face(0, -0.062), self.face(0.05, -0.046)], 0.002),
            0.008,
            -0.009,
            0.004,
        )
        for s in (1, -1):
            # Poches sous les yeux (deux plis), pattes d'oie.
            for bas, prof in ((0.085, -0.014), (0.125, -0.011)):
                pts = [
                    self.face(s * (0.15 + 0.115 * math.cos(a)), -bas * math.sin(a) + 0.005)
                    for a in np.linspace(0.25, math.pi - 0.2, 7)
                ]
                self.trait(self.ligne(pts, 0.002), 0.01, prof, 0.008, couche="violet", force=0.4, flou=2)
            for k, a in enumerate((0.45, 0.1, -0.3, -0.7)):
                d0 = self.face(s * 0.265, 0.01 + 0.02 * a)
                d1 = self.face(s * (0.265 + 0.1 * math.cos(a)), 0.01 + 0.13 * math.sin(a))
                if d0 is not None and d1 is not None:
                    self.trait(self.ligne([d0, d1], 0.003), 0.008, -0.009, 0.003)
            # Sillon du nez à la bouche, doublé dans la joue ; plis au coin de la bouche.
            self.trait(
                self.ligne(
                    [
                        self.face(s * 0.105, -0.17),
                        self.face(s * 0.17, -0.27),
                        self.face(s * 0.215, -0.4),
                        self.face(s * 0.2, -0.52),
                    ],
                    0.003,
                ),
                0.017,
                -0.028,
                0.012,
                couche="crasse",
                force=0.5,
            )
            self.trait(
                self.ligne(
                    [self.face(s * 0.255, -0.24), self.face(s * 0.285, -0.36), self.face(s * 0.26, -0.5)],
                    0.004,
                ),
                0.012,
                -0.013,
                0.006,
                couche="crasse",
                force=0.3,
            )
            self.trait(
                self.ligne(
                    [self.face(s * 0.16, -0.5), self.face(s * 0.19, -0.58), self.face(s * 0.17, -0.66)], 0.003
                ),
                0.012,
                -0.014,
                0.006,
                couche="crasse",
                force=0.3,
            )
        self.trait(
            self.ligne([self.face(-0.1, -0.56), self.face(0, -0.572), self.face(0.1, -0.558)], 0.003),
            0.011,
            -0.014,
            0.004,
            couche="crasse",
            force=0.4,
        )

        # Crâne enfoncé en haut à gauche, longue cicatrice refermée en travers.
        creux = self.crane(48, 56)
        ix, d, _ = self.distance(np.array([creux]), 0.5)
        self.relief[ix] -= 0.075 * np.exp(-((d / 0.2) ** 2))
        self.relief[ix] += 0.02 * np.exp(-(((d - 0.25) / 0.05) ** 2))
        coupe = self.ligne(
            [
                self.crane(12, 34),
                self.crane(24, 48),
                self.crane(50, 58),
                self.crane(84, 62),
                self.crane(112, 46),
                self.crane(124, 28),
            ],
            0.007,
        )
        self.trait(coupe, 0.02, -0.022, 0.017, effile=0.12, couche="cicatrice", force=0.9, flou=1.9)
        for k in range(3, len(coupe) - 3, 4):  # peau tirée de travers, tous les deux centimètres
            t = coupe[min(k + 1, len(coupe) - 1)] - coupe[k - 1]
            cote = np.cross(t, self.normale(coupe[k]))
            cote = cote / np.linalg.norm(cote) * r.uniform(0.045, 0.07)
            self.trait(
                self.ligne([coupe[k] - cote, coupe[k], coupe[k] + cote], 0.003),
                0.008,
                -0.009,
                0.005,
                couche="cicatrice",
                force=0.6,
            )
        # Bosses du crâne.
        for a, h, rayon, haut in (
            (-60, 60, 0.12, 0.022),
            (-20, 72, 0.1, 0.014),
            (170, 45, 0.15, 0.02),
            (-120, 35, 0.12, 0.016),
        ):
            self.rond(self.crane(a, h), rayon, haut, dur=1)

        # Le masque de l'infirmerie, sanglé des années durant : empreinte à vif autour du nez et de
        # la bouche, et sillon des sangles sur les joues jusqu'à la nuque.
        tour = []
        for a in np.linspace(0, 2 * math.pi, 40, endpoint=False):
            x, y = math.sin(a), math.cos(a)
            tour.append(self.face((0.215 + 0.045 * (1 - y) / 2) * x, -0.33 + (0.27 if y > 0 else 0.33) * y))
        tour.append(tour[0])
        anneau = self.ligne(tour, 0.003)
        ix, d, _ = self.trait(anneau, 0.021, -0.02, 0.014, effile=0)
        rongee = marche(-0.35, 0.45, nuage(self.p[ix], 0.09, 3, 5))
        self.couches["vif"][ix] = np.maximum(self.couches["vif"][ix], np.exp(-((d / 0.03) ** 2)) * rongee)
        self.couches["rouge"][ix] = np.maximum(self.couches["rouge"][ix], np.exp(-((d / 0.07) ** 2)) * 0.9)
        self.relief[ix] -= 0.008 * rongee * np.exp(-((d / 0.025) ** 2)) * nuage(self.p[ix], 0.02, 2, 9)
        for s in (1, -1):
            for v0, v1 in ((-0.13, -0.02), (-0.4, -0.3)):
                pts = [self.face(s * 0.235, v0), self.face(s * 0.33, v0 + 0.02)]
                for q in (0.45, 0.25, 0.0, -0.2):
                    o = self.monde(s * 1.2, v1 + (0 if v0 > -0.3 else 0.02), -0.62 + q * 0.9)
                    pts.append(self.lancer(o, self.corps.tete @ np.array([-s, 0, 0.0])))
                sangle = self.ligne(pts, 0.002)
                self.trait(
                    sangle,
                    0.026,
                    -0.012,
                    0.008,
                    effile=0.1,
                    couche="rouge",
                    force=0.75,
                    flou=1.7,
                    seul=self.visage,
                )
                ix, d, _ = self.distance(sangle, 0.06)
                ix, d = ix[self.visage[ix]], d[self.visage[ix]]
                self.couches["vif"][ix] = np.maximum(
                    self.couches["vif"][ix],
                    0.7 * np.exp(-((d / 0.024) ** 2)) * marche(0.1, 0.6, nuage(self.p[ix], 0.12, 3, 15)),
                )

        # Entaille dans le sourcil droit, au-dessus de l'œil mort, qui descend sur la joue.
        coup = self.ligne([self.face(-0.1, 0.2), self.face(-0.135, 0.1), self.face(-0.15, 0.05)], 0.003)
        self.trait(coup, 0.013, -0.018, 0.012, couche="cicatrice", force=0.9, flou=2)
        coup = self.ligne([self.face(-0.17, -0.07), self.face(-0.2, -0.17), self.face(-0.245, -0.3)], 0.004)
        self.trait(coup, 0.014, -0.016, 0.012, couche="cicatrice", force=0.9, flou=2)

        # Veines des tempes et du crâne, plis de graisse de la nuque.
        for s in (1, -1):
            self.veine(
                self.crane(s * 62, 8),
                self.corps.tete @ np.array([s * 0.1, 0.9, -0.5]),
                0.5,
                0.012,
                0.012,
                3,
                0.7,
            )
            self.veine(
                self.crane(s * 82, 0), self.corps.tete @ np.array([0, 0.7, -0.7]), 0.4, 0.01, 0.009, 2, 0.6
            )
        self.veine(
            self.face(0.06, 0.2), self.corps.tete @ np.array([0.12, 0.95, -0.2]), 0.3, 0.012, 0.012, 1, 0.6
        )
        for k, h in enumerate((-0.12, -0.3, -0.48)):
            pts = []
            for a in np.linspace(-0.42, 0.42, 9):
                pts.append(self.lancer(self.monde(a, h + 0.25 * a * a, -3), self.corps.tete[:, 2]))
            self.trait(self.ligne(pts, 0.004), 0.028, -0.045, 0.028, effile=0.25, couche="crasse", force=0.6)

        # Couleurs du visage : orbites bleuies, nez et oreilles rouges, bouche à vif, coulures.
        ox = np.minimum(np.hypot((u - 0.15) / 1.15, v + 0.01), np.hypot((u + 0.15) / 1.15, v + 0.01))
        devant = marche(-0.2, 0.0, w) * dans
        self.pose("violet", 0.85 * np.exp(-((ox / 0.115) ** 3)) * devant)
        self.pose("bleu", 0.5 * np.exp(-((ox / 0.17) ** 2)) * devant)
        self.pose("rouge", 0.95 * np.exp(-((ox / 0.062) ** 4)) * devant)
        self.pose(
            "rouge", 0.65 * np.exp(-(np.hypot(u / 0.1, (v + 0.2) / 0.09) ** 2)) * marche(0.05, 0.2, w) * dans
        )
        self.pose(
            "rouge",
            0.6 * marche(0.41, 0.48, np.abs(u)) * marche(-0.35, -0.1, v) * marche(0.25, 0.1, v) * dans,
        )
        bouche = np.hypot(u / 0.17, (v + 0.42) / 0.125)
        self.pose("vif", 0.95 * marche(1.22, 0.98, bouche) * devant)
        self.pose("humide", marche(1.25, 0.95, bouche) * devant)
        self.pose("sec", 0.75 * marche(1.7, 1.0, bouche + 0.25 * nuage(self.p, 0.07, 3, 3)) * devant)
        for x, bas, large in (
            (0.02, -0.66, 0.018),
            (0.09, -0.74, 0.014),
            (-0.07, -0.7, 0.02),
            (-0.13, -0.6, 0.012),
        ):
            pts = [
                q
                for q in (self.face(x + 0.012 * math.sin(20 * h), h) for h in np.linspace(-0.51, bas, 7))
                if q is not None
            ]
            if len(pts) > 1:
                self.trait(
                    self.ligne(pts, 0.002), large, 0.0025, effile=0.25, couche="sec", force=0.9, flou=1.1
                )
        self.dans_bouche = marche(1.15, 0.9, bouche) * marche(0.12, 0.02, w) * dans * (w > -0.45)
        self.pose("humide", 0.5 * np.exp(-(((v - 0.25) / 0.2) ** 2)) * devant)

    def normale(self, q):
        ix, *_ = self.distance(np.array([q]), 0.05)
        m = self.n[ix].mean(0) if len(ix) else np.array([0, -1.0, 0])
        return m / np.linalg.norm(m)

    def pose(self, couche, valeur):
        self.couches[couche] = np.maximum(self.couches[couche], valeur)

    # --- Corps ---

    def corps_entier(self):
        p, r = self.p, self.rng
        os = self.corps.os
        tronc = np.isin(self.zone, ("Ventre", "Poitrine", "Bassin", "EpauleG", "EpauleD"))
        hors = 1 - self.dedans
        # Graisse irrégulière, cellulite sur les flancs et le dos.
        self.relief += (
            hors * 0.02 * nuage(p, 0.55, 2, 21)
            + tronc * 0.012 * nuage(p, 0.2, 2, 22)
            + 0.004 * nuage(p, 0.07, 2, 23)
        )

        def devant(x, z):
            return self.lancer(np.array([x, -6.0, z]), np.array([0, 1.0, 0]))

        def dos(x, z):
            return self.lancer(np.array([x, 6.0, z]), np.array([0, -1.0, 0]))

        ventre, poitrine = os["Ventre"][2], os["Poitrine"][2]
        # Plis de graisse des flancs et du ventre ; colonne vertébrale en creux.
        for z, prof in ((ventre + 0.12, -0.05), (ventre - 0.42, -0.04)):
            for s in (1, -1):
                pts = [devant(s * x, z - 0.16 * (x - 0.9)) for x in np.linspace(0.75, 1.45, 5)]
                self.trait(self.ligne(pts, 0.008), 0.045, prof, 0.03, effile=0.4, couche="crasse", force=0.5)
                pts = [dos(s * x, z + 0.1 - 0.12 * x) for x in np.linspace(0.35, 1.3, 6)]
                self.trait(
                    self.ligne(pts, 0.008), 0.05, prof * 1.2, 0.035, effile=0.4, couche="crasse", force=0.5
                )
        self.trait(
            self.ligne([dos(0, z) for z in np.linspace(ventre - 0.6, poitrine + 0.7, 9)], 0.004),
            0.06,
            -0.035,
            0.0,
            effile=0.3,
        )
        for z in np.linspace(ventre - 0.3, poitrine + 0.75, 9):
            q = dos(0, z)
            if q is not None:
                self.rond(q, 0.055, 0.03, dur=1)
        # Vergetures violettes sur les flancs du ventre.
        for s in (1, -1):
            for k in range(22):
                x, z = s * (0.6 + 0.036 * k + r.uniform(-0.01, 0.01)), ventre - 0.5 + r.uniform(0, 0.35)
                a, b = devant(x, z), devant(x + s * 0.05, z + r.uniform(0.15, 0.38))
                if a is not None and b is not None:
                    self.trait(
                        self.ligne([a, b], 0.006), 0.009, -0.005, 0.002, couche="violet", force=0.38, flou=1.4
                    )
        # Cicatrices : grands coups refermés sur la poitrine, l'épaule et le dos.
        coups = [
            (
                [devant(0.75, poitrine + 0.62), devant(0.25, poitrine + 0.35), devant(-0.3, poitrine + 0.0)],
                0.022,
            ),
            (
                [devant(-0.95, poitrine + 0.3), devant(-0.6, poitrine - 0.05), devant(-0.45, poitrine - 0.4)],
                0.018,
            ),
            ([devant(0.2, ventre - 0.1), devant(0.65, ventre - 0.25), devant(1.0, ventre - 0.2)], 0.02),
        ]
        for z0, x0, pente in (
            (0.75, -0.9, -0.5),
            (0.5, -1.0, -0.45),
            (0.15, -0.8, -0.55),
            (0.6, 1.0, -0.6),
            (-0.1, -0.9, -0.3),
        ):
            coups.append(
                ([dos(x0 * (1 - t * 1.7), poitrine + z0 + pente * t) for t in np.linspace(0, 1, 5)], 0.02)
            )
        for pts, large in coups:
            self.trait(
                self.ligne(pts, 0.012),
                large,
                0.012,
                -0.012,
                effile=0.25,
                couche="cicatrice",
                force=0.9,
                flou=1.6,
            )
        # Plaies rondes et croûtes.
        ix = np.nonzero(tronc | np.isin(self.zone, ("BrasG", "BrasD", "AvantBrasG", "AvantBrasD")))[0]
        for k in r.choice(ix, 46, replace=False):
            rayon = r.uniform(0.018, 0.055)
            self.rond(p[k], rayon * 1.8, 0.0, "rouge", 0.8, dur=1)
            if r.random() < 0.5:
                self.rond(p[k], rayon, 0.008, "sec", 0.9)
            else:
                self.rond(p[k], rayon, -0.012, "vif", 0.8)
        # Bleus.
        for k in r.choice(ix, 9, replace=False):
            taille = r.uniform(0.18, 0.34)
            self.rond(p[k], taille, 0.0, "violet", 0.5, dur=1)
            self.rond(p[k], taille * 1.4, 0.0, "jaune", 0.45, dur=1)
        # Veines : cou, bras, avant-bras, dos des mains, poitrine.
        for c, s in (("G", 1), ("D", -1)):
            bras, coude, main, doigts = os["Bras" + c], os["AvantBras" + c], os["Main" + c], os["Doigts" + c]
            for _ in range(4):
                cote = np.array([s * r.uniform(0.2, 1), -r.uniform(0.2, 1), 0]) * 0.5
                self.veine(bras + (coude - bras) * 0.35 + cote, coude - bras, 0.8, 0.015, 0.013, 2, 0.55)
            for _ in range(6):
                cote = np.array([s * r.uniform(-0.2, 1), -r.uniform(-0.3, 1), 0]) * 0.4
                self.veine(coude + (main - coude) * 0.2 + cote, main - coude, 0.95, 0.015, 0.014, 2, 0.6)
            for k in range(4):
                cote = np.array([s * 0.3, 0.12 - 0.1 * k, 0])
                self.veine(main + (doigts - main) * 0.15 + cote, doigts - main, 0.5, 0.012, 0.012, 1, 0.55)
            self.veine(devant(s * 0.75, poitrine + 0.75), [-s * 0.6, 0, -0.5], 0.7, 0.013, 0.009, 3, 0.5)
            self.veine(devant(s * 0.5, ventre + 0.25), [s * 0.2, 0, -1], 0.6, 0.012, 0.007, 2, 0.45)
            # Rougeurs : coudes, phalanges ; mains noires de crasse et tachées.
            for q, taille in (
                (coude, 0.36),
                (doigts, 0.26),
                (os["Phalanges" + c], 0.22),
                (os["Pouce" + c], 0.2),
            ):
                d = np.linalg.norm(p - q, axis=1)
                self.pose("rouge", 0.65 * np.exp(-((d / taille) ** 2)) * hors)
            le_long = np.clip(((p - coude) @ (main - coude)) / ((main - coude) @ (main - coude)), 0, 2)
            membre = np.isin(
                self.zone, tuple(n + c for n in ("AvantBras", "Main", "Doigts", "Phalanges", "Pouce"))
            )
            n1 = nuage(p, 0.3, 4, 41 + s)
            self.pose("crasse", membre * marche(0.35, 1.5, le_long + 0.45 * n1) * 0.85)
            self.pose("sec", membre * marche(0.8, 1.35, le_long + 0.5 * nuage(p, 0.22, 4, 51 + s)) * 0.85)
        # Taches sèches : ce qui a coulé de la bouche sur la poitrine et le ventre.
        x, z = p[:, 0], p[:, 2]
        haut = poitrine + 0.95
        coule = (
            np.exp(-((x / (0.3 + 0.12 * np.clip(haut - z, 0, 3))) ** 2))
            * marche(haut + 0.2, haut - 0.1, z)
            * marche(ventre - 0.6, haut - 0.4, z)
        )
        raies = nuage(np.stack([x * 1.0, p[:, 1] * 0.3, z * 0.16], 1), 0.16, 3, 61)
        self.pose("sec", tronc * (p[:, 1] < 0) * marche(0.35, 0.85, coule + 0.55 * raies) * 0.85)
        self.pose(
            "sec",
            hors * marche(0.62, 0.8, nuage(p, 0.12, 2, 71)) * marche(0.0, 0.6, nuage(p, 0.9, 2, 72)) * 0.8,
        )
        # Crasse des épaules, du ventre et sous la ceinture.
        self.pose("crasse", hors * marche(0.15, 0.9, nuage(p, 0.8, 4, 81)) * 0.6)
        self.pose(
            "crasse", tronc * marche(ventre - 0.45, ventre - 1.1, z + 0.25 * nuage(p, 0.3, 3, 82)) * 0.45
        )

    # --- Couleur ---

    def couleurs(self, creux):
        """Couleur (linéaire) et rugosité de chaque sommet ; creux : 0 à 1 (plis encrassés)."""
        p = self.p
        c = np.tile(PEAU, (len(p), 1))

        def melange(vers, force):
            nonlocal c
            c = c + (vers - c) * np.clip(force, 0, 1)[:, None]

        melange(PALE, 0.7 * marche(0.0, 0.8, nuage(p, 0.5, 3, 91)))
        melange(BLEU, 0.42 * marche(0.05, 0.8, nuage(p, 0.33, 4, 92)))  # marbrures
        melange(ROUGE, 0.38 * marche(0.1, 0.9, nuage(p, 0.25, 4, 93)))
        melange(JAUNE, 0.3 * marche(0.1, 0.9, nuage(p, 0.6, 3, 94)))
        k = self.couches
        melange(PALE, k["pale"])
        melange(JAUNE, k["jaune"] * 0.6)
        melange(ROUGE, k["rouge"] * 0.75)
        melange(BLEU, k["bleu"] * 0.75)
        melange(VIOLET, k["violet"] * 0.72)
        melange(CICATRICE, k["cicatrice"] * 0.7)
        melange(VIF, k["vif"] * 0.88)
        grain = 0.35 * nuage(p, 0.05, 3, 95)
        melange(CRASSE, 0.8 * marche(0.25, 0.9, k["crasse"] * 0.75 + 0.85 * creux + 0.4 * grain))
        melange(SEC, 0.92 * marche(0.35, 0.75, k["sec"] + 0.5 * grain))
        if hasattr(self, "dans_bouche"):
            melange(srgb(46, 14, 13), self.dans_bouche)
        c = c * (1 + 0.1 * nuage(p, 0.035, 2, 96))[:, None]
        rug = 0.56 + 0.1 * nuage(p, 0.3, 3, 97)
        rug = (
            rug
            + 0.22 * marche(0.3, 0.9, k["crasse"] + creux)
            - 0.2 * k["humide"]
            - 0.14 * k["vif"]
            - 0.05 * k["sec"]
        )
        return np.clip(c, 0.002, 1), np.clip(rug, 0.22, 0.95)
