--[[
	Salle d'attente (le grand parloir, LobbyService) : le « Registre des entrées »
	(Ui/LobbyView) tant que le joueur attend au parloir (attribut « Etat » = « Attente »).

	  - hors d'un groupe : l'état de chaque porte (zones « PorteZone » : attributs « Etat »,
	    « Depart ») et comment former un groupe ;
	  - dans le groupe d'une porte (attribut « Porte » du Player) : ses joueurs et leur
	    signature (attribut « Pret »), la nuit qui l'emporte à son vote, et le pied : [E] Signe
	    le registre · 2 / 3 prêts, le compte à rebours du départ (attribut « Depart » de la
	    zone, heure du serveur), « en route », « occupé »… ;
	  - les invites du registre (« RegistreInvite ») et des ardoises (« ChoixInvite ») ne
	    marchent que dans l'alcôve de son groupe, porte ouverte : « Signer » ou « Rayer »,
	    « Voter » ou « Retirer ton vote » ;
	  - fondu au noir à la fin du compte à rebours ; le noir reste pendant le voyage vers le
	    serveur du groupe, ou jusqu'au début de la cinématique du réveil (quelques secondes au
	    plus), puis s'efface ;
	  - notes du serveur (Remotes.Parloir « Note ») : MessageController.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Difficulte = require(ReplicatedStorage.Shared.Difficulte)
local Groupes = require(ReplicatedStorage.Shared.Groupes)
local Ui = script.Parent.Parent:WaitForChild("Ui")
local Kit = require(Ui.Kit)
local LobbyView = require(Ui.LobbyView)
local Scale = require(Ui.Scale)
local CinematicController = require(script.Parent.CinematicController)
local MessageController = require(script.Parent.MessageController)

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

local function myPorte(): number?
	local n = player:GetAttribute("Porte")
	return if typeof(n) == "number" then n else nil
end

-- Zone de chaque porte (état, compte à rebours, nuit).
local function zones(): { [number]: BasePart }
	local list = {}
	for _, zone in CollectionService:GetTagged("PorteZone") do
		local n = zone:GetAttribute("Porte")
		if zone:IsA("BasePart") and typeof(n) == "number" then
			list[n] = zone
		end
	end
	return list
end

local function stateOf(zone: BasePart?): string
	local state = zone and zone:GetAttribute("Etat")
	return if typeof(state) == "string" then state else "Attente"
end

-- Peut-on signer et voter dans l'alcôve n ?
local function usable(prompt: Instance): boolean
	local n = prompt:GetAttribute("Porte")
	if not waiting() or n ~= myPorte() then
		return false
	end
	local state = stateOf(zones()[n :: number])
	return state == "Attente" or state == "Depart"
end

local function refreshPrompt(prompt: Instance)
	if prompt:IsA("ProximityPrompt") then
		prompt.Enabled = usable(prompt)
		prompt.ActionText = if player:GetAttribute("Pret") == true then "Rayer" else "Signer"
	end
end

-- Une ardoise du tableau « Quelle nuit ? » : voter, ou retirer son vote.
local function refreshVote(prompt: Instance)
	if prompt:IsA("ProximityPrompt") then
		prompt.Enabled = usable(prompt) and Config.Difficulte.Actif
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

local function membersOf(n: number): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("Etat") == "Attente" and p:GetAttribute("Porte") == n then
			table.insert(list, p)
		end
	end
	return list
end

-- Lignes du groupe : toi d'abord, puis les autres par nom.
local function memberRows(n: number, arriving: boolean): { LobbyView.Row }
	local list = {}
	for _, p in membersOf(n) do
		table.insert(list, {
			Name = p.DisplayName,
			Ready = arriving or p:GetAttribute("Pret") == true,
			Me = p == player,
			State = if arriving then "arrivé" else nil,
		})
	end
	table.sort(list, function(a, b)
		if a.Me ~= b.Me then
			return a.Me
		end
		return a.Name < b.Name
	end)
	return list
end

-- Lignes des portes : « Porte 2 ····· 3 / 4 ».
local function porteRows(all: { [number]: BasePart }, now: number): { LobbyView.Row }
	local list = {}
	for n = 1, #all do
		local zone = all[n]
		local state = stateOf(zone)
		local depart = zone:GetAttribute("Depart")
		local count = #membersOf(n)
		local text = Groupes.label(state, count, A.Places, if typeof(depart) == "number" then depart - now else nil)
		table.insert(list, {
			Name = `Porte {n}`,
			Ready = state == "Attente" and count > 0 and count < A.Places,
			Me = false,
			State = string.lower(text),
		})
	end
	return list
end

local function showGroup(n: number, zone: BasePart?, now: number)
	local state = stateOf(zone)
	local arriving = state == "Arrivee"
	local list = memberRows(n, arriving)
	local ready = 0
	for _, r in list do
		if r.Ready then
			ready += 1
		end
	end
	LobbyView.setPlace(Kit, view, `PORTE {n} · GRAND PARLOIR`, "Registre des entrées")
	LobbyView.setRows(Kit, view, list)

	-- La nuit : le gagnant du vote du groupe.
	local voters = 0
	for _, p in membersOf(n) do
		voters += if typeof(p:GetAttribute("Vote")) == "string" then 1 else 0
	end
	local mine = player:GetAttribute("Vote")
	local winner = zone and zone:GetAttribute("Nuit")
	view.Night.Visible = Config.Difficulte.Actif and not arriving
	LobbyView.setNight(Kit, view, {
		Level = Difficulte.name(Config.Difficulte, winner),
		Votes = voters,
		Total = #list,
		Mine = if typeof(mine) == "string" then mine else nil,
	})

	local depart = zone and zone:GetAttribute("Depart")
	local limit = zone and zone:GetAttribute("AttenteFin")
	local meReady = player:GetAttribute("Pret") == true
	if state == "Voyage" then
		LobbyView.setFooter(Kit, view, "voyage", {})
	elseif state == "Occupe" then
		LobbyView.setFooter(Kit, view, "occupe", {})
	elseif state == "Partie" then
		LobbyView.setFooter(Kit, view, "encours", {})
	elseif arriving then
		LobbyView.setFooter(Kit, view, "arrivee", { Left = if typeof(limit) == "number" then limit - now else nil })
	elseif typeof(depart) == "number" then
		LobbyView.setFooter(Kit, view, "depart", { Left = depart - now, MeReady = meReady })
	else
		LobbyView.setFooter(Kit, view, "attente", {
			Ready = ready,
			Total = #list,
			MeReady = meReady,
			Left = if typeof(limit) == "number" then limit - now else nil,
		})
	end
end

local function showChoice(all: { [number]: BasePart }, now: number)
	LobbyView.setPlace(Kit, view, "GRAND PARLOIR DE L’INTERNAT", "Choisis ta porte")
	LobbyView.setRows(Kit, view, porteRows(all, now))
	view.Night.Visible = false
	LobbyView.setFooter(Kit, view, "choix", {
		Places = A.Places,
		Busy = workspace:GetAttribute("Phase") == "Partie",
		Team = workspace:GetAttribute("Equipe") == true,
	})
end

-- Textes du registre dix fois par seconde (ce sont des secondes et des noms), voile noir à
-- chaque image. En partie, plus rien à faire.
local pause = 0

local function update(dt: number)
	local inLobby = waiting()
	if view.Gui.Enabled ~= inLobby then
		view.Gui.Enabled = inLobby
		pause = 0
	end
	if not inLobby and not leftAt and black <= 0 then
		return
	end
	local now = workspace:GetServerTimeNow()
	local all = zones()
	local n = myPorte()
	local zone = if n then all[n] else nil
	local state = stateOf(zone)
	local depart = zone and zone:GetAttribute("Depart")

	pause -= dt
	if inLobby and pause <= 0 then
		pause = 0.1
		if n then
			showGroup(n, zone, now)
		else
			showChoice(all, now)
		end
	end

	-- Voile noir : il monte pendant la dernière seconde du compte à rebours, reste noir pendant
	-- le voyage ou le temps d'arriver dans l'internat, puis s'efface quand la cinématique a pris
	-- le relais.
	local target, text = 0, nil
	if inLobby and n and state == "Voyage" then
		target, text = 1, "En route pour l’internat…"
	elseif inLobby and n and typeof(depart) == "number" then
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
	LobbyView.setBlack(view, black, if black > 0.5 then text else nil)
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
	for _, name in { "Pret", "Vote", "Porte" } do
		player:GetAttributeChangedSignal(name):Connect(refreshPrompts)
	end
	workspace:GetAttributeChangedSignal("Phase"):Connect(refreshPrompts)
	local function watchZone(zone: Instance)
		zone:GetAttributeChangedSignal("Etat"):Connect(refreshPrompts)
	end
	for _, zone in CollectionService:GetTagged("PorteZone") do
		watchZone(zone)
	end
	CollectionService:GetInstanceAddedSignal("PorteZone"):Connect(watchZone)
	CollectionService:GetInstanceAddedSignal("RegistreInvite"):Connect(refreshPrompt)
	CollectionService:GetInstanceAddedSignal("ChoixInvite"):Connect(refreshVote)
	refreshPrompts()

	task.spawn(function()
		local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Parloir", 30)
		if remote and remote:IsA("RemoteEvent") then
			remote.OnClientEvent:Connect(function(kind, text)
				if kind == "Note" and typeof(text) == "string" then
					MessageController.Note(text, Kit.Colors.Laiton)
				end
			end)
		end
	end)
	RunService.RenderStepped:Connect(update)
end

return LobbyController
