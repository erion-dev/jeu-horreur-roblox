"""
Moui Barley à partir d'un modèle de base libre de Sketchfab.

Base : « Zombie fat » de Wili34986, licence CC-BY-4.0
(https://sketchfab.com/3d-models/zombie-fat-4e7f3c1886504a2ab4ee2a8350970d7a),
copiée dans assets/source/zombie_fat/ (voir CREDITS.md).

Transformations :
- mise à l'échelle de Moui (~8,2 studs) et dos voûté, tête projetée vers l'avant ;
- bouche creusée en grimace (coins tombants), lèvres arrachées, dents jaunies,
  pointues et cassées, gencives à vif ; yeux enfoncés : un œil laiteux, un œil luisant ;
- le short est remplacé par un pantalon de travail large, une ceinture, de grosses
  bottes, des chiffons aux poignets et aux chevilles ; sifflet, badge et clés ;
- peau, pantalon, bottes et chiffons peints (marbrures, veines, crasse, taches,
  coulures autour de la bouche) puis cuits en textures intégrées au FBX.

Le modèle garde la pose de base de l'original (bras écartés) : c'est la pose à
partir de laquelle on lui ajoutera un squelette d'animation.

Usage :
    python3 tools/gen_moui_from_base.py --source assets/source/zombie_fat/scene.gltf \\
        [--preview <dossier>] [--export <fichier.fbx>] [--no-bake]
"""

import argparse
import math
import os
import random
import sys

import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_moui_barley as m  # noqa: E402  (outils de sculpture, matières peintes, rendu)

random.seed(11)

HEIGHT = 8.2  # studs
HUNCH_FROM = 5.9  # au-dessus de cette hauteur, le corps part vers l'avant
HUNCH_K = 0.1  # intensité du dos voûté

# Repères de l'original (centimètres, mesurés sur le modèle) : yeux et bouche.
SRC_EYES_CM = [(3.6, 192.6), (-3.6, 192.6)]  # (x, z) ; +x = gauche de Moui
SRC_MOUTH_CM = (0.0, 184.6)


# ---------------------------------------------------------------- outils


def world_verts(obj):
	return np.array([tuple(obj.matrix_world @ v.co) for v in obj.data.vertices])


def hunch(p):
	"""Dos voûté : plus on monte, plus le corps avance vers -Y (en douceur)."""
	x, y, z = p
	if z > HUNCH_FROM:
		y -= HUNCH_K * (z - HUNCH_FROM) ** 2
	return Vector((x, y, z))


def keep_vertices(obj, keep):
	"""Supprime les sommets pour lesquels keep(co) est faux."""
	import bmesh

	bm = bmesh.new()
	bm.from_mesh(obj.data)
	bmesh.ops.delete(bm, geom=[v for v in bm.verts if not keep(v.co)], context="VERTS")
	bm.to_mesh(obj.data)
	bm.free()


def duplicate(obj, name):
	new = obj.copy()
	new.data = obj.data.copy()
	new.name = name
	bpy.context.collection.objects.link(new)
	return new


def inflate(obj, offset, smooth=0, noise=0.0, noise_size=0.2, thickness=0.0):
	"""Gonfle une surface le long de ses normales (vêtement par-dessus le corps)."""
	d = obj.modifiers.new("Inflate", "DISPLACE")
	d.strength = offset
	d.mid_level = 0.0
	if smooth:
		sm = obj.modifiers.new("Smooth", "SMOOTH")
		sm.factor = 0.7
		sm.iterations = smooth
	if noise > 0:
		tex = bpy.data.textures.new(obj.name + "Folds", "CLOUDS")
		tex.noise_scale = noise_size
		n = obj.modifiers.new("Folds", "DISPLACE")
		n.texture = tex
		n.texture_coords = "GLOBAL"
		n.strength = noise
	if thickness > 0:
		sol = obj.modifiers.new("Thick", "SOLIDIFY")
		sol.thickness = thickness
		sol.offset = -1
	m.apply_modifiers(obj)


