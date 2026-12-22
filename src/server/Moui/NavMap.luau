--!native
--[[
	Navigation de Moui sur plusieurs étages (logique pure, sans require : le module
	Moui/NavGrid lui est passé, comme Map/Builder à Map/Plan ; testée par
	dev/tests/nav.test.luau).

	  NavMap.build(NavGrid, parts, options) → carte : une grille NavGrid par étage (pièces
	    entre le sol de l'étage et `height` au-dessus, trous du sol au-dessus des escaliers)
	    et les escaliers qui les relient. Un escalier va en ligne droite de `bottom` (au
	    pied, étage `from`) à `top` (sur le palier, étage `to`) ; `rect` est son emprise au
	    sol (rampe et marches).
	  Mêmes fonctions que NavGrid, pour des positions à n'importe quel étage : isFree,
	    lineFree, reach, snap, near, findPath, field, followField.
	    Sur un même étage, c'est le chemin de la grille. Sinon, Dijkstra sur les bouts des
	    escaliers : les distances entre eux viennent de cartes des distances calculées une
	    fois (NavGrid.field), chaque morceau du chemin se suit comme sur une grille, et sur
	    la rampe on va tout droit d'un bout à l'autre.
	  NavMap.distance(carte, départ, but, champ?) → longueur (studs) du vrai chemin à pied, par les
	    portes et les escaliers, ou math.huge ; immédiate avec le champ du but (NavMap.field).
	  NavMap.ground(pièces, options) → les pièces sur lesquelles il marche (planchers, rampes des
	    escaliers) : les seules qu'il touche en jeu (MouiService).
	  Le chemin se suit avec Moui/Marche.
	  Endroits étroits (options.tight) : une deuxième grille par étage, au rayon plus petit, sert
	    seulement pour les derniers studs (un joueur entre deux lits) ou pour en ressortir ; tout
	    le reste du chemin garde ses distances. NavMap.squeeze(carte, a, b) : en ligne droite,
	    quitte à frôler les meubles. NavMap.straight(carte, départ, but) : chemin sans détour, ou nil.
	  NavMap.levelOf(carte, y) → numéro de l'étage d'une hauteur ; NavMap.stairAt(carte, p,
	    écart?) → l'escalier où se trouve p, ou nil : sur sa rampe (entre ses deux étages),
	    ou à moins de `écart` de l'axe de l'escalier entre son pied et la première marche (en
	    bas) ou entre la dernière marche et son palier (en haut). Là, la grille de l'étage est
	    bloquée (marches, bord de la trémie) : on va tout droit le long de l'escalier, en
	    partant de son axe (pas en biais, on frôlerait la rampe).

	Les hauteurs (Y) comptent : chaque point d'un chemin est au sol de son étage (ou sur la
	rampe). Les positions sont des Vector3 au niveau des pieds.
]]

export type Level = { y: number, bounds: { number }?, voids: { { number } }? }
export type StairSpec = { from: number, to: number, bottom: { number }, top: { number }, rect: { number } }
export type Options = {
	bounds: { number },
	cell: number?,
	radius: number,
	tight: number?, -- rayon de la carte fine : là où il se faufile quand il n'y a pas d'autre moyen
	height: number,
	step: number?,
	levels: { Level },
	stairs: { StairSpec }?,
	breathe: (() -> ())?, -- pauses pendant les longs calculs (voir NavGrid)
}
export type Map = {
	nav: any,
	levels: { Level },
	grids: { any },
	fine: { any }, -- grilles fines (rayon `tight`), ou les mêmes que `grids`
	main: { number }, -- zone de chaque grille reliée au reste de l'internat (0 : n'importe laquelle)
	stairs: { any },
	ends: { any },
}
export type Field = { level: number, field: any, goal: Vector3 }

local NavMap = {}

