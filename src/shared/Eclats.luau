--[[
	Bouts de verre par terre (VerreService) : éclats triangulaires de vitre, débris de
	bouteilles (cul, goulot, morceaux bombés). Rien ne touche ni ne gêne la marche : la zone
	qui fait du bruit est à part (étiquette SolBruyant, SolService).

	  Eclats.build(parent, cf, largeur, profondeur, graine) → nombre de pièces posées
	    cf : centre de la bande, au ras du sol ; largeur le long de X local, profondeur le
	    long de Z local. Même graine : mêmes éclats.

	Module pur (aucun require ni service) : testé par dev/tests/verre.test.luau.
]]

local Eclats = {}

local PANE = { Color3.fromRGB(170, 192, 198), Color3.fromRGB(150, 176, 184), Color3.fromRGB(190, 206, 210) }
local BOTTLE = { Color3.fromRGB(70, 96, 52), Color3.fromRGB(104, 66, 34) } -- vert, brun

Eclats.Density = 1.6 -- éclats par stud carré

local function part(
	className: string,
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3
): BasePart
	local p = Instance.new(className) :: BasePart
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Glass
	p.Color = color
	p.Transparency = 0.32
	p.Reflectance = 0.2
	p.Parent = parent
	return p
end

function Eclats.build(parent: Instance, cf: CFrame, width: number, depth: number, seed: number): number
	local state = math.floor(math.abs(seed)) % 2147483646 + 1
	local function rand(): number
		state = (state * 16807) % 2147483647
		return state / 2147483647
	end
	local function within(margin: number): (number, number)
		-- Plus dense au milieu de la bande, quelques éclats qui ont glissé plus loin.
		local u = (rand() + rand()) / 2 - 0.5
		return (rand() - 0.5) * (width - margin), u * (depth - margin) * 1.15
	end
	local count = 0

	-- Éclats de vitre : triangles plats (WedgePart couché), quelques-uns relevés.
	local n = math.max(6, math.floor(width * depth * Eclats.Density))
	for i = 1, n do
		local x, z = within(0.4)
		local big = i % 7 == 0
		local a = if big then 0.5 + rand() * 0.5 else 0.12 + rand() * 0.32
		local b = if big then 0.35 + rand() * 0.45 else 0.1 + rand() * 0.28
		local lifted = rand() < 0.12
		local tilt = if lifted then math.rad(14 + rand() * 20) else math.rad(rand() * 4 - 2)
		local y = if lifted then 0.06 + a * 0.15 else 0.014 + rand() * 0.01
		local where = cf
			* CFrame.new(x, y, z)
			* CFrame.Angles(0, rand() * 2 * math.pi, 0)
			* CFrame.Angles(tilt, 0, math.rad(rand() * 4 - 2))
			-- WedgePart : triangle dans le plan YZ ; couché à plat dans XZ.
			* CFrame.Angles(0, 0, math.pi / 2)
		part("WedgePart", parent, "Eclat", Vector3.new(0.02, a, b), where, PANE[1 + (i % #PANE)])
		count += 1
	end

	-- Bouteilles cassées : un cul, un goulot, des morceaux bombés de la même couleur.
	local bottles = math.max(1, math.floor(width / 5))
	for k = 1, bottles do
		local color = BOTTLE[1 + (k % #BOTTLE)]
		local x, z = within(1.2)
		local base = cf * CFrame.new(x, 0, z) * CFrame.Angles(0, rand() * 2 * math.pi, 0)
		local bottom = part(
			"Part",
			parent,
			"CulDeBouteille",
			Vector3.new(0.32, 0.5, 0.5),
			base * CFrame.new(0, 0.16, 0) * CFrame.Angles(0, 0, math.pi / 2),
			color
		)
		bottom.Shape = Enum.PartType.Cylinder
		bottom.Transparency = 0.2
		local neck = part(
			"Part",
			parent,
			"Goulot",
			Vector3.new(0.7, 0.2, 0.2),
			base * CFrame.new(0.9 + rand() * 0.4, 0.1, 0.5 + rand() * 0.3) * CFrame.Angles(0, rand() * math.pi, 0),
			color
		)
		neck.Shape = Enum.PartType.Cylinder
		neck.Transparency = 0.2
		count += 2
		for j = 1, 5 do
			local r = 0.4 + rand() * 0.9
			local ang = rand() * 2 * math.pi
			local piece = part(
				"Part",
				parent,
				"MorceauDeBouteille",
				Vector3.new(0.05, 0.16 + rand() * 0.14, 0.2 + rand() * 0.2),
				base
					* CFrame.new(math.cos(ang) * r, 0.07, math.sin(ang) * r)
					* CFrame.Angles(0, rand() * math.pi, math.rad(60 + rand() * 50)),
				color
			)
			piece.Transparency = 0.25
			count += 1
			if j > 3 and rand() < 0.5 then
				break
			end
		end
	end
	return count
end

return Eclats
