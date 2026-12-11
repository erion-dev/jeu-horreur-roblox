"""
Sculpte et peint Moui Barley, le surveillant monstrueux de l'internat, dans Blender.

Design original : une brute immense, voûtée et grasse (~8 studs, un joueur en fait 5),
torse nu, gros ventre qui pend par-dessus la ceinture, chair molle, peau marbrée et
crasseuse. Pantalon de travail large et taché, chiffons enroulés aux poignets et aux
chevilles, grosses bottes. Crâne chauve cabossé, un œil laiteux et mort, un petit œil luisant, bouche
ouverte en grimace aux lèvres arrachées, dents jaunies et cassées.
Sifflet au cou, badge et trousseau de clés (celles des cages) à la ceinture.

Le corps est découpé en parties nommées comme un rig R15 (Head, UpperTorso,
LowerTorso, LeftUpperArm…) pour l'animer dans Roblox avec des Motor6D. Les
accessoires (dents, sifflet, clés…) sont des pièces séparées à souder.

Les grandes parties reçoivent une texture peinte (matériau procédural « cuit » dans
une image) : marbrures, veines, crasse, taches. Les petites pièces gardent une
couleur unie.

Unités : 1 unité Blender = 1 stud. À l'import dans Studio, choisir l'unité « Stud ».

Usage :
    python3 tools/gen_moui_barley.py [--preview <dossier>] [--export <fichier.fbx>]
    (les textures sont écrites dans le dossier « textures » à côté du FBX)
"""

import argparse
import math
import os
import random
import sys

import bpy
from mathutils import Vector

random.seed(7)

# ---------------------------------------------------------------- couleurs
# Valeurs sRGB (0-255), converties en linéaire pour Blender.

COLORS = {
	"Skin": (196, 176, 150),
	"Trousers": (92, 84, 70),
	"Boots": (52, 38, 28),
	"Rags": (150, 140, 118),
	"Belt": (40, 28, 20),
	"Metal": (150, 138, 105),
	"Dark": (12, 6, 6),
	"Milky": (178, 180, 158),
	"Glow": (255, 214, 110),
	"Badge": (190, 184, 160),
	"Thread": (40, 24, 20),
	"Nail": (70, 58, 40),
	"Scar": (120, 60, 56),
	"Glass": (150, 170, 165),
	"Mouth": (60, 20, 22),
	"Socket": (34, 20, 18),
	"Nipple": (150, 104, 92),
	"Teeth": (196, 180, 134),
	"TeethDark": (128, 104, 66),
	"Gum": (138, 56, 54),
}

# Repères du visage pour la peinture de la peau (chair à vif autour de la bouche,
# coulures jusqu'au menton, orbites sombres). Modifiables par un autre script.
MOUTH_C = (0.0, -1.74, 6.6)
MOUTH_R = (0.36, 0.3, 0.2)
DRIP_C = (0.0, -1.62, 6.3)
DRIP_R = (0.32, 0.45, 0.35)
EYE_C = [(0.2, -1.5, 6.92), (-0.2, -1.5, 6.92)]
EYE_R = (0.3, 0.5, 0.22)
STREAKS = (14, 14, 1.2)
VEINS = (5.0, 0.7)  # taille du motif, intensité
EYE_RIMS = []  # [(centre, rayons)] : paupières rougies autour des yeux

# Parties peintes : type de matière -> taille de la texture.
PAINTED = {"Skin", "Trousers", "Boots", "Rags", "Belt"}

MATERIALS = {}


def to_linear(c):
	c = c / 255
	return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def lin(rgb):
	return (*(to_linear(c) for c in rgb), 1.0)


class Nodes:
	"""Petit assistant pour écrire des matériaux procéduraux."""

	def __init__(self, mat):
		self.tree = mat.node_tree
		self.n = self.tree.nodes
		self.l = self.tree.links
		self.pos = self.n.new("ShaderNodeNewGeometry").outputs["Position"]

	def noise(self, scale, detail=4.0, rough=0.55, distortion=0.0, w=0.0):
		t = self.n.new("ShaderNodeTexNoise")
		t.noise_dimensions = "4D"
		t.inputs["Scale"].default_value = scale
		t.inputs["Detail"].default_value = detail
		t.inputs["Roughness"].default_value = rough
		t.inputs["Distortion"].default_value = distortion
		t.inputs["W"].default_value = w
		self.l.new(self.pos, t.inputs["Vector"])
		return t.outputs["Fac"]

	def voronoi(self, scale, w=0.0):
		t = self.n.new("ShaderNodeTexVoronoi")
		t.voronoi_dimensions = "4D"
		t.inputs["Scale"].default_value = scale
		t.inputs["W"].default_value = w
		self.l.new(self.pos, t.inputs["Vector"])
		return t.outputs["Distance"]

	def ramp(self, src, stops):
		"""stops : [(position, valeur 0-1)] -> facteur."""
		r = self.n.new("ShaderNodeValToRGB")
		els = r.color_ramp.elements
		while len(els) < len(stops):
			els.new(0.5)
		for e, (p, v) in zip(els, stops):
			e.position = p
			e.color = (v, v, v, 1)
		self.l.new(src, r.inputs["Fac"])
		return r.outputs["Color"]

	def ellipse(self, center, radii):
		"""Distance « normalisée » au centre d'un ellipsoïde (1 = sur son bord)."""
		sub = self.n.new("ShaderNodeVectorMath")
		sub.operation = "SUBTRACT"
		self.l.new(self.pos, sub.inputs[0])
		sub.inputs[1].default_value = center
		mul = self.n.new("ShaderNodeVectorMath")
		mul.operation = "MULTIPLY"
		self.l.new(sub.outputs["Vector"], mul.inputs[0])
		mul.inputs[1].default_value = tuple(1 / r for r in radii)
		ln = self.n.new("ShaderNodeVectorMath")
		ln.operation = "LENGTH"
		self.l.new(mul.outputs["Vector"], ln.inputs[0])
		return ln.outputs["Value"]

	def streaks(self, scale_xyz, detail=4.0):
		"""Bruit étiré (coulures verticales quand Z est peu agrandi)."""
		mp = self.n.new("ShaderNodeMapping")
		self.l.new(self.pos, mp.inputs["Vector"])
		mp.inputs["Scale"].default_value = scale_xyz
		t = self.n.new("ShaderNodeTexNoise")
		t.inputs["Scale"].default_value = 1.0
		t.inputs["Detail"].default_value = detail
		self.l.new(mp.outputs["Vector"], t.inputs["Vector"])
		return t.outputs["Fac"]

	def multiply(self, a, b):
		m = self.n.new("ShaderNodeMath")
		m.operation = "MULTIPLY"
		self.l.new(a, m.inputs[0])
		self.l.new(b, m.inputs[1])
		return m.outputs[0]

	def mix(self, fac, a, b, strength=1.0):
		m = self.n.new("ShaderNodeMix")
		m.data_type = "RGBA"
		if strength != 1.0:
			mul = self.n.new("ShaderNodeMath")
			mul.operation = "MULTIPLY"
			mul.inputs[1].default_value = strength
			self.l.new(fac, mul.inputs[0])
			fac = mul.outputs[0]
		self.l.new(fac, m.inputs[0])
		for sock, val in ((m.inputs[6], a), (m.inputs[7], b)):
			if isinstance(val, tuple):
				sock.default_value = lin(val)
			else:
				self.l.new(val, sock)
		return m.outputs[2]

	def output(self, color, roughness=0.8):
		bsdf = self.n["Principled BSDF"]
		self.l.new(color, bsdf.inputs["Base Color"])
		bsdf.inputs["Roughness"].default_value = roughness


