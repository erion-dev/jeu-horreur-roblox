--[[
	Événements de peur scriptés (Config.Frisson), remis à zéro à chaque partie, jamais
	pendant une poursuite. La silhouette au bout du couloir est côté client
	(FrissonController : chacun voit la sienne).

	  - Le téléphone du bureau du surveillant (modèle étiqueté « Telephone », Builder:telephone)
	    sonne une fois par partie : quand un joueur passe à moins de Telephone.Rayon studs
	    (même étage), ou tout seul au bout de Telephone.Hasard secondes. Il sonne au plus
	    Telephone.Duree secondes, le combiné tremble, et Moui l'entend (il vient voir).
	    Invite « Décrocher » (étiquette « TelephoneInvite ») : la sonnerie s'arrête et celui
	    qui a décroché entend une respiration au bout du fil (Remotes.Frisson « Voix »).
	  - Une porte ouverte devant un joueur claque toute seule (DoorService.Slam), au plus
	    Porte.Max fois par partie, quand Moui fait sa ronde loin de lui.
	  - L'horloge arrêtée de la galerie des portraits (étiquette « Comtoise », Builder:clock)
	    sonne treize coups une fois par partie, au bout de Horloge.Hasard secondes, quand Moui
	    est calme : Remotes.Frisson « Horloge » + heure du serveur du départ vers tout le monde
	    (FrissonController joue le son et balance le balancier) ; Moui entend chaque coup
	    (NoiseService.Emit, Horloge.Bruit studs) et vient voir.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Assets = require(ReplicatedStorage.Shared.Assets)
local Config = require(ReplicatedStorage.Shared.Config)
local Son = require(ReplicatedStorage.Shared.Son)
local DoorService = require(script.Parent:WaitForChild("DoorService"))
local NoiseService = require(script.Parent:WaitForChild("NoiseService"))

local F = Config.Frisson
local T = F.Telephone

local FrissonService = {}

local remote: RemoteEvent
local rng = Random.new()

-- Partie en cours
local startedAt = 0 -- os.clock() du début de la partie
local phoneDone = false
local phoneAt = 0 -- il sonne tout seul à cette heure (os.clock)
local slams, lastSlam = 0, -math.huge
local clockDone = false
local clockAt = 0 -- l'horloge sonne à cette heure (os.clock)
local clockFace: BasePart? = nil

-- Téléphone
local phone: Model? = nil
local base: BasePart? = nil
local handset: { [BasePart]: CFrame } = {}
local ring: Sound? = nil
local prompt: ProximityPrompt? = nil
local ringing = false
local ringStart = 0

local function moui(): (BasePart?, string?)
	local model = CollectionService:GetTagged("Moui")[1]
	local root = model and model:FindFirstChild("HumanoidRootPart")
	if model and root and root:IsA("BasePart") then
		local state = model:GetAttribute("Etat")
		return root, if typeof(state) == "string" then state else nil
	end
	return nil, nil
end

local function calm(): boolean
	local _, state = moui()
	return state == "Ronde" or state == "Fouille"
end

local function freeRoots(): { { Player: Player, Root: BasePart } }
	local list = {}
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Etat") == nil and not player:GetAttribute("Cache") then
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				table.insert(list, { Player = player, Root = root })
			end
		end
	end
	return list
end

local function stopRing(by: Player?)
	if not ringing then
		return
	end
	ringing = false
	if ring then
		ring:Stop()
	end
	if prompt then
		prompt.Enabled = false
	end
	for part, cf in handset do
		part.CFrame = cf
	end
	if by and base then
		Son.play("Decroche", base, Config.Sons.Decroche, 40)
		remote:FireClient(by, "Voix")
	end
end

local function startRing()
	if phoneDone or not (base and ring and prompt) then
		return
	end
	phoneDone, ringing, ringStart = true, true, os.clock()
	ring:Play()
	prompt.Enabled = true
	local position = base.Position
	task.spawn(function()
		while ringing and os.clock() - ringStart < T.Duree do
			NoiseService.Emit(position, T.Bruit, 1.1)
			task.wait(1)
		end
		stopRing(nil)
	end)
end

local function setupPhone()
	phone = CollectionService:GetTagged("Telephone")[1] :: Model?
	local socle = phone and phone:FindFirstChild("Socle")
	if not (phone and socle and socle:IsA("BasePart")) then
		warn("[FrissonService] Pas de téléphone sur la carte.")
		return
	end
	base = socle
	for _, part in phone:GetChildren() do
		if part.Name == "Combine" and part:IsA("BasePart") then
			handset[part] = part.CFrame
		end
	end
	local id = (Assets.Sons :: any).Telephone
	local s = Instance.new("Sound")
	s.Name = "Sonnerie"
	s.SoundId = if typeof(id) == "number" and id ~= 0 then `rbxassetid://{id}` else ""
	s.Looped = true
	s.Volume = Config.Sons.Telephone
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 8
	s.RollOffMaxDistance = Config.Sons.TelephoneDistance
	s.Parent = socle
	ring = s
	local p = Instance.new("ProximityPrompt")
	p.Name = "Decrocher"
	p.ActionText = "Décrocher"
	p.ObjectText = "Téléphone"
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.GamepadKeyCode = Enum.KeyCode.ButtonX
	p.HoldDuration = 0
	p.MaxActivationDistance = T.Portee
	p.RequiresLineOfSight = false
	p.Style = Enum.ProximityPromptStyle.Custom
	p.Enabled = false
	p:AddTag("TelephoneInvite")
	p.Parent = socle
	prompt = p
	p.Triggered:Connect(function(player)
		if player:GetAttribute("Etat") == nil then
			stopRing(player)
		end
	end)
	-- Le combiné tremble sur sa fourche pendant les coups de sonnerie (cadence du son).
	RunService.Heartbeat:Connect(function()
		if not ringing then
			return
		end
		local t = (os.clock() - ringStart) % 4
		local shaking = t < 1.6
		for part, cf in handset do
			part.CFrame = if shaking
				then cf * CFrame.Angles(rng:NextNumber(-0.04, 0.04), 0, rng:NextNumber(-0.05, 0.05)) + Vector3.new(
					0,
					rng:NextNumber(0, 0.03),
					0
				)
				else cf
		end
	end)
end

-- L'horloge de la galerie (la seule de l'internat ; celle du parloir ne sonne pas).
local function setupClock()
	local map = workspace:FindFirstChild("Internat")
	for _, clock in CollectionService:GetTagged("Comtoise") do
		local face = clock:FindFirstChild("Cadran")
		if map and clock:IsDescendantOf(map) and face and face:IsA("BasePart") then
			clockFace = face
			return
		end
	end
	warn("[FrissonService] Pas d'horloge dans l'internat.")
end

local function checkClock(now: number)
	local H = F.Horloge
	if clockDone or not clockFace or now < clockAt or not calm() then
		return
	end
	clockDone = true
	local position = (clockFace :: BasePart).Position
	local round = startedAt
	remote:FireAllClients("Horloge", workspace:GetServerTimeNow())
	for k = 0, H.Coups - 1 do
		task.delay(H.Debut + k * H.Ecart, function()
			if startedAt == round and workspace:GetAttribute("Phase") == "Partie" then
				NoiseService.Emit(position, H.Bruit, 1.2)
			end
		end)
	end
end

local function newGame()
	startedAt = os.clock()
	phoneDone = false
	phoneAt = startedAt + rng:NextNumber(T.Hasard[1], T.Hasard[2])
	clockDone = false
	clockAt = startedAt + rng:NextNumber(F.Horloge.Hasard[1], F.Horloge.Hasard[2])
	slams, lastSlam = 0, -math.huge
	stopRing(nil)
end

local function checkPhone(now: number, roots)
	if phoneDone or not base or not calm() then
		return
	end
	if now >= phoneAt then
		startRing()
		return
	end
	local position = (base :: BasePart).Position
	for _, entry in roots do
		local offset = entry.Root.Position - position
		if math.abs(offset.Y) < 7 and Vector3.new(offset.X, 0, offset.Z).Magnitude < T.Rayon then
			startRing()
			return
		end
	end
end

local function checkDoors(now: number, roots)
	local P = F.Porte
	if slams >= P.Max or now - lastSlam < P.Ecart or not calm() or rng:NextNumber() > 0.2 then
		return
	end
	local mouiRoot = moui()
	for _, entry in roots do
		local root = entry.Root
		if mouiRoot and (mouiRoot.Position - root.Position).Magnitude < P.Calme then
			continue
		end
		local door = DoorService.Ahead(root.Position, root.CFrame.LookVector, P.Distance[1], P.Distance[2])
		if door then
			-- On voit la porte : rien entre la tête et le battant.
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { entry.Player.Character :: any, door.Model }
			params.RespectCanCollide = true
			local eye = root.Position + Vector3.new(0, 1.5, 0)
			local target = door.Center + Vector3.new(0, 1, 0)
			if not workspace:Raycast(eye, target - eye, params) then
				DoorService.Slam(door)
				slams += 1
				lastSlam = now
				return
			end
		end
	end
end

function FrissonService.Init()
	remote = Instance.new("RemoteEvent")
	remote.Name = "Frisson"
	remote.Parent = ReplicatedStorage:WaitForChild("Remotes")
end

function FrissonService.Start()
	if not F.Actif then
		return
	end
	setupPhone()
	setupClock()
	local phase = workspace:GetAttribute("Phase")
	if phase == "Partie" then
		newGame()
	end
	while true do
		task.wait(0.5)
		local current = workspace:GetAttribute("Phase")
		if current ~= phase then
			phase = current
			if current == "Partie" then
				newGame()
			else
				stopRing(nil)
			end
		end
		local now = os.clock()
		if phase ~= "Partie" or now - startedAt < F.Debut then
			continue
		end
		local roots = freeRoots()
		checkPhone(now, roots)
		checkDoors(now, roots)
		checkClock(now)
	end
end

return FrissonService
