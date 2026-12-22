--[[
	Moui poursuit une joueuse qui court dans tout l'internat (vrais services du jeu, voir
	lib/moteur.luau) : lune run dev/tests/poursuite.test.luau [graine…]

	Signalé par le créateur : « l'IA de Moui a tendance à se bloquer, faire des tours inutiles ».
	Elle passe là où un joueur passe (plus étroit que lui : entre les lits, au ras des portes) ; il
	doit la suivre, l'attraper, l'emporter et repartir sans jamais rester planté.
]]

local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Check = require("./lib/check")
local Partie = require("./lib/partie")
local load = require("./lib/load")

local Vector3 = roblox.Vector3
local check = Check.check

local STEP = 1 / 30
local SECONDS = 25

local jeu = Partie.new({ privateServer = "groupe" })
local sim = jeu.sim
local alice, bob = jeu:entrer("Alice", "Bob")
check("partie lancée", jeu:commencer({ alice, bob }, "Normal"))
local CageService = jeu:service("CageService")
local MouiService = jeu:service("MouiService")
local points = jeu:service("MapService").GetPatrolPoints()
sim:run(12) -- les cartes des distances se préparent peu à peu
bob:SetAttribute("Invisible", true)
sim:teleport(bob, Vector3.new(68, 0, -40))

-- Chemins de la joueuse : elle est plus mince que Moui.
local Plan, Builder = load("src/server/Map/Plan.luau"), load("src/server/Map/Builder.luau")
local NavGrid, NavMap = load("src/server/Moui/NavGrid.luau"), load("src/server/Moui/NavMap.luau")
local Marche = load("src/server/Moui/Marche.luau")
local root = roblox.Instance.new("Folder")
Plan.build(Builder, root)
local options = Plan.navigation()
options.cell, options.radius, options.height = 0.5, 1.6, 6
local nav = NavMap.build(NavGrid, root:GetDescendants(), options)

local seeds = if #process.args > 0 then process.args else { "1", "3" }
for _, seed in seeds do
	math.randomseed(tonumber(seed) :: number)
	MouiService.Calm(0)
	sim:teleport(alice, points[math.random(1, 25)])
	jeu:placer(points[math.random(1, 25)])
	local march = Marche.new(NavMap, nav)
	local last, still, worst, where, walked = jeu:pieds(), 0, 0, "", 0
	for k = 1, SECONDS / STEP do
		local state = alice:GetAttribute("Etat")
		if state == nil then
			local feet = sim:feet(alice)
			if not march.points then
				local to = points[math.random(1, #points)]
				local path = NavMap.findPath(nav, feet, to)
				if path then
					march:follow(path, to)
				end
			end
			local humanoid = alice.Character.Humanoid
			humanoid.WalkSpeed = if k % 300 < 150 then 21 else 12
			humanoid:Move(march:step(feet, humanoid.WalkSpeed, STEP) or Vector3.zero)
			if march:blocked() then
				march:stop()
			end
		elseif state == "Prisonnier" then
			CageService.Escape(alice)
			sim:run(0.2)
			sim:teleport(alice, points[math.random(1, 25)])
			march:stop()
		end
		sim:step(STEP)
		local now = jeu:pieds()
		local moved = (now - last).Magnitude
		last = now
		walked += moved
		still = if moved < 0.02 and jeu.moui.Humanoid.WalkSpeed > 0 then still + STEP else 0
		if still > worst then
			worst = still
			where = `{jeu.moui:GetAttribute("Etat")} en {now}, elle est en {sim:feet(alice)}`
		end
	end
	check(`graine {seed} : jamais planté`, worst < 0.8, `{worst} s, {where}`)
	check(`graine {seed} : il avance`, walked > SECONDS * 5, `{walked} studs`)
end

check("aucune erreur", #sim.errors == 0, sim.errors[1])
Check.finish("Poursuites simulées")
