"""
Pièces, lampes, caméra et étalonnage communs aux aperçus Blender de la carte (tools/apercu_scene.py,
tools/gen_promo.py) : redessine des pièces Roblox exportées en JSON par dev/apercu/scene.luau.

Repères : Roblox (X est, Y haut, Z sud) -> Blender (x est, y nord, z haut).
"""

import math

import bpy
from mathutils import Matrix, Vector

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


def grade(path):
	# Étalonnage du jeu (ColorCorrection de default.project.json) : désaturé, contrasté.
	from PIL import Image, ImageEnhance

	img = Image.open(path).convert("RGB")
	img = ImageEnhance.Color(img).enhance(0.62)
	img = ImageEnhance.Contrast(img).enhance(1.16)
	img.save(path)
