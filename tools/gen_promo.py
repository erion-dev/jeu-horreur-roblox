"""
Icône et miniatures du jeu pour sa page Roblox (à mettre à la main sur create.roblox.com).

Deux étapes, comme les tableaux (tools/gen_tableaux.py) :
  1. une scène 3D rendue par Blender (Cycles) : un couloir de l'internat la nuit (plâtre
     taché, soubassement vert écaillé, lino à damier mouillé, casiers, portes, tuyaux, néons
     morts, fenêtre condamnée par des planches où passe un éclair, brume) et le vrai Moui
     Barley (assets/models/MouiBarley.fbx), posé par son squelette (tools/apercu_moui.py, poses de MouiPose) et
     éclairé par la lampe torche du joueur ; les images du décor du jeu sont reprises
     (panneau SILENCE, règlement, « IL ENTEND TOUT », griffures, portrait du fondateur) ;
  2. une finition d'affiche (numpy + OpenCV + Pillow) : étalonnage froid et chaud, halo
     des lumières, aberration des bords, grain, vignettage, puis le titre gravé et usé
     et l'accroche.

Images (assets/promo/) :
  Icone.png            512 × 512, le visage de Moui à la lampe torche, titre en bas
  Icone_sans_titre.png la même sans le titre
  Miniature_fr.png     1920 × 1080, Moui fonce sur le joueur dans le couloir, titre et
                       accroche « Il t'entend respirer. »
  Miniature_en.png     la même avec l'accroche en anglais (« He can hear you breathe. »),
  Miniature_es.png     en espagnol (« Te oye respirar. »)
  Miniature_pt.png     en portugais du Brésil (« Ele ouve você respirar. »)

Utilisation (depuis la racine du dépôt) :
  python3 tools/gen_promo.py                     tout
  python3 tools/gen_promo.py --seulement icone   icone ou miniature
  python3 tools/gen_promo.py --brouillon         petit et rapide (essais)
  python3 tools/gen_promo.py --finition          refait seulement la finition (rendus gardés
                                                 dans ~/.cache/moui-promo)
  python3 tools/gen_promo.py --brut dossier      copie aussi les rendus 3D bruts
"""

import argparse
import itertools
import json
import math
import os
import shutil
import subprocess
import sys
import tempfile

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "promo")
CACHE = os.path.join(os.path.expanduser("~"), ".cache", "moui-promo")
DECALS = os.path.join(ROOT, "assets", "decals")

TITLE = "MOUI BARLEY"
TAGLINES = {
    "fr": "Il t'entend respirer.",
    "en": "He can hear you breathe.",
    "es": "Te oye respirar.",
    "pt": "Ele ouve você respirar.",
}

TAG_WIDTH = 0.355  # largeur libre de l'accroche (part de l'image)

# Couloir (unités = studs, repère Blender : x est, y nord, z haut). Le joueur regarde le nord.
HALF = 6.0  # demi-largeur (couloirs de 12 studs)
HEIGHT = 12.0
Y0, Y1 = -26.0, 80.0
RAIL = 4.0  # haut du soubassement
WINDOW = (-3.6, 0.4, 4.4, 10.2)  # fenêtre du mur ouest : y0, y1, z0, z1
MOUI = (1.5, -3.4)  # Moui (x, y), face au joueur

# Plans : caméra, visée, focale (mm), ouverture (f), taille, échantillons.
SHOTS = {
    "miniature": {
        "camera": (-0.5, -12.6, 3.6),
        "aim": (-0.7, -3.4, 5.5),
        "lens": 24.5,
        "fstop": 5.6,
        "focus": "moui",
        "size": (1920, 1080),
        "samples": 80,
        "pose": "cri",
        "fog": 0.02,
        "glow": 5.0,
    },
    "icone": {
        "camera": None,  # placée d'après la tête de Moui
        "lens": 58,
        "fstop": 2.2,
        "focus": "oeil",
        "size": (1024, 1024),
        "samples": 128,
        "pose": "regard",
        "fog": 0.008,
        "glow": 5.0,
    },
}


def bpy_module():
    import bpy

    return bpy


# ---------------------------------------------------------------------------------------
# Matériaux
# ---------------------------------------------------------------------------------------


def principled(bpy, name, color, rough=0.5, **inputs):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = rough
    for k, v in inputs.items():
        bsdf.inputs[k].default_value = v
    return mat


def emissive(bpy, name, color, strength):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    nodes.remove(nodes["Principled BSDF"])
    em = nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = (*color, 1)
    em.inputs["Strength"].default_value = strength
    mat.node_tree.links.new(em.outputs[0], nodes["Material Output"].inputs["Surface"])
    return mat


class Nodes:
    """Petit assistant pour câbler un arbre de nœuds."""

    def __init__(self, mat):
        self.nt = mat.node_tree
        self.bsdf = self.nt.nodes.get("Principled BSDF")

    def new(self, kind, **values):
        n = self.nt.nodes.new(kind)
        for k, v in values.items():
            if k in n.inputs:
                n.inputs[k].default_value = v
            else:
                setattr(n, k, v)
        return n

    def link(self, a, b):
        self.nt.links.new(a, b)

    def math(self, op, a, b=None, clamp=False):
        n = self.new("ShaderNodeMath", operation=op, use_clamp=clamp)
        for i, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                n.inputs[i].default_value = v
            else:
                self.link(v, n.inputs[i])
        return n.outputs[0]

    def noise(self, vector, scale, detail=6, rough=0.55, stretch=None):
        if stretch:
            m = self.new("ShaderNodeMapping")
            m.inputs["Scale"].default_value = stretch
            self.link(vector, m.inputs["Vector"])
            vector = m.outputs[0]
        n = self.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = rough
        self.link(vector, n.inputs["Vector"])
        return n.outputs["Fac"]

    def ramp(self, value, lo, hi, out_lo=0.0, out_hi=1.0):
        n = self.new("ShaderNodeMapRange")
        n.inputs["From Min"].default_value = lo
        n.inputs["From Max"].default_value = hi
        n.inputs["To Min"].default_value = out_lo
        n.inputs["To Max"].default_value = out_hi
        self.link(value, n.inputs["Value"])
        return n.outputs["Result"]

    def mix(self, fac, a, b, blend="MIX"):
        n = self.new("ShaderNodeMix", data_type="RGBA", blend_type=blend)
        for sock, v in (("Factor", fac), ("A", a), ("B", b)):
            target = (
                n.inputs[sock]
                if sock == "Factor"
                else next(s for s in n.inputs if s.name == sock and s.type == "RGBA")
            )
            if isinstance(v, (int, float)):
                target.default_value = v
            elif isinstance(v, tuple):
                target.default_value = (*v, 1) if len(v) == 3 else v
            else:
                self.link(v, target)
        return next(s for s in n.outputs if s.type == "RGBA")

    def position(self):
        return self.new("ShaderNodeNewGeometry").outputs["Position"]

    def xyz(self, vector):
        n = self.new("ShaderNodeSeparateXYZ")
        self.link(vector, n.inputs[0])
        return n.outputs

    def bump(self, height, strength, distance=0.05):
        n = self.new("ShaderNodeBump")
        n.inputs["Strength"].default_value = strength
        n.inputs["Distance"].default_value = distance
        self.link(height, n.inputs["Height"])
        return n.outputs["Normal"]


