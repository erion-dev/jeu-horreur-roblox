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
from mathutils import Euler, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_moui_barley as m  # noqa: E402  (outils de sculpture, matières peintes, rendu)

random.seed(11)
m.COLORS["Cord"] = (112, 28, 26)  # cordon du sifflet, rouge sombre
m.COLORS["Mouth"] = (44, 14, 16)  # fond de la bouche, plus sombre

HEIGHT = 8.2  # studs
HUNCH_FROM = 5.9  # au-dessus de cette hauteur, le corps part vers l'avant
HUNCH_K = 0.1  # intensité du dos voûté

# Repères de l'original (centimètres, mesurés sur le modèle) : yeux et bouche.
SRC_EYES_CM = [(3.6, 192.6), (-3.6, 192.6)]  # (x, z) ; +x = gauche de Moui
SRC_MOUTH_CM = (0.0, 184.6)

# Ouverture des paupières de l'original (studs, mesurée de face) : centre décalé vers le
# nez et vers le bas par rapport au repère ci-dessus, demi-largeur et demi-hauteur.
EYE_SHIFT = (-0.011, -0.018)
EYE_OPEN = (0.047, 0.018)
EYEBALL_R = 0.045  # rayon du globe oculaire
# Regard, ajouté à la direction du visage (x vers l'extérieur, z vers le haut) : œil 0
# (gauche de Moui) jaune et injecté de sang, qui fixe le joueur ; œil 1 laiteux
# (cataracte), qui part vers l'extérieur et le haut.
EYE_GAZE = [(-0.05, 0.0, -0.04), (0.24, 0.0, 0.14)]
EYE_KIND = ["amber", "milky"]
EYE_TEX = 512  # pixels par œil (image 1024 x 512 pour les deux)
EYES_POS = []  # centres des ouvertures, remplis par build_eyes (aperçus)

# Dents : (type, largeur, longueur, épaisseur) de la droite de Moui à sa gauche.
# I incisive (bord plat), L incisive latérale, C canine (pointue), P prémolaire.
TEETH_UP = [("P", 0.027, 0.032, 0.028), ("C", 0.029, 0.066, 0.024), ("L", 0.025, 0.04, 0.015),
	("I", 0.032, 0.05, 0.017), ("I", 0.032, 0.05, 0.017), ("L", 0.025, 0.04, 0.015),
	("C", 0.029, 0.062, 0.024), ("P", 0.027, 0.032, 0.028)]
TEETH_DOWN = [("P", 0.026, 0.03, 0.026), ("C", 0.026, 0.05, 0.02), ("L", 0.022, 0.036, 0.014),
	("I", 0.021, 0.036, 0.013), ("I", 0.021, 0.036, 0.013), ("L", 0.022, 0.036, 0.014),
	("C", 0.026, 0.048, 0.02), ("P", 0.026, 0.03, 0.026)]
# Dégâts : (rangée, index) -> manquante (None) ou cassée (fraction de la dent arrachée).
TEETH_DAMAGE = {("Up", 5): None, ("Up", 3): 0.45, ("Down", 4): 0.4, ("Down", 0): None}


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


def carve_open(obj, cutter, blobs, also=lambda c: False, wall=lambda c: True):
	"""Creuse cutter dans un maillage ouvert (le solveur exact refuse ce maillage),
	puis donne la matière « Mouth » aux faces creusées (celles dans le volume)."""
	# Repère des faces d'origine : seules les parois ajoutées par le creusement s'assombrissent,
	# pas la peau autour du trou (sinon le bord des lèvres sort en dents de scie).
	orig = obj.data.attributes.new("Origine", "INT", "FACE")
	orig.data.foreach_set("value", [1] * len(obj.data.polygons))
	mod = obj.modifiers.new("Carve", "BOOLEAN")
	mod.operation = "DIFFERENCE"
	mod.object = cutter
	mod.solver = "FLOAT"
	m.apply_modifiers(obj)
	bpy.data.objects.remove(cutter)
	obj.data.materials.append(m.material("Mouth"))
	slot = len(obj.data.materials) - 1
	orig = obj.data.attributes["Origine"]
	for poly in obj.data.polygons:
		c = obj.matrix_world @ poly.center
		inside = min(sum(((c[i] - bc[i]) / br[i]) ** 2 for i in range(3)) for bc, br in blobs)
		carved = orig.data[poly.index].value == 0 and inside < 1.2 and wall(c)
		if carved or also(c):  # creusé, ou au fond de la bouche d'origine
			poly.material_index = slot
	obj.data.attributes.remove(orig)


def pca_axis(pts):
	c = pts.mean(axis=0)
	_, _, vt = np.linalg.svd(pts - c)
	return vt[0]


# ---------------------------------------------------------------- yeux peints


def periodic_signal(rng, n, kmin, kmax, count):
	"""Signal qui fait le tour de l'œil (périodique), entre -1 et 1 : fibres de l'iris."""
	phi = np.linspace(0, math.tau, n, endpoint=False)
	s = np.zeros(n)
	for _ in range(count):
		k = int(rng.integers(kmin, kmax + 1))
		s += np.sin(k * phi + rng.uniform(0, math.tau)) / math.sqrt(k)
	return s / (np.abs(s).max() + 1e-9)


