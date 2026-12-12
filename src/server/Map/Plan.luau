--[[
	Plan du rez-de-chaussée de l'internat (référence : tableau FigJam « Moui Barley – Plan de
	l'internat (rez-de-chaussée) »). Données pures + Plan.furnish(builder) pour les meubles.
	Aucun require : MapService et dev/tests/map.test.luau s'en servent.

	Repère : X vers l'est, Z vers le sud (nord = -Z), en studs. Bâtiment de 168 × 124.
	Couloirs de 12 en boucle autour du réfectoire et de la salle de retenue.
]]

local Plan = {}

Plan.Height = 12 -- hauteur sous plafond (Moui fait 8,2)
Plan.Wall = 1 -- épaisseur des murs
Plan.Band = 4 -- hauteur du soubassement peint en vert
Plan.Bounds = { -84, -62, 84, 62 } -- x1, z1, x2, z2

local DOOR = { Width = 7, Height = 10, Kind = "Passage" }

local function door(at: number, kind: string?, width: number?, height: number?)
	return { At = at, Kind = kind or DOOR.Kind, Width = width or DOOR.Width, Height = height or DOOR.Height }
end

-- Rect = { x1, z1, x2, z2 } ; Floor = style de sol (voir Builder).
Plan.Rooms = {
	{ Name = "DortoirA", Label = "Dortoir A", Rect = { -84, -62, -24, -30 }, Floor = "Parquet" },
	{ Name = "Sanitaires", Label = "Sanitaires", Rect = { -24, -62, 20, -30 }, Floor = "Carrelage" },
	{ Name = "DortoirB", Label = "Dortoir B", Rect = { 20, -62, 84, -30 }, Floor = "Parquet" },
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
}

-- Murs (lignes) et leurs portes ; Doors[].At est la position le long du mur.
Plan.Walls = {
	-- Façades
	{ From = { -84, -62 }, To = { 84, -62 } },
	{ From = { -84, 62 }, To = { 84, 62 }, Doors = { door(-64, "Sortie", 8) } },
	{ From = { -84, -62 }, To = { -84, 62 } },
	{ From = { 84, -62 }, To = { 84, 62 } },
	-- Dortoirs et sanitaires / couloir nord
	{ From = { -84, -30 }, To = { 84, -30 }, Doors = { door(-54), door(-2), door(52) } },
	{ From = { -24, -62 }, To = { -24, -30 } },
	{ From = { 20, -62 }, To = { 20, -30 } },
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
}

local NEON = "Neon"
local BULB = "Ampoule"
local ON, BLINK, OFF = "Allumee", "Clignote", "Eteinte"

-- { x, z, Kind, State, Color?, Yaw? } ; couleurs : voir Builder.Colors.
Plan.Lights = {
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
	{ 70, -46, NEON, BLINK },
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
}

-- Ronde de Moui : points au sol, accessibles et loin des meubles.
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
}

-- Infirmerie : centre du lit de Moui au sol (tête au nord, contre le mur). La cinématique
-- du réveil (Shared/Cinematique, même point) et le matériel médical s'y rapportent.
Plan.Infirmerie = { X = 63, Z = -11.5 }

-- Apparition des joueurs : allée du dortoir A, face à la porte (sud).
Plan.Spawns = { { -62, -46 }, { -56, -44 }, { -50, -46 }, { -44, -44 } }

-- Pièce qui contient (x, z), ou nil (dans un mur).
function Plan.roomAt(x: number, z: number): string?
	for _, room in Plan.Rooms do
		local r = room.Rect
		if x >= r[1] and x <= r[3] and z >= r[2] and z <= r[4] then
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
	b:cage(at(cageX, zN + 3.3, "S"), cageSide)
	-- Placards contre les murs ouest et est, entre les deux rangées de lits.
	b:wardrobe(at(x1 + IN + 1.55, -49, "E"))
	b:wardrobe(at(x1 + IN + 1.55, -43, "E"))
	b:wardrobe(at(x2 - IN - 1.55, -46, "W"))
	b:puddle(doorX + 6, -40, 3, 2, b.Colors.Sang)
end

