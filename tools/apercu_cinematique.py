"""
Aperçu de la cinématique du réveil de Moui Barley (Blender en module).

Rend en images les moments exportés par dev/tests/cinematique.test.luau : l'infirmerie
(pièces de la carte), le matériel médical, Moui posé par son squelette (os et poids
recalculés par tools/rig_moui.py) et la caméra de la cinématique. Sert à vérifier les
poses et les cadrages sans ouvrir Roblox Studio.

Usage :
    lune run dev/tests/cinematique.test.luau <dossier> [temps,temps,...]
    python3 tools/apercu_cinematique.py --json <dossier>/cinematique.json \\
        --fbx assets/models/MouiBarley.fbx --out <dossier> [--res 960x540] [--only 3,5]

Écrit image_XX.png pour chaque moment et planche.png (toutes les images, avec leur
temps). Repères : Roblox (X est, Y haut, Z sud) -> Blender (x est, y nord, z haut).
"""

import argparse
import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rig_moui  # noqa: E402

# Monde Roblox -> monde Blender.
W2B = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))
# Éclairage : énergie Blender d'une lampe Roblox (luminosité B, portée R) = B * R² * K.
LIGHT_K = 2.25


def srgb_to_linear(c):
	return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


def roblox_matrix(cf):
	r = Matrix((cf["r"], cf["u"], [-x for x in cf["l"]])).transposed()  # colonnes : X, Y, Z locaux
	m = (W2B @ r).to_4x4()
	m.translation = W2B @ Vector(cf["p"])
	return m


# ------------------------------------------------------------------ matériaux

_materials = {}


def material(color, mat, transparency):
	key = (tuple(round(x, 3) for x in color), mat, round(transparency, 2))
	if key in _materials:
		return _materials[key]
	m = bpy.data.materials.new(f"{mat}_{len(_materials)}")
	bsdf = m.node_tree.nodes["Principled BSDF"]
	lin = srgb_to_linear(color)
	bsdf.inputs["Base Color"].default_value = (*lin, 1)
	rough, metal = 0.75, 0.0
	if mat in ("Metal", "DiamondPlate", "CorrodedMetal"):
		rough, metal = 0.45, 0.7
	elif mat in ("SmoothPlastic", "Glass", "CeramicTiles"):
		rough = 0.3
	elif mat in ("Fabric", "Plaster", "Concrete", "Wood", "WoodPlanks"):
		rough = 0.9
	elif mat == "Leather":
		rough = 0.55
	bsdf.inputs["Roughness"].default_value = rough
	bsdf.inputs["Metallic"].default_value = metal
	alpha = 1 - transparency
	if mat == "Glass":
		# Vitre opaque dans Roblox (Transparency 0) : un peu transparente ici ; sinon telle quelle.
		alpha = min(alpha, 0.35) if transparency == 0 else alpha
	if mat == "Neon":
		bsdf.inputs["Emission Color"].default_value = (*lin, 1)
		bsdf.inputs["Emission Strength"].default_value = 6
	if alpha < 0.999:
		bsdf.inputs["Alpha"].default_value = alpha
		m.surface_render_method = "BLENDED"
	_materials[key] = m
	return m


# ------------------------------------------------------------------ pièces

_meshes = {}


def template(shape):
	if shape in _meshes:
		return _meshes[shape]
	if shape == "Wedge":
		# Coin de Roblox (repère local : X droite, Y haut, Z arrière) : dessous et arrière
		# pleins, pente du haut de l'arrière au bas de l'avant.
		mesh = bpy.data.meshes.new("Wedge")
		verts = [(-1, -1, -1), (1, -1, -1), (1, -1, 1), (-1, -1, 1), (-1, 1, 1), (1, 1, 1)]
		faces = [(0, 3, 2, 1), (3, 4, 5, 2), (0, 1, 5, 4), (0, 4, 3), (1, 2, 5)]
		mesh.from_pydata(verts, [], faces)
		import bmesh

		bm = bmesh.new()
		bm.from_mesh(mesh)
		bmesh.ops.recalc_face_normals(bm, faces=bm.faces)  # normales vers l'extérieur
		bm.to_mesh(mesh)
		bm.free()
		mesh.materials.append(None)
		_meshes[shape] = mesh
		return mesh
	if shape == "Cylinder":
		bpy.ops.mesh.primitive_cylinder_add(vertices=20, radius=1, depth=2)
	elif shape == "Ball":
		bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=10, radius=1)
	else:
		bpy.ops.mesh.primitive_cube_add(size=2)
	obj = bpy.context.object
	mesh = obj.data
	if shape != "Block":
		for poly in mesh.polygons:
			poly.use_smooth = True
	mesh.materials.append(None)
	bpy.data.objects.remove(obj)
	_meshes[shape] = mesh
	return mesh


