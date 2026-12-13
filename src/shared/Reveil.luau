--[[
	Réveil mécanique des dortoirs : un objet à lancer pour attirer Moui ailleurs (ReveilService,
	ReveilController). Logique pure (aucun require), testée par dev/tests/reveil.test.luau :
	  - Reveil.build(options) : le modèle (boîtier émaillé rouge, cadran, deux cloches en
	    laiton, marteau, poignée, pieds, clé de remontage), toutes les pièces soudées au
	    « Corps », une boîte invisible (PrimaryPart, la seule qui touche le décor : une boîte
	    ne roule pas comme le cylindre du boîtier) ;
	  - Reveil.restOn(surface, scale) : où poser le modèle sur une surface (ses pieds dessus) ;
	  - Reveil.velocity(look, config) : vitesse de départ d'un lancer ;
	  - Reveil.flight(...) : point de chute sur un sol plat (pour régler la portée) ;
	  - Reveil.shake(t, scale) : tremblement quand il sonne (le marteau frappe les cloches).

	Repère du modèle : centre du boîtier, cadran vers -Z, Y vers le haut.
]]

local Reveil = {}

local M = Enum.Material
local CYLINDER = Enum.PartType.Cylinder
local BALL = Enum.PartType.Ball

local C = {
	Email = Color3.fromRGB(124, 36, 30), -- émail rouge écaillé
	Laiton = Color3.fromRGB(178, 142, 74),
	Cadran = Color3.fromRGB(214, 204, 176),
	Encre = Color3.fromRGB(30, 26, 24),
	Fonte = Color3.fromRGB(40, 40, 42),
}
Reveil.Colors = C

Reveil.Bottom = 0.56 -- du centre du boîtier au bas des pieds (échelle 1)
Reveil.Height = 1.42 -- hauteur totale (échelle 1)

export type Options = {
	Scale: number?,
	Anchored: boolean?,
	Name: string?,
}

-- Le cylindre de Roblox a son axe sur X : tourné pour que l'axe soit sur Z (cadran devant).
local FACE = CFrame.Angles(0, math.rad(90), 0)

