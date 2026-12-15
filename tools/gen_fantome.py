#!/usr/bin/env python3
"""
Le fantôme de la petite fille (la silhouette au bout du couloir : FrissonController), modèle 3D
fait dans Blender (module Python) et écrit dans assets/models/Fillette.fbx.

Corps : maillage de base de MakeHuman (dépôt makehumancommunity/makehuman, version figée par
COMMIT ; maillage, cibles et squelette publiés en CC0, voir assets/source/makehuman/README.md).
  - cibles « macrodetails » : fillette d'environ 9 ans (mélange enfant / bébé), mince ;
  - squelette de MakeHuman (articulations = moyennes de sommets, poids de chaque os) : les bras
    tombent le long du corps, coudes à peine pliés, jambes serrées, tête penchée sur le côté ;
  - triangles réduits sous la limite de Roblox.
Le reste est construit ici :
  - chemise de nuit : buste et manches évasées gonflés autour du corps, jupe longue en cloche
    avec des plis et un ourlet effiloché ;
  - longs cheveux noirs : calotte (aide « helper-hair » de MakeHuman) et 270 mèches en rubans
    qui tombent avec la gravité sans traverser le corps, devant le visage (une fente au milieu
    laisse voir les yeux) ;
  - deux yeux pâles (Neon dans le jeu).
Quatre objets, un par couleur (Roblox ne garde que la géométrie : les couleurs et matériaux sont
posés par le jeu d'après le nom de chaque MeshPart) : Peau, Chemise, Cheveux, Yeux. Devant vers
-Z de Roblox, origine au milieu du dessous (pieds).

Utilisation (depuis la racine du dépôt) :
  python3 tools/gen_fantome.py                      écrit le FBX
  python3 tools/gen_fantome.py --apercu dossier     et rend des images (face, trois quarts,
                                                    profil, dans le noir à la lampe)
Hauteur en jeu : HEIGHTS de src/server/Services/ModelService.luau (Fillette).
"""

import argparse
import json
import math
import os
import random
import sys
import urllib.request

import bpy
import numpy as np
from mathutils import Vector, kdtree

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "models", "Fillette.fbx")
CACHE = os.path.join(os.path.expanduser("~"), ".cache", "moui-fantome")
COMMIT = "a8bc2d54ff0ac92e78ff71431b1023eda42bf482"
URL = "https://raw.githubusercontent.com/makehumancommunity/makehuman/" + COMMIT + "/makehuman/data/{}"

CHILD = 0.8  # part « enfant » (11 ans) du mélange, le reste « bébé » : environ 9 ans
THIN = 0.55  # vers « maigre » (0 = poids moyen)
TARGETS = "targets/macrodetails/{}.target"
MORPH = [
    ("caucasian-female-child", CHILD),
    ("caucasian-female-baby", 1 - CHILD),
    ("universal-female-child-averagemuscle-averageweight", CHILD * (1 - THIN)),
    ("universal-female-child-averagemuscle-minweight", CHILD * THIN),
    ("universal-female-baby-averagemuscle-averageweight", (1 - CHILD) * (1 - THIN)),
    ("universal-female-baby-averagemuscle-minweight", (1 - CHILD) * THIN),
]
MAX_TRIS = {"Peau": 9000, "Chemise": 9000, "Cheveux": 19000, "Yeux": 400}
COLORS = {  # pour l'aperçu seulement (le jeu pose les siennes : FrissonController)
    "Peau": (0.55, 0.60, 0.64),
    "Chemise": (0.70, 0.69, 0.64),
    "Cheveux": (0.015, 0.015, 0.018),
    "Yeux": (0.89, 0.87, 0.78),
}

HAND = ("wrist", "finger", "metacarpal", "thumb")
HEADISH = ("neck", "head", "jaw", "eye", "oculi", "orbicularis", "levator", "tongue", "temporalis",
           "special04", "special05", "special06", "risorius", "oris", "mandible", "nasal", "eyebrows")
LEGS = ("upperleg", "lowerleg", "foot", "toe")


