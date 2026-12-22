--[[
	Pages de l'internat à collectionner (Shared/Pages, Config.Pages).

	Les 8 pages (modèles « Page » étiquetés, attribut Numero, posés par Builder:page) restent
	à leur place. Invite « Lire » (E, étiquette « PageInvite », style Custom) sur la feuille :
	la page s'ajoute à la collection du joueur et s'affiche chez lui (NoteController). Le jeu
	continue pendant la lecture : Moui peut arriver.

	Collection : attribut du Player « Pages » (numéros trouvés : « 1,4,7 »), gardée d'une
	partie et d'une session à l'autre dans le DataStore Config.Pages.Magasin (fusion par
	UpdateAsync : on n'efface jamais une page). Sans accès aux API (Studio non autorisé), la
	collection vit le temps de la session.

	Au parloir, invite « Relire » sur le tableau de liège (étiquette « CarnetPages ») : ouvre
	les pages trouvées. RemoteEvent Remotes.Pages vers le client : « Lire », numéro, nouvelle ;
	« Carnet ».
]]

local CollectionService = game:GetService("CollectionService")
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Pages = require(ReplicatedStorage.Shared.Pages)

local BulletinService = require(script.Parent:WaitForChild("BulletinService"))

local P = Config.Pages

local NoteService = {}

local remote: RemoteEvent
local store: DataStore? = nil
local found: { [Player]: { [number]: boolean } } = {}
local loaded: { [Player]: boolean } = {} -- collection lue depuis le DataStore (on peut l'y écrire)
local pending: { [Player]: boolean } = {}

local function encode(set: { [number]: boolean }): string
	local list = {}
	for n in set do
		table.insert(list, n)
	end
	table.sort(list)
	local text = {}
	for _, n in list do
		table.insert(text, tostring(n))
	end
	return table.concat(text, ",")
end

local function key(player: Player): string
	return "joueur_" .. player.UserId
end

local function publish(player: Player)
	player:SetAttribute("Pages", encode(found[player] or {}))
end

local function save(player: Player)
	local set = found[player]
	if not (store and set and loaded[player]) then
		return
	end
	local mine = {}
	for n in set do
		table.insert(mine, n)
	end
	local ok, err = pcall(function()
		(store :: DataStore):UpdateAsync(key(player), function(old)
			local merged = {}
			if typeof(old) == "table" then
				for _, n in old do
					if typeof(n) == "number" and Pages[n] then
						merged[n] = true
					end
				end
			end
			for _, n in mine do
				merged[n] = true
			end
			local list = {}
			for n in merged do
				table.insert(list, n)
			end
			table.sort(list)
			return list
		end)
	end)
	if not ok then
		warn(`[NoteService] Pages de {player.Name} non sauvegardées : {err}`)
	end
end

-- Sauvegarde groupée : quelques secondes après la dernière page trouvée.
local function saveSoon(player: Player)
	if pending[player] then
		return
	end
	pending[player] = true
	task.delay(P.Sauvegarde, function()
		pending[player] = nil
		if player.Parent then
			save(player)
		end
	end)
end

local function load(player: Player)
	found[player] = found[player] or {}
	publish(player)
	if not store then
		return
	end
	for _ = 1, 3 do
		local ok, data = pcall(function()
			return (store :: DataStore):GetAsync(key(player))
		end)
		if ok then
			if typeof(data) == "table" then
				for _, n in data do
					if typeof(n) == "number" and Pages[n] then
						found[player][n] = true
					end
				end
			end
			loaded[player] = true
			publish(player)
			return
		end
		task.wait(2)
	end
	warn(`[NoteService] Pages de {player.Name} illisibles : collection de cette session seulement.`)
end

local function read(player: Player, n: number)
	local state = player:GetAttribute("Etat")
	if state ~= nil and state ~= "Attente" then
		return
	end
	local set = found[player]
	if not set then
		set = {}
		found[player] = set
	end
	local new = not set[n]
	if new then
		set[n] = true
		publish(player)
		saveSoon(player)
	end
	remote:FireClient(player, "Lire", n, new)
	BulletinService.Once(player, "Page", tostring(n))
end

local function makePrompt(parent: BasePart, action: string, object: string, tag: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = tag
	prompt.ActionText = action
	prompt.ObjectText = object
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = P.Portee
	prompt.RequiresLineOfSight = false
	prompt.Style = Enum.ProximityPromptStyle.Custom -- dessinée par PromptController
	prompt:AddTag(tag)
	prompt.Parent = parent
	return prompt
end

function NoteService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Pages"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
end

function NoteService.Start()
	if not P.Actif then
		return
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(P.Magasin)
	end)
	if ok then
		store = result
	else
		warn(`[NoteService] DataStore indisponible ({result}) : les pages ne seront pas gardées.`)
	end

	local count = 0
	for _, model in CollectionService:GetTagged("Page") do
		local n = model:GetAttribute("Numero")
		local sheet = model:FindFirstChild("Feuille")
		if typeof(n) == "number" and Pages[n] and sheet and sheet:IsA("BasePart") then
			local prompt = makePrompt(sheet, "Lire", "Page déchirée", "PageInvite")
			prompt.Triggered:Connect(function(player)
				read(player, n)
			end)
			count += 1
		end
	end
	for _, cork in CollectionService:GetTagged("CarnetPages") do
		if cork:IsA("BasePart") then
			local prompt = makePrompt(cork, "Relire", "Pages trouvées", "CarnetInvite")
			prompt.Triggered:Connect(function(player)
				remote:FireClient(player, "Carnet")
			end)
		end
	end
	print(`[NoteService] {count} pages.`)

	Players.PlayerAdded:Connect(load)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		save(player)
		found[player], loaded[player], pending[player] = nil, nil, nil
	end)
	game:BindToClose(function()
		for _, player in Players:GetPlayers() do
			task.spawn(save, player)
		end
		task.wait(2)
	end)
end

return NoteService
