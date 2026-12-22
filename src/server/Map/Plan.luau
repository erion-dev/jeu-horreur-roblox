--[[
	Plan de l'internat sur trois niveaux (référence : tableau FigJam « Moui Barley – Plan de
	l'internat », sections du rez-de-chaussée, du 1er étage et du grenier avec la coupe des
	escaliers). Données pures + Plan.build(Builder, root). Aucun require : MapService et les
	tests Lune (dev/tests/map.test.luau, nav.test.luau) s'en servent.

	Repère : X vers l'est, Z vers le sud (nord = -Z), Y vers le haut, en studs. Bâtiment de
	168 × 124. Couloirs de 12 en boucle autour du bloc central, aux deux étages.
	Niveaux (Plan.Levels) : rez-de-chaussée (sol à 0), 1er étage (sol à 13), grenier (sol à
	26, sous le toit, au-dessus du dortoir C et de l'escalier de service). Trois escaliers
	(Plan.Stairs) : le grand escalier du hall, l'escalier de service (nord-est) et celui du
	grenier ; le sol de l'étage du dessus est percé au-dessus (trémie, garde-corps).
	Pièces, murs, lumières : champ Level (1 = rez-de-chaussée si absent) ; ronde :
	{ x, z, niveau? }.
]]

local Plan = {}

Plan.Height = 12 -- hauteur sous plafond (Moui fait 8,2)
Plan.Wall = 1 -- épaisseur des murs
Plan.Band = 4 -- hauteur du soubassement peint en vert
Plan.Bounds = { -84, -62, 84, 62 } -- x1, z1, x2, z2
-- Dehors (Map/Exterieur) : dessus du terrain autour de l'internat et du parloir (les sols
-- des bâtiments et le perron sont à 0).
Plan.Terrain = -0.6
-- Façade de brique (Builder:facade) : épaisseur de la peau, hauteur du socle de pierre
-- au-dessus du terrain. Cheminées sur le toit plat : x, z, hauteur.
Plan.Facade = { Skin = 0.4, Socle = 1.8 }
Plan.Cheminees = { { -60, -48, 8 }, { 4, -50, 9 }, { -24, 40, 7 }, { 56, 14, 8 } }

-- Y = hauteur du sol ; Height = sous plafond (au grenier : murs bas, Roof = hauteur du
-- faîtage au-dessus) ; Bounds = emprise (celle du bâtiment si absente).
Plan.Levels = {
	{ Name = "RezDeChaussee", Label = "Rez-de-chaussée", Y = 0, Height = 12 },
	{ Name = "Etage", Label = "1er étage", Y = 13, Height = 12 },
	{
		Name = "Grenier",
		Label = "Grenier",
		Y = 26,
		Height = 10,
		Bounds = { 20, -62, 84, -30 },
		Roof = 8,
		Planks = true,
	},
	-- Sous la cuisine : la chaufferie (groupe électrogène) et la cave. Above = étage du dessus.
	{
		Name = "SousSol",
		Label = "Sous-sol",
		Y = -13,
		Height = 12,
		Bounds = { -8, 30, 48, 62 },
		Above = 1,
	},
}

-- Marches de tous les escaliers : 20 × 0,65 = 13, d'un sol au suivant.
Plan.Steps = 20
Plan.Rise = 0.65

--[[
	Escaliers : de l'étage From à l'étage To. X, Z = milieu du pied de la première
	contremarche ; Dir = sens de la montée ; Width ; Depth = profondeur d'une marche ;
	Rail = côté de la rampe (-1 à gauche, 1 à droite en montant) ; Bottom et Top = points au
	sol au pied et sur le palier (centres de cases de la grille de Moui) ; Railings =
	garde-corps autour de la trémie, à l'étage du dessus ({ x1, z1, x2, z2 }).
]]
Plan.Stairs = {
	{
		Name = "GrandEscalier",
		From = 1,
		To = 2,
		X = -48.5,
		Z = 54,
		Dir = "N",
		Width = 8,
		Depth = 0.85,
		Rail = -1,
		Bottom = { -48.75, 58.25 },
		Top = { -48.75, 33.75 },
		Railings = { { -52.5, 37, -52.5, 54 }, { -52.5, 54, -44.5, 54 } },
	},
	{
		Name = "EscalierService",
		From = 1,
		To = 2,
		X = 79.5,
		Z = -55,
		Dir = "S",
		Width = 8,
		Depth = 0.8,
		Rail = 1,
		Stone = true,
		Bottom = { 79.25, -58.75 },
		Top = { 79.25, -34.25 },
		Railings = { { 75.5, -55, 83.5, -55 } },
	},
	{
		Name = "EscalierGrenier",
		From = 2,
		To = 3,
		X = 72,
		Z = -39,
		Dir = "N",
		Width = 7,
		Depth = 0.8,
		Rail = 1,
		Bottom = { 72.25, -34.25 },
		Top = { 72.25, -58.75 },
		Railings = { { 68.5, -55, 68.5, -39 }, { 75.5, -55, 75.5, -39 }, { 68.5, -39, 75.5, -39 } },
	},
	{
		-- Escalier de la cave : de la cave (sous-sol) à la cuisine, trémie à l'est de la cuisine.
		Name = "EscalierCave",
		From = 4,
		To = 1,
		X = 34,
		Z = 54,
		Dir = "N",
		Width = 6,
		Depth = 0.8,
		Rail = 1,
		Stone = true,
		Bottom = { 34.25, 58.25 },
		Top = { 34.25, 35.25 },
		Railings = { { 31, 38, 31, 54 }, { 37, 38, 37, 54 }, { 31, 54, 37, 54 } },
	},
}

-- Trémie d'un escalier (trou dans le sol de l'étage du dessus) : { x1, z1, x2, z2 }.
function Plan.stairHole(s: any): { number }
	local run = Plan.Steps * s.Depth
	local x1, x2 = s.X - s.Width / 2, s.X + s.Width / 2
	if s.Dir == "N" then
		return { x1, s.Z - run, x2, s.Z }
	end
	return { x1, s.Z, x2, s.Z + run }
end

-- Emprise au sol d'un escalier (marches et rampe, qui commence une marche avant).
function Plan.stairRect(s: any): { number }
	local h = Plan.stairHole(s)
	if s.Dir == "N" then
		return { h[1], h[2], h[3], h[4] + s.Depth }
	end
	return { h[1], h[2] - s.Depth, h[3], h[4] }
end

-- Trous du sol de l'étage `level` (au-dessus des escaliers qui y montent).
function Plan.holes(level: number): { { number } }
	local list = {}
	for _, s in Plan.Stairs do
		if s.To == level then
			table.insert(list, Plan.stairHole(s))
		end
	end
	return list
end

-- Étage d'une hauteur Y (celui dont le sol est juste en dessous ; les niveaux ne sont pas
-- rangés par hauteur : le sous-sol est le 4e).
function Plan.levelAt(y: number?): number
	local value = y or 0
	local best, lowest = nil, 1
	for i, level in Plan.Levels do
		if value >= level.Y - 1.5 and (best == nil or level.Y > Plan.Levels[best].Y) then
			best = i
		end
		if level.Y < Plan.Levels[lowest].Y then
			lowest = i
		end
	end
	return best or lowest
end

-- Le plus haut point de la carte (faîtage du toit).
function Plan.top(): number
	local top = 0
	for _, level in Plan.Levels do
		top = math.max(top, level.Y + level.Height + (level.Roof or 0) + 0.5)
	end
	return top
end

-- Réglages de Moui/NavMap (sans la taille de Moui) : étages, trous, escaliers.
function Plan.navigation(): any
	local levels, stairs = {}, {}
	for i, level in Plan.Levels do
		levels[i] = { y = level.Y, bounds = level.Bounds, voids = Plan.holes(i) }
	end
	for _, s in Plan.Stairs do
		table.insert(stairs, { from = s.From, to = s.To, bottom = s.Bottom, top = s.Top, rect = Plan.stairRect(s) })
	end
	return { bounds = Plan.Bounds, levels = levels, stairs = stairs }
end

local DOOR = { Width = 7, Height = 10, Kind = "Passage" }

local function door(at: number, kind: string?, width: number?, height: number?)
	return { At = at, Kind = kind or DOOR.Kind, Width = width or DOOR.Width, Height = height or DOOR.Height }
end

-- Ajoute le champ Level aux éléments de chaque liste et les met bout à bout.
local function levels(lists: { [number]: { any } }): { any }
	local all = {}
	for level, list in lists do
		for _, item in list do
			item.Level = level
			table.insert(all, item)
		end
	end
	return all
end

