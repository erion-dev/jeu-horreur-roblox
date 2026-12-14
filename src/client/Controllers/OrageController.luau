--[[
	Orage (OrageService, Config.Orage) : à l'heure de chaque éclair (attribut « Eclair » de
	workspace : « heure;délai;force »), deux ou trois flashs bleutés illuminent les fenêtres
	(leur SurfaceLight) et tout l'internat (Lighting.Ambient), puis le tonnerre gronde après
	le délai (« Tonnerre » proche, « TonnerreLoin » sinon). Si Moui est dans le champ de vision,
	à moins de Config.Orage.Revele studs et sans mur entre nous, sa silhouette s'illumine une
	fraction de seconde (Highlight local, caché derrière les murs). La pluie tombe en boucle
	(son 2D « Pluie »). Rien pendant la cinématique.
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Assets = require(ReplicatedStorage.Shared.Assets)
local Config = require(ReplicatedStorage.Shared.Config)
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
local flashAt: number? = nil -- os.clock() du flash en cours
local strength = 1

local function inCinematic(): boolean
	local camera = workspace.CurrentCamera
	return camera ~= nil and camera:GetAttribute("Cinematique") == true
end

local function collectWindows()
	table.clear(windows)
	for _, name in { "Internat", "Parloir" } do
		local root = workspace:FindFirstChild(name)
		if root then
			for _, part in root:GetDescendants() do
				if part.Name == "Vitre" and part:IsA("BasePart") and part.Parent and part.Parent.Name == "Fenetre" then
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

local function flash(power: number)
	if inCinematic() then
		return
	end
	if #windows == 0 then
		collectWindows()
	end
	strength = power
	flashAt = os.clock()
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
	task.delay(math.max(0, wait), flash, p)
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

function OrageController.Start()
	if not O.Actif then
		return
	end
	baseAmbient, baseOutdoor = Lighting.Ambient, Lighting.OutdoorAmbient
	RunService.RenderStepped:Connect(function()
		if not flashAt then
			return
		end
		local t = os.clock() - flashAt
		if t > LENGTH then
			flashAt = nil
			apply(0)
		else
			apply(level(t) * strength)
		end
	end)
	workspace:GetAttributeChangedSignal("Eclair"):Connect(onStrike)
	task.spawn(startRain)
end

return OrageController
