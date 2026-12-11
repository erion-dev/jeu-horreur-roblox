"""
Squelette d'animation de Moui Barley (Blender en module).

Prend le FBX produit par tools/gen_moui_from_base.py (pose de base, bras écartés), lui
ajoute un squelette de 19 os et calcule l'influence de chaque os sur chaque sommet
(distance aux os, avec des zones interdites : le ventre ne suit pas les cuisses, le torse
ne suit pas les avant-bras...), puis réexporte un FBX avec textures intégrées.

Les os portent des noms français (pas les noms R15 de Roblox : l'import les garde
alors comme de simples os de maillage animés par script, voir MouiAnimationController).
Repère du modèle : x vers la gauche de Moui, -y vers l'avant (il regarde -y), z en haut,
en studs (pieds à z = 0, sommet du crâne à 8,2).

Usage (le FBX d'entrée peut déjà avoir un squelette : il est remplacé) :
    python3 tools/rig_moui.py --input assets/models/MouiBarley.fbx \\
        --output assets/models/MouiBarley.fbx [--poses poses.json --preview <dossier>]

--poses : poses calculées par src/shared/MouiPose.luau (dev/tests/mouipose_export.luau)
pour vérifier les déformations en image avant l'envoi dans Roblox.
"""

import argparse
import json
import math
import os
import sys

import bpy  # avant bmesh : bmesh n'existe qu'une fois bpy chargé
import bmesh  # noqa: E402
import numpy as np
from mathutils import Matrix, Quaternion, Vector

# --------------------------------------------------------------------- squelette

# nom -> (parent, tête, queue) ; côté gauche de Moui = x positif. Le côté droit (D) est
# le miroir du gauche (G).
SPINE = {
	"Racine": (None, (0, 0.25, 0.0), (0, 0.25, 1.0)),
	"Bassin": ("Racine", (0, 0.25, 3.55), (0, 0.35, 4.7)),
	"Ventre": ("Bassin", (0, 0.35, 4.7), (0, 0.4, 5.9)),
	"Poitrine": ("Ventre", (0, 0.4, 5.9), (0, 0.42, 6.85)),
	"Cou": ("Poitrine", (0, 0.42, 6.85), (0, 0.12, 7.3)),
	"Tete": ("Cou", (0, 0.12, 7.3), (0, -0.12, 8.15)),
}
LEFT = {
	"Bras": ("Poitrine", (1.22, 0.58, 6.38), (1.97, 0.47, 5.62)),
	"AvantBras": ("Bras", (1.97, 0.47, 5.62), (2.62, -0.02, 4.95)),
	"Main": ("AvantBras", (2.62, -0.02, 4.95), (3.12, -0.12, 4.1)),
	"Cuisse": ("Bassin", (0.55, 0.12, 3.35), (0.76, 0.42, 1.95)),
	"Jambe": ("Cuisse", (0.76, 0.42, 1.95), (0.78, 0.33, 0.68)),
	"Pied": ("Jambe", (0.78, 0.33, 0.68), (0.84, -0.6, 0.15)),
}


def bones():
	out = dict(SPINE)
	for side, sign in (("G", 1), ("D", -1)):
		for name, (parent, head, tail) in LEFT.items():
			p = parent if parent in SPINE else parent + side
			out[name + side] = (p, (head[0] * sign, head[1], head[2]), (tail[0] * sign, tail[1], tail[2]))
	return out


BONES = bones()
DEFORM = [n for n in BONES if n != "Racine"]


