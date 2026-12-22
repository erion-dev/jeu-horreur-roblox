--[[
	Panneau d'administration : qui y a droit, et la liste de ses boutons. Module pur, sans
	require ni service (dev/tests/admin.test.luau) ; le serveur (AdminService) exécute, le client
	(AdminController) dessine d'après la même liste.

	  Admin.allowed(C, userId, createur, studio) → a-t-il droit au panneau ? (createur : UserId du
	    propriétaire du jeu, nil si le jeu appartient à un groupe)
	  Admin.actions(articles) → tous les boutons, dans l'ordre (une fourniture de l'économat = un
	    bouton « Stock:<clé> », un lieu = « Lieu:<clé> »)
	  Admin.find(actions, clé) → le bouton, ou nil (tout ce qui vient d'un client passe par là)
	  Admin.targets(value, me, players) → joueurs visés par « Moi », « Tous » ou un UserId ; nil si
	    la demande ne veut rien dire
]]

local Admin = {}

export type Action = {
	Cle: string,
	Onglet: string,
	Nom: string,
	Detail: string,
	Joueur: boolean, -- vise le joueur choisi en haut (sinon : toute la partie)
	Partie: boolean, -- seulement pendant une partie, dans l'internat
	Test: boolean, -- rend la partie « de test » : ni bons points ni badges
	Point: { number }?, -- lieu : x, z, étage de Plan.Levels
}

Admin.PerTab = 12 -- cases d'un onglet, au plus

Admin.Tabs = {
	{ Cle = "Fournitures", Nom = "FOURNITURES", Joueur = true },
	{ Cle = "Objets", Nom = "OBJETS", Joueur = true },
	{ Cle = "Joueur", Nom = "JOUEUR", Joueur = true },
	{ Cle = "Lieux", Nom = "LIEUX", Joueur = true },
	{ Cle = "Moui", Nom = "MOUI", Joueur = false },
	{ Cle = "Partie", Nom = "PARTIE", Joueur = false },
}

-- Endroits où arriver : des points de la ronde de Moui (Plan.Patrol), donc sans meuble.
Admin.Places = {
	{ Cle = "Hall", Nom = "Hall", Detail = "La grande porte", Point = { -64, 44, 1 } },
	{ Cle = "Bureau", Nom = "Bureau", Detail = "Surveillant, tableau à clés", Point = { -26, 42, 1 } },
	{ Cle = "Refectoire", Nom = "Réfectoire", Detail = "Rez-de-chaussée", Point = { -10, 0, 1 } },
	{ Cle = "ChambreFroide", Nom = "Chambre froide", Detail = "Le sac de provisions", Point = { 64, 44, 1 } },
	{ Cle = "Retenue", Nom = "Salle de retenue", Detail = "Rez-de-chaussée", Point = { 45, 0, 1 } },
	{ Cle = "Infirmerie", Nom = "Infirmerie", Detail = "Le lit de Moui", Point = { 63, 2, 1 } },
	{ Cle = "DortoirA", Nom = "Dortoir A", Detail = "Rez-de-chaussée", Point = { -54, -44, 1 } },
	{ Cle = "Bibliotheque", Nom = "Bibliothèque", Detail = "1er étage", Point = { -54, 0, 2 } },
	{ Cle = "Chapelle", Nom = "Chapelle", Detail = "1er étage", Point = { 18, 0, 2 } },
	{ Cle = "BureauDirecteur", Nom = "Bureau du directeur", Detail = "Le coffre", Point = { -26, 42, 2 } },
	{ Cle = "Grenier", Nom = "Grenier", Detail = "Tout en haut", Point = { 56, -46, 3 } },
	{ Cle = "Chaufferie", Nom = "Chaufferie", Detail = "Le groupe électrogène", Point = { 4, 46, 4 } },
}

local OBJECTS = {
	{ "Extincteur", "Extincteur", "Dans la main" },
	{ "Reveil", "Réveil", "Dans la main" },
	{ "Piles", "Piles", "Lampe pleine, un paquet en poche" },
	{ "Epingle", "Épingle", "Pour crocheter sa cage" },
	{ "Cle", "Clé de la sortie", "Si personne ne la porte" },
	{ "Nourriture", "Provision", "Une de celles de la partie" },
	{ "Effet:Medaille", "Médaille au cou", "Empêche une capture" },
	{ "Effet:Chaussons", "Chaussons aux pieds", "Pas étouffés, un moment" },
	{ "Effet:Sels", "Bouffée de sels", "Endurance pleine, un moment" },
}

