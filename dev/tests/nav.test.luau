--[[
	Vérifie la navigation de Moui (src/server/Moui/NavMap.luau, une grille NavGrid par étage
	reliées par les escaliers) sur la vraie carte, sans Roblox Studio :
	lune run dev/tests/nav.test.luau

	  - Moui trouve un chemin vers toute sa ronde (aux trois étages), le dépôt de chaque cage
	    (depuis plusieurs endroits de l'internat, par l'A* et par la carte des distances de la
	    cage) et le devant de chaque cachette ;
	  - d'un étage à l'autre, le chemin passe par le pied puis le haut d'un escalier ; parti du
	    milieu d'une volée, il finit de monter ou de descendre ;
	  - en suivant ces chemins, son corps ne touche jamais un mur ni un meuble de son étage :
	    on mesure la vraie distance aux pièces tout le long de chaque segment, et le long de
	    sa marche simulée (Marche, avec son élan, comme en jeu ; sur les marches, sa
	    hauteur suit la rampe) ;
	  - collé à un mur, il s'en décolle d'abord ; un but hors de l'internat n'a pas de chemin ;
	  - temps de calcul d'un chemin.
]]

local roblox = require("@lune/roblox")
local Check = require("./lib/check")
local load = require("./lib/load")

local Instance = roblox.Instance
local CFrame = roblox.CFrame
local Vector3 = roblox.Vector3
local check = Check.check

local Builder = load("src/server/Map/Builder.luau")
local Plan = load("src/server/Map/Plan.luau")
local Config = load("src/shared/Config.luau")
local NavGrid = load("src/server/Moui/NavGrid.luau")
local NavMap = load("src/server/Moui/NavMap.luau")
local Marche = load("src/server/Moui/Marche.luau")

local C = Config.Moui
local WIDTH = 1.4 -- demi-largeur de son corps (3 × 2,6), avec l'élan pris dans les virages
local BODY = 2 -- demi-diagonale de la HumanoidRootPart de Moui (3 × 2,6) : 1,98

local root = Instance.new("Folder")
Plan.build(Builder, root)
local descendants = root:GetDescendants()

local options = Plan.navigation()
options.cell = C.NavCell
options.radius = C.NavRadius
options.tight = C.NavTight
options.height = C.NavHeight
local started = os.clock()
local map = NavMap.build(NavGrid, descendants, options)
local grid = map.grids[1] -- rez-de-chaussée (tests propres à une grille)
print(
	`Carte de navigation : {#map.grids} étages ({grid.nx} × {grid.nz} cases), {#map.stairs} escaliers, en {math.round(
		(os.clock() - started) * 1000
	)} ms.`
)

-- ------------------------------------------------------------- vraie distance aux pièces

-- Obstacles de chaque étage (pièces entre 0,6 et NavHeight au-dessus de son sol), rangés
-- dans des cases de BUCKET studs.
local BUCKET = 8
local buckets: { { [number]: { any } } } = {}
for level, l in Plan.Levels do
	buckets[level] = {}
	for _, p in descendants do
		if not (p:IsA("BasePart") and p.CanCollide) then
			continue
		end
		local cf, size = p.CFrame, p.Size
		local rv, uv, lv = cf.RightVector, cf.UpVector, cf.LookVector
		local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
		local ey = math.abs(rv.Y) * hx + math.abs(uv.Y) * hy + math.abs(lv.Y) * hz
		local pos = cf.Position
		if pos.Y + ey <= l.Y + 0.6 or pos.Y - ey >= l.Y + C.NavHeight then
			continue
		end
		local ex = math.abs(rv.X) * hx + math.abs(uv.X) * hy + math.abs(lv.X) * hz
		local ez = math.abs(rv.Z) * hx + math.abs(uv.Z) * hy + math.abs(lv.Z) * hz
		local o = if math.abs(uv.Y) > 0.999
			then { x = pos.X, z = pos.Z, rx = rv.X, rz = rv.Z, lx = lv.X, lz = lv.Z, fx = hx, fz = hz, name = p.Name }
			else { x = pos.X, z = pos.Z, rx = 1, rz = 0, lx = 0, lz = 1, fx = ex, fz = ez, name = p.Name }
		for bi = math.floor((pos.X - ex - BODY) / BUCKET), math.floor((pos.X + ex + BODY) / BUCKET) do
			for bj = math.floor((pos.Z - ez - BODY) / BUCKET), math.floor((pos.Z + ez + BODY) / BUCKET) do
				local key = bi * 1000 + bj
				buckets[level][key] = buckets[level][key] or {}
				table.insert(buckets[level][key], o)
			end
		end
	end