def clouds(rng, w, h, octaves=((6, 4, 1.0), (14, 8, 0.5), (32, 16, 0.25))):
	"""Bruit doux entre 0 et 1, raccordé à gauche et à droite (autour de l'œil)."""
	total = np.zeros((h, w))
	for cx, cy, amp in octaves:
		grid = rng.random((cy + 1, cx))
		gx = np.arange(w) / w * cx
		gy = np.arange(h) / h * cy
		x0 = np.floor(gx).astype(int)
		fx = gx - x0
		y0 = np.floor(gy).astype(int)
		fy = (gy - y0)[:, None]
		x1 = (x0 + 1) % cx
		top = grid[y0][:, x0] * (1 - fx) + grid[y0][:, x1] * fx
		bottom = grid[y0 + 1][:, x0] * (1 - fx) + grid[y0 + 1][:, x1] * fx
		total += amp * (top * (1 - fy) + bottom * fy)
	total -= total.min()
	return total / total.max()


def smoothstep(a, b, x):
	t = np.clip((x - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)


def lerp_rgb(base, color, f):
	return base * (1 - f[..., None]) + np.array(color, float) * f[..., None]


def draw_veins(layer, rng, count, theta_iris, color, size):
	"""Veines de la sclère : partent du fond de l'œil et rampent vers l'iris en se ramifiant."""
	from PIL import ImageDraw

	draw = ImageDraw.Draw(layer)
	w, h = layer.size

	def walk(theta, phi, heading, width, stop, depth):
		pts = []
		while theta > stop and len(pts) < 200:
			pts.append((phi / math.tau * w, theta / 180 * h))
			heading = max(-1.2, min(1.2, heading + rng.normal(0, 0.3)))
			theta -= 0.8 * math.cos(heading)
			phi += math.radians(0.8 * math.sin(heading)) / max(0.2, math.sin(math.radians(theta)))
			if depth < 2 and rng.random() < 0.05:
				walk(theta, phi, heading + rng.choice((-0.8, 0.8)), width * 0.6, stop + rng.uniform(4, 14), depth + 1)
		for i, (a, b) in enumerate(zip(pts, pts[1:])):
			k = 1 - i / max(1, len(pts))
			px = max(1, round(width * (0.35 + 0.65 * k) * size))
			alpha = int(150 + 80 * k)
			for shift in (-w, 0, w):  # raccord autour de l'œil
				draw.line([(a[0] + shift, a[1]), (b[0] + shift, b[1])], fill=(*color, alpha), width=px)

	for _ in range(count):
		walk(rng.uniform(58, 100), rng.uniform(0, math.tau), rng.normal(0, 0.3), rng.uniform(1.2, 2.6),
			theta_iris + 2 + rng.uniform(0, 20), 0)


def paint_eye(kind, rng, size=EYE_TEX):
	"""Texture d'un globe oculaire, en coordonnées de la sphère UV : ligne du haut = centre
	de la pupille, puis on s'éloigne de la pupille en descendant ; colonnes = tour de l'œil."""
	from PIL import Image, ImageFilter

	w = h = size
	y, x = np.mgrid[0:h, 0:w]
	theta = (y + 0.5) / h * 180.0  # degrés depuis le centre de la pupille
	t_iris = 27.0
	cloud = clouds(rng, w, h)
	cloud2 = clouds(rng, w, h, ((10, 10, 1.0), (40, 40, 0.5)))

	# Sclère : blanc jauni, rosée et irritée vers les coins, taches de jaunisse.
	base = (220, 204, 158) if kind == "amber" else (214, 208, 178)
	col = np.ones((h, w, 3)) * np.array(base, float)
	col = lerp_rgb(col, (204, 132, 116), smoothstep(36, 80, theta) * (0.55 + 0.45 * cloud))
	col = lerp_rgb(col, (196, 172, 100), smoothstep(0.55, 0.8, cloud2) * 0.35)
	if kind == "amber":  # vaisseau éclaté au coin de l'œil
		hem = smoothstep(0.62, 0.72, clouds(rng, w, h, ((5, 3, 1.0), (16, 10, 0.4))))
		hem *= smoothstep(30, 42, theta) * (1 - smoothstep(64, 80, theta))
		col = lerp_rgb(col, (138, 20, 18), hem * 0.85)

	# Iris : fibres en rayons, collerette claire, petites cryptes sombres, bord foncé.
	s = theta / t_iris
	fib = periodic_signal(rng, w, 40, 180, 70)[None, :] * (1 - s) + periodic_signal(rng, w, 40, 180, 70)[None, :] * s
	ring_r = 0.42 + 0.05 * periodic_signal(rng, w, 8, 24, 10)[None, :]
	collarette = np.exp(-(((s - ring_r) / 0.05) ** 2))
	if kind == "amber":
		inner, outer, light, dark = (128, 62, 14), (214, 166, 52), (236, 200, 96), (70, 40, 14)
	else:
		inner, outer, light, dark = (88, 98, 104), (132, 142, 142), (170, 176, 172), (60, 66, 70)
	iris = lerp_rgb(np.ones((h, w, 3)) * np.array(inner, float), outer, smoothstep(0.3, 0.75, s))
	iris *= (1 + 0.26 * fib)[..., None]
	iris = lerp_rgb(iris, light, collarette * 0.45)
	crypts = smoothstep(0.7, 0.85, clouds(rng, w, h, ((60, 24, 1.0),))) * smoothstep(0.45, 0.6, s) * (1 - smoothstep(0.85, 0.95, s))
	iris = lerp_rgb(iris, dark, crypts * 0.6)
	iris = lerp_rgb(iris, dark, smoothstep(0.82, 1.0, s) * 0.85)  # anneau sombre du bord
	in_iris = 1 - smoothstep(t_iris - 0.6, t_iris + 1.2, theta)
	col = col * (1 - in_iris[..., None]) + iris * in_iris[..., None]

	# Pupille : minuscule et fixe (œil jaune), plus large et voilée (œil laiteux).
	t_pupil = 4.2 if kind == "amber" else 7.5
	pupil = 1 - smoothstep(t_pupil - 0.5, t_pupil + 0.6, theta)
	col = lerp_rgb(col, (10, 7, 6), pupil)

	img = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8), "RGB")
	# Veines : un calque dessiné en double taille (lignes nettes), puis un halo rouge flou.
	big = Image.new("RGBA", (w * 2, h * 2), (0, 0, 0, 0))
	if kind == "amber":
		draw_veins(big, rng, 85, t_iris, (150, 20, 22), 2.0)
	else:
		draw_veins(big, rng, 35, t_iris, (158, 72, 66), 1.6)
	veins = big.resize((w, h), Image.LANCZOS)
	haze = veins.filter(ImageFilter.GaussianBlur(5))
	haze.putalpha(haze.getchannel("A").point(lambda a: int(a * 0.55)))
	img = Image.alpha_composite(img.convert("RGBA"), haze)
	img = Image.alpha_composite(img, veins).convert("RGB")

	if kind == "milky":  # cataracte : voile blanc laiteux sur l'iris et la pupille
		col = np.asarray(img, float)
		film = np.clip(1 - theta / 36, 0, 1) ** 0.55 * (0.6 + 0.4 * cloud2)
		col = lerp_rgb(col, (222, 224, 214), film * 0.72)
		img = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8), "RGB")
	return img