def band_axis(name, center, axis, radius, width, thickness, mat_name):
	"""Bande de tissu enroulée autour d'un axe quelconque."""
	bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=radius, depth=width, location=center, end_fill_type="NOTHING")
	obj = bpy.context.object
	obj.name = name
	for v in obj.data.vertices:
		k = random.uniform(0.97, 1.05)
		v.co.x *= k
		v.co.y *= k
	obj.rotation_mode = "QUATERNION"
	tilt = Vector((random.uniform(-0.2, 0.2), random.uniform(-0.2, 0.2), 1)).normalized()
	obj.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(Vector(axis).normalized()) @ Vector(
		(0, 0, 1)
	).rotation_difference(tilt)
	sol = obj.modifiers.new("Thick", "SOLIDIFY")
	sol.thickness = thickness
	m.apply_modifiers(obj)
	bpy.ops.object.transform_apply(rotation=True)
	return m.finish(obj, mat_name)


def wrap_limb(name, pts, axis, t_values, extra, width, mat_name):
	"""Enroule des bandes autour d'un membre : pts = sommets du membre, axe = direction."""
	axis = Vector(axis).normalized()
	t = pts @ np.array(axis)  # position le long de l'axe (t_values dans le même repère)
	bands = []
	for i, tv in enumerate(t_values):
		near = pts[np.abs(t - tv) < width * 0.6]
		if len(near) < 4:
			continue
		center = Vector(near.mean(axis=0))
		r = np.linalg.norm(np.cross(near - np.array(center), np.array(axis)), axis=1)
		radius = float(np.percentile(r, 90)) + extra
		bands.append(band_axis(f"{name}{i}", center, axis, radius, width, 0.025, mat_name))
	return bands


def carve_open(obj, cutter, blobs, also=lambda c: False):
	"""Creuse cutter dans un maillage ouvert (le solveur exact refuse ce maillage),
	puis donne la matière « Mouth » aux faces creusées (celles dans le volume)."""
	mod = obj.modifiers.new("Carve", "BOOLEAN")
	mod.operation = "DIFFERENCE"
	mod.object = cutter
	mod.solver = "FLOAT"
	m.apply_modifiers(obj)
	bpy.data.objects.remove(cutter)
	obj.data.materials.append(m.material("Mouth"))
	slot = len(obj.data.materials) - 1
	for poly in obj.data.polygons:
		c = obj.matrix_world @ poly.center
		inside = min(sum(((c[i] - bc[i]) / br[i]) ** 2 for i in range(3)) for bc, br in blobs)
		if inside < 1.2 or also(c):  # creusé, ou au fond de la bouche d'origine
			poly.material_index = slot


def pca_axis(pts):
	c = pts.mean(axis=0)
	_, _, vt = np.linalg.svd(pts - c)
	return vt[0]


# ---------------------------------------------------------------- construction


def load_base(source):
	m.reset_scene()
	bpy.ops.import_scene.gltf(filepath=source)
	meshes = sorted((o for o in bpy.context.scene.objects if o.type == "MESH"), key=lambda o: -len(o.data.vertices))
	body, shorts = meshes[0], meshes[1]  # le corps, et le short (le corps est creux dessous)
	for o in (body, shorts):
		# Sort de la hiérarchie importée en gardant la position.
		mw = o.matrix_world.copy()
		o.parent = None
		o.matrix_world = mw
		m.activate(o)
		bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
	for o in list(bpy.context.scene.objects):
		if o.type != "MESH":
			bpy.data.objects.remove(o)
	body.name = "Body"
	shorts.name = "Shorts"
	vs = world_verts(body)
	zmin, zmax = vs[:, 2].min(), vs[:, 2].max()
	scale = HEIGHT / (zmax - zmin)
	center = vs.mean(axis=0)

	def to_studs(x_cm, y_cm, z_cm):
		return hunch(((x_cm - center[0]) * scale, (y_cm - center[1]) * scale, (z_cm - zmin) * scale))

	for o in (body, shorts):
		for v in o.data.vertices:
			v.co = to_studs(*v.co)
		o.data.update()
	return body, shorts, to_studs, scale


