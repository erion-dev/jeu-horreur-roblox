--[[
	Briques de construction de l'internat : sols, murs percés de portes, lumières, meubles.
	Aucun require : MapService (en jeu) et dev/tests/map.test.luau (avec Lune) s'en servent.

	Repère : X vers l'est, Z vers le sud, Y vers le haut ; le sol est à Y = 0.
	Un meuble se construit dans son propre repère `cf` posé au sol : son devant regarde
	vers -Z local (comme LookVector). Builder.facing("S") donne l'angle pour regarder au sud.

	Étiquettes (CollectionService) posées pour la suite du jeu :
	  Cachette (attribut Type = Placard, Casier ou Lit), Cage, Nourriture, Sortie,
	  PointDeRonde (repères invisibles de la ronde de Moui), Clignote (néons qui clignotent),
	  PlaceCle (places possibles de la clé du cadenas), PlaceReveil (places possibles des
	  réveils mécaniques),
	  Lampe (pièce lumineuse d'une lampe allumée au plafond), VitreDehors (vitre d'une fenêtre et son clair
	  de lune), Lueur (bougie, lampe de bureau…) : les clients les trouvent sans fouiller la carte
	  (src/client/Etiquettes) et endorment celles qui sont loin (src/client/Lampes).

	Étages : Builder:level(y, hauteur) fait construire la suite au-dessus du sol y (tout est
	décalé de y en hauteur ; les meubles étiquetés portent l'attribut Sol = y). Les sols des
	étages et les plafonds sont percés au-dessus des escaliers (Builder:staircase).
]]

local Builder = {}
Builder.__index = Builder

local M = Enum.Material

local C = {
	Platre = Color3.fromRGB(171, 162, 138),
	Soubassement = Color3.fromRGB(52, 66, 54),
	Plinthe = Color3.fromRGB(38, 32, 28),
	Plafond = Color3.fromRGB(96, 92, 84),
	Bois = Color3.fromRGB(96, 70, 48),
	BoisSombre = Color3.fromRGB(58, 40, 28),
	BoisClair = Color3.fromRGB(128, 100, 70),
	Metal = Color3.fromRGB(128, 130, 132),
	MetalSombre = Color3.fromRGB(58, 60, 62),
	Rouille = Color3.fromRGB(104, 60, 40),
	Drap = Color3.fromRGB(170, 166, 150),
	Couverture = Color3.fromRGB(66, 74, 88),
	CouvertureRouge = Color3.fromRGB(92, 44, 40),
	Casier = Color3.fromRGB(60, 80, 76),
	CasierBleu = Color3.fromRGB(58, 70, 92),
	Faience = Color3.fromRGB(170, 176, 168),
	Inox = Color3.fromRGB(150, 154, 156),
	Fonte = Color3.fromRGB(40, 40, 42),
	Laiton = Color3.fromRGB(150, 120, 60),
	Viande = Color3.fromRGB(112, 34, 34),
	Gras = Color3.fromRGB(196, 170, 140),
	Carton = Color3.fromRGB(132, 104, 70),
	Toile = Color3.fromRGB(150, 132, 98),
	Vitre = Color3.fromRGB(16, 22, 34),
	Miroir = Color3.fromRGB(70, 78, 80),
	Papier = Color3.fromRGB(196, 186, 160),
	Lieges = Color3.fromRGB(120, 84, 52),
	Neon = Color3.fromRGB(255, 232, 196),
	NeonVert = Color3.fromRGB(214, 236, 200),
	NeonFroid = Color3.fromRGB(186, 222, 255),
	Ampoule = Color3.fromRGB(255, 196, 130),
	Eteint = Color3.fromRGB(86, 86, 82),
	Sang = Color3.fromRGB(66, 12, 12),
	Eau = Color3.fromRGB(40, 52, 56),
	Lanieres = Color3.fromRGB(190, 205, 210),
	Plante = Color3.fromRGB(62, 52, 34),
	Email = Color3.fromRGB(184, 182, 168), -- métal émaillé blanc sale (infirmerie)
	Oxygene = Color3.fromRGB(46, 82, 58),
	Cuir = Color3.fromRGB(66, 44, 30),
	Rideau = Color3.fromRGB(122, 142, 128),
	CroixRouge = Color3.fromRGB(132, 40, 34),
}
Builder.Colors = C

-- Une pièce plus petite que ça (diagonale, en studs) ne fait pas d'ombre : elle ne se verrait pas.
Builder.SmallShadow = 1.4

-- Distance (studs) au-delà de laquelle on ne dessine plus les inscriptions (SurfaceGui).
Builder.GuiDistance = 60

-- Ids des images du décor (clés de tools/gen_decals.py), posés par MapService avant la
-- construction (Shared/Assets.Images) ; vides dans les tests Lune.
Builder.Images = {} :: { [string]: number }

-- Image collée sur une face d'une pièce (attribut Image = sa clé, pour les aperçus).
function Builder.decal(part: BasePart, key: string, face: Enum.NormalId, props: { [string]: any }?): Decal
	local d = Instance.new("Decal")
	d.Name = key
	d.Face = face
	local id = Builder.Images[key]
	if typeof(id) == "number" and id > 0 then
		d.Texture = "rbxassetid://" .. id
	end
	d:SetAttribute("Image", key)
	if props then
		for k, v in props do
			(d :: any)[k] = v
		end
	end
	d.Parent = part
	return d
end

-- Sols : matériau, couleur, et matériau scanné (tools/gen_materiaux.py ; sans nom : celui qui
-- remplace le matériau de base partout).
local FLOORS = {
	Couloir = { M.CeramicTiles, Color3.fromRGB(116, 110, 98), "Damier" },
	Parquet = { M.WoodPlanks, Color3.fromRGB(102, 74, 50), "PointDeHongrie" },
	Carrelage = { M.CeramicTiles, Color3.fromRGB(140, 142, 132), "CarreauxUses" },
	Beton = { M.Concrete, Color3.fromRGB(92, 89, 84), "BetonFissure" },
	Marbre = { M.Marble, Color3.fromRGB(124, 115, 100), "MarbreUse" },
	Tole = { M.DiamondPlate, Color3.fromRGB(104, 110, 114) },
	Moquette = { M.Carpet, Color3.fromRGB(82, 42, 40) },
	Pierre = { M.Slate, Color3.fromRGB(96, 93, 86), "Dalles" },
	Plancher = { M.WoodPlanks, Color3.fromRGB(98, 80, 60) },
}

-- Murs de chaque étage : haut puis bas (soubassement). Peinture écaillée et lambris peint au
-- rez-de-chaussée, papier peint fané et lambris de bois à l'étage, pierre à la cave.
local WALLS = {
	Rez = {
		{ M.Plaster, C.Platre, "PlatreEcaille" },
		{ M.Wood, Color3.fromRGB(58, 78, 62), "Lambris" },
	},
	Etage = {
		{ M.Plaster, Color3.fromRGB(164, 138, 104), "PapierPeint" },
		{ M.Wood, Color3.fromRGB(92, 64, 44), "Lambris" },
	},
	Cave = {
		{ M.Slate, Color3.fromRGB(124, 116, 104), "MurCave" },
		{ M.Slate, Color3.fromRGB(104, 98, 88), "MurCave" },
	},
}

local FACING = { N = 0, S = 180, E = -90, W = 90 }

-- Orientation (lacet) pour que le devant d'un meuble regarde vers N, S, E ou W.
function Builder.facing(dir: string): number
	return assert(FACING[dir], "direction inconnue : " .. tostring(dir))
end

-- Repère d'un meuble posé au sol en (x, z), devant tourné vers `dir`.
function Builder.at(x: number, z: number, dir: string?): CFrame
	return CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(Builder.facing(dir or "N")), 0)
end

