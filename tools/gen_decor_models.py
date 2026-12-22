"""
Modèles 3D libres du décor (Blender en module Python) : télécharge les originaux, les prépare
pour Roblox et écrit assets/models/decor/<Clé>.fbx, <Clé>.json (fiche) et leurs textures dans
assets/textures/decor/ (couleur, relief, rugosité, métal : tools/atelier.py).

Originaux, licences CC0 ou CC-BY 4.0 (voir CREDITS.md) :
  - dépôt KhronosGroup/glTF-Sample-Assets (fichiers .glb), version figée par COMMIT ;
  - Poly Haven (« polyhaven:<nom> », CC0), par tools/polyhaven.py.

Préparation : un seul objet par modèle, triangles réduits, devant vers -Z de Roblox, taille en
studs de MODELS. Un modèle d'une seule matière garde son dépliage et ses images ; un modèle de
plusieurs matières est recuit dans une seule image (Cycles).

  python3 tools/gen_decor_models.py                 tous les modèles
  python3 tools/gen_decor_models.py --only Crane    seulement ces clés
  python3 tools/gen_decor_models.py --apercu dossier   dessine aussi chaque modèle (relu du FBX)
"""

import argparse
import math
import os
import sys
import urllib.request

import bpy  # (à charger avant bmesh et mathutils)
import bmesh  # noqa: I001
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import atelier  # noqa: E402
import polyhaven  # noqa: E402
from gen_meubles import preview  # noqa: E402

CACHE = os.path.join(os.path.expanduser("~"), ".cache", "moui-decor")
COMMIT = "6927e3f720516e33929f0361d564a2c075f4b3d2"
URL = (
    "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/"
    + COMMIT
    + "/Models/{0}/glTF-Binary/{0}.glb"
)

