--[[
	Réglages généraux du jeu, partagés entre le serveur et le client.
]]

local Config = {}

Config.MinPlayers = 1
Config.MaxPlayers = 4

-- Moui Barley
Config.MouiHeight = 8.2 -- hauteur en studs (le modèle est remis à cette taille au chargement)
-- Statue immobile de Moui (allée du réfectoire), pour vérifier le modèle : remplacée par
-- le vrai Moui (MouiService). Mettre true pour la revoir.
Config.MouiPreview = false
Config.MouiPreviewPosition = Vector3.new(-24, 0, 0)

-- IA de Moui (schéma FigJam « IA de Moui Barley ») : ronde, alerte, repéré, poursuite,
-- fouille, capture. Vitesses en studs par seconde (joueur : marche 12, course 21).
Config.Moui = {
	StartPosition = Vector3.new(68.5, 0, -5), -- infirmerie, au pied de son lit (fin de la cinématique)
	StartDelay = 15, -- secondes de calme avant sa première ronde (sans la cinématique)
	-- Après son réveil, il se dirige vers le joueur libre le plus proche (comme s'il
	-- l'entendait) pendant Traque secondes, ou jusqu'à ce qu'il voie quelqu'un.
	Traque = 25,
	TraqueSpeed = 12, -- studs par seconde (le joueur qui court lui échappe)
	Speeds = {
		Ronde = 7,
		Alerte = 10,
		Repere = 0,
		Poursuite = 16,
		Fouille = 8,
		Guet = 6,
		Aveugle = 0,
		Capture = 14, -- un joueur sur l'épaule (un ami qui court, à 21, le rattrape)
	},
	SightRange = 60, -- vue (studs), dans un cône devant lui
	SightRangeLamp = 90, -- quand ta lampe est allumée
	CrouchSight = 0.6, -- accroupi : il te voit de moins loin
	SightAngle = 120, -- largeur du cône de vue (degrés)
	SenseRange = 7, -- il sent un joueur tout proche, même dans son dos (sans mur entre)
	EyeHeight = 7.6, -- hauteur de ses yeux au-dessus du sol
	WallHearing = 0.5, -- à travers un mur, il entend deux fois moins loin
	RoarTime = 0.8, -- il crie avant de foncer : le temps de réagir
	TrackTime = 2.5, -- il suit encore ta piste quand il ne te voit plus
	SearchTime = 8, -- fouille avant de reprendre sa ronde
	SearchRadius = 14, -- rayon de la fouille autour du dernier endroit
	-- Cachettes trop connues (Config.Cachette.Connue...) : pendant une fouille, il va les
	-- flairer. Qui retient son souffle pendant qu'il est devant n'est pas trouvé.
	SniffTime = 1.4, -- secondes devant chaque cachette
	SniffMax = 2, -- cachettes flairées par fouille, au plus
	-- Guet : chance, par niveau de colère, de faire semblant de partir après une fouille puis
	-- d'attendre immobile et muet (secondes, au hasard entre les deux).
	GuetChance = { 0, 0.4, 0.55 },
	GuetTime = { 9, 14 },
	CatchRange = 5, -- distance pour t'attraper
	IgnoreAfterCapture = 4, -- secondes sans voir personne après avoir enfermé un joueur
	-- Joueur sur l'épaule : il va à la cage libre la plus proche à pied ; s'il y a déjà un
	-- prisonnier, il fait jusqu'à CarryDetour studs de plus pour les séparer. Secours : s'il met
	-- 1,3 fois plus longtemps que prévu + CarryMargin secondes (CarryTimeout au plus), il enferme
	-- le joueur directement.
	CarryDetour = 30,
	CarryMargin = 4,
	CarryTimeout = 25,
	ThinkInterval = 0.1, -- secondes entre deux décisions
	-- Carte de navigation (Moui/NavGrid) : cases de NavCell studs ; son centre reste à
	-- NavRadius studs des murs et des meubles (son corps fait 2 de demi-largeur, les portes
	-- 6 entre les chambranles) ; on enjambe ce qui fait moins de 0,6 de haut, on ignore ce
	-- qui est au-dessus de NavHeight.
	NavCell = 0.5,
	NavRadius = 2.5,
	NavTight = 1.2, -- il se faufile (derniers studs vers un joueur réfugié entre deux meubles)
	NavHeight = 8.5,
}

-- Cinématique du réveil de Moui (Shared/Cinematique, CinematicController) au début de
-- chaque partie. Le serveur fixe l'heure de départ (attribut « Reveil » de workspace) Avance
-- secondes à l'avance : les joueurs qui chargent encore ont le temps de la voir en entier.
-- Désactivée : Moui attend StartDelay secondes dans l'infirmerie.
Config.Cinematique = {
	Actif = true,
	Avance = 2.5,
	PasserDuree = 0.8, -- secondes à maintenir la touche pour passer la cinématique
}

-- Sons (fichiers générés par tools/gen_sons.py, ids dans Shared/Assets).
Config.Sons = {
	Cinematique = 0.9, -- volume de la bande-son de la cinématique (2D, calée sur l'image)
	Recale = 0.2, -- secondes d'écart avec l'image avant de recaler la bande-son
	Alarme = 0.7, -- volume de l'alarme de l'infirmerie (3D, sur la lampe rouge), après le réveil
	AlarmeDuree = 35, -- secondes d'alarme après le réveil, puis elle s'éteint en fondu
	AlarmeFondu = 4,
	AlarmeDistance = 75, -- studs : au-delà, on ne l'entend plus
	Reveil = 0.6, -- sonnerie d'un réveil lancé (3D, en boucle ; le son est déjà très fort)
	ReveilLance = 0.5, -- le réveil qu'on lance (cliquetis, souffle)
	ReveilChoc = 0.8, -- premier choc contre le sol ou un mur
	ReveilEcrase = 1, -- Moui l'écrase
	ReveilDistance = 110, -- studs : au-delà, on n'entend plus un réveil
	Planche = 0.8, -- planche qui grince sous les pas (3D ; moins fort accroupi)
	Verre = 0.7, -- éclats de verre qui crissent
	SolDistance = 70, -- studs : au-delà, on n'entend plus un sol bruyant
	Cage = 0.8, -- porte d'une cage qui s'ouvre ou se referme (3D)
	CageDistance = 90,
	-- Moui (MouiSonController, 3D sur Moui) :
	MouiPas = 0.9, -- ses pas (plus forts quand il court)
	MouiSouffle = 0.45, -- sa respiration (en boucle ; plus rapide quand il poursuit)
	MouiGrogne = 0.9, -- il a entendu quelque chose (et quand il attrape quelqu'un)
	MouiCri = 1, -- il t'a vu
	MouiDistance = 90, -- studs : au-delà, on ne l'entend plus (ses pas portent à 70 %)
	Coeur = 0.7, -- battements de cœur quand il est proche ou te poursuit (2D)
	Ambiance = 0.35, -- fond sonore de l'internat (2D, en boucle : vent, craquements)
	AmbianceParloir = 0.12, -- le même, très étouffé, au parloir
	Porte = 0.9, -- porte claquée, coups d'épaule de Moui, porte qui cède (3D)
	PorteDistance = 110,
	Disjoncteur = 0.9, -- (ancien disjoncteur, plus joué)
	GenerateurTirage = 0.9, -- on tire le cordon du groupe électrogène, il tousse (3D)
	GenerateurRate = 1.2, -- raté : le moteur pétarade (3D, porte loin)
	GenerateurDemarre = 1, -- il démarre (3D)
	GenerateurMoteur = 0.45, -- il tourne (3D, en boucle)
	GenerateurDistance = 140,
	Coupure = 0.7, -- le courant saute (2D, chez tout le monde)
	Page = 0.6, -- feuille qu'on prend ou qu'on tourne (2D)
	Tonnerre = 0.9, -- coup de tonnerre (2D ; plus faible quand l'orage est loin)
	Pluie = 0.22, -- pluie sur les vitres et le toit (2D, en boucle)
	Frisson = 0.45, -- note aiguë qui glace (Moui révélé par l'éclair, silhouette disparue)
	Telephone = 0.9, -- sonnerie du téléphone du bureau (3D, en boucle)
	TelephoneDistance = 120,
	Decroche = 0.8, -- on décroche le combiné (3D)
	TelephoneVoix = 0.8, -- au bout du fil (2D, chez celui qui a décroché)
	Rafale = 0.7, -- courant d'air avant qu'une porte claque toute seule (3D)
	Murmure = 0.55, -- chuchotement quand la silhouette disparaît (3D)
	Coups = 0.9, -- coups frappés dans une armoire (3D)
	Claque = 0.6, -- une ampoule qui grille (3D, sur la lampe)
	Balle = 0.7, -- une balle qui rebondit et roule (3D)
	HorlogeCoups = 1, -- l'horloge de la galerie qui sonne treize coups (3D)
	HorlogeDistance = 170,
	SouffleNuque = 0.9, -- un souffle dans le cou (3D, juste derrière la tête)
	ExtincteurPrend = 0.6, -- on décroche un extincteur (3D)
	ExtincteurJet = 1, -- le jet (3D)
	ExtincteurDistance = 110,
	Craie = 0.6, -- un chiffre du coffre est noté
	CoffreCran = 0.35, -- un cran de la molette (2D)
	CoffreRate = 0.8,
	CoffreOuvre = 0.9,
	Signal = 0.5, -- un coéquipier montre un endroit (2D)
	BulletinTampon = 0.8, -- le cachet tombe sur le bulletin (2D)
	Cloche = 0.8, -- la cloche du couvre-feu (2D)
	Barreaux = 1, -- un prisonnier tape sur ses barreaux (3D)
	CrochetClic = 0.7, -- une goupille se met en place (3D, tout près)
	CrochetRate = 0.8, -- l'épingle dérape
	CrochetCasse = 0.9, -- elle casse
	CageDebloque = 0.9, -- la serrure cède
}

-- Cages : un coéquipier maintient E pour ouvrir. Tout le monde en cage = défaite.
Config.Cage = {
	HoldDuration = 1.2, -- secondes à maintenir la touche
	CloseDelay = 5, -- la porte se referme toute seule après ce délai (jamais sur quelqu'un)
	Hold = 0.6, -- secondes ancré dans la cage avant de reprendre la main (le temps que son
	-- client le voie dedans)
	GuardInterval = 0.25, -- secondes entre deux vérifications des prisonniers
	GuardRadius = 4.5, -- plus loin que ça du centre de la cage (à plat) : remis dedans
}
Config.DefeatDelay = 6 -- secondes d'écran de défaite avant que la partie recommence

-- Salle d'attente (le parloir, LobbyService) : on y apparaît, on signe le registre (E)
-- pour se dire prêt ; quand tout le monde a signé, compte à rebours puis départ pour le
-- dortoir A. Après une victoire ou une défaite, tout le monde y revient.
Config.Attente = {
	Actif = true, -- false : pas de parloir, on apparaît directement dans l'internat
	Compte = 5, -- secondes de compte à rebours quand tout le monde a signé
	AttenteMax = 60, -- dès la première signature, la partie part au plus tard après ce délai
	HoldDuration = 0.5, -- secondes à maintenir E sur le registre
	Fondu = 0.6, -- secondes du fondu au noir au départ
	-- Groupes du grand parloir (Shared/Groupes) : une alcôve « PORTE n » = un groupe.
	Places = 4, -- joueurs au plus par groupe (et par partie)
	-- En ligne, un groupe part dans son propre serveur (serveur réservé) ; là, la partie
	-- commence quand tout le groupe est arrivé, ou au plus tard après ce délai (secondes).
	Arrivee = 20,
	Essais = 4, -- tentatives de téléportation par joueur
	-- On ne quitte pas son groupe pour un saut ou une bousculade : un membre reste dans son
	-- groupe tant qu'il est à moins de Marge studs de l'alcôve, et ne le quitte qu'après en
	-- être sorti depuis Sortie secondes.
	Marge = 3,
	Sortie = 1.5,
	-- Un joueur dont la téléportation a raté peut rejoindre le serveur de son groupe (en signant
	-- à nouveau le registre de sa porte) pendant ce délai (secondes) ; là-bas, il entre dans la
	-- partie en cours.
	Rejoindre = 900,
}

-- Cachettes (placards, casiers, lits) : E pour entrer et sortir, Espace maintenu pour
-- retenir son souffle. Moui ne voit pas un joueur caché, mais il ouvre la cachette s'il
-- l'a vu y entrer, ou s'il y entend respirer en passant tout près.
Config.Cachette = {
	PromptDistance = 6, -- distance pour l'invite « Se cacher »
	Cooldown = 0.8, -- secondes entre deux entrées / sorties
	BreathMax = 100,
	HoldDrain = 22, -- par seconde de souffle retenu (environ 4,5 s d'apnée)
	BreathRegen = 14, -- regagné par seconde quand on respire
	BreathRecover = 35, -- après avoir haleté : il faut remonter jusqu'ici pour retenir
	GaspTime = 1.5, -- secondes à reprendre son souffle bruyamment
	BreathNoise = 9, -- rayon (studs) d'une respiration normale dans une cachette
	GaspNoise = 26, -- rayon quand on halète
	WarnRange = 22, -- Moui plus près que ça : « Retiens ton souffle ! »
	CheckRange = 5, -- Moui ouvre la cachette à cette distance de son devant...
	BreathMemory = 1.5, -- ...s'il y a entendu respirer il y a moins de tant de secondes
	-- Moui apprend : une cachette où l'on est entré Connue fois dans la partie (par n'importe
	-- qui), ou un genre de meuble (lits, casiers, placards) utilisé ConnueGenre fois, et il va
	-- y flairer pendant ses fouilles.
	Connue = 2,
	ConnueGenre = 5,
	SeenGrace = 0.6, -- il t'a vu (moins de tant de secondes avant) y entrer : il vient te sortir
	LookYaw = 40, -- on peut tourner la tête de tant de degrés dans la cachette
	LookPitch = 22,
}

-- Objectifs : la nourriture (chambre froide), la clé du cadenas (au hasard : tableau à clés
-- du bureau du surveillant, bureau du directeur ou malle du grenier), puis la sortie du hall.
Config.Objectifs = {
	UnlockTime = 3, -- secondes à maintenir E sur le cadenas
	UnlockNoise = 36, -- la chaîne qui cliquette s'entend de loin pendant l'ouverture
	EscapeZ = 63.5, -- au-delà de cette ligne (au sud de la façade), on est sorti
	-- Provisions : 3 morceaux à rassembler (le sac de la chambre froide, plus d'autres posés
	-- au hasard sur les places Plan.Provisions). Il faut les sortir toutes pour gagner.
	Provisions = 3,
}

-- Colère de Moui (MouiService) : plus la partie dure, plus il est rapide et attentif.
-- Paliers en secondes depuis son réveil ; chaque niveau multiplie sa vitesse, la portée de
-- sa vue et celle de son ouïe.
Config.Colere = {
	Paliers = { 240, 480 }, -- niveau 2 après 4 min, niveau 3 après 8 min
	Vitesse = { 1, 1.1, 1.2 }, -- poursuite : 16 → 17,6 → 19,2 (le joueur court à 21)
	Vue = { 1, 1.15, 1.3 },
	Ouie = { 1, 1.15, 1.3 },
}

-- Bouts de verre (VerreService) : à chaque partie, des bandes d'éclats de verre et de
-- bouteilles cassées en travers de quelques couloirs (places Plan.Verres, tirées au hasard).
-- Marcher dessus fait crisser le verre (Config.Sol.Verre : Moui l'entend, moins fort accroupi).
Config.Verre = {
	Actif = true,
	Nombre = 4, -- bandes posées à chaque partie (en Normal)
	Ecart = 20, -- deux bandes jamais plus près que ça (studs)
}
Config.VictoryDelay = 8 -- secondes d'écran de victoire avant que la partie recommence

-- Réveils mécaniques (ReveilService) : on en ramasse un (E), on le lance (clic, R2, bouton
-- LANCER) et sa sonnerie attire Moui là où il tombe. Un seul à la fois ; un réveil lancé
-- sonne une fois, puis son ressort est cassé.
Config.Reveil = {
	Actif = true,
	Nombre = 5, -- réveils posés à chaque partie, au hasard parmi les places « PlaceReveil »
	Vitesse = 70, -- studs/s dans la direction du regard au lancer
	Elan = 22, -- studs/s vers le haut en plus
	Delai = 0.8, -- secondes minimum entre deux lancers
	Sonnerie = 8, -- secondes de sonnerie après la chute
	Bruit = 64, -- rayon où Moui entend la sonnerie (moitié moins à travers un mur)
	BruitChute = 14, -- le choc de la chute, un court instant
	Ecrase = 6.5, -- Moui écrase un réveil qui sonne à cette distance (à plat)
	Reste = 12, -- secondes avant que le réveil cassé disparaisse
	VolMax = 4, -- secondes de vol au plus (ensuite il est considéré comme tombé)
}

-- Consignes de la nuit (ConsigneService, tirage Shared/Consignes) : une règle spéciale au
-- hasard pour la partie, annoncée sur la carte d'introduction. Vue, Ouie, Vitesse : celles de
-- Moui, multipliées (en plus de la difficulté et de la colère).
Config.Consignes = {
	Actif = true,
	Apres = 2, -- les premières parties d'un joueur sont ordinaires (il apprend le jeu)
	Chance = 0.7, -- ensuite : probabilité d'avoir une consigne
	Prime = 1.25, -- bons points multipliés ces nuits-là (BulletinService)
	Densite = 0.62, -- brume (Atmosphere.Density) la nuit du brouillard
	Nappe = 0.93, -- transparence des nappes de brume
	CouvreFeu = {
		Premiere = { 45, 75 }, -- secondes de partie avant la première cloche
		Ensuite = { 80, 130 },
		Delai = 7, -- secondes entre la cloche et le silence
		Silence = 5,
		Ecart = 0.6, -- studs en un quart de seconde : au-delà, on a bougé
		Bruit = 95, -- rayon où Moui entend celui qui bouge
	},
	Liste = {
		{
			Cle = "Brouillard",
			Nom = "le brouillard",
			Texte = "La brume est entrée dans l’internat. Tu vois mal… et Moui aussi.",
			Vue = 0.6,
			Brume = true,
		},
		{
			Cle = "Panne",
			Nom = "la panne",
			Texte = "Plus de courant. Le groupe électrogène est à la cave, et tu as des piles de rechange.",
			Vue = 0.9,
			Panne = true,
		},
		{
			Cle = "OreilleFine",
			Nom = "l’oreille fine",
			Texte = "Cette nuit, Moui entend tout. Marche accroupi : il voit moins bien.",
			Ouie = 1.45,
			Vue = 0.75,
		},
		{
			Cle = "CouvreFeu",
			Nom = "le couvre-feu",
			Texte = "Quand la cloche sonne, cache-toi ou ne bouge plus.",
			Cloche = true,
		},
		{
			Cle = "Cadenas",
			Nom = "les cadenas",
			Texte = "Le directeur a fait fermer la moitié des cachettes.",
			Cadenas = 0.5,
			Ouie = 0.85,
		},
	},
}

-- Bulletin de la nuit (BulletinService, calculs Shared/Bulletin) : notes, bons points, grades
-- et défis du jour. Les bons points se gagnent en jouant, jamais en payant ni en aimant le jeu.
Config.Bulletin = {
	Actif = true,
	Magasin = "BulletinInternat", -- DataStore (points, parties, série, défis)
	Honneur = "TableauHonneur", -- OrderedDataStore (points), pour le tableau du parloir
	Lignes = 8, -- élèves au tableau d'honneur
	Rafraichir = 120, -- secondes entre deux lectures du tableau
	DureeMini = 60, -- secondes : une partie plus courte ne rapporte rien
	Presence = 10,
	ParNote = 3, -- points par point de moyenne (20 de moyenne : 60)
	Evasion = 25, -- sorti de l'internat
	Victoire = 25, -- toutes les provisions sont sorties
	Difficulte = { Facile = 0.8, Normal = 1, Cauchemar = 1.4 },
	PremiereDuJour = 25,
	ParJourDeSuite = 5, -- par jour d'affilée, jusqu'à SerieMax jours
	SerieMax = 6,
	DefisParJour = 3,
	ParDefi = 30,
	Mentions = {
		{ 16, "FÉLICITATIONS" },
		{ 14, "TABLEAU D’HONNEUR" },
		{ 12, "ENCOURAGEMENTS" },
		{ 10, "PASSABLE" },
		{ 7, "ÉLÈVE DISSIPÉ" },
		{ 0, "AVERTISSEMENT" },
	},
	Grades = {
		{ Points = 0, Nom = "Nouveau" },
		{ Points = 120, Nom = "Externe" },
		{ Points = 350, Nom = "Demi-pensionnaire" },
		{ Points = 750, Nom = "Pensionnaire" },
		{ Points = 1400, Nom = "Chef de chambrée" },
		{ Points = 2300, Nom = "Délégué" },
		{ Points = 3500, Nom = "Préfet de nuit" },
		{ Points = 5200, Nom = "Ancien" },
		{ Points = 7500, Nom = "Insaisissable" },
		{ Points = 11000, Nom = "Légende de l’internat" },
	},
	-- Ampoules de la lampe torche (couleur seulement : même portée, même force).
	Lampes = {
		{ Cle = "Blanche", Nom = "blanche", Grade = 1, Couleur = Color3.fromRGB(255, 236, 205) },
		{ Cle = "Ambre", Nom = "ambrée", Grade = 2, Couleur = Color3.fromRGB(255, 196, 120) },
		{ Cle = "Froide", Nom = "froide", Grade = 3, Couleur = Color3.fromRGB(206, 226, 255) },
		{ Cle = "Verte", Nom = "verte", Grade = 5, Couleur = Color3.fromRGB(190, 255, 190) },
		{ Cle = "Rose", Nom = "rose", Grade = 6, Couleur = Color3.fromRGB(255, 190, 210) },
		{ Cle = "Violette", Nom = "violette", Grade = 8, Couleur = Color3.fromRGB(214, 186, 255) },
		{ Cle = "Rouge", Nom = "rouge sang", Grade = 10, Couleur = Color3.fromRGB(255, 130, 116) },
	},
	Defis = {
		{ Fait = "Sorti", But = 1, Texte = "Échappe-toi de l’internat" },
		{ Fait = "Provision", But = 3, Texte = "Sors 3 provisions" },
		{ Fait = "Aveugle", But = 1, Texte = "Aveugle Moui avec un extincteur" },
		{ Fait = "Reveil", But = 2, Texte = "Fais sonner 2 réveils" },
		{ Fait = "Courant", But = 1, Texte = "Relance le groupe électrogène" },
		{ Fait = "Cle", But = 1, Texte = "Trouve la clé du cadenas" },
		{ Fait = "Evade", But = 1, Texte = "Crochète la serrure de ta cage" },
		{ Fait = "Partie", But = 3, Texte = "Joue 3 parties" },
		{ Fait = "Page", But = 2, Texte = "Lis 2 pages cachées dans l’internat" },
		{ Fait = "Libere", But = 2, Texte = "Libère 2 coéquipiers", Equipe = true },
		{ Fait = "Sauve", But = 1, Texte = "Fais lâcher un ami à Moui", Equipe = true },
		{ Fait = "Barreaux", But = 2, Texte = "Tape 2 fois sur tes barreaux", Equipe = true },
	},
}

-- En cage, on n'attend plus les bras croisés (PrisonService, PrisonController) :
--   taper sur les barreaux attire Moui (loin des amis encore libres) ;
--   avec une épingle à cheveux trouvée dans l'internat, crocheter la serrure (épreuve
--   d'adresse) : à force de ratés, l'épingle casse. Tout le monde en cage et une épingle en
--   poche : la défaite attend Espoir secondes.
Config.Prison = {
	Actif = true,
	Barreaux = { Delai = 12, Bruit = 70 }, -- secondes entre deux fois ; rayon où Moui entend
	Epingles = 4, -- posées à chaque partie, au hasard parmi les places « PlaceEpingle »
	Reserve = 2, -- épingles qu'on peut garder sur soi
	Crochet = {
		Tirages = 3, -- goupilles à pousser d'affilée
		Zones = { 0.22, 0.17, 0.13 },
		Vitesses = { 0.8, 1, 1.2 },
		Pause = 1.1,
	},
	Essais = 3, -- ratés avant que l'épingle casse
	BruitRate = 28, -- la serrure grince
	Intervalle = 0.3, -- secondes au moins entre deux essais (vérifié par le serveur)
	Fuite = 3, -- secondes où Moui ne voit pas celui qui vient d'ouvrir sa cage
	Espoir = 30,
}

-- Signaux d'équipe (SignalService, Shared/Signaux) : G, croix gauche ou bouton SIGNAL montre à
-- ses coéquipiers l'endroit que l'on regarde, sans un bruit. Couleur : nom dans Ui/Kit.Colors.
Config.Signal = {
	Actif = true,
	Portee = 90, -- studs, au plus
	Delai = 0.8, -- secondes entre deux signaux...
	Rafale = 5, -- ...et pas plus de tant...
	Fenetre = 15, -- ...en tant de secondes
	Duree = 7, -- secondes à l'écran
	DureeMoui = 4, -- (il bouge)
	PresMoui = 8, -- studs entre le point et Moui
	PresObjet = 4.5, -- studs entre le point et l'objet
	Genres = {
		Moui = { Texte = "MOUI EST LÀ !", Couleur = "SangVif" },
		Aide = { Texte = "À L’AIDE !", Couleur = "SangVif" },
		Ici = { Texte = "PAR ICI", Couleur = "OsPale" },
		Cle = { Texte = "LA CLÉ", Couleur = "Laiton" },
		Provision = { Texte = "PROVISIONS", Couleur = "Laiton" },
		Sortie = { Texte = "LA SORTIE", Couleur = "Laiton" },
		Piles = { Texte = "PILES", Couleur = "Laiton" },
		Reveil = { Texte = "UN RÉVEIL", Couleur = "Laiton" },
		Extincteur = { Texte = "UN EXTINCTEUR", Couleur = "Laiton" },
		Epingle = { Texte = "UNE ÉPINGLE", Couleur = "Laiton" },
		Page = { Texte = "UNE PAGE", Couleur = "Laiton" },
		Coffre = { Texte = "LE COFFRE", Couleur = "Laiton" },
		Chiffre = { Texte = "UN CHIFFRE", Couleur = "Laiton" },
		Cage = { Texte = "UNE CAGE", Couleur = "OsPale" },
		Cachette = { Texte = "UNE CACHETTE", Couleur = "OsPale" },
		Generateur = { Texte = "LE GÉNÉRATEUR", Couleur = "OsPale" },
	} :: { [string]: { Texte: string, Couleur: string } },
}

-- Coffre du directeur (CoffreService, Shared/Coffre) : dans son bureau, au 1er étage. Son code
-- change à chaque partie ; les trois chiffres sont tracés à la craie sur des murs de l'internat.
-- Dedans : le double de la clé du cadenas et une médaille porte-bonheur.
Config.Coffre = {
	Actif = true,
	Distance = 9, -- studs : plus loin, le cadran se referme
	Delai = 1.4, -- secondes entre deux essais
	BruitRate = 34, -- la molette grince : rayon où Moui entend
	BruitOuvre = 26,
	Angle = 112, -- ouverture de la porte (degrés)...
	Ouverture = 1.3, -- ...en tant de secondes
}

-- Extincteurs (ExtincteurService) : accrochés aux murs de l'internat, un seul usage. On en
-- décroche un (E), on vise Moui et on appuie (clic, R2, bouton JET) : aveuglé, il lâche
-- le joueur qu'il emporte et titube ; le nuage cache tout le monde un moment. Mais ça
-- s'entend, et il en sort fou de rage.
Config.Extincteur = {
	Actif = true,
	Nombre = 3, -- accrochés à chaque partie, au hasard parmi les places « PlaceExtincteur »
	Portee = 15, -- studs
	Angle = 50, -- ouverture du jet (degrés)
	Aveugle = 5.5, -- secondes sans rien voir ni entendre
	Rage = 1.12, -- puis sa vitesse est multipliée...
	RageDuree = 12, -- ...pendant ce temps
	Bruit = 40, -- rayon où il entend le jet (s'il n'est pas touché)
	NuageRayon = 6, -- le nuage cache ce qui est derrière et dedans
	NuageDuree = 7,
	Delai = 0.6, -- secondes entre le moment où on le décroche et le premier jet
}

-- Joueur : vitesses en studs par seconde (Roblox par défaut : 16).
Config.WalkSpeed = 12
Config.SprintSpeed = 21
Config.CrouchSpeed = 6
Config.JumpHeight = 5 -- 0 quand on est accroupi
Config.RespawnDelay = 3 -- secondes avant de réapparaître (le temps que les cages existent)

-- Endurance du sprint : environ 5 s de course, puis il faut souffler.
Config.Stamina = {
	Max = 100,
	Drain = 20, -- perdue par seconde de course
	Regen = 16, -- regagnée par seconde, après la pause
	RegenDelay = 1, -- secondes sans courir avant de récupérer
	Recover = 30, -- à bout de souffle : il faut remonter jusqu'ici pour recourir
}

-- Caméra
Config.Fov = 70
Config.SprintFov = 77
Config.CrouchCameraDrop = 1.6 -- l'œil descend de tant de studs accroupi
Config.HeadBob = { Walk = 0.07, Sprint = 0.15, Crouch = 0.04 } -- balancement de la tête

-- Sols bruyants (SolService) : planches qui grincent dans les pièces en parquet, éclats de
-- verre dans les couloirs (Plan.Noisy). Rayon (studs) du bruit que Moui entend quand on y
-- marche, selon l'allure. Accroupi sur une planche : elle grince à peine, Moui n'entend rien.
Config.Sol = {
	Actif = true,
	Planche = { Accroupi = 0, Marche = 26, Course = 40 },
	Verre = { Accroupi = 10, Marche = 30, Course = 46 },
	Delai = 0.9, -- secondes avant qu'un même sol refasse du bruit pour le même joueur
	Marge = 0.8, -- studs autour du sol (le corps du joueur déborde)
	Duree = 0.6, -- secondes pendant lesquelles Moui entend le bruit
	Intervalle = 0.1, -- secondes entre deux vérifications
}

-- Bruit : rayon (studs) dans lequel Moui entendra un joueur, selon son allure.
Config.Noise = {
	Still = 0,
	Crouch = 6,
	Walk = 20,
	Sprint = 48,
	Interval = 0.15, -- secondes entre deux mesures côté serveur
}

-- Lampe torche (F)
Config.Flashlight = {
	Range = 42,
	Angle = 55,
	Brightness = 2.4,
	Color = Color3.fromRGB(255, 236, 205),
}

-- Piles de la lampe torche (PileService) : allumée, la lampe s'use ; des paquets de piles
-- traînent dans l'internat (places Plan.Piles, tirées au hasard à chaque partie).
Config.Lampe = {
	Max = 100,
	Duree = 150, -- secondes de lumière d'une lampe pleine
	Paquets = 5, -- paquets posés à chaque partie (un paquet = une lampe pleine)
	Reserve = 3, -- paquets qu'on peut garder dans son sac
	Change = 1.2, -- secondes pour changer les piles (lampe éteinte pendant ce temps)
	Pleine = 0.9, -- au-dessus (part de Max) : pas besoin de changer les piles
	Faible = 0.2, -- en dessous (part de Max) : la lampe grésille
}

-- Portes battantes (DoorService) : E pour fermer ou ouvrir. Fermer debout la claque (on
-- l'entend de loin), accroupi on la referme doucement. Moui défonce une porte fermée.
Config.Porte = {
	Claque = 26, -- rayon du bruit d'une porte claquée (studs)
	Doux = 7, -- refermée accroupi
	Fermeture = 0.18, -- durée du mouvement (secondes)
	Ouverture = 0.45,
	Delai = 0.6, -- entre deux actions sur la même porte
	Portee = 4.6, -- Moui cogne une porte fermée devant lui à moins de tant (studs)
	Coup = 0.75, -- secondes entre deux coups d'épaule
	Defonce = 3, -- secondes de coups avant qu'elle cède
	DefonceEmporte = 0.4, -- avec un joueur sur l'épaule : il l'enfonce presque sans s'arrêter
	BruitCoup = 34,
	BruitCasse = 46,
}

-- Groupe électrogène de la chaufferie (PowerService, GeneratorController) : pendant une
-- coupure, on le relance en tirant le cordon au bon moment, Tirages fois de suite (QTE,
-- Shared/Qte). Un raté le fait pétarader : Moui l'entend de loin.
Config.Generateur = {
	Tirages = 3, -- tirages réussis d'affilée pour qu'il démarre
	Zones = { 0.26, 0.2, 0.15 }, -- largeur de la zone verte à chaque tirage (part de la jauge)
	Vitesses = { 0.75, 0.9, 1.1 }, -- allers de l'aiguille par seconde, à chaque tirage
	Pause = 1.4, -- secondes : après un raté, le moteur s'étouffe (on ne peut pas tirer)
	Intervalle = 0.3, -- secondes au moins entre deux tirages (vérifié par le serveur)
	Portee = 9, -- studs : plus loin, on lâche le cordon (le QTE s'arrête)
	BruitTirage = 14, -- chaque tirage : Moui l'entend de près
	BruitRate = 55, -- raté : le moteur pétarade, Moui l'entend de loin
	BruitDemarre = 30, -- il démarre
}

-- Courant (PowerService) : Moui coupe parfois le courant (néons et ampoules s'éteignent) ;
-- on le rétablit en relançant le groupe électrogène de la chaufferie (sous-sol, escalier de
-- la cuisine).
Config.Courant = {
	Premiere = { 90, 150 }, -- secondes après le réveil de Moui avant la 1re coupure
	Ensuite = { 150, 240 }, -- après chaque retour du courant
	Exposition = -0.35, -- l'image s'assombrit encore pendant la coupure (côté client)
}

-- Image (RenduController, LumiereController) : calques posés sur l'image 3D, sous le HUD, et
-- lumières ajoutées chez chaque joueur. Les transparences vont de 0 (opaque) à 1 (invisible) ;
-- les images sont dans Assets.Images.
Config.Rendu = {
	Actif = true,
	Trame = 0.55, -- lignes de balayage et points de couleur d'un vieil écran
	TramePetit = 0.7, -- plus discrets sur un petit écran (téléphone)
	Grain = 0.82, -- grain de pellicule animé
	GrainDanger = 0.62, -- plus fort quand Moui te poursuit ou t'emporte
	GrainFps = 24, -- le grain change autant de fois par seconde
	Vignette = 0.24, -- coins assombris
	VignetteDanger = 0.12,
	Tremblement = 0.025, -- la lumière du film tremble un peu (transparence des coins)
	-- Bande de parasites qui descend l'écran de temps en temps ; en danger, elle revient sans
	-- arrêt et des lignes sautent.
	Bande = {
		Calme = 0.96, -- transparence
		Danger = 0.9,
		Haut = 0.3, -- hauteur (part de l'écran)
		Traverse = { 5, 1.6 }, -- secondes pour traverser l'écran (calme, danger)
		Pause = { 9, 0.3 }, -- secondes entre deux passages
		Saut = 0.1, -- en danger, chance par image de grain qu'une ligne saute
	},
	-- Pendant une poursuite, l'image se durcit (ajouté à l'étalonnage de Lighting).
	Danger = { Contrast = 0.12, Saturation = -0.2, TintColor = Color3.fromRGB(255, 226, 220) },
	-- Étalonnage de chaque lieu, ajouté à celui de Lighting (une nuance : le filtre reste le même
	-- partout), d'après la hauteur du regard.
	Ambiances = {
		Cave = {
			MinY = -100,
			Tint = Color3.fromRGB(238, 248, 240),
			Saturation = -0.04,
			Contrast = 0.03,
			Brightness = 0,
		},
		Rez = { MinY = -1, Tint = Color3.fromRGB(255, 255, 255), Saturation = 0, Contrast = 0, Brightness = 0 },
		Etage = { MinY = 12, Tint = Color3.fromRGB(255, 250, 241), Saturation = 0.02, Contrast = 0, Brightness = 0 },
		Grenier = {
			MinY = 25,
			Tint = Color3.fromRGB(244, 247, 255),
			Saturation = -0.05,
			Contrast = 0.02,
			Brightness = 0,
		},
		Parloir = { Tint = Color3.fromRGB(255, 249, 239), Saturation = 0.04, Contrast = 0, Brightness = 0 },
	},
	Glisse = 1.2, -- vitesse du passage d'un étalonnage à l'autre
	-- Rebond de la lampe torche : ce qu'elle éclaire renvoie un peu de lumière autour.
	Rebond = { Force = 0.55, Portee = 13, Recul = 1.4 },
	-- Lampe éteinte dans le noir, l'œil s'habitue : une lueur à peine visible autour de soi.
	Yeux = { Lente = 7, Vite = 0.6, Force = 0.16, Portee = 13, Couleur = Color3.fromRGB(150, 170, 200) },
	-- Lampes lointaines endormies (src/client/Lampes) : leur lumière et leurs ombres coûtent cher
	-- même derrière dix murs. Elles pâlissent sur Fondu studs avant de s'éteindre à Loin studs ;
	-- à un autre étage, à Etage studs. Elles ne grésillent qu'à moins de Gresille studs.
	Lampes = { Loin = 130, Fondu = 40, Etage = 50, FonduEtage = 15, Gresille = 80 },
	-- Halos dans la brume : cône de lumière sous chaque lampe, clair de lune des fenêtres.
	Halos = {
		Distance = 90, -- au-delà, le halo s'éteint (studs)
		Lampe = 0.95, -- transparence du cône des lampes (près de la lampe)
		Fenetre = 0.93,
		Longueur = 9,
	},
}

-- Pages de l'internat à collectionner (NoteService, NoteController, textes dans Shared/Pages).
Config.Pages = {
	Actif = true,
	Portee = 7, -- invite « Lire » (studs)
	Sauvegarde = 6, -- secondes après une page trouvée avant d'écrire le DataStore
	Magasin = "PagesInternat", -- nom du DataStore (une liste de numéros par joueur)
}

-- Orage (OrageService, OrageController) : des éclairs illuminent les fenêtres et l'internat,
-- et révèlent Moui une fraction de seconde ; le tonnerre couvre les pas des joueurs.
Config.Orage = {
	Actif = true,
	Premier = { 28, 45 }, -- secondes après le début de la partie (cinématique comprise) avant le 1er éclair
	Intervalle = { 35, 75 }, -- entre deux éclairs pendant la partie
	Parloir = { 45, 90 }, -- entre deux éclairs au parloir
	Tonnerre = { 0.5, 3 }, -- délai entre l'éclair et le tonnerre : orage proche → loin
	Couvre = 0.5, -- pendant le tonnerre, Moui entend les pas des joueurs moitié moins loin
	DureeCouvre = 3.5, -- secondes
	Revele = 75, -- Moui visible à moins de tant de studs : sa silhouette s'illumine
	Silhouette = 0.35, -- secondes
	Fenetre = 9, -- luminosité de la lumière des fenêtres au plus fort de l'éclair
	Ambiant = Color3.fromRGB(110, 120, 150), -- lueur de l'éclair dans tout l'internat (pic)
	-- Dehors (OrageController) : l'éclair tombe en néon (Shared/Foudre) derrière la fenêtre la
	-- plus proche (à moins de Proche studs), dans l'axe du regard au travers de la vitre (±Ecart
	-- radians), à Distance studs ; sinon autour de l'internat. La brume et les nuages
	-- s'illuminent (Ciel).
	Proche = 60,
	Distance = { 70, 115 },
	Ecart = 0.18,
	Autour = { 170, 230 },
	Hauteur = 170,
	Ciel = Color3.fromRGB(150, 160, 195),
	Nuages = { Couverture = 0.86, Densite = 0.62, Couleur = Color3.fromRGB(32, 34, 42) },
	Vitres = 110, -- l'éclair n'illumine que les fenêtres à moins de tant de studs
	Paliers = 14, -- nuances de l'éclair (l'image ne change qu'en passant de l'une à l'autre)
	-- Pluie dehors devant les fenêtres à moins de Portee studs (ParticleEmitter, image Pluie).
	Pluie = { Portee = 55, Debit = 70, Vitesse = 55 },
}

-- Événements de peur (FrissonService, FrissonController), une seule fois par partie chacun
-- (la porte : Porte.Max fois), jamais pendant une poursuite.
Config.Frisson = {
	Actif = true,
	Debut = 40, -- secondes de partie avant le premier événement
	Telephone = {
		Rayon = 28, -- un joueur passe à moins de tant de studs du téléphone (même étage)…
		Hasard = { 150, 260 }, -- … ou il sonne tout seul au bout de tant de secondes de partie
		Duree = 18, -- il sonne au plus tant de secondes (ou jusqu'à ce qu'on décroche)
		Portee = 7, -- invite « Décrocher » (studs)
		Bruit = 34, -- Moui entend la sonnerie à tant de studs (il vient voir)
	},
	Porte = {
		Max = 2, -- portes qui claquent toutes seules par partie
		Ecart = 70, -- secondes au moins entre deux
		Distance = { 7, 24 }, -- la porte est devant le joueur, à cette distance
		Calme = 35, -- Moui à plus de tant de studs du joueur
	},
	-- Frissons qu'on vit seul (FrissonController ; chacun les siens), un à la fois, choisis
	-- par Shared/Frissons : jamais avant Debut, seulement quand Moui fait sa ronde à plus de
	-- Calme studs, au moins Ecart secondes entre deux, avec une chance Chance par seconde
	-- quand tout s'y prête. Pour chacun : Max par partie, Poids (plus lourd = plus souvent
	-- choisi), Apres (pas avant tant de secondes de partie).
	Seul = { Ecart = 40, Chance = 0.08, Calme = 45 },
	Silhouette = {
		Max = 1, -- par partie et par joueur (chacun voit la sienne)
		Poids = 1,
		Distance = { 26, 70 }, -- au bout du couloir, à cette distance
		Duree = 11, -- elle disparaît au plus tard après tant de secondes…
		Regard = 1.1, -- … ou quand on se regarde depuis tant de secondes (sans os : dès 0,35 s)
		Approche = 16, -- … ou quand on s'approche à tant de studs
		Hauteur = 4.1, -- studs : la fillette (modèle « Fillette », tools/gen_fantome.py), environ 9 ans
		-- Elle est de trois quarts dos, puis sa tête se tourne lentement (Shared/Fantome).
		Tourne = { 58, 76 }, -- angle entre son corps et le joueur (degrés)
		Attente = 0.9, -- secondes immobile avant de bouger
		Vitesse = 26, -- de la tête, en moyenne (degrés par seconde)
		Penche = 17, -- la tête s'incline sur le côté quand elle regarde (degrés)
	},
	-- Les lampes devant soi s'éteignent une à une, de la plus loin à la plus proche, puis le
	-- noir, puis elles se rallument toutes ensemble.
	Lampes = {
		Max = 1,
		Poids = 1.2,
		Apres = 60,
		Portee = 46, -- lampes allumées devant soi, à moins de tant de studs
		Min = 3, -- au moins tant de lampes
		Nombre = 6, -- au plus tant de lampes
		Pas = 0.45, -- secondes entre deux lampes
		Noir = 2.4, -- secondes de noir avant qu'elles se rallument
	},
	-- Des coups frappés de l'intérieur d'une armoire (ou d'un casier) libre, tout près.
	Armoire = {
		Max = 2,
		Poids = 1,
		Distance = { 6, 15 }, -- l'armoire est à cette distance
		Approche = 4.5, -- les coups s'arrêtent net quand on s'approche à tant de studs
	},
	-- Une petite balle rouge sort d'un côté du couloir devant soi, rebondit, roule et s'arrête.
	Balle = {
		Max = 1,
		Poids = 1,
		Distance = { 10, 22 }, -- elle traverse le passage à cette distance devant soi
		Course = 7, -- studs de chaque côté au plus
		Duree = 3.4, -- secondes pour traverser
		Reste = 30, -- elle disparaît quand on ne la regarde plus, au plus tard après tant de s
	},
	-- Un souffle froid dans le cou quand on reste immobile : il s'arrête dès qu'on se retourne
	-- ou qu'on bouge.
	Souffle = {
		Max = 1,
		Poids = 0.8,
		Apres = 90,
		Immobile = 4, -- secondes sans bouger
		Tourne = 100, -- degrés : on s'est retourné
	},
	-- L'horloge arrêtée de la galerie des portraits sonne treize coups (FrissonService, pour
	-- tout le monde), une fois par partie ; Moui l'entend et vient voir.
	Horloge = {
		Hasard = { 170, 330 }, -- secondes de partie
		Coups = 13,
		Debut = 1.0, -- secondes avant le premier coup (le mécanisme se dégage)
		Ecart = 1.55, -- secondes entre deux coups (comme HorlogeCoups.ogg)
		Bruit = 40, -- Moui entend chaque coup à tant de studs
	},
}

-- Mode spectateur (SpectateController, Shared/Spectateur) : en cage ou dehors, on regarde
-- un coéquipier encore dans l'internat (caméra derrière lui, qu'on tourne à la souris, au
-- doigt ou au joystick ; sa vue s'il est caché).
Config.Spectateur = {
	Actif = true,
	Delai = 2.5, -- secondes en cage (ou dehors) avant de passer sur un coéquipier
	Distance = 7, -- la caméra se tient à tant de studs derrière lui
	Hauteur = 1.8, -- point visé au-dessus de son centre (sa tête)
	Inclinaison = -14, -- degrés : on le voit un peu d'en haut
	PitchMin = -65,
	PitchMax = 30,
	Sensibilite = 0.25, -- degrés par pixel de souris (ou de doigt)
	Manette = 160, -- degrés par seconde au joystick droit
	Suivi = 3, -- vitesse à laquelle la caméra revient derrière lui quand on ne la tourne pas
	Changement = 1.5, -- secondes avant de passer à un autre quand le coéquipier regardé est pris
}

-- Difficulté de la partie, votée au parloir sur le tableau « Quelle nuit ? » (LobbyService,
-- Shared/Difficulte). Égalité ou aucun vote : Defaut. Chaque niveau multiplie la vitesse, la
-- vue et l'ouïe de Moui, les paliers de sa colère (plus petit = plus tôt), la durée de la
-- lampe et le délai entre deux coupures de courant ; Piles, Reveils, Extincteurs, Epingles et Verres s'ajoutent
-- (ou s'enlèvent) aux nombres normaux (Config.Lampe.Paquets, Config.Reveil.Nombre,
-- Config.Verre.Nombre).
Config.Difficulte = {
	Actif = true,
	Defaut = "Normal",
	Ordre = { "Facile", "Normal", "Cauchemar" },
	VitesseMax = 20, -- Moui ne va jamais plus vite (le joueur qui court, à 21, lui échappe)
	Niveaux = {
		Facile = {
			Vitesse = 0.85, -- poursuite à 13,6 (un joueur qui marche, à 12, se fait rattraper)
			Vue = 0.8,
			Ouie = 0.75,
			Colere = 1.5, -- énervé après 6 min, fou de rage après 12 min
			Lampe = 1.5, -- la lampe tient 3 min 45
			Coupure = 1.5,
			Qte = 1.3, -- zone verte du groupe électrogène plus large
			Piles = 2,
			Reveils = 2,
			Extincteurs = 1,
			Epingles = 1,
			Verres = -1,
		},
		Normal = {
			Vitesse = 1,
			Vue = 1,
			Ouie = 1,
			Colere = 1,
			Lampe = 1,
			Coupure = 1,
			Qte = 1,
			Piles = 0,
			Reveils = 0,
			Extincteurs = 0,
			Epingles = 0,
			Verres = 0,
		},
		Cauchemar = {
			Vitesse = 1.1, -- poursuite à 17,6 (au plus 20 quand il est fou de rage)
			Vue = 1.2,
			Ouie = 1.25,
			Colere = 0.75, -- énervé après 3 min, fou de rage après 6 min
			Lampe = 0.7, -- la lampe tient 1 min 45
			Coupure = 0.7,
			Qte = 0.8, -- zone verte plus étroite
			Piles = -2,
			Reveils = -2,
			Extincteurs = -1,
			Epingles = -1,
			Verres = 2,
		},
	},
}

-- Badges Roblox (BadgesService). Chaque badge se crée sur create.roblox.com (page du jeu,
-- Engagement, Badges : 5 gratuits par jour, puis payants), puis son id se colle ici.
-- Id = 0 : badge pas encore créé, on ne le donne pas. Icônes : assets/badges/*.png
-- (python3 tools/gen_badges.py).
Config.Badges = {
	Actif = true,
	Magasin = "BadgesInternat", -- DataStore des compteurs (coéquipiers libérés)
	Liberations = 3, -- coéquipiers à libérer (en tout, sur toutes les parties) pour « Libérateur »
	Liste = {
		PremiereEvasion = {
			Id = 1198033985030866,
			Nom = "Première évasion",
			Description = "S'échapper de l'internat de Moui Barley pour la première fois.",
		},
		SansEgratignure = {
			Id = 1979872898874901,
			Nom = "Sans une égratignure",
			Description = "S'échapper sans que Moui t'ait attrapé une seule fois de la nuit.",
		},
		Liberateur = {
			Id = 3162198821526648,
			Nom = "Libérateur",
			Description = "Ouvrir la cage de 3 coéquipiers.",
		},
		NuitCauchemar = {
			Id = 1643913279290426,
			Nom = "Nuit de cauchemar",
			Description = "Gagner une partie en Cauchemar, toutes les provisions dehors.",
		},
		Archiviste = {
			Id = 839403584378638,
			Nom = "Archiviste",
			Description = "Retrouver les 8 pages de l'internat.",
		},
	},
}

-- Boutique de l'internat, « l'économat » (ShopService, ShopController, Shared/Boutique) :
-- fournitures payées en Robux (produits de développeur, créés sur create.roblox.com ou par
-- tools/create_products.py). En jeu, chaque produit est reconnu par son NOM (accents,
-- espaces et majuscules ignorés) : rien à coller ici. Id > 0 : force l'id du produit.
-- Un objet acheté est gardé (DataStore Magasin) jusqu'à ce qu'on l'utilise ; acheté au
-- moment où il sert (en cage, seconde chance), il est utilisé tout de suite.
-- Max : utilisations par joueur et par partie ; MaxEquipe : pour toute l'équipe.
Config.Boutique = {
	Actif = true,
	Magasin = "BoutiqueInternat", -- DataStore : objets gardés, achats déjà comptés, parrainage
	-- Rayons de la fenêtre (onglets), dans l'ordre ; chaque article dit le sien.
	Rayons = {
		{ Cle = "Evasion", Nom = "ÉVASION" },
		{ Cle = "Discretion", Nom = "DISCRÉTION" },
		{ Cle = "Outils", Nom = "OUTILS" },
	},
	Articles = {
		{
			Cle = "PassePartout",
			Nom = "Passe-partout",
			Rayon = "Evasion",
			Prix = 25, -- prix conseillé à la création du produit (le vrai prix vient de Roblox)
			Max = 2,
			Description = "Ouvre ta propre cage : tu t'évades tout seul.",
		},
		{
			Cle = "Trousseau",
			Nom = "Trousseau du surveillant",
			Rayon = "Evasion",
			Prix = 75,
			MaxEquipe = 1,
			Description = "Ouvre toutes les cages d'un coup, même la tienne.",
		},
		{
			Cle = "Medaille",
			Nom = "Médaille porte-bonheur",
			Rayon = "Evasion",
			Prix = 35,
			Max = 1,
			Description = "Si Moui t'attrape, tu lui glisses entre les mains.",
		},
		{
			Cle = "Chaussons",
			Nom = "Chaussons de feutre",
			Rayon = "Discretion",
			Prix = 20,
			Max = 2,
			Description = "Une minute de pas feutrés : Moui t'entend à peine.",
		},
		{
			Cle = "Sels",
			Nom = "Sels revigorants",
			Rayon = "Discretion",
			Prix = 15,
			Max = 3,
			Description = "Tu cours sans t'essouffler pendant 20 secondes.",
		},
		{
			Cle = "Reveil",
			Nom = "Réveil remonté",
			Rayon = "Discretion",
			Prix = 15,
			Max = 3,
			Description = "Un réveil en main, à lancer pour attirer Moui.",
		},
		{
			Cle = "Piles",
			Nom = "Piles neuves",
			Rayon = "Outils",
			Prix = 15,
			Max = 3,
			Description = "Lampe rechargée à fond, et des piles en réserve.",
		},
		{
			Cle = "Fusible",
			Nom = "Fusible neuf",
			Rayon = "Outils",
			Prix = 15,
			MaxEquipe = 2,
			Description = "Le courant revient tout de suite, sans le groupe.",
		},
		{
			Cle = "Plan",
			Nom = "Plan de l'internat",
			Rayon = "Outils",
			Prix = 20,
			MaxEquipe = 2,
			Description = "Clé, provisions et sortie brillent 20 s pour tous.",
		},
	},
	-- Effets qui durent (secondes) ; Feutre : bruit des pas multiplié par ce facteur.
	Effets = { Chaussons = 60, Sels = 20, Plan = 20 },
	Feutre = 0.25,
	MedailleEtourdi = 4, -- la médaille sauve : Moui ignore tout le monde pendant ce temps (s)
	-- Tout le monde attrapé : pendant Sursis secondes (avant l'écran de défaite), chacun peut
	-- ouvrir toutes les cages (trousseau) ou la sienne (passe-partout). Moui reste figé.
	Sursis = 12,
	Etourdi = 8, -- après une seconde chance ou un trousseau, Moui ignore tout le monde (s)
	Delai = 0.6, -- secondes au moins entre deux demandes d'un joueur
	Relire = 300, -- secondes entre deux lectures de la liste des produits du jeu
	-- Parrainage (système officiel de Roblox : SocialService:PromptGameInvite, puis
	-- GetJoinData().ReferredByPlayerId) : l'invité et celui qui l'a invité reçoivent chacun
	-- Nombre × Cadeau, une seule fois par invité (au plus Max invités récompensés).
	Parrainage = { Actif = true, Cadeau = "PassePartout", Nombre = 1, Max = 20 },
	-- Aimer le jeu ou le mettre en favori : seulement demandé, JAMAIS récompensé (les règles
	-- de Roblox l'interdisent, et un pouce ne se vérifie pas).
	Rappel = 4, -- secondes après le retour au parloir de la 1re partie : note « pouce vers le haut »
}

-- Panneau d'administration (AdminService, actions dans Shared/Admin) : donner des objets, se
-- déplacer, régler Moui et la partie, pour tester. En ligne : le propriétaire du jeu, et les
-- comptes d'Invites. Dans Studio : tout le monde (seuls ceux qui modifient le jeu l'ouvrent).
-- C'est le serveur qui vérifie, à chaque demande.
Config.Admin = {
	Actif = true,
	Invites = {} :: { number }, -- UserId d'autres personnes qui ont droit au panneau
	Delai = 0.12, -- secondes au moins entre deux demandes
	Etourdir = 20, -- secondes
	Aveugler = 8,
	AppelRayon = 400, -- « Attire Moui ici » : il l'entend de partout
}

return Config