def wall_material(bpy):
    """Mur du couloir : soubassement vert d'hôpital laqué et écaillé jusqu'à RAIL, plâtre
    jauni au-dessus, coulures de crasse, auréoles d'humidité."""
    mat = principled(bpy, "Mur", (0.5, 0.5, 0.5), 0.8)
    n = Nodes(mat)
    pos = n.position()
    z = n.xyz(pos)[2]
    lower = n.math("LESS_THAN", z, RAIL)
    chips = n.ramp(n.noise(pos, 1.6, 8, 0.7), 0.62, 0.66)  # éclats de peinture
    paint = n.math("MULTIPLY", lower, n.math("SUBTRACT", 1.0, chips))
    plaster = n.mix(n.noise(pos, 0.9, 5), (0.43, 0.40, 0.33), (0.52, 0.48, 0.39))
    green = n.mix(n.noise(pos, 2.5, 4), (0.075, 0.15, 0.11), (0.10, 0.19, 0.14))
    base = n.mix(paint, plaster, green)
    # Coulures : bruit étiré vers le bas, plus fortes sous le plafond et au-dessus du soubassement.
    streak = n.ramp(n.noise(pos, 0.5, 6, 0.6, stretch=(3.0, 3.0, 0.1)), 0.35, 0.8, 1.0, 0.45)
    damp = n.ramp(n.noise(pos, 0.25, 4, 0.5), 0.5, 0.62, 1.0, 0.7)
    dirty = n.mix(1.0, base, n.mix(1.0, streak, damp, "MULTIPLY"), "MULTIPLY")
    # Bas du mur noirci (au ras du sol).
    foot = n.ramp(z, 0.0, 1.6, 0.55, 1.0)
    n.link(n.mix(1.0, dirty, foot, "MULTIPLY"), n.bsdf.inputs["Base Color"])
    n.link(n.ramp(paint, 0, 1, 0.85, 0.32), n.bsdf.inputs["Roughness"])
    height = n.math("ADD", n.math("MULTIPLY", paint, 0.4), n.math("MULTIPLY", n.noise(pos, 12, 6), 0.25))
    n.link(n.bump(height, 0.35, 0.02), n.bsdf.inputs["Normal"])
    return mat


def floor_material(bpy):
    """Lino à damier usé : carreaux crème et vert-noir, joints, crasse, flaques qui
    reflètent la lampe."""
    mat = principled(bpy, "Lino", (0.3, 0.3, 0.3), 0.4)
    n = Nodes(mat)
    pos = n.position()
    checker = n.new("ShaderNodeTexChecker")
    checker.inputs["Scale"].default_value = 1.0
    checker.inputs["Color1"].default_value = (0.30, 0.27, 0.21, 1)
    checker.inputs["Color2"].default_value = (0.045, 0.05, 0.042, 1)
    scale = n.new("ShaderNodeVectorMath", operation="SCALE")
    scale.inputs["Scale"].default_value = 0.25  # carreaux de 2 studs
    n.link(pos, scale.inputs[0])
    n.link(scale.outputs[0], checker.inputs["Vector"])
    brick = n.new("ShaderNodeTexBrick", offset=0.0)
    brick.inputs["Scale"].default_value = 1.0
    brick.inputs["Brick Width"].default_value = 2.0
    brick.inputs["Row Height"].default_value = 2.0
    brick.inputs["Mortar Size"].default_value = 0.035
    brick.inputs["Mortar Smooth"].default_value = 0.4
    n.link(pos, brick.inputs["Vector"])
    grime = n.ramp(n.noise(pos, 0.35, 7, 0.6), 0.3, 0.75, 1.0, 0.45)
    scuff = n.ramp(n.noise(pos, 3.0, 8, 0.7), 0.55, 0.75, 1.0, 0.7)
    color = n.mix(1.0, checker.outputs["Color"], n.mix(1.0, grime, scuff, "MULTIPLY"), "MULTIPLY")
    color = n.mix(brick.outputs["Fac"], color, (0.02, 0.02, 0.018))
    n.link(color, n.bsdf.inputs["Base Color"])
    wet = n.ramp(n.noise(pos, 0.18, 4, 0.5), 0.52, 0.58)  # flaques
    rough = n.ramp(wet, 0, 1, 0.42, 0.04)
    n.link(rough, n.bsdf.inputs["Roughness"])
    n.link(n.bump(n.math("SUBTRACT", 1.0, brick.outputs["Fac"]), 0.5, 0.02), n.bsdf.inputs["Normal"])
    return mat


def ceiling_material(bpy):
    mat = principled(bpy, "Plafond", (0.3, 0.29, 0.25), 0.9)
    n = Nodes(mat)
    pos = n.position()
    stain = n.ramp(n.noise(pos, 0.3, 6, 0.6), 0.45, 0.7, 1.0, 0.35)
    n.link(n.mix(1.0, (0.36, 0.34, 0.29), stain, "MULTIPLY"), n.bsdf.inputs["Base Color"])
    n.link(n.bump(n.noise(pos, 6, 6), 0.2, 0.02), n.bsdf.inputs["Normal"])
    return mat


def worn_material(bpy, name, color, rough=0.5, metal=0.0, rust=0.0, scale=2.0):
    """Peinture, métal ou bois usés : couleur tachée, rouille dans les creux, rayures."""
    mat = principled(bpy, name, color, rough, Metallic=metal)
    n = Nodes(mat)
    pos = n.position()
    spots = n.ramp(n.noise(pos, scale, 7, 0.65), 0.3, 0.8, 1.15, 0.6)
    col = n.mix(1.0, color, spots, "MULTIPLY")
    if rust:
        r = n.ramp(n.noise(pos, scale * 1.7, 8, 0.7), 0.62 - rust * 0.2, 0.7 - rust * 0.2)
        col = n.mix(r, col, (0.16, 0.06, 0.025))
        n.link(n.ramp(r, 0, 1, rough, 0.9), n.bsdf.inputs["Roughness"])
    n.link(col, n.bsdf.inputs["Base Color"])
    scratches = n.noise(pos, 40, 3, 0.4, stretch=(1.0, 1.0, 12.0))
    n.link(n.bump(scratches, 0.12, 0.01), n.bsdf.inputs["Normal"])
    return mat


def image_material(bpy, name, path, rough=0.7, alpha=True, dim=1.0):
    mat = principled(bpy, name, (1, 1, 1), rough)
    n = Nodes(mat)
    tex = n.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(path)
    tex.extension = "CLIP"
    col = tex.outputs["Color"]
    if dim != 1.0:
        col = n.mix(1.0, col, (dim, dim, dim), "MULTIPLY")
    n.link(col, n.bsdf.inputs["Base Color"])
    if alpha and tex.image.channels == 4:
        n.link(tex.outputs["Alpha"], n.bsdf.inputs["Alpha"])
    return mat


def glass_material(bpy):
    return principled(bpy, "Verre", (0.8, 0.85, 0.85), 0.03, **{"Transmission Weight": 1.0, "IOR": 1.5})


# ---------------------------------------------------------------------------------------
# Géométrie
# ---------------------------------------------------------------------------------------


def block(bpy, name, lo, hi, mat, bevel=0.0, rot=None):
    bpy.ops.mesh.primitive_cube_add(size=1)
    o = bpy.context.active_object
    o.name = name
    o.scale = tuple(h - l for l, h in zip(lo, hi))
    o.location = tuple((l + h) / 2 for l, h in zip(lo, hi))
    if rot:
        o.rotation_euler = rot
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel:
        m = o.modifiers.new("Biseau", "BEVEL")
        m.width = bevel
        m.segments = 2
    o.data.materials.append(mat)
    return o


def plane(bpy, name, center, size, normal, mat, up=(0, 0, 1)):
    """Plan d'image (UV 0..1) face à `normal`, son haut vers `up`."""
    from mathutils import Matrix, Vector

    bpy.ops.mesh.primitive_plane_add(size=1)
    o = bpy.context.active_object
    o.name = name
    nz = Vector(normal).normalized()
    ny = Vector(up).normalized()
    nx = ny.cross(nz)
    o.matrix_world = (
        Matrix.Translation(center)
        @ Matrix((nx, ny, nz)).transposed().to_4x4()
        @ Matrix.Diagonal((size[0], size[1], 1, 1))
    )
    o.data.materials.append(mat)
    return o


