--[[
	Ambiance côté client : les néons et ampoules marqués « Clignote » par la carte
	(Map/Builder) grésillent au hasard, avec parfois une coupure de une à deux secondes.

	Chaque joueur calcule son propre clignotement (rien ne passe par le réseau). Les lampes
	qui apparaissent plus tard (carte reconstruite, streaming) sont prises en compte.

	Fond sonore (son « AmbianceInternat », 2D, en boucle : vent, bâtiment qui craque, tuyaux) :
	Config.Sons.Ambiance dans l'internat, très bas au parloir, coupé pendant la cinématique.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Config = require(ReplicatedStorage.Shared.Config)
local Assets = require(ReplicatedStorage.Shared.Assets)

local AmbianceController = {}

local TAG = "Clignote"
local OFF_COLOR = Color3.fromRGB(86, 86, 82) -- même gris que les lampes éteintes de la carte

local running: { [BasePart]: boolean } = {}

local function flicker(part: BasePart)
	local rng = Random.new()
	local light = part:FindFirstChildOfClass("PointLight")
	local brightness = if light then light.Brightness else 1
	local attribute = part:GetAttribute("Couleur")
	local color = if typeof(attribute) == "Color3" then attribute else part.Color
	local isBulb = part:IsA("Part") and part.Shape == Enum.PartType.Ball
	local offMaterial = if isBulb then Enum.Material.Glass else Enum.Material.SmoothPlastic

	-- level : 0 éteinte, 1 pleine lumière (entre les deux : lumière faible et grésillante).
	local function set(level: number)
		local lit = level > 0
		part.Material = if lit then Enum.Material.Neon else offMaterial
		part.Color = if lit then color:Lerp(OFF_COLOR, 1 - level) else OFF_COLOR
		if light then
			light.Enabled = lit
			light.Brightness = brightness * level
		end
	end

	task.wait(rng:NextNumber(0, 4)) -- les lampes ne clignotent pas toutes en même temps
	while running[part] and part.Parent do
		task.wait(rng:NextNumber(1.5, 6))
		if not running[part] then
			break
		end
		for _ = 1, rng:NextInteger(2, 7) do
			set(0)
			task.wait(rng:NextNumber(0.03, 0.14))
			set(rng:NextNumber(0.35, 1))
			task.wait(rng:NextNumber(0.03, 0.2))
		end
		if rng:NextNumber() < 0.25 then
			set(0)
			task.wait(rng:NextNumber(0.6, 2.5))
		end
		set(1)
	end
end

local function add(instance: Instance)
	if instance:IsA("BasePart") and not running[instance] then
		running[instance] = true
		task.spawn(flicker, instance)
	end
end

local function remove(instance: Instance)
	if instance:IsA("BasePart") then
		running[instance] = nil
	end
end

local function startAmbience()
	local id = (Assets.Sons :: any).AmbianceInternat
	if typeof(id) ~= "number" or id == 0 then
		return
	end
	local player = Players.LocalPlayer
	local s = Instance.new("Sound")
	s.Name = "AmbianceInternat"
	s.SoundId = `rbxassetid://{id}`
	s.Looped = true
	s.Volume = 0
	s.Parent = SoundService
	s:Play()
	RunService.Heartbeat:Connect(function(dt)
		local camera = workspace.CurrentCamera
		local goal = Config.Sons.Ambiance
		if camera and camera:GetAttribute("Cinematique") == true then
			goal = 0 -- la cinématique a sa bande-son
		elseif player:GetAttribute("Etat") == "Attente" then
			goal = Config.Sons.AmbianceParloir
		end
		s.Volume += (goal - s.Volume) * (1 - math.exp(-dt * (if goal < s.Volume then 4 else 0.6)))
	end)
end

function AmbianceController.Start()
	task.spawn(startAmbience)
	CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(remove)
	for _, instance in CollectionService:GetTagged(TAG) do
		add(instance)
	end
end

return AmbianceController
