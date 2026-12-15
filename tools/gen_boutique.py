#!/usr/bin/env python3
"""Icônes des produits de la boutique (Config.Boutique) dans assets/boutique/<Clé>.png, 512 × 512.

Des objets de l'internat posés sur le vieux bureau de l'économe, rendus en 3D par Blender
(Cycles), à la lumière chaude d'une lampe de bureau, avec un liseré froid derrière :
  PassePartout  grande clé de fer forgé, anneau trilobé, panneton ouvragé
  Trousseau     anneau de fer et quatre clés (laiton, fer, cuivre, nickel)
  Piles         trois piles d'époque à étiquette bleu nuit et crème
  Reveil        réveil à deux cloches, boîtier laqué rouge comme celui du jeu, cadran à 3 h 07
  Medaille      médaille dorée à trèfle d'émail vert, sur sa chaînette
  Chaussons     paire de chaussons de feutre bordeaux à pompon
  Sels          flacon de pharmacie en verre brun, bouchon émeri, étiquette ; cristaux renversés
  Fusible       fusible de porcelaine à lames de laiton et bobine de fil de cuivre
  Plan          plan de l'internat plié en deux (dessiné à l'encre, croix rouge) et crayon
Fond plein (le bureau), sans texte : Roblox affiche le nom du produit à côté.
Mettre ces images sur create.roblox.com (ou tools/create_products.py, qui les envoie).

    python3 tools/gen_boutique.py [--out dossier] [--seulement Cle1,Cle2] [--brouillon]

Dépendances : bpy (Blender en module), numpy, Pillow ; reprend matériaux et formes de
tools/gen_badges.py.
"""

import argparse
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_badges as gb

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZE = 512
KEYS = ("PassePartout", "Trousseau", "Piles", "Reveil", "Medaille", "Chaussons", "Sels", "Fusible", "Plan")
GOLD = (0.8, 0.6, 0.24)

IRON = (0.16, 0.15, 0.14)
BRASS = (0.72, 0.52, 0.22)
COPPER = (0.62, 0.3, 0.17)
NICKEL = (0.55, 0.55, 0.52)


# --- Décor : le bureau -------------------------------------------------------------------


def wood(bpy):
    """Noyer sombre ciré : veines (texture d'ondes déformée), rugosité qui varie."""
    mat, n, ln, bsdf = gb.node_mat(bpy, "Noyer")
    coord = n.new("ShaderNodeTexCoord")
    mapping = n.new("ShaderNodeMapping")
    # Cernes de croissance vus en long (dessin « cathédrale ») : anneaux très étirés le long
    # du fil (X), centrés hors du cadre, un peu tordus.
    mapping.inputs["Scale"].default_value = (0.09, 1.0, 0.09)
    mapping.inputs["Location"].default_value = (0.0, 1.9, 0.0)
    ln.new(coord.outputs["Object"], mapping.inputs["Vector"])
    wave = n.new("ShaderNodeTexWave")
    wave.wave_type = "RINGS"
    wave.rings_direction = "SPHERICAL"
    wave.inputs["Scale"].default_value = 0.9
    wave.inputs["Distortion"].default_value = 4.0
    wave.inputs["Detail"].default_value = 3.0
    wave.inputs["Detail Scale"].default_value = 1.5
    ln.new(mapping.outputs["Vector"], wave.inputs["Vector"])
    # Fibres : bruit très étiré le long du fil du bois.
    fibre_map = n.new("ShaderNodeMapping")
    fibre_map.inputs["Scale"].default_value = (0.12, 9.0, 1.0)
    ln.new(coord.outputs["Object"], fibre_map.inputs["Vector"])
    fibre = n.new("ShaderNodeTexNoise")
    fibre.inputs["Scale"].default_value = 5.0
    fibre.inputs["Detail"].default_value = 8.0
    ln.new(fibre_map.outputs["Vector"], fibre.inputs["Vector"])
    grain = n.new("ShaderNodeMix")
    grain.inputs["Factor"].default_value = 0.35
    ln.new(wave.outputs["Fac"], grain.inputs["A"])
    ln.new(fibre.outputs["Fac"], grain.inputs["B"])
    ramp = n.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.15
    ramp.color_ramp.elements[0].color = (0.04, 0.017, 0.008, 1)
    ramp.color_ramp.elements[1].position = 0.85
    ramp.color_ramp.elements[1].color = (0.12, 0.055, 0.026, 1)
    ln.new(grain.outputs["Result"], ramp.inputs["Fac"])
    ln.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    noise = n.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 14.0
    rough = n.new("ShaderNodeMapRange")
    rough.inputs["To Min"].default_value = 0.28
    rough.inputs["To Max"].default_value = 0.62
    ln.new(noise.outputs["Fac"], rough.inputs["Value"])
    ln.new(rough.outputs["Result"], bsdf.inputs["Roughness"])
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.06
    ln.new(grain.outputs["Result"], bump.inputs["Height"])
    ln.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def desk(bpy):
    bpy.ops.mesh.primitive_plane_add(size=14, location=(0, 0, 0))
    gb.finish_obj(bpy, bpy.context.active_object, wood(bpy), smooth=False)
    # Mur du bureau, loin derrière : plâtre vert sombre, dans le flou.
    wall = gb.plain(bpy, "Platre", (0.035, 0.045, 0.04), rough=0.9)
    gb.box(bpy, (14, 0.2, 8), (0, 3.6, 4), wall, bevel=0)