def painted_material(name):
	mat = bpy.data.materials.new(name)
	g = Nodes(mat)
	if name == "Skin":
		blotch = g.ramp(g.noise(1.6, 5), [(0.38, 0), (0.68, 1)])
		c = g.mix(blotch, (184, 168, 140), (170, 122, 106))  # peau pâle, plaques irritées
		bruise = g.ramp(g.noise(0.9, 3, w=3.0), [(0.62, 0), (0.75, 1)])
		c = g.mix(bruise, c, (140, 118, 132), 0.6)  # zones violacées
		veins = g.ramp(g.noise(VEINS[0], 8, 0.6, distortion=0.4, w=1.0), [(0.485, 0), (0.5, 1), (0.515, 0)])
		c = g.mix(veins, c, (100, 96, 128), VEINS[1])  # veines
		spots = g.ramp(g.voronoi(22, w=2.0), [(0.0, 1), (0.12, 0)])
		c = g.mix(spots, c, (150, 96, 84), 0.4)  # boutons, taches
		dirt = g.ramp(g.noise(1.1, 6, w=5.0), [(0.4, 0), (0.72, 1)])
		c = g.mix(dirt, c, (92, 80, 60), 0.85)  # crasse
		stain = g.ramp(g.noise(2.4, 8, 0.7, w=7.0), [(0.6, 0), (0.64, 1)])
		c = g.mix(stain, c, (86, 30, 24), 0.85)  # taches séchées
		raw = g.ramp(g.ellipse(MOUTH_C, MOUTH_R), [(0.75, 1), (1.0, 0)])
		torn = g.ramp(g.noise(9.0, 4, w=11.0), [(0.3, 0), (0.6, 1)])
		c = g.mix(g.multiply(raw, torn), c, (118, 42, 38))  # lèvres arrachées, chair à vif
		for eye in EYE_C:
			sunk = g.ramp(g.ellipse(eye, EYE_R), [(0.65, 1), (1.0, 0)])
			c = g.mix(sunk, c, (58, 38, 34), 0.9)  # orbites creuses et sombres
		for center, radii in EYE_RIMS:
			rim = g.ramp(g.ellipse(center, radii), [(0.0, 1), (1.0, 0)])
			c = g.mix(rim, c, (150, 64, 60), 0.75)  # paupières rouges et irritées
		region = g.ramp(g.ellipse(DRIP_C, DRIP_R), [(0.5, 1), (1.0, 0)])
		drips = g.ramp(g.streaks(STREAKS), [(0.55, 0), (0.62, 1)])
		c = g.mix(g.multiply(region, drips), c, (80, 22, 20), 0.9)  # coulures séchées
		g.output(c, 0.55)
	elif name == "Trousers":
		weave = g.ramp(g.noise(40, 2), [(0.3, 0), (0.7, 1)])
		c = g.mix(weave, (96, 88, 72), (80, 72, 58))
		dirt = g.ramp(g.noise(1.3, 6, w=2.0), [(0.45, 0), (0.75, 1)])
		c = g.mix(dirt, c, (52, 46, 36), 0.85)
		wear = g.ramp(g.noise(3.0, 6, w=4.0), [(0.68, 0), (0.74, 1)])
		c = g.mix(wear, c, (130, 122, 104), 0.6)  # usure claire
		stain = g.ramp(g.noise(2.0, 8, 0.7, w=9.0), [(0.66, 0), (0.7, 1)])
		c = g.mix(stain, c, (70, 26, 20), 0.8)
		g.output(c, 0.9)
	elif name == "Boots":
		scuff = g.ramp(g.noise(6.0, 6), [(0.6, 0), (0.75, 1)])
		c = g.mix(scuff, (54, 40, 30), (100, 84, 66), 0.7)
		mud = g.ramp(g.noise(2.0, 5, w=3.0), [(0.5, 0), (0.7, 1)])
		c = g.mix(mud, c, (70, 58, 40), 0.7)
		g.output(c, 0.6)
	elif name == "Rags":
		weave = g.ramp(g.noise(30, 2), [(0.3, 0), (0.7, 1)])
		c = g.mix(weave, (160, 150, 126), (132, 122, 100))
		dirt = g.ramp(g.noise(2.0, 6), [(0.4, 0), (0.7, 1)])
		c = g.mix(dirt, c, (90, 78, 58), 0.8)
		stain = g.ramp(g.noise(3.0, 8, 0.7, w=4.0), [(0.58, 0), (0.64, 1)])
		c = g.mix(stain, c, (96, 34, 26), 0.85)
		g.output(c, 0.95)
	elif name == "Belt":
		crack = g.ramp(g.noise(12.0, 8), [(0.55, 0), (0.7, 1)])
		c = g.mix(crack, (44, 30, 22), (82, 64, 48), 0.6)
		g.output(c, 0.5)
	return mat


