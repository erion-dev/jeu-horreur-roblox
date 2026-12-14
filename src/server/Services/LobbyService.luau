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

	Difficulté (Config.Difficulte, Shared/Difficulte) : sur le tableau « Quelle nuit ? »,
	chaque joueur du parloir vote pour une ardoise (invite « Voter » étiquetée « ChoixInvite »,
	attribut « Niveau » ; voter à nouveau pour la même retire le vote). Attribut « Vote » du
	Player, gardé d'une partie à l'autre. Les voix sont écrites à la craie sur les ardoises,
	l'ardoise gagnante en jaune. Au départ, le gagnant devient l'attribut « Difficulte » de
	workspace (lu par MouiService, PileService, ReveilService, VerreService, PowerService et
	les contrôleurs).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Lobby = require(ReplicatedStorage.Shared.Lobby)
local CageService = require(script.Parent:WaitForChild("CageService"))
local PlayerService = require(script.Parent:WaitForChild("PlayerService"))

local A = Config.Attente
local D = Config.Difficulte
local CHALK = Color3.fromRGB(205, 205, 194)
local CHOSEN = Color3.fromRGB(236, 210, 120) -- craie jaune : l'ardoise gagnante

local LobbyService = {}

local lobby = Lobby.new(A)
local inRound: { [Player]: boolean } = {} -- joueurs de la partie en cours
local lobbySpawns: { SpawnLocation } = {}
local roundSpawns: { SpawnLocation } = {}
local lastSign: { [Player]: number } = {}
local lastVote: { [Player]: number } = {}
local turn = 0
-- Ardoises du tableau « Quelle nuit ? » et leur texte à la craie.
local nights: { { Level: string, Name: TextLabel?, Votes: TextLabel?, Shown: string? } } = {}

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

-- Votes des joueurs du parloir → gagnant et voix par niveau.
local function tally(): (string, { [string]: number })
	local votes = {}
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Etat") == "Attente" then
			table.insert(votes, player:GetAttribute("Vote"))
		end
	end
	return Difficulte.tally(D, votes)
end

-- Les voix à la craie (« I I I ») et l'ardoise gagnante en jaune.
local function drawVotes()
	local winner, counts = tally()
	for _, night in nights do
		local n = counts[night.Level] or 0
		local key = `{n}{if night.Level == winner then "*" else ""}`
		if key == night.Shown then
			continue
		end
		night.Shown = key
		local marks = table.create(n, "I")
		if night.Votes then
			night.Votes.Text = table.concat(marks, " ")
		end
		if night.Name then
			local chosen = night.Level == winner
			if chosen then
				night.Name.TextColor3 = CHOSEN
			elseif night.Name:GetAttribute("Couleur") then
				night.Name.TextColor3 = night.Name:GetAttribute("Couleur")
			else
				night.Name.TextColor3 = CHALK
			end
			night.Name.TextTransparency = if chosen then 0 else 0.35
		end
	end
end

local function onVote(player: Player, level: string)
	if player:GetAttribute("Etat") ~= "Attente" or workspace:GetAttribute("Phase") == "Partie" then
		return
	end
	local now = os.clock()
	if now - (lastVote[player] or 0) < 0.4 then
		return
	end
	lastVote[player] = now
	player:SetAttribute("Vote", if player:GetAttribute("Vote") == level then nil else level)
	drawVotes()
end

-- Départ : tous les joueurs du parloir entrent dans l'internat.
local function launch()
	if D.Actif then
		-- La difficulté d'abord : les services remettent piles et réveils en conséquence.
		local winner = tally()
		workspace:SetAttribute("Difficulte", winner)
		print(`[LobbyService] Difficulté : {winner}.`)
	end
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
	drawVotes()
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
	-- Tableau « Quelle nuit ? » : une invite par ardoise.
	for _, board in CollectionService:GetTagged("ChoixNuit") do
		local level = board:GetAttribute("Niveau")
		if not (board:IsA("BasePart") and typeof(level) == "string" and D.Niveaux[level]) then
			continue
		end
		local gui = board:FindFirstChild("Craie")
		local name = gui and gui:FindFirstChild("Nom")
		local votes = gui and gui:FindFirstChild("Votes")
		if name and name:IsA("TextLabel") then
			name:SetAttribute("Couleur", name.TextColor3) -- (le rouge du Cauchemar)
		end
		table.insert(nights, {
			Level = level,
			Name = if name and name:IsA("TextLabel") then name else nil,
			Votes = if votes and votes:IsA("TextLabel") then votes else nil,
		})
		if not D.Actif then
			continue
		end
		local attachment = Instance.new("Attachment")
		attachment.Name = "Vote"
		attachment.Position = Vector3.new(0, -0.4, -0.3)
		attachment.Parent = board
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "VoterNuit"
		prompt.ActionText = "Voter"
		prompt.ObjectText = `Nuit : {level}`
		prompt.HoldDuration = 0.3
		prompt.MaxActivationDistance = 6
		prompt.RequiresLineOfSight = false
		prompt.Style = Enum.ProximityPromptStyle.Custom -- dessinée par PromptController
		prompt:SetAttribute("Niveau", level)
		prompt:AddTag("ChoixInvite")
		prompt.Parent = attachment
		prompt.Triggered:Connect(function(player)
			onVote(player, level)
		end)
	end
	CageService.SetReturn(returnAll)
	Players.PlayerRemoving:Connect(function(player)
		inRound[player] = nil
		lastSign[player] = nil
		lastVote[player] = nil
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