def cylinder(bpy, name, a, b, radius, mat, vertices=16):
    from mathutils import Vector

    a, b = Vector(a), Vector(b)
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius, depth=(b - a).length)
    o = bpy.context.active_object
    o.name = name
    o.location = (a + b) / 2
    o.rotation_euler = (b - a).to_track_quat("Z", "Y").to_euler()
    for p in o.data.polygons:
        p.use_smooth = True
    o.data.materials.append(mat)
    return o


def look_at(obj, target):
    from mathutils import Vector

    d = Vector(target) - obj.location
    obj.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def build_corridor(bpy, rng):
    mats = {
        "mur": wall_material(bpy),
        "sol": floor_material(bpy),
        "plafond": ceiling_material(bpy),
        "bois": worn_material(bpy, "Bois", (0.09, 0.05, 0.03), 0.45, scale=3.0),
        "boisclair": worn_material(bpy, "Planche", (0.22, 0.16, 0.10), 0.8, scale=1.2),
        "casier": worn_material(bpy, "Casier", (0.17, 0.22, 0.20), 0.45, 0.35, rust=0.6, scale=1.5),
        "tuyau": worn_material(bpy, "Tuyau", (0.20, 0.17, 0.14), 0.55, 0.6, rust=0.9, scale=2.5),
        "laiton": worn_material(bpy, "Laiton", (0.45, 0.33, 0.14), 0.3, 1.0, scale=6.0),
        "boitier": worn_material(bpy, "Boitier", (0.32, 0.31, 0.28), 0.5, 0.2, rust=0.3),
        "noir": principled(bpy, "Noir", (0.005, 0.005, 0.005), 0.9),
        "verre": glass_material(bpy),
        "givre": principled(bpy, "Givre", (0.5, 0.52, 0.5), 0.35, **{"Transmission Weight": 0.6}),
        "tube_mort": principled(bpy, "TubeMort", (0.35, 0.35, 0.33), 0.2),
    }
    w0, w1, wz0, wz1 = WINDOW
    t = 0.5
    # Sol, plafond, murs (le mur ouest est percé pour la fenêtre).
    block(bpy, "Sol", (-HALF - t, Y0, -t), (HALF + t, Y1, 0), mats["sol"])
    block(bpy, "Plafond", (-HALF - t, Y0, HEIGHT), (HALF + t, Y1, HEIGHT + t), mats["plafond"])
    block(bpy, "MurEst", (HALF, Y0, 0), (HALF + t, Y1, HEIGHT), mats["mur"])
    block(bpy, "MurOuestSud", (-HALF - t, Y0, 0), (-HALF, w0, HEIGHT), mats["mur"])
    block(bpy, "MurOuestNord", (-HALF - t, w1, 0), (-HALF, Y1, HEIGHT), mats["mur"])
    block(bpy, "Allege", (-HALF - t, w0, 0), (-HALF, w1, wz0), mats["mur"])
    block(bpy, "Linteau", (-HALF - t, w0, wz1), (-HALF, w1, HEIGHT), mats["mur"])
    block(bpy, "Fond", (-HALF, Y1 - 0.5, 0), (HALF, Y1, HEIGHT), mats["mur"])
    block(bpy, "FondSud", (-HALF - t, Y0 - t, -t), (HALF + t, Y0, HEIGHT + t), mats["mur"])
    # Cimaise et plinthes.
    for s in (-1, 1):
        x = s * HALF
        segs = [(Y0, Y1)] if s > 0 else [(Y0, w0), (w1, Y1)]
        for a, b in segs:
            block(
                bpy,
                "Cimaise",
                (min(x, x - s * 0.12), a, RAIL - 0.12),
                (max(x, x - s * 0.12), b, RAIL + 0.08),
                mats["bois"],
                0.02,
            )
        block(
            bpy, "Plinthe", (min(x, x - s * 0.1), Y0, 0), (max(x, x - s * 0.1), Y1, 0.55), mats["bois"], 0.02
        )

    # Fenêtre : encadrement, croisée à six carreaux (deux brisés), planches clouées en travers.
    d = 0.35
    block(
        bpy, "Appui", (-HALF - 0.1, w0 - 0.2, wz0 - 0.15), (-HALF + 0.25, w1 + 0.2, wz0), mats["bois"], 0.03
    )
    for y in (w0, w1):
        block(bpy, "Montant", (-HALF - d, y - 0.18, wz0), (-HALF + 0.05, y + 0.18, wz1), mats["bois"], 0.02)
    for z in (wz0, wz1):
        block(bpy, "Traverse", (-HALF - d, w0, z - 0.18), (-HALF + 0.05, w1, z + 0.18), mats["bois"], 0.02)
    xm = -HALF - d * 0.6
    block(
        bpy,
        "Meneau",
        (xm - 0.06, (w0 + w1) / 2 - 0.07, wz0),
        (xm + 0.06, (w0 + w1) / 2 + 0.07, wz1),
        mats["bois"],
    )
    for k in (1, 2):
        z = wz0 + (wz1 - wz0) * k / 3
        block(bpy, "Petitbois", (xm - 0.06, w0, z - 0.06), (xm + 0.06, w1, z + 0.06), mats["bois"])
    for i in range(2):
        for k in range(3):
            if (i, k) in ((0, 2), (1, 0)):
                continue  # carreaux brisés
            ya, yb = (w0, (w0 + w1) / 2) if i == 0 else ((w0 + w1) / 2, w1)
            za, zb = wz0 + (wz1 - wz0) * k / 3, wz0 + (wz1 - wz0) * (k + 1) / 3
            pane = block(bpy, "Carreau", (xm - 0.01, ya, za), (xm + 0.01, yb, zb), mats["verre"])
            pane.visible_shadow = False  # l'éclair passe à travers la vitre
    boards = [(5.1, 0.10), (6.7, -0.22), (8.0, 0.05), (9.4, 0.28)]
    for z, ang in boards:
        b = block(
            bpy,
            "Planche",
            (-HALF + 0.08, w0 - 0.7, z - 0.32),
            (-HALF + 0.22, w1 + 0.7, z + 0.32),
            mats["boisclair"],
            0.03,
        )
        b.rotation_euler = (ang, 0, 0)
        for y in (w0 - 0.4, w1 + 0.4):
            cylinder(bpy, "Clou", (-HALF + 0.2, y, z), (-HALF + 0.26, y, z), 0.05, mats["tuyau"], 8)
    # Dehors : ciel d'orage et un éclair.
    sky = plane(
        bpy, "Ciel", (-70, -2, 14), (160, 70), (1, 0, 0), emissive(bpy, "Ciel", (0.25, 0.32, 0.5), 0.6)
    )
    sky.visible_shadow = False
    build_bolt(bpy, rng, (-60, -14, 0), (-60, 4, 44))

    # Néons : boîtiers au plafond tous les 12 studs ; un seul allumé derrière Moui, un autre
    # au loin, celui près du joueur décroché, pendu par un fil.
    for y in range(-12, int(Y1), 12):
        on = y in (12, 48)
        hang = y == -12
        z = HEIGHT - 0.25
        box = block(bpy, "Neon", (-0.45, y - 2.2, z - 0.25), (0.45, y + 2.2, z + 0.25), mats["boitier"], 0.04)
        tube_mat = (
            emissive(bpy, "TubeAllume", (0.78, 0.95, 0.85), 22 if y == 12 else 9) if on else mats["tube_mort"]
        )
        tubes = [
            cylinder(bpy, "Tube", (sx, y - 2.0, z - 0.33), (sx, y + 2.0, z - 0.33), 0.07, tube_mat, 10)
            for sx in (-0.2, 0.2)
        ]
        if on:
            light = bpy.data.lights.new("Neon", "AREA")
            light.shape = "RECTANGLE"
            light.size, light.size_y = 0.6, 4.0
            light.energy = 1400 if y == 12 else 500
            light.color = (0.75, 0.95, 0.85)
            lo = bpy.data.objects.new("Neon", light)
            bpy.context.scene.collection.objects.link(lo)
            lo.location = (0, y, z - 0.45)
        if hang:
            for o in [box, *tubes]:
                o.select_set(True)
            pivot = (0.0, y - 2.2, HEIGHT)
            for o in [box, *tubes]:
                rotate_about(o, pivot, (math.radians(38), math.radians(6), 0))
            cylinder(
                bpy,
                "Fil",
                (0.0, y + 2.2, HEIGHT),
                rotated_point((0, y + 2.2, z), pivot, (math.radians(38), math.radians(6), 0)),
                0.015,
                mats["noir"],
                6,
            )

    # Tuyaux sous le plafond, côté est, avec colliers.
    for x, z, r in ((4.9, HEIGHT - 0.7, 0.28), (5.45, HEIGHT - 0.55, 0.16)):
        cylinder(bpy, "Tuyau", (x, Y0, z), (x, Y1, z), r, mats["tuyau"], 20)
        for y in range(int(Y0), int(Y1), 8):
            cylinder(bpy, "Collier", (x, y - 0.08, z), (x, y + 0.08, z), r + 0.04, mats["tuyau"], 20)

    # Casiers contre le mur ouest, derrière la fenêtre ; l'un entrouvert.
    lw, ld, lh = 1.5, 1.6, 7.2
    for i in range(7):
        y0 = 3.2 + i * lw
        x0 = -HALF
        block(bpy, "Casier", (x0, y0 + 0.03, 0.25), (x0 + ld, y0 + lw - 0.03, lh), mats["casier"], 0.03)
        door = block(
            bpy,
            "PorteCasier",
            (x0 + ld, y0 + 0.08, 0.6),
            (x0 + ld + 0.05, y0 + lw - 0.08, lh - 0.25),
            mats["casier"],
            0.02,
        )
        for k in range(5):
            z = lh - 1.0 - k * 0.22
            block(
                bpy,
                "Fente",
                (x0 + ld + 0.04, y0 + 0.35, z),
                (x0 + ld + 0.07, y0 + lw - 0.35, z + 0.07),
                mats["noir"],
            )
        cylinder(
            bpy,
            "Poignee",
            (x0 + ld + 0.05, y0 + lw - 0.3, 3.5),
            (x0 + ld + 0.18, y0 + lw - 0.3, 3.5),
            0.06,
            mats["laiton"],
            8,
        )
        if i == 2:
            rotate_about(door, (x0 + ld, y0 + 0.08, 0), (0, 0, math.radians(-24)))
    block(
        bpy,
        "DessusCasiers",
        (-HALF, 3.2, lh),
        (-HALF + ld + 0.05, 3.2 + 7 * lw, lh + 0.15),
        mats["casier"],
        0.03,
    )

    # Portes du mur est : encadrement, battant à panneaux, vitre dépolie, poignée, numéro.
    for y, number in ((7.5, "12"), (31.0, "14")):
        build_door(bpy, mats, y, rng)

    # Images du jeu : panneau SILENCE, règlement, inscription, griffures, portrait du fondateur.

    def img(key):
        return os.path.join(DECALS, key + ".png")

    plane(
        bpy,
        "Silence",
        (HALF - 0.04, 3.4, 8.7),
        (3.0, 1.0),
        (-1, 0, 0),
        image_material(bpy, "Silence", img("Silence"), 0.5, dim=0.8),
    )
    plane(
        bpy,
        "Reglement",
        (HALF - 0.04, 24.6, 6.0),
        (1.5, 2.1),
        (-1, 0, 0),
        image_material(bpy, "Reglement", img("Reglement"), 0.7, dim=0.7),
    )
    plane(
        bpy,
        "Inscription",
        (-HALF + 0.03, 15.5, 9.4),
        (6.0, 2.25),
        (1, 0, 0),
        image_material(bpy, "Inscription", img("Inscription1"), 0.6),
    )
    plane(
        bpy,
        "Griffures",
        (HALF - 0.12, 9.6, 5.2),
        (1.6, 1.6),
        (-1, 0, 0),
        image_material(bpy, "Griffures", img("Griffures"), 0.6),
    )
    # Portrait : cadre doré sombre, toile.
    py, pz = 19.0, 7.0
    block(bpy, "Cadre", (HALF - 0.16, py - 1.35, pz - 1.7), (HALF, py + 1.35, pz + 1.7), mats["laiton"], 0.06)
    plane(
        bpy,
        "Portrait",
        (HALF - 0.17, py, pz),
        (2.2, 2.85),
        (-1, 0, 0),
        image_material(bpy, "Portrait", img("Portrait1"), 0.45, alpha=False),
    )
    # Par terre : éclats de verre sous la fenêtre, pages, une chaise renversée.
    shards(bpy, mats["verre"], rng)
    pages(bpy, rng)
    chair(bpy, mats, (3.6, -4.5), rng)
    return mats


