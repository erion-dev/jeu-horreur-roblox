-- Cerveau de Moui (src/server/Moui/Brain.luau). Lancer : lune run dev/tests/brain.test.luau
local Check = require("./lib/check")
local load = require("./lib/load")
local roblox = require("@lune/roblox")

local Vector3 = roblox.Vector3
local Config = load("src/shared/Config.luau")
local Brain = load("src/server/Moui/Brain.luau")
local Plan = load("src/server/Map/Plan.luau")
local check = Check.check
local M = Config.Moui

-- Hasard reproductible pour le test.
local seed = 7
local function rand(): number
	seed = (seed * 16807) % 2147483647
	return seed / 2147483647
end

local patrol = {}
for _, p in Plan.Patrol do
	table.insert(patrol, Vector3.new(p[1], 0, p[2]))
end

local function input(position, extra)
	local i = { position = position, seen = {} }
	for k, v in extra or {} do
		i[k] = v
	end
	return i
end

-- Fait « marcher » Moui droit vers son but pendant `seconds`.
local function walk(brain, seconds: number, position, extra)
	local d
	for _ = 1, math.round(seconds / 0.1) do
		d = brain:update(0.1, input(position, extra))
		if d.goal and d.speed > 0 then
			local to = Vector3.new(d.goal.X - position.X, 0, d.goal.Z - position.Z)
			local step = math.min(to.Magnitude, d.speed * 0.1)
			if step > 0 then
				position += to.Unit * step
			end
		end
	end
	return d, position
end

-- Ronde : un but tout de suite, des points variés, toute la carte visitée.
local b = Brain.new(M, patrol, rand)
local pos = patrol[23]
local d = b:update(0.1, input(pos))
check("ronde au départ", d.state == "Ronde" and d.goal ~= nil)
check("vitesse de ronde", d.speed == M.Speeds.Ronde)
local visited = {}
for _ = 1, 400 do
	pos = d.goal
	for i, p in patrol do
		if Brain.flat(p, pos) < 0.1 then
			visited[i] = true
		end
	end
	d = b:update(0.1, input(pos))
end
local count = 0
for _ in visited do
	count += 1
