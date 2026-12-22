--[[
	Le dehors (workspace.Exterieur), construit par MapService après l'internat et le parloir.
	On le voit par les fenêtres (Builder:window) et depuis le perron ; on n'y va jamais (vitres,
	limites du perron) et Moui ne s'y déplace pas.
	  - terrain boueux autour des bâtiments (dessus à Plan.Terrain), herbe morte, flaques ;
	  - allée de gravier du perron au portail, deux réverbères (un seul marche) ;
	  - mur d'enceinte de pierre, piliers, portail de fer forgé fermé ;
	  - arbres morts (devant les fenêtres, puis au hasard : même tirage à chaque partie) ;
	  - cimetière à l'est (tombes, croix, grille), vieille balançoire à l'ouest ;
	  - toit d'ardoise du parloir (sa façade est construite avec lui : Plan.buildLobby).
	L'orage (pluie, nuages, éclairs dans le ciel) est ajouté par OrageService et
	OrageController.

	Aucun require : MapService et dev/tests/map.test.luau s'en servent :
	Exterieur.build(Builder, Plan, root, parloir) → nombre de pièces.
]]

local Exterieur = {}

local M = Enum.Material

Exterieur.Sol = { -210, -250, 210, 210 } -- terrain (au-delà : la brume)
Exterieur.Enceinte = { -140, -190, 140, 140 } -- axes du mur d'enceinte
Exterieur.Mur = { Hauteur = 7, Epaisseur = 1.2, Pilier = 24 }
Exterieur.Portail = { X = -64, Largeur = 10 } -- au sud, au bout de l'allée du perron
Exterieur.Allee = 7 -- largeur de l'allée de gravier
Exterieur.Cimetiere = { 96, -30, 128, 22 } -- à l'est, devant les fenêtres
Exterieur.Balancoire = { -106, 12 } -- à l'ouest
Exterieur.Reverberes = { { -58.5, 94, true }, { -69.5, 122, false } } -- x, z, allumé
-- Arbres posés à la main (x, z, taille) : devant les fenêtres de chaque côté et entre
-- l'internat et le parloir. Puis `Hasard` arbres tirés au sort.
Exterieur.Arbres = {
	{ -100, -14, 1.1 },
	{ -122, 22, 1 },
	{ -114, 50, 0.9 },
	{ 104, 40, 1 },
	{ 122, 58, 0.9 },
	{ 108, -50, 1.1 },
	{ -30, 86, 1.1 },
	{ -6, 102, 0.95 },
	{ 22, 82, 1 },
	{ 48, 100, 1.05 },
	{ -38, -84, 1 },
	{ 32, -90, 1.1 },
	{ -64, -102, 0.9 },
	{ 64, -80, 1 },
	{ -58, -150, 1 },
	{ 56, -170, 0.95 },
}
Exterieur.Hasard = 22

local C = {
	Terre = Color3.fromRGB(42, 40, 33),
	Herbe = Color3.fromRGB(56, 56, 38),
	Gravier = Color3.fromRGB(84, 80, 72),
	Flaque = Color3.fromRGB(28, 32, 38),
	Ecorce = Color3.fromRGB(46, 40, 34),
	Pierre = Color3.fromRGB(92, 90, 84),
	Granit = Color3.fromRGB(78, 80, 80),
	Fer = Color3.fromRGB(34, 34, 36),
	Rouille = Color3.fromRGB(90, 56, 40),
	Lumiere = Color3.fromRGB(255, 176, 104),
}
Exterieur.Colors = C

local DECOR = { CanCollide = false, CanTouch = false, CanQuery = false }

-- Branche (cylindre) de p0 à p1, un peu plus longue pour couvrir les jointures.
local function limb(b: any, parent: Instance, name: string, p0: Vector3, p1: Vector3, width: number, color: Color3)
	local axis = p1 - p0
	local x = axis.Unit
	local up = if math.abs(x.Y) < 0.95 then Vector3.new(0, 1, 0) else Vector3.new(1, 0, 0)
	local z = x:Cross(up).Unit
	local y = z:Cross(x).Unit
	local props = table.clone(DECOR)
	props.Shape = Enum.PartType.Cylinder
	return b:part(
		parent,
		name,
		Vector3.new(axis.Magnitude + width * 0.6, width, width),
		CFrame.fromMatrix((p0 + p1) / 2, x, y, z),
		M.Wood,
		color,
		props
	)
