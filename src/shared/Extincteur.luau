--[[
	Extincteurs de l'internat (ExtincteurService, ExtincteurController). Logique pure (aucun
	require), testée par dev/tests/extincteur.test.luau :
	  - Extincteur.build({ Scale, Anchored, Name }) : le modèle (cylindre d'acier rouge, dôme,
	    poignée et goupille en laiton, tuyau noir, cornet, notice de papier) ; pièce principale
	    « Corps », boîte invisible, tout le reste soudé et sans masse. Pied en bas, devant -Z.
	    Attachement « Cornet » : d'où sort le jet.
	  - Extincteur.hit(eye, look, target, range, angle) : vrai si `target` est dans le jet ;
	  - Extincteur.blocked(clouds, from, to, now) : vrai si un nuage cache `to` à `from`
	    (clouds = { { Position, Radius, Ends } }).
]]

export type Cloud = { Position: Vector3, Radius: number, Ends: number }

local Extincteur = {}

Extincteur.Size = Vector3.new(0.9, 2.5, 1.1)

local RED = Color3.fromRGB(138, 26, 20)
local DARK = Color3.fromRGB(24, 22, 22)
local BRASS = Color3.fromRGB(168, 132, 70)
local PAPER = Color3.fromRGB(206, 194, 160)

function Extincteur.build(options: { Scale: number?, Anchored: boolean?, Name: string? }?): Model
	local o = options or {} :: any
	local k = o.Scale or 1
	local m = Instance.new("Model")
	m.Name = o.Name or "Extincteur"
	local body = Instance.new("Part")
	body.Name = "Corps"
	body.Size = Extincteur.Size * k
	body.Transparency = 1
	body.Anchored = o.Anchored == true
	body.CastShadow = false
	body.Parent = m

	local function piece(
		name: string,
		size: Vector3,
		at: CFrame,
		material: Enum.Material,
		color: Color3,
		shape: Enum.PartType?
	)
		local p = Instance.new("Part")
		p.Name = name
		if shape then
			p.Shape = shape
		end
		p.Size = size * k
		p.CFrame = CFrame.new(at.Position * k) * at.Rotation
		p.Material = material
		p.Color = color
		p.Anchored = o.Anchored == true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Massless = true
		p.CastShadow = size.Magnitude > 1.4
		p.Parent = m
		if not p.Anchored then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = body
			weld.Part1 = p
			weld.Parent = p
		end
		return p
	end
	local up = CFrame.Angles(0, 0, math.rad(90)) -- un cylindre debout (son axe est X)
	local metal, plastic = Enum.Material.Metal, Enum.Material.SmoothPlastic
	local cylinder = Enum.PartType.Cylinder
	piece("Cuve", Vector3.new(1.75, 0.8, 0.8), CFrame.new(0, -0.3, 0) * up, metal, RED, cylinder)
	piece("Dome", Vector3.new(0.78, 0.78, 0.78), CFrame.new(0, 0.56, 0), metal, RED, Enum.PartType.Ball)
	piece("Socle", Vector3.new(0.12, 0.86, 0.86), CFrame.new(0, -1.19, 0) * up, metal, DARK, cylinder)
	piece("Cercle", Vector3.new(0.07, 0.84, 0.84), CFrame.new(0, 0.42, 0) * up, metal, BRASS, cylinder)
	piece("Col", Vector3.new(0.3, 0.26, 0.26), CFrame.new(0, 1.0, 0) * up, metal, BRASS, cylinder)
	piece("Poignee", Vector3.new(0.12, 0.09, 0.72), CFrame.new(0, 1.2, 0.12) * CFrame.Angles(0.2, 0, 0), metal, DARK)
	piece("Levier", Vector3.new(0.1, 0.07, 0.6), CFrame.new(0, 1.06, 0.16) * CFrame.Angles(-0.1, 0, 0), metal, BRASS)
	piece("Goupille", Vector3.new(0.05, 0.2, 0.2), CFrame.new(0.12, 1.12, -0.05), metal, BRASS, cylinder)
	piece("Notice", Vector3.new(0.46, 0.62, 0.03), CFrame.new(0, -0.2, -0.4), plastic, PAPER)
	piece("Filet", Vector3.new(0.36, 0.08, 0.035), CFrame.new(0, 0, -0.4), plastic, RED)
	for i = 1, 3 do
		piece("Ligne", Vector3.new(0.34, 0.025, 0.035), CFrame.new(0, -0.1 - 0.1 * i, -0.4), plastic, DARK)
	end
	-- Tuyau : il descend le long de la cuve jusqu'au cornet.
	local rubber = Enum.Material.Rubber
	local hose = {
		Vector3.new(0, 1, -0.1),
		Vector3.new(0.34, 0.86, -0.25),
		Vector3.new(0.52, 0.3, -0.2),
		Vector3.new(0.5, -0.35, -0.2),
	}
	for i = 1, #hose - 1 do
		local a, b = hose[i], hose[i + 1]
		local x = (b - a).Unit
		local z = x:Cross(Vector3.yAxis)
		z = if z.Magnitude > 0.01 then z.Unit else Vector3.zAxis
		local at = CFrame.fromMatrix((a + b) / 2, x, z:Cross(x).Unit, z)
		piece("Tuyau", Vector3.new((b - a).Magnitude + 0.08, 0.11, 0.11), at, rubber, DARK, cylinder)
	end
	local horn = piece("Cornet", Vector3.new(0.5, 0.2, 0.2), CFrame.new(0.5, -0.55, -0.2) * up, rubber, DARK, cylinder)
	piece("Bouche", Vector3.new(0.1, 0.28, 0.28), CFrame.new(0.5, -0.82, -0.2) * up, metal, BRASS, cylinder)
	local nozzle = Instance.new("Attachment")
	nozzle.Name = "Jet"
	nozzle.Position = Vector3.new(-0.3, 0, 0) * k
	nozzle.Parent = horn
	m.PrimaryPart = body
	return m
end

-- La cible est-elle dans le cône du jet ? (angle : ouverture totale en degrés)
function Extincteur.hit(eye: Vector3, look: Vector3, target: Vector3, range: number, angle: number): boolean
	local to = target - eye
	local distance = to.Magnitude
	if distance > range then
		return false
	elseif distance < 3 then
		return true -- à bout portant
	end
	return to.Unit:Dot(look.Unit) >= math.cos(math.rad(angle / 2))
end

function Extincteur.blocked(clouds: { Cloud }, from: Vector3, to: Vector3, now: number): boolean
	local d = to - from
	local length = d:Dot(d)
	for _, cloud in clouds do
		if now < cloud.Ends then
			local t = if length > 1e-6 then math.clamp((cloud.Position - from):Dot(d) / length, 0, 1) else 0
			if (from + d * t - cloud.Position).Magnitude < cloud.Radius then
				return true
			end
		end
	end
	return false
end

return Extincteur
