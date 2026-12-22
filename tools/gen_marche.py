"""
Squelette et balancements de Moui Barley : écrit src/shared/MouiSquelette.luau.

  python3 tools/gen_marche.py               (à relancer après tools/gen_moui.py)
  python3 tools/gen_marche.py --etude [NOM] (montre les allures enregistrées, sans rien écrire)

- Repos, Parents, Doigts, Yeux : places des os (assets/models/MouiBarley.json, écrit par gen_moui.py).
- Marche, Course : balancements du bassin, du buste, de la tête et des bras, d'après de vrais
  mouvements : « The 100STYLE Dataset » (Ian Mason, CC-BY 4.0), converti en GLB par codepawl (Hugging
  Face). L'enregistrement est découpé en cycles (deux pas) ; on garde les cycles réguliers, on en fait
  un cycle moyen, transposé sur Moui puis résumé par quelques sinus (série de Fourier) que MouiPose
  relit à chaque image. Phase : le pied gauche se pose à π/2, le droit à 3π/2.

Les jambes ne viennent pas d'ici : MouiPose les plie pour que ses pieds restent plantés au sol.
"""

import argparse
import json
import math
import os
import struct
import urllib.request
from itertools import pairwise

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.path.expanduser("~/.cache/100style")
URL = "https://huggingface.co/datasets/codepawl/100style-glb/resolve/main/skeleton/{0}/{0}_skeleton.glb"
FICHE = os.path.join(ROOT, "assets", "models", "MouiBarley.json")
SORTIE = os.path.join(ROOT, "src", "shared", "MouiSquelette.luau")

# Allure -> enregistrement, et gain des balancements du buste et des bras.
ALLURES = {
    "Marche": {"clip": "Heavyset_FW", "bassin": 1.2, "buste": 1.3, "bras": 1.5},
    "Course": {"clip": "BigSteps_FR", "bassin": 0.8, "buste": 1.1, "bras": 1.0},
}
HARMONIQUES = 4
N = 64  # images par cycle

# Os de Moui -> articulation du 100STYLE.
HAUT = {"Ventre": "Chest2", "Poitrine": "Chest4", "Cou": "Neck", "Tete": "Head"}
BRAS = {}
for _c, _m in (("G", "Left"), ("D", "Right")):
    HAUT["Epaule" + _c] = _m + "Collar"
    BRAS |= {"Bras" + _c: _m + "Shoulder", "AvantBras" + _c: _m + "Elbow", "Main" + _c: _m + "Wrist"}
SUITE = {"Bras": "AvantBras", "AvantBras": "Main", "Main": "Doigts"}


def quat_mat(q):
    x, y, z, w = np.moveaxis(q, -1, 0)
    return np.stack(
        [
            np.stack([1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], -1),
            np.stack([2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], -1),
            np.stack([2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)], -1),
        ],
        -2,
    )


def lacet(a):
    """Rotation autour de la verticale."""
    c, s, z, u = np.cos(a), np.sin(a), np.zeros_like(a), np.ones_like(a)
    return np.stack([np.stack([c, z, s], -1), np.stack([z, u, z], -1), np.stack([-s, z, c], -1)], -2)


def orthonormer(m):
    u, _, v = np.linalg.svd(m)
    d = np.sign(np.linalg.det(u @ v))
    u[..., :, 2] *= d[..., None]
    return u @ v


