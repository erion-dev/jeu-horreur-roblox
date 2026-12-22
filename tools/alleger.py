"""
Allège les modèles du décor déjà fabriqués, sans refaire leurs textures : relit le FBX, réduit ses
triangles au budget de tools/atelier.py (BUDGETS), le réécrit et met sa fiche à jour. Les
fabriques (gen_meubles, gen_objets, gen_decor_models) appliquent déjà le même budget : cet outil
sert quand on change un budget.

  python3 tools/alleger.py [Clé...]                  tous les modèles trop lourds, ou ceux-là
  python3 tools/alleger.py --apercu dossier Clé...   et un rendu de chacun
"""

import json
import os
import sys

import bpy
from mathutils import Matrix

import atelier
from gen_meubles import preview


def reload_model(key):
    """Le FBX dans une scène vide, remis debout comme pendant la fabrication (Z en haut)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=os.path.join(atelier.MODELS, key + ".fbx"))
    objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    for o in objs:
        o.data.transform(o.matrix_world)
        o.parent = None
        o.matrix_world = Matrix.Identity(4)
    return objs


def main():
    args = sys.argv[1:]
    out = None
    if "--apercu" in args:
        at = args.index("--apercu")
        out = args[at + 1]
        del args[at : at + 2]
    keys = args or sorted(n[:-5] for n in os.listdir(atelier.MODELS) if n.endswith(".json"))
    for key in keys:
        path = os.path.join(atelier.MODELS, key + ".json")
        with open(path, encoding="utf-8") as file:
            sheet = json.load(file)
        before = sheet["triangles"]
        if before > atelier.BUDGETS.get(key, atelier.BUDGET) * 1.05:
            objs = reload_model(key)
            lo, hi = atelier.bounds(objs)
            size = [round(v, 2) for v in hi - lo]
            if any(abs(a - b) > 0.03 for a, b in zip(size, sheet["taille"], strict=True)):
                sys.exit(f"{key} : taille relue {size}, fiche {sheet['taille']}")
            sheet["triangles"] = atelier.export(key, objs, lo, hi)
            with open(path, "w", encoding="utf-8") as file:
                json.dump(sheet, file, indent=1, ensure_ascii=False)
                file.write("\n")
            print(f"{key} : {before} -> {sheet['triangles']} triangles", flush=True)
        if out:
            preview(key, out)


if __name__ == "__main__":
    main()