def rotated_point(p, pivot, euler):
    from mathutils import Euler, Vector

    return tuple(Vector(pivot) + Euler(euler).to_matrix() @ (Vector(p) - Vector(pivot)))


def rotate_about(obj, pivot, euler):
    from mathutils import Euler, Matrix, Vector

    r = Euler(euler).to_matrix().to_4x4()
    obj.matrix_world = (
        Matrix.Translation(Vector(pivot)) @ r @ Matrix.Translation(-Vector(pivot)) @ obj.matrix_world
    )


def build_door(bpy, mats, y, rng):
    x = HALF
    w, h = 4.2, 9.4
    for s in (-1, 1):
        block(
            bpy,
            "Chambranle",
            (x - 0.22, y + s * w / 2 - 0.25, 0),
            (x, y + s * w / 2 + 0.25, h + 0.3),
            mats["bois"],
            0.04,
        )
    block(
        bpy, "Chambranle", (x - 0.22, y - w / 2 - 0.25, h), (x, y + w / 2 + 0.25, h + 0.5), mats["bois"], 0.04
    )
    block(bpy, "Battant", (x - 0.1, y - w / 2, 0), (x, y + w / 2, h), mats["bois"], 0.03)
    for z0, z1 in ((0.8, 4.0),):
        block(
            bpy,
            "Panneau",
            (x - 0.16, y - w / 2 + 0.45, z0),
            (x - 0.08, y + w / 2 - 0.45, z1),
            mats["bois"],
            0.05,
        )
    block(
        bpy,
        "VitreDepolie",
        (x - 0.13, y - w / 2 + 0.55, 5.0),
        (x - 0.09, y + w / 2 - 0.55, 8.6),
        mats["givre"],
    )
    cylinder(
        bpy,
        "Poignee",
        (x - 0.1, y - w / 2 + 0.45, 4.4),
        (x - 0.4, y - w / 2 + 0.45, 4.4),
        0.08,
        mats["laiton"],
        10,
    )
    block(bpy, "Plaque", (x - 0.14, y - 0.4, 9.65), (x - 0.1, y + 0.4, 10.05), mats["laiton"], 0.02)


def build_bolt(bpy, rng, start, end):
    """Éclair au loin dehors : tronc en zigzag et deux branches, en néon bleuté."""
    from mathutils import Vector

    mat = emissive(bpy, "Eclair", (0.75, 0.82, 1.0), 60)

    def zigzag(a, b, n, jitter, width, depth):
        a, b = Vector(a), Vector(b)
        pts = [a]
        for i in range(1, n):
            t = i / n
            p = a.lerp(b, t) + Vector((0, rng.normal(0, jitter), rng.normal(0, jitter * 0.4)))
            pts.append(p)
        pts.append(b)
        for p, q in itertools.pairwise(pts):
            o = cylinder(bpy, "Eclair", p, q, width, mat, 6)
            o.visible_shadow = False
        if depth:
            for _ in range(2):
                k = rng.integers(2, n - 2)
                p = pts[k]
                q = p + Vector((0, rng.normal(0, 8), -rng.uniform(8, 16)))
                zigzag(p, q, 6, jitter * 0.6, width * 0.5, depth - 1)

    zigzag(end, start, 14, 2.0, 0.35, 1)