def eye_material(path):
	img = bpy.data.images.load(path)
	mat = bpy.data.materials.new("Moui_Eyes")
	tree = mat.node_tree
	tex = tree.nodes.new("ShaderNodeTexImage")
	tex.image = img
	bsdf = tree.nodes["Principled BSDF"]
	tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
	bsdf.inputs["Roughness"].default_value = 0.12  # œil humide
	return mat


# ---------------------------------------------------------------- dents sculptées


def tooth(name, kind, width, length, depth, broken, rng):
	"""Une dent : anneaux de section arrondie de la racine (z < 0, cachée dans la gencive)
	à la pointe (z = longueur). Incisives à bord plat, canines pointues, prémolaires
	trapues. Attribut « Dent » : (position racine -> pointe, jaunissement, caries)."""
	seg = 12
	t_max = 1.0 - (broken or 0.0)
	ts = [t for t in (-0.35, -0.12, 0.0, 0.15, 0.32, 0.5, 0.66, 0.8, 0.9) if t < t_max - 0.04] + [t_max]
	e = 2.8 if kind in "IL" else 2.2  # section : rectangle arrondi pour les incisives
	verts = []
	for t in ts:
		u = max(t, 0.0)
		if kind in "IL":
			w = width * (0.7 + 0.3 * min(1.0, u / 0.55))
			d = depth * max(0.3, 1.0 - 0.7 * u)
		elif kind == "C":
			w = width * (0.82 + 0.18 * math.sin(math.pi * min(u, 0.5))) * max(0.14, 1.0 - u**2.2)
			d = depth * max(0.14, 1.0 - 0.86 * u**1.8)
		else:
			w = width * (0.86 + 0.14 * math.sin(math.pi * u))
			d = depth * (0.84 + 0.16 * math.sin(math.pi * u))
		if t < 0:
			w, d = w * 0.8, d * 0.8
		bend = -0.22 * depth * math.sin(math.pi * min(1.0, u))  # profil courbé, face avant bombée
		for k in range(seg):
			a = math.tau * k / seg
			ca, sa = math.cos(a), math.sin(a)
			px = w / 2 * math.copysign(abs(ca) ** (2 / e), ca) + rng.normal(0, 0.0006)
			py = d / 2 * math.copysign(abs(sa) ** (2 / e), sa) + bend + rng.normal(0, 0.0006)
			pz = t * length
			if t == ts[-1]:
				if broken:
					pz += rng.uniform(-0.28, 0.1) * length * 0.25  # cassure déchiquetée
				elif kind in "IL" and rng.random() < 0.25:
					pz -= rng.uniform(0.002, 0.006)  # bord ébréché
			verts.append((px, py, pz))
	rings = len(ts)
	faces = []
	for r in range(rings - 1):
		for k in range(seg):
			a, b = r * seg + k, r * seg + (k + 1) % seg
			faces.append((a, b, b + seg, a + seg))
	last = verts[-seg:]
	tip_z = sum(v[2] for v in last) / seg
	if kind == "C" and not broken:
		tip_z = length * 1.02
	elif kind == "P":
		tip_z += 0.003
	verts.append((sum(v[0] for v in last) / seg, sum(v[1] for v in last) / seg, tip_z))
	verts.append((0.0, 0.0, ts[0] * length - 0.004))
	top, bottom = len(verts) - 2, len(verts) - 1
	base = (rings - 1) * seg
	for k in range(seg):
		faces.append((base + k, base + (k + 1) % seg, top))
		faces.append(((k + 1) % seg, k, bottom))
	mesh = bpy.data.meshes.new(name)
	mesh.from_pydata(verts, [], faces)
	mesh.update()
	obj = bpy.data.objects.new(name, mesh)
	bpy.context.collection.objects.link(obj)
	attr = mesh.color_attributes.new("Dent", "FLOAT_COLOR", "POINT")
	yellow, decay = rng.uniform(0.0, 1.0), rng.uniform(0.2, 1.0)
	for i, v in enumerate(verts):
		attr.data[i].color = (max(0.0, min(1.0, v[2] / length)), yellow, decay, 1.0)
	return obj


