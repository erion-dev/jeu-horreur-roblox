-- Difficulté votée au parloir (src/shared/Difficulte.luau). Lancer : lune run dev/tests/difficulte.test.luau
local Check = require("./lib/check")
local load = require("./lib/load")

local Config = load("src/shared/Config.luau")
local Difficulte = load("src/shared/Difficulte.luau")
local check, near = Check.check, Check.near
local D = Config.Difficulte

-- Réglages : trois niveaux complets, du plus facile au plus dur.
check("trois niveaux dans l'ordre", #D.Ordre == 3 and D.Ordre[1] == "Facile" and D.Ordre[3] == "Cauchemar")
check("défaut connu", D.Niveaux[D.Defaut] ~= nil)
local keys = {
	"Vitesse",
	"Vue",
	"Ouie",
	"Colere",
	"Lampe",
	"Coupure",
	"Qte",
	"Piles",
	"Reveils",
	"Extincteurs",
	"Epingles",
	"Verres",
}
for _, name in D.Ordre do
	local level = D.Niveaux[name]
	local complete = level ~= nil
	for _, key in keys do
		complete = complete and typeof(level[key]) == "number"
	end
	check(`niveau {name} complet`, complete)
end
local easy, normal, hard = D.Niveaux.Facile, D.Niveaux.Normal, D.Niveaux.Cauchemar
check("Normal ne change rien", normal.Vitesse == 1 and normal.Vue == 1 and normal.Ouie == 1 and normal.Piles == 0)
check("Facile plus doux", easy.Vitesse < 1 and easy.Vue < 1 and easy.Ouie < 1 and easy.Colere > 1 and easy.Lampe > 1)
check("Cauchemar plus dur", hard.Vitesse > 1 and hard.Vue > 1 and hard.Ouie > 1 and hard.Colere < 1 and hard.Lampe < 1)

-- Toujours de quoi jouer : piles, réveils, au moins une bande de verre ; un QTE faisable.
for _, name in D.Ordre do
	local level = D.Niveaux[name]
	check(`{name} : des piles`, Difficulte.count(Config.Lampe.Paquets, level, "Piles") >= 2)
	check(`{name} : des réveils`, Difficulte.count(Config.Reveil.Nombre, level, "Reveils") >= 2)
	check(`{name} : du verre`, Difficulte.count(Config.Verre.Nombre, level, "Verres") >= 1)
	local narrow = Config.Generateur.Zones[#Config.Generateur.Zones] * level.Qte
	check(`{name} : zone verte du générateur jouable`, narrow >= 0.08 and narrow <= 0.4, tostring(narrow))
end

-- Vitesse : le joueur qui court échappe toujours à Moui, même fou de rage en Cauchemar.
local chase = Config.Moui.Speeds.Poursuite
for _, name in D.Ordre do
	local level = D.Niveaux[name]
	for anger = 1, #Config.Colere.Vitesse do
		local speed = Difficulte.speed(D, chase * Config.Colere.Vitesse[anger], level)
		check(`{name}, colère {anger} : plus lent qu'un joueur qui court`, speed < Config.SprintSpeed)
	end
end
check("Facile : il rattrape quand même un joueur qui marche", chase * easy.Vitesse > Config.WalkSpeed)
near("Cauchemar plafonné", Difficulte.speed(D, chase * 1.2, hard), D.VitesseMax)
near("Facile non plafonné", Difficulte.speed(D, chase, easy), chase * easy.Vitesse)
near("ronde normale inchangée", Difficulte.speed(D, Config.Moui.Speeds.Ronde, normal), Config.Moui.Speeds.Ronde)

-- Noms.
check("nom inconnu → défaut", Difficulte.name(D, "Impossible") == D.Defaut)
check("nil → défaut", Difficulte.name(D, nil) == D.Defaut and Difficulte.level(D, nil) == normal)
check("nom connu gardé", Difficulte.name(D, "Cauchemar") == "Cauchemar" and Difficulte.level(D, "Facile") == easy)

-- Vote.
local function winner(votes)
	local w = Difficulte.tally(D, votes)
	return w
end
check("aucun vote → Normal", winner({}) == "Normal")
check("votes vides → Normal", winner({ nil, false, "?" } :: any) == "Normal")
check("seul en Cauchemar", winner({ "Cauchemar" }) == "Cauchemar")
check("majorité Facile", winner({ "Facile", "Facile", "Cauchemar" }) == "Facile")
check("majorité Cauchemar", winner({ "Cauchemar", "Normal", "Cauchemar", "Facile" }) == "Cauchemar")
check("égalité Facile / Cauchemar → Normal", winner({ "Facile", "Cauchemar" }) == "Normal")
check("égalité à trois → Normal", winner({ "Facile", "Normal", "Cauchemar" }) == "Normal")
check("égalité Cauchemar / Normal → Normal", winner({ "Cauchemar", "Normal" }) == "Normal")
check("2 contre 1 contre 1", winner({ "Cauchemar", "Cauchemar", "Facile", "Normal" }) == "Cauchemar")
local _, counts = Difficulte.tally(D, { "Facile", "Cauchemar", "Cauchemar", "Bidon" })
check("compte des voix", counts.Facile == 1 and counts.Normal == 0 and counts.Cauchemar == 2)

-- Nombres d'objets.
check("jamais négatif", Difficulte.count(1, { Piles = -5 } :: any, "Piles") == 0)
check("clé absente : base", Difficulte.count(4, {} :: any, "Piles") == 4)

Check.finish("Difficulté")
