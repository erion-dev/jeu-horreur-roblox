--[[
	Lumières ajoutées chez chaque joueur (rien ne passe par le réseau) :
	  - rebond de la lampe torche : ce que vise le faisceau renvoie un peu de lumière de sa
	    couleur autour de lui (un rayon par image, une PointLight sans ombre) ;
	  - accoutumance au noir : lampe éteinte, une lueur bleutée à peine visible apparaît
	    lentement autour du joueur, et disparaît dès qu'il rallume ;
	  - halos dans la brume : un cône de lumière sous chaque lampe allumée de la carte, et un
	    rai de clair de lune devant chaque fenêtre (Beam, image Halo). Ils suivent la vraie
	    lumière : ils clignotent, s'éteignent avec le courant et flambent avec les éclairs ;
	  - lampes lointaines endormies (src/client/Lampes).
	Réglages : Config.Rendu (Rebond, Yeux, Halos) ; calculs : Shared/Lumiere.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assets = require(Shared:WaitForChild("Assets"))
local Config = require(Shared:WaitForChild("Config"))
local Lumiere = require(Shared:WaitForChild("Lumiere"))
local Etiquettes = require(script.Parent.Parent:WaitForChild("Etiquettes"))
local Lampes = require(script.Parent.Parent:WaitForChild("Lampes"))
local FlashlightController = require(script.Parent.FlashlightController)

local LumiereController = {}

local player = Players.LocalPlayer
local settings = Config.Rendu

-- ----------------------------------------------------------------- lampe torche

local bounce: PointLight, bounceAt: Attachment
local eyes: PointLight, eyesAt: Attachment
local adapted = 0
local shine = 0

local function carrier(name: string, range: number, color: Color3): (PointLight, Attachment)
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	attachment.Parent = workspace.Terrain
	local light = Instance.new("PointLight")
	light.Name = name
	light.Range = range
	light.Color = color
	light.Brightness = 0
	light.Shadows = false
	light.Enabled = false
	light.Parent = attachment
	return light, attachment
end

-- Un seul filtre pour le rayon de la lampe, refait quand on change de personnage.
local beam = RaycastParams.new()
beam.FilterType = Enum.RaycastFilterType.Exclude
local beamFor: Model? = nil

local function updateLamp(dt: number, camera: Camera)
	local free = camera:GetAttribute("Spectateur") ~= true and camera:GetAttribute("Cinematique") ~= true
	local on = free and FlashlightController.IsOn()
	local goal = 0
	if on then
		local character = player.Character
		if character ~= beamFor then
			beamFor = character
			beam.FilterDescendantsInstances = if character then { character } else {}
		end
		local from = camera.CFrame
		local range = Config.Flashlight.Range
		local hit = workspace:Raycast(from.Position, from.LookVector * range, beam)
		if hit then
			local rebound = settings.Rebond
			goal = Lumiere.bounce(hit.Distance, range) * rebound.Force
			bounceAt.WorldPosition = hit.Position + hit.Normal * rebound.Recul
			bounce.Color = Config.Flashlight.Color:Lerp(hit.Instance.Color, 0.45)
		end
	end
	shine += (goal - shine) * (1 - math.exp(-dt * 18))
	local lit = shine > 0.01
	if lit then
		bounce.Brightness = shine
	end
	if bounce.Enabled ~= lit then
		bounce.Enabled = lit
	end

	adapted = Lumiere.eyes(adapted, dt, free and not on, settings.Yeux)
	local dim = adapted > 0.02
	if dim then
		eyesAt.WorldPosition = camera.CFrame.Position
		eyes.Brightness = adapted * settings.Yeux.Force
	end
	if eyes.Enabled ~= dim then
		eyes.Enabled = dim
	end
end

-- ------------------------------------------------------------------------ halos

type Halo = {
	Part: BasePart,
	Light: Light,
	Beam: Beam,
	Position: Vector3,
	Full: number,
	Base: number,
	Alpha: number, -- opacité et couleur déjà posées (on ne les repose que si elles changent)
	Color: Color3,
}

local halos: { [BasePart]: Halo } = {}
local near: { Halo } = {}
local texture = ""

local function halo(
	part: BasePart,
	light: Light,
	full: number,
	from: CFrame,
	to: CFrame,
	w0: number,
	w1: number,
	base: number
)
	local a, b = Instance.new("Attachment"), Instance.new("Attachment")
	a.Name, b.Name = "HaloHaut", "HaloBas"
	a.Parent, b.Parent = part, part
	a.WorldCFrame, b.WorldCFrame = from, to
	local beam = Instance.new("Beam")
	beam.Name = "Halo"
	beam.Attachment0, beam.Attachment1 = a, b
	beam.Texture = texture
	beam.TextureMode = Enum.TextureMode.Stretch
	-- La moitié de l'image, du milieu (clair) vers le bord (transparent).
	beam.TextureLength = 0.5
	beam.TextureSpeed = 0
	beam:SetTextureOffset(0.5)
	beam.Width0, beam.Width1 = w0, w1
	beam.Segments = 1
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Color = ColorSequence.new(light.Color)
	beam.Transparency = NumberSequence.new(1)
	beam.Enabled = false
	beam.Parent = part
	halos[part] = {
		Part = part,
		Light = light,
		Beam = beam,
		Position = part.Position,
		Full = full,
		Base = base,
		Alpha = 0,
		Color = light.Color,
	}
end

local H = settings.Halos

-- La pièce est arrivée avant sa lumière : on revient la voir.
local function retry(equip: (Instance) -> (), part: Instance)
	task.delay(1, function()
		if part.Parent then
			equip(part)
		end
	end)
end

-- Cône sous une lampe allumée (étiquette « Lampe »). Sa pleine lumière est l'attribut Force
-- (Map/Builder) : Lampes règle déjà celle de la lumière d'après la distance.
local function lampHalo(part: Instance)
	local light = part:FindFirstChildOfClass("PointLight")
	local full = part:GetAttribute("Force")
	if not (part:IsA("BasePart") and typeof(full) == "number") or halos[part] then
		return
	elseif not light then
		retry(lampHalo, part)
		return
	end
	local bulb = part:IsA("Part") and part.Shape == Enum.PartType.Ball
	local at = CFrame.new(part.Position)
	local w0, w1 = if bulb then 0.9 else 3.4, if bulb then 7 else 9.5
	halo(part, light, full, at, at * CFrame.new(0, -H.Longueur, 0), w0, w1, H.Lampe)
end

-- Rai de clair de lune d'une fenêtre (étiquette « VitreDehors »).
local function windowHalo(part: Instance)
	local moon = part:FindFirstChildOfClass("SurfaceLight")
	if not part:IsA("BasePart") or halos[part] then
		return
	elseif not moon then
		retry(windowHalo, part)
		return
	end
	local face = part.CFrame
	local full = math.max(moon.Brightness, 0.01)
	halo(part, moon, full, face, face * CFrame.new(0, -4.5, -H.Longueur * 0.9), 4.2, 6.5, H.Fenetre)
end

local function forget(part: Instance)
	halos[part :: BasePart] = nil
end

-- Les halos assez proches pour être vus (les autres sont éteints).
local function sort(position: Vector3)
	table.clear(near)
	for _, h in halos do
		if (h.Position - position).Magnitude < H.Distance then
			table.insert(near, h)
		elseif h.Alpha > 0 then
			h.Alpha = 0
			h.Beam.Enabled = false
		end
	end
end

local function updateHalos(position: Vector3)
	for _, h in near do
		local light = h.Light
		local power = if light.Enabled then light.Brightness / h.Full else 0
		local far = math.clamp(2 - 2 * (h.Position - position).Magnitude / H.Distance, 0, 1)
		-- Un éclair multiplie la lumière d'une fenêtre : le rai s'éclaire aussi, sans blanchir.
		local alpha = (1 - h.Base) * math.min(power, 4) * far
		if alpha <= 0.003 then
			if h.Alpha > 0 then
				h.Alpha = 0
				h.Beam.Enabled = false
			end
			continue
		end
		if math.abs(alpha - h.Alpha) > 0.002 then
			if h.Alpha == 0 then
				h.Beam.Enabled = true
			end
			h.Alpha = alpha
			h.Beam.Transparency = NumberSequence.new(1 - alpha, 1 - alpha * 0.3)
		end
		local color = light.Color
		if color ~= h.Color then
			h.Color = color
			h.Beam.Color = ColorSequence.new(color)
		end
	end
end

function LumiereController.Start()
	if not settings.Actif then
		return
	end
	bounce, bounceAt = carrier("RebondLampe", settings.Rebond.Portee, Config.Flashlight.Color)
	eyes, eyesAt = carrier("Accoutumance", settings.Yeux.Portee, settings.Yeux.Couleur)

	local id = (Assets.Images :: { [string]: number }).Halo
	if id and id ~= 0 then
		texture = `rbxassetid://{id}`
		-- Quelques-uns par image : en préparer cent d'un coup se verrait.
		Etiquettes.watch("Lampe", lampHalo, forget, 3)
		Etiquettes.watch("VitreDehors", windowHalo, forget, 1)
	end

	local wait, nap = 0, 0
	RunService:BindToRenderStep("LumieresAjoutees", Enum.RenderPriority.Camera.Value + 2, function(dt)
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		updateLamp(dt, camera)
		wait -= dt
		if wait <= 0 then
			wait = 0.4
			sort(camera.CFrame.Position)
		end
		nap -= dt
		if nap <= 0 then
			nap = 0.2
			Lampes.update(camera.CFrame.Position)
		end
		updateHalos(camera.CFrame.Position)
	end)
end

return LumiereController