end
check("ronde : tous les points visités", count == #patrol, `{count} / {#patrol}`)

-- Bruit : alerte, va voir, puis fouille, puis reprend la ronde.
b = Brain.new(M, patrol, rand)
pos = Vector3.new(-78, 0, -24)
local noise = Vector3.new(-54, 0, -24)
d = b:update(0.1, input(pos, { heard = noise }))
check("alerte au bruit", d.state == "Alerte" and d.goal == noise and d.speed == M.Speeds.Alerte)
d, pos = walk(b, 4, pos)
check("fouille une fois arrivé", d.state == "Fouille", d.state)
check("fouille autour du bruit", d.goal ~= nil and Brain.flat(d.goal, noise) <= M.SearchRadius + 0.01)
d, pos = walk(b, M.SearchTime + 0.5, pos)
check("reprend la ronde après la fouille", d.state == "Ronde", d.state)

-- Vue : repéré (il s'arrête et crie), puis poursuite.
b = Brain.new(M, patrol, rand)
pos = Vector3.new(0, 0, 24)
local player = Vector3.new(20, 0, 24)
d = b:update(0.1, input(pos, { seen = { { id = "A", position = player } } }))
check("repéré", d.state == "Repere" and d.speed == 0 and d.target == "A" and d.face == player)
d = walk(b, M.RoarTime + 0.05, pos, { seen = { { id = "A", position = player } } })
check("poursuite après le cri", d.state == "Poursuite" and d.goal == player and d.speed == M.Speeds.Poursuite)
-- Le bruit n'interrompt pas une poursuite.
d = b:update(0.1, input(pos, { seen = { { id = "A", position = player } }, heard = Vector3.new(-50, 0, 0) }))
check("le bruit n'arrête pas la poursuite", d.state == "Poursuite")

-- Perdu de vue : il suit la piste pendant TrackTime, puis va au dernier endroit et fouille.
local hidden = Vector3.new(40, 0, 24)
d = walk(b, M.TrackTime - 0.1, pos, { targetPosition = hidden })
check("suit la piste", d.state == "Poursuite" and d.goal == hidden)
d = walk(b, 0.2, pos, { targetPosition = hidden })
d = walk(b, 0.5, pos, { targetPosition = Vector3.new(60, 0, 24) })
check("piste refroidie : dernier endroit connu", d.state == "Poursuite" and d.goal == hidden)
d, pos = walk(b, 5, pos, {})
check("fouille au dernier endroit", d.state == "Fouille", d.state)

-- Capture : ignore tout pendant qu'il emporte le joueur, puis ne voit personne un moment.
b = Brain.new(M, patrol, rand)
local drop = Vector3.new(46, 0, 12)
b:startCapture("A", drop)
d = b:update(0.1, input(pos, { seen = { { id = "B", position = pos } }, heard = pos }))
check("capture : va à la cage", d.state == "Capture" and d.goal == drop and d.speed == M.Speeds.Capture)
b:endCapture(drop)
d = b:update(0.1, input(drop, { seen = { { id = "B", position = drop } } }))
check("après la capture : ronde", d.state == "Ronde")
d = walk(b, M.IgnoreAfterCapture + 0.2, drop, { seen = { { id = "B", position = drop } } })
check("revoit les joueurs ensuite", d.state == "Repere" or d.state == "Poursuite", d.state)

-- But inaccessible : il en choisit un autre.
b = Brain.new(M, patrol, rand)
d = b:update(0.1, input(patrol[1]))
local first = d.goal
d = b:update(0.1, input(patrol[1], { stuck = true }))
check("but inaccessible remplacé", d.goal ~= first)

-- Fouille : il va d'abord flairer les cachettes dont il se méfie, une par une.
b = Brain.new(M, patrol, rand)
local devant, meuble = Vector3.new(6, 0, 0), Vector3.new(9, 3, 0)
b.suspects = function(center)
	check("suspectes demandées autour de l'endroit fouillé", center == Vector3.new(0, 0, 0))
	return { { front = devant, at = meuble } }
end
b:startSearch(Vector3.new(0, 0, 0))
d = b:update(0.1, input(Vector3.new(0, 0, 0)))
check("fouille : va à la cachette suspecte", d.state == "Fouille" and d.goal == devant)
pos = devant
d = b:update(0.1, input(pos))
d = b:update(0.1, input(pos))
check("devant : il s'arrête et la regarde", d.goal == nil and d.face == meuble)
d, pos = walk(b, M.SniffTime + 0.2, pos)
check("puis il cherche ailleurs", d.state == "Fouille" and d.goal ~= nil and d.face == nil)

-- Guet : énervé, il fait semblant de partir, puis attend sans bouger.
b = Brain.new(M, patrol, function()
	return 0.1 -- (sous la chance de guet)
end)
b.anger = 1
b:startSearch(Vector3.new(0, 0, 0))
d, pos = walk(b, M.SearchTime + 0.3, Vector3.new(0, 0, 0))
check("calme : il reprend sa ronde", d.state == "Ronde", d.state)
b.anger = 3
b:startSearch(Vector3.new(0, 0, 0))
d, pos = walk(b, M.SearchTime + 0.3, Vector3.new(0, 0, 0))
check("en colère : il fait semblant de partir", d.state == "Guet" and d.goal ~= nil, d.state)
d, pos = walk(b, 5.5, pos)
check("puis il attend, tourné vers sa proie", d.state == "Guet" and d.goal == nil and d.face ~= nil)
d = b:update(0.1, input(pos, { seen = { { id = "A", position = Vector3.new(3, 0, 0) } } }))
check("qui sort trop tôt est vu", d.state == "Repere" or d.state == "Poursuite", d.state)
b:enter("Guet")
b.waiting, b.waitFor, b.goal = 0, M.GuetTime[2], nil
d, pos = walk(b, M.GuetTime[2] + 0.3, pos)
check("il finit par s'en aller", d.state == "Ronde", d.state)

-- Vraies distances à pied : un point tout proche mais derrière un mur n'est pas choisi, et il ne
-- fait pas demi-tour sans raison.
do
	local row = {}
	for i = 1, 8 do
		row[i] = Vector3.new(i * 10, 0, 0)
	end
	table.insert(row, Vector3.new(10, 0, 6)) -- à 6 studs du premier, mais de l'autre côté d'un mur
	local g = Brain.new(M, row, function()
		return 0
	end)
	g.walk = function(from: Vector3, to: Vector3): number
		return (to - from).Magnitude + (if to.Z ~= from.Z then 200 else 0)
	end
	local at, order = Vector3.new(0, 0, 0), {}
	for _ = 1, 8 do
		at = g:nextPatrol(at)
		table.insert(order, at.X / 10)
	end
	check(
		"ronde : tout droit, sans aller-retour",
		table.concat(order, " ") == "1 2 3 4 5 6 7 8",
		table.concat(order, " ")
	)
	-- Fouille : seulement les endroits donnés, et pas deux fois le même.
	g.around = function()
		return { Vector3.new(2, 0, 0), Vector3.new(12, 0, 0), Vector3.new(0, 0, 12) }
	end
	g.rand = rand
	g:startSearch(Vector3.new(0, 0, 0))
	local seen = { [g.goal] = true }
	for _ = 1, 2 do
		seen[g:searchPoint(g.goal)] = true
	end
	local n = 0
	for spot in seen do
		n += 1
		check("fouille : un endroit atteignable", table.find(g.spots, spot) ~= nil)
	end
	check("fouille : il change d'endroit", n >= 2, tostring(n))
	-- Un but contre un mur : arrivé au plus près, il n'attend pas devant.
	g:enter("Alerte")
	g.goal = Vector3.new(30, 0, 0)
	local after = g:update(0.1, { position = Vector3.new(25, 0, 0), seen = {}, arrived = true })
	check("au plus près du bruit : il fouille", after.state == "Fouille", after.state)
end

-- Aveuglé : rien vu, rien entendu, immobile ; puis il fouille autour de lui.
b = Brain.new(M, patrol, rand)
b:blind(5)
local tout = { seen = { { id = "A", position = Vector3.new(3, 0, 0) } }, heard = Vector3.new(3, 0, 0) }
d, pos = walk(b, 4.8, Vector3.new(0, 0, 0), tout)
check("aveuglé : il ne voit plus personne", d.state == "Aveugle" and d.speed == 0, d.state)
d = walk(b, 0.6, pos)
check("il revoit et fouille", d.state == "Fouille", d.state)

-- Sens : cône de vue et portée.
local eye, look = Vector3.new(0, 7, 0), Vector3.new(0, 0, -1)
check("devant : vu", Brain.inCone(eye, look, Vector3.new(0, 4, -20), M.SightAngle))
check(
	"sur le côté (50°) : vu",
	Brain.inCone(eye, look, Vector3.new(20 * math.sin(math.rad(50)), 4, -20 * math.cos(math.rad(50))), M.SightAngle)
)
check("dans le dos : pas vu", not Brain.inCone(eye, look, Vector3.new(0, 4, 20), M.SightAngle))
check("portée normale", Brain.sightRange(M, false, false) == M.SightRange)
check("lampe allumée : plus loin", Brain.sightRange(M, true, false) > M.SightRange)
check("accroupi : moins loin", Brain.sightRange(M, false, true) < M.SightRange)

Check.finish("Cerveau de Moui")