end

-- Distance (à plat) du point à l'obstacle le plus proche de son étage, jusqu'à BODY + 1.
local function clearance(p: Vector3): (number, string?)
	local best, name = BODY + 1, nil
	local level = NavMap.levelOf(map, p.Y)
	for _, o in buckets[level][math.floor(p.X / BUCKET) * 1000 + math.floor(p.Z / BUCKET)] or {} do
		local dx, dz = p.X - o.x, p.Z - o.z
		local u = math.max(math.abs(dx * o.rx + dz * o.rz) - o.fx, 0)
		local v = math.max(math.abs(dx * o.lx + dz * o.lz) - o.fz, 0)
		local d = math.sqrt(u * u + v * v)
		if d < best then
			best, name = d, o.name
		end
	end
	return best, name
end

local function v(x: number, z: number, level: number?): Vector3
	return Vector3.new(x, Plan.Levels[level or 1].Y, z)
end
local function label(p: Vector3): string
	return `({math.round(p.X * 10) / 10}, {math.round(p.Z * 10) / 10}, étage {NavMap.levelOf(map, p.Y)})`
end

-- Hauteur du sol sous p : sur la rampe d'un escalier, celle de la rampe ; sinon le sol de
-- l'étage où p se trouve.
local function groundY(p: Vector3): number
	for _, st in Plan.Stairs do
		local r = Plan.stairRect(st)
		local y0 = Plan.Levels[st.From].Y
		if p.X >= r[1] and p.X <= r[3] and p.Z >= r[2] and p.Z <= r[4] and p.Y > y0 - 0.5 and p.Y < y0 + 13.5 then
			local along = if st.Dir == "N" then (st.Z + st.Depth) - p.Z else p.Z - (st.Z - st.Depth)
			return y0 + math.clamp(along * Plan.Rise / st.Depth, 0, Plan.Steps * Plan.Rise)
		end
	end
	return Plan.Levels[NavMap.levelOf(map, p.Y)].Y
end

-- Plus petite distance aux obstacles le long du chemin (sur un même étage, hors des
-- escaliers). Si le départ frôle un mur (case bloquée), le premier segment sert à s'en
-- décoller : il est vérifié à part.
local function pathClearance(from: Vector3, points: { Vector3 }): (number, string)
	local worst, where = math.huge, ""
	local unstick = not NavMap.isFree(map, from)
	local a = from
	for index, b in points do
		local sameLevel = NavMap.levelOf(map, a.Y) == NavMap.levelOf(map, b.Y)
		local stair = NavMap.stairAt(map, a) or NavMap.stairAt(map, b)
		if not (index == 1 and unstick) and sameLevel and not stair then
			local steps = math.max(1, math.ceil((b - a).Magnitude / 0.25))
			for s = 0, steps do
				local p = a:Lerp(b, s / steps)
				local d, name = clearance(p)
				if d < worst then
					worst, where = d, `{label(p)} {name}`
				end
			end
		end
		a = b
	end
	return worst, where
end

