--[[
	Matériel médical autour du lit de Moui (infirmerie) : respirateur à soufflet sur son
	chariot, moniteur cardiaque, pied à perfusion, masque et tuyau annelé, fils des
	électrodes, sangles, lampe d'alarme. Logique pure (aucun require) :
	  - MapService le pose dans l'internat tel qu'il est APRÈS le réveil de Moui (tout est
	    arraché, le chariot est renversé) : Infirmerie.apply avec la dernière image de la
	    cinématique ;
	  - CinematicController en construit une copie locale (avec une lumière de cinéma et la
	    lueur de son œil) et l'anime image par image avec Shared/Cinematique.
	Les appareils sont d'abord construits en pièces simples ; Infirmerie.dress les remplace par les
	vrais modèles 3D (Infirmerie.Models, tools/gen_infirmerie.py) dès qu'ils sont chargés. Ce qui
	bouge ou s'allume (écran, aiguille, voyant, cloche, gyrophare, câbles) reste en pièces.
	Tout est décoratif et sans collision : Moui et les joueurs passent au travers.

	Repère du lit (Cinematique.Origin) : X vers la droite de Moui couché (l'ouest), -Z vers
	le pied du lit (le sud), sol à Y = 0. Un sous-ensemble (chariot, pied, masque...) se
	construit dans son propre repère, devant vers -Z, puis se pose avec un CFrame.
]]

local Infirmerie = {}

local M = Enum.Material
local CYLINDER = Enum.PartType.Cylinder
local BALL = Enum.PartType.Ball

local C = {
	Email = Color3.fromRGB(176, 172, 156), -- émail crème sale
	Beige = Color3.fromRGB(146, 138, 116), -- boîtier du moniteur
	Metal = Color3.fromRGB(128, 130, 132),
	MetalSombre = Color3.fromRGB(58, 60, 62),
	Fonte = Color3.fromRGB(34, 34, 36),
	Caoutchouc = Color3.fromRGB(40, 36, 32),
	Vitre = Color3.fromRGB(150, 176, 180),
	Papier = Color3.fromRGB(196, 186, 160),
	Masque = Color3.fromRGB(176, 206, 192),
	Tuyau = Color3.fromRGB(44, 43, 43), -- caoutchouc noir
	Perfusion = Color3.fromRGB(214, 214, 200),
	Poche = Color3.fromRGB(206, 200, 168),
	Cuir = Color3.fromRGB(62, 40, 26),
	Rouge = Color3.fromRGB(255, 46, 30),
	RougeEteint = Color3.fromRGB(70, 16, 14),
	Ecran = Color3.fromRGB(6, 12, 9),
	Trace = Color3.fromRGB(96, 255, 140),
	Spo2 = Color3.fromRGB(110, 210, 255),
	Alerte = Color3.fromRGB(255, 70, 52),
	Lumiere = Color3.fromRGB(196, 214, 232), -- lumière froide de la cinématique
	Oeil = Color3.fromRGB(255, 168, 60),
}
Infirmerie.Colors = C

-- Géométrie partagée avec Shared/Cinematique (pivots, points d'attache).
Infirmerie.Cart = {
	HalfWidth = 0.9, -- il bascule autour de l'arête du bas, côté +X de son repère
	Outlet = CFrame.new(-0.45, 2.75, -0.92), -- sortie du tuyau (vers -Z de son repère)
	Gauge = Vector3.new(0.3, 2.4, -0.805), -- pivot de l'aiguille
	Lamp = Vector3.new(0.58, 2.72, -0.79), -- voyant
	Glass = Vector3.new(0, 4.27, 0), -- centre de la cloche en verre
}
Infirmerie.Pole = {
	Hinge = Vector3.new(-0.68, 0, 0), -- il bascule autour du bout de ses pieds (côté -X)
	Hook = Vector3.new(0.43, 6.36, 0), -- crochet du flacon
}
Infirmerie.Bag = { Outlet = Vector3.new(0, -1.16, 0) } -- bas du flacon (repère du crochet)
Infirmerie.Monitor = { Connector = Vector3.new(0.9, 4.3, -0.05) }
Infirmerie.Mask = { Inlet = CFrame.new(0, -0.12, -0.56) } -- raccord du tuyau (vers -Z)
-- Vrais modèles 3D (assets/models/decor) : à copier chez les clients (ModelService).
Infirmerie.Models = {
	"Respirateur",
	"Soufflet",
	"Moniteur",
	"PiedPerfusion",
	"FlaconPerfusion",
	"MasqueRespirateur",
	"Sangle",
	"SangleBout",
	"BoucleSangle",
	"Electrode",
	"LampeAlarme",
}

-- Comme CFrame.lookAt de Roblox (celui de Lune, qui fait tourner les tests, ne regarde pas
-- dans la bonne direction) : X à droite, Y en haut, regarde vers -Z.
local function lookAt(from: Vector3, to: Vector3, up: Vector3?): CFrame
	local look = (to - from).Unit
	local right = look:Cross(up or Vector3.yAxis).Unit
	return CFrame.fromMatrix(from, right, right:Cross(look))
end

-- Place de chaque appareil dans le repère du lit (avant le réveil).
Infirmerie.Layout = {
	Cart = CFrame.new(4.3, 0, 3) * CFrame.Angles(0, math.rad(90), 0), -- devant tourné vers le lit
	Pole = CFrame.new(-3.4, 0, 4.9),
	Monitor = CFrame.new(-4.2, 0, 3.4) * CFrame.Angles(0, math.rad(-63), 0),
	Alarm = CFrame.new(-2.2, 9.4, 5.7), -- au mur nord, au-dessus de la tête du lit
	Key = CFrame.new(0.3, 11.5, 0.5) * CFrame.Angles(math.rad(-90), 0, 0), -- lumière de cinéma
}
Infirmerie.Bellows = { Bottom = 3.18, Min = 0.8, Max = 1.95, Rings = 9 } -- soufflet (hauteur)
Infirmerie.Trace = 64 -- points de la courbe du moniteur
Infirmerie.Segments = { Hose = 40, Wire = 12, Line = 12, Strap = 9 } -- (Strap = Cinematique.StrapSegments)

local ROT_Z = CFrame.Angles(0, 0, math.pi / 2) -- cylindre vertical (son axe est X)
local ROT_Y = CFrame.Angles(0, math.pi / 2, 0) -- cylindre dans l'axe Z

export type Group = { parts: { BasePart }, rel: { CFrame }, at: CFrame? } -- at : dernière place posée
export type Strap = { links: { CFrame }, len: number }
export type Set = {
	model: Model,
	origin: CFrame,
	cart: Group,
	rings: { BasePart },
	bellows: BasePart?, -- le soufflet d'un seul bloc (vrai modèle), à la place des anneaux
	needle: BasePart,
	lamp: BasePart,
	glass: BasePart,
	pole: Group,
	bag: Group,
	monitor: Group,
	mask: Group,
	hose: { BasePart },
	wires: { { BasePart } },
	pads: { BasePart },
	line: { BasePart },
	straps: { { BasePart } }, -- maillons de chaque moitié de sangle
	traceColor: Color3?, -- couleur de la courbe déjà mise
	strapsDone: any?, -- dernières positions posées (Infirmerie.apply)
	buckles: { BasePart },
	shards: { BasePart },
	alarm: BasePart,
	alarmLight: PointLight,
	screenLight: SurfaceLight,
	dots: { Frame },
	rate: TextLabel,
	spo2: TextLabel,
	warn: TextLabel,
	key: SpotLight?,
	fill: SpotLight?, -- appoint, différent à chaque plan
	eye: BasePart?,
	eyeLight: PointLight?,
}

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	material: Enum.Material,
	color: Color3,
	props: { [string]: any }?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Size = size
	p.CFrame = cf
	p.Material = material
	p.Color = color
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props then
		for key, value in props do
			(p :: any)[key] = value
		end
	end
	p.Parent = parent
	return p
end

local function newGroup(): Group
	return { parts = {}, rel = {} }
end

-- Pièce d'un sous-ensemble, construite dans son repère (rel).
local function gpart(
	g: Group,
	parent: Instance,
	name: string,
	size: Vector3,
	rel: CFrame,
	material: Enum.Material,
	color: Color3,
	props: { [string]: any }?
): Part
	local p = part(parent, name, size, rel, material, color, props)
	table.insert(g.parts, p)
	table.insert(g.rel, rel)
	return p
end

local function place(g: Group, cf: CFrame)
	if g.at == cf then
		return -- déjà là
	end
	g.at = cf
	for i, p in g.parts do
		p.CFrame = cf * g.rel[i]
	end
end

local function model(parent: Instance, name: string): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent
	return m
end

---------------------------------------------------------------------------------------
-- Construction

local function buildCart(set: any, parent: Instance)
	local m = model(parent, "Respirateur")
	local g = newGroup()
	for _, x in { -0.7, 0.7 } do
		for _, z in { -0.55, 0.55 } do
			gpart(g, m, "Roulette", Vector3.new(0.2, 0.45, 0.45), CFrame.new(x, 0.225, z), M.Plastic, C.Fonte, {
				Shape = CYLINDER,
			})
			gpart(g, m, "Fourche", Vector3.new(0.3, 0.2, 0.3), CFrame.new(x, 0.5, z), M.Metal, C.MetalSombre)
		end
	end
	gpart(g, m, "Plateau", Vector3.new(1.8, 0.2, 1.5), CFrame.new(0, 0.65, 0), M.Metal, C.MetalSombre)
	gpart(g, m, "Caisson", Vector3.new(1.7, 2.25, 1.4), CFrame.new(0, 1.875, 0), M.Metal, C.Email)
	gpart(g, m, "Panneau", Vector3.new(1.4, 0.95, 0.05), CFrame.new(0, 2.35, -0.72), M.SmoothPlastic, C.Fonte)
	gpart(
		g,
		m,
		"Cadran",
		Vector3.new(0.05, 0.55, 0.55),
		CFrame.new(0.3, 2.4, -0.76) * ROT_Y,
		M.SmoothPlastic,
		C.Papier,
		{
			Shape = CYLINDER,
		}
	)
	for _, x in { -0.4, -0.15 } do
		gpart(g, m, "Bouton", Vector3.new(0.1, 0.16, 0.16), CFrame.new(x, 2.15, -0.78) * ROT_Y, M.Metal, C.Metal, {
			Shape = CYLINDER,
		})
	end
	gpart(g, m, "Etiquette", Vector3.new(0.9, 0.2, 0.02), CFrame.new(0, 2.95, -0.71), M.SmoothPlastic, C.Papier)
	gpart(g, m, "Sortie", Vector3.new(0.34, 0.24, 0.24), CFrame.new(-0.45, 2.75, -0.82) * ROT_Y, M.Metal, C.Metal, {
		Shape = CYLINDER,
	})
	gpart(g, m, "Dessus", Vector3.new(1.8, 0.12, 1.5), CFrame.new(0, 3.06, 0), M.Metal, C.MetalSombre)
	local glass = gpart(
		g,
		m,
		"Cloche",
		Vector3.new(2.3, 1.25, 1.25),
		CFrame.new(Infirmerie.Cart.Glass) * ROT_Z,
		M.Glass,
		C.Vitre,
		{
			Shape = CYLINDER,
			Transparency = 0.62,
			CastShadow = false,
		}
	)
	gpart(g, m, "Couvercle", Vector3.new(0.14, 1.35, 1.35), CFrame.new(0, 5.49, 0) * ROT_Z, M.Metal, C.MetalSombre, {
		Shape = CYLINDER,
	})
	gpart(g, m, "Poignee", Vector3.new(1.4, 0.1, 0.1), CFrame.new(0, 3.42, 0.82), M.Metal, C.Metal)
	for _, x in { -0.65, 0.65 } do
		gpart(g, m, "Montant", Vector3.new(0.08, 0.42, 0.08), CFrame.new(x, 3.25, 0.8), M.Metal, C.Metal)
	end
	set.cart = g
	set.glass = glass
	-- Animés à part, dans le repère du chariot : soufflet, aiguille, voyant.
	set.rings = {}
	local b = Infirmerie.Bellows
	for i = 1, b.Rings do
		local last = i == b.Rings
		local d = if last then 1 elseif i % 2 == 0 then 0.84 else 1.06
		table.insert(
			set.rings,
			part(
				m,
				if last then "Piston" else "Soufflet",
				Vector3.new(if last then 0.1 else 0.13, d, d),
				CFrame.new(),
				M.Rubber,
				if last then C.MetalSombre else C.Caoutchouc,
				{
					Shape = CYLINDER,
				}
			)
		)
	end
	set.needle = part(m, "Aiguille", Vector3.new(0.03, 0.22, 0.02), CFrame.new(), M.SmoothPlastic, C.Rouge)
	set.lamp = part(m, "Voyant", Vector3.new(0.13, 0.13, 0.13), CFrame.new(), M.Glass, C.RougeEteint, {
		Shape = BALL,
		CastShadow = false,
	})
end

local function buildPole(set: any, parent: Instance)
	local m = model(parent, "PiedPerfusion")
	local g = newGroup()
	for k = 0, 3 do
		local yaw = CFrame.Angles(0, math.rad(45 + k * 90), 0)
		gpart(g, m, "Pied", Vector3.new(0.9, 0.08, 0.12), yaw * CFrame.new(0.45, 0.12, 0), M.Metal, C.Metal)
		gpart(g, m, "Roulette", Vector3.new(0.16, 0.16, 0.16), yaw * CFrame.new(0.85, 0.08, 0), M.Plastic, C.Fonte, {
			Shape = BALL,
		})
	end
	gpart(g, m, "Tige", Vector3.new(0.1, 6.4, 0.1), CFrame.new(0, 3.3, 0), M.Metal, C.Metal)
	gpart(g, m, "Potence", Vector3.new(0.85, 0.06, 0.06), CFrame.new(0, 6.48, 0), M.Metal, C.Metal)
	for _, x in { -0.38, 0.38 } do
		gpart(g, m, "Crochet", Vector3.new(0.04, 0.16, 0.04), CFrame.new(x, 6.42, 0), M.Metal, C.Metal)
	end
	set.pole = g
	-- La poche pend au crochet (repère du crochet).
	local bag = newGroup()
	gpart(bag, m, "Poche", Vector3.new(0.5, 0.8, 0.16), CFrame.new(0, -0.45, 0), M.SmoothPlastic, C.Poche, {
		Transparency = 0.3,
	})
	gpart(
		bag,
		m,
		"Liquide",
		Vector3.new(0.42, 0.38, 0.1),
		CFrame.new(0, -0.62, 0),
		M.SmoothPlastic,
		Color3.fromRGB(196, 168, 74),
		{
			Transparency = 0.25,
		}
	)
	gpart(bag, m, "Chambre", Vector3.new(0.12, 0.3, 0.12), CFrame.new(0, -1, 0), M.SmoothPlastic, C.Perfusion, {
		Transparency = 0.35,
	})
	set.bag = bag
end

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.BorderSizePixel = 0
	l.FontFace = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Bold)
	l.TextScaled = false
	for key, value in props do
		(l :: any)[key] = value
	end
	l.Parent = parent
	return l
end

local function buildMonitor(set: any, parent: Instance)
	local m = model(parent, "Moniteur")
	local g = newGroup()
	for _, yaw in { 45, -45 } do
		local r = CFrame.Angles(0, math.rad(yaw), 0)
		gpart(g, m, "Pied", Vector3.new(1.3, 0.1, 0.2), r * CFrame.new(0, 0.25, 0), M.Metal, C.MetalSombre)
		for _, x in { -0.62, 0.62 } do
			gpart(g, m, "Roulette", Vector3.new(0.16, 0.16, 0.16), r * CFrame.new(x, 0.12, 0), M.Plastic, C.Fonte, {
				Shape = BALL,
			})
		end
	end
	gpart(g, m, "Tige", Vector3.new(0.14, 3.9, 0.14), CFrame.new(0, 2.2, 0), M.Metal, C.Metal)
	gpart(g, m, "Boitier", Vector3.new(1.7, 1.3, 0.85), CFrame.new(0, 4.75, 0.05), M.SmoothPlastic, C.Beige)
	gpart(g, m, "Tube", Vector3.new(1.2, 1, 0.55), CFrame.new(0, 4.75, 0.7), M.SmoothPlastic, C.Beige)
	gpart(g, m, "Cadre", Vector3.new(1.45, 1.05, 0.04), CFrame.new(0, 4.8, -0.38), M.SmoothPlastic, C.Fonte)
	local screen =
		gpart(g, m, "Ecran", Vector3.new(1.25, 0.88, 0.02), CFrame.new(0, 4.82, -0.41), M.SmoothPlastic, C.Ecran, {
			CastShadow = false,
		})
	for i = 0, 2 do
		gpart(
			g,
			m,
			"Bouton",
			Vector3.new(0.06, 0.12, 0.12),
			CFrame.new(-0.5 + i * 0.22, 4.2, -0.4) * ROT_Y,
			M.Metal,
			C.Metal,
			{
				Shape = CYLINDER,
			}
		)
	end
	gpart(g, m, "Prise", Vector3.new(0.2, 0.3, 0.3), CFrame.new(0.9, 4.3, -0.05), M.SmoothPlastic, C.Fonte)
	set.monitor = g

	local light = Instance.new("SurfaceLight")
	light.Face = Enum.NormalId.Front
	light.Color = C.Trace
	light.Range = 6
	light.Angle = 120
	light.Brightness = 0.6
	light.Parent = screen
	set.screenLight = light

	local gui = Instance.new("SurfaceGui")
	gui.Name = "Affichage"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 200
	gui.LightInfluence = 0
	gui.Brightness = 1.4
	gui.Parent = screen
	-- Grille discrète, puis la courbe (64 points) à gauche et les chiffres à droite.
	for i = 1, 3 do
		local line = Instance.new("Frame")
		line.BorderSizePixel = 0
		line.BackgroundColor3 = C.Trace
		line.BackgroundTransparency = 0.88
		line.Position = UDim2.fromScale(0.03, i / 4)
		line.Size = UDim2.new(0.68, 0, 0, 1)
		line.Parent = gui
	end
	set.dots = {}
	for _ = 1, Infirmerie.Trace do
		local dot = Instance.new("Frame")
		dot.BorderSizePixel = 0
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Size = UDim2.fromOffset(4, 4)
		dot.BackgroundColor3 = C.Trace
		dot.Parent = gui
		table.insert(set.dots, dot)
	end
	label(gui, {
		Text = "FC",
		TextColor3 = C.Trace,
		TextSize = 14,
		Position = UDim2.fromScale(0.75, 0.08),
		Size = UDim2.fromScale(0.2, 0.1),
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	set.rate = label(gui, {
		Text = "--",
		TextColor3 = C.Trace,
		TextSize = 40,
		Position = UDim2.fromScale(0.74, 0.16),
		Size = UDim2.fromScale(0.24, 0.3),
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	label(gui, {
		Text = "SpO2",
		TextColor3 = C.Spo2,
		TextSize = 14,
		Position = UDim2.fromScale(0.75, 0.5),
		Size = UDim2.fromScale(0.2, 0.1),
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	set.spo2 = label(gui, {
		Text = "--",
		TextColor3 = C.Spo2,
		TextSize = 30,
		Position = UDim2.fromScale(0.74, 0.58),
		Size = UDim2.fromScale(0.24, 0.24),
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	set.warn = label(gui, {
		Text = "ÉLECTRODES DÉBRANCHÉES",
		TextColor3 = C.Alerte,
		TextSize = 15,
		Position = UDim2.fromScale(0.03, 0.84),
		Size = UDim2.fromScale(0.7, 0.12),
		TextXAlignment = Enum.TextXAlignment.Left,
		Visible = false,
	})
end

local function buildMask(set: any, parent: Instance)
	local m = model(parent, "Masque")
	local g = newGroup()
	gpart(g, m, "Coque", Vector3.new(0.62, 0.55, 0.44), CFrame.new(), M.SmoothPlastic, C.Masque, {
		Shape = BALL,
		Transparency = 0.25,
	})
	gpart(g, m, "Coude", Vector3.new(0.36, 0.2, 0.2), CFrame.new(0, -0.08, -0.32) * ROT_Y, M.SmoothPlastic, C.Tuyau, {
		Shape = CYLINDER,
	})
	for _, side in { -1, 1 } do
		gpart(
			g,
			m,
			"Elastique",
			Vector3.new(0.04, 0.06, 0.7),
			CFrame.new(side * 0.3, 0.03, 0.3) * CFrame.Angles(0, math.rad(side * 18), 0),
			M.Fabric,
			C.Fonte
		)
	end
	set.mask = g
end

local function chain(
	parent: Instance,
	name: string,
	count: number,
	size: Vector3,
	color: Color3,
	props: { [string]: any }?
): { BasePart }
	local list: { BasePart } = {}
	for _ = 1, count do
		table.insert(list, part(parent, name, size, CFrame.new(), M.SmoothPlastic, color, props))
	end
	return list
end

--[[
	Construit le matériel dans `parent`, posé dans le repère du lit `origin`.
	cinematic : ajoute la lumière de cinéma et la lueur de l'œil de Moui (copie locale).
	Les pièces sont à leur place après Infirmerie.apply.
]]
function Infirmerie.build(parent: Instance, origin: CFrame, cinematic: boolean): Set
	local root = model(parent, "MaterielMedical")
	local set: any = { model = root, origin = origin }
	buildCart(set, root)
	buildPole(set, root)
	buildMonitor(set, root)
	buildMask(set, root)

	local cables = model(root, "Cables")
	set.hose = {}
	for i = 1, Infirmerie.Segments.Hose do -- annelé : un gros anneau, un petit
		local d = if i % 2 == 0 then 0.27 else 0.2
		local size = Vector3.new(0.3, d, d)
		table.insert(
			set.hose,
			part(cables, "Tuyau", size, CFrame.new(), M.SmoothPlastic, C.Tuyau, { Shape = CYLINDER })
		)
	end
	set.wires = {}
	set.pads = {}
	for _, color in { Color3.fromRGB(170, 40, 34), Color3.fromRGB(200, 170, 40), Color3.fromRGB(50, 130, 60) } do
		table.insert(set.wires, chain(cables, "Fil", Infirmerie.Segments.Wire, Vector3.new(0.3, 0.05, 0.05), color))
		table.insert(
			set.pads,
			part(
				cables,
				"Electrode",
				Vector3.new(0.04, 0.24, 0.24),
				CFrame.new(),
				M.SmoothPlastic,
				C.Papier,
				{ Shape = CYLINDER }
			)
		)
	end
	set.line = chain(cables, "Tubulure", Infirmerie.Segments.Line, Vector3.new(0.3, 0.045, 0.045), C.Perfusion, {
		Transparency = 0.4,
	})

	local straps = model(root, "Sangles")
	set.straps = {}
	for i = 1, 4 do
		set.straps[i] = {}
		for k = 1, Infirmerie.Segments.Strap do
			local size = Vector3.new(0.5, 0.07, 0.42)
			set.straps[i][k] = part(straps, "Sangle", size, CFrame.new(), M.Leather, C.Cuir)
		end
	end
	set.buckles = {}
	for _ = 1, 2 do
		table.insert(set.buckles, part(straps, "Boucle", Vector3.new(0.3, 0.1, 0.36), CFrame.new(), M.Metal, C.Metal))
	end

	local shards = model(root, "Eclats")
	set.shards = {}
	for i = 1, 10 do
		local s = 0.14 + (i % 3) * 0.06
		table.insert(
			set.shards,
			part(shards, "Eclat", Vector3.new(s + 0.08, 0.03, s), CFrame.new(), M.Glass, C.Vitre, {
				Transparency = 1,
				CastShadow = false,
			})
		)
	end

	-- Lampe d'alarme rouge au mur nord.
	local alarm = model(root, "Alarme")
	local at = origin * Infirmerie.Layout.Alarm
	part(alarm, "Socle", Vector3.new(0.9, 0.35, 0.3), at * CFrame.new(0, 0, 0.1), M.Metal, C.MetalSombre)
	local dome = part(
		alarm,
		"Gyrophare",
		Vector3.new(0.62, 0.62, 0.62),
		at * CFrame.new(0, -0.05, -0.15),
		M.Glass,
		C.RougeEteint,
		{
			Shape = BALL,
			CastShadow = false,
		}
	)
	dome:AddTag("Alarme")
	local alarmLight = Instance.new("PointLight")
	alarmLight.Color = C.Rouge
	alarmLight.Range = 24
	alarmLight.Brightness = 0
	alarmLight.Shadows = true
	alarmLight.Enabled = false
	alarmLight.Parent = dome
	set.alarm = dome
	set.alarmLight = alarmLight

	if cinematic then
		local keyPart = part(
			root,
			"LumiereCinema",
			Vector3.new(0.2, 0.2, 0.2),
			origin * Infirmerie.Layout.Key,
			M.SmoothPlastic,
			C.Fonte,
			{
				Transparency = 1,
				CastShadow = false,
			}
		)
		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Front
		spot.Color = C.Lumiere
		spot.Angle = 78
		spot.Range = 18
		spot.Brightness = 2.2
		spot.Shadows = true
		spot.Parent = keyPart
		set.key = spot
		local fillPart = part(root, "LumiereAppoint", Vector3.new(0.2, 0.2, 0.2), origin, M.SmoothPlastic, C.Fonte, {
			Transparency = 1,
			CastShadow = false,
		})
		local fill = Instance.new("SpotLight")
		fill.Face = Enum.NormalId.Front
		fill.Color = Color3.fromRGB(176, 196, 222)
		fill.Angle = 50
		fill.Range = 16
		fill.Brightness = 0
		fill.Shadows = true
		fill.Parent = fillPart
		set.fill = fill
		local eye = part(root, "LueurOeil", Vector3.new(0.1, 0.1, 0.1), origin, M.SmoothPlastic, C.Fonte, {
			Transparency = 1,
			CastShadow = false,
		})
		local glow = Instance.new("PointLight")
		glow.Color = C.Oeil
		glow.Range = 2.4
		glow.Brightness = 0
		glow.Shadows = false
		glow.Parent = eye
		set.eye = eye
		set.eyeLight = glow
	end
	return set :: Set
end

---------------------------------------------------------------------------------------
-- Vrais modèles 3D

-- Pièces d'un modèle, rangées dans `parent` ; leur CFrame est celui du repère de l'appareil.
local function take(source: Instance?, parent: Instance): { BasePart }?
	if not source then
		return nil
	end
	local list: { BasePart } = {}
	for _, d in source:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(list, d)
		end
	end
	for _, p in list do
		p.Parent = parent
	end
	return if #list > 0 then list else nil
end

-- Remplace les pièces simples d'un sous-ensemble, sauf celle qui s'appelle `keep`.
local function swap(g: Group, list: { BasePart }?, keep: string?)
	if not list then
		return
	end
	local parts, rel = {}, {}
	for i, p in g.parts do
		if p.Name == keep then
			table.insert(parts, p)
			table.insert(rel, g.rel[i])
		else
			p:Destroy()
		end
	end
	for _, p in list do
		table.insert(parts, p)
		table.insert(rel, p.CFrame)
	end
	g.parts, g.rel, g.at = parts, rel, nil
end

--[[
	Remplace les pièces simples par les vrais modèles : `get(nom)` renvoie une copie du modèle
	(pièces dans le repère de l'appareil, à l'origine du monde), ou nil : les pièces simples restent.
	Refaire Infirmerie.apply ensuite.
]]
function Infirmerie.dress(set: Set, get: (string) -> Instance?)
	local root = set.model
	local function home(name: string): Instance
		return root:FindFirstChild(name) or root
	end
	swap(set.cart, take(get("Respirateur"), home("Respirateur")), "Cloche")
	swap(set.pole, take(get("PiedPerfusion"), home("PiedPerfusion")))
	swap(set.bag, take(get("FlaconPerfusion"), home("PiedPerfusion")))
	swap(set.monitor, take(get("Moniteur"), home("Moniteur")), "Ecran")
	swap(set.mask, take(get("MasqueRespirateur"), home("Masque")))
	local bellows = take(get("Soufflet"), home("Respirateur"))
	if bellows then
		for _, ring in set.rings do
			ring:Destroy()
		end
		set.rings = {}
		set.bellows = bellows[1]
	end
	for i in set.pads do
		local pad = take(get("Electrode"), home("Cables"))
		if pad then
			set.pads[i]:Destroy()
			set.pads[i] = pad[1]
		end
	end
	set.strapsDone = nil
	for _, links in set.straps do
		for k in links do
			local link = take(get(if k == #links then "SangleBout" else "Sangle"), home("Sangles"))
			if link then
				links[k]:Destroy()
				links[k] = link[1]
			end
		end
	end
	for i in set.buckles do
		local buckle = take(get("BoucleSangle"), home("Sangles"))
		if buckle then
			set.buckles[i]:Destroy()
			set.buckles[i] = buckle[1]
		end
	end
	local alarm = home("Alarme")
	local lamp = take(get("LampeAlarme"), alarm)
	if lamp then
		local base = alarm:FindFirstChild("Socle")
		if base then
			base:Destroy()
		end
		for _, p in lamp do
			p.CFrame = set.origin * Infirmerie.Layout.Alarm * p.CFrame
		end
	end
end

---------------------------------------------------------------------------------------
-- Mise en place d'une image de la cinématique

local function along(a: Vector3, b: Vector3): CFrame
	local dir = b - a
	local up = if math.abs(dir.Unit.Y) > 0.98 then Vector3.xAxis else Vector3.yAxis
	return lookAt((a + b) / 2, b, up) * ROT_Y -- l'axe X de la pièce suit le segment
end

--[[
	Courbe d'un câble souple entre a (sortant dans la direction da) et b (sortant dans la
	direction db), qui pend sous son poids et ne passe pas sous le sol (rayon `radius`).
	Renvoie count + 1 points.
]]
function Infirmerie.curve(
	a: Vector3,
	da: Vector3,
	b: Vector3,
	db: Vector3,
	slack: number,
	count: number,
	radius: number
): { Vector3 }
	local dist = (b - a).Magnitude
	local k = math.max(0.3, dist * 0.35)
	local sag = Vector3.new(0, -(slack + dist * 0.25), 0)
	local p0, p1, p2, p3 = a, a + da * k + sag, b + db * k + sag, b
	local points = {}
	for i = 0, count do
		local t = i / count
		local u = 1 - t
		local p = p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t)
		if p.Y < radius then
			p = Vector3.new(p.X, radius, p.Z)
		end
		table.insert(points, p)
	end
	return points
end

local function lay(segments: { BasePart }, points: { Vector3 })
	for i, seg in segments do
		local a, b = points[i], points[i + 1]
		local len = (b - a).Magnitude
		if len < 1e-3 then
			b = a + Vector3.new(0, 0, 1e-3)
			len = 1e-3
		end
		local size = seg.Size
		local long = len + math.min(size.Y * 0.6, len * 0.35)
		if math.abs(size.X - long) > 0.01 then -- (redimensionner une pièce coûte cher)
			seg.Size = Vector3.new(long, size.Y, size.Z)
		end
		seg.CFrame = along(a, b)
	end
end

--[[
	Pose tout le matériel pour une image `f` de Shared/Cinematique (positions dans le repère
	du lit) : chariot, soufflet, pied, poche, masque, câbles, sangles, éclats, écran,
	lumières.
]]
function Infirmerie.apply(set: Set, f: any)
	local o = set.origin
	local cart = o * f.cart
	place(set.cart, cart)
	local b = Infirmerie.Bellows
	local height = b.Min + (b.Max - b.Min) * (1 - f.bellows)
	for i, ring in set.rings do
		local y = b.Bottom + height * (i - 1) / (#set.rings - 1)
		ring.CFrame = cart * CFrame.new(0, y, 0) * ROT_Z
	end
	local bellows = set.bellows
	if bellows then
		bellows.Size = Vector3.new(bellows.Size.X, height + 0.1, bellows.Size.Z)
		bellows.CFrame = cart * CFrame.new(0, b.Bottom + (height + 0.1) / 2, 0)
	end
	set.needle.CFrame = cart
		* CFrame.new(Infirmerie.Cart.Gauge)
		* CFrame.Angles(0, 0, math.rad(110 - 220 * f.needle))
		* CFrame.new(0, 0.08, 0)
	set.lamp.CFrame = cart * CFrame.new(Infirmerie.Cart.Lamp)
	set.lamp.Material = if f.lamp then M.Neon else M.Glass
	set.lamp.Color = if f.lamp then C.Rouge else C.RougeEteint
	set.glass.Transparency = if f.glass then 0.62 else 1

	local pole = o * f.pole
	place(set.pole, pole)
	local hook = pole * Infirmerie.Pole.Hook
	local bag = CFrame.new(hook) * pole.Rotation:Lerp(CFrame.identity, 0.7) -- la poche pend presque droite
	place(set.bag, bag)
	place(set.monitor, o * Infirmerie.Layout.Monitor)

	local mask = o * f.mask
	place(set.mask, mask)
	local outlet = cart * Infirmerie.Cart.Outlet
	local inlet = mask * Infirmerie.Mask.Inlet
	lay(
		set.hose,
		Infirmerie.curve(outlet.Position, outlet.LookVector, inlet.Position, inlet.LookVector, 0.3, #set.hose, 0.13)
	)

	local monitor = o * Infirmerie.Layout.Monitor
	local connector = monitor * Infirmerie.Monitor.Connector
	local out = monitor.RightVector
	for i, wire in set.wires do
		local pad = o * f.pads[i]
		set.pads[i].CFrame = pad
		local jack = connector + monitor.UpVector * 0.1 * (i - 2)
		local post = pad * Vector3.new(0.09, 0.15, 0)
		lay(wire, Infirmerie.curve(jack, out, post, pad.UpVector, 0.6, #wire, 0.03))
	end
	local bottom = bag * Infirmerie.Bag.Outlet
	local lineEnd = o * f.lineEnd
	lay(set.line, Infirmerie.curve(bottom, -Vector3.yAxis, lineEnd, Vector3.yAxis * 0.2, 0.4, #set.line, 0.03))

	for i, s in if f.straps == set.strapsDone then {} else f.straps do
		for k, link in set.straps[i] do
			if math.abs(link.Size.X - s.len - 0.05) > 1e-3 then
				link.Size = Vector3.new(s.len + 0.05, link.Size.Y, link.Size.Z)
			end
			link.CFrame = o * s.links[k]
		end
		local buckle = set.buckles[(i + 1) // 2]
		if i % 2 == 1 and buckle then
			buckle.CFrame = o * s.links[#s.links] * CFrame.new(0, 0.05, 0)
		end
	end
	set.strapsDone = f.straps
	for i, shard in set.shards do
		local cf = f.shards and f.shards[i]
		if cf then
			shard.CFrame = o * cf
			shard.Transparency = 0.35
		else
			shard.Transparency = 1
		end
	end

	-- Moniteur : courbe, chiffres, alerte.
	local trace = f.trace :: { number }
	local color = if f.warn then C.Alerte else C.Trace
	for i, dot in set.dots do
		local u = (i - 1) / (#set.dots - 1)
		dot.Position = UDim2.fromScale(0.03 + u * 0.68, 0.5 - (trace[i] or 0) * 0.3)
	end
	if set.traceColor ~= color then
		set.traceColor = color
		for _, dot in set.dots do
			dot.BackgroundColor3 = color
		end
		set.rate.TextColor3 = color
	end
	set.rate.Text = f.rate
	set.spo2.Text = f.spo2
	set.warn.Visible = f.warn and f.blink
	set.screenLight.Color = color

	local alarm = f.alarm :: number
	set.alarmLight.Enabled = alarm > 0.02
	set.alarmLight.Brightness = 2.6 * alarm
	set.alarm.Material = if alarm > 0.3 then M.Neon else M.Glass
	set.alarm.Color = C.RougeEteint:Lerp(C.Rouge, alarm)

	local fill = set.fill
	if fill then
		(fill.Parent :: BasePart).CFrame = o * f.fill
		fill.Brightness = f.fillLevel
	end
	local key = set.key
	if key then
		key.Brightness = 2.6 * f.key
		key.Enabled = f.key > 0.02
	end
	local eye, glow = set.eye, set.eyeLight
	if eye and glow and f.eye then
		eye.CFrame = o * CFrame.new(f.eye)
		glow.Brightness = 1.6 * f.eyeLevel
		glow.Enabled = f.eyeLevel > 0.02
	end
end

return Infirmerie
