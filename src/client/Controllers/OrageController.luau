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

	Rien n'est cherché ni fabriqué au moment d'un éclair : les fenêtres viennent de l'étiquette
	« VitreDehors », les néons et la silhouette sont prêts d'avance et resservent. L'image ne
	change que par paliers (Config.Orage.Paliers), et seulement pour les fenêtres proches.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Assets = require(ReplicatedStorage.Shared.Assets)
local Config = require(ReplicatedStorage.Shared.Config)
local Foudre = require(ReplicatedStorage.Shared.Foudre)
local Lumiere = require(ReplicatedStorage.Shared.Lumiere)
local Son = require(ReplicatedStorage.Shared.Son)
local Etiquettes = require(script.Parent.Parent:WaitForChild("Etiquettes"))

local O = Config.Orage
local FLASH = Color3.fromRGB(205, 218, 255)
-- Flashs d'un éclair : début (s), durée à plein (s), force relative.
local PULSES = { { 0, 0.06, 0.55 }, { 0.14, 0.11, 1 }, { 0.36, 0.04, 0.4 } }
local LENGTH = 1.2

local OrageController = {}

local player = Players.LocalPlayer

type Window = {
	Light: SurfaceLight,
	Glass: BasePart,
	Position: Vector3,
	Brightness: number,
	Range: number,
	Color: Color3,
	Tint: Color3,
}
local windows: { Window } = {}
local baseAmbient: Color3, baseOutdoor: Color3
local atmosphere: Atmosphere? = nil
local baseHaze: Color3, baseDecay: Color3 = Color3.new(), Color3.new()
local clouds: Clouds? = nil
local baseClouds = Color3.new()
local flashAt: number? = nil -- os.clock() du flash en cours
local strength = 1
local shown = 0 -- palier de l'éclair affiché
local lit: { Window } = {} -- fenêtres que l'éclair illumine
local pool: { BasePart } = {} -- néons prêts, rangés loin sous la carte quand ils ne servent pas
local boltSize = 0 -- nombre de néons de l'éclair en cours
local STORE = CFrame.new(0, -300, 0)
local sky: Folder -- les néons et la silhouette, créés chez ce joueur seulement
local glow: Highlight? = nil -- silhouette de Moui, prête d'avance

local function inCinematic(): boolean
	local camera = workspace.CurrentCamera
	return camera ~= nil and camera:GetAttribute("Cinematique") == true
end

local function addWindow(part: Instance)
	if not part:IsA("BasePart") then
		return
	end
	local light = part:FindFirstChildOfClass("SurfaceLight")
	if not light then
		task.delay(1, function() -- la vitre arrive avant sa lumière
			if part.Parent then
				addWindow(part)
			end
		end)
		return
	end
	table.insert(windows, {
		Light = light,
		Glass = part,
		Position = part.Position,
		Brightness = light.Brightness,
		Range = light.Range,
		Color = light.Color,
		Tint = part.Color,
	})
end

local function removeWindow(part: Instance)
	for i = #windows, 1, -1 do
		if windows[i].Glass == part then
			table.remove(windows, i)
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
	for _, w in lit do
		w.Light.Brightness = w.Brightness + value * O.Fenetre
		w.Light.Color = w.Color:Lerp(FLASH, math.min(1, value * 1.5))
		w.Glass.Color = w.Tint:Lerp(FLASH, value)
	end
end

-- Les fenêtres assez proches pour l'éclair qui commence ; leur lumière porte plus loin jusqu'à la
-- fin de l'éclair.
local function lightWindows()
	local camera = workspace.CurrentCamera
	local from = if camera then camera.CFrame.Position else Vector3.zero
	for _, w in windows do
		if (w.Position - from).Magnitude <= O.Vitres and not table.find(lit, w) then
			table.insert(lit, w)
			w.Light.Range = w.Range + 18
		end
	end
end

local function restWindows()
	for _, w in lit do
		w.Light.Range = w.Range
	end
	table.clear(lit)
end

-- Moui dans le champ de vision, assez près, sans mur entre nous ?
local function visibleMoui(): Model?
	local camera = workspace.CurrentCamera
	local moui = Etiquettes.first("Moui")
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

