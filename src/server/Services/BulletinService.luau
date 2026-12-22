--[[
	Bulletin de la nuit (Config.Bulletin, calculs Shared/Bulletin) : compte ce que chaque joueur
	fait pendant la partie, le note à la fin, lui donne des bons points et garde son dossier.

	  BulletinService.Count(joueur, fait, n?)  → un fait de la partie (les autres services
	    l'appellent : « Aveugle », « Reveil », « Provision »...). Ce service ne dépend que de
	    CageService : tout le monde peut s'en servir.
	  BulletinService.Once(joueur, fait, clé)  → pareil, une seule fois par clé et par partie
	  BulletinService.Facts(joueur)            → les faits comptés (tests)
	Il compte lui-même : Repere (Moui le poursuit), Attrape, Libere, Sorti, Victoire, Partie.

	Dossier : DataStore Config.Bulletin.Magasin, toujours par UpdateAsync (les gains
	s'ajoutent : rien ne se perd si le joueur change de serveur). Attributs du Player :
	« Points », « Grade » (n°), « Parties », « Serie », « Defis » (« 1,0,2 »), « LampeCouleur ».
	RemoteEvent Remotes.Bulletin : vers le client « Bulletin » + données (fin de partie),
	« Dossier » (invite du tableau d'honneur) ; du client « Lampe » + clé (ampoule choisie,
	vérifiée d'après le grade).
	Tableau d'honneur du parloir (étiquette « TableauHonneur ») : OrderedDataStore
	Config.Bulletin.Honneur, relu toutes les Rafraichir secondes.
]]

local CollectionService = game:GetService("CollectionService")
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Bulletin = require(ReplicatedStorage.Shared.Bulletin)
local Config = require(ReplicatedStorage.Shared.Config)
local CageService = require(script.Parent:WaitForChild("CageService"))

local B = Config.Bulletin

local BulletinService = {}

local remote: RemoteEvent
local store: DataStore? = nil
local honour: OrderedDataStore? = nil
local files: { [Player]: Bulletin.Data } = {} -- dossier de chaque joueur (dernière version lue)
local preview: { [Player]: number } = {} -- grade d'essai (AdminService), jamais enregistré
local facts: { [Player]: Bulletin.Facts } = {}
local once: { [Player]: { [string]: boolean } } = {}
local startedAt = 0
local alone = false
local lampPending: { [Player]: boolean } = {}
local names: { [number]: string } = {}

local function today(): number
	return math.floor(os.time() / 86400)
end

local function key(player: Player): string
	return `Joueur_{player.UserId}`
end

local function playing(player: Player): boolean
	local phase = workspace:GetAttribute("Phase")
	return (phase == nil or phase == "Partie") and player:GetAttribute("Etat") ~= "Attente"
end

-- Bons points montrés : ceux du dossier, ou ceux du grade d'essai (Preview).
local function pointsOf(player: Player, data: Bulletin.Data): number
	local index = preview[player]
	return if index then B.Grades[index].Points else data.Points
end

local function publish(player: Player)
	local data = files[player]
	if not data then
		return
	end
	local now = Bulletin.today(data, today())
	local points = pointsOf(player, data)
	local index = Bulletin.grade(B, points)
	player:SetAttribute("Points", points)
	player:SetAttribute("Grade", index)
	player:SetAttribute("Parties", data.Parties)
	player:SetAttribute("Serie", data.Serie)
	player:SetAttribute("Defis", table.concat(now.Defis, ","))
	-- L'ampoule choisie, si le grade la permet toujours.
	local lamp = B.Lampes[1].Cle
	for _, l in Bulletin.lamps(B, index) do
		if l.Cle == data.Lampe then
			lamp = l.Cle
		end
	end
	player:SetAttribute("LampeCouleur", lamp)
end

-- Change le dossier (fn : ancien → nouveau), dans le DataStore s'il est là.
local function update(player: Player, fn: (any) -> Bulletin.Data): boolean
	if store then
		for try = 1, 3 do
			local ok, result = pcall(function()
				return (store :: DataStore):UpdateAsync(key(player), fn)
			end)
			if ok and typeof(result) == "table" then
				files[player] = Bulletin.normalize(result)
				return true
			end
			warn(`[BulletinService] Dossier de {player.Name} non enregistré (essai {try}) : {result}`)
			task.wait(try * 2)
		end
	end
	files[player] = fn(files[player]) -- (sans DataStore : pour cette session)
	return false
end

local function load(player: Player)
	files[player] = Bulletin.normalize(nil)
	publish(player)
	if not store then
		return
	end
	for try = 1, 3 do
		local ok, data = pcall(function()
			return (store :: DataStore):GetAsync(key(player))
		end)
		if ok then
			if player.Parent and data ~= nil then
				files[player] = Bulletin.normalize(data)
				publish(player)
			end
			return
		end
		task.wait(try * 2)
	end
	warn(`[BulletinService] Dossier de {player.Name} illisible.`)
end

---------------------------------------------------------------------------------------
-- Faits

function BulletinService.Count(player: Player?, fact: string, n: number?)
	if not player or not player.Parent or not playing(player) then
		return
	end
	local mine = facts[player]
	if not mine then
		mine = {}
		facts[player] = mine
	end
	mine[fact] = (mine[fact] or 0) + (n or 1)
end

function BulletinService.Once(player: Player?, fact: string, id: string)
	if not player then
		return
	end
	local mine = once[player]
	if not mine then
		mine = {}
		once[player] = mine
	end
	local name = fact .. ":" .. id
	if not mine[name] and playing(player) then
		mine[name] = true
		BulletinService.Count(player, fact)
	end
end

function BulletinService.Facts(player: Player): Bulletin.Facts
	return facts[player] or {}
end

-- AdminService : essaie le grade suivant (après le dernier, retour au vrai), sans rien
-- enregistrer. → son rang, ou nil si le dossier n'est pas chargé.
function BulletinService.Preview(player: Player): number?
	local data = files[player]
	if not data then
		return nil
	end
	local index = player:GetAttribute("Grade")
	local after = (if typeof(index) == "number" then index else 1) + 1
	if after > #B.Grades then
		preview[player] = nil
	else
		preview[player] = after
	end
	publish(player)
	return preview[player] or (Bulletin.grade(B, data.Points))
end

---------------------------------------------------------------------------------------
-- Partie

local function begin()
	table.clear(facts)
	table.clear(once)
	startedAt = os.clock()
	task.defer(function()
		local n = 0
		for _, player in Players:GetPlayers() do
			if player:GetAttribute("Etat") ~= "Attente" then
				n += 1
			end
		end
		alone = n <= 1
	end)
end

local function grade(player: Player, kind: string, seconds: number, level: string?, rule: string?)
	local mine = table.clone(facts[player] or {})
	if kind == "Victoire" and player:GetAttribute("Etat") == "Sorti" then
		mine.Victoire = 1
	end
	if seconds >= B.DureeMini then
		mine.Partie = 1
	end
	local marks = Bulletin.marks(mine, alone)
	local average = Bulletin.average(marks)
	local points = Bulletin.points(B, average, mine, seconds, level, rule, Config.Consignes.Prime)
	local result = { Faits = mine, Points = points, Jour = today() }
	local before = files[player] and files[player].Points or 0
	local gain: any = nil
	-- Partie de test (AdminService) : le bulletin se montre, mais rien n'est enregistré.
	local test = workspace:GetAttribute("PartieTest") == true
	local data: Bulletin.Data
	if test then
		data, gain = Bulletin.apply(B, files[player], result)
	else
		update(player, function(old)
			local new
			new, gain = Bulletin.apply(B, old, result)
			return new
		end)
		if not player.Parent then
			files[player] = nil
			return
		end
		data = files[player]
		publish(player)
	end
	remote:FireClient(player, "Bulletin", {
		Notes = marks,
		Seul = alone,
		Moyenne = average,
		Mention = Bulletin.mention(B, average),
		Appreciation = Bulletin.comment(mine, alone),
		Conseil = if test
			then "Partie de test : ce bulletin n’est pas enregistré."
			else Bulletin.tip(mine, alone, math.random),
		Gain = gain,
		Avant = math.min(before, data.Points),
		Points = data.Points,
		Defis = Bulletin.today(data, today()).Defis,
		Jour = today(),
		Serie = data.Serie,
	})
	if honour and not test and gain and gain.Total > 0 then
		local ok, err = pcall(function()
			(honour :: OrderedDataStore):UpdateAsync(tostring(player.UserId), function(old)
				return math.max(if typeof(old) == "number" then old else 0, data.Points)
			end)
		end)
		if not ok then
			warn(`[BulletinService] Tableau d'honneur non mis à jour : {err}`)
		end
	end
end

local function onEnd(kind: string, players: { Player })
	local seconds = os.clock() - startedAt
	local level = workspace:GetAttribute("Difficulte")
	local rule = workspace:GetAttribute("Consigne")
	for _, player in players do
		task.spawn(
			grade,
			player,
			kind,
			seconds,
			if typeof(level) == "string" then level else nil,
			if typeof(rule) == "string" then rule else nil
		)
	end
end

---------------------------------------------------------------------------------------
-- Tableau d'honneur

local function nameOf(userId: number): string
	local known = names[userId]
	if known then
		return known
	end
	local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, userId)
	if ok and typeof(name) == "string" then
		names[userId] = name
		return name
	end
	return "…"
end

local function refreshBoard()
	local boards = CollectionService:GetTagged("TableauHonneur")
	if #boards == 0 then
		return
	end
	local rows: { { Name: string, Points: number } } = {}
	if honour then
		local ok, pages = pcall(function()
			return (honour :: OrderedDataStore):GetSortedAsync(false, B.Lignes)
		end)
		if ok and pages then
			for _, entry in pages:GetCurrentPage() do
				local id = tonumber(entry.key)
				if id then
					table.insert(rows, { Name = nameOf(id), Points = tonumber(entry.value) or 0 })
				end
			end
		end
	end
	if #rows == 0 then
		-- (pas de DataStore : les élèves présents)
		for player, data in files do
			if data.Points > 0 then
				table.insert(rows, { Name = player.Name, Points = data.Points })
			end
		end
		table.sort(rows, function(a, b)
			return a.Points > b.Points
		end)
	end
	for _, board in boards do
		local gui = board:FindFirstChildOfClass("SurfaceGui")
		for i = 1, B.Lignes do
			local line = gui and gui:FindFirstChild("Ligne" .. i)
			if line and line:IsA("TextLabel") then
				local row = rows[i]
				local _, g = Bulletin.grade(B, if row then row.Points else 0)
				local text = if row then `{i}.  {row.Name}   ·   {g.Nom}   ·   {row.Points}` else `{i}.  …`
				if line.Text ~= text then
					line.Text = text
				end
			end
		end
	end
end

local function setupBoard(board: Instance)
	if not board:IsA("BasePart") or board:FindFirstChild("BulletinInvite") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "BulletinInvite"
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt.ActionText = "Consulter"
	prompt.ObjectText = "Mon bulletin"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt:AddTag("BulletinInvite")
	prompt.Triggered:Connect(function(player)
		if files[player] then
			remote:FireClient(player, "Dossier", { Points = files[player].Points, Jour = today() })
		end
	end)
	prompt.Parent = board
end

---------------------------------------------------------------------------------------

local function chooseLamp(player: Player, lamp: unknown)
	local data = files[player]
	if not data or typeof(lamp) ~= "string" then
		return
	end
	local allowed = false
	for _, l in Bulletin.lamps(B, (Bulletin.grade(B, pointsOf(player, data)))) do
		allowed = allowed or l.Cle == lamp
	end
	if not allowed or data.Lampe == lamp then
		return
	end
	data.Lampe = lamp :: string
	publish(player)
	if lampPending[player] then
		return
	end
	lampPending[player] = true
	task.delay(5, function()
		lampPending[player] = nil
		local chosen = files[player] and files[player].Lampe
		if player.Parent and chosen then
			update(player, function(old)
				local new = Bulletin.normalize(old)
				new.Lampe = chosen
				return new
			end)
			publish(player)
		end
	end)
end

local function onPlayer(player: Player)
	player:GetAttributeChangedSignal("Etat"):Connect(function()
		local state = player:GetAttribute("Etat")
		if state == "Emporte" then
			BulletinService.Count(player, "Attrape")
		elseif state == "Sorti" then
			BulletinService.Once(player, "Sorti", "dehors")
		end
	end)
	load(player)
end

-- Moui vient de repérer quelqu'un.
local function watchMoui(moui: Instance)
	local before: any = nil
	moui:GetAttributeChangedSignal("Etat"):Connect(function()
		local state = moui:GetAttribute("Etat")
		local spotted = state == "Repere" or (state == "Poursuite" and before ~= "Repere" and before ~= "Poursuite")
		before = state
		if spotted then
			task.defer(function() -- (sa cible s'écrit juste après son état)
				local id = moui:GetAttribute("Cible")
				local player = typeof(id) == "number" and Players:GetPlayerByUserId(id)
				if player then
					BulletinService.Count(player, "Repere")
				end
			end)
		end
	end)
end

function BulletinService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Bulletin"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
end

function BulletinService.Start()
	if not B.Actif then
		return
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(B.Magasin)
	end)
	if ok then
		store = result
		local okBoard, board = pcall(function()
			return DataStoreService:GetOrderedDataStore(B.Honneur)
		end)
		honour = if okBoard then board else nil
	else
		warn(`[BulletinService] Pas de DataStore ({result}) : bulletins de cette session seulement.`)
	end
	CageService.OnEnd(onEnd)
	CageService.OnRelease(function(rescuer: Player, _prisoner: Player)
		BulletinService.Count(rescuer, "Libere")
	end)
	workspace:GetAttributeChangedSignal("Phase"):Connect(function()
		if workspace:GetAttribute("Phase") == "Partie" then
			begin()
		end
	end)
	begin()
	remote.OnServerEvent:Connect(function(player: Player, action: unknown, value: unknown)
		if action == "Lampe" then
			chooseLamp(player, value)
		end
	end)
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayer, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		-- (une note en cours d'enregistrement finit toute seule : UpdateAsync a ses données)
		task.delay(20, function()
			files[player], facts[player], once[player], lampPending[player] = nil, nil, nil, nil
			preview[player] = nil
		end)
	end)
	CollectionService:GetInstanceAddedSignal("Moui"):Connect(watchMoui)
	for _, moui in CollectionService:GetTagged("Moui") do
		watchMoui(moui)
	end
	CollectionService:GetInstanceAddedSignal("TableauHonneur"):Connect(setupBoard)
	for _, board in CollectionService:GetTagged("TableauHonneur") do
		setupBoard(board)
	end
	while true do
		refreshBoard()
		task.wait(B.Rafraichir)
	end
end

return BulletinService