def custom_materials():
	"""Matières peintes de la bouche (cuites ensuite en texture avec le reste)."""

	def new(name):
		mat = bpy.data.materials.new(name)
		m.MATERIALS[name] = mat
		m.PAINTED.add(name)
		return m.Nodes(mat)

	g = new("Teeth")
	attr = g.n.new("ShaderNodeAttribute")
	attr.attribute_name = "Dent"
	sep = g.n.new("ShaderNodeSeparateColor")
	g.l.new(attr.outputs["Color"], sep.inputs["Color"])
	t, yellow, decay = sep.outputs[0], sep.outputs[1], sep.outputs[2]
	c = g.mix(g.ramp(t, [(0.0, 0), (0.5, 1)]), (118, 88, 46), (190, 166, 108))  # collet brun -> jaune
	c = g.mix(g.ramp(t, [(0.6, 0), (1.0, 1)]), c, (220, 208, 168))  # pointe ivoire
	c = g.mix(yellow, c, (150, 114, 58), 0.55)  # certaines dents plus jaunes
	cracks = g.ramp(g.streaks((260, 260, 16)), [(0.47, 0), (0.5, 1), (0.53, 0)])
	c = g.mix(cracks, c, (104, 80, 46), 0.55)  # fêlures verticales
	spots = g.ramp(g.noise(150, 3, w=2.0), [(0.6, 0), (0.68, 1)])
	c = g.mix(g.multiply(spots, decay), c, (48, 30, 16))  # caries
	c = g.mix(g.ramp(t, [(0.0, 1), (0.16, 0)]), c, (92, 68, 34), 0.85)  # tartre au collet
	blood = g.multiply(g.ramp(t, [(0.0, 1), (0.45, 0)]), g.ramp(g.noise(40, 4, w=6.0), [(0.55, 0), (0.62, 1)]))
	c = g.mix(blood, c, (112, 24, 18), 0.85)  # sang séché
	g.output(c, 0.35)

	g = new("Gum")
	c = g.mix(g.ramp(g.noise(70, 5), [(0.35, 0), (0.7, 1)]), (124, 52, 58), (84, 30, 40))
	c = g.mix(g.ramp(g.noise(24, 4, w=3.0), [(0.5, 0), (0.68, 1)]), c, (50, 18, 26), 0.8)  # chair nécrosée
	c = g.mix(g.ramp(g.voronoi(90, w=1.0), [(0.0, 1), (0.1, 0)]), c, (150, 88, 88), 0.35)  # boursouflures
	g.output(c, 0.3)

	g = new("Tongue")
	c = g.mix(g.ramp(g.noise(50, 5), [(0.3, 0), (0.7, 1)]), (126, 60, 64), (96, 42, 50))
	c = g.mix(g.ramp(g.noise(14, 4, w=2.0), [(0.5, 0), (0.66, 1)]), c, (160, 136, 112), 0.45)  # langue chargée
	c = g.mix(g.ramp(g.voronoi(220), [(0.0, 1), (0.15, 0)]), c, (150, 90, 90), 0.3)  # papilles
	g.output(c, 0.4)

	# Accessoires : Roblox ignore la simple couleur d'une matière à l'import du FBX
	# (ils sortaient gris clair), ils sont donc peints puis cuits en texture eux aussi.
	g = new("Metal")  # vieux fer terni, rouille et crasse
	c = g.mix(g.ramp(g.noise(30, 4), [(0.3, 0), (0.7, 1)]), (78, 74, 66), (112, 106, 90))
	c = g.mix(g.ramp(g.noise(60, 6, w=2.0), [(0.55, 0), (0.7, 1)]), c, (122, 66, 34), 0.85)  # rouille
	c = g.mix(g.ramp(g.noise(18, 3, w=4.0), [(0.5, 0), (0.75, 1)]), c, (40, 32, 24), 0.75)  # crasse
	c = g.mix(g.ramp(g.streaks((400, 400, 8)), [(0.62, 0), (0.7, 1)]), c, (150, 144, 124), 0.45)  # rayures
	g.output(c, 0.45)

	g = new("Cord")  # cordon tressé rouge sombre, graisseux
	c = g.mix(g.ramp(g.streaks((5, 5, 300)), [(0.35, 0), (0.65, 1)]), (98, 22, 22), (138, 36, 30))
	c = g.mix(g.ramp(g.noise(25, 4, w=3.0), [(0.5, 0), (0.75, 1)]), c, (46, 16, 14), 0.75)  # crasse
	g.output(c, 0.9)

	g = new("Badge")  # carte plastifiée jaunie et tachée
	c = g.mix(g.ramp(g.noise(40, 4), [(0.3, 0), (0.7, 1)]), (204, 196, 166), (176, 162, 122))
	c = g.mix(g.ramp(g.noise(12, 5, w=5.0), [(0.55, 0), (0.7, 1)]), c, (96, 30, 24), 0.8)  # sang séché
	g.output(c, 0.35)

	g = new("Dark")  # fente du sifflet, photo du badge : presque noir mais pas uni
	c = g.mix(g.ramp(g.noise(40, 3), [(0.3, 0), (0.7, 1)]), (20, 14, 12), (44, 36, 30))
	g.output(c, 0.6)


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


