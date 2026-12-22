--[[
	Panneau d'administration (src/shared/Admin.luau, AdminService, AdminController) : qui y a
	droit, la liste des boutons, puis chaque bouton essayé dans une fausse partie en ligne où
	Alice possède le jeu et Bob est un joueur ordinaire.
	  lune run dev/tests/admin.test.luau
]]

local roblox = require("@lune/roblox")

local Check = require("./lib/check")
local Partie = require("./lib/partie")
local load = require("./lib/load")
local check = Check.check
local Vector3 = roblox.Vector3

local Admin = load("src/shared/Admin.luau")
local Plan = load("src/server/Map/Plan.luau")
local Regles = load("src/shared/Config.luau")

---------------------------------------------------------------------------------------
-- Module pur

do
	local C = { Actif = true, Invites = { 77 } }
	check("le propriétaire a droit au panneau", Admin.allowed(C, 5, 5, false))
	check("un invité aussi", Admin.allowed(C, 77, 5, false))
	check("personne d'autre", not Admin.allowed(C, 6, 5, false))
	check("jeu d'un groupe : personne par défaut", not Admin.allowed(C, 6, nil, false))
	check("dans Studio : tout le monde", Admin.allowed(C, 6, 5, true))
	check("coupé : personne", not Admin.allowed({ Actif = false, Invites = {} }, 5, 5, true))
end

local ACTIONS = Admin.actions(Regles.Boutique.Articles)
do
	local seen, perTab = {}, {}
	for _, a in ACTIONS do
		check(`bouton unique : {a.Cle}`, not seen[a.Cle])
		seen[a.Cle] = true
		perTab[a.Onglet] = (perTab[a.Onglet] or 0) + 1
		check(`« {a.Nom} » a un détail court`, utf8.len(a.Detail) > 2 and utf8.len(a.Detail) <= 38, a.Detail)
	end
	for _, tab in Admin.Tabs do
		local n = perTab[tab.Cle] or 0
		check(`l'onglet {tab.Nom} tient dans sa grille`, n > 0 and n <= Admin.PerTab, tostring(n))
		perTab[tab.Cle] = nil
	end
	check("aucun bouton sans onglet", next(perTab) == nil)
	for _, article in Regles.Boutique.Articles do
		check(`{article.Nom} peut être donné`, seen["Stock:" .. article.Cle] == true)
	end
	check("clé inconnue", Admin.find(ACTIONS, "Robux") == nil and Admin.find(ACTIONS, 12) == nil)
	for _, place in Admin.Places do
		local found = false
		for _, p in Plan.Patrol do
			found = found or (p[1] == place.Point[1] and p[2] == place.Point[2] and (p[3] or 1) == place.Point[3])
		end
		check(`{place.Nom} : point de la ronde, donc sans meuble`, found)
		local room = Plan.roomAt(place.Point[1], place.Point[2], Plan.Levels[place.Point[3]].Y + 1)
		check(`{place.Nom} : bonne pièce`, room == place.Cle, tostring(room))
	end
end