# clé -> source et réglages :
#   taille  (l, h, p) en studs ; un nombre seul = hauteur, proportions gardées
#   tris    triangles au plus ; tex : taille des images (1024 par défaut)
#   tour    quarts de tour autour de la verticale (2 = le devant du glTF, +Z, regarde -Z)
#   jette   matières retirées (morceaux de nom ; par défaut les vitres)
#   drop    objets retirés (morceaux de nom) ; garde : seulement ces objets
#   teinte  {morceau du nom d'une matière : couleur moyenne visée (0-255)}, motif gardé
#   fois    multiplie la couleur ; releve : puissance (moins de 1 éclaircit les noirs)
#   terne   mélange vers un brun poussiéreux (0 à 1) ; rugueux : ajouté à la rugosité
#   centre  position du milieu du dessous dans le repère du meuble
MODELS = {
    "Crane": {
        "source": "ScatteringSkull",
        "taille": 0.8,
        "tris": 5000,
        "tex": 512,
        "terne": 0.3,
        "teinte": {"": (206, 190, 156)},
    },
    "Canape": {
        "source": "SheenWoodLeatherSofa",
        "taille": 3.1,
        "tris": 15000,
        "terne": 0.35,
        "rugueux": 0.25,
        "drop": ("Fringe",),
    },
    "FauteuilDamas": {
        "source": "ChairDamaskPurplegold",
        "taille": 2.9,
        "tris": 9000,
        "terne": 0.25,
        "drop": ("label",),
        "teinte": {"fabric": (92, 34, 36)},
    },
    "ChaiseBois": {
        "source": "polyhaven:painted_wooden_chair_01",
        "taille": 3.6,
        "tris": 2500,
        "teinte": {"": (104, 70, 44)},
    },
    "TableDeChevet": {
        "source": "polyhaven:painted_wooden_nightstand",
        "taille": 2.2,
        "tris": 2500,
        "terne": 0.15,
    },
    "ChevetSculpte": {
        "source": "polyhaven:ClassicNightstand_01",
        "taille": 2.2,
        "tris": 3500,
        "releve": 0.72,
    },
    "FauteuilRoulant": {"source": "polyhaven:wheelchair_01", "taille": 3.7, "tris": 12000, "terne": 0.25},
    "GrandLit": {"source": "polyhaven:GothicBed_01", "taille": 5.4, "tris": 12000, "releve": 0.78},
    "Comtoise": {
        "source": "polyhaven:vintage_grandfather_clock_01",
        "taille": 9.0,
        "tris": 5000,
        "releve": 0.88,
    },
    "Buste": {"source": "polyhaven:marble_bust_01", "taille": 1.9, "tris": 7000, "terne": 0.25},
    # Dortoirs.
    "LitFer": {"source": "polyhaven:old_bed_frame", "taille": (3.7, 3.5, 7.25), "tris": 9000},
    "Placard": {
        "source": "polyhaven:GothicCabinet_01",
        "taille": (5.5, 8.7, 2.9),
        "tris": 12000,
        "releve": 0.72,
        "centre": (0, 0, 0.1),
    },
    "Malle": {"source": "polyhaven:treasure_chest", "taille": (3.8, 2.3, 2.4), "tris": 9000, "terne": 0.2},
    "Valises": {"source": "polyhaven:vintage_suitcase", "taille": 1.7, "tris": 7000, "terne": 0.2},
    "Caisson": {"source": "polyhaven:wooden_crate_01", "taille": 1.25, "tris": 4000, "tex": 512},
    "Tabouret": {"source": "polyhaven:wooden_stool_01", "taille": 1.6, "tris": 4000, "tex": 512},
    "TabouretBas": {"source": "polyhaven:wooden_stool_02", "taille": 1.1, "tris": 4000, "tex": 512},
    # Réserves, cave, cuisine.
    "Tonneau": {"source": "polyhaven:wine_barrel_01", "taille": 2.7, "tris": 5000},
    "Carton": {"source": "polyhaven:cardboard_box_01", "taille": 1.5, "tris": 4000, "tex": 512, "terne": 0.2},
    "SeauBois": {"source": "polyhaven:wooden_bucket_01", "taille": 1.55, "tris": 4000, "tex": 512},
    "Baquet": {"source": "polyhaven:wooden_bucket_02", "taille": 1.1, "tris": 4000, "tex": 512},
    "Balai": {"source": "polyhaven:wooden_broom", "taille": 4.8, "tris": 6000, "tex": 512, "terne": 0.2},
    "Panier": {"source": "polyhaven:wicker_basket_01", "taille": 0.8, "tris": 9000, "tex": 512},
    "Bouteilles": {
        "source": "polyhaven:wine_bottles_01",
        "taille": 1.05,
        "tris": 6000,
        "tex": 512,
        "terne": 0.2,
        "jette": ("wine_red", "wine_clear", "wine_light"),
        "teinte": {
            "glass_orange": (58, 34, 14),
            "glass_yellow": (62, 60, 26),
            "glass_clear": (66, 78, 70),
            "glass_green": (26, 46, 26),
        },
    },
    "Arrosoir": {"source": "polyhaven:watering_can_metal_01", "taille": 0.9, "tris": 5000, "tex": 512},
    "Hache": {"source": "polyhaven:wooden_axe", "taille": 2.6, "tris": 3000, "tex": 512},
    "Echelle": {"source": "polyhaven:wooden_ladder", "taille": 4.6, "tris": 5000, "tex": 512},
    "Casserole": {"source": "polyhaven:brass_pot_01", "taille": 0.95, "tris": 5000, "tex": 512, "terne": 0.2},
    "Poele": {"source": "polyhaven:brass_pan_01", "taille": 0.4, "tris": 4000, "tex": 512, "terne": 0.2},
    "Broc": {"source": "polyhaven:metal_jug", "taille": 1.2, "tris": 5000, "tex": 512},
    "Bouilloire": {"source": "polyhaven:vintage_electric_kettle", "taille": 1.0, "tris": 6000, "tex": 512},
    "Conserves": {"source": "polyhaven:russian_food_cans_01", "taille": 0.55, "tris": 6000, "tex": 512},
    "Rat": {"source": "polyhaven:street_rat", "taille": 0.36, "tris": 5000, "tex": 512},
    "PoeleFonte": {"source": "polyhaven:barrel_stove", "taille": 4.0, "tris": 9000},
    # Bureaux, chapelle, salons.
    "CadrePortrait": {
        "source": "polyhaven:fancy_picture_frame_02",
        "taille": (2.9, 3.6, 0.3),
        "tris": 6000,
        "terne": 0.2,
    },
    "Miroir": {"source": "polyhaven:ornate_mirror_01", "taille": 3.6, "tris": 9000, "terne": 0.2},
    "LampePetrole": {
        "source": "polyhaven:vintage_oil_lamp",
        "taille": 2.2,
        "tris": 5000,
        "tex": 512,
        "terne": 0.2,
    },
    "Radio": {"source": "polyhaven:vintage_radio_transceiver", "taille": 1.4, "tris": 12000},
    "Microscope": {"source": "polyhaven:vintage_microscope", "taille": 1.25, "tris": 8000, "tex": 512},
    "Bequilles": {"source": "polyhaven:vintage_crutches_01", "taille": 4.6, "tris": 6000, "tex": 512},
    "Reveil": {"source": "polyhaven:alarm_clock_01", "taille": 0.8, "tris": 6000, "tex": 512},
    "Bougeoir": {"source": "polyhaven:wooden_candlestick", "taille": 0.75, "tris": 5000, "tex": 512},
    "Chandeliers": {"source": "polyhaven:brass_candleholders", "taille": 1.0, "tris": 9000, "tex": 512},
    "Calices": {"source": "polyhaven:brass_goblets", "taille": 0.7, "tris": 8000, "tex": 512},
    "Statue": {"source": "polyhaven:gothic_statue", "taille": 5.2, "tris": 14000, "terne": 0.3},
    "Commode": {"source": "polyhaven:GothicCommode_01", "taille": 3.2, "tris": 9000, "releve": 0.72},
    "Vaisselier": {
        "source": "polyhaven:vintage_cabinet_01",
        "taille": 7.4,
        "tris": 15000,
        "releve": 0.55,
        "teinte": {"": (78, 52, 34)},
        "rugueux": 0.15,
    },
    "TableBasse": {"source": "polyhaven:gothic_coffee_table", "taille": 1.6, "tris": 7000, "releve": 0.75},
    "ChaiseBascule": {"source": "polyhaven:Rockingchair_01", "taille": 3.6, "tris": 8000, "terne": 0.15},
    "Rouet": {"source": "polyhaven:spinning_wheel_01", "taille": 3.8, "tris": 14000},
    "Pendulette": {
        "source": "polyhaven:mantel_clock_01",
        "taille": 1.4,
        "tris": 7000,
        "tex": 512,
        "releve": 0.85,
    },
    "Cheval": {"source": "polyhaven:horse_head", "taille": 1.5, "tris": 5000, "tex": 512, "terne": 0.3},
    "Lustre": {"source": "polyhaven:lantern_chandelier_01", "taille": 3.4, "tris": 14000, "terne": 0.15},
    "Lanterne": {"source": "polyhaven:wooden_lantern_01", "taille": 1.7, "tris": 7000, "tex": 512},
    # Dehors.
    "Reverbere": {"source": "polyhaven:street_lamp_01", "taille": 12.4, "tris": 12000},
    "Portail": {"source": "polyhaven:large_iron_gate", "taille": 11.0, "tris": 18000},
}