def lights(bpy, target, key_energy=420):
    from mathutils import Vector

    sc = bpy.context.scene
    world = bpy.data.worlds.new("Nuit")
    sc.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.01, 0.012, 0.02, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6

    def area(name, energy, size, color, loc):
        light = bpy.data.objects.new(name, bpy.data.lights.new(name, "AREA"))
        light.data.energy = energy
        light.data.size = size
        light.data.color = color
        sc.collection.objects.link(light)
        light.location = loc
        light.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        return light

    # Lampe de bureau : chaude, en haut à gauche, assez proche pour un halo sur le bois.
    area("Lampe", key_energy, 1.2, (1.0, 0.78, 0.52), (-2.4, -1.2, 3.4))
    area("Contre", 160, 2.4, (0.55, 0.68, 1.0), (2.6, 2.8, 1.4))
    area("Douce", 40, 5.0, (1.0, 0.9, 0.8), (0.5, -4.0, 4.0))


def camera(bpy, loc, target, lens=50, fstop=4.0, focus=None):
    from mathutils import Vector

    sc = bpy.context.scene
    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.location = loc
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    cam.data.dof.use_dof = True
    cam.data.dof.aperture_fstop = fstop
    cam.data.dof.focus_distance = focus or (Vector(target) - Vector(loc)).length


def render_settings(bpy, res, samples):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.render.resolution_x = sc.render.resolution_y = res
    sc.render.image_settings.color_mode = "RGB"
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Medium High Contrast"


# --- Objets ------------------------------------------------------------------------------


def key(bpy, at, angle, color, scale=1.0, bow="trefle", rough=0.38, patina=0.7):
    """Clé ancienne couchée sur le bureau : `at` = centre de l'anneau, `angle` = direction de
    la tige (radians, dans le plan du bureau)."""
    mat = gb.metal(bpy, "Cle", color, rough=rough, patina=patina, wear=0.16, reach=0.05 * scale)
    s = scale
    root = bpy.data.objects.new("Cle", None)
    bpy.context.scene.collection.objects.link(root)
    r = 0.05 * s  # rayon du fer
    z = r
    # Anneau : trèfle (trois boucles) ou simple ovale.
    if bow == "trefle":
        for k in range(3):
            a = math.radians(90 + 120 * k)
            gb.torus(bpy, 0.12 * s, r * 0.8, (math.cos(a) * 0.13 * s, math.sin(a) * 0.13 * s, z), mat, parent=root)
        gb.torus(bpy, 0.27 * s, r, (0, 0, z), mat, scale=(1, 1, 1), parent=root)
    else:
        gb.torus(bpy, 0.22 * s, r, (0, 0, z), mat, scale=(1.0, 0.78, 1), parent=root)
    # Bagues entre l'anneau et la tige.
    for i, x in enumerate((0.33, 0.4)):
        gb.torus(bpy, r * 1.3, r * 0.55, (x * s, 0, z), mat, rot=(0, math.pi / 2, 0), parent=root)
        if i == 0:
            gb.ball(bpy, r * 1.25, ((x - 0.035) * s, 0, z), mat, parent=root)
    # Tige.
    length = 1.25 * s
    gb.cyl(bpy, r, length, (0.3 * s + length / 2, 0, z), mat, rot=(0, math.pi / 2, 0), verts=24, parent=root)
    gb.ball(bpy, r, (0.3 * s + length, 0, z), mat, parent=root)
    # Panneton : un plat avec deux dents.
    tip = 0.3 * s + length
    gb.box(bpy, (0.2 * s, 0.24 * s, 0.05 * s), (tip - 0.14 * s, -0.14 * s, z), mat, bevel=0.008 * s, parent=root)
    gb.box(bpy, (0.06 * s, 0.1 * s, 0.05 * s), (tip - 0.2 * s, -0.31 * s, z), mat, bevel=0.006 * s, parent=root)
    gb.box(bpy, (0.06 * s, 0.07 * s, 0.05 * s), (tip - 0.07 * s, -0.29 * s, z), mat, bevel=0.006 * s, parent=root)
    root.location = at
    root.rotation_euler = (0, 0, angle)
    return root