end

-- Arbre mort : tronc en trois tronçons qui penchent, racines, branches nues et rameaux.
local function tree(b: any, ground: number, x: number, z: number, scale: number)
	local m = b:model(b:group("Arbres"), "Arbre")
	local bark = C.Ecorce:Lerp(Color3.fromRGB(60, 54, 46), b:rand(0, 1))
	local p = Vector3.new(x, ground - 0.6, z)
	local dir = Vector3.new(b:rand(-0.18, 0.18), 1, b:rand(-0.18, 0.18)).Unit
	local width = b:rand(1.6, 2.2) * scale
	local joints = {}
	for _ = 1, 3 do
		local q = p + dir * b:rand(4.5, 6.5) * scale
		limb(b, m, "Tronc", p, q, width, bark)
		table.insert(joints, { q, width })
		p = q
		width *= 0.68
		dir = (dir + Vector3.new(b:rand(-0.35, 0.35), 0, b:rand(-0.35, 0.35))).Unit
	end
	for k = 1, 3 do
		local a = k * 2.1 + b:rand(-0.4, 0.4)
		local base = Vector3.new(x, ground + 0.3, z)
		local tip = base + Vector3.new(math.cos(a), 0, math.sin(a)) * 2.6 * scale + Vector3.new(0, -1, 0)
		limb(b, m, "Racine", base, tip, 0.75 * scale, bark)
	end
	local n = math.floor(b:rand(4, 7.99))
	for k = 1, n do
		local j = joints[math.clamp(math.floor(b:rand(1.6, 3.99)), 1, 3)]
		local a = k * (2 * math.pi / n) + b:rand(-0.5, 0.5)
		local d = Vector3.new(math.cos(a), b:rand(0.5, 1.4), math.sin(a)).Unit
		local q = j[1] + d * b:rand(4, 7.5) * scale
		local w = math.max(0.35, j[2] * 0.55)
		limb(b, m, "Branche", j[1], q, w, bark)
		for _ = 1, 2 do
			local from = j[1]:Lerp(q, b:rand(0.5, 0.95))
			local t = (d + Vector3.new(b:rand(-0.8, 0.8), b:rand(0, 0.8), b:rand(-0.8, 0.8))).Unit
			limb(b, m, "Rameau", from, from + t * b:rand(1.8, 3.4) * scale, math.max(0.18, w * 0.45), bark)
		end
	end
	-- Trois arbres différents, tournés au hasard de leur place.
	local at = CFrame.new(x, ground, z)
	local key = ({ "ArbreMort", "ArbreMortB", "ArbreMortC" })[1 + math.floor(b.hash(at, 1) * 3)]
	b:meshSpot(m, key, at * CFrame.Angles(0, b.hash(at, 2) * 2 * math.pi, 0), true, scale)
end

