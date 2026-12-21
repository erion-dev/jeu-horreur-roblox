"""
Modèles 3D libres du décor (Blender en module Python) : télécharge les originaux, les
prépare pour Roblox et écrit assets/models/decor/<Clé>.fbx.

Originaux, licences CC0 ou CC-BY 4.0 (voir CREDITS.md) :
  - dépôt KhronosGroup/glTF-Sample-Assets (fichiers .glb), version figée par COMMIT ci-dessous ;
  - Poly Haven (« polyhaven:<nom> », CC0), importés par l'extension MCP for Blender
    (tools/blender_mcp.py) ; accès réseau à api.polyhaven.com et dl.polyhaven.org.

Préparation de chaque modèle :
  - objets maillés seulement, transformations appliquées ;
  - triangles réduits (Decimate) sous la limite de Roblox (Triangles par objet) ;
  - textures ramenées à 1024 px au plus (Roblox ne garde pas plus) ;
  - couleurs vieillies (Ternir : mélange vers un gris brun, pour l'internat abandonné) ;
  - texture de couleur branchée directement (répétitions du glTF reportées dans les UV) :
    le FBX ne garde que ce branchement ;
  - devant tourné vers -Z de Roblox, origine au milieu du dessous.

Utilisation (depuis la racine du dépôt) :
  python3 tools/gen_decor_models.py                 tous les modèles
  python3 tools/gen_decor_models.py --only Crane    seulement ces clés
  python3 tools/gen_decor_models.py --apercu dossier   rend aussi une image de chaque modèle

Hauteur en jeu (studs) : HAUTEURS de src/server/Services/ModelService.luau, d'après la
hauteur réelle × 3,2 studs par mètre (affichée à la fin).
"""

import argparse
import math
import os
import sys
import urllib.request

import bpy
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "models", "decor")
CACHE = os.path.join(os.path.expanduser("~"), ".cache", "moui-decor")
COMMIT = "6927e3f720516e33929f0361d564a2c075f4b3d2"
URL = "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/" + COMMIT + "/Models/{0}/glTF-Binary/{0}.glb"
STUDS_PER_METER = 3.2

# clé -> (modèle d'origine, triangles max par objet, ternir 0..1, objets retirés, teintes).
# Teintes : {morceau du nom d'un matériau : couleur moyenne visée} pour ses textures de couleur
# (le motif est gardé ; le FBX ne garde pas le « sheen » du glTF, qui colore le velours).
# Les modèles glTF regardent +Z (-Y dans Blender) : un demi-tour les fait regarder +Y de
# Blender, soit -Z dans le FBX et dans Roblox (devant d'un meuble du jeu).
MODELS = {
    "Crane": ("ScatteringSkull", 7000, 0.3, (), {"": (0.86, 0.80, 0.66)}),
    "Canape": ("SheenWoodLeatherSofa", 15000, 0.35, ("Fringe",), {}),  # franges : texture à trous
    "FauteuilDamas": ("ChairDamaskPurplegold", 6000, 0.25, ("label",), {"fabric": (0.30, 0.10, 0.13)}),
    "ChaiseBois": ("polyhaven:painted_wooden_chair_01", 2000, 0.0, (), {"": (0.36, 0.23, 0.14)}),
    "TableDeChevet": ("polyhaven:painted_wooden_nightstand", 2000, 0.15, (), {}),
    "ChevetSculpte": ("polyhaven:ClassicNightstand_01", 2500, 0.1, (), {}),
    "FauteuilRoulant": ("polyhaven:wheelchair_01", 9000, 0.25, (), {}),
    "GrandLit": ("polyhaven:GothicBed_01", 9000, 0.15, (), {}),
    "Comtoise": ("polyhaven:vintage_grandfather_clock_01", 3000, 0.15, (), {}),
    "Buste": ("polyhaven:marble_bust_01", 6000, 0.3, (), {}),
}

# Bois presque noirs éclaircis (puissance sur les couleurs sRGB, 1 = inchangé) : à la lampe
# torche, sans les reflets de Blender, ils ne se liraient plus.
RELEVER = {"ChevetSculpte": 0.68, "GrandLit": 0.75, "Comtoise": 0.85}