def build_eyes(body, to_studs, tex_folder):
	"""Vrais yeux : l'intérieur des paupières d'origine est repoussé dans la tête et un globe
	peint (sclère injectée de sang, iris, pupille) prend sa place derrière les paupières."""
	rng = np.random.default_rng(5)
	centers = []
	for ex, ez in SRC_EYES_CM:
		e = to_studs(ex, 0, ez)
		side = 1 if e.x > 0 else -1
		cx, cz = e.x + side * EYE_SHIFT[0], e.z + EYE_SHIFT[1]
		p, _ = m.surface(body, (cx, -8, cz))
		centers.append(Vector((cx, p.y, cz)))
	EYES_POS[:] = centers
	# Direction du visage : le dos voûté penche la tête (le front avance plus que le menton).
	slope = -2 * HUNCH_K * (centers[0].z - HUNCH_FROM) if centers[0].z > HUNCH_FROM else 0.0
	face_n = Vector((0, -1, slope)).normalized()

	# Orbites : les sommets dans l'ouverture des paupières reculent (le bord ne bouge pas).
	a, b = EYE_OPEN
	moved = 0
	for v in body.data.vertices:
		for c in centers:
			q = ((v.co.x - c.x) / a) ** 2 + ((v.co.z - c.z) / b) ** 2
			if q < 1 and abs(v.co.y - c.y) < 0.05:
				v.co -= face_n * 0.05 * min(1.0, (1 - q) / 0.35)
				moved += 1
	body.data.update()
	print(f"  orbites : {moved} sommets reculés")

	# Texture des deux yeux côte à côte, puis les globes.
	from PIL import Image

	sheet = Image.new("RGB", (EYE_TEX * 2, EYE_TEX))
	for k, kind in enumerate(EYE_KIND):
		sheet.paste(paint_eye(kind, rng), (EYE_TEX * k, 0))
	os.makedirs(tex_folder, exist_ok=True)
	path = os.path.join(tex_folder, "Moui_Eyes.png")
	sheet.save(path)
	mat = eye_material(path)
	balls = []
	for k, c in enumerate(centers):
		# Le devant du globe affleure l'ancienne surface de l'œil, le reste est sous les paupières.
		center = c - face_n * (EYEBALL_R - 0.002)
		bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, radius=EYEBALL_R, location=center)
		ball = bpy.context.object
		ball.name = f"Eye{k}"
		for loop_uv in ball.data.uv_layers.active.data:  # moitié de l'image de cet œil
			loop_uv.uv.x = loop_uv.uv.x * 0.5 + 0.5 * k
		side = 1 if c.x > 0 else -1
		gx, gy, gz = EYE_GAZE[k]
		gaze = (face_n + Vector((gx * side, gy, gz))).normalized()
		ball.rotation_mode = "QUATERNION"
		ball.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(gaze)
		bpy.ops.object.transform_apply(rotation=True)
		ball.data.materials.append(mat)
		for poly in ball.data.polygons:
			poly.use_smooth = True
		balls.append(ball)
	m.EYE_C = [(c.x, c.y + 0.06, c.z) for c in centers]  # orbites sombres (peinture de la peau)
	m.EYE_R = (0.11, 0.2, 0.08)
	m.EYE_RIMS = [((c.x, c.y, c.z), (0.075, 0.09, 0.042)) for c in centers]  # paupières irritées
	return m.join("Eyes", balls)