def shards(bpy, mat, rng):
    import bmesh

    mesh = bpy.data.meshes.new("Eclats")
    bm = bmesh.new()
    w0, w1, _, _ = WINDOW
    for _ in range(70):
        cx = -HALF + 0.3 + abs(rng.normal(0, 1.4))
        cy = rng.uniform(w0 - 1.5, w1 + 1.0) - abs(rng.normal(0, 1.0))
        r = rng.uniform(0.05, 0.28)
        a0 = rng.uniform(0, 2 * math.pi)
        verts = [
            bm.verts.new(
                (
                    cx + r * math.cos(a0 + k * 2.1 + rng.normal(0, 0.3)),
                    cy + r * math.sin(a0 + k * 2.1 + rng.normal(0, 0.3)),
                    0.012 + rng.uniform(0, 0.02),
                )
            )
            for k in range(3)
        ]
        bm.faces.new(verts)
    bm.to_mesh(mesh)
    bm.free()
    o = bpy.data.objects.new("Eclats", mesh)
    bpy.context.scene.collection.objects.link(o)
    mesh.materials.append(mat)
    sol = o.modifiers.new("Epaisseur", "SOLIDIFY")
    sol.thickness = 0.015


def pages(bpy, rng):
    mat = image_material(bpy, "Page", os.path.join(DECALS, "Papier.png"), 0.8)
    spots = [(-2.8, -7.5, 0.4), (-0.6, -4.2, -0.6), (2.2, -9.2, 1.9), (-3.9, 1.2, 2.6), (0.4, 9.0, 0.9)]
    for i, (x, y, a) in enumerate(spots):
        o = plane(
            bpy,
            "Page",
            (x, y, 0.02 + i * 0.003),
            (0.85, 1.06),
            (0, 0, 1),
            mat,
            up=(math.sin(a), math.cos(a), 0),
        )
        bend = o.modifiers.new("Courbe", "SIMPLE_DEFORM")
        bend.deform_method = "BEND"
        bend.angle = rng.uniform(0.3, 0.7)
        bend.deform_axis = "Y"


def chair(bpy, mats, at, rng):
    """Chaise d'écolier renversée sur le côté."""
    x, y = at
    parts = [
        block(bpy, "Assise", (-0.9, -0.85, 2.6), (0.9, 0.85, 2.75), mats["bois"], 0.03),
        block(bpy, "Dossier", (-0.9, 0.7, 3.3), (0.9, 0.82, 4.6), mats["bois"], 0.03),
    ]
    for sx in (-0.8, 0.8):
        for sy in (-0.75, 0.72):
            top = 4.7 if sy > 0 else 2.6
            parts.append(cylinder(bpy, "Pied", (sx, sy, 0), (sx, sy, top), 0.07, mats["tuyau"], 8))
    from mathutils import Matrix

    m = (
        Matrix.Translation((x, y, 0.9))
        @ Matrix.Rotation(math.radians(35), 4, "Z")
        @ Matrix.Rotation(math.radians(88), 4, "Y")
    )
    for p in parts:
        p.matrix_world = m @ p.matrix_world


# ---------------------------------------------------------------------------------------
# Moui
# ---------------------------------------------------------------------------------------


def export_poses():
    out = os.path.join(tempfile.mkdtemp(), "poses.json")
    subprocess.run(
        ["lune", "run", "dev/tests/mouipose.test.luau", out], cwd=ROOT, check=True, capture_output=True
    )
    with open(out, encoding="utf-8") as f:
        return json.load(f)


def pose_for(poses, name):
    """Poses de MouiPose retouchées pour l'affiche (angles du repère de Moui : X sa droite,
    Y haut, Z arrière ; rx > 0 lève la tête)."""
    pose = json.loads(json.dumps(poses["poses"]["cri" if name == "cri" else "course"]))

    def add(bone, rx=0.0, ry=0.0, rz=0.0):
        r = pose.setdefault(bone, {"r": [0, 0, 0]})["r"]
        r[0] += rx
        r[1] += ry
        r[2] += rz

    if name == "cri":
        # Il hurle, penché sur nous, une main tendue. (Au repos, le modèle a les bras écartés :
        # rz les ramène vers le corps, rx les lève devant.)
        add("Ventre", -0.25)
        add("Poitrine", -0.05, -0.1)
        add("Tete", -0.1, -0.1, 0.08)
        add("BrasG", 0.75, 0.1, 0.1)
        add("AvantBrasG", -0.1)
        add("MainG", -0.3)
        add("BrasD", 0.45, 0, -0.1)
        add("MainD", -0.2)
    elif name == "regard":
        # Gros plan : penché sur le joueur, la tête un peu de travers, bras ouverts.
        add("Ventre", -0.3)
        add("Poitrine", -0.08)
        add("Tete", 0.3, -0.12, 0.14)
        add("BrasG", -0.1, 0, -0.35)
        add("BrasD", 0.05, 0, 0.35)
        add("AvantBrasG", 0.3)
        add("AvantBrasD", 0.35)
    return pose


def enrich_moui(pieces, glow):
    """Matériaux de Moui pour Cycles : peau grasse et translucide, yeux mouillés, le petit
    œil ambre qui luit dans le noir (repéré par sa teinte et sa hauteur)."""
    for obj in pieces:
        name = obj.name.split("_")[0].split(".")[0]
        if name not in ("Visage", "Corps"):
            continue
        n = Nodes(obj.data.materials[0])
        bsdf = next(x for x in n.nt.nodes if x.type == "BSDF_PRINCIPLED")
        bsdf.inputs["Subsurface Weight"].default_value = 0.2
        bsdf.inputs["Subsurface Radius"].default_value = (1.0, 0.35, 0.2)
        bsdf.inputs["Subsurface Scale"].default_value = 0.05
        bsdf.inputs["Coat Weight"].default_value = 0.35 if name == "Visage" else 0.18
        bsdf.inputs["Coat Roughness"].default_value = 0.3
        color = bsdf.inputs["Base Color"].links
        if name == "Visage" and color:
            hsv = n.new("ShaderNodeSeparateColor", mode="HSV")
            n.link(color[0].from_socket, hsv.inputs[0])
            hue = n.math("MULTIPLY", n.ramp(hsv.outputs[0], 0.08, 0.1), n.ramp(hsv.outputs[0], 0.16, 0.13))
            mask = n.math("MULTIPLY", hue, n.ramp(hsv.outputs[1], 0.8, 0.92))
            n.link(color[0].from_socket, bsdf.inputs["Emission Color"])
            n.link(n.math("MULTIPLY", mask, glow), bsdf.inputs["Emission Strength"])


def load_moui(bpy, glow):
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import apercu_moui

    arm, pieces = apercu_moui.charger()
    enrich_moui(pieces, glow)
    for obj in pieces:  # contours lisses en gros plan
        if obj.name.split(".")[0] in ("Visage", "Corps"):
            smooth = obj.modifiers.new("Lisse", "SUBSURF")
            smooth.levels = smooth.render_levels = 1
    return arm


def place_moui(bpy, arm, pose):
    import apercu_moui
    from mathutils import Matrix

    # Le modèle regarde vers -y : il fait face au joueur, tourné un peu vers lui.
    apercu_moui.poser(arm, pose)
    x, y = MOUI
    arm.matrix_world = (
        Matrix.Translation((x, y, 0)) @ Matrix.Rotation(math.radians(-8), 4, "Z") @ arm.matrix_world
    )
    bpy.context.view_layer.update()


