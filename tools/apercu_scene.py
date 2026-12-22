"""
Rendu Blender d'un coin de la carte exporté par dev/apercu/scene.luau (groupe électrogène,
bouts de verre, fenêtres...) : sert à juger un modèle sans ouvrir Roblox Studio.

Usage :
    lune run dev/apercu/scene.luau <dossier>/scene.json generateur
    python3 tools/apercu_scene.py --json <dossier>/scene.json --out <dossier> [--res 960x540]

Chaque caméra donne <nom>.png. « lamp » : la lampe torche du joueur (SpotLight tenu un peu
à droite et sous les yeux, comme en jeu) ; « fill » : lumière d'appoint douce pour voir
les détails dans le noir (pas dans le jeu). « --clair » : lumière d'atelier uniforme pour juger les
formes (pas l'ambiance du jeu). Réutilise les pièces, lampes et l'étalonnage
de tools/apercu_pieces.py. Une caméra peut aussi apporter ses propres pièces, modèles et lampes, et Moui
dans une pose (« moui » : cinématique du réveil) ; « --planche » réunit toutes les images.
"""

import argparse
import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apercu_moui
import apercu_pieces as base
import atelier

DECALS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "decals")
MODELS = os.path.join(os.path.dirname(DECALS), "models", "decor")
# Face d'un Decal (repère local de Roblox) : normale, droite et haut de l'image vue de face.
DECAL_AXES = {
	"Back": ((0, 0, 1), (1, 0, 0), (0, 1, 0)),
	"Front": ((0, 0, -1), (-1, 0, 0), (0, 1, 0)),
	"Right": ((1, 0, 0), (0, 0, -1), (0, 1, 0)),
	"Left": ((-1, 0, 0), (0, 0, 1), (0, 1, 0)),
	"Top": ((0, 1, 0), (1, 0, 0), (0, 0, -1)),
	"Bottom": ((0, -1, 0), (-1, 0, 0), (0, 0, -1)),
}
_decal_mats = {}


def decal_material(key, transparency):
	name = f"Decal_{key}_{transparency:.2f}"
	if name in _decal_mats:
		return _decal_mats[name]
	path = os.path.join(DECALS, key + ".png")
	if not os.path.exists(path):
		return None
	mat = bpy.data.materials.new(name)
	mat.use_nodes = True
	if hasattr(mat, "surface_render_method"):
		mat.surface_render_method = "DITHERED"
	nodes, links = mat.node_tree.nodes, mat.node_tree.links
	bsdf = nodes["Principled BSDF"]
	tex = nodes.new("ShaderNodeTexImage")
	tex.image = bpy.data.images.load(path, check_existing=True)
	tex.extension = "CLIP"
	mul = nodes.new("ShaderNodeMath")
	mul.operation = "MULTIPLY"
	mul.inputs[1].default_value = 1 - transparency
	links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
	links.new(tex.outputs["Alpha"], mul.inputs[0])
	links.new(mul.outputs[0], bsdf.inputs["Alpha"])
	bsdf.inputs["Roughness"].default_value = 0.9
	_decal_mats[name] = mat
	return mat


