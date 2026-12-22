# Sources du modèle de Moui Barley

- `machoire.obj` : mâchoires et dents extraites des **« Human Base Meshes » v1.4.1** de Blender
  Studio et de la communauté Blender (https://www.blender.org/download/demo-files/), licence
  **CC0**. `tools/moui_tenue.py` les tord, les jaunit et en casse.
- Le corps part de MakeHuman (**CC0**), voir `../makehuman/README.md`.
- Les matières (peau, toile, cuir, métal) sont peintes par script à partir de scans Poly Haven
  (**CC0**).
- Les balancements de la marche et de la course viennent de « The 100STYLE Dataset » d'Ian Mason
  (**CC-BY-4.0**) : `tools/gen_marche.py` télécharge les deux enregistrements utilisés
  (`Heavyset_FW`, `BigSteps_FR`) dans `~/.cache/100style`, ils ne sont pas dans le dépôt.

Le modèle se refabrique avec `python3 tools/gen_moui.py`, puis `python3 tools/gen_marche.py`.
