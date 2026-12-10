"""
Sculpte Moui Barley, le surveillant monstrueux de l'internat, dans Blender.

Design original : une brute immense et voûtée (~8,5 studs, un joueur en fait 5),
vêtue d'une vieille blouse grise de surveillant déchirée, avec un sifflet au cou,
un trousseau de clés à la ceinture et un badge. Crâne chauve et cabossé, lunettes
rondes fendues, un œil laiteux gonflé, l'autre petit et luisant, une bouche
démesurée recousue. Bras trop longs, mains énormes.

Le corps est découpé en parties nommées comme un rig R15 (Head, UpperTorso,
LowerTorso, LeftUpperArm…) : chaque partie a une seule matière, ce qui permet de
l'animer dans Roblox avec des Motor6D et de régler couleur/matériau par MeshPart.
Les accessoires (lunettes, sifflet, clés…) sont des pièces séparées à souder.

Unités : 1 unité Blender = 1 stud. À l'import dans Studio, choisir l'unité « Stud ».

Usage :
    python3 tools/gen_moui_barley.py [--preview <dossier>] [--export <fichier.fbx>]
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
# Valeurs sRGB (0-255), converties en linéaire pour Blender. Dans Roblox, chaque
# MeshPart reprend la même couleur (à reprendre côté Luau).

COLORS = {
	"Skin": (138, 132, 112),  # peau grisâtre, maladive
	"Smock": (78, 84, 80),  # blouse grise de surveillant
	"Trousers": (34, 33, 36),
	"Boots": (46, 32, 24),
	"Metal": (150, 138, 105),
	"Dark": (12, 6, 6),
	"Milky": (205, 208, 190),
	"Glow": (255, 214, 110),
	"Badge": (190, 184, 160),
	"Thread": (40, 24, 20),
	"Nail": (70, 58, 40),
	"Scar": (120, 70, 66),
	"Glass": (150, 170, 165),
}

MATERIALS = {}


def to_linear(c):
	c = c / 255
	return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def material(name):
	if name in MATERIALS:
		return MATERIALS[name]
	mat = bpy.data.materials.new(name)
	bsdf = mat.node_tree.nodes["Principled BSDF"]
	r, g, b = (to_linear(c) for c in COLORS[name])
	bsdf.inputs["Base Color"].default_value = (r, g, b, 1)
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
		bsdf.inputs["Emission Color"].default_value = (r, g, b, 1)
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
	"""Volume organique : une union de sphères/ellipsoïdes et de « capsules » effilées,
	fusionnée par un remaillage en voxels puis lissée, bosselée et allégée."""

	def __init__(self):
		self.blobs = []  # (centre, rayons xyz)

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

	def build(self, name, mat_name, voxel=0.05, smooth=6, lump=0.0, lump_size=0.3, max_tris=4000):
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
		if lump > 0:
			tex = bpy.data.textures.new(name + "Lumps", "CLOUDS")
			tex.noise_scale = lump_size
			tex.noise_depth = 3
			d = obj.modifiers.new("Lumps", "DISPLACE")
			d.texture = tex
			d.strength = lump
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
	activate(obj)
	bpy.context.view_layer.update()
	inv = obj.matrix_world.inverted()
	hit, loc, normal, _ = obj.ray_cast(inv @ Vector(origin), (inv.to_3x3() @ Vector(direction)).normalized())
	if not hit:
		raise RuntimeError(f"Pas de surface sur {obj.name} depuis {origin}")
	return obj.matrix_world @ loc, (obj.matrix_world.to_3x3() @ normal).normalized()


def on_face(head, x, z):
	"""Point du visage (vu de face, vers +Y) à la hauteur z et au décalage x."""
	return surface(head, (x, -6, z), (0, 1, 0))


# ---------------------------------------------------------------- corps
# Repère : Z vers le haut, Moui regarde vers -Y. Il est voûté : le haut du
# corps et la tête partent vers l'avant. Les parties se chevauchent aux
# articulations pour qu'aucun trou n'apparaisse quand il bouge.

HIP_Z = 3.4
SHOULDER_X = 1.5
NECK_BASE = (0.0, -0.45, 6.25)


def build_upper_torso():
	# La blouse : poitrail massif, ventre lourd, dos rond et énorme bosse de trapèzes.
	s = Sculpt()
	s.blob((0, 0.0, 4.15), (0.98, 0.78, 0.55))  # bas du ventre
	s.blob((0, -0.18, 4.6), (1.12, 0.92, 0.7))  # ventre
	s.blob((0, -0.3, 5.3), (1.3, 0.85, 0.75))  # poitrail
	s.blob((0, 0.15, 5.6), (1.05, 0.75, 0.7))  # dos rond
	s.blob((0, 0.05, 6.0), (0.75, 0.6, 0.45))  # bosse
	for x in (1, -1):
		s.tube([((0, -0.35, 6.2), 0.42), ((x * 1.15, -0.2, 6.0), 0.4)])  # trapèzes
		s.blob((x * SHOULDER_X, -0.3, 5.8), (0.5, 0.52, 0.5))  # épaule
		s.blob((x * 0.6, -0.85, 5.25), (0.5, 0.25, 0.45))  # pectoraux
	torso = s.build("UpperTorso", "Smock", voxel=0.06, smooth=8, lump=0.04, lump_size=0.25, max_tris=3500)
	# Col de la blouse.
	collar = torus("Collar", (0, -0.5, 6.3), 0.45, 0.08, "Smock", rot=(math.radians(-35), 0, 0), scale=(1.1, 1, 1))
	return join("UpperTorso", [torso, collar])


def build_lower_torso():
	s = Sculpt()
	s.blob((0, 0.05, 3.55), (0.95, 0.72, 0.5))
	s.blob((0, 0.0, 3.95), (1.0, 0.78, 0.45))
	pelvis = s.build("LowerTorso", "Smock", voxel=0.06, lump=0.03, max_tris=1500)
	# Bas de blouse déchiré : une jupe évasée au bord dentelé.
	n = 28
	verts, faces = [], []
	for i in range(n):
		a = i / n * math.tau
		top = Vector((math.cos(a) * 1.02, math.sin(a) * 0.8 + 0.05, 3.75))
		jag = random.choice((0.0, 0.08, 0.22, 0.35, 0.5))
		bottom = Vector((math.cos(a) * 1.14, math.sin(a) * 0.92 + 0.05, 2.95 + jag))
		verts += [top, bottom]
	for i in range(n):
		j = (i + 1) % n
		faces.append((2 * i, 2 * j, 2 * j + 1, 2 * i + 1))
	mesh = bpy.data.meshes.new("Skirt")
	mesh.from_pydata(verts, [], faces)
	skirt = bpy.data.objects.new("Skirt", mesh)
	bpy.context.collection.objects.link(skirt)
	sol = skirt.modifiers.new("Thick", "SOLIDIFY")
	sol.thickness = 0.05
	apply_modifiers(skirt)
	finish(skirt, "Smock")
	return join("LowerTorso", [pelvis, skirt])


def build_belt():
	belt = torus("Belt", (0, 0.05, 3.72), 1.05, 0.07, "Boots", scale=(1, 0.8, 1), seg=40)
	buckle = box("Buckle", (0, -0.86, 3.72), (0.22, 0.05, 0.18), "Metal")
	return join("Belt", [belt, buckle])


def build_head():
	# Crâne chauve, haut et cabossé, enfoncé vers l'avant ; mâchoire lourde, arcades épaisses.
	s = Sculpt()
	s.tube([((0, -0.55, 6.3), 0.36), ((0, -0.95, 6.7), 0.33)])  # cou épais
	s.blob((0, -1.15, 7.0), (0.5, 0.55, 0.58))  # crâne
	s.blob((0.12, -1.05, 7.35), (0.38, 0.42, 0.3))  # bosse du crâne, décalée
	s.blob((0, -1.38, 6.62), (0.43, 0.38, 0.3))  # mâchoire
	s.blob((0, -1.58, 7.06), (0.43, 0.12, 0.1))  # arcades
	s.blob((0, -1.7, 6.88), (0.08, 0.1, 0.12))  # nez écrasé
	s.blob((0.06, -1.58, 6.88), (0.13, 0.1, 0.07))
	s.blob((-0.06, -1.58, 6.88), (0.13, 0.1, 0.07))
	for x in (1, -1):
		s.blob((x * 0.5, -1.1, 6.95), (0.06, 0.13, 0.17))  # oreilles
	return s.build("Head", "Skin", voxel=0.025, smooth=6, lump=0.025, lump_size=0.15, max_tris=5000)


def build_face(head):
	"""Détails du visage posés sur la peau : pièces séparées, soudées à la tête dans Roblox."""
	parts = []
	# Orbites creusées (sombres), sous les arcades.
	eyes = {}
	for name, x in (("L", 0.2), ("R", -0.2)):
		p, n = on_face(head, x, 6.93)
		eyes[name] = p
		parts.append(sphere("Socket" + name, p + Vector((0, 0.0, 0)), (0.12, 0.05, 0.09), "Dark"))
	# Œil gauche : petit point luisant au fond de l'orbite.
	parts.append(sphere("EyeGlow", eyes["L"] + Vector((0, -0.045, 0)), (0.05, 0.02, 0.05), "Glow", 12, 8))
	# Œil droit : gonflé, laiteux, mort, qui déborde de l'orbite.
	parts.append(sphere("EyeMilky", eyes["R"] + Vector((0, -0.03, -0.01)), (0.11, 0.06, 0.1), "Milky"))
	# Bouche démesurée recousue : une fente sombre et des points de suture.
	mouth_pts = []
	for i in range(11):
		x = -0.32 + i * 0.064
		z = 6.6 + 0.05 * (x / 0.32) ** 2  # remonte aux coins : sourire figé
		p, n = on_face(head, x, z)
		mouth_pts.append(p)
	for i, (a, b) in enumerate(zip(mouth_pts, mouth_pts[1:])):
		parts.append(cylinder(f"Lip{i}", a + Vector((0, 0.005, 0)), b + Vector((0, 0.005, 0)), 0.022, "Dark", 8))
	for i, p in enumerate(mouth_pts[1:-1]):
		parts.append(cylinder(f"Stitch{i}", p + Vector((0, -0.02, -0.07)), p + Vector((0.01, -0.02, 0.07)), 0.011, "Thread", 6))
	# Cicatrice recousue sur le crâne, de l'arcade vers le sommet.
	scar = []
	for i in range(8):
		t = i / 7
		origin = Vector((-0.3 + t * 0.4, -6, 7.15 + t * 0.35))
		p, n = surface(head, origin)
		scar.append((p, n))
	for i, ((a, na), (b, nb)) in enumerate(zip(scar, scar[1:])):
		parts.append(cylinder(f"Scar{i}", a, b, 0.018, "Scar", 6))
		m = (a + b) / 2
		side = (b - a).cross(na).normalized() * 0.06
		parts.append(cylinder(f"ScarStitch{i}", m - side, m + side, 0.009, "Thread", 6))
	face = join("Face", parts)
	# Lunettes rondes de surveillant : un verre fendu, l'autre manquant, monture tordue.
	gl = eyes["L"] + Vector((0, -0.14, 0.01))
	gr = eyes["R"] + Vector((0, -0.15, -0.03))
	rim_l = torus("RimL", gl, 0.15, 0.016, "Metal", rot=(math.pi / 2, 0, 0))
	rim_r = torus("RimR", gr, 0.15, 0.016, "Metal", rot=(math.pi / 2, 0.15, 0))
	lens = sphere("Lens", gr + Vector((0, 0.005, 0)), (0.14, 0.008, 0.14), "Glass", 16, 8)
	crack = cylinder("Crack", gr + Vector((-0.1, -0.01, 0.08)), gr + Vector((0.08, -0.01, -0.1)), 0.006, "Milky", 4)
	bridge = cylinder("Bridge", gl + Vector((-0.15, 0, 0)), gr + Vector((0.15, 0, 0)), 0.014, "Metal", 6)
	temples = []
	for g, s in ((gl, 1), (gr, -1)):
		start = g + Vector((s * 0.15, 0, 0))
		end, _ = surface(head, (s * 2, -1.15, g.z), (-s, 0, 0))
		temples.append(cylinder("Temple", start, end + Vector((0, 0.1, 0)), 0.014, "Metal", 6))
	glasses = join("Glasses", [rim_l, rim_r, lens, crack, bridge] + temples)
	return face, glasses


def build_arm(side):
	s = side  # +1 = gauche (Left), -1 = droite (Right)
	pre = "Left" if s > 0 else "Right"
	sh = (s * SHOULDER_X, -0.3, 5.8)
	elbow = (s * 1.85, -0.55, 4.35)
	wrist = (s * 1.98, -0.85, 3.05)
	# Manche de blouse retroussée jusqu'au coude.
	up = Sculpt().tube([(sh, 0.5), ((s * 1.72, -0.42, 5.1), 0.5), (elbow, 0.42)])
	upper = up.build(pre + "UpperArm", "Smock", voxel=0.05, lump=0.04, lump_size=0.2, max_tris=1500)
	cuff = torus(pre + "Cuff", (s * 1.83, -0.53, 4.5), 0.42, 0.09, "Smock", rot=(math.radians(15), s * math.radians(-12), 0))
	upper = join(pre + "UpperArm", [upper, cuff])
	# Avant-bras nu et noueux, plus épais sous le coude.
	lo = Sculpt().tube([(elbow, 0.36), ((s * 1.92, -0.66, 3.95), 0.38), (wrist, 0.22)], squash=(1.0, 0.85))
	lower = lo.build(pre + "LowerArm", "Skin", voxel=0.04, lump=0.04, lump_size=0.15, max_tris=1500)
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
		tip = mid + Vector((s * 0.01, -0.14, -length * 0.4))  # doigts crochus vers l'avant
		h.tube([(base, 0.068), (mid, 0.058), (tip, 0.04)])
		h.blob(mid, 0.068)  # jointure noueuse
		tips.append((tip, (tip - mid).normalized()))
	tb = palm + Vector((-s * 0.2, -0.2, 0.0))
	tt = tb + Vector((-s * 0.08, -0.22, -0.32))
	h.tube([(palm + Vector((-s * 0.1, -0.08, 0.05)), 0.1), (tb, 0.085), (tt, 0.055)])
	tips.append((tt, (tt - tb).normalized()))
	hand = h.build(pre + "Hand", "Skin", voxel=0.022, smooth=4, lump=0.015, lump_size=0.1, max_tris=3000)
	nails = [cylinder(f"{pre}Nail{i}", t - d * 0.02, t + d * 0.08, 0.04, "Nail", 8, smooth=True) for i, (t, d) in enumerate(tips)]
	return hand, join(pre + "Nails", nails)


def build_leg(side):
	s = side
	pre = "Left" if s > 0 else "Right"
	hip = (s * 0.52, 0.05, 3.35)
	knee = (s * 0.66, -0.25, 1.85)
	ankle = (s * 0.7, 0.0, 0.5)
	upper = Sculpt().tube([(hip, 0.58), ((s * 0.62, -0.08, 2.6), 0.56), (knee, 0.44)])
	upper = upper.build(pre + "UpperLeg", "Trousers", voxel=0.06, lump=0.04, max_tris=1200)
	lower = Sculpt().tube([(knee, 0.42), ((s * 0.68, -0.1, 1.2), 0.38), (ankle, 0.32)])
	lower = lower.build(pre + "LowerLeg", "Trousers", voxel=0.06, lump=0.04, max_tris=1200)
	f = Sculpt()
	f.tube([(ankle, 0.34), ((s * 0.72, -0.25, 0.25), 0.3)])
	f.tube([((s * 0.72, 0.15, 0.22), (0.28)), ((s * 0.74, -0.75, 0.2), 0.26)], squash=(1.0, 1.0))
	foot = f.build(pre + "Foot", "Boots", voxel=0.05, max_tris=1200)
	# Aplatit la semelle.
	for v in foot.data.vertices:
		v.co.z = max(v.co.z, 0.02)
	return upper, lower, foot


def build_props(torso, pelvis):
	props = []
	# Badge « SURVEILLANT » épinglé sur la poitrine.
	p, n = surface(torso, (0.6, -6, 5.35))
	props.append(box("Badge", p + Vector((0, -0.02, 0)), (0.42, 0.04, 0.26), "Badge", rot=(math.radians(-18), 0, 0.1)))
	# Sifflet sur un cordon qui pend du cou.
	cord_pts = [Vector((0.38, -0.65, 6.35)), Vector((0.36, -1.0, 6.0)), Vector((0.18, -1.17, 5.65)), Vector((0.0, -1.2, 5.5))]
	cord_pts = [surface(torso, (c.x, -6, c.z))[0] + Vector((0, -0.03, 0)) if c.z < 6.1 else c for c in cord_pts]
	cord = []
	for i, (a, b) in enumerate(zip(cord_pts, cord_pts[1:])):
		for s in (1, -1):
			cord.append(cylinder(f"Cord{i}{s}", (s * a.x, a.y, a.z), (s * b.x, b.y, b.z), 0.018, "Thread", 6))
	end = cord_pts[-1]
	whistle = cylinder("WhistleBody", end + Vector((-0.04, -0.05, -0.06)), end + Vector((0.2, -0.08, -0.1)), 0.065, "Metal", 12)
	props.append(join("Whistle", cord + [whistle]))
	# Trousseau de clés à la ceinture (côté droit).
	ring_c = Vector((-1.0, -0.4, 3.62))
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
	lower = build_lower_torso()
	belt = build_belt()
	head = build_head()
	face, glasses = build_face(head)
	objs = [head, face, glasses, upper, lower, belt]
	for s in (1, -1):
		ua, la, (hand, nails) = build_arm(s)
		ul, ll, foot = build_leg(s)
		objs += [ua, la, hand, nails, ul, ll, foot]
	objs += build_props(upper, lower)
	return objs


# ---------------------------------------------------------------- rendu


def make_player_reference():
	"""Silhouette d'un joueur Roblox (~5 studs) pour juger de la taille."""
	mat = bpy.data.materials.new("Ref")
	mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.2, 0.35, 0.6, 1)
	parts = [((0, 0, 4.5), (1.2, 1.2, 1.2)), ((0, 0, 3), (2, 1, 2)), ((-1.5, 0, 3), (1, 1, 2)), ((1.5, 0, 3), (1, 1, 2)),
		((-0.5, 0, 1), (1, 1, 2)), ((0.5, 0, 1), (1, 1, 2))]
	objs = []
	for loc, size in parts:
		bpy.ops.mesh.primitive_cube_add(location=(loc[0] + 4.2, loc[1] - 0.5, loc[2]))
		o = bpy.context.object
		o.scale = (size[0] / 2, size[1] / 2, size[2] / 2)
		o.data.materials.append(mat)
		objs.append(o)
	return objs


