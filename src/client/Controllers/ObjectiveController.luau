--[[
	Objectifs, côté joueur (le serveur décide tout : ObjectiveService).

	  Liste en haut à gauche, cochée au fur et à mesure (attributs de workspace) :
	    voler la nourriture (chambre froide), trouver la clé du cadenas (bureau du
	    surveillant), ouvrir la grande porte du hall, s'enfuir avec la nourriture.
	  Ce que l'on porte (attributs Cle / Nourriture du Player) sous la liste.
	  Invites « Prendre » et « Ouvrir le cadenas » : seulement pour un joueur libre et pas
	  caché ; sans la clé, le cadenas affiche « Il faut la clé ».
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local ObjectiveController = {}

local player = Players.LocalPlayer

local CREAM = Color3.fromRGB(232, 226, 208)
local DONE = Color3.fromRGB(150, 160, 140)
local GOLD = Color3.fromRGB(214, 190, 120)

local STEPS = {
	{ Attribute = "NourritureVolee", Text = "Voler la nourriture (chambre froide)" },
	{ Attribute = "CleTrouvee", Text = "Trouver la clé du cadenas (bureau du surveillant)" },
	{ Attribute = "SortieOuverte", Text = "Ouvrir la grande porte du hall" },
	{ Attribute = "NourritureSortie", Text = "S’enfuir avec la nourriture" },
}

local lines: { TextLabel } = {}
local carrying: TextLabel

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	instance.Parent = parent
	return instance
end

local function build(parent: Instance)
	local gui = make("ScreenGui", { Name = "Objectifs", ResetOnSpawn = false, DisplayOrder = 4 }, parent)
	local frame = make("Frame", {
		Name = "Liste",
		Position = UDim2.fromOffset(20, 16),
		Size = UDim2.fromOffset(340, 120),
		BackgroundTransparency = 1,
	}, gui)
	make("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, frame)
	make("TextLabel", {
		Name = "Titre",
		LayoutOrder = 0,
		Size = UDim2.fromOffset(340, 16),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = CREAM,
		TextTransparency = 0.2,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "OBJECTIFS",
	}, frame)
	for i, step in STEPS do
		lines[i] = make("TextLabel", {
			Name = step.Attribute,
			LayoutOrder = i,
			Size = UDim2.fromOffset(340, 15),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			TextSize = 13,
			TextColor3 = CREAM,
			TextStrokeTransparency = 0.6,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = "",
		}, frame)
	end
	carrying = make("TextLabel", {
		Name = "Porte",
		LayoutOrder = 10,
		Size = UDim2.fromOffset(340, 18),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = GOLD,
		TextStrokeTransparency = 0.6,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	}, frame)
end

local function refreshList()
	for i, step in STEPS do
		local done = workspace:GetAttribute(step.Attribute) == true
		lines[i].Text = (if done then "✓  " else "○  ") .. step.Text
		lines[i].TextColor3 = if done then DONE else CREAM
		lines[i].TextTransparency = if done then 0.45 else 0.1
	end
	local items = {}
	if player:GetAttribute("Nourriture") then
		table.insert(items, "la nourriture")
	end
	if player:GetAttribute("Cle") then
		table.insert(items, "la clé du cadenas")
	end
	carrying.Text = if #items > 0 then "Tu portes " .. table.concat(items, " et ") else ""
end

local function free(): boolean
	return player:GetAttribute("Etat") == nil and player:GetAttribute("Cache") == nil
end

local function refreshPrompts()
	for _, prompt in CollectionService:GetTagged("Objet") do
		if prompt:IsA("ProximityPrompt") then
			prompt.Enabled = free()
		end
	end
	local hasKey = player:GetAttribute("Cle") == true
	for _, prompt in CollectionService:GetTagged("Cadenas") do
		if prompt:IsA("ProximityPrompt") then
			prompt.Enabled = free() and workspace:GetAttribute("SortieOuverte") ~= true
			prompt.ActionText = if hasKey then "Ouvrir le cadenas" else "Il faut la clé"
		end
	end
end

local function refresh()
	refreshList()
	refreshPrompts()
end

function ObjectiveController.Start()
	build(player:WaitForChild("PlayerGui"))
	for _, step in STEPS do
		workspace:GetAttributeChangedSignal(step.Attribute):Connect(refresh)
	end
	for _, name in { "Etat", "Cache", "Cle", "Nourriture" } do
		player:GetAttributeChangedSignal(name):Connect(refresh)
	end
	CollectionService:GetInstanceAddedSignal("Objet"):Connect(refreshPrompts)
	CollectionService:GetInstanceAddedSignal("Cadenas"):Connect(refreshPrompts)
	refresh()
end

return ObjectiveController