def build_head_details(body, to_studs):
	"""Bouche creusée en grimace. Renvoie la pièce « Face » (dents, gencives, langue)."""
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

	# Lèvre du haut et lèvre du bas séparément : la tête penchée met le bas plus en arrière.
	lips = {"Up": {}, "Down": {}}
	for i in range(-10, 11):
		x = i * 0.0125
		top, bottom = edges(x)
		lips["Up"][i] = m.surface(body, (x, -8, top + 0.02))[0].y
		lips["Down"][i] = m.surface(body, (x, -8, bottom - 0.025))[0].y

	def lip(x, row):
		return lips[row][max(-10, min(10, round(x / 0.0125)))]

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
	def inside_mouth(c):  # fond de la bouche (ancienne cavité comprise) : sombre, pas de peau
		# Près de l'ouverture : seulement entre les deux lèvres (le menton reste de la peau).
		top, bottom = edges(max(-half_w, min(half_w, c.x)))
		near = abs(c.x) < half_w and bottom - 0.005 < c.z < top + 0.005 and c.y > arc(c.x, 0.03)
		deep = (c.x / (half_w * 1.15)) ** 2 + ((c.z - mz) / (half_h * 2.0)) ** 2 < 1 and c.y > arc(c.x, 0.12)
		return near or deep

	# Les encoches des lèvres gardent la peau : en matière « Mouth », elles sortaient en
	# éclats noirs pointus au bord des lèvres.
	def wall(c):  # le tranchant des lèvres garde la peau : seule la paroi en retrait s'assombrit
		return c.y > lip(c.x, "Up" if c.z > mz else "Down") + 0.012

	carve_open(body, cutter, cut.blobs[:3], inside_mouth, wall)

	parts += build_teeth(edges, lip, half_w, mz)
	return m.join("Face", parts)


def build_teeth(edges, lip, half_w, mz):
	"""Dentition complète mais abîmée : incisives, canines en crocs, prémolaires, de
	travers, cassées ou manquantes ; gencives gonflées entre les dents ; langue chargée."""
	from mathutils import Euler, Matrix

	rng = np.random.default_rng(23)
	parts = []
	for row, specs, inset in (("Up", TEETH_UP, 0.032), ("Down", TEETH_DOWN, 0.036)):
		up = row == "Up"
		span = 2 * half_w * (0.86 if up else 0.8)
		total = sum(s[1] for s in specs) + 0.003 * (len(specs) - 1)
		f = min(1.0, span / total)
		x = -total * f / 2
		bounds = [x]
		sc = m.Sculpt()

		def gum_z(x_):
			top, bottom = edges(x_)
			return top if up else bottom

		def depth_at(x_, extra):
			return lip(x_, row) + inset + extra + 0.06 * (x_ / half_w) ** 2  # arcade dentaire

		for i, (kind, width, length, depth) in enumerate(specs):
			width, length, depth = width * f, length * f, depth * f
			xc = x + width / 2
			x += width + 0.003 * f
			bounds.append(x)
			damage = TEETH_DAMAGE.get((row, i), 0.0)
			root = Vector((xc, depth_at(xc, 0.0), gum_z(xc) + (0.007 if up else -0.007)))
			if damage is None:  # dent arrachée : la gencive se referme sur le vide
				sc.blob(root + Vector((0, 0.004, 0.006 if up else -0.006)), (width * 0.45, 0.014, 0.01))
				continue
			sc.blob(root + Vector((0, -0.004, 0.002 if up else -0.002)), (width * 0.5, 0.013, 0.014))  # bosse de la racine
			obj = tooth(f"Tooth{row}{i}", kind, width, length * rng.uniform(0.92, 1.08), depth, damage, rng)
			# Orientation : vers le bas (haut) ou le haut (bas), face avant vers l'extérieur de
			# l'arcade, puis de travers.
			base = Matrix.Rotation(math.pi, 4, "Y") if up else Matrix.Identity(4)
			twist = Matrix.Rotation(rng.normal(0, 0.18), 4, "Z")
			# (pointes du haut un peu vers l'avant, comme des dents qui débordent)
			tilt = Euler((rng.normal(0, 0.09) + (-0.12 if up else 0.05), rng.normal(0, 0.08), 0)).to_matrix().to_4x4()
			yaw = Matrix.Rotation(0.8 * xc / half_w, 4, "Z")
			obj.matrix_world = Matrix.Translation(root) @ yaw @ tilt @ base @ twist
			m.activate(obj)
			bpy.ops.object.transform_apply(location=True, rotation=True)
			m.finish(obj, "Teeth", smooth=True)
			parts.append(obj)
		# Gencive : un bourrelet continu, des papilles qui descendent entre les dents.
		xs = np.arange(bounds[0] - 0.01, bounds[-1] + 0.011, 0.008)
		for x_ in xs:
			sc.blob((x_, depth_at(x_, 0.006), gum_z(x_) + (0.013 if up else -0.013)), (0.012, 0.024, 0.016))
		for x_ in bounds[1:-1]:
			sc.blob((x_, depth_at(x_, -0.003), gum_z(x_) + (-0.003 if up else 0.003)), (0.006, 0.01, 0.011))
		parts.append(sc.build(f"Gum{row}", "Gum", voxel=0.0035, smooth=4, lump=0.002, lump_size=0.02, max_tris=3500))

	# Langue gonflée au fond de la bouche, derrière les dents du bas.
	_, bottom = edges(0.0)
	sc = m.Sculpt()
	sc.blob((0, lip(0, "Down") + 0.1, bottom + 0.012), (0.08, 0.06, 0.024))
	sc.blob((0, lip(0, "Down") + 0.068, bottom + 0.018), (0.055, 0.03, 0.018))
	parts.append(sc.build("Tongue", "Tongue", voxel=0.005, smooth=5, lump=0.002, lump_size=0.03, max_tris=1500))
	return parts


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