def setup_render(res=900):
	scene = bpy.context.scene
	scene.render.engine = "BLENDER_EEVEE"
	scene.render.resolution_x = res
	scene.render.resolution_y = res
	scene.render.film_transparent = False
	world = bpy.data.worlds.new("World")
	scene.world = world
	world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.03, 0.035, 0.04, 1)
	world.node_tree.nodes["Background"].inputs["Strength"].default_value = 1.0
	# Sol.
	bpy.ops.mesh.primitive_plane_add(size=40)
	floor = bpy.context.object
	fm = bpy.data.materials.new("Floor")
	fm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.12, 0.11, 0.1, 1)
	floor.data.materials.append(fm)
	# Lumière principale froide + contre-jour chaud (ambiance couloir).
	bpy.ops.object.light_add(type="AREA", location=(-4, -7, 9))
	key = bpy.context.object
	key.data.energy = 1400
	key.data.size = 5
	key.data.color = (0.8, 0.88, 1.0)
	key.rotation_euler = (math.radians(50), 0, math.radians(-30))
	bpy.ops.object.light_add(type="AREA", location=(3, 5, 8))
	rim = bpy.context.object
	rim.data.energy = 1200
	rim.data.size = 3
	rim.data.color = (1.0, 0.7, 0.45)
	rim.rotation_euler = (math.radians(-45), 0, math.radians(150))
	bpy.ops.object.light_add(type="AREA", location=(0, -6, 3))
	fill = bpy.context.object
	fill.data.energy = 250
	fill.data.size = 6
	fill.rotation_euler = (math.radians(80), 0, 0)


