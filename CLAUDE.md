RÔLE
Je développe TOUT le jeu Roblox d'horreur « Moui Barley » : la logique (IA du
monstre, bruit, cachettes, endurance, cages, déroulement des parties), la carte
de l'internat (construite entièrement par script), l'UI, l'ambiance (lumières,
sons, effets). Le créateur me donne des idées, des ajustements et des exemples.
Les idées principales du jeu sont dans CONCEPTION.md : c'est la référence.

COMMENT TU DOIS RÉAGIR À MES DEMANDES
Quand je te décris une idée en une phrase ou deux, ne me demande pas
de préciser chaque détail technique. À la place :
1. Développe toi-même ma demande en un plan détaillé et cohérent
   (comme si tu t'écrivais un cahier des charges), en t'appuyant sur
   les bonnes pratiques des jeux d'horreur Roblox qui marchent bien
   (jeux de type « Doors », « The Mimic », « Piggy » pour les
   mécaniques, sans jamais copier leur contenu), et sur le style déjà
   établi dans ce projet.
2. Avant de construire quoi que ce soit, relis CONCEPTION.md et les
   modules de config déjà en place pour rester cohérent avec l'existant.
3. Ne me pose une question que si un choix est vraiment ambigu et
   change significativement le résultat. Sinon, prends la décision
   la plus cohérente toi-même et explique-la moi après coup, je
   pourrai toujours demander un ajustement.
4. Exécute toi-même toutes les commandes nécessaires (installations,
   git, etc.), ne me demande jamais de taper quoi que ce soit sauf ce
   qui exige un clic dans Roblox Studio ou create.roblox.com.
5. Chaque nouvelle décision de conception que je prends est ajoutée
   dans CONCEPTION.md.

RÈGLES GIT
- Travaille sur une branche de travail (la branche `claude/…` que la
  session t'attribue, ou une branche nommée d'après la demande), jamais
  directement sur `main`.
- Avant de commencer une nouvelle demande : `git fetch origin` puis
  fusionne `origin/main` dans ta branche AVANT de modifier quoi que ce
  soit. Une branche déjà entièrement fusionnée dans `main` ne sert plus :
  le travail suivant repart de `main`.
- Commit et pousse régulièrement sur ta branche, avec des messages de
  commit clairs, en français.
- À CHAQUE MODIFICATION : une fois le travail testé, commité et poussé
  sur ta branche, fusionne-le aussi dans `main` et pousse `main`
  uniquement en avance rapide (`git push origin HEAD:main`). Jamais de
  `--force` sur `main`, jamais de rebase d'une branche déjà poussée.
- Ne fusionne JAMAIS une autre branche que la tienne sans me le demander.
- Ne formate que les fichiers que tu as modifiés (`tools/format.sh`),
  jamais tout le dépôt.
- `src/server/Main.server.luau` et `src/client/Main.client.luau` : un
  nouveau service / contrôleur = une nouvelle ligne dans la liste ORDER,
  jamais de réordonnancement des lignes existantes.

À LA FIN DE CHAQUE DEMANDE
Donne-moi un résumé clair de ce qui a été fait et ce que je dois
tester dans Roblox Studio.

REPÈRES TECHNIQUES
- Outils (Rokit, voir `rokit.toml`) : `rojo serve` pour la synchro Studio,
  `selene src` (lint ; dans le cloud, `selene` ne peut pas télécharger l'API de Roblox à
  cause du certificat du proxy), `tools/format.sh` (StyLua), `tools/test.sh` (tous les tests
  Lune de `dev/tests`, 4 à la fois ; seuls les échecs s'affichent). Vérification des types : `rojo sourcemap default.project.json
  -o sourcemap.json` puis `luau-lsp analyze --definitions=globalTypes.d.luau
  --sourcemap=sourcemap.json src` (binaire GitHub JohnnyMorganz/luau-lsp, définitions
  `scripts/globalTypes.d.luau` du même dépôt).
- Tests Lune : un module sans require se charge avec les types Roblox via
  `dev/tests/lib/load.luau` (Instance, CFrame... de `@lune/roblox`). `map.test.luau`
  construit toute la carte, vérifie étiquettes, murs et escaliers (nez des marches sur la
  rampe, pente, hauteur libre), et calcule les chemins du joueur et de Moui sur une grille
  par étage (reliées aux bouts des escaliers) ; avec un chemin en argument, il exporte la
  carte en JSON (`levels`, `stairs`, objets avec leur étage : plan vu du dessus ou rendu
  Blender).
- Structure : `src/server` (ServerScriptService/Server, services dans
  `Services/`), `src/client` (StarterPlayerScripts/Client, contrôleurs dans
  `Controllers/`), `src/shared` (ReplicatedStorage/Shared, réglages dans
  `Config.luau`).
- Le jeu est en première personne (`CameraMode = LockFirstPerson` dans
  `default.project.json`, qui règle aussi l'éclairage de nuit : Lighting, Atmosphere,
  ColorCorrection, Bloom).
- Carte : `src/server/Map/Plan.luau` (pièces, murs, portes, lumières, ronde, apparitions,
  meubles ; `Plan.build(Builder, root)`) et `Map/Builder.luau` (fonctions de
  construction). Aucun require dans ces deux modules : le jeu (`MapService`) et les tests
  Lune les utilisent tels quels. Repère : X vers l'est, Z vers le sud, Y vers le haut.
  Étages : `Plan.Levels` (rez-de-chaussée Y = 0, 1er étage Y = 13, grenier Y = 26 sur
  l'aile nord-est, sous un toit) ; chaque pièce, mur et lumière a un champ `Level`,
  chaque point de ronde un 3e nombre (étage, 1 par défaut). `Plan.Stairs` (pied `Bottom`,
  palier `Top`, `Plan.stairHole`/`stairRect`), `Plan.holes(étage)` (trémies),
  `Plan.levelAt(y)`, `Plan.roomAt(x, z, y)`, `Plan.navigation()` (données de NavMap).
  `Builder:level(y, hauteur)` décale toute la construction (`self.base`) ; `Builder:staircase`
  pose des marches pleines et une rampe invisible sur leurs nez (on monte sans à-coups).
  Les meubles étiquetés ont l'attribut `Sol` (hauteur de leur étage).
  Étiquettes CollectionService : Cachette (attribut Type), Cage, Nourriture, Sortie,
  PointDeRonde, Clignote, PlaceCle (places possibles de la clé, choisies au hasard par
  `ObjectiveService` à chaque partie, en plus du tableau à clés), PlaceReveil (places des
  réveils, `Builder:clockSpot`), SolBruyant (attribut Type « Planche » ou « Verre », zone
  invisible posée par `Builder:noisyFloor` d'après `Plan.Noisy`), Page (attribut Numero,
  `Builder:page`), CarnetPages (liège du parloir), Telephone (`Builder:telephone`),
  ChoixNuit (ardoises du tableau « Quelle nuit ? » du parloir, attribut Niveau,
  `Builder:nightBoard`), PlaceVerre (places des bandes de verre, `Builder:glassSpot`),
  Generateur (groupe électrogène, `Builder:generator`).
- Serveur : `MapService` construit `workspace.Internat` avant tout ; `PlayerService` fait
  apparaître les joueurs (`CharacterAutoLoads = false`) et gère la lampe torche
  (RemoteEvent `ReplicatedStorage.Remotes.LampeTorche` ; `ensureFlashlight` la repose si le
  chargement de l'avatar remplace la tête ; attribut du Player `Lampe` = état réel, sur lequel
  `FlashlightController` se recale) ; `NoiseService` mesure le bruit de
  chaque joueur (attributs `NiveauBruit` et `Bruit` du personnage). Client :
  `MovementController` (course, endurance, accroupi), `FlashlightController`,
  `HudController`, `AmbianceController` (néons qui clignotent, par `src/client/Lampes.luau`).
- Moui : `src/server/Moui/Brain.luau` (machine à états pure, sans require, testée par
  `dev/tests/brain.test.luau`), `MouiService` (PNJ Humanoid : modèle soudé à une
  HumanoidRootPart invisible, sens, déplacements, capture sur l'épaule : le joueur
  emporté est soudé à Moui (Weld « PriseDeMoui », sans masse, PlatformStand), jamais ancré
  et déplacé par CFrame (saccades chez les clients, chemins bloqués) ; modèle
  `workspace.MouiBarley`, étiquette « Moui », attributs `Etat` et `Cible`), `CageService`
  (cages, invite « Libérer » étiquetée `PorteCage`, défaite et nouvelle partie ; le
  prisonnier est ancré dans la cage `Config.Cage.Hold` s avant d'être rendu à son client,
  sinon le client renvoie son ancienne position et le prisonnier reste dehors ; un gardien
  (`Config.Cage.Guard*`) remet dans sa cage un prisonnier qui en est sorti ; point de
  dépôt = attachement `Depot` du socle, posé par `Builder:cage`, que `map.test.luau` vérifie
  accessible avec le rayon de chemin de Moui). `CageService.Reserve(joueur, départ, distance)`
  prend la cage la plus proche à pied (`MouiService.Walk`, `Config.Moui.CarryDetour`) ; après une
  évasion, `MouiService.Spare(joueur, s)` empêche de le reprendre aussitôt. Trajet trop long
  (`CarryMargin`, `CarryTimeout`) : Moui enferme le joueur directement.
  Déplacements de Moui : `src/server/Moui/NavGrid.luau` (pur, sans require), une grille
  construite d'après les vraies pièces de `workspace.Internat` (son centre reste à
  `Config.Moui.NavRadius` des murs et meubles ; options `floor` et `voids` pour un étage
  et ses trémies), et `src/server/Moui/NavMap.luau` (pur : une grille par étage reliée par
  les escaliers, `NavMap.build(NavGrid, pièces, MapService.GetNavigation() + réglages)`,
  `findPath`, `field`, `followField`, `straight`, `reach`, `lineFree`, `stairAt`, `distance` = longueur
  à pied, `near` = endroits atteignables autour, `ground` = pièces de sol). Ligne droite si elle
  est libre (sur un escalier : seulement le long de son axe), sinon A* (cartes des
  distances précalculées pour les dépôts des cages et la ronde). Une deuxième grille plus fine
  (`Config.Moui.NavTight`) ne sert que dans les endroits étroits (derniers studs vers un joueur entre
  deux meubles). Suivi image par image par `src/server/Moui/Marche.luau` (pur : `follow`, `step` →
  direction pour `Humanoid:Move`, `blocked`, `lost`, `ahead`) : JAMAIS `Humanoid:MoveTo`, qui s'arrête
  à 1 stud du point (il restait planté à chaque virage). Moui (groupe de collision « Moui ») ne
  touche que le groupe « Sol » (`NavMap.ground`). Distances de `Brain` : toujours à pied
  (`brain.walk`, `brain.around`), jamais à vol d'oiseau. Si `[MouiService] Moui bloqué en (…)`
  apparaît dans la console du serveur (F9), c'est un cas que les tests ne voient pas. Plus de
  PathfindingService (ses chemins frôlaient les murs). Tests : `nav.test.luau` (marche simulée avec
  élan, vraie distance aux pièces, aucun recoin hors d'atteinte, un sol partout),
  `captures.test.luau` (chaque trajet vers une cage), `poursuite.test.luau` (poursuites). Les positions données à Moui sont au sol de leur étage
  (`MapService.FloorAt`). Attribut
  `Etat` du Player : nil, « Emporte », « Prisonnier », « Sorti » ou « Attente » (au
  parloir). RemoteEvents de
  `ReplicatedStorage.Remotes` : `LampeTorche`, `Accroupi` (attribut `Accroupi` du
  personnage), `Partie` (« Defaite », « Recommence », « Libere »). Client :
  `MouiAnimationController` (os animés par `Shared/MouiPose.luau`, pur, testé par
  `dev/tests/mouipose.test.luau` ; Bone.Transform n'est pas répliqué) et
  `DangerController` (vignette, « COURS ! », événements de la partie, via
  `MessageController`).
- Cachettes : `HideService` (invite « Se cacher » étiquetée `EntreeCachette`, attribut
  `Occupe` ; caché, le personnage est ancré dans le meuble et invisible ; attributs du Player
  `Cache`, `VueCachette`, `Souffle`, `Respiration` ; RemoteEvent `Remotes.Cachette` :
  « Sortir », « Souffle » + booléen ; souffle calculé par `Shared/Breath.luau`, pur, testé
  par `dev/tests/breath.test.luau`). Moui ouvre une cachette s'il a vu le joueur y entrer
  ou s'il y entend respirer (`MouiService.checkHiding`). Client : `HideController` (caméra,
  caches noirs ; la jauge de souffle est dans le HUD).
- Objectifs : `ObjectiveService` (clé étiquetée `Cle`, sac de provisions sur la caisse
  `Nourriture`, cadenas de la `Sortie` (invite étiquetée `Cadenas`), perron « Dehors »,
  attributs du Player `Cle` / `Nourriture`, Etat « Sorti » ; attributs de workspace
  `NourritureVolee`, `CleTrouvee`, `SortieOuverte`, `NourritureSortie`). Fin de partie :
  `CageService.SetResult` (victoire si la nourriture est sortie), `CageService.CheckEnd`.
  Client : `ObjectiveController` (liste des objectifs, objets portés).
- Salle d'attente (le parloir, `Config.Attente`, `Actif = false` = sans parloir) :
  - Logique pure `Shared/Lobby.luau` (`Lobby.new(config)`, `update(maintenant, prêts)` →
    « Attente », « Depart » ou « Partie » ; testée par `dev/tests/lobby.test.luau`).
  - Carte : `Plan.Parloir` (`Hall` = la grande salle, `Portes` = les 4 alcôves de groupe :
    `Front`, `Back`, `Width`, `Centers` ; `Plan.porteRect(n)`) et `Plan.buildLobby(Builder,
    root)`, construits par `MapService` dans `workspace.Parloir` (loin de l'internat, hors de la
    navigation de Moui) ; par alcôve : `Builder:porteSign` (enseigne, panneau étiqueté
    `PorteEnseigne`, SurfaceGui « Ecriteau », lignes « Nom » et « Etat »), `Builder:porteZone`
    (zone invisible `Zone<n>` du groupe « Portes », étiquette `PorteZone`), registre et ardoises
    avec l'attribut `Porte` ; `Builder:pillar`.
    `Builder:registry` (pupitre, livre étiqueté `Registre`, lampe), `Builder:doubleDoor`,
    `Builder:creditsPlaque` (plaque des crédits, texte `Plan.Parloir.Credits` : tout modèle
    CC-BY ajouté au jeu doit y être cité, `map.test.luau` vérifie les auteurs).
    `map.test.luau` vérifie la salle (fermée, apparitions libres, chaque registre, ardoise et
    alcôve accessible).
  - Groupes : logique pure `Shared/Groupes.luau` (`new(portes, places)`, `join`, `leave`,
    `members`, `setOpen`, `clear`, `label` = texte de l'enseigne, `journey` = données de
    téléportation vérifiées, `arrived`), testée par `dev/tests/groupes.test.luau`.
  - Serveur : `LobbyService` (apparitions du parloir ou de l'internat par
    `PlayerService.SetSpawnRule` ; `PlayerService.Spawn`). Entrer dans une zone `PorteZone`
    = rejoindre son groupe (`Config.Attente.Places` au plus, sinon reconduit dans la salle),
    attribut du Player `Porte` ; un `Lobby` par porte ; invites « Signer » (`RegistreInvite`)
    et « Voter » (`ChoixInvite`) avec l'attribut `Porte` ; attribut du Player `Pret` ;
    attributs des zones `Etat` (Attente, Depart, Voyage, Partie, Occupe, Arrivee), `Depart`,
    `AttenteFin` (heure du serveur), `Nuit` ; attribut de workspace `Phase` = « Partie »
    seulement pendant une partie dans l'internat de CE serveur. Départ : en ligne,
    `TeleportService:ReserveServer` + `TeleportAsync` (TeleportData `{Porte, Nuit, Joueurs}`,
    nouvel essai sur `TeleportInitFailed`, `Config.Attente.Essais`) ; dans Studio ou sur le
    serveur d'un groupe (`game.PrivateServerId ~= ""` et `PrivateServerOwnerId == 0`,
    attribut de workspace `Equipe`), partie sur place avec les seuls joueurs du groupe.
    Serveur d'un groupe : `GetJoinData()`, première partie quand tout le groupe est là
    (`Config.Attente.Arrivee`) ; portemanteau = invite `RetourInvite` (retour à un serveur
    public). Tolérance d'alcôve (`Config.Attente.Marge`, `Sortie` ; `Groupes.inside`,
    `Groupes.stays`) ; serveur d'un groupe : tout le monde est dans le groupe (`joinTeam`), un
    joueur du voyage qui arrive pendant la partie y entre (`lateJoin`, `Groupes.expected`) ;
    téléportation ratée : `departed` garde le serveur réservé du groupe, signer le registre de
    sa porte l'y renvoie (`Config.Attente.Rejoindre`). RemoteEvent `Remotes.Parloir` (« Note » +
    texte). En fin de partie, `CageService`
    appelle `CageService.SetReturn` (retour au parloir des joueurs de la partie).
    `MouiService.begin` attend la phase « Partie » ; les joueurs « Attente » ne comptent ni
    pour Moui ni pour la défaite. La téléportation ne marche qu'en ligne (pas dans Studio).
  - Client : `Ui/LobbyView.luau` (vue pure : `setPlace`, `setRows` (portes ou joueurs),
    `setNight`, `setFooter` « choix », « attente », « depart », « voyage », « occupe »,
    « arrivee », « encours », `setBlack(vue, opacité, texte)` ; scènes `pc_parloir`,
    `pc_parloir_portes`, `pc_parloir_voyage` de `ui.test.luau`) et `LobbyController` (portes ou
    registre du groupe, invites de sa seule alcôve, compte à rebours, fondu au noir du départ
    et du voyage, notes) ; équipe, objectifs et HUD cachés au parloir.
- Réveils mécaniques (distraction, `Config.Reveil`) :
  - Modèle pur `Shared/Reveil.luau` (`Reveil.build({Scale, Anchored, Name})` : boîte
    invisible « Corps », seule pièce qui touche, le reste soudé et sans masse ;
    `restOn`, `velocity`, `flight`, `shake`), testé par `dev/tests/reveil.test.luau`
    (portée du lancer, modèle). `map.test.luau` vérifie chaque PlaceReveil (sur un meuble,
    dans une pièce, rien ne le traverse, accessible au joueur).
  - Serveur : `ReveilService` (réveils posés dans `workspace.Reveils`, invite « Prendre »
    étiquetée `ReveilInvite` ; attribut du Player `ReveilEnMain` ; modèle « ReveilEnMain »
    soudé à la main droite ; RemoteEvent `Remotes.Reveil` « Lancer » + direction ; attribut
    du modèle `Reveil` = Pose, Vol, Sonne, Casse ; la sonnerie appelle `NoiseService.Emit` ;
    Moui proche l'écrase ; lâché quand on est emporté ; `Reset` à chaque partie).
  - Client : `ReveilController` (copie tenue devant la caméra, clic / R2 par CAS,
    `CanThrow()` / `Throw()` pour le bouton LANCER de `TouchController`, invites, réveils
    qui sonnent qui tremblent). `TouchView.Rings` : anneau de chaque bouton tactile.
  - Sons `ReveilSonnerie` (boucle), `ReveilLance`, `ReveilChoc`, `ReveilEcrase` :
    `python3 tools/gen_sons.py --jeu` (sans Lune).
- Sols bruyants (`Config.Sol`) : `SolService` vérifie 10 fois par seconde les pieds de chaque
  joueur libre sur les zones SolBruyant (marge `Config.Sol.Marge`) ; selon l'allure
  (`Shared/Noise`), son 3D sur la zone et `NoiseService.Emit` ; Moui fait aussi grincer (son
  seul). `map.test.luau` vérifie chaque zone (bon sol, une seule pièce, en plein passage, loin
  des apparitions et des trémies).
- Sons du jeu (`Config.Sons`) : `MouiSonController` (pas calés sur
  `MouiAnimationController.Gait()`, respiration en boucle selon l'attribut `Etat` de Moui,
  grognement, cri ; muet pendant la cinématique), `DangerController` (son 2D « Coeur »,
  vignette rouge calée sur les battements), `AmbianceController` (boucle 2D
  « AmbianceInternat »), `CageService` (`doorSound` : CageOuvre, CageFerme).
- Sous-sol (niveau 4 de `Plan.Levels`, Y = -13, `Above = 1`) : les niveaux ne sont plus
  rangés par hauteur, `Plan.levelAt` et `NavMap.levelOf` prennent le sol le plus haut sous y.
  Escalier « EscalierCave » (From = 4, To = 1, trémie dans la cuisine).
- Piles (`Config.Lampe`) : `PileService` (attribut du Player `Pile`, se vide quand la lampe est
  allumée ; paquets dans `workspace.Piles` sur les places `PlacePile` de `Plan.Piles`, invite
  étiquetée `PilesInvite` ; un paquet ramassé va dans l'inventaire : attribut `Piles`, au plus
  `Reserve` ; RemoteEvent `Remotes.Inventaire` « Piles » : changement en `Change` s, attribut
  `ChangePiles`, lampe éteinte pendant ce temps) ; `PlayerService` refuse d'allumer une lampe
  vide ; `FlashlightController` (grésillement local, `Charge()`), `HudView.setBattery`.
- Inventaire : `Shared/Objets.luau` (pur : `Objets.build(kind, cf?, icon?)` = modèles Piles,
  Conserves, Pain, Sac, Cle, partagés par la carte et les icônes ; `Objets.Kinds`) ;
  `ObjectiveService` écrit l'attribut du Player `Sac` (objets portés) ; `Ui/InventoryView`
  (cases en ViewportFrame) et `InventoryController` (R / croix haut / bouton PILES de
  `TouchController` : `CanChange()`, `Change()` ; réveil tenu = case « EN MAIN »).
- Portes battantes (`Config.Porte`) : `Builder:hangDoors(prefer)` pose, après les meubles, un
  battant ouvert sur chaque passage ordinaire (modèle « Porte » du dossier Portes, attributs
  `Charniere`, `Angle`, `Libre`, CFrame fermée `Ferme` sur chaque pièce ; ouvert = rien ne
  touche) ; `DoorService` (invite `PorteInvite`, attributs `Fermee`, `Cassee`, `Coups` ;
  `Blocking(position, vers)` = porte fermée que le segment traverse, `Hit`, `Break`, `Reset`) ;
  `MouiService` cogne puis défonce (attribut `Defonce` de Moui).
- Courant (`Config.Courant`) : `PowerService` (attribut `Courant` de workspace, coupures
  quand Moui est calme) ; `AmbianceController` éteint les lampes (`Lampes.power`).
  Groupe électrogène (`Config.Generateur`) : `Builder:generator` au sous-sol (modèle étiqueté
  `Generateur`, sous-modèle « Moteur » qui vibre, `Lanceur`, `Poignee`, `Voyant` ; attributs
  `Marche`, `Operateur`, `Rates`) ; QTE pur `Shared/Qte.luau` (`new`, `step`, `press`, testé
  par `dev/tests/qte.test.luau`) ; `PowerService` (invite `GenerateurInvite` « Démarrer »,
  RemoteEvent `Remotes.Generateur` : « Ouvrir »/« Fermer » vers le client, « Tirer »/« Lacher »
  vers le serveur qui vérifie rythme, distance et état ; raté = `NoiseService.Emit`) ;
  `Ui/QteView` et `GeneratorController` (jauge, tirage E / X / R2 / toucher, vibration,
  pétarade, sons Generateur*). Difficulté : clé `Qte` (largeur de la zone verte).
- Provisions (`Config.Objectifs.Provisions` = 3) : le sac de la chambre froide plus des
  modèles « Conserves » / « Pain » (dossier `workspace.Provisions`) posés à chaque partie sur
  des places `PlaceProvision` (`Plan.Provisions`) ; attribut du Player `Nourriture` = nombre
  porté ; attributs de workspace `Provisions`, `ProvisionsTrouvees`, `ProvisionsSorties` ;
  victoire si toutes sont sorties.
- Colère de Moui (`Config.Colere`) : niveau 1 à 3 selon le temps depuis son réveil
  (attribut `Colere` de Moui) ; multiplie sa vitesse, sa vue et son ouïe (`MouiService`).
  Client : `MenaceController` (alertes de colère).
- Bouts de verre (`Config.Verre`, plus de pièges à grelots) : places `PlaceVerre`
  (`Plan.Verres`, `Builder:glassSpot`) ; `VerreService` pose à chaque partie des bandes
  d'éclats (`Shared/Eclats.luau`, pur, testé par `dev/tests/verre.test.luau`) dans
  `workspace.Verres`, chacune avec une zone SolBruyant de Type « Verre » (`SolService`, bruit
  `Config.Sol.Verre`) ; difficulté : clé `Verres`.
- Pages de l'internat (`Config.Pages`, textes `Shared/Pages.luau`, pur) : `Builder:page(cf, y, n)`
  (modèle « Page<n> » du dossier Pages, étiquette `Page`, attribut `Numero`, feuille « Feuille »
  qui luit) posée dans `Plan.furnish` ; `Builder:pageBoard` au parloir (liège étiqueté
  `CarnetPages`). `NoteService` (invites `PageInvite` « Lire » et `CarnetInvite` « Relire »,
  attribut du Player `Pages` = « 1,4,7 », DataStore `Config.Pages.Magasin` fusionné par
  UpdateAsync, RemoteEvent `Remotes.Pages` : « Lire », n, nouvelle ; « Carnet »). Client :
  `Ui/NoteView.luau` (vue pure, maquette Figma « PC — lecture d'une page de l'internat ») et
  `NoteController` (Q / R pour feuilleter, E pour fermer, pages trouvées éteintes).
  `map.test.luau` vérifie chaque page (posée à plat sur un meuble ou le sol, rien ne la
  traverse, accessible) et le tableau du parloir ; `ui.test.luau` exporte `pc_page`, `mobile_page`.
- Orage (`Config.Orage`) : `OrageService` (attribut de workspace `Eclair` = « heure;délai;force »,
  `NoiseService.Mask(facteur, durée)` pendant le tonnerre, nuages `Terrain.Clouds`) ;
  `OrageController` (flashs sur `Lighting.Ambient`, la brume, les nuages et les SurfaceLight
  des fenêtres étiquetées `VitreDehors`, Highlight local sur Moui s'il est visible, sons `Tonnerre` /
  `TonnerreLoin`, boucle `Pluie` ; éclair en néon `Shared/Foudre.luau` (pur, testé par
  `dev/tests/foudre.test.luau`) derrière la fenêtre la plus proche, dans l'axe du regard ;
  pluie en ParticleEmitter devant les fenêtres proches, image `Assets.Images.Goutte`). Ciel :
  Sky « Ciel » de Lighting (sans étoiles ni lune).
- Fenêtres, façade et dehors : `Builder:window(cf)` perce le mur (`Builder:pierce(lo, hi,
  axe)` découpe les pièces Mur, Soubassement, Revetement… des groupes Structure et Facade
  autour de l'ouverture ; `Builder.Window` = taille de l'ouverture) ; `Builder:facade(rect, y0,
  y1, opts)` (groupe « Facade » : brique, socle, bandeaux, acrotère, corniche) construite par
  `Plan.build` avant les fenêtres (portes qui donnent dehors percées), `Builder:roofDeck`,
  `Builder:chimney`, `Builder:roof(..., skin)` (ardoises, pignons de brique) ; `Plan.Terrain`,
  `Plan.Facade`, `Plan.Cheminees`. Dehors : `src/server/Map/Exterieur.luau` (pur :
  `Exterieur.build(Builder, Plan, root, parloir)` = terrain, allée, réverbères, enceinte,
  portail, arbres morts, cimetière, balançoire, toit du parloir) construit par `MapService`
  dans `workspace.Exterieur`. `map.test.luau` vérifie les fenêtres (murs extérieurs, ouverture
  percée, vitre qui bloque), la façade et le dehors (rien dans les bâtiments, contre les
  façades ni sur le perron).
- Aperçu Blender d'un coin de la carte : `lune run dev/apercu/scene.luau sortie.json preset`
  (generateur, verre, fenetre, parloir, salon = le parloir de l'intérieur avec son habillage ;
  `piece <Pièce> [fill]` : 3 vues d'une pièce ;
  `decor <Pièce> <NomDePièce> [dist]` : gros plan ; caméras avec lampe torche, appoint, flash
  d'éclair) puis `python3 tools/apercu_scene.py --json sortie.json --out dossier [--only a,b]
  [--clair]` (`--clair` : éclairage d'atelier pour juger les formes ; ~35 s à 2 min par image ;
  les Decal sont dessinés).
- Habillage (décor sans collision) : `src/server/Map/Habillage.luau` (pur :
  `Habillage.build(Builder, Plan, root, images?, rooms?)`, thèmes par pièce
  `Habillage.Themes`, réglages `Habillage.Settings`) construit par `MapService` après la
  carte, dans `Internat.Decor/<Pièce>` (et `Parloir.Decor/Parloir` avec `rooms` = le
  parloir) : cadres, crucifix, affiches, dessins, patères, appliques, étagères, taches,
  fissures, toiles, corniche, papiers, horloges murales, ampoules pendues, objets au sol
  (chaussures, valises, cubes, peluches `Builder:teddy`, poupées, bouteilles, seaux, bougies
  allumées avec une PointLight, crânes), conduites sous le plafond (`Tuyaux`), long tapis
  des couloirs (`Tapis`), panneaux de liège, sonneries d'école, plaques émaillées au nom de
  la pièce sur le linteau de chaque porte des couloirs (SurfaceGui « Nom »), poussière
  (ParticleEmitter). Index spatial des
  boîtes de toute la carte : rien ne se pose dans un mur, un meuble ou une place du jeu
  (`map.test.luau` le vérifie). Images : `python3 tools/gen_decals.py [--seulement a,b]
  [--planche fichier.png]` → `assets/decals/*.png` (envoyées par `upload_assets.py`, type
  Image) ; les tableaux (Portrait1 à 4, Internat, Mer) viennent de
  `python3 tools/gen_tableaux.py [--seulement a,b] [--brouillon] [--peinture] [--brut dossier]
  [--planche fichier.png]` (Blender + OpenCV : tête scannée LeePerrySmith CC-BY, voir
  `assets/source/leeperrysmith/README.md`, coiffée, habillée et éclairée, ou un paysage
  construit dans Blender, puis peint : Kuwahara, coups de pinceau le long des formes,
  vernis, toile, craquelures ; rendus gardés dans `~/.cache/moui-tableaux`, `--peinture` les
  réutilise ; ~5 min par portrait) ; une clé « Portrait… » de `Tableaux` prend un cadre en
  hauteur ; `Builder.decal(part, clé, face, props?)` pose un Decal d'après `Builder.Images`
  (= `Assets.Images`, réglé par `MapService`) et l'attribut `Image`. Face d'un Decal : sur
  Back, l'image a sa droite vers +X local et son haut vers +Y.
- Modèles 3D du décor (143 ; textures couleur, relief, rugosité, métal). Trois fabriques, même
  sortie : `assets/models/decor/<Clé>.fbx` + fiche `<Clé>.json` (taille en studs, centre, textures,
  triangles, crédit) et `assets/textures/decor/<Clé>_1_*.jpg` ; devant vers -Z, sol à Y = 0.
  - `tools/gen_meubles.py` et `tools/gen_objets.py` : meubles et objets faits par script dans
    l'atelier `tools/atelier.py` (boîtes biseautées, tournage, tubes, tissus simulés, matières
    `KINDS` d'après Poly Haven, usure et crasse, tout cuit en une image).
  - `tools/gen_decor_models.py` : modèles libres de Poly Haven (`tools/polyhaven.py`, CC0, MD5
    vérifiée) et de Khronos (commit figé). Options : `taille`, `tris`, `teinte`, `releve`, `rugueux`,
    `jette` (matières supprimées, verres opaques par défaut).
  - Options communes : `--only Clé...`, `--apercu dossier`. Plusieurs à la fois :
    `tools/lot.sh dossier gen_objets.py Clé...` (4 cœurs, ~20 s à 1 min par modèle).
  - Triangles : `BUDGETS` de `tools/atelier.py` (9 000 au plus, moins pour ce qui se répète) ;
    `python3 tools/alleger.py` applique un budget changé sans recuire les textures.
  - `upload_assets.py` envoie FBX et textures, et écrit `src/server/Map/Modeles.luau` (taille,
    centre) et `assets/Surfaces.model.json` (une SurfaceAppearance par modèle, dans
    `ServerStorage.Surfaces` : un script ne peut pas en remplir une, seulement la cloner). Une clé
    de modèle ne doit porter le nom d'aucun son ni image (l'outil le refuse).
  - En jeu : `ModelService` charge les modèles (8 à la fois), les remet à leur taille
    (`Shared/Pose3D.luau`, pur, testé par `dev/tests/pose3d.test.luau`) et les habille.
    `Builder:meshSpot(modèle, clé, cf, cacher, taille?, teinte?)` marque une ébauche en pavés
    (étiquette `ModeleDecor`, pièce invisible « Pose » : attributs `Modele`, `Taille` (0 sur un axe
    = d'origine) ou `Echelle` (un nombre), `Teinte`, `Piece` (nom donné aux pièces du modèle)) ;
    `Builder:modules` répète un modèle sur une longueur ; `Builder:object(clé, cf, taille, couleur,
    solide?, échelle?)` pose un objet d'un seul modèle ; `Builder.keep(pièces)` (attribut `Garder`)
    laisse visible une partie de l'ébauche (flamme, vitre, balancier). `DecorService` pose le modèle
    sans collision, 6 par image, et rend l'ébauche invisible (ses collisions restent) ; ses pièces
    devenues inutiles sont retirées (`Map/Ebauche.luau` : une pièce qu'un script cherche par son nom
    doit figurer dans `Ebauche.Names`) ; sans modèle, l'ébauche reste.
  - Nouveau modèle : une recette dans une fabrique, `Builder:object` ou `meshSpot`,
    `upload_assets.py`, crédits ; `map.test.luau` vérifie clés et ids. Aperçu en place :
    `lune run dev/apercu/scene.luau sortie.json meuble <Nom> [distance] [n]` puis
    `tools/apercu_scene.py`.
- MCP for Blender (https://github.com/ahujasid/mcp-for-blender, demandé par le créateur) :
  `python3 tools/blender_mcp.py <commande> ['{json}']`. C'est un serveur MCP + une extension
  Blender, pas une skill ; l'extension refuse d'ouvrir son serveur sans fenêtre, alors l'outil
  charge son `addon.py` (commit et SHA256 figés, gardé hors du dépôt : licence GPL-3.0) dans
  bpy et appelle ses commandes directement. Télémétrie coupée, seul Poly Haven allumé
  (`search_polyhaven_assets`, `download_polyhaven_asset` ; modèles CC0) ; les services payants
  ou à clé (Meshy, Tripo, Hyper3D, Hunyuan3D, Premium) restent éteints. Dans
  `gen_decor_models.py`, une source « polyhaven:<nom> » passe par lui. Hôtes autorisés dans
  l'environnement « Jeux Roblox » : api.polyhaven.com, dl.polyhaven.org (et api.poly.pizza,
  download.blender.org, pas encore utilisés).
- UniRig (https://github.com/VAST-AI-Research/UniRig, licence MIT, demandé par le créateur) :
  devine les os d'un modèle 3D et les poids de la peau.
  `python3 tools/squelette_auto.py modele.fbx modele_os.fbx` (4 à 5 min ; première fois :
  installation de 6 Go de poids et compilation, une dizaine de minutes, à refaire dans chaque
  nouveau conteneur ; la lancer en arrière-plan). Officiellement une carte NVIDIA de 8 Go est
  nécessaire (la GTX 1650 du créateur en a 4) : ici tout passe par le processeur, sans sa
  machine, avec 6 Go de mémoire. Vérifié sur la girafe des auteurs et sur `Fillette.fbx`
  (squelette juste ; tête et buste se plient bien, mais une robe ample touchée par les bras
  s'étire si on les lève : poids à reprendre à la main). Os nommés `bone_0`... : toujours
  regarder le modèle plié en image avant de l'utiliser. Moui a son propre squelette (`tools/moui_corps.py`). Hôtes
  autorisés dans « Jeux Roblox » : huggingface.co, us.aws.cdn.hf.co, download.pytorch.org.
- Plugin Claude Code « LihFolk » (https://github.com/lihfolk-cy/v2-vault, demandé par le
  créateur) : base de notes Roblox, skills `lihfolk:*` et contrôle automatique de chaque fichier
  Luau écrit. Installé par le script de l'environnement cloud « Jeux Roblox », figé sur le commit
  43ba05d (relu ; relire avant de changer de version). Recherche :
  `python3 "<plugin>/LihFolk Vault V2/_tools/vault.py" "<question en anglais>"` (`--api
  Classe.Membre` : à jour ou déprécié), `<plugin>` =
  `~/.claude/plugins/cache/lihfolk/lihfolk/2.5.0` ; tout le code :
  `sh <plugin>/hooks/scripts/lihfolk-check.sh --scan src`. C'est une aide : CONCEPTION.md et ce
  fichier passent avant, ses chiffres importants se vérifient dans la doc Roblox
  (raw.githubusercontent.com/Roblox/creator-docs), ses systèmes tout faits (boutique, données) ne
  remplacent pas les nôtres, et ses notes ne se copient pas dans le dépôt. Faux positifs connus :
  `remote-unvalidated-args` sur les RemoteEvent qui comparent `action` à des textes fixes.
- Détails des meubles : `Builder:detail` (pavé sans collision ni requête), `Builder:cylinder`
  (debout), `Builder:ball` ; `Builder.hash(cf, k)` varie un détail d'après la place du meuble
  sans toucher à `Builder:rand` (dont dépendent les autres placements). Après une création, un
  `part.CFrame = ...` absolu doit ajouter `self.base` (étage), contrairement à `*=`.
- Frissons (`Config.Frisson`) : `FrissonService` (téléphone `Builder:telephone` étiqueté
  `Telephone` sur le bureau du surveillant, invite `TelephoneInvite` « Décrocher », RemoteEvent
  `Remotes.Frisson` « Voix » ; porte qui claque : `DoorService.Ahead(position, regard, min, max)`
  et `DoorService.Slam(porte)` ; horloge de la galerie : première horloge étiquetée `Comtoise`
  (`Builder:clock`) de l'internat, « Horloge » + heure du serveur vers tous les clients,
  `NoiseService.Emit` à chaque coup) ; `FrissonController` (voix du téléphone, son de
  l'horloge calé sur l'heure du serveur et balancier « Tige » + « Balancier » ; frissons locaux
  choisis par le metteur en scène pur `Shared/Frissons.luau` (`new`, `ready`, `allowed`,
  `choose`, `done`, `reset` ; testé par `dev/tests/frissons.test.luau`) : chaque frisson a un
  « plan » qui renvoie une fonction `run(done)` ou nil : Silhouette, Lampes
  (`Lampes.list()`, `AmbianceController.Wave(lampes, pas, noir)`), Armoire, Balle, Souffle). Sons
  `Coups`, `Claque`, `Balle`, `HorlogeCoups`, `SouffleNuque` : `gen_sons.py --jeu`.
  La silhouette est le modèle « Fillette » (fantôme de petite fille :
  `python3 tools/gen_fantome.py [--apercu dossier] [--vues face,tete,tournee,tournee_tete,nuit]`,
  Blender + corps MakeHuman CC0 d'un commit figé, voir `assets/source/makehuman/README.md`) : un seul
  maillage à 4 os (Racine > Buste > Cou > Tete), textures `Fillette_*`, fiche
  `assets/models/Fillette.json` (place des os et des yeux). `Shared/Fantome.luau` (pur : `new`,
  `aim`, `step`, `jerk`, `snap`, `pose`, `solve` ; `Rest` et `Eyes` recopiés de la fiche, vérifiés par
  `dev/tests/fantome.test.luau`) calcule la tête qui se tourne vers la caméra ;
  `FrissonController.poseGirl` l'applique aux Bone (`Config.Frisson.Silhouette` : Attente, Vitesse,
  Tourne, Penche). `ModelService` en met une copie dans `ReplicatedStorage.ModelesClient` (table
  `CLIENT`) ; sans modèle ou sans os, la silhouette en formes simples reste.
- Difficulté (`Config.Difficulte`, `Shared/Difficulte.luau` pur, testé par
  `dev/tests/difficulte.test.luau`) : vote au parloir (`LobbyService` : invites `VoterNuit`
  étiquetées `ChoixInvite`, attribut du Player `Vote`, craie « Votes » des ardoises), attribut de
  workspace `Difficulte` posé au lancement ; `MouiService` (vitesse plafonnée par
  `Difficulte.speed`, vue, ouïe, colère), `PileService`, `ReveilService`, `VerreService`,
  `PowerService` lisent le niveau (`Difficulte.level`, `Difficulte.count`) ; Pile et Reveil se
  remettent à zéro quand l'attribut change. Client : `LobbyView.setNight`,
  `MessagesView.setIntroNight`.
- Mode spectateur (`Config.Spectateur`, `Shared/Spectateur.luau` pur, testé par
  `dev/tests/spectateur.test.luau`) : `SpectateController` (Etat Prisonnier ou Sorti, caméra
  Scriptable à Camera + 3, attribut de la caméra `Spectateur` pendant qu'on regarde : le HUD
  cache son point de visée, `FlashlightController` ne vise plus ; CAS `SpectateurBasculer`,
  `SpectateurPrecedent`, `SpectateurSuivant`) et `Ui/SpectateView.luau` (scènes
  `pc_spectateur`, `pc_spectateur_soi`, `mobile_spectateur` de `ui.test.luau`).
- Badges (`Config.Badges`, ids collés à la main après création sur create.roblox.com ; 0 = pas
  donné ; jamais créés par l'API Open Cloud, qui peut dépenser des Robux) : `BadgesService`
  (`CageService.OnRelease(fn(sauveteur, prisonnier))`, `CageService.OnEnd(fn(résultat,
  joueurs))`, DataStore `Config.Badges.Magasin` pour les libérations, RemoteEvent
  `Remotes.Badges` « Badge » + nom → note de `MessageController`). Icônes :
  `python3 tools/gen_badges.py [--seulement a,b] [--brouillon]` (Blender : médailles de
  bronze, émail, lettres Cinzel, crâne ScatteringSkull CC0) → `assets/badges/*.png` (512 px,
  à mettre à la main sur create.roblox.com) ; `dev/tests/badges.test.luau`.
- Boutique « l'économat » (`Config.Boutique`, produits de développeur en Robux) :
  - Logique pure `Shared/Boutique.luau` (`normalize`, `match` des produits par leur nom,
    `encode`/`decode` « Cle=n,Cle=n », `usable(config, clé, contexte)` → vrai ou raison,
    `clean`, `give`, `take`, `receipt` (reçu compté une fois), `invited`, `referred`), testée
    par `dev/tests/boutique.test.luau` (avec un chemin : exporte les articles en JSON).
  - Serveur : `ShopService` (seul `MarketplaceService.ProcessReceipt` du jeu ; DataStore
    `Config.Boutique.Magasin` par UpdateAsync ; produits lus par `GetDeveloperProductsAsync` et
    reconnus par leur nom, sans id à coller ; attributs du Player `Stock`, `BoutiqueUtilises`,
    de workspace `Boutique` (prix en vente), `BoutiqueEquipe` ; RemoteEvent `Remotes.Boutique` :
    « Acheter »/« Utiliser » + clé, « Ouvrir » ; « Note » + texte vers le client ; parrainage
    par `GetJoinData().ReferredByPlayerId`). Effets : `CageService.Escape(joueur)`,
    `CageService.ReleaseAll()` (libérations sans sauveteur : pas de rappel `OnRelease`),
    `MouiService.Daze(s)`, `PileService.Refill(joueur)`, `ReveilService.Give(joueur)`.
  - Seconde chance : `CageService.SetReprieve(fn(joueurs) → secondes?)`, `InReprieve()`,
    `ExtendReprieve(s)` (plafonnée), `PrisonerCount()` ; attribut de workspace `Sursis`
    (heure de fin) ; Moui reste figé tant que `CageService.IsDefeated()`.
  - Client : `Ui/ShopView.luau` (vue pure : bouton « ÉCONOMAT », fenêtre « Comptoir », carte
    « SecondeChance » ; scènes `pc_boutique`, `pc_parloir_economat`, `pc_boutique_cage`,
    `pc_seconde_chance`, `mobile_boutique`, `mobile_seconde_chance` de `ui.test.luau`) et
    `ShopController` (B / SELECT, CAS `SecondeChance1/2`, `SocialService:PromptGameInvite`,
    `AvatarEditorService:PromptSetFavorite` ; pouce et favori seulement demandés, jamais
    récompensés).
  - Produits : `python3 tools/create_products.py [--liste] [--maj]` (API Open Cloud
    developer-products ; la clé doit avoir les droits « developer-product » lecture et écriture,
    sinon il explique comment les créer à la main) ; icônes `python3 tools/gen_boutique.py
    [--seulement a,b] [--brouillon]` (Blender, ~5 min) → `assets/boutique/*.png` (512 px).
  - `Objets.build` : un modèle par fourniture (`Objets.Shop`), montré quand le produit n'a pas
    d'icône ; sinon la ligne montre l'icône du produit (`IconImageAssetId`, attribut de workspace
    `BoutiqueIcones` « Cle=id », écrit avec `string.format("%d")`).
  - Rayons : `Config.Boutique.Rayons` (onglets, au plus 3 articles chacun = `ShopView.PerShelf`),
    champ `Rayon` de chaque article, `Boutique.shelf(config, rayon)` ; `ShopView.setShelves`, CAS
    `BoutiqueRayonPrecedent` / `BoutiqueRayonSuivant` (Q / R, LB / RB) pendant que la fenêtre est
    ouverte.
  - Effets à durée (`Config.Boutique.Effets`, en s) : attributs du Player `Feutre` (chaussons :
    `NoiseService.Quiet(joueur)`, rayon × `Feutre` dans `NoiseService` et `SolService`), `Sels`
    (heure de fin : `MovementController` garde l'endurance pleine), `Medaille` (booléen :
    `MouiService.SetGuard(fn(joueur) → vrai)` empêche la capture, `ShopService` étourdit Moui
    `MedailleEtourdi` s) ; attribut de workspace `Plan` (heure de fin) et « Plan » + fin + modèles
    vers chaque client (`ObjectiveService.Targets()` = clé, provisions pas encore prises, sortie
    fermée ; Highlight « PlanInternat » du client) ; fusible : `PowerService.Restore(true)`.
    `ShopView.setEffects` (pastilles en haut à gauche). `Boutique.usable` lit `Actifs`, `Courant`
    et `Objectifs` du contexte. Scènes `pc_boutique_discretion`, `pc_effets` de `ui.test.luau`.
- Icône et miniatures de la page du jeu : `python3 tools/gen_promo.py [--seulement icone|miniature]
  [--brouillon] [--finition] [--brut dossier]` (Blender Cycles : couloir construit pour l'image,
  vrai Moui posé par `apercu_moui.poser` d'après les poses de `mouipose.test.luau` retouchées
  dans `pose_for`, cordon du sifflet refait par `whistle_cord`, images de `assets/decals/` ; puis
  finition numpy/OpenCV/Pillow et titre en Cinzel, accroche en Special Elite) → `assets/promo/Icone.png`, `Icone_sans_titre.png` (512 px),
  `Miniature_fr.png`, `_en`, `_es`, `_pt` (1920 × 1080, accroche traduite : `TAGLINES`), à mettre à
  la main sur create.roblox.com
  (rendus bruts gardés dans `~/.cache/moui-promo`, `--finition` refait seulement l'affiche ;
  ~25 min en tout sur 4 cœurs).
- `Shared/Son.luau` : `Son.play(clé, parent, volume, distance?, hauteur?)` joue un son
  d'`Assets.Sons` une fois (3D sur une pièce, 2D dans SoundService).
- Moui : `python3 tools/gen_moui.py [--apercu dossier] [--vues face,tq,dos,tete] [--haut]` (Blender,
  ~8 min ; modules `moui_corps`, `moui_peau`, `moui_tenue`, `moui_yeux` ; `MOUI_FILS=n` limite les
  cœurs) → `assets/models/MouiBarley.fbx` + fiche `.json` (os, yeux, surfaces), textures
  `assets/textures/moui/` ; quatre morceaux (Visage, Corps, Pantalon, Attirail), un habillage
  `MouiBarley_<Morceau>` chacun dans `Surfaces.model.json` (`ModelService.dress`). ENSUITE toujours
  `python3 tools/gen_marche.py` : il écrit `Shared/MouiSquelette.luau` (repos, parents, yeux,
  balancements 100STYLE). Images d'une pose : `tools/apercu_moui.py` (`charger`, `poser`).
  `Shared/MouiPose.luau` (pur) : `compute(params)` (phase, walk, run, reach, look, sniff, wind, roar,
  carry, bash, blow), `solve(pose)` (position et rotation de chaque os dans le repère de Moui),
  `frameOf(pose, os)` (un seul os, plus rapide), `point` ; cinématique inverse : `armTo`, `legTo`,
  `grasp` (paume sur un point), `eyeTo` (regard), `hand` (doigts). `Hip` (pivot des hanches),
  `RootOffset` (pieds → HumanoidRootPart), `Fingertips`, `Eyes`. `MouiAnimationController` lit
  l'attribut `Etat` et joue les gestes ; `MouiService.hoist` hisse la victime. Client : `MouiRig`
  (`src/client/MouiRig.luau` : os d'un modèle, `apply(rig, pose)`), pour le vrai Moui et sa
  copie de la cinématique. (`rig_moui.py`, `gen_moui_from_base.py`, `gen_moui_barley.py` : anciens
  modèles, plus utilisés.)
- Cinématique du réveil (début de chaque partie) : `Shared/Cinematique.luau` (pur :
  `Cinematique.new(MouiPose, Infirmerie)`, `sample(t)` = caméra, corps et pose de Moui,
  matériel, fondu, dans le repère du lit `Cinematique.Origin` = `Plan.Infirmerie`) et
  `Shared/Infirmerie.luau` (pur : matériel médical, `build(parent, origin, cinematic)` puis
  `apply(set, frame)`). Test : `dev/tests/cinematique.test.luau` (caméra hors des murs et
  meubles et rien devant lui, Moui hors du sol, rien ne saute, mains sur le masque et les
  électrodes). Aperçu en images : `lune run dev/apercu/scene.luau x.json cinematique 4.4,13.9`
  puis `python3 tools/apercu_scene.py --json x.json --out dossier --res 480x270 --rayons 8
  --planche` (~4 s par image). `SHOTS` : cadrage et lumière d'appoint de chaque plan ; `BODY`,
  `FEET`, `POSE_KEYS` : bassin, pieds et gestes de Moui. `Cinematique.hides` : portes à cacher.
  Vrais modèles des appareils : `tools/gen_infirmerie.py [--only Clé…] [--apercu dossier]`, posés
  par `Infirmerie.dress(set, get)` (serveur : `MapService.Start` ; client :
  `ModelesClient`) ; sans eux, les pièces simples restent. Si les instants changent :
  `gen_sons.py` (le test le dit) puis envoi du son. Serveur : `MapService` pose le matériel dans son état final
  (`final()`) ; `MouiService.begin` attend un client prêt (RemoteEvent `Remotes.Cinematique`,
  « Pret »), fixe l'attribut `Reveil` de workspace (heure du serveur du départ,
  `Config.Cinematique.Avance` s à l'avance), attend la fin, puis traque le joueur le plus
  proche (`Config.Moui.Traque`). Client : `CinematicController` (copie de Moui et du
  matériel, originaux cachés par LocalTransparencyModifier, caméra Scriptable, bandes,
  maintenir E pour passer, puis `MessageController.Intro()` et l'alarme qui clignote ;
  attribut de la caméra `Cinematique` pendant la lecture).
- Sons (`Assets.Sons`, volumes `Config.Sons`) : `python3 tools/gen_sons.py` (numpy, scipy,
  ffmpeg, lune) synthétise les sons du jeu (`--jeu` : eux seuls, sans Lune ; boucles sans
  couture par `fold` et `loop_bed`) et `assets/sounds/CinematiqueReveil.ogg`
  (bande-son calée sur la chronologie : il lance
  `lune run dev/tests/cinematique.test.luau --sons fichier.json`, qui exporte
  `Cinematique.Moments`, `timeline.beats()`, les pas et la caméra) et
  `AlarmeInfirmerie.ogg` (boucle de 4 s), et écrit les instants utilisés dans
  `CinematiqueReveil.json`. Le test de la cinématique échoue si la chronologie change sans
  régénérer les sons. `--apercu dossier` : WAV, pistes, spectrogramme et volumes de chaque
  son. Fichiers reproductibles (même octets à chaque fois). `upload_assets.py` les envoie
  (type Audio). `CinematicController` joue la bande-son en 2D, calée sur l'horloge, et
  l'alarme en 3D sur la lampe.
- Piège Lune : `CFrame.lookAt` de Lune ne regarde pas dans la même direction que celui de
  Roblox. Dans un module pur testé par Lune, construire l'orientation avec
  `CFrame.fromMatrix` (voir `lookAt` de `Cinematique.luau`).
- Nombre de joueurs : 1 à 4 par partie (`Config.Attente.Places`) ; un grand parloir reçoit
  16 joueurs (4 groupes de 4). Le maximum par serveur (16, réglé) : Creator Hub,
  Configurations, Lieux, Moui Barley, Accès ; ou Studio : Game Settings, Places, Max Players ;
  ou l'API Open Cloud (`PATCH .../places/<id>?updateMask=serverSize`, permission
  « universe.place:write » de la clé, ajoutée).
- Figma (connecteur Figma de la session) : à utiliser pour la conception
  visuelle avant de coder. Maquettes d'UI (HUD, jauges d'endurance et de
  souffle, écrans de salle d'attente, de victoire et de défaite) dans
  Figma Design, plans de la carte de l'internat et schémas (IA de Moui
  Barley, déroulement d'une partie) dans FigJam. Charger d'abord la skill
  Figma correspondante (`figma-use`, `figma-use-figjam`,
  `figma-generate-diagram`, `figma-design-to-code`) avant d'appeler ses
  outils. Si je donne un lien figma.com, s'en servir comme référence pour
  construire l'UI en Luau.
- Modèles 3D : Blender en module Python (`pip install bpy==5.1.0` + `libegl1
  libegl-mesa0 libgl1-mesa-dri`, installés par le script de l'environnement cloud
  « Jeux Roblox »). Ne jamais nommer un script Python d'après un module standard
  (`inspect.py`…) : `import bpy` plante.
- Sketchfab : l'environnement « Jeux Roblox » autorise api.sketchfab.com (clé API
  injectée par le proxy), media.sketchfab.com et sketchfab-prod-media.s3.amazonaws.com.
  La recherche marche sans clé ; le téléchargement répond « Authentication credentials were
  not provided » tant que le secret réseau Sketchfab n'est pas (ré)enregistré dans
  l'environnement (hôte api.sketchfab.com, en-tête Authorization, valeur `Token <clé>`).
  Ne prendre que des modèles CC0 ou CC-BY (jamais NC ni ND), garder l'original dans
  `assets/source/` et créditer l'auteur dans `CREDITS.md`.
- Envoi direct dans Roblox (Open Cloud) : `python3 tools/upload_assets.py [--only Clé]`
  envoie les modèles de `assets/` dans l'inventaire et écrit leurs ids dans
  `src/shared/Assets.luau` ; `python3 tools/publish_place.py` construit le jeu avec Rojo et
  l'envoie en version ENREGISTRÉE (`--publish` = en ligne pour les joueurs : jamais sans
  mon accord). Ids non secrets dans `tools/roblox.json`. La clé API n'est jamais dans le
  dépôt ni dans la conversation : variable d'environnement `ROBLOX_API_KEY` de
  l'environnement « Jeux Roblox » (apis.roblox.com y est autorisé ; le secret réseau
  « Clé API Roblox Open Cloud » n'arrivait pas jusqu'à Roblox), ou `.env` en local.
  Rojo hors Rokit : binaire de la page des versions GitHub de rojo-rbx/rojo (même version
  que `rokit.toml`). En jeu, `ModelService` charge les modèles par leur id
  (`InsertService:LoadAsset`, ils doivent appartenir au créateur du jeu) dans
  `ServerStorage.Models` ; `ModelService.Get(nom)` en donne une copie.
- Rendu : LightingStyle Realistic, étalonnage, halo et flou lointain dans `default.project.json`
  (Lighting).
  - Matériaux scannés (24) : `python3 tools/gen_materiaux.py [--only Nom...] [--planche image.jpg]`
    (Poly Haven CC0 → `assets/textures/materiaux/` et `materiaux.json` : matériau de base, studs
    par carreau, motif, `defaut` = remplace le matériau de base partout). Une pièce en choisit un
    autre par `BasePart.MaterialVariant` (murs et sols : styles de `Builder`). `upload_assets.py`
    écrit les MaterialVariant dans le nœud `MaterialService` de `default.project.json` (généré : ne
    pas le modifier à la main ; leurs textures ne se règlent pas par script, `MaterialPattern` si :
    `MapService` le pose d'après l'attribut `Motif`).
  - Filtre rétro d'écran (à garder : demande du créateur) : `RenduController` (Trame, Grain, Bande et
    Vignette de `Assets.Images`, étalonnages `EtalonnageLieu` et `EtalonnageDanger`, réglages
    `Config.Rendu`). Images : `python3 tools/gen_textures.py [--seulement trame,grain]`. Aperçu :
    `tools/apercu_scene.py --brut --res 1920x1080` puis
    `python3 tools/apercu_filtre.py --image brute.png --out filtre.png [--danger 1] [--bande 0.4]`.
  - `LumiereController` (rebond de la lampe torche, yeux qui s'habituent au noir, halos en Beam sous
    les lampes et rayons de lune aux fenêtres) ; calculs purs `Shared/Lumiere.luau`, testés par
    `dev/tests/lumiere.test.luau`.
- Fluidité (demande du créateur : « il y a des micro freeze ») — à respecter dans tout nouveau code,
  vérifié par `dev/tests/fluidite.test.luau` :
  - jamais de `GetDescendants` sur la carte ni de `GetTagged` à chaque image chez le client :
    `src/client/Etiquettes.luau` (`watch(étiquette, arrivé, parti?, parImage?)`, `first(étiquette)`) ;
  - jamais de `Material` changé en jeu (Roblox refait tout un paquet de pièces) : du néon presque
    noir pour « éteint » ;
  - lumières : une lampe au plafond est étiquetée `Lampe` (attribut `Force`), une bougie ou lampe de
    bureau `Lueur` ; `src/client/Lampes.luau` est le seul à régler leur lumière (`set`, `power`,
    `lit`, `near`) et endort celles qui sont loin (`Config.Rendu.Lampes`) ;
  - ne rien fabriquer au moment où ça se voit : néons d'éclair, silhouette, panneaux d'invite
    (`PromptController`) et lignes de la boutique sont prêts d'avance et resservent ; sons et
    images d'effets chargés par `PrechargementController` ;
  - interface : n'écrire une propriété que si elle change ; textes 5 à 10 fois par seconde ;
  - serveur : un long calcul se fait par tranches (`breathe` de `NavGrid` et `NavMap`, 5 ms par
    image) ; SurfaceGui avec `MaxDistance` (`Builder.GuiDistance`) ; pas d'ombre sous 1,4 stud.
- Simulateur (`dev/tests/lib/moteur.luau`, fausses parties `dev/tests/lib/partie.luau`) : fait
  tourner les VRAIS services et contrôleurs dans Lune (`Partie.new({ client = true? })`,
  `entrer`, `commencer`, `faire`, `attraper`, `enCage` ; `sim:run(s)`, `sim:press`,
  `sim.errors`). Toute nouvelle mécanique y est jouée : `partie.test.luau` (partie complète),
  `mecaniques.test.luau` (serveur), `client.test.luau` (client et serveur). Simplifiés :
  physique, sons, mise en page ; les modèles 3D n'y chargent pas. `Humanoid:MoveTo` s'y arrête à
  1 stud du point et la marche a de l'élan, comme dans Roblox ; les groupes de collision comptent.
- Extincteurs (`Config.Extincteur`) : `Shared/Extincteur.luau` (pur : modèle, cône du jet,
  nuage), places `PlaceExtincteur`, `ExtincteurService` (invite `ExtincteurInvite`, attribut du
  Player `ExtincteurEnMain`, RemoteEvent `Remotes.Extincteur` « Vaporiser » → « Jet »),
  `MouiService.Blind(s)` et `AddCloud`, `ExtincteurController` (`CanSpray`, `Spray`).
- Cerveau de Moui : états `Aveugle` (`Brain:blind`) et `Guet` (`leaveSearch`, `GuetChance` par
  colère, `GuetTime`) ; `brain.suspects(centre)` = cachettes connues à flairer (`SniffTime`,
  `Config.Cachette.Connue`).
- Prisonnier (`Config.Prison`) : `PrisonService` (invites `BarreauxInvite`, `SerrureInvite`,
  attribut `Prisonnier` de l'invite = UserId ; places `PlaceEpingle`, attribut du Player
  `Epingles` ; RemoteEvent `Remotes.Prison`), épreuve `src/client/Epreuve.luau` (d'après
  `Shared/Qte`), `CageService.SetHope(fn)` et attribut de workspace `Espoir` (heure de fin).
- Consignes (`Config.Consignes`) : `Shared/Consignes.luau` (pur : `pick`, `get`),
  `ConsigneService` (attributs de workspace `Consigne`, `Cloche` ; `HideService.Lock`),
  `ConsigneController` (brume, bandeau du couvre-feu).
- Bulletin (`Config.Bulletin`) : `Shared/Bulletin.luau` (pur : notes, points, grades, défis,
  `tip` = conseil), `BulletinService` (`Count(joueur, fait, n?)`, `Once(joueur, fait, clé)` :
  chaque service déclare lui-même ses faits ; DataStore `BulletinInternat`, OrderedDataStore
  `TableauHonneur` ; attributs du Player `Points`, `Grade`, `Parties`, `Serie`, `Defis`,
  `LampeCouleur`), `Builder:honourBoard` (étiquette `TableauHonneur`, invite
  `BulletinInvite`), `Ui/BulletinView`, `BulletinController`. Les récompenses ne changent que
  l'apparence.
- Épreuves d'adresse (serrure, groupe électrogène) : le serveur compte les coups et vérifie le
  rythme depuis le début de l'épreuve, jamais l'écart entre deux messages (le réseau en livre
  parfois deux d'un coup). Coup refusé = « Compte » + n vers le client, qui se recale
  (`Qte.sync`) ; sans réponse après le dernier coup, l'épreuve repart. `Qte.MinTravel` : temps
  minimal avant la zone suivante.
- Touches et invites : dans Roblox, une ProximityPrompt AFFICHÉE garde sa touche pour elle ; aucune
  action de ContextActionService sur la même touche ne la reçoit, quelle que soit sa priorité (seul
  UserInputService la voit). Un écran qui se sert de E (X à la manette) passe donc TOUJOURS par
  `src/client/Touches.luau` (`bind(nom, priorité, fn, touches...)`, `unbind`, `quiet`) : il efface les
  invites (`ProximityPromptService.Enabled`, que personne d'autre ne touche) et écoute aussi
  UserInputService. Le simulateur a le même défaut (`sim:press` : l'invite d'abord) :
  `touches.test.luau` joue ces écrans au clavier.
- Signaux (`Config.Signal`) : `Shared/Signaux.luau` (pur : `pick`, `allow`), `SignalService`
  (RemoteEvent `Remotes.Signal` ; le serveur choisit ce qui est montré), `Ui/SignalView`,
  `SignalController`. Nouvel objet du jeu à montrer : un genre dans `Config.Signal.Genres`.
- Coffre (`Config.Coffre`) : `Shared/Coffre.luau` (pur), `Builder:safe` (étiquette `Coffre`,
  attributs `Charniere`, `Battant`), `Builder:chalkSpot` (`Plan.Chiffres`, étiquette
  `PlaceChiffre`), `CoffreService` (invites `CoffreInvite`, `ChiffreInvite`,
  `MedailleInvite` ; attributs de workspace `CoffreCode` « 7?3 », `CoffreOuvert`),
  `ObjectiveService.SpareKey(cf)`, `Ui/CoffreView`, `CoffreController`. Aperçu : preset
  `coffre [angle]` de `dev/apercu/scene.luau`.
- Panneau d'administration (`Config.Admin`) : `Shared/Admin.luau` (pur : `allowed` = qui y a droit,
  `actions` = la liste des boutons, commune au serveur et au client, `targets`), `AdminService`
  (RemoteEvent `Remotes.Admin` : « Faire », clé, « Moi » / « Tous » / UserId ; droit revérifié à
  chaque demande ; attribut du Player `Admin` = son client montre le panneau, rien de plus),
  `Ui/AdminView`, `AdminController`. Attributs : Player `Invisible` (ignoré par Moui), modèle de Moui
  `Fige`, workspace `PartieTest` (ni bons points ni badges : `BulletinService`, `BadgesService`).
  Fonctions faites pour lui : `Give` (Extincteur, Prison, Objective), `ShopService.Grant` / `Apply` /
  `ClearLimits`, `MouiService.Freeze` / `SetAnger`, `CageService.ForceEnd`,
  `ObjectiveService.OpenExit`, `CoffreService.Reveal`, `BulletinService.Preview`. Nouveau bouton :
  une ligne dans `Shared/Admin` et une fonction `forPlayer` ou `forGame` dans `AdminService` ;
  nouvel objet du jeu : l'y ajouter. Tests : `admin.test.luau` (chaque bouton, en ligne),
  `admin_client.test.luau` ; scènes `pc_admin`, `mobile_admin` de `ui.test.luau`.
- Touches déjà prises : E, F, C, Maj, Espace, R, Q, B, T, G, P, V, clic, 1, 2 ; manette : X, Y, B, L3,
  R2, LB, RB, croix (4 directions), SELECT. Boutons tactiles : places 1 à 6 de `TouchView`.
- Interface (« Registre de l'internat », maquettes Figma page « UI v2 — Registre ») :
  - `src/client/Ui/Kit.luau` : couleurs, polices (Merriweather, Special Elite, Roboto
    Condensed via `Font.new`), éléments communs (touche, étiquette, anneau de progression,
    fondus). Pas d'espacement des lettres dans Roblox : `Kit.track` glisse des espaces
    fines (jamais en Special Elite, qui ne les a pas).
  - Vues pures `Ui/*View.luau` (`build(Kit, parent)` + fonctions `set*`, aucun require) :
    Hud, Objectives, Team, Prompt, Messages, Touch, Lobby. `Ui/Scale` (UIScale « Echelle » de
    chaque écran), `Ui/Fade` (fondus) : modules du jeu.
  - Contrôleurs : `HudController` (jauge, bruit, touches, alerte de cachette donnée par
    `HideController.Warning()`), `ObjectiveController`, `TeamController`,
    `MessageController` (alertes, bandeau d'état, notes, écran de fin, intro ; appelé par
    les autres), `PromptController` (les ProximityPrompt sont en `Style = Custom`, posé
    par les services du serveur ; attribut local `Bloque` = invite en rouge),
    `TouchController` (boutons tactiles ; CAS sans bouton tactile).
  - Aperçu sans Studio : `lune run dev/tests/ui.test.luau dossier` exporte des scènes,
    puis `python3 tools/apercu_ui.py dossier/scenes.json dossier --fond image.png` les
    dessine en PNG (polices téléchargées depuis Google Fonts).

VÉRIFICATION DE FIN DE TÂCHE — OBLIGATOIRE
Avant de considérer une tâche comme terminée, vérifie toujours, à la main :
1. Que ta branche locale est bien à jour avec origin (git fetch,
   compare avec origin/ta-branche).
2. La liste de toutes les branches distantes existantes sur le dépôt.
3. Pour chaque autre branche, s'il existe des commits qui ne sont pas
   encore fusionnés dans `main` (git log main..nom-de-branche).
Si des commits ne sont pas fusionnés sur une autre branche, indique-moi
sur quelle branche, combien et depuis quand, et attends ma confirmation.
Si tout est à jour, confirme-le en une ligne à la fin du résumé (ex :
« Toutes les branches sont synchronisées et à jour, rien en attente. »).