def fetch(rel):
    path = os.path.join(CACHE, rel)
    if not os.path.exists(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        print("téléchargement de", rel)
        urllib.request.urlretrieve(URL.format(rel), path)
    return path


# --- Maillage, cibles, squelette (unités de MakeHuman : décimètres, Y en haut, devant +Z) ---


def load_obj(path):
    verts, groups, cur = [], {}, "default"
    with open(path) as f:
        for line in f:
            if line.startswith("v "):
                verts.append([float(t) for t in line.split()[1:4]])
            elif line.startswith("g "):
                cur = line[2:].strip()
            elif line.startswith("f "):
                groups.setdefault(cur, []).append([int(t.split("/")[0]) - 1 for t in line.split()[1:]])
    return np.array(verts), groups


def load_target(path):
    idx, delta = [], []
    with open(path) as f:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            p = line.split()
            idx.append(int(p[0]))
            delta.append([float(p[1]), float(p[2]), float(p[3])])
    return np.array(idx, dtype=int), np.array(delta)


def rotation(axis, angle):
    axis = np.asarray(axis, float)
    axis = axis / np.linalg.norm(axis)
    x, y, z = axis
    c, s = math.cos(angle), math.sin(angle)
    C = 1 - c
    return np.array([
        [c + x * x * C, x * y * C - z * s, x * z * C + y * s],
        [y * x * C + z * s, c + y * y * C, y * z * C - x * s],
        [z * x * C - y * s, z * y * C + x * s, c + z * z * C],
    ])


def turn(a, b):
    """Rotation qui amène la direction a sur la direction b."""
    a = np.asarray(a, float) / np.linalg.norm(a)
    b = np.asarray(b, float) / np.linalg.norm(b)
    axis = np.cross(a, b)
    s = np.linalg.norm(axis)
    if s < 1e-9:
        return np.eye(3)
    return rotation(axis, math.atan2(s, float(np.dot(a, b))))


def unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


class Rig:
    def __init__(self, verts):
        with open(fetch("rigs/default.mhskel")) as f:
            skel = json.load(f)
        with open(fetch("rigs/default_weights.mhw")) as f:
            weights = json.load(f)["weights"]
        self.bones = skel["bones"]
        joint = {n: verts[ix].mean(0) for n, ix in skel["joints"].items()}
        self.head = {b: joint[d["head"]] for b, d in self.bones.items()}
        self.tail = {b: joint[d["tail"]] for b, d in self.bones.items()}
        self.order, seen = [], set()

        def visit(b):
            if b in seen:
                return
            parent = self.bones[b]["parent"]
            if parent:
                visit(parent)
            seen.add(b)
            self.order.append(b)

        for b in self.bones:
            visit(b)
        n = len(verts)
        self.weights = {}
        total = np.zeros(n)
        for b, pairs in weights.items():
            if b in self.bones and pairs:
                arr = np.array(pairs)
                idx, w = arr[:, 0].astype(int), arr[:, 1]
                self.weights[b] = (idx, w)
                np.add.at(total, idx, w)
        self.total = total
        # Os dominant de chaque sommet (pour trier tête, mains, jambes…).
        best = np.full(n, -1.0)
        self.main = np.array([""] * n, dtype=object)
        for b, (idx, w) in self.weights.items():
            better = w > best[idx]
            best[idx[better]] = w[better]
            self.main[idx[better]] = b

    def pose(self, verts, aims, turns):
        """aims : os -> (articulation visée : nom d'un os dont la tête est visée, direction
        voulue dans le monde) ; turns : os -> rotation dans les axes du monde au repos."""
        R, t = {}, {}
        for b in self.order:
            parent = self.bones[b]["parent"]
            Rp, tp = (R[parent], t[parent]) if parent else (np.eye(3), np.zeros(3))
            h = self.head[b]
            if b in aims:
                towards, want = aims[b]
                rest = self.head[towards] - h
                L = Rp.T @ turn(Rp @ rest, want) @ Rp
            else:
                L = turns.get(b, np.eye(3))
            R[b] = Rp @ L
            t[b] = Rp @ (h - L @ h) + tp
        out = np.zeros_like(verts)
        for b, (idx, w) in self.weights.items():
            np.add.at(out, idx, w[:, None] * (verts[idx] @ R[b].T + t[b]))
        free = self.total < 1e-6
        out[free] = verts[free]
        out[~free] /= self.total[~free][:, None]
        self.R, self.t = R, t
        return out

    def place(self, b, p):
        return self.R[b] @ p + self.t[b]


# --- Géométrie ---


def vertex_normals(verts, faces):
    normals = np.zeros_like(verts)
    for f in faces:
        p = verts[f]
        n = np.zeros(3)
        for i in range(1, len(f) - 1):
            n += np.cross(p[i] - p[0], p[i + 1] - p[0])
        for v in f:
            normals[v] += n
    lengths = np.linalg.norm(normals, axis=1)
    lengths[lengths == 0] = 1
    return normals / lengths[:, None]


def compact(verts, faces):
    """Garde les sommets utilisés par ces faces (renumérotés)."""
    used = sorted({v for f in faces for v in f})
    remap = {v: i for i, v in enumerate(used)}
    return verts[used], [[remap[v] for v in f] for f in faces], used


def ribbon(points, widths, side):
    """Ruban le long des points (largeur dans la direction side de chaque point), faces des
    deux côtés (Roblox n'affiche que le devant d'une face)."""
    verts, faces = [], []
    for p, w, s in zip(points, widths, side):
        verts.append(p - s * w / 2)
        verts.append(p + s * w / 2)
    n = len(verts)
    verts = verts + verts  # sommets à part pour le dos (normales de chaque côté)
    for k in range(len(points) - 1):
        a, b, c, d = 2 * k, 2 * k + 1, 2 * k + 3, 2 * k + 2
        faces.append([a, b, c, d])
        faces.append([n + a, n + d, n + c, n + b])
    return verts, faces


class Builder:
    def __init__(self):
        self.verts, self.faces = [], []

    def add(self, verts, faces):
        base = len(self.verts)
        self.verts.extend([np.asarray(v, float) for v in verts])
        self.faces.extend([[base + i for i in f] for f in faces])


def skirt(body, rig, r_top, y_top, y_hem, rng):
    """Jupe en cloche autour du bassin : anneaux elliptiques de plus en plus larges, plis,
    ourlet effiloché."""
    near = body[np.abs(body[:, 1] - y_top) < 0.25]
    cx, cz = (near[:, 0].min() + near[:, 0].max()) / 2, (near[:, 2].min() + near[:, 2].max()) / 2
    rx = (near[:, 0].max() - near[:, 0].min()) / 2 + r_top
    rz = (near[:, 2].max() - near[:, 2].min()) / 2 + r_top
    segs, rings = 56, 16
    folds = [(7, rng.uniform(0, 6.28), 0.05), (13, rng.uniform(0, 6.28), 0.025)]
    ragged = [1 - rng.uniform(0, 0.07) for _ in range(segs)]
    verts, faces = [], []
    for k in range(rings + 1):
        t = k / rings
        for j in range(segs):
            a = 2 * math.pi * j / segs
            tj = t * ragged[j]
            y = y_top + (y_hem - y_top) * tj
            grow = 1 + 0.62 * tj**1.25
            wave = 1 + sum(amp * tj * math.sin(n * a + ph) for n, ph, amp in folds)
            r = grow * wave
            verts.append([cx + math.sin(a) * rx * r, y, cz + math.cos(a) * rz * r])
    for k in range(rings):
        for j in range(segs):
            a, b = k * segs + j, k * segs + (j + 1) % segs
            c, d = (k + 1) * segs + (j + 1) % segs, (k + 1) * segs + j
            faces.append([a, d, c, b])  # dehors
            faces.append([a, b, c, d])  # dedans (on voit sous la jupe)
    return verts, faces


def hair(rig, body_posed, cap_faces, posed, n_strands, rng):
    """Mèches qui partent de la calotte, tombent avec la gravité et glissent sur le corps."""
    tree = kdtree.KDTree(len(body_posed))
    for i, p in enumerate(body_posed):
        tree.insert(Vector(p), i)
    tree.balance()
    head_ix = [i for i, b in enumerate(rig.main) if b == "head"]
    center = posed[head_ix].mean(0)
    forward = rig.R["head"] @ np.array([0.0, 0.0, 1.0])
    right = unit(np.cross(np.array([0.0, 1.0, 0.0]), forward))
    # Racines tirées sur la calotte (au prorata de l'aire des faces).
    tris, areas = [], []
    for f in cap_faces:
        for i in range(1, len(f) - 1):
            tri = (f[0], f[i], f[i + 1])
            p = posed[list(tri)]
            areas.append(np.linalg.norm(np.cross(p[1] - p[0], p[2] - p[0])) / 2)
            tris.append(tri)
    areas = np.array(areas) / sum(areas)
    out = Builder()
    made, tries = 0, 0
    margin = 0.16
    neck = [i for i, b in enumerate(rig.main) if b.startswith("neck")]
    shoulders = posed[neck][:, 1].min()
    while made < n_strands and tries < n_strands * 20:
        tries += 1
        tri = tris[rng.choices(range(len(tris)), weights=areas)[0]]
        u, v = rng.random(), rng.random()
        if u + v > 1:
            u, v = 1 - u, 1 - v
        p0, p1, p2 = posed[list(tri)]
        root = p0 + (p1 - p0) * u + (p2 - p0) * v
        rel = root - center
        front = float(np.dot(unit(rel), forward))
        across = float(np.dot(rel, right))
        if front > 0.3 and abs(across) < 0.36:
            continue  # la raie au milieu : les yeux se voient entre les mèches
        normal = unit(rel)
        length = rng.uniform(4.6, 5.6) if front < 0.2 else rng.uniform(3.4, 4.4)
        segs = 16
        step = length / segs
        gravity = np.array([0.0, -1.0, 0.0])
        # Départ le long du crâne, vers le bas (pas vers le dehors).
        d = gravity - normal * float(np.dot(gravity, normal))
        d = unit(d) if np.linalg.norm(d) > 1e-3 else unit(-forward)
        if front > 0.3:
            d = unit(d + right * math.copysign(0.55, across))  # la raie s'entrouvre
        p = root + normal * 0.06
        pts = [p.copy()]
        for k in range(segs):
            d = unit(d + gravity * 0.35 + np.array([rng.uniform(-0.03, 0.03) for _ in range(3)]))
            p = p + d * step
            co, _, dist = tree.find(Vector(p))
            co = np.array(co)
            away = p - co
            if np.linalg.norm(away) < 1e-6:
                away = np.array([p[0] - center[0], 0, p[2] - center[2]])
            if p[1] > shoulders:
                # Sur la tête et le cou : la mèche reste posée (ni dedans, ni décollée).
                p = co + unit(away) * margin
            elif dist < margin:
                p = co + unit(away) * margin
            pts.append(p.copy())
            if k > 0:
                d = unit(pts[-1] - pts[-2])
        pts = np.array(pts)
        widths = np.linspace(0.32, 0.1, len(pts)) * rng.uniform(0.85, 1.15)
        side = []
        for k in range(len(pts)):
            tangent = unit(pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)])
            radial = pts[k] - center
            radial[1] = 0
            if np.linalg.norm(radial) < 1e-6:
                radial = forward.copy()
            side.append(unit(np.cross(tangent, unit(radial))))
        verts, faces = ribbon(pts, widths, side)
        out.add(verts, faces)
        made += 1
    return out