function Reveil.build(options: Options?): Model
	local o: Options = options or {}
	local s = o.Scale or 1
	local model = Instance.new("Model")
	model.Name = o.Name or "Reveil"

	local body: Part? = nil
	local function part(
		name: string,
		size: Vector3,
		cf: CFrame,
		material: Enum.Material,
		color: Color3,
		shape: Enum.PartType?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size * s
		p.CFrame = CFrame.new(cf.Position * s) * (cf - cf.Position)
		p.Material = material
		p.Color = color
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if shape then
			p.Shape = shape
		end
		p.CastShadow = false
		if body ~= nil then
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.Massless = true
			p.Anchored = false
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = body
			weld.Part1 = p
			weld.Parent = p
		else
			p.Anchored = o.Anchored == true
		end
		p.Parent = model
		return p
	end

	local corps = part("Corps", Vector3.new(1.0, 2 * Reveil.Bottom, 0.5), CFrame.new(), M.SmoothPlastic, C.Email)
	corps.Transparency = 1
	body = corps
	local case = part("Boitier", Vector3.new(0.42, 0.95, 0.95), FACE, M.Metal, C.Email, CYLINDER)
	case.CastShadow = true
	part("Lunette", Vector3.new(0.06, 1.0, 1.0), CFrame.new(0, 0, -0.22) * FACE, M.Metal, C.Laiton, CYLINDER)
	part("Cadran", Vector3.new(0.03, 0.84, 0.84), CFrame.new(0, 0, -0.25) * FACE, M.SmoothPlastic, C.Cadran, CYLINDER)
	-- Repères de 12, 3, 6 et 9 h.
	for i = 0, 3 do
		local a = i * math.pi / 2
		local tall = i % 2 == 0
		part(
			"Repere",
			if tall then Vector3.new(0.05, 0.12, 0.02) else Vector3.new(0.12, 0.05, 0.02),
			CFrame.new(-math.sin(a) * 0.32, math.cos(a) * 0.32, -0.27),
			M.SmoothPlastic,
			C.Encre
		)
	end
	-- Aiguilles : 3 h 07, comme la légende de la cinématique. Vu de face (depuis -Z), la
	-- droite du cadran est vers -X.
	local function hand(name: string, length: number, width: number, angle: number)
		local a = math.rad(angle)
		local dir = Vector3.new(-math.sin(a), math.cos(a), 0)
		part(
			name,
			Vector3.new(width, length, 0.02),
			CFrame.new(dir * (length / 2 - 0.04) + Vector3.new(0, 0, -0.275)) * CFrame.Angles(0, 0, a),
			M.SmoothPlastic,
			C.Encre
		)
	end
	hand("AiguilleHeures", 0.24, 0.05, 93.5)
	hand("AiguilleMinutes", 0.34, 0.035, 42)
	part("Axe", Vector3.new(0.05, 0.06, 0.06), CFrame.new(0, 0, -0.285) * FACE, M.Metal, C.Laiton, CYLINDER)

	-- Cloches, leurs tiges et le marteau entre elles.
	for _, x in { -1, 1 } do
		part("Cloche", Vector3.new(0.46, 0.46, 0.46), CFrame.new(x * 0.3, 0.52, 0.02), M.Metal, C.Laiton, BALL)
		part(
			"Tige",
			Vector3.new(0.05, 0.22, 0.05),
			CFrame.new(x * 0.22, 0.44, 0.02) * CFrame.Angles(0, 0, x * math.rad(-30)),
			M.Metal,
			C.Fonte
		)
	end
	part("Marteau", Vector3.new(0.13, 0.13, 0.13), CFrame.new(0, 0.66, 0.02), M.Metal, C.Laiton, BALL)
	part("TigeMarteau", Vector3.new(0.035, 0.2, 0.035), CFrame.new(0, 0.55, 0.02), M.Metal, C.Fonte)
	-- Poignée en arceau.
	part("Poignee", Vector3.new(0.5, 0.06, 0.08), CFrame.new(0, 0.84, 0.06), M.Metal, C.Laiton)
	for _, x in { -1, 1 } do
		part("Poignee", Vector3.new(0.05, 0.2, 0.06), CFrame.new(x * 0.23, 0.75, 0.06), M.Metal, C.Laiton)
	end
	-- Pieds.
	for _, x in { -1, 1 } do
		part("Pied", Vector3.new(0.16, 0.16, 0.16), CFrame.new(x * 0.3, -0.48, 0), M.Metal, C.Laiton, BALL)
	end
	-- Clé de remontage, au dos.
	part("Cle", Vector3.new(0.06, 0.06, 0.2), CFrame.new(0, -0.05, 0.3), M.Metal, C.Laiton)
	part("Cle", Vector3.new(0.26, 0.13, 0.03), CFrame.new(0, -0.05, 0.4), M.Metal, C.Laiton)

	model.PrimaryPart = corps
	return model
end

-- Pivot du modèle posé debout sur une surface (repère `surface` : Y vers le haut, cadran vers
-- son -Z).
function Reveil.restOn(surface: CFrame, scale: number?): CFrame
	return surface * CFrame.new(0, Reveil.Bottom * (scale or 1), 0)
end

-- Vitesse de départ : dans la direction du regard, plus un élan vers le haut.
function Reveil.velocity(look: Vector3, config: { Vitesse: number, Elan: number }): Vector3
	local dir = if look.Magnitude > 1e-6 then look.Unit else Vector3.new(0, 0, -1)
	return dir * config.Vitesse + Vector3.new(0, config.Elan, 0)
end

-- Vol sans obstacle, depuis `origin` avec `velocity`, jusqu'au sol plat à `floorY` (gravité
-- `gravity` studs/s²). Renvoie le point de chute et la durée du vol.
function Reveil.flight(origin: Vector3, velocity: Vector3, gravity: number, floorY: number): (Vector3, number)
	local h = origin.Y - floorY
	local vy = velocity.Y
	local t = (vy + math.sqrt(math.max(vy * vy + 2 * gravity * h, 0))) / gravity
	return Vector3.new(origin.X + velocity.X * t, floorY, origin.Z + velocity.Z * t), t
end

-- Tremblement du réveil qui sonne (repère du modèle) : le marteau frappe 18 fois par seconde,
-- le boîtier vibre et sautille un peu sur ses pieds.
function Reveil.shake(t: number, scale: number?): CFrame
	local s = scale or 1
	local buzz = math.sin(t * 2 * math.pi * 18)
	local wobble = math.sin(t * 2 * math.pi * 2.3)
	local hop = math.abs(math.sin(t * 2 * math.pi * 9)) * 0.025 * s
	return CFrame.new(buzz * 0.012 * s, hop, 0) * CFrame.Angles(0, wobble * 0.05, buzz * 0.05)
end

return Reveil