def material(name):
	if name in MATERIALS:
		return MATERIALS[name]
	if name in PAINTED:
		mat = painted_material(name)
	else:
		mat = bpy.data.materials.new(name)
		bsdf = mat.node_tree.nodes["Principled BSDF"]
		col = lin(COLORS[name])
		bsdf.inputs["Base Color"].default_value = col
		bsdf.inputs["Roughness"].default_value = 0.8
		if name == "Metal":
			bsdf.inputs["Metallic"].default_value = 0.8
			bsdf.inputs["Roughness"].default_value = 0.45
		if name == "Glass":
			bsdf.inputs["Alpha"].default_value = 0.35
			bsdf.inputs["Roughness"].default_value = 0.1
		if name == "Milky":
			bsdf.inputs["Roughness"].default_value = 0.25
		if name == "Glow":
			bsdf.inputs["Emission Color"].default_value = col
			bsdf.inputs["Emission Strength"].default_value = 8.0
	MATERIALS[name] = mat
	return mat


# ---------------------------------------------------------------- outils


def reset_scene():
	bpy.ops.wm.read_factory_settings(use_empty=True)


def deselect():
	for o in bpy.context.selected_objects:
		o.select_set(False)


def activate(obj):
	deselect()
	obj.select_set(True)
	bpy.context.view_layer.objects.active = obj


def finish(obj, mat_name, smooth=True):
	obj.data.materials.clear()
	obj.data.materials.append(material(mat_name))
	for p in obj.data.polygons:
		p.use_smooth = smooth
	return obj


def apply_modifiers(obj):
	activate(obj)
	for mod in list(obj.modifiers):
		bpy.ops.object.modifier_apply(modifier=mod.name)


class Sculpt:
	"""Volume organique : une union d'ellipsoïdes et de « capsules » effilées,
	fusionnée par un remaillage en voxels puis lissée, bosselée et allégée."""

	def __init__(self):
		self.blobs = []

	def blob(self, center, radii):
		r = radii if isinstance(radii, (tuple, list)) else (radii, radii, radii)
		self.blobs.append((Vector(center), Vector(r)))
		return self

	def tube(self, points, squash=(1.0, 1.0)):
		"""Capsule effilée le long de points [(position, rayon), …]."""
		for (a, ra), (b, rb) in zip(points, points[1:]):
			a, b = Vector(a), Vector(b)
			steps = max(2, int((b - a).length / (min(ra, rb) * 0.3)) + 1)
			for i in range(steps + 1):
				t = i / steps
				r = ra + (rb - ra) * t
				self.blob(a.lerp(b, t), (r * squash[0], r * squash[1], r))
		return self

	def build(self, name, mat_name, voxel=0.05, smooth=6, lump=0.0, lump_size=0.3, fine=0.0, max_tris=4000):
		objs = []
		for c, r in self.blobs:
			bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, location=c)
			o = bpy.context.object
			o.scale = r
			objs.append(o)
		deselect()
		for o in objs:
			o.select_set(True)
		bpy.context.view_layer.objects.active = objs[0]
		bpy.ops.object.transform_apply(scale=True)
		bpy.ops.object.join()
		obj = bpy.context.object
		obj.name = name
		obj.data.remesh_voxel_size = voxel
		bpy.ops.object.voxel_remesh()
		sm = obj.modifiers.new("Smooth", "SMOOTH")
		sm.factor = 0.8
		sm.iterations = smooth
		for i, (strength, size) in enumerate(((lump, lump_size), (fine, lump_size * 0.25))):
			if strength <= 0:
				continue
			tex = bpy.data.textures.new(f"{name}Lumps{i}", "CLOUDS")
			tex.noise_scale = size
			tex.noise_depth = 3
			d = obj.modifiers.new(f"Lumps{i}", "DISPLACE")
			d.texture = tex
			d.texture_coords = "GLOBAL"
			d.strength = strength
			d.mid_level = 0.5
		apply_modifiers(obj)
		tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
		if tris > max_tris:
			dec = obj.modifiers.new("Decimate", "DECIMATE")
			dec.ratio = max_tris / tris
			apply_modifiers(obj)
		return finish(obj, mat_name)


def sphere(name, loc, scale, mat_name, segments=20, rings=12):
	bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=rings, location=loc)
	obj = bpy.context.object
	obj.name = name
	obj.scale = scale
	bpy.ops.object.transform_apply(scale=True)
	return finish(obj, mat_name)


def cylinder(name, a, b, radius, mat_name, verts=10, smooth=False):
	a, b = Vector(a), Vector(b)
	d = b - a
	bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=d.length, location=(a + b) / 2)
	obj = bpy.context.object
	obj.name = name
	obj.rotation_mode = "QUATERNION"
	obj.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d.normalized())
	bpy.ops.object.transform_apply(rotation=True)
	return finish(obj, mat_name, smooth)


def torus(name, loc, major, minor, mat_name, rot=(0, 0, 0), scale=(1, 1, 1), seg=32):
	bpy.ops.mesh.primitive_torus_add(location=loc, major_radius=major, minor_radius=minor, major_segments=seg, minor_segments=8)
	obj = bpy.context.object
	obj.name = name
	obj.rotation_euler = rot
	obj.scale = scale
	bpy.ops.object.transform_apply(rotation=True, scale=True)
	return finish(obj, mat_name)


def box(name, loc, size, mat_name, rot=(0, 0, 0)):
	bpy.ops.mesh.primitive_cube_add(location=loc)
	obj = bpy.context.object
	obj.name = name
	obj.scale = (size[0] / 2, size[1] / 2, size[2] / 2)
	obj.rotation_euler = rot
	bpy.ops.object.transform_apply(rotation=True, scale=True)
	return finish(obj, mat_name, smooth=False)