def whistle_cord(bpy, arm):
    """Cordon du sifflet, une fois Moui posé : le modèle du jeu a un tube à six pans qui s'écarte
    de l'épaule quand il se penche ; l'affiche a un cordon rond, couché sur la peau."""
    import bmesh
    from mathutils import Vector
    from mathutils.bvhtree import BVHTree

    pieces = {o.name.split(".")[0]: o for o in arm.children if o.type == "MESH"}
    gear = pieces["Attirail"]
    deps = bpy.context.evaluated_depsgraph_get()
    posed = gear.evaluated_get(deps)
    points = [posed.matrix_world @ v.co for v in posed.data.vertices]
    skin = BVHTree.FromObject(pieces["Corps"], deps)
    to_skin = pieces["Corps"].matrix_world
    from_skin = to_skin.inverted()

    # Les trois tubes du cordon : anneaux de six points, sur la poitrine et le cou.
    bm = bmesh.new()
    bm.from_mesh(gear.data)
    seen, tubes = set(), []
    for start in bm.verts:
        if start.index in seen:
            continue
        seen.add(start.index)
        todo, island = [start], []
        while todo:
            v = todo.pop()
            island.append(v)
            for e in v.link_edges:
                w = e.other_vert(v)
                if w.index not in seen:
                    seen.add(w.index)
                    todo.append(w)
        rest = [gear.matrix_world @ v.co for v in island]
        low, high = min(q.z for q in rest), max(q.z for q in rest)
        if len(island) >= 54 and len(island) % 6 == 0 and low > 6.2 and high > 6.7:
            tubes.append(sorted(island, key=lambda v: v.index))
    if len(tubes) != 3:
        raise SystemExit(f"cordon du sifflet : {len(tubes)} tubes trouvés au lieu de 3")
    mat = bpy.data.materials.new("Cordon")
    mat.use_nodes = True
    n = Nodes(mat)
    bsdf = next(x for x in n.nt.nodes if x.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.9
    place = n.new("ShaderNodeTexCoord").outputs["Object"]
    wear = n.new("ShaderNodeTexNoise")
    wear.inputs["Scale"].default_value = 5
    n.link(place, wear.inputs["Vector"])
    color = n.new("ShaderNodeValToRGB")
    color.color_ramp.elements[0].position, color.color_ramp.elements[1].position = 0.35, 0.7
    color.color_ramp.elements[0].color = (0.01, 0.003, 0.003, 1)
    color.color_ramp.elements[1].color = (0.075, 0.01, 0.008, 1)
    n.link(wear.outputs[0], color.inputs[0])
    n.link(color.outputs[0], bsdf.inputs["Base Color"])
    twist = n.new("ShaderNodeTexWave")  # brins tordus
    twist.bands_direction = "DIAGONAL"
    twist.inputs["Scale"].default_value = 9
    twist.inputs["Distortion"].default_value = 1.5
    n.link(place, twist.inputs["Vector"])
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.9
    bump.inputs["Distance"].default_value = 0.02
    n.link(twist.outputs[1], bump.inputs["Height"])
    n.link(bump.outputs[0], bsdf.inputs["Normal"])
    for tube in tubes:
        line = []
        for k in range(0, len(tube), 6):
            center = sum((points[v.index] for v in tube[k : k + 6]), Vector()) / 6
            hit = skin.find_nearest(from_skin @ center)
            on_skin = to_skin @ hit[0] + (to_skin.to_3x3() @ hit[1]).normalized() * 0.03
            line.append(on_skin if (on_skin - center).length < 0.8 else center)
        for _ in range(2):
            line = [
                q if k in (0, len(line) - 1) else (line[k - 1] + q * 2 + line[k + 1]) / 4
                for k, q in enumerate(line)
            ]
        curve = bpy.data.curves.new("Cordon", "CURVE")
        curve.dimensions = "3D"
        curve.bevel_depth = 0.032
        curve.bevel_resolution = 4
        curve.resolution_u = 8
        spline = curve.splines.new("NURBS")
        spline.points.add(len(line) - 1)
        for point, q in zip(spline.points, line):
            point.co = (*q, 1)
        spline.order_u = 4
        spline.use_endpoint_u = True
        curve.materials.append(mat)
        bpy.context.scene.collection.objects.link(bpy.data.objects.new("Cordon", curve))
    bmesh.ops.delete(bm, geom=[v for tube in tubes for v in tube], context="VERTS")
    bm.to_mesh(gear.data)
    bm.free()


def eye_points(bpy, arm):
    """Milieu des deux yeux et centre de l'œil ambre (son œil gauche), une fois Moui posé."""
    amber = bone_point(arm, "OeilG")
    return (amber + bone_point(arm, "OeilD")) / 2, amber


def bone_point(arm, bone, along=0.0):
    pb = arm.pose.bones[bone]
    p = pb.head.lerp(pb.tail, along)
    return arm.matrix_world @ p


# ---------------------------------------------------------------------------------------
# Lumières, caméra, rendu
# ---------------------------------------------------------------------------------------


def setup_render(bpy, size, samples):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 6
    sc.cycles.volume_bounces = 1
    sc.cycles.volume_step_rate = 4.0
    sc.render.resolution_x, sc.render.resolution_y = size
    sc.render.resolution_percentage = 100
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Medium High Contrast"
    w = bpy.data.worlds.new("Nuit")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.004, 0.005, 0.008, 1)
    w.node_tree.nodes["Background"].inputs["Strength"].default_value = 1.0


def add_fog(bpy, density):
    mat = bpy.data.materials.new("Brume")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    nodes.remove(nodes["Principled BSDF"])
    vol = nodes.new("ShaderNodeVolumePrincipled")
    vol.inputs["Color"].default_value = (0.8, 0.82, 0.85, 1)
    vol.inputs["Density"].default_value = density
    vol.inputs["Anisotropy"].default_value = 0.6
    mat.node_tree.links.new(vol.outputs[0], nodes["Material Output"].inputs["Volume"])
    o = block(bpy, "Brume", (-HALF, Y0, 0.01), (HALF, Y1 - 0.6, HEIGHT - 0.01), mat)
    o.visible_shadow = False


def add_lights(bpy, flash_target):
    from mathutils import Vector

    sc = bpy.context.scene
    lights = []

    def light(kind, name, loc, target, energy, color, **props):
        data = bpy.data.lights.new(name, kind)
        data.energy = energy
        data.color = color
        for k, v in props.items():
            setattr(data, k, v)
        o = bpy.data.objects.new(name, data)
        sc.collection.objects.link(o)
        o.location = loc
        if target is not None:
            look_at(o, target)
        lights.append(o)
        return o

    # Éclair : lumière lointaine (soleil) qui n'entre dans le couloir fermé que par la fenêtre,
    # entre les planches : rayons dans la brume, bandes sur le sol et sur Moui.
    sun = light("SUN", "Orage", (0, 0, 0), None, 16.0, (0.62, 0.72, 1.0), angle=math.radians(0.8))
    sun.rotation_euler = Vector((-1.0, 0.25, 0.3)).to_track_quat("Z", "Y").to_euler()
    return lights


def rim_light(bpy, loc, target, energy, size=1.5):
    """Liseré froid derrière Moui : le détache du fond, sans éclairer la brume."""
    data = bpy.data.lights.new("Lisere", "AREA")
    data.energy = energy
    data.size = size
    data.color = (0.55, 0.68, 1.0)
    o = bpy.data.objects.new("Lisere", data)
    bpy.context.scene.collection.objects.link(o)
    o.visible_volume_scatter = False
    o.location = loc
    look_at(o, target)