function Plan.furnish(b: any)
	local at = b.at
	local C = b.Colors

	-- Dortoir A (départ des joueurs) et dortoir B
	dormitory(b, -84, -24, -54, -28.5, {
		North = { -79, -72, -65, -58, -51, -44, -37 },
		South = { -79, -72, -65, -44, -37, -30 },
		Stands = { -75.5, -61.5, -47.5 },
	})
	dormitory(b, 20, 84, 52, 25.5, {
		North = { 35, 42, 49, 56, 63, 70, 77 },
		South = { 25, 32, 39, 60, 67, 74, 81 },
		Stands = { 38.5, 52.5, 66.5 },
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
	for _, x in { -68, -28, 25, 70 } do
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
	b:shelf(at(36 - IN - 1.05, -12, "W"), 6, "Caisses")
	b:noticeBoard(at(-72 + IN + 0.15, -10, "E"))
	b:puddle(-30, 4, 3, 2, C.Sang)

	-- Salle de retenue : deux cages contre le mur ouest, une chaise au milieu.
	b:cage(at(36 + IN + 3.3, -12, "E"))
	b:cage(at(36 + IN + 3.3, 12, "E"))
	b:chair(at(49.5, 5, "W"))
	b:bucket(at(50.5, 14.5, "W"))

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

	-- Hall d'entrée : bancs, panneau d'affichage, loge du concierge, sortie au sud.
	b:bench(at(-84 + IN + 0.7, 40, "E"), 6)
	b:bench(at(-84 + IN + 0.7, 50, "E"), 6)
	b:noticeBoard(at(-44 - IN - 0.15, 44, "W"))
	b:desk(at(-50, 54, "W"))
	b:chair(at(-47, 54, "W"))
	b:coatRack(at(-80, 58, "E"))
	b:plant(at(-71, 58.5, "N"))
	b:plant(at(-57, 58.5, "N"))

	-- Bureau du surveillant (Moui)
	b:desk(at(-26, 53, "N"))
	b:chair(at(-26, 56.5, "N"))
	b:cabinet(at(-44 + IN + 1.15, 40, "E"))
	b:cabinet(at(-44 + IN + 1.15, 43, "E"))
	b:keyBoard(at(-8 - IN - 0.12, 46, "W"))
	b:cot(at(-12, 55, "W"))
	b:armchair(at(-38, 56, "E"))
	b:shelf(at(-33, 62 - IN - 1.05, "N"), 8, "Classeurs")

	-- Cuisine : fourneaux et plans de travail au sud, îlot central, évier à l'ouest.
	zS = 62 - IN
	b:counter(at(-2, zS - 1.4, "N"), 8, true)
	b:stove(at(5, zS - 1.45, "N"))
	b:stove(at(10.5, zS - 1.45, "N"))
	b:counter(at(21, zS - 1.4, "N"), 16, true)
	b:counter(at(16, 46, "N"), 14, true)
	b:sinks(at(-8 + IN + 0.55, 44, "E"), 2)
	b:shelf(at(-2, 30 + IN + 1.05, "S"), 8, "Bocaux")
	b:shelf(at(32, 30 + IN + 1.05, "S"), 12, "Bocaux")
	b:shelf(at(48 - IN - 1.05, 37, "W"), 10, "Caisses")
	b:crate(at(40, 58, "N"), 2.4)
	b:crate(at(43, 57.5, "N"), 1.8)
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

-- Construit tout l'internat dans root avec Map/Builder (passé en paramètre : ce module
-- n'a aucun require). Renvoie le nombre de pièces créées.
function Plan.build(Builder: any, root: Instance): number
	local b = Builder.new(root, { Height = Plan.Height, Wall = Plan.Wall, Band = Plan.Band })
	for _, room in Plan.Rooms do
		b:floor(room.Rect, room.Floor)
	end
	b:ceiling(Plan.Bounds)
	for _, wall in Plan.Walls do
		b:wall(wall)
	end
	for _, l in Plan.Lights do
		b:light(l[1], l[2], {
			Kind = l[3],
			State = l[4],
			Color = if l[5] then Builder.Colors[l[5]] else nil,
			Yaw = l[6],
		})
	end
	Plan.furnish(b)
	for i, p in Plan.Patrol do
		b:marker("Ronde" .. i, "PointDeRonde", p[1], p[2])
	end
	for _, s in Plan.Spawns do
		b:spawn(s[1], s[2], "S")
	end
	return b.count
end

return Plan