-- Rect = { x1, z1, x2, z2 } ; Floor = style de sol (voir Builder).
Plan.Rooms = levels({
	{
		{ Name = "DortoirA", Label = "Dortoir A", Rect = { -84, -62, -24, -30 }, Floor = "Parquet" },
		{ Name = "Sanitaires", Label = "Sanitaires", Rect = { -24, -62, 20, -30 }, Floor = "Carrelage" },
		{ Name = "DortoirB", Label = "Dortoir B", Rect = { 20, -62, 68, -30 }, Floor = "Parquet" },
		{ Name = "EscalierService", Label = "Escalier de service", Rect = { 68, -62, 84, -30 }, Floor = "Beton" },
		{ Name = "CouloirNord", Label = "Couloir nord", Rect = { -84, -30, 84, -18 }, Floor = "Couloir" },
		{ Name = "CouloirOuest", Label = "Couloir ouest", Rect = { -84, -18, -72, 18 }, Floor = "Couloir" },
		{ Name = "CouloirEst", Label = "Couloir est", Rect = { 72, -18, 84, 18 }, Floor = "Couloir" },
		{ Name = "CouloirSud", Label = "Couloir sud", Rect = { -84, 18, 84, 30 }, Floor = "Couloir" },
		{ Name = "Refectoire", Label = "Réfectoire", Rect = { -72, -18, 36, 18 }, Floor = "Parquet" },
		{ Name = "Retenue", Label = "Salle de retenue", Rect = { 36, -18, 54, 18 }, Floor = "Beton" },
		{ Name = "Infirmerie", Label = "Infirmerie", Rect = { 54, -18, 72, 18 }, Floor = "Carrelage" },
		{ Name = "Hall", Label = "Hall d'entrée", Rect = { -84, 30, -44, 62 }, Floor = "Marbre" },
		{ Name = "Bureau", Label = "Bureau du surveillant", Rect = { -44, 30, -8, 62 }, Floor = "Moquette" },
		{ Name = "Cuisine", Label = "Cuisine", Rect = { -8, 30, 48, 62 }, Floor = "Carrelage" },
		{ Name = "ChambreFroide", Label = "Chambre froide", Rect = { 48, 30, 84, 62 }, Floor = "Tole" },
	},
	{
		{ Name = "Classe", Label = "Salle de classe", Rect = { -84, -62, -24, -30 }, Floor = "Parquet" },
		{ Name = "Douches", Label = "Douches", Rect = { -24, -62, 20, -30 }, Floor = "Carrelage" },
		{ Name = "DortoirC", Label = "Dortoir C", Rect = { 20, -62, 68, -30 }, Floor = "Parquet" },
		{
			Name = "EscalierService1",
			Label = "Escalier de service (1er)",
			Rect = { 68, -62, 84, -30 },
			Floor = "Beton",
		},
		{ Name = "CouloirNord1", Label = "Couloir nord (1er)", Rect = { -84, -30, 84, -18 }, Floor = "Couloir" },
		{ Name = "CouloirOuest1", Label = "Couloir ouest (1er)", Rect = { -84, -18, -72, 18 }, Floor = "Couloir" },
		{ Name = "CouloirEst1", Label = "Couloir est (1er)", Rect = { 72, -18, 84, 18 }, Floor = "Couloir" },
		{ Name = "CouloirSud1", Label = "Couloir sud (1er)", Rect = { -84, 18, 84, 30 }, Floor = "Couloir" },
		{ Name = "Bibliotheque", Label = "Bibliothèque", Rect = { -72, -18, 0, 18 }, Floor = "Parquet" },
		{ Name = "Chapelle", Label = "Chapelle", Rect = { 0, -18, 36, 18 }, Floor = "Pierre" },
		{ Name = "Lingerie", Label = "Lingerie", Rect = { 36, -18, 72, 18 }, Floor = "Carrelage" },
		{ Name = "Galerie", Label = "Galerie des portraits", Rect = { -84, 30, -44, 62 }, Floor = "Parquet" },
		{ Name = "BureauDirecteur", Label = "Bureau du directeur", Rect = { -44, 30, -8, 62 }, Floor = "Moquette" },
		{ Name = "Archives", Label = "Archives", Rect = { -8, 30, 48, 62 }, Floor = "Beton" },
		{
			Name = "ChambreSurveillant",
			Label = "Chambre du surveillant",
			Rect = { 48, 30, 84, 62 },
			Floor = "Moquette",
		},
	},
	{
		{ Name = "Grenier", Label = "Grenier", Rect = { 20, -62, 84, -30 }, Floor = "Plancher" },
	},
	{
		{ Name = "Chaufferie", Label = "Chaufferie", Rect = { -8, 30, 20, 62 }, Floor = "Beton" },
		{ Name = "Cave", Label = "Cave", Rect = { 20, 30, 48, 62 }, Floor = "Beton" },
	},
})