class Clip:
    """Un enregistrement : rotations et positions de chaque articulation, dans le monde."""

    def __init__(self, nom):
        chemin = os.path.join(CACHE, nom + ".glb")
        if not os.path.exists(chemin):
            os.makedirs(CACHE, exist_ok=True)
            urllib.request.urlretrieve(URL.format(nom), chemin)
        with open(chemin, "rb") as f:
            donnees = f.read()
        (n,) = struct.unpack("<I", donnees[12:16])
        j = json.loads(donnees[20 : 20 + n])
        brut = donnees[20 + n + 8 :]

        def tableau(i):
            a = j["accessors"][i]
            v = j["bufferViews"][a["bufferView"]]
            larg = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}[a["type"]]
            debut = v.get("byteOffset", 0) + a.get("byteOffset", 0)
            return np.frombuffer(brut, "<f4", a["count"] * larg, debut).reshape(-1, larg)

        noeuds = j["nodes"]
        anim = j["animations"][0]
        rot, pos = {}, {}
        for c in anim["channels"]:
            s = anim["samplers"][c["sampler"]]
            cible = rot if c["target"]["path"] == "rotation" else pos
            cible[c["target"]["node"]] = tableau(s["output"])
            temps = tableau(s["input"])[:, 0]
        self.dt = float(np.median(np.diff(temps)))
        self.pas = max(1, round(1 / 60 / self.dt))
        images = len(temps)
        parent = {e: i for i, x in enumerate(noeuds) for e in x.get("children", [])}
        self.R, self.P = {}, {}
        for i, x in enumerate(noeuds):
            local = quat_mat(rot[i]) if i in rot else np.broadcast_to(np.eye(3), (images, 3, 3))
            t = (
                pos[i]
                if i in pos
                else np.broadcast_to(np.array(x.get("translation", [0, 0, 0])), (images, 3))
            )
            if i in parent:
                p = noeuds[parent[i]]["name"]
                self.R[x["name"]] = self.R[p] @ local
                self.P[x["name"]] = self.P[p] + np.einsum("nij,nj->ni", self.R[p], t)
            else:
                self.R[x["name"]], self.P[x["name"]] = local, t.copy()
        self.jambe = 0.4374 + 0.4321 + 0.097

    def cycles(self):
        """Cycles réguliers en ligne droite : [(début, fin, cap)] ; un cycle commence quand le talon
        gauche se pose (le pied le plus en avant du bassin)."""
        h = self.P["Hips"]
        w = round(1.0 / self.dt)  # le cap : direction moyenne sur une seconde
        noyau = np.ones(w) / w
        v = np.stack([np.convolve(np.gradient(h[:, k], self.dt), noyau, "same") for k in (0, 2)], 1)
        cap = np.unwrap(np.arctan2(v[:, 0], v[:, 1]))
        vite = np.hypot(v[:, 0], v[:, 1])
        d = self.P["LeftAnkle"] - h
        avant = d[:, 0] * np.sin(cap) + d[:, 2] * np.cos(cap)
        avant = np.convolve(avant, np.ones(5) / 5, "same")
        pics = [
            i for i in range(3, len(avant) - 3) if avant[i] == avant[i - 3 : i + 4].max() and avant[i] > 0.05
        ]
        pics = [p for k, p in enumerate(pics) if k == 0 or p - pics[k - 1] > 15 * self.pas]
        tous = []
        for a, b in pairwise(pics):
            moy = np.arctan2(h[b, 0] - h[a, 0], h[b, 2] - h[a, 2])
            ecart = np.ptp(cap[a:b])
            tous.append((a, b, moy, ecart, vite[a:b].mean()))
        duree = np.median([b - a for a, b, *_ in tous])
        allure = np.median([t[4] for t in tous])
        self.vus = len(tous)
        bons = [
            (a, b, m)
            for a, b, m, e, s in tous
            if abs(b - a - duree) < 0.2 * duree and e < 0.6 and abs(s - allure) < 0.3 * allure
        ]
        return bons, duree * self.dt, allure

    def moyen(self):
        """Cycle moyen : rotations (articulation -> N×3×3) et positions relatives à la course du corps,
        dans le repère de sa marche (X vers sa gauche, Z devant)."""
        bons, duree, allure = self.cycles()
        R = {n: np.zeros((N, 3, 3)) for n in self.R}
        P = {n: np.zeros((N, 3)) for n in self.P}
        for a, b, cap in bons:
            t = a + (b - a) * np.arange(N) / N
            i = t.astype(int)
            k = (t - i)[:, None]
            tourne = lacet(np.array(-cap))
            route = self.P["Hips"][a] + (self.P["Hips"][b] - self.P["Hips"][a]) * ((t - a) / (b - a))[:, None]
            route[:, 1] = 0
            for n in R:
                m = self.R[n][i] * (1 - k[..., None]) + self.R[n][i + 1] * k[..., None]
                R[n] += tourne @ m
                P[n] += ((self.P[n][i] * (1 - k) + self.P[n][i + 1] * k) - route) @ tourne.T
        R = {n: orthonormer(m / len(bons)) for n, m in R.items()}
        P = {n: m / len(bons) for n, m in P.items()}
        return R, P, duree, allure, len(bons)