KHRONOS = {
    "ScatteringSkull": 'Basé sur "ScatteringSkull" de Vladimir Petkovic (Khronos glTF Sample Assets), CC0',
    "SheenWoodLeatherSofa": 'Basé sur "SheenWoodLeatherSofa" d\'Eric Chadwick (Khronos glTF Sample Assets), CC-BY-4.0',
    "ChairDamaskPurplegold": 'Basé sur "ChairDamaskPurplegold" d\'Eric Chadwick (Khronos glTF Sample Assets), CC-BY-4.0',
}


def download(name):
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, name + ".glb")
    if not os.path.exists(path):
        print("téléchargement de", name)
        urllib.request.urlretrieve(URL.format(name), path)
    return path


def freeze(options):
    """Importe la scène : un seul objet, transformations et modificateurs appliqués."""
    source = options["source"]
    path = (
        polyhaven.model(source.removeprefix("polyhaven:"))
        if source.startswith("polyhaven:")
        else download(source)
    )
    bpy.ops.import_scene.gltf(filepath=path)
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    kept, frozen = [], []
    for o in bpy.context.scene.objects:
        if o.type != "MESH" or o.hide_render or any(d in o.name for d in options.get("drop", ())):
            continue
        if options.get("garde") and not any(d in o.name for d in options["garde"]):
            continue
        kept.append(o)
    for o in kept:
        me = bpy.data.meshes.new_from_object(
            o.evaluated_get(graph), preserve_all_data_layers=True, depsgraph=graph
        )
        me.transform(o.matrix_world)
        if o.matrix_world.determinant() < 0:
            me.flip_normals()
        while len(me.uv_layers) > 1:
            me.uv_layers.remove(me.uv_layers[-1])
        if me.uv_layers:
            me.uv_layers[0].name = "UVMap"
        for name in [c.name for c in me.color_attributes]:
            me.color_attributes.remove(me.color_attributes[name])
        frozen.append(bpy.data.objects.new(o.name + "_fige", me))
    for o in list(bpy.data.objects):
        if o not in frozen:
            bpy.data.objects.remove(o, do_unlink=True)
    for o in frozen:
        bpy.context.scene.collection.objects.link(o)
        o.select_set(True)
    bpy.context.view_layer.objects.active = frozen[0]
    if len(frozen) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    # Vitres : une fois cuites elles seraient opaques, on voit le cadran ou la flamme sans elles.
    trash = options.get("jette", ("glass", "Glass"))
    out = [i for i, m in enumerate(obj.data.materials) if m and any(t in m.name for t in trash)]
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    if out:
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in out], context="FACES")
    # Sommets dédoublés à l'export glTF : on les recolle (sinon chaque triangle est à part).
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bm.to_mesh(obj.data)
    bm.free()
    used = sorted({p.material_index for p in obj.data.polygons})
    materials = [obj.data.materials[i] for i in used]
    # Une seule matière par nom d'image : on ne garde que celles qui servent.
    return obj, [m for m in dict.fromkeys(materials) if m]


