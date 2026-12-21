# Crédits

Dans le jeu, ces crédits sont gravés sur une plaque au mur du parloir (`Plan.Parloir.Credits`,
`Builder:creditsPlaque`), avec l'adresse des licences : Roblox refuse les liens dans la
description du jeu. Les textes « à recopier dans la description » ci-dessous n'ont donc
aucune adresse.

## Modèles 3D

- **Moui Barley** est basé sur « Zombie fat »
  (https://sketchfab.com/3d-models/zombie-fat-4e7f3c1886504a2ab4ee2a8350970d7a)
  par **Wili34986** (https://sketchfab.com/Wili34986),
  sous licence **CC-BY-4.0** (http://creativecommons.org/licenses/by/4.0/).
  Modifié : mise à l'échelle et posture, bouche, dents, yeux, vêtements, accessoires et textures
  (voir `tools/gen_moui_from_base.py`). Fichiers d'origine : `assets/source/zombie_fat/`.

> Texte à recopier dans la description du jeu sur Roblox :
> « Moui Barley est basé sur "Zombie fat" de Wili34986 (Sketchfab), sous licence CC-BY-4.0. »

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

### Décor (Poly Haven)

Modèles de https://polyhaven.com, tous en **CC0** (aucune obligation, merci aux auteurs),
préparés par `tools/gen_decor_models.py` (détails : `assets/source/polyhaven/README.md`) :

- **Chaise en bois** : « painted_wooden_chair_01 » par **Kuutti Siitonen**.
- **Table de chevet** : « painted_wooden_nightstand » par **Kirill Sannikov**.
- **Chevet sculpté** : « ClassicNightstand_01 » par **Kirill Sannikov**.
- **Fauteuil roulant** : « wheelchair_01 » par **Garreth Dean**.
- **Lit gothique** : « GothicBed_01 » par **Kirill Sannikov**.
- **Horloge comtoise** : « vintage_grandfather_clock_01 » par **James Ray Cock et Yann Kervran**.
- **Buste de marbre** : « marble_bust_01 » par **Rico Cilliers**.

Ils sont importés avec l'extension **MCP for Blender** de Siddharth Ahuja
(https://github.com/ahujasid/mcp-for-blender, licence GPL-3.0), utilisée comme outil : son code
n'est ni dans le jeu ni dans le dépôt.

### Fantôme de la petite fille (MakeHuman)

Le corps de la petite fille qui apparaît au bout des couloirs (`assets/models/Fillette.fbx`,
`tools/gen_fantome.py`) part du maillage de base, des cibles et du squelette de **MakeHuman**
(https://github.com/makehumancommunity/makehuman), publiés en **CC0** (aucune obligation ;
merci à l'équipe MakeHuman). Chemise de nuit, cheveux et yeux sont faits pour le jeu. Détails :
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