do
	local a, b = { UserId = 1 }, { UserId = 2 }
	check("moi", Admin.targets("Moi", a, { a, b })[1] == a)
	check("tous", #Admin.targets("Tous", a, { a, b }) == 2)
	check("un joueur", Admin.targets(2, a, { a, b })[1] == b)
	check("un absent", Admin.targets(3, a, { a, b }) == nil)
	check("n'importe quoi", Admin.targets({}, a, { a, b }) == nil and Admin.targets("Bob", a, { a, b }) == nil)
end

---------------------------------------------------------------------------------------
-- En ligne, sur le serveur d'un groupe : Alice (1001) possède le jeu.

local jeu = Partie.new({ studio = false, creator = 1001, privateServer = "groupe" })
local sim = jeu.sim
local alice, bob = jeu:entrer("Alice", "Bob")
local Config = sim:config()
local function attr(name: string): any
	return sim.workspace:GetAttribute(name)
end
-- Appuie sur un bouton → (réussi, texte) de la réponse du serveur.
local function faire(key: any, value: any?): (boolean, string)
	sim:run(Config.Admin.Delai + 0.05)
	sim:send(alice, "Admin", "Faire", key, value or "Moi")
	sim:run(0.3)
	local m = sim:received(alice, "Admin", "Note")
	return m ~= nil and m[4] == true, m and tostring(m[3]) or "rien"
end
local function reussi(name: string, key: string, value: any?)
	local ok, text = faire(key, value)
	check(name, ok, text)
end
local function refuse(name: string, key: string, value: any?)
	local ok, text = faire(key, value)
	check(name, not ok, text)
end
local function stock(player: any): string
	return player:GetAttribute("Stock") or ""
end

check("Alice voit le panneau", alice:GetAttribute("Admin") == true)
check("Bob ne le voit pas", bob:GetAttribute("Admin") == nil)

-- Au parloir : les fournitures se donnent, pas les objets.
reussi("un passe-partout pour moi", "Stock:PassePartout")
check("dans mon stock", string.find(stock(alice), "PassePartout=1", 1, true) ~= nil, stock(alice))
reussi("un trousseau pour Bob", "Stock:Trousseau", bob.UserId)
check("dans son stock", string.find(stock(bob), "Trousseau=1", 1, true) ~= nil, stock(bob))
check("Bob est prévenu", (sim:received(bob, "Admin", "Recu") or {})[3] ~= nil)
reussi("tout pour tout le monde", "ToutStock", "Tous")
check("Bob a 6 trousseaux", string.find(stock(bob), "Trousseau=6", 1, true) ~= nil, stock(bob))
check("enregistré", sim.stores[Config.Boutique.Magasin] ~= nil)
refuse("pas d'extincteur au parloir", "Extincteur")
check("offrir ne fait pas une partie de test", attr("PartieTest") == nil)

-- Bob triche avec son client : le serveur ne l'écoute pas.
bob:SetAttribute("Admin", true)
sim:send(bob, "Admin", "Faire", "Stock:Medaille", "Moi")
sim:send(bob, "Admin", "Faire", "Victoire", "Moi")
sim:run(0.5)
check("Bob n'obtient rien", string.find(stock(bob), "Medaille=5", 1, true) ~= nil, stock(bob))
check("ni réponse", sim:received(bob, "Admin", "Note") == nil)

check("la partie commence", jeu:commencer({ alice, bob }))
check("partie normale au début", attr("PartieTest") == nil)
-- Des demandes qui ne veulent rien dire.
sim:send(alice, "Admin", "Faire", "Stock:Robux", "Moi")
sim:send(alice, "Admin", "Faire", nil, nil)
sim:send(alice, "Admin", 12, {}, {})
refuse("un joueur qui n'existe pas", "Extincteur", 424242)
refuse("un joueur absurde", "Extincteur", 0 / 0)

-- Objets.
reussi("extincteur", "Extincteur")
check("en main", alice:GetAttribute("ExtincteurEnMain") == true)
check("c'est maintenant une partie de test", attr("PartieTest") == true)
refuse("pas un réveil en plus", "Reveil")
reussi("réveil pour Bob", "Reveil", bob.UserId)
check("dans sa main", bob:GetAttribute("ReveilEnMain") == true)
reussi("piles", "Piles")
reussi("épingle", "Epingle")
check("épingle en poche", alice:GetAttribute("Epingles") == 1)
reussi("la clé", "Cle")
check("Alice porte la clé", alice:GetAttribute("Cle") ~= nil)
refuse("une seule clé", "Cle", bob.UserId)
reussi("une provision", "Nourriture", bob.UserId)
check("Bob la porte", bob:GetAttribute("Nourriture") == 1)
reussi("médaille", "Effet:Medaille")
check("au cou", alice:GetAttribute("Medaille") == true)
alice:SetAttribute("Medaille", nil)
reussi("chaussons", "Effet:Chaussons", "Tous")
reussi("sels", "Effet:Sels")
local avant = alice:GetAttribute("Epingles")
sim:send(alice, "Admin", "Faire", "Epingle", "Moi")
sim:send(alice, "Admin", "Faire", "Epingle", "Moi")
sim:run(0.3)
check("deux demandes d'un coup : une seule compte", alice:GetAttribute("Epingles") == avant + 1)

-- Lieux et déplacements.
local MapService = jeu:service("MapService")
for _, place in Admin.Places do
	local ok, text = faire("Lieu:" .. place.Cle)
	local feet = sim:feet(alice)
	local room = MapService.GetRoomAt(feet + Vector3.new(0, 1, 0))
	check(`aller : {place.Nom}`, ok and room == place.Cle, `{text} {room} {feet}`)
	check(`{place.Nom} : les pieds au sol`, math.abs(feet.Y - Plan.Levels[place.Point[3]].Y) < 0.6, tostring(feet))
end
reussi("tout le monde au réfectoire", "Lieu:Refectoire", "Tous")
local ecart = (sim:feet(alice) - sim:feet(bob)).Magnitude
check("sans se rentrer dedans", ecart > 0.9 and ecart < 8, tostring(ecart))
reussi("Alice au hall", "Lieu:Hall")
reussi("faire venir Bob", "Venir", bob.UserId)
check("il est là", (sim:feet(alice) - sim:feet(bob)).Magnitude < 4)
reussi("Bob à la chapelle", "Lieu:Chapelle", bob.UserId)
reussi("aller le voir", "Aller", bob.UserId)
check("à côté de lui", (sim:feet(alice) - sim:feet(bob)).Magnitude < 4)
refuse("pas soi-même", "Aller", "Moi")
refuse("pas tout le monde à la fois", "Aller", "Tous")
-- Caché, on sort d'abord de sa cachette.
local cachette = jeu:invite("EntreeCachette")
if jeu:faire(bob, cachette) and bob:GetAttribute("Cache") then
	reussi("déplacer un joueur caché", "Lieu:Hall", bob.UserId)
	check("il n'est plus caché", bob:GetAttribute("Cache") == nil)
	check("et il est au hall", MapService.GetRoomAt(sim:feet(bob) + Vector3.new(0, 1, 0)) == "Hall")
else
	check("Bob se cache", false)
end

-- Cage.
reussi("Bob en cage", "Cage", bob.UserId)
check("prisonnier", bob:GetAttribute("Etat") == "Prisonnier")
check("il a lâché sa provision", (bob:GetAttribute("Nourriture") or 0) == 0)
refuse("un prisonnier ne se déplace pas", "Lieu:Hall", bob.UserId)
reussi("aller le voir en cage", "Aller", bob.UserId)
sim:run(3)
check("il reste en cage", bob:GetAttribute("Etat") == "Prisonnier")
reussi("libérer Bob", "Liberer", bob.UserId)
check("libre", bob:GetAttribute("Etat") == nil)
refuse("déjà libre", "Liberer", bob.UserId)

-- Moui.
local moui = jeu.moui
reussi("figer Moui", "Figer")
check("figé", moui:GetAttribute("Fige") == true)
refuse("figé, il n'entend rien", "Attirer")
jeu:service("MouiService").Calm(0)
sim:teleport(bob, Vector3.new(-26, 0, 24)) -- couloir sud, bien en vue
sim:teleport(alice, Vector3.new(-54, 0, -44))
jeu:placer(Vector3.new(-30, 0, 24))
sim:face(bob, Vector3.new(-50, 0, 24))
local place = jeu:pieds()
sim:run(4)
check("il ne bouge plus", (jeu:pieds() - place).Magnitude < 0.5, tostring(jeu:pieds()))
check("et n'attrape personne", bob:GetAttribute("Etat") == nil)
reussi("Bob invisible", "Invisible", bob.UserId)
reussi("Moui repart", "Figer")
check("plus figé", moui:GetAttribute("Fige") == nil)
jeu:placer(Vector3.new(-30, 0, 24))
for _ = 1, 8 do
	jeu:placer(sim:feet(bob) + Vector3.new(-3, 0, 0))
	sim:run(0.5)
end
check("invisible : il passe à côté sans l'attraper", bob:GetAttribute("Etat") == nil)
reussi("Bob de nouveau visible", "Invisible", bob.UserId)
check("attribut retiré", bob:GetAttribute("Invisible") == nil)
check("visible : il l'attrape", jeu:attraper(bob))
reussi("libérer des bras de Moui", "Liberer", bob.UserId)
check("lâché", bob:GetAttribute("Etat") == nil)
reussi("étourdir", "Etourdir")
reussi("colère", "Colere")
sim:run(0.5)
check("niveau 2", moui:GetAttribute("Colere") == 2)
reussi("colère encore", "Colere")
reussi("et retour au calme", "Colere")
sim:run(0.5)
check("niveau 1", moui:GetAttribute("Colere") == 1)
reussi("attirer", "Attirer")
reussi("aveugler", "Aveugler")
check("aveugle", moui:GetAttribute("Etat") == "Aveugle")
jeu:service("MouiService").Calm(3600)

-- Partie.
local allume = attr("Courant") ~= false
reussi("courant", "Courant")
check("changé", (attr("Courant") ~= false) ~= allume)
reussi("courant encore", "Courant")
check("revenu", (attr("Courant") ~= false) == allume)
local vues = 0
for _ = 1, #Config.Consignes.Liste + 1 do
	reussi("règle suivante", "Consigne")
	vues += if attr("Consigne") then 1 else 0
end
check("toutes les règles, puis une nuit ordinaire", vues == #Config.Consignes.Liste, tostring(vues))
reussi("code du coffre", "Coffre")
check("trois chiffres", string.match(attr("CoffreCode") or "", "^%d%d%d$") ~= nil, attr("CoffreCode"))
sim:teleport(alice, Vector3.new(-54, 0, -44))
reussi("le plan", "Plan")
reussi("la sortie", "Sortie")
check("ouverte", attr("SortieOuverte") == true)
refuse("déjà ouverte", "Sortie")
reussi("limites de l'économat", "Limites")

-- Grade d'essai : rien d'enregistré.
local points = alice:GetAttribute("Points") or 0
reussi("grade d'essai", "Grade")
check("grade 2", alice:GetAttribute("Grade") == 2, tostring(alice:GetAttribute("Grade")))
for _ = 3, #Config.Bulletin.Grades do
	faire("Grade")
end
check("dernier grade", alice:GetAttribute("Grade") == #Config.Bulletin.Grades)
reussi("puis le vrai", "Grade")
check("ses vrais points", alice:GetAttribute("Points") == points)

-- Fin forcée : le bulletin se montre, rien n'est gagné.
reussi("gagner", "Victoire")
sim:run(1)
local bulletin = sim:received(alice, "Bulletin", "Bulletin")
check("le bulletin s'affiche", bulletin ~= nil)
check("il dit que c'est un essai", bulletin ~= nil and string.find(bulletin[3].Conseil, "test", 1, true) ~= nil)
refuse("la partie est finie", "Extincteur")
check(
	"retour au parloir",
	sim:untilTrue(40, function()
		return attr("Phase") ~= "Partie"
	end)
)
sim:run(1)
check("les points n'ont pas bougé", alice:GetAttribute("Points") == points)
check("Bob non plus", (bob:GetAttribute("Points") or 0) == 0)

-- La partie d'après compte de nouveau, sauf si quelqu'un y entre invisible.
check("une autre partie", jeu:commencer({ alice, bob }))
check("elle compte", attr("PartieTest") == nil)
check("Moui n'est plus figé", jeu.moui:GetAttribute("Fige") == nil)
reussi("perdre", "Defaite")
check(
	"retour au parloir",
	sim:untilTrue(40, function()
		return attr("Phase") ~= "Partie"
	end)
)
sim:run(1)
reussi("invisible dès le parloir", "Invisible")
check("le parloir n'est pas une partie", attr("PartieTest") == nil)
check("troisième partie", jeu:commencer({ alice, bob }))
check("partie de test dès le début", attr("PartieTest") == true)

check("aucune erreur", #sim.errors == 0, sim.errors[1])

Check.finish("Panneau d'administration")
