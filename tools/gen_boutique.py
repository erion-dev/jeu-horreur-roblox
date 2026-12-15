#!/usr/bin/env python3
"""Icônes des produits de la boutique (Config.Boutique) dans assets/boutique/<Clé>.png, 512 × 512.

Des objets de l'internat posés sur le vieux bureau de l'économe, rendus en 3D par Blender
(Cycles), à la lumière chaude d'une lampe de bureau, avec un liseré froid derrière :
  PassePartout  grande clé de fer forgé, anneau trilobé, panneton ouvragé
  Trousseau     anneau de fer et quatre clés (laiton, fer, cuivre, nickel)
  Piles         trois piles d'époque à étiquette bleu nuit et crème
  Reveil        réveil à deux cloches, boîtier laqué rouge comme celui du jeu, cadran à 3 h 07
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
KEYS = ("PassePartout", "Trousseau", "Piles", "Reveil")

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


SUBJECTS = {
    "PassePartout": subject_passepartout,
    "Trousseau": subject_trousseau,
    "Piles": subject_piles,
    "Reveil": subject_reveil,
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
