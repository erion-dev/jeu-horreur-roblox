--[[
	Consignes de la nuit (Config.Consignes, tirage pur Shared/Consignes) : au départ de chaque
	partie, une règle spéciale est tirée au sort (attribut « Consigne » de workspace = sa clé,
	nil = nuit ordinaire) ; elle dure jusqu'au retour au parloir. Les premières parties d'un
	joueur restent ordinaires (attribut « Parties » du Player, BulletinService).
	  Vue, Ouie, Vitesse : MouiService les lit (Consignes.get).
	  Panne   : le courant est coupé dès le début ; chacun a un paquet de piles en plus.
	  Cadenas : une partie des cachettes est fermée à clé (HideService.Lock).
	  Cloche  : le couvre-feu. De temps en temps la cloche sonne (attribut « Cloche » de
	            workspace = heure du serveur du silence) : pendant le silence, qui bouge sans
	            être caché est entendu de très loin (RemoteEvent Remotes.Consigne « Bouge » /
	            « Sage » vers ce joueur).
	  Brume   : ConsigneController épaissit la brume chez chacun.
	ConsigneService.OnQuiet(fn(joueur)) : couvre-feu respecté.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Consignes = require(ReplicatedStorage.Shared.Consignes)
local CageService = require(script.Parent:WaitForChild("CageService"))
local HideService = require(script.Parent:WaitForChild("HideService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))
local PowerService = require(script.Parent:WaitForChild("PowerService"))

local C = Config.Consignes
local B = C.CouvreFeu

local ConsigneService = {}

local remote: RemoteEvent
local rng = Random.new()
local last: string? = nil
local token = 0
local quiet: { (Player) -> () } = {}

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function free(player: Player): boolean
	return player:GetAttribute("Etat") == nil and rootOf(player) ~= nil
end

-- Un silence : qui bouge est entendu (une seule fois par silence).
local function silence()
	local places: { [Player]: Vector3 } = {}
	local moved: { [Player]: boolean } = {}
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if free(player) and root then
			places[player] = root.Position
		end
	end
	local ends = os.clock() + B.Silence
	while os.clock() < ends do
		task.wait(0.25)
		for player, before in places do
			local root = rootOf(player)
			if not free(player) or not root or player.Parent ~= Players then
				places[player] = nil
				continue
			end
			local at = root.Position
			places[player] = at
			if HideService.IsHidden(player) or moved[player] then
				continue
			end
			if (at - before).Magnitude > B.Ecart then
				moved[player] = true
				NoiseService.Emit(at, B.Bruit, 1.5)
				remote:FireClient(player, "Bouge")
			end
		end
	end
	for player in places do
		if not moved[player] then
			remote:FireClient(player, "Sage")
			for _, fn in quiet do
				task.spawn(fn, player)
			end
		end
	end
end

local function curfew(mine: number)
	local wait = rng:NextNumber(B.Premiere[1], B.Premiere[2])
	while true do
		task.wait(wait)
		if mine ~= token then
			return
		end
		if not CageService.IsDefeated() then
			workspace:SetAttribute("Cloche", workspace:GetServerTimeNow() + B.Delai)
			task.wait(B.Delai)
			if mine ~= token then
				return
			end
			silence()
			workspace:SetAttribute("Cloche", nil)
		end
		wait = rng:NextNumber(B.Ensuite[1], B.Ensuite[2])
	end
end

-- Applique une règle (nil = nuit ordinaire). Aussi pour les tests.
function ConsigneService.Apply(key: string?)
	token += 1
	workspace:SetAttribute("Consigne", key)
	workspace:SetAttribute("Cloche", nil)
	local rule = Consignes.get(C, key)
	HideService.Lock(rule.Cadenas or 0)
	if rule.Panne then
		PowerService.Cut()
		for _, player in Players:GetPlayers() do
			if player:GetAttribute("Etat") ~= "Attente" then
				local packs = player:GetAttribute("Piles")
				local n = if typeof(packs) == "number" then packs else 0
				player:SetAttribute("Piles", math.min(Config.Lampe.Reserve, n + 1))
			end
		end
	end
	if rule.Cloche then
		task.spawn(curfew, token)
	end
	if key then
		print(`[ConsigneService] Cette nuit : {rule.Nom}.`)
	end
end

local function begin()
	task.wait() -- (les joueurs de la partie viennent de quitter le parloir)
	local played: number? = nil
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Etat") ~= "Attente" then
			local n = player:GetAttribute("Parties")
			played = math.min(played or math.huge, if typeof(n) == "number" then n else 0)
		end
	end
	local key = Consignes.pick(C, played, last, function()
		return rng:NextNumber()
	end)
	last = key or last
	ConsigneService.Apply(key)
end

function ConsigneService.OnQuiet(fn: (Player) -> ())
	table.insert(quiet, fn)
end

function ConsigneService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Consigne"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
end

function ConsigneService.Start()
	if not C.Actif then
		return
	end
	local function onPhase()
		if workspace:GetAttribute("Phase") == "Partie" then
			begin()
		else
			ConsigneService.Apply(nil)
		end
	end
	workspace:GetAttributeChangedSignal("Phase"):Connect(onPhase)
	if workspace:GetAttribute("Phase") == "Partie" then
		begin()
	end
end

return ConsigneService