def add_part(p, collection):
	shape = p["shape"]
	obj = bpy.data.objects.new(p["n"], template(shape))
	collection.objects.link(obj)
	sx, sy, sz = p["s"]
	m = roblox_matrix(p)
	if shape == "Cylinder":
		# Axe du cylindre Roblox : X local ; celui de Blender : Z.
		r = min(sy, sz) / 2
		m = m @ Matrix.Rotation(math.pi / 2, 4, "Y") @ Matrix.Diagonal((r, r, sx / 2, 1))
	elif shape == "Ball":
		d = min(sx, sy, sz) / 2
		m = m @ Matrix.Diagonal((d, d, d, 1))
	else:
		m = m @ Matrix.Diagonal((sx / 2, sy / 2, sz / 2, 1))
	obj.matrix_world = m
	slot = obj.material_slots[0]
	slot.link = "OBJECT"
	color = p["c"]
	mat = p["mat"]
	if p["n"] == "Ecran":
		mat = "Neon"
		color = (0.05, 0.16, 0.12)
	slot.material = material(color, mat, p["t"])
	return obj


FACES = {
	"Front": Vector((0, 0, -1)),
	"Back": Vector((0, 0, 1)),
	"Top": Vector((0, 1, 0)),
	"Bottom": Vector((0, -1, 0)),
	"Right": Vector((1, 0, 0)),
	"Left": Vector((-1, 0, 0)),
}


def add_light(l, collection):
	m = roblox_matrix(l["cf"])
	pos = m.translation
	rot = m.to_3x3()
	energy = l["brightness"] * l["range"] ** 2 * LIGHT_K
	kind = l["kind"]
	if kind == "PointLight":
		data = bpy.data.lights.new("Lampe", "POINT")
		data.shadow_soft_size = 0.3
	elif kind == "SpotLight":
		data = bpy.data.lights.new("Spot", "SPOT")
		data.spot_size = math.radians(min(l["angle"], 170))
		data.spot_blend = 0.35
		data.shadow_soft_size = 0.4
	else:
		data = bpy.data.lights.new("Surface", "AREA")
		size = Vector(l["size"])
		axis = FACES[l["face"]]
		dims = [abs(size[i]) for i in range(3) if abs(axis[i]) < 0.5]
		data.shape = "RECTANGLE"
		data.size, data.size_y = dims[0], dims[1]
		data.spread = math.radians(max(l["angle"], 1))
		energy *= 0.6
	data.energy = energy
	data.color = srgb_to_linear(l["c"])
	data.use_custom_distance = True
	data.cutoff_distance = l["range"] * 1.4
	obj = bpy.data.objects.new(data.name, data)
	collection.objects.link(obj)
	if kind == "PointLight":
		obj.location = pos
	else:
		direction = rot @ FACES[l["face"]]
		size = Vector(l["size"])
		offset = abs(FACES[l["face"]].dot(Vector(size))) / 2 + 0.02
		obj.location = pos + direction * offset
		obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
	return obj


# ------------------------------------------------------------------ Moui


def load_moui(fbx):
	bpy.ops.import_scene.fbx(filepath=os.path.abspath(fbx))
	objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
	for o in objs:
		mw = o.matrix_world.copy()
		o.parent = None
		o.matrix_world = mw
		o.vertex_groups.clear()
		for mod in list(o.modifiers):
			o.modifiers.remove(mod)
	for o in list(bpy.context.scene.objects):
		if o.type != "MESH":
			bpy.data.objects.remove(o)
	bpy.ops.object.select_all(action="DESELECT")
	for o in objs:
		o.select_set(True)
	bpy.context.view_layer.objects.active = objs[0]
	bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
	arm = rig_moui.build_armature()
	rig_moui.rig(objs, arm)
	return arm


def place_moui(arm, frame):
	# Repère de Moui (X sa droite, Y haut, Z arrière) -> modèle Blender : TO_BLENDER.
	m = roblox_matrix(frame["moui"]) @ rig_moui.TO_BLENDER.to_4x4()
	arm.matrix_world = m
	rig_moui.apply_pose(arm, frame["pose"])


# ------------------------------------------------------------------ rendu


