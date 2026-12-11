# Moui Barley — Document de conception

> Ce document regroupe les idées principales du jeu. Il sert de référence pour tout le développement.

## Histoire

Enfermé dans un internat lugubre, tu meurs de faim. Ta mission : te faufiler jusqu'à la chambre froide, voler de la nourriture et t'échapper avant que Moui Barley ne te trouve. Ce surveillant monstrueux rôde dans les couloirs sombres... Cache-toi, retiens ton souffle et ne fais aucun bruit. S'il te voit, cours !

## Le principe

- **Lieu :** un internat sombre, avec des couloirs, des dortoirs, une cuisine et une chambre froide.
- **Objectif :** atteindre la chambre froide, voler de la nourriture, puis s'échapper.
- **Le monstre :** Moui Barley, le surveillant, patrouille dans les couloirs. Il entend les bruits et poursuit le joueur s'il le voit.
- **Ce que fait le joueur :** il se faufile, se cache (dans des placards ou sous des lits), retient son souffle et court quand il est repéré.
- **Joueurs :** de 1 à 4, en coopération.

## Les systèmes à coder

1. **L'IA de Moui Barley :** patrouille, puis alerte au bruit, puis poursuite s'il voit un joueur, puis capture.
2. **Le bruit :** marcher fait un peu de bruit, courir beaucoup, s'accroupir presque pas.
3. **Les cachettes :** entrer et sortir d'une cachette. Retenir son souffle quand le monstre est proche, avec une jauge limitée.
4. **L'endurance :** pour le sprint.
5. **La partie :** salle d'attente pour 1 à 4 joueurs, puis lancement de la partie, puis victoire (tout le monde est sorti avec la nourriture) ou défaite.
6. **L'ambiance :** lampe torche, lumières qui clignotent, sons.

## Décisions prises

- **Vue :** le jeu se joue en **première personne**.
- **Joueur attrapé :** il n'est pas éliminé. Moui Barley l'emporte et l'enferme dans une **cage** (salle de retenue). Un coéquipier doit aller ouvrir la cage pour le libérer. Si tous les joueurs sont attrapés, c'est la défaite.
  - Il y a **plusieurs cages** réparties dans l'internat.
  - Moui Barley met les joueurs capturés dans des **cages différentes**, pour rendre les sauvetages plus difficiles.
  - **Capture :** s'il arrive à portée de bras (5 studs) pendant une poursuite, il prend le joueur **sur son épaule** et marche jusqu'à une cage. Pendant ce temps, il ne voit et n'entend plus personne.
  - **Choix de la cage :** la plus éloignée des autres prisonniers ; pour le premier, la plus proche.
  - **Libérer :** un joueur libre **maintient E** (1,2 s) devant la porte. La porte s'ouvre vers l'extérieur et se referme toute seule 5 s plus tard. Un prisonnier ne peut pas s'ouvrir lui-même. S'il se réinitialise, il réapparaît dans sa cage.
  - Après avoir enfermé quelqu'un, Moui ignore tout le monde pendant 4 s (le temps de fuir).
  - **Défaite :** quand tous les joueurs sont en cage, écran noir « Tout le monde a été attrapé » pendant 6 s, puis tout recommence : cages vidées, joueurs dans le dortoir A, Moui dans la salle de retenue.
- **La nourriture :** elle se trouve dans la chambre froide, l'objectif final du jeu. Une fois la nourriture volée, il faut s'échapper de l'internat.
- **La carte :** elle est entièrement construite par script (par Claude). Le créateur du jeu donne des ajustements, des idées et des exemples au fur et à mesure.

## L'internat : rez-de-chaussée

Plan de référence : tableau FigJam « Moui Barley – Plan de l'internat (rez-de-chaussée) ». La carte est construite au lancement de la partie par `src/server/Map` (Plan = données, Builder = construction).

- **Bâtiment :** 168 × 124 studs, plafond à 12 (Moui fait 8,2). Les portes font 7 de large et 10 de haut, et restent ouvertes. Les couloirs font 12 de large et forment une boucle autour du réfectoire et de la salle de retenue, pour qu'on puisse semer Moui en tournant.
- **Pièces :**
  - au nord : dortoir A (apparition des joueurs), sanitaires, dortoir B ;
  - au centre : le réfectoire (8 grandes tables), puis la salle de retenue ;
  - au sud : le hall d'entrée (porte de sortie), le bureau du surveillant, la cuisine, puis la chambre froide.
