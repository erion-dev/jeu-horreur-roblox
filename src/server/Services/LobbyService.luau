--[[
	Salle d'attente : le grand parloir de l'internat (workspace.Parloir, Plan.buildLobby).

	Les joueurs apparaissent dans la grande salle (attribut « Etat » du Player = « Attente »).
	Au sud, quatre alcôves « PORTE n » : entrer dans une alcôve (zone étiquetée « PorteZone »,
	attribut « Porte ») fait rejoindre son groupe, Config.Attente.Places joueurs au plus
	(logique pure : Shared/Groupes) ; un joueur de trop est reconduit dans la salle. En sortir
	fait quitter le groupe. Attribut du Player « Porte » = numéro de son groupe.

	On reste dans son groupe malgré un saut ou une bousculade (Config.Attente.Marge et Sortie).
	Sur le serveur d'un groupe, tout le monde fait partie du groupe, même hors de l'alcôve.

	Chaque groupe a son registre (invite « Signer » étiquetée « RegistreInvite », attribut
	« Porte » ; attribut du Player « Pret »), son ardoise « Quelle nuit ? » (invites « Voter »
	étiquetées « ChoixInvite », attributs « Niveau » et « Porte » ; attribut du Player « Vote »)
	et son compte à rebours (Shared/Lobby : quand tout le groupe a signé, ou au plus tard
	AttenteMax secondes après la première signature).

	Départ d'un groupe :
	  - en ligne, depuis le grand parloir : le groupe part dans un serveur à lui (serveur
	    réservé, TeleportService), avec { Porte, Nuit, Joueurs } ; la porte se rouvre quand il
	    est parti (ou si la téléportation échoue). Plusieurs groupes jouent donc en même temps ;
	  - dans Studio, ou sur le serveur d'un groupe : la partie se joue ici, dans l'internat de
	    ce serveur, avec les seuls joueurs du groupe (un groupe à la fois : les autres portes
	    sont « occupées »).
	Un joueur dont la téléportation a raté (après Config.Attente.Essais essais) rejoint le
	serveur de son groupe en signant à nouveau le registre de sa porte (Config.Attente.Rejoindre).
	Sur le serveur d'un groupe, la première partie commence d'elle-même quand tout le groupe
	est arrivé (au plus tard Config.Attente.Arrivee s après le premier) ; un joueur du groupe
	qui arrive pendant la partie y entre directement. Après chaque partie,
	le groupe revient dans le parloir de son serveur et peut rejouer par une porte ; le
	portemanteau (invite « Retourner au grand parloir ») ramène dans un grand parloir public.

	Attributs des zones « PorteZone » (pour les clients) : « Etat » (« Attente », « Depart »,
	« Voyage », « Partie », « Occupe » ou « Arrivee »), « Depart » et « AttenteFin » (heures du
	serveur), « Nuit » (niveau qui l'emporte au vote du groupe). Attributs de workspace :
	« Phase » (« Partie » pendant une partie dans l'internat de ce serveur, sinon « Attente »),
	« Difficulte » (posée au lancement), « Equipe » (vrai sur le serveur d'un groupe).
	RemoteEvent Remotes.Parloir : « Note » + texte vers un client.

	Un joueur qui arrive pendant une partie attend au parloir. À la fin de la partie
	(CageService.SetReturn), les joueurs de la partie reviennent au parloir.
	Config.Attente.Actif = false : pas de parloir, la partie commence tout de suite.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Groupes = require(ReplicatedStorage.Shared.Groupes)
local Lobby = require(ReplicatedStorage.Shared.Lobby)
local CageService = require(script.Parent:WaitForChild("CageService"))
local PlayerService = require(script.Parent:WaitForChild("PlayerService"))

local A = Config.Attente
local D = Config.Difficulte
local CHALK = Color3.fromRGB(205, 205, 194)
local CHOSEN = Color3.fromRGB(236, 210, 120) -- craie jaune : l'ardoise gagnante
local VOYAGE_MAX = 40 -- secondes : au-delà, une téléportation est tenue pour ratée

-- Serveur réservé par un groupe (pas un serveur privé acheté par un joueur).
local TEAM = game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0
-- Les groupes partent-ils dans leur propre serveur ? (pas dans Studio, où TeleportService
-- ne marche pas, ni depuis le serveur d'un groupe)
local TELEPORT = not TEAM and not RunService:IsStudio()

local LobbyService = {}

type Night = { Level: string, Name: TextLabel?, Votes: TextLabel?, Shown: string? }
type Porte = {
	N: number,
	Zone: BasePart,
	Lobby: Lobby.Lobby,
	Etat: string,
	Sign: TextLabel?, -- ligne « Etat » de l'enseigne au-dessus de l'arcade
	Shown: string?,
	Nights: { Night },
	Since: number, -- (os.clock) début du voyage
}

local portes: { Porte } = {}
local groups: Groupes.Groupes
local inRound: { [Player]: boolean } = {} -- joueurs de la partie en cours dans l'internat
local roundPorte: number? = nil
local lobbySpawns: { SpawnLocation } = {}
local roundSpawns: { SpawnLocation } = {}
local lastSign: { [Player]: number } = {}
local lastVote: { [Player]: number } = {}
local lastRefused: { [Player]: number } = {}
local tries: { [Player]: number } = {} -- essais de la téléportation en cours (nil : aucune)
local outside: { [Player]: number } = {} -- (os.clock) depuis quand un membre est hors de son alcôve
-- Joueurs partis (ou qui devaient partir) dans le serveur d'un groupe : de quoi les y renvoyer.
local departed: { [Player]: { Options: TeleportOptions, Porte: number, At: number } } = {}
local seen: { [Player]: boolean } = {} -- (serveur d'un groupe) déjà apparu une fois ici
local turn = 0
local remote: RemoteEvent
-- Serveur d'un groupe : qui est attendu, depuis quand.
local journey: any = nil
local firstArrival: number? = nil
local arrivals = true -- (serveur d'un groupe) la première partie n'a pas encore commencé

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

local function note(player: Player, text: string)
	if remote then
		remote:FireClient(player, "Note", text)
	end
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Serveur d'un groupe : un joueur du groupe qui arrive pendant la partie (téléportation lente
-- ou ratée puis reprise) y entre directement au lieu d'attendre la fin au parloir.
local function lateJoin(player: Player): boolean
	if not TEAM or roundPorte == nil or seen[player] or inRound[player] then
		return false
	end
	if workspace:GetAttribute("Phase") ~= "Partie" or CageService.IsDefeated() then
		return false
	end
	return Groupes.expected(journey, player.UserId)
end

-- Où apparaît ce joueur : dans l'internat s'il fait partie de la partie, sinon au parloir.
local function spawnRule(player: Player): SpawnLocation?
	if lateJoin(player) then
		inRound[player] = true
		player:SetAttribute("Etat", nil)
		player:SetAttribute("Pret", nil)
		player:SetAttribute("Porte", roundPorte)
		print(`[LobbyService] {player.Name} rejoint la partie en cours de son groupe.`)
		task.delay(6, function()
			if player.Parent == Players and inRound[player] then
				note(player, "Ton groupe avait déjà commencé : tu le rejoins dans l’internat.")
			end
		end)
	end
	seen[player] = true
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

-- La partie se joue-t-elle dans l'internat de ce serveur ?
local function busy(): boolean
	return roundPorte ~= nil
end

local function setPorte(player: Player, n: number?)
	player:SetAttribute("Porte", n)
	player:SetAttribute("Pret", false) -- (changer de groupe efface sa signature)
end

-- Votes d'un groupe → gagnant et voix par niveau.
local function tally(porte: Porte): (string, { [string]: number })
	local votes = {}
	for _, player in groups:members(porte.N) do
		table.insert(votes, player:GetAttribute("Vote"))
	end
	return Difficulte.tally(D, votes)
end

-- Les voix à la craie (« I I I ») et l'ardoise gagnante en jaune, sur le tableau du groupe.
local function drawVotes(porte: Porte)
	local winner, counts = tally(porte)
	porte.Zone:SetAttribute("Nuit", winner)
	for _, night in porte.Nights do
		local n = counts[night.Level] or 0
		local key = `{n}{if night.Level == winner then "*" else ""}`
		if key == night.Shown then
			continue
		end
		night.Shown = key
		if night.Votes then
			night.Votes.Text = table.concat(table.create(n, "I"), " ")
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

local function setState(porte: Porte, state: string)
	porte.Etat = state
	porte.Zone:SetAttribute("Etat", state)
	if state ~= "Depart" and state ~= "Arrivee" then
		porte.Zone:SetAttribute("Depart", nil)
	end
	if state ~= "Attente" and state ~= "Arrivee" then
		porte.Zone:SetAttribute("AttenteFin", nil)
	end
end

-- La porte se rouvre : nouvelle attente, ceux qui sont restés doivent signer à nouveau.
local function reopen(porte: Porte)
	porte.Lobby:reset()
	groups:setOpen(porte.N, true)
	setState(porte, "Attente")
	for _, player in groups:members(porte.N) do
		player:SetAttribute("Pret", false)
	end
end

-- Partie dans l'internat de ce serveur, avec ces joueurs.
local function launchHere(porte: Porte, members: { Player }, night: string?)
	roundPorte = porte.N
	groups:setOpen(porte.N, false)
	setState(porte, "Partie")
	if D.Actif then
		-- La difficulté d'abord : les services remettent piles et réveils en conséquence.
		local level = night or tally(porte)
		workspace:SetAttribute("Difficulte", level)
		print(`[LobbyService] Difficulté : {level}.`)
	end
	setPhase("Partie")
	for _, player in members do
		inRound[player] = true
		player:SetAttribute("Pret", nil)
		player:SetAttribute("Etat", nil)
		task.spawn(PlayerService.Spawn, player)
	end
	print(`[LobbyService] Porte {porte.N} : la partie commence ({#members} joueurs).`)
end

-- En ligne : le groupe part dans un serveur à lui.
local function launchAway(porte: Porte, members: { Player })
	groups:setOpen(porte.N, false)
	setState(porte, "Voyage")
	porte.Since = os.clock()
	local ids = {}
	for _, player in members do
		table.insert(ids, player.UserId)
		tries[player] = 0
	end
	local night = tally(porte)
	task.spawn(function()
		local ok, result = pcall(function()
			return (TeleportService:ReserveServer(game.PlaceId))
		end)
		if ok then
			local options = Instance.new("TeleportOptions")
			options.ReservedServerAccessCode = result
			options:SetTeleportData({ Porte = porte.N, Nuit = night, Joueurs = ids })
			local here = {}
			for _, player in members do
				if player.Parent == Players then
					table.insert(here, player)
					-- (de quoi le renvoyer dans ce serveur si sa téléportation rate)
					departed[player] = { Options = options, Porte = porte.N, At = os.clock() }
				end
			end
			local err
			ok, err = pcall(function()
				TeleportService:TeleportAsync(game.PlaceId, here, options)
			end)
			result = if ok then result else err
		end
		if not ok then
			warn(`[LobbyService] Porte {porte.N} : téléportation impossible ({result}).`)
			for _, player in members do
				tries[player] = nil
				departed[player] = nil -- (personne n'est parti : on repartira dans un autre serveur)
			end
			if porte.Etat == "Voyage" then
				for _, player in groups:members(porte.N) do
					note(player, "Le départ a échoué. Signez à nouveau le registre pour réessayer.")
				end
				reopen(porte)
			end
		end
	end)
	print(`[LobbyService] Porte {porte.N} : le groupe part dans son serveur ({#members} joueurs, {night}).`)
end

local function launch(porte: Porte)
	local members = groups:members(porte.N)
	if TELEPORT then
		launchAway(porte, members)
	else
		launchHere(porte, members)
	end
end

-- Fin de la partie (CageService) : les joueurs de la partie reviennent au parloir.
local function returnAll()
	local n = roundPorte
	roundPorte = nil
	table.clear(inRound)
	setPhase("Attente")
	workspace:SetAttribute("Reveil", nil) -- (la cinématique de la partie finie ne se rejoue pas)
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Etat") ~= "Attente" then
			groups:leave(player)
			player:SetAttribute("Porte", nil)
			player:SetAttribute("Etat", "Attente")
			player:SetAttribute("Pret", false)
			task.spawn(PlayerService.Spawn, player)
		end
	end
	if n and portes[n] then
		groups:clear(n)
		reopen(portes[n])
	end
end

-- Un joueur de trop (ou une porte fermée) : reconduit dans la grande salle.
local function refuse(player: Player, porte: Porte, why: string?)
	local root = rootOf(player)
	local zone = porte.Zone
	if root then
		local at = Vector3.new(zone.Position.X, root.Position.Y, zone.Position.Z - zone.Size.Z / 2 - 3.5)
		local character = player.Character :: Model
		character:PivotTo(CFrame.lookAt(at, at - Vector3.zAxis))
	end
	local now = os.clock()
	if now - (lastRefused[player] or 0) > 2 then
		lastRefused[player] = now
		note(
			player,
			if why == "Complet"
				then `Porte {porte.N} : le groupe est complet ({A.Places} joueurs). Essaie une autre porte.`
				else `Porte {porte.N} : ce groupe est parti. Attends qu'elle se rouvre.`
		)
	end
end

-- Dans l'alcôve (margin = 0), ou assez près pour y rester (un saut, une bousculade).
local function inZone(porte: Porte, position: Vector3, margin: number): boolean
	return Groupes.inside(porte.Zone.CFrame:PointToObjectSpace(position), porte.Zone.Size / 2, margin)
end

local function zoneAt(position: Vector3): Porte?
	for _, porte in portes do
		if inZone(porte, position, 0) then
			return porte
		end
	end
	return nil
end

-- Serveur d'un groupe : la porte du groupe.
local function teamPorte(): Porte
	return portes[if journey then math.clamp(journey.Porte, 1, #portes) else 1]
end

-- Serveur d'un groupe : tout le monde fait partie du groupe, même hors de l'alcôve (personne
-- ne reste au parloir au départ de la partie suivante).
local function joinTeam()
	local porte = teamPorte()
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Etat") == "Attente" and groups:porteOf(player) == nil then
			if groups:join(player, porte.N) then
				setPorte(player, porte.N)
			end
		end
	end
end

-- Qui est dans quelle alcôve : on rejoint le groupe en y entrant, on le quitte en sortant.
local function updateMembers(now: number)
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Etat") ~= "Attente" then
			continue -- (dans l'internat)
		end
		local current = groups:porteOf(player)
		if current and not groups:isOpen(current) then
			continue -- groupe en route : il reste dans son groupe
		end
		local root = rootOf(player)
		if not root then
			continue
		end
		if current then
			-- On reste dans son groupe tant qu'on est près de son alcôve, ou qu'on n'en est sorti
			-- que depuis peu.
			local stays, since =
				Groupes.stays(inZone(portes[current], root.Position, A.Marge), outside[player], now, A.Sortie)
			outside[player] = since
			if stays then
				continue
			end
			groups:leave(player)
			setPorte(player, nil)
		end
		local porte = zoneAt(root.Position)
		if porte then
			local ok, why = groups:join(player, porte.N)
			if ok then
				setPorte(player, porte.N)
			else
				refuse(player, porte, why)
			end
		end
	end
end

-- Téléportation ratée : le joueur rejoint le serveur de son groupe (même serveur réservé).
local function rejoin(player: Player): boolean
	local trip = departed[player]
	if not trip or os.clock() - trip.At > A.Rejoindre or tries[player] ~= nil then
		return false -- (tries : une téléportation est déjà en cours)
	end
	tries[player] = 0
	note(player, "Tu rejoins ton groupe…")
	task.spawn(function()
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(game.PlaceId, { player }, trip.Options)
		end)
		if not ok then
			tries[player] = nil
			warn(`[LobbyService] {player.Name} ne peut pas rejoindre son groupe : {err}`)
			note(player, "Impossible de rejoindre ton groupe pour l’instant. Réessaie dans un moment.")
		end
	end)
	return true
end

local function onSign(player: Player, n: number)
	local porte = portes[n]
	if not porte or player:GetAttribute("Etat") ~= "Attente" then
		return
	end
	local now = os.clock()
	if now - (lastSign[player] or 0) < 0.4 then
		return
	end
	local trip = departed[player]
	if trip and trip.Porte == n then
		lastSign[player] = now
		if rejoin(player) then
			return -- son groupe est parti sans lui : il le rejoint
		end
	end
	if groups:porteOf(player) ~= n or not groups:isOpen(n) then
		return
	end
	lastSign[player] = now
	player:SetAttribute("Pret", player:GetAttribute("Pret") ~= true)
end

local function onVote(player: Player, level: string, n: number)
	local porte = portes[n]
	if not porte or player:GetAttribute("Etat") ~= "Attente" or groups:porteOf(player) ~= n or not groups:isOpen(n) then
		return
	end
	local now = os.clock()
	if now - (lastVote[player] or 0) < 0.4 then
		return
	end
	lastVote[player] = now
	player:SetAttribute("Vote", if player:GetAttribute("Vote") == level then nil else level)
	drawVotes(porte)
end

-- Serveur d'un groupe : la première partie part quand tout le groupe est là.
local function tickArrivals(serverNow: number, now: number)
	local porte = teamPorte()
	local present = {}
	for _, player in Players:GetPlayers() do
		table.insert(present, player.UserId)
		-- Chacun est dans le groupe dès son arrivée (même hors de l'alcôve).
		if groups:porteOf(player) == nil and groups:join(player, porte.N) then
			player:SetAttribute("Porte", porte.N)
		end
	end
	if #present == 0 then
		return
	end
	firstArrival = firstArrival or now
	local since = now - (firstArrival :: number)
	local expected = if journey then journey.Joueurs else {}
	if porte.Etat == "Depart" then
		local depart = porte.Zone:GetAttribute("Depart")
		if typeof(depart) == "number" and serverNow >= depart then
			arrivals = false
			launchHere(porte, groups:members(porte.N), if journey then journey.Nuit else nil)
		end
	elseif Groupes.arrived(expected, present, since, A.Arrivee) then
		setState(porte, "Depart")
		porte.Zone:SetAttribute("Depart", serverNow + math.min(A.Compte, 3))
	else
		setState(porte, "Arrivee")
		porte.Zone:SetAttribute("Depart", nil)
		porte.Zone:SetAttribute("AttenteFin", serverNow + (A.Arrivee - since))
	end
end

local function tickPorte(porte: Porte, serverNow: number, now: number)
	local members = groups:members(porte.N)
	drawVotes(porte)
	if porte.Etat == "Voyage" then
		if #members == 0 then
			reopen(porte) -- tout le groupe est parti
		elseif now - porte.Since > VOYAGE_MAX then
			for _, player in members do
				tries[player] = nil -- (le voyage a raté : il pourra rejoindre son groupe)
				note(
					player,
					if departed[player]
						then "Tu n’es pas parti avec ton groupe. Signe à nouveau le registre pour le rejoindre."
						else "Le départ a échoué. Signez à nouveau le registre pour réessayer."
				)
			end
			reopen(porte)
		end
		return
	elseif porte.Etat == "Partie" then
		return
	end
	if busy() and not TELEPORT then
		-- L'internat de ce serveur sert déjà à un autre groupe.
		porte.Lobby:reset()
		setState(porte, "Occupe")
		return
	end
	local ready = {}
	for _, player in members do
		table.insert(ready, player:GetAttribute("Pret") == true)
	end
	local phase = porte.Lobby:update(now, ready)
	if phase == "Partie" then
		launch(porte)
		return
	end
	setState(porte, phase)
	local lobby = porte.Lobby
	-- Heures en temps du serveur pour les clients (compte à rebours).
	porte.Zone:SetAttribute("Depart", if lobby.departAt then serverNow + (lobby.departAt - now) else nil)
	porte.Zone:SetAttribute("AttenteFin", if lobby.forceAt then serverNow + (lobby.forceAt - now) else nil)
end

-- Texte de l'enseigne au-dessus de chaque arcade.
local function drawSign(porte: Porte, serverNow: number)
	if not porte.Sign then
		return
	end
	local depart = porte.Zone:GetAttribute("Depart")
	local left = if typeof(depart) == "number" then depart - serverNow else nil
	local text = Groupes.label(porte.Etat, #groups:members(porte.N), A.Places, left)
	if text ~= porte.Shown then
		porte.Shown = text
		porte.Sign.Text = text
	end
end

local function tick()
	local serverNow = workspace:GetServerTimeNow()
	local now = os.clock()
	if TEAM and arrivals then
		tickArrivals(serverNow, now)
	else
		if TEAM then
			joinTeam()
		else
			updateMembers(now)
		end
		for _, porte in portes do
			tickPorte(porte, serverNow, now)
		end
	end
	for _, porte in portes do
		drawSign(porte, serverNow)
	end
end

-- Invites du registre et des ardoises de chaque porte.
local function makePrompts()
	for _, book in CollectionService:GetTagged("Registre") do
		local n = book:GetAttribute("Porte")
		if not (book:IsA("BasePart") and typeof(n) == "number" and portes[n]) then
			continue
		end
		local attachment = Instance.new("Attachment")
		attachment.Name = "Signature"
		attachment.Position = Vector3.new(0, 0.6, 0)
		attachment.Parent = book
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "SignerRegistre"
		prompt.ActionText = "Signer"
		prompt.ObjectText = `Registre · porte {n}`
		prompt.HoldDuration = A.HoldDuration
		prompt.MaxActivationDistance = 7
		prompt.RequiresLineOfSight = false
		prompt.Style = Enum.ProximityPromptStyle.Custom -- dessinée par PromptController
		prompt:SetAttribute("Porte", n)
		prompt:AddTag("RegistreInvite")
		prompt.Parent = attachment
		prompt.Triggered:Connect(function(player)
			onSign(player, n)
		end)
	end
	for _, board in CollectionService:GetTagged("ChoixNuit") do
		local level = board:GetAttribute("Niveau")
		local n = board:GetAttribute("Porte")
		if
			not (board:IsA("BasePart") and typeof(level) == "string" and D.Niveaux[level])
			or not (typeof(n) == "number" and portes[n])
		then
			continue
		end
		local gui = board:FindFirstChild("Craie")
		local name = gui and gui:FindFirstChild("Nom")
		local votes = gui and gui:FindFirstChild("Votes")
		if name and name:IsA("TextLabel") then
			name:SetAttribute("Couleur", name.TextColor3) -- (le rouge du Cauchemar)
		end
		table.insert(portes[n].Nights, {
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
		prompt:SetAttribute("Porte", n)
		prompt:AddTag("ChoixInvite")
		prompt.Parent = attachment
		prompt.Triggered:Connect(function(player)
			onVote(player, level, n)
		end)
	end
end

-- Serveur d'un groupe : le portemanteau ramène dans un grand parloir public.
local function makeWayBack()
	local parloir = workspace:FindFirstChild("Parloir")
	local rack = parloir and parloir:FindFirstChild("Portemanteau", true)
	local pole = rack and rack:FindFirstChild("Pied")
	if not (pole and pole:IsA("BasePart")) then
		return
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = "Retour"
	attachment.Position = Vector3.new(0, 0, 0)
	attachment.Parent = pole
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RetourParloir"
	prompt.ActionText = "Retourner au grand parloir"
	prompt.ObjectText = "Prendre son manteau"
	prompt.HoldDuration = 1
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt:AddTag("RetourInvite")
	prompt.Parent = attachment
	prompt.Triggered:Connect(function(player)
		if player:GetAttribute("Etat") ~= "Attente" or (tries[player] or 0) > 0 then
			return
		end
		tries[player] = 1
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(game.PlaceId, { player })
		end)
		if not ok then
			tries[player] = nil
			warn(`[LobbyService] Retour au grand parloir impossible : {err}`)
			note(player, "Impossible de rejoindre le grand parloir pour l’instant.")
		end
	end)
end

-- Arrivée sur le serveur d'un groupe : d'où vient-il, qui est attendu ?
local function onArrival(player: Player)
	if not TEAM or journey then
		return
	end
	local ok, data = pcall(function()
		return player:GetJoinData()
	end)
	if ok and typeof(data) == "table" and data.SourcePlaceId == game.PlaceId then
		journey = Groupes.journey(data.TeleportData, D.Niveaux, A.Places)
	end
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
	workspace:SetAttribute("Equipe", if TEAM then true else nil)
	PlayerService.SetSpawnRule(spawnRule)
end

function LobbyService.Start()
	if not A.Actif or #lobbySpawns == 0 then
		return
	end
	local zones = {}
	for _, zone in CollectionService:GetTagged("PorteZone") do
		local n = zone:GetAttribute("Porte")
		if zone:IsA("BasePart") and typeof(n) == "number" then
			zones[n] = zone
		end
	end
	for n = 1, #zones do
		local zone = zones[n]
		local porte: Porte = {
			N = n,
			Zone = zone,
			Lobby = Lobby.new(A),
			Etat = "Attente",
			Nights = {},
			Since = 0,
		}
		portes[n] = porte
		setState(porte, "Attente")
	end
	for _, board in CollectionService:GetTagged("PorteEnseigne") do
		local n = board:GetAttribute("Porte")
		local gui = board:FindFirstChild("Ecriteau")
		local label = gui and gui:FindFirstChild("Etat")
		if typeof(n) == "number" and portes[n] and label and label:IsA("TextLabel") then
			portes[n].Sign = label
		end
	end
	if #portes == 0 then
		warn("[LobbyService] Aucune porte de groupe dans le parloir.")
		return
	end
	groups = Groupes.new(#portes, A.Places)

	remote = Instance.new("RemoteEvent")
	remote.Name = "Parloir"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")

	makePrompts()
	if TEAM then
		makeWayBack()
	end
	CageService.SetReturn(returnAll)

	-- Téléportation ratée : on réessaie (même serveur réservé, mêmes données).
	TeleportService.TeleportInitFailed:Connect(function(player, result, message, placeId, options)
		local n = (tries[player] or 0) + 1
		tries[player] = n
		warn(`[LobbyService] Téléportation de {player.Name} ratée ({result.Name} : {message}), essai {n}.`)
		if n < A.Essais and result ~= Enum.TeleportResult.Unauthorized then
			task.wait(1.5 * n)
			if player.Parent == Players then
				pcall(function()
					TeleportService:TeleportAsync(placeId, { player }, options)
				end)
			end
		else
			tries[player] = nil
			note(
				player,
				if departed[player]
					then "La téléportation a échoué. Signe à nouveau le registre de ta porte pour rejoindre ton groupe."
					else "La téléportation a échoué. Signe à nouveau le registre pour réessayer."
			)
		end
	end)

	Players.PlayerAdded:Connect(onArrival)
	for _, player in Players:GetPlayers() do
		onArrival(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		inRound[player] = nil
		lastSign[player] = nil
		lastVote[player] = nil
		lastRefused[player] = nil
		tries[player] = nil
		outside[player] = nil
		departed[player] = nil
		seen[player] = nil
		groups:leave(player)
	end)
	print(
		`[LobbyService] Parloir prêt : {#lobbySpawns} apparitions, {#portes} portes de {A.Places} joueurs`
			.. if TEAM then " (serveur d'un groupe)." elseif TELEPORT then " (départs en serveur réservé)." else "."
	)
	while true do
		task.wait(0.2)
		local ok, err = pcall(tick)
		if not ok then
			warn(`[LobbyService] {err}`)
		end
	end
end

return LobbyService