def fit(obj, options):
    """Oriente (devant vers -Z de Roblox), met à la taille en studs, pose au sol."""
    quarter = options.get("tour", 2)
    obj.data.transform(Matrix.Rotation(math.pi / 2 * quarter, 4, "Z"))
    lo, hi = atelier.bounds([obj])
    size, want = hi - lo, options["taille"]
    if isinstance(want, (int, float)):
        want = [v * want / size.y for v in size]
    scale = [w / max(s, 1e-6) for w, s in zip(want, size, strict=True)]
    # Repère du meuble (x, y, z) = Blender (x, z, -y).
    obj.data.transform(Matrix.Diagonal((scale[0], scale[2], scale[1], 1)))
    lo, hi = atelier.bounds([obj])
    middle = Vector(((lo.x + hi.x) / 2, lo.y, (lo.z + hi.z) / 2))
    offset = Vector(options.get("centre", (0, 0, 0))) - middle
    obj.data.transform(Matrix.Translation(atelier.AXES.to_3x3() @ offset))


def bsdf_of(mat):
    return next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)


def pixels(img, size=None):
    if size and max(img.size) > size:
        img = img.copy()
        k = size / max(img.size)
        img.scale(max(1, int(img.size[0] * k)), max(1, int(img.size[1] * k)))
    px = np.empty(img.size[0] * img.size[1] * img.channels, dtype=np.float32)
    img.pixels.foreach_get(px)
    px = px.reshape(img.size[1], img.size[0], img.channels)
    return np.repeat(px[:, :, :1], 3, 2) if img.channels < 3 else px[:, :, :3]


