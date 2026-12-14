"""
Rendu Blender d'un coin de la carte exporté par dev/apercu/scene.luau (groupe électrogène,
bouts de verre, fenêtres...) : sert à juger un modèle sans ouvrir Roblox Studio.

Usage :
    lune run dev/apercu/scene.luau <dossier>/scene.json generateur
    python3 tools/apercu_scene.py --json <dossier>/scene.json --out <dossier> [--res 960x540]

Chaque caméra donne <nom>.png. « lamp » : la lampe torche du joueur (SpotLight tenu un peu
à droite et sous les yeux, comme en jeu) ; « fill » : lumière d'appoint douce pour voir
les détails dans le noir (pas dans le jeu). Réutilise les pièces, lampes et l'étalonnage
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


def main():
	argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else sys.argv[1:]
	parser = argparse.ArgumentParser()
	parser.add_argument("--json", required=True)
	parser.add_argument("--out", required=True)
	parser.add_argument("--res", default="960x540")
	parser.add_argument("--only", help="noms des caméras à rendre (a,b)")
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
		base.add_part(p, static)
	for light in data["lights"]:
		base.add_light(light, static)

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
