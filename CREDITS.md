# Crédits

Dans le jeu, ces crédits sont gravés sur une plaque au mur du parloir (`Plan.Parloir.Credits`,
`Builder:creditsPlaque`), avec l'adresse des licences : Roblox refuse les liens dans la
description du jeu. Les textes « à recopier dans la description » ci-dessous n'ont donc
aucune adresse.

## Modèles 3D

- **Moui Barley** (`assets/models/MouiBarley.fbx`, `tools/gen_moui.py`) est un modèle original
  sculpté par script. Son corps part du maillage de base, des cibles et du squelette de
  **MakeHuman** (**CC0**), ses mâchoires des « Human Base Meshes » de **Blender Studio**
  (**CC0**), ses matières de Poly Haven (**CC0**). Détails : `assets/source/moui/README.md`.
- **Ses mouvements** (balancement du bassin, du buste et des bras, `tools/gen_marche.py`)
  viennent de **« The 100STYLE Dataset » d'Ian Mason**
  (https://www.ianxmason.com/100style/), sous licence **CC-BY-4.0**
  (http://creativecommons.org/licenses/by/4.0/) ; conversion GLB de codepawl (Hugging Face).
  Modifié : cycles moyens transposés sur Moui, amplitude augmentée.
- **Ancien Moui** (plus utilisé, ni dans le jeu ni sur sa page) : `assets/source/zombie_fat/`, basé
  sur « Zombie fat »
  (https://sketchfab.com/3d-models/zombie-fat-4e7f3c1886504a2ab4ee2a8350970d7a)
  par **Wili34986** (https://sketchfab.com/Wili34986),
  sous licence **CC-BY-4.0** (http://creativecommons.org/licenses/by/4.0/). Tant que la page du jeu
  montre une image de l'ancien Moui, sa description garde ce nom.

> Texte à recopier dans la description du jeu sur Roblox (descriptions complètes dans les
> quatre langues : `assets/promo/DESCRIPTIONS.md`) :
> « Mouvements de Moui d'après "The 100STYLE Dataset" d'Ian Mason, licence CC-BY-4.0. »

### Décor (Khronos glTF Sample Assets)

Modèles du dépôt https://github.com/KhronosGroup/glTF-Sample-Assets, allégés, ternis et
recolorés par `tools/gen_decor_models.py` (détails : `assets/source/khronos/README.md`) :

- **Crâne** : « ScatteringSkull » par **Vladimir Petkovic**, licence **CC0**.
- **Canapé** du parloir : « SheenWoodLeatherSofa » par **Eric Chadwick**, licence
  **CC-BY-4.0** (http://creativecommons.org/licenses/by/4.0/) ; textures de **Fran
  Calvente** (CC0).
- **Fauteuils** : « ChairDamaskPurplegold » par **Eric Chadwick**, licence **CC-BY-4.0**.

> Texte à ajouter à la description du jeu sur Roblox :
> « Canapé et fauteuils basés sur "SheenWoodLeatherSofa" et "ChairDamaskPurplegold"
> d'Eric Chadwick (Khronos glTF Sample Assets), sous licence CC-BY-4.0. »

### Décor et matières (Poly Haven)

53 modèles (chaises, armoires, lits, horloges, valises, grille du parc...) et
24 matières scannées (plâtre, papier peint, carrelage, parquet, pierre, béton...) viennent de
https://polyhaven.com, tous en **CC0** (aucune obligation). La liste complète, objet par objet avec
son auteur, est dans `assets/source/polyhaven/README.md`. Merci à : Amal Kumar, Anzor Lezhava, Balen, Benny Weimer, Charles Nderitu, Charlotte Baglioni, Dimitrios Savva, Garreth Dean, Guillaume Monsergent, James Ray Cock, Jenelle van Heerden, Jorge Camacho, Josh Dean, Jurita Burger, Kirill Sannikov, Kosan Aziz, Kuutti Siitonen, Luca B, Luis José Fernández Rodríguez, MP, Mateusz Sadek, Maximilian Schuster, Miroslav Turura, Monsta3D, Rahul Chaudhary, Rico Cilliers, Rob Tuytel, Rohit Seervi, SV Garip, Sean Buckley, Sergej Majboroda, Sofia Pahaoja, Tina, Ulan Cabanilla, Yann Kervran, colormass.

Les autres meubles et objets sont fabriqués par script pour le jeu (`tools/gen_meubles.py`,
`tools/gen_objets.py`) et habillés de matières Poly Haven (**CC0**).

Les sept premiers modèles ont été importés avec l'extension **MCP for Blender** de Siddharth Ahuja
(https://github.com/ahujasid/mcp-for-blender, licence GPL-3.0), utilisée comme outil : son code
n'est ni dans le jeu ni dans le dépôt.

### Fantôme de la petite fille (MakeHuman)

Le corps de la petite fille qui apparaît au bout des couloirs (`assets/models/Fillette.fbx`,
`tools/gen_fantome.py`) part du maillage de base, des cibles et du squelette de **MakeHuman**
(https://github.com/makehumancommunity/makehuman), publiés en **CC0** (aucune obligation ;
merci à l'équipe MakeHuman). Chemise de nuit, cheveux et yeux sont faits pour le jeu, avec des
matières Poly Haven (**CC0**). Détails :
`assets/source/makehuman/README.md`.

### Portraits peints (tête scannée)

Les visages des tableaux (`assets/decals/Portrait1.png` à `Portrait4.png`, peints par
`tools/gen_tableaux.py`) partent de **« Infinite, 3D Head Scan » de Lee Perry-Smith**
(Infinite-Realities), sous licence **CC-BY-3.0**
(https://creativecommons.org/licenses/by/3.0/), « Based on a work at www.triplegangers.com ».
Modifié : pose, coiffure, barbe, vêtements, lunettes, éclairage et peinture numérique ; les
personnages sont inventés. Détails : `assets/source/leeperrysmith/README.md`.

> Texte à ajouter à la description du jeu sur Roblox :
> « Visages des portraits : d'après "Infinite, 3D Head Scan" de Lee Perry-Smith
> (Infinite-Realities, Triplegangers), sous licence Creative Commons Attribution 3.0. »

### Badges

Le crâne de la médaille « Nuit de cauchemar » est le même modèle **ScatteringSkull**
(Vladimir Petkovic, **CC0**). L'éclairage de studio des médailles est une image HDRI fournie
avec Blender (Poly Haven, **CC0**).

## Polices des images du décor

Les écritures des images de `assets/decals/` (dessins d'enfants, inscriptions, page,
règlement) utilisent des polices Google Fonts sous licence **SIL Open Font License 1.1**
(https://openfontlicense.org) : **Caveat**, **Rock Salt**, **Gochi Hand** et
**Special Elite**. Les noms frappés sur les médailles des badges et le titre de l'icône et des miniatures
(`assets/promo/`) utilisent **Cinzel** (même licence), l'accroche des miniatures **Special
Elite**. Seules les images sont dans le jeu, pas les polices.