def etude(noms):
    for nom in noms:
        c = Clip(nom)
        if not c.cycles()[0]:
            print(nom, ": aucun cycle régulier")
            continue
        R, P, duree, allure, combien = c.moyen()

        def penche(n, R=R):  # avant (degrés) : où pointe la verticale de l'os
            v = R[n][:, :, 1].mean(0)
            return math.degrees(math.atan2(v[2], v[1]))

        epaules = np.degrees(np.ptp(np.arctan2(R["Chest4"][:, 0, 2], R["Chest4"][:, 2, 2])))
        roulis = np.degrees(np.ptp(np.arctan2(-R["Chest4"][:, 0, 1], R["Chest4"][:, 1, 1])))
        balance = np.ptp(P["LeftWrist"][:, 2] - P["LeftShoulder"][:, 2])
        ecart = np.abs(P["LeftWrist"][:, 0] - P["LeftShoulder"][:, 0]).mean()
        pieds = (P["LeftAnkle"][:, 0] - P["RightAnkle"][:, 0]).mean()
        print(
            f"{nom:16s} cycles {combien:3d}/{c.vus}  {duree:.2f} s  {allure:.2f} m/s  pas {duree * allure:.2f} m | penché {penche('Hips'):4.0f} "
            f"{penche('Chest4'):4.0f} {penche('Head'):4.0f}° | épaules {epaules:3.0f}° roulis {roulis:3.0f}° | bras {balance:.2f} m écartés {ecart:.2f} | pieds {pieds:.2f} m, bassin ±{np.ptp(P['Hips'][:, 1]) / 2 * 100:.1f} cm, côté ±{np.ptp(P['Hips'][:, 0]) / 2 * 100:.1f}"
        )


# --- Transposition sur Moui ---

F = np.diag([-1.0, 1.0, -1.0])  # 100STYLE (X sa gauche, Z devant) -> Moui (X sa droite, Z derrière)


