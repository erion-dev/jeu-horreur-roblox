--[[
	Cachettes, côté joueur (le serveur décide tout : HideService).

	  Invite « Se cacher » (E) : visible seulement pour un joueur libre, pas déjà caché,
	  devant une cachette libre.
	  Caché (attribut Cache du Player) : la caméra se place à la vue de la cachette
	  (attribut VueCachette) et on peut tourner un peu la tête. Un cache noir dessine ce
	  qu'on voit : les fentes d'aération du casier, la porte entrouverte du placard, ou le
	  dessous du lit.
	  E (bouton « Sortir ») : sortir. Espace maintenu (bouton « Souffle ») : retenir son
	  souffle (RemoteEvent Remotes.Cachette). Une jauge « Souffle » au-dessus de celle de
	  l'endurance ; « RETIENS TON SOUFFLE » quand Moui approche et qu'on respire encore.
]]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)

local HideController = {}

local player = Players.LocalPlayer
local C = Config.Cachette

local BLACK = Color3.new(0, 0, 0)
local CREAM = Color3.fromRGB(232, 226, 208)
local AIR = Color3.fromRGB(176, 204, 222)
local RED = Color3.fromRGB(184, 58, 46)
local ALERT = Color3.fromRGB(220, 56, 46)
local SENSITIVITY = 0.25 -- degrés par pixel de souris

local remote: RemoteEvent
local gui: ScreenGui
local masks: { [string]: Frame } = {}
local hud: Frame
local breathBack: Frame
local breathFill: Frame
local warning: TextLabel
local keys: TextLabel
local hidden = false
local yaw, pitch = 0, 0
local holding = false
local swayTime = 0

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	instance.Parent = parent
	return instance
end

local function block(parent: Instance, position: UDim2, size: UDim2, transparency: number?): Frame
	return make("Frame", {
		Position = position,
		Size = size,
		BackgroundColor3 = BLACK,
		BackgroundTransparency = transparency or 0,
		BorderSizePixel = 0,
	}, parent)
end

-- Bord flou : un dégradé noir le long d'une découpe.
local function fade(parent: Instance, position: UDim2, size: UDim2, rotation: number)
	local f = block(parent, position, size)
	make("UIGradient", { Rotation = rotation, Transparency = NumberSequence.new(0, 1) }, f)
end

local function buildMasks()
	-- Casier : tout est noir sauf les fentes d'aération de la porte.
	local casier = make(
		"Frame",
		{ Name = "Casier", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false },
		gui
	)
	local top, slit, bar, count = 0.3, 0.045, 0.035, 5
	block(casier, UDim2.fromScale(0, 0), UDim2.fromScale(1, top))
	for i = 1, count - 1 do
		block(casier, UDim2.fromScale(0, top + i * slit + (i - 1) * bar), UDim2.fromScale(1, bar))
	end
	local bottom = top + count * slit + (count - 1) * bar
	block(casier, UDim2.fromScale(0, bottom), UDim2.fromScale(1, 1 - bottom))
	block(casier, UDim2.fromScale(0, 0), UDim2.fromScale(0.18, 1))
	block(casier, UDim2.fromScale(0.82, 0), UDim2.fromScale(0.18, 1))
	masks.Casier = casier

	-- Placard : deux portes, entrouvertes au milieu.
	local placard = make(
		"Frame",
		{ Name = "Placard", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false },
		gui
	)
	block(placard, UDim2.fromScale(0, 0), UDim2.fromScale(0.45, 1))
	block(placard, UDim2.fromScale(0.56, 0), UDim2.fromScale(0.44, 1))
	fade(placard, UDim2.fromScale(0.45, 0), UDim2.fromScale(0.03, 1), 0)
	fade(placard, UDim2.fromScale(0.53, 0), UDim2.fromScale(0.03, 1), 180)
	masks.Placard = placard

	-- Lit : le dessous du sommier en haut, la couverture qui pend, l'ombre sur les côtés.
	local lit =
		make("Frame", { Name = "Lit", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false }, gui)
	block(lit, UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.4))
	fade(lit, UDim2.fromScale(0, 0.4), UDim2.fromScale(1, 0.12), 90)
	fade(lit, UDim2.fromScale(0, 0), UDim2.fromScale(0.2, 1), 0)
	fade(lit, UDim2.fromScale(0.8, 0), UDim2.fromScale(0.2, 1), 180)
	block(lit, UDim2.fromScale(0, 0.93), UDim2.fromScale(1, 0.07), 0.3)
	masks.Lit = lit
