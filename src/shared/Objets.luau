--[[
	Objets qu'on ramasse et qu'on garde dans son sac (inventaire) : le même modèle sert dans
	l'internat (PileService, ObjectiveService) et en icône dans l'inventaire (ViewportFrame
	d'InventoryController).

	  Objets.build(genre, cf?, icone?) → Model (PrimaryPart = pièce principale)
	    genre : « Piles », « Conserves », « Pain », « Sac » (sac de provisions), « Cle »
	    cf : pied de l'objet (posé au sol) ; icone = true : sans lueur
	  Objets.Kinds : liste des genres ; Objets.Names : nom affiché de chaque genre.

	Module pur (aucun require ni service).
]]

local Objets = {}

Objets.Kinds = { "Piles", "Cle", "Sac", "Conserves", "Pain" }
Objets.Names = {
	Piles = "Piles",
	Cle = "Clé du cadenas",
	Sac = "Sac de provisions",
	Conserves = "Conserves",
	Pain = "Pain",
}

local GLOW = {
	Piles = { Color3.fromRGB(200, 230, 160), 3.5 },
	Cle = { Color3.fromRGB(255, 214, 140), 4 },
	Sac = { Color3.fromRGB(255, 210, 150), 6 },
	Conserves = { Color3.fromRGB(255, 210, 150), 6 },
	Pain = { Color3.fromRGB(255, 210, 150), 6 },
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