def join(name, objs):
	deselect()
	for o in objs:
		o.select_set(True)
	bpy.context.view_layer.objects.active = objs[0]
	bpy.ops.object.join()
	obj = bpy.context.object
	obj.name = name
	return obj


def surface(obj, origin, direction=(0, 1, 0)):
	"""Point de la surface de obj touché par un rayon (pour poser les détails sur la peau)."""
	bpy.context.view_layer.update()
	inv = obj.matrix_world.inverted()
	hit, loc, normal, _ = obj.ray_cast(inv @ Vector(origin), (inv.to_3x3() @ Vector(direction)).normalized())
	if not hit:
		raise RuntimeError(f"Pas de surface sur {obj.name} depuis {origin}")
	return obj.matrix_world @ loc, (obj.matrix_world.to_3x3() @ normal).normalized()


def on_face(head, x, z):
	return surface(head, (x, -6, z), (0, 1, 0))


def wraps(name, center_fn, radius_fn, z0, z1, mat_name, count=5, thickness=0.07):
	"""Bandes de chiffon enroulées autour d'un membre, un peu de travers."""
	rings = []
	for i in range(count):
		t = i / max(1, count - 1)
		z = z0 + (z1 - z0) * t
		c = center_fn(z)
		r = radius_fn(z)
		tilt = (random.uniform(-0.25, 0.25), random.uniform(-0.25, 0.25), 0)
		rings.append(band(f"{name}{i}", c, r + thickness, 0.16, thickness * 0.5, mat_name, tilt))
	# Un bout de chiffon qui pend.
	c = center_fn(z0)
	r = radius_fn(z0)
	rings.append(box(f"{name}Tail", c + Vector((r * 0.7, -r * 0.4, -0.18)), (0.12, 0.03, 0.4), mat_name, rot=(0.2, 0.3, 0.6)))
	return rings


def band(name, loc, radius, width, thickness, mat_name, rot):
	"""Bande de tissu : un anneau plat (cylindre ouvert épaissi), un peu froissé."""
	bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=radius, depth=width, location=loc, end_fill_type="NOTHING")
	obj = bpy.context.object
	obj.name = name
	obj.rotation_euler = rot
	for v in obj.data.vertices:
		k = random.uniform(0.97, 1.04)
		v.co.x *= k
		v.co.y *= k
	sol = obj.modifiers.new("Thick", "SOLIDIFY")
	sol.thickness = thickness
	apply_modifiers(obj)
	bpy.ops.object.transform_apply(rotation=True)
	return finish(obj, mat_name)


def along(a, b):
	"""Fonction z -> position sur le segment a-b (pour suivre un membre)."""
	a, b = Vector(a), Vector(b)

	def f(z):
		t = (z - a.z) / (b.z - a.z) if b.z != a.z else 0
		return a.lerp(b, max(0.0, min(1.0, t)))

	return f


def lerp_r(za, ra, zb, rb):
	def f(z):
		t = (z - za) / (zb - za)
		return ra + (rb - ra) * max(0.0, min(1.0, t))

	return f


# ---------------------------------------------------------------- corps
# Repère : Z vers le haut, Moui regarde vers -Y. Il est voûté : le haut du
# corps et la tête partent vers l'avant. Les parties se chevauchent aux
# articulations pour qu'aucun trou n'apparaisse quand il bouge.

SHOULDER_X = 1.42


def build_upper_torso():
	# Torse nu, gras et mou : ventre énorme qui pend, seins tombants, poignées
	# d'amour, dos rond et nuque épaisse. Peu de muscles visibles.
	s = Sculpt()
	s.blob((0, -0.85, 3.85), (0.95, 0.75, 0.55))  # bas du ventre qui pend sur la ceinture
	s.blob((0, -0.7, 4.3), (1.18, 1.12, 0.85))  # gros ventre qui avance
	s.blob((0, -0.35, 4.85), (1.15, 0.95, 0.6))  # haut du ventre
	for x in (1, -1):
		s.blob((x * 0.85, -0.05, 4.05), (0.4, 0.6, 0.45))  # poignées d'amour
		s.blob((x * 0.5, -0.92, 5.02), (0.44, 0.3, 0.32))  # seins tombants
	s.blob((0, 0.0, 3.85), (1.0, 0.75, 0.45))  # bas du dos
	s.blob((0, -0.25, 5.3), (1.15, 0.78, 0.6))  # poitrine
	s.blob((0, 0.2, 5.25), (1.05, 0.72, 0.8))  # dos rond
	s.blob((0, 0.1, 5.9), (0.82, 0.62, 0.45))  # bosse de graisse sur la nuque
	for x in (1, -1):
		s.tube([((0, -0.3, 6.1), 0.46), ((x * 1.15, -0.25, 5.8), 0.42)])  # épaules tombantes
		s.blob((x * SHOULDER_X, -0.3, 5.6), (0.44, 0.47, 0.47))
	torso = s.build("UpperTorso", "Skin", voxel=0.04, smooth=16, lump=0.025, lump_size=0.6, fine=0.01, max_tris=6000)
	return torso


def build_torso_details(torso):
	parts = []
	# Nombril enfoncé dans le ventre.
	p, n = surface(torso, (0.05, -6, 4.35))
	parts.append(sphere("Navel", p + n * -0.01, (0.06, 0.03, 0.08), "Mouth", 12, 8))
	# Tétons.
	for x in (0.52, -0.52):
		p, n = surface(torso, (x, -6, 4.95))
		parts.append(sphere("Nipple", p - n * 0.01, (0.05, 0.025, 0.05), "Nipple", 12, 8))
	return join("TorsoDetails", parts)


def build_lower_torso():
	# Bassin dans le pantalon, taille haute cachée sous le ventre.
	s = Sculpt()
	s.blob((0, 0.05, 3.4), (1.0, 0.8, 0.55))
	s.blob((0, -0.05, 3.75), (1.02, 0.82, 0.4))
	return s.build("LowerTorso", "Trousers", voxel=0.05, lump=0.04, fine=0.01, max_tris=2000)


