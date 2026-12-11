--[[
	Signaux de danger (maquette Figma « Moui Barley – HUD », écrans Danger et Défaite) :
	  - vignette sur les 4 bords de l'écran : noire quand Moui est proche, rouge sombre qui
	    pulse quand il te poursuit ou t'emporte (sous le HUD) ;
	  - messages au tiers haut : « COURS ! » (et rien d'autre) quand il te repère,
	    « Il t'emporte », « Tu es dans une cage », « Libéré », et ceux des objectifs (clé,
	    sortie ouverte, un joueur qui s'enfuit) ;
	  - écran de fin quand plus personne n'est libre dans l'internat : défaite ou victoire
	    (RemoteEvent Remotes.Partie, avec un détail) ;
	  - l'invite « Libérer » des cages n'apparaît que pour un joueur libre, devant une cage
	    occupée (le serveur vérifie aussi).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local DangerController = {}

local player = Players.LocalPlayer

local CREAM = Color3.fromRGB(232, 226, 208)
local ALERT = Color3.fromRGB(220, 56, 46)
local DARK_RED = Color3.fromRGB(107, 5, 5)
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
local NEAR_START = 50 -- studs : la vignette noire commence à apparaître
local NEAR_FULL = 12 -- studs : vignette noire au maximum

local edges: { Frame } = {}
local title: TextLabel
local subtitle: TextLabel
local defeat: Frame
local defeatTexts: { TextLabel } = {}
local intensity = 0
local redness = 0
local messageToken = 0
local persistent = false -- le message affiché reste tant que l'état dure
local lastMouiState: string? = nil

local function make(className: string, props: { [string]: any }, parent: Instance): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	instance.Parent = parent
	return instance
end

local function build(parent: Instance)
	-- Vignette : sous le HUD (DisplayOrder plus bas).
	local back = make("ScreenGui", {
		Name = "Danger",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = -1,
	}, parent)
	local specs = {
		{ Size = UDim2.fromScale(1, 0.28), Position = UDim2.fromScale(0, 0), Rotation = 90 },
		{ Size = UDim2.fromScale(1, 0.28), Position = UDim2.fromScale(0, 0.72), Rotation = -90 },
		{ Size = UDim2.fromScale(0.2, 1), Position = UDim2.fromScale(0, 0), Rotation = 0 },
		{ Size = UDim2.fromScale(0.2, 1), Position = UDim2.fromScale(0.8, 0), Rotation = 180 },
	}
	for i, spec in specs do
		local edge = make("Frame", {
			Name = "Bord" .. i,
			Size = spec.Size,
			Position = spec.Position,
			BackgroundColor3 = BLACK,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, back)
		make("UIGradient", {
			Rotation = spec.Rotation,
			Transparency = NumberSequence.new(0, 1),
		}, edge)
		table.insert(edges, edge)
	end

	-- Messages et écran de défaite : au-dessus du HUD.
	local front = make("ScreenGui", {
		Name = "Messages",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 10,
	}, parent)
	title = make("TextLabel", {
		Name = "Titre",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.27),
		Size = UDim2.new(0.9, 0, 0, 34),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 26,
		TextColor3 = CREAM,
		TextTransparency = 1,
		Text = "",
	}, front)
	subtitle = make("TextLabel", {
		Name = "Detail",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.27, 20),
		Size = UDim2.new(0.9, 0, 0, 22),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 16,
		TextColor3 = WHITE,
		TextTransparency = 1,
		TextWrapped = true,
		Text = "",
	}, front)

	defeat = make("Frame", {
		Name = "Defaite",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = BLACK,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 5,
	}, front)
	defeatTexts = {
		make("TextLabel", {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 0.5, 4),
			Size = UDim2.new(0.9, 0, 0, 40),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			TextSize = 34,
			TextColor3 = CREAM,
			TextTransparency = 1,
			TextScaled = false,
			Text = "",
			ZIndex = 6,
		}, defeat),
		make("TextLabel", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0.5, 14),
			Size = UDim2.new(0.9, 0, 0, 22),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			TextSize = 16,
			TextColor3 = WHITE,
			TextTransparency = 1,
			Text = "",
			ZIndex = 6,
		}, defeat),
	}
end

-- Affiche un message ; duration nil = reste jusqu'au prochain message.
local function show(text: string, detail: string, color: Color3, duration: number?)
	messageToken += 1
	local token = messageToken
	persistent = duration == nil
	title.Text = text
	title.TextColor3 = color
	subtitle.Text = detail
	TweenService:Create(title, TweenInfo.new(0.25), { TextTransparency = 0 }):Play()
	TweenService:Create(subtitle, TweenInfo.new(0.25), { TextTransparency = 0.25 }):Play()
	if duration then
		task.delay(duration, function()
			if token == messageToken then
				TweenService:Create(title, TweenInfo.new(1), { TextTransparency = 1 }):Play()
				TweenService:Create(subtitle, TweenInfo.new(1), { TextTransparency = 1 }):Play()
			end
		end)
	end
end

local function hide()
	persistent = false
	messageToken += 1
	TweenService:Create(title, TweenInfo.new(0.6), { TextTransparency = 1 }):Play()
	TweenService:Create(subtitle, TweenInfo.new(0.6), { TextTransparency = 1 }):Play()
end