- **Ambiance :** murs en plâtre avec soubassement vert d'hôpital, néons froids, nuit noire, brume légère, couleurs ternes. Certains néons grésillent et clignotent, d'autres sont éteints. Les fenêtres sont condamnées par des planches, avec un filet de clair de lune.
- **Cages (4) :** une dans chaque dortoir, deux dans la salle de retenue. Chacune a une porte (attribut `Ouverte`).
- **Cachettes :** placards des dortoirs, casiers des couloirs, lits (on se cachera dessous). Le système pour y entrer viendra plus tard.
- **Nourriture :** au fond de la chambre froide. On y entre par un rideau de lanières en plastique depuis la cuisine.
- **Sortie :** la grande porte du hall, condamnée par des planches, une chaîne et un cadenas. Il faudra trouver comment l'ouvrir.
- **Ronde de Moui :** 27 points au sol, dans les couloirs et dans toutes les pièces.

## L'IA de Moui Barley

Schéma de référence : section « IA de Moui Barley » du tableau FigJam du plan. Réglages dans `Config.Moui`.

- **Début de partie :** Moui attend 15 s dans la salle de retenue, puis commence sa ronde.
- **Ronde (vitesse 7) :** il marche de point en point, au hasard parmi les 3 plus proches qu'il n'a pas visités récemment.
- **Alerte (10) :** il entend un bruit et va voir. Un mur entre lui et le bruit divise la distance d'écoute par deux. Les prisonniers ne l'attirent pas.
- **Repéré (0) :** il voit un joueur : il s'arrête, se tourne vers lui et crie pendant 0,8 s (le temps de réagir).
- **Poursuite (16) :** plus rapide qu'un joueur qui marche (12), moins qu'un joueur qui court (21) : il faut gérer son endurance. S'il te perd de vue, il suit encore ta piste 2,5 s, puis va au dernier endroit où il t'a vu.
- **Fouille (8) :** il cherche autour de ce dernier endroit pendant 8 s, puis reprend sa ronde.
- **Vue :** cône de 120° devant lui, 60 studs (90 si ta lampe est allumée, 40 % de moins si tu es accroupi), bloquée par les murs. Il sent aussi un joueur tout proche (7 studs), même dans son dos.

## Signaux de danger

Maquette Figma « Moui Barley – HUD » (écrans Danger et Défaite).

- **Vignette :** les bords de l'écran s'assombrissent quand Moui est proche ; ils deviennent rouge sombre et pulsent comme un cœur quand il te poursuit ou t'emporte.
- **Messages :** « Il t'a vu – Cours ! », « Il t'emporte… », « Tu es dans une cage » (avec la consigne), « Libéré ! ».
- Les sons viendront plus tard.

## Le joueur

- **Déplacements :**
  - marche à 12 ;
  - course à 21 (Maj), avec environ 5 s d'endurance ;
  - à bout de souffle (jauge rouge), il faut récupérer jusqu'à 30 % avant de recourir ;
  - accroupi à 6 (C) : la vue descend et on ne saute plus.
- **Lampe torche (F) :** un faisceau tenu en main qui suit le regard. Tous les joueurs voient la lampe des autres. Moui voit de plus loin un joueur dont la lampe est allumée.
- **Bruit :** Moui entend un joueur dans un rayon de 6 studs accroupi, 20 en marchant et 48 en courant (moitié moins à travers un mur). Immobile, on ne fait aucun bruit.
- **HUD (maquette Figma « Moui Barley – HUD ») :**
  - un point de visée ;
  - la jauge d'endurance en bas, qui disparaît quand elle est pleine ;
  - l'indicateur de bruit en bas à gauche (4 barres + Silence, Discret, Marche, Course) ;
  - le rappel des touches, qui s'efface après 12 s.

  Sur mobile, les boutons Courir, Accroupi et Lampe sont à côté du bouton de saut.

## Rendu (« shaders »)

Objectif : un rendu crade et granuleux de jeu d'horreur rétro (dans l'esprit de Buckshot Roulette, sans le copier), et du relief partout sans modèles 3D lourds. Roblox n'a pas de vrais shaders : pas de pixelisation de l'image ni d'aberration chromatique. On combine donc trois choses.

- **Étalonnage plus dur :**
  - contraste fort, couleurs ternes et teinte vert-de-gris de néon d'hôpital ;
  - halo (bloom) plus marqué autour des néons et de la lampe ;
  - léger flou au loin (au-delà de ~55 studs), qui se fond dans la brume.