end

local function buildHud(parent: Instance)
	local front = make(
		"ScreenGui",
		{ Name = "CachetteHud", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 5 },
		parent
	)
	hud = make(
		"Frame",
		{ Name = "Cache", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false },
		front
	)
	make("TextLabel", {
		Name = "Titre",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0.5, -120, 1, -66),
		Size = UDim2.fromOffset(240, 14),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextColor3 = AIR,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "SOUFFLE",
	}, hud)
	breathBack = make("Frame", {
		Name = "Souffle",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -58),
		Size = UDim2.fromOffset(240, 6),
		BackgroundColor3 = BLACK,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
	}, hud)
	make("UICorner", { CornerRadius = UDim.new(0, 3) }, breathBack)
	breathFill = make("Frame", {
		Name = "Remplissage",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = AIR,
		BorderSizePixel = 0,
	}, breathBack)
	make("UICorner", { CornerRadius = UDim.new(0, 3) }, breathFill)
	warning = make("TextLabel", {
		Name = "Alerte",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.72),
		Size = UDim2.new(0.9, 0, 0, 28),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 22,
		TextColor3 = ALERT,
		TextTransparency = 1,
		Text = "",
	}, hud)
	keys = make("TextLabel", {
		Name = "Touches",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.new(0.9, 0, 0, 16),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextColor3 = CREAM,
		TextTransparency = 0.3,
		Text = "",
	}, hud)
end

local function keysText(): string
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "Boutons à droite : Sortir · Souffle (maintenu)"
	elseif UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled then
		return "X sortir   ·   A (maintenu) retenir son souffle"
	end
	return "E sortir   ·   ESPACE (maintenu) retenir son souffle"
end

-- Invite « Se cacher » : joueur libre, pas déjà caché, cachette libre.
local function refreshPrompt(prompt: Instance)
	if prompt:IsA("ProximityPrompt") then
		prompt.Enabled = not hidden and player:GetAttribute("Etat") == nil and prompt:GetAttribute("Occupe") ~= true
	end
end

local function refreshPrompts()
	for _, prompt in CollectionService:GetTagged("EntreeCachette") do
		refreshPrompt(prompt)
	end
end

local function watchPrompt(prompt: Instance)
	refreshPrompt(prompt)
	prompt:GetAttributeChangedSignal("Occupe"):Connect(function()
		refreshPrompt(prompt)
	end)
end

local function setHolding(on: boolean)
	if holding ~= on then
		holding = on
		remote:FireServer("Souffle", on)
	end
end

