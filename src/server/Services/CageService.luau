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
	  Boutique (ShopService) :
	  CageService.SetReprieve(fn) → fn(joueurs) quand tout le monde est en cage : secondes de
	    « seconde chance » avant l'écran de défaite (Remotes.Partie « Sursis » + heure de fin,
	    attribut « Sursis » de workspace ; Moui reste figé), ou nil
	  CageService.Escape(player) → passe-partout : il ouvre sa propre cage
	  CageService.ReleaseAll() → trousseau : toutes les cages s'ouvrent
	    Une libération pendant la seconde chance la termine : la partie continue. Ces
	    libérations ne comptent pas pour les badges (OnRelease).
	  CageService.ExtendReprieve(s) → un achat est en cours : encore au moins s secondes
	  CageService.PrisonerCount(), CageService.InReprieve()
	  Prisonnier (PrisonService) : CageService.GetCages(), attribut « Prisonnier » (UserId) du
	  modèle de chaque cage, CageService.SetHope(fn) (la défaite attend qu'il crochète sa serrure).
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
	DoorSolid: { BasePart }, -- pièces de la porte qui arrêtent les joueurs (fermée)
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
local reprieveProvider: (({ Player }) -> number?)? = nil
local reprieve = false -- seconde chance en cours (tout le monde est en cage, Moui figé)
local reprieveToken = 0
local reprieveEnds, reprieveLimit = 0, 0 -- heure du serveur : fin, et fin au plus tard
local hopeProvider: (({ Player }) -> number?)? = nil
local hopeToken = 0
local hopeEnds: number? = nil -- os.clock : jusque-là, la défaite attend (épingle à cheveux)
local checkDefeat: (Player?, boolean?) -> ()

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
	-- Ouverte (ou en train de bouger), elle ne touche personne : on ne reste pas coincé derrière
	-- le battant, et il ne pousse personne à travers les barreaux.
	local function solid(on: boolean)
		for _, part in cage.DoorSolid do
			if part.Parent then
				part.CanCollide = on
			end
		end
	end
	solid(false)
	local function set(angle: number)
		cage.Angle = angle
		cage.Door:PivotTo(cage.Hinge * CFrame.Angles(0, math.rad(angle), 0) * cage.Hinge:Inverse() * cage.DoorRest)
	end
	if instant then
		set(target)
		solid(target <= 0)
		return
	end
	task.spawn(function()
		local start, started = cage.Angle, os.clock()
		while token == cage.Token do
			local t = math.min(1, (os.clock() - started) / 0.5)
			set(start + (target - start) * (t * t * (3 - 2 * t)))
			if t >= 1 then
				solid(target <= 0)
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

-- Un joueur est dans la cage ou dans sa porte.
local function someoneInside(cage: Cage): boolean
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if root then
			local d = root.Position - cage.Inside
			local out = d:Dot(cage.Facing) -- vers la porte
			if Vector3.new(d.X, 0, d.Z).Magnitude < (if out > 2 then 7 else 5) and math.abs(d.Y - 3) < 5 then
				return true
			end
		end
	end
	return false
end

local function setPrisoner(cage: Cage, player: Player?)
	cage.Prisoner = player
	cage.Prompt:SetAttribute("Active", player ~= nil)
	cage.Model:SetAttribute("Prisonnier", if player then player.UserId else nil)
end

-- Seconde chance terminée par une libération (quelqu'un est de nouveau libre) : la partie
-- continue. Vrai s'il y avait une seconde chance en cours.
local function endReprieve(): boolean
	if not reprieve then
		return false
	end
	reprieve = false
	reprieveToken += 1
	defeated = false
	workspace:SetAttribute("Sursis", nil)
	return true
end

-- Ouvre la cage et rend la main au prisonnier. `rescuer` : le coéquipier qui l'a ouverte à la
-- main (nil = passe-partout ou trousseau de la boutique : pas compté pour les badges).
local function free(cage: Cage, rescuer: Player?): boolean
	local prisoner = cage.Prisoner
	if not prisoner then
		return false
	end
	setPrisoner(cage, nil)
	hopeEnds = nil
	workspace:SetAttribute("Espoir", nil)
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
		if rescuer then
			for _, callback in releaseCallbacks do
				task.spawn(callback, rescuer, prisoner)
			end
		end
	end
	swing(cage, OPEN_ANGLE)
	local token = cage.Token
	task.delay(Config.Cage.CloseDelay, function()
		-- Tant que quelqu'un est dedans (ou dans la porte), elle reste ouverte : il s'y
		-- retrouverait enfermé sans être prisonnier, sans aucune invite pour sortir.
		while cage.Token == token and not cage.Prisoner and someoneInside(cage) do
			task.wait(0.5)
		end
		if cage.Token == token and not cage.Prisoner then
			swing(cage, 0)
		end
	end)
	return true
end

local function release(cage: Cage, rescuer: Player)
	if not cage.Prisoner or rescuer:GetAttribute("Etat") ~= nil then
		return -- personne à libérer, ou c'est un prisonnier qui essaie
	end
	local root = rootOf(rescuer)
	local prompt = cage.Prompt.Parent :: Attachment
	if not root or (root.Position - prompt.WorldPosition).Magnitude > cage.Prompt.MaxActivationDistance + 4 then
		return
	end
	free(cage, rescuer)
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
	-- Pivot figé : sans lui, celui d'un modèle suit ses pièces (le modèle 3D arrive après) et la
	-- porte tournerait autour d'un autre point.
	door.WorldPivot = door:GetPivot()
	local doorSolid = {}
	for _, part in door:GetDescendants() do
		if part:IsA("BasePart") and part.CanCollide then
			table.insert(doorSolid, part)
		end
	end
	local cage: Cage = {
		Model = model,
		Door = door,
		DoorSolid = doorSolid,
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
	reprieve = false
	reprieveToken += 1
	workspace:SetAttribute("Sursis", nil)
	hopeEnds = nil
	workspace:SetAttribute("Espoir", nil)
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
-- `final` : après une seconde chance que personne n'a prise (pas de nouvelle seconde chance).
-- (Re)lance le compte à rebours de la seconde chance jusqu'à `ends` (heure du serveur).
local function armReprieve(ends: number)
	reprieveToken += 1
	local token = reprieveToken
	reprieveEnds = ends
	workspace:SetAttribute("Sursis", ends)
	task.delay(math.max(0, ends - workspace:GetServerTimeNow()), function()
		if reprieve and token == reprieveToken then
			reprieve = false
			workspace:SetAttribute("Sursis", nil)
			defeated = false
			checkDefeat(nil, true) -- personne n'a pris la seconde chance : défaite
		end
	end)
end

-- La partie est jouée : écran de fin, notes, puis retour au parloir.
local function conclude(kind: string, detail: string?, inside: { Player })
	defeated = true
	for _, player in inside do
		remote:FireClient(player, kind, detail)
	end
	for _, callback in endCallbacks do
		task.spawn(callback, kind, table.clone(inside))
	end
	task.delay(if kind == "Victoire" then Config.VictoryDelay else Config.DefeatDelay, finish)
end

function checkDefeat(leaving: Player?, final: boolean?)
	local phase = workspace:GetAttribute("Phase")
	if defeated or (phase ~= nil and phase ~= "Partie") then
		return
	end
	local inside = {} -- joueurs de la partie (pas ceux qui attendent au parloir)
	for _, player in Players:GetPlayers() do
		local state = player:GetAttribute("Etat")
		if player == leaving then
			continue
		elseif state == nil or state == "Emporte" then
			return -- quelqu'un est encore libre, ou pas encore en cage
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
	-- Espoir : tout le monde est pris, mais un prisonnier peut encore crocheter sa serrure
	-- (PrisonService). La partie continue, Moui aussi, pendant quelques secondes.
	local hope = if kind == "Defaite" and not final and hopeProvider then hopeProvider(inside) else nil
	if hope then
		local ends = hopeEnds
		if not ends then
			ends = os.clock() + hope
			hopeEnds = ends
			workspace:SetAttribute("Espoir", workspace:GetServerTimeNow() + hope)
			hopeToken += 1
			local token = hopeToken
			task.delay(hope + 0.05, function()
				if token == hopeToken and hopeEnds then
					checkDefeat()
				end
			end)
		end
		if os.clock() < ends :: number then
			return
		end
	end
	workspace:SetAttribute("Espoir", nil)
	-- Seconde chance (boutique) : avant l'écran de défaite, quelques secondes pour ouvrir les
	-- cages (trousseau) ou la sienne (passe-partout). Moui reste figé (IsDefeated).
	local seconds = if kind == "Defaite" and not final and reprieveProvider then reprieveProvider(inside) else nil
	if seconds and seconds > 0 then
		defeated = true
		reprieve = true
		local now = workspace:GetServerTimeNow()
		reprieveLimit = now + seconds * 2.5
		armReprieve(now + seconds)
		for _, player in inside do
			remote:FireClient(player, "Sursis", now + seconds)
		end
		return
	end
	conclude(kind, detail, inside)
end

-- Réserve une cage pour un joueur attrapé en `from` : la plus proche à pied (`walk(from, but)` →
-- longueur du chemin, MouiService). S'il y a déjà un prisonnier ailleurs : parmi celles qui ne
-- demandent pas plus de Config.Moui.CarryDetour studs de plus, la plus loin des autres (il faudra
-- choisir qui libérer d'abord). Cage déjà prise : seulement s'il n'y a plus rien d'autre.
function CageService.Reserve(player: Player, from: Vector3, walk: (Vector3, Vector3) -> number): Cage?
	local taken, free = {}, {}
	for _, cage in cages do
		table.insert(if cage.Prisoner or cage.Reserved then taken else free, cage)
	end
	local list = if #free > 0 then free else cages
	local far: { [Cage]: number } = {}
	local nearest = math.huge
	for _, cage in list do
		far[cage] = walk(from, cage.Drop)
		nearest = math.min(nearest, far[cage])
	end
	local best, bestScore = nil, -math.huge
	for _, cage in list do
		local score = -far[cage]
		if #free > 0 and #taken > 0 and far[cage] <= nearest + Config.Moui.CarryDetour then
			score = math.huge
			for _, other in taken do
				score = math.min(score, (cage.Inside - other.Inside).Magnitude)
			end
		end
		if best == nil or score > bestScore then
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

-- AdminService : la partie se termine tout de suite (« Victoire » ou « Defaite »).
function CageService.ForceEnd(kind: string, detail: string): boolean
	if defeated then
		return false
	end
	local inside = {}
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Etat") ~= "Attente" then
			table.insert(inside, player)
		end
	end
	if #inside == 0 then
		return false
	end
	workspace:SetAttribute("Espoir", nil)
	conclude(kind, detail, inside)
	return true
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

-- Vrai quand la partie est jouée (et pendant la seconde chance : Moui reste figé).
function CageService.IsDefeated(): boolean
	return defeated
end

function CageService.InReprieve(): boolean
	return reprieve
end

-- fn(joueurs de la partie, tous en cage) → secondes de seconde chance, ou nil (défaite).
function CageService.SetReprieve(fn: ({ Player }) -> number?)
	reprieveProvider = fn
end

-- fn(joueurs de la partie, tous en cage) → secondes pendant lesquelles l'un d'eux peut encore
-- s'évader par ses propres moyens, ou nil (attribut « Espoir » de workspace = heure de fin).
function CageService.SetHope(fn: ({ Player }) -> number?)
	hopeProvider = fn
end

function CageService.GetCages(): { Cage }
	return cages
end

-- Un achat est en cours pendant la seconde chance : il reste au moins `seconds` secondes
-- (sans dépasser 2,5 fois la durée de départ).
function CageService.ExtendReprieve(seconds: number)
	if not reprieve then
		return
	end
	local ends = math.min(reprieveLimit, math.max(reprieveEnds, workspace:GetServerTimeNow() + seconds))
	if ends > reprieveEnds + 0.1 then
		armReprieve(ends)
	end
end

function CageService.PrisonerCount(): number
	local n = 0
	for _, cage in cages do
		if cage.Prisoner then
			n += 1
		end
	end
	return n
end

-- Passe-partout : le prisonnier ouvre sa propre cage. → (ouverte, seconde chance terminée)
function CageService.Escape(player: Player): (boolean, boolean)
	for _, cage in cages do
		if cage.Prisoner == player then
			free(cage, nil)
			return true, endReprieve()
		end
	end
	return false, false
end

-- Trousseau : toutes les cages s'ouvrent. → (prisonniers libérés, seconde chance terminée)
function CageService.ReleaseAll(): (number, boolean)
	local n = 0
	for _, cage in cages do
		if free(cage, nil) then
			n += 1
		end
	end
	return n, n > 0 and endReprieve()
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