def build_whistle(body, to_studs):
	"""Sifflet de surveillant sur un cordon qui fait vraiment le tour du cou : haut sur la
	nuque, il descend sur les côtés et se rejoint en V sur le haut de la poitrine, où pend
	le sifflet (anneau, embout, barillet) posé à plat sur la peau."""
	vs = world_verts(body)
	chin = to_studs(0, 0, 178).z
	# Hauteurs : V sur le haut de la poitrine, base du cou sur les côtés, nuque derrière.
	z_front, z_side, z_back = chin - 0.5, chin, chin + 0.18

	def neck_center(z):
		band = vs[(np.abs(vs[:, 2] - z) < 0.04) & (np.abs(vs[:, 0]) < 0.6)]
		return (band[:, 1].min() + band[:, 1].max()) / 2

	def around(a, z):
		"""Point du cou vu depuis la direction a (0 = devant, pi/2 = gauche de Moui)."""
		d = Vector((math.sin(a), -math.cos(a), 0))
		return m.surface(body, Vector((0, neck_center(z), z)) + d * 3, -d)

	# Tour du cou par l'arrière, d'un côté à l'autre (plus haut sur la nuque).
	back = []
	n_back = 36
	for j in range(n_back + 1):
		a = math.pi / 2 + math.pi * j / n_back
		back.append(around(a, z_side + (z_back - z_side) * math.sin(math.pi * j / n_back)))
	# Les deux brins descendent devant, du côté du cou jusqu'à la pointe du V.
	def strand(x_end, count=14):
		pts_ = []
		for i in range(count):
			t = i / count
			x = x_end * t
			z = z_front + (z_side - z_front) * t**0.85
			pts_.append(m.surface(body, (x, -8, z)))
		return pts_

	left = strand(back[0][0].x * 0.92)
	right = strand(back[-1][0].x * 0.92)
	hits = left + back + right[::-1][:-1]
	pts = [p + n * 0.024 for p, n in hits]
	normals = [n for _, n in hits]
	curve = bpy.data.curves.new("Cord", "CURVE")
	curve.dimensions = "3D"
	spline = curve.splines.new("NURBS")
	spline.points.add(len(pts) - 1)
	for sp, p in zip(spline.points, pts):
		sp.co = (p.x, p.y, p.z, 1.0)
	spline.use_cyclic_u = True
	spline.order_u = 3
	curve.bevel_depth = 0.018
	curve.bevel_resolution = 1
	curve.resolution_u = 3
	cord = bpy.data.objects.new("Cord", curve)
	bpy.context.collection.objects.link(cord)
	m.activate(cord)
	bpy.ops.object.convert(target="MESH")
	cord = bpy.context.object
	m.finish(cord, "Cord", smooth=True)

	# Le sifflet pend au point bas du V : anneau, embout, puis le barillet posé sur la peau.
	# (Plus gros qu'en vrai, pour qu'on le voie bien en jeu.)
	front = 0  # pointe du V
	n0 = normals[front]
	down = (Vector((0, 0, -1)) - n0 * n0.z).normalized()
	side = down.cross(n0).normalized()
	hook = pts[front] + down * 0.02

	def on_chest(pos, lift):
		p, n = m.surface(body, pos + n0 * 2, -n0)
		return p + n * lift

	ring = m.torus("WhistleRing", hook, 0.03, 0.008, "Metal", seg=16)
	ring.rotation_mode = "QUATERNION"
	ring.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(side)
	m.activate(ring)
	bpy.ops.object.transform_apply(rotation=True)
	top = on_chest(hook + down * 0.035, 0.05)
	bottom = on_chest(hook + down * 0.14, 0.05)
	mouthpiece = m.cylinder("WhistleMouth", top, bottom, 0.036, "Metal", 4)
	barrel_c = on_chest(hook + down * 0.2, 0.055)
	barrel = m.cylinder("WhistleBarrel", barrel_c - n0 * 0.045, barrel_c + n0 * 0.045, 0.075, "Metal", 24, smooth=True)
	slot = m.box("WhistleSlot", top.lerp(bottom, 0.85) + n0 * 0.028, (0.05, 0.016, 0.03), "Dark")
	return m.join("Whistle", [cord, ring, barrel, mouthpiece, slot])