-- Murs (lignes) et leurs portes ; Doors[].At est la position le long du mur.
Plan.Walls = levels({
	{
		-- Façades
		{ From = { -84, -62 }, To = { 84, -62 } },
		{ From = { -84, 62 }, To = { 84, 62 }, Doors = { door(-64, "Sortie", 8) } },
		{ From = { -84, -62 }, To = { -84, 62 } },
		{ From = { 84, -62 }, To = { 84, 62 } },
		-- Dortoirs, sanitaires et escalier de service / couloir nord
		{ From = { -84, -30 }, To = { 84, -30 }, Doors = { door(-54), door(-2), door(52), door(74) } },
		{ From = { -24, -62 }, To = { -24, -30 } },
		{ From = { 20, -62 }, To = { 20, -30 } },
		{ From = { 68, -62 }, To = { 68, -30 } },
		-- Bloc central (réfectoire + retenue)
		{ From = { -72, -18 }, To = { 72, -18 }, Doors = { door(-40), door(10) } },
		{ From = { -72, 18 }, To = { 72, 18 }, Doors = { door(-30), door(14) } },
		{ From = { -72, -18 }, To = { -72, 18 }, Doors = { door(0) } },
		{ From = { 36, -18 }, To = { 36, 18 } },
		{ From = { 54, -18 }, To = { 54, 18 }, Doors = { door(0) } }, -- retenue / infirmerie
		{ From = { 72, -18 }, To = { 72, 18 }, Doors = { door(0) } },
		-- Couloir sud / pièces du sud
		{ From = { -84, 30 }, To = { 84, 30 }, Doors = { door(-64, nil, 10), door(-26), door(14) } },
		{ From = { -44, 30 }, To = { -44, 62 } },
		{ From = { -8, 30 }, To = { -8, 62 } },
		{ From = { 48, 30 }, To = { 48, 62 }, Doors = { door(50, "Froide") } },
	},
	{
		{ From = { -84, -62 }, To = { 84, -62 } },
		{ From = { -84, 62 }, To = { 84, 62 } },
		{ From = { -84, -62 }, To = { -84, 62 } },
		{ From = { 84, -62 }, To = { 84, 62 } },
		{ From = { -84, -30 }, To = { 84, -30 }, Doors = { door(-54), door(-2), door(44), door(76) } },
		{ From = { -24, -62 }, To = { -24, -30 } },
		{ From = { 20, -62 }, To = { 20, -30 } },
		{ From = { 68, -62 }, To = { 68, -30 } },
		{ From = { -72, -18 }, To = { 72, -18 }, Doors = { door(-40), door(18), door(54) } },
		{ From = { -72, 18 }, To = { 72, 18 }, Doors = { door(-30), door(18), door(54) } },
		{ From = { -72, -18 }, To = { -72, 18 }, Doors = { door(0) } },
		{ From = { 0, -18 }, To = { 0, 18 }, Doors = { door(8) } }, -- bibliothèque / chapelle
		{ From = { 36, -18 }, To = { 36, 18 } },
		{ From = { 72, -18 }, To = { 72, 18 }, Doors = { door(0) } },
		{ From = { -84, 30 }, To = { 84, 30 }, Doors = { door(-64, nil, 10), door(-26), door(20), door(66) } },
		{ From = { -44, 30 }, To = { -44, 62 } },
		{ From = { -8, 30 }, To = { -8, 62 }, Doors = { door(54) } }, -- bureau du directeur / archives
		{ From = { 48, 30 }, To = { 48, 62 } },
	},
	{
		-- Murs bas du grenier (le toit part de leur sommet)
		{ From = { 20, -62 }, To = { 84, -62 } },
		{ From = { 20, -30 }, To = { 84, -30 } },
		{ From = { 20, -62 }, To = { 20, -30 } },
		{ From = { 84, -62 }, To = { 84, -30 } },
	},
	{
		-- Sous-sol : chaufferie à l'ouest, cave à l'est (l'escalier arrive dans la cave).
		{ From = { -8, 30 }, To = { 48, 30 } },
		{ From = { -8, 62 }, To = { 48, 62 } },
		{ From = { -8, 30 }, To = { -8, 62 } },
		{ From = { 48, 30 }, To = { 48, 62 } },
		{ From = { 20, 30 }, To = { 20, 62 }, Doors = { door(46) } },
	},
})

local NEON = "Neon"
local BULB = "Ampoule"
local ON, BLINK, OFF = "Allumee", "Clignote", "Eteinte"

-- { x, z, Kind, State, Color?, Yaw?, Height?, Drop? } ; couleurs : voir Builder.Colors.
Plan.Lights = levels({
	{
		-- Couloir nord (néons dans le sens du couloir)
		{ -78, -24, NEON, BLINK },
		{ -60, -24, NEON, ON },
		{ -40, -24, NEON, OFF },
		{ -20, -24, NEON, ON },
		{ 0, -24, NEON, BLINK },
		{ 20, -24, NEON, OFF },
		{ 40, -24, NEON, ON },
		{ 60, -24, NEON, OFF },
		{ 78, -24, NEON, BLINK },
		-- Couloirs ouest et est
		{ -78, -6, NEON, OFF, nil, 90 },
		{ -78, 8, NEON, BLINK, nil, 90 },
		{ 78, -6, NEON, ON, nil, 90 },
		{ 78, 8, NEON, OFF, nil, 90 },
		-- Couloir sud
		{ -78, 24, NEON, ON },
		{ -60, 24, NEON, OFF },
		{ -40, 24, NEON, BLINK },
		{ -20, 24, NEON, OFF },
		{ 0, 24, NEON, ON },
		{ 20, 24, NEON, OFF },
		{ 40, 24, NEON, BLINK },
		{ 60, 24, NEON, ON },
		{ 78, 24, NEON, OFF },
		-- Dortoirs
		{ -68, -46, NEON, ON },
		{ -50, -46, NEON, BLINK },
		{ -34, -46, NEON, OFF },
		{ 36, -46, NEON, OFF },
		{ 52, -46, NEON, ON },
		{ 64, -46, NEON, BLINK },
		-- Escalier de service : une ampoule nue
		{ 72, -50, BULB, BLINK },
		-- Sanitaires (lumière verdâtre)
		{ -12, -46, NEON, BLINK, "NeonVert" },
		{ 8, -46, NEON, ON, "NeonVert" },
		-- Réfectoire
		{ -56, 0, NEON, ON },
		{ -30, 0, NEON, BLINK },
		{ -4, 0, NEON, OFF },
		{ 22, 0, NEON, ON },
		-- Retenue : une ampoule nue
		{ 45, 2, BULB, BLINK },
		{ 46, -10, BULB, OFF },
		-- Infirmerie : le néon au-dessus du lit de Moui est mort, une ampoule près de la porte
		{ 63, -11.5, NEON, OFF, nil, 90 },
		{ 66, 7, BULB, BLINK },
		-- Hall
		{ -64, 46, BULB, BLINK },
		{ -64, 36, BULB, OFF },
		-- Bureau du surveillant : plafonnier éteint (lampe de bureau allumée)
		{ -26, 44, NEON, OFF },
		-- Cuisine
		{ 4, 46, NEON, ON },
		{ 28, 46, NEON, BLINK },
		{ 40, 38, NEON, OFF },
		-- Chambre froide (lumière bleutée)
		{ 60, 40, NEON, ON, "NeonFroid" },
		{ 72, 52, NEON, BLINK, "NeonFroid" },
	},
	{
		-- Couloirs du 1er : plus sombres qu'en bas
		{ -78, -24, NEON, OFF },
		{ -54, -24, NEON, BLINK },
		{ -28, -24, NEON, OFF },
		{ -2, -24, BULB, ON },
		{ 24, -24, NEON, OFF },
		{ 50, -24, NEON, BLINK },
		{ 78, -24, BULB, OFF },
		{ -78, 0, NEON, BLINK, nil, 90 },
		{ 78, 0, NEON, OFF, nil, 90 },
		{ -78, 24, NEON, OFF },
		{ -50, 24, BULB, BLINK },
		{ -20, 24, NEON, OFF },
		{ 10, 24, NEON, ON },
		{ 40, 24, NEON, OFF },
		{ 66, 24, BULB, BLINK },
		-- Salle de classe, douches, dortoir C, escalier de service
		{ -66, -46, NEON, BLINK },
		{ -44, -46, NEON, OFF },
		{ -12, -46, NEON, OFF, "NeonVert" },
		{ 8, -46, NEON, BLINK, "NeonVert" },
		{ 36, -46, NEON, OFF },
		{ 52, -46, NEON, BLINK },
		{ 64, -46, NEON, OFF },
		{ 76, -34, BULB, BLINK },
		-- Bibliothèque : ampoules, chapelle : seulement les cierges, lingerie
		{ -54, -10, BULB, BLINK },
		{ -30, 8, BULB, OFF },
		{ -12, 0, BULB, ON },
		{ 6, 0, BULB, OFF },
		{ 46, 0, NEON, ON, "NeonVert" },
		{ 62, 0, NEON, BLINK },
		-- Galerie, bureau du directeur (sa lampe de bureau est allumée), archives, chambre
		{ -66, 40, BULB, BLINK },
		{ -66, 54, BULB, OFF },
		{ -26, 44, NEON, OFF },
		{ 6, 43, NEON, BLINK },
		{ 32, 43, NEON, OFF },
		{ 19, 55, BULB, ON },
		{ 60, 44, BULB, ON },
		{ 74, 52, BULB, OFF },
	},
	{
		-- Grenier : ampoules au bout d'un long fil, sous le faîtage
		{ 32, -46, BULB, BLINK, nil, nil, 16.8, 6 },
		{ 48, -46, BULB, OFF, nil, nil, 16.8, 6 },
		{ 62, -46, BULB, ON, nil, nil, 16.8, 6 },
		{ 80, -46, BULB, BLINK, nil, nil, 16.8, 6 },
	},
	{
		-- Sous-sol : ampoules nues (la chaudière rougeoie, le voyant du groupe électrogène luit)
		{ 2, 42, BULB, ON },
		{ 10, 54, BULB, BLINK },
		{ 30, 44, BULB, ON },
	},
})

-- Ronde de Moui : points au sol, accessibles et loin des meubles ; { x, z, niveau? }.
Plan.Patrol = {
	{ -78, -24 },
	{ -54, -24 },
	{ -28, -24 },
	{ -2, -24 },
	{ 24, -24 },
	{ 52, -24 },
	{ 78, -24 },
	{ -78, 0 },
	{ 78, 0 },
	{ -78, 24 },
	{ -50, 24 },
	{ -26, 24 },
	{ 0, 24 },
	{ 14, 24 },
	{ 40, 24 },
	{ 78, 24 },
	{ -54, -44 }, -- dortoir A
	{ -2, -44 }, -- sanitaires
	{ 52, -44 }, -- dortoir B
	{ -50, 0 }, -- réfectoire
	{ -10, 0 },
	{ 14, 0 },
	{ 45, 0 }, -- retenue
	{ -64, 44 }, -- hall
	{ -26, 42 }, -- bureau
	{ 14, 38 }, -- cuisine
	{ 64, 44 }, -- chambre froide
	{ 63, 2 }, -- infirmerie
	{ 72, -46 }, -- escalier de service
	-- 1er étage
	{ -78, -24, 2 },
	{ -40, -24, 2 },
	{ 0, -24, 2 },
	{ 40, -24, 2 },
	{ 78, -24, 2 },
	{ -78, 0, 2 },
	{ 78, 0, 2 },
	{ -78, 24, 2 },
	{ -26, 24, 2 },
	{ 20, 24, 2 },
	{ 66, 24, 2 },
	{ -52, -47, 2 }, -- salle de classe
	{ -2, -38, 2 }, -- douches
	{ 44, -44, 2 }, -- dortoir C
	{ -54, 0, 2 }, -- bibliothèque
	{ 18, 0, 2 }, -- chapelle
	{ 54, 0, 2 }, -- lingerie
	{ -66, 46, 2 }, -- galerie
	{ -26, 42, 2 }, -- bureau du directeur
	{ 19, 54, 2 }, -- archives
	{ 66, 44, 2 }, -- chambre du surveillant
	-- Grenier
	{ 36, -46, 3 },
	{ 56, -46, 3 },
	{ 79.5, -46, 3 },
	-- Sous-sol
	{ 4, 46, 4 }, -- chaufferie
	{ 28, 46, 4 }, -- cave
}

-- Places possibles des provisions (ObjectiveService en pose au hasard, en plus du sac de la
-- chambre froide) : { x, z, étage }, au sol, à l'écart des meubles.
Plan.Provisions = {
	{ 12, -3, 1 }, -- réfectoire
	{ 66, 4, 1 }, -- infirmerie
	{ 14, 52, 1 }, -- cuisine
	{ -2, -40, 2 }, -- douches
	{ 54, 3, 2 }, -- lingerie
	{ 64, 47, 2 }, -- chambre du surveillant
	{ -28, 46, 2 }, -- bureau du directeur
	{ 54, -46, 3 }, -- grenier
	{ 10, 48, 4 }, -- chaufferie
	{ 26, 50, 4 }, -- cave
}

-- Places des bouts de verre (VerreService en tire quelques-unes au hasard à chaque partie) :
-- une bande en travers des couloirs, de mur à mur ; { x, z, étage, axe de la bande }. Loin
-- des casiers.
Plan.Verres = {
	{ -45, -24, 1, "Z" }, -- couloir nord
	{ 4, -24, 1, "Z" },
	{ 40, -24, 1, "Z" },
	{ -30, 24, 1, "Z" }, -- couloir sud
	{ 18, 24, 1, "Z" },
	{ -78, 0, 1, "X" }, -- couloir ouest
	{ 78, 0, 1, "X" }, -- couloir est
	{ -45, -24, 2, "Z" }, -- 1er étage
	{ 40, -24, 2, "Z" },
	{ -30, 24, 2, "Z" },
	{ 20, 24, 2, "Z" },
	{ -78, 0, 2, "X" },
	{ 78, 0, 2, "X" },
}

-- Places possibles des piles de la lampe torche (Builder:pileSpot, PileService en pose
-- quelques-unes au hasard à chaque partie) : { x, z, étage }, au sol, à l'écart des meubles.
Plan.Piles = {
	{ -52, -42.5, 1 }, -- dortoir A
	{ 0, -42, 1 }, -- sanitaires
	{ 54, -42.5, 1 }, -- dortoir B
	{ -48, 2, 1 }, -- réfectoire
	{ 43, 3, 1 }, -- retenue
	{ -62, 46, 1 }, -- hall
	{ -24, 40, 1 }, -- bureau du surveillant
	{ 12, 36, 1 }, -- cuisine
	{ 62, 42, 1 }, -- chambre froide
	{ -50, -45.5, 2 }, -- salle de classe
	{ 16, 2, 2 }, -- chapelle
	{ -64, 48, 2 }, -- galerie
	{ 21, 52, 2 }, -- archives
	{ 38, -44, 3 }, -- grenier
	{ 4, 44, 4 }, -- chaufferie
	{ 26, 42, 4 }, -- cave
}

-- Places possibles des épingles à cheveux (Builder:pinSpot, PrisonService) : { x, z, étage },
-- au sol, là où les élèves se coiffaient et se cachaient.
Plan.Epingles = {
	{ -68.5, -52, 1 }, -- dortoir A
	{ -20, -40, 1 }, -- sanitaires
	{ 60, -46, 1 }, -- dortoir B
	{ 67, 14, 1 }, -- infirmerie
	{ -16, -46, 2 }, -- douches
	{ 44, -46, 2 }, -- dortoir C
	{ 54, 4, 2 }, -- lingerie
	{ 30, -14, 2 }, -- chapelle
	{ -30, 38, 2 }, -- bureau du directeur
	{ -30, 14, 2 }, -- bibliothèque
	{ 57, -46, 3 }, -- grenier
	{ 34, 56, 4 }, -- cave
}

-- Murs où peuvent être tracés les chiffres du coffre (Builder:chalkSpot, CoffreService) : { x, z,
-- étage, côté où il regarde, épaisseur du revêtement }, sur l'axe du mur ; une place par pièce.
Plan.Chiffres = {
	{ -24, -51.7, 1, "W" }, -- dortoir A
	{ -24, -55, 1, "E", 0.1 }, -- sanitaires (0,1 stud de faïence)
	{ 68, -37, 1, "W" }, -- dortoir B
	{ 36, 4, 1, "W" }, -- réfectoire
	{ 36, -2, 1, "E" }, -- retenue
	{ -44, 49.5, 1, "E" }, -- bureau du surveillant
	{ -24, -47, 2, "W" }, -- classe
	{ -24, -55, 2, "E", 0.1 }, -- douches
	{ 68, -36, 2, "W" }, -- dortoir C
	{ -72, -9, 2, "E" }, -- bibliothèque
	{ 0, -6, 2, "E" }, -- chapelle
	{ 36, 7, 2, "E" }, -- lingerie
	{ -84, 58.3, 2, "E" }, -- galerie des portraits
}

-- Crochets d'extincteur (Builder:extinguisherSpot, ExtincteurService) : { x, z, étage, côté où
-- il regarde }, sur l'axe d'un mur, dans un passage dégagé.
Plan.Extincteurs = {
	{ -8, -18, 1, "N" }, -- couloir nord
	{ -72, 10, 1, "W" }, -- couloir ouest
	{ 44, 30, 1, "N" }, -- couloir sud
	{ -8, 52, 1, "E" }, -- cuisine
	{ 40, -18, 2, "N" }, -- couloir nord du 1er
	{ -36, 30, 2, "N" }, -- couloir sud du 1er
	{ 72, 10, 2, "E" }, -- couloir est du 1er
	{ -8, 52, 4, "E" }, -- chaufferie
}