def add_decals(p, collection):
	m = base.roblox_matrix(p)
	sx, sy, sz = p["s"]
	half = Vector((sx / 2, sy / 2, sz / 2))
	for d in p["decals"]:
		mat = decal_material(d["key"], d["t"])
		if not mat:
			continue
		n, r, u = (Vector(v) for v in DECAL_AXES[d["face"]])
		center = Vector((n.x * half.x, n.y * half.y, n.z * half.z)) + n * 0.004
		w = abs(r.x) * sx + abs(r.y) * sy + abs(r.z) * sz
		h = abs(u.x) * sx + abs(u.y) * sy + abs(u.z) * sz
		corners = [center + r * (w / 2 * a) + u * (h / 2 * b) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
		mesh = bpy.data.meshes.new("Decal")
		mesh.from_pydata([tuple(c) for c in corners], [], [(0, 1, 2, 3)])
		uv = mesh.uv_layers.new()
		for i, (a, b) in enumerate(((0, 0), (1, 0), (1, 1), (0, 1))):
			uv.data[i].uv = (a, b)
		obj = bpy.data.objects.new("Decal", mesh)
		obj.data.materials.append(mat)
		collection.objects.link(obj)
		obj.matrix_world = m


# ---------------------------------------------------------------- matériaux scannés
with open(os.path.join(os.path.dirname(DECALS), "textures", "materiaux", "materiaux.json"), encoding="utf-8") as _f:
	MATERIALS = json.load(_f)
DEFAULTS = {m["base"]: name for name, m in MATERIALS.items() if m["defaut"]}
_scans = {}


def scan_material(name, color, transparency):
	"""Matériau scanné (tools/gen_materiaux.py) multiplié par la couleur de la pièce."""
	key = (name, tuple(round(x, 3) for x in color), round(transparency, 2))
	if key not in _scans:
		mat = atelier.pbr_material(name, MATERIALS[name]["maps"])
		tint(mat, color)
		if transparency > 0:
			bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
			bsdf.inputs["Alpha"].default_value = 1 - transparency
		_scans[key] = mat
	return _scans[key]


def tint(mat, color):
	tree = mat.node_tree
	bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
	mix = tree.nodes.new("ShaderNodeMix")
	mix.data_type, mix.blend_type = "RGBA", "MULTIPLY"
	mix.inputs["Factor"].default_value = 1
	tree.links.new(bsdf.inputs["Base Color"].links[0].from_socket, mix.inputs[6])
	mix.inputs[7].default_value = (*base.srgb_to_linear(color), 1)
	tree.links.new(mix.outputs[2], bsdf.inputs["Base Color"])


def add_part(p, collection):
	"""Pièce simple : pavé avec son matériau scanné (image répétée tous les « studs »), sinon
	couleur unie."""
	name = p.get("variant") or DEFAULTS.get(p["mat"])
	if p["shape"] not in ("Block", "Cylinder") or name not in MATERIALS:
		return base.add_part(p, collection)
	if p["shape"] == "Cylinder":
		obj = base.add_part(p, collection)
		obj.material_slots[0].material = scan_material(name, p["c"], p["t"])
		return obj
	studs = MATERIALS[name]["studs"]
	hx, hy, hz = (v / 2 for v in p["s"])
	verts, faces, uvs = [], [], []
	for axis in range(3):
		for sign in (-1, 1):
			half = (hx, hy, hz)
			# Haut de l'image vers +Y local (vers -Z pour le dessus et le dessous).
			v_axis = 1 if axis != 1 else 2
			u_axis = 3 - axis - v_axis
			corners = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
			points = []
			for a, b in corners:
				q = [0, 0, 0]
				q[axis], q[u_axis], q[v_axis] = sign * half[axis], a * half[u_axis], b * half[v_axis]
				points.append(Vector(q))
				uvs.append((q[u_axis] / studs, q[v_axis] / studs))
			n = (points[1] - points[0]).cross(points[2] - points[0])
			first = len(verts)
			verts += points
			order = [0, 1, 2, 3] if n[axis] * sign > 0 else [3, 2, 1, 0]
			faces.append([first + i for i in order])
	mesh = bpy.data.meshes.new(p["n"])
	mesh.from_pydata([tuple(v) for v in verts], [], faces)
	layer = mesh.uv_layers.new()
	for loop in mesh.loops:
		layer.data[loop.index].uv = uvs[loop.vertex_index]
	mesh.materials.append(scan_material(name, p["c"], p["t"]))
	obj = bpy.data.objects.new(p["n"], mesh)
	collection.objects.link(obj)
	obj.matrix_world = base.roblox_matrix(p)
	return obj


_meshes = {}


def mesh_data(key, color):
	"""Maillage d'un modèle du décor (milieu du dessous à l'origine, repère de Blender), avec
	toutes ses textures (fiche <clé>.json), teinté comme par DecorService."""
	name = (key, tuple(color or ()))
	if name in _meshes:
		return _meshes[name]
	before = set(bpy.data.objects)
	bpy.ops.import_scene.fbx(filepath=os.path.join(MODELS, key + ".fbx"))
	objects = [o for o in bpy.data.objects if o not in before]
	bpy.context.view_layer.update()
	mesh = next(o for o in objects if o.type == "MESH")
	data = mesh.data
	points = [mesh.matrix_world @ v.co for v in data.vertices]
	lo = Vector([min(p[i] for p in points) for i in range(3)])
	hi = Vector([max(p[i] for p in points) for i in range(3)])
	data.transform(Matrix.Translation(-Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))) @ mesh.matrix_world)
	with open(os.path.join(MODELS, key + ".json"), encoding="utf-8") as f:
		sheet = json.load(f)
	maps = next(iter(sheet["surfaces"].values()))
	mat = atelier.pbr_material(key, maps, sheet.get("alpha"))
	if color:
		tint(mat, color)
	data.materials.clear()
	data.materials.append(mat)
	for o in objects:
		bpy.data.objects.remove(o, do_unlink=True)
	_meshes[name] = (data, hi - lo)
	return _meshes[name]


