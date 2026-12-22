--!native
--[[
	Carte de navigation de Moui : une grille au sol construite d'après les vraies pièces de
	l'internat (logique pure, sans require, testée par dev/tests/nav.test.luau).

	  NavGrid.build(parts, options) → grille. Une case est « bloquée » si le centre de Moui
	    y passerait à moins de `radius` d'un obstacle (pièce qui collisionne, entre `step` et
	    `height` de haut : on enjambe les flaques, pas les lits). La couche « solide » marque
	    les obstacles eux-mêmes (pour ne jamais rattacher un point de l'autre côté d'un mur).
	  NavGrid.lineFree(grille, a, b) → vrai si Moui peut aller tout droit de a à b.
	  NavGrid.reach(grille, a, b) → pareil, même si a frôle un mur (élan pris dans un virage) :
	    les premiers studs peuvent être sur des cases bloquées, jamais à travers un obstacle.
	  NavGrid.near(grille, p, distance) → endroits où l'on arrive à pied depuis p sans faire plus
	    de `distance` studs (un tous les 2 studs) : pas ce qui est derrière un mur.
	  NavGrid.snap(grille, p, distance, zone?) → p, ou le point libre le plus proche (sans
	    traverser de mur, sauf si p est dedans), ou nil. `zone` : seulement dans cette zone.
	  NavGrid.zoneAt(grille, p) → numéro de la zone libre où se trouve p (0 : bloqué, dehors).
	  NavGrid.join(fine, grille, zone, p, distance) → chemin de p jusqu'à la zone `zone` de
	    `grille` à travers une grille plus fine (moins de rayon) : { point de départ, …, point de la
	    zone }, ou nil. Pour se faufiler entre deux lits.
	  NavGrid.findPath(grille, départ, but) → points à suivre (le dernier est le but), ou nil.
	    A* sur 8 directions (jamais en coupant un coin), puis lissage : on ne garde que les
	    points où il faut tourner. Les zones fermées (intérieur d'une cage) sont repérées à
	    la construction : pas de recherche inutile.
	  NavGrid.field(grille, but) / NavGrid.followField(grille, carte, départ) : pour un but
	    fixe (dépôt d'une cage, point de ronde), une carte des distances calculée une fois,
	    puis un chemin depuis n'importe où sans recherche.

	Les positions sont des Vector3 ; seuls X et Z comptent (Y est recopié).
	Une grille par étage (Moui/NavMap les relie par les escaliers) : `floor` est la hauteur
	du sol de l'étage (step et height se comptent depuis ce sol), `voids` les trous du sol
	(le vide au-dessus d'un escalier), bloqués comme un obstacle mais pas « solides » : un
	point au bord du vide se rattache au palier.

	`breathe` (options.breathe, ou dernier argument de NavGrid.field) : fonction appelée souvent
	pendant les longs calculs, qui peut attendre l'image suivante (MouiService) : le serveur ne
	se fige pas. Le résultat est le même.
]]

export type Options = {
	bounds: { number }, -- x1, z1, x2, z2
	cell: number?, -- taille d'une case (studs)
	radius: number, -- distance minimale entre le centre de Moui et un obstacle
	height: number, -- au-dessus, un obstacle ne gêne pas (plafonnier, linteau)
	step: number?, -- en dessous, il l'enjambe
	floor: number?, -- hauteur du sol de l'étage (0 par défaut)
	voids: { { number } }?, -- trous du sol : { x1, z1, x2, z2 }
	breathe: (() -> ())?,
}

export type Grid = {
	x1: number,
	z1: number,
	cell: number,
	nx: number,
	nz: number,
	radius: number,
	blocked: buffer,
	solid: buffer,
	zone: buffer, -- numéro de la zone libre de chaque case (u16) : 0 = bloquée
	-- Mémoire de travail de l'A* (réutilisée d'une recherche à l'autre).
	search: number,
	seen: buffer,
	closed: buffer,
	g: buffer,
	from: buffer,
}

local NavGrid = {}

local SQRT2 = math.sqrt(2)

function NavGrid.build(parts: { Instance }, options: Options): Grid
	local bounds = options.bounds
	local cell = options.cell or 1
	local x1, z1 = bounds[1], bounds[2]
	local nx = math.ceil((bounds[3] - x1) / cell - 1e-9)
	local nz = math.ceil((bounds[4] - z1) / cell - 1e-9)
	local n = nx * nz
	local blocked = buffer.create(n)
	local solid = buffer.create(n)
	local radius = options.radius
	local r2 = radius * radius
	local s2 = (cell * 0.5) ^ 2
	local floor = options.floor or 0
	local step = floor + (options.step or 0.6)
	local height = floor + options.height

	local breathe = options.breathe
	for number, inst in parts do
		if breathe and number % 64 == 0 then
			breathe()
		end
		if not inst:IsA("BasePart") then
			continue
		end
		local part = inst :: BasePart
		if not part.CanCollide then
			continue
		end
		local cf, size = part.CFrame, part.Size
		local rv, uv, lv = cf.RightVector, cf.UpVector, cf.LookVector
		local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
		local pos = cf.Position
		-- Boîte englobante alignée sur les axes.
		local ey = math.abs(rv.Y) * hx + math.abs(uv.Y) * hy + math.abs(lv.Y) * hz
		if pos.Y + ey <= step or pos.Y - ey >= height then
			continue
		end
		local ex = math.abs(rv.X) * hx + math.abs(uv.X) * hy + math.abs(lv.X) * hz
		local ez = math.abs(rv.Z) * hx + math.abs(uv.Z) * hy + math.abs(lv.Z) * hz
		-- Emprise au sol : le rectangle tourné si la pièce est droite, sinon sa boîte.
		local rx, rz, lx, lz, fx, fz
		if math.abs(uv.Y) > 0.999 then
			rx, rz, lx, lz, fx, fz = rv.X, rv.Z, lv.X, lv.Z, hx, hz
		else
			rx, rz, lx, lz, fx, fz = 1, 0, 0, 1, ex, ez
		end
		local px, pz = pos.X, pos.Z
		local i0 = math.max(0, math.floor((px - ex - radius - x1) / cell))
		local i1 = math.min(nx - 1, math.floor((px + ex + radius - x1) / cell))
		local j0 = math.max(0, math.floor((pz - ez - radius - z1) / cell))
		local j1 = math.min(nz - 1, math.floor((pz + ez + radius - z1) / cell))
		for j = j0, j1 do
			local dz = z1 + (j + 0.5) * cell - pz
			for i = i0, i1 do
				local dx = x1 + (i + 0.5) * cell - px
				local u = math.max(math.abs(dx * rx + dz * rz) - fx, 0)
				local v = math.max(math.abs(dx * lx + dz * lz) - fz, 0)
				local d2 = u * u + v * v
				if d2 < r2 then
					local k = j * nx + i
					buffer.writeu8(blocked, k, 1)
					if d2 < s2 then
						buffer.writeu8(solid, k, 1)
					end
				end
			end
		end
	end

	-- Trous du sol : on n'y marche pas (ni à moins de `radius` du bord).
	local voids: { { number } } = options.voids or {}
	for _, v in voids do
		local i0 = math.max(0, math.floor((v[1] - radius - x1) / cell))
		local i1 = math.min(nx - 1, math.floor((v[3] + radius - x1) / cell))
		local j0 = math.max(0, math.floor((v[2] - radius - z1) / cell))
		local j1 = math.min(nz - 1, math.floor((v[4] + radius - z1) / cell))
		for j = j0, j1 do
			local cz = z1 + (j + 0.5) * cell
			local v2 = math.max(v[2] - cz, cz - v[4], 0)
			for i = i0, i1 do
				local cx = x1 + (i + 0.5) * cell
				local u = math.max(v[1] - cx, cx - v[3], 0)
				if u * u + v2 * v2 < r2 then
					buffer.writeu8(blocked, j * nx + i, 1)
				end
			end
		end
	end

	-- Zones : cases libres reliées entre elles (un chemin n'existe que dans une même zone).
	local zone = buffer.create(n * 2)
	local count = 0
	local queue = {}
	for k0 = 0, n - 1 do
		if buffer.readu8(blocked, k0) ~= 0 or buffer.readu16(zone, k0 * 2) ~= 0 then
			continue
		end
		count = math.min(count + 1, 65535)
		buffer.writeu16(zone, k0 * 2, count)
		table.clear(queue)
		queue[1] = k0
		local head = 1
		while head <= #queue do
			local k = queue[head]
			head += 1
			if breathe and head % 1024 == 0 then
				breathe()
			end
			local i, j = k % nx, k // nx
			for _, nk in
				{
					if i > 0 then k - 1 else -1,
					if i < nx - 1 then k + 1 else -1,
					if j > 0 then k - nx else -1,
					if j < nz - 1 then k + nx else -1,
				}
			do
				if nk >= 0 and buffer.readu8(blocked, nk) == 0 and buffer.readu16(zone, nk * 2) == 0 then
					buffer.writeu16(zone, nk * 2, count)
					table.insert(queue, nk)
				end
			end
		end
	end

	return {
		x1 = x1,
		z1 = z1,
		cell = cell,
		nx = nx,
		nz = nz,
		radius = radius,
		blocked = blocked,
		solid = solid,
		zone = zone,
		search = 0,
		seen = buffer.create(n * 4),
		closed = buffer.create(n * 4),
		g = buffer.create(n * 4),
		from = buffer.create(n * 4),
	}
end

-- Case qui contient (x, z), ou nil hors de la grille.
local function index(grid: Grid, x: number, z: number): number?
	local i = math.floor((x - grid.x1) / grid.cell)
	local j = math.floor((z - grid.z1) / grid.cell)
	if i < 0 or j < 0 or i >= grid.nx or j >= grid.nz then
		return nil
	end
	return j * grid.nx + i
end
NavGrid.index = index

local function centerOf(grid: Grid, k: number): (number, number)
	local i, j = k % grid.nx, k // grid.nx
	return grid.x1 + (i + 0.5) * grid.cell, grid.z1 + (j + 0.5) * grid.cell
end
NavGrid.centerOf = centerOf

-- Vrai si toutes les cases sous le segment sont libres dans `layer` (on ignore les
-- `skip` premiers studs : le point de départ peut être collé à un mur).
local function segmentFree(grid: Grid, layer: buffer, ax: number, az: number, bx: number, bz: number, skip: number)
	local dx, dz = bx - ax, bz - az
	local length = math.sqrt(dx * dx + dz * dz)
	local spacing = grid.cell * 0.25
	local steps = math.max(1, math.ceil(length / spacing))
	for s = 0, steps do
		if s * spacing >= skip then
			local t = s / steps
			local k = index(grid, ax + dx * t, az + dz * t)
			if k == nil or buffer.readu8(layer, k) ~= 0 then
				return false
			end
		end
	end
	return true
end

function NavGrid.isFree(grid: Grid, p: Vector3): boolean
	local k = index(grid, p.X, p.Z)
	return k ~= nil and buffer.readu8(grid.blocked, k) == 0
end

function NavGrid.lineFree(grid: Grid, a: Vector3, b: Vector3): boolean
	return segmentFree(grid, grid.blocked, a.X, a.Z, b.X, b.Z, 0)
end

local LEAVE = 2 -- studs, au plus, pour sortir d'une case bloquée

function NavGrid.reach(grid: Grid, a: Vector3, b: Vector3): boolean
	if NavGrid.isFree(grid, a) then
		return NavGrid.lineFree(grid, a, b)
	end
	return segmentFree(grid, grid.blocked, a.X, a.Z, b.X, b.Z, LEAVE)
		and segmentFree(grid, grid.solid, a.X, a.Z, b.X, b.Z, 0)
end

function NavGrid.zoneAt(grid: Grid, p: Vector3): number
	local k = index(grid, p.X, p.Z)
	return if k then buffer.readu16(grid.zone, k * 2) else 0
end

function NavGrid.snap(grid: Grid, p: Vector3, distance: number, zone: number?): Vector3?
	local here = NavGrid.zoneAt(grid, p)
	if here ~= 0 and (zone == nil or here == zone) then
		return p
	end
	-- Dans un mur (ça ne devrait pas arriver) : n'importe quel côté fera l'affaire.
	local at = index(grid, p.X, p.Z)
	local inside = at ~= nil and buffer.readu8(grid.solid, at) ~= 0
	local cell = grid.cell
	local ci = math.floor((p.X - grid.x1) / cell)
	local cj = math.floor((p.Z - grid.z1) / cell)
	local r = math.ceil(distance / cell)
	local best, bestD = nil, distance * distance
	for j = math.max(0, cj - r), math.min(grid.nz - 1, cj + r) do
		for i = math.max(0, ci - r), math.min(grid.nx - 1, ci + r) do
			local k = j * grid.nx + i
			local z = buffer.readu16(grid.zone, k * 2)
			if z ~= 0 and (zone == nil or z == zone) then
				local cx, cz = centerOf(grid, k)
				local d = (cx - p.X) ^ 2 + (cz - p.Z) ^ 2
				if d < bestD and (inside or segmentFree(grid, grid.solid, p.X, p.Z, cx, cz, cell * 0.75)) then
					best, bestD = k, d
				end
			end
		end
	end
	if not best then
		return nil
	end
	local cx, cz = centerOf(grid, best)
	return Vector3.new(cx, p.Y, cz)
end

function NavGrid.near(grid: Grid, p: Vector3, distance: number): { Vector3 }
	local start = NavGrid.snap(grid, p, 6)
	if not start then
		return {}
	end
	local nx, nz = grid.nx, grid.nz
	local first = index(grid, start.X, start.Z) :: number
	local reach = distance / grid.cell
	local every = math.max(1, math.round(2 / grid.cell))
	local found = {}
	local queue, dist = { first }, { [first] = 0 }
	local head = 1
	while head <= #queue do
		local k = queue[head]
		head += 1
		local d = dist[k]
		local i, j = k % nx, k // nx
		if i % every == 0 and j % every == 0 then
			local x, z = centerOf(grid, k)
			table.insert(found, Vector3.new(x, p.Y, z))
		end
		-- (Largeur d'abord, 4 directions : au plus 1,4 fois plus long qu'en diagonale.)
		if d + 1 > reach * 1.2 then
			continue
		end
		for _, nk in
			{
				if i > 0 then k - 1 else -1,
				if i < nx - 1 then k + 1 else -1,
				if j > 0 then k - nx else -1,
				if j < nz - 1 then k + nx else -1,
			}
		do
			if nk >= 0 and dist[nk] == nil and buffer.readu8(grid.blocked, nk) == 0 then
				dist[nk] = d + 1
				table.insert(queue, nk)
			end
		end
	end
	return found
end

-- Tas binaire (plus petit f en haut) pour l'A*.
local heapK: { number } = {}
local heapF: { number } = {}
local heapSize = 0

local function push(k: number, f: number)
	heapSize += 1
	local i = heapSize
	while i > 1 do
		local parent = i // 2
		if heapF[parent] <= f then
			break
		end
		heapK[i], heapF[i] = heapK[parent], heapF[parent]
		i = parent
	end
	heapK[i], heapF[i] = k, f
end

local function pop(): number
	local top = heapK[1]
	local k, f = heapK[heapSize], heapF[heapSize]
	heapSize -= 1
	local i = 1
	while true do
		local child = i * 2
		if child > heapSize then
			break
		end
		if child < heapSize and heapF[child + 1] < heapF[child] then
			child += 1
		end
		if heapF[child] >= f then
			break
		end
		heapK[i], heapF[i] = heapK[child], heapF[child]
		i = child
	end
	if heapSize > 0 then
		heapK[i], heapF[i] = k, f
	end
	return top
end

-- Un peu plus que la distance restante : l'A* fouille moins de cases (le chemin est lissé
-- ensuite, il reste presque le plus court).
local GREED = 2

-- Cases de `start` à `goal` (incluses), ou nil s'il n'y a pas de chemin.
local function astar(grid: Grid, start: number, goal: number): { number }?
	grid.search += 1
	local search = grid.search
	local nx, nz = grid.nx, grid.nz
	local blocked, seen, closed, g, from = grid.blocked, grid.seen, grid.closed, grid.g, grid.from
	local gi, gj = goal % nx, goal // nx
	local current, base = 0, 0

	local function visit(nk: number, cost: number)
		if buffer.readu8(blocked, nk) ~= 0 or buffer.readu32(closed, nk * 4) == search then
			return
		end
		local ng = base + cost
		if buffer.readu32(seen, nk * 4) ~= search or ng < buffer.readf32(g, nk * 4) then
			buffer.writeu32(seen, nk * 4, search)
			buffer.writef32(g, nk * 4, ng)
			buffer.writei32(from, nk * 4, current)
			local dx, dz = math.abs(nk % nx - gi), math.abs(nk // nx - gj)
			local h = if dx > dz then dx + (SQRT2 - 1) * dz else dz + (SQRT2 - 1) * dx
			push(nk, ng + h * GREED)
		end
	end

	heapSize = 0
	buffer.writeu32(seen, start * 4, search)
	buffer.writef32(g, start * 4, 0)
	buffer.writei32(from, start * 4, -1)
	push(start, 0)
	while heapSize > 0 do
		local k = pop()
		if buffer.readu32(closed, k * 4) == search then
			continue
		end
		if k == goal then
			local cells = {}
			while k >= 0 do
				table.insert(cells, k)
				k = buffer.readi32(from, k * 4)
			end
			-- À l'endroit : du départ au but.
			local count = #cells
			for c = 1, count // 2 do
				cells[c], cells[count + 1 - c] = cells[count + 1 - c], cells[c]
			end
			return cells
		end
		buffer.writeu32(closed, k * 4, search)
		current, base = k, buffer.readf32(g, k * 4)
		local i, j = k % nx, k // nx
		local w = i > 0 and buffer.readu8(blocked, k - 1) == 0
		local e = i < nx - 1 and buffer.readu8(blocked, k + 1) == 0
		local n = j > 0 and buffer.readu8(blocked, k - nx) == 0
		local s = j < nz - 1 and buffer.readu8(blocked, k + nx) == 0
		if w then
			visit(k - 1, 1)
		end
		if e then
			visit(k + 1, 1)
		end
		if n then
			visit(k - nx, 1)
		end
		if s then
			visit(k + nx, 1)
		end
		-- En diagonale seulement si les deux cases voisines sont libres (pas de coin coupé).
		if w and n then
			visit(k - nx - 1, SQRT2)
		end
		if e and n then
			visit(k - nx + 1, SQRT2)
		end
		if w and s then
			visit(k + nx - 1, SQRT2)
		end
		if e and s then
			visit(k + nx + 1, SQRT2)
		end
	end
	return nil
end

-- Cases → points à suivre : on garde les cases où le chemin tourne, puis on va tout droit
-- le plus loin possible depuis chaque point gardé.
local function smooth(grid: Grid, from: Vector3, start: Vector3, goal: Vector3, cells: { number }): { Vector3 }
	local points = { start }
	for c = 2, #cells - 1 do
		local before, here, after = cells[c - 1], cells[c], cells[c + 1]
		if here - before ~= after - here then
			local cx, cz = centerOf(grid, here)
			table.insert(points, Vector3.new(cx, goal.Y, cz))
		end
	end
	table.insert(points, goal)
	local result = {}
	if start ~= from then
		table.insert(result, start) -- d'abord se décoller du mur
	end
	local anchor = 1
	while anchor < #points do
		local reach = anchor + 1
		while reach < #points and NavGrid.lineFree(grid, points[anchor], points[reach + 1]) do
			reach += 1
		end
		table.insert(result, points[reach])
		anchor = reach
	end
	return result
end

function NavGrid.join(fine: Grid, grid: Grid, zone: number, p: Vector3, distance: number): { Vector3 }?
	local start = NavGrid.snap(fine, p, 4)
	if not start then
		return nil
	end
	local nx, nz = fine.nx, fine.nz
	local first = index(fine, start.X, start.Z) :: number
	local reach = distance / fine.cell
	local from, dist = { [first] = first }, { [first] = 0 }
	local queue = { first }
	local head = 1
	while head <= #queue do
		local k = queue[head]
		head += 1
		-- (Mêmes cases dans les deux grilles : même taille, même origine.)
		if buffer.readu16(grid.zone, k * 2) == zone then
			local cells = { k }
			while from[k] ~= k do
				k = from[k]
				table.insert(cells, 1, k)
			end
			local x, z = centerOf(fine, cells[#cells])
			return smooth(fine, start, start, Vector3.new(x, p.Y, z), cells)
		end
		local d = dist[k]
		if d >= reach then
			continue
		end
		local i, j = k % nx, k // nx
		for _, nk in
			{
				if i > 0 then k - 1 else -1,
				if i < nx - 1 then k + 1 else -1,
				if j > 0 then k - nx else -1,
				if j < nz - 1 then k + nx else -1,
			}
		do
			if nk >= 0 and dist[nk] == nil and buffer.readu8(fine.blocked, nk) == 0 then
				dist[nk], from[nk] = d + 1, k
				table.insert(queue, nk)
			end
		end
	end
	return nil
end

function NavGrid.findPath(grid: Grid, from: Vector3, to: Vector3): { Vector3 }?
	local start = NavGrid.snap(grid, from, 4)
	local goal = NavGrid.snap(grid, to, 6)
	if not (start and goal) then
		return nil
	end
	local sk = index(grid, start.X, start.Z) :: number
	local gk = index(grid, goal.X, goal.Z) :: number
	if buffer.readu16(grid.zone, sk * 2) ~= buffer.readu16(grid.zone, gk * 2) then
		return nil -- pas dans la même zone : inutile de chercher
	end
	local cells = astar(grid, sk, gk)
	if not cells then
		return nil
	end
	return smooth(grid, from, start, goal, cells)
end

-- Carte des distances jusqu'à un but fixe (le dépôt d'une cage) : calculée une fois, elle
-- donne ensuite le chemin depuis n'importe où sans recherche (NavGrid.followField).
export type Field = { goal: Vector3, cell: number, dist: buffer }

local FAR = 1e30

function NavGrid.field(grid: Grid, to: Vector3, breathe: (() -> ())?): Field?
	local goal = NavGrid.snap(grid, to, 6)
	if not goal then
		return nil
	end
	local nx, nz = grid.nx, grid.nz
	local blocked = grid.blocked
	local gk = index(grid, goal.X, goal.Z) :: number
	local dist = buffer.create(nx * nz * 4)
	buffer.fill(dist, 0, 0x7F) -- 3,4e38 partout : pas encore atteint
	local base = 0
	local function visit(nk: number, cost: number)
		local nd = base + cost
		if buffer.readu8(blocked, nk) == 0 and nd < buffer.readf32(dist, nk * 4) then
			buffer.writef32(dist, nk * 4, nd)
			push(nk, buffer.readf32(dist, nk * 4)) -- la valeur arrondie, comme celle rangée
		end
	end
	heapSize = 0
	buffer.writef32(dist, gk * 4, 0)
	push(gk, 0)
	local count = 0
	while heapSize > 0 do
		count += 1
		if breathe and count % 512 == 0 then
			-- Une autre recherche peut passer pendant la pause : elle prend un autre tas.
			local keepK, keepF, keepSize = heapK, heapF, heapSize
			heapK, heapF, heapSize = {}, {}, 0
			breathe()
			heapK, heapF, heapSize = keepK, keepF, keepSize
		end
		local f = heapF[1]
		local k = pop()
		if f > buffer.readf32(dist, k * 4) then
			continue -- déjà atteinte par un chemin plus court
		end
		base = f
		local i, j = k % nx, k // nx
		local w = i > 0 and buffer.readu8(blocked, k - 1) == 0
		local e = i < nx - 1 and buffer.readu8(blocked, k + 1) == 0
		local n = j > 0 and buffer.readu8(blocked, k - nx) == 0
		local s = j < nz - 1 and buffer.readu8(blocked, k + nx) == 0
		if w then
			visit(k - 1, 1)
		end
		if e then
			visit(k + 1, 1)
		end
		if n then
			visit(k - nx, 1)
		end
		if s then
			visit(k + nx, 1)
		end
		if w and n then
			visit(k - nx - 1, SQRT2)
		end
		if e and n then
			visit(k - nx + 1, SQRT2)
		end
		if w and s then
			visit(k + nx - 1, SQRT2)
		end
		if e and s then
			visit(k + nx + 1, SQRT2)
		end
	end
	return { goal = goal, cell = gk, dist = dist }
end

-- Longueur (studs) du chemin de `from` au but d'une carte des distances, ou math.huge.
function NavGrid.fieldDistance(grid: Grid, field: Field, from: Vector3): number
	local start = NavGrid.snap(grid, from, 4)
	if not start then
		return math.huge
	end
	local k = index(grid, start.X, start.Z) :: number
	local d = buffer.readf32(field.dist, k * 4)
	if d > FAR then
		return math.huge
	end
	local dx, dz = start.X - from.X, start.Z - from.Z
	return d * grid.cell + math.sqrt(dx * dx + dz * dz)
end

-- Chemin depuis `from` vers le but d'une carte des distances : on descend la pente.
function NavGrid.followField(grid: Grid, field: Field, from: Vector3): { Vector3 }?
	local start = NavGrid.snap(grid, from, 4)
	if not start then
		return nil
	end
	local nx, nz = grid.nx, grid.nz
	local blocked, dist = grid.blocked, field.dist
	local k = index(grid, start.X, start.Z) :: number
	if buffer.readf32(dist, k * 4) > FAR then
		return nil -- pas de chemin d'ici
	end
	local cells = { k }
	for _ = 1, nx * nz do
		if k == field.cell then
			return smooth(grid, from, start, field.goal, cells)
		end
		local i, j = k % nx, k // nx
		local w = i > 0 and buffer.readu8(blocked, k - 1) == 0
		local e = i < nx - 1 and buffer.readu8(blocked, k + 1) == 0
		local n = j > 0 and buffer.readu8(blocked, k - nx) == 0
		local s = j < nz - 1 and buffer.readu8(blocked, k + nx) == 0
		local best, bestD = nil, buffer.readf32(dist, k * 4)
		local function try(nk: number, ok: boolean)
			if ok then
				local d = buffer.readf32(dist, nk * 4)
				if d < bestD then
					best, bestD = nk, d
				end
			end
		end
		try(k - 1, w)
		try(k + 1, e)
		try(k - nx, n)
		try(k + nx, s)
		try(k - nx - 1, w and n)
		try(k - nx + 1, e and n)
		try(k + nx - 1, w and s)
		try(k + nx + 1, e and s)
		if not best then
			return nil
		end
		k = best
		table.insert(cells, k)
	end
	return nil
end

return NavGrid