-- Infirmerie : centre du lit de Moui au sol (tête au nord, contre le mur). La cinématique
-- du réveil (Shared/Cinematique, même point) et le matériel médical s'y rapportent.
Plan.Infirmerie = { X = 63, Z = -11.5 }

-- Apparition des joueurs : allée du dortoir A, face à la porte (sud).
Plan.Spawns = { { -62, -46 }, { -56, -44 }, { -50, -46 }, { -44, -44 } }

-- Sols bruyants (Builder:noisyFloor, SolService) : { x, z, étage, type, lacet }. Planches qui
-- grincent dans les pièces en parquet (devant les portes des dortoirs et de la classe, dans
-- les allées), éclats de verre dans les couloirs (on peut les contourner).
Plan.Noisy = {
	{ -54, -37, 1, "Planche", 0 }, -- dortoir A, devant la porte
	{ -32, -46, 1, "Planche", 90 }, -- dortoir A, allée
	{ 53.5, -37, 1, "Planche", 0 }, -- dortoir B, devant la porte
	{ 36, -46, 1, "Planche", 90 }, -- dortoir B, allée
	{ -30, 0, 1, "Planche", 90 }, -- réfectoire, allée centrale
	{ 14, 0, 1, "Planche", 90 },
	{ -54, -36, 2, "Planche", 0 }, -- salle de classe, devant la porte
	{ 44, -37, 2, "Planche", 0 }, -- dortoir C, devant la porte
	{ -46, -11.5, 2, "Planche", 90 }, -- bibliothèque
	{ -66, 40, 2, "Planche", 0 }, -- galerie des portraits
	{ 46, -45, 3, "Planche", 90 }, -- grenier
	{ 8, -23.5, 1, "Verre", 0 }, -- couloir nord
	{ -40, 24, 1, "Verre", 30 }, -- couloir sud
	{ 78, -4, 1, "Verre", 15 }, -- couloir est
	{ -76, 4, 1, "Verre", 60 }, -- couloir ouest
	{ -30, -23, 2, "Verre", 45 }, -- couloir nord du 1er
	{ 30, 24, 2, "Verre", 10 }, -- couloir sud du 1er
	{ 78, 6, 2, "Verre", 75 }, -- couloir est du 1er
}

-- Pièce qui contient (x, z) à la hauteur y (rez-de-chaussée si absente), ou nil.
function Plan.roomAt(x: number, z: number, y: number?): string?
	local level = Plan.levelAt(y)
	for _, room in Plan.Rooms do
		local r = room.Rect
		if room.Level == level and x >= r[1] and x <= r[3] and z >= r[2] and z <= r[4] then
			return room.Name
		end
	end
	return nil
end

-- --------------------------------------------------------------- mobilier

-- Distance du centre d'un meuble au mur, pour qu'il soit plaqué contre (face intérieure).
local IN = 0.5 -- demi-épaisseur de mur

local function dormitory(
	b: any,
	x1: number,
	x2: number,
	doorX: number,
	cageX: number,
	beds: { [string]: { number } },
	cageSide: number?
)
	local at = b.at
	local zN, zS = -62 + IN, -30 - IN
	for _, x in beds.North do
		b:bed(at(x, zN + 3.7, "S"))
	end
	for _, x in beds.South do
		b:bed(at(x, zS - 3.7, "N"))
	end
	for _, x in beds.Stands do
		b:nightstand(at(x, zN + 0.9, "S"))
		b:window(at(x, zN, "S"))
	end
	-- Un réveil possible sur la première table de chevet (à côté de la bougie).
	b:clockSpot(
		at(beds.Stands[1], zN + 0.9, "S") * CFrame.new(-0.25, 0, -0.1) * CFrame.Angles(0, math.rad(-12), 0),
		2.2
	)
	b:cage(at(cageX, zN + 3.3, "S"), cageSide)
	-- Placards contre les murs ouest et est, entre les deux rangées de lits.
	b:wardrobe(at(x1 + IN + 1.55, -49, "E"))
	b:wardrobe(at(x1 + IN + 1.55, -43, "E"))
	b:wardrobe(at(x2 - IN - 1.55, -46, "W"))
	b:puddle(doorX + 6, -40, 3, 2, b.Colors.Sang)
end

