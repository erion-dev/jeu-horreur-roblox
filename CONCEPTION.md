# Moui Barley — Document de conception

> Ce document regroupe les idées principales du jeu. Il sert de référence pour tout le développement.

## Histoire

Enfermé dans un internat lugubre, tu meurs de faim. Ta mission : te faufiler jusqu'à la chambre froide, voler de la nourriture et t'échapper avant que Moui Barley ne te trouve. Ce surveillant monstrueux rôde dans les couloirs sombres... Cache-toi, retiens ton souffle et ne fais aucun bruit. S'il te voit, cours !

## Le principe

- **Lieu :** un internat sombre, avec des couloirs, des dortoirs, une cuisine et une chambre froide.
- **Objectif :** atteindre la chambre froide, voler de la nourriture, puis s'échapper.
- **Le monstre :** Moui Barley, le surveillant, patrouille dans les couloirs. Il entend les bruits et poursuit le joueur s'il le voit.
- **Ce que fait le joueur :** il se faufile, se cache (dans des placards ou sous des lits), retient son souffle et court quand il est repéré.
- **Joueurs :** de 1 à 4 par partie, en coopération ; plusieurs groupes de 4 partent en même temps du grand parloir (16 joueurs par serveur).

## Les systèmes à coder

1. **L'IA de Moui Barley :** patrouille, puis alerte au bruit, puis poursuite s'il voit un joueur, puis capture.
2. **Le bruit :** marcher fait un peu de bruit, courir beaucoup, s'accroupir presque pas.
3. **Les cachettes :** entrer et sortir d'une cachette. Retenir son souffle quand le monstre est proche, avec une jauge limitée.
4. **L'endurance :** pour le sprint.
5. **La partie :** salle d'attente pour 1 à 4 joueurs, puis lancement de la partie, puis victoire (tout le monde est sorti avec la nourriture) ou défaite. *(Fait : voir « La salle d'attente (le parloir) ».)*
6. **L'ambiance :** lampe torche, lumières qui clignotent, sons.

## Décisions prises