-- Mur d'enceinte : pans de pierre, chaperon, piliers ; ouverture du portail au sud.
local function enclosure(b: any, ground: number)
	local g = b:group("Enceinte")
	local E, W = Exterieur.Enceinte, Exterieur.Mur
	local x1, z1, x2, z2 = E[1], E[2], E[3], E[4]
	local h, t = W.Hauteur, W.Epaisseur
	local gate = Exterieur.Portail
	local g0, g1 = gate.X - gate.Largeur / 2, gate.X + gate.Largeur / 2
	local function run(alongX: boolean, fixed: number, a0: number, a1: number)
		if a1 - a0 < 0.1 then
			return
		end
		local mid, len = (a0 + a1) / 2, a1 - a0
		local size = if alongX then Vector3.new(len, h, t) else Vector3.new(t, h, len)
		local at = if alongX
			then Vector3.new(mid, ground + h / 2 - 0.5, fixed)
			else Vector3.new(fixed, ground + h / 2 - 0.5, mid)
		b:part(g, "Mur", size, CFrame.new(at), M.Slate, C.Pierre, { MaterialVariant = "MurCave" })
		local cap = if alongX then Vector3.new(len, 0.4, t + 0.5) else Vector3.new(t + 0.5, 0.4, len)
		b:part(g, "Chaperon", cap, CFrame.new(at + Vector3.new(0, h / 2 + 0.2, 0)), M.Slate, C.Granit)
	end
	run(true, z1, x1, x2)
	run(true, z2, x1, g0)
	run(true, z2, g1, x2)
	run(false, x1, z1, z2)
	run(false, x2, z1, z2)
	local function pillar(x: number, z: number, big: boolean)
		local s, ph = if big then 2.6 else 1.9, if big then h + 2.2 else h + 0.9
		b:part(
			g,
			"Pilier",
			Vector3.new(s, ph, s),
			CFrame.new(x, ground + ph / 2 - 0.5, z),
			M.Slate,
			C.Pierre,
			{ MaterialVariant = "MurCave" }
		)
		b:part(
			g,
			"Chapiteau",
			Vector3.new(s + 0.5, 0.45, s + 0.5),
			CFrame.new(x, ground + ph - 0.3, z),
			M.Slate,
			C.Granit
		)
		if big then
			local props = { Shape = Enum.PartType.Ball }
			b:part(
				g,
				"Boule",
				Vector3.new(1.5, 1.5, 1.5),
				CFrame.new(x, ground + ph + 0.6, z),
				M.Slate,
				C.Granit,
				props
			)
		end
	end
	for _, c in { { x1, z1 }, { x2, z1 }, { x1, z2 }, { x2, z2 } } do
		pillar(c[1], c[2], false)
	end
	local step = W.Pilier
	for x = x1 + step, x2 - step / 2, step do
		pillar(x, z1, false)
		if x < g0 - 2 or x > g1 + 2 then
			pillar(x, z2, false)
		end
	end
	for z = z1 + step, z2 - step / 2, step do
		pillar(x1, z, false)
		pillar(x2, z, false)
	end
	pillar(g0 - 1.3, z2, true)
	pillar(g1 + 1.3, z2, true)
	-- Portail en fer forgé, fermé : deux battants de barreaux à pointes.
	local m = b:model(g, "Portail")
	for _, side in { -1, 1 } do
		local a0 = if side < 0 then g0 else gate.X
		local a1 = if side < 0 then gate.X else g1
		for _, y in { 1.2, 5.2 } do
			b:part(
				m,
				"Traverse",
				Vector3.new(a1 - a0 - 0.1, 0.25, 0.25),
				CFrame.new((a0 + a1) / 2, ground + y, z2),
				M.Metal,
				C.Fer
			)
		end
		local x = a0 + 0.35
		while x < a1 - 0.2 do
			b:part(m, "Barreau", Vector3.new(0.16, 7.2, 0.16), CFrame.new(x, ground + 3.1, z2), M.Metal, C.Fer)
			b:part(
				m,
				"Pointe",
				Vector3.new(0.3, 0.45, 0.3),
				CFrame.new(x, ground + 6.9, z2) * CFrame.Angles(0, math.rad(45), 0),
				M.Metal,
				C.Fer
			)
			x += 0.6
		end
	end
	b:part(m, "Chaine", Vector3.new(0.5, 1.2, 0.5), CFrame.new(gate.X, ground + 3.6, z2 + 0.2), M.Metal, C.Rouille)
	b:part(m, "Cadenas", Vector3.new(0.6, 0.7, 0.3), CFrame.new(gate.X, ground + 2.8, z2 + 0.35), M.Metal, C.Rouille)
	local wide = Vector3.new(gate.Largeur, 7.6, 0)
	b:meshSpot(m, "Portail", CFrame.new(gate.X, ground, z2), true, wide)
	b:meshSpot(m, "ChaineCadenas", CFrame.new(gate.X, ground + 3.4, z2 + 0.3) * CFrame.Angles(0, math.pi, 0), true, 0.6)