-- Rez-de-chaussée.
local function furnishGround(b: any)
	local at = b.at
	local C = b.Colors

	-- Dortoir A (départ des joueurs) et dortoir B
	dormitory(b, -84, -24, -54, -28.5, {
		North = { -79, -72, -65, -58, -51, -44, -37 },
		South = { -79, -72, -65, -44, -37, -30 },
		Stands = { -75.5, -61.5, -47.5 },
	})
	-- Page 1 (règlement) sur la 2e table de chevet du dortoir A.
	b:page(at(-61.5, -62 + IN + 0.9, "S") * CFrame.new(-0.3, 0, 0.05) * CFrame.Angles(0, math.rad(-14), 0), 2.2, 1)
	dormitory(b, 20, 68, 52, 25.5, {
		North = { 35, 42, 49, 56, 63 },
		South = { 25, 32, 39, 60 },
		Stands = { 38.5, 52.5 },
	}, -2) -- dépôt de la cage côté est : les placards sont contre le mur ouest

	-- Sanitaires : cabinets au nord, lavabos à l'ouest et à l'est.
	b:stalls(at(-4, -62 + IN + 2.5, "S"), 6)
	b:sinks(at(-24 + IN + 0.55, -44, "E"), 4)
	b:sinks(at(20 - IN - 0.55, -44, "W"), 3)
	b:puddle(2, -40, 4, 3)
	b:puddle(-14, -50, 2.5, 2)
	b:bucket(at(14, -34, "N"))

	-- Couloir nord : casiers côté dortoirs, radiateurs et affiches côté réfectoire.
	local zN, zS = -30 + IN, -18 - IN
	for _, x in { -68, -28, 25, 63 } do
		b:lockers(at(x, zN + 1.15, "S"), 5)
	end
	for _, x in { -56, -20, 28, 50 } do
		b:radiator(at(x, zS - 0.35, "N"))
		b:noticeBoard(at(x, zS - 0.15, "N"))
	end
	b:fallenChair(at(-12, -23, "E"))

	-- Couloirs ouest et est : casiers contre les façades.
	for _, z in { -10, 10 } do
		b:lockers(at(-84 + IN + 1.15, z, "E"), 4)
		b:lockers(at(84 - IN - 1.15, z, "W"), 4)
	end
	-- Une fenêtre au milieu de chaque façade : l'orage y passe (OrageController).
	b:window(at(-84 + IN, 0, "E"))
	b:window(at(84 - IN, 0, "W"))

	-- Couloir sud
	zN, zS = 18 + IN, 30 - IN
	for _, x in { -50, -8, 40, 60 } do
		b:lockers(at(x, zN + 1.15, "S"), 5)
	end
	for _, x in { -44, 0, 34, 62 } do
		b:radiator(at(x, zS - 0.35, "N"))
	end
	b:bucket(at(-4, 27, "N"))

	-- Réfectoire : 8 tables de part et d'autre d'une allée centrale, comptoir à l'est.
	for _, x in { -58, -38, -18, 2 } do
		b:table(at(x, -9, "N"), 16)
		b:table(at(x, 9, "N"), 16)
	end
	b:counter(at(26, 0, "W"), 20)
	b:clockSpot(at(-38, 9, "N") * CFrame.new(4, 0, 0) * CFrame.Angles(0, math.rad(20), 0), 2.975)
	b:shelf(at(36 - IN - 1.05, -12, "W"), 6, "Caisses")
	b:noticeBoard(at(-72 + IN + 0.15, -10, "E"))
	b:puddle(-30, 4, 3, 2, C.Sang)

	-- Salle de retenue : deux cages contre le mur ouest, une chaise au milieu.
	b:cage(at(36 + IN + 3.3, -12, "E"))
	b:cage(at(36 + IN + 3.3, 12, "E"))
	b:chair(at(49.5, 5, "W"))
	b:clockSpot(at(49.5, 5, "W") * CFrame.Angles(0, math.rad(-25), 0), 1.9) -- sur la chaise
	b:bucket(at(50.5, 14.5, "W"))
	b:page(at(44.5, -1, "W") * CFrame.Angles(0, math.rad(23), 0), 0, 2) -- page de cahier, par terre

	-- Infirmerie : le lit géant de Moui (le matériel médical qui l'entoure est posé par
	-- MapService avec Shared/Infirmerie), un lit d'élève, la pharmacie, un rideau.
	local inf = Plan.Infirmerie
	b:hospitalBed(at(inf.X, inf.Z, "S"))
	b:oxygen(at(56.2, -18 + IN + 0.45, "S"), 2)
	b:bed(at(59.5, 18 - IN - 3.7, "N"))
	b:medicineCabinet(at(67.5, 18 - IN - 0.75, "N"))
	b:shelf(at(72 - IN - 1.05, 11.5, "W"), 5, "Bocaux")
	b:curtain(at(60.5, 8.4, "N"), 7, 0.5)
	b:wheelchair(at(55.9, 12.5, "E"))
	b:object(
		"Bequilles",
		at(64.4, 18 - IN - 0.55, "N") * CFrame.Angles(math.rad(-6), 0, 0),
		Vector3.new(1.1, 4.4, 0.3),
		C.Bois
	)
	b:page(at(60.5, 0.5, "N") * CFrame.Angles(0, math.rad(-31), 0), 0, 5) -- fiche tombée par terre

	-- Hall d'entrée : bancs, panneau d'affichage, loge du concierge, sortie au sud ; le
	-- grand escalier longe le mur est (placard sous le palier).
	b:bench(at(-84 + IN + 0.7, 40, "E"), 6)
	b:bench(at(-84 + IN + 0.7, 50, "E"), 6)
	b:noticeBoard(at(-84 + IN + 0.15, 45, "E"))
	b:desk(at(-57, 48, "W"))
	b:clockSpot(at(-57, 48, "W") * CFrame.new(2.4, 0, -0.6) * CFrame.Angles(0, math.rad(15), 0), 3.15)
	b:chair(at(-54, 48, "W"))
	b:coatRack(at(-80, 58, "E"))
	b:plant(at(-71, 58.5, "N"))
	b:plant(at(-76, 33, "N"))
	b:wardrobe(at(-44 - IN - 1.55, 33.75, "W"))
	-- Le poste de radio du concierge, resté allumé trop longtemps ; un arrosoir oublié.
	b:object("Radio", at(-57, 48, "W") * CFrame.new(-2.2, 3.15, 0.1), Vector3.new(1.8, 0.8, 1.2), C.Fonte)
	b:object("Arrosoir", at(-73.5, 58.6, "N"), Vector3.new(0.8, 0.9, 2), C.Fonte)

	-- Bureau du surveillant (Moui)
	b:desk(at(-26, 53, "N"))
	b:telephone(at(-26, 53, "N") * CFrame.new(-1.2, 3.15, -0.45) * CFrame.Angles(0, math.rad(-10), 0)) -- FrissonService
	b:clockSpot(at(-26, 53, "N") * CFrame.new(2.2, 0, -0.5) * CFrame.Angles(0, math.rad(-18), 0), 3.15)
	b:chair(at(-26, 56.5, "N"))
	b:cabinet(at(-44 + IN + 1.15, 40, "E"))
	b:cabinet(at(-44 + IN + 1.15, 43, "E"))
	b:keyBoard(at(-8 - IN - 0.12, 46, "W"))
	b:cot(at(-12, 55, "W"))
	b:armchair(at(-38, 56, "E"))
	b:shelf(at(-33, 62 - IN - 1.05, "N"), 8, "Classeurs")
	b:window(at(-19, 62 - IN, "N"))

	-- Cuisine : fourneaux et plans de travail au sud, îlot central, évier à l'ouest.
	zS = 62 - IN
	b:counter(at(-2, zS - 1.4, "N"), 8, true)
	b:stove(at(5, zS - 1.45, "N"))
	b:stove(at(10.5, zS - 1.45, "N"))
	b:counter(at(21, zS - 1.4, "N"), 16, true)
	b:counter(at(16, 46, "N"), 14, true)
	b:clockSpot(at(16, 46, "N") * CFrame.new(-3, 0, -0.3) * CFrame.Angles(0, math.rad(10), 0), 3.1)
	b:sinks(at(-8 + IN + 0.55, 44, "E"), 2)
	b:shelf(at(-2, 30 + IN + 1.05, "S"), 8, "Bocaux")
	b:shelf(at(32, 30 + IN + 1.05, "S"), 12, "Bocaux")
	b:shelf(at(48 - IN - 1.05, 37, "W"), 10, "Caisses")
	b:crate(at(40, 58, "N"), 2.4)
	b:crate(at(43, 57.5, "N"), 1.8)
	-- Le vaisselier, un bidon de lait, un tonneau ; vaisselle sur l'îlot, un rat le long du mur.
	b:object("Vaisselier", at(21.9, 30 + IN + 1.4, "S"), Vector3.new(6.7, 7.2, 2.2), C.BoisSombre, true)
	b:object("Broc", at(26.9, 33.6, "S"), Vector3.new(1.5, 2.1, 1.5), C.Fonte, false, 1.75)
	b:object("Tonneau", at(45.4, 60, "N"), Vector3.new(2.3, 2.7, 2.3), C.BoisSombre, true)
	b:object("LampePetrole", at(45.4, 60, "N") * CFrame.new(0, 2.7, 0), Vector3.new(0.6, 1.6, 0.6), C.Fonte)
	b:object("Tabouret", at(18, 42.4, "N"), Vector3.new(1.5, 1.6, 1.5), C.Bois, true)
	b:object("Casserole", at(16, 46, "N") * CFrame.new(4.2, 3.1, 0.2), Vector3.new(0.9, 0.9, 0.9), C.Fonte)
	b:object("Bouilloire", at(16, 46, "N") * CFrame.new(5.7, 3.1, -0.3), Vector3.new(1, 0.9, 0.8), C.Fonte)
	b:object("Rat", at(45.6, 44.5, "N"), Vector3.new(0.3, 0.3, 1.4), C.Fonte)
	b:puddle(10, 40, 3, 2)

	-- Chambre froide : murs en tôle, étagères, carcasses, et la nourriture au fond.
	b:lining({ 48, 30, 84, 62 }, 11, Enum.Material.Metal, C.Inox, { { Side = "W", At = 50, Width = 7 } })
	b:shelf(at(60, 30 + IN + 1.15, "S"), 14, "Caisses")
	b:shelf(at(76, 30 + IN + 1.15, "S"), 12, "Caisses")
	b:shelf(at(84 - IN - 1.15, 42, "W"), 10, "Caisses")
	b:meatRail(at(64, 55, "N"), 18)
	b:crate(at(56, 58, "N"), 2.6)
	b:crate(at(58.8, 58.5, "N"), 2)
	b:food(at(79, 57, "W"))
	b:puddle(66, 46, 4, 3, Color3.fromRGB(150, 180, 200))

	-- Revêtements : faïence dans la cuisine et les sanitaires.
	b:lining({ -8, 30, 48, 62 }, 6, Enum.Material.CeramicTiles, C.Faience, {
		{ Side = "N", At = 14, Width = 7 },
		{ Side = "E", At = 50, Width = 7 },
	})
	b:lining({ -24, -62, 20, -30 }, 7, Enum.Material.CeramicTiles, C.Faience, {
		{ Side = "S", At = -2, Width = 7 },
	})
end