def build_head_details(body, to_studs):
	"""Bouche creusée et yeux. Renvoie la pièce « Face » (dents, gencives, yeux)."""
	parts = []
	mouth = to_studs(SRC_MOUTH_CM[0], 0, SRC_MOUTH_CM[1])
	mz = mouth.z
	def lip_y(x):
		return min(m.surface(body, (x, -8, mz + dz))[0].y for dz in (-0.07, -0.05, 0.05, 0.07))

	front_y = lip_y(0.0)
	m.MOUTH_C = (0.0, front_y + 0.02, mz)
	m.MOUTH_R = (0.2, 0.16, 0.1)
	m.DRIP_C = (0.0, front_y + 0.06, mz - 0.13)
	m.DRIP_R = (0.17, 0.25, 0.17)
	m.STREAKS = (26, 26, 2.0)
	m.VEINS = (9.0, 0.35)
	m.EYE_C = []

	# Yeux : un œil laiteux et mort, un petit œil luisant, enfoncés dans l'orbite.
	for k, (ex, ez) in enumerate(SRC_EYES_CM):
		e = to_studs(ex, 0, ez)
		p, n = m.surface(body, (e.x, -8, e.z))
		m.EYE_C.append((e.x, p.y + 0.06, e.z))
		if k == 0:
			parts.append(m.sphere("EyeGlow", p + Vector((0, 0.005, 0)), (0.025, 0.012, 0.025), "Glow", 12, 8))
			parts.append(m.sphere("SocketL", p + Vector((0, 0.02, 0)), (0.05, 0.02, 0.035), "Socket", 12, 8))
		else:
			parts.append(m.sphere("EyeMilky", p + Vector((0, 0.0, -0.005)), (0.045, 0.025, 0.038), "Milky"))
	m.EYE_R = (0.11, 0.2, 0.08)

	# Bouche : on relève la ligne du visage avant de creuser, pour poser les dents.
	front = {}
	for i in range(-10, 11):
		x = i * 0.0125
		front[i] = lip_y(x)

	half_w, half_h, droop = 0.13, 0.05, 0.035

	def edges(x):
		k = math.sqrt(max(0.0, 1 - (x / half_w) ** 2))
		d = droop * (x / half_w) ** 2  # coins tombants : grimace, pas sourire
		return mz + half_h * k - d, mz - 1.1 * half_h * k - d

	def arc(x, inset):
		i = max(-10, min(10, round(x / 0.0125)))
		return front[i] + inset

	cut = m.Sculpt()
	cut.blob((0, front_y + 0.09, mz), (half_w * 0.95, 0.14, half_h * 1.05))
	for s in (1, -1):
		cut.blob((s * half_w * 0.72, front_y + 0.09, mz - droop * 0.8), (half_w * 0.38, 0.12, half_h * 0.6))
	for _ in range(7):  # lèvres arrachées : bord irrégulier
		x = random.uniform(-half_w * 0.85, half_w * 0.85)
		top, bottom = edges(x)
		z = random.choice((top, bottom))
		cut.blob((x, front_y - 0.005, z), (random.uniform(0.015, 0.03), 0.05, random.uniform(0.012, 0.022)))
	cutter = cut.build("MouthCut", "Mouth", voxel=0.006, smooth=3, max_tris=4000)
	carve_open(body, cutter, cut.blobs, lambda c: (c.x / half_w) ** 2 + ((c.z - mz) / (half_h * 1.6)) ** 2 < 1 and c.y > arc(c.x, 0.03))

	for row in ("Up", "Down"):
		pts = []
		for i in range(13):
			x = -half_w * 0.8 + i * half_w * 1.6 / 12
			top, bottom = edges(x)
			pts.append(Vector((x, arc(x, 0.055), top + 0.003 if row == "Up" else bottom - 0.003)))
		for i, (a, b) in enumerate(zip(pts, pts[1:])):
			parts.append(m.cylinder(f"Gum{row}{i}", a, b, 0.016, "Gum", 8, smooth=True))
	for row, sign in (("Up", -1), ("Down", 1)):
		for i in range(10):
			x = -half_w * 0.75 + i * half_w * 1.5 / 9 + random.uniform(-0.003, 0.003)
			if random.random() < 0.18:
				continue  # dent manquante
			top, bottom = edges(x)
			root_z = (top - 0.002) if row == "Up" else (bottom + 0.002)
			length = random.uniform(0.032, 0.05) * (0.55 if random.random() < 0.15 else 1.0)
			if 0.05 < abs(x) < 0.08:
				length *= 1.3  # crocs
			root = Vector((x, arc(x, 0.04), root_z))
			tip = root + Vector((random.uniform(-0.005, 0.005), random.uniform(-0.007, 0.002), sign * length))
			bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=0.011, radius2=0.004, depth=(tip - root).length, location=(root + tip) / 2)
			tooth = bpy.context.object
			tooth.name = f"Tooth{row}{i}"
			tooth.rotation_mode = "QUATERNION"
			tooth.rotation_quaternion = Vector((0, 0, 1)).rotation_difference((tip - root).normalized())
			tooth.scale = (1.0, 0.7, 1.0)
			bpy.ops.object.transform_apply(rotation=True, scale=True)
			m.finish(tooth, "TeethDark" if random.random() < 0.25 else "Teeth", smooth=True)
			parts.append(tooth)
	return m.join("Face", parts)


