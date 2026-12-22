--[[
	Ambiance côté client : les néons et ampoules marqués « Clignote » par la carte
	(Map/Builder) grésillent au hasard, avec parfois une coupure de une à deux secondes.

	Chaque joueur calcule son propre clignotement (rien ne passe par le réseau), pour les lampes
	assez proches seulement.

	Fond sonore (son « AmbianceInternat », 2D, en boucle : vent, bâtiment qui craque, tuyaux) :
	Config.Sons.Ambiance dans l'internat, très bas au parloir, coupé pendant la cinématique.

	Coupure de courant (attribut « Courant » de workspace, PowerService) : toutes les lampes
	de l'internat s'éteignent (src/client/Lampes), l'image s'assombrit encore
	(Config.Courant.Exposition) et un message dit où relancer le groupe électrogène. Au retour du
	courant, elles se rallument de proche en proche.

	AmbianceController.Wave(lampes, pas, noir) : frisson des lampes (FrissonController) : elles s'éteignent une à une (une ampoule
	qui grille, « Claque »), restent éteintes `noir` secondes, puis se rallument ensemble.
	Chez soi seulement ; le clignotement de ces lampes attend la fin.
]]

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
local Etiquettes = require(script.Parent.Parent:WaitForChild("Etiquettes"))
local Lampes = require(script.Parent.Parent:WaitForChild("Lampes"))
local MessageController = require(script.Parent.MessageController)

local AmbianceController = {}

local TAG = "Clignote"

local running: { [BasePart]: boolean } = {}
local held: { [BasePart]: boolean } = {} -- lampes éteintes par un frisson (Wave)
local powered = true

-- Une lampe qui grésille : seulement quand on est assez près pour la voir, et seulement en
-- luminosité (Lampes).
local function flicker(part: BasePart)
	local rng = Random.new()
	task.wait(rng:NextNumber(0, 4)) -- les lampes ne clignotent pas toutes en même temps
	while running[part] and part.Parent do
		task.wait(rng:NextNumber(1.5, 6))
		if not running[part] then
			break
		end
		if not powered or held[part] or not Lampes.near(part) then
			continue -- pas de courant, un frisson, ou trop loin
		end
		-- (un frisson commencé entre-temps garde la main)
		local function set(level: number, least: number, most: number)
			if not held[part] then
				Lampes.set(part, level)
				task.wait(rng:NextNumber(least, most))
			end
		end
		for _ = 1, rng:NextInteger(2, 7) do
			set(0, 0.03, 0.14)
			set(rng:NextNumber(0.35, 1), 0.03, 0.2)
		end
		if rng:NextNumber() < 0.25 then
			set(0, 0.6, 2.5)
		end
		set(1, 0, 0)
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

local exposure: number? = nil

local function setPower(on: boolean, announce: boolean)
	if on == powered then
		return
	end
	powered = on
	Lampes.power(on)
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
			Lampes.set(part, 0)
			Son.play("Claque", part, Config.Sons.Claque, 60)
			task.wait(step)
		end
		task.wait(dark)
		for _, part in list do
			if held[part] then
				held[part] = nil
				Lampes.set(part, 1)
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
	Etiquettes.watch(TAG, add, remove)
end

return AmbianceController
