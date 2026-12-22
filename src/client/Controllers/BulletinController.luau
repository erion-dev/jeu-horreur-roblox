--[[
	Bulletin de la nuit chez le joueur (serveur : BulletinService ; vue : Ui/BulletinView).
	  Fin de partie (Remotes.Bulletin « Bulletin ») : la feuille s'ouvre une fois l'écran de fin
	  parti ; le cachet de la mention tombe, la barre avance vers le grade suivant.
	  Au parloir, invite « Mon bulletin » du tableau d'honneur (« Dossier ») : grade, bons
	  points, série, défis du jour.
	  [Q] / [R] (LB / RB, flèches au téléphone) : couleur de l'ampoule de la lampe, parmi
	  celles que le grade a débloquées. [E] / B : fermer.
	Le grade de chacun flotte au-dessus de sa tête, au parloir seulement.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Bulletin = require(ReplicatedStorage.Shared.Bulletin)
local Config = require(ReplicatedStorage.Shared.Config)
local Son = require(ReplicatedStorage.Shared.Son)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local BulletinView = require(Ui.BulletinView)
local Kit = require(Ui.Kit)
local Scale = require(Ui.Scale)
local MessageController = require(script.Parent.MessageController)

local BulletinController = {}

local B = Config.Bulletin
local player = Players.LocalPlayer
local remote: RemoteEvent
local view: any
local isOpen = false
local closedAt = 0
local token = 0

local function number(name: string): number
	local value = player:GetAttribute(name)
	return if typeof(value) == "number" then value else 0
end

-- Défis du jour et leur avancement (serveur : jour et nombres).
local function challenges(day: number, progress: { number }?): { any }
	local done = progress
	if not done then
		local list = {}
		local text = player:GetAttribute("Defis")
		if typeof(text) == "string" then
			for piece in string.gmatch(text, "%d+") do
				table.insert(list, tonumber(piece) or 0)
			end
		end
		done = list
	end
	local rows = {}
	for i, d in Bulletin.daily(B, day) do
		rows[i] = { Texte = d.Texte, Fait = (done :: { number })[i] or 0, But = d.But }
	end
	return rows
end

-- Grade, nom du suivant, compte et part du chemin vers lui.
local function gradeOf(points: number): (string, string?, string, number)
	local _, grade, after = Bulletin.grade(B, points)
	if not after then
		return grade.Nom, nil, `{points} points`, 1
	end
	local share = (points - grade.Points) / (after.Points - grade.Points)
	return grade.Nom, after.Nom, `{points} / {after.Points}`, share
end

local function refreshKeys()
	local last = UserInputService:GetLastInputType()
	local touch = last == Enum.UserInputType.Touch
		or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)
	BulletinView.setKeys(Kit, view, touch, string.find(last.Name, "Gamepad") ~= nil)
end

local function refit()
	local height = (view.Gui :: ScreenGui).AbsoluteSize.Y
	local natural = view.Page.AbsoluteSize.Y / math.max(view.Fit.Scale, 0.01)
	local width = view.Page.AbsoluteSize.X / math.max(view.Fit.Scale, 0.01)
	local room = height - 120 * Scale.get()
	local wide = (view.Gui :: ScreenGui).AbsoluteSize.X - 40
	local scale = if natural > 0 then math.min(room / natural, wide / math.max(width, 1)) else 1
	BulletinView.setFit(view, math.clamp(scale, 0.4, 1))
end

local function lamps(): { any }
	return Bulletin.lamps(B, math.max(1, number("Grade")))
end

local function showLamp()
	local list = lamps()
	local current = list[1]
	for _, lamp in list do
		if lamp.Cle == player:GetAttribute("LampeCouleur") then
			current = lamp
		end
	end
	BulletinView.setLamp(Kit, view, current.Nom, current.Couleur, #list > 1)
end

local function changeLamp(step: number)
	local list = lamps()
	if not isOpen or #list < 2 then
		return
	end
	local index = 1
	for i, lamp in list do
		if lamp.Cle == player:GetAttribute("LampeCouleur") then
			index = i
		end
	end
	local chosen = list[(index - 1 + step) % #list + 1]
	remote:FireServer("Lampe", chosen.Cle)
	BulletinView.setLamp(Kit, view, chosen.Nom, chosen.Couleur, true) -- (tout de suite)
end

local function close()
	if not isOpen then
		return
	end
	isOpen = false
	closedAt = os.clock()
	token += 1
	view.Gui.Enabled = false
	for _, name in { "BulletinFermer", "BulletinAvant", "BulletinApres" } do
		ContextActionService:UnbindAction(name)
	end
end

local function onAction(name: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		if name == "BulletinFermer" then
			close()
		else
			changeLamp(if name == "BulletinAvant" then -1 else 1)
		end
	end
	return Enum.ContextActionResult.Sink
end

local function open(sheet: BulletinView.Sheet, from: number)
	token += 1
	local mine = token
	BulletinView.set(Kit, view, sheet)
	BulletinView.setProgress(view, from)
	showLamp()
	refreshKeys()
	Son.play("PageFeuillette", SoundService, Config.Sons.Page)
	view.Gui.Enabled = true
	task.defer(refit)
	view.Veil.BackgroundTransparency = 1
	view.Page.Position = UDim2.new(0.5, 0, 0.5, -10)
	local info = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(view.Veil, info, { BackgroundTransparency = 0.28 }):Play()
	TweenService:Create(view.Page, info, { Position = UDim2.new(0.5, 0, 0.5, -30) }):Play()
	-- Le cachet tombe, puis la barre avance.
	view.Stamp.Visible = false
	task.delay(0.7, function()
		if mine ~= token then
			return
		end
		if sheet.Cachet then
			view.Stamp.Visible = true
			view.StampScale.Scale = 1.8
			TweenService:Create(view.StampScale, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Scale = 1,
			}):Play()
			Son.play("BulletinTampon", SoundService, Config.Sons.BulletinTampon)
		end
		TweenService:Create(view.Bar, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(math.clamp(sheet.Avance, 0, 1), 1),
		}):Play()
	end)
	if isOpen then
		return
	end
	isOpen = true
	local priority = Enum.ContextActionPriority.High.Value + 10
	local bind = ContextActionService.BindActionAtPriority
	local K = Enum.KeyCode
	bind(ContextActionService, "BulletinFermer", onAction, false, priority, K.E, K.Escape, K.Backspace, K.ButtonB)
	bind(ContextActionService, "BulletinAvant", onAction, false, priority, K.Q, K.Left, K.ButtonL1)
	bind(ContextActionService, "BulletinApres", onAction, false, priority, K.R, K.Right, K.ButtonR1)
end

local function endSheet(data: any): (BulletinView.Sheet, number)
	local grade, after, count, share = gradeOf(data.Points)
	local gain = data.Gain or { Total = 0, Partie = 0, Jour = 0, Serie = 0, Defis = 0 }
	local parts = { `partie +{gain.Partie}` }
	if gain.Jour > 0 then
		table.insert(parts, `jour +{gain.Jour}`)
	end
	if gain.Serie > 0 then
		table.insert(parts, `série de {data.Serie} jours +{gain.Serie}`)
	end
	if gain.Defis > 0 then
		table.insert(parts, `défis +{gain.Defis}`)
	end
	local before = Bulletin.grade(B, data.Avant)
	local now = Bulletin.grade(B, data.Points)
	local _, _, _, start = gradeOf(data.Avant)
	local n = data.Notes
	return {
		Repere = "INTERNAT MOUI BARLEY  ·  1963",
		Titre = "Bulletin de la nuit",
		Lignes = {
			{ "Discrétion", `{n.Discretion} / 20` },
			{ if data.Seul then "Débrouillardise" else "Camaraderie", `{n.Camaraderie} / 20` },
			{ "Courage", `{n.Courage} / 20` },
			{ "Butin", `{n.Butin} / 20` },
			{ "Moyenne", `{(string.gsub(string.format("%.1f", data.Moyenne), "%.", ","))} / 20` },
		},
		Cachet = data.Mention,
		Texte = `« {data.Appreciation} »`,
		Signature = "Le directeur",
		Conseil = data.Conseil,
		Gain = if gain.Total > 0 then `+ {gain.Total} bons points` else "Partie trop courte : 0 point",
		Detail = if now > before
			then `Nouveau grade : {grade} !`
			elseif gain.Total > 0 then table.concat(parts, ", ")
			else nil,
		Grade = grade,
		Suivant = after,
		Compte = count,
		Avance = share,
		Defis = challenges(data.Jour, data.Defis),
	},
		if now > before then 0 else start
end

local function fileSheet(day: number): (BulletinView.Sheet, number)
	local points = number("Points")
	local grade, after, count, share = gradeOf(points)
	local index = math.max(1, number("Grade"))
	local nextLamp = nil
	for _, lamp in B.Lampes do
		if lamp.Grade > index and not nextLamp then
			nextLamp = lamp
		end
	end
	return {
		Repere = "INTERNAT MOUI BARLEY  ·  DOSSIER DE L’ÉLÈVE",
		Titre = player.DisplayName,
		Lignes = {
			{ "Grade", grade },
			{ "Bons points", points },
			{ "Nuits passées ici", number("Parties") },
			{ "Jours de suite", number("Serie") },
		},
		Texte = if nextLamp
			then `Prochaine ampoule pour ta lampe : {nextLamp.Nom}, au grade « {B.Grades[nextLamp.Grade].Nom} ».`
			else "Toutes les ampoules sont à toi.",
		Grade = grade,
		Suivant = after,
		Compte = count,
		Avance = share,
		Defis = challenges(day),
	},
		0
end

---------------------------------------------------------------------------------------
-- Grade au-dessus de la tête, au parloir

local tags: { [Player]: BillboardGui } = {}

local function refreshTag(other: Player)
	local tag = tags[other]
	local character = other.Character
	local head = character and character:FindFirstChild("Head")
	local index = other:GetAttribute("Grade")
	local visible = head ~= nil
		and typeof(index) == "number"
		and other ~= player
		and other:GetAttribute("Etat") == "Attente"
		and player:GetAttribute("Etat") == "Attente"
	if not visible then
		if tag then
			tag.Enabled = false
		end
		return
	end
	if not tag then
		local new = Instance.new("BillboardGui")
		new.Name = "Grade"
		new.Size = UDim2.fromOffset(220, 20)
		new.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
		new.MaxDistance = 45
		new.LightInfluence = 0
		Kit.label({
			Name = "Nom",
			Size = UDim2.fromScale(1, 1),
			FontFace = Kit.Fonts.Note,
			TextSize = 14,
			TextColor3 = Kit.Colors.Laiton,
			TextStrokeTransparency = 0.6,
			TextXAlignment = Enum.TextXAlignment.Center,
		}, new)
		new.ResetOnSpawn = false
		new.Parent = player:WaitForChild("PlayerGui")
		tags[other] = new
		tag = new
	end
	assert(tag)
	tag.Adornee = head :: BasePart
	tag.Enabled = true
	local label = tag:FindFirstChild("Nom") :: TextLabel
	local grade = B.Grades[index :: number]
	label.Text = if grade then grade.Nom else ""
end

local function watchPlayer(other: Player)
	for _, name in { "Grade", "Etat" } do
		other:GetAttributeChangedSignal(name):Connect(function()
			refreshTag(other)
		end)
	end
	other.CharacterAdded:Connect(function(character)
		character:WaitForChild("Head", 10)
		refreshTag(other)
	end)
	refreshTag(other)
end

---------------------------------------------------------------------------------------

function BulletinController.IsOpen(): boolean
	return isOpen
end

function BulletinController.Start()
	if not B.Actif then
		return
	end
	view = BulletinView.build(Kit, player:WaitForChild("PlayerGui"))
	Scale.attach(view.Gui)
	view.Close.Button.Activated:Connect(close)
	view.Prev.Button.Activated:Connect(function()
		changeLamp(-1)
	end)
	view.After.Button.Activated:Connect(function()
		changeLamp(1)
	end)
	view.Page:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if isOpen then
			refit()
		end
	end)
	UserInputService.LastInputTypeChanged:Connect(function()
		if isOpen then
			refreshKeys()
		end
	end)
	remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Bulletin") :: RemoteEvent
	remote.OnClientEvent:Connect(function(kind: string, data: any)
		if kind == "Bulletin" then
			-- Après l'écran de fin.
			token += 1
			local mine = token
			local limit = os.clock() + 20
			task.wait(1)
			while (MessageController.EndShown() or player:GetAttribute("Etat") ~= "Attente") and os.clock() < limit do
				task.wait(0.25)
			end
			task.wait(0.8)
			local state = player:GetAttribute("Etat")
			if mine == token and (state == "Attente" or not Config.Attente.Actif) then
				open(endSheet(data))
			end
		elseif kind == "Dossier" and os.clock() - closedAt > 0.6 then
			open(fileSheet(data.Jour))
		end
	end)
	player:GetAttributeChangedSignal("Etat"):Connect(function()
		if player:GetAttribute("Etat") ~= "Attente" then
			close() -- la nuit suivante commence
		end
		for _, other in Players:GetPlayers() do
			refreshTag(other)
		end
	end)
	Players.PlayerAdded:Connect(watchPlayer)
	for _, other in Players:GetPlayers() do
		watchPlayer(other)
	end
	Players.PlayerRemoving:Connect(function(other)
		if tags[other] then
			tags[other]:Destroy()
			tags[other] = nil
		end
	end)
end

return BulletinController
