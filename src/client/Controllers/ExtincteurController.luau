--[[
	Extincteurs, côté joueur (serveur : ExtincteurService ; modèle : Shared/Extincteur).

	  - Invites « Décrocher » (étiquette ExtincteurInvite) : « Mains pleines » si on tient déjà
	    quelque chose (attribut local Bloque, PromptController).
	  - En main (attribut du Player « ExtincteurEnMain ») : une copie locale en bas à droite de
	    l'écran ; clic gauche, R2 ou le bouton JET (TouchController) pour s'en servir vers
	    là où l'on regarde (RemoteEvent Remotes.Extincteur, « Vaporiser »).
	  - Le jet et le nuage de tout le monde (« Jet »), avec des ParticleEmitter prêts d'avance.

	ExtincteurController.CanSpray() ; ExtincteurController.Spray().
]]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Extincteur = require(ReplicatedStorage.Shared.Extincteur)
local Kit = require(script.Parent.Parent:WaitForChild("Ui").Kit)
local MessageController = require(script.Parent.MessageController)

local ExtincteurController = {}

local E = Config.Extincteur
local ACTION = "Vaporiser"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local HOLD_PC = CFrame.new(1.15, -1.45, -2.3) * CFrame.Angles(math.rad(-14), math.rad(-14), math.rad(-6))
local HOLD_TOUCH = CFrame.new(0.65, -1.5, -2.5) * CFrame.Angles(math.rad(-14), math.rad(-10), 0)
local JET_TIME = 0.9 -- secondes de jet
local POOL = 2 -- jets et nuages prêts (il n'y a que quelques extincteurs par partie)

type Effect = { Jet: ParticleEmitter, Nozzle: Part, Cloud: ParticleEmitter, Center: Part, Until: number }

local player = Players.LocalPlayer
local remote: RemoteEvent? = nil
local held: Model? = nil
local bound = false
local had = false
local bob = 0
local pool: { Effect } = {}
local nextEffect = 1

local function carrying(): boolean
	return player:GetAttribute("ExtincteurEnMain") == true
end

local function free(): boolean
	return player:GetAttribute("Etat") == nil and player:GetAttribute("Cache") == nil
end

local function humanoidOf(): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if humanoid and humanoid.Health > 0 then humanoid else nil
end

local function touching(): boolean
	return UserInputService.TouchEnabled and UserInputService:GetLastInputType() == Enum.UserInputType.Touch
end

function ExtincteurController.CanSpray(): boolean
	local camera = workspace.CurrentCamera
	return carrying()
		and free()
		and humanoidOf() ~= nil
		and camera ~= nil
		and camera:GetAttribute("Cinematique") ~= true
end

function ExtincteurController.Spray()
	local camera = workspace.CurrentCamera
	if remote and camera and ExtincteurController.CanSpray() then
		remote:FireServer("Vaporiser", camera.CFrame.LookVector)
	end
end

local function onAction(_: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
	if
		state ~= Enum.UserInputState.Begin
		or input.UserInputType == Enum.UserInputType.Touch
		or not ExtincteurController.CanSpray()
	then
		return Enum.ContextActionResult.Pass
	end
	ExtincteurController.Spray()
	return Enum.ContextActionResult.Sink
end

local function refreshPrompts()
	local full = carrying() or player:GetAttribute("ReveilEnMain") == true
	for _, prompt in CollectionService:GetTagged("ExtincteurInvite") do
		if prompt:IsA("ProximityPrompt") then
			prompt.Enabled = free()
			prompt.ActionText = if full then "Mains pleines" else "Décrocher"
			prompt:SetAttribute("Bloque", full)
		end
	end
end

local function keyName(): string
	if touching() then
		return "le bouton JET"
	end
	return if string.find(UserInputService:GetLastInputType().Name, "Gamepad") then "R2" else "clic gauche"
end

local function onCarry()
	local now = carrying()
	-- Le clic ne sert que lorsqu'on tient un extincteur.
	if now and not bound then
		ContextActionService:BindAction(ACTION, onAction, false, Enum.UserInputType.MouseButton1, Enum.KeyCode.ButtonR2)
		bound = true
	elseif not now and bound then
		ContextActionService:UnbindAction(ACTION)
		bound = false
	end
	refreshPrompts()
	if now and not had then
		MessageController.Note(
			`Un extincteur, un seul jet. Vise Moui de près ({keyName()}) : aveuglé, il lâche sa proie.`,
			Kit.Colors.Laiton
		)
	end
	had = now
end

local function makeHeld(camera: Camera): Model
	local model = Extincteur.build({ Scale = 0.5, Anchored = true, Name = "ExtincteurTenu" })
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
		end
	end
	model.Parent = camera
	return model
end

---------------------------------------------------------------------------------------
-- Jet et nuage

local function holder(name: string): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = Vector3.new(0.3, 0.3, 0.3)
	p.Parent = workspace
	return p
end

local function makeEffect(): Effect
	local nozzle = holder("JetExtincteur")
	local jet = Instance.new("ParticleEmitter")
	jet.Texture = SMOKE
	jet.Color = ColorSequence.new(Color3.fromRGB(226, 228, 224))
	jet.LightInfluence = 0.85
	jet.Rate = 90
	jet.Lifetime = NumberRange.new(0.45, 0.7)
	jet.Speed = NumberRange.new(24, 32)
	jet.Drag = 2.2
	jet.SpreadAngle = Vector2.new(11, 11)
	jet.EmissionDirection = Enum.NormalId.Front
	jet.Rotation = NumberRange.new(0, 360)
	jet.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 4.5) })
	jet.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
	jet.Enabled = false
	jet.Parent = nozzle

	local center = holder("NuageExtincteur")
	center.Size = Vector3.new(5, 4, 5)
	local cloud = Instance.new("ParticleEmitter")
	cloud.Texture = SMOKE
	cloud.Color = ColorSequence.new(Color3.fromRGB(198, 200, 196))
	cloud.LightInfluence = 0.95
	cloud.Rate = 0 -- une seule bouffée (Emit)
	cloud.Lifetime = NumberRange.new(E.NuageDuree * 0.75, E.NuageDuree)
	cloud.Speed = NumberRange.new(0.6, 2.4)
	cloud.Drag = 1
	cloud.SpreadAngle = Vector2.new(180, 180)
	cloud.Acceleration = Vector3.new(0, -0.15, 0)
	cloud.Rotation = NumberRange.new(0, 360)
	cloud.RotSpeed = NumberRange.new(-14, 14)
	cloud.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 3), NumberSequenceKeypoint.new(1, 8) })
	cloud.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.06, 0.35),
		NumberSequenceKeypoint.new(0.6, 0.55),
		NumberSequenceKeypoint.new(1, 1),
	})
	cloud.Enabled = false
	cloud.Parent = center
	return { Jet = jet, Nozzle = nozzle, Cloud = cloud, Center = center, Until = 0 }