local function onExit(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		remote:FireServer("Sortir")
	end
	return Enum.ContextActionResult.Sink
end

local function onHold(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		setHolding(true)
	elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
		setHolding(false)
	end
	return Enum.ContextActionResult.Sink
end

local function enter(kind: string)
	hidden = true
	yaw, pitch = 0, 0
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	for name, mask in masks do
		mask.Visible = name == kind
	end
	hud.Visible = true
	keys.Text = keysText()
	local priority = Enum.ContextActionPriority.High.Value + 10
	ContextActionService:BindActionAtPriority(
		"SortirCachette",
		onExit,
		true,
		priority,
		Enum.KeyCode.E,
		Enum.KeyCode.ButtonX
	)
	ContextActionService:BindActionAtPriority(
		"RetenirSouffle",
		onHold,
		true,
		priority,
		Enum.KeyCode.Space,
		Enum.KeyCode.ButtonA
	)
	ContextActionService:SetTitle("SortirCachette", "Sortir")
	ContextActionService:SetTitle("RetenirSouffle", "Souffle")
	ContextActionService:SetPosition("SortirCachette", UDim2.new(1, -170, 1, -150))
	ContextActionService:SetPosition("RetenirSouffle", UDim2.new(1, -100, 1, -190))
	refreshPrompts()
end

local function leave()
	hidden = false
	setHolding(false)
	ContextActionService:UnbindAction("SortirCachette")
	ContextActionService:UnbindAction("RetenirSouffle")
	for _, mask in masks do
		mask.Visible = false
	end
	hud.Visible = false
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Custom
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
	refreshPrompts()
end

local function onCache()
	local kind = player:GetAttribute("Cache")
	if typeof(kind) == "string" then
		enter(kind)
	elseif hidden then
		leave()
	end
end

local function mouiDistance(): number
	local model = CollectionService:GetTagged("Moui")[1]
	local root = model and model:FindFirstChild("HumanoidRootPart")
	local view = player:GetAttribute("VueCachette")
	if not (root and root:IsA("BasePart") and typeof(view) == "CFrame") then
		return math.huge
	end
	local a, b = root.Position, view.Position
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function update(dt: number)
	if not hidden then
		return
	end
	local view = player:GetAttribute("VueCachette")
	if typeof(view) ~= "CFrame" then
		return
	end
	UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
	local delta = UserInputService:GetMouseDelta()
	yaw = math.clamp(yaw - delta.X * SENSITIVITY, -C.LookYaw, C.LookYaw)
	pitch = math.clamp(pitch - delta.Y * SENSITIVITY, -C.LookPitch, C.LookPitch)

	-- Respiration : la vue monte et descend doucement, tremble quand on halète, ne
	-- bouge plus quand on retient son souffle.
	local mode = player:GetAttribute("Respiration")
	swayTime += dt
	local bob = 0
	local shake = Vector3.zero
	if mode == "Respire" then
		bob = math.sin(swayTime * 2.2) * 0.03
	elseif mode == "Halete" then
		bob = math.sin(swayTime * 9) * 0.06
		shake = Vector3.new(math.random() - 0.5, math.random() - 0.5, 0) * 0.04
	end
	workspace.CurrentCamera.CFrame = view
		* CFrame.new(shake.X, bob + shake.Y, 0)
		* CFrame.Angles(0, math.rad(yaw), 0)
		* CFrame.Angles(math.rad(pitch), 0, 0)

	-- Jauge et alerte.
	local value = player:GetAttribute("Souffle")
	local ratio = if typeof(value) == "number" then math.clamp(value / C.BreathMax, 0, 1) else 1
	breathFill.Size = UDim2.fromScale(ratio, 1)
	breathFill.BackgroundColor3 = if mode == "Halete" then RED elseif mode == "Retient" then CREAM else AIR
	local near = mouiDistance() <= C.WarnRange
	local text, alpha = "", 1
	if mode == "Halete" then
		text, alpha = "TU HALÈTES… IL VA T’ENTENDRE", 0
	elseif near and mode ~= "Retient" then
		text, alpha = "RETIENS TON SOUFFLE", 0.15 + 0.35 * (0.5 + 0.5 * math.sin(os.clock() * 8))
	end
	warning.Text = text
	warning.TextTransparency = alpha
end

-- Sur mobile, on tourne la tête en glissant le doigt sur l'écran.
local function onTouchPan(input: InputObject, processed: boolean)
	if hidden and not processed and input.UserInputType == Enum.UserInputType.Touch then
		yaw = math.clamp(yaw - input.Delta.X * SENSITIVITY, -C.LookYaw, C.LookYaw)
		pitch = math.clamp(pitch - input.Delta.Y * SENSITIVITY, -C.LookPitch, C.LookPitch)
	end
end

function HideController.Start()
	remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Cachette") :: RemoteEvent
	local playerGui = player:WaitForChild("PlayerGui")
	gui = make(
		"ScreenGui",
		{ Name = "Cachette", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = -2 },
		playerGui
	)
	buildMasks()
	buildHud(playerGui)

	player:GetAttributeChangedSignal("Cache"):Connect(onCache)
	player:GetAttributeChangedSignal("Etat"):Connect(refreshPrompts)
	CollectionService:GetInstanceAddedSignal("EntreeCachette"):Connect(watchPrompt)
	for _, prompt in CollectionService:GetTagged("EntreeCachette") do
		watchPrompt(prompt)
	end
	player.CharacterAdded:Connect(function()
		if hidden then
			leave()
		end
	end)
	UserInputService.InputChanged:Connect(onTouchPan)
	RunService:BindToRenderStep("Cachette", Enum.RenderPriority.Camera.Value + 2, update)
	onCache()
end

return HideController
