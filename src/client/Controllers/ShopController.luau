--[[
	Boutique de l'internat, « l'économat » (vue Ui/ShopView, logique Shared/Boutique,
	serveur ShopService).
	  - [B] (manette : bouton Sélection, ou le bouton « ÉCONOMAT » en haut) ouvre ou ferme le
	    comptoir : acheter (le serveur ouvre la fenêtre de paiement de Roblox), utiliser un
	    objet qu'on a (le serveur vérifie tout) ;
	  - le bouton « ÉCONOMAT » se montre au parloir, en cage, dehors, quand un objet qu'on a
	    peut servir, et toujours au doigt (pas de clavier pour [B]) ;
	  - seconde chance (attribut « Sursis » de workspace, CageService) : carte au centre,
	    [1] / X : trousseau, [2] / Y : passe-partout (acheté s'il le faut, puis utilisé) ;
	  - inviter des amis (SocialService:PromptGameInvite : le parrainage de Roblox), ajouter
	    le jeu aux favoris (AvatarEditorService:PromptSetFavorite), et une seule fois par
	    session, au retour au parloir, la demande d'un pouce vers le haut (jamais récompensé).
	Notes du serveur (Remotes.Boutique « Note ») : MessageController.
]]

local AvatarEditorService = game:GetService("AvatarEditorService")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SocialService = game:GetService("SocialService")
local UserInputService = game:GetService("UserInputService")

local Boutique = require(ReplicatedStorage.Shared.Boutique)
local Config = require(ReplicatedStorage.Shared.Config)
local Objets = require(ReplicatedStorage.Shared.Objets)
local Reveil = require(ReplicatedStorage.Shared.Reveil)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local Kit = require(Ui.Kit)
local Scale = require(Ui.Scale)
local ShopView = require(Ui.ShopView)
local MessageController = require(script.Parent.MessageController)

local ShopController = {}

local B = Config.Boutique
local L = Config.Lampe
local player = Players.LocalPlayer
local SURSIS_KEYS = {
	Clavier = { Trousseau = "1", PassePartout = "2" },
	Manette = { Trousseau = "X", PassePartout = "Y" },
	Tactile = { Trousseau = "", PassePartout = "" },
}
local SURSIS_TITLES = { Trousseau = "OUVRIR TOUTES LES CAGES", PassePartout = "M’ÉVADER SEUL" }
local BAND_STATES = { Emporte = true, Prisonnier = true, Sorti = true } -- bandeau d'état en haut

local view: any
local remote: RemoteEvent
local open = false
local dirty = true
local sursisBound = false
local wired: { [Instance]: boolean } = {}

local function inputKind(): string
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return "Tactile"
	elseif string.find(last.Name, "Gamepad") then
		return "Manette"
	end
	return "Clavier"
end

local function makeModel(key: string): Model?
	if key == "Reveil" then
		return Reveil.build({ Scale = 1, Anchored = true, Name = "Reveil" })
	end
	local ok, model = pcall(Objets.build, key, nil, true)
	return if ok then model else nil
end

local function context(): Boutique.Context
	local prisoners = 0
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("Etat") == "Prisonnier" then
			prisoners += 1
		end
	end
	local pile = player:GetAttribute("Pile")
	local piles = player:GetAttribute("Piles")
	return {
		Phase = workspace:GetAttribute("Phase"),
		Etat = player:GetAttribute("Etat"),
		Cache = player:GetAttribute("Cache") ~= nil,
		Fini = MessageController.EndShown(),
		Prisonniers = prisoners,
		Utilises = Boutique.decode(player:GetAttribute("BoutiqueUtilises")),
		Equipe = Boutique.decode(workspace:GetAttribute("BoutiqueEquipe")),
		Pile = if typeof(pile) == "number" then pile else nil,
		Piles = if typeof(piles) == "number" then piles else 0,
		LampeMax = L.Max,
		LampePleine = L.Pleine,
		Reserve = L.Reserve,
		ReveilEnMain = player:GetAttribute("ReveilEnMain") == true,
	}
end

local function setOpen(value: boolean)
	if open == value then
		return
	end
	open = value
	ShopView.setOpen(view, open)
	if open then
		remote:FireServer("Ouvrir") -- relire le stock (un cadeau a pu arriver)
		if inputKind() == "Manette" then
			GuiService.SelectedObject = view.Close
		end
	elseif GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(view.Gui) then
		GuiService.SelectedObject = nil
	end
end

local function ask(action: string, key: string)
	remote:FireServer(action, key)
end

local function invite()
	local ok, can = pcall(SocialService.CanSendGameInviteAsync, SocialService, player)
	if not (ok and can) then
		MessageController.Note("Les invitations ne sont pas possibles depuis cet appareil.")
		return
	end
	local options = Instance.new("ExperienceInviteOptions")
	options.PromptMessage = "Invite tes amis à s’évader avec toi de l’internat !"
	local sent, err = pcall(SocialService.PromptGameInvite, SocialService, player, options)
	if not sent then
		warn(`[ShopController] Invitation : {err}`)
	end
end

local function favorite()
	local ok, err =
		pcall(AvatarEditorService.PromptSetFavorite, AvatarEditorService, game.PlaceId, Enum.AvatarItemType.Asset, true)
	if not ok then
		warn(`[ShopController] Favori : {err}`)
		MessageController.Note("Impossible d’ajouter le jeu aux favoris ici.")
	end
end

local function wire(button: GuiButton, fn: () -> ())
	if wired[button] then
		return
	end
	wired[button] = true
	button.Activated:Connect(function()
		task.spawn(fn)
	end)
end

-- Comptoir et bouton du haut, d'après les attributs.
local function refresh()
	dirty = false
	local ctx = context()
	local prices = Boutique.decode(workspace:GetAttribute("Boutique"))
	local stock = Boutique.decode(player:GetAttribute("Stock"))
	local rows = {}
	local selling, usableNow = false, false
	for _, a in B.Articles do
		local usable, why = Boutique.usable(B, a.Cle, ctx)
		local owned = stock[a.Cle] or 0
		table.insert(rows, {
			Cle = a.Cle,
			Nom = a.Nom,
			Description = a.Description,
			Prix = prices[a.Cle],
			Stock = owned,
			Usable = usable,
			Why = why,
		})
		selling = selling or prices[a.Cle] ~= nil or owned > 0
		usableNow = usableNow or (usable and owned > 0)
	end
	ShopView.setRows(Kit, view, rows, makeModel)
	for key, r in view.Rows do
		wire(r.Buy, function()
			if r.Buy.Active then
				ask("Acheter", key)
			end
		end)
		wire(r.Use, function()
			ask("Utiliser", key)
		end)
	end

	local state = ctx.Etat
	local kind = inputKind()
	local camera = workspace.CurrentCamera
	local cinematic = camera ~= nil and camera:GetAttribute("Cinematique") == true
	local lobby = state == "Attente" or (ctx.Phase ~= nil and ctx.Phase ~= "Partie")
	local wanted = lobby or state == "Prisonnier" or state == "Sorti" or usableNow or kind == "Tactile"
	local show = B.Actif and selling and wanted and not cinematic and not ctx.Fini
	ShopView.setChip(
		Kit,
		view,
		show and not open,
		if BAND_STATES[state] then 76 else 8,
		if kind == "Clavier" then "B" else ""
	)
	ShopView.setKeys(Kit, view, if kind == "Clavier" then "B" elseif kind == "Manette" then "SELECT" else "")
	if ctx.Fini and open then
		setOpen(false)
	end
end

local function onSursisAction(name: string, inputState: Enum.UserInputState): Enum.ContextActionResult
	if inputState ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Sink
	end
	ask("Utiliser", if name == "SecondeChance1" then "Trousseau" else "PassePartout")
	return Enum.ContextActionResult.Sink
end

local function bindSursis(on: boolean)
	if on == sursisBound then
		return
	end
	sursisBound = on
	if on then
		ContextActionService:BindAction(
			"SecondeChance1",
			onSursisAction,
			false,
			Enum.KeyCode.One,
			Enum.KeyCode.KeypadOne,
			Enum.KeyCode.ButtonX
		)
		ContextActionService:BindAction(
			"SecondeChance2",
			onSursisAction,
			false,
			Enum.KeyCode.Two,
			Enum.KeyCode.KeypadTwo,
			Enum.KeyCode.ButtonY
		)
	else
		ContextActionService:UnbindAction("SecondeChance1")
		ContextActionService:UnbindAction("SecondeChance2")
	end
end

-- Carte de seconde chance, à chaque image tant qu'elle dure.
local function step()
	if dirty then
		refresh()
	end
	local ends = workspace:GetAttribute("Sursis")
	local state = player:GetAttribute("Etat")
	if typeof(ends) ~= "number" or state == nil or state == "Attente" then
		if view.Sursis.Visible then
			ShopView.setSursis(Kit, view, nil)
			bindSursis(false)
		end
		return
	end
	local left = ends - workspace:GetServerTimeNow()
	local ctx = context()
	ctx.Fini = false
	local prices = Boutique.decode(workspace:GetAttribute("Boutique"))
	local stock = Boutique.decode(player:GetAttribute("Stock"))
	local keys = SURSIS_KEYS[inputKind()]
	local options = {}
	for _, key in { "Trousseau", "PassePartout" } do
		local owned = stock[key] or 0
		if (prices[key] or owned > 0) and Boutique.usable(B, key, ctx) then
			table.insert(
				options,
				{ Cle = key, Titre = SURSIS_TITLES[key], Prix = prices[key], Stock = owned, Key = keys[key] }
			)
		end
	end
	if not view.Sursis.Visible then
		setOpen(false)
	end
	ShopView.setSursis(Kit, view, {
		Left = left,
		Total = math.max(B.Sursis, left),
		Options = options,
		Text = if #options > 0
			then "Moui ne bouge plus… Ouvrez les cages avant que la nuit se referme sur vous."
			else "Moui ne bouge plus… Un coéquipier peut encore ouvrir les cages.",
	})
	for key, o in view.Options do
		wire(o.Button, function()
			ask("Utiliser", key)
		end)
	end
	bindSursis(#options > 0)
end

local function onToggle(_: string, inputState: Enum.UserInputState): Enum.ContextActionResult
	if inputState ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end
	setOpen(not open)
	return Enum.ContextActionResult.Sink
end

function ShopController.Start()
	if not B.Actif then
		return
	end
	remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Boutique") :: RemoteEvent
	view = ShopView.build(Kit, player:WaitForChild("PlayerGui"))
	Scale.attach(view.Gui)
	Scale.attach(view.PanelGui)
	Scale.attach(view.SursisGui)
	ShopView.setFooter(
		Kit,
		view,
		true,
		true,
		if B.Parrainage.Actif
			then `Invite un ami : quand il arrive par ton invitation, vous recevez chacun {B.Parrainage.Nombre} {string.lower(
				(Boutique.article(B, B.Parrainage.Cadeau) or { Nom = "cadeau" }).Nom
			)}.`
			else "Invite tes amis à s’évader avec toi."
	)
	wire(view.Chip, function()
		setOpen(not open)
	end)
	wire(view.Close, function()
		setOpen(false)
	end)
	wire(view.Invite, invite)
	wire(view.Favorite, favorite)

	remote.OnClientEvent:Connect(function(kind: string, text: unknown)
		if kind == "Note" and typeof(text) == "string" then
			MessageController.Note(text, Kit.Colors.Laiton)
		end
	end)
	ContextActionService:BindAction("Boutique", onToggle, false, Enum.KeyCode.B, Enum.KeyCode.ButtonSelect)

	local function mark()
		dirty = true
	end
	for _, name in { "Stock", "BoutiqueUtilises", "Etat", "Cache", "Pile", "Piles", "ReveilEnMain" } do
		player:GetAttributeChangedSignal(name):Connect(mark)
	end
	for _, name in { "Boutique", "BoutiqueEquipe", "Phase", "Sursis" } do
		workspace:GetAttributeChangedSignal(name):Connect(mark)
	end
	local function watch(p: Player)
		p:GetAttributeChangedSignal("Etat"):Connect(mark)
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		watch(p)
	end
	UserInputService.LastInputTypeChanged:Connect(mark)
	task.spawn(function()
		while true do
			task.wait(1)
			dirty = true -- écran de fin, cinématique : rien ne le signale
		end
	end)

	-- Une fois par session, au retour au parloir après la première partie : un pouce vers le
	-- haut, s'il te plaît (sans rien en échange).
	local phase = workspace:GetAttribute("Phase")
	local asked = false
	workspace:GetAttributeChangedSignal("Phase"):Connect(function()
		local now = workspace:GetAttribute("Phase")
		if phase == "Partie" and now ~= "Partie" and not asked then
			asked = true
			task.delay(B.Rappel, function()
				MessageController.Note("Le jeu te plaît ? Un pouce vers le haut sur sa page nous aide beaucoup.")
			end)
		end
		phase = now
	end)

	RunService.RenderStepped:Connect(step)
end

return ShopController