def subject_passepartout(bpy):
    key(bpy, (-0.75, 0.3, 0), math.radians(-18), IRON, scale=1.05, bow="trefle", rough=0.45, patina=0.9)
    # Ficelle et étiquette de carton : l'économe range ses clés.
    paper = gb.plain(bpy, "Carton", (0.55, 0.45, 0.3), rough=0.85)
    gb.box(bpy, (0.4, 0.24, 0.012), (-0.72, -0.38, 0.006), paper, rot=(0, 0, math.radians(-14)), bevel=0.004)
    hole = gb.plain(bpy, "Oeillet", (0.6, 0.5, 0.3), rough=0.4)
    gb.cyl(bpy, 0.03, 0.016, (-0.88, -0.34, 0.012), hole, verts=16)
    # Ficelle en boucle : de l'œillet à l'anneau, deux brins un peu écartés.
    string = gb.plain(bpy, "Ficelle", (0.4, 0.32, 0.22), rough=0.9)
    for (x0, y0), (x1, y1) in (((-0.88, -0.34), (-0.86, 0.03)), ((-0.88, -0.34), (-0.76, 0.02))):
        length = math.hypot(x1 - x0, y1 - y0)
        turn = math.atan2(y1 - y0, x1 - x0)
        mid = ((x0 + x1) / 2, (y0 + y1) / 2, 0.012)
        gb.cyl(bpy, 0.011, length, mid, string, rot=(0, math.pi / 2, turn), verts=8)
    camera(bpy, (0.1, -2.9, 2.9), (-0.02, 0.0, 0.05), lens=60, fstop=5.6)


def subject_trousseau(bpy):
    ring_mat = gb.metal(bpy, "Anneau", IRON, rough=0.35, patina=0.8, reach=0.04)
    gb.torus(bpy, 0.42, 0.035, (-0.55, 0.2, 0.035), ring_mat)
    # Quatre clés dont l'anneau passe dans l'anneau du trousseau.
    specs = [
        (BRASS, math.radians(-28), "trefle", 0.85),
        (IRON, math.radians(8), "ovale", 0.8),
        (COPPER, math.radians(-62), "ovale", 0.72),
        (NICKEL, math.radians(38), "trefle", 0.7),
    ]
    for color, angle, bow, scale in specs:
        hook = (-0.55 + math.cos(angle) * 0.42, 0.2 + math.sin(angle) * 0.42, 0.045)
        bow_r = 0.27 * scale if bow == "trefle" else 0.22 * scale
        at = (hook[0] + math.cos(angle) * bow_r * 0.75, hook[1] + math.sin(angle) * bow_r * 0.75, 0.01)
        key(bpy, at, angle, color, scale=scale, bow=bow, rough=0.3 if color != IRON else 0.42, patina=0.55)
    camera(bpy, (0.3, -3.0, 3.1), (0.1, 0.05, 0.05), lens=52, fstop=5.6)


def label_material(bpy):
    """Étiquette de pile d'époque : bleu nuit, large bande crème et filet ocre (selon la hauteur)."""
    mat, n, ln, bsdf = gb.node_mat(bpy, "Etiquette")
    coord = n.new("ShaderNodeTexCoord")
    sep = n.new("ShaderNodeSeparateXYZ")
    ln.new(coord.outputs["Object"], sep.inputs[0])
    ramp = n.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "CONSTANT"
    els = ramp.color_ramp.elements
    els[0].position = 0.0
    els[0].color = (0.004, 0.018, 0.11, 1)
    els[1].position = 0.3
    els[1].color = (0.62, 0.56, 0.42, 1)
    e = els.new(0.62)
    e.color = (0.004, 0.018, 0.11, 1)
    e = els.new(0.76)
    e.color = (0.55, 0.3, 0.04, 1)
    e = els.new(0.82)
    e.color = (0.004, 0.018, 0.11, 1)
    rng = n.new("ShaderNodeMapRange")
    rng.inputs["From Min"].default_value = -0.5
    rng.inputs["From Max"].default_value = 0.5
    ln.new(sep.outputs["Z"], rng.inputs["Value"])
    ln.new(rng.outputs["Result"], ramp.inputs["Fac"])
    # Usure : le papier pâlit par endroits.
    noise = n.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 30.0
    mix = n.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.inputs["Factor"].default_value = 0.07
    ln.new(ramp.outputs["Color"], mix.inputs["A"])
    ln.new(noise.outputs["Color"], mix.inputs["B"])
    ln.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.55
    bsdf.inputs["Coat Weight"].default_value = 0.3
    return mat