end

-- Réverbère de fonte : socle, fût, lanterne (allumée ou non, alors penchée).
local function lampPost(b: any, ground: number, x: number, z: number, lit: boolean)
	local m = b:model(b:group("Allee"), "Reverbere")
	local base = CFrame.new(x, ground, z)
		* (if lit then CFrame.identity else CFrame.Angles(math.rad(6), 0, math.rad(-4)))
	b:part(m, "Socle", Vector3.new(1.1, 1.2, 1.1), base * CFrame.new(0, 0.6, 0), M.Metal, C.Fer)
	b:part(
		m,
		"Fut",
		Vector3.new(9, 0.4, 0.4),
		base * CFrame.new(0, 5.6, 0) * CFrame.Angles(0, 0, math.pi / 2),
		M.Metal,
		C.Fer,
		{ Shape = Enum.PartType.Cylinder }
	)
	b:part(m, "Collier", Vector3.new(0.9, 0.25, 0.9), base * CFrame.new(0, 10.1, 0), M.Metal, C.Fer)
	local glass = b:part(
		m,
		"Lanterne",
		Vector3.new(1.1, 1.5, 1.1),
		base * CFrame.new(0, 11, 0),
		M.Glass,
		if lit then Color3.fromRGB(255, 214, 160) else Color3.fromRGB(40, 44, 48),
		{ Transparency = 0.35 }
	)
	b:part(m, "Chapeau", Vector3.new(1.6, 0.3, 1.6), base * CFrame.new(0, 11.9, 0), M.Metal, C.Fer)
	b:part(m, "Pointe", Vector3.new(0.7, 0.6, 0.7), base * CFrame.new(0, 12.3, 0), M.Metal, C.Fer)
	if lit then
		local flame =
			b:part(m, "Flamme", Vector3.new(0.35, 0.6, 0.35), base * CFrame.new(0, 11.3, 0), M.Neon, C.Lumiere, DECOR)
		local light = Instance.new("PointLight")
		light.Color = C.Lumiere
		light.Range = 24
		light.Brightness = 0.9
		light.Shadows = true
		light.Parent = flame
		flame:AddTag("Lueur")
		b.keep(flame)
	else
		glass.Transparency = 0.2
	end
	b:meshSpot(m, "Reverbere", base, true)
end

