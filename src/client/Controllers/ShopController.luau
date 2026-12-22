--[[
	Boutique de l'internat, « l'économat » (vue Ui/ShopView, logique Shared/Boutique,
	serveur ShopService).
	  - [B] (manette : bouton Sélection, ou le bouton « ÉCONOMAT » en haut) ouvre ou ferme le
	    comptoir : acheter (le serveur ouvre la fenêtre de paiement de Roblox), utiliser un
	    objet qu'on a (le serveur vérifie tout) ; rayons en onglets (Q / R, LB / RB, ou au
	    doigt), ouverts sur ÉVASION en cage, sinon sur le rayon d'un objet qu'on peut utiliser ;
	  - effets en cours sous le bouton du haut (chaussons, sels, médaille, plan) ; le plan de
	    l'internat (Remotes.Boutique « Plan » + fin + objets) met la clé, les provisions et la
	    grande porte en surbrillance à travers les murs jusqu'à la fin ;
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
local SHELF_KEYS = { Clavier = { "Q", "R" }, Manette = { "LB", "RB" }, Tactile = { "", "" } }
local EFFECTS = { -- effets en cours : attribut (du Player, ou de workspace pour le plan) et texte
	{ Cle = "Medaille", Attribut = "Medaille", Texte = "MÉDAILLE AU COU" },
	{ Cle = "Chaussons", Attribut = "Feutre", Texte = "CHAUSSONS" },
	{ Cle = "Sels", Attribut = "Sels", Texte = "SELS" },
	{ Cle = "Plan", Attribut = "Plan", Texte = "PLAN", Equipe = true },
}

local view: any
local remote: RemoteEvent
local open = false
local dirty = true
local sursisBound = false
local shelfBound = false
local shelf = B.Rayons[1].Cle
local wired: { [Instance]: boolean } = {}
local planEnds = 0
local planGlows: { Highlight } = {}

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

local function running(untilTime: unknown): boolean
	return typeof(untilTime) == "number" and untilTime > workspace:GetServerTimeNow()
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
		ExtincteurEnMain = player:GetAttribute("ExtincteurEnMain") == true,
		Actifs = {
			Chaussons = running(player:GetAttribute("Feutre")),
			Sels = running(player:GetAttribute("Sels")),
			Medaille = player:GetAttribute("Medaille") == true,
			Plan = running(workspace:GetAttribute("Plan")),
		},
		Courant = workspace:GetAttribute("Courant") ~= false,
		-- Le serveur sait ce qui traîne encore ; ici : rien quand tout est sorti.
		Objectifs = if workspace:GetAttribute("SortieOuverte") and workspace:GetAttribute("NourritureSortie")
			then 0
			else nil,
	}
end

-- Rayon montré à l'ouverture : ÉVASION en cage, sinon celui d'un objet qu'on peut utiliser.
local function chooseShelf()
	local ctx = context()
	if ctx.Etat == "Prisonnier" then
		shelf = "Evasion"
		return
	end
	local stock = Boutique.decode(player:GetAttribute("Stock"))
	for _, a in B.Articles do
		if (stock[a.Cle] or 0) > 0 and Boutique.usable(B, a.Cle, ctx) then
			shelf = a.Rayon
			return
		end
	end
end

