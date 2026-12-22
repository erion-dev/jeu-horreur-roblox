--[[
	Panneau d'administration (vue Ui/AdminView, boutons Shared/Admin, serveur AdminService).
	N'existe que chez un joueur dont l'attribut « Admin » est vrai (posé par le serveur, qui
	revérifie chaque demande : le changer chez soi ne donne rien).
	  - [P] (manette : croix droite, ou le bouton « ADMIN » tout en haut) ouvre ou ferme ;
	  - à côté du titre, la version du jeu sur ce serveur (après une mise à jour, un serveur déjà
	    ouvert garde l'ancienne jusqu'à ce que tout le monde en sorte) ;
	  - en haut, à qui servent les boutons : moi, tout le monde, ou un joueur ;
	  - Q / R (LB / RB) changent d'onglet ;
	  - chaque bouton envoie sa clé ; le résultat revient en bas du panneau. Un autre joueur à qui
	    l'on donne quelque chose voit une note.
]]

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Admin = require(ReplicatedStorage.Shared.Admin)
local Boutique = require(ReplicatedStorage.Shared.Boutique)
local Config = require(ReplicatedStorage.Shared.Config)
local Consignes = require(ReplicatedStorage.Shared.Consignes)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local AdminView = require(Ui.AdminView)
local Kit = require(Ui.Kit)
local Scale = require(Ui.Scale)
local Etiquettes = require(script.Parent.Parent.Etiquettes)
local MessageController = require(script.Parent.MessageController)

local AdminController = {}

local REFRESH = 0.2 -- secondes entre deux mises à jour du panneau ouvert
local ACTIONS = Admin.actions(Config.Boutique.Articles)
local STATES = {
	Emporte = "EMPORTÉ",
	Prisonnier = "EN CAGE",
	Sorti = "DEHORS",
	Attente = "AU PARLOIR",
}

local player = Players.LocalPlayer
local remote: RemoteEvent
local view: any
local open = false
local tab = Admin.Tabs[1]
local choice = "Moi" -- « Moi », « Tous » ou « Autre »
local otherId: number? = nil

local function inputKind(): string
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return "Tactile"
	elseif string.find(last.Name, "Gamepad") then
		return "Manette"
	end
	return "Clavier"
end

local function others(): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if p ~= player then
			table.insert(list, p)
		end
	end
	table.sort(list, function(a, b)
		return a.UserId < b.UserId
	end)
	return list
end

