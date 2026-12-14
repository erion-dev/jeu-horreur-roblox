--[[
	Salle d'attente (le parloir, LobbyService) : le « Registre des entrées » (Ui/LobbyView)
	tant que le joueur attend au parloir (attribut « Etat » = « Attente »).

	  - les noms des joueurs du parloir et leur signature (attribut « Pret ») ;
	  - le pied : [E] Signe le registre · 2 / 3 prêts, le compte à rebours du départ
	    (attribut « Depart » de workspace, heure du serveur), ou « partie en cours » ;
	  - l'invite du registre (étiquette « RegistreInvite ») dit « Signer » ou « Rayer »,
	    cachée pendant une partie ;
	  - fondu au noir à la fin du compte à rebours ; le noir reste jusqu'au début de la
	    cinématique du réveil (ou quelques secondes), puis s'efface ;
	  - la nuit choisie au vote (attribut « Vote » des joueurs du parloir, Shared/Difficulte)
	    et les invites du tableau « Quelle nuit ? » (étiquette « ChoixInvite ») : « Voter » ou
	    « Retirer ton vote », cachées pendant une partie.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local Kit = require(Ui.Kit)
local LobbyView = require(Ui.LobbyView)
local Scale = require(Ui.Scale)
local CinematicController = require(script.Parent.CinematicController)

local LobbyController = {}

local player = Players.LocalPlayer
local A = Config.Attente
local HOLD_MAX = 3 -- secondes de noir au plus après le départ (sans cinématique)

local view: any
local black = 0 -- opacité du voile noir
local leftAt: number? = nil -- heure (os.clock) où on a quitté le parloir pour l'internat

local function waiting(): boolean
	return player:GetAttribute("Etat") == "Attente"
end

local function refreshPrompt(prompt: Instance)
	if prompt:IsA("ProximityPrompt") then
		local inGame = workspace:GetAttribute("Phase") == "Partie"
		prompt.Enabled = waiting() and not inGame
		prompt.ActionText = if player:GetAttribute("Pret") == true then "Rayer" else "Signer"
	end
end

-- Une ardoise du tableau « Quelle nuit ? » : voter, ou retirer son vote.
local function refreshVote(prompt: Instance)
	if prompt:IsA("ProximityPrompt") then
		local inGame = workspace:GetAttribute("Phase") == "Partie"
		prompt.Enabled = waiting() and not inGame and Config.Difficulte.Actif
		local mine = player:GetAttribute("Vote") == prompt:GetAttribute("Niveau")
		prompt.ActionText = if mine then "Retirer ton vote" else "Voter"
	end
end

local function refreshPrompts()
	for _, prompt in CollectionService:GetTagged("RegistreInvite") do
		refreshPrompt(prompt)
	end
	for _, prompt in CollectionService:GetTagged("ChoixInvite") do
		refreshVote(prompt)
	end
end

local function rows(): { LobbyView.Row }
	local list = {}
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("Etat") == "Attente" then
			table.insert(list, { Name = p.DisplayName, Ready = p:GetAttribute("Pret") == true, Me = p == player })
		end
	end
	table.sort(list, function(a, b)
		if a.Me ~= b.Me then
			return a.Me -- toi en premier
		end
		return a.Name < b.Name
	end)
	return list
end

local function update(dt: number)
	local now = workspace:GetServerTimeNow()
	local phase = workspace:GetAttribute("Phase")
	local depart = workspace:GetAttribute("Depart")
	local inLobby = waiting()
	view.Gui.Enabled = inLobby

	if inLobby then
		local list = rows()
		local ready = 0
		for _, r in list do
			if r.Ready then
				ready += 1
			end
		end
		LobbyView.setRows(Kit, view, list)
		-- La nuit : le gagnant du vote du parloir, ou la difficulté de la partie en cours.
		local votes, voters = {}, 0
		for _, p in Players:GetPlayers() do
			if p:GetAttribute("Etat") == "Attente" then
				local vote = p:GetAttribute("Vote")
				table.insert(votes, vote)
				voters += if typeof(vote) == "string" then 1 else 0
			end
		end
		local winner = Difficulte.tally(Config.Difficulte, votes)
		local mine = player:GetAttribute("Vote")
		view.Night.Visible = Config.Difficulte.Actif
		LobbyView.setNight(Kit, view, {
			Level = if phase == "Partie"
				then Difficulte.name(Config.Difficulte, workspace:GetAttribute("Difficulte"))
				else winner,
			Votes = voters,
			Total = #list,
			Mine = if typeof(mine) == "string" then mine else nil,
			InGame = phase == "Partie",
		})
		local meReady = player:GetAttribute("Pret") == true
		if phase == "Partie" then
			LobbyView.setFooter(Kit, view, "encours", {})
		elseif typeof(depart) == "number" then
			LobbyView.setFooter(Kit, view, "depart", { Left = depart - now, MeReady = meReady })
		else
			local limit = workspace:GetAttribute("AttenteFin")
			LobbyView.setFooter(Kit, view, "attente", {
				Ready = ready,
				Total = #list,
				MeReady = meReady,
				Left = if typeof(limit) == "number" then limit - now else nil,
			})
		end
	end

	-- Voile noir : il monte pendant la dernière seconde du compte à rebours, reste noir le
	-- temps d'arriver dans l'internat, puis s'efface quand la cinématique a pris le relais.
	local target = 0
	if inLobby and typeof(depart) == "number" and phase ~= "Partie" then
		target = math.clamp(1 - (depart - now) / A.Fondu, 0, 1)
	elseif leftAt then
		local since = os.clock() - leftAt
		if CinematicController.Playing() or since > HOLD_MAX then
			leftAt = nil
		else
			target = 1
		end
	end
	if target >= black then
		black = target
	else
		black = math.max(target, black - dt / A.Fondu)
	end
	LobbyView.setBlack(view, black)
end

function LobbyController.Start()
	if not A.Actif then
		return
	end
	view = LobbyView.build(Kit, player:WaitForChild("PlayerGui"))
	Scale.attach(view.Gui)
	view.Gui.Enabled = false

	local before = player:GetAttribute("Etat")
	player:GetAttributeChangedSignal("Etat"):Connect(function()
		local now = player:GetAttribute("Etat")
		if before == "Attente" and now ~= "Attente" then
			leftAt = os.clock() -- départ pour l'internat
			black = 1
		end
		before = now
		refreshPrompts()
	end)
	player:GetAttributeChangedSignal("Pret"):Connect(refreshPrompts)
	player:GetAttributeChangedSignal("Vote"):Connect(refreshPrompts)
	workspace:GetAttributeChangedSignal("Phase"):Connect(refreshPrompts)
	CollectionService:GetInstanceAddedSignal("RegistreInvite"):Connect(refreshPrompt)
	CollectionService:GetInstanceAddedSignal("ChoixInvite"):Connect(refreshVote)
	refreshPrompts()
	RunService.RenderStepped:Connect(update)
end

return LobbyController