# --- Blender ---


def to_blender(p):
    """Décimètres de MakeHuman (Y en haut, devant +Z) → mètres de Blender (Z en haut, devant
    +Y, qui devient -Z de Roblox à l'export)."""
    p = np.asarray(p)
    return np.stack([-p[..., 0], p[..., 2], p[..., 1]], axis=-1) * 0.1


def make_object(name, verts, faces):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in to_blender(np.array(verts))], [], [tuple(f) for f in faces])
    me.validate()
    me.update()
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    color = COLORS[name]
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = 0.8
    if name == "Yeux":
        bsdf.inputs["Emission Color"].default_value = (*color, 1)
        bsdf.inputs["Emission Strength"].default_value = 3.0
    me.materials.append(mat)
    return obj


def triangles(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def limit(obj, max_tris):
    n = triangles(obj)
    if n > max_tris:
        mod = obj.modifiers.new("Moins", "DECIMATE")
        mod.ratio = max_tris / n * 0.97
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    return triangles(obj)


def build():
    rng = random.Random(1907)
    base, groups = load_obj(fetch("3dobjs/base.obj"))
    verts = base.copy()
    for name, w in MORPH:
        if w > 0:
            idx, delta = load_target(fetch(TARGETS.format(name)))
            if len(idx):
                verts[idx] += w * delta
    rig = Rig(verts)
    H = rig.head

    def down(side, out, forward):
        return unit([side * math.sin(math.radians(out)), -1.0, forward])

    aims = {}
    for side, s in ((1, "L"), (-1, "R")):
        aims[f"upperarm01.{s}"] = (f"lowerarm01.{s}", down(side, 9, 0.05))
        aims[f"lowerarm01.{s}"] = (f"wrist.{s}", down(side, 5, 0.22))
        aims[f"upperleg01.{s}"] = (f"lowerleg01.{s}", down(side, 1.5, 0.0))
        aims[f"lowerleg01.{s}"] = (f"foot.{s}", down(side, 0.5, -0.03))
    turns = {
        "clavicle.L": rotation([0, 0, 1], math.radians(-5)),
        "clavicle.R": rotation([0, 0, 1], math.radians(5)),
        "neck01": rotation([1, 0, 0], math.radians(8)),
        "neck02": rotation([1, 0, 0], math.radians(5)),
        "head": rotation([1, 0, 0], math.radians(14)) @ rotation([0, 0, 1], math.radians(-9)),
    }
    posed = rig.pose(verts, aims, turns)
    # Pieds au sol (Y = 0).
    body_faces = groups["body"]
    floor = min(posed[v][1] for f in body_faces for v in f)
    posed[:, 1] -= floor

    normals = vertex_normals(posed, body_faces)
    main = rig.main

    def kind(v):
        b = main[v]
        if b.startswith(HAND):
            return "main"
        if b.startswith(HEADISH):
            return "tete"
        if b.startswith(LEGS):
            return "jambe"
        return "corps"

    kinds = np.array([kind(v) for v in range(len(posed))])

    # Peau : le corps entier.
    pv, pf, _ = compact(posed, body_faces)
    objects = {"Peau": (pv, pf)}

    # Chemise : buste et manches gonflés (manches évasées vers le poignet), jupe.
    gown = Builder()
    shirt_faces = [f for f in body_faces if all(kinds[v] == "corps" for v in f)]
    _, sf, sused = compact(posed, shirt_faces)
    puffed = []
    for i, v in enumerate(sused):
        b = main[v]
        extra = 0.0
        if b.startswith("lowerarm"):
            elbow = rig.place(b, H[b])
            wrist_b = "wrist." + b[-1]
            wrist = rig.place(wrist_b, H[wrist_b])
            t = np.clip(np.dot(posed[v] - elbow, unit(wrist - elbow)) / np.linalg.norm(wrist - elbow), 0, 1)
            extra = 0.22 * t**1.5
        puffed.append(posed[v] + normals[v] * (0.09 + extra))
    gown.add(puffed, sf)
    hip = rig.place("upperleg01.L", H["upperleg01.L"])[1] - floor
    knee = rig.place("lowerleg01.L", H["lowerleg01.L"])[1] - floor
    ankle = rig.place("foot.L", H["foot.L"])[1] - floor
    y_top = hip + 0.9
    y_hem = knee - 0.62 * (knee - ankle)
    torso = posed[(kinds == "corps") & np.array([not main[v].startswith(("upperarm", "lowerarm", "shoulder", "clavicle")) for v in range(len(posed))])]
    gown.add(*skirt(torso, rig, 0.16, y_top, y_hem, rng))
    objects["Chemise"] = (gown.verts, gown.faces)

    # Cheveux : calotte gonflée et mèches.
    cap = groups["helper-hair"]
    cap_normals = vertex_normals(posed, cap)
    head_center = posed[[i for i, b in enumerate(main) if b == "head"]].mean(0)
    _, cf, cused = compact(posed, cap)
    lifted = []
    for i, v in enumerate(cused):
        n = cap_normals[v]
        if np.dot(n, posed[v] - head_center) < 0:
            n = -n
        lifted.append(posed[v] + n * 0.06)
    hair_b = Builder()
    hair_b.add(lifted, cf)
    hair_b.add(lifted, [list(reversed(f)) for f in cf])
    collide = np.concatenate([pv, np.array(gown.verts)])
    strands = hair(rig, collide, cap, posed, 270, rng)
    hair_b.add(strands.verts, strands.faces)
    objects["Cheveux"] = (hair_b.verts, hair_b.faces)

    # Yeux : une petite bille pâle devant chaque œil.
    eyes = Builder()
    forward = rig.R["head"] @ np.array([0.0, 0.0, 1.0])
    for g in ("helper-l-eye", "helper-r-eye"):
        ix = sorted({v for f in groups[g] for v in f})
        c = posed[ix].mean(0)
        r = np.linalg.norm(posed[ix] - c, axis=1).mean()
        center = c + forward * r * 0.72
        rr = r * 0.32
        ring, rows = 10, 6
        ev, ef = [], []
        for k in range(rows + 1):
            phi = math.pi * k / rows
            for j in range(ring):
                th = 2 * math.pi * j / ring
                ev.append(center + rr * np.array([math.sin(phi) * math.cos(th), math.cos(phi), math.sin(phi) * math.sin(th)]))
        for k in range(rows):
            for j in range(ring):
                a, b = k * ring + j, k * ring + (j + 1) % ring
                ef.append([a, b, b + ring, a + ring])
        eyes.add(ev, ef)
    objects["Yeux"] = (eyes.verts, eyes.faces)
    return objects


def export(objects):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    made = {}
    for name, (v, f) in objects.items():
        made[name] = make_object(name, v, f)
    report = {}
    for name, obj in made.items():
        report[name] = limit(obj, MAX_TRIS[name])
        bpy.context.view_layer.objects.active = obj
        for p in obj.data.polygons:
            p.use_smooth = True
    # Origine au milieu du dessous.
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for obj in made.values():
        for v in obj.data.vertices:
            lo = Vector(map(min, lo, v.co))
            hi = Vector(map(max, hi, v.co))
    center = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
    for obj in made.values():
        for v in obj.data.vertices:
            v.co -= center
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.fbx(
        filepath=OUT,
        use_selection=True,
        apply_scale_options="FBX_SCALE_UNITS",
        axis_forward="-Z",
        axis_up="Y",
        mesh_smooth_type="FACE",
    )
    return report, hi - lo


def preview(folder):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 48
    scene.cycles.device = "CPU"
    scene.render.resolution_x, scene.render.resolution_y = 560, 840
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for o in scene.objects:
        if o.type == "MESH":
            for v in o.data.vertices:
                lo = Vector(map(min, lo, v.co))
                hi = Vector(map(max, hi, v.co))
    target = (lo + hi) / 2
    height = hi.z - lo.z
    world = bpy.data.worlds.new("Monde")
    world.use_nodes = True
    scene.world = world
    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    cam.data.lens = 50
    scene.collection.objects.link(cam)
    scene.camera = cam
    light = bpy.data.objects.new("Lampe", bpy.data.lights.new("Lampe", "AREA"))
    scene.collection.objects.link(light)
    os.makedirs(folder, exist_ok=True)
    views = {
        "face": (0, 1.0, 0.0),
        "trois_quarts": (35, 1.0, 0.05),
        "profil": (90, 1.0, 0.0),
        "dos": (180, 1.0, 0.0),
        "tete": (15, 0.42, 0.3),
    }
    for name, (yaw, zoom, lift) in views.items():
        a = math.radians(yaw)
        dist = height * 2.1 * zoom
        aim = target if zoom >= 1 else Vector((target.x, target.y, hi.z - 0.12))
        cam.location = aim + Vector((math.sin(a) * dist, math.cos(a) * dist, height * lift))
        cam.rotation_euler = (aim - cam.location).to_track_quat("-Z", "Y").to_euler()
        world.node_tree.nodes["Background"].inputs[0].default_value = (0.3, 0.3, 0.32, 1)
        light.data.energy = 300
        light.data.size = 2
        light.location = cam.location + Vector((1.2, 0.5, 1.5))
        light.rotation_euler = (target - light.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.join(folder, f"fillette_{name}.png")
        bpy.ops.render.render(write_still=True)
    # Sans les cheveux (pour juger le corps et la chemise).
    hair_obj = scene.objects.get("Cheveux")
    if hair_obj:
        hair_obj.hide_render = True
        a = math.radians(20)
        cam.location = target + Vector((math.sin(a) * height * 2.1, math.cos(a) * height * 2.1, 0))
        cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
        light.location = cam.location + Vector((1.2, 0.5, 1.5))
        light.rotation_euler = (target - light.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.join(folder, "fillette_sans_cheveux.png")
        bpy.ops.render.render(write_still=True)
        hair_obj.hide_render = False
    # Dans le noir, à la lampe torche, comme au bout d'un couloir.
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.004, 0.005, 0.007, 1)
    a = math.radians(5)
    cam.location = target + Vector((math.sin(a) * height * 3.2, math.cos(a) * height * 3.2, height * 0.12))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    light.data.type = "SPOT"
    light.data.energy = 220
    light.data.spot_size = math.radians(40)
    light.data.color = (0.85, 0.9, 1.0)
    light.location = cam.location + Vector((0.15, 0, -0.1))
    light.rotation_euler = (target - light.location).to_track_quat("-Z", "Y").to_euler()
    scene.render.filepath = os.path.join(folder, "fillette_nuit.png")
    bpy.ops.render.render(write_still=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apercu")
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:])
    objects = build()
    report, size = export(objects)
    print("Fillette.fbx :", ", ".join(f"{k} {v} triangles" for k, v in report.items()))
    print(f"taille : {size.x:.2f} × {size.y:.2f} × {size.z:.2f} m")
    if args.apercu:
        preview(args.apercu)


if __name__ == "__main__":
    main()