def battery(bpy, loc, rot, label):
    steel = gb.metal(bpy, "Acier", NICKEL, rough=0.25, patina=0.4, reach=0.03)
    root = bpy.data.objects.new("Pile", None)
    bpy.context.scene.collection.objects.link(root)
    gb.cyl(bpy, 0.17, 0.66, (0, 0, 0), label, verts=48, bevel=0.01, parent=root)
    gb.cyl(bpy, 0.168, 0.06, (0, 0, -0.35), steel, verts=48, bevel=0.01, parent=root)
    gb.cyl(bpy, 0.15, 0.03, (0, 0, 0.345), steel, verts=48, bevel=0.008, parent=root)
    gb.cyl(bpy, 0.055, 0.07, (0, 0, 0.385), steel, verts=24, bevel=0.012, parent=root)
    root.location = loc
    root.rotation_euler = rot
    return root


def subject_piles(bpy):
    label = label_material(bpy)
    battery(bpy, (-0.05, 0.25, 0.4), (0, 0, math.radians(20)), label)  # debout
    battery(bpy, (-0.55, -0.25, 0.17), (math.radians(90), 0, math.radians(-70)), label)  # couchée
    battery(bpy, (0.5, -0.15, 0.17), (math.radians(90), 0, math.radians(-15)), label)
    camera(bpy, (0.25, -3.0, 2.2), (0.0, 0.0, 0.28), lens=55, fstop=5.6)


def subject_reveil(bpy):
    red = gb.plain(bpy, "Laque", (0.42, 0.03, 0.02), rough=0.22)
    red.node_tree.nodes["Principled BSDF"].inputs["Coat Weight"].default_value = 0.8
    brass = gb.metal(bpy, "Laiton", BRASS, rough=0.22, patina=0.6, reach=0.04)
    dial = gb.plain(bpy, "Cadran", (0.78, 0.72, 0.58), rough=0.5)
    ink = gb.plain(bpy, "Encre", (0.02, 0.02, 0.02), rough=0.4)
    dial.node_tree.nodes["Principled BSDF"].inputs["Coat Weight"].default_value = 0.7
    cz = 0.72  # centre du boîtier
    front = (math.pi / 2, 0, 0)  # cylindre couché, axe vers -Y (vers la caméra)
    gb.cyl(bpy, 0.55, 0.42, (0, 0.05, cz), red, rot=front, verts=64, bevel=0.04)
    gb.torus(bpy, 0.53, 0.04, (0, -0.17, cz), brass, rot=front)
    gb.cyl(bpy, 0.5, 0.01, (0, -0.165, cz), dial, rot=front, verts=64)
    for h in range(12):
        a = math.radians(90 - 30 * h)
        length = 0.08 if h % 3 == 0 else 0.045
        x, z = math.cos(a) * 0.41, math.sin(a) * 0.41
        gb.box(bpy, (0.022, 0.006, length), (x, -0.172, cz + z), ink, rot=(0, -a + math.pi / 2, 0), bevel=0)
    # Aiguilles : 3 h 07, comme la légende de la cinématique.
    for angle, length, width in ((math.radians(90 - 93.5), 0.25, 0.035), (math.radians(90 - 42), 0.36, 0.022)):
        x, z = math.cos(angle) * length / 2, math.sin(angle) * length / 2
        gb.box(bpy, (width, 0.006, length), (x, -0.178, cz + z), ink, rot=(0, -angle + math.pi / 2, 0), bevel=0)
    gb.ball(bpy, 0.03, (0, -0.18, cz), brass)
    # Cloches, marteau, poignée, pieds, clé de remontage.
    for side in (-1, 1):
        x = side * 0.36
        gb.ball(bpy, 0.22, (x, 0.02, cz + 0.56), brass, scale=(1, 1, 0.75))
        gb.cyl(bpy, 0.03, 0.18, (x * 0.8, 0.02, cz + 0.45), brass, verts=12)
        gb.cyl(bpy, 0.04, 0.22, (side * 0.32, 0.02, 0.12), brass, rot=(0, side * math.radians(25), 0), verts=16)
        gb.ball(bpy, 0.06, (side * 0.37, 0.02, 0.04), brass)
    gb.cyl(bpy, 0.02, 0.3, (0, 0.02, cz + 0.66), brass, rot=(0, math.pi / 2, 0), verts=12)
    gb.ball(bpy, 0.05, (0, 0.02, cz + 0.66), brass)
    gb.torus(bpy, 0.2, 0.025, (0, 0.06, cz + 0.6), brass, rot=(math.pi / 2, 0, 0), scale=(1, 0.6, 1))
    gb.cyl(bpy, 0.025, 0.14, (0, 0.24, cz), brass, rot=front, verts=12)
    gb.box(bpy, (0.22, 0.02, 0.1), (0, 0.31, cz), brass, bevel=0.01)
    camera(bpy, (1.7, -3.0, 1.5), (0.02, 0.0, 0.76), lens=50, fstop=4.0)


