--[[
	Moui emporte ses victimes jusqu'à une cage, dans tout l'internat (vrais services du jeu, voir
	lib/moteur.luau) : lune run dev/tests/captures.test.luau

	Signalé par le créateur : « il se bloque et met vraiment beaucoup de temps à emmener dans la
	cage ». On vérifie qu'il y va à pied, sans s'arrêter, par le plus court, jusque devant la cage ;
	que ni une porte fermée, ni un objet en travers, ni même un mur qu'il ne connaît pas ne
	l'arrêtent ; et qu'il fait sa ronde sans jamais rester planté.
]]

local roblox = require("@lune/roblox")

local Check = require("./lib/check")
local Partie = require("./lib/partie")

local CFrame = roblox.CFrame
local Vector3 = roblox.Vector3
local check = Check.check

local STEP = 1 / 30

local jeu = Partie.new({ privateServer = "groupe" })
local sim = jeu.sim
local alice, bob, carl = jeu:entrer("Alice", "Bob", "Carl")
check("partie lancée", jeu:commencer({ alice, bob, carl }, "Normal"))
local Config = sim:config()
local C = Config.Moui
local CageService = jeu:service("CageService")
local DoorService = jeu:service("DoorService")
local MouiService = jeu:service("MouiService")
local points = jeu:service("MapService").GetPatrolPoints()
sim:run(12) -- les cartes des distances se préparent peu à peu
for _, player in { bob, carl } do
	player:SetAttribute("Invisible", true) -- (ils ne jouent pas les appâts)
	sim:teleport(player, Vector3.new(68, 0, -40))
end

type Trip = { time: number, gap: number, stop: number, length: number, walked: number, cage: any }

-- Moui attrape `player` en `at` et l'emporte. `route(départ, cage)` : ce qu'on met sur son chemin.
local function trip(player: any, at: any, route: ((any, any) -> ())?): Trip?
	MouiService.Calm(1e9)
	sim:teleport(player, at)
	if not jeu:attraper(player) then
		return nil
	end
	local cage
	for _, c in CageService.GetCages() do
		if c.Reserved == player then
			cage = c
		end
	end
	local last, started = jeu:pieds(), sim.now
	local length = MouiService.Walk(last, cage.Drop)
	if route then
		route(last, cage)
	end
	local still, stop, walked = 0, 0, 0
	while player:GetAttribute("Etat") == "Emporte" and sim.now - started < 60 do
		sim:step(STEP)
		local now = jeu:pieds()
		local d = (now - last).Magnitude
		last = now
		walked += d
		still = if d < 0.05 then still + STEP else 0
		stop = math.max(stop, still)
	end
	MouiService.Calm(1e9)
	local gap = Vector3.new(last.X - cage.Drop.X, 0, last.Z - cage.Drop.Z).Magnitude
	return { time = sim.now - started, gap = gap, stop = stop, length = length, walked = walked, cage = cage }
end
local function free(player: any)
	CageService.Escape(player)
	sim:run(0.3)
end

-- Partout : couloirs, réfectoire, cuisine, 1er étage, grenier, sous-sol.
for _, i in { 1, 13, 25, 36, 47, 53, 55 } do
	local p = points[i]
	local name = `depuis ({math.round(p.X)}, {math.round(p.Y)}, {math.round(p.Z)})`
	local t = trip(alice, p)
	check(`{name} : attrapée`, t ~= nil)
	if not t then
		continue
	end
	check(`{name} : en cage`, alice:GetAttribute("Etat") == "Prisonnier")
	check(`{name} : à pied jusqu'à la cage`, t.gap < 3.5, `{t.gap} studs`)
	check(`{name} : sans s'arrêter`, t.stop < 0.5, `{t.stop} s`)
	check(`{name} : sans détour`, t.walked < t.length * 1.15 + 4, `{t.walked} studs pour {t.length}`)
	check(`{name} : vite`, t.time < t.length / C.Speeds.Capture * 1.15 + 1, `{t.time} s pour {t.length} studs`)
	local nearest = math.huge
	for _, c in CageService.GetCages() do
		nearest = math.min(nearest, MouiService.Walk(p, c.Drop))
	end
	check(`{name} : la cage la plus proche`, t.length < nearest + 8, `{t.length} au lieu de {nearest}`)
	free(alice)
end