def smoothstep(a, b, x):
	t = np.clip((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3 - 2 * t)


# --------------------------------------------------------------------- influences


def segment_distance(p, a, b):
	ab = b - a
	t = np.clip(((p - a) @ ab) / (ab @ ab), 0.0, 1.0)
	return np.linalg.norm(p - (a + t[:, None] * ab), axis=1)


def masks(p, name):
	"""Facteur (0 à 1) d'un os pour chaque sommet : zones où l'os n'a pas le droit d'agir."""
	x, y, z = p[:, 0], p[:, 1], p[:, 2]
	side = 1 if name.endswith("G") else -1
	sx = x * side  # position vers l'extérieur du côté de l'os
	base = name[:-1] if name[-1] in "GD" and name not in SPINE else name
	ones = np.ones(len(p))
	if base == "Bras":
		return smoothstep(0.95, 1.35, sx) * smoothstep(4.0, 4.8, z)
	if base in ("AvantBras", "Main"):
		return smoothstep(1.5, 1.8, sx) * smoothstep(3.6, 4.2, z)
	if base in ("Cuisse", "Jambe", "Pied"):
		low = smoothstep(3.6, 3.05, z)  # rien au-dessus de la taille (ventre, ceinture)
		belly = 1 - smoothstep(-0.55, -0.85, y) * smoothstep(2.9, 3.3, z)  # ventre qui pend
		f = low * belly * smoothstep(-0.12, 0.12, sx)
		if base == "Pied":
			f *= smoothstep(1.0, 0.75, z)
		if base == "Cuisse":
			f *= smoothstep(0.9, 1.5, z)
		return f
	if base in ("Bassin", "Ventre", "Poitrine"):
		arm = 1 - smoothstep(1.35, 1.75, np.abs(x)) * smoothstep(4.3, 4.9, z)
		f = arm
		if base == "Bassin":
			f *= smoothstep(1.9, 2.7, z)
		if base == "Poitrine":
			f *= smoothstep(4.6, 5.2, z)
		return f
	if base == "Cou":
		return smoothstep(6.4, 6.8, z)
	if base == "Tete":
		return smoothstep(6.9, 7.2, z)
	return ones


def compute_weights(p, allowed, power=4.0):
	"""Poids normalisés (sommets × os autorisés), 4 os au plus par sommet."""
	w = np.zeros((len(p), len(allowed)))
	for j, name in enumerate(allowed):
		_, head, tail = BONES[name]
		d = segment_distance(p, np.array(head, float), np.array(tail, float))
		w[:, j] = masks(p, name) / (d + 0.05) ** power
	return normalize(w)


def normalize(w, keep=4, floor=0.02):
	w = np.where(np.isfinite(w), w, 0)
	s = w.sum(axis=1, keepdims=True)
	w = np.where(s > 0, w / np.where(s > 0, s, 1), 0)
	if w.shape[1] > keep:
		cut = -np.sort(-w, axis=1)[:, keep - 1 : keep]
		w = np.where(w >= cut, w, 0)
	w = np.where(w >= floor, w, 0)
	s = w.sum(axis=1, keepdims=True)
	return np.where(s > 0, w / np.where(s > 0, s, 1), 0)


def smooth(w, edges, iterations=4, keep_self=0.5):
	"""Lisse les poids le long des arêtes du maillage (évite les cassures)."""
	if len(edges) == 0:
		return w
	n = len(w)
	deg = np.bincount(edges.ravel(), minlength=n).astype(float)
	for _ in range(iterations):
		acc = np.zeros_like(w)
		np.add.at(acc, edges[:, 0], w[edges[:, 1]])
		np.add.at(acc, edges[:, 1], w[edges[:, 0]])
		mean = np.where(deg[:, None] > 0, acc / np.maximum(deg, 1)[:, None], w)
		w = keep_self * w + (1 - keep_self) * mean
	return normalize(w)


def assign(obj, names, w):
	for j, name in enumerate(names):
		group = obj.vertex_groups.get(name) or obj.vertex_groups.new(name=name)
		col = w[:, j]
		for i in np.nonzero(col > 0)[0]:
			group.add([int(i)], float(col[i]), "REPLACE")


# --------------------------------------------------------------------- nettoyage


def remove_strays(obj, body_box, margin=1.0):
	"""Supprime les morceaux isolés loin du corps (un bout de sifflet traînait au sol)."""
	bm = bmesh.new()
	bm.from_mesh(obj.data)
	bm.verts.ensure_lookup_table()
	lo, hi = body_box
	seen, removed = set(), 0
	for v in bm.verts:
		if v.index in seen:
			continue
		stack, comp = [v], []
		seen.add(v.index)
		while stack:
			a = stack.pop()
			comp.append(a)
			for e in a.link_edges:
				b = e.other_vert(a)
				if b.index not in seen:
					seen.add(b.index)
					stack.append(b)
		c = sum((obj.matrix_world @ q.co for q in comp), Vector()) / len(comp)
		inside = all(lo[k] - margin <= c[k] <= hi[k] + margin for k in range(3))
		if not inside:
			bmesh.ops.delete(bm, geom=comp, context="VERTS")
			removed += len(comp)
	bm.to_mesh(obj.data)
	bm.free()
	return removed


def world_points(obj):
	n = len(obj.data.vertices)
	co = np.empty(n * 3)
	obj.data.vertices.foreach_get("co", co)
	co = co.reshape(n, 3)
	mw = np.array(obj.matrix_world)
	return co @ mw[:3, :3].T + mw[:3, 3]


def mesh_edges(obj):
	n = len(obj.data.edges)
	e = np.empty(n * 2, dtype=np.int64)
	obj.data.edges.foreach_get("vertices", e)
	return e.reshape(n, 2)


# --------------------------------------------------------------------- construction


def build_armature():
	data = bpy.data.armatures.new("SqueletteMoui")
	arm = bpy.data.objects.new("SqueletteMoui", data)
	bpy.context.scene.collection.objects.link(arm)
	bpy.context.view_layer.objects.active = arm
	arm.select_set(True)
	bpy.ops.object.mode_set(mode="EDIT")
	for name, (_, head, tail) in BONES.items():
		b = data.edit_bones.new(name)
		b.head, b.tail = Vector(head), Vector(tail)
		b.roll = 0
		b.use_deform = name != "Racine"
	for name, (parent, _, _) in BONES.items():
		if parent:
			data.edit_bones[name].parent = data.edit_bones[parent]
			data.edit_bones[name].use_connect = False
	bpy.ops.object.mode_set(mode="OBJECT")
	return arm


def side_of(name):
	return "G" if name.startswith("Left") else "D"


def rig(objs, arm):
	report = {}
	for o in objs:
		p = world_points(o)
		name = o.name
		if name == "Body" or name == "Trousers":
			allowed = DEFORM
			w = compute_weights(p, allowed)
			w = smooth(w, mesh_edges(o), iterations=6 if name == "Body" else 4)
		elif name == "Belt":
			allowed = ["Bassin", "Ventre"]
			w = compute_weights(p, allowed)
		elif name in ("Face", "Eyes"):
			allowed, w = ["Tete"], np.ones((len(p), 1))
		elif name in ("Keys", "Badge"):
			allowed, w = ["Bassin"], np.ones((len(p), 1))
		elif name == "Whistle":
			allowed = ["Poitrine", "Cou"]
			cou = smoothstep(6.75, 7.05, p[:, 2])
			w = np.stack([1 - cou, cou], axis=1)
		elif name == "Boots":
			s = np.where(p[:, 0] > 0, 0, 1)  # 0 : gauche, 1 : droite
			allowed = ["PiedG", "JambeG", "PiedD", "JambeD"]
			leg = smoothstep(0.5, 0.8, p[:, 2])
			w = np.zeros((len(p), 4))
			w[np.arange(len(p)), 2 * s] = 1 - leg
			w[np.arange(len(p)), 2 * s + 1] = leg
		elif name.endswith("LegWrap"):
			allowed, w = ["Jambe" + side_of(name)], np.ones((len(p), 1))
		elif name.endswith("Wrap"):
			sd = side_of(name)
			allowed = ["AvantBras" + sd, "Main" + sd]
			w = compute_weights(p, allowed)
		else:
			allowed, w = ["Bassin"], np.ones((len(p), 1))
			print("objet inconnu, attaché au bassin :", name)
		w = normalize(w)
		missing = int((w.sum(axis=1) < 0.99).sum())
		if missing:
			# Sommet sans aucun os (zone interdite partout) : l'os le plus proche.
			lonely = np.nonzero(w.sum(axis=1) < 0.99)[0]
			for i in lonely:
				d = [segment_distance(p[i : i + 1], np.array(BONES[b][1], float), np.array(BONES[b][2], float))[0] for b in allowed]
				w[i] = 0
				w[i, int(np.argmin(d))] = 1
		assign(o, allowed, w)
		o.parent = arm
		o.matrix_parent_inverse = arm.matrix_world.inverted()
		mod = o.modifiers.new("Squelette", "ARMATURE")
		mod.object = arm
		report[name] = {"sommets": len(p), "os": len(allowed), "sans_os_corriges": missing}
	return report


# --------------------------------------------------------------------- poses (aperçu)

# Repère de Moui (comme dans Roblox) : X vers sa droite, Y en haut, Z vers l'arrière.
# Dans Blender : sa droite = -x, le haut = +z, l'arrière = +y.
TO_BLENDER = Matrix(((-1, 0, 0), (0, 0, 1), (0, 1, 0)))


def euler_xyz(rx, ry, rz):
	# Même convention que CFrame.Angles(rx, ry, rz) de Roblox : Rx * Ry * Rz.
	return Matrix.Rotation(rx, 3, "X") @ Matrix.Rotation(ry, 3, "Y") @ Matrix.Rotation(rz, 3, "Z")


def apply_pose(arm, pose):
	for pb in arm.pose.bones:
		pb.rotation_mode = "QUATERNION"
		pb.rotation_quaternion = Quaternion()
		pb.location = Vector()
	for name, values in pose.items():
		pb = arm.pose.bones.get(name)
		if not pb:
			continue
		r_model = euler_xyz(*values["r"])
		r_blender = TO_BLENDER @ r_model @ TO_BLENDER.transposed()
		q_rest = pb.bone.matrix_local.to_3x3()
		local = q_rest.inverted() @ r_blender @ q_rest
		pb.rotation_quaternion = local.to_quaternion()
		if "o" in values:
			pb.location = q_rest.inverted() @ (TO_BLENDER @ Vector(values["o"]))
	bpy.context.view_layer.update()


def render_poses(arm, poses, folder):
	sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
	import gen_moui_barley as m  # rendu des aperçus (lumières, caméra)

	os.makedirs(folder, exist_ok=True)
	m.setup_render()
	bpy.context.scene.render.resolution_x = 900
	bpy.context.scene.render.resolution_y = 900
	for name, pose in poses.items():
		apply_pose(arm, pose)
		m.render_view(os.path.join(folder, f"pose_{name}_face.png"), (-6, -15, 4.8), (0, 0, 4.1), 38)
		m.render_view(os.path.join(folder, f"pose_{name}_profil.png"), (15, -2, 4.8), (0, 0, 4.1), 38)
		print("pose rendue :", name, flush=True)
	apply_pose(arm, {})


# --------------------------------------------------------------------- programme


def main():
	argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
	parser = argparse.ArgumentParser()
	parser.add_argument("--input", required=True)
	parser.add_argument("--output")
	parser.add_argument("--poses")
	parser.add_argument("--preview")
	args = parser.parse_args(argv)

	bpy.ops.wm.read_factory_settings(use_empty=True)
	bpy.ops.import_scene.fbx(filepath=os.path.abspath(args.input))
	objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
	# FBX déjà équipé d'un squelette : on le retire (le maillage est en pose de repos).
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
	for o in objs:
		bpy.context.view_layer.objects.active = o
		o.select_set(True)
	bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
	body = bpy.data.objects["Body"]
	pts = world_points(body)
	box = (pts.min(axis=0), pts.max(axis=0))
	for o in objs:
		if o is not body:
			n = remove_strays(o, box)
			if n:
				print(f"{o.name} : {n} sommets isolés supprimés")

	arm = build_armature()
	report = rig(objs, arm)
	print(json.dumps(report, ensure_ascii=False))

	if args.output:
		bpy.ops.object.select_all(action="DESELECT")
		arm.select_set(True)
		for o in objs:
			o.select_set(True)
		bpy.ops.export_scene.fbx(
			filepath=os.path.abspath(args.output),
			use_selection=True,
			apply_scale_options="FBX_SCALE_UNITS",
			axis_forward="-Z",
			axis_up="Y",
			mesh_smooth_type="FACE",
			path_mode="COPY",
			embed_textures=True,
			add_leaf_bones=False,
			use_armature_deform_only=False,
			bake_anim=False,
		)
		print("FBX exporté :", args.output)
	if args.poses and args.preview:
		with open(args.poses, encoding="utf-8") as f:
			render_poses(arm, json.load(f), args.preview)


if __name__ == "__main__":
	main()