end

local function onJet(from: Vector3, dir: Vector3, center: Vector3)
	local e = pool[nextEffect]
	nextEffect = nextEffect % #pool + 1
	local start = from + dir * 0.8 - Vector3.new(0, 0.6, 0)
	e.Nozzle.CFrame = CFrame.lookAt(start, center + dir * 0.5)
	e.Jet.Enabled = true
	e.Until = os.clock() + JET_TIME
	e.Center.CFrame = CFrame.new(center)
	e.Cloud:Emit(34)
end

local function update(dt: number)
	local camera = workspace.CurrentCamera
	local show = camera ~= nil and ExtincteurController.CanSpray()
	if show and not held and camera then
		held = makeHeld(camera)
	elseif not show and held then
		held:Destroy()
		held = nil
	end
	if held and camera then
		local humanoid = humanoidOf()
		local root = humanoid and humanoid.RootPart
		local v = if root then root.AssemblyLinearVelocity else Vector3.zero
		bob += dt * math.min(Vector3.new(v.X, 0, v.Z).Magnitude, 22) * 0.55
		local sway = CFrame.new(math.sin(bob) * 0.04, -math.abs(math.cos(bob)) * 0.05, 0)
		held:PivotTo(camera.CFrame * (if touching() then HOLD_TOUCH else HOLD_PC) * sway)
	end
	for _, e in pool do
		if e.Until > 0 and os.clock() >= e.Until then
			e.Until = 0
			e.Jet.Enabled = false
		end
	end
end

function ExtincteurController.Start()
	if not E.Actif then
		return
	end
	for i = 1, POOL do
		pool[i] = makeEffect()
	end
	local event = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Extincteur") :: RemoteEvent
	remote = event
	event.OnClientEvent:Connect(function(action: string, _by: Player, from: Vector3, dir: Vector3, center: Vector3)
		if action == "Jet" then
			onJet(from, dir, center)
		end
	end)
	for _, name in { "Etat", "Cache", "ReveilEnMain" } do
		player:GetAttributeChangedSignal(name):Connect(refreshPrompts)
	end
	player:GetAttributeChangedSignal("ExtincteurEnMain"):Connect(onCarry)
	CollectionService:GetInstanceAddedSignal("ExtincteurInvite"):Connect(refreshPrompts)
	had = carrying()
	onCarry()
	RunService.RenderStepped:Connect(update)
end

return ExtincteurController
