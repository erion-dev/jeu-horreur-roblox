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