-- Tombes : stèle arrondie, croix ou dalle couchée, de travers.
local function grave(b: any, parent: Instance, ground: number, x: number, z: number, kind: number)
	local m = b:model(parent, "Tombe")
	local base = CFrame.new(x, ground, z)
		* CFrame.Angles(b:rand(-0.12, 0.12), math.rad(90) + b:rand(-0.1, 0.1), b:rand(-0.12, 0.12))
	local stone = C.Granit:Lerp(Color3.fromRGB(60, 62, 58), b:rand(0, 1))
	if kind == 1 then
		b:part(m, "Socle", Vector3.new(2.4, 0.4, 1.1), base * CFrame.new(0, 0.1, 0), M.Slate, stone)
		b:part(m, "Stele", Vector3.new(1.8, 2.4, 0.45), base * CFrame.new(0, 1.4, 0), M.Slate, stone)
		b:part(
			m,
			"Arrondi",
			Vector3.new(0.45, 1.8, 1.8),
			base * CFrame.new(0, 2.6, 0) * CFrame.Angles(0, math.pi / 2, 0),
			M.Slate,
			stone,
			{ Shape = Enum.PartType.Cylinder }
		)
	elseif kind == 2 then
		b:part(m, "Socle", Vector3.new(1.4, 0.6, 1.1), base * CFrame.new(0, 0.2, 0), M.Slate, stone)
		b:part(m, "Croix", Vector3.new(0.4, 3.6, 0.4), base * CFrame.new(0, 2.2, 0), M.Slate, stone)
		b:part(m, "Croix", Vector3.new(1.9, 0.4, 0.4), base * CFrame.new(0, 2.9, 0), M.Slate, stone)
	else
		b:part(m, "Dalle", Vector3.new(4.6, 0.5, 2.2), base * CFrame.new(-0.4, 0.15, 0), M.Slate, stone)
		b:part(m, "Stele", Vector3.new(0.4, 1.6, 1.8), base * CFrame.new(2.1, 1, 0), M.Slate, stone)
	end
	-- Les modèles regardent vers -Z ; ici la face des tombes est vers +X (l'allée).
	local key = if kind == 1 then "TombeStele" elseif kind == 2 then "TombeCroix" else "TombeDalle"
	local turn = CFrame.Angles(0, if kind == 3 then -math.pi / 2 else 0, 0)
	b:meshSpot(m, key, base * CFrame.new(0, -0.05, 0) * turn, true)
end

local function cemetery(b: any, ground: number)
	local g = b:group("Cimetiere")
	local r = Exterieur.Cimetiere
	local x1, z1, x2, z2 = r[1], r[2], r[3], r[4]
	-- Grille basse, ouverte à l'ouest (vers l'internat).
	local gate = (z1 + z2) / 2
	local function rail(alongX: boolean, fixed: number, a0: number, a1: number)
		local len = a1 - a0
		for _, y in { 0.6, 2.6 } do
			local size = if alongX then Vector3.new(len, 0.14, 0.14) else Vector3.new(0.14, 0.14, len)
			local at = if alongX
				then Vector3.new((a0 + a1) / 2, ground + y, fixed)
				else Vector3.new(fixed, ground + y, (a0 + a1) / 2)
			b:part(g, "Grille", size, CFrame.new(at), M.Metal, C.Fer, DECOR)
		end
		local a = a0
		while a <= a1 + 0.01 do
			local at = if alongX then Vector3.new(a, ground + 1.5, fixed) else Vector3.new(fixed, ground + 1.5, a)
			b:part(g, "Barreau", Vector3.new(0.14, 3.4, 0.14), CFrame.new(at), M.Metal, C.Fer, DECOR)
			a += 2
		end
	end
	rail(true, z1, x1, x2)
	rail(true, z2, x1, x2)
	rail(false, x2, z1, z2)
	rail(false, x1, z1, gate - 2.5)
	rail(false, x1, gate + 2.5, z2)
	-- Rangées de tombes, une croix de pierre au fond.
	local kinds = { 1, 2, 1, 3, 2, 1, 1, 3, 2, 1, 2, 1 }
	local k = 0
	for i = 0, 2 do
		for j = 0, 3 do
			k += 1
			local x = x1 + 6 + i * 9 + b:rand(-1, 1)
			local z = z1 + 7 + j * 12 + b:rand(-1.5, 1.5)
			if math.abs(z - gate) > 3 or i > 0 then
				grave(b, g, ground, x, z, kinds[k])
			end
		end
	end
	local cross = b:model(g, "Calvaire")
	local cx, cz = x2 - 3, gate
	b:part(cross, "Socle", Vector3.new(2.6, 1.6, 2.6), CFrame.new(cx, ground + 0.5, cz), M.Slate, C.Pierre)
	b:part(cross, "Croix", Vector3.new(0.7, 8, 0.7), CFrame.new(cx, ground + 5.2, cz), M.Slate, C.Pierre)
	b:part(cross, "Croix", Vector3.new(0.7, 0.7, 3.6), CFrame.new(cx, ground + 7, cz), M.Slate, C.Pierre)
	b:meshSpot(cross, "Calvaire", CFrame.new(cx, ground, cz) * CFrame.Angles(0, math.pi / 2, 0), true)
end