def build_badge(center):
	"""Badge de surveillant pincé à la ceinture : carte jaunie, bande rouge en haut,
	photo sombre, lignes de texte et pince en métal (lisible même de loin)."""
	rot = (0.1, 0, 0.2)
	mat = Euler(rot).to_matrix()

	def at(dy, dz, dx=0.0):  # position sur la carte (dy : largeur, dz : hauteur, dx : vers l'extérieur)
		return center + mat @ Vector((dx, dy, dz))

	parts = [
		m.box("BadgeCard", center, (0.04, 0.3, 0.2), "Badge", rot=rot),
		m.box("BadgeStripe", at(0, 0.075, 0.012), (0.024, 0.302, 0.05), "Cord", rot=rot),
		m.box("BadgePhoto", at(0.08, -0.02, 0.012), (0.024, 0.09, 0.1), "Dark", rot=rot),
		m.box("BadgeClip", at(0, 0.115, -0.01), (0.05, 0.07, 0.06), "Metal", rot=rot),
	]
	for i, (dz, width) in enumerate(((0.01, 0.12), (-0.03, 0.1), (-0.065, 0.13))):
		parts.append(m.box(f"BadgeLine{i}", at(-0.04, dz, 0.012), (0.022, width, 0.014), "Dark", rot=rot))
	return m.join("Badge", parts)


def build_props(body, belt, waist, to_studs):
	props = [build_whistle(body, to_studs)]
	# Badge et trousseau de clés accrochés à la ceinture, sur les côtés.
	bv = world_verts(belt)
	right = Vector(bv[bv[:, 0].argmin()])
	left = Vector(bv[bv[:, 0].argmax()])
	props.append(build_badge(left + Vector((0.03, -0.05, -0.15))))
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


def build(source, tex_folder):
	body, shorts, to_studs, _ = load_base(source)
	custom_materials()
	eyes = build_eyes(body, to_studs, tex_folder)
	face = build_head_details(body, to_studs)
	# La peau est une matière peinte : elle doit être créée après avoir placé les repères.
	m.MATERIALS.pop("Skin", None)
	# finish() remet toutes les faces sur la peau : on garde celles du fond de la bouche.
	mouth = [p.index for p in body.data.polygons if body.data.materials[p.material_index].name.startswith("Mouth")]
	m.finish(body, "Skin", smooth=True)
	body.data.materials.append(m.material("Mouth"))
	for i in mouth:
		body.data.polygons[i].material_index = 1
	clothes, belt, waist = build_clothes(body, shorts, to_studs)
	props = build_props(body, belt, waist, to_studs)
	objs = [body, face, eyes] + clothes + props
	# Une pièce par type : plus simple à importer et à colorer dans Roblox.
	groups = {}
	for o in objs[3:]:
		key = o.name.rstrip("0123456789")
		for prefix in ("LeftLegWrap", "RightLegWrap", "LeftWrap", "RightWrap"):
			if o.name.startswith(prefix):
				key = prefix
		groups.setdefault(key, []).append(o)
	merged = [body, face, eyes]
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
	eyes = (EYES_POS[0] + EYES_POS[1]) / 2
	m.render_view(os.path.join(folder, "moui_yeux.png"), tuple(eyes + Vector((-0.1, -1.2, 0.04))), tuple(eyes), 70)
	m.render_view(os.path.join(folder, "moui_bouche.png"), tuple(mc + Vector((-0.12, -0.9, 0.05))), tuple(mc + Vector((0, 0.03, 0))), 70)
	m.render_view(os.path.join(folder, "moui_collier.png"), tuple(mc + Vector((-0.8, -2.8, -0.7))), tuple(mc + Vector((0, 0.3, -0.55))), 50)
	belt = [o for o in bpy.data.objects if o.name in ("Badge", "Keys")]
	if belt:
		mid = sum((Vector(o.matrix_world.translation) + o.data.vertices[0].co for o in belt), Vector()) / len(belt)
		m.render_view(os.path.join(folder, "moui_ceinture.png"), tuple(mid + Vector((-0.6, -5.5, 0.5))), tuple(mid), 45)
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

	out = os.path.dirname(os.path.abspath(args.export)) if args.export else (args.preview or ".")
	objs = build(os.path.abspath(args.source), os.path.join(out, "textures"))
	m.count_tris(objs)
	if not args.no_bake:
		m.TEXTURE_SIZE["Body"] = 2048
		m.TEXTURE_SIZE["Trousers"] = 2048
		m.TEXTURE_SIZE["Boots"] = 1024
		m.TEXTURE_SIZE["Face"] = 1024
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