local LEVEL_MARGIN = 1.5 -- un point compte pour l'étage dont le sol est à moins de ça en dessous
local ON_STAIR = 0.15 -- sur la rampe : plus haut que le sol du bas, plus bas que celui du haut
local NEAR_END = 1.5 -- à moins de ça de l'axe d'un escalier, près d'un bout : sur l'escalier
local SLAB = 3 -- épaisseur, au plus, d'un plancher (un mur qui finit au ras du sol n'en est pas un)
local AXIS = 0.5 -- pour aller tout droit d'un bout à l'autre : bien dans l'axe (pas en biais)

local function flat(a: Vector3, b: Vector3): number
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

function NavMap.build(nav: any, parts: { Instance }, options: Options): Map
	local levels = options.levels
	local grids, fine, main = {}, {}, {}
	for i, level in levels do
		local function build(radius: number): any
			return nav.build(parts, {
				bounds = level.bounds or options.bounds,
				cell = options.cell,
				radius = radius,
				height = options.height,
				step = options.step,
				floor = level.y,
				voids = level.voids,
				breathe = options.breathe,
			})
		end
		grids[i] = build(options.radius)
		fine[i] = if options.tight then build(options.tight) else grids[i]
		main[i] = 0
	end
	local map: Map = { nav = nav, levels = levels, grids = grids, fine = fine, main = main, stairs = {}, ends = {} }
	local specs: { StairSpec } = options.stairs or {}
	for _, spec in specs do
		local bottom = Vector3.new(spec.bottom[1], levels[spec.from].y, spec.bottom[2])
		local top = Vector3.new(spec.top[1], levels[spec.to].y, spec.top[2])
		-- Axe à plat du pied vers le palier ; t0, t1 : début et fin de l'emprise le long de l'axe.
		local axis = Vector3.new(top.X - bottom.X, 0, top.Z - bottom.Z)
		local ux, uz = axis.X / axis.Magnitude, axis.Z / axis.Magnitude
		local r = spec.rect
		local t0, t1 = math.huge, -math.huge
		for _, corner in { { r[1], r[2] }, { r[3], r[2] }, { r[1], r[4] }, { r[3], r[4] } } do
			local t = (corner[1] - bottom.X) * ux + (corner[2] - bottom.Z) * uz
			t0, t1 = math.min(t0, t), math.max(t1, t)
		end
		local stair: any = {
			from = spec.from,
			to = spec.to,
			bottom = bottom,
			top = top,
			rect = r,
			length = (top - bottom).Magnitude,
			ux = ux,
			uz = uz,
			flat = axis.Magnitude,
			t0 = t0,
			t1 = t1,
		}
		local low: any = { level = spec.from, point = bottom, stair = stair, costs = {} }
		local high: any = { level = spec.to, point = top, stair = stair, costs = {} }
		low.partner, high.partner = high, low
		low.costs[high], high.costs[low] = stair.length, stair.length
		stair.low, stair.high = low, high
		table.insert(map.stairs, stair)
		table.insert(map.ends, low)
		table.insert(map.ends, high)
		for _, e in { low, high } do
			if main[e.level] == 0 then
				main[e.level] = nav.zoneAt(grids[e.level], e.point) -- là où mènent les escaliers
			end
		end
	end
	-- Carte des distances de chaque bout d'escalier, puis distances entre bouts d'un étage.
	for _, e in map.ends do
		e.field = nav.field(grids[e.level], e.point, options.breathe)
	end
	for _, a in map.ends do
		for _, b in map.ends do
			if a ~= b and a.level == b.level and b.field then
				local d = nav.fieldDistance(grids[b.level], b.field, a.point)
				if d < math.huge then
					a.costs[b] = d
				end
			end
		end
	end
	return map
end

function NavMap.levelOf(map: Map, y: number): number
	-- Les étages ne sont pas rangés par hauteur (le sous-sol vient après le grenier) : celui
	-- dont le sol est le plus haut sous y, sinon le plus bas de tous.
	local levels = map.levels
	local best, lowest = nil, 1
	for i, level in levels do
		if y >= level.y - LEVEL_MARGIN and (best == nil or level.y > levels[best].y) then
			best = i
		end
		if level.y < levels[lowest].y then
			lowest = i
		end
	end
	return best or lowest
