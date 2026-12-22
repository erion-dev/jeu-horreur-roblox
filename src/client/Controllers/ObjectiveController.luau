--[[
	Objectifs, côté joueur (le serveur décide tout : ObjectiveService).

	  Liste en haut à gauche (vue Ui/ObjectivesView), cochée au fur et à mesure (attributs
	  de workspace) : voler les provisions (3 : le sac de la chambre froide, et deux autres
	  posées au hasard ; le compte s'affiche), trouver la clé du cadenas
	  (posée au hasard : bureau du surveillant, bureau du directeur ou grenier), ouvrir la
	  grande porte du hall, s'enfuir avec toutes les provisions.
	  L'objectif en cours montre son lieu ; sur petit écran, il est seul affiché. Les objets
	  portés (attributs Cle / Nourriture du Player) sont montrés par l'inventaire
	  (InventoryController), avec une note quand on les ramasse. La liste se cache quand on est emporté, en cage ou dehors.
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
	{
		Attribute = "NourritureVolee",
		Text = "Voler les provisions",
		Where = "chambre froide, et ailleurs…",
		Count = "ProvisionsTrouvees",
	},
	{ Attribute = "CleTrouvee", Text = "Trouver la clé du cadenas", Where = "un bureau ou le grenier" },
	{ Attribute = "SortieOuverte", Text = "Ouvrir la grande porte du hall" },
	{ Attribute = "NourritureSortie", Text = "S’enfuir avec les provisions", Count = "ProvisionsSorties" },
}

local function count(name: string): number
	local value = workspace:GetAttribute(name)
	return if typeof(value) == "number" then value else 0
end

local function food(): number
	local value = player:GetAttribute("Nourriture")
	return if typeof(value) == "number" then value elseif value then 1 else 0
end

local view: any
local had = { Cle = false, Nourriture = 0 }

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
		local text = step.Text
		if step.Count then
			text ..= ` ({count(step.Count)}/{math.max(count("Provisions"), 1)})`
		end
		steps[i] = { Text = text, Where = step.Where, State = state }
	end
	-- Le coffre du directeur : en plus, dès qu'un chiffre est noté.
	local code = workspace:GetAttribute("CoffreCode")
	if typeof(code) == "string" and code ~= "" then
		local open = workspace:GetAttribute("CoffreOuvert") == true
		table.insert(steps, {
			Text = `Coffre du directeur ({string.sub(code, 1, 1)} {string.sub(code, 2, 2)} {string.sub(code, 3, 3)})`,
			Where = "son bureau, au 1er étage",
			State = if open then "fait" else "afaire",
		})
	end
	-- Les objets portés sont dans l'inventaire (InventoryController), plus sous la liste.
	ObjectivesView.set(Kit, view, steps, {}, compact())
	view.Root.Visible = player:GetAttribute("Etat") == nil
end

-- Une note quand on ramasse un objet.
local function noticePickups()
	local key, n = player:GetAttribute("Cle") == true, food()
	if key and not had.Cle then
		MessageController.Note("Tu as la clé du cadenas. La grande porte est dans le hall.", Kit.Colors.Laiton)
	end
	if n > had.Nourriture then
		local total = math.max(count("Provisions"), 1)
		local found = count("ProvisionsTrouvees")
		local rest = if found >= total
			then "Toutes les provisions sont trouvées !"
			else `Encore {total - found} à trouver.`
		MessageController.Note(`Tu portes {n} {if n > 1 then "provisions" else "provision"}. {rest}`, Kit.Colors.Laiton)
	end
	had.Cle, had.Nourriture = key, n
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
		if step.Count then
			workspace:GetAttributeChangedSignal(step.Count):Connect(refresh)
		end
	end
	for _, name in { "Provisions", "CoffreCode", "CoffreOuvert" } do
		workspace:GetAttributeChangedSignal(name):Connect(refresh)
	end
	for _, name in { "Etat", "Cache", "Cle", "Nourriture" } do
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
	had.Nourriture = food()
	refresh()
end

return ObjectiveController