def boundary_loops(obj):
	"""Sommets de bord (arêtes à une seule face) d'un maillage ouvert."""
	import bmesh

	bm = bmesh.new()
	bm.from_mesh(obj.data)
	pts = np.array([tuple(v.co) for v in bm.verts if any(e.is_boundary for e in v.link_edges)])
	bm.free()
	return pts


def build_clothes(body, shorts, to_studs):
	objs = []
	vs = world_verts(body)
	# Taille : le bord haut du short, ajusté par un plan incliné z = a + b·y.
	edge = boundary_loops(shorts)
	waist_pts = edge[edge[:, 2] > np.median(edge[:, 2])]
	waist_b, waist_a = np.polyfit(waist_pts[:, 1], waist_pts[:, 2], 1)

	def waist(y):
		return waist_a + waist_b * y

	ankle = to_studs(0, 0, 13).z
	hem = float(edge[:, 2].min())  # bas du short
	# Pantalon : le short, plus le bas des jambes gonflé jusqu'aux chevilles.
	m.finish(shorts, "Trousers")
	inflate(shorts, 0.04, smooth=2, noise=0.04, noise_size=0.18, thickness=0.03)
	legs = duplicate(body, "TrouserLegs")
	keep_vertices(legs, lambda c: ankle < c.z < hem + 0.35 and abs(c.x) < 1.45)
	m.finish(legs, "Trousers")
	inflate(legs, 0.17, smooth=8, noise=0.06, noise_size=0.18, thickness=0.03)
	pants = m.join("Trousers", [shorts, legs])
	objs.append(pants)

	# Ceinture : un tube qui suit le bord haut du pantalon.
	top = waist_pts  # bord haut du short d'origine (avant d'être gonflé)
	c = top.mean(axis=0)
	angles = np.arctan2(top[:, 1] - c[1], top[:, 0] - c[0])
	ring = []
	for k in range(36):  # un point par secteur, le plus à l'extérieur
		a0 = -math.pi + k * math.tau / 36
		sel = top[(angles >= a0) & (angles < a0 + math.tau / 36)]
		if len(sel):
			p = sel[np.argmax(np.hypot(sel[:, 0] - c[0], sel[:, 1] - c[1]))]
			d = Vector((p[0] - c[0], p[1] - c[1], 0)).normalized()
			ring.append(Vector(p) + d * 0.1 + Vector((0, 0, -0.06)))
	segs = [m.cylinder(f"Belt{k}", a_, b_, 0.055, "Belt", 8, smooth=True) for k, (a_, b_) in enumerate(zip(ring, ring[1:] + ring[:1]))]
	knots = [m.sphere(f"BeltKnot{k}", p, (0.055, 0.055, 0.055), "Belt", 8, 6) for k, p in enumerate(ring)]
	belt = m.join("Belt", segs + knots)
	front_pt = min(ring, key=lambda p: p.y)
	belt = m.join("Belt", [belt, m.box("Buckle", front_pt + Vector((0, -0.04, 0)), (0.18, 0.04, 0.14), "Metal")])
	objs.append(belt)
	pv = world_verts(pants)

	# Bottes : une enveloppe lisse autour des pieds (les orteils disparaissent),
	# un peu plus longue devant, semelle à plat.
	boot_top = to_studs(0, 0, 17).z
	feet = vs[vs[:, 2] < boot_top]
	sc = m.Sculpt()
	for i, p in enumerate(feet):
		if i % 2 == 0:
			sc.blob((p[0], p[1] - 0.03, max(p[2], 0.08)), 0.12)
	boots = sc.build("Boots", "Boots", voxel=0.03, smooth=10, lump=0.01, lump_size=0.1, max_tris=3000)
	for v in boots.data.vertices:
		v.co.z = max(v.co.z, 0.0)
	laces = []
	for s_ in (1, -1):
		foot = feet[feet[:, 0] * s_ > 0]
		fx = float(foot[:, 0].mean())
		fy = float(foot[:, 1].min())
		for i in range(4):
			z = 0.3 + i * 0.09
			y = m.surface(boots, (fx, -8, z))[0].y - 0.01
			laces.append(m.cylinder(f"Lace{s_}{i}", (fx - 0.09, y, z), (fx + 0.09, y, z + 0.02), 0.014, "Thread", 6))
	boots = m.join("Boots", [boots] + laces)
	objs.append(boots)

	# Chiffons au-dessus des bottes.
	for s, side in ((1, "Left"), (-1, "Right")):
		leg = pv[(pv[:, 0] * s > 0.05) & (pv[:, 2] < ankle + 0.8)]
		objs += wrap_limb(side + "LegWrap", leg, (0, 0, 1), [ankle + 0.15 + i * 0.13 for i in range(4)], 0.015, 0.15, "Rags")

	# Chiffons aux poignets : on suit l'axe de l'avant-bras.
	for s, side in ((1, "Left"), (-1, "Right")):
		arm = vs[(vs[:, 0] * s > 1.9) & (vs[:, 0] * s < 2.75) & (vs[:, 2] > 3.6) & (vs[:, 2] < 5.8)]
		axis = Vector(pca_axis(arm))
		if axis.x * s < 0:
			axis = -axis  # vers la main
		tmax = float((arm @ np.array(axis)).max())
		objs += wrap_limb(side + "Wrap", arm, axis, [tmax - 0.3 - i * 0.12 for i in range(5)], 0.012, 0.14, "Rags")
	return objs, belt, waist