def unite(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def euler(R):
    """Angles (rx, ry, rz) tels que R = CFrame.Angles(rx, ry, rz) = Rx·Ry·Rz."""
    return np.stack(
        [
            np.arctan2(-R[..., 1, 2], R[..., 2, 2]),
            np.arcsin(np.clip(R[..., 0, 2], -1, 1)),
            np.arctan2(-R[..., 0, 1], R[..., 0, 0]),
        ],
        -1,
    )


def tourner(a, b):
    """Plus petite rotation qui amène la direction a sur b."""
    a, b = unite(np.array(a, float)), unite(np.array(b, float))
    v, c = np.cross(a, b), float(a @ b)
    k = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + k + k @ k / (1 + c)


def transpose(m):
    return np.swapaxes(m, -1, -2)


def fourier(x, h=HARMONIQUES):
    """Colonnes -> moyenne puis (cos, sin) de chaque harmonique, en phase du jeu (pied gauche à π/2)."""
    phase = 2 * math.pi * np.arange(N) / N + math.pi / 2
    base = [np.ones(N)]
    for k in range(1, h + 1):
        base += [np.cos(k * phase), np.sin(k * phase)]
    base = np.stack(base, 1)
    coef = np.linalg.lstsq(base, x, rcond=None)[0]
    return coef, base @ coef


def transposer(fiche, reglage):
    """Balancements (N×3 angles autour de la posture moyenne) de chaque os du haut du corps."""
    os_ = {n: np.array(p) for n, p in fiche["os"].items()}
    R = Clip(reglage["clip"]).moyen()[0]
    D = {n: F @ m @ F for n, m in R.items()}
    monde = {"Bassin": D["Hips"]} | {n: D[a] for n, a in HAUT.items()}
    for nom, art in BRAS.items():
        cote = nom[-1]
        vers = os_[SUITE[nom[:-1]] + cote] - os_[nom]
        plat = np.array([-1.0 if cote == "G" else 1.0, 0, 0])  # bras à l'horizontale dans le 100STYLE
        monde[nom] = D[art] @ transpose(tourner(plat, vers))
    courbes = {}
    for nom, m in monde.items():
        parent = fiche["parents"].get(nom)
        local = transpose(monde[parent]) @ m if parent else m
        moyenne = orthonormer(local.mean(0)[None])[0]
        ecart = euler(transpose(moyenne[None]) @ local)
        gain = reglage["bassin" if nom == "Bassin" else "bras" if nom in BRAS else "buste"]
        courbes[nom] = (ecart - ecart.mean(0)) * gain
    return courbes


def nombre(v):
    t = f"{v:.4f}".rstrip("0").rstrip(".")
    return "0" if t in ("-0", "") else t


def vecteur(p):
    return "Vector3.new(" + ", ".join(nombre(v) for v in p) + ")"


def ecrire():
    with open(FICHE, encoding="utf-8") as f:
        fiche = json.load(f)
    lignes = [
        "--[[",
        "\tFichier généré par tools/gen_marche.py : ne pas modifier à la main.",
        "\tSquelette de Moui Barley au repos, posé au sol (studs ; X vers sa droite, Y en haut, Z vers",
        "\tl'arrière ; G = son côté gauche, X négatif) et balancements de sa marche et de sa course,",
        "\td'après de vrais mouvements (« The 100STYLE Dataset », Ian Mason, CC-BY 4.0) : pour chaque",
        "\tos, rx, ry et rz (radians), soit cosinus et sinus de chaque harmonique de la phase.",
        "]]",
        "",
        "return {",
        "\tRepos = {",
        *[f"\t\t{n} = {vecteur(p)}," for n, p in fiche["os"].items()],
        "\t},",
        "\tParents = {",
        *[f'\t\t{n} = "{p}",' for n, p in fiche["parents"].items()],
        "\t},",
        "\tOrdre = { -- chaque os après son parent",
        *[f'\t\t"{n}",' for n in fiche["os"]],
        "\t},",
        f"\tDoigts = {{ G = {vecteur(fiche['doigts']['G'])}, D = {vecteur(fiche['doigts']['D'])} }},",
        f"\tYeux = {{ G = {vecteur(fiche['yeux']['G'])}, D = {vecteur(fiche['yeux']['D'])} }},",
        f"\tHarmoniques = {HARMONIQUES},",
    ]
    for nom, reglage in ALLURES.items():
        lignes.append(f"\t{nom} = {{")
        for n, courbe in sorted(transposer(fiche, reglage).items()):
            coef = fourier(courbe)[0][1:]
            lignes.append(f"\t\t{n} = {{")
            lignes += ["\t\t\t{ " + ", ".join(nombre(v) for v in coef[:, a]) + " }," for a in range(3)]
            lignes.append("\t\t},")
            print(nom, n, np.degrees(np.ptp(courbe, 0) / 2).round(1))
        lignes.append("\t},")
    lignes += ["}", ""]
    with open(SORTIE, "w", encoding="utf-8") as f:
        f.write("\n".join(lignes))
    print(SORTIE)


if __name__ == "__main__":
    options = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    options.add_argument("--etude", nargs="*")
    o = options.parse_args()
    if o.etude is not None:
        etude(o.etude or sorted({p["clip"] for p in ALLURES.values()}))
    else:
        ecrire()