- **Vue :** le jeu se joue en **première personne**.
- **Joueur attrapé :** il n'est pas éliminé. Moui Barley l'emporte et l'enferme dans une **cage** (salle de retenue). Un coéquipier doit aller ouvrir la cage pour le libérer. Si tous les joueurs sont attrapés, c'est la défaite.
  - Il y a **plusieurs cages** réparties dans l'internat.
  - Moui Barley met les joueurs capturés dans des **cages différentes**, pour rendre les sauvetages plus difficiles.
  - **Capture :** s'il arrive à portée de bras (5 studs) pendant une poursuite, il prend le joueur **sur son épaule** et marche jusqu'à une cage. Pendant ce temps, il ne voit et n'entend plus personne.
  - **Choix de la cage :** la plus proche **à pied** (en comptant les murs et les escaliers). S'il y a déjà un prisonnier, il en prend une plus loin des autres, mais jamais pour plus de **30 studs** de marche en plus.
  - **Trajet jusqu'à la cage :** il suit un chemin calculé loin des murs jusqu'à un **point de dépôt** devant la porte (toujours dégagé des meubles, vérifié par les tests de la carte). Il marche vite (**14 studs/s**), sans s'arrêter : en moyenne 7 secondes. Une porte fermée sur son chemin cède en **0,4 s** (au lieu de 3 s). Pour sauver un ami, il faut donc agir tout de suite (extincteur) ou le libérer ensuite.
  - **Déplacements de Moui (partout) :** il se repère sur une carte de navigation construite d'après les vrais murs et meubles de l'internat. Son centre reste toujours à 2,5 studs des obstacles (il passe les portes bien au milieu) et il ne coupe jamais un coin. Il ne longe donc plus les murs. Son corps ne se cogne **qu'au sol** : ni un mur, ni un meuble, ni un objet ne peut le retenir, c'est sa carte qui le guide. Si un joueur se réfugie dans un endroit étroit (entre deux lits, derrière les tables), il se **faufile** pour les derniers pas : aucun recoin de l'internat n'est hors de portée. S'il n'avance plus pendant 0,8 s, ou s'il tourne en rond 3 s, il est remis un peu plus loin sur son chemin ; en dernier recours, il **enferme le joueur directement** : la partie ne reste jamais bloquée. La caméra du joueur emporté ne passe pas à travers les murs.
  - **Dépôt dans la cage :** le serveur pose le prisonnier dans la cage et le **tient immobile 0,6 s**, puis lui rend la main. Avant, il lui rendait la main tout de suite : l'ordinateur du joueur renvoyait son ancienne position (à côté de Moui) et le prisonnier se retrouvait libre dehors, ignoré par Moui. Un **gardien** vérifie aussi 4 fois par seconde que chaque prisonnier est bien dans sa cage, sinon il l'y remet (message « remis dedans » dans la sortie de Studio).
  - **Libérer :** un joueur libre **maintient E** (1,2 s) devant la porte. La porte s'ouvre vers l'extérieur et se referme toute seule 5 s plus tard. Un prisonnier ne peut pas s'ouvrir lui-même. S'il se réinitialise, il réapparaît dans sa cage.
  - Après avoir enfermé quelqu'un, Moui ignore tout le monde pendant 4 s (le temps de fuir).
  - **Défaite :** quand tous les joueurs sont en cage, écran de fin « ATTRAPÉS » (« Tout le monde a été attrapé ») pendant 6 s, puis tout recommence : cages vidées, tout le monde **revient au parloir** (salle d'attente), Moui de nouveau sanglé dans son lit de l'infirmerie (la cinématique de son réveil se rejoue au départ suivant).
- **La nourriture :** elle se trouve dans la chambre froide, l'objectif final du jeu. Une fois la nourriture volée, il faut s'échapper de l'internat.
- **La carte :** elle est entièrement construite par script (par Claude). Le créateur du jeu donne des ajustements, des idées et des exemples au fur et à mesure.

## L'internat : rez-de-chaussée

Plan de référence : tableau FigJam « Moui Barley – Plan de l'internat (rez-de-chaussée) ». La carte est construite au lancement de la partie par `src/server/Map` (Plan = données, Builder = construction).

- **Bâtiment :** 168 × 124 studs, plafond à 12 (Moui fait 8,2). Les portes font 7 de large et 10 de haut ; les passages ordinaires ont un battant qu'on peut fermer (voir « Les portes battantes »). Les couloirs font 12 de large et forment une boucle autour du réfectoire et de la salle de retenue, pour qu'on puisse semer Moui en tournant.
- **Pièces :**
  - au nord : dortoir A (apparition des joueurs), sanitaires, dortoir B ;
  - au centre : le réfectoire (8 grandes tables), la salle de retenue, puis l'infirmerie (où Moui dort, branché à ses machines) ;
  - au sud : le hall d'entrée (porte de sortie), le bureau du surveillant, la cuisine, puis la chambre froide.
- **Ambiance :** murs en plâtre avec soubassement vert d'hôpital, néons froids, nuit noire, brume légère, couleurs ternes. Certains néons grésillent et clignotent, d'autres sont éteints. Les fenêtres sont de vraies ouvertures dans les murs (croisée à six carreaux, planches clouées en travers, filet de clair de lune) : entre les planches, on voit le dehors sous l'orage (voir « Le dehors et l'orage visible »).
- **Cages (4 au rez-de-chaussée) :** une dans chaque dortoir, deux dans la salle de retenue. Chacune a une porte (attribut `Ouverte`). Une 5e cage est à l'étage (voir « Les étages »).
- **Cachettes :** placards des dortoirs, casiers des couloirs, lits (on se cache dessous). Voir « Les cachettes ».
- **Nourriture :** au fond de la chambre froide. On y entre par un rideau de lanières en plastique depuis la cuisine.
- **Sortie :** la grande porte du hall, condamnée par des planches, une chaîne et un cadenas. Elle s'ouvre avec la clé du cadenas (voir « Les objectifs »). Derrière : un perron au clair de lune.
- **Clé du cadenas :** une grosse clé en laiton à étiquette rouge. À chaque partie, elle est placée au hasard à l'un de ses 3 endroits : le tableau à clés du bureau du surveillant, le bureau du directeur (1er étage) ou la malle du grenier.
- **Infirmerie :** carrelée, à l'est de la salle de retenue (une porte entre les deux, une autre sur le couloir est). Le lit d'hôpital de Moui (sangles, barrière relevée d'un côté, feuille de soins, taches), son respirateur à soufflet sous une cloche en verre, le pied à perfusion, le moniteur cardiaque, une lampe d'alarme rouge au mur, des bouteilles d'oxygène, une armoire à pharmacie, une étagère de bocaux, un paravent en tissu, un fauteuil roulant et un lit de camp (on se cache dessous). Après son réveil, le matériel reste renversé et arraché, le moniteur affiche « ÉLECTRODES DÉBRANCHÉES » et l'alarme clignote en rouge.
- **Ronde de Moui :** 29 points au rez-de-chaussée, dans les couloirs et dans toutes les pièces (dont l'infirmerie). Avec les étages : 53 points en tout.

## Les étages

Plan de référence : tableau FigJam du plan de l'internat (1er étage et grenier). Données : `Plan.Levels` et `Plan.Stairs` (`src/server/Map/Plan.luau`).

- **Trois niveaux :** le rez-de-chaussée (sol à 0, plafond à 12), le **1er étage** (sol à 13, même taille que le rez-de-chaussée, plafond à 12) et le **grenier** (sol à 26, au-dessus de l'aile nord-est seulement, 64 × 32 studs, sous un toit à deux pentes : 10 studs aux murs, 18 au faîtage).
- **Escaliers :** 20 marches de 0,65, pente douce (moins de 45°), avec rampes et garde-corps autour des trémies. Les joueurs et Moui les prennent normalement.
  - **Grand escalier :** dans le hall, monte vers le nord le long du mur ouest. C'est le chemin principal.
  - **Escalier de service :** dans une cage en béton au nord-est (prise sur l'ancien dortoir B), monte vers le sud. Une deuxième voie, pour faire une boucle et semer Moui.
  - **Escalier du grenier :** au 1er étage, juste au-dessus de l'escalier de service, monte vers le nord jusqu'au grenier (un cul-de-sac : on s'y fait piéger si Moui arrive).
- **Pièces du 1er étage :** même boucle de couloirs qu'en bas.
  - au nord : la salle de classe (pupitres, tableau noir avec une phrase), les douches, le dortoir C (5e cage, placards, lits), le palier de l'escalier de service ;
  - au centre : la bibliothèque (rayonnages pleins de livres), la chapelle (bancs, autel aux bougies, sol en pierre) ;
  - au sud : la lingerie (draps qui pendent), la galerie (portraits, horloge), le bureau du directeur (une des places de la clé), les archives (classeurs, drap sur les meubles), la chambre du surveillant (un grand lit où se cacher).
- **Grenier :** plancher et murs en planches, charpente apparente (chevrons, entraits, poinçons), ampoules nues au bout d'un fil, draps sur les meubles, caisses, une malle (une des places de la clé), deux placards et un lit où se cacher.
- **Cachettes :** casiers des couloirs, placards et lits à chaque étage, et deux casiers au sous-sol (175 en tout).
- **Sous-sol :** sous la cuisine (56 × 32 studs, sol à -13), on y descend par l'escalier de la cave, au milieu de la cuisine (trémie entourée d'un garde-corps). Deux pièces en béton : la **chaufferie** (chaudière qui rougeoie, tuyaux, deux casiers où se cacher, **le groupe électrogène**) et la **cave** (étagères de bocaux, caisses). Trois ampoules nues. Moui y fait aussi sa ronde.
- **Moui aux étages :** sa ronde passe par les trois niveaux. Il entend à travers les planchers (un étage d'écart compte comme une grande distance, et le plancher réduit le bruit comme un mur). Il ne voit pas à travers. Pour changer d'étage, il prend l'escalier le plus court, bien dans son axe. Il peut emporter un joueur dans les escaliers jusqu'à la cage choisie, à n'importe quel étage.

## L'IA de Moui Barley

Schéma de référence : section « IA de Moui Barley » du tableau FigJam du plan. Réglages dans `Config.Moui`.

- **Début de partie :** la cinématique de son réveil (voir ci-dessous). Ensuite, pendant 25 s, il se dirige vers le joueur libre le plus proche (pas caché), à 12 studs/s, comme s'il l'entendait : il « part à notre poursuite ». Dès qu'il voit quelqu'un, il redevient normal (repéré, poursuite…), sinon il reprend sa ronde au bout des 25 s. Sans la cinématique (`Config.Cinematique.Actif = false`), il attend 15 s dans l'infirmerie.
- **Ronde (vitesse 7) :** il marche de point en point, au hasard parmi les plus proches **à pied** qu'il n'a pas visités récemment. Il évite les demi-tours et ne fait pas le grand tour du bâtiment pour un point qui est juste derrière un mur.
- **Alerte (10) :** il entend un bruit et va voir. Un mur entre lui et le bruit divise la distance d'écoute par deux. Les prisonniers ne l'attirent pas.
- **Repéré (0) :** il voit un joueur : il s'arrête, se tourne vers lui et crie pendant 0,8 s (le temps de réagir).
- **Poursuite (16) :** plus rapide qu'un joueur qui marche (12), moins qu'un joueur qui court (21) : il faut gérer son endurance. S'il te perd de vue, il suit encore ta piste 2,5 s, puis va au dernier endroit où il t'a vu.
- **Fouille (8) :** il cherche autour de ce dernier endroit pendant 8 s, puis reprend sa ronde. Il ne va qu'à des endroits vraiment à côté à pied, et jamais deux fois au même.
- **Vue :** cône de 120° devant lui, 60 studs (90 si ta lampe est allumée, 40 % de moins si tu es accroupi), bloquée par les murs. Il sent aussi un joueur tout proche (7 studs), même dans son dos.

## Signaux de danger

Maquettes Figma, page « UI v2 — Registre » (voir « L'interface » plus bas).

- **Vignette :** les bords de l'écran s'assombrissent quand Moui est proche ; ils deviennent rouge sombre et pulsent comme un cœur quand il te poursuit ou t'emporte.
- **Messages :**
  - quand il te repère : **« COURS ! » et rien d'autre** (décision du créateur), en grand, rouge vif, qui surgit et tremble ;
  - bandeau d'état en haut, tant que ça dure : « IL T'EMPORTE », « DANS UNE CAGE » (un coéquipier peut ouvrir ta cage), « DEHORS » (attends tes coéquipiers) ;
  - grands titres : « LIBRE ! », « LA SORTIE EST OUVERTE » ;
  - petites notes en bas : « C'est cadenassé », « X est dehors — avec la nourriture ! », « Moui emporte X ! », « X est libre », « La clé est tombée par terre », objet ramassé.
- **Battements de cœur :** dès que Moui est assez proche (50 studs), on entend son cœur battre, de plus en plus vite (55 → 143 battements par minute) ; à fond quand il te poursuit ou t'emporte. La vignette rouge bat avec lui.
- Sons : ceux de la cinématique du réveil, l'alarme de l'infirmerie (voir « Les sons de la cinématique »), les réveils mécaniques (voir « Les réveils mécaniques ») et les sons du jeu (voir « Les sons du jeu »).

## Le joueur

- **Déplacements :**
  - marche à 12 ;
  - course à 21 (Maj), avec environ 5 s d'endurance ;
  - à bout de souffle (jauge rouge), il faut récupérer jusqu'à 30 % avant de recourir ;
  - accroupi à 6 (C) : la vue descend et on ne saute plus.
- **Lampe torche (F) :** un faisceau tenu en main qui suit le regard. Tous les joueurs voient la lampe des autres. Elle se remet toujours d'accord avec le serveur (éteinte en se cachant, piles vides) : un seul appui suffit pour la rallumer ; si le chargement de l'avatar emporte la tête (têtes animées), la lampe est reposée dans la nouvelle (correctif après un test : une lampe ne marchait plus). Moui voit de plus loin un joueur dont la lampe est allumée. Elle marche sur piles (voir « Les piles de la lampe torche »).
- **Bruit :** Moui entend un joueur dans un rayon de 6 studs accroupi, 20 en marchant et 48 en courant (moitié moins à travers un mur). Immobile, on ne fait aucun bruit.
- **HUD :** voir « L'interface » plus bas (point de visée, jauge d'endurance, bruit, rappel des touches).

## Rendu (« shaders »)

Demandes du créateur : « rends les textures plus détaillées, rends vraiment tout plus beau », puis « remets le filtre qu'il y avait, essaye juste de l'améliorer ». Le décor est donc réaliste (vrais modèles, matières scannées, belle lumière), vu à travers **le filtre rétro du jeu** : une vieille pellicule sur un vieil écran. Ne pas retirer ce filtre. Roblox n'a pas de vrais shaders : on combine lumière, matières et calques sur l'écran.

- **Éclairage « réaliste » de Roblox** (LightingStyle Realistic, qualité de lumière prioritaire) : ombres douces, matières qui réagissent à la lampe torche, reflets sur le parquet ciré et le carrelage.
- **Étalonnage :** couleurs ternes, contraste fort et teinte vert-de-gris de néon d'hôpital, halo marqué autour des lampes, léger flou au loin. L'image reste **sombre** (demande du créateur : « remets le filtre plus sombre, un peu comme avant ») : les coins et le fond des pièces se perdent dans le noir, seule la lampe torche montre les détails. **Chaque étage a une nuance** (`Config.Rendu.Ambiances`) : cave plus verte, dortoirs un peu plus chauds, grenier plus bleu, parloir plus doré.
- **La lumière vit** (`LumiereController`, calculs dans `Shared/Lumiere`) :
  - la lampe torche **rebondit** : le mur ou le sol éclairé renvoie un peu de sa couleur sur la pièce ;
  - **les yeux s'habituent au noir** : quand la lampe est éteinte, on distingue peu à peu les formes tout près de soi ;
  - un **halo de poussière** sous les lampes allumées, et des **rayons de lune** à travers les fenêtres.
- **Matières scannées** (Poly Haven, CC0) : 24 matériaux pris sur de vrais murs et de vrais sols. Plâtre usé, écaillé ou abîmé et papier peint selon les pièces, parquet en point de Hongrie, planches, carrelage usé, damier, tomettes, dalles de pierre, béton sale, vieux mur de pierre à la cave et autour du parc, brique, ardoises, pavés, terre et feuilles mortes dehors, tôle, marbre, lambris, tapis, lin. La couleur de chaque pièce les teinte, donc l'ambiance d'avant reste.
- **Calques du filtre (sous le HUD) :**
  - des lignes de balayage et de minuscules points rouges, verts et bleus de vieil écran, nets sur tous les écrans (doublés en 4K, plus discrets sur téléphone) ;
  - un grain fin qui bouge 24 fois par seconde ;
  - une bande de parasites à peine visible qui descend l'écran toutes les 14 secondes environ ;
  - des coins assombris qui tremblent très légèrement, comme la lampe d'un projecteur.
- **En poursuite :** le grain s'épaissit, les coins se resserrent, la bande revient sans arrêt, des lignes sautent, l'image se durcit et rougit un peu, en plus de la vignette rouge.
- Tous les réglages sont dans `Config.Rendu`.

## Fluidité (chasse aux micro-saccades)

Demande du créateur : « optimise au maximum le jeu, il y a des micro-freezes ». Règle : **l'image doit rester la même**, on ne retire que le travail inutile.

- **Les lampes lointaines dorment.** La carte a une centaine de lampes à ombres ; seules celles de ton étage à moins de 130 studs restent allumées (50 studs aux autres étages), et elles pâlissent en douceur avant de s'éteindre. Une lampe ne grésille que si tu peux la voir.
- **Rien ne fouille la carte pendant la partie.** Avant, le jeu relisait ses 17 000 éléments toutes les 15 secondes pour retrouver les fenêtres et les lampes. La carte les étiquette maintenant elle-même.
- **L'éclair, les invites et la boutique sont prêts d'avance** et resservent, au lieu d'être fabriqués au moment où ils apparaissent. Les sons et les images des effets se chargent en arrière-plan dès l'arrivée.
- **Retour du courant :** les lampes se rallument de proche en proche, en une fraction de seconde, au lieu de toutes à la fois.
- **Côté serveur :** la carte de navigation de Moui et la pose des meubles 3D se font par petites tranches. Les pièces simples cachées sous les modèles 3D sont retirées quand elles ne servent plus (environ 3 500).
- **De loin, Moui bouge un peu moins souvent** (30 fois par seconde au-delà de 70 studs, 15 au-delà de 120) : ça ne se voit pas.
- Un test (`fluidite.test.luau`) empêche ces défauts de revenir.

## Les cachettes

Mécanique inspirée des jeux d'horreur qui marchent (se cacher, retenir son souffle), sans copier leur contenu. Réglages dans `Config.Cachette`.

- **Entrer / sortir :** E devant un placard, un casier ou un lit (« Se cacher », « Se glisser dessous »). Une seule personne par cachette. On ressort devant le meuble.
- **Vue :** on voit à travers les fentes d'aération du casier, par la porte entrouverte du placard, ou au ras du sol sous le lit. On peut tourner un peu la tête (40° à gauche et à droite).
- **Lampe :** elle s'éteint en entrant et ne se rallume pas dans une cachette.
- **Moui ne voit pas** un joueur caché. Mais :
  - **s'il t'a vu entrer**, il suit ta piste jusqu'au meuble, l'ouvre et t'emporte ;
  - **caché, tu respires** : un petit bruit (9 studs) devant la cachette. S'il passe tout près (5 studs) et vient de t'entendre, il ouvre la cachette.
- **Retenir son souffle :** Espace maintenu (bouton « Souffle » sur mobile). Jauge « Souffle » d'environ 4,5 s. Si elle se vide, tu **halètes** 1,5 s (gros bruit de 26 studs : il t'entend de loin), puis il faut récupérer jusqu'à 35 % avant de pouvoir retenir à nouveau.
- **Alertes :** « RETIENS TON SOUFFLE » clignote quand Moui est à moins de 22 studs et que tu respires encore, « TU HALÈTES… » quand la jauge est vide.

## Les objectifs

Une petite liste en haut à gauche se coche au fur et à mesure. Réglages dans `Config.Objectifs`.

1. **Voler les provisions (3 morceaux, décision du créateur) :** le sac posé sur la caisse de la chambre froide, plus un cageot de conserves et un panier de pain posés au hasard à chaque partie, sur 10 places à tous les étages (réfectoire, infirmerie, cuisine, douches, lingerie, chambre du surveillant, bureau du directeur, grenier, chaufferie, cave ; le plus possible à des étages différents). Chacun luit faiblement. E, « Voler ». La liste affiche le compte : « Voler les provisions (1/3) ».
2. **Trouver la clé du cadenas :** placée au hasard à chaque partie au tableau à clés du bureau du surveillant, sur le bureau du directeur (1er étage) ou sur la malle du grenier (E, « Prendre »). La liste indique « un bureau ou le grenier ».
3. **Ouvrir la grande porte du hall :** maintenir E 3 s sur le cadenas avec la clé. **La chaîne cliquette** pendant l'ouverture : Moui l'entend dans un rayon de 36 studs. Les planches tombent et les battants s'ouvrent.
4. **S'enfuir :** passer la porte. Un joueur sorti attend sur le perron, Moui ne peut plus rien contre lui.

- **Objets portés :** n'importe quel joueur peut porter la clé et une ou plusieurs provisions (« PROVISIONS ×2 »). S'il se fait attraper, il **lâche ce qu'il portait là où il a été pris** : un coéquipier peut aller le ramasser.
- **Fin de partie :** quand plus personne n'est libre dans l'internat :
  - **victoire** si les **3 provisions** sont sorties avec ceux qui se sont enfuis (même si des joueurs sont restés en cage, l'écran le dit) ;
  - **défaite** sinon (tout le monde attrapé, ou des joueurs sortis sans toutes les provisions : « Il manquait 1 provision »).
- **Écran de victoire** « ÉCHAPPÉS » pendant 8 s, puis retour au parloir comme après une défaite (objets à leur place, porte refermée).

## L'interface (« Registre de l'internat »)

Refaite en s'inspirant des grands jeux d'horreur, sans les copier : très peu d'interface et seulement quand elle sert (Amnesia, Outlast), des touches « dans l'univers » comme des notes tapées à la machine et un registre (dossiers de Resident Evil, journal de Phasmophobia), un seul rouge réservé au danger (Lethal Company, Signalis), des invites compactes avec un anneau qui se remplit (Doors) et des écrans de fin très sobres (titres de chapitre d'Outlast). Maquettes : Figma, page « UI v2 — Registre » (PC, mobile, cage, fin, intro).

- **Couleurs :** os (textes), encre (fonds), **sang (danger uniquement)**, bleu souffle (cachettes), laiton (objets portés, victoire).
- **Polices :** Merriweather très gras (titres), Special Elite (notes et objectifs, comme à la machine à écrire), Roboto Condensed (petites étiquettes, touches, jauges). Les petites étiquettes sont en capitales espacées.
- **Taille :** pensée pour 1280 × 720, elle suit la hauteur de l'écran (de 80 % sur téléphone à 150 % sur grand écran).
- **En haut à gauche, les objectifs :** une page de cahier avec une marge rouge : « OBJECTIFS 1/4 », les étapes faites barrées, l'étape en cours avec son lieu, les objets portés dans des étiquettes laiton. Sur téléphone, seule l'étape en cours. Cachés quand on est emporté, en cage ou dehors.
- **En haut à droite, l'équipe** (remplace la liste des joueurs de Roblox) : chaque coéquipier, ce qu'il porte et son état : LIBRE, EN CACHETTE, SUR SON ÉPAULE (rouge qui bat), EN CAGE, DEHORS. Caché quand on joue seul.
- **Au centre :** un point de visée, entouré d'un petit cercle devant un objet utilisable.
- **En bas au centre, « le corps » :**
  - la jauge d'endurance (fine, avec « À BOUT DE SOUFFLE » et le repère des 30 % en rouge), qui s'efface quand elle est pleine ; dans une cachette, elle devient la jauge de souffle (RETENU, TU HALÈTES) ;
  - le bruit en 5 barres : Silence, Discret, Marche, Course (en rouge) ; dans une cachette : Silence, Respiration, Halètement ;
  - le rappel des touches en touches dessinées ([MAJ] Courir…), 12 s après l'apparition et tant qu'on est caché.
- **Invites (E) :** un anneau avec la touche au centre, posé sur l'objet, qui se remplit quand on maintient ; à côté, le nom de l'objet et l'action. En rouge quand c'est impossible (« Il faut la clé »). Sur téléphone, on touche l'invite. **Elles s'effacent** dès qu'un écran a besoin des touches (épreuve de la serrure ou du groupe électrogène, page, bulletin, coffre, cachette) : une seule chose à la fois répond à E.
- **Boutons tactiles :** des ronds d'encre cerclés autour du bouton de saut, pleins quand l'action est en cours : COURIR, ACCROUPI, LAMPE (et LANCER, plus loin, avec un réveil en main) ; dans une cachette : SOUFFLE, SORTIR.
- **Écran de fin :** « REGISTRE DE L'INTERNAT », puis **ATTRAPÉS** (rouge) ou **ÉCHAPPÉS** (laiton), une phrase, le détail et « LA PARTIE RECOMMENCE DANS 8 ».
- **Carte d'introduction** au début de chaque partie : « MOUI BARLEY — L'internat, 23 h 47. Tu meurs de faim. »
- L'interface de Roblox inutile ici est cachée (liste des joueurs, sac, vie, emotes) ; le chat reste.

## La cinématique du réveil

Au début de chaque partie (et après chaque défaite), tout le monde voit la même cinématique de 15 s, puis reprend la main dans le dortoir A. Logique : `Shared/Cinematique` (chronologie) et `Shared/Infirmerie` (matériel) ; vérifiée image par image par les tests (caméra jamais dans un mur ou un meuble, Moui jamais dans le sol, rien ne saute, la caméra voit toujours Moui) et en images par `dev/apercu/scene.luau cinematique` + `tools/apercu_scene.py` (Blender). Tous les appareils (respirateur, soufflet, masque, moniteur, perfusion, sangles, alarme) sont de vrais modèles 3D (`tools/gen_infirmerie.py`).

- **0 – 4 s, plan large depuis le pied du lit :** la nuit, un projecteur sur le lit. Moui est couché, sanglé, un masque sur le visage relié au respirateur dont le soufflet monte et descend ; le moniteur bipe lentement (52 bpm). Légende tapée à la machine : « Infirmerie de l'internat — 3 h 07 ».
- **4 – 7 s, gros plan sur son visage masqué :** il dort les yeux révulsés, blancs ; d'un coup, l'œil ambre se **braque sur nous**. Son cœur s'accélère, sa main tressaille, sa tête tourne.
- **7 – 10 s :** il se redresse d'un coup (les sangles cèdent), arrache le masque et le jette ; le chariot du respirateur bascule vers la caméra et la cloche en verre éclate. L'alarme rouge se déclenche.
- **10 – 12,2 s :** il halète, arrache les électrodes de sa poitrine et la perfusion de son bras (le pied à perfusion tombe, le moniteur affiche « ÉLECTRODES DÉBRANCHÉES »), pivote vers le bord du lit.
- **12,2 – 15 s :** en contre-plongée, il pose ses bottes par terre, se hisse debout et se tourne vers nous ; **gros plan** : il hurle ; il fonce sur la caméra : noir. La carte d'introduction s'affiche, et la chasse commence.
- **La porte de l'infirmerie**, ouverte dans la pièce, est cachée pendant la cinématique (elle bouchait le premier et le dernier plan).
- **Pendant la cinématique :** bandes noires, interface et invites cachées, commandes coupées. On peut la passer en **maintenant E** (manette : X ; téléphone : le bouton en bas à droite). Un joueur qui arrive en retard la prend en cours ; trop tard, il voit seulement la carte d'introduction.
- **Synchronisée :** le serveur annonce l'heure de départ 2,5 s à l'avance, chaque joueur la joue de son côté à la même heure. Moui reste immobile dans l'infirmerie pendant ce temps (la cinématique sert de délai de départ) et finit exactement là où le vrai Moui démarre.

### Les sons de la cinématique

Une bande-son de 18,5 s, entièrement **synthétisée** par `tools/gen_sons.py` (aucun enregistrement : libre de droits, régénérable). Chaque bruit tombe sur l'image, d'après la chronologie exportée par le test de la cinématique (battements du cœur, pas de Moui, instants clés). Le test échoue si la chronologie change sans que les sons soient régénérés. Chaque bruit est placé à gauche ou à droite selon la caméra du plan. Les bruits de la pièce ont l'écho d'une salle carrelée ; la musique a une grande réverbération.

- **Ambiance :** souffle grave de la pièce, bourdonnement électrique. La lampe grésille quand elle faiblit (au sursaut, au fracas, au cri).
- **Respirateur :** le souffle de l'air au rythme du soufflet (3,2 s), les clics des soupapes et le moteur. Masque arraché : sifflement de fuite et bips aigus d'alarme. Au fracas, le moteur ralentit et s'éteint.
- **Moniteur :** un bip à chaque battement (52 → 142 bpm). Le bip devient plus grave quand l'oxygène baisse. Électrodes arrachées : la ligne plate (son continu).
- **Alarme rouge :** un bip par demi-seconde, sur deux notes (ré, fa), en même temps que la lampe.
- **Moui :** respiration étouffée derrière le masque quand il se réveille, puis grognement d'effort en se redressant. Masque arraché : énorme inspiration raclée. Ensuite il halète et grogne en arrachant les fils et en se levant. Grande inspiration coupée net, puis **le cri** : une voix grave et éraillée, une couche aiguë qui hurle, et le tremblement de sa tête. Enfin, un grognement qui monte pendant qu'il fonce.
- **Bruits :**
  - les sangles qui claquent, le lit métallique qui cogne, les ressorts et le cadre qui grincent ;
  - le masque : le caoutchouc qui s'étire, un « pop » quand il est arraché, la chute au sol ;
  - le chariot : la roulette qui couine, ce qui est posé dessus qui s'entrechoque, puis le fracas métallique, la cloche en verre qui éclate et les éclats qui retombent ;
  - les électrodes décollées, le sparadrap de la perfusion, le pied de perfusion qui roule puis tombe (tube creux qui sonne) ;
  - ses pas lourds pieds nus sur le carrelage, puis l'élan et le choc final.
- **Musique :**
  - une nappe grave qui monte tout du long ;
  - le cœur (de plus en plus fort, de 4,5 s à 12 s) ;
  - une note de verre quand son œil s'allume ;
  - des cordes stridentes qui montent jusqu'au sursaut, coupées net par un coup sourd ;
  - des cuivres graves qui s'ouvrent jusqu'au noir, baissés pendant le cri, puis une cymbale à l'envers ;
  - au noir, un énorme coup de cuivres et de basses. Tous les bruits sont coupés net, et la traîne déborde sur le début de la partie.
- **En jeu :** son 2D calé sur l'horloge de la cinématique (recalé s'il dérive de plus de 0,2 s). Il est préchargé avant que le joueur se dise prêt. Si on passe la cinématique, il s'éteint en fondu.
- **Après le réveil :** l'alarme de l'infirmerie continue de biper **en 3D** sur la lampe rouge, calée sur son clignotement (on l'entend jusqu'à 75 studs). Elle s'éteint en fondu au bout de 35 s, pour laisser revenir le silence. La lampe, elle, continue de clignoter. Réglages : `Config.Sons`.

## La salle d'attente (le parloir)

Avant chaque partie, les joueurs attendent dans le **grand parloir de l'internat** : un bâtiment à part, loin de l'internat (Moui ne peut pas y aller), où les familles venaient voir les pensionnaires. Inspiré des ascenseurs et salles d'attente des jeux d'horreur en équipe (on se retrouve, on se prépare, on part ensemble), mais avec un objet de l'univers : le **registre des entrées**.

- **La grande salle** (décision du créateur : un parloir plus grand, où plusieurs groupes lancent leur partie) : 72 × 50 studs, parquet, murs de l'internat, quatre piliers de plâtre, six ampoules (l'une clignote), un long tapis, une horloge, le tableau noir du **règlement** (« 1. Silence dans les couloirs. 2. Extinction des feux à 21 h. 3. La chambre froide est interdite. 4. Le surveillant voit tout. ») avec un banc dessous, le liège des pages trouvées, des radiateurs et des fenêtres condamnées ; à l'ouest la plaque des crédits, deux portraits, un fauteuil et le portemanteau ; à l'est le canapé sous les portraits des anciens directeurs, un fauteuil et un banc. Les joueurs y apparaissent, face aux portes.
- **Les quatre portes** : au sud de la salle, quatre **alcôves** sous des arcades, chacune avec une enseigne noire au-dessus (« PORTE 2 », et dessous son état : « 3 / 4 », « COMPLET · 4 / 4 », « DÉPART · 3 », « EN ROUTE… », « EN PARTIE », « OCCUPÉ »). Au fond de chaque alcôve, la grande double porte de l'internat ; au milieu, un **pupitre avec le registre** ouvert, un encrier, une plume et une lampe à huile ; à gauche l'ardoise « Quelle nuit ? » du groupe, à droite un banc.
- **Les groupes** (décision du créateur : plusieurs groupes de 4 lancent leur partie en même temps) : **entrer dans une alcôve, c'est rejoindre son groupe**, 4 joueurs au plus ; un cinquième est reconduit dans la salle (« Porte 2 : le groupe est complet (4 joueurs). Essaie une autre porte. »). En ressortir, c'est quitter le groupe (sa signature est effacée) ; **un saut ou une bousculade ne compte pas** : on reste dans son groupe tant qu'on est à moins de 3 studs de l'alcôve, ou qu'on en est sorti depuis moins de 1,5 s (correctif après un test à plusieurs : un joueur était resté au parloir). Chaque groupe a son registre, son vote, son compte à rebours et **sa propre partie**.
- **Signer :** on **maintient E** (0,5 s) devant le registre de son alcôve pour signer : « je suis prêt ». Signer à nouveau **raye sa signature**. On ne signe et ne vote que dans l'alcôve de son groupe.
- **Départ :**
  - quand **tout le groupe a signé**, compte à rebours de **5 s** (« L'internat ouvre ses portes dans 5 ») ;
  - dès la **première signature**, le groupe part **au plus tard 60 s après**, même si d'autres n'ont pas signé (personne ne bloque le groupe) ;
  - si quelqu'un raye sa signature ou si un nouveau joueur entre dans l'alcôve, le compte à rebours s'arrête.
- **Lancement en ligne :** l'écran passe au noir dans les dernières 0,6 s (« En route pour l'internat… ») et **le groupe part dans un serveur rien qu'à lui** (serveur réservé de Roblox), avec sa nuit votée. La porte se rouvre aussitôt pour un autre groupe. Là-bas, la partie commence quand tout le groupe est arrivé (au plus tard 20 s après le premier : un camarade dont la téléportation a raté ne bloque pas les autres) : tout le monde apparaît dans le dortoir A, puis la cinématique du réveil de Moui commence. Une téléportation ratée est retentée 4 fois ; si le départ échoue pour tout le groupe, il reste à sa porte et signe de nouveau. **Un joueur resté seul au parloir** (sa téléportation a raté) **rejoint son groupe** en signant à nouveau le registre de sa porte (pendant 15 min) : il arrive dans le même serveur que ses camarades, et **entre directement dans la partie en cours** (le joueur d'un groupe qui arrive en retard ne reste plus au parloir jusqu'à la fin). **Moui dort tant que la partie n'a pas commencé.**
- **Le serveur du groupe :** après la partie, le groupe revient au parloir de son serveur et rejoue par sa porte. Là, **tout le monde fait partie du groupe**, même hors de l'alcôve : personne ne reste au parloir quand la partie suivante part. Le **portemanteau** (« Prendre son manteau — Retourner au grand parloir ») ramène dans un grand parloir public, pour retrouver d'autres joueurs.
- **Dans Studio** (pas de téléportation possible) : la partie se joue sur place, avec les seuls joueurs du groupe ; un groupe à la fois (les autres portes sont « OCCUPÉ »).
- **Arrivée en retard :** sur le serveur d'un groupe, un joueur qui arrive pendant une partie attend au parloir (« PARTIE EN COURS — Tes camarades sont dans l'internat. Tu entreras à la prochaine partie. »). Il ne compte ni pour la défaite ni pour la victoire.
- **Fin de partie :** après l'écran de victoire ou de défaite, **les joueurs de la partie reviennent au parloir**, et il faut rentrer dans une alcôve et signer de nouveau.
- **Nombre de joueurs :** 4 par partie ; un grand parloir accueille **16 joueurs** (4 groupes de 4), réglage « Max Players » du jeu.
- **Interface (Figma, page « UI v2 — Registre », « PC — salle d'attente (parloir) ») :** à gauche, une page du registre avec la marge rouge. Hors d'un groupe : « GRAND PARLOIR DE L'INTERNAT », « Choisis ta porte », l'état de chaque porte (« Porte 2 ····· complet · 4 / 4 ») et « FORME TON GROUPE — Entre dans l'alcôve d'une porte ». Dans un groupe : « PORTE 2 · GRAND PARLOIR », « Registre des entrées », les 4 lignes du groupe (nom, « signé » en laiton ou « pas encore signé… »), la nuit votée, puis en bas l'état (« Signe le registre · 2 / 3 prêts », « Départ au plus tard dans 42 s. », « EN ROUTE — Ton groupe part pour l'internat… », « TON GROUPE ARRIVE »). Au parloir, la liste de l'équipe, les objectifs et le HUD sont cachés ; dans la liste de l'équipe, un joueur du parloir est « AU PARLOIR ».
- **Réglages :** `Config.Attente` (`Actif = false` : pas de parloir, la partie commence tout de suite comme avant ; `Places`, `Arrivee`, `Essais`).
- **Plaque des crédits** (décision du créateur, Roblox refusant les liens dans la description du jeu) : au mur ouest du grand parloir, une plaque de laiton gravée « CRÉDITS » sur une planchette de noyer donne l'auteur, le titre et la licence de chaque modèle sous licence CC-BY repris dans le jeu (Moui, canapé et fauteuils, visages des tableaux), avec l'adresse des licences. Un nouveau modèle CC-BY = une ligne de plus sur la plaque (`Plan.Parloir.Credits`).

## Les sols bruyants

Un piège sonore, inspiré des parquets qui craquent des jeux d'infiltration et d'horreur (sans copier leur contenu) : il faut regarder où l'on met les pieds. Réglages : `Config.Sol` (`Actif = false` : plus de bruit).

- **Les planches qui grincent** (11, dans les pièces en parquet) : devant les portes des dortoirs A, B et C et de la salle de classe, dans les allées des dortoirs A et B, dans l'allée centrale du réfectoire, dans la bibliothèque, la galerie des portraits et le grenier. On les reconnaît : trois planches plus sombres, disjointes, un bout soulevé, des clous qui dépassent.
  - en marchant dessus : grincement, Moui l'entend à **26 studs** (40 en courant) ;
  - **accroupi : elles grincent à peine et Moui n'entend rien.**
- **Les éclats de verre** (7, dans les couloirs des deux étages) : un carreau tombé, des éclats qui brillent sous la lampe et les morceaux de son cadre.
  - en marchant dessus : ils crissent, Moui l'entend à **30 studs** (46 en courant) ;
  - accroupi, ils crissent encore un peu (10 studs) : mieux vaut les **contourner** (ils ne prennent pas toute la largeur du couloir).
- Un même sol ne refait du bruit qu'après 0,9 s. Ces bruits sont des sons en 3D : les coéquipiers les entendent aussi.
- **Moui aussi** fait grincer les planches et crisser le verre (sans s'alerter lui-même) : on l'entend passer.
- Les tests de la carte vérifient que chaque sol bruyant est sur le bon sol (parquet ou couloir), dans une seule pièce, en plein passage et loin des apparitions.

## Les sons du jeu

- Nouveaux sons synthétisés (`tools/gen_sons.py --jeu`) : **Grelots** (piège accroché), **PorteClaque** (plus doux et plus aigu quand on la referme accroupi), **PorteCogne** (coup d'épaule de Moui), **PorteCasse** (la porte cède), **Disjoncteur** (on le réarme, le courant revient en bourdonnant), **Coupure** (le courant saute, entendu par tout le monde).

Tous synthétisés par `tools/gen_sons.py` (comme ceux de la cinématique), joués en 3D sauf le cœur et l'ambiance. Volumes et distances : `Config.Sons`.

- **Moui :**
  - **ses pas** lourds, calés sur son animation (un pas quand une jambe est le plus en avant), plus forts quand il court ; on les entend jusqu'à 63 studs ;
  - **sa respiration** rauque en boucle (deux inspirations raclées, deux expirations grognées), plus rapide quand il poursuit quelqu'un ;
  - **un grognement** (il renifle deux fois, puis « hmm ? ») quand il entend quelque chose, et plus grave quand il attrape quelqu'un ;
  - **son cri** quand il repère quelqu'un, en même temps que « COURS ! » ;
  - muet tant qu'il dort et pendant la cinématique (elle a sa propre bande-son).
- **Le cœur** (voir « Signaux de danger »).
- **L'ambiance de l'internat :** une boucle de 32 s (le vent dehors qui siffle par moments, un grondement sourd, le bâtiment qui craque, des tuyaux qui cognent au loin, une porte qui claque très loin), très basse au parloir, coupée pendant la cinématique puis qui revient doucement.
- **Les cages :** la porte qu'on ouvre (loquet, gonds rouillés qui hurlent) et qui se referme toute seule (elle claque, les barreaux sonnent). Quand Moui enferme quelqu'un, la porte claque : on l'entend de loin (90 studs).
- **Les sols bruyants :** la planche qui grince, le verre qui crisse.
- **Les frissons et l'orage :** la feuille qu'on ramasse (**PageFeuillette**), le **tonnerre** proche (claquement puis grondement qui roule) ou lointain (**TonnerreLoin**), la **pluie** en boucle de 16 s (stéréo), la sonnerie du vieux **téléphone** (deux timbres frappés 25 fois par seconde, boucle de 4 s), le combiné qu'on **décroche**, la **voix au bout du fil** (ligne qui grésille, respiration, « Mmmoui... », on raccroche), la **rafale** de vent avant la porte qui claque, le **murmure** d'enfant de la silhouette, le **frisson** (cordes aiguës qui grincent), les **coups** frappés dans une armoire (trois rapides, deux lents, la porte qui tremble), l'ampoule qui **claque**, la **balle** qui rebondit puis roule sur le plancher, les **treize coups de l'horloge** (rouages qui se remettent en marche, gong grave et sa résonance) et le **souffle** dans le cou (on inspire, on expire). Le tonnerre est rééquilibré vers les médiums pour s'entendre aussi sur un téléphone.
- **Le groupe électrogène :** le cordon qu'on tire (le moteur toussote), le **raté** (pétarade), le **démarrage** (il crachote puis prend) et le **moteur** qui tourne en boucle (2 s), en 3D au sous-sol.

## Les réveils mécaniques

Une distraction pour attirer Moui ailleurs, inspirée des objets qu'on lance pour faire du bruit dans les jeux d'infiltration et d'horreur (sans copier leur contenu). Utile surtout pour **libérer un ami en cage** : on lance le réveil loin des cages, Moui va voir, on ouvre la cage pendant ce temps. Réglages : `Config.Reveil` (`Actif = false` : pas de réveils).

- **Où :** à chaque partie, **5 réveils** sont posés au hasard parmi 13 places de l'internat : tables de chevet des dortoirs A, B et C, table du réfectoire, chaise de la salle de retenue, bureaux du hall, du surveillant et de la salle de classe, îlot de la cuisine, table de la bibliothèque, caisse des archives, table de chevet du surveillant et caisse du grenier.
- **Le réveil :** un vieux réveil à deux cloches en émail rouge sombre et laiton, cadran crème, aiguilles sur 11 h 47 environ, marteau entre les cloches, clé à l'arrière.
- **Prendre :** maintenir E (0,25 s) devant un réveil, « Prendre ». **Un seul à la fois** : avec un réveil en main, l'invite est rouge (« Mains pleines »). Une note s'affiche : « Un réveil mécanique. Lance-le (clic gauche) : sa sonnerie attire Moui. »
- **En main :** on le voit en bas à droite de l'écran, il se balance quand on marche ; les coéquipiers le voient dans notre main droite. Il apparaît dans les objets portés (étiquette RÉVEIL) et dans la liste de l'équipe.
- **Lancer :** clic gauche (R2 à la manette, bouton LANCER sur téléphone), vers là où l'on regarde. Il part à 70 studs/s avec un peu d'élan vers le haut : environ **25 studs** droit devant, 38 en visant un peu vers le haut, quelques studs en visant le sol. Il rebondit (choc métallique : un petit bruit de 14 studs).
- **La sonnerie :** quand il s'arrête, il **sonne 8 s** en tremblant. C'est un gros bruit (rayon de **64 studs**, diminué par les murs comme les autres bruits) : Moui l'entend et vient voir.
- **Moui l'écrase :** s'il arrive à 6,5 studs pendant qu'il sonne, il l'écrase (le réveil éclate, cloches et clé volent). Sinon, au bout des 8 s, le ressort est cassé : le réveil reste par terre 12 s, puis disparaît. Un réveil lancé ne se ramasse plus.
- **Attrapé :** un joueur emporté par Moui **lâche son réveil** là où il a été pris (on peut le ramasser). En sortant de l'internat ou en revenant au parloir, on le perd.
- **Nouvelle partie :** réveils remis au hasard, plus personne n'en porte.
- **Sons :** synthétisés par `tools/gen_sons.py` (comme ceux de la cinématique) : la sonnerie (boucle de 2 s, marteau à 18 coups par seconde sur deux cloches de laiton), le lancer (on remonte la clé, souffle), le choc au sol, l'écrasement (pied, tôle froissée, verre, ressort, derniers coups de marteau). Joués en 3D, entendus jusqu'à 110 studs.
- **Interface (Figma, page « UI v2 — Registre », « PC — réveil en main » et « Mobile — réveil en main ») :** étiquette RÉVEIL dans les objets portés, touche « CLIC — Lancer le réveil » ajoutée au rappel des touches (R2 à la manette), bouton LANCER sur l'anneau extérieur des boutons tactiles.

## Les piles de la lampe torche

Décision du créateur : la lampe s'use, il faut trouver des piles. Réglages dans `Config.Lampe`.

- **Charge :** pleine au début de chaque partie. Allumée, elle se vide en **2 min 30**. Éteinte, elle ne s'use pas.
- **Presque vide** (moins de 20 %) : la lumière grésille et baisse par à-coups. **Vide** : elle s'éteint et ne se rallume plus.
- **Paquets de piles :** 5 paquets posés au hasard à chaque partie, parmi 16 places à tous les étages (dortoirs, réfectoire, bureau, cuisine, grenier, sous-sol…). Petits paquets par terre, avec une faible lueur pour les repérer. **E pour ramasser** : le paquet va **dans l'inventaire** (3 au plus ; un joueur qui en a déjà 3 ne les voit pas proposés).
- **Changer les piles (R ; manette : croix haut ; téléphone : bouton PILES) :** quand la lampe n'est plus pleine (moins de 90 %), on utilise un paquet de l'inventaire. La lampe s'éteint 1,2 s pendant le changement (la case de l'inventaire se remplit), puis elle est **pleine**.
- **HUD :** en bas à gauche, « LAMPE » et une petite pile qui se vide, rouge et « FAIBLE » sous 20 %, « VIDE » à zéro ; au-dessus, l'inventaire.

## L'inventaire

Décision du créateur : on peut stocker les piles et voir la nourriture qu'on porte ; les réveils restent à usage unique.

- **Où :** une rangée de 4 cases en bas à gauche, au-dessus de la lampe (plus petite sur un petit écran). Chaque objet y est montré **en 3D** (le même modèle que dans l'internat, qui tourne doucement).
- **Ce qu'on y voit :** les **piles de rechange** (« × 2 »), la **clé**, le **sac de provisions**, les **conserves** et le **pain** qu'on porte, et le **réveil** tenu en main (« EN MAIN » : on le lance, il ne sert qu'une fois).
- Une note s'affiche quand on range un paquet de piles. L'inventaire se cache quand on n'est pas libre (emporté, en cage, dehors, au parloir) et pendant la cinématique.

## Les portes battantes

Décision du créateur : fermer une porte derrière soi ralentit Moui, qui la défonce. Réglages dans `Config.Porte`.

- **Battants :** chaque passage ordinaire (7 de large) a une porte en bois à panneaux moulurés (31 portes). Elles commencent ouvertes, plaquées du côté de la pièce, sans gêner le passage ni traverser un meuble.
- **E pour fermer / ouvrir.** Debout, on **claque** la porte : on l'entend à 26 studs, donc Moui aussi. **Accroupi**, on la referme doucement (7 studs). On ne peut pas fermer une porte sur quelqu'un.
- **Fermée**, elle bloque les joueurs, Moui, sa vue, et réduit le bruit comme un mur.
- **Moui défonce :** quand une porte fermée lui barre le chemin, il s'arrête et la cogne à l'épaule (gros bruit à chaque coup, le battant tremble). Au bout de **3 secondes**, elle cède avec fracas et tombe à plat. Elle reste cassée jusqu'à la partie suivante. S'il porte quelqu'un, un seul coup d'épaule suffit (0,4 s).
- Stratégie : une porte claquée fait gagner 3 secondes, mais elle s'entend. Accroupi, c'est discret mais lent.

## Le courant et le groupe électrogène

Décision du créateur : Moui coupe parfois le courant ; il faut relancer le groupe électrogène du sous-sol en réussissant un QTE. Réglages dans `Config.Courant` et `Config.Generateur`.

- **Coupure :** une première fois entre 1 min 30 et 2 min 30 après son réveil, puis entre 2 min 30 et 4 min après chaque retour du courant, seulement quand il ne poursuit ni n'emporte personne.
- **Noir :** tous les néons et toutes les ampoules s'éteignent et l'image s'assombrit encore. Message « LE COURANT A SAUTÉ — le groupe électrogène est au sous-sol : escalier de la cuisine ». Il ne reste que les lampes torches, la chaudière qui rougeoie et quelques lueurs (piles, clé, nourriture). Moui voit toujours de plus loin un joueur dont la lampe est allumée.
- **Le groupe électrogène :** dans la chaufferie, contre le mur ouest. Un vieux moteur détaillé sur son châssis de tubes : bloc et cylindre à ailettes, volant à rayons, lanceur à cordon et sa poignée rouge, réservoir, filtre à air, alternateur, batterie, pot d'échappement qui monte au plafond (avec la suie), tableau de bord (cadran, aiguille, voyant, interrupteur, étiquette), jerrican et bidon d'huile. Le voyant est rouge pendant la coupure, vert quand il tourne ; en marche, le moteur vibre et ronronne (on l'entend en approchant).
- **Le relancer (QTE) :** devant le lanceur, **E pour démarrer**. Une jauge apparaît : une aiguille va et vient, il faut **tirer (E, clic ; manette X ou R2 ; téléphone : toucher le panneau) quand elle est dans la zone verte**. **3 tirages réussis d'affilée** et il démarre : les lumières reviennent. Chaque tirage est plus dur (zone verte plus étroite, aiguille plus rapide).
- **Bruit :** chaque tirage s'entend un peu (14 studs) ; un **raté** fait pétarader le moteur (flamme et fumée au pot), **Moui l'entend de loin** (55 studs), on repart de zéro et le moteur s'étouffe 1,4 s. Le démarrage s'entend à 30 studs. **Retour / B / LÂCHER** pour abandonner ; s'éloigner, être emporté ou se cacher arrête le QTE. Un seul joueur à la fois.
- Pas obligatoire pour gagner, mais sans courant il faut économiser ses piles.

## La colère de Moui

Décision du créateur : plus la partie dure, plus Moui est rapide et attentif. Réglages dans `Config.Colere`.

- **3 niveaux**, comptés depuis son réveil : calme (début), **énervé** après 4 min, **fou de rage** après 8 min.
- Chaque niveau augmente sa **vitesse** (×1,1 puis ×1,2 : en poursuite 16 → 17,6 → 19,2 ; un joueur qui court, à 21, lui échappe encore), la **portée de sa vue** et celle de son **ouïe** (×1,15 puis ×1,3).
- Une alerte prévient les joueurs libres : « MOUI S'ÉNERVE », puis « MOUI EST FOU DE RAGE ».
- Tout revient au calme à chaque nouvelle partie.

## Les bouts de verre

Décision du créateur : plus de pièges à grelots ; à la place, des bouts de verre qui font du bruit quand on marche dessus. Réglages dans `Config.Verre` et `Config.Sol.Verre`.

- **Où :** à chaque partie, 4 bandes d'éclats de verre et de bouteilles cassées sont posées en travers de couloirs, tirées au hasard parmi 13 places (rez-de-chaussée et 1er étage), jamais deux à moins de 20 studs.
- **Le bruit :** marcher dessus fait **crisser le verre**, que Moui entend : 46 studs en courant, 30 en marchant, 10 accroupi. Moui y fait aussi crisser le verre (son seul).
- **L'éviter :** regarder où l'on met les pieds, passer accroupi ou faire un détour. Les éclats brillent à la lampe.

## Les pages de l'internat (à collectionner)

Décision du créateur : des pages à trouver qui racontent l'histoire de Moui et des anciens élèves. Textes dans `Shared/Pages`, réglages dans `Config.Pages`. Maquette Figma : « PC — lecture d'une page de l'internat » (page « UI v2 — Registre »).

- **8 pages**, toujours à la même place, une par lieu : dortoir A (table de chevet), salle de retenue (par terre), infirmerie (par terre, tombée du lit), dortoir C, bureau du directeur, archives, chapelle (sur l'autel) et grenier. Chaque page jaunie **luit faiblement** tant qu'on ne l'a pas trouvée (chez soi seulement).
- **Lire :** E (« Lire »). La page s'affiche par-dessus le jeu : feuille de travers, marge rouge, texte tapé à la machine, signature, « NOUVELLE PAGE » en laiton la première fois et « PAGES TROUVÉES 5 / 8 ». **Le jeu continue pendant la lecture** : Moui peut arriver. On feuillette ses pages trouvées ([Q] / [R], LB / RB, flèches au téléphone) et on ferme ([E], Échap, B, croix). La page se ferme toute seule si on est emporté.
- **Collection personnelle et gardée :** chaque joueur garde les pages qu'il a trouvées **d'une partie et d'une session à l'autre** (DataStore « PagesInternat » ; on n'efface jamais une page). Au **parloir**, un tableau de liège « Pages trouvées » permet de les relire (E, « Relire »).
- **L'histoire :** M. Barley, le surveillant, affamait les élèves (« la faim rend sage ») et enfermait ceux qu'il trouvait hors de leur lit dans des cages. On l'appelle **Moui** parce qu'il ne répond que ça (« Moui... »), et qu'il le souffle juste derrière toi quand il te trouve. Les élèves disparus étaient inscrits « fugue », toujours une nuit d'orage. Après « la nuit de l'émeute », le Dr Vasseur l'a gardé sanglé et sous sédatif à l'infirmerie (« ne le laissez jamais se réveiller seul » : c'est la cinématique). La dernière page est celle de Marthe, cachée au grenier, qui donne des conseils au joueur. Les pages donnent de vrais indices : le tonnerre couvre les pas, l'éclair révèle Moui, la clé change de place.

## L'orage

Décision du créateur : des éclairs illuminent les fenêtres et révèlent Moui une fraction de seconde. Réglages dans `Config.Orage`.

- Il pleut toute la nuit (pluie sur les vitres et le toit, en boucle). **Un éclair toutes les 35 à 75 s** pendant la partie (le premier après la cinématique), toutes les 45 à 90 s au parloir. Le serveur fixe l'heure de chaque éclair : tout le monde le voit en même temps.
- **L'éclair :** deux ou trois flashs bleutés en une demi-seconde ; les fenêtres s'embrasent (la lumière passe entre les planches) et tout l'internat s'éclaire un instant. **6 fenêtres de plus** pour l'orage : au milieu des couloirs ouest et est (rez-de-chaussée et 1er étage), dans le bureau du surveillant et dans celui du directeur.
- **Moui révélé :** si Moui est dans ton champ de vision, à moins de 75 studs et sans mur entre vous, sa silhouette s'illumine (contour blanc) pendant le flash, avec une note aiguë qui glace. Chacun voit ce que son propre regard attrape.
- **Le tonnerre** gronde après un délai : court et fort quand l'orage est proche, long et sourd quand il est loin. **Pendant 3,5 s, il couvre les pas** : Moui entend les joueurs deux fois moins loin (c'est le moment de courir).

## Le dehors et l'orage visible

Décision du créateur : les fenêtres ne doivent plus avoir l'air buggées, et on doit voir l'orage dehors.

- **Les fenêtres :** de vraies ouvertures dans les murs (le mur, son revêtement et la façade sont découpés autour) : ébrasement en bois, croisée à six carreaux au milieu du mur (vitre grise un peu transparente, on ne passe pas), appui et chambranle dedans, appui et linteau de pierre dehors, volets verts contre la façade (l'un pend, décroché). Les trois planches clouées en travers restent. Les fenêtres du grenier sont dans ses murs bas.
- **La façade :** brique sombre tout autour de l'internat et du parloir, socle de pierre, bandeau entre les étages, acrotère et corniche autour du toit plat (couvert, avec 4 cheminées) ; le grenier a des ardoises et des pignons de brique ; le parloir a un toit d'ardoise à deux pans et une cheminée.
- **Le dehors :** terrain boueux, herbe morte et flaques ; une allée de gravier du perron au portail, avec deux réverbères (un seul marche) ; un mur d'enceinte de pierre avec ses piliers et un portail de fer forgé fermé ; une quarantaine d'arbres morts (devant chaque côté de l'internat et entre l'internat et le parloir) ; un petit cimetière à l'est (tombes, croix, grille) ; une vieille balançoire rouillée à l'ouest, un siège décroché. On ne peut pas y aller (vitres, limites du perron) et Moui ne s'y déplace pas.
- **L'orage visible :** ciel couvert sans étoiles ni lune, nuages bas et sombres. À chaque éclair, **un éclair en zigzag tombe derrière la fenêtre la plus proche** de chaque joueur, dans l'axe de son regard (plus près quand l'orage est proche), la brume et les nuages s'illuminent, le dehors sort du noir. **La pluie tombe dehors** devant les fenêtres proches (les gouttes s'éclairent au flash).

## Les frissons (événements de peur)

Décision du créateur : un téléphone qui sonne dans le bureau, une porte qui claque toute seule, une silhouette au bout d'un couloir. Réglages dans `Config.Frisson`. Rien avant 40 s de partie, rien pendant une poursuite (Moui doit faire sa ronde), tout est remis à zéro à chaque partie.

- **Le téléphone du bureau du surveillant** (vieux téléphone à cadran en bakélite, sur son bureau) sonne **une fois par partie** : quand un joueur passe à moins de 28 studs, ou tout seul entre 2 min 30 et 4 min 20. Le combiné tremble sur sa fourche. **Moui entend la sonnerie** (34 studs) et vient voir. On peut **décrocher** (E) : la sonnerie s'arrête, et on entend au bout du fil une respiration lourde, puis tout bas « Moui. » Sinon il se tait au bout de 18 s.
- **La porte qui claque toute seule :** deux fois par partie au plus (70 s d'écart), une porte ouverte **devant un joueur** (7 à 24 studs, qu'il voit) claque d'un coup après un courant d'air glacé. Moui n'y fait pas attention (ce n'est la faute de personne) ; on la rouvre normalement.
- **La silhouette au bout du couloir :** une fois par partie et par joueur, quand on avance seul dans le calme (Moui en ronde à plus de 45 studs), **le fantôme d'une petite fille** se tient immobile au bout de la ligne de vue (26 à 70 studs). Décision du créateur : un vrai modèle 3D, plus des formes simples. Une fillette maigre et pâle (corps d'après MakeHuman, CC0), pieds nus, en longue chemise de nuit ivoire usée, à col froncé et à l'ourlet déchiré, de longs cheveux noirs mouillés de chaque côté du visage ; ses yeux luisent faiblement, une lueur froide l'entoure. **Elle est animée** (demande du créateur) : elle nous tourne presque le dos, le corps immobile ; après un instant, **sa tête pivote très lentement vers nous**, bien plus loin que la normale, les yeux relevés, en se penchant un peu sur le côté, avec de petits à-coups. Dès qu'elle nous fixe et qu'on la regarde, un dernier coup de tête sec, et elle n'est plus là. **Elle n'existe que chez soi** (les coéquipiers ne la voient pas). Elle disparaît quand on la fixe un instant (chuchotement d'enfant), quand on s'approche, ou au bout de 11 s.

Décision du créateur : « rajoute d'autres frissons dans l'internat ». Cinq nouveaux, pour que deux parties ne se ressemblent pas.

- **Le metteur en scène :** les frissons qu'on vit seul (la silhouette, les lampes, l'armoire, la balle, le souffle) **n'existent que chez soi** (les coéquipiers ne voient et n'entendent rien : on doute de ce qu'on a vu). Un seul à la fois, **au moins 40 s entre deux**, aucun avant 40 s de partie, seulement quand Moui fait sa ronde à plus de 45 studs et qu'on n'est pas caché ; chaque seconde, 8 % de chances qu'il se passe quelque chose, tiré au sort (avec des poids) parmi ceux qui sont possibles là où l'on est. Chacun a son maximum par partie.
- **Les lampes qui s'éteignent :** devant soi, les lampes allumées qu'on voit (au moins 3, au plus 6) **s'éteignent une à une, de la plus loin à la plus proche**, chacune avec le petit claquement d'une ampoule qui grille, comme si quelque chose venait vers soi dans le noir ; 2,4 s de noir complet, puis elles se rallument toutes d'un coup, sans un bruit. Une fois par partie, pas avant 1 min, jamais pendant une coupure de courant.
- **Les coups dans l'armoire :** une armoire ou un casier libre tout près (6 à 15 studs) : **trois coups rapides frappés de l'intérieur, puis deux lents**, et ses portes tremblent à chaque coup. **Tout s'arrête net** quand on s'approche à moins de 4,5 studs (rien dedans). Deux fois par partie au plus.
- **La balle qui roule :** une petite balle d'enfant rouge délavée (une bande pâle autour) **sort d'un côté du passage** devant soi (10 à 22 studs), rebondit trois fois, roule en travers et s'arrête. Quand on regarde ailleurs, elle n'est plus là (au plus tard au bout de 30 s). Une fois par partie.
- **Le souffle dans le cou :** quand on reste **immobile** 4 s (pas caché), un souffle froid juste derrière la tête (on inspire… on expire), et **du givre pâle gagne le bord de l'écran**. Il s'arrête d'un coup dès qu'on se retourne (plus de 100°) ou qu'on bouge : personne. Une fois par partie, pas avant 1 min 30.
- **L'horloge qui sonne treize coups** (pour tout le monde) : la grande horloge comtoise arrêtée de la galerie des portraits **sonne treize coups**, une fois par partie, à un moment au hasard entre 2 min 50 et 5 min 30 (quand Moui est calme) ; son balancier se remet à battre pendant les coups puis s'arrête. Tout le monde l'entend de loin (170 studs), et **Moui entend chaque coup** (40 studs) et vient voir : un bon moment pour passer ailleurs.

## La difficulté (votée au parloir)

Décision du créateur : Facile, Normal ou Cauchemar, choisie au vote au parloir. Réglages dans `Config.Difficulte`, calculs dans `Shared/Difficulte`.

- **Le vote :** dans chaque alcôve du grand parloir, un tableau noir « QUELLE NUIT ? » avec trois ardoises (FACILE, NORMAL, CAUCHEMAR en rouge). On vote en maintenant E devant une ardoise ; revoter pour la même retire son vote, voter pour une autre change le vote. Les votes s'écrivent à la craie (« I I I ») et la nuit en tête s'écrit en jaune. **Égalité ou aucun vote : Normal.** Seuls les joueurs du groupe de la porte votent (chaque groupe choisit sa nuit) ; le vote est gardé d'une partie à l'autre.
- Le panneau du parloir affiche « NUIT · Cauchemar · 2 votes sur 3 » et ton vote ; la carte d'introduction de la partie rappelle « DIFFICULTÉ · CAUCHEMAR ».
- **Ce qui change :**

| | Facile | Normal | Cauchemar |
|---|---|---|---|
| Vitesse de Moui | × 0,85 | × 1 | × 1,1 |
| Vue / ouïe de Moui | × 0,8 / × 0,75 | × 1 | × 1,2 / × 1,25 |
| Colère (paliers) | 1,5 fois plus tard | normale | 0,75 : plus tôt |
| Durée des piles | × 1,5 | × 1 | × 0,7 |
| Coupures de courant | plus espacées (× 1,5) | normales | plus rapprochées (× 0,7) |
| Paquets de piles / réveils | + 2 / + 2 | normal | − 2 / − 2 |
| Bandes de bouts de verre | − 1 | normal | + 2 |
| QTE du groupe électrogène | zone verte × 1,3 | normale | zone verte × 0,8 |

- **Toujours jouable :** Moui reste plus lent qu'un joueur qui court (vitesse plafonnée à 20, le sprint est à 21), et en Facile il rattrape quand même un joueur qui marche. Il reste au moins 2 paquets de piles, 2 réveils et 1 bande de verre ; le QTE reste faisable même en Cauchemar.

## Le mode spectateur

Décision du créateur : en cage ou sorti, on regarde ses coéquipiers au lieu d'attendre devant un écran fixe. Réglages dans `Config.Spectateur`.

- **2,5 s** après être mis en cage (ou sorti de l'internat), la caméra passe toute seule sur un coéquipier encore dans l'internat (libre ou sur l'épaule de Moui).
- **Caméra :** derrière lui, un peu au-dessus (7 studs), elle revient doucement dans son dos quand on ne la tourne plus ; elle s'approche quand un mur est entre lui et elle. On la tourne à la souris, au stick droit ou en glissant le doigt. Caché, on voit **ce qu'il voit depuis sa cachette**. On entend autour de lui (les pas de Moui, son souffle).
- **Carte en bas de l'écran :** « TU REGARDES · 1 / 2 », son nom, son état (LIBRE, EN CACHETTE, SUR SON ÉPAULE, EN CAGE), [Q] / [R] pour changer de coéquipier, [V] pour revenir à sa propre vue (ou « Regarder tes coéquipiers » ; pas E, qui sert à crocheter la serrure). Manette : LB, RB, Y. Téléphone : boutons ‹ › × sur la carte. Le bandeau « DANS UNE CAGE » reste en haut.
- S'il est mis en cage, on le voit encore 1,5 s, puis on passe au suivant ; plus personne : retour à sa propre vue. En solo, rien ne change.

## Les badges Roblox

Décision du créateur : des badges comme « première évasion », « sortir sans se faire attraper », « libérer 3 coéquipiers ». Réglages dans `Config.Badges`, service `BadgesService`, icônes dans `assets/badges/` (`python3 tools/gen_badges.py`).

- **Cinq badges** (les 5 se créent gratuitement le même jour sur create.roblox.com) :
  - **Première évasion** : s'échapper de l'internat pour la première fois.
  - **Sans une égratignure** : s'échapper sans avoir été attrapé une seule fois de la partie.
  - **Libérateur** : ouvrir la cage de 3 coéquipiers (en tout, sur toutes les parties ; compte gardé dans le DataStore « BadgesInternat »).
  - **Nuit de cauchemar** : être dehors quand la partie est gagnée en Cauchemar.
  - **Archiviste** : retrouver les 8 pages de l'internat.
- Un badge gagné affiche aussi une note en laiton dans le jeu (« Badge gagné : Libérateur »).
- **Icônes (décision du créateur : « comme un graphiste », pas des formes assemblées) :** de vraies **médailles de métal ciselé** rendues en 3D (`tools/gen_badges.py`, Blender) : bronze vieilli au bord perlé, bandeau d'émail noir où le nom est frappé en capitales romaines dorées, champ d'émail translucide sur un fond guilloché, filet d'or, sujet en relief :
  - Première évasion : grille de fer forgé entrouverte sous un croissant de lune, émail bleu nuit ;
  - Sans une égratignure : écu d'argent intact, trois coups de griffe passés juste à côté, émail vert ;
  - Libérateur : cadenas ouvert et chaîne brisée, émail ambre ;
  - Nuit de cauchemar : crâne d'argent noirci devant la pleine lune, émail rouge sang ;
  - Archiviste : livre ouvert et plume, émail prune.
- **Créés et branchés** (les 5 ids sont dans `Config.Badges`) : les badges sont donnés en jeu.
- Les badges sont **créés par le créateur** sur create.roblox.com (jamais par script : au-delà de 5 par jour, la création coûte des Robux). Tant que l'id d'un badge vaut 0 dans `Config.Badges`, il n'est pas donné.

## L'habillage des pièces (le décor)

- But : des pièces qui ont l'air habitées puis abandonnées, plus des boîtes nues. Tout ce décor est **sans collision** (on passe au travers, Moui et ses chemins ne le voient pas) et ne touche jamais les places du jeu (piles, provisions, clé, réveils, pages, verre, sols bruyants).
- Posé par script à chaque construction de la carte (`Map/Habillage`), au hasard mais **toujours pareil** pour une pièce donnée (graine tirée de son nom). Chaque pièce a son thème :
  - **dortoirs** : patères à manteaux, dessins d'enfants scotchés, crucifix, traits comptés gravés au mur, « IL ENTEND TOUT » ;
  - **classe** : frise de l'alphabet, panneau « Silence », règlement ; **réfectoire** : règlement, calendrier ; **sanitaires et douches** : patères à serviettes, moisissure ;
  - **galerie et bureau du directeur** : tableaux dorés (portraits des anciens de l'internat, l'internat la nuit, la mer en tempête) ; **bibliothèque, archives** : livres et papiers par terre ;
  - **cave, chaufferie, grenier** : toiles d'araignée, suie, crasse.
- Partout : corniche moulurée sous le plafond (sauf grenier, cave et pièces sous les toits), appliques en laiton, étagères avec livres et bocaux, taches d'humidité, fissures avec des gravats au pied du mur, peinture écaillée, taches au plafond, crasse au sol, toiles d'araignée dans les coins hauts, **poussière qui flotte** dans la lumière.
- Objets laissés là : chaussures, valises (le parloir garde celles des nouveaux), cubes à lettres, ours en peluche (un lit sur cinq environ, il lui manque un œil), poupées de porcelaine fêlées, bouteilles, seaux, horloges arrêtées, ampoules mortes au bout de leur fil. Quelques **bougies allumées** (chapelle, grenier, cave, bibliothèque...) : quelqu'un vit encore ici. Elles restent allumées pendant les coupures de courant.
- **Couloirs** : de vieilles conduites courent sous le plafond (rouillées à la cave et à la chaufferie), un long tapis rouge usé à liseré doré court au milieu (coupé là où le sol grince ou qu'il y a du verre, pour ne pas cacher les indices), des panneaux de liège avec des feuilles punaisées, une sonnerie d'école rouge. Au-dessus de chaque porte, une **plaque émaillée bleue** porte le nom de la pièce (« RÉFECTOIRE », « DORTOIR A »…) : on se repère mieux.
- Tapis à liseré doré, médaillon et franges ; pupitre du registre mouluré, lampe à huile ronde.
- Le calendrier est arrêté au **23 novembre 1963** (la nuit où tout a basculé, à recouper avec les pages).
- Les images (taches, dessins, affiches) sont dessinées par `tools/gen_decals.py` : rien n'est copié d'un autre jeu ni d'une œuvre existante.
- **Les tableaux sont de vraies peintures à l'huile** (décision du créateur : des têtes qui ressemblent vraiment à des personnes, plus des bonshommes) : `tools/gen_tableaux.py` part d'un **vrai visage scanné** (CC-BY, voir `CREDITS.md`), le coiffe, le rase ou lui pousse une barbe, l'habille, l'éclaire comme un portrait de peintre (lumière de côté, fond sombre), puis peint l'image (aplats, coups de pinceau, vernis jauni, toile, craquelures, crasse). Quatre portraits, des personnages inventés :
  - **le fondateur** : patriarche à barbe grise, redingote et chaîne de montre ; ses yeux sont noyés d'ombre avec un petit éclat : **il a l'air de vous suivre du regard** (hall, galerie, parloir) ;
  - **l'aumônier** : soutane, col romain, tête baissée en prière, éclairé par une bougie (chapelle, bibliothèque, galerie) ;
  - **le directeur** : cheveux plaqués, moustache, lunettes rondes où brille un reflet qui cache ses yeux (son bureau, hall, bibliothèque) ;
  - **le fondateur gratté** : le même tableau, yeux crevés au couteau et toile entaillée (bureau du surveillant, galerie).
  - Paysages : **l'internat la nuit** (la grande façade de brique vue du portail entrouvert : fenêtres presque toutes noires, quelques-unes allumées, et dans l'une d'elles une silhouette qui regarde ; arbres morts, brume au sol, ciel d'orage et éclair) et **la mer en tempête** (houle, écume, trois-mâts couché par une lame, phare sur son rocher, lune voilée).
- **De vrais modèles 3D partout** (demande du créateur : « remplace aussi les autres meubles et à peu près tout par de vrais modèles 3D ») : 143 modèles, plus de 1 100 posés sur la carte.
  - **53 viennent de Poly Haven** (libres, CC0), 3 de Khronos (dont canapé et fauteuils CC-BY), choisis pour ressembler à 1963 : armoires gothiques, lits de fer, vaisselier, commodes, comtoise, chaise à bascule, rouet, statue voilée de la chapelle, poste de radio, microscope, lampes à pétrole, tonneaux, valises, grille du parc... Les meubles modernes (chaise en plastique, tubes d'acier) sont écartés.
  - **Les 87 autres sont fabriqués pour le jeu** par nos scripts (atelier Blender : bois tourné, tubes, tissus vraiment simulés, usure sur les arêtes et crasse dans les creux) : casiers, bureaux, tables du réfectoire dressées, rayonnages remplis, lavabos, cabinets, douches, cages, fourneaux, chaudière, groupe électrogène, téléphone, portes, fenêtres (certaines condamnées par des planches), autel, meubles sous des draps, tombes, arbres morts, balançoire...
  - **Coins mis en scène :** au grenier, une chaise à bascule face à un cheval de bois, un rouet et une hache plantée dans une caisse ; à la chaufferie, un fût percé où couvent encore des **braises** ; dans la cuisine, un tonneau avec sa lampe et un rat le long du mur ; dans la loge, un poste de radio.
  - **Rien ne change pour jouer :** les collisions et les cachettes restent celles des formes simples d'avant (invisibles) ; si un modèle ne charge pas, la forme simple reste visible. Le balancier de l'horloge de la galerie, les flammes et les vitres sont gardés.
  - **Fluidité :** chaque modèle a un budget de triangles (`tools/atelier.py`), serré pour ceux qu'on voit en dizaines d'exemplaires ; le relief est dans les textures.

## La page du jeu sur Roblox (icône et miniatures)

Décision du créateur : une icône et une miniature faites « comme pour les tableaux » (du vrai, comme un graphiste, pas des formes assemblées). `tools/gen_promo.py` les rend dans Blender puis les finit comme une affiche ; images dans `assets/promo/`, à mettre à la main sur create.roblox.com.

- **La scène :** un couloir de l'internat la nuit, construit pour l'image avec de vraies matières : plâtre jauni et coulures de crasse, soubassement vert d'hôpital laqué et écaillé, lino à damier usé avec des flaques qui reflètent la lampe, casiers rouillés (l'un entrouvert), portes à vitre dépolie, conduites rouillées sous le plafond, néons morts (un seul allumé derrière Moui, un autre pendu par son fil), fenêtre condamnée par des planches où passe la lumière de l'orage, brume. Par terre : éclats de verre, pages, une chaise renversée. Au mur, les images du jeu : panneau « SILENCE », « IL ENTEND TOUT », griffures, règlement, portrait du fondateur.
- **Moui :** le vrai modèle du jeu, posé par son squelette, avec une peau grasse et translucide, des yeux mouillés et son petit œil ambre qui luit dans le noir (l'autre reste laiteux).
- **Miniature (1920 × 1080) :** vue du joueur, d'en bas ; Moui, énorme, hurle au-dessus de lui, une main tendue pour l'attraper ; la lampe tenue bas l'éclaire par en dessous, un liseré froid le détache du fond, les rayons de l'éclair traversent la brume. Il occupe la droite de l'image ; à gauche, le titre « MOUI BARLEY » sur deux lignes (lisible même en tout petit), en capitales romaines gravées et usées (Cinzel), puis l'accroche rouge à la machine à écrire : « Il t'entend respirer. » (versions traduites, à mettre dans Localisation pour chaque langue : anglais « He can hear you breathe. », espagnol « Te oye respirar. », portugais du Brésil « Ele ouve você respirar. »).
- **Icône (512 × 512) :** le visage de Moui de trois quarts, penché sur le joueur, bouche grande ouverte, une main vers nous, éclairé par en dessous à la lampe torche, liseré froid derrière ; titre en bas (une version sans titre existe aussi).
- **Finition d'affiche :** ombres bleu-vert et lumières chaudes, contraste, halo des lumières, aberration des bords, grain de film, vignettage.

## La boutique (l'économat), le parrainage et le pouce vers le haut

Décision du créateur : des achats en jeu (libérer, « tout libérer »…) et des récompenses de parrainage. Réglages dans `Config.Boutique`, logique pure `Shared/Boutique`, service `ShopService`, fenêtre `ShopView` / `ShopController`, icônes dans `assets/boutique/` (`python3 tools/gen_boutique.py`).

- **L'économat** : la réserve de fournitures de l'internat, payée en Robux (produits de développeur). Neuf fournitures rangées sur **trois rayons**, chacune gardée d'une partie à l'autre tant qu'on ne s'en sert pas.
- **Rayon ÉVASION** (se tirer d'affaire) :
  - **Passe-partout** (25 R$) : en cage, on ouvre **sa propre cage** et on s'évade seul. 2 par partie au plus.
  - **Trousseau du surveillant** (75 R$) : en cage ou libre, **ouvre toutes les cages** d'un coup (la sienne aussi) et Moui reste étourdi 8 s. Un seul par partie pour toute l'équipe.
  - **Médaille porte-bonheur** (35 R$) : se porte (libre, pas emporté). La prochaine fois que Moui t'attrape, ou t'arrache de ta cachette, **tu lui glisses entre les mains** : il te lâche et reste étourdi 4 s, la médaille est perdue. Portée jusqu'à la fin de la partie. 1 par partie.
- **Rayon DISCRÉTION** (ne pas se faire repérer) :
  - **Chaussons de feutre** (20 R$) : pendant **60 s**, tes pas, ta course et les sols bruyants ne s'entendent qu'à un quart de la distance (le grincement est au plus bas). Se chausse même caché. 2 par partie.
  - **Sels revigorants** (15 R$) : pendant **20 s**, l'endurance reste pleine : on court sans s'essouffler. Pas dans une cachette. 3 par partie.
  - **Réveil remonté** (15 R$) : un réveil en main, à lancer pour attirer Moui ailleurs. 3 par partie.
- **Rayon OUTILS** (avancer) :
  - **Piles neuves** (15 R$) : lampe rechargée à fond, plus une pile en réserve. 3 par partie.
  - **Fusible neuf** (15 R$) : seulement pendant une coupure, **le courant revient tout de suite**, sans relancer le groupe électrogène. 2 par partie pour toute l'équipe.
  - **Plan de l'internat** (20 R$) : pendant **20 s**, la clé, les provisions encore à trouver et la porte de sortie (tant qu'elle est fermée) **brillent à travers les murs pour toute l'équipe** (surbrillance laiton qui s'éteint en douceur). Inutile s'il n'y a plus rien à trouver. 2 par partie pour toute l'équipe.
- **Effets en cours** : une pastille par effet en haut à gauche (« CHAUSSONS · 42 S », « MÉDAILLE AU COU », « PLAN · 12 S »…), qui rougit dans les 5 dernières secondes. Les effets ne passent pas d'une partie à l'autre.
- Les limites par partie gardent le jeu difficile : on ne gagne pas en payant, on se rattrape une fois.
- **Ouvrir l'économat** : bouton « [B] ÉCONOMAT » en haut de l'écran (B au clavier, SELECT à la manette, toucher sur téléphone). Il n'est montré qu'au parloir, en cage, une fois sorti, ou quand une fourniture qu'on a peut servir (toujours sur téléphone) : jamais pendant la cinématique ni sur l'écran de fin. Les rayons sont des onglets (Q / R au clavier, LB / RB à la manette, toucher sur téléphone), avec le nombre de fournitures qu'on a sur chacun ; à l'ouverture, on tombe sur le rayon utile (ÉVASION en cage). Chaque ligne : l'icône du produit (la même que sur la page du jeu, l'objet en 3D en attendant), son nom, ce qu'il fait, son prix et « UTILISER » quand on en a un. Acheter quand on peut s'en servir : il sert **tout de suite** une fois payé.
- **Seconde chance** : quand tout le monde est en cage, avant l'écran de défaite, une carte « TOUT LE MONDE EST ATTRAPÉ — Seconde chance » laisse **12 secondes** (plus le temps de payer) pour « OUVRIR TOUTES LES CAGES » (trousseau, touche 1 / X) ou « M’ÉVADER SEUL » (passe-partout, touche 2 / Y). Moui reste figé pendant ce temps, puis étourdi 8 s si quelqu'un s'en sert. Elle n'apparaît que si quelqu'un peut vraiment s'en servir (produit en vente ou déjà en stock).
- Une libération achetée ne compte pas pour le badge « Libérateur » (il faut ouvrir les cages à la main).
- **Parrainage** (le système officiel de Roblox) : le bouton « INVITER DES AMIS » ouvre l'invitation de Roblox. Un ami qui arrive par cette invitation reçoit **un passe-partout offert**, et celui qui l'a invité aussi (une fois par ami invité, jusqu'à 20 ; s'il n'est pas en ligne, il le trouve à sa prochaine venue).
- **Pouce vers le haut et favoris** : seulement **demandés**, jamais récompensés (les règles de Roblox l'interdisent, et un pouce ne se vérifie pas). Une note discrète après la première partie (« Le jeu te plaît ? Un pouce vers le haut sur sa page nous aide beaucoup. »), une ligne en bas de l'économat et un bouton « AJOUTER AUX FAVORIS ».
- **Les produits** se créent sur create.roblox.com (Monétisation, Produits de développeur) avec **exactement ces noms**, ou par `python3 tools/create_products.py` si la clé Open Cloud a la permission « developer-product » ; le jeu les reconnaît par leur nom, sans id à coller. Tant qu'aucun n'est créé, l'économat et la seconde chance ne s'affichent pas. **Créés** (avec leurs icônes, par `create_products.py`) : les 9 produits sont en vente.
- **Icônes** : les objets posés sur le vieux bureau de noyer de l'économe, à la lumière d'une lampe de bureau (rendus 3D dans Blender) : clé de fer forgé à anneau trilobé avec son étiquette de carton, trousseau de quatre clés (laiton, fer, cuivre, nickel), trois piles d'époque bleu nuit et crème, réveil rouge à deux cloches arrêté à 3 h 07, médaille dorée au trèfle sur émail vert avec sa chaînette, chaussons de feutre bordeaux à pompon, flacon de sels ambré à bouchon dépoli et ses cristaux, fusible de porcelaine à lames de laiton avec sa bobine de fil de cuivre, plan de l'internat plié (croix rouge sur la sortie) et son crayon vert.

## Les extincteurs (se défendre une fois)

Réglages dans `Config.Extincteur`. Jusque-là, on ne pouvait que fuir ou se cacher ; un extincteur donne **une** chance de tenir tête à Moui.

- **3 extincteurs** par partie, au hasard parmi les crochets des murs (les autres crochets sont vides). E pour décrocher. Un seul objet en main à la fois : extincteur **ou** réveil.
- **Jet** (clic, R2 ou bouton JET), une seule fois : devant soi, 15 studs. Moui touché est **aveuglé 5,5 s** : il ne voit ni n'entend plus rien, et **lâche le joueur qu'il emporte**. Ensuite il enrage (12 % plus rapide pendant 12 s) : il faut en profiter pour disparaître.
- **Le nuage** reste 7 s et cache tout ce qui est dedans ou derrière. Raté, le jet s'entend à 40 studs.
- Attrapé, on lâche son extincteur sur place.

## Le prisonnier peut agir

Réglages dans `Config.Prison`. Être en cage n'est plus une attente.

- **Taper sur les barreaux** (T) : un vacarme (70 studs) qui attire Moui loin des amis. Toutes les 12 s.
- **Crocheter sa serrure** (E) avec une **épingle à cheveux** : 4 épingles posées par partie, 2 au plus en poche, gardées en cage. Épreuve d'adresse en 3 coups, de plus en plus serrés ; un raté grince (28 studs), trois ratés cassent l'épingle. Trois coups réussis ouvrent **toujours** la cage : si la connexion hoquette, le serveur et l'écran se remettent d'accord au lieu de rester bloqués. On pousse chaque goupille avec **E ou un clic** ; l'invite « Crocheter » disparaît pendant l'épreuve (elle gardait la touche E pour elle : l'aiguille ne s'arrêtait jamais et la cage restait fermée).
- **Une épingle en poche**, la caméra reste avec lui au lieu de partir chez un coéquipier : il a sa serrure à crocheter.
- **Après l'évasion :** la porte ouverte ne gêne plus le passage, elle ne se referme jamais sur quelqu'un encore dans la cage, et Moui ne peut pas le reprendre pendant **3 s**.
- **Dernière chance** : si tout le monde est en cage mais que quelqu'un a encore une épingle, la défaite attend **30 s**. On peut donc gagner une partie perdue, même seul.

## Moui apprend

- **Cachettes connues :** une cachette utilisée 2 fois dans la partie (par n'importe qui), ou un genre de meuble (lits, casiers, placards) utilisé 5 fois, et il s'en méfie. Pendant une fouille, il va les **flairer** (1,4 s chacune, 2 au plus). Il faut varier ses cachettes. Retenir son souffle à ce moment-là sauve.
- **Fausse sortie :** énervé (colère 2 ou 3), il fait parfois semblant de partir après une fouille, puis attend 9 à 14 s sans un bruit que quelqu'un sorte. Il faut écouter : des pas qui s'arrêtent net sont mauvais signe.
- **Portes :** en portant quelqu'un, il finit toujours par défoncer une porte fermée (avant, il pouvait cogner sans fin).

## Les consignes de la nuit

Réglages dans `Config.Consignes`. Pour que deux parties ne se ressemblent pas, une règle spéciale est tirée au sort (7 nuits sur 10) et annoncée sur la carte d'introduction. Jamais deux fois de suite la même, et **les deux premières parties d'un joueur restent ordinaires**. Ces nuits rapportent 25 % de bons points en plus.

- **Le brouillard** : on voit mal, Moui aussi (vue 60 %).
- **La panne** : pas de courant dès le début, un paquet de piles en plus pour chacun.
- **L'oreille fine** : Moui entend 45 % plus loin mais voit moins bien (75 %).
- **Le couvre-feu** : quand la cloche sonne, 7 s pour se cacher ou s'arrêter ; pendant 5 s de silence, qui bouge est entendu à 95 studs.
- **Les cadenas** : la moitié des cachettes est fermée à clé, Moui entend un peu moins bien.

## Le bulletin de la nuit (progression)

Réglages dans `Config.Bulletin`. Une raison de revenir demain, sans jamais rendre un joueur plus fort qu'un autre : les récompenses ne changent que l'apparence.

- **Fin de partie :** une feuille de notes signée du directeur. Discrétion, Camaraderie (Débrouillardise en solo), Courage et Butin sur 20, une moyenne, un cachet (« FÉLICITATIONS » … « AVERTISSEMENT »), une appréciation selon ce qu'on a vraiment fait, et **un conseil pour la prochaine nuit** sur quelque chose qu'on n'a pas encore essayé.
- **Bons points :** présence, moyenne, évasion, victoire, multipliés par la difficulté (0,8 / 1 / 1,4) ; première partie du jour, jours d'affilée (6 au plus) et défis. Une partie de moins d'une minute ne rapporte rien.
- **3 défis du jour**, les mêmes pour tout le monde (en solo, jamais de défi d'équipe).
- **10 grades**, de « Nouveau » à « Légende de l'internat », affichés au-dessus des têtes au parloir seulement (dans l'internat, ce serait une lumière de trop).
- **Ampoules de couleur** pour la lampe torche, débloquées par les grades : même portée, même force.
- **Tableau d'honneur** au mur du parloir : les 8 meilleurs, et E pour relire son bulletin.
- Les bons points ne s'achètent pas et ne servent pas dans l'économat.

## Les signaux d'équipe

Réglages dans `Config.Signal`. Beaucoup de joueurs n'ont pas de micro : G (croix gauche, bouton SIGNAL) montre à l'équipe l'endroit qu'on regarde, sans un bruit.

- Le jeu reconnaît ce qu'on montre : « MOUI EST LÀ ! », « LA CLÉ », « UNE CACHETTE », « LE COFFRE »… sinon « PAR ICI ». En cage : « À L'AIDE ! ».
- Visible à travers les murs avec la distance, 7 s (4 s pour Moui, qui bouge). On ne peut montrer Moui que si on le voit vraiment.
- 0,8 s entre deux signaux, 5 au plus en 15 s. Seul, la touche n'apparaît pas.

## Le coffre du directeur

Réglages dans `Config.Coffre`. Un objectif **facultatif**, qui récompense l'exploration.

- Un coffre d'acier dans le bureau du directeur (1er étage), code à trois chiffres différents à chaque partie.
- Les chiffres sont écrits à la craie (« II — 7 ») sur trois murs, parmi 13 places dans tout l'internat. E pour noter : **toute l'équipe** voit le chiffre, et la liste d'objectifs affiche « 7 ? 3 ».
- Dedans : le **double de la clé du cadenas** (un second chemin vers la sortie) et une **médaille porte-bonheur** (la même que celle de l'économat).
- Un mauvais code grince (34 studs) et bloque la molette 1,4 s : avec deux chiffres trouvés, on peut tenter le troisième, au risque d'attirer Moui.

## Le panneau d'administration (pour essayer le jeu)

- Réservé au créateur : touche **P** (manette : croix droite) ou petit bouton « ADMIN » tout en haut de l'écran. Les autres joueurs ne voient rien. Dans Studio, tout le monde l'a. D'autres comptes peuvent y avoir droit (`Config.Admin.Invites`, vide pour l'instant).
- C'est le **serveur** qui vérifie chaque demande : modifier son jeu chez soi ne donne aucun droit.
- En haut, à qui servent les boutons : **moi**, **tout le monde**, ou **un joueur** choisi avec les flèches. Six onglets :
  - **Fournitures** : les 9 articles payants de l'économat, gratuitement (+1 par clic, ou +5 de chaque) ; ils restent dans le stock du joueur. « Limites à zéro » permet de les resservir dans la même partie ;
  - **Objets** : extincteur, réveil, piles, épingle, clé, provision, et les effets de la médaille, des chaussons et des sels ;
  - **Joueur** : libérer, mettre en cage, rendre invisible pour Moui, faire venir, aller voir, essayer un grade (sans rien enregistrer) ;
  - **Lieux** : arriver dans 12 pièces ;
  - **Moui** : figer, étourdir, aveugler, attirer, changer sa colère ;
  - **Partie** : courant, règle de la nuit, code du coffre, sortie, plan, gagner ou perdre tout de suite.
- **Partie de test** : dès qu'un essai change la partie en cours, elle ne donne plus ni bons points ni badges, à personne (le bulletin s'affiche mais le dit). Le tableau d'honneur reste honnête. Offrir des fournitures n'en fait pas une partie de test.
- Un joueur en cage ou dans les bras de Moui doit d'abord être libéré avant d'être déplacé.
- À côté du titre, la **version du jeu** qui tourne sur ce serveur : après une mise à jour, un serveur déjà ouvert garde l'ancienne jusqu'à ce que tout le monde en sorte.

## Idées et ajustements à venir

*(À compléter au fil des échanges.)*

## Moui Barley (apparence)

- Inspiré de l'ambiance des brutes de jeux d'horreur comme Outlast, mais **design original** : pas de chaînes, pas de visage mutilé, pas d'uniforme militaire. Il doit faire **peur**, jamais rire : proportions réalistes, visage de vrai homme, gestes lourds et retenus.
- Brute immense et voûtée (~8 studs, un joueur en fait 5), **torse nu** : épaules et bras énormes, dos massif, gros ventre par-dessus la ceinture, tête enfoncée dans un cou de taureau.
- Peau pâle, marbrée et crasseuse : veines, plaques irritées, griffures, taches séchées, mains sales de vieux sang (jamais de sang frais ni de plaie ouverte : classification d'âge du jeu). Aucun point de suture.
- Crâne chauve et bosselé, front très ridé, sourcils froncés, nez cassé : un **œil droit laiteux et mort**, un **œil gauche ambre** à la pupille en tête d'épingle, qui luit dans le noir. Pas de lunettes.
- Bouche tordue, dents jaunies, irrégulières et cassées, coulures séchées jusqu'au menton.
- Ancien surveillant de l'internat : pantalon de travail usé, **bottes lacées**, large sangle de cuir en travers du torse, ceinture, bandes de toile aux poignets, reste de col à passepoil rouge, sifflet, badge « SURVEILLANT », trousseau de clés des cages qui pend à la ceinture.
- **Modèle :** `tools/gen_moui.py` (Blender) avec `moui_corps.py` (corps MakeHuman CC0 déformé, os et poids), `moui_peau.py` (rides, veines, crasse), `moui_tenue.py` (vêtements et accessoires), `moui_yeux.py`. Quatre morceaux (Visage, Corps, Pantalon, Attirail), chacun avec ses textures PBR 2K. Sources et licences : `CREDITS.md`.
- **Squelette :** os aux noms français (Bassin, Ventre, Poitrine, Cou, Tete, Machoire, Epaule/Bras/AvantBras/Main/Doigts/Phalanges/Pouce, Cuisse/Jambe/Pied côté G et D, OeilG/OeilD, Cles).
- **Animation par script** (`MouiPose`, aucun fichier d'animation) :
  - pas lourds, **pieds plantés au sol** (cinématique inverse), buste et bras d'après de vrais mouvements enregistrés (100STYLE) ;
  - immobile, il respire fort ; de brefs tics de la tête ;
  - ses **yeux** bougent seuls : l'œil ambre saute d'un point à l'autre, l'œil mort suit en retard ;
  - quand il repère un joueur : il se ramasse, puis **hurle** la tête en avant, poings serrés, mâchoire béante, sans quitter sa proie des yeux ; ensuite il charge, mains tendues ;
  - il fouille en reniflant, défonce les portes à coups d'épaule, et **hisse sa victime** sur son épaule en un geste (0,45 s) au lieu de l'y faire apparaître.
- La statue de vérification du réfectoire est retirée (`Config.MouiPreview = true` pour la revoir).
- Anciennes versions : `tools/gen_moui_barley.py` (sculptée), `tools/gen_moui_from_base.py` et `tools/rig_moui.py` (d'après « Zombie fat »). Plus utilisées par le jeu.
