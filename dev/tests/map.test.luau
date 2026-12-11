--[[
	Vérifie la carte de l'internat sans Roblox Studio : lune run dev/tests/map.test.luau [export.json]

	  - construction sans erreur, pièces ancrées, aucune valeur NaN ;
	  - étiquettes attendues : 4 cages, la nourriture, la sortie, les cachettes, la ronde ;
	  - aucun meuble ne traverse un mur (il se verrait de l'autre côté) ;
	  - chemins sur une grille de 0,5 stud : depuis l'apparition, un joueur atteint la
	    nourriture, la sortie, les cages, les cachettes et toute la ronde ; Moui (plus large
	    et plus grand) fait toute sa ronde et atteint les cages.

	Avec un chemin de fichier en argument, exporte aussi les pièces et la grille en JSON
	(pour dessiner un plan vu du dessus).
]]

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")
local Check = require("./lib/check")
local load = require("./lib/load")

local Instance = roblox.Instance
local CFrame = roblox.CFrame
local check = Check.check

local Builder = load("src/server/Map/Builder.luau")
local Plan = load("src/server/Map/Plan.luau")

-- ------------------------------------------------------------------ construction

local root = Instance.new("Folder")
root.Name = "Internat"
local started = os.clock()
local ok, result = pcall(Plan.build, Builder, root)
check("construction sans erreur", ok, tostring(result))
if not ok then
	Check.finish("Carte")
end
print(`Internat : {result} éléments en {math.round((os.clock() - started) * 1000)} ms.`)

local parts = {}
local spawns = 0
local tags: { [string]: { Instance } } = {}
for _, inst in root:GetDescendants() do
	if inst:IsA("BasePart") then
		table.insert(parts, inst)
	end
	if inst:IsA("SpawnLocation") then
		spawns += 1
	end
	for _, tag in inst:GetTags() do
		tags[tag] = tags[tag] or {}
		table.insert(tags[tag], inst)
	end
end
local function tagged(tag: string): { Instance }
	return tags[tag] or {}
end

check("compte des éléments", result == #parts, `{result} comptés, {#parts} pièces`)
check("4 apparitions", spawns == #Plan.Spawns and spawns == 4, tostring(spawns))
check("4 cages", #tagged("Cage") == 4, tostring(#tagged("Cage")))
check("1 nourriture", #tagged("Nourriture") == 1, tostring(#tagged("Nourriture")))
check("1 sortie", #tagged("Sortie") == 1, tostring(#tagged("Sortie")))
check("1 clé du cadenas", #tagged("Cle") == 1, tostring(#tagged("Cle")))
local exitDoor = tagged("Sortie")[1]
check("cadenas sur la sortie", exitDoor ~= nil and exitDoor:FindFirstChild("Cadenas") ~= nil)
check("points de ronde", #tagged("PointDeRonde") == #Plan.Patrol, tostring(#tagged("PointDeRonde")))
check("au moins 12 cachettes", #tagged("Cachette") >= 12, tostring(#tagged("Cachette")))
check("des néons qui clignotent", #tagged("Clignote") >= 3, tostring(#tagged("Clignote")))
for _, cage in tagged("Cage") do
	local door = cage:FindFirstChild("Porte")
	check(`porte de cage ({cage:GetFullName()})`, door ~= nil and door:GetAttribute("Ouverte") == false)
end
local kinds = {}
for _, spot in tagged("Cachette") do
	local kind = spot:GetAttribute("Type")
	kinds[kind or "?"] = (kinds[kind or "?"] or 0) + 1
end
print(`Cachettes : {serde.encode("json", kinds)}`)

-- ------------------------------------------------------------------ géométrie

local function finite(n: number): boolean
	return n == n and math.abs(n) < 1e6
end

-- Boîte englobante (monde) d'une pièce.
local function aabb(p: BasePart)
	local cf, size = p.CFrame, p.Size
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
	local pos = cf.Position
	local ex = math.abs(r.X) * hx + math.abs(u.X) * hy + math.abs(l.X) * hz
	local ey = math.abs(r.Y) * hx + math.abs(u.Y) * hy + math.abs(l.Y) * hz
	local ez = math.abs(r.Z) * hx + math.abs(u.Z) * hy + math.abs(l.Z) * hz
	return { pos.X - ex, pos.Y - ey, pos.Z - ez, pos.X + ex, pos.Y + ey, pos.Z + ez }
end

local bad, loose, outside = 0, 0, 0
local x1, z1, x2, z2 = Plan.Bounds[1], Plan.Bounds[2], Plan.Bounds[3], Plan.Bounds[4]
local boxes: { [BasePart]: { number } } = {}
for _, p in parts do
	local pos, size = p.CFrame.Position, p.Size
	if not (finite(pos.X) and finite(pos.Y) and finite(pos.Z) and size.X > 0 and size.Y > 0 and size.Z > 0) then
		bad += 1
	end
	if not p.Anchored then
		loose += 1
	end
	local b = aabb(p)
	boxes[p] = b
	if b[1] < x1 - 1 or b[4] > x2 + 1 or b[3] < z1 - 1 or b[6] > z2 + 1 or b[2] < -2 or b[5] > Plan.Height + 1.5 then
		outside += 1
		print(`  hors du bâtiment : {p:GetFullName()}`)
	end
end
check("aucune valeur NaN ni taille nulle", bad == 0, tostring(bad))
check("tout est ancré", loose == 0, tostring(loose))
check("rien ne dépasse du bâtiment", outside == 0, tostring(outside))

-- Meubles qui traversent un mur (dépassent des deux faces sur une partie pleine du mur).
local half = Plan.Wall / 2
local crossings = {}
local mobilier = root:FindFirstChild("Mobilier")
for _, p in (if mobilier then mobilier:GetDescendants() else {}) do
	if not p:IsA("BasePart") then
		continue
	end
	local b = boxes[p]
	for _, w in Plan.Walls do
		local alongX = w.From[2] == w.To[2]
		local c = if alongX then w.From[2] else w.From[1]
		local nMin, nMax = if alongX then b[3] else b[1], if alongX then b[6] else b[4]
		if not (nMin < c - half + 0.05 and nMax > c + half - 0.05) then
			continue
		end
		local a0 = math.min(if alongX then w.From[1] else w.From[2], if alongX then w.To[1] else w.To[2]) - half
		local a1 = math.max(if alongX then w.From[1] else w.From[2], if alongX then w.To[1] else w.To[2]) + half
		local tMin, tMax = if alongX then b[1] else b[3], if alongX then b[4] else b[6]
		local s, e = math.max(tMin, a0), math.min(tMax, a1)
		if e - s <= 0.05 then
			continue
		end
		-- Partie du meuble dans une porte (sous le linteau) : pas un problème.
		local inDoor = false
		for _, d in w.Doors or {} do
			if s >= d.At - d.Width / 2 - 0.01 and e <= d.At + d.Width / 2 + 0.01 and b[5] <= d.Height then
				inDoor = true
			end
		end
		if not inDoor then
			table.insert(
				crossings,
				`{p.Parent and p.Parent.Name}/{p.Name} à ({math.round(p.CFrame.Position.X)}, {math.round(
					p.CFrame.Position.Z
				)})`
			)
		end
	end
end
check("aucun meuble ne traverse un mur", #crossings == 0, table.concat(crossings, " ; "))

-- ------------------------------------------------------------------ chemins

local CELL = 0.5
local NX = math.round((x2 - x1) / CELL)
local NZ = math.round((z2 - z1) / CELL)

local function cellOf(x: number, z: number): (number, number)
	return math.floor((x - x1) / CELL), math.floor((z - z1) / CELL)
end
local function centerOf(i: number, j: number): (number, number)
	return x1 + (i + 0.5) * CELL, z1 + (j + 0.5) * CELL
end

-- Grille des cases bloquées pour un personnage de rayon `radius` et de hauteur `height`
-- (on enjambe ce qui fait moins de 0,6 de haut).
local function blockedGrid(radius: number, height: number): buffer
	local grid = buffer.create(NX * NZ)
	local r2 = (radius - 0.01) ^ 2
	for _, p in parts do
		if not p.CanCollide then
			continue
		end
		local b = boxes[p]
		if b[5] <= 0.6 or b[2] >= height then
			continue
		end
		local cf, size = p.CFrame, p.Size
		local upright = math.abs(cf.UpVector.Y) > 0.999
		local px, pz = cf.Position.X, cf.Position.Z
		local rx, rz = cf.RightVector.X, cf.RightVector.Z
		local lx, lz = cf.LookVector.X, cf.LookVector.Z
		local hx, hz = size.X / 2, size.Z / 2
		if not upright then
			-- Pièce inclinée : sa boîte englobante, alignée sur les axes.
			px, pz = (b[1] + b[4]) / 2, (b[3] + b[6]) / 2
			rx, rz, lx, lz = 1, 0, 0, 1
			hx, hz = (b[4] - b[1]) / 2, (b[6] - b[3]) / 2
		end
		local i0, j0 = cellOf(b[1] - radius, b[3] - radius)
		local i1, j1 = cellOf(b[4] + radius, b[6] + radius)
		for i = math.max(0, i0), math.min(NX - 1, i1) do
			for j = math.max(0, j0), math.min(NZ - 1, j1) do
				local cx, cz = centerOf(i, j)
				local dx, dz = cx - px, cz - pz
				local u = math.max(math.abs(dx * rx + dz * rz) - hx, 0)
				local v = math.max(math.abs(dx * lx + dz * lz) - hz, 0)
				if u * u + v * v < r2 then
					buffer.writeu8(grid, j * NX + i, 1)
				end
			end
		end
	end
	return grid
end

-- Parcours en largeur depuis (x, z) : marque 2 les cases atteintes.
local function flood(grid: buffer, x: number, z: number): boolean
	local si, sj = cellOf(x, z)
	local start = sj * NX + si
	if buffer.readu8(grid, start) ~= 0 then
		return false
	end
	local queue, head = { start }, 1
	buffer.writeu8(grid, start, 2)
	while head <= #queue do
		local k = queue[head]
		head += 1
		local i, j = k % NX, k // NX
		for _, n in
			{
				if i > 0 then k - 1 else -1,
				if i < NX - 1 then k + 1 else -1,
				if j > 0 then k - NX else -1,
				if j < NZ - 1 then k + NX else -1,
			}
		do
			if n >= 0 and buffer.readu8(grid, n) == 0 then
				buffer.writeu8(grid, n, 2)
				table.insert(queue, n)
			end
		end
	end
	return true
end

-- Vrai si une case atteinte est à moins de `distance` (à plat) du point.
local function reaches(grid: buffer, x: number, z: number, distance: number): boolean
	local i0, j0 = cellOf(x - distance, z - distance)
	local i1, j1 = cellOf(x + distance, z + distance)
	for i = math.max(0, i0), math.min(NX - 1, i1) do
		for j = math.max(0, j0), math.min(NZ - 1, j1) do
			local cx, cz = centerOf(i, j)
			if (cx - x) ^ 2 + (cz - z) ^ 2 <= distance * distance and buffer.readu8(grid, j * NX + i) == 2 then
				return true
			end
		end
	end
	return false
end

local function center(model: Instance): (number, number)
	local sx, sz, n = 0, 0, 0
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			sx += p.CFrame.Position.X
			sz += p.CFrame.Position.Z
			n += 1
		end
	end
	return sx / math.max(n, 1), sz / math.max(n, 1)
end

local PLAYER_RADIUS, PLAYER_HEIGHT = 1, 5
local MOUI_RADIUS, MOUI_HEIGHT = 2, 8.2

local playerGrid = blockedGrid(PLAYER_RADIUS, PLAYER_HEIGHT)
local s0 = Plan.Spawns[1]
check("apparition libre", flood(playerGrid, s0[1], s0[2]))
for i, s in Plan.Spawns do
	check(`joueur : apparition {i}`, reaches(playerGrid, s[1], s[2], 0.5))
end
for i, p in Plan.Patrol do
	check(`joueur : ronde {i} ({p[1]}, {p[2]})`, reaches(playerGrid, p[1], p[2], 0.5))
end
local food = tagged("Nourriture")[1]
if food then
	local fx, fz = center(food)
	check("joueur : nourriture", reaches(playerGrid, fx, fz, 3.5), `({fx}, {fz})`)
end
local exit = tagged("Sortie")[1]
if exit then
	local ex, ez = center(exit)
	check("joueur : porte de sortie", reaches(playerGrid, ex, ez, 3), `({ex}, {ez})`)
end
for _, cage in tagged("Cage") do
	local door = cage:FindFirstChild("Porte")
	local cx, cz = center(door or cage)
	check(`joueur : cage ({math.round(cx)}, {math.round(cz)})`, reaches(playerGrid, cx, cz, 2.5))
end
local unreachable = {}
for _, spot in tagged("Cachette") do
	local cx, cz = center(spot)
	if not reaches(playerGrid, cx, cz, 3.5) then
		table.insert(unreachable, `{spot:GetAttribute("Type")} ({math.round(cx)}, {math.round(cz)})`)
	end
end
check("joueur : toutes les cachettes", #unreachable == 0, table.concat(unreachable, " ; "))
local key = tagged("Cle")[1]
if key then
	local kx, kz = center(key)
	check("joueur : clé du cadenas", reaches(playerGrid, kx, kz, 3), `({kx}, {kz})`)
end

-- Cachettes (HideService) : le meuble a sa pièce de référence, et le joueur ressort
-- devant lui sur une case libre (pas dans un mur ni dans un autre meuble).
local badExit = {}
local spotFronts = {}
for _, spot in tagged("Cachette") do
	local kind = spot:GetAttribute("Type")
	local part = spot:FindFirstChild(if kind == "Lit" then "Sommier" else "Caisson")
	if not part then
		table.insert(badExit, `{kind} sans pièce de référence`)
		continue
	end
	local ground = part.CFrame * CFrame.new(0, -part.CFrame.Position.Y, 0)
	local depth = part.Size.Z / 2
	local out = (ground * CFrame.new(0, 0, -(depth + 2.2))).Position
	local front = (ground * CFrame.new(0, 0, -(depth + 2.5))).Position
	table.insert(spotFronts, { kind = kind, x = front.X, z = front.Z })
	if not reaches(playerGrid, out.X, out.Z, 0.75) then
		table.insert(badExit, `{kind} ({math.round(out.X)}, {math.round(out.Z)})`)
	end
end
check("cachettes : sortie dégagée", #badExit == 0, table.concat(badExit, " ; "))

local mouiGrid = blockedGrid(MOUI_RADIUS, MOUI_HEIGHT)
local p1 = Plan.Patrol[1]
check("Moui : départ de ronde libre", flood(mouiGrid, p1[1], p1[2]))
for i, p in Plan.Patrol do
	check(`Moui : ronde {i} ({p[1]}, {p[2]})`, reaches(mouiGrid, p[1], p[2], 0.5))
end
for _, cage in tagged("Cage") do
	local door = cage:FindFirstChild("Porte")
	local cx, cz = center(door or cage)
	check(`Moui : cage ({math.round(cx)}, {math.round(cz)})`, reaches(mouiGrid, cx, cz, 3.5))
end
-- Moui doit pouvoir venir ouvrir chaque cachette (à Config.Cachette.CheckRange de son devant).
local Config = load("src/shared/Config.luau")
local closed = {}
for _, f in spotFronts do
	if not reaches(mouiGrid, f.x, f.z, Config.Cachette.CheckRange - 0.5) then
		table.insert(closed, `{f.kind} ({math.round(f.x)}, {math.round(f.z)})`)
	end
end
check("Moui : devant de toutes les cachettes", #closed == 0, table.concat(closed, " ; "))

-- Point de dépôt de chaque cage (attachement « Depot », CageService) : Moui doit pouvoir s'y
-- rendre avec le rayon de son calcul de chemin, sinon il n'y a pas de chemin et il fonce
-- dans les murs avec le joueur sur l'épaule.
local agentGrid = blockedGrid(Config.Moui.AgentRadius, MOUI_HEIGHT)
flood(agentGrid, p1[1], p1[2])
for _, cage in tagged("Cage") do
	local socle = cage:FindFirstChild("Socle")
	local depot = socle and socle:FindFirstChild("Depot")
	local x, z, ok = 0, 0, false
	if socle and depot and depot:IsA("Attachment") then
		local p = (socle.CFrame * depot.CFrame).Position
		x, z = p.X, p.Z
		ok = reaches(agentGrid, x, z, 0.5)
	end
	check(`Moui : dépôt de la cage ({math.round(x)}, {math.round(z)})`, ok)
end

local function share(grid: buffer): number
	local free, reached = 0, 0
	for k = 0, NX * NZ - 1 do
		local v = buffer.readu8(grid, k)
		if v ~= 1 then
			free += 1
		end
		if v == 2 then
			reached += 1
		end
	end
	return math.round(reached / math.max(free, 1) * 100)
end
print(`Surface libre atteinte : joueur {share(playerGrid)} %, Moui {share(mouiGrid)} %.`)

-- ------------------------------------------------------------------ export

local out = process.args[1]
if out then
	local list = {}
	for _, p in parts do
		local cf = p.CFrame
		local group = p
		while group.Parent and group.Parent ~= root do
			group = group.Parent
		end
		table.insert(list, {
			n = p.Name,
			m = if p.Parent and p.Parent:IsA("Model") then p.Parent.Name else nil,
			g = group.Name,
			p = { cf.Position.X, cf.Position.Y, cf.Position.Z },
			r = { cf.RightVector.X, cf.RightVector.Y, cf.RightVector.Z },
			u = { cf.UpVector.X, cf.UpVector.Y, cf.UpVector.Z },
			l = { cf.LookVector.X, cf.LookVector.Y, cf.LookVector.Z },
			s = { p.Size.X, p.Size.Y, p.Size.Z },
			c = { p.Color.R, p.Color.G, p.Color.B },
			t = p.Transparency,
			mat = p.Material.Name,
			shape = if p:IsA("Part") then p.Shape.Name else "Block",
		})
	end
	-- Grille en texte : un chiffre par case (0 libre, 1 bloquée, 2 atteinte), ligne par ligne.
	local function digits(grid: buffer): string
		local text = string.gsub(buffer.tostring(grid), ".", function(c)
			return tostring(string.byte(c))
		end)
		return text
	end
	-- Objets étiquetés (cages, cachettes, nourriture, sortie) avec leur centre au sol.
	local objects = {}
	for _, tag in { "Cage", "Cachette", "Nourriture", "Sortie" } do
		objects[tag] = {}
		for _, inst in tagged(tag) do
			local cx, cz = center(inst)
			table.insert(objects[tag], { x = cx, z = cz, type = inst:GetAttribute("Type") })
		end
	end
	fs.writeFile(
		out,
		serde.encode("json", {
			parts = list,
			grid = { x1 = x1, z1 = z1, cell = CELL, nx = NX, nz = NZ },
			player = digits(playerGrid),
			moui = digits(mouiGrid),
			patrol = Plan.Patrol,
			spawns = Plan.Spawns,
			rooms = Plan.Rooms,
			objects = objects,
		})
	)
	print(`Export : {out}`)
end

Check.finish("Carte")
