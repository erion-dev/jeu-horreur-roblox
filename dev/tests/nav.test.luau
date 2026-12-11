--[[
	Vérifie la navigation de Moui (src/server/Moui/NavGrid.luau) sur la vraie carte, sans
	Roblox Studio : lune run dev/tests/nav.test.luau

	  - Moui trouve un chemin vers toute sa ronde, le dépôt de chaque cage (depuis plusieurs
	    endroits de l'internat, par l'A* et par la carte des distances de la cage) et le
	    devant de chaque cachette ;
	  - en suivant ces chemins, son corps ne touche jamais un mur ni un meuble : on mesure la
	    vraie distance aux pièces tout le long de chaque segment, et le long de sa marche
	    simulée (NavGrid.advance à chaque image, comme en jeu) ;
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

local C = Config.Moui
local BODY = 2 -- demi-diagonale de la HumanoidRootPart de Moui (3 × 2,6) : 1,98

local root = Instance.new("Folder")
Plan.build(Builder, root)
local descendants = root:GetDescendants()

local started = os.clock()
local grid = NavGrid.build(descendants, {
	bounds = Plan.Bounds,
	cell = C.NavCell,
	radius = C.NavRadius,
	height = C.NavHeight,
})
print(`Grille de navigation : {grid.nx} × {grid.nz} cases en {math.round((os.clock() - started) * 1000)} ms.`)

-- ------------------------------------------------------------- vraie distance aux pièces

local obstacles = {}
local BUCKET = 8
local buckets: { [number]: { any } } = {}
for _, p in descendants do
	if not (p:IsA("BasePart") and p.CanCollide) then
		continue
	end
	local cf, size = p.CFrame, p.Size
	local rv, uv, lv = cf.RightVector, cf.UpVector, cf.LookVector
	local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
	local ey = math.abs(rv.Y) * hx + math.abs(uv.Y) * hy + math.abs(lv.Y) * hz
	local pos = cf.Position
	if pos.Y + ey <= 0.6 or pos.Y - ey >= C.NavHeight then
		continue
	end
	local ex = math.abs(rv.X) * hx + math.abs(uv.X) * hy + math.abs(lv.X) * hz
	local ez = math.abs(rv.Z) * hx + math.abs(uv.Z) * hy + math.abs(lv.Z) * hz
	local o = if math.abs(uv.Y) > 0.999
		then { x = pos.X, z = pos.Z, rx = rv.X, rz = rv.Z, lx = lv.X, lz = lv.Z, fx = hx, fz = hz, name = p.Name }
		else { x = pos.X, z = pos.Z, rx = 1, rz = 0, lx = 0, lz = 1, fx = ex, fz = ez, name = p.Name }
	table.insert(obstacles, o)
	for bi = math.floor((pos.X - ex - BODY) / BUCKET), math.floor((pos.X + ex + BODY) / BUCKET) do
		for bj = math.floor((pos.Z - ez - BODY) / BUCKET), math.floor((pos.Z + ez + BODY) / BUCKET) do
			local key = bi * 1000 + bj
			buckets[key] = buckets[key] or {}
			table.insert(buckets[key], o)
		end
	end
end

-- Distance (à plat) du point à l'obstacle le plus proche, jusqu'à BODY + 1.
local function clearance(x: number, z: number): (number, string?)
	local best, name = BODY + 1, nil
	for _, o in buckets[math.floor(x / BUCKET) * 1000 + math.floor(z / BUCKET)] or {} do
		local dx, dz = x - o.x, z - o.z
		local u = math.max(math.abs(dx * o.rx + dz * o.rz) - o.fx, 0)
		local v = math.max(math.abs(dx * o.lx + dz * o.lz) - o.fz, 0)
		local d = math.sqrt(u * u + v * v)
		if d < best then
			best, name = d, o.name
		end
	end
	return best, name
end

local function v(x: number, z: number): Vector3
	return Vector3.new(x, 0, z)
end

-- Plus petite distance aux obstacles le long du chemin. Si le départ frôle un mur (case
-- bloquée), le premier segment sert à s'en décoller : il est vérifié à part.
local function pathClearance(from: Vector3, points: { Vector3 }): (number, string)
	local worst, where = math.huge, ""
	local unstick = not NavGrid.isFree(grid, from)
	local a = from
	for index, b in points do
		if not (index == 1 and unstick) then
			local steps = math.max(1, math.ceil((b - a).Magnitude / 0.25))
			for s = 0, steps do
				local p = a:Lerp(b, s / steps)
				local d, name = clearance(p.X, p.Z)
				if d < worst then
					worst, where = d, `({math.round(p.X * 10) / 10}, {math.round(p.Z * 10) / 10}) {name}`
				end
			end
		end
		a = b
	end
	return worst, where
end

-- Moui qui marche le long du chemin (comme MouiService : NavGrid.advance à chaque image,
-- 60 images par seconde, vitesse de poursuite) : son centre ne doit jamais frôler un mur.
local walkWorst, walkWhere = math.huge, ""
local function walk(label: string, from: Vector3, points: { Vector3 }): boolean
	local position, index = from, 1
	local speed, dt = C.Speeds.Poursuite, 1 / 60
	local unstick = not NavGrid.isFree(grid, from)
	for _ = 1, 60 * 60 do
		local target
		target, index = NavGrid.advance(grid, points, index, position, 1)
		if not target then
			return true
		end
		local offset = Vector3.new(target.X - position.X, 0, target.Z - position.Z)
		if offset.Magnitude > 1e-6 then
			position += offset.Unit * math.min(offset.Magnitude, speed * dt)
		end
		if unstick and NavGrid.isFree(grid, position) then
			unstick = false -- décollé du mur de départ
		end
		if not unstick then
			local d, name = clearance(position.X, position.Z)
			if d < walkWorst then
				walkWorst = d
				walkWhere = `{label} ({math.round(position.X * 10) / 10}, {math.round(position.Z * 10) / 10}) {name}`
			end
		end
	end
	return false
end

local timings = {}
local function route(label: string, from: Vector3, to: Vector3, within: number?, field: any?)
	local t0 = os.clock()
	local points = if field then NavGrid.followField(grid, field, from) else NavGrid.findPath(grid, from, to)
	table.insert(timings, os.clock() - t0)
	if not points then
		check(`chemin : {label}`, false, "aucun chemin")
		return
	end
	local last = points[#points]
	local gap = Vector3.new(last.X - to.X, 0, last.Z - to.Z).Magnitude
	check(`chemin : {label} (arrivée)`, gap <= (within or 0.01), `à {math.round(gap * 10) / 10} studs du but`)
	local d, where = pathClearance(from, points)
	check(`chemin : {label} (sans toucher)`, d >= BODY, `{math.round(d * 100) / 100} studs à {where}`)
	check(`chemin : {label} (marche jusqu'au bout)`, walk(label, from, points))
end

-- ------------------------------------------------------------------ chemins

local start = v(C.StartPosition.X, C.StartPosition.Z)
check("départ de Moui libre", NavGrid.isFree(grid, start))
for i, p in Plan.Patrol do
	check(`ronde {i} libre`, NavGrid.isFree(grid, v(p[1], p[2])), `({p[1]}, {p[2]})`)
	route(`départ → ronde {i}`, start, v(p[1], p[2]))
	local q = Plan.Patrol[i % #Plan.Patrol + 1]
	route(`ronde {i} → ronde {i % #Plan.Patrol + 1}`, v(p[1], p[2]), v(q[1], q[2]))
end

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
	local p = (socle.CFrame * depot.CFrame).Position
	local drop = v(p.X, p.Z)
	local name = `cage ({math.round(drop.X)}, {math.round(drop.Z)})`
	check(`dépôt de la {name} libre`, NavGrid.isFree(grid, drop))
	local t0 = os.clock()
	local field = NavGrid.field(grid, drop)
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
	local ground = part.CFrame * CFrame.new(0, -part.CFrame.Position.Y, 0)
	local front = (ground * CFrame.new(0, 0, -(part.Size.Z / 2 + 2.5))).Position
	local points = NavGrid.findPath(grid, start, v(front.X, front.Z))
	local last = points and points[#points]
	local gap = if last then Vector3.new(last.X - front.X, 0, last.Z - front.Z).Magnitude else math.huge
	if gap > Config.Cachette.CheckRange - 0.5 then
		table.insert(far, `{spot:GetAttribute("Type")} ({math.round(front.X)}, {math.round(front.Z)})`)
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

check(
	"en marchant, jamais à moins de 2 studs d'un obstacle",
	walkWorst >= BODY,
	`{math.round(walkWorst * 100) / 100} à {walkWhere}`
)
print(`Marche : au plus près, {math.round(walkWorst * 100) / 100} studs d'un obstacle.`)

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