local function moveShelf(step: number)
	local index = 1
	for i, r in B.Rayons do
		if r.Cle == shelf then
			index = i
		end
	end
	shelf = B.Rayons[(index - 1 + step) % #B.Rayons + 1].Cle
	dirty = true
end

local function onShelfAction(name: string, inputState: Enum.UserInputState): Enum.ContextActionResult
	if inputState == Enum.UserInputState.Begin then
		moveShelf(if name == "BoutiqueRayonPrecedent" then -1 else 1)
	end
	return Enum.ContextActionResult.Sink
end

-- Q / R et LB / RB changent de rayon tant que la fenêtre est ouverte (liés en dernier : ils
-- passent avant le spectateur et l'inventaire).
local function bindShelves(on: boolean)
	if on == shelfBound then
		return
	end
	shelfBound = on
	if on then
		ContextActionService:BindAction(
			"BoutiqueRayonPrecedent",
			onShelfAction,
			false,
			Enum.KeyCode.Q,
			Enum.KeyCode.ButtonL1
		)
		ContextActionService:BindAction(
			"BoutiqueRayonSuivant",
			onShelfAction,
			false,
			Enum.KeyCode.R,
			Enum.KeyCode.ButtonR1
		)
	else
		ContextActionService:UnbindAction("BoutiqueRayonPrecedent")
		ContextActionService:UnbindAction("BoutiqueRayonSuivant")
	end
end

local function setOpen(value: boolean)
	if open == value then
		return
	end
	open = value
	if open then
		chooseShelf()
		dirty = true
	end
	ShopView.setOpen(view, open)
	bindShelves(open)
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

-- Comptoir (seulement s'il est ouvert) et bouton du haut, d'après les attributs.
local function refresh()
	dirty = false
	local ctx = context()
	local prices = Boutique.decode(workspace:GetAttribute("Boutique"))
	local icons = if open then Boutique.decode(workspace:GetAttribute("BoutiqueIcones")) else {}
	local stock = Boutique.decode(player:GetAttribute("Stock"))
	local rows = {}
	local owners: { [string]: number } = {}
	local selling, usableNow = false, false
	for _, a in B.Articles do
		local usable, why = Boutique.usable(B, a.Cle, ctx)
		local owned = stock[a.Cle] or 0
		owners[a.Rayon] = (owners[a.Rayon] or 0) + owned
		if open and a.Rayon == shelf then
			table.insert(rows, {
				Cle = a.Cle,
				Nom = a.Nom,
				Description = a.Description,
				Icone = if icons[a.Cle] then `rbxassetid://{string.format("%d", icons[a.Cle])}` else nil,
				Prix = prices[a.Cle],
				Stock = owned,
				Usable = usable,
				Why = why,
			})
		end
		selling = selling or prices[a.Cle] ~= nil or owned > 0
		usableNow = usableNow or (usable and owned > 0)
	end
	local kind = inputKind()
	if open then
		local shelves = {}
		for _, r in B.Rayons do
			table.insert(shelves, { Cle = r.Cle, Nom = r.Nom, Stock = owners[r.Cle] or 0 })
		end
		local keys = SHELF_KEYS[kind]
		ShopView.setShelves(Kit, view, shelves, shelf, keys[1], keys[2])
		for key, t in view.Tabs do
			wire(t.Button, function()
				shelf = key
				dirty = true
			end)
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
	end

	local state = ctx.Etat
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

-- Plan de l'internat : surbrillance des objets jusqu'à `ends` (heure du serveur).
local function clearPlan()
	for _, glow in planGlows do
		glow:Destroy()
	end
	table.clear(planGlows)
end

local function showPlan(ends: number, targets: { Instance })
	clearPlan()
	planEnds = ends
	for _, target in targets do
		if typeof(target) == "Instance" and target:IsDescendantOf(workspace) then
			local glow = Instance.new("Highlight")
			glow.Name = "PlanInternat"
			glow.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			glow.FillColor = Kit.Colors.Laiton
			glow.OutlineColor = Kit.Colors.Laiton
			glow.FillTransparency = 0.8
			glow.OutlineTransparency = 0.1
			glow.Parent = target
			table.insert(planGlows, glow)
		end
	end
end

-- Fin du plan : ses surbrillances s'effacent pendant les 3 dernières secondes.
local function stepPlan()
	if #planGlows == 0 then
		return
	end
	local left = planEnds - workspace:GetServerTimeNow()
	if left <= 0 or player:GetAttribute("Etat") == "Attente" then
		clearPlan()
	elseif left < 3 then
		for _, glow in planGlows do
			glow.OutlineTransparency = 1 - 0.9 * left / 3
			glow.FillTransparency = 1 - 0.2 * left / 3
		end
	end
end

-- Effets en cours (pastilles du haut).
local function stepEffects()
	local now = workspace:GetServerTimeNow()
	local list = {}
	local state = player:GetAttribute("Etat")
	if state ~= "Attente" and not MessageController.EndShown() then
		for _, e in EFFECTS do
			local value = (if e.Equipe then workspace else player):GetAttribute(e.Attribut)
			if value == true then
				table.insert(list, { Cle = e.Cle, Texte = e.Texte })
			elseif typeof(value) == "number" and value > now then
				table.insert(list, { Cle = e.Cle, Texte = e.Texte, Reste = value - now })
			end
		end
	end
	local top = if BAND_STATES[state] then 76 else 8
	ShopView.setEffects(Kit, view, list, if view.Chip.Visible then top + 36 else top)
end

-- À chaque image : le comptoir s'il est ouvert (sinon, cinq fois par seconde au plus : le bouton
-- du haut), et la carte de seconde chance tant qu'elle dure.
local pause = 0

local function step(dt: number)
	pause -= dt
	local due = pause <= 0
	if due then
		pause = 0.2
	end
	if dirty and (open or due) then
		refresh()
	end
	stepPlan()
	if due then
		stepEffects()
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

	remote.OnClientEvent:Connect(function(kind: string, text: unknown, targets: unknown)
		if kind == "Note" and typeof(text) == "string" then
			MessageController.Note(text, Kit.Colors.Laiton)
		elseif kind == "Plan" and typeof(text) == "number" and typeof(targets) == "table" then
			showPlan(text, targets :: { Instance })
		end
	end)
	ContextActionService:BindAction("Boutique", onToggle, false, Enum.KeyCode.B, Enum.KeyCode.ButtonSelect)

	local function mark()
		dirty = true
	end
	for _, name in
		{
			"Stock",
			"BoutiqueUtilises",
			"Etat",
			"Cache",
			"Piles",
			"ReveilEnMain",
			"ExtincteurEnMain",
			"Feutre",
			"Sels",
			"Medaille",
		}
	do
		player:GetAttributeChangedSignal(name):Connect(mark)
	end
	-- La charge de la lampe bouge sans arrêt : seul compte le moment où elle n'est plus pleine.
	local wasFull: boolean? = nil
	player:GetAttributeChangedSignal("Pile"):Connect(function()
		local pile = player:GetAttribute("Pile")
		local full = typeof(pile) == "number" and pile >= L.Max * L.Pleine
		if full ~= wasFull then
			wasFull = full
			dirty = true
		end
	end)
	for _, name in
		{
			"Boutique",
			"BoutiqueIcones",
			"BoutiqueEquipe",
			"Phase",
			"Sursis",
			"Courant",
			"Plan",
			"SortieOuverte",
			"NourritureSortie",
		}
	do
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

	task.spawn(function()
		for _, a in B.Articles do
			task.wait(0.2)
			ShopView.prepare(Kit, view, a.Cle)
		end
	end)
	RunService.RenderStepped:Connect(step)
end

return ShopController
