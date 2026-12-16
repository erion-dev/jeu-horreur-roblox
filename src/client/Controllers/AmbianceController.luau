--[[
	Ambiance côté client : les néons et ampoules marqués « Clignote » par la carte
	(Map/Builder) grésillent au hasard, avec parfois une coupure de une à deux secondes.

	Chaque joueur calcule son propre clignotement (rien ne passe par le réseau). Les lampes
	qui apparaissent plus tard (carte reconstruite, streaming) sont prises en compte.

	Fond sonore (son « AmbianceInternat », 2D, en boucle : vent, bâtiment qui craque, tuyaux) :
	Config.Sons.Ambiance dans l'internat, très bas au parloir, coupé pendant la cinématique.

	Coupure de courant (attribut « Courant » de workspace, PowerService) : toutes les lampes
	de la carte (dossier Lumieres de l'internat) s'éteignent, l'image s'assombrit encore
	(Config.Courant.Exposition) et un message dit où relancer le groupe électrogène. Au retour du
	courant, chaque lampe reprend son état.

	AmbianceController.Lamps() : les lampes de la carte ; AmbianceController.Wave(lampes, pas,
	noir) : frisson des lampes (FrissonController) : elles s'éteignent une à une (une ampoule
	qui grille, « Claque »), restent éteintes `noir` secondes, puis se rallument ensemble.
	Chez soi seulement ; le clignotement de ces lampes attend la fin.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Assets = require(ReplicatedStorage.Shared.Assets)
local Son = require(ReplicatedStorage.Shared.Son)
local Kit = require(script.Parent.Parent:WaitForChild("Ui"):WaitForChild("Kit"))
local MessageController = require(script.Parent.MessageController)

local AmbianceController = {}

local TAG = "Clignote"
local OFF_COLOR = Color3.fromRGB(86, 86, 82) -- même gris que les lampes éteintes de la carte

local running: { [BasePart]: boolean } = {}
local held: { [BasePart]: boolean } = {} -- lampes éteintes par un frisson (Wave)
local powered = true
local saved: { [BasePart]: { Material: Enum.Material, Color: Color3, Lit: boolean } } = {}

-- Lampes de la carte : les pièces lumineuses (néon, ampoule) du dossier Lumieres.
local function lamps(): { BasePart }
	local list = {}
	local map = workspace:FindFirstChild("Internat")
	local folder = map and map:FindFirstChild("Lumieres")
	if folder then
		for _, part in folder:GetDescendants() do
			if part:IsA("BasePart") and part:GetAttribute("Couleur") ~= nil then
				table.insert(list, part)
			end
		end
	end
	return list
end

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
		if not powered or held[part] then
			continue -- pas de courant (ou un frisson) : la lampe reste éteinte
		end
		for _ = 1, rng:NextInteger(2, 7) do
			set(0)
			task.wait(rng:NextNumber(0.03, 0.14))
			set(if powered then rng:NextNumber(0.35, 1) else 0)
			task.wait(rng:NextNumber(0.03, 0.2))
		end
		if rng:NextNumber() < 0.25 then
			set(0)
			task.wait(rng:NextNumber(0.6, 2.5))
		end
		set(if powered then 1 else 0)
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

local OFF = Color3.fromRGB(86, 86, 82)
local exposure: number? = nil

local function setPower(on: boolean, announce: boolean)
	if on == powered then
		return
	end
	powered = on
	if not on then
		for _, part in lamps() do
			local light = part:FindFirstChildOfClass("PointLight")
			local color = part:GetAttribute("Couleur")
			saved[part] = if held[part] and typeof(color) == "Color3"
				then { Material = Enum.Material.Neon, Color = color, Lit = true } -- (éteinte par un frisson)
				else { Material = part.Material, Color = part.Color, Lit = light ~= nil and light.Enabled }
			part.Material = if part.Shape == Enum.PartType.Ball
				then Enum.Material.Glass
				else Enum.Material.SmoothPlastic
			part.Color = OFF
			if light then
				light.Enabled = false
			end
		end
	else
		for part, state in saved do
			if part.Parent then
				-- Une lampe qui clignote reprend sa couleur (son clignotement continue).
				local color = part:GetAttribute("Couleur")
				part.Material = state.Material
				part.Color = if running[part] and typeof(color) == "Color3" then color else state.Color
				local light = part:FindFirstChildOfClass("PointLight")
				if light then
					light.Enabled = state.Lit or running[part] == true
				end
			end
		end
		table.clear(saved)
	end
	-- L'image s'assombrit encore pendant la coupure.
	exposure = exposure or Lighting.ExposureCompensation
	local goal = (exposure :: number) + (if on then 0 else Config.Courant.Exposition)
	TweenService:Create(Lighting, TweenInfo.new(if on then 0.4 else 1.2), { ExposureCompensation = goal }):Play()
	if announce then
		if on then
			MessageController.Note("Le groupe électrogène tourne : le courant est revenu.")
		else
			Son.play("Coupure", SoundService, Config.Sons.Coupure)
			MessageController.Alert(
				"LE COURANT A SAUTÉ",
				"Moui a coupé le courant. Relance le groupe électrogène au sous-sol : escalier de la cuisine.",
				Kit.Colors.SangVif,
				6
			)
		end
	end
end

function AmbianceController.Lamps(): { BasePart }
	return lamps()
end

-- Frisson : les lampes s'éteignent une à une (dans l'ordre de la liste), puis se rallument
-- toutes ensemble. Faux si le courant est coupé (rien ne se passe).
function AmbianceController.Wave(list: { BasePart }, step: number, dark: number): boolean
	if not powered then
		return false
	end
	task.spawn(function()
		for _, part in list do
			if not powered then
				break
			end
			held[part] = true
			local light = part:FindFirstChildOfClass("PointLight")
			part.Material = if part:IsA("Part") and part.Shape == Enum.PartType.Ball
				then Enum.Material.Glass
				else Enum.Material.SmoothPlastic
			part.Color = OFF_COLOR
			if light then
				light.Enabled = false
			end
			Son.play("Claque", part, Config.Sons.Claque, 60)
			task.wait(step)
		end
		task.wait(dark)
		for _, part in list do
			if held[part] then
				held[part] = nil
				local color = part:GetAttribute("Couleur")
				if powered and part.Parent then
					part.Material = Enum.Material.Neon
					part.Color = if typeof(color) == "Color3" then color else part.Color
					local light = part:FindFirstChildOfClass("PointLight")
					if light then
						light.Enabled = true
					end
				end
			end
		end
	end)
	return true
end

function AmbianceController.Start()
	workspace:GetAttributeChangedSignal("Courant"):Connect(function()
		setPower(workspace:GetAttribute("Courant") ~= false, true)
	end)
	if workspace:GetAttribute("Courant") == false then
		setPower(false, false)
	end
	task.spawn(startAmbience)
	CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(remove)
	for _, instance in CollectionService:GetTagged(TAG) do
		add(instance)
	end
end

return AmbianceController