-- Déjà un prisonnier : une autre cage, sans traverser tout l'internat pour autant.
do
	local first = trip(carl, points[1])
	check("(invisible : Moui ne le prend pas)", first == nil)
	carl:SetAttribute("Invisible", nil)
	first = trip(carl, points[1])
	check("Carl en cage", first ~= nil and carl:GetAttribute("Etat") == "Prisonnier")
	local second = trip(alice, points[1])
	check("Alice dans une autre cage", second ~= nil and second.cage ~= first.cage)
	local nearest = math.huge
	for _, c in CageService.GetCages() do
		if c ~= first.cage then
			nearest = math.min(nearest, MouiService.Walk(points[1], c.Drop))
		end
	end
	check("pas beaucoup plus loin", second.length < nearest + C.CarryDetour + 8, `{second.length} / {nearest}`)
	free(alice)
	free(carl)
	carl:SetAttribute("Invisible", true)
	sim:teleport(carl, Vector3.new(68, 0, -40))
end

-- Portes fermées sur son chemin : il les enfonce presque sans s'arrêter.
do
	local closed = 0
	for _, prompt in jeu:tagged("PorteInvite") do
		local at = prompt.Parent.Position
		if at.Y < 11 and at.Y > 0 then
			local model = prompt.Parent.Parent
			for _, side in { 3, -3 } do
				if not model:GetAttribute("Fermee") then
					local n = model:GetAttribute("Charniere").LookVector
					sim:teleport(bob, Vector3.new(at.X, 0, at.Z) + Vector3.new(n.X, 0, n.Z) * side)
					sim:use(bob, prompt)
					sim:run(0.7)
				end
			end
			closed += if model:GetAttribute("Fermee") then 1 else 0
		end
	end
	sim:teleport(bob, Vector3.new(68, 0, -40))
	check("portes du rez-de-chaussée fermées", closed >= 5, tostring(closed))
	local t = trip(alice, points[20]) -- au milieu du réfectoire
	local broken = 0
	for _, model in jeu:tagged("Porte") do
		broken += if model:GetAttribute("Cassee") then 1 else 0
	end
	check("il enfonce les portes sur son chemin", broken >= 1, tostring(broken))
	check(
		"presque sans s'arrêter",
		t ~= nil and t.gap < 3.5 and t.stop < 0.9 and t.time < t.length / C.Speeds.Capture * 1.15 + 1 + broken * 0.9,
		if t then `{t.time} s, arrêt {t.stop} s, {broken} portes, {t.gap} studs` else "pas attrapée"
	)
	free(alice)
	DoorService.Reset()
end

-- Un obstacle que sa carte ne connaît pas, en travers de tout le couloir.
local function wall(from: any, group: string): any
	local part = sim.create("Part")
	part.Name = "Obstacle"
	part.Anchored = true
	part.Size = Vector3.new(2, 9, 14)
	part.CollisionGroup = group
	part.CFrame = CFrame.new(from.X + 14, 4.5, -24)
	part.Parent = sim.workspace
	return part
end
for group, name in { Default = "un objet en travers", Sol = "un vrai mur (secours)" } do
	local part
	local t = trip(alice, points[1], function(from)
		part = wall(from, group)
	end)
	check(
		`{name} : ne l'arrête pas`,
		t ~= nil and t.gap < 3.5 and t.stop < (if group == "Sol" then 1.5 else 0.5),
		if t then `{t.time} s, arrêt {t.stop} s, {t.gap} studs` else "pas attrapée"
	)
	part:Destroy()
	free(alice)
end

-- Sa ronde : il avance tout le temps, et il visite du pays.
do
	alice:SetAttribute("Invisible", true)
	MouiService.Calm(1e9)
	jeu:placer(points[1])
	local last, still, worst, where = jeu:pieds(), 0, 0, ""
	local visited, count = {}, 0
	for _ = 1, 45 / STEP do
		sim:step(STEP)
		local now = jeu:pieds()
		still = if (now - last).Magnitude < 0.02 and jeu.moui.Humanoid.WalkSpeed > 0 then still + STEP else 0
		if still > worst then
			worst, where = still, tostring(now)
		end
		last = now
		for i, p in points do
			if not visited[i] and (p - now).Magnitude < 4 then
				visited[i] = true
				count += 1
			end
		end
	end
	check("ronde : jamais planté", worst < 0.6, `{worst} s en {where}`)
	check("ronde : il visite l'internat", count >= 6, tostring(count))
end

check("aucune erreur", #sim.errors == 0, sim.errors[1])
Check.finish("Captures simulées")
