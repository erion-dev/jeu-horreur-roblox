--[[
	Signaux d'équipe (Config.Signal) : montrer un endroit à ses coéquipiers sans faire de bruit.
	RemoteEvent Remotes.Signal :
	  client → « Ici », point visé (SignalController) ;
	  serveur → « Signal », joueur, clé (Config.Signal.Genres), point : à tous ceux de la partie.
	Le serveur vérifie la distance et le rythme, et choisit lui-même ce qui est montré
	(Shared/Signaux) : Moui seulement s'il est vraiment en vue. Un prisonnier appelle à l'aide
	depuis sa cage. Seul, on ne signale rien.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Signaux = require(ReplicatedStorage.Shared.Signaux)
local BulletinService = require(script.Parent:WaitForChild("BulletinService"))
local ObjectiveService = require(script.Parent:WaitForChild("ObjectiveService"))

local SignalService = {}

local G = Config.Signal
local remote: RemoteEvent
local times: { [Player]: { number } } = {}

-- Objets utiles, d'après leur étiquette (celles des invites : l'objet est encore là).
local TAGS = {
	PilesInvite = "Piles",
	ReveilInvite = "Reveil",
	ExtincteurInvite = "Extincteur",
	EpingleInvite = "Epingle",
	PageInvite = "Page",
	PorteCage = "Cage",
	EntreeCachette = "Cachette",
	GenerateurInvite = "Generateur",
	CoffreInvite = "Coffre",
	ChiffreInvite = "Chiffre",
}

local function positionOf(instance: Instance?): Vector3?
	if not instance then
		return nil
	elseif instance:IsA("BasePart") then
		return instance.Position
	elseif instance:IsA("Attachment") then
		return instance.WorldPosition
	elseif instance:IsA("Model") then
		return instance:GetPivot().Position
	end
	return nil
end

local function partOf(player: Player, name: string): BasePart?
	local character = player.Character
	local part = character and character:FindFirstChild(name)
	return if part and part:IsA("BasePart") then part else nil
end

-- Moui, si rien ne le cache à ce joueur.
local function visibleMoui(from: Vector3): Vector3?
	local moui = CollectionService:GetTagged("Moui")[1]
	local root = moui and moui:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignored: { Instance } = { moui }
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(ignored, other.Character)
		end
	end
	params.FilterDescendantsInstances = ignored
	return if workspace:Raycast(from, root.Position - from, params) then nil else root.Position
end

local function things(): { Signaux.Thing }
	local list: { Signaux.Thing } = {}
	for _, target in ObjectiveService.Targets() do
		local at = positionOf(target)
		if at then
			local key = if target:HasTag("Cle") then "Cle" elseif target:HasTag("Sortie") then "Sortie" else "Provision"
			table.insert(list, { Position = at, Cle = key })
		end
	end
	for tag, key in TAGS do
		for _, prompt in CollectionService:GetTagged(tag) do
			local at = positionOf(prompt.Parent)
			if at then
				table.insert(list, { Position = at, Cle = key })
			end
		end
	end
	return list
end

local function inGame(player: Player): boolean
	return player:GetAttribute("Etat") ~= "Attente"
end

local function signal(player: Player, point: unknown)
	local state = player:GetAttribute("Etat")
	local head = partOf(player, "Head")
	if
		not head
		or typeof(point) ~= "Vector3"
		or point ~= point
		or (state ~= nil and state ~= "Prisonnier")
		or workspace:GetAttribute("Phase") ~= "Partie"
	then
		return
	end
	local receivers = {}
	for _, other in Players:GetPlayers() do
		if inGame(other) then
			table.insert(receivers, other)
		end
	end
	local list = times[player] or {}
	times[player] = list
	if #receivers < 2 or not Signaux.allow(G, list, os.clock()) then
		return
	end
	local key, at = "Aide", head.Position + Vector3.new(0, 2, 0)
	if state == nil then
		local delta = (point :: Vector3) - head.Position
		if not (delta.Magnitude <= G.Portee + 6) then
			return -- trop loin (ou un nombre absurde)
		end
		at = point :: Vector3
		key = Signaux.pick(G, at, { Moui = visibleMoui(head.Position), Objets = things() })
	end
	for _, other in receivers do
		remote:FireClient(other, "Signal", player, key, at)
	end
	BulletinService.Count(player, "Signal")
end

function SignalService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Signal"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
end

function SignalService.Start()
	if not G.Actif then
		return
	end
	remote.OnServerEvent:Connect(function(player: Player, action: unknown, point: unknown)
		if action == "Ici" then
			signal(player, point)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		times[player] = nil
	end)
	print("[SignalService] Signaux d'équipe prêts.")
end

return SignalService