end

function NavMap.stairAt(map: Map, p: Vector3, axis: number?): any
	local near = axis or NEAR_END
	for _, s in map.stairs do
		local r = s.rect
		if
			p.X >= r[1] - 0.3
			and p.X <= r[3] + 0.3
			and p.Z >= r[2] - 0.3
			and p.Z <= r[4] + 0.3
			and p.Y > s.bottom.Y + ON_STAIR
			and p.Y < s.top.Y - ON_STAIR
		then
			return s -- sur la rampe
		end
		local dx, dz = p.X - s.bottom.X, p.Z - s.bottom.Z
		local t = dx * s.ux + dz * s.uz
		if math.abs(dx * s.uz - dz * s.ux) <= near then
			local level = NavMap.levelOf(map, p.Y)
			if level == s.from and p.Y < s.bottom.Y + 1 and t >= -near and t <= s.t0 + 0.3 then
				return s -- entre le pied et la première marche
			end
			if level == s.to and p.Y > s.top.Y - 1 and t >= s.t1 - 0.3 and t <= s.flat + near then
				return s -- entre la dernière marche et le palier
			end
		end
	end
	return nil
end

function NavMap.isFree(map: Map, p: Vector3): boolean
	if NavMap.stairAt(map, p) then
		return true
	end
	return map.nav.isFree(map.grids[NavMap.levelOf(map, p.Y)], p)
end