def import_polyhaven(asset):
    """Importe un modèle Poly Haven par l'extension MCP for Blender, puis fige chaque objet :
    modificateurs appliqués, parents retirés sans rien déplacer."""
    global BLENDER_MCP
    if BLENDER_MCP is None:
        from blender_mcp import BlenderMCP

        BLENDER_MCP = BlenderMCP()
    result = BLENDER_MCP.run("download_polyhaven_asset", asset_id=asset, asset_type="models", resolution="1k")
    print(f"{asset} : auteurs {result.get('authors')}, {len(result['imported_objects'])} objets")
    bpy.context.view_layer.update()
    graph = bpy.context.evaluated_depsgraph_get()
    baked = []
    for o in [o for o in bpy.context.scene.objects if o.type == "MESH" and not o.hide_render]:
        me = bpy.data.meshes.new_from_object(o.evaluated_get(graph), preserve_all_data_layers=True, depsgraph=graph)
        me.transform(o.matrix_world)
        if o.matrix_world.determinant() < 0:
            me.flip_normals()
        baked.append(bpy.data.objects.new(o.name + "_fige", me))
    for o in list(bpy.data.objects):
        if o not in baked:
            bpy.data.objects.remove(o, do_unlink=True)
    for o in baked:
        bpy.context.scene.collection.objects.link(o)


BLENDER_MCP = None


def download(name):
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, name + ".glb")
    if not os.path.exists(path):
        print("téléchargement de", name)
        urllib.request.urlretrieve(URL.format(name), path)
    return path


def triangles(obj):
    me = obj.data
    me.calc_loop_triangles()
    return len(me.loop_triangles)


def tarnish(mat, amount):
    """Mélange la couleur de base vers un gris brun (MixRGB) : tissus et bois défraîchis."""
    if not mat or not mat.use_nodes or amount <= 0:
        return
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = next((n for n in nodes if n.type == "BSDF_PRINCIPLED"), None)
    if not bsdf:
        return
    base = bsdf.inputs["Base Color"]
    dull = (0.20, 0.17, 0.14, 1.0)
    if base.is_linked:
        # Une texture : on éclaircit moins qu'on ne ternit, sans casser l'export (l'image
        # elle-même est modifiée, voir shrink_and_tarnish_images).
        return
    c = base.default_value
    base.default_value = tuple(c[i] * (1 - amount) + dull[i] * amount for i in range(3)) + (1.0,)


def shrink_and_tarnish_images(amount):
    """Textures à 1024 px au plus ; couleurs (sRGB) désaturées vers un brun poussiéreux."""
    import numpy as np

    dull = np.array([1.10, 0.98, 0.82])
    for img in bpy.data.images:
        if img.size[0] == 0:
            continue
        w, h = img.size
        if max(w, h) > 1024:
            k = 1024 / max(w, h)
            img.scale(max(1, int(w * k)), max(1, int(h * k)))
        name = img.name.lower()
        is_color = not any(t in name for t in ("normal", "rough", "metal", "occlusion", "orm", "sheen", "specular"))
        if amount > 0 and is_color and img.colorspace_settings.name == "sRGB":
            px = np.empty(img.size[0] * img.size[1] * 4, dtype=np.float32)
            img.pixels.foreach_get(px)
            px = px.reshape(-1, 4)
            lum = px[:, :3] @ np.array([0.3, 0.59, 0.11])
            target = np.clip(lum[:, None] * dull, 0, 1)
            px[:, :3] = px[:, :3] * (1 - amount) + target * amount
            img.pixels.foreach_set(px.ravel())
        img.pack()


def tint(tints):
    """Multiplie les textures de couleur (sRGB) des matériaux nommés par une teinte ; un
    matériau sans texture de couleur prend la teinte comme couleur de base."""
    import numpy as np

    done = set()
    for mat in bpy.data.materials:
        if not mat.node_tree:
            continue
        for part, color in tints.items():
            if part.lower() not in mat.name.lower():
                continue
            found = False
            for n in mat.node_tree.nodes:
                if n.type == "TEX_IMAGE" and n.image and n.image.colorspace_settings.name == "sRGB":
                    found = True
                    if n.image.name in done:
                        continue
                    done.add(n.image.name)
                    img = n.image
                    px = np.empty(img.size[0] * img.size[1] * 4, dtype=np.float32)
                    img.pixels.foreach_get(px)
                    px = px.reshape(-1, 4)
                    # Colorise : la couleur visée en moyenne, le motif gardé en luminance.
                    lum = px[:, :3] @ np.array([0.3, 0.59, 0.11], dtype=np.float32)
                    rel = np.sqrt(lum / max(float(lum.mean()), 1e-3))  # contraste adouci
                    px[:, :3] = np.clip(rel[:, None] * np.array(color, dtype=np.float32), 0, 1)
                    img.pixels.foreach_set(px.ravel())
            bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
            if bsdf and not found and not bsdf.inputs["Base Color"].is_linked:
                bsdf.inputs["Base Color"].default_value = tuple(color) + (1.0,)


