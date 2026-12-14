--[[
	Orage (OrageService, Config.Orage) : à l'heure de chaque éclair (attribut « Eclair » de
	workspace : « heure;délai;force »), deux ou trois flashs bleutés illuminent les fenêtres
	(leur SurfaceLight) et tout l'internat (Lighting.Ambient), puis le tonnerre gronde après
	le délai (« Tonnerre » proche, « TonnerreLoin » sinon). Si Moui est dans le champ de vision,
	à moins de Config.Orage.Revele studs et sans mur entre nous, sa silhouette s'illumine une
	fraction de seconde (Highlight local, caché derrière les murs). La pluie tombe en boucle
	(son 2D « Pluie »). Rien pendant la cinématique.
	Dehors, vu par les fenêtres : l'éclair tombe en néon (Shared/Foudre, local à chaque joueur)
	devant la fenêtre la plus proche, plus près quand l'orage est proche ; la brume
	(Atmosphere) et les nuages (Terrain.Clouds) s'illuminent. La pluie tombe dehors devant les
	fenêtres proches (ParticleEmitter, image « Pluie »).
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Assets = require(ReplicatedStorage.Shared.Assets)
local Config = require(ReplicatedStorage.Shared.Config)
local Foudre = require(ReplicatedStorage.Shared.Foudre)
local Son = require(ReplicatedStorage.Shared.Son)

local O = Config.Orage
local FLASH = Color3.fromRGB(205, 218, 255)
-- Flashs d'un éclair : début (s), durée à plein (s), force relative.
local PULSES = { { 0, 0.06, 0.55 }, { 0.14, 0.11, 1 }, { 0.36, 0.04, 0.4 } }
local LENGTH = 1.2

local OrageController = {}

local player = Players.LocalPlayer

type Window = { Light: SurfaceLight, Glass: BasePart, Brightness: number, Range: number, Color: Color3, Tint: Color3 }
local windows: { Window } = {}
local baseAmbient: Color3, baseOutdoor: Color3
local atmosphere: Atmosphere? = nil
local baseHaze: Color3, baseDecay: Color3 = Color3.new(), Color3.new()
local clouds: Clouds? = nil
local baseClouds = Color3.new()
local flashAt: number? = nil -- os.clock() du flash en cours
local strength = 1
local bolt: { BasePart } = {} -- néons de l'éclair en cours
local boltFolder: Folder? = nil

local function inCinematic(): boolean
	local camera = workspace.CurrentCamera
	return camera ~= nil and camera:GetAttribute("Cinematique") == true
end

-- Relève les fenêtres (sans toucher celles déjà connues : leurs valeurs de repos restent).
local function collectWindows()
	local known: { [BasePart]: boolean } = {}
	for i = #windows, 1, -1 do
		local w = windows[i]
		if w.Glass.Parent and w.Light.Parent then
			known[w.Glass] = true
		else
			table.remove(windows, i)
		end
	end
	for _, name in { "Internat", "Parloir" } do
		local root = workspace:FindFirstChild(name)
		if root then
			for _, part in root:GetDescendants() do
				if
					part.Name == "Vitre"
					and part:IsA("BasePart")
					and not known[part]
					and part.Parent
					and part.Parent.Name == "Fenetre"
				then
					local light = part:FindFirstChildOfClass("SurfaceLight")
					if light then
						table.insert(windows, {
							Light = light,
							Glass = part,
							Brightness = light.Brightness,
							Range = light.Range,
							Color = light.Color,
							Tint = part.Color,
						})
					end
				end
			end
		end
	end
end

local function level(t: number): number
	local best = 0
	for _, p in PULSES do
		local dt = t - p[1]
		if dt >= 0 then
			local v = if dt <= p[2] then 1 else math.exp(-(dt - p[2]) * 12)
			best = math.max(best, v * p[3])
		end
	end
	return best
end

local function apply(value: number)
	Lighting.Ambient = baseAmbient:Lerp(O.Ambiant, value)
	Lighting.OutdoorAmbient = baseOutdoor:Lerp(O.Ambiant, value * 0.8)
	if atmosphere then
		atmosphere.Color = baseHaze:Lerp(O.Ciel, value * 0.85)
		atmosphere.Decay = baseDecay:Lerp(O.Ciel, value * 0.6)
	end
	if not (clouds and clouds.Parent) then
		local terrain = workspace:FindFirstChildOfClass("Terrain")
		clouds = terrain and terrain:FindFirstChildOfClass("Clouds")
		if clouds then
			baseClouds = clouds.Color
		end
	end
	if clouds then
		clouds.Color = baseClouds:Lerp(O.Ciel, value)
	end
	for _, w in windows do
		if w.Light.Parent then
			w.Light.Brightness = w.Brightness + value * O.Fenetre
			w.Light.Range = w.Range + value * 18
			w.Light.Color = w.Color:Lerp(FLASH, math.min(1, value * 1.5))
			w.Glass.Color = w.Tint:Lerp(FLASH, value)
		end
	end
end

-- Moui dans le champ de vision, assez près, sans mur entre nous ?
local function visibleMoui(): Model?
	local camera = workspace.CurrentCamera
	local moui = CollectionService:GetTagged("Moui")[1]
	local root = moui and moui:FindFirstChild("HumanoidRootPart")
	if not (camera and moui and moui:IsA("Model") and root and root:IsA("BasePart")) then
		return nil
	end
	local from = camera.CFrame.Position
	for _, height in { 2.5, 0 } do
		local target = root.Position + Vector3.new(0, height, 0)
		local offset = target - from
		if offset.Magnitude <= O.Revele then
			local _, onScreen = camera:WorldToViewportPoint(target)
			if onScreen then
				local params = RaycastParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				params.FilterDescendantsInstances = { moui, player.Character :: any }
				params.RespectCanCollide = true
				if not workspace:Raycast(from, offset, params) then
					return moui
				end
			end
		end
	end
	return nil
end

local function reveal(moui: Model)
	local glow = Instance.new("Highlight")
	glow.Name = "Eclair"
	glow.DepthMode = Enum.HighlightDepthMode.Occluded
	glow.FillColor = FLASH
	glow.OutlineColor = Color3.new(1, 1, 1)
	glow.FillTransparency = 0.45
	glow.OutlineTransparency = 0
	glow.Parent = moui
	Son.play("Frisson", SoundService, Config.Sons.Frisson)
	local started = os.clock()
	local connection
	connection = RunService.RenderStepped:Connect(function()
		local t = (os.clock() - started) / O.Silhouette
		if t >= 1 or not glow.Parent then
			connection:Disconnect()
			glow:Destroy()
			return
		end
		local fade = t * t
		glow.FillTransparency = 0.45 + 0.55 * fade
		glow.OutlineTransparency = fade
	end)
end

-- Pied de l'éclair : derrière la fenêtre la plus proche de la caméra, dans l'axe du regard
-- au travers de la vitre (de ±Ecart), plus près quand l'orage est fort ; sinon quelque part
-- autour de l'internat.
local function boltSpot(power: number, seed: number): Vector3
	local rng = Random.new(seed)
	local near = math.clamp((1 - power) / 0.5, 0, 1) -- 0 = orage tout proche
	local camera = workspace.CurrentCamera
	local best: BasePart? = nil
	local from = if camera then camera.CFrame.Position else Vector3.zero
	if camera then
		local bestDistance = O.Proche
		for _, w in windows do
			local d = (w.Glass.Position - from).Magnitude
			if w.Glass.Parent and d < bestDistance then
				best, bestDistance = w.Glass, d
			end
		end
	end
	if best then
		-- Le devant de la vitre regarde la pièce : dehors = derrière.
		local look = best.CFrame.LookVector
		local out = Vector3.new(-look.X, 0, -look.Z).Unit
		local sight = Vector3.new(best.Position.X - from.X, 0, best.Position.Z - from.Z)
		if sight.Magnitude > 0.5 and sight.Unit:Dot(out) > 0.35 then
			out = sight.Unit
		end
		out = CFrame.Angles(0, rng:NextNumber(-O.Ecart, O.Ecart), 0):VectorToWorldSpace(out)
		local p = best.Position + out * (O.Distance[1] + (O.Distance[2] - O.Distance[1]) * near)
		return Vector3.new(p.X, 0, p.Z)
	end
	local a = rng:NextNumber(0, math.pi * 2)
	local d = rng:NextNumber(O.Autour[1], O.Autour[2])
	return Vector3.new(math.cos(a) * d, 0, math.sin(a) * d)
end

local function clearBolt()
	if boltFolder then
		boltFolder:Destroy()
		boltFolder = nil
	end
	table.clear(bolt)
end

local function drawBolt(power: number, seed: number)
	clearBolt()
	local folder = Instance.new("Folder")
	folder.Name = "EclairCiel"
	for _, s in Foudre.bolt(boltSpot(power, seed), O.Hauteur, seed) do
		local p = Instance.new("Part")
		p.Name = "Eclair"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.Neon
		p.Color = FLASH
		p.Transparency = 1
		p.Size = Vector3.new(s.w, s.w, (s.b - s.a).Magnitude + s.w * 0.5)
		p.CFrame = CFrame.lookAt((s.a + s.b) / 2, s.b)
		p.Parent = folder
		table.insert(bolt, p)
	end
	folder.Parent = workspace
	boltFolder = folder
end

local function flash(power: number, seed: number)
	if inCinematic() then
		return
	end
	if #windows == 0 then
		collectWindows()
	end
	strength = power
	flashAt = os.clock()
	drawBolt(power, seed)
	task.delay(PULSES[2][1], function()
		local moui = visibleMoui()
		if moui then
			reveal(moui)
		end
	end)
end

local function thunder(power: number)
	if inCinematic() then
		return
	end
	local key = if power > 0.8 then "Tonnerre" else "TonnerreLoin"
	Son.play(key, SoundService, Config.Sons.Tonnerre * (0.55 + 0.45 * power))
end

local function onStrike()
	local text = workspace:GetAttribute("Eclair")
	if typeof(text) ~= "string" then
		return
	end
	local at, delay, power = string.match(text, "^([%d%.%-]+);([%d%.]+);([%d%.]+)$")
	local t0, d, p = tonumber(at), tonumber(delay), tonumber(power)
	if not (t0 and d and p) then
		return
	end
	local wait = t0 - workspace:GetServerTimeNow()
	if wait < -1 then
		return -- ancien éclair (on vient d'arriver)
	end
	task.delay(math.max(0, wait), flash, p, math.floor(t0 * 1000) % 1000003)
	task.delay(math.max(0, wait + d), thunder, p)
end

local function startRain()
	local id = (Assets.Sons :: any).Pluie
	if typeof(id) ~= "number" or id == 0 then
		return
	end
	local s = Instance.new("Sound")
	s.Name = "Pluie"
	s.SoundId = `rbxassetid://{id}`
	s.Looped = true
	s.Volume = 0
	s.Parent = SoundService
	s:Play()
	RunService.Heartbeat:Connect(function(dt)
		local goal = if inCinematic() then 0 else Config.Sons.Pluie
		s.Volume += (goal - s.Volume) * (1 - math.exp(-dt * 1.5))
	end)
end

-- Pluie dehors : une averse (ParticleEmitter) devant chaque fenêtre, allumée quand la caméra
-- en est à moins de Pluie.Portee studs (les fenêtres arrivent avec la carte : relevées de
-- temps en temps).
local function rainOutside()
	local id = (Assets.Images :: any).Goutte
	if typeof(id) ~= "number" or id == 0 then
		return
	end
	local R = O.Pluie
	local folder = Instance.new("Folder")
	folder.Name = "Averses"
	folder.Parent = workspace
	local showers: { [BasePart]: ParticleEmitter } = {}
	local function add(glass: BasePart)
		local box = Instance.new("Part")
		box.Name = "Averse"
		box.Anchored = true
		box.CanCollide = false
		box.CanQuery = false
		box.CanTouch = false
		box.CastShadow = false
		box.Transparency = 1
		box.Size = Vector3.new(10, 0.2, 8)
		box.CFrame = glass.CFrame * CFrame.new(0, 6, 4.8) -- dehors : +Z local de la vitre
		local e = Instance.new("ParticleEmitter")
		e.Texture = `rbxassetid://{id}`
		e.EmissionDirection = Enum.NormalId.Bottom
		e.Orientation = Enum.ParticleOrientation.VelocityParallel
		e.Speed = NumberRange.new(R.Vitesse - 6, R.Vitesse + 6)
		e.Lifetime = NumberRange.new(0.26, 0.36)
		e.Acceleration = Vector3.new(3, -25, 0)
		e.Size = NumberSequence.new(1.7)
		e.Transparency = NumberSequence.new(0.35)
		e.Color = ColorSequence.new(Color3.fromRGB(176, 186, 206))
		e.LightEmission = 0.2
		e.LightInfluence = 0.75
		e.Rate = R.Debit
		e.Enabled = false
		e.Parent = box
		box.Parent = folder
		showers[glass] = e
	end
	local refresh = 0
	while true do
		task.wait(0.5)
		refresh -= 0.5
		if refresh <= 0 then
			refresh = 15
			collectWindows()
			for _, w in windows do
				if not showers[w.Glass] then
					add(w.Glass)
				end
			end
		end
		local camera = workspace.CurrentCamera
		local from = if camera then camera.CFrame.Position else Vector3.zero
		local hidden = inCinematic()
		for glass, e in showers do
			if not glass.Parent then
				(e.Parent :: Instance):Destroy()
				showers[glass] = nil
			else
				e.Enabled = not hidden and (glass.Position - from).Magnitude <= R.Portee
			end
		end
	end
end

function OrageController.Start()
	if not O.Actif then
		return
	end
	baseAmbient, baseOutdoor = Lighting.Ambient, Lighting.OutdoorAmbient
	atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then
		baseHaze, baseDecay = atmosphere.Color, atmosphere.Decay
	end
	RunService.RenderStepped:Connect(function()
		if not flashAt then
			return
		end
		local t = os.clock() - flashAt
		if t > LENGTH then
			flashAt = nil
			apply(0)
			clearBolt()
		else
			local v = level(t)
			apply(v * strength)
			for _, part in bolt do
				part.Transparency = 1 - math.min(1, v * 1.4)
			end
		end
	end)
	workspace:GetAttributeChangedSignal("Eclair"):Connect(onStrike)
	task.spawn(startRain)
	task.spawn(rainOutside)
end

return OrageController
