--[[
	Réveils mécaniques, côté joueur (serveur : ReveilService ; modèle : Shared/Reveil).
	Maquettes Figma : « PC — réveil en main », « Mobile — réveil en main ».

	  - Invites « Prendre » (étiquette ReveilInvite) : actives quand on est libre ; en rouge
	    « Mains pleines » si on en porte déjà un (attribut local Bloque, PromptController).
	  - Réveil en main (attribut du Player « ReveilEnMain ») : une copie locale tenue en bas
	    à droite de l'écran, qui se balance quand on marche (les autres joueurs voient celui
	    que le serveur soude à notre main).
	  - Lancer : clic gauche, R2 à la manette, ou le bouton LANCER (TouchController), vers
	    là où l'on regarde (RemoteEvent Remotes.Reveil, « Lancer »).
	  - Les réveils qui sonnent tremblent (Reveil.shake), chez chaque joueur.

	ReveilController.Carrying() ; ReveilController.CanThrow() ; ReveilController.Throw().
]]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Reveil = require(ReplicatedStorage.Shared.Reveil)
local Kit = require(script.Parent.Parent:WaitForChild("Ui").Kit)
local HideController = require(script.Parent.HideController)
local MessageController = require(script.Parent.MessageController)

local ReveilController = {}

local R = Config.Reveil
local ACTION = "LancerReveil"
local HELD_SCALE = 0.42
-- Place du réveil tenu, dans le repère de la caméra (à droite, en bas ; plus près du centre
-- sur téléphone, où les boutons occupent le coin).
local HOLD_PC = CFrame.new(1.05, -1.0, -2.3) * CFrame.Angles(math.rad(6), math.rad(-28), math.rad(4))
local HOLD_TOUCH = CFrame.new(0.55, -1.1, -2.4) * CFrame.Angles(math.rad(6), math.rad(-20), 0)
local THROW_TIME = 0.18

local player = Players.LocalPlayer
local remote: RemoteEvent? = nil
local held: Model? = nil
local flight: { Model: Model, From: CFrame, Start: number }? = nil
local lastThrow = 0
local bob = 0
local bound = false
local hadClock = false
local ringing: { [Model]: CFrame } = {}

local function carrying(): boolean
	return player:GetAttribute("ReveilEnMain") == true
end

local function free(): boolean
	return player:GetAttribute("Etat") == nil and player:GetAttribute("Cache") == nil
end

local function alive(): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if humanoid and humanoid.Health > 0 then humanoid else nil
end

local function inCinematic(): boolean
	local camera = workspace.CurrentCamera
	return camera ~= nil and camera:GetAttribute("Cinematique") == true
end

local function touching(): boolean
	return UserInputService.TouchEnabled and UserInputService:GetLastInputType() == Enum.UserInputType.Touch
end

function ReveilController.Carrying(): boolean
	return carrying()
end

function ReveilController.CanThrow(): boolean
	return carrying() and free() and alive() ~= nil and not HideController.IsHidden() and not inCinematic()
end

function ReveilController.Throw()
	if not ReveilController.CanThrow() or os.clock() - lastThrow < R.Delai then
		return
	end
	local camera = workspace.CurrentCamera
	if not (camera and remote) then
		return
	end
	lastThrow = os.clock()
	remote:FireServer("Lancer", camera.CFrame.LookVector)
	-- La copie tenue part vers l'avant puis disparaît (le vrai réveil vient du serveur).
	if held then
		if flight then
			flight.Model:Destroy()
		end
		flight = { Model = held, From = camera.CFrame:ToObjectSpace(held:GetPivot()), Start = os.clock() }
		held = nil
	end
end