def build_props(body, belt, waist, to_studs):
	props = []
	chin = to_studs(0, 0, 178).z
	# Sifflet sur un cordon autour du cou.
	pts = []
	for x, dz in ((0.2, 0.05), (0.2, -0.3), (0.12, -0.62), (0.0, -0.75)):
		p, n = m.surface(body, (x, -8, chin + dz))
		pts.append(p + n * 0.02)
	cord = []
	for i, (a, b) in enumerate(zip(pts, pts[1:])):
		for s in (1, -1):
			cord.append(m.cylinder(f"Cord{i}{s}", (s * a.x, a.y, a.z), (s * b.x, b.y, b.z), 0.014, "Thread", 6))
	end = pts[-1]
	whistle = m.cylinder("WhistleBody", end + Vector((-0.03, -0.04, -0.05)), end + Vector((0.15, -0.06, -0.08)), 0.05, "Metal", 12)
	props.append(m.join("Whistle", cord + [whistle]))
	# Badge et trousseau de clés accrochés à la ceinture, sur les côtés.
	bv = world_verts(belt)
	right = Vector(bv[bv[:, 0].argmin()])
	left = Vector(bv[bv[:, 0].argmax()])
	props.append(m.box("Badge", left + Vector((0.03, -0.05, -0.15)), (0.04, 0.3, 0.2), "Badge", rot=(0.1, 0, 0.2)))
	ring_c = right + Vector((-0.04, -0.05, -0.1))
	ring = m.torus("KeyRing", ring_c, 0.12, 0.02, "Metal", rot=(0, math.pi / 2, 0.5))
	keys = []
	for i in range(7):
		a = -0.6 + i * 0.2
		top = ring_c + Vector((-0.03, math.sin(a) * 0.1, -0.11))
		bottom = top + Vector((-0.02, math.sin(a) * 0.14, -0.3 - (i % 3) * 0.06))
		keys.append(m.cylinder(f"Key{i}", top, bottom, 0.018, "Metal", 6))
		keys.append(m.box(f"KeyBit{i}", bottom + Vector((0, 0.035, 0.05)), (0.025, 0.08, 0.06), "Metal"))
		keys.append(m.torus(f"KeyHead{i}", top + Vector((0, 0, -0.02)), 0.04, 0.012, "Metal", rot=(0, math.pi / 2, 0), seg=12))
	props.append(m.join("Keys", [ring] + keys))
	return props