function Builder.new(root: Instance, settings: { Height: number, Wall: number, Band: number? })
	local self = setmetatable({}, Builder)
	self.root = root
	self.height = settings.Height
	self.thickness = settings.Wall -- épaisseur des murs (pas « wall » : c'est la méthode Builder:wall)
	self.band = settings.Band or 4
	self.base = 0 -- hauteur du sol de l'étage en cours (Builder:level)
	self.planks = false -- murs en planches (grenier)
	self.count = 0
	self.seed = 12345
	self.groups = {} :: { [string]: Folder }
	self.pendingDoors = {} :: { any } -- portes à poser (Builder:hangDoors)
	return self
end

-- Hasard reproductible (même carte à chaque partie).
function Builder:rand(a: number, b: number): number
	self.seed = (self.seed * 16807) % 2147483647
	return a + (b - a) * (self.seed / 2147483647)
end

-- La suite se construit à l'étage dont le sol est à `y`, avec `height` sous plafond.
function Builder:level(y: number, height: number?)
	self.base = y
	if height then
		self.height = height
	end
end

-- Rectangle { x1, z1, x2, z2 } moins des trous (rectangles) : liste de rectangles.
function Builder.cut(rect: { number }, holes: { { number } }?): { { number } }
	local list = { rect }
	local cuts: { { number } } = holes or {}
	for _, h in cuts do
		local out = {}
		for _, r in list do
			local x1, z1, x2, z2 = r[1], r[2], r[3], r[4]
			if h[3] <= x1 or h[1] >= x2 or h[4] <= z1 or h[2] >= z2 then
				table.insert(out, r)
			else
				local hx1, hz1 = math.max(h[1], x1), math.max(h[2], z1)
				local hx2, hz2 = math.min(h[3], x2), math.min(h[4], z2)
				if hz1 > z1 then
					table.insert(out, { x1, z1, x2, hz1 })
				end
				if hz2 < z2 then
					table.insert(out, { x1, hz2, x2, z2 })
				end
				if hx1 > x1 then
					table.insert(out, { x1, hz1, hx1, hz2 })
				end
				if hx2 < x2 then
					table.insert(out, { hx2, hz1, x2, hz2 })
				end
			end
		end
		list = out
	end
	return list
end

function Builder:group(name: string): Folder
	local g = self.groups[name]
	if not g then
		g = Instance.new("Folder")
		g.Name = name
		g.Parent = self.root
		self.groups[name] = g
	end
	return g
end

function Builder:part(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	material: Enum.Material,
	color: Color3,
	props: { [string]: any }?,
	className: string?
): Part
	local p = Instance.new(className or "Part") :: Part
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Material = material
	p.Color = color
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if size.Magnitude < Builder.SmallShadow then
		p.CastShadow = false
	end
	if props then
		for key, value in props do
			(p :: any)[key] = value
		end
	end
	if self.base ~= 0 then
		p.CFrame += Vector3.new(0, self.base, 0) -- étage en cours
	end
	p.Parent = parent
	self.count += 1
	return p
end

-- Pavé dans le repère d'un meuble : (x, y, z) est le centre, y compté depuis le sol.
function Builder:box(
	parent: Instance,
	name: string,
	cf: CFrame,
	size: Vector3,
	x: number,
	y: number,
	z: number,
	material: Enum.Material,
	color: Color3,
	props: { [string]: any }?
): Part
	return self:part(parent, name, size, cf * CFrame.new(x, y, z), material, color, props)
end

function Builder:model(parent: Instance, name: string, tag: string?): Model
	local m = Instance.new("Model")
	m.Name = name
	if tag then
		m:AddTag(tag)
	end
	m.Parent = parent
	return m
end

function Builder:furniture(name: string, tag: string?): Model
	local m = self:model(self:group("Mobilier"), name, tag)
	if tag then
		m:SetAttribute("Sol", self.base) -- hauteur du sol sous le meuble (HideService)
	end
	return m
end

-- Petit détail d'un meuble (poignée, pommeau, moulure...) : ne bloque rien, ni les pas, ni
-- les rayons, ni les chemins de Moui.
local DETAIL = { CanCollide = false, CanQuery = false, CanTouch = false }

local function withDetail(props: { [string]: any }?): { [string]: any }
	local out = table.clone(DETAIL)
	if props then
		for k, v in props do
			out[k] = v
		end
	end
	return out
end

function Builder:detail(
	parent: Instance,
	name: string,
	cf: CFrame,
	size: Vector3,
	x: number,
	y: number,
	z: number,
	material: Enum.Material,
	color: Color3,
	props: { [string]: any }?
): Part
	return self:box(parent, name, cf, size, x, y, z, material, color, withDetail(props))
end

-- Cylindre debout (axe Y local) de hauteur h et de diamètre d, centré en (x, y, z).
function Builder:cylinder(
	parent: Instance,
	name: string,
	cf: CFrame,
	h: number,
	d: number,
	x: number,
	y: number,
	z: number,
	material: Enum.Material,
	color: Color3,
	props: { [string]: any }?
): Part
	local all = { Shape = Enum.PartType.Cylinder }
	if props then
		for k, v in props do
			all[k] = v
		end
	end
	return self:part(
		parent,
		name,
		Vector3.new(h, d, d),
		cf * CFrame.new(x, y, z) * CFrame.Angles(0, 0, math.pi / 2),
		material,
		color,
		all
	)
end

-- Boule de diamètre d (détail : ne bloque rien).
function Builder:ball(
	parent: Instance,
	name: string,
	cf: CFrame,
	d: number,
	x: number,
	y: number,
	z: number,
	material: Enum.Material,
	color: Color3
): Part
	return self:box(
		parent,
		name,
		cf,
		Vector3.new(d, d, d),
		x,
		y,
		z,
		material,
		color,
		withDetail({ Shape = Enum.PartType.Ball })
	)
end

-- Nombre entre 0 et 1 tiré de la place d'un meuble (et de k) : varie les détails sans
-- toucher au hasard de la carte (Builder:rand), dont dépendent les autres placements.
function Builder.hash(cf: CFrame, k: number): number
	local p = cf.Position
	local v = math.sin(p.X * 12.9898 + p.Z * 78.233 + p.Y * 3.17 + k * 37.719) * 43758.5453
	return v - math.floor(v)
end

local BRASS = Color3.fromRGB(150, 120, 60)

-- Place d'un modèle 3D du décor (Shared/Assets.Models, tools/gen_meubles.py et
-- tools/gen_decor_models.py) que DecorService pose en jeu : `m` reçoit l'étiquette ModeleDecor,
-- et une pièce invisible « Pose » marque l'origine du modèle (repère du meuble, devant vers -Z)
-- avec les attributs Modele (sa clé), Taille (`fit` : taille voulue, 0 sur un axe = taille
-- d'origine) ou Echelle (`fit` = un nombre), et Teinte. Un meuble peut avoir plusieurs poses. Avec `hide`, les pièces simples de
-- `m` (l'ébauche) deviennent invisibles quand les modèles arrivent ; leurs collisions restent, et
-- celles qui ont l'attribut Garder restent visibles. Sans modèle chargé, l'ébauche reste.
function Builder:meshSpot(
	m: Instance,
	key: string,
	cf: CFrame,
	hide: boolean,
	fit: (Vector3 | number)?,
	tint: Color3?
): Part
	m:AddTag("ModeleDecor")
	m:SetAttribute("Cacher", hide)
	local pose = self:part(
		m,
		"Pose",
		Vector3.new(0.2, 0.2, 0.2),
		cf,
		M.SmoothPlastic,
		C.Papier,
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	pose:SetAttribute("Modele", key)
	if typeof(fit) == "number" then
		pose:SetAttribute("Echelle", fit)
	elseif fit then
		pose:SetAttribute("Taille", fit)
	end
	if tint then
		pose:SetAttribute("Teinte", tint)
	end
	return pose
end

-- Pièces de l'ébauche qui restent visibles à côté du modèle 3D (flamme, vitre, ardoise).
function Builder.keep(...: Instance)
	for _, d in { ... } do
		d:SetAttribute("Garder", true)
	end
end

-- Modèle répété côte à côte sur `length` (le long de X) : autant de modules d'environ `step`
-- studs que possible, étirés pour tomber juste.
function Builder:modules(m: Instance, key: string, cf: CFrame, length: number, step: number)
	local n = math.max(1, math.round(length / step))
	local w = length / n
	for i = 1, n do
		self:meshSpot(m, key, cf * CFrame.new((i - (n + 1) / 2) * w, 0, 0), true, Vector3.new(w, 0, 0))
	end
end

-- Objet fait d'un seul modèle 3D (tools/gen_decor_models.py) : son ébauche est un pavé de sa
-- taille `size`, posé sur cf (sol, ou dessus d'un meuble). `solid` : il bloque le passage ; sinon
-- c'est un bibelot qu'on traverse. `scale` agrandit le modèle.
function Builder:object(key: string, cf: CFrame, size: Vector3, color: Color3, solid: boolean?, scale: number?): Model
	local m = self:furniture(key)
	local props = if solid then nil else withDetail()
	self:box(m, "Corps", cf, size, 0, size.Y / 2, 0, M.WoodPlanks, color, props)
	self:meshSpot(m, key, cf, true, scale)
	return m
end

-- ------------------------------------------------------------------ structure

-- Sol d'une pièce, percé des trous `holes` (vide au-dessus d'un escalier). Au rez-de-chaussée
-- une dalle de 1 ; aux étages un plancher de 0,5 posé sur le plafond de l'étage du dessous.
function Builder:floor(rect: { number }, style: string, holes: { { number } }?)
	local f = assert(FLOORS[style], "sol inconnu : " .. style)
	local t = if self.base > 0 then 0.5 else 1
	for _, r in Builder.cut(rect, holes) do
		self:part(
			self:group("Structure"),
			"Sol",
			Vector3.new(r[3] - r[1], t, r[4] - r[2]),
			CFrame.new((r[1] + r[3]) / 2, -t / 2, (r[2] + r[4]) / 2),
			f[1],
			f[2],
			f[3] and { MaterialVariant = f[3] }
		)
	end
end

-- Plafond (dalle de 0,5 sous le plancher de l'étage du dessus), percé des trous `holes`.
function Builder:ceiling(bounds: { number }, holes: { { number } }?)
	local rect = { bounds[1] - 0.5, bounds[2] - 0.5, bounds[3] + 0.5, bounds[4] + 0.5 }
	for _, r in Builder.cut(rect, holes) do
		self:part(
			self:group("Structure"),
			"Plafond",
			Vector3.new(r[3] - r[1], 0.5, r[4] - r[2]),
			CFrame.new((r[1] + r[3]) / 2, self.height + 0.25, (r[2] + r[4]) / 2),
			M.Plaster,
			C.Plafond
		)
	end
end

-- Repère d'un point du mur : X local le long du mur, Z local dans l'épaisseur.
local function wallFrame(alongX: boolean, fixed: number): (number, number) -> CFrame
	return function(along: number, y: number): CFrame
		if alongX then
			return CFrame.new(along, y, fixed)
		end
		return CFrame.new(fixed, y, along) * CFrame.Angles(0, math.pi / 2, 0)
	end
end

-- Habillage des murs de l'étage en cours : haut et bas (table WALLS).
function Builder:wallSkin(): (any, any)
	local skin = if self.base > 0 then WALLS.Etage elseif self.base < 0 then WALLS.Cave else WALLS.Rez
	return skin[1], skin[2]
end

function Builder:wallSpan(frame: (number, number) -> CFrame, s: number, e: number)
	local len = e - s
	if len <= 0.05 then
		return
	end
	local mid = (s + e) / 2
	local g = self:group("Structure")
	local t, h, band = self.thickness, self.height, self.band
	if self.planks then
		-- Grenier : murs bas en planches brutes, sans soubassement.
		self:part(g, "Mur", Vector3.new(len, h, t), frame(mid, h / 2), M.WoodPlanks, Color3.fromRGB(78, 62, 46))
		self:part(g, "Plinthe", Vector3.new(len, 0.5, t + 0.2), frame(mid, 0.25), M.Wood, C.Plinthe)
		return
	end
	local top, low = self:wallSkin()
	local upper, lower = Vector3.new(len, h - band, t), Vector3.new(len, band, t)
	self:part(g, "Mur", upper, frame(mid, band + (h - band) / 2), top[1], top[2], { MaterialVariant = top[3] })
	self:part(g, "Soubassement", lower, frame(mid, band / 2), low[1], low[2], { MaterialVariant = low[3] })
	self:part(g, "Cimaise", Vector3.new(len, 0.3, t + 0.3), frame(mid, band), M.Wood, C.BoisSombre)
	self:part(g, "Plinthe", Vector3.new(len - 0.02, 0.6, t + 0.2), frame(mid, 0.3), M.Wood, C.Plinthe)
end

--[[
	Mur droit de From à To (horizontal ou vertical), percé de portes :
	{ At = position le long du mur, Width, Height, Kind = "Passage" | "Sortie" | "Froide" }.
	Le mur dépasse d'une demi-épaisseur à chaque bout pour fermer les angles.
]]
function Builder:wall(w: { From: { number }, To: { number }, Doors: { any }? })
	local x1, z1, x2, z2 = w.From[1], w.From[2], w.To[1], w.To[2]
	local alongX = z1 == z2
	assert(alongX or x1 == x2, "un mur doit être horizontal ou vertical")
	local a0 = if alongX then math.min(x1, x2) else math.min(z1, z2)
	local a1 = if alongX then math.max(x1, x2) else math.max(z1, z2)
	local frame = wallFrame(alongX, if alongX then z1 else x1)
	local doors = table.clone(w.Doors or {})
	table.sort(doors, function(a, b)
		return a.At < b.At
	end)
	-- Un cheveu de moins que la demi-épaisseur : deux faces au même endroit scintillent.
	local reach = self.thickness / 2 - 0.02
	local cursor = a0 - reach
	local skin = self:wallSkin()
	for _, d in doors do
		local s, e = d.At - d.Width / 2, d.At + d.Width / 2
		self:wallSpan(frame, cursor, s)
		if d.Height < self.height then
			self:part(
				self:group("Structure"),
				"Linteau",
				Vector3.new(e - s, self.height - d.Height, self.thickness),
				frame(d.At, d.Height + (self.height - d.Height) / 2),
				skin[1],
				skin[2],
				{ MaterialVariant = skin[3] }
			)
		end
		self:doorway(frame, d)
		cursor = e
	end
	self:wallSpan(frame, cursor, a1 + reach)
end

function Builder:doorway(frame: (number, number) -> CFrame, d: any)
	local g = self:group("Structure")
	local cold = d.Kind == "Froide"
	local mat = if cold then M.Metal else M.Wood
	local color = if cold then C.Metal else C.BoisSombre
	local depth = self.thickness + 0.4
	local s, e = d.At - d.Width / 2, d.At + d.Width / 2
	for _, x in { s + 0.25, e - 0.25 } do
		self:part(g, "Chambranle", Vector3.new(0.5, d.Height, depth), frame(x, d.Height / 2), mat, color)
	end
	self:part(g, "Chambranle", Vector3.new(d.Width, 0.5, depth), frame(d.At, d.Height - 0.25), mat, color)
	if d.Kind == "Passage" and d.Width <= 8 and not d.NoLeaf then
		table.insert(self.pendingDoors, { frame = frame, d = d, base = self.base, height = self.height })
	end
	if d.Kind == "Sortie" then
		self:exitDoor(frame, d)
	elseif cold then
		-- Rideau à lanières de chambre froide : on passe au travers.
		local strips = self:model(g, "Lanieres")
		local inner = d.Width - 1
		local n = math.floor(inner / 0.8)
		for i = 0, n - 1 do
			local x = s + 0.5 + (i + 0.5) * inner / n
			self:part(
				strips,
				"Laniere",
				Vector3.new(inner / n - 0.06, d.Height - 0.6, 0.06),
				frame(x, (d.Height - 0.5) / 2 + 0.05),
				M.SmoothPlastic,
				C.Lanieres,
				{ Transparency = 0.55, CanCollide = false, CastShadow = false }
			)
		end
	end
end

-- Grande porte d'entrée : fermée, barrée de planches et cadenassée.
function Builder:exitDoor(frame: (number, number) -> CFrame, d: any)
	local door = self:model(self:group("Structure"), "PorteDeSortie", "Sortie")
	local inner = d.Width - 1
	local h = d.Height - 0.5
	for _, side in { -1, 1 } do
		local x = d.At + side * inner / 4
		self:part(door, "Battant", Vector3.new(inner / 2 - 0.05, h, 0.5), frame(x, h / 2), M.Wood, C.Bois)
		for _, y in { 2, h - 2 } do
			self:part(door, "Ferrure", Vector3.new(inner / 2 - 0.4, 0.35, 0.62), frame(x, y), M.Metal, C.Rouille)
		end
	end
	-- Planches clouées en travers (des deux côtés du mur).
	for _, z in { -0.55, 0.55 } do
		for i, y in { 2.6, 5.2, 7.6 } do
			local angle = math.rad(if i % 2 == 0 then 9 else -7)
			self:part(
				door,
				"Planche",
				Vector3.new(inner + 1.2, 0.7, 0.25),
				frame(d.At, y) * CFrame.new(0, 0, z) * CFrame.Angles(0, 0, angle),
				M.WoodPlanks,
				C.BoisClair
			)
		end
	end
	self:part(
		door,
		"Chaine",
		Vector3.new(inner * 0.6, 0.25, 0.2),
		frame(d.At, 4.2) * CFrame.new(0, 0, -0.75),
		M.Metal,
		C.MetalSombre
	)
	self:part(
		door,
		"Cadenas",
		Vector3.new(0.6, 0.8, 0.35),
		frame(d.At, 3.8) * CFrame.new(0, 0, -0.9),
		M.Metal,
		C.Rouille
	)
	-- Modèles : l'attribut Piece dit à ObjectiveService ce qui tourne et ce qui tombe.
	local function dress(key: string, piece: string, at: CFrame, fit: Vector3?)
		self:meshSpot(door, key, at, true, fit):SetAttribute("Piece", piece)
	end
	for _, side in { -1, 1 } do
		local leaf = frame(d.At + side * inner / 4, h / 2)
		dress(
			"BattantSortie",
			"Battant",
			if side < 0 then leaf else leaf * CFrame.Angles(0, math.pi, 0), -- pentures vers le dehors
			Vector3.new(inner / 2 - 0.05, h, 0)
		)
	end
	for _, z in { -0.5, 0.5 } do
		for i, y in { 2.6, 5.2, 7.6 } do
			local turn = CFrame.Angles(0, if i == 2 then math.pi else 0, math.rad(if i % 2 == 0 then -9 else -7))
			dress("Planche", "Planche", frame(d.At, y) * CFrame.new(0, 0, z) * turn, Vector3.new(inner + 1.2, 0, 0))
		end
	end
	dress("ChaineCadenas", "Chaine", frame(d.At, 4.2) * CFrame.new(0, 0, -0.68))
end

-- Panneaux qui recouvrent les murs d'une pièce de l'intérieur (faïence, tôle...).
-- openings : { { Side = "N"|"S"|"E"|"W", At = position, Width = largeur } }
function Builder:lining(rect: { number }, height: number, material: Enum.Material, color: Color3, openings: { any }?)
	local x1, z1, x2, z2 = rect[1], rect[2], rect[3], rect[4]
	-- Panneaux de 0,1 collés à la face du mur ; ils s'arrêtent avant ceux des murs voisins.
	local face = self.thickness / 2
	local stop = face + 0.12
	local g = self:group("Structure")
	local list: { any } = openings or {}
	local sides = {
		N = { a0 = x1 + stop, a1 = x2 - stop, frame = wallFrame(true, z1 + face + 0.06) },
		S = { a0 = x1 + stop, a1 = x2 - stop, frame = wallFrame(true, z2 - face - 0.06) },
		W = { a0 = z1 + stop, a1 = z2 - stop, frame = wallFrame(false, x1 + face + 0.06) },
		E = { a0 = z1 + stop, a1 = z2 - stop, frame = wallFrame(false, x2 - face - 0.06) },
	}
	for name, side in sides do
		local cuts = {}
		for _, o in list do
			if o.Side == name then
				table.insert(cuts, { o.At - o.Width / 2, o.At + o.Width / 2 })
			end
		end
		table.sort(cuts, function(a, b)
			return a[1] < b[1]
		end)
		local cursor = side.a0
		local function span(s: number, e: number)
			if e - s > 0.05 then
				self:part(
					g,
					"Revetement",
					Vector3.new(e - s, height, 0.1),
					side.frame((s + e) / 2, height / 2),
					material,
					color
				)
			end
		end
		for _, cut in cuts do
			span(cursor, cut[1])
			cursor = cut[2]
		end
		span(cursor, side.a1)
	end
end

-- ------------------------------------------------------------------ ouvertures et façade

-- Teintes du dehors : brique, pierre de taille, ardoise.
local DEHORS = {
	Brique = Color3.fromRGB(86, 54, 44),
	Pierre = Color3.fromRGB(104, 100, 92),
	Ardoise = Color3.fromRGB(46, 48, 54),
	Toit = Color3.fromRGB(40, 40, 42),
	Volet = Color3.fromRGB(56, 70, 62),
	Peinture = Color3.fromRGB(118, 114, 102),
}
Builder.Dehors = DEHORS

-- Boîte alignée sur les axes du monde (coins bas et haut) d'un pavé (Builder.aabb).
function Builder.worldBox(cf: CFrame, size: Vector3): (Vector3, Vector3)
	local b = Builder.aabb(cf, size)
	return Vector3.new(b[1], b[2], b[3]), Vector3.new(b[4], b[5], b[6])
end

-- Pièces des murs et de la façade que Builder:pierce découpe autour d'une ouverture.
local PIERCED = {
	Mur = true,
	Soubassement = true,
	Cimaise = true,
	Plinthe = true,
	Linteau = true,
	Revetement = true,
	Facade = true,
	Socle = true,
	Bandeau = true,
	Corniche = true,
	Acrotere = true,
}

-- Copie de `p` (même orientation) qui remplit la boîte du monde (lo, hi).
local function slab(p: BasePart, lo: Vector3, hi: Vector3)
	local cf = p.CFrame
	local _, _, _, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf:GetComponents()
	local s = hi - lo
	local c = p:Clone()
	c.Size = Vector3.new(
		math.abs(r00) * s.X + math.abs(r10) * s.Y + math.abs(r20) * s.Z,
		math.abs(r01) * s.X + math.abs(r11) * s.Y + math.abs(r21) * s.Z,
		math.abs(r02) * s.X + math.abs(r12) * s.Y + math.abs(r22) * s.Z
	)
	c.CFrame = (cf - cf.Position) + (lo + hi) / 2
	c.Parent = p.Parent
end

--[[
	Perce une ouverture (boîte du monde lo..hi, hauteurs absolues) : les pièces des murs, des
	revêtements et de la façade qu'elle traverse de part en part (`through` = axe "X" ou "Z" de
	l'épaisseur) sont remplacées par leurs morceaux autour (gauche, droite, dessous, dessus).
]]
function Builder:pierce(lo: Vector3, hi: Vector3, through: string)
	local eps = 0.01
	local alongX = through == "Z"
	for _, name in { "Structure", "Facade" } do
		local g = self.groups[name]
		if not g then
			continue
		end
		for _, p in g:GetChildren() do
			if not (p:IsA("Part") and PIERCED[p.Name]) then
				continue
			end
			local a, b = Builder.worldBox(p.CFrame, p.Size)
			if
				a.X >= hi.X - eps
				or b.X <= lo.X + eps
				or a.Y >= hi.Y - eps
				or b.Y <= lo.Y + eps
				or a.Z >= hi.Z - eps
				or b.Z <= lo.Z + eps
			then
				continue
			end
			-- Seulement une pièce que l'ouverture traverse sur toute son épaisseur.
			if alongX and (a.Z < lo.Z - eps or b.Z > hi.Z + eps) then
				continue
			elseif not alongX and (a.X < lo.X - eps or b.X > hi.X + eps) then
				continue
			end
			local function piece(u0: number, u1: number, y0: number, y1: number)
				if u1 - u0 > 0.02 and y1 - y0 > 0.02 then
					if alongX then
						slab(p, Vector3.new(u0, y0, a.Z), Vector3.new(u1, y1, b.Z))
					else
						slab(p, Vector3.new(a.X, y0, u0), Vector3.new(b.X, y1, u1))
					end
					self.count += 1
				end
			end
			local u0, u1 = if alongX then a.X else a.Z, if alongX then b.X else b.Z
			local h0, h1 = if alongX then lo.X else lo.Z, if alongX then hi.X else hi.Z
			piece(u0, math.min(h0, u1), a.Y, b.Y)
			piece(math.max(h1, u0), u1, a.Y, b.Y)
			local m0, m1 = math.max(u0, h0), math.min(u1, h1)
			piece(m0, m1, a.Y, math.min(lo.Y, b.Y))
			piece(m0, m1, math.max(hi.Y, a.Y), b.Y)
			p:Destroy()
			self.count -= 1
		end
	end
end

--[[
	Façade d'un bâtiment dont `rect` = axes de ses murs extérieurs, de y0 à y1 (hauteurs
	absolues, à construire avec `self.base` = 0) : peau de brique collée aux murs (épaisseur
	`opts.Skin`), socle de pierre en bas (`opts.Socle` = son dessus), bandeaux de pierre aux
	hauteurs `opts.Bands`, corniche en haut. `opts.Parapet` = dessus du toit plat : l'acrotère
	le borde, posé sur les murs. Les portes et les fenêtres la percent ensuite (Builder:pierce).
]]
function Builder:facade(rect: { number }, y0: number, y1: number, opts: { [string]: any }?)
	local o = opts or {}
	local g = self:group("Facade")
	local x1, z1, x2, z2 = rect[1], rect[2], rect[3], rect[4]
	local t = self.thickness / 2
	local skin = o.Skin or 0.4
	-- Couche hors des murs, de d0 à d1 comptés depuis leur face extérieure, entre ya et yb.
	local function ring(d0: number, d1: number, ya: number, yb: number, name: string, mat: Enum.Material, color: Color3)
		local look = if name == "Socle" then { MaterialVariant = "MurCave" } else nil
		local o0, o1 = t + d0, t + d1
		local ym, h = (ya + yb) / 2, yb - ya
		for _, side in { -1, 1 } do
			-- Nord et sud sur toute la longueur (coins compris), est et ouest entre les deux.
			local zc = if side < 0 then z1 - (o0 + o1) / 2 else z2 + (o0 + o1) / 2
			self:part(
				g,
				name,
				Vector3.new(x2 - x1 + 2 * o1, h, o1 - o0),
				CFrame.new((x1 + x2) / 2, ym, zc),
				mat,
				color,
				look
			)
			local xc = if side < 0 then x1 - (o0 + o1) / 2 else x2 + (o0 + o1) / 2
			self:part(
				g,
				name,
				Vector3.new(o1 - o0, h, z2 - z1 + 2 * o0),
				CFrame.new(xc, ym, (z1 + z2) / 2),
				mat,
				color,
				look
			)
		end
	end
	local top = if o.Parapet then y1 - 0.3 else y1 - 0.4
	ring(0, skin, y0, top, "Facade", M.Brick, DEHORS.Brique)
	if o.Socle then
		ring(0, skin + 0.15, y0, o.Socle, "Socle", M.Slate, DEHORS.Pierre)
	end
	for _, y in o.Bands or {} do
		ring(0, skin + 0.2, y - 0.35, y + 0.35, "Bandeau", M.Slate, DEHORS.Pierre)
	end
	if o.Parapet then
		-- Acrotère posé sur les murs (sans toucher leur face intérieure), chaperon de pierre.
		ring(-2 * t + 0.1, 0, o.Parapet, top, "Acrotere", M.Brick, DEHORS.Brique)
		ring(-2 * t + 0.1, skin + 0.4, top, y1, "Corniche", M.Slate, DEHORS.Pierre)
	else
		ring(0, skin + 0.4, top, y1, "Corniche", M.Slate, DEHORS.Pierre)
	end
end

-- Couverture d'un toit plat (dessus à `y` + 0,12), percée des rectangles `holes`.
function Builder:roofDeck(rect: { number }, y: number, holes: { { number } }?)
	for _, r in Builder.cut(rect, holes) do
		self:part(
			self:group("Facade"),
			"Couverture",
			Vector3.new(r[3] - r[1], 0.12, r[4] - r[2]),
			CFrame.new((r[1] + r[3]) / 2, y + 0.06, (r[2] + r[4]) / 2),
			M.Asphalt,
			DEHORS.Toit
		)
	end
end

-- Souche de cheminée en brique sur un toit plat (pied à la hauteur y).
function Builder:chimney(x: number, z: number, y: number, h: number)
	local g = self:model(self:group("Facade"), "Cheminee")
	self:part(g, "Souche", Vector3.new(3.2, h, 2.2), CFrame.new(x, y + h / 2, z), M.Brick, DEHORS.Brique)
	self:part(g, "Bandeau", Vector3.new(3.5, 0.3, 2.5), CFrame.new(x, y + h - 0.9, z), M.Slate, DEHORS.Pierre)
	self:part(g, "Chapeau", Vector3.new(3.6, 0.35, 2.6), CFrame.new(x, y + h + 0.175, z), M.Slate, DEHORS.Pierre)
	for _, dx in { -0.75, 0.75 } do
		self:part(
			g,
			"Mitron",
			Vector3.new(1.2, 0.7, 0.7),
			CFrame.new(x + dx, y + h + 0.95, z) * CFrame.Angles(0, 0, math.pi / 2),
			M.Concrete,
			Color3.fromRGB(110, 72, 56),
			{ Shape = Enum.PartType.Cylinder }
		)
	end
end

-- ------------------------------------------------------------------ lumières

--[[
	Lumière au plafond en (x, z) : { Kind = "Neon" | "Ampoule", State = "Allumee" | "Clignote"
	| "Eteinte", Color = Color3?, Yaw = degrés? (sens du néon), Height = hauteur d'accroche?,
	Drop = longueur du fil de l'ampoule? }.
]]
function Builder:light(x: number, z: number, l: any)
	local lamp = self:model(self:group("Lumieres"), "Lampe")
	local h = l.Height or self.height -- Height : accrochée plus bas (entrait du grenier)
	local on = l.State ~= "Eteinte"
	local color = l.Color or (if l.Kind == "Ampoule" then C.Ampoule else C.Neon)
	local cf = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(l.Yaw or 0), 0)
	local glow: Part
	local light = Instance.new("PointLight")
	if l.Kind == "Ampoule" then
		local drop = l.Drop or 2.4 -- longueur du fil
		Builder.keep(
			self:box(lamp, "Fil", cf, Vector3.new(0.08, drop, 0.08), 0, h - drop / 2, 0, M.SmoothPlastic, C.Fonte)
		)
		glow = self:box(
			lamp,
			"Ampoule",
			cf,
			Vector3.new(0.6, 0.6, 0.6),
			0,
			h - drop - 0.2,
			0,
			if on then M.Neon else M.Glass,
			if on then color else C.Eteint,
			{ Shape = Enum.PartType.Ball, CastShadow = false }
		)
		light.Range = 16
		self:meshSpot(lamp, "Ampoule", cf * CFrame.new(0, h - drop - 0.2, 0), true):SetAttribute("SansOmbre", true)
		light.Brightness = 0.9
	else
		self:box(lamp, "Boitier", cf, Vector3.new(5, 0.35, 1.1), 0, h - 0.18, 0, M.Metal, C.MetalSombre)
		glow = self:box(
			lamp,
			"Tube",
			cf,
			Vector3.new(4.4, 0.25, 0.45),
			0,
			h - 0.45,
			0,
			if on then M.Neon else M.SmoothPlastic,
			if on then color else C.Eteint,
			{ CastShadow = false }
		)
		light.Range = 20
		self:meshSpot(lamp, "Neon", cf * CFrame.new(0, h, 0), true):SetAttribute("SansOmbre", true)
		light.Brightness = 1
	end
	light.Color = color
	light.Shadows = true
	light.Enabled = on
	light.Parent = glow
	glow:SetAttribute("Couleur", color)
	if on then
		glow:SetAttribute("Force", light.Brightness) -- (pleine lumière, pour les clients)
		glow:AddTag("Lampe")
	end
	Builder.keep(glow)
	if l.State == "Clignote" then
		glow:AddTag("Clignote")
	end
	return lamp
end

--[[
	Fenêtre percée dans un mur extérieur (`cf` posé sur la face intérieure du mur, +Z local
	vers le dehors) : le mur, ses revêtements et la façade sont découpés (Builder:pierce),
	ébrasement de bois dans l'épaisseur, croisée à six carreaux au milieu du mur, appui et
	chambranle dedans, appui et linteau de pierre dehors, volets contre la façade. Trois
	planches clouées condamnent la fenêtre : entre elles, on voit la cour, la pluie et l'orage.
	Builder.Window = taille de l'ouverture (hauteurs comptées depuis le sol de l'étage).
]]
Builder.Window = { Width = 3.5, Bottom = 4.7, Top = 9.3 }

function Builder:window(cf: CFrame)
	local W, y0, y1 = Builder.Window.Width, Builder.Window.Bottom, Builder.Window.Top
	local hw, h, ym = W / 2, y1 - y0, (y0 + y1) / 2
	local d = self.thickness
	local x, _, z, _, _, _, _, _, _, _, _, r22 = cf:GetComponents()
	local lo, hi = Builder.worldBox(cf * CFrame.new(0, ym + self.base, d / 2 + 0.3), Vector3.new(W, h, d + 2.6))
	self:pierce(lo, hi, if math.abs(r22) > 0.5 then "Z" else "X")

	local w = self:furniture("Fenetre")
	local dark, paint, stone = C.BoisSombre, DEHORS.Peinture, DEHORS.Pierre
	-- Ébrasement : planches qui habillent l'épaisseur du mur.
	for _, sx in { -1, 1 } do
		self:box(w, "Ebrasement", cf, Vector3.new(0.2, h, d), sx * (hw - 0.1), ym, d / 2, M.Wood, dark)
	end
	for _, y in { y0 + 0.1, y1 - 0.1 } do
		self:box(w, "Ebrasement", cf, Vector3.new(W - 0.4, 0.2, d), 0, y, d / 2, M.Wood, dark)
	end
	-- Croisée au milieu du mur : vitre, dormant, meneau, petits bois (3 rangs de 2 carreaux).
	local sw, sh, zc = W - 0.4, h - 0.4, d / 2
	local glass = self:box(
		w,
		"Vitre",
		cf,
		Vector3.new(sw, sh, 0.06),
		0,
		ym,
		zc,
		M.Glass,
		Color3.fromRGB(84, 98, 110),
		{ Transparency = 0.65, Reflectance = 0.1, CastShadow = false }
	)
	for _, sx in { -1, 1 } do
		self:box(w, "Croisee", cf, Vector3.new(0.18, sh, 0.22), sx * (sw / 2 - 0.09), ym, zc, M.Wood, paint)
	end
	for _, y in { y0 + 0.29, y1 - 0.29 } do
		self:box(w, "Croisee", cf, Vector3.new(sw - 0.36, 0.18, 0.22), 0, y, zc, M.Wood, paint)
	end
	self:box(w, "Meneau", cf, Vector3.new(0.14, sh - 0.36, 0.2), 0, ym, zc, M.Wood, paint)
	for k = 1, 2 do
		self:box(w, "PetitBois", cf, Vector3.new(sw - 0.36, 0.1, 0.16), 0, y0 + 0.2 + k * sh / 3, zc, M.Wood, paint)
	end
	-- Dedans : chambranle et appui.
	for _, sx in { -1, 1 } do
		self:box(w, "Cadre", cf, Vector3.new(0.3, h + 0.6, 0.2), sx * (hw + 0.15), ym + 0.15, -0.1, M.Wood, dark)
	end
	self:box(w, "Cadre", cf, Vector3.new(W + 0.6, 0.3, 0.2), 0, y1 + 0.15, -0.1, M.Wood, dark)
	self:box(w, "Appui", cf, Vector3.new(W + 0.9, 0.16, 0.6), 0, y0 - 0.08, -0.2, M.Wood, dark)
	-- Dehors : appui et linteau de pierre, volets contre la façade (l'un pend, décroché).
	self:box(w, "Rebord", cf, Vector3.new(W + 0.8, 0.3, 0.9), 0, y0 - 0.15, d + 0.25, M.Slate, stone)
	self:box(w, "Plateband", cf, Vector3.new(W + 0.8, 0.55, 0.6), 0, y1 + 0.275, d + 0.2, M.Slate, stone)
	local hang = math.floor(math.abs(x * 7 + z * 13 + self.base * 3)) % 4 -- 0 : volet gauche décroché
	for _, sx in { -1, 1 } do
		local v = cf * CFrame.new(sx * (hw + 0.95), ym, d + 0.47)
		if hang == 0 and sx < 0 then
			v *= CFrame.new(0, -0.35, 0) * CFrame.Angles(0, 0, math.rad(-9))
		end
		self:part(w, "Volet", Vector3.new(1.75, h + 0.2, 0.12), v, M.WoodPlanks, DEHORS.Volet)
		for _, y in { -h / 2 + 0.6, h / 2 - 0.6 } do
			self:part(w, "Penture", Vector3.new(1.5, 0.14, 0.05), v * CFrame.new(0, y, 0.085), M.Metal, C.Rouille)
		end
	end
	-- Planches clouées en travers.
	for i, y in { 5.6, 7.1, 8.4 } do
		local p = self:box(w, "Planche", cf, Vector3.new(W + 0.9, 0.55, 0.18), 0, y, -0.35, M.WoodPlanks, C.BoisClair)
		p.CFrame *= CFrame.Angles(0, 0, math.rad(if i == 2 then -12 else 6))
	end
	-- Un filet de clair de lune passe entre les planches.
	local moon = Instance.new("SurfaceLight")
	moon.Face = Enum.NormalId.Front
	moon.Color = Color3.fromRGB(120, 150, 205)
	moon.Brightness = 0.35
	moon.Range = 12
	moon.Angle = 60
	moon.Parent = glass
	glass:AddTag("VitreDehors")
	Builder.keep(glass)
	self:meshSpot(w, if hang == 0 then "FenetreVolet" else "Fenetre", cf, true)
end

-- ------------------------------------------------------------------ repères

function Builder:spawn(x: number, z: number, dir: string)
	local s = Instance.new("SpawnLocation")
	s.Name = "Apparition"
	s.Anchored = true
	s.Size = Vector3.new(4, 0.2, 4)
	s.CFrame = Builder.at(x, z, dir) * CFrame.new(0, 0.1 + self.base, 0)
	s.Transparency = 1
	s.CanCollide = false
	s.CanQuery = false
	s.CanTouch = false
	s.Neutral = true
	s.Duration = 0
	s.Parent = self:group("Reperes")
	self.count += 1
end

function Builder:marker(name: string, tag: string, x: number, z: number)
	local p = self:part(
		self:group("Reperes"),
		name,
		Vector3.new(1, 1, 1),
		CFrame.new(x, 0.5, z),
		M.SmoothPlastic,
		Color3.fromRGB(255, 0, 0),
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	p:AddTag(tag)
	return p
end

-- ------------------------------------------------------------------ meubles

-- Lit métallique de dortoir, tête contre le mur (+Z local), pied vers le devant.
function Builder:bed(cf: CFrame)
	local m = self:furniture("Lit", "Cachette")
	m:SetAttribute("Type", "Lit")
	for _, x in { -1.65, 1.65 } do
		for _, z in { -3.45, 3.45 } do
			self:box(m, "Pied", cf, Vector3.new(0.22, 1.4, 0.22), x, 0.7, z, M.Metal, C.MetalSombre)
		end
		self:box(m, "Longeron", cf, Vector3.new(0.18, 0.25, 7.1), x, 1.25, 0, M.Metal, C.MetalSombre)
	end
	self:box(m, "Sommier", cf, Vector3.new(3.3, 0.12, 7), 0, 1.3, 0, M.DiamondPlate, C.MetalSombre)
	self:box(m, "Matelas", cf, Vector3.new(3.3, 0.55, 6.9), 0, 1.64, 0, M.Fabric, C.Drap)
	self:box(m, "Oreiller", cf, Vector3.new(2.3, 0.38, 1.2), self:rand(-0.3, 0.3), 2.08, 2.8, M.Fabric, C.Drap)
	local blanket = if self:rand(0, 1) < 0.3 then C.CouvertureRouge else C.Couverture
	local messy = self:rand(-8, 8)
	local cover = self:box(m, "Couverture", cf, Vector3.new(3.5, 0.14, 4.3), 0, 1.98, -1.2, M.Fabric, blanket)
	cover.CFrame *= CFrame.Angles(0, math.rad(messy), 0)
	for _, x in { -1.8, 1.8 } do
		self:box(m, "Pan", cf, Vector3.new(0.1, 0.8, 4.2), x, 1.6, -1.2, M.Fabric, blanket)
	end
	-- Tête de lit haute, pied de lit bas.
	for _, x in { -1.68, 1.68 } do
		self:box(m, "Montant", cf, Vector3.new(0.24, 3.2, 0.24), x, 1.6, 3.5, M.Metal, C.MetalSombre)
		self:box(m, "Montant", cf, Vector3.new(0.24, 2.2, 0.24), x, 1.1, -3.5, M.Metal, C.MetalSombre)
	end
	self:box(m, "Traverse", cf, Vector3.new(3.6, 0.22, 0.22), 0, 3.05, 3.5, M.Metal, C.MetalSombre)
	self:box(m, "Traverse", cf, Vector3.new(3.6, 0.22, 0.22), 0, 2.1, -3.5, M.Metal, C.MetalSombre)
	for _, x in { -0.8, 0, 0.8 } do
		self:box(m, "Barreau", cf, Vector3.new(0.1, 1.2, 0.1), x, 2.4, 3.5, M.Metal, C.MetalSombre)
	end
	-- Pommeaux des montants, drap rabattu sur la couverture.
	for _, x in { -1.68, 1.68 } do
		self:ball(m, "Pommeau", cf, 0.34, x, 3.3, 3.5, M.Metal, C.MetalSombre)
		self:ball(m, "Pommeau", cf, 0.32, x, 2.3, -3.5, M.Metal, C.MetalSombre)
	end
	local fold = self:detail(m, "Revers", cf, Vector3.new(3.4, 0.05, 0.55), 0, 0, 0, M.Fabric, C.Drap)
	fold.CFrame = cover.CFrame * CFrame.new(0, 0.085, 1.88)
	-- Un lit sur quatre ou cinq : un vieil ours en peluche assis contre l'oreiller.
	if Builder.hash(cf, 1) < 0.22 then
		self:teddy(
			m,
			cf
				* CFrame.new(if Builder.hash(cf, 2) < 0.5 then -0.85 else 0.85, 1.915, 2.05)
				* CFrame.Angles(0, (Builder.hash(cf, 3) - 0.5) * 0.8, 0)
		)
	end
	self:meshSpot(m, "LitFer", cf, true)
	local linen = if blanket == C.CouvertureRouge then "LiterieRouge" else "LiterieGrise"
	self:meshSpot(m, linen, cf * CFrame.new(0, 1.34, 0), true)
	return m
end

-- Vieil ours en peluche assis (repère au creux de son assise, il regarde vers -Z) : il lui
-- manque un œil.
function Builder:teddy(parent: Instance, cf: CFrame)
	parent = self:model(parent, "Ours")
	local fur = Color3.fromRGB(104, 78, 54)
	local pale = Color3.fromRGB(150, 122, 92)
	local dark = Color3.fromRGB(20, 18, 16)
	self:ball(parent, "Peluche", cf, 0.6, 0, 0.29, 0, M.Fabric, fur)
	self:ball(parent, "Peluche", cf, 0.36, 0, 0.27, -0.16, M.Fabric, pale) -- ventre
	self:ball(parent, "Peluche", cf, 0.46, 0, 0.78, -0.02, M.Fabric, fur) -- tête
	for _, x in { -0.17, 0.17 } do
		self:ball(parent, "Peluche", cf, 0.17, x, 0.98, 0, M.Fabric, fur) -- oreilles
		self:ball(parent, "Peluche", cf, 0.24, x * 1.9, 0.36, -0.1, M.Fabric, fur) -- bras
		self:ball(parent, "Peluche", cf, 0.27, x * 1.2, 0.12, -0.3, M.Fabric, fur) -- jambes
	end
	self:ball(parent, "Peluche", cf, 0.2, 0, 0.72, -0.22, M.Fabric, pale) -- museau
	self:ball(parent, "Peluche", cf, 0.07, 0, 0.76, -0.31, M.SmoothPlastic, dark) -- truffe
	self:ball(parent, "Peluche", cf, 0.065, -0.09, 0.85, -0.22, M.SmoothPlastic, dark) -- œil restant
	self:detail(parent, "Peluche", cf, Vector3.new(0.012, 0.09, 0.012), 0.09, 0.8, -0.23, M.Fabric, dark) -- fil
	self:meshSpot(parent, "Peluche", cf, true)
end

-- Table de chevet : modèle « TableDeChevet » (peinture usée, dortoirs) ou `key` (« ChevetSculpte »,
-- chambre du surveillant) ; dessus à 2,2 du sol, la bougie reste posée dessus.
function Builder:nightstand(cf: CFrame, key: string?)
	local m = self:furniture("TableDeChevet")
	self:box(m, "Caisson", cf, Vector3.new(1.5, 1.9, 1.4), 0, 1.2, 0, M.Wood, C.Bois)
	self:box(m, "Dessus", cf, Vector3.new(1.66, 0.08, 1.56), 0, 2.16, 0, M.Wood, C.BoisSombre)
	for _, x in { -0.62, 0.62 } do
		for _, z in { -0.56, 0.56 } do
			self:box(m, "Pied", cf, Vector3.new(0.16, 0.26, 0.16), x, 0.13, z, M.Wood, C.BoisSombre)
		end
	end
	self:detail(m, "Tiroir", cf, Vector3.new(1.3, 0.45, 0.05), 0, 1.8, -0.72, M.Wood, C.BoisSombre)
	self:detail(m, "Porte", cf, Vector3.new(1.3, 1.05, 0.05), 0, 0.97, -0.72, M.Wood, C.BoisSombre)
	self:ball(m, "Bouton", cf, 0.12, 0, 1.8, -0.78, M.Metal, BRASS)
	self:ball(m, "Bouton", cf, 0.1, 0.48, 1.0, -0.77, M.Metal, BRASS)
	-- Bougie à moitié fondue dans son bougeoir.
	local holder = self:cylinder(m, "Bougeoir", cf, 0.05, 0.34, 0.45, 2.225, 0.3, M.Metal, BRASS, DETAIL)
	local wax = 0.4 - Builder.hash(cf, 4) * 0.15
	local candle = self:cylinder(m, "Bougie", cf, wax, 0.18, 0.45, 2.25 + wax / 2, 0.3, M.SmoothPlastic, C.Papier)
	holder:SetAttribute("Garder", true)
	candle:SetAttribute("Garder", true)
	self:meshSpot(m, key or "TableDeChevet", cf, true)
	return m
end

-- Grande armoire (placard) : on pourra s'y cacher.
function Builder:wardrobe(cf: CFrame)
	local m = self:furniture("Placard", "Cachette")
	m:SetAttribute("Type", "Placard")
	self:box(m, "Caisson", cf, Vector3.new(5, 7.6, 2.4), 0, 4.1, 0.1, M.Wood, C.Bois)
	self:box(m, "Corniche", cf, Vector3.new(5.4, 0.4, 2.8), 0, 8.1, 0.1, M.Wood, C.BoisSombre)
	self:box(m, "Socle", cf, Vector3.new(5.2, 0.3, 2.6), 0, 0.15, 0.1, M.Wood, C.BoisSombre)
	-- Corniche à deux ressauts et petit fronton.
	self:detail(m, "Corniche", cf, Vector3.new(5.7, 0.12, 3.0), 0, 8.36, 0.1, M.Wood, C.BoisSombre)
	self:detail(m, "Fronton", cf, Vector3.new(2.2, 0.35, 0.12), 0, 8.6, -1.2, M.Wood, C.BoisSombre)
	self:ball(m, "Pommeau", cf, 0.3, 0, 8.86, -1.2, M.Wood, C.BoisSombre)
	for _, x in { -1.24, 1.24 } do
		self:box(m, "Porte", cf, Vector3.new(2.38, 7, 0.12), x, 4.1, -1.16, M.Wood, C.BoisClair)
		-- Deux panneaux moulurés par porte (haut et bas).
		self:box(m, "Moulure", cf, Vector3.new(1.8, 3.1, 0.06), x, 5.25, -1.24, M.Wood, C.Bois)
		self:box(m, "Moulure", cf, Vector3.new(1.8, 2.2, 0.06), x, 2.3, -1.24, M.Wood, C.Bois)
		self:detail(m, "Panneau", cf, Vector3.new(1.5, 2.8, 0.03), x, 5.25, -1.28, M.Wood, C.BoisClair)
		self:detail(m, "Panneau", cf, Vector3.new(1.5, 1.9, 0.03), x, 2.3, -1.28, M.Wood, C.BoisClair)
		self:box(m, "Poignee", cf, Vector3.new(0.14, 0.6, 0.14), x * 0.2, 4.2, -1.3, M.Metal, C.Rouille)
		for _, y in { 1.4, 6.8 } do
			self:detail(m, "Charniere", cf, Vector3.new(0.1, 0.4, 0.08), x * 1.95, y, -1.25, M.Metal, C.Fonte)
		end
	end
	self:detail(m, "Serrure", cf, Vector3.new(0.22, 0.34, 0.03), -0.22, 4.75, -1.24, M.Metal, BRASS)
	self:meshSpot(m, "Placard", cf, true)
	return m
end

-- Rangée de casiers métalliques (chacun est une cachette).
function Builder:lockers(cf: CFrame, count: number)
	local width = 2.35
	for i = 1, count do
		local x = (i - (count + 1) / 2) * width
		local m = self:furniture("Casier", "Cachette")
		m:SetAttribute("Type", "Casier")
		local color = if self:rand(0, 1) < 0.5 then C.Casier else C.CasierBleu
		self:box(m, "Caisson", cf, Vector3.new(width - 0.05, 7, 2.2), x, 3.5, 0, M.Metal, color)
		local door = self:box(m, "Porte", cf, Vector3.new(width - 0.35, 6.4, 0.08), x, 3.5, -1.12, M.Metal, color)
		if self:rand(0, 1) < 0.2 then
			door.CFrame *= CFrame.Angles(0, math.rad(self:rand(4, 10)), 0)
		end
		for k = 0, 3 do
			self:box(m, "Aeration", cf, Vector3.new(1.2, 0.08, 0.04), x, 5.9 - k * 0.25, -1.18, M.Metal, C.Fonte)
		end
		self:box(m, "Poignee", cf, Vector3.new(0.12, 0.7, 0.14), x + 0.7, 3.4, -1.2, M.Metal, C.Metal)
		local label =
			self:box(m, "Etiquette", cf, Vector3.new(0.52, 0.26, 0.04), x, 6.6, -1.225, M.SmoothPlastic, C.Papier)
		local gui = Instance.new("SurfaceGui")
		gui.Name = "Numero"
		gui.Face = Enum.NormalId.Front
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.MaxDistance = Builder.GuiDistance
		gui.PixelsPerStud = 60
		gui.LightInfluence = 1
		local text = Instance.new("TextLabel")
		text.BackgroundTransparency = 1
		text.Size = UDim2.fromScale(1, 1)
		text.Text = tostring(math.floor(Builder.hash(cf, i) * 90) + 10)
		text.TextColor3 = Color3.fromRGB(40, 34, 30)
		text.TextScaled = true
		text.FontFace = Font.new("rbxasset://fonts/families/SpecialElite.json")
		text.Parent = gui
		gui.Parent = label
		for _, y in { 1.2, 5.8 } do
			self:detail(
				m,
				"Charniere",
				cf,
				Vector3.new(0.08, 0.35, 0.08),
				x - (width - 0.35) / 2,
				y,
				-1.17,
				M.Metal,
				C.Fonte
			)
		end
		for k = 0, 2 do
			self:detail(m, "Aeration", cf, Vector3.new(1.2, 0.08, 0.04), x, 1.2 + k * 0.25, -1.18, M.Metal, C.Fonte)
		end
		-- Un casier sur cinq a gardé son cadenas.
		if Builder.hash(cf, i + 20) < 0.2 then
			self:detail(m, "Cadenas", cf, Vector3.new(0.22, 0.28, 0.1), x + 0.7, 2.85, -1.24, M.Metal, C.Rouille)
		end
		Builder.keep(label)
		local tint = if color == C.CasierBleu then Color3.fromRGB(196, 214, 255) else nil
		self:meshSpot(m, "Casier", cf * CFrame.new(x, 0, 0), true, nil, tint)
	end
end

-- Cage de retenue : on y enfermera les joueurs attrapés. Porte sur le devant.
-- `side` : décalage latéral du point de dépôt devant la porte (côté cadenas si positif,
-- côté charnière si négatif), à choisir du côté dégagé de la pièce.
function Builder:cage(cf: CFrame, side: number?)
	local m = self:furniture("Cage", "Cage")
	local half, h = 3, 7.6
	local socle = self:box(m, "Socle", cf, Vector3.new(6.2, 0.3, 6.2), 0, 0.15, 0, M.DiamondPlate, C.MetalSombre)
	-- Point de dépôt (au sol, devant la porte) : Moui y emporte le joueur avant de
	-- l'enfermer (CageService). Il doit être loin des meubles (map.test.luau le vérifie).
	local depot = Instance.new("Attachment")
	depot.Name = "Depot"
	depot.CFrame = CFrame.new(side or 1.3, -0.15, -6.5)
	depot.Parent = socle
	self:box(m, "Toit", cf, Vector3.new(6.2, 0.3, 6.2), 0, h + 0.15, 0, M.DiamondPlate, C.MetalSombre)
	for _, x in { -half, half } do
		for _, z in { -half, half } do
			self:box(m, "Poteau", cf, Vector3.new(0.35, h, 0.35), x, h / 2, z, M.Metal, C.Rouille)
		end
	end
	local function bars(x0: number, z0: number, x1: number, z1: number, parent: Instance)
		local len = math.max(math.abs(x1 - x0), math.abs(z1 - z0))
		local n = math.floor(len / 0.7)
		for i = 1, n - 1 do
			local t = i / n
			self:box(
				parent,
				"Barreau",
				cf,
				Vector3.new(0.14, h, 0.14),
				x0 + (x1 - x0) * t,
				h / 2,
				z0 + (z1 - z0) * t,
				M.Metal,
				C.MetalSombre
			)
		end
	end
	bars(-half, half, half, half, m) -- fond
	bars(-half, -half, -half, half, m) -- côtés
	bars(half, -half, half, half, m)
	-- Devant : un pan fixe et la porte (charnière à gauche).
	bars(-half, -half, -0.4, -half, m)
	local door = self:model(m, "Porte")
	door:SetAttribute("Ouverte", false)
	self:box(door, "Cadre", cf, Vector3.new(0.25, h - 0.4, 0.25), -0.25, h / 2, -half, M.Metal, C.Rouille)
	self:box(door, "Cadre", cf, Vector3.new(0.25, h - 0.4, 0.25), half - 0.25, h / 2, -half, M.Metal, C.Rouille)
	for _, y in { 0.6, h - 0.6 } do
		self:box(door, "Cadre", cf, Vector3.new(half, 0.22, 0.22), half / 2 - 0.25, y, -half, M.Metal, C.Rouille)
	end
	for i = 1, 3 do
		self:box(
			door,
			"Barreau",
			cf,
			Vector3.new(0.14, h - 1.2, 0.14),
			-0.25 + i * 0.8,
			h / 2,
			-half,
			M.Metal,
			C.MetalSombre
		)
	end
	self:box(door, "Cadenas", cf, Vector3.new(0.5, 0.7, 0.3), half - 0.6, 3.6, -half - 0.25, M.Metal, C.Rouille)
	self:meshSpot(door, "CagePorte", cf, true)
	self:meshSpot(m, "Cage", cf, true)
	-- Couverture sale au fond et chaîne au mur.
	self:box(m, "Couverture", cf, Vector3.new(2.6, 0.12, 1.8), 0.6, 0.36, 1.6, M.Fabric, C.CouvertureRouge)
	self:box(m, "Seau", cf, Vector3.new(0.9, 1, 0.9), -1.9, 0.8, 1.9, M.Metal, C.Rouille)
	return m
end

function Builder:table(cf: CFrame, length: number)
	local m = self:furniture("Table")
	self:box(m, "Plateau", cf, Vector3.new(length, 0.35, 4), 0, 2.8, 0, M.Wood, C.Bois)
	for _, x in { -length / 2 + 0.6, 0, length / 2 - 0.6 } do
		self:box(m, "Pied", cf, Vector3.new(0.4, 2.6, 3), x, 1.3, 0, M.Wood, C.BoisSombre)
	end
	for _, z in { -1.7, 1.7 } do
		self:detail(m, "Ceinture", cf, Vector3.new(length - 0.6, 0.35, 0.12), 0, 2.45, z, M.Wood, C.BoisSombre)
	end
	self:detail(m, "Entretoise", cf, Vector3.new(length - 1.2, 0.25, 0.25), 0, 0.6, 0, M.Wood, C.BoisSombre)
	for _, z in { -2.9, 2.9 } do
		self:box(m, "Banc", cf, Vector3.new(length, 0.3, 1.2), 0, 1.7, z, M.Wood, C.Bois)
		for _, x in { -length / 2 + 0.8, length / 2 - 0.8 } do
			self:box(m, "PiedDeBanc", cf, Vector3.new(0.3, 1.55, 0.9), x, 0.78, z, M.Wood, C.BoisSombre)
		end
	end
	-- Plateaux et gobelets abandonnés.
	local n = math.floor(length / 3)
	for i = 1, n do
		if self:rand(0, 1) < 0.6 then
			local x = (i - (n + 1) / 2) * 3 + self:rand(-0.5, 0.5)
			local z = if self:rand(0, 1) < 0.5 then -1.1 else 1.1
			local tray = self:box(m, "Plateau-repas", cf, Vector3.new(1.3, 0.08, 0.9), x, 3.02, z, M.Metal, C.Inox)
			tray.CFrame *= CFrame.Angles(0, math.rad(self:rand(-20, 20)), 0)
			self:meshSpot(m, "Couverts", tray.CFrame * CFrame.new(0, -0.03 - self.base, 0), true)
			self:box(m, "Gobelet", cf, Vector3.new(0.3, 0.45, 0.3), x + 0.8, 3.2, z * 0.6, M.Metal, C.Inox)
			-- Bol en fer blanc et cuillère sur le plateau.
			self:cylinder(m, "Bol", cf, 0.22, 0.55, x - 0.2, 3.17, z, M.Metal, C.Email, DETAIL)
			self:detail(m, "Cuillere", cf, Vector3.new(0.5, 0.03, 0.07), x + 0.35, 3.08, z, M.Metal, C.Inox)
		end
	end
	self:meshSpot(m, if length > 13 then "Refectoire16" else "Refectoire10", cf, true, Vector3.new(length, 0, 0))
	return m
end

function Builder:bench(cf: CFrame, length: number)
	local m = self:furniture("Banc")
	self:box(m, "Assise", cf, Vector3.new(length, 0.3, 1.3), 0, 1.7, 0, M.Wood, C.Bois)
	self:box(m, "Dossier", cf, Vector3.new(length, 1.4, 0.25), 0, 2.7, 0.55, M.Wood, C.Bois)
	for _, x in { -length / 2 + 0.4, length / 2 - 0.4 } do
		self:box(m, "Pied", cf, Vector3.new(0.3, 1.55, 1), x, 0.78, 0, M.Metal, C.MetalSombre)
	end
	self:meshSpot(m, "BancEglise", cf, true, Vector3.new(length, 0, 0))
	return m
end

function Builder:chair(cf: CFrame)
	local m = self:furniture("Chaise")
	self:box(m, "Assise", cf, Vector3.new(1.6, 0.2, 1.6), 0, 1.8, 0, M.Wood, C.Bois)
	-- Dossier : deux montants, une traverse haute cintrée et deux barreaux.
	for _, x in { -0.7, 0.7 } do
		self:box(m, "Dossier", cf, Vector3.new(0.18, 1.9, 0.18), x, 2.85, 0.7, M.Wood, C.BoisSombre)
	end
	self:box(m, "Dossier", cf, Vector3.new(1.6, 0.36, 0.16), 0, 3.55, 0.72, M.Wood, C.Bois)
	for _, y in { 2.35, 2.85 } do
		self:box(m, "Dossier", cf, Vector3.new(1.3, 0.14, 0.1), 0, y, 0.7, M.Wood, C.Bois)
	end
	for _, x in { -0.7, 0.7 } do
		for _, z in { -0.7, 0.7 } do
			self:box(m, "Pied", cf, Vector3.new(0.18, 1.7, 0.18), x, 0.85, z, M.Wood, C.BoisSombre)
		end
		self:detail(m, "Entretoise", cf, Vector3.new(0.1, 0.1, 1.3), x, 0.55, 0, M.Wood, C.BoisSombre)
	end
	self:detail(m, "Entretoise", cf, Vector3.new(1.3, 0.1, 0.1), 0, 0.75, 0, M.Wood, C.BoisSombre)
	self:meshSpot(m, "ChaiseBois", cf, true)
	return m
end

function Builder:radiator(cf: CFrame)
	local m = self:furniture("Radiateur")
	for i = 0, 9 do
		self:box(m, "Element", cf, Vector3.new(0.28, 2.4, 0.6), -1.6 + i * 0.36, 1.6, 0, M.Metal, C.Fonte)
	end
	self:box(m, "Tuyau", cf, Vector3.new(3.8, 0.2, 0.2), 0, 0.4, 0.1, M.Metal, C.Rouille)
	-- Collecteurs, pieds et robinet à volant.
	for _, y in { 0.5, 2.7 } do
		self:detail(m, "Collecteur", cf, Vector3.new(3.5, 0.12, 0.3), 0, y, 0, M.Metal, C.Fonte)
	end
	for _, x in { -1.5, 1.5 } do
		self:detail(m, "PiedRadiateur", cf, Vector3.new(0.3, 0.4, 0.5), x, 0.2, 0, M.Metal, C.Fonte)
	end
	self:detail(m, "Robinet", cf, Vector3.new(0.14, 0.4, 0.14), 1.85, 2.5, 0, M.Metal, C.Rouille)
	self:cylinder(m, "Volant", cf, 0.06, 0.36, 1.85, 2.75, 0, M.Metal, C.Rouille, DETAIL)
	self:meshSpot(m, "Radiateur", cf, true)
	return m
end

function Builder:noticeBoard(cf: CFrame, height: number?)
	local m = self:furniture("Panneau")
	local y = height or 5.5
	self:box(m, "Liege", cf, Vector3.new(5, 3, 0.2), 0, y, 0, M.Wood, C.Lieges)
	for _ = 1, 5 do
		local sheet = self:box(
			m,
			"Affiche",
			cf,
			Vector3.new(self:rand(0.8, 1.3), self:rand(1, 1.5), 0.04),
			self:rand(-1.8, 1.8),
			y + self:rand(-0.8, 0.8),
			-0.12,
			M.SmoothPlastic,
			C.Papier
		)
		sheet.CFrame *= CFrame.Angles(0, 0, math.rad(self:rand(-10, 10)))
	end
	for _, p in m:GetChildren() do
		Builder.keep(p)
	end
	self:meshSpot(m, "CadreSimple", cf * CFrame.new(0, y, 0.05), true, Vector3.new(5.15, 3.15, 0.3))
	return m
end

function Builder:counter(cf: CFrame, length: number, steel: boolean?)
	local m = self:furniture("Comptoir")
	local body = if steel then C.Inox else C.Bois
	self:box(m, "Caisson", cf, Vector3.new(length, 2.9, 2.4), 0, 1.45, 0, if steel then M.Metal else M.Wood, body)
	self:box(m, "Dessus", cf, Vector3.new(length + 0.2, 0.2, 2.7), 0, 3, 0, M.Metal, C.Inox)
	-- Modules d'environ 4 studs, étirés pour remplir la longueur.
	self:modules(m, if steel then "ComptoirInox" else "ComptoirBois", cf, length + 0.2, 4)
	return m
end

-- Grosse cuisinière en fonte avec une marmite.
function Builder:stove(cf: CFrame)
	local m = self:furniture("Cuisiniere")
	self:box(m, "Corps", cf, Vector3.new(5, 3, 2.6), 0, 1.5, 0, M.Metal, C.Fonte)
	self:box(m, "Four", cf, Vector3.new(3.4, 1.4, 0.1), 0, 1.3, -1.32, M.Metal, C.MetalSombre)
	self:box(m, "Barre", cf, Vector3.new(4.2, 0.15, 0.15), 0, 2.4, -1.5, M.Metal, C.Inox)
	self:box(m, "Hotte", cf, Vector3.new(5.6, 1.5, 2.8), 0, 9.5, 0, M.Metal, C.Inox)
	self:box(
		m,
		"Marmite",
		cf,
		Vector3.new(1.6, 1.8, 1.8),
		-1,
		3.9,
		0,
		M.Metal,
		C.Inox,
		{ Shape = Enum.PartType.Cylinder, CFrame = cf * CFrame.new(-1, 3.9, 0) * CFrame.Angles(0, 0, math.pi / 2) }
	)
	self:box(m, "Poele", cf, Vector3.new(1.4, 0.2, 1.4), 1.3, 3.1, 0.2, M.Metal, C.Fonte)
	self:meshSpot(m, "Cuisiniere", cf, true)
	self:meshSpot(m, "Hotte", cf * CFrame.new(0, 8.75, 0), true)
	return m
end

local BOOKS = {
	Color3.fromRGB(92, 44, 40),
	Color3.fromRGB(58, 70, 92),
	Color3.fromRGB(62, 80, 54),
	Color3.fromRGB(120, 96, 60),
	Color3.fromRGB(40, 36, 34),
}

-- Étagère métallique ; items = "Caisses" | "Bocaux" | "Classeurs" | "Livres".
-- `wood` : rayonnage en bois (bibliothèque) au lieu du métal.
-- Modèle 3D des rayons selon ce qu'ils portent.
local SHELVES = { Bocaux = "RayonBocaux", Livres = "RayonLivres", Classeurs = "RayonClasseurs" }

function Builder:shelf(cf: CFrame, length: number, items: string, wood: boolean?)
	local m = self:furniture("Etagere")
	local mat = if wood then M.Wood else M.Metal
	for _, x in { -length / 2 + 0.1, length / 2 - 0.1 } do
		if wood then
			self:box(m, "Joue", cf, Vector3.new(0.25, 7.2, 2), x, 3.6, 0, mat, C.BoisSombre)
		else
			for _, z in { -0.9, 0.9 } do
				self:box(m, "Montant", cf, Vector3.new(0.15, 7, 0.15), x, 3.5, z, mat, C.MetalSombre)
			end
		end
	end
	for _, y in { 0.4, 2.4, 4.4, 6.4 } do
		self:box(m, "Planche", cf, Vector3.new(length, 0.15, 2), 0, y, 0, mat, if wood then C.Bois else C.Metal)
		local x = -length / 2 + 0.4
		while x < length / 2 - 0.9 do
			local w = self:rand(0.7, 1.3)
			if self:rand(0, 1) < 0.75 then
				if items == "Bocaux" then
					self:box(
						m,
						"Bocal",
						cf,
						Vector3.new(0.6, 0.9, 0.6),
						x + 0.3,
						y + 0.53,
						self:rand(-0.3, 0.3),
						M.Glass,
						C.Toile,
						{ Transparency = 0.3 }
					)
					w = 0.8
				elseif items == "Livres" then
					local hgt = self:rand(1, 1.6)
					local book = self:box(
						m,
						"Livre",
						cf,
						Vector3.new(0.3, hgt, 1.3),
						x + 0.15,
						y + 0.08 + hgt / 2,
						0,
						M.SmoothPlastic,
						BOOKS[1 + math.floor(self:rand(0, #BOOKS - 0.01))]
					)
					if self:rand(0, 1) < 0.1 then
						book.CFrame *= CFrame.Angles(0, 0, math.rad(self:rand(10, 25))) -- livre penché
					end
					w = 0.3
				elseif items == "Classeurs" then
					self:box(
						m,
						"Classeur",
						cf,
						Vector3.new(0.35, 1.3, 1.4),
						x + 0.2,
						y + 0.73,
						0,
						M.SmoothPlastic,
						if self:rand(0, 1) < 0.5 then C.CouvertureRouge else C.Couverture
					)
					w = 0.4
				else
					local hgt = self:rand(0.8, 1.6)
					self:box(
						m,
						"Caisse",
						cf,
						Vector3.new(w, hgt, 1.6),
						x + w / 2,
						y + 0.08 + hgt / 2,
						0,
						M.Wood,
						C.Carton
					)
				end
			end
			x += w + 0.15
		end
	end
	self:modules(m, SHELVES[items] or "RayonCaisses", cf, length, 4)
	return m
end

function Builder:crate(cf: CFrame, size: number)
	local m = self:furniture("Caisse")
	self:box(m, "Caisse", cf, Vector3.new(size, size, size), 0, size / 2, 0, M.WoodPlanks, C.Carton)
	-- Caisse tournée d'un quart de tour ou deux : deux caisses voisines ne se ressemblent pas.
	local turn = math.floor(Builder.hash(cf, 1) * 4) * math.pi / 2
	local fit = Vector3.new(size, size, size)
	self:meshSpot(m, "CaisseBois", cf * CFrame.Angles(0, turn, 0), true, fit)
	return m
end

-- La nourriture à voler : une caisse ouverte pleine de provisions.
function Builder:food(cf: CFrame)
	local m = self:furniture("Nourriture", "Nourriture")
	self:box(m, "Caisse", cf, Vector3.new(3, 1.6, 2.2), 0, 0.8, 0, M.WoodPlanks, C.BoisClair)
	for i = 0, 3 do
		self:box(
			m,
			"Pain",
			cf,
			Vector3.new(0.9, 0.5, 0.6),
			-1 + i * 0.68,
			1.75,
			self:rand(-0.4, 0.4),
			M.Sand,
			Color3.fromRGB(176, 128, 72)
		)
	end
	self:box(m, "Jambon", cf, Vector3.new(1.1, 0.8, 0.8), 0.6, 2, 0.4, M.SmoothPlastic, C.Viande)
	self:box(m, "Conserve", cf, Vector3.new(0.5, 0.6, 0.5), -0.8, 1.9, 0.6, M.Metal, C.Inox)
	-- Une petite lueur pour la repérer de loin.
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 210, 150)
	glow.Range = 7
	glow.Brightness = 0.6
	glow.Parent = m:FindFirstChild("Caisse")
	self:meshSpot(m, "CaisseProvisions", cf, true)
	return m
end

-- Rail de crochets avec des carcasses (on passe dessous, elles ne bloquent pas).
function Builder:meatRail(cf: CFrame, length: number)
	local m = self:furniture("Crochets")
	Builder.keep(self:box(m, "Rail", cf, Vector3.new(length, 0.3, 0.3), 0, 10.6, 0, M.Metal, C.MetalSombre))
	local x = -length / 2 + 1.5
	while x < length / 2 - 1 do
		self:box(m, "Crochet", cf, Vector3.new(0.1, 1.6, 0.1), x, 9.7, 0, M.Metal, C.Metal, { CanCollide = false })
		local slab = self:box(
			m,
			"Carcasse",
			cf,
			Vector3.new(1.4, self:rand(2.6, 3.4), 0.9),
			x,
			7.4,
			0,
			M.SmoothPlastic,
			C.Viande,
			{ CanCollide = false }
		)
		slab.CFrame *= CFrame.Angles(0, math.rad(self:rand(-30, 30)), math.rad(self:rand(-4, 4)))
		self:box(m, "Gras", cf, Vector3.new(1.5, 0.5, 0.95), x, 8.6, 0, M.SmoothPlastic, C.Gras, { CanCollide = false })
		local yaw = (Builder.hash(cf, math.floor(x * 10)) - 0.5) * 1.4
		self:meshSpot(m, "Carcasse", cf * CFrame.new(x, 4.3, 0) * CFrame.Angles(0, yaw, 0), true)
		x += self:rand(2.6, 3.6)
	end
	return m
end

function Builder:sinks(cf: CFrame, count: number)
	for i = 1, count do
		local x = (i - (count + 1) / 2) * 3
		local m = self:furniture("Lavabo")
		self:box(m, "Vasque", cf, Vector3.new(2, 0.7, 1.5), x, 3, -0.2, M.SmoothPlastic, C.Faience)
		self:box(m, "Pied", cf, Vector3.new(0.5, 2.6, 0.5), x, 1.3, 0.2, M.SmoothPlastic, C.Faience)
		self:box(m, "Robinet", cf, Vector3.new(0.15, 0.5, 0.4), x, 3.5, 0.3, M.Metal, C.Rouille)
		self:box(m, "Miroir", cf, Vector3.new(1.8, 2.2, 0.08), x, 5.4, 0.36, M.Glass, C.Miroir, { Reflectance = 0.25 })
		self:meshSpot(m, "Lavabo", cf * CFrame.new(x, 0, 0), true)
	end
end

-- Rangée de cabinets de toilette (cloisons, portes plus ou moins ouvertes).
function Builder:stalls(cf: CFrame, count: number)
	local m = self:furniture("Toilettes")
	local width, depth = 4, 5
	for i = 0, count do
		local x = (i - count / 2) * width
		self:box(m, "Cloison", cf, Vector3.new(0.25, 6.5, depth), x, 3.55, 0, M.SmoothPlastic, C.Faience)
		self:meshSpot(m, "CloisonWC", cf * CFrame.new(x, 0, 0), true)
	end
	for i = 1, count do
		local x = (i - (count + 1) / 2) * width
		self:box(m, "Cuvette", cf, Vector3.new(1.4, 1.4, 1.8), x, 0.7, 1.4, M.SmoothPlastic, C.Faience)
		self:box(m, "Reservoir", cf, Vector3.new(1.6, 1.2, 0.6), x, 2, 2.2, M.SmoothPlastic, C.Faience)
		local open = self:rand(0, 70)
		self:meshSpot(m, "CuvetteWC", cf * CFrame.new(x, 0, 0), true)
		self:box(m, "Porte", cf, Vector3.new(2.9, 5.6, 0.15), x, 3.3, -depth / 2, M.SmoothPlastic, C.Couverture, {
			CFrame = cf
				* CFrame.new(x - 1.45, 3.3, -depth / 2)
				* CFrame.Angles(0, math.rad(open), 0)
				* CFrame.new(1.45, 0, 0),
		})
		local hinge = cf * CFrame.new(x - 1.45, 0.5, -depth / 2) * CFrame.Angles(0, math.rad(open), 0)
		self:meshSpot(m, "PorteWC", hinge * CFrame.new(1.45, 0, 0), true)
	end
	return m
end

function Builder:desk(cf: CFrame)
	local m = self:furniture("Bureau")
	self:box(m, "Plateau", cf, Vector3.new(7, 0.3, 3.4), 0, 3, 0, M.Wood, C.BoisSombre)
	for _, x in { -2.7, 2.7 } do
		self:box(m, "Caisson", cf, Vector3.new(1.4, 2.85, 3.2), x, 1.43, 0, M.Wood, C.Bois)
		for k = 0, 2 do
			self:detail(m, "Tiroir", cf, Vector3.new(1.2, 0.78, 0.05), x, 0.55 + k * 0.9, -1.62, M.Wood, C.BoisSombre)
			self:detail(m, "Poignee", cf, Vector3.new(0.45, 0.07, 0.07), x, 0.7 + k * 0.9, -1.67, M.Metal, BRASS)
		end
	end
	self:detail(m, "Ceinture", cf, Vector3.new(4.0, 0.4, 0.06), 0, 2.65, -1.6, M.Wood, C.Bois)
	for _ = 1, 4 do
		local paper = self:box(
			m,
			"Papier",
			cf,
			Vector3.new(0.9, 0.03, 1.2),
			self:rand(-2, 2),
			3.17,
			self:rand(-0.8, 0.8),
			M.SmoothPlastic,
			C.Papier
		)
		paper.CFrame *= CFrame.Angles(0, math.rad(self:rand(-40, 40)), 0)
	end
	self:box(m, "Sifflet", cf, Vector3.new(0.5, 0.2, 0.25), -1.8, 3.25, 0.6, M.Metal, C.Metal)
	-- Lampe de bureau allumée : la seule lumière du bureau de Moui.
	self:cylinder(m, "SocleDeLampe", cf, 0.1, 0.6, 2.3, 3.2, 0.9, M.Metal, BRASS, DETAIL)
	self:box(m, "PiedDeLampe", cf, Vector3.new(0.3, 1.4, 0.3), 2.3, 3.85, 0.9, M.Metal, C.Fonte)
	self:detail(
		m,
		"Encrier",
		cf,
		Vector3.new(0.3, 0.22, 0.3),
		-2.8,
		3.26,
		1.0,
		M.Glass,
		C.Fonte,
		{ Transparency = 0.2 }
	)
	self:detail(m, "Plume", cf, Vector3.new(0.04, 0.04, 0.6), -2.6, 3.4, 1.0, M.SmoothPlastic, C.Papier).CFrame *= CFrame.Angles(
		math.rad(35),
		math.rad(20),
		0
	)
	local shade = self:cylinder(m, "Abat-jour", cf, 0.6, 1, 2.3, 4.6, 0.9, M.Fabric, Color3.fromRGB(120, 96, 52))
	local light = Instance.new("PointLight")
	light.Color = C.Ampoule
	light.Range = 13
	light.Brightness = 0.9
	light.Shadows = true
	light.Parent = shade
	shade:AddTag("Lueur")
	self:meshSpot(m, "Bureau", cf, true)
	return m
end

function Builder:cabinet(cf: CFrame)
	local m = self:furniture("Classeur")
	self:box(m, "Caisson", cf, Vector3.new(2, 5, 2.2), 0, 2.5, 0, M.Metal, C.CasierBleu)
	for i = 0, 3 do
		self:box(m, "Tiroir", cf, Vector3.new(1.7, 1, 0.06), 0, 0.8 + i * 1.15, -1.12, M.Metal, C.Couverture)
		self:detail(m, "Poignee", cf, Vector3.new(0.6, 0.08, 0.08), 0, 0.95 + i * 1.15, -1.19, M.Metal, C.Metal)
		self:detail(
			m,
			"PorteEtiquette",
			cf,
			Vector3.new(0.5, 0.22, 0.03),
			0,
			0.68 + i * 1.15,
			-1.16,
			M.SmoothPlastic,
			C.Papier
		)
	end
	-- Le tiroir du haut est resté entrouvert, des dossiers dépassent.
	if Builder.hash(cf, 5) < 0.5 then
		self:detail(m, "Dossiers", cf, Vector3.new(1.5, 0.3, 0.6), 0, 4.45, -1.3, M.SmoothPlastic, C.Carton)
	end
	self:meshSpot(m, "ClasseurMetal", cf, true)
	return m
end

-- Tableau des clés des cages (accroché au mur).
function Builder:keyBoard(cf: CFrame)
	local m = self:furniture("TableauDesCles")
	self:box(m, "Planche", cf, Vector3.new(3.2, 2.2, 0.2), 0, 5.4, 0, M.Wood, C.BoisSombre)
	for i = 1, 6 do
		local x = -1.25 + (i - 1) * 0.5
		self:box(m, "Crochet", cf, Vector3.new(0.08, 0.08, 0.3), x, 5.9, -0.2, M.Metal, C.Metal)
		if i ~= 2 and i ~= 5 then
			self:box(m, "Cle", cf, Vector3.new(0.14, 0.6, 0.05), x, 5.55, -0.28, M.Metal, C.Rouille)
		end
	end
	-- Au 5e crochet : la grosse clé en laiton du cadenas de la sortie (objectif, étiquette
	-- « Cle »), avec une étiquette rouge et un léger reflet pour la repérer à la lampe.
	local key = self:furniture("CleDuCadenas", "Cle")
	local x = -1.25 + 4 * 0.5
	local brass = Color3.fromRGB(176, 140, 64)
	local stem = self:box(key, "Tige", cf, Vector3.new(0.12, 0.8, 0.08), x, 5.4, -0.3, M.Metal, brass)
	key.PrimaryPart = stem -- repère de la clé : la tige (ObjectiveService la déplace par là)
	self:box(key, "Anneau", cf, Vector3.new(0.34, 0.3, 0.08), x, 5.9, -0.3, M.Metal, brass)
	self:box(key, "Panneton", cf, Vector3.new(0.24, 0.16, 0.08), x + 0.12, 5.1, -0.3, M.Metal, brass)
	self:box(key, "EtiquetteRouge", cf, Vector3.new(0.3, 0.4, 0.03), x - 0.22, 5.65, -0.32, M.Fabric, C.Sang)
	local glint = Instance.new("PointLight")
	glint.Color = Color3.fromRGB(255, 214, 140)
	glint.Range = 4
	glint.Brightness = 0.5
	glint.Parent = stem
	return m
end

function Builder:cot(cf: CFrame)
	local m = self:furniture("LitDeCamp")
	self:box(m, "Toile", cf, Vector3.new(3, 0.25, 7), 0, 1.6, 0, M.Fabric, C.Toile)
	for _, x in { -1.4, 1.4 } do
		self:box(m, "Barre", cf, Vector3.new(0.15, 0.15, 7.2), x, 1.6, 0, M.Metal, C.MetalSombre)
		for _, z in { -3.2, 3.2 } do
			self:box(m, "Pied", cf, Vector3.new(0.15, 1.6, 0.15), x, 0.8, z, M.Metal, C.MetalSombre)
		end
	end
	self:box(m, "Couverture", cf, Vector3.new(3.1, 0.15, 3.5), 0, 1.8, -1, M.Fabric, C.Sang)
	self:meshSpot(m, "LitDeCamp", cf, true)
	return m
end

function Builder:armchair(cf: CFrame)
	local m = self:furniture("Fauteuil")
	local cloth = C.CouvertureRouge
	self:box(m, "Assise", cf, Vector3.new(3, 1.1, 2.8), 0, 1.05, 0, M.Fabric, cloth)
	for _, x in { -1.3, 1.3 } do
		for _, z in { -1.2, 1.2 } do
			self:box(m, "Pied", cf, Vector3.new(0.24, 0.5, 0.24), x, 0.25, z, M.Wood, C.BoisSombre)
		end
	end
	self:detail(
		m,
		"Coussin",
		cf,
		Vector3.new(2.0, 0.32, 2.2),
		0,
		1.75,
		-0.2,
		M.Fabric,
		cloth:Lerp(Color3.new(0, 0, 0), 0.12)
	)
	self:box(m, "Dossier", cf, Vector3.new(3, 3.2, 0.8), 0, 2.4, 1.1, M.Fabric, cloth)
	for _, x in { -1.3, 1.3 } do
		self:box(m, "Accoudoir", cf, Vector3.new(0.6, 1.2, 2.8), x, 2, 0, M.Fabric, cloth)
		-- Rouleau de l'accoudoir.
		self:part(
			m,
			"Rouleau",
			Vector3.new(2.8, 0.66, 0.66),
			cf * CFrame.new(x, 2.6, 0) * CFrame.Angles(0, math.pi / 2, 0),
			M.Fabric,
			cloth,
			withDetail({ Shape = Enum.PartType.Cylinder })
		)
	end
	-- Capitons du dossier (boutons) et franges usées.
	for row = 0, 1 do
		for col = -1, 1 do
			self:ball(
				m,
				"Capiton",
				cf,
				0.1,
				col * 0.7 + row * 0.35 - 0.175,
				2.6 + row * 0.6,
				0.68,
				M.Fabric,
				cloth:Lerp(Color3.new(0, 0, 0), 0.4)
			)
		end
	end
	self:detail(
		m,
		"Frange",
		cf,
		Vector3.new(3.04, 0.18, 0.04),
		0,
		0.6,
		-1.42,
		M.Fabric,
		cloth:Lerp(Color3.new(0, 0, 0), 0.25)
	)
	self:meshSpot(m, "FauteuilDamas", cf, true)
	return m
end

-- Canapé ancien (dos au mur, devant vers -Z) : ébauche en pavés (collisions) et modèle
-- « Canape » (2,7 m, licence CC-BY : CREDITS.md) quand il est chargé. 7,6 × 2,6 au sol.
function Builder:sofa(cf: CFrame)
	local m = self:furniture("Canape")
	local leather, cloth = C.Cuir, Color3.fromRGB(150, 120, 84)
	self:box(m, "Assise", cf, Vector3.new(7.4, 1.3, 2.4), 0, 0.75, 0, M.Leather, leather)
	self:box(m, "Coussin", cf, Vector3.new(6.2, 0.45, 2.0), 0, 1.6, -0.1, M.Fabric, cloth)
	self:box(m, "Dossier", cf, Vector3.new(7.4, 1.7, 0.6), 0, 2.2, 0.9, M.Leather, leather)
	for _, x in { -3.45, 3.45 } do
		self:box(m, "Accoudoir", cf, Vector3.new(0.7, 1.0, 2.4), x, 1.9, 0, M.Leather, leather)
	end
	for _, x in { -3.4, 3.4 } do
		for _, z in { -1.0, 1.0 } do
			self:box(m, "Pied", cf, Vector3.new(0.25, 0.2, 0.25), x, 0.1, z, M.Wood, C.BoisSombre)
		end
	end
	self:meshSpot(m, "Canape", cf, true)
	return m
end

function Builder:coatRack(cf: CFrame)
	local m = self:furniture("Portemanteau")
	self:box(m, "Pied", cf, Vector3.new(0.25, 6.5, 0.25), 0, 3.25, 0, M.Wood, C.BoisSombre)
	self:box(m, "Base", cf, Vector3.new(1.6, 0.2, 1.6), 0, 0.1, 0, M.Wood, C.BoisSombre)
	-- Pieds en croix, patères recourbées et pommeau.
	self:detail(m, "Base", cf, Vector3.new(0.25, 0.3, 1.9), 0, 0.3, 0, M.Wood, C.BoisSombre)
	self:detail(m, "Base", cf, Vector3.new(1.9, 0.3, 0.25), 0, 0.3, 0, M.Wood, C.BoisSombre)
	self:ball(m, "Pommeau", cf, 0.36, 0, 6.6, 0, M.Wood, C.BoisSombre)
	for k = 0, 3 do
		local a = k * math.pi / 2 + math.pi / 4
		local hook = self:detail(m, "Patere", cf, Vector3.new(0.08, 0.08, 0.6), 0, 0, 0, M.Metal, C.Fonte)
		hook.CFrame = cf
			* CFrame.new(0, 6.15 + self.base, 0)
			* CFrame.Angles(0, a, 0)
			* CFrame.new(0, 0, -0.3)
			* CFrame.Angles(math.rad(-30), 0, 0)
	end
	-- Manteau : épaules, corps, manches et col (comme ceux des patères de l'habillage).
	local coat = cf * CFrame.new(0.15, 0, -0.35)
	local cloth = C.Couverture
	self:part(
		m,
		"Manteau",
		Vector3.new(1.3, 0.5, 0.5),
		coat * CFrame.new(0, 5.9, 0),
		M.Fabric,
		cloth,
		withDetail({ Shape = Enum.PartType.Cylinder })
	)
	self:box(m, "Manteau", coat, Vector3.new(1.25, 1.6, 0.42), 0, 5.0, 0, M.Fabric, cloth)
	self:detail(m, "Manteau", coat, Vector3.new(1.45, 1.4, 0.4), 0, 3.6, 0.02, M.Fabric, cloth)
	for _, x in { -0.62, 0.62 } do
		local sleeve = self:detail(
			m,
			"Manche",
			coat,
			Vector3.new(0.32, 2.2, 0.34),
			x,
			4.7,
			0,
			M.Fabric,
			cloth:Lerp(Color3.new(0, 0, 0), 0.1)
		)
		sleeve.CFrame *= CFrame.Angles(0, 0, math.rad(if x > 0 then -4 else 4))
	end
	self:detail(m, "Col", coat, Vector3.new(0.8, 0.3, 0.46), 0, 6.08, 0, M.Fabric, cloth:Lerp(Color3.new(0, 0, 0), 0.2))
	self:meshSpot(m, "Portemanteau", cf, true)
	return m
end

function Builder:plant(cf: CFrame)
	local m = self:furniture("PlanteMorte")
	self:cylinder(m, "Pot", cf, 1.8, 1.6, 0, 0.9, 0, M.Concrete, C.Rouille)
	self:cylinder(
		m,
		"Rebord",
		cf,
		0.22,
		1.78,
		0,
		1.72,
		0,
		M.Concrete,
		C.Rouille:Lerp(Color3.new(0, 0, 0), 0.15),
		DETAIL
	)
	self:cylinder(m, "Terre", cf, 0.06, 1.45, 0, 1.8, 0, M.Ground, Color3.fromRGB(46, 36, 28), DETAIL)
	-- Feuilles mortes tombées autour du pot.
	for k = 1, 4 do
		local a = Builder.hash(cf, 10 + k) * math.pi * 2
		local leaf = self:detail(
			m,
			"Feuille",
			cf,
			Vector3.new(0.35, 0.03, 0.22),
			math.cos(a) * 1.1,
			0.02,
			math.sin(a) * 1.1,
			M.Fabric,
			C.Plante:Lerp(Color3.fromRGB(110, 80, 40), 0.5)
		)
		leaf.CFrame *= CFrame.Angles(0, a * 3, 0)
	end
	for i = 1, 4 do
		local stem = self:box(m, "Tige", cf, Vector3.new(0.12, 2.4, 0.12), 0, 2.8, 0, M.Wood, C.Plante)
		stem.CFrame *= CFrame.Angles(math.rad(self:rand(-25, 25)), math.rad(i * 90), math.rad(self:rand(-25, 25)))
	end
	self:meshSpot(m, "PlanteMorte", cf * CFrame.Angles(0, Builder.hash(cf, 1) * 6.28, 0), true)
	return m
end

function Builder:puddle(x: number, z: number, w: number, d: number, color: Color3?)
	self:part(
		self:group("Mobilier"),
		"Flaque",
		Vector3.new(w, 0.04, d),
		CFrame.new(x, 0.02, z) * CFrame.Angles(0, math.rad(self:rand(0, 180)), 0),
		M.Glass,
		color or C.Eau,
		{ Transparency = 0.35, Reflectance = 0.2, CanCollide = false, CastShadow = false }
	)
end

function Builder:bucket(cf: CFrame)
	local m = self:furniture("Seau")
	self:box(m, "Seau", cf, Vector3.new(1.2, 1.2, 1.2), 0, 0.6, 0, M.Plastic, Color3.fromRGB(150, 120, 40))
	local mop = self:box(m, "Balai", cf, Vector3.new(0.15, 5, 0.15), 0.2, 2.6, 0, M.Wood, C.BoisClair)
	mop.CFrame *= CFrame.Angles(0, 0, math.rad(14))
	self:meshSpot(m, "SeauBois", cf, true)
	self:meshSpot(m, "Balai", cf * CFrame.new(0.15, 0.12, 0.1) * CFrame.Angles(0, 0, math.rad(12)), true)
	return m
end

-- ------------------------------------------------------------------ infirmerie

-- Lit d'hôpital géant (celui de Moui) : tête contre le mur (+Z local), pied vers le devant.
-- Matelas à 2,6 du sol (Shared/Cinematique y couche Moui) ; ridelle relevée à sa droite
-- (+X local), baissée à sa gauche : c'est par là qu'il descend.
function Builder:hospitalBed(cf: CFrame)
	local m = self:furniture("LitInfirmerie")
	local hw, hl = 2.8, 5.5
	for _, x in { -hw + 0.3, hw - 0.3 } do
		for _, z in { -hl + 0.45, hl - 0.45 } do
			self:box(m, "Pied", cf, Vector3.new(0.28, 1.5, 0.28), x, 1.2, z, M.Metal, C.Metal)
			self:box(m, "Fourche", cf, Vector3.new(0.4, 0.25, 0.4), x, 0.62, z, M.Metal, C.MetalSombre)
			self:box(
				m,
				"Roulette",
				cf,
				Vector3.new(0.22, 0.5, 0.5),
				x,
				0.25,
				z - 0.1,
				M.Plastic,
				C.Fonte,
				{ Shape = Enum.PartType.Cylinder }
			)
		end
		self:box(m, "Longeron", cf, Vector3.new(0.3, 0.35, hl * 2), x, 1.85, 0, M.Metal, C.Metal)
	end
	for _, z in { -hl + 0.45, 0, hl - 0.45 } do
		self:box(m, "Traverse", cf, Vector3.new(hw * 2 - 0.6, 0.25, 0.25), 0, 1.85, z, M.Metal, C.MetalSombre)
	end
	self:box(m, "Sommier", cf, Vector3.new(hw * 2 - 0.2, 0.15, hl * 2 - 0.2), 0, 2, 0, M.DiamondPlate, C.MetalSombre)
	self:box(m, "Matelas", cf, Vector3.new(hw * 2 - 0.4, 0.55, hl * 2 - 0.5), 0, 2.35, 0, M.Fabric, C.Drap)
	-- Taches sur le matelas : sang séché, crasse.
	for _, t in { { 1.2, 1.5, 1.6, 1.1, C.Sang }, { -1.4, -2.4, 1.3, 1.7, C.Rouille }, { 0.4, 3.8, 1, 0.8, C.Sang } } do
		local stain = self:box(m, "Tache", cf, Vector3.new(t[3], 0.02, t[4]), t[1], 2.63, t[2], M.Fabric, t[5])
		stain.CFrame *= CFrame.Angles(0, math.rad(self:rand(0, 180)), 0)
		stain.CanCollide = false
	end
	self:box(m, "Oreiller", cf, Vector3.new(2.6, 0.55, 1.6), 0, 2.88, hl - 1.25, M.Fabric, C.Drap)
	-- Tête de lit haute, pied de lit plus bas, en métal émaillé écaillé.
	for _, x in { -hw + 0.15, hw - 0.15 } do
		self:box(m, "Montant", cf, Vector3.new(0.3, 5.4, 0.3), x, 2.7, hl - 0.15, M.Metal, C.Email)
		self:box(m, "Montant", cf, Vector3.new(0.3, 3.9, 0.3), x, 1.95, -hl + 0.15, M.Metal, C.Email)
	end
	self:box(m, "Tete", cf, Vector3.new(hw * 2 - 0.3, 2.4, 0.16), 0, 3.9, hl - 0.15, M.Metal, C.Email)
	self:box(m, "Barre", cf, Vector3.new(hw * 2, 0.26, 0.26), 0, 5.3, hl - 0.15, M.Metal, C.Email)
	self:box(m, "Pied", cf, Vector3.new(hw * 2 - 0.3, 1.2, 0.16), 0, 3.15, -hl + 0.15, M.Metal, C.Email)
	self:box(m, "Barre", cf, Vector3.new(hw * 2, 0.26, 0.26), 0, 3.85, -hl + 0.15, M.Metal, C.Email)
	for _, e in { { -1.5, 4.6, 0.7, 0.5 }, { 1.9, 3.1, 0.5, 0.8 }, { 0.6, 2.85, 0.9, 0.3 } } do
		self:box(m, "Rouille", cf, Vector3.new(e[3], e[4], 0.03), e[1], e[2], hl - 0.25, M.Metal, C.Rouille)
	end
	-- Fiche du patient accrochée au pied du lit.
	self:box(m, "Planchette", cf, Vector3.new(1, 1.3, 0.06), 0.9, 3.1, -hl - 0.05, M.Wood, C.BoisSombre)
	self:box(m, "Fiche", cf, Vector3.new(0.8, 1, 0.02), 0.9, 3.05, -hl - 0.1, M.SmoothPlastic, C.Papier)
	-- Ridelles : relevée à droite (+X), rabattue à gauche.
	for _, y in { 3.35, 4 } do
		self:box(m, "Ridelle", cf, Vector3.new(0.12, 0.12, 7), hw + 0.05, y, 0.3, M.Metal, C.Metal)
	end
	for _, z in { -3, 0.3, 3.6 } do
		self:box(m, "Ridelle", cf, Vector3.new(0.12, 2.2, 0.12), hw + 0.05, 2.95, z, M.Metal, C.Metal)
	end
	self:box(m, "Ridelle", cf, Vector3.new(0.12, 0.12, 7), -hw - 0.1, 1.55, 0.3, M.Metal, C.Metal)
	self:box(m, "Manivelle", cf, Vector3.new(0.12, 0.12, 0.7), -1.2, 1.4, -hl - 0.35, M.Metal, C.MetalSombre)
	self:meshSpot(m, "LitInfirmerie", cf, true)
	return m
end

-- Bouteilles d'oxygène vertes, sanglées contre le mur (dos au mur, +Z local).
function Builder:oxygen(cf: CFrame, count: number)
	local m = self:furniture("BouteillesOxygene")
	for i = 1, count do
		local x = (i - (count + 1) / 2) * 0.95
		local bottle = cf * CFrame.new(x, 2.2, 0) * CFrame.Angles(0, 0, math.pi / 2)
		self:part(
			m,
			"Bouteille",
			Vector3.new(4, 0.85, 0.85),
			bottle,
			M.Metal,
			C.Oxygene,
			{ Shape = Enum.PartType.Cylinder }
		)
		self:part(
			m,
			"Etiquette",
			Vector3.new(0.7, 0.87, 0.87),
			bottle * CFrame.new(0.6, 0, 0),
			M.SmoothPlastic,
			C.Papier,
			{ Shape = Enum.PartType.Cylinder }
		)
		self:box(
			m,
			"Epaule",
			cf,
			Vector3.new(0.85, 0.85, 0.85),
			x,
			4.2,
			0,
			M.Metal,
			C.Oxygene,
			{ Shape = Enum.PartType.Ball }
		)
		self:box(m, "Robinet", cf, Vector3.new(0.26, 0.6, 0.26), x, 4.8, 0, M.Metal, C.Inox)
		self:box(m, "Manometre", cf, Vector3.new(0.34, 0.34, 0.12), x + 0.2, 4.9, -0.18, M.Metal, C.Inox)
		local yaw = (Builder.hash(cf, i) - 0.5) * 0.9
		self:meshSpot(m, "BouteilleOxygene", cf * CFrame.new(x, 0, 0) * CFrame.Angles(0, yaw, 0), true)
	end
	for _, y in { 1.6, 3.4 } do
		self:box(m, "Sangle", cf, Vector3.new(count * 0.95 + 0.2, 0.18, 0.1), 0, y, 0.38, M.Fabric, C.Cuir)
	end
	return m
end

-- Armoire à pharmacie émaillée, portes vitrées, flacons ; dos au mur (+Z local).
function Builder:medicineCabinet(cf: CFrame)
	local m = self:furniture("Pharmacie")
	self:box(m, "Caisson", cf, Vector3.new(3.2, 6.2, 1.4), 0, 3.4, 0, M.Metal, C.Email)
	self:box(m, "Socle", cf, Vector3.new(3, 0.3, 1.2), 0, 0.15, 0, M.Metal, C.MetalSombre)
	for i, y in { 3.2, 4.4, 5.6 } do
		self:box(m, "Rayon", cf, Vector3.new(2.9, 0.08, 1.1), 0, y, -0.05, M.Metal, C.Metal)
		local x = -1.2
		while x < 1.1 do
			local h = self:rand(0.35, 0.75)
			local w = self:rand(0.22, 0.38)
			local color = if (i + math.floor(x * 3)) % 3 == 0 then Color3.fromRGB(92, 58, 30) else C.Papier
			self:box(
				m,
				"Flacon",
				cf,
				Vector3.new(w, h, w),
				x + w / 2,
				y + 0.04 + h / 2,
				self:rand(-0.3, 0.1),
				M.Glass,
				color
			)
			x += w + self:rand(0.05, 0.25)
		end
	end
	for _, x in { -0.78, 0.78 } do
		self:box(
			m,
			"Vitre",
			cf,
			Vector3.new(1.45, 3.9, 0.05),
			x,
			4.45,
			-0.72,
			M.Glass,
			C.Vitre,
			{ Transparency = 0.55 }
		)
		self:box(m, "Cadre", cf, Vector3.new(1.5, 0.12, 0.1), x, 2.45, -0.73, M.Metal, C.Email)
		self:box(m, "Cadre", cf, Vector3.new(1.5, 0.12, 0.1), x, 6.45, -0.73, M.Metal, C.Email)
		self:box(m, "Tiroir", cf, Vector3.new(1.45, 0.9, 0.06), x, 1.3, -0.72, M.Metal, C.Email)
		self:box(m, "Poignee", cf, Vector3.new(0.5, 0.1, 0.1), x, 1.4, -0.78, M.Metal, C.Inox)
	end
	self:box(m, "Croix", cf, Vector3.new(0.9, 0.28, 0.04), 0, 6.1, -0.73, M.SmoothPlastic, C.CroixRouge)
	self:box(m, "Croix", cf, Vector3.new(0.28, 0.9, 0.04), 0, 6.1, -0.73, M.SmoothPlastic, C.CroixRouge)
	self:meshSpot(m, "Pharmacie", cf, true)
	for _, d in m:GetChildren() do
		if d.Name == "Vitre" then
			Builder.keep(d)
		end
	end
	return m
end

-- Rideau d'hôpital à un rail du plafond, le long de X local (longueur `length`), tiré sur
-- la fraction `drawn` de sa longueur depuis le bout -X. On passe au travers.
function Builder:curtain(cf: CFrame, length: number, drawn: number)
	local m = self:furniture("Rideau")
	local h = self.height
	Builder.keep(
		self:box(
			m,
			"Rail",
			cf,
			Vector3.new(length, 0.12, 0.16),
			0,
			h - 0.5,
			0,
			M.Metal,
			C.Metal,
			{ CanCollide = false }
		)
	)
	local n = math.max(2, math.floor(length * drawn / 0.5))
	for i = 0, n - 1 do
		local x = -length / 2 + 0.3 + i * 0.5
		local panel = self:box(
			m,
			"Pan",
			cf,
			Vector3.new(0.62, 8.4, 0.06),
			x,
			h - 0.6 - 4.2,
			0,
			M.Fabric,
			if i % 4 == 2 then C.Toile else C.Rideau,
			{ CanCollide = false, CastShadow = true }
		)
		panel.CFrame *= CFrame.Angles(0, math.rad(if i % 2 == 0 then 32 else -32), 0)
	end
	-- Pans du modèle (3 studs), de la gauche vers la droite comme l'ébauche.
	local w = n * 0.5 + 0.1
	self:modules(m, "RideauHopital", cf * CFrame.new(-length / 2 + w / 2, h - 9.1, 0), w, 3)
	return m
end

-- Vieux fauteuil roulant (dossier vers +Z local).
function Builder:wheelchair(cf: CFrame)
	local m = self:furniture("FauteuilRoulant")
	self:box(m, "Assise", cf, Vector3.new(1.8, 0.16, 1.7), 0, 1.9, 0, M.Fabric, C.Cuir)
	local back = self:box(m, "Dossier", cf, Vector3.new(1.8, 1.8, 0.12), 0, 2.9, 0.9, M.Fabric, C.Cuir)
	back.CFrame *= CFrame.Angles(math.rad(-8), 0, 0)
	for _, x in { -1, 1 } do
		self:box(m, "Roue", cf, Vector3.new(0.12, 2.6, 2.6), x * 1.08, 1.3, 0.25, M.Metal, C.Fonte, {
			Shape = Enum.PartType.Cylinder,
		})
		self:box(m, "Accoudoir", cf, Vector3.new(0.14, 0.12, 1.4), x * 0.95, 2.75, 0.1, M.Metal, C.Metal)
		self:box(m, "Montant", cf, Vector3.new(0.12, 1.9, 0.12), x * 0.92, 2.1, 0.85, M.Metal, C.Metal)
		self:box(m, "Roulette", cf, Vector3.new(0.12, 0.6, 0.6), x * 0.8, 0.3, -0.85, M.Metal, C.Fonte, {
			Shape = Enum.PartType.Cylinder,
		})
		self:box(m, "Repose-pied", cf, Vector3.new(0.6, 0.08, 0.5), x * 0.45, 0.65, -1.1, M.Metal, C.MetalSombre)
	end
	self:meshSpot(m, "FauteuilRoulant", cf, true)
	return m
end

-- Chaise renversée (désordre dans les couloirs).
function Builder:fallenChair(cf: CFrame)
	local m = self:chair(cf * CFrame.new(0, 0.95, 0) * CFrame.Angles(math.rad(-90), 0, 0) * CFrame.new(0, -0.1, 0))
	m.Name = "ChaiseRenversee"
	return m
end

-- ------------------------------------------------------------------ escaliers et toit

--[[
	Escalier droit. `cf` est posé au sol, au pied de la première contremarche ; l'escalier
	monte vers -Z local : `steps` marches de `rise` de haut sur `depth` de profondeur (la
	dernière affleure le palier de l'étage). Les marches sont pleines (on ne passe pas
	dessous). Une rampe invisible passe par les nez de marche : joueurs et Moui (Humanoid)
	montent sans à-coups. `stone` : marches en béton (escalier de service).
]]
function Builder:staircase(cf: CFrame, width: number, steps: number, depth: number, rise: number, stone: boolean?)
	local m = self:model(self:group("Structure"), "Escalier")
	local mat = if stone then M.Concrete else M.Wood
	local body = if stone then Color3.fromRGB(84, 82, 78) else C.BoisSombre
	local tread = if stone then Color3.fromRGB(104, 102, 96) else C.Bois
	for i = 1, steps do
		local top = i * rise
		local z = -(i - 0.5) * depth
		self:part(m, "Marche", Vector3.new(width, top, depth), cf * CFrame.new(0, top / 2, z), mat, body)
		self:part(
			m,
			"Giron",
			Vector3.new(width, 0.12, depth + 0.12),
			cf * CFrame.new(0, top - 0.04, z + 0.06),
			mat,
			tread
		)
	end
	-- Rampe : de z = +depth (au sol) au nez de la dernière marche (z = -(steps - 1) depth).
	local slope = math.atan(rise / depth)
	local length = steps * math.sqrt(depth * depth + rise * rise)
	self:part(
		m,
		"Rampe",
		Vector3.new(width, 1, length),
		cf
			* CFrame.new(0, steps * rise / 2, depth * (2 - steps) / 2)
			* CFrame.Angles(slope, 0, 0)
			* CFrame.new(0, -0.5, 0),
		M.SmoothPlastic,
		body,
		{ Transparency = 1, CastShadow = false, CanTouch = false }
	)
	return m
end

-- Rampe d'un escalier (même `cf` que Builder:staircase) : balustres sur chaque marche,
-- poteau toutes les 4, main courante. `side` : -1 côté -X local, 1 côté +X.
function Builder:stairRail(cf: CFrame, width: number, steps: number, depth: number, rise: number, side: number)
	local m = self:model(self:group("Structure"), "RampeEscalier")
	local x, h = side * (width / 2 - 0.25), 3.4
	for i = 1, steps do
		local post = i % 4 == 1 or i == steps
		local s = if post then 0.32 else 0.14
		self:part(
			m,
			if post then "Poteau" else "Balustre",
			Vector3.new(s, h, s),
			cf * CFrame.new(x, i * rise + h / 2, -(i - 0.5) * depth),
			M.Wood,
			if post then C.BoisSombre else C.Bois
		)
	end
	local slope = math.atan(rise / depth)
	local length = (steps - 1) * math.sqrt(depth * depth + rise * rise)
	local function rail(name: string, y: number, size: number, extra: number)
		self:part(
			m,
			name,
			Vector3.new(size, size, length + extra),
			cf * CFrame.new(x, (steps + 1) * rise / 2 + y, -steps * depth / 2) * CFrame.Angles(slope, 0, 0),
			M.Wood,
			C.BoisSombre
		)
	end
	rail("MainCourante", h, 0.32, 0.5)
	rail("Lisse", 0.45, 0.2, 0)
	return m
end

-- Garde-corps droit de (x1, z1) à (x2, z2), au bord d'une trémie (vide d'un escalier).
function Builder:railing(x1: number, z1: number, x2: number, z2: number)
	local m = self:model(self:group("Structure"), "GardeCorps")
	local h = 3.4
	local dx, dz = x2 - x1, z2 - z1
	local len = math.sqrt(dx * dx + dz * dz)
	local cf = CFrame.new((x1 + x2) / 2, 0, (z1 + z2) / 2) * CFrame.Angles(0, math.atan2(-dz, dx), 0)
	local n = math.max(2, math.round(len / 0.8))
	for i = 0, n do
		local post = i % 5 == 0 or i == n
		local s = if post then 0.32 else 0.14
		self:box(
			m,
			if post then "Poteau" else "Balustre",
			cf,
			Vector3.new(s, h, s),
			-len / 2 + len * i / n,
			h / 2,
			0,
			M.Wood,
			if post then C.BoisSombre else C.Bois
		)
	end
	self:box(m, "MainCourante", cf, Vector3.new(len + 0.32, 0.3, 0.4), 0, h + 0.15, 0, M.Wood, C.BoisSombre)
	self:box(m, "Lisse", cf, Vector3.new(len, 0.2, 0.25), 0, 0.45, 0, M.Wood, C.BoisSombre)
	self:modules(m, "Rambarde", cf, len, 4)
	local spans = math.max(1, math.round(len / 4))
	for i = 0, spans do
		self:meshSpot(m, "PoteauRampe", cf * CFrame.new(-len / 2 + len * i / spans, 0, 0), true)
	end
	return m
end

--[[
	Toit à deux pans du grenier au-dessus de `rect` { x1, z1, x2, z2 } : faîtage le long de X,
	au milieu, `rise` plus haut que les murs bas (self.height). Pignons en WedgePart aux deux
	bouts, charpente apparente : entraits posés sur les murs, poinçons, chevrons, faîtière.
]]
-- `skin` (facultatif) : épaisseur de la façade ; le toit reçoit alors ses ardoises et des
-- pignons de brique dehors.
function Builder:roof(rect: { number }, rise: number, skin: number?)
	local g = self:model(self:group("Structure"), "Toit")
	local x1, z1, x2, z2 = rect[1], rect[2], rect[3], rect[4]
	local wallTop = self.height
	local h = wallTop - 0.3 -- dessous des pans, un peu sous le haut des murs (pas de jour)
	local run, zr, xm = (z2 - z1) / 2, (z1 + z2) / 2, (x1 + x2) / 2
	local angle = math.atan(rise / run)
	local slant = math.sqrt(run * run + rise * rise)
	local planks = Color3.fromRGB(70, 54, 40)
	for _, side in { -1, 1 } do -- -1 : pan nord (monte vers +Z), 1 : pan sud
		local mid = CFrame.new(xm, h + rise / 2, zr + side * run / 2) * CFrame.Angles(side * angle, 0, 0)
		self:part(
			g,
			"Pan",
			Vector3.new(x2 - x1 + 1.2, 1, slant + 1.4),
			mid * CFrame.new(0, 0.5, 0),
			M.WoodPlanks,
			planks
		)
		if skin then
			self:part(
				self:group("Facade"),
				"Ardoise",
				Vector3.new(x2 - x1 + 2 * skin + 1.6, 0.3, slant + 1.6),
				mid * CFrame.new(0, 1.15, 0),
				M.Slate,
				DEHORS.Ardoise,
				{ MaterialVariant = "Ardoises" }
			)
		end
		local x = x1 + 2
		while x < x2 - 1 do
			self:part(
				g,
				"Chevron",
				Vector3.new(0.45, 0.6, slant),
				CFrame.new(x, h + rise / 2, zr + side * run / 2)
					* CFrame.Angles(side * angle, 0, 0)
					* CFrame.new(0, -0.3, 0),
				M.Wood,
				C.BoisSombre
			)
			x += 4
		end
		-- Pignons : triangles (WedgePart, la pente monte vers +Z local) sur les murs des bouts.
		for _, wx in { x1, x2 } do
			local cf = CFrame.new(wx, wallTop + rise / 2, zr + side * run / 2)
			if side == 1 then
				cf *= CFrame.Angles(0, math.pi, 0)
			end
			self:part(g, "Pignon", Vector3.new(self.thickness, rise, run), cf, M.Plaster, C.Platre, nil, "WedgePart")
			if skin then
				local out = (self.thickness + skin) / 2 * (if wx == x1 then -1 else 1)
				self:part(
					self:group("Facade"),
					"Pignon",
					Vector3.new(skin, rise, run),
					cf + Vector3.new(out, 0, 0),
					M.Brick,
					DEHORS.Brique,
					nil,
					"WedgePart"
				)
			end
		end
	end
	self:part(g, "Faitage", Vector3.new(x2 - x1, 0.8, 0.8), CFrame.new(xm, h + rise - 0.5, zr), M.Wood, C.BoisSombre)
	local x = x1 + 8
	while x < x2 - 2 do
		self:part(g, "Entrait", Vector3.new(0.7, 0.7, z2 - z1), CFrame.new(x, wallTop + 0.35, zr), M.Wood, C.BoisSombre)
		local post = h + rise - 0.9 - (wallTop + 0.7)
		self:part(
			g,
			"Poincon",
			Vector3.new(0.6, post, 0.6),
			CFrame.new(x, wallTop + 0.7 + post / 2, zr),
			M.Wood,
			C.BoisSombre
		)
		x += 8
	end
	return g
end

-- ------------------------------------------------------------------ meubles des étages

-- Tableau noir au mur (dos au mur, +Z local), avec des lignes écrites à la craie.
function Builder:blackboard(cf: CFrame, text: string?)
	local m = self:furniture("TableauNoir")
	local board = self:box(m, "Ardoise", cf, Vector3.new(9, 3.6, 0.15), 0, 5.6, 0, M.Slate, Color3.fromRGB(34, 44, 38))
	for _, y in { 3.7, 7.5 } do
		self:box(m, "Cadre", cf, Vector3.new(9.4, 0.25, 0.3), 0, y, -0.05, M.Wood, C.BoisSombre)
	end
	for _, x in { -4.6, 4.6 } do
		self:box(m, "Cadre", cf, Vector3.new(0.25, 4, 0.3), x, 5.6, -0.05, M.Wood, C.BoisSombre)
	end
	self:box(m, "Auget", cf, Vector3.new(8, 0.15, 0.5), 0, 3.85, -0.3, M.Wood, C.BoisSombre)
	self:box(m, "Craie", cf, Vector3.new(0.4, 0.1, 0.1), 1.5, 3.98, -0.35, M.SmoothPlastic, C.Papier)
	if text then
		local gui = Instance.new("SurfaceGui")
		gui.Name = "Craie"
		gui.Face = Enum.NormalId.Front
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.MaxDistance = Builder.GuiDistance
		gui.PixelsPerStud = 40
		gui.LightInfluence = 1
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(0.92, 0.86)
		label.Position = UDim2.fromScale(0.04, 0.07)
		label.Text = text
		label.TextColor3 = Color3.fromRGB(205, 205, 194)
		label.TextTransparency = 0.2
		label.TextScaled = true
		label.TextWrapped = true
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.FontFace = Font.new("rbxasset://fonts/families/PatrickHand.json")
		label.Parent = gui
		gui.Parent = board
	end
	Builder.keep(board)
	self:meshSpot(m, "CadreTableau", cf, true)
	return m
end

-- Pupitre d'écolier en fonte et son banc (l'élève regarde vers -Z local).
function Builder:schoolDesk(cf: CFrame)
	local m = self:furniture("Pupitre")
	local c = cf * CFrame.Angles(0, math.rad(self:rand(-7, 7)), 0)
	self:box(m, "Abattant", c, Vector3.new(3.2, 0.2, 1.8), 0, 2.75, 0, M.Wood, C.Bois)
	self:box(m, "Casier", c, Vector3.new(3, 0.7, 1.6), 0, 2.3, 0, M.Wood, C.BoisSombre)
	for _, x in { -1.35, 1.35 } do
		self:box(m, "Pied", c, Vector3.new(0.2, 1.95, 1.4), x, 0.98, 0, M.Metal, C.Fonte)
		self:box(m, "Pied", c, Vector3.new(0.2, 1.65, 1), x, 0.83, 2.1, M.Metal, C.Fonte)
		self:box(m, "Barre", c, Vector3.new(0.15, 0.15, 2.2), x, 0.3, 1.05, M.Metal, C.Fonte)
	end
	self:box(m, "Banc", c, Vector3.new(3, 0.2, 1.1), 0, 1.75, 2.1, M.Wood, C.Bois)
	self:box(m, "Dossier", c, Vector3.new(3, 0.8, 0.15), 0, 2.6, 2.7, M.Wood, C.Bois)
	self:box(m, "Encrier", c, Vector3.new(0.25, 0.12, 0.25), 1.1, 2.9, -0.6, M.Glass, C.Fonte)
	if self:rand(0, 1) < 0.4 then
		local book = self:box(
			m,
			"Cahier",
			c,
			Vector3.new(0.9, 0.06, 1.2),
			self:rand(-0.8, 0.4),
			2.88,
			0,
			M.SmoothPlastic,
			C.Papier
		)
		book.CFrame *= CFrame.Angles(0, math.rad(self:rand(-30, 30)), 0)
		book.CFrame += Vector3.new(0, 0.09, 0)
		Builder.keep(book)
	end
	self:meshSpot(m, "Pupitre", c, true)
	return m
end

-- Rangée de douches contre le mur (`cf` posé contre le mur, dos au mur) : cloisons
-- carrelées, pommeaux, robinets et bondes.
function Builder:showers(cf: CFrame, count: number)
	local m = self:furniture("Douches")
	local width, depth = 4, 3.5
	for i = 0, count do
		local x = (i - count / 2) * width
		self:box(m, "Cloison", cf, Vector3.new(0.25, 7, depth), x, 3.6, -depth / 2, M.SmoothPlastic, C.Faience)
		self:meshSpot(m, "CloisonDouche", cf * CFrame.new(x, 0, 0), true)
	end
	for i = 1, count do
		local x = (i - (count + 1) / 2) * width
		self:box(m, "Tuyau", cf, Vector3.new(0.15, 5, 0.15), x, 5.2, -0.15, M.Metal, C.Rouille)
		self:box(m, "Bras", cf, Vector3.new(0.12, 0.12, 0.8), x, 7.6, -0.5, M.Metal, C.Rouille)
		self:box(m, "Pommeau", cf, Vector3.new(0.6, 0.15, 0.6), x, 7.5, -0.9, M.Metal, C.Inox)
		self:box(m, "Robinet", cf, Vector3.new(0.4, 0.4, 0.2), x + 0.6, 4, -0.15, M.Metal, C.Inox)
		self:meshSpot(m, "Douche", cf * CFrame.new(x, 0, 0), true)
		self:box(
			m,
			"Bonde",
			cf,
			Vector3.new(0.5, 0.03, 0.5),
			x,
			0.02,
			-depth / 2,
			M.Metal,
			C.Fonte,
			{ CanCollide = false }
		)
	end
	return m
end

-- Autel de la chapelle (devant vers -Z local, croix au mur derrière) et ses cierges allumés.
function Builder:altar(cf: CFrame)
	local m = self:furniture("Autel")
	self:box(m, "Estrade", cf, Vector3.new(10, 0.5, 6), 0, 0.25, 0.5, M.Slate, Color3.fromRGB(70, 68, 64))
	self:box(m, "Table", cf, Vector3.new(7, 3.2, 2.6), 0, 2.1, 1, M.Marble, Color3.fromRGB(150, 144, 130))
	self:box(m, "Nappe", cf, Vector3.new(7.3, 0.08, 2.9), 0, 3.74, 1, M.Fabric, C.Drap)
	self:box(m, "Parement", cf, Vector3.new(3, 2.4, 0.05), 0, 2.4, -0.33, M.Fabric, C.CouvertureRouge)
	self:box(m, "Croix", cf, Vector3.new(0.4, 4, 0.3), 0, 7.2, 2.7, M.Wood, C.BoisSombre)
	self:box(m, "Croix", cf, Vector3.new(2.4, 0.4, 0.3), 0, 8.2, 2.7, M.Wood, C.BoisSombre)
	local center: Part? = nil
	for _, x in { -2.8, -1.6, 1.6, 2.8 } do
		local h = if math.abs(x) > 2 then 1.4 else 1
		self:box(m, "Bougeoir", cf, Vector3.new(0.35, 0.15, 0.35), x, 3.85, 1.3, M.Metal, Color3.fromRGB(150, 120, 60))
		self:box(m, "Cierge", cf, Vector3.new(0.22, h, 0.22), x, 3.92 + h / 2, 1.3, M.SmoothPlastic, C.Papier)
		local flame = self:box(
			m,
			"Flamme",
			cf,
			Vector3.new(0.12, 0.25, 0.12),
			x,
			4.06 + h,
			1.3,
			M.Neon,
			Color3.fromRGB(255, 180, 90),
			{ CanCollide = false, CastShadow = false }
		)
		center = center or flame
	end
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 170, 90)
	light.Range = 15
	light.Brightness = 0.8
	light.Shadows = true
	light.Parent = center
	if center then
		center:AddTag("Lueur")
	end
	for _, d in m:GetChildren() do
		if d.Name == "Flamme" then
			Builder.keep(d)
		end
	end
	self:meshSpot(m, "Autel", cf, true)
	return m
end

-- Corde à linge entre deux poteaux (le long de X local) ; les draps pendent (on passe au
-- travers, Moui aussi).
function Builder:clothesline(cf: CFrame, length: number)
	local m = self:furniture("CordeALinge")
	for _, x in { -length / 2, length / 2 } do
		self:box(m, "Poteau", cf, Vector3.new(0.3, 7.4, 0.3), x, 3.7, 0, M.Wood, C.BoisSombre)
		self:box(m, "Pied", cf, Vector3.new(1.4, 0.2, 1.4), x, 0.1, 0, M.Wood, C.BoisSombre)
		self:meshSpot(m, "PoteauLinge", cf * CFrame.new(x, 0, 0), true)
	end
	Builder.keep(
		self:box(m, "Corde", cf, Vector3.new(length, 0.06, 0.06), 0, 7.1, 0, M.Fabric, C.Toile, { CanCollide = false })
	)
	local x = -length / 2 + 1.2
	while x < length / 2 - 3.2 do
		local w, h = self:rand(2.2, 3), self:rand(3.6, 4.6)
		local sheet = self:box(
			m,
			"Drap",
			cf,
			Vector3.new(w, h, 0.05),
			x + w / 2,
			7.05 - h / 2,
			0,
			M.Fabric,
			if self:rand(0, 1) < 0.25 then C.Toile else C.Drap,
			{ CanCollide = false }
		)
		sheet.CFrame *= CFrame.Angles(math.rad(self:rand(-6, 6)), 0, 0)
		self:meshSpot(
			m,
			"DrapPendu",
			sheet.CFrame * CFrame.new(0, h / 2, 0) - Vector3.new(0, self.base, 0),
			true,
			Vector3.new(w, h, 0)
		)
		x += w + self:rand(0.4, 1)
	end
	return m
end

-- Horloge comtoise (dos au mur), arrêtée. `mesh` : remplacée par le modèle « Comtoise », dont
-- la porte pleine cache le balancier (pas pour celle que FrissonController fait sonner).
function Builder:clock(cf: CFrame, mesh: boolean?)
	local m = self:furniture("Horloge")
	m:AddTag("Comtoise") -- (celle de la galerie sonne treize coups : FrissonService)
	local brass = Color3.fromRGB(150, 120, 60)
	self:box(m, "Caisse", cf, Vector3.new(2, 6.6, 1.3), 0, 3.3, 0, M.Wood, C.BoisSombre)
	self:box(m, "Tete", cf, Vector3.new(2.4, 1.8, 1.5), 0, 7.5, 0, M.Wood, C.BoisSombre)
	-- Socle, moulures, fronton et pommeaux.
	self:detail(m, "Socle", cf, Vector3.new(2.3, 0.5, 1.45), 0, 0.25, -0.05, M.Wood, C.BoisSombre)
	self:detail(m, "Moulure", cf, Vector3.new(2.25, 0.16, 1.42), 0, 6.55, -0.04, M.Wood, C.Bois)
	self:detail(m, "Moulure", cf, Vector3.new(2.6, 0.16, 1.62), 0, 8.45, 0, M.Wood, C.Bois)
	self:detail(m, "Fronton", cf, Vector3.new(1.6, 0.4, 0.2), 0, 8.73, -0.6, M.Wood, C.BoisSombre)
	for _, x in { -1.1, 1.1 } do
		self:ball(m, "Pommeau", cf, 0.26, x, 8.66, -0.6, M.Metal, BRASS)
	end
	self:ball(m, "Pommeau", cf, 0.3, 0, 9.05, -0.6, M.Metal, BRASS)
	-- Cadran peint (tools/gen_decals.py : Cadran) dans son entourage en laiton.
	self:detail(m, "Entourage", cf, Vector3.new(1.56, 1.56, 0.04), 0, 7.5, -0.755, M.Metal, BRASS)
	local dial = self:box(m, "Cadran", cf, Vector3.new(1.4, 1.4, 0.06), 0, 7.5, -0.76, M.SmoothPlastic, C.Papier)
	Builder.decal(dial, "Cadran", Enum.NormalId.Front)
	-- Balancier arrêté et poids, sur fond sombre, derrière une porte vitrée.
	self:detail(m, "Fond", cf, Vector3.new(1.3, 3.3, 0.02), 0, 3.85, -0.66, M.Wood, Color3.fromRGB(26, 18, 14))
	self:detail(m, "Tige", cf, Vector3.new(0.05, 2.1, 0.03), 0.06, 4.35, -0.69, M.Metal, BRASS)
	for _, x in { -0.4, 0.4 } do
		self:cylinder(m, "Poids", cf, 0.8, 0.22, x, 4.6 + x, -0.72, M.Metal, BRASS, DETAIL)
		self:detail(m, "Chaine", cf, Vector3.new(0.03, 1.4, 0.03), x, 5.7 + x / 2, -0.72, M.Metal, C.Fonte)
	end
	for _, y in { 2.15, 5.55 } do
		self:detail(m, "PorteVitree", cf, Vector3.new(1.5, 0.14, 0.1), 0, y, -0.8, M.Wood, C.Bois)
	end
	for _, x in { -0.7, 0.7 } do
		self:detail(m, "PorteVitree", cf, Vector3.new(0.14, 3.4, 0.1), x, 3.85, -0.8, M.Wood, C.Bois)
	end
	local hand = self:box(m, "Aiguille", cf, Vector3.new(0.08, 0.55, 0.03), 0.12, 7.68, -0.8, M.Metal, C.Fonte)
	hand.CFrame *= CFrame.Angles(0, 0, math.rad(-40))
	self:box(m, "Aiguille", cf, Vector3.new(0.08, 0.4, 0.03), 0, 7.3, -0.8, M.Metal, C.Fonte)
	self:box(m, "Vitre", cf, Vector3.new(1.3, 3.3, 0.04), 0, 3.85, -0.8, M.Glass, C.Vitre, { Transparency = 0.6 })
	local bob = self:cylinder(m, "Balancier", cf, 0.05, 0.5, 0.06, 3.1, -0.71, M.Metal, brass, DETAIL)
	bob.CFrame = cf * CFrame.new(0.06, 3.1 + self.base, -0.71) * CFrame.Angles(0, math.pi / 2, 0)
	if mesh then
		self:meshSpot(m, "Comtoise", cf, true)
	end
	-- Le cadran, les aiguilles, le balancier et les poids bougent ou se règlent au jeu : la caisse
	-- du modèle est ouverte devant eux (celle du parloir, `mesh`, est d'une seule pièce).
	if not mesh then
		for _, p in m:GetChildren() do
			if table.find({ "Cadran", "Aiguille", "Tige", "Balancier", "Poids", "Chaine", "Vitre" }, p.Name) then
				Builder.keep(p)
			end
		end
		self:meshSpot(m, "ComtoiseGalerie", cf, true)
	end
	return m
end

-- Portrait encadré au mur (dos au mur).
function Builder:portrait(cf: CFrame, height: number?)
	local m = self:furniture("Portrait")
	local y = height or 6
	local c = cf * CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.rad(self:rand(-4, 4)))
	local gilt = Color3.fromRGB(110, 84, 40)
	self:box(m, "Cadre", c, Vector3.new(2.6, 3.3, 0.2), 0, 0, 0, M.Wood, gilt)
	-- Moulure du cadre (baguettes en relief) et un des 4 portraits peints (tools/gen_tableaux.py).
	for _, side in { -1, 1 } do
		self:box(m, "Moulure", c, Vector3.new(2.6, 0.14, 0.1), 0, side * 1.58, -0.14, M.Metal, gilt)
		self:box(m, "Moulure", c, Vector3.new(0.14, 3.02, 0.1), side * 1.23, 0, -0.14, M.Metal, gilt)
	end
	local canvas =
		self:box(m, "Toile", c, Vector3.new(2.1, 2.8, 0.06), 0, 0, -0.12, M.SmoothPlastic, Color3.fromRGB(42, 34, 28))
	local pick = math.min(math.floor(self:rand(0, 1) * 4) + 1, 4)
	Builder.decal(canvas, `Portrait{pick}`, Enum.NormalId.Front)
	Builder.keep(canvas)
	self:meshSpot(m, "CadrePortrait", c * CFrame.new(0, -1.8, 0), true)
	return m
end

-- Buste de marbre sur son socle (dos au mur, regard vers -Z) : modèle « Buste », ou une
-- ébauche en boules. Socle de 1,5 × 1,5, haut de 3,5.
function Builder:bust(cf: CFrame)
	local m = self:furniture("Buste")
	local stone, dark = Color3.fromRGB(150, 144, 132), Color3.fromRGB(112, 106, 96)
	for _, s in { { 1.5, 0.4, 0.2 }, { 1.2, 2.7, 1.75 }, { 1.36, 0.14, 0.47 }, { 1.36, 0.14, 3.03 }, { 1.5, 0.4, 3.3 } } do
		local color = if s[1] == 1.2 then stone else dark
		self:box(m, "Socle", cf, Vector3.new(s[1], s[2], s[1]), 0, s[3], 0, M.Marble, color)
			:SetAttribute("Garder", true)
	end
	self:cylinder(m, "Pied", cf, 0.3, 0.7, 0, 3.65, 0, M.Marble, stone)
	self:ball(m, "Epaules", cf, 1.0, 0, 4.15, 0, M.Marble, stone)
	self:ball(m, "Tete", cf, 0.8, 0, 4.95, 0, M.Marble, stone)
	self:meshSpot(m, "Buste", cf * CFrame.new(0, 3.5, 0), true)
	return m
end

-- Grand lit en bois (chambre du surveillant), tête au mur (+Z local) : cachette (dessous).
function Builder:bigBed(cf: CFrame)
	local m = self:furniture("GrandLit", "Cachette")
	m:SetAttribute("Type", "Lit")
	local hw, hl = 2.6, 3.8
	for _, x in { -hw + 0.2, hw - 0.2 } do
		for _, z in { -hl + 0.2, hl - 0.2 } do
			self:box(m, "Pied", cf, Vector3.new(0.35, 1.5, 0.35), x, 0.75, z, M.Wood, C.BoisSombre)
		end
		self:box(m, "Longeron", cf, Vector3.new(0.3, 0.5, hl * 2), x, 1.5, 0, M.Wood, C.BoisSombre)
	end
	self:box(m, "Sommier", cf, Vector3.new(hw * 2 - 0.4, 0.15, hl * 2 - 0.4), 0, 1.55, 0, M.Wood, C.Bois)
	self:box(m, "Matelas", cf, Vector3.new(hw * 2 - 0.4, 0.6, hl * 2 - 0.5), 0, 1.93, -0.05, M.Fabric, C.Drap)
	for _, x in { -1.2, 1.2 } do
		self:box(m, "Oreiller", cf, Vector3.new(1.9, 0.4, 1.1), x, 2.4, hl - 0.9, M.Fabric, C.Drap)
	end
	local cover =
		self:box(m, "Couverture", cf, Vector3.new(hw * 2, 0.14, 4.6), 0, 2.28, -1.2, M.Fabric, C.CouvertureRouge)
	cover.CFrame *= CFrame.Angles(0, math.rad(self:rand(-5, 5)), 0)
	self:box(m, "Tete", cf, Vector3.new(hw * 2, 4.4, 0.25), 0, 2.2, hl - 0.1, M.Wood, C.BoisSombre)
	self:box(m, "PiedDeLit", cf, Vector3.new(hw * 2, 2.4, 0.25), 0, 1.2, -hl + 0.1, M.Wood, C.BoisSombre)
	-- Le modèle (7,2 de long) garde sa tête au mur ; son pied reste derrière la vue du joueur
	-- caché dessous (HideService). Surélevé sur quatre cales : on voit qu'on peut s'y glisser,
	-- et son matelas arrive à la hauteur de celui de l'ébauche.
	for _, x in { -2.35, 2.35 } do
		for _, z in { -3.2, 3.5 } do
			local block = self:detail(m, "Cale", cf, Vector3.new(0.5, 0.66, 0.5), x, 0.33, z, M.Wood, C.BoisSombre)
			block:SetAttribute("Garder", true)
		end
	end
	self:meshSpot(m, "GrandLit", cf * CFrame.new(0, 0.65, 0.15), true)
	return m
end

-- Malle en bois cerclée de fer (devant vers -Z local) ; dessus à 2,15 du sol.
function Builder:trunk(cf: CFrame)
	local m = self:furniture("Malle")
	self:box(m, "Caisse", cf, Vector3.new(3.6, 1.8, 2.2), 0, 0.9, 0, M.WoodPlanks, C.Bois)
	self:box(m, "Couvercle", cf, Vector3.new(3.7, 0.35, 2.3), 0, 1.98, 0, M.WoodPlanks, C.BoisSombre)
	for _, x in { -1.2, 1.2 } do
		self:box(m, "Cerclage", cf, Vector3.new(0.2, 2.2, 2.36), x, 1.08, 0, M.Metal, C.Rouille)
	end
	self:box(m, "Serrure", cf, Vector3.new(0.4, 0.5, 0.1), 0, 1.7, -1.18, M.Metal, C.Rouille)
	for _, x in { -1, 1 } do
		self:detail(m, "Poignee", cf, Vector3.new(0.08, 0.16, 0.7), x * 1.85, 1.3, 0, M.Leather, C.Cuir)
		for _, z in { -1, 1 } do
			self:detail(m, "Coin", cf, Vector3.new(0.3, 2.2, 0.3), x * 1.72, 1.08, z * 1.07, M.Metal, C.Rouille)
		end
	end
	for k = -3, 3 do
		self:ball(m, "Rivet", cf, 0.07, k * 0.45, 1.98, -1.17, M.Metal, C.Fonte)
	end
	self:meshSpot(m, "Malle", cf, true)
	return m
end

-- Meuble oublié sous un drap poussiéreux (forme de w × h × d).
function Builder:shroud(cf: CFrame, w: number, h: number, d: number)
	local m = self:furniture("MeubleCouvert")
	self:box(m, "Meuble", cf, Vector3.new(w - 0.3, h - 0.2, d - 0.3), 0, (h - 0.2) / 2, 0, M.Wood, C.BoisSombre)
	self:box(m, "Drap", cf, Vector3.new(w, 0.12, d), 0, h - 0.06, 0, M.Fabric, C.Drap)
	for _, side in { -1, 1 } do
		local pan =
			self:box(m, "Pan", cf, Vector3.new(0.08, h - 0.4, d), side * w / 2, h / 2 + 0.1, 0, M.Fabric, C.Drap)
		pan.CFrame *= CFrame.Angles(0, 0, math.rad(side * 3))
		self:box(m, "Pan", cf, Vector3.new(w, h - 0.6, 0.08), 0, h / 2 + 0.2, side * d / 2, M.Fabric, C.Drap)
	end
	-- Le drap du modèle le plus proche de cette forme, ajusté à la taille du meuble.
	local key = if h > w then "DrapHaut" elseif w >= 5 then "DrapTable" else "DrapFauteuil"
	self:meshSpot(m, key, cf, true, Vector3.new(w + 0.4, h, d + 0.4))
	return m
end

-- Vieux fût percé où couvent des braises (chaufferie) : une lueur rouge au ras du sol.
function Builder:brazier(cf: CFrame)
	local m = self:object("PoeleFonte", cf, Vector3.new(2.7, 4, 2.7), C.Rouille, true)
	local embers = self:cylinder(
		m,
		"Braises",
		cf,
		0.2,
		2.2,
		0,
		3.6,
		0,
		M.Neon,
		Color3.fromRGB(190, 62, 18),
		{ CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	Builder.keep(embers)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 110, 45)
	light.Range = 12
	light.Brightness = 0.9
	light.Shadows = false -- le bord du fût la cacherait
	light.Parent = embers
	embers:AddTag("Lueur")
	return m
end

-- Grand bac de lavage en zinc sur tréteaux, eau grise et planche à laver.
function Builder:washtub(cf: CFrame)
	local m = self:furniture("Lavoir")
	for _, x in { -1.4, 1.4 } do
		self:box(m, "Treteau", cf, Vector3.new(0.3, 2, 2), x, 1, 0, M.Wood, C.BoisSombre)
	end
	self:box(m, "Fond", cf, Vector3.new(4, 0.2, 2.6), 0, 2.1, 0, M.Metal, C.Inox)
	for _, z in { -1.25, 1.25 } do
		self:box(m, "Bord", cf, Vector3.new(4, 1.2, 0.1), 0, 2.7, z, M.Metal, C.Inox)
	end
	for _, x in { -1.95, 1.95 } do
		self:box(m, "Bord", cf, Vector3.new(0.1, 1.2, 2.6), x, 2.7, 0, M.Metal, C.Inox)
	end
	self:box(
		m,
		"Eau",
		cf,
		Vector3.new(3.8, 0.05, 2.4),
		0,
		2.9,
		0,
		M.Glass,
		C.Eau,
		{ Transparency = 0.3, CanCollide = false }
	)
	local board = self:box(m, "PlancheALaver", cf, Vector3.new(1.4, 2.2, 0.15), 1, 3.3, 0.7, M.Wood, C.BoisClair)
	board.CFrame *= CFrame.Angles(math.rad(-20), 0, 0)
	self:meshSpot(m, "Lavoir", cf, true)
	return m
end

-- Tapis posé au sol (on marche dessus).
function Builder:rug(x: number, z: number, w: number, d: number, color: Color3?)
	local g = self:group("Mobilier")
	local base = color or C.CouvertureRouge
	self:part(
		g,
		"Tapis",
		Vector3.new(w, 0.05, d),
		CFrame.new(x, 0.025, z),
		M.Fabric,
		base,
		{ CanCollide = false, CastShadow = false }
	)
	-- Liseré doré, médaillon au milieu, franges sur les petits côtés.
	local cf = CFrame.new(x, 0, z)
	local gold = Color3.fromRGB(150, 116, 60)
	local m = math.min(w, d)
	local inset = math.clamp(m * 0.08, 0.35, 0.7)
	local band = 0.16
	for _, s in { -1, 1 } do
		self:detail(
			g,
			"Bordure",
			cf,
			Vector3.new(w - 2 * inset, 0.012, band),
			0,
			0.056,
			s * (d / 2 - inset),
			M.Fabric,
			gold
		)
		self:detail(
			g,
			"Bordure",
			cf,
			Vector3.new(band, 0.012, d - 2 * inset),
			s * (w / 2 - inset),
			0.056,
			0,
			M.Fabric,
			gold
		)
	end
	local motif = m * 0.28
	self:detail(
		g,
		"Motif",
		cf * CFrame.Angles(0, math.pi / 4, 0),
		Vector3.new(motif, 0.012, motif),
		0,
		0.056,
		0,
		M.Fabric,
		gold:Lerp(base, 0.45)
	)
	local fringe = Color3.fromRGB(176, 160, 128)
	for _, s in { -1, 1 } do
		if w >= d then
			self:detail(g, "Frange", cf, Vector3.new(0.2, 0.02, d - 0.1), s * (w / 2 + 0.1), 0.01, 0, M.Fabric, fringe)
		else
			self:detail(g, "Frange", cf, Vector3.new(w - 0.1, 0.02, 0.2), 0, 0.01, s * (d / 2 + 0.1), M.Fabric, fringe)
		end
	end
end

-- Place possible de la clé du cadenas (étiquette PlaceCle) : `cf` au sol, la clé couchée à
-- `y` du sol. ObjectiveService y pose la clé au hasard à chaque partie.
function Builder:keySpot(cf: CFrame, y: number)
	local p = self:part(
		self:group("Reperes"),
		"PlaceCle",
		Vector3.new(0.4, 0.4, 0.4),
		cf * CFrame.new(0, y + 0.05, 0) * CFrame.Angles(math.rad(90), 0, 0),
		M.SmoothPlastic,
		Color3.fromRGB(255, 200, 0),
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	p:AddTag("PlaceCle")
	return p
end

-- Place possible de piles pour la lampe torche (étiquette PlacePile) : au sol en (x, z), à
-- l'étage en cours. PileService y pose des piles au hasard à chaque partie.
function Builder:pileSpot(x: number, z: number)
	local p = self:part(
		self:group("Reperes"),
		"PlacePile",
		Vector3.new(0.4, 0.1, 0.4),
		CFrame.new(x, 0.05, z),
		M.SmoothPlastic,
		Color3.fromRGB(60, 200, 90),
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	p:AddTag("PlacePile")
	return p
end

-- Place possible d'une provision (étiquette PlaceProvision) : au sol en (x, z), à l'étage en
-- cours. ObjectiveService y pose au hasard les provisions qui s'ajoutent au sac de la
-- chambre froide.
function Builder:provisionSpot(x: number, z: number)
	local p = self:part(
		self:group("Reperes"),
		"PlaceProvision",
		Vector3.new(0.4, 0.1, 0.4),
		CFrame.new(x, 0.05, z),
		M.SmoothPlastic,
		Color3.fromRGB(220, 160, 60),
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	p:AddTag("PlaceProvision")
	return p
end

-- Place possible d'une épingle à cheveux (étiquette PlaceEpingle, PrisonService) : au sol en
-- (x, z), à l'étage en cours.
function Builder:pinSpot(x: number, z: number)
	local p = self:part(
		self:group("Reperes"),
		"PlaceEpingle",
		Vector3.new(0.4, 0.1, 0.4),
		CFrame.new(x, 0.05, z),
		M.SmoothPlastic,
		Color3.fromRGB(200, 90, 110),
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	p:AddTag("PlaceEpingle")
	return p
end

-- Place possible d'un chiffre du coffre (étiquette PlaceChiffre, CoffreService), tracé à la
-- craie sur un mur ; `cf` = au pied du mur, devant vers -Z.
function Builder:chalkSpot(cf: CFrame)
	local p = self:part(
		self:group("Reperes"),
		"PlaceChiffre",
		Vector3.new(2, 1.2, 0.05),
		cf * CFrame.new(0, 5.3, -0.06),
		M.SmoothPlastic,
		Color3.fromRGB(226, 226, 216),
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	p:AddTag("PlaceChiffre")
	return p
end

-- Coffre-fort du directeur (étiquette Coffre, CoffreService) : caisson d'acier creux, tablette, et
-- une porte dont les pièces portent l'attribut « Battant » (elles tournent autour de la charnière,
-- attribut « Charniere » du modèle).
function Builder:safe(cf: CFrame)
	local m = self:furniture("CoffreFort", "Coffre")
	local W, H, D, T = 2.8, 3.5, 2.2, 0.28
	local steel, dark = Color3.fromRGB(58, 66, 62), Color3.fromRGB(30, 33, 32)
	self:box(m, "Socle", cf, Vector3.new(W + 0.2, 0.35, D + 0.1), 0, 0.175, 0, M.Wood, C.BoisSombre)
	local y0 = 0.35
	self:box(m, "Dos", cf, Vector3.new(W, H, T), 0, y0 + H / 2, D / 2 - T / 2, M.Metal, steel)
	for _, s in { -1, 1 } do
		self:box(m, "Flanc", cf, Vector3.new(T, H, D - T), s * (W - T) / 2, y0 + H / 2, -T / 2, M.Metal, steel)
	end
	self:box(m, "Fond", cf, Vector3.new(W - 2 * T, T, D - T), 0, y0 + T / 2, -T / 2, M.Metal, steel)
	self:box(m, "Dessus", cf, Vector3.new(W - 2 * T, T, D - T), 0, y0 + H - T / 2, -T / 2, M.Metal, steel)
	self:detail(m, "Tablette", cf, Vector3.new(W - 2 * T, 0.1, D - 0.7), 0, y0 + 1.5, 0.05, M.Wood, C.BoisSombre)
	self:detail(m, "Frise", cf, Vector3.new(W + 0.06, 0.12, D + 0.04), 0, y0 + H - 0.06, 0, M.Metal, C.Laiton)
	-- La porte, encastrée dans l'ouverture ; charnière à gauche quand on la regarde.
	local z, y = -D / 2 + 0.02, y0 + H / 2
	local leaf = { self:box(m, "PorteCoffre", cf, Vector3.new(W - 2 * T, H - 2 * T, 0.3), 0, y, z, M.Metal, dark) }
	local function onDoor(name: string, size: Vector3, x: number, dy: number, dz: number, material, color)
		table.insert(leaf, self:detail(m, name, cf, size, x, y + dy, z - 0.15 - dz, material, color))
	end
	local w, h = W - 2 * T, H - 2 * T
	for _, s in { -1, 1 } do
		onDoor("Filet", Vector3.new(w - 0.3, 0.05, 0.03), 0, s * (h / 2 - 0.17), 0.01, M.Metal, C.Laiton)
		onDoor("Filet", Vector3.new(0.05, h - 0.3, 0.03), s * (w / 2 - 0.17), 0, 0.01, M.Metal, C.Laiton)
		onDoor("Paumelle", Vector3.new(0.14, 0.5, 0.12), w / 2 + 0.06, s * h * 0.3, 0.02, M.Metal, C.Fonte)
	end
	onDoor("Plaque", Vector3.new(1, 0.26, 0.04), 0, h / 2 - 0.5, 0.02, M.Metal, C.Laiton)
	onDoor("Cadran", Vector3.new(0.9, 0.9, 0.05), 0, 0.12, 0.02, M.Metal, C.Fonte)
	-- Molette et volant : disques tournés vers la pièce.
	local function disc(name: string, dy: number, depth: number, diameter: number, dz: number, color: Color3)
		local p = self:part(
			m,
			name,
			Vector3.new(depth, diameter, diameter),
			cf * CFrame.new(0, y + dy, z - 0.15 - dz) * CFrame.Angles(0, math.rad(90), 0),
			M.Metal,
			color,
			{ Shape = Enum.PartType.Cylinder, CanCollide = false, CanQuery = false, CanTouch = false }
		)
		table.insert(leaf, p)
	end
	disc("Molette", 0.12, 0.16, 0.66, 0.12, C.Laiton)
	disc("Bouton", 0.12, 0.2, 0.26, 0.26, C.Fonte)
	disc("Moyeu", -0.72, 0.22, 0.2, 0.12, C.Laiton)
	for i = 0, 1 do
		local bar =
			self:detail(m, "Volant", cf, Vector3.new(0.95, 0.09, 0.09), 0, y - 0.72, z - 0.34, M.Metal, C.Laiton)
		bar.CFrame *= CFrame.Angles(0, 0, math.rad(45 + 90 * i))
		table.insert(leaf, bar)
	end
	for _, part in leaf do
		part:SetAttribute("Battant", true)
	end
	m:SetAttribute("Charniere", cf * CFrame.new(w / 2, y, z - 0.15))
	return m
end

-- Place de bouts de verre (étiquette PlaceVerre, VerreService) : une bande d'éclats de mur à
-- mur, en travers d'un couloir, centrée en (x, z) ; `length` studs le long de X (axis = « X »)
-- ou de Z, `depth` studs dans le sens du couloir. Repère invisible au sol, de la taille de la
-- bande (VerreService y pose le verre au début de chaque partie).
function Builder:glassSpot(x: number, z: number, axis: string, length: number, depth: number)
	local size = if axis == "X" then Vector3.new(length, 0.1, depth) else Vector3.new(depth, 0.1, length)
	local p = self:part(
		self:group("Reperes"),
		"PlaceVerre",
		size,
		CFrame.new(x, 0.05, z),
		M.SmoothPlastic,
		Color3.fromRGB(168, 190, 196),
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	p:AddTag("PlaceVerre")
	return p
end

-- Chaudière de la chaufferie : grosse cuve en fonte couchée, brûleur, tuyaux qui montent
-- au plafond. Dos au mur (+Z local).
function Builder:boiler(cf: CFrame)
	local m = self:furniture("Chaudiere")
	self:box(m, "Socle", cf, Vector3.new(7, 0.6, 4), 0, 0.3, 0, M.Concrete, Color3.fromRGB(70, 68, 64))
	self:box(m, "Cuve", cf, Vector3.new(6.4, 4.4, 3.6), 0, 2.8, 0, M.Metal, C.Fonte)
	self:box(m, "Porte", cf, Vector3.new(1.6, 1.4, 0.2), -1.4, 2, -1.9, M.Metal, C.Rouille)
	local glow = self:box(m, "Foyer", cf, Vector3.new(1, 0.5, 0.1), -1.4, 1.9, -2, M.Neon, Color3.fromRGB(255, 110, 40))
	local fire = Instance.new("PointLight")
	fire.Color = Color3.fromRGB(255, 120, 50)
	fire.Range = 9
	fire.Brightness = 0.7
	fire.Parent = glow
	self:box(m, "Manometre", cf, Vector3.new(0.7, 0.7, 0.15), 1.6, 3.6, -1.9, M.Glass, C.Papier)
	for i, x in { -2.2, 0.4, 2.4 } do
		local h = self.height - 5
		self:box(m, "Tuyau", cf, Vector3.new(0.5, h, 0.5), x, 5 + h / 2, 0.6 + i * 0.2, M.Metal, C.Rouille)
	end
	self:box(m, "Collecteur", cf, Vector3.new(5.6, 0.6, 0.6), 0, self.height - 1.2, 1, M.Metal, C.Rouille)
	Builder.keep(glow)
	for _, d in m:GetChildren() do
		if d.Name == "Tuyau" or d.Name == "Collecteur" then
			Builder.keep(d) -- jusqu'au plafond, plus haut que le modèle
		end
	end
	self:meshSpot(m, "Chaudiere", cf, true)
	return m
end

--[[
	Groupe électrogène (étiquette « Generateur ») : vieux moteur diesel de la chaufferie, dos au
	mur (+Z local), devant vers la pièce. Châssis à patins, bloc moteur vert écaillé, deux
	cylindres à ailettes, volant d'inertie, alternateur rouge, réservoir sur sangles,
	silencieux et tuyau d'échappement le long du mur (suie), tableau de bord (deux cadrans,
	voyant « Voyant », interrupteur), lanceur à cordon (« Lanceur », poignée « Poignee » :
	on la tire pendant le QTE, GeneratorController), batterie, câbles vers un boîtier mural,
	jerrican et flaque d'huile. Les pièces qui vibrent quand il tourne sont dans le modèle
	« Moteur » (GeneratorController). PowerService : voyant vert quand le courant passe.
]]
function Builder:generator(cf: CFrame)
	local m = self:furniture("Generateur", "Generateur")
	local engine = Instance.new("Model")
	engine.Name = "Moteur"
	engine.Parent = m
	local paint = Color3.fromRGB(64, 80, 56) -- vert militaire écaillé
	local red = Color3.fromRGB(132, 36, 28)
	local brass = Color3.fromRGB(176, 140, 64)
	local function box(
		parent: Instance,
		name: string,
		size: Vector3,
		x: number,
		y: number,
		z: number,
		material,
		color,
		props: any?
	)
		return self:box(parent, name, cf, size, x, y, z, material, color, props)
	end
	local function cyl(
		parent: Instance,
		name: string,
		length: number,
		dia: number,
		at: CFrame,
		axis: string,
		material,
		color
	)
		local turn = if axis == "Y"
			then CFrame.Angles(0, 0, math.pi / 2)
			elseif axis == "Z" then CFrame.Angles(0, math.pi / 2, 0)
			else CFrame.identity
		return self:part(
			parent,
			name,
			Vector3.new(length, dia, dia),
			cf * at * turn,
			material,
			color,
			{ Shape = Enum.PartType.Cylinder }
		)
	end

	-- Châssis : deux patins, deux traverses, quatre silentblocs.
	for _, z in { -0.95, 0.95 } do
		box(m, "Patin", Vector3.new(5.8, 0.3, 0.3), 0, 0.15, z, M.Metal, C.MetalSombre)
	end
	for _, x in { -2.6, 2.6 } do
		box(m, "Traverse", Vector3.new(0.3, 0.25, 2.2), x, 0.15, 0, M.Metal, C.MetalSombre)
	end
	for _, x in { -1.9, 1.9 } do
		for _, z in { -0.8, 0.8 } do
			cyl(m, "Silentbloc", 0.25, 0.3, CFrame.new(x, 0.42, z), "Y", M.Rubber, C.Fonte)
		end
	end
	-- Batterie entre les patins.
	box(m, "Batterie", Vector3.new(0.9, 0.55, 0.55), 2.1, 0.58, -0.35, M.SmoothPlastic, Color3.fromRGB(28, 28, 30))
	box(m, "BorneRouge", Vector3.new(0.12, 0.1, 0.12), 1.8, 0.9, -0.35, M.Metal, red)
	box(m, "BorneNoire", Vector3.new(0.12, 0.1, 0.12), 2.4, 0.9, -0.35, M.Metal, C.Fonte)

	-- Bloc moteur, cylindres à ailettes, cache-culbuteurs.
	box(engine, "Bloc", Vector3.new(2.2, 1.5, 1.5), -0.9, 1.3, 0.05, M.Metal, paint)
	box(engine, "Carter", Vector3.new(2.0, 0.35, 1.3), -0.9, 0.62, 0.05, M.Metal, C.MetalSombre)
	for i, x in { -1.45, -0.4 } do
		cyl(engine, "Cylindre", 0.95, 0.95, CFrame.new(x, 2.45, 0.05), "Y", M.Metal, C.Metal)
		for k = 0, 5 do
			cyl(engine, "Ailette", 0.06, 1.3, CFrame.new(x, 2.1 + k * 0.13, 0.05), "Y", M.Metal, C.Inox)
		end
		box(engine, "Culbuteurs", Vector3.new(0.85, 0.22, 0.85), x, 3.04, 0.05, M.Metal, paint)
		box(engine, "Injecteur", Vector3.new(0.12, 0.3, 0.12), x + 0.25, 3.25, -0.2, M.Metal, brass)
		box(engine, "Bougie" .. i, Vector3.new(0.06, 0.06, 0.6), x + 0.25, 3.38, 0.08, M.Metal, brass)
	end
	-- Volant d'inertie (côté gauche) et lanceur à cordon devant lui.
	cyl(engine, "Volant", 0.25, 1.75, CFrame.new(-2.15, 1.35, 0.05), "X", M.Metal, C.MetalSombre)
	cyl(engine, "Moyeu", 0.35, 0.45, CFrame.new(-2.35, 1.35, 0.05), "X", M.Metal, C.Inox)
	for k = 0, 3 do
		local a = k * math.pi / 2
		box(engine, "Rayon", Vector3.new(0.05, 1.5, 0.12), -2.29, 1.35, 0.05, M.Metal, C.Metal, nil).CFrame = cf
				* CFrame.new(-2.29, 1.35, 0.05)
				* CFrame.Angles(a, 0, 0)
			+ Vector3.new(0, self.base, 0)
	end
	cyl(engine, "Lanceur", 0.3, 0.8, CFrame.new(-1.6, 1.55, -0.86), "Z", M.Metal, red)
	box(engine, "Cordon", Vector3.new(0.05, 0.05, 0.42), -1.6, 1.55, -1.2, M.Fabric, C.Papier)
	local handle = box(engine, "Poignee", Vector3.new(0.5, 0.13, 0.13), -1.6, 1.55, -1.45, M.Rubber, C.Fonte)
	handle:SetAttribute("Repos", handle.CFrame)

	-- Alternateur (côté droit), plaque du fabricant.
	cyl(engine, "Alternateur", 1.8, 1.45, CFrame.new(1.3, 1.3, 0.05), "X", M.Metal, red)
	cyl(engine, "Flasque", 0.2, 1.55, CFrame.new(2.25, 1.3, 0.05), "X", M.Metal, C.MetalSombre)
	for k = 0, 2 do
		box(engine, "Aeration", Vector3.new(0.04, 0.9, 0.1), 2.36, 1.3, -0.3 + k * 0.3, M.Metal, C.Fonte)
	end
	box(engine, "Plaque", Vector3.new(0.6, 0.3, 0.04), 1.3, 1.45, -0.72, M.Metal, brass)

	-- Réservoir sur sangles, bouchon et jauge.
	box(engine, "Reservoir", Vector3.new(2.3, 0.85, 1.25), 1.2, 2.55, 0.05, M.Metal, red)
	box(engine, "ArrondiAvant", Vector3.new(2.3, 0.55, 0.12), 1.2, 2.55, -0.61, M.Metal, red)
	for _, x in { 0.4, 2.0 } do
		box(engine, "Sangle", Vector3.new(0.12, 0.9, 1.32), x, 2.55, 0.05, M.Metal, C.MetalSombre)
	end
	cyl(engine, "Bouchon", 0.18, 0.38, CFrame.new(1.8, 3.06, 0.2), "Y", M.Metal, C.Inox)
	cyl(engine, "Jauge", 0.05, 0.3, CFrame.new(0.9, 3.0, 0.2), "Y", M.Glass, C.Papier)
	box(engine, "Durite", Vector3.new(0.1, 0.1, 1.2), 0.1, 2.3, 0.35, M.Rubber, C.Fonte)

	-- Échappement : collecteur, silencieux derrière, tuyau qui monte le long du mur.
	box(engine, "Collecteur", Vector3.new(0.25, 0.25, 0.7), -0.9, 2.5, 0.65, M.Metal, C.Rouille)
	cyl(engine, "Silencieux", 1.5, 0.55, CFrame.new(-1.0, 2.6, 1.0), "X", M.Metal, C.Rouille)
	local top = self.height - 0.2
	box(m, "Echappement", Vector3.new(0.3, top - 2.6, 0.3), -1.85, (top + 2.6) / 2, 1.0, M.Metal, C.Rouille)
	for _, y in { 4.5, 7.5 } do
		box(m, "Collier", Vector3.new(0.45, 0.15, 0.36), -1.85, y, 1.05, M.Metal, C.MetalSombre)
	end
	box(
		m,
		"Suie",
		Vector3.new(1.4, top - 3.0, 0.02),
		-1.85,
		(top + 3.0) / 2,
		1.33,
		M.SmoothPlastic,
		Color3.fromRGB(16, 14, 12),
		{ Transparency = 0.45, CanCollide = false, CastShadow = false }
	)

	-- Tableau de bord, devant l'alternateur : deux cadrans, voyant, interrupteur, étiquette.
	for _, x in { 0.65, 1.95 } do
		box(m, "Equerre", Vector3.new(0.1, 0.5, 0.42), x, 2.05, -0.82, M.Metal, C.MetalSombre)
	end
	box(m, "Tableau", Vector3.new(1.6, 0.95, 0.14), 1.3, 2.2, -1.0, M.Metal, Color3.fromRGB(42, 46, 42))
	for _, x in { 0.85, 1.4 } do
		cyl(m, "Cadran", 0.05, 0.4, CFrame.new(x, 2.3, -1.08), "Z", M.SmoothPlastic, C.Papier)
		box(m, "Aiguille", Vector3.new(0.03, 0.16, 0.02), x, 2.33, -1.11, M.SmoothPlastic, Color3.fromRGB(150, 30, 26))
	end
	local lamp = self:part(
		m,
		"Voyant",
		Vector3.new(0.2, 0.2, 0.2),
		cf * CFrame.new(1.85, 2.4, -1.08),
		M.Neon,
		Color3.fromRGB(60, 220, 90),
		{ Shape = Enum.PartType.Ball }
	)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(60, 220, 90)
	light.Range = 6
	light.Brightness = 0.7
	light.Parent = lamp
	box(m, "Interrupteur", Vector3.new(0.12, 0.26, 0.1), 1.85, 2.0, -1.1, M.Metal, C.Inox)
	box(m, "Etiquette", Vector3.new(1.0, 0.16, 0.03), 1.15, 2.6, -1.08, M.SmoothPlastic, brass)

	-- Câbles vers un boîtier au mur, puis vers le plafond.
	box(m, "Boitier", Vector3.new(0.9, 1.1, 0.35), 2.3, 5.2, 1.15, M.Metal, Color3.fromRGB(86, 92, 84))
	box(m, "Cable", Vector3.new(0.14, 2.3, 0.14), 2.15, 3.35, 0.95, M.Rubber, C.Fonte)
	box(m, "Cable", Vector3.new(0.14, self.height - 5.8, 0.14), 2.45, (self.height + 5.8) / 2, 1.15, M.Rubber, C.Fonte)
	box(m, "Panneau", Vector3.new(0.8, 0.7, 0.02), 0.6, 5.0, 1.33, M.SmoothPlastic, Color3.fromRGB(206, 168, 40))
	box(m, "Eclair", Vector3.new(0.12, 0.42, 0.02), 0.6, 5.0, 1.31, M.SmoothPlastic, C.Fonte)

	-- Jerrican posé à côté, flaque d'huile devant.
	local can = cf * CFrame.new(3.45, 0.72, -0.35) * CFrame.Angles(0, math.rad(-12), 0)
	self:part(m, "Jerrican", Vector3.new(0.55, 1.4, 1.0), can, M.Metal, Color3.fromRGB(120, 30, 24))
	self:part(m, "Anse", Vector3.new(0.14, 0.16, 0.55), can * CFrame.new(0, 0.78, 0.1), M.Metal, C.MetalSombre)
	self:part(m, "Bec", Vector3.new(0.18, 0.25, 0.18), can * CFrame.new(0, 0.8, -0.38), M.Metal, C.Inox)
	self:part(
		m,
		"Huile",
		Vector3.new(0.02, 1.3, 1.3),
		cf * CFrame.new(-0.9, 0.02, -1.45) * CFrame.Angles(0, 0, math.pi / 2),
		M.SmoothPlastic,
		Color3.fromRGB(26, 22, 16),
		{
			Shape = Enum.PartType.Cylinder,
			Reflectance = 0.3,
			Transparency = 0.25,
			CanCollide = false,
			CastShadow = false,
		}
	)

	-- Cadre en tubes (protection) autour du groupe : quatre montants et deux lisses en haut.
	for _, x in { -2.75, 2.75 } do
		for _, z in { -1.05, 1.05 } do
			box(m, "Montant", Vector3.new(0.14, 3.3, 0.14), x, 1.95, z, M.Metal, C.MetalSombre)
		end
		box(m, "Lisse", Vector3.new(0.14, 0.14, 2.24), x, 3.6, 0, M.Metal, C.MetalSombre)
	end
	for _, z in { -1.05, 1.05 } do
		box(m, "Lisse", Vector3.new(5.64, 0.14, 0.14), 0, 3.6, z, M.Metal, C.MetalSombre)
	end
	box(m, "Anneau", Vector3.new(0.12, 0.4, 0.4), 0, 3.85, 0, M.Metal, C.Metal)

	-- Filtre à air, câbles de la batterie, compteur d'heures.
	cyl(engine, "FiltreAir", 0.45, 0.6, CFrame.new(-0.35, 1.75, -0.95), "Z", M.Metal, C.Fonte)
	cyl(engine, "Couvercle", 0.08, 0.66, CFrame.new(-0.35, 1.75, -1.2), "Z", M.Metal, C.Inox)
	box(m, "CableBatterie", Vector3.new(0.08, 0.08, 1.4), 1.8, 1.0, 0.3, M.Rubber, red)
	box(m, "CableBatterie", Vector3.new(0.08, 1.2, 0.08), 2.4, 1.5, -0.62, M.Rubber, C.Fonte)
	box(m, "Compteur", Vector3.new(0.34, 0.2, 0.05), 0.8, 1.86, -1.08, M.SmoothPlastic, C.Fonte)
	Builder.keep(handle)
	self:meshSpot(engine, "GroupeMoteur", cf, true)
	for _, p in m:GetChildren() do
		if
			table.find(
				{ "Echappement", "Collier", "Suie", "Voyant", "Boitier", "Cable", "Panneau", "Eclair", "Huile" },
				p.Name
			)
		then
			Builder.keep(p)
		end
	end
	self:meshSpot(m, "GenerateurChassis", cf, true)
	self:meshSpot(m, "Jerrican", can * CFrame.new(0, -0.7, 0), true)
	return m
end

--[[
	Portes battantes (DoorService) : chaque passage ordinaire (Kind = « Passage », 8 de large
	au plus) reçoit un battant en bois, posé ouvert. Il faut que les meubles de l'étage soient
	déjà là : pour chaque porte on essaie les deux charnières et les deux côtés du mur, et
	on garde un battant ouvert qui ne traverse ni meuble ni escalier ni autre battant, du
	côté où prefer(x, z) est vrai si possible (dans la pièce plutôt que dans le couloir).

	Modèle « Porte » (étiquette « Porte ») : attributs Charniere (CFrame de l'axe), Angle
	(radians, ouverture), Libre (un emplacement sans obstacle a été trouvé), Largeur ; chaque
	pièce a l'attribut Ferme (sa CFrame porte fermée). Posé ouvert : rien ne touche.
]]
local WALLISH = { Sol = true, Plafond = true }

local function aabb(cf: CFrame, size: Vector3): { number }
	local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	local ex = math.abs(r.X) * hx + math.abs(u.X) * hy + math.abs(l.X) * hz
	local ey = math.abs(r.Y) * hx + math.abs(u.Y) * hy + math.abs(l.Y) * hz
	local ez = math.abs(r.Z) * hx + math.abs(u.Z) * hy + math.abs(l.Z) * hz
	local p = cf.Position
	return { p.X - ex, p.Y - ey, p.Z - ez, p.X + ex, p.Y + ey, p.Z + ez }
end
Builder.aabb = aabb

local function overlaps(a: { number }, b: { number }, margin: number): boolean
	return a[1] < b[4] - margin
		and a[4] > b[1] + margin
		and a[2] < b[5] - margin
		and a[5] > b[2] + margin
		and a[3] < b[6] - margin
		and a[6] > b[3] + margin
end

function Builder:hangDoors(prefer: ((number, number, number) -> boolean)?)
	local pending = self.pendingDoors
	self.pendingDoors = {}
	if #pending == 0 then
		return
	end
	-- Obstacles de l'étage : meubles, et ce qui est rangé en modèle dans la structure
	-- (escaliers, garde-corps, rideaux de lanières) ; pas les murs eux-mêmes.
	local y0, y1 = self.base, self.base + self.height
	local boxes = {}
	local function collect(folder: Instance?, modelsOnly: boolean)
		if not folder then
			return
		end
		for _, inst in folder:GetDescendants() do
			if inst:IsA("BasePart") and not WALLISH[inst.Name] and (not modelsOnly or inst.Parent ~= folder) then
				local b = aabb(inst.CFrame, inst.Size)
				if b[5] > y0 + 0.2 and b[2] < y1 then
					table.insert(boxes, b)
				end
			end
		end
	end
	collect(self.groups.Mobilier, false)
	collect(self.groups.Structure, true)
	collect(self.groups.Portes, false)

	local thick = 0.2
	for _, pd in pending do
		local d, frame = pd.d, pd.frame
		local leafW = d.Width - 1
		local h = d.Height - 0.6
		local best, bestScore = nil, -math.huge
		for _, hingeSide in { -1, 1 } do
			local hingeAlong = d.At + hingeSide * (d.Width / 2 - 0.5)
			for _, face in { -1, 1 } do
				-- Fermée, la porte affleure la face `face` du mur ; l'axe est sur son bord.
				local depth = face * (self.thickness / 2 - thick / 2)
				local closed = frame(d.At, h / 2) * CFrame.new(0, 0, depth)
				local hinge = frame(hingeAlong, 0) * CFrame.new(0, 0, face * self.thickness / 2)
				-- On ouvre vers le côté `face` : le sens de rotation dépend de la charnière.
				local angle = math.rad(92) * hingeSide * face
				local open = hinge * CFrame.Angles(0, angle, 0) * hinge:Inverse() * closed
				local world = open + Vector3.new(0, self.base, 0)
				local b = aabb(world, Vector3.new(leafW, h, thick))
				local free = true
				for _, o in boxes do
					if overlaps(b, o, 0.06) then
						free = false
						break
					end
				end
				local c = world.Position
				local score = (if free then 10 else 0) + (if prefer and prefer(c.X, c.Z, self.base) then 1 else 0)
				if score > bestScore then
					best, bestScore = { closed = closed, hinge = hinge, angle = angle, free = free, box = b }, score
				end
			end
		end
		local pick = assert(best)
		local m = self:model(self:group("Portes"), "Porte", "Porte")
		local leaf = self:part(m, "Battant", Vector3.new(leafW, h, thick), pick.closed, M.Wood, C.Bois)
		local parts = { leaf }
		-- Panneaux moulurés et poignées des deux côtés, à l'opposé de la charnière.
		for _, side in { -1, 1 } do
			for _, py in { h * 0.27, h * 0.68 } do
				table.insert(
					parts,
					self:part(
						m,
						"Moulure",
						Vector3.new(leafW - 1.4, h * 0.3, 0.06),
						pick.closed * CFrame.new(0, py - h / 2, side * (thick / 2 + 0.02)),
						M.Wood,
						C.BoisSombre
					)
				)
			end
		end
		local hingeX = (pick.hinge.Position - pick.closed.Position):Dot(pick.closed.RightVector)
		local handleX = if hingeX > 0 then -(leafW / 2 - 0.5) else leafW / 2 - 0.5
		for _, side in { -1, 1 } do
			table.insert(
				parts,
				self:part(
					m,
					"Poignee",
					Vector3.new(0.15, 0.6, 0.18),
					pick.closed * CFrame.new(handleX, 4.2 - h / 2, side * (thick / 2 + 0.1)),
					M.Metal,
					C.Rouille
				)
			)
			-- Plaque de propreté en laiton terni, trou de serrure.
			table.insert(
				parts,
				self:part(
					m,
					"Plaque",
					Vector3.new(0.34, 1.05, 0.04),
					pick.closed * CFrame.new(handleX, 4.05 - h / 2, side * (thick / 2 + 0.02)),
					M.Metal,
					BRASS:Lerp(C.Rouille, 0.4)
				)
			)
			table.insert(
				parts,
				self:part(
					m,
					"Serrure",
					Vector3.new(0.07, 0.16, 0.02),
					pick.closed * CFrame.new(handleX, 3.72 - h / 2, side * (thick / 2 + 0.045)),
					M.SmoothPlastic,
					C.Fonte
				)
			)
		end
		-- Gonds côté charnière.
		for _, gy in { 0.14, 0.5, 0.86 } do
			table.insert(
				parts,
				self:part(
					m,
					"Gond",
					Vector3.new(0.6, 0.17, 0.17),
					pick.closed * CFrame.new(hingeX, h * gy - h / 2, 0) * CFrame.Angles(0, 0, math.pi / 2),
					M.Metal,
					C.Fonte,
					{ Shape = Enum.PartType.Cylinder }
				)
			)
		end
		-- Modèle 3D du battant : sa poignée est à droite, on le retourne si elle est à gauche.
		local spot = pick.closed
		if handleX < 0 then
			spot *= CFrame.Angles(0, math.pi, 0)
		end
		table.insert(parts, self:meshSpot(m, "PorteBois", spot, true, Vector3.new(leafW, h, 0)))
		local hingeWorld = pick.hinge + Vector3.new(0, self.base, 0)
		local turn = hingeWorld * CFrame.Angles(0, pick.angle, 0) * hingeWorld:Inverse()
		for _, part in parts do
			part:SetAttribute("Ferme", part.CFrame)
			part.CFrame = turn * part.CFrame
			part.CanCollide = false
			part.CanQuery = false
		end
		m:SetAttribute("Charniere", hingeWorld)
		m:SetAttribute("Angle", pick.angle)
		m:SetAttribute("Largeur", leafW)
		m:SetAttribute("Libre", pick.free)
		m:SetAttribute("Sol", self.base)
		table.insert(boxes, pick.box)
	end
end

-- Place possible d'un réveil mécanique (étiquette PlaceReveil) : `cf` au sol du meuble, le
-- dessus du meuble à `y`. Le repère de la place est posé sur ce dessus, le cadran du réveil
-- vers son -Z. ReveilService y pose des réveils au hasard à chaque partie.
function Builder:clockSpot(cf: CFrame, y: number)
	local p = self:part(
		self:group("Reperes"),
		"PlaceReveil",
		Vector3.new(0.4, 0.1, 0.4),
		cf * CFrame.new(0, y, 0),
		M.SmoothPlastic,
		Color3.fromRGB(200, 60, 40),
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	p:AddTag("PlaceReveil")
	return p
end

-- Crochet d'extincteur contre un mur (`cf` au sol, au ras du mur, devant vers -Z) : plaque
-- émaillée « INCENDIE », support et sangle. Le repère invisible (étiquette PlaceExtincteur)
-- a la taille de l'extincteur : ExtincteurService en accroche quelques-uns à chaque partie.
function Builder:extinguisherSpot(cf: CFrame)
	local m = self:furniture("CrochetExtincteur")
	local red = Color3.fromRGB(120, 24, 20)
	local plate = self:detail(m, "Plaque", cf, Vector3.new(1.7, 0.5, 0.05), 0, 5.75, -0.03, M.Metal, red)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Inscription"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.MaxDistance = Builder.GuiDistance
	gui.PixelsPerStud = 60
	gui.LightInfluence = 1
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromScale(0.06, 0.14)
	label.Size = UDim2.fromScale(0.88, 0.72)
	label.Text = "INCENDIE"
	label.TextColor3 = Color3.fromRGB(222, 214, 190)
	label.TextScaled = true
	label.FontFace = Font.new("rbxasset://fonts/families/RobotoCondensed.json", Enum.FontWeight.Bold)
	label.Parent = gui
	gui.Parent = plate
	self:detail(m, "Fond", cf, Vector3.new(0.5, 2.1, 0.3), 0, 3.9, -0.14, M.Metal, red)
	self:detail(m, "Crochet", cf, Vector3.new(0.16, 0.12, 0.5), 0, 4.72, -0.28, M.Metal, C.Fonte)
	self:detail(m, "Butee", cf, Vector3.new(0.6, 0.08, 0.9), 0, 2.62, -0.45, M.Metal, C.Fonte)
	local p = self:part(
		self:group("Reperes"),
		"PlaceExtincteur",
		Vector3.new(0.9, 2.5, 1.1),
		cf * CFrame.new(0, 3.94, -0.78),
		M.SmoothPlastic,
		Color3.fromRGB(200, 40, 30),
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	p:AddTag("PlaceExtincteur")
	return p
end

-- Page de l'internat n° `n` (Shared/Pages, NoteService) posée à plat sur un meuble ou par terre,
-- `y` = hauteur du dessus qui la porte : une feuille jaunie, des lignes tapées à la machine, la
-- marge rouge, et une faible lueur pour la repérer dans le noir. Rien ne la touche.
-- Modèle « Page<n> » du dossier Pages, étiquette « Page », attribut « Numero ».
local INK = Color3.fromRGB(40, 34, 28)

function Builder:page(cf: CFrame, y: number, n: number): Model
	local m = self:model(self:group("Pages"), "Page" .. n, "Page")
	m:SetAttribute("Numero", n)
	local show = { CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	local at = cf * CFrame.new(0, y + 0.012, 0)
	local sheet = self:part(m, "Feuille", Vector3.new(1, 0.02, 1.35), at, M.SmoothPlastic, C.Papier, {
		CanCollide = false,
		CanTouch = false,
		CastShadow = false,
	})
	for i = 0, 6 do
		local w = if i == 6 then 0.3 elseif i % 3 == 1 then 0.56 else 0.66
		local line = at * CFrame.new(-0.27 + w / 2, 0.011, -0.5 + i * 0.15)
		self:part(m, "Ligne", Vector3.new(w, 0.004, 0.035), line, M.SmoothPlastic, INK, show)
	end
	self:part(
		m,
		"Marge",
		Vector3.new(0.025, 0.004, 1.3),
		at * CFrame.new(-0.36, 0.011, 0),
		M.SmoothPlastic,
		C.Sang,
		show
	)
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 226, 170)
	glow.Range = 4.5
	glow.Brightness = 0.35
	glow.Shadows = false
	glow.Parent = sheet
	m.PrimaryPart = sheet
	return m
end

-- Vieux téléphone à cadran en bakélite noire, posé sur un meuble (`cf` au niveau du dessus) :
-- socle, cadran ivoire, fourche, combiné (3 pièces « Combine » que FrissonService fait trembler
-- quand il sonne). Modèle « Telephone » étiqueté « Telephone » ; rien ne touche.
function Builder:telephone(cf: CFrame): Model
	local m = self:furniture("Telephone", "Telephone")
	local black = Color3.fromRGB(22, 20, 19)
	local ivory = Color3.fromRGB(206, 196, 168)
	local show = { CanCollide = false, CanTouch = false, Reflectance = 0.08 }
	local base = self:box(m, "Socle", cf, Vector3.new(1, 0.36, 0.8), 0, 0.18, 0.05, M.SmoothPlastic, black, show)
	local slope = self:box(m, "Pente", cf, Vector3.new(0.9, 0.08, 0.42), 0, 0.33, -0.22, M.SmoothPlastic, black, show)
	slope.CFrame *= CFrame.Angles(math.rad(22), 0, 0)
	local dial = slope.CFrame * CFrame.new(0, 0.05, 0) * CFrame.Angles(0, 0, math.pi / 2)
	local cyl = { CanCollide = false, CanTouch = false, Shape = Enum.PartType.Cylinder }
	self:part(
		m,
		"Cadran",
		Vector3.new(0.04, 0.4, 0.4),
		dial - Vector3.new(0, self.base, 0),
		M.SmoothPlastic,
		ivory,
		cyl
	)
	self:part(m, "Moyeu", Vector3.new(0.05, 0.14, 0.14), dial - Vector3.new(0, self.base, 0), M.Metal, C.Metal, cyl)
	for _, x in { -0.38, 0.38 } do
		self:box(m, "Fourche", cf, Vector3.new(0.08, 0.2, 0.1), x, 0.45, 0.2, M.SmoothPlastic, black, show)
	end
	self:box(m, "Combine", cf, Vector3.new(1.1, 0.12, 0.18), 0, 0.6, 0.2, M.SmoothPlastic, black, show)
	for _, x in { -0.5, 0.5 } do
		local ends = cf * CFrame.new(x, 0.53, 0.2) * CFrame.Angles(0, 0, math.pi / 2)
		self:part(m, "Combine", Vector3.new(0.16, 0.3, 0.3), ends, M.SmoothPlastic, black, cyl)
	end
	self:box(m, "Fil", cf, Vector3.new(0.05, 0.05, 0.5), 0.62, 0.2, 0.35, M.SmoothPlastic, black, show)
	m.PrimaryPart = base
	self:meshSpot(m, "TelephoneNoir", cf, true)
	return m
end

-- Tableau de liège du parloir où l'on relit les pages trouvées (étiquette « CarnetPages » sur
-- le liège, NoteService y pose l'invite « Relire »), contre un mur : cadre, liège, quelques
-- feuilles épinglées de travers.
function Builder:pageBoard(cf: CFrame)
	local m = self:furniture("TableauPages")
	self:box(m, "Cadre", cf, Vector3.new(3.8, 2.8, 0.12), 0, 5.2, 0, M.Wood, C.BoisSombre)
	local cork = self:box(m, "Liege", cf, Vector3.new(3.4, 2.4, 0.1), 0, 5.2, -0.05, M.Fabric, C.Lieges)
	cork:AddTag("CarnetPages")
	for i, spot in { { -1, 5.6, 8 }, { 0.15, 5.4, -5 }, { 1.1, 5.7, 12 }, { -0.5, 4.6, -10 }, { 0.8, 4.5, 4 } } do
		local sheet = self:box(
			m,
			"Feuille",
			cf,
			Vector3.new(0.75, 0.95, 0.02),
			spot[1],
			spot[2],
			-0.11,
			M.SmoothPlastic,
			C.Papier
		)
		sheet.CFrame *= CFrame.Angles(0, 0, math.rad(spot[3]))
		self:box(
			m,
			"Punaise",
			cf,
			Vector3.new(0.1, 0.1, 0.06),
			spot[1],
			spot[2] + 0.4,
			-0.13,
			M.Metal,
			if i % 2 == 0 then C.Sang else C.Metal
		)
	end
	for _, p in m:GetChildren() do
		Builder.keep(p)
	end
	self:meshSpot(m, "CadreSimple", cf * CFrame.new(0, 5.2, -0.02), true, Vector3.new(3.9, 2.9, 0))
	return m
end

-- Tableau d'honneur du parloir (BulletinService, étiquette « TableauHonneur ») : cadre de bois
-- sombre, panneau d'ardoise, titre de laiton et une ligne par élève (« Ligne1 »...), à la craie.
function Builder:honourBoard(cf: CFrame, lines: number)
	local m = self:furniture("TableauHonneur")
	local W, H, Y = 6.6, 5, 5.4
	self:box(m, "Cadre", cf, Vector3.new(W + 0.5, H + 0.5, 0.16), 0, Y, 0, M.Wood, C.BoisSombre)
	local board =
		self:detail(m, "Panneau", cf, Vector3.new(W, H, 0.08), 0, Y, -0.1, M.SmoothPlastic, Color3.fromRGB(26, 31, 28))
	board:AddTag("TableauHonneur")
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Craie"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.MaxDistance = Builder.GuiDistance
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0.2
	local function line(name: string, text: string, top: number, height: number, color: Color3, font: string)
		local label = Instance.new("TextLabel")
		label.Name = name
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromScale(0.05, top)
		label.Size = UDim2.fromScale(0.9, height)
		label.Text = text
		label.TextColor3 = color
		label.TextScaled = true
		label.TextXAlignment = if name == "Titre" then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
		label.FontFace = Font.new(`rbxasset://fonts/families/{font}.json`)
		label.Parent = gui
	end
	line("Titre", "TABLEAU D’HONNEUR", 0.05, 0.12, Color3.fromRGB(222, 192, 120), "Merriweather")
	for i = 1, lines do
		local step = 0.76 / lines
		line(`Ligne{i}`, `{i}.  …`, 0.2 + (i - 1) * step, step * 0.72, Color3.fromRGB(214, 214, 204), "SpecialElite")
	end
	gui.Parent = board
	Builder.keep(board)
	self:meshSpot(m, "CadreSimple", cf * CFrame.new(0, Y, -0.06), true, Vector3.new(W + 0.7, H + 0.7, 0))
	return m
end

-- Plaque des crédits (auteurs et licences des modèles CC-BY repris dans le jeu), contre un
-- mur (dos au mur, +Z local) : planchette de noyer moulurée, plaque de laiton gravée (titre,
-- filet, texte ; la gravure a un liseré clair en bas à droite), quatre vis à tête bombée.
function Builder:creditsPlaque(cf: CFrame, title: string, text: string)
	local m = self:furniture("Credits")
	local W, H, Y = 5.4, 4.2, 5.6
	self:box(m, "Planchette", cf, Vector3.new(W + 0.5, H + 0.5, 0.14), 0, Y, 0, M.Wood, C.BoisSombre)
	self:detail(m, "Moulure", cf, Vector3.new(W + 0.22, H + 0.22, 0.06), 0, Y, -0.09, M.Wood, C.Bois)
	local plate = self:detail(m, "Plaque", cf, Vector3.new(W, H, 0.05), 0, Y, -0.13, M.Metal, BRASS)
	for _, x in { -W / 2 + 0.22, W / 2 - 0.22 } do
		for _, y in { Y - H / 2 + 0.22, Y + H / 2 - 0.22 } do
			self:ball(m, "Vis", cf, 0.14, x, y, -0.16, M.Metal, Color3.fromRGB(112, 88, 44))
		end
	end
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Gravure"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.MaxDistance = Builder.GuiDistance
	gui.PixelsPerStud = 110
	gui.LightInfluence = 0.8
	local ink, shine = Color3.fromRGB(48, 34, 18), Color3.fromRGB(222, 192, 120)
	local function engrave(name: string, value: string, pos: UDim2, size: UDim2, weight: Enum.FontWeight)
		for _, layer in { { shine, 1, 0.55 }, { ink, 0, 0 } } do
			local label = Instance.new("TextLabel")
			label.Name = name
			label.BackgroundTransparency = 1
			label.Position = UDim2.new(pos.X.Scale, layer[2], pos.Y.Scale, layer[2])
			label.Size = size
			label.Text = value
			label.TextColor3 = layer[1]
			label.TextTransparency = layer[3]
			label.TextScaled = true
			label.TextWrapped = true
			label.FontFace = Font.new("rbxasset://fonts/families/Merriweather.json", weight)
			label.Parent = gui
		end
	end
	engrave("Titre", title, UDim2.fromScale(0.08, 0.05), UDim2.fromScale(0.84, 0.11), Enum.FontWeight.Heavy)
	local rule = Instance.new("Frame")
	rule.Name = "Filet"
	rule.BackgroundColor3 = ink
	rule.BorderSizePixel = 0
	rule.Position = UDim2.fromScale(0.3, 0.18)
	rule.Size = UDim2.new(0.4, 0, 0, 2)
	rule.Parent = gui
	engrave("Texte", text, UDim2.fromScale(0.07, 0.22), UDim2.fromScale(0.86, 0.73), Enum.FontWeight.Regular)
	gui.Parent = plate
	return m
end

-- Sol qui fait du bruit sous les pas (étiquette SolBruyant, attribut Type) : SolService fait
-- grincer les planches ou crisser le verre quand on y marche. On le reconnaît en regardant
-- par terre : planches plus sombres, disjointes, clous qui dépassent ; éclats de verre qui
-- brillent sous la lampe. Rien ne gêne la marche (aucune pièce ne touche).
-- `kind` = « Planche » (3 × 5, dans le sens de la longueur à yaw = 0) ou « Verre » (3,5 × 3,5).
local SHOW = { CanCollide = false, CanQuery = false, CanTouch = false }

function Builder:noisyFloor(kind: string, x: number, z: number, yaw: number?): Part
	local cf = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yaw or 0), 0)
	local g = self:group("SolsBruyants")
	local size: Vector3
	if kind == "Planche" then
		size = Vector3.new(3, 0.2, 5)
		local woods = { Color3.fromRGB(66, 49, 35), Color3.fromRGB(54, 40, 29), Color3.fromRGB(72, 55, 39) }
		local tilts = { 0.8, -0.6, 1.0 } -- degrés : un bout soulevé
		for i = 1, 3 do
			local px = (i - 2) * 1.0
			local shift = ({ 0.12, -0.18, 0.06 })[i] -- planches mal alignées
			self:part(
				g,
				"Planche",
				Vector3.new(0.9, 0.12, 4.9),
				cf * CFrame.new(px, -0.01, shift) * CFrame.Angles(math.rad(tilts[i]), 0, math.rad((i - 2) * 0.6)),
				M.Wood,
				woods[i],
				SHOW
			)
		end
		for i = 1, 2 do
			self:part(
				g,
				"Fente",
				Vector3.new(0.1, 0.02, 5),
				cf * CFrame.new((i - 1.5) * 1.0, 0.03, 0),
				M.SmoothPlastic,
				Color3.fromRGB(12, 9, 7),
				SHOW
			)
		end
		for _, n in { { -1, 2.15 }, { 1, -2.3 }, { 0, 2.0 }, { 0, -2.1 }, { 1, 2.2 } } do
			local nail = table.clone(SHOW) :: { [string]: any }
			nail.Shape = Enum.PartType.Cylinder
			self:part(
				g,
				"Clou",
				Vector3.new(0.12, 0.13, 0.13),
				cf * CFrame.new(n[1], 0.08, n[2]) * CFrame.Angles(0, 0, math.pi / 2),
				M.Metal,
				Color3.fromRGB(58, 54, 50),
				nail
			)
		end
	elseif kind == "Verre" then
		size = Vector3.new(3.5, 0.2, 3.5)
		-- Hasard fixe, tiré de la position (la carte est la même à chaque fois).
		local seed = math.floor(math.abs(x * 73.1 + z * 151.7 + self.base * 11)) % 2147483647 + 1
		local function rand(): number
			seed = (seed * 16807) % 2147483647
			return seed / 2147483647
		end
		local glass = table.clone(SHOW) :: { [string]: any }
		glass.Transparency = 0.3
		glass.Reflectance = 0.15
		glass.CastShadow = false
		for i = 1, 22 do
			local r = 1.55 * math.sqrt(rand())
			local a = rand() * 2 * math.pi
			local big = i <= 4
			local sx = if big then 0.45 + rand() * 0.45 else 0.08 + rand() * 0.3
			local sz = if big then 0.3 + rand() * 0.4 else 0.06 + rand() * 0.25
			self:part(
				g,
				"Eclat",
				Vector3.new(sx, 0.025, sz),
				cf
					* CFrame.new(math.cos(a) * r, 0.015 + rand() * 0.01, math.sin(a) * r)
					* CFrame.Angles(math.rad(rand() * 6 - 3), rand() * math.pi, math.rad(rand() * 6 - 3)),
				M.Glass,
				Color3.fromRGB(168, 190, 196),
				glass
			)
		end
		-- Le cadre du carreau tombé, en morceaux.
		self:part(
			g,
			"CadreCasse",
			Vector3.new(1.6, 0.1, 0.12),
			cf * CFrame.new(-0.5, 0.05, 1.1) * CFrame.Angles(0, math.rad(20), 0),
			M.Wood,
			Color3.fromRGB(70, 62, 50),
			SHOW
		)
		self:part(
			g,
			"CadreCasse",
			Vector3.new(0.12, 0.1, 1.1),
			cf * CFrame.new(0.9, 0.05, -0.9) * CFrame.Angles(0, math.rad(-35), 0),
			M.Wood,
			Color3.fromRGB(70, 62, 50),
			SHOW
		)
	else
		error("sol bruyant inconnu : " .. tostring(kind))
	end
	local zone = self:part(
		self:group("Reperes"),
		"SolBruyant",
		size,
		cf * CFrame.new(0, 0.1, 0),
		M.SmoothPlastic,
		Color3.fromRGB(255, 120, 0),
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	zone:SetAttribute("Type", kind)
	zone:AddTag("SolBruyant")
	return zone
end

-- ------------------------------------------------------------------ parloir

-- Écrit à la craie sur une ardoise (SurfaceGui sur sa face avant, -Z local).
local CHALK = Color3.fromRGB(205, 205, 194)
local function chalk(board: BasePart, name: string, text: string, y: number, h: number, color: Color3?)
	local gui = board:FindFirstChild("Craie")
	if not gui then
		gui = Instance.new("SurfaceGui")
		gui.Name = "Craie"
		gui.Face = Enum.NormalId.Front
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.MaxDistance = Builder.GuiDistance
		gui.PixelsPerStud = 60
		gui.LightInfluence = 1
		gui.Parent = board
	end
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(0.88, h)
	label.Position = UDim2.fromScale(0.06, y)
	label.Text = text
	label.TextColor3 = color or CHALK
	label.TextTransparency = 0.15
	label.TextScaled = true
	label.TextWrapped = true
	label.FontFace = Font.new("rbxasset://fonts/families/PatrickHand.json")
	label.Parent = gui
	return label
end

-- Tableau « Quelle nuit ? » du parloir : trois ardoises (étiquette « ChoixNuit », attribut
-- « Niveau ») où l'on vote pour la difficulté (LobbyService y pose les invites et écrit les
-- voix à la craie, dans le texte « Votes »). `choices` = { { niveau, titre, détail, rouge? } }.
-- Le tableau est accroché au mur, face vers -Z local.
function Builder:nightBoard(cf: CFrame, choices: { { any } })
	local m = self:furniture("TableauNuits")
	local slate = Color3.fromRGB(34, 44, 38)
	self:box(m, "Cadre", cf, Vector3.new(7.4, 4.6, 0.12), 0, 5.9, 0, M.Wood, C.BoisSombre)
	local head = self:box(m, "Titre", cf, Vector3.new(7, 0.9, 0.1), 0, 7.6, -0.08, M.Slate, slate)
	chalk(head, "Texte", "QUELLE NUIT ?", 0.1, 0.8)
	local step = 2.35
	for i, choice in choices do
		local x = (i - (#choices + 1) / 2) * step
		local board = self:box(m, "Choix", cf, Vector3.new(2.15, 2.95, 0.1), x, 5.35, -0.08, M.Slate, slate)
		board:SetAttribute("Niveau", choice[1])
		board:AddTag("ChoixNuit")
		chalk(board, "Nom", choice[2], 0.05, 0.2, if choice[4] then Color3.fromRGB(205, 96, 84) else nil)
		chalk(board, "Detail", choice[3], 0.28, 0.26)
		chalk(board, "Votes", "", 0.6, 0.3)
		-- Une craie posée dans l'auget, devant chaque ardoise.
		self:box(m, "Craie", cf, Vector3.new(0.35, 0.09, 0.09), x + 0.4, 3.87, -0.32, M.SmoothPlastic, C.Papier)
	end
	for _, x in { -3.6, 3.6 } do
		self:box(m, "Montant", cf, Vector3.new(0.2, 4.8, 0.25), x, 5.9, -0.08, M.Wood, C.BoisSombre)
	end
	self:box(m, "Auget", cf, Vector3.new(7.2, 0.15, 0.5), 0, 3.75, -0.3, M.Wood, C.BoisSombre)
	for _, p in m:GetChildren() do
		if p.Name ~= "Montant" and p.Name ~= "Auget" and p.Name ~= "Craie" then
			Builder.keep(p)
		end
	end
	self:meshSpot(m, "CadreTableau", cf * CFrame.new(0, 1.05, 0), true, Vector3.new(7.7, 5, 0))
	return m
end

-- Registre des entrées ouvert sur un pupitre, avec une lampe à huile : on le signe pour se
-- dire prêt (étiquette « Registre » sur le livre : LobbyService y pose l'invite). Le
-- signataire se tient devant (-Z local).
function Builder:registry(cf: CFrame)
	local m = self:furniture("Registre")
	self:box(m, "Socle", cf, Vector3.new(2.8, 0.3, 2.2), 0, 0.15, 0.3, M.Wood, C.BoisSombre)
	self:box(m, "Pied", cf, Vector3.new(1.1, 3.1, 1.1), 0, 1.85, 0.3, M.Wood, C.Bois)
	-- Moulures du pied, panneau sombre sur chaque face.
	self:detail(m, "Moulure", cf, Vector3.new(1.4, 0.22, 1.4), 0, 0.41, 0.3, M.Wood, C.BoisSombre)
	self:detail(m, "Moulure", cf, Vector3.new(1.34, 0.18, 1.34), 0, 3.3, 0.3, M.Wood, C.BoisSombre)
	for _, f in { { 0, -0.25, 0 }, { 0, 0.85, 0 }, { -0.55, 0.3, 1 }, { 0.55, 0.3, 1 } } do
		local size = if f[3] == 1 then Vector3.new(0.04, 2.1, 0.7) else Vector3.new(0.7, 2.1, 0.04)
		local dx, dz = f[1], f[2]
		dx += if f[3] == 1 then (if dx < 0 then -0.01 else 0.01) else 0
		dz += if f[3] == 0 then (if dz < 0.3 then -0.01 else 0.01) else 0
		self:detail(m, "Panneau", cf, size, dx, 1.85, dz, M.Wood, C.BoisSombre)
	end
	-- Plateau incliné vers le signataire (le dos plus haut).
	local top = cf * CFrame.new(0, 3.55, 0.2) * CFrame.Angles(math.rad(-18), 0, 0)
	self:box(m, "Plateau", top, Vector3.new(3.4, 0.2, 2.5), 0, 0, 0, M.Wood, C.BoisSombre)
	self:box(m, "Rebord", top, Vector3.new(3.4, 0.25, 0.15), 0, 0.2, -1.2, M.Wood, C.BoisSombre)
	local book = self:box(m, "Livre", top, Vector3.new(2.9, 0.14, 2), 0, 0.17, 0, M.Leather, Color3.fromRGB(92, 30, 26))
	book:AddTag("Registre")
	for _, x in { -0.71, 0.71 } do
		local page = top * CFrame.new(x, 0.27, 0) * CFrame.Angles(0, 0, math.rad(if x < 0 then 3 else -3))
		self:box(m, "Page", page, Vector3.new(1.38, 0.06, 1.85), 0, 0, 0, M.SmoothPlastic, C.Papier)
		-- Lignes d'écriture (noms déjà inscrits).
		for i = 1, 6 do
			local w = self:rand(0.5, 1.05)
			self:box(
				m,
				"Encre",
				page,
				Vector3.new(w, 0.01, 0.05),
				-0.55 + w / 2,
				0.035,
				-0.7 + i * 0.22,
				M.SmoothPlastic,
				Color3.fromRGB(40, 34, 44),
				{ CanCollide = false, CastShadow = false }
			)
		end
	end
	self:box(m, "Signet", top, Vector3.new(0.12, 0.02, 1.1), 0.05, 0.31, 1.2, M.Fabric, Color3.fromRGB(150, 24, 20), {
		CanCollide = false,
	})
	-- Encrier et plume.
	self:box(m, "Encrier", top, Vector3.new(0.35, 0.4, 0.35), 1.45, 0.3, 0.7, M.Glass, Color3.fromRGB(20, 22, 30))
	local quill = self:box(
		m,
		"Plume",
		top,
		Vector3.new(0.06, 1.3, 0.16),
		1.4,
		0.85,
		0.75,
		M.SmoothPlastic,
		Color3.fromRGB(226, 220, 204),
		{ CanCollide = false }
	)
	quill.CFrame *= CFrame.Angles(math.rad(-20), 0, math.rad(-16))
	-- Lampe à huile sur une tablette, à côté du pupitre.
	self:box(m, "Tablette", cf, Vector3.new(1.4, 0.15, 1.2), -2.4, 3.2, 0.3, M.Wood, C.BoisSombre)
	self:box(m, "Potence", cf, Vector3.new(0.15, 3.1, 0.15), -2.4, 1.55, 0.3, M.Metal, C.Fonte)
	self:cylinder(m, "Reservoir", cf, 0.45, 0.7, -2.4, 3.5, 0.3, M.Metal, Color3.fromRGB(150, 120, 60))
	local chimney = self:cylinder(m, "Verre", cf, 0.9, 0.45, -2.4, 4.17, 0.3, M.Glass, Color3.fromRGB(230, 214, 180), {
		Transparency = 0.55,
		CastShadow = false,
	})
	self:cylinder(m, "Bague", cf, 0.1, 0.52, -2.4, 3.76, 0.3, M.Metal, Color3.fromRGB(150, 120, 60), {
		CanCollide = false,
		CanQuery = false,
	})
	local flame = self:box(
		m,
		"Flamme",
		cf,
		Vector3.new(0.14, 0.3, 0.14),
		-2.4,
		4.05,
		0.3,
		M.Neon,
		Color3.fromRGB(255, 176, 92),
		{ CanCollide = false, CastShadow = false }
	)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 170, 96)
	light.Range = 15
	light.Brightness = 1.1
	light.Shadows = true
	light.Parent = flame
	flame:AddTag("Lueur")
	Builder.keep(flame, chimney)
	self:meshSpot(m, "Registre", cf, true)
	return m, book
end

-- Grande porte à deux battants, fermée, dos au mur (+Z local), avec une plaque au-dessus.
function Builder:doubleDoor(cf: CFrame, text: string?)
	local m = self:furniture("GrandePorte")
	for _, x in { -3.85, 3.85 } do
		self:box(m, "Chambranle", cf, Vector3.new(0.6, 10.6, 0.6), x, 5.3, -0.2, M.Wood, C.BoisSombre)
	end
	self:box(m, "Chambranle", cf, Vector3.new(8.3, 0.6, 0.6), 0, 10.6, -0.2, M.Wood, C.BoisSombre)
	local brass = Color3.fromRGB(150, 120, 60)
	for _, side in { -1, 1 } do
		local x = side * 1.78
		self:box(m, "Battant", cf, Vector3.new(3.5, 10.2, 0.3), x, 5.1, -0.3, M.Wood, Color3.fromRGB(70, 48, 32))
		for _, y in { 2.8, 7.4 } do
			self:box(m, "Moulure", cf, Vector3.new(2.5, 3.6, 0.08), x, y, -0.48, M.Wood, C.BoisSombre)
		end
		self:box(m, "Poignee", cf, Vector3.new(0.2, 0.9, 0.2), side * 0.35, 4.7, -0.58, M.Metal, brass)
	end
	self:box(m, "Serrure", cf, Vector3.new(0.5, 0.7, 0.12), 0.35, 4, -0.5, M.Metal, brass)
	if text then
		local plate = self:box(m, "Plaque", cf, Vector3.new(4.6, 0.8, 0.12), 0, 11.35, -0.1, M.Metal, brass)
		local gui = Instance.new("SurfaceGui")
		gui.Name = "Inscription"
		gui.Face = Enum.NormalId.Front
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.MaxDistance = Builder.GuiDistance
		gui.PixelsPerStud = 50
		gui.LightInfluence = 1
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Text = text
		label.TextColor3 = Color3.fromRGB(40, 30, 18)
		label.TextScaled = true
		label.FontFace = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Heavy)
		label.Parent = gui
		gui.Parent = plate
		Builder.keep(plate)
	end
	self:meshSpot(m, "GrandePorte", cf, true)
	return m
end

-- Enseigne d'une porte du parloir, au-dessus de son arcade (côté grande salle, devant vers -Z
-- local) : « PORTE n » et l'état du groupe (« Etat », écrit par LobbyService : 2 / 4, départ
-- dans 12 s…). Étiquette « PorteEnseigne », attribut Porte.
function Builder:porteSign(cf: CFrame, n: number, doorHeight: number)
	local m = self:furniture("Enseigne")
	local y = doorHeight + 1.5
	self:box(m, "Cadre", cf, Vector3.new(7.2, 2.4, 0.16), 0, y, -0.08, M.Wood, C.BoisSombre)
	local board =
		self:detail(m, "Panneau", cf, Vector3.new(6.8, 2.0, 0.08), 0, y, -0.2, M.Wood, Color3.fromRGB(30, 26, 22))
	board:AddTag("PorteEnseigne")
	board:SetAttribute("Porte", n)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Ecriteau"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.MaxDistance = Builder.GuiDistance
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0.15 -- lisible dans la pénombre
	local function line(name: string, text: string, top: number, height: number, color: Color3, weight: Enum.FontWeight)
		local label = Instance.new("TextLabel")
		label.Name = name
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromScale(0.04, top)
		label.Size = UDim2.fromScale(0.92, height)
		label.Text = text
		label.TextColor3 = color
		label.TextScaled = true
		label.FontFace = Font.new("rbxasset://fonts/families/Merriweather.json", weight)
		label.Parent = gui
	end
	line("Nom", `PORTE {n}`, 0.06, 0.46, Color3.fromRGB(222, 192, 120), Enum.FontWeight.Heavy)
	line("Etat", "0 / 4", 0.56, 0.36, Color3.fromRGB(205, 205, 194), Enum.FontWeight.Regular)
	gui.Parent = board
	for _, x in { -3.75, 3.75 } do
		self:ball(m, "Clou", cf, 0.16, x, y + 0.9, -0.2, M.Metal, BRASS)
	end
	Builder.keep(board)
	self:meshSpot(m, "CadreSimple", cf * CFrame.new(0, y, -0.12), true, Vector3.new(7.3, 2.5, 0))
	return m
end

-- Zone invisible d'une alcôve du parloir (étiquette « PorteZone », attribut Porte) : y entrer,
-- c'est rejoindre le groupe de cette porte (LobbyService).
function Builder:porteZone(n: number, xa: number, za: number, xb: number, zb: number): Part
	local zone = self:part(
		self:group("Portes"),
		`Zone{n}`,
		Vector3.new(xb - xa, 9, zb - za),
		CFrame.new((xa + xb) / 2, self.base + 4.5, (za + zb) / 2),
		M.SmoothPlastic,
		Color3.new(1, 1, 1),
		{ Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }
	)
	zone:AddTag("PorteZone")
	zone:SetAttribute("Porte", n)
	return zone
end

-- Pilier carré de plâtre, socle et chapiteau de bois sombre, du sol au plafond.
function Builder:pillar(x: number, z: number, height: number)
	local m = self:furniture("Pilier")
	local cf = CFrame.new(x, 0, z)
	self:box(m, "Fut", cf, Vector3.new(1.6, height, 1.6), 0, height / 2, 0, M.Plaster, C.Platre)
	self:box(m, "Socle", cf, Vector3.new(2.1, 1.1, 2.1), 0, 0.55, 0, M.Wood, C.BoisSombre)
	self:detail(m, "Chapiteau", cf, Vector3.new(2.1, 0.7, 2.1), 0, height - 0.35, 0, M.Wood, C.BoisSombre)
	self:detail(m, "Bague", cf, Vector3.new(1.85, 0.25, 1.85), 0, height - 1, 0, M.Wood, C.BoisSombre)
	self:meshSpot(m, "Pilier", cf, true, Vector3.new(0, height, 0))
	return m
end

return Builder
