--[[
	Cages (étiquette « Cage » posée par la carte) : prisonniers, libération et défaite.

	  CageService.Reserve(player, from) → cage libre pour ce joueur (loin des autres
	    prisonniers, sinon la plus proche de `from`), réservée pendant que Moui l'emporte
	  CageService.Imprison(player, cage) → met le personnage dans la cage, porte fermée : il
	    y est ancré un instant (Config.Cage.Hold), le temps que son client le voie là, puis
	    reprend la main (sinon son client renvoie son ancienne position, à côté de Moui, et
	    la téléportation est perdue). Un prisonnier hors de sa cage (téléportation ratée,
	    passé entre les barreaux) y est remis (Config.Cage.Guard*).
	  CageService.Cancel(cage) → annule une réservation
	  CageService.OnDefeat(callback) → appelé quand la partie recommence (après une défaite
	    ou une victoire)
	  CageService.SetResult(fn) → fn() donne le résultat quand plus aucun joueur n'est libre
	    dans l'internat : « Victoire » (la nourriture est sortie) ou « Defaite », + un détail
	  CageService.CheckEnd() → à appeler quand un joueur sort de l'internat
	  CageService.OnRelease(fn) → fn(sauveteur, prisonnier) quand une cage est ouverte
	  CageService.OnEnd(fn) → fn(résultat, joueurs de la partie) quand la partie est jouée
	    (« Victoire » ou « Defaite », avant l'écran de fin)
	  CageService.SetReturn(fn) → à la fin de la partie, fn() ramène tout le monde au parloir
	    (LobbyService) ; sans elle, chacun réapparaît dans l'internat
	  Les joueurs au parloir (Etat « Attente ») ne comptent pas : la partie se joue entre ceux
	  qui sont dans l'internat, et seulement pendant la phase « Partie » (attribut « Phase » de
	  workspace, posé par LobbyService ; sans lui, toujours).

	État d'un joueur (attribut « Etat » du Player) : nil (libre), « Emporte » (sur l'épaule
	de Moui), « Prisonnier » ou « Sorti » (échappé de l'internat, ObjectiveService). Un joueur libre maintient E devant la porte pour l'ouvrir
	(ProximityPrompt étiqueté « PorteCage » ; attribut « Active » quand la cage est occupée,
	le client cache l'invite aux prisonniers). Plus personne de libre : défaite ou victoire,
	puis tout recommence (RemoteEvent Remotes.Partie : « Defaite » / « Victoire » + détail,
	« Recommence », « Libere »).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Assets = require(ReplicatedStorage.Shared.Assets)

export type Cage = {
	Model: Model,
	Door: Model,
	DoorRest: CFrame,
	Hinge: CFrame,
	Inside: Vector3,
	Facing: Vector3,
	Drop: Vector3,
	Prompt: ProximityPrompt,
	Prisoner: Player?,
	Reserved: Player?,
	Angle: number,
	Token: number,
}

local CageService = {}

local OPEN_ANGLE = 100 -- degrés
local cages: { Cage } = {}
local defeatCallbacks: { () -> () } = {}
local remote: RemoteEvent
local defeated = false
local resultProvider: (() -> (string?, string?))? = nil
local placing: { [Player]: {} } = {} -- prisonniers ancrés dans leur cage en ce moment
local returnAll: (() -> ())? = nil
local releaseCallbacks: { (Player, Player) -> () } = {}
local endCallbacks: { (string, { Player }) -> () } = {}

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Fait pivoter la porte autour de sa charnière jusqu'à `target` degrés.
-- Son de la porte (CageOuvre, CageFerme), en 3D sur la porte.
local function doorSound(cage: Cage, key: string)
	local id = (Assets.Sons :: any)[key]
	local at = cage.Prompt.Parent
	if typeof(id) ~= "number" or id == 0 or not at then
		return
	end
	local s = Instance.new("Sound")
	s.Name = key
	s.SoundId = `rbxassetid://{id}`
	s.Volume = Config.Sons.Cage
	s.PlaybackSpeed = 0.95 + math.random() * 0.1
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 8
	s.RollOffMaxDistance = Config.Sons.CageDistance
	s.Parent = at
	s:Play()
	s.Ended:Once(function()
		s:Destroy()
	end)
end

local function swing(cage: Cage, target: number, instant: boolean?)
	if not instant and (target > 0) ~= (cage.Angle > 0) then
		doorSound(cage, if target > 0 then "CageOuvre" else "CageFerme")
	end
	cage.Token += 1
	local token = cage.Token
	cage.Door:SetAttribute("Ouverte", target > 0)
	local function set(angle: number)
		cage.Angle = angle
		cage.Door:PivotTo(cage.Hinge * CFrame.Angles(0, math.rad(angle), 0) * cage.Hinge:Inverse() * cage.DoorRest)
	end
	if instant then
		set(target)
		return
	end
	task.spawn(function()
		local start, started = cage.Angle, os.clock()
		while token == cage.Token do
			local t = math.min(1, (os.clock() - started) / 0.5)
			set(start + (target - start) * (t * t * (3 - 2 * t)))
			if t >= 1 then
				break
			end
			RunService.Heartbeat:Wait()
		end
	end)
end

-- Met le personnage dans la cage : ancré (le serveur fait foi), puis rendu à son joueur.
local function placeInCage(cage: Cage, player: Player)
	local character = player.Character
	local root = rootOf(player)
	if not (character and root) then
		return
	end
	local at = cage.Inside + Vector3.new(0, 3, 0)
	root.Anchored = true
	root.CFrame = CFrame.lookAt(at, at + cage.Facing)
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	local token = {}
	placing[player] = token
	task.delay(Config.Cage.Hold, function()
		if placing[player] ~= token then
			return
		end
		placing[player] = nil
		if root.Parent and player.Character == character then
			root.Anchored = false
			if player.Parent then
				pcall(root.SetNetworkOwner, root, player) -- il reprend la main sur son personnage
			end
		end
	end)
end

-- Vrai si le personnage est bien dans la cage (dans ses barreaux, à sa hauteur).
local function inCage(cage: Cage, root: BasePart): boolean
	local d = root.Position - cage.Inside
	return Vector3.new(d.X, 0, d.Z).Magnitude <= Config.Cage.GuardRadius and math.abs(d.Y - 3) <= 4
end

local function setPrisoner(cage: Cage, player: Player?)
	cage.Prisoner = player
	cage.Prompt:SetAttribute("Active", player ~= nil)
end

local function release(cage: Cage, rescuer: Player)
	local prisoner = cage.Prisoner
	if not prisoner or rescuer:GetAttribute("Etat") ~= nil then
		return -- personne à libérer, ou c'est un prisonnier qui essaie
	end
	local root = rootOf(rescuer)
	local prompt = cage.Prompt.Parent :: Attachment
	if not root or (root.Position - prompt.WorldPosition).Magnitude > cage.Prompt.MaxActivationDistance + 4 then
		return
	end
	setPrisoner(cage, nil)
	if placing[prisoner] then
		-- Libéré alors qu'il vient d'arriver : il reprend la main tout de suite.
		placing[prisoner] = nil
		local prisonerRoot = rootOf(prisoner)
		if prisonerRoot then
			prisonerRoot.Anchored = false
			pcall(prisonerRoot.SetNetworkOwner, prisonerRoot, prisoner)
		end
	end
	if prisoner.Parent then
		prisoner:SetAttribute("Etat", nil)
		remote:FireClient(prisoner, "Libere")
		for _, callback in releaseCallbacks do
			task.spawn(callback, rescuer, prisoner)
		end
	end
	swing(cage, OPEN_ANGLE)
	local token = cage.Token
	task.delay(Config.Cage.CloseDelay, function()
		if cage.Token == token and not cage.Prisoner then
			swing(cage, 0)
		end
	end)
end

local function setup(model: Model)
	local socle = model:FindFirstChild("Socle")
	local door = model:FindFirstChild("Porte")
	if not (socle and socle:IsA("BasePart") and door and door:IsA("Model")) then
		warn(`[CageService] Cage incomplète : {model:GetFullName()}`)
		return
	end
	-- Repère de la cage au sol : devant (porte) vers -Z, charnière à gauche (voir Builder:cage).
	local cf = socle.CFrame * CFrame.new(0, -socle.Size.Y / 2, 0)
	local attachment = Instance.new("Attachment")
	attachment.Name = "PorteCage"
	attachment.Parent = socle
	attachment.WorldPosition = (cf * CFrame.new(1.3, 3.5, -3.3)).Position
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "LibererCage"
	prompt.ActionText = "Libérer"
	prompt.ObjectText = "Cage"
	prompt.HoldDuration = Config.Cage.HoldDuration
	prompt.Style = Enum.ProximityPromptStyle.Custom -- dessinée par PromptController
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("Active", false)
	prompt:AddTag("PorteCage")
	prompt.Parent = attachment

	-- Point de dépôt posé par la carte (Builder:cage), sinon devant la porte.
	local depot = socle:FindFirstChild("Depot")
	local drop = if depot and depot:IsA("Attachment")
		then depot.WorldPosition
		else (cf * CFrame.new(1.3, 0, -6.5)).Position
	local cage: Cage = {
		Model = model,
		Door = door,
		DoorRest = door:GetPivot(),
		Hinge = cf * CFrame.new(-0.25, 0, -3),
		Inside = (cf * CFrame.new(0, 0.3, 0.5)).Position,
		Facing = cf.LookVector,
		Drop = drop,
		Prompt = prompt,
		Prisoner = nil,
		Reserved = nil,
		Angle = 0,
		Token = 0,
	}
	prompt.Triggered:Connect(function(player)
		release(cage, player)
	end)
	table.insert(cages, cage)
end

local function forget(player: Player)
	placing[player] = nil
	for _, cage in cages do
		if cage.Prisoner == player then
			setPrisoner(cage, nil)
		end
		if cage.Reserved == player then
			cage.Reserved = nil
		end
	end
end

-- Fin de la partie : cages vidées, puis retour au parloir (ou réapparition dans l'internat).
local function finish()
	table.clear(placing)
	for _, cage in cages do
		setPrisoner(cage, nil)
		cage.Reserved = nil
		swing(cage, 0, true)
	end
	if returnAll then
		returnAll() -- d'abord : la phase repasse à « Attente » avant que Moui se rendorme
	else
		for _, player in Players:GetPlayers() do
			player:SetAttribute("Etat", nil)
			task.spawn(player.LoadCharacterAsync, player)
		end
	end
	for _, callback in defeatCallbacks do
		task.spawn(callback)
	end
	remote:FireAllClients("Recommence")
	defeated = false
end

-- `leaving` : un joueur qui quitte le serveur (encore dans la liste des joueurs).
local function checkDefeat(leaving: Player?)
	local phase = workspace:GetAttribute("Phase")
	if defeated or (phase ~= nil and phase ~= "Partie") then
		return
	end
	local inside = {} -- joueurs de la partie (pas ceux qui attendent au parloir)
	for _, player in Players:GetPlayers() do
		local state = player:GetAttribute("Etat")
		if player == leaving then
			continue
		elseif state == nil then
			return -- quelqu'un est encore libre dans l'internat
		elseif state ~= "Attente" then
			table.insert(inside, player)
		end
	end
	if #inside == 0 then
		if phase == "Partie" then
			defeated = true
			finish() -- tous les joueurs de la partie sont partis : retour au parloir
		end
		return
	end
	local kind, detail = "Defaite", nil
	if resultProvider then
		local k, d = resultProvider()
		if k then
			kind, detail = k, d
		end
	end
	defeated = true
	for _, player in inside do
		remote:FireClient(player, kind, detail)
	end
	for _, callback in endCallbacks do
		task.spawn(callback, kind, table.clone(inside))
	end
	task.delay(if kind == "Victoire" then Config.VictoryDelay else Config.DefeatDelay, finish)
end

function CageService.Reserve(player: Player, from: Vector3): Cage?
	local taken = {}
	for _, cage in cages do
		if cage.Prisoner or cage.Reserved then
			table.insert(taken, cage.Inside)
		end
	end
	local best, bestScore = nil, -math.huge
	for _, cage in cages do
		local free = not cage.Prisoner and not cage.Reserved
		local score
		if #taken == 0 then
			local d = cage.Inside - from
			score = -(Vector3.new(d.X, 0, d.Z).Magnitude + math.abs(d.Y) * 3) -- la plus proche (même étage)
		else
			score = math.huge
			for _, other in taken do
				score = math.min(score, (cage.Inside - other).Magnitude) -- loin des autres
			end
		end
		if not free then
			score -= 10000 -- cage déjà prise : seulement s'il n'y a plus rien
		end
		if score > bestScore then
			best, bestScore = cage, score
		end
	end
	if best then
		best.Reserved = player
	end
	return best
end

-- Points de dépôt de toutes les cages (MouiService y prépare ses chemins).
function CageService.GetDrops(): { Vector3 }
	local drops = {}
	for _, cage in cages do
		table.insert(drops, cage.Drop)
	end
	return drops
end

function CageService.Cancel(cage: Cage?)
	if cage then
		cage.Reserved = nil
	end
end

function CageService.Imprison(player: Player, cage: Cage)
	cage.Reserved = nil
	swing(cage, 0, true)
	doorSound(cage, "CageFerme") -- on l'entend de loin : quelqu'un vient d'être enfermé
	placeInCage(cage, player)
	setPrisoner(cage, player)
	player:SetAttribute("Etat", "Prisonnier")
	checkDefeat()
end

function CageService.OnDefeat(callback: () -> ())
	table.insert(defeatCallbacks, callback)
end

function CageService.SetResult(fn: () -> (string?, string?))
	resultProvider = fn
end

function CageService.CheckEnd()
	checkDefeat()
end

function CageService.OnRelease(callback: (Player, Player) -> ())
	table.insert(releaseCallbacks, callback)
end

function CageService.OnEnd(callback: (string, { Player }) -> ())
	table.insert(endCallbacks, callback)
end

function CageService.SetReturn(fn: () -> ())
	returnAll = fn
end

function CageService.IsDefeated(): boolean
	return defeated
end

function CageService.Init()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	remote = Instance.new("RemoteEvent")
	remote.Name = "Partie"
	remote.Parent = remotes
end

function CageService.Start()
	for _, model in CollectionService:GetTagged("Cage") do
		if model:IsA("Model") then
			setup(model)
		end
	end
	print(`[CageService] {#cages} cages prêtes.`)

	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			for _, cage in cages do
				if cage.Prisoner == player then
					-- Un prisonnier qui réapparaît (bouton Réinitialiser) retourne dans sa cage.
					if not character.Parent then
						character.AncestryChanged:Wait()
					end
					task.wait(0.2)
					if cage.Prisoner == player then
						placeInCage(cage, player)
					end
					return
				end
			end
			-- Nouveau personnage (apparition, nouvelle partie) : il repart libre (ou reste au
			-- parloir).
			forget(player)
			if player:GetAttribute("Etat") ~= "Attente" then
				player:SetAttribute("Etat", nil)
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		forget(player)
		task.defer(checkDefeat, player)
	end)

	-- Gardien : un prisonnier hors de sa cage y est remis.
	task.spawn(function()
		while true do
			task.wait(Config.Cage.GuardInterval)
			for _, cage in cages do
				local prisoner = cage.Prisoner
				local root = prisoner and rootOf(prisoner)
				if prisoner and root and not placing[prisoner] and not inCage(cage, root) then
					warn(`[CageService] {prisoner.Name} était hors de sa cage : remis dedans.`)
					placeInCage(cage, prisoner)
				end
			end
		end
	end)
end

return CageService