def build_belt():
	belt = torus("BeltStrap", (0, -0.05, 3.62), 1.05, 0.075, "Belt", scale=(1, 0.86, 1), seg=40)
	return belt


def build_head():
	# Crâne chauve et cabossé, nuque grasse, double menton, mâchoire lourde.
	s = Sculpt()
	s.tube([((0, -0.45, 6.15), 0.5), ((0, -0.9, 6.6), 0.42)])  # cou épais et gras
	s.blob((0, -0.6, 6.4), (0.55, 0.45, 0.3))  # bourrelet de nuque
	s.blob((0, -1.15, 7.0), (0.5, 0.55, 0.58))  # crâne
	s.blob((0.12, -1.05, 7.35), (0.38, 0.42, 0.3))  # bosse du crâne, décalée
	s.blob((0, -1.38, 6.58), (0.45, 0.4, 0.33))  # mâchoire lourde, un peu tombante
	s.blob((0, -1.35, 6.4), (0.42, 0.36, 0.2))  # double menton
	for x in (1, -1):
		s.blob((x * 0.3, -1.42, 6.72), (0.2, 0.2, 0.17))  # bajoues
	s.blob((0, -1.56, 7.06), (0.36, 0.12, 0.1))  # arcades
	s.blob((0, -1.7, 6.88), (0.08, 0.1, 0.12))  # nez écrasé
	s.blob((0.06, -1.58, 6.88), (0.13, 0.1, 0.07))
	s.blob((-0.06, -1.58, 6.88), (0.13, 0.1, 0.07))
	for x in (1, -1):
		s.blob((x * 0.5, -1.1, 6.95), (0.06, 0.13, 0.17))  # oreilles
	return s.build("Head", "Skin", voxel=0.022, smooth=6, lump=0.025, lump_size=0.15, fine=0.006, max_tris=6000)


def carve(obj, cutter):
	"""Creuse cutter dans obj ; les faces creusées prennent la matière de cutter."""
	mod = obj.modifiers.new("Carve", "BOOLEAN")
	mod.operation = "DIFFERENCE"
	mod.object = cutter
	mod.solver = "EXACT"
	mod.material_mode = "TRANSFER"
	apply_modifiers(obj)
	bpy.data.objects.remove(cutter)


def mouth_top(x):
	"""Bord haut et bas de l'ouverture de la bouche à l'abscisse x (coins tombants)."""
	k = math.sqrt(max(0.0, 1 - (x / 0.27) ** 2))
	drop = 0.06 * (x / 0.27) ** 2  # les coins descendent : grimace, pas sourire
	return MOUTH_C[2] + 0.1 * k - drop, MOUTH_C[2] - 0.11 * k - drop


def build_face(head):
	"""Yeux et bouche. La bouche est creusée dans la tête ; dents et gencives sont
	des pièces séparées, soudées à la tête dans Roblox."""
	parts = []
	eyes = {}
	for name, x in (("L", 0.2), ("R", -0.2)):
		p, n = on_face(head, x, 6.93)
		eyes[name] = p
		parts.append(sphere("Socket" + name, p + Vector((0, 0.02, 0)), (0.1, 0.04, 0.075), "Socket"))
	# Œil gauche : petit point luisant au fond de l'orbite.
	parts.append(sphere("EyeGlow", eyes["L"] + Vector((0, -0.01, 0)), (0.04, 0.02, 0.04), "Glow", 12, 8))
	# Œil droit : gonflé, laiteux, mort.
	parts.append(sphere("EyeMilky", eyes["R"] + Vector((0, 0.0, -0.01)), (0.085, 0.045, 0.075), "Milky"))

	# Ligne de la bouche sur le visage intact (avant de creuser) : sert à poser les dents.
	front = {}
	for i in range(-10, 11):
		x = i * 0.02
		front[i] = on_face(head, x, MOUTH_C[2])[0].y

	# Bouche ouverte : une cavité grimaçante aux coins tombants et aux bords déchirés.
	cut = Sculpt()
	y0 = MOUTH_C[1]
	cut.blob((0, y0 + 0.14, MOUTH_C[2]), (0.25, 0.24, 0.11))
	for x in (1, -1):
		cut.blob((x * 0.19, y0 + 0.14, MOUTH_C[2] - 0.05), (0.1, 0.2, 0.065))
	for _ in range(7):  # lèvres arrachées : bord irrégulier
		x = random.uniform(-0.22, 0.22)
		top, bottom = mouth_top(x)
		z = random.choice((top, bottom)) + random.uniform(-0.01, 0.01)
		cut.blob((x, y0 - 0.01, z), (random.uniform(0.03, 0.06), 0.08, random.uniform(0.025, 0.045)))
	cutter = cut.build("MouthCut", "Mouth", voxel=0.012, smooth=3, max_tris=4000)
	carve(head, cutter)

	# Gencives à vif et dents jaunies, cassées, pointues ; il en manque.
	def arc(x, inset):
		i = max(-10, min(10, round(x / 0.02)))
		return front[i] + inset

	for row in ("Up", "Down"):
		pts = []
		for i in range(13):
			x = -0.21 + i * 0.035
			top, bottom = mouth_top(x)
			z = top + 0.005 if row == "Up" else bottom - 0.005
			pts.append(Vector((x, arc(x, 0.1), z)))
		for i, (a, b) in enumerate(zip(pts, pts[1:])):
			parts.append(cylinder(f"Gum{row}{i}", a, b, 0.035, "Gum", 8, smooth=True))
	for row, sign in (("Up", -1), ("Down", 1)):
		for i in range(10):
			x = -0.19 + i * 0.042 + random.uniform(-0.006, 0.006)
			if random.random() < 0.18:
				continue  # dent manquante
			top, bottom = mouth_top(x)
			root_z = (top - 0.005) if row == "Up" else (bottom + 0.005)
			length = random.uniform(0.07, 0.12) * (0.55 if random.random() < 0.15 else 1.0)  # parfois cassée
			if abs(x) > 0.1 and abs(x) < 0.16:
				length *= 1.3  # crocs
			root = Vector((x, arc(x, 0.075), root_z))
			tip = root + Vector((random.uniform(-0.012, 0.012), random.uniform(-0.015, 0.005), sign * length))
			bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=0.024, radius2=0.008, depth=(tip - root).length, location=(root + tip) / 2)
			tooth = bpy.context.object
			tooth.name = f"Tooth{row}{i}"
			tooth.rotation_mode = "QUATERNION"
			tooth.rotation_quaternion = Vector((0, 0, 1)).rotation_difference((tip - root).normalized())
			tooth.scale = (1.0, 0.7, 1.0)
			bpy.ops.object.transform_apply(rotation=True, scale=True)
			finish(tooth, "TeethDark" if random.random() < 0.25 else "Teeth", smooth=True)
			parts.append(tooth)
	return join("Face", parts)