def subject_medaille(bpy):
    gold = gb.metal(bpy, "Or", GOLD, rough=0.22, patina=0.75, reach=0.03)
    green = gb.plain(bpy, "EmailVert", (0.006, 0.06, 0.02), rough=0.08)
    green.node_tree.nodes["Principled BSDF"].inputs["Coat Weight"].default_value = 1.0
    tilt = (math.radians(14), 0, 0)
    # Médaille un peu soulevée par sa chaînette : disque, bord perlé, trèfle d'émail en relief.
    gb.cyl(bpy, 0.62, 0.06, (0, 0, 0.09), gold, rot=tilt, verts=96, bevel=0.012)
    gb.torus(bpy, 0.6, 0.035, (0, 0, 0.12), gold, rot=tilt)
    for k in range(36):
        a = 2 * math.pi * k / 36
        x, y = math.cos(a) * 0.52, math.sin(a) * 0.52
        gb.ball(bpy, 0.022, (x, y * math.cos(tilt[0]), 0.13 + y * math.sin(tilt[0])), gold)
    gb.cyl(bpy, 0.42, 0.02, (0, 0.0, 0.125), green, rot=tilt, verts=96)
    for k in range(4):
        a = math.radians(45 + 90 * k)
        cx, cy = math.cos(a) * 0.13, math.sin(a) * 0.13
        z = 0.16 + cy * math.sin(tilt[0])
        gb.ball(bpy, 0.12, (cx, cy * math.cos(tilt[0]), z), gold, scale=(1, 1, 0.35))
    gb.ball(bpy, 0.05, (0, 0, 0.17), gold, scale=(1, 1, 0.5))
    gb.cyl(bpy, 0.018, 0.26, (0.05, -0.22, 0.13), gold, rot=(math.radians(90), 0, math.radians(15)), verts=12)
    # Bélière et chaînette qui serpente sur le bureau.
    gb.torus(bpy, 0.07, 0.02, (0, 0.66, 0.2), gold, rot=(0, math.radians(90), 0))
    x, y = 0.0, 0.74
    for k in range(26):
        a = math.radians(80 + 70 * math.sin(k * 0.35))
        x, y = x + math.cos(a) * 0.085, y + math.sin(a) * 0.085
        rot = (math.radians(90) if k % 2 else 0, 0, a)
        gb.torus(bpy, 0.045, 0.011, (x, y, 0.02), gold, rot=rot, scale=(1.4, 1, 1))
    camera(bpy, (0.6, -2.5, 2.5), (0.05, 0.18, 0.1), lens=52, fstop=5.6)


def felt(bpy, color):
    """Feutre de laine : velours (sheen), très mat, petites bosses de fibres."""
    mat, n, ln, bsdf = gb.node_mat(bpy, "Feutre")
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Roughness"].default_value = 0.95
    bsdf.inputs["Sheen Weight"].default_value = 0.6
    bsdf.inputs["Sheen Roughness"].default_value = 0.5
    bsdf.inputs["Sheen Tint"].default_value = tuple(min(1, c * 2.0 + 0.05) for c in color) + (1,)
    noise = n.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 160.0
    noise.inputs["Detail"].default_value = 6.0
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.25
    ln.new(noise.outputs["Fac"], bump.inputs["Height"])
    ln.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def slipper(bpy, at, angle, mat, sole, inside, pompom):
    root = bpy.data.objects.new("Chausson", None)
    bpy.context.scene.collection.objects.link(root)
    # Semelle ovale, bout fermé bombé (la moitié avant), talon bas, ouverture sombre bordée.
    gb.cyl(bpy, 0.5, 0.08, (0, 0, 0.04), sole, verts=64, bevel=0.03, parent=root).scale = (0.58, 1.0, 1)
    gb.ball(bpy, 0.5, (0, 0.17, 0.06), mat, scale=(0.56, 0.64, 0.38), parent=root)
    gb.ball(bpy, 0.5, (0, -0.3, 0.04), mat, scale=(0.56, 0.42, 0.24), parent=root)
    gb.cyl(bpy, 0.2, 0.02, (0, -0.16, 0.18), inside, verts=48, parent=root).scale = (1.0, 1.3, 1)
    gb.torus(bpy, 0.2, 0.026, (0, -0.16, 0.19), mat, scale=(1.0, 1.3, 1), parent=root)
    gb.ball(bpy, 0.09, (0, 0.3, 0.27), pompom, parent=root)
    root.location = at
    root.rotation_euler = (0, 0, angle)
    return root