local function showDefeat(on: boolean)
	local info = TweenInfo.new(if on then 1.2 else 0.8)
	if on then
		defeat.Visible = true
		hide()
	end
	TweenService:Create(defeat, info, { BackgroundTransparency = if on then 0.12 else 1 }):Play()
	for i, label in defeatTexts do
		TweenService:Create(label, info, { TextTransparency = if on then (if i == 1 then 0 else 0.3) else 1 }):Play()
	end
	if not on then
		task.delay(0.8, function()
			if defeat.BackgroundTransparency >= 0.99 then
				defeat.Visible = false
			end
		end)
	end
end

local function showEnd(on: boolean, kind: string?, detail: string?)
	if on then
		local victory = kind == "Victoire"
		defeatTexts[1].Text = if victory then "VOUS VOUS ÊTES ÉCHAPPÉS" else "TOUT LE MONDE A ÉTÉ ATTRAPÉ"
		defeatTexts[1].TextColor3 = if victory then Color3.fromRGB(214, 196, 120) else CREAM
		local default = if victory then "Avec la nourriture." else "Moui Barley garde l’internat…"
		defeatTexts[2].Text = `{detail or default} La partie recommence.`
	end
	showDefeat(on)
end

local function getMoui(): (Model?, BasePart?)
	local model = CollectionService:GetTagged("Moui")[1]
	if not (model and model:IsA("Model")) then
		return nil, nil
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	return model, if root and root:IsA("BasePart") then root else nil
end

-- L'invite « Libérer » : seulement pour un joueur libre, devant une cage occupée.
local function refreshPrompt(prompt: Instance)
	if prompt:IsA("ProximityPrompt") then
		prompt.Enabled = prompt:GetAttribute("Active") == true and player:GetAttribute("Etat") == nil
	end
end

local function refreshPrompts()
	for _, prompt in CollectionService:GetTagged("PorteCage") do
		refreshPrompt(prompt)
	end
end

local function onState()
	local state = player:GetAttribute("Etat")
	if state == "Emporte" then
		show("IL T’EMPORTE…", "Il t’enferme dans une cage. Tes coéquipiers peuvent te libérer.", ALERT, nil)
	elseif state == "Prisonnier" then
		show("TU ES DANS UNE CAGE", "Un coéquipier peut t’ouvrir en maintenant E devant la porte.", CREAM, nil)
	elseif state == "Sorti" then
		show("TU T’ES ÉCHAPPÉ", "Attends tes coéquipiers dehors…", CREAM, nil)
	elseif persistent then
		hide() -- sans effacer « Libéré ! », qui peut arriver juste avant
	end
	refreshPrompts()
end

local function update(dt: number)
	local state = player:GetAttribute("Etat")
	local model, mouiRoot = getMoui()
	local mouiState = model and model:GetAttribute("Etat")
	local targetsMe = model ~= nil and model:GetAttribute("Cible") == player.UserId

	-- Il vient de te repérer : message court.
	if mouiState ~= lastMouiState then
		if mouiState == "Repere" and targetsMe and state == nil then
			show("COURS !", "", ALERT, 2.5)
		end
		lastMouiState = mouiState
	end

	local near = 0
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if mouiRoot and root and root:IsA("BasePart") then
		local distance = (mouiRoot.Position - root.Position).Magnitude
		near = math.clamp((NEAR_START - distance) / (NEAR_START - NEAR_FULL), 0, 1)
	end
	local chased = targetsMe and (mouiState == "Poursuite" or mouiState == "Repere")
	local red = chased or state == "Emporte"
	local target = near * 0.6
	if red then
		target = 0.75 + 0.2 * math.sin(os.clock() * 7) -- comme un cœur qui bat
	elseif state == "Prisonnier" then
		target = math.max(target, 0.5)
	end
	local k = 1 - math.exp(-dt * 5)
	intensity += (target - intensity) * k
	redness += ((if red then 1 else 0) - redness) * k
	local color = BLACK:Lerp(DARK_RED, redness)
	for _, edge in edges do
		edge.BackgroundColor3 = color
		edge.BackgroundTransparency = 1 - math.clamp(intensity, 0, 1) * 0.92
	end
end

function DangerController.Start()
	build(player:WaitForChild("PlayerGui"))

	player:GetAttributeChangedSignal("Etat"):Connect(onState)
	CollectionService:GetInstanceAddedSignal("PorteCage"):Connect(function(prompt)
		refreshPrompt(prompt)
		prompt:GetAttributeChangedSignal("Active"):Connect(function()
			refreshPrompt(prompt)
		end)
	end)
	for _, prompt in CollectionService:GetTagged("PorteCage") do
		refreshPrompt(prompt)
		prompt:GetAttributeChangedSignal("Active"):Connect(function()
			refreshPrompt(prompt)
		end)
	end

	RunService.RenderStepped:Connect(update)

	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Partie") :: RemoteEvent
	remote.OnClientEvent:Connect(function(event: string, a: any, b: any)
		if event == "Defaite" or event == "Victoire" then
			showEnd(true, event, if typeof(a) == "string" then a else nil)
		elseif event == "Recommence" then
			showEnd(false)
		elseif event == "Libere" then
			show("LIBÉRÉ !", "Fuis avant qu’il revienne.", CREAM, 3)
		elseif event == "PasDeCle" then
			show("C’EST CADENASSÉ", "Il faut la clé du cadenas.", CREAM, 3)
		elseif event == "SortieOuverte" then
			show("LA SORTIE EST OUVERTE", "La grande porte du hall.", CREAM, 4)
		elseif event == "Sorti" and player:GetAttribute("Etat") == nil then
			show(
				`{string.upper(tostring(a))} S’EST ÉCHAPPÉ`,
				if b then "Avec la nourriture ! Sortez vite." else "Sans la nourriture…",
				CREAM,
				4
			)
		end
	end)
end

return DangerController