def render_view(path, cam_loc, target, lens=50):
	bpy.ops.object.camera_add(location=cam_loc)
	cam = bpy.context.object
	cam.data.lens = lens
	direction = Vector(target) - Vector(cam_loc)
	cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
	bpy.context.scene.camera = cam
	bpy.context.scene.render.filepath = path
	bpy.ops.render.render(write_still=True)
	bpy.data.objects.remove(cam)


def preview(folder):
	os.makedirs(folder, exist_ok=True)
	setup_render()
	render_view(os.path.join(folder, "moui_face.png"), (-3.5, -12.5, 6.3), (0.6, 0, 4.4), 42)
	render_view(os.path.join(folder, "moui_profil.png"), (13, -1.0, 4.6), (0, -0.4, 4.3), 45)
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
	args = parser.parse_args(argv)

	reset_scene()
	objs = build()
	count_tris(objs)
	if args.export:
		os.makedirs(os.path.dirname(os.path.abspath(args.export)), exist_ok=True)
		for o in bpy.context.selected_objects:
			o.select_set(False)
		for o in objs:
			o.select_set(True)
		bpy.ops.export_scene.fbx(
			filepath=args.export,
			use_selection=True,
			apply_scale_options="FBX_SCALE_UNITS",
			axis_forward="-Z",
			axis_up="Y",
			mesh_smooth_type="FACE",
		)
		print("FBX exporté :", args.export)
	if args.preview:
		preview(args.preview)
		print("Aperçus :", args.preview)


if __name__ == "__main__":
	main()
