--[[
	Boutique de l'internat, « l'économat » (Config.Boutique, logique pure Shared/Boutique) :
	fournitures payées en Robux, objets gardés, seconde chance et parrainage.

	Produits de développeur : lus au démarrage (puis toutes les Config.Boutique.Relire s) par
	MarketplaceService:GetDeveloperProductsAsync et reconnus par leur nom ; ceux qui sont en
	vente vont dans l'attribut « Boutique » de workspace (« PassePartout=25,Trousseau=75 ») et
	leurs images dans « BoutiqueIcones » (« PassePartout=117779169522655 »).
	Un achat (ProcessReceipt, un seul pour tout le jeu) ajoute l'objet au stock du joueur dans
	le DataStore Config.Boutique.Magasin (UpdateAsync, chaque reçu compté une fois) ; s'il
	l'avait acheté pour s'en servir tout de suite (« Utiliser » sans en avoir), il est utilisé.
	Sans DataStore (Studio sans accès aux API) : stock gardé pour la session.

	Objets (Boutique.usable dit quand) :
	  PassePartout : CageService.Escape (sa cage s'ouvre) ;
	  Trousseau    : CageService.ReleaseAll (toutes les cages), Moui étourdi ;
	  Medaille     : attribut du Player « Medaille » jusqu'à la fin de la partie ; quand Moui
	                 l'attrape (MouiService.SetGuard), elle tombe et Moui est étourdi ;
	  Chaussons    : attribut « Feutre » (heure du serveur de fin) : NoiseService.Quiet ;
	  Sels         : attribut « Sels » (heure de fin) : endurance illimitée (MovementController) ;
	  Piles        : PileService.Refill ; Reveil : ReveilService.Give ;
	  Fusible      : PowerService.Restore (sans le groupe) ;
	  Plan         : attribut « Plan » de workspace (heure de fin) et « Plan » + fin + objets
	                 (ObjectiveService.Targets) à chaque joueur de la partie : surbrillance.
	Seconde chance : quand tout le monde est en cage, CageService.SetReprieve donne
	Config.Boutique.Sursis secondes si quelqu'un peut encore se servir d'un trousseau ou d'un
	passe-partout (en vente, ou dans son stock) ; une libération la termine (Moui étourdi).

	Parrainage (système de Roblox) : un joueur arrivé par l'invitation d'un ami
	(GetJoinData().ReferredByPlayerId) reçoit Parrainage.Nombre × Parrainage.Cadeau une fois ;
	l'ami aussi, une fois par invité (hors ligne : annoncé à sa prochaine arrivée).

	Attributs : du Player « Stock » et « BoutiqueUtilises » (cette partie), de workspace
	« Boutique », « BoutiqueEquipe » (cette partie). RemoteEvent Remotes.Boutique :
	  client → serveur : « Acheter » + clé, « Utiliser » + clé, « Ouvrir » (relire le stock) ;
	  serveur → client : « Note » + texte (MessageController) ; « Plan » + fin + objets.
]]

local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Boutique = require(ReplicatedStorage.Shared.Boutique)
local Config = require(ReplicatedStorage.Shared.Config)
local CageService = require(script.Parent.CageService)
local MouiService = require(script.Parent.MouiService)
local ObjectiveService = require(script.Parent.ObjectiveService)
local PileService = require(script.Parent.PileService)
local PowerService = require(script.Parent.PowerService)
local ReveilService = require(script.Parent.ReveilService)

local ShopService = {}

local B = Config.Boutique
local L = Config.Lampe
local remote: RemoteEvent
local store: DataStore? = nil
local memory: { [number]: any } = {} -- sans DataStore : données de la session
local products: { [string]: Boutique.Product } = {}
local byId: { [number]: string } = {}
local cache: { [Player]: Boutique.Data } = {}
local used: { [Player]: { [string]: number } } = {}
local teamUsed: { [string]: number } = {}
local wanted: { [Player]: { Cle: string, At: number } } = {} -- acheté pour s'en servir tout de suite
local busy: { [Player]: boolean } = {}
local lastAsk: { [Player]: number } = {}
local lastRead: { [Player]: number } = {}

local WANT_TIME = 120 -- secondes : un achat payé plus tard n'est plus utilisé tout de suite
local PURCHASE_TIME = 20 -- secondes laissées pour payer pendant la seconde chance

local function nameOf(key: string): string
	local a = Boutique.article(B, key)
	return if a then a.Nom else key
end

local function note(player: Player, text: string)
	if player.Parent then
		remote:FireClient(player, "Note", text)
	end
end

-- Note à tous les joueurs de la partie (pas à ceux du parloir).
local function noteTeam(text: string)
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Etat") ~= "Attente" then
			note(player, text)
		end
	end
end

---------------------------------------------------------------------------------------
-- Données (DataStore)

-- fn(data) modifie les données et rend vrai s'il faut les écrire. → (réussi, données)
local function update(userId: number, fn: (Boutique.Data) -> boolean): (boolean, Boutique.Data?)
	if not store then
		local data = Boutique.clean(memory[userId])
		fn(data)
		memory[userId] = data
		return true, data
	end
	local seen: Boutique.Data? = nil
	local ok, err = pcall(function()
		(store :: DataStore):UpdateAsync(`Joueur_{userId}`, function(old)
			local data = Boutique.clean(old)
			local changed = fn(data)
			seen = data
			return if changed then data else nil
		end)
	end)
	if not ok then
		warn(`[ShopService] DataStore : {err}`)
		return false, nil
	end
	return true, seen
end

local function publish(player: Player)
	if not player.Parent then
		return
	end
	local data = cache[player]
	player:SetAttribute("Stock", if data then Boutique.encode(data.Stock) else "")
	player:SetAttribute("BoutiqueUtilises", Boutique.encode(used[player] or {}))
end

local function remember(player: Player, data: Boutique.Data?)
	if data and player.Parent then
		cache[player] = data
		publish(player)
	end
end

local function refresh(player: Player)
	local _, data = update(player.UserId, function()
		return false
	end)
	remember(player, data)
end

local function stockOf(player: Player, key: string): number
	local data = cache[player]
	return data and data.Stock[key] or 0
end

---------------------------------------------------------------------------------------
-- Produits

local function publishPrices()
	local prices, icons = {}, {}
	for key, product in products do
		prices[key] = product.Prix or 1 -- prix inconnu : en vente quand même
		if product.Icone then
			table.insert(icons, `{key}={string.format("%d", product.Icone)}`)
		end
	end
	table.sort(icons)
	workspace:SetAttribute("Boutique", Boutique.encode(prices))
	workspace:SetAttribute("BoutiqueIcones", table.concat(icons, ","))
end

local function readProducts()
	local ok, pages = pcall(MarketplaceService.GetDeveloperProductsAsync, MarketplaceService)
	if not ok then
		warn(`[ShopService] Liste des produits illisible : {pages}`)
		return
	end
	local list = {}
	while true do
		for _, item in (pages :: Pages):GetCurrentPage() do
			local id = tonumber(item.ProductId or item.productId)
			if id then
				table.insert(list, {
					Name = item.Name or item.displayName,
					Id = id,
					Prix = item.PriceInRobux,
					Icone = tonumber(item.IconImageAssetId or item.iconImageAssetId),
				})
			end
		end
		if (pages :: Pages).IsFinished then
			break
		end
		if not pcall((pages :: Pages).AdvanceToNextPageAsync, pages :: Pages) then
			break
		end
	end
	products = Boutique.match(B.Articles, list)
	byId = {}
	local names = {}
	for key, product in products do
		byId[product.Id] = key
		table.insert(names, key)
	end
	table.sort(names)
	publishPrices()
	if #names > 0 then
		print(`[ShopService] En vente : {table.concat(names, ", ")}.`)
	else
		print("[ShopService] Aucun produit de la boutique n'est encore créé sur create.roblox.com.")
	end
end

---------------------------------------------------------------------------------------
-- Utilisation

local function running(untilTime: unknown): boolean
	return typeof(untilTime) == "number" and untilTime > workspace:GetServerTimeNow()
end

local function context(player: Player): Boutique.Context
	local pile = player:GetAttribute("Pile")
	local piles = player:GetAttribute("Piles")
	return {
		Phase = workspace:GetAttribute("Phase"),
		Etat = player:GetAttribute("Etat"),
		Cache = player:GetAttribute("Cache") ~= nil,
		Fini = CageService.IsDefeated() and not CageService.InReprieve(),
		Prisonniers = CageService.PrisonerCount(),
		Utilises = used[player] or {},
		Equipe = teamUsed,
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
		Courant = PowerService.IsOn(),
		Objectifs = #ObjectiveService.Targets(),
	}
end

-- Applique l'effet ; vrai si c'est fait.
local function apply(player: Player, key: string): boolean
	local name = player.DisplayName
	if key == "PassePartout" then
		local opened, rescued = CageService.Escape(player)
		if opened then
			if rescued then
				MouiService.Daze(B.Etourdi)
			end
			noteTeam(`{name} s'est évadé de sa cage avec un passe-partout !`)
		end
		return opened
	elseif key == "Trousseau" then
		local count = CageService.ReleaseAll()
		if count > 0 then
			MouiService.Daze(B.Etourdi)
			noteTeam(`{name} a ouvert toutes les cages avec le trousseau du surveillant !`)
		end
		return count > 0
	elseif key == "Piles" then
		local done = PileService.Refill(player)
		if done then
			note(player, "Piles neuves : ta lampe repart à fond.")
		end
		return done
	elseif key == "Reveil" then
		local done = ReveilService.Give(player)
		if done then
			note(player, "Un réveil remonté dans ta main : lance-le loin de toi.")
		end
		return done
	end
	local now = workspace:GetServerTimeNow()
	if key == "Chaussons" then
		player:SetAttribute("Feutre", now + B.Effets.Chaussons)
		note(player, "Chaussons de feutre aux pieds : Moui t'entend à peine marcher.")
		return true
	elseif key == "Sels" then
		player:SetAttribute("Sels", now + B.Effets.Sels)
		note(player, "Une bouffée de sels : tu cours sans t'essouffler.")
		return true
	elseif key == "Medaille" then
		player:SetAttribute("Medaille", true)
		note(player, "Médaille au cou : si Moui t'attrape, tu lui glisses entre les mains.")
		return true
	elseif key == "Plan" then
		local targets = ObjectiveService.Targets()
		if #targets == 0 then
			return false
		end
		local ends = now + B.Effets.Plan
		workspace:SetAttribute("Plan", ends)
		for _, other in Players:GetPlayers() do
			if other:GetAttribute("Etat") ~= "Attente" then
				remote:FireClient(other, "Plan", ends, targets)
			end
		end
		noteTeam(`{name} a déplié le plan de l'internat : la clé, les provisions et la sortie brillent.`)
		return true
	elseif key == "Fusible" then
		if PowerService.IsOn() then
			return false
		end
		PowerService.Restore(true)
		noteTeam(`{name} a changé le fusible : la lumière revient !`)
		return true
	end
	return false
end

-- Médaille porte-bonheur : Moui allait l'attraper.
local function saved(player: Player): boolean
	if player:GetAttribute("Medaille") ~= true then
		return false
	end
	player:SetAttribute("Medaille", nil)
	MouiService.Daze(B.MedailleEtourdi)
	note(player, "Ta médaille porte-bonheur t'a sauvé : Moui t'a lâché. Cours !")
	return true
end

local prompt: (Player, string, boolean) -> ()

local function use(player: Player, key: string)
	if busy[player] then
		return
	end
	local ok, why = Boutique.usable(B, key, context(player))
	if not ok then
		note(player, why or "Pas maintenant.")
		return
	end
	busy[player] = true
	if stockOf(player, key) <= 0 then
		refresh(player) -- un cadeau a pu arriver d'un autre serveur
	end
	if stockOf(player, key) <= 0 then
		busy[player] = nil
		prompt(player, key, true) -- on l'achète, et il sert dès qu'il est payé
		return
	end
	local took = false
	local saved, data = update(player.UserId, function(d)
		took = Boutique.take(d, key)
		return took
	end)
	remember(player, data)
	if not (saved and took) then
		busy[player] = nil
		if saved then
			prompt(player, key, true)
		else
			note(player, "La boutique ne répond pas. Réessaie dans un instant.")
		end
		return
	end
	-- L'état a pu changer pendant l'écriture : on revérifie, sinon l'objet est rendu.
	local still = Boutique.usable(B, key, context(player))
	if still and apply(player, key) then
		local mine = used[player] or {}
		used[player] = mine
		mine[key] = (mine[key] or 0) + 1
		teamUsed[key] = (teamUsed[key] or 0) + 1
		workspace:SetAttribute("BoutiqueEquipe", Boutique.encode(teamUsed))
	else
		local _, back = update(player.UserId, function(d)
			Boutique.give(d, key, 1)
			return true
		end)
		remember(player, back)
		note(player, `Trop tard : ton {string.lower(nameOf(key))} t'est rendu.`)
	end
	busy[player] = nil
	publish(player)
end

prompt = function(player: Player, key: string, thenUse: boolean)
	local product = products[key]
	if not product then
		note(player, `{nameOf(key)} : pas encore en vente.`)
		return
	end
	if thenUse then
		wanted[player] = { Cle = key, At = os.clock() }
	end
	if CageService.InReprieve() and (key == "Trousseau" or key == "PassePartout") then
		CageService.ExtendReprieve(PURCHASE_TIME) -- le temps de payer
	end
	MarketplaceService:PromptProductPurchase(player, product.Id)
end

---------------------------------------------------------------------------------------
-- Achats

local function processReceipt(receipt: any): Enum.ProductPurchaseDecision
	local key = byId[receipt.ProductId]
	if not key then
		readProducts() -- produit créé depuis le démarrage du serveur ?
		key = byId[receipt.ProductId]
		if not key then
			warn(`[ShopService] Produit inconnu : {receipt.ProductId}`)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
	end
	local granted = false
	local ok, data = update(receipt.PlayerId, function(d)
		granted = Boutique.receipt(d, tostring(receipt.PurchaseId), key)
		return granted
	end)
	if not ok then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- Roblox le renverra
	end
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	if player then
		remember(player, data)
		if granted then
			local want = wanted[player]
			local fresh = want and want.Cle == key and os.clock() - want.At < WANT_TIME
			if fresh then
				wanted[player] = nil
			end
			if fresh and Boutique.usable(B, key, context(player)) then
				task.spawn(use, player, key)
			elseif fresh then
				note(
					player,
					`Merci ! {nameOf(key)} rangé dans tes fournitures : trop tard cette fois, il servira plus tard.`
				)
			else
				note(player, `Merci ! {nameOf(key)} rangé dans tes fournitures.`)
			end
		end
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

---------------------------------------------------------------------------------------
-- Seconde chance

local function reprieve(players: { Player }): number?
	if not B.Actif then
		return nil
	end
	for _, player in players do
		local ctx = context(player)
		ctx.Fini = false
		for _, key in { "Trousseau", "PassePartout" } do
			if (products[key] or stockOf(player, key) > 0) and Boutique.usable(B, key, ctx) then
				return B.Sursis
			end
		end
	end
	return nil
end

---------------------------------------------------------------------------------------
-- Joueurs, parrainage

local function welcome(player: Player)
	local gifts = 0
	local ok, data = update(player.UserId, function(d)
		gifts = d.Annonces
		d.Annonces = 0
		return gifts > 0
	end)
	if not player.Parent then
		return
	end
	if ok then
		remember(player, data)
	else
		cache[player] = Boutique.clean(nil)
		publish(player)
	end
	local P = B.Parrainage
	local gift = string.lower(nameOf(P.Cadeau))
	if gifts > 0 then
		note(player, `Tes amis invités sont venus : {gifts} {gift} pour toi !`)
	end

	local join = player:GetJoinData()
	local by = tonumber(join and join.ReferredByPlayerId)
	if not (P.Actif and by and by > 0 and by ~= player.UserId) then
		return
	end
	local got = false
	local saved, mine = update(player.UserId, function(d)
		got = Boutique.invited(d, by :: number, P.Cadeau, P.Nombre)
		return got
	end)
	if not (saved and got) then
		return -- déjà invité une fois
	end
	remember(player, mine)
	note(player, `Invité par un ami : {P.Nombre} {gift} offert !`)
	local host = Players:GetPlayerByUserId(by :: number)
	local credited = false
	local _, theirs = update(by :: number, function(d)
		credited = Boutique.referred(d, player.UserId, P.Cadeau, P.Nombre, P.Max, host ~= nil)
		return credited
	end)
	if host and credited then
		remember(host, theirs)
		note(host, `{player.DisplayName} est venu grâce à ton invitation : {P.Nombre} {gift} pour toi !`)
	end
end

-- AdminService : des fournitures de plus dans le stock gardé du joueur, sans payer
-- (une seule écriture pour toutes). Faux si le DataStore n'a pas répondu.
function ShopService.Grant(player: Player, counts: { [string]: number }): boolean
	local ok, data = update(player.UserId, function(d)
		for key, count in counts do
			if Boutique.article(B, key) then
				Boutique.give(d, key, count)
			end
		end
		return true
	end)
	remember(player, data)
	return ok
end

-- AdminService : l'effet tout de suite, sans toucher au stock (joueur libre dans l'internat).
function ShopService.Apply(player: Player, key: string): boolean
	return player:GetAttribute("Etat") == nil and apply(player, key)