def build_arm(side):
	s = side  # +1 = gauche (Left), -1 = droite (Right)
	pre = "Left" if s > 0 else "Right"
	sh = (s * SHOULDER_X, -0.3, 5.6)
	elbow = (s * 1.82, -0.5, 4.25)
	wrist = (s * 1.95, -0.85, 3.0)
	# Bras mou : peu de muscle, gras qui pend sous le bras.
	up = Sculpt().tube([(sh, 0.46), ((s * 1.66, -0.4, 4.95), 0.44), (elbow, 0.36)])
	up.blob((s * 1.72, -0.25, 4.85), (0.36, 0.36, 0.45))  # gras sous le bras
	upper = up.build(pre + "UpperArm", "Skin", voxel=0.04, lump=0.04, lump_size=0.2, fine=0.01, max_tris=2500)
	lo = Sculpt().tube([(elbow, 0.34), ((s * 1.9, -0.66, 3.85), 0.34), (wrist, 0.23)], squash=(1.0, 0.88))
	lower = lo.build(pre + "LowerArm", "Skin", voxel=0.035, lump=0.03, lump_size=0.15, fine=0.008, max_tris=2500)
	# Chiffons sales enroulés autour du poignet et de l'avant-bras.
	rags = wraps(pre + "Wrap", along(wrist, elbow), lerp_r(3.0, 0.23, 4.25, 0.34), 3.05, 3.65, "Rags", count=5)
	lower = join(pre + "LowerArm", [lower] + rags)
	hand = build_hand(pre, s, Vector(wrist))
	return upper, lower, hand


def build_hand(pre, s, wrist):
	"""Main énorme aux doigts trop longs et crochus, ongles noircis."""
	h = Sculpt()
	palm = wrist + Vector((s * 0.03, -0.1, -0.42))
	h.tube([(wrist, 0.22), (palm, 0.27)], squash=(1.0, 0.6))
	h.blob(palm + Vector((0, 0, -0.08)), (0.3, 0.36, 0.22))
	tips = []
	for off in (-0.27, -0.09, 0.09, 0.27):
		length = 0.95 - abs(off) * 1.3
		base = palm + Vector((s * 0.02, off, -0.25))
		mid = base + Vector((s * 0.04, off * 0.25 - 0.05, -length * 0.55))
		tip = mid + Vector((s * 0.01, -0.14, -length * 0.4))
		h.tube([(base, 0.07), (mid, 0.06), (tip, 0.042)])
		h.blob(mid, 0.07)
		tips.append((tip, (tip - mid).normalized()))
	tb = palm + Vector((-s * 0.2, -0.2, 0.0))
	tt = tb + Vector((-s * 0.08, -0.22, -0.32))
	h.tube([(palm + Vector((-s * 0.1, -0.08, 0.05)), 0.1), (tb, 0.085), (tt, 0.055)])
	tips.append((tt, (tt - tb).normalized()))
	hand = h.build(pre + "Hand", "Skin", voxel=0.02, smooth=4, lump=0.015, lump_size=0.1, max_tris=3500)
	nails = [cylinder(f"{pre}Nail{i}", t - d * 0.02, t + d * 0.08, 0.04, "Nail", 8, smooth=True) for i, (t, d) in enumerate(tips)]
	return hand, join(pre + "Nails", nails)


def build_leg(side):
	s = side
	pre = "Left" if s > 0 else "Right"
	hip = (s * 0.52, 0.05, 3.3)
	knee = (s * 0.68, -0.25, 1.85)
	ankle = (s * 0.72, 0.0, 0.55)
	# Pantalon de travail large, plis aux genoux.
	up = Sculpt().tube([(hip, 0.62), ((s * 0.64, -0.08, 2.6), 0.6), (knee, 0.5)])
	up.blob((s * 0.7, -0.4, 1.95), (0.42, 0.2, 0.25))  # genou qui déforme le tissu
	upper = up.build(pre + "UpperLeg", "Trousers", voxel=0.05, lump=0.05, lump_size=0.25, fine=0.012, max_tris=2000)
	lo = Sculpt().tube([(knee, 0.48), ((s * 0.7, -0.1, 1.2), 0.46), (ankle, 0.42)])
	lower = lo.build(pre + "LowerLeg", "Trousers", voxel=0.05, lump=0.05, lump_size=0.25, fine=0.012, max_tris=2000)
	# Chiffons enroulés sur le bas du pantalon, au-dessus des bottes.
	rags = wraps(pre + "LegWrap", along(ankle, knee), lerp_r(0.55, 0.42, 1.85, 0.48), 0.75, 1.25, "Rags", count=4, thickness=0.08)
	lower = join(pre + "LowerLeg", [lower] + rags)
	# Grosses bottes de travail.
	f = Sculpt()
	f.tube([(ankle, 0.42), ((s * 0.73, -0.2, 0.28), 0.36)])
	f.tube([((s * 0.73, 0.2, 0.24), 0.3), ((s * 0.75, -0.85, 0.22), 0.3)])
	foot = f.build(pre + "Foot", "Boots", voxel=0.04, lump=0.02, fine=0.006, max_tris=2000)
	for v in foot.data.vertices:
		v.co.z = max(v.co.z, 0.04)
	sole = Sculpt().tube([((s * 0.73, 0.25, 0.06), 0.06), ((s * 0.75, -0.95, 0.06), 0.06)], squash=(5.5, 1.0))
	sole = sole.build(pre + "Sole", "Belt", voxel=0.03, max_tris=800)
	laces = []
	for i in range(4):
		z = 0.35 + i * 0.13
		y = -0.45 + i * 0.06
		laces.append(cylinder(f"{pre}Lace{i}", (s * 0.73 - 0.15, y - 0.08, z), (s * 0.73 + 0.15, y - 0.08, z), 0.02, "Thread", 6))
	foot = join(pre + "Foot", [foot, sole] + laces)
	return upper, lower, foot