def flashlight(bpy, cam_loc, target, energy=9000, size=34, blend=0.55):
    from mathutils import Vector

    data = bpy.data.lights.new("Lampe", "SPOT")
    data.energy = energy
    data.color = (1.0, 0.86, 0.66)
    data.spot_size = math.radians(size)
    data.spot_blend = blend
    data.shadow_soft_size = 0.08
    o = bpy.data.objects.new("Lampe", data)
    bpy.context.scene.collection.objects.link(o)
    o.location = Vector(cam_loc) + Vector((0.7, 0.4, -0.9))
    look_at(o, target)
    return o


def camera(bpy, loc, aim, lens, fstop, focus):
    sc = bpy.context.scene
    cam = sc.camera
    if cam is None:
        cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
        sc.collection.objects.link(cam)
        sc.camera = cam
    cam.location = loc
    look_at(cam, aim)
    cam.data.lens = lens
    cam.data.sensor_fit = "HORIZONTAL"
    cam.data.sensor_width = 36
    cam.data.clip_start = 0.05
    cam.data.clip_end = 300
    cam.data.dof.use_dof = True
    cam.data.dof.aperture_fstop = fstop
    cam.data.dof.focus_distance = (focus - cam.location).length
    return cam


def render(bpy, path):
    sc = bpy.context.scene
    sc.render.filepath = path
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_depth = "16"
    bpy.ops.render.render(write_still=True)


def render_shot(name, draft):
    """Construit la scène et rend un plan. Retourne le chemin du rendu brut (16 bits)."""
    bpy = bpy_module()
    from mathutils import Vector

    cfg = SHOTS[name]
    rng = np.random.default_rng(7)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    arm = load_moui(bpy, cfg["glow"])
    size = cfg["size"]
    samples = cfg["samples"]
    if draft:
        size = (size[0] // 3, size[1] // 3)
        samples = 24
    setup_render(bpy, size, samples)
    build_corridor(bpy, rng)
    add_fog(bpy, cfg["fog"])
    place_moui(bpy, arm, pose_for(export_poses(), cfg["pose"]))
    whistle_cord(bpy, arm)
    head = bone_point(arm, "Tete", 0.35)
    chest = bone_point(arm, "Poitrine", 0.5)
    storm = add_lights(bpy, chest)[0]
    if name == "miniature":
        loc = Vector(cfg["camera"])
        camera(bpy, loc, cfg["aim"], cfg["lens"], cfg["fstop"], head)
        # Lampe du joueur tenue bas : le visage est éclairé par en dessous.
        lamp = flashlight(bpy, loc, head, 3000, 60, 0.8)
        lamp.location = loc + Vector((-0.6, 0.4, -2.2))
        look_at(lamp, chest.lerp(head, 0.8))
        for x, energy in ((-3.6, 130), (5.4, 90)):
            rim_light(bpy, (x, 0.6, 9.6), Vector((1.4, -4.6, 6.2)), energy, 1.6)
    else:
        # Visage vu de trois quarts, d'un peu plus bas, à quelques studs ; point sur l'œil luisant.
        eyes, amber = eye_points(bpy, arm)
        toward = (Vector(SHOTS["miniature"]["camera"]) - eyes).normalized()
        side = toward.cross(Vector((0, 0, 1))).normalized()
        loc = eyes + toward * 3.5 + side * 1.0 + Vector((0, 0, -0.4))
        aim = eyes + Vector((0, 0, -0.32))
        camera(bpy, loc, aim, cfg["lens"], cfg["fstop"], amber)
        lamp = flashlight(bpy, loc, eyes, 950, 26)
        lamp.location = loc - side * 1.1 + Vector((0, 0, -1.3))
        look_at(lamp, eyes + Vector((0, 0, -0.55)))
        # Pas d'éclair sur le visage : un liseré froid derrière lui, de chaque côté.
        storm.data.energy = 0
        for k, s in ((1, 1), (-1, 0.5)):
            place = eyes - toward * 3.0 + side * (2.6 * k) + Vector((0, 0, 1.6))
            rim_light(bpy, place, eyes + Vector((0, 0, -0.4)), 140 * s)
        # Un reflet froid sur la main tendue du premier plan, sinon toute noire.
        hand = bone_point(arm, "MainD", 1.0)
        rim_light(bpy, hand + side * 1.2 + toward * 1.2 + Vector((0, 0, 0.9)), hand, 30, 0.6)
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, f"{name}{'_brouillon' if draft else ''}.png")
    render(bpy, path)
    return path


# ---------------------------------------------------------------------------------------
# Finition d'affiche (numpy + OpenCV + Pillow)
# ---------------------------------------------------------------------------------------


def read_render(path):
    import cv2

    a = cv2.imread(path, cv2.IMREAD_UNCHANGED)
    a = a[:, :, :3][:, :, ::-1].astype(np.float32)
    return a / (65535.0 if a.max() > 255 else 255.0)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def luma(img):
    return img @ np.array([0.299, 0.587, 0.114], dtype=np.float32)


def grade(img):
    """Ombres bleu-vert, hautes lumières chaudes, contraste en S, couleurs un peu éteintes."""
    y = luma(img)[..., None]
    shadows = 1 - smoothstep(0.0, 0.45, y)
    highs = smoothstep(0.45, 1.0, y)
    img = img + shadows * np.array([-0.012, 0.004, 0.018]) + highs * np.array([0.03, 0.012, -0.03])
    img = y + (img - y) * 0.88
    img = np.clip(img, 0, 1)
    img = img + 0.22 * (smoothstep(0, 1, img) - img)  # S
    return np.clip(img, 0, 1)


def bloom(img, threshold=0.62, strength=0.55):
    import cv2

    h, w = img.shape[:2]
    bright = np.clip(img - threshold, 0, None) / (1 - threshold)
    acc = np.zeros_like(img)
    for sigma, k in ((0.006, 0.5), (0.02, 0.35), (0.06, 0.25)):
        s = sigma * max(h, w)
        acc += k * cv2.GaussianBlur(bright, (0, 0), s)
    return np.clip(img + strength * acc, 0, 1)


def aberration(img, amount=0.0018):
    import cv2

    h, w = img.shape[:2]
    out = img.copy()
    for ch, k in ((0, 1 + amount), (2, 1 - amount)):
        m = cv2.getRotationMatrix2D((w / 2, h / 2), 0, k)
        out[..., ch] = cv2.warpAffine(img[..., ch], m, (w, h), borderMode=cv2.BORDER_REFLECT)
    return out


def vignette(img, strength=0.55, center=(0.5, 0.5)):
    h, w = img.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    dx = (xx / w - center[0]) * (w / max(w, h)) * 2
    dy = (yy / h - center[1]) * (h / max(w, h)) * 2
    r = np.sqrt(dx * dx + dy * dy)
    v = 1 - strength * smoothstep(0.35, 1.25, r)
    return img * v[..., None]


def grain(img, rng, amount=0.028):
    import cv2

    h, w = img.shape[:2]
    n = rng.normal(0, 1, (h, w)).astype(np.float32)
    n = cv2.GaussianBlur(n, (0, 0), 0.7)
    y = luma(img)
    weight = amount * (0.4 + 0.6 * (1 - np.abs(y - 0.35) * 1.6).clip(0, 1))
    return np.clip(img + (n * weight)[..., None], 0, 1)


def font_file(family, weight):
    """Police Google Fonts (licence OFL), téléchargée une fois dans le cache."""
    import re
    import urllib.request

    folder = os.path.join(CACHE, "polices")
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, f"{family.replace(' ', '')}-{weight}.ttf")
    if not os.path.exists(path):
        url = f"https://fonts.googleapis.com/css2?family={family.replace(' ', '+')}:wght@{weight}"
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/4.0"})
        css = urllib.request.urlopen(req, timeout=30).read().decode()
        urllib.request.urlretrieve(re.search(r"url\((https://[^)]+\.ttf)\)", css).group(1), path)
    return path


