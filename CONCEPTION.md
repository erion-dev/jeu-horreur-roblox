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

## Le joueur

- **Déplacements :**
  - marche à 12 ;
  - course à 21 (Maj), avec environ 5 s d'endurance ;
  - à bout de souffle (jauge rouge), il faut récupérer jusqu'à 30 % avant de recourir ;
  - accroupi à 6 (C) : la vue descend et on ne saute plus.
- **Lampe torche (F) :** un faisceau tenu en main qui suit le regard. Tous les joueurs voient la lampe des autres (et Moui la verra plus tard).
- **Bruit :** Moui entendra un joueur dans un rayon de 6 studs accroupi, 20 en marchant et 48 en courant. Immobile, on ne fait aucun bruit.
- **HUD (maquette Figma « Moui Barley – HUD ») :**
  - un point de visée ;
  - la jauge d'endurance en bas, qui disparaît quand elle est pleine ;
  - l'indicateur de bruit en bas à gauche (4 barres + Silence, Discret, Marche, Course) ;
  - le rappel des touches, qui s'efface après 12 s.

  Sur mobile, les boutons Courir, Accroupi et Lampe sont à côté du bouton de saut.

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
- Ancienne version entièrement sculptée par script : `tools/gen_moui_barley.py` (conservée, ses outils de peinture sont réutilisés).
