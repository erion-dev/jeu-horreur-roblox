--[[
	Objets qu'on ramasse et qu'on garde dans son sac (inventaire) : le même modèle sert dans
	l'internat (PileService, ObjectiveService) et en icône dans l'inventaire (ViewportFrame
	d'InventoryController).

	  Objets.build(genre, cf?, icone?) → Model (PrimaryPart = pièce principale)
	    genre : « Piles », « Conserves », « Pain », « Sac » (sac de provisions), « Cle »,
	      « Epingle » (à cheveux, pour crocheter une cage)
	    cf : pied de l'objet (posé au sol) ; icone = true : sans lueur
	  Objets.Kinds : liste des genres ; Objets.Names : nom affiché de chaque genre.
	  Objets.Shop : objets de la boutique (PassePartout, Trousseau, Medaille, Chaussons, Sels,
	    Fusible, Plan) : leur modèle sert d'icône quand l'image du produit manque.

	Module pur (aucun require ni service).
]]

local Objets = {}

Objets.Kinds = { "Piles", "Cle", "Sac", "Conserves", "Pain", "Epingle" }
Objets.Names = {
	Piles = "Piles",
	Cle = "Clé du cadenas",
	Sac = "Sac de provisions",
	Conserves = "Conserves",
	Pain = "Pain",
	Epingle = "Épingle à cheveux",
}

-- Objets de la boutique (icônes seulement, jamais posés dans l'internat).
Objets.Shop = { "PassePartout", "Trousseau", "Medaille", "Chaussons", "Sels", "Fusible", "Plan" }

local GLOW = {
	Piles = { Color3.fromRGB(200, 230, 160), 3.5 },
	Cle = { Color3.fromRGB(255, 214, 140), 4 },
	PassePartout = { Color3.fromRGB(255, 214, 140), 4 },
	Trousseau = { Color3.fromRGB(255, 214, 140), 4 },
	Medaille = { Color3.fromRGB(255, 214, 140), 4 },
	Chaussons = { Color3.fromRGB(255, 210, 150), 4 },
	Sels = { Color3.fromRGB(255, 210, 150), 4 },
	Fusible = { Color3.fromRGB(255, 230, 190), 4 },
	Plan = { Color3.fromRGB(255, 230, 190), 4 },
	Sac = { Color3.fromRGB(255, 210, 150), 6 },
	Conserves = { Color3.fromRGB(255, 210, 150), 6 },
	Pain = { Color3.fromRGB(255, 210, 150), 6 },
	Epingle = { Color3.fromRGB(255, 190, 190), 3 },
}

function Objets.build(kind: string, cf: CFrame?, icon: boolean?): Model
	local base = cf or CFrame.identity
	local m = Instance.new("Model")
	m.Name = kind
	local function part(
		name: string,
		size: Vector3,
		offset: CFrame,
		material: Enum.Material,
		color: Color3,
		shape: Enum.PartType?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = base * offset
		p.Material = material
		p.Color = color
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		if shape then
			p.Shape = shape
		end
		p.Parent = m
		return p
	end
	local body: Part = nil :: any
	if kind == "Piles" then
		-- Deux grosses piles couchées, bande de papier jaune, bornes en laiton.
		for i, z in { -0.2, 0.2 } do
			local tilt = CFrame.new(0, 0.2, z) * CFrame.Angles(0, math.rad(8 * i), 0)
			local cell = part(
				"Pile",
				Vector3.new(1, 0.38, 0.38),
				tilt,
				Enum.Material.SmoothPlastic,
				Color3.fromRGB(40, 44, 40),
				Enum.PartType.Cylinder
			)
			body = body or cell
			part(
				"Bande",
				Vector3.new(0.5, 0.4, 0.4),
				tilt,
				Enum.Material.SmoothPlastic,
				Color3.fromRGB(176, 150, 60),
				Enum.PartType.Cylinder
			)
			part(
				"Borne",
				Vector3.new(0.08, 0.16, 0.16),
				tilt * CFrame.new(0.54, 0, 0),
				Enum.Material.Metal,
				Color3.fromRGB(190, 170, 110),
				Enum.PartType.Cylinder
			)
		end
	elseif kind == "Epingle" then
		-- Un nœud de ruban rouge et son épingle (deux branches ondulées, la courbe au bout).
		local ribbon, dark = Color3.fromRGB(150, 34, 36), Color3.fromRGB(104, 20, 24)
		local steel = Color3.fromRGB(176, 178, 182)
		local fabric, metal = Enum.Material.Fabric, Enum.Material.Metal
		body = part("Noeud", Vector3.new(0.18, 0.14, 0.2), CFrame.new(-0.3, 0.09, 0), fabric, dark)
		for _, s in { -1, 1 } do
			local loop = CFrame.new(-0.3, 0.09, 0.22 * s) * CFrame.Angles(0, math.rad(18 * s), 0)
			part("Boucle", Vector3.new(0.3, 0.12, 0.3), loop, fabric, ribbon)
			local tail = CFrame.new(-0.52, 0.04, 0.16 * s) * CFrame.Angles(0, math.rad(-28 * s), 0)
			part("Pan", Vector3.new(0.4, 0.03, 0.12), tail, fabric, ribbon)
			part("Branche", Vector3.new(0.5, 0.045, 0.045), CFrame.new(0, 0.09, 0.07 * s), metal, steel)
			local wave = CFrame.new(0.42, 0.09, 0.09 * s) * CFrame.Angles(0, math.rad(8 * s), 0)
			part("Branche", Vector3.new(0.4, 0.045, 0.045), wave, metal, steel)
		end
		part("Courbe", Vector3.new(0.05, 0.05, 0.26), CFrame.new(0.62, 0.09, 0), metal, steel)
	elseif kind == "Conserves" then
		body = part(
			"Cageot",
			Vector3.new(1.8, 0.6, 1.2),
			CFrame.new(0, 0.3, 0),
			Enum.Material.WoodPlanks,
			Color3.fromRGB(128, 100, 70)
		)
		for i, x in { -0.5, 0, 0.5 } do
			local can = CFrame.new(x, 0.85, if i == 2 then 0.15 else -0.1) * CFrame.Angles(0, 0, math.rad(90))
			part(
				"Conserve",
				Vector3.new(0.6, 0.45, 0.45),
				can,
				Enum.Material.Metal,
				Color3.fromRGB(150, 154, 156),
				Enum.PartType.Cylinder
			)
			part(
				"Etiquette",
				Vector3.new(0.3, 0.47, 0.47),
				can,
				Enum.Material.SmoothPlastic,
				Color3.fromRGB(150, 50, 40),
				Enum.PartType.Cylinder
			)
		end
	elseif kind == "Pain" then
		body = part(
			"Panier",
			Vector3.new(1.6, 0.55, 1.1),
			CFrame.new(0, 0.28, 0),
			Enum.Material.Fabric,
			Color3.fromRGB(120, 92, 56)
		)
		part(
			"Torchon",
			Vector3.new(1.4, 0.06, 0.9),
			CFrame.new(0, 0.58, 0),
			Enum.Material.Fabric,
			Color3.fromRGB(190, 182, 160)
		)
		for i, x in { -0.4, 0.35 } do
			local loaf = CFrame.new(x, 0.75, if i == 1 then -0.1 else 0.15) * CFrame.Angles(0, math.rad(20 * i), 0)
			part("Pain", Vector3.new(0.9, 0.4, 0.5), loaf, Enum.Material.Sand, Color3.fromRGB(176, 128, 72))
		end
	elseif kind == "Sac" then
		body = part(
			"Sac",
			Vector3.new(1.5, 1.3, 1.2),
			CFrame.new(0, 0.85, 0),
			Enum.Material.Fabric,
			Color3.fromRGB(150, 118, 74)
		)
		part(
			"Col",
			Vector3.new(0.7, 0.35, 0.6),
			CFrame.new(0, 1.65, 0),
			Enum.Material.Fabric,
			Color3.fromRGB(120, 92, 56)
		)
		part(
			"Ficelle",
			Vector3.new(0.75, 0.1, 0.65),
			CFrame.new(0, 1.55, 0),
			Enum.Material.Fabric,
			Color3.fromRGB(70, 50, 30)
		)
		part(
			"Pain",
			Vector3.new(0.9, 0.4, 0.45),
			CFrame.new(0.2, 1.75, 0.1) * CFrame.Angles(0, 0, 0.5),
			Enum.Material.Sand,
			Color3.fromRGB(176, 128, 72)
		)
	elseif kind == "Cle" then
		-- La grosse clé en laiton du cadenas, avec son étiquette rouge (comme au tableau).
		local brass = Color3.fromRGB(176, 140, 64)
		body = part("Tige", Vector3.new(0.12, 0.8, 0.08), CFrame.new(0, 0.6, 0), Enum.Material.Metal, brass)
		part("Anneau", Vector3.new(0.34, 0.3, 0.08), CFrame.new(0, 1.1, 0), Enum.Material.Metal, brass)
		part("Panneton", Vector3.new(0.24, 0.16, 0.08), CFrame.new(0.12, 0.3, 0), Enum.Material.Metal, brass)
		part(
			"EtiquetteRouge",
			Vector3.new(0.3, 0.4, 0.03),
			CFrame.new(-0.22, 0.85, -0.02),
			Enum.Material.Fabric,
			Color3.fromRGB(184, 35, 27)
		)
	elseif kind == "PassePartout" then
		-- Clé de fer forgé à grand anneau trilobé (icône de la boutique).
		local iron = Color3.fromRGB(86, 82, 78)
		local dark = Color3.fromRGB(52, 50, 48)
		body = part(
			"Tige",
			Vector3.new(1.1, 0.09, 0.09), -- cylindre : sa longueur suit X, tourné à la verticale
			CFrame.new(0, 0.75, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Enum.Material.Metal,
			iron,
			Enum.PartType.Cylinder
		)
		for i = 0, 7 do
			local a = i * math.pi / 4
			part(
				"Anneau" .. i,
				Vector3.new(0.16, 0.07, 0.07),
				CFrame.new(math.cos(a) * 0.2, 1.52 + math.sin(a) * 0.2, 0) * CFrame.Angles(0, 0, a + math.pi / 2),
				Enum.Material.Metal,
				iron
			)
		end
		part("Bague", Vector3.new(0.16, 0.08, 0.14), CFrame.new(0, 1.28, 0), Enum.Material.Metal, dark)
		part("Panneton", Vector3.new(0.26, 0.24, 0.06), CFrame.new(0.15, 0.32, 0), Enum.Material.Metal, iron)
		part("Dent", Vector3.new(0.08, 0.08, 0.07), CFrame.new(0.24, 0.24, 0), Enum.Material.Metal, dark)
	elseif kind == "Trousseau" then
		-- Anneau de fer et trois clés (laiton, fer, cuivre) : le trousseau du surveillant.
		local iron = Color3.fromRGB(70, 68, 66)
		for i = 0, 11 do
			local a = i * math.pi / 6
			local p = part(
				"Anneau" .. i,
				Vector3.new(0.2, 0.06, 0.06),
				CFrame.new(math.cos(a) * 0.38, 1.45 + math.sin(a) * 0.38, 0) * CFrame.Angles(0, 0, a + math.pi / 2),
				Enum.Material.Metal,
				iron
			)
			if i == 9 then
				body = p
			end
		end
		local colors = { Color3.fromRGB(176, 140, 64), Color3.fromRGB(110, 106, 100), Color3.fromRGB(150, 92, 60) }
		for k, angle in { -0.42, 0, 0.42 } do
			local hang = CFrame.new(0, 1.07, 0) * CFrame.Angles(0, (k - 2) * 0.35, angle)
			local c = colors[k]
			part("Tige" .. k, Vector3.new(0.08, 0.72, 0.06), hang * CFrame.new(0, -0.5, 0), Enum.Material.Metal, c)
			part("Tete" .. k, Vector3.new(0.24, 0.2, 0.06), hang * CFrame.new(0, -0.1, 0), Enum.Material.Metal, c)
			part("Dents" .. k, Vector3.new(0.18, 0.14, 0.05), hang * CFrame.new(0.1, -0.78, 0), Enum.Material.Metal, c)
		end
	elseif kind == "Medaille" then
		-- Médaille dorée à trèfle en relief, pendue à sa chaînette.
		local gold = Color3.fromRGB(196, 160, 70)
		local face = CFrame.new(0, 0.7, 0) * CFrame.Angles(0, math.rad(90), 0) -- disque face à +Z
		body = part("Disque", Vector3.new(0.08, 0.9, 0.9), face, Enum.Material.Metal, gold, Enum.PartType.Cylinder)
		part(
			"Bord",
			Vector3.new(0.06, 1.0, 1.0),
			face * CFrame.new(-0.02, 0, 0),
			Enum.Material.Metal,
			Color3.fromRGB(150, 118, 48),
			Enum.PartType.Cylinder
		)
		for i = 0, 3 do
			local a = i * math.pi / 2 + math.pi / 4
			part(
				"Feuille" .. i,
				Vector3.new(0.2, 0.2, 0.2),
				CFrame.new(math.cos(a) * 0.12, 0.72 + math.sin(a) * 0.12, 0.06),
				Enum.Material.Metal,
				Color3.fromRGB(222, 190, 100),
				Enum.PartType.Ball
			)
		end
		part("Tige", Vector3.new(0.04, 0.2, 0.04), CFrame.new(0.02, 0.48, 0.06), Enum.Material.Metal, gold)
		part("Beliere", Vector3.new(0.12, 0.14, 0.06), CFrame.new(0, 1.24, 0), Enum.Material.Metal, gold)
		for i = 1, 4 do
			part(
				"Maille" .. i,
				Vector3.new(0.05, 0.12, 0.05),
				CFrame.new(0, 1.3 + i * 0.11, 0) * CFrame.Angles(0, if i % 2 == 0 then math.rad(90) else 0, 0),
				Enum.Material.Metal,
				gold
			)
		end
	elseif kind == "Chaussons" then
		-- Une paire de chaussons de feutre bordeaux, semelle sombre et pompon.
		local felt = Color3.fromRGB(110, 32, 36)
		local sole = Color3.fromRGB(46, 34, 28)
		for i, x in { -0.3, 0.3 } do
			local at = CFrame.new(x, 0, 0) * CFrame.Angles(0, math.rad(if i == 1 then 8 else -8), 0)
			local s1 = part(
				"Semelle" .. i,
				Vector3.new(0.42, 0.08, 1.0),
				at * CFrame.new(0, 0.04, 0),
				Enum.Material.Fabric,
				sole
			)
			body = body or s1
			part("Dessus" .. i, Vector3.new(0.4, 0.26, 0.56), at * CFrame.new(0, 0.2, 0.2), Enum.Material.Fabric, felt)
			part(
				"Talon" .. i,
				Vector3.new(0.4, 0.14, 0.12),
				at * CFrame.new(0, 0.14, -0.44),
				Enum.Material.Fabric,
				felt
			)
			part(
				"Pompon" .. i,
				Vector3.new(0.16, 0.16, 0.16),
				at * CFrame.new(0, 0.36, 0.3),
				Enum.Material.Fabric,
				Color3.fromRGB(150, 50, 50),
				Enum.PartType.Ball
			)
		end
	elseif kind == "Sels" then
		-- Flacon de pharmacie en verre brun, bouchon de liège, étiquette crème ; cristaux.
		body = part(
			"Flacon",
			Vector3.new(0.8, 0.5, 0.5),
			CFrame.new(0, 0.4, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Enum.Material.Glass,
			Color3.fromRGB(96, 52, 22),
			Enum.PartType.Cylinder
		)
		part(
			"Col",
			Vector3.new(0.18, 0.22, 0.22),
			CFrame.new(0, 0.88, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Enum.Material.Glass,
			Color3.fromRGB(96, 52, 22),
			Enum.PartType.Cylinder
		)
		part(
			"Bouchon",
			Vector3.new(0.16, 0.24, 0.24),
			CFrame.new(0, 1.04, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Enum.Material.Wood,
			Color3.fromRGB(176, 130, 82),
			Enum.PartType.Cylinder
		)
		part(
			"Etiquette",
			Vector3.new(0.34, 0.3, 0.03),
			CFrame.new(0, 0.42, 0.25),
			Enum.Material.SmoothPlastic,
			Color3.fromRGB(226, 214, 186)
		)
		part(
			"Bande",
			Vector3.new(0.34, 0.06, 0.035),
			CFrame.new(0, 0.5, 0.25),
			Enum.Material.SmoothPlastic,
			Color3.fromRGB(150, 40, 34)
		)
		for i, at in { Vector3.new(0.45, 0.03, 0.2), Vector3.new(0.55, 0.03, 0.05), Vector3.new(0.4, 0.03, -0.1) } do
			part(
				"Cristal" .. i,
				Vector3.new(0.06, 0.06, 0.06),
				CFrame.new(at),
				Enum.Material.Glass,
				Color3.fromRGB(240, 240, 236)
			)
		end
	elseif kind == "Fusible" then
		-- Fusible de porcelaine blanche à lames de laiton, et une bobine de fil de cuivre.
		local brass = Color3.fromRGB(176, 140, 64)
		body = part(
			"Porcelaine",
			Vector3.new(0.9, 0.3, 0.36),
			CFrame.new(0, 0.15, 0),
			Enum.Material.SmoothPlastic,
			Color3.fromRGB(236, 232, 222)
		)
		part(
			"Arete",
			Vector3.new(0.5, 0.08, 0.2),
			CFrame.new(0, 0.34, 0),
			Enum.Material.SmoothPlastic,
			Color3.fromRGB(220, 214, 200)
		)
		for i, x in { -0.52, 0.52 } do
			part("Lame" .. i, Vector3.new(0.2, 0.04, 0.16), CFrame.new(x, 0.12, 0), Enum.Material.Metal, brass)
			part(
				"Vis" .. i,
				Vector3.new(0.04, 0.1, 0.1),
				CFrame.new(x * 0.62, 0.32, 0) * CFrame.Angles(0, 0, math.rad(90)),
				Enum.Material.Metal,
				brass,
				Enum.PartType.Cylinder
			)
		end
		part(
			"Bobine",
			Vector3.new(0.16, 0.32, 0.32),
			CFrame.new(0.2, 0.16, 0.42) * CFrame.Angles(0, math.rad(90), 0),
			Enum.Material.Metal,
			Color3.fromRGB(176, 96, 58),
			Enum.PartType.Cylinder
		)
	elseif kind == "Plan" then
		-- Plan de l'internat plié en deux, traits d'encre, croix rouge et crayon.
		local paper = Color3.fromRGB(222, 208, 174)
		local ink = Color3.fromRGB(60, 52, 44)
		local fold = CFrame.new(0, 0.5, 0) * CFrame.Angles(math.rad(-25), 0, 0)
		body = part(
			"Feuille",
			Vector3.new(1.2, 0.02, 0.8),
			fold * CFrame.new(0, 0, -0.4),
			Enum.Material.SmoothPlastic,
			paper
		)
		part(
			"Rabat",
			Vector3.new(1.2, 0.02, 0.6),
			CFrame.new(0, 0.5, 0) * CFrame.Angles(math.rad(-70), 0, 0) * CFrame.new(0, 0, 0.3),
			Enum.Material.SmoothPlastic,
			Color3.fromRGB(210, 196, 160)
		)
		for i, spec in
			{
				{ Vector3.new(0.9, 0.025, 0.02), CFrame.new(0, 0.012, -0.2) },
				{ Vector3.new(0.02, 0.025, 0.5), CFrame.new(-0.2, 0.012, -0.45) },
				{ Vector3.new(0.02, 0.025, 0.5), CFrame.new(0.25, 0.012, -0.45) },
				{ Vector3.new(0.5, 0.025, 0.02), CFrame.new(0.15, 0.012, -0.6) },
			}
		do
			part("Trait" .. i, spec[1], fold * spec[2], Enum.Material.SmoothPlastic, ink)
		end
		for i, a in { 45, -45 } do
			part(
				"Croix" .. i,
				Vector3.new(0.18, 0.026, 0.035),
				fold * CFrame.new(0.4, 0.013, -0.45) * CFrame.Angles(0, math.rad(a), 0),
				Enum.Material.SmoothPlastic,
				Color3.fromRGB(184, 35, 27)
			)
		end
	else
		error("objet inconnu : " .. tostring(kind))
	end
	if not icon then
		local glow = Instance.new("PointLight")
		glow.Color = GLOW[kind][1]
		glow.Range = GLOW[kind][2]
		glow.Brightness = 0.5
		glow.Parent = body
	end
	m.PrimaryPart = body
	return m
end

return Objets