local PLAYER = {
	{ "Liberer", "Libérer", "De sa cage, ou des bras de Moui" },
	{ "Cage", "Mettre en cage", "Tout de suite, sans Moui" },
	{ "Invisible", "Invisible", "Moui ne le voit ni ne l’entend" },
	{ "Venir", "Faire venir", "Le joueur arrive près de toi" },
	{ "Aller", "Aller le voir", "Tu arrives près de lui" },
	{ "Grade", "Grade d’essai", "Le suivant, sans rien enregistrer" },
}

local MOUI = {
	{ "Figer", "Figer Moui", "Il ne bouge plus" },
	{ "Etourdir", "Étourdir", "Il ignore tout le monde, un moment" },
	{ "Aveugler", "Aveugler", "Comme un jet d’extincteur" },
	{ "Attirer", "Attirer ici", "Il vient voir là où tu es" },
	{ "Colere", "Colère", "Niveau suivant" },
}

local GAME = {
	{ "Courant", "Courant", "Coupe ou remet la lumière" },
	{ "Consigne", "Règle de la nuit", "La suivante" },
	{ "Coffre", "Code du coffre", "Montré à toute l’équipe" },
	{ "Sortie", "Ouvrir la sortie", "Sans la clé" },
	{ "Plan", "Plan de l’internat", "Objectifs visibles à travers les murs" },
	{ "Victoire", "Gagner", "Écran de victoire, puis parloir" },
	{ "Defaite", "Perdre", "Écran de défaite, puis parloir" },
}

function Admin.allowed(C: any, userId: number, creator: number?, studio: boolean): boolean
	if not C.Actif then
		return false
	end
	return studio or userId == creator or table.find(C.Invites, userId) ~= nil
end

function Admin.actions(articles: { any }): { Action }
	local list: { Action } = {}
	local function add(tab: string, key: string, name: string, detail: string, more: { [string]: any }?)
		local action: any = {
			Cle = key,
			Onglet = tab,
			Nom = name,
			Detail = detail,
			Joueur = false,
			Partie = true,
			Test = true,
		}
		for field, value in (more or {}) :: { [string]: any } do
			action[field] = value
		end
		table.insert(list, action)
	end
	-- Offrir une fourniture ne change rien à la partie en cours : elle va dans le stock du joueur.
	local gift = { Joueur = true, Partie = false, Test = false }
	for _, a in articles do
		add("Fournitures", "Stock:" .. a.Cle, a.Nom, "+1 dans le stock", gift)
	end
	add("Fournitures", "ToutStock", "Tout donner", "+5 de chaque", gift)
	add(
		"Fournitures",
		"Limites",
		"Limites à zéro",
		"Tout resservir dans la partie",
		{ Partie = false } -- (elle vise la partie, mais ne gêne pas au parloir)
	)
	for _, o in OBJECTS do
		add("Objets", o[1], o[2], o[3], { Joueur = true })
	end
	for _, o in PLAYER do
		local anywhere = o[1] == "Grade" or o[1] == "Invisible"
		add("Joueur", o[1], o[2], o[3], { Joueur = true, Partie = not anywhere, Test = o[1] ~= "Grade" })
	end
	for _, p in Admin.Places do
		add("Lieux", "Lieu:" .. p.Cle, p.Nom, p.Detail, { Joueur = true, Point = p.Point })
	end
	for _, o in MOUI do
		add("Moui", o[1], o[2], o[3])
	end
	for _, o in GAME do
		add("Partie", o[1], o[2], o[3])
	end
	return list
end

function Admin.find(actions: { Action }, key: unknown): Action?
	if typeof(key) ~= "string" then
		return nil
	end
	for _, action in actions do
		if action.Cle == key then
			return action
		end
	end
	return nil
end

function Admin.targets(value: unknown, me: any, players: { any }): { any }?
	if value == "Moi" then
		return { me }
	elseif value == "Tous" then
		return table.clone(players)
	elseif typeof(value) == "number" then
		for _, player in players do
			if player.UserId == value then
				return { player }
			end
		end
	end
	return nil
end

return Admin