def source_image(socket):
    """(image, canal) qui alimente une entrée du BSDF, ou None."""
    channel, seen = None, 0
    while socket.is_linked and seen < 8:
        node = socket.links[0].from_node
        seen += 1
        if node.type == "TEX_IMAGE":
            return node.image, channel
        if node.type in ("SEPARATE_COLOR", "SEPRGB"):
            channel = list(node.outputs).index(socket.links[0].from_socket)
            socket = node.inputs[0]
        elif node.type == "NORMAL_MAP":
            socket = node.inputs["Color"]
        elif node.type in ("MIX", "MATH", "MIX_RGB"):
            linked = [i for i in node.inputs if i.is_linked]
            if not linked:
                return None
            socket = next((i for i in linked if i.links[0].from_node.type != "VERTEX_COLOR"), linked[0])
        else:
            return None
    return None


def grade(color, options, tint=None):
    """Couleur (sRGB, 0 à 1) teintée, éclaircie et ternie selon les réglages du modèle."""
    lum = color @ np.array([0.3, 0.59, 0.11], dtype=np.float32)
    if tint:
        rel = np.sqrt(lum / max(float(lum[lum > 0.01].mean()) if (lum > 0.01).any() else 1, 1e-3))
        color = np.clip(rel[..., None] * np.array(tint, dtype=np.float32) / 255, 0, 1)
        lum = color @ np.array([0.3, 0.59, 0.11], dtype=np.float32)
    if "releve" in options:
        color = np.clip(color, 0, 1) ** options["releve"]
    dull = options.get("terne", 0)
    if dull:
        lum = color @ np.array([0.3, 0.59, 0.11], dtype=np.float32)
        color = color * (1 - dull) + np.clip(lum[..., None] * np.array([1.1, 0.98, 0.82]), 0, 1) * dull
    return np.clip(color * options.get("fois", 1), 0, 1)


def tint_for(mat, options):
    return next(
        (c for part, c in options.get("teinte", {}).items() if part.lower() in mat.name.lower()), None
    )


def make_image(name, px, data=False):
    h, w = px.shape[:2]
    img = bpy.data.images.new(name, w, h, alpha=False)
    img.colorspace_settings.name = "Non-Color" if data else "sRGB"
    full = np.ones((h, w, 4), dtype=np.float32)
    full[:, :, :3] = px
    img.pixels.foreach_set(full.ravel())
    return img


def simple(obj, mat):
    """Vrai si la matière unique du modèle peut garder son dépliage et ses images."""
    if not mat.node_tree or not obj.data.uv_layers:
        return False
    bsdf = bsdf_of(mat)
    if not bsdf or not source_image(bsdf.inputs["Base Color"]):
        return False
    if any(n.type == "MAPPING" for n in mat.node_tree.nodes):
        return False
    uv = np.empty(len(obj.data.loops) * 2, dtype=np.float32)
    obj.data.uv_layers[0].data.foreach_get("uv", uv)
    return uv.min() > -0.01 and uv.max() < 1.01