def build_props(torso):
	props = []
	# Sifflet sur un cordon autour du cou, qui repose sur le torse nu.
	cord_pts = [Vector((0.42, -0.6, 6.25)), Vector((0.38, -1.05, 5.75)), Vector((0.18, -1.2, 5.45)), Vector((0.0, -1.2, 5.3))]
	cord_pts = [surface(torso, (c.x, -6, c.z))[0] + Vector((0, -0.03, 0)) if c.z < 6.0 else c for c in cord_pts]
	cord = []
	for i, (a, b) in enumerate(zip(cord_pts, cord_pts[1:])):
		for s in (1, -1):
			cord.append(cylinder(f"Cord{i}{s}", (s * a.x, a.y, a.z), (s * b.x, b.y, b.z), 0.018, "Thread", 6))
	end = cord_pts[-1]
	whistle = cylinder("WhistleBody", end + Vector((-0.04, -0.05, -0.06)), end + Vector((0.2, -0.08, -0.1)), 0.065, "Metal", 12)
	props.append(join("Whistle", cord + [whistle]))
	# Badge « SURVEILLANT » accroché à la ceinture.
	props.append(box("Badge", (1.0, -0.42, 3.45), (0.04, 0.36, 0.24), "Badge", rot=(0.15, 0, -0.5)))
	# Trousseau de clés à la ceinture (côté droit).
	ring_c = Vector((-1.02, -0.42, 3.5))
	ring = torus("KeyRing", ring_c, 0.15, 0.022, "Metal", rot=(0, math.pi / 2, 0.5))
	keys = []
	for i in range(7):
		a = -0.6 + i * 0.2
		top = ring_c + Vector((-0.04, math.sin(a) * 0.12, -0.13))
		bottom = top + Vector((-0.02, math.sin(a) * 0.18, -0.36 - (i % 3) * 0.07))
		keys.append(cylinder(f"Key{i}", top, bottom, 0.022, "Metal", 6))
		keys.append(box(f"KeyBit{i}", bottom + Vector((0, 0.04, 0.06)), (0.03, 0.1, 0.07), "Metal"))
		keys.append(torus(f"KeyHead{i}", top + Vector((0, 0, -0.02)), 0.05, 0.015, "Metal", rot=(0, math.pi / 2, 0), seg=12))
	props.append(join("Keys", [ring] + keys))
	return props


def build():
	upper = build_upper_torso()
	details = build_torso_details(upper)
	lower = build_lower_torso()
	belt = build_belt()
	head = build_head()
	face = build_face(head)
	objs = [head, face, upper, details, lower, belt]
	for s in (1, -1):
		ua, la, (hand, nails) = build_arm(s)
		ul, ll, foot = build_leg(s)
		objs += [ua, la, hand, nails, ul, ll, foot]
	objs += build_props(upper)
	return objs


# ---------------------------------------------------------------- textures


TEXTURE_SIZE = {"UpperTorso": 2048, "Head": 1024, "LowerTorso": 1024}


def fill_unbaked(img, steps=32):
	"""La cuisson laisse en noir pur les pixels hors des faces ; une face minuscule,
	sans pixel à elle, tombe dedans et sort en éclat noir. On étale donc la couleur
	des pixels cuits sur leurs voisins noirs, puis la moyenne sur ce qui reste."""
	import numpy as np

	size = img.size[0], img.size[1]
	px = np.empty(len(img.pixels), dtype=np.float32)
	img.pixels.foreach_get(px)
	px = px.reshape(size[1], size[0], 4)
	rgb = px[:, :, :3]
	empty = rgb.max(axis=2) <= 1.5 / 255
	if empty.all() or not empty.any():
		return
	for _ in range(steps):
		total = np.zeros_like(rgb)
		count = np.zeros(empty.shape, dtype=np.float32)
		for axis, shift in ((0, 1), (0, -1), (1, 1), (1, -1)):
			full = ~np.roll(empty, shift, axis)
			total += np.roll(rgb, shift, axis) * full[:, :, None]
			count += full
		grow = empty & (count > 0)
		if not grow.any():
			break
		rgb[grow] = total[grow] / count[grow][:, None]
		empty &= ~grow
	rgb[empty] = rgb[~empty].mean(axis=0)
	px[:, :, 3] = 1
	img.pixels.foreach_set(px.ravel())
	img.update()


