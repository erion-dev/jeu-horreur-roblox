--[[
	Lumières ajoutées chez chaque joueur (rien ne passe par le réseau) :
	  - rebond de la lampe torche : ce que vise le faisceau renvoie un peu de lumière de sa
	    couleur autour de lui (un rayon par image, une PointLight sans ombre) ;
	  - accoutumance au noir : lampe éteinte, une lueur bleutée à peine visible apparaît
	    lentement autour du joueur, et disparaît dès qu'il rallume ;
	  - halos dans la brume : un cône de lumière sous chaque lampe allumée de la carte, et un
	    rai de clair de lune devant chaque fenêtre (Beam, image Halo). Ils suivent la vraie
	    lumière : ils clignotent, s'éteignent avec le courant et flambent avec les éclairs.
	Réglages : Config.Rendu (Rebond, Yeux, Halos) ; calculs : Shared/Lumiere.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assets = require(Shared:WaitForChild("Assets"))
local Config = require(Shared:WaitForChild("Config"))
local Lumiere = require(Shared:WaitForChild("Lumiere"))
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

local function updateLamp(dt: number, camera: Camera)
	local free = camera:GetAttribute("Spectateur") ~= true and camera:GetAttribute("Cinematique") ~= true
	local on = free and FlashlightController.IsOn()
	local goal = 0
	if on then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = if player.Character then { player.Character } else {}
		local from = camera.CFrame
		local range = Config.Flashlight.Range
		local hit = workspace:Raycast(from.Position, from.LookVector * range, params)
		if hit then
			local rebound = settings.Rebond
			goal = Lumiere.bounce(hit.Distance, range) * rebound.Force
			bounceAt.WorldPosition = hit.Position + hit.Normal * rebound.Recul
			bounce.Color = Config.Flashlight.Color:Lerp(hit.Instance.Color, 0.45)
		end
	end
	shine += (goal - shine) * (1 - math.exp(-dt * 18))
	bounce.Brightness = shine
	bounce.Enabled = shine > 0.01

	adapted = Lumiere.eyes(adapted, dt, free and not on, settings.Yeux)
	eyesAt.WorldPosition = camera.CFrame.Position
	eyes.Brightness = adapted * settings.Yeux.Force
	eyes.Enabled = adapted > 0.02
end

-- ------------------------------------------------------------------------ halos

type Halo = { Part: BasePart, Light: Light, Beam: Beam, Full: number, Base: number }

local halos: { [BasePart]: Halo } = {}
local near: { Halo } = {}
local texture = ""

local function halo(part: BasePart, light: Light, from: CFrame, to: CFrame, w0: number, w1: number, base: number)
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
	halos[part] = { Part = part, Light = light, Beam = beam, Full = math.max(light.Brightness, 0.01), Base = base }
end

-- Lampes et fenêtres de la carte pas encore équipées ; renvoie combien il y en avait.
local function collect(): number
	local found = 0
	local folders = {}
	for _, name in { "Internat", "Parloir" } do
		local map = workspace:FindFirstChild(name)
		if map then
			table.insert(folders, map)
		end
	end
	local H = settings.Halos
	for _, map in folders do
		local lamps = map:FindFirstChild("Lumieres")
		for _, part in if lamps then lamps:GetDescendants() else {} do
			local light = part:IsA("BasePart") and part:FindFirstChildOfClass("PointLight")
			if part:IsA("BasePart") and light and not halos[part] and part:GetAttribute("Couleur") ~= nil then
				local bulb = part:IsA("Part") and part.Shape == Enum.PartType.Ball
				local at = CFrame.new(part.Position)
				local w0, w1 = if bulb then 0.9 else 3.4, if bulb then 7 else 9.5
				halo(part, light, at, at * CFrame.new(0, -H.Longueur, 0), w0, w1, H.Lampe)
				found += 1
			end
		end
		for _, part in map:GetDescendants() do
			if part:IsA("BasePart") and not halos[part] then
				local moon = part:FindFirstChildOfClass("SurfaceLight")
				if moon and part.Name == "Vitre" then
					local face = part.CFrame
					halo(part, moon, face, face * CFrame.new(0, -4.5, -H.Longueur * 0.9), 4.2, 6.5, H.Fenetre)
					found += 1
				end
			end
		end
	end
	return found
end

-- Les halos assez proches pour être vus (les autres sont éteints).
local function sort(position: Vector3)
	table.clear(near)
	for part, h in halos do
		if not part.Parent then
			halos[part] = nil
		elseif (part.Position - position).Magnitude < settings.Halos.Distance then
			table.insert(near, h)
		else
			h.Beam.Enabled = false
		end
	end
end

local function updateHalos(position: Vector3)
	for _, h in near do
		local power = if h.Light.Enabled then h.Light.Brightness / h.Full else 0
		local far = math.clamp(2 - 2 * (h.Part.Position - position).Magnitude / settings.Halos.Distance, 0, 1)
		-- Un éclair multiplie la lumière d'une fenêtre : le rai s'éclaire aussi, sans blanchir.
		local alpha = (1 - h.Base) * math.min(power, 4) * far
		h.Beam.Enabled = alpha > 0.003
		if h.Beam.Enabled then
			h.Beam.Transparency = NumberSequence.new(1 - alpha, 1 - alpha * 0.3)
			h.Beam.Color = ColorSequence.new(h.Light.Color)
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
		task.spawn(function()
			-- La carte arrive peu à peu : on repasse jusqu'à ne plus rien trouver de nouveau.
			local calm = 0
			while calm < 4 do
				calm = if collect() > 0 then 0 else calm + 1
				task.wait(4 + calm * 4)
			end
		end)
	end

	local wait = 0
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
		updateHalos(camera.CFrame.Position)
	end)
end

return LumiereController