def subject_chaussons(bpy):
    mat = felt(bpy, (0.11, 0.01, 0.016))
    pompom = felt(bpy, (0.2, 0.025, 0.03))
    sole = gb.plain(bpy, "Semelle", (0.05, 0.035, 0.025), rough=0.7)
    inside = gb.plain(bpy, "Doublure", (0.02, 0.012, 0.01), rough=0.95)
    # Les bouts tournés vers nous, de trois quarts.
    slipper(bpy, (-0.36, 0.08, 0), math.radians(160), mat, sole, inside, pompom)
    slipper(bpy, (0.38, -0.08, 0), math.radians(205), mat, sole, inside, pompom)
    camera(bpy, (0.5, -2.8, 1.9), (0.0, 0.0, 0.14), lens=55, fstop=5.6)


def subject_sels(bpy):
    amber = gb.plain(bpy, "VerreBrun", (0.09, 0.03, 0.006), rough=0.04)
    bsdf = amber.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Coat Weight"].default_value = 1.0
    bsdf.inputs["Specular IOR Level"].default_value = 0.8
    frosted = gb.plain(bpy, "Emeri", (0.5, 0.42, 0.32), rough=0.55)
    paper = gb.plain(bpy, "Etiquette", (0.62, 0.56, 0.42), rough=0.8)
    red = gb.plain(bpy, "Filet", (0.42, 0.04, 0.03), rough=0.6)
    crystal = gb.plain(bpy, "Cristal", (0.85, 0.86, 0.84), rough=0.25)
    crystal.node_tree.nodes["Principled BSDF"].inputs["Transmission Weight"].default_value = 0.4
    gb.cyl(bpy, 0.3, 0.7, (0, 0.1, 0.35), amber, verts=64, bevel=0.04)
    gb.ball(bpy, 0.3, (0, 0.1, 0.7), amber, scale=(1, 1, 0.42))
    gb.cyl(bpy, 0.11, 0.16, (0, 0.1, 0.86), amber, verts=48, bevel=0.01)
    gb.torus(bpy, 0.12, 0.03, (0, 0.1, 0.93), amber)
    gb.cyl(bpy, 0.09, 0.12, (0, 0.1, 0.98), frosted, verts=48, bevel=0.01)
    gb.ball(bpy, 0.15, (0, 0.1, 1.08), frosted, scale=(1, 1, 0.55))
    gb.cyl(bpy, 0.303, 0.34, (0, 0.1, 0.36), paper, verts=64)
    for z in (0.22, 0.5):
        gb.cyl(bpy, 0.305, 0.03, (0, 0.1, z), red, verts=64)
    # Cristaux renversés devant le flacon.
    rng = np.random.default_rng(3)
    for _ in range(40):
        x, y = rng.normal(0.55, 0.16), rng.normal(-0.3, 0.12)
        size = rng.uniform(0.02, 0.05)
        rot = tuple(rng.uniform(0, math.pi, 3))
        gb.box(bpy, (size, size, size), (x, y, size / 2), crystal, rot=rot, bevel=0.003)
    camera(bpy, (0.9, -3.0, 1.6), (0.12, 0.0, 0.52), lens=55, fstop=4.5)


