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
	    lineFree, snap, findPath, field, followField, advance.
	    Sur un même étage, c'est le chemin de la grille. Sinon, Dijkstra sur les bouts des
	    escaliers : les distances entre eux viennent de cartes des distances calculées une
	    fois (NavGrid.field), chaque morceau du chemin se suit comme sur une grille, et sur
	    la rampe on va tout droit d'un bout à l'autre.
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
	stairs: { any },
	ends: { any },
}
export type Field = { level: number, field: any, goal: Vector3 }

local NavMap = {}

local LEVEL_MARGIN = 1.5 -- un point compte pour l'étage dont le sol est à moins de ça en dessous
local ON_STAIR = 0.15 -- sur la rampe : plus haut que le sol du bas, plus bas que celui du haut
local NEAR_END = 1.5 -- à moins de ça de l'axe d'un escalier, près d'un bout : sur l'escalier
local AXIS = 0.5 -- pour aller tout droit d'un bout à l'autre : bien dans l'axe (pas en biais)

local function flat(a: Vector3, b: Vector3): number
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

function NavMap.build(nav: any, parts: { Instance }, options: Options): Map
	local levels = options.levels
	local grids = {}
	for i, level in levels do
		grids[i] = nav.build(parts, {
			bounds = level.bounds or options.bounds,
			cell = options.cell,
			radius = options.radius,
			height = options.height,
			step = options.step,
			floor = level.y,
			voids = level.voids,
			breathe = options.breathe,
		})
	end
	local map: Map = { nav = nav, levels = levels, grids = grids, stairs = {}, ends = {} }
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

-- Chemin de `from` à `to` (le dernier point est le but), ou nil. `goalField` : carte des
-- distances du but (NavMap.field), s'il en a une.
function NavMap.findPath(map: Map, from: Vector3, to: Vector3, goalField: Field?): { Vector3 }?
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

	-- Dijkstra sur les bouts des escaliers.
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

-- Suivi d'un chemin, comme NavGrid.advance : le point à viser depuis `position` et son
-- numéro (nil : arrivé). On passe au point suivant dès que la ligne droite est libre (d'un
-- étage à l'autre : seulement le long d'un escalier, une fois à son pied).
function NavMap.advance(
	map: Map,
	points: { Vector3 },
	index: number,
	position: Vector3,
	reached: number
): (Vector3?, number)
	local target = points[index]
	while target do
		local distance = flat(target, position)
		local after = points[index + 1]
		local onward = after == nil or distance < 0.3 or NavMap.lineFree(map, position, after)
		if distance >= reached or not onward then
			break
		end
		index += 1
		target = points[index]
	end
	if not target then
		return nil, index
	end
	local after = points[index + 1]
	if after and NavMap.lineFree(map, position, after) then
		return after, index + 1
	end
	return target, index
end

return NavMap
