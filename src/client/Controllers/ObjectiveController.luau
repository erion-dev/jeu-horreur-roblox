--[[
	Objectifs, côté joueur (le serveur décide tout : ObjectiveService).

	  Liste en haut à gauche (vue Ui/ObjectivesView), cochée au fur et à mesure (attributs
	  de workspace) : voler la nourriture (chambre froide), trouver la clé du cadenas
	  (posée au hasard : bureau du surveillant, bureau du directeur ou grenier), ouvrir la
	  grande porte du hall, s'enfuir avec la nourriture.
	  L'objectif en cours montre son lieu ; sur petit écran, il est seul affiché. Les objets
	  portés (attributs Cle / Nourriture du Player) sont dans des étiquettes laiton, avec
	  une note quand on les ramasse. La liste se cache quand on est emporté, en cage ou dehors.
	  Invites « Prendre » et « Ouvrir le cadenas » : seulement pour un joueur libre et pas
	  caché ; sans la clé, le cadenas affiche « Il faut la clé » en rouge (attribut local
	  Bloque, lu par PromptController).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Ui = script.Parent.Parent:WaitForChild("Ui")
local Kit = require(Ui.Kit)
local ObjectivesView = require(Ui.ObjectivesView)
local Scale = require(Ui.Scale)
local MessageController = require(script.Parent.MessageController)

local ObjectiveController = {}

local player = Players.LocalPlayer
local COMPACT_HEIGHT = 500 -- écran moins haut que ça (téléphone) : objectif en cours seul

local STEPS = {
	{ Attribute = "NourritureVolee", Text = "Voler la nourriture", Where = "chambre froide" },
	{ Attribute = "CleTrouvee", Text = "Trouver la clé du cadenas", Where = "un bureau ou le grenier" },
	{ Attribute = "SortieOuverte", Text = "Ouvrir la grande porte du hall" },
	{ Attribute = "NourritureSortie", Text = "S’enfuir avec la nourriture" },
}

local view: any
local had = { Cle = false, Nourriture = false }

local function compact(): boolean
	local camera = workspace.CurrentCamera
	return camera ~= nil and camera.ViewportSize.Y < COMPACT_HEIGHT
end

local function refreshList()
	local steps = {}
	local current = false
	for i, step in STEPS do
		local done = workspace:GetAttribute(step.Attribute) == true
		local state = "afaire"
		if done then
			state = "fait"
		elseif not current then
			state, current = "actuel", true
		end
		steps[i] = { Text = step.Text, Where = step.Where, State = state }
	end
	local carried = {}
	if player:GetAttribute("Nourriture") then
		table.insert(carried, "NOURRITURE")
	end
	if player:GetAttribute("Cle") then
		table.insert(carried, "CLÉ DU CADENAS")
	end
	if player:GetAttribute("ReveilEnMain") then
		table.insert(carried, "RÉVEIL")
	end
	ObjectivesView.set(Kit, view, steps, carried, compact())
	view.Root.Visible = player:GetAttribute("Etat") == nil
end

-- Une note quand on ramasse un objet.
local function noticePickups()
	local key, food = player:GetAttribute("Cle") == true, player:GetAttribute("Nourriture") == true
	if key and not had.Cle then
		MessageController.Note("Tu as la clé du cadenas. La grande porte est dans le hall.", Kit.Colors.Laiton)
	end
	if food and not had.Nourriture then
		MessageController.Note("Tu portes la nourriture. Ne te fais pas attraper !", Kit.Colors.Laiton)
	end
	had.Cle, had.Nourriture = key, food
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
			prompt:SetAttribute("Bloque", not hasKey)
		end
	end
end

local function refresh()
	refreshList()
	refreshPrompts()
end

function ObjectiveController.Start()
	view = ObjectivesView.build(Kit, player:WaitForChild("PlayerGui"))
	Scale.attach(view.Gui)
	for _, step in STEPS do
		workspace:GetAttributeChangedSignal(step.Attribute):Connect(refresh)
	end
	for _, name in { "Etat", "Cache", "Cle", "Nourriture", "ReveilEnMain" } do
		player:GetAttributeChangedSignal(name):Connect(refresh)
	end
	player:GetAttributeChangedSignal("Cle"):Connect(noticePickups)
	player:GetAttributeChangedSignal("Nourriture"):Connect(noticePickups)
	CollectionService:GetInstanceAddedSignal("Objet"):Connect(refreshPrompts)
	CollectionService:GetInstanceAddedSignal("Cadenas"):Connect(refreshPrompts)
	local function watchCamera()
		local camera = workspace.CurrentCamera
		if camera then
			camera:GetPropertyChangedSignal("ViewportSize"):Connect(refreshList)
		end
	end
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)
	watchCamera()
	had.Cle = player:GetAttribute("Cle") == true
	had.Nourriture = player:GetAttribute("Nourriture") == true
	refresh()
end

return ObjectiveController