- **Matériaux en relief :**
  - le plâtre, le carrelage, le parquet, le bois, le métal, le béton et le tissu ont leurs propres textures :
    - couleur claire (la couleur de chaque pièce reste visible, multipliée par la texture) ;
    - relief (normal map) ;
    - brillance (rugosité, et métal pour le métal).
  - Ce qu'on voit :
    - fissures, coulures et taches d'eau sur le plâtre ;
    - joints et carreaux ébréchés ;
    - lattes et veines du bois ;
    - métal brossé avec des plaques de rouille ;
    - pores du béton, trame du tissu.
  - Les textures sont générées par un script (aucun modèle de plus) : le relief ne coûte rien en performances.
- **Calques « pellicule » sur l'écran (sous le HUD) :**
  - des lignes de balayage et une trame fine ;
  - un grain qui bouge 24 fois par seconde ;
  - des coins assombris.
- **En poursuite :** le grain s'épaissit, l'image se durcit et rougit un peu, en plus de la vignette rouge.
- Tous les réglages sont dans `Config.Rendu`.

## Idées et ajustements à venir

*(À compléter au fil des échanges.)*

## Moui Barley (apparence)

- Inspiré de l'ambiance des brutes de jeux d'horreur comme Outlast, mais **design original**.
- Brute immense et voûtée (~8 studs, un joueur en fait 5), **torse nu, gras et mou** plutôt que musclé : gros ventre qui pend par-dessus la ceinture, seins tombants, bras flasques, nuque grasse et double menton.
- Peau pâle, marbrée et crasseuse : veines, plaques irritées, taches séchées. Aucun point de suture.
- Pantalon de travail large et taché, chiffons sales enroulés aux poignets et au-dessus des grosses bottes.
- Crâne chauve cabossé, yeux enfoncés dans des orbites sombres : un œil laiteux et mort, un petit œil luisant (on le repère dans le noir). Pas de lunettes.
- Les yeux sont de vrais globes peints (pas de simples disques) : son œil droit est mort, voilé de cataracte blanc-gris ; le gauche est ambre, injecté de sang, fibres de l'iris, cercle sombre autour, pupille réduite à une tête d'épingle. Blanc jauni, veinules rouges, paupières rougies. Ils regardent un peu de travers, chacun de son côté.
- Bouche ouverte en grimace (coins tombants, il ne sourit pas), lèvres arrachées, chair à vif, dents jaunies, pointues et cassées (il en manque), gencives à vif, coulures séchées jusqu'au menton.
- Dentition sculptée dent par dent (incisives, canines en crocs, prémolaires), de travers, jaunies à la racine, caries, tartre et sang ; deux dents manquantes, deux cassées. Gencives gonflées sombres, langue chargée, fond de bouche très sombre.
- Sifflet au cou sur un cordon rouge : le cordon fait le tour de la base du cou et descend en V sur la poitrine, le sifflet en métal pend sur le haut du torse. Badge et trousseau de clés (celles des cages) à la ceinture.
- Les accessoires sont texturés comme le reste (Roblox ignore la simple couleur d'une matière à l'import) : cordon tressé rouge sombre et graisseux, métal terni, rouillé et crasseux (sifflet, clés, boucle de ceinture), badge de surveillant reconnaissable (carte plastifiée jaunie et tachée de sang, bande rouge en haut, photo sombre, lignes de texte, pince en métal).
- Modèle actuel : basé sur le modèle libre « Zombie fat » de Wili34986 (Sketchfab, CC-BY-4.0, voir `CREDITS.md`), transformé par `tools/gen_moui_from_base.py` (Blender) → `assets/models/MouiBarley.fbx` (textures intégrées). Il garde la pose de base bras écartés, pour lui ajouter un squelette d'animation.
- **Squelette :** 18 os aux noms français (Bassin, Ventre, Poitrine, Cou, Tete, Bras/AvantBras/Main, Cuisse/Jambe/Pied côté G et D), ajoutés par `tools/rig_moui.py`. Le morceau de sifflet égaré par terre a été retiré.
- **Animation par script** (`MouiPose`, aucun fichier d'animation) : marche lourde et balancée, course bras tendus vers l'avant, cri tête en arrière bras écartés, tête qui fouille de gauche à droite.
- La statue de vérification du réfectoire est retirée : c'est maintenant le vrai Moui qui rôde (`Config.MouiPreview = true` pour la revoir).
- Ancienne version entièrement sculptée par script : `tools/gen_moui_barley.py` (conservée, ses outils de peinture sont réutilisés).