-- Vieille balançoire rouillée : deux chevalets, une barre, un siège qui pend d'une chaîne.
local function swing(b: any, ground: number, x: number, z: number)
	local m = b:model(b:group("Jardin"), "Balancoire")
	local top = ground + 8
	for _, sx in { -4.5, 4.5 } do
		for _, sz in { -2.2, 2.2 } do
			limb(
				b,
				m,
				"Montant",
				Vector3.new(x + sx, ground - 0.3, z + sz),
				Vector3.new(x + sx, top, z),
				0.35,
				C.Rouille
			)
		end
	end
	limb(b, m, "Barre", Vector3.new(x - 4.7, top, z), Vector3.new(x + 4.7, top, z), 0.4, C.Rouille)
	-- Siège intact.
	for _, sx in { -2.7, -1.3 } do
		limb(b, m, "Chaine", Vector3.new(x + sx, top, z), Vector3.new(x + sx, ground + 2.2, z), 0.1, C.Fer)
	end
	b:part(m, "Siege", Vector3.new(1.8, 0.2, 0.8), CFrame.new(x - 2, ground + 2.1, z), M.Wood, C.Ecorce, DECOR)
	-- Siège décroché : il pend d'une seule chaîne.
	local hook = Vector3.new(x + 2.6, top, z)
	local low = Vector3.new(x + 2.9, ground + 2.6, z + 0.4)
	limb(b, m, "Chaine", hook, low, 0.1, C.Fer)
	b:part(
		m,
		"Siege",
		Vector3.new(1.8, 0.2, 0.8),
		CFrame.new(low + Vector3.new(-0.1, -0.85, 0)) * CFrame.Angles(0, 0, math.rad(68)),
		M.Wood,
		C.Ecorce,
		DECOR
	)
	b:meshSpot(m, "Balancoire", CFrame.new(x, ground, z), true)
end

-- Toit d'ardoise à deux pans du parloir (faîtage d'est en ouest), pignons de brique.
local function lobbyRoof(b: any, Plan: any, Builder: any)
	local g = b:group("Parloir")
	local r = Plan.Parloir.Rect
	local skin = Plan.Facade.Skin + Plan.Wall / 2
	local x1, z1, x2, z2 = r[1] - skin, r[2] - skin, r[3] + skin, r[4] + skin
	local y = Plan.Parloir.Height + 0.5 -- dessus de la corniche
	local rise, eave = 7, 1
	local run0, zc, xm = (z2 - z1) / 2, (z1 + z2) / 2, (x1 + x2) / 2
	local slope = rise / run0
	local run = run0 + eave
	local angle = math.atan(slope)
	local slate, brick = Builder.Dehors.Ardoise, Builder.Dehors.Brique
	for _, side in { -1, 1 } do
		local mid = CFrame.new(xm, y + (rise - slope * eave) / 2, zc + side * run / 2)
			* CFrame.Angles(side * angle, 0, 0)
		b:part(
			g,
			"Ardoise",
			Vector3.new(x2 - x1 + 2, 0.4, run / math.cos(angle)),
			mid * CFrame.new(0, 0.2, 0),
			M.Slate,
			slate,
			{ MaterialVariant = "Ardoises" }
		)
		-- Pignons (la pente du coin monte vers +Z local), dans l'épaisseur du mur et de la façade.
		for _, wx in { x1 + 0.7, x2 - 0.7 } do
			local cf = CFrame.new(wx, y + rise / 2, zc + side * run0 / 2)
			if side == 1 then
				cf *= CFrame.Angles(0, math.pi, 0)
			end
			b:part(g, "Pignon", Vector3.new(1.4, rise, run0), cf, M.Brick, brick, nil, "WedgePart")
		end
	end
	b:part(g, "Faitage", Vector3.new(x2 - x1 + 2.2, 0.5, 1), CFrame.new(xm, y + rise + 0.3, zc), M.Slate, slate)
	b:chimney(x1 + 6, zc + 3, y + 1, 8)
end

