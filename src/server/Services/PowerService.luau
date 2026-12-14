--[[
	Courant de l'internat (Config.Courant).

	  Moui coupe parfois le courant : une première fois Config.Courant.Premiere secondes
	  après son réveil, puis Config.Courant.Ensuite secondes après chaque retour du courant,
	  seulement s'il ne poursuit ni n'emporte personne. Attribut « Courant » de workspace
	  (true / false) : les clients éteignent néons et ampoules (AmbianceController).
	  Disjoncteur (modèle étiqueté « Disjoncteur », chaufferie du sous-sol) : manette
	  « Levier » baissée et voyant rouge quand le courant est coupé. Invite « Réarmer »
	  (maintenir E, style Custom, étiquette « DisjoncteurInvite ») seulement pendant une
	  coupure : le courant revient avec un claquement que Moui entend.
	  Nouvelle partie : le courant revient (CageService.OnDefeat).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Son = require(ReplicatedStorage.Shared.Son)
local CageService = require(script.Parent:WaitForChild("CageService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local K = Config.Courant

local PowerService = {}

local GREEN = Color3.fromRGB(60, 220, 90)
local RED = Color3.fromRGB(230, 40, 30)
local CALM = { Ronde = true, Fouille = true, Alerte = true }

local on = true
local nextCut: number? = nil
local lever: BasePart? = nil
local leverUp: CFrame? = nil
local lamp: BasePart? = nil
local prompt: ProximityPrompt? = nil
local rng = Random.new()

local function show()
	workspace:SetAttribute("Courant", on)
	if lever and leverUp then
		lever.CFrame = if on then leverUp else leverUp * CFrame.new(0, -1.1, 0)
	end
	if lamp then
		lamp.Color = if on then GREEN else RED
		local light = lamp:FindFirstChildOfClass("PointLight")
		if light then
			light.Color = lamp.Color
		end
	end
	if prompt then
		prompt.Enabled = not on
	end
end

-- Délai tiré au hasard, plus court en Cauchemar et plus long en Facile (attribut
-- « Difficulte » de workspace).
local function between(range: { number }): number
	local level = Difficulte.level(Config.Difficulte, workspace:GetAttribute("Difficulte"))
	return rng:NextNumber(range[1], range[2]) * level.Coupure
end

function PowerService.IsOn(): boolean
	return on
end

function PowerService.Cut()
	if not on then
		return
	end
	on = false
	nextCut = nil
	show()
end

function PowerService.Restore(quiet: boolean?)
	if on then
		return
	end
	on = true
	nextCut = os.clock() + between(K.Ensuite)
	show()
	if not quiet and lever then
		NoiseService.Emit(lever.Position, K.BruitRearme, 1)
		Son.play("Disjoncteur", lever, Config.Sons.Disjoncteur, Config.Sons.PorteDistance)
	end
end

local function mouiState(): string?
	local moui = CollectionService:GetTagged("Moui")[1]
	local state = moui and moui:GetAttribute("Etat")
	return if typeof(state) == "string" then state else nil
end

-- Partie en cours (pas au parloir, pas sur l'écran de fin) et Moui réveillé.
local function running(): boolean
	local phase = workspace:GetAttribute("Phase")
	if (phase ~= nil and phase ~= "Partie") or CageService.IsDefeated() then
		return false
	end
	local state = mouiState()
	return state ~= nil and state ~= "Attente"
end

function PowerService.Reset()
	on = true
	nextCut = nil
	show()
end

function PowerService.Start()
	local box = CollectionService:GetTagged("Disjoncteur")[1]
	if box then
		local l = box:FindFirstChild("Levier")
		if l and l:IsA("BasePart") then
			lever, leverUp = l, l.CFrame
		end
		local v = box:FindFirstChild("Voyant")
		if v and v:IsA("BasePart") then
			lamp = v
		end
	end
	if lever then
		local p = Instance.new("ProximityPrompt")
		p.Name = "Rearmer"
		p.Style = Enum.ProximityPromptStyle.Custom
		p.ActionText = "Réarmer"
		p.ObjectText = "Disjoncteur"
		p.KeyboardKeyCode = Enum.KeyCode.E
		p.GamepadKeyCode = Enum.KeyCode.ButtonX
		p.HoldDuration = K.Rearmer
		p.MaxActivationDistance = 7
		p.RequiresLineOfSight = false
		p.Parent = lever
		p:AddTag("DisjoncteurInvite")
		p.Triggered:Connect(function(player)
			if player:GetAttribute("Etat") == nil and not player:GetAttribute("Cache") then
				PowerService.Restore()
			end
		end)
		prompt = p
	else
		warn("[PowerService] Pas de disjoncteur sur la carte : le courant ne sera jamais coupé.")
	end
	PowerService.Reset()
	CageService.OnDefeat(PowerService.Reset)

	while true do
		task.wait(1)
		if not lever then
			continue
		end
		if not running() then
			nextCut = nil -- le compte repart au réveil de Moui
			continue
		end
		local now = os.clock()
		if on and nextCut == nil then
			nextCut = now + between(K.Premiere)
		elseif on and nextCut and now >= nextCut and CALM[mouiState() or ""] then
			PowerService.Cut()
		end
	end
end

return PowerService