def build(source):
	body, shorts, to_studs, _ = load_base(source)
	face = build_head_details(body, to_studs)
	# La peau est une matière peinte : elle doit être créée après avoir placé les repères.
	m.MATERIALS.pop("Skin", None)
	m.finish(body, "Skin", smooth=True)
	# Le creusement a ajouté la matière de la bouche : on la remet en dernière place.
	mouth_mat = m.material("Mouth")
	if mouth_mat.name not in body.data.materials:
		body.data.materials.append(mouth_mat)
	clothes, belt, waist = build_clothes(body, shorts, to_studs)
	props = build_props(body, belt, waist, to_studs)
	objs = [body, face] + clothes + props
	# Une pièce par type : plus simple à importer et à colorer dans Roblox.
	groups = {}
	for o in objs[2:]:
		key = o.name.rstrip("0123456789")
		for prefix in ("LeftLegWrap", "RightLegWrap", "LeftWrap", "RightWrap"):
			if o.name.startswith(prefix):
				key = prefix
		groups.setdefault(key, []).append(o)
	merged = [body, face]
	for key, group in groups.items():
		merged.append(m.join(key, group) if len(group) > 1 else group[0])
	return merged


def preview(folder):
	os.makedirs(folder, exist_ok=True)
	m.setup_render()
	mc = Vector(m.MOUTH_C)
	m.render_view(os.path.join(folder, "moui_face.png"), (-4, -15, 4.8), (0, 0, 4.2), 35)
	m.render_view(os.path.join(folder, "moui_profil.png"), (15, -0.6, 4.8), (0, -0.3, 4.2), 38)
	m.render_view(os.path.join(folder, "moui_dos.png"), (4, 13, 5.5), (0, 0, 4.2), 38)
	m.render_view(os.path.join(folder, "moui_torse.png"), (-1.4, -6.5, 6.4), (0, -0.5, 5.7), 45)
	m.render_view(os.path.join(folder, "moui_visage.png"), tuple(mc + Vector((-0.45, -2.4, 0.3))), tuple(mc + Vector((0, 0, 0.15))), 75)
	refs = m.make_player_reference()
	m.render_view(os.path.join(folder, "moui_taille.png"), (4, -17, 5), (2, 0, 4), 38)
	for o in refs:
		bpy.data.objects.remove(o)


def main():
	argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
	parser = argparse.ArgumentParser()
	parser.add_argument("--source", required=True)
	parser.add_argument("--preview")
	parser.add_argument("--export")
	parser.add_argument("--no-bake", action="store_true")
	args = parser.parse_args(argv)

	objs = build(os.path.abspath(args.source))
	m.count_tris(objs)
	if not args.no_bake:
		m.TEXTURE_SIZE["Body"] = 2048
		m.TEXTURE_SIZE["Trousers"] = 2048
		m.TEXTURE_SIZE["Boots"] = 1024
		out = os.path.dirname(os.path.abspath(args.export)) if args.export else (args.preview or ".")
		m.bake_textures(objs, os.path.join(out, "textures"))
	if args.export:
		os.makedirs(os.path.dirname(os.path.abspath(args.export)), exist_ok=True)
		m.deselect()
		for o in objs:
			o.select_set(True)
		bpy.ops.export_scene.fbx(
			filepath=args.export,
			use_selection=True,
			apply_scale_options="FBX_SCALE_UNITS",
			axis_forward="-Z",
			axis_up="Y",
			mesh_smooth_type="FACE",
			path_mode="COPY",
			embed_textures=True,
		)
		print("FBX exporté :", args.export)
	if args.preview:
		preview(args.preview)
		print("Aperçus :", args.preview)


if __name__ == "__main__":
	main()