def subject_fusible(bpy):
    porcelain = gb.plain(bpy, "Porcelaine", (0.8, 0.78, 0.72), rough=0.12)
    porcelain.node_tree.nodes["Principled BSDF"].inputs["Coat Weight"].default_value = 0.8
    brass = gb.metal(bpy, "Laiton", BRASS, rough=0.25, patina=0.7, reach=0.03)
    copper = gb.metal(bpy, "Cuivre", COPPER, rough=0.3, patina=0.4, reach=0.02)
    wood = gb.plain(bpy, "Bobine", (0.3, 0.17, 0.08), rough=0.6)
    turn = (0, 0, math.radians(-14))
    gb.box(bpy, (1.15, 0.42, 0.3), (-0.2, 0.1, 0.15), porcelain, rot=turn, bevel=0.06)
    gb.box(bpy, (0.6, 0.22, 0.1), (-0.2, 0.1, 0.33), porcelain, rot=turn, bevel=0.04)
    c, sn = math.cos(turn[2]), math.sin(turn[2])
    for side in (-1, 1):
        dx = side * 0.66
        gb.box(bpy, (0.26, 0.2, 0.035), (-0.2 + dx * c, 0.1 + dx * sn, 0.12), brass, rot=turn, bevel=0.008)
        dx = side * 0.42
        x, y = -0.2 + dx * c, 0.1 + dx * sn
        gb.cyl(bpy, 0.06, 0.05, (x, y, 0.32), brass, verts=32, bevel=0.01)
        gb.box(bpy, (0.1, 0.014, 0.02), (x, y, 0.35), gb.plain(bpy, "Fente", (0.02, 0.02, 0.02)), rot=turn, bevel=0)
    # Fil de plomb tendu entre les deux vis, sur le dessus.
    gb.cyl(bpy, 0.008, 0.84, (-0.2, 0.1, 0.39), copper, rot=(0, math.radians(90), turn[2]), verts=8)
    # Bobine de fil de cuivre.
    for z in (0.03, 0.31):
        gb.cyl(bpy, 0.2, 0.05, (0.75, -0.25, z), wood, verts=48, bevel=0.01)
    gb.cyl(bpy, 0.16, 0.24, (0.75, -0.25, 0.17), copper, verts=64)
    for k in range(12):
        gb.torus(bpy, 0.163, 0.01, (0.75, -0.25, 0.065 + k * 0.019), copper)
    camera(bpy, (0.4, -2.9, 2.0), (0.02, -0.02, 0.18), lens=52, fstop=5.6)


def plan_texture(path):
    """Plan de l'internat dessiné à l'encre sur papier jauni : pièces, couloirs, escaliers,
    une croix rouge et une petite clé ; plis et taches. Inventé, sans texte."""
    from PIL import Image, ImageDraw, ImageFilter

    w, h = 1400, 1000
    rng = np.random.default_rng(11)
    base = np.ones((h, w, 3)) * np.array([0.86, 0.79, 0.62])
    base *= 1 - 0.08 * rng.random((h, w, 1))
    yy, xx = np.mgrid[0:h, 0:w]
    stain = np.exp(-(((xx - 1050) / 260) ** 2 + ((yy - 760) / 180) ** 2))
    base *= 1 - 0.12 * stain[..., None]
    edge = np.minimum(np.minimum(xx, w - xx), np.minimum(yy, h - yy)) / 120
    base *= (0.75 + 0.25 * np.clip(edge, 0, 1))[..., None]
    img = Image.fromarray((np.clip(base, 0, 1) * 255).astype(np.uint8))
    d = ImageDraw.Draw(img)
    ink = (52, 44, 40)
    wall = 7
    # Aile principale, deux ailes, couloir central.
    d.rectangle((120, 160, 1280, 470), outline=ink, width=wall)
    d.rectangle((120, 470, 420, 880), outline=ink, width=wall)
    d.rectangle((980, 470, 1280, 880), outline=ink, width=wall)
    d.line((120, 300, 1280, 300), fill=ink, width=4)
    d.line((120, 340, 1280, 340), fill=ink, width=4)
    for x in (330, 560, 760, 980, 1130):
        d.line((x, 160, x, 300), fill=ink, width=4)
        d.line((x + 40, 340, x + 40, 470), fill=ink, width=4)
    for y in (600, 740):
        d.line((120, y, 420, y), fill=ink, width=4)
        d.line((980, y, 1280, y), fill=ink, width=4)
    # Portes (traits blancs) et escaliers (hachures).
    for x in (380, 610, 820, 1040):
        d.line((x, 300, x + 40, 300), fill=(220, 202, 160), width=6)
    for k in range(9):
        d.line((640 + k * 14, 360, 640 + k * 14, 450), fill=ink, width=3)
    # Croix rouge, cercle autour d'une pièce, petite clé.
    red = (150, 28, 22)
    d.line((1080, 640, 1180, 720), fill=red, width=12)
    d.line((1180, 640, 1080, 720), fill=red, width=12)
    d.ellipse((180, 620, 360, 730), outline=red, width=6)
    d.ellipse((520, 190, 560, 230), outline=ink, width=5)
    d.line((560, 210, 640, 210), fill=ink, width=5)
    d.line((620, 210, 620, 235), fill=ink, width=5)
    d.line((640, 210, 640, 230), fill=ink, width=5)
    # Pointillés du chemin jusqu'à la croix.
    for k in range(18):
        x = 300 + k * 45
        d.line((x, 320, x + 22, 320), fill=red, width=5)
    for k in range(7):
        d.line((1130, 340 + k * 42, 1130, 362 + k * 42), fill=red, width=5)
    img = img.filter(ImageFilter.GaussianBlur(0.8))
    img.save(path)


