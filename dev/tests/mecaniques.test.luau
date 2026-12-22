--[[
	Mécaniques d'action, jouées pour de vrai dans le simulateur (dev/tests/lib/moteur.luau) :
	extincteurs (Moui aveuglé, ami lâché, nuage), cachettes trop connues.
	  lune run dev/tests/mecaniques.test.luau
]]

local roblox = require("@lune/roblox")

local Check = require("./lib/check")
local Partie = require("./lib/partie")
local check = Check.check
local Vector3 = roblox.Vector3

local jeu = Partie.new({
	avant = function(_, Config)
		Config.Boutique.Actif = false
	end,
})
local sim = jeu.sim
local alice, bob = jeu:entrer("Alice", "Bob")
check("la partie commence", jeu:commencer({ alice, bob }))
local MouiService = jeu:service("MouiService")
local HideService = jeu:service("HideService")
local Config = sim:config()

-- ------------------------------------------------------------- extincteurs
do
	local invites = jeu:tagged("ExtincteurInvite")
	check("extincteurs accrochés", #invites == Config.Extincteur.Nombre, tostring(#invites))
	check("Bob en décroche un", jeu:faire(bob, invites[1]) and bob:GetAttribute("ExtincteurEnMain") == true)
	check("il le tient", bob.Character:FindFirstChild("ExtincteurEnMain") ~= nil)
	jeu:faire(bob, jeu:invite("ExtincteurInvite"))
	check("un seul à la fois", #jeu:tagged("ExtincteurInvite") == Config.Extincteur.Nombre - 1)
	jeu:faire(bob, jeu:invite("ReveilInvite"))
	check("pas de réveil en plus", not bob:GetAttribute("ReveilEnMain"))

	check("Moui emporte Alice", jeu:attraper(alice))
	sim:run(1)
	local feet = jeu:pieds()
	-- Bob devant Moui, dans un endroit dégagé.
	sim:teleport(bob, feet + Vector3.new(0, 0, 6))
	sim:send(bob, "Extincteur", "Vaporiser", Vector3.new(0 / 0, 0, 0))
	check("direction absurde refusée", bob:GetAttribute("ExtincteurEnMain") == true)
	local head = bob.Character.Head.Position
	sim:send(bob, "Extincteur", "Vaporiser", (jeu.moui.HumanoidRootPart.Position - head).Unit)
	sim:run(0.2)
	check("Moui aveuglé", jeu.moui:GetAttribute("Etat") == "Aveugle", `{jeu.moui:GetAttribute("Etat")}`)
	check("il lâche Alice", alice:GetAttribute("Etat") == nil, `{alice:GetAttribute("Etat")}`)
	check("extincteur vide", not bob:GetAttribute("ExtincteurEnMain"))
	check("jet montré à tous", sim:received(alice, "Extincteur", "Jet") ~= nil)
	local at = jeu:pieds()
	sim:run(3)
	check("il ne poursuit personne", jeu.moui:GetAttribute("Etat") == "Aveugle" and (jeu:pieds() - at).Magnitude < 2)
	check("Alice tient debout, hors de lui", (sim:feet(alice) - jeu:pieds()).Magnitude > 1.5)
	sim:teleport(alice, Vector3.new(-60, 0, -46)) -- (ils s'enfuient)
	sim:teleport(bob, Vector3.new(-60, 0, -42))
	sim:run(2.8)
	check("puis il repart", jeu.moui:GetAttribute("Etat") ~= "Aveugle")
	MouiService.Calm(3600)

	-- Attrapé avec un extincteur : il tombe par terre et se ramasse.
	check("Alice en décroche un", jeu:faire(alice, jeu:invite("ExtincteurInvite")))
	local left = #jeu:tagged("ExtincteurInvite")
	sim:run(0.5)
	check("Moui la prend", jeu:attraper(alice))
	sim:run(0.3)
	check(
		"elle l'a lâché",
		not alice:GetAttribute("ExtincteurEnMain") and #jeu:tagged("ExtincteurInvite") == left + 1
	)
	MouiService.Daze(3600)
	jeu:enCage(alice)
	MouiService.Calm(3600)
	jeu:faire(
		bob,
		jeu:invite("PorteCage", function(p)
			return p:GetAttribute("Active")
		end)
	)
	check("Bob la libère", alice:GetAttribute("Etat") == nil)
end

-- ---------------------------------------------------- cachettes trop connues
do
	local placard = jeu:invite("EntreeCachette", function(p)
		return jeu:lieu(p).Y > 0 and jeu:lieu(p).Y < 8
	end)
	jeu:faire(alice, placard)
	check("première fois : inconnue", HideService.IsHidden(alice) and not alice:GetAttribute("Connue"))
	local front = HideService.Get(alice).Spot.Front
	check("Moui ne s'en méfie pas", #HideService.Suspects(front, 10, 2) == 0)
	sim:run(1.5)
	sim:send(alice, "Cachette", "Sortir")
	sim:run(1.5)
	jeu:faire(alice, placard)
	check("deuxième fois : il la connaît", alice:GetAttribute("Connue") == true)
	check("il ira la flairer", #HideService.Suspects(front, 10, 2) == 1)
	check("pas à un autre étage", #HideService.Suspects(front + Vector3.new(0, 13, 0), 10, 2) == 0)
	sim:run(1.5)
	sim:send(alice, "Cachette", "Sortir")
	sim:run(0.5)
	check("ressortie", not HideService.IsHidden(alice) and alice:GetAttribute("Connue") == nil)
end

check("pas d'erreur du jeu", #sim.errors == 0, sim.errors[1])

Check.finish("Mécaniques simulées")
