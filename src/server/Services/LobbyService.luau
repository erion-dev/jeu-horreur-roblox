--[[
	Salle d'attente : le parloir de l'internat (workspace.Parloir, Plan.buildLobby).

	Les joueurs y apparaissent (attribut « Etat » du Player = « Attente »). Chacun signe le
	registre (invite « Signer » étiquetée « RegistreInvite », maintenir E) pour se dire prêt
	(attribut « Pret » du Player) ; signer à nouveau raye sa signature. Quand tout le monde a
	signé : compte à rebours (Config.Attente.Compte), puis tout le monde est conduit au
	dortoir A et la partie commence (Moui se réveille : MouiService). Dès la première
	signature, la partie part au plus tard Config.Attente.AttenteMax secondes après (logique
	pure : Shared/Lobby).

	Attributs de workspace : « Phase » (« Attente », « Depart » ou « Partie »), « Depart »
	(heure du serveur du départ, pendant le compte à rebours) et « AttenteFin » (heure limite
	après la première signature).

	Un joueur qui arrive pendant une partie attend au parloir la suivante. À la fin de la
	partie (victoire ou défaite, CageService), tout le monde revient au parloir.
	Config.Attente.Actif = false : pas de parloir, la partie commence tout de suite.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Lobby = require(ReplicatedStorage.Shared.Lobby)
local CageService = require(script.Parent:WaitForChild("CageService"))
local PlayerService = require(script.Parent:WaitForChild("PlayerService"))

local A = Config.Attente

local LobbyService = {}

local lobby = Lobby.new(A)
local inRound: { [Player]: boolean } = {} -- joueurs de la partie en cours
local lobbySpawns: { SpawnLocation } = {}
local roundSpawns: { SpawnLocation } = {}
local lastSign: { [Player]: number } = {}
local turn = 0

local function spawnsIn(folderName: string): { SpawnLocation }
	local list = {}
	local root = workspace:FindFirstChild(folderName)
	if root then
		for _, d in root:GetDescendants() do
			if d:IsA("SpawnLocation") then
				table.insert(list, d)
			end
		end
	end
	table.sort(list, function(a, b)
		return a.Position.X < b.Position.X
	end)
	return list
end

local function pick(list: { SpawnLocation }): SpawnLocation?
	if #list == 0 then
		return nil
	end
	turn += 1
	return list[(turn - 1) % #list + 1]
end

-- Où apparaît ce joueur : dans l'internat s'il fait partie de la partie, sinon au parloir.
local function spawnRule(player: Player): SpawnLocation?
	if inRound[player] then
		return pick(roundSpawns)
	end
	player:SetAttribute("Etat", "Attente")
	if player:GetAttribute("Pret") == nil then
		player:SetAttribute("Pret", false)
	end
	return pick(lobbySpawns)
end

local function setPhase(phase: string)
	workspace:SetAttribute("Phase", phase)
end

-- Départ : tous les joueurs du parloir entrent dans l'internat.
local function launch()
	setPhase("Partie")
	workspace:SetAttribute("Depart", nil)
	workspace:SetAttribute("AttenteFin", nil)
	for _, player in Players:GetPlayers() do
		inRound[player] = true
		player:SetAttribute("Pret", nil)
		player:SetAttribute("Etat", nil)
		task.spawn(PlayerService.Spawn, player)
	end
	print(`[LobbyService] La partie commence ({#Players:GetPlayers()} joueurs).`)
end

-- Fin de la partie (CageService) : tout le monde revient au parloir.
local function returnAll()
	lobby:reset()
	table.clear(inRound)
	setPhase("Attente")
	workspace:SetAttribute("Depart", nil)
	workspace:SetAttribute("AttenteFin", nil)
	workspace:SetAttribute("Reveil", nil) -- (la cinématique de la partie finie ne se rejoue pas)
	for _, player in Players:GetPlayers() do
		player:SetAttribute("Etat", "Attente")
		player:SetAttribute("Pret", false)
		task.spawn(PlayerService.Spawn, player)
	end
end

local function onSign(player: Player)
	if player:GetAttribute("Etat") ~= "Attente" or workspace:GetAttribute("Phase") == "Partie" then
		return
	end
	local now = os.clock()
	if now - (lastSign[player] or 0) < 0.4 then
		return
	end
	lastSign[player] = now
	player:SetAttribute("Pret", player:GetAttribute("Pret") ~= true)
end

local function tick()
	if workspace:GetAttribute("Phase") == "Partie" then
		return
	end
	local ready = {}
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Etat") == "Attente" then
			table.insert(ready, player:GetAttribute("Pret") == true)
		end
	end
	local serverNow = workspace:GetServerTimeNow()
	local now = os.clock()
	local phase = lobby:update(now, ready)
	if phase == "Partie" then
		launch()
		return
	end
	setPhase(phase)
	-- Heures en temps du serveur pour les clients (compte à rebours).
	workspace:SetAttribute("Depart", if lobby.departAt then serverNow + (lobby.departAt - now) else nil)
	workspace:SetAttribute("AttenteFin", if lobby.forceAt then serverNow + (lobby.forceAt - now) else nil)
end

function LobbyService.Init()
	if not A.Actif then
		return
	end
	-- Dans Init (la carte est construite par MapService.Init) : PlayerService.Start fait
	-- apparaître les joueurs déjà là avant LobbyService.Start.
	lobbySpawns = spawnsIn("Parloir")
	roundSpawns = spawnsIn("Internat")
	if #lobbySpawns == 0 then
		warn("[LobbyService] Pas d'apparition dans le parloir : la partie commence tout de suite.")
		return
	end
	-- Avant tout Start : Moui attend la phase « Partie » pour se réveiller.
	setPhase("Attente")
	PlayerService.SetSpawnRule(spawnRule)
end

function LobbyService.Start()
	if not A.Actif or #lobbySpawns == 0 then
		return
	end
	-- Invite du registre.
	for _, book in CollectionService:GetTagged("Registre") do
		if book:IsA("BasePart") then
			local attachment = Instance.new("Attachment")
			attachment.Name = "Signature"
			attachment.Position = Vector3.new(0, 0.6, 0)
			attachment.Parent = book
			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = "SignerRegistre"
			prompt.ActionText = "Signer"
			prompt.ObjectText = "Registre"
			prompt.HoldDuration = A.HoldDuration
			prompt.MaxActivationDistance = 7
			prompt.RequiresLineOfSight = false
			prompt.Style = Enum.ProximityPromptStyle.Custom -- dessinée par PromptController
			prompt:AddTag("RegistreInvite")
			prompt.Parent = attachment
			prompt.Triggered:Connect(onSign)
		end
	end
	CageService.SetReturn(returnAll)
	Players.PlayerRemoving:Connect(function(player)
		inRound[player] = nil
		lastSign[player] = nil
	end)
	print(`[LobbyService] Parloir prêt : {#lobbySpawns} apparitions.`)
	while true do
		task.wait(0.2)
		local ok, err = pcall(tick)
		if not ok then
			warn(`[LobbyService] {err}`)
		end
	end
end

return LobbyService