def add_mesh(entry, collection):
	"""Modèle 3D du décor (assets/models/decor/<clé>.fbx) posé comme par DecorService."""
	data, size = mesh_data(entry["key"], entry.get("tint"))
	w, h, d = entry["size"]
	# Blender (Z en haut) vers le repère local de Roblox (Y en haut), comme l'export FBX.
	axes = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))
	fit = Matrix.Diagonal((w / size.x, d / size.y, h / size.z, 1))
	obj = bpy.data.objects.new(entry["key"], data)
	collection.objects.link(obj)
	obj.matrix_world = base.roblox_matrix(entry["cf"]) @ Matrix.Translation(entry["center"]) @ axes @ fit


def place_moui(arm, home, entry):
	"""Moui posé : « cf » = repère de ses pieds, « pose » = rotations de MouiPose."""
	arm.matrix_world = home
	apercu_moui.poser(arm, entry["pose"])
	arm.matrix_world = base.roblox_matrix(entry["cf"]) @ apercu_moui.VERS_BLENDER.transposed().to_4x4() @ home
	bpy.context.view_layer.update()


def clear(collection):
	for obj in list(collection.objects):
		light = obj.data if isinstance(obj.data, bpy.types.Light) else None
		bpy.data.objects.remove(obj)
		if light:
			bpy.data.lights.remove(light)
	bpy.data.collections.remove(collection)


