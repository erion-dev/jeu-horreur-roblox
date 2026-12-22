--[[
	Vérifie la carte de l'internat sans Roblox Studio : lune run dev/tests/map.test.luau [export.json]

	  - construction sans erreur, pièces ancrées, aucune valeur NaN ;
	  - étiquettes attendues : 5 cages, la nourriture, la sortie, la clé et ses places, les
	    cachettes, la ronde ;
	  - aucun meuble ne traverse un mur de son étage (il se verrait de l'autre côté) ;
	  - escaliers : marches régulières, rampe par les nez de marche, hauteur libre au-dessus ;
	  - habillage (Map/Habillage) : sans collision, hors des murs et des places du jeu ;
	  - chemins sur une grille de 0,5 stud par étage (les trémies sont du vide), reliées par
	    les escaliers : depuis l'apparition, un joueur atteint la nourriture, la sortie, les
	    cages, les cachettes, les places de la clé et toute la ronde, aux trois étages ; Moui
	    (plus large et plus grand) fait toute sa ronde et atteint les cages.

	Avec un chemin de fichier en argument, exporte aussi les pièces et les grilles en JSON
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
local Vector3 = roblox.Vector3
local check = Check.check

local Modeles = load("src/server/Map/Modeles.luau")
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
check("5 cages", #tagged("Cage") == 5, tostring(#tagged("Cage")))
check("1 nourriture", #tagged("Nourriture") == 1, tostring(#tagged("Nourriture")))
check("1 sortie", #tagged("Sortie") == 1, tostring(#tagged("Sortie")))
check("1 clé du cadenas", #tagged("Cle") == 1, tostring(#tagged("Cle")))
check("2 autres places pour la clé", #tagged("PlaceCle") == 2, tostring(#tagged("PlaceCle")))
check("au moins 10 places de réveil", #tagged("PlaceReveil") >= 10, tostring(#tagged("PlaceReveil")))
local exitDoor = tagged("Sortie")[1]
check("cadenas sur la sortie", exitDoor ~= nil and exitDoor:FindFirstChild("Cadenas") ~= nil)
check("points de ronde", #tagged("PointDeRonde") == #Plan.Patrol, tostring(#tagged("PointDeRonde")))
check("au moins 12 cachettes", #tagged("Cachette") >= 12, tostring(#tagged("Cachette")))
check("des néons qui clignotent", #tagged("Clignote") >= 3, tostring(#tagged("Clignote")))
-- L'horloge de la galerie (FrissonService : treize coups ; FrissonController : son balancier).
local comtoise = tagged("Comtoise")
check("1 horloge comtoise dans l'internat", #comtoise == 1, tostring(#comtoise))
do
	local clock = comtoise[1]
	local rod = clock and clock:FindFirstChild("Tige")
	local bob = clock and clock:FindFirstChild("Balancier")
	check(
		"horloge : cadran, tige et lentille",
		clock ~= nil and clock:FindFirstChild("Cadran") ~= nil and rod ~= nil and bob ~= nil
	)
	if rod and bob then
		local top = (rod :: any).CFrame * CFrame.new(0, (rod :: any).Size.Y / 2, 0)
		check("horloge : la lentille pend sous la tige", (bob :: any).CFrame.Position.Y < top.Position.Y - 1.5)
	end
end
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
local bottom = 0 -- sol le plus bas (sous-sol)
for _, level in Plan.Levels do
	bottom = math.min(bottom, level.Y - 1)
end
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
	if
		b[1] < x1 - 1.5
		or b[4] > x2 + 1.5
		or b[3] < z1 - 1.5
		or b[6] > z2 + 1.5
		or b[2] < bottom - 2
		or b[5] > Plan.top() + 1
	then
		outside += 1
		print(`  hors du bâtiment : {p:GetFullName()}`)
	end
end
check("aucune valeur NaN ni taille nulle", bad == 0, tostring(bad))
check("tout est ancré", loose == 0, tostring(loose))
check("rien ne dépasse du bâtiment", outside == 0, tostring(outside))

-- Étage d'une pièce : celui où elle repose (bas de sa boîte).
local function levelOfBox(b: { number }): number
	return Plan.levelAt(b[2] + 0.05)
end

-- Ouvertures des fenêtres (Builder:window) : boîte de la vitre élargie à l'ébrasement.
local mobilier = root:FindFirstChild("Mobilier")
local windowList: { { box: { number }, model: Instance, glass: BasePart } } = {}
for _, m in (if mobilier then mobilier:GetChildren() else {}) do
	local glass = m.Name == "Fenetre" and m:FindFirstChild("Vitre")
	if glass and glass:IsA("BasePart") then
		local b = table.clone(boxes[glass])
		local alongX = b[6] - b[3] < b[4] - b[1]
		local grow = (Builder.Window.Width - glass.Size.X) / 2
		b[2] -= grow
		b[5] += grow
		if alongX then
			b[1] -= grow
			b[4] += grow
		else
			b[3] -= grow
			b[6] += grow
		end
		table.insert(windowList, { box = b, model = m, glass = glass })
	end
end

-- Meubles qui traversent un mur de leur étage (dépassent des deux faces sur une partie
-- pleine du mur ; les fenêtres sont percées : leurs pièces passent dans l'ouverture).
local half = Plan.Wall / 2
local crossings = {}
for _, p in (if mobilier then mobilier:GetDescendants() else {}) do
	if not p:IsA("BasePart") or (p.Parent and p.Parent.Name == "Fenetre") then
		continue
	end
	local b = boxes[p]
	local level = levelOfBox(b)
	for _, w in Plan.Walls do
		if w.Level ~= level then
			continue
		end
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
		local y0 = Plan.Levels[level].Y
		for _, d in w.Doors or {} do
			if s >= d.At - d.Width / 2 - 0.01 and e <= d.At + d.Width / 2 + 0.01 and b[5] <= y0 + d.Height then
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

-- Fenêtres : sur un mur extérieur, ouverture dégagée (murs, revêtements et façade percés de
-- part en part), vitre qui bloque le passage, rien de la structure dans l'ouverture.
do
	local attic = Plan.Levels[3].Bounds
	local function onEdge(v: number, list: { number }): boolean
		for _, e in list do
			if math.abs(v - e) < 0.01 then
				return true
			end
		end
		return false
	end
	local inner, blocked, solid = {}, {}, 0
	local blockers = {}
	for _, name in { "Structure", "Facade" } do
		local g = root:FindFirstChild(name)
		for _, p in (if g then g:GetDescendants() else {}) do
			if p:IsA("BasePart") and p.CanCollide then
				table.insert(blockers, p)
			end
		end
	end
	for _, w in windowList do
		local b = w.box
		local alongX = b[6] - b[3] < b[4] - b[1]
		local pos = w.glass.CFrame.Position
		local axis = if alongX then pos.Z else pos.X
		local edges = if alongX
			then { Plan.Bounds[2], Plan.Bounds[4], attic[2], attic[4], Plan.Parloir.Rect[2], Plan.Parloir.Rect[4] }
			else { Plan.Bounds[1], Plan.Bounds[3], attic[1], attic[3], Plan.Parloir.Rect[1], Plan.Parloir.Rect[3] }
		if not onEdge(axis, edges) then
			table.insert(inner, `({math.round(pos.X)}, {math.round(pos.Z)})`)
		end
		if w.glass.CanCollide then
			solid += 1
		end
		-- Ouverture, rétrécie de 0,05, sur toute l'épaisseur du mur et de la façade.
		local o = { b[1] + 0.05, b[2] + 0.05, b[3] + 0.05, b[4] - 0.05, b[5] - 0.05, b[6] - 0.05 }
		if alongX then
			o[3], o[6] = axis - half - 0.9, axis + half + 0.9
		else
			o[1], o[4] = axis - half - 0.9, axis + half + 0.9
		end
		for _, p in blockers do
			local q = boxes[p]
			if q[1] < o[4] and q[4] > o[1] and q[2] < o[5] and q[5] > o[2] and q[3] < o[6] and q[6] > o[3] then
				table.insert(blocked, `{p.Name} dans la fenêtre ({math.round(pos.X)}, {math.round(pos.Z)})`)
			end
		end
	end
	check("fenêtres : au moins 20", #windowList >= 20, tostring(#windowList))
	check("fenêtres : sur des murs extérieurs", #inner == 0, table.concat(inner, " ; "))
	check("fenêtres : ouverture percée dans le mur et la façade", #blocked == 0, table.concat(blocked, " ; "))
	check("fenêtres : la vitre bloque le passage", solid == #windowList, `{solid}/{#windowList}`)
	-- La façade fait le tour de l'internat et la grande porte y est percée.
	local facade = root:FindFirstChild("Facade")
	local skins, door = 0, true
	local exit = tagged("Sortie")[1]
	local leaf = exit and exit:FindFirstChild("Battant")
	local exitAt = if leaf and leaf:IsA("BasePart") then leaf.CFrame.Position else Vector3.zero
	for _, p in (if facade then facade:GetChildren() else {}) do
		if p:IsA("BasePart") and p.Name == "Facade" then
			skins += 1
			local q = boxes[p]
			if q[1] < exitAt.X + 2 and q[4] > exitAt.X - 2 and q[2] < 6 and q[6] > Plan.Bounds[4] then
				door = false
			end
		end
	end
	check("façade : peau de brique autour de l'internat", skins >= 8, tostring(skins))
	check("façade : la grande porte donne dehors", door)
end

-- ------------------------------------------------------------------ escaliers

for _, st in Plan.Stairs do
	local model = nil
	for _, m in root.Structure:GetChildren() do
		if m.Name == "Escalier" then
			local ramp = m:FindFirstChild("Rampe")
			local foot = Vector3.new(st.X, Plan.Levels[st.From].Y, st.Z)
			if ramp and (ramp.CFrame.Position - foot).Magnitude < Plan.Steps * st.Depth then
				model = m
			end
		end
	end
	check(`escalier {st.Name} construit`, model ~= nil)
	if not model then
		continue
	end
	local y0, y1 = Plan.Levels[st.From].Y, Plan.Levels[st.To].Y
	check(`escalier {st.Name} : 20 marches de sol à sol`, math.abs(Plan.Steps * Plan.Rise - (y1 - y0)) < 1e-6)
	-- Chaque nez de marche est sur la rampe (dessus de la rampe à la hauteur de la marche).
	local ramp = model:FindFirstChild("Rampe") :: BasePart
	local worst = 0
	local yaw = ({ N = 0, S = 180, E = -90, W = 90 })[st.Dir]
	local cf = CFrame.new(st.X, y0, st.Z) * CFrame.Angles(0, math.rad(yaw), 0)
	for i = 1, Plan.Steps - 1 do
		local nose = (cf * CFrame.new(0, i * Plan.Rise, -(i - 1) * st.Depth)).Position
		local localNose = ramp.CFrame:PointToObjectSpace(nose)
		worst = math.max(worst, math.abs(localNose.Y - ramp.Size.Y / 2))
	end
	check(`escalier {st.Name} : rampe par les nez de marche`, worst < 0.02, tostring(worst))
	check(`escalier {st.Name} : pente montable`, math.deg(math.atan(Plan.Rise / st.Depth)) < 45)
	-- Trémie : au-dessus de toute la volée, on a la hauteur de Moui sous le plafond.
	local hole = Plan.stairHole(st)
	local headroom = math.huge
	for i = 1, Plan.Steps do
		local z = if st.Dir == "N" then st.Z - (i - 0.5) * st.Depth else st.Z + (i - 0.5) * st.Depth
		local inside = z > hole[2] and z < hole[4]
		local ceiling = if inside then y1 + Plan.Levels[st.To].Height else y0 + Plan.Levels[st.From].Height
		headroom = math.min(headroom, ceiling - (y0 + i * Plan.Rise))
	end
	check(`escalier {st.Name} : hauteur libre au-dessus des marches`, headroom >= 8.5, tostring(headroom))
end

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

-- Marque bloquées les cases à moins de `radius` du rectangle { x1, z1, x2, z2 }
-- (`outside` : celles hors du rectangle).
local function blockRect(grid: buffer, r: { number }, radius: number, outside: boolean?)
	local r2 = (radius - 0.01) ^ 2
	for i = 0, NX - 1 do
		for j = 0, NZ - 1 do
			local cx, cz = centerOf(i, j)
			local u = math.max(r[1] - cx, cx - r[3], 0)
			local v = math.max(r[2] - cz, cz - r[4], 0)
			local hit = if outside then u > 0 or v > 0 else u * u + v * v < r2
			if hit then
				buffer.writeu8(grid, j * NX + i, 1)
			end
		end
	end
end

-- Grille des cases bloquées à l'étage `level` pour un personnage de rayon `radius` et de
-- hauteur `height` (on enjambe ce qui fait moins de 0,6 de haut ; trémies = vide).
local function blockedGrid(radius: number, height: number, level: number): buffer
	local grid = buffer.create(NX * NZ)
	local r2 = (radius - 0.01) ^ 2
	local floor = Plan.Levels[level].Y
	for _, p in parts do
		if not p.CanCollide then
			continue
		end
		local b = boxes[p]
		if b[5] <= floor + 0.6 or b[2] >= floor + height then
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
	for _, hole in Plan.holes(level) do
		blockRect(grid, hole, radius)
	end
	local bounds = Plan.Levels[level].Bounds
	if bounds then
		blockRect(grid, bounds, 0, true)
	end
	return grid
end

-- Parcours en largeur depuis (x, z) : marque 2 les cases atteintes.
local function flood(grid: buffer, x: number, z: number): boolean
	local si, sj = cellOf(x, z)
	local start = sj * NX + si
	if buffer.readu8(grid, start) ~= 0 then
		return buffer.readu8(grid, start) == 2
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

-- Grilles des trois étages ; parcours depuis (x, z) à l'étage `level`, puis d'un étage à
-- l'autre par les escaliers (un bout atteint : on repart de l'autre).
local function gridsFor(radius: number, height: number): { buffer }
	local grids = {}
	for i in Plan.Levels do
		grids[i] = blockedGrid(radius, height, i)
	end
	return grids
end
local function floodAll(grids: { buffer }, level: number, x: number, z: number): boolean
	if not flood(grids[level], x, z) then
		return false
	end
	local changed = true
	while changed do
		changed = false
		for _, st in Plan.Stairs do
			local a, b = st.Bottom, st.Top
			local ga, gb = grids[st.From], grids[st.To]
			local ia, ja = cellOf(a[1], a[2])
			local ib, jb = cellOf(b[1], b[2])
			local va, vb = buffer.readu8(ga, ja * NX + ia), buffer.readu8(gb, jb * NX + ib)
			if va == 2 and vb == 0 then
				flood(gb, b[1], b[2])
				changed = true
			elseif vb == 2 and va == 0 then
				flood(ga, a[1], a[2])
				changed = true
			end
		end
	end
	return true
end

-- Centre au sol d'un modèle et son étage (celui où il repose).
local function center(model: Instance): (number, number, number)
	local sx, sz, n = 0, 0, 0
	local low = math.huge
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			sx += p.CFrame.Position.X
			sz += p.CFrame.Position.Z
			low = math.min(low, if boxes[p] then boxes[p][2] else p.CFrame.Position.Y)
			n += 1
		end
	end
	return sx / math.max(n, 1), sz / math.max(n, 1), Plan.levelAt(low + 0.05)
end

local PLAYER_RADIUS, PLAYER_HEIGHT = 1, 5
local MOUI_RADIUS, MOUI_HEIGHT = 2, 8.2

-- Les bouts de chaque escalier sont libres (pour Moui, avec la marge de sa navigation).
local Config = load("src/shared/Config.luau")
local navGrids = gridsFor(Config.Moui.NavRadius, Config.Moui.NavHeight)
for _, st in Plan.Stairs do
	for _, e in { { st.From, st.Bottom, "pied" }, { st.To, st.Top, "haut" } } do
		local i, j = cellOf(e[2][1], e[2][2])
		check(`escalier {st.Name} : {e[3]} libre pour Moui`, buffer.readu8(navGrids[e[1]], j * NX + i) == 0)
	end
end

local playerGrids = gridsFor(PLAYER_RADIUS, PLAYER_HEIGHT)
local s0 = Plan.Spawns[1]
check("apparition libre", floodAll(playerGrids, 1, s0[1], s0[2]))
for i, s in Plan.Spawns do
	check(`joueur : apparition {i}`, reaches(playerGrids[1], s[1], s[2], 0.5))
end
for i, p in Plan.Patrol do
	check(`joueur : ronde {i} ({p[1]}, {p[2]}, étage {p[3] or 1})`, reaches(playerGrids[p[3] or 1], p[1], p[2], 0.5))
end
local food = tagged("Nourriture")[1]
if food then
	local fx, fz, fl = center(food)
	check("joueur : nourriture", reaches(playerGrids[fl], fx, fz, 3.5), `({fx}, {fz})`)
end
local exit = tagged("Sortie")[1]
if exit then
	local ex, ez, el = center(exit)
	check("joueur : porte de sortie", reaches(playerGrids[el], ex, ez, 3), `({ex}, {ez})`)
end
for _, cage in tagged("Cage") do
	local door = cage:FindFirstChild("Porte")
	local cx, cz, cl = center(door or cage)
	check(`joueur : cage ({math.round(cx)}, {math.round(cz)}, étage {cl})`, reaches(playerGrids[cl], cx, cz, 2.5))
end
-- Vrai si une case atteinte est à moins de `margin` de la boîte (à plat) d'un modèle.
local function nearModel(grid: buffer, model: Instance, margin: number): boolean
	local lo, hi = { math.huge, math.huge }, { -math.huge, -math.huge }
	for _, p in model:GetDescendants() do
		local b = if p:IsA("BasePart") then boxes[p] else nil
		if b then
			lo = { math.min(lo[1], b[1]), math.min(lo[2], b[3]) }
			hi = { math.max(hi[1], b[4]), math.max(hi[2], b[6]) }
		end
	end
	local i0, j0 = cellOf(lo[1] - margin, lo[2] - margin)
	local i1, j1 = cellOf(hi[1] + margin, hi[2] + margin)
	for i = math.max(0, i0), math.min(NX - 1, i1) do
		for j = math.max(0, j0), math.min(NZ - 1, j1) do
			local cx, cz = centerOf(i, j)
			local u = math.max(lo[1] - cx, cx - hi[1], 0)
			local v = math.max(lo[2] - cz, cz - hi[2], 0)
			if u * u + v * v <= margin * margin and buffer.readu8(grid, j * NX + i) == 2 then
				return true
			end
		end
	end
	return false
end

local unreachable = {}
for _, spot in tagged("Cachette") do
	local cx, cz, cl = center(spot)
	if not nearModel(playerGrids[cl], spot, 1.6) then
		table.insert(unreachable, `{spot:GetAttribute("Type")} ({math.round(cx)}, {math.round(cz)}, étage {cl})`)
	end
end
check("joueur : toutes les cachettes", #unreachable == 0, table.concat(unreachable, " ; "))
local key = tagged("Cle")[1]
if key then
	local kx, kz, kl = center(key)
	check("joueur : clé du cadenas", reaches(playerGrids[kl], kx, kz, 3), `({kx}, {kz})`)
end
for _, spot in tagged("PlaceCle") do
	local p = (spot :: BasePart).CFrame.Position
	local level = Plan.levelAt(p.Y - 3.3)
	check(
		`joueur : place de la clé ({math.round(p.X)}, {math.round(p.Z)}, étage {level})`,
		reaches(playerGrids[level], p.X, p.Z, 3.5)
	)
end

-- Piles (PileService) : chaque place est au sol, accessible et pas sous un meuble.
do
	local spots = tagged("PlacePile")
	check("places des piles", #spots == #Plan.Piles and #spots >= 10, tostring(#spots))
	for _, spot in spots do
		local p = (spot :: BasePart).CFrame.Position
		local level = Plan.levelAt(p.Y)
		check(
			`joueur : piles ({math.round(p.X)}, {math.round(p.Z)}, étage {level})`,
			reaches(playerGrids[level], p.X, p.Z, 1.25)
		)
	end
end

-- Épingles à cheveux (PrisonService) : au sol, accessibles, à tous les étages.
do
	local spots = tagged("PlaceEpingle")
	check("places des épingles", #spots == #Plan.Epingles and #spots >= 8, tostring(#spots))
	for _, spot in spots do
		local p = (spot :: BasePart).CFrame.Position
		local level = Plan.levelAt(p.Y)
		check(
			`joueur : épingle ({math.round(p.X)}, {math.round(p.Z)}, étage {level})`,
			reaches(playerGrids[level], p.X, p.Z, 1.25)
		)
	end
end

-- Provisions (ObjectiveService) : chaque place est au sol, accessible, pas sous un meuble.
do
	local spots = tagged("PlaceProvision")
	check("places des provisions", #spots == #Plan.Provisions and #spots >= 6, tostring(#spots))
	for _, spot in spots do
		local p = (spot :: BasePart).CFrame.Position
		local level = Plan.levelAt(p.Y)
		check(
			`joueur : provision ({math.round(p.X)}, {math.round(p.Z)}, étage {level})`,
			reaches(playerGrids[level], p.X, p.Z, 1.25)
		)
	end
end

-- Bouts de verre (VerreService) : chaque bande va de mur à mur dans un couloir, sans meuble
-- dessus, au ras du sol, et un joueur passe dessus.
do
	local spots = tagged("PlaceVerre")
	check("places du verre", #spots == #Plan.Verres and #spots >= 8, tostring(#spots))
	local furniture = {}
	for _, part in parts do
		local p = part :: BasePart
		local inside = p:FindFirstAncestor("Mobilier") ~= nil or p:FindFirstAncestor("Portes") ~= nil
		if inside and p.CanCollide then
			table.insert(furniture, boxes[p])
		end
	end
	for _, spot in spots do
		local wire = spot :: BasePart
		local b = boxes[wire]
		local p = wire.CFrame.Position
		local level = Plan.levelAt(p.Y)
		local label = `({math.round(p.X)}, {math.round(p.Z)}, étage {level})`
		local name = Plan.roomAt(p.X, p.Z, p.Y)
		local corridor = false
		for _, room in Plan.Rooms do
			if room.Name == name then
				corridor = room.Floor == "Couloir"
			end
		end
		check(`verre dans un couloir {label}`, corridor, tostring(name))
		check(`verre au ras du sol {label}`, math.abs(b[2] - Plan.Levels[level].Y) < 0.05, tostring(b[2]))
		local hit = nil
		for _, f in furniture do
			if b[1] < f[4] and b[4] > f[1] and b[2] < f[5] and b[5] > f[2] and b[3] < f[6] and b[6] > f[3] then
				hit = f
				break
			end
		end
		check(`verre sans meuble dessus {label}`, hit == nil)
		check(`joueur : verre {label}`, reaches(playerGrids[level], p.X, p.Z, 2))
	end
end

-- Groupe électrogène (PowerService, GeneratorController) : un seul, au sous-sol, dans la
-- chaufferie, avec son lanceur (invite), sa poignée, son voyant et ses pièces qui vibrent ;
-- le joueur peut s'en approcher (QTE : Config.Generateur.Portee) devant le lanceur.
do
	local list = tagged("Generateur")
	check("1 groupe électrogène", #list == 1, tostring(#list))
	local gen = list[1]
	if gen then
		local x, z, level = center(gen)
		check("groupe électrogène au sous-sol", Plan.Levels[level].Name == "SousSol", tostring(level))
		local room = Plan.roomAt(x, z, Plan.Levels[level].Y + 1)
		check("groupe électrogène dans la chaufferie", room == "Chaufferie", room)
		local starter = gen:FindFirstChild("Lanceur", true)
		local engine = gen:FindFirstChild("Moteur")
		check(
			"groupe électrogène : lanceur, poignée, voyant",
			starter ~= nil and gen:FindFirstChild("Poignee", true) ~= nil and gen:FindFirstChild("Voyant", true) ~= nil
		)
		check("groupe électrogène : moteur qui vibre", engine ~= nil and #engine:GetChildren() >= 30)
		check("groupe électrogène détaillé", #gen:GetDescendants() >= 70, tostring(#gen:GetDescendants()))
		if starter then
			local p = (starter :: BasePart).CFrame.Position
			check(
				"joueur : lanceur du groupe électrogène",
				reaches(playerGrids[level], p.X, p.Z, 3.5),
				`({p.X}, {p.Z})`
			)
		end
	end
end

-- Portes battantes (DoorService) : chaque passage ordinaire a son battant, ouvert sans rien
-- traverser (meuble, escalier, autre battant), et qui ne gêne rien tant qu'il est ouvert.
do
	local doors = tagged("Porte")
	check("portes battantes", #doors >= 30, tostring(#doors))
	local blocked = {}
	for _, door in doors do
		local leaf = door:FindFirstChild("Battant") :: BasePart?
		if not door:GetAttribute("Libre") then
			local x, z, level = center(door)
			table.insert(blocked, `({math.round(x)}, {math.round(z)}, étage {level})`)
		end
		check(
			"porte : attributs",
			leaf ~= nil
				and typeof(door:GetAttribute("Charniere")) == "CFrame"
				and typeof(leaf:GetAttribute("Ferme")) == "CFrame"
				and not leaf.CanCollide
		)
	end
	check("portes : ouvertes sans obstacle", #blocked == 0, table.concat(blocked, " ; "))
	-- Refermé autour de son axe (comme DoorService), chaque battant retombe sur sa position
	-- « Ferme », debout, dans l'épaisseur du mur.
	local wrong = 0
	for _, door in doors do
		local leaf = door:FindFirstChild("Battant") :: BasePart?
		local hinge, angle = door:GetAttribute("Charniere"), door:GetAttribute("Angle")
		local closed = leaf and leaf:GetAttribute("Ferme")
		if leaf and typeof(hinge) == "CFrame" and typeof(angle) == "number" and typeof(closed) == "CFrame" then
			local turn = hinge * CFrame.Angles(0, angle, 0) * hinge:Inverse()
			local back = turn:Inverse() * leaf.CFrame
			local delta = (back.Position - closed.Position).Magnitude
			local upright = math.abs(closed.UpVector.Y) > 0.999
			local inWall = math.abs((closed.Position - hinge.Position):Dot(closed.LookVector)) < 0.6
			if delta > 0.01 or not upright or not inWall then
				wrong += 1
			end
		else
			wrong += 1
		end
	end
	check("portes : battant fermé dans l'encadrement", wrong == 0, tostring(wrong))
	print(`Portes : {#doors}.`)
end

-- Réveils (ReveilService) : chaque place est sur le dessus d'un meuble, le réveil posé là ne
-- traverse rien (seulement des feuilles de papier) et un joueur peut l'atteindre.
do
	local Reveil = load("src/shared/Reveil.luau")
	local solid = {}
	for _, part in parts do
		local p = part :: BasePart
		if p.Transparency < 1 and p.Size.Y > 0.06 and not p:IsA("SpawnLocation") then
			table.insert(solid, p)
		end
	end
	local function inside(p: BasePart, point: any, margin: number): boolean
		local q = p.CFrame:PointToObjectSpace(point)
		local s = p.Size / 2
		return math.abs(q.X) < s.X - margin and math.abs(q.Y) < s.Y - margin and math.abs(q.Z) < s.Z - margin
	end
	for _, spot in tagged("PlaceReveil") do
		local cf = (spot :: BasePart).CFrame
		local p = cf.Position
		local level = Plan.levelAt(p.Y - 1.5)
		local name = `place de réveil ({math.round(p.X)}, {math.round(p.Z)}, étage {level})`
		-- Un dessus de meuble juste sous la place.
		local support = nil
		for _, part in solid do
			local q = part.CFrame:PointToObjectSpace(p)
			local s = part.Size / 2
			if math.abs(q.Y - s.Y) < 0.08 and math.abs(q.X) <= s.X - 0.3 and math.abs(q.Z) <= s.Z - 0.2 then
				support = part
				break
			end
		end
		check(`{name} : sur un meuble`, support ~= nil)
		check(`{name} : dans une pièce`, Plan.roomAt(p.X, p.Z, p.Y) ~= nil)
		-- Le réveil posé (boîte de 1 × 1,42 × 0,5) ne traverse aucune autre pièce.
		local rest = Reveil.restOn(cf)
		local hit = nil
		for _, part in solid do
			if part ~= support and (part.CFrame.Position - p).Magnitude < 4 then
				for ix = -2, 2 do
					for iy = -2, 2 do
						for iz = -1, 1 do
							local point = rest * Vector3.new(ix * 0.24, iy * 0.3 + 0.15, iz * 0.22)
							if inside(part, point, 0.02) then
								hit = part
							end
						end
					end
				end
			end
		end
		check(`{name} : rien ne le traverse`, hit == nil, if hit then hit:GetFullName() else "")
		-- Par-dessus une table et ses bancs : l'invite porte à 8 studs (ReveilService).
		check(`joueur : {name}`, reaches(playerGrids[level], p.X, p.Z, 5))
	end
end

-- Extincteurs (ExtincteurService) : chaque crochet est contre un mur plein, rien ne traverse
-- l'extincteur, et le joueur l'atteint.
do
	local spots = tagged("PlaceExtincteur")
	check("places des extincteurs", #spots == #Plan.Extincteurs and #spots >= 6, tostring(#spots))
	local floors = {}
	for _, spot in spots do
		local cf, size = (spot :: BasePart).CFrame, (spot :: BasePart).Size
		local p = cf.Position
		local level = Plan.levelAt(p.Y - 3)
		floors[level] = true
		local name = `extincteur ({math.round(p.X)}, {math.round(p.Z)}, étage {level})`
		check(`{name} : dans une pièce`, Plan.roomAt(p.X, p.Z, p.Y) ~= nil)
		-- Derrière lui (Z local +), un mur ; dans son volume, rien d'autre que son crochet.
		local wall, hit = {}, nil
		local box = Builder.aabb(cf, size)
		for _, part in parts do
			local q = part :: BasePart
			local b = boxes[q]
			if q.Transparency >= 1 or (q.Parent :: Instance).Name == "CrochetExtincteur" then
				continue
			end
			for _, y in { -1.6, 0, 1.6 } do
				local back = (cf * CFrame.new(0, y, 0.9)).Position
				local inside = back.X > b[1] and back.X < b[4] and back.Y > b[2] and back.Y < b[5]
				if inside and back.Z > b[3] and back.Z < b[6] and q.CanCollide then
					wall[y] = true
				end
			end
			if
				box[1] + 0.05 < b[4]
				and box[4] - 0.05 > b[1]
				and box[2] < b[5]
				and box[5] > b[2]
				and box[3] + 0.05 < b[6]
				and box[6] - 0.05 > b[3]
			then
				hit = q
			end
		end
		check(`{name} : contre un mur plein`, wall[-1.6] and wall[0] and wall[1.6] == true)
		check(`{name} : rien ne le traverse`, hit == nil, if hit then hit:GetFullName() else "")
		check(`joueur : {name}`, reaches(playerGrids[level], p.X, p.Z, 3))
	end
	check("extincteurs sur trois étages", floors[1] and floors[2] and floors[4] == true)
end

-- Coffre du directeur (CoffreService) : chaque chiffre est sur un mur plein, sans rien devant, dans
-- une pièce différente et à portée du joueur ; le coffre aussi, et sa porte peut s'ouvrir.
do
	local spots = tagged("PlaceChiffre")
	check("places des chiffres", #spots == #Plan.Chiffres and #spots >= 9, tostring(#spots))
	local rooms = {}
	for _, spot in spots do
		local cf, size = (spot :: BasePart).CFrame, (spot :: BasePart).Size
		local p = cf.Position
		local level = Plan.levelAt(p.Y - 3)
		local front = (cf * CFrame.new(0, 0, -1)).Position
		local room = Plan.roomAt(front.X, front.Z, p.Y)
		local name = `chiffre ({math.round(p.X)}, {math.round(p.Z)}, étage {level})`
		check(`{name} : seul dans sa pièce`, room ~= nil and not rooms[room], tostring(room))
		rooms[room or "?"] = true
		local wall, hit = 0, nil
		for _, part in parts do
			local q = part :: BasePart
			if q.Transparency >= 1 then
				continue
			end
			local b = boxes[q]
			for _, x in { -0.95, 0, 0.95 } do
				for _, y in { -0.55, 0.55 } do
					local back = (cf * CFrame.new(x, y, 0.25)).Position
					if
						back.X > b[1]
						and back.X < b[4]
						and back.Y > b[2]
						and back.Y < b[5]
						and back.Z > b[3]
						and back.Z < b[6]
					then
						wall += 1
					end
				end
			end
			local box = Builder.aabb(cf * CFrame.new(0, 0, -0.6), Vector3.new(size.X, size.Y, 1.1))
			if
				box[1] < b[4]
				and box[4] > b[1]
				and box[2] < b[5]
				and box[5] > b[2]
				and box[3] < b[6]
				and box[6] > b[3]
			then
				hit = q
			end
		end
		check(`{name} : mur plein derrière`, wall >= 6, tostring(wall))
		check(`{name} : rien devant`, hit == nil, if hit then hit:GetFullName() else "")
		check(`joueur : {name}`, reaches(playerGrids[level], front.X, front.Z, 3))
	end
	local safes = tagged("Coffre")
	check("un seul coffre", #safes == 1)
	local safe = safes[1] :: Model
	local leaf = safe:FindFirstChild("PorteCoffre") :: BasePart
	local front = leaf.CFrame * CFrame.new(0, 0, -1.5)
	check("joueur : le coffre", reaches(playerGrids[2], front.X, front.Z, 3))
	check("coffre dans le bureau", Plan.roomAt(front.X, front.Z, front.Y) == "BureauDirecteur")
	-- Porte ouverte (Config.Coffre.Angle) : rien sur son passage.
	local hinge = safe:GetAttribute("Charniere") :: CFrame
	local blocked = nil
	for _, turn in { 40, 80, 112 } do
		local cf = hinge * CFrame.Angles(0, -math.rad(turn), 0) * hinge:Inverse() * leaf.CFrame
		local box = Builder.aabb(cf, leaf.Size)
		for _, part in parts do
			local q = part :: BasePart
			if q.Transparency >= 1 or q:IsDescendantOf(safe) then
				continue
			end
			local b = boxes[q]
			if
				box[1] < b[4]
				and box[4] > b[1]
				and box[2] < b[5]
				and box[5] > b[2]
				and box[3] < b[6]
				and box[6] > b[3]
			then
				blocked = q
			end
		end
	end
	check("la porte du coffre s'ouvre", blocked == nil, if blocked then blocked:GetFullName() else "")
end

-- Pages de l'internat (NoteService) : une page par texte de Shared/Pages, chacune à plat sur
-- un meuble ou par terre, dans une pièce, sans rien qui la traverse, à portée du joueur.
do
	local Pages = load("src/shared/Pages.luau")
	local pages = tagged("Page")
	check("une page posée par texte", #pages == #Pages, `{#pages} / {#Pages}`)
	local solid = {}
	for _, part in parts do
		local p = part :: BasePart
		if p.Transparency < 1 and p.Size.Y > 0.06 and not p:IsA("SpawnLocation") then
			table.insert(solid, p)
		end
	end
	local seen = {}
	for _, model in pages do
		local n = model:GetAttribute("Numero")
		local sheet = model:FindFirstChild("Feuille") :: BasePart
		check(
			`page {n} : numéro et feuille`,
			typeof(n) == "number" and Pages[n] ~= nil and not seen[n] and sheet ~= nil
		)
		if not (typeof(n) == "number" and sheet) then
			continue
		end
		seen[n] = true
		local cf = sheet.CFrame
		local p = cf.Position
		local level = Plan.levelAt(p.Y - 0.5)
		local name = `page {n} ({math.round(p.X)}, {math.round(p.Z)}, étage {level})`
		local bottom = p.Y - sheet.Size.Y / 2
		-- Le dessus d'un meuble (ou le sol) juste sous la feuille, qui la porte en entier.
		local support = nil
		for _, part in solid do
			local q = part.CFrame:PointToObjectSpace(Vector3.new(p.X, bottom, p.Z))
			local s = part.Size / 2
			if math.abs(q.Y - s.Y) < 0.05 and math.abs(q.X) <= s.X - 0.2 and math.abs(q.Z) <= s.Z - 0.2 then
				support = part
				break
			end
		end
		check(`{name} : posée sur un meuble ou le sol`, support ~= nil)
		check(`{name} : dans une pièce`, Plan.roomAt(p.X, p.Z, p.Y) ~= nil)
		check(`{name} : à plat`, cf.UpVector.Y > 0.999)
		-- Aucun meuble ne traverse la feuille (coins, bords et centre, juste au-dessus).
		local hit = nil
		for _, part in solid do
			if part ~= support and (part.CFrame.Position - p).Magnitude < 8 then
				for ix = -2, 2 do
					for iz = -2, 2 do
						local point = cf * Vector3.new(ix * 0.24, 0.02, iz * 0.33)
						local q = part.CFrame:PointToObjectSpace(point)
						local s = part.Size / 2
						if math.abs(q.X) < s.X and math.abs(q.Y) < s.Y and math.abs(q.Z) < s.Z then
							hit = part
						end
					end
				end
			end
		end
		check(`{name} : rien ne la traverse`, hit == nil, if hit then hit:GetFullName() else "")
		-- Invite à 7 studs (NoteService) : on l'atteint en tendant le bras par-dessus un meuble.
		check(`joueur : {name}`, reaches(playerGrids[level], p.X, p.Z, 4.5))
	end
end

-- Sols bruyants (SolService) : planches dans une pièce en parquet, verre dans un couloir, en
-- plein passage (le joueur peut y marcher), loin des apparitions et des trémies.
do
	check("au moins 12 sols bruyants", #tagged("SolBruyant") >= 12, tostring(#tagged("SolBruyant")))
	local floors = {}
	for _, room in Plan.Rooms do
		floors[`{room.Name}`] = room.Floor
	end
	local wanted = { Planche = { Parquet = true, Plancher = true }, Verre = { Couloir = true } }
	for _, zone in tagged("SolBruyant") do
		local part = zone :: BasePart
		local kind = part:GetAttribute("Type")
		local p = part.CFrame.Position
		local level = Plan.levelAt(p.Y - 0.5)
		local name = `sol bruyant {kind} ({math.round(p.X)}, {math.round(p.Z)}, étage {level})`
		check(`{name} : type connu`, wanted[kind] ~= nil)
		local half = part.Size / 2
		local sameRoom, rightFloor, noHole = true, true, true
		local room0 = Plan.roomAt(p.X, p.Z, p.Y)
		for _, c in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
			local q = part.CFrame * Vector3.new(c[1] * half.X, 0, c[2] * half.Z)
			local room = Plan.roomAt(q.X, q.Z, p.Y)
			if room ~= room0 then
				sameRoom = false
			end
			if not (room and wanted[kind] and wanted[kind][floors[room]]) then
				rightFloor = false
			end
			for _, h in Plan.holes(level) do
				if q.X > h[1] and q.X < h[3] and q.Z > h[2] and q.Z < h[4] then
					noHole = false
				end
			end
		end
		check(`{name} : dans une seule pièce`, room0 ~= nil and sameRoom, tostring(room0))
		check(`{name} : bon sol (parquet / couloir)`, rightFloor, tostring(room0 and floors[room0]))
		check(`{name} : pas sur une trémie`, noHole)
		-- En plein passage : presque toute sa surface est atteinte par le joueur.
		local grid = playerGrids[level]
		local total, open = 0, 0
		for ix = -half.X + 0.25, half.X - 0.25, 0.5 do
			for iz = -half.Z + 0.25, half.Z - 0.25, 0.5 do
				local q = part.CFrame * Vector3.new(ix, 0, iz)
				local i, j = cellOf(q.X, q.Z)
				total += 1
				if i >= 0 and i < NX and j >= 0 and buffer.readu8(grid, j * NX + i) == 2 then
					open += 1
				end
			end
		end
		check(`joueur : {name} (en plein passage)`, open >= total * 0.8, `{open}/{total}`)
		local far = true
		if level == 1 then
			for _, s in Plan.Spawns do
				if math.abs(s[1] - p.X) < half.X + 4 and math.abs(s[2] - p.Z) < half.Z + 4 then
					far = false
				end
			end
		end
		check(`{name} : loin des apparitions`, far)
	end
end

-- Cachettes (HideService) : le meuble a sa pièce de référence et l'attribut Sol (hauteur
-- du sol sous lui), et le joueur ressort devant lui sur une case libre (pas dans un mur ni
-- dans un autre meuble).
local badExit = {}
local spotFronts = {}
for _, spot in tagged("Cachette") do
	local kind = spot:GetAttribute("Type")
	local part = spot:FindFirstChild(if kind == "Lit" then "Sommier" else "Caisson")
	local sol = spot:GetAttribute("Sol")
	if not part or typeof(sol) ~= "number" then
		table.insert(badExit, `{kind} sans pièce de référence ou sans Sol`)
		continue
	end
	local level = Plan.levelAt(sol)
	local ground = part.CFrame * CFrame.new(0, -(part.CFrame.Position.Y - sol), 0)
	local depth = part.Size.Z / 2
	local out = (ground * CFrame.new(0, 0, -(depth + 2.2))).Position
	local front = (ground * CFrame.new(0, 0, -(depth + 2.5))).Position
	table.insert(spotFronts, { kind = kind, x = front.X, z = front.Z, level = level })
	if not reaches(playerGrids[level], out.X, out.Z, 0.75) then
		table.insert(badExit, `{kind} ({math.round(out.X)}, {math.round(out.Z)}, étage {level})`)
	end
end
check("cachettes : sortie dégagée", #badExit == 0, table.concat(badExit, " ; "))

local mouiGrids = gridsFor(MOUI_RADIUS, MOUI_HEIGHT)
local p1 = Plan.Patrol[1]
check("Moui : départ de ronde libre", floodAll(mouiGrids, p1[3] or 1, p1[1], p1[2]))
for i, p in Plan.Patrol do
	check(`Moui : ronde {i} ({p[1]}, {p[2]}, étage {p[3] or 1})`, reaches(mouiGrids[p[3] or 1], p[1], p[2], 0.5))
end
for _, cage in tagged("Cage") do
	local door = cage:FindFirstChild("Porte")
	local cx, cz, cl = center(door or cage)
	check(`Moui : cage ({math.round(cx)}, {math.round(cz)}, étage {cl})`, reaches(mouiGrids[cl], cx, cz, 3.5))
end
-- Moui doit pouvoir venir ouvrir chaque cachette (à Config.Cachette.CheckRange de son devant).
local closed = {}
for _, f in spotFronts do
	if not reaches(mouiGrids[f.level], f.x, f.z, Config.Cachette.CheckRange - 0.5) then
		table.insert(closed, `{f.kind} ({math.round(f.x)}, {math.round(f.z)}, étage {f.level})`)
	end
end
check("Moui : devant de toutes les cachettes", #closed == 0, table.concat(closed, " ; "))

-- Point de dépôt de chaque cage (attachement « Depot », CageService) : Moui doit pouvoir s'y
-- rendre avec la marge de sa carte de navigation (voir aussi nav.test.luau).
floodAll(navGrids, p1[3] or 1, p1[1], p1[2])
for _, cage in tagged("Cage") do
	local socle = cage:FindFirstChild("Socle")
	local depot = socle and socle:FindFirstChild("Depot")
	local x, z, level, ok = 0, 0, 1, false
	if socle and depot and depot:IsA("Attachment") then
		local p = (socle.CFrame * depot.CFrame).Position
		x, z, level = p.X, p.Z, Plan.levelAt(p.Y)
		ok = reaches(navGrids[level], x, z, 0.5)
	end
	check(`Moui : dépôt de la cage ({math.round(x)}, {math.round(z)}, étage {level})`, ok)
end

local function share(grids: { buffer }): number
	local free, reached = 0, 0
	for _, grid in grids do
		for k = 0, NX * NZ - 1 do
			local v = buffer.readu8(grid, k)
			if v ~= 1 then
				free += 1
			end
			if v == 2 then
				reached += 1
			end
		end
	end
	return math.round(reached / math.max(free, 1) * 100)
end
print(`Surface libre atteinte : joueur {share(playerGrids)} %, Moui {share(mouiGrids)} %.`)

-- ------------------------------------------------------------------ parloir

-- Dehors (Map/Exterieur) : rien dans les bâtiments ni sur le perron, aucune branche contre
-- les façades, les arbres dans l'enceinte.
do
	local Exterieur = load("src/server/Map/Exterieur.luau")
	local outside = Instance.new("Folder")
	outside.Name = "Exterieur"
	local okOut, n = pcall(Exterieur.build, Builder, Plan, outside, true)
	check("dehors : construction sans erreur", okOut, tostring(n))
	local outParts = {}
	for _, inst in outside:GetDescendants() do
		if inst:IsA("BasePart") then
			table.insert(outParts, inst)
		end
	end
	check("dehors : compte des éléments", n == #outParts, `{n} comptés, {#outParts} pièces`)
	local B, P = Plan.Bounds, Plan.Parloir.Rect
	local function hits(q: { number }, r: { number }): boolean
		return q[1] < r[4] - 0.01
			and q[4] > r[1] + 0.01
			and q[2] < r[5] - 0.01
			and q[5] > r[2] + 0.01
			and q[3] < r[6] - 0.01
			and q[6] > r[3] + 0.01
	end
	-- Intérieurs (sous les plafonds), façades (avec ce qui en dépasse), perron.
	local inside = {
		{ B[1] + 0.5, -14, B[2] + 0.5, B[3] - 0.5, Plan.top(), B[4] - 0.5 },
		{ P[1] + 0.5, 0, P[2] + 0.5, P[3] - 0.5, Plan.Parloir.Height - 0.5, P[4] - 0.5 },
	}
	local walls = {
		{ B[1] - 1.5, Plan.Terrain + 0.2, B[2] - 1.5, B[3] + 1.5, Plan.top(), B[4] + 1.5 },
		{ P[1] - 1.5, Plan.Terrain + 0.2, P[2] - 1.5, P[3] + 1.5, Plan.Parloir.Height + 0.4, P[4] + 1.5 },
	}
	local exitX = 0
	for _, w in Plan.Walls do
		for _, d in w.Doors or {} do
			if d.Kind == "Sortie" then
				exitX = d.At
			end
		end
	end
	local porch = { exitX - 11, 0.05, B[4] + 0.5, exitX + 11, 14, B[4] + 14.5 }
	local intruders, touching, onPorch, astray = {}, {}, {}, {}
	local E = Exterieur.Enceinte
	for _, p in outParts do
		local q = aabb(p)
		local group = p.Parent
		while group and group.Parent ~= outside do
			group = group.Parent
		end
		local gname = if group then group.Name else ""
		for _, r in inside do
			if hits(q, r) then
				table.insert(intruders, `{gname}/{p.Name}`)
			end
		end
		if gname ~= "Sol" and gname ~= "Parloir" and gname ~= "Facade" then
			for _, r in walls do
				if hits(q, r) then
					table.insert(touching, `{gname}/{p.Name} ({math.round(q[1])}, {math.round(q[3])})`)
				end
			end
			if hits(q, porch) then
				table.insert(onPorch, `{gname}/{p.Name}`)
			end
		end
		if p.Name == "Tronc" then
			local c = p.CFrame.Position
			if c.X < E[1] or c.X > E[3] or c.Z < E[2] or c.Z > E[4] then
				table.insert(astray, `({math.round(c.X)}, {math.round(c.Z)})`)
			end
		end
		if not p.Anchored then
			table.insert(astray, `{p.Name} pas ancré`)
		end
	end
	check("dehors : rien dans l'internat ni le parloir", #intruders == 0, table.concat(intruders, " ; "))
	check("dehors : rien contre les façades", #touching == 0, table.concat(touching, " ; "))
	check("dehors : perron dégagé", #onPorch == 0, table.concat(onPorch, " ; "))
	check("dehors : arbres dans l'enceinte, tout ancré", #astray == 0, table.concat(astray, " ; "))
	local trees = 0
	for _, m in outside:GetDescendants() do
		if m.Name == "Arbre" then
			trees += 1
		end
	end
	check("dehors : des arbres morts", trees >= #Exterieur.Arbres + Exterieur.Hasard - 2, tostring(trees))
	print(`Dehors : {n} éléments, {trees} arbres.`)
end

-- Salle d'attente (Plan.buildLobby) : une pièce fermée, loin de l'internat, 8 apparitions
-- libres ; chaque porte (alcôve) atteignable, avec sa zone, son enseigne, son registre (son
-- invite à portée du signataire) et ses 3 ardoises.
do
	local lobbyRoot = Instance.new("Folder")
	lobbyRoot.Name = "Parloir"
	local okLobby, err = pcall(Plan.buildLobby, Builder, lobbyRoot)
	check("parloir : construction sans erreur", okLobby, tostring(err))
	local P = Plan.Parloir
	-- Son habillage (comme MapService) : il compte dans « rien ne dépasse », sans bloquer.
	local HabillageP = load("src/server/Map/Habillage.luau")
	local okDecor, nDecor = pcall(HabillageP.build, Builder, Plan, lobbyRoot, nil, {
		{ Name = "Parloir", Rect = P.Hall, Y = 0, Height = P.Height },
	})
	check("parloir : habillage sans erreur", okDecor, tostring(nDecor))
	check("parloir : habillé", okDecor and nDecor > 60, tostring(nDecor))
	local r = P.Rect
	check("parloir : loin de l'internat", r[4] <= Plan.Bounds[2] - 20 or r[2] >= Plan.Bounds[4] + 20)
	local lobbyParts, lobbySpawns, books, nights, zones, signs = {}, {}, {}, {}, {}, {}
	local boards = 0
	for _, inst in lobbyRoot:GetDescendants() do
		if inst:IsA("SpawnLocation") then
			table.insert(lobbySpawns, inst)
		elseif inst:IsA("BasePart") then
			table.insert(lobbyParts, inst)
		end
		if inst:HasTag("Registre") then
			table.insert(books, inst)
		end
		if inst:HasTag("CarnetPages") then
			boards += 1
		end
		if inst:HasTag("ChoixNuit") then
			table.insert(nights, inst)
		end
		if inst:HasTag("PorteZone") then
			zones[inst:GetAttribute("Porte")] = inst
		end
		if inst:HasTag("PorteEnseigne") then
			signs[inst:GetAttribute("Porte")] = inst
		end
	end
	local doors = #P.Portes.Centers
	check("parloir : 8 apparitions", #lobbySpawns == 8, tostring(#lobbySpawns))
	check("parloir : un tableau des pages trouvées", boards == 1, tostring(boards))
	local byDoor = {}
	for _, book in books do
		local n = book:GetAttribute("Porte")
		check(`parloir : registre de la porte {n}`, book:IsA("BasePart") and typeof(n) == "number" and not byDoor[n])
		byDoor[n] = book
	end
	check("parloir : un registre par porte", #books == doors, tostring(#books))
	local slates = {}
	for _, s in nights do
		local n = s:GetAttribute("Porte")
		slates[n] = (slates[n] or 0) + 1
	end
	for n = 1, doors do
		check(
			`parloir : porte {n} : 3 ardoises, une zone, une enseigne`,
			slates[n] == #P.Nuits and zones[n] ~= nil and signs[n] ~= nil
		)
		local gui = signs[n] and signs[n]:FindFirstChild("Ecriteau")
		check(`parloir : porte {n} : écriteau d'état`, gui ~= nil and gui:FindFirstChild("Etat") ~= nil)
		local zone = zones[n]
		if zone then
			local zr = Plan.porteRect(n)
			local c = zone.CFrame.Position
			check(
				`parloir : porte {n} : zone dans son alcôve`,
				c.X > zr[1] and c.X < zr[3] and c.Z > zr[2] and c.Z < zr[4]
			)
		end
	end
	local out, unanchored = 0, 0
	for _, p in lobbyParts do
		local b = aabb(p)
		if b[1] < r[1] - 1.5 or b[4] > r[3] + 1.5 or b[3] < r[2] - 1.5 or b[6] > r[4] + 1.5 then
			out += 1
			print(`  hors du parloir : {p:GetFullName()}`)
		end
		if b[2] < -2 or b[5] > P.Height + 1 then
			out += 1
		end
		if not p.Anchored then
			unanchored += 1
		end
	end
	check("parloir : rien ne dépasse", out == 0, tostring(out))
	check("parloir : tout est ancré", unanchored == 0, tostring(unanchored))

	-- Grille du joueur (rayon 1,5, hauteur 5,5) sur la pièce et 3 studs autour.
	local CELL, RADIUS = 0.5, 1.5
	local gx1, gz1 = r[1] - 3, r[2] - 3
	local nx, nz = math.ceil((r[3] - r[1] + 6) / CELL), math.ceil((r[4] - r[2] + 6) / CELL)
	local blocked = table.create(nx * nz, false)
	for _, p in lobbyParts do
		local b = aabb(p)
		if p.CanCollide and b[5] > 0.6 and b[2] < 5.5 then
			for i = math.max(0, math.floor((b[1] - RADIUS - gx1) / CELL)), math.min(nx - 1, math.floor((b[4] + RADIUS - gx1) / CELL)) do
				for j = math.max(0, math.floor((b[3] - RADIUS - gz1) / CELL)), math.min(nz - 1, math.floor((b[6] + RADIUS - gz1) / CELL)) do
					blocked[j * nx + i + 1] = true
				end
			end
		end
	end
	local function cell(x: number, z: number): number
		return math.floor((z - gz1) / CELL) * nx + math.floor((x - gx1) / CELL) + 1
	end
	local reached = table.create(nx * nz, false)
	local queue = {}
	for _, s in lobbySpawns do
		local sp = s.CFrame.Position
		local k = cell(sp.X, sp.Z)
		check(`parloir : apparition libre ({sp.X}, {sp.Z})`, not blocked[k])
		if not blocked[k] and not reached[k] then
			reached[k] = true
			table.insert(queue, k)
		end
	end
	local head = 1
	while head <= #queue do
		local k = queue[head]
		head += 1
		local i, j = (k - 1) % nx, (k - 1) // nx
		for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			local a, c = i + d[1], j + d[2]
			if a >= 0 and a < nx and c >= 0 and c < nz then
				local n = c * nx + a + 1
				if not blocked[n] and not reached[n] then
					reached[n] = true
					table.insert(queue, n)
				end
			end
		end
	end
	local leak = false
	for k, v in reached do
		if v then
			local x = gx1 + ((k - 1) % nx + 0.5) * CELL
			local z = gz1 + ((k - 1) // nx + 0.5) * CELL
			if x < r[1] or x > r[3] or z < r[2] or z > r[4] then
				leak = true
			end
		end
	end
	check("parloir : pièce fermée (on n'en sort pas)", not leak)
	local function nearest(sx: number, sz: number): number
		local best = math.huge
		for k, v in reached do
			if v then
				local x = gx1 + ((k - 1) % nx + 0.5) * CELL
				local z = gz1 + ((k - 1) // nx + 0.5) * CELL
				best = math.min(best, math.sqrt((x - sx) ^ 2 + (z - sz) ^ 2))
			end
		end
		return best
	end
	-- Dans chaque alcôve : le signataire se tient au nord du pupitre (devant, côté arcade), et
	-- on atteint le fond (on traverse l'arcade).
	local PP = P.Portes
	for n, cx in PP.Centers do
		local book = byDoor[n]
		if book then
			local bp = book.CFrame.Position
			local sx, sz = bp.X, bp.Z - 2.8
			local best = nearest(sx, sz)
			check(`parloir : porte {n} : on atteint le registre`, best <= 1, `{best}`)
			local d = (bp - Vector3.new(sx, 3, sz)).Magnitude
			check(`parloir : porte {n} : invite du registre à portée`, d <= 6, `{d}`)
		end
		local deep = nearest(cx + 4, PP.Back - 3)
		check(`parloir : porte {n} : on entre dans l'alcôve`, deep <= 1, `{deep}`)
	end
	-- Modèles 3D du décor (Builder:meshSpot) : chaque ébauche a au moins une pose, et la clé de
	-- chaque pose a un fichier, une fiche (Modeles) et un id (Assets).
	local ids = fs.readFile("src/shared/Assets.luau"):match("Models = (%b{})") or ""
	local spots = {}
	for _, place in { root, lobbyRoot } do
		for _, m in place:GetDescendants() do
			if m:HasTag("ModeleDecor") then
				local poses = 0
				for _, pose in m:GetChildren() do
					local key = pose:GetAttribute("Modele")
					if pose.Name == "Pose" and key then
						poses += 1
						spots[key] = (spots[key] or 0) + 1
					end
				end
				check(`modèle : l'ébauche {m.Name} a une pose`, poses > 0)
			end
		end
	end
	local kinds, total = 0, 0
	for key, count in spots do
		kinds += 1
		total += count
		check(`modèle {key} ({count}) : fichier FBX`, fs.isFile(`assets/models/decor/{key}.fbx`))
		check(`modèle {key} : fiche dans Map/Modeles`, Modeles[key] ~= nil)
		check(`modèle {key} : id dans Assets`, ids:find(`%f[%w]{key} = [1-9]%d+`) ~= nil)
	end
	print(`modèles 3D : {total} meubles et objets, {kinds} modèles différents`)
	-- Plaque des crédits : contre le mur ouest, devant un endroit où l'on peut se tenir, avec
	-- chaque auteur et chaque licence CC-BY de CREDITS.md.
	local plaque = lobbyRoot:FindFirstChild("Credits", true)
	check("parloir : une plaque des crédits", plaque ~= nil)
	if plaque then
		local board = plaque:FindFirstChild("Planchette") :: BasePart
		local b = aabb(board)
		check("parloir : crédits contre le mur ouest", b[1] >= r[1] + 0.49 and b[1] <= r[1] + 0.7, `{b[1]}`)
		local zc = (b[3] + b[6]) / 2
		local near = math.huge
		for k, v in reached do
			if v then
				local x = gx1 + ((k - 1) % nx + 0.5) * CELL
				local z = gz1 + ((k - 1) // nx + 0.5) * CELL
				near = math.min(near, math.sqrt((x - b[4]) ^ 2 + (z - zc) ^ 2))
			end
		end
		check("parloir : on peut lire les crédits de près", near <= 2.5, `{near}`)
		local text = ""
		for _, label in plaque:GetDescendants() do
			if label:IsA("TextLabel") and label.Name == "Texte" then
				text = label.Text
			end
		end
		for _, needle in { "Ian Mason", "Eric Chadwick", "Lee Perry-Smith", "CC BY 4.0", "CC BY 3.0" } do
			check(`parloir : crédits mentionnent {needle}`, string.find(text, needle, 1, true) ~= nil)
		end
	end
	-- Tableau « Quelle nuit ? » : une ardoise par niveau de Config.Difficulte, chacune
	-- atteignable (on se tient devant, à portée de l'invite), assez loin du registre pour
	-- que les invites ne se gênent pas.
	local order = Config.Difficulte.Ordre
	check("parloir : une ardoise par difficulté et par porte", #nights == #order * doors, tostring(#nights))
	for n = 1, doors do
		for _, name in order do
			local found = nil
			for _, board in nights do
				if board:GetAttribute("Niveau") == name and board:GetAttribute("Porte") == n then
					found = board
				end
			end
			check(`parloir : porte {n} : ardoise {name}`, found ~= nil)
			if found then
				local front = (found.CFrame * CFrame.new(0, 0, -2.5)).Position
				local near = nearest(front.X, front.Z)
				check(`parloir : porte {n} : on atteint l'ardoise {name}`, near <= 1, `{near}`)
				local book = byDoor[n]
				if book then
					local bp = book.CFrame.Position
					local gap = (found.CFrame.Position - Vector3.new(bp.X, found.CFrame.Position.Y, bp.Z)).Magnitude
					check(`parloir : porte {n} : ardoise {name} loin du registre`, gap >= 7, `{gap}`)
				end
			end
		end
	end
end

-- ------------------------------------------------------------------ habillage

-- Décor sans collision posé par Map/Habillage sur la carte construite (en dernier : les
-- vérifications plus haut ne le voient pas).
do
	local Habillage = load("src/server/Map/Habillage.luau")
	-- Places et zones du jeu, avant l'habillage : rien du décor ne doit les toucher.
	local reserved = {}
	for _, tag in
		{
			"PlacePile",
			"PlaceProvision",
			"PlaceCle",
			"PlaceReveil",
			"PlaceVerre",
			"PlaceExtincteur",
			"PlaceEpingle",
			"PlaceChiffre",
			"SolBruyant",
			"Page",
		}
	do
		for _, inst in tagged(tag) do
			local list = if inst:IsA("BasePart") then { inst } else inst:GetDescendants()
			for _, d in list do
				if d:IsA("BasePart") then
					table.insert(reserved, { tag = tag, b = Builder.aabb(d.CFrame, d.Size) })
				end
			end
		end
	end
	local t0 = os.clock()
	local okH, count = pcall(Habillage.build, Builder, Plan, root)
	check("habillage : construction sans erreur", okH, tostring(count))
	if okH then
		print(`Habillage : {count} éléments en {math.round((os.clock() - t0) * 1000)} ms.`)
		local decor = root:FindFirstChild("Decor") :: Instance
		check("habillage : au moins 1200 éléments", count >= 1200, tostring(count))
		-- Conduites sous le plafond et tapis des couloirs.
		local pipes, rugs, plates, boards, bells = 0, 0, {}, 0, 0
		for _, d in decor:GetDescendants() do
			if d.Name == "Tuyau" or d.Name == "Coude" or d.Name == "Bride" or d.Name == "Collier" then
				pipes += 1
			elseif d.Name == "Tapis" or d.Name == "Bordure" or d.Name == "Frange" or d.Name == "Motif" then
				rugs += 1
			elseif d.Name == "Plaque" and d:FindFirstChild("Nom") then
				local gui = d:FindFirstChild("Nom") :: Instance
				local label = gui:FindFirstChildWhichIsA("TextLabel", true) :: TextLabel
				table.insert(plates, label.Text)
			elseif d.Name == "Liege" then
				boards += 1
			elseif d.Name == "Platine" then
				bells += 1
			end
		end
		print(`Tuyaux : {pipes} pièces, tapis : {rugs} pièces, liège : {boards}, sonneries : {bells}.`)
		print(`Plaques des portes : {table.concat(plates, ", ")}.`)
		check("habillage : plaques au-dessus des portes des couloirs", #plates >= 12, tostring(#plates))
		for _, name in { "CouloirSud", "CouloirNord1", "Chaufferie" } do
			local room = decor:FindFirstChild(name)
			check(`habillage : conduites dans {name}`, room ~= nil and room:FindFirstChild("Tuyau") ~= nil)
		end
		for _, name in { "CouloirSud", "CouloirNord", "Galerie" } do
			local room = decor:FindFirstChild(name)
			check(`habillage : tapis dans {name}`, room ~= nil and room:FindFirstChild("Tapis") ~= nil)
		end
		local solid, crossing, touching, emitters, thin = {}, {}, {}, 0, {}
		local walls = {}
		local structure = root:FindFirstChild("Structure") :: Instance
		for _, w in structure:GetChildren() do
			if w:IsA("BasePart") and (w.Name == "Mur" or w.Name == "Soubassement") then
				table.insert(walls, Builder.aabb(w.CFrame, w.Size))
			end
		end
		local function inter(a, c, m)
			return a[1] < c[4] - m
				and a[4] > c[1] + m
				and a[2] < c[5] - m
				and a[5] > c[2] + m
				and a[3] < c[6] - m
				and a[6] > c[3] + m
		end
		for _, room in decor:GetChildren() do
			local n = 0
			for _, d in room:GetDescendants() do
				if d:IsA("ParticleEmitter") then
					emitters += 1
				elseif d:IsA("BasePart") then
					n += 1
					if d.CanCollide or d.CanQuery or d.CanTouch then
						table.insert(solid, `{room.Name}/{d.Name}`)
					end
					if d.Name ~= "Poussiere" and d.Name ~= "Pose" then
						local box = Builder.aabb(d.CFrame, d.Size)
						for _, w in walls do
							if inter(box, w, 0.03) then
								table.insert(crossing, `{room.Name}/{d.Name}`)
								break
							end
						end
						for _, r in reserved do
							if inter(box, r.b, 0) then
								table.insert(touching, `{room.Name}/{d.Name} sur {r.tag}`)
								break
							end
						end
					end
				end
			end
			if n < 6 then
				table.insert(thin, `{room.Name} ({n})`)
			end
		end
		check(
			"habillage : rien ne bloque (ni collision, ni requête, ni contact)",
			#solid == 0,
			table.concat(solid, " ; ")
		)
		check("habillage : rien n'entre dans un mur", #crossing == 0, table.concat(crossing, " ; "))
		check("habillage : rien sur les places et zones du jeu", #touching == 0, table.concat(touching, " ; "))
		check("habillage : chaque pièce est habillée", #thin == 0, table.concat(thin, " ; "))
		check("habillage : poussière dans chaque pièce", emitters == #Plan.Rooms, `{emitters} / {#Plan.Rooms}`)
	end
end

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
	-- Objets étiquetés (cages, cachettes, nourriture, sortie, clé) : centre au sol, étage.
	local objects = {}
	for _, tag in { "Cage", "Cachette", "Nourriture", "Sortie", "Cle", "PlaceCle", "PointDeRonde" } do
		objects[tag] = {}
		for _, inst in tagged(tag) do
			local cx, cz, cl = center(inst)
			table.insert(objects[tag], { x = cx, z = cz, level = cl, type = inst:GetAttribute("Type") })
		end
	end
	local levelGrids = {}
	for i, level in Plan.Levels do
		levelGrids[i] =
			{ name = level.Label, y = level.Y, player = digits(playerGrids[i]), moui = digits(mouiGrids[i]) }
	end
	fs.writeFile(
		out,
		serde.encode("json", {
			parts = list,
			grid = { x1 = x1, z1 = z1, cell = CELL, nx = NX, nz = NZ },
			levels = levelGrids,
			stairs = Plan.Stairs,
			patrol = Plan.Patrol,
			spawns = Plan.Spawns,
			rooms = Plan.Rooms,
			objects = objects,
		})
	)
	print(`Export : {out}`)
end

Check.finish("Carte")