def lift(power):
    """Éclaircit les textures de couleur (sRGB) sans brûler les parties claires."""
    import numpy as np

    for img in bpy.data.images:
        if img.size[0] == 0 or img.colorspace_settings.name != "sRGB":
            continue
        px = np.empty(img.size[0] * img.size[1] * 4, dtype=np.float32)
        img.pixels.foreach_get(px)
        px = px.reshape(-1, 4)
        px[:, :3] = np.clip(px[:, :3], 0, 1) ** power
        img.pixels.foreach_set(px.ravel())


FACTORED = set()


def multiply_image(img, color):
    import numpy as np

    px = np.empty(img.size[0] * img.size[1] * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    px = px.reshape(-1, 4)
    px[:, :3] *= np.array(color, dtype=np.float32)
    # Pas plus sombre qu'un bois foncé : sous l'éclairage de Roblox, sans le reflet du glTF,
    # une couleur presque noire ne se lit plus.
    lum = float((px[:, :3] @ np.array([0.3, 0.59, 0.11], dtype=np.float32)).mean())
    if lum < 0.14:
        px[:, :3] = np.clip(px[:, :3] * (0.14 / max(lum, 1e-3)), 0, 1)
    img.pixels.foreach_set(px.ravel())


def flatten(obj):
    """Branche la texture de couleur directement sur le BSDF de chaque matériau : le FBX ne
    garde que ce branchement. La transformation de texture du glTF (nœud Mapping : répétition,
    décalage, rotation) est appliquée aux UV des faces de ce matériau, et le facteur de couleur
    (multiplication par les couleurs de sommets) est retiré."""
    me = obj.data
    if not me.uv_layers:
        return
    first = me.uv_layers[0].name
    for index, mat in enumerate(me.materials):
        if not mat or not mat.node_tree:
            continue
        tree = mat.node_tree
        bsdf = next((n for n in tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if not bsdf or not bsdf.inputs["Base Color"].is_linked:
            continue
        src = bsdf.inputs["Base Color"].links[0].from_node
        tex = src if src.type == "TEX_IMAGE" else None
        factor = None
        if src.type == "MIX":
            colors = [i for i in src.inputs if i.type == "RGBA"]
            for inp in colors:
                if inp.is_linked and inp.links[0].from_node.type == "TEX_IMAGE":
                    tex = inp.links[0].from_node
            # Facteur de couleur du glTF (l'autre entrée, non branchée) : multiplié dans
            # l'image. Une entrée branchée (couleurs de sommets) est abandonnée.
            for inp in colors:
                if not inp.is_linked:
                    factor = tuple(inp.default_value)[:3]
        if not tex:
            continue
        if factor and tex.image and tex.image.name not in FACTORED:
            FACTORED.add(tex.image.name)
            multiply_image(tex.image, factor)
        uv_name, mapping = first, None
        node = tex.inputs["Vector"].links[0].from_node if tex.inputs["Vector"].is_linked else None
        if node and node.type == "MAPPING":
            mapping = node
            node = mapping.inputs["Vector"].links[0].from_node if mapping.inputs["Vector"].is_linked else None
        if node and node.type == "UVMAP" and node.uv_map in me.uv_layers:
            uv_name = node.uv_map
        src_uv, dst_uv = me.uv_layers[uv_name].data, me.uv_layers[first].data
        if mapping:
            loc = mapping.inputs["Location"].default_value
            rot = mapping.inputs["Rotation"].default_value.z
            scale = mapping.inputs["Scale"].default_value
            c, s_ = math.cos(rot), math.sin(rot)
        for poly in me.polygons:
            if poly.material_index != index:
                continue
            for li in poly.loop_indices:
                u, v = src_uv[li].uv
                if mapping:
                    if mapping.vector_type == "TEXTURE":
                        u, v = u - loc.x, v - loc.y
                        u, v = c * u + s_ * v, -s_ * u + c * v
                        u, v = u / scale.x, v / scale.y
                    else:
                        u, v = u * scale.x, v * scale.y
                        u, v = c * u - s_ * v, s_ * u + c * v
                        u, v = u + loc.x, v + loc.y
                dst_uv[li].uv = (u, v)
        tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        for link in list(tex.inputs["Vector"].links):
            tree.links.remove(link)
    for other in [u.name for u in me.uv_layers if u.name != first]:
        me.uv_layers.remove(me.uv_layers[other])


def prepare(key, source, max_tris, dull, drop, tints):
    quarter = 2
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if source.startswith("polyhaven:"):
        import_polyhaven(source.removeprefix("polyhaven:"))
    else:
        bpy.ops.import_scene.gltf(filepath=download(source))
    for o in list(bpy.context.scene.objects):
        if o.type != "MESH" or any(d in o.name for d in drop):
            bpy.data.objects.remove(o, do_unlink=True)
    meshes = list(bpy.context.scene.objects)
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    total = 0
    for o in meshes:
        n = triangles(o)
        if n > max_tris:
            mod = o.modifiers.new("Moins", "DECIMATE")
            mod.ratio = max_tris / n * 0.97
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.modifier_apply(modifier=mod.name)
        total += triangles(o)
        for m in o.data.materials:
            tarnish(m, dull)
    tint(tints)
    for o in meshes:
        flatten(o)
    if key in RELEVER:
        lift(RELEVER[key])
    shrink_and_tarnish_images(dull)
    # Devant vers -Y de Blender (= -Z de Roblox après l'export), origine au milieu du dessous.
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for o in meshes:
        for v in o.data.vertices:
            w = o.matrix_world @ v.co
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
    center = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
    for o in meshes:
        o.data.transform(Matrix.Translation(-center))
        o.data.transform(Matrix.Rotation(math.pi / 2 * quarter, 4, "Z"))
    size = hi - lo
    if quarter % 2 == 1:
        size = Vector((size.y, size.x, size.z))
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, key + ".fbx")
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.fbx(
        filepath=path,
        use_selection=True,
        apply_scale_options="FBX_SCALE_UNITS",
        axis_forward="-Z",
        axis_up="Y",
        mesh_smooth_type="FACE",
        path_mode="COPY",
        embed_textures=True,
    )
    return path, total, size, len(meshes)


def preview(key, folder):
    """Image du modèle vu de face (depuis +Y, son devant), trois quarts, éclairage simple."""
    scene = bpy.context.scene
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for o in scene.objects:
        if o.type == "MESH":
            for v in o.data.vertices:
                lo = Vector(map(min, lo, v.co))
                hi = Vector(map(max, hi, v.co))
    size = (hi - lo).length
    target = (lo + hi) / 2
    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    scene.collection.objects.link(cam)
    cam.location = target + Vector((size * 0.7, size * 1.4, size * 0.6))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 3
    sun.rotation_euler = (0.8, 0.2, 0.6)
    scene.collection.objects.link(sun)
    world = bpy.data.worlds.new("Monde")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.35, 0.35, 0.38, 1)
    scene.world = world
    scene.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items] else "BLENDER_EEVEE"
    scene.render.resolution_x, scene.render.resolution_y = 640, 480
    os.makedirs(folder, exist_ok=True)
    scene.render.filepath = os.path.join(folder, key + ".png")
    bpy.ops.render.render(write_still=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--apercu")
    args = ap.parse_args(sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:])
    keys = args.only or list(MODELS)
    report = []
    for key in keys:
        source, tris, dull, drop, tints = MODELS[key]
        path, total, size, count = prepare(key, source, tris, dull, drop, tints)
        if args.apercu:
            # Rendu du FBX relu (ce que Roblox recevra), pas de la scène d'origine.
            bpy.ops.wm.read_factory_settings(use_empty=True)
            bpy.ops.import_scene.fbx(filepath=path)
            preview(key, args.apercu)
        report.append((key, source, total, count, size, os.path.getsize(path)))
    for key, source, total, count, size, nbytes in report:
        print(
            f"{key} ({source}) : {count} objets, {total} triangles, "
            f"{size.x:.2f} x {size.z:.2f} x {size.y:.2f} m (l x h x p), "
            f"hauteur en jeu {size.z * STUDS_PER_METER:.2f} studs, {nbytes // 1024} Ko"
        )


if __name__ == "__main__":
    main()