def direct(mat, options, tex):
    """Images d'un modèle à une matière : reprises telles quelles (réduites, teintées)."""
    bsdf = bsdf_of(mat)
    out = {}
    color = pixels(source_image(bsdf.inputs["Base Color"])[0], tex)
    rough = source_image(bsdf.inputs["Roughness"])
    if rough:
        # Image « arm » de Poly Haven : le canal rouge est l'ombre des creux.
        px = pixels(rough[0], tex)
        if px.shape == color.shape and rough[1] == 1:
            color = color * (0.35 + 0.65 * np.clip(px[:, :, :1], 0, 1))
    out["couleur"] = make_image("couleur", grade(color, options, tint_for(mat, options)))
    normal = source_image(bsdf.inputs["Normal"])
    if normal:
        out["relief"] = make_image("relief", pixels(normal[0], tex), True)
    for name, slot in (("rugosite", "Roughness"), ("metal", "Metallic")):
        found = source_image(bsdf.inputs[slot])
        if found:
            px = pixels(found[0], tex // 2)
            px = np.repeat(px[:, :, found[1] if found[1] is not None else 0][..., None], 3, 2)
        elif name == "rugosite" or bsdf.inputs[slot].default_value > 0.01:
            px = np.full((8, 8, 3), bsdf.inputs[slot].default_value, dtype=np.float32)
        else:
            continue
        if name == "rugosite":
            px = np.clip(px + options.get("rugueux", 0), 0, 1)
        if name == "metal" and px.max() < 0.05:
            continue
        out[name] = make_image(name, px, True)
    return out


def constant(socket):
    """Couleur fixe (sRGB) qui multiplie la texture d'une entrée, blanc s'il n'y en a pas."""
    out = np.ones(3, dtype=np.float32)
    for _ in range(6):
        if not socket.is_linked:
            break
        node = socket.links[0].from_node
        if node.type not in ("MIX", "MIX_RGB"):
            break
        colors = [i for i in node.inputs if i.type == "RGBA" and i.enabled]
        for i in colors:
            if not i.is_linked:
                out *= np.clip(np.array(i.default_value[:3], dtype=np.float32), 0, 1) ** (1 / 2.2)
        linked = [i for i in colors if i.is_linked and i.links[0].from_node.type != "VERTEX_COLOR"]
        if not linked:
            break
        socket = linked[0]
    return out


def hook(mat, options):
    """Prépare une matière importée pour la cuisson de l'atelier (nœuds « couleur »...)."""
    tree = mat.node_tree
    new, link = tree.nodes.new, tree.links.new
    bsdf = bsdf_of(mat)
    if not bsdf:
        bsdf = new("ShaderNodeBsdfPrincipled")
    # Les images lisent l'ancien dépliage pendant qu'on cuit dans le nouveau.
    for node in list(tree.nodes):
        if node.type == "TEX_IMAGE" and not node.inputs["Vector"].is_linked:
            uv = new("ShaderNodeUVMap")
            uv.uv_map = "UVMap"
            link(uv.outputs[0], node.inputs["Vector"])
        elif node.type == "UVMAP":
            node.uv_map = "UVMap"
        elif node.type == "NORMAL_MAP":
            node.uv_map = "UVMap"
    done = set()
    tint = tint_for(mat, options)
    found = source_image(bsdf.inputs["Base Color"])
    if found and found[0].name not in done:
        done.add(found[0].name)
        px = grade(pixels(found[0], 2048), options, tint)
        # Reliée directement : l'import la multiplie par une couleur de sommets qu'on a retirée.
        node, uv = new("ShaderNodeTexImage"), new("ShaderNodeUVMap")
        node.image = make_image(found[0].name + "_teinte", px * constant(bsdf.inputs["Base Color"]))
        uv.uv_map = "UVMap"
        link(uv.outputs[0], node.inputs["Vector"])
        link(node.outputs[0], bsdf.inputs["Base Color"])
    elif not bsdf.inputs["Base Color"].is_linked:
        c = np.array(bsdf.inputs["Base Color"].default_value[:3], dtype=np.float32)
        srgb = np.where(c <= 0.0031308, c * 12.92, 1.055 * np.maximum(c, 1e-6) ** (1 / 2.4) - 0.055)
        srgb = np.array(tint, dtype=np.float32) / 255 if tint else grade(srgb[None], options)[0]
        bsdf.inputs["Base Color"].default_value = (*atelier.linear([v * 255 for v in srgb]), 1)
    for name, slot in (("couleur", "Base Color"), ("rugosite", "Roughness"), ("metal", "Metallic")):
        reroute = new("NodeReroute")
        reroute.name = name
        socket = bsdf.inputs[slot]
        if socket.is_linked:
            link(socket.links[0].from_socket, reroute.inputs[0])
        elif slot == "Base Color":
            rgb = new("ShaderNodeRGB")
            rgb.outputs[0].default_value = socket.default_value
            link(rgb.outputs[0], reroute.inputs[0])
        else:
            value = new("ShaderNodeValue")
            value.outputs[0].default_value = socket.default_value
            link(value.outputs[0], reroute.inputs[0])
    for slot in ("Alpha", "Transmission Weight", "Sheen Weight", "Coat Weight", "Subsurface Weight"):
        if slot in bsdf.inputs:
            for ln in list(bsdf.inputs[slot].links):
                tree.links.remove(ln)
            bsdf.inputs[slot].default_value = 1 if slot == "Alpha" else 0
    emission, target = new("ShaderNodeEmission"), new("ShaderNodeTexImage")
    output = next((n for n in tree.nodes if n.type == "OUTPUT_MATERIAL"), None) or new(
        "ShaderNodeOutputMaterial"
    )
    emission.name, target.name, bsdf.name, output.name = "Emission", "Cible", "Bsdf", "Sortie"


class Oven(atelier.Atelier):
    """L'atelier sans matières à lui : il ne sert ici qu'à déplier et à cuire."""

    def _metal(self, mat):
        bsdf = mat.node_tree.nodes["Bsdf"].inputs["Metallic"]
        return bsdf.is_linked or bsdf.default_value > 0.01


def prepare(key, options):
    tex = options.get("tex", 1024)
    oven = Oven(key, tex=tex)
    obj, mats = freeze(options)
    fit(obj, options)
    obj.data.calc_loop_triangles()
    count = len(obj.data.loop_triangles)
    if count > options["tris"]:
        mod = obj.modifiers.new("Moins", "DECIMATE")
        mod.ratio = options["tris"] / count
        oven._apply(obj)
        obj.data.calc_loop_triangles()
        count = len(obj.data.loop_triangles)
    if len(mats) == 1 and simple(obj, mats[0]):
        images, way = direct(mats[0], options, tex), "images d'origine"
    else:
        for m in mats:
            hook(m, options)
        for i, m in enumerate(obj.data.materials):
            if m not in mats:
                obj.data.materials[i] = mats[0]
        atlas = obj.data.uv_layers.new(name="Atlas")
        obj.data.uv_layers.active = atlas
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.003, area_weight=0.6)
        bpy.ops.object.mode_set(mode="OBJECT")
        images, way = oven.bake(obj, 4), f"{len(mats)} matières recuites"
        obj.data.uv_layers.remove(obj.data.uv_layers["UVMap"])
    name = f"{key}_1"
    obj.name = obj.data.name = name
    paths = atelier.save_maps(name, images)
    atelier.flat_material(obj, name, images["couleur"])
    lo, hi = atelier.bounds([obj])
    count = atelier.export(key, [obj], lo, hi)
    source = options["source"]
    credit = KHRONOS.get(source) or f'Basé sur "{source.removeprefix("polyhaven:")}" (Poly Haven), CC0'
    atelier.write_sheet(key, lo, hi, {name: paths}, count, credit)
    print(f"{key} : {count} triangles, {[round(v, 2) for v in hi - lo]}, {way}", flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--apercu")
    ap.add_argument("--dessin", action="store_true", help="redessiner sans refabriquer")
    args = ap.parse_args()
    for key in args.only or list(MODELS):
        if not args.dessin:
            prepare(key, MODELS[key])
        if args.apercu:
            preview(key, args.apercu)


if __name__ == "__main__":
    main()