-- Moui qui marche le long du chemin, comme en jeu : Moui/Marche à chaque image, vitesse de
-- poursuite, avec de l'élan (il lui faut un dixième de seconde pour tourner) et, une fois sur
-- deux, un serveur lent (20 images par seconde). Sur les marches, il suit la rampe. Il doit
-- arriver sans jamais être « bloqué », sans détour, et son centre ne doit pas frôler un mur.
local walkWorst, walkWhere = math.huge, ""
local detourWorst, detourWhere = 0, ""
local blockedAt: { string } = {}
local walks = 0
local function walk(name: string, from: Vector3, points: { Vector3 }): boolean
	walks += 1
	local speed, dt = C.Speeds.Poursuite, if walks % 2 == 0 then 1 / 20 else 1 / 60
	local position, velocity = from, Vector3.zero
	local unstick = not NavMap.isFree(map, from)
	local march = Marche.new(NavMap, map)
	march:follow(points, points[#points])
	local length, done = NavMap.length(from, points), 0
	for _ = 1, 90 / dt do
		local direction = march:step(position, speed, dt)
		if march.arrived then
			if done > detourWorst * length and length > 10 then
				detourWorst, detourWhere = done / length, name
			end
			return true
		end
		if march:blocked() then
			table.insert(blockedAt, `{name} {label(position)}`)
			return false
		end
		velocity += ((direction or Vector3.zero) * speed - velocity) * (1 - math.exp(-dt * 12))
		local target = march.target or position
		position += velocity * dt
		done += velocity.Magnitude * dt
		-- Sa hauteur : la rampe s'il y est, le sol de l'étage du point visé une fois arrivé.
		local y = groundY(position)
		local near = Vector3.new(target.X - position.X, 0, target.Z - position.Z).Magnitude
		if near < 1.5 and math.abs(target.Y - y) > 0.5 and not NavMap.stairAt(map, position) then
			y = target.Y
		end
		position = Vector3.new(position.X, y, position.Z)
		if unstick and NavMap.isFree(map, position) then
			unstick = false -- décollé du mur de départ
		end
		if not unstick and not NavMap.stairAt(map, position) then
			local d, obstacle = clearance(position)
			if d < walkWorst then
				walkWorst = d
				walkWhere = `{name} {label(position)} {obstacle}`
			end
		end
	end
	return false
end

local timings = {}
local function route(name: string, from: Vector3, to: Vector3, within: number?, field: any?): { Vector3 }?
	local t0 = os.clock()
	local points = if field then NavMap.followField(map, field, from) else NavMap.findPath(map, from, to)
	table.insert(timings, os.clock() - t0)
	if not points then
		check(`chemin : {name}`, false, "aucun chemin")
		return nil
	end
	local last = points[#points]
	local gap = Vector3.new(last.X - to.X, 0, last.Z - to.Z).Magnitude
	check(
		`chemin : {name} (arrivée)`,
		gap <= (within or 0.01) and math.abs(last.Y - to.Y) < 0.5,
		`à {math.round(gap * 10) / 10} studs du but, {label(last)}`
	)
	local d, where = pathClearance(from, points)
	check(`chemin : {name} (sans toucher)`, d >= BODY, `{math.round(d * 100) / 100} studs à {where}`)
	check(`chemin : {name} (marche jusqu'au bout)`, walk(name, from, points))
	return points
end

-- ------------------------------------------------------------------ chemins

local start = v(C.StartPosition.X, C.StartPosition.Z)
check("départ de Moui libre", NavMap.isFree(map, start))
for i, p in Plan.Patrol do
	local here = v(p[1], p[2], p[3])
	check(`ronde {i} libre`, NavMap.isFree(map, here), label(here))
	route(`départ → ronde {i}`, start, here)
	local q = Plan.Patrol[i % #Plan.Patrol + 1]
	route(`ronde {i} → ronde {i % #Plan.Patrol + 1}`, here, v(q[1], q[2], q[3]))
end

-- Escaliers : un chemin d'un étage à l'autre passe par le pied et le haut d'un escalier ;
-- parti de la rampe, il finit la volée.
for _, st in Plan.Stairs do
	local bottom, top = v(st.Bottom[1], st.Bottom[2], st.From), v(st.Top[1], st.Top[2], st.To)
	check(`{st.Name} : pied libre`, NavMap.isFree(map, bottom))
	check(`{st.Name} : haut libre`, NavMap.isFree(map, top))
	check(`{st.Name} : la rampe va tout droit`, NavMap.lineFree(map, bottom, top))
	local up = route(`{st.Name} : du pied au palier`, bottom, top)
	check(`{st.Name} : un seul morceau`, up ~= nil and #up == 1, if up then tostring(#up) else "")
	-- Au milieu de la volée (sur la rampe, à mi-hauteur).
	local mid = bottom:Lerp(top, 0.5)
	mid = Vector3.new(mid.X, groundY(Vector3.new(mid.X, bottom.Y + 1, mid.Z)), mid.Z)
	check(`{st.Name} : milieu de la volée sur l'escalier`, NavMap.stairAt(map, mid) ~= nil, label(mid))
	route(`{st.Name} : du milieu vers l'étage du dessous`, mid, v(Plan.Patrol[1][1], Plan.Patrol[1][2]))
end
local hall, attic = v(-64, 44), v(56, -46, 3)
local climb = route("hall → grenier (deux escaliers)", hall, attic)
if climb then
	local levels = {}
	for _, p in climb do
		local level = NavMap.levelOf(map, p.Y)
		if levels[#levels] ~= level then
			table.insert(levels, level)
		end
	end
	check(
		"hall → grenier : étages 1, 2, 3 dans l'ordre",
		table.concat(levels, ",") == "1,2,3",
		table.concat(levels, ",")
	)
end
route("grenier → hall", attic, hall)
check("ligne droite à travers un plancher refusée", not NavMap.lineFree(map, v(-60, -24), v(-60, -24, 2)))

-- Dépôt de chaque cage, depuis des endroits variés (là où il attrape les joueurs).
local captures = {
	{ "couloir nord ouest", v(-70, -24) },
	{ "couloir nord est", v(66, -24) },
	{ "dortoir A", v(-60, -44) },
	{ "dortoir B", v(60, -44) },
	{ "sanitaires", v(-2, -40) },
	{ "réfectoire", v(-30, 0) },
	{ "cuisine", v(20, 40) },
	{ "hall", v(-64, 44) },
	{ "chambre froide", v(66, 46) },
	{ "couloir sud", v(30, 24) },
	{ "bibliothèque", v(-54, 0, 2) },
	{ "galerie", v(-66, 46, 2) },
	{ "chambre du surveillant", v(66, 44, 2) },
	{ "grenier", v(36, -46, 3) },
}
local fieldTimes = {}
for _, model in descendants do
	if not table.find(model:GetTags(), "Cage") then
		continue
	end
	local socle = model:FindFirstChild("Socle")
	local depot = socle and socle:FindFirstChild("Depot")
	if not (socle and depot) then
		check("cage avec dépôt", false)
		continue
	end
	local drop = (socle.CFrame * depot.CFrame).Position
	local name = `cage {label(drop)}`
	check(`dépôt de la {name} libre`, NavMap.isFree(map, drop))
	local t0 = os.clock()
	local field = NavMap.field(map, drop)
	table.insert(fieldTimes, os.clock() - t0)
	check(`carte des distances : {name}`, field ~= nil)
	for _, c in captures do
		route(`{c[1]} → {name}`, c[2], drop, nil, field)
		route(`{c[1]} → {name} (A*)`, c[2], drop)
	end
end

-- Devant de chaque cachette : il doit arriver à portée pour l'ouvrir.
local far = {}
for _, spot in descendants do
	if not table.find(spot:GetTags(), "Cachette") then
		continue
	end
	local part = spot:FindFirstChild(if spot:GetAttribute("Type") == "Lit" then "Sommier" else "Caisson")
	if not part then
		continue
	end
	local sol = spot:GetAttribute("Sol") or 0
	local ground = part.CFrame * CFrame.new(0, -(part.CFrame.Position.Y - sol), 0)
	local front = (ground * CFrame.new(0, 0, -(part.Size.Z / 2 + 2.5))).Position
	local points = NavMap.findPath(map, start, front)
	local last = points and points[#points]
	local gap = if last then Vector3.new(last.X - front.X, 0, last.Z - front.Z).Magnitude else math.huge
	if gap > Config.Cachette.CheckRange - 0.5 or (last and math.abs(last.Y - front.Y) > 0.5) then
		table.insert(far, `{spot:GetAttribute("Type")} {label(front)}`)
	end
end
check("devant de toutes les cachettes", #far == 0, table.concat(far, " ; "))

-- Collé à un mur (couloir nord, contre le mur des dortoirs) : il s'en écarte d'abord.
local hug = v(-60, -29.5 + 1.4)
check("collé au mur : case bloquée", not NavGrid.isFree(grid, hug))
local away = NavGrid.findPath(grid, hug, v(-20, -24))
check("collé au mur : chemin", away ~= nil)
if away then
	check("collé au mur : premier point libre", NavGrid.isFree(grid, away[1]))
	check("collé au mur : premier point du bon côté", away[1].Z > -29.5 and away[1].Z < -18.5, tostring(away[1]))
end
-- Joueur collé au mur de l'autre côté : on le rattache de son côté, pas dans le dortoir.
local snapped = NavGrid.snap(grid, v(-49, -30.5 - 0.6), 6)
check("rattaché du bon côté du mur", snapped ~= nil and snapped.Z < -30.5, tostring(snapped))
-- Entre deux lits contre le mur : le couloir est plus près, mais derrière le mur.
local boxed = NavGrid.snap(grid, v(-40, -30.5 - 0.6), 6)
check("jamais rattaché de l'autre côté du mur", boxed == nil or boxed.Z < -30.5, tostring(boxed))
check("pas de chemin hors de l'internat", NavGrid.findPath(grid, start, v(-64, 75)) == nil)
-- L'intérieur d'une cage est une petite zone fermée : réponse immédiate, sans tout fouiller.
local t0 = os.clock()
local caged = NavGrid.findPath(grid, start, v(39.8, 12))
check("pas de chemin dans une cage fermée", caged == nil or (caged[#caged] - v(39.8, 12)).Magnitude > 2)
check("zone fermée : réponse immédiate", os.clock() - t0 < 0.01, `{os.clock() - t0} s`)
check("ligne droite à travers un mur refusée", not NavGrid.lineFree(grid, v(-60, -24), v(-60, -44)))
check("ligne droite dans le couloir acceptée", NavGrid.lineFree(grid, v(-60, -24), v(-20, -24)))

check("en marchant, jamais bloqué", #blockedAt == 0, table.concat(blockedAt, " ; "))
check(
	"en marchant, pas de détour",
	detourWorst < 1.15,
	`{math.round(detourWorst * 100)} % du chemin prévu : {detourWhere}`
)
check(
	"en marchant, son corps ne touche jamais un obstacle",
	walkWorst >= WIDTH,
	`{math.round(walkWorst * 100) / 100} à {walkWhere}`
)
print(`Marche : au plus près, {math.round(walkWorst * 100) / 100} studs d'un obstacle.`)

-- ------------------------------------------------------------------------------ marche

do
	-- Retenu sur place : « bloqué » en moins d'une seconde ; m:ahead le remet sur son chemin.
	local a, b = v(-60, -24), v(-20, -24)
	local march = Marche.new(NavMap, map)
	march:follow({ b }, b)
	local held = 0
	while not march:blocked() and held < 5 do
		march:step(a, 10, 1 / 30)
		held += 1 / 30
	end
	check("retenu sur place : bloqué en moins d'une seconde", held < 1, `{held} s`)
	local further = march:ahead(a, 2)
	check("remis 2 studs plus loin", further ~= nil and math.abs((further - a).Magnitude - 2) < 0.01)
	-- Il tourne en rond : il bouge, mais le but ne se rapproche pas.
	march = Marche.new(NavMap, map)
	march:follow({ b }, b)
	local turning = 0
	while not march:blocked() and turning < 10 do
		march:step(a + Vector3.new(math.cos(turning * 5) * 2, 0, math.sin(turning * 5) * 2), 10, 1 / 30)
		turning += 1 / 30
	end
	check("il tourne en rond : bloqué en 4 s au plus", turning < 4, `{turning} s`)
	-- Un but qui fuit devant lui, à la même vitesse : ce n'est pas tourner en rond.
	march = Marche.new(NavMap, map)
	local flees = true
	for i = 0, 100 do
		local offset = Vector3.new(i * 0.33, 0, 0)
		march:follow({ v(-50, -24) + offset }, v(-50, -24) + offset)
		march:step(v(-66, -24) + offset, 10, 1 / 30)
		flees = flees and not march:blocked()
	end
	check("un joueur qui fuit : pas bloqué", flees)
	-- Un but contre un mur : arrivé au plus près.
	march = Marche.new(NavMap, map)
	march:follow({ a }, a)
	check("arrivé", march:step(a, 10, 1 / 30) == nil and march.arrived == a and not march:blocked())
end

-- Endroits à fouiller : seulement ce qui est vraiment à côté à pied.
do
	local center = v(-60, -24)
	local spots = NavMap.near(map, center, C.SearchRadius)
	local far, blocked = 0, 0
	for i, spot in spots do
		if not NavMap.isFree(map, spot) then
			blocked += 1
		end
		if i % 5 == 0 then
			far = math.max(far, NavMap.distance(map, center, spot))
		end
	end
	check("fouille : assez d'endroits", #spots >= 15, tostring(#spots))
	check("fouille : tous libres", blocked == 0, tostring(blocked))
	check("fouille : tous à côté, à pied", far <= C.SearchRadius * 1.3, `{far}`)
end

-- Un joueur est plus mince que Moui : où qu'il se réfugie (entre deux lits, au fond d'une réserve),
-- Moui s'approche assez pour l'attraper.
do
	local safe, tried, narrow = {}, 0, 0
	for level, l in options.levels do
		local mine = map.grids[level]
		local player = NavGrid.build(descendants, {
			bounds = l.bounds or options.bounds,
			cell = C.NavCell,
			radius = 1.1,
			height = 5,
			floor = l.y,
			voids = l.voids,
		})
		local main = map.main[level]
		local zone, home = nil, nil
		for _, r in Plan.Patrol do
			if (r[3] or 1) == level then
				home = r
				zone = NavGrid.zoneAt(player, Vector3.new(r[1], l.y, r[2]))
				break
			end
		end
		for j = 0, player.nz - 1, 3 do
			for i = 0, player.nx - 1, 3 do
				if buffer.readu16(player.zone, (j * player.nx + i) * 2) ~= zone then
					continue
				end
				tried += 1
				local p = Vector3.new(player.x1 + (i + 0.5) * player.cell, l.y, player.z1 + (j + 0.5) * player.cell)
				if NavGrid.snap(mine, p, C.CatchRange - 1, main) then
					continue
				end
				narrow += 1
				local start = Vector3.new(home[1], l.y, home[2])
				local path = NavMap.findPath(map, start, p)
				local gap = if path then (path[#path] - p).Magnitude else math.huge
				if gap > C.CatchRange - 0.5 then
					table.insert(safe, `{label(p)} ({math.round(gap * 10) / 10})`)
				end
			end
		end
	end
	check(
		"aucun recoin où Moui n'attrape personne",
		#safe == 0,
		`{#safe} : {table.concat(safe, " ; ", 1, math.min(12, #safe))}`
	)
	print(`Recoins : {tried} endroits de joueur, {narrow} où il doit se faufiler.`)
end

-- Longueur d'un chemin : celle du chemin qu'il suit, avec ou sans carte des distances.
do
	local a, b = v(-60, -24), v(-60, -24, 2)
	local points = NavMap.findPath(map, a, b)
	local d = NavMap.distance(map, a, b)
	local field = NavMap.field(map, b)
	check("distance d'un étage à l'autre", math.abs(d - NavMap.length(a, points)) < d * 0.15, `{d}`)
	check("distance avec une carte", math.abs(NavMap.distance(map, a, b, field) - d) < d * 0.15)
	check("pas de chemin : distance infinie", NavMap.distance(map, a, v(-64, 75)) == math.huge)
end

-- Sols : en jeu, Moui ne touche qu'eux. Il en faut un sous chaque endroit où il peut aller (sinon
-- il tomberait), et aucun mur ne doit en faire partie (il le retiendrait).
do
	local ground = NavMap.ground(descendants, options)
	local tiles: { [number]: { any } } = {}
	local T = 6
	local walls = {}
	for _, part in ground do
		local cf, size = part.CFrame, part.Size
		local ex = (
			math.abs(cf.RightVector.X) * size.X
			+ math.abs(cf.UpVector.X) * size.Y
			+ math.abs(cf.LookVector.X) * size.Z
		) / 2
		local ez = (
			math.abs(cf.RightVector.Z) * size.X
			+ math.abs(cf.UpVector.Z) * size.Y
			+ math.abs(cf.LookVector.Z) * size.Z
		) / 2
		if part.Name == "Mur" then
			table.insert(walls, part.Name)
		end
		for i = math.floor((cf.X - ex) / T), math.floor((cf.X + ex) / T) do
			for j = math.floor((cf.Z - ez) / T), math.floor((cf.Z + ez) / T) do
				local key = i * 10000 + j
				tiles[key] = tiles[key] or {}
				table.insert(tiles[key], { x = cf.X, z = cf.Z, ex = ex, ez = ez, cf = cf, size = size })
			end
		end
	end
	-- Hauteur du sol sous (x, z), à moins de 1,2 stud de `y`.
	local function under(x: number, z: number, y: number): boolean
		for _, o in tiles[math.floor(x / T) * 10000 + math.floor(z / T)] or {} do
			if math.abs(x - o.x) <= o.ex + 1e-3 and math.abs(z - o.z) <= o.ez + 1e-3 then
				local up = o.cf.UpVector
				local top
				if math.abs(up.Y) > 0.999 then
					top = o.cf.Y + o.size.Y / 2
				else
					local p = o.cf.Position + up * o.size.Y / 2 -- face du dessus d'une rampe
					top = p.Y - (up.X * (x - p.X) + up.Z * (z - p.Z)) / up.Y
				end
				if math.abs(top - y) < 1.2 then
					return true
				end
			end
		end
		return false
	end
	local holes, cells = {}, 0
	local inside = {} -- la partie de chaque étage où il marche (pas dehors, pas dans une cage)
	for _, r in Plan.Patrol do
		local g = map.grids[r[3] or 1]
		inside[g] = buffer.readu16(g.zone, NavGrid.index(g, r[1], r[2]) * 2)
	end
	for level, g in map.grids do
		for j = 0, g.nz - 1, 2 do
			for i = 0, g.nx - 1, 2 do
				local x, z = g.x1 + (i + 0.5) * g.cell, g.z1 + (j + 0.5) * g.cell
				if buffer.readu16(g.zone, (j * g.nx + i) * 2) == inside[g] then
					cells += 1
					if not under(x, z, Plan.Levels[level].Y) then
						table.insert(holes, label(v(x, z, level)))
					end
				end
			end
		end
	end
	for _, st in Plan.Stairs do
		local bottom = Vector3.new(st.Bottom[1], Plan.Levels[st.From].Y, st.Bottom[2])
		local top = Vector3.new(st.Top[1], Plan.Levels[st.To].Y, st.Top[2])
		for i = 0, 40 do
			local p = bottom:Lerp(top, i / 40)
			if not under(p.X, p.Z, groundY(p)) then
				table.insert(holes, `{st.Name} {i}/40`)
			end
		end
	end
	check(
		"un sol sous chacun de ses pas",
		#holes == 0,
		`{#holes} trous : {table.concat(holes, " ; ", 1, math.min(6, #holes))}`
	)
	check("aucun mur parmi les sols", #walls == 0, tostring(#walls))
	print(`Sols : {#ground} pièces sous {cells} cases.`)
end

table.sort(timings)
local total = 0
for _, t in timings do
	total += t
end
print(
	`Chemins : {#timings} calculés, moyenne {math.round(total / #timings * 10000) / 10} ms, pire {math.round(
		timings[#timings] * 10000
	) / 10} ms.`
)
check("calcul rapide", total / #timings < 0.05, `{total / #timings} s en moyenne`)
local fieldTotal = 0
for _, t in fieldTimes do
	fieldTotal += t
end
print(`Cartes des distances (cages) : {#fieldTimes} en {math.round(fieldTotal * 1000)} ms.`)

Check.finish("Navigation")