def setup(res):
	scene = bpy.context.scene
	scene.render.engine = "BLENDER_EEVEE"
	scene.render.resolution_x, scene.render.resolution_y = res
	scene.render.film_transparent = False
	scene.view_settings.view_transform = "Standard"
	scene.view_settings.look = "None"
	world = bpy.data.worlds.new("Nuit")
	scene.world = world
	world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.012, 0.012, 0.016, 1)
	eevee = scene.eevee
	if hasattr(eevee, "use_shadows"):
		eevee.use_shadows = True
	if hasattr(eevee, "taa_render_samples"):
		eevee.taa_render_samples = 32
	cam_data = bpy.data.cameras.new("Camera")
	cam_data.sensor_fit = "VERTICAL"
	cam_data.clip_start = 0.1
	cam_data.clip_end = 400
	cam = bpy.data.objects.new("Camera", cam_data)
	scene.collection.objects.link(cam)
	scene.camera = cam
	return cam


def contact_sheet(paths, times, out):
	from PIL import Image, ImageDraw

	cols = 4
	thumbs = [Image.open(p) for p in paths]
	w, h = thumbs[0].width // 2, thumbs[0].height // 2
	rows = (len(thumbs) + cols - 1) // cols
	sheet = Image.new("RGB", (cols * w, rows * h), (0, 0, 0))
	draw = ImageDraw.Draw(sheet)
	for i, (img, t) in enumerate(zip(thumbs, times)):
		x, y = (i % cols) * w, (i // cols) * h
		sheet.paste(img.resize((w, h)), (x, y))
		draw.rectangle((x, y, x + 64, y + 18), fill=(0, 0, 0))
		draw.text((x + 4, y + 3), f"{t:.2f} s", fill=(255, 255, 255))
	sheet.save(out)


def grade(path):
	# Étalonnage du jeu (ColorCorrection de default.project.json) : désaturé, contrasté.
	from PIL import Image, ImageEnhance

	img = Image.open(path)
	alpha = img.getchannel("A") if img.mode == "RGBA" else None
	img = img.convert("RGB")
	img = ImageEnhance.Color(img).enhance(0.62)
	img = ImageEnhance.Contrast(img).enhance(1.16)
	if alpha:
		img.putalpha(alpha)
	img.save(path)


def main():
	argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
	parser = argparse.ArgumentParser()
	parser.add_argument("--json", required=True)
	parser.add_argument("--fbx", default="assets/models/MouiBarley.fbx")
	parser.add_argument("--out", required=True)
	parser.add_argument("--res", default="960x540")
	parser.add_argument("--only", help="indices des images à rendre (0, 1...)")
	args = parser.parse_args(argv)

	with open(args.json, encoding="utf-8") as f:
		data = json.load(f)
	os.makedirs(args.out, exist_ok=True)
	res = tuple(int(x) for x in args.res.split("x"))

	bpy.ops.wm.read_factory_settings(use_empty=True)
	arm = load_moui(args.fbx)
	cam = setup(res)
	static = bpy.data.collections.new("Carte")
	bpy.context.scene.collection.children.link(static)
	for p in data["parts"]:
		add_part(p, static)
	for light in data["lights"]:
		add_light(light, static)

	frames = data["frames"]
	indices = range(len(frames))
	if args.only:
		indices = [int(i) for i in args.only.split(",")]
	paths, times = [], []
	for i in indices:
		frame = frames[i]
		props = bpy.data.collections.new(f"Materiel_{i}")
		bpy.context.scene.collection.children.link(props)
		for p in frame["parts"]:
			add_part(p, props)
		for light in frame["lights"]:
			add_light(light, props)
		place_moui(arm, frame)
		cam.matrix_world = roblox_matrix(frame["camera"])
		cam.data.angle_y = math.radians(frame["fov"])
		fade = frame.get("fade") or 0
		bpy.context.scene.view_settings.exposure = math.log2(max(1 - fade, 0.002))
		path = os.path.join(args.out, f"image_{i:02d}.png")
		bpy.context.scene.render.filepath = path
		bpy.ops.render.render(write_still=True)
		grade(path)
		paths.append(path)
		times.append(frame["t"])
		print(f"image {i} ({frame['t']} s) rendue", flush=True)
		for obj in list(props.objects):
			data_block = obj.data
			bpy.data.objects.remove(obj)
			if isinstance(data_block, bpy.types.Light):
				bpy.data.lights.remove(data_block)
		bpy.data.collections.remove(props)
	if len(paths) > 1:
		contact_sheet(paths, times, os.path.join(args.out, "planche.png"))
		print("planche :", os.path.join(args.out, "planche.png"))


if __name__ == "__main__":
	main()
