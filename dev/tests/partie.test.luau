--[[
	Fausses parties complètes dans le simulateur (dev/tests/lib/moteur.luau) avec le vrai
	serveur : parloir, départ, capture, cage, libération, cachette, défaite, victoire.
	  lune run dev/tests/partie.test.luau
]]

local roblox = require("@lune/roblox")

local Check = require("./lib/check")
local Partie = require("./lib/partie")
local check = Check.check
local Vector3 = roblox.Vector3

local jeu = Partie.new({
	avant = function(_, Config)
		Config.Boutique.Actif = false -- (pas de seconde chance ici : boutique.test)
	end,
})
local sim = jeu.sim
local alice, bob = jeu:entrer("Alice", "Bob")
check("arrivée au parloir", alice:GetAttribute("Etat") == "Attente" and alice.Character ~= nil)

check("la partie commence, Moui se réveille", jeu:commencer({ alice, bob }))
check("les joueurs sont dans l'internat", alice:GetAttribute("Etat") == nil and sim:feet(alice).Z > -100)

local MouiService = jeu:service("MouiService")
local HideService = jeu:service("HideService")

-- Capture, cage, libération par un ami.
check("Moui attrape Alice", jeu:attraper(alice))
check("Alice finit en cage", jeu:enCage(alice))
MouiService.Calm(3600)
local porte = jeu:invite("PorteCage", function(p)
	return p:GetAttribute("Active")
end)
check("sa cage a son invite", porte ~= nil)
check("Bob ouvre la cage", porte ~= nil and jeu:faire(bob, porte))
check("Alice est libre", alice:GetAttribute("Etat") == nil and sim:received(alice, "Partie", "Libere") ~= nil)

-- Cachette : dedans, Moui ne la voit pas ; il l'ouvre s'il l'a vue entrer.
local placard = jeu:invite("EntreeCachette", function(p)
	local model = p:FindFirstAncestorOfClass("Model")
	return model and jeu:lieu(p).Y < 8 and jeu:lieu(p).Y > 0
end)
check("Alice se cache", jeu:faire(alice, placard) and HideService.IsHidden(alice))
sim:run(2)
sim:send(alice, "Cachette", "Sortir")
sim:run(0.5)
check("puis ressort", not HideService.IsHidden(alice))

-- Tout le monde en cage : défaite, retour au parloir.
check("Alice reprise", jeu:attraper(alice) and jeu:enCage(alice))
check("Bob repris", jeu:attraper(bob) and jeu:enCage(bob))
check("défaite annoncée", sim:received(bob, "Partie", "Defaite") ~= nil)
sim:run(8)
check(
	"retour au parloir",
	alice:GetAttribute("Etat") == "Attente" and sim.workspace:GetAttribute("Phase") == "Attente",
	`{alice:GetAttribute("Etat")}`
)

-- Deuxième partie : la clé, les provisions, la sortie. Victoire.
check("deuxième partie", jeu:commencer({ alice, bob }))
local pris = 0
for _ = 1, 12 do
	local objet = jeu:invite("Objet")
	if not objet then
		break
	end
	if jeu:faire(alice, objet) then
		pris += 1
	end
	sim:run(0.2)
end
check("clé et provisions ramassées", pris == 4 and alice:GetAttribute("Nourriture") == 3, `{pris}`)
local cadenas = jeu:invite("Cadenas")
check("cadenas ouvert", jeu:faire(alice, cadenas))
sim:run(1)
check("sortie ouverte", sim.workspace:GetAttribute("SortieOuverte") == true)
sim:teleport(alice, Vector3.new(-64, 0, 66)) -- dehors, avec les provisions
sim:run(1)
check("Alice est sortie", alice:GetAttribute("Etat") == "Sorti", `{alice:GetAttribute("Etat")}`)
sim:teleport(bob, Vector3.new(-64, 0, 66))
sim:run(1)
check("victoire", sim:received(bob, "Partie", "Victoire") ~= nil)
-- Bulletin de la nuit : noté, payé, gardé.
sim:run(1)
local courrier = sim:received(alice, "Bulletin", "Bulletin")
local bulletin = courrier and courrier[3]
check("Alice reçoit son bulletin", bulletin ~= nil)
check("butin : très bien noté", bulletin and bulletin.Notes.Butin >= 16, bulletin and tostring(bulletin.Notes.Butin))
check("défaite puis victoire : deux parties", alice:GetAttribute("Parties") == 2, `{alice:GetAttribute("Parties")}`)
check("bons points gagnés", bulletin and bulletin.Gain.Total > 0 and alice:GetAttribute("Points") == bulletin.Points)
check("dossier gardé", sim.stores.BulletinInternat[`Joueur_{alice.UserId}`].Points == alice:GetAttribute("Points"))
sim:run(10)
check("retour au parloir après la victoire", bob:GetAttribute("Etat") == "Attente")
check("pas d'erreur du jeu", #sim.errors == 0, sim.errors[1])

Check.finish("Parties simulées")