end

-- AdminService : les limites par partie repartent de zéro pour tout le monde.
function ShopService.ClearLimits()
	table.clear(used)
	table.clear(teamUsed)
	workspace:SetAttribute("BoutiqueEquipe", "")
	for _, player in Players:GetPlayers() do
		publish(player)
	end
end

local function newGame()
	table.clear(teamUsed)
	table.clear(used)
	table.clear(wanted)
	workspace:SetAttribute("BoutiqueEquipe", nil)
	workspace:SetAttribute("Plan", nil)
	for _, player in Players:GetPlayers() do
		for _, effect in { "Feutre", "Sels", "Medaille" } do
			player:SetAttribute(effect, nil)
		end
		publish(player)
	end
end

function ShopService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Boutique"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
end

function ShopService.Start()
	if not B.Actif then
		return
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(B.Magasin)
	end)
	if ok then
		store = result
	else
		warn(`[ShopService] DataStore indisponible ({result}) : achats gardés pour la session.`)
	end
	MarketplaceService.ProcessReceipt = processReceipt
	CageService.SetReprieve(reprieve)
	CageService.OnDefeat(newGame)
	MouiService.SetGuard(saved)
	workspace:GetAttributeChangedSignal("Phase"):Connect(function()
		local phase = workspace:GetAttribute("Phase")
		if phase == "Partie" or phase == "Attente" then
			newGame()
		end
	end)

	remote.OnServerEvent:Connect(function(player: Player, action: unknown, key: unknown)
		local now = os.clock()
		if now - (lastAsk[player] or -math.huge) < B.Delai then
			return
		end
		lastAsk[player] = now
		if action == "Ouvrir" then
			if now - (lastRead[player] or -math.huge) > 20 then
				lastRead[player] = now
				task.spawn(refresh, player)
			end
			return
		end
		if typeof(key) ~= "string" or not Boutique.article(B, key) then
			return
		end
		if action == "Acheter" then
			prompt(player, key, false)
		elseif action == "Utiliser" then
			use(player, key)
		end
	end)
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, _id: number, purchased: boolean)
		local player = Players:GetPlayerByUserId(userId)
		if player and not purchased then
			wanted[player] = nil
		end
	end)

	Players.PlayerAdded:Connect(function(player)
		task.spawn(welcome, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(welcome, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		cache[player] = nil
		used[player] = nil
		wanted[player] = nil
		busy[player] = nil
		lastAsk[player] = nil
		lastRead[player] = nil
	end)

	readProducts()
	task.spawn(function()
		while true do
			task.wait(B.Relire)
			readProducts()
		end
	end)
end

return ShopService
