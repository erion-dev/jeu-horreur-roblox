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
de tools/apercu_cinematique.py.
"""

import argparse
import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apercu_cinematique as base  # noqa: E402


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


_meshes = {}


def add_mesh(entry, collection):
	"""Modèle 3D du décor (assets/models/decor/<clé>.fbx) posé comme par DecorService."""
	key = entry["key"]
	if key not in _meshes:
		before = set(bpy.data.objects)
		bpy.ops.import_scene.fbx(filepath=os.path.join(MODELS, key + ".fbx"))
		objects = [o for o in bpy.data.objects if o not in before]
		bpy.context.view_layer.update()
		meshes = [o for o in objects if o.type == "MESH"]
		points = [o.matrix_world @ v.co for o in meshes for v in o.data.vertices]
		lo = Vector([min(p[i] for p in points) for i in range(3)])
		hi = Vector([max(p[i] for p in points) for i in range(3)])
		center = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
		datas = []
		for o in meshes:
			o.data.transform(Matrix.Translation(-center) @ o.matrix_world)
			datas.append(o.data)
		for o in objects:
			bpy.data.objects.remove(o, do_unlink=True)
		_meshes[key] = (datas, hi.z - lo.z)
	datas, height = _meshes[key]
	# Blender (Z en haut) vers le repère local de Roblox (Y en haut), comme l'export FBX.
	axes = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))
	m = base.roblox_matrix(entry["cf"]) @ axes @ Matrix.Scale(entry["height"] / height, 4)
	for data in datas:
		obj = bpy.data.objects.new(key, data)
		collection.objects.link(obj)
		obj.matrix_world = m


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
	args = parser.parse_args(argv)
	with open(args.json, encoding="utf-8") as f:
		data = json.load(f)
	os.makedirs(args.out, exist_ok=True)
	res = tuple(int(x) for x in args.res.split("x"))

	bpy.ops.wm.read_factory_settings(use_empty=True)
	cam = base.setup(res)
	static = bpy.data.collections.new("Carte")
	bpy.context.scene.collection.children.link(static)
	for p in data["parts"]:
		if p["t"] < 1:
			base.add_part(p, static)
		if p.get("decals"):
			add_decals(p, static)
	for entry in data.get("meshes", []):
		add_mesh(entry, static)
	for light in data["lights"]:
		base.add_light(light, static)

	if args.clair:
		bpy.context.scene.world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.55, 0.55, 0.58, 1)
	only = set(args.only.split(",")) if args.only else None
	for c in data["cameras"]:
		if only and c["name"] not in only:
			continue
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
		base.grade(path)
		background.default_value = night
		print("rendu :", path, flush=True)
		for obj in extra:
			light = obj.data
			bpy.data.objects.remove(obj)
			bpy.data.lights.remove(light)


if __name__ == "__main__":
	main()
