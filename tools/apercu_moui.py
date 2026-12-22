"""
Aperçus de Moui Barley (Blender) : modèle du jeu (assets/models/MouiBarley.fbx et ses textures) dans
les poses calculées par le jeu.

  lune run dev/tests/mouipose.test.luau /tmp/poses.json
  python3 tools/apercu_moui.py /tmp/poses.json /tmp/apercu.png [--poses cri,course] [--suite marche]
                               [--vue face|profil|tq|tete|joueur] [--nuit] [--taille 360x480]

Une image par pose, côte à côte. --nuit : à la lampe torche, dans le noir, comme un joueur.
"""

import argparse
import json
import math
import os

import bpy  # isort: skip (avant mathutils)
import atelier
from mathutils import Matrix, Quaternion, Vector
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODELE = os.path.join(ROOT, "assets", "models", "MouiBarley.fbx")
FICHE = os.path.join(ROOT, "assets", "models", "MouiBarley.json")
# Repère de MouiPose (X vers sa droite, Y en haut, Z derrière) → Blender (il regarde vers -Y).
VERS_BLENDER = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))

VUES = {  # caméra, cible, focale
    "face": ((-2, -19, 4.8), (0, -0.3, 4.2), 62),
    "tq": ((-11, -15, 4.6), (0, -0.4, 4.1), 60),
    "profil": ((-19, 0, 4.6), (0, -0.4, 4.1), 60),
    "dos": ((9, 15, 6), (0, 0, 4.1), 60),
    "tete": ((-2.2, -7, 7.0), (0, -1.1, 7.0), 95),
    "joue": ((-7, -2.5, 7.3), (0, -1.1, 7.0), 95),
    "joueur": ((0.5, -8, 4.5), (0, 0, 5.2), 30),
}


def charger(textures=True):
    """Modèle du jeu : (squelette, morceaux)."""
    avant = set(bpy.context.scene.objects)
    bpy.ops.import_scene.fbx(filepath=MODELE, use_anim=False)
    objets = [o for o in bpy.context.scene.objects if o not in avant]
    arm = next(o for o in objets if o.type == "ARMATURE")
    morceaux = [o for o in objets if o.type == "MESH"]
    if textures:
        with open(FICHE, encoding="utf-8") as f:
            surfaces = json.load(f)["surfaces"]
        for obj in morceaux:
            surface = surfaces.get(obj.name.split("_")[0].split(".")[0])
            if surface:
                obj.data.materials[0] = atelier.pbr_material("Jeu_" + obj.name, surface)
    return arm, morceaux


def rotation(r):
    """CFrame.Angles(rx, ry, rz) = Rx · Ry · Rz."""
    return Matrix.Rotation(r[0], 3, "X") @ Matrix.Rotation(r[1], 3, "Y") @ Matrix.Rotation(r[2], 3, "Z")


def poser(arm, pose):
    monde = arm.matrix_world.to_3x3()
    echelle = monde.col[0].length
    monde = monde.normalized()
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion, pb.location = Quaternion(), Vector()
        valeur = pose.get(pb.name)
        if not valeur:
            continue
        repos = monde @ pb.bone.matrix_local.to_3x3()
        tour = VERS_BLENDER @ rotation(valeur["r"]) @ VERS_BLENDER.transposed()
        pb.rotation_quaternion = (repos.inverted() @ tour @ repos).to_quaternion()
        if valeur.get("o"):
            pb.location = repos.inverted() @ (VERS_BLENDER @ Vector(valeur["o"])) / echelle
    bpy.context.view_layer.update()


