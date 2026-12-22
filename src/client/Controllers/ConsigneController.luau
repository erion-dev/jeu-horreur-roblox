--[[
	Consigne de la nuit chez le joueur (serveur : ConsigneService, Config.Consignes) :
	  Brume  : la brume de Lighting s'épaissit et des nappes flottent autour de la caméra ;
	  Cloche : la cloche sonne (attribut « Cloche » de workspace = heure du silence), bandeau
	           « COUVRE-FEU », puis « SILENCE » ; Remotes.Consigne « Bouge » / « Sage ».
	(La carte d'introduction annonce la consigne : MessageController.)
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Consignes = require(ReplicatedStorage.Shared.Consignes)
local Son = require(ReplicatedStorage.Shared.Son)
local Kit = require(script.Parent.Parent:WaitForChild("Ui").Kit)
local MessageController = require(script.Parent.MessageController)

local ConsigneController = {}

local C = Config.Consignes
local player = Players.LocalPlayer
local atmosphere: Atmosphere? = nil
local baseDensity = 0
local mist: Part? = nil
local emitter: ParticleEmitter? = nil
local following: RBXScriptConnection? = nil

local function inside(): boolean
	local state = player:GetAttribute("Etat")
	return state ~= "Attente"
end

-- Nappes de brume : une boîte invisible qui suit la caméra et laisse flotter des volutes.
local function buildMist()
	local part = Instance.new("Part")
	part.Name = "NappeDeBrume"
	part.Size = Vector3.new(46, 5, 46)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/smoke_main.dds"
	e.Color = ColorSequence.new(Color3.fromRGB(150, 156, 160))
	e.LightInfluence = 1
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.35, C.Nappe),
		NumberSequenceKeypoint.new(0.7, C.Nappe),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.Size = NumberSequence.new(7, 11)
	e.Lifetime = NumberRange.new(5, 8)
	e.Speed = NumberRange.new(0.3, 0.9)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-6, 6)
	e.Rate = 9
	e.Enabled = false
	e.Parent = part
	mist, emitter = part, e
end

local function setFog(on: boolean)
	local e, part = emitter, mist
	if not (e and part) then
		return
	end
	if atmosphere then
		TweenService:Create(atmosphere, TweenInfo.new(3), { Density = if on then C.Densite else baseDensity }):Play()
	end
	e.Enabled = on
	if on and not following then
		part.Parent = workspace
		local since = 0
		following = RunService.Heartbeat:Connect(function(dt)
			since += dt
			local camera = workspace.CurrentCamera
			if since > 0.2 and camera then
				since = 0
				part.CFrame = CFrame.new(camera.CFrame.Position - Vector3.new(0, 2, 0))
			end
		end)
	elseif not on and following then
		following:Disconnect()
		following = nil
		part.Parent = nil
	end
end

local function refresh()
	local rule = Consignes.get(C, workspace:GetAttribute("Consigne"))
	setFog(rule.Brume == true and inside())
end

-- La cloche : compte à rebours, puis le silence.
local function onBell()
	local at = workspace:GetAttribute("Cloche")
	if typeof(at) ~= "number" or player:GetAttribute("Etat") ~= nil then
		return
	end
	Son.play("Cloche", SoundService, Config.Sons.Cloche, nil, 1)
	local Colors = Kit.Colors
	while workspace:GetAttribute("Cloche") == at and player:GetAttribute("Etat") == nil do
		local left = at - workspace:GetServerTimeNow()
		if left > 0 then
			MessageController.Band("COUVRE-FEU", `Cache-toi ou ne bouge plus dans {math.ceil(left)} s.`, Colors.Laiton)
		else
			MessageController.Band("SILENCE", "Plus un geste…", Colors.SangVif)
		end
		task.wait(0.25)
	end
	if player:GetAttribute("Etat") == nil then
		MessageController.ClearBand()
	end
end

function ConsigneController.Start()
	if not C.Actif then
		return
	end
	atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then
		baseDensity = atmosphere.Density
	end
	buildMist()
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Consigne") :: RemoteEvent
	remote.OnClientEvent:Connect(function(action: string)
		if action == "Bouge" then
			MessageController.Note("Tu as bougé pendant le silence : Moui t’a entendu !", Kit.Colors.SangVif)
		elseif action == "Sage" then
			MessageController.Note("Couvre-feu respecté.", Kit.Colors.Laiton)
		end
	end)
	workspace:GetAttributeChangedSignal("Consigne"):Connect(refresh)
	player:GetAttributeChangedSignal("Etat"):Connect(refresh)
	workspace:GetAttributeChangedSignal("Cloche"):Connect(function()
		task.spawn(onBell)
	end)
	refresh()
end

return ConsigneController