def subject_plan(bpy):
    import tempfile

    tex = os.path.join(tempfile.gettempdir(), "moui_plan_internat.png")
    plan_texture(tex)
    mat, n, ln, bsdf = gb.node_mat(bpy, "Papier")
    image = n.new("ShaderNodeTexImage")
    image.image = bpy.data.images.load(tex)
    ln.new(image.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.85
    noise = n.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 40.0
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.05
    ln.new(noise.outputs["Fac"], bump.inputs["Height"])
    ln.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    # Feuille 1,4 × 1 pliée en deux : la moitié droite se relève un peu le long du pli.
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=24, y_subdivisions=8, size=1, location=(0, 0, 0))
    sheet = bpy.context.active_object
    for v in sheet.data.vertices:
        x, y = v.co.x * 2.1, v.co.y * 1.5
        lift = 0.0
        if x > 0:
            a = math.radians(16)
            x, lift = x * math.cos(a), x * math.sin(a)
        lift += 0.012 * (1 + math.sin(v.co.y * 9)) / 2 * (abs(v.co.x) * 2)  # gondole, jamais sous le bois
        v.co = (x, y, 0.006 + lift)
    gb.finish_obj(bpy, sheet, mat, smooth=True)
    sheet.rotation_euler = (0, 0, math.radians(-8))
    # Crayon de bois vert, taillé.
    green = gb.plain(bpy, "CrayonVert", (0.03, 0.12, 0.05), rough=0.35)
    wood = gb.plain(bpy, "BoisClair", (0.62, 0.45, 0.28), rough=0.7)
    lead = gb.plain(bpy, "Mine", (0.04, 0.04, 0.045), rough=0.3, metallic=0.4)
    rot = (0, math.radians(90), math.radians(28))
    c, sn = math.cos(rot[2]), math.sin(rot[2])
    x0, y0 = -0.2, -0.95
    gb.cyl(bpy, 0.035, 1.1, (x0, y0, 0.035), green, rot=rot, verts=6)
    tip = 0.55 + 0.06
    gb.cone(bpy, 0.035, 0.012, 0.12, (x0 + tip * c, y0 + tip * sn, 0.035), wood, rot=rot, verts=6)
    tip += 0.08
    gb.cone(bpy, 0.012, 0.0, 0.04, (x0 + tip * c, y0 + tip * sn, 0.035), lead, rot=rot, verts=6)
    camera(bpy, (0.2, -2.8, 3.0), (0.0, -0.15, 0.05), lens=42, fstop=5.6)


SUBJECTS = {
    "PassePartout": subject_passepartout,
    "Trousseau": subject_trousseau,
    "Piles": subject_piles,
    "Reveil": subject_reveil,
    "Medaille": subject_medaille,
    "Chaussons": subject_chaussons,
    "Sels": subject_sels,
    "Fusible": subject_fusible,
    "Plan": subject_plan,
}


def finish(src, out):
    """Vignettage et grain léger, puis 512 px."""
    from PIL import Image

    img = np.asarray(Image.open(src).convert("RGB")).astype(np.float32) / 255.0
    h, w, _ = img.shape
    yy, xx = np.mgrid[0:h, 0:w]
    d = np.sqrt(((xx - w / 2) / (w / 2)) ** 2 + ((yy - h / 2) / (h / 2)) ** 2)
    img *= (1.0 - 0.45 * np.clip(d - 0.55, 0, 1) ** 1.5)[..., None]
    rng = np.random.default_rng(7)
    img += rng.normal(0, 0.012, img.shape)
    img = np.clip(img, 0, 1)
    Image.fromarray((img * 255).astype(np.uint8)).resize((SIZE, SIZE), Image.LANCZOS).save(out, optimize=True)


def render(bpy, key_name, out, res, samples):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    desk(bpy)
    SUBJECTS[key_name](bpy)
    lights(bpy, (0, 0, 0.3))
    render_settings(bpy, res, samples)
    tmp = os.path.join(os.path.dirname(out), "." + key_name + ".rendu.png")
    bpy.context.scene.render.filepath = tmp
    bpy.ops.render.render(write_still=True)
    finish(tmp, out)
    os.remove(tmp)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", default=os.path.join(ROOT, "assets", "boutique"))
    parser.add_argument("--seulement", default="")
    parser.add_argument("--brouillon", action="store_true")
    args = parser.parse_args()
    import bpy

    os.makedirs(args.out, exist_ok=True)
    keys = [k for k in KEYS if not args.seulement or k in args.seulement.split(",")]
    res, samples = (384, 16) if args.brouillon else (768, 96)
    for k in keys:
        path = os.path.abspath(os.path.join(args.out, k + ".png"))
        render(bpy, k, path, res, samples)
        print(path, flush=True)


if __name__ == "__main__":
    sys.exit(main())