def studio(nuit=False, samples=16):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.render.threads_mode = "FIXED"
    scene.render.threads = 4
    scene.view_settings.view_transform = "Standard" if nuit else "AgX"
    monde = bpy.data.worlds.new("Apercu")
    scene.world = monde
    monde.use_nodes = True
    fond = (0.006, 0.007, 0.01, 1) if nuit else (0.05, 0.055, 0.065, 1)
    next(n for n in monde.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = fond

    def lampe(genre, place, vers, force, couleur, taille):
        donnees = bpy.data.lights.new("Lampe", genre)
        donnees.energy, donnees.color = force, couleur
        if genre == "SPOT":
            donnees.spot_size, donnees.spot_blend, donnees.shadow_soft_size = math.radians(38), 0.8, 0.05
        else:
            donnees.size = taille
        obj = bpy.data.objects.new("Lampe", donnees)
        obj.location = place
        obj.rotation_euler = (Vector(vers) - Vector(place)).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(obj)

    if nuit:
        lampe("SPOT", (0.6, -9, 4.2), (0, 0, 5.4), 1500, (1, 0.93, 0.8), 0)
    else:
        lampe("AREA", (-7, -9, 12), (0, 0, 5), 1500, (1, 0.93, 0.85), 3)
        lampe("AREA", (9, 3, 9), (0, 0, 5), 1300, (0.7, 0.8, 1), 2)
        lampe("AREA", (4, -10, 2), (0, 0, 4), 150, (0.9, 0.9, 1), 5)
    bpy.ops.mesh.primitive_plane_add(size=80)
    sol = bpy.data.materials.new("Sol")
    sol.diffuse_color = (0.1, 0.1, 0.1, 1)
    sol.use_nodes = True
    bsdf = next(n for n in sol.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.08, 0.08, 0.085, 1)
    bpy.context.object.data.materials.append(sol)
    camera = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    camera.data.clip_start = 0.01
    scene.collection.objects.link(camera)
    scene.camera = camera


def photo(chemin, place, vers, focale, taille):
    scene = bpy.context.scene
    camera = scene.camera
    camera.location = place
    camera.rotation_euler = (Vector(vers) - Vector(place)).to_track_quat("-Z", "Y").to_euler()
    camera.data.lens = focale
    scene.render.resolution_x, scene.render.resolution_y = taille
    scene.render.filepath = chemin
    bpy.ops.render.render(write_still=True)
    image = Image.open(chemin).convert("RGB")
    os.remove(chemin)
    return image


def planche(images, sortie, colonnes=8):
    large, haut = images[0].size
    colonnes = min(colonnes, len(images))
    rangs = math.ceil(len(images) / colonnes)
    feuille = Image.new("RGB", (large * colonnes, haut * rangs))
    for k, image in enumerate(images):
        feuille.paste(image, (large * (k % colonnes), haut * (k // colonnes)))
    feuille.save(sortie)
    print(sortie)


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("poses")
    options.add_argument("sortie")
    options.add_argument("--poses", dest="noms", help="poses à montrer (toutes sinon)")
    options.add_argument("--suite", help="séquence à montrer (marche, course, porte)")
    options.add_argument("--vue", default="tq", help="une ou plusieurs vues, séparées par des virgules")
    options.add_argument("--nuit", action="store_true")
    options.add_argument("--taille", default="300x420")
    options.add_argument("--samples", type=int, default=8)
    o = options.parse_args()
    o.sortie = os.path.abspath(o.sortie)
    with open(o.poses, encoding="utf-8") as f:
        donnees = json.load(f)
    poses = donnees["sequences"][o.suite] if o.suite else list(donnees["poses"].values())
    if o.noms:
        poses = [donnees["poses"][n] for n in o.noms.split(",")]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    arm, _ = charger()
    studio(o.nuit, o.samples)
    taille = tuple(int(v) for v in o.taille.split("x"))
    images = []
    for vue in o.vue.split(","):
        for pose in poses:
            poser(arm, pose)
            images.append(photo(o.sortie + ".tmp.png", *VUES[vue], taille))
    planche(images, o.sortie, len(poses) if len(o.vue.split(",")) > 1 else 8)


if __name__ == "__main__":
    main()