-- 1er étage.
local function furnishFirst(b: any)
	local at = b.at
	local C = b.Colors

	-- Salle de classe : pupitres tournés vers le tableau (mur ouest), bureau du maître.
	b:blackboard(
		at(-84 + IN + 0.08, -46, "E"),
		"Je ne dois pas sortir la nuit.\nJe ne dois pas sortir la nuit.\nJe ne dois pas sortir la nuit.\nJE NE DOIS PAS SORTIR LA NUIT."
	)
	b:desk(at(-76, -46, "E"))
	b:clockSpot(at(-76, -46, "E") * CFrame.new(-2.2, 0, -0.5) * CFrame.Angles(0, math.rad(14), 0), 3.15)
	b:chair(at(-79.2, -46, "E"))
	b:object("Microscope", at(-76, -46, "E") * CFrame.new(2.3, 3.15, -0.2), Vector3.new(0.4, 1.2, 0.6), C.Fonte)
	for _, x in { -68, -60, -46, -38 } do
		for _, z in { -54, -47, -40 } do
			b:schoolDesk(at(x, z, "W"))
		end
	end
	b:wardrobe(at(-24 - IN - 1.55, -40, "W"))
	b:cabinet(at(-24 - IN - 1.15, -52, "W"))
	b:noticeBoard(at(-38, -30 - IN - 0.15, "N"))
	for _, x in { -70, -52, -36 } do
		b:window(at(x, -62 + IN, "S"))
	end

	-- Douches : cabines au nord, casiers, banc ; faïence.
	b:showers(at(-2, -62 + IN, "S"), 8)
	b:lockers(at(-24 + IN + 1.15, -44, "E"), 4)
	b:lockers(at(20 - IN - 1.15, -44, "W"), 4)
	b:bench(at(-2, -47, "N"), 10)
	b:puddle(-6, -53, 3, 2)
	b:puddle(8, -40, 2.5, 2)
	b:lining({ -24, -62, 20, -30 }, 7, Enum.Material.CeramicTiles, C.Faience, {
		{ Side = "S", At = -2, Width = 7 },
	})

	-- Dortoir C : la 5e cage.
	dormitory(b, 20, 68, 44, 25.5, {
		North = { 35, 42, 49, 56, 63 },
		South = { 25, 32, 53, 60 },
		Stands = { 38.5, 52.5 },
	}, -2)
	b:page(at(52.5, -62 + IN + 0.9, "S") * CFrame.new(-0.3, 0, 0.05) * CFrame.Angles(0, math.rad(9), 0), 2.2, 4)
	b:bucket(at(82.5, -32, "N"))

	-- Couloirs : casiers, radiateurs, désordre.
	local zN, zS = -30 + IN, -18 - IN
	for _, x in { -68, -28, 25, 60 } do
		b:lockers(at(x, zN + 1.15, "S"), 5)
	end
	for _, x in { -60, -20, 30, 64 } do
		b:radiator(at(x, zS - 0.35, "N"))
	end
	b:noticeBoard(at(-20, zS - 0.15, "N"))
	b:fallenChair(at(12, -27, "E"))
	for _, z in { -10, 10 } do
		b:lockers(at(-84 + IN + 1.15, z, "E"), 4)
		b:lockers(at(84 - IN - 1.15, z, "W"), 4)
	end
	b:window(at(-84 + IN, 0, "E"))
	b:window(at(84 - IN, 0, "W"))
	zN, zS = 18 + IN, 30 - IN
	for _, x in { -50, -8, 40, 66 } do
		b:lockers(at(x, zN + 1.15, "S"), 5)
	end
	for _, x in { -44, 0, 34, 50 } do
		b:radiator(at(x, zS - 0.35, "N"))
	end
	b:puddle(10, 22, 3, 2, C.Sang)

	-- Bibliothèque : rayonnages en bois, tables de lecture.
	for _, x in { -60, -48, -36, -24 } do
		b:shelf(at(x, 0, "E"), 12, "Livres", true)
	end
	b:shelf(at(-60, -18 + IN + 1.05, "S"), 12, "Livres", true)
	b:shelf(at(-20, -18 + IN + 1.05, "S"), 12, "Livres", true)
	b:shelf(at(-54, 18 - IN - 1.05, "N"), 12, "Livres", true)
	b:shelf(at(-10, 18 - IN - 1.05, "N"), 12, "Livres", true)
	b:table(at(-12, -10, "N"), 10)
	b:clockSpot(at(-12, -10, "N") * CFrame.new(-2.5, 0, 0) * CFrame.Angles(0, math.rad(-22), 0), 2.975)
	b:armchair(at(-68, 8, "E"))
	b:rug(-12, 1, 8, 5)

	-- Chapelle : bancs de part et d'autre de l'allée, autel et cierges à l'est.
	for _, x in { 9, 13, 23, 27 } do
		b:bench(at(x, -11, "E"), 8)
		b:bench(at(x, 11, "E"), 8)
	end
	b:altar(at(32, 0, "W"))
	b:object("Calices", at(32, 0, "W") * CFrame.new(0, 3.78, 1.85), Vector3.new(1.1, 0.6, 0.7), C.Laiton)
	b:object("Statue", at(33, 15, "W"), Vector3.new(3.6, 4.5, 3.6), C.Fonte, true, 0.88)
	b:page(at(32, 0, "W") * CFrame.new(0, 0, 0.7) * CFrame.Angles(0, math.rad(6), 0), 3.78, 7)
	b:rug(18, 0, 22, 4)
	b:portrait(at(36 - IN - 0.1, -10, "W"), 6.5)
	b:portrait(at(36 - IN - 0.1, 10, "W"), 6.5)

	-- Lingerie : cordes à linge, bacs de lavage, placards.
	b:clothesline(at(54, -7, "N"), 16)
	b:clothesline(at(54, 7, "N"), 16)
	b:washtub(at(36 + IN + 1.4, -10, "E"))
	b:washtub(at(36 + IN + 1.4, -4, "E"))
	b:object("TabouretBas", at(40.5, -7, "W"), Vector3.new(1.6, 1.1, 1.1), C.Bois, true)
	b:wardrobe(at(72 - IN - 1.55, -9, "W"))
	b:wardrobe(at(72 - IN - 1.55, 9, "W"))
	b:shelf(at(44, 18 - IN - 1.05, "N"), 8, "Caisses")
	b:shelf(at(64, -18 + IN + 1.05, "S"), 8, "Caisses")
	b:bucket(at(46, 12, "N"))
	b:puddle(42, -7, 3, 2)

	-- Galerie des portraits : horloge entre deux bustes, fauteuils, tapis ; trémie du grand
	-- escalier. (Son horloge garde ses pavés : FrissonController anime son balancier.)
	b:clock(at(-84 + IN + 0.7, 46, "E"))
	b:bust(at(-84 + IN + 0.9, 42, "E"))
	b:bust(at(-84 + IN + 0.9, 50, "E"))
	b:portrait(at(-84 + IN + 0.1, 38, "E"))
	b:portrait(at(-84 + IN + 0.1, 54, "E"))
	for _, x in { -76, -66, -58 } do
		b:portrait(at(x, 62 - IN - 0.1, "N"))
	end
	b:portrait(at(-78, 30 + IN + 0.1, "S"))
	b:portrait(at(-55, 30 + IN + 0.1, "S"))
	b:armchair(at(-72, 56, "N"))
	b:armchair(at(-64, 56, "N"))
	b:rug(-66, 46, 12, 14)
	b:object("Lustre", at(-66, 46, "N") * CFrame.new(0, 12 - 3.4, 0), Vector3.new(1.6, 3.4, 1.6), C.Laiton)
	b:object("TableBasse", at(-68, 56.4, "N"), Vector3.new(2.5, 1, 2.5), C.BoisSombre, true, 0.62)
	b:object("Chandeliers", at(-68, 56.4, "N") * CFrame.new(0, 1, 0), Vector3.new(1.2, 0.9, 0.4), C.Laiton)
	b:wardrobe(at(-84 + IN + 1.55, 34, "E"))

	-- Bureau du directeur : une des places possibles de la clé (sur le bureau).
	b:desk(at(-26, 52, "N"))
	b:chair(at(-26, 55.5, "N"))
	b:keySpot(at(-26, 52, "N") * CFrame.new(-1.3, 0, 0.5) * CFrame.Angles(0, math.rad(25), 0), 3.16)
	b:page(at(-26, 52, "N") * CFrame.new(0.6, 0, -0.4) * CFrame.Angles(0, math.rad(-12), 0), 3.19, 3)
	b:shelf(at(-38, 62 - IN - 1.05, "N"), 8, "Livres", true)
	b:cabinet(at(-44 + IN + 1.15, 38, "E"))
	b:cabinet(at(-44 + IN + 1.15, 41, "E"))
	b:safe(at(-44 + IN + 1.15, 50, "E"))
	b:portrait(at(-26, 62 - IN - 0.1, "N"), 6.8)
	b:object("LampePetrole", at(-26, 52, "N") * CFrame.new(2.6, 3.15, -0.4), Vector3.new(0.6, 1.6, 0.6), C.Fonte)
	b:window(at(-15, 62 - IN, "N"))
	b:armchair(at(-14, 40, "W"))
	b:rug(-26, 42, 12, 9)

	-- Archives : rangées de classeurs, caisses, placard.
	for _, z in { 39, 47 } do
		b:shelf(at(6, z, "N"), 14, "Classeurs")
		b:shelf(at(32, z, "N"), 14, "Classeurs")
	end
	for _, x in { 30, 33, 36 } do
		b:cabinet(at(x, 62 - IN - 1.15, "N"))
	end
	b:wardrobe(at(48 - IN - 1.55, 56, "W"))
	b:crate(at(4, 58, "N"), 2.6)
	b:crate(at(7, 58.5, "N"), 2)
	b:page(at(7, 58.5, "N") * CFrame.Angles(0, math.rad(17), 0), 2, 6)
	b:clockSpot(at(4, 58, "N") * CFrame.Angles(0, math.rad(8), 0), 2.6)
	b:shroud(at(14, 58.5, "N"), 4, 3, 2.5)

	-- Chambre du surveillant : grand lit (cachette), placards, fauteuil.
	b:bigBed(at(66, 62 - IN - 3.8, "N"))
	b:nightstand(at(61.6, 62 - IN - 0.9, "N"), "ChevetSculpte")
	b:nightstand(at(70.4, 62 - IN - 0.9, "N"), "ChevetSculpte")
	b:clockSpot(at(70.4, 62 - IN - 0.9, "N") * CFrame.new(-0.36, 0, -0.1) * CFrame.Angles(0, math.rad(-6), 0), 2.2)
	b:wardrobe(at(48 + IN + 1.55, 40, "E"))
	b:wardrobe(at(48 + IN + 1.55, 46, "E"))
	b:armchair(at(78, 38, "W"))
	b:coatRack(at(80.5, 58, "N"))
	b:object("Commode", at(75.6, 62 - IN - 1, "N"), Vector3.new(3.1, 3.2, 1.5), C.BoisSombre, true)
	b:object(
		"Pendulette",
		at(75.6, 62 - IN - 1, "N") * CFrame.new(0, 3.2, 0),
		Vector3.new(1.6, 1.2, 0.8),
		C.Bois,
		false,
		0.8
	)
	b:rug(66, 49, 10, 6)
	b:portrait(at(48 + IN + 0.1, 54, "E"))
	b:window(at(84 - IN, 46, "W"))
end