-- La silhouette est créée dès le début, éteinte : la première qu'on allume en pleine partie
-- figerait l'image le temps de préparer son effet.
local function silhouette(): Highlight
	local h = glow
	if h and h.Parent then
		return h
	end
	local new = Instance.new("Highlight")
	new.Name = "Eclair"
	new.DepthMode = Enum.HighlightDepthMode.Occluded
	new.FillColor = FLASH
	new.OutlineColor = Color3.new(1, 1, 1)
	new.Enabled = false
	new.Parent = sky
	glow = new
	return new
end

local function reveal(moui: Model)
	local h = silhouette()
	h.FillTransparency = 0.45
	h.OutlineTransparency = 0
	h.Adornee = moui
	h.Enabled = true
	Son.play("Frisson", SoundService, Config.Sons.Frisson)
	local started = os.clock()
	local connection
	connection = RunService.RenderStepped:Connect(function()
		local t = (os.clock() - started) / O.Silhouette
		if t >= 1 or not moui.Parent then
			connection:Disconnect()
			h.Enabled = false
			h.Adornee = nil
			return
		end
		local fade = t * t
		h.FillTransparency = 0.45 + 0.55 * fade
		h.OutlineTransparency = fade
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
			local d = (w.Position - from).Magnitude
			if d < bestDistance then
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
	for i = 1, boltSize do
		pool[i].Transparency = 1
		pool[i].CFrame = STORE
	end
	boltSize = 0
end

-- Les néons d'un éclair (Foudre.bolt en demande une quarantaine au plus), un par image au début.
local function preparePool()
	for _ = 1, Foudre.Max do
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
		p.CFrame = STORE
		p.Parent = sky
		table.insert(pool, p)
		RunService.Heartbeat:Wait()
	end
end

local function drawBolt(power: number, seed: number)
	clearBolt()
	for _, s in Foudre.bolt(boltSpot(power, seed), O.Hauteur, seed) do
		local p = pool[boltSize + 1]
		if not p then
			break
		end
		boltSize += 1
		p.Size = Vector3.new(s.w, s.w, (s.b - s.a).Magnitude + s.w * 0.5)
		p.CFrame = CFrame.lookAt((s.a + s.b) / 2, s.b)
	end
end

local function flash(power: number, seed: number)
	if inCinematic() then
		return
	end
	lightWindows()
	strength = power
	flashAt = os.clock()
	shown = -1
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
-- en est à moins de Pluie.Portee studs.
local function rainOutside()
	local id = (Assets.Images :: any).Goutte
	if typeof(id) ~= "number" or id == 0 then
		return
	end
	local R = O.Pluie
	local folder = Instance.new("Folder")
	folder.Name = "Averses"
	folder.Parent = workspace
	local showers: { [BasePart]: { Emitter: ParticleEmitter, Position: Vector3 } } = {}
	local function add(glass: Instance)
		if not glass:IsA("BasePart") then
			return
		end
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
		showers[glass] = { Emitter = e, Position = glass.Position }
	end
	Etiquettes.watch("VitreDehors", add, function(glass)
		local s = showers[glass :: BasePart]
		if s then
			(s.Emitter.Parent :: Instance):Destroy()
			showers[glass :: BasePart] = nil
		end
	end, 1)
	while true do
		task.wait(0.5)
		local camera = workspace.CurrentCamera
		local from = if camera then camera.CFrame.Position else Vector3.zero
		local hidden = inCinematic()
		for _, s in showers do
			local on = not hidden and (s.Position - from).Magnitude <= R.Portee
			if s.Emitter.Enabled ~= on then
				s.Emitter.Enabled = on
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
			shown = 0
			apply(0)
			restWindows()
			clearBolt()
			return
		end
		local v = Lumiere.step(level(t), O.Paliers)
		if v ~= shown then
			shown = v
			apply(v * strength)
			local clear = 1 - math.min(1, v * 1.4)
			for i = 1, boltSize do
				pool[i].Transparency = clear
			end
		end
	end)
	Etiquettes.watch("VitreDehors", addWindow, removeWindow)
	sky = Instance.new("Folder")
	sky.Name = "EclairCiel"
	sky.Parent = workspace
	silhouette()
	task.spawn(preparePool)
	workspace:GetAttributeChangedSignal("Eclair"):Connect(onStrike)
	task.spawn(startRain)
	task.spawn(rainOutside)
end

return OrageController