def bake_textures(objs, folder):
	"""Cuit les matières peintes de chaque grande partie dans une image (UV
	automatiques), puis remplace la matière par cette image."""
	os.makedirs(folder, exist_ok=True)
	scene = bpy.context.scene
	scene.render.engine = "CYCLES"
	scene.cycles.device = "CPU"
	scene.cycles.samples = 4
	scene.render.bake.use_pass_direct = False
	scene.render.bake.use_pass_indirect = False
	scene.render.bake.margin = 16
	for obj in objs:
		names = {m.name.split(".")[0] for m in obj.data.materials}
		if not names & PAINTED:
			continue
		size = TEXTURE_SIZE.get(obj.name, 1024 if obj.name.endswith(("Arm", "Leg", "Foot", "Hand")) else 512)
		activate(obj)
		bpy.ops.object.mode_set(mode="EDIT")
		bpy.ops.mesh.select_all(action="SELECT")
		# Faces écrasées (laissées par les creusements) : sans surface, elles cuisent en noir.
		bpy.ops.mesh.remove_doubles(threshold=0.0001)
		bpy.ops.mesh.dissolve_degenerate(threshold=0.0001)
		bpy.ops.mesh.select_all(action="SELECT")
		bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.01)
		bpy.ops.object.mode_set(mode="OBJECT")
		img = bpy.data.images.new(f"Moui_{obj.name}", size, size)
		# Une copie des matières pour ne viser que cette image.
		for i, m in enumerate(obj.data.materials):
			m = m.copy()
			obj.data.materials[i] = m
			node = m.node_tree.nodes.new("ShaderNodeTexImage")
			node.image = img
			m.node_tree.nodes.active = node
		bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"})
		fill_unbaked(img)
		path = os.path.join(folder, f"Moui_{obj.name}.png")
		img.filepath_raw = path
		img.file_format = "PNG"
		img.save()
		# Matière finale : une seule matière texturée.
		final = bpy.data.materials.new(f"Moui_{obj.name}")
		tree = final.node_tree
		tex = tree.nodes.new("ShaderNodeTexImage")
		tex.image = img
		bsdf = tree.nodes["Principled BSDF"]
		tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
		bsdf.inputs["Roughness"].default_value = 0.7
		obj.data.materials.clear()
		obj.data.materials.append(final)
		print(f"  texture {obj.name} ({size}px)")


# ---------------------------------------------------------------- rendu


def make_player_reference():
	"""Silhouette d'un joueur Roblox (~5 studs) pour juger de la taille."""
	mat = bpy.data.materials.new("Ref")
	mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.2, 0.35, 0.6, 1)
	parts = [((0, 0, 4.5), (1.2, 1.2, 1.2)), ((0, 0, 3), (2, 1, 2)), ((-1.5, 0, 3), (1, 1, 2)), ((1.5, 0, 3), (1, 1, 2)),
		((-0.5, 0, 1), (1, 1, 2)), ((0.5, 0, 1), (1, 1, 2))]
	objs = []
	for loc, size in parts:
		bpy.ops.mesh.primitive_cube_add(location=(loc[0] + 4.6, loc[1] - 0.5, loc[2]))
		o = bpy.context.object
		o.scale = (size[0] / 2 * 0.98, size[1] / 2, size[2] / 2 * 0.98)
		o.data.materials.append(mat)
		objs.append(o)
	return objs


def setup_render(res=900):
	scene = bpy.context.scene
	scene.render.engine = "BLENDER_EEVEE"
	scene.render.resolution_x = res
	scene.render.resolution_y = res
	world = bpy.data.worlds.new("World")
	scene.world = world
	world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.03, 0.035, 0.04, 1)
	bpy.ops.mesh.primitive_plane_add(size=40)
	floor = bpy.context.object
	fm = bpy.data.materials.new("Floor")
	fm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.12, 0.11, 0.1, 1)
	floor.data.materials.append(fm)
	for loc, energy, size, color, rot in (
		((-4, -7, 9), 1400, 5, (0.8, 0.88, 1.0), (50, 0, -30)),
		((3, 5, 8), 1200, 3, (1.0, 0.7, 0.45), (-45, 0, 150)),
		((0, -6, 3), 250, 6, (1, 1, 1), (80, 0, 0)),
	):
		bpy.ops.object.light_add(type="AREA", location=loc)
		light = bpy.context.object
		light.data.energy = energy
		light.data.size = size
		light.data.color = color
		light.rotation_euler = tuple(math.radians(a) for a in rot)


def render_view(path, cam_loc, target, lens=50):
	bpy.ops.object.camera_add(location=cam_loc)
	cam = bpy.context.object
	cam.data.lens = lens
	cam.rotation_euler = (Vector(target) - Vector(cam_loc)).to_track_quat("-Z", "Y").to_euler()
	bpy.context.scene.camera = cam
	bpy.context.scene.render.filepath = path
	bpy.ops.render.render(write_still=True)
	bpy.data.objects.remove(cam)


def preview(folder):
	os.makedirs(folder, exist_ok=True)
	setup_render()
	render_view(os.path.join(folder, "moui_face.png"), (-3.5, -12.5, 6.3), (0.6, 0, 4.2), 42)
	render_view(os.path.join(folder, "moui_profil.png"), (13, -1.0, 4.6), (0, -0.4, 4.2), 45)
	render_view(os.path.join(folder, "moui_dos.png"), (4, 11, 6), (0, 0, 4.2), 45)
	render_view(os.path.join(folder, "moui_torse.png"), (-1.8, -7.5, 5.6), (0, -0.6, 4.6), 50)
	refs = make_player_reference()
	render_view(os.path.join(folder, "moui_taille.png"), (4, -16, 5), (2, 0, 4), 40)
	for o in refs:
		bpy.data.objects.remove(o)
	render_view(os.path.join(folder, "moui_visage.png"), (-1.2, -5.2, 7.1), (0, -1.4, 6.75), 70)


def count_tris(objs):
	total = 0
	for o in objs:
		n = sum(len(p.vertices) - 2 for p in o.data.polygons)
		total += n
		print(f"  {o.name:<16} {n:>6} triangles")
	print(f"  {'TOTAL':<16} {total:>6} triangles")


def main():
	argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
	parser = argparse.ArgumentParser()
	parser.add_argument("--preview")
	parser.add_argument("--export")
	parser.add_argument("--no-bake", action="store_true", help="aperçu rapide sans cuire les textures")
	args = parser.parse_args(argv)

	reset_scene()
	objs = build()
	count_tris(objs)
	if not args.no_bake:
		out = os.path.dirname(os.path.abspath(args.export)) if args.export else (args.preview or ".")
		bake_textures(objs, os.path.join(out, "textures"))
	if args.export:
		os.makedirs(os.path.dirname(os.path.abspath(args.export)), exist_ok=True)
		deselect()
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