-- Grenier : meubles oubliés sous des draps, caisses, une malle (place possible de la clé).
local function furnishAttic(b: any)
	local at = b.at
	local C = b.Colors
	b:wardrobe(at(20 + IN + 1.55, -40, "E"))
	b:wardrobe(at(20 + IN + 1.55, -50, "E"))
	b:bed(at(36, -62 + IN + 3.7, "S"))
	b:trunk(at(78, -30 - IN - 1.15, "N"))
	b:keySpot(at(78, -30 - IN - 1.15, "N") * CFrame.Angles(0, math.rad(20), 0), 2.16)
	b:shroud(at(28, -57, "S"), 5, 4, 3)
	b:shroud(at(40, -35, "N"), 4, 6, 2.5)
	b:shroud(at(50, -57.5, "S"), 6, 3.5, 3)
	b:shroud(at(60, -35, "N"), 3, 5, 3)
	b:shroud(at(30, -35.5, "N"), 3.5, 2.5, 3)
	b:crate(at(24, -58, "S"), 3)
	b:crate(at(24.5, -54.6, "S"), 2.4)
	b:crate(at(44, -58.5, "S"), 2.2)
	b:page(at(44, -58.5, "S") * CFrame.Angles(0, math.rad(-20), 0), 2.2, 8)
	b:crate(at(64, -34, "N"), 2.6)
	b:clockSpot(at(64, -34, "N") * CFrame.Angles(0, math.rad(-30), 0), 2.6)
	b:crate(at(62, -59, "S"), 2.4)
	b:puddle(48, -42, 3, 2)
	-- Un coin de chambre d'enfant : la chaise à bascule face au cheval de bois, le rouet.
	b:object("ChaiseBascule", at(54, -50, "E"), Vector3.new(2.4, 3.4, 2.9), C.BoisSombre, true)
	b:object("Cheval", at(57.6, -49.2, "W"), Vector3.new(0.7, 1.4, 1.1), C.Bois)
	b:object("Rouet", at(48.5, -48.5, "S"), Vector3.new(1.8, 3.6, 3.8), C.BoisSombre, true)
	b:object("Carton", at(81.6, -38, "S"), Vector3.new(1.7, 1.5, 2.2), C.Bois, true)
	b:object("Carton", at(34, -33.2, "E"), Vector3.new(1.7, 1.5, 2.2), C.Bois, true)
	b:object(
		"Hache",
		at(62, -59, "S") * CFrame.new(0.2, 4.75, 0) * CFrame.Angles(0, 0, math.rad(180 - 14)),
		Vector3.new(0.2, 2.2, 0.5),
		C.Bois
	)
	b:window(at(20 + IN, -46, "E"))
	b:window(at(84 - IN, -46, "W"))
	b:window(at(44, -62 + IN, "S"))
	b:window(at(60, -62 + IN, "S"))
end

-- Sous-sol : la chaufferie (chaudière, groupe électrogène, casiers) et la cave (étagères de bocaux).
local function furnishCellar(b: any)
	local at = b.at
	local C = b.Colors
	-- Chaufferie
	b:boiler(at(4, 62 - IN - 2.2, "N"))
	b:generator(at(-8 + IN + 1.35, 41, "E"))
	b:lockers(at(10, 30 + IN + 1.15, "S"), 2)
	b:shelf(at(-2, 30 + IN + 1.05, "S"), 6, "Caisses")
	b:crate(at(15, 58, "N"), 2.2)
	b:brazier(at(17.2, 50.5, "N"))
	b:puddle(6, 50, 3, 2)
	-- Cave
	b:shelf(at(27, 30 + IN + 1.05, "S"), 10, "Bocaux")
	b:shelf(at(25.5, 62 - IN - 1.05, "N"), 10, "Bocaux")
	b:crate(at(23, 36, "N"), 1.8)
	b:object("Tonneau", at(45.8, 47.4, "E"), Vector3.new(2.3, 2.7, 2.3), C.BoisSombre, true)
	b:object("Tonneau", at(45.8, 44.9, "N"), Vector3.new(2.3, 2.7, 2.3), C.BoisSombre, true)
	b:object("Rat", at(43.4, 46, "W") * CFrame.Angles(0, 0.5, 0), Vector3.new(0.3, 0.3, 1.4), C.Fonte)
end

local FURNISH = { furnishGround, furnishFirst, furnishAttic, furnishCellar }

-- Meubles de l'étage `level` (le builder doit déjà être à cet étage, Builder:level).
function Plan.furnish(b: any, level: number)
	FURNISH[level](b)
end

-- Escaliers qui partent de l'étage `level` (marches, rampe) et garde-corps des trémies de
-- ceux qui y arrivent.
local function buildStairs(b: any, level: number)
	for _, s in Plan.Stairs do
		if s.From == level then
			local cf = b.at(s.X, s.Z, s.Dir)
			b:staircase(cf, s.Width, Plan.Steps, s.Depth, Plan.Rise, s.Stone)
			b:stairRail(cf, s.Width, Plan.Steps, s.Depth, Plan.Rise, s.Rail)
		end
		if s.To == level then
			for _, r in s.Railings do
				b:railing(r[1], r[2], r[3], r[4])
			end
		end
	end
end