def worn_mask(size, rng, scale, amount):
    """Masque d'usure (encre qui manque par endroits) pour le titre."""
    import cv2

    h, w = size
    n = rng.random((h // scale + 2, w // scale + 2)).astype(np.float32)
    n = cv2.resize(n, (w, h), interpolation=cv2.INTER_CUBIC)
    fine = cv2.GaussianBlur(rng.random((h, w)).astype(np.float32), (0, 0), 1.2)
    v = 0.65 * n + 0.35 * fine
    return 1 - smoothstep(1 - amount - 0.05, 1 - amount + 0.05, v)


def draw_title(img, rng, box, title_px, tagline=None, tag_px=0, align="left", spread=1.0, lines=(TITLE,)):
    """Titre en capitales romaines, gravé et usé (filet clair, ombre portée, halo sombre),
    accroche à la machine à écrire en dessous. `box` = (x, y) du coin haut gauche (ou du
    centre haut si align = "center") ; `lines` : le titre, une ou plusieurs lignes."""
    import cv2
    from PIL import Image, ImageDraw, ImageFont

    h, w = img.shape[:2]
    font = ImageFont.truetype(font_file("Cinzel", 900), title_px)
    layer = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(layer)
    # Espacement des lettres : chaque lettre posée à la main.
    gap = title_px * 0.06 * spread
    x0, y0 = box
    total = 0
    for row, line in enumerate(lines):
        widths = [d.textlength(c, font=font) for c in line]
        length = sum(widths) + gap * (len(line) - 1)
        total = max(total, length)
        x = x0 - length / 2 if align == "center" else x0
        for c, cw in zip(line, widths):
            d.text((x, y0 + row * title_px * 0.92), c, font=font, fill=255)
            x += cw + gap
    if align == "center":
        x0 -= total / 2
    alpha = np.asarray(layer, dtype=np.float32) / 255
    bbox = np.argwhere(alpha > 0.5)
    top, bottom = bbox[:, 0].min(), bbox[:, 0].max()
    # Halo sombre derrière (lisibilité), ombre portée, usure.
    halo = cv2.GaussianBlur(alpha, (0, 0), title_px * 0.35)
    img = img * (1 - 0.65 * np.clip(halo * 1.6, 0, 1))[..., None]
    shadow = np.roll(
        cv2.GaussianBlur(alpha, (0, 0), title_px * 0.03), (int(title_px * 0.04), int(title_px * 0.03)), (0, 1)
    )
    img = img * (1 - 0.8 * shadow)[..., None]
    wear = worn_mask((h, w), rng, max(3, title_px // 10), 0.16)
    a = alpha * wear
    # Os jauni, un peu plus sombre en bas des lettres ; filet clair en haut à gauche.
    yy = np.arange(h, dtype=np.float32)[:, None]
    cap = max(1, bottom - top - (len(lines) - 1) * title_px * 0.92)  # hauteur d'une ligne
    tgrad = np.clip(((yy - top) % (title_px * 0.92)) / cap, 0, 1)
    color = np.stack([0.93 - 0.2 * tgrad, 0.88 - 0.22 * tgrad, 0.78 - 0.24 * tgrad], -1) * np.ones(
        (1, w, 1), np.float32
    )
    edge = np.clip(alpha - np.roll(alpha, (2, 2), (0, 1)), 0, 1)
    color = color + 0.15 * edge[..., None]
    # Tache de sang qui coule de deux lettres.
    img = img * (1 - a[..., None]) + np.clip(color, 0, 1) * a[..., None]
    if tagline:
        # Une accroche trop longue rétrécit : elle ne dépasse pas le bras de Moui.
        elite = font_file("Special Elite", 400)
        length = ImageFont.truetype(elite, tag_px).getlength(tagline)
        tag_px = int(tag_px * min(1.0, w * TAG_WIDTH / length))
        tfont = ImageFont.truetype(elite, tag_px)
        tl = Image.new("L", (w, h), 0)
        td = ImageDraw.Draw(tl)
        tw = td.textlength(tagline, font=tfont)
        tx = x0 + (total - tw) / 2 if align == "center" else x0 + title_px * 0.04
        ty = bottom + title_px * 0.28
        td.text((tx, ty), tagline, font=tfont, fill=255)
        ta = np.asarray(tl, dtype=np.float32) / 255
        th = cv2.GaussianBlur(ta, (0, 0), tag_px * 0.4)
        img = img * (1 - 0.75 * np.clip(th * 1.8, 0, 1))[..., None]
        ta = ta * worn_mask((h, w), rng, 3, 0.08)
        red = np.array([0.88, 0.17, 0.11], np.float32)
        img = img * (1 - ta[..., None]) + red * ta[..., None]
    return img


def finish(raw, kind, rng, lang=None, titled=True):
    img = read_render(raw)
    img = grade(img)
    img = bloom(img)
    img = aberration(img)
    if kind == "miniature":
        img = vignette(img, 0.6, (0.55, 0.5))
    else:
        img = vignette(img, 0.5, (0.5, 0.45))
    img = grain(img, rng)
    h, w = img.shape[:2]
    if titled:
        if kind == "miniature":
            box = (int(w * 0.045), int(h * 0.05))
            img = draw_title(
                img, rng, box, int(h * 0.175), TAGLINES[lang], int(h * 0.06), lines=TITLE.split()
            )
        else:
            img = draw_title(img, rng, (w // 2, int(h * 0.80)), int(h * 0.105), align="center", spread=0.6)
    return img


def save(img, path, size):
    from PIL import Image

    im = Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8))
    if im.size != size:
        im = im.resize(size, Image.LANCZOS)
    im.save(path, optimize=True)
    print("écrit :", os.path.relpath(path, ROOT))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--seulement", help="icone ou miniature")
    parser.add_argument("--brouillon", action="store_true")
    parser.add_argument("--finition", action="store_true")
    parser.add_argument("--brut")
    args = parser.parse_args()
    os.chdir(ROOT)
    shots = [args.seulement] if args.seulement else ["miniature", "icone"]
    os.makedirs(OUT, exist_ok=True)
    out = OUT
    if args.brouillon:
        out = os.path.join(CACHE, "brouillon")
        os.makedirs(out, exist_ok=True)
    for name in shots:
        raw = os.path.join(CACHE, f"{name}{'_brouillon' if args.brouillon else ''}.png")
        if not (args.finition and os.path.exists(raw)):
            # Un plan = une scène Blender neuve (sous-processus : rien ne traîne d'un plan à l'autre).
            subprocess.run(
                [sys.executable, __file__, "--rendu", name] + (["--brouillon"] if args.brouillon else []),
                check=True,
            )
        if args.brut:
            os.makedirs(args.brut, exist_ok=True)
            shutil.copy(raw, os.path.join(args.brut, os.path.basename(raw)))
        rng = np.random.default_rng(11)
        if name == "miniature":
            for lang in TAGLINES:
                size = (640, 360) if args.brouillon else (1920, 1080)
                save(
                    finish(raw, name, np.random.default_rng(11), lang),
                    os.path.join(out, f"Miniature_{lang}.png"),
                    size,
                )
        else:
            size = (512, 512)
            save(finish(raw, name, rng), os.path.join(out, "Icone.png"), size)
            save(
                finish(raw, name, np.random.default_rng(11), titled=False),
                os.path.join(out, "Icone_sans_titre.png"),
                size,
            )


if __name__ == "__main__":
    if "--rendu" in sys.argv:
        i = sys.argv.index("--rendu")
        print("rendu :", render_shot(sys.argv[i + 1], "--brouillon" in sys.argv), flush=True)
    else:
        main()