function NavMap.lineFree(map: Map, a: Vector3, b: Vector3): boolean
	local sa, sb = NavMap.stairAt(map, a), NavMap.stairAt(map, b)
	if not sa and not sb then
		local level = NavMap.levelOf(map, a.Y)
		if level == NavMap.levelOf(map, b.Y) then
			return map.nav.lineFree(map.grids[level], a, b)
		end
		return false
	end
	-- Sur un escalier (ou d'un étage à l'autre) : seulement le long du même escalier, depuis
	-- sa rampe ou depuis son axe (sinon on passe d'abord par son pied ou son palier).
	return sa ~= nil and sa == NavMap.stairAt(map, a, AXIS) and sa == sb and sb == NavMap.stairAt(map, b, AXIS)
end

function NavMap.reach(map: Map, a: Vector3, b: Vector3): boolean
	if NavMap.stairAt(map, a) or NavMap.stairAt(map, b) then
		return NavMap.lineFree(map, a, b)
	end
	local level = NavMap.levelOf(map, a.Y)
	return level == NavMap.levelOf(map, b.Y) and map.nav.reach(map.grids[level], a, b)
end

-- Tout droit de a à b en se faufilant (grille fine).
function NavMap.squeeze(map: Map, a: Vector3, b: Vector3): boolean
	if NavMap.stairAt(map, a) or NavMap.stairAt(map, b) then
		return NavMap.lineFree(map, a, b)
	end
	local level = NavMap.levelOf(map, a.Y)
	return level == NavMap.levelOf(map, b.Y) and map.nav.reach(map.fine[level], a, b)
end

local function zoneOf(map: Map, level: number): number?
	local zone = map.main[level]
	return if zone ~= 0 then zone else nil
end

local CLOSE_BY = 3 -- un but à moins de ça de la grille : on s'arrête là, inutile de se faufiler
local JOIN = 40 -- studs, au plus, à se faufiler (le passage derrière les tables du réfectoire)
local RUSH = 10 -- studs : but tout près, il y va tout droit en se faufilant
local TUNNEL = 30 -- la même chose quand il est déjà dans un passage étroit

-- Raccord de p à la grille de son étage : { …, point de la zone principale } (p exclu s'il y est
-- déjà : la liste ne contient que p), ou nil. Pas pour un point sur un escalier.
local function join(map: Map, p: Vector3): { Vector3 }?
	local level = NavMap.levelOf(map, p.Y)
	local grid, zone = map.grids[level], zoneOf(map, level)
	local spot = map.nav.snap(grid, p, CLOSE_BY, zone)
	if spot then
		return { spot }
	end
	if map.fine[level] ~= grid and zone then
		local points = map.nav.join(map.fine[level], grid, zone, p, JOIN)
		if points then
			local start = map.nav.snap(map.fine[level], p, 4)
			if start and flat(start, points[1]) > 0.1 then
				table.insert(points, 1, start)
			end
			return points
		end
	end
	spot = map.nav.snap(grid, p, 6, zone)
	return if spot then { spot } else nil
end

function NavMap.straight(map: Map, from: Vector3, to: Vector3): { Vector3 }?
	if NavMap.reach(map, from, to) then
		return { to }
	end
	local here = NavMap.levelOf(map, from.Y)
	local inTunnel = map.main[here] ~= 0 and map.nav.zoneAt(map.grids[here], from) ~= map.main[here]
	if flat(from, to) < (if inTunnel then TUNNEL else RUSH) and NavMap.squeeze(map, from, to) then
		return { to }
	end
	if NavMap.stairAt(map, to) then
		return nil
	end
	-- Le but est contre un mur ou un meuble : on s'arrête juste devant.
	local level = NavMap.levelOf(map, to.Y)
	local spot = map.nav.snap(map.grids[level], to, CLOSE_BY, zoneOf(map, level))
	return if spot and NavMap.reach(map, from, spot) then { spot } else nil
end

-- Endroits atteignables à pied autour de p, sur son étage.
function NavMap.near(map: Map, p: Vector3, distance: number): { Vector3 }
	local spots = join(map, p)
	return if spots then map.nav.near(map.grids[NavMap.levelOf(map, p.Y)], spots[#spots], distance) else {}
end

function NavMap.snap(map: Map, p: Vector3, distance: number): Vector3?
	if NavMap.stairAt(map, p) then
		return p
	end
	return map.nav.snap(map.grids[NavMap.levelOf(map, p.Y)], p, distance)
end

-- Départs (ou arrivées) possibles d'un point : son étage, ou les deux bouts de l'escalier
-- sur lequel il se trouve (avec la distance à parcourir sur la rampe).
local function optionsOf(map: Map, p: Vector3): ({ any }, any)
	local s = NavMap.stairAt(map, p)
	if s then
		return {
			{ level = s.from, point = s.bottom, cost = (p - s.bottom).Magnitude, ends = s.low },
			{ level = s.to, point = s.top, cost = (p - s.top).Magnitude, ends = s.high },
		},
			s
	end
	return { { level = NavMap.levelOf(map, p.Y), point = p, cost = 0 } }, nil
end

-- Dijkstra sur les bouts des escaliers : → longueur, dernier bout avant le but, but choisi,
-- bout d'avant de chacun, départ de chacun (math.huge s'il n'y a pas de chemin).
local function byStairs(
	map: Map,
	from: Vector3,
	to: Vector3,
	starts: { any },
	goals: { any },
	goalField: Field?
): (number, any, any, { [any]: any }, { [any]: any })
	local nav, grids = map.nav, map.grids
	local ends = map.ends
	local dist: { [any]: number } = {}
	local prev: { [any]: any } = {}
	local first: { [any]: any } = {}
	for _, e in ends do
		dist[e] = math.huge
	end
	for _, s in starts do
		if s.ends then
			if s.cost < dist[s.ends] then
				dist[s.ends], first[s.ends] = s.cost, s
			end
		else
			for _, e in ends do
				if e.level == s.level and e.field then
					local d = nav.fieldDistance(grids[e.level], e.field, from)
					if d < dist[e] then
						dist[e], first[e] = d, s
					end
				end
			end
		end
	end
	local done = {}
	while true do
		local best, bestD = nil, math.huge
		for _, e in ends do
			if not done[e] and dist[e] < bestD then
				best, bestD = e, dist[e]
			end
		end
		if not best then
			break
		end
		done[best] = true
		for other, cost in best.costs do
			if bestD + cost < dist[other] then
				dist[other], prev[other], first[other] = bestD + cost, best, nil
			end
		end
	end

	-- Le meilleur dernier bout d'escalier avant le but.
	local bestTotal, bestEnd, bestGoal = math.huge, nil, nil
	for _, g in goals do
		if g.ends then
			if dist[g.ends] + g.cost < bestTotal then
				bestTotal, bestEnd, bestGoal = dist[g.ends] + g.cost, g.ends, g
			end
		else
			for _, e in ends do
				if e.level == g.level and dist[e] < math.huge then
					local tail = if goalField and goalField.level == g.level
						then nav.fieldDistance(grids[g.level], goalField.field, e.point)
						elseif e.field then nav.fieldDistance(grids[g.level], e.field, to)
						else math.huge
					if dist[e] + tail < bestTotal then
						bestTotal, bestEnd, bestGoal = dist[e] + tail, e, g
					end
				end
			end
		end
	end
	return bestTotal, bestEnd, bestGoal, prev, first
end

-- Longueur d'un chemin (points à suivre depuis `from`).
function NavMap.length(from: Vector3, points: { Vector3 }): number
	local total, at = 0, from
	for _, p in points do
		total += flat(at, p)
		at = p
	end
	return total
end

-- Raccorde le départ et l'arrivée à la grille : → départ, points à suivre avant, arrivée, points à
-- suivre après ; nil si l'un des deux est inaccessible.
local function ends(
	map: Map,
	from: Vector3,
	to: Vector3,
	goalField: Field?
): (Vector3?, { Vector3 }, Vector3, { Vector3 })
	local before, after = {}, {}
	local start, goal = from, to
	if not NavMap.stairAt(map, from) then
		local points = join(map, from)
		if not points then
			return nil, before, goal, after
		end
		start = points[#points]
		if start ~= from then
			before = points
		end
	end
	if not goalField and not NavMap.stairAt(map, to) then
		local points = join(map, to)
		if not points then
			return nil, before, goal, after
		end
		goal = points[#points]
		for i = #points - 1, 1, -1 do
			table.insert(after, points[i])
		end
	end
	return start, before, goal, after
end

function NavMap.distance(map: Map, from: Vector3, to: Vector3, goalField: Field?): number
	local start, before, goal, after = ends(map, from, to, goalField)
	if not start then
		return math.huge
	end
	local extra = NavMap.length(from, before) + NavMap.length(goal, after)
	from, to = start, goal
	local starts, fromStair = optionsOf(map, from)
	local goals, toStair = optionsOf(map, to)
	if fromStair and fromStair == toStair then
		return (to - from).Magnitude + extra
	end
	if not fromStair and not toStair and starts[1].level == goals[1].level then
		local level = starts[1].level
		local d
		if goalField and goalField.level == level then
			d = map.nav.fieldDistance(map.grids[level], goalField.field, from)
		else
			local points = map.nav.findPath(map.grids[level], from, to)
			d = if points then NavMap.length(from, points) else math.huge
		end
		if d < math.huge then
			return d + extra
		end
	end
	return (byStairs(map, from, to, starts, goals, goalField)) + extra
end

-- Chemin entre deux points de la grille (ou d'un escalier).
local function between(map: Map, from: Vector3, to: Vector3, goalField: Field?): { Vector3 }?
	local nav, grids = map.nav, map.grids
	local starts, fromStair = optionsOf(map, from)
	local goals, toStair = optionsOf(map, to)
	if fromStair and fromStair == toStair then
		return { to } -- sur la même rampe : tout droit
	end
	-- Même étage, hors des escaliers : le chemin de la grille.
	if not fromStair and not toStair and starts[1].level == goals[1].level then
		local level = starts[1].level
		local points = if goalField and goalField.level == level
			then nav.followField(grids[level], goalField.field, from)
			else nav.findPath(grids[level], from, to)
		if points then
			return points
		end
	end
	local _, bestEnd, bestGoal, prev, first = byStairs(map, from, to, starts, goals, goalField)
	if not bestEnd then
		return nil
	end

	local chain = {}
	local e = bestEnd
	while e do
		table.insert(chain, 1, e)
		e = prev[e]
	end
	local points = {}
	local function add(list: { Vector3 }?): boolean
		if not list then
			return false
		end
		for _, p in list do
			table.insert(points, p)
		end
		return true
	end
	local head = chain[1]
	if first[head] and first[head].ends then
		table.insert(points, head.point) -- sur la rampe : on finit de monter ou de descendre
	elseif not add(nav.followField(grids[head.level], head.field, from)) then
		return nil
	end
	for i = 2, #chain do
		local a, b = chain[i - 1], chain[i]
		if a.partner == b then
			table.insert(points, b.point) -- la rampe, tout droit
		elseif not add(nav.followField(grids[b.level], b.field, a.point)) then
			return nil
		end
	end
	local last = chain[#chain]
	if bestGoal.ends then
		table.insert(points, to)
	elseif goalField and goalField.level == last.level then
		if not add(nav.followField(grids[last.level], goalField.field, last.point)) then
			return nil
		end
	elseif not add(nav.findPath(grids[last.level], last.point, to)) then
		return nil
	end
	return points
end

-- Chemin de `from` à `to` (le dernier point est le but, ou le plus près possible), ou nil.
-- `goalField` : carte des distances du but (NavMap.field), s'il en a une.
function NavMap.findPath(map: Map, from: Vector3, to: Vector3, goalField: Field?): { Vector3 }?
	local start, before, goal, after = ends(map, from, to, goalField)
	local middle = if start then between(map, start, goal, goalField) else nil
	if not middle then
		return nil
	end
	local points = before
	for _, list in { middle, after } do
		for _, p in list do
			table.insert(points, p)
		end
	end
	return points
end

-- Carte des distances d'un but fixe (dépôt d'une cage, point de ronde), sur son étage.
function NavMap.field(map: Map, to: Vector3, breathe: (() -> ())?): Field?
	local level = NavMap.levelOf(map, to.Y)
	local f = map.nav.field(map.grids[level], to, breathe)
	if not f then
		return nil
	end
	return { level = level, field = f, goal = to }
end

function NavMap.followField(map: Map, field: Field, from: Vector3): { Vector3 }?
	return NavMap.findPath(map, from, field.goal, field)
end

-- Pièces sur lesquelles Moui marche : planchers (et ce qui dépasse à peine : seuils, plinthes),
-- et rampes des escaliers. `options` : les mêmes que NavMap.build.
function NavMap.ground(parts: { Instance }, options: Options): { BasePart }
	local step = options.step or 0.6
	local list = {}
	for _, inst in parts do
		if not inst:IsA("BasePart") then
			continue
		end
		local part = inst :: BasePart
		if not part.CanCollide then
			continue
		end
		local cf, size = part.CFrame, part.Size
		local up = math.abs(cf.UpVector.Y)
		local half = math.abs(cf.RightVector.Y) * size.X / 2 + up * size.Y / 2 + math.abs(cf.LookVector.Y) * size.Z / 2
		local pos = cf.Position
		local keep = false
		if half * 2 <= SLAB then
			for _, level in options.levels do
				local top = pos.Y + half - level.y
				if top >= -step and top <= step then
					keep = true
					break
				end
			end
		end
		if not keep and up > 0.5 and up < 0.999 then
			local stairs: { StairSpec } = options.stairs or {}
			for _, s in stairs do
				local r = s.rect
				if
					pos.X > r[1]
					and pos.X < r[3]
					and pos.Z > r[2]
					and pos.Z < r[4]
					and size.X * size.Z > 20 -- la rampe, pas une main courante
					and pos.Y > options.levels[s.from].y - 1
					and pos.Y < options.levels[s.to].y + 1
				then
					keep = true
					break
				end
			end
		end
		if keep then
			table.insert(list, part)
		end
	end
	return list
end

return NavMap