-- Construit tout l'internat dans root avec Map/Builder (passé en paramètre : ce module
-- n'a aucun require). Renvoie le nombre de pièces créées.
--[[
	Salle d'attente : le grand parloir de l'internat, un bâtiment à part (au nord de l'internat,
	on n'en sort pas). Les joueurs apparaissent dans la grande salle, au nord. Au sud, quatre
	alcôves, les « portes » (Portes) : chacune forme un groupe de 4 joueurs au plus, qui y signe
	son registre et vote sa nuit sur son ardoise, puis part dans l'internat par sa grande porte
	(LobbyService : dans un serveur à lui en ligne, sur place dans Studio).
]]
Plan.Parloir = {
	Rect = { -36, -166, 36, -104 },
	Hall = { -36, -166, 36, -116 }, -- la grande salle (habillage), au nord des alcôves
	Height = 13,
	-- Apparitions de la grande salle, face aux portes.
	Spawns = {
		{ -9, -159 },
		{ -3, -159 },
		{ 3, -159 },
		{ 9, -159 },
		{ -9, -154 },
		{ -3, -154 },
		{ 3, -154 },
		{ 9, -154 },
	},
	-- Alcôves des portes : de Front (arcade sur la grande salle) à Back (grande porte), une
	-- par centre x, Width de large ; arcade Door × DoorHeight.
	Portes = { Front = -116, Back = -104, Width = 18, Door = 8, DoorHeight = 9.5, Centers = { -27, -9, 9, 27 } },
	Lights = {
		{ -18, -155, "Ampoule", "Allumee", nil, nil, nil, 3 },
		{ 0, -155, "Ampoule", "Allumee", nil, nil, nil, 3 },
		{ 18, -155, "Ampoule", "Clignote", nil, nil, nil, 3 },
		{ -18, -136, "Ampoule", "Allumee", nil, nil, nil, 3 },
		{ 0, -136, "Ampoule", "Allumee", nil, nil, nil, 3 },
		{ 18, -136, "Ampoule", "Allumee", nil, nil, nil, 3 },
	},
	Piliers = { { -15, -150 }, { 15, -150 }, { -15, -131 }, { 15, -131 } },
	Reglement = "RÈGLEMENT DE L'INTERNAT\n1. Silence dans les couloirs.\n2. Extinction des feux à 21 h.\n"
		.. "3. La chambre froide est interdite.\n4. Le surveillant voit tout.",
	-- Ardoises « Quelle nuit ? » de chaque porte (vote de la difficulté du groupe,
	-- LobbyService) : niveau (comme Config.Difficulte.Ordre), titre et détail à la craie,
	-- rouge ou non.
	Nuits = {
		{ "Facile", "FACILE", "Moui plus lent, plus de piles" },
		{ "Normal", "NORMAL", "La nuit habituelle" },
		{ "Cauchemar", "CAUCHEMAR", "Moui plus vif, moins de piles", true },
	},
	-- Plaque des crédits (mur ouest, près de la porte) : chaque modèle sous licence CC-BY
	-- repris dans le jeu (voir CREDITS.md) y a son auteur, son titre et sa licence.
	Credits = {
		Titre = "CRÉDITS",
		Texte = "Mouvements de Moui : d'après « The 100STYLE Dataset » d'Ian Mason, licence CC BY 4.0.\n\n"
			.. "Canapé et fauteuils : d'après « SheenWoodLeatherSofa » et « ChairDamaskPurplegold » "
			.. "d'Eric Chadwick (Khronos glTF Sample Assets), licence CC BY 4.0.\n\n"
			.. "Visages des tableaux : d'après « Infinite, 3D Head Scan » de Lee Perry-Smith "
			.. "(Infinite-Realities), based on a work at www.triplegangers.com, licence CC BY 3.0.\n\n"
			.. "Œuvres modifiées. Licences : creativecommons.org/licenses/by/4.0 "
			.. "et creativecommons.org/licenses/by/3.0",
	},
}

-- Rectangle d'une alcôve (porte n).
function Plan.porteRect(n: number): { number }
	local P = Plan.Parloir.Portes
	local cx = P.Centers[n]
	return { cx - P.Width / 2, P.Front, cx + P.Width / 2, P.Back }
end

function Plan.buildLobby(Builder: any, root: Instance): number
	local p = Plan.Parloir
	local b = Builder.new(root, { Height = p.Height, Wall = Plan.Wall, Band = Plan.Band })
	local r = p.Rect
	local x1, z1, x2, z2 = r[1], r[2], r[3], r[4]
	local at = b.at
	b:floor(r, "Parquet")
	b:ceiling(r)
	-- Façade de brique (le toit est dehors : Map/Exterieur), avant les fenêtres qui la percent.
	b:facade(
		r,
		Plan.Terrain - 0.6,
		p.Height + 0.5,
		{ Skin = Plan.Facade.Skin, Socle = Plan.Terrain + Plan.Facade.Socle }
	)
	b:wall({ From = { x1, z1 }, To = { x2, z1 } })
	b:wall({ From = { x1, z2 }, To = { x2, z2 } })
	b:wall({ From = { x1, z1 }, To = { x1, z2 } })
	b:wall({ From = { x2, z1 }, To = { x2, z2 } })
	-- Les alcôves des portes : un mur d'arcades sur la grande salle, des cloisons entre elles.
	local P = p.Portes
	local arches = {}
	for _, cx in P.Centers do
		table.insert(arches, { At = cx, Width = P.Door, Height = P.DoorHeight })
	end
	b:wall({ From = { x1, P.Front }, To = { x2, P.Front }, Doors = arches })
	for i = 1, #P.Centers - 1 do
		local x = (P.Centers[i] + P.Centers[i + 1]) / 2
		b:wall({ From = { x, P.Front }, To = { x, P.Back } })
	end
	for _, l in p.Lights do
		b:light(l[1], l[2], { Kind = l[3], State = l[4], Drop = l[8] })
	end
	for n, cx in P.Centers do
		local w = P.Width / 2
		local zc = (P.Front + P.Back) / 2
		-- Au fond, la grande porte de l'internat ; au milieu, le registre du groupe ; à gauche son
		-- ardoise « Quelle nuit ? », à droite un banc. Au-dessus de l'arcade, l'enseigne.
		b:doubleDoor(at(cx, P.Back - IN, "N"), `PORTE {n}`)
		local registry = b:registry(at(cx, zc + 0.5, "N"))
		local board = b:nightBoard(at(cx - w + IN + 0.1, zc, "E"), p.Nuits)
		for _, m in { registry, board } do
			for _, d in m:GetDescendants() do
				if d:HasTag("Registre") or d:HasTag("ChoixNuit") then
					d:SetAttribute("Porte", n)
				end
			end
		end
		b:bench(at(cx + w - IN - 0.8, zc, "W"), 7)
		b:light(cx, zc - 1, { Kind = "Ampoule", State = "Allumee", Drop = 3 })
		b:porteSign(at(cx, P.Front - IN, "N"), n, P.DoorHeight)
		b:porteZone(n, cx - w + 0.6, P.Front + 0.6, cx + w - 0.6, P.Back - 0.6)
	end
	-- Au nord : le règlement à la craie et un banc dessous, l'horloge, le tableau des pages
	-- trouvées (NoteService : « Relire »), radiateurs, fenêtres, plantes dans les coins.
	b:blackboard(at(-10, z1 + IN + 0.1, "S"), p.Reglement)
	b:bench(at(-10, z1 + IN + 0.8, "S"), 9)
	b:clock(at(0, z1 + IN + 0.75, "S"), true)
	b:pageBoard(at(10, z1 + IN + 0.1, "S"))
	for _, x in { -26, 26 } do
		b:window(at(x, z1 + IN, "S"))
	end
	for _, x in { -18, 18 } do
		b:radiator(at(x, z1 + IN, "S"))
	end
	b:plant(at(x1 + IN + 1.2, z1 + IN + 1.2, "S"))
	b:plant(at(x2 - IN - 1.2, z1 + IN + 1.2, "S"))
	-- À l'ouest : les crédits, des portraits, un fauteuil, le portemanteau.
	b:creditsPlaque(at(x1 + IN + 0.1, -150, "E"), p.Credits.Titre, p.Credits.Texte)
	b:portrait(at(x1 + IN + 0.1, -141, "E"), 7)
	b:portrait(at(x1 + IN + 0.1, -132, "E"), 7)
	b:armchair(at(x1 + IN + 1.6, -136.5, "E"))
	b:object("Commode", at(x1 + IN + 1, -141, "E"), Vector3.new(3.1, 3.2, 1.5), b.Colors.BoisSombre, true)
	b:object(
		"Pendulette",
		at(x1 + IN + 1, -141, "E") * CFrame.new(0, 3.2, 0),
		Vector3.new(1.6, 1.2, 0.8),
		b.Colors.Bois,
		false,
		0.8
	)
	b:coatRack(at(x1 + IN + 1.2, P.Front - IN - 1.6, "E"))
	-- À l'est : le canapé sous les portraits des anciens directeurs, un banc, un fauteuil.
	b:portrait(at(x2 - IN - 0.1, -148, "W"), 7)
	b:honourBoard(at(x2 - IN - 0.1, -132.5, "W"), 8) -- (Config.Bulletin.Lignes)
	b:sofa(at(x2 - IN - 1.35, -141, "W"))
	b:object("TableBasse", at(27.2, -141, "W"), Vector3.new(4, 1.6, 4), b.Colors.BoisSombre, true)
	b:object("Radio", at(27.2, -141, "W") * CFrame.new(-0.4, 1.6, 0), Vector3.new(1.8, 0.8, 1.2), b.Colors.Fonte)
	b:armchair(at(x2 - IN - 1.6, -150.5, "W"))
	b:bench(at(x2 - IN - 0.8, -121, "W"), 7)
	-- Fenêtres condamnées des deux côtés.
	for _, z in { -158, -124 } do
		b:window(at(x1 + IN, z, "E"))
		b:window(at(x2 - IN, z, "W"))
	end
	for _, c in p.Piliers do
		b:pillar(c[1], c[2], p.Height)
	end
	b:rug(0, -142, 14, 30)
	for _, z in { -145.5, -126 } do
		b:object(
			"Lustre",
			at(0, z, "N") * CFrame.new(0, p.Height - 3.4, 0),
			Vector3.new(1.6, 3.4, 1.6),
			b.Colors.Laiton
		)
	end
	for _, s in p.Spawns do
		b:spawn(s[1], s[2], "S")
	end
	return b.count
end

-- Haut du toit plat de l'internat (dessus du plafond du 1er étage).
function Plan.roofTop(): number
	local upper = Plan.Levels[2]
	return upper.Y + upper.Height + 0.5
end

-- Façade de l'internat et de son grenier (avant les fenêtres, qui la percent), portes qui
-- donnent dehors, toit plat (couverture, cheminées).
local function buildFacade(b: any)
	local F = Plan.Facade
	local top = Plan.roofTop()
	local x1, z1, x2, z2 = Plan.Bounds[1], Plan.Bounds[2], Plan.Bounds[3], Plan.Bounds[4]
	b:facade(Plan.Bounds, Plan.Terrain - 0.6, top + 1.5, {
		Skin = F.Skin,
		Socle = Plan.Terrain + F.Socle,
		Bands = { Plan.Levels[2].Y - 0.25 },
		Parapet = top,
	})
	local attic = Plan.Levels[3]
	b:facade(attic.Bounds, top, attic.Y + attic.Height, { Skin = F.Skin + 0.08 })
	for _, w in Plan.Walls do
		local alongX = w.From[2] == w.To[2]
		local c = if alongX then w.From[2] else w.From[1]
		local outer = if alongX then c == z1 or c == z2 else c == x1 or c == x2
		if w.Level == 1 and w.Doors and outer then
			local out = if c == z1 or c == x1 then -1 else 1
			local n0, n1 = math.min(c, c + out * 2.5), math.max(c, c + out * 2.5)
			for _, d in w.Doors do
				local a0, a1 = d.At - d.Width / 2, d.At + d.Width / 2
				if alongX then
					b:pierce(Vector3.new(a0, -5, n0), Vector3.new(a1, d.Height, n1), "Z")
				else
					b:pierce(Vector3.new(n0, -5, a0), Vector3.new(n1, d.Height, a1), "X")
				end
			end
		end
	end
	local a = attic.Bounds
	b:roofDeck({ x1 - 0.5, z1 - 0.5, x2 + 0.5, z2 + 0.5 }, top, { { a[1] - 0.5, a[2] - 0.5, a[3] + 0.5, a[4] + 0.5 } })
	for _, c in Plan.Cheminees do
		b:chimney(c[1], c[2], top + 0.12, c[3])
	end
end

function Plan.build(Builder: any, root: Instance): number
	local b = Builder.new(root, { Height = Plan.Height, Wall = Plan.Wall, Band = Plan.Band })
	buildFacade(b)
	for i, level in Plan.Levels do
		b:level(level.Y, level.Height)
		b.planks = level.Planks == true
		local holes = Plan.holes(i)
		for _, room in Plan.Rooms do
			if room.Level == i then
				b:floor(room.Rect, room.Floor, holes)
			end
		end
		if level.Roof then
			b:roof(level.Bounds or Plan.Bounds, level.Roof, Plan.Facade.Skin + 0.08)
		else
			b:ceiling(level.Bounds or Plan.Bounds, Plan.holes(level.Above or i + 1))
		end
		for _, wall in Plan.Walls do
			if wall.Level == i then
				b:wall(wall)
			end
		end
		for _, l in Plan.Lights do
			if l.Level == i then
				b:light(l[1], l[2], {
					Kind = l[3],
					State = l[4],
					Color = if l[5] then Builder.Colors[l[5]] else nil,
					Yaw = l[6],
					Height = l[7],
					Drop = l[8],
				})
			end
		end
		buildStairs(b, i)
		Plan.furnish(b, i)
		-- Les battants des portes, une fois les meubles posés (ouverts du côté de la pièce).
		b:hangDoors(function(x: number, z: number, y: number): boolean
			local name = Plan.roomAt(x, z, y + 1)
			for _, room in Plan.Rooms do
				if room.Name == name then
					return room.Floor ~= "Couloir"
				end
			end
			return false
		end)
		for _, pile in Plan.Piles do
			if pile[3] == i then
				b:pileSpot(pile[1], pile[2])
			end
		end
		for _, spot in Plan.Provisions do
			if spot[3] == i then
				b:provisionSpot(spot[1], spot[2])
			end
		end
		for _, spot in Plan.Verres do
			if spot[3] == i then
				b:glassSpot(spot[1], spot[2], spot[4], 11, 3)
			end
		end
		for _, spot in Plan.Epingles do
			if spot[3] == i then
				b:pinSpot(spot[1], spot[2])
			end
		end
		for _, spot in Plan.Chiffres do
			if spot[3] == i then
				b:chalkSpot(b.at(spot[1], spot[2], spot[4]) * CFrame.new(0, 0, -IN - (spot[5] or 0)))
			end
		end
		for _, spot in Plan.Extincteurs do
			if spot[3] == i then
				b:extinguisherSpot(b.at(spot[1], spot[2], spot[4]) * CFrame.new(0, 0, -IN))
			end
		end
		for _, n in Plan.Noisy do
			if n[3] == i then
				b:noisyFloor(n[4], n[1], n[2], n[5])
			end
		end
		for k, p in Plan.Patrol do
			if (p[3] or 1) == i then
				b:marker("Ronde" .. k, "PointDeRonde", p[1], p[2])
			end
		end
	end
	b:level(0, Plan.Height)
	b.planks = false
	for _, s in Plan.Spawns do
		b:spawn(s[1], s[2], "S")
	end
	return b.count
end

return Plan