local function onAction(_: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
	if state ~= Enum.UserInputState.Begin or input.UserInputType == Enum.UserInputType.Touch then
		return Enum.ContextActionResult.Pass
	end
	if not ReveilController.CanThrow() then
		return Enum.ContextActionResult.Pass
	end
	ReveilController.Throw()
	return Enum.ContextActionResult.Sink
end

-- Le clic ne sert à lancer que lorsqu'on porte un réveil.
local function refreshBinding()
	local want = carrying()
	if want and not bound then
		ContextActionService:BindAction(ACTION, onAction, false, Enum.UserInputType.MouseButton1, Enum.KeyCode.ButtonR2)
		bound = true
	elseif not want and bound then
		ContextActionService:UnbindAction(ACTION)
		bound = false
	end
end

local function refreshPrompts()
	local full = carrying() or player:GetAttribute("ExtincteurEnMain") == true
	for _, prompt in CollectionService:GetTagged("ReveilInvite") do
		if prompt:IsA("ProximityPrompt") then
			prompt.Enabled = free()
			prompt.ActionText = if full then "Mains pleines" else "Prendre"
			prompt:SetAttribute("Bloque", full)
		end
	end
end

local function keyName(): string
	if touching() then
		return "le bouton LANCER"
	end
	local kind = UserInputService:GetLastInputType()
	if string.find(kind.Name, "Gamepad") then
		return "R2"
	end
	return "clic gauche"
end

local function onCarry()
	refreshBinding()
	refreshPrompts()
	local now = carrying()
	if now and not hadClock then
		MessageController.Note(
			`Un réveil mécanique. Lance-le ({keyName()}) : sa sonnerie attire Moui.`,
			Kit.Colors.Laiton
		)
	end
	hadClock = now
end

local function makeHeld(camera: Camera): Model
	local model = Reveil.build({ Scale = HELD_SCALE, Anchored = true, Name = "ReveilTenu" })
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

local function update(dt: number)
	local camera = workspace.CurrentCamera
	local now = os.clock()

	-- Réveil tenu.
	local show = camera ~= nil and ReveilController.CanThrow()
	if show and not held and camera then
		held = makeHeld(camera)
	elseif not show and held then
		held:Destroy()
		held = nil
	end
	if held and camera then
		local humanoid = alive()
		local root = humanoid and humanoid.RootPart
		local speed = if root
			then Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
			else 0
		bob += dt * math.min(speed, 22) * 0.55
		local sway = CFrame.new(math.sin(bob) * 0.035, -math.abs(math.cos(bob)) * 0.04, 0)
		held:PivotTo(camera.CFrame * (if touching() then HOLD_TOUCH else HOLD_PC) * sway)
	end

	-- Lancer : la copie file vers l'avant.
	if flight and camera then
		local t = (now - flight.Start) / THROW_TIME
		if t >= 1 then
			flight.Model:Destroy()
			flight = nil
		else
			local e = t * t
			local goal = CFrame.new(0.15, -0.1, -5) * CFrame.Angles(math.rad(-50), 0, 0)
			flight.Model:PivotTo(camera.CFrame * flight.From:Lerp(goal, e))
		end
	end

	-- Réveils qui sonnent : ils tremblent sur place.
	for model, base in ringing do
		local body = model:FindFirstChild("Corps")
		if model:GetAttribute("Reveil") ~= "Sonne" or not model.Parent or not body then
			if model.Parent and body then
				model:PivotTo(base)
			end
			ringing[model] = nil
		else
			model:PivotTo(base * Reveil.shake(now))
		end
	end
end

local function watchClock(model: Instance)
	if not model:IsA("Model") then
		return
	end
	local function check()
		if model:GetAttribute("Reveil") == "Sonne" and not ringing[model] and model:FindFirstChild("Corps") then
			ringing[model] = model:GetPivot()
		end
	end
	model:GetAttributeChangedSignal("Reveil"):Connect(check)
	check()
end

function ReveilController.Start()
	if not R.Actif then
		return
	end
	remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Reveil") :: RemoteEvent
	for _, name in { "Etat", "Cache", "ExtincteurEnMain" } do
		player:GetAttributeChangedSignal(name):Connect(refreshPrompts)
	end
	player:GetAttributeChangedSignal("ReveilEnMain"):Connect(onCarry)
	CollectionService:GetInstanceAddedSignal("ReveilInvite"):Connect(refreshPrompts)
	local folder = workspace:WaitForChild("Reveils")
	folder.ChildAdded:Connect(watchClock)
	for _, model in folder:GetChildren() do
		watchClock(model)
	end
	hadClock = carrying()
	refreshBinding()
	refreshPrompts()
	RunService.RenderStepped:Connect(update)
end

return ReveilController
