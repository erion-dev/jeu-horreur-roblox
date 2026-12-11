--[[
	HUD en jeu (maquette Figma « Moui Barley – HUD », écrans PC et mobile) :
	  - un petit point de visée au centre ;
	  - la jauge d'endurance en bas au centre : rouge à bout de souffle, elle s'efface
	    quand elle est pleine ;
	  - l'indicateur de bruit en bas à gauche : 4 barres et Silence / Discret / Marche / Course ;
	  - le rappel des touches au-dessus de la jauge, qui s'efface après quelques secondes.

	Les boutons tactiles (Courir, Accroupi, Lampe) sont ceux de ContextActionService, créés
	par MovementController et FlashlightController à côté du bouton de saut.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Noise = require(ReplicatedStorage.Shared.Noise)
local MovementController = require(script.Parent.MovementController)

local HudController = {}

local player = Players.LocalPlayer

local CREAM = Color3.fromRGB(232, 226, 208)
local RED = Color3.fromRGB(184, 58, 46)
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local BAR_HEIGHTS = { 8, 12, 16, 20 }
local LIT_BARS = { [0] = 0, [1] = 1, [2] = 2, [3] = 4 } -- barres allumées par niveau de bruit
local HINT_TIME = 12 -- secondes d'affichage du rappel des touches
local FULL_FADE_DELAY = 1.2 -- la jauge pleine s'efface après ce délai
local NOISE_HOLD = 0.12 -- un niveau de bruit doit durer ce temps pour s'afficher

local HINTS = {
	Clavier = "MAJ courir   ·   C s’accroupir   ·   F lampe torche",
	Tactile = "Boutons à droite : courir · accroupi · lampe",
	Manette = "L3 courir   ·   B s’accroupir   ·   Y lampe torche",
}

local staminaBack: Frame
local staminaFill: Frame
local noiseBars: { Frame } = {}
local noiseLabel: TextLabel
local hint: TextLabel
local staminaAlpha = 0 -- 0 : jauge cachée, 1 : visible
local fullFor = 0
local hintToken = 0
local shownLevel = -1
local pendingLevel = 0
local pendingFor = 0

local function make(className: string, props: { [string]: any }, parent: Instance): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	instance.Parent = parent
	return instance
end

local function round(parent: Instance, radius: UDim)
	make("UICorner", { CornerRadius = radius }, parent)
end

local function inputKind(): string
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return "Tactile"
	elseif string.find(last.Name, "Gamepad") then
		return "Manette"
	elseif UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "Tactile"
	end
	return "Clavier"
end

-- Affiche le rappel des touches, puis l'efface doucement.
local function showHint()
	hintToken += 1
	local token = hintToken
	hint.Text = HINTS[inputKind()]
	hint.TextTransparency = 0.3
	task.delay(HINT_TIME, function()
		if token == hintToken then
			TweenService:Create(hint, TweenInfo.new(1.5), { TextTransparency = 1 }):Play()
		end
	end)
end

local function build(parent: Instance)
	local gui = make("ScreenGui", {
		Name = "HUD",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, parent)

	-- Point de visée (4 px, blanc à 60 %).
	local dot = make("Frame", {
		Name = "PointDeVisee",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(4, 4),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
	}, gui)
	round(dot, UDim.new(0.5, 0))

	-- Jauge d'endurance (240 × 6).
	staminaBack = make("Frame", {
		Name = "Endurance",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -42),
		Size = UDim2.fromOffset(240, 6),
		BackgroundColor3 = BLACK,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, gui)
	round(staminaBack, UDim.new(0, 3))
	staminaFill = make("Frame", {
		Name = "Remplissage",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = CREAM,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, staminaBack)
	round(staminaFill, UDim.new(0, 3))

	-- Indicateur de bruit : 4 barres de plus en plus hautes, puis le nom du niveau.
	local noise = make("Frame", {
		Name = "Bruit",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 24, 1, -28),
		Size = UDim2.fromOffset(150, 20),
		BackgroundTransparency = 1,
	}, gui)
	for i, height in BAR_HEIGHTS do
		local bar = make("Frame", {
			Name = "Barre" .. i,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, (i - 1) * 9, 1, 0),
			Size = UDim2.fromOffset(5, height),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 0.8,
			BorderSizePixel = 0,
		}, noise)
		round(bar, UDim.new(0, 1))
		noiseBars[i] = bar
	end
	noiseLabel = make("TextLabel", {
		Name = "Niveau",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, #BAR_HEIGHTS * 9 + 4, 1, 1),
		Size = UDim2.fromOffset(110, 14),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextColor3 = WHITE,
		TextTransparency = 0.3,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	}, noise)

	-- Rappel des touches, au-dessus de la jauge.
	hint = make("TextLabel", {
		Name = "Touches",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -58),
		Size = UDim2.fromOffset(600, 20),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextColor3 = WHITE,
		TextTransparency = 1,
		Text = "",
	}, gui)
end

local function currentNoise(): number
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return 0
	end
	local v = root.AssemblyLinearVelocity
	local level = Noise.fromSpeed(Vector3.new(v.X, 0, v.Z).Magnitude, Config)
	return level
end

local function update(dt: number)
	-- Endurance : visible dès qu'elle baisse, effacée quand elle reste pleine.
	local ratio, exhausted = MovementController.GetStamina()
	if ratio >= 1 and not MovementController.IsSprinting() then
		fullFor += dt
	else
		fullFor = 0
	end
	local target = if fullFor > FULL_FADE_DELAY then 0 else 1
	staminaAlpha += (target - staminaAlpha) * math.min(1, dt * 5)
	staminaBack.BackgroundTransparency = 1 - 0.5 * staminaAlpha
	staminaFill.BackgroundTransparency = 1 - 0.9 * staminaAlpha
	staminaFill.Size = UDim2.fromScale(math.clamp(ratio, 0, 1), 1)
	staminaFill.BackgroundColor3 = if exhausted then RED else CREAM

	-- Bruit : on n'affiche un niveau que s'il dure un peu (pas de clignotement au démarrage).
	local level = currentNoise()
	if level ~= pendingLevel then
		pendingLevel = level
		pendingFor = 0
	else
		pendingFor += dt
	end
	if pendingLevel ~= shownLevel and pendingFor >= NOISE_HOLD then
		shownLevel = pendingLevel
		for i, bar in noiseBars do
			bar.BackgroundTransparency = if i <= LIT_BARS[shownLevel] then 0.15 else 0.8
		end
		noiseLabel.Text = string.upper(Noise.Names[shownLevel])
	end
end

function HudController.Start()
	build(player:WaitForChild("PlayerGui"))

	player.CharacterAdded:Connect(showHint)
	if player.Character then
		showHint()
	end
	UserInputService.LastInputTypeChanged:Connect(function()
		hint.Text = HINTS[inputKind()]
	end)

	RunService.RenderStepped:Connect(update)
end

return HudController