function Exterieur.build(Builder: any, Plan: any, root: Instance, parloir: boolean): number
	local b = Builder.new(root, { Height = Plan.Height, Wall = Plan.Wall, Band = Plan.Band })
	b.seed = 777
	local ground = Plan.Terrain
	local skin = Plan.Facade.Skin + Plan.Wall / 2
	local B, P = Plan.Bounds, Plan.Parloir.Rect
	local internat = { B[1] - skin, B[2] - skin, B[3] + skin, B[4] + skin }
	local lobby = { P[1] - skin, P[2] - skin, P[3] + skin, P[4] + skin }
	local holes = { internat }
	if parloir then
		table.insert(holes, lobby)
	end
	-- Terrain boueux (épais : rien ne se voit dessous), percé sous les bâtiments.
	local g = b:group("Sol")
	for _, r in Builder.cut(Exterieur.Sol, holes) do
		b:part(
			g,
			"Terre",
			Vector3.new(r[3] - r[1], 4, r[4] - r[2]),
			CFrame.new((r[1] + r[3]) / 2, ground - 2, (r[2] + r[4]) / 2),
			M.Ground,
			C.Terre
		)
	end
	-- Zones à éviter pour les arbres et le reste : bâtiments, allée, cimetière, balançoire.
	local E = Exterieur.Enceinte
	local gate = Exterieur.Portail
	local function grow(r: { number }, m: number): { number }
		return { r[1] - m, r[2] - m, r[3] + m, r[4] + m }
	end
	local avoid = {
		grow(internat, 14),
		{ gate.X - 9, B[4], gate.X + 9, E[4] },
		grow(Exterieur.Cimetiere, 4),
		grow({ Exterieur.Balancoire[1], Exterieur.Balancoire[2], Exterieur.Balancoire[1], Exterieur.Balancoire[2] }, 8),
	}
	if parloir then
		table.insert(avoid, grow(lobby, 14))
	end
	local function free(x: number, z: number, margin: number): boolean
		if x < E[1] + margin or x > E[3] - margin or z < E[2] + margin or z > E[4] - margin then
			return false
		end
		for _, r in avoid do
			if x > r[1] and x < r[3] and z > r[2] and z < r[4] then
				return false
			end
		end
		return true
	end
	-- Herbe morte et flaques (où rien d'autre ne se pose).
	for _ = 1, 26 do
		local x, z = b:rand(E[1], E[3]), b:rand(E[2], E[4])
		if free(x, z, 4) then
			b:part(
				g,
				"Herbe",
				Vector3.new(b:rand(6, 16), 0.1, b:rand(5, 12)),
				CFrame.new(x, ground + 0.04, z) * CFrame.Angles(0, b:rand(0, math.pi), 0),
				M.Grass,
				C.Herbe,
				DECOR
			)
		end
	end
	for _ = 1, 22 do
		local x, z = b:rand(E[1], E[3]), b:rand(E[2], E[4])
		if free(x, z, 3) then
			b:part(
				g,
				"Flaque",
				Vector3.new(b:rand(2.5, 7), 0.06, b:rand(2, 5)),
				CFrame.new(x, ground + 0.06, z) * CFrame.Angles(0, b:rand(0, math.pi), 0),
				M.SmoothPlastic,
				C.Flaque,
				{ Reflectance = 0.35, CanCollide = false, CanTouch = false, CanQuery = false }
			)
		end
	end
	-- Allée de gravier du perron au portail, réverbères.
	local a = b:group("Allee")
	local zStart = B[4] + 14.5
	b:part(
		a,
		"Gravier",
		Vector3.new(Exterieur.Allee, 0.16, E[4] - zStart),
		CFrame.new(gate.X, ground + 0.06, (zStart + E[4]) / 2),
		M.Pebble,
		C.Gravier
	)
	for _, l in Exterieur.Reverberes do
		lampPost(b, ground, l[1], l[2], l[3])
	end
	enclosure(b, ground)
	cemetery(b, ground)
	swing(b, ground, Exterieur.Balancoire[1], Exterieur.Balancoire[2])
	for _, t in Exterieur.Arbres do
		tree(b, ground, t[1], t[2], t[3])
	end
	local placed, tries = 0, 0
	while placed < Exterieur.Hasard and tries < 400 do
		tries += 1
		local x, z = b:rand(E[1], E[3]), b:rand(E[2], E[4])
		if free(x, z, 8) then
			tree(b, ground, x, z, b:rand(0.8, 1.15))
			placed += 1
			table.insert(avoid, { x - 7, z - 7, x + 7, z + 7 })
		end
	end
	if parloir then
		lobbyRoof(b, Plan, Builder)
	end
	return b.count
end

return Exterieur
