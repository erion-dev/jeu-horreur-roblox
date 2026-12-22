--[[
	Badges Roblox (Config.Badges ; chaque badge est créé à la main sur create.roblox.com,
	son id collé dans la config ; Id = 0 : pas encore créé, on ne le donne pas).

	  PremiereEvasion : s'échapper de l'internat (Etat « Sorti »).
	  SansEgratignure : s'échapper sans avoir été emporté par Moui de la partie.
	  Liberateur      : ouvrir la cage de Config.Badges.Liberations coéquipiers en tout ; le
	                    compte est gardé dans le DataStore Config.Badges.Magasin (sans accès aux
	                    API, seulement pendant la session).
	  NuitCauchemar   : être dehors quand la partie est gagnée en difficulté « Cauchemar ».
	  Archiviste      : toutes les pages de l'internat (attribut « Pages » du Player, NoteService).

	Un badge donné : RemoteEvent Remotes.Badges (« Badge », nom du badge) pour une note du
	client (MessageController). On ne redonne jamais un badge déjà eu (UserHasBadgeAsync, en
	cache pour la session).
]]

local BadgeService = game:GetService("BadgeService")
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Pages = require(ReplicatedStorage.Shared.Pages)
local CageService = require(script.Parent.CageService)

local BadgesService = {}

local B = Config.Badges
local remote: RemoteEvent
local store: DataStore? = nil
local owned: { [Player]: { [string]: boolean } } = {}
local caught: { [Player]: boolean } = {} -- emporté par Moui pendant cette partie
local freed: { [Player]: number } = {} -- coéquipiers libérés (pour la session, sans DataStore)

local function badgeId(key: string): number?
	local badge = B.Liste[key]
	local id = badge and badge.Id
	return if typeof(id) == "number" and id > 0 then id else nil
end

local function award(player: Player, key: string)
	local id = badgeId(key)
	if not id or not player.Parent or workspace:GetAttribute("PartieTest") then
		return -- (partie de test : le panneau d'administration a servi)
	end
	local mine = owned[player]
	if not mine then
		mine = {}
		owned[player] = mine
	end
	if mine[key] then
		return
	end
	mine[key] = true -- tout de suite : pas deux appels en même temps
	task.spawn(function()
		local ok, has = pcall(BadgeService.UserHasBadgeAsync, BadgeService, player.UserId, id)
		if ok and has then
			return
		end
		local done, result = pcall(BadgeService.AwardBadge, BadgeService, player.UserId, id)
		if done and result then
			print(`[BadgesService] {player.Name} gagne « {B.Liste[key].Nom} ».`)
			if player.Parent then
				remote:FireClient(player, "Badge", B.Liste[key].Nom)
			end
		else
			mine[key] = nil -- on réessaiera la prochaine fois
			warn(`[BadgesService] Badge « {key} » non donné à {player.Name} : {result}`)
		end
	end)
end

local function onEscape(player: Player)
	award(player, "PremiereEvasion")
	if not caught[player] then
		award(player, "SansEgratignure")
	end
end

-- Coéquipiers libérés : ajoutés au compte du DataStore (ou de la session).
local function onRelease(rescuer: Player, _prisoner: Player)
	if not badgeId("Liberateur") or workspace:GetAttribute("PartieTest") then
		return
	end
	freed[rescuer] = (freed[rescuer] or 0) + 1
	local total = freed[rescuer]
	if store then
		local ok, result = pcall(function()
			return (store :: DataStore):UpdateAsync(`Joueur_{rescuer.UserId}`, function(old)
				local data = if typeof(old) == "table" then old else {}
				data.Liberations = (tonumber(data.Liberations) or 0) + 1
				return data
			end)
		end)
		if ok and typeof(result) == "table" then
			total = math.max(total, tonumber(result.Liberations) or 0)
		end
	end
	if total >= B.Liberations then
		award(rescuer, "Liberateur")
	end
end

local function onEnd(kind: string, players: { Player })
	if kind ~= "Victoire" or workspace:GetAttribute("Difficulte") ~= "Cauchemar" then
		return
	end
	for _, player in players do
		if player:GetAttribute("Etat") == "Sorti" then
			award(player, "NuitCauchemar")
		end
	end
end

local function checkPages(player: Player)
	local text = player:GetAttribute("Pages")
	if typeof(text) ~= "string" then
		return
	end
	local found = {}
	for piece in string.gmatch(text, "%d+") do
		local n = tonumber(piece)
		if n and Pages[n] then
			found[n] = true
		end
	end
	for n = 1, #Pages do
		if not found[n] then
			return
		end
	end
	award(player, "Archiviste")
end

local function onPlayer(player: Player)
	player:GetAttributeChangedSignal("Etat"):Connect(function()
		local state = player:GetAttribute("Etat")
		if state == "Emporte" then
			caught[player] = true
		elseif state == "Sorti" then
			onEscape(player)
		end
	end)
	player:GetAttributeChangedSignal("Pages"):Connect(function()
		checkPages(player)
	end)
	checkPages(player)
end

local function newGame()
	table.clear(caught)
end

function BadgesService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Badges"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
end

function BadgesService.Start()
	if not B.Actif then
		return
	end
	local missing = {}
	for key in B.Liste do
		if not badgeId(key) then
			table.insert(missing, key)
		end
	end
	if #missing > 0 then
		table.sort(missing)
		print(`[BadgesService] Badges sans id (pas encore créés) : {table.concat(missing, ", ")}.`)
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(B.Magasin)
	end)
	if ok then
		store = result
	else
		warn(`[BadgesService] DataStore indisponible ({result}) : libérations comptées pour la session.`)
	end

	CageService.OnRelease(onRelease)
	CageService.OnEnd(onEnd)
	CageService.OnDefeat(newGame) -- appelé à chaque nouvelle partie (après la fin)
	workspace:GetAttributeChangedSignal("Phase"):Connect(function()
		if workspace:GetAttribute("Phase") == "Partie" then
			newGame()
		end
	end)
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		owned[player] = nil
		caught[player] = nil
		freed[player] = nil
	end)
end

return BadgesService