def contact_sheet(paths, names, out, cols=4):
	from PIL import Image, ImageDraw

	thumbs = [Image.open(p) for p in paths]
	w, h = thumbs[0].size
	sheet = Image.new("RGB", (cols * w, math.ceil(len(thumbs) / cols) * h))
	draw = ImageDraw.Draw(sheet)
	for i, (img, name) in enumerate(zip(thumbs, names)):
		x, y = (i % cols) * w, (i // cols) * h
		sheet.paste(img, (x, y))
		draw.text((x + 5, y + 4), name, fill=(255, 255, 255), stroke_width=1, stroke_fill=(0, 0, 0))
	sheet.save(out)
	print("planche :", out)


def main():
	argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
	parser = argparse.ArgumentParser()
	parser.add_argument("--json", required=True)
	parser.add_argument("--out", required=True)
	parser.add_argument("--res", default="960x540")
	parser.add_argument("--only", help="noms des caméras à rendre (a,b)")
	parser.add_argument(
		"--clair", action="store_true", help="éclairage d'atelier uniforme (juger les formes, pas l'ambiance)"
	)
	parser.add_argument("--rayons", type=int, default=24, help="qualité (rayons par pixel, Cycles)")
	parser.add_argument("--brut", action="store_true", help="sans étalonnage (pour apercu_filtre.py)")
	parser.add_argument("--planche", action="store_true", help="réunit les images dans planche.png")
	args = parser.parse_args(argv)
	with open(args.json, encoding="utf-8") as f:
		data = json.load(f)
	os.makedirs(args.out, exist_ok=True)
	res = tuple(int(x) for x in args.res.split("x"))

	bpy.ops.wm.read_factory_settings(use_empty=True)
	cam = base.setup(res)
	# Cycles : beaucoup plus rapide qu'EEVEE sans carte graphique avec toutes ces textures.
	scene = bpy.context.scene
	scene.render.engine = "CYCLES"
	scene.cycles.samples = args.rayons
	scene.cycles.use_denoising = True
	scene.cycles.max_bounces = 3
	scene.cycles.transparent_max_bounces = 6
	scene.render.use_persistent_data = True
	if os.environ.get("MOUI_FILS"):
		scene.render.threads_mode = "FIXED"
		scene.render.threads = int(os.environ["MOUI_FILS"])
	static = bpy.data.collections.new("Carte")
	bpy.context.scene.collection.children.link(static)
	for p in data["parts"]:
		if p["t"] < 1:
			add_part(p, static)
		if p.get("decals"):
			add_decals(p, static)
	for entry in data.get("meshes", []):
		add_mesh(entry, static)
	for light in data["lights"]:
		base.add_light(light, static)

	if args.clair:
		bpy.context.scene.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.55, 0.58, 1)
	only = set(args.only.split(",")) if args.only else None
	cameras = [c for c in data["cameras"] if not only or c["name"] in only]
	arm = None
	if any(c.get("moui") for c in cameras):
		arm, _ = apercu_moui.charger()
		home = arm.matrix_world.copy()
	paths = []
	for c in cameras:
		own = bpy.data.collections.new("Propre")
		scene.collection.children.link(own)
		for p in c.get("parts", []):
			add_part(p, own)
		for entry in c.get("meshes", []):
			add_mesh(entry, own)
		for light in c.get("lights", []):
			base.add_light(light, own)
		if c.get("moui"):
			place_moui(arm, home, c["moui"])
		scene.view_settings.exposure = math.log2(max(1 - c.get("fade", 0), 0.002))
		m = base.roblox_matrix(c["cf"])
		cam.matrix_world = m
		cam.data.angle_y = math.radians(c["fov"])
		extra = []
		lamp = c.get("lamp")
		if lamp:
			# Lampe torche : 0,6 à droite, 0,5 sous les yeux, comme FlashlightController.
			data_l = bpy.data.lights.new("Torche", "SPOT")
			data_l.spot_size = math.radians(lamp["angle"] * 2)
			data_l.spot_blend = 0.5
			data_l.shadow_soft_size = 0.15
			data_l.energy = lamp["brightness"] * 9 * base.LIGHT_K * 60
			data_l.color = base.srgb_to_linear(lamp["c"])
			data_l.use_custom_distance = True
			data_l.cutoff_distance = lamp["range"] * 1.4
			obj = bpy.data.objects.new("Torche", data_l)
			bpy.context.scene.collection.objects.link(obj)
			obj.matrix_world = m @ Matrix.Translation((0.6, -0.5, 0.4))
			extra.append(obj)
		fill = c.get("fill")
		if fill:
			data_f = bpy.data.lights.new("Appoint", "AREA")
			data_f.size = 6
			data_f.energy = 900 * fill
			data_f.color = (0.9, 0.92, 1.0)
			obj = bpy.data.objects.new("Appoint", data_f)
			bpy.context.scene.collection.objects.link(obj)
			obj.matrix_world = m @ Matrix.Translation((-2.5, 2.5, 1.5))
			extra.append(obj)
		flash = c.get("flash")
		background = bpy.context.scene.world.node_tree.nodes["Background"].inputs["Color"]
		night = tuple(background.default_value)
		if flash:
			# Éclair : ciel plus clair et lumière bleutée venue de l'éclair (OrageController).
			background.default_value = (0.06 * flash, 0.065 * flash, 0.09 * flash, 1)
			data_s = bpy.data.lights.new("Eclair", "SUN")
			data_s.energy = 1.6 * flash
			data_s.color = (0.78, 0.84, 1.0)
			data_s.angle = math.radians(8)
			obj = bpy.data.objects.new("Eclair", data_s)
			bpy.context.scene.collection.objects.link(obj)
			obj.matrix_world = base.roblox_matrix(c["flashCf"])
			extra.append(obj)
		path = os.path.join(args.out, c["name"] + ".png")
		bpy.context.scene.render.filepath = path
		bpy.ops.render.render(write_still=True)
		if not args.brut:
			base.grade(path)
		background.default_value = night
		print("rendu :", path, flush=True)
		paths.append(path)
		clear(own)
		for obj in extra:
			light = obj.data
			bpy.data.objects.remove(obj)
			bpy.data.lights.remove(light)
	if args.planche:
		contact_sheet(paths, [c["name"] for c in cameras], os.path.join(args.out, "planche.png"))


if __name__ == "__main__":
	main()