-- Joueur choisi avec ‹ › (le premier si celui d'avant est parti).
local function chosenOther(): Player?
	local list = others()
	for _, p in list do
		if p.UserId == otherId then
			return p
		end
	end
	if otherId and choice == "Autre" then
		choice = "Moi" -- il est parti : surtout ne pas viser quelqu'un d'autre à sa place
	end
	otherId = if list[1] then list[1].UserId else nil
	return list[1]
end

local function moveOther(step: number)
	local list = others()
	if #list == 0 then
		return
	end
	local index = 0
	for i, p in list do
		if p.UserId == otherId then
			index = i
		end
	end
	otherId = list[(index - 1 + step) % #list + 1].UserId
	choice = "Autre"
end

-- Joueur dont on montre l'état dans les cases (nil : tout le monde).
local function shown(): Player?
	if choice == "Moi" then
		return player
	elseif choice == "Autre" then
		return chosenOther()
	end
	return nil
end

-- État actuel d'un bouton : (détail, allumé), ou nil (le détail de la liste suffit).
local function status(action: Admin.Action, stock: { [string]: number }): (string?, boolean?)
	local who = shown()
	local key = action.Cle
	if action.Onglet == "Fournitures" then
		local article = string.match(key, "^Stock:(%a+)")
		if article and who then
			local n = stock[article] or 0
			return `En stock : {n}`, n > 0
		end
	elseif key == "Piles" or key == "Epingle" then
		local n = who and who:GetAttribute(if key == "Piles" then "Piles" else "Epingles")
		if typeof(n) == "number" and n > 0 then
			return `En poche : {n}`, true
		end
	elseif key == "Extincteur" or key == "Reveil" then
		if who and who:GetAttribute(key .. "EnMain") then
			return "En main", true
		end
	elseif key == "Effet:Medaille" then
		return nil, who ~= nil and who:GetAttribute("Medaille") == true
	elseif key == "Invisible" then
		return nil, who ~= nil and who:GetAttribute("Invisible") == true
	elseif key == "Grade" then
		local index = who and who:GetAttribute("Grade")
		local grade = if typeof(index) == "number" then Config.Bulletin.Grades[index] else nil
		if grade then
			return `Maintenant : {grade.Nom}`, false
		end
	elseif key == "Figer" or key == "Colere" then
		local moui = Etiquettes.first("Moui")
		local value = moui and moui:GetAttribute(if key == "Figer" then "Fige" else "Colere")
		if key == "Figer" and value then
			return "Figé : appuie pour le libérer", true
		elseif typeof(value) == "number" then
			return `Niveau {value} : passer au suivant`, value > 1
		end
	elseif key == "Courant" then
		local on = workspace:GetAttribute("Courant") ~= false
		return if on then "Allumé : le couper" else "Coupé : le remettre", not on
	elseif key == "Consigne" then
		local rule = Consignes.get(Config.Consignes, workspace:GetAttribute("Consigne"))
		return if rule.Nom then `Maintenant : {rule.Nom}` else "Maintenant : nuit ordinaire", rule.Nom ~= nil
	elseif key == "Coffre" then
		local code = workspace:GetAttribute("CoffreCode")
		if workspace:GetAttribute("CoffreOuvert") then
			return "Coffre ouvert", true
		elseif typeof(code) == "string" then
			return `Code connu : {code}`, false
		end
	elseif key == "Sortie" and workspace:GetAttribute("SortieOuverte") then
		return "Ouverte", true
	end
	return nil, nil
end

local function refresh()
	local kind = inputKind()
	local camera = workspace.CurrentCamera
	local cinematic = camera ~= nil and camera:GetAttribute("Cinematique") == true
	AdminView.setChip(Kit, view, not open and not cinematic, if kind == "Clavier" then "P" else "")
	if not open then
		return
	end
	AdminView.setKeys(
		Kit,
		view,
		if kind == "Clavier" then "P" else "",
		if kind == "Clavier" then "Q" elseif kind == "Manette" then "LB" else "",
		if kind == "Clavier" then "R" elseif kind == "Manette" then "RB" else ""
	)
	AdminView.setTabs(Kit, view, Admin.Tabs, tab.Cle)
	local other = chosenOther()
	local label = nil
	if other then
		local state = STATES[other:GetAttribute("Etat")]
		label = other.DisplayName .. (if state then ` · {state}` else "")
	end
	AdminView.setTarget(Kit, view, if tab.Joueur then choice else nil, label)

	local who = shown()
	local stock = if who then Boutique.decode(who:GetAttribute("Stock")) else {}
	local cells = {}
	for _, action in ACTIONS do
		if action.Onglet == tab.Cle then
			local detail, on = status(action, stock)
			table.insert(cells, {
				Cle = action.Cle,
				Nom = action.Nom,
				Detail = detail or action.Detail,
				Actif = on == true,
			})
		end
	end
	AdminView.setCells(Kit, view, cells)
	AdminView.setTest(view, workspace:GetAttribute("PartieTest") == true)
end

local function setTab(index: number)
	tab = Admin.Tabs[(index - 1) % #Admin.Tabs + 1]
	refresh()
end

local function onTabAction(name: string, inputState: Enum.UserInputState): Enum.ContextActionResult
	if inputState == Enum.UserInputState.Begin then
		local index = table.find(Admin.Tabs, tab) or 1
		setTab(index + (if name == "AdminOngletPrecedent" then -1 else 1))
	end
	return Enum.ContextActionResult.Sink
end

local function setOpen(value: boolean)
	if open == value then
		return
	end
	open = value
	AdminView.setOpen(view, open)
	refresh()
	if open then
		ContextActionService:BindAction(
			"AdminOngletPrecedent",
			onTabAction,
			false,
			Enum.KeyCode.Q,
			Enum.KeyCode.ButtonL1
		)
		ContextActionService:BindAction("AdminOngletSuivant", onTabAction, false, Enum.KeyCode.R, Enum.KeyCode.ButtonR1)
		if inputKind() == "Manette" then
			GuiService.SelectedObject = view.Cells[1].Button
		end
	else
		ContextActionService:UnbindAction("AdminOngletPrecedent")
		ContextActionService:UnbindAction("AdminOngletSuivant")
		if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(view.Gui) then
			GuiService.SelectedObject = nil
		end
	end
end

local function press(key: string)
	local value: any = choice
	if choice == "Autre" then
		local other = chosenOther()
		if not other or choice ~= "Autre" then
			AdminView.setNote(Kit, view, "Ce joueur n’est plus là.", false)
			refresh()
			return
		end
		value = other.UserId
	end
	remote:FireServer("Faire", key, value)
end

local function onToggle(_: string, inputState: Enum.UserInputState): Enum.ContextActionResult
	if inputState ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end
	setOpen(not open)
	return Enum.ContextActionResult.Sink
end

local function start()
	view = AdminView.build(Kit, player:WaitForChild("PlayerGui"))
	AdminView.setVersion(view, game.PlaceVersion)
	Scale.attach(view.Gui)
	view.Chip.Activated:Connect(function()
		setOpen(true)
	end)
	view.Close.Activated:Connect(function()
		setOpen(false)
	end)
	local function pick(value: string)
		choice = value
		refresh()
	end
	view.Me.Activated:Connect(function()
		pick("Moi")
	end)
	view.All.Activated:Connect(function()
		pick("Tous")
	end)
	view.Other.Activated:Connect(function()
		pick("Autre")
	end)
	view.Prev.Activated:Connect(function()
		moveOther(-1)
		refresh()
	end)
	view.Next.Activated:Connect(function()
		moveOther(1)
		refresh()
	end)
	AdminView.setTabs(Kit, view, Admin.Tabs, tab.Cle)
	for i, t in Admin.Tabs do
		view.Tabs[t.Cle].Activated:Connect(function()
			setTab(i)
		end)
	end
	for _, cell in view.Cells do
		cell.Button.Activated:Connect(function()
			if cell.Cle ~= "" then
				press(cell.Cle)
			end
		end)
	end
	ContextActionService:BindAction("Administration", onToggle, false, Enum.KeyCode.P, Enum.KeyCode.DPadRight)
	while true do
		refresh()
		task.wait(REFRESH)
	end
end

function AdminController.Start()
	if not Config.Admin.Actif then
		return
	end
	remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Admin") :: RemoteEvent
	remote.OnClientEvent:Connect(function(kind: unknown, text: unknown, ok: unknown)
		if typeof(text) ~= "string" then
			return
		end
		if kind == "Recu" then
			MessageController.Note(text, Kit.Colors.Laiton)
		elseif kind == "Note" and view then
			AdminView.setNote(Kit, view, text, ok == true)
			refresh()
		end
	end)
	while player:GetAttribute("Admin") ~= true do
		player:GetAttributeChangedSignal("Admin"):Wait()
	end
	start()
end

return AdminController
