--[[
	Pages de l'internat (NoteService, Shared/Pages) : la page lue s'affiche (Ui/NoteView), avec
	« NOUVELLE PAGE » la première fois. On feuillette ses pages trouvées ([Q] / [R], LB / RB,
	flèches au téléphone) et on ferme ([E], B, croix ; ou Échap / Retour arrière). Le jeu ne
	s'arrête pas : la page se ferme toute seule si on est emporté.

	Remotes.Pages : « Lire », numéro, nouvelle ; « Carnet » (tableau du parloir : la première
	page trouvée, ou un message s'il n'y en a aucune). Collection : attribut « Pages » du
	Player. Les pages déjà trouvées ne luisent plus (chez soi seulement).
]]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Pages = require(ReplicatedStorage.Shared.Pages)
local Son = require(ReplicatedStorage.Shared.Son)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local Kit = require(Ui.Kit)
local NoteView = require(Ui.NoteView)
local Scale = require(Ui.Scale)
local MessageController = require(script.Parent.MessageController)

local NoteController = {}

local player = Players.LocalPlayer
local view: any
local current: number? = nil
local newShown = false
local closedAt = { page = 0, time = 0 }

local function foundList(): { number }
	local list = {}
	local text = player:GetAttribute("Pages")
	if typeof(text) == "string" then
		for piece in string.gmatch(text, "%d+") do
			local n = tonumber(piece)
			if n and Pages[n] then
				table.insert(list, n)
			end
		end
	end
	table.sort(list)
	return list
end

local function neighbours(n: number): (number?, number?)
	local list = foundList()
	local before, after = nil, nil
	for _, k in list do
		if k < n then
			before = k
		elseif k > n and not after then
			after = k
		end
	end
	return before, after
end

local function refreshKeys()
	local last = UserInputService:GetLastInputType()
	local touch = last == Enum.UserInputType.Touch
		or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)
	local gamepad = string.find(last.Name, "Gamepad") ~= nil
	NoteView.setKeys(Kit, view, touch, gamepad)
end

-- La page tient en hauteur au-dessus du pied (téléphone : on la réduit).
local function refit()
	local gui = view.Gui :: ScreenGui
	local height = gui.AbsoluteSize.Y
	local scale = Scale.get()
	local natural = view.Page.AbsoluteSize.Y / math.max(view.Fit.Scale, 0.01)
	local room = height - 120 * scale
	NoteView.setFit(view, if natural > 0 then math.clamp(room / natural, 0.5, 1) else 1)
end

local function show(n: number)
	local page = Pages[n]
	if not page then
		return
	end
	current = n
	local before, after = neighbours(n)
	NoteView.set(Kit, view, page, n, #Pages, #foundList(), newShown, before ~= nil, after ~= nil)
	refreshKeys()
	task.defer(refit)
end

local function close()
	if not current then
		return
	end
	closedAt = { page = current, time = os.clock() }
	current = nil
	view.Gui.Enabled = false
	ContextActionService:UnbindAction("PageFermer")
	ContextActionService:UnbindAction("PagePrecedente")
	ContextActionService:UnbindAction("PageSuivante")
end

local function turn(step: number)
	if not current then
		return
	end
	local before, after = neighbours(current)
	local target = if step < 0 then before else after
	if target then
		newShown = false
		show(target)
		Son.play("PageFeuillette", SoundService, Config.Sons.Page * 0.7)
	end
end

local function onAction(name: string, state: Enum.UserInputState, _: InputObject): Enum.ContextActionResult
	if state ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Sink
	end
	if name == "PageFermer" then
		close()
	elseif name == "PagePrecedente" then
		turn(-1)
	elseif name == "PageSuivante" then
		turn(1)
	end
	return Enum.ContextActionResult.Sink
end

local function open(n: number, new: boolean)
	-- La touche E qui ferme la page relance aussi l'invite « Lire » : on ignore ce retour.
	if not new and closedAt.page == n and os.clock() - closedAt.time < 0.6 then
		return
	end
	local wasOpen = current ~= nil
	newShown = new
	show(n)
	Son.play("PageFeuillette", SoundService, Config.Sons.Page)
	if wasOpen then
		return
	end
	view.Gui.Enabled = true
	view.Veil.BackgroundTransparency = 1
	view.Page.Position = UDim2.new(0.5, 0, 0.5, -10)
	local info = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(view.Veil, info, { BackgroundTransparency = 0.28 }):Play()
	TweenService:Create(view.Page, info, { Position = UDim2.new(0.5, 0, 0.5, -30) }):Play()
	local priority = Enum.ContextActionPriority.High.Value + 10
	ContextActionService:BindActionAtPriority(
		"PageFermer",
		onAction,
		false,
		priority,
		Enum.KeyCode.E,
		Enum.KeyCode.Escape,
		Enum.KeyCode.Backspace,
		Enum.KeyCode.ButtonB
	)
	ContextActionService:BindActionAtPriority(
		"PagePrecedente",
		onAction,
		false,
		priority,
		Enum.KeyCode.Q,
		Enum.KeyCode.Left,
		Enum.KeyCode.ButtonL1
	)
	ContextActionService:BindActionAtPriority(
		"PageSuivante",
		onAction,
		false,
		priority,
		Enum.KeyCode.R,
		Enum.KeyCode.Right,
		Enum.KeyCode.ButtonR1
	)
end

-- Les pages déjà trouvées ne luisent plus (on voit d'un coup d'œil celles qui manquent).
local function refreshGlow()
	local mine = {}
	for _, n in foundList() do
		mine[n] = true
	end
	for _, model in CollectionService:GetTagged("Page") do
		local n = model:GetAttribute("Numero")
		local sheet = model:FindFirstChild("Feuille")
		local glow = sheet and sheet:FindFirstChildOfClass("PointLight")
		if glow and typeof(n) == "number" then
			glow.Enabled = not mine[n]
		end
	end
end

function NoteController.Start()
	view = NoteView.build(Kit, player:WaitForChild("PlayerGui"))
	Scale.attach(view.Gui)
	view.Prev.Button.Activated:Connect(function()
		turn(-1)
	end)
	view.Next.Button.Activated:Connect(function()
		turn(1)
	end)
	view.Close.Button.Activated:Connect(close)
	view.Page:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if current then
			refit()
		end
	end)
	UserInputService.LastInputTypeChanged:Connect(function()
		if current then
			refreshKeys()
		end
	end)

	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Pages") :: RemoteEvent
	remote.OnClientEvent:Connect(function(kind: string, n: any, new: any)
		if kind == "Lire" and typeof(n) == "number" then
			open(n, new == true)
		elseif kind == "Carnet" then
			local list = foundList()
			if #list == 0 then
				MessageController.Note("Aucune page trouvée pour l'instant. Elles sont cachées dans l'internat.")
			else
				open(list[1], false)
			end
		end
	end)

	player:GetAttributeChangedSignal("Pages"):Connect(refreshGlow)
	CollectionService:GetInstanceAddedSignal("Page"):Connect(refreshGlow)
	refreshGlow()
	-- Emporté, en cage : la page se ferme.
	player:GetAttributeChangedSignal("Etat"):Connect(function()
		local state = player:GetAttribute("Etat")
		if state ~= nil and state ~= "Attente" then
			close()
		end
	end)
	player.CharacterRemoving:Connect(close)
end

return NoteController
